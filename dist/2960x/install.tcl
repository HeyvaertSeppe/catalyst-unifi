# On the switch, in enable mode:   tclsh usbflash0:install.tcl      (or flash:install.tcl)
# Puts the agent on the flash, asks for the controller's address and makes IOS start it. Run it again to update.
# IOS has Tcl 8.3.4: no eq, ne, dict or {*}.
# on a real switch, flush fails once ios_config has been used ("bad file number"); so it may, and nothing is asked after that
proc ask {q} { puts -nonewline $q; catch {flush stdout}; return [string trim [gets stdin]] }
proc stop {why} { puts "\n!! $why"; error "installation stopped" }
proc find {name} { foreach d {usbflash0: usbflash1: flash:} { if {[file exists $d$name]} { return $d$name } }; return "" }
proc install {} {
    set me [find unifi2960x.tcl]
    foreach d {usbflash0: usbflash1:} { if {[file exists ${d}unifi2960x.tcl]} { set me ${d}unifi2960x.tcl; break } }
    if {[string equal $me ""]} { stop "unifi2960x.tcl is not on the USB stick and not in flash:" }
    set v [exec "show version"]
    if {![regexp {WS-C2960X[A-Z0-9-]*} $v model]} {
        puts "This does not look like a 2960-X. The agent was made for that model."
        if {![string match -nocase y* [ask "Go on anyway? (y/n) "]]} { stop "nothing was changed" }
        set model "this switch"
    }
    foreach c {socket binary fconfigure clock ios_config} { if {![llength [info commands $c]]} { stop "the Tcl of this IOS has no '$c'. Use IOS 15.2(7)E or later; the agent cannot run without it." } }

    puts "\n1. The agent goes to the flash of $model"
    if {![string equal $me flash:unifi2960x.tcl]} {
        set f [open $me r]; set text [read $f]; close $f
        if {[string first "proc gcm_open" $text] < 0 || [string first "proc console" $text] < 0} { stop "$me is damaged; copy it again" }
        set f [open flash:unifi2960x.tcl w]; puts -nonewline $f $text; close $f
    }
    # a file of its own, because not every IOS hands words after the file name to a script
    set f [open flash:unifi2960x-run.tcl w]; puts $f "set argv run\nsource flash:unifi2960x.tcl"; close $f

    puts "\n2. The address of the switch"
    set ip ""
    regexp {\n\S+\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\s[^\n]*up\s+up} "\n[exec {show ip interface brief}]" x ip
    if {[string equal $ip ""]} {
        puts "It has none. Asking your router for one, on VLAN 1..."
        ios_config "interface Vlan1" "ip address dhcp" "no shutdown"
        for {set i 0} {$i < 12 && [string equal $ip ""]} {incr i} { after 5000; regexp {Vlan1\s+([0-9]+\.[0-9.]+)\s} [exec "show ip interface brief"] x ip }
        if {[string equal $ip ""]} { stop "no address received. Connect the switch to your network, or set an address, and run this again." }
    }
    puts "   $ip"

    puts "\n3. The UniFi controller"
    set old ""; set text ""
    if {[file exists flash:unifi2960x.set]} { set f [open flash:unifi2960x.set r]; set text [read $f]; close $f; regexp {inform=http://([0-9.]+):} $text x old }
    while 1 {
        set a [ask "   Its IP address[expr {[string equal $old ""] ? "" : " ($old)"}]: "]
        if {[string equal $a ""]} { set a $old }
        if {![regexp {^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$} $a]} { puts "   Type an address like 192.168.1.10"; continue }
        puts "   Trying $a, port 8080..."
        if {![catch {socket $a 8080} s]} { catch {close $s}; puts "   It answers."; break }
        puts "   No answer there."
        if {[string match -nocase y* [ask "   Use it all the same? (y/n) "]]} break
    }
    if {![string equal $a $old]} {
        # what was chosen before belongs to the former controller, except the uplink
        set up ""; regexp {uplink=([A-Za-z0-9/]+)} $text x up; set n 0; regexp {reset=([0-9]+)} $text x n
        set f [open flash:unifi2960x.set w]; puts $f "apply=auto\ninform=http://$a:8080/inform\nuplink=$up\nreset=[expr {[string equal $old ""] ? $n : $n + 1}]\nrestart=off"; close $f
    }

    puts "\n4. How fast this switch does UniFi's encryption (this takes some seconds)"
    set ::argv test; set ::words {}
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}} e]} { stop "the agent does not run on this IOS: $e" }

    puts "\n5. A backup of the present configuration"
    set ::NORUN 1
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}; backup} b]} { stop "no backup: $b" }
    puts "   flash:$b"

    puts "\n6. Starting it, now and after every restart of the switch"
    ios_config "event manager applet unifi2960x" "event timer watchdog time 300 maxrun 900" \
        "action 1.0 cli command \"enable\"" "action 2.0 cli command \"terminal length 0\"" "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""
    ios_config "alias exec unifi tclsh flash:unifi2960x.tcl"
    if {[string first "event manager applet unifi2960x" [exec "show running-config"]] < 0} { stop "IOS did not take the applet. Look at: show event manager version" }
    puts "\nDone. Within five minutes this switch appears in UniFi: press Adopt there."
    puts "Then let UniFi take over the settings of this switch: paste unifi-import.js in the browser (see the guide)."
    puts "Until UniFi has exactly the same settings, nothing changes on the switch. To see how far it is: unifi plan"
    puts "When all is well, keep it for after a restart: write memory"
}
if {[catch {install} problem]} { if {![string equal $problem "installation stopped"]} { puts "\n!! $problem" } }
