"""UniFi's interfaces, routes and system sections -> OpenWrt's /etc/config/{network,system,sqm}.

The access point half of this box (uow) puts the Wi-Fi into these networks. It knows them by the names that it gives them on a box of
its own: the interface `lan` on the bridge br-lan, and for VLAN 20 `uow20` on br-uow20. So UniFi's br0 and br20 get those names here."""
import ipaddress
import re

BRIDGE = re.compile(r"^br(\d{1,4})$")
EXTRA_NOTE = "WAN DHCP option %s is not supported; left out"


def quote(v):
    v = str(v)
    if re.search(r"[\x00-\x1f\x7f]", v):
        raise ValueError("control character in a setting")
    return "'" + v.replace("'", "'\\''") + "'"


class Uci:
    def __init__(self):
        self.lines = ["# Written from the settings in UniFi. Changes made here are lost."]

    def section(self, kind, sname=None, **options):
        self.lines.append("\nconfig %s%s" % (kind, " " + quote(sname) if sname else ""))
        for k, v in options.items():
            k = k.rstrip("_")
            if isinstance(v, (list, tuple)):
                self.lines += ["\tlist %s %s" % (k, quote(x)) for x in v]
            elif v is not None:
                self.lines.append("\toption %s %s" % (k, quote(int(v) if isinstance(v, bool) else v)))

    def text(self):
        return "\n".join(self.lines) + "\n"


