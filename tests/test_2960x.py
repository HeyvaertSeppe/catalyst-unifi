"""The 2960-X agent under a real tclsh, against a pretend IOS and a pretend controller.
TCLSH=<path> picks the interpreter; IOS has Tcl 8.3.4, so run it with that one as well (see README)."""
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import tempfile
import threading
import time
import unittest

import fake2960
import controller
import aes
import inform
import snappy

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TCLSH = os.environ.get("TCLSH", "tclsh")


def plain(obj, mac, key):
    """As the real controller answers, also a device that compresses: it never does so itself."""
    body, iv = json.dumps(obj, separators=(",", ":")).encode(), os.urandom(16)
    head = inform.HEADER.pack(b"TNBU", 0, bytes.fromhex(mac.replace(":", "")), 9, iv, 1, len(body) + 16)
    return head + aes.GCM(bytes.fromhex(key)).seal(iv, body, head)


def unpack(raw, key, mac=None):
    flags = inform.HEADER.unpack(raw[:40])[3]
    assert flags == 13, flags
    try:
        body = aes.GCM(bytes.fromhex(key)).open(raw[16:32], raw[40:], raw[:40])
    except ValueError as exc:
        raise inform.InformError(str(exc))
    return json.loads(snappy.decompress(body).decode())


CFG = """switch.port.5.name=Kantoor "AP" \\ 1
switch.port.6.poe=shutdown
switch.vlan.1.port.7.mode=
switch.vlan.2.port.7.mode=untagged
switch.vlan.3.port.7.mode=
switch.vlan.2.port.8.mode=
switch.vlan.3.port.8.mode=
switch.port.9.status=disabled
switch.port.10.isolation=enabled
switch.port.11.stormctrl.status=enabled
switch.port.11.stormctrl.type=rate
switch.port.11.stormctrl.bcast=2000
switch.port.12.autoneg=disabled
switch.port.12.speed=100
switch.port.13.opmode=aggregate
switch.port.13.lag=2
switch.port.14.opmode=aggregate
switch.port.14.lag=2
switch.port.15.stp.bpdu_guard=enabled
switch.vlan.3.port.16.mode=
switch.vlan.2.port.16.voice=enabled
switch.port.17.opmode=mirror
switch.port.17.mirror_port=1
switch.port.48.status=disabled
switch.port.48.name=Niet doen
resolv.host.1.name=Kast 1"""


