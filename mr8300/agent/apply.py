"""Turns a UniFi configuration into files, loads them, and puts the old ones back when that goes wrong."""
import json
import logging
import os
import re
import subprocess
import time

import network
import nft
import services

LOG = logging.getLogger("gateway")
ETC = services.ETC
LIB = "/usr/lib/gateway/"
FIXED = ["/etc/config/network", "/etc/config/system", "/etc/config/sqm", ETC + "firewall.nft", ETC + "firewall-safe.nft",
         ETC + "addrsets", ETC + "dnsmasq.conf"]


def run(cmd, timeout=60, check=False, **kw):
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout, text=True, **kw)
    if r.returncode and check:
        raise RuntimeError("%s: %s" % (" ".join(cmd)[:60], r.stdout.strip()[-400:]))
    return r.stdout


def build(cfg, ports, offload=True):
    """(files, notes, extras). Raises ValueError when the configuration must not be used."""
    u = cfg["udapi"]
    if isinstance(u, str):
        u = json.loads(u)
    try:
        net = network.Network(u, ports)
        if not net.wan:
            raise ValueError("UniFi has no internet connection (WAN) assigned to this gateway. See Settings, Internet")
        if not net.lan_networks():
            raise ValueError("UniFi sent no network with an address")
        svc = services.Services(u, net)
        hw, top = list(ports["names"].values()), net.real(net.wan)
        closed = [n for n in hw if n != top and n not in net.switched()]
        for i in net.ifs.values():
            if i.get("pppoe") and "." in i["pppoe"]["interface"]["id"]:
                closed.append(net.real(i["pppoe"]["interface"]["id"]))
        fw = nft.Firewall(u, net.real, hw, offload and not net.smart_queue(), closed)
        safe = nft.Firewall(u, net.real, [], False, closed)
        files = {"/etc/config/network": net.network(), "/etc/config/system": net.system(cfg.get("ubntconf")),
                 "/etc/config/sqm": net.sqm(), ETC + "firewall.nft": fw.text(), ETC + "firewall-safe.nft": safe.text()}
        files[ETC + "addrsets"] = fw.ifset_text()
        files.update(svc.files())
    except (KeyError, TypeError, IndexError, AttributeError) as exc:
        raise ValueError("a part of the configuration is not understood: %r" % exc)
    extras = {"ddns": svc.ddns(), "lan": net.lan_networks(), "wan": net.real(net.wan), "dns_sets": fw.dns_sets, "networks": net.about(),
              "ports": net.port_vlans()}
    notes = []
    for x in net.notes + fw.notes + svc.notes:
        if x not in notes:
            notes.append(x)
    return files, notes, extras


def renewed(old, new):
    """The WireGuard interfaces whose peers changed: `network reload` does not notice that."""
    peers = lambda text, i: [b for b in (text or "").split("\n\n") if b.startswith("config wireguard_%s\n" % i)]
    names = set(re.findall(r"(?m)^config wireguard_(\w+)$", (old or "") + "\n" + (new or "")))
    return [i for i in sorted(names) if "config interface '%s'" % i in (new or "") and peers(old, i) != peers(new, i)]


