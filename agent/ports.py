"""The port settings beyond switching, one class of lines each: voice VLAN, LLDP-MED, loop protection, egress limit, MAC
filter and 802.1X; and the RADIUS and IGMP lines of the whole switch. translate.py calls these from want(), have() and
plan(). The IOS forms are the ones dragoman records as seen on a 3850 with 16.12 (NOTICE)."""
import re

import ios

TLVS = ("network-policy", "location", "inventory-management")
POLICY = "unifi-egress-port"
GROUP = "aaa group server radius unifi"
AUTHC = "aaa authentication dot1x default group unifi"
AUTHZ = "aaa authorization network default group unifi"
SYSTEM = "dot1x system-auth-control"
MAB = "mab request format attribute 1 groupsize 12 separator - uppercase"
MODES = {"auto": "multi-host", "multi_host": "multi-auth", "mac_based": "multi-auth"}   # UniFi's names cross IOS's
REPORT = {"force_authorized": "force_auth", "force_unauthorized": "force_unauth", "auto": "auto", "multi_host": "auto",
          "mac_based": "mac_based"}
# what starts a port's 802.1X line -> what takes it away
FAMILIES = ("authentication port-control", "authentication host-mode", "authentication periodic",
            "authentication timer reauthenticate", "authentication timer inactivity", "authentication event fail",
            "authentication event no-response", "authentication open", "mab", "dot1x pae")
OPEN = (False, "shutdown", 1, frozenset())      # no MAC filter, as IOS defaults have it
MAX_SECURE = 128


def num(value, lo, hi):
    return int(value) if re.match(r"^\d{1,9}$", str(value or "")) and lo <= int(value) <= hi else None


def dotted(m):
    x = m.replace(":", "")
    return ".".join((x[:4], x[4:8], x[8:]))


# --- what UniFi wants ------------------------------------------------------------------------------------------------
def want_port(s, p, idx, voice, special, dot1x, notes):
    """Adds the settings to `s`. `p` reads one key of the port; `special` says why the port cannot be restricted
    (uplink, aggregation, mirror) or is None. A key the controller did not send leaves the switch's setting alone."""
    vlan = s.get("vlan")
    s["voice"] = None
    if voice and vlan:
        rest = vlan[2] - set([vlan[1], voice]) if vlan[0] == "trunk" else None
        if vlan[0] == "trunk" and voice != vlan[1] and voice in vlan[2] and not rest and not special and \
                p("port-security") != "enabled":
            # IOS tells a phone its VLAN only on an access port; the same frames pass (native untagged, voice tagged)
            s["vlan"], s["voice"] = ("access", vlan[1]), voice
            s["portfast"] = s["portfast"] or p("stp.edge", "auto") == "auto"
        else:
            notes.append("port %d: voice VLAN %d is carried but phones are not told about it: IOS does that only on a port "
                         "whose one tagged VLAN is the voice VLAN" % (idx, voice))
    med = p("lldpmed.opmode")
    if med in ("enabled", "disabled"):
        s["lldp-med"] = frozenset() if med == "enabled" else frozenset(TLVS)
    if p("keepalive") in ("enabled", "disabled"):
        s["loop protection"] = p("keepalive") == "enabled"
    raw, s["egress limit"] = p("egress_rate_limit_kbps"), None
    if raw is not None:
        kbps = num(raw, 64, 9999999)
        if kbps:
            s["egress limit"], s["kbps"] = "%s%d" % (POLICY, idx), kbps
        else:
            notes.append("port %d: egress limit %r is out of range" % (idx, raw))
    if p("port-security") is not None:
        s["mac filter"] = OPEN
    if p("port-security") == "enabled" and p("status") != "disabled":
        macs, n = set(), 1
        while p("port-security.mac.%d" % n):
            m = ios.mac(p("port-security.mac.%d" % n))
            if m:
                macs.add(m)
            n += 1
        if special or not macs or not s.get("vlan"):
            notes.append("port %d: MAC filter NOT applied, the port stays open: %s" % (idx, special or "the list is empty"
                                                                                         if s.get("vlan") else "no VLAN"))
        else:
            vlans = sorted(s["vlan"][2]) if s["vlan"][0] == "trunk" else [None]
            if len(macs) * len(vlans) > MAX_SECURE:
                notes.append("port %d: too many VLANs for a MAC filter on each; it covers the untagged VLAN only" % idx)
                vlans = [s["vlan"][1]]
            pairs = frozenset((m, v) for m in macs for v in vlans)
            s["mac filter"] = (True, "restrict", len(pairs), pairs)
    if dot1x:
        s["802.1x"] = frozenset()
    mode = p("dot1x.mode", "force_authorized")
    if dot1x and dot1x["on"] and mode != "force_authorized":
        if special or mode not in REPORT:
            notes.append("port %d: 802.1X NOT applied, the port stays open: %s" % (idx, special or "unknown mode %r" % mode))
        elif mode == "force_unauthorized":
            s["802.1x"] = frozenset(["authentication port-control force-unauthorized", "dot1x pae authenticator"])
        else:
            lines = ["authentication host-mode " + MODES[mode], "authentication port-control auto", "authentication periodic",
                     "authentication timer reauthenticate server", "dot1x pae authenticator"]
            idle = num(p("dot1x.idle_timeout"), 1, 65535)
            if mode == "mac_based":
                lines += ["mab"] + (["authentication timer inactivity %d" % idle] if idle else [])
                dot1x["mab"] = True
            if dot1x["guest"] and s.get("vlan", ("",))[0] == "access":
                lines += ["authentication event %s action authorize vlan %d" % (e, dot1x["guest"]) for e in ("fail", "no-response")]
            elif dot1x["guest"]:
                notes.append("port %d: the unauthorized VLAN needs a port without tagged VLANs; left out" % idx)
            s["802.1x"] = frozenset(lines)


