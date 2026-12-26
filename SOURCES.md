# The source code of what is in `dist/`

## Switches

`unifi3650.tar`, `install.tcl`, everything in `dist/2960x/`, and the two zips with them are scripts: the files are their own source, made from [`agent/`](agent), [`installer/`](installer) and
[`2960x/`](2960x) by `build.sh` and `2960x/build.sh`.

## Access point images

The files in `dist/eap245/` and `dist/eap225/` consist of:

| Part | Licence | Source |
| --- | --- | --- |
| **OpenWrt 25.12.7**, unchanged packages of OpenWrt's own builds, put together with its ImageBuilder | mostly GPL-2.0, see the list per image | below |
| **unifi-openwrt** (the program `uow`), at commit [`b19a8e0`](https://github.com/antoniocosta/unifi-openwrt/tree/b19a8e0) | GPL-2.0-or-later | that commit, and our changes in [`eap245/unifi-openwrt.patch`](eap245/unifi-openwrt.patch) |
| The Go library, `golang.org/x/crypto` v0.59.0 and `golang.org/x/sys` v0.50.0, inside `uow` | [BSD-3-Clause](licenses/go-BSD-3-Clause.txt) | [go.dev](https://go.dev/dl/), [x/crypto](https://pkg.go.dev/golang.org/x/crypto@v0.59.0), [x/sys](https://pkg.go.dev/golang.org/x/sys@v0.50.0) |
| Settings and small scripts | GPL-2.0-or-later | [`eap245/files/`](eap245/files) |
| **Firmware of the Wi-Fi chip** (`ath10k-board-...`, `ath10k-firmware-...-ct`), which runs on the chip and is not part of the programs above | [Qualcomm Atheros](licenses/ath10k-firmware.txt); the *community* version of [Candela Technologies](https://www.candelatech.com/ath10k.php), which allows the same uses | none is published |

`eap245/build.sh` makes the images out of these again. The list of every package with its exact version and licence is beside each image: `dist/eap245/eap245v3-components.txt` and so on.

**The source of the OpenWrt packages**, for these versions:

    git clone -b v25.12.7 https://github.com/openwrt/openwrt && cd openwrt
    curl -o feeds.conf https://downloads.openwrt.org/releases/25.12.7/targets/ath79/generic/feeds.buildinfo
    curl -o .config    https://downloads.openwrt.org/releases/25.12.7/targets/ath79/generic/config.buildinfo
    ./scripts/feeds update -a && ./scripts/feeds install -a && make defconfig
    make download                         # everything goes to dl/; or make, to build it all

The part after `~` in a version is the commit of that package's own repository. A package that is newer than 25.12.7 comes from the branch `openwrt-25.12` of the same repositories.
OpenWrt keeps the original archives on [sources.openwrt.org](https://sources.openwrt.org/).

**Can you not get the source of something in these images?** Open an issue in this repository. You get it, at no charge, for as long as an image is offered here and
at least three years after that.
