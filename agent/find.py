"""Finds the UniFi controller: the name `unifi`, then every address of the management network, the nearest first."""
import json
import socket
import struct
import threading

import inform

WORKERS, RING = 48, 1024        # at a time, and per step: a step with a controller in it is the last


def who(host, timeout=2):
    """The uuid of the UniFi controller that takes informs at this address (its /status page says what it is), or None.
    An old one without a uuid gives ""."""
    conn = inform.httplib.HTTPConnection(host, 8080, timeout=timeout)
    try:
        conn.request("GET", "/status")
        meta = json.loads(conn.getresponse().read(4096).decode("utf-8")).get("meta", {})
        if meta.get("rc") == "ok" and (meta.get("uuid") or meta.get("server_version")):
            return str(meta.get("uuid") or "")
        return None
    except Exception:       # whatever else listens there is not a controller
        return None
    finally:
        conn.close()


def url(host):
    return "http://%s:8080/inform" % host


def hosts(ip, bits):
    """The addresses of the network of `ip` without itself, the nearest first; of a very large one the /16 around it."""
    if not 0 < bits < 31:
        return []
    me, size = struct.unpack("!I", socket.inet_aton(ip))[0], 1 << (32 - max(bits, 16))
    first = me & ~(size - 1)
    out = [n for n in range(first + 1, first + size - 1) if n != me]
    out.sort(key=lambda n: (abs((n >> 8) - (me >> 8)), n))
    return [socket.inet_ntoa(struct.pack("!I", n)) for n in out]


def sweep(todo):
    todo, found, seen, lock = list(todo), {}, set(), threading.Lock()
    order = dict((h, n) for n, h in enumerate(todo))
    todo.reverse()

    def look():
        while True:
            with lock:
                if not todo:
                    return
                h = todo.pop()
            uuid = who(h, 1)
            if uuid is not None:
                found[h] = uuid
    threads = [threading.Thread(target=look) for _ in range(min(WORKERS, len(todo)))]
    for t in threads:
        t.daemon = True
        t.start()
    for t in threads:
        t.join(120)
    out = []
    for h, uuid in sorted(found.items(), key=lambda x: order[x[0]]):
        if not uuid or uuid not in seen:        # one controller with two addresses
            seen.add(uuid)
            out.append((url(h), uuid))
    return out


def controllers(networks, uuid=None):
    """[(inform URL, uuid)] of the controllers in these [(own address, bits)], or only of the one with this uuid."""
    try:
        named = socket.gethostbyname("unifi")
        got = who(named)
        if got is not None and uuid in (None, got):
            return [(url(named), got)]
    except (socket.error, OSError):
        pass
    for ip, bits in networks:
        todo = hosts(ip, bits)
        while todo:
            found = [c for c in sweep(todo[:RING]) if uuid in (None, c[1])]
            if found:
                return found
            todo = todo[RING:]
    return []
