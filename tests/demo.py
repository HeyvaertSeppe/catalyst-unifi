"""The whole thing without a switch or a controller: python3 tests/demo.py, then open http://127.0.0.1:8880 (password: demo-demo).

A pretend 3650 with some traffic, a pretend controller that adopts it and sends settings, and the real agent between."""
import os
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(os.path.dirname(HERE), "agent")]
sys.dont_write_bytecode = True
import agent   # noqa: E402
import controller   # noqa: E402
import ios   # noqa: E402
import web   # noqa: E402
from fakeios import FakeIos   # noqa: E402

sw, ctl = FakeIos(), controller.Controller()
a = agent.Agent(ios.Ios(sw), tempfile.mkdtemp())
a.cfg.update(inform_url=ctl.url, web_password=agent.hash_password(u"demo-demo"), web_port=int(os.environ.get("PORT", "8880")),
             protected=["Gi1/0/48"], uplink="Te1/1/4")
if not web.start(a, "127.0.0.1"):
    sys.exit(1)


def adopt():
    time.sleep(float(os.environ.get("ADOPT_AFTER", "20")))
    ctl.push(controller.system_cfg(vlans=(1, 30), extra="switch.port.1.name=Office\nswitch.port.5.status=disabled"))
    ctl.adopt = True


t = threading.Thread(target=adopt)
t.daemon = True
t.start()
a.run()
