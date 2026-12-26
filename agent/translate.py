"""UniFi's system_cfg -> what the Catalyst should run, compared with what it does run.

Everything goes through one comparison: `want()` turns the controller's text into settings, `have()` turns the running
config into the same settings, and `plan()` lists the IOS lines for each one that differs. After a push the running
config is read again and compared again, so "applied" always means "seen on the switch".

Nothing is written to a protected port, a routed port, a port with no untagged VLAN in UniFi (IOS has no such trunk),
or a VLAN, channel or SPAN session the agent did not make itself (removals only).
"""
import re

import ios
import ports as extra
from ports import dotted, num

SAFE_VLANS = set([1] + list(range(1002, 1006)))
DEFAULT_NAME = re.compile(r"^(Port|SFP\+?|SFP28) \d+$")


def kv(text):
    out = {}
    for line in (text or "").splitlines():
        k, sep, v = line.partition("=")
        if sep and not k.startswith("#"):
            out[k.strip()] = v.strip()
    return out


def ranges(ids):
    out = []
    for v in sorted(ids):
        if out and out[-1][1] == v - 1:
            out[-1][1] = v
        else:
            out.append([v, v])
    return ["%d-%d" % (a, b) if b > a else str(a) for a, b in out]


def id_set(text):
    out = set()
    for part in text.replace(" ", "").split(","):
        m = re.match(r"^(\d+)(?:-(\d+))?$", part)
        if m:
            out.update(range(int(m.group(1)), int(m.group(2) or m.group(1)) + 1))
    return out


def description(name):
    s = " ".join(re.sub(r"[^\x20-\x7e]|\?", "", name or "").split())[:200].rstrip()
    return None if not s or DEFAULT_NAME.match(s) else s


def hostname(name):
    s = re.sub(r"^[^A-Za-z]+", "", re.sub(r"[^A-Za-z0-9\-]", "", name or ""))[:63].rstrip("-")
    return s or None


