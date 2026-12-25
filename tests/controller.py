"""A pretend UniFi controller: answers informs as docs/protocol.md of dragoman describes (pending 404, adoption over
inform, config repeated until its cfgversion comes back). Used by the tests and the demo."""
import json
import threading
import time

import inform

try:
    from BaseHTTPServer import BaseHTTPRequestHandler, HTTPServer
except ImportError:
    from http.server import BaseHTTPRequestHandler, HTTPServer

KEY = "6b2e1f0c9d8a7b6c5d4e3f2a1b0c9d8e"
MGMT = u"cfgversion=%s\nuse_aes_gcm=true\nmgmt_url=https://192.0.2.1:8443/manage\n"


def system_cfg(ports=52, vlans=(1,), extra=""):
    out = [u"# unifi", "users.1.password=$6$secret", "switch.stp.version=rstp", "switch.stp.priority=32768",
           "switch.stp.status=enabled", "switch.jumboframes=disabled", "switch.dhcp_snoop.status=disabled"]
    for i, v in enumerate(vlans, 1):
        out += ["switch.vlan.%d.id=%d" % (i, v), "switch.vlan.%d.mode=%s" % (i, "tagged" if i > 1 else "untagged"),
                "switch.vlan.%d.status=enabled" % i, "switch.vlan.%d.igmp_snooping=true" % i]
    for p in range(1, ports + 1):
        out += ["switch.port.%d.%s" % (p, s) for s in (
            "name=Port %d" % p, "opmode=switch", "stp.port_mode=enabled", "stp.edge=auto", "stp.bpdu_guard=disabled")]
        if p <= ports - 4:
            out.append("switch.port.%d.poe=auto" % p)
    changed = dict(l.split("=", 1) for l in extra.split("\n") if l)
    out = [l for l in out if l.split("=")[0] not in changed]
    return u"\n".join(out + ["%s=%s" % x for x in sorted(changed.items())]) + "\n"


class Controller(object):
    def __init__(self, mac=None):
        self.key, self.adopt, self.known, self.cfg, self.version = KEY, False, False, None, "v0"
        self.once, self.seen, self.clock, self.raw = [], [], int(time.time() * 1000), None
        self.uuid = "7907cc38-eaa6-4e0d-b528-f60772a90cab"
        c = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):       # /status, as 10.6.111 answers it
                body = json.dumps({"meta": {"rc": "ok", "up": True, "server_version": "10.6.111", "uuid": c.uuid}, "data": []}).encode("ascii")
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self):
                raw = self.rfile.read(int(self.headers["Content-Length"]))
                status, body = c.answer(raw)
                self.send_response(status)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
        self.server = HTTPServer(("127.0.0.1", 0), H)
        self.url = "http://127.0.0.1:%d/inform" % self.server.server_address[1]
        t = threading.Thread(target=self.server.serve_forever, args=(0.02,))
        t.daemon = True
        t.start()

    def push(self, cfg):
        self.cfg, self.version = cfg, "v%d" % (int(self.version[1:]) + 1)

    def answer(self, raw):
        key = self.key if self.known else inform.DEFAULT_KEY
        try:
            d = inform.decode(raw, key)
        except inform.InformError:
            try:
                d = inform.decode(raw, inform.DEFAULT_KEY)
            except inform.InformError:
                return 400, b""
            self.known, key = False, inform.DEFAULT_KEY
        self.seen.append(d)
        if self.raw:
            return 200, self.raw
        if not self.known:
            if not self.adopt:
                return 404, b""
            self.known = True
            return self.send(d, {"_type": "setparam", "mgmt_cfg": MGMT % "v0" + "authkey=%s\n" % self.key}, key)
        if self.once:
            return self.send(d, self.once.pop(0), key)
        if self.cfg and d["cfgversion"] != self.version:
            return self.send(d, {"_type": "setparam", "cfgversion": self.version, "blocked_sta": "", "mgmt_cfg": MGMT % self.version,
                                 "system_cfg": self.cfg}, key)
        return self.send(d, {"_type": "noop", "interval": 5}, key)

    def send(self, d, reply, key):
        self.clock += 1000
        reply = dict(reply, server_time_in_utc=str(self.clock))
        self.last = inform.encode(reply, d["mac"], key)
        return 200, self.last

    def close(self):
        self.server.shutdown()
        self.server.server_close()
