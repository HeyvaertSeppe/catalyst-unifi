"""IOS-XE as seen from its own Guest Shell: the `cli` module Cisco ships there, and parsers for what it prints.

No login is stored anywhere: `cli` runs commands with the rights of the privilege-15 user (or EEM applet) that
started Guest Shell. Output formats are IOS-XE 16.x as on the Catalyst 3650/3850.
"""
import re
import threading

SHORT = {"GigabitEthernet": "Gi", "TenGigabitEthernet": "Te", "TwoGigabitEthernet": "Tw", "FiveGigabitEthernet": "Fi",
         "FortyGigabitEthernet": "Fo", "FastEthernet": "Fa", "Port-channel": "Po"}
PORT_RE = re.compile(r"^(Gi|Te|Tw|Fi|Fo)(\d+)/(\d+)/(\d+)$")


class IosError(Exception):
    pass


def short(name):
    """'GigabitEthernet1/0/1' -> 'Gi1/0/1' (already short names pass)."""
    m = re.match(r"^([A-Za-z\-]+)(\d.*)$", name or "")
    return SHORT.get(m.group(1), m.group(1)) + m.group(2) if m else name


def is_ip(text):
    m = re.match(r"^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$", str(text))
    return bool(m) and all(int(x) < 256 for x in m.groups())


def masked(text):
    """Text for the log and the dashboard, without a RADIUS key."""
    return re.sub(r"\bkey (?:\d )?\S+", "key ***", text)


def mac(text):
    h = re.sub(r"[^0-9a-f]", "", (text or "").lower())
    return ":".join(h[i:i + 2] for i in range(0, 12, 2)) if len(h) == 12 else None


class Ios(object):
    """show() and configure() on the switch. `cli` is injected by the tests and by demo mode."""

    def __init__(self, cli=None):
        if cli is None:
            import cli   # exists only inside Guest Shell
        self.cli, self.lock = cli, threading.RLock()

    def show(self, cmd):
        with self.lock:
            try:
                out = self.cli.execute(cmd)
            except Exception as exc:
                raise IosError("%s: %s" % (cmd, exc))
        out = out if isinstance(out, type(u"")) else (out or b"").decode("utf-8", "replace")
        if re.search(r"^\s*% ?(Invalid input|Incomplete command|Ambiguous)", out, re.M):
            raise IosError("%s: not supported by this IOS" % cmd)
        return out.replace("\r", "")

    def configure(self, lines):
        """Type config lines; returns the ones IOS complained about as text. The answer is only a hint for the log:
        whether a push worked is decided by reading the running config again (translate.py)."""
        for l in lines:
            if not re.match(r"^[\x20-\x7e]+$", l) or "?" in l:
                raise IosError("refused to type %r" % masked(l))
        lines = [str(l) for l in lines]
        with self.lock:
            try:
                results = self.cli.configure(lines)
            except Exception as exc:
                failed = getattr(exc, "failed", None)
                if failed is None:
                    raise IosError(masked("configure: %s" % exc))
                results = failed
        bad = []
        for r in results or []:
            if getattr(r, "success", True) is False:
                bad.append("%s: %s" % (getattr(r, "command", ""), " ".join(str(getattr(r, "output", "") or
                                                                              getattr(r, "notes", "")).split())))
        bad = [masked(b) for b in bad]
        return bad


# --- parsers ---------------------------------------------------------------------------------------------------
def port_key(name):
    m = PORT_RE.match(name)
    return (int(m.group(2)), int(m.group(3)), int(m.group(4)), name)


def parse_status_ports(text):
    """Port names listed by `show interfaces status`, front ports first, then the uplink module."""
    names = set(l.split()[0] for l in text.splitlines() if l.split() and PORT_RE.match(l.split()[0]))
    return sorted(names, key=port_key)


def slots(names):
    """{name: its other name} for an SFP+ slot that goes by two: Gi1/1/3 with a module of 1 Gbps in it, Te1/1/3 with one of 10."""
    out, by = {}, {}
    for n in names:
        k = port_key(n)
        if k[1]:
            by.setdefault(k[:3], []).append(n)
    for two in by.values():
        if len(two) == 2:
            out[two[0]], out[two[1]] = two[1], two[0]
    return out


