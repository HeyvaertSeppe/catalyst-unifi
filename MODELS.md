# Every switch that `install.tcl` knows

*Made by `tests/models.py`, the table that the tests use too. The guides: [2960](2960x/README.md), [3650](3650/README.md).*

`install.tcl` reads the model from `show version`, says what it found, and installs the version for it. Download it, with all it needs, for a 2960 as [`catalyst-2960.zip`](https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/catalyst-2960.zip), for a 3650 as [`catalyst-3650.zip`](https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/catalyst-3650.zip).
How many ports there are, which have PoE and which are slots, the agent then asks IOS itself, so a model that is missing here will mostly do as well.

> **What was tested.** On a **real** switch: only the **WS-C2960X-48LPS-L**. **All others were not tested on real hardware**: each of these 126 models was tried as a
> *simulated* switch, and fifteen of them also with a real UniFi Network 10.6. Cisco's data sheets say what ports they have; how IOS names them on the older 2960s is what we
> expect. Have you tried one? An issue with the model, the version of IOS and `unifi status` helps everybody.

UniFi knows no Cisco switches, so each one gets the UniFi model with the closest number of ports, and with or without PoE. Where that has more ports than yours, UniFi only shows those that are there.
A switch that you adopted with an older version keeps the model it had; to get the new one, forget it in UniFi and adopt it again.

## Catalyst 2960-X

`WS-C2960X-48LPS-L` is the one that was **tested on a real switch**. The others are the same switch with other ports.

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960X-48FPD-L` | 48 x 1 Gbps | 740 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C2960X-48LPD-L` | 48 x 1 Gbps | 370 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C2960X-24PD-L` | 24 x 1 Gbps | 370 W | 2 SFP+ | USW-Pro-24-PoE |
| `WS-C2960X-48TD-L` | 48 x 1 Gbps | - | 2 SFP+ | USW-Pro-48 |
| `WS-C2960X-24TD-L` | 24 x 1 Gbps | - | 2 SFP+ | USW-Pro-24 |
| `WS-C2960X-48FPS-L` | 48 x 1 Gbps | 740 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960X-48LPS-L` | 48 x 1 Gbps | 370 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960X-24PS-L` | 24 x 1 Gbps | 370 W | 4 SFP | USW-Pro-HD-24-PoE |
| `WS-C2960X-24PSQ-L` | 24 x 1 Gbps | 110 W, ports 1 to 8 | 2 socket, 2 SFP | USW-Pro-HD-24-PoE |
| `WS-C2960X-48TS-L` | 48 x 1 Gbps | - | 4 SFP | USW-Pro-48 |
| `WS-C2960X-24TS-L` | 24 x 1 Gbps | - | 4 SFP | USW-Pro-HD-24 |
| `WS-C2960X-48TS-LL` | 48 x 1 Gbps | - | 2 SFP | USW-Pro-48 |
| `WS-C2960X-24TS-LL` | 24 x 1 Gbps | - | 2 SFP | USW-Pro-24 |

Started by EEM. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-x-series-switches/datasheet_c78-728232.html).

## Catalyst 2960-XR

Can route without a change (IP Lite).

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960XR-48FPD-I` | 48 x 1 Gbps | 740 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C2960XR-48LPD-I` | 48 x 1 Gbps | 370 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C2960XR-24PD-I` | 24 x 1 Gbps | 370 W | 2 SFP+ | USW-Pro-24-PoE |
| `WS-C2960XR-48TD-I` | 48 x 1 Gbps | - | 2 SFP+ | USW-Pro-48 |
| `WS-C2960XR-24TD-I` | 24 x 1 Gbps | - | 2 SFP+ | USW-Pro-24 |
| `WS-C2960XR-48FPS-I` | 48 x 1 Gbps | 740 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960XR-48LPS-I` | 48 x 1 Gbps | 370 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960XR-24PS-I` | 24 x 1 Gbps | 370 W | 4 SFP | USW-Pro-HD-24-PoE |
| `WS-C2960XR-48TS-I` | 48 x 1 Gbps | - | 4 SFP | USW-Pro-48 |
| `WS-C2960XR-24TS-I` | 24 x 1 Gbps | - | 4 SFP | USW-Pro-HD-24 |

Started by EEM. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-x-series-switches/datasheet_c78-728232.html).

