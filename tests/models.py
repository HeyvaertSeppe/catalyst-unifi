"""Every Catalyst 2960 and 3650, for the tests and for MODELS.md: its ports as IOS lists them, the ports with PoE, the PoE budget, and what
UniFi should see. From Cisco's data sheets; how IOS names the two sides of an SFP+ slot on a 2960-X is from reports of owners, and
how the older ones call their ports is from Cisco's configuration guides."""
import re

PRO48P, PRO48 = ("US48PRO", "USW-Pro-48-PoE", 0xEB67, 52), ("US48PRO2", "USW-Pro-48", 0xEB68, 52)
PRO24P, PRO24 = ("US24PRO", "USW-Pro-24-PoE", 0xEB36, 26), ("US24PRO2", "USW-Pro-24", 0xEB37, 26)
MAX16P, MAX16, PRO8P = ("USPM16P", "USW-Pro-Max-16-PoE", 0xED70, 18), ("USPM16", "USW-Pro-Max-16", 0xED71, 18), ("USLP8P", "USW-Pro-8-PoE", 0xED5A, 10)
HD24P, HD24 = ("USPH24P", "USW-Pro-HD-24-PoE", 0xED72, 28), ("USPH24", "USW-Pro-HD-24", 0xED73, 28)

# model: (PoE budget, uplinks)
X = {"48FPD-L": (740, "T2"), "48LPD-L": (370, "T2"), "24PD-L": (370, "T2"), "48TD-L": (0, "T2"), "24TD-L": (0, "T2"),
     "48FPS-L": (740, "S4"), "48LPS-L": (370, "S4"), "24PS-L": (370, "S4"), "24PSQ-L": (110, "Q"), "48TS-L": (0, "S4"),
     "24TS-L": (0, "S4"), "48TS-LL": (0, "S2"), "24TS-LL": (0, "S2")}
XR = {"48FPD-I": (740, "T2"), "48LPD-I": (370, "T2"), "24PD-I": (370, "T2"), "48TD-I": (0, "T2"), "24TD-I": (0, "T2"),
      "48FPS-I": (740, "S4"), "48LPS-I": (370, "S4"), "24PS-I": (370, "S4"), "48TS-I": (0, "S4"), "24TS-I": (0, "S4")}
C3650 = {"24TS": (0, "G4"), "48TS": (0, "G4"), "24PS": (390, "G4"), "48PS": (390, "G4"), "48FS": (775, "G4"),
         "24TD": (0, "G2T2"), "48TD": (0, "G2T2"), "24PD": (390, "G2T2"), "24PDM": (390, "G2T2"), "48PD": (390, "G2T2"), "48FD": (775, "G2T2"),
         "48TQ": (0, "T4"), "48PQ": (390, "T4"), "48FQ": (775, "T4"), "48FQM": (775, "T4"), "8X24PD": (435, "T2"), "8X24UQ": (820, "T4"),
         "12X48FD": (660, "T2"), "12X48UQ": (660, "T4"), "12X48UR": (660, "T8"), "12X48UZ": (660, "F2")}