class Agent2960(unittest.TestCase):
    def setUp(self):
        self.old, inform.encode, inform.decode = (inform.encode, inform.decode), plain, unpack
        self.c, self.f, self.d = controller.Controller(), fake2960.Fake2960(), tempfile.mkdtemp()
        self.port = fake2960.serve(self.f)
        self.c.adopt = True
        self.set("on")

    def tearDown(self):
        inform.encode, inform.decode = self.old
        self.c.close()
        self.f.server.shutdown()
        self.f.server.server_close()
        shutil.rmtree(self.d)

    def set(self, apply, **kw):
        with open(self.d + "/unifi2960x.set", "w") as f:
            f.write("inform=%s\napply=%s\n" % (self.c.url, apply) + "".join("%s=%s\n" % x for x in kw.items()))

    def run_agent(self, secs=4, words=("run",), typed=""):
        r = subprocess.run([TCLSH, ROOT + "/tests/shim2960.tcl", ROOT + "/dist/2960x/unifi2960x.tcl", str(self.port), self.d] + list(words),
                           env=dict(os.environ, ROUND=str(secs)), input=typed, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.stderr, "")
        return r.stdout

    def read(self, name):
        with open(os.path.join(self.d, name)) as f:
            return f.read()

    def lines(self, n):
        return self.f.ifs["GigabitEthernet1/0/%d" % n]

    def config(self, extra=CFG, vlans=(1, 20, 30)):
        self.c.push(controller.system_cfg(52, vlans, extra))

    # --- finding the controller ---
    def seek(self, hosts, secs=4):
        """One round of an agent that has no address of a controller; hosts: {address: port on this computer}."""
        if not os.path.exists(self.d + "/unifi2960x.set"):
            with open(self.d + "/unifi2960x.set", "w") as f:
                f.write("apply=off\ninform=\nuplink=\nreset=0\n")
        os.environ["HOSTS"] = " ".join("%s %d" % x for x in hosts.items())
        try:
            self.run_agent(secs)
        finally:
            del os.environ["HOSTS"]
        self.assertFalse([l for l in self.f.top if "synwait" in l])
        state = {}
        for x in "ab":
            if os.path.exists(self.d + "/unifi2960x." + x):
                new = dict(l.split("=", 1) for l in self.read("unifi2960x." + x).split("\n") if "=" in l)
                state = new if int(new["nr"]) > int(state.get("nr", 0)) else state
        return state

    def port_of(self, c):
        return c.server.server_address[1]

    def test_finds_the_controller(self):
        """The switch got 192.168.1.2 and the controller has .200: found from the switch's own address and mask."""
        os.remove(self.d + "/unifi2960x.set")
        self.f.controller, self.f.hosts = "192.168.1.1", ["192.168.1.60", "192.168.1.200"]
        s = self.seek({"192.168.1.200": self.port_of(self.c)}, 9)
        self.assertEqual((s["url"], s["adopted"], s["ctl"], s["ctlurl"]), ("http://192.168.1.200:8080/inform", "1", self.c.uuid, s["url"]), self.f.logged)
        self.assertIn("found the UniFi controller on 192.168.1.200: press Adopt there", self.f.logged)
        self.assertIn("(found by itself)", self.run_agent(4, ("status",)))
        # it moves: only the same controller will do, not another one that is there as well
        other = controller.Controller()
        other.uuid = "11111111-eaa6-4e0d-b528-f60772a90cab"
        try:
            self.f.hosts, n = ["192.168.1.9", "192.168.1.77"], len(self.c.seen)
            s = self.seek({"192.168.1.9": self.port_of(other), "192.168.1.77": self.port_of(self.c)}, 24)
            self.assertEqual((s["url"], s["adopted"], other.seen), ("http://192.168.1.77:8080/inform", "1", []), self.f.logged)
            self.seek({"192.168.1.77": self.port_of(self.c)}, 4)
            self.assertGreater(len(self.c.seen), n)
        finally:
            other.close()

    def test_finds_it_in_a_larger_network(self):
        os.remove(self.d + "/unifi2960x.set")
        self.f.net, self.f.controller, self.f.hosts = "10.1.1.51/22", "10.1.1.1", ["10.1.2.219"]
        s = self.seek({"10.1.2.219": self.port_of(self.c)}, 12)
        self.assertEqual((s["url"], s["adopted"]), ("http://10.1.2.219:8080/inform", "1"), self.f.logged)
        self.assertEqual({p.rsplit(".", 1)[0] for p in self.f.pings if p[0] == "1"}, {"10.1.%d" % n for n in range(4)})

    def test_several_controllers(self):
        """Each of them lists the switch, and a person adopts it in one."""
        os.remove(self.d + "/unifi2960x.set")
        other = controller.Controller()
        other.uuid = "11111111-eaa6-4e0d-b528-f60772a90cab"
        self.c.adopt = False
        try:
            self.f.hosts, self.f.controller = ["192.168.1.9", "192.168.1.200"], "192.168.1.1"
            self.seek({"192.168.1.9": self.port_of(other), "192.168.1.200": self.port_of(self.c)}, 16)
            self.assertTrue(self.c.seen and other.seen, self.f.logged)
            self.c.adopt = True
            s = self.seek({"192.168.1.9": self.port_of(other), "192.168.1.200": self.port_of(self.c)}, 16)
            self.assertEqual((s["url"], s["adopted"]), ("http://192.168.1.200:8080/inform", "1"))
        finally:
            other.close()

    def test_controller_by_name_and_what_is_not_one(self):
        os.remove(self.d + "/unifi2960x.set")
        with socket.socket() as mute:           # takes the connection and never says a word
            mute.bind(("127.0.0.1", 0))
            mute.listen(5)
            self.f.hosts, self.f.controller = ["192.168.1.200"], "192.168.1.1"
            hosts = {"192.168.1.1": mute.getsockname()[1], "192.168.1.200": self.port_of(self.c), "10.9.9.9": self.port_of(self.c)}
            self.assertEqual(self.seek(hosts, 9)["url"], "http://192.168.1.200:8080/inform", self.f.logged)
            self.f.dns, self.f.pings = "10.9.9.9", []
            self.run_agent(4, ("controller", "auto"))
            s = self.seek(hosts, 9)
            self.assertEqual((s["url"], [p for p in self.f.pings if p != "unifi"]), ("http://10.9.9.9:8080/inform", []))
        self.run_agent(4, ("controller", "192.168.1.5"))        # and what a person types stays
        self.assertIn("inform=http://192.168.1.5:8080/inform", self.read("unifi2960x.set"))

    def test_no_controller_yet(self):
        os.remove(self.d + "/unifi2960x.set")
        s = self.seek({}, 4)
        self.assertEqual((s.get("url", ""), s.get("adopted", "0")), ("", "0"))
        self.assertTrue([l for l in self.f.logged if l.startswith("no UniFi controller found yet")])
        self.assertIn("not found yet", self.run_agent(4, ("status",)))

    # --- what the page of the switch asks for ---
    def web(self, *words):
        self.n = getattr(self, "n", 0) + 1
        self.assertEqual(self.run_agent(4, ("web", str(self.n)) + words), "")       # an applet has nowhere to say it
        out = self.read("unifi2960x.out")
        self.assertTrue(out.startswith("id=%d\n" % self.n) and out.endswith("\nend\n"), out)
        return out.split("\n", 1)[1][:-5].strip()

    def test_page_switches_ports(self):
        self.set("off")
        self.assertEqual(self.web("port", "Gi1-0-6", "poeoff"), "Done.")
        self.assertIn("power inline never", self.lines(6))
        self.web("port", "Gi1-0-6", "poeon")
        self.web("port", "Gi1-0-7", "off")
        self.assertNotIn("power inline never", self.lines(6))
        self.assertIn("shutdown", self.lines(7))
        self.web("port", "Gi1-0-7", "on")
        self.assertEqual((self.lines(6), self.lines(7)), ([], []))
        self.assertEqual(self.web("port", "Gi1-0-2", "cycle"), "Done.")
        self.assertIn("the way to your network", self.web("port", "Gi1-0-48", "off"))
        self.assertIn("has no PoE", self.web("port", "Gi1-0-49", "poeoff"))
        for bad in (("port", "Gi9-0-1", "off"), ("port", "Vlan1", "off"), ("port", "Gi1-0-6", "reload"), ("test;", "x", "x"), ("status", "x", "x")):
            self.assertIn("Not done", self.web(*bad))
        self.assertEqual((self.lines(6), self.lines(48), self.lines(49)), ([], [], []))

    def test_page_and_unifi(self):
        self.config()
        self.set("off")
        self.run_agent()
        plan = self.web("plan", "x", "x")
        self.assertRegex(plan, r"(?m)^\S[^:]*: .*\n    \S")
        self.assertIn("Done", self.web("apply", "on", "x"))
        self.assertIn("apply=on", self.read("unifi2960x.set"))
        self.run_agent()
        self.assertIn("shutdown", self.lines(9))
        self.assertIn("UniFi manages the ports", self.web("port", "Gi1-0-6", "poeoff"))
        self.web("restart", "on", "x")
        self.web("pace", "calm", "x")
        self.web("uplink", "Gi1-0-48", "x")
        self.web("apply", "off", "x")
        s = self.read("unifi2960x.set")
        self.assertTrue(all(x in s for x in ("restart=on", "pace=calm", "uplink=Gi1/0/48", "apply=off")), s)
        self.assertIn("Copied to flash:", self.web("backup", "x", "x"))
        self.web("controller", "auto", "x")
        self.assertIn("inform=\n", self.read("unifi2960x.set"))
        self.assertEqual(self.run_agent(4, ("web", "x", "test", "x", "x")), "")
        self.web("reload", "x", "x")
        self.assertEqual(self.f.ran, ["unifi-reload"])

    def test_adopts_and_configures(self):
        self.config()
        self.run_agent()
        x = self.c.seen[-1]
        self.assertEqual((x["default"], x["cfgversion"], x["model"], len(x["port_table"])), (False, self.c.version, "US48PRO", 52), self.f.logged)
        self.assertNotIn("commit_errors", x)
        self.assertIn('description Kantoor "AP" \\ 1', self.lines(5))
        self.assertIn("switchport trunk allowed vlan 1,20,30", self.lines(5))
        self.assertIn("power inline never", self.lines(6))
        self.assertIn("switchport access vlan 20", self.lines(7))
        self.assertIn("switchport mode access", self.lines(8))
        self.assertIn("shutdown", self.lines(9))
        self.assertIn("switchport protected", self.lines(10))
        self.assertIn("storm-control broadcast level pps 2k", self.lines(11))
        self.assertEqual([l for l in self.lines(12) if l.startswith(("speed", "duplex"))], ["speed 100", "duplex full"])
        for n in (13, 14):
            self.assertIn("channel-group 2 mode active", self.lines(n))
        self.assertIn("switchport mode trunk", self.f.ifs["Port-channel2"])
        self.assertIn("spanning-tree bpduguard enable", self.lines(15))
        self.assertIn("switchport voice vlan 20", self.lines(16))
        self.assertIn("monitor session 1 destination interface Gi1/0/17", [l.replace("GigabitEthernet", "Gi") for l in self.f.top])
        # the port towards the controller: a trunk that keeps its untagged VLAN, and nothing else
        self.assertEqual(self.lines(48), ["switchport mode trunk"])
        self.assertIn("hostname Kast1", self.f.top)
        self.assertEqual(set(self.f.vlans), {1, 20, 30})
        # a second round finds nothing to do and goes on with the same adoption
        sent, seen = len(self.f.sent), len(self.c.seen)
        self.run_agent(2)
        self.assertEqual(self.f.sent[sent:], [])
        self.assertFalse(self.c.seen[seen]["default"])
        # what is changed by hand is put back, and a VLAN the agent made goes away with its network
        self.lines(9).remove("shutdown")
        self.f.vlans[77] = "mine"
        self.config("", (1, 20))
        self.run_agent()
        self.assertEqual(set(self.f.vlans), {1, 20, 77})
        self.assertNotIn("shutdown", self.lines(9))
        self.assertNotIn("Port-channel2", self.f.ifs)
        self.assertFalse([l for l in self.f.top if "monitor" in l])

    def test_changes_nothing_until_allowed(self):
        self.set("off")
        self.config()
        self.run_agent()
        self.assertEqual(self.f.sent, [])
        self.assertEqual(self.c.seen[-1]["cfgversion"], self.c.version)
        out = self.run_agent(words=("plan",))
        self.assertIn("switchport access vlan 20", out)
        self.assertIn("Nothing changed", self.run_agent(words=("apply", "on"), typed="n\n"))
        self.run_agent(words=("apply", "on"), typed="y\n")
        self.assertIn("apply=on", self.read("unifi2960x.set"))
        self.run_agent()
        self.assertIn("switchport access vlan 20", self.lines(7))
        self.assertIn("adopted     yes", self.run_agent(words=("status",)))

    def test_uplink_that_cuts_the_controller_off_is_put_back(self):
        self.config("")
        ask = self.f.ios_config

        def cutting(lines):
            out = ask(lines)
            if "switchport mode trunk" in self.lines(48):
                self.c.server.shutdown()
                self.c.server.server_close()
            return out
        self.f.ios_config = cutting
        self.run_agent(5)
        self.assertNotIn("switchport mode trunk", self.lines(48))
        self.assertTrue([l for l in self.f.logged if "changing it back" in l], self.f.logged)
        self.c.server.shutdown = self.c.server.server_close = lambda: None

    def test_commands(self):
        self.config("", (1,))
        self.run_agent()
        self.f.errdis["GigabitEthernet1/0/3"] = "bpduguard"
        self.c.once = [{"_type": "cmd", "cmd": "power-cycle", "port": 2}, {"_type": "cmd", "cmd": "port-recovery", "port": 3},
                       {"_type": "cmd", "cmd": "block-sta", "mac": "00:11:22:33:44:55"}, {"_type": "cmd", "cmd": "power-cycle", "port": 48},
                       {"_type": "reboot"}, {"_type": "upgrade", "version": "9"}, {"_type": "noop", "interval": 1, "x": {"a": ["}\"", 1]}}]
        self.f.sent[:] = []
        self.run_agent()
        self.assertEqual([l.strip() for l in self.f.sent if "power" in l], ["power inline never", "power inline auto"])
        self.assertEqual(self.f.errdis, {})
        self.assertIn("mac address-table static 0011.2233.4455 vlan 1 drop", self.f.top)
        self.assertFalse([l for l in self.f.sent if "reload" in l])
        self.assertFalse([l for l in self.f.logged if "problem" in l], self.f.logged)

    def test_refuses_forged_and_old_answers(self):
        self.config("", (1,))
        self.run_agent()
        old = plain({"_type": "setparam", "system_cfg": controller.system_cfg(52, (1,), "switch.port.1.status=disabled"),
                     "server_time_in_utc": "5"}, "0c:d0:f8:e4:00:00", controller.KEY)
        for raw in (old, old[:-1] + bytes([old[-1] ^ 1]), b"TNBU" + b"\0" * 80, old[:15] + b"\0" + old[16:]):
            self.c.raw = raw
            self.run_agent(1)
            self.assertNotIn("shutdown", self.lines(1))

    def test_forget_and_counters_beyond_32_bits(self):
        self.f.start = time.time() - 9000000
        self.config("", (1,))
        self.run_agent()
        row = self.c.seen[-1]["port_table"][47]
        self.assertGreater(row["rx_bytes"], 2 ** 33)
        self.assertGreater(max(x["port_table"][47].get("rx_bytes-r", 0) for x in self.c.seen), 1000)
        self.run_agent(words=("forget",))
        self.c.adopt = False
        n = len(self.c.seen)
        self.run_agent(2)
        self.assertTrue(self.c.seen[n]["default"])
        self.assertTrue([l for l in self.f.logged if "press Adopt" in l])

    def test_damaged_state_file(self):
        self.config("", (1,))
        self.run_agent()
        names = [n for n in os.listdir(self.d) if not n.endswith(".set")]
        newest = max(names, key=lambda n: int(self.read(n).split("nr=")[1].split()[0]))
        with open(os.path.join(self.d, newest), "r+") as f:
            f.truncate(300)
        n = len(self.c.seen)
        self.run_agent(2)
        self.assertFalse(self.c.seen[n]["default"], "the older copy should have been used")

    def test_snooping_trusts_the_uplink(self):
        self.config("switch.dhcp_snoop.status=enabled")
        self.run_agent()
        self.assertIn("ip dhcp snooping trust", self.lines(48))
        self.assertIn("ip dhcp snooping", self.f.top)
        self.assertNotIn("commit_errors", self.c.seen[-1], self.f.logged)

    def real(self, change=lambda t: t):
        """What UniFi Network 10.6.111 sent for a site with networks routed by the switch, ACLs, isolation, 802.1X and port limits."""
        with open(ROOT + "/tests/data/unifi-l3.cfg") as f:
            self.c.push(change(f.read()))

    def section(self, head):
        out, on = [], False
        for l in self.f.running().split("\n"):
            if on and not l.startswith(" "):
                break
            if on:
                out.append(l.strip())
            on = on or l == head
        return out

    def test_routes_between_networks(self):
        self.f.template = "lanbase-routing"
        self.f.arps = [("192.168.120.7", "0011.2233.4477", 120)]
        self.f.macs.append(("0011.2233.4477", 120, "Gi1/0/3"))
        self.real()
        self.run_agent(6)
        self.assertEqual(self.section("interface Vlan120")[:2], ["description UniFi L20", "ip address 192.168.120.1 255.255.255.0"])
        self.assertIn("ip helper-address 192.168.1.10", self.section("interface Vlan130"))
        self.assertIn("ip address 10.255.253.2 255.255.255.0", self.section("interface Vlan4040"))
        for l in ("ip routing", "ip route 0.0.0.0 0.0.0.0 10.255.253.1 name unifi", "ip route 10.8.0.0 255.255.0.0 Null0 name unifi", "vtp mode transparent",
                  "ip route 172.30.0.0 255.255.0.0 Vlan130 name unifi", "ip dhcp excluded-address 192.168.120.1 192.168.120.5"):
            self.assertIn(l, self.f.top)
        self.assertEqual(self.section("ip dhcp pool unifi-120"), ["network 192.168.120.0 255.255.255.0", "default-router 192.168.120.1", "dns-server 1.1.1.1 9.9.9.9"])
        self.assertIn("client-identifier 0100.1122.3344.01", self.section("ip dhcp pool unifi-120-192.168.120.50"))
        # the switch's own network and address are not touched, and the uplink carries the VLAN towards the gateway
        self.assertFalse([l for l in self.f.sent if l == "interface Vlan1"])
        self.assertEqual([l for l in self.lines(48) if "access-group" in l], [])
        rules = [l.split()[-1] for l in self.f.running().split("\n") if l.startswith("ip access-list")]
        self.assertEqual(len(rules), 1)
        body = self.section("ip access-list extended " + rules[0])
        self.assertEqual((body[0], body[-1]), ("deny   ip 192.168.120.0 0.0.0.255 192.168.140.0 0.0.0.255", "permit ip any any"))
        self.assertLess(body.index("permit ip 192.168.140.0 0.0.0.255 host 192.168.140.1"), body.index("deny   ip 192.168.140.0 0.0.0.255 192.168.0.0 0.0.255.255"))
        for where in (self.lines(5), self.section("interface Vlan120")):
            self.assertIn("ip access-group %s in" % rules[0], where)
        self.assertIn("srr-queue bandwidth limit 10", self.lines(20))
        self.assertIn("switchport port-security mac-address 0011.2233.4401", self.lines(21))
        x = self.c.seen[-1]
        self.assertEqual(x["switch_caps"]["feature_caps"] & 1, 1)
        self.assertEqual([(e["name"], e["mac"]) for e in x["ethernet_table"]], [("eth0", x["mac"]), ("rt0", "0c:d0:f8:e4:00:42")])
        self.assertTrue([l for l in self.f.logged if l.startswith("waiting: 802.1X")])
        self.assertNotIn("router", x["commit_errors"])
        self.assertIn("aaa new-model", x["commit_errors"])
        self.assertEqual([m["ip"] for y in self.c.seen for m in y["port_table"][2].get("mac_table", ())][-1], "192.168.120.7")
        # nothing left to do in a second round
        n = len(self.f.sent)
        self.run_agent(2)
        self.assertEqual(self.f.sent[n:], [])
        # one network changes, one goes away, the rules go: only that is typed
        def change(t):
            keep = [l for l in t.split("\n") if not l.startswith(("switch.acl.", "switch.routing_interface.5.", "switch.dhcp_guard")) and "guest" not in l]
            return "\n".join(keep).replace("ipend=192.168.120.254", "ipend=192.168.120.100").replace("dns.2=9.9.9.9", "dns.2=8.8.8.8")
        self.real(change)
        self.run_agent(6)
        self.assertEqual(self.section("interface Vlan140"), [])
        self.assertNotIn("Vlan140", self.f.ifs)
        self.assertFalse([l for l in self.f.running().split("\n") if "unifi-140" in l or "access-group" in l or "access-list" in l])
        self.assertIn("dns-server 1.1.1.1 8.8.8.8", self.section("ip dhcp pool unifi-120"))
        self.assertIn("ip dhcp excluded-address 192.168.120.101 192.168.120.254", self.f.top)
        self.assertFalse([l for l in self.f.top if "192.168.140" in l])
        self.assertNotIn("no ip dhcp pool unifi-120", self.f.sent)
        # no switch-routed networks any more: the switch is as before
        self.config("", (1, 20))
        self.run_agent(6)
        self.assertFalse([l for l in self.f.running().split("\n") if "ip route" in l or l == "ip routing" or "pool" in l or "excluded" in l or "interface Vlan" in l and l != "interface Vlan1"])

    def test_routing_waits_for_the_template(self):
        self.real()
        self.run_agent()
        x = self.c.seen[-1]
        self.assertEqual((x["switch_caps"]["feature_caps"] & 1, x["switch_caps"]["max_l3_intf"]), (0, 0))
        self.assertIn("unifi routing on", x["commit_errors"])
        self.assertNotIn("ip routing", self.f.top)
        self.assertNotIn("Vlan120", self.f.ifs)
        self.assertIn("reload", self.run_agent(words=("routing", "on")))
        self.assertIn("ready after a restart", self.run_agent(words=("status",)))
        self.f.reload()
        self.run_agent(6)
        self.assertIn("ip routing", self.f.top)
        self.assertEqual(self.c.seen[-1]["switch_caps"]["feature_caps"] & 1, 1)

    def test_routing_that_cuts_the_controller_off_is_undone(self):
        self.f.template, self.f.defgw = "lanbase-routing", "192.168.1.1"      # the controller is in another network
        self.f.top.append("ip default-gateway 192.168.1.1")
        self.real()
        ask, addr = self.f.ios_config, self.c.server.server_address

        def cutting(lines):
            out = ask(lines)
            if "ip routing" in self.f.top and self.c.server:
                self.c.server.shutdown()
                self.c.server.server_close()
                self.c.server = None
            return out
        self.f.ios_config = cutting
        self.run_agent(5)
        self.assertIn("ip route 127.0.0.1 255.255.255.255 192.168.1.1 name unifi", self.f.sent)
        self.assertTrue([l for l in self.f.logged if "changing them back" in l], self.f.logged)
        self.assertFalse([l for l in self.f.top if l.startswith("ip rout")])
        self.assertIn("ip default-gateway 192.168.1.1", self.f.top)
        n = len(self.f.sent)
        self.run_agent(3)       # not again and again
        self.assertNotIn("ip routing", self.f.sent[n:])
        self.c.server = type("S", (), {"shutdown": lambda s: None, "server_close": lambda s: None})()

    def test_addresses_and_vtp_of_somebody_else(self):
        self.f.template, self.f.domain = "lanbase-routing", "HOME"
        self.f.ifs["Vlan120"] = ["ip address 192.168.120.9 255.255.255.0"]
        self.f.top += ["ip route 0.0.0.0 0.0.0.0 192.168.1.1", "ip dhcp excluded-address 172.20.0.1", "ip routing"]
        self.real()
        self.run_agent(5)
        self.assertEqual(self.f.ifs["Vlan120"], ["ip address 192.168.120.9 255.255.255.0"])
        self.assertNotIn("ip route 0.0.0.0 0.0.0.0 10.255.253.1 name unifi", self.f.top)
        self.assertNotIn("vtp mode transparent", self.f.sent)
        for text in ("already has an address", "VTP domain HOME"):
            self.assertIn(text, self.c.seen[-1]["commit_errors"])
        self.config("", (1, 20))
        self.run_agent(5)
        for l in ("ip routing", "ip route 0.0.0.0 0.0.0.0 192.168.1.1", "ip dhcp excluded-address 172.20.0.1"):
            self.assertIn(l, self.f.top)
        self.assertIn("Vlan120", self.f.ifs)

    def test_update_asks_for_the_settings_again(self):
        self.config("", (1, 20))
        self.run_agent()
        for x in "ab":
            f = self.d + "/unifi2960x." + x
            if os.path.exists(f):
                text = re.sub("ver=[0-9.]+", "ver=1.0", open(f).read())
                open(f, "w").write(text)
        n = len(self.c.seen)
        self.run_agent(2)
        self.assertEqual(self.c.seen[n]["cfgversion"], "?")
        self.assertNotEqual(self.c.seen[-1]["cfgversion"], "?")

    def test_radius(self):
        self.f.top.append("aaa new-model")
        self.f.sessions = {"Gi1/0/23": "0011.2233.4423"}
        self.real()
        self.run_agent(5)
        name = [l.split()[-1] for l in self.f.running().split("\n") if l.startswith("radius server")][0]
        self.assertEqual(self.section("radius server " + name), ["address ipv4 192.168.1.1 auth-port 1812 acct-port 1813", "key radsecret"])
        self.assertEqual(self.section("aaa group server radius unifi"), ["server name " + name])
        for l in ("authentication host-mode multi-host", "authentication port-control auto", "authentication event fail action authorize vlan 20", "dot1x pae authenticator"):
            self.assertIn(l, self.lines(22))
        self.assertIn("mab", self.lines(23))
        self.assertNotIn("dot1x pae authenticator", self.lines(5))
        rows = self.c.seen[-1]["port_table"]
        self.assertEqual([(rows[i]["dot1x_mode"], rows[i]["dot1x_status"]) for i in (4, 21, 22)],
                         [("force_auth", "authorized"), ("auto", "unauthorized"), ("mac_based", "authorized")])
        n = len(self.f.sent)
        self.run_agent(2)
        self.assertEqual(self.f.sent[n:], [])
        self.real(lambda t: t.replace("secret=radsecret", "secret=other").replace("switch.port.23.dot1x.mode=mac_based", "switch.port.23.dot1x.mode=auto"))
        self.run_agent(5)
        self.assertEqual(self.f.running().count("\nradius server"), 1)
        self.assertIn("key other", self.f.running())
        self.assertNotIn("mab", self.lines(23))
        self.config("switch.dot1x.status=disabled")
        self.run_agent(5)
        self.assertFalse([l for l in self.f.running().split("\n") if "radius" in l or "dot1x" in l or "authentication" in l])
        self.assertIn("aaa new-model", self.f.top)

    def test_other_port_settings(self):
        self.config("switch.port.5.flowctrl=enabled\nswitch.port.5.lldpmed.opmode=disabled\nswitch.port.6.egress_rate_limit_kbps=500000\n"
                    "switch.port.7.port-security=enabled\nswitch.port.7.port-security.mac.1=00:11:22:33:44:07\n"
                    "switch.vlan.2.igmp_querier_status=true\nswitch.vlan.2.igmp_querier=192.168.20.1\nswitch.vlan.2.igmp_fastleave=true")
        self.run_agent(5)
        self.assertNotIn("commit_errors", self.c.seen[-1], self.f.logged)
        self.assertIn("flowcontrol receive desired", self.lines(5))
        self.assertIn("no lldp med-tlv-select network-policy", self.lines(5))
        self.assertIn("srr-queue bandwidth limit 50", self.lines(6))
        self.assertIn("switchport port-security mac-address 0011.2233.4407 vlan 30", self.lines(7))
        for l in ("ip igmp snooping querier", "ip igmp snooping vlan 20 querier address 192.168.20.1", "ip igmp snooping vlan 20 immediate-leave",
                  "no ip igmp snooping vlan 30 querier"):
            self.assertIn(l, self.f.top)
        self.config("switch.vlan.2.port.7.mode=\nswitch.vlan.3.port.7.mode=\nswitch.port.7.port-security=enabled\nswitch.port.7.port-security.mac.1=00:11:22:33:44:08")
        self.run_agent(5)
        self.assertNotIn("commit_errors", self.c.seen[-1], self.f.logged)
        self.assertEqual([l for l in self.lines(7) if "mac-address" in l], ["switchport port-security mac-address 0011.2233.4408"])
        self.assertFalse([l for l in self.lines(5) + self.lines(6) if l.startswith(("flow", "no lldp", "srr"))])
        self.assertFalse([l for l in self.f.top if "querier" in l and not l.startswith("no ")])

    def take_over(self, name, vlans, taken):
        data = os.path.join(ROOT, "tests", "data")
        self.f.load(open(os.path.join(data, name)).read(), vlans)
        self.set("auto")
        self.config("", (1, 20))
        before = json.dumps(self.f.ifs)
        self.run_agent()
        self.assertEqual(self.f.sent, [], self.f.logged)
        mine = self.c.seen[-1]["sys_stats"]["ios_import"]
        self.assertEqual(mine["state"], "auto")
        self.assertIn("are not those of the switch yet", mine["left"])
        # what a real UniFi 10.6 sent after unifi-import.js had made its settings out of this
        cfg = open(os.path.join(data, taken)).read()
        self.c.push(cfg)
        self.run_agent()
        self.assertEqual(self.c.seen[-1]["sys_stats"]["ios_import"], {"agent": mine["agent"], "state": "on", "left": ""}, self.f.logged)
        self.assertEqual(json.dumps(self.f.ifs), before)
        self.assertNotIn("commit_errors", self.c.seen[-1])
        copy = [f for f in os.listdir(self.d) if re.match(r"before-unifi-[0-9-]+\.cfg$", f)]
        self.assertEqual(len(copy), 1)
        text = self.read(copy[0])
        self.assertTrue(text.startswith("version 15.2\n") and text.endswith("\nend\n"), text[:200])
        return mine, cfg

    def test_takes_over_a_configuration(self):
        mine, cfg = self.take_over("2960x-48lps.cfg", {1: "default", 2: "thuis", 10: "VLAN0010"}, "unifi-48lps.cfg")
        self.assertEqual([(g["ports"], g["native"], g.get("tagged"), g.get("edge"), g.get("guard")) for g in mine["groups"]], [
            ("1-5,7-23", 2, None, 1, 1), ("6", 10, None, 1, 1), ("24-47", 1, None, None, 1), ("48", 1, "1-2,10", None, None), ("49-52", 1, None, None, None)])
        self.assertEqual((mine["host"], mine["uplink"], mine["vlans"]), ("c2960x", 48, {"1": "default", "2": "thuis", "10": "VLAN0010"}))
        for l in ("ip routing", "ip route 0.0.0.0 0.0.0.0 192.168.2.1", "ip route 0.0.0.0 0.0.0.0 10.1.1.1"):
            self.assertIn(l, self.f.top)
        # from here on it is UniFi's: a change arrives, at that port only
        rows = dict(re.findall(r"switch\.vlan\.(\d+)\.id=(\d+)", cfg))
        for i, v in rows.items():
            cfg = re.sub(r"(?m)^switch\.vlan\.%s\.port\.3\.mode=.*\n" % i, "", cfg) + "switch.vlan.%s.port.3.mode=%s\n" % (i, "untagged" if v == "10" else "")
        cfg = re.sub(r"(?m)^switch\.port\.3\.pvid=.*\n", "", cfg)
        before = dict((n, list(l)) for n, l in self.f.ifs.items())
        self.c.push(cfg)
        self.run_agent()
        self.assertIn("switchport access vlan 10", self.lines(3))
        self.assertEqual([n for n in before if before[n] != self.f.ifs[n]], ["GigabitEthernet1/0/3"])
        # adopted anew: it waits again
        self.run_agent(words=("apply", "auto"))
        self.config("", (1, 20))
        n = len(self.f.sent)
        self.run_agent()
        self.assertEqual(self.f.sent[n:], [])

    def test_takes_over_a_mixed_configuration(self):
        mine, _ = self.take_over("2960x-mixed.cfg", {1: "default", 20: "Kantoor", 30: "Gasten", 40: "telefoon", 999: "dood"}, "unifi-mixed.cfg")
        g = dict((x["ports"], x) for x in mine["groups"])
        self.assertEqual(g["20-21"], {"ports": "20-21", "native": 1, "tagged": "1,20,30", "lag": 5})
        self.assertEqual(g["1"]["voice"], 40)
        self.assertEqual(g["7"], {"ports": "7", "native": 1, "isolated": 1, "bcast": 10, "mcast": 5, "storm": "level"})
        self.assertIn("channel-group 5 mode active", self.lines(20))

    def test_a_trunk_by_agreement_counts_as_a_trunk(self):
        self.f.trunks.add("Gi1/0/2")
        self.f.vlans[20] = "x"
        self.set("auto")
        self.config("", (1, 20))
        self.run_agent()
        g = [x for x in self.c.seen[-1]["sys_stats"]["ios_import"]["groups"] if x["ports"].startswith("2")]
        self.assertEqual(g, [{"ports": "2", "native": 1, "tagged": "1-4094"}])

    def test_backup(self):
        out = self.run_agent(words=("backup",))
        name = re.search(r"flash:(before-unifi-\S+\.cfg)", out).group(1)
        self.assertIn("hostname Switch", self.read(name))
        self.assertIn("default", self.read(name.replace(".cfg", ".vlans")))

    def test_locate_and_statistics(self):
        self.config("", (1,))
        self.run_agent()
        self.c.once = [{"_type": "cmd", "cmd": "set-locate"}, {"_type": "cmd", "cmd": "clear-counters", "port": 4}, {"_type": "cmd", "cmd": "clear-all-counters"}]
        self.run_agent()
        self.assertEqual((self.f.beacon, self.f.cleared), ("on", ["Gi1/0/4", ""]))
        self.assertTrue(self.c.seen[-1]["locating"])

    def test_the_uplink_is_where_the_router_is(self):
        # the controller (0a0b.0c0d.0e0f) hangs on port 6 and the router on port 48, and that one is not in the MAC table yet
        self.f.router = "192.168.2.1"
        self.f.arps = [("192.168.2.1", "0011.2233.4488", 2)]
        self.f.macs = [("0a0b.0c0d.0e0f", 10, "Gi1/0/6")]
        self.f.asleep = [("0011.2233.4488", 2, "Gi1/0/48")]
        self.assertRegex(self.run_agent(words=("status",)), r"uplink +Gi1/0/48\n")
        # silent router: rather no uplink than the wrong one
        self.f.macs = self.f.macs[:1]
        self.assertRegex(self.run_agent(words=("status",)), r"uplink +NOT FOUND")
        # unless it was chosen
        self.run_agent(words=("uplink", "Gi1/0/48"))
        self.assertRegex(self.run_agent(words=("status",)), r"uplink +Gi1/0/48\n")

    def test_own_address_pace_and_version(self):
        self.f.arps = [("10.1.2.3", "0011.2233.4488", 10)]
        self.run_agent()
        first, last = self.c.seen[0], self.c.seen[-1]
        self.assertEqual(first["ip"][:8], "192.0.2.")     # not yet adopted: UniFi must not try SSH
        self.assertEqual(last["ip"], "192.168.1.2")       # the one in the controller's VLAN
        self.assertEqual(last["inform_min_interval"], 90)
        self.assertGreater([int(x) for x in last["version"].split(".")], [20])

    def test_an_update_is_only_pretended(self):
        self.config("")
        self.run_agent()
        for ask, seen in (({"version": "7.2.123.16565", "url": "https://x/y.bin"}, "7.2.123.16565"),
                          ({"url": "https://x/unifi-firmware/ab-US48PRO-7.3.4.17000-cd.bin"}, "7.3.4.17000"),
                          ({"version": "\",\"x", "url": "https://x/y.bin"}, "7.3.4.17000")):
            self.c.once = [dict(ask, _type="upgrade")]
            self.f.sent[:] = []
            self.run_agent()
            self.assertEqual(self.c.seen[-1]["version"], seen)
            self.assertEqual(self.f.sent, [])
        # and it stays so in the next round
        self.run_agent()
        self.assertEqual(self.c.seen[-1]["version"], "7.3.4.17000")

    def answers(self, *replies):
        """Hands these out one by one, and notes when, what was typed and what was reported."""
        ask, self.log = self.c.answer, []

        def answer(raw):
            out = ask(raw)
            self.log.append((time.time(), len(self.f.sent), self.c.seen[-1]))
            return out
        self.c.answer = answer

    def test_poe_and_ports_go_first(self):
        self.config("switch.port.6.poe=shutdown", (1,))
        self.run_agent()
        n, asked, ask = len(self.f.sent), [], self.f.execute
        self.f.execute = lambda cmd: (asked.append((cmd, len(self.f.sent) - n)), ask(cmd))[1]
        self.config("switch.port.2.poe=shutdown\nswitch.port.3.status=disabled\nswitch.port.48.status=disabled\nswitch.port.48.poe=shutdown", (1,))
        self.c.known, seen = True, len(self.c.seen)
        self.run_agent()
        typed = [l.strip() for l in self.f.sent[n:]]
        self.assertEqual(sorted(zip(typed[::2], typed[1::2])), [("interface Gi1/0/2", "power inline never"), ("interface Gi1/0/3", "shutdown"),
                                                                ("interface Gi1/0/6", "power inline auto")])
        # typed before the whole configuration was read, and in the very next report
        self.assertEqual([x for c, x in asked if c == "show running-config"][0], 6)
        row = self.c.seen[seen + 1]["port_table"]
        self.assertEqual([row[i]["poe_mode"] for i in (1, 5)] + [row[2]["enable"], row[47]["enable"]], ["off", "auto", False, True])

    def test_a_long_answer_is_used_while_it_opens(self):
        """The order in which it happens: port 2 is switched before port 40 has been read; nothing on a forged or old answer."""
        pad = "".join("switch.port.%d.lldpmed.x=%s\n" % (i, "y" * 300) for i in range(1, 49))
        self.config(pad, (1,))
        self.run_agent()
        n, old = len(self.f.sent), self.c.last
        cfg = self.c.cfg.replace("port.2.poe=auto", "port.2.poe=shutdown").replace("port.40.poe=auto", "port.40.poe=shutdown")
        text = self.read("unifi2960x.a") + self.read("unifi2960x.b")
        last = max(int(x) for x in re.findall(r"last=(\d+)", text))
        mk = lambda at: plain({"_type": "setparam", "system_cfg": cfg, "server_time_in_utc": str(at)}, "0c:d0:f8:e4:00:00", controller.KEY)
        good = mk(last + 5000)
        for raw in (mk(last), good[:9000] + bytes([good[9000] ^ 1]) + good[9001:]):
            self.c.raw = raw
            self.run_agent(1)
            self.assertEqual(self.f.sent[n:], [])
        self.c.raw = good
        self.run_agent(1)
        self.assertEqual([l.strip() for l in self.f.sent[n:]], ["interface Gi1/0/2", "power inline never", "interface Gi1/0/40", "power inline never"])
        at = [i for i, l in enumerate(self.f.logged) if "power inline never" in l] + [i for i, l in enumerate(self.f.logged) if "new settings" in l][-1:]
        self.assertEqual(at, sorted(at))

    def test_a_cable_pulled_out_shows_soon(self):
        self.config("", (1,))
        self.run_agent()
        self.answers()
        t = threading.Timer(3, lambda: self.f.linked.discard("GigabitEthernet1/0/2"))
        t.start()
        began = time.time()
        self.run_agent(8)
        gone = [at - began for at, _, x in self.log if not x["port_table"][1]["up"]]
        self.assertTrue(gone and 2.5 < gone[0] < 5, gone)

    def test_clients_go_along_when_they_change(self):
        self.config("", (1,))
        self.run_agent()
        n = len(self.c.seen)
        self.run_agent(12)
        have = ["mac_table" in x["port_table"][0] for x in self.c.seen[n:]]
        self.assertEqual((have[0], have.count(True)), (True, 1), have)
        self.assertGreater(len(have), 2)
        for x in self.c.seen[n:]:       # everything else is in every report, or UniFi forgets it
            self.assertIn("rx_bytes", x["port_table"][0])
            self.assertIn("poe_mode", x["port_table"][0])
            self.assertTrue(x["switch_caps"] and x["sys_stats"])

    def test_pace(self):
        self.config("", (1,))
        self.run_agent()
        self.assertIn("Done", self.run_agent(words=("pace", "calm")))
        self.assertIn("pace=calm", self.read("unifi2960x.set"))
        self.assertIn("unifi pace", self.run_agent(words=("pace", "x")))
        n = len(self.c.seen)
        self.run_agent(8)
        self.assertLessEqual(len(self.c.seen) - n, 4)

    def test_no_uplink_no_changes(self):
        self.f.macs = []
        self.config()
        self.run_agent()
        self.assertEqual(self.f.sent, [])
        self.assertIn("uplink", self.c.seen[-1]["commit_errors"])


if __name__ == "__main__":
    unittest.main()
