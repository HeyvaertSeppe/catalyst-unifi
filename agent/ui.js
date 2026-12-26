"use strict";
// The page of the switch. backend.js knows how to ask this switch; here is only what it looks like.
const $ = s => document.querySelector(s), all = s => document.querySelectorAll(s);
function el(tag, text, cls) { const e = document.createElement(tag); if (text !== undefined && text !== null) e.textContent = text; if (cls) e.className = cls; return e; }
let last = null, page = "overview", picked = null, timer = 0, toastTimer = 0, dirty = new Set(), busy = 0;

function toast(text, stay) { $("#toast").textContent = text; clearTimeout(toastTimer); if (!stay) toastTimer = setTimeout(() => $("#toast").textContent = "", 6000); }
const rate = b => b * 8 >= 1e9 ? (b * 8 / 1e9).toFixed(2) + " Gbps" : b * 8 >= 1e6 ? (b * 8 / 1e6).toFixed(1) + " Mbps" : Math.round(b * 8 / 1e3) + " kbps";
const speed = s => s >= 1000 ? s / 1000 + " Gbps" : s + " Mbps";
const span = s => { const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60); return d ? d + " d " + h + " h" : h ? h + " h " + m + " min" : m + " min"; };
function rows(dl, list) { dl.replaceChildren(...list.filter(r => r[1] !== null && r[1] !== undefined && r[1] !== "").flatMap(([k, v]) => [el("dt", k), el("dd", v)])); }
function fill(sel, value) { const e = $(sel); if (dirty.has(sel)) return; if (e.type === "checkbox") e.checked = value; else if (e !== document.activeElement) e.value = value === undefined || value === null ? "" : value; }

// everything that changes something goes through here
async function act(what, data, wait) {
  busy++; toast(wait || "Working\u2026", true); if (last) ports(last);
  try { toast(await backend.act(what, data || {}) || "Done"); return true; }
  catch (e) { toast(e.message); return false; }
  finally { busy--; setTimeout(refresh, 700); }
}

