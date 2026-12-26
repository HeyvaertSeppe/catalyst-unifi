"""The 2960-X agent under a real tclsh, against a pretend IOS and a pretend controller.
TCLSH=<path> picks the interpreter; IOS has Tcl 8.3.4, so run it with that one as well (see README)."""
import hashlib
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
import models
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
        self.port, self.f.flash = fake2960.serve(self.f), self.d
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
            f.write("inform=%s\napply=%s\n%s" % (self.c.url, apply, "" if "update" in kw else "update=off\n") + "".join("%s=%s\n" % x for x in kw.items()))

    def run_agent(self, secs=4, words=("run",), typed="", script=ROOT + "/dist/2960x/unifi2960x.tcl"):
        r = subprocess.run([TCLSH, ROOT + "/tests/shim2960.tcl", script, str(self.port), self.d] + list(words),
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

    # --- every model ---
    def be(self, model):
        """The switch is another model from here on."""
        ios = fake2960.Fake2960(model=model)
        ios.flash = self.d
        for k in ("what", "names", "ifs", "linked", "macs", "powered", "poe", "flash", "modules", "eem", "image"):
            setattr(self.f, k, getattr(ios, k))
        w = models.ALL[model]
        if "Te1/0/1" in w["slots"]:
            self.f.linked.discard("GigabitEthernet1/0/%d" % (w["front"] + 1))     # no module of 1 Gbps in the first slot
        return w

    def shows(self, w):
        """What UniFi gets to see is what this model has."""
        d, front, name = self.c.seen[-1], w["front"], w["model"]
        rows = d["port_table"]
        self.assertEqual((d["model"], d["model_display"], d["sysid"]), w["shown"][:3], name)
        self.assertEqual([r["name"] for r in rows], [models.short(p) for p in w["ports"][:front] + w["copper"]] + w["slots"], name)
        hundred = w["ports"][0].startswith("Fast")
        self.assertEqual([(r["media"], r["speed_caps"]) for r in rows[:front]], [("FE", 1048591) if hundred else ("GE", 1048623)] * front, name)
        self.assertEqual(max(r["speed"] for r in rows[:front]), 100 if hundred else 1000, name)
        self.assertEqual((sum(r["port_poe"] for r in rows), d["total_max_power"]), (len(w["poe"]), w["budget"]), name)
        self.assertEqual([r["media"] for r in rows[front:]], [("SFP" if w.get("dual") and p not in self.f.linked else "GE") for p in w["copper"]] + ["SFP+" if s[0] == "T" else "SFP" for s in w["slots"]], name)

    def every(self, part, of=12):
        """Each Catalyst 2960 in Cisco's lists: its ports, slots and PoE, and the UniFi model that fits."""
        self.c.adopt, names = False, sorted(m for m, w in models.ALL.items() if w["kind"] == "2960x" and "-SM-" not in m)
        self.assertEqual(len(names), 93)
        for name in names[part::of]:
            w = self.be(name)
            self.run_agent(2)
            self.shows(w)
            says = self.run_agent(2, ("status",))
            self.assertIn(name + ", IOS 15.", says)
            self.assertIn("shown in UniFi as " + w["shown"][1], says)

    def test_every_model_1(self):
        self.every(0)

    def test_every_model_2(self):
        self.every(1)

    def test_every_model_3(self):
        self.every(2)

    def test_every_model_4(self):
        self.every(3)

    def test_every_model_5(self):
        self.every(4)

    def test_every_model_6(self):
        self.every(5)

    def test_every_model_7(self):
        self.every(6)

    def test_every_model_8(self):
        self.every(7)

    def test_every_model_9(self):
        self.every(8)

    def test_every_model_10(self):
        self.every(9)

    def test_every_model_11(self):
        self.every(10)

    def test_every_model_12(self):
        self.every(11)

    def test_slot_with_two_names(self):
        """An SFP+ slot is Gi1/0/49 with a module of 1 Gbps in it and Te1/0/1 with one of 10: one port in UniFi, with one set of settings."""
        self.be("WS-C2960X-48FPD-L")
        self.f.modules = {"Te1/0/2": "SFP-10GBase-SR", "Gi1/0/49": "Not Present"}
        self.config("switch.port.49.name=Slot 1\nswitch.port.50.name=Slot 2")
        self.run_agent(6)
        rows = self.c.seen[-1]["port_table"]
        self.assertEqual((len(rows), [r["name"] for r in rows[48:]]), (50, ["Te1/0/1", "Te1/0/2"]))
        self.assertIn("description Slot 1", self.f.ifs["TenGigabitEthernet1/0/1"])
        self.f.modules = {"Gi1/0/50": "1000BaseSX SFP", "Te1/0/1": "SFP-10GBase-LR"}     # the second one now has a module of 1 Gbps
        self.f.linked.add("GigabitEthernet1/0/50")
        self.run_agent(6)
        rows = self.c.seen[-1]["port_table"]
        self.assertEqual([(r["name"], r["port_idx"], r["up"], r["media"]) for r in rows[48:]], [("Te1/0/1", 49, False, "SFP+"), ("Gi1/0/50", 50, True, "SFP")])
        self.assertIn("description Slot 2", self.f.ifs["GigabitEthernet1/0/50"])
        self.assertFalse(self.f.ifs["GigabitEthernet1/0/49"])

    def test_uplink_in_a_slot_with_two_names(self):
        """The uplink that someone typed is still the uplink when the slot goes by its other name: nothing is changed on it."""
        self.be("WS-C2960X-24PD-L")
        self.f.linked = {"GigabitEthernet1/0/1", "GigabitEthernet1/0/25"}
        self.f.macs = [("0a0b.0c0d.0e0f", 1, "Gi1/0/25")]
        self.set("on", uplink="Te1/0/1")
        self.config("switch.port.25.name=Never\nswitch.port.25.status=disabled\nswitch.port.2.name=Two")
        self.run_agent(6)
        self.assertIn("description Two", self.f.ifs["GigabitEthernet1/0/2"])
        self.assertEqual((self.f.ifs["GigabitEthernet1/0/25"], self.f.ifs["TenGigabitEthernet1/0/1"]), (["switchport mode trunk"], []))   # it carries the VLANs
        self.assertEqual([r["name"] for r in self.c.seen[-1]["port_table"] if r["is_uplink"]], ["Gi1/0/25"])

    def test_adopted_stays_the_same_model(self):
        """UniFi knows a switch by its model: one that was adopted before there were more models keeps the one it had."""
        self.be("WS-C2960XR-48TS-I")
        self.config("")
        self.run_agent(5)
        self.assertEqual(self.c.seen[-1]["model"], "US48PRO2")
        for x in "ab":       # what an older version left behind has no such line
            if os.path.exists(self.d + "/unifi2960x." + x):
                t = self.read("unifi2960x." + x)
                with open(self.d + "/unifi2960x." + x, "w") as f:
                    f.write(re.sub(r"(?m)^shown=.*\n", "", t))
        self.run_agent(3)
        self.assertEqual((self.c.seen[-1]["model"], self.c.seen[-1]["default"]), ("US48PRO", False))

    # --- finding the controller ---
    def seek(self, hosts, secs=4):
        """One round of an agent that has no address of a controller; hosts: {address: port on this computer}."""
        if not os.path.exists(self.d + "/unifi2960x.set"):
            with open(self.d + "/unifi2960x.set", "w") as f:
                f.write("apply=off\ninform=\nuplink=\nreset=0\nupdate=off\n")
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
        self.f.net, self.f.controller, self.f.hosts = "10.20.1.51/22", "10.20.1.1", ["10.20.2.219"]
        s = self.seek({"10.20.2.219": self.port_of(self.c)}, 12)
        self.assertEqual((s["url"], s["adopted"]), ("http://10.20.2.219:8080/inform", "1"), self.f.logged)
        self.assertEqual({p.rsplit(".", 1)[0] for p in self.f.pings if p[0] == "1"}, {"10.20.%d" % n for n in range(4)})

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
        names = [n for n in os.listdir(self.d) if n[-2:] in (".a", ".b")]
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
        mine, cfg = self.take_over("2960x-48lps.cfg", {1: "default", 2: "home", 10: "VLAN0010"}, "unifi-48lps.cfg")
        self.assertEqual([(g["ports"], g["native"], g.get("tagged"), g.get("edge"), g.get("guard")) for g in mine["groups"]], [
            ("1-5,7-23", 2, None, 1, 1), ("6", 10, None, 1, 1), ("24-47", 1, None, None, 1), ("48", 1, "1-2,10", None, None), ("49-52", 1, None, None, None)])
        self.assertEqual((mine["host"], mine["uplink"], mine["vlans"]), ("office-sw", 48, {"1": "default", "2": "home", "10": "VLAN0010"}))
        for l in ("ip routing", "ip route 0.0.0.0 0.0.0.0 192.168.2.1", "ip route 0.0.0.0 0.0.0.0 10.20.1.1"):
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
        self.f.arps = [("10.20.2.3", "0011.2233.4488", 10)]
        self.run_agent()
        first, last = self.c.seen[0], self.c.seen[-1]
        self.assertEqual(first["ip"][:8], "192.0.2.")     # not yet adopted: UniFi must not try SSH
        self.assertEqual(last["ip"], "192.168.1.2")       # the one in the controller's VLAN
        self.assertEqual(last["inform_min_interval"], 90)
        self.assertGreater([int(x) for x in last["version"].split(".")], [20])

    # --- the start of the switch ---
    def test_starts_with_the_switch(self):
        """Its own applet starts it when IOS is up: it waits for the network, reports at once, and ends before the timer starts the next one."""
        self.installed(start="eem")
        self.f.booting = 6
        self.put("boot.tcl", "set BOOT 1\nsource %s/run.tcl\n" % self.d)
        began = time.time()
        self.run_agent(10, script=self.d + "/boot.tcl")
        self.assertLess(time.time() - began, 10)            # 4/5 of a round of 10 s
        self.assertEqual(self.f.booting, 0)                 # no report before the network was there
        self.assertTrue(self.c.seen[0]["default"])
        self.assertTrue(self.c.seen[-1]["state"], 2)

    def test_start_with_the_switch_comes_with_an_update(self):
        self.f.applets = {"unifi2960x": [], "unifi-web": []}
        self.run_agent()
        self.assertEqual(self.f.applets["unifi2960x-boot"][0], 'event syslog pattern "SYS-5-RESTART" maxrun 900')
        self.assertIn("unifi2960x-boot.tcl", self.f.applets["unifi2960x-boot"][-1])
        self.assertEqual(self.read("unifi2960x-boot.tcl"), "set BOOT 1\nsource flash:unifi2960x-run.tcl\n")
        self.assertEqual(len([l for l in self.f.logged if "write memory" in l]), 1)
        self.f.applets.pop("unifi2960x-boot")
        self.run_agent(2)                                   # looks once for each version, because asking takes IOS seconds
        self.assertNotIn("unifi2960x-boot", self.f.applets)

    def test_what_the_page_reads(self):
        """A file of its own, in plain letters also when UniFi sends others, and written only when something changes."""
        self.config("switch.port.5.name=Caf\u00e9")
        self.run_agent()
        self.assertEqual(self.read("unifi2960x.now").split("\n")[:3], ["adopted=1", "same=0", "shown=US48PRO"])
        self.assertTrue(self.read("unifi2960x.now").endswith("\nend\n") and self.read("unifi2960x.now").isascii())
        self.assertNotIn("key", self.read("unifi2960x.now"))
        page = self.read("unifi2960x.html")
        self.assertTrue(page.startswith("<!doctype html><pre>\n") and page.endswith("\nend\n</pre>\n") and page.isascii())
        for l in ("now adopted=1", "now talk=connected", "set apply=on"):
            self.assertIn("\n" + l + "\n", page)
        self.assertNotIn("key", page)
        self.assertNotIn(re.search(r"(?m)^key=(\S+)", self.read("unifi2960x.a") or self.read("unifi2960x.b")).group(1), page)
        was = [os.stat(self.d + "/unifi2960x" + x).st_mtime_ns for x in (".now", ".html")]
        self.run_agent(2)
        self.assertEqual([os.stat(self.d + "/unifi2960x" + x).st_mtime_ns for x in (".now", ".html")], was)
        self.run_agent(4, ("pace", "calm"))                             # what is typed shows at once, and how it stands with UniFi stays
        page = self.read("unifi2960x.html")
        self.assertIn("\nset pace=calm\n", page)
        self.assertIn("\nnow talk=connected\n", page)

    def test_the_page_asks_the_same_twice(self):
        self.run_agent()
        for id, pace in (("771", "calm"), ("772", "fast"), ("772", "calm")):
            self.run_agent(4, ("web", id, "pace", pace, "x"))
        self.assertIn("\npace=fast\n", self.read("unifi2960x.set"))
        self.assertIn("\nid=772\nDone.\n", self.read("unifi2960x-out.html"))

    def test_a_question_of_the_page_as_a_file(self):
        """A web server that starts no applets: the agent finds the question on the flash, and starts the applet itself."""
        open(self.d + "/unifi-ask_123_pace_calm_x", "w").close()
        self.run_agent()
        self.assertEqual(self.f.ran, ["unifi-web 123 pace calm x"])
        self.assertNotIn("unifi-ask_123_pace_calm_x", os.listdir(self.d))

    # --- the older ones, without EEM: kron starts the agent every two minutes, also while it runs ---
    def by_kron(self, model="WS-C2960-24PC-L", on="-\n"):
        self.be(model)
        self.installed(start="kron")
        self.put("unifi2960x.on", on)

    def kron(self, secs=2):
        return subprocess.Popen([TCLSH, ROOT + "/tests/shim2960.tcl", self.d + "/run.tcl", str(self.port), self.d], env=dict(os.environ, ROUND=str(secs)),
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def until(self, what, secs=30):
        end = time.time() + secs
        while not what():
            self.assertLess(time.time(), end, "waited too long")
            time.sleep(0.05)

    def done(self, p):
        self.assertEqual(p.communicate(timeout=30), ("", ""))

    def test_kron(self):
        """One agent at a time, that goes on round after round, answers the page and leaves when another took over."""
        self.by_kron()
        one = self.kron()
        try:
            self.until(lambda: len(self.c.seen) > 2)
            self.assertEqual((self.c.seen[-1]["model"], len(self.c.seen[-1]["port_table"])), ("US24PRO", 26))
            who = self.read("unifi2960x.on").split()[0]
            two = self.kron()       # the next start by kron finds the first one at work
            self.done(two)
            self.assertEqual(self.read("unifi2960x.on").split()[0], who)
            seen = len(self.c.seen)
            self.until(lambda: len(self.c.seen) > seen + 6)      # more than one round, by the same one
            self.assertIsNone(one.poll())
            # the buttons of the page
            ask = lambda *w: self.f.execute("show clock | redirect flash:unifi-ask_" + "_".join(w))
            answer = lambda nr: "id=%s\n" % nr in (self.read("unifi2960x.out") if os.path.exists(self.d + "/unifi2960x.out") else "")
            for nr, what, a, b, says in (("71", "port", "Fa0-5", "off", "Done."), ("72", "port", "Fa0-24", "off", "way to your network"), ("73", "plan", "x", "x", ""), ("74", "port", "Fa0-2", "cycle", "Done.")):
                ask(nr, what, a, b)
                self.until(lambda: answer(nr))
                self.assertIn(says, self.read("unifi2960x.out"))
            self.assertIn("shutdown", self.f.ifs["FastEthernet0/5"])
            self.assertNotIn("shutdown", self.f.ifs["FastEthernet0/24"])
            self.assertIn(" power inline never", self.f.sent)
            self.assertFalse([n for n in os.listdir(self.d) if n.startswith("unifi-ask")])
            ask("75", "reload", "x", "x")
            self.until(lambda: self.f.reloads)
            seen = len(self.c.seen)
            self.until(lambda: len(self.c.seen) > seen)
            self.put("unifi2960x.on", "another %d\n" % time.time())
            self.done(one)
            self.assertTrue(self.read("unifi2960x.on").startswith("another"))
        finally:
            one.kill()
            one.communicate()

    def test_kron_and_an_update(self):
        """The new version is started by the agent that runs: kron only starts one when there is none."""
        self.by_kron()
        p = self.kron(4)
        try:
            self.until(lambda: self.c.seen)
            self.release("9.9.9")
            self.f.execute("show clock | redirect flash:unifi-ask_81_update_install_x")
            self.until(lambda: self.seen()[0] == "99.9.9.9", 50)
            self.assertIsNone(p.poll())
            self.assertEqual(self.read("home.html"), "<html>2</html>")
            self.until(lambda: self.read("unifi2960x.try").startswith("ok"))
            self.put("unifi2960x.on", "another\n")
            self.done(p)
        finally:
            p.kill()
            p.communicate()

    def test_lan_lite(self):
        """The models with less in them, which cannot route."""
        for m, lite in (("WS-C2960-24TC-S", 1), ("WS-C2960+48PST-S", 1), ("WS-C2960L-24TS-LL", 1), ("WS-C2960L-SM-8TS", 1), ("WS-C2960X-24TS-LL", 1), ("WS-C2960-24TC-L", 0), ("WS-C2960S-F24TS-L", 0)):
            self.be(m)
            self.assertEqual("LAN Lite" in self.run_agent(words=("routing", "on")), bool(lite), m)

    def test_kron_after_a_stop(self):
        """Who stopped without saying so is not waited for longer than needed."""
        now = int(time.time())
        for on, up, starts in (("x %d\n" % (now - 100), "3 weeks, 1 hour, 5 minutes", False), ("x %d\n" % (now - 300), "2 minutes", True),       # the switch restarted since
                               ("x %d\n" % (now - 700), "3 weeks", True), ("x %d\n" % (now + 90000), "3 weeks", True), ("-\n", "3 weeks", True)):
            self.by_kron(on=on)
            self.f.uptime, seen = up, len(self.c.seen)
            p = self.kron()
            if starts:
                self.until(lambda: len(self.c.seen) > seen)
                self.put("unifi2960x.on", "another\n")
            self.done(p)
            self.assertEqual(len(self.c.seen) > seen, starts, on)

    def test_kron_and_a_broken_version(self):
        """An agent that does not start: no endless loop, and after three times the one before is back."""
        self.by_kron()
        self.put("unifi2960x.old", self.now)
        self.put("unifi2960x.tcl", "set VERSION 9.0.0\nerror broken\n")
        self.put("unifi2960x.try", "0 9.0.0\n")
        for n in (1, 2, 3):
            self.done(self.kron())
            self.assertEqual((self.read("unifi2960x.try").strip(), self.read("unifi2960x.on")), ("%d 9.0.0" % n, "-\n"))
        p = self.kron()
        self.until(lambda: self.c.seen)
        self.assertEqual(self.read("unifi2960x.tcl"), self.now)
        self.put("unifi2960x.on", "")
        self.done(p)

    def test_settings_on_an_old_one(self):
        """What UniFi sets arrives on Fa0/5 and Gi0/1 as well; 1000 Mbps on a port of 100 does not."""
        self.be("WS-C2960-24PC-L")
        self.f.linked, self.f.macs = {"FastEthernet0/1", "GigabitEthernet0/2"}, [("0a0b.0c0d.0e0f", 1, "Gi0/2")]
        self.c.push(controller.system_cfg(26, (1, 20, 30), "switch.port.5.name=Desk\nswitch.port.6.poe=shutdown\nswitch.port.7.autoneg=disabled\nswitch.port.7.speed=1000\n"
                                          "switch.port.8.autoneg=disabled\nswitch.port.8.speed=100\nswitch.port.25.name=Up\nswitch.port.9.status=disabled\n"
                                          "switch.port.10.opmode=aggregate\nswitch.port.10.lag=1\nswitch.port.11.opmode=aggregate\nswitch.port.11.lag=1"))
        self.run_agent(8)
        on = lambda p: self.f.ifs[p]
        self.assertIn("description Desk", on("FastEthernet0/5"))
        self.assertIn("power inline never", on("FastEthernet0/6"))
        self.assertFalse([l for l in on("FastEthernet0/7") if l.startswith("speed")])
        self.assertIn("speed 100", on("FastEthernet0/8"))
        self.assertIn("shutdown", on("FastEthernet0/9"))
        self.assertTrue([l for l in on("FastEthernet0/10") if l.startswith("channel-group")])
        self.assertIn("description Up", on("GigabitEthernet0/1"))
        self.assertTrue(self.c.seen[-1]["port_table"][25]["is_uplink"])
        self.run_agent(4)
        self.assertIn("already has all", self.run_agent(4, ("plan",)))

    # --- updates of the agent ---
    def put(self, name, text):
        with open(os.path.join(self.d, name), "w") as f:
            f.write(text)

    def installed(self, **kw):
        """The switch after install.tcl: the loader of install.tcl, the agent and its page on the flash."""
        with open(ROOT + "/dist/2960x/install.tcl") as f:
            loader = re.search(r"(?s)unifi2960x-run\.tcl w\]\n    puts \$f \{(.*?\n\})\}\n    close", f.read()).group(1)
        self.put("run.tcl", loader.replace("flash:", self.d + "/"))
        with open(ROOT + "/dist/2960x/unifi2960x.tcl") as f:
            self.now = f.read()
        self.own = re.search(r"(?m)^set VERSION (\S+)$", self.now).group(1)
        self.put("unifi2960x.tcl", self.now)
        self.put("unifi2960x.try", "ok\n")
        self.put("home.html", "<html>1</html>")
        self.set("off", **dict({"update": "offer"}, **kw))
        self.config("")

    def release(self, version, change=lambda t: t, news="Better"):
        a = change(self.now.replace("set VERSION " + self.own, "set VERSION " + version)).encode()
        page, md5 = b"<html>2</html>", lambda b: hashlib.md5(b).hexdigest()
        self.f.files = {"dist/2960x/unifi2960x.tcl": a, "dist/2960x/home.html": page, "dist/versions.txt": (
            "# x\ncatalyst-3650 9.9.9 d 1 s %s dist/x | no\ncatalyst-2960x %s 2026-12-25 %d %s %s dist/2960x/unifi2960x.tcl | %s\n"
            "catalyst-2960x-page %s 2026-12-25 %d %s %s dist/2960x/home.html |\nend\n" % ("0" * 32, version, len(a), "a" * 64, md5(a), news, version, len(page), "b" * 64, md5(page))).encode()}

    def load(self, secs=4):
        self.run_agent(secs, script=self.d + "/run.tcl")

    def seen(self):
        return [self.c.seen[-1][k] for k in ("version", "required_version")]

    def test_update_from_unifi(self):
        self.installed()
        self.load()      # nothing published yet
        self.assertEqual(self.seen(), ["99." + self.own, "99.99.99"])
        self.assertIn("error=there is no list of versions", self.read("unifi2960x.upd"))
        self.assertEqual([l for l in self.f.top if "file prompt" in l], [])     # as it was
        self.release("9.0.0", news="Faster ports")
        self.assertEqual(self.web("update", "look", "x"), "Version 9.0.0 is available. Faster ports")
        self.load()
        self.assertEqual(self.seen(), ["99." + self.own, "4.3.22"])      # so UniFi shows its button
        self.c.once = [{"_type": "upgrade", "version": "7.2.123.16565", "url": "https://x/y.bin"}]
        self.load(8)
        self.assertEqual(self.seen(), ["99.9.0.0", "99.99.99"])
        self.assertEqual((self.read("unifi2960x.try"), self.read("home.html"), self.read("unifi2960x.old")), ("ok\n", "<html>2</html>", self.now))
        self.assertEqual({u.split("/main/")[1] for u in self.f.fetched}, set(self.f.files))
        self.assertTrue(self.c.seen[-1]["state"] == 2 and self.c.seen[-1]["port_table"])

    def test_certificates_as_ios_writes_them(self):
        import ssl
        self.installed()
        self.f.nameserver = "255.255.255.255"
        self.release("9.0.0")
        self.web("update", "look", "x")
        self.assertIn("ip host raw.githubusercontent.com 185.199.108.133 185.199.109.133 185.199.110.133 185.199.111.133", self.f.sent)
        got = re.findall(r"certificate ca (\w+)\n((?:  [0-9A-F ]+\n)+)  quit", self.f.pasted)
        self.assertEqual(len(got), 3)
        with open(ROOT + "/agent/roots.pem") as f:
            roots = f.read()
        for serial, text in got:
            der = bytes.fromhex(re.sub(r"\s", "", text))
            self.assertIn(ssl.DER_cert_to_PEM_cert(der).strip(), roots)
            self.assertIn(bytes.fromhex(serial), der[:40])
        self.web("update", "look", "x")
        self.assertEqual(len([l for l in self.f.top if l.startswith("crypto pki")]), 3)     # once

    def test_update_from_either_name(self):
        self.installed()
        self.release("9.0.0", news="Faster ports")
        for name, asked in (("/project-unified/", 1), ("/catalyst-unifi/", 2), ("/other/", 2)):
            self.f.repo, self.f.fetched = name, []
            self.assertIn("no list of versions" if name == "/other/" else "Version 9.0.0 is available", self.web("update", "look", "x"))
            self.assertEqual([u.split("/")[4] for u in self.f.fetched], ["project-unified", "catalyst-unifi"][:asked])
        self.f.repo = "/catalyst-unifi/"
        self.assertIn("is in place", self.web("update", "install", "x"))
        self.assertEqual(self.read("home.html"), "<html>2</html>")

    def test_update_refused(self):
        self.installed()
        for change, why in ((lambda t: t[:-3000], "is not the agent"), (lambda t: t + "\nset x {", "is not the agent"), (lambda t: "x", "is not the agent")):
            self.release("9.0.0", change)
            self.assertIn(why, self.web("update", "install", "x"))
        self.release("9.0.0")
        self.f.files["dist/2960x/unifi2960x.tcl"] += b"#"
        self.assertIn("do not match the list", self.web("update", "install", "x"))
        self.f.files["dist/versions.txt"] = self.f.files["dist/versions.txt"][:-4]
        self.assertIn("not complete", self.web("update", "install", "x"))
        self.f.refuse = "Permission denied"
        self.assertIn("could not fetch it. IOS says: Error opening", self.web("update", "install", "x"))
        self.f.refuse = ""
        self.release(self.own)
        self.assertIn("This is the newest version", self.web("update", "install", "x"))
        self.release("9.0.0")
        os.remove(self.d + "/unifi2960x.try")       # an installation of before there were updates
        self.assertIn("install.tcl once", self.web("update", "install", "x"))
        self.assertEqual(self.read("unifi2960x.tcl"), self.now)

    def test_version_that_stops_at_once_is_taken_back(self):
        self.taken_back(lambda t: t.replace("\nset ROUND 288", "\nnonsense\nset ROUND 288"))

    def test_version_that_never_gets_through_is_taken_back(self):
        self.taken_back(lambda t: t.replace("\nproc run {} {", "\nproc run {} {\n    error broken"))

    def taken_back(self, change):
        self.installed(update="auto")
        self.f.clock = "*14:03:04.123 CET Fri Dec 25 2026"
        self.release("9.0.0", change)
        self.assertIn("is in place", self.web("update", "install", "x"))
        for n in range(3):
            self.load()
            self.assertEqual(self.read("unifi2960x.try"), "%d 9.0.0" % (n + 1))
        self.f.clock = "*03:33:04.123 CET Fri Dec 25 2026"
        self.load()
        self.assertEqual((self.read("unifi2960x.tcl"), self.read("unifi2960x.try")), (self.now, "bad 9.0.0"))
        self.assertIn("version 9.0.0 did not work on this switch", self.read("unifi2960x.upd"))
        self.load()
        self.assertEqual(self.read("unifi2960x.tcl"), self.now)     # not again by itself, but a newer one is
        self.release("9.0.1")
        self.web("update", "look", "x")
        self.load(8)
        self.assertEqual((self.read("unifi2960x.try"), self.seen()[0]), ("ok\n", "99.9.0.1"))

    def test_update_choices(self):
        self.installed(update="off")
        self.release("9.0.0")
        self.load()
        self.assertEqual((self.f.fetched, self.seen()[1]), ([], "99.99.99"))
        # off is off, whoever asks: UniFi, the page or the console
        self.c.once = [{"_type": "upgrade", "version": "7.2.123.16565", "url": "https://x/y.bin"}]
        self.load(8)
        for what in ("look", "install"):
            self.assertIn("updates are off", self.web("update", what, "x"))
        self.assertIn("updates are off", "\n".join(self.f.logged))
        self.assertEqual((self.f.fetched, self.read("unifi2960x.tcl"), self.read("unifi2960x.try"), self.seen()), ([], self.now, "ok\n", ["99." + self.own, "99.99.99"]))
        self.assertEqual(self.web("update", "auto", "x"), "Done.")
        self.assertIn("update=auto", self.read("unifi2960x.set"))
        self.load(12)
        self.assertEqual(self.seen(), ["99." + self.own, "4.3.22"])      # by day it only tells
        self.f.clock = "*03:33:04.123 CET Fri Dec 25 2026"
        self.load(8)
        self.assertEqual(self.seen()[0], "99.9.0.0")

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
