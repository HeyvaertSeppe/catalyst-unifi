"""python3 tests/test_mr8300.py      The gateway half of the Linksys MR8300. As root, nft itself also judges the firewall rules."""
import http.client
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
AGENT = os.path.join(HERE, "..", "mr8300", "agent")
sys.path.insert(0, AGENT)
sys.dont_write_bytecode = True
import agent
import apply
import setup
import stats
import takeover
import web

NFT = shutil.which("nft") if os.geteuid() == 0 else None
WAN, LAN, OLD = "24:f5:a2:00:00:10", "24:f5:a2:00:00:11", "02:18:d6:00:00:00"


def ports(**kw):
    with open(AGENT + "/ports.json") as f:
        return dict(json.load(f), macs={"wan": WAN, "lan": LAN}, **kw)


def controller(**kw):
    """What the controller of a home with a USG gives, in short."""
    d = {n: [] for n in ("rest/networkconf", "rest/portforward", "rest/routing", "rest/firewallrule", "rest/firewallgroup", "rest/user", "rest/wlanconf",
                         "rest/setting", "rest/dynamicdns", "stat/device", "static-dns", "trafficrules", "trafficroutes", "firewall-policies")}
    d["stat/device"] = [{"type": "ugw", "model": "UGW3", "name": "Old", "mac": "02:18:d6:00:00:01", "state": 1, "wan1": {"mac": OLD}}]
    lan = {"networkgroup": "LAN", "dhcpd_enabled": True}
    d["rest/networkconf"] = [
        {"_id": "w", "purpose": "wan", "name": "Internet", "wan_networkgroup": "WAN", "wan_type": "dhcp"},
        dict(lan, _id="a", purpose="corporate", name="Home", ip_subnet="192.168.1.1/24", dhcpd_start="192.168.1.50", dhcpd_stop="192.168.1.199", domain_name="home.lan"),
        dict(lan, _id="b", purpose="corporate", name="Kids", vlan_enabled=True, vlan=20, ip_subnet="10.20.0.1/24", dhcpd_start="10.20.0.10", dhcpd_stop="10.20.0.99"),
        dict(lan, _id="c", purpose="guest", name="Guests", vlan_enabled=True, vlan=30, ip_subnet="10.30.0.1/24", dhcpd_start="10.30.0.10", dhcpd_stop="10.30.0.99"),
        {"_id": "d", "purpose": "vlan-only", "name": "IoT", "vlan_enabled": True, "vlan": 40}]
    d["rest/portforward"] = [{"name": "web", "enabled": True, "pfwd_interface": "wan", "src": "any", "dst_port": "8080", "fwd": "192.168.1.60", "fwd_port": "80", "proto": "tcp"}]
    d["rest/user"] = [{"mac": "02:00:00:00:00:60", "name": "Server", "use_fixedip": True, "fixed_ip": "192.168.1.60", "network_id": "a"}]
    d.update(kw)
    return d


class Mr8300(unittest.TestCase):
    def judge(self, files):
        if NFT:
            for k in [k for k in files if k.endswith("firewall-safe.nft")]:
                r = subprocess.run([NFT, "-c", "-f", "-"], input=files[k], capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, r.stderr[:600])

    def test_first_start(self):
        files, notes, extras = apply.build(setup.config({}, ports()), ports())
        self.assertIn("192.168.77.1", files["/etc/config/network"])
        # without this line OpenWrt refuses every update of an MR8300: the kernel's place in the flash was made larger
        self.assertIn("option compat_version '2.0'", files["/etc/config/system"])
        self.judge(files)

    def test_takes_over(self):
        plan = takeover.plan(controller())
        self.assertEqual((plan["from"]["name"], plan["from"]["online"], plan["wan_mac"]), ("Old", True, OLD))
        self.assertEqual([(n["name"], n["vlan"], n["cidr"]) for n in plan["networks"]],
                         [("Home", None, "192.168.1.1/24"), ("Kids", 20, "10.20.0.1/24"), ("Guests", 30, "10.30.0.1/24"), ("IoT", 40, None)])
        p = ports()
        p["macs"]["wan"] = OLD
        files, notes, extras = apply.build(setup.config(plan, p), p)
        net, dns, fw = files["/etc/config/network"], "".join(v for k, v in files.items() if k.endswith("dnsmasq.conf")), "".join(
            v for k, v in files.items() if k.endswith("firewall.nft"))
        for want in ("192.168.1.1", "10.20.0.1", "10.30.0.1", OLD, "br-uow40"):
            self.assertIn(want, net)
        for want in ("192.168.1.50", "10.20.0.99", "02:00:00:00:00:60", "home.lan"):
            self.assertIn(want, dns)
        self.assertIn("192.168.1.60", fw)
        self.assertEqual(sorted(str(a[1]) for a in extras["lan"]), ["10.20.0.1/24", "10.30.0.1/24", "192.168.1.1/24"])
        self.judge(files)

    def test_pppoe_needs_its_password(self):
        d = controller()
        d["rest/networkconf"][0].update(wan_type="pppoe", wan_username="someone@provider", wan_vlan_enabled=True, wan_vlan=6)
        plan = takeover.plan(d)
        self.assertEqual((plan["wan"], plan["wan_vlan"], plan["missing"]), ("pppoe", 6, ["pppoe"]))
        plan["pppoe_password"] = "very secret"
        self.assertNotIn("very secret", json.dumps(takeover.public(plan)))
        files, _, _ = apply.build(setup.config(plan, ports()), ports())
        self.assertIn("option proto 'pppoe'", files["/etc/config/network"])

    def test_no_network_is_refused(self):
        d = controller()
        d["rest/networkconf"] = d["rest/networkconf"][:1]
        with self.assertRaises(takeover.Refused):
            takeover.plan(d)

    def test_addresses_in_unifi(self):
        """The gateway goes by the address that switches hear (LAN side); no port has the address of one of the two devices."""
        own = stats.addresses(ports())
        self.assertEqual(sorted(own), ["eth0", "eth1", "eth2", "eth3", "eth4"])
        self.assertEqual(len(set(own.values()) | {WAN, LAN}), 7)

    def test_page_and_agent_talk(self):
        did = []

        class A:
            def status(self):
                return {"stage": "start"}

            def do(self, a):
                if a["do"] == "no":
                    raise takeover.Refused("Not like that")
                did.append(a)
                return {}
        path = os.path.join(tempfile.mkdtemp(), "s")
        srv = web.serve(A(), path)
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)

        class C(http.client.HTTPConnection):
            def connect(self):
                self.sock = socket.socket(socket.AF_UNIX)
                self.sock.connect(path)

        def ask(method, url, body=None):
            c = C("x")
            c.request(method, url, body)
            r = c.getresponse()
            return r.status, json.loads(r.read())
        self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
        self.assertEqual(ask("GET", "/state"), (200, {"stage": "start"}))
        self.assertEqual(ask("POST", "/do", '{"do": "test", "on": true}'), (200, {}))
        self.assertEqual(did, [{"do": "test", "on": True}])
        self.assertEqual(ask("POST", "/do", '{"do": "no"}'), (422, {"error": "Not like that"}))
        self.assertEqual(ask("POST", "/do", "nonsense")[0], 422)


if __name__ == "__main__":
    unittest.main()
