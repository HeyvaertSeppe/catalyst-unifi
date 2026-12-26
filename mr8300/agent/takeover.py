"""Takes over the settings of the gateway that this box replaces: they are in the UniFi controller, and with them this box can do the
same work from the moment the cables are moved, before UniFi manages it. What comes out (a "plan") goes through setup.config.

Nothing is changed in the controller. The name and password are used for the one sign-in and kept nowhere."""
import http.cookiejar
import ipaddress
import json
import re
import socket
import ssl
import time
import urllib.error
import urllib.parse
import urllib.request

NETS = ("corporate", "guest")
ICMP = {"icmp": "icmpType", "icmpv6": "icmpv6Type"}


class Refused(Exception):
    """With a sentence for the person who asked."""


class Controller:
    """UniFi Network, on a computer of your own (port 8443) or on a UniFi console (443, behind /proxy/network) or UniFi OS Server (11443)."""

    def __init__(self, address):
        m = re.match(r"^(?:https?://)?([A-Za-z0-9.-]+)(?::(\d{1,5}))?(?:/.*)?$", address.strip())
        if not m:
            raise Refused("Give the address of your UniFi controller, like 192.168.1.10")
        self.host, port = m.group(1), m.group(2)
        try:
            ip = ipaddress.ip_address(socket.gethostbyname(self.host))
        except (OSError, ValueError):
            raise Refused("There is no computer with the name %s" % self.host)
        # A controller makes its certificate itself, so there is nothing to compare it with. In your own network that is as good as
        # the browser's warning that you click away; to an address on the internet the password only goes with a real certificate.
        ctx = ssl.create_default_context()
        if ip.is_private:
            ctx.check_hostname, ctx.verify_mode = False, ssl.CERT_NONE
        self.token, self.base, self.root = "", "", ""
        self.jar = http.cookiejar.CookieJar()
        self.open = urllib.request.build_opener(urllib.request.ProxyHandler({}), urllib.request.HTTPSHandler(context=ctx),
                                                urllib.request.HTTPCookieProcessor(self.jar)).open
        self.ports = [int(port)] if port and port != "8080" else [8443, 443, 11443]

    def call(self, path, body=None, timeout=20, cookie=""):
        r = urllib.request.Request(self.base + path, None if body is None else json.dumps(body).encode(), {"Content-Type": "application/json"})
        for c in self.jar:
            if c.name == "csrf_token":
                self.token = c.value
        if self.token:
            r.add_header("X-Csrf-Token", self.token)
        if cookie:
            r.add_header("Cookie", cookie)
        try:
            with self.open(r, timeout=timeout) as f:
                self.token = f.headers.get("X-Csrf-Token") or self.token
                return f.status, json.loads(f.read(20 << 20) or b"null")
        except urllib.error.HTTPError as exc:
            self.token = exc.headers.get("X-Csrf-Token") or self.token
            try:
                return exc.code, json.loads(exc.read(100000))
            except ValueError:
                return exc.code, None

    def kind(self):
        """What is on this port: "network", the classic UniFi Network; "os", UniFi OS, with Network behind /proxy/network; "" when it
        may be UniFi OS too, but does not show it. OSError when nothing answers. The password goes nowhere yet."""
        for path, kind in (("/status", "network"), ("/proxy/network/status", "os")):
            try:
                status, a = self.call(path, timeout=6)
            except ValueError:          # UniFi OS answers every address that it does not know with its own page
                continue
            if isinstance(a, dict) and "rc" in (a.get("meta") or {}):
                if a["meta"].get("up") is False:
                    raise Refused("UniFi Network on %s is still starting. Try again in a minute" % self.host)
                return kind
            if kind == "os" and status == 401 and isinstance(a, dict) and "error" in a:     # sign in first: that is how UniFi OS says it
                return kind
        try:
            with self.open(self.base + "/", timeout=6) as f:
                return "os" if b"unifi" in f.read(1 << 20).lower() else ""
        except urllib.error.HTTPError:
            return ""

    def login(self, user, password, code=""):
        found, last = [], None
        for port in self.ports:
            self.base = "https://%s:%d" % (self.host, port)
            try:
                found.append((self.kind(), self.base))
            except OSError as exc:
                last = getattr(exc, "reason", None) or exc
        if not found:
            raise Refused("Nothing answers at %s. Is this the address of your UniFi controller? (%s)" % (self.host, re.sub(r"^\[Errno -?\d+\] ", "", str(last))))
        # what is surely UniFi goes first; of the others the port that only UniFi OS Server uses
        for kind, self.base in sorted(found, key=lambda f: (not f[0], not f[1].endswith(":11443"))):
            if self.enter(kind, user, password, code):
                return
        raise Refused("What answers at %s is not a UniFi controller. Does its address in the browser have a number at the end, like :8443? Then add that" % self.host)

    def enter(self, kind, user, password, code):
        """The one sign-in. False when there is no such thing on this port."""
        body = {"username": user, "password": password, "rememberMe": False}
        if kind == "network":
            self.root, self.path, path = "", "/api/logout", "/api/login"
            body.update({"strict": True}, **({"ubic_2fa_token": code} if code else {}))
        else:
            self.root, self.path, path = "/proxy/network", "/api/auth/logout", "/api/auth/login"
        try:
            status, a = self.call(path, body)
            if status == 499 and code and kind != "network":        # UniFi OS wants the code in a second step, with the cookie of the first
                cookie = str(((a or {}).get("data") or {}).get("mfaCookie") or "").split(";")[0]
                if re.match(r"^[\w-]+=[^\s;]+$", cookie):
                    status, a = self.call(path, dict(body, token=code), cookie=cookie)
                    if status == 499:
                        raise Refused("UniFi does not accept this code. Wait for the next one")
        except ValueError:
            return False
        except OSError as exc:
            raise Refused("The controller stopped answering: %s" % exc)
        if not isinstance(a, dict) or status in (404, 405):
            if status >= 500:
                raise Refused("UniFi on %s is still starting, or has a problem (%d). Try again in a minute" % (self.host, status))
            return False
        text = json.dumps(a).lower()
        if status == 200 and (kind != "network" or (a.get("meta") or {}).get("rc") == "ok"):
            return True
        if status == 499 or "2fa" in text or "mfa" in text:
            raise Refused("This account asks for a code (two-step sign-in). Fill in the code too, or make a local account in UniFi for this")
        if status == 429 or "limit" in text:
            raise Refused("Too many tries. UniFi wants you to wait a few minutes")
        raise Refused("UniFi does not accept this name and password" + ("" if kind == "network" else
                      ". Is it the account of ui.com? Then make a local account: in UniFi OS, Admins & Users, restricted to local access"))

    def logout(self):
        try:
            self.call(self.path, {}, timeout=5)
        except (OSError, ValueError):
            pass

    def get(self, path):
        """The classic API: a list of things."""
        try:
            status, a = self.call(self.root + path)
        except (OSError, ValueError) as exc:
            raise Refused("The controller stopped answering: %s" % exc)
        if isinstance(a, list):
            return a
        if isinstance(a, dict) and (a.get("meta") or {}).get("rc") == "ok":
            return a.get("data") or []
        if path.startswith("/v2/"):
            return []           # an older version without that part
        if status >= 500:
            raise Refused("UniFi Network on %s is still starting, or has a problem (%d). Try again in a minute" % (self.host, status))
        raise Refused("This account may not read the settings (%s). Use one that is an administrator" % path.split("/")[-1])


