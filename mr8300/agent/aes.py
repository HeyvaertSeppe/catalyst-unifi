"""AES-128 (CBC and GCM) in plain Python: Guest Shell on a Catalyst 3650 has no compiler and no crypto package.

Only what the UniFi inform needs. Checked in tests/test_wire.py against the `cryptography` package. Not constant-time:
do not reuse it where an attacker can time single operations.
"""
import struct


def _tables():
    sbox, p, q = [0] * 256, 1, 1
    while True:
        p = (p ^ (p << 1) ^ (0x1B if p & 0x80 else 0)) & 0xFF
        q ^= q << 1
        q ^= q << 2
        q ^= q << 4
        q &= 0xFF
        if q & 0x80:
            q ^= 0x09
        x = q
        for n in (1, 2, 3, 4):
            x ^= ((q << n) | (q >> (8 - n))) & 0xFF
        sbox[p] = x ^ 0x63
        if p == 1:
            break
    sbox[0] = 0x63
    inv = [0] * 256
    for i, s in enumerate(sbox):
        inv[s] = i
    return sbox, inv


def _mul(a, b):
    r = 0
    while b:
        if b & 1:
            r ^= a
        a = (a << 1) ^ (0x11B if a & 0x80 else 0)
        b >>= 1
    return r & 0xFF


SBOX, INV = _tables()


def _rot(t):
    return [((w >> 8) | (w << 24)) & 0xFFFFFFFF for w in t]


T0 = [(_mul(s, 2) << 24) | (s << 16) | (s << 8) | _mul(s, 3) for s in SBOX]
T1 = _rot(T0)
T2 = _rot(T1)
T3 = _rot(T2)
D0 = [(_mul(s, 14) << 24) | (_mul(s, 9) << 16) | (_mul(s, 13) << 8) | _mul(s, 11) for s in INV]
D1 = _rot(D0)
D2 = _rot(D1)
D3 = _rot(D2)
_W4 = struct.Struct(">4I")
_Q2 = struct.Struct(">2Q")


class AES(object):
    def __init__(self, key):
        if len(key) != 16:
            raise ValueError("AES-128 takes a 16-byte key")
        w, rcon = list(_W4.unpack(bytes(key))), 1
        for i in range(4, 44):
            t = w[i - 1]
            if i % 4 == 0:
                t = ((t << 8) | (t >> 24)) & 0xFFFFFFFF
                t = (SBOX[t >> 24] << 24 | SBOX[t >> 16 & 255] << 16 | SBOX[t >> 8 & 255] << 8 | SBOX[t & 255])
                t ^= rcon << 24
                rcon = _mul(rcon, 2)
            w.append(w[i - 4] ^ t)
        self.ek = [tuple(w[i:i + 4]) for i in range(0, 44, 4)]
        dk = [self.ek[10]]
        for r in range(9, 0, -1):
            dk.append(tuple(D0[SBOX[x >> 24]] ^ D1[SBOX[x >> 16 & 255]] ^ D2[SBOX[x >> 8 & 255]] ^ D3[SBOX[x & 255]]
                            for x in self.ek[r]))
        dk.append(self.ek[0])
        self.dk = dk

    def words(self, a, b, c, d):
        """Encrypt one block given and returned as four 32-bit words."""
        ek = self.ek
        k = ek[0]
        a, b, c, d = a ^ k[0], b ^ k[1], c ^ k[2], d ^ k[3]
        for r in range(1, 10):
            k = ek[r]
            a, b, c, d = (
                T0[a >> 24] ^ T1[b >> 16 & 255] ^ T2[c >> 8 & 255] ^ T3[d & 255] ^ k[0],
                T0[b >> 24] ^ T1[c >> 16 & 255] ^ T2[d >> 8 & 255] ^ T3[a & 255] ^ k[1],
                T0[c >> 24] ^ T1[d >> 16 & 255] ^ T2[a >> 8 & 255] ^ T3[b & 255] ^ k[2],
                T0[d >> 24] ^ T1[a >> 16 & 255] ^ T2[b >> 8 & 255] ^ T3[c & 255] ^ k[3])
        k, s = ek[10], SBOX
        return ((s[a >> 24] << 24 | s[b >> 16 & 255] << 16 | s[c >> 8 & 255] << 8 | s[d & 255]) ^ k[0],
                (s[b >> 24] << 24 | s[c >> 16 & 255] << 16 | s[d >> 8 & 255] << 8 | s[a & 255]) ^ k[1],
                (s[c >> 24] << 24 | s[d >> 16 & 255] << 16 | s[a >> 8 & 255] << 8 | s[b & 255]) ^ k[2],
                (s[d >> 24] << 24 | s[a >> 16 & 255] << 16 | s[b >> 8 & 255] << 8 | s[c & 255]) ^ k[3])

    def encrypt(self, block):
        return _W4.pack(*self.words(*_W4.unpack(bytes(block))))

    def decrypt(self, block):
        a, b, c, d = _W4.unpack(bytes(block))
        dk = self.dk
        k = dk[0]
        a, b, c, d = a ^ k[0], b ^ k[1], c ^ k[2], d ^ k[3]
        for r in range(1, 10):
            k = dk[r]
            a, b, c, d = (
                D0[a >> 24] ^ D1[d >> 16 & 255] ^ D2[c >> 8 & 255] ^ D3[b & 255] ^ k[0],
                D0[b >> 24] ^ D1[a >> 16 & 255] ^ D2[d >> 8 & 255] ^ D3[c & 255] ^ k[1],
                D0[c >> 24] ^ D1[b >> 16 & 255] ^ D2[a >> 8 & 255] ^ D3[d & 255] ^ k[2],
                D0[d >> 24] ^ D1[c >> 16 & 255] ^ D2[b >> 8 & 255] ^ D3[a & 255] ^ k[3])
        k, s = dk[10], INV
        return _W4.pack(
            (s[a >> 24] << 24 | s[d >> 16 & 255] << 16 | s[c >> 8 & 255] << 8 | s[b & 255]) ^ k[0],
            (s[b >> 24] << 24 | s[a >> 16 & 255] << 16 | s[d >> 8 & 255] << 8 | s[c & 255]) ^ k[1],
            (s[c >> 24] << 24 | s[b >> 16 & 255] << 16 | s[a >> 8 & 255] << 8 | s[d & 255]) ^ k[2],
            (s[d >> 24] << 24 | s[c >> 16 & 255] << 16 | s[b >> 8 & 255] << 8 | s[a & 255]) ^ k[3])


