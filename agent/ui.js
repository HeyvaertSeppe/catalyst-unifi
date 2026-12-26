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
// The front of this very model, to scale: half millimetres, 88 high and 890 wide, or 540 for the small ones. Drawn for this project after the real one.
const JACK = "M3 22V9.5H7V6H10.5V3H17.5V6H21V9.5H25V22Z", TEETH = "M7.5 18.6v3M9.4 18.6v3M11.3 18.6v3M13.2 18.6v3M15.1 18.6v3M17 18.6v3M18.9 18.6v3M20.8 18.6v3", ARROW = "M-4 2.8H4L0-3.2Z";
const UP = 0, RIGHT = 90, DOWN = 180, LEFT = 270;
const box = (x, y, w, h, fill, r, line) => '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + (r || 0) + '" fill="' + fill + '"' + (line ? ' stroke="' + line + '"' : "") + "/>";
const jack = flip => '<g' + (flip ? ' transform="matrix(1 0 0 -1 0 26)"' : "") + '><path d="' + JACK + '" fill="#0d0e10"/><path d="' + TEETH + '" stroke="#a88a3c" stroke-width=".8"/>';
const socket = (x, y, flip) => '<g transform="translate(' + x + " " + y + ')">' + jack(flip) + "</g></g>", metal = (x, y, w, h) => box(x, y, w, h, "url(#shield)", 1.5);
const cage = (w, h, inside) => box(.5, .5, w - 1, h - 1, "#c3c5c9", 1) + box(2.5, 2.5, w - 5, h - 5, inside || "#0d0e10"), latch = (w, h) => box(w / 2 - 5, h - 5.5, 10, 2.5, "#8b8e94");
const slotAt = (x, y, w, h) => '<g transform="translate(' + x + " " + y + ')">' + cage(w, h) + latch(w, h) + "</g>";
const usb = (x, y) => box(x, y, 25, 11, "#b9bcc1", 1) + box(x + 1.5, y + 1.5, 22, 8, "#0c0d0f") + box(x + 3, y + 5.5, 19, 3, "#e6e8ea"), usbUp = (x, y) => box(x, y, 11, 26, "#b9bcc1", 1) + box(x + 1.5, y + 1.5, 8, 23, "#0c0d0f") + box(x + 5.5, y + 3, 3, 20, "#e6e8ea");
const mini = (x, y) => box(x, y, 14, 9, "#b9bcc1", 2) + box(x + 2, y + 2, 10, 5, "#0c0d0f", 1);
const text = (x, y, what, fill, size, how) => '<text x="' + x + '" y="' + y + '" fill="' + fill + '" font-size="' + size + '" font-weight="600"' + (how ? ' text-anchor="' + how + '"' : "") + ">" + what + "</text>";
const arrow = (x, y, to, fill) => '<path transform="translate(' + x + " " + y + ") rotate(" + to + ')" d="' + ARROW + '" fill="' + fill + '" stroke="#1b1c1f" stroke-width=".7"/>';
const numbered = p => +/\d+$/.exec(p.name);

function seats(s) {
  const m = String(s.model || ""), small = /^WS-C?2960/.test(m) && !/2960XR?-\d/.test(m), poe = /WS-C\d/.test(m) ? /^WS-C?\d+[A-Z]*[-+](SM-)?[A-Z]?(\d+X)?\d+[A-SU-Z]/.test(m) : s.poe.budget;
  let front = +(/^WS-C?\d+[A-Z]*[-+](?:SM-)?[A-Z]?(?:\d+X)?(\d+)/.exec(m) || [])[1];
  if (!(front > 6 && front < 49)) front = s.ports.some(p => !p.cage && numbered(p) > 24) ? 48 : 24;
  const f = (small ? older : newer)(s, m, front, poe, m.replace(/[^\w+-]/g, "").replace(/^WS-/, ""));
  // a port that no known model has still gets a place
  s.ports.filter(p => !f.at.has(p)).forEach((p, i) => { const x = f.w < 890 ? 396 : 480, y = 46 - i % 2 * 27; f.svg += metal(x - .5, y, 29, 26); f.at.set(p, [x, y, 28, p.cage ? 23 : 26, 1, x + 14, 79.5 - i % 2 * 70, DOWN]); });
  f.svg = '<svg viewBox="0 0 ' + f.w + ' 88" aria-hidden="true">' + f.svg + "</svg>";
  return f;
}
// at: port -> x, y, width, height, a socket upside down, and its light: x, y, and where that points

