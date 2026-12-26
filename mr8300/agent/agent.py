#!/usr/bin/env python3
"""The gateway half of this box: in UniFi it is a Gateway Max. The access point half is the program uow. Runs as a service; see also ctl.py."""
import base64
import collections
import ipaddress
import json
import logging
import os
import re
import secrets
import signal
import socket
import ssl
import struct
import threading
import time
import urllib.parse
import urllib.request

import apply
import check
import inform
import setup
import stats
import takeover

LOG = logging.getLogger("gateway")
DIR = os.environ.get("GATEWAY_STATE", "/etc/gateway/state")
UOW = os.environ.get("GATEWAY_UOW", "/etc/unifi-openwrt/state/state.json")
CONFIRM = 150          # seconds in which the controller must answer after a change, else the change is undone
TRIAL = 300            # the same for a change on the page: in which the page must be opened again
SILENT = 180           # the controller is silent: look where the access point half has found it
FIRMWARE = "6.0.17.36539"


class Recent(logging.Handler):
    def __init__(self):
        logging.Handler.__init__(self)
        self.lines = collections.deque(maxlen=80)

    def emit(self, r):
        self.lines.append((int(r.created), r.levelname, r.getMessage()))


def overlap(ip, mask, nets):
    """The first of nets that has addresses of the network ip/mask too."""
    front = ipaddress.ip_interface("%s/%d" % (ip, mask)).network
    return next((n for n in nets if front.overlaps(n.network)), None)