const blocked = p => !p.enable || p.state === "err-disabled" || (p.up && p.stp === "discarding");
function word(p) {
  if (!p.enable) return "Turned off";
  if (p.state === "err-disabled") return "Shut by the switch (err-disabled)";
  if (!p.up) return "No link";
  return speed(p.speed) + (p.duplex ? "" : ", half duplex") + (p.stp === "discarding" ? ", blocked by spanning tree" : "");
}
function power(p) {
  if (!p.poe) return "";
  if (p.poe.on) return p.poe.watts.toFixed(1) + " W";
  return /off|never/.test(p.poe.admin) ? "Off" : "";
}
// The front of this very model, to scale: half millimetres, 890 wide and 88 high. Drawn for this project after the real one.
function seats(s) {
  const m = String(s.model || ""), dark = /3650/.test(m), nr = p => +/\d+$/.exec(p.name), cages = s.ports.filter(p => p.cage), old = /^WS-C?2960/.test(m) && !/2960(X|XR|S)-\d/.test(m);
  let front = +(/^WS-C?\d+[A-Z]*[-+](?:SM-)?[A-Z]?(?:\d+X)?(\d+)/.exec(m) || [])[1];
  if (!(front > 6 && front < 49)) front = s.ports.some(p => !p.cage && nr(p) > 24) ? 48 : 24;
  const big = front > 24, skip = 24 - Math.ceil(front / 2), extra = s.ports.length - front;
  const left = dark ? 22 : 60, step = dark ? 180 : 184, wide = dark ? 27.7 : 28.6, at = new Map(), tens = /-(24|48)[FL]?[PT]D/.test(m) || !m && cages.every(p => /^T/.test(p.name)), eight = /X48UR/.test(m), mixed = /PSQ/.test(m);
  // the slots, in the order of UniFi: two wide ones of 40 Gbps, eight in two rows, four or two in a row; on a 2960-X two SFP+ side by side, else one above the other
  const slot = (k, n) => !dark ? (tens ? [800 + k * 40, 50, 31, 21] : mixed ? [848, 22 + k % 2 * 26, 30, 23] : n === 2 ? [848, 22 + k * 26, 30, 23] : [806 + (k >> 1) * 42, 22 + k % 2 * 26, 30, 23])
    : /X48UZ/.test(m) ? [760 + k * 54, 50, 46, 23] : eight ? [756 + (k >> 1) * 28, 29 + k % 2 * 24, 28, 20] : [756 + k * 28, 52, 28, 21];
  for (const p of s.ports) {
    const k = p.idx - front - 1;
    // the older ones: sockets, slots, or what of both is in use; one to four, two above each other
    if (old && k >= 0) at.set(p, [(extra > 2 ? 806 + (k >> 1) * 42 : 848), (p.cage ? 22 : 21) + (extra === 1 ? 1 : k % 2) * 26, p.cage ? 30 : wide, p.cage ? 23 : 26]);
    else if (p.cage) at.set(p, slot(eight ? nr(p) - 1 : cages.indexOf(p), cages.length));
    else if (mixed && nr(p) > front) at.set(p, [812, 21 + (nr(p) - 1) % 2 * 26, wide, 26]);
    else {
      const c = (nr(p) - 1 >> 1) + skip;
      at.set(p, [left + Math.floor(c / 6) * step + c % 6 * wide, 21 + (nr(p) - 1) % 2 * 26, wide, 26]);
    }
  }
  return { dark, big, left, step, wide, at, eight, mixed, slot, old, skip, some: /PSQ|24L[CT]/.test(m) };
}
const JACK = "M3 22V9.5H7V6H10.5V3H17.5V6H21V9.5H25V22Z", TEETH = "M7.5 18.6v3M9.4 18.6v3M11.3 18.6v3M13.2 18.6v3M15.1 18.6v3M17 18.6v3M18.9 18.6v3M20.8 18.6v3";
const box = (x, y, w, h, fill, r) => '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + (r || 0) + '" fill="' + fill + '"/>';
const jack = flip => '<g' + (flip ? ' transform="matrix(1 0 0 -1 0 26)"' : "") + '><path d="' + JACK + '" fill="#0d0e10"/><path d="' + TEETH + '" stroke="#a88a3c" stroke-width=".8"/>';
function body(s, f) {
  const vent = (x, y, w, h) => box(x, y, w, h, "#0c0d0f", 4), poe = /WS-C\d/.test(s.model) ? /^WS-C?\d+[A-Z]*[-+](SM-)?[A-Z]?(\d+X)?\d+[A-SU-Z]/.test(s.model) : s.poe.budget, name = String(s.model || "").replace(/[^\w+-]/g, "").replace(/^WS-/, "");
  const text = (x, y, fill, how) => '<text x="' + x + '" y="' + y + '" fill="' + fill + '" font-size="8" font-weight="600" text-anchor="' + how + '">' + name + "</text>";
  const usb = (x, y) => box(x, y, 25, 11, "#b9bcc1", 1) + box(x + 1.5, y + 1.5, 22, 8, "#0c0d0f") + box(x + 3, y + 5.5, 19, 3, "#e6e8ea"), mini = (x, y) => box(x, y, 14, 9, "#b9bcc1", 2) + box(x + 2, y + 2, 10, 5, "#0c0d0f", 1);
  const lamp = (x, y, on) => box(x, y, 13, 6, on ? "#5fe08f" : "#a9acb2", 3);
  let t = '<svg viewBox="0 0 890 88" aria-hidden="true">' + box(0, 0, 890, 88, f.dark ? "url(#dark)" : "url(#grey)", 3);
  if (!f.dark) t += box(0, 0, 890, 18, "#50535a", 3);
  if (!f.dark && !f.old) t += box(16, 21, 31, 52, "url(#shield)", 1.5) + '<g transform="translate(17.5 21)">' + jack() + '</g></g><g transform="translate(17.5 47)">' + jack(1) + "</g></g>" + box(14, 75, 17.5, 9, "#e3c43c", 1.5) + box(31.5, 75, 17.5, 9, "#9ccbe0", 1.5);
  let start = 0;
  for (let g = Math.floor(f.skip / 6); g < 4; g++) {
    const none = Math.max(0, f.skip - g * 6), x = f.left + g * f.step + none * f.wide, w = f.wide * (6 - none);      // a block of six columns, or what is left of it
    start = start || x;
    t += box(x - 3, 19, w + 6, 56, f.dark ? "#1d1e21" : "#54575e", 3) + box(x - .5, 21, w + 1, 52, "url(#shield)", 1.5);
    if (!f.dark) t += box(x - 1, 75, w + 2, 9, poe && !f.some ? "#e3c43c" : "#8f9299", 1.5) + (f.some && g === 2 ? box(x - 1, 75, f.wide * 4 + 1, 9, "#e3c43c", 1.5) : "");
  }
  if (f.old) for (const [p, [x, y, w, h]] of f.at) if (!p.cage && x > 800) t += box(x - 2, y - 2, w + 4, h + 4, "#54575e", 3) + box(x - .5, y, w + 1, h, "url(#shield)", 1.5);
  if (f.mixed) t += box(809, 19, f.wide + 6, 56, "#54575e", 3) + box(811.5, 21, f.wide + 1, 52, "url(#shield)", 1.5);
  // UniFi draws at most 52 ports, so four of these eight are only a picture
  if (f.eight) for (let k = 0; k < 8; k++) { const [x, y, w, h] = f.slot(k); t += box(x + .5, y + .5, w - 1, h - 1, "#c3c5c9", 1) + box(x + 2.5, y + 2.5, w - 5, h - 5, "#0d0e10"); }
  if (f.dark) {
    t += '<circle cx="31" cy="10" r="4.4" fill="#17181a" stroke="#6b6d74"/>';
    for (let i = 0; i < 5; i++) t += lamp(42 + i * 17.5, 3, i === 0) + (i < 2 ? lamp(42 + i * 17.5, 11, i === 0) : "");
    t += mini(133, 5) + usb(159, 5) + vent(202, 4, 166, 10) + vent(382, 4, 166, 10) + vent(562, 4, 166, 10) + vent(751, 4, 124, 10) + (f.eight ? "" : vent(756, 18, 112, 12) + box(757, 35, 110, 11, "#b4b6bb", 5.5) + text(812, 43.4, "#26272b", "middle"));
    if (!f.big) t += box(10, 19, 364, 64, "#37383d", 2);
  } else {
    t += box(37, 5, 8, 8, "#1b1c1f", 1.5);
    for (let i = 0; i < 6; i++) t += lamp(56 + i * 15.5, 6, i < 2);
    t += (f.old ? "" : mini(151, 5) + usb(174, 4) + usb(212, 4)) + text(882, 12.4, "#d9dbdf", "end");
    if (!f.big) t += box(f.old ? 16 : 58, 21, start - (f.old ? 24 : 66), 52, "url(#holes)");
  }
  return t + "</svg>";
}
function face(s) {
  const f = seats(s), pct = (v, of) => v / of * 100 + "%";
  for (const e of all(".legend .fast")) e.hidden = !s.ports.some(p => p.fast);
  for (const e of all(".legend .wide")) e.hidden = !s.ports.some(p => /^Fo/.test(p.name));
  for (const place of all(".face")) {
    const at = place.contains(document.activeElement) ? document.activeElement.dataset.idx : null, front = el("div", null, "front"), scroll = place.scrollLeft;
    front.innerHTML = body(s, f);
    for (const p of s.ports) {
      const [x, y, w, h] = f.at.get(p), b = el("button"), low = y > 40, bad = blocked(p), lit = bad || p.up;
      // the light of a copper port is in the strip below, an arrow up or down; that of a slot below it
      const lx = p.cage ? w / 2 + (f.dark || w > 30 ? 0 : low ? 6 : -6) : w / 2 + (low ? 7 : -7), ly = 79.5 - y;
      b.innerHTML = '<svg viewBox="0 0 ' + w + " " + h + '" aria-hidden="true">' + (p.cage ?
        box(.5, .5, w - 1, h - 1, "#c3c5c9", 1) + box(2.5, 2.5, w - 5, h - 5, bad ? "#6a1d21" : "#0d0e10") + (p.up ? box(4, 4, w - 8, h - 8, "#d5d7da", 1) + box(6, 5.5, w - 12, 4, "currentColor", 1) + box(7, h - 10, 6, 5, "#26282c", 1) + box(w - 13, h - 10, 6, 5, "#26282c", 1) : box(w / 2 - 5, h - 5.5, 10, 2.5, "#8b8e94")) :
        jack(low) + (bad ? '<path d="' + JACK + '" fill="#a3262c" opacity=".55"/>' : "") + (p.up ? box(5, 8.5, 18, 13, "#c4c7cc", 1.5) + box(7.5, 9.5, 13, 11, "currentColor", 3) + '<circle cx="14" cy="15" r="3.4" opacity=".28"/>' : "") + "</g>") +
        '<path transform="translate(' + lx + " " + ly + ')" d="' + (low && !p.cage || p.cage && low && !f.dark ? "M-4-2.8H4L0 3.2Z" : "M-4 2.8H4L0-3.2Z") + '" fill="' + (lit ? "currentColor" : f.dark ? "#85888f" : "#5b5e65") + '" stroke="#1b1c1f" stroke-width=".7"/></svg>';
      b.append(el("span", p.idx));
      b.style.left = pct(x, 890); b.style.top = pct(y, 88); b.style.width = pct(w, 890); b.style.height = pct(h, 88);
      b.dataset.idx = p.idx; b.type = "button";
      if (bad) b.classList.add("bad"); else if (p.up) b.classList.add(p.speed >= 10000 ? "s10000" : p.speed >= 2500 ? "s2500" : p.speed >= 1000 ? "s1000" : "s100");
      if (p.uplink) b.classList.add("up");
      if (p.poe && p.poe.on) b.append(el("b", "\u26A1"));
      b.setAttribute("aria-pressed", picked === p.idx);
      b.setAttribute("aria-label", "Port " + p.idx + ", " + word(p) + (p.poe && p.poe.on ? ", " + power(p) : ""));
      b.title = "Port " + p.idx + (p.label ? " \u00B7 " + p.label : "") + " \u00B7 " + word(p) + (p.uplink ? " \u00B7 uplink" : "");
      b.onclick = () => pick(p.idx);
      front.append(b);
    }
    place.replaceChildren(front); place.scrollLeft = scroll;
    if (at) { const b = place.querySelector("[data-idx='" + at + "']"); if (b) b.focus({ preventScroll: true }); }
  }
}
function pick(idx) { picked = page === "portpage" && picked === idx ? null : idx; if (page === "portpage") { face(last); ports(last); } else show("portpage"); }
function ports(s) {
  const p = s.ports.find(x => x.idx === picked), poe = p && p.poe;
  $("#port").hidden = !p;
  if (p) {
    $("#pname").textContent = "Port " + p.idx + (p.label && p.label !== "Port " + p.idx ? ": " + p.label : "");
    rows($("#pfacts"), [["On the switch", p.name], ["Link", word(p)], ["VLAN", p.vlan], ["Power", !poe ? "This port gives none" : poe.on ? power(p) + (poe.measured === false ? " set aside" : "") : power(p) || "Nothing to power"],
      ["Device", poe && poe.on && poe.device && !/^(n\/a|Ieee PD)$/i.test(poe.device) ? poe.device : ""], ["Receiving", p.up && p.rx !== undefined ? rate(p.rx) : ""], ["Sending", p.up && p.tx !== undefined ? rate(p.tx) : ""],
      ["Neighbour", p.neighbour], ["Errors", p.errors || ""], ["Dropped", p.dropped || ""], ["Aggregation", p.lag && "Port-channel " + p.lag],
      ["Role", [p.uplink && "Uplink", p.protected && "Protected"].filter(Boolean).join(", ")], ["Clients", p.up ? p.clients : ""], ["MAC addresses", p.macs.slice(0, 24).join(", ") + (p.macs.length > 24 ? " \u2026" : "")]]);
    const off = /off|never/.test(poe ? poe.admin : ""), kids = [], fixed = p.uplink || p.protected;
    const button = (text, what, ask, cls) => { const b = el("button", text, cls || "quiet"); b.disabled = busy > 0; b.onclick = () => (!ask || confirm(ask)) && act("port", { idx: p.idx, name: p.name, do: what }, text + ", port " + p.idx + "\u2026"); kids.push(b); };
    if (poe && !off && !fixed) button("Power Cycle", "cycle", poe.on ? "Cut the power on port " + p.idx + " for five seconds?" : "");
    if (!s.applying && !fixed) {
      if (poe) button(off ? "Turn Power On" : "Turn Power Off", off ? "poeon" : "poeoff", off || !poe.on ? "" : "Turn the power on port " + p.idx + " off?");
      if (p.enable) button("Turn Port Off", "off", "Turn port " + p.idx + " off?", "danger"); else button("Turn Port On", "on");
    }
    $("#pdo").replaceChildren(...kids);
    $("#phint").textContent = fixed ? "This port is the way to your network, so it cannot be turned off here." : s.applying ? "UniFi manages the ports of this switch. Change the name, VLAN and power in UniFi." : "UniFi only looks for now, so you can switch this port here.";
  }
  $("#plist").replaceChildren(...s.ports.map(p => {
    const t = el("tr", null, p.idx === picked ? "sel" : ""), a = el("td"), b = el("button", p.idx);
    b.setAttribute("aria-label", "Port " + p.idx); b.onclick = () => { pick(p.idx); if (picked) $("#port").scrollIntoView({ block: "nearest" }); }; a.append(b);
    t.append(a, el("td", p.label || ""), el("td", word(p)), el("td", p.vlan || ""), el("td", power(p)), el("td", p.up && p.clients ? p.clients : "", "n"));
    return t;
  }));
}