def read(address, user, password, code="", site=""):
    """-> {"sites": [...]} when there is a choice to make, else the plan."""
    c = Controller(address)
    c.login(user, password, code)
    try:
        sites = [{"id": s["name"], "name": s.get("desc") or s["name"]} for s in c.get("/api/self/sites")]
        if not site and len(sites) > 1:
            return {"sites": sites}
        site = site or sites[0]["id"]
        if site not in [s["id"] for s in sites]:
            raise Refused("There is no such site")
        one, two = "/api/s/%s/" % site, "/v2/api/site/%s/" % site
        d = {n: c.get(one + n) for n in ("rest/networkconf", "rest/portforward", "rest/routing", "rest/firewallrule", "rest/firewallgroup", "rest/user",
                                         "rest/wlanconf", "rest/setting", "rest/dynamicdns", "stat/device")}
        d.update({n: c.get(two + n) for n in ("static-dns", "trafficrules", "trafficroutes", "firewall-policies")})
    finally:
        c.logout()
    p = plan(d)
    p["from"].update(controller=c.host, site=[s["name"] for s in sites if s["id"] == site][0], time=int(time.time()))
    return p


def num(v, default=None):
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


def plan(d):
    """The controller's settings -> the plan. `later` is what only comes with UniFi's own configuration, after the adoption."""
    notes, later = [], []
    st = {s.get("key"): s for s in d["rest/setting"]}
    gws = [x for x in d["stat/device"] if x.get("type") in ("ugw", "uxg", "udm", "ucg")]
    gw = gws[0] if gws else {}
    nets = [n for n in d["rest/networkconf"] if n.get("enabled", True) is not False]
    out = {"from": {"name": gw.get("name") or gw.get("model") or "", "model": gw.get("model") or "", "mac": gw.get("mac") or "", "online": gw.get("state") == 1},
           "hostname": "", "notes": notes, "later": later, "missing": []}
    if not gw:
        notes.append("This site has no gateway in UniFi. These are the settings that a gateway would get.")
    out.update(wan(nets, gw, notes, later, out["missing"]))
    out.update(lan(d, nets, gw, st, notes))
    ids = {n["_id"]: n for n in out["networks"]}
    out["forwards"] = forwards(d["rest/portforward"], notes)
    out["routes"] = routes(d["rest/routing"], notes)
    out["groups"], out["rules"] = rules(d["rest/firewallgroup"], d["rest/firewallrule"], ids, out["wan"], notes)
    zone = [p for p in d["firewall-policies"] if not p.get("predefined") and p.get("enabled", True)]
    if zone:
        for n in out["networks"]:
            n["apart"] = True
        notes.append("Your firewall is the newer kind with zones. Until UniFi manages this box, every network only reaches the internet.")
        later.append("%d firewall policies" % len(zone))
    out["dns_records"] = [{"name": r["key"], "ip": r["value"]} for r in d["static-dns"]
                          if r.get("enabled", True) and r.get("record_type") == "A" and re.match(r"^[\w.-]+$", r.get("key", "")) and ip4(r.get("value"))]
    out["dns_records"] += [{"name": u["local_dns_record"], "ip": u["fixed_ip"]} for u in d["rest/user"]
                           if u.get("local_dns_record_enabled") and ip4(u.get("fixed_ip")) and re.match(r"^[\w.-]+$", u.get("local_dns_record") or "")]
    usg = st.get("usg") or {}
    if usg.get("upnp_enabled"):
        out["upnp"] = {"enabled": True, "NATPMP": bool(usg.get("upnp_nat_pmp_enabled")), "secureMode": bool(usg.get("upnp_secure_mode"))}
    out["wifi"] = [{"name": w.get("name", ""), "network": ids.get(w.get("networkconf_id"), {}).get("name", ""), "on": w.get("enabled", True)} for w in d["rest/wlanconf"]]
    count = lambda what, n: later.append("%d %s%s" % (n, what, "" if n == 1 else "s")) if n else None
    count("VPN connection", len([n for n in nets if n.get("purpose") in ("remote-user-vpn", "site-vpn", "vpn-client")]))
    count("traffic rule", len([r for r in d["trafficrules"] if r.get("enabled")]))
    count("policy-based route", len([r for r in d["trafficroutes"] if r.get("enabled")]))
    count("dynamic DNS name", len(d["rest/dynamicdns"]))
    if (st.get("ips") or {}).get("ips_mode") not in (None, "", "disabled"):
        notes.append("Intrusion detection (IDS/IPS) does not run on this box, also not after the adoption: it is too heavy for it.")
    for n in out["networks"]:
        n.pop("_id", None)
    return out


