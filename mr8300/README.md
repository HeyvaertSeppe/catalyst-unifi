# Project UniFied: Linksys MR8300 as a UniFi gateway and access point

An image that turns a Linksys MR8300 into **two UniFi devices in one box**:

| In UniFi | What it is | Why this one |
| --- | --- | --- |
| **Gateway Max** | the five network ports and the routing | the UniFi gateway with the same ports: one for the internet, four for your network, and each of those four gets its own VLANs |
| **Access Point XG** (some lists say *UAP XG*) | the Wi-Fi | the UniFi Wi-Fi 5 access point with the same three radios: one on 2.4 GHz, two on 5 GHz |

Everything runs on the router itself: OpenWrt 25.12.7, [unifi-openwrt](https://github.com/antoniocosta/unifi-openwrt) (GPL-2.0-or-later) for the Wi-Fi, and the gateway of this project.
No software of Ubiquiti or Linksys is in it.

> **Status: installs on a real MR8300** (from Linksys's firmware 1.1.10.210186), and its web page works there. **The rest is only tested in a simulation so far:** a virtual router with five ports and three
> simulated radios, against a real UniFi Network 10.6. That is the self-test, taking over by moving two cables, adopting both halves, VLANs per port, Wi-Fi networks on a VLAN, forgetting, and going back.
> Reading the settings of a gateway is also tested with a real UniFi OS Server 6.0. Not known yet: the real radios, lights and speed, and an update on a real one.
> **Keep your present gateway** until this one has worked for some days, and tell how it went in an issue.

**What you do, in short:** [A. install it at your desk](#a-install) → [B. test it, nothing changes in your network](#b-test-it-first) → [C. let it take over](#c-take-over-from-your-gateway), some seconds
without internet → [D. adopt it](#d-adopt). [Going back](#back-to-your-old-gateway) is putting two cables back.

The ports at the back, from left to right: *Ethernet* **1, 2, 3, 4** (blue) are LAN 1 to LAN 4, and the yellow one is **Internet**.

## A. Install

At your desk, with a computer on a cable. Your network does not notice anything.

1. **Download** [`mr8300-install.bin`][mr8300-install.bin].
2. Put the cable of the computer in port **1** of the MR8300, **nothing in the Internet port**, and open `http://192.168.1.1`. Sign in, or go through Linksys's setup first.
   (Has your home network addresses of 192.168.1.x too? Turn the Wi-Fi of the computer off for a while.)
3. Open **`https://192.168.1.1/fwupdate.html`** (type `https://`; the browser warns about the certificate: go on, it is your own router). If it asks, sign in with **admin** and the password of the router.
   Choose the file, and start the update. It says that it does not know the name of the file: go on.
   The usual page, *Connectivity, Basic*, has no manual update in newer versions of Linksys's firmware: it only offers *Automatic* and *Check for Updates*. [Does the address not open?](#problems)
4. **Leave it alone for ten minutes.** It restarts twice. In between, `http://192.168.1.1` tells what it is doing. When the light is steady amber it is ready.
5. Open **`http://192.168.77.1`**, and sign in with **admin** / **admin**. It asks for a password of your own at once. (No page? Take the cable out of the computer and put it back.)

Never install [`mr8300-update.bin`][mr8300-update.bin] or another recent OpenWrt from Linksys's page: its boot program reads too little of it, and the router would not start. The installer sets that right first.

Does it have OpenWrt already? Then install the same file by SSH: `sysupgrade -n -F /tmp/mr8300-install.bin`.

## B. Test it first

Without adopting anything, and without changing anything in your network. The MR8300 is then an ordinary device behind your present gateway.

1. Put a cable from your network (a switch, or a free LAN port of your gateway) into the yellow **Internet** port of the MR8300.
2. Put a computer in port **1**, open `http://192.168.77.1`, and go to **Test it**. Press **Start**.
3. It makes two test Wi-Fi networks and a test VLAN, and shows a list with what works. Try these three; the lines turn green by themselves:

| Try | What must happen |
| --- | --- |
| a computer in each of the ports 1, 2 and 3 | it gets an address 192.168.77.x, and the internet works |
| the computer in port **4** | it gets an address 192.168.**78**.x: that port is in another VLAN |
| your phone on `MR8300-test`, then on `MR8300-test-VLAN` (the password is on the page) | the first gives 192.168.77.x, the second 192.168.78.x; internet on both |

4. Press **Listen for Wi-Fi**: every radio must hear networks in the neighbourhood.
5. All green? **Stop the test.**

- **5 GHz is not there at once.** On many channels the law wants the router to listen for radar first. That takes a minute, on a few channels ten.
- **Your own network uses 192.168.77.x**, or the page says *The internet side has the same network*? Choose another *Address of this router* under **Settings, Start settings**, for example 10.77.0.1/24.
- **UniFi already shows a Gateway Max and an Access Point XG**, ready to adopt. That is right: it found your controller. **Do not adopt them yet.** UniFi has one gateway per site, and that is still your old one.
- **Do you also want to see it adopted before you take over?** That works in a *separate site*, and your own site stays as it is:
  1. Make a new site in UniFi. In that site, give the network *Default* an address that your own network does not use, for example `10.88.0.1/24`.
  2. Adopt the Gateway Max and the Access Point XG there. (They are not in the list? Fill in the address of the controller on the page of the MR8300, under **Settings**.) After a few minutes the MR8300 is on the
     new address, `http://10.88.0.1`, and you can try VLANs, ports and Wi-Fi.
  3. When you have seen enough: remove both in that site, and press **Back to the start settings** under **Take over**.

## C. Take over from your gateway

The MR8300 reads the settings of your present gateway from your UniFi controller, shows them, and uses them. It works from the moment that the cables are in, also without UniFi. For a USG, and
for every other gateway that UniFi manages.

**Before**, while your network just goes on:

1. Leave it connected as in the test: its **Internet** port to your network.
2. On its page, **Take over**: fill in the address of your controller, and the name and password of an administrator (a *local* account, not the one of ui.com; the password is used once and not kept). Press **Read the settings**.
   This works with UniFi Network on a computer, UniFi OS Server and UniFi consoles; the router finds out which one it is.
3. **Look through the list.** It shows what it takes over: the internet connection, networks and VLANs, DHCP with fixed addresses, port forwards, routes, firewall rules, local names, and what goes on which port.
   Under it stands what comes from UniFi only after the adoption, and what this router cannot do. PPPoE? If it could not read the password of your provider, it asks for it.
4. Press **Get ready**. Nothing changes yet.

**The moment itself**, some seconds to a minute without internet:

5. Pull the cable out of the **Internet** port of the MR8300. That is the sign: it takes the settings, and the addresses, of your old gateway.
6. Take the cable of your **modem** out of the old gateway, and put it in the **Internet** port.
7. Take the cable of your **network** (the switch) out of the old gateway, and put it in port **1**. All VLANs are on that port, as on the LAN port of a USG.
8. Open its page at the address that your gateway always had, for example `http://192.168.1.1`. *Take over* now shows whether the internet works.

Your switches, access points and Wi-Fi go on during all of this: only the way to the internet, and between your networks, is gone for a moment. Existing calls and downloads stop. The MR8300 also takes the
MAC address of the old gateway on the internet side, because many modems only talk to the device that they know.

**No internet after two minutes?** Take the power off the modem for ten seconds. Still nothing? Put both cables back in the old gateway: your network is as it was.

Leave the old gateway in its place, **without cables**, until you are satisfied.

## D. Adopt

Take your time; the network already runs.

1. In UniFi, *UniFi Devices*: choose the old gateway, and **Remove** (or *Forget*) it. Your networks, firewall rules and port forwards stay: they belong to the site.
2. Press **Adopt** at the **Gateway Max**, and wait until it is *Online*. UniFi now sends its settings, also the firewall policies that the router could not read itself. If nothing differs, you notice nothing.
3. Press **Adopt** at the **Access Point XG**. Your Wi-Fi networks come from UniFi.

The light turns blue. If settings from UniFi would cut the router off from the controller, it takes them back by itself, and says so on its page.

**VLAN per port:** *UniFi Devices, Gateway Max, Ports*: choose a port, then *Native VLAN* and *Tagged VLAN Management*. The page of the router, *Ports*, shows what each port has.

## Back to your old gateway

- **Before the adoption:** put both cables back in the old gateway. That is all. On the MR8300, *Take over*, **Back to the start settings**.
- **After the adoption:** put both cables back, remove the Gateway Max and the Access Point XG in UniFi, and adopt the old gateway again. It has the settings from UniFi within some minutes. If UniFi says that
  it is managed by another one, hold its reset button for ten seconds first.

## The web page

`http://<address of the router>`, user **admin** and your password; after the adoption the device login of UniFi (*Device SSH Authentication*) too.

| | |
| --- | --- |
| Overview | internet, both halves in UniFi, Wi-Fi, clients |
| Ports | each port: link, speed, its own network and the VLANs on it |
| Networks | networks, addresses, DHCP, and the devices in them |
| Test it, Take over | parts B and C of this guide |
| Firmware | [new versions](#updates), [installing a file by hand](#update-by-hand), [back to Linksys](#back-to-linksyss-firmware) |
| Settings | the controller (found by itself, or an address of your choice), start settings, updates, password, restart, back to the first settings |
| Log | what it is doing |

By SSH (`ssh root@<address>`, same password): `unifi status`, `gateway status`, `unifi log`, `unifi <address of the controller>`, `unifi auto`.

## What to expect

**Comes from UniFi and works**, tried in the simulation: networks and VLANs, VLANs per port, DHCP with fixed addresses, local DNS names, port forwards, static routes, firewall rules and groups, guest and isolated networks,
blocking devices, Wi-Fi with WPA2/WPA3, hidden, guest and on a VLAN, channels, power, statistics and clients.

**Made and accepted by the programs that must run it, but not tried with real traffic:** PPPoE, a VLAN or a fixed address on the internet side, IPv6, UPnP, dynamic DNS, smart queues, WireGuard, OpenVPN, L2TP, IPsec, and Wi-Fi with a login per person (WPA2 Enterprise).

**Does not work:** intrusion detection (IDS/IPS: too heavy for this hardware), a second internet connection, a guest portal, the names of apps in the traffic statistics, `config.gateway.json`, meshing, WPA3 Enterprise, the
debug terminal, and the USB port. UniFi may show these anyway, because a real Gateway Max has them.

- **It cannot run the controller itself** (UniFi OS or UniFi Network). It has a 32-bit processor, 512 MB of memory and 256 MB of storage; UniFi OS Server wants a 64-bit one and 20 GB of storage. Keep the controller
  where it is, or on a small computer. The MR8300 goes on when that is off.
- **It is a router of 2019.** Expect less than the 2.5 Gbps that UniFi shows for a Gateway Max: the ports are 1 Gbps. How fast it is with a firewall and VLANs is not measured on a real one.
- **Networks can reach each other**, as is normal in UniFi, unless you isolate them or make firewall rules. Between taking over and adopting, only the older kind of firewall rules is used, not the newer *zones*.
- **UniFi's *Update* button** is only at the Access Point XG, and updates both halves: it is one box.
- **It works without the controller**, also after a power cut: it keeps the last settings.

## The light

| | |
| --- | --- |
| amber, flashing | starting; or, once adopted, UniFi does not answer yet |
| amber | ready, waiting to be adopted |
| blue | adopted and running |
| blue, flashing fast | *Locate* |
| amber and blue in turn, or together | a new version is being written: do not unplug it |
| red, flashing fast | *Reset* was held long enough: let go. While starting: OpenWrt's rescue mode, restart it without touching a button |

## Updates

By themselves. When there is a new version here, the page of the router says so, and UniFi shows its *Update* button at the Access Point XG. Press either one. **Internet and Wi-Fi are gone for about four minutes**;
password, adoption and settings stay. On the page, *Settings*, you choose: tell me (how it starts), install by itself at night, or no updates. [How it works, and what it sends](../UPDATES.md).

### Update by hand

Without internet on the router, or when you turned updates off:

1. **Download** [`mr8300-update.bin`][mr8300-update.bin].
2. On the page of the router: **Firmware**, *Install a file*, choose the file. The router checks it, and shows what it is.
3. Leave *Keep the settings* on, and press **Update**. Wait four minutes; the page comes back by itself.

Not [`mr8300-install.bin`][mr8300-install.bin]: that one is only for the first time, and would erase everything.

## Back to Linksys's firmware

1. Remove both devices in UniFi, and take the router out of your network.
2. Download the firmware for the MR8300 [from Linksys](https://support.linksys.com/kb/article/583-en/) (an `.img` file). It is not in this repository.
3. On the page of the router: **Firmware**, *Install a file*, choose that file, and press the button. After five minutes it is an ordinary Linksys again, at `http://192.168.1.1`.

## Problems

- **`/fwupdate.html` does not open.** Try it with `http://` in front. Or sign in on Linksys's usual page, scroll to the very bottom, and click on the small link **CA**. *Connectivity* then has a **Choose File**
  button too. A router that has never been set up can answer on `https://192.168.1.1:52000/fwupdate.html`.
- **Linksys's page does not accept the file.** Nothing has changed on the router. Try once more with another browser, and with the file under its own name. Still not? Then go by way of OpenWrt's own, smaller file:
  1. Install [OpenWrt 22.03.7 for the MR8300](https://downloads.openwrt.org/releases/22.03.7/targets/ipq40xx/generic/openwrt-22.03.7-ipq40xx-generic-linksys_mr8300-squashfs-factory.bin) on the same page. **Not a newer
     version:** that would not start. Wait five minutes.
  2. In the folder with the file of this project, on your computer (there is no password yet):

         scp -O mr8300-install.bin root@192.168.1.1:/tmp/
         ssh root@192.168.1.1 sysupgrade -n -F /tmp/mr8300-install.bin

  3. Go on with step 4 of the installation.
- **`http://192.168.1.1` says *Stopped, and nothing more is written*.** The sentence after it says why. It is a small OpenWrt now, and safe. Restart it to try again.
- **It says *the router started this installer again*.** The real system was written, but did not start, and the router went back by itself: it has two places for a system. With `ssh root@192.168.1.1` (no password) you
  can try again: `rm /etc/mr8300-tried`, then `reboot`. The same again? `fw_printenv kernsize` must say `500000`; put what `logread` says in an issue.
- **It does not start any more after an update.** Turn it off and on some times, each time off again after about ten seconds. After some failed starts Linksys's boot program takes the system in the other place.
- **You forgot the password, or cannot reach it.** With the router on, hold *Reset* at the back with a paper clip until the light flashes red, some five seconds, and let go. Everything is as after the installation: `http://192.168.77.1`, admin / admin.
- **UniFi does not show it.** Is the controller in another network than the router looks in? Fill in its address: *Settings*, or `unifi <address>`.
- **UniFi says *Adoption failed* at the Gateway Max.** Is the old gateway still in that site? Remove it first.
- **The Gateway Max is adopted, but the page says that its settings are not used**, with the name of a network. The Internet port is still in your old network. Do part C, the cables, first.
- **`REMOTE HOST IDENTIFICATION HAS CHANGED`** with SSH, after you put it in the place of the old gateway: that is right, it is another device on that address. On your computer: `ssh-keygen -R <address>`.
- **A web browser warns about the certificate of your controller.** The MR8300 does not check that certificate when the controller has a private address (10.x, 172.16 to 31, 192.168.x), because it is one that the controller made
  itself. Read the settings only in a network that you trust.

## How it was made

`build.sh` builds the images: `agent/` is the gateway half (Python), `files/` its services, `unifi-openwrt.patch` the changes to the access point half (on top of [`../eap245/unifi-openwrt.patch`](../eap245/unifi-openwrt.patch)),
and `installer/` the small system that Linksys's page installs. `python3 tests/test_mr8300.py` tests the gateway half. What is in the images, with licences: `dist/mr8300/mr8300-components.txt` and [SOURCES.md](../SOURCES.md).

Thanks to the people who found out how this router works: [OpenWrt](https://openwrt.org/toh/linksys/mr8300), and [Leo's notes](https://leo.leung.xyz/wiki/Linksys_MR8300).

[mr8300-install.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/mr8300/mr8300-install.bin
[mr8300-update.bin]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/mr8300/mr8300-update.bin
