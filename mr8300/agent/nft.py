"""UniFi's firewall sections (compiled iptables-style chains, sets and NAT rules) -> one nftables table.

The controller already compiled the user's settings into chains, so this only re-writes each rule in nft's words.
A rule with something this file does not know never opens more than UniFi asked for: an accepting rule is left out,
a blocking rule blocks without the unknown condition. Both are reported in `notes`."""
import ipaddress
import re

TABLE = "gateway"
KNOWN = {"id", "target", "description", "enabled", "log", "protocol", "source", "destination", "connectionState",
         "ipVersion", "inInterface", "outInterface", "negateInInterface", "negateOutInterface", "icmpType", "icmpv6Type",
         "ipsecPolicy", "chain", "translation", "originId"}
ENDS = {"address", "port", "mac", "sets"}
IFSET = re.compile(r"^(?:(ALL|PRIMARY|KEY)_)?(ADDR|NET)v([46])_(.+)$")
FAMILY = {"v4only": [4], "v6only": [6], "both": [4, 6], None: [4, 6]}
PROTOCOLS = {"tcp", "udp", "icmp", "icmpv6", "esp", "ah", "gre", "sctp", "ipip", "ospf", "igmp", "vrrp", "udplite", "dccp"}
NUMBERS = {"ospf": "89", "igmp": "2", "vrrp": "112", "ipip": "4", "ipv6-icmp": "58"}
ICMP = {"any": None, "echo-request": "echo-request", "ping": "echo-request", "echo-reply": "echo-reply", "pong": "echo-reply",
        "destination-unreachable": "destination-unreachable", "source-quench": "source-quench", "redirect": "redirect",
        "time-exceeded": "time-exceeded", "ttl-exceeded": "time-exceeded", "parameter-problem": "parameter-problem",
        "timestamp-request": "timestamp-request", "timestamp-reply": "timestamp-reply",
        "router-advertisement": "router-advertisement", "router-solicitation": "router-solicitation",
        "address-mask-request": "address-mask-request", "address-mask-reply": "address-mask-reply"}
ICMP6 = {"any": None, "echo-request": "echo-request", "echo-reply": "echo-reply", "neighbor-solicitation": "nd-neighbor-solicit",
         "neighbour-solicitation": "nd-neighbor-solicit", "neighbor-advertisement": "nd-neighbor-advert",
         "neighbour-advertisement": "nd-neighbor-advert", "router-advertisement": "nd-router-advert",
         "router-solicitation": "nd-router-solicit", "redirect": "nd-redirect", "packet-too-big": "packet-too-big",
         "destination-unreachable": "destination-unreachable", "time-exceeded": "time-exceeded",
         "parameter-problem": "parameter-problem"}


class Unknown(ValueError):
    pass


def name(s):
    return "s_" + re.sub(r"\W", "_", s)


def chain(s):
    return "c_" + re.sub(r"\W", "_", s)


def quoted(s, limit=100):
    return '"%s"' % re.sub(r'[^ -!#-\[\]-~]', "", str(s))[:limit]


def family_of(address):
    return 6 if ":" in address else 4


def address(a):
    """An address, network or range, checked."""
    a = str(a).strip()
    if "-" in a:
        lo, hi = [str(ipaddress.ip_address(x.strip())) for x in a.split("-", 1)]
        return "%s-%s" % (lo, hi)
    return str(ipaddress.ip_network(a, strict=False)) if "/" in a else str(ipaddress.ip_address(a))


def ports(p):
    out = []
    for x in str(p).split(","):
        m = re.match(r"^\s*(\d+)(?:\s*[-:]\s*(\d+))?\s*$", x)
        if not m or int(m.group(2) or m.group(1)) > 65535:
            raise Unknown("port %s" % p)
        out.append(m.group(1) + ("-" + m.group(2) if m.group(2) else ""))
    return out


def braces(items):
    return items[0] if len(items) == 1 else "{ %s }" % ", ".join(items)