# --- what UniFi wants --------------------------------------------------------------------------------------------
def want(text, ports, poe_ports=(), uplink=None, protected=(), blocked=()):
    """(global settings, {port or Po<n>: settings}, notes). `ports` are short names in UniFi port order."""
    c, notes = kv(text), []
    vlans = {}
    for k, v in c.items():
        m = re.match(r"^switch\.vlan\.(\d+)\.(id|mode|status|igmp_snooping|igmp_querier_status)$", k)
        if m:
            vlans.setdefault(int(m.group(1)), {})[m.group(2)] = v
    for i in list(vlans):
        vid = num(vlans[i].get("id"), 1, 4094)
        if vid is None or vlans[i].get("status", "enabled") != "enabled":
            del vlans[i]
        else:
            vlans[i]["id"] = vid
    if not any(k.startswith("switch.") for k in c):
        raise ValueError("the controller's config has no switch section")

    out, lags = {}, {}
    dot1x = extra.want_dot1x(c, set(d["id"] for d in vlans.values()), notes)
    for idx, name in enumerate(ports, 1):
        def p(key, default=None):
            return c.get("switch.port.%d.%s" % (idx, key), default)
        if name in protected:
            if any(k.startswith("switch.port.%d." % idx) for k in c):
                notes.append("port %d (%s) is protected: UniFi's settings for it are not applied" % (idx, name))
            continue
        s = {}
        s["shutdown"] = p("status") == "disabled"
        if s["shutdown"] and name == uplink:
            s["shutdown"] = False
            notes.append("port %d is the uplink: not shut down" % idx)
        s["description"] = description(p("name"))
        native, tagged = None, set()
        for i, d in vlans.items():
            mode = c.get("switch.vlan.%d.port.%d.mode" % (i, idx), d.get("mode"))
            if mode == "untagged":
                native = d["id"]
            elif mode == "tagged":
                tagged.add(d["id"])
        native = num(p("pvid"), 1, 4094) or native
        trunk = None
        if native is None:
            if not s["shutdown"]:
                notes.append("port %d has no untagged VLAN in UniFi: IOS cannot do that, its VLANs stay as they are" % idx)
        else:
            tagged.discard(native)
            trunk = bool(tagged)
            s["vlan"] = ("trunk", native, frozenset(tagged | set([native]))) if trunk else ("access", native)
        off = p("stp.port_mode", "enabled") == "disabled"
        edge = p("stp.edge", "auto")
        s["portfast"] = off or edge == "enabled" or (edge == "auto" and trunk is False)
        s["bpdufilter"] = off
        s["bpduguard"] = not off and p("stp.bpdu_guard") == "enabled"
        s["isolated"] = p("isolation") == "enabled"
        storm = {}
        if p("stormctrl.status") == "enabled":
            for key, kind in (("bcast", "broadcast"), ("mcast", "multicast")):
                level = p("stormctrl.type") == "level"
                n = num(p("stormctrl." + key), 0, 100 if level else 14880950)
                if n is not None:
                    storm[kind] = ("level" if level else "pps", float(n))
            if p("stormctrl.ucast"):
                notes.append("port %d: IOS cannot limit only unknown unicast; that storm control is left out" % idx)
        s["storm"] = storm
        if name in poe_ports:
            mode = p("poe", "auto")
            if mode not in ("auto", "shutdown"):
                notes.append("port %d: PoE mode %s does not exist on a Catalyst; auto is used" % (idx, mode))
            s["poe"] = "never" if mode == "shutdown" else "auto"
        sp, s["speed"] = p("speed"), ("auto", "auto")
        if p("autoneg") == "disabled" and sp in ("100", "1000", "2500", "5000", "10000") and re.match(r"T[ew]\d+/0/|Fi", name):
            s["speed"] = (sp, "auto")      # multigigabit copper; it has no duplex to set
        elif p("autoneg") == "disabled" and sp and name.startswith("Gi"):
            if sp in ("10", "100", "1000"):
                # IOS has no `duplex half` at gigabit, and gigabit copper always negotiates its duplex.
                s["speed"] = (sp, "auto" if sp == "1000" else "full" if p("duplex", "enabled") == "enabled" else "half")
            else:
                notes.append("port %d: speed %s is not possible; auto is used" % (idx, sp))
        s["lag"] = None
        if p("opmode") == "aggregate":
            lag = num(p("lag"), 1, 128)
            if lag is None:
                notes.append("port %d: aggregation id %r not possible on IOS" % (idx, p("lag")))
            else:
                s["lag"] = lag
                lags.setdefault(lag, []).append(name)
        special = {"aggregate": "it is in an aggregation", "mirror": "it is a mirror port"}.get(p("opmode")) or \
            ("it is the uplink" if name == uplink else None)
        voice = [d["id"] for i, d in sorted(vlans.items()) if c.get("switch.vlan.%d.port.%d.voice" % (i, idx)) == "enabled"]
        extra.want_port(s, p, idx, voice and voice[0], special, dot1x, notes)
        out[name] = s

    # A channel carries its lowest member's settings, and every member must match it to join.
    for lag, members in lags.items():
        first = out[members[0]]
        keys = [k for k in ("vlan", "portfast", "bpdufilter", "bpduguard") if k in first]
        for m in members[1:]:
            out[m].pop("vlan", None)
            out[m].update((k, first[k]) for k in keys)
        out["Po%d" % lag] = dict((k, first[k]) for k in keys)

    g = {"vlans": set(d["id"] for d in vlans.values()), "channels": set(lags)}
    # A native VLAN set by pvid can name a VLAN that has no switch.vlan row.
    for s in out.values():
        if "vlan" in s:
            g["vlans"].add(s["vlan"][1])
    if any(k.startswith("switch.jumboframes") for k in c):
        g["mtu"] = 9198 if c.get("switch.jumboframes") == "enabled" else 1500
    g["hostname"] = hostname(c.get("resolv.host.1.name"))
    if c.get("switch.stp.status") == "enabled":
        prio = num(c.get("switch.stp.priority"), 0, 61440)
        if prio is not None and prio % 4096 == 0:
            g["stp_priority"] = prio
        g["mode"] = {"rstp": "rapid-pvst", "stp": "pvst"}.get(c.get("switch.stp.version"))
    elif c.get("switch.stp.status"):
        notes.append("spanning tree is off in UniFi: left on on the Catalyst, a loop would take the network down")
    if c.get("switch.dhcp_snoop.status") == "enabled" and uplink:
        g["snoop"] = frozenset(g["vlans"])
        for name, s in out.items():
            s["trust"] = name == uplink or (uplink in out and out[uplink]["lag"] and
                                            name in ["Po%d" % out[uplink]["lag"]] + lags[out[uplink]["lag"]]) or False
    else:
        g["snoop"] = frozenset()
        if c.get("switch.dhcp_snoop.status") == "enabled":
            notes.append("DHCP snooping needs an uplink port, set on the page UniFi; left off")
    if any("igmp_snooping" in d for d in vlans.values()):
        g["igmp_off"] = frozenset(d["id"] for d in vlans.values() if d.get("igmp_snooping") != "true")
    else:
        g["igmp_off"] = frozenset(d["id"] for d in vlans.values())
    g["igmp"], g["queriers"], g["routers"] = extra.want_igmp(
        c, vlans, ports, dict((m, "Po%d" % l) for l, ms in lags.items() for m in ms), notes)
    g["dot1x"] = dot1x
    for there, what in ((c.get("switch.routing_enabled") == "true", "routing on the switch (layer 3 networks, static routes, DHCP)"),
                        (any(k.startswith("switch.acl.") for k in c), "ACL rules"), (any(k.startswith("switch.qos.") and k.count(".") > 2 for k in c), "QoS profiles")):
        if there:
            notes.append("NOT applied: %s. The agent does not do this" % what)
    g["limits"] = dict((s["egress limit"], s.pop("kbps")) for s in out.values() if s.get("egress limit"))
    g["loop recovery"] = any(s.get("loop protection") for s in out.values())
    g["mirror"] = {}
    for idx, name in enumerate(ports, 1):
        if c.get("switch.port.%d.opmode" % idx) == "mirror" and name in out:
            src = num(c.get("switch.port.%d.mirror_port" % idx), 1, len(ports))
            if src and src != idx and not g["mirror"]:
                g["mirror"][idx] = (ports[src - 1], name)
            else:
                notes.append("port %d: mirror left out (source not usable, or a second session)" % idx)
    macs = [ios.mac(b) for b in blocked]
    g["blocked"] = set((m, v) for m in macs if m and not int(m[:2], 16) & 1 for v in g["vlans"])
    g["errdisable"] = any(s.get("bpduguard") for s in out.values())
    return g, out, notes


