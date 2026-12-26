"""The configuration as long as UniFi has not sent one: a plain router with DHCP, or the settings of the gateway that this box replaces
(takeover.py). Both are written in UniFi's own format, so that they take the same road as UniFi's settings."""
import copy
import ipaddress
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
LAST4, LAST6 = 2147483647, 2147483646
LOCAL_TEST = {"name": "Test VLAN", "vlan": 20, "cidr": "192.168.78.1/24", "dhcp": {}}


def lan_range(lan):
    """A DHCP range that leaves room for fixed addresses, and never has the gateway itself in it."""
    net = lan.network
    first, last = net.network_address + max(2, min(net.num_addresses // 8, 100)), net.broadcast_address - 1
    if first <= lan.ip <= last:
        first, last = (lan.ip + 1, last) if int(last) - int(lan.ip) >= int(lan.ip) - int(first) else (first, lan.ip - 1)
    return str(first), str(last)


def wan_check(s):
    """The start settings from the page, checked: {lan_ip, wan, wan_vlan, ...}. Raises ValueError with a sentence for people."""
    out = {}
    s = {k: v.strip() if isinstance(v, str) else v for k, v in s.items() if v not in (None, "")}
    try:
        lan = ipaddress.IPv4Interface(s.get("lan_ip") or "192.168.77.1/24")
    except ValueError:
        raise ValueError("The address of the box must look like 192.168.77.1/24")
    if not 8 <= lan.network.prefixlen <= 29 or lan.ip in (lan.network.network_address, lan.network.broadcast_address) or not lan.is_private:
        raise ValueError("The address of the box must be a private one, like 192.168.77.1/24")
    if s.get("lan_ip"):
        out["lan_ip"] = str(lan)
    out["wan"] = s.get("wan") or "dhcp"
    if out["wan"] not in ("dhcp", "pppoe", "static"):
        raise ValueError("Unknown kind of internet connection")
    if s.get("wan_vlan"):
        if not str(s["wan_vlan"]).isdigit() or not 1 <= int(s["wan_vlan"]) <= 4094:
            raise ValueError("The VLAN of the provider is a number from 1 to 4094")
        out["wan_vlan"] = int(s["wan_vlan"])
    if out["wan"] == "pppoe":
        if not s.get("pppoe_user") or not s.get("pppoe_password"):
            raise ValueError("PPPoE needs the user name and the password of your provider")
        out.update(pppoe_user=s["pppoe_user"], pppoe_password=s["pppoe_password"])
    try:
        if out["wan"] == "static":
            ip = ipaddress.IPv4Interface(s.get("wan_ip") or "")
            gw = ipaddress.IPv4Address(s.get("wan_gateway") or "")
            if gw not in ip.network or ip.network.prefixlen > 31:
                raise ValueError
            out.update(wan_ip=str(ip), wan_gateway=str(gw))
        if s.get("wan_dns"):
            out["wan_dns"] = ",".join(str(ipaddress.ip_address(x.strip())) for x in s["wan_dns"].split(","))
    except ValueError:
        raise ValueError("A fixed internet address needs an address like 203.0.113.5/24, its gateway in the same network, and DNS servers like 1.1.1.1")
    if out["wan"] == "static" and ipaddress.IPv4Interface(out["wan_ip"]).network.overlaps(lan.network):
        raise ValueError("The internet side and your own network cannot have the same addresses")
    if s.get("wan_mac"):
        if not re.match(r"^[0-9a-f][02468ace](:[0-9a-f]{2}){5}$", s["wan_mac"].lower()):
            raise ValueError("A MAC address looks like 02:11:22:33:44:55")
        out["wan_mac"] = s["wan_mac"].lower()
    return out


def rename(x, old, new):
    if isinstance(x, dict):
        return {k: rename(v, old, new) for k, v in x.items()}
    if isinstance(x, list):
        return [rename(v, old, new) for v in x]
    return x.replace(old, new) if isinstance(x, str) and re.search(r"\b%s\b" % re.escape(old), x.replace("_", " ")) else x


def iface(n, kind, **k):
    return dict({"identification": {"id": n, "type": kind}, "status": {"enabled": True}}, **k)


def config(s, ports):
    """s: the start settings (wan_check), and for a takeover also networks, forwards, rules and so on (takeover.py)."""
    with open(os.path.join(HERE, "default.json")) as f:
        c = json.load(f)
    lans, wanport = [n for n in sorted(ports["names"]) if n != ports["wan_name"]], ports["wan_name"]
    c = rename(c, "eth1", wanport)
    c["interfaces"] = [i for i in c["interfaces"] if i["identification"]["type"] in ("loopback",) or i["identification"]["id"] == wanport]
    nets = copy.deepcopy(s.get("networks") or [{"name": "LAN", "vlan": None, "cidr": s.get("lan_ip") or ports["lan_ip"], "dhcp": {}}])
    if s.get("test"):
        nets.append(dict(LOCAL_TEST))
    if s.get("hostname"):
        c["system"]["hostname"] = s["hostname"]
    lan_side(c, nets, lans, s)
    wan_side(c, s, wanport)
    rules(c, nets, s)
    return copy.deepcopy({"udapi": c, "ubntconf": s.get("ubntconf") or ""})


def lan_side(c, nets, lans, s):
    vlans = [n["vlan"] for n in nets if n.get("vlan")]
    own = {k: v for k, v in (s.get("port_vlan") or {}).items() if v in vlans}
    if s.get("test"):
        own[lans[-1]] = LOCAL_TEST["vlan"]
    c["interfaces"] += [iface(n, "ethernet") for n in lans]
    c["interfaces"].append(iface("switch0", "switch", switch={"vlanEnabled": True, "ports": [
        {"enabled": True, "interface": {"id": n}, "pvid": own.get(n, 1), "vid": [v for v in vlans if v != own.get(n)] + ([1] if n in own else [])}
        if n not in own or not s.get("test") else {"enabled": True, "interface": {"id": n}, "pvid": own[n]} for n in lans]}))
    dhcp, fwd = [], c["services"]["dnsForwarder"]
    fwd["listenInterfaces"], fwd["hostRecords"] = [], []
    for n in nets:
        v = n.get("vlan") or 0
        c["interfaces"].append(iface("switch0.%d" % (v or 1), "vlan", vlan={"id": v or 1, "interface": {"id": "switch0"}}))
        b = iface("br%d" % v, "bridge", addresses=[], bridge={"interfaces": [{"id": "switch0.%d" % (v or 1)}], "id": v})
        b["name"] = n["name"]
        c["interfaces"].append(b)
        if not n.get("cidr"):
            continue
        lan = ipaddress.IPv4Interface(n["cidr"])
        b["status"]["comment"] = "LAN"
        b["addresses"] = [{"type": "static", "cidr": str(lan), "version": "v4"}]
        fwd["listenInterfaces"].append({"id": "br%d" % v})
        if not v:
            fwd["hostRecords"].append({"hostName": "gateway.lan", "address": {"address": str(lan.ip)}, "registerNonQualified": True})
        d = n.get("dhcp")
        one = {"enabled": True, "interfaces": [{"id": "br%d" % v}], "name": "net_%s_br%d_" % (n["name"], v), "ipVersion": "v4"}
        if n.get("relay"):
            dhcp.append(dict(one, relay={"ipPair": [{"localIp": str(lan.ip), "serverIp": r} for r in n["relay"]]}))
        elif d is not None:
            first, last = lan_range(lan)
            dhcp.append(dict(one, ipv4Netmask=lan.network.prefixlen, rangeStart=d.get("start") or first, rangeStop=d.get("stop") or last,
                             leaseTime=d.get("lease") or 86400, dnsServers=d.get("dns") or [str(lan.ip)], domain=d.get("domain") or "lan",
                             gatewayAddress=d.get("gateway") or str(lan.ip), options=d.get("options") or [],
                             staticLeases=[{"id": f["mac"], "addresses": [f["ip"]]} for f in n.get("fixed") or []],
                             **{k: d[k] for k in ("unifiControllerIp", "dhcpBoot") if d.get(k)}))
    fwd["hostRecords"] += [{"hostName": r["name"], "address": {"address": r["ip"]}} for r in s.get("dns_records") or []]
    c["services"]["dhcpServers"] = dhcp
    named = lambda key: [{"id": "br%d" % (n.get("vlan") or 0)} for n in nets if n.get(key) and n.get("cidr")]
    if s.get("upnp"):
        c["services"]["upnp"] = dict(s["upnp"], lanInterfaces=named("upnp"))
    if named("mdns"):
        c["services"]["mdns"] = {"enabled": True, "interfaces": named("mdns")}
    c["routes/static"] = [dict({"destination": r["to"], "distance": r.get("distance") or 1, "enabled": True, "description": "STATIC_ROUTE"},
                               **({"type": "blackhole", "nexthops": [{}]} if r.get("blackhole") else {"type": "unicast", "nexthops": [{"gateway": r["via"]}]}))
                          for r in s.get("routes") or []]


def wan_side(c, s, eth):
    kind, vlan = s.get("wan") or "dhcp", s.get("wan_vlan")
    port = "%s.%s" % (eth, vlan) if vlan else eth
    top = "ppp0" if kind == "pppoe" else port
    if top != eth:
        renamed = rename({k: v for k, v in c.items() if k != "interfaces"}, eth, top)
        c.update(renamed)
        c["interfaces"] = [i for i in c["interfaces"] if i["identification"]["id"] != eth] + [iface(eth, "ethernet")]
        w = {"identification": {"id": top, "type": "pppoe" if kind == "pppoe" else "vlan"}, "addresses": []}
        if kind == "pppoe":
            if vlan:
                c["interfaces"].append(iface(port, "vlan", vlan={"id": int(vlan), "interface": {"id": eth}}))
            w.update(status={"enabled": True, "comment": "WAN", "mtu": 1492}, ipv4={"mssClamping": {"mssClampSize": 1452}},
                     pppoe={"id": 0, "interface": {"id": port}, "username": s["pppoe_user"], "password": s["pppoe_password"]})
        else:
            w.update(status={"enabled": True, "comment": "WAN"}, vlan={"id": int(vlan), "interface": {"id": eth}})
        c["interfaces"].append(w)
    wan = [i for i in c["interfaces"] if i["identification"]["id"] == top][0]
    if kind == "static":
        wan["addresses"] = [{"type": "static", "version": "v4", "cidr": s["wan_ip"]}]
        c["system"]["defaultGateway"] = [{"type": "static", "version": "v4", "address": s["wan_gateway"]}]
    elif kind == "dhcp":
        wan["addresses"] = [{"type": "dynamic", "version": "v4", "origin": "dhcp", "cidr": None}]
        wan["ipv4"] = {"dhcpOptions": s.get("wan_options") or []}
    if s.get("wan_dns") or kind == "static":
        c["system"]["dnsServers"] = [{"type": "static", "address": a, "interface": top} for a in (s.get("wan_dns") or "1.1.1.1,9.9.9.9").split(",")]
    c["top"] = top


def rules(c, nets, s):
    """The firewall of default.json is that of one network. Here it gets the others: like UniFi, every network may reach the internet and
    the other networks, except a guest network (internet only) and one that is kept apart."""
    top = c.pop("top")
    chains = {x["config"]["name"]: x for x in c["firewall/filter"]}
    sets = {x["identification"]["name"]: x for x in c["firewall/sets"]}

    def group(name, kind, entries):
        sets.setdefault(name, {"identification": {"name": name, "type": kind}})["entries"] = entries
    v4 = [(n, "br%d" % (n.get("vlan") or 0), str(ipaddress.IPv4Interface(n["cidr"]).network)) for n in nets if n.get("cidr")]
    group("corporate_network", "address", [x for n, _, x in v4 if not n.get("guest")])
    group("guest_network", "address", [x for n, _, x in v4 if n.get("guest")])
    group("local_network", "address", [x for _, _, x in v4])
    for g in s.get("groups") or []:
        group(g["id"], g["type"], g["entries"])
    est = lambda i: [{"id": i, "target": "RETURN", "connectionState": ["established", "related"], "ipVersion": "both"}]
    end = [{"id": LAST6, "target": "DROP", "ipVersion": "v6only"}, {"id": LAST4, "target": "DROP", "ipVersion": "v4only"}]
    chains["GUEST_LOCAL"] = {"config": {"name": "GUEST_LOCAL"}, "rules": est(30000) + [
        {"id": 30001, "target": "RETURN", "protocol": "tcp_udp", "destination": {"port": "53"}, "ipVersion": "v4only"},
        {"id": 30002, "target": "RETURN", "protocol": "icmp", "ipVersion": "v4only"},
        {"id": 30003, "target": "RETURN", "protocol": "udp", "source": {"port": "68"}, "destination": {"port": "67"}, "ipVersion": "v4only"}] + end}
    chains["GUEST_IN"] = {"config": {"name": "GUEST_IN"}, "rules": est(30000) + [
        {"id": 30006, "target": "DROP", "description": "guests stay out of your networks", "destination": {"sets": ["local_network"]}, "ipVersion": "v4only"},
        {"id": LAST6, "target": "DROP", "ipVersion": "v6only"}, {"id": LAST4, "target": "RETURN", "ipVersion": "v4only"}]}
    chains["GUEST_OUT"] = {"config": {"name": "GUEST_OUT"}, "rules": []}
    for parent, word, side in (("INPUT", "LOCAL", "inInterface"), ("FORWARD_IN", "IN", "inInterface"), ("FORWARD_OUT", "OUT", "outInterface")):
        ch = chains[parent]
        ch["rules"] = [r for r in ch["rules"] if (r.get(side) or {}).get("id") == top]
        ch["rules"] += [{"id": 30010 + n, "target": ("GUEST_" if net.get("guest") else "LAN_") + word, side: {"id": br}, "ipVersion": "both"}
                        for n, (net, br, _) in enumerate(v4)]
    lan_in = [r for r in chains["LAN_IN"]["rules"] if r["id"] >= LAST6]
    i = 30100
    lan_in += est(i)
    for net, br, x in v4:
        if net.get("offline"):
            i += 1
            lan_in.append({"id": i, "target": "DROP", "description": "no internet for %s" % net["name"], "source": {"address": x},
                           "destination": {"sets": ["!local_network"]}, "ipVersion": "v4only"})
        if net.get("apart"):
            i += 1
            lan_in.append({"id": i, "target": "DROP", "description": "%s is kept apart" % net["name"], "source": {"address": x},
                           "destination": {"sets": ["local_network"]}, "ipVersion": "v4only"})
    chains["LAN_IN"]["rules"] = lan_in
    chains["LAN_OUT"]["rules"] = [r for r in chains["LAN_OUT"]["rules"] if r["id"] >= LAST6]
    nat, main = c["firewall/nat"], v4[0][1]
    for n, f in enumerate(s.get("forwards") or []):
        to = {"address": f["to"], "port": f["toport"]}
        src = {"address": f["from"]} if f.get("from") else {}
        nat += [{"id": 100 + 2 * n, "chain": "PREROUTING", "target": "DNAT", "description": "PortForward [%s]" % f["name"], "protocol": f["proto"],
                 "source": src, "destination": {"sets": ["ADDRv4_" + top], "port": f["port"]}, "translation": to, "ipVersion": "v4only"},
                {"id": 101 + 2 * n, "chain": "POSTROUTING", "target": "MASQUERADE", "description": "PortForward from inside [%s]" % f["name"],
                 "protocol": f["proto"], "source": {"sets": ["NETv4_" + main]}, "destination": to, "ipVersion": "v4only"}]
        chains["WAN_IN"]["rules"].append({"id": 30050 + n, "target": "RETURN", "description": "Allow Port Forward {%s}" % f["name"],
                                          "protocol": f["proto"], "source": src, "destination": to, "ipVersion": "v4only"})
    for r in s.get("rules") or []:
        if r["chain"] in chains:
            chains[r["chain"]]["rules"].append({k: v for k, v in r.items() if k != "chain"})
    c["firewall/filter"], c["firewall/sets"] = list(chains.values()), list(sets.values())
