#!/bin/bash
# A new version for everybody. It is built here and published by git: the devices read dist/versions.txt on the branch `main`
# of the repository, compare the number with their own, and fetch the file beside it. No GitHub Actions, no Releases page.
#
#   ./release.sh ap 1.1.0 "What is new, in one line"        the four access points (needs what eap245/build.sh says)
#   ./release.sh mr8300 1.1.0 "..."                         the router Linksys MR8300 (needs what mr8300/build.sh says)
#   ./release.sh 3650 1.1.0 "..."                           the agent of the Catalyst 3650
#   ./release.sh 2960x 2.5.0 "..."                          the agent of every Catalyst 2960, and its page
#   ./release.sh check                                      are the files in dist/ the ones that the list promises?
#
# Then, when you have tried it:   git add -A && git commit -m "..." && git push origin main
# The page of the 3650 and the 2960 is the same one (agent/ui.*): after a change there, release both.
set -euo pipefail
cd "$(dirname "$0")"

list() { python3 - "$@" <<'END'
import hashlib, os, re, subprocess, sys, time
FILES = [("eap245-v3", "dist/eap245/eap245v3-update.bin", "eap245/VERSION", r"(\S+)"), ("eap245-v1", "dist/eap245/eap245v1-update.bin", "eap245/VERSION", r"(\S+)"),
         ("eap225-v4", "dist/eap225/eap225v4-update.bin", "eap245/VERSION", r"(\S+)"), ("eap225-v3", "dist/eap225/eap225v3-update.bin", "eap245/VERSION", r"(\S+)"),
         ("mr8300", "dist/mr8300/mr8300-update.bin", "mr8300/VERSION", r"(\S+)"),
         ("catalyst-3650", "dist/unifi3650.tar", "agent/agent.py", r'(?m)^VERSION = "(\S+)"'),
         ("catalyst-2960x", "dist/2960x/unifi2960x.tcl", "2960x/agent.tcl", r"(?m)^set VERSION (\S+)"), ("catalyst-2960x-page", "dist/2960x/home.html", "2960x/agent.tcl", r"(?m)^set VERSION (\S+)")]
KIND, LIST = {"ap": "eap", "mr8300": "mr8300", "3650": "catalyst-3650", "2960x": "catalyst-2960x"}, "dist/versions.txt"
HEAD = ("# The newest version for every device. The devices read this file themselves; ./release.sh writes it.\n"
        "# device version date size sha256 md5 file | what is new\n")
def read(text):
    return dict((l.split()[0], l) for l in text.splitlines() if "|" in l and not l.startswith("#"))
rows = read(open(LIST).read()) if os.path.exists(LIST) else {}
def facts(path):
    b = open(path, "rb").read()
    return "%d %s %s %s" % (len(b), hashlib.sha256(b).hexdigest(), hashlib.md5(b).hexdigest(), path)
def own(source, rule):
    return re.search(rule, open(source).read()).group(1)
what = sys.argv[1]
if what == "newer":         # newer <kind> <version>: may this be the next one?
    n = lambda v: [int(x) for x in v.split(".")]
    if not re.match(r"\d+\.\d+\.\d+$", sys.argv[3]):
        sys.exit("a version is three numbers, like 1.2.0")
    done = read(subprocess.run(["git", "show", "HEAD:" + LIST], capture_output=True, text=True).stdout)     # not committed yet? then the same number again
    old = [r.split()[1] for d, r in done.items() if d.startswith(KIND[sys.argv[2]])]
    if old and n(sys.argv[3]) <= max(map(n, old)):
        sys.exit("the newest one is %s already; devices only take a higher number" % max(old, key=n))
elif what == "write":       # write <kind> <news>
    news = sys.argv[3].strip()
    if not news or not re.match(r"[\x20-\x7e]{1,200}$", news) or "|" in news:
        sys.exit("say what is new in one line of plain letters, at most 200, without |")
    for d, path, source, rule in FILES:
        if d.startswith(KIND[sys.argv[2]]):
            rows[d] = "%s %s %s %s | %s" % (d, own(source, rule), time.strftime("%Y-%m-%d", time.gmtime()), facts(path), news)
    with open(LIST + ".new", "w") as f:
        f.write(HEAD + "".join(rows[d] + "\n" for d, _, _, _ in FILES if d in rows) + "end\n")
    os.rename(LIST + ".new", LIST)
bad = 0
for d, path, source, rule in FILES:
    if what == "check" or what == "write" and d.startswith(KIND[sys.argv[2]]):
        ok = d in rows and facts(path) in rows[d] and rows[d].split()[1] == own(source, rule)
        bad += not ok
        print("%-20s %-8s %s" % (d, rows[d].split()[1] if d in rows else "-", "ok" if ok else "NOT RIGHT: the file or the version in the source is another one; release it again"))
sys.exit(1 if bad and what == "check" else 0)
END
}

case "${1:-}" in
	check) rc=0; list check || rc=1; python3 -B tests/links.py || rc=1; exit $rc;;
	ap|mr8300|3650|2960x) [ $# = 3 ] || { sed -n '5,9p' "$0"; exit 1; };;
	*) sed -n '2,14p' "$0"; exit 1;;
esac
list newer "$1" "$2"
case "$1" in
	ap) echo "$2" > eap245/VERSION; eap245/build.sh;;
	mr8300) echo "$2" > mr8300/VERSION; mr8300/build.sh;;
	3650) sed -i "s/^VERSION = .*/VERSION = \"$2\"/" agent/agent.py; ./build.sh > /dev/null;;
	2960x) sed -i "s/^set VERSION .*/set VERSION $2/" 2960x/agent.tcl; 2960x/build.sh > /dev/null;;
esac
list write "$1" "$3"
echo "
Built. Try it on a device of your own first (its page: Firmware, or the README of the switch). Then publish it:
    git add -A && git commit -m \"$1 $2: $3\" && git push origin main"
