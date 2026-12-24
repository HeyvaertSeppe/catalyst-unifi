# TP-Link EAP245 as a UniFi access point

An image that turns a TP-Link Omada EAP245 into an access point that UniFi Network sees as a **UAP-AC-Pro**, the UniFi model closest to it:
same family of processor, Wi-Fi 5, two radios. Everything runs on the access point itself. It consists of OpenWrt 25.12.7,
[unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt) (GPL-2.0-or-later) and a few settings; no Ubiquiti software.

> **Status: built, but never started on an access point.** The images fit the flash (10.5 of 14.2 MB on the v3). Tried so far, piece by piece:
> what a real UniFi Network 10.6 sends for WPA Enterprise and meshing, and that it shows one (pretend) access point meshed to another;
> that OpenWrt's own programs take the settings; the mesh logic and VLANs over a mesh link in simulations. Radio traffic was not tried.
> Begin with one EAP245 that you can do without for a while.

## Which one do you have?

Look at the label on the back.

| | |
| --- | --- |
| **v3** | `eap245v3-install.bin` |
| **v1** | `eap245v1-install.bin` |
| **v4**, or anything else | **do not install**: other hardware, OpenWrt does not support it |

## Install

You need a computer on the same network, and the EAP245 on its power supply or PoE.

1. **Reset it** (hold the button for some 10 seconds), find its address in your router, open `http://<address>`, and set a user name and password.
   Under *System* or *Management*, turn on **SSH**. The firmware of TP-Link must be 2.3.0 or later; update it first if not.
2. **Allow the image**: `ssh <user>@<address>`, type `cliclientd stopcs` and leave that window open.
3. **Install**: on the web page, *System, Firmware Update*, choose the `-install.bin` of your version. Wait five minutes. Do not cut the power.
   Does it say *bad file*? Restart it and repeat step 2, then try at once; keep the short file name.
4. **Connect it to UniFi**: find its new address (it is called `EAP245`), then

       ssh root@<address>
       passwd                      # it has no password yet: set one now
       unifi 10.1.2.219            # the address of your UniFi controller

   Press **Adopt** in UniFi, *UniFi Devices*. The networks for Wi-Fi come from UniFi from then on.

The port of your switch: the network of the access points as native network, and the VLANs of your Wi-Fi networks tagged.

## What to expect

According to unifi-openwrt (its README has the whole list):

- **Wi-Fi**: networks with WPA2/WPA3, hidden, guests, client isolation, VLANs, schedules, speed limits, channel, width and power, fast
  roaming, block and reconnect, clients with signal and traffic, statistics, locate, restart.

Added here (`unifi-openwrt.patch`):

- **WPA Enterprise** (WPA2) with your own RADIUS servers, accounting, and a VLAN per user from RADIUS. UniFi does not offer WPA3 Enterprise
  to a UAP-AC-Pro.
- **Meshing in both directions**, on 5 GHz, when it is on in UniFi. Without a cable for 20 seconds the access point looks for
  another one; with a cable, or a mesh link of its own, it serves others. All VLANs go along. As soon as a cable is back the wireless link goes.
  A device on the second socket counts as a cable too, so leave both sockets empty on a meshed access point, and use a power adapter or a
  PoE injector without network.
- **Firmware**: it reports version 99.99.99, so UniFi should offer no update. If it does, *Update* only makes UniFi content: nothing is
  installed. Real updates, security fixes included, come only with a new image from here (see below).

Does not work: DFS events, the debug terminal, WPA3 Enterprise.

## The light

As a UniFi access point, with orange for its white and green for its blue:

| | |
| --- | --- |
| orange, flashing each half second | starting, or UniFi does not answer yet |
| orange | ready to be adopted |
| green | adopted and running |
| green, off for a moment every 5 seconds | no cable and no mesh link |
| green, flashing fast | *Locate* |
| orange and green in turn | *Update* in UniFi |
| off | turned off in UniFi |

The first seconds after power on belong to TP-Link's boot program and can be green.

## Commands

`unifi status`, `unifi log`, `unifi <address>` for another controller.

## Back to TP-Link

Not tried. TP-Link describes a [recovery mode](https://www.tp-link.com/co/support/faq/3186) for the EAP245 v3; some people report that it refused
their file. Download the firmware for exactly your version beforehand.

## Update and build

`sysupgrade /tmp/eap245v3-update.bin` after copying it there with `scp -O`. `./build.sh` makes the images.
