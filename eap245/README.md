# Project UniFied: TP-Link EAP245 as a UniFi access point

An image that turns a TP-Link Omada EAP245 into an access point that UniFi Network sees as a **UAP-AC-Pro**, the UniFi model closest to it:
same family of processor, Wi-Fi 5, two radios. Everything runs on the access point itself. It consists of OpenWrt 25.12.7,
[unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt) (GPL-2.0-or-later) and a few settings; no Ubiquiti software.

> **Status: tested on a real EAP245 v3** by the maker of this project. **The v1 is not tested.**
>
> In a virtual machine with simulated radios, with a real UniFi Network 10.6, this was tried step by step, and worked: finding the controller in four different networks, adopting, settings,
> restart, forget and adopt again, a Wi-Fi network on a VLAN, WPA Enterprise with a login server, signing in on the web page, the rescue mode below up to the last command, and updating from the
> page and with UniFi's *Update* button, up to the writing of the flash. There is no report from a real access point yet about meshing by radio, and about the button that puts TP-Link's firmware back.
> Begin with one EAP245 that you can do without for a while.

## Which one do you have?

Look at the label on the back, and press the name of the file to download it.

| | |
| --- | --- |
| **v3** | [`eap245v3-install.bin`][eap245v3-install.bin] (tested) |
| **v1** | [`eap245v1-install.bin`][eap245v1-install.bin] (not tested) |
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
3. **Install**: on the web page, *System, Firmware Update*, choose the file for your version: [v3][eap245v3-install.bin] or [v1][eap245v1-install.bin]. Wait five minutes. Do not cut the power.
   Does it say *bad file*? Restart it and repeat step 2, then try at once; keep the short file name.
4. **Adopt it.** Within some two minutes the light is steady orange, and the access point is in UniFi under *UniFi Devices*: press **Adopt**.
   It has found your controller by itself. The Wi-Fi networks come from UniFi from then on.

Then open its [web page](#the-web-page) once and choose a password, or let UniFi do that: adopting sets a device login of its own.

The port of your switch: the network of the access points as native network, and the VLANs of your Wi-Fi networks tagged.

## How it finds the controller

By itself, whatever your network is called: it gets its own address from your router (DHCP) and looks around from there. With the access point on
192.168.1.2 and the controller on 192.168.1.200, or on any other address in the same network, there is nothing to fill in. If the controller gets another
address later, the access point finds it again and goes on, some three minutes later. It only ever follows the controller that adopted it.

Is the controller in **another network** (another VLAN, another building)? Do one of these:

- on the access point's web page, *Settings*, give the controller's address; or by SSH: `unifi 192.168.20.10`
- once for all your access points: let your router name the controller, by **DHCP option 43** (in UniFi: *Settings, Networks*, the network, *DHCP*,
  *Option 43 Application Server Address*), or by a DNS name **`unifi`** for that address

## The web page

`http://<address of the access point>`, user **admin**, password **admin**. It asks for a password of your own at once, and shows nothing before that. The
same password is for SSH (`ssh root@<address>`). Once adopted, admin/admin no longer works; UniFi's device login does (*Device SSH
Authentication* in the settings of UniFi), next to your own.