# --- what the switch runs ----------------------------------------------------------------------------------------
def _pps(text):
    m = re.match(r"^([\d.]+)([km]?)$", text)
    return round(float(m.group(1)) * {"": 1, "k": 1000, "m": 1000000}[m.group(2)]) if m else -1


def have_port(lines, keepalive=False):
    s = {"shutdown": "shutdown" in lines, "description": None, "portfast": False, "bpdufilter": False, "bpduguard": False,
         "isolated": "switchport protected" in lines, "storm": {}, "poe": "auto", "lag": None,
         "trust": "ip dhcp snooping trust" in lines, "routed": "no switchport" in lines}
    mode, access, native, allowed, speed, duplex = "dynamic", 1, 1, None, "auto", "auto"
    for l in lines:
        w = l.split()
        if l.startswith("description "):
            s["description"] = l[12:].strip()
        elif l.startswith("switchport mode "):
            mode = " ".join(w[2:])
        elif l.startswith("switchport access vlan ") and w[3].isdigit():
            access = int(w[3])
        elif l.startswith("switchport trunk native vlan ") and w[4].isdigit():
            native = int(w[4])
        elif l.startswith("switchport trunk allowed vlan "):
            rest = " ".join(w[4:])
            if rest.startswith("add "):
                allowed = (allowed or set()) | id_set(rest[4:])
            else:
                allowed = id_set(rest) if rest != "none" else set()
        elif re.match(r"^spanning-tree portfast( edge)?( trunk)?$", l):
            s["portfast"] = True
        elif l == "spanning-tree bpdufilter enable":
            s["bpdufilter"] = True
        elif l == "spanning-tree bpduguard enable":
            s["bpduguard"] = True
        elif l.startswith("power inline "):
            s["poe"] = "auto" if l == "power inline auto" else "never" if w[2] in ("never", "off") else " ".join(w[2:])
        elif w[0] == "speed":
            speed = " ".join(w[1:])
        elif w[0] == "duplex":
            duplex = w[1]
        elif w[0] == "channel-group" and w[1].isdigit():
            s["lag"] = int(w[1])
        else:
            m = re.match(r"^storm-control (broadcast|multicast) level (pps )?([\d.]+[km]?)", l)
            if m:
                s["storm"][m.group(1)] = ("pps", float(_pps(m.group(3)))) if m.group(2) else ("level", float(m.group(3)))
    if mode == "access":
        s["vlan"] = ("access", access)
    elif mode == "trunk":
        s["vlan"] = ("trunk", native, frozenset(allowed if allowed is not None else range(1, 4095)))
    else:
        s["vlan"] = (mode, access)
    s["speed"] = (speed, duplex)
    extra.have_port(s, lines, keepalive)
    return s