def want_dot1x(c, vlan_ids, notes):
    """The site's 802.1X settings, or None when the controller does not mention them."""
    status = c.get("switch.dot1x.status")
    if status is None:
        return None
    d = {"on": status == "enabled", "servers": {}, "dynvlan": c.get("switch.dot1x.dynvlan") == "enabled", "mab": False,
         "guest": num(c.get("switch.dot1x.guest_vlan"), 1, 4094)}
    if d["guest"] not in vlan_ids:
        d["guest"] = None
    for n in range(1, 9) if d["on"] else ():
        ip, port, key = (c.get("switch.radius.auth.%d.%s" % (n, k)) for k in ("ip", "port", "secret"))
        if ip is None:
            continue
        if re.match(r"^\d+\.\d+\.\d+\.\d+$", ip) and num(port or "1812", 1, 65534) and \
                re.match(r"^[\x21-\x3e\x40-\x7e]{1,128}$", key or ""):
            d["servers"]["unifi-%d" % n] = (ip, int(port or 1812), key)
        else:
            notes.append("RADIUS server %d: address, port or secret cannot be typed into IOS; left out" % n)
    if d["on"] and not d["servers"]:
        notes.append("802.1X is on without a usable RADIUS server: controlled ports let nobody in")
    return d


def want_igmp(c, vlans, ports, lag_ports, notes):
    """{vlan: lines after `ip igmp snooping vlan N `}, the VLANs this switch queries, and {(vlan, router port)}."""
    lines, queriers, routers = {}, set(), set()
    for slot, d in vlans.items():
        def g(key):
            return c.get("switch.vlan.%d.%s" % (slot, key))
        out = set()
        if g("igmp_snooping") == "true":
            if g("igmp_fastleave") == "true":
                out.add("immediate-leave")
            if g("igmp_querier_status") == "true":
                queriers.add(d["id"])
                if ios.is_ip(g("igmp_querier")):
                    out.add("querier address " + g("igmp_querier"))
                else:
                    notes.append("VLAN %d: IGMP querier without an address works only if the switch has one in that VLAN" % d["id"])
                rsp, member = num(g("igmp_maxresponse"), 1, 25), num(g("igmp_groupmembership"), 2, 3600)
                if rsp:
                    out.add("querier max-response-time %d" % rsp)
                every = (member - (rsp or 10)) // 2 if member else 0     # RFC 3376: membership = 2 x interval + response
                if every > (rsp or 10):
                    out.add("querier query-interval %d" % every)
            for k, v in c.items():
                m = re.match(r"^switch\.vlan\.%d\.igmp_mroute_(port|lag)(\.\d+)?$" % slot, k)
                for x in re.findall(r"\d+", v) if m else ():
                    if m.group(1) == "lag":
                        routers.add((d["id"], "Po" + x))
                    elif 1 <= int(x) <= len(ports):
                        routers.add((d["id"], lag_ports.get(ports[int(x) - 1], ports[int(x) - 1])))
        lines[d["id"]] = frozenset(out)
    return lines, queriers, routers


