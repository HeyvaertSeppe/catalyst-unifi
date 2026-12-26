"""New versions of this agent, from its git repository.

dist/versions.txt there has a line for every device: name, version, date, size, sha256, md5, file | what is new. It is read
over HTTPS and the certificate is checked, so whoever may write in the repository decides what is installed, and nobody
else. A new version first has to show that it starts, then takes the place of the old one, which stays beside it. boot.py
puts the old one back when the new one does not get as far as reading the switch.
"""
from __future__ import print_function

import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tarfile
import threading
import time

import inform

try:
    import ssl
except ImportError:
    ssl = None

DEVICE = "catalyst-3650"
REPO = "https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/"
FORMER = "https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/"    # its name before; asked when the one above is not there
MODES = ("offer", "auto", "off")
OFF = "updates are off, so nothing is looked for or installed"      # whoever asks: the page, UniFi, the clock or ctl.py
HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.dirname(HERE)
ROOTS = os.path.join(HERE, "roots.pem")
# Guest Shell often has no name server. These are the published addresses of raw.githubusercontent.com; a wrong one
# cannot do harm, as the certificate is checked for the name.
KNOWN = {"raw.githubusercontent.com": ["185.199.108.133", "185.199.109.133", "185.199.110.133", "185.199.111.133"]}
MAX, TRIES, EVERY, RETRY, PATIENCE = 8 << 20, 3, 6 * 3600, 3600, 600


class Problem(Exception):
    pass


def numbers(version):
    n = [int(x) for x in re.findall(r"\d+", version or "")]
    return n + [0] * (4 - len(n))


def newer(a, b):
    return numbers(a) > numbers(b)


def parse(text, device=DEVICE):
    """The line of a device as a dict. The list ends with "end", so that half a list is not taken for a whole one."""
    found, end = None, False
    for line in text.splitlines():
        head, _, news = line.partition("|")
        f = head.split()
        end = end or f == ["end"]
        if len(f) == 7 and f[0] == device:
            if not (re.match(r"\d{1,5}(\.\d{1,5}){1,3}$", f[1]) and re.match(r"\d{1,8}$", f[3]) and 0 < int(f[3]) <= MAX and
                    re.match(r"[0-9a-f]{64}$", f[4]) and re.match(r"dist/[\w./-]+$", f[6]) and ".." not in f[6]):
                raise Problem("the line of this switch in the list of versions is not right")
            found = {"version": f[1], "date": f[2], "size": int(f[3]), "sha256": f[4], "file": f[6], "news": news.strip()}
    if not end:
        raise Problem("the list of versions is not complete")
    if not found:
        raise Problem("this switch is not in the list of versions")
    return found


def dial(host, port, timeout):
    try:
        return socket.create_connection((host, port), timeout)
    except socket.gaierror:
        for address in KNOWN.get(host, []):
            try:
                return socket.create_connection((address, port), timeout)
            except (socket.error, OSError):
                pass
        raise Problem("the switch cannot find %s: Guest Shell has no name server, or no way to the internet" % host)
    except (socket.error, OSError) as exc:
        raise Problem("no connection to %s: %s" % (host, exc))


