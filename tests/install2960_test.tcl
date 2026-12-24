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
proc socket {h p} { if {[lsearch $::alive $h] >= 0} { return [real_open /dev/null] }; error refused }
proc gets {f args} { if {![string equal $f stdin]} { return [uplevel 1 real_gets [list $f] $args] }; set a [lindex $::typed 0]; set ::typed [lrange $::typed 1 end]; return $a }
proc puts {args} { if {[llength $args] == 1 || [string equal [lindex $args 0] -nonewline] && [llength $args] == 2} { append ::shown "[lindex $args end]\n" } else { eval real_puts $args } }
proc flush {f} { if {[string equal $f stdout] && [string length $::conf]} { error {error flushing "stdout": bad file number} }; real_flush $f }
proc ios_config {args} { append ::conf "[join $args \n]\n" }
proc exec {c} { append ::did "$c\n"; switch -glob -- $c {
    "show version" { return $::version } "show ip interface brief" { return $::brief } "show running-config*" { return "$::conf\nend\n" } }; return "" }
proc go {args} { set ::typed $args; set ::shown ""; set ::conf ""; set ::did ""; real_source $::dir/2960x/install.tcl; return $::shown }
proc expect {what ok} { if {!$ok} { real_puts "FAIL $what\n$::shown\n$::conf"; exit 1 } }
proc has {s x} { return [expr {[string first $x $s] >= 0}] }
proc slurp {p} { set f [real_open $p]; set t [read $f]; close $f; return $t }

set version "Cisco IOS Software, C2960X Software, Version 15.2(7)E3\nModel number : WS-C2960X-48FPS-L\n"; set alive 192.168.1.10
set brief "Interface  IP-Address OK? Method Status Protocol\nVlan1      192.168.1.2     YES NVRAM  up                    up"
go; expect "no file" [has $shown "not on the USB stick"]
set f [real_open $tmp/usbflash0/unifi2960x.tcl w]; real_puts $f "half a file"; close $f
go; expect "damaged file" [has $shown damaged]
real_file copy -force $dir/dist/2960x/unifi2960x.tcl $tmp/usbflash0/unifi2960x.tcl
go nonsense 192.168.1.9 n 192.168.1.10
expect done [has $shown "Done. Within five minutes"]
expect applet [has $conf "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""]
expect "a backup" [regexp {before-unifi-[0-9-]+\.cfg} $shown]
expect "says how to save, and does not do it" [expr {[has $shown "after a restart: write memory"] && ![has $did "write memory"]}]
expect "asks nothing after configuring" [expr {![llength $::typed]}]
expect settings [has [slurp $tmp/flash/unifi2960x.set] "apply=auto\ninform=http://192.168.1.10:8080/inform"]
set f [real_open $tmp/flash/unifi2960x.set w]; real_puts $f "apply=on\ninform=http://192.168.1.10:8080/inform\nuplink=Gi1/0/48\nreset=0"; close $f
go ""
expect "an update keeps the choices" [has [slurp $tmp/flash/unifi2960x.set] "apply=on"]
set alive {192.168.1.10 192.168.1.20}; go 192.168.1.20
expect "another controller" [has [slurp $tmp/flash/unifi2960x.set] "apply=auto\ninform=http://192.168.1.20:8080/inform\nuplink=Gi1/0/48\nreset=1"]
set brief "Vlan1   unassigned  YES unset  up  down"; go; expect "asks for an address" [expr {[has $conf "ip address dhcp"] && [has $shown "no address received"]}]
real_file delete -force $tmp
real_puts "ok   2960x/install.tcl"
