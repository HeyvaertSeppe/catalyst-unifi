"""UniFi's services and VPN sections -> configuration files for dnsmasq, miniupnpd, avahi, OpenVPN, strongSwan, xl2tpd
and FreeRADIUS. Every function returns {path: text}; a service without a file is not started."""
import base64
import ipaddress
import re

import nft

ETC = "/etc/gateway/"
HEAD = "# Written from the settings in UniFi. Changes made here are lost.\n"
DH = {1: "modp768", 2: "modp1024", 5: "modp1536", 14: "modp2048", 15: "modp3072", 16: "modp4096", 17: "modp6144",
      18: "modp8192", 19: "ecp256", 20: "ecp384", 21: "ecp521", 25: "ecp192", 26: "ecp224"}
# Names UniFi may list that make no sense on this box: its own setup page and Ubiquiti's WiFiman.
NOT_OURS = {"setup.ui.com", "*.devices.wifiman.me"}


def safe(v, pattern=r"^[^\x00-\x1f\x7f\"\\]*$"):
    """Text that goes into a configuration file; refuses anything that could start a new line or end a quote."""
    v = str(v)
    if not re.match(pattern, v):
        raise ValueError("unusable character in %r" % v[:40])
    return v


def host(v):
    return safe(v, r"^[A-Za-z0-9_*.:-]+$")


