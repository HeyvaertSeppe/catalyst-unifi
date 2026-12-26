"""Runs before the network starts, on the first start and after an update: writes the files that the boot scripts load."""
import json
import logging
import os
import sys

import agent
import apply
import setup


def mac(dev):
    return agent.stats.read("/sys/class/net/%s/address" % dev)


def next_mac(m, n):
    return "%s%06x" % (m.replace(":", "")[:6], (int(m.replace(":", "")[6:], 16) + n) % 0x1000000)


def main():
    logging.basicConfig(level=logging.INFO)
    etc = os.path.dirname(agent.DIR)
    os.makedirs(etc, exist_ok=True)
    pj, old = os.path.join(etc, "ports.json"), {}
    try:
        with open(pj) as f:
            old = json.load(f)
    except (OSError, ValueError):
        pass
    with open(os.path.join(setup.HERE, "ports.json")) as f:
        p = json.load(f)
    # The addresses that Linksys gave the box. Later the settings may put another one on a port, so they are written down now.
    wan, lan = mac("wan"), mac("lan1")
    p["macs"] = old.get("macs") or {"wan": wan or "02:00:00:00:00:10", "lan": lan if lan and lan != wan else ":".join(
        next_mac(wan or "02:00:00:00:00:10", 1)[i:i + 2] for i in range(0, 12, 2))}
    with open(pj, "w") as f:
        json.dump(p, f)
    a = agent.Agent()
    try:
        files, _, _ = apply.build(a.config(), a.ports)
    except ValueError as exc:
        print("gateway: stored settings unusable (%s), starting afresh" % exc)
        files, _, _ = apply.build(setup.config({}, a.ports), a.ports)
    system = apply.System()
    try:
        system.check(files)
    except Exception as exc:        # kernel modules may not be loaded this early; firewall.sh tries again
        print("gateway: rules not checked yet: %s" % exc)
    for path in set(system.snapshot()) - set(files):
        os.unlink(path)
    system.write(files)


if __name__ == "__main__":
    sys.exit(main())