# --- what the switch runs ----------------------------------------------------------------------------------------------
def have_port(s, lines, keepalive):
    s.update({"voice": None, "lldp-med": frozenset(), "loop protection": keepalive, "egress limit": None,
              "802.1x": frozenset(l for l in lines if l.startswith(FAMILIES))})
    on, violation, top, macs = "switchport port-security" in lines, "shutdown", 1, set()
    for l in lines:
        w = l.split()
        if l.startswith("switchport voice vlan ") and w[3].isdigit():
            s["voice"] = int(w[3])
        elif l.startswith("no lldp med-tlv-select "):
            s["lldp-med"] |= set([w[3]])
        elif re.match(r"^(no )?keepalive( \d+)?$", l):
            s["loop protection"] = w[0] != "no" and w[-1] != "0"
        elif l.startswith("service-policy output "):
            s["egress limit"] = w[2]
        elif l.startswith("switchport port-security maximum ") and len(w) == 4:
            top = int(w[3])
        elif l.startswith("switchport port-security violation "):
            violation = w[3]
        elif l.startswith("switchport port-security mac-address ") and ios.mac(w[3]):
            macs.add((ios.mac(w[3]), int(w[5]) if len(w) > 5 and w[4] == "vlan" and w[5].isdigit() else None))
    s["mac filter"] = (on, violation, top, frozenset(macs))


XLAT = bytearray(b"dsfd;kfoA,.iyewrkldJKDHSUBsgvca69834ncxv9873254k;fg87")