function newer(s, m, front, poe, name) {      // 2960-X, 2960-XR and 3650
  const dark = /3650/.test(m), cages = s.ports.filter(p => p.cage), big = front > 24, at = new Map();
  const left = dark ? 22 : 60, step = dark ? 180 : 184, wide = dark ? 27.7 : 28.6, tens = /-(24|48)[FL]?[PT]D/.test(m) || !m && cages.every(p => /^T/.test(p.name)), eight = /X48UR/.test(m), mixed = /PSQ/.test(m);
  // the slots, in the order of UniFi: two wide ones of 40 Gbps, eight in two rows, four or two in a row; on a 2960-X two SFP+ side by side, else one above the other
  const slot = (k, n) => !dark ? (tens ? [800 + k * 40, 50, 31, 21] : mixed ? [848, 22 + k % 2 * 26, 30, 23] : n === 2 ? [848, 22 + k * 26, 30, 23] : [806 + (k >> 1) * 42, 22 + k % 2 * 26, 30, 23])
    : /X48UZ/.test(m) ? [760 + k * 54, 50, 46, 23] : eight ? [756 + (k >> 1) * 28, 29 + k % 2 * 24, 28, 20] : [756 + k * 28, 52, 28, 21];
  for (const p of s.ports) {
    const n = numbered(p), c = (n - 1 >> 1) + (big ? 0 : 12);
    const [x, y, w, h] = p.cage ? slot(eight ? n - 1 : cages.indexOf(p), cages.length) : mixed && n > front ? [812, 21 + (n - 1) % 2 * 26, wide, 26] : [left + Math.floor(c / 6) * step + c % 6 * wide, 21 + (n - 1) % 2 * 26, wide, 26];
    // the light of a copper port is in the strip below, an arrow up or down; that of a slot below it
    const low = y > 40;
    at.set(p, [x, y, w, h, low, x + w / 2 + (p.cage ? (dark && !eight || w > 30 ? 0 : low ? 6 : -6) : low ? 7 : -7), 79.5, low && !(p.cage && dark && !eight) ? DOWN : UP]);
  }
  const vent = (x, y, w, h) => box(x, y, w, h, "#0c0d0f", 4), lamp = (x, y, on) => box(x, y, 13, 6, on ? "#5fe08f" : "#a9acb2", 3);
  let t = box(0, 0, 890, 88, dark ? "url(#dark)" : "url(#grey)", 3);
  if (!dark) t += box(0, 0, 890, 18, "#50535a", 3) + metal(16, 21, 31, 52) + socket(17.5, 21) + socket(17.5, 47, 1) + box(14, 75, 17.5, 9, "#e3c43c", 1.5) + box(31.5, 75, 17.5, 9, "#9ccbe0", 1.5);
  for (let g = big ? 0 : 2; g < 4; g++) {
    const x = left + g * step, w = wide * 6;
    t += box(x - 3, 19, w + 6, 56, dark ? "#1d1e21" : "#54575e", 3) + metal(x - .5, 21, w + 1, 52);
    if (!dark) t += box(x - 1, 75, w + 2, 9, poe && !mixed ? "#e3c43c" : "#8f9299", 1.5) + (mixed && g === 2 ? box(x - 1, 75, wide * 4 + 1, 9, "#e3c43c", 1.5) : "");
  }
  if (mixed) t += box(809, 19, wide + 6, 56, "#54575e", 3) + metal(811.5, 21, wide + 1, 52);
  // UniFi draws at most 52 ports, so four of these eight are only a picture
  if (eight) for (let k = 0; k < 8; k++) { const [x, y, w, h] = slot(k); t += '<g transform="translate(' + x + " " + y + ')">' + cage(w, h) + "</g>"; }
  if (dark) {
    t += '<circle cx="31" cy="10" r="4.4" fill="#17181a" stroke="#6b6d74"/>';
    for (let i = 0; i < 5; i++) t += lamp(42 + i * 17.5, 3, i === 0) + (i < 2 ? lamp(42 + i * 17.5, 11, i === 0) : "");
    t += mini(133, 5) + usb(159, 5) + vent(202, 4, 166, 10) + vent(382, 4, 166, 10) + vent(562, 4, 166, 10) + vent(751, 4, 124, 10) + (eight ? "" : vent(756, 18, 112, 12) + box(757, 35, 110, 11, "#b4b6bb", 5.5) + text(812, 43.4, name, "#26272b", 8, "middle"));
    if (!big) t += box(10, 19, 364, 64, "#37383d", 2);
  } else {
    t += box(37, 5, 8, 8, "#1b1c1f", 1.5);
    for (let i = 0; i < 6; i++) t += lamp(56 + i * 15.5, 6, i < 2);
    t += mini(151, 5) + usb(174, 4) + usb(212, 4) + text(882, 12.4, name, "#d9dbdf", 8, "end");
    if (!big) t += box(58, 21, left + 2 * step - 66, 52, "url(#holes)");
  }
  return { w: 890, svg: t, at, off: dark ? "#85888f" : "#5b5e65" };
}

