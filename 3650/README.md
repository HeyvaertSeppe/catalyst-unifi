# Project UniFied: Catalyst 3650 in UniFi

*Another device? See the [overview](../README.md).*

An agent that runs **on the switch itself**, in IOS-XE's Guest Shell. It makes every [Catalyst 3650](../MODELS.md#catalyst-3650), with 24 or 48 ports, with or without PoE, appear in UniFi Network as
the UniFi switch closest to it, reports its ports, PoE and traffic, and turns the settings made in UniFi into IOS configuration. It finds your UniFi
controller by itself. In the place of Cisco's web page, on `https://<switch>`, comes a page in the style of UniFi, which also shows what UniFi would
change before anything is changed.

> **Status: not tested on a real 3650.** Tested with a real UniFi Network 10.6.111 controller: it adopts the agent, and 15 different port settings made
> in UniFi arrived. The switch in those tests was a **simulated** 3650, of all 21 models, six of them with the real controller. Nobody has run this on the real hardware yet. Use a
> switch you can miss at first, and keep a console cable at hand.

## Install

You need a Catalyst 3650 with IOS-XE 16.x, a USB stick, and a UniFi controller.

1. Download [`catalyst-3650.zip`][catalyst-3650.zip] and unpack it. Copy the two files from it, `install.tcl` and `unifi3650.tar`, to the USB stick (FAT32), and put it in the switch.
2. Connect the switch's **management port** (Gi0/0, at the back) to your network. One of the switch's own front ports is fine.
3. On the switch's console or SSH, in enable mode, type:

       tclsh usbflash0:install.tcl

   It finds out which model it is on, and says which version that gets. Is `unifi3650.tar` not on the stick, then the switch fetches it from this project, if it reaches the internet.
   It makes a backup, turns on Guest Shell, installs and checks the agent, starts it, and puts its page on port 443 instead of Cisco's. This takes
   about ten minutes. **Write down the password** that it shows on the way; it ends with the address of the page. If the check fails, it stops
   there and starts nothing.
4. In UniFi, open *UniFi Devices* and press **Adopt**.
5. Open `https://<that address>`, go to *UniFi*, press *Show what UniFi would change*, and then **Let UniFi Configure It**. Anything set on the
   switch but not in UniFi goes back to UniFi's default, so make those settings in UniFi first.
6. When all is well, type `write memory` on the switch.

It finds these by itself, and its page lets you change them: the address of the management port (DHCP, if it has none),
the UniFi controller, the uplink port, and the port with the management cable (which it protects from changes).

**The controller** may have any address in the network of the management port: with the switch on 192.168.1.2 it finds one on 192.168.1.200. If the
controller moves, the agent finds it again. Is it in another network, then give its address on the page under *UniFi*, or let the DNS name `unifi` point to it.

**The page** is on the address of Gi0/0. The installer turns Cisco's page off (`no ip http server`, `no ip http secure-server`), also when it was not on.
Can the new page not use port 443 on your release, then Cisco's settings are put back, and the new page is on `http://<address>:8880`. Cisco's page back later:
`guestshell run python /flash/unifi3650/agent/ctl.py unweb`, and `ip http secure-server` in configuration mode. IOS-XE itself is not changed.

**Remove:** see the end of `ios-setup.txt` in [the same zip][catalyst-3650.zip] ([read it here](../ios-setup.txt)), which also has every step for doing it by hand.

**Cabling.** Guest Shell reaches the network only through the management port, Gi0/0. Run a cable from it to your network;
one of the switch's own front ports will do. That port must be protected; the agent does this when it recognises it.

**Address.** UniFi shows another address than the management one, on purpose: when the two are the same, UniFi tries to
adopt by SSH and reaches IOS's login instead.

## Updates

By themselves. When there is a new version here, the switch's page says so, and UniFi shows its *Update* button for the switch. Press either one: the
agent fetches the new version from this repository, checks it and starts it. The network goes on working. When a new version does not
get going on your switch, the old one comes back by itself.

On the page, *Settings*, you choose: tell me (how it starts), install by itself at night, or no updates: then nothing is
looked for or installed, also not when UniFi asks. On the switch itself:

    guestshell run python /flash/unifi3650/agent/ctl.py update              is there a new one?
    guestshell run python /flash/unifi3650/agent/ctl.py update install      put it in place
    guestshell run python /flash/unifi3650/agent/ctl.py update off          or auto, or offer

Guest Shell needs a way to the internet for this, through Gi0/0.
UniFi's dialog names a version of Ubiquiti; what is installed is always the agent from here. [How it works, and what it sends](../UPDATES.md).