## Catalyst 2960

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960-8TC-L`, `WS-C2960-8TC-S` | 8 x 100 Mbps | - | 1 socket or SFP | USW-Pro-8-PoE |
| `WS-C2960PD-8TT-L` | 8 x 100 Mbps | - | 1 socket | USW-Pro-8-PoE |
| `WS-C2960-24-S` | 24 x 100 Mbps | - | none | USW-Pro-24 |
| `WS-C2960-24TC-L`, `WS-C2960-24TC-S` | 24 x 100 Mbps | - | 2 socket or SFP | USW-Pro-24 |
| `WS-C2960-24TT-L` | 24 x 100 Mbps | - | 2 socket | USW-Pro-24 |
| `WS-C2960-24LT-L` | 24 x 100 Mbps | 124 W, ports 1 to 8 | 2 socket | USW-Pro-24-PoE |
| `WS-C2960-24LC-S` | 24 x 100 Mbps | 123 W, ports 1 to 8 | 2 socket or SFP | USW-Pro-24-PoE |
| `WS-C2960-24PC-L`, `WS-C2960-24PC-S` | 24 x 100 Mbps | 370 W | 2 socket or SFP | USW-Pro-24-PoE |
| `WS-C2960-48TC-L`, `WS-C2960-48TC-S` | 48 x 100 Mbps | - | 2 socket or SFP | USW-Pro-48 |
| `WS-C2960-48TT-L`, `WS-C2960-48TT-S` | 48 x 100 Mbps | - | 2 socket | USW-Pro-48 |
| `WS-C2960-48PST-L`, `WS-C2960-48PST-S` | 48 x 100 Mbps | 370 W | 2 socket, 2 SFP | USW-Pro-48-PoE |

Started by kron. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-series-switches/product_data_sheet0900aecd806b0bd8.html).

## Catalyst 2960G

Four of the ports of a 24TC and 48TC can also be used through a slot; they are ordinary ports in UniFi.

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960G-8TC-L` | 8 x 1 Gbps | - | none | USW-Pro-8-PoE |
| `WS-C2960G-24TC-L` | 24 x 1 Gbps | - | none | USW-Pro-24 |
| `WS-C2960G-48TC-L` | 48 x 1 Gbps | - | none | USW-Pro-48 |

Started by kron. Source: [Cisco](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960/hardware/installation/guide/2960_hg/higover.html).

## Catalyst 2960-Plus

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960+24TC-L`, `WS-C2960+24TC-S` | 24 x 100 Mbps | - | 2 socket or SFP | USW-Pro-24 |
| `WS-C2960+24LC-L`, `WS-C2960+24LC-S` | 24 x 100 Mbps | 123 W, ports 1 to 8 | 2 socket or SFP | USW-Pro-24-PoE |
| `WS-C2960+24PC-L`, `WS-C2960+24PC-S` | 24 x 100 Mbps | 370 W | 2 socket or SFP | USW-Pro-24-PoE |
| `WS-C2960+48TC-L`, `WS-C2960+48TC-S` | 48 x 100 Mbps | - | 2 socket or SFP | USW-Pro-48 |
| `WS-C2960+48PST-L`, `WS-C2960+48PST-S` | 48 x 100 Mbps | 370 W | 2 socket, 2 SFP | USW-Pro-48-PoE |

Started by kron. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-plus-series-switches/data_sheet_c78-728003.html).

## Catalyst 2960-S

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960S-48FPD-L` | 48 x 1 Gbps | 740 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C2960S-48LPD-L` | 48 x 1 Gbps | 370 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C2960S-24PD-L` | 24 x 1 Gbps | 370 W | 2 SFP+ | USW-Pro-24-PoE |
| `WS-C2960S-48TD-L` | 48 x 1 Gbps | - | 2 SFP+ | USW-Pro-48 |
| `WS-C2960S-24TD-L` | 24 x 1 Gbps | - | 2 SFP+ | USW-Pro-24 |
| `WS-C2960S-48FPS-L` | 48 x 1 Gbps | 740 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960S-48LPS-L` | 48 x 1 Gbps | 370 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960S-24PS-L` | 24 x 1 Gbps | 370 W | 4 SFP | USW-Pro-HD-24-PoE |
| `WS-C2960S-48TS-L` | 48 x 1 Gbps | - | 4 SFP | USW-Pro-48 |
| `WS-C2960S-24TS-L` | 24 x 1 Gbps | - | 4 SFP | USW-Pro-HD-24 |
| `WS-C2960S-48TS-S` | 48 x 1 Gbps | - | 2 SFP | USW-Pro-48 |
| `WS-C2960S-24TS-S` | 24 x 1 Gbps | - | 2 SFP | USW-Pro-24 |

Started by kron. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-s-series-switches/data_sheet_c78-726680.html).

