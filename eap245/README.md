# TP-Link EAP245 as a UniFi access point

An image that turns a TP-Link Omada EAP245 into an access point that UniFi Network sees as a **UAP-AC-Pro**, the UniFi model closest to it:
same family of processor, Wi-Fi 5, two radios. Everything runs on the access point itself. It consists of OpenWrt 25.12.7,
[unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt) (GPL-2.0-or-later) and a few settings; no Ubiquiti software.

> **Status: a first image was deaf on a real v3** (no address, no SSH). The cause is found and solved in these images, but they have not been on
> an access point yet. The same software ran in a virtual machine with simulated radios, adopted by a real UniFi Network 10.6. That worked: settings,
> restart, forget and adopt again, a Wi-Fi network on a VLAN, WPA Enterprise with a login server (right password in, wrong one refused), and the
> rescue mode below up to the last command. Not tried: the EAP245's own radios, lights and switch chip, meshing by radio, and the last command
> (`sysupgrade`). The images fit the flash (10.6 of 14.9 MB on the v3).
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
2. **Allow the image**, with the user name from step 1 (not `root`), and leave that window open:

       ssh -o HostKeyAlgorithms=+ssh-rsa <user>@<address>
       cliclientd stopcs

   TP-Link's firmware has only an old type of key. Without the option, `ssh` says *no matching host key type found. Their offer: ssh-rsa,ssh-dss*.
   Another message? *no matching key exchange method*: add `-o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1`.
   *no matching cipher*: add `-o Ciphers=+aes128-cbc,3des-cbc`.
3. **Install**: on the web page, *System, Firmware Update*, choose the `-install.bin` of your version. Wait five minutes. Do not cut the power.
   Does it say *bad file*? Restart it and repeat step 2, then try at once; keep the short file name.
4. **Connect it to UniFi**: find its address (it is called `EAP245`, and normally keeps the address it had), then

       ssh-keygen -R <address>     # on your computer: forget the key of TP-Link's firmware
       ssh root@<address>
       passwd                      # it has no password yet: set one now
       unifi 10.1.2.219            # the address of your UniFi controller

   Does `ssh` say *REMOTE HOST IDENTIFICATION HAS CHANGED*? That is normal after installing: the new software makes its own key, and your computer
   still knows the old one for this address. The first line above solves it; then answer `yes`. The same after `sysupgrade -n`, and each time
   you start the rescue mode (`ssh-keygen -R 192.168.1.1`). If you did none of these, find out first what has that address.

   Does `ssh root@<address>` say *Their offer: ssh-rsa,ssh-dss* here? Then TP-Link's firmware is still on it (go back to step 2), or it is the
   address of another device. The new image does not need the option.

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
| orange, flashing each half second | starting; or, once adopted, UniFi does not answer yet |
| orange | started, ready to be adopted |
| green | adopted and running |
| green, off for a moment every 5 seconds | no cable and no mesh link |
| green, flashing fast | *Locate* |
| orange and green in turn | *Update* in UniFi |
| off | turned off in UniFi |

Orange flashing so fast that you cannot count it is OpenWrt's rescue mode (the button was pressed during the start): restart without touching it.

The first seconds after power on belong to TP-Link's boot program and can be green.

## No address?

The access point asks for an address on the cable (DHCP). As long as nothing answers, it is at **192.168.1.20** after some 45 seconds, as a UniFi
access point: give a computer 192.168.1.100, mask 255.255.255.0, on the same cable or the second socket, and `ssh root@192.168.1.20`.

## Commands

`unifi status`, `unifi log`, `unifi <address>` when the controller has another address, and `unifi forget` before another controller adopts it.

## Back to TP-Link

Download the firmware for exactly your version **before** you install. TP-Link's [recovery mode](https://support.omadanetworks.com/en/document/13072/)
works before the image starts, so also when the image does not. For the v3, over TFTP: a computer with address 192.168.1.100 and
[Tftpd64](https://pjo2.github.io/tftpd64/), the firmware renamed to `EAP245v3_up.bin`; hold the button while you connect the power, until the transfer
starts (less than 30 seconds). Do not install a file of TP-Link with `sysupgrade`.

## It starts, but cannot be reached

OpenWrt's rescue mode works also when the settings are wrong. A computer with address 192.168.1.100, mask 255.255.255.0, on the same cable. Power on;
as soon as the light flashes orange, press the button briefly, several times, until it flashes very fast (not earlier: with the button held at power on,
TP-Link's recovery starts instead). Then, with the `-update.bin` for your version:

    ssh-keygen -R 192.168.1.1
    scp -O eap245v3-update.bin root@192.168.1.1:/tmp/
    ssh root@192.168.1.1
    sysupgrade -n /tmp/eap245v3-update.bin

## Update and build

`sysupgrade /tmp/eap245v3-update.bin` after copying it there with `scp -O`. `./build.sh` makes the images.
