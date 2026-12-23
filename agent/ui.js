"use strict";
const $ = id => document.getElementById(id);
let last = null, picked = null, dirty = new Set(), timer = null, toastTimer = null;

function toast(text) { $("toast").textContent = text; clearTimeout(toastTimer); toastTimer = setTimeout(() => $("toast").textContent = "", 4000); }
function el(tag, text, cls) { const e = document.createElement(tag); if (text !== undefined) e.textContent = text; if (cls) e.className = cls; return e; }

async function call(path, body) {
  const opt = body === undefined ? {} : { method: "POST", headers: { "Content-Type": "application/json", "X-Agent": "1" }, body: JSON.stringify(body) };
  const r = await fetch(path, opt), data = await r.json();
  if (r.status === 401 && path !== "/api/login") { showLogin(data.no_password); throw new Error("Sign in first"); }
  if (!r.ok) throw new Error(data.error || "HTTP " + r.status);
  return data;
}
async function send(path, body, done) {
  try { await call(path, body); toast(done); setTimeout(refresh, 800); return true; } catch (e) { toast(e.message); return false; }
}
function showLogin(noPassword) {
  clearTimeout(timer); $("app").hidden = true; $("login").hidden = false;
  $("login-msg").textContent = noPassword ? "No password is set yet. On the switch, run: guestshell run python /flash/unifi3650/agent/ctl.py password" : "";
  $("pw").focus();
}

const rate = b => b * 8 >= 1e9 ? (b * 8 / 1e9).toFixed(2) + " Gb/s" : b * 8 >= 1e6 ? (b * 8 / 1e6).toFixed(1) + " Mb/s" : b * 8 >= 1e3 ? Math.round(b * 8 / 1e3) + " kb/s" : Math.round(b * 8) + " b/s";
const span = s => s >= 86400 ? Math.floor(s / 86400) + " d " + Math.floor(s % 86400 / 3600) + " h" : s >= 3600 ? Math.floor(s / 3600) + " h " + Math.floor(s % 3600 / 60) + " min" : Math.floor(s / 60) + " min";
const speed = s => s >= 1000 ? s / 1000 + " Gb/s" : s + " Mb/s";
function facts(dl, rows) { dl.replaceChildren(...rows.filter(r => r[1] !== null && r[1] !== undefined && r[1] !== "").map(([k, v]) => { const d = el("div"); d.append(el("dt", k), el("dd", v)); return d; })); return dl; }

const blocked = p => !p.enable || p.state === "err-disabled" || (p.up && p.stp === "discarding");
function word(p) {
  if (!p.enable) return "Turned off";
  if (p.state === "err-disabled") return "Shut by IOS (err-disabled)";
  if (!p.up) return "No link";
  return speed(p.speed) + (p.duplex ? "" : ", half duplex") + (p.stp === "discarding" ? ", blocked by spanning tree" : "");
}
function face(s) {
  const focused = document.activeElement && document.activeElement.dataset.idx;
  $("face").replaceChildren(...s.ports.map((p, i) => {
    const b = el("button", p.idx, "p");
    b.dataset.idx = p.idx; b.type = "button";
    if (blocked(p)) b.classList.add("bad");
    else if (p.up) b.classList.add(p.speed >= 10000 ? "s10000" : p.speed >= 1000 ? "s1000" : "s100");
    const column = Math.floor(i / 2), before = s.ports[(column - 1) * 2];
    if (column && (column % 6 === 0 || (p.cage && before && !before.cage))) b.classList.add("gap");
    if (p.uplink) b.classList.add("up-link");
    if (p.poe && p.poe.on) b.append(el("b", "\u26A1"));
    b.setAttribute("aria-pressed", picked === p.idx);
    b.setAttribute("aria-label", "Port " + p.idx + ", " + word(p) + (p.poe && p.poe.on ? ", " + p.poe.watts + " W" : ""));
    b.title = p.name + (p.label ? " \u00B7 " + p.label : "") + " \u00B7 " + word(p);
    b.onclick = () => { picked = picked === p.idx ? null : p.idx; render(last); };
    return b;
  }));
  if (focused) { const f = $("face").querySelector("[data-idx='" + focused + "']"); if (f) f.focus(); }
}
function portPanel(s) {
  const p = s.ports.find(x => x.idx === picked), box = $("port");
  box.hidden = !p; if (!p) return;
  const poe = !p.poe ? null : p.poe.on ? p.poe.watts.toFixed(1) + " W " + (p.poe.measured ? "measured" : "set aside") + (p.poe.device && p.poe.device !== "n/a" ? ", " + p.poe.device : "") + (p.poe.class ? ", class " + p.poe.class : "")
    : p.poe.admin === "off" || p.poe.admin === "never" ? "Turned off" : p.poe.oper === "off" ? "Nothing to power" : p.poe.oper;
  const n = s.neighbours.find(x => x.port === p.name);
  const dl = facts(el("dl"), [["Link", word(p)], ["PoE", poe], ["Receiving", rate(p.rx)], ["Sending", rate(p.tx)], ["Clients", p.clients],
    ["Neighbour", n && (n.name || n.chassis)], ["Errors", p.errors || null], ["Dropped", p.dropped || null], ["Aggregation", p.lag && "Port-channel " + p.lag],
    ["Role", [p.uplink && "Uplink", p.protected && "Protected"].filter(Boolean).join(", ")], ["MAC addresses", p.macs.join(", ")]]);
  const kids = [el("h2", "Port " + p.idx + " (" + p.name + ")" + (p.label && p.label !== "Port " + p.idx ? ": " + p.label : "")), dl];
  if (p.poe && p.poe.on) {
    const b = el("button", "Power cycle this port");
    b.disabled = !s.config.apply || p.protected;
    b.onclick = () => confirm("Cut the power on port " + p.idx + " for five seconds?") && send("/api/power-cycle", { port: p.idx }, "Power cycle started");
    kids.push(b);
    if (b.disabled) kids.push(el("p", p.protected ? "This port is protected." : "Turn on \u201CLet UniFi configure this switch\u201D to use this.", "hint"));
  }
  box.replaceChildren(...kids);
}
function fill(id, value) { if (!dirty.has(id)) { const e = $(id); if (e.type === "checkbox") e.checked = value; else e.value = value; } }

