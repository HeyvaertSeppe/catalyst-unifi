"""Run with the Python the switch has and with a current one:  python2.7 tests/test_catalyst.py ; python3 tests/test_catalyst.py"""
import binascii
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(os.path.dirname(HERE), "agent")]
sys.dont_write_bytecode = True
import aes   # noqa: E402
import agent   # noqa: E402
import controller   # noqa: E402
import models   # noqa: E402
import find   # noqa: E402
import inform   # noqa: E402
import ios   # noqa: E402
import ports as extra   # noqa: E402
import translate   # noqa: E402
import update   # noqa: E402
import web   # noqa: E402
from fakeios import FakeIos   # noqa: E402

try:
    from httplib import HTTPConnection
except ImportError:
    from http.client import HTTPConnection
setattr(agent, "print", lambda *a, **k: None)
unhex = binascii.unhexlify


class Wire(unittest.TestCase):
    def test_published_vectors(self):
        key = unhex("000102030405060708090a0b0c0d0e0f")         # FIPS 197, C.1
        block = unhex("00112233445566778899aabbccddeeff")
        self.assertEqual(aes.AES(key).encrypt(block), unhex("69c4e0d86a7b0430d8cdb78070b4c55a"))
        self.assertEqual(aes.AES(key).decrypt(aes.AES(key).encrypt(block)), block)
        key = unhex("feffe9928665731c6d6a8f9467308308")         # GCM spec, test cases 4 (12-byte IV) and 6 (60-byte IV)
        text = unhex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39")
        aad = unhex("feedfacedeadbeeffeedfacedeadbeefabaddad2")
        self.assertEqual(aes.GCM(key).seal(unhex("cafebabefacedbaddecaf888"), text, aad)[-16:], unhex("5bc94fbc3221a5db94fae95ae7121a47"))
        iv = unhex("9313225df88406e555909c5aff5269aa6a7a9538534f7da1e4c303d2a318a728c3c0c95156809539fcf0e2429a6b525416aedbf5a0de6a57a637b39b")
        self.assertEqual(aes.GCM(key).seal(iv, text, aad)[-16:], unhex("619cc5aefffe0bfa462af43c1699d050"))

    def test_packet(self):
        raw = inform.encode({"a": u"\u00e9"}, "74:83:c2:00:00:01", inform.DEFAULT_KEY)
        self.assertEqual(inform.decode(raw, inform.DEFAULT_KEY), {"a": u"\u00e9"})
        for bad in (raw[:-1], raw[:-1] + b"\0", raw[:15] + b"\x02" + raw[16:], b"x" * 60):
            self.assertRaises(inform.InformError, inform.decode, bad, inform.DEFAULT_KEY)
        self.assertRaises(inform.InformError, inform.decode, raw, "0" * 32)
        self.assertRaises(inform.InformError, inform.decode, raw, inform.DEFAULT_KEY, "74:83:c2:00:00:02")


class Base(unittest.TestCase):
    def setUp(self):
        self.dir, self.sw, self.ctl = tempfile.mkdtemp(), FakeIos(), controller.Controller()
        self.a = self.make()

    def tearDown(self):
        self.ctl.close()
        shutil.rmtree(self.dir)

    def make(self):
        a = agent.Agent(ios.Ios(self.sw), self.dir, sleep=lambda s: None)
        a.cfg["inform_url"] = self.ctl.url
        return a

    def adopt(self, cfg=None, apply=True, **settings):
        self.a.cycle()
        self.ctl.adopt = True
        self.ctl.push(cfg or controller.system_cfg())
        for _ in range(4):
            self.a.cycle()
        self.assertEqual(self.a.contact, "connected")
        if apply:
            self.a.job_settings(dict(settings, apply=True))
            self.a.cycle()

    def push(self, *extra, **k):
        self.ctl.push(controller.system_cfg(extra="\n".join(extra), **k))
        self.a.cycle()
        self.a.cycle()

    def lines(self, name):
        return self.sw.ifs[name]


class Adoption(Base):
    def test_pending_adopt_dry_run(self):
        self.a.cycle()
        self.assertIn("press Adopt", self.a.contact)
        first = self.ctl.seen[0]
        self.assertEqual((first["model"], len(first["port_table"]), first["default"]), ("US48PRO", 52, True))
        self.adopt(controller.system_cfg(vlans=(1, 30)), apply=False)
        self.assertEqual(self.a.state["authkey"], controller.KEY)
        self.assertEqual(self.sw.sent, [])                     # nothing typed on the switch
        self.assertTrue(self.a.steps)                          # but the plan is there to read
        self.assertEqual(self.ctl.seen[-1]["cfgversion"], "v1")
        self.assertNotIn("secret", json.dumps(self.a.state))

    def test_never_reports_its_own_address(self):
        """Same address = UniFi tries SSH adoption against IOS and fails."""
        self.a.cycle()
        source, reported = self.a.addresses()
        self.assertEqual((source, reported, self.ctl.seen[0]["ip"]), ("127.0.0.1", "192.168.1.2", "192.168.1.2"))

    def test_forget_and_restart(self):
        self.adopt()
        again = self.make()
        again.cfg["inform_url"] = again.state["inform_url"] = u"%s" % self.ctl.url   # as JSON gives it back
        self.ctl.seen = []
        again.cycle()
        self.assertEqual((again.contact, len(self.ctl.seen)), ("connected", 1))
        self.assertTrue(again.state["adopted"] and again.cfg["apply"])
        self.ctl.once.append({"_type": "setdefault"})
        before = list(self.sw.sent)
        self.a.cycle()
        self.assertEqual((self.a.state["authkey"], self.a.cfg["apply"]), (inform.DEFAULT_KEY, False))
        self.assertEqual(self.sw.sent, before)

    def test_recorded_answers_and_stray_keys(self):
        self.adopt()
        self.ctl.once.append({"_type": "setparam", "mgmt_cfg": "authkey=" + "1" * 32 + "\nmgmt.servers.1.url=http://evil/inform"})
        self.a.cycle()
        self.assertEqual((self.a.state["authkey"], self.a.inform_url), (controller.KEY, self.ctl.url))
        self.ctl.once.append({"_type": "setdefault"})
        self.a.state["last_answer"] += 10 ** 7
        self.a.cycle()
        self.assertTrue(self.a.state["adopted"])
        self.ctl.raw = inform.encode({"_type": "setdefault", "server_time_in_utc": 10 ** 14}, self.a.cfg["mac"], inform.DEFAULT_KEY)
        self.a.cycle()
        self.assertTrue(self.a.state["adopted"])

    def test_silent_when_switch_unreadable(self):
        self.adopt()
        n = len(self.ctl.seen)
        self.sw.down = True
        self.a.cycle()
        self.assertEqual(len(self.ctl.seen), n + 1)
        self.a.read_ok -= 1000
        self.a.cycle()
        self.assertEqual(len(self.ctl.seen), n + 1)