def get(url, limit, sofar=None):
    """What is at an https address. No redirects: the repository's files have none."""
    u = inform.urlsplit(url)
    if u.scheme != "https" or not u.hostname:
        raise Problem("the address for updates must begin with https://")
    if ssl is None or not hasattr(ssl, "create_default_context"):
        raise Problem("the Python of this Guest Shell cannot check certificates")
    if time.time() < 1735689600:    # 2025
        raise Problem("the clock of the switch is wrong, so no certificate can be checked. Set it: ntp server pool.ntp.org")
    context = ssl.create_default_context()
    context.load_verify_locations(ROOTS)
    plain = dial(u.hostname, u.port or 443, 15)
    try:
        s = context.wrap_socket(plain, server_hostname=u.hostname)
        conn = inform.httplib.HTTPConnection(u.hostname, u.port or 443, timeout=30)
        conn.sock = s
        conn.request("GET", u.path, headers={"User-Agent": "firmware-update", "Accept-Encoding": "identity", "Connection": "close"})
        r = conn.getresponse()
        if r.status == 404:
            if url.startswith(REPO):
                return get(FORMER + url[len(REPO):], limit, sofar)
            raise Problem("there is no list of versions at that address (yet)")
        if r.status != 200:
            raise Problem("the server answered %d %s" % (r.status, r.reason))
        out, n = [], 0
        while True:
            b = r.read(65536)
            if not b:
                return b"".join(out)
            n += len(b)
            if n > limit:
                raise Problem("the file is larger than the list says; try again in some minutes")
            out.append(b)
            if sofar:
                sofar(n)
    except ssl.SSLError as exc:
        raise Problem("the certificate or the encryption of %s is not right: %s" % (u.hostname, exc))
    except (socket.error, OSError, inform.httplib.HTTPException) as exc:
        raise Problem("the connection to %s was lost: %s" % (u.hostname, exc))
    finally:
        plain.close()


def unpack(path, target):
    """The folder agent/ of a release, and nothing that would go somewhere else."""
    shutil.rmtree(target, True)
    os.makedirs(target)
    with tarfile.open(path) as tar:
        for m in tar.getmembers():
            name = m.name[6:]
            if m.name.startswith("agent/") and re.match(r"[\w-]+\.\w+$", name) and m.isfile():
                with open(os.path.join(target, name), "wb") as fh:
                    fh.write(tar.extractfile(m).read())
    if not os.path.exists(os.path.join(target, "boot.py")):
        raise Problem("the file has no agent in it")


