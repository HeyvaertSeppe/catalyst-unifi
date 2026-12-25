# tclsh tests/install_test.tcl - runs install.tcl against a pretend IOS and checks what it types.
set log {}; array set state {iox 0 gs 0 ip 0 cfg 0 tries 0}
rename exec real_exec; rename after real_after; rename file real_file; rename puts real_puts
proc after {ms} {}
proc puts {args} { append ::shown [lindex $args end] "\n" }
proc file {op name} { if {[string equal $name "usbflash0:unifi3650.tar"]} { return 1 }; if {[string match *config.json $name]} { return $::state(cfg) }; return 0 }
proc ios_config {args} { lappend ::log "conf: [join $args { / }]"; if {[string equal [lindex $args 0] iox]} { set ::state(iox) 1 } }
proc exec {cmd} {
    lappend ::log $cmd
    switch -glob -- $cmd {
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

set check "IOS access: ok, WS-C3650"; set shown ""; set web "Page on port 443: ok"
source $dir/install.tcl
expect "dhcp" [expr {[lsearch -glob $log "conf: interface GigabitEthernet0/0 / ip address dhcp*"] >= 0}]
expect "applet" [expr {[lsearch -glob $log "conf: event manager applet unifi-agent*boot.py\""] >= 0}]
expect "order" [expr {[lsearch -glob $log "*archive tar*"] < [lsearch -glob $log "*ctl.py check"]}]
expect "address" [string match "*The new one:  https://192.168.1.9\n*" $shown]
expect "Cisco's page goes first" [expr {[lsearch -exact $log "conf: no ip http secure-server / no ip http server"] >= 0 && [lsearch -exact $log "conf: no ip http secure-server / no ip http server"] < [lsearch -glob $log "*ctl.py web"]}]
expect "and stays away" [expr {[lsearch -exact $log "conf: ip http secure-server"] < 0}]

set log {}; set shown ""; set state(cfg) 1        ;# an update: password kept, old agent out first
source $dir/install.tcl
expect "no new password" [expr {[lsearch -glob $log "*ctl.py password"] < 0}]
expect "old agent removed first" [expr {[lsearch -glob $log "delete*agent"] < [lsearch -glob $log "archive*"] && [lsearch -glob $log "delete*agent"] > 0}]

set log {}; set shown ""; set web "Page on port 443: sudo: a password is required"
source $dir/install.tcl
expect "Cisco's page is put back when the new one cannot run there" [expr {[lsearch -exact $log "conf: ip http secure-server"] >= 0 && [lsearch -exact $log "conf: ip http server"] >= 0 && [string match "*http://192.168.1.9:8880\n*" $shown] && [string match "*a password is required*" $shown]}]

set log {}; set shown ""; set check "IOS access FAILED: x"
source $dir/install.tcl
expect "stops on a failed check" [expr {[string match "*Nothing was started*" $shown] && [lsearch -glob $log "*boot.py*"] < 0}]
real_puts "ok   install.tcl"
