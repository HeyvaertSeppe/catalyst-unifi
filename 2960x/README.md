# Catalyst 2960-X in UniFi

A script that runs **on the switch itself** and makes a Catalyst 2960-X (made with the 48-port PoE models in mind) appear in
UniFi Network as a USW-Pro-48-PoE. You see ports, PoE watts, traffic and clients in UniFi, and set ports and VLANs there.
No extra computer, no change to IOS.

> **Status.** A real UniFi Network 10.6.111 controller adopts it, and names, VLANs, PoE and a power cycle set there arrived.
> The switch in those tests was **simulated**, with the same old Tcl version that IOS has. Nobody has run this on a real
> 2960-X yet. Try it at a moment when the network may be down for a while, with a console cable at hand.

## What you need

- A 2960-X with IOS 15.2(7)E or later (`show version`). Older versions may do; the installer checks.
- The IP address of your UniFi controller. The switch must be able to reach it on port 8080.
- A USB stick (FAT32), or a TFTP server.

## Install

1. **Back up**: `copy running-config flash:before-unifi.cfg`
2. **Copy the two files** from [`dist/2960x/`](../dist/2960x) (`install.tcl` and `unifi2960x.tcl`) to the USB stick and put it in the
   USB port of the switch. Without a stick, use TFTP:

       copy tftp://<your computer>/install.tcl flash:install.tcl
       copy tftp://<your computer>/unifi2960x.tcl flash:unifi2960x.tcl

3. On the console or by SSH, in enable mode (`Switch#`):

       tclsh usbflash0:install.tcl

   (`tclsh flash:install.tcl` after TFTP.) It asks for the controller's address, checks the switch, and sets IOS to start the
   agent, also after a restart. **It changes none of your ports.**
4. Wait up to five minutes. In UniFi, open *UniFi Devices* and press **Adopt**.
5. In UniFi, set up the ports as you want them. Then look on the switch at what would change:

       unifi plan

6. If that is right, allow it:

       unifi apply on

7. When all is well after a while: `write memory`

> **Read the plan before step 6.** UniFi's settings replace those of the switch on every port but the uplink. A port you set
> nothing for gets UniFi's default: your default network untagged and all other VLANs tagged.

## Commands on the switch

| | |
| --- | --- |
| `unifi status` | connected or not, the uplink it found, the latest messages |
| `unifi plan` | what UniFi would change |
| `unifi apply on` / `off` | let UniFi configure the switch, or stop that |
| `unifi uplink Gi1/0/48` | the port towards your network, if it found the wrong one or none |
| `unifi controller 192.168.1.10` | another controller |
| `unifi forget` | after you removed the switch in UniFi: be adopted again |
| `unifi restart on` | let UniFi restart the switch |
| `unifi test` | how long a report takes on this switch |

If your IOS does not pass on the words after `unifi`, it shows this list and asks for them.

## What works from UniFi

- **Ports**: name, on/off, speed and duplex, untagged and tagged VLANs, voice VLAN, PoE on/off, PoE power cycle, isolation, storm control,
  edge port, BPDU guard, loop protection, aggregation (LACP), one mirror, re-enabling a port after an error.
- **Switch**: name, VLANs, rapid spanning tree and priority, IGMP snooping per VLAN, DHCP snooping, blocking a client, jumbo frames
  (after a restart of the switch, an IOS rule).
- **Shown**: link, speed, traffic, errors, clients, neighbours, spanning tree and PoE watts per port; PoE budget, temperature, processor, memory.

**Not possible or not done**: the dashboard that the 3650 has, 802.1X, MAC filter, egress limit, routing, ACLs, *Locate*, *Reset statistics*,
firmware updates from UniFi, HTTPS inform addresses. In a stack only the first member is shown. Turn off automatic updates for this switch in UniFi.

## Can the web interface of the switch be replaced instead?

No, and this is why. The pages of the 2960-X's web interface are files on the flash, and you can indeed replace them. But the switch
only *serves* them: their code runs in the browser on your computer. Close the browser and nothing is left to talk to UniFi. The one
place where a 2960-X runs a program of yours by itself is Tcl, started by the Embedded Event Manager, and that is what this uses.
(The 3650 has Guest Shell, a small Linux. The 2960-X does not.)

## How it stays safe

- Nothing is changed until `unifi apply on`. A new controller switches it off again.
- The **uplink** gets none of UniFi's port settings and is never shut down. It is only made a trunk, so that it carries all your VLANs;
  its untagged VLAN stays what it was. If the controller is gone after that, the change is undone within about a minute.
- VLANs, aggregations and mirrors that the agent did not make are never removed.
- After each change the running configuration is read back. What IOS did not take is reported to UniFi and in `unifi status`.
- The agent stops and starts again every five minutes, so a problem in it does not last. A change in UniFi can take a minute or so.

## Problems

- **It does not appear in UniFi.** `unifi status`. Is the address right, and does `telnet <controller> 8080` connect?
- **No messages in `unifi status`.** Turn on `logging buffered`. `show event manager policy active` shows whether it is running.
- **You use TACACS or `aaa authorization`.** The event manager needs a user name then: `event manager session cli username <name>`.
- **Slow switch.** `unifi test` shows the time a report takes. The agent never uses more than about a quarter of the time.
- **Devices take 30 seconds to connect.** That is spanning tree on a port with tagged VLANs. Give ports for ordinary devices one network in
  UniFi, without tagged VLANs, or set them as edge ports.

## Remove

    configure terminal
     no event manager applet unifi2960x
     no alias exec unifi
     end
    delete /force flash:unifi2960x*
    write memory

To go back to the ports as they were: `configure replace flash:before-unifi.cfg`.

## Security

The adoption key is in `flash:unifi2960x.a` and `.b`; whoever has enable rights can read it, as with the running configuration. The
traffic with the controller is encrypted with it (AES-GCM), and forged or repeated answers are refused. No login is stored.

## Development

    2960x/build.sh                      # makes dist/2960x/
    cd tests && python3 test_2960x.py   # TCLSH=<path> picks the interpreter
    tclsh tests/install2960_test.tcl

IOS has Tcl **8.3.4**. Run both tests with that version as well: a newer one accepts code that the switch refuses. It builds from
`core-8-3-4` of github.com/tcltk/tcl with `CC="gcc -m32 -std=gnu89 -fwrapv" ./configure --disable-shared --disable-load`.