class Auto(Base):
    def test_ports_choose_themselves(self):
        self.sw.macs += [("0cd0.f8e4.0000", 1, "Gi1/0/48"), ("0011.2233.0001", 1, "Te1/1/4"), ("0011.2233.0002", 1, "Te1/1/4")]
        self.a.cycle()
        self.assertEqual((self.a.cfg["uplink"], self.a.cfg["protected"]), ("Te1/1/4", ["Gi1/0/48"]))
        self.a.job_settings({"uplink": "", "protected": []})
        self.a.cycle()
        self.assertEqual((self.a.cfg["uplink"], self.a.cfg["protected"]), ("", []))      # a person's choice stays

    def test_management_through_the_uplink_is_not_protected(self):
        self.sw.macs += [(m, 1, "Te1/1/4") for m in ("0cd0.f8e4.0000", "0011.2233.0001", "0011.2233.0002")]
        self.a.cycle()
        self.assertEqual((self.a.cfg["uplink"], self.a.cfg["protected"]), ("Te1/1/4", []))

    def test_what_counts_as_a_controller(self):
        answers = {b'{"meta":{"rc":"ok","uuid":"7907cc38-eaa6-4e0d-b528-f60772a90cab"},"data":[]}': "7907cc38-eaa6-4e0d-b528-f60772a90cab",   # 10.6.111
                   b'{"meta":{"rc":"ok","server_version":"7.0.1"}}': "", b'{"status":"ok"}': None, b'<html>': None, b'[]': None}

        class Conn(object):
            def __init__(self, *a, **k): pass
            def request(self, *a): pass
            def getresponse(self): return self
            def read(self, n): return Conn.body
            def close(self): pass
        old, find.inform.httplib.HTTPConnection = find.inform.httplib.HTTPConnection, Conn
        try:
            for Conn.body, yes in answers.items():
                self.assertEqual(find.who("x"), yes, Conn.body)
        finally:
            find.inform.httplib.HTTPConnection = old

    def test_where_it_looks(self):
        """Always in the network that follows from the address and mask of the moment, the nearest first."""
        n = find.hosts("192.168.1.2", 24)
        self.assertEqual((n[0], n[-1], len(n), "192.168.1.200" in n, "192.168.1.2" in n), ("192.168.1.1", "192.168.1.254", 253, True, False))
        n = find.hosts("10.20.1.51", 22)
        self.assertEqual((n[0], len(n), "10.20.2.219" in n), ("10.20.1.0", 1021, True))
        n = find.hosts("10.200.7.9", 8)
        self.assertEqual((n[0], len(n), "10.200.255.254" in n), ("10.200.7.0", 65533, True))
        self.assertEqual((len(find.hosts("172.16.5.5", 30)), find.hosts("172.16.5.5", 31), find.hosts("172.16.5.5", 32)), (1, [], []))
        self.a.ifs = {"Gi0/0": {"ip": "192.168.1.2", "bits": 24}}
        self.assertEqual(self.a.networks()[0], ("192.168.1.2", 24))

    def test_search(self):
        there = {"10.20.2.219": "id-1", "10.20.1.9": "id-2", "10.20.1.8": "id-2"}
        old, find.who = find.who, lambda host, timeout=2: there.get(host)
        name, find.socket.gethostbyname = find.socket.gethostbyname, lambda h: "10.9.9.9"
        try:
            u = find.url
            self.assertEqual(find.controllers([("10.20.1.51", 22)]), [(u("10.20.1.8"), "id-2"), (u("10.20.2.219"), "id-1")])
            self.assertEqual(find.controllers([("10.20.1.51", 22)], "id-1"), [(u("10.20.2.219"), "id-1")])
            self.assertEqual(find.controllers([("10.20.1.51", 24)], "id-1"), [])
            there["10.9.9.9"] = "id-3"          # the network says it by name
            self.assertEqual(find.controllers([("10.20.1.51", 22)]), [(u("10.9.9.9"), "id-3")])
        finally:
            find.who, find.socket.gethostbyname = old, name

    def look(self, *found):
        """One search, with this outcome."""
        find.controllers, self.a.search_t = (lambda nets, uuid=None: [f for f in found if uuid in (None, f[1])]), 0
        self.a.cycle()
        if self.a.search:
            self.a.search.join(5)
        self.a.cycle()

    def test_controller_is_found(self):
        old, old_who = find.controllers, find.who
        self.a.cfg["inform_url"] = ""
        try:
            self.look()
            self.assertEqual(self.a.inform_url, "")
            other = self.ctl.url.replace("127.0.0.1", "localhost")
            self.look((self.ctl.url, "id-1"), (other, "id-2"))
            seen = set()
            for _ in range(4):
                self.a.cycle()
                seen.add(self.a.inform_url)
            self.assertEqual(seen, set([self.ctl.url, other]))          # two: both list it, a person adopts it in one
            self.look((self.ctl.url, "id-1"))
            self.assertEqual((self.a.inform_url, self.a.cfg["inform_url"]), (self.ctl.url, ""))
            self.assertTrue(self.ctl.seen)
            # adopted, and then the controller is at another address
            self.a.state.update(adopted=True, controller=["http://192.0.2.9:8080/inform", "id-1"], inform_url="http://192.0.2.9:8080/inform")
            self.a.contact, self.a.found = "", []
            self.a.inform_once = lambda: 10
            self.look((other, "id-2"), (self.ctl.url, "id-1"))
            self.assertEqual(self.a.inform_url, "http://192.0.2.9:8080/inform")      # not silent for long enough
            self.a.heard -= agent.SILENT + 1
            self.look((other, "id-2"))
            self.assertEqual(self.a.inform_url, "http://192.0.2.9:8080/inform")      # another one is not the one
            self.look((other, "id-2"), (self.ctl.url, "id-1"))
            self.assertEqual(self.a.inform_url, self.ctl.url)
            # what a person typed is never searched for
            self.a.cfg["inform_url"], find.controllers = "http://192.0.2.7:8080/inform", None
            self.a.search_t = 0
            self.a.cycle()
        finally:
            find.controllers, find.who = old, old_who

    def test_knows_its_controller(self):
        old, find.who = find.who, lambda host, timeout=2: "id-1"
        try:
            self.a.state["adopted"], self.a.state["inform_url"] = True, "http://192.0.2.5:8080/inform"
            self.a.know_controller()
            self.assertEqual(self.a.state["controller"], ["http://192.0.2.5:8080/inform", "id-1"])
            self.a.reset_adoption()
            self.assertEqual((self.a.state["controller"], self.a.state["inform_url"]), (["", ""], ""))
        finally:
            find.who = old