G, T, F, H = "GigabitEthernet", "TenGigabitEthernet", "FortyGigabitEthernet", "FastEthernet"
# The older ones. Uplinks: C a socket, D a socket and a slot for one port (it uses one of the two), S a slot for 1 Gbps, T for 10
OLD = {     # the family as Cisco calls it: (how the ports are called, {model: (PoE budget, uplinks[, ports with PoE when not all])})
    "2960": ("fa", {"-8TC-L": (0, "D"), "-8TC-S": (0, "D"), "PD-8TT-L": (0, "C"), "-24-S": (0, ""), "-24TC-L": (0, "DD"), "-24TC-S": (0, "DD"),
                    "-24TT-L": (0, "CC"), "-24LT-L": (124, "CC", 8), "-24LC-S": (123, "DD", 8), "-24PC-L": (370, "DD"), "-24PC-S": (370, "DD"),
                    "-48TC-L": (0, "DD"), "-48TC-S": (0, "DD"), "-48TT-L": (0, "CC"), "-48TT-S": (0, "CC"), "-48PST-L": (370, "CCSS"), "-48PST-S": (370, "CCSS")}),
    "2960G": ("gi", {"G-8TC-L": (0, ""), "G-24TC-L": (0, ""), "G-48TC-L": (0, "")}),
    "2960-Plus": ("fa", {"+24TC-L": (0, "DD"), "+24TC-S": (0, "DD"), "+24LC-L": (123, "DD", 8), "+24LC-S": (123, "DD", 8), "+24PC-L": (370, "DD"), "+24PC-S": (370, "DD"),
                         "+48TC-L": (0, "DD"), "+48TC-S": (0, "DD"), "+48PST-L": (370, "CCSS"), "+48PST-S": (370, "CCSS")}),
    "2960-S": ("gi1", {"S-48FPD-L": (740, "TT"), "S-48LPD-L": (370, "TT"), "S-24PD-L": (370, "TT"), "S-48TD-L": (0, "TT"), "S-24TD-L": (0, "TT"), "S-48FPS-L": (740, "SSSS"),
                       "S-48LPS-L": (370, "SSSS"), "S-24PS-L": (370, "SSSS"), "S-48TS-L": (0, "SSSS"), "S-24TS-L": (0, "SSSS"), "S-48TS-S": (0, "SS"), "S-24TS-S": (0, "SS")}),
    "2960-SF": ("fa1", {"S-F48FPS-L": (740, "SSSS"), "S-F48LPS-L": (370, "SSSS"), "S-F24PS-L": (370, "SS"), "S-F48TS-L": (0, "SSSS"), "S-F24TS-L": (0, "SS"),
                        "S-F48TS-S": (0, "SS"), "S-F24TS-S": (0, "SS")}),
    "2960-C": ("fa", {"C-8TC-L": (0, "DD"), "C-8TC-S": (0, "DD"), "C-8PC-L": (124, "DD"), "C-12PC-L": (124, "DD"), "CPD-8TT-L": (0, "CC"), "CPD-8PT-L": (22, "CC")}),
    "2960-CG": ("gi", {"CG-8TC-L": (0, "DD")}),
    "2960-CX": ("gi", {"CX-8TC-L": (0, "CCSS"), "CX-8PC-L": (124, "CCSS")}),
    "2960-L": ("gi", {"L-8TS-LL": (0, "SS"), "L-8PS-LL": (67, "SS"), "L-16TS-LL": (0, "SS"), "L-16PS-LL": (120, "SS"), "L-24TS-LL": (0, "SSSS"), "L-24PS-LL": (195, "SSSS"),
                      "L-48TS-LL": (0, "SSSS"), "L-48PS-LL": (370, "SSSS"), "L-24TQ-LL": (0, "TTTT"), "L-24PQ-LL": (195, "TTTT"), "L-48TQ-LL": (0, "TTTT"), "L-48PQ-LL": (370, "TTTT"),
                      "L-SM-8TS": (0, "SS"), "L-SM-8PS": (67, "SS"), "L-SM-16TS": (0, "SS"), "L-SM-16PS": (120, "SS"), "L-SM-24TS": (0, "SSSS"), "L-SM-24PS": (195, "SSSS"),
                      "L-SM-48TS": (0, "SSSS"), "L-SM-48PS": (370, "SSSS"), "L-SM-24TQ": (0, "TTTT"), "L-SM-24PQ": (195, "TTTT"), "L-SM-48TQ": (0, "TTTT"), "L-SM-48PQ": (370, "TTTT")})}


def _shown(front, uplinks, poe):
    if front > 24:
        return PRO48P if poe else PRO48
    if front > 16:
        return (PRO24P if poe else PRO24) if uplinks <= 2 else (HD24P if poe else HD24)
    return PRO8P if front + uplinks <= 10 else MAX16P if poe else MAX16


