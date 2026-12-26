"""The agent: reads the Catalyst, reports it to UniFi as a PoE switch, and makes it run the controller's config.

One loop does everything that touches the switch; the dashboard (web.py) only queues work for it. The protocol rules
(adoption over inform, when a cfgversion may be reported, replay protection) follow dragoman's notes (NOTICE).
"""
from __future__ import print_function

import collections
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time
import traceback

import find
import inform
import ios
import ports as extra
import translate
import update
from inform import urlsplit
from ios import is_ip

VERSION = "1.2.0"
# UniFi shows its Update button when the version it knows differs from the reported one and is not older than the required
# one (com.ubnt.data, UniFi Network 10.6). So the agent reports its own version, after a 99 that no switch of Ubiquiti has,
# and requires what no version is, until there is a new version of the agent.
FIRMWARE, REQUIRES_ANY, REQUIRES_NONE = "99." + VERSION, "4.3.22", "99.99.99"
# Ubiquiti's models with as many ports as a 3650, from UniFi's public device database: model -> (name, sysid)
MODELS = {"US48PRO": ("USW-Pro-48-PoE", 0xEB67), "US48PRO2": ("USW-Pro-48", 0xEB68), "US24PRO": ("USW-Pro-24-PoE", 0xEB36),
          "US24PRO2": ("USW-Pro-24", 0xEB37), "USPH24P": ("USW-Pro-HD-24-PoE", 0xED72), "USPH24": ("USW-Pro-HD-24", 0xED73)}
MOST = 52                     # ports that UniFi draws on one switch
# what a port can do, in UniFi's bits: 1 Gbps copper; SFP+; multigigabit copper (0.1 to 10); QSFP+ (40, or 10 with an adapter)
GE_CAPS, SFP_CAPS, FAST_CAPS, QSFP_CAPS = 1048623, 1048928, 1049064, 1065216
STALE_MAX = 90                # seconds of failed reads after which the agent goes silent, like a dead switch
SLOW, DRIFT, SEARCH, SILENT = 60, 300, 300, 180
DEFAULTS = {"inform_url": "", "report_ip": "", "mac": "", "ports": "", "uplink": "", "protected": [], "auto": True, "apply": False,
            "save": False, "allow_restart": False, "web_port": 8880, "web_password": "", "update": "offer", "update_url": ""}
NO_KEY_STATE = {"authkey": inform.DEFAULT_KEY, "adopted": False, "cfgversion": "?", "last_answer": None, "shown": ""}


def fitting(model, ports):
    """The one of Ubiquiti's models with as many ports and slots, and with PoE only when the switch has it."""
    copper = len([p for p in ports if ios.port_key(p)[1] == 0])
    poe = not re.search(r"-(24|48)T", model or "")
    if copper > 24:
        return "US48PRO" if poe else "US48PRO2"
    if len(ports) - copper <= 2:
        return "US24PRO" if poe else "US24PRO2"
    return "USPH24P" if poe else "USPH24"


def url_problem(url, literal=False):
    """Why an inform URL cannot be used, or None. The controller's own must carry an IP address (`literal`)."""
    try:
        u = urlsplit(str(url))
        port = u.port
    except (ValueError, UnicodeError):
        return "not a URL"
    if u.scheme not in ("http", "https") or not u.hostname or re.search(r"[^\x21-\x7e]", str(url)) or len(url) > 2048:
        return "must look like http://192.168.1.10:8080/inform"
    if u.username or u.password or u.query or u.fragment or port == 0:
        return "must not carry a login, query or port 0"
    if u.scheme == "https" and not hasattr(inform.httplib, "HTTPSConnection"):
        return "must start with http://, this Python has no SSL"
    if literal:
        try:
            socket.inet_aton(u.hostname)
        except (socket.error, OSError):
            return "host is not an IP address"
    return None


def hash_password(password, salt=None):
    salt = salt or "".join("%02x" % b for b in bytearray(os.urandom(12)))
    d = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("ascii"), 20000)
    return salt + "$" + "".join("%02x" % b for b in bytearray(d))


def check_password(password, stored):
    if "$" not in (stored or ""):
        return False
    a, b = bytearray(hash_password(password, stored.split("$")[0]).encode()), bytearray(stored.encode())
    bad = len(a) ^ len(b)
    for x, y in zip(a, b):
        bad |= x ^ y
    return bad == 0


class Store(object):
    """config.json and state.json, written only when they change (flash wears) and never left half-written."""

    def __init__(self, folder):
        self.folder, self.text = folder, {}
        if not os.path.isdir(folder):
            os.makedirs(folder, 0o700)

    def load(self, name, default):
        try:
            with open(os.path.join(self.folder, name)) as fh:
                self.text[name] = fh.read()
            data = json.loads(self.text[name])
        except (IOError, OSError):
            data = {}
        except ValueError:
            # Not started afresh: that would drop the adoption key or the "apply" choice without a word.
            raise SystemExit("%s/%s is damaged; repair or delete it" % (self.folder, name))
        out = json.loads(json.dumps(default))
        out.update(data)
        return out

    def save(self, name, data):
        text = json.dumps(data, indent=1, sort_keys=True)
        if self.text.get(name) == text:
            return
        path = os.path.join(self.folder, name)
        fd = os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
        os.rename(path + ".tmp", path)
        self.text[name] = text