function render(s) {
  last = s;
  document.title = s.name + " \u00B7 Project UniFied"; all(".product").forEach(e => e.textContent = s.name);
  const [dot, text, about] = !s.controller ? ["seek", "Looking for your UniFi controller", "It searches the network of " + (s.ip || "the switch") + ". This can take some minutes."] :
    !s.adopted ? ["warn", "Ready to adopt", "Open UniFi on " + s.controller + ", go to UniFi Devices and click Adopt."] :
    s.ok ? ["ok", "Connected to UniFi", "Adopted by UniFi on " + s.controller + (s.applying ? ", which configures this switch." : ". It only looks for now: see the page UniFi.")] :
    ["bad", s.contact ? s.contact.charAt(0).toUpperCase() + s.contact.slice(1) : "UniFi does not answer", "The switch keeps working. Controller: " + s.controller + "."];
  $("#dot").className = "dot " + dot; $("#state").textContent = text; $("#about").textContent = about;
  $("#alert").hidden = !s.problems.length; $("#alert").textContent = s.problems.join(" ");
  face(s); ports(s);
  rows($("#details"), [["Model", s.model], ["Software", s.version], ["Shown in UniFi as", s.shown_as], ["IP address", s.ip], ["MAC address", s.mac], ["Serial number", s.serial], ["Running for", s.uptime ? span(s.uptime) : ""], ["Agent", s.agent]]);
  rows($("#now"), [["Ports in use", s.ports.filter(p => p.up).length + " of " + s.ports.length], ["Clients", s.ports.reduce((n, p) => n + (p.uplink ? 0 : p.clients), 0)],
    ["Temperature", s.temp ? s.temp + " \u00B0C" : ""], ["CPU", s.cpu === null || s.cpu === undefined ? "" : s.cpu + "%"], ["Memory", s.mem ? s.mem + "%" : ""], ["Power over Ethernet", s.poe.budget ? s.poe.used.toFixed(1) + " of " + s.poe.budget + " W" : ""]]);
  $("#poebar").hidden = !s.poe.budget; if (s.poe.budget) $("#poebar i").style.width = Math.min(100, 100 * s.poe.used / s.poe.budget) + "%";

  $("#cnow").textContent = !s.controller ? "None found yet, it goes on looking. In another network? Then give its address." : s.adopted ? "Adopted by the controller on " + s.controller + "." : "On " + s.controller + ", not adopted yet.";
  if (!dirty.has("c")) { $("#cform").c.value = s.auto ? "auto" : "ip"; if (!s.auto) $("#caddr").value = s.controller || ""; }
  $("#anow").textContent = s.applying ? "UniFi does. What you change on the switch itself is put back within some minutes." : s.waiting ? "UniFi will, as soon as it has taken over the present settings of this switch. Until then nothing changes." : "You do. UniFi shows the switch and changes nothing on it.";
  $("#apply").textContent = s.applying || s.waiting ? "Stop UniFi" : "Let UniFi Configure It"; $("#apply").className = s.applying || s.waiting ? "danger" : ""; $("#apply").disabled = busy > 0 || !s.adopted && !s.applying && !s.waiting;
  $("#compare").disabled = busy > 0 || !s.adopted; $("#forget").disabled = busy > 0 || !s.adopted;
  if (s.plan) showPlan(s);
  if (!dirty.has("#uplink")) {
    $("#uplink").replaceChildren(new Option(backend.finds + (!s.cfg.uplink && s.ports.some(p => p.uplink) ? ": port " + s.ports.find(p => p.uplink).idx : ""), ""), ...s.ports.map(p => new Option("Port " + p.idx + " (" + p.name + ")", p.name)));
    $("#uplink").value = s.cfg.uplink || "";
  }
  updates(s);
  fill("#mayrestart", s.cfg.restart); fill("#autosave", s.cfg.save); fill("#calm", s.cfg.calm);
  fill("#protected", s.cfg.protected); fill("#report_ip", s.cfg.report_ip); fill("#mac", s.cfg.mac); fill("#shown", s.cfg.ports); $("#mac").disabled = s.adopted;
  const log = $("#log"), end = log.scrollTop + log.clientHeight >= log.scrollHeight - 20;
  log.textContent = s.log.join("\n") || "Nothing yet."; if (end) log.scrollTop = log.scrollHeight;
}
function updates(s) {
  const u = s.update, now = "This switch runs version " + (s.agent || "?") + " of Project UniFied.";
  $("#updates").hidden = !u; $("#offer").hidden = !u || !u.new;
  if (!u) return;
  const ago = u.checked ? Math.max(0, (u.now || Date.now() / 1000) - u.checked) : 0;
  $("#uname").textContent = u.new ? "Version " + u.new.version + " is available" : u.mode === "off" ? "Updates are off" : "Updates";
  $("#uabout").textContent = now + (u.new ? "" : u.mode === "off" ? " It stays on that version until you turn updates on here, or install another one by hand." : u.checked ? " That is the newest. Checked " + (ago < 90 ? "just now." : span(ago) + " ago.") : " It has not looked for a newer one yet.");
  $("#unews").hidden = !(u.new && u.new.news); $("#unews").textContent = u.new ? u.new.news : "";
  $("#uerr").hidden = !u.error; $("#uerr").textContent = u.error ? "The last attempt failed: " + u.error : "";
  $("#uinstall").hidden = !u.new; $("#ulook").hidden = u.mode === "off"; $("#uinstall").disabled = $("#ulook").disabled = busy > 0 || !!u.doing; $("#udoing").textContent = u.doing ? u.doing + "\u2026" : "";
  $("#uhand").hidden = !u.hand; $("#uhand p").textContent = u.hand || "";
  if (!dirty.has("u")) $("#umode").m.value = u.mode;
  if (u.new) { $("#offer b").textContent = "Version " + u.new.version + " is available"; $("#offer p").textContent = u.new.news; }
}
function showPlan(s) {
  $("#notes").replaceChildren(...(s.notes || []).map(t => el("li", t)));
  const open = new Set([...$("#plan").querySelectorAll("details[open]")].map(d => d.dataset.key));
  $("#plan").replaceChildren(...(s.plan.length ? s.plan.map(t => {
    const d = el("details"), sum = el("summary", t.where + " ");
    d.dataset.key = t.where + t.what; d.open = open.has(d.dataset.key);
    sum.append(el("span", t.what)); d.append(sum, el("pre", t.lines.join("\n"))); return d;
  }) : [el("p", s.plan_text || "The switch already has all of UniFi's settings.", "soft")]));
}