class Report(Base):
    def test_ports_and_poe(self):
        self.a.cycle()
        d = self.ctl.seen[-1]
        p1, p2, p3, p52 = [d["port_table"][n] for n in (0, 1, 2, 51)]
        self.assertEqual((p1["up"], p1["speed"], p52["speed"], p52["media"]), (True, 1000, 10000, "SFP+"))
        self.assertEqual((p2["poe_power"], p2["poe_class"], p2["poe_enable"], p2["poe_mode"]), ("6.20", "Class 4", True, "auto"))
        self.assertEqual(p3["poe_power"], "30.00")             # not measured: the power set aside
        self.assertEqual((p1["port_poe"], p1["poe_enable"], p52["port_poe"]), (True, False, False))
        self.assertEqual((d["total_max_power"], d["poe_power_used"]), (390, "36.20"))
        self.assertEqual((p1["rx_multicast"], p1["rx_broadcast"]), (20, 10))
        self.assertEqual(p1["mac_table"][0]["mac"], "00:11:22:33:44:01")
        self.assertEqual(d["lldp_table"][0]["chassis_id"], "74:83:C2:AA:BB:01")
        self.assertEqual((d["general_temperature"], d["has_fan"], d["system-stats"]["cpu"]), (34, True, "7"))
        self.assertGreater(d["uptime"], 700000)

    def test_traffic_and_reset_stats(self):
        self.a.cycle()
        time.sleep(0.4)
        self.a.cycle()
        self.assertGreater(self.ctl.seen[-1]["port_table"][0]["rx_bytes-r"], 0)
        self.a.command({"cmd": "clear-counters", "port": 1})
        self.a.cycle()
        rows = self.ctl.seen[-1]["port_table"]
        self.assertLess(rows[0]["rx_bytes"], 20000)
        self.assertGreater(rows[1]["rx_bytes"], 500000)

    def test_every_model(self):
        """Each Catalyst 3650 in Cisco's list: the ports, slots and PoE it has, and the UniFi model that fits."""
        done = 0
        for name, w in sorted(models.ALL.items()):
            if w["kind"] != "3650":
                continue
            self.sw, self.dir = FakeIos(name), tempfile.mkdtemp(dir=self.dir)
            a = self.make()
            a.cycle()
            d, front = self.ctl.seen[-1], w["front"]
            rows = d["port_table"]
            self.assertEqual((d["model"], d["model_display"], d["sysid"]), w["shown"][:3], name)
            self.assertEqual([r["name"] for r in rows[front:]], w["slots"], name)
            self.assertTrue(front < len(rows) <= w["shown"][3], name)
            self.assertEqual((sum(bool(r["port_poe"]) for r in rows), d["total_max_power"]), (len(w["poe"]), w["budget"]), name)
            self.assertEqual([r["media"] for r in rows[:front]], ["GE"] * (front - w["fast"]) + ["10GE"] * w["fast"], name)
            self.assertEqual([r["media"] for r in rows[front:]], [{"G": "SFP", "T": "SFP+", "F": "QSFP28"}[s[0]] for s in w["slots"]], name)
            caps = {"GE": 1048623, "SFP": 1048623, "SFP+": 1048928, "10GE": 1049064, "QSFP28": 1065216}
            self.assertEqual([r["speed_caps"] for r in rows], [caps[r["media"]] for r in rows], name)
            done += 1
        self.assertEqual(done, 21)

    def test_multigigabit(self):
        """A port of 0.1 to 10 Gbps takes the speeds that UniFi offers for it, and has no duplex."""
        self.sw = FakeIos("WS-C3650-8X24UQ")
        self.a = self.make()
        self.adopt(controller.system_cfg(28, (1,), "switch.port.20.autoneg=disabled\nswitch.port.20.speed=2500\nswitch.port.4.autoneg=disabled\n"
                                         "switch.port.4.speed=2500\nswitch.port.21.autoneg=disabled\nswitch.port.21.speed=10"))
        self.assertIn("speed 2500", self.sw.ifs["TenGigabitEthernet1/0/20"])
        for n in ("GigabitEthernet1/0/4", "TenGigabitEthernet1/0/21"):
            self.assertFalse([l for l in self.sw.ifs[n] if l.startswith(("speed", "duplex"))], n)
        self.ctl.push(controller.system_cfg(28, (1,)))
        for _ in range(3):
            self.a.cycle()
        self.assertFalse([l for l in self.sw.ifs["TenGigabitEthernet1/0/20"] if l.startswith("speed")])
        self.assertFalse(self.a.steps)

    def test_slot_with_two_names(self):
        """Should IOS list an SFP+ slot as Gi1/1/3 and as Te1/1/3, it is one port: the one with the module in it."""
        self.sw.names[50:] = ["GigabitEthernet1/1/3", "TenGigabitEthernet1/1/3", "GigabitEthernet1/1/4", "TenGigabitEthernet1/1/4"]
        for n in self.sw.names:
            self.sw.ifs.setdefault(n, [])
        self.a.cycle()
        self.assertEqual([r["name"] for r in self.ctl.seen[-1]["port_table"][48:]], ["Gi1/1/1", "Gi1/1/2", "Te1/1/3", "Te1/1/4"])
        self.a.cfg.update(uplink="Te1/1/4", protected=["Te1/1/3"])
        self.sw.linked = (self.sw.linked - {"TenGigabitEthernet1/1/4"}) | {"GigabitEthernet1/1/4", "GigabitEthernet1/1/3"}
        self.a.cycle()
        rows = self.ctl.seen[-1]["port_table"]
        self.assertEqual([(r["name"], r["port_idx"], r["speed"]) for r in rows[50:]], [("Gi1/1/3", 51, 1000), ("Gi1/1/4", 52, 1000)])
        self.assertEqual((self.a.cfg["uplink"], self.a.cfg["protected"], len(rows)), ("Gi1/1/4", ["Gi1/1/3"], 52))
        self.sw.linked -= {"GigabitEthernet1/1/4"}      # the cable out, nothing else in: it keeps its name
        self.a.cycle()
        self.assertEqual(self.a.ports[51], "Gi1/1/4")

    def test_adopted_stays_the_same_model(self):
        """UniFi knows a switch by its model: one that was adopted before there were more models keeps the one it had."""
        self.sw = FakeIos("WS-C3650-24TS")
        self.a = self.make()
        self.adopt()
        self.assertEqual((self.a.state["shown"], self.ctl.seen[-1]["model"]), ("USPH24", "USPH24"))
        self.a.state["shown"] = ""       # what an older version left behind
        self.a.save()
        self.a = self.make()
        self.a.cycle()
        self.assertEqual(self.ctl.seen[-1]["model"], "USPH24P")
        self.a.reset_adoption()
        self.assertEqual(self.a.model()[0], "USPH24")

    def test_long_interface_text(self):
        t = ios.parse_interfaces("GigabitEthernet1/0/9 is down, line protocol is down (err-disabled)\n  MTU 9198 bytes\n  Half-duplex, 100Mb/s, media type is x\n")
        self.assertEqual([t["Gi1/0/9"][k] for k in ("up", "state", "mtu", "speed")], [False, "err-disabled", 9198, 0])