def ip4(v):
    try:
        return str(ipaddress.IPv4Address(v))
    except (ValueError, TypeError):
        return None


def wan(nets, gw, notes, later, missing):
    wans = sorted((n for n in nets if n.get("purpose") == "wan"), key=lambda n: n.get("wan_networkgroup") or "WAN")
    out = {"wan": "dhcp"}
    if len(wans) > 1:
        notes.append("There is a second internet connection (%s). This box uses only the first." % wans[1].get("name", "WAN2"))
    if not wans:
        return out
    w = wans[0]
    kind = w.get("wan_type") or "dhcp"
    if w.get("wan_vlan_enabled") and num(w.get("wan_vlan")):
        out["wan_vlan"] = num(w["wan_vlan"])
    if kind == "pppoe":
        out.update(wan="pppoe", pppoe_user=w.get("wan_username") or "", pppoe_password=w.get("x_wan_password") or "")
        if not out["pppoe_user"] or not out["pppoe_password"]:
            missing.append("pppoe")
    elif kind == "static" and ip4(w.get("wan_ip")) and ip4(w.get("wan_gateway")):
        size = ipaddress.IPv4Network("0.0.0.0/" + (w.get("wan_netmask") or "255.255.255.0")).prefixlen
        out.update(wan="static", wan_ip="%s/%d" % (w["wan_ip"], size), wan_gateway=w["wan_gateway"])
    elif kind not in ("dhcp", "disabled"):
        notes.append("The kind of internet connection (%s) is not one that this box can do. It starts with DHCP; see if that works for you." % kind)
    opts = [{"optionNumber": num(o.get("optionNumber")), "value": o["value"]} for o in w.get("wan_dhcp_options") or [] if num(o.get("optionNumber")) and o.get("value")]
    if opts:
        out["wan_options"] = opts
    dns = [w.get(k) for k in ("wan_dns1", "wan_dns2") if ip4(w.get(k))]
    if dns and w.get("wan_dns_preference") != "auto":
        out["wan_dns"] = ",".join(dns)
    if w.get("wan_type_v6") not in (None, "", "disabled"):
        later.append("IPv6")
    if w.get("wan_smartq_enabled"):
        later.append("smart queues")
    mac = w.get("mac_override") if w.get("mac_override_enabled") else ((gw.get("wan1") or {}).get("mac") or (gw.get("mac") if gw.get("type") == "ugw" else ""))
    if mac and re.match(r"^[0-9a-f][02468ace](:[0-9a-f]{2}){5}$", mac.lower()):
        out["wan_mac"] = mac.lower()
    return out


