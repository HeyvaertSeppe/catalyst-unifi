"""agent/roots.pem as IOS writes certificates in its configuration: only those with RSA, which every version of IOS can check."""
import binascii
import os
import re
import ssl

PEM = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "agent", "roots.pem")
roots, names = [], []
for name, pem in re.findall(r"CN = ([^\n]*?) notAfter.*\n(-----BEGIN[^#]*)", open(PEM).read()):
    der = ssl.PEM_cert_to_DER_cert(pem.strip() + "\n")
    if binascii.unhexlify("2a864886f70d010101") not in der:
        continue
    at = der.index(b"\xa0\x03\x02\x01\x02\x02") + 6      # version 3, then the serial number
    serial = binascii.hexlify(der[at + 1:at + 1 + der[at]].lstrip(b"\0")).decode().upper()
    h = binascii.hexlify(der).decode().upper()
    name = "unifi-" + re.sub(r"\W+", "-", name.lower())[:24].strip("-")
    names.append(name)
    roots += ["crypto pki trustpoint " + name, " enrollment terminal", " revocation-check none", "crypto pki certificate chain " + name, " certificate ca " + serial]
    roots += ["  " + " ".join(h[i:i + 72][j:j + 8] for j in range(0, len(h[i:i + 72]), 8)) for i in range(0, len(h), 72)] + ["  quit"]
assert len(names) == 3, names
print("\n".join(roots + ["end"]))