class Configure(Base):
    def test_everything_then_nothing(self):
        self.adopt(controller.system_cfg(vlans=(1, 30, 40)), uplink="Te1/1/4")
        self.assertEqual(self.a.steps, [])
        self.assertEqual(sorted(self.sw.vlans), [1, 30, 40])
        self.assertIn("switchport trunk allowed vlan 1,30,40", self.lines("GigabitEthernet1/0/5"))
        self.push("switch.port.2.poe=shutdown", "switch.port.3.name=Office AP?", "switch.port.4.status=disabled",
                  "switch.port.5.pvid=30", "switch.vlan.1.port.5.mode=exclude", "switch.vlan.2.port.5.mode=untagged",
                  "switch.vlan.3.port.5.mode=exclude", "switch.port.6.stormctrl.status=enabled", "switch.port.6.stormctrl.type=rate",
                  "switch.port.6.stormctrl.bcast=2000", "switch.port.7.isolation=enabled", "switch.port.8.stp.bpdu_guard=enabled",
                  "switch.port.8.stp.edge=enabled", "switch.port.9.opmode=aggregate", "switch.port.9.lag=1",
                  "switch.port.10.opmode=aggregate", "switch.port.10.lag=1", "switch.port.11.opmode=mirror",
                  "switch.port.11.mirror_port=12", "switch.port.13.autoneg=disabled", "switch.port.13.speed=100",
                  "switch.port.13.duplex=enabled", "switch.jumboframes=enabled", "switch.stp.priority=4096",
                  "switch.dhcp_snoop.status=enabled", "resolv.host.1.name=Core-1", vlans=(1, 30, 40))
        self.assertEqual((self.a.steps, self.a.sync_error), ([], None))
        g = "GigabitEthernet1/0/"
        self.assertIn("power inline never", self.lines(g + "2"))
        self.assertIn("description Office AP", self.lines(g + "3"))
        self.assertIn("shutdown", self.lines(g + "4"))
        self.assertIn("switchport access vlan 30", self.lines(g + "5"))
        self.assertIn("spanning-tree portfast", self.lines(g + "5"))
        self.assertIn("storm-control broadcast level pps 2k", self.lines(g + "6"))
        self.assertIn("switchport protected", self.lines(g + "7"))
        self.assertIn("spanning-tree portfast trunk", self.lines(g + "8"))
        self.assertIn("channel-group 1 mode active", self.lines(g + "10"))
        self.assertEqual([l for l in self.lines(g + "13") if "speed" in l or "duplex" in l], ["speed 100", "duplex full"])
        for l in ("system mtu 9198", "spanning-tree vlan 1-4094 priority 4096", "hostname Core-1", "ip dhcp snooping",
                  "monitor session 11 destination interface Gi1/0/11", "errdisable recovery cause bpduguard"):
            self.assertIn(l, self.sw.top)
        self.assertIn("ip dhcp snooping trust", self.lines("TenGigabitEthernet1/1/4"))
        self.assertLess(self.sw.sent.index(" ip dhcp snooping trust"), self.sw.sent.index("ip dhcp snooping"))
        self.a.cycle()
        self.assertEqual(self.ctl.seen[-1]["cfgversion"], self.ctl.version)
        self.assertFalse(self.ctl.seen[-1]["port_table"][1]["up"])
        self.assertTrue(self.ctl.seen[-1]["port_table"][9]["lag_member"])

        self.push()     # back to defaults with only VLAN 1
        self.assertEqual((self.a.steps, sorted(self.sw.vlans)), ([], [1]))
        self.assertNotIn("Port-channel1", self.sw.ifs)
        for n in self.sw.names:
            self.assertFalse(set(["shutdown", "power inline never", "switchport protected"]) & set(self.lines(n)), n)

    def test_port_functions(self):
        """Each per-port function of UniFi's port editor beyond plain switching: on, reported, changed, off again."""
        g, te = "GigabitEthernet1/0/", "TenGigabitEthernet1/1/4"
        base = ["switch.port.%d.%s" % (n, x) for n in range(1, 53) for x in
                ("lldpmed.opmode=enabled", "keepalive=disabled", "port-security=disabled")] + ["switch.dot1x.status=disabled"]
        self.adopt(controller.system_cfg(vlans=(1, 30), extra="\n".join(base)), uplink="Te1/1/4")
        self.assertEqual((self.a.steps, self.a.sync_error), ([], None))
        self.assertIn("no keepalive", self.lines(g + "1"))
        on = ["switch.vlan.2.port.5.voice=enabled", "switch.port.5.stp.edge=disabled", "switch.port.6.lldpmed.opmode=disabled",
              "switch.port.7.egress_rate_limit_kbps=5000", "switch.port.8.keepalive=enabled", "switch.port.9.port-security=enabled",
              "switch.port.9.port-security.mac.1=02:00:00:00:00:01", "switch.port.9.port-security.mac.2=02:00:00:00:00:02",
              "switch.port.52.port-security=enabled", "switch.port.52.port-security.mac.1=02:00:00:00:00:01"]
        dot1x = ["switch.dot1x.status=enabled", "switch.dot1x.dynvlan=enabled", "switch.dot1x.guest_vlan=30",
                 "switch.radius.auth.1.ip=192.0.2.9", "switch.radius.auth.1.port=1812", "switch.radius.auth.1.secret=hunter2",
                 "switch.port.10.dot1x.mode=mac_based", "switch.port.10.dot1x.idle_timeout=300", "switch.port.11.dot1x.mode=auto",
                 "switch.port.12.dot1x.mode=force_unauthorized", "switch.vlan.2.port.10.mode=exclude"]
        igmp = ["switch.vlan.2.igmp_fastleave=true", "switch.vlan.2.igmp_querier_status=true", "switch.vlan.2.igmp_querier=192.0.2.30",
                "switch.vlan.2.igmp_maxresponse=10", "switch.vlan.2.igmp_groupmembership=260", "switch.vlan.2.igmp_mroute_port.1=9"]
        self.push(*(base + on + igmp), vlans=(1, 30))
        self.assertEqual((self.a.steps, self.a.sync_error), ([], None))
        self.assertIn("switchport voice vlan 30", self.lines(g + "5"))
        self.assertIn("switchport mode access", self.lines(g + "5"))
        self.assertNotIn("spanning-tree portfast", self.lines(g + "5"))
        self.assertIn("no lldp med-tlv-select network-policy", self.lines(g + "6"))
        self.assertIn("service-policy output unifi-egress-port7", self.lines(g + "7"))
        self.assertIn("shape average 5000000", self.sw.secs["policy-map unifi-egress-port7"])
        self.assertNotIn("no keepalive", self.lines(g + "8"))
        self.assertEqual(len([l for l in self.lines(g + "9") if "security mac-address" in l]), 4)      # 2 MACs x 2 VLANs
        self.assertFalse([l for l in self.lines(te) if "security" in l])                               # never on the uplink
        for l in ("ip igmp snooping querier", "no ip igmp snooping vlan 1 querier", "ip igmp snooping vlan 30 immediate-leave",
                  "ip igmp snooping vlan 30 querier query-interval 125", "ip igmp snooping vlan 30 mrouter interface Gi1/0/9"):
            self.assertIn(l, self.sw.top)

        # 802.1X without `aaa new-model`: the agent does not turn that on by itself, and does not claim it is done
        self.push(*(base + on + dot1x), vlans=(1, 30))
        self.assertIn("aaa new-model", self.a.sync_error)
        self.assertNotEqual(self.ctl.seen[-1]["cfgversion"], self.ctl.version)
        self.assertEqual(self.ctl.seen[-1]["port_table"][9]["dot1x_mode"], "force_auth")
        self.sw.top.append("aaa new-model")
        self.a.pending["next"] = 0
        self.sw.sessions["Gi1/0/10"] = "0200.0000.0001"
        self.a.cycle()
        self.a.slow_t = 0
        self.a.cycle()
        self.assertEqual((self.a.steps, self.a.sync_error), ([], None))
        self.assertIn("mab", self.lines(g + "10"))
        self.assertIn("authentication event fail action authorize vlan 30", self.lines(g + "10"))
        self.assertIn("key hunter2", self.sw.secs["radius server unifi-1"])
        rows = self.ctl.seen[-1]["port_table"]
        self.assertEqual([(rows[n]["dot1x_mode"], rows[n]["dot1x_status"]) for n in (0, 9, 10, 11)], [
            ("force_auth", "authorized"), ("mac_based", "authorized"), ("auto", "unauthorized"), ("force_unauth", "unauthorized")])

        # another rate, one MAC fewer, one method changed
        self.push(*(base + [x for x in on if "mac.2" not in x and "egress" not in x] + dot1x[:7] + [
            "switch.port.7.egress_rate_limit_kbps=9000", "switch.port.10.dot1x.mode=multi_host"]), vlans=(1, 30))
        self.assertEqual((self.a.steps, self.a.sync_error), ([], None))
        self.assertIn("shape average 9000000", self.sw.secs["policy-map unifi-egress-port7"])
        self.assertNotIn("mab", self.lines(g + "10"))
        self.assertEqual(len([l for l in self.lines(g + "9") if "security mac-address" in l]), 2)

        self.push(*base, vlans=(1, 30))
        self.assertEqual((self.a.steps, self.a.sync_error, self.sw.secs), ([], None, {}))
        for n in self.sw.names:
            self.assertFalse([l for l in self.lines(n) if re.search("security|authentication|dot1x|voice|policy|lldp", l)], n)

    def test_every_port_alone(self):
        """Each setting on each port by itself changes that port and no other, and comes back."""
        self.adopt(controller.system_cfg(vlans=(1, 30)))
        names = self.a.ports
        running, brief = self.sw.execute("show running-config"), self.sw.execute("show vlan brief")
        keep = self.sw.execute("show interfaces | include line protocol|Keepalive")
        h = translate.have(running.replace("\r", ""), brief.replace("\r", ""), keep)
        settings = {"name=Desk": "description Desk", "status=disabled": "shutdown", "poe=shutdown": "power inline never",
                    "isolation=enabled": "switchport protected", "stp.bpdu_guard=enabled": "spanning-tree bpduguard enable",
                    "stp.port_mode=disabled": "spanning-tree bpdufilter enable", "egress_rate_limit_kbps=9000": "service-policy output unifi-egress-port%d",
                    "lldpmed.opmode=disabled": "no lldp med-tlv-select location", "pvid=30": "switchport access vlan 30",
                    "stormctrl.status=enabled\nswitch.port.%d.stormctrl.type=level\nswitch.port.%d.stormctrl.bcast=10": "storm-control broadcast level 10",
                    "autoneg=disabled\nswitch.port.%d.speed=100": "speed 100",
                    "port-security=enabled\nswitch.port.%d.port-security.mac.1=02:00:00:00:00:01": "switchport port-security"}
        for n, name in enumerate(names, 1):
            for change, line in settings.items():
                if ("poe" in change or "speed" in change) and n > 48:
                    continue
                extra_lines = ("switch.port.%d." % n + change).replace("%d", str(n))
                w = translate.want(controller.system_cfg(vlans=(1, 30), extra=extra_lines), names, names[:48])
                steps = translate.plan(w, h, {})
                self.assertEqual(set(s["where"] for s in steps) - set(["switch"]), set([name]), change)
                self.assertIn(" " + line.replace("%d", str(n)), [l for s in steps for l in s["lines"]], change)

    def test_radius_key_stays_out_of_sight(self):
        self.sw.top.append("aaa new-model")
        self.adopt(controller.system_cfg(extra="switch.dot1x.status=enabled\nswitch.radius.auth.1.ip=192.0.2.9\n"
                                         "switch.radius.auth.1.secret=hunter2"), apply=False)
        self.assertIn("hunter2", json.dumps(self.a.steps))
        self.assertNotIn("hunter2", json.dumps(self.a.status()))
        self.sw.refuse.add("key 0 hunter2")
        self.a.job_settings({"apply": True})
        self.assertNotIn("hunter2", json.dumps(self.a.status()) + json.dumps(self.a.payload()))
        self.assertTrue(self.a.sync_error)

    def test_hidden_radius_key(self):
        self.assertEqual(extra.clear_key(["7", "0822455D0A16"]), "cisco")
        self.assertEqual((extra.clear_key(["abc"]), extra.clear_key(["6", "xyz"])), ("abc", None))

    def test_same_config_sends_nothing(self):
        self.adopt()
        sent = len(self.sw.sent)
        self.push()
        self.assertEqual(len(self.sw.sent), sent)

    def test_protected_routed_and_foreign_things_stay(self):
        self.sw.ifs["GigabitEthernet1/0/48"] += ["switchport access vlan 99", "switchport mode access"]
        self.sw.ifs["GigabitEthernet1/0/47"] += ["no switchport", "ip address 10.0.0.1 255.255.255.0"]
        self.sw.vlans[99] = "MGMT"
        before = [list(self.lines("GigabitEthernet1/0/%d" % n)) for n in (47, 48)]
        self.adopt(protected=["Gi1/0/48"])
        self.push("switch.port.48.status=disabled", "switch.port.48.poe=shutdown")
        self.assertEqual([self.lines("GigabitEthernet1/0/%d" % n) for n in (47, 48)], before)
        self.assertIn(99, self.sw.vlans)
        self.a.command({"cmd": "power-cycle", "port": 48})
        self.assertEqual(self.lines("GigabitEthernet1/0/48"), before[1])

    def test_uplink_is_not_shut(self):
        self.adopt(uplink="Te1/1/4")
        self.push("switch.port.52.status=disabled")
        self.assertNotIn("shutdown", self.lines("TenGigabitEthernet1/1/4"))

    def test_refused_line_is_not_reported_as_applied(self):
        self.adopt()
        done = self.ctl.version
        self.sw.refuse.add("switchport protected")
        self.push("switch.port.7.isolation=enabled", "switch.port.8.isolation=enabled")
        self.a.cycle()
        d = self.ctl.seen[-1]
        self.assertEqual(d["cfgversion"], done)
        self.assertIn("isolated", d["commit_errors"])
        sent = len(self.sw.sent)
        self.a.cycle()
        self.assertEqual(len(self.sw.sent), sent)               # waits before it tries again
        self.sw.refuse.clear()
        self.a.pending["next"] = 0
        self.a.cycle()
        self.a.cycle()
        self.assertEqual(self.ctl.seen[-1]["cfgversion"], self.ctl.version)

    def test_stp_mode(self):
        self.sw.top[:] = ["hostname Switch", "spanning-tree mode pvst"]
        self.adopt()
        self.assertIn("spanning-tree mode rapid-pvst", self.sw.top)
        self.sw.top[:] = ["hostname Switch", "spanning-tree mode mst"]
        self.a.sync()
        self.assertIn("spanning-tree mode mst", self.sw.top)

    def test_drift_is_put_back(self):
        self.adopt()
        self.sw.configure(["interface Gi1/0/5", " shutdown"])
        self.a.drift_t = 0
        self.a.cycle()
        self.assertNotIn("shutdown", self.lines("GigabitEthernet1/0/5"))

    def test_power_cycle_and_recovery(self):
        self.adopt()
        self.sw.sent[:] = []
        self.ctl.once.append({"_type": "cmd", "cmd": "power-cycle", "port": 2})
        self.a.cycle()
        self.assertEqual([l.strip() for l in self.sw.sent if "power" in l], ["power inline never", "power inline auto"])
        self.sw.errdis["GigabitEthernet1/0/3"] = "bpduguard"
        self.a.slow_t = 0
        self.a.cycle()
        self.assertEqual(self.ctl.seen[-1]["port_table"][2]["error_disabled_reason"], 2)
        self.a.command({"cmd": "port-recovery", "port": 3})
        self.assertEqual(self.sw.errdis, {})

    def test_commands_do_nothing_in_dry_run(self):
        self.adopt(apply=False)
        for c in ({"cmd": "power-cycle", "port": 2}, {"cmd": "port-recovery", "port": 3}, {"cmd": "block-sta", "mac": "02:00:00:00:00:09"}):
            self.a.command(c)
        self.a.restart()
        self.assertEqual(self.sw.sent, [])

    def test_blocked_client(self):
        self.adopt()
        self.ctl.once.append({"_type": "cmd", "cmd": "block-sta", "mac": "02:00:00:00:00:09"})
        self.a.cycle()
        line = "mac address-table static 0200.0000.0009 vlan 1 drop"
        self.assertIn(line, self.sw.top)
        self.ctl.once.append({"_type": "cmd", "cmd": "unblock-sta", "mac": "02:00:00:00:00:09"})
        self.a.cycle()
        self.assertNotIn(line, self.sw.top)

    def test_broken_input(self):
        self.adopt()
        sent = len(self.sw.sent)
        self.ctl.push(u"nothing=here\n")
        self.a.cycle()
        self.assertEqual(len(self.sw.sent), sent)
        self.assertRaises(ios.IosError, self.a.ios.configure, ["hostname a\nreload"])
        wide = [r for l in translate._allowed(range(1, 4094, 2)) for r in [len(l)]]
        self.assertLess(max(wide), 240)