def clear_key(words):
    """A RADIUS key as the running config shows it, in clear; None for one that cannot be read back (type 6)."""
    if len(words) == 1:
        return words[0]
    if words[0] == "7" and re.match(r"^\d\d([0-9A-Fa-f]{2})+$", words[1]):
        seed, raw = int(words[1][:2]), words[1][2:]
        return "".join(chr(int(raw[i:i + 2], 16) ^ XLAT[(seed + i // 2) % len(XLAT)]) for i in range(0, len(raw), 2))
    return words[1] if words[0] == "0" else None


def have_global(secs, order):
    g = {"limits": {}, "servers": {}, "group": None, "aaa": "aaa new-model" in secs, "authc": AUTHC in secs,
         "authz": AUTHZ in secs, "dot1x": SYSTEM in secs, "mab": MAB in secs, "querier": "ip igmp snooping querier" in secs,
         "silent": set(), "igmp": {}, "routers": set(), "loop recovery": "errdisable recovery cause loopback" in secs,
         "svi": any(t.startswith("interface Vlan") and any(l.startswith("ip address ") for l in secs[t]) for t in order)}
    for top in order:
        w, kids = top.split(), secs[top]
        if top.startswith("policy-map " + POLICY):
            m = [re.match(r"^shape average (\d+)$", l) for l in kids]
            g["limits"][w[1]] = ([int(x.group(1)) // 1000 for x in m if x] or [None])[0]
        elif top.startswith("radius server unifi-"):
            text = "\n".join(kids)
            a, k = re.search(r"address ipv4 (\S+) auth-port (\d+)", text), re.search(r"(?m)^key (.+)$", text)
            g["servers"][w[2]] = (a and a.group(1), a and int(a.group(2)), clear_key(k.group(1).split()) if k else "")
        elif top == GROUP:
            g["group"] = frozenset(kids)
        else:
            m = re.match(r"^(no )?ip igmp snooping vlan (\d+) (.+)$", top)
            if m and m.group(1) and m.group(3) == "querier":
                g["silent"].add(int(m.group(2)))
            elif m and m.group(3).startswith("mrouter interface "):
                g["routers"].add((int(m.group(2)), ios.short(m.group(3).split()[2])))
            elif m and not m.group(1):
                g["igmp"].setdefault(int(m.group(2)), set()).add(m.group(3))
    return g


# --- the difference ----------------------------------------------------------------------------------------------------
def before(w, h):
    """Lines that must come before the port's VLAN lines: a MAC filter is taken off first, IOS binds it to VLANs."""
    old, new = h.get("mac filter", OPEN), w.get("mac filter", OPEN)
    if "mac filter" not in w or old == new:
        return []
    out = ["no switchport port-security"] if old[0] else []
    return out + ["no switchport port-security mac-address " + secure(x) for x in sorted(old[3] - new[3], key=str)]


def secure(pair):
    return dotted(pair[0]) + (" vlan %d" % pair[1] if pair[1] else "")


def port_lines(w, h, add):
    """Calls add(setting, lines) for each setting that differs; run after the VLAN lines, before shutdown."""
    add("lldp-med", lambda v: ["%slldp med-tlv-select %s" % ("no " if t in v else "", t) for t in TLVS])
    add("loop protection", lambda v: ["keepalive 10" if v else "no keepalive"])
    old = h.get("egress limit")
    if not old or old.startswith(POLICY):      # someone else's output policy stays
        add("egress limit", lambda v: (["no service-policy output " + old] if old else []) + (["service-policy output " + v] if v else []))

    def mac_filter(v):
        lines = before(w, h)
        if not v[0]:
            return lines + ["no switchport port-security maximum", "no switchport port-security violation"]
        lines += ["switchport port-security maximum %d" % v[2], "switchport port-security violation " + v[1]]
        return lines + ["switchport port-security mac-address " + secure(x) for x in sorted(v[3] - h.get("mac filter", OPEN)[3], key=str)] + \
            ["switchport port-security"]
    add("mac filter", mac_filter)

    def dot1x(v):
        cur = h.get("802.1x", frozenset())
        gone = [f for f in FAMILIES if any(l.startswith(f) for l in cur) and not any(l.startswith(f) for l in v)]
        return ["no " + f for f in gone] + sorted(v - cur)
    add("802.1x", dot1x)


def group_lines(names, h):
    """The server group; RADIUS leaves through the management port when the switch has no address of its own."""
    vrf = [] if h["svi"] else ["ip vrf forwarding Mgmt-vrf", "ip radius source-interface GigabitEthernet0/0"]
    return ["server name " + n for n in sorted(names)] + vrf


def plan_dot1x(d, h):
    """(lines before the ports, lines after them, problem or None)."""
    if d is None:
        return [], [], None
    old = set(h["servers"])
    if not d["on"]:
        after = ["no " + SYSTEM, "no aaa authentication dot1x default"] if h["authc"] else []
        after += ["no " + AUTHZ] if h["authz"] else []
        after += ["no " + GROUP] if h["group"] is not None else []
        return [], after + ["no radius server " + n for n in sorted(old)], None
    if not h["aaa"]:
        return [], [], "802.1X waits for you: type `aaa new-model` yourself, it changes how people sign in to the switch"
    lines = []
    for n, (ip, port, key) in sorted(d["servers"].items()):
        cur = h["servers"].get(n)
        if not cur or cur[:2] != (ip, port) or cur[2] not in (key, None):
            lines += ["radius server " + n, " address ipv4 %s auth-port %d acct-port %d" % (ip, port, port + 1), " key 0 " + key, " exit"]
    group = group_lines(d["servers"], h)
    if h["group"] is None or set(group) != h["group"]:
        lines += [GROUP] + [" no " + l for l in sorted((h["group"] or frozenset()) - set(group))] + [" " + l for l in group] + [" exit"]
    lines += [l for l, there, wanted in ((AUTHC, h["authc"], True), (AUTHZ, h["authz"], d["dynvlan"]), (MAB, h["mab"], d["mab"]),
                                         (SYSTEM, h["dot1x"], True)) if wanted and not there]
    after = ["no " + AUTHZ] if h["authz"] and not d["dynvlan"] else []
    return lines, after + ["no radius server " + n for n in sorted(old - set(d["servers"]))], None


def plan_igmp(w, h, own_routers):
    lines, base = [], "ip igmp snooping vlan %d %s"
    for v, want in sorted(w["igmp"].items()):
        cur = h["igmp"].get(v, set())
        kinds = ("immediate-leave", "querier address", "querier max-response-time", "querier query-interval")
        for k in kinds:
            if any(l.startswith(k) for l in cur) and not any(l.startswith(k) for l in want):
                lines.append("no " + base % (v, k))
        lines += [base % (v, l) for l in sorted(want - cur)]
    if w["queriers"]:
        # The global querier runs in every VLAN that does not say `no`; turned off and on it forgets those, which is
        # also the only way IOS takes a VLAN's querier back while the VLAN has no live port.
        silent = (w["vlans"] | h["vlans"]) - w["queriers"] - set(range(1002, 1006))
        if h["silent"] & w["queriers"]:
            lines += ["no ip igmp snooping querier", "ip igmp snooping querier"] + ["no " + base % (v, "querier") for v in sorted(silent)]
        else:
            lines += (["ip igmp snooping querier"] if not h["querier"] else []) + \
                ["no " + base % (v, "querier") for v in sorted(silent - h["silent"])]
    elif h["querier"] and w["igmp"]:
        lines.append("no ip igmp snooping querier")
    lines += ["no " + base % (v, "mrouter interface " + p) for v, p in sorted((h["routers"] & own_routers) - w["routers"])]
    return lines + [base % (v, "mrouter interface " + p) for v, p in sorted(w["routers"] - h["routers"])]
