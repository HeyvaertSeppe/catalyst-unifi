# TP-Link EAP225 as a UniFi access point

The same as for the [EAP245](../eap245/README.md): OpenWrt 25.12.7 with [unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt)
(GPL-2.0-or-later), on the access point itself, no Ubiquiti software. UniFi sees it as a **UAP-AC-LR**, the model with the same speeds: 450 Mbps on
2.4 GHz and 867 Mbps on 5 GHz.

> **Status: not tried on an EAP225 yet.** What was tested: the same software in a virtual machine with simulated radios was adopted by a real UniFi
> Network 10.6 as a UAP-AC-LR, went online and got its Wi-Fi networks; and the first start of both files with the settings OpenWrt makes for the v3 and
> the v4. The EAP225's own radios, light and network chip were not tested.
> Begin with one that you can do without for a while, and have TP-Link's firmware for exactly your version at hand before you start.

## Which one do you have?

Look at the label on the back. **Take exactly the file for that version.** TP-Link's page also accepts the wrong one of these two, and that leaves the
access point [dead](https://forum.openwrt.org/t/eap225-v3-no-dhcp-after-openwrt-24-10-upgrade/237385): they have different network chips.

| | |
| --- | --- |
| **v3**, v3.20 | `eap225v3-install.bin` |
| **v4**, v4.20 | `eap225v4-install.bin` |
| v5 | **do not install**: other hardware, OpenWrt does not support its Wi-Fi |
| v1, v2, Outdoor, Wall | not here |

**Then look at the firmware version** on TP-Link's page. OpenWrt [warns](https://openwrt.org/toh/tp-link/eap225) that installing from version
**5.1.1** breaks the access point: update to TP-Link's 5.1.11 first.

## Install

1. **Reset it** (hold the button for some 10 seconds), open `http://<address>`, set a user name and password, and turn on **SSH** under
   *Management*.
2. **Allow the image**, with the user name from step 1 (not `root`), and leave that window open:

       ssh -o HostKeyAlgorithms=+ssh-rsa <user>@<address>
       cliclientd stopcs

   TP-Link's firmware has only an old type of key. Without the option, `ssh` says *no matching host key type found. Their offer: ssh-rsa,ssh-dss*.
   Another message? *no matching key exchange method*: add `-o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1`.
   *no matching cipher*: add `-o Ciphers=+aes128-cbc,3des-cbc`.
3. **Install**: on the web page, *System, Firmware Update*, choose the file for your version. Wait five minutes. Do not cut the power.
4. **Connect it to UniFi**: the light is steady orange now. Find its address (it is called `EAP225`), then

       ssh-keygen -R <address>     # on your computer: forget the key of TP-Link's firmware
       ssh root@<address>
       passwd                      # it has no password yet: set one now
       unifi 10.1.2.219            # the address of your UniFi controller

   Does `ssh` say *REMOTE HOST IDENTIFICATION HAS CHANGED*? That is normal after installing: the new software makes its own key, and your computer
   still knows the old one for this address. The first line above solves it; then answer `yes`. The same after `sysupgrade -n`, and each time
   you start the rescue mode (`ssh-keygen -R 192.168.1.1`). If you did none of these, find out first what has that address.

   Does `ssh root@<address>` say *Their offer: ssh-rsa,ssh-dss* here? Then TP-Link's firmware is still on it (go back to step 2), or it is the
   address of another device. The new image does not need the option.

   Press **Adopt** in UniFi, *UniFi Devices*.

The light, the commands, what works, and what to do without an address are as in the [guide for the EAP245](../eap245/README.md). To update, or from
the rescue mode: `sysupgrade -n` with the `-update.bin` for your version. It has one network socket.