class Network:
    def __init__(self, udapi, ports):
        """ports: see ports.json. "names" is {UniFi's name for a port: the name here}; "macs" the addresses on the label."""
        self.u, self.ports, self.notes = udapi, ports, []
        self.names, self.macs, self.compat = ports["names"], ports.get("macs") or {}, ports.get("compat")
        self.ifs = {i["identification"]["id"]: i for i in udapi.get("interfaces") or []}
        self.wan = self.find_wan()

    def real(self, n):
        """UniFi's name for an interface -> the name on this machine. A trailing + is iptables' wildcard."""
        base, dot, vlan = n.partition(".")
        if base in self.names:
            return self.names[base] + dot + vlan
        if BRIDGE.match(n):
            return "br-lan" if n == "br0" else "br-uow" + n[2:]
        if n == "ppp0":
            return "wanppp"
        if n.startswith("l2tp"):
            return "ppp*"
        n = n[:-1] + "*" if n.endswith("+") else n
        if not re.match(r"^[A-Za-z0-9_.-]{1,15}\*?$", n):
            raise ValueError("interface name %r" % n)
        return n

    def uci(self, n):
        """UniFi's name for a network -> the name of its section in /etc/config/network."""
        if n == self.wan:
            return "wan"
        return ("lan" if n == "br0" else "uow" + n[2:]) if BRIDGE.match(n) else self.real(n)

    def find_wan(self):
        for i in self.ifs.values():
            st = i.get("status") or {}
            if st.get("enabled") and (i["identification"]["type"] == "pppoe" or str(st.get("comment", "")).startswith("WAN")):
                return i["identification"]["id"]
        return None

    def wan_port(self):
        """The hardware port under the internet connection, whatever PPPoE or VLAN is on it."""
        i = self.ifs.get(self.wan) or {}
        return self.real((i.get("pppoe") or {}).get("interface", {}).get("id") or self.wan).split(".")[0]

    def wan_dns(self):
        return [d["address"] for d in (self.u.get("system") or {}).get("dnsServers") or [] if d.get("interface") == self.wan]

    def default_gateways(self):
        v4 = [g["address"] for g in (self.u.get("system") or {}).get("defaultGateway") or [] if g.get("version") == "v4"]
        v6 = [n["gateway"] for r in self.u.get("routes/static") or [] if r.get("destination") == "::/0"
              for n in r.get("nexthops") or [] if n.get("gateway")]
        return v4[:1], v6[:1]

    def switched(self):
        """The hardware ports that UniFi's switch settings (or a plain bridge) use."""
        out = []
        for i in self.ifs.values():
            for p in (i.get("switch") or {}).get("ports") or []:
                if p.get("enabled", True):
                    out.append(self.real(p["interface"]["id"]))
            for m in (i.get("bridge") or {}).get("interfaces") or []:
                out.append(self.real(m["id"]).split(".")[0])
        return [n for n in self.names.values() if n in out]

    def lan_networks(self):
        """[(real name, IPv4Interface, vlan)] of the networks with an address."""
        out = []
        for n, i in self.ifs.items():
            if i["identification"]["type"] == "bridge":
                for a in i.get("addresses") or []:
                    if a.get("type") == "static" and a.get("version") == "v4":
                        out.append((self.real(n), ipaddress.ip_interface(a["cidr"]), i["bridge"].get("id") or 1))
        return sorted(out, key=lambda x: x[2])

    def about(self):
        """The networks for the page and for UniFi's tables: [{id, dev, name, vlan, ip, first, last}], also those without an address."""
        out, dhcp = [], {}
        for d in (self.u.get("services") or {}).get("dhcpServers") or []:
            m = re.match(r"^net_(.*)_(br\d+)_", d.get("name") or "")
            for i in d.get("interfaces") or []:
                dhcp[i["id"]] = (m.group(1).replace("_", " ") if m else "", d)
        for n, i in self.ifs.items():
            if i["identification"]["type"] == "bridge" and BRIDGE.match(n):
                name, d = dhcp.get(n, ("", {}))
                v = i["bridge"].get("id") or int(n[2:])
                ip = [a["cidr"] for a in i.get("addresses") or [] if a.get("type") == "static" and a.get("version") == "v4"]
                out.append({"id": n, "dev": self.real(n), "name": i.get("name") or name or ("Default" if n == "br0" else "VLAN %d" % v), "vlan": v or 1,
                            "ip": ip[0] if ip else "", "first": d.get("rangeStart", ""), "last": d.get("rangeStop", ""), "relay": bool(d.get("relay"))})
        return sorted(out, key=lambda x: x["vlan"])

    def port_vlans(self):
        """{UniFi's name of a port: {dev, wan, on, own, tagged}}."""
        out = {n: {"dev": d, "wan": d == self.wan_port() if self.wan else False, "on": False, "own": None, "tagged": []} for n, d in self.names.items()}
        for i in self.ifs.values():
            for p in (i.get("switch") or {}).get("ports") or []:
                if p["interface"]["id"] in out:
                    out[p["interface"]["id"]].update(on=p.get("enabled", True), own=p.get("pvid"), tagged=sorted(v for v in p.get("vid") or [] if v != p.get("pvid")))
        return out

    # -- /etc/config/network --------------------------------------------------------------------------------------
    def network(self):
        c = Uci()
        c.section("interface", "loopback", device="lo", proto="static", ipaddr=["127.0.0.1/8"])
        c.section("globals", "globals", packet_steering=1)
        for n, i in sorted(self.ifs.items()):
            if i["identification"]["type"] == "bridge":
                self.bridge(c, self.uci(n), self.real(n), i)
            elif i["identification"]["type"] == "switch":
                self.switch(c, self.real(n), i["switch"])
            elif n != self.wan and str((i.get("status") or {}).get("comment", "")).startswith("WAN"):
                self.notes.append("a second internet connection (%s) is not supported" % n)
        if self.wan:
            self.wan_sections(c, self.ifs[self.wan])
        elif self.u.get("interfaces"):
            self.notes.append("UniFi sent no internet connection (WAN) for this gateway")
        self.wireguard(c)
        for r in self.u.get("routes/static") or []:
            self.route(c, r)
        return c.text()

    def switch(self, c, n, s):
        """The LAN ports as one switch: each has an untagged network (pvid) and may carry others tagged."""
        on = [p for p in s.get("ports") or [] if p.get("enabled", True)]
        c.section("device", None, name=n, type="bridge", ports=[self.real(p["interface"]["id"]) for p in on], bridge_empty=1,
                  vlan_filtering=1)
        vlans = {}
        for i in self.ifs.values():
            if i["identification"]["type"] == "vlan" and i["vlan"]["interface"]["id"] == n:
                vlans[int(i["vlan"]["id"])] = []
        for p in on:
            dev, own = self.real(p["interface"]["id"]), p.get("pvid")
            if own:
                vlans.setdefault(int(own), []).append(dev + ":u*")
            for v in p.get("vid") or []:
                if v != own:
                    vlans.setdefault(int(v), []).append(dev + ":t")
        for v, members in sorted(vlans.items()):
            c.section("bridge-vlan", None, device=n, vlan=v, ports=members or None)

    def bridge(self, c, section, n, i):
        members = [self.real(m["id"]) for m in i["bridge"].get("interfaces") or []]
        c.section("device", None, name=n, type="bridge", ports=members, bridge_empty=1, macaddr=self.macs.get("lan"),
                  mtu=(i.get("status") or {}).get("mtu"))
        addrs = [a["cidr"] for a in i.get("addresses") or [] if a.get("type") == "static" and a.get("cidr")]
        v4, v6 = [a for a in addrs if ":" not in a], [a for a in addrs if ":" in a]
        pd = (i.get("ipv6") or {}).get("dhcp6PDUseSize")
        c.section("interface", section, device=n, proto="static" if addrs or pd else "none", ipaddr=v4 or None, ip6addr=v6 or None,
                  ip6assign=pd, ip6hint="%x" % (i["bridge"].get("id") or 0) if pd else None,
                  disabled=1 if not (i.get("status") or {}).get("enabled", True) else None, delegate=0)

    def wan_sections(self, c, i):
        kind, dev = i["identification"]["type"], self.real(self.wan)
        st, v4, v6 = i.get("status") or {}, i.get("ipv4") or {}, i.get("ipv6") or {}
        addrs = i.get("addresses") or []
        dns = self.wan_dns()
        gw4, gw6 = self.default_gateways()
        common = dict(peerdns=0 if dns else 1, dns=dns or None, metric=10)    # should the network in front have the same addresses, the own side wins
        lower = self.ifs.get(self.wan.split(".")[0]) or {}
        mac = i["identification"].get("macOverride") or (lower.get("identification") or {}).get("macOverride")
        if kind == "pppoe":
            p = i["pppoe"]
            c.section("interface", "wan", proto="pppoe", device=self.real(p["interface"]["id"]), username=p.get("username"),
                      password=p.get("password"), mtu=st.get("mtu"), pppname="wanppp", ipv6=0, keepalive="5 10", **common)
            under = self.ifs.get(p["interface"]["id"].split(".")[0]) or {}
            mac = mac or (under.get("identification") or {}).get("macOverride")
            dev = self.real(p["interface"]["id"])
        else:
            dynamic = [a for a in addrs if a.get("version") == "v4" and a.get("type") == "dynamic"]
            static = [a["cidr"] for a in addrs if a.get("version") == "v4" and a.get("type") == "static"]
            if dynamic:
                opts = {"proto": "dhcp"}
                for o in v4.get("dhcpOptions") or []:
                    key = {60: "vendorid", 61: "clientid", 12: "hostname"}.get(o["optionNumber"])
                    if key == "clientid":
                        opts[key] = "00" + str(o["value"]).encode().hex()
                    elif key:
                        opts[key] = o["value"]
                    else:
                        self.notes.append(EXTRA_NOTE % o["optionNumber"])
            elif static:
                opts = {"proto": "static", "ipaddr": static, "gateway": gw4[0] if gw4 else None}
            else:
                opts = {"proto": "none"}
            c.section("interface", "wan", device=dev, mtu=st.get("mtu"), **dict(opts, **common))
        port = self.wan_port()
        for d, m in ((port, self.macs.get("wan")),) if not mac or dev == port else ((port, self.macs.get("wan")), (dev, mac)):
            if m or mac:
                c.section("device", None, name=d, macaddr=mac or m)
        for a in addrs:
            if a.get("version") == "v6" and a.get("type") == "dynamic":
                size = v6.get("dhcp6PDRequestSize", "auto") if v6.get("dhcp6PDRequestEnabled") else "no"
                c.section("interface", "wan6", device="@wan", proto="dhcpv6", reqaddress="try", reqprefix=size,
                          peerdns=0 if dns else 1)
            elif a.get("version") == "v6" and a.get("type") == "static":
                c.section("interface", "wan6", device="@wan", proto="static", ip6addr=[a["cidr"]], ip6gw=gw6[0] if gw6 else None)

    def wireguard(self, c):
        for s in self.u.get("vpn/wireguard/servers") or []:
            if not s.get("enabled", True):
                continue
            n = "wgsrv%s" % s["id"]
            c.section("interface", n, proto="wireguard", private_key=s["privateKey"], listen_port=s["port"],
                      addresses=s["interfaceIPs"])
            for p in s.get("remotePeers") or []:
                c.section("wireguard_" + n, None, description=p.get("name"), public_key=p["publicKey"],
                          preshared_key=p.get("presharedKey") or p.get("preSharedKey") or None,
                          allowed_ips=p.get("allowedIPs") or [], route_allowed_ips=1)

    def owner(self, gateway):
        """The UCI interface behind which a next hop lives."""
        g = ipaddress.ip_address(gateway)
        for n, i in self.ifs.items():
            for a in i.get("addresses") or []:
                if a.get("type") == "static" and a.get("cidr") and i["identification"]["type"] == "bridge" \
                        and g.version == ipaddress.ip_interface(a["cidr"]).version and g in ipaddress.ip_interface(a["cidr"]).network:
                    return self.uci(n)
        return "wan"

    def route(self, c, r):
        if not r.get("enabled", True) or r["destination"] in ("::/0", "0.0.0.0/0") and "WAN_DEFAULT" in r.get("description", ""):
            return
        kind = "route6" if ":" in r["destination"] else "route"
        metric = r.get("distance") if (r.get("distance") or 1) > 1 else None
        dest = str(ipaddress.ip_network(r["destination"], strict=False))
        if r["type"] == "blackhole":
            c.section(kind, None, interface="loopback", target=dest, type="blackhole", metric=metric)
            return
        for h in r.get("nexthops") or [r]:
            if h.get("gateway"):
                gw = str(ipaddress.ip_address(h["gateway"]))
                c.section(kind, None, interface=self.owner(gw), target=dest, gateway=gw, metric=metric)
            elif h.get("interface"):
                ifn = h["interface"]["id"] if isinstance(h["interface"], dict) else h["interface"]
                c.section(kind, None, interface=self.uci(ifn), target=dest, metric=metric)
            else:
                self.notes.append("route to %s has no gateway; left out" % dest)

    # -- the rest -------------------------------------------------------------------------------------------------
    def system(self, ubntconf=""):
        s = self.u.get("system") or {}
        ntp = ((self.u.get("services") or {}).get("ntpClient") or {})
        tz = re.search(r"(?m)^system\.timezone=(\S+)", ubntconf or "")
        c = Uci()
        c.section("system", None, hostname=re.sub(r"[^A-Za-z0-9-]", "-", s.get("hostname") or "gateway"),
                  timezone=tz.group(1) if tz else "UTC0", zonename=s.get("timezone") or "UTC", log_size=128,
                  compat_version=self.compat)   # how the flash is divided: without it OpenWrt takes no update of this box
        c.section("timeserver", "ntp", enabled=1 if ntp.get("enabled", True) else 0, enable_server=1,
                  server=ntp.get("ntpServers") or ["0.openwrt.pool.ntp.org", "1.openwrt.pool.ntp.org"])
        return c.text()

    def sqm(self):
        q = (self.u.get("qos/ip") or {}).get("global") or {}
        con, c = q.get("connectivity") or {}, Uci()
        if q.get("enabled") and con.get("interfaceID"):
            c.section("queue", "wan", enabled=1, interface=self.real(con["interfaceID"]), download=con.get("downloadSpeed") or 0,
                      upload=con.get("uploadSpeed") or 0, qdisc="cake", script="piece_of_cake.qos", linklayer="none")
        return c.text()

    def smart_queue(self):
        return bool(((self.u.get("qos/ip") or {}).get("global") or {}).get("enabled"))