| | |
| --- | --- |
| Overview | adopted or not, address, Wi-Fi networks, channels, clients, cable |
| Firmware | [new versions](#updates), [installing a file by hand](#update-by-hand), and the button [back to TP-Link's firmware](#back-to-tp-links-firmware) |
| Settings | the controller (found by itself, or an address of your choice), [updates](#updates) on, automatic or off, password, restart, back to the first settings |
| Log | what it is doing |

It is plain HTTP, like the page of many access points: use it in your own network only. To have none:
`uci set unifi-openwrt.main.web=0; uci commit; /etc/init.d/eap245-web restart`

## SSH

Not needed, but there: `ssh root@<address>`, after you chose a password on the web page.

- *REMOTE HOST IDENTIFICATION HAS CHANGED*? Normal after installing: the new software makes its own key, and your computer still knows the old one
  for this address. On your computer: `ssh-keygen -R <address>`, connect again and answer `yes`. The same after the first settings were put back, and
  each time you start the rescue mode (`ssh-keygen -R 192.168.1.1`). If you did none of these, find out first what has that address.
- *no matching host key type found. Their offer: ssh-rsa,ssh-dss*? Then TP-Link's firmware is still on it (go back to step 2), or it is the address
  of another device. The new image does not need the option.

Commands: `unifi status`, `unifi log`, `unifi auto` (find the controller), `unifi <address>` (use this one), and `unifi forget` before another controller
adopts it.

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
- **Updates**: UniFi's *Update* button installs the newest version from here ([more](#updates)).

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
access point: give a computer 192.168.1.100, mask 255.255.255.0, on the same cable or the second socket, and open `http://192.168.1.20`.

## Updates

By themselves. When there is a new version here, the access point's web page says so, and UniFi shows its *Update* button. Press either one: the access point
downloads the new version from this repository, checks it and installs it. The Wi-Fi is gone for about four minutes; password, adoption and settings stay.

On the page, *Settings*, you choose: tell me (how it starts), install by itself at night, or no updates: then nothing is looked for or installed, also not when
UniFi asks. *Firmware* shows the newest version and has the buttons. UniFi's dialog names a version of Ubiquiti; what is
installed is always the one from here. [How it works, and what it sends](../UPDATES.md).

### Update by hand

For an access point without internet, with *No updates*, or with an image from before *Software updates*:

1. Download the file for your version, by pressing its name. It is always the newest.

   | | |
   | --- | --- |
   | EAP245 **v3** | [`eap245v3-update.bin`][eap245v3-update.bin] |
   | EAP245 **v1** | [`eap245v1-update.bin`][eap245v1-update.bin] |
   | EAP225 | [in its own guide](../eap225/README.md#update-by-hand) |

2. Open `http://<address of the access point>`, sign in, and go to *Firmware*, *Install a file*. Choose the file that you downloaded.
3. The page says what it is, and refuses a file for another model or a damaged one. Leave *Keep the settings and stay adopted in UniFi* on, and press **Update**.
4. Wait four minutes and do not cut the power. The adoption, the password and the settings stay. *Firmware* then shows the new version.

Can the page not do it, because the image is so old that it has none? By SSH:

    scp -O eap245v3-update.bin root@<address>:/tmp/
    ssh root@<address>
    echo /etc/unifi-openwrt/ >> /etc/sysupgrade.conf      # keeps the adoption
    sysupgrade /tmp/eap245v3-update.bin

## Back to TP-Link's firmware

**One button.** On the access point's web page: *Firmware*, *Back to TP-Link's firmware*, **Restore TP-Link's firmware**. The access point downloads the right file for
its model from TP-Link's own server, checks it, and installs it. Wait six minutes and do not cut the power. Then:

- TP-Link's page is back at the access point's address. Does it not take your password? Hold the reset button for some 10 seconds: on a v1, and on the EAP225,
  TP-Link's old settings are still there.
- Remove the access point in UniFi. Do you want TP-Link's newest firmware? Install it now on TP-Link's page, *System, Firmware Update*.

There is no report of this from a real access point yet: the download, the check and the conversion were, with TP-Link's real files, and the writing of the flash was not.

**Without internet**, do the same with a file that you download yourself. TP-Link encrypts its newest firmware, and only TP-Link's own firmware can read
that. So you go back with the last version that is **not** encrypted (the button does the same), and update from there on TP-Link's page:

| | first this one | after that, on TP-Link's page |
| --- | --- | --- |
| EAP245 **v3** | [5.3.2](https://support.omadanetworks.com/en/download/firmware/eap245/v3/) | 5.3.3 or newer |
| EAP245 **v1** | [1.4.0](https://support.omadanetworks.com/en/download/firmware/eap245/v1/) | |
| EAP225 **v3** | [5.2.2](https://support.omadanetworks.com/en/download/firmware/eap225/v3/) | 5.2.3 or newer |
| EAP225 **v4** | [5.2.2](https://support.omadanetworks.com/en/download/firmware/eap225/v4/) | 5.2.3 or newer |

1. Download that version, for exactly your hardware version (see the label). The zip file is fine as it is.
2. On the access point's web page: *Firmware*, *Install a file*, choose it. The page says what it is, and refuses a file for another model, a damaged one, or
   an encrypted one. Press **Update**, and go on as after the button above.

OpenWrt describes the same way, with the file converted by hand, for the
[EAP245 v3](https://openwrt.org/toh/tp-link/eap245_v3), and [others](https://forum.openwrt.org/t/tp-link-eap225-back-to-original-firmware/129626) did it on an EAP225.

**Can the web page not be reached?** The EAP245 **v3** has a [recovery mode](https://support.omadanetworks.com/en/document/13072/) of TP-Link that works
before the image starts: give a computer the address 192.168.1.100, mask 255.255.255.0, connect it by cable, hold the reset button while you connect the
power, and open `http://192.168.1.1`. Older ones ask for the file by TFTP instead:
[Tftpd64](https://pjo2.github.io/tftpd64/) on that same computer, the firmware renamed to `EAP245v3_up.bin`. The others do not have it; use
the rescue mode below, and then the web page.

## It starts, but cannot be reached

OpenWrt's rescue mode works also when the settings are wrong. A computer with address 192.168.1.100, mask 255.255.255.0, on the same cable. Power on;
as soon as the light flashes orange, press the button briefly, several times, until it flashes very fast (not earlier: with the button held at power on,
TP-Link's recovery starts instead). Then, with the file for your version ([v3][eap245v3-update.bin], [v1][eap245v1-update.bin]):

    ssh-keygen -R 192.168.1.1
    scp -O eap245v3-update.bin root@192.168.1.1:/tmp/
    ssh root@192.168.1.1
    sysupgrade -n /tmp/eap245v3-update.bin

## Build

`./build.sh` makes the images, and `../release.sh` a new version for everybody ([how](../UPDATES.md#making-a-new-version)). The program on the access point is unifi-openwrt with
[`unifi-openwrt.patch`](unifi-openwrt.patch); in a copy with that patch, `go test ./...` runs its tests. What is in the images, and its source: [SOURCES.md](../SOURCES.md).

[eap245v3-install.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap245/eap245v3-install.bin
[eap245v3-update.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap245/eap245v3-update.bin
[eap245v1-install.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap245/eap245v1-install.bin
[eap245v1-update.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap245/eap245v1-update.bin