class Services:
    def __init__(self, udapi, net):
        self.u, self.net, self.notes = udapi, net, []
        self.s = udapi.get("services") or {}

    def files(self):
        out = {}
        for part in (self.dns, self.upnp, self.mdns, self.openvpn, self.ipsec, self.radius):
            out.update(part())
        lldp = self.s.get("lldp") or {}
        if lldp.get("enabled"):
            self.notes.append("LLDP is not supported")
        if (self.s.get("idsIps") or {}).get("enabled"):
            self.notes.append("Intrusion detection is not possible on this hardware; it does not run")
        return out

    # -- DHCP and DNS ---------------------------------------------------------------------------------------------
    def dns(self):
        fwd = self.s.get("dnsForwarder") or {}
        lans = {n: net for n, net, _ in self.net.lan_networks()}
        o = [HEAD + "user=root\nbind-dynamic\ndomain-needed\nlocalise-queries\ndhcp-authoritative",
             "resolv-file=/tmp/resolv.conf.d/resolv.conf.auto", "dhcp-leasefile=/tmp/dhcp.leases", "cache-size=1000",
             "interface=lo"]
        ifs = [self.net.real(i["id"]) for i in fwd.get("listenInterfaces") or []]
        servers = [d for d in self.s.get("dhcpServers") or [] if d.get("enabled")]
        for d in servers:
            ifs += [self.net.real(i["id"]) for i in d.get("interfaces") or []]
        o += ["interface=" + i for i in sorted(set(ifs))]
        for v in self.u.get("vpn/wireguard/servers") or []:
            o.append("interface=wgsrv%s" % v["id"])
        if self.s.get("l2tpServer"):
            o.append("interface=ppp*")
        if self.u.get("vpn/openvpn/peers"):
            o.append("interface=tun*")
        if fwd.get("forwardBehavior") == "allServers":
            o.append("all-servers")
        first = sorted(lans.items())[0][1] if lans else None
        for r in fwd.get("hostRecords") or []:
            n = r["hostName"]
            if n in NOT_OURS:
                continue
            a = (r.get("address") or {}).get("address") or (str(first.ip) if first else None)
            if not a:
                continue
            ipaddress.ip_address(a)
            if n.startswith("*."):
                o.append("address=/%s/%s" % (host(n[2:]), a))
                continue
            names = [host(n)] + ([host(n.split(".")[0])] if r.get("registerNonQualified") and "." in n else [])
            o.append("host-record=%s,%s%s" % (",".join(names), a, ",%d" % r["ttl"] if r.get("ttl") else ""))
        for r in fwd.get("cnameRecords") or []:
            o.append("cname=%s,%s%s" % (host(r["aliasName"]), host(r["targetName"]), ",%d" % r["ttl"] if r.get("ttl") else ""))
        for r in fwd.get("domainForwards") or []:
            o.append("server=/%s/%s" % (host(r["domainName"]), ipaddress.ip_address(r["serverIp"])))
        for r in fwd.get("ipsets") or []:
            for h in r.get("hosts") or []:
                refs = ["%d#inet#%s#%s_%d" % (f, nft.TABLE, nft.name(n), f) for n in r["ipsets"] for f in (4, 6)]
                o.append("nftset=/%s/%s" % (host(h.lstrip("*.")), ",".join(refs)))
        done = {"listenInterfaces", "hostRecords", "cnameRecords", "domainForwards", "ipsets", "enabled", "forwardBehavior"}
        for k in sorted(set(fwd) - done):
            if fwd[k]:
                self.notes.append("DNS setting %s is not supported" % k)
        for d in servers:
            o += self.dhcp6(d) if d.get("ipVersion") == "v6" else self.dhcp4(d)
        return {ETC + "dnsmasq.conf": "\n".join(o) + "\n"}

    def dhcp4(self, d):
        tag, o = self.net.real(d["interfaces"][0]["id"]), []
        if d.get("relay"):
            return ["dhcp-relay=%s,%s" % (ipaddress.ip_address(p["localIp"]), ipaddress.ip_address(p["serverIp"]))
                    for p in d["relay"].get("ipPair") or []]
        mask = ipaddress.ip_network("0.0.0.0/%d" % int(d["ipv4Netmask"])).netmask
        start, stop = ipaddress.ip_address(d["rangeStart"]), ipaddress.ip_address(d["rangeStop"])
        o.append("dhcp-range=set:%s,%s,%s,%s,%d" % (tag, start, stop, mask, max(120, int(d.get("leaseTime") or 86400))))
        add = lambda n, v: o.append("dhcp-option=tag:%s,%s,%s" % (tag, n, v))
        if d.get("gatewayAddress"):
            add("option:router", ipaddress.ip_address(d["gatewayAddress"]))
        if d.get("dnsServers"):
            add("option:dns-server", ",".join(str(ipaddress.ip_address(x)) for x in d["dnsServers"]))
        if d.get("domain"):
            add("option:domain-name", host(d["domain"]))
            o.append("domain=%s,%s" % (host(d["domain"]), ipaddress.ip_network("%s/%s" % (start, d["ipv4Netmask"]), strict=False)))
        for x in d.get("options") or []:
            add(int(x["optionNumber"]), safe(x["value"]))
        if d.get("unifiControllerIp"):
            ip = ipaddress.IPv4Address(d["unifiControllerIp"])
            add(43, "01:04:" + ":".join("%02x" % b for b in ip.packed))
        b = d.get("dhcpBoot")
        if b and b.get("filename"):
            o.append("dhcp-boot=tag:%s,%s,,%s" % (tag, safe(b["filename"], r"^[^\x00-\x20,\"]+$"), host(b.get("serverIP") or "")))
        for x in d.get("staticLeases") or []:
            if not re.match(r"^(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$", x["id"]) or x["id"] == "00:00:00:00:00:00":
                continue
            for a in x.get("addresses") or []:
                o.append("dhcp-host=%s,%s" % (x["id"].lower(), ipaddress.ip_address(a)))
        return o

    def dhcp6(self, d):
        """SLAAC and DHCPv6 are both offered: every kind of client finds one it can use."""
        n = self.net.real(d["interfaces"][0]["id"])
        start, stop = str(ipaddress.ip_address(d["rangeStart"])), str(ipaddress.ip_address(d["rangeStop"]))
        plen, lease = int(d.get("ipv6PrefixLength") or 64), max(120, int(d.get("leaseTime") or 86400))
        o = ["dhcp-range=set:%s_6,%s,%s,%sslaac,%d,%d" % (
            n, start, stop, "constructor:%s," % n if start.startswith("::") else "", plen, lease)]
        ra = d.get("routerAdvertisement") or {}
        if ra.get("enable"):
            prio = {"high": "high,", "low": "low,"}.get(ra.get("priority"), "")
            o += ["enable-ra", "ra-param=%s,%s60,1800" % (n, prio)]
        if d.get("dnsServers"):
            o.append("dhcp-option=tag:%s_6,option6:dns-server,%s" % (
                n, ",".join("[%s]" % ipaddress.ip_address(x) for x in d["dnsServers"])))
        return o

    # -- UPnP, mDNS -----------------------------------------------------------------------------------------------
    def upnp(self):
        p = self.s.get("upnp") or {}
        lans = {n: net for n, net, _ in self.net.lan_networks()}
        ifs = [self.net.real(i["id"]) for i in p.get("lanInterfaces") or []]
        if not p.get("enabled") or not ifs or not self.net.wan:
            return {}
        yes = lambda b: "yes" if b else "no"
        o = [HEAD + "ext_ifname=" + self.net.real(self.net.wan)] + ["listening_ip=" + i for i in ifs]
        o += ["port=5000", "enable_upnp=yes", "enable_natpmp=" + yes(p.get("NATPMP")), "secure_mode=" + yes(p.get("secureMode")),
              "system_uptime=yes", "lease_file=/var/run/miniupnpd.leases", "friendly_name=Gateway",
              "uuid=6d0b5e52-6c3b-4b0e-9c57-5b1f0c0d2a11"]
        o += ["upnp_table_name=" + nft.TABLE, "upnp_nat_table_name=" + nft.TABLE, "upnp_forward_chain=upnp_forward",
              "upnp_nat_chain=upnp_prerouting", "upnp_nat_postrouting_chain=upnp_postrouting", "upnp_nftables_family_split=no"]
        for a in sorted(p.get("acl") or [], key=lambda x: x["id"]):
            word = {"deny": "deny", "allow": "allow"}[a["action"]]
            src = ipaddress.ip_network(a["source"], strict=False)
            o.append("%s %s %s %s" % (word, safe(a["externalPort"], r"^[\d-]+$"), src, safe(a["localPort"], r"^[\d-]+$")))
        for i in ifs:
            if i in lans:
                o.append("allow 1024-65535 %s 1024-65535" % lans[i].network)
        return {ETC + "miniupnpd.conf": "\n".join(o + ["deny 0-65535 0.0.0.0/0 0-65535"]) + "\n"}

    def mdns(self):
        m = self.s.get("mdns") or {}
        ifs = [self.net.real(i["id"]) for i in m.get("interfaces") or []]
        if not m.get("enabled") or len(ifs) < 2:       # one network: nothing to pass on
            return {}
        if m.get("reflectFilter"):
            self.notes.append("mDNS is passed between the networks for all services, not only the chosen ones")
        return {ETC + "avahi.conf": HEAD + "[server]\nallow-interfaces=%s\nuse-ipv4=yes\nuse-ipv6=yes\n"
                "[publish]\ndisable-publishing=yes\n[reflector]\nenable-reflector=yes\n" % ",".join(ifs)}

    # -- VPN ------------------------------------------------------------------------------------------------------
    def users(self):
        """The VPN users in UniFi's own RADIUS server: [(name, password)]."""
        r = self.s.get("radiusServer") or {}
        groups = {g["name"] for g in r.get("policyGroups") or [] if "vpn" in (g.get("allowedServiceTypes") or [])}
        return [(u["username"], u["password"]) for u in r.get("users") or []
                if r.get("enabled") and (not u.get("policyGroupNames") or groups & set(u["policyGroupNames"]))]

    def own_radius(self, profile, what):
        """Whether a RADIUS profile points at this gateway; an outside server is not supported for VPN users."""
        mine = {str(net.ip) for _, net, _ in self.net.lan_networks()} | {"127.0.0.1"}
        for p in self.u.get("services/radius-profiles") or []:
            if p["id"] == profile and any(a["address"] not in mine for a in p.get("authServers") or []):
                self.notes.append("%s: users on another RADIUS server are not supported; only users in UniFi can log in" % what)
        return True

    def openvpn(self):
        out = {}
        for p in self.u.get("vpn/openvpn/peers") or []:
            if not p.get("enabled", True):
                continue
            base, t = ETC + "openvpn/%s" % safe(p["id"], r"^\w+$"), p["tunnel"]
            o = [HEAD + "dev tun%s" % p["id"], "dev-type tun", "persist-key", "persist-tun", "keepalive 10 60", "verb 3",
                 "script-security 2", "cipher AES-256-CBC", "data-ciphers AES-256-GCM:AES-128-GCM:AES-256-CBC", "auth SHA1"]
            proto = "tcp" if str(t.get("protocol", "udp")).startswith("tcp") else "udp"
            auth = {a["method"]: a for a in p.get("authentication") or []}
            port = int(t["localPeer"]["port"])
            if p.get("mode") == "server" and "tls" in auth:
                tls = auth["tls"]
                net = ipaddress.ip_network(t["localPeer"]["endpointIP"], strict=False)
                files = {"ca": tls["rootCertificate"]["crt"], "cert": tls["localCertificate"]["crt"],
                         "key": tls["localCertificate"]["key"], "dh": tls.get("dhKey"), "tls-auth": tls.get("authKey")}
                o += ["mode server", "tls-server", "topology subnet", "proto %s-server" % proto if proto == "tcp" else "proto udp",
                      "port %d" % port, "server %s %s" % (net.network_address, net.netmask)]
                for k, v in files.items():
                    if v:
                        path = "%s.%s" % (base, k.replace("-", ""))
                        out[path] = base64.b64decode(v).decode("ascii")
                        o.append("%s %s%s" % (k, path, " 0" if k == "tls-auth" else ""))
                o += ['push "route %s %s"' % (n.network_address, n.netmask)
                      for n in map(ipaddress.ip_network, p.get("localNetworks") or [])]
                o += ['push "dhcp-option DNS %s"' % ipaddress.ip_address(d) for d in p.get("localDnsServers") or []]
                if p.get("redirectGateway"):
                    o.append('push "redirect-gateway def1"')
                if "radiusServer" in auth:
                    self.own_radius(auth["radiusServer"].get("radiusProfileID"), "OpenVPN")
                    o += ["verify-client-cert none", "username-as-common-name", "duplicate-cn",
                          "auth-user-pass-verify /usr/lib/gateway/vpn-login.sh via-file"]
            elif "sharedKey" in auth:
                key = safe(auth["sharedKey"]["keyData"], r"^[0-9a-fA-F]{512}$")
                out[base + ".secret"] = "-----BEGIN OpenVPN Static key V1-----\n%s\n-----END OpenVPN Static key V1-----\n" % (
                    "\n".join(key[i:i + 32] for i in range(0, 512, 32)))
                o += ["proto " + ("udp" if proto == "udp" else "tcp-client"), "lport %d" % port, "secret %s.secret" % base,
                      "allow-deprecated-insecure-static-crypto",
                      "ifconfig %s %s" % (ipaddress.ip_address(t["localPeer"]["endpointIP"]),
                                          ipaddress.ip_address(t["remotePeer"]["endpointIP"]))]
                o += ["remote %s %d" % (host(h["host"]), int(h["port"])) for h in t["remotePeer"].get("hostsList") or []]
                o += ["route %s %s" % (n.network_address, n.netmask) for n in map(ipaddress.ip_network, p.get("remoteNetworks") or [])]
                o = [x for x in o if not x.startswith("data-ciphers")]
            else:
                self.notes.append("OpenVPN %s: this kind (%s) is not supported" % (p.get("name"), p.get("mode")))
                continue
            out[base + ".conf"] = "\n".join(o) + "\n"
        return out

    def proposal(self, c):
        enc = {"aes128gcm": "aes128gcm16", "aes256gcm": "aes256gcm16", "aes128gcm128": "aes128gcm16",
               "aes256gcm128": "aes256gcm16"}.get(c["encryption"], safe(c["encryption"], r"^\w+$"))
        parts = [enc] + ([] if "gcm" in enc and "ike" not in c else [safe(c["hash"], r"^\w+$")])
        return "-".join(parts + ([DH[int(c["dhGroup"])]] if c.get("dhGroup") else []))

    def ipsec(self):
        out, conns, secrets = {}, [], []
        for n, s in enumerate(self.u.get("vpn/ipsec/site-to-site") or []):
            if not s.get("enabled", True):
                continue
            if s.get("type") != "tunnel":
                self.notes.append("IPsec: %s mode is not supported; only policy-based tunnels" % s.get("type"))
                continue
            i, peer = "site%d" % n, host(s["remotePeer"])
            ike = ",".join(self.proposal(dict(c, ike=1)) for c in s["ikeCiphers"])
            esp = ",".join(self.proposal(c) for c in s["espCiphers"])
            me = s.get("localIdentifier") or s.get("localID")
            him = s.get("remoteIdentifier") or s.get("remoteID") or (peer if peer not in ("%any", "0.0.0.0") else None)
            tests = ["\t\t\tc%d {\n\t\t\t\tlocal_ts = %s\n\t\t\t\tremote_ts = %s\n\t\t\t\tesp_proposals = %s\n\t\t\t\tlife_time = %ds\n"
                     "\t\t\t\trekey_time = %ds\n\t\t\t\tstart_action = %s\n\t\t\t\tdpd_action = %s\n\t\t\t\tclose_action = start\n\t\t\t}" % (
                         0, ",".join(str(ipaddress.ip_network(x)) for x in s["localSubnets"]),
                         ",".join(str(ipaddress.ip_network(x)) for x in s["remoteSubnets"]), esp, int(s["espLifetime"]),
                         int(s["espLifetime"]) * 9 // 10, "start" if s.get("startupAction") == "start" else "trap",
                         {"restart": "restart", "clear": "clear"}.get(s.get("dpdAction"), "trap"))]
            conns.append("\t%s {\n\t\tversion = %s\n\t\tremote_addrs = %s\n\t\tproposals = %s\n\t\trekey_time = %ds\n\t\tdpd_delay = %ds\n"
                         "\t\tdpd_timeout = %ds\n\t\taggressive = %s\n\t\tfragmentation = %s\n\t\tkeyingtries = 0\n\t\tlocal {\n\t\t\tauth = psk\n%s\t\t}\n"
                         "\t\tremote {\n\t\t\tauth = psk\n%s\t\t}\n\t\tchildren {\n%s\n\t\t}\n\t}" % (
                             i, {"v1": 1, "v2": 2}.get(s.get("ikeVersion"), 0), peer, ike, int(s["ikeLifetime"]) * 9 // 10,
                             int(s.get("dpdDelay") or 30), int(s.get("dpdTimeout") or 120), "yes" if s.get("aggressiveMode") else "no",
                             "yes" if s.get("fragmentation", "yes") == "yes" else "no",
                             "\t\t\tid = %s\n" % host(me) if me else "", "\t\t\tid = %s\n" % host(him) if him else "", "\n".join(tests)))
            secrets.append("\tike-%s {\n%s\t\tsecret = 0s%s\n\t}" % (
                i, "\t\tid = %s\n" % host(him) if him else "", base64.b64encode(s["preSharedKey"].encode()).decode()))
        l2 = self.s.get("l2tpServer") or {}
        if l2.get("enabled"):
            conns.append("\tl2tp {\n\t\tversion = 1\n\t\tproposals = aes256-sha256-modp2048,aes256-sha1-modp2048,aes256-sha256-ecp384,"
                         "aes128-sha256-ecp256%s\n\t\tencap = no\n\t\trekey_time = 0s\n\t\tlocal {\n\t\t\tauth = psk\n\t\t}\n\t\tremote {\n\t\t\tauth = psk\n"
                         "\t\t\tid = %%any\n\t\t}\n\t\tchildren {\n\t\t\tl2tp {\n\t\t\t\tmode = transport\n\t\t\t\tlocal_ts = dynamic[udp/1701]\n"
                         "\t\t\t\tremote_ts = dynamic[udp]\n\t\t\t\tesp_proposals = aes256-sha256,aes256-sha1,aes128-sha1%s\n"
                         "\t\t\t\trekey_time = 0s\n\t\t\t\tdpd_action = clear\n\t\t\t}\n\t\t}\n\t\tdpd_delay = 30s\n\t}" % (
                             (",3des-sha1-modp1024,aes128-sha1-modp1024", ",3des-sha1") if l2.get("allowWeakCiphers") else ("", "")))
            secrets.append("\tike-l2tp {\n\t\tsecret = 0s%s\n\t}" % base64.b64encode(l2["preSharedKey"].encode()).decode())
            out.update(self.l2tp(l2))
        if conns:
            out["/etc/swanctl/conf.d/gateway.conf"] = HEAD + "connections {\n%s\n}\nsecrets {\n%s\n}\n" % (
                "\n".join(conns), "\n".join(secrets))
        return out

    def l2tp(self, l2):
        self.own_radius(l2.get("radiusProfileID"), "L2TP")
        users = self.users()
        if not users:
            self.notes.append("L2TP: no users. Make them in UniFi: Settings, Profiles, RADIUS")
        ip = lambda k: ipaddress.ip_address(l2[k]["address"])
        dns = [ipaddress.ip_address(d["address"]) for d in l2.get("dnsServers") or []]
        ppp = ["name l2tp", "auth", "require-mschap-v2", "refuse-pap", "refuse-chap", "refuse-mschap", "nodefaultroute",
               "noipv6", "mtu 1400", "mru 1400", "lcp-echo-interval 20", "lcp-echo-failure 4", "idle %d" % int(l2.get("idle") or 1800),
               "nobsdcomp", "nodeflate", "nomppe"] + ["ms-dns %s" % d for d in dns[:2]]
        return {ETC + "xl2tpd.conf": "[global]\nport = 1701\naccess control = no\n[lns default]\nip range = %s-%s\nlocal ip = %s\n"
                "require authentication = yes\nname = l2tp\npppoptfile = %sl2tp.options\nlength bit = yes\n" % (
                    ip("rangeStart"), ip("rangeStop"), ip("tunnelIP"), ETC),
                ETC + "l2tp.options": "\n".join(ppp) + "\n",
                "/etc/ppp/chap-secrets": HEAD + "".join('"%s" l2tp "%s" *\n' % (safe(u), safe(p)) for u, p in users)}

    def radius(self):
        r = self.s.get("radiusServer") or {}
        out = {}
        if self.users():
            out[ETC + "vpn-users"] = "".join("%s\t%s\n" % (safe(u, r"^[^\x00-\x1f\t]+$"), safe(p, r"^[^\x00-\x1f\t]+$"))
                                             for u, p in self.users())
        if not r.get("enabled"):
            return out
        clients = "".join('client c%d {\n\tipaddr = %s\n\tsecret = "%s"\n}\n' % (
            n, ipaddress.ip_network(c["address"], strict=False), safe(c["secret"])) for n, c in enumerate(r.get("clients") or []))
        users = ""
        for u in r.get("users") or []:
            reply = []
            if u.get("tunnelType") and r.get("tunneledReply", True):
                reply += ["Tunnel-Type = %d" % u["tunnelType"], "Tunnel-Medium-Type = %d" % (u.get("tunnelMediumType") or 6)]
            vlan = u.get("vlan") or u.get("tunnelPrivateGroupId") or u.get("vlanId")
            if vlan:
                reply.append('Tunnel-Private-Group-Id = "%d"' % int(vlan))
            users += '"%s" Cleartext-Password := "%s"\n%s\n' % (
                safe(u["username"]), safe(u["password"]), "".join("\t%s%s\n" % (x, "," if n < len(reply) - 1 else "")
                                                                  for n, x in enumerate(reply)))
        out[ETC + "radius/clients.conf"] = HEAD + clients
        out[ETC + "radius/users"] = HEAD + users
        out[ETC + "radius/ports"] = "auth=%d\nacct=%d\n" % (int(r.get("authPort") or 1812), int(r.get("acctPort") or 1813))
        return out

    # -- dynamic DNS: done by the agent itself --------------------------------------------------------------------
    def ddns(self):
        d = self.s.get("ddns") or {}
        return [c for c in d.get("clients") or []] if d.get("enabled") else []
