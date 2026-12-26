"""Project UniFied on the Catalyst 3650. Set-up from the IOS prompt, for the first start and for when the page cannot be reached.

    guestshell run python /flash/unifi3650/agent/ctl.py <one of these>

    check                      what Guest Shell can do on this switch
    web                        starts the page on port 443, and says whether it answers there
    unweb                      ends that; the page on port 8880 stays
    password                   a new password for the page, and show it
    inform <url>               the controller, like http://192.168.1.10:8080/inform (else the agent looks for it)
    uplink <port>              like Te1/1/4
    protect <port,port|none>   ports UniFi may never change, like Gi1/0/48
    plan                       the IOS lines UniFi's settings would type now
    apply on|off               let UniFi configure the switch, or stop that; read the plan first
    update                     look for a new version of Project UniFied
    update install             and put it in place
    update offer|auto|off      show new versions in UniFi, install them at night, or no updates at all
    stop                       end the agent
The agent is ended by every change; the EEM applet starts it again, with the change, within two minutes.
"""
from __future__ import print_function

import binascii
import fcntl
import os
import signal
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import agent   # noqa: E402
import boot   # noqa: E402
import inform   # noqa: E402
import ios   # noqa: E402


def check(cfg):
    import socket
    import time
    print("Python", sys.version.split()[0])
    try:
        switch = ios.Ios()
        v = ios.parse_version(switch.show("show version"))
        print("IOS access: ok,", v["model"], v["version"], "serial", "found" if v["serial"] else "NOT FOUND")
        ports, _, rest = ios.one_each(ios.parse_status_ports(switch.show("show interfaces status")), agent.MOST)
        print("Ports: %d, %s to %s%s" % (len(ports), ports[0], ports[-1], ", without " + ", ".join(rest) if rest else ""))
        print("In UniFi: a", agent.MODELS[agent.fitting(v["model"], ports)][0])
        budget, poe = ios.parse_poe(switch.show("show power inline"), switch.show("show power inline police"))
        print("PoE: %d ports, %.0f W, measured power %s" % (len(poe), budget, "yes" if any(
            p["measured"] for p in poe.values()) else "not seen (no powered device, or not reported)"))
        t = time.time()
        switch.show("show running-config")
        print("Running config read in %.1f s" % (time.time() - t))
    except Exception as exc:
        print("IOS access FAILED:", exc)
    t = time.time()
    inform.encode({"x": "0123456789abcdef" * 1500}, "00:00:00:00:00:00", inform.DEFAULT_KEY)
    print("Encryption works, %.2f s" % (time.time() - t))
    s = socket.socket()
    s.settimeout(3)
    try:
        s.connect(("127.0.0.1", cfg["web_port"]))
        print("The page listens on port", cfg["web_port"])
    except (socket.error, OSError):
        print("The page: nothing listens on port", cfg["web_port"], "(agent not running?)")
    s.close()
    if cfg["inform_url"]:
        try:
            u = inform.urlsplit(cfg["inform_url"])
            socket.create_connection((u.hostname, u.port or 8080), 5).close()
            print("Controller reachable:", cfg["inform_url"])
        except (socket.error, OSError) as exc:
            print("Controller NOT reachable:", cfg["inform_url"], exc)


def web(cfg):
    import front
    if os.path.exists(front.OFF):
        os.remove(front.OFF)
    problem = front.start(cfg["web_port"])
    print("Page on port 443:", problem or ("ok" if front.works() else "it does not answer"))


def unweb(keep=True):
    import front
    if keep and os.path.isdir(os.path.dirname(front.OFF)):
        open(front.OFF, "w").close()
    lock = front.held(front.LOCK)
    if lock:                        # nobody holds it, so the number in it is an old one
        return lock.close() or print("page on port 443: not running")
    os.kill(int(open(front.LOCK).read()), signal.SIGTERM)
    print("page on port 443: ended")


def stop():
    """Ends the agent that holds boot.py's lock; a stale number in the file is never killed."""
    import time
    try:
        lock = open(boot.LOCK, "r+")
    except (IOError, OSError):
        return print("not running")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        print("not running")
    except (IOError, OSError):
        os.kill(int(lock.read()), signal.SIGTERM)
        for _ in range(50):     # until it is really gone
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except (IOError, OSError):
                time.sleep(0.1)
        print("agent stopped")


def change(store, **new):
    stop()      # first: a running agent would write its own copy over this
    cfg = store.load("config.json", agent.DEFAULTS)
    cfg.update(new)
    store.save("config.json", cfg)
    print("Saved")


def plan():
    a = agent.Agent(ios.Ios(), os.path.join(os.path.dirname(HERE), "state"))
    if not a.state["system_cfg"]:
        sys.exit("UniFi has not sent settings yet: adopt the switch first")
    a.poll()
    a.compare()
    for n in a.notes:
        print("!", n)
    for s in a.steps:
        print("! %s: %s" % (s["where"], s["what"]))
        print("\n".join(ios.masked(l) for l in s["lines"]))
    print("! %d things to change" % len(a.steps))


def renew(install):
    u = agent.Agent(ios.Ios(), os.path.join(os.path.dirname(HERE), "state")).updater
    try:
        (u.install if install else u.look)()
    except u.Problem as exc:
        sys.exit("Updates are off. To turn them on: ctl.py update offer" if u.mode == "off" else "That did not work: %s" % exc)
    if not u.offered():
        print("This is the newest version")
    elif install:
        stop()
        unweb(False)
        print("The EEM applet starts the new version within two minutes")
    else:
        print("To install it: ctl.py update install")


def main():
    os.umask(0o077)
    store = agent.Store(os.path.join(os.path.dirname(HERE), "state"))
    cfg = store.load("config.json", agent.DEFAULTS)
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "password":
        password = binascii.hexlify(os.urandom(8)).decode("ascii")
        change(store, web_password=agent.hash_password(password))
        print("Password of the page:", password)
    elif what == "inform" and len(sys.argv) > 2:
        problem = agent.url_problem(sys.argv[2])
        if problem:
            sys.exit("inform URL " + problem)
        change(store, inform_url=sys.argv[2])
    elif what == "uplink" and len(sys.argv) > 2:
        change(store, auto=False, uplink=ios.expand_ports(sys.argv[2])[0])
    elif what == "protect" and len(sys.argv) > 2:
        change(store, auto=False, protected=[] if sys.argv[2] == "none" else ios.expand_ports(sys.argv[2]))
    elif what == "apply" and sys.argv[2:] in (["on"], ["off"]):
        change(store, apply=sys.argv[2] == "on")
    elif what == "update" and sys.argv[2:] in (["offer"], ["auto"], ["off"]):
        change(store, update=sys.argv[2])
    elif what == "update" and sys.argv[2:] in ([], ["install"]):
        renew(len(sys.argv) > 2)
    elif what == "plan":
        plan()
    elif what == "check":
        check(cfg)
    elif what == "web":
        web(cfg)
    elif what == "unweb":
        unweb()
    elif what == "stop":
        stop()
        unweb(False)
    else:
        print(__doc__)


if __name__ == "__main__":
    main()
