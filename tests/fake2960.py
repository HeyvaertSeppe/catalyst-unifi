"""A pretend Catalyst 2960, of any kind, for the Tcl agent: answers `exec` and `ios_config` (tests/shim2960.tcl) over a socket.
Written from IOS documentation, not from a real one.   python3 tests/fake2960.py [controller address]   serves it."""
import json
import hashlib
import os
import re
import socketserver
import sys
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "..", "agent")]
import fakeios

fakeios.GLOBAL_KEY.insert(0, r"system mtu jumbo ")
fakeios.GLOBAL_KEY += [r"event manager ", r"vtp mode ", r"ip tcp synwait-time ", r"file prompt "]
fakeios.PORT_KEY += [r"flowcontrol receive ", r"srr-queue bandwidth limit", r"ip address ", r"ip access-group "]
fakeios.HIDDEN |= set(["flowcontrol receive off", "vtp mode server", "service dhcp", "file prompt alert"])
fakeios.NESTED += ("kron policy-list ", "kron occurrence ")
SECTIONS = ("interface ", "vlan ", "event ") + fakeios.NESTED
PORTS = {"80": "www", "443": "443", "53": "domain", "22": "22", "23": "telnet"}


class Fake2960(fakeios.FakeIos):
    def __init__(self, controller="127.0.0.1", model="WS-C2960X-48FPS-L"):
        fakeios.FakeIos.__init__(self, model)
        self.controller, self.logged, self.cut = controller, [], None
        self.template, self.next, self.ahead, self.cleared, self.beacon, self.domain = "lanbase-default", None, "", [], None, ""
        self.arps, self.defgw, self.trunks, self.dns = [], None, set(), ""
        self.net, self.hosts, self.pings = "192.168.1.2/24", [], []     # its address; what is in its network and not in the ARP table until it is pinged
        self.ran = []
        self.flash, self.files, self.fetched, self.nameserver, self.clock = "", {}, [], "192.168.1.1", "*14:03:04.123 CET Fri Dec 25 2026"
        self.repo = ""     # the name of the repository, if only that one is there
        self.refuse = ""     # what IOS says when it cannot fetch
        self.router, self.asleep = None, []     # the gateway's address, and what the MAC table gets once it is pinged
        self.applets, self.booting = {}, 0
        self.eem = model.startswith("WS-C2960X")     # without it there is no `event manager`, and kron starts the agent
        self.image = "C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E3" if self.eem else "C2960 Software (C2960-LANBASEK9-M), Version 15.0(2)SE11"
        self.uptime, self.reloads = "1 week, 2 days, 3 hours, 5 minutes", []
        last, short = self.what["front"], fakeios.short
        self.linked = set(self.names[:3] + self.names[last - 1:last + 1])
        self.macs = [("0011.2233.4401", 1, short(self.names[0])), ("0011.2233.4402", 1, short(self.names[1])),
                     ("0a0b.0c0d.0e0f", 1, short(self.names[last - 1])), ("0011.2233.4499", 1, short(self.names[last - 1]))]

    def load(self, text, vlans):
        """A configuration as `show running-config` prints it."""
        self.top, self.secs, self.vlans, at = [], {}, dict(vlans), None
        for raw in text.splitlines():
            line = raw.strip()
            if line.startswith("interface "):
                at = self.ifs[line[10:]] = []
            elif raw.startswith(" "):
                if at is None:
                    self.secs.setdefault(self.top.pop() if self.last else head, []).append(line)
                    self.last = False
                else:
                    at.append(line)
            elif line not in ("!", "end", ""):
                self.top.append(line)
                at, head, self.last = None, line, True
            else:
                at = None

    def status(self):
        # the VLAN column says "trunk" for a port that carries tags
        rows = fakeios.FakeIos.status(self).split("\n")
        for i, r in enumerate(rows):
            f = r.split()
            if f and f[0][:2] in ("Fa", "Gi", "Te") and " connected" in r and (
                    "switchport mode trunk" in self.ifs[fakeios.longname(f[0])] or f[0] in self.trunks):
                rows[i] = re.sub(r"(connected +)1    ", r"\1trunk", r, count=1)
        return "\n".join(rows)

    def port(self, name, line):
        if line.startswith("spanning-tree portfast"):
            line = re.sub(r"portfast(?! edge)", "portfast edge", line)     # how 15.2(4)E and later show it
        fakeios.FakeIos.port(self, name, line)

    def ios_config(self, lines):
        if lines[0].startswith("event manager") and not self.eem:
            return "% Invalid input detected at '^' marker."
        if lines[0].startswith("event manager applet "):
            self.applets[lines[0].split()[3]] = lines[1:]
        # tclsh hands each argument over without what makes the mode clear: indent what belongs to a section
        if lines[0].startswith(SECTIONS) and not lines[0].startswith("no "):
            lines = [lines[0]] + [l if l == "exit" else " " + l for l in lines[1:]]
        try:
            self.configure(lines)
        except fakeios.Failed as exc:
            return "\n".join(r.output for r in exc.failed)
        return ""

    def mode(self):
        return ([l.split()[-1] for l in self.top if l.startswith("vtp mode")] or ["server"])[0]

    def configure(self, lines):
        for l in lines:
            m = re.match(r"^vlan (\d+)$", l)
            if m and int(m.group(1)) > 1005 and self.mode() == "server":
                raise fakeios.Failed([fakeios.Result(l, False, "% Failed to create VLANs")])
            m = re.match(r"^ interface |^interface (Vlan\d+)$", l)
            if m and m.group(1):
                self.ifs.setdefault(m.group(1), [])
        return fakeios.FakeIos.configure(self, lines)

    def glob(self, line):
        if line.startswith("sdm prefer "):
            self.next = line.split()[2]
        elif re.match(r"^no interface Vlan\d+$", line):
            self.ifs.pop(line[13:], None)
        elif line.startswith("no ip igmp snooping vlan") and line.endswith("querier") or line in ("no service dhcp",):
            self.top.append(line)
        elif line == "service dhcp":
            self.top.remove("no service dhcp")
        elif line.startswith("no aaa authentication dot1x default"):
            self.top = [l for l in self.top if "authentication dot1x" not in l]
        elif line.startswith("ip route ") and len([l for l in self.top if l.startswith("ip route ")]) >= 16:
            raise fakeios.Failed([fakeios.Result(line, False, "% limit")])
        else:
            fakeios.FakeIos.glob(self, line)

    def reload(self):
        self.template, self.next = self.next or self.template, None

    def execute(self, cmd):
        ahead, self.ahead = self.ahead, ""
        if cmd.startswith("clear counters"):
            if ahead != "y":
                raise RuntimeError("nobody answers [confirm]")
            self.cleared.append(cmd[14:].strip())
            return 'Clear "show interface" counters on all interfaces [confirm]'
        if cmd.startswith("copy "):
            return self.copy(*cmd.split()[1:])
        if cmd.startswith("verify /md5 flash:"):
            try:
                with open(os.path.join(self.flash, cmd[18:]), "rb") as f:
                    return "..........Done!\nverify /md5 (%s) = %s\n" % (cmd[12:], hashlib.md5(f.read()).hexdigest())
            except IOError:
                return "%%Error verifying %s (No such file or directory)" % cmd[12:]
        if cmd == "show running-config | include event manager applet unifi2960x":
            return "".join("event manager applet %s\n" % a for a in self.applets if a.startswith("unifi2960x"))
        if self.booting and (cmd == "show ip interface brief" or cmd.startswith("ping 127.")):
            self.booting -= 1
            return "Vlan1    unassigned   YES NVRAM  up    down\n" if cmd[0] == "s" else ".\nSuccess rate is 0 percent (0/1)\n"
        if cmd.startswith("ping 127."):
            return "!\nSuccess rate is 100 percent (1/1), round-trip min/avg/max = 1/1/1 ms\n"
        if cmd == "show hosts":
            return "Default domain is not set\nName/address lookup uses domain service\nName servers are %s\n" % self.nameserver
        if cmd == "show clock":
            return self.clock
        m = re.match(r"^(.*) \| redirect flash:(\S+)$", cmd)
        if m:
            with open(os.path.join(self.flash, m.group(2)), "w") as f:
                f.write(self.execute(m.group(1)))
            return ""
        if cmd == "dir flash:":
            return "Directory of flash:/\n\n" + "".join("%5d  -rwx %11d   Mar 1 1993 00:00:40 +00:00  %s\n" % (i, os.path.getsize(os.path.join(self.flash, n)), n)
                                                       for i, n in enumerate(sorted(os.listdir(self.flash)), 2)) + "\n122185728 bytes total (96866304 bytes free)\n"
        if cmd.startswith("delete /force flash:"):
            os.remove(os.path.join(self.flash, cmd[20:]))
            return ""
        if cmd == "reload":      # here nothing was changed since the last `write memory`, so it asks one thing
            if ahead == "\n":
                self.reloads.append(1)
            return "Proceed with reload? [confirm]"
        if cmd.startswith("event manager run ") and self.eem:
            self.ran.append(cmd[18:])
            return ""
        if re.match(r"^hw-module beacon (on|off) switch 1$", cmd):
            self.beacon = cmd.split()[2]
            return ""
        if cmd == "show ip route" and self.router:
            return "Gateway of last resort is %s to network 0.0.0.0\n\nS*    0.0.0.0/0 [1/0] via %s\n" % (self.router, self.router)
        if cmd.startswith("ping ") and cmd.split()[1] == self.router:
            self.macs, self.asleep = self.macs + self.asleep, []
            return "!!\nSuccess rate is 100 percent (2/2)\n"
        if cmd.startswith("ping "):
            to = cmd.split()[1]
            self.pings.append(to)
            if to in self.hosts:
                self.hosts.remove(to)
                self.arps.append((to, "0011.2233.55%02x" % len(self.arps), 1))
            if to == "unifi" and not self.dns:
                return '% Unrecognized host or address, or protocol not running.\n'
            return "Type escape sequence to abort.\nSending 1, 100-byte ICMP Echos to %s, timeout is 0 seconds:\n.\nSuccess rate is 0 percent (0/1)\n" % (self.dns if to == "unifi" else to)
        if cmd.startswith("show ip interface | include"):
            return "Vlan1 is up, line protocol is up \n  Internet address is %s\n" % self.net
        if cmd == "show sdm prefer":
            return ' The current template is "%s" template.\n The selected template optimizes the resources in\n%s' % (
                self.template, ' On next reload, template will be "%s" template.\n' % self.next if self.next else "")
        if cmd == "show vtp status":
            return ("VTP Version capable             : 1 to 3\nVTP version running             : 1\nVTP Domain Name                 : %s\n"
                    "VTP Pruning Mode                : Disabled\nVTP Operating Mode                : %s\n" % (self.domain, self.mode().title()))
        if "address is" in cmd:
            return "  Hardware is EtherSVI, address is 0cd0.f8e4.0042 (bia 0cd0.f8e4.0042)\n"
        if cmd == "show ip arp" and self.defgw:
            return "Protocol\nInternet  %s   3   0a0b.0c0d.0e0f  ARPA   Vlan1\n" % self.defgw
        if cmd.startswith("send log"):
            self.logged.append(cmd.split("UNIFI: ")[1])
            return ""
        if cmd == "show ip arp":
            return ("Protocol  Address          Age (min)  Hardware Addr   Type   Interface\r\n"
                    "Internet  %s             -   0cd0.f8e4.0000  ARPA   Vlan1\r\n"
                    "Internet  %s            3   0a0b.0c0d.0e0f  ARPA   Vlan1\r\n" % (self.net.split("/")[0], self.controller) + "".join(
                        "Internet  %s   0   %s  ARPA   Vlan%d\r\n" % a for a in self.arps))
        if cmd.startswith("show logging"):
            return "\n".join("*Mar  1 00:01:02.000: %%SYS-5-USERLOG_NOTICE: Message from tty1(user id: ): UNIFI: %s" % l for l in self.logged)
        if cmd == "show ip interface brief":
            return "Interface              IP-Address      OK? Method Status                Protocol\nVlan1                  192.168.1.2     YES NVRAM  up                    up\n"
        return fakeios.FakeIos.execute(self, cmd)

    def copy(self, what, to):
        """`copy` as far as an update needs it. It asks nothing only after `file prompt quiet`."""
        if "file prompt quiet" not in self.top:
            raise RuntimeError("nobody answers: Destination filename?")
        if to == "running-config":
            with open(os.path.join(self.flash, what[6:])) as f:
                self.pasted = f.read()
            self.top += re.findall(r"(?m)^crypto pki trustpoint \S+", self.pasted)
            return "%d bytes copied in 0.5 secs" % len(self.pasted)
        self.fetched.append(what)
        if self.refuse or not [l for l in self.top if l.startswith("crypto pki trustpoint")]:
            return "%%Error opening %s (%s)" % (what, self.refuse or "I/O error")
        b = self.files.get(what.split("/main/")[-1]) if self.repo in what else None
        if b is None:
            return "%%Error opening %s (No such file or directory)" % what
        with open(os.path.join(self.flash, to[6:]), "wb") as f:
            f.write(b)
        return "Loading %s !\n%d bytes copied in 1.234 secs (99 bytes/sec)\n" % (what, len(b))

    def version(self):
        return ("Cisco IOS Software, %s, RELEASE SOFTWARE (fc3)\n\n%s uptime is %s\ncisco %s (APM86XXX) processor (revision B0) with 524288K bytes of memory.\n"
                "Processor board ID FCW1234A0AB\nLast reset from power-on\n512K bytes of flash-simulated non-volatile configuration memory.\n"
                "Base ethernet MAC Address       : 0C:D0:F8:E4:00:00\nModel number                    : %s\n"
                "System serial number            : FCW1234A0AB\n\nSwitch Ports Model                     SW Version            SW Image\n------ ----- -----                     ----------            ----------\n"
                "*    1 %-5d %-25s 15.2(7)E3             C2960X-UNIVERSALK9-M\n" % (self.image, self.host(), self.uptime, self.what["model"], self.what["model"], len(self.names), self.what["model"]))

    def env(self):
        return ("SWITCH 1 FAN 1 is OK\nSWITCH 1 FAN 2 is OK\nSWITCH 1: SYSTEM TEMPERATURE is OK\nSystem Temperature Value: 41 Degree Celsius\n"
                "System Temperature State: GREEN\nYellow Threshold : 66 Degree Celsius\nRed Threshold    : 76 Degree Celsius\n")

    def interfaces(self):
        return re.sub(r"(?s)^GigabitEthernet0/0 is.*?\nVlan1", "Vlan1", fakeios.FakeIos.interfaces(self))

    def lldp(self):
        return fakeios.FakeIos.lldp(self).replace("Te1/1/4", fakeios.short(self.names[self.what["front"] - 1]))

    def running(self):
        text = fakeios.FakeIos.running(self) + "\n"
        if "Vlan1" in self.ifs:
            text = text.replace("interface Vlan1\n ip address 192.168.1.2 255.255.255.0\n!\n", "")
        if "version 15.2" in self.top:
            text = text.replace("\nversion 15.2\n", "\n").replace("!\n", "!\nversion 15.2\n", 1)
        # as IOS shows them: action padded, well-known ports by name, one-day leases and one-MAC limits left out
        text = re.sub(r"(?m)^ deny (tcp|udp|ip)", r" deny   \1", text)
        text = re.sub(r" eq (\d+)", lambda m: " eq " + PORTS.get(m.group(1), m.group(1)), text)
        text = re.sub(r"(?m)^ lease (\d+) (\d+) 0$", r" lease \1 \2", text)
        text = re.sub(r"(?m)^ lease (\d+) 0$", r" lease \1", text).replace("\n lease 1\n", "\n")
        return text


def serve(ios):
    """One JSON line in ([kind, args]), one out ([ok, text]). Returns the port."""
    class H(socketserver.StreamRequestHandler):
        def handle(self):
            for line in self.rfile:
                f = bytes.fromhex(line.decode().strip()).decode("latin-1").split("\x1f")
                try:
                    with lock:
                        if f[0] == "ahead":
                            ios.ahead = f[1]
                        out = "0" + ("" if f[0] == "ahead" else ios.execute(f[1]) if f[0] == "exec" else ios.ios_config(f[1:]))
                except Exception as exc:
                    out = "1%s" % exc
                self.wfile.write(out.encode("latin-1", "replace").hex().encode() + b"\n")
    lock = threading.Lock()
    socketserver.ThreadingTCPServer.allow_reuse_address = True
    s = socketserver.ThreadingTCPServer(("127.0.0.1", int(os.environ.get("FAKE_PORT", 0))), H)
    s.daemon_threads = True
    threading.Thread(target=s.serve_forever, daemon=True).start()
    ios.server = s
    return s.server_address[1]


if __name__ == "__main__":
    ios = Fake2960(*sys.argv[1:2])
    print(serve(ios), flush=True)
    threading.Event().wait()