let running = null;
function refresh() { clearTimeout(timer); return running || (running = load().finally(() => { running = null; clearTimeout(timer); timer = setTimeout(() => document.hidden || busy ? refreshLater() : refresh(), backend.every); })); }
function refreshLater() { timer = setTimeout(() => document.hidden || busy ? refreshLater() : refresh(), 1500); }
async function load() {
  try {
    const s = await backend.status(part => { if (!last) gate(false); render(part); }, page);
    if (!s) return gate(true);
    gate(false); render(s);
  } catch (e) { gate(false); $("#alert").hidden = false; $("#alert").textContent = e.message; if (!last) $("#state").textContent = "No answer yet"; }
}
function gate(on) { if ($("#gate").hidden === !on && $("#app").hidden === on) return; $("#gate").hidden = !on; $("#app").hidden = on; if (on) { last = null; $("#pw").focus(); } else show(page); }
function show(p) {
  page = p;
  all("main>section").forEach(s => s.hidden = s.id !== p);
  all("nav button").forEach(b => b.dataset.p === p ? b.setAttribute("aria-current", "page") : b.removeAttribute("aria-current"));
  if (last) { face(last); ports(last); }
  if (p === "logpage") { $("#log").scrollTop = $("#log").scrollHeight; refresh(); }
}
all("nav button").forEach(b => b.onclick = () => show(b.dataset.p));