function render(s) {
  last = s;
  const w = s.switch, c = s.config;
  $("title").textContent = w.hostname || w.model || "Catalyst";
  $("subtitle").textContent = [w.model, w.version && "IOS-XE " + w.version, s.shown_as && "shown in UniFi as " + s.shown_as].filter(Boolean).join(" \u00B7 ");
  const good = s.adopted && s.contact === "connected" && !s.read_error;
  $("contact").textContent = s.contact.charAt(0).toUpperCase() + s.contact.slice(1);
  $("contact").className = good ? "ok" : /waiting|being adopted|no inform/.test(s.contact) ? "" : "bad";
  const problems = [s.read_error && "The switch could not be read: " + s.read_error, s.sync_error && "Settings from UniFi are not applied: " + s.sync_error,
    w.hot && "A temperature sensor is in the red.", w.fan_fault && "A fan has failed."].filter(Boolean);
  $("alert").hidden = !problems.length; $("alert").textContent = problems.join(" ");
  face(s); portPanel(s);
  facts($("numbers").firstChild || $("numbers").appendChild(el("dl")), [["PoE power", s.poe.budget ? s.poe.used + " of " + s.poe.budget + " W" : "none"],
    ["Ports in use", s.ports.filter(p => p.up).length + " of " + s.ports.length], ["Clients", s.ports.reduce((n, p) => n + (p.uplink ? 0 : p.clients), 0)],
    ["Temperature", w.temp ? w.temp + " \u00B0C" : null], ["CPU", w.cpu === null || w.cpu === undefined ? null : w.cpu + "%"], ["Memory", w.mem ? w.mem + "%" : null], ["Uptime", w.uptime ? span(w.uptime) : null]]);

  $("adopt-text").textContent = s.adopted ? "Adopted. UniFi reaches it through " + s.inform_url + "." :
    s.inform_url ? "Open UniFi Devices, find " + s.shown_as + " and press Adopt. Leave this page open to see it connect." : "Enter your controller\u2019s inform URL, with its IP address. The switch then appears in UniFi, ready to adopt.";
  fill("inform_url", s.inform_url || ""); fill("report_ip", c.report_ip); fill("mac", c.mac);
  $("inform_url").disabled = $("mac").disabled = s.adopted;
  $("ip-hint").textContent = s.ip_clash ? "This is the address the switch calls from, so UniFi will try to adopt over SSH and fail. Enter another address."
    : s.report_ip ? "UniFi shows " + s.report_ip + ". It must differ from the address the switch calls from (" + (s.source_ip || "unknown") + ")." : "";
  $("reset").disabled = !s.adopted;
  for (const k of ["apply", "save", "allow_restart"]) fill(k, c[k]);
  if (!dirty.has("uplink")) {
    $("uplink").replaceChildren(new Option("Not set", ""), ...s.ports.map(p => new Option("Port " + p.idx + " (" + p.name + ")", p.name)));
    $("uplink").value = c.uplink;
  }
  fill("protected", c.protected.join(", ")); fill("ports", c.ports);

  const n = s.plan.length;
  $("plan-title").textContent = c.apply ? "Changes still to make" : "What UniFi would change";
  $("plan-text").textContent = !s.has_config ? "UniFi has not sent settings yet. They arrive right after adoption."
    : !n ? "The switch already runs everything UniFi asks for." : c.apply ? "These settings differ from UniFi." :
    "Read this before you let UniFi configure the switch: anything set on the switch but not in UniFi is replaced by UniFi\u2019s defaults. To keep a setting, make it in UniFi first.";
  $("notes").replaceChildren(...s.notes.map(t => el("li", t)));
  const open = new Set([...$("plan").querySelectorAll("details[open]")].map(d => d.dataset.key));
  $("plan").replaceChildren(...s.plan.map(t => {
    const d = el("details"), sum = el("summary", t.where === "switch" ? "Whole switch " : t.where + " ");
    d.dataset.key = t.where + t.what; d.open = open.has(d.dataset.key);
    sum.append(el("span", t.what)); d.append(sum, el("pre", t.lines.join("\n"))); return d;
  }));
  const log = $("log"), end = log.scrollTop + log.clientHeight >= log.scrollHeight - 20;
  log.textContent = s.log.map(([t, x]) => new Date(t * 1000).toLocaleTimeString() + "  " + x).join("\n");
  if (end) log.scrollTop = log.scrollHeight;
}
async function refresh() {
  clearTimeout(timer);
  try { const s = await call("/api/status"); $("login").hidden = true; $("app").hidden = false; render(s); }
  catch (e) { if (!$("login").hidden) return; $("alert").hidden = false; $("alert").textContent = "The dashboard does not answer. Trying again."; }
  timer = setTimeout(refresh, 5000);
}

