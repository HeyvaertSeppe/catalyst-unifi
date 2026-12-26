// node tests/fronts.js > docs/fronts.svg - the fronts of the older 2960s as their page draws them (agent/ui.js), for the guide
const fs = require("fs"), { execFileSync } = require("child_process"), read = f => fs.readFileSync(__dirname + "/../agent/" + f, "utf8");
const ui = read("ui.js"), { seats, drawn } = new Function(ui.slice(ui.indexOf("const JACK"), ui.indexOf("function face(s)")) + "return { seats, drawn };")();
const all = JSON.parse(execFileSync("python3", ["-B", "-c", "import json, sys; sys.path.insert(0, " + JSON.stringify(__dirname) + "); import models; print(json.dumps(models.ALL))"]).toString());
const short = p => p.slice(0, 2) + p.replace(/^[A-Za-z]+/, "");
const SHOW = ["2960-24TC-L", "2960-48PST-L", "2960+24LC-S", "2960G-24TC-L", "2960G-48TC-L", "2960S-48FPS-L", "2960S-F24TS-L", "2960S-24PD-L", "2960L-48PS-LL", "2960L-24TS-LL",
  ["2960-8TC-L", "2960-8TC-S"], ["2960PD-8TT-L", "2960G-8TC-L"], ["2960C-8TC-L", "2960C-12PC-L"], ["2960CPD-8PT-L", "2960CG-8TC-L"], ["2960CX-8PC-L", "2960L-16PS-LL"]];
let y = 0, out = "";
for (const line of SHOW) {
  let x = 0;
  for (const name of [].concat(line)) {
    const w = all["WS-C" + name], ports = [...w.ports.slice(0, w.front), ...w.copper].map(short).concat(w.slots).map((n, i) => ({ name: n, idx: i + 1, cage: w.slots.includes(n) }));
    const f = seats({ model: w.model, ports, poe: { budget: w.budget } });
    out += `<text x="${x + 2}" y="${y + 15}" fill="#7d838c" font-size="13" font-weight="600">WS-C${name}</text><g transform="translate(${x} ${y + 22})">` + f.svg.replace(/^<svg[^>]*>|<\/svg>$/g, "")
      + ports.map(p => { const a = f.at.get(p); return `<g transform="translate(${a[0]} ${a[1]})">${drawn(a, f.off, false, false)}</g>`; }).join("") + "</g>\n";
    x += 560;
  }
  y += 126;
}
const tooth = /<path d="M7\.5 18\.6v3[^>]*>/g, path = out.match(tooth)[0], hole = out.match(/<path d="M3 22V9\.5[^>]*fill="#0d0e10"\/>/)[0];      // a socket is drawn once and used often
process.stdout.write(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1100 ${y}" font-family="Inter,Helvetica,Arial,sans-serif"><title>Fronts of the Catalyst 2960, drawn for Project UniFied</title>\n`
  + read("ui.html").match(/<defs>.*?<\/defs>/s)[0].replace("</defs>", `<g id="j">${hole}${path}</g></defs>`) + "\n" + out.split(hole + path).join('<use href="#j"/>') + "</svg>\n");