def lan(d, nets, gw, st, notes):
    out, own = [], {}
    chosen = (st.get("mdns") or {}).get("enabled_for_network_ids") if (st.get("mdns") or {}).get("enabled_for") == "some" else None
    used = {num(n.get("vlan")) for n in nets if n.get("vlan_enabled")}
    main = [n for n in nets if n.get("purpose") in NETS and not n.get("vlan_enabled") and (n.get("networkgroup") or "LAN") == "LAN"]
    if not main:
        raise Refused("This site has no network without a VLAN number; that one is the main network of a gateway")
    second = {o["ifname"]: o["networkgroup"] for o in gw.get("ethernet_overrides") or [] if o.get("ifname") and o.get("networkgroup")}
    for n in main[:1] + [n for n in nets if n not in main[:1]]:
        kind, vlan = n.get("purpose"), num(n.get("vlan")) if n.get("vlan_enabled") else None
        x = {"_id": n["_id"], "name": re.sub(r"[^\w .&+-]", "", n.get("name") or "")[:32] or "Network", "vlan": vlan, "cidr": None}
        if kind == "vlan-only" and vlan:
            out.append(x)
            continue
        if kind not in NETS or n.get("attr_hidden_id") == "ROUTE" or not n.get("ip_subnet"):
            continue
        if vlan is None and n is not main[0]:
            # The USG's second port (LAN2) has a network without a VLAN number. Here it gets one, and the port LAN 2 to itself.
            vlan = next(v for v in range(4000, 4090) if v not in used)
            used.add(vlan)
            x["vlan"], x["lan2"] = vlan, True
            own.setdefault("eth1", vlan)
            notes.append("%s was on the second LAN port of the old gateway. Here it is on LAN 2. In UniFi, give this network a VLAN number (%d for example) before "
                         "you adopt this box: a Gateway Max needs one." % (x["name"], vlan))
        if n.get("gateway_type") == "switch":
            notes.append("%s is routed by a switch; that stays as it is." % x["name"])
            out.append(x)
            continue
        i = ipaddress.IPv4Interface(n["ip_subnet"])
        x.update(cidr=str(i), guest=kind == "guest", apart=bool(n.get("network_isolation_enabled")), offline=n.get("internet_access_enabled") is False,
                 upnp=bool(n.get("upnp_lan_enabled")), mdns=n["_id"] in chosen if chosen is not None else bool(n.get("mdns_enabled")) and kind != "guest")
        if n.get("dhcp_relay_enabled"):
            x["relay"] = [r for r in n.get("dhcp_relay_servers") or [] if ip4(r)]
        elif n.get("dhcpd_enabled"):
            x["dhcp"] = dhcp(n)
        x["fixed"] = [{"mac": u["mac"], "ip": u["fixed_ip"], "name": u.get("name") or u.get("hostname") or ""} for u in d["rest/user"]
                      if u.get("use_fixedip") and u.get("network_id") == n["_id"] and ip4(u.get("fixed_ip")) and ipaddress.ip_address(u["fixed_ip"]) in i.network]
        out.append(x)
    if "WAN2" in second.values():
        notes.append("The port WAN2 of the old gateway has no place here.")
    return {"networks": out, "port_vlan": own}


