"""gateway <command>

    status        what the gateway half of this box is doing
    retry         try the settings from UniFi again that were refused or undone
    forget        after removing the gateway in UniFi: wait to be adopted again
    back          after taking over: back to the start settings (192.168.77.1)
    start-over    forget UniFi's settings too, and go back to the start settings

The controller, for both halves: unifi <address>, or unifi auto. The rest is on the web page of this box."""
import http.client
import json
import socket
import sys

import web


class Local(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(30)
        self.sock.connect(web.SOCKET)


def main(a):
    do = {"retry": "retry", "forget": "forget", "start-over": "over", "back": "back"}
    if len(a) != 1 or a[0] not in list(do) + ["status"]:
        sys.exit(__doc__)
    c = Local("gateway")
    try:
        if a[0] == "status":
            c.request("GET", "/state")
            s = json.load(c.getresponse())
            print("%-12s %s" % ("UniFi", s["contact"]))
            print("%-12s %s" % ("controller", s["controller"] or "looking for it"))
            print("%-12s %s" % ("internet", s["wan"]["ip"] or "no address"))
            for n in s["networks"]:
                print("%-12s VLAN %-5s %s" % (n["name"][:12], n["vlan"], n["ip"] or "no address here"))
            for k in ("error", "notes"):
                if s[k]:
                    print("%-12s %s" % (k, s[k]))
            return
        c.request("POST", "/do", json.dumps({"do": do[a[0]]}))
        r = json.load(c.getresponse())
        print(r.get("error") or "ok")
    except OSError as exc:
        sys.exit("the gateway service does not answer (%s); see: logread -e gateway" % exc)


if __name__ == "__main__":
    main(sys.argv[1:])