def _old(model, family, how, budget, up, poe=0):
    front, at = int(re.search(r"[-+](?:SM-)?F?(\d+)", model).group(1)), "1/0/" if how[-1] == "1" else "0/"
    ports = ["%s%s%d" % (H if how[:2] == "fa" else G, at, n) for n in range(1, front + 1)]
    ups = ["%s%s%d" % ((T, at, n) if k == "T" else (G, at, n if how[:2] == "fa" else front + n)) for n, k in enumerate(up, 1)]
    copper = [p for p, k in zip(ups, up) if k in "CD"]
    return {"model": model, "kind": "2960x", "family": family, "front": front, "ports": ports + ups, "poe": ports[:poe or front] if budget else [], "budget": budget,
            "copper": copper, "dual": up.count("D"), "shown": _shown(front, len(up), budget), "slots": [short(p) for p in ups if p not in copper]}


def short(p):
    return p[:2] + re.sub("^[A-Za-z]+", "", p)


def _slots(*kinds):
    return ["%s1/1/%d" % (k, n) for n, k in enumerate(kinds, 1)]


def _x(model, budget, up):
    front = 48 if "-48" in model else 24
    ports = ["%s1/0/%d" % (G, n) for n in range(1, front + 1 + {"T2": 2, "S4": 4, "Q": 4, "S2": 2}[up])]
    if up == "T2":      # an SFP+ slot goes by two names: the Gi one with a module of 1 Gbps in it, the Te one with 10
        ports += [T + "1/0/1", T + "1/0/2"]
    poe = ports[:8 if up == "Q" else front] if budget else []
    cages = 2 if up in ("T2", "S2") else 4
    copper = ports[front:front + 2] if up == "Q" else []
    shown = {(48, True): PRO48P, (48, False): PRO48}.get((front, bool(budget))) or \
        ((PRO24P if budget else PRO24) if cages == 2 else (HD24P if budget else HD24))
    return {"model": model, "kind": "2960x", "front": front, "ports": ports, "poe": poe, "budget": budget, "copper": copper, "shown": shown,
            "slots": ["Te1/0/1", "Te1/0/2"] if up == "T2" else ["Gi1/0/%d" % n for n in range(front + 1 + len(copper), front + 1 + cages)]}


def _3650(model, budget, up):
    front, fast = (48 if "48" in model else 24), {"8": 8, "1": 12}.get(model[9]) if "X" in model else 0
    ports = ["%s1/0/%d" % (T if n > front - (fast or 0) else G, n) for n in range(1, front + 1)]
    slots = _slots(*{"G4": [G] * 4, "G2T2": [G, G, T, T], "T4": [T] * 4, "T2": [T] * 2, "T8": [T] * 8, "F2": [F] * 2}[up])
    shown = {(48, True): PRO48P, (48, False): PRO48}.get((front, bool(budget))) or \
        ((PRO24P if budget else PRO24) if len(slots) == 2 else (HD24P if budget else HD24))
    return {"model": model, "kind": "3650", "front": front, "ports": ports + slots, "poe": ports if budget else [], "budget": budget, "copper": [],
            "fast": fast or 0, "shown": shown, "slots": [s.replace(T, "Te").replace(F, "Fo").replace(G, "Gi") for s in slots][:52 - front]}


ALL = dict([("WS-C2960" + k, _old("WS-C2960" + k, f, how, *v)) for f, (how, ms) in OLD.items() for k, v in ms.items()] + [("WS-C2960X-" + k, _x("WS-C2960X-" + k, *v)) for k, v in X.items()] + [("WS-C2960XR-" + k, _x("WS-C2960XR-" + k, *v)) for k, v in XR.items()]
           + [("WS-C3650-" + k, _3650("WS-C3650-" + k, *v)) for k, v in C3650.items()])