function form(id, f) {
  $(id).addEventListener("submit", async e => {
    e.preventDefault(); const err = $(id + " .err"), b = $(id + " button"); err.textContent = ""; b.disabled = true;
    try { await f(); } catch (x) { err.textContent = x.message; }
    b.disabled = false;
  });
}
const clean = (...x) => setTimeout(() => x.forEach(i => dirty.delete(i)), 1500);
for (const id of ["#uplink", "#protected", "#report_ip", "#mac", "#shown"]) $(id).addEventListener("input", () => dirty.add(id));
$("#cform").addEventListener("input", e => { dirty.add("c"); if (e.target.id === "caddr") $("#cform").c.value = "ip"; });
form("#cform", async () => {
  const auto = $("#cform").c.value === "auto", a = $("#caddr").value.trim();
  if (!auto && !/^\d+\.\d+\.\d+\.\d+$/.test(a)) throw Error("Give an address like 192.168.1.10.");
  if (last && (auto ? last.auto : !last.auto && last.controller === a)) { dirty.delete("c"); return toast("That is how it is now"); }
  if (last && last.adopted && !confirm("The switch then has to be adopted again. Go on?")) return;
  if (await act("controller", { address: auto ? "" : a })) clean("c");
});
form("#uform", async () => { if (await act("uplink", { port: $("#uplink").value, protected: $("#protected").value })) clean("#uplink", "#protected"); });
form("#oform", async () => { if (await act("options", { report_ip: $("#report_ip").value, mac: $("#mac").value, ports: $("#shown").value })) clean("#report_ip", "#mac", "#shown"); });
$("#forget").onclick = () => confirm("Forget the controller? Remove the switch in UniFi as well.") && act("forget");
$("#compare").onclick = async () => { busy++; toast("Comparing\u2026", true); try { showPlan(await backend.plan(last)); toast(""); } catch (e) { toast(e.message); } busy--; render(last); };
$("#apply").onclick = async () => {
  if (last.applying || last.waiting) return confirm("Stop UniFi from configuring this switch? The settings stay as they are now.") && act("apply", { on: false });
  busy++; toast("Comparing\u2026", true); let p = null;
  try { p = await backend.plan(last); showPlan(p); toast(""); } catch (e) { toast(e.message); }
  busy--;
  if (p && confirm((p.plan.length ? "UniFi will now change " + p.plan.length + (p.plan.length === 1 ? " thing" : " things") + " on the switch. They are listed under \u201CWho configures the switch\u201D." : "Nothing has to change at this moment.") + " From here on UniFi's settings are put on the switch. Go ahead?")) act("apply", { on: true });
};
const option = (id, name) => $(id).onchange = async e => { dirty.add(id); const on = e.target.checked; if (!await act("option", { name, on })) e.target.checked = !on; clean(id); };
option("#mayrestart", "restart"); option("#autosave", "save"); option("#calm", "calm");
$("#oshow").onclick = () => { show("settings"); $("#updates").scrollIntoView(); };
$("#ulook").onclick = () => act("update", { do: "look" }, "Looking for the newest version\u2026");
$("#uinstall").onclick = () => confirm("Install version " + last.update.new.version + "? The network goes on working. The switch is out of sight in UniFi for some minutes.") && act("update", { do: "install" }, "Updating. This takes some minutes\u2026");
$("#umode").onchange = async e => { dirty.add("u"); await act("update", { do: "mode", mode: e.target.value }); clean("u"); };
$("#save").onclick = () => act("save", {}, "Saving\u2026");
$("#backup").onclick = () => act("backup", {}, "Making a backup\u2026");
$("#reload").onclick = () => confirm("Restart the switch? Everything connected to it is without network for about 5 minutes. What is not saved is lost.") && act("reload", {}, "Restarting. This page comes back by itself\u2026");
form("#login", async () => { await backend.login($("#pw").value); $("#pw").value = ""; await refresh(); });
form("#pform", async () => {
  if ($("#p1").value !== $("#p2").value) throw Error("The two passwords are not the same.");
  await backend.password($("#p0").value, $("#p1").value); for (const i of ["#p0", "#p1", "#p2"]) $(i).value = "";
  toast("Changed. Sign in again."); refresh();
});
$("#out").onclick = async () => { await backend.logout(); page = "overview"; refresh(); };

$("#out").hidden = $("#pform").hidden = !backend.login; $("#ownpass").hidden = !!backend.login;
$("#guard").hidden = $("#oform").hidden = $("#savel").hidden = !backend.more; $("#calml").hidden = backend.more;
refresh();