for (const id of ["inform_url", "report_ip", "mac", "uplink", "protected", "ports"]) $(id).addEventListener("input", () => dirty.add(id));
function form(id, fields, make) {
  $(id).onsubmit = async e => { e.preventDefault(); if (await send("/api/settings", make(), "Saved")) setTimeout(() => fields.forEach(f => dirty.delete(f)), 700); };
}
form("adopt-form", ["inform_url", "report_ip", "mac"], () => {
  const d = { report_ip: $("report_ip").value }; if (!last.adopted) { d.inform_url = $("inform_url").value; d.mac = $("mac").value; } return d;
});
form("ports-form", ["uplink", "protected", "ports"], () => ({ uplink: $("uplink").value, ports: $("ports").value,
  protected: $("protected").value.split(/[\s,]+/).filter(Boolean) }));
for (const id of ["apply", "save", "allow_restart"]) $(id).onchange = async e => {
  const on = e.target.checked;
  if (id === "apply" && on && last.plan.length && !confirm("UniFi will now change " + last.plan.length + " things on the switch, listed under \u201CWhat UniFi would change\u201D. Go ahead?")) { e.target.checked = false; return; }
  dirty.add(id); if (!await send("/api/settings", { [id]: on }, "Saved")) e.target.checked = !on; setTimeout(() => dirty.delete(id), 700);
};
$("reset").onclick = () => confirm("Forget the controller? Also remove the switch in UniFi. The settings on the switch stay.") && send("/api/reset", {}, "Adoption reset");
$("sync").onclick = () => send("/api/sync", {}, "Comparing");
$("save-now").onclick = () => send("/api/save", {}, "Saving");
$("logout").onclick = async () => { await send("/api/logout", {}, "Signed out"); showLogin(); };
$("pw-form").onsubmit = async e => { e.preventDefault(); if (await send("/api/password", { old: $("old").value, new: $("new").value }, "Password changed. Sign in again.")) e.target.reset(); };
$("login-form").onsubmit = async e => {
  e.preventDefault();
  try { await call("/api/login", { password: $("pw").value }); $("pw").value = ""; refresh(); } catch (x) { $("login-msg").textContent = x.message; }
};
refresh();
