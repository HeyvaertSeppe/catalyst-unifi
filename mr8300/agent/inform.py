"""The UniFi inform packet and its HTTP POST. Layout as documented in dragoman's docs/protocol.md (NOTICE)."""
import binascii
import json
import os
import re
import struct
import zlib

import aes

try:
    import httplib
    from urlparse import urlsplit
except ImportError:
    import http.client as httplib
    from urllib.parse import urlsplit

DEFAULT_KEY = "ba86f2bbe107c7c57eb5f2690775c712"
HEADER = struct.Struct(">4sI6sH16sII")
ENCRYPTED, ZLIB, SNAPPY, GCM = 1, 2, 4, 8
MAX_PACKET, MAX_PAYLOAD = 2 * 1024 * 1024, 8 * 1024 * 1024


class InformError(ValueError):
    pass


def valid_key(key):
    return bool(re.match(r"^[0-9a-fA-F]{32}$", str(key or "")))


def encode(obj, mac, key):
    body = zlib.compress(json.dumps(obj).encode("utf-8"), 6)
    iv = os.urandom(16)
    head = HEADER.pack(b"TNBU", 0, binascii.unhexlify(mac.replace(":", "").encode("ascii")),
                       ENCRYPTED | ZLIB | GCM, iv, 1, len(body) + 16)
    return head + aes.GCM(binascii.unhexlify(key.encode("ascii"))).seal(iv, body, head)


def decode(raw, key, mac=None):
    """The JSON object in a packet. Unencrypted packets are refused: anyone on the path could make one."""
    if len(raw) < HEADER.size:
        raise InformError("answer too short")
    magic, _, hw, flags, iv, _, size = HEADER.unpack(raw[:40])
    if magic != b"TNBU":
        raise InformError("not an inform answer")
    if mac and hw != binascii.unhexlify(mac.replace(":", "").encode("ascii")):
        raise InformError("answer is for another device")
    data = raw[40:40 + size]
    if len(data) != size:
        raise InformError("answer cut short")
    if not flags & ENCRYPTED:
        raise InformError("answer is not encrypted")
    if key != DEFAULT_KEY and not flags & GCM:
        raise InformError("answer to an adopted device is not AES-GCM")
    k = binascii.unhexlify(key.encode("ascii"))
    try:
        data = aes.GCM(k).open(iv, data, raw[:40]) if flags & GCM else aes.cbc_decrypt(k, iv, data)
        if flags & SNAPPY:
            raise InformError("snappy answer (never sent to a zlib device)")
        if flags & ZLIB:
            z = zlib.decompressobj()
            data = z.decompress(data, MAX_PAYLOAD)
            if z.unconsumed_tail:
                raise InformError("answer too large")
        out = json.loads(data.decode("utf-8"))
    except (zlib.error, ValueError) as exc:
        raise InformError(str(exc))
    if not isinstance(out, dict):
        raise InformError("answer is not an object")
    return out


def post(url, packet, timeout=20):
    """(status, body). Redirects are never followed. Raises OSError / IOError / InformError."""
    u = urlsplit(str(url))   # str: Python 2.7 cannot join a unicode URL (from config.json) with a binary body
    # A Python built without SSL has no HTTPSConnection. The inform is encrypted by itself; http is what UniFi uses.
    cls = getattr(httplib, "HTTPSConnection", None) if u.scheme == "https" else httplib.HTTPConnection
    if cls is None:
        raise InformError("this Python has no SSL: use an http:// inform URL")
    conn = cls(u.hostname, u.port or (443 if u.scheme == "https" else 8080), timeout=timeout)
    try:
        conn.request("POST", u.path or "/inform", packet,
                     {"Content-Type": "application/x-binary", "User-Agent": "AirControl Agent v1.0"})
        resp = conn.getresponse()
        body = resp.read(MAX_PACKET + 1)
        if len(body) > MAX_PACKET:
            raise InformError("answer too large")
        return resp.status, body
    except httplib.HTTPException as exc:
        raise InformError("not an HTTP answer: %r" % exc)
    finally:
        conn.close()
