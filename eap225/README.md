# Project UniFied: TP-Link EAP225 as a UniFi access point

The same as for the [EAP245](../eap245/README.md): OpenWrt 25.12.7 with [unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt)
(GPL-2.0-or-later), on the access point itself, no Ubiquiti software. UniFi sees it as a **UAP-AC-LR**, the model with the same speeds: 450 Mbps on
2.4 GHz and 867 Mbps on 5 GHz.

> **Status: not confirmed on an EAP225 yet.** What was tested: the same software in a virtual machine with simulated radios found a real UniFi
> Network 10.6 by itself, was adopted by it as a UAP-AC-LR, went online and got its Wi-Fi networks; and the first start of both files with the settings
> OpenWrt makes for the v3 and the v4. The EAP225's own radios, light and network chip were not tested.
> Begin with one that you can do without for a while, and have TP-Link's firmware for exactly your version at hand before you start.

## Which one do you have?

Look at the label on the back, and press the name of the file to download it. **Take exactly the file for that version.** TP-Link's page also accepts the wrong one of these two, and that leaves the
access point [dead](https://forum.openwrt.org/t/eap225-v3-no-dhcp-after-openwrt-24-10-upgrade/237385): they have different network chips.

| | |
| --- | --- |
| **v3**, v3.20 | [`eap225v3-install.bin`][eap225v3-install.bin] |
| **v4**, v4.20 | [`eap225v4-install.bin`][eap225v4-install.bin] |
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
3. **Install**: on the web page, *System, Firmware Update*, choose the file for your version: [v3][eap225v3-install.bin] or [v4][eap225v4-install.bin]. Wait five minutes. Do not cut the power.
4. **Adopt it.** Within some two minutes the light is steady orange, and the access point is in UniFi under *UniFi Devices*: press **Adopt**.
   It has found your controller by itself, whatever addresses your network uses.

Then open `http://<address>` once, user **admin**, password **admin**, and choose a password of your own. On this page you also set
the controller by hand, choose how it gets updates, or go back to TP-Link's firmware with one button.

## Update by hand

It [updates itself](../eap245/README.md#updates) from its web page, or with UniFi's *Update* button. Without internet, or with *No updates*, do this:

1. Download the file for your version, by pressing its name. It is always the newest.

   | | |
   | --- | --- |
   | EAP225 **v4** | [`eap225v4-update.bin`][eap225v4-update.bin] |
   | EAP225 **v3** | [`eap225v3-update.bin`][eap225v3-update.bin] |

2. Open `http://<address of the access point>`, sign in, and go to *Firmware*, *Install a file*. Choose the file that you downloaded.
3. The page says what it is, and refuses a file for another model or a damaged one. Leave *Keep the settings and stay adopted in UniFi* on, and press **Update**.
4. Wait four minutes and do not cut the power. The adoption, the password and the settings stay. *Firmware* then shows the new version.

Can the page not do it, because the image is so old that it has none? By SSH:

    scp -O eap225v4-update.bin root@<address>:/tmp/
    ssh root@<address>
    echo /etc/unifi-openwrt/ >> /etc/sysupgrade.conf      # keeps the adoption
    sysupgrade /tmp/eap225v4-update.bin

## More

As in the guide for the EAP245:

- [The controller is in another network](../eap245/README.md#how-it-finds-the-controller)
- [The web page](../eap245/README.md#the-web-page) and [SSH](../eap245/README.md#ssh), with *REMOTE HOST IDENTIFICATION HAS CHANGED*
- [**Updates**](../eap245/README.md#updates): on its web page, or with UniFi's *Update* button
- [**Back to TP-Link's firmware**](../eap245/README.md#back-to-tp-links-firmware): one button on the web page, under *Firmware*
- [What works](../eap245/README.md#what-to-expect), [the light](../eap245/README.md#the-light), [no address](../eap245/README.md#no-address),
  [the rescue mode](../eap245/README.md#it-starts-but-cannot-be-reached)

The EAP225 has one network socket. What is in the images, and its source: [SOURCES.md](../SOURCES.md).

[eap225v3-install.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap225/eap225v3-install.bin
[eap225v3-update.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap225/eap225v3-update.bin
[eap225v4-install.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap225/eap225v4-install.bin
[eap225v4-update.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/eap225/eap225v4-update.bin
