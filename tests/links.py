#!/usr/bin/env python3
"""Do the links in the guides lead somewhere, and does pressing the name of a file for a device download it? No internet needed.

A browser saves a .bin or .zip from raw.githubusercontent.com, but shows a script or a .txt; so what goes on a device is linked as one of the first two."""
import os
import re
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = "https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/"
bad = []


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


def prose(text):
    """Without the examples: the indented blocks, and what is between ```."""
    text = re.sub(r"(?ms)^```.*?^```", "", text)
    return re.sub(r"(?m)^( {4}|\t)(?! *([-*]|\d+\.) )(?! *\|).*$", "", text)


def anchors(p):
    out = set()
    for h in re.findall(r"(?m)^#+ +(.+?)\s*$", read(p)):
        h = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", h).lower()
        out.add(re.sub(r"[^\w\- ]", "", h).replace(" ", "-"))
    return out


guides = sorted(os.path.relpath(os.path.join(d, n), ROOT) for d, dirs, names in os.walk(ROOT) for n in names if n.endswith(".md") and ".git" not in d.split(os.sep))
for g in guides:
    text = read(g)
    known = dict(re.findall(r"(?m)^\[([^\]]+)\]: +(\S+)$", text))
    used = re.findall(r"\]\[([^\]]+)\]", text)
    bad += ["%s: [%s] leads nowhere" % (g, r) for r in used if r not in known] + ["%s: [%s] is not used" % (g, r) for r in known if r not in used]
    for to in re.findall(r"\]\(([^)\s]+)\)", text) + list(known.values()):
        if to.startswith(RAW):
            p = to[len(RAW):]
            if not os.path.isfile(os.path.join(ROOT, p)):
                bad.append("%s: %s is not there" % (g, p))
        elif not re.match(r"https?:", to):
            p, _, a = to.partition("#")
            p = os.path.normpath(os.path.join(os.path.dirname(g), p)) if p else g
            if not os.path.exists(os.path.join(ROOT, p)):
                bad.append("%s: %s is not there" % (g, to))
            elif a and a not in anchors(p):
                bad.append("%s: %s has no part #%s" % (g, p, a))
    for m in re.finditer(r"(\[?)`([\w-]+(?:-install|-update)?\.(?:bin|zip))`(\]?)", prose(text)):
        if os.path.exists(os.path.join(ROOT, "dist", m.group(2))) or re.search(r"-(install|update)\.bin$", m.group(2)):
            to = re.match(r"(?:\[([^\]]+)\]|\(([^)]+)\))", prose(text)[m.end():])
            url = to and (known.get(to.group(1)) or to.group(2) or "")
            if not url or not url.startswith(RAW) or os.path.basename(url) != m.group(2):
                bad.append("%s: pressing %s does not download it" % (g, m.group(2)))
for name, files in (("catalyst-2960.zip", ("dist/install.tcl", "dist/2960x/unifi2960x.tcl", "2960x/unifi-import.js")),
                    ("catalyst-3650.zip", ("dist/install.tcl", "dist/unifi3650.tar", "ios-setup.txt"))):
    with zipfile.ZipFile(os.path.join(ROOT, "dist", name)) as z:
        for p in files:
            with open(os.path.join(ROOT, p), "rb") as f:
                if z.read(os.path.basename(p)) != f.read():
                    bad.append("dist/%s has an old %s: run installer/build.py" % (name, os.path.basename(p)))
print("\n".join(bad) or "%d guides: every link leads somewhere, and the files download" % len(guides))
sys.exit(bool(bad))
