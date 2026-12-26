"""A pretend Catalyst for tests and the demo: stands in for Guest Shell's `cli` module.

It keeps a running config the way IOS does (defaults hidden, `no` forms, pps shown as 2k, long VLAN lists) and prints
the show commands the agent reads. It is written from IOS documentation and dragoman's notes, not from a real 3650.
"""
import re
import time

GLOBAL_KEY = [r"aaa authentication dot1x default", r"hostname ", r"system mtu ", r"spanning-tree mode ", r"spanning-tree vlan 1-4094 priority ", r"spanning-tree mst 0 priority "]
PORT_KEY = [r"description ", r"switchport mode ", r"switchport access vlan ", r"switchport trunk native vlan ",
            r"power inline ", r"speed ", r"duplex ", r"channel-group ", r"storm-control broadcast ", r"storm-control multicast ",
            r"spanning-tree portfast", r"spanning-tree bpdufilter", r"spanning-tree bpduguard",
            r"switchport voice vlan", r"service-policy output ", r"switchport port-security maximum", r"switchport port-security violation",
            r"authentication port-control", r"authentication host-mode", r"authentication periodic", r"authentication timer reauthenticate",
            r"authentication timer inactivity", r"authentication event fail", r"authentication event no-response", r"dot1x pae"]
HIDDEN = set(["power inline auto", "switchport access vlan 1", "switchport trunk native vlan 1", "speed auto", "duplex auto",
              "switchport port-security maximum 1", "switchport port-security violation shutdown",
              "system mtu 1500", "spanning-tree vlan 1-4094 priority 32768", "spanning-tree mst 0 priority 32768"])
import models   # noqa: E402

short = models.short
LONG = {"Fa": "FastEthernet", "Gi": "GigabitEthernet", "Te": "TenGigabitEthernet", "Fo": "FortyGigabitEthernet", "Po": "Port-channel", "Vl": "Vlan"}


NESTED = ("policy-map ", "radius server ", "aaa group server radius ", "ip dhcp pool ", "ip access-list extended ")


class Failed(Exception):
    def __init__(self, failed):
        Exception.__init__(self, "configuration failed")
        self.failed = failed


class Result(object):
    def __init__(self, command, success, output=""):
        self.command, self.success, self.output = command, success, output


def longname(s):
    m = re.match(r"^([A-Z][a-z])[a-zA-Z\-]*([\d/]+)$", s.replace(" ", ""))
    return LONG.get(m.group(1), m.group(1)) + m.group(2)