class Firewall:
    def __init__(self, udapi, real, devices, offload=True, closed=()):
        """`real` turns UniFi's interface name into this machine's; `devices` are the hardware ports (for offloading);
        `closed` are ports UniFi has no rules for (an unused port, the one below PPPoE or a WAN VLAN): nothing gets in."""
        self.u, self.real, self.devices, self.offload, self.closed = udapi, real, devices, offload, list(closed)
        self.notes, self.sets, self.ifsets = [], {}, {}
        for s in udapi.get("firewall/sets") or []:
            i = s["identification"]
            self.sets[i["name"]] = (i.get("type", "address"), s.get("entries") or [])
        # Hosts that dnsmasq adds to a set when a client looks them up; their content must outlive a reload.
        fwd = (udapi.get("services") or {}).get("dnsForwarder") or {}
        self.dns_sets = sorted({n for r in fwd.get("ipsets") or [] for n in r.get("ipsets") or []})
        # A guest portal is enforced by the access points; only they are told who logged in.
        self.portal = "authorized_guests"

    # -- matches --------------------------------------------------------------------------------------------------
    def iface(self, i, negate, word):
        n = i["id"] if isinstance(i, dict) else i
        return '%s %s"%s"' % (word, "!= " if negate else "", self.real(n))

    def in_set(self, ref, side, fam):
        neg, ref = ("!= ", ref[1:]) if ref.startswith("!") else ("", ref)
        ip = "ip" if fam == 4 else "ip6"
        m = IFSET.match(ref)
        if m:
            if int(m.group(3)) != fam:
                return None
            self.ifsets[ref] = (m.group(1) or "ALL", m.group(2), fam, self.real(m.group(4)))
            return "%s %saddr %s@%s" % (ip, side, neg, name(ref))
        kind, _ = self.sets.setdefault(ref, ("port" if "port" in ref else "address", []))
        if kind == "mac":
            if side != "s":
                raise Unknown("destination MAC set")
            return "ether saddr %s@%s" % (neg, name(ref))
        if kind == "port":
            return "th %sport %s@%s" % (side, neg, name(ref))
        if kind != "address":
            raise Unknown("set type %s" % kind)
        return "%s %saddr %s@%s_%d" % (ip, side, neg, name(ref), fam)

    def end(self, e, side, fam):
        """The conditions on one end of the traffic; None if the rule cannot apply to this family."""
        out = []
        for k in set(e or {}) - ENDS:
            raise Unknown("%s in source/destination" % k)
        a = (e or {}).get("address")
        if a:
            neg, a = ("!= ", a[1:]) if a.startswith("!") else ("", a)
            items = [address(x) for x in a.split(",")]
            mine = [x for x in items if family_of(x) == fam]
            if not mine:
                return None
            out.append("%s %saddr %s%s" % ("ip" if fam == 4 else "ip6", side, neg, braces(mine)))
        for ref in (e or {}).get("sets") or []:
            m = self.in_set(ref, side, fam)
            if m is None:
                return None
            out.append(m)
        if (e or {}).get("mac"):
            neg, m = ("!= ", e["mac"][1:]) if e["mac"].startswith("!") else ("", e["mac"])
            if side != "s" or not re.match(r"^(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$", m):
                raise Unknown("MAC %s" % m)
            out.append("ether saddr %s%s" % (neg, m.lower()))
        if (e or {}).get("port"):
            p = str(e["port"])
            neg, p = ("!= ", p[1:]) if p.startswith("!") else ("", p)
            out.append("th %sport %s%s" % (side, neg, braces(ports(p))))
        return out

    def protocol(self, p, need_ports):
        p = str(p or "all").lower()
        neg, p = ("!= ", p[1:]) if p.startswith("!") else ("", p)
        if p == "all":
            return ["meta l4proto { tcp, udp }"] if need_ports else []
        if p == "tcp_udp":
            return ["meta l4proto %s{ tcp, udp }" % neg]
        if p in ("ipv6-icmp", "icmp6"):
            p = "icmpv6"
        if p not in PROTOCOLS and not (p.isdigit() and int(p) < 256):
            raise Unknown("protocol %s" % p)
        return ["meta l4proto %s%s" % (neg, NUMBERS.get(p, p))]

    def matches(self, r, loose=False):
        """[(family, "conditions")] for a rule. loose: leave out what is not understood."""
        def attempt(fn, *a):
            try:
                return fn(*a)
            except (Unknown, ValueError) as exc:
                if loose:
                    return []
                raise Unknown(str(exc))
        extra = [k for k in r if k not in KNOWN and r[k] not in (None, False, [], {}, "")]
        if extra and not loose:
            raise Unknown("condition %s" % ", ".join(sorted(extra)))
        out = []
        for fam in FAMILY.get(r.get("ipVersion"), [4, 6]):
            src, dst = attempt(self.end, r.get("source"), "s", fam), attempt(self.end, r.get("destination"), "d", fam)
            if src is None or dst is None:
                continue
            m = []
            if r.get("inInterface"):
                m.append(self.iface(r["inInterface"], r.get("negateInInterface"), "iifname"))
            if r.get("outInterface"):
                m.append(self.iface(r["outInterface"], r.get("negateOutInterface"), "oifname"))
            m.append("meta nfproto ipv%d" % fam)
            m += attempt(self.protocol, r.get("protocol"), any(x.startswith("th ") for x in src + dst))
            for key, word, table in (("icmpType", "icmp", ICMP), ("icmpv6Type", "icmpv6", ICMP6)):
                t = r.get(key)
                if t:
                    if t not in table:
                        attempt(self.fail, "%s %s" % (key, t))
                    elif table[t]:
                        m.append("%s type %s" % (word, table[t]))
            if r.get("connectionState"):
                states = [s.lower() for s in r["connectionState"]]
                if set(states) - {"new", "established", "related", "invalid", "untracked"}:
                    attempt(self.fail, "connection state %s" % states)
                else:
                    m.append("ct state %s" % braces(states))
            pol = r.get("ipsecPolicy")
            if pol:
                word = {"match_inbound_ipsec": "meta secpath exists", "match_inbound_none": "meta secpath missing"}.get(pol)
                if word:
                    m.append(word)
                else:
                    attempt(self.fail, "ipsecPolicy %s" % pol)
            out.append((fam, " ".join(m + src + dst)))
        # The same conditions for both families without addresses need only one line.
        if len(out) == 2:
            a, b = [x[1].replace("meta nfproto ipv%d" % x[0], "").replace("  ", " ").strip() for x in out]
            if a == b:
                return [(None, a)]
        return out

    @staticmethod
    def fail(text):
        raise Unknown(text)

    # -- chains ---------------------------------------------------------------------------------------------------
    def filter_rules(self, c, names):
        cn, out = c["config"]["name"], []
        for r in sorted(c.get("rules") or [], key=lambda x: x["id"]):
            if r.get("enabled") is False:
                continue
            t = r.get("target", "")
            verdict = {"RETURN": "return", "ACCEPT": "accept", "DROP": "drop", "REJECT": "reject"}.get(t)
            if t in names:
                verdict = "jump " + chain(t)
            if verdict is None:
                self.notes.append("firewall: %s rule %s has an unknown action %s; left out" % (cn, r["id"], t))
                continue
            try:
                m = self.matches(r)
            except (Unknown, ValueError) as exc:
                blocks = verdict in ("drop", "reject")
                self.notes.append("firewall: %s rule %s (%s): %s is not supported; %s" % (
                    cn, r["id"], r.get("description", ""), exc,
                    "it blocks without that condition" if blocks else "the rule is left out"))
                if not blocks:
                    continue
                m = self.matches(r, loose=True)
            log = "log prefix %s " % quoted("[%s-%s-%s] " % (cn, r["id"], t[0]), 60) if r.get("log") else ""
            for _, cond in m:
                out.append(" ".join(x for x in (cond, "counter", log + verdict) if x)
                           + " comment " + quoted(r.get("description") or r["id"]))
        return out

    def nat_rules(self, want):
        out = []
        for r in sorted(self.u.get("firewall/nat") or [], key=lambda x: x["id"]):
            if r.get("enabled") is False or r.get("chain") != want:
                continue
            t, tr = r.get("target"), r.get("translation") or {}
            try:
                for fam, cond in self.matches(r):
                    fams = [fam] if fam else [4, 6]
                    ip = "ip" if fam == 4 else "ip6"
                    if t == "MASQUERADE":
                        verdict = "masquerade"
                    elif t in ("RETURN", "ACCEPT"):
                        verdict = "return"
                    elif t in ("DNAT", "SNAT"):
                        a, p = tr.get("address"), tr.get("port")
                        if a and family_of(a) not in fams:
                            continue
                        to = address(a) if a else ""
                        if p:
                            if "l4proto" not in cond:
                                cond += " meta l4proto { tcp, udp }"
                            to = ("[%s]" % to if ":" in to else to) + ":" + ports(p)[0]
                        verdict = "%s %s to %s" % (t.lower(), ip, to)
                    else:
                        raise Unknown("action %s" % t)
                    log = "log prefix %s " % quoted("[NAT-%s] " % r["id"], 60) if r.get("log") else ""
                    out.append(" ".join(x for x in (cond, "counter", log + verdict) if x)
                               + " comment " + quoted(r.get("description") or r["id"]))
            except (Unknown, ValueError) as exc:
                self.notes.append("NAT rule %s (%s): %s is not supported; left out" % (r["id"], r.get("description", ""), exc))
        return out

    def mss(self):
        out = []
        for i in self.u.get("interfaces") or []:
            for fam, key in ((4, "mssClamping"), (6, "mss6Clamping")):
                size = ((i.get("ipv%d" % fam) or {}).get(key) or {}).get("mssClampSize")
                if size:
                    for w in ("iifname", "oifname"):
                        out.append('meta nfproto ipv%d %s "%s" tcp flags syn / syn,rst tcp option maxseg size > %d '
                                   "tcp option maxseg size set %d" % (fam, w, self.real(i["identification"]["id"]), size, size))
        return out

    def helpers(self):
        on = ((self.u.get("firewall/settings") or {}).get("conntrackModules")) or {}
        known = {"ftp": ("tcp", 21), "tftp": ("udp", 69), "pptp": ("tcp", 1723), "sip": ("udp", 5060)}
        return [(k, known[k][0], known[k][1]) for k in sorted(known) if on.get(k)]

    # -- everything -----------------------------------------------------------------------------------------------
    def set_text(self):
        out = []

        def one(n, kind, entries, flags="interval"):
            e = ["set %s {" % n, "\ttype %s" % kind] + (["\tflags %s" % flags, "\tauto-merge"] if flags else [])
            return e + (["\telements = { %s }" % ", ".join(entries)] if entries else []) + ["}"]
        for n, (kind, entries) in sorted(self.sets.items()):
            if n == self.portal and not entries:
                out += one(name(n) + "_4", "ipv4_addr", ["0.0.0.0/0"]) + one(name(n) + "_6", "ipv6_addr", ["::/0"])
                continue
            try:
                if kind == "mac":
                    out += one(name(n), "ether_addr", [e.lower() for e in entries], None)
                elif kind == "port":
                    out += one(name(n), "inet_service", [p for e in entries for p in ports(e)])
                elif kind == "address":
                    good = [address(e) for e in entries]
                    out += one(name(n) + "_4", "ipv4_addr", [a for a in good if family_of(a) == 4])
                    out += one(name(n) + "_6", "ipv6_addr", [a for a in good if family_of(a) == 6])
            except (Unknown, ValueError) as exc:
                raise Unknown("firewall group %s: %s" % (n, exc))
        for n, (_, _, fam, _) in sorted(self.ifsets.items()):
            out += one(name(n), "ipv%d_addr" % fam, [])
        return out

    def text(self):
        chains = self.u.get("firewall/filter") or []
        names = {c["config"]["name"] for c in chains}
        cfg = {c["config"]["name"]: c for c in chains}
        for need in ("INPUT", "FORWARD", "WAN_LOCAL", "WAN_IN"):
            if need not in names:
                raise Unknown("the firewall from UniFi has no %s chain" % need)
        body = []
        for c in chains:
            n = c["config"]["name"]
            tail = ['log prefix "[%s-default] "' % n] if c["config"].get("logDefault") else []
            body.append((chain(n), self.filter_rules(c, names) + tail))
        policy = {n: (cfg[n]["config"].get("policy") or "ACCEPT").lower() for n in ("INPUT", "FORWARD", "OUTPUT") if n in cfg}
        offload = []
        if self.offload and self.devices:
            offload = ["flowtable fast {", "\thook ingress priority filter",
                       "\tdevices = { %s }" % ", ".join('"%s"' % d for d in self.devices), "\tcounter", "}"]
        pre, post = self.nat_rules("PREROUTING"), self.nat_rules("POSTROUTING")
        helpers = self.helpers()
        last = {"accept": "accept", "drop": "drop"}
        shut = ["iifname %s drop" % braces(['"%s"' % d for d in self.closed])] if self.closed else []
        fwd = shut + ["jump upnp_forward", "jump " + chain("FORWARD")]
        if offload and policy.get("FORWARD") == "accept":
            fwd.append("meta l4proto { tcp, udp } ct state established flow add @fast")
        base = [
            ("input", ["type filter hook input priority filter; policy drop;"], ["iifname lo accept"] + shut
             + ["jump " + chain("INPUT"), last[policy["INPUT"]]]),
            ("forward", ["type filter hook forward priority filter; policy drop;"], fwd + [last[policy["FORWARD"]]]),
            ("output", ["type filter hook output priority filter; policy accept;"],
             ["jump " + chain("OUTPUT")] if "OUTPUT" in cfg else []),
            ("mss", ["type filter hook forward priority mangle; policy accept;"], self.mss()),
            ("helpers", ["type filter hook prerouting priority filter; policy accept;"],
             ['%s dport %d ct helper set "h_%s"' % (p, port, h) for h, p, port in helpers]),
            ("prerouting", ["type nat hook prerouting priority dstnat; policy accept;"], pre + ["jump upnp_prerouting"]),
            ("postrouting", ["type nat hook postrouting priority srcnat; policy accept;"], ["jump upnp_postrouting"] + post),
            ("upnp_forward", [], []), ("upnp_prerouting", [], []), ("upnp_postrouting", [], [])]
        lines = ["# Written from the settings in UniFi. Changes made here are lost.",
                 "table inet %s" % TABLE, "delete table inet %s" % TABLE, "table inet %s {" % TABLE]
        inner = self.set_text() + offload
        for h, p, _ in helpers:
            inner += ["ct helper h_%s {" % h, '\ttype "%s" protocol %s' % (h, p), "}"]
        for n, rules in sorted(body):
            inner += ["chain %s {" % n] + ["\t" + r for r in rules] + ["}"]
        for n, head, rules in reversed(base):
            inner += ["chain %s {" % n] + ["\t" + r for r in head + rules] + ["}"]
        return "\n".join(lines + ["\t" + x for x in inner] + ["}", ""])

    def ifset_text(self):
        """For addrsets.sh: set, which addresses, ADDR or NET, family, interface."""
        return "".join("%s %s %s %d %s\n" % ((name(n),) + v) for n, v in sorted(self.ifsets.items()))