def one_each(names, most):
    """(the ports as UniFi gets them, the two names of a slot, what does not fit). A slot starts under the name for 10 Gbps."""
    other = slots(names)
    names = [n for n in names if n not in other or not n.startswith("Gi")]
    return names[:most], other, names[most:]


def filled(row):
    """How sure it is that a module is in this slot, under this name."""
    media = (row or {}).get("media", "")
    return (2 if (row or {}).get("up") else 0) + (1 if media and not re.search(r"not present|no transceiver|unknown|no media", media, re.I) else 0)


def expand_ports(spec):
    out = []
    for part in spec.split(","):
        m = re.match(r"^(Gi|Te|Tw|Fi|Fo)(\d+/\d+/)(\d+)(?:-(\d+))?$", part.strip())
        if not m:
            raise ValueError("bad port list: %r" % part)
        a, b = int(m.group(3)), int(m.group(4) or m.group(3))
        if b < a or b > 64:
            raise ValueError("bad port range: %r" % part)
        out += ["%s%s%d" % (m.group(1), m.group(2), n) for n in range(a, b + 1)]
    if len(set(out)) != len(out):
        raise ValueError("a port is listed twice")
    return out


def _n(pattern, text, default=0):
    m = re.search(pattern, text)
    return int(m.group(1)) if m else default


def parse_interfaces(text):
    """`show interfaces` -> {short name: readings}."""
    out = {}
    for block in re.split(r"\n(?=\S)", text):   # not ^(?=\S): Python 2.7 never splits on an empty match
        m = re.match(r"^(\S+) is (administratively down|up|down), line protocol is (\w+)(?: \(([\w\-]+)\))?", block)
        if not m:
            continue
        sp = re.search(r"(Full|Half|Auto)-duplex, (?:a-)?(\d+)\s?(Mb|Gb)/s", block, re.I)
        speed = int(sp.group(2)) * (1000 if sp.group(3) == "Gb" else 1) if sp else 0
        up = m.group(2) == "up" and m.group(3) == "up"
        rx_bc = re.search(r"Received (\d+) broadcasts(?: \((\d+) (?:IP )?multicasts?\))?", block)
        tx_bc = re.search(r"Output (\d+) broadcasts(?: \((\d+) (?:IP )?multicasts?\))?", block)
        b_in, m_in = (int(rx_bc.group(1)), int(rx_bc.group(2) or 0)) if rx_bc else (0, 0)
        b_out, m_out = (int(tx_bc.group(1)), int(tx_bc.group(2) or 0)) if tx_bc else (0, 0)
        media = re.search(r"media type is (.+)", block)
        hw = re.search(r"address is ([0-9a-f.]{14})", block)
        ip = re.search(r"Internet address is (\S+)/(\d+)", block)
        out[short(m.group(1))] = {
            "up": up, "enable": m.group(2) != "administratively down", "state": m.group(4) or m.group(3),
            "speed": speed if up else 0, "full_duplex": bool(sp) and sp.group(1).lower() == "full",
            "mtu": _n(r"MTU (\d+)", block, 1500), "media": media.group(1).strip() if media else "",
            "mac": mac(hw.group(1)) if hw else None, "ip": ip.group(1) if ip else None, "bits": int(ip.group(2)) if ip else None,
            "flow_in": "input flow-control is on" in block, "flow_out": "output flow-control is on" in block,
            "rx_packets": _n(r"(\d+) packets input", block), "rx_bytes": _n(r"packets input, (\d+) bytes", block),
            "tx_packets": _n(r"(\d+) packets output", block), "tx_bytes": _n(r"packets output, (\d+) bytes", block),
            # IOS counts multicasts among the broadcasts; UniFi wants them apart.
            "rx_broadcast": max(0, b_in - m_in), "rx_multicast": m_in,
            "tx_broadcast": max(0, b_out - m_out), "tx_multicast": m_out,
            "rx_errors": _n(r"(\d+) input errors", block), "tx_errors": _n(r"(\d+) output errors", block),
            "rx_dropped": _n(r"Input queue: \d+/\d+/(\d+)/", block), "tx_dropped": _n(r"Total output drops: (\d+)", block),
        }
    return out


