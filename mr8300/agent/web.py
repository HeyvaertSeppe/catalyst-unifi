"""What the web server of the access point half (uow -web) asks and tells this half, over a socket that only root can open:
GET /state gives what the page shows, POST /do what somebody pressed. Signing in is done there."""
import json
import logging
import os
import socketserver
import threading
from http.server import BaseHTTPRequestHandler

import takeover

SOCKET = os.environ.get("GATEWAY_SOCKET", "/var/run/gateway.sock")
LOG = logging.getLogger("gateway")


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True


def serve(agent, path=SOCKET):
    class Handler(BaseHTTPRequestHandler):
        def reply(self, code, obj):
            body = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path != "/state":
                return self.reply(404, {"error": "not here"})
            try:
                self.reply(200, agent.status())
            except Exception as exc:
                LOG.exception("the state for the page")
                self.reply(500, {"error": str(exc)})

        def do_POST(self):
            try:
                a = json.loads(self.rfile.read(min(int(self.headers.get("Content-Length") or 0), 65536)))
                self.reply(200, agent.do(a))
            except takeover.Refused as exc:
                self.reply(422, {"error": str(exc)})
            except (ValueError, KeyError, TypeError) as exc:
                LOG.warning("a button on the page: %s", exc)
                self.reply(422, {"error": "These settings are not understood: %s" % exc})

        def address_string(self):
            return "page"

        def log_message(self, *a):
            pass
    try:
        if os.path.exists(path):
            os.unlink(path)
        old = os.umask(0o177)
        try:
            srv = Server(path, Handler)
        finally:
            os.umask(old)
    except OSError as exc:
        LOG.warning("the page cannot ask this half: %s", exc)
        return None
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv
