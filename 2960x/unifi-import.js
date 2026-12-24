// Gives a Catalyst 2960-X in UniFi the settings that it has now: VLANs, name and every port.
// In your browser, signed in to UniFi and with UniFi Network open: press F12, choose Console, paste all of this, press Enter.
// The switch sends its settings along with its reports; this script makes UniFi's settings out of them. It asks first.
// It never deletes anything, and changes no network that you have.
(async () => {
  const say = (t, bad) => console.log("%c" + t, "font-size:13px;" + (bad ? "color:#d33;font-weight:bold" : ""));
  const root = location.pathname.startsWith("/manage") ? "" : "/proxy/network";
  const site = (location.pathname.match(/\/(?:manage|network)\/([^/]+)/) || [])[1] || "default";
  let token = (document.cookie.match(/(?:^|; )csrf_token=([^;]+)/) || [])[1] || "";
  const call = async (path, body, method) => {
    const r = await fetch(`${root}/api/s/${site}/${path}`, {
      method: method || (body ? "POST" : "GET"), credentials: "include",
      headers: Object.assign({ "Content-Type": "application/json" }, token ? { "X-CSRF-Token": token } : {}),
      body: body ? JSON.stringify(body) : undefined });
    token = r.headers.get("x-updated-csrf-token") || r.headers.get("x-csrf-token") || token;
    let j = {};
    try { j = await r.json(); } catch (e) { /* no JSON: the status says enough */ }
    if (!r.ok || !j.meta || j.meta.rc !== "ok") throw new Error(`UniFi refused ${path.split("/").slice(0, 2).join("/")}: ${(j.meta && j.meta.msg) || "HTTP " + r.status}`);
    return j.data;
  };
  const ids = t => String(t || "").split(",").filter(Boolean).flatMap(r => {
    const [a, b] = r.split("-").map(Number);
    return Array.from({ length: (b || a) - a + 1 }, (_, i) => a + i);
  });
  const mine = d => (d.sys_stats || {}).ios_import;
  const wait = ms => new Promise(r => setTimeout(r, ms));

  // UniFi's words for one group of ports
  const port = (g, idx, net, all, name) => {
    const o = { port_idx: idx, setting_preference: "manual", op_mode: "switch", name: name || `Port ${idx}` };
    const tagged = "tagged" in g ? ids(g.tagged).filter(v => v !== g.native && net[v]) : g.voice ? [g.voice] : [];
    const wide = "tagged" in g && all.every(v => v === g.native || tagged.includes(v));
    // a trunk whose untagged VLAN may not pass has none in UniFi's words
    const dry = "tagged" in g && !ids(g.tagged).includes(g.native);
    o.native_networkconf_id = dry ? "" : net[g.native];
    if (wide && !dry) Object.assign(o, { forward: "all", tagged_vlan_mgmt: "auto" });
    else if (!tagged.length) Object.assign(o, { forward: "native", tagged_vlan_mgmt: "block_all" });
    else Object.assign(o, { forward: "customize", tagged_vlan_mgmt: "custom", excluded_networkconf_ids: all.filter(v => !tagged.includes(v) && (dry || v !== g.native)).map(v => net[v]) });
    if (g.voice) o.voice_networkconf_id = net[g.voice];
    if (g.off) Object.assign(o, { forward: "disabled", native_networkconf_id: "", tagged_vlan_mgmt: "block_all" });
    if (g.nostp) o.stp_port_mode = false;
    else { o.stp_port_mode = true; o.stp_edge_state = g.edge ? "enabled" : "disabled"; o.stp_bpdu_guard_enabled = !!g.guard; }
    o.isolation = !!g.isolated;
    o.lldpmed_enabled = !g.nomed;
    if (g.nopoe) o.poe_mode = "off";
    if (g.speed) Object.assign(o, { autoneg: false, speed: g.speed, full_duplex: !!g.full });
    if (g.storm) {
      const f = g.storm === "level" ? "level" : "rate";
      o.stormctrl_type = f;
      for (const [k, v] of [["bcast", g.bcast], ["mcast", g.mcast]]) if (v !== undefined) { o[`stormctrl_${k}_enabled`] = true; o[`stormctrl_${k}_${f}`] = v; }
    }
    if (g.limit) Object.assign(o, { egress_rate_limit_kbps_enabled: true, egress_rate_limit_kbps: g.limit });
    if (g.macs) Object.assign(o, { port_security_enabled: true, port_security_mac_address: g.macs });
    return o;
  };

  const take = async d => {
    const c = mine(d), title = d.name || c.host;
    const isLan = n => ["corporate", "guest", "vlan-only"].includes(n.purpose);
    let nets = (await call("rest/networkconf")).filter(isLan);
    const vlan = n => (n.vlan_enabled && n.vlan ? Number(n.vlan) : 1);
    const fresh = Object.keys(c.vlans).map(Number).filter(v => v !== 1 && !nets.some(n => vlan(n) === v));
    const label = v => { const n = c.vlans[v]; return !n || /^VLAN0*\d+$/.test(n) ? `VLAN ${v}` : n; };
    const count = c.groups.reduce((n, g) => n + ids(g.ports).length, 0);
    if (!confirm(`${title}: take over the settings of this switch in UniFi?\n\n` +
      (fresh.length ? `New networks (VLAN only): ${fresh.map(v => `${label(v)} (${v})`).join(", ")}\n` : "No new networks are needed.\n") +
      `Ports: ${count}. Settings that you made in UniFi for ports of this switch are replaced.\n\nNothing changes on the switch itself.`)) return say(`${title}: nothing was changed.`);
    for (const v of fresh) {
      const name = nets.some(n => n.name === label(v)) ? `${label(v)} (${v})` : label(v);
      nets = nets.concat(await call("rest/networkconf", { name, purpose: "vlan-only", vlan_enabled: true, vlan: v, enabled: true }));
      say(`Network made: ${name}`);
    }
    const net = {};
    for (const n of nets) if (n.enabled !== false && !(vlan(n) in net)) net[vlan(n)] = n._id;

    // spanning tree, DHCP snooping and the like: this switch gets its own, the others keep those of the site
    const [all] = (await call("rest/setting")).filter(s => s.key === "global_switch");
    if (all && !(all.switch_exclusions || []).includes(d.mac))
      await call(`rest/setting/global_switch/${all._id}`, { ...all, switch_exclusions: [...(all.switch_exclusions || []), d.mac] }, "PUT");
    const [igmp] = (await call("rest/setting")).filter(s => s.key === "igmp_snooping");
    const watched = Object.keys(c.vlans).map(Number).filter(v => !ids(c.quiet).includes(v) && net[v]).map(v => net[v]);
    if (igmp && !igmp.enabled && watched.length)
      await call(`rest/setting/igmp_snooping/${igmp._id}`, { ...igmp, enabled: true, subscription_mode: "CUSTOM", switches: [d.mac], network_ids: watched, querier_mode: "OFF" }, "PUT");

    const ports = [], lags = {}, stays = [], every = Object.keys(net).map(Number);
    for (const g of c.groups) for (const i of ids(g.ports)) {
      if (g.routed) { stays.push(`port ${i} is a routed port and stays as it is on the switch`); continue; }
      if (g.off && (g.native !== 1 || "tagged" in g)) stays.push(`port ${i} is off; UniFi keeps no VLAN for such a port, so choose one again when you turn it on`);
      const o = port(g, i, net, every, c.names[i]);
      if (g.lag) (lags[g.lag] = lags[g.lag] || []).push(o);
      ports.push(o);
    }
    for (const m of Object.values(lags)) if (m.length > 1) {
      m.sort((a, b) => a.port_idx - b.port_idx);
      Object.assign(m[0], { op_mode: "aggregate", aggregate_members: m.map(o => o.port_idx) });
      for (const o of m.slice(1)) ports.splice(ports.indexOf(o), 1);
    }
    if (c.mirror) { const o = ports.find(x => x.port_idx === c.mirror[1]); if (o) Object.assign(o, { op_mode: "mirror", mirror_port_idx: c.mirror[0] }); }
    ports.sort((a, b) => a.port_idx - b.port_idx);
    const body = { name: c.host, port_overrides: ports, stp_priority: String(c.priority), jumboframe_enabled: !!c.jumbo, flowctrl_enabled: false };
    if (c.stp !== "mst") body.stp_version = c.stp === "pvst" ? "stp" : "rstp";
    await call(`rest/device/${d._id}`, body, "PUT");
    say(`${title}: ${count} ports are set in UniFi. The switch compares them with its own settings now; that takes up to six minutes...`);
    stays.forEach(t => say(`Note: ${t}`));

    for (let i = 0, last = ""; i < 50; i++) {
      await wait(10000);
      const now = mine((await call("stat/device")).find(x => x._id === d._id) || {}) || {};
      if (now.state === "on") return say(`${title}: done. UniFi has the same settings as the switch and manages it from now on.`);
      if (now.left && now.left !== last) say((last = now.left), true);
    }
    say(`${title}: not the same yet. Type on the switch: unifi plan`, true);
  };

  try {
    // UniFi shows the settings that a switch sends along only some reports after it came online, and this switch sends about one a minute
    let found = [], all = [];
    for (let i = 0; i < 60; i++) {
      all = (await call("stat/device")).filter(d => d.adopted && d.type === "usw");
      found = all.filter(mine);
      const busy = all.some(d => d.state !== 1);
      if (found.some(d => mine(d).groups || mine(d).state === "on") || !all.length || (i >= 36 && !busy)) break;
      if (i === 0) say("Waiting until the settings of the switch arrive in UniFi. Leave this page open: this goes on by itself (up to ten minutes)...");
      await wait(10000);
    }
    const todo = found.filter(d => mine(d).groups);
    if (!all.length) say("No switch is adopted here. Is this the right site?", true);
    else if (!found.length) say("The settings of the switch did not arrive. UniFi has: " +
      all.map(d => `${d.name || d.model}, ${d.model}, state ${d.state}, version ${d.version}, sys_stats: ${Object.keys(d.sys_stats || {}).join(" ") || "none"}`).join("; "), true);
    else if (!todo.length) say(`${found.map(d => d.name).join(", ")}: UniFi manages it already, or it has not reported its settings yet (wait five minutes).`);
    for (const d of todo) await take(d);
  } catch (e) { say(String(e.message || e), true); }
})();
