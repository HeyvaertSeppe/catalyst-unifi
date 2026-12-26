# tclsh tests/install_test.tcl - runs dist/install.tcl on a 3650, against a pretend IOS, and checks what it types; and which version every model gets.
set log {}; array set state {iox 0 gs 0 ip 0 cfg 0 tries 0}
rename exec real_exec; rename after real_after; rename file real_file; rename puts real_puts
proc after {ms} {}
proc puts {args} { append ::shown [lindex $args end] "\n" }
set stick usbflash0:unifi3650.tar; set net 1; set cut 0; set lst ""
proc file {op name} { if {[string equal $op extension]} { return .tar }; if {[string equal $name $::stick]} { return 1 }; if {[string match flash:unifi-get.* $name]} { return [info exists ::got($name)] }; if {[string match *config.json $name]} { return $::state(cfg) }; return 0 }
rename open real_open; rename read real_read; rename close real_close
proc open {p {m r}} { if {[string equal $p flash:unifi-get.ca]} { return null }; if {[string equal $p flash:unifi-get.lst]} { return lst }; return [eval real_open [list $p $m]] }
proc read {f args} { if {[string equal $f lst]} { return $::lst }; return [eval real_read $f $args] }
proc close {f} { if {[lsearch {null lst} $f] < 0} { real_close $f } }
proc puts {args} { if {[string equal [lindex $args 1] null]} return; append ::shown [lindex $args end] "\n" }
proc ios_config {args} { if {[string match "*source-interface Gig*" [lindex $args 0]]} { set ::net 1 }; lappend ::log "conf: [join $args { / }]"; if {[string equal [lindex $args 0] iox]} { set ::state(iox) 1 } }
proc exec {cmd} {
    lappend ::log $cmd
    switch -glob -- $cmd {
        "show version" { return $::version }
        "archive tar /table *" { return "agent/agent.py (40000 bytes)\n[expr {[string match *$::bad [lindex $cmd 3]] ? "%Error: premature end" : "README.md (9 bytes)"}]" }
        "copy https:*" { if {!$::net} { return "%Error opening [lindex $cmd 1] (Host is unreachable)" }; set ::got([lindex $cmd 2]) 1; return "9999 bytes copied in 2 secs" }
        "verify /md5 *" { return "verify /md5 ([lindex $cmd 2]) = [expr {$::cut ? "0" : "d"}]41d8cd98f00b204e9800998ecf8427e" }
        "show hosts" { return "Name servers are 192.168.1.1" }
        "show running-config" { return "interface GigabitEthernet0/0\n vrf forwarding Mgmt-vrf\nend" }
        "delete /force *" { catch {unset ::got([lindex $cmd 2])} }
        "show iox-service" { incr ::state(tries); return "IOx service (CAF)    : [expr {$::state(iox) && $::state(tries) > 3 ? {Running} : {Not Running}}]" }
        "guestshell run echo ready" { if {$::state(gs)} { return ready }; error "Guest shell is not enabled" }
        "guestshell enable" { set ::state(gs) 1; return "Guestshell enabled successfully" }
        "show running-config int*" { return "interface GigabitEthernet0/0\n vrf forwarding Mgmt-vrf\n no ip address" }
        "*ctl.py check" { return $::check }
        "*ctl.py web" { return $::web }
        "show running-config | include ^ip http" { return "ip http server\nip http authentication local\nip http secure-server\n" }
        "*ctl.py password" { return "Dashboard password: x" }
        "show ip interface brief" { return "GigabitEthernet0/0     192.168.1.9     YES DHCP   up   up" }
    }
    return ""
}
proc expect {what ok} { if {!$ok} { real_puts "FAIL $what\n$::shown\n[join $::log \n]"; exit 1 } }
set dir [real_file dirname [real_file dirname [info script]]]

set version "Cisco IOS XE Software, Version 16.12.05b\ncisco WS-C3650-12X48UQ (MIPS) processor (revision L0) with 866270K/6147K bytes of memory.\nModel Number                       : WS-C3650-12X48UQ\n"
set bad nothing; set check "IOS access: ok, WS-C3650"; set shown ""; set web "Page on port 443: ok"
source $dir/dist/install.tcl
expect "dhcp" [expr {[lsearch -glob $log "conf: interface GigabitEthernet0/0 / ip address dhcp*"] >= 0}]
expect "applet" [expr {[lsearch -glob $log "conf: event manager applet unifi-agent*boot.py\""] >= 0}]
expect "order" [expr {[lsearch -glob $log "archive tar /xtract*"] < [lsearch -glob $log "*ctl.py check"]}]
expect "address" [string match "*The new one:  https://192.168.1.9\n*" $shown]
expect "Cisco's page goes first" [expr {[lsearch -exact $log "conf: no ip http secure-server / no ip http server"] >= 0 && [lsearch -exact $log "conf: no ip http secure-server / no ip http server"] < [lsearch -glob $log "*ctl.py web"]}]
expect "and stays away" [expr {[lsearch -exact $log "conf: ip http secure-server"] < 0}]

set log {}; set shown ""; set state(cfg) 1        ;# an update: password kept, old agent out first
source $dir/dist/install.tcl
expect "no new password" [expr {[lsearch -glob $log "*ctl.py password"] < 0}]
expect "old agent removed first" [expr {[lsearch -glob $log "delete*agent"] < [lsearch -glob $log "archive tar /xtract*"] && [lsearch -glob $log "delete*agent"] > 0}]

