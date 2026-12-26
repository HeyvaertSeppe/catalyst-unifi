"""The page of the 2960 without a switch: python3 tests/demo2960.py (MODEL=WS-C2960-24TC-L for another model), then open http://127.0.0.1:8881 (cisco / cisco).
LIMITS=more,eem: a web server that does not let a browser use "more", or start an applet; hang: that never answers to "more";
path: that does not find the pages of the agent.

IOS's web server, pretended: it serves flash:home.html and runs commands under /level/15/exec/-/. How the real one wraps the
output of a command is written from memory of older IOS, so the page counts on as little of it as it can."""
import base64
import hashlib
import html
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path[:0] = [HERE, os.path.join(ROOT, "agent")]
sys.dont_write_bytecode = True
import controller   # noqa: E402
import fake2960   # noqa: E402
import test_2960x   # noqa: E402

test_2960x.inform.encode, test_2960x.inform.decode = test_2960x.plain, test_2960x.unpack


class Demo:
    def __init__(self, port=0):
        self.ios, self.ctl, self.flash, self.asked = fake2960.Fake2960(model=os.environ.get("MODEL", "WS-C2960X-48FPS-L")), controller.Controller(), tempfile.mkdtemp(), []
        self.link, self.ios.flash = fake2960.serve(self.ios), self.flash
        text = open(ROOT + "/dist/2960x/install.tcl", encoding="ascii").read()
        self.page = re.search(r"(?s)set PAGE \{(.*?</html>\n)\}\n", text).group(1)
        self.put("unifi2960x.set", "apply=off\ninform=%s\nuplink=\nreset=0\nrestart=off\nupdate=%s\nstart=%s\n" % (self.ctl.url, os.environ.get("UPDATE", "off"), "eem" if self.ios.eem else "kron"))
        if not self.ios.eem:
            self.put("unifi2960x.on", "-\n")
        self.put("home.html", self.page)
        self.put("unifi2960x.try", "ok\n")
        shutil.copy(ROOT + "/dist/2960x/unifi2960x.tcl", self.flash)
        self.put("run.tcl", re.search(r"(?s)unifi2960x-run\.tcl w\]\n    puts \$f \{(.*?\n\})\}\n", text).group(1).replace("flash:", self.flash + "/"))
        demo = self
        self.limits, was = os.environ.get("LIMITS", "").split(","), self.ios.execute

        def execute(cmd):
            out = was(cmd)
            if cmd.startswith("event manager run unifi-web ") and self.ios.eem:         # the agent starts it itself
                threading.Thread(target=self.tcl, args=["web"] + cmd.split()[4:8], daemon=True).start()
            return out
        self.ios.execute = execute

        class H(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *a):
                pass

            def do_GET(self):
                ok = self.headers.get("Authorization") == "Basic " + base64.b64encode(b"cisco:cisco").decode()
                status, body = (200, demo.answer(unquote(self.path))) if ok else (401, "401 Unauthorized")
                if body is None:
                    status, body = 404, "404 Not Found"
                self.send_response(status)
                if status == 401:
                    self.send_header("WWW-Authenticate", 'Basic realm="level_15_access"')
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body.encode())))
                self.end_headers()
                self.wfile.write(body.encode())
        self.server = ThreadingHTTPServer(("127.0.0.1", port), H)
        self.url = "http://127.0.0.1:%d/" % self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def put(self, name, text):
        with open(os.path.join(self.flash, name), "w") as f:
            f.write(text)

    def tcl(self, *words, secs=4):
        return subprocess.run([test_2960x.TCLSH, HERE + "/shim2960.tcl", self.flash + ("/run.tcl" if words == ("run",) else "/unifi2960x.tcl"), str(self.link), self.flash] + list(words),
                              env=dict(os.environ, ROUND=str(secs)), capture_output=True, text=True)

    def answer(self, path):
        if path in ("/", "/home.html"):
            with open(self.flash + "/home.html") as f:
                return f.read()
        if "path" in self.limits and path.startswith("/unifi2960x"):
            return None
        if re.match(r"^/[\w.-]+\.html$", path):                  # "ip http path flash:"
            try:
                with open(self.flash + path) as f:
                    return f.read()
            except OSError:
                return None
        m = re.match(r"^/level/15/exec/-/(.*?)(/CR)?$", path)
        if not m:
            return None
        cmd = m.group(1).replace("/", " ")
        self.asked.append(cmd)
        f = cmd.split()
        if f[0] == "more" and "hang" in self.limits:
            time.sleep(300)
        if f[0] == "more" and "more" in self.limits or f[0] == "event" and "eem" in self.limits:
            out = "%s\n^\n%% Invalid input detected at '^' marker." % cmd
        elif f[:2] == ["more", "flash:" + f[-1].replace("flash:", "")]:
            try:
                with open(os.path.join(self.flash, os.path.basename(f[1][6:])), "rb") as raw:
                    out = more(raw.read())
            except OSError:
                out = "%%Error opening %s (No such file or directory)" % f[1]
        elif f[:4] == ["event", "manager", "run", "unifi-web"]:
            threading.Thread(target=self.tcl, args=["web"] + f[4:8], daemon=True).start()
            out = ""
        elif cmd == "write memory":
            out = "Building configuration...\n[OK]"
        else:
            try:
                out = self.ios.execute(cmd)
            except Exception as exc:
                out = "%% Invalid input detected: %s" % exc
        return ("<HTML><HEAD><TITLE>Switch %s</TITLE></HEAD>\n<BODY><H1>Switch</H1><PRE><HR>\n<FORM METHOD=POST ACTION=\"%s\"><DL>\n<DT>Command<DD>"
                "<INPUT NAME=command></DL></FORM><HR>\nCommand was:  %s\n\n%s\n\ncommand completed.\n</PRE></BODY></HTML>" % (path, path, html.escape(cmd), html.escape(out)))