function older(s, m, front, poe, name) {      // every other 2960
  const kind = (/2960(PD|G|S|CPD|CG|CX|C|L)/.exec(m) || [])[1] || "", lite = /-S$/.test(m), at = new Map(), YELLOW = "#ddd45a", some = /24L[CT]/.test(m), rack = front > 16;
  const ups = s.ports.filter(p => p.idx > front), kth = p => (numbered(p) - 1) % front, w = rack ? 890 : 540;
  let t = "", off = "#26272b";
  const ribs = (x, y, wide) => '<path d="M' + x + " " + y + "h" + wide + '" stroke="' + YELLOW + '" stroke-width="3" stroke-dasharray="1.7 1.1"/>';
  // a port, and what is drawn below it: a socket in its metal or an empty slot
  const put = (p, x, y, wide, h, flip, lx, ly, to) => p && at.set(p, [x, y, wide, h, flip, lx, ly, to]);
  // one port with two connections: it is at the one in use, the other is a picture
  const both = (p, sx, sy, cx, cy, wide, light) => {
    const slot = p && (p.cage || p.slot), a = light(sy + 13, 0), b = light(cy + 11, 1);
    t += metal(sx - .5, sy, 29, 26) + socket(sx, sy, 1) + slotAt(cx, cy, wide, 22) + arrow(...(slot ? a : b), off);
    if (slot) put(p, cx, cy, wide, 22, 0, ...b); else put(p, sx, sy, 28, 26, 1, ...a);
  };
  const lamps = (list, x, y, step, on, color, size) => list.map((l, i) => !l ? "" : box(x, y + i * step, 7, 3.6, on.includes(l) ? "#5fe08f" : "#8d9096", 1.8) + text(x + 9.5, y + 3.6 + i * step, l, color, size || 4.6)).join("");

  if (kind === "L") {
    // silver; the lights are in the strip below the ports, which is yellow with PoE
    const strip = poe ? "#e0cc45" : "#a3a5aa", first = rack ? 106 : 175, wide = rack ? 28.8 : 29, blocks = rack ? (front > 24 ? [106, 281.5, 457, 632.5] : [457, 632.5]) : front > 8 ? [175, 325] : [175], n = rack ? 6 : 4, a = rack ? 38 : 60, b = rack ? 66 : 98;
    t += box(.5, .5, w - 1, 87, "url(#silver)", 2, "#8e9197") + box(rack ? 21 : 30, 60, 6, 8, "#e4e5e7", 1, "#6d7076");
    t += box(a - 3, 57, b - a + 35, 30.5, "#9fd6e8") + box(b - 4, 17, 36, 40, "#3b3c40") + usb(b + 1.5, 28) + metal(b - .5, 47, 29, 26) + socket(b, 47, 1) + mini(a, 63) + box(a + 5, 57.5, 3, 3, "#2f9e5b", 1.5);
    ["M0 3l2 2 4-5", "M0 1h5v4H0z", "M0 5a3 3 0 0 1 6 0", "M3 0v6M0 3h6"].slice(0, poe ? 4 : 3).forEach((d, i) => t += '<path transform="translate(' + (a + 4) + " " + (17 + i * 9) + ')" d="' + d + '" fill="none" stroke="' + (i < 2 ? "#1f9a50" : "#5d6066") + '" stroke-width="1.3"/>');
    t += box(blocks[0] - 3, 73, blocks[blocks.length - 1] + wide * n - blocks[0] + 6, 14.5, strip);
    for (const x of blocks) t += box(x - 3, 16, wide * n + 6, 58, strip) + metal(x - .5, 19, wide * n + 1, 53);
    for (const p of s.ports) {
      const i = kth(p), low = i % 2;
      if (p.idx <= front) { const c = i >> 1, x = blocks[Math.floor(c / n)] + c % n * wide; put(p, x, 19.5 + low * 26, wide, 26, low, x + wide / 2 + (low ? 6 : -6), 80.5, low ? DOWN : UP); }
      else { const x = rack ? 811 + (i >> 1) * 34 : 487; put(p, x, 21 + low * 26, 32, 24, 0, x + 16 + (low ? 6 : -6), 80.5, low ? DOWN : UP); }
    }
    t += text(w - 9, 12.5, name, "#3a3c41", 7.5, "end");
  } else if (kind === "CX") {
    // silver grey: ports in blocks of four, then two sockets and two slots low beside each other
    t += box(.5, .5, 539, 87, "url(#silver)", 11, "#8e9197") + '<path d="M46 1H11.5Q1 1 1 11.5V76.5Q1 87 11.5 87H46Z" fill="#8f9298" opacity=".5"/>' + '<circle cx="21" cy="64" r="8" fill="#b9bbbf" stroke="#5a5d63"/>' + text(21, 52, "MODE", "#3a3c41", 5, "middle");
    t += usbUp(51, 45) + metal(74.5, 48, 29, 26) + socket(75, 48, 1) + box(113, 15, 20, 50, "#d3d5d8", 1.5, "#94979d") + mini(116, 66) + box(121.5, 58.5, 3.4, 3.4, "#2f9e5b", 1.7) + box(70, 78, 64, 6.5, "#a6d5e6") + text(74, 83.2, "CONSOLE", "#3a3c41", 5);
    ["SYST", "STAT", "SPEED"].concat(poe ? "PoE" : []).forEach((l, i) => t += text(123, 23.5 + i * 9, l, i < 2 ? "#1f9a50" : "#6d7076", 5.4, "middle"));
    t += [142, 214].map(x => metal(x - .5, 22, 59, 52.5)).join("") + box(138, 78, 138, 6.5, YELLOW) + (poe ? text(142, 83.2, "POWER over ETHERNET", "#3a3c41", 5) : "") + box(352, 78, 84, 6.5, YELLOW) + box(438, 78, 84, 6.5, YELLOW) + text(480, 83.2, "SFP", "#3a3c41", 5, "middle") + metal(355.5, 48, 29, 26) + metal(402.5, 48, 29, 26);
    for (const p of s.ports) {
      const i = kth(p), low = i % 2;
      if (p.idx <= front) { const c = i >> 1, x = 142 + (c >> 1) * 72 + c % 2 * 29; put(p, x, 22 + low * 26.5, 29, 26, low, x + 14.5 + (low ? 6 : -6), 16, low ? DOWN : UP); }
      else if (i < 2) { const x = 356 + i * 47; put(p, x, 48, 28, 26, 1, 393.5, 56 + i * 9, i ? RIGHT : LEFT); t += text(x + 14, 44, p.idx, "#3a3c41", 5.5, "middle"); }
      else { const x = 442 + (i - 2) * 46; put(p, x, 51, 31, 23, 0, 480.5, 58 + (i - 2) * 9, i > 2 ? RIGHT : LEFT); t += text(x + 15, 47, p.idx, "#3a3c41", 5.5, "middle"); }
    }
    t += text(526, 15, name, "#3a3c41", 7.5, "end");
  } else if (/^C/.test(kind)) {
    // nearly white: the CPD and CG have their eight ports in one row, the others in two
    const row = kind !== "C", usbToo = kind === "CG";
    t += box(.5, .5, 539, 87, "#efeeea", 12, "#aaa89f") + box(5, 5, 530, 78, "url(#pale)", 9) + '<circle cx="24" cy="64" r="8" fill="#f3f3f3" stroke="#6b6e74"/>' + text(24, 52, "MODE", "#55585e", 5, "middle");
    t += (usbToo ? usbUp(59, 42) : "") + mini(79, 61) + box(84.5, 55, 3.4, 3.4, "#2f9e5b", 1.7) + metal(100.5, 45, 29, 26) + socket(101, 45, 1) + box(113.5, 38, 3.4, 3.4, "#2f9e5b", 1.7) + box(77, 73, 54, 6.5, "#a6d5e6") + text(104, 78.2, "CONSOLE", "#3a3c41", 5, "middle");
    ["SYST", "STAT", "DPLX", "SPD"].concat(poe ? "PoE" : [], /CPD-8P/.test(m) ? "PD" : []).forEach((l, i) => t += text(141, 24 + i * 9, l, i < 2 ? "#1f9a50" : "#7a7d83", 5.4));
    if (poe) { const x = row ? 176 : front > 8 ? 171 : 251, wide = row ? 224 : front > 8 ? 232 : 152; t += box(x, row ? 74 : 77, wide, 5.5, "#e8d640") + text(x + 4, row ? 78.7 : 81.7, "POWER over ETHERNET", "#3a3c41", 4.8); }
    for (const p of s.ports) {
      const i = kth(p), low = i % 2;
      if (p.idx > front) continue;
      if (row) { const x = 176 + i * 28 + (usbToo && i > 3 ? 16 : 0); t += metal(x - .5, 46, 29, 26) + text(x + 14, 39, p.idx, "#55585e", 5.5, "middle"); put(p, x, 46, 28, 26, 1, x + 14, 29, DOWN); }
      else { const x = (front > 8 ? 175 : 255) + (i >> 1) * 40; t += metal(x - .5, 22 + low * 26.5, 29, 26) + text(x - 2, 33 + low * 34, p.idx, "#55585e", 5.5, "end"); put(p, x, 22 + low * 26.5, 28, 26, low, x + 14 + (low ? 6 : -6), 16, low ? DOWN : UP); }
    }
    for (const p of ups) {
      const k = kth(p), x = 436 + k * 46, arrows = (y, up) => [472, y + (k ? 5 : -5), k ? RIGHT : LEFT];
      if (kind === "CPD") { t += box(x - .5, 42, 29, 7, "#e8d640") + metal(x - .5, 50, 29, 26); put(p, x, 50, 28, 26, 1, ...arrows(63)); t += text(x + 14, 47.7, k + 1, "#3a3c41", 5.5, "middle"); }
      else { t += box(x - 2, 40, 32, 9, "#e8d640"); both(p, x, 50, x - 1.5, 17.5, 31, arrows); t += text(x + 14, 46.7, kind === "CG" ? p.idx : k + 1, "#3a3c41", 5.5, "middle"); }
    }
    t += text(526, 14, name, "#3a3c41", 7, "end");
  } else {
    // dark grey in a blue frame: the 2960, Plus, G, S and SF
    const S = kind === "S", G = kind === "G", gone = G ? 680 : 768;
    t += box(0, 0, w, 88, S ? "url(#teal)" : "url(#blue)", 3);
    off = "#83868c";
    if (rack) {
      t += '<path d="M44 7.5H' + gone + "Q" + (gone + 8) + " 7.5 " + (gone + 12) + " 13T" + (gone + 24) + ' 18.5H884V84H44Z" fill="' + (S ? "#474b52" : "#505257") + '"/>' + box(5, 7.5, 34, 76.5, "#34363b", 2);
      const list = S ? ["SYST"].concat(/S-F/.test(m) ? [] : "RPS", lite ? [] : "MSTR", "STAT", "DPLX", "SPED", lite ? [] : "STCK", poe ? "PoE" : []) : ["SYST"].concat(lite ? "" : "RPS", "STAT", "DUPLX", "SPEED", poe ? "PoE" : []);
      t += lamps(list, 9, 17, S ? 6.8 : 8.2, ["SYST", "STAT", "MSTR"], "#c9ccd1") + text(9, 79.5, "MODE", "#c9ccd1", 4.6) + box(26, 75, 9, 6, S ? "#8fb6c6" : "#3f8aa6", 2);
      // blocks of ports: where, and how many columns; the last four of a 2960G are sockets and slots in one
      const wide = S ? 27 : G ? (front > 24 ? 27 : 31) : 28.2, blocks = G ? (front > 24 ? [[52, 8], [283, 8], [511, 6]] : [[315, 5], [518, 5]]) : (S ? [59, 240, 421, 601] : [53, 234, 415, 596]).slice(front > 24 ? 0 : 2).map(x => [x, 6]), dual = G ? 4 : 0;
      if (front < 25) t += lite && !S ? box(50, 14, blocks[0][0] - 58, 66, "url(#dots)") + (ups.length ? "" : box(776, 26, 102, 54, "url(#dots)")) : "";
      let c = 0;
      for (const [x, n] of blocks) {
        const end = wide * n;
        if (S && poe) t += box(x - 5, 25, end + 10, 58, YELLOW, 2);
        t += box(x, 9.5, end, 7.5, YELLOW, 1) + (S && poe ? "" : ribs(x, 81.5, end)) + (!S && poe ? box(x - 3, 25.5, end + 6, 55, "#c9cbcf", 2) : "") + metal(x - 1.5, 26.5, end + 3, 53);
        for (let i = 0; i < n * 2; i++) {
          const no = c * 2 + i + 1, low = i % 2, px = x + (i >> 1) * wide, lx = px + wide / 2 + (low ? 6.5 : -6.5);
          t += text(lx, 15.3, no, "#26272b", 5.6, "middle");
          put(s.ports[no - 1], px, 27 + low * 26, wide, 26, low, lx, 21.5, low ? DOWN : UP);
        }
        c += n;
      }
      if (some) t += '<rect x="' + (blocks[0][0] - 3.5) + '" y="25" width="' + (wide * 4 + 4) + '" height="56" rx="2" fill="none" stroke="#fff" stroke-width="1.6"/>';
      if (poe) t += box(blocks[0][0] - 1, 79, 52, 5, "#eceded", .8) + text(blocks[0][0] + 1, 83, "POWER over ETHERNET", "#26272b", 4.2);
      const arrows = k => y => [G ? [730, 730, 825, 825][k] : 827, y + (k % 2 ? 4.5 : -4.5), k % 2 ? RIGHT : LEFT];
      const frame = (x, y, h) => box(x, y, 38, h, "#2b2d31", 2, YELLOW);
      if (S) {
        // a USB stick, the two consoles and the management port above, the slots below
        t += usbUp(771, 22) + box(784, 21, 57, 31, "none", 1.5, "#86c5de") + text(787, 27.5, "CONSOLE", "#86c5de", 4.6) + box(786, 31, 20, 17, "#1c7c9c", 1) + mini(789, 35) + metal(810.5, 23, 29, 26) + socket(811, 23) + box(844, 21, 33, 31, "none", 1.5, YELLOW) + metal(846.5, 23, 29, 26) + socket(847, 23);
        const four = ups.length > 2;
        for (const p of ups) { const k = kth(p), x = four ? 772 + k * 26.6 : 778 + k * 52; t += four ? "" : box(x - 2, 58, 36, 25, "none", 1.5, YELLOW); put(p, x, four ? 60 : 59, four ? 26.5 : 32, four ? 21 : 23, 0, x + (four ? 13 : 16), 55.5, DOWN); }
        if (four) t += box(770.5, 58.5, 109, 24, "none", 1.5, YELLOW);
      } else if (G) {
        [686, 739, 781, 834].forEach((x, k) => { t += frame(x, 25, 56); both(s.ports[front - dual + k], x + 5, 53, x + 3, 28, 32, arrows(k)); t += text(x + 19, 23.5, front - dual + k + 1, YELLOW, 5.2, "middle"); });
      } else for (const p of ups) {
        const k = kth(p), x = 784 + k % 2 * 48;
        if (/T[CS]-|[PL]C-/.test(m)) { t += frame(x, 25, 56); both(p, x + 5, 53, x + 3, 28, 32, arrows(k)); }
        else if (k < 2) { t += frame(x, 51, 30) + metal(x + 4.5, 53, 29, 26); put(p, x + 5, 53, 28, 26, 1, ...arrows(k)(66)); }
        else { t += frame(x, 23, 26); put(p, x + 3, 25, 32, 22, 0, ...arrows(k)(36)); }
      }
      t += text(881, 14.5, name, "#e6ebee", 7.5, "end");
    } else {
      // the ones of eight ports: a console socket, one row, one uplink
      const line = /-S$|PD/.test(m), wide = line ? 29.2 : 34, n = G ? 7 : 8, edge = G || kind === "PD" ? YELLOW : "#86c5de";
      t += '<path d="M66 8H394Q403 8 407 14T421 21H534V84H66Z" fill="#505257"/>' + box(5, 8, 55, 76, "#34363b", 2) + lamps(["SYST", "STAT", "DUPLX", "SPEED"], 10, 36, 8, ["SYST", "STAT"], "#c9ccd1") + '<circle cx="47" cy="61" r="5" fill="#3f8aa6" stroke="#22333b"/>' + text(47, 73, "MODE", "#c9ccd1", 4.6, "middle");
      t += text(91, 35, "CONSOLE", "#86c5de", 6, "middle") + box(72.5, 40, 37, 38, "#2b2d31", 2, edge) + metal(76.5, 46, 29, 26) + socket(77, 46, 1) + (line ? metal(118.5, 44.5, wide * n + 3, 30) + ribs(120, 77, wide * n) : "");
      for (let i = 0; i < n; i++) {
        const x = 120 + i * wide;
        t += (line ? "" : metal(x + 1, 44.5, 32, 30)) + box(x + wide / 2 - 6, 24, 12, 7, YELLOW, 1) + text(x + wide / 2, 29.5, i + 1, "#26272b", 5.6, "middle");
        put(s.ports[i], x + (wide - 28) / 2, 46, 28, 26, 1, x + wide / 2, 36.5, DOWN);
      }
      const last = s.ports[front - (G ? 1 : 0)];
      if (kind === "PD") { t += box(432, 40, 37, 38, "#2b2d31", 2, YELLOW) + metal(436, 46, 29, 26) + text(450.5, 37, 1, YELLOW, 6, "middle"); put(last, 436.5, 46, 28, 26, 1, 477, 59, LEFT); }
      else { t += box(432, 40, 91, 38, line ? "#2b2d31" : "#e2d73f", 2, YELLOW); both(last, 437, 46, 487, 49, 32, (y, slot) => [476, slot ? 68 : 51, slot ? RIGHT : LEFT]); t += text(476, 62, G ? 8 : 1, line ? "#e6ebee" : "#26272b", 6, "middle"); }
      t += text(531, 15.5, name, "#e6ebee", 8, "end");
    }
  }
  return { w, svg: t, at, off };
}