set log {}; set shown ""; set web "Page on port 443: sudo: a password is required"
source $dir/dist/install.tcl
expect "Cisco's page is put back when the new one cannot run there" [expr {[lsearch -exact $log "conf: ip http secure-server"] >= 0 && [lsearch -exact $log "conf: ip http server"] >= 0 && [string match "*http://192.168.1.9:8880\n*" $shown] && [string match "*a password is required*" $shown]}]

set log {}; set shown ""; set check "IOS access FAILED: x"
source $dir/dist/install.tcl
expect "stops on a failed check" [expr {[string match "*Nothing was started*" $shown] && [lsearch -glob $log "*boot.py*"] < 0}]

# which version for which switch
expect "says which switch it is" [string match "*This is a WS-C3650-12X48UQ: 48 ports, with PoE, 12 of them up to 10 Gbps.\nSo it gets the version for the Catalyst 3650.\n*" $shown]
set check "IOS access: ok, WS-C3650"; set web "Page on port 443: ok"
set stick none; set lst "# x\ncatalyst-3650 1.9.0 2026-12-30 9999 aa d41d8cd98f00b204e9800998ecf8427e dist/unifi3650.tar | News\nend"; set log {}; set shown ""; set net 0
source $dir/dist/install.tcl
expect "gets it from GitHub, through the management port" [expr {[string match "*Version 1.9.0, and its checksum is right*Done.*" $shown] && [lsearch -exact $log "archive tar /xtract flash:unifi-get.tar flash:unifi3650"] >= 0 && ![array size got]}]
expect "and takes back what it set for that" [expr {[lsearch -exact $log "conf: no ip http client source-interface"] >= 0 && [lsearch -glob $log "conf: no ip host vrf Mgmt-vrf raw*"] >= 0 && [lsearch -exact $log "conf: file prompt alert"] >= 0}]
set log {}; set shown ""; set cut 1; source $dir/dist/install.tcl
expect "a wrong checksum" [expr {[string match "*did not arrive whole*Or put unifi3650.tar next to install.tcl*" $shown] && [lsearch -glob $log "*xtract*"] < 0 && [lsearch -glob $log "guestshell*"] < 0}]
set cut 0; set stick usbflash0:unifi3650.tar; set bad unifi3650.tar; set log {}; set shown ""; source $dir/dist/install.tcl
expect "a damaged file" [expr {[string match "*usbflash0:unifi3650.tar is damaged*Version 1.9.0*" $shown] && [lsearch -exact $log "archive tar /xtract flash:unifi-get.tar flash:unifi3650"] >= 0}]
set log {}; set shown ""; set version "Cisco IOS Software, IOS-XE Software, Catalyst L3 Switch Software (CAT3K_CAA-UNIVERSALK9-M), Version 03.06.05E RELEASE SOFTWARE (fc2)\ncisco WS-C3650-24TS (MIPS) processor"
source $dir/dist/install.tcl
expect "too old an IOS" [expr {[string match "*This is a WS-C3650-24TS: 24 ports, no PoE.*runs IOS-XE 03.06.05E, which has no Guest Shell*" $shown] && [lsearch -glob $log "conf:*"] < 0}]
proc gets {f} { append ::shown "(asked)"; return $::answer }
foreach {text kind answer} {
    "Cisco IOS XE Software, Version 16.12.08\ncisco WS-C3850-48P (MIPS) processor\nModel Number : WS-C3850-48P" 3650 n
    "Cisco IOS Software, C3560 Software, Version 15.0(2)SE11\ncisco WS-C3560-48PS (PowerPC405) processor\nModel number : WS-C3560-48PS-S" 2960 n
    "Cisco IOS XE Software, Version 17.09.04a\ncisco C9300-48P (X86) processor with 1331521K bytes of memory.\nModel Number                       : C9300-48P" 3650 no
} {
    set version $text; set log {}; set shown ""; regexp {: (\S+)$} $text x name; source $dir/dist/install.tcl
    expect "another switch: $name" [expr {[string match "*This is a $name. Project UniFied is made for the Catalyst 2960 and 3650.*The version for the Catalyst $kind comes closest*(asked)*nothing was changed*" $shown] && [lsearch -glob $log "conf:*"] < 0}]
}
set done 0
foreach l [split [real_exec python3 -B -c "import sys; sys.path.insert(0, '$dir/tests'); import models; print('\\n'.join(' '.join((m, w\['kind'\], str(w\['front'\]), str(len(w\['poe'\])), str(w.get('fast', 0)))) for m, w in models.ALL.items()))"] "\n"] {
    foreach {m kind n poe fast} $l break
    foreach v [list "cisco $m (MIPS) processor (revision B0)\nModel number   : $m\n" "cisco $m (APM86XXX) processor" "*    1 52    $m         15.2(7)E3"] { expect "which $m" [string equal [which $v] [list $m $kind]] }
    set say ": $n ports, [expr {$poe == $n ? "with PoE" : $poe ? "$poe of them with PoE" : "no PoE"}][expr {$fast ? ", $fast of them up to 10 Gbps" : ""}]"
    expect "about $m: [about $m]" [string equal [about $m] $say]
    incr done
}
expect "all models" [expr {$done == 126}]
real_puts "ok   dist/install.tcl on a 3650, and which version each of $done models gets"
