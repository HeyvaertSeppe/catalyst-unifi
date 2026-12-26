#!/usr/bin/env python3
"""Makes dist/install.tcl, the one script for every switch, out of the parts in this folder, the page of the 2960-X and the
certificates. The same file is in dist/2960x/ too, where it used to be. Then the two zips for people who download it: a browser shows a script
instead of saving it, and these have every file that a switch needs."""
import os
import subprocess
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def read(*p):
    with open(os.path.join(ROOT, *p), encoding="ascii") as f:
        return f.read()


page, roots = read("dist", "2960x", "home.html"), subprocess.run(["python3", os.path.join(ROOT, "2960x", "roots.py")], check=True, capture_output=True, text=True).stdout
text = read("installer", "install.tcl")
for mark, new in (("#PAGE#\n", "set PAGE {" + page + "}\n"), ("#ROOTS#\n", "set ROOTS {" + roots + "}\n"),
                  ("#PARTS#\n", read("installer", "2960x.tcl") + "\n" + read("installer", "3650.tcl") + "\n")):
    assert text.count(mark) == 1, mark
    text = text.replace(mark, new)
for p in ("install.tcl", os.path.join("2960x", "install.tcl")):
    with open(os.path.join(ROOT, "dist", p), "w") as f:
        f.write(text)

ZIPS = {"catalyst-2960.zip": ("dist/install.tcl", "dist/2960x/unifi2960x.tcl", "2960x/unifi-import.js"),
        "catalyst-3650.zip": ("dist/install.tcl", "dist/unifi3650.tar", "ios-setup.txt")}
for name, files in ZIPS.items():
    if not all(os.path.exists(os.path.join(ROOT, p)) for p in files):
        continue            # the other build has not run yet
    with zipfile.ZipFile(os.path.join(ROOT, "dist", name), "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for p in files:
            with open(os.path.join(ROOT, p), "rb") as f:        # with a fixed date, so that the same files make the same zip
                z.writestr(zipfile.ZipInfo(os.path.basename(p), (2026, 1, 1, 0, 0, 0)), f.read(), zipfile.ZIP_DEFLATED, 9)