## Catalyst 2960-SF

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960S-F48FPS-L` | 48 x 100 Mbps | 740 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960S-F48LPS-L` | 48 x 100 Mbps | 370 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960S-F24PS-L` | 24 x 100 Mbps | 370 W | 2 SFP | USW-Pro-24-PoE |
| `WS-C2960S-F48TS-L` | 48 x 100 Mbps | - | 4 SFP | USW-Pro-48 |
| `WS-C2960S-F24TS-L`, `WS-C2960S-F24TS-S` | 24 x 100 Mbps | - | 2 SFP | USW-Pro-24 |
| `WS-C2960S-F48TS-S` | 48 x 100 Mbps | - | 2 SFP | USW-Pro-48 |

Started by kron. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-s-series-switches/data_sheet_c78-726680.html).

## Catalyst 2960-C and 2960-CG

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960C-8TC-L`, `WS-C2960C-8TC-S` | 8 x 100 Mbps | - | 2 socket or SFP | USW-Pro-8-PoE |
| `WS-C2960C-8PC-L` | 8 x 100 Mbps | 124 W | 2 socket or SFP | USW-Pro-8-PoE |
| `WS-C2960C-12PC-L` | 12 x 100 Mbps | 124 W | 2 socket or SFP | USW-Pro-Max-16-PoE |
| `WS-C2960CPD-8TT-L` | 8 x 100 Mbps | - | 2 socket | USW-Pro-8-PoE |
| `WS-C2960CPD-8PT-L` | 8 x 100 Mbps | 22 W | 2 socket | USW-Pro-8-PoE |
| `WS-C2960CG-8TC-L` | 8 x 1 Gbps | - | 2 socket or SFP | USW-Pro-8-PoE |

Started by kron. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-c-series-switches/data_sheet_c78-639705.html).

## Catalyst 2960-CX

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960CX-8TC-L` | 8 x 1 Gbps | - | 2 socket, 2 SFP | USW-Pro-Max-16 |
| `WS-C2960CX-8PC-L` | 8 x 1 Gbps | 124 W | 2 socket, 2 SFP | USW-Pro-Max-16-PoE |

Started by kron or EEM. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-3560-cx-series-switches/datasheet-c78-733229.html).

## Catalyst 2960-L

The *SM* ones are the smart-managed versions; whether their IOS lets you in to run a script is not known.

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C2960L-8TS-LL`, `WS-C2960L-SM-8TS` | 8 x 1 Gbps | - | 2 SFP | USW-Pro-8-PoE |
| `WS-C2960L-8PS-LL`, `WS-C2960L-SM-8PS` | 8 x 1 Gbps | 67 W | 2 SFP | USW-Pro-8-PoE |
| `WS-C2960L-16TS-LL`, `WS-C2960L-SM-16TS` | 16 x 1 Gbps | - | 2 SFP | USW-Pro-Max-16 |
| `WS-C2960L-16PS-LL`, `WS-C2960L-SM-16PS` | 16 x 1 Gbps | 120 W | 2 SFP | USW-Pro-Max-16-PoE |
| `WS-C2960L-24TS-LL`, `WS-C2960L-SM-24TS` | 24 x 1 Gbps | - | 4 SFP | USW-Pro-HD-24 |
| `WS-C2960L-24PS-LL`, `WS-C2960L-SM-24PS` | 24 x 1 Gbps | 195 W | 4 SFP | USW-Pro-HD-24-PoE |
| `WS-C2960L-48TS-LL`, `WS-C2960L-SM-48TS` | 48 x 1 Gbps | - | 4 SFP | USW-Pro-48 |
| `WS-C2960L-48PS-LL`, `WS-C2960L-SM-48PS` | 48 x 1 Gbps | 370 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C2960L-24TQ-LL`, `WS-C2960L-SM-24TQ` | 24 x 1 Gbps | - | 4 SFP+ | USW-Pro-HD-24 |
| `WS-C2960L-24PQ-LL`, `WS-C2960L-SM-24PQ` | 24 x 1 Gbps | 195 W | 4 SFP+ | USW-Pro-HD-24-PoE |
| `WS-C2960L-48TQ-LL`, `WS-C2960L-SM-48TQ` | 48 x 1 Gbps | - | 4 SFP+ | USW-Pro-48 |
| `WS-C2960L-48PQ-LL`, `WS-C2960L-SM-48PQ` | 48 x 1 Gbps | 370 W | 4 SFP+ | USW-Pro-48-PoE |

Started by kron or EEM. Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-2960-l-series-switches/datasheet-c78-737665.html).

## Catalyst 3650

The names may end in `-L`, `-S` or `-E` (the licence); that makes no difference here.

| Model | Ports | PoE | Uplinks | In UniFi it is a |
| --- | --- | --- | --- | --- |
| `WS-C3650-24TS` | 24 x 1 Gbps | - | 4 SFP | USW-Pro-HD-24 |
| `WS-C3650-48TS` | 48 x 1 Gbps | - | 4 SFP | USW-Pro-48 |
| `WS-C3650-24PS` | 24 x 1 Gbps | 390 W | 4 SFP | USW-Pro-HD-24-PoE |
| `WS-C3650-48PS` | 48 x 1 Gbps | 390 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C3650-48FS` | 48 x 1 Gbps | 775 W | 4 SFP | USW-Pro-48-PoE |
| `WS-C3650-24TD` | 24 x 1 Gbps | - | 2 SFP, 2 SFP+ | USW-Pro-HD-24 |
| `WS-C3650-48TD` | 48 x 1 Gbps | - | 2 SFP, 2 SFP+ | USW-Pro-48 |
| `WS-C3650-24PD`, `WS-C3650-24PDM` | 24 x 1 Gbps | 390 W | 2 SFP, 2 SFP+ | USW-Pro-HD-24-PoE |
| `WS-C3650-48PD` | 48 x 1 Gbps | 390 W | 2 SFP, 2 SFP+ | USW-Pro-48-PoE |
| `WS-C3650-48FD` | 48 x 1 Gbps | 775 W | 2 SFP, 2 SFP+ | USW-Pro-48-PoE |
| `WS-C3650-48TQ` | 48 x 1 Gbps | - | 4 SFP+ | USW-Pro-48 |
| `WS-C3650-48PQ` | 48 x 1 Gbps | 390 W | 4 SFP+ | USW-Pro-48-PoE |
| `WS-C3650-48FQ`, `WS-C3650-48FQM` | 48 x 1 Gbps | 775 W | 4 SFP+ | USW-Pro-48-PoE |
| `WS-C3650-8X24PD` | 24 x 1 Gbps (8 of them up to 10 Gbps) | 435 W | 2 SFP+ | USW-Pro-24-PoE |
| `WS-C3650-8X24UQ` | 24 x 1 Gbps (8 of them up to 10 Gbps) | 820 W | 4 SFP+ | USW-Pro-HD-24-PoE |
| `WS-C3650-12X48FD` | 48 x 1 Gbps (12 of them up to 10 Gbps) | 660 W | 2 SFP+ | USW-Pro-48-PoE |
| `WS-C3650-12X48UQ` | 48 x 1 Gbps (12 of them up to 10 Gbps) | 660 W | 4 SFP+ | USW-Pro-48-PoE |
| `WS-C3650-12X48UR` | 48 x 1 Gbps (12 of them up to 10 Gbps) | 660 W | 8 SFP+, 4 of them shown | USW-Pro-48-PoE |
| `WS-C3650-12X48UZ` | 48 x 1 Gbps (12 of them up to 10 Gbps) | 660 W | 2 QSFP+ (40 Gbps) | USW-Pro-48-PoE |

