"""The self-test on the page: can this box do its work, without UniFi and without anything of the network it is going to serve?"""
import json
import os
import re
import socket
import subprocess

from stats import jout, out, read

OK, BAD, WAIT = "ok", "bad", "wait"
AIR = "/etc/unifi-openwrt/state/"       # what the access point half remembers


class Check:
    def __init__(self):
        self.linked = {}            # {port: the fastest link seen since the start}
        self.heard = {}             # {radio: networks heard, None when it could not listen}

    def watch(self, ports):
        for dev in ports["names"].values():
            if read("/sys/class/net/%s/carrier" % dev) == "1":
                try:
                    self.linked[dev] = max(self.linked.get(dev, 0), int(read("/sys/class/net/%s/speed" % dev, "0")))
                except ValueError:
                    pass

    def radios(self):
        """[(radio, interface, band)]"""
        res = []
        for name, r in sorted((jout("ubus", "call", "network.wireless", "status") or {}).items()):
            i = [x["ifname"] for x in r.get("interfaces") or [] if x.get("ifname")]
            res.append((name, i[0] if i else "", (r.get("config") or {}).get("band", "")))
        return res

    def scan(self):
        for name, dev, _ in self.radios():
            text = out("iw", "dev", dev, "scan", "ap-force", timeout=30) if dev else ""
            self.heard[name] = len(set(re.findall(r"(?m)^BSS ([0-9a-f:]{17})", text))) if text else None

    def results(self, ports, extras, stats, test, controller):
        """[(id, name, state, text)]"""
        res, wan = [], stats.wan()
        add = lambda i, n, s, t: res.append({"id": i, "name": n, "state": s, "text": t})
        w = ports["wan"]
        speed = lambda d: "%d Gbps" % (self.linked[d] // 1000) if self.linked[d] >= 1000 else "%d Mbps" % self.linked[d] if self.linked[d] > 0 else "Link"
        slow = lambda d: 0 < self.linked[d] < 1000
        if w not in self.linked:
            add("wan", "Internet port", WAIT, "Connect it to a LAN port of your present network.")
        elif not wan["ip"]:
            add("wan", "Internet port", BAD, "There is a cable (%s), but no address yet." % speed(w))
        else:
            add("wan", "Internet port", BAD if slow(w) else OK, "%s, address %s%s" % (speed(w), wan["ip"], "" if not slow(w) else ". It should be 1 Gbps: try another cable."))
        ms, good = stats.latency()
        if wan["ip"]:
            add("internet", "Internet", OK if good > 80 else BAD, "%d ms, %d%% answered" % (ms, good) if good else "No answer from the internet.")
            try:
                socket.getaddrinfo("openwrt.org", 443, socket.AF_INET)
                add("dns", "Names (DNS)", OK, "openwrt.org is found.")
            except OSError:
                add("dns", "Names (DNS)", BAD, "Names are not found.")
        else:
            add("internet", "Internet", WAIT, "Needs the internet port first.")
        for u, d in sorted(ports["names"].items()):
            if d != w:
                label = ports["labels"][u]
                add(d, label, WAIT if d not in self.linked else BAD if slow(d) else OK,
                    "%s seen." % speed(d) + ("" if not slow(d) else " A computer with a 1 Gbps socket should give 1 Gbps: try another cable.") if d in self.linked else "Plug a computer in for some seconds.")
        if test:
            net = [n for _, n, v in extras["lan"] if v == 20]
            got = [x for x in stats.leases() if net and socket.inet_aton(x["ip"])[:3] == net[0].ip.packed[:3]]
            add("vlan", "VLAN on a port", OK if got else WAIT, "%s got %s from the test VLAN." % (got[0].get("hostname") or "A device", got[0]["ip"]) if got
                else "Plug a computer into LAN 4, or join the second test Wi-Fi: it must get an address that begins with 192.168.78.")
            radios = self.radios()
            for name, dev, band in radios:
                label = {"radio0": "Wi-Fi 2.4 GHz", "radio1": "Wi-Fi 5 GHz, low channels", "radio2": "Wi-Fi 5 GHz, high channels"}.get(name, name)
                if not dev:
                    add(name, label, WAIT, "Starting. The high channels can take a minute, because the box listens for radar first." if band != "2g" else "Starting.")
                elif name not in self.heard:
                    add(name, label, WAIT, "On. Press Listen to let it look for the networks around you.")
                else:
                    n = self.heard[name]
                    add(name, label, OK if n else BAD, "Hears %d networks." % n if n else "Hears no network at all. Try once more.")
            if len(radios) < 3:
                add("radios", "Wi-Fi radios", BAD, "%d of the 3 radios were found." % len(radios))
        else:
            add("wifi", "Wi-Fi and VLANs", WAIT, "Press Start the test.")
        ubi = "/sys/class/ubi/ubi0/"
        if os.path.exists(ubi):
            bad, wear = int(read(ubi + "bad_peb_count", "0") or 0), int(read(ubi + "max_ec", "0") or 0)
            add("flash", "Flash memory", OK if bad < 20 and wear < 50000 else BAD, "%d bad blocks, most used block written %d times." % (bad, wear))
        mem = re.search(r"MemTotal:\s+(\d+)", read("/proc/meminfo"))
        free = re.search(r"MemAvailable:\s+(\d+)", read("/proc/meminfo"))
        if mem and free:
            add("memory", "Memory", OK if int(free.group(1)) > 60000 else BAD, "%d of %d MB free." % (int(free.group(1)) // 1024, int(mem.group(1)) // 1024))
        add("controller", "UniFi controller", OK if controller else WAIT, "Found at %s." % controller if controller else "Not found yet. For the test it is not needed.")
        return res


def wifi_over():
    """Back at the start settings: the Wi-Fi of UniFi goes too, or phones at home would join this box on the desk."""
    show = out("uci", "show", "wireless")
    ours = re.findall(r"(?m)^wireless\.(unifi_\w+)=", show)
    if not ours and not os.path.exists(AIR + "system_cfg.txt"):
        return
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL, "timeout": 60}
    subprocess.run(["/etc/init.d/unifi-openwrt", "stop"], **quiet)
    for n in ("state.json", "system_cfg.txt"):
        try:
            os.unlink(AIR + n)
        except OSError:
            pass
    subprocess.run(["uci", "batch"], input="\n".join(["delete wireless.%s" % s for s in ours] + ["commit wireless"]) + "\n", text=True, stdout=subprocess.DEVNULL, timeout=20)
    subprocess.run(["wifi", "reload"], **quiet)
    subprocess.run(["/etc/init.d/unifi-openwrt", "start"], **quiet)


def test_wifi(on, ssid="", key=""):
    """Two temporary networks on every radio: one in the main network, one in the test VLAN."""
    show = out("uci", "show", "wireless")
    old = re.findall(r"(?m)^wireless\.(gwtest_\w+)=wifi-iface", show)
    lines = ["delete wireless.%s" % s for s in old]
    if on:
        for r in re.findall(r"(?m)^wireless\.(\w+)=wifi-device", show):
            for kind, net, name in (("a", "lan", ssid), ("b", "uow20", ssid + "-VLAN")):
                s = "wireless.gwtest_%s_%s" % (kind, r)
                lines += ["set %s=wifi-iface" % s] + ["set %s.%s='%s'" % (s, k, v) for k, v in (
                    ("device", r), ("mode", "ap"), ("network", net), ("ssid", name), ("encryption", "psk2+ccmp"), ("key", key))]
    if not lines:
        return
    subprocess.run(["uci", "batch"], input="\n".join(lines + ["commit wireless"]) + "\n", text=True, stdout=subprocess.DEVNULL, timeout=20)
    subprocess.run(["wifi", "reload"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
