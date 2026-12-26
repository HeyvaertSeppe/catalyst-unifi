# tclsh tests/install2960_test.tcl - runs dist/install.tcl on a 2960-X and on a 2960 without EEM, against a pretend IOS with a pretend stick and flash.
set dir [file dirname [file dirname [info script]]]
set tmp /tmp/install2960-[pid]; file mkdir $tmp/usbflash0 $tmp/flash
foreach c {exec after open file puts gets source socket flush} { rename $c real_$c }
proc real {p} { foreach d {usbflash0 usbflash1 flash} { if {[string match $d:* $p]} { return $::tmp/$d/[string range $p [expr {[string length $d] + 1}] end] } }; return $p }
proc open {p {m r}} { return [real_open [real $p] $m] }
proc file {op args} { return [eval real_file $op [list [real [lindex $args 0]]] [lrange $args 1 end]] }
# (newer versions of Tcl load their clock with: source -encoding utf-8 <file>)
proc source {args} { uplevel 1 [concat real_source [lrange $args 0 [expr {[llength $args] - 2}]] [list [real [lindex $args end]]]] }
proc after {ms} {}
# a controller, as a file: what is written to it goes over the blanks at the beginning, and the answer comes after it
proc socket {h p} { if {[lsearch $::alive $h] < 0} { error refused }; set f [real_open $::tmp/answer w]; real_puts -nonewline $f "[format %200s {}]{\"meta\":{\"rc\":\"ok\",\"server_version\":\"10.6\",\"uuid\":\"ab-1\"}}"; close $f; return [real_open $::tmp/answer r+] }
proc gets {f args} { if {![string equal $f stdin]} { return [uplevel 1 real_gets [list $f] $args] }; set a [lindex $::typed 0]; set ::typed [lrange $::typed 1 end]; return $a }
proc puts {args} { if {[llength $args] == 1 || [string equal [lindex $args 0] -nonewline] && [llength $args] == 2} { append ::shown "[lindex $args end]\n" } else { eval real_puts $args } }
proc flush {f} { if {[string equal $f stdout] && [string length $::conf]} { error {error flushing "stdout": bad file number} }; real_flush $f }
set eem 1; set kron 1; set tcp ""
proc ios_config {args} { if {!$::eem && [string match "event manager*" [lindex $args 0]]} { return "% Invalid input detected at '^' marker." }; append ::conf "[join $args \n]\n" }
# GitHub, for `copy`: what is there under the present name of the project
proc copy {from to} {
    if {[string match flash:* $from]} { append ::conf "[slurp [real $from]]\n"; return "9 bytes copied in 0.1 secs" }
    if {[string length $::net]} { return "%Error opening $from ($::net)" }
    if {![regexp {/project-unified/main/(.*)$} $from x p]} { return "%Error opening $from (No such file or directory)" }
    set t [slurp $::dir/$p]; if {$::cut && ![string match *.txt $p]} { set t [string range $t 0 9999] }
    if {[string match *.txt $p]} { set t [string map [list $::old $::new] $t] }
    set f [real_open [real $to] w]; fconfigure $f -translation binary; real_puts -nonewline $f $t; close $f; return "[string length $t] bytes copied in 1.2 secs"
}
proc exec {c} { append ::did "$c\n"; switch -glob -- $c {
    "copy *" { return [copy [lindex $c 1] [lindex $c 2]] }
    "verify /md5 *" { return "Done!\nverify /md5 ([lindex $c 2]) = [lindex [real_exec md5sum [real [lindex $c 2]]] 0]" }
    "delete /force *" { real_file delete [real [lindex $c 2]]; return "" }
    "show hosts" { return "Name servers are 255.255.255.255" }
    "dir flash:" { return "122185728 bytes total ($::free bytes free)" }
    "show version" { return $::version } "show ip interface brief" { return $::brief } "show tcp brief" { if {![string length $::tcp]} { error "% Invalid input" }; return $::tcp } "show running-config*" { return "$::have\n$::conf\nend\n" }
    "show ip interface |*" { return "Vlan1 is up, line protocol is up\n  Internet address is 192.168.1.2/24" }
    "show ip arp" { return "Protocol\nInternet  192.168.1.2  -  0cd0.f8e4.0000  ARPA  Vlan1\nInternet  192.168.1.10  3  0a0b.0c0d.0e0f  ARPA  Vlan1\nInternet  192.168.1.20  3  0a0b.0c0d.0e10  ARPA  Vlan1" }
    "show interfaces" { return "GigabitEthernet1/0/1 is up, line protocol is up (connected) \n  Hardware is Gigabit Ethernet, address is 0cd0.f8e4.0001 (bia 0cd0.f8e4.0001)\n  Full-duplex, 1000Mb/s, media type is 10/100/1000BaseTX\n" }
    "show interfaces status" { set t ""; for {set i 1} {$i <= ($::eem ? 52 : 26)} {incr i} { append t "[expr {$::eem ? "Gi1/0/$i" : $i > 24 ? "Gi0/[expr {$i - 24}]" : "Fa0/$i"}]   connected 1 a-full a-1000 [expr {$i < 49 ? "10/100/1000BaseTX" : "Not Present"}]\n" }; return $t }
    "show ip http server secure status" { return "HTTP secure server status: [expr {$::https && [has $::conf {ip http secure-server}] ? {Enabled} : {Disabled}}]" }
    "show clock | redirect flash:unifi-ask_*_test_x_x" { if {$::kron && [has $::conf "kron occurrence unifi2960x in 2 recurring\npolicy-list unifi2960x"]} { regexp {ask_([0-9]+)} $c x id; set f [open flash:unifi2960x.out w]; real_puts $f "id=$id\nDone.\n\nend"; close $f } }
    "event manager run unifi-web * test x x" { if {[has $::conf $::way]} { set f [open flash:unifi2960x.out w]; real_puts $f "id=[lindex $c 4]\nDone.\n\nend"; close $f } } }; return "" }
