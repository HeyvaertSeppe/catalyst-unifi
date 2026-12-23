"""The 2960-X agent under a real tclsh, against a pretend IOS and a pretend controller.
TCLSH=<path> picks the interpreter; IOS has Tcl 8.3.4, so run it with that one as well (see README)."""
import json
import os
import shutil
import struct
import subprocess
import tempfile
import time
import unittest

import fake2960
import controller
import aes
import inform

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TCLSH = os.environ.get("TCLSH", "tclsh")


def plain(obj, mac, key):
    """As the real controller answers a device that does not compress."""
    body, iv = json.dumps(obj).encode(), os.urandom(16)
    head = inform.HEADER.pack(b"TNBU", 0, bytes.fromhex(mac.replace(":", "")), 9, iv, 1, len(body) + 16)
    return head + aes.GCM(bytes.fromhex(key)).seal(iv, body, head)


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
        self.old, controller.inform.encode = inform.encode, plain
        self.c, self.f, self.d = controller.Controller(), fake2960.Fake2960(), tempfile.mkdtemp()
        self.port = fake2960.serve(self.f)
        self.c.adopt = True
        self.set("on")

    def tearDown(self):
        inform.encode = self.old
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

    def test_no_uplink_no_changes(self):
        self.f.macs = []
        self.config()
        self.run_agent()
        self.assertEqual(self.f.sent, [])
        self.assertIn("uplink", self.c.seen[-1]["commit_errors"])


if __name__ == "__main__":
    unittest.main()
