#!/bin/bash
# Two files for the switch: the agent with the encryption, without the comments that only cost flash and memory; and the
# installer, with the page of the switch in it (the same page as the 3650's, with 2960x/backend.js behind it).
set -e
cd "$(dirname "$0")"
mkdir -p ../dist/2960x
python3 - > ../dist/2960x/unifi2960x.tcl <<'END'
# roots.pem as IOS writes certificates in its configuration: only those with RSA, which every version of IOS can check
import binascii, re, ssl
text = open("agent.tcl").read()
roots, names = [], []
for name, pem in re.findall(r"CN = ([^\n]*?) notAfter.*\n(-----BEGIN[^#]*)", open("../agent/roots.pem").read()):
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
print(text.split("\n")[0])
for part in ("crypto.tcl", "snappy.tcl", "update.tcl", "agent.tcl"):
    for l in open(part):
        if l.strip() and not l.lstrip().startswith("#"):
            print(l.rstrip("\n").replace("#ROOTS#", "\n".join(roots + ["end"])))
END
python3 - > ../dist/2960x/install.tcl <<'END'
import re
def read(p): return open(p).read()
def js(p): return "\n".join(l.strip() for l in read(p).split("\n") if l.strip() and not l.strip().startswith("//"))
page = "\n".join(l.strip() for l in read("../agent/ui.html").split("\n"))
for tag, new in (('<link rel="stylesheet" href="/ui.css">', "<style>\n" + read("../agent/ui.css").strip() + "\n</style>"),
                 ('<script src="/backend.js"></script>', "<script>\n" + js("backend.js")),
                 ('<script src="/ui.js"></script>', js("../agent/ui.js").replace('"use strict";\n', "") + "\n</script>")):
    assert page.count(tag) == 1, tag
    page = page.replace(tag, new)
page = page.strip() + "\n"
page.encode("ascii")
# it stands between braces in the installer, where Tcl counts the braces and leaves everything else alone
depth = 0
for c in re.sub(r"\\\\.", "", page, flags=re.S):
    depth += (c == "{") - (c == "}")
    assert depth >= 0, "a } too many"
assert depth == 0 and "\\\n" not in page, "braces of the page do not match"
open("../dist/2960x/home.html", "w").write(page)
print(read("install.tcl").replace("#PAGE#\n", "set PAGE {" + page + "}\n"), end="")
END
cp unifi-import.js ../dist/2960x/
ls -l ../dist/2960x