class Agent(object):
    def __init__(self, switch, folder, sleep=time.sleep):
        self.ios, self.store, self.sleep = switch, Store(folder), sleep
        self.cfg = self.store.load("config.json", DEFAULTS)
        self.state = self.store.load("state.json", dict(NO_KEY_STATE, system_cfg="", blocked=[], own={}, inform_url="", controller=["", ""]))
        self.log_lines, self.lock = collections.deque(maxlen=300), threading.RLock()
        self.jobs, self.wake = collections.deque(), threading.Event()
        self.ports, self.info, self.rows, self.view, self.other = [], {}, [], [], {}
        self.slow, self.slow_t, self.read_ok, self.read_error = {}, 0, 0, "not read yet"
        self.learned, self.links, self.zero, self.last_bytes = {}, {}, {}, {}
        self.poe_budget, self.poe, self.guarded = 0.0, {}, set()
        self.pending, self.steps, self.notes, self.drift_t, self.sync_error = None, [], [], 0, None
        self.synced_t, self.stuck, self.search_t, self.search, self.found, self.said = None, None, 0, None, [], ""
        self.known_t, self.heard = 0, time.time()
        self.contact, self.last_ok, self.rejected, self.locating, self.interval = "not started", None, 0, False, 10
        self.boot, self.updater = time.time(), update.Updater(self, VERSION)

    # --- small things ------------------------------------------------------------------------------------------
    def log(self, text, *args):
        line = text % args if args else text
        with self.lock:
            self.log_lines.append((int(time.time()), line))
        print(time.strftime("%Y-%m-%d %H:%M:%S"), line)
        sys.stdout.flush()

    def save(self):
        with self.lock:
            self.store.save("config.json", self.cfg)
            self.store.save("state.json", self.state)

    def queue(self, name, *args):
        self.jobs.append((name, args))
        self.wake.set()

    @property
    def inform_url(self):
        return self.state["inform_url"] or self.cfg["inform_url"]

    # --- reading the switch --------------------------------------------------------------------------------------
    def discover(self):
        """Ports, model and identity; run at start and after the port list changes."""
        v = ios.parse_version(self.ios.show("show version"))
        ports = ios.expand_ports(self.cfg["ports"]) if self.cfg["ports"] else \
            ios.parse_status_ports(self.ios.show("show interfaces status"))
        if not self.cfg["ports"] and ports:   # a stack: the first member only, unless `ports` says otherwise
            first = ios.port_key(ports[0])[0]
            ports = [p for p in ports if ios.port_key(p)[0] == first]
        if not ports:
            raise ios.IosError("no switch ports found")
        ports, other, rest = ios.one_each(ports, MOST)      # poll() finds out which name of a slot is in use
        if rest:
            self.log("UniFi draws at most %d ports: %s are left out (other ones: the setting `ports`)", MOST, ", ".join(rest))
        if not self.cfg["mac"]:
            # A Ubiquiti prefix (UniFi Protect refuses others) and three bytes that stay with this switch.
            seed = v["serial"] or v["mac"]
            if not seed:
                raise ios.IosError("no serial number in show version")
            h = hashlib.sha1(seed.encode("ascii")).hexdigest()
            self.cfg["mac"] = "74:83:c2:%s:%s:%s" % (h[:2], h[2:4], h[4:6])
        with self.lock:
            self.info, self.ports, self.other = v, ports, other
        self.save()
        self.log("%s, IOS-XE %s, %d ports, shown in UniFi as %s (%s)", v["model"] or "Catalyst", v["version"], len(ports),
                 self.model()[1], self.cfg["mac"])

    def model(self):
        """(model, name, sysid) for UniFi. An adopted switch stays what it was adopted as (before 1.2.0 there were only two)."""
        k = fitting(self.info.get("model"), self.ports)
        if self.state["adopted"]:
            k = self.state.get("shown") or {"US4": "US48PRO"}.get(k[:3], "USPH24P")
        return (k,) + MODELS[k]

    def settle_slots(self, ifs):
        """Take the name of an SFP+ slot that has the module now."""
        for i, p in enumerate(self.ports):
            q = self.other.get(p)
            if q and q not in self.ports and ios.filled(ifs.get(q)) > ios.filled(ifs.get(p)):
                self.log("port %d is %s now, with the module that is in it", i + 1, q)
                with self.lock:
                    self.ports = self.ports[:i] + [q] + self.ports[i + 1:]
        live = dict((p, q) for p, q in self.other.items() if q in self.ports)
        self.cfg["uplink"] = live.get(self.cfg["uplink"], self.cfg["uplink"])
        self.cfg["protected"] = [live.get(p, p) for p in self.cfg["protected"]]

    def _try(self, cmd, parse, key):
        """A part of the slow read; a command this IOS lacks, or one that fails, keeps the part's last reading."""
        try:
            self.slow[key] = parse(self.ios.show(cmd))
        except ios.IosError as exc:
            if key not in self.slow:
                self.slow[key] = None
                self.log("not reported: %s", exc)

    def poll(self):
        """Read the switch and build the port table. Raises IosError when the main read fails."""
        if not self.ports:
            self.discover()
        ifs = ios.parse_interfaces(self.ios.show("show interfaces"))
        if not any(p in ifs for p in self.ports):
            raise ios.IosError("show interfaces lists none of the ports")
        self.settle_slots(ifs)
        macs = ios.parse_macs(self.ios.show("show mac address-table dynamic"))
        try:
            inline = self.ios.show("show power inline")
        except ios.IosError:
            inline = ""     # a 3650 without PoE
        police = ""
        if inline:
            try:
                police = self.ios.show("show power inline police")
            except ios.IosError:
                pass
        budget, poe = ios.parse_poe(inline, police)
        now = time.time()
        if now - self.slow_t >= SLOW:
            self.slow_t = now
            for cmd, parse, key in (("show spanning-tree", ios.parse_stp, "stp"),
                                    ("show lldp neighbors detail", ios.parse_lldp, "lldp"),
                                    ("show interfaces status err-disabled", ios.parse_errdisabled, "errdis"),
                                    ("show etherchannel summary", ios.parse_channels, "channels"),
                                    ("show authentication sessions", ios.parse_sessions, "sessions"),
                                    ("show env all", ios.parse_env, "env"),
                                    ("show processes cpu | include CPU utilization", ios.parse_cpu, "cpu"),
                                    ("show processes memory | include Processor", ios.parse_memory, "mem"),
                                    ("show version", ios.parse_version, "version")):
                self._try(cmd, parse, key)
        rows, view = self._table(ifs, macs, poe, now)
        with self.lock:
            self.poe_budget, self.poe, self.rows, self.view, self.ifs = budget, poe, rows, view, ifs
            self.read_ok, self.read_error = now, None
        if self.cfg["auto"]:
            self.choose_ports(ifs, macs)

    def choose_ports(self, ifs, macs):
        """Set the uplink and protect the management cable's port, until someone chooses in the dashboard.

        A port that knows Gi0/0's address and hardly anything else has the cable from Gi0/0 in it. The uplink is the
        busiest other port behind which a neighbour of Gi0/0 (its router, the controller) lives."""
        own = (ifs.get("Gi0/0") or {}).get("mac")
        seen = dict((p, set(m for m, _ in rows)) for p, rows in macs.items() if p in self.ports)
        new = {}
        cable = [p for p in seen if own in seen[p] and len(seen[p]) <= 2]
        if cable and not self.cfg["protected"]:
            new["protected"] = cable[:1]
        if not self.cfg["uplink"]:
            try:
                near = ios.parse_arp(self.ios.show("show ip arp vrf Mgmt-vrf")) - set([own])
            except ios.IosError:
                near = set()
            ways = [p for p in seen if seen[p] & near and p not in cable]
            if ways:
                new["uplink"] = max(ways, key=lambda p: len(seen[p]))
        if new:
            with self.lock:
                self.cfg.update(new)
            self.save()
            self.log("chosen by itself: %s (change it on the switch's page if this is wrong)", ", ".join(
                "%s %s" % ("uplink" if k == "uplink" else "protected port", v if k == "uplink" else v[0]) for k, v in sorted(new.items())))

    # --- finding the controller: when nobody set an inform URL ---------------------------------------------------------
    def networks(self):
        """[(address, bits)] to look for the controller in: those of the management port and of Guest Shell."""
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect(("192.0.2.1", 9))      # sends nothing; tells which address would be used
            own = s.getsockname()[0]
        except (socket.error, OSError):
            own = None
        finally:
            s.close()
        port = getattr(self, "ifs", {}).get("Gi0/0") or {}
        nets = [(port["ip"], port["bits"])] if port.get("ip") and port.get("bits") else []
        if own and not any(own in find.hosts(ip, bits) or own == ip for ip, bits in nets):
            nets.append((own, 24))          # its mask is not known
        return nets

    def find_controller(self):
        """Until the switch is adopted, every controller found hears of it, in turn, so that each lists it. Afterwards the
        one that adopted it is looked for, and no other, when it has been silent: it may have got another address."""
        adopted, now = self.state["adopted"], time.time()
        if self.search and not self.search.is_alive():
            self.search, found = None, self.search.found
            urls = [u for u, _ in found]
            if adopted:
                if urls and urls[0] != self.inform_url:
                    self.log("the UniFi controller moved: %s", urls[0])
                    self.state["inform_url"] = urls[0]
                    self.save()
            else:
                self.found = urls
                if urls and self.state["inform_url"] not in urls:
                    self.state["inform_url"] = urls[0]
                    self.save()
                said = "found the UniFi controller: %s" % ", ".join(urls) if urls else "no UniFi controller found yet; its address can be given on the switch's page"
                if said != self.said:
                    self.log("%s", said)
                self.said = said
        if not adopted and len(self.found) > 1:
            self.found.append(self.found.pop(0))
            self.state["inform_url"] = self.found[0]
        want = self.state["controller"][1] if adopted else None
        if self.search or now - self.search_t < SEARCH or adopted and (not want or now - self.heard < SILENT):
            return
        self.search_t = now
        nets = self.networks()

        def look():
            search.found = find.controllers(nets, want)
        search = threading.Thread(target=look)
        search.found, search.daemon = [], True
        self.search = search
        search.start()

    def know_controller(self):
        """Remembers which controller adopted the switch."""
        self.heard = time.time()
        if self.state["adopted"] and self.state["controller"][0] != self.inform_url and self.heard - self.known_t > SEARCH:
            self.known_t = self.heard
            u = urlsplit(self.inform_url)
            uuid = find.who(u.hostname) if (u.port or 8080) == 8080 else None
            if uuid:
                self.state["controller"] = [self.inform_url, uuid]
                self.save()

    def _table(self, ifs, macs, poe, now):
        stp, errdis, channels = (self.slow.get(k) or {} for k in ("stp", "errdis", "channels"))
        rows, view, seen, names = [], [], {}, translate.kv(self.state["system_cfg"])
        group = dict((p, g) for g, members in channels.items() for p in members)
        for idx, name in enumerate(self.ports, 1):
            i = ifs.get(name)
            i = i or dict.fromkeys(("up", "enable", "full_duplex", "flow_in", "flow_out"), False)
            count = dict((k, i.get(k, 0)) for k in (
                "rx_bytes", "tx_bytes", "rx_packets", "tx_packets", "rx_broadcast", "tx_broadcast", "rx_multicast",
                "tx_multicast", "rx_errors", "tx_errors", "rx_dropped", "tx_dropped"))
            # Reset Stats is kept here: IOS's own `clear counters` asks a question that nobody can answer in Guest Shell.
            zero = self.zero.get(name)
            if zero:
                if any(count[k] < zero[k] for k in count):
                    del self.zero[name]     # cleared on the switch itself, or it rebooted
                else:
                    count = dict((k, count[k] - zero[k]) for k in count)
            was, downs = self.links.get(name, (i["up"], 0))
            downs += 1 if was and not i["up"] else 0
            self.links[name] = (i["up"], downs)
            prev, rates = self.last_bytes.get(name), (0.0, 0.0)
            if prev and now > prev[0] and count["rx_bytes"] >= prev[1] and count["tx_bytes"] >= prev[2]:
                rates = tuple(round((count[k] - prev[n]) / (now - prev[0]), 3) for n, k in ((1, "rx_bytes"), (2, "tx_bytes")))
            self.last_bytes[name] = (now, count["rx_bytes"], count["tx_bytes"])
            found = list(macs.get(name, []))
            if name in group and name == min(channels[group[name]], key=ios.port_key):
                found += macs.get("Po%d" % group[name], [])     # a channel's clients are shown on its first port
            table = []
            for m, vlan in found:
                seen[(m, vlan, name)] = t = self.learned.get((m, vlan, name), now)
                table.append({"mac": m, "vlan": vlan, "static": False, "age": 0, "uptime": int(now - t)})
            tree = stp.get(name) or {}
            uplink_module = ios.port_key(name)[1] != 0
            ten, fast, wide = name.startswith("Te") and uplink_module, not uplink_module and not name.startswith("Gi"), name.startswith("Fo")
            row = {
                "port_idx": idx, "name": name, "enable": bool(i["enable"]), "up": bool(i["up"]), "is_uplink": False,
                "media": "QSFP28" if wide else "SFP+" if ten else "SFP" if uplink_module else "10GE" if fast else "GE", "speed": i.get("speed", 0),
                "speed_caps": QSFP_CAPS if wide else SFP_CAPS if ten else FAST_CAPS if fast else GE_CAPS, "port_caps": 0, "autoneg": not uplink_module,
                "full_duplex": bool(i["full_duplex"]), "flowctrl_rx": i["flow_in"], "flowctrl_tx": i["flow_out"],
                "jumbo": i.get("mtu", 1500) > 1500, "link_down_count": downs, "anomalies": 0,
                "stp_state": tree.get("state", "forwarding") if i["up"] else "disabled",
                "stp_role": tree.get("role", "designated") if i["up"] else "disabled",
                "stp_pathcost": tree.get("cost", 0) if i["up"] else 0, "stp_edge_port": tree.get("edge", False),
                "stp_state_change_count": [{"change_count": 0, "mst": 0}],
                "mac_table": table, "mac_table_count": len(table), "port_poe": False, "poe_caps": 0,
                "rx_bytes-r": rates[0], "tx_bytes-r": rates[1], "bytes-r": round(sum(rates), 3),
            }
            row.update(count)
            row.update(self.dot1x_state(idx, name, names))
            dropped, errors = count["rx_dropped"] + count["tx_dropped"], count["rx_errors"] + count["tx_errors"]
            row["satisfaction"] = 100 - (10 if dropped else 0) - (15 if errors else 0)
            row["satisfaction_reason"] = (1 if dropped else 0) | (2 if errors else 0)
            if uplink_module:
                row["sfp_found"] = bool(i.get("media")) and "not present" not in i["media"].lower()
            cause = {"bpduguard": 2, "loopback": 1}.get(errdis.get(name))
            if cause:
                row.update({"error_disabled": True, "error_disabled_reason": cause})
            p = poe.get(name)
            if p:
                # 1 = 802.3af, 2 = 802.3at. UPOE is Cisco's own 60 W, not 802.3bt, so it is not claimed.
                row.update({"port_poe": True, "poe_caps": 3, "poe_enable": p["on"], "poe_good": p["on"],
                            "poe_mode": "off" if p["admin"] in ("off", "never") else "auto",
                            "poe_class": "Class %s" % p["class"] if p["class"] else "Unknown", "poe_power": "%.2f" % p["watts"]})
            rows.append(row)
            view.append({"idx": idx, "name": name, "label": "", "up": row["up"], "enable": row["enable"],
                         "speed": row["speed"], "duplex": row["full_duplex"], "state": errdis.get(name) and "err-disabled"
                         or i.get("state", ""), "stp": row["stp_state"], "rx": rates[0], "tx": rates[1], "poe": p,
                         "macs": [t["mac"] for t in table][:50], "clients": len(table), "cage": uplink_module, "fast": fast,
                         "errors": errors, "dropped": dropped, "lag": group.get(name)})
        self.learned = seen
        for g, members in channels.items():
            idxs = sorted(self.ports.index(m) + 1 for m in members if m in self.ports)
            for n in idxs:
                rows[n - 1].update({"lag_member": True, "lag_idx": g})
                if n != idxs[0]:
                    rows[n - 1]["aggregated_by"] = idxs[0]
            if idxs:
                rows[idxs[0] - 1].update({"aggregate_num_ports": len(idxs), "lacp_state": [
                    {"active": "P" in members[self.ports[n - 1]], "member_port": n, "speed": rows[n - 1]["speed"]}
                    for n in idxs]})
        live = [r for r in rows if r["up"]]
        chosen = [r for r in rows if r["name"] == self.cfg["uplink"]] or \
            ([max(live, key=lambda r: r["mac_table_count"])] if live else [])
        if chosen:
            chosen[0]["is_uplink"] = True
        for v in view:
            v["label"] = names.get("switch.port.%d.name" % v["idx"], "")
            v["uplink"], v["protected"] = rows[v["idx"] - 1]["is_uplink"], v["name"] in self.cfg["protected"]
        return rows, view

    def dot1x_state(self, idx, name, cfg):
        if cfg.get("switch.dot1x.status") != "enabled":
            return {"dot1x_mode": "unknown", "dot1x_status": "disabled"}
        mode = cfg.get("switch.port.%d.dot1x.mode" % idx, "force_authorized")
        if mode == "force_authorized" or name not in self.guarded:     # says open while IOS does not control the port
            return {"dot1x_mode": "force_auth", "dot1x_status": "authorized"}
        inside = mode != "force_unauthorized" and (self.slow.get("sessions") or {}).get(name)
        return {"dot1x_mode": extra.REPORT.get(mode, "auto"), "dot1x_status": "authorized" if inside else "unauthorized"}

    # --- the inform -------------------------------------------------------------------------------------------------
    def addresses(self):
        """(address the informs leave from, address reported to UniFi).

        They must differ. When they match, UniFi adopts by logging in over SSH as ubnt/ubnt, and port 22 on the
        management address is IOS's own; when they differ it adopts over the inform alone."""
        u = urlsplit(self.inform_url)
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect((u.hostname, u.port or 8080))
            source = s.getsockname()[0]
        except (socket.error, OSError):
            source = None
        finally:
            s.close()
        if self.cfg["report_ip"]:
            return source, self.cfg["report_ip"]
        for name, i in sorted(getattr(self, "ifs", {}).items()):
            if i["ip"] and is_ip(i["ip"]) and i["ip"] != source and name != "Gi0/0":
                return source, i["ip"]
        return source, "192.0.2.%d" % (int(self.cfg["mac"][-2:], 16) % 254 + 1)

    def literal_url(self):
        """The inform URL with an IP address in it; the controller answers HTTP 400 to a name."""
        u = urlsplit(self.inform_url)
        try:
            return "%s://%s:%d%s" % (u.scheme, socket.gethostbyname(u.hostname), u.port or (443 if u.scheme == "https" else 8080),
                                     u.path or "/inform")
        except (socket.error, OSError):
            return self.inform_url

    def capabilities(self):
        # Only what translate.py and ports.py do; UniFi offers and sends nothing else. feature_caps: 802.1X 2, isolation 4,
        # storm control 8, LLDP-MED and voice VLAN 16, egress limit 32, STP 64, IGMP snooping 256, MAC filter 512, LACP 8192,
        # jumbo 524288, loop protection 1048576 (also what makes UniFi offer "re-enable port"), advanced IGMP 67108864,
        # and DHCP snooping 128 once an uplink is set.
        features = 2 | 4 | 8 | 16 | 32 | 64 | 256 | 512 | 8192 | 524288 | 1048576 | 67108864 | (128 if self.cfg["uplink"] else 0)
        return {"fw_caps": 0, "fw2_caps": 0, "fw3_caps": 0, "hw_caps": 0, "sys_error_caps": 2, "switch_caps": {
            "feature_caps": features, "feature_caps2": 0, "stp_caps": 3, "storm_control_caps": 1, "vlan_caps": 6,
            "igmp_snoop_caps": 0, "max_mirror_sessions": 1, "max_aggregate_sessions": len(self.ports) // 2}}

    def payload(self):
        cfg, st, now = self.cfg, self.state, time.time()
        model, display, sysid = self.model()
        v = self.slow.get("version") or self.info
        env, mem, ip = self.slow.get("env") or {}, self.slow.get("mem") or (0, 0), self.addresses()[1]
        up = v.get("uptime") or int(now - self.boot)
        uplink = [r for r in self.rows if r["is_uplink"]]
        used = sum(p["watts"] for p in self.poe.values())
        neighbours = [{"chassis_id": n["chassis"].upper(), "is_wired": True, "local_port_idx": self.ports.index(n["port"]) + 1,
                       "local_port_name": "Port %d" % (self.ports.index(n["port"]) + 1), "port_id": n["port_id"],
                       "port_descr": n["port_descr"]} for n in self.slow.get("lldp") or [] if n["port"] in self.ports]
        version = st["cfgversion"]
        body = {
            "mac": cfg["mac"], "serial": cfg["mac"].replace(":", "").upper(), "model": model, "model_display": display,
            "sysid": sysid, "version": FIRMWARE, "required_version": REQUIRES_ANY if self.updater.offered() else REQUIRES_NONE,
            "manufacturer_id": 61, "board_rev": 20,
            "hostname": v.get("hostname") or "catalyst", "ip": ip, "netmask": "255.255.255.0", "inform_url": self.literal_url(),
            "default": not st["adopted"], "state": 2 if st["adopted"] else 1, "discovery_response": False,
            "cfgversion": version, "cfgversion_effective": version, "cfgversion_saved": version,
            "uptime": up, "time": int(now), "time_ms": int(now % 1 * 1000), "inform_min_interval": 15, "uplink": "eth0",
            "isolated": False, "internet": True, "locating": self.locating, "has_speaker": False, "has_eth1": False,
            "has_fan": bool(env.get("fans")), "has_temperature": env.get("temp") is not None,
            "overheating": bool(env.get("hot")), "stp_priority": 32768, "root_switch": cfg["mac"],
            "total_max_power": int(self.poe_budget), "poe_power_used": "%.2f" % used,
            "port_table": self.rows, "lldp_table": neighbours, "mac_table": [],
            "if_table": [{"name": "eth0", "mac": cfg["mac"], "ip": ip, "netmask": "255.255.255.0", "up": True,
                          "full_duplex": True, "num_port": len(self.rows), "speed": uplink and uplink[0]["speed"] or 1000}],
            "sys_stats": {"mem_total": mem[0], "mem_used": mem[1], "mem_buffer": 0},
            "system-stats": {"cpu": "%s" % (self.slow.get("cpu") or 0), "uptime": "%d" % up,
                             "mem": "%.1f" % (100.0 * mem[1] / mem[0] if mem[0] else 0)},
        }
        if env.get("temp") is not None:
            body["general_temperature"] = env["temp"]
        if self.pending:
            body["commit_errors"] = ("cfgversion %s: %s" % (self.pending["version"], self.pending["error"]))[:500]
        body.update(self.capabilities())
        return body

    def inform_once(self):
        """One exchange with the controller; returns the seconds to wait before the next."""
        key = self.state["authkey"]
        try:
            status, raw = inform.post(self.inform_url, inform.encode(self.payload(), self.cfg["mac"], key))
        except (IOError, OSError, socket.error, inform.InformError) as exc:
            self.note_contact("no answer from %s: %s" % (self.inform_url, exc))
            return 15
        if status == 404 and not self.state["adopted"]:
            self.note_contact("waiting: press Adopt in UniFi")
            return 10
        if status != 200:
            self.rejected = self.rejected + 1 if status == 400 and not raw and self.state["adopted"] else 0
            self.note_contact("the controller no longer knows this switch; if you forgot it in UniFi, press Reset adoption"
                              if self.rejected >= 5 else "the controller answered HTTP %d" % status)
            return 10
        self.rejected = 0
        if not raw:
            return 10
        try:
            reply = inform.decode(raw, key, self.cfg["mac"])
        except inform.InformError as exc:
            self.note_contact("answer not readable: %s" % exc)
            return 10
        self.last_ok = time.time()
        self.note_contact("connected" if self.state["adopted"] else "being adopted")
        self.know_controller()
        if self.state["adopted"] and reply.get("_type") != "noop" and self.replayed(reply):
            self.log("an old %r answer was ignored (played back?)", reply.get("_type"))
            return 10
        return self.handle(reply)

    def note_contact(self, text):
        if text != self.contact:
            self.log("controller: %s", text)
        self.contact = text

    def replayed(self, reply):
        """Whether an answer carries no newer clock than the last one, so it is a recording. The mark never runs more
        than five minutes ahead of our own clock."""
        try:
            sent = int(reply["server_time_in_utc"])
        except (KeyError, TypeError, ValueError):
            return self.state["last_answer"] is not None
        if self.state["last_answer"] is not None and sent <= self.state["last_answer"]:
            return True
        self.state["last_answer"] = min(sent, int(time.time() * 1000) + 300000)
        return False

    def handle(self, reply):
        kind = reply.get("_type")
        if kind == "noop":
            try:
                return min(max(int(float(reply.get("interval", 10))), 1), 60)
            except (TypeError, ValueError):
                return 10
        if kind == "setparam":
            return self.setparam(reply)
        self.save()
        if kind == "setdefault":
            self.log("UniFi forgot this switch; its IOS settings stay as they are")
            self.reset_adoption()
            return 5
        if kind == "cmd":
            self.command(reply)
            return 3
        if kind == "reboot":
            self.restart()
            return 10
        if kind == "upgrade":
            try:
                self.updater.start("install")
                self.log("update asked for in UniFi: the newest version of the agent, not UniFi's %s", reply.get("version"))
            except self.updater.Problem as exc:
                self.log("update asked for in UniFi: %s", exc)
            return 5
        self.log("answer of type %r ignored", kind)
        return 10

    def setparam(self, reply):
        st = self.state
        mgmt = translate.kv(reply.get("mgmt_cfg") if isinstance(reply.get("mgmt_cfg"), type(u"")) else "")
        version = str(reply.get("cfgversion") or mgmt.get("cfgversion") or "")
        url = mgmt.get("mgmt.servers.1.url") or mgmt.get("servers.1.url")
        if url and url != self.inform_url and not url_problem(url, literal=True):
            st["inform_url"] = url
        key = mgmt.get("authkey")
        if key and st["authkey"] == inform.DEFAULT_KEY and inform.valid_key(key) and key != inform.DEFAULT_KEY:
            st.update(shown=self.model()[0], authkey=key, adopted=True, cfgversion="?", system_cfg="", last_answer=None)
            # A new controller starts from its own defaults. Nothing of that reaches the switch until someone has
            # seen the plan in the dashboard and turned applying on.
            self.cfg["apply"], self.pending = False, None
            self.log("adopted. UniFi's settings are only shown on the switch's page until you choose 'Let UniFi Configure It' there")
        if isinstance(reply.get("blocked_sta"), type(u"")):
            st["blocked"] = sorted(set(filter(None, (ios.mac(m) for m in reply["blocked_sta"].split()))))
        text = reply.get("system_cfg")
        if isinstance(text, type(u"")) and st["adopted"]:
            if self.pending and self.pending["version"] == version and time.time() < self.pending["next"]:
                self.save()
                return 10
            # The accounts in it (users.*) are for a login this agent does not have: not kept.
            text = "\n".join(l for l in text.splitlines() if l.startswith(("switch.", "resolv.host.1.name=")))
            if text != st["system_cfg"]:
                self.log("new settings from UniFi (%s)", version)
                st["system_cfg"] = text
            self.sync(version)
        elif version and not (self.pending and self.pending["version"] == version):
            st["cfgversion"] = version
            if isinstance(reply.get("blocked_sta"), type(u"")) and st["system_cfg"]:
                self.sync()
        self.save()
        return 10 if self.pending else 2

    def reset_adoption(self):
        self.state.update(NO_KEY_STATE, system_cfg="", blocked=[], inform_url="", controller=["", ""])
        self.search_t = 0
        self.cfg["apply"], self.pending, self.steps, self.notes, self.rejected = False, None, [], [], 0
        self.save()

    # --- writing to the switch ------------------------------------------------------------------------------------------
    def compare(self):
        """(what UniFi wants, what the switch runs), and the plan between them in self.steps."""
        w = translate.want(self.state["system_cfg"], self.ports, self.poe, self.cfg["uplink"] or None, self.cfg["protected"],
                           self.state["blocked"])
        running = self.ios.show("show running-config")
        if not re.search(r"(?m)^end\s*$", running) or "interface " not in running:
            raise ios.IosError("the running config was not read whole")
        h = translate.have(running, self.ios.show("show vlan brief"),
                           self.ios.show("show interfaces | include line protocol|Keepalive"))
        self.guarded = set(p for p in h[1] if any("port-control" in l for l in h[1][p]["802.1x"]) and h[0]["dot1x"])
        routed = [p for p in self.ports if h[1].get(p, {}).get("routed") and p in w[1]]
        notes = w[2] + ["%s is a routed port on the switch: left alone" % p for p in routed]
        notes += ["%s has an output policy of its own: UniFi's egress limit is left out" % p for p in self.ports if p in w[1] and
                  w[1][p].get("egress limit") and not (h[1][p]["egress limit"] or extra.POLICY).startswith(extra.POLICY)]
        steps = translate.plan(w, h, self.state["own"])
        with self.lock:
            self.steps, self.notes, self.drift_t = steps, notes, time.time()
        return w, h

    def sync(self, version=None):
        """Make the switch run the controller's settings, or only work out the plan while applying is off."""
        if not self.state["system_cfg"]:
            return
        error, sent = None, 0
        try:
            w, h = self.compare()
            if self.cfg["apply"] and self.steps:
                before = self.steps
                self.state["own"] = translate.owned(w, h, self.state["own"])
                self.save()
                for _ in range(2):   # twice: DHCP snooping waits for the uplink's trust to be seen on the switch
                    held = self.snooping_waits(w, h)
                    lines = [l for s in self.steps if not (held and s["what"] == "dhcp snooping") for l in s["lines"]]
                    if not lines:
                        break
                    for bad in self.ios.configure(lines):
                        self.log("IOS: %s", bad)
                    sent += len(lines)
                    w, h = self.compare()
                    if not held:
                        break
                where = [s["where"] for s in before if s["where"] != "switch"]
                parts = ["switch: " + s["what"] for s in before if s["where"] == "switch"] + \
                    (["%d ports" % len(where)] if len(where) > 8 else ["%s: %s" % (s["where"], s["what"]) for s in before if s["where"] != "switch"])
                self.log("%d lines sent for %s", sent, "; ".join(parts))
                if self.steps:
                    error = "not taken by IOS: " + "; ".join("%s: %s" % (s["where"], s["what"]) for s in self.steps)[:400]
                elif self.cfg["save"]:
                    self.ios.show("write memory")
                    self.log("saved to the startup config")
            self.slow_t = 0
        except (ios.IosError, ValueError) as exc:
            error = str(exc)
        if error and error != self.sync_error:
            self.log("settings not applied: %s", error)
        self.sync_error = error
        self.stuck = json.dumps(self.steps) if error else None
        if not error:
            self.synced_t = time.time()
        if version is None and self.pending:
            version = self.pending["version"]
        if version:
            if error:
                tries = self.pending["tries"] + 1 if self.pending and self.pending["version"] == version else 1
                self.pending = {"version": version, "error": error, "tries": tries,
                                "next": time.time() + min(30 * 2 ** (tries - 1), 600)}
            else:
                self.state["cfgversion"], self.pending = version, None
        self.save()

    def snooping_waits(self, w, h):
        trusted = [p for p, s in w[1].items() if s.get("trust")]
        return bool(w[0]["snoop"]) and not any(h[1].get(p, {}).get("trust") for p in trusted)

    def drift(self):
        """Someone typed on the switch, or it rebooted without a saved config: put UniFi's settings back."""
        if self.state["system_cfg"] and not self.pending and time.time() - self.drift_t >= DRIFT:
            try:
                self.compare()
            except (ios.IosError, ValueError) as exc:
                self.drift_t = time.time()
                self.log("drift check failed: %s", exc)
                return
            if self.steps and self.cfg["apply"] and json.dumps(self.steps) != self.stuck:
                self.log("the switch differs from UniFi; putting it back")
                self.sync()

    def port_name(self, n):
        try:
            n = int(n)
        except (TypeError, ValueError):
            return None
        return self.ports[n - 1] if 1 <= n <= len(self.ports) else None

    def command(self, reply):
        cmd = reply.get("cmd")
        name = self.port_name(reply.get("port", reply.get("port_idx")))
        if cmd == "power-cycle" and name:
            self.power_cycle(name)
        elif cmd == "port-recovery" and name:
            self.recover(name)
        elif cmd == "clear-counters" and name:
            self.clear([name])
        elif cmd == "clear-all-counters":
            self.clear(self.ports)
        elif cmd in ("set-locate", "unset-locate"):
            self.locate(cmd == "set-locate")
        elif cmd in ("block-sta", "unblock-sta") and ios.mac(reply.get("mac")):
            macs = set(self.state["blocked"])
            (macs.add if cmd == "block-sta" else macs.discard)(ios.mac(reply["mac"]))
            self.state["blocked"] = sorted(macs)
            self.sync()
        else:
            self.log("command %r is not supported", cmd)

    def allowed(self, name, what):
        if not self.cfg["apply"]:
            self.log("%s %s: not done, UniFi does not configure this switch yet", what, name)
        elif name in self.cfg["protected"]:
            self.log("%s %s: not done, the port is protected", what, name)
        else:
            return True
        return False

    def typed(self, lines):
        try:
            bad = self.ios.configure(lines)
            for b in bad:
                self.log("IOS: %s", b)
            return not bad
        except ios.IosError as exc:
            self.log("%s", exc)
            return False

    def power_cycle(self, name):
        p = self.poe.get(name)
        if not p or p["admin"] in ("off", "never"):
            self.log("power cycle %s: no PoE there to cycle", name)
            return
        if self.allowed(name, "power cycle"):
            self.cycle_power(name)

    def cycle_power(self, name):
        self.log("power cycle %s", name)
        off = self.typed(["interface " + name, " power inline never"])
        if off:
            self.sleep(5)
        for _ in range(3):
            if self.typed(["interface " + name, " power inline auto"]):
                return
            self.sleep(2)
        self.log("%s MAY BE LEFT WITHOUT POWER: type 'power inline auto' on it", name)

    def recover(self, name):
        if self.allowed(name, "re-enable"):
            if name not in ios.parse_errdisabled(self.ios.show("show interfaces status err-disabled")):
                self.log("%s is not err-disabled; nothing to do", name)
                return
            self.typed(["interface " + name, " shutdown", " no shutdown"])
            self.slow_t = 0

    def clear(self, names):
        for name in names:
            i = getattr(self, "ifs", {}).get(name)
            if i:
                self.zero[name] = dict((k, i[k]) for k in i if k[:3] in ("rx_", "tx_"))
                self.last_bytes.pop(name, None)

    def locate(self, on):
        self.locating = on
        member = ios.port_key(self.ports[0])[0]
        self.typed(["hw-module beacon %s switch %d" % ("on" if on else "off", member)])

    def restart(self):
        if self.cfg["allow_restart"] and self.cfg["apply"]:
            self.reload("UniFi")
        else:
            self.log("restart from UniFi ignored (allow it on the switch's page first)")

    def reload(self, who):
        # `reload` asks for confirmation; an EEM applet's reload action does not.
        self.log("restarting the switch, asked by %s", who)
        if self.typed(["event manager applet unifi-reload", " event none", " action 1.0 reload"]):
            try:
                self.ios.show("event manager run unifi-reload")
            except ios.IosError as exc:
                self.log("%s", exc)

    # --- dashboard requests, run by the loop ---------------------------------------------------------------------------
    def job_settings(self, new):
        """Checked settings from the dashboard (web.py)."""
        if "uplink" in new or "protected" in new:
            new = dict(new, auto=False)         # a person chose: never choose again
        ports_changed = new.get("ports", self.cfg["ports"]) != self.cfg["ports"]
        if "inform_url" in new and new["inform_url"] != self.cfg["inform_url"]:
            if self.state["adopted"]:
                self.log("the inform URL of an adopted switch is UniFi's to change; reset the adoption first")
                new.pop("inform_url")
            else:
                self.state["inform_url"], self.found, self.search_t = "", [], 0
        with self.lock:
            self.cfg.update(new)
            if ports_changed:
                self.ports, self.slow_t = [], 0
        self.save()
        self.log("settings changed: %s", ", ".join(sorted(new)))
        if self.ports:
            self.sync()

    def job_sync(self):
        self.sync()

    def job_reset(self):
        self.log("adoption reset from the switch's page; also forget the switch in UniFi")
        self.reset_adoption()

    def job_port(self, idx, what):
        """One port switched on the switch's own page, while UniFi does not manage the ports."""
        name = self.port_name(idx)
        if not name:
            return
        if what == "cycle":
            p = self.poe.get(name)
            if not p or p["admin"] in ("off", "never") or name in self.cfg["protected"] or name == self.cfg["uplink"]:
                self.log("%s: no power to cycle there, or it is the way to the network", name)
            else:
                self.cycle_power(name)
        elif self.cfg["apply"] or name in self.cfg["protected"] or name == self.cfg["uplink"]:
            self.log("%s: left as it is, UniFi manages the ports or it is the way to the network", name)
        else:
            self.log("%s: %s, from the switch's page", name, what)
            self.typed(["interface " + name, {"on": " no shutdown", "off": " shutdown", "poeon": " power inline auto", "poeoff": " power inline never"}[what]])

    def job_backup(self):
        name = "flash:unifi-%s.cfg" % time.strftime("%Y%m%d-%H%M%S")
        try:
            self.ios.show("show running-config | redirect " + name)
            self.log("backup of the configuration: %s", name)
        except ios.IosError as exc:
            self.log("no backup: %s", exc)

    def job_reload(self):
        self.reload("the switch's page")

    def job_save(self):
        try:
            self.ios.show("write memory")
            self.log("saved to the startup config")
        except ios.IosError as exc:
            self.log("%s", exc)

    def job_relaunch(self):
        """After an update: ends this one, and its page, and starts what is in the folder now."""
        self.save()
        subprocess.Popen(["sh", "-c", 'sleep 1; "$0" "$1/ctl.py" stop; exec "$0" "$1/boot.py"', sys.executable, update.HERE],
                         close_fds=True, preexec_fn=os.setsid)
        os._exit(0)

    # --- the loop ----------------------------------------------------------------------------------------------------
    def cycle(self):
        while self.jobs:
            name, args = self.jobs.popleft()
            getattr(self, "job_" + name)(*args)
        try:
            self.poll()
        except (ios.IosError, ValueError) as exc:
            if str(exc) != self.read_error:
                self.log("switch not read: %s", exc)
            self.read_error = str(exc)
            if time.time() - self.read_ok > STALE_MAX:
                return 15   # silent, so UniFi shows it disconnected instead of an old picture
        else:
            self.updater.confirm()
        self.updater.tick()
        self.drift()
        if not self.cfg["inform_url"]:
            self.find_controller()
        if not self.inform_url:
            self.contact = "looking for the UniFi controller"
            return 5
        return self.inform_once()

    def run(self):
        while True:
            self.wake.clear()
            try:
                wait = self.cycle()
            except Exception:
                self.log("unexpected error, carrying on:\n%s", traceback.format_exc())
                wait = 15
            if not self.jobs:
                self.wake.wait(wait)

    def status(self):
        """Everything the dashboard shows; no key in it."""
        with self.lock:
            v = self.slow.get("version") or self.info
            env, mem = self.slow.get("env") or {}, self.slow.get("mem")
            source, reported = self.addresses() if self.inform_url and self.cfg["mac"] else (None, self.cfg["report_ip"])
            return {
                "version": VERSION, "update": self.updater.status(), "now": int(time.time()), "read_error": self.read_error, "contact": self.contact,
                "adopted": self.state["adopted"], "last_ok": self.last_ok, "inform_url": self.inform_url,
                "source_ip": source, "report_ip": reported, "ip_clash": bool(source) and source == reported,
                "shown_as": self.model()[1] if self.ports else "", "switch": dict(v, temp=env.get("temp"), hot=env.get("hot"),
                fan_fault=env.get("fan_fault"), cpu=self.slow.get("cpu"), mem=int(100 * mem[1] / mem[0]) if mem and mem[0] else None),
                "config": dict((k, self.cfg[k]) for k in self.cfg if k != "web_password"),
                "poe": {"budget": self.poe_budget, "used": round(sum(p["watts"] for p in self.poe.values()), 1)},
                "ports": self.view, "plan": [dict(s, lines=[ios.masked(l) for l in s["lines"]]) for s in self.steps], "notes": self.notes, "sync_error": self.sync_error,
                "synced": self.synced_t, "has_config": bool(self.state["system_cfg"]), "log": list(self.log_lines)[-120:],
                "neighbours": self.slow.get("lldp") or []}