Source: [Cisco](https://www.cisco.com/c/en/us/products/collateral/switches/catalyst-3650-series-switches/data_sheet-c78-729449.html).

## The fronts

The page of the switch shows the front of your own model, with the ports, slots, consoles and lights where they are on the real one. These are some of the older ones:

![Fronts of the Catalyst 2960, drawn for this project](docs/fronts.svg)

All of them were drawn for this project; no picture of Cisco is used. The older ones were compared with the figures and photos in Cisco's guides, not with real switches:
[2960, 2960G and Plus](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960/hardware/installation/guide/2960_hg/higover.html), [2960-S and SF](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960/hardware/installation/guide_stack/2960SHIG/HIGOVERV.pdf),
[2960-C](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960c_3560c/hardware/installation/guide/2960c_3560c_hig/higoverview.pdf), [2960-CX](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960cx_3650cx/hardware/installation/guide/b_2960cx-3560cx_hig.pdf),
[2960-L with 24 or 48 ports](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960l/hardware/installation/guide/b_c2960l_24_48_hig.pdf) and [with 8 or 16](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst2960l/hardware/installation/guide/b_c2960l_8_16_hig/b_2960_L_hig_chapter_01.html).
Is something different on yours? A photo in an issue helps.

## Good to know

- **Names that end in `-S` or `-LL`** (and *SM*) have Cisco's LAN Lite: fewer VLANs and functions, and no routing between VLANs. What IOS refuses is said in `unifi status` and on the page.
- **A slot for 10 Gbps on a 2960-X, XR or S has two names** in IOS, one for a module of 1 Gbps and one for 10. It is one port in UniFi, with the name of the module that is in it.
- **Socket or SFP**: one port with two connections, of which the switch uses one. UniFi shows it as what is in use.
- **UniFi shows at most 52 ports.** Of the eight slots of a `WS-C3650-12X48UR` that is the first four; the setting `ports` of the 3650 chooses others.
- **The ports for 100 Mbps** are shown as such. A speed of 1000 that you set for one in UniFi is not typed.
- **Stacks**: only the first switch is shown.