class System:
    """The machine. Tests replace `run`."""

    def __init__(self, root=""):
        self.root = root

    def path(self, p):
        return self.root + p

    def owned(self):
        """Every file a former configuration left, so that what is gone from UniFi goes here too."""
        out = [p for p in FIXED if os.path.exists(self.path(p))]
        for d in (ETC, ETC + "openvpn/", ETC + "radius/", "/etc/swanctl/conf.d/", "/etc/ppp/"):
            try:
                names = os.listdir(self.path(d))
            except OSError:
                continue
            for n in names:
                p = d + n
                if os.path.isfile(self.path(p)) and p not in out and (
                        d in (ETC + "openvpn/", ETC + "radius/") or p in (
                            "/etc/swanctl/conf.d/gateway.conf", "/etc/ppp/chap-secrets", ETC + "xl2tpd.conf",
                            ETC + "l2tp.options", ETC + "vpn-users", ETC + "miniupnpd.conf", ETC + "avahi.conf")):
                    out.append(p)
        return out

    def snapshot(self):
        out = {}
        for p in self.owned():
            with open(self.path(p)) as f:
                out[p] = f.read()
        return out

    def write(self, files):
        for p, text in files.items():
            p = self.path(p)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            fd = os.open(p + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(text)
                f.flush()
                os.fsync(f.fileno())
            os.rename(p + ".new", p)

    def check(self, files):
        for p in ("firewall-safe.nft", "firewall.nft"):
            tmp = self.path("/tmp/check-" + p)
            with open(tmp, "w") as f:
                f.write(files[ETC + p])
            try:
                run(["nft", "-c", "-f", tmp], check=True)
            except RuntimeError as exc:
                if p == "firewall.nft":        # only the fast path is refused: do without
                    LOG.warning("no fast path for established connections: %s", exc)
                    files[ETC + p] = files[ETC + "firewall-safe.nft"]
                    return
                raise ValueError("the firewall rules were refused: %s" % exc)
            finally:
                os.unlink(tmp)

    def dns_elements(self, sets):
        """What dnsmasq put into the sets so far, as nft commands, so that it outlives the reload."""
        out = ""
        for n in sets:
            for fam in (4, 6):
                ref = "%s_%d" % (nft.name(n), fam)
                text = run(["nft", "list", "set", "inet", nft.TABLE, ref])
                m = re.search(r"elements = \{([^}]*)\}", text)
                if m:
                    out += "add element inet %s %s { %s }\n" % (nft.TABLE, ref, " ".join(m.group(1).split()))
        return out

    def load(self, changed, extras, renew=()):
        """Make the running system follow the files. `changed`: the paths that differ; `renew`: interfaces to restart."""
        fire = any(p.endswith((".nft", "addrsets")) for p in changed)
        keep = self.dns_elements(extras["dns_sets"]) if fire else ""
        if "/etc/config/system" in changed:
            run(["/etc/init.d/system", "reload"])
            run(["/etc/init.d/sysntpd", "restart"])
        if fire:                                    # rules first: nothing new comes up without its firewall
            run([LIB + "firewall.sh"], check=True)
            if keep:
                run(["nft", "-f", "-"], input=keep)
        if "/etc/config/network" in changed:
            run(["/etc/init.d/network", "reload"], timeout=120)
            for i in renew:
                run(["ifup", i])
            self.wait_lan(extras["lan"])
            run([LIB + "addrsets.sh"])
            run([LIB + "wifi-networks.sh"], timeout=90)
        if "/etc/config/sqm" in changed or "/etc/config/network" in changed and extras.get("sqm"):
            run(["/etc/init.d/sqm", "restart"])
        run(["/etc/init.d/gateway-services", "reload"], timeout=120)

    def wait_lan(self, lans, timeout=40):
        end = time.time() + timeout
        while time.time() < end:
            text = run(["ip", "-o", "-4", "addr"])
            if all(re.search(r"\b%s\b.*\binet %s\b" % (re.escape(n), re.escape(str(i))), text) for n, i, _ in lans):
                return True
            time.sleep(1)
        LOG.warning("a network did not come up in %d seconds", timeout)
        return False


class Applier:
    def __init__(self, system):
        self.sys, self.before, self.extras = system, None, {}

    def apply(self, cfg, ports, offload=True):
        """Returns notes. Keeps the former files until confirm() or rollback()."""
        files, notes, extras = build(cfg, ports, offload)
        self.sys.check(files)
        old = self.sys.snapshot()
        changed = {p for p in set(old) | set(files) if old.get(p) != files.get(p)}
        if self.before is None:
            self.before = (old, self.extras or extras)
        self.extras = extras
        LOG.info("applying: %s", ", ".join(sorted(p.replace(ETC, "") for p in changed)) or "nothing changed")
        try:
            self.put(files, old, changed, extras)
        except Exception as exc:
            LOG.error("applying failed: %s", exc)
            self.rollback()
            raise ValueError("applying failed, the former settings are back: %s" % exc)
        return notes

    def put(self, files, old, changed, extras):
        self.sys.write({p: files[p] for p in changed if p in files})
        for p in changed - set(files):
            os.unlink(self.sys.path(p))
        self.sys.load(changed, extras, renewed(old.get("/etc/config/network"), files.get("/etc/config/network")))

    def confirm(self):
        self.before = None

    def rollback(self):
        if self.before is None:
            return
        (files, extras), self.before = self.before, None
        now = self.sys.snapshot()
        changed = {p for p in set(now) | set(files) if now.get(p) != files.get(p)}
        LOG.warning("putting the former settings back")
        self.extras = extras
        self.put(files, now, changed, extras)
