# tclsh tests/install2960_test.tcl - runs 2960x/install.tcl against a pretend IOS with a pretend stick and flash.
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
proc ios_config {args} { append ::conf "[join $args \n]\n" }
proc exec {c} { append ::did "$c\n"; switch -glob -- $c {
    "show version" { return $::version } "show ip interface brief" { return $::brief } "show running-config*" { return "$::have\n$::conf\nend\n" }
    "show ip interface |*" { return "Vlan1 is up, line protocol is up\n  Internet address is 192.168.1.2/24" }
    "show ip arp" { return "Protocol\nInternet  192.168.1.2  -  0cd0.f8e4.0000  ARPA  Vlan1\nInternet  192.168.1.10  3  0a0b.0c0d.0e0f  ARPA  Vlan1\nInternet  192.168.1.20  3  0a0b.0c0d.0e10  ARPA  Vlan1" }
    "show interfaces" { return "GigabitEthernet1/0/1 is up, line protocol is up (connected) \n  Hardware is Gigabit Ethernet, address is 0cd0.f8e4.0001 (bia 0cd0.f8e4.0001)\n  Full-duplex, 1000Mb/s, media type is 10/100/1000BaseTX\n" }
    "show interfaces status" { return "Gi1/0/1   connected 1 a-full a-1000 10/100/1000BaseTX" }
    "show ip http server secure status" { return "HTTP secure server status: [expr {$::https && [has $::conf {ip http secure-server}] ? {Enabled} : {Disabled}}]" }
    "event manager run unifi-web * test x x" { if {[has $::conf $::way]} { set f [open flash:unifi2960x.out w]; real_puts $f "id=[lindex $c 4]\nDone.\n\nend"; close $f } } }; return "" }
proc go {args} { set ::typed $args; catch {unset ::NORUN}; real_file delete $::tmp/flash/unifi2960x.out; set ::shown ""; set ::conf ""; set ::did ""; uplevel #0 {real_source $::dir/dist/2960x/install.tcl}; return $::shown }
proc expect {what ok} { if {!$ok} { real_puts "FAIL $what\n$::shown\n$::conf"; exit 1 } }
proc has {s x} { return [expr {[string first $x $s] >= 0}] }
proc slurp {p} { set f [real_open $p]; set t [read $f]; close $f; return $t }

set version "Cisco IOS Software, C2960X Software, Version 15.2(7)E3\nModel number : WS-C2960X-48FPS-L\nBase ethernet MAC Address : 0C:D0:F8:E4:00:00\n"
set have "username admin privilege 15 secret 5 xyz\nip http server"; set alive 192.168.1.10; set https 1; set way "tclsh flash:unifi2960x.tcl web"
set brief "Interface  IP-Address OK? Method Status Protocol\nVlan1      192.168.1.2     YES NVRAM  up                    up"
go; expect "no file" [has $shown "not on the USB stick"]
set f [real_open $tmp/usbflash0/unifi2960x.tcl w]; real_puts $f "half a file"; close $f
go; expect "damaged file" [has $shown damaged]
real_file copy -force $dir/dist/2960x/unifi2960x.tcl $tmp/usbflash0/unifi2960x.tcl

# a new switch: nothing is asked
go nobody asks
expect done [has $shown "Done. Within five minutes"]
expect "asks nothing" [expr {[llength $::typed] == 2}]
expect applet [has $conf "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""]
expect "a backup" [regexp {before-unifi-[0-9-]+\.cfg} $shown]
expect "says how to save, and does not do it" [expr {[has $shown "after a restart: write memory"] && ![has $did "write memory"]}]
expect settings [has [slurp $tmp/flash/unifi2960x.set] "apply=auto\ninform=\nuplink="]
expect "found the controller" [expr {[has $shown "Found: 192.168.1.10"] && [has [slurp $tmp/flash/unifi2960x.b] "url=http://192.168.1.10:8080/inform"]}]
expect "waits shorter for dead addresses, only then" [expr {[has $conf "ip tcp synwait-time 5"] && [has $conf "no ip tcp synwait-time"]}]

# its page instead of Cisco's
expect "its files, HTTPS only" [expr {[has $conf "ip http authentication local\nip http path flash:\nip http secure-server\n"] && [has $conf "\nno ip http server\n"] && [has $shown "The new one:  https://192.168.1.2 "]}]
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
expect "goes on without a controller" [expr {[has $shown "Not found yet"] && [has $shown "Done. Within five minutes"]}]
expect "says that there is no HTTPS" [expr {[has $conf "\nip http server\n"] && [has $shown "The new one:  http://192.168.1.2 "]}]
expect "says that the buttons do not work" [has $shown "its buttons do not work"]
set have "enable secret 5 x"; go; expect "enable password" [expr {[has $shown "the enable password"] && ![has $conf "username"]}]
# adopted already
set f [real_open $tmp/flash/unifi2960x.a w]; real_puts $f "adopted=1\nurl=http://192.168.1.10:8080/inform\nnr=9\nend"; close $f
go; expect "adopted already" [expr {[has $shown "adopted already, through http://192.168.1.10"] && [has $shown "Done. The switch stays adopted."]}]
set brief "Vlan1   unassigned  YES unset  up  down"; go; expect "asks for an address" [expr {[has $conf "ip address dhcp"] && [has $shown "no address received"]}]
real_file delete -force $tmp
real_puts "ok   2960x/install.tcl"
