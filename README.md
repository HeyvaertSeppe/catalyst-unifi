# Cisco Catalyst and TP-Link EAP in UniFi

Software that makes devices of other brands appear in your own **UniFi Network** controller: you adopt them, see their ports or Wi-Fi clients, and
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

When there is a new version here, the web page of your device says so, and UniFi shows its **Update** button. Press either one, and the device fetches the new
version from this repository and installs it. On the page of each device you can turn that off, or let it install new versions by itself at night.
See [UPDATES.md](UPDATES.md).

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