def parse_macs(text):
    """`show mac address-table dynamic` -> {short port: [(mac, vlan)]}."""
    out = {}
    for line in text.splitlines():
        m = re.match(r"^\*?\s*(\d+)\s+([0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4})\s+DYNAMIC\s+(\S+)", line, re.I)
        if m:
            out.setdefault(short(m.group(3)), []).append((mac(m.group(2)), int(m.group(1))))
    return out


def parse_arp(text):
    """`show ip arp vrf Mgmt-vrf` -> the MAC addresses in it."""
    return set(mac(m) for m in re.findall(r"(?m)^Internet\s+\S+\s+\S+\s+([0-9a-f.]{14})\s", text))


def parse_lldp(text):
    """`show lldp neighbors detail` -> [{port, chassis, port_id, port_descr, name}] for MAC-named neighbours."""
    out = []
    for block in re.split(r"(?m)^-{10,}\s*$", text):
        def field(label):
            m = re.search(r"(?m)^%s:[ \t]*(.*)$" % label, block)
            return m.group(1).strip() if m else ""
        chassis = mac(field("Chassis id"))
        if chassis and field("Local Intf"):
            name = field("System Name")
            out.append({"port": short(field("Local Intf")), "chassis": chassis, "port_id": field("Port id"),
                        "port_descr": field("Port Description"), "name": "" if "not advertised" in name else name})
    return out


def parse_poe(inline, police=""):
    """`show power inline` and `show power inline police` -> (budget W, {port: reading}).

    IOS's first table shows the power *set aside* for a device; the second one's last column is what the port
    measures. `measured` says which of the two `watts` is."""
    budget, ports, drawn = 0.0, {}, {}
    for line in police.splitlines():
        p = line.split()
        if len(p) >= 7 and PORT_RE.match(p[0]) and re.match(r"^\d+(\.\d+)?$", p[-1]):
            drawn[p[0]] = float(p[-1])
    for line in inline.splitlines():
        m = re.match(r"^\s*\d+\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)\s*$", line)
        if m:
            budget += float(m.group(1))
            continue
        m = re.match(r"^(\S+)\s+(auto|static|off|never|consumption)\s+(\S+)\s+(\d+(?:\.\d+)?)\s+(.*?)\s+(\S+)\s+"
                     r"(\d+(?:\.\d+)?)\s*$", line)
        if m and PORT_RE.match(m.group(1)):
            name, on = m.group(1), m.group(3) == "on"
            ports[name] = {"admin": m.group(2), "oper": m.group(3), "on": on, "device": m.group(5).strip(),
                           "class": m.group(6) if m.group(6).isdigit() else None, "max": float(m.group(7)),
                           "allocated": float(m.group(4)), "measured": on and drawn.get(name, 0) > 0,
                           "watts": (drawn.get(name) or float(m.group(4))) if on else 0.0}
    return budget, ports


STP = {"FWD": "forwarding", "LRN": "learning", "BLK": "discarding", "LIS": "discarding", "BKN": "discarding"}
ROLE = {"Root": "root", "Desg": "designated", "Altn": "alternate", "Back": "backup", "Mstr": "master"}


def parse_stp(text):
    """`show spanning-tree` -> {port: {state, role, cost, edge}}, the worst state of a port over its trees."""
    out, rank = {}, ["discarding", "learning", "forwarding"]
    for line in text.splitlines():
        m = re.match(r"^(\S+)\s+(Root|Desg|Altn|Back|Mstr)\s+(\w{3})\*?\s+(\d+)\s+\S+\s*(.*)$", line)
        if m and m.group(3) in STP:
            name, state = short(m.group(1)), STP[m.group(3)]
            if name not in out or rank.index(state) < rank.index(out[name]["state"]):
                out[name] = {"state": state, "role": ROLE[m.group(2)], "cost": int(m.group(4)), "edge": "Edge" in m.group(5)}
    return out


def parse_errdisabled(text):
    out = {}
    for line in text.splitlines():
        p = line.split()
        if p and PORT_RE.match(p[0]) and "err-disabled" in p[:-1]:
            out[p[0]] = p[p.index("err-disabled") + 1].lower()
    return out