class Dashboard(Base):
    def setUp(self):
        Base.setUp(self)
        self.a.cfg.update(web_port=0, web_password=agent.hash_password("correct horse"))
        self.server = web.start(self.a, "127.0.0.1")
        self.cookie = ""

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        Base.tearDown(self)

    def call(self, path, body=None, header="1"):
        c = HTTPConnection("127.0.0.1", self.server.server_address[1], timeout=5)
        h = {"Cookie": self.cookie}
        if header:
            h["X-Agent"] = header
        c.request("GET" if body is None else "POST", path, None if body is None else json.dumps(body), h)
        r = c.getresponse()
        raw = r.read()
        m = re.match(r"(agent=\w+)", r.getheader("Set-Cookie") or "")
        if m:
            self.cookie = m.group(1)
        c.close()
        return r.status, raw

    def test_login_and_settings(self):
        self.a.cycle()
        self.assertEqual(self.call("/api/status")[0], 401)
        self.assertEqual(self.call("/api/settings", {"apply": True})[0], 401)
        self.assertEqual(self.call("/api/login", {"password": "wrong"})[0], 401)
        self.assertEqual(self.call("/api/login", {"password": "correct horse"})[0], 200)
        status, raw = self.call("/api/status")
        self.assertEqual(status, 200)
        self.assertNotIn(b"authkey", raw)
        self.assertNotIn(self.a.cfg["web_password"].encode(), raw)
        self.assertEqual(self.call("/api/settings", {"apply": True}, header=None)[0], 403)
        for bad in ({"inform_url": "ftp://x"}, {"report_ip": "999.1.1.1"}, {"mac": "01:00:00:00:00:00"}, {"uplink": "Gi9/9/9"},
                    {"ports": "x"}, {"web_password": "x"}, {"apply": "yes"}):
            self.assertEqual(self.call("/api/settings", bad)[0], 400, bad)
        self.assertEqual(self.call("/api/settings", {"uplink": "Te1/1/4", "protected": ["Gi1/0/48"]})[0], 200)
        self.a.cycle()
        self.assertEqual((self.a.cfg["uplink"], self.a.cfg["protected"]), ("Te1/1/4", ["Gi1/0/48"]))
        for path in ("/", "/ui.js", "/ui.css", "/backend.js"):
            self.assertEqual(self.call(path)[0], 200)
        for path in ("/state/state.json", "/../state/state.json", "/agent.py"):
            self.assertEqual(self.call(path)[0], 404)

    def test_page_switches_ports(self):
        self.a.cycle()
        self.call("/api/login", {"password": "correct horse"})
        for bad in ({"port": 5, "do": "reload"}, {"port": "x", "do": "on"}, {"do": "no"}):
            self.assertEqual(self.call("/api/port", bad)[0], 400)

        def do(port, what):
            self.assertEqual(self.call("/api/port", {"port": port, "do": what})[0], 200)
            self.a.cycle()
        do(5, "off")
        do(2, "poeoff")
        self.assertIn("shutdown", self.lines("GigabitEthernet1/0/5"))
        self.assertIn("power inline never", self.lines("GigabitEthernet1/0/2"))
        do(5, "on")
        do(2, "poeon")
        self.assertNotIn("shutdown", self.lines("GigabitEthernet1/0/5"))
        self.assertNotIn("power inline never", self.lines("GigabitEthernet1/0/2"))
        self.sw.sent[:] = []
        do(2, "cycle")
        self.assertEqual([l.strip() for l in self.sw.sent if "power" in l], ["power inline never", "power inline auto"])
        self.a.cfg.update(protected=["Gi1/0/6"], uplink="Gi1/0/7", auto=False)
        do(6, "off")
        do(7, "off")
        self.a.cfg["apply"] = True
        do(8, "off")
        self.assertNotIn("shutdown", self.lines("GigabitEthernet1/0/6") + self.lines("GigabitEthernet1/0/7") + self.lines("GigabitEthernet1/0/8"))
        for what in ("backup", "reload"):
            self.assertEqual(self.call("/api/" + what, {})[0], 200)
        shown, self.a.ios.show = [], lambda c: shown.append(c) or ""
        while self.a.jobs:
            name, args = self.a.jobs.popleft()
            getattr(self.a, "job_" + name)(*args)
        self.assertTrue(shown[0].startswith("show running-config | redirect flash:unifi-") and shown[1] == "event manager run unifi-reload", shown)

    def test_https(self):
        """The page on port 443, started through a sudo that wants a terminal, as on Guest Shell's CentOS."""
        try:
            import front
        except ImportError as exc:
            return self.skipTest(str(exc))
        d, path, uid = tempfile.mkdtemp(), os.environ["PATH"], os.getuid
        saved, port = (front.PEM, front.LOCK), socket.socket()
        port.bind(("127.0.0.1", 0))
        n = port.getsockname()[1]
        front.PEM, front.LOCK = d + "/web.pem", d + "/lock"
        with open(d + "/sudo", "w") as f:
            f.write("#!/bin/sh\n[ -t 0 ] || { echo no terminal; exit 1; }\nshift\nexec \"$@\"\n")
        os.chmod(d + "/sudo", 0o755)
        os.environ["PATH"], os.getuid = d + ":" + path, lambda: 1000
        pid = 0
        try:
            self.assertIn("in use", front.start(self.server.server_address[1], n))     # Cisco's page is still there
            port.close()
            self.assertEqual(front.start(self.server.server_address[1], n), "")
            self.assertTrue(front.works(n))
            self.assertEqual(front.start(self.server.server_address[1], n), "")      # runs already
            pid = int(open(front.LOCK).read())
            with open("/proc/%d/status" % pid) as f:
                self.assertIn("Uid:\t1000\t1000" if uid() == 0 else "Uid:", f.read())
            self.assertEqual(os.stat(front.PEM).st_mode & 0o777, 0o600)
        finally:
            os.environ["PATH"], os.getuid = path, uid
            front.PEM, front.LOCK = saved
            if pid:
                os.kill(pid, 15)
            shutil.rmtree(d)

    def test_too_many_wrong_passwords(self):
        self.assertEqual([self.call("/api/login", {"password": "x"})[0] for _ in range(11)][-1], 429)


