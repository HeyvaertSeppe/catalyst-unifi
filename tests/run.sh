#!/bin/sh
# tests/run.sh [python ...] - every test class at the same time, on each Python given (default python2.7 and python3)
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
[ $# -gt 0 ] || set -- python2.7 python3
n=0
for py in "$@"; do
  n=$((n+1))
  for c in $(sed -n 's/^class \(\w*\)(\(Base\|unittest.TestCase\)):.*/\1/p' tests/test_catalyst.py | grep -v '^Base$'); do
    ("$py" tests/test_catalyst.py "$c" > "$out/$n.$c" 2>&1; echo $? > "$out/$n.$c.rc") &
  done
done
wait
bad=0
for rc in "$out"/*.rc; do
  f=${rc%.rc}
  if [ "$(cat "$rc")" = 0 ]; then echo "ok   $(basename "$f") $(grep '^Ran' "$f")"; else bad=1; echo "FAIL $(basename "$f")"; cat "$f"; fi
done
if out2=$(python3 -B tests/test_mr8300.py 2>&1); then echo "ok   test_mr8300 $(echo "$out2" | grep '^Ran')"; else bad=1; echo "FAIL test_mr8300"; echo "$out2"; fi
if python3 -B tests/models.py | cmp -s - MODELS.md; then echo "ok   MODELS.md"; else bad=1; echo "FAIL MODELS.md is old: python3 tests/models.py > MODELS.md"; fi
if out2=$(python3 -B tests/links.py); then echo "ok   $out2"; else bad=1; echo "FAIL links: $out2"; fi
if command -v node > /dev/null; then
  if out2=$(node tests/page_test.js); then echo "$out2"; else bad=1; echo "FAIL page_test.js: $out2"; fi
  if node tests/fronts.js | cmp -s - docs/fronts.svg; then echo "ok   docs/fronts.svg"; else bad=1; echo "FAIL docs/fronts.svg is old: node tests/fronts.js > docs/fronts.svg"; fi
fi
exit $bad
