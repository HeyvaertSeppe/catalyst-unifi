#!/usr/bin/env python3
"""Makes dist/install.tcl, the one script for every switch, out of the parts in this folder, the page of the 2960-X and the
certificates. The same file is in dist/2960x/ too, where it used to be."""
import os
import subprocess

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