def starts(folder, version):
    """Whether the version in a folder can at least be loaded on this switch."""
    code = "import sys; sys.path.insert(0, sys.argv[1]); import boot, agent, web, front, ctl, update; print(agent.VERSION)"
    p = subprocess.Popen([sys.executable, "-c", code, folder], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    out = p.communicate()[0].decode("utf-8", "replace").strip()
    if p.returncode or out.split("\n")[-1] != version:
        raise Problem("the new version does not start on this switch: %s" % out[-300:])


# --- the trial of a new version, also for boot.py ------------------------------------------------------------------------
def trial(home=HOME):
    try:
        with open(os.path.join(home, "state", "trial.json")) as fh:
            return json.load(fh)
    except (IOError, OSError, ValueError):
        return None


def set_trial(value, home=HOME):
    path = os.path.join(home, "state", "trial.json")
    if value is None:
        if os.path.exists(path):
            os.remove(path)
        return
    with open(path + ".tmp", "w") as fh:
        json.dump(value, fh)
        fh.flush()
        os.fsync(fh.fileno())
    os.rename(path + ".tmp", path)


def swap(home, new, old):
    """agent -> `old`, `new` -> agent"""
    here = os.path.join(home, "agent")
    shutil.rmtree(os.path.join(home, old), True)
    os.rename(here, os.path.join(home, old))
    os.rename(os.path.join(home, new), here)


def count_start(home=HOME):
    """boot.py, before each start: True when the old version was put back, because the new one never got going."""
    t = trial(home)
    if not t or t.get("bad"):
        return False
    t["starts"] = t.get("starts", 0) + 1
    if t["starts"] <= TRIES or not os.path.isdir(os.path.join(home, "agent.old")):
        set_trial(t, home)
        return False
    t["bad"] = True
    swap(home, "agent.old", "agent.bad")
    set_trial(t, home)
    return True


class Updater(object):
    """What the agent and the page need. The network and the unpacking are done beside the agent's loop."""
    Problem = Problem

    def __init__(self, a, version, home=HOME):
        self.a, self.version, self.home = a, version, home
        self.new, self.checked, self.error, self.doing = None, 0, "", ""
        self.next, self.night_t, self.tried, self.thread = time.time() + 90, 0, 0, None
        t = trial(home)
        self.bad = t["to"] if t and t.get("bad") else ""
        self.on_trial = bool(t) and not self.bad
        if self.on_trial:       # one that hangs is ended, so that boot.py counts it
            self.watch = threading.Timer(PATIENCE, os._exit, (1,))
            self.watch.daemon = True
            self.watch.start()
        if self.bad:
            self.error = "version %s did not work on this switch, so version %s was put back" % (self.bad, version)

    @property
    def mode(self):
        return self.a.cfg["update"]

    def offered(self):
        """The release to offer, if any."""
        return self.new if self.new and self.mode != "off" and newer(self.new["version"], self.version) else None

    def allowed(self):
        if self.mode == "off":
            raise Problem(OFF)

    def status(self):
        new = self.offered()
        return {"mode": self.mode, "checked": int(self.checked), "error": self.error, "doing": self.doing,
                "new": new and {"version": new["version"], "news": new["news"]}}

    def base(self):
        return self.a.cfg["update_url"] or REPO

    def look(self):
        self.allowed()
        self.next = time.time() + RETRY
        new = parse(get(self.base() + "dist/versions.txt", 65536).decode("utf-8", "replace"))
        if newer(new["version"], self.version) and (self.new or {}).get("version") != new["version"]:
            self.a.log("there is a new version of the agent: %s (this is %s). %s", new["version"], self.version, new["news"])
        self.new, self.checked, self.error, self.next = new, time.time(), "", time.time() + EVERY

    def install(self):
        self.look()
        new = self.new
        if not newer(new["version"], self.version):
            return
        self.a.log("fetching version %s", new["version"])
        data = get(self.base() + new["file"], new["size"], lambda n: self.tell("Downloading %d%%" % (100 * n // new["size"])))
        if len(data) != new["size"] or hashlib.sha256(data).hexdigest() != new["sha256"]:
            raise Problem("the file does not match the list of versions yet; try again in some minutes")
        self.tell("Checking")
        path, fresh = os.path.join(self.home, "update.tar"), os.path.join(self.home, "agent.new")
        try:
            with open(path, "wb") as fh:
                fh.write(data)
            unpack(path, fresh)
            starts(fresh, new["version"])
        except (tarfile.TarError, IOError, OSError) as exc:
            raise Problem("the file cannot be unpacked: %s" % exc)
        finally:
            if os.path.exists(path):
                os.remove(path)
        self.allowed()          # turned off meanwhile?
        self.tell("Installing")
        set_trial({"from": self.version, "to": new["version"], "starts": 0}, self.home)
        swap(self.home, "agent.new", "agent.old")
        self.a.log("version %s is in place; the agent starts again", new["version"])
        self.a.queue("relaunch")

    def tell(self, text):
        self.doing = text

    def start(self, what):
        """`look` or `install`, unless something goes on already."""
        self.allowed()
        with self.a.lock:
            if self.thread and self.thread.is_alive():
                return False
            self.doing = "Looking for the newest version"
            self.thread = threading.Thread(target=self.work, args=(what,))
            self.thread.daemon = True
            self.thread.start()
        return True

    def work(self, what):
        try:
            getattr(self, what)()
        except Problem as exc:
            self.error = str(exc)
        except Exception as exc:
            self.error = "%s: %s" % (type(exc).__name__, exc)
        else:
            if self.doing == "Installing":
                return
        self.doing = ""
        if self.error:
            self.a.log("update: %s", self.error)

    def confirm(self):
        """The agent has read the switch: this version works."""
        if self.on_trial:
            self.on_trial = False
            self.watch.cancel()
            set_trial(None, self.home)
            self.a.log("version %s works", self.version)

    def tick(self):
        """Once per round of the agent's loop."""
        if self.mode == "off":
            return
        if time.time() > self.next:
            self.next = time.time() + RETRY
            self.start("look")
        elif self.mode == "auto" and self.offered() and self.new["version"] != self.bad and time.time() > max(self.night_t + 600, self.tried + 72000):
            self.night_t = time.time()
            m = re.search(r"(\d\d):\d\d:\d\d", self.a.ios.show("show clock"))
            if m and m.group(1) in ("03", "04"):
                self.tried = time.time()
                self.start("install")