def have(running, vlan_brief, keepalive=""):
    secs, order = ios.sections(running)
    keepalive = ios.parse_keepalive(keepalive)
    ports, g = {}, {"vlans": ios.parse_vlans(vlan_brief), "channels": set(), "mtu": 1500, "hostname": None, "stp_priority": 32768,
                    "snoop": frozenset(), "igmp_off": set(), "mirror": {}, "blocked": set(), "errdisable": False, "mode": "pvst",
                    "option82": True, "lldp": False}
    g.update(extra.have_global(secs, order))
    snoop_on, snoop_vlans = False, set()
    for top in order:
        w = top.split()
        if w[0] == "interface":
            name = ios.short(w[1])
            ports[name] = have_port(secs[top], keepalive.get(name, False))
            if re.match(r"^Po\d+$", name):
                g["channels"].add(int(name[2:]))
        elif top.startswith("hostname "):
            g["hostname"] = w[1]
        elif re.match(r"^system mtu \d+$", top):
            g["mtu"] = int(w[2])
        elif top.startswith("spanning-tree mode "):
            g["mode"] = w[2]
        elif top == "lldp run":
            g["lldp"] = True
        elif top == "ip dhcp snooping":
            snoop_on = True
        elif top.startswith("ip dhcp snooping vlan "):
            snoop_vlans |= id_set(w[4])
        elif top == "no ip dhcp snooping information option":
            g["option82"] = False
        elif re.match(r"^no ip igmp snooping vlan \d+$", top):
            g["igmp_off"].add(int(w[5]))
        elif top == "errdisable recovery cause bpduguard":
            g["errdisable"] = True
        else:
            m = re.match(r"^monitor session (\d+) (source|destination) interface (\S+)", top)
            if m:
                a, b = g["mirror"].get(int(m.group(1)), (None, None))
                n = ios.short(m.group(3))
                g["mirror"][int(m.group(1))] = (n, b) if m.group(2) == "source" else (a, n)
            m = re.match(r"^mac address-table static (\S+) vlan (\d+) drop", top)
            if m:
                g["blocked"].add((ios.mac(m.group(1)), int(m.group(2))))
    pat = r"(?m)^spanning-tree mst 0 priority (\d+)" if g["mode"] == "mst" else r"(?m)^spanning-tree vlan 1-4094 priority (\d+)"
    m = re.search(pat, running)
    if m:
        g["stp_priority"] = int(m.group(1))
    if snoop_on:
        g["snoop"] = frozenset(snoop_vlans)
    return g, ports


# --- the difference, as IOS lines ----------------------------------------------------------------------------------
def _allowed(ids):
    lines, cur = [], []
    for r in ranges(ids):
        if len(",".join(cur + [r])) > 180:
            lines.append(cur)
            cur = []
        cur.append(r)
    lines.append(cur)
    return ["switchport trunk allowed vlan %s%s" % ("add " if i else "", ",".join(l)) for i, l in enumerate(lines)]


