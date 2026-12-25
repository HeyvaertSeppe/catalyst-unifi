#!/bin/bash
# Two files for the switch: the agent with the encryption, without the comments that only cost flash and memory; and the
# installer, with the page of the switch in it (the same page as the 3650's, with 2960x/backend.js behind it).
set -e
cd "$(dirname "$0")"
mkdir -p ../dist/2960x
{ head -1 agent.tcl; cat crypto.tcl snappy.tcl agent.tcl | grep -v '^ *#' | grep -v '^$'; } > ../dist/2960x/unifi2960x.tcl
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
print(read("install.tcl").replace("#PAGE#\n", "set PAGE {" + page + "}\n"), end="")
END
cp unifi-import.js ../dist/2960x/
ls -l ../dist/2960x
