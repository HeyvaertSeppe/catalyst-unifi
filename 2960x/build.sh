#!/bin/bash
# For the switch: the agent with the encryption, without the comments that only cost flash and memory; and its page (the same one as
# the 3650's, with 2960x/backend.js behind it), which also goes into the installer.
set -e
cd "$(dirname "$0")"
mkdir -p ../dist/2960x
python3 - > ../dist/2960x/unifi2960x.tcl <<'END'
import subprocess
text = open("agent.tcl").read()
roots = subprocess.run(["python3", "roots.py"], check=True, capture_output=True, text=True).stdout.rstrip("\n")
print(text.split("\n")[0])
for part in ("crypto.tcl", "snappy.tcl", "update.tcl", "agent.tcl"):
    for l in open(part):
        if l.strip() and not l.lstrip().startswith("#"):
            print(l.rstrip("\n").replace("#ROOTS#", roots))
END
python3 - <<'END'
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
END
../installer/build.py
cp unifi-import.js ../dist/2960x/
ls -l ../dist/2960x