def port_lines(name, w, h):
    """[(setting, [lines])] for each setting that differs."""
    out = []

    def add(key, lines):
        if key in w and w[key] != h.get(key):
            out.append((key, lines(w[key]) if callable(lines) else lines))
    if w.get("lag") != h.get("lag") and h.get("lag"):
        out.append(("lag", ["no channel-group"]))
    if "vlan" in w and w["vlan"] != h.get("vlan"):
        first = extra.before(w, h)
        if first:
            out.append(("mac filter", first))
            h = dict(h, **{"mac filter": (False,) + h["mac filter"][1:3] + (h["mac filter"][3] & w["mac filter"][3],)})
    add("description", lambda v: ["description " + v] if v else ["no description"])

    def vlan(v):
        if v[0] == "access":
            return ["switchport mode access", "switchport nonegotiate", "switchport access vlan %d" % v[1],
                    "no switchport trunk native vlan", "no switchport trunk allowed vlan"]
        return ["switchport mode trunk", "switchport nonegotiate", "no switchport access vlan",
                "switchport trunk native vlan %d" % v[1]] + _allowed(v[2])
    if "voice" in w and w["voice"] != h.get("voice") and not w["voice"]:
        out.append(("voice", ["no switchport voice vlan"]))
    add("vlan", vlan)
    if w.get("voice") and w["voice"] != h.get("voice"):
        out.append(("voice", ["switchport voice vlan %d" % w["voice"]]))
        h = dict(h, portfast=not w["portfast"])      # IOS turns portfast on by itself here: say what UniFi wants
    trunk = (w.get("vlan") or h.get("vlan") or ("",))[0] == "trunk"
    add("portfast", lambda v: ["spanning-tree portfast" + (" trunk" if trunk else "")] if v else ["no spanning-tree portfast"])
    if "portfast" in w and w["portfast"] and w["portfast"] == h.get("portfast") and "vlan" in w and \
            w["vlan"][0] != h.get("vlan", ("",))[0]:
        # the port changes between access and trunk, and portfast is spelled differently on each
        out.append(("portfast", ["no spanning-tree portfast", "spanning-tree portfast" + (" trunk" if trunk else "")]))
    add("bpdufilter", lambda v: ["spanning-tree bpdufilter enable"] if v else ["no spanning-tree bpdufilter"])
    add("bpduguard", lambda v: ["spanning-tree bpduguard enable"] if v else ["no spanning-tree bpduguard"])
    add("isolated", lambda v: ["switchport protected"] if v else ["no switchport protected"])

    def storm(v):
        lines = []
        for kind in ("broadcast", "multicast"):
            if kind in v:
                unit, n = v[kind]
                lines.append("storm-control %s level %s%d" % (kind, "pps " if unit == "pps" else "", n))
            elif kind in h.get("storm", {}):
                lines.append("no storm-control %s level" % kind)
        return lines
    add("storm", storm)
    add("poe", lambda v: ["power inline " + v])

    def speed(v):
        if v[0] == "auto":
            return ["no duplex", "no speed"]
        if not name.startswith("Gi"):
            return ["speed " + v[0]]
        return ["speed " + v[0]] + (["duplex " + v[1]] if v[1] != "auto" else ["no duplex"])
    add("speed", speed)
    extra.port_lines(w, h, add)
    add("trust", lambda v: ["ip dhcp snooping trust"] if v else ["no ip dhcp snooping trust"])
    add("shutdown", lambda v: ["shutdown"] if v else ["no shutdown"])
    if w.get("lag") and w["lag"] != h.get("lag"):
        out.append(("lag", ["channel-group %d mode active" % w["lag"]]))
    return out