// one port at its place: a slot or a socket, what is in it, and its light
const drawn = ([x, y, w, h, flip, lx, ly, to], light, up, bad) => (h < 26 ?
  cage(w, h, bad ? "#6a1d21" : "") + (up ? box(4, 4, w - 8, h - 8, "#d5d7da", 1) + box(6, 5.5, w - 12, 4, "currentColor", 1) + box(7, h - 10, 6, 5, "#26282c", 1) + box(w - 13, h - 10, 6, 5, "#26282c", 1) : latch(w, h)) :
  jack(flip) + (bad ? '<path d="' + JACK + '" fill="#a3262c" opacity=".55"/>' : "") + (up ? box(5, 8.5, 18, 13, "#c4c7cc", 1.5) + box(7.5, 9.5, 13, 11, "currentColor", 3) + '<circle cx="14" cy="15" r="3.4" opacity=".28"/>' : "") + "</g>") + arrow(lx - x, ly - y, to, light);

function face(s) {
  const f = seats(s), pct = (v, of) => v / of * 100 + "%";
  for (const [what, is] of [["fast", p => p.fast], ["wide", p => /^Fo/.test(p.name)], ["ten", p => /^T|^Fo/.test(p.name) || p.speed >= 10000], ["power", p => p.poe]]) all(".legend ." + what).forEach(e => e.hidden = !s.ports.some(is));
  for (const place of all(".face")) {
    const at = place.contains(document.activeElement) ? document.activeElement.dataset.idx : null, front = el("div", null, "front" + (f.w < 890 ? " small" : "")), scroll = place.scrollLeft;
    front.innerHTML = f.svg;
    for (const p of s.ports) {
      const [x, y, w, h] = f.at.get(p), b = el("button"), bad = blocked(p), lit = bad || p.up;
      b.innerHTML = '<svg viewBox="0 0 ' + w + " " + h + '" aria-hidden="true">' + drawn(f.at.get(p), lit ? "currentColor" : f.off, p.up, bad) + "</svg>";
      b.append(el("span", p.idx));
      b.style.left = pct(x, f.w); b.style.top = pct(y, 88); b.style.width = pct(w, f.w); b.style.height = pct(h, 88);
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
    // on a phone the front is wider than the screen: begin at the first port, not at the empty half of a switch with 24
    if (!place.dataset.seen && place.scrollWidth > place.clientWidth) { place.dataset.seen = 1; const x = Math.min(...s.ports.map(p => f.at.get(p)[0])) / f.w; if (x > .3) place.scrollLeft = place.scrollWidth * x - 12; }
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