# --- MODELS.md:  python3 tests/models.py > MODELS.md ---
SHEET = "https://www.cisco.com/c/en/us/products/collateral/switches/"
FAMILIES = [  # title, the models, how they are started, what else there is to say, source
    ("Catalyst 2960-X", r"WS-C2960X-", "EEM", "`WS-C2960X-48LPS-L` is the one that was **tested on a real switch**. The others are the same switch with other ports.",
     SHEET + "catalyst-2960-x-series-switches/datasheet_c78-728232.html"),
    ("Catalyst 2960-XR", r"WS-C2960XR-", "EEM", "Can route without a change (IP Lite).", SHEET + "catalyst-2960-x-series-switches/datasheet_c78-728232.html"),
    ("Catalyst 2960", r"WS-C2960(-|PD)", "kron", "", SHEET + "catalyst-2960-series-switches/product_data_sheet0900aecd806b0bd8.html"),
    ("Catalyst 2960G", r"WS-C2960G-", "kron", "Four of the ports of a 24TC and 48TC can also be used through a slot; they are ordinary ports in UniFi.",
     "https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960/hardware/installation/guide/2960_hg/higover.html"),
    ("Catalyst 2960-Plus", r"WS-C2960\+", "kron", "", SHEET + "catalyst-2960-plus-series-switches/data_sheet_c78-728003.html"),
    ("Catalyst 2960-S", r"WS-C2960S-\d", "kron", "", SHEET + "catalyst-2960-s-series-switches/data_sheet_c78-726680.html"),
    ("Catalyst 2960-SF", r"WS-C2960S-F", "kron", "", SHEET + "catalyst-2960-s-series-switches/data_sheet_c78-726680.html"),
    ("Catalyst 2960-C and 2960-CG", r"WS-C2960C(-|PD|G)", "kron", "", SHEET + "catalyst-2960-c-series-switches/data_sheet_c78-639705.html"),
    ("Catalyst 2960-CX", r"WS-C2960CX-", "kron or EEM", "", SHEET + "catalyst-3560-cx-series-switches/datasheet-c78-733229.html"),
    ("Catalyst 2960-L", r"WS-C2960L-", "kron or EEM", "The *SM* ones are the smart-managed versions; whether their IOS lets you in to run a script is not known.",
     SHEET + "catalyst-2960-l-series-switches/datasheet-c78-737665.html"),
    ("Catalyst 3650", r"WS-C3650-", "", "The names may end in `-L`, `-S` or `-E` (the licence); that makes no difference here.", SHEET + "catalyst-3650-series-switches/data_sheet-c78-729449.html")]


def _uplinks(w):
    n = len(w["copper"]) - w.get("dual", 0)
    kinds = [(w.get("dual", 0), "socket or SFP"), (n, "socket"), (sum(s[:2] == "Gi" for s in w["slots"]), "SFP"), (sum(s[:2] == "Te" for s in w["slots"]), "SFP+"), (sum(s[:2] == "Fo" for s in w["slots"]), "QSFP+ (40 Gbps)")]
    hidden = len(w["ports"]) - w["front"] - len(w["slots"]) if w["kind"] == "3650" else 0
    return ", ".join("%d %s%s" % (k + hidden, name, ", %d of them shown" % k if hidden else "") for k, name in kinds if k) or "none"


def _row(w):
    speed = "100 Mbps" if w["ports"][0][:2] == "Fa" else "1 Gbps"
    fast = " (%d of them up to 10 Gbps)" % w["fast"] if w.get("fast") else ""
    poe = "-" if not w["poe"] else "%d W%s" % (w["budget"], "" if len(w["poe"]) >= w["front"] else ", ports 1 to %d" % len(w["poe"]))
    return "%d x %s%s | %s | %s | %s" % (w["front"], speed, fast, poe, _uplinks(w), w["shown"][1])