def plan(w, h, own):
    """[{what, where, lines}] that turn the switch's settings into UniFi's, in the order they must be typed.
    `own` = {"vlans": [...], "channels": [...], "sessions": [...], "blocked": [[mac, vlan]]}: made by the agent, so
    it may remove them."""
    (wg, wp), (hg, hp) = w[:2], h
    steps = []

    def step(where, what, lines):
        if lines:
            steps.append({"where": where, "what": what, "lines": lines})
    own_sessions, own_blocked = set(own.get("sessions", [])), set((m, v) for m, v in own.get("blocked", []))
    for n in sorted(set(hg["mirror"]) - set(wg["mirror"])):
        if n in own_sessions:
            step("switch", "mirror", ["no monitor session %d" % n])
    if not hg["lldp"]:
        step("switch", "lldp", ["lldp run"])
    if wg.get("hostname") and wg["hostname"] != hg["hostname"]:
        step("switch", "hostname", ["hostname " + wg["hostname"]])
    if "mtu" in wg and wg["mtu"] != hg["mtu"]:
        step("switch", "jumbo frames", ["system mtu %d" % wg["mtu"]])
    if wg.get("mode") and hg["mode"] != "mst" and wg["mode"] != hg["mode"]:       # MST is someone's design: left as it is
        step("switch", "stp mode", ["spanning-tree mode " + wg["mode"]])
    if "stp_priority" in wg and wg["stp_priority"] != hg["stp_priority"]:
        step("switch", "stp priority", ["spanning-tree %s priority %d" % ("mst 0" if hg["mode"] == "mst" else "vlan 1-4094",
                                                                         wg["stp_priority"])])
    if wg["errdisable"] and not hg["errdisable"]:
        step("switch", "bpdu guard recovery", ["errdisable recovery cause bpduguard"])
    new = [v for v in sorted(wg["vlans"] - hg["vlans"]) if v not in SAFE_VLANS]
    if new:   # one at a time: `exit` leaves VLAN mode, which is what creates the VLAN
        step("switch", "vlans", [l for v in new for l in ("vlan %d" % v, " exit")])
    if wg["loop recovery"] and not hg["loop recovery"]:
        step("switch", "loop protection recovery", ["errdisable recovery cause loopback"])
    first, last, problem = extra.plan_dot1x(wg["dot1x"], hg)
    step("switch", "802.1x", first)
    if problem:
        steps.append({"where": "switch", "what": problem, "lines": []})
    for n, kbps in sorted(wg["limits"].items()):
        if hg["limits"].get(n) != kbps:
            step("switch", "egress limit", ["policy-map " + n, " class class-default", "  shape average %d" % (kbps * 1000), "  exit", " exit"])
    if wg["snoop"] != hg["snoop"] or (wg["snoop"] and hg["option82"]):
        off = ["no ip dhcp snooping"] if hg["snoop"] else []
        if hg["snoop"]:
            off.append("no ip dhcp snooping vlan 1-4094")
        snoop_on = ["ip dhcp snooping vlan %s" % r for r in ranges(wg["snoop"])]
        if wg["snoop"]:
            snoop_on += ["no ip dhcp snooping information option", "ip dhcp snooping"]
        step("switch", "dhcp snooping", off)
    else:
        snoop_on = []
    order = sorted([p for p in wp if p.startswith("Po")]) + sorted([p for p in wp if not p.startswith("Po")], key=ios.port_key)
    for name in order:
        cur = hp.get(name)
        if cur is None:
            if not name.startswith("Po"):
                continue
            cur = have_port([])
        if cur["routed"]:
            continue
        if problem:
            cur = dict(cur, **{"802.1x": wp[name].get("802.1x")})
        diffs = port_lines(name, wp[name], cur)
        if diffs:
            step(name, ", ".join(sorted(set(k for k, _ in diffs))),
                 ["interface " + name] + [" " + l for _, ls in diffs for l in ls] + [" exit"])
    step("switch", "dhcp snooping", snoop_on)
    for n in sorted(set(own.get("channels", [])) & hg["channels"] - wg["channels"]):
        step("switch", "aggregation", ["no interface Port-channel%d" % n])
    step("switch", "egress limit", ["no policy-map " + n for n in sorted(set(hg["limits"]) - set(wg["limits"]))])
    step("switch", "802.1x", last)
    step("switch", "igmp", extra.plan_igmp(wg, hg, set(tuple(x) for x in own.get("routers", []))))
    known = wg["vlans"]
    for v in sorted((wg["igmp_off"] - hg["igmp_off"]) | (known & hg["igmp_off"] - wg["igmp_off"])):
        step("switch", "igmp snooping", ["%sip igmp snooping vlan %d" % ("no " if v in wg["igmp_off"] else "", v)])
    for n, (src, dst) in sorted(wg["mirror"].items()):
        if hg["mirror"].get(n) != (src, dst):
            step("switch", "mirror", (["no monitor session %d" % n] if n in hg["mirror"] else []) +
                 ["monitor session %d source interface %s both" % (n, src), "monitor session %d destination interface %s" % (n, dst)])

    for m, v in sorted((hg["blocked"] & own_blocked) - wg["blocked"]):
        step("switch", "unblock client", ["no mac address-table static %s vlan %d drop" % (dotted(m), v)])
    for m, v in sorted(wg["blocked"] - hg["blocked"]):
        step("switch", "block client", ["mac address-table static %s vlan %d drop" % (dotted(m), v)])
    gone = (set(own.get("vlans", [])) & hg["vlans"]) - wg["vlans"] - SAFE_VLANS
    if gone:
        step("switch", "remove vlans", ["no vlan %d" % v for v in sorted(gone)])
    return steps


def owned(w, h, own):
    """The record of what the agent makes, updated just before a push (so a push that breaks off is still ours)."""
    wg, hg = w[0], h[0]

    def merge(key, wanted, there):
        old = set(tuple(x) if isinstance(x, (list, tuple)) else x for x in own.get(key, []))
        return sorted((old & there) | (old & wanted) | (wanted - there))
    return {"vlans": merge("vlans", wg["vlans"] - SAFE_VLANS, hg["vlans"]),
            "channels": merge("channels", wg["channels"], hg["channels"]),
            "routers": [list(x) for x in merge("routers", wg["routers"], hg["routers"])],
            "sessions": merge("sessions", set(wg["mirror"]), set(hg["mirror"])),
            "blocked": [list(x) for x in merge("blocked", wg["blocked"], hg["blocked"])]}