class FakeIos(object):
    def __init__(self, model="WS-C3650-48PD"):
        self.what = models.ALL[model]
        self.names, poe = list(self.what["ports"]), bool(self.what["poe"])
        self.modules = {}     # what is in a slot, by the name it then has: its type
        self.top = ["hostname Switch", "spanning-tree mode rapid-pvst"]
        self.ifs = dict((n, []) for n in self.names)
        self.vlans, self.poe, self.saved, self.sent, self.refuse, self.down = {1: "default"}, poe, 0, [], set(), False
        self.linked, self.powered = set(self.names[:3] + self.names[-1:]), {} if not poe else {short(self.names[1]): (15.4, 6.2, "4"), short(self.names[2]): (30.0, 0, "4")}
        self.secs, self.sessions = {}, {}
        self.arp = [(2, "-", "0cd0.f8e4.0000"), (1, "3", "0011.2233.0001")]
        self.start, self.errdis = time.time(), {}
        self.macs = [("0011.2233.4401", 1, short(self.names[0]))]

    # --- config mode ---
    def configure(self, lines):
        ctx, failed = None, []
        for raw in lines:
            line = " ".join(raw.split())
            self.sent.append(raw)
            if raw in self.refuse or line in self.refuse:
                failed.append(Result(line, False, "% Invalid input detected"))
                continue
            if line == "exit":
                if ctx and ctx[0] == "vlan":
                    self.vlans.setdefault(ctx[1], "VLAN%04d" % ctx[1])
                ctx = None
            elif line.startswith("interface "):
                n = longname(line[10:])
                if n not in self.ifs and not n.startswith("Port-channel"):
                    failed.append(Result(line, False, "% Invalid interface"))
                    ctx = ("bad",)
                    continue
                self.ifs.setdefault(n, [])
                ctx = ("if", n)
            elif re.match(r"^vlan \d+$", line):
                ctx = ("vlan", int(line[5:]))
            elif line.startswith("event manager applet"):
                ctx = ("applet",)
            elif line.startswith(NESTED):
                ctx = ("sec", line)
                self.secs.setdefault(line, [])
            elif raw.startswith(" ") and ctx and ctx[0] == "sec":
                if line.startswith("no "):
                    self.secs[ctx[1]].remove(line[3:])
                else:
                    first = " ".join(line.split()[:1 if line.startswith(("key", "address", "shape", "network", "default-router", "dns-server", "lease", "host", "client-id")) else 9])
                    self.secs[ctx[1]] = [l for l in self.secs[ctx[1]] if not l.startswith(first)] + [line.replace("key 0 ", "key ")]
            elif raw.startswith(" ") and ctx and ctx[0] == "if":
                self.port(ctx[1], line)
            elif raw.startswith(" "):
                if not ctx:
                    failed.append(Result(line, False, "% Invalid input detected"))
            else:
                ctx = None
                self.glob(line)
        if failed:
            raise Failed(failed)
        return [Result(l, True) for l in lines]

    @staticmethod
    def put(store, line, keys):
        neg = line.startswith("no ")
        body = line[3:] if neg else line
        for k in keys:
            if body.startswith(k.strip()):
                store[:] = [l for l in store if not l.startswith(k.strip())]
                if not neg and line not in HIDDEN:
                    store.append(line)
                return
        if neg:
            store[:] = [l for l in store if l != body]
        elif line not in store:
            store.append(line)

    def port(self, name, line):
        s = self.ifs[name]
        if line == "no switchport trunk allowed vlan":
            s[:] = [l for l in s if "trunk allowed" not in l]
        elif line.startswith("switchport trunk allowed vlan "):
            if " add " not in line:
                s[:] = [l for l in s if "trunk allowed" not in l]
            s.append(line)
        elif line.startswith("switchport access vlan "):
            self.vlans.setdefault(int(line.split()[-1]), "VLAN")
            self.put(s, line, PORT_KEY)
        elif line.startswith("switchport port-security mac-address"):
            limit = [int(l.split()[-1]) for l in s if "security maximum" in l] or [1]
            if len([l for l in s if "security mac-address" in l]) >= limit[0]:
                raise Failed([Result(line, False, "Maximum is less than number of currently secured mac-addresses")])
            s.append(line)
        elif line == "no switchport port-security":
            s[:] = [l for l in s if l != line[3:]]
        elif re.match(r"^(no )?(lldp med-tlv-select|keepalive)", line):       # shown only when not the default
            bare = re.sub(r"^no |( 10)$", "", line)
            s[:] = [l for l in s if bare not in l]
            if line.startswith("no "):
                s.append(line)
        elif line.startswith("service-policy output ") and "policy-map " + line.split()[2] not in self.secs:
            raise Failed([Result(line, False, "% policy map not configured")])
        elif line.startswith("switchport voice vlan"):
            self.put(s, line, PORT_KEY)
            self.put(s, "spanning-tree portfast", PORT_KEY)
        elif line.startswith("storm-control"):
            line = re.sub(r"pps (\d+)000$", r"pps \1k", line)
            line = re.sub(r"level (\d+)$", r"level \1.00", line)
            self.put(s, line, PORT_KEY)
        elif line == "no shutdown":
            s[:] = [l for l in s if l != "shutdown"]
            self.errdis.pop(name, None)
        else:
            if line.startswith("channel-group"):
                self.ifs.setdefault("Port-channel" + line.split()[1], [])
            self.put(s, line, PORT_KEY)

    def glob(self, line):
        m = re.match(r"^no vlan (\d+)$", line)
        if m:
            self.vlans.pop(int(m.group(1)), None)
        elif line.startswith("no ") and line[3:].startswith(NESTED):
            self.secs.pop(line[3:], None)
        elif line == "ip igmp snooping querier":
            self.top.append(line)
        elif line == "no ip igmp snooping querier":
            self.top = [l for l in self.top if l != line[3:] and not re.match(r"^no ip igmp snooping vlan \d+ querier$", l)]
        elif re.match(r"^no ip igmp snooping vlan \d+ (immediate|mrouter|querier \S)", line):
            self.top = [l for l in self.top if not l.startswith(line[3:])]
        elif re.match(r"^ip igmp snooping vlan \d+ (immediate|mrouter|querier \S)", line):
            self.put(self.top, line, [" ".join(line.split()[:7])] if "querier" in line else [line])
        elif line.startswith("no interface Port-channel"):
            for s in self.ifs.values():     # IOS shuts ports that are still members
                if any(l.startswith("channel-group %s " % line[25:]) for l in s):
                    s[:] = [l for l in s if not l.startswith("channel-group")] + ["shutdown"]
            self.ifs.pop(line[3:].split()[1], None)
        elif re.match(r"^no monitor session \d+$", line):
            self.top = [l for l in self.top if not l.startswith(line[3:] + " ")]
        elif line.startswith("no ip dhcp snooping vlan"):
            self.top = [l for l in self.top if not l.startswith("ip dhcp snooping vlan")]
        elif line.startswith(("no ip igmp snooping vlan", "no ip dhcp snooping information")):
            self.top.append(line)
        elif line.startswith("ip igmp snooping vlan"):
            self.top = [l for l in self.top if l != "no " + line]
        elif not line.startswith("hw-module"):
            self.put(self.top, re.sub(r"^(monitor session \d+ source interface \S+) both$", r"\1", line), GLOBAL_KEY)

    # --- exec mode ---
    def execute(self, cmd):
        if self.down:
            raise RuntimeError("no answer")
        if cmd.startswith("show ip arp vrf"):
            return "Protocol  Address  Age (min)  Hardware Addr   Type   Interface\n" + "".join(
                "Internet  192.168.50.%d  %s  %s  ARPA   GigabitEthernet0/0\n" % x for x in self.arp)
        if "Keepalive" in cmd:
            return "".join("%s is up, line protocol is up \n  Keepalive %s\n" % (n, "not set" if "/1/" in n[-5:] or "no keepalive" in
                           self.ifs[n] else "set (10 sec)") for n in self.names)
        if cmd == "show authentication sessions":
            return "Interface  MAC Address  Method Domain Status Fg Session ID\n" + "".join(
                "%s  %s  dot1x  DATA  Auth  0A0\n" % x for x in self.sessions.items())
        for start, fn in (("show running", self.running), ("show vlan brief", self.vlan), ("show version", self.version),
                          ("show interfaces status err", self.err), ("show interfaces status", self.status),
                          ("show interfaces", self.interfaces), ("show mac address", self.mac), ("show power inline police", self.police),
                          ("show power inline", self.inline), ("show spanning-tree", self.stp), ("show lldp", self.lldp),
                          ("show etherchannel", self.channels), ("show env all", self.env)):
            if cmd.startswith(start):
                return fn().replace("\n", "\r\n")
        if cmd == "write memory":
            self.saved += 1
            return "Building configuration...\n[OK]"
        if "CPU" in cmd:
            return "CPU utilization for five seconds: 9%/1%; one minute: 8%; five minutes: 7%\n"
        if "Processor" in cmd:
            return "Processor Pool Total:  858931780 Used:  293829232 Free:  565102548\n"
        raise RuntimeError("% Invalid input detected at '^' marker.")

    def running(self):
        out = ["Building configuration...", "", "Current configuration : 9000 bytes", "!"] + sorted(self.top) + ["!"]
        for k, kids in sorted(self.secs.items()):
            out += [k] + [" " + l for l in kids] + ["!"]
        for n in self.names + sorted(set(self.ifs) - set(self.names)):
            out += ["interface " + n] + [" " + l for l in self.ifs[n]] + ["!"]
        return "\n".join(out + ["interface Vlan1", " ip address 192.168.1.2 255.255.255.0", "!", "end", ""])

    def vlan(self):
        rows = ["%-4d %-32s active    Gi1/0/1, Gi1/0/2" % (v, n) for v, n in sorted(self.vlans.items())]
        return "\nVLAN Name                             Status    Ports\n---- ---\n" + "\n".join(rows + [
            "1002 fddi-default                     act/unsup ", "1005 trnet-default                    act/unsup "]) + "\n"

    def version(self):
        up = int(time.time() - self.start) // 60 + 90
        return ("Cisco IOS XE Software, Version 16.12.05b\n%s uptime is 1 week, 2 days, %d hours, %d minutes\n"
                "cisco %s (MIPS) processor (revision L0) with 866270K/6147K bytes of memory.\nProcessor board ID FDO1234X0AB\n"
                "Base Ethernet MAC Address          : 0c:d0:f8:e4:00:00\nModel Number                       : %s\n"
                "System Serial Number               : FDO1234X0AB\n" % (self.host(), up // 60, up % 60, self.what["model"], self.what["model"]))

    def host(self):
        return [l for l in self.top if l.startswith("hostname")][0][9:]

    def up(self, n):
        poe = short(n) in self.powered and "power inline never" in self.ifs[n]
        return n in self.linked and "shutdown" not in self.ifs[n] and not poe and n not in self.errdis

    def media(self, n):
        """What IOS says is in the port: for a slot its module, or that there is none."""
        if short(n) in self.modules:
            return self.modules[short(n)]
        if n.startswith("Fast"):
            return "10/100BaseTX"
        if n in self.what["copper"] and self.what.get("dual") and n not in self.linked:
            return "Not Present"      # a socket and a slot for one port, and nothing in either
        if n in self.what["ports"][:self.what["front"]] or n in self.what["copper"]:
            return "100/1000/2.5G/5G/10GBaseTX" if n.startswith("Ten") else "10/100/1000BaseTX"
        return {"G": "1000BaseSX SFP", "T": "SFP-10GBase-SR", "F": "QSFP 40G SR BD SFP"}[n[0]] if n in self.linked else "Not Present"

    def status(self):
        return "\nPort         Name               Status       Vlan       Duplex  Speed Type\n" + "\n".join(
            "%-12s %-18s %-12s 1          %s %s" % (
                short(n), "my port", "connected" if self.up(n) else "disabled" if "shutdown" in self.ifs[n] else "err-disabled" if n in self.errdis else "notconnect",
                "a-full a-1000" if n[0] == "G" else "a-full  a-100" if n[:2] == "Fa" else "  full    40G" if n[0] == "F" else "  full    10G", self.media(n)) for n in self.names)

    def err(self):
        return "\nPort  Name  Status  Reason  Err-disabled Vlans\n" + "\n".join(
            "%s  lab port  err-disabled %s" % (short(n), r) for n, r in self.errdis.items())

    def interfaces(self):
        out, t = ["GigabitEthernet0/0 is up, line protocol is up \n  Hardware is RP management port, address is 0cd0.f8e4.0000 (bia x)\n"
                  "  Internet address is 192.168.50.2/24\n  MTU 1500 bytes\n",
                  "Vlan1 is up, line protocol is up \n  Hardware is Ethernet SVI, address is 0cd0.f8e4.0047 (bia x)\n"
                  "  Internet address is 192.168.1.2/24\n  MTU 1500 bytes\n"], int((time.time() - self.start) * 10)
        for k, n in enumerate(self.names, 1):
            up, ten = self.up(n), n[:2] in ("Te", "Fo")
            state = "up, line protocol is up (connected)" if up else "administratively down, line protocol is down (disabled)" \
                if "shutdown" in self.ifs[n] else "down, line protocol is down (%s)" % ("err-disabled" if n in self.errdis else "notconnect")
            c = (1000 + t * k) if n in self.linked else 0
            out.append(
                "%s is %s \n  Hardware is Gigabit Ethernet, address is 0cd0.f8e4.%04x (bia 0cd0.f8e4.%04x)\n  MTU 1500 bytes, BW 1000000 Kbit/sec, "
                "DLY 10 usec, \n  %s, media type is %s\n  input flow-control is on, output flow-control is unsupported \n"
                "  Input queue: 0/2000/0/0 (size/max/drops/flushes); Total output drops: 0\n  5 minute input rate 1000 bits/sec, 1 packets/sec\n"
                "     %d packets input, %d bytes, 0 no buffer\n     Received 30 broadcasts (20 multicasts)\n     0 runts, 0 giants, 0 throttles \n"
                "     0 input errors, 0 CRC, 0 frame, 0 overrun, 0 ignored\n     %d packets output, %d bytes, 0 underruns\n"
                "     Output 9 broadcasts (4 multicasts)\n     0 output errors, 0 collisions, 1 interface resets\n" % (
                    n, state, k, k, (("Full-duplex, 40Gb/s" if n[0] == "F" else "Full-duplex, 10Gb/s") if ten else "Full-duplex, 100Mb/s" if n[:2] == "Fa" else "Full-duplex, 1000Mb/s") if up else "Auto-duplex, Auto-speed",
                    self.media(n), c, c * 700, c, c * 900))
        return "".join(out)

    def mac(self):
        return "          Mac Address Table\n-------\n\nVlan    Mac Address       Type        Ports\n----    -----------\n All    0100.0ccc.cccc    STATIC      CPU\n" + \
            "\n".join("%4d    %s    DYNAMIC     %s" % (v, m, p) for m, v, p in self.macs) + "\nTotal Mac Addresses for this criterion: 9\n"

    def poe_rows(self):
        for n in self.names:
            if n in self.what["poe"]:
                s = short(n)
                yield s, "off" if "power inline never" in self.ifs[n] else "auto", self.powered.get(s)

    def inline(self):
        if not self.poe:
            raise RuntimeError("% Invalid input detected")
        out = ["\nModule   Available     Used     Remaining\n          (Watts)     (Watts)    (Watts) \n------   ---------   --------   ---------\n"
               "1           %-5.1f       45.4       344.6\n" % self.what["budget"] if "1/0/" in self.names[0] else       # a switch that cannot be in a stack
               "Available:%.1f(w)  Used:45.4(w)  Remaining:%.1f(w)\n\n" % (self.what["budget"], self.what["budget"] - 45.4),
               "Interface Admin  Oper       Power   Device              Class Max\n"]
        for s, admin, p in self.poe_rows():
            on = p and admin == "auto"
            out.append("%-9s %-6s %-10s %-7s %-19s %-5s 30.0 \n" % (s, admin, "on" if on else "off", p[0] if on else "0.0", "Ieee PD" if on else "n/a", p[2] if on else "n/a"))
        return "".join(out)

    def police(self):
        return "Interface Admin  Oper       Admin      Oper       Cutoff Oper \n" + "".join("%-9s %-6s %-10s none       n/a        n/a    %s\n" % (
            s, admin, "on" if p and admin == "auto" else "off", (p[1] or "n/a") if p and admin == "auto" else "n/a") for s, admin, p in self.poe_rows())

    def stp(self):
        return "\nVLAN0001\n  Spanning tree enabled protocol rstp\nInterface           Role Sts Cost      Prio.Nbr Type\n" + "\n".join(
            "%-19s %s FWD %-9d 128.%-4d P2p %s" % (short(n), "Root" if n.startswith("Ten") else "Desg", 4, k, "Edge" if k < 9 else "")
            for k, n in enumerate(self.names, 1) if self.up(n))

    def lldp(self):
        return ("------------------------------------------------\nLocal Intf: Te1/1/4\nChassis id: 7483.c2aa.bb01\nPort id: Port 9\n"
                "Port Description: SFP+ 1\nSystem Name: core\n\nTotal entries displayed: 1\n")

    def channels(self):
        groups = {}
        for n in self.names:
            for l in self.ifs[n]:
                if l.startswith("channel-group"):
                    groups.setdefault(int(l.split()[1]), []).append("%s(%s)" % (short(n), "P" if self.up(n) else "D"))
        return "Flags:  D - down\nGroup  Port-channel  Protocol    Ports\n------+-------------+-----------+----\n" + "\n".join(
            "%-6d Po%d(SU)         LACP      %s" % (g, g, "    ".join(m)) for g, m in groups.items())

    def env(self):
        return ("Switch 1 FAN 1 is OK\nSwitch 1 FAN 2 is OK\nSYSTEM TEMPERATURE is OK\nInlet Temperature Value: 27 Degree Celsius\nTemperature State: GREEN\n"
                "Outlet Temperature Value: 34 Degree Celsius\nTemperature State: GREEN\nHotspot Temperature Value: 49 Degree Celsius\nTemperature State: GREEN\n")
