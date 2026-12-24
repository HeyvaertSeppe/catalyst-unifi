# TP-Link EAP245 as a UniFi access point

An image that turns a TP-Link Omada EAP245 into an access point that UniFi Network sees as a **UAP-AC-Pro**, the UniFi model closest to it:
same family of processor, Wi-Fi 5, two radios. Everything runs on the access point itself. It consists of OpenWrt 25.12.7,
[unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt) (GPL-2.0-or-later) and a few settings; no Ubiquiti software.

> **Status: built, but never started.** Not on a real EAP245 and not on a virtual machine. The images fit the flash (10.5 of 14.2 MB on
> the v3). unifi-openwrt itself is reported to work with UniFi Network 10.6 and with a router that has the same processor
> (Archer C7 v5). Begin with one EAP245 that you can do without for a while.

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

- **Works**: Wi-Fi networks with WPA2/WPA3, hidden, guests, client isolation, VLANs, schedules, speed limits, channel, width and power, fast
  roaming, block and reconnect, clients with signal and traffic, statistics, locate, restart.
- **Does not work**: WPA Enterprise (such a network is left off), DFS events, the debug terminal. A firmware update from UniFi is never installed.
- **Meshing is off.** unifi-openwrt can use a mesh link as its own uplink, but not serve other access points and not carry VLANs over it. On the
  EAP245 v3 its check for a cable looks at a connection inside the device that is always there, so it would not notice that the cable is out.
  Use a cable.

## Commands

`unifi status`, `unifi log`, `unifi <address>` for another controller.

## Back to TP-Link

Not tried. TP-Link describes a [recovery mode](https://www.tp-link.com/co/support/faq/3186) for the EAP245 v3; some people report that it refused
their file. Download the firmware for exactly your version beforehand.

## Update and build

`sysupgrade /tmp/eap245v3-update.bin` after copying it there with `scp -O`. `./build.sh` makes the images.