def cbc_decrypt(key, iv, data):
    if not data or len(data) % 16:
        raise ValueError("CBC data is not whole blocks")
    aes, prev, out = AES(key), _Q2.unpack(bytes(iv)), []
    for i in range(0, len(data), 16):
        block = data[i:i + 16]
        p = _Q2.unpack(aes.decrypt(block))
        out.append(_Q2.pack(p[0] ^ prev[0], p[1] ^ prev[1]))
        prev = _Q2.unpack(bytes(block))
    text = b"".join(out)
    pad = bytearray(text[-1:])[0]
    if not 1 <= pad <= 16 or text[-pad:] != bytes(bytearray([pad]) * pad):
        raise ValueError("bad CBC padding")
    return text[:-pad]


_R = 0xE1000000000000000000000000000000
# The reduction of the byte shifted out when a GHASH value moves right by eight bits.
_RED = []
for _i in range(256):
    _v = _i
    for _j in range(8):
        _v = (_v >> 1) ^ (_R if _v & 1 else 0)
    _RED.append(_v)


class GCM(object):
    """AES-128-GCM with any IV length (the inform uses 16 bytes) and a 16-byte tag."""

    def __init__(self, key):
        self.aes = AES(key)
        hi, lo = _Q2.unpack(self.aes.encrypt(b"\0" * 16))
        # table[b] = b * H for a byte b in the top (first) byte position
        table, v = [0] * 256, hi << 64 | lo
        bit = 0x80
        while bit:
            table[bit] = v
            v = (v >> 1) ^ (_R if v & 1 else 0)
            bit >>= 1
        for i in range(1, 256):
            low = i & -i
            if i != low:
                table[i] = table[i ^ low] ^ table[low]
        self.table = table

    def _ghash(self, *parts):
        table, red, y = self.table, _RED, 0
        for data in parts:
            data = bytes(data)
            if len(data) % 16:
                data += b"\0" * (16 - len(data) % 16)
            for i in range(0, len(data), 16):
                hi, lo = _Q2.unpack(data[i:i + 16])
                y ^= hi << 64 | lo
                z = 0
                for _ in range(16):
                    z = (z >> 8) ^ red[z & 255] ^ table[y & 255]
                    y >>= 8
                y = z
        return y

    def _crypt(self, iv, data):
        j0 = self._ghash(iv, _Q2.pack(0, len(iv) * 8)) if len(iv) != 12 else \
            int(struct.unpack(">Q", bytes(iv[:8]))[0] << 64 | struct.unpack(">I", bytes(iv[8:]))[0] << 32 | 1)
        a, b, c, n = _W4.unpack(_Q2.pack(j0 >> 64, j0 & 0xFFFFFFFFFFFFFFFF))
        words, out, start = self.aes.words, [], n
        size = len(data)
        data = bytes(data) + b"\0" * (-size % 16)
        for i in range(0, len(data), 16):
            n = (n + 1) & 0xFFFFFFFF
            k = words(a, b, c, n)
            d = _W4.unpack(data[i:i + 16])
            out.append(_W4.pack(d[0] ^ k[0], d[1] ^ k[1], d[2] ^ k[2], d[3] ^ k[3]))
        return b"".join(out)[:size], self.aes.encrypt(_W4.pack(a, b, c, start))

    def _tag(self, aad, ct, mask):
        y = self._ghash(aad, ct, _Q2.pack(len(aad) * 8, len(ct) * 8))
        hi, lo = _Q2.unpack(mask)
        return _Q2.pack((y >> 64) ^ hi, (y & 0xFFFFFFFFFFFFFFFF) ^ lo)

    def seal(self, iv, data, aad):
        ct, mask = self._crypt(iv, data)
        return ct + self._tag(aad, ct, mask)

    def open(self, iv, data, aad):
        if len(data) < 16:
            raise ValueError("GCM data shorter than its tag")
        ct, tag = data[:-16], bytearray(data[-16:])
        text, mask = self._crypt(iv, ct)
        bad = 0
        for x, y in zip(tag, bytearray(self._tag(aad, ct, mask))):
            bad |= x ^ y
        if bad:
            raise ValueError("GCM tag does not match (wrong key?)")
        return text