def page():
    out = ["# Every switch that `install.tcl` knows", "",
           "*Made by `tests/models.py`, the table that the tests use too. The guides: [2960](2960x/README.md), [3650](3650/README.md).*", "",
           "`install.tcl` reads the model from `show version`, says what it found, and installs the version for it. Download it, with all it needs, for a 2960 as [`catalyst-2960.zip`](https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/catalyst-2960.zip), for a 3650 as [`catalyst-3650.zip`](https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/catalyst-3650.zip).",
           "How many ports there are, which have PoE and which are slots, the agent then asks IOS itself, so a model that is missing here will mostly do as well.", "",
           "> **What was tested.** On a **real** switch: only the **WS-C2960X-48LPS-L**. **All others were not tested on real hardware**: each of these %d models was tried as a" % len(ALL),
           "> *simulated* switch, and fifteen of them also with a real UniFi Network 10.6. Cisco's data sheets say what ports they have; how IOS names them on the older 2960s is what we",
           "> expect. Have you tried one? An issue with the model, the version of IOS and `unifi status` helps everybody.", "",
           "UniFi knows no Cisco switches, so each one gets the UniFi model with the closest number of ports, and with or without PoE. Where that has more ports than yours, UniFi only shows those that are there.",
           "A switch that you adopted with an older version keeps the model it had; to get the new one, forget it in UniFi and adopt it again.", ""]
    for title, rx, start, says, source in FAMILIES:
        rows = {}
        for m, w in ALL.items():
            if re.match(rx, m):
                rows.setdefault(_row(w), []).append(m)
        out += ["## " + title, ""]
        if says:
            out += [says, ""]
        out += ["| Model | Ports | PoE | Uplinks | In UniFi it is a |", "| --- | --- | --- | --- | --- |"]
        out += ["| %s | %s |" % (", ".join("`%s`" % m for m in ms) + (" (one of these was tested)" if len(ms) > 1 and "WS-C2960X-48LPS-L" in ms else ""), r) for r, ms in rows.items()]
        out += ["", "%sSource: [Cisco](%s)." % ("Started by %s. " % start if start else "", source), ""]
    lan = "https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst"
    out += ["## The fronts", "",
            "The page of the switch shows the front of your own model, with the ports, slots, consoles and lights where they are on the real one. These are some of the older ones:", "",
            "![Fronts of the Catalyst 2960, drawn for this project](docs/fronts.svg)", "",
            "All of them were drawn for this project; no picture of Cisco is used. The older ones were compared with the figures and photos in Cisco's guides, not with real switches:",
            "[2960, 2960G and Plus](%s2960/hardware/installation/guide/2960_hg/higover.html), [2960-S and SF](%s2960/hardware/installation/guide_stack/2960SHIG/HIGOVERV.pdf)," % (lan, lan),
            "[2960-C](%s2960c_3560c/hardware/installation/guide/2960c_3560c_hig/higoverview.pdf), [2960-CX](%s2960cx_3650cx/hardware/installation/guide/b_2960cx-3560cx_hig.pdf)," % (lan, lan),
            "[2960-L with 24 or 48 ports](%s2960l/hardware/installation/guide/b_c2960l_24_48_hig.pdf) and [with 8 or 16](%s2960l/hardware/installation/guide/b_c2960l_8_16_hig/b_2960_L_hig_chapter_01.html)." % (lan, lan),
            "Is something different on yours? A photo in an issue helps.", ""]
    out += ["## Good to know", "",
            "- **Names that end in `-S` or `-LL`** (and *SM*) have Cisco's LAN Lite: fewer VLANs and functions, and no routing between VLANs. What IOS refuses is said in `unifi status` and on the page.",
            "- **A slot for 10 Gbps on a 2960-X, XR or S has two names** in IOS, one for a module of 1 Gbps and one for 10. It is one port in UniFi, with the name of the module that is in it.",
            "- **Socket or SFP**: one port with two connections, of which the switch uses one. UniFi shows it as what is in use.",
            "- **UniFi shows at most 52 ports.** Of the eight slots of a `WS-C3650-12X48UR` that is the first four; the setting `ports` of the 3650 chooses others.",
            "- **The ports for 100 Mbps** are shown as such. A speed of 1000 that you set for one in UniFi is not typed.",
            "- **Stacks**: only the first switch is shown."]
    return "\n".join(out)


if __name__ == "__main__":
    print(page())