def more(b):
    """As IOS shows a file: as numbers when there is anything but plain letters in it."""
    if not re.search(rb"[^\t\r\n -~]", b):
        return b.decode()
    rows = [b[i:i + 16] for i in range(0, len(b), 16)]
    return "".join("%08X: %-36s  %s\n" % (i * 16, " ".join(r[k:k + 4].hex().upper() for k in range(0, len(r), 4)), re.sub(rb"[^ -~]", b".", r).decode()) for i, r in enumerate(rows))


def release(version, news, folder=ROOT + "/dist/2960x/"):
    """What git would hold after a newer release: the present files under another number."""
    with open(folder + "unifi2960x.tcl") as f:
        a = re.sub(r"(?m)^set VERSION .*$", "set VERSION " + version, f.read()).encode()
    with open(folder + "home.html") as f:
        page = f.read().encode()
    line = "%s " + version + " 2026-12-25 %d - %s dist/2960x/%s | %s\n"
    return {"dist/2960x/unifi2960x.tcl": a, "dist/2960x/home.html": page, "dist/versions.txt": (
        line % ("catalyst-2960x", len(a), hashlib.md5(a).hexdigest(), "unifi2960x.tcl", news)
        + line % ("catalyst-2960x-page", len(page), hashlib.md5(page).hexdigest(), "home.html", "") + "end\n").encode()}


if __name__ == "__main__":
    d = Demo(int(os.environ.get("PORT", "8881")))
    if os.environ.get("RELEASE"):
        d.ios.files = release(os.environ["RELEASE"], os.environ.get("NEWS", "Better"))
    print(d.url, flush=True)
    d.ctl.adopt = os.environ.get("ADOPT", "1") == "1"
    d.ctl.push(controller.system_cfg(52, (1, 20, 30), "switch.port.1.name=Office\nswitch.port.7.pvid=20\nswitch.port.9.status=disabled"))
    while True:
        r = d.tcl("run", secs=int(os.environ.get("SECS", "10")))
        if r.stderr:
            print(r.stderr[:400], flush=True)
        time.sleep(1)
