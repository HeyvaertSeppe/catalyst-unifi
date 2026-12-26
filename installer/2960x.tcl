# --- every Catalyst 2960: the agent is a Tcl script. EEM starts it on a 2960-X, and kron on the others, which have no EEM ---
# waits for the agent's answer to a question of the page
proc answered {id times} {
    for {set i 0} {$i < $times} {incr i} { after 2000; set got ""; catch {set f [open flash:unifi2960x.out r]; set got [read $f]; close $f}; if {[regexp "id=$id\n" $got]} { return 1 } }
    return 0
}
proc start_eem {} {
    ios_config "event manager applet unifi2960x" "event timer watchdog time 300 maxrun 900" \
        "action 1.0 cli command \"enable\"" "action 2.0 cli command \"terminal length 0\"" "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""
    uplevel #0 boot_applet
    # what the page asks for. Not every IOS hands words to a script, so it is tried, and there is a second way
    set began {"event none maxrun 280" "action 1.0 cli command \"enable\""}
    foreach way {
        {"action 2.0 cli command \"tclsh flash:unifi2960x.tcl web $_none_arg1 $_none_arg2 $_none_arg3 $_none_arg4\""}
        {"action 2.0 cli command \"tclsh\"" "action 3.0 cli command \"set argv {web $_none_arg1 $_none_arg2 $_none_arg3 $_none_arg4}\"" "action 4.0 cli command \"source flash:unifi2960x.tcl\"" "action 5.0 cli command \"tclquit\""}
    } {
        catch {ios_config "no event manager applet unifi-web"}
        set cmd [list ios_config "event manager applet unifi-web"]
        foreach x [concat $began $way] { lappend cmd $x }
        eval $cmd
        set id [expr {[clock seconds] % 1000000}]; catch {exec "event manager run unifi-web $id test x x"}
        if {[answered $id 20]} { return 1 }
    }
    return 0
}
proc start_kron {} {
    puts "   This IOS has no EEM. So its scheduler, kron, starts the agent: every two minutes, when it does not run already."
    ios_config "kron policy-list unifi2960x" "cli tclsh flash:unifi2960x-run.tcl"
    ios_config "kron occurrence unifi2960x in 2 recurring" "policy-list unifi2960x"
    catch {ios_config "scripting tcl low-memory 4194304"}        ;# when memory runs out, the switch comes before the agent
    if {[string first "kron occurrence unifi2960x" [exec "show running-config"]] < 0} { stop "IOS did not take that either. Look at: show kron schedule" }
    if {[clock seconds] < 1735689600} { puts "   !! The clock of the switch is wrong, and kron needs it:  ntp server <address of a time server>" }
    puts "   Waiting for it to start (up to 5 minutes)..."
    # a question like those of the page shows that kron has started it, and that the buttons will work
    set id [expr {[clock seconds] % 1000000}]; catch {exec "show clock | redirect flash:unifi-ask_${id}_test_x_x"}
    if {[answered $id 150]} { return 1 }
    puts "   !! It has not started yet. Look at:  show kron schedule   and   show logging | include UNIFI"
    return 0
}
proc install_2960x {model v} {
    foreach c {socket binary fconfigure clock ios_config} { if {![llength [info commands $c]]} { stop "the Tcl of this IOS has no '$c'. Use IOS 15.2(7)E or later; the agent cannot run without it." } }

    puts "\n1. The page of the switch: who may sign in"
    set run [exec "show running-config"]
    set login ""; set auth ""
    regexp -line {^ip http authentication (.*)$} $run x auth
    regexp -line {^username (\S+) privilege 15 } $run x login
    set new {}
    if {[string match aaa* $auth]} { puts "   Whoever your AAA settings give privilege 15."
    } elseif {![string equal $login ""] && ![string equal $auth enable]} { puts "   The users of the switch with privilege 15, like $login. The password is the one for SSH."
        if {[string equal $auth ""]} { lappend new "ip http authentication local" }
    } elseif {![string equal $auth local] && [regexp -line {^enable (secret|password) } $run]} { puts "   Leave the user name empty; the password is the enable password."
    } else {
        puts "   This switch has no user yet, and its page needs one."
        while 1 { set login [ask "   A name for it (admin): "]; if {[string equal $login ""]} { set login admin }; if {[regexp {^[A-Za-z][A-Za-z0-9_.-]*$} $login]} break; puts "   Letters and digits only, please." }
        while 1 { set word [ask "   A password for it: "]; if {[regexp {^[!->@-~]+$} $word] && [string length $word] >= 8} break; puts "   At least 8 characters, without spaces and question marks." }
        set new [list "username $login privilege 15 secret $word" "ip http authentication local"]
    }

    puts "\n2. The address of the switch"
    # A switch can have an address in more than one VLAN. The one to show is the one that you are signed in on.
    set ip ""; set all {}; set on ""
    foreach l [split [exec {show ip interface brief}] "\n"] {
        if {[regexp {^\s*(\S+)\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\s.*up\s+up} $l x n a]} { lappend all $a; set where($a) $n } }
    catch { foreach l [split [exec "show tcp brief"] "\n"] {
        if {[regexp {\s([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\.(22|23)\s.*ESTAB} $l x a] && [lsearch -exact $all $a] >= 0 && [lsearch -exact $on $a] < 0} { lappend on $a } } }
    if {[llength $on] == 1} { set ip [lindex $on 0] } elseif {[llength $all]} { set ip [lindex $all 0] }
    if {[string equal $ip ""]} {
        puts "It has none. Asking your router for one, on VLAN 1..."
        ios_config "interface Vlan1" "ip address dhcp" "no shutdown"
        for {set i 0} {$i < 12 && [string equal $ip ""]} {incr i} { after 5000; regexp {Vlan1\s+([0-9]+\.[0-9.]+)\s} [exec "show ip interface brief"] x ip }
        if {[string equal $ip ""]} { stop "no address received. Connect the switch to your network, or set an address, and run this again." }
    }
    puts "   $ip[expr {[llength $on] == 1 ? "   (you are signed in on this one)" : ""}]"
    set others {}
    foreach a $all { if {![string equal $a $ip]} { lappend others $a; puts "   $a   (another one, on $where($a))" } }
    if {[llength $others]} { puts "   They come from the settings that the switch had already: one for each VLAN interface with an address. Nothing changes there." }

    puts "\n3. The version for this switch goes to its flash"
    set me [agent_file 2960x unifi2960x.tcl]
    if {![string equal $me flash:unifi2960x.tcl]} {
        set f [open $me r]; set text [read $f]; close $f
        set f [open flash:unifi2960x.tcl w]; puts -nonewline $f $text; close $f
        remove unifi-get.tcl
    }
    # an applet that does nothing tells whether this IOS really has EEM: older ones know the word only
    catch {ios_config "event manager applet unifi-try" "event none" "action 1.0 syslog msg \"unifi\""}
    set eem [expr {[string first "event manager applet unifi-try" [exec "show running-config"]] >= 0}]
    catch {ios_config "no event manager applet unifi-try"}
    # a file of its own, because not every IOS hands words after the file name to a script. It also puts the version before an
    # update back, when the new one was started three times and never got through a round.
    # Without EEM, kron starts it every two minutes, also while it runs. Who runs says so in unifi2960x.on, and then there is nothing
    # to do, unless that was before the switch restarted
    set f [open flash:unifi2960x-run.tcl w]
    puts $f {proc slurp {n} { set t ""; catch {set f [open flash:$n r]; set t [read $f]; close $f}; return $t }
proc spit {n t} { set f [open flash:$n w]; puts -nonewline $f $t; close $f }
set AGAIN 1
if {[string length [set on [slurp unifi2960x.on]]]} {
    set now [clock seconds]; set KRON $now-[expr {abs([clock clicks]) % 100000}]
    if {[regexp {^\S+ ([0-9]+)} $on x t] && $now >= $t && $now - $t < 600} {
        set v [exec "show version"]; set up 0
        foreach {u s} {year 31536000 week 604800 day 86400 hour 3600 minute 60} { if {[regexp "uptime is\[^\n\]*?(\[0-9\]+) $u" $v x n]} { incr up [expr {$n * $s}] } }
        set AGAIN [expr {$now - $up > $t}]
    }
    if {$AGAIN} { spit unifi2960x.on "$KRON $now\n" }
}
for {set i 0} {$AGAIN && ($i < 2 || [info exists KRON])} {incr i} {
    set AGAIN 0; set BEGAN [clock seconds]; set bad 0
    if {[regexp {^([0-9]+) ([0-9.]+)} [slurp unifi2960x.try] x n v]} {
        if {$n < 3} { spit unifi2960x.try "[expr {$n + 1}] $v" } elseif {[string length [set t [slurp unifi2960x.old]]] > 9999} { spit unifi2960x.tcl $t; spit unifi2960x.try "bad $v" }
    }
    set argv run
    if {[catch {source flash:unifi2960x.tcl} e]} { set bad 1; catch {exec "send log 5 UNIFI: the agent does not start: $e"} }
    if {[info exists KRON] && [string match "$KRON *" [slurp unifi2960x.on]]} {
        if {$bad} { set AGAIN 0; spit unifi2960x.on "-\n" } else { set AGAIN 1; if {[clock seconds] - $BEGAN < 20} { after 15000 } }
    } elseif {[info exists KRON]} { set AGAIN 0 }
}}
    close $f
    set f [open flash:unifi2960x.try w]; puts $f ok; close $f
    if {$eem} { remove unifi2960x.on } elseif {![file exists flash:unifi2960x.on]} { set f [open flash:unifi2960x.on w]; puts $f -; close $f }

    puts "\n4. How fast this switch does UniFi's encryption (this takes some seconds)"
    set ::argv test; set ::words {}
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}} e]} { stop "the agent does not run on this IOS: $e" }

    puts "\n5. A backup of the present configuration"
    set ::NORUN 1
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}; backup} b]} { stop "no backup: $b" }
    puts "   flash:$b"

    puts "\n6. The UniFi controller"
    uplevel #0 { load_set; load_state }
    if {![catch {uplevel #0 { read_version; lindex [model] 1 }} m]} { puts "   In UniFi this switch is a $m" }
    # what was typed earlier stays; else the agent looks for it, now and later
    set text ""; set old ""
    if {[file exists flash:unifi2960x.set]} { set f [open flash:unifi2960x.set r]; set text [read $f]; close $f; regexp {inform=http://([0-9.]+):} $text x old }
    if {![string length $text]} { set f [open flash:unifi2960x.set w]; puts $f "apply=auto\ninform=\nuplink=\nreset=0\nrestart=off\nupdate=offer"; close $f }
    set known $::ST(adopted)
    if {[string length $old]} { puts "   $old, as it was. To have it found by itself: unifi controller auto" } else {
        uplevel #0 { load_set; load_state }
        if {$known} { puts "   This switch is adopted already, through $::ST(url)" } else {
            puts "   Looking for it in the network of this switch. This takes up to three minutes..."
            if {[catch {uplevel #0 {read_version; read_macs; find_uplink; seek "" 170}} found]} { puts "   $found"; set found "" }
            if {[llength $found]} { puts "   Found: [join $found {, }]"; uplevel #0 [list take_found $found]
            } else { puts "   Not found yet. The agent goes on looking. Is it in another network? Then type: unifi controller <its IP address>" }
        }
    }

    puts "\n7. Starting it, now and after every restart of the switch"
    uplevel #0 { load_set }; set ::SET(start) [expr {$eem ? "eem" : "kron"}]; save_set; tell_page
    set buttons [expr {$eem ? [start_eem] : [start_kron]}]
    ios_config "alias exec unifi tclsh flash:unifi2960x.tcl"
    if {$eem && [string first "event manager applet unifi2960x" [exec "show running-config"]] < 0} { stop "IOS did not take the applet. Look at: show event manager version" }

    puts "\n8. Its page, on port 443, in the place of Cisco's"
    foreach n {home.html home.shtml index.html} {
        if {[file exists flash:$n]} { set f [open flash:$n r]; set was [read $f]; close $f
            if {[string first unifi-web $was] < 0} { set f [open flash:$n.old w]; puts -nonewline $f $was; close $f; puts "   Your own flash:$n is now flash:$n.old" } }
        set f [open flash:$n w]
        if {[string equal $n home.html]} { puts -nonewline $f $::PAGE } else { puts $f "<!doctype html><meta http-equiv=\"refresh\" content=\"0;url=/home.html\"><!-- unifi-web -->" }
        close $f
    }
    # its own files instead of Cisco's; the certificate is made by IOS when there is none yet
    foreach l [concat $new [list "ip http path flash:" "ip http secure-server"]] { ios_config $l }
    catch {ios_config "ip http timeout-policy idle 60 life 1800 requests 500"}
    for {set i 0; set https 0} {$i < 20 && !$https} {incr i} { if {$i} { after 3000 }; set https [regexp -nocase {secure server status:\s*Enabled} [exec "show ip http server secure status"]] }
    # before 15.2, IOS has only the encryption that browsers stopped accepting
    set weak [regexp {Version (12|15\.[01])[.(]} $v]
    if {$https && !$weak} { ios_config "no ip http server"; set url https://$ip } elseif {$https} { ios_config "ip http server"; set url http://$ip
        puts "   The encryption of this IOS is too old for today's browsers, so the page is on port 80 too. Your password goes over the network readable: let only your own computer in."
    } else { ios_config "ip http server"; set url http://$ip
        puts "   This IOS does not start HTTPS (see: show ip http server secure status), so the page is on port 80, without encryption." }
    if {!$buttons} { puts "   The page can show everything, but its buttons do not work on this IOS: use the commands of `unifi` instead." }
    puts "   Cisco's page is gone. The new one:  $url   (your browser warns once about the certificate of the switch)"
    if {$https && !$weak} { puts "   Type https:// in front of the address too. Without it the browser says that the connection was refused, because port 80 is closed." }
    if {[llength $others]} { puts "   It is on the other address of the switch too: [join $others {, }]" }

    if {$known} { puts "\nDone. The switch stays adopted: there is nothing to press in UniFi. If UniFi took over its settings before, that stays too."
        puts "If not, do it now:" } else { puts "\nDone. Within [expr {$eem ? "a minute or two" : "five minutes"}] this switch appears in UniFi: press Adopt there. Then:" }
    puts "Let UniFi take over the settings of this switch: paste unifi-import.js in the browser (see the guide)."
    puts "Until UniFi has exactly the same settings, nothing changes on the switch. To see how far it is: unifi plan"
    puts "When all is well, keep it for after a restart: write memory"
    # its own applet for the start of the switch hears this and starts the agent now, unless one runs already
    if {$eem} { catch { if {[string first unifi2960x [exec "show event manager policy active"]] < 0} { exec "send log 5 UNIFI: starting now, as after SYS-5-RESTART" } } }
}
