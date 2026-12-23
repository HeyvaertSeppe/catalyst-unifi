"""Finds the UniFi controller on the management network: the name `unifi`, then every address of the network."""
import json
import socket
import threading

import inform


def answers(host, timeout=2):
    """Whether a UniFi controller takes informs at this address (its /status page says what it is)."""
    conn = inform.httplib.HTTPConnection(host, 8080, timeout=timeout)
    try:
        conn.request("GET", "/status")
        meta = json.loads(conn.getresponse().read(4096).decode("utf-8")).get("meta", {})
        return meta.get("rc") == "ok" and bool(meta.get("uuid") or meta.get("server_version"))
    except Exception:       # whatever else listens there is not a controller
        return False
    finally:
        conn.close()


def url(host):
    return "http://%s:8080/inform" % host


def controllers(own=None):
    """Inform URLs of the controllers found; `own` is this side's address, whose /24 is looked through."""
    try:
        named = socket.gethostbyname("unifi")
        if answers(named):
            return [url(named)]
    except (socket.error, OSError):
        pass
    if not own:
        return []
    hosts = ["%s.%d" % (own.rsplit(".", 1)[0], n) for n in range(1, 255)]
    found, lock = [], threading.Lock()

    def look():
        while True:
            with lock:
                if not hosts:
                    return
                h = hosts.pop(0)
            if answers(h, 1):
                found.append(h)
    threads = [threading.Thread(target=look) for _ in range(32)]
    for t in threads:
        t.daemon = True
        t.start()
    for t in threads:
        t.join(30)
    return [url(h) for h in sorted(found, key=lambda x: int(x.rsplit(".", 1)[1]))]
