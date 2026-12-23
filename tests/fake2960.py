"""A pretend Catalyst 2960X-48FPS for the Tcl agent: answers `exec` and `ios_config` (tests/shim2960.tcl) over a socket.
Written from IOS documentation, not from a real 2960-X.   python3 tests/fake2960.py [controller address]   serves it."""
import json
import os
import re
import socketserver
import sys
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "..", "agent")]
import fakeios

fakeios.GLOBAL_KEY.insert(0, r"system mtu jumbo ")
fakeios.GLOBAL_KEY.append(r"event manager ")


class Fake2960(fakeios.FakeIos):
    def __init__(self, controller="127.0.0.1", ten=False):
        fakeios.FakeIos.__init__(self)
        self.names = ["GigabitEthernet1/0/%d" % n for n in range(1, 53)]
        if ten:
            self.names = self.names[:48] + ["TenGigabitEthernet1/0/1", "TenGigabitEthernet1/0/2"]
        self.ifs = dict((n, []) for n in self.names)
        self.controller, self.logged, self.cut = controller, [], None
        self.linked = set(self.names[:3] + self.names[47:49])
        self.macs = [("0011.2233.4401", 1, "Gi1/0/1"), ("0011.2233.4402", 1, "Gi1/0/2"), ("0a0b.0c0d.0e0f", 1, "Gi1/0/48"),
                     ("0011.2233.4499", 1, "Gi1/0/48")]

    def port(self, name, line):
        if line.startswith("spanning-tree portfast"):
            line = re.sub(r"portfast(?! edge)", "portfast edge", line)     # how 15.2(4)E and later show it
        fakeios.FakeIos.port(self, name, line)

    def ios_config(self, lines):
        # tclsh hands each argument over without what makes the mode clear: indent what belongs to a section
        if lines[0].startswith(("interface ", "vlan ", "event ")):
            lines = [lines[0]] + [l if l == "exit" else " " + l for l in lines[1:]]
        try:
            self.configure(lines)
        except fakeios.Failed as exc:
            return "\n".join(r.output for r in exc.failed)
        return ""

    def execute(self, cmd):
        if cmd.startswith("send log"):
            self.logged.append(cmd.split("UNIFI: ")[1])
            return ""
        if cmd == "show ip arp":
            return ("Protocol  Address          Age (min)  Hardware Addr   Type   Interface\r\n"
                    "Internet  192.168.1.2             -   0cd0.f8e4.0000  ARPA   Vlan1\r\n"
                    "Internet  %s            3   0a0b.0c0d.0e0f  ARPA   Vlan1\r\n" % self.controller)
        if cmd.startswith("show logging"):
            return "\n".join("*Mar  1 00:01:02.000: %%SYS-5-USERLOG_NOTICE: Message from tty1(user id: ): UNIFI: %s" % l for l in self.logged)
        if cmd == "show ip interface brief":
            return "Interface              IP-Address      OK? Method Status                Protocol\nVlan1                  192.168.1.2     YES NVRAM  up                    up\n"
        return fakeios.FakeIos.execute(self, cmd)

    def version(self):
        return ("Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E3, RELEASE SOFTWARE (fc3)\n\n%s uptime is 1 week, "
                "2 days, 3 hours, 5 minutes\ncisco WS-C2960X-48FPS-L (APM86XXX) processor (revision B0) with 524288K bytes of memory.\n"
                "Processor board ID FCW1234A0AB\nLast reset from power-on\n512K bytes of flash-simulated non-volatile configuration memory.\n"
                "Base ethernet MAC Address       : 0C:D0:F8:E4:00:00\nModel number                    : WS-C2960X-48FPS-L\n"
                "System serial number            : FCW1234A0AB\n" % self.host())

    def poe_rows(self):
        for n in self.names[:48]:
            s = "Gi" + n[15:]
            yield s, "off" if "power inline never" in self.ifs[n] else "auto", self.powered.get(s)

    def env(self):
        return ("SWITCH 1 FAN 1 is OK\nSWITCH 1 FAN 2 is OK\nSWITCH 1: SYSTEM TEMPERATURE is OK\nSystem Temperature Value: 41 Degree Celsius\n"
                "System Temperature State: GREEN\nYellow Threshold : 66 Degree Celsius\nRed Threshold    : 76 Degree Celsius\n")

    def interfaces(self):
        return re.sub(r"(?s)^GigabitEthernet0/0 is.*?\nVlan1", "Vlan1", fakeios.FakeIos.interfaces(self))

    def lldp(self):
        return fakeios.FakeIos.lldp(self).replace("Te1/1/4", "Gi1/0/48")

    def running(self):
        return fakeios.FakeIos.running(self) + "\n"


def serve(ios):
    """One JSON line in ([kind, args]), one out ([ok, text]). Returns the port."""
    class H(socketserver.StreamRequestHandler):
        def handle(self):
            for line in self.rfile:
                f = bytes.fromhex(line.decode().strip()).decode("latin-1").split("\x1f")
                try:
                    with lock:
                        out = "0" + (ios.execute(f[1]) if f[0] == "exec" else ios.ios_config(f[1:]))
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
