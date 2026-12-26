# Project UniFied: Catalyst 2960 in UniFi

*Another device? See the [overview](../README.md). For **every Catalyst 2960**: 2960, 2960G, Plus, S, SF, C, CG, CX, L, X and XR, with 8 to 48 ports. [All models](../MODELS.md).*

A script that runs **on the switch itself** and makes a Catalyst 2960 appear in UniFi Network as the UniFi switch closest to it, like a
USW-Pro-48-PoE for a 2960X-48LPS-L. You see ports, PoE watts, traffic and clients in UniFi, and set ports, VLANs and
[routing between VLANs](#let-the-switch-route-between-vlans) there. It finds your UniFi controller by itself, and in the place of Cisco's web page
the switch gets [a page of its own](#the-page-of-the-switch), in the style of UniFi. No extra computer, no change to IOS.

> **What was tested**
>
> | | On a real switch | With a simulated switch |
> | --- | --- | --- |
> | **2960X-48LPS-L** (IOS 15.2(7)E13) | **yes** | yes, with a real UniFi 10.6 |
> | Other 2960-X and 2960-XR | **not tested** | every model; one of them with a real UniFi 10.6 |
> | **2960 without X**: 2960, G, Plus, S, SF, C, CG, CX, L | **not tested** | every model; seven of them with a real UniFi 10.6 |
>
> The older ones without X work in another way inside, see [below](#a-2960-without-x). Nobody has started this on a real one yet, so it may well need a repair first. Begin with a switch that you can miss,
> with a console cable at hand, and tell us in an issue what happened. Finding the model and fetching the right version (new in 2.6) was only simulated, on the 2960-X too.

## What you need

- A Catalyst 2960 of any kind with `tclsh` in its IOS. On a 2960-X that is IOS 15.2(7)E or later; for an older switch take the newest IOS that Cisco has for it.
  Type `tclsh` in enable mode: a new prompt `(tcl)#` is good (`tclquit` leaves it), *Invalid input* means that this IOS cannot do it.
- About 1 MB free on the flash (`dir flash:`), and the right time (`show clock`; `ntp server pool.ntp.org` sets it).
- A UniFi controller that the switch can reach on port 8080. You do not have to know its address.
- A computer that reaches the switch over the network, or a USB stick that the switch accepts (many are not; see step 1).

## Install

1. **Download [`catalyst-2960.zip`][catalyst-2960.zip]** and unpack it. Copy two files from it, `install.tcl` and `unifi2960x.tcl`, to the flash of the switch.
   They are the same two for every 2960. Does the switch reach the internet, and is its IOS 15.2 or later? Then `install.tcl` alone
   will do: it fetches the other one itself. Choose one way:

   - **SCP**, if you sign in to the switch by SSH with a user of privilege 15. On the switch: `configure terminal`, `ip scp server enable`, `end`.
     Then on your computer (Windows, Mac or Linux), in the folder with the two files, one command per file:

         scp -O -oHostKeyAlgorithms=+ssh-rsa -oKexAlgorithms=+diffie-hellman-group14-sha1 install.tcl <user>@<switch>:flash:install.tcl
         scp -O -oHostKeyAlgorithms=+ssh-rsa -oKexAlgorithms=+diffie-hellman-group14-sha1 unifi2960x.tcl <user>@<switch>:flash:unifi2960x.tcl

     *unknown option -- O*? Leave out `-O`. Afterwards you can turn it off again: `no ip scp server enable`.
   - **TFTP**, with a TFTP server such as Tftpd64 on your computer:

         copy tftp://<your computer>/install.tcl flash:install.tcl
         copy tftp://<your computer>/unifi2960x.tcl flash:unifi2960x.tcl

   - **USB stick** (the oldest 2960s have no USB port). The switch is picky: small old sticks (USB 2.0, 8 GB or less, FAT32) have the best chance. `USB_FLASH_READY_TEST_FAILED` or
     `MSCD_StartStop failure` means that the switch cannot use this stick; take another one, or SCP or TFTP. When it does work:

         copy usbflash0:install.tcl flash:install.tcl
         copy usbflash0:unifi2960x.tcl flash:unifi2960x.tcl

   `dir flash:` must show both files, as large as on your computer.

2. **Run the installer.** On the console or by SSH, in enable mode (`Switch#`):

       tclsh flash:install.tcl

   It says which model it found and which version that gets, for example *This is a WS-C2960X-48LPS-L: 48 ports, with PoE*. Another kind of switch, like a 2950 or 3560? Then it says so, and stops unless you
   want to go on. It checks the switch, **makes a backup of the configuration** (`flash:before-unifi-<date>.cfg`), looks for your UniFi controller, starts
   the agent, and puts its page on `https://<switch>`. The files come from the USB stick, else from the flash, else from this project on GitHub, checked against the list of versions. It asks for a name and password only if the switch has no login yet. **It changes none of
   your ports.** Some steps take minutes.
3. **Adopt.** Within a minute or two (a 2960 without X: five) the switch is in UniFi, *UniFi Devices*: press **Adopt**.
4. **Let UniFi take over the settings of the switch.** Wait until the switch is *Online*, and then:
   - Open UniFi Network in the browser of a computer, at its own address (`https://192.168...`, not `unifi.ui.com`).
   - Press **F12** and choose **Console**.
   - Copy everything in `unifi-import.js`, paste it there and press Enter. It is in [the zip of step 1][catalyst-2960.zip]; open it with Notepad, or
     [here in the browser][import] (Ctrl+A, Ctrl+C). (Chrome may want you to type
     `allow pasting` first.) It shows what it will make in UniFi; press OK.

   Some minutes later it says *done*. From then on you manage the switch in UniFi. When all is well: `write memory`

## A 2960 without X

**Not tested on a real one.** The same script and the same page, for the 2960, 2960G, Plus, S, SF, C, CG, CX and L. The installer finds out by itself which way your switch needs. What is different:

| | 2960-X and XR | The others |
| --- | --- | --- |
| What starts the agent | the Embedded Event Manager (EEM): right after a restart of the switch, and then every five minutes | `kron`, the scheduler of IOS, because these [have no EEM that can run scripts](https://community.cisco.com/t5/network-management/eem-on-2960s-lanbase/td-p/2535184). It looks every two minutes whether the agent still runs |
| The buttons of the page | at once, through EEM | the page leaves a small file on the flash, and the agent reads it within some seconds |
| The clock | needed for updates | needed for the start too: `kron` does nothing until the clock is set. Use `ntp server`, because these switches forget the time at a restart |
| The page | HTTPS only | with an IOS before 15.2 also on `http://`, because its encryption is too old for today's browsers. **Your password then goes over the network readable**: see [Security](#security) for letting in only your own computer |
| Updates | from here | the same with IOS 15.2; an older IOS will probably not get a connection with GitHub. [By hand](#updates) always works |
| Speed | 1 Gbps | ports for 100 Mbps are shown as such. An older processor also makes everything slower than [the times below](#how-fast) |

- **Will it run at all?** Good signs: `tclsh` with network connections [was used on a real 2960](https://github.com/mohemiv/TCLtools) by others, with the same Tcl 8.3.4 that this was tested with, and `kron`
  [on another one](https://community.cisco.com/t5/switching/kron-problem/td-p/986375). The agent needs some 2.5 MB of memory. The installer tells IOS to stop it before memory runs out (`scripting tcl low-memory`).
- **Names that end in `-S` or `-LL`** have LAN Lite, a smaller IOS. It cannot route, and refuses some settings. `unifi status` says which.
- **Is it running?** `show kron schedule` must show `unifi2960x`, and `unifi status` the latest messages.

## How it finds the controller

By itself, whatever your network is called. The switch starts from its own address and mask: is it 192.168.1.2 and the controller 192.168.1.200, it finds that.
It looks at the devices it knows first, then at the rest of its own network, and in larger networks at the likely part. When the controller moves to
another address, the switch finds it again, and only that same controller. A switch that was adopted already stays with its controller.

Is the controller in **another network**? Give its address on the switch's page, or type `unifi controller 192.168.20.10`; or let the DNS name `unifi`
point to it. `unifi controller auto` goes back to finding it.

## The page of the switch

`https://<address of the switch>`, on the normal port, where Cisco's page was. The installer turns the web server on if it was off, and turns off
port 80 (not with an [IOS before 15.2](#a-2960-without-x)). Cisco's page is no longer served; IOS itself stays, because the switch cannot work without it.

- **Signing in**: the browser asks for a user of the switch with privilege 15, the same one as for SSH. It warns once about the certificate, which
  the switch made itself.
- **Overview**: the front of [your own model](../MODELS.md#the-fronts) with all its ports, adopted or not, PoE, temperature, clients.
- **Ports**: power cycle, PoE off or on, port off or on. Once UniFi configures the switch, you do that in UniFi. The uplink cannot be turned off.
- **UniFi**: the controller, what UniFi would change, and letting UniFi configure the switch.
- **Settings**: save the configuration, backup, restart, [updates](#updates). **Log**: the messages of the agent and the switch.

The first page takes some seconds, a button up to half a minute: the switch has a slow processor, and it also talks to UniFi.
To sign out, close the browser. To change the password: `configure terminal`, `username <name> privilege 15 secret <new password>`.

**Cisco's page back**: `configure terminal`, `no ip http path`, `ip http server`. **Its files gone for good**, which only frees space: `dir /recursive flash: | include html`
shows whether there is a folder `html` in the folder of your IOS image; then `delete /recursive /force flash:<that folder>/html`. Take care to name exactly that folder: the
image next to it is what the switch starts from.

## Taking over the present settings

It works with any configuration, not only that of an example. The agent reads the running configuration and sends it along with its reports, without
passwords. The script makes UniFi's settings out of that: missing networks (as *VLAN only*, with the names that the VLANs have on the switch), the name of the
switch, and all ports. Networks that you have already are recognised by their VLAN number and are not changed.

**UniFi changes nothing on the switch until its settings are the same as those of the switch.** The agent compares them itself. While something differs, the
script and `unifi plan` say what, and the switch goes on as it was. At the moment they are the same, the agent makes one more backup and lets UniFi manage the switch.

| Taken over | Stays on the switch, untouched |
| --- | --- |
| VLANs and their names, access and trunk ports, untagged and allowed VLANs, voice VLAN | addresses of the switch (`interface Vlan`), `ip routing`, static routes, helper addresses |
| description, on/off, PoE off, fixed speed | logins, SSH, web server, certificates, NTP, SNMP, SPAN sessions other than 1 |
| portfast, BPDU guard, BPDU filter, isolation | access lists and 802.1X of your own (a port with 802.1X of its own is reported as different) |
| storm control in percent or packets, egress limit, MAC filter on access ports | DHCP snooping, on or off: UniFi has only one setting for the whole site |
| aggregations, mirror session 1, spanning tree mode and priority, jumbo frames | everything else that UniFi has no setting for |

Good to know:

- A port without `switchport mode` counts as what it is at that moment: a trunk if IOS made it one, else an ordinary port in its VLAN.
- UniFi keeps no VLAN for a port that is **off**. Choose one again when you turn it on.
- UniFi gets spanning tree settings for this switch alone (*Settings, Networks, Global Switch Settings*, where it becomes an exception). IGMP snooping is turned on for this switch only
  if it was off in the whole site.
- The agent adds `lldp run`, and `errdisable recovery cause bpduguard` if you use BPDU guard: such a port comes back by itself after five minutes.
- You have it running already with an older version? Install the new one, type `unifi apply auto`, and do step 4. Settings that you made in UniFi for the
  ports of this switch are replaced by those of the switch.
- Rather start with UniFi's own settings? Set up the ports there, look at `unifi plan`, and type `unifi apply on`. A port you set nothing for then gets UniFi's
  default: your default network untagged and all other VLANs tagged.

## Commands on the switch

| | |
| --- | --- |
| `unifi status` | connected or not, the uplink it found, the latest messages |
| `unifi plan` | what UniFi would change |
| `unifi apply auto` | take over the settings of the switch: UniFi manages it once it has the same ones |
| `unifi apply on` / `off` | let UniFi configure the switch now, whatever it has, or stop that |
| `unifi backup` | copy the configuration to the flash; the installer and `apply` do that too |
| `unifi uplink Gi1/0/48` | the port towards your network, if it found the wrong one or none |
| `unifi controller auto` | find the controller by itself (that is how it starts) |
| `unifi controller 192.168.1.10` | use this one |
| `unifi routing on` | make the switch ready to route between VLANs; needs one restart |
| `unifi forget` | after you removed the switch in UniFi: be adopted again |
| `unifi restart on` | let UniFi restart the switch |
| `unifi pace fast` / `calm` | how often it reports to UniFi: as often as it can, or with less work for the switch |
| `unifi update` | is there a new version of the agent? `unifi update install` puts it in place |
| `unifi update offer` / `auto` / `off` | show new versions in UniFi, install them at night, or no updates at all |
| `unifi test` | how long a report takes on this switch |

If your IOS does not pass on the words after `unifi`, it shows this list and asks for them.

## What works from UniFi

- **Ports**: name, on/off, speed and duplex, untagged and tagged VLANs, voice VLAN, PoE on/off, PoE power cycle, isolation, storm control,
  edge port, BPDU guard, loop protection, aggregation (LACP), one mirror, re-enabling a port after an error, egress limit, MAC filter,
  flow control, LLDP-MED, 802.1X.
- **Switch**: name, VLANs, rapid spanning tree and priority, IGMP snooping and querier per VLAN, DHCP snooping, blocking a client, jumbo frames
  (after a restart of the switch, an IOS rule).
- **Routing**: networks with this switch as router, DHCP server with fixed addresses, DHCP relay, static routes.
- **Rules**: ACL rules for addresses, networks and ports; network isolation, device isolation, guest networks.
- **Buttons**: *Locate* (if your IOS has a command for the light), *Reset statistics*, *Restart* (after `unifi restart on`).
- **Shown**: link, speed, traffic, errors, clients with their addresses, neighbours, spanning tree and PoE watts per port; PoE budget,
  temperature, processor, memory.

What IOS can do only in part:

| | |
| --- | --- |
| Egress limit | in percent of the port's speed, 10 to 90, and roughly. 50 Mbit/s on a gigabit port becomes 100 |
| ACL rules | they judge what comes **into** a port; not on the uplink. On aggregated ports they work only for traffic the switch routes |
| ACL rules between MAC addresses | not possible: IOS matches those only for traffic that is not IP |
| Fixed DHCP addresses | for devices that send a client identifier. The others get an address from the range |
| 802.1X | needs one step by hand, [below](#8021x) |

**Not possible**: updates of IOS itself from UniFi, HTTPS inform addresses. In a stack only the first member
is shown.

**Address.** UniFi shows `192.0.2.x` until the switch is adopted, so that it does not try to sign in to IOS by SSH, and the real address after that. UniFi does not need
SSH for this switch at any time.

## Let the switch route between VLANs

Traffic from VLAN 20 to VLAN 30 then goes through the switch only, not to the gateway and back. UniFi calls this *Layer 3 switching*.
Traffic to the internet still goes to the gateway, over a VLAN 4040 that UniFi makes for it.

1. Make the switch ready, once. This restarts it, so everything on it is off for some minutes:

       unifi routing on
       write memory
       reload

   Afterwards `unifi status` says `routing ready`. (A model that ends in `-LL` or `-S` has the LAN Lite licence and cannot route. A 2960-XR is ready from the start.)
2. In UniFi, *Settings > Networks*: note the settings of your networks for VLAN 20 and 30, **delete** them, and make them **again** with
   the same VLAN and addresses and with this switch chosen as **Router**. UniFi does not let you change the router of a network that exists.
   WiFi networks and ports that used the old ones must be set to the new ones.
3. Look with `unifi plan`, or simply wait: the switch gets the addresses, DHCP and routes within a minute or so. Devices may need to
   reconnect to get a new address.
4. Check on the switch with `show ip route` and `show ip dhcp binding`, and from a device in VLAN 20 with `tracert <device in VLAN 30>`:
   one hop in between, the switch.
5. When all is well: `write memory`

Good to know:

- **The gateway no longer sees this traffic**, so its firewall rules and traffic statistics do not cover it. To keep VLAN 20 out of VLAN 30, use
  the switch's ACL rules or network isolation in UniFi.
- The network in which the switch itself is managed stays with the gateway; UniFi demands that.
- The gateway must be managed by the same UniFi controller, and the ports in between must carry VLAN 4040. The USG-3P as Gateway Lite
  takes the VLAN and the routes from UniFi by itself.
- A 2960 has room for 16 static routes. The agent offers UniFi 16 networks and 14 routes.
- If the controller cannot be reached after routing starts, the routes are undone. `unifi routing on` tries again.
- An address or default route that you gave the switch yourself is left alone; `unifi status` says when that is in the way.
- VLAN 4040 needs VTP to stay out of the way. Without a VTP domain the agent does that; with one it asks you.

## 802.1X

802.1X in IOS needs `aaa new-model`, and that changes how **you** log in to the switch. The agent therefore never types it. Do it on the console,
with a user of your own, and keep that session open until you have logged in a second time:

    configure terminal
     username admin privilege 15 secret <password>
     aaa new-model
     aaa authentication login default local
     aaa authorization exec default local
     end

After that the RADIUS server, port modes, MAC authentication and fallback VLAN come from UniFi.

## Why the page alone is not enough

The switch only *serves* its page; the code in it runs in your browser. Close the browser and nothing is left to talk to UniFi. The one
place where a 2960 runs a program of yours by itself is Tcl, started by the Embedded Event Manager or by `kron`. That is the agent, and the buttons of the page
hand their work to it.

## How it stays safe

- Nothing is changed until UniFi has the same settings as the switch, or until you type `unifi apply on`. A new controller starts that anew.
- The **uplink** gets none of UniFi's port settings and is never shut down. It is only made a trunk, so that it carries all your VLANs;
  its untagged VLAN stays what it was. If the controller is gone after that, the change is undone within about a minute.
- VLANs, aggregations, mirrors, addresses, routes, DHCP pools and access lists that the agent did not make are never removed.
- If the controller is gone after a change of routes, that change is undone as well.
- After each change the running configuration is read back. What IOS did not take is reported to UniFi and in `unifi status`.
- The agent stops and starts again every five minutes (a 2960 without X: begins anew), so a problem in it does not last. The switch does all
  encryption itself, so it is slower than a real UniFi switch; see [How fast](#how-fast).

## How fast

Measured with a simulated switch at the speed of a real 2960X-48LPS-L, against a real UniFi Network 10.6:

| | about |
| --- | --- |
| A cable out or in shows in UniFi, *Power Cycle* | 10 to 30 seconds |
| PoE or a port off or on | 15 to 30 seconds |
| Other settings, like a VLAN or a name | half a minute to a minute (estimate, not measured) |

UniFi sends all settings of all ports at each change, some 20 KB, and decrypting that takes this switch most of 20 seconds. PoE and
port changes are therefore made while the rest is still being decrypted.

## Updates

By themselves. When there is a new version of the agent here, the switch's page says so, and UniFi shows its *Update* button for the switch. Press either
one: IOS fetches the new version from this repository, the agent checks it, and starts it within some minutes. The network goes on working, and the adoption and settings
stay. When a new version does not get going on your switch, the old one comes back by itself. IOS itself is never updated.

On the page, *Settings*, you choose: tell me (how it starts), install by itself at night, or no updates: then nothing is looked
for or installed, also not when UniFi asks. UniFi's dialog names a version of Ubiquiti;
what is installed is always the agent from here. [How it works, and what it sends](../UPDATES.md).

For this the switch itself has to reach the internet, and its clock must be right (`ntp server pool.ntp.org`). The first time, the agent adds the three certificates that
GitHub is signed with to the configuration (`crypto pki trustpoint unifi-...`), and GitHub's published addresses (`ip host raw.githubusercontent.com ...`) if the
switch has no name server. During a download it sets `file prompt quiet`, and puts it back.

### Update by hand

For a switch without internet, with *No updates*, with version 2.3 or older (once), or with an IOS before 15.2 (always). It is the same for every 2960.

**You have an old version, from before the switch had its own page?** This is the way too. Do not press *Forget* in UniFi and do not run `unifi forget`: the switch stays adopted, with
the same settings. The page comes with it, and from then on the switch finds new versions by itself.

1. Download [`catalyst-2960.zip`][catalyst-2960.zip]. It is always the newest version, and has the files for all models.
2. Unpack it, and copy `install.tcl` and `unifi2960x.tcl` to the flash, over the old ones: by [SCP, TFTP or USB stick](#install), as in step 1 of the installation.
   IOS asks *Do you want to over write?*: press Enter.
3. On the console or by SSH, in enable mode:

       tclsh flash:install.tcl

   It makes a backup, puts the new version in the place of the old one and starts it. The network goes on working; the adoption and what you chose stay.
4. Check it: `unifi status` shows the new version within some minutes, and so does the page of the switch, *Settings*. The page is on `https://<address of the switch>`, with `https://` typed too; sign in as with SSH.
5. All well? `write memory`, so that it is still there after a restart.

The page of the switch is in `install.tcl`, so take both files, also when only one seems to have changed.

## Problems

- **Something from UniFi does not arrive.** `unifi plan` shows what is still to be done, what waits for you, and what IOS cannot do.

- **It does not appear in UniFi.** `unifi status` says which controller it found. None? It must be in the same network, or be given:
  `unifi controller <address>`. Does `telnet <controller> 8080` connect?
- **The switch has an address that you did not expect, or two of them.** `show ip interface brief` shows them all. Every `interface VlanN` with `ip address dhcp` gets
  one from your router, in the network of that VLAN. The installer leaves them as they are; only a switch without any address gets one. The page and SSH answer on each of them, and
  UniFi shows the one in the network of the controller. You may take one away (`interface Vlan2`, `no ip address`), but first look at `show running-config | include ip route`: when the
  router in there is in the same network as that address, the switch needs it to reach the internet and other networks.
- **The page does not open, *connection refused*.** Type `https://` in front of the address: port 80 is closed on purpose, and that is where a browser goes without it. Still refused? `show ip http server secure status` must say *Enabled*, and `show ip http server status`
  must show `flash:` as its path. An old switch may offer only encryption that a current browser refuses; then
  `ip http server` puts the same page on `http://<switch>`, without encryption.
- **The page keeps asking for the password.** The user needs privilege 15: `show running-config | include username`.
- **UniFi shows the switch as online, but its page says that the agent is not running.** That was a fault in version 2.6.1 and older: a name in UniFi with a letter like é was enough. Install the newest version.
- **After a restart it takes five minutes before the switch is online in UniFi.** Then the applet that starts the agent at once is missing. `show running-config | include unifi2960x-boot` must
  show it. Not there? Run the installer again, and then `write memory`. After an update from 2.6.1 or older the agent makes it itself, and there too it needs `write memory` once.
- **The page shows everything, but its buttons do nothing.** Run the installer again and read what step 7 and 8 say.
- **No messages in `unifi status`.** Turn on `logging buffered`. `show event manager policy active` shows whether it is running, or without EEM `show kron schedule` when it is started.
- **"!! It has not started yet"** on a 2960 without X. Is the clock right (`show clock`)? Then type `tclsh flash:unifi2960x-run.tcl`: it says what is wrong, or goes on working (stop it with Ctrl+Shift+6).
- **The installer says that the model is unknown**, or that the Tcl of this IOS misses a command. The first may still work, answer `y`; for the second there is only a newer IOS.
- **The page shows the ports, but not whether the switch is adopted, its settings or updates.** Versions before 2.6.3 read those with a command that the web server of some
  switches does not let a browser use. Type `unifi update install` on the switch, wait five minutes, and press Ctrl+F5 on the page. If it still has no word from the agent, it says why in
  brackets; put that in an issue, with what `unifi status` and `show running-config | include ip http` say.
- **It cannot fetch the version for this switch.** It says why, in the words of IOS. Copy `unifi2960x.tcl` beside `install.tcl` and start again.
- **UniFi shows another model than [the list](../MODELS.md) says.** A switch keeps the model with which it was adopted. Forget it in UniFi and adopt it again.
- **It does not find updates.** `unifi update` says why, in the words of IOS. *clock*? Set the time. *Permission denied* or *I/O error*? The switch does not reach
  GitHub, or its IOS cannot agree on encryption with it (`debug ip http client all` shows more). Update by hand then; everything else goes on working.
- **You use TACACS or `aaa authorization`.** The event manager needs a user name then: `event manager session cli username <name>`.
- **Slow switch.** `unifi test` shows the time a report takes. `unifi pace calm` lets the agent work about a quarter of
  the time; otherwise it is about half, and more in the minutes after a change.
- **Devices take 30 seconds to connect.** That is spanning tree on a port with tagged VLANs. Give ports for ordinary devices one network in
  UniFi, without tagged VLANs, or set them as edge ports.

## Remove

    configure terminal
     no event manager applet unifi2960x
     no event manager applet unifi2960x-boot
     no event manager applet unifi-web
     no kron occurrence unifi2960x
     no kron policy-list unifi2960x
     no scripting tcl low-memory
     no alias exec unifi
     no ip http path
     no ip host raw.githubusercontent.com
     no crypto pki trustpoint unifi-isrg-root-x1
     no crypto pki trustpoint unifi-digicert-global-root-g2
     no crypto pki trustpoint unifi-usertrust-rsa-certificat
     end
    delete /force flash:unifi2960x*
    delete /force flash:unifi-ask*
    delete /force flash:home.html
    delete /force flash:home.shtml
    delete /force flash:index.html
    write memory

(A 2960-X has no `kron` lines and the others no `event manager` ones: IOS complains about those, and that is all right.)

To go back to the configuration as it was: `dir flash: | include before-unifi`, and then `configure replace flash:before-unifi-<date>.cfg`.
The VLANs with their names are in the file ending in `.vlans`; IOS does not keep those in the configuration.

## Security

The adoption key is in `flash:unifi2960x.a` and `.b`; whoever has enable rights can read it, as with the running configuration. The
traffic with the controller is encrypted with it (AES-GCM), and forged or repeated answers are refused. No login is stored.

Whoever signs in to the page can do everything on the switch, as with Cisco's page. IOS's web server cannot tell a click on this page from one that another website
makes your browser send while you are signed in. So close the browser when you are done, and let only your own computers in, for example:
`access-list 23 permit 192.168.1.0 0.0.0.255` and `ip http access-class 23`.
New versions come from this repository; whoever can write here can change your switch. IOS checks the certificate of GitHub, but it is not known whether old versions
also compare the name in it. Turn updates off if you do not want that.
With 802.1X on, those files and the running configuration also hold the secret of your RADIUS server.

## Development

    2960x/build.sh                      # makes dist/2960x/ and dist/install.tcl (whose source is in installer/)
    cd tests && python3 test_2960x.py   # TCLSH=<path> picks the interpreter; every model is in tests/models.py
    tclsh tests/install2960_test.tcl    # the installer on a 2960-X, and on a 2960 without EEM
    node tests/page_test.js             # how the page reads the ports of every model
    python3 tests/models.py > MODELS.md
    python3 tests/demo2960.py           # the page, on http://127.0.0.1:8881 (cisco / cisco), no switch needed
    MODEL=WS-C2960-24PC-L python3 tests/demo2960.py

IOS has Tcl **8.3.4**. Run both tests with that version as well: a newer one accepts code that the switch refuses. It builds from
`core-8-3-4` of github.com/tcltk/tcl with `CC="gcc -m32 -std=gnu89 -fwrapv" ./configure --disable-shared --disable-load`.

[catalyst-2960.zip]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/catalyst-2960.zip
[import]: https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/2960x/unifi-import.js
