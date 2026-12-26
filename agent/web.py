"""The dashboard's web server. Plain HTTP, meant for the management network only (README, "Security").

Every call but the login needs a session cookie; every change also needs the X-Agent header, which another site's page
cannot add. Changes are checked here and queued; the agent's loop carries them out."""
import binascii
import json
import os
import re
import threading
import time

import agent as agent_mod
import ios
import update

try:
    from BaseHTTPServer import BaseHTTPRequestHandler, HTTPServer
    from SocketServer import ThreadingMixIn
except ImportError:
    from http.server import BaseHTTPRequestHandler, HTTPServer
    from socketserver import ThreadingMixIn

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = {"/": ("ui.html", "text/html"), "/ui.css": ("ui.css", "text/css"), "/ui.js": ("ui.js", "application/javascript"),
         "/backend.js": ("backend.js", "application/javascript")}
SESSION, MAX_BODY = 12 * 3600, 16384


class Server(ThreadingMixIn, HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def check_settings(data, a):
    """The settings in a request, checked; raises ValueError with words for the person."""
    out = {}
    known = a.ports or None
    for k, v in data.items():
        if k in ("apply", "save", "allow_restart"):
            if not isinstance(v, bool):
                raise ValueError("%s must be on or off" % k)
        elif k == "inform_url":
            v = str(v).strip()
            problem = v and agent_mod.url_problem(v)
            if problem:
                raise ValueError("Inform URL %s" % problem)
        elif k == "report_ip":
            v = str(v).strip()
            if v and not agent_mod.is_ip(v):
                raise ValueError("The reported address must be an IPv4 address")
        elif k == "mac":
            v = ios.mac(v)
            if not v or int(v[:2], 16) & 1:
                raise ValueError("That is not a usable MAC address")
            if a.state["adopted"] and v != a.cfg["mac"]:
                raise ValueError("Reset the adoption first: UniFi knows this switch by its MAC address")
        elif k == "ports":
            v = str(v).replace(" ", "")
            if v and len(ios.expand_ports(v)) > 52:
                raise ValueError("UniFi draws at most 52 ports")
        elif k == "uplink":
            v = str(v)
            if v and known and v not in known:
                raise ValueError("The uplink is not one of the ports")
        elif k == "protected":
            if not isinstance(v, list) or any(known and p not in known for p in v):
                raise ValueError("A protected port is not one of the ports")
            v = sorted(set(str(p) for p in v))
        else:
            raise ValueError("Unknown setting %s" % k)
        out[k] = v
    return out


def handler(a):
    sessions, failures, lock = {}, [], threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        server_version, sys_version, timeout = "agent", "", 20

        def log_message(self, *args):
            pass

        def reply(self, status, body, kind="application/json", extra=()):
            if not isinstance(body, bytes):
                body = json.dumps(body).encode("utf-8")
            self.send_response(status)
            for k, v in (("Content-Type", kind + "; charset=utf-8"), ("Content-Length", str(len(body))),
                         ("Cache-Control", "no-store"), ("X-Content-Type-Options", "nosniff"), ("X-Frame-Options", "DENY"),
                         ("Referrer-Policy", "no-referrer"),
                         ("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
                          "img-src 'self' data:; form-action 'none'; base-uri 'none'; frame-ancestors 'none'")) + tuple(extra):
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(body)

        def session(self):
            m = re.search(r"(?:^|;\s*)agent=([0-9a-f]{48})", self.headers.get("Cookie") or "")
            with lock:
                for k in [k for k, t in sessions.items() if t < time.time()]:
                    del sessions[k]
                return m.group(1) if m and m.group(1) in sessions else None

        def do_GET(self):
            path = self.path.split("?")[0]
            if path in FILES:
                with open(os.path.join(HERE, FILES[path][0]), "rb") as fh:
                    return self.reply(200, fh.read(), FILES[path][1])
            if path != "/api/status":
                return self.reply(404, {"error": "not found"})
            if not self.session():
                return self.reply(401, {"error": "sign in", "no_password": not a.cfg["web_password"]})
            return self.reply(200, a.status())

        def do_POST(self):
            if self.headers.get("X-Agent") != "1":
                return self.reply(403, {"error": "missing header"})
            try:
                size = int(self.headers.get("Content-Length") or 0)
                if not 0 <= size <= MAX_BODY:
                    return self.reply(413, {"error": "too large"})
                data = json.loads(self.rfile.read(size).decode("utf-8") or "{}")
                if not isinstance(data, dict):
                    raise ValueError
            except (ValueError, TypeError):
                return self.reply(400, {"error": "not JSON"})
            if self.path == "/api/login":
                return self.login(data)
            token = self.session()
            if not token:
                return self.reply(401, {"error": "sign in"})
            try:
                return self.reply(200, self.act(data, token))
            except (ValueError, TypeError) as exc:
                return self.reply(400, {"error": str(exc)})

        def login(self, data):
            with lock:   # one at a time, at most ten wrong ones in five minutes for everybody together
                now = time.time()
                failures[:] = [t for t in failures if now - t < 300]
                if len(failures) >= 10:
                    return self.reply(429, {"error": "Too many wrong passwords. Wait five minutes."})
                if not agent_mod.check_password(u"%s" % data.get("password", ""), a.cfg["web_password"]):
                    failures.append(now)
                    return self.reply(401, {"error": "Wrong password"})
                token = binascii.hexlify(os.urandom(24)).decode("ascii")
                sessions[token] = now + SESSION
            self.reply(200, {"ok": True}, extra=(("Set-Cookie", "agent=%s; HttpOnly; SameSite=Strict; Path=/" % token),))

        def act(self, data, token):
            if self.path == "/api/logout":
                with lock:
                    sessions.pop(token, None)
            elif self.path == "/api/settings":
                a.queue("settings", check_settings(data, a))
            elif self.path == "/api/password":
                new = u"%s" % data.get("new", "")
                if not agent_mod.check_password(u"%s" % data.get("old", ""), a.cfg["web_password"]):
                    raise ValueError("The current password is wrong")
                if len(new) < 10:
                    raise ValueError("Use at least 10 characters")
                a.cfg["web_password"] = agent_mod.hash_password(new)
                a.save()
                with lock:
                    sessions.clear()
            elif self.path == "/api/port":
                if data.get("do") not in ("on", "off", "poeon", "poeoff", "cycle"):
                    raise ValueError("Unknown request")
                a.queue("port", int(data.get("port", 0)), data["do"])
            elif self.path == "/api/update":
                if data.get("do") == "mode" and data.get("mode") in update.MODES:
                    a.cfg["update"] = data["mode"]
                    a.save()
                    a.log("new versions: %s", data["mode"])
                elif data.get("do") not in ("look", "install"):
                    raise ValueError("Unknown request")
                elif a.cfg["update"] == "off":
                    raise ValueError(update.OFF[0].upper() + update.OFF[1:])
                elif not a.updater.start(data["do"]):
                    raise ValueError("It is busy with that already")
            elif self.path in ("/api/sync", "/api/reset", "/api/save", "/api/backup", "/api/reload"):
                a.queue(self.path[5:])
            else:
                raise ValueError("Unknown request")
            return {"ok": True}
    return Handler


def start(a, host="0.0.0.0"):
    """Serve in the background. A port that cannot be opened is logged, never fatal: UniFi must keep working."""
    try:
        server = Server((host, a.cfg["web_port"]), handler(a))
    except (IOError, OSError) as exc:
        a.log("page not started on port %s: %s", a.cfg["web_port"], exc)
        return None
    t = threading.Thread(target=server.serve_forever, args=(0.1,))
    t.daemon = True
    t.start()
    a.log("page on port %d%s", server.server_address[1],
          "" if a.cfg["web_password"] else "; set its password first (ctl.py password)")
    return server
