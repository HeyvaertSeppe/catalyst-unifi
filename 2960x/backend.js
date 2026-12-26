"use strict";
// Every Catalyst 2960: IOS's own web server hands out this page and runs commands (/level/15/exec/-/...). Ports and the like come
// from show commands. What the agent knows comes from web pages that it writes to the flash next to this one. What changes something
// goes to the agent, through the applet unifi-web, or as the name of a file where that does not work.
const backend = (() => {
  let form = 0, slow = {}, slowAt = 0, state = {}, queue = Promise.resolve(), seen = null, asked = false, why = "", other = false, old = false; const bad = new Set();
  const REPO = "https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/", FORMER = "https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/";
  const forms = [w => "/level/15/exec/-/" + w + "/CR", w => "/level/15/exec/-/" + w, w => "/exec/" + w + "/CR"];
  const wait = ms => new Promise(r => setTimeout(r, ms));
  // one at a time: the web server of a switch takes only a few connections
  function run(words) { const p = queue.then(() => ask(words)); queue = p.catch(() => {}); return p; }
  const get = (path, ms) => fetch(path, { cache: "no-store", credentials: "same-origin", signal: AbortSignal.timeout(ms) });
  // A page that the agent wrote. Half of it, because the agent is writing: once more.
  async function own(name) {
    let r;
    for (let n = 0; n < 3; n++) {
      if (n) await wait(700);
      try { r = await get("/" + name, 15000); } catch (e) { why = name + ": no answer"; continue; }
      if (!r.ok) { why = name + ": " + r.status; return ""; }
      const t = new DOMParser().parseFromString(await r.text(), "text/html").body.textContent.replace(/\r/g, "");
      if (/^end\s*$/m.test(t)) { why = ""; return t; }
      why = name + ": not complete";
    }
    return "";
  }
  async function ask(words) {
    const path = words.split(" ").map(w => encodeURIComponent(w).replace(/%3A/g, ":")).join("/");
    for (let n = 0, was = form; ; n++) {
      let r;
      try { r = await get(forms[form](path), 60000); } catch (e) { throw Error("The switch does not answer. Trying again."); }
      if (r.status === 401 || r.status === 403) throw Error("The switch does not let this user in. Sign in with a user that has privilege 15.");
      const text = r.ok ? new DOMParser().parseFromString(await r.text(), "text/html").body.textContent.replace(/\r/g, "") : "";
      if (r.ok && !/%\s?(Invalid input|Incomplete command|Unrecognized)/.test(text)) return text;
      // the way to write a command that suits this IOS; a command that none suits is asked once in all ways, and then in one
      if (n === forms.length - 1 || bad.has(words)) { bad.add(words); form = was; if (r.ok) return ""; throw Error("The switch did not take: " + words); }
      form = (form + 1) % forms.length;
    }
  }
  // The way before version 2.6.3, for an agent that does not write pages yet. IOS shows a file as numbers when it finds anything but plain letters in it: "00000010: 6164 ...   ad.."
  async function file(name) {
    const t = await run("more flash:unifi2960x." + name).catch(() => ""), rows = [...t.matchAll(/^\s*[0-9A-F]{8}: +((?:[0-9A-F]{2,8} ?){1,4})/gm)];
    if (!rows.length || !/^\s*0{8}: /m.test(t)) return t;
    return new TextDecoder().decode(new Uint8Array(rows.flatMap(r => (r[1].match(/[0-9A-F]{2}/g) || []).map(x => parseInt(x, 16))))).replace(/\r/g, "");
  }
  const mac = m => m.replace(/[^0-9a-f]/gi, "").toLowerCase().replace(/(..)(?=.)/g, "$1:");
  const pairs = t => { const o = {}; for (const m of t.matchAll(/^[ \t]*([a-z]+)=(.*?)[ \t]*$/gm)) if (m[1] !== "key") o[m[1]] = m[2]; return o; };
  // like "model" in agent.tcl; an adopted switch stays what it was adopted as
  const MODELS = { US48PRO: "USW-Pro-48-PoE", US48PRO2: "USW-Pro-48", US24PRO: "USW-Pro-24-PoE", US24PRO2: "USW-Pro-24", USPH24P: "USW-Pro-HD-24-PoE", USPH24: "USW-Pro-HD-24", USPM16P: "USW-Pro-Max-16-PoE", USPM16: "USW-Pro-Max-16", USLP8P: "USW-Pro-8-PoE" };
  const front = p => p.fe ? p.name[0] === "F" : !p.te && p.no <= p.copper;
  function shownAs(model, ports, was) {
    const poe = /^WS-C?\d+[A-Z]*[-+](SM-)?[A-Z]?\d+[A-SU-Z]/.test(model), n = ports[0].copper, slots = ports.filter(p => !front(p)).length;
    const k = n > 24 ? (poe ? "US48PRO" : "US48PRO2") : n > 16 ? (slots <= 2 ? (poe ? "US24PRO" : "US24PRO2") : (poe ? "USPH24P" : "USPH24")) : ports.length <= 10 ? "USLP8P" : poe ? "USPM16P" : "USPM16";
    return MODELS[was === "old" ? (n === 48 ? "US48PRO" : "USPH24P") : was || k];
  }
  const host = u => (/^http:\/\/([^:/]+)/.exec(u || "") || [])[1] || "";

  function version(t) {
    const get = r => (r.exec(t) || [])[1] || "";
    let up = 0; const line = get(/uptime is ([^\n]+)/);
    for (const [u, s] of [["year", 31536000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60]]) { const m = new RegExp("(\\d+) " + u).exec(line); if (m) up += m[1] * s; }
    return { name: get(/^\s*(\S+) uptime is/m) || "Catalyst 2960", model: get(/Model number\s*:\s*(\S+)/i) || get(/(WS-C\S+)/), ios: get(/Version ([\w.()]+)/), mac: mac(get(/Base ethernet MAC Address\s*:\s*(\S+)/i)), serial: get(/System serial number\s*:\s*(\S+)/i), up };
  }
  // as the agent does it: an SFP+ slot goes by two names, Gi1/0/49 and Te1/0/1, and the one with the module in it counts
  function portList(t, model) {
    const out = [];
    for (const l of t.split("\n")) {
      const m = /^\s*((?:Fa|Gi|Te)(?:(\d+)\/)?0\/(\d+))\s+(.*?)\s*\b(connected|notconnect|disabled|err-disabled|monitoring|inactive|suspended|sfpAbsent|noOperMem|faulty)\s+(\S+)\s+(\S+)\s+(\S+)\s*(.*?)\s*$/.exec(l);
      if (!m) continue;
      const v = /(\d+)(G?)/.exec(m[8]);
      const up = m[5] === "connected" || m[5] === "monitoring";
      out.push({ member: +(m[2] || 0), there: (up ? 2 : 0) + (m[9] && !/not present|no transceiver|unknown|no media/i.test(m[9]) ? 1 : 0), rj: /^10\/100\/1000BaseTX?$/.test(m[9]), slot: /SFP|Base-?([SLEZB]X|CWDM)/i.test(m[9]), te: m[1][0] === "T", no: +m[3], name: m[1], label: m[4], state: m[5], enable: m[5] !== "disabled", up,
        vlan: m[6] === "trunk" ? "Trunk" : m[6], duplex: !/half/.test(m[7]), speed: v ? v[1] * (v[2] ? 1000 : 1) : 0, macs: [], clients: 0, poe: null });
    }
    const kind = p => "FGT".indexOf(p.name[0]), first = Math.min(...out.map(p => p.member)), all = out.filter(p => p.member === first).sort((a, b) => kind(a) - kind(b) || a.no - b.no);
    let copper = +(/^WS-C?\d+[A-Z]*[-+](?:SM-)?[A-Z]?(\d+)/.exec(model) || [])[1];
    if (!(copper >= 7 && copper <= 48)) copper = all.some(p => !p.te && p.no === 40) ? 48 : 24;
    for (const p of all.filter(p => p.te)) {
      const at = all.findIndex(q => q.name[0] === "G" && q.no === copper + p.no);
      if (at >= 0) { all.splice(all.indexOf(p), 1); if (p.there >= all[at].there) all[at] = p; }
    }
    const list = all.slice(0, 52), fast = list.length > 0 && list[0].name[0] === "F";
    list.forEach((p, i) => { p.idx = i + 1; p.copper = copper; p.fe = fast; p.cage = !front(p) && !(p.rj && (!/^WS-C2960X/.test(model) || /PSQ/.test(model))); });
    return list;
  }
  function power(t, ports) {
    const poe = { budget: 0, used: 0 }, by = Object.fromEntries(ports.map(p => [p.name, p]));
    for (const l of t.split("\n")) {
      let m = /^\s*(\d+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*$/.exec(l);
      if (m) { poe.budget += +m[2]; poe.used += +m[3]; continue; }
      m = /^Available:\s*([\d.]+)\s*\(w\)\s+Used:\s*([\d.]+)/.exec(l);
      if (m) { poe.budget = +m[1]; poe.used = +m[2]; continue; }
      m = /^\s*(\S+)\s+(auto|static|off|never)\s+(\S+)\s+([\d.]+)\s+(.*\S)\s+(\S+)\s+[\d.]+\s*$/.exec(l);
      if (m && by[m[1]]) by[m[1]].poe = { admin: m[2], on: m[3] === "on", watts: +m[4], device: m[5], class: m[6] };
    }
    return poe;
  }
  function clients(t, ports) {
    const by = Object.fromEntries(ports.map(p => [p.name, p]));
    for (const m of t.matchAll(/^\s*\d+\s+([0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4})\s+DYNAMIC\s+(\S+)/gim)) { const p = by[m[2]]; if (p) { p.macs.push(mac(m[1])); p.clients++; } }
  }
  const numbers = v => (String(v || "").match(/\d+/g) || []).concat(0, 0, 0, 0).slice(0, 4).map(Number);
  const newer = (a, b) => { const x = numbers(a), y = numbers(b), i = x.findIndex((n, j) => n !== y[j]); return i >= 0 && x[i] > y[i]; };
  // The browser looks as well: it can often reach GitHub where the switch cannot.
  async function look() {
    try {
      const own = (slow.set || {}).source, list = base => fetch(base + "dist/versions.txt", { cache: "no-store", credentials: "omit" });
      let r = await list(own || REPO);
      if (!own && r.status === 404) r = await list(FORMER);
      const t = r.ok ? await r.text() : "";
      const m = /^catalyst-2960x ([\d.]+) [^|\n]*\|(.*)$/m.exec(t);
      if (m && /(^|\n)end\s*$/.test(t)) seen = { version: m[1], news: m[2].trim() };
    } catch (e) { /* no way to the internet here */ }
  }
  function updates(own, mode) {
    const u = slow.upd || {}, best = seen && newer(seen.version, u.version) ? seen : { version: u.version, news: u.news }, some = mode !== "off" && own && newer(best.version, own) ? best : null;
    return { mode, checked: +u.checked || 0, error: some || mode !== "off" ? u.error : "", new: some, hand: some && u.error ? "The switch has to reach GitHub for this. If it cannot: take install.tcl and unifi2960x.tcl from the folder dist/2960x of github.com/HeyvaertSeppe/project-unified, put them on a USB stick in the switch, and type: tclsh usbflash0:install.tcl" : "" };
  }
  const whole = t => /^\s*end\s*$/m.test(t) ? pairs(t) : null;
  // What the agent says about itself, what was chosen, and what is known of updates. Unreadable now: what was read before stays.
  async function agent() {
    const t = await own("unifi2960x.html");
    if (t) {
      old = false;
      const part = w => pairs([...t.matchAll(new RegExp("^" + w + " (.*)$", "gm"))].map(m => m[1]).join("\n"));
      slow.state = part("now"); slow.set = part("set"); slow.upd = part("upd");
      return;
    }
    const failed = why, now = whole(await file("now"));
    if (now) { why = ""; old = true; slow.state = now; slow.set = pairs(await file("set")); slow.upd = whole(await file("upd")); }
    else { why = failed; slow.state = slow.state || {}; slow.set = slow.set || {}; }
  }

  function make() {
    const v = slow.version || {}, set = slow.set || {}, st = slow.state || {}, ports = slow.ports || [], log = slow.log || [], said = [...log].reverse();
    // what the agent said last about its controller; it says so only when it changes
    const talk = said.find(l => /: (connected|being adopted|waiting: press|no answer from|no UniFi controller|the controller |found the UniFi|answer not readable|problem: )/.test(l)) || "", contact = st.talk || talk.replace(/^.*?UNIFI: /, "").trim();
    const adopted = st.adopted === "1", url = st.url || set.inform, applying = set.apply === "on" || (set.apply === "auto" && st.same === "1"), up = set.uplink || (slow.uplink || "");
    ports.forEach(p => p.uplink = p.name === up);
    return {
      name: v.name || "Switch", model: v.model, version: v.ios && "IOS " + v.ios, shown_as: v.name && ports.length ? shownAs(v.model, ports, adopted && (st.shown || "old")) : "", ip: location.hostname, mac: v.mac, serial: v.serial, uptime: v.up, agent: st.ver,
      controller: host(url), auto: !set.inform, adopted, contact: /^(connected|being adopted)$/.test(contact) ? "" : contact, ok: adopted && (!contact || contact === "connected" || contact === "being adopted"),
      problems: [slow.hot && "A temperature sensor is in the red.", slow.fan && "A fan has failed.", slow.none && "This page has no word from the agent yet" + (why ? " (" + why + ")" : "") + ". After an installation or a restart that takes a minute or two. Does this stay here? Type on the switch: unifi status"].filter(Boolean),
      update: slow.set && updates(st.ver, set.update || "offer"), poe: slow.poe || { budget: 0, used: 0 }, temp: slow.temp, applying, waiting: set.apply === "auto" && !applying, ports, plan: null,
      cfg: { uplink: set.uplink, restart: set.restart === "on", calm: set.pace === "calm" }, log
    };
  }
  const kron = () => !!slow.set && slow.set.start === "kron";
  const put = (words, file) => run(file ? "show clock | redirect flash:unifi-ask_" + words.join("_") : "event manager run unifi-web " + words.join(" "));
  async function request(what, a, b) {
    const id = String(Date.now() % 1e9), word = x => String(x === undefined || x === "" ? "x" : x).replace(/\//g, "-");
    const words = [id, what, word(a), word(b)], began = Date.now();
    // some IOS answer only when the applet is through, so this does not wait for that
    let sent = false, twice = other || kron();
    put(words, twice).catch(() => {}).then(() => { sent = true; });
    while (Date.now() - began < 280000) {
      await wait(Date.now() - began < 15000 ? 1500 : 3000);
      const t = await own("unifi2960x-out.html") || (old ? await file("out") : ""), at = t.search(new RegExp("^\\s*id=" + id + "\\s*$", "m"));
      if (at >= 0) { const m = /id=\d+[^\n]*\n([\s\S]*?)\n\s*end\s*(\n|$)/.exec(t.slice(at)); if (m && m[1].trim() !== "busy") { const said = m[1].trim(); slowAt = 0; if (/^(Not done|No such|No backup|First set|Give the)/.test(said)) throw Error(said.replace(/^Not done: /, "")); return said; } }
      // not a word about it: the web server does not start applets here. The agent finds the question on the flash, a bit later
      else if (sent && !twice && Date.now() - began > 20000) { twice = other = true; put(words, true).catch(() => {}); }
    }
    throw Error("The agent did not answer. See the page Log.");
  }
  return {
    every: 9000, more: false, finds: "Found automatically",
    async status(part) {
      if (!slow.version) { slow.version = version(await run("show version")); }
      const ports = portList(await run("show interfaces status"), slow.version.model);
      if (!ports.length) throw Error("The switch does not show its ports to this page.");
      const poe = power(await run("show power inline"), ports);
      if (slow.macs) clients(slow.macs, ports);
      slow.ports = ports; slow.poe = poe;
      if (Date.now() - slowAt > 45000) {
        if (!slow.set) part(make());
        await agent();
        if (!asked && slow.set.update !== "off") { asked = true; look().then(() => part(make())); }
        slow.log = (await run("show logging")).split("\n").filter(l => /UNIFI: /.test(l)).map(l => l.replace(/%SYS-\d-USERLOG_\w+: Message from tty\d+\(user id:[^)]*\): /, "").trim());
        slow.none = !slow.state.ver;
        if (!slow.macs) part(make());
        slow.macs = await run("show mac address-table dynamic"); ports.forEach(p => { p.macs = []; p.clients = 0; }); clients(slow.macs, ports);
        // the way to the network: the port behind which the default gateway is
        const route = await run("show ip route"), gw = (/Gateway of last resort is ([\d.]+)/.exec(route) || /Default gateway is ([\d.]+)/i.exec(route) || [])[1], arp = await run("show ip arp"), hop = [gw, host(slow.state.url || slow.set.inform)].map(ip => ip && new RegExp("Internet\\s+" + ip.replace(/\./g, "\\.") + "\\s+\\S+\\s+([0-9a-f.]+)").exec(arp)).find(Boolean);
        slow.uplink = hop ? (ports.find(p => p.macs.includes(mac(hop[1]))) || {}).name : slow.uplink;
        const env = await run("show env all"); slow.temp = +(/System Temperature Value:\s*(\d+)/i.exec(env) || [])[1] || 0; slow.hot = /Temperature State:\s*RED/i.test(env); slow.fan = /FAN[^\n]*(FAULTY|NOT OK|FAILED)/i.test(env);
        slowAt = Date.now();
      }
      return make();
    },
    async plan() {
      const t = await request("plan"), plan = []; let at = null; const notes = [], text = [];
      for (const l of t.split("\n")) {
        const m = /^(\S[^:]*): (.*)$/.exec(l);
        if (/^ {4}\S/.test(l) && at) at.lines.push(l.trim());
        else if (/^(note|waiting): /.test(l)) { notes.push(l); at = null; }
        else if (m && !/^No plan/.test(l)) plan.push(at = { where: m[1] === "switch" ? "Whole switch" : m[1] === "uplink" ? "Uplink" : m[1], what: m[2], lines: [] });
        else if (l.trim()) { at = null; text.push(l.trim()); }
      }
      return { plan: plan.filter(p => p.lines.length), notes, plan_text: text[0] };
    },
    async act(what, d) {
      if (what === "save") { await run("write memory"); return "Saved"; }
      if (what === "port") return request("port", d.name, d.do);
      if (what === "controller") return request("controller", d.address || "auto");
      if (what === "uplink") return request("uplink", d.port || "auto");
      if (what === "option") return d.name === "calm" ? request("pace", d.on ? "calm" : "fast") : request("restart", d.on ? "on" : "off");
      if (what === "apply") return request("apply", d.on ? "on" : "off");
      if (what === "update") {
        if (d.do === "mode") return request("update", d.mode);
        if (d.do === "look") { await look(); return request("update", "look"); }
        const was = slow.state.ver, said = await request("update", "install");
        for (let i = 0; i < 60 && / is in place/.test(said); i++) {
          await wait(8000);
          await agent().catch(() => {});
          const t = slow.state.try || "";
          if (/ok/.test(t) && slow.state.ver !== was) { location.reload(); break; }
          if (/^bad /.test(t)) throw Error("The new version did not work on this switch, so the one before is back.");
        }
        return said;
      }
      if (what === "reload") { put([Date.now() % 1e9, "reload", "x", "x"], other || kron()).catch(() => {}); await wait(4000); return "The switch restarts. This page comes back by itself in about 5 minutes"; }
      return request(what);
    }
  };
})();
