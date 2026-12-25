"""Starts the agent in Guest Shell, once. The EEM applet in ios-setup.txt runs this every two minutes, so it also
brings the agent back after a reload or a crash: it leaves at once while the agent holds the lock.

    guestshell run python /flash/unifi3650/agent/boot.py            start in the background
    guestshell run python /flash/unifi3650/agent/boot.py -f         run in the foreground, to watch it
"""
from __future__ import print_function

import fcntl
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(os.path.dirname(HERE), "state")
LOCK, LOG = "/tmp/unifi3650.lock", "/tmp/unifi3650.log"


def https():
    """The page on port 443. Without it there is still the plain one, so this never keeps the agent from starting."""
    try:
        import agent
        import front
        problem = not os.path.exists(front.OFF) and front.start(agent.Store(STATE).load("config.json", agent.DEFAULTS)["web_port"])
    except Exception as exc:
        problem = str(exc)
    if problem:
        print("page on port 443: %s" % problem)


def main():
    sys.path.insert(0, HERE)
    os.umask(0o077)
    lock = open(LOCK, "a+")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except (IOError, OSError):
        print("already running")
        https()
        return
    import update
    if update.count_start():
        print("the new version did not work; the old one is back")
        lock.close()
        os.execv(sys.executable, [sys.executable, os.path.join(HERE, "boot.py")] + sys.argv[1:])
    https()
    if "-f" not in sys.argv:
        if os.path.exists(LOG) and os.path.getsize(LOG) > 500000:
            os.rename(LOG, LOG + ".1")
        if os.fork():
            print("started; log in %s" % LOG)
            os._exit(0)
        os.setsid()
        if os.fork():
            os._exit(0)
        os.chdir("/")
        out = os.open(LOG, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        null = os.open(os.devnull, os.O_RDONLY)
        os.dup2(null, 0)
        os.dup2(out, 1)
        os.dup2(out, 2)
    lock.seek(0)
    lock.truncate()
    lock.write("%d\n" % os.getpid())   # for ctl.py stop
    lock.flush()
    import agent
    import ios
    import web
    a = agent.Agent(ios.Ios(), STATE)
    web.start(a)
    a.run()


if __name__ == "__main__":
    main()