class Agent:
    def __init__(self, system=None, directory=DIR):
        self.dir, self.applier, self.stats, self.check = directory, apply.Applier(system or apply.System()), stats.Stats(), check.Check()
        self.s = {"key": inform.DEFAULT_KEY, "cfgversion": "?", "inform_url": "", "refused": "", "start": {}, "takeover": "", "clone": True, "test": None}
        self.load()
        self.contact, self.notes, self.error, self.recent = "starting", [], None, Recent()
        self.pending = None       # (deadline, configuration, version) of a change by UniFi that is not confirmed yet
        self.trial = None         # (deadline, the start settings before) of a change on the page
        self.jobs, self.wake, self.stop = collections.deque(), threading.Event(), threading.Event()
        self.doing, self.wait_t, self.hello_until, self.links = "", 0, 0, {}
        self.answered = time.monotonic()
        self.ping_t = self.ddns_t = 0
        self.ddns_last, self.interval = {}, 10
        self.plan = self.read_json("takeover.json")

    # -- state ----------------------------------------------------------------------------------------------------
    def read_json(self, n):
        try:
            with open(os.path.join(self.dir, n)) as f:
                return json.load(f)
        except (OSError, ValueError):
            return None

    def load(self):
        self.s.update(self.read_json("settings.json") or {})

    def write(self, n, obj):
        os.makedirs(self.dir, mode=0o700, exist_ok=True)
        p = os.path.join(self.dir, n)
        fd = os.open(p + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump(obj, f)
            f.flush()
            os.fsync(f.fileno())
        os.rename(p + ".new", p)

    def remove(self, n):
        try:
            os.unlink(os.path.join(self.dir, n))
        except OSError:
            pass

    def save(self):
        self.write("settings.json", self.s)

    @property
    def ports(self):
        """ports.json with the addresses for now. The old gateway's address on the internet port: many modems only know that one."""
        with open(os.path.join(os.path.dirname(self.dir), "ports.json")) as f:
            p = json.load(f)
        p["macs"] = dict(p.get("macs") or {"wan": "02:00:00:00:00:10", "lan": "02:00:00:00:00:11"})
        mac = (self.s.get("start") or {}).get("wan_mac")
        if self.plan and self.s["takeover"] in ("active", "done") and self.s.get("clone") and self.plan.get("wan_mac"):
            mac = self.plan["wan_mac"]
        p["macs"]["wan"] = mac or p["macs"]["wan"]
        return p

    @property
    def adopted(self):
        return self.s["key"] != inform.DEFAULT_KEY

    @property
    def stage(self):
        if self.adopted:
            return "unifi"
        if os.path.exists(os.path.join(self.dir, "unifi.json")):
            return "left"           # removed from UniFi: it works on with the last settings, so that the internet stays
        return self.s["takeover"] if self.s["takeover"] in ("active", "armed") else "ready" if self.plan and self.s["takeover"] != "done" else "start"

    def config(self):
        """The configuration in use: UniFi's last good one, else that of the old gateway, else the starting one."""
        got = self.read_json("unifi.json")
        if got:
            return got
        if self.plan and self.s["takeover"] == "active":
            return setup.config(self.plan, self.ports)
        return setup.config(dict(self.s.get("start") or {}, test=self.s.get("test")), self.ports)

    # -- configuration --------------------------------------------------------------------------------------------
    def start(self):
        """Load the configuration in use; the boot scripts already loaded the files that were there."""
        if self.s["takeover"] == "armed":        # it was carried to its place without power
            LOG.info("ready to take over, and started again: taking over now")
            return self.switch()
        try:
            self.notes = self.applier.apply(self.config(), self.ports)
        except ValueError as exc:
            LOG.error("the stored settings do not load (%s); using the starting settings", exc)
            self.notes = self.applier.apply(setup.config({}, self.ports), self.ports)
        self.applier.confirm()
        if stats.read("/tmp/firewall.err"):
            apply.run([apply.LIB + "firewall.sh"])      # at boot the ports were not there yet, so the fast path did not load
        if self.s["takeover"] == "active" and not self.adopted:
            self.hello_until = time.monotonic() + 180

    def reload(self):
        """The own settings changed: use them."""
        self.notes = self.applier.apply(self.config(), self.ports)
        self.applier.confirm()

    def switch(self):
        """Take over from the old gateway: from now on this box has its addresses, networks and internet connection."""
        self.s.update(takeover="active", test=None)
        self.save()
        self.remove("unifi.json")
        try:
            check.test_wifi(False)
        except (OSError, apply.subprocess.SubprocessError) as exc:
            LOG.warning("the test Wi-Fi: %s", exc)
        self.reload()
        self.error = None
        self.hello_until = time.monotonic() + 600
        LOG.info("took over the settings of %s", self.plan["from"]["name"] or "the old gateway")

    def back(self):
        self.s["takeover"] = "ready"
        self.save()
        self.reload()
        check.wifi_over()
        LOG.info("back to the start settings; those of the old gateway are kept")

    def hello(self):
        """Tells everybody in the networks which device has the gateway's address now; else they keep sending to the old one for minutes."""
        if time.monotonic() > self.hello_until:
            return
        for dev, net, _ in self.applier.extras.get("lan", []):
            try:
                mac = bytes.fromhex(stats.read("/sys/class/net/%s/address" % dev).replace(":", ""))
                with socket.socket(socket.AF_PACKET, socket.SOCK_RAW) as s:
                    s.bind((dev, 0))
                    for op in (1, 2):
                        s.send(b"\xff" * 6 + mac + struct.pack("!HHHBBH", 0x806, 1, 0x800, 6, 4, op) + mac + net.ip.packed
                               + (b"\0" * 6 if op == 1 else mac) + net.ip.packed)
            except (OSError, ValueError):
                pass

    def provision(self, raw, version):
        cfg = json.loads(raw) if isinstance(raw, str) else raw
        if version == self.s.get("refused"):
            return
        w = self.stats.wan()
        host = urllib.parse.urlsplit(self.s["inform_url"]).hostname or ""
        try:
            nets = [n for _, n, _ in apply.build(cfg, self.ports)[2]["lan"]]
            clash = overlap(w["ip"], w["mask"], nets) if w["ip"] else None
            if clash and re.match(r"^[\d.]+$", host) and ipaddress.ip_address(host) in clash.network:
                # UniFi is reached through the internet port, and these settings would put its network on the other side
                self.error = ("UniFi sent settings with the network %s, but that is the network that the internet port is in now. This box does the work of your present "
                              "gateway only when it has its place: connect the internet port to the modem and LAN 1 to your network. Only trying it, in a site of its own? "
                              "Give the network of that site another address in UniFi, for example 10.88.0.1/24." % clash.network)
                if version != self.s.get("clash"):
                    LOG.error("%s", self.error)
                    self.s["clash"] = version
                return
            self.notes = self.applier.apply(cfg, self.ports)
        except ValueError as exc:
            LOG.error("settings %s from UniFi are not used: %s", version, exc)
            self.error = str(exc)
            self.s["refused"] = version
            self.save()
            return
        for n in self.notes:
            LOG.warning("%s", n)
        self.pending = (time.monotonic() + CONFIRM, cfg, version)

    def confirm(self):
        """The controller answered after a change: keep it."""
        if self.pending:
            _, cfg, version = self.pending
            self.pending = None
            self.applier.confirm()
            self.write("unifi.json", cfg)
            self.s.update(cfgversion=version, refused="")
            if self.s["takeover"] == "active":
                self.s["takeover"] = "done"
            self.error = None
            self.save()
            LOG.info("settings %s from UniFi are in use", version)

    def check_pending(self):
        now = time.monotonic()
        if self.pending and now > self.pending[0]:
            version, self.pending = self.pending[2], None
            self.error = "After settings %s the controller could not be reached any more; the former settings are back." % version
            LOG.error("%s", self.error)
            self.s["refused"] = version
            self.save()
            self.applier.rollback()
            self.contact = "undid the last change"
        if self.trial and now > self.trial[0]:
            self.s["start"], self.trial = self.trial[1], None
            self.save()
            self.error = "Nobody opened this page again after the last change of the start settings, so the former ones are back."
            LOG.error("%s", self.error)
            self.reload()

    # -- talking to UniFi -----------------------------------------------------------------------------------------
    def elsewhere(self):
        """The address where the access point half has found the controller; it does the searching for both."""
        try:
            with open(UOW) as f:
                return json.load(f).get("inform_url") or ""
        except (OSError, ValueError):
            return ""

    def message(self):
        ports, extras = self.ports, self.applier.extras
        mac = ports["macs"]["lan"]          # what the switches in the network hear from this box, so UniFi draws them behind the gateway
        lan = extras["lan"][0][1]
        ident = dict(ports["model"], mac=mac, serial=mac.replace(":", "").upper(), version=self.s.get("firmware") or FIRMWARE,
                     hostname=os.uname().nodename, inform_url=self.s["inform_url"])
        host = urllib.parse.urlsplit(self.s["inform_url"]).hostname
        try:
            ident["inform_ip"] = socket.gethostbyname(host)
        except OSError:
            pass
        if self.adopted:
            return mac, stats.inform(self.stats, self.s, ports, extras, ident)
        # UniFi adopts over SSH when a device reports the address it calls from, and over inform when it does not.
        # This box has no Ubiquiti login, so until it is adopted it reports the network's address instead.
        return mac, dict(ident, state=0, default=True, ip=str(lan.network.network_address), uptime=self.stats.uptime(),
                         hostname="UBNT", netmask=str(lan.netmask))

    def cycle(self):
        now = time.time()
        if now - self.ping_t > 15:
            self.ping_t = now
            self.stats.ping()
        if now - self.ddns_t > 60:
            self.ddns_t = now
            self.ddns()
        self.check_pending()
        self.hello()
        silent = time.monotonic() - self.answered > SILENT
        other = self.elsewhere()
        if other and other != self.s["inform_url"] and (not self.adopted or silent or not self.s["inform_url"]):
            LOG.info("the controller is at %s", other)
            self.s["inform_url"], self.answered = other, time.monotonic()
            self.save()
        if not self.s["inform_url"]:
            return self.say("looking for the UniFi controller")
        mac, msg = self.message()
        try:
            code, raw = inform.post(self.s["inform_url"], inform.encode(msg, mac, self.s["key"]), timeout=15)
            if code == 404 and not self.adopted:
                self.answered = time.monotonic()
                return self.say("waiting: press Adopt in UniFi")
            if code != 200:
                return self.say("the controller answers %d%s" % (code, ". Was this gateway removed from UniFi? Then press Forget UniFi" if code in (400, 404) else ""))
            answer = inform.decode(raw, self.s["key"], mac)
        except inform.InformError as exc:
            return self.say("answer not usable: %s" % exc)
        except OSError as exc:
            return self.say("no contact with %s: %s" % (host_of(self.s["inform_url"]), re.sub(r"^(<urlopen error )?\[Errno -?\d+\] |>$", "", str(exc)).lower()))
        self.answered = time.monotonic()
        self.say("connected" if self.adopted else "being adopted")
        self.confirm()
        self.handle(answer)

    def say(self, text):
        if text != self.contact:
            LOG.info("controller: %s", text)
            self.contact = text

    def handle(self, a):
        kind = a.get("_type")
        if kind == "noop":
            self.interval = min(60, max(5, int(a.get("interval") or 10)))
        elif kind == "setparam":
            m = dict(x.split("=", 1) for x in (a.get("mgmt_cfg") or "").splitlines() if "=" in x)
            key = m.get("authkey")
            if key and inform.valid_key(key) and key != self.s["key"]:
                if not self.adopted:
                    LOG.info("adopted by UniFi")
                    if self.s.get("test"):
                        self.job(self.test, False)
                self.s["key"] = key
                self.save()
            if a.get("system_cfg") and self.adopted:
                self.provision(a["system_cfg"], m.get("cfgversion") or a.get("cfgversion") or "?")
            self.interval = 1
        elif kind == "reboot":
            LOG.info("restarting, as asked in UniFi")
            self.stop.set()
            apply.run(["reboot"])
        elif kind == "setdefault":
            self.forget()
        elif kind == "upgrade":
            v = re.search(r"\d+\.\d+\.\d+[.+]\d+", "%s %s" % (a.get("version"), a.get("url")))
            if v:       # the image of this box comes by its other half, the access point; UniFi is content when the version it asked for is reported
                self.s["firmware"] = v.group(0).replace("+", ".")
                self.save()
                LOG.info("UniFi offered firmware %s for the gateway: reported as installed, nothing was changed", self.s["firmware"])
        elif kind == "cmd":
            c = a.get("cmd")
            if c in ("set-locate", "unset-locate", "locate"):
                self.locate(c != "unset-locate")
            elif c in ("authorize-guest", "unauthorize-guest"):         # comes again and again; there is no guest portal here
                LOG.debug("%s", c)
            elif c not in ("block-sta", "unblock-sta", "kick-sta"):     # blocking arrives as firewall rules
                LOG.info("UniFi asked for '%s', which this gateway cannot do", c)

    def forget(self):
        """Removed from UniFi: keep routing with the present settings, and wait to be adopted again."""
        LOG.info("no longer managed by UniFi; the present settings stay in use")
        self.s.update(key=inform.DEFAULT_KEY, cfgversion="?", refused="")
        self.locate(False)
        self.save()

    def locate(self, on):
        """uow has the light; it looks for this file."""
        self.s["locating"] = on
        try:
            if on:
                open("/var/run/gateway-locate", "w").close()
            else:
                os.unlink("/var/run/gateway-locate")
        except OSError:
            pass

    # -- dynamic DNS ----------------------------------------------------------------------------------------------
    def ddns(self):
        clients = self.applier.extras.get("ddns") or []
        ip = self.stats.wan()["ip"] if clients else ""
        for c in clients:
            k = json.dumps(c, sort_keys=True)
            last = self.ddns_last.get(k, ("", 0))
            if not ip or last[0] == ip or time.time() < last[1]:
                continue
            try:
                q = lambda v: urllib.parse.quote(str(v or ""), safe="")
                path = c.get("serverPath") or "/nic/update?hostname=%h&myip=%i"
                for a, b in (("%h", q(c.get("hostname"))), ("%i", ip), ("%u", q(c.get("username"))), ("%p", q(c.get("password")))):
                    path = path.replace(a, b)
                r = urllib.request.Request("https://%s/%s" % (c["server"], path.lstrip("/")), headers={"User-Agent": "project-unified/1"})
                if c.get("username"):
                    login = "%s:%s" % (c["username"], c.get("password") or "")
                    r.add_header("Authorization", "Basic " + base64.b64encode(login.encode()).decode())
                with urllib.request.urlopen(r, timeout=15, context=ssl.create_default_context()) as f:
                    answer = f.read(200).decode("latin-1").strip()
                bad = re.match(r"(?i)^(badauth|nohost|notfqdn|abuse|badagent|!donator|911|ko)\b", answer)
                LOG.info("dynamic DNS %s: %s", c.get("hostname"), answer[:60])
                self.ddns_last[k] = (last[0], time.time() + 3600) if bad else (ip, 0)
            except (OSError, ValueError, KeyError) as exc:
                LOG.warning("dynamic DNS %s failed: %s", c.get("hostname"), exc)
                self.ddns_last[k] = (last[0], time.time() + 600)

    # -- the page -------------------------------------------------------------------------------------------------
    def job(self, f, *a):
        """Done by the main loop, one after the other, so that two changes never cross."""
        self.jobs.append((f, a))
        self.wake.set()

    def test(self, on):
        self.s["test"] = {"ssid": "MR8300-test", "key": "%s-%s" % (secrets.token_hex(2), secrets.token_hex(2))} if on else None
        self.save()
        self.check.heard = {}
        if not self.read_json("unifi.json"):
            self.reload()
        t = self.s["test"] or {}
        check.test_wifi(on, t.get("ssid", ""), t.get("key", ""))

    def set_start(self, new):
        self.trial = (time.monotonic() + TRIAL, self.s.get("start") or {})
        self.s["start"] = new
        self.save()
        self.reload()

    def start_over(self):
        """Forget UniFi's settings too."""
        self.s.update(key=inform.DEFAULT_KEY, cfgversion="?", refused="", takeover="ready" if self.plan else "")
        self.save()
        self.remove("unifi.json")
        self.reload()
        check.wifi_over()

    def do(self, a):
        """What a button on the page does. Returns something for the page; raises takeover.Refused with a sentence."""
        what, free = a.get("do"), "This box is managed by UniFi. Remove it there first."
        if what == "test":
            if a.get("on") and self.stage not in ("start", "ready"):
                raise takeover.Refused("The test is for a box that does not do real work yet.")
            self.job(self.test, bool(a.get("on")))
        elif what == "listen":
            self.job(self.check.scan)
        elif what == "read":
            if self.adopted:
                raise takeover.Refused(free)
            if self.s["takeover"] == "active":
                raise takeover.Refused("This box has taken over already.")
            for k in ("address", "user", "password"):
                if not a.get(k):
                    raise takeover.Refused("Fill in the address of the controller, and the name and password of an administrator.")
            p = takeover.read(a["address"], a["user"], a["password"], str(a.get("code") or ""), a.get("site") or "")
            if "sites" in p:
                return p
            apply.build(setup.config(dict(p, pppoe_user=p.get("pppoe_user") or "x", pppoe_password=p.get("pppoe_password") or "x"), self.ports), self.ports)
            self.keep(p)
            LOG.info("read the settings of %s from %s", p["from"]["name"] or "the site", p["from"]["controller"])
        elif what == "plan":
            if not self.plan or self.stage != "ready":
                raise takeover.Refused("There are no settings to change.")
            p = dict(self.plan)
            if a.get("pppoe_password"):
                p.update(pppoe_user=a.get("pppoe_user") or p.get("pppoe_user"), pppoe_password=a["pppoe_password"], missing=[])
            if "clone" in a:
                self.s["clone"] = bool(a["clone"])
                self.save()
            self.keep(p)
        elif what == "drop":
            if self.stage in ("armed", "active", "left"):
                raise takeover.Refused("These settings are in use. Go back to the start settings first.")
            self.plan = None
            self.s["takeover"] = ""
            self.save()
            self.remove("takeover.json")
        elif what in ("arm", "switch"):
            if self.adopted:
                raise takeover.Refused(free)
            if self.stage == "left":
                raise takeover.Refused("It still has the settings of UniFi. Go back to the start settings first.")
            if not self.plan:
                raise takeover.Refused("Read the settings of the old gateway first.")
            if self.plan.get("missing"):
                raise takeover.Refused("Fill in the user name and password of your internet provider first; this account could not read them.")
            if what == "switch":
                self.job(self.switch)
            else:
                self.s["takeover"] = "armed" if a.get("on", True) else "ready"
                self.links["wan"] = stats.read("/sys/class/net/%s/carrier" % self.ports["wan"], "0")
                self.save()
                LOG.info("ready to take over: when the cable leaves the internet port" if a.get("on", True) else "not ready to take over any more")
                self.wake.set()
        elif what == "back":
            if self.adopted:
                raise takeover.Refused(free)
            self.job(self.start_over if self.stage == "left" else self.back)
        elif what == "start":
            if self.stage not in ("start", "ready"):
                raise takeover.Refused("These settings are not in use now.")
            try:
                new = setup.wan_check(a.get("settings") or {})
                w = self.stats.wan()
                lan = ipaddress.ip_interface(new.get("lan_ip") or self.ports["lan_ip"])
                if w["ip"] and new["wan"] == "dhcp" and overlap(w["ip"], w["mask"], [lan]):
                    raise ValueError("The internet port is in the network %s. Your own network must have other addresses." % ipaddress.ip_interface("%s/%d" % (w["ip"], w["mask"])).network)
            except ValueError as exc:
                raise takeover.Refused(str(exc))
            self.job(self.set_start, new)
        elif what == "retry":
            self.s.update(refused="", clash="")
            self.error = None
            self.wake.set()
        elif what == "forget":
            self.job(self.forget)
        elif what == "over":
            self.job(self.start_over)
        elif what == "renew":
            self.job(apply.run, ["ifup", "wan"])
        else:
            raise takeover.Refused("Unknown button")
        return {"ok": True}

    def keep(self, p):
        self.write("takeover.json", p)
        self.plan = p
        if self.s["takeover"] in ("", "done"):
            self.s["takeover"] = "ready"
            self.save()

    def status(self):
        """Everything that the page shows of this half."""
        if self.trial and time.monotonic() - (self.trial[0] - TRIAL) > 4:
            self.trial = None           # the page was opened again: the change is good
        p, x, w = self.ports, self.applier.extras, self.stats.wan()
        nets = x.get("networks") or []
        lans = [n for _, n, _ in x.get("lan") or []]
        clients = self.stats.hosts(x.get("lan") or [], self.stats.leases())
        self.stats.behind()
        clash = overlap(w["ip"], w["mask"], lans) if w["ip"] else None
        ports = []
        for u, v in sorted((x.get("ports") or {}).items()):
            c = self.stats.port(v["dev"])
            ports.append(dict(v, id=u, label=p["labels"][u], up=c["up"], speed=c["speed"], rx=c["rx_bytes"], tx=c["tx_bytes"],
                              clients=len([1 for k in clients if self.stats.at.get(k["mac"]) == v["dev"]])))
        ms, good = self.stats.latency()
        ip = self.elsewhere() or self.s["inform_url"]
        return {"stage": self.stage, "adopted": self.adopted, "contact": self.contact, "controller": host_of(ip), "cfgversion": self.s["cfgversion"],
                "error": self.error, "notes": self.notes, "pending": bool(self.pending), "trial": bool(self.trial), "doing": self.doing,
                "clash": str(clash.network) if clash else "", "mac": p["macs"]["lan"], "model": p["model"]["model_display"],
                "wan": dict(w, port=p["wan"], link=p["wan"] in self.stats.prev and stats.read("/sys/class/net/%s/carrier" % p["wan"]) == "1", latency=ms, good=good,
                            kind="pppoe" if x.get("wan") == "wanppp" else "", mac=stats.read("/sys/class/net/%s/address" % p["wan"])),
                "ports": ports, "networks": [dict(n, clients=len([1 for k in clients if k["vlan"] == n["vlan"]])) for n in nets],
                "clients": [dict({k: c.get(k) for k in ("mac", "ip", "vlan", "hostname", "age", "rx_bytes", "tx_bytes")},
                                 port=self.stats.at.get(c["mac"], ""), air=c["mac"] in self.stats.air) for c in clients],
                "start": {k: v for k, v in (self.s.get("start") or {}).items() if k != "pppoe_password"}, "lan_ip": str(lans[0]) if lans else "",
                "test": self.s.get("test"), "checks": self.check.results(p, x, self.stats, self.s.get("test"), "" if "no contact" in self.contact else host_of(ip)) if self.stage in ("start", "ready") and not self.read_json("unifi.json") else None,
                "own_settings": bool(self.read_json("unifi.json")), "plan": takeover.public(self.plan), "clone": self.s.get("clone"), "log": list(self.recent.lines)}

    # -- life -----------------------------------------------------------------------------------------------------
    def work(self):
        while self.jobs:
            f, a = self.jobs.popleft()
            self.doing = getattr(f, "__name__", "work")
            try:
                f(*a)
            except Exception as exc:
                LOG.exception("that did not work")
                self.error = "That did not work: %s" % exc
            self.doing = ""

    def pause(self, seconds):
        """Waits, but notices at once what a person does: a button, or a cable."""
        end = time.monotonic() + seconds
        while not self.stop.is_set() and not self.jobs and time.monotonic() < end:
            self.check.watch(self.ports_static)
            if self.s["takeover"] == "armed":
                now = stats.read("/sys/class/net/%s/carrier" % self.ports_static["wan"], "0")
                if self.links.get("wan") == "1" and now != "1":
                    LOG.info("the cable left the internet port: taking over")
                    self.job(self.switch)
                self.links["wan"] = now
            if self.hello_until > time.monotonic():
                up = [d for d in self.ports_static["names"].values() if stats.read("/sys/class/net/%s/carrier" % d) == "1"]
                if [d for d in up if d not in self.links.get("up", [])]:
                    self.hello()
                self.links["up"] = up
            self.wake.wait(0.5)
            self.wake.clear()

    def run(self):
        self.ports_static = self.ports
        self.start()
        while not self.stop.is_set():
            self.interval = 10
            self.work()
            try:
                if self.s["takeover"] != "armed":       # else UniFi can wait: the cable is what counts now
                    self.cycle()
            except Exception:
                LOG.exception("this round failed")
            self.pause(min(self.interval, 3) if self.hello_until > time.monotonic() else self.interval)


def host_of(url):
    return urllib.parse.urlsplit(url).hostname or "" if url else ""


def main():
    LOG.setLevel(logging.INFO)
    h = logging.StreamHandler()          # procd passes this on to logread
    LOG.addHandler(h)
    a = Agent()
    LOG.addHandler(a.recent)
    signal.signal(signal.SIGTERM, lambda *_: a.stop.set())
    import web
    web.serve(a)
    a.run()


if __name__ == "__main__":
    main()
