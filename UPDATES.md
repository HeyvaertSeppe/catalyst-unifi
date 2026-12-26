# How updates work

*How to use them, automatic, by hand or not at all: see [Updates](README.md#updates) on the front page.*

This repository is all there is: no server, no GitHub Actions, no Releases page. The newest files are in [`dist/`](dist), and
[`dist/versions.txt`](dist/versions.txt) has one line per device: its version, the size and hashes of the file, and what is new.

1. A device reads that list, some minutes after it starts and then a few times a day (a 2960 once a day).
2. Is the number higher than its own? Then its **web page** says so, and it tells UniFi that it is out of date, so UniFi shows its **Update** button.
3. You press *Update*, on the page or in UniFi. The device fetches the file, compares size and hash with the list, and installs it.
4. It reports the new number, and the button in UniFi is gone.

| | Where to choose | What happens at an update |
| --- | --- | --- |
| Access points | page, *Settings* | it restarts; Wi-Fi is gone for about four minutes. Password, adoption and settings stay |
| Linksys MR8300 | page, *Settings* | it restarts; internet and Wi-Fi are gone for about four minutes. Password, adoption and settings stay |
| Catalyst 3650 | page, *Settings*, or `ctl.py update` | the agent starts again. The network goes on |
| Catalyst 2960 | page, *Settings*, or `unifi update` | the same, within about five minutes |

There are three choices, for each device:

- **Tell me here and in UniFi.** How it starts.
- **Install new versions by itself**, between 3 and 5 at night, by the clock of the device.
- **No updates.** The device then asks the internet nothing, and UniFi shows no update. All ways to an update pass the same lock in the device: its page, UniFi's
  button, UniFi's automatic updates, the night, and the command line. Chosen while a download goes on, that one is not installed either. Only a file that you
  install by hand gets in, and on an access point the button back to TP-Link's firmware goes on working.
  (Version 1.0.0, on a 2960-X 2.4.0, still followed a command that UniFi sent without showing its button. From 1.0.1 and 2.4.1 it does not.)

## Good to know

- **UniFi shows a number of Ubiquiti in its dialog**, like *from 99.1.0 to 7.2.120*. That text cannot be changed from here. The device ignores what UniFi names, downloads
  nothing from Ubiquiti, and installs the version from here.
- **Versions in UniFi begin with 99**: version 1.0.0 is shown as 99.1.0. No device of Ubiquiti has such a number, so UniFi never thinks that this one is older
  than Ubiquiti's.
- **UniFi's own automatic updates** (*Settings, Control Plane, Updates*) press the same button. Turn them off if you want to decide, or choose *No updates* on the device.
- **Without internet**, or when the device cannot reach GitHub, everything goes on working. The guide of your device says how to update by hand.
- **When it goes wrong**: a file that does not match the list is not installed. A switch starts the new agent three times at most; if it never gets as far as reading
  the switch, the version before comes back, and the page says so. An access point has no second place for its image: for that, its guide has the rescue mode. The MR8300 has one, and its boot program goes back to it after some failed starts.
- **A device from before these versions** (a 2960-X with 2.3 or older, an access point image without *Software updates* on its page) needs the new
  files by hand once.
- **A Catalyst 2960 with an IOS before 15.2** has encryption that GitHub probably refuses. Update it [by hand](2960x/README.md#update-by-hand).
- **What is sent**: a plain HTTPS request to `raw.githubusercontent.com`. GitHub sees the internet address of your network, as with any website. No name, number or
  setting of the device goes along.
- **What it trusts**: the certificate of GitHub, and with that everybody who can write in the repository. The hashes only protect against damaged files. The 2960 leaves the
  check of the certificate to IOS; whether old versions of IOS also compare the *name* in it is not known, so on a network that you do not trust, choose *No updates*.

## From a copy of your own

Fork the repository, and let a device look there. The address ends with a `/`:

| | |
| --- | --- |
| Access points, by SSH | `uci set unifi-openwrt.main.update_url=https://raw.githubusercontent.com/<you>/<repository>/main/; uci commit; /etc/init.d/eap245-web restart; /etc/init.d/unifi-openwrt restart` |
| Linksys MR8300, by SSH | the same, but with `/etc/init.d/gateway-web restart` in the place of `/etc/init.d/eap245-web restart` |
| 3650 | `"update_url"` in `flash:unifi3650/state/config.json`, after `ctl.py stop` |
| 2960 | a line `source=https://raw.githubusercontent.com/<you>/<repository>/main/` in `flash:unifi2960x.set` |

## Making a new version

On a Linux computer with a copy of the repository:

    ./release.sh 2960x 2.5.0 "Shows the temperature of the power supply"
    git add -A && git commit -m "2960-X 2.5.0" && git push origin main

The script writes the number into the source, builds the files in `dist/` and writes the list. The push is the release: within a day the devices know. GitHub keeps files for
some minutes, so right after a push a device may say that a file does not match the list yet.

- `./release.sh ap 1.1.0 "..."` builds the four access point images: Linux, Go 1.26 or later, `make gawk rsync zstd python3`, and about ten minutes the first time.
- `./release.sh mr8300 1.1.0 "..."` builds the image for the router and its installer: the same tools, and `xz`.
- `./release.sh 3650 1.1.0 "..."` and `./release.sh 2960x 2.5.0 "..."` need Python 3 only. They share their web page and `install.tcl`, so after a change there release both.
- `install.tcl` fetches the file that `dist/versions.txt` names, for the switch it is on; a new one works with every later release.
- A new model: add it to `tests/models.py`, run the tests, and `python3 tests/models.py > MODELS.md`.
- `./release.sh check` says whether the files in `dist/` are the ones that the list promises, whether the two zips have the same ones, and whether every link in the guides leads somewhere.
- This repository was called `catalyst-unifi` until 26 December 2026. From access points and 3650 1.1.1 and 2960-X 2.5.1 on, devices ask the new name first and the
  old one when that is not there. Older versions only know the old name, for which GitHub keeps answering. **Never make a new repository with the old name**: that would
  cut them off.
- Numbers only go up. To take a version back, release the old code again under a higher number.
- **Try it on a device of your own first**, and protect the GitHub account with two-factor authentication: a push reaches every device that takes updates from it.
- The images are some 10 MB each and stay in the history of the repository, so do not release them for every small change.