proc go {args} { set ::typed $args; catch {unset ::NORUN}; real_file delete $::tmp/flash/unifi2960x.out; set ::shown ""; set ::conf ""; set ::did ""; uplevel #0 {real_source $::dir/dist/install.tcl}; return $::shown }
proc expect {what ok} { if {!$ok} { real_puts "FAIL $what\n$::shown\n$::conf"; exit 1 } }
proc has {s x} { return [expr {[string first $x $s] >= 0}] }
proc slurp {p} { set f [real_open $p]; set t [read $f]; close $f; return $t }

set version "Cisco IOS Software, C2960X Software, Version 15.2(7)E3\nModel number : WS-C2960X-48FPS-L\nBase ethernet MAC Address : 0C:D0:F8:E4:00:00\n"
set have "username admin privilege 15 secret 5 xyz\nip http server"; set alive 192.168.1.10; set https 1; set way "tclsh flash:unifi2960x.tcl web"
set brief "Interface  IP-Address OK? Method Status Protocol\nVlan1      192.168.1.2     YES NVRAM  up                    up"
# what this release will have as checksum of the agent, also when the list was not written yet
set cut 0; set free 96866304; set net "Timed out"; set list [slurp $dir/dist/versions.txt]
regexp -line {^catalyst-2960x \S+ \S+ \S+ \S+ ([0-9a-f]+)} $list x old; set new [lindex [real_exec md5sum $dir/dist/2960x/unifi2960x.tcl] 0]
go; expect "no file, no internet" [expr {[has $shown "This is a WS-C2960X-48FPS-L: 48 ports, with PoE.\nSo it gets the version for the Catalyst 2960.\n\n"] && [has $shown "is not on a USB stick"] && [has $shown "The switch could not get it. IOS says: Error opening https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/dist/versions.txt (Timed out)"] && [has $shown "Or put unifi2960x.tcl next to install.tcl"]}]
expect "and nothing is left behind" [expr {![llength [glob -nocomplain $tmp/flash/*]] && [has $conf "file prompt quiet\n"] && [string match "*file prompt alert\nno ip host raw.githubusercontent.com\n" $conf]}]
set free 654321; go; expect "a full flash" [has $shown "flash: is full: 638 KB free"]; set free 96866304
set f [real_open $tmp/usbflash0/unifi2960x.tcl w]; real_puts $f "half a file"; close $f
set net ""; set cut 1; go; expect "half a download is not used" [expr {[has $shown "usbflash0:unifi2960x.tcl is damaged"] && [has $shown "the file did not arrive whole"] && ![llength [glob -nocomplain $tmp/flash/*]]}]
# without a file, or with a damaged one, the right one comes from GitHub
set cut 0; go; expect "gets the right version by itself" [expr {[has $shown "and its checksum is right"] && [has $shown "Done. Within a minute or two"] && [string equal [slurp $tmp/flash/unifi2960x.tcl] [slurp $dir/dist/2960x/unifi2960x.tcl]]}]
expect "with the certificates" [expr {[has $conf "crypto pki trustpoint unifi-"] && ![llength [glob -nocomplain $tmp/flash/unifi-get*]]}]
real_file delete -force $tmp/flash; real_file mkdir $tmp/flash
real_file copy -force $dir/dist/2960x/unifi2960x.tcl $tmp/usbflash0/unifi2960x.tcl

# a new switch: nothing is asked
go nobody asks; set told $shown
expect done [has $shown "Done. Within a minute or two"]
expect "asks nothing" [expr {[llength $::typed] == 2}]
expect applet [has $conf "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""]
expect "starts with the switch, and now" [expr {[has $conf "event manager applet unifi2960x-boot\nevent syslog pattern \"SYS-5-RESTART\" maxrun 900\naction 1.0 cli command \"enable\"\naction 2.0 cli command \"terminal length 0\"\naction 3.0 cli command \"tclsh flash:unifi2960x-boot.tcl\"\n"] && [has [slurp $tmp/flash/unifi2960x-boot.tcl] "set BOOT 1"] && [has $did "send log 5 UNIFI: starting now, as after SYS-5-RESTART"]}]
expect "the page knows that it is there" [has [slurp $tmp/flash/unifi2960x.now] "\nver="]
expect "no traces of the test for EEM" [has $conf "no event manager applet unifi-try"]
expect "a backup" [regexp {before-unifi-[0-9-]+\.cfg} $shown]
expect "says how to save, and does not do it" [expr {[has $shown "after a restart: write memory"] && ![has $did "write memory"]}]
foreach l {apply=auto inform= uplink= update=offer start=eem} { expect "settings: $l" [has "\n[slurp $tmp/flash/unifi2960x.set]" "\n$l\n"] }
expect "found the controller" [expr {[has $shown "Found: 192.168.1.10"] && [has [slurp $tmp/flash/unifi2960x.b] "url=http://192.168.1.10:8080/inform"]}]
expect "waits shorter for dead addresses, only then" [expr {[has $conf "ip tcp synwait-time 5"] && [has $conf "no ip tcp synwait-time"]}]

# its page instead of Cisco's
expect "its files, HTTPS only" [expr {[has $conf "ip http authentication local\nip http path flash:\nip http secure-server\n"] && [has $conf "\nno ip http server\n"] && [has $shown "The new one:  https://192.168.1.2 "] && [has $shown "Type https:// in front"]}]
expect "the page is whole" [expr {[string equal [slurp $tmp/flash/home.html] $PAGE] && [has $PAGE "</html>"] && [has $PAGE "/level/15/exec/-/"] && ![has $PAGE "href=\"/ui.css"]}]
expect "other names lead to it" [expr {[has [slurp $tmp/flash/index.html] "url=/home.html"] && [has [slurp $tmp/flash/home.shtml] "url=/home.html"]}]
expect "words of the page reach the agent" [has $conf "action 2.0 cli command \"tclsh flash:unifi2960x.tcl web \$_none_arg1 \$_none_arg2 \$_none_arg3 \$_none_arg4\""]
expect "its buttons work" [expr {![has $shown "buttons do not work"]}]

# an update: what was chosen stays, and so does a page that was there before
set f [real_open $tmp/flash/unifi2960x.set w]; real_puts $f "apply=on\ninform=http://192.168.1.10:8080/inform\nuplink=Gi1/0/48\nreset=0"; close $f
set f [real_open $tmp/flash/index.html w]; real_puts $f "my own"; close $f
set way "set argv {web \$_none_arg1"; set have "ip http authentication aaa\nip http secure-server"
go
expect "an update keeps the choices" [expr {[has [slurp $tmp/flash/unifi2960x.set] "apply=on"] && [has $shown "192.168.1.10, as it was"]}]
expect "keeps someone's page" [has [slurp $tmp/flash/index.html.old] "my own"]
expect "the second way for the buttons" [expr {![has $shown "buttons do not work"] && [has $conf "action 4.0 cli command \"source flash:unifi2960x.tcl\""]}]
expect "leaves who may sign in" [expr {![has $conf "ip http authentication"]}]

# no user, no controller, no HTTPS, and an IOS that hands over no words
real_file delete $tmp/flash/unifi2960x.set $tmp/flash/unifi2960x.a $tmp/flash/unifi2960x.b
set have "hostname x"; set alive {}; set https 0; set way nothing
go "" short "a password" goodpassword
expect "makes a user" [has $conf "username admin privilege 15 secret goodpassword\nip http authentication local"]
expect "goes on without a controller" [expr {[has $shown "Not found yet"] && [has $shown "Done. Within a minute or two"]}]
expect "says that there is no HTTPS" [expr {[has $conf "\nip http server\n"] && [has $shown "The new one:  http://192.168.1.2 "] && ![has $shown "Type https://"]}]
expect "says that the buttons do not work" [has $shown "its buttons do not work"]
set have "enable secret 5 x"; go; expect "enable password" [expr {[has $shown "the enable password"] && ![has $conf "username"]}]
# adopted already
set f [real_open $tmp/flash/unifi2960x.a w]; real_puts $f "adopted=1\nurl=http://192.168.1.10:8080/inform\nnr=9\nend"; close $f
go; expect "adopted already" [expr {[has $shown "adopted already, through http://192.168.1.10"] && [has $shown "Done. The switch stays adopted: there is nothing to press"] && ![has $shown "press Adopt there"]}]
# an address in two VLANs: the one to show is the one of the SSH session, and it says so of the other. With a controller that was typed in, it is adopted just the same.
set f [real_open $tmp/flash/unifi2960x.set w]; real_puts $f "apply=on\ninform=http://192.168.1.10:8080/inform\nuplink=\nreset=0"; close $f
set was $brief; set brief "Interface  IP-Address  OK? Method Status Protocol\nVlan1   unassigned   YES DHCP  administratively down down\nVlan2   10.1.1.254   YES DHCP  up   up\nVlan10  10.1.2.254   YES DHCP  up   up\nGigabitEthernet1/0/1  unassigned  YES unset  up  up"
set tcp "TCB       Local Address               Foreign Address             (state)\n0593D2B8  10.1.2.254.22              10.1.1.245.51234            ESTAB\n0593D2B9  10.1.2.254.41022           10.1.2.219.8080             TIMEWAIT"
go; expect "two addresses" [expr {[has $shown "   10.1.2.254   (you are signed in on this one)\n   10.1.1.254   (another one, on Vlan2)\n"] && [has $shown "The new one:  http://10.1.2.254 "] && [has $shown "other address of the switch too: 10.1.1.254"]}]
expect "changes no address" [expr {![has $conf "ip address"] && ![has $conf "interface Vlan"]}]
expect "adopted, with a typed controller" [expr {[has $shown "The switch stays adopted: there is nothing to press"] && ![has $shown "press Adopt there"]}]
set tcp ""; go; expect "at the console: the first one" [expr {[has $shown "   10.1.1.254\n   10.1.2.254   (another one, on Vlan10)"]}]
set brief $was
set brief "Vlan1   unassigned  YES unset  up  down"; go; expect "asks for an address" [expr {[has $conf "ip address dhcp"] && [has $shown "no address received"]}]

# an older one, without EEM: kron starts it
set brief "Vlan1  192.168.1.2  YES NVRAM  up  up"; set alive 192.168.1.10; set https 1; set have "username admin privilege 15 secret 5 xyz"; set eem 0
foreach f [glob $tmp/flash/*] { real_file delete $f }
set version "Cisco IOS Software, C2960 Software (C2960-LANBASEK9-M), Version 15.0(2)SE11, RELEASE SOFTWARE (fc3)\ncisco WS-C2960-24PC-L (PowerPC405) processor\nModel number : WS-C2960-24PC-L\nBase ethernet MAC Address : 0C:D0:F8:E4:00:00\n"
go
expect "kron starts it" [expr {[has $conf "kron policy-list unifi2960x\ncli tclsh flash:unifi2960x-run.tcl\nkron occurrence unifi2960x in 2 recurring\npolicy-list unifi2960x\n"] && ![has $conf "applet unifi2960x"] && [has $shown "Done. Within five minutes"]}]
expect "the model of an older one" [has $shown "In UniFi this switch is a USW-Pro-24-PoE"]
expect "says that nobody tried it" [has $shown "This is a WS-C2960-24PC-L: 24 ports, with PoE.\nSo it gets the version for the Catalyst 2960.\nIt was not tried on a real switch"]
expect "the page knows how to ask" [expr {[has [slurp $tmp/flash/unifi2960x.set] "start=kron"] && ![has $shown "not work"] && ![has $shown "not started yet"] && [string equal [slurp $tmp/flash/unifi2960x.on] "-\n"]}]
expect "a page that browsers can open" [expr {[has $conf "ip http secure-server\n"] && [has $conf "\nip http server\n"] && [has $shown "The new one:  http://192.168.1.2 "] && [has $shown "too old for today's browsers"]}]
set kron 0; go; expect "says when it does not start" [expr {[has $shown "has not started yet"] && [has $shown "its buttons do not work"]}]
expect "the UniFi model" [has $told "In UniFi this switch is a USW-Pro-48-PoE"]
real_file delete -force $tmp
real_puts "ok   dist/install.tcl on a 2960-X, and on a 2960 without EEM"