class Updates(unittest.TestCase):
    """The whole way, with real processes: a stand-in for GitHub, a copy of the agent, and a fake `cli` for its switch."""

    def setUp(self):
        try:
            import front
            import ssl
        except ImportError as exc:
            self.skipTest(str(exc))
        self.dir = tempfile.mkdtemp()
        self.home, self.files, self.asked = os.path.join(self.dir, "unifi3650"), {}, []
        os.makedirs(os.path.join(self.home, "state"))
        with open(os.path.join(self.dir, "cli.py"), "w") as f:
            f.write("import sys\nsys.path.insert(0, %r)\nimport fakeios\nsw = fakeios.FakeIos()\nexecute, configure = sw.execute, sw.configure\n" % HERE)
        os.mkdir(os.path.join(self.dir, "off"))
        self.put(os.path.join(self.home, "agent"), agent.VERSION)
        with open(os.path.join(self.dir, "ca.pem"), "w") as f:
            f.write(front.certificate("localhost"))
        test = self

        class Files(web.BaseHTTPRequestHandler):
            def do_GET(self):
                b = test.files.get(self.path)
                test.asked.append(self.path)
                self.send_response(404 if b is None else 200)
                self.send_header("Content-Length", str(len(b or b"")))
                self.end_headers()
                self.wfile.write(b or b"")

            def log_message(self, *a):
                pass
        self.server = web.Server(("127.0.0.1", 0), Files)
        self.server.handle_error = lambda *a: None
        c = ssl.SSLContext(getattr(ssl, "PROTOCOL_TLS_SERVER", ssl.PROTOCOL_SSLv23))
        c.load_cert_chain(os.path.join(self.dir, "ca.pem"))
        self.server.socket = c.wrap_socket(self.server.socket, server_side=True)
        t = threading.Thread(target=self.server.serve_forever, args=(0.05,))
        t.daemon = True
        t.start()
        shutil.copy(os.path.join(self.dir, "ca.pem"), os.path.join(self.home, "agent", "roots.pem"))
        self.url = "https://localhost:%d/" % self.server.server_address[1]
        self.roots, update.ROOTS = update.ROOTS, os.path.join(self.dir, "ca.pem")
        self.a = agent.Agent(ios.Ios(FakeIos()), os.path.join(self.home, "state"), sleep=lambda s: None)
        self.a.cfg.update(update_url=self.url, web_port=0)
        self.a.save()
        self.u = self.a.updater = update.Updater(self.a, agent.VERSION, self.home)

    def tearDown(self):
        subprocess.call([sys.executable, os.path.join(self.home, "agent", "ctl.py"), "stop"], env=self.env(), stdout=subprocess.PIPE)
        update.ROOTS = self.roots
        self.server.shutdown()
        self.server.server_close()
        shutil.rmtree(self.dir)

    def env(self):
        return dict(os.environ, PYTHONPATH=self.dir, PYTHONDONTWRITEBYTECODE="1")

    def put(self, folder, version, broken="", early=""):
        """The agent as version `version`, with its lock and page out of the way of a real one."""
        os.makedirs(folder)
        source = os.path.join(os.path.dirname(HERE), "agent")
        for n in os.listdir(source):
            if not n.startswith("__"):
                with open(os.path.join(source, n)) as f:
                    text = f.read()
                text = text.replace('VERSION = "%s"' % agent.VERSION, 'VERSION = "%s"' % version).replace("/tmp/unifi3650", self.dir + "/run")
                if n == "front.py":
                    text = re.sub(r"(?m)^(PEM, .*|OFF = .*)$", lambda m: m.group(0).replace("/flash/unifi3650", self.home), text) + "\n\ndef start(*a):\n    return ''\n"
                if n == "agent.py":
                    text = text.replace("    def poll(self):\n", "    def poll(self):\n        " + (broken or "pass") + "\n")
                    text = early + text
                with open(os.path.join(folder, n), "w") as f:
                    f.write(text)

    def release(self, version, news="Better", listed=None, **how):
        d = os.path.join(self.dir, "release", "agent")
        shutil.rmtree(d, True)
        self.put(d, version, **how)
        shutil.copy(os.path.join(self.dir, "ca.pem"), os.path.join(d, "roots.pem"))
        path = os.path.join(self.dir, "r.tar")
        with tarfile.open(path, "w") as tar:
            tar.add(d, "agent")
            tar.add(os.path.join(HERE, "run.sh"), "../../evil.sh")
        with open(path, "rb") as f:
            b = f.read()
        self.files["/dist/unifi3650.tar"] = b
        self.files["/dist/versions.txt"] = ("# x\ncatalyst-3650 %s 2026-12-25 %d %s md5 dist/unifi3650.tar | %s\nend\n" % (
            listed or version, len(b), hashlib.sha256(b).hexdigest(), news)).encode()

    def install(self):
        self.u.start("install")
        self.u.thread.join()

    def version(self):
        with open(os.path.join(self.home, "agent", "agent.py")) as f:
            return re.search(r'VERSION = "([\d.]+)"', f.read()).group(1)

    def boot(self):
        subprocess.check_call([sys.executable, os.path.join(self.home, "agent", "boot.py")], env=self.env(), stdout=subprocess.PIPE)

    def until(self, what, secs=20):
        end = time.time() + secs
        while time.time() < end:
            if what():
                return True
            time.sleep(0.1)
        with open(self.dir + "/run.log") as f:
            self.fail(f.read()[-1500:])

    def test_numbers(self):
        for a, b, want in (("1.10.0", "1.9.9", True), ("1.0.0", "1.0.0", False), ("1.0", "1.0.0", False), ("0.9.9", "1.0.0", False)):
            self.assertEqual(update.newer(a, b), want)
        good = "catalyst-3650 1.1.0 2026-12-25 9 %s m dist/a.tar | x | y\n" % ("a" * 64)
        self.assertEqual(update.parse(good + "end\n")["news"], "x | y")
        for bad in (good, "end", "<html>", good.replace("dist/a", "dist/../a") + "end", good.replace(" 9 ", " 99999999 ") + "end",
                    good.replace("1.1.0", "1;x") + "end", good.replace("a" * 64, "x") + "end"):
            self.assertRaises(update.Problem, update.parse, bad)

    def test_either_name(self):
        """The repository may still have its former name; nobody else's address is tried twice."""
        self.release("9.0.0")
        names = update.REPO, update.FORMER
        try:
            update.REPO, update.FORMER = self.url + "none/", self.url
            self.assertEqual(update.parse(update.get(update.REPO + "dist/versions.txt", 9999).decode())["version"], "9.0.0")
            update.FORMER = self.url + "none2/"
            self.assertRaises(update.Problem, update.get, update.REPO + "dist/versions.txt", 9999)
            update.REPO, update.FORMER = "https://localhost/", self.url
            self.assertRaises(update.Problem, update.get, self.url + "none/dist/versions.txt", 9999)
        finally:
            update.REPO, update.FORMER = names

    def test_offer(self):
        u = self.u
        u.start("look")
        u.thread.join()
        self.assertIn("no list of versions", u.error)       # the repository is still private
        self.assertEqual(self.a.updater.offered(), None)
        self.release("9.0.0", "Faster")
        u.start("look")
        u.thread.join()
        self.assertEqual((u.error, u.status()["new"]), ("", {"version": "9.0.0", "news": "Faster"}))
        self.a.cfg["inform_url"] = "http://127.0.0.1:9/inform"
        self.a.poll()
        self.assertEqual([self.a.payload()[k] for k in ("version", "required_version")], ["99." + agent.VERSION, "4.3.22"])
        self.a.cfg["update"] = "off"
        self.assertEqual(self.a.payload()["required_version"], "99.99.99")
        del self.asked[:]
        u.next = 0
        u.tick()
        self.assertEqual(self.asked, [])
        # off is off, whoever asks: UniFi, the page or ctl.py
        self.a.handle({"_type": "upgrade", "version": "7.2.123.16565", "url": "https://x/y.bin"})
        self.assertIn("updates are off", self.a.log_lines[-1][1])
        for what in (u.look, u.install):
            self.assertRaises(update.Problem, what)
        self.assertRaises(update.Problem, u.start, "install")
        self.a.save()
        for words in ([], ["install"]):
            p = subprocess.Popen([sys.executable, os.path.join(self.home, "agent", "ctl.py"), "update"] + words, env=self.env(), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            self.assertIn("Updates are off", p.communicate()[1].decode())
        self.assertEqual((self.asked, self.version(), u.status()["new"], u.error), ([], agent.VERSION, None, ""))
        # and turned off while it downloads
        self.a.cfg["update"], allowed, asked = "offer", u.allowed, []

        def later():
            asked.append(1)
            if len(asked) == 3:       # start, look, and before it is put in place
                self.a.cfg["update"] = "off"
            allowed()
        u.allowed = later
        self.install()
        u.allowed = allowed
        self.assertEqual((len(asked), self.version(), update.trial(self.home), u.offered()), (3, agent.VERSION, None, None))
        # by itself: only at night
        self.a.cfg["update"], shown = "auto", ["*14:03:04.5 CET Fri Dec 25 2026"]
        self.a.ios.show, u.next, started = lambda c: shown[0], time.time() + 999, []
        u.start = started.append
        u.tick()
        shown[0], u.night_t = "*03:33:04.5 CET Fri Dec 25 2026", 0
        u.tick()
        u.night_t = 0
        u.tick()
        self.assertEqual(started, ["install"])

    def test_certificate(self):
        self.release("9.0.0")
        update.ROOTS = self.roots
        self.install()
        self.assertIn("certificate", self.u.error)
        self.assertEqual((self.asked, self.version()), ([], agent.VERSION))
        self.a.cfg["update_url"] = "http://localhost/"
        self.install()
        self.assertIn("https://", self.u.error)

    def test_bad_files(self):
        self.release("9.0.0")
        b = self.files["/dist/unifi3650.tar"]
        self.files["/dist/unifi3650.tar"] = b[:-1] + b"x"
        self.install()
        self.assertIn("does not match", self.u.error)
        self.release("9.0.0", early="this is not Python\n")
        self.install()
        self.assertIn("does not start", self.u.error)
        self.release("8.0.0", listed="9.0.0")
        self.install()
        self.assertIn("does not start", self.u.error)
        self.assertEqual((self.version(), update.trial(self.home), len(self.a.jobs)), (agent.VERSION, None, 0))

    def test_update_and_back(self):
        self.boot()

        def log(text):
            return subprocess.call(["grep", "-qF", text, self.dir + "/run.log"], stderr=subprocess.PIPE) == 0
        self.until(lambda: log("page on port"))
        # the running agent updates itself, asked by its page or by UniFi
        self.release("9.0.0")
        self.install()
        self.assertEqual(self.u.error, "")
        self.assertEqual((self.version(), [j[0] for j in self.a.jobs]), ("9.0.0", ["relaunch"]))
        self.assertFalse(os.path.exists(os.path.join(self.dir, "evil.sh")))
        # what job_relaunch does, without ending this test
        subprocess.check_call(["sh", "-c", '"$0" "$1/ctl.py" stop; exec "$0" "$1/boot.py"', sys.executable, os.path.join(self.home, "agent")], env=self.env(), stdout=subprocess.PIPE)
        self.until(lambda: log("version 9.0.0 works"))
        self.assertEqual(update.trial(self.home), None)
        # one that starts and then never reads the switch: after three starts the one before is back, and it is not tried again
        subprocess.check_call([sys.executable, os.path.join(self.home, "agent", "ctl.py"), "stop"], env=self.env(), stdout=subprocess.PIPE)
        self.u.version = "9.0.0"
        self.release("9.1.0", broken="os._exit(3)")
        self.install()
        self.assertEqual((self.u.error, self.version()), ("", "9.1.0"))
        for i in range(4):
            self.boot()
            time.sleep(1.2)
        self.assertEqual(self.version(), "9.0.0")
        self.until(lambda: update.trial(self.home)["bad"])
        # from the command line of the switch
        self.release("9.2.0", "Fixed")

        def ctl(*words):
            return subprocess.check_output([sys.executable, os.path.join(self.home, "agent", "ctl.py")] + list(words), env=self.env()).decode()
        self.assertIn("there is a new version of the agent: 9.2.0", ctl("update"))
        u = update.Updater(self.a, "9.0.0", self.home)
        self.assertIn("within two minutes", ctl("update", "install"))
        self.assertEqual(self.version(), "9.2.0")
        self.boot()
        self.until(lambda: log("version 9.2.0 works"))
        self.assertIn("This is the newest version", ctl("update"))
        self.assertIn("9.1.0 did not work", u.error)
        self.a.cfg["update"], u.new, u.next = "auto", {"version": "9.1.0", "news": ""}, time.time() + 999
        self.a.ios.show, started = lambda c: "*03:33:04.5 CET Fri Dec 25 2026", []
        u.start = started.append
        u.tick()
        self.assertEqual(started, [])


if __name__ == "__main__":
    unittest.main()
