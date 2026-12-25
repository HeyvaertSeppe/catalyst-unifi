# Catalyst 3650 in UniFi

**You have a Catalyst 2960-X? See [`2960x/`](2960x/README.md).** The rest of this page is about the 3650.

**You have a TP-Link EAP245 or EAP225? See [`eap245/`](eap245/README.md) and [`eap225/`](eap225/README.md)** (experimental).

An agent that runs **on the switch itself**, in IOS-XE's Guest Shell. It makes a Catalyst 3650 appear in UniFi Network as
a PoE switch, reports its ports, PoE and traffic, and turns the settings made in UniFi into IOS configuration. A
dashboard on the switch (port 8880) handles adoption and shows what UniFi would change before anything is changed.

> **Status.** Tested with a real UniFi Network 10.6.111 controller: it adopts the agent, and 15 different port settings made
> in UniFi arrived. The switch in those tests was a **simulated** 3650: nobody has run this on the real hardware yet. Use a
> switch you can miss at first, and keep a console cable at hand.

## Install

You need a Catalyst 3650 with IOS-XE 16.x, a USB stick, and a UniFi controller.

1. Copy the two files in [`dist/`](dist) (`unifi3650.tar` and `install.tcl`) to the USB stick (FAT32) and put it in the switch.
2. Connect the switch's **management port** (Gi0/0, at the back) to your network. One of the switch's own front ports is fine.
3. On the switch's console or SSH, in enable mode, type:

       tclsh usbflash0:install.tcl

   It makes a backup, turns on Guest Shell, installs and checks the agent, and starts it. This takes about ten minutes. It
   ends with the address and password of the dashboard. If the check fails, it stops there and starts nothing.
4. In UniFi, open *UniFi Devices* and press **Adopt**.
5. Open the dashboard, read *What UniFi would change*, and turn on **Let UniFi configure this switch**. Anything set on the
   switch but not in UniFi goes back to UniFi's default, so make those settings in UniFi first.
6. When all is well, type `write memory` on the switch.

It finds these by itself, and the dashboard lets you change them: the address of the management port (DHCP, if it has none),
the UniFi controller, the uplink port, and the port with the management cable (which it protects from changes).

**Update:** put the new files on the stick and run the same command. **Remove:** see the end of `ios-setup.txt`, which also has
every step for doing it by hand.

**Cabling.** Guest Shell reaches the network only through the management port, Gi0/0. Run a cable from it to your network;
one of the switch's own front ports will do. That port must be protected; the agent does this when it recognises it.

**Address.** UniFi shows another address than the management one, on purpose: when the two are the same, UniFi tries to
adopt by SSH and reaches IOS's login instead.

**Turn off automatic firmware updates** for this switch in UniFi. Updates are ignored, but UniFi keeps offering them.

## What works from UniFi

| Per port | Whole switch |
| --- | --- |
| Name, on/off, speed and duplex | Name, VLANs, jumbo frames |
| Untagged and tagged VLANs, voice VLAN, LLDP-MED | Rapid spanning tree and priority |
| PoE on/off, power cycle | IGMP snooping, fast leave, querier, router ports |
| Isolation, storm control, egress limit, MAC filter | DHCP snooping (once an uplink is set) |
| Edge port, BPDU guard, spanning tree off, loop protection | 802.1X with RADIUS servers |
| 802.1X | Block and unblock clients |
| Link aggregation (LACP), one mirror | Locate, reset statistics, restart (if you allow it) |
| Re-enable after a loop or BPDU guard | |

Reported per port: link, speed, traffic and rates, errors and drops, clients, neighbours, spanning tree, PoE state, class and
watts. Reported for the switch: PoE budget and use, temperature, CPU, memory, uptime.

Notes:

- **PoE watts** are what the port measures when IOS shows that, otherwise the power IOS has set aside for the device.
  The dashboard says which. Voltage and current are not reported. Modes other than on and off do not exist on a Catalyst.
- **802.1X** needs `aaa new-model`. The agent never types that itself, because it changes how you sign in to the switch. Until you
  do, it reports the settings as *not applied*, and the ports stay open.
- **MAC filter and 802.1X** are not put on the uplink, a mirror port or a member of an aggregation; the dashboard says so.
- **Voice VLAN** is announced to phones only on a port whose one tagged VLAN is the voice VLAN (an IOS rule).
- Spanning tree is never turned off for the whole switch, and MST is left as it is.

**Not done:** routing on the switch (layer 3 networks, static routes, DHCP server), ACL rules, QoS profiles, unknown-unicast
storm control, link debounce, firmware updates, SNMP and the debug terminal. The switch does not tell UniFi it has them, so
UniFi should not offer most of them. In a stack only the first member is shown, unless you list ports yourself (52 at most).

UniFi draws a 48-port 3650 as a USW-Pro-48-PoE and a 24-port one as a USW-Pro-HD-24-PoE.

## How it stays safe

- Nothing is changed until you turn it on, and a new adoption turns it off again.
- After each change the running configuration is read back. UniFi hears "applied" only when IOS really shows it.
- Protected and routed ports, and VLANs or channels the agent did not make, are left alone. The uplink is never shut down.
- Changes typed on the switch are put back to UniFi's settings within about five minutes.

## Security

- The dashboard is plain HTTP. Keep Gi0/0 on a management network; do not expose port 8880.
- The agent runs IOS commands with full rights. No switch login is stored.
- `state/` on the flash holds the adoption key and, with 802.1X, the RADIUS secret. Treat it like the running configuration.

## Still unproven on hardware

Cisco does not document all of these. The installer's check covers some of them:

- how `install.tcl` runs on your release (it was tested against a pretend IOS);
- what Guest Shell's `cli` module returns on your release;
- whether the dashboard can be reached from outside Guest Shell;
- UniFi Network 11 (only 10.6.111 was tried), and the 24-port model in a real controller;
- how long reading the configuration takes on the 3650's processor.

If the dashboard cannot be reached, the agent still works: `ctl.py` can set the address, uplink and protected ports, show the
plan and turn applying on.

## Development

    tests/run.sh python2.7 python3      # Guest Shell has Python 2.7
    tclsh tests/install_test.tcl         # IOS has Tcl 8.3.4: run it with that version too
    ./build.sh                          # makes dist/ again
    python3 tests/demo.py               # dashboard on http://127.0.0.1:8880, password demo-demo, no hardware needed

GPL-3.0, see `LICENSE` and `NOTICE`.
