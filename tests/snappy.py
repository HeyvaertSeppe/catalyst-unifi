"""Snappy in Python for the tests, written from its format description and not from 2960x/snappy.tcl."""


def decompress(z):
    i = size = shift = 0
    while True:
        c = z[i]
        i += 1
        size |= (c & 127) << shift
        shift += 7
        if c < 128:
            break
    out = bytearray()
    while i < len(z):
        c = z[i]
        i += 1
        if c & 3 == 0:
            n = c >> 2
            if n >= 60:
                k = n - 59
                n = int.from_bytes(z[i:i + k], "little")
                i += k
            assert i + n + 1 <= len(z)
            out += z[i:i + n + 1]
            i += n + 1
            continue
        if c & 3 == 1:
            n, off, i = (c >> 2 & 7) + 4, (c >> 5) << 8 | z[i], i + 1
        else:
            k = 2 if c & 3 == 2 else 4
            n, off, i = (c >> 2) + 1, int.from_bytes(z[i:i + k], "little"), i + k
        assert 0 < off <= len(out)
        for _ in range(n):
            out.append(out[-off])
    assert len(out) == size
    return bytes(out)