def parse_channels(text):
    """`show etherchannel summary` -> {group: {port: flags}}."""
    out, group = {}, None
    for line in text.splitlines():
        m = re.match(r"^\s*(\d+)\s+Po\d+\(", line)
        if m:
            group = int(m.group(1))
            out[group] = {}
        elif not re.match(r"^\s+\S+\(\w+\)", line):
            group = None
        if group is not None:
            for name, flags in re.findall(r"(\S+)\((\w+)\)", line):
                if PORT_RE.match(name):
                    out[group][name] = flags
    return out


def parse_version(text):
    units = {"year": 31536000, "week": 604800, "day": 86400, "hour": 3600, "minute": 60}
    m = re.search(r"uptime is (.+)", text)
    up = sum(int(n) * units[u] for n, u in re.findall(r"(\d+) (year|week|day|hour|minute)", m.group(1))) if m else 0
    model = re.search(r"(?i)Model Number\s*:\s*(\S+)", text) or re.search(r"(?m)^cisco (WS-\S+)", text)
    serial = re.search(r"(?i)System Serial Number\s*:\s*(\S+)", text) or re.search(r"Processor board ID (\S+)", text)
    base = re.search(r"(?i)Base Ethernet MAC Address\s*:\s*(\S+)", text)
    ver = re.search(r"Version ([\w.()]+)", text)
    host = re.search(r"(?m)^(\S+) uptime is", text)
    return {"uptime": up, "model": model.group(1) if model else "", "serial": serial.group(1) if serial else "",
            "mac": mac(base.group(1)) if base else None, "version": ver.group(1) if ver else "",
            "hostname": host.group(1) if host else ""}


def parse_cpu(text):
    m = re.search(r"five minutes: (\d+)%", text)
    return int(m.group(1)) if m else None


def parse_memory(text):
    m = re.search(r"Processor\s+(?:Pool Total:\s*)?(?:[0-9A-F]{6,}\s+)?(\d+)\s+(?:Used:\s*)?(\d+)", text)
    return (int(m.group(1)), int(m.group(2))) if m else None


def parse_env(text):
    """`show env all` -> temperature (deg C, the hottest of inlet and outlet, else the first), fans, and alarms."""
    temps = [int(t) for t in re.findall(r"(?:Inlet|Outlet) Temperature Value\s*:\s*(\d+)", text)] or \
            [int(t) for t in re.findall(r"Temperature Value\s*:\s*(\d+)", text)][:1]
    states = re.findall(r"Temperature State\s*:\s*(\w+)", text)
    fans = re.findall(r"(?mi)^\s*\d+\s+\d+\s+\d+\s+(OK|NOT PRESENT|FAULTY|BAD)\b", text) or \
        re.findall(r"(?mi)^.*FAN.* is (OK|NOT PRESENT|FAULTY|BAD)\b", text)
    return {"temp": max(temps) if temps else None, "hot": "RED" in states, "fans": len([f for f in fans if f.upper() == "OK"]),
            "fan_fault": any(f.upper() in ("FAULTY", "BAD") for f in fans)}


def parse_sessions(text):
    """`show authentication sessions` -> {port: whether a host on it is let in}."""
    out = {}
    for line in text.splitlines():
        p = line.split()
        if len(p) >= 5 and PORT_RE.match(p[0]) and mac(p[1]):
            out[p[0]] = out.get(p[0], False) or p[4] == "Auth"
    return out


def parse_keepalive(text):
    """`show interfaces | include line protocol|Keepalive` -> {port: on or off}: the running config hides the default."""
    out, name = {}, None
    for line in text.splitlines():
        m = re.match(r"^(\S+) is .*line protocol is", line)
        if m:
            name = short(m.group(1))
        elif name and line.strip().startswith("Keepalive"):
            out[name] = line.strip().startswith("Keepalive set")
    return out


def parse_vlans(text):
    return set(int(m) for m in re.findall(r"(?m)^(\d+)\s+\S.*\s(?:active|suspended|act/\S+|sus/\S+)", text))


def sections(running):
    """The running config as {top line: [its indented lines]}, order kept in the returned list of top lines."""
    out, order, cur = {}, [], None
    for line in running.splitlines():
        if not line.strip() or line.startswith("!"):
            cur = None
        elif line[0] == " ":
            if cur is not None:
                out[cur].append(line.strip())
        else:
            cur = line.strip()
            out.setdefault(cur, [])
            order.append(cur)
    return out, order
