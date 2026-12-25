"""HTTPS on port 443, where Cisco's own page was: takes the browser's connection and passes it on to the agent's page.

boot.py starts this with sudo, because Guest Shell lets only root listen below port 1024; it gives those rights up at once.
The certificate is made here the first time (state/web.pem). Browsers warn about it, as they did about Cisco's own."""
from __future__ import print_function

import binascii
import fcntl
import hashlib
import os
import pty
import select
import signal
import socket
import ssl
import sys
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
PEM = os.path.join(os.path.dirname(HERE), "state", "web.pem")
OFF = os.path.join(os.path.dirname(PEM), "no-https")       # there after `ctl.py unweb`
LOCK, PORT = "/tmp/unifi3650-web.lock", 443
SMALL = [p for p in range(3, 2000, 2) if all(p % q for q in range(3, int(p ** 0.5) + 1, 2))]


# --- a self-signed certificate, without counting on an openssl command in Guest Shell -------------------------------------
def number(data):
    return int(binascii.hexlify(data), 16)


def prime(bits):
    while True:
        n = number(os.urandom(bits // 8)) | (3 << (bits - 2)) | 1
        if all(n % p for p in SMALL) and n % 65537 != 1:
            d, r = n - 1, 0
            while not d & 1:
                d, r = d >> 1, r + 1
            for _ in range(24):      # Miller-Rabin
                x = pow(number(os.urandom(bits // 8 - 1)) + 2, d, n)
                if x not in (1, n - 1):
                    for _ in range(r - 1):
                        x = x * x % n
                        if x == n - 1:
                            break
                    else:
                        break
            else:
                return n


def inverse(a, m):
    x, y, r, s = 0, 1, m, a % m
    while s:
        q = r // s
        x, y, r, s = y, x - q * y, s, r - q * s
    return x % m


def der(tag, *parts):
    body = b"".join(parts)
    n = len(body)
    size = bytearray([n]) if n < 128 else bytearray([129, n]) if n < 256 else bytearray([130, n >> 8, n & 255])
    return bytes(bytearray([tag]) + size) + body


def integer(n):
    h = "%x" % n
    h = "0" * (len(h) % 2) + h
    return der(2, binascii.unhexlify(("00" if int(h[0], 16) > 7 else "") + h))


def oid(h):
    return der(6, binascii.unhexlify(h))


def pem(kind, data):
    b = binascii.b2a_base64(data).decode("ascii").replace("\n", "")
    return "-----BEGIN %s-----\n%s\n-----END %s-----\n" % (kind, "\n".join(b[i:i + 64] for i in range(0, len(b), 64)), kind)


def certificate(name="catalyst.local", bits=2048):
    e = 65537
    p, q = prime(bits // 2), prime(bits // 2)
    n, d = p * q, inverse(e, (p - 1) * (q - 1))
    sha256 = der(0x30, oid("2a864886f70d01010b"), der(5))
    who = der(0x30, der(0x31, der(0x30, oid("550403"), der(12, name.encode("ascii")))))
    public = der(0x30, der(0x30, oid("2a864886f70d010101"), der(5)), der(3, b"\0", der(0x30, integer(n), integer(e))))
    # fixed dates: the clock of a switch may stand anywhere
    dates = der(0x30, der(23, b"200101000000Z"), der(23, b"451231235959Z"))
    more = der(0xa3, der(0x30, der(0x30, oid("551d11"), der(4, der(0x30, der(0x82, name.encode("ascii"))))),
                         der(0x30, oid("551d25"), der(4, der(0x30, oid("2b06010505070301"))))))
    body = der(0x30, der(0xa0, integer(2)), integer(number(os.urandom(15)) + 1), sha256, who, dates, who, public, more)
    digest = der(0x30, der(0x30, oid("608648016503040201"), der(5)), der(4, hashlib.sha256(body).digest()))
    size = bits // 8
    block = b"\0\1" + b"\xff" * (size - 3 - len(digest)) + b"\0" + digest
    signature = binascii.unhexlify("%0*x" % (2 * size, pow(number(block), d, n)))
    key = der(0x30, integer(0), integer(n), integer(e), integer(d), integer(p), integer(q), integer(d % (p - 1)), integer(d % (q - 1)),
              integer(inverse(q, p)))
    return pem("RSA PRIVATE KEY", key) + pem("CERTIFICATE", der(0x30, body, sha256, der(3, b"\0", signature)))


def make_pem():
    if not os.path.exists(PEM):
        if not os.path.isdir(os.path.dirname(PEM)):
            os.makedirs(os.path.dirname(PEM), 0o700)
        fd = os.open(PEM + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(certificate())
        os.rename(PEM + ".new", PEM)


# --- the server --------------------------------------------------------------------------------------------------------------
def context():
    c = ssl.SSLContext(getattr(ssl, "PROTOCOL_TLS_SERVER", ssl.PROTOCOL_SSLv23))
    c.options |= ssl.OP_NO_SSLv2 | ssl.OP_NO_SSLv3 | getattr(ssl, "OP_NO_TLSv1", 0) | getattr(ssl, "OP_NO_TLSv1_1", 0)
    c.load_cert_chain(PEM)
    return c


def serve_one(plain, ctx, target):
    a = b = None
    try:
        plain.settimeout(20)
        a = ctx.wrap_socket(plain, server_side=True)
        b = socket.create_connection(target, 10)
        while True:
            ready = [a] if a.pending() else select.select([a, b], [], [], 60)[0]
            if not ready:
                return
            for s in ready:
                data = s.recv(16384)
                if not data:
                    if s is b:
                        a.settimeout(2)
                        a.unwrap()      # says that this was all of it
                    return
                (b if s is a else a).sendall(data)
    except (ssl.SSLError, socket.error, OSError, ValueError):
        pass
    finally:
        for s in (a or plain, b):
            if s:
                s.close()


def serve(listener, ctx, target):
    while True:
        try:
            s, _ = listener.accept()
        except (socket.error, OSError):
            continue
        t = threading.Thread(target=serve_one, args=(s, ctx, target))
        t.daemon = True
        t.start()


def held(name):
    """The lock of a running one, or None when one runs already."""
    lock = open(name, "a+")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return lock
    except (IOError, OSError):
        return None


def main(name, port, target_port, uid, gid):
    lock = held(name)
    if not lock:
        return
    ctx = context()
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        listener.bind(("0.0.0.0", port))
    except (socket.error, OSError) as exc:
        sys.exit("%s (is `ip http secure-server` still on?)" % exc)
    listener.listen(20)
    if os.getuid() == 0 and uid:
        os.fchown(lock.fileno(), uid, gid)
        os.setgroups([])
        os.setgid(gid)
        os.setuid(uid)
    signal.signal(signal.SIGHUP, signal.SIG_IGN)
    ready, tell = os.pipe()
    if os.fork():
        os.close(tell)
        os.read(ready, 1)           # the terminal may only go once the other is free of it
        os._exit(0)
    os.setsid()
    os.chdir("/")
    null = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1, 2):
        os.dup2(null, fd)
    lock.seek(0)
    lock.truncate()
    lock.write("%d\n" % os.getpid())
    lock.flush()
    os.write(tell, b"1")
    os.close(tell)
    os.close(ready)
    serve(listener, ctx, ("127.0.0.1", target_port))


def start(target_port, port=PORT):
    """From boot.py, as the user of Guest Shell. Returns what went wrong, or an empty text."""
    lock = held(LOCK)
    if not lock:
        return ""
    lock.close()
    try:
        make_pem()
    except (IOError, OSError) as exc:
        return "no certificate: %s" % exc
    args = [sys.executable, os.path.abspath(__file__), PEM, LOCK, str(port), str(target_port), str(os.getuid()), str(os.getgid())]
    if os.getuid():
        args = ["sudo", "-n"] + args
    pid, fd = pty.fork()        # sudo may want a terminal, and EEM gives none
    if not pid:
        try:
            os.execvp(args[0], args)
        except OSError as exc:
            print(exc)
        os._exit(1)
    said = b""
    while True:
        try:
            data = os.read(fd, 1024)
        except OSError:
            break
        if not data:
            break
        said += data
    os.close(fd)
    status = os.waitpid(pid, 0)[1]
    return said.decode("utf-8", "replace").strip() or "it did not start" if status else ""


def works(port=PORT):
    """Is it this agent's page that answers on port 443?"""
    s = None
    try:
        # it has to be the certificate that was made here, so no other server can pass for this one
        c = ssl.create_default_context(cafile=PEM)
        c.check_hostname = False
        s = c.wrap_socket(socket.create_connection(("127.0.0.1", port), 10))
        s.sendall(b"GET /backend.js HTTP/1.0\r\n\r\n")
        got = b""
        while b"const backend" not in got:
            data = s.recv(4096)
            if not data:
                return False
            got += data
        return True
    except (ssl.SSLError, socket.error, OSError, ValueError):
        return False
    finally:
        if s:
            s.close()


if __name__ == "__main__":
    PEM = sys.argv[1]
    main(sys.argv[2], *[int(x) for x in sys.argv[3:7]])