def dhcp(n):
    d = {k: n[old] for k, old in (("start", "dhcpd_start"), ("stop", "dhcpd_stop")) if ip4(n.get(old))}
    d["lease"] = num(n.get("dhcpd_leasetime"), 86400)
    if n.get("dhcpd_dns_enabled"):
        d["dns"] = [n[k] for k in ("dhcpd_dns_1", "dhcpd_dns_2", "dhcpd_dns_3", "dhcpd_dns_4") if ip4(n.get(k))]
    if n.get("dhcpd_gateway_enabled") and ip4(n.get("dhcpd_gateway")):
        d["gateway"] = n["dhcpd_gateway"]
    if re.match(r"^[\w.-]+$", n.get("domain_name") or ""):
        d["domain"] = n["domain_name"]
    if ip4(n.get("dhcpd_unifi_controller")):
        d["unifiControllerIp"] = n["dhcpd_unifi_controller"]
    if n.get("dhcpd_boot_enabled") and n.get("dhcpd_boot_filename"):
        d["dhcpBoot"] = {"filename": n["dhcpd_boot_filename"], "serverIP": n.get("dhcpd_boot_server") or ""}
    opts = []
    for on, number, keys in (("dhcpd_ntp_enabled", 42, ("dhcpd_ntp_1", "dhcpd_ntp_2")), ("dhcpd_wins_enabled", 44, ("dhcpd_wins_1", "dhcpd_wins_2"))):
        v = [n[k] for k in keys if ip4(n.get(k))]
        if n.get(on) and v:
            opts.append({"optionNumber": number, "value": ",".join(v)})
    if n.get("dhcpd_tftp_server"):
        opts.append({"optionNumber": 66, "value": n["dhcpd_tftp_server"]})
    if n.get("dhcpd_wpad_url"):
        opts.append({"optionNumber": 252, "value": n["dhcpd_wpad_url"]})
    if opts:
        d["options"] = opts
    return d


def forwards(rows, notes):
    out = []
    for f in rows:
        if not f.get("enabled", True):
            continue
        name = re.sub(r"[^\w .&+-]", "", f.get("name") or "")[:40]
        src = f.get("src") or "any"
        try:
            to = str(ipaddress.IPv4Address(f["fwd"]))
            src = "" if src == "any" else ",".join(str(ipaddress.ip_network(x.strip(), strict=False)) if "-" not in x else x.strip() for x in src.split(","))
        except (KeyError, ValueError):
            notes.append("The port forward %s is not understood; UniFi sends it after the adoption." % name)
            continue
        if f.get("pfwd_interface") not in (None, "", "wan", "both", "all") or f.get("destination_ip") not in (None, "", "any"):
            notes.append("The port forward %s is not for the first internet connection; left out until the adoption." % name)
            continue
        out.append({"name": name, "proto": f.get("proto") or "tcp_udp", "port": f["dst_port"], "to": to, "toport": f.get("fwd_port") or f["dst_port"], "from": src})
    return out


