// node tests/page_test.js - how the page of the 2960 (2960x/backend.js) reads what each model answers: the same ports and the same
// UniFi model as the agent gives (tests/models.py)
const fs = require("fs"), { execFileSync } = require("child_process"), src = fs.readFileSync(__dirname + "/../2960x/backend.js", "utf8");
const part = (from, to) => src.slice(src.indexOf(from), src.indexOf(to));
const read = new Function("const mac = m => m;" + part("  const MODELS", "  const host = u") + part("  function version(t)", "  function power(t") + "return { version, portList, shownAs };")();
const all = JSON.parse(execFileSync("python3", ["-B", "-c", `
import json, sys
sys.path.insert(0, ${JSON.stringify(__dirname)})
import fake2960, models
out = []
for m, w in models.ALL.items():
    if w["kind"] == "2960x":
        f = fake2960.Fake2960(model=m)
        f.linked |= set(w["copper"])
        if "Te1/0/1" in w["slots"]:
            f.linked.discard("GigabitEthernet1/0/%d" % (w["front"] + 1))
        out.append([w, f.execute("show version"), f.execute("show interfaces status")])
        if "GigabitEthernet1/0/%d" % (w["front"] + 1) in w["ports"] and "Te1/0/1" in w["slots"]:          # a module of 1 Gbps in the second slot
            f.modules["Gi1/0/%d" % (w["front"] + 2)] = "1000BaseSX SFP"
            out.append([dict(w, slots=["Te1/0/1", "Gi1/0/%d" % (w["front"] + 2)]), f.execute("show version"), f.execute("show interfaces status")])
print(json.dumps(out))`], { maxBuffer: 1e8 }).toString());
let bad = 0;
const same = (what, a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) { bad++; console.log("FAIL", what, "\n ", JSON.stringify(a), "\n ", JSON.stringify(b)); } };
for (const [w, version, status] of all) {
  const v = read.version(version.replace(/\r/g, "")), ports = read.portList(status.replace(/\r/g, ""), v.model), short = p => p.slice(0, 2) + p.replace(/^[A-Za-z]+/, "");
  same("model", v.model, w.model);
  same(w.model + " ports", ports.map(p => p.name), [...w.ports.slice(0, w.front), ...w.copper].map(short).concat(w.slots));
  same(w.model + " slots", ports.filter(p => p.cage).map(p => p.name), w.slots);
  same(w.model + " numbers", ports.map(p => p.idx), ports.map((p, i) => i + 1));
  same(w.model + " in UniFi", read.shownAs(v.model, ports, false), w.shown[1]);
  same(w.model + " adopted before 2.6", read.shownAs(v.model, ports, "old"), w.front === 48 ? "USW-Pro-48-PoE" : "USW-Pro-HD-24-PoE");
}
console.log(bad ? bad + " wrong" : "ok   the page of the 2960 reads " + new Set(all.map(x => x[0].model)).size + " models");
process.exit(bad ? 1 : 0);
