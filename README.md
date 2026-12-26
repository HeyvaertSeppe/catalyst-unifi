<h1>
<picture>
<source media="(prefers-color-scheme: dark)" srcset="logo/project-unified-dark.svg">
<img src="logo/project-unified.svg" alt="Project UniFied" height="60">
</picture>
</h1>

**Cisco Catalyst and TP-Link EAP in UniFi.** Project UniFied makes devices of other brands appear in your own **UniFi Network** controller: you adopt them, see their ports or Wi-Fi clients, and
set them up there. It runs **on the device itself**, so there is no extra computer. Every device finds your controller by itself, has a web
page of its own, and gets new versions from here.

| Your device | In UniFi it is a | Guide | How far it is |
| --- | --- | --- | --- |
| Cisco Catalyst **2960-X** (PoE models) | USW-Pro-48-PoE | [`2960x/`](2960x/README.md) | in use on a real switch; the web page and updates were only tried with a simulation |
| Cisco Catalyst **3650** | USW-Pro-48-PoE or USW-Pro-HD-24-PoE | [`3650/`](3650/README.md) | only tried with a simulated switch |
| TP-Link **EAP245** v1, v3 | UAP-AC-Pro | [`eap245/`](eap245/README.md) | experimental: tried in a simulation, not yet confirmed on real ones |
| TP-Link **EAP225** v3, v4 | UAP-AC-LR | [`eap225/`](eap225/README.md) | the same |

All of them were adopted and set up by a real UniFi Network 10.6. Read the *Status* in the guide of your device, begin with one that you can do
without for a while, and keep the way back at hand that the guide describes.

- **On the switches**, IOS stays as it is. The agent is a script beside it, and nothing changes on your ports until you allow it.
- **On the access points**, OpenWrt takes the place of TP-Link's firmware. One button on the page puts [TP-Link's firmware back](eap245/README.md#back-to-tp-links-firmware).

## Install

Open the guide of your device; it takes three or four steps. The files are in [`dist/`](dist). On GitHub, open a file and use *Download raw file*.

## Updates

Every device can update itself from this repository. **You choose how**, for each device, on its own web page under **Settings, Updates**:

| Choice | What it does | Who starts an update |
| --- | --- | --- |
| **Tell me here and in UniFi** (how it starts) | looks for a new version a few times a day; shows it on its web page, and as UniFi's **Update** button | you, with one of those two buttons |
| **Install new versions by itself** | the same, and installs it between 3 and 5 at night | the device |
| **No updates** | looks for nothing, downloads nothing, installs nothing. UniFi shows no update, and when UniFi asks for one anyway, the device refuses | nobody |

During an update a switch goes on working; an access point restarts, and its Wi-Fi is gone for about four minutes. Settings and adoption stay.

### With the button

- **On the web page:** *Settings* on a switch, *Firmware* on an access point. **Check now** looks at once, **Update** installs.
- **In UniFi:** *UniFi Devices*, click *Update Available* at the device. UniFi names a version of Ubiquiti there; what is installed is always the one from here.

### Automatic

Choose **Install new versions by itself**. The device uses its own clock, so the time and the time zone must be right.

*Devices also update by themselves with the first choice, if you turned on automatic updates in UniFi:* then UniFi presses the button. To decide yourself, turn that off in UniFi
(*Settings, Control Plane, Updates*), or choose **No updates**.

### By hand, without internet

This always works, also with **No updates**. Take the new files from [`dist/`](dist):

| Device | What to do |
| --- | --- |
| Access point | web page, *Firmware, Install a file*: choose the `-update.bin` for your model |
| Catalyst 3650 | put `unifi3650.tar` and `install.tcl` on the USB stick, and type `tclsh usbflash0:install.tcl` |
| Catalyst 2960-X | copy `install.tcl` and `unifi2960x.tcl` to the switch, and type `tclsh flash:install.tcl` |

### With commands

| | Is there a new one? | Install it | Choose |
| --- | --- | --- | --- |
| Catalyst 2960-X | `unifi update` | `unifi update install` | `unifi update offer`, `auto` or `off` |
| Catalyst 3650, after `guestshell run python /flash/unifi3650/agent/` | `ctl.py update` | `ctl.py update install` | `ctl.py update offer`, `auto` or `off` |
| Access point, by SSH | on the web page | on the web page | `uci set unifi-openwrt.main.update=off; uci commit unifi-openwrt` (or `offer`, `auto`) |

### It does not work?

- **No update is shown:** your device has the newest version ([the list](dist/versions.txt)), or updates are off. *Check now* on its page tells you which.
- **It cannot reach GitHub:** the device itself needs the internet and the right time. On a 2960-X, `unifi update` shows what IOS says about it. Update by hand meanwhile.
- **The file "does not match the list of versions yet":** there was a new version minutes ago. Try again a little later.
- **The first time:** a device with an older version than 1.0.0 (2960-X: 2.4.0) cannot update itself yet. Install the newest one by hand, once.
- **The new version does not work:** a switch puts the one before back by itself. For an access point, see the rescue mode in [its guide](eap245/README.md).

[UPDATES.md](UPDATES.md) has the rest: how it works inside, what is sent, taking updates from a copy of your own, and how to make a new version.

## Good to know

- **Not made, endorsed or supported by Ubiquiti, Cisco, TP-Link or OpenWrt.** Their names are only used to say what this works with. A new version of UniFi can
  break it at any time. Do not ask them for help with a device that runs this.
- **No warranty.** Installing other firmware can make an access point useless, and may end its warranty. A wrong setting can cut you off from a switch.
- **No software of Ubiquiti, Cisco or TP-Link is in this repository**, and none is needed. For the way back, an access point downloads TP-Link's firmware from
  TP-Link's own server, when you press that button.
- **Nothing about you or your network is reported to anybody.** What a device asks on the internet is the list of versions here (you can turn that off), the files that
  you install, and on an access point the time, from OpenWrt's time servers.
- **Whoever can write in this repository can change the devices that take updates from it.** If that is not for you, turn updates off, or
  [take them from a copy of your own](UPDATES.md#from-a-copy-of-your-own).

## Licence

GPL-3.0 for everything here ([LICENSE](LICENSE)), except the changes to unifi-openwrt and the access point images, which are GPL-2.0-or-later and what
OpenWrt consists of. [NOTICE](NOTICE) says what was used from whom, and [SOURCES.md](SOURCES.md) where the source code of the images is.

## Development

    release.sh                 makes a new version; see UPDATES.md
    agent/                     the agent of the 3650, and the web page of both switches
    2960x/  eap245/            the agent of the 2960-X, and the image for the access points
    tests/                     pretend switches and a pretend controller; each guide says how to run them