def routes(rows, notes):
    out = []
    for r in rows:
        if not r.get("enabled", True) or r.get("type") != "static-route" or not r.get("static-route_network"):
            continue
        x = {"name": r.get("name") or "", "to": r["static-route_network"], "distance": num(r.get("static-route_distance"), 1)}
        if ":" in x["to"]:
            continue
        if r.get("static-route_type") == "blackhole":
            out.append(dict(x, blackhole=True))
        elif r.get("static-route_type") == "nexthop-route" and ip4(r.get("static-route_nexthop")):
            out.append(dict(x, via=r["static-route_nexthop"]))
        else:
            notes.append("The route %s to %s goes over an interface; UniFi sends it after the adoption." % (x["name"], x["to"]))
    return out


def rules(groups, rows, ids, wan_kind, notes):
    """Your own firewall rules, in the words of UniFi's configuration for a gateway (nft.py reads them)."""
    kinds = {"address-group": "address", "ipv6-address-group": "address", "port-group": "port"}
    gs = [{"id": g["_id"], "type": kinds[g["group_type"]], "entries": g.get("group_members") or []} for g in groups if g.get("group_type") in kinds]
    out, broken = [], 0
    for r in rows:
        if not r.get("enabled", True):
            continue
        chain = (r.get("ruleset") or "").replace("v6", "")
        action = {"accept": "RETURN", "drop": "DROP", "reject": "REJECT"}.get(r.get("action"))
        proto = (r.get("protocol_v6") if "v6" in (r.get("ruleset") or "") else r.get("protocol")) or "all"
        if not action or chain.split("_")[0] not in ("LAN", "WAN", "GUEST"):
            broken += 1
            continue
        x = {"chain": chain, "id": num(r.get("rule_index"), 20000), "target": action, "description": re.sub(r"[^\w .&+-]", "", r.get("name") or "")[:60],
             "log": bool(r.get("logging")), "ipVersion": "v6only" if "v6" in r.get("ruleset", "") else "v4only"}
        if proto not in ("all", ""):
            x["protocol"] = ("!" if r.get("protocol_match_excepted") else "") + proto
        if proto in ICMP and r.get("icmp_typename" if proto == "icmp" else "icmpv6_typename"):
            x[ICMP[proto]] = r["icmp_typename" if proto == "icmp" else "icmpv6_typename"]
        states = [s for s in ("new", "established", "related", "invalid") if r.get("state_" + s)]
        if states:
            x["connectionState"] = states
        if r.get("ipsec"):
            x["ipsecPolicy"] = {"match-ipsec": "match_inbound_ipsec", "match-none": "match_inbound_none"}.get(r["ipsec"], r["ipsec"])
        for side, key in (("src", "source"), ("dst", "destination")):
            e = {}
            if r.get(side + "_address"):
                e["address"] = r[side + "_address"]
            net = ids.get(r.get(side + "_networkconf_id"))
            if r.get(side + "_networkconf_id") and not net:
                e["unknown network"] = 1
            elif net and net.get("cidr"):
                i = ipaddress.IPv4Interface(net["cidr"])
                e["address"] = str(i.ip) if r.get(side + "_networkconf_type") == "ADDRv4" else str(i.network)
            if r.get(side + "_firewallgroup_ids"):
                e["sets"] = r[side + "_firewallgroup_ids"]
            if r.get(side + "_port"):
                e["port"] = r[side + "_port"]
            if side == "src" and r.get("src_mac_address"):
                e["mac"] = r["src_mac_address"]
            if e:
                x[key] = e
        out.append(x)
    if broken:
        notes.append("%d firewall rules are of a kind that only UniFi can send, after the adoption." % broken)
    return gs, out


def public(p):
    """The plan for the page: without passwords, and with counts in the place of long lists."""
    if not p:
        return None
    q = {k: v for k, v in p.items() if k not in ("pppoe_password", "groups", "rules")}
    q["rules"] = [{"name": r["description"], "chain": r["chain"], "action": {"RETURN": "allow", "DROP": "block", "REJECT": "block"}[r["target"]]} for r in p["rules"]]
    q["pppoe_password_set"] = bool(p.get("pppoe_password"))
    return q
