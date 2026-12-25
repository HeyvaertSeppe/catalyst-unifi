"use strict";
// Catalyst 3650: the agent in Guest Shell answers with JSON (web.py).
const backend = (() => {
  async function call(path, body) {
    const opt = body === undefined ? {} : { method: "POST", headers: { "Content-Type": "application/json", "X-Agent": "1" }, body: JSON.stringify(body) };
    let r; try { r = await fetch(path, opt); } catch (e) { throw Error("The switch does not answer. Trying again."); }
    const data = await r.json().catch(() => ({}));
    if (!r.ok) { const e = Error(data.error || "HTTP " + r.status); e.status = r.status; e.none = data.no_password; throw e; }
    return data;
  }
  const set = body => call("/api/settings", body);
  const host = u => (/^https?:\/\/([^:/]+)/.exec(u || "") || [])[1] || "";
  const plan = s => ({ plan: s.has_config ? s.plan.map(t => ({ where: t.where === "switch" ? "Whole switch" : t.where, what: t.what, lines: t.lines })) : [], notes: s.notes,
    plan_text: s.has_config ? "" : "UniFi has not sent settings yet. They arrive right after adoption." });
  return {
    every: 5000, more: true, finds: "Not set",
    async status() {
      let s;
      try { s = await call("/api/status"); } catch (e) {
        if (e.status !== 401) throw e;
        if (e.none) document.getElementById("login-msg").textContent = "No password is set yet. On the switch, type: guestshell run python /flash/unifi3650/agent/ctl.py password";
        return null;
      }
      const w = s.switch, c = s.config, near = n => (s.neighbours.find(x => x.port === n) || {});
      return Object.assign({
        name: w.hostname || w.model || "Catalyst 3650", model: w.model, version: w.version && "IOS-XE " + w.version, shown_as: s.shown_as, ip: s.source_ip, mac: c.mac, serial: w.serial, uptime: w.uptime, agent: s.version,
        update: s.update && Object.assign({ now: s.now }, s.update), controller: host(s.inform_url), auto: !c.inform_url, adopted: s.adopted, contact: s.contact, ok: s.contact === "connected" && !s.read_error,
        problems: [s.read_error && "The switch could not be read: " + s.read_error + ".", s.sync_error && "Settings from UniFi are not applied: " + s.sync_error + ".", w.hot && "A temperature sensor is in the red.", w.fan_fault && "A fan has failed.",
          s.ip_clash && "UniFi would see the address that the switch calls from, and then tries to adopt over SSH. Enter another address under Settings."].filter(Boolean),
        poe: s.poe, temp: w.temp, cpu: w.cpu, mem: w.mem, applying: c.apply, waiting: false,
        ports: s.ports.map(p => Object.assign({}, p, { neighbour: near(p.name).name || near(p.name).chassis })),
        cfg: { uplink: c.uplink, protected: c.protected.join(", "), restart: c.allow_restart, save: c.save, report_ip: c.report_ip, mac: c.mac, ports: c.ports },
        log: s.log.map(([t, x]) => new Date(t * 1000).toLocaleTimeString() + "  " + x)
      }, plan(s));
    },
    async plan() { await call("/api/sync", {}); await new Promise(r => setTimeout(r, 2500)); return plan(await call("/api/status")); },
    async act(what, d) {
      if (what === "port") await call("/api/port", { port: d.idx, do: d.do });
      else if (what === "controller") { await call("/api/reset", {}); await set({ inform_url: d.address ? "http://" + d.address + ":8080/inform" : "" }); }
      else if (what === "forget") await call("/api/reset", {});
      else if (what === "uplink") await set({ uplink: d.port, protected: d.protected.split(/[\s,]+/).filter(Boolean) });
      else if (what === "options") { const v = { report_ip: d.report_ip, ports: d.ports }; if (!document.getElementById("mac").disabled) v.mac = d.mac; await set(v); }
      else if (what === "option") await set({ [d.name === "restart" ? "allow_restart" : d.name]: d.on });
      else if (what === "apply") await set({ apply: d.on });
      else if (what === "update") {
        await call("/api/update", d);
        if (d.do === "mode") return "";
        for (let i = 0, was = (await call("/api/status")).version; i < 100; i++) {
          await new Promise(r => setTimeout(r, 2000));
          let s; try { s = await call("/api/status"); } catch (e) { if (e.status === 401) location.reload(); continue; }     // the new one starts
          if (s.version !== was) { location.reload(); return "Version " + s.version + " runs now"; }
          if (!s.update.doing) { if (s.update.error) throw Error("That did not work: " + s.update.error); return s.update.new ? "Version " + s.update.new.version + " is available" : "This is the newest version"; }
        }
        throw Error("This takes long. See the page Log.");
      }
      else await call("/api/" + what, {});
      return { save: "Saved", backup: "The backup is made. The log says its name", reload: "The switch restarts" }[what];
    },
    login: pw => call("/api/login", { password: pw }), logout: () => call("/api/logout", {}).catch(() => {}),
    password: (old, now) => call("/api/password", { old, new: now })
  };
})();
