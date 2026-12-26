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
// the drawn front (agent/ui.js): every port has a place of its own on it, and its light too
const ui = fs.readFileSync(__dirname + "/../agent/ui.js", "utf8"), seats = new Function(ui.slice(ui.indexOf("const JACK"), ui.indexOf("function face(s)")) + "return seats;")();
function front(model, ports, budget) {
  const f = seats({ model, ports, poe: { budget } }), at = ports.map(p => f.at.get(p)), wrong = [];
  at.forEach((a, i) => {
    if (!a || !(a[0] >= 0 && a[1] >= 0 && a[0] + a[2] <= f.w && a[1] + a[3] <= 88 && a[5] > 3 && a[5] < f.w - 3 && a[6] > 3 && a[6] < 85)) return wrong.push(ports[i].name + " is off the front");
    at.slice(0, i).forEach((b, k) => { if (b && a[0] < b[0] + b[2] - .1 && b[0] < a[0] + a[2] - .1 && a[1] < b[1] + b[3] - .1 && b[1] < a[1] + a[3] - .1) wrong.push(ports[i].name + " covers " + ports[k].name); });
    at.slice(0, i).forEach((b, k) => { if (b && Math.hypot(a[5] - b[5], a[6] - b[6]) < 6) wrong.push("the light of " + ports[i].name + " is on that of " + ports[k].name); });
  });
  if (/undefined|NaN|null/.test(f.svg)) wrong.push("a part without a place");
  same(model + " front", wrong, []);
}
const same = (what, a, b) => { if (JSON.stringify(a) !== JSON.stringify(b)) { bad++; console.log("FAIL", what, "\n ", JSON.stringify(a), "\n ", JSON.stringify(b)); } };
// a file with a letter like \u00e9 in it comes as numbers from IOS, and the page reads it all the same
const reader = new Function("run", part("  async function file(name)", "  const mac = m =>") + "return file;"), numbers = b => {
  let o = ""; for (let i = 0; i < b.length; i += 16) { const r = b.subarray(i, i + 16), g = []; for (let k = 0; k < r.length; k += 4) g.push(r.subarray(k, k + 4).toString("hex").toUpperCase());
    o += i.toString(16).toUpperCase().padStart(8, "0") + ": " + g.join(" ").padEnd(36) + "  " + r.toString("latin1").replace(/[^ -~]/g, ".") + "\n"; } return o; };
const files = []; for (const t of ["adopted=1\nname=Caf\u00e9\nend\n", "a", "\u00e9 ABCD 1234 DEAD BEEF 00112233\nend\n"]) for (let n = 0; n < 17; n++) files.push("x".repeat(n) + t);
const asked = Promise.all(files.map(async s => same("a file as numbers", await reader(async () => "Command was:  more\n\n" + numbers(Buffer.from(s)) + "\ncommand completed.\n")("now"), s)));
for (const [w, version, status] of all) {
  const v = read.version(version.replace(/\r/g, "")), ports = read.portList(status.replace(/\r/g, ""), v.model), short = p => p.slice(0, 2) + p.replace(/^[A-Za-z]+/, "");
  same("model", v.model, w.model);
  same(w.model + " ports", ports.map(p => p.name), [...w.ports.slice(0, w.front), ...w.copper].map(short).concat(w.slots));
  same(w.model + " slots", ports.filter(p => p.cage).map(p => p.name), w.slots);
  same(w.model + " numbers", ports.map(p => p.idx), ports.map((p, i) => i + 1));
  front(w.model, ports, w.budget);
  same(w.model + " in UniFi", read.shownAs(v.model, ports, false), w.shown[1]);
  same(w.model + " adopted before 2.6", read.shownAs(v.model, ports, "old"), w.front === 48 ? "USW-Pro-48-PoE" : "USW-Pro-HD-24-PoE");
}
const others = JSON.parse(execFileSync("python3", ["-B", "-c", "import json, sys; sys.path.insert(0, " + JSON.stringify(__dirname) + "); import models; print(json.dumps([w for w in models.ALL.values() if w['kind'] == '3650']))"]).toString());
for (const w of others) front(w.model, w.ports.slice(0, w.front).concat(w.slots).map((name, i) => ({ name, idx: i + 1, cage: i >= w.front })), w.budget);
for (const [n, model] of [[24, ""], [52, "WS-C2960-XX"], [10, "WS-C2960Z-8AB-L"]]) front(model, Array.from({ length: n }, (x, i) => ({ name: "Gi1/0/" + (i + 1), idx: i + 1, cage: n > 24 && i > 47 })), 0);      // a model that nobody knows
// a port with a socket and a slot is drawn at the one in use
for (const [model, name] of [["WS-C2960-24TC-L", "Gi0/1"], ["WS-C2960G-24TC-L", "Gi0/21"], ["WS-C2960G-8TC-L", "Gi0/8"], ["WS-C2960CG-8TC-L", "Gi0/10"], ["WS-C2960-8TC-S", "Gi0/1"]]) {
  const [, , status] = all.find(x => x[0].model === model), high = t => { const ports = read.portList(t, model), p = ports.find(p => p.name === name); return seats({ model, ports, poe: {} }).at.get(p)[3]; };
  const line = status.replace(/\r/g, "").split("\n").find(l => l.startsWith(name + " "));
  same(model + " " + name + " with a cable, with a module", [high(status.replace(/\r/g, "")), high(status.replace(/\r/g, "").replace(line, line.replace(/\S+( SFP)?\s*$/, "1000BaseSX SFP")))], [26, 22]);
}
asked.then(() => {
  console.log(bad ? bad + " wrong" : "ok   the page of the 2960 reads " + new Set(all.map(x => x[0].model)).size + " models, and each port has its place on the front of " + (new Set(all.map(x => x[0].model)).size + others.length));
  process.exit(bad ? 1 : 0);
});