### Update by hand

For a switch without internet, or with *No updates*. It is the same for every 3650:

1. Download [`catalyst-3650.zip`][catalyst-3650.zip]. It is always the newest version.
2. Unpack it, copy `install.tcl` and `unifi3650.tar` to a USB stick (FAT32), over the old ones, and put the stick in the switch.
3. On the console or by SSH, in enable mode:

       tclsh usbflash0:install.tcl

   It puts the new version over the old one and starts it. The network goes on working; the adoption, the settings and the password stay.
4. Check it: the page of the switch, *Settings*, shows the new version, or type `guestshell run python /flash/unifi3650/agent/ctl.py update`.

No USB stick? Copy both files to the flash instead, for example `copy tftp://<your computer>/install.tcl flash:install.tcl` and the same for `unifi3650.tar`, and
type `tclsh flash:install.tcl`.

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
  The page says which. Voltage and current are not reported. Modes other than on and off do not exist on a Catalyst.
- **802.1X** needs `aaa new-model`. The agent never types that itself, because it changes how you sign in to the switch. Until you
  do, it reports the settings as *not applied*, and the ports stay open.
- **MAC filter and 802.1X** are not put on the uplink, a mirror port or a member of an aggregation; the page says so.
- **Voice VLAN** is announced to phones only on a port whose one tagged VLAN is the voice VLAN (an IOS rule).
- Spanning tree is never turned off for the whole switch, and MST is left as it is.

**Not done:** routing on the switch (layer 3 networks, static routes, DHCP server), ACL rules, QoS profiles, unknown-unicast
storm control, link debounce, updates of IOS-XE itself, SNMP and the debug terminal. The switch does not tell UniFi it has them, so
UniFi should not offer most of them. In a stack only the first member is shown, unless you list ports yourself (52 at most).

**Which UniFi switch it becomes** depends on the model: with 48 ports a USW-Pro-48-PoE, or USW-Pro-48 without PoE; with 24 ports a USW-Pro-HD-24-PoE or USW-Pro-HD-24, and a USW-Pro-24-PoE when it
has only two uplinks. [All 21 models](../MODELS.md#catalyst-3650). The ports up to 10 Gbps of the *8X24* and *12X48* models report 2.5, 5 and 10 Gbps. UniFi shows at most 52 ports, so of the eight uplinks of a
12X48UR it shows the first four; `ports` in the settings file chooses others. A switch that was adopted with an older version keeps its UniFi model until you forget it in UniFi and adopt it again.

## How it stays safe

- Nothing is changed until you turn it on, and a new adoption turns it off again.
- After each change the running configuration is read back. UniFi hears "applied" only when IOS really shows it.
- Protected and routed ports, and VLANs or channels the agent did not make, are left alone. The uplink is never shut down.
- Changes typed on the switch are put back to UniFi's settings within about five minutes.

## Security

- The page is on HTTPS with a certificate that the switch makes itself, so the browser warns once. The same page on port 8880 is plain HTTP. Keep Gi0/0
  on a management network.
- On port 443 a small program starts with root rights inside Guest Shell, takes the port, and gives those rights up at once.
- The agent runs IOS commands with full rights. No switch login is stored.
- `state/` on the flash holds the adoption key and, with 802.1X, the RADIUS secret. Treat it like the running configuration.

- New versions come from this repository over HTTPS, with the certificate checked. Whoever can write here can change your switch; turn updates off if
  you do not want that.

## Still unproven on hardware

Cisco does not document all of these. The installer's check covers some of them:

- how `install.tcl` runs on your release (it was tested against a pretend IOS);
- what Guest Shell's `cli` module returns on your release;
- fetching an update with the `ssl` of your release's Guest Shell;
- whether the page can be reached from outside Guest Shell, on port 443 and on 8880;
- UniFi Network 11 (only 10.6.111 was tried);
- how long reading the configuration takes on the 3650's processor.

If the page cannot be reached, the agent still works: `ctl.py` can set the address, uplink and protected ports, show the
plan and turn applying on.

## Development

In the folder above this one:

    tests/run.sh python2.7 python3      # Guest Shell has Python 2.7
    tclsh tests/install_test.tcl         # IOS has Tcl 8.3.4: run it with that version too
    ./build.sh                          # makes dist/ again; the source of install.tcl is in installer/
    python3 tests/demo.py               # its page on http://127.0.0.1:8880, password demo-demo, no hardware needed

The code is in [`agent/`](../agent). GPL-3.0, see [`LICENSE`](../LICENSE) and [`NOTICE`](../NOTICE).

[catalyst-3650.zip]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/catalyst-3650.zip
