# Runs on a Catalyst 2960-X under IOS's own tclsh and makes it appear in UniFi Network as a PoE switch.
#
# An EEM applet starts this file every five minutes; it works for a little less than that and stops. So a crash or a
# hang costs minutes, not the switch. Written for Tcl 8.3.4 (IOS): no eq, ne, dict, lassign or {*}, integers of 32 bits.
#
# Files: flash:unifi2960x.set   what you choose (written by `unifi` only)
#        flash:unifi2960x.a/.b  the adoption and UniFi's settings, twice, written only when they change
#        flash:unifi2960x.now, .html  what the page of the switch shows of those; the page fetches it as it was fetched itself
#        flash:unifi2960x-out.html  the agent's answer to a button of the page
#        flash:unifi2960x-boot.tcl  starts the agent right after a restart of the switch
#        and those of update.tcl

set VERSION 2.6.3
# UniFi shows its Update button when the version it knows differs from the reported one and is not older than the required one
# (UniFi Network 10.6). So the agent reports its own version, after a 99 that no switch of Ubiquiti has, and requires what no
# version is, until there is a new version of the agent.
set FIRMWARE 99.$VERSION
set DEFKEY ba86f2bbe107c7c57eb5f2690775c712
set ROUND 288
if {[info exists env(ROUND)]} { set ROUND $env(ROUND) }
if {![info exists FLASH]} { set FLASH "flash:" }

# --- IOS -------------------------------------------------------------------------------------------------------------
proc show {cmd} {
    if {[catch {exec $cmd} out]} { error "$cmd: failed" }
    if {[regexp {%[ ]?(Invalid input|Incomplete command|Ambiguous)} $out]} { error "$cmd: not supported by this IOS" }
    regsub -all "\r" $out "" out
    return $out
}
proc show? {cmd} { if {[catch {show $cmd} out]} { return "" }; return $out }

# IOS's answer is only a hint: whether a line worked is decided by reading the running configuration again.
proc type {lines} {
    foreach l $lines { if {![regexp {^[ -~]+$} $l] || [string first "?" $l] >= 0} { log "refused to type a line with odd characters"; return } }
    if {[catch {eval ios_config $lines} out]} { log "IOS did not take: [lindex $lines 0]" }
}
proc log {text} {
    regsub -all {["?\r\n]} [string range $text 0 200] " " text
    catch {exec "send log 5 UNIFI: $text"}
}
proc short {name} {
    foreach {long s} {TenGigabitEthernet Te GigabitEthernet Gi FastEthernet Fa Port-channel Po} { regsub "^$long" $name $s name }
    return $name
}
# Gi1/0/5, as a switch that can be in a stack says it, or Fa0/5 and Gi0/1
proc port? {name} { return [regexp {^(Fa|Gi|Te)([0-9]+/)?0/[0-9]+$} $name] }
proc rate {p} { return [expr {[string match Te* $p] ? 10000 : [string match Fa* $p] ? 100 : 1000}] }
proc mac {m} {
    regsub -all {[^0-9a-fA-F]} $m "" m
    if {[string length $m] != 12} { return "" }
    set m [string tolower $m]; set out {}
    foreach i {0 2 4 6 8 10} { lappend out [string range $m $i [expr {$i + 1}]] }
    return [join $out :]
}
proc dotted {m} { regsub -all ":" $m "" m; return [string range $m 0 3].[string range $m 4 7].[string range $m 8 11] }

# Counters pass 32 bits, where Tcl 8.3 has no integers: they are kept as text and calculated as doubles.
proc less {a b} { set v [expr {double("$a.0") - double("$b.0")}]; return [format %.0f [expr {$v < 0 ? 0.0 : $v}]] }

# --- files -------------------------------------------------------------------------------------------------------------
proc read_file {name} {
    if {[catch {open $name r} f]} { return "" }
    set bad [catch {read $f} text]; catch {close $f}
    if {$bad} { return "" }
    regsub -all "\r" $text "" text
    return $text
}
proc write_file {name text} { set f [open $name w]; puts -nonewline $f $text; close $f }

proc load_set {} {
    global SET FLASH
    catch {unset SET}
    array set SET {apply off uplink "" inform "" reset 0 restart off retry 0 auto 0 pace fast update offer}
    foreach l [split [read_file ${FLASH}unifi2960x.set] "\n"] { if {[regexp {^([a-z]+)=(.*)$} $l x k v]} { set SET($k) $v } }
}
proc save_set {} {
    global SET FLASH
    set t ""
    foreach k [lsort [array names SET]] { append t "$k=$SET($k)\n" }
    write_file ${FLASH}unifi2960x.set $t
    tell_page
}
proc fresh {} {
    global ST DEFKEY
    array set ST [list key $DEFKEY adopted 0 cfgversion ? url "" cfg "" blocked "" vlans "" channels "" sessions "" drops "" routing 0 noroute "" retry 0 ver "" last 0 reset 0 same 0 auto 0 ctl "" ctlurl "" found "" shown "" nr 0]
}
proc parse_state {text} {
    global ST
    if {![regexp {\nend\n$} $text]} { return 0 }
    set cfg {}
    foreach l [split $text "\n"] {
        if {[string match "c *" $l]} { lappend cfg [string range $l 2 end]
        } elseif {[regexp {^([a-z]+)=(.*)$} $l x k v]} { set ST($k) $v }
    }
    set ST(cfg) [join $cfg "\n"]
    return 1
}
# The newer of the two that is complete: a power cut spoils at most the one being written.
proc load_state {} {
    global ST FLASH STEXT
    fresh
    set best ""; set nr -1
    foreach x {a b} {
        set t [read_file ${FLASH}unifi2960x.$x]
        if {[regexp {\nend\n$} $t] && [regexp {(^|\n)nr=([0-9]+)\n} $t x1 x2 n] && $n > $nr} { set best $t; set nr $n }
    }
    if {$nr >= 0} { parse_state $best }
    set STEXT [state_text]
}
proc state_text {} {
    global ST
    set t ""
    foreach k [lsort [array names ST]] { if {[lsearch {cfg nr last} $k] < 0} { append t "$k=$ST($k)\n" } }
    foreach l [split $ST(cfg) "\n"] { append t "c $l\n" }
    return $t
}
# What the page of the switch reads. IOS's web server certainly hands out a web page from the flash, as it does so with the page
# itself; whether it lets a browser use the command "more" differs. No keys go in here.
proc as_page {text} {
    regsub -all {[^ -~\n]} $text " " text
    return "<!doctype html><pre>\n[string map {& &amp; < &lt; > &gt;} $text]end\n</pre>\n"
}
proc tell_page {} {
    global ST FLASH VERSION TALK
    if {![info exists ST(adopted)]} load_state
    set name ${FLASH}unifi2960x.html; set was [read_file $name]
    # only the agent that runs knows how it stands with UniFi; the others leave that as it is
    if {![info exists TALK]} { set talk ""; regexp {\nnow talk=([^\n]*)} $was x talk; set talk [string map {&lt; < &gt; > &amp; &} $talk] } else { set talk $TALK }
    set t "now ver=$VERSION\nnow adopted=$ST(adopted)\nnow same=$ST(same)\nnow shown=$ST(shown)\nnow url=$ST(url)\nnow talk=$talk\nnow try=[string trim [read_file ${FLASH}unifi2960x.try]]\n"
    foreach x {set upd} { foreach l [split [read_file ${FLASH}unifi2960x.$x] "\n"] {
        if {[regexp {^([a-z]+)=} $l y k] && [lsearch {key size busy night fails} $k] < 0} { append t "$x $l\n" } } }
    set t [as_page $t]
    if {![string equal $t $was]} { catch {write_file $name $t} }
    # the same in plain letters for the command "more", in case the page above cannot be fetched
    set t "adopted=$ST(adopted)\nsame=$ST(same)\nshown=$ST(shown)\nurl=$ST(url)\nver=$VERSION\ntry=[string trim [read_file ${FLASH}unifi2960x.try]]\nend\n"
    if {![string equal $t [read_file ${FLASH}unifi2960x.now]]} { catch {write_file ${FLASH}unifi2960x.now $t} }
}
proc save_state {} {
    global ST FLASH STEXT
    set t [state_text]
    if {[string equal $t $STEXT]} return
    set ST(nr) [expr {$ST(nr) + 1}]
    if {[catch {write_file ${FLASH}unifi2960x.[lindex {a b} [expr {$ST(nr) % 2}]] "${t}last=$ST(last)\nnr=$ST(nr)\nend\n"} e]} { log "cannot write to flash: $e"; return }
    set STEXT $t
    tell_page
}

# --- JSON --------------------------------------------------------------------------------------------------------------
proc js {s} {
    regsub -all {[^ -~]} $s " " s
    return "\"[string map [list \\ \\\\ \" \\\"] $s]\""
}
proc jb {v} { return [expr {$v ? "true" : "false"}] }

# The top level of a JSON object into an array; lists and objects inside it are skipped (nothing here needs them).
proc json_read {text name} {
    upvar $name out
    set str {"((?:[^"\\]|\\.)*)"}
    set at [expr {[string first "\{" $text] + 1}]
    while {[regexp -indices -start $at "\\A\[\\s,\]*$str\\s*:\\s*" $text all k]} {
        set key [string range $text [lindex $k 0] [lindex $k 1]]
        set at [expr {[lindex $all 1] + 1}]
        set c [string index $text $at]
        if {[string equal $c "\""]} {
            if {![regexp -indices -start $at "\\A$str" $text all v]} { error "bad JSON" }
            set out($key) [json_text [string range $text [lindex $v 0] [lindex $v 1]]]
        } elseif {[string equal $c "\{"] || [string equal $c "\["]} {
            set depth 0
            while 1 {
                if {![regexp -indices -start $at "$str|\[\]\[{}\]" $text all]} { error "bad JSON" }
                set c [string index $text [lindex $all 0]]
                if {[string first $c "\{\["] >= 0} { incr depth } elseif {[string first $c "\}\]"] >= 0} { incr depth -1 }
                set at [expr {[lindex $all 1] + 1}]
                if {!$depth} break
            }
            continue
        } else {
            if {![regexp -indices -start $at {\A[-+.0-9a-zA-Z]+} $text all]} { error "bad JSON" }
            set out($key) [string range $text [lindex $all 0] [lindex $all 1]]
        }
        set at [expr {[lindex $all 1] + 1}]
    }
}
proc json_text {s} {
    if {[string first \\ $s] < 0} { return $s }
    set out ""
    while {[regexp {^([^\\]*)\\(u[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]|.)(.*)$} $s x before c s]} {
        append out $before
        switch -exact -- [string index $c 0] {
            n { append out "\n" } t { append out "\t" } r {} b {} f {}
            u { scan [string range $c 1 end] %x n; append out [format %c $n] }
            default { append out $c }
        }
    }
    return $out$s
}

# --- reading the switch ----------------------------------------------------------------------------------------------
proc read_version {} {
    global SW
    set t [show "show version"]
    array set SW {up 0 model "" mac "" ios "" host Switch}
    foreach {u s} {year 31536000 week 604800 day 86400 hour 3600 minute 60} {
        if {[regexp "uptime is\[^\n\]*?(\[0-9\]+) $u" $t x n]} { set SW(up) [expr {$SW(up) + $n * $s}] }
    }
    regexp -nocase {Model number\s*:\s*(\S+)} $t x SW(model)
    if {[regexp -nocase {Base ethernet MAC Address\s*:\s*(\S+)} $t x m]} { set SW(mac) [mac $m] }
    regexp {Version ([0-9A-Za-z.()]+)} $t x SW(ios)
    regexp -line {^(\S+) uptime is} $t x SW(host)
    set names {}; foreach k {there rj} { catch {unset $k} }
    foreach l [split [show "show interfaces status"] "\n"] {
        if {[regexp {^(Fa|Gi|Te)(?:([0-9]+)/)?0/([0-9]+)\s} $l p k m n]} { set p [string trim $p]
            if {[string equal $m ""]} { set m 0 }
            lappend names [format "%03d %d %03d %s" $m [lsearch {Fa Gi Te} $k] $n $p]
            set SW(trunk,$p) [regexp {\s(connected|monitoring)\s+trunk\s} $l]
            set at ""; set type ""; regexp {\s(connected|notconnect|disabled|err-disabled|monitoring|inactive|suspended|sfpAbsent|faulty)\s+\S+\s+\S+\s+\S+\s*(.*)$} $l x at type
            set type [string trim $type]
            set there($p) [expr {([string equal $at connected] || [string equal $at monitoring] ? 2 : 0) + ([string equal $type ""] || [regexp -nocase {not present|no transceiver|unknown|no media} $type] ? 0 : 1)}]
            set rj($p) [regexp {^10/100/1000BaseTX?$} $type] }
    }
    set names [lsort $names]
    if {![llength $names]} { error "no ports found in show interfaces status" }
    if {[string equal $SW(mac) ""]} { error "no base MAC address in show version" }
    # one UniFi switch has 52 ports at most: in a stack, the first member is shown
    set first [lindex [lindex $names 0] 0]; set all {}
    foreach n $names { if {[string equal [lindex $n 0] $first]} { lappend all [lindex $n 3] } }
    # the ports for devices: the number in the name of the model. What comes after them, or beside those of 100 Mbps, is for the network
    if {![regexp {^WS-C?[0-9]+[A-Z]*[-+](?:SM-)?[A-Z]?([0-9]+)} $SW(model) x n] || $n < 7 || $n > 48} { set n [expr {[lsearch -glob $all "*/40"] >= 0 ? 48 : 24}] }
    set SW(copper) $n; set SW(fast) [string match Fa* [lindex $all 0]]
    foreach k [array names SW alias,*] { unset SW($k) }
    # An SFP+ slot goes by two names: Gi1/0/49 with a module of 1 Gbps in it, Te1/0/1 with one of 10. It is one port in UniFi,
    # under the name that has the module now.
    foreach p $all { if {[regexp {^Te(.*/)([0-9]+)$} $p x m n] && [set at [lsearch -exact $all [set g Gi$m[expr {$SW(copper) + $n}]]]] >= 0} {
        if {$there($g) > $there($p)} { set lose $p; set win $g } else { set lose $g; set win $p }
        set SW(alias,$lose) $win; set all [lreplace $all $at $at $win]; set at [lsearch -exact $all $p]
        if {[string equal $win $p]} { set at [lsearch -exact [lreplace $all $at $at -] $p] }
        set all [lreplace $all $at $at] } }
    set SW(ports) [lrange $all 0 51]
    # Uplinks with a socket for a cable. A 2960-X has them only on the 24PSQ, before its two slots; the older switches often have
    # a socket and a slot for one port, and the type tells which of the two it uses
    set SW(rj) {}; set SW(slots) 0
    foreach p $SW(ports) { if {[front? $p]} continue
        incr SW(slots)
        if {$rj($p) && (![string match WS-C2960X* $SW(model)] || [string match *PSQ* $SW(model)])} { lappend SW(rj) $p } }
    set i 0; foreach k [array names SW idx,*] { unset SW($k) }
    foreach p $SW(ports) { incr i; set SW(idx,$p) $i }
}
proc front? {p} { global SW; regexp {^(..).*/([0-9]+)$} $p x k n; return [expr {$SW(fast) ? [string equal $k Fa] : ![string equal $k Te] && $n <= $SW(copper)}] }
proc cage {p} { global SW; return [expr {![front? $p] && [lsearch -exact $SW(rj) $p] < 0}] }
proc now {p} { global SW; return [expr {[info exists SW(alias,$p)] ? $SW(alias,$p) : $p}] }

proc read_ports {} {
    global IF
    catch {unset IF}
    set p ""
    foreach l [split [show "show interfaces"] "\n"] {
        if {![string match " *" $l]} {
            set p ""
            if {[regexp {^(\S+) is (administratively down|up|down), line protocol is (up|down)(?: \(([a-zA-Z-]+)\))?} $l x n a b s]} {
                set p [short $n]
                if {![port? $p]} { set p ""; continue }
                set IF($p,up) [expr {[string equal $a up] && [string equal $b up]}]
                set IF($p,enable) [expr {![string match admin* $a]}]
                set IF($p,state) $s
                foreach k {speed full rxb txb rxp txp rxbc txbc rxmc txmc rxe txe rxd txd} { set IF($p,$k) 0 }
            }
            continue
        }
        if {[string equal $p ""]} continue
        switch -glob -- $l {
            "*-duplex,*" { if {[regexp -nocase {(full|half|auto)-duplex, (?:a-)?([0-9]+) ?(Mb|Gb)/s} $l x d n u] && $IF($p,up)} {
                set IF($p,speed) [expr {[string equal $u Gb] ? $n * 1000 : $n}]; set IF($p,full) [string equal [string tolower $d] full] } }
            "*Input queue:*" { regexp {Input queue: [0-9]+/[0-9]+/([0-9]+)/.*Total output drops: ([0-9]+)} $l x IF($p,rxd) IF($p,txd) }
            "*packets input,*" { regexp {([0-9]+) packets input, ([0-9]+) bytes} $l x IF($p,rxp) IF($p,rxb) }
            "*Received*broadcasts*" { set m 0; regexp {Received ([0-9]+) broadcasts(?: \(([0-9]+))?} $l x n m
                if {[string equal $m ""]} { set m 0 }; set IF($p,rxmc) $m; set IF($p,rxbc) [less $n $m] }
            "*Output * broadcasts*" { set m 0; regexp {Output ([0-9]+) broadcasts(?: \(([0-9]+))?} $l x n m
                if {[string equal $m ""]} { set m 0 }; set IF($p,txmc) $m; set IF($p,txbc) [less $n $m] }
            "*input errors*" { regexp {([0-9]+) input errors} $l x IF($p,rxe) }
            "*packets output,*" { regexp {([0-9]+) packets output, ([0-9]+) bytes} $l x IF($p,txp) IF($p,txb) }
            "*output errors*" { regexp {([0-9]+) output errors} $l x IF($p,txe) }
        }
    }
    if {![info exists IF]} { error "show interfaces lists no ports" }
}
proc read_macs {} {
    global MACS
    catch {unset MACS}
    foreach l [split [show? "show mac address-table dynamic"] "\n"] {
        if {[regexp {^\*?\s*([0-9]+)\s+([0-9a-f.]+)\s+DYNAMIC\s+(\S+)} $l x v m p]} { lappend MACS([short $p]) [list [mac $m] $v] }
    }
}
# Watts: what the port measures when IOS shows that, otherwise what IOS has set aside for the device.
proc read_poe {{all 1}} {
    global POE DRAW         ;# what each port really draws, asked less often
    catch {unset POE}
    set POE(budget) 0.0; set POE(used) 0.0
    foreach l [split [show? "show power inline"] "\n"] {
        if {[regexp {^\s*[0-9]+\s+([0-9.]+)\s+[0-9.]+\s+[0-9.]+\s*$} $l x b] || [regexp {^Available:\s*([0-9.]+)\s*\(w\)} $l x b]} { set POE(budget) [expr {$POE(budget) + $b}]
        } elseif {[regexp {^(\S+)\s+(auto|static|off|never)\s+(\S+)\s+([0-9.]+)\s+(.*\S)\s+(\S+)\s+[0-9.]+\s*$} $l x p a o w d c] && [port? $p]} {
            set POE($p) [list $a [string equal $o on] $w $c]
        }
    }
    if {$all} { catch {unset DRAW}
        foreach l [split [show? "show power inline police"] "\n"] { if {[regexp {^(\S+)\s.*\s([0-9.]+)\s*$} $l x p w] && $w > 0} { set DRAW($p) $w } } }
    foreach p [array names DRAW] { if {[info exists POE($p)] && [lindex $POE($p) 1]} { set POE($p) [lreplace $POE($p) 2 2 $DRAW($p)] } }
    foreach p [array names POE */*] { if {[lindex $POE($p) 1]} { set POE(used) [expr {$POE(used) + [lindex $POE($p) 2]}] } }
}
# Who is let in by 802.1X, and the address the switch routes with; needs to know what UniFi wants
proc read_wanted {} {
    global SW AUTHED W
    catch {unset AUTHED}
    if {[info exists W(dot1x)] && [string equal $W(dot1x) on]} { foreach l [split [show? "show authentication sessions"] "\n"] { if {[regexp {^(\S+)\s+[0-9a-f.]+\s.*\sAuth(\s|$)} $l x p]} { set AUTHED([short $p]) 1 } } }
    set SW(rtmac) ""
    if {[info exists W(svis)] && [llength $W(svis)]} { if {[regexp {address is ([0-9a-f.]+)} [show? "show interfaces Vlan[lindex $W(svis) 0] | include address is"] x m]} { set SW(rtmac) [mac $m] } }
}
proc read_slow {} {
    global STP ERR CH LLDP HW SW ST
    catch {unset STP}; catch {unset ERR}; catch {unset CH}; set LLDP {}
    array set state {FWD forwarding LRN learning BLK discarding LIS discarding BKN discarding}
    array set role {Root root Desg designated Altn alternate Back backup Mstr master}
    foreach l [split [show? "show spanning-tree"] "\n"] {
        if {[regexp {^(\S+)\s+(Root|Desg|Altn|Back|Mstr)\s+([A-Z]+)\*?\s+([0-9]+)\s(.*)$} $l x p r s c e] && [info exists state($s)]} {
            set p [short $p]
            if {![info exists STP($p)] || [string equal $state($s) discarding]} { set STP($p) [list $state($s) $role($r) $c [string match *Edge* $e]] }
        }
    }
    foreach l [split [show? "show interfaces status err-disabled"] "\n"] {
        if {[regexp {^(\S+)\s.*err-disabled\s+(\S+)} $l x p c] && [port? $p]} { set ERR($p) [string tolower $c] }
    }
    set g ""
    foreach l [split [show? "show etherchannel summary"] "\n"] {
        if {![regexp {^\s*([0-9]+)\s+Po[0-9]+\(} $l x g] && ![regexp {^\s+\S+\([A-Za-z]+\)} $l]} { set g "" }
        if {[string equal $g ""]} continue
        while {[regexp {((?:Fa|Gi|Te)[0-9/]+)\(([A-Za-z]+)\)(.*)$} $l x p f l]} { lappend CH($g) [list $p $f] }
    }
    set one {}
    foreach l [split "[show? "show lldp neighbors detail"]\n----" "\n"] {
        if {[string match "----*" $l]} {
            catch {unset n}; array set n $one; set one {}
            if {[info exists n(if)] && [info exists n(id)] && ![string equal [mac $n(id)] ""]} { lappend LLDP [list [short $n(if)] [mac $n(id)] $n(port)] }
        } elseif {[regexp {^(Local Intf|Chassis id|Port id):\s*(.*)$} $l x k v]} {
            lappend one [lindex {if id port} [lsearch {{Local Intf} {Chassis id} {Port id}} $k]] [string trim $v]
        }
    }
    array set HW {cpu 0 memt 0 memu 0 temp "" hot 0 fans 0}
    regexp {five minutes: ([0-9]+)%} [show? "show processes cpu | include CPU utilization"] x HW(cpu)
    regexp {Processor\s+(?:Pool Total:\s*)?(?:[0-9A-F]+\s+)??([0-9]+)\s+(?:Used:\s*)?([0-9]+)} [show? "show processes memory | include Processor"] x HW(memt) HW(memu)
    set t [show? "show env all"]
    regexp {Temperature Value\s*:\s*([0-9]+)} $t x HW(temp)
    set HW(hot) [regexp {Temperature State\s*:\s*RED} $t]
    set HW(fans) [regsub -all -nocase {FAN[^\n]* is OK} $t "" x]
}

# The port the controller is behind. Losing it means losing the switch, so UniFi's port settings never reach it.
proc port_of {mac} {
    global MACS
    foreach n [array names MACS] { foreach e $MACS($n) { if {[string equal [lindex $e 0] $mac]} { return $n } } }
    return ""
}
proc find_uplink {} {
    global SET MACS SW UPLINK CH IPS
    set was $UPLINK
    set UPLINK {}
    set p [now $SET(uplink)]
    catch {unset SW(near)}; catch {unset IPS}; set SW(gw) ""
    if 1 {
        set ip [lindex [split [string range [inform_url] 7 end] :/] 0]
        set arp [show? "show ip arp"]
        set hop ""
        foreach l [split $arp "\n"] { if {[string equal [lindex [split [string trim $l]] 0] Internet]} {
            if {[regexp {^Internet\s+(\S+)\s+(\S+)\s+([0-9a-f.]+)\s} $l x a age m]} { set seen($a) [mac $m]
                if {[regexp {Vlan([0-9]+)\s*$} $l x v]} { set IPS([mac $m],$v) $a; set on($a) $v; if {[string equal $age -]} { set own($v) $a } } } } }
        if {[info exists seen($ip)]} { set hop $seen($ip); set SW(near) 1 }
        set gw ""
        if {![regexp {Gateway of last resort is ([0-9.]+)} [show? "show ip route"] x gw]} { regexp -line {^ip default-gateway (\S+)} [show? "show running-config | include default-gateway"] x gw }
        if {[string equal $gw ""]} { regexp {([0-9]+\.[0-9.]+)} [show? "show ip default-gateway"] x gw }
        set SW(gw) $gw
        # The router comes first: the controller may well hang on a port of its own. Is the router's port not in the table just
        # now, then a ping brings it back; a wrong uplink is worse than none.
        # the switch's own address: the one on the side of the controller, else of the router
        set SW(ip) ""
        foreach a [list $ip $gw] { if {[string equal $SW(ip) ""] && [info exists on($a)] && [info exists own($on($a))]} { set SW(ip) $own($on($a)) } }
        if {[string equal $SW(ip) ""]} { regexp {\n\S+\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\s[^\n]*up\s+up} "\n[show? {show ip interface brief}]" x SW(ip) }
        if {[info exists seen($gw)]} {
            set hop $seen($gw)
            if {[string equal $p ""] && [string equal [port_of $hop] ""]} { show? "ping $gw repeat 2 timeout 1"; read_macs }
        }
        if {[string equal $p ""]} { set p [port_of $hop] }
    }
    if {[string match Po* $p]} {
        set g [string range $p 2 end]
        if {[info exists CH($g)]} { foreach m $CH($g) { lappend UPLINK [lindex $m 0] } }
        lappend UPLINK $p
    } elseif {[info exists SW(idx,$p)]} {
        set UPLINK [list $p]
        foreach g [array names CH] { if {[lsearch -glob $CH($g) "$p *"] >= 0} { set UPLINK {}; foreach m $CH($g) { lappend UPLINK [lindex $m 0] }; lappend UPLINK Po$g } }
    }
    if {![llength $UPLINK]} { set UPLINK $was }
}

# --- finding the controller ----------------------------------------------------------------------------------------------
# With an empty inform= the agent looks for the controller itself: the name "unifi", the router, the neighbours that the switch
# knows, and then every address of its own networks, as they follow from its addresses and masks at that moment.
proc auto? {} { global SET; return [string equal $SET(inform) ""] }

# Who takes informs at this address: the uuid of a UniFi controller ("?" for one without), or nothing. Something else may listen
# there and never say a word, so it does not wait for an answer; unless `wait` is set, for an IOS that cannot do that.
proc who {ip {wait 0}} {
    global MUTE
    if {[catch {socket $ip 8080} s]} { return "" }
    set got ""
    set bad [catch {
        fconfigure $s -translation binary -buffering full
        puts -nonewline $s "GET /status HTTP/1.0\r\nHost: $ip:8080\r\nConnection: close\r\n\r\n"
        flush $s
        if {!$wait} { fconfigure $s -blocking 0 }
        for {set i 0} {$i < 30 && ![eof $s] && [string length $got] < 4096} {incr i} {
            append got [read $s 4096]
            if {[regexp {\}[ \r\n]*$} $got]} break
            if {!$wait && ![eof $s]} { after 100 }
        }
    }]
    catch {close $s}
    if {[string equal $got ""] && !$wait && ($bad || $i == 30)} { lappend MUTE $ip }
    if {![regexp {"rc"[ ]*:[ ]*"ok"} $got]} { return "" }
    if {[regexp {"uuid"[ ]*:[ ]*"([0-9a-fA-F-]+)"} $got x id]} { return $id }
    return [expr {[string first "\"server_version\"" $got] >= 0 ? "?" : ""}]
}
# {address bits} of each network that the switch has an address in
proc networks {} {
    set out {}; set up 0
    foreach l [split [show? "show ip interface | include line protocol|Internet address"] "\n"] {
        if {[regexp {line protocol is (\S+)} $l x w]} { set up [string match up* $w]
        } elseif {$up && [regexp {Internet address is ([0-9]+\.[0-9.]+)/([0-9]+)} $l x ip bits] && ![string match 127.* $ip]} { lappend out [list $ip $bits] }
    }
    return $out
}
# Knocks on the addresses of these networks, so that `show ip arp` knows afterwards which exist. Up to 1024 are done in one go;
# of a larger network the part around the switch, and with every `turn` another part of the rest.
proc knock {nets turn end} {
    foreach n $nets {
        foreach {ip bits} $n break
        if {$bits > 30 || $bits < 1} continue
        foreach {a b c d} [split $ip .] break
        if {$bits < 16} { set bits 16 }
        if {$bits >= 24} {
            set size [expr {1 << (32 - $bits)}]; set first [expr {$d & ~($size - 1)}]; set last [expr {$first + $size - 1}]; set near $c; set far {}
        } else {
            set size [expr {1 << (24 - $bits)}]; set low [expr {$c & ~($size - 1)}]; set first 0; set last 255; set near $c; set far {}
            for {set i 1} {$i < $size} {incr i} { foreach x [list [expr {$c - $i}] [expr {$c + $i}]] { if {$x >= $low && $x < $low + $size} { lappend far $x } } }
            if {[llength $far] > 3} { set i [expr {$turn * 3 % [llength $far]}]; set far [lrange [concat $far $far] $i [expr {$i + 2}]] }
        }
        foreach c2 [concat $near $far] {
            for {set i $first} {$i <= $last} {incr i} {
                if {$bits >= 24 && ($i == $first || $i == $last)} continue
                if {[string equal $a.$b.$c2.$i $ip]} continue
                if {[clock seconds] >= $end} return
                show? "ping $a.$b.$c2.$i repeat 1 timeout 0"
            }
        }
    }
}
# The addresses in these networks that exist, the nearest to the switch first.
proc neighbours {nets} {
    set l {}
    foreach line [split [show? "show ip arp"] "\n"] {
        if {![regexp {^Internet\s+([0-9.]+)\s+([0-9]+)\s+[0-9a-f]+\.[0-9a-f.]+\s} $line x ip]} continue
        set d 4294967296.0
        foreach n $nets { set e [expr {abs([ip_num $ip] - [ip_num [lindex $n 0]])}]; if {$e < $d} { set d $e } }
        lappend l [list $d $ip]
    }
    set out {}
    foreach e [lsort -real -index 0 $l] { lappend out [lindex $e 1] }
    return $out
}
# The addresses of the controllers found, or only of the one with this uuid. It takes `secs` at most, give or take one address.
proc seek {{want ""} {secs 200}} {
    # an address that swallows the call costs half a minute, and with this 5 seconds
    set mine [expr {![regexp {synwait-time} [show? "show running-config | include synwait-time"]]}]
    if {$mine} { type [list "ip tcp synwait-time 5"] }
    set bad [catch {look $want [expr {[clock seconds] + $secs}] [expr {[clock seconds] / 300}]} out]
    if {$mine} { type [list "no ip tcp synwait-time"] }
    if {$bad} { log "looking for the controller: $out"; return {} }
    return $out
}
proc look {want end turn} {
    global SW MUTE NORUN
    set MUTE {}; set out {}; set nets [networks]
    if {[regexp {Echos to ([0-9]+\.[0-9.]+)[, ]} [show? "ping unifi repeat 1 timeout 1"] x ip]} {
        set id [who $ip]; set seen($ip) 1
        if {![string equal $id ""] && ([string equal $want ""] || [string equal $id $want])} { return [list $ip] }
    }
    foreach pass {known all} {
        if {[string equal $pass all]} { set now [clock seconds]; knock $nets $turn [expr {$now + ($end - $now) * 2 / 3}]; after 2000 }
        set todo [neighbours $nets]
        if {[info exists SW(gw)] && ![string equal $SW(gw) ""]} { set todo [concat [list $SW(gw)] $todo] }
        # very many: the nearest every time, and of the others another part first
        if {[llength $todo] > 60} { set i [expr {20 + $turn * 30 % ([llength $todo] - 20)}]; set todo [concat [lrange $todo 0 19] [lrange $todo $i end] [lrange $todo 20 [expr {$i - 1}]]] }
        foreach ip $todo {
            if {[info exists seen($ip)]} continue
            if {[clock seconds] >= $end} break
            set seen($ip) 1; set id [who $ip]
            if {[string equal $id ""] || (![string equal $want ""] && ![string equal $id $want])} continue
            if {![string equal $id "?"]} { if {[info exists had($id)]} continue; set had($id) 1 }
            lappend out $ip
        }
        if {[llength $out]} { return $out }
    }
    if {[llength $MUTE] && ![info exists NORUN]} {
        set ip [lindex $MUTE [expr {$turn % [llength $MUTE]}]]; set id [who $ip 1]
        if {![string equal $id ""] && ([string equal $want ""] || [string equal $id $want])} { return [list $ip] }
    }
    return {}
}
proc take_found {ips} {
    global ST
    set ST(found) {}
    foreach ip $ips { lappend ST(found) http://$ip:8080/inform }
    set ST(url) [lindex $ST(found) 0]; save_state
}
# Before the first report: is there a controller? Until one adopts the switch, every one that was found hears of it.
proc settle {} {
    global ST START ROUND
    if {![auto?] || $ST(adopted)} { return 1 }
    foreach u $ST(found) { if {[regexp {//([0-9.]+):} $u x ip] && ![string equal [who $ip] ""]} { return 1 } }
    while 1 {
        set left [expr {$START + $ROUND - [clock seconds]}]
        if {$left * 20 < $ROUND} { return 0 }
        set ips [seek "" $left]
        if {[llength $ips]} { take_found $ips; log "found the UniFi controller on [join $ips {, }]: press Adopt there"; find_uplink; return 1 }
        set ST(url) ""; set ST(found) ""; save_state
        contact "no UniFi controller found yet, it goes on looking. Or type: unifi controller <its IP address>"
        after 30000
        load_set; if {![auto?]} { return 1 }
    }
}
# After it: which controller that is, to know it again when it has got another address.
proc remember {} {
    global ST ASKED
    if {![auto?] || !$ST(adopted) || $ASKED || [string equal $ST(ctlurl) $ST(url)] || ![regexp {//([0-9.]+):8080/} $ST(url) x ip]} return
    set ASKED 1; set id [who $ip]
    if {[string length $id] > 1} { set ST(ctl) $id; set ST(ctlurl) $ST(url); save_state }
}
proc moved {} {
    global ST START ROUND HEARD ASKED
    if {![auto?] || !$ST(adopted) || [string equal $ST(ctl) ""] || [clock seconds] - $HEARD < $ROUND / 2} return
    set HEARD [clock seconds]
    if {[regexp {//([0-9.]+):8080/} $ST(url) x ip] && [string equal [who $ip] $ST(ctl)]} return
    set ip [lindex [seek $ST(ctl) [expr {$START + $ROUND - $HEARD}]] 0]
    if {[string equal $ip ""] || [string equal http://$ip:8080/inform $ST(url)]} return
    set ST(url) http://$ip:8080/inform; set ST(ctlurl) $ST(url); save_state; log "the UniFi controller has moved to $ip"; find_uplink
}

# --- UniFi's settings against the switch's -----------------------------------------------------------------------------
proc ranges {ids} {
    set out {}; set a ""
    foreach v [lsort -integer -unique $ids] {
        if {[string equal $a ""]} { set a $v } elseif {$v != $b + 1} { lappend out [expr {$a == $b ? $a : "$a-$b"}]; set a $v }
        set b $v
    }
    if {![string equal $a ""]} { lappend out [expr {$a == $b ? $a : "$a-$b"}] }
    return [join $out ,]
}
proc ids {text} {
    set out {}
    foreach r [split $text ,] {
        if {[regexp {^([0-9]+)-([0-9]+)$} $r x a b]} { for {} {$a <= $b} {incr a} { lappend out $a } } elseif {[regexp {^[0-9]+$} $r]} { lappend out $r }
    }
    return $out
}
proc number {v lo hi} { return [expr {[regexp {^(0|[1-9][0-9]*)$} $v] && [string length $v] < 9 && $v >= $lo && $v <= $hi}] }
proc minus {a b} { set out {}; foreach x $a { if {[lsearch -exact $b $x] < 0} { lappend out $x } }; return $out }

# IPv4 addresses. As numbers they are doubles: Tcl 8.3 has 32 bits with a sign.
proc ip? {a} {
    if {![regexp {^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$} $a]} { return 0 }
    foreach o [split $a .] { if {![number $o 0 255]} { return 0 } }
    return 1
}
proc ip_num {a} { set n 0.0; foreach o [split $a .] { set n [expr {$n * 256.0 + $o}] }; return $n }
# The Tcl of IOS has no fmod, floor, pow and the like; only int, double, round, abs, rand and srand.
proc num_ip {n} {
    set out {}
    foreach i {1 2 3 4} { set q [expr {double(int($n / 256.0))}]; set out [concat [expr {int($n - $q * 256.0)}] $out]; set n $q }
    return [join $out .]
}
proc net {ip mask} { set out {}; foreach a [split $ip .] b [split $mask .] { lappend out [expr {$a & $b}] }; return [join $out .] }
proc wild {mask} { set out {}; foreach b [split $mask .] { lappend out [expr {255 - $b}] }; return [join $out .] }
proc bits_mask {n} { set b 1.0; for {set i $n} {$i < 32} {incr i} { set b [expr {$b * 2.0}] }; return [num_ip [expr {4294967296.0 - $b}]] }
# "192.168.20.1/24" in the words of an access list; empty when it is not an address
proc side {cidr} {
    if {[lsearch {any 0.0.0.0/0} $cidr] >= 0} { return any }
    set bits 32
    regexp {^([^/]+)/([0-9]+)$} $cidr x cidr bits
    if {![ip? $cidr] || ![number $bits 0 32]} { return "" }
    if {$bits == 0} { return any }
    if {$bits == 32} { return "host $cidr" }
    set m [bits_mask $bits]
    return "[net $cidr $m] [wild $m]"
}
# A short name for a text. What IOS shows back differently (port names, encrypted keys) is recognised by such a name.
proc sum {text} {
    set h 7
    foreach c [split $text ""] { scan $c %c n; set h [expr {($h * 31 + $n) & 0x3ffffff}] }
    return [format %x $h]
}
proc on? {name key} { upvar $name c; return [expr {[info exists c($key)] && [lsearch {true enabled} $c($key)] >= 0}] }

# Networks whose router is this switch: addresses, DHCP and routes, in IOS's words
proc want_routing {name} {
    upvar $name c; global W NOTES
    foreach k {svis pools excluded routes guests} { set W($k) {} }
    set W(routing) [on? c switch.routing_enabled]
    if {!$W(routing)} return
    foreach k [lsort -dictionary [array names c switch.routing_interface.*.ip]] {
        if {![regexp {^switch\.routing_interface\.([0-9]+)\.ip$} $k x i]} continue
        set at switch.routing_interface.$i
        array set o {name "" vlan "" mask "" opmode manual purpose ""}
        foreach f [array names o] { if {[info exists c($at.$f)]} { set o($f) $c($at.$f) } }
        set v $o(vlan); set ip $c($k); set mask $o(mask)
        if {![number $v 1 4094] || ![ip? $ip] || ![ip? $mask]} { lappend NOTES "NOT applied: routing for $o(name), IOS needs a VLAN and an address"; unset o; continue }
        regsub -all {[^ -~]|\?} $o(name) "" n
        lappend W(svis) $v; set vlan($i) $v
        set W(net,$v) [list $ip $mask]
        set W(svi,$v) [list [string trim "description UniFi [string range $n 0 60]"] "ip address $ip $mask"]
        if {[string equal $o(purpose) guest]} { lappend W(guests) $v }
        set W(dns,$v) {}
        if {[string equal $o(opmode) dhcp_relay]} {
            foreach f [lsort -dictionary [array names c $at.dhcp_relay.*.ip]] { if {[ip? $c($f)]} { lappend W(svi,$v) "ip helper-address $c($f)" } }
        } elseif {[string equal $o(opmode) dhcp_server]} {
            foreach f {ipstart ipend gateway leasetime} { set d($f) ""; if {[info exists c($at.dhcp_server.$f)]} { set d($f) $c($at.dhcp_server.$f) } }
            if {![ip? $d(ipstart)] || ![ip? $d(ipend)]} { lappend NOTES "NOT applied: DHCP for $n, its range is not complete"; unset o; continue }
            set low [ip_num [net $ip $mask]]; set high [expr {$low + 4294967295.0 - [ip_num $mask]}]
            set a [ip_num $d(ipstart)]; set b [ip_num $d(ipend)]
            foreach {from to} [list [expr {$low + 1}] [expr {$a - 1}] [expr {$b + 1}] [expr {$high - 1}]] {
                if {$from == $to} { lappend W(excluded) [num_ip $from] } elseif {$from < $to} { lappend W(excluded) "[num_ip $from] [num_ip $to]" }
            }
            # the switch itself, when it has an address inside the range
            if {[ip_num $ip] >= $a && [ip_num $ip] <= $b} { lappend W(excluded) $ip }
            set lines [list "network [net $ip $mask] $mask" "default-router [expr {[ip? $d(gateway)] ? $d(gateway) : $ip}]"]
            foreach f [lsort -dictionary [array names c $at.dhcp_server.dns.*]] { if {[ip? $c($f)]} { lappend W(dns,$v) $c($f) } }
            if {[llength $W(dns,$v)]} { lappend lines "dns-server [join $W(dns,$v)]" }
            set s [expr {[number $d(leasetime) 60 31536000] ? $d(leasetime) : 86400}]
            lappend lines "lease [expr {$s / 86400}] [expr {$s % 86400 / 3600}] [expr {$s % 3600 / 60}]"
            lappend W(pools) unifi-$v; set W(pool,unifi-$v) $lines
            foreach f [lsort -dictionary [array names c $at.dhcp_server.static_ip.*.ip]] {
                regsub {ip$} $f mac f2; set m ""; if {[info exists c($f2)]} { set m [mac $c($f2)] }
                if {![ip? $c($f)] || [string equal $m ""]} continue
                regsub -all : $m "" m
                lappend W(pools) unifi-$v-$c($f); set W(pool,unifi-$v-$c($f)) [list "host $c($f) $mask" "client-identifier 01$m"]
            }
        }
        unset o
    }
    foreach k [lsort -dictionary [array names c switch.routing_interface.*.route.*.prefix]] {
        regsub {prefix$} $k "" at
        set hop ""; if {[info exists c(${at}gateway)]} { set hop $c(${at}gateway) }
        if {[string equal $hop ""] && [info exists c(${at}interface)] && [info exists vlan($c(${at}interface))]} { set hop Vlan$vlan($c(${at}interface)) }
        if {![info exists c(${at}mask)] || ![ip? $c($k)] || ![ip? $c(${at}mask)] || (![ip? $hop] && ![regexp {^(Null0|Vlan[0-9]+)$} $hop])} {
            lappend NOTES "NOT applied: a route to $c($k)"; continue }
        lappend W(routes) "[net $c($k) $c(${at}mask)] $c(${at}mask) $hop"
    }
    set W(routes) [lsort -unique $W(routes)]
}

# Isolation, guests and ACL rules: one access list for all ports and all networks routed here
proc want_rules {name} {
    upvar $name c; global W NOTES
    set out {}; set W(alone) {}; set W(acl) ""; set W(rules) {}
    foreach k [lsort -dictionary [array names c switch.acl.network.*.source]] {
        regsub {source$} $k destination k2
        if {[info exists c($k2)]} { lappend out [list deny ip [side $c($k)] "" [side $c($k2)] ""] }
    }
    foreach k [lsort -dictionary [array names c switch.acl.ip.*.action]] {
        regsub {action$} $k "" at
        array set o {type ip src.ip any dst.ip any src.port "" dst.port "" src.port_range "" dst.port_range "" dst.mac "" name ""}
        foreach f [array names o] { if {[info exists c($at$f)]} { set o($f) $c($at$f) } }
        if {![string equal $o(dst.mac) ""] || [lsearch {ip tcp udp icmp} $o(type)] < 0} { lappend NOTES "NOT applied: ACL rule $o(name), IOS cannot do that kind here"; unset o; continue }
        foreach e {src dst} {
            set port($e) ""
            if {[string equal $o(type) tcp] || [string equal $o(type) udp]} {
                if {[number $o($e.port) 1 65535]} { set port($e) "eq $o($e.port)" }
                if {[regexp {^([0-9]+)-([0-9]+)$} $o($e.port_range) x a b] && ![string equal $a-$b 1-65535]} { set port($e) "range $a $b" }
            }
        }
        lappend out [list [expr {[lsearch {allow permit} $c($k)] >= 0 ? "permit" : "deny"}] $o(type) [side $o(src.ip)] $port(src) [side $o(dst.ip)] $port(dst)]
        unset o
    }
    foreach k [array names c switch.acl.mac.*.action] { lappend NOTES "NOT applied: ACL rules between MAC addresses; IOS matches those only for traffic that is not IP"; break }
    foreach k [lsort -dictionary [array names c switch.acl.device.*.vlan]] {
        set v $c($k); lappend W(alone) $v
        if {[info exists W(net,$v)]} {
            set n [side [lindex $W(net,$v) 0]/[mask_bits [lindex $W(net,$v) 1]]]
            lappend out [list permit ip $n "" "host [lindex $W(net,$v) 0]" ""] [list deny ip $n "" $n ""]
        }
    }
    # guests: their router and their DNS, then nothing that is local, then the internet
    foreach v $W(guests) {
        set n [side [lindex $W(net,$v) 0]/[mask_bits [lindex $W(net,$v) 1]]]
        foreach a [concat [lindex $W(net,$v) 0] $W(dns,$v)] { lappend out [list permit ip $n "" "host $a" ""] }
        foreach a {10.0.0.0/8 172.16.0.0/12 192.168.0.0/16} { lappend out [list deny ip $n "" [side $a] ""] }
        foreach k [array names c switch.netconf.public.*.ip] { regsub {ip$} $k mask k2
            if {[info exists c($k2)] && [ip? $c($k)] && [ip? $c($k2)]} { lappend out [list deny ip $n "" [side $c($k)/[mask_bits $c($k2)]] ""] } }
    }
    set lines {}
    foreach e $out {
        foreach {act type s sp d dp} $e break
        if {[string equal $s ""] || [string equal $d ""]} { lappend NOTES "NOT applied: a rule with an address IOS does not know"; continue }
        regsub -all { +} [string trim "$act $type $s $sp $d $dp"] " " l
        if {[lsearch -exact $lines $l] < 0} { lappend lines $l }
    }
    if {![llength $lines]} return
    lappend lines "permit ip any any"
    set W(rules) $lines; set W(acl) unifi-[sum $lines]
    foreach v $W(svis) { lappend W(svi,$v) "ip access-group $W(acl) in" }
}
proc mask_bits {mask} { set n 0; foreach o [split $mask .] { while {$o} { incr n [expr {$o & 1}]; set o [expr {$o >> 1}] } }; return $n }

proc want_radius {name} {
    upvar $name c; global W NOTES
    set W(dot1x) ""; set W(radius) {}; set W(fallback) ""; set W(mab) 0; set W(dynvlan) [on? c switch.dot1x.dynvlan]
    if {![info exists c(switch.dot1x.status)]} return
    set W(dot1x) [expr {[on? c switch.dot1x.status] ? "on" : "off"}]
    if {[string equal $W(dot1x) off]} return
    if {[info exists c(switch.dot1x.guest_vlan)] && [lsearch -exact $W(vlans) $c(switch.dot1x.guest_vlan)] >= 0} { set W(fallback) $c(switch.dot1x.guest_vlan) }
    foreach k [lsort -dictionary [array names c switch.radius.auth.*.ip]] {
        regsub {ip$} $k "" at
        set port 1812; set key ""
        if {[info exists c(${at}port)]} { set port $c(${at}port) }
        if {[info exists c(${at}secret)]} { set key $c(${at}secret) }
        if {![ip? $c($k)] || ![number $port 1 65534] || ![regexp {^[!-~]+$} $key] || [string first ? $key] >= 0} { lappend NOTES "NOT applied: a RADIUS server whose address or secret IOS cannot take"; continue }
        set n unifi-[lindex [split $k .] 3]-[sum "$c($k) $port $key"]
        lappend W(radius) $n
        set W(radius,$n) [list "radius server $n" "address ipv4 $c($k) auth-port $port acct-port [expr {$port + 1}]" "key 0 $key"]
    }
    if {![llength $W(radius)]} { lappend NOTES "802.1X is on without a usable RADIUS server: controlled ports let nobody in" }
}

# UniFi's text -> W(port,setting), W(setting) and NOTES
proc want {} {
    global ST SW W NOTES UPLINK POE IF
    catch {unset W}; set NOTES {}
    if {![info exists IF]} { read_ports }
    foreach l [split $ST(cfg) "\n"] { if {[regexp {^([^=]+)=(.*)$} $l x k v]} { set c($k) $v } }
    if {![llength [array names c switch.*]]} { error "no settings from UniFi yet" }
    set W(vlans) {}; set rows {}; set W(quiet) {}; set voice {}
    foreach k [array names c switch.vlan.*.id] {
        set i [lindex [split $k .] 2]
        if {[number $c($k) 1 4094] && (![info exists c(switch.vlan.$i.status)] || [string equal $c(switch.vlan.$i.status) enabled])} {
            lappend rows $i; lappend W(vlans) $c($k)
            if {![info exists c(switch.vlan.$i.igmp_snooping)] || ![string equal $c(switch.vlan.$i.igmp_snooping) true]} { lappend W(quiet) $c($k) }
        }
    }
    want_routing c; want_rules c; want_radius c
    set idx 0; set W(channels) {}; set W(ports) {}; set W(guard) 0; set W(loops) 0
    foreach p $SW(ports) {
        incr idx
        if {[lsearch -exact $UPLINK $p] >= 0} { continue }
        lappend W(ports) $p
        array set o {status enabled name "" pvid "" stp.port_mode enabled stp.edge auto stp.bpdu_guard disabled isolation disabled stormctrl.status disabled
            stormctrl.type rate stormctrl.bcast "" stormctrl.mcast "" stormctrl.ucast "" poe auto autoneg enabled speed "" duplex enabled opmode switch lag "" keepalive "" flowctrl "" lldpmed.opmode "" port-security "" egress_rate_limit_kbps "" dot1x.mode force_authorized dot1x.idle_timeout ""}
        foreach k [array names o] { if {[info exists c(switch.port.$idx.$k)]} { set o($k) $c(switch.port.$idx.$k) } }
        set W($p,shutdown) [string equal $o(status) disabled]
        regsub -all {[^ -~]|\?} $o(name) "" n; set n [string trim [string range $n 0 199]]
        if {[regexp {^(Port|SFP\+?) [0-9]+$} $n]} { set n "" }
        set W($p,description) $n
        set native ""; set tagged {}; set v ""
        foreach i $rows {
            set m ""
            if {[info exists c(switch.vlan.$i.mode)]} { set m $c(switch.vlan.$i.mode) }
            if {[info exists c(switch.vlan.$i.port.$idx.mode)]} { set m $c(switch.vlan.$i.port.$idx.mode) }
            if {[string equal $m untagged]} { set native $c(switch.vlan.$i.id) } elseif {[string equal $m tagged]} { lappend tagged $c(switch.vlan.$i.id) }
            if {[info exists c(switch.vlan.$i.port.$idx.voice)] && [string equal $c(switch.vlan.$i.port.$idx.voice) enabled]} { set v $c(switch.vlan.$i.id) }
        }
        if {[number $o(pvid) 1 4094]} { set native $o(pvid); lappend W(vlans) $native }
        set tagged [minus $tagged [list $native]]
        set trunk [llength $tagged]
        if {[string equal $native ""]} {
            if {!$W($p,shutdown)} { lappend NOTES "port $idx has no untagged VLAN in UniFi; IOS cannot do that, so its VLANs stay as they are" }
        } else {
            set W($p,voice) ""
            if {[string equal $tagged $v] && $trunk && [string equal $o(opmode) switch]} { set W($p,voice) $v; set trunk 0 }
            set W($p,vlan) [expr {$trunk ? "trunk $native [ranges [concat $tagged $native]]" : "access $native"}]
        }
        set off [string equal $o(stp.port_mode) disabled]
        set W($p,portfast) [expr {$off || [string equal $o(stp.edge) enabled] || ([string equal $o(stp.edge) auto] && !$trunk && ![string equal $native ""])}]
        set W($p,bpdufilter) $off
        set W($p,bpduguard) [expr {!$off && [string equal $o(stp.bpdu_guard) enabled]}]
        if {$W($p,bpduguard)} { set W(guard) 1 }
        set W($p,isolated) [string equal $o(isolation) enabled]
        set s {}
        if {[string equal $o(stormctrl.status) enabled]} {
            set lev [string equal $o(stormctrl.type) level]
            foreach {k kind} {bcast broadcast mcast multicast} {
                if {[number $o(stormctrl.$k) 0 [expr {$lev ? 100 : 14880950}]]} { lappend s $kind [expr {$lev ? "level" : "pps"}] $o(stormctrl.$k) }
            }
            if {![string equal $o(stormctrl.ucast) ""]} { lappend NOTES "port $idx: IOS cannot limit unknown unicast only; that part is left out" }
        }
        set W($p,storm) $s
        if {[info exists POE($p)]} { set W($p,poe) [expr {[string equal $o(poe) shutdown] ? "never" : "auto"}] }
        set W($p,speed) "auto auto"
        if {[string equal $o(autoneg) disabled] && ![cage $p]} {
            if {[string equal $o(speed) 1000]} { if {![string match Fa* $p]} { set W($p,speed) "1000 auto" }
            } elseif {[lsearch {10 100} $o(speed)] >= 0} { set W($p,speed) "$o(speed) [expr {[string equal $o(duplex) enabled] ? "full" : "half"}]" }
        }
        # IOS looks for loops on every port by itself; with UniFi's loop protection off, that is left as it is
        if {[string equal $o(keepalive) enabled] && ![cage $p]} { set W($p,keepalive) 1; set W(loops) 1 }
        set W($p,flow) [expr {[string equal $o(flowctrl) enabled] ? "desired" : "off"}]
        set W($p,med) [expr {![string equal $o(lldpmed.opmode) disabled]}]
        set special [expr {[string equal $o(opmode) aggregate] ? "it is in an aggregation" : [string equal $o(opmode) mirror] ? "it is a mirror port" : [info exists W($p,vlan)] ? "" : "it has no untagged VLAN"}]
        set W($p,limit) [want_limit $idx $p $o(egress_rate_limit_kbps) $W($p,speed)]
        set W($p,secure) {}
        if {[string equal $o(port-security) enabled] && !$W($p,shutdown)} {
            set macs {}
            foreach k [array names c switch.port.$idx.port-security.mac.*] { if {![string equal [mac $c($k)] ""]} { lappend macs [mac $c($k)] } }
            if {![string equal $special ""] || ![llength $macs]} {
                lappend NOTES "port $idx: MAC filter NOT applied, the port stays open: [expr {[llength $macs] ? $special : "the list is empty"}]"
            } else {
                foreach m [lsort -unique $macs] {
                    if {$trunk} { foreach x [lsort -integer [concat $native $tagged]] { lappend W($p,secure) "[dotted $m] vlan $x" } } else { lappend W($p,secure) [dotted $m] }
                }
                if {[llength $W($p,secure)] > 128} { lappend NOTES "port $idx: too many VLANs for a MAC filter; NOT applied"; set W($p,secure) {} }
            }
        }
        if {![string equal $W(dot1x) ""]} {
            set W($p,dot1x) {}; set mode $o(dot1x.mode); set W($p,control) $mode
            if {[string equal $W(dot1x) on] && ![string equal $mode force_authorized]} {
                if {![string equal $special ""]} { lappend NOTES "port $idx: 802.1X NOT applied, the port stays open: $special"
                } elseif {[string equal $mode force_unauthorized]} { set W($p,dot1x) {{authentication port-control force-unauthorized} {dot1x pae authenticator}}
                } else {
                    set l [list "authentication host-mode [expr {[string equal $mode auto] ? "multi-host" : "multi-auth"}]" "authentication periodic" \
                        "authentication port-control auto" "authentication timer reauthenticate server" "dot1x pae authenticator"]
                    if {[string equal $mode mac_based]} { lappend l mab; set W(mab) 1
                        if {[number $o(dot1x.idle_timeout) 1 65535]} { lappend l "authentication timer inactivity $o(dot1x.idle_timeout)" } }
                    if {![string equal $W(fallback) ""]} {
                        if {$trunk} { lappend NOTES "port $idx: the fallback VLAN needs a port without tagged VLANs; left out" } else {
                            foreach e {fail no-response} { lappend l "authentication event $e action authorize vlan $W(fallback)" } }
                    }
                    set W($p,dot1x) [lsort $l]
                }
            }
        }
        if {[string equal $special ""]} { set W($p,acl) $W(acl) } elseif {![string equal $W(acl) ""] && [string equal $o(opmode) aggregate]} { set aggr 1 }
        if {[llength $W(alone)] && ![string equal $native ""]} {
            if {!$trunk && [lsearch -exact $W(alone) $native] >= 0} { set W($p,isolated) 1 }
            if {$trunk && [llength [minus $W(alone) [minus $W(alone) [concat $native $tagged]]]]} { set mixed 1 }
        }
        set W($p,lag) ""
        if {[string equal $o(opmode) aggregate]} {
            if {[number $o(lag) 1 24]} { set W($p,lag) $o(lag); lappend members($o(lag)) $p } else { lappend NOTES "port $idx: IOS has no aggregation number $o(lag)" }
        }
        if {[string equal $o(opmode) mirror] && [info exists c(switch.port.$idx.mirror_port)] && [number $c(switch.port.$idx.mirror_port) 1 [llength $SW(ports)]]
                && $c(switch.port.$idx.mirror_port) != $idx} {
            if {[info exists W(mirror)]} { lappend NOTES "port $idx: one mirror at a time; this one is left out" } else { set W(mirror) [list [lindex $SW(ports) [expr {$c(switch.port.$idx.mirror_port) - 1}]] $p] }
        }
        unset o
    }
    if {[info exists aggr]} { lappend NOTES "ACL rules and isolation: IOS cannot put them on aggregated ports; there they work only for traffic that this switch routes" }
    if {[info exists mixed]} { lappend NOTES "device isolation: on ports with tagged VLANs it works only in networks whose router is this switch" }
    # every member of a channel, and the channel itself, carry the settings of its first port
    renumber members
    foreach g [array names members] {
        if {[lsearch -exact $UPLINK Po$g] >= 0} { lappend NOTES "aggregation $g holds the uplink and is left alone"; foreach p $members($g) { set W($p,lag) ""; }; continue }
        lappend W(channels) $g; set first [lindex $members($g) 0]
        set W(ports) [concat Po$g $W(ports)]
        foreach k {vlan voice portfast bpdufilter bpduguard} {
            if {![info exists W($first,$k)]} continue
            set W(Po$g,$k) $W($first,$k)
            foreach p [lrange $members($g) 1 end] { set W($p,$k) $W($first,$k) }
        }
    }
    set W(vlans) [lsort -integer -unique $W(vlans)]; set W(quiet) [lsort -integer -unique $W(quiet)]
    if {[info exists c(resolv.host.1.name)]} {
        regsub -all {[^A-Za-z0-9-]} $c(resolv.host.1.name) "" n; regsub {^[^A-Za-z]+} $n "" n; set n [string trimright [string range $n 0 62] -]
        if {![string equal $n ""]} { set W(hostname) $n }
    }
    if {[info exists c(switch.stp.status)]} {
        if {[string equal $c(switch.stp.status) enabled]} {
            if {[info exists c(switch.stp.priority)] && [number $c(switch.stp.priority) 0 61440] && $c(switch.stp.priority) % 4096 == 0} { set W(priority) $c(switch.stp.priority) }
            if {[info exists c(switch.stp.version)]} { switch -exact -- $c(switch.stp.version) { rstp { set W(mode) rapid-pvst } stp { set W(mode) pvst } } }
        } else { lappend NOTES "spanning tree is off in UniFi; it stays on here, because a loop would take the network down" }
    }
    if {[info exists c(switch.jumboframes)] && [string equal $c(switch.jumboframes) enabled]} { set W(jumbo) 1 }
    set W(snoop) ""
    if {[info exists c(switch.dhcp_snoop.status)] && [string equal $c(switch.dhcp_snoop.status) enabled]} {
        if {[llength $UPLINK]} { set W(snoop) [ranges $W(vlans)] } else { lappend NOTES "DHCP snooping needs a known uplink; left off" }
    }
    set W(drops) {}
    foreach m $ST(blocked) { foreach v $W(vlans) { lappend W(drops) "[dotted $m] $v" } }
    want_querier c $rows
}
# UniFi numbers aggregations in its own way. One that the switch has already, with the same ports, keeps its number.
proc renumber {name} {
    upvar $name members; global CH W
    set used {}
    foreach g [lsort -integer [array names members]] {
        set to($g) ""
        foreach h [array names CH] {
            set have {}; foreach m $CH($h) { lappend have [lindex $m 0] }
            if {[string equal [lsort $have] [lsort $members($g)]]} { set to($g) $h; lappend used $h }
        }
    }
    foreach g [lsort -integer [array names members]] {
        if {[string equal $to($g) ""]} { for {set h $g; set i 0} {[lsearch $used $h] >= 0 && $i < 24} {incr i} { set h [expr {$h % 24 + 1}] }; set to($g) $h; lappend used $h }
        set new($to($g)) $members($g)
        foreach p $members($g) { set W($p,lag) $to($g) }
    }
    if {[info exists new]} { unset members; array set members [array get new] }
}
# Which VLANs this switch asks for their multicast members, and how
proc want_querier {name rows} {
    upvar $name c; global W
    set W(igmp) {}; set W(queriers) {}
    foreach i $rows {
        set at switch.vlan.$i; set v $c($at.id)
        if {![on? c $at.igmp_snooping]} continue
        if {[on? c $at.igmp_fastleave]} { lappend W(igmp) "$v immediate-leave" }
        if {![on? c $at.igmp_querier_status]} continue
        lappend W(queriers) $v
        if {[info exists c($at.igmp_querier)] && [ip? $c($at.igmp_querier)]} { lappend W(igmp) "$v querier address $c($at.igmp_querier)" }
        if {[info exists c($at.igmp_maxresponse)] && [number $c($at.igmp_maxresponse) 1 25]} { lappend W(igmp) "$v querier max-response-time $c($at.igmp_maxresponse)" }
        # RFC 3376: a member is forgotten after two questions and one answer time
        set rsp 10; if {[info exists c($at.igmp_maxresponse)] && [number $c($at.igmp_maxresponse) 1 25]} { set rsp $c($at.igmp_maxresponse) }
        if {[info exists c($at.igmp_groupmembership)] && [number $c($at.igmp_groupmembership) 2 3600]} {
            set n [expr {($c($at.igmp_groupmembership) - $rsp) / 2}]; if {$n > $rsp} { lappend W(igmp) "$v querier query-interval $n" } }
    }
}
# UniFi says kbit/s, IOS wants 10 to 90 percent of the port's speed
proc want_limit {idx p kbps speed} {
    global IF NOTES
    if {![number $kbps 64 9999999]} { return "" }
    set s [lindex $speed 0]
    if {[info exists IF($p,up)] && $IF($p,up) && $IF($p,speed)} { set s $IF($p,speed) } elseif {![regexp {^[0-9]+$} $s]} { set s [rate $p] }
    set n [expr {round(double($kbps) / $s / 10.0)}]
    if {$n >= 100} { return "" }
    if {$n < 10} { lappend NOTES "port $idx: IOS limits to 10% of the port's speed at least, so this becomes [expr {$s / 10}] Mbit/s"; set n 10 }
    return [expr {$n > 90 ? 90 : $n}]
}

# The running configuration -> H, in the same words
proc have_port {p lines} {
    global H
    array set H [list $p,shutdown 0 $p,description "" $p,portfast 0 $p,bpdufilter 0 $p,bpduguard 0 $p,isolated 0 $p,storm {} $p,poe auto $p,lag "" $p,voice "" $p,trust 0 $p,routed 0 $p,keepalive 1 $p,flow off $p,med 1 $p,limit "" $p,secure {} $p,secured 0 $p,dot1x {} $p,acl "" $p,more {}]
    set mode dynamic; set acc 1; set nat 1; set all ""; set sp auto; set du auto; set st {}; set sec {}; set auth {}
    foreach l $lines {
        switch -glob -- $l {
            "shutdown" { set H($p,shutdown) 1 }
            "description *" { set H($p,description) [string trim [string range $l 12 end]] }
            "switchport mode *" { set mode [lrange $l 2 end] }
            "switchport access vlan *" { set acc [lindex $l 3] }
            "switchport trunk native vlan *" { set nat [lindex $l 4] }
            "switchport trunk allowed vlan add *" { append all ,[lindex $l 5] }
            "switchport trunk allowed vlan *" { set all [lindex $l 4] }
            "switchport voice vlan *" { set H($p,voice) [lindex $l 3] }
            "switchport protected" { set H($p,isolated) 1 }
            "no switchport" { set H($p,routed) 1 }
            "spanning-tree portfast disable" {}
            "spanning-tree portfast*" { set H($p,portfast) 1 }
            "spanning-tree bpdufilter enable" { set H($p,bpdufilter) 1 }
            "spanning-tree bpduguard enable" { set H($p,bpduguard) 1 }
            "power inline auto*" {}
            "power inline *" { set H($p,poe) [lindex $l 2] }
            "speed *" { set sp [lrange $l 1 end] }
            "duplex *" { set du [lindex $l 1] }
            "channel-group *" { set H($p,lag) [lindex $l 1] }
            "ip dhcp snooping trust" { set H($p,trust) 1 }
            "no keepalive" { set H($p,keepalive) 0 }
            "flowcontrol receive *" { set H($p,flow) [lindex $l 2] }
            "no lldp med-tlv-select *" { set H($p,med) 0 }
            "srr-queue bandwidth limit *" { set H($p,limit) [lindex $l 3] }
            "ip access-group * in" { set H($p,acl) [lindex $l 2] }
            "switchport port-security" { set H($p,secured) 1 }
            "switchport port-security mac-address *" { regsub { vlan (access|voice)$} [lrange $l 3 end] "" m; if {![string match sticky* $m]} { lappend sec $m } }
            "authentication *" - "mab*" - "dot1x pae *" { lappend auth [string trim $l] }
            "storm-control * level *" {
                if {[regexp {^storm-control (broadcast|multicast) level (pps )?([0-9.]+)([km]?)} $l x k pps n u]} {
                    set n [expr {$n * [lindex {1 1000 1000000} [lsearch {{} k m} $u]]}]
                    lappend st [list $k [expr {[string equal $pps ""] ? "level" : "pps"}] [format %.0f $n]]
                } else { lappend H($p,more) $l }
            }
            "switchport nonegotiate" - "switchport port-security *" - "lldp med-tlv-select *" - "no ip address" {}
            default { lappend H($p,more) $l }
        }
    }
    foreach s [lsort $st] { set H($p,storm) [concat $H($p,storm) $s] }
    if {[string equal $mode access]} { set H($p,vlan) "access $acc" } elseif {[string equal $mode trunk]} {
        set H($p,vlan) "trunk $nat [expr {[string equal $all ""] ? "1-4094" : [string equal $all none] ? "" : [ranges [ids $all]]}]"
    } else { set H($p,vlan) "$mode $acc" }
    set H($p,wide) "trunk $nat [expr {[string equal $all ""] ? "1-4094" : [string equal $all none] ? "" : [ranges [ids $all]]}]"
    set H($p,mode) $mode; set H($p,native) [expr {[string equal $mode trunk] ? $nat : $acc}]
    set H($p,speed) "$sp $du"
    set H($p,macs) [lsort $sec]; if {$H($p,secured)} { set H($p,secure) $H($p,macs) }
    set H($p,dot1x) [lsort $auth]
}
# One section of the running configuration: "interface Vlan20" and the lines under it
proc have_section {head lines} {
    global H
    switch -glob -- $head {
        "interface *" {
            set p [short [lindex [split $head] 1]]
            if {[regexp {^Vlan([0-9]+)$} $p x v]} { set H(svi,$v) $lines; if {[lsearch -glob $lines "description UniFi*"] >= 0} { lappend H(svis) $v }; return }
            if {[regexp {^Po([0-9]+)$} $p x g]} { lappend H(channels) $g } elseif {![port? $p]} return
            have_port $p $lines
        }
        "ip dhcp pool unifi-*" {
            set out {}; set lease "lease 1 0 0"
            foreach l $lines {
                if {[regexp {^lease ([0-9 ]+)$} $l x t]} { set lease "lease [lrange [concat $t 0 0] 0 2]"; continue }
                if {[regexp {^client-identifier (.*)$} $l x t]} { regsub -all {\.} $t "" t; set l "client-identifier $t" }
                lappend out $l
            }
            if {[lsearch -glob $out "network *"] >= 0} { lappend out $lease }
            set n [lindex $head 3]; lappend H(pools) $n; set H(pool,$n) $out
        }
        "ip access-list extended unifi-*" { set n [lindex $head 3]; lappend H(acls) $n; set H(acl,$n) [llength $lines] }
        "radius server unifi-*" { lappend H(radius) [lindex $head 2] }
        "aaa group server radius unifi" { set H(group) {}; foreach l $lines { if {[string match "server name *" $l]} { lappend H(group) [lindex $l 2] } } }
    }
}
proc have {} {
    global H
    catch {unset H}
    array set H {vlans {} channels {} hostname "" priority 32768 mode pvst snoopon 0 snoop "" option82 1 quiet {} drops {} guard 0 loops 0 lldp 0 sessions {} jumbo 0 svis {} pools {} excluded {} routes {} routing 0 defgw "" nodhcp 0 acls {}
        aaa 0 authc 0 authz 0 mab 0 dot1x 0 radius {} group - querier 0 silent {} igmp {}}
    set run [show "show running-config"]
    if {![regexp -line {^end\s*$} $run]} { error "the running configuration did not come through whole" }
    set head ""; set lines {}
    foreach l [concat [split $run "\n"] [list "!"]] {
        if {[string match " *" $l]} { lappend lines [string trim $l]; continue }
        if {![string equal $head ""]} { have_section $head $lines }
        set l [string trim $l]; set head $l; set lines {}
        switch -glob -- $l {
            "ip routing" { set H(routing) 1 }
            "no service dhcp" { set H(nodhcp) 1 }
            "ip default-gateway *" { set H(defgw) [lindex $l 2] }
            "ip dhcp excluded-address *" { lappend H(excluded) [lrange $l 3 end] }
            "ip route *" { if {[regexp {^ip route ([0-9.]+ [0-9.]+ \S+)(.*)$} $l x k rest]} { lappend H(routes) $k; set H(route,$k) [regexp { name unifi( |$)} $rest] } }
            "aaa new-model" { set H(aaa) 1 }
            "aaa authentication dot1x default group unifi" { set H(authc) 1 }
            "aaa authorization network default group unifi" { set H(authz) 1 }
            "mab request format attribute 1 groupsize 12 *" { set H(mab) 1 }
            "dot1x system-auth-control" { set H(dot1x) 1 }
            "ip igmp snooping querier" { set H(querier) 1 }
            "no ip igmp snooping vlan * querier" { lappend H(silent) [lindex $l 5] }
            "ip igmp snooping vlan * *" { lappend H(igmp) [lrange $l 4 end] }
            "hostname *" { set H(hostname) [lindex $l 1] }
            "system mtu jumbo *" { set H(jumbo) [expr {[lindex $l 3] > 1500}] }
            "spanning-tree mode *" { set H(mode) [lindex $l 2] }
            "spanning-tree vlan 1-4094 priority *" { set H(priority) [lindex $l 4] }
            "spanning-tree mst 0 priority *" { set H(mstpriority) [lindex $l 4] }
            "ip dhcp snooping" { set H(snoopon) 1 }
            "ip dhcp snooping vlan *" { append H(snoop) ,[lindex $l 4] }
            "no ip dhcp snooping information option" { set H(option82) 0 }
            "no ip igmp snooping vlan *" { if {[llength $l] == 6} { set H(quiet) [concat $H(quiet) [ids [lindex $l 5]]] } }
            "errdisable recovery cause bpduguard" { set H(guard) 1 }
            "errdisable recovery cause loopback" { set H(loops) 1 }
            "lldp run" { set H(lldp) 1 }
            "mac address-table static * vlan * drop" { lappend H(drops) "[lindex $l 3] [lindex $l 5]" }
            "monitor session * interface *" { set n [lindex $l 2]; if {[lsearch $H(sessions) $n] < 0} { lappend H(sessions) $n }
                set H(s$n,[lindex $l 3]) [short [lindex $l 5]] }
        }
    }
    set H(snoop) [expr {$H(snoopon) ? [ranges [ids $H(snoop)]] : ""}]
    if {[string equal $H(mode) mst]} { set H(priority) [expr {[info exists H(mstpriority)] ? $H(mstpriority) : 32768}] }
    foreach l [split [show "show vlan brief"] "\n"] { if {[regexp {^([0-9]+)\s+\S.*\s(active|suspended|act/|sus/)} $l x v]} { lappend H(vlans) $v; regexp {^[0-9]+\s+(.*\S)\s+(active|suspended|act/|sus/)} $l x H(vlan,$v) } }
    if {![llength $H(vlans)]} { error "show vlan brief lists no VLANs" }
}
# --- taking over the settings that the switch has ----------------------------------------------------------------------
# UniFi never reads a switch's settings back. So the agent describes them in its reports, unifi-import.js makes them in
# UniFi, and the agent compares. With `unifi apply auto`, UniFi configures the switch from the moment that both are the same.
proc vlan_of {p} { global H SW; return [expr {[string match dynamic* $H($p,mode)] ? ([info exists SW(trunk,$p)] && $SW(trunk,$p) ? $H($p,wide) : "access [lindex $H($p,vlan) end]") : $H($p,vlan)}] }
proc take {} {
    global H SW IF UPLINK POE CH
    set names {}; catch {unset g}; set order {}
    foreach p $SW(ports) {
        if {![info exists H($p,vlan)]} { have_port $p {} }
        set i $SW(idx,$p); set b {}
        if {![string equal $H($p,description) ""]} { lappend names "\"$i\":[js $H($p,description)]" }
        if {$H($p,routed)} { lappend b "\"routed\":1" } else {
            set q $p; if {[string length $H($p,lag)] && [info exists H(Po$H($p,lag),vlan)]} { set q Po$H($p,lag) }
            foreach {m nat t} [vlan_of $q] break
            lappend b "\"native\":$nat"
            if {[string equal $m trunk]} { lappend b "\"tagged\":\"$t\"" }
            if {[regexp {^[0-9]+$} $H($p,voice)]} { lappend b "\"voice\":$H($p,voice)" }
            if {[string length $H($p,lag)]} { lappend b "\"lag\":$H($p,lag)" }
            foreach {k n} {shutdown off isolated isolated portfast edge bpduguard guard bpdufilter nostp} { if {$H([expr {[lsearch {portfast bpduguard bpdufilter} $k] >= 0 ? $q : $p}],$k)} { lappend b "\"$n\":1" } }
        }
        if {[string equal $H($p,poe) never]} { lappend b "\"nopoe\":1" }
        if {!$H($p,med)} { lappend b "\"nomed\":1" }
        if {![string equal $H($p,flow) off]} { lappend b "\"flow\":1" }
        if {[regexp {^(10|100|1000) (full|half|auto)$} $H($p,speed) x n d]} { lappend b "\"speed\":$n,\"full\":[expr {[string equal $d half] ? 0 : 1}]" }
        foreach {kind unit n} $H($p,storm) { lappend b "\"[string range $kind 0 0]cast\":$n,\"storm\":\"$unit\"" }
        if {[string length $H($p,limit)]} {
            set n [rate $p]; if {[info exists IF($p,up)] && $IF($p,up) && $IF($p,speed)} { set n $IF($p,speed) }
            lappend b "\"limit\":[expr {$H($p,limit) * $n * 10}]" }
        if {[llength $H($p,secure)] && [string match access* [vlan_of $p]]} { set t {}; foreach m $H($p,secure) { lappend t "\"[mac $m]\"" }; lappend b "\"macs\":\[[join $t ,]\]" }
        set b [join $b ,]
        if {![info exists g($b)]} { lappend order $b; set g($b) {} }
        lappend g($b) $i
    }
    set rows {}; foreach b $order { lappend rows "{\"ports\":\"[ranges $g($b)]\",$b}" }
    set vl {}; foreach v $H(vlans) { if {$v < 1002 || $v > 1005} { set n ""; catch {set n $H(vlan,$v)}; lappend vl "\"$v\":[js $n]" } }
    set up 0; foreach p $UPLINK { if {[info exists SW(idx,$p)] && !$up} { set up $SW(idx,$p) } }
    set out "\"host\":[js $H(hostname)],\"uplink\":$up,\"stp\":[js $H(mode)],\"priority\":$H(priority),\"jumbo\":$H(jumbo),\"quiet\":\"[ranges $H(quiet)]\",\"vlans\":{[join $vl ,]},\"names\":{[join $names ,]},\"groups\":\[[join $rows ,]\]"
    if {[info exists H(s1,source)] && [info exists H(s1,destination)] && [info exists SW(idx,$H(s1,source))] && [info exists SW(idx,$H(s1,destination))]} { append out ",\"mirror\":\[$SW(idx,$H(s1,source)),$SW(idx,$H(s1,destination))\]" }
    return $out
}
# Do two descriptions of a port's VLANs mean the same for the VLANs that exist here?
proc alike {a b} {
    global H
    if {![string equal [lrange $a 0 1] [lrange $b 0 1]]} { return 0 }
    set x [ids [lindex $a 2]]; set y [ids [lindex $b 2]]
    foreach v $H(vlans) { if {($v < 1002 || $v > 1005) && ([lsearch $x $v] >= 0) != ([lsearch $y $v] >= 0)} { return 0 } }
    return 1
}
# Is a setting that is written differently the same in effect? Then it stays as it was typed after taking over.
proc same? {p k} {
    global W H
    if {[string equal $k vlan] && [alike $W($p,vlan) [vlan_of $p]]} { return 1 }
    # UniFi forgets the VLANs of a port that is off
    if {[info exists W($p,shutdown)] && $W($p,shutdown) && $H($p,shutdown) && [lsearch {shutdown description} $k] < 0} { return 1 }
    return [expr {[string equal $k portfast] && $W($p,bpdufilter) && $H($p,bpdufilter)}]
}
# DHCP snooping is one setting for the whole site in UniFi, on by default, and it stops a DHCP server behind a port that is not the
# uplink. After taking over the settings of a switch, that switch keeps its own.
proc keep_snooping {} {
    global W H NOTES SET
    if {![string equal $SET(apply) auto] || [string equal $W(snoop) $H(snoop)]} return
    set W(snoop) $H(snoop); set W(kept) 1
    lappend NOTES "DHCP snooping stays [expr {[string equal $H(snoop) ""] ? "off" : "on"}] on this switch, as it was; UniFi has one setting for the whole site (to follow that: unifi apply on)"
}
# What would work differently if UniFi took over now: {Gi1/0/5 {vlan poe}} ...
proc differ {} {
    global W H ST UPLINK SW
    keep_snooping
    set out {}
    foreach p $W(ports) {
        if {![info exists H($p,vlan)]} { if {[string match Po* $p]} { lappend out [list $p new] }; continue }
        if {$H($p,routed)} continue
        set d {}
        foreach k {lag description voice vlan portfast bpdufilter bpduguard isolated storm poe speed flow med limit keepalive secure dot1x acl shutdown} {
            if {![info exists W($p,$k)] || [string equal $W($p,$k) $H($p,$k)]} continue
            if {[same? $p $k]} continue
            if {[string equal $k acl] && ![string match unifi-* $H($p,acl)] && [string equal $W($p,acl) ""]} continue
            # on a member of an aggregation, IOS keeps these at the aggregation itself
            if {[string length $H($p,lag)] && [lsearch {vlan voice portfast bpdufilter bpduguard} $k] >= 0} continue
            lappend d $k
        }
        if {![llength $d]} continue
        if {[info exists SW(idx,$p)]} { if {![info exists at($d)]} { lappend kinds $d }; lappend at($d) $SW(idx,$p) } else { lappend out [list $p $d] }
    }
    if {[info exists kinds]} { foreach d $kinds { lappend out [list "port [ranges $at($d)]" $d] } }
    set d {}
    foreach k {hostname mode priority} { if {[info exists W($k)] && ![string equal $W($k) $H($k)] && !([string equal $k mode] && [string equal $H(mode) mst])} { lappend d $k } }
    if {![string equal $W(snoop) $H(snoop)]} { lappend d "DHCP snooping" }
    if {[info exists W(jumbo)] && !$H(jumbo)} { lappend d jumbo }
    if {[llength $d]} { lappend out [list switch $d] }
    return $out
}
proc applying {} { global SET ST; return [expr {[string equal $SET(apply) on] || ([string equal $SET(apply) auto] && $ST(same))}] }
# The running configuration on the flash, in a file that `configure replace` takes. An earlier one is never written over.
proc backup {} {
    global FLASH
    set run [show "show running-config"]
    if {![regexp -line {^end\s*$} $run]} { error "the running configuration did not come through whole" }
    regsub {^.*?\n(?=version )} $run "" run
    set t [clock format [clock seconds] -format %Y%m%d-%H%M%S]; set n before-unifi-$t
    for {set i 1} {[file exists $FLASH$n.cfg]} {incr i} { set n before-unifi-$t-$i }
    write_file $FLASH$n.cfg "[string trimright $run]\n"
    if {![regexp {\nend\n$} [read_file $FLASH$n.cfg]]} { error "the copy on the flash is not whole; is the flash full?" }
    # the VLANs with their names are not in the running configuration of a VTP server
    write_file $FLASH$n.vlans [show? "show vlan brief"]
    return $n.cfg
}

# Routing needs an SDM template that sets hardware aside for it; IOS changes that only at a restart.
proc read_template {} {
    global SW
    set t [show? "show sdm prefer"]
    set SW(template) ""; set SW(next) ""; set SW(lite) [regexp -- {-(S|LL)$|-SM-} $SW(model)]        ;# LAN Lite
    regexp {current template is\W+(?:the\W+)?([a-z-]+)} $t x SW(template)
    if {[regexp {next reload[^a-z\n]*(?:the )?template\W+(?:will be|is)\W+(?:the\W+)?([a-z-]+)} $t x n]} { set SW(next) $n }
    set SW(l3) [expr {!$SW(lite) && ([string match WS-C2960XR* $SW(model)] || [string match *routing* $SW(template)])}]
}

proc plan_routing {} {
    global W H ST SW HOLD SVIS
    upvar S S
    set svis $W(svis); set SVIS {}
    if {$W(routing) && !$SW(l3)} {
        lappend HOLD "routing: this switch is not ready for it, type: unifi routing on"
        set svis {}
    }
    foreach v $svis {
        # an address that somebody else gave the switch in this VLAN is never replaced
        if {[info exists H(svi,$v)] && [lsearch $H(svis) $v] < 0 && [lsearch -glob $H(svi,$v) "ip address *"] >= 0} {
            lappend HOLD "routing: VLAN $v already has an address on this switch (interface Vlan$v), remove that first"; continue }
        lappend SVIS $v
    }
    set pools {}; foreach n $W(pools) { if {[lsearch -exact $SVIS [lindex [split $n -] 1]] >= 0} { lappend pools $n } }
    foreach n $H(pools) {
        if {[lsearch -exact $pools $n] < 0} { step switch "remove DHCP $n" [list "no ip dhcp pool $n"]; continue }
        # another network, or another device for an address: that needs a new pool
        if {[lsearch -exact $H(pool,$n) [lindex $W(pool,$n) 0]] < 0 || ([string match "host *" [lindex $W(pool,$n) 0]] && ![string equal [lsort $H(pool,$n)] [lsort $W(pool,$n)]])} {
            step switch "DHCP $n starts anew" [list "no ip dhcp pool $n"]; set anew($n) 1 }
    }
    foreach v [minus $H(svis) $SVIS] { step switch "no longer the router of VLAN $v" [list "no interface Vlan$v"] }
    if {[llength $W(rules)] && ![info exists H(acl,$W(acl))]} { set H(acl,$W(acl)) 0 }
    if {[llength $W(rules)] && $H(acl,$W(acl)) != [llength $W(rules)]} {
        set l [expr {$H(acl,$W(acl)) ? [list "no ip access-list extended $W(acl)"] : {}}]
        for {set i 0} {$i < [llength $W(rules)]} {incr i 40} { step switch "[llength $W(rules)] rules" [concat $l [list "ip access-list extended $W(acl)"] [lrange $W(rules) $i [expr {$i + 39}]] exit]; set l {} }
    }
    foreach v $SVIS {
        set have {}; if {[info exists H(svi,$v)]} { set have $H(svi,$v) }
        set out {}
        foreach l $have { if {([string match "ip helper-address *" $l] || [string match "ip access-group *" $l]) && [lsearch -exact $W(svi,$v) $l] < 0} { lappend out "no $l" } }
        set out [concat $out [minus $W(svi,$v) $have]]
        if {[lsearch -exact $have shutdown] >= 0 || [lsearch $H(svis) $v] < 0} { lappend out "no shutdown" }
        if {[llength $out]} { step switch "router of VLAN $v" [concat [list "interface Vlan$v"] $out] }
    }
    # addresses that DHCP must not give away; the old ones of the agent are those inside its own networks
    set lines {}
    foreach x $H(excluded) { if {[lsearch -exact $W(excluded) $x] < 0} {
        foreach n $H(pools) { foreach {k a m} [lindex $H(pool,$n) [lsearch -glob $H(pool,$n) "network *"]] {
            if {[string equal $k network] && [string equal [net [lindex $x 0] $m] $a]} { lappend lines "no ip dhcp excluded-address $x"; break } } }
    } }
    if {[llength $pools]} {
        set lines [concat $lines [split_lines "ip dhcp excluded-address " [minus $W(excluded) $H(excluded)]]]
        if {$H(nodhcp)} { lappend lines "service dhcp" }
    }
    step switch "DHCP ranges" $lines
    foreach n $pools {
        set have {}; if {[info exists H(pool,$n)] && ![info exists anew($n)]} { set have $H(pool,$n) }
        set out {}
        foreach l [minus $have $W(pool,$n)] { if {[lsearch -glob $W(pool,$n) "[lindex $l 0] *"] < 0} { lappend out "no $l" } }
        foreach l [minus $W(pool,$n) $have] {
            if {[regexp {^client-identifier (.*)$} $l x t]} { regsub -all {(....)} $t {\1.} t; set l "client-identifier [string trimright $t .]" }
            lappend out $l
        }
        if {[llength $out]} { step switch "DHCP $n" [concat [list "ip dhcp pool $n"] $out exit] }
    }
    plan_routes $SVIS
}
proc split_lines {before items} { set out {}; foreach x $items { lappend out "$before$x" }; return $out }

# "ip routing" makes IOS forget its default gateway, so the way to the controller is written down first.
proc plan_routes {svis} {
    global W H ST SW HOLD
    upvar S S
    set own {}; set theirs {}
    foreach k $H(routes) { if {$H(route,$k)} { lappend own $k } else { lappend theirs $k } }
    if {[llength $svis]} {
        set want {}
        foreach k $W(routes) {
            if {[lsearch -exact $theirs $k] >= 0} continue
            if {[string match "0.0.0.0 0.0.0.0 *" $k] && [lsearch -glob $theirs "0.0.0.0 0.0.0.0 *"] >= 0} { continue }
            if {[regexp { Vlan([0-9]+)$} $k x v] && [lsearch -exact $svis $v] < 0} continue
            lappend want $k
        }
        set ip [lindex [split [string range [inform_url] 7 end] :/] 0]
        set via ""
        foreach k $own { if {[string match "$ip 255.255.255.255 *" $k]} { set via [lindex $k 2] } }
        if {[string equal $via ""] && ![info exists SW(near)] && [lsearch -glob $theirs "0.0.0.0 0.0.0.0 *"] < 0} { set via [expr {[string equal $H(defgw) ""] ? $SW(gw) : $H(defgw)}] }
        if {[ip? $ip] && ![string equal $via ""]} { lappend want "$ip 255.255.255.255 $via" }
        if {[llength $want] + [llength $theirs] > 16} { lappend HOLD "routing: more than the 16 static routes that this switch can have" }
    } elseif {$ST(routing) || [llength $own]} { set want {} } else return
    set out {}
    if {![llength $svis] && $ST(routing) && $H(routing)} { lappend out "no ip routing" }
    foreach k [lsort -decreasing [minus $want $own]] { lappend out "ip route $k name unifi" }
    foreach k [minus $own $want] { lappend out "no ip route $k name unifi" }
    if {[llength $svis] && !$H(routing)} { lappend out "ip routing" }
    if {![llength $out]} return
    if {[string equal $ST(noroute) [sum $out]]} { lappend HOLD "routing: the controller was not reachable with it, so it was undone; it is tried again when you change something in UniFi, or with: unifi routing on"; return }
    step routing [expr {[llength $svis] ? "routing between networks" : "no routing any more"}] $out
}

# VLAN numbers above 1005 (UniFi uses 4040 between switch and gateway) exist only when VTP leaves the switch alone.
proc plan_vtp {vlans} {
    global HOLD
    upvar S S
    set high {}; foreach v $vlans { if {$v > 1005} { lappend high $v } }
    if {![llength $high]} { return $vlans }
    set t [show? "show vtp status"]; set mode ""; set domain ""
    regexp {Operating Mode\s*:\s*([A-Za-z]+)} $t x mode
    regexp -line {VTP Domain Name[ \t]*:[ \t]*(\S*)} $t x domain
    if {[lsearch {"" transparent off} [string tolower $mode]] >= 0 || [regexp {running[ \t]*:[ \t]*3} $t]} { return $vlans }
    if {[string equal $domain ""] && [string equal [string tolower $mode] server]} { step switch "VTP off, for VLAN [ranges $high]" {{vtp mode transparent}}; return $vlans }
    lappend HOLD "VLAN [ranges $high]: needs 'vtp mode transparent', and this switch is in VTP domain $domain; type that yourself if no other switch depends on it"
    return [minus $vlans $high]
}

proc plan_radius {when} {
    global W H HOLD
    upvar S S
    set ours [expr {$H(authc) || [llength $H(radius)] || [llength $H(group)] > 1 || ![string equal $H(group) -]}]
    if {[string equal $W(dot1x) ""] || ([string equal $W(dot1x) off] && !$ours)} return
    if {[string equal $W(dot1x) on] && !$H(aaa)} {
        if {[string equal $when first]} { lappend HOLD "802.1X waits for you: 'aaa new-model' changes how people log in to the switch, so type it yourself (see the guide)"
            foreach k [array names W *,dot1x] { unset W($k) } }
        return
    }
    set out {}
    if {[string equal $W(dot1x) on] && [string equal $when first]} {
        foreach n [minus $W(radius) $H(radius)] { step switch "RADIUS server" [concat $W(radius,$n) exit] }
        if {![string equal [lsort $W(radius)] [lsort $H(group)]] && [llength $W(radius)]} {
            set l {}; if {![string equal $H(group) -]} { foreach n [minus $H(group) $W(radius)] { lappend l "no server name $n" } }
            foreach n [minus $W(radius) $H(group)] { lappend l "server name $n" }
            step switch "RADIUS group" [concat [list "aaa group server radius unifi"] $l exit]
        }
        if {!$H(authc)} { lappend out "aaa authentication dot1x default group unifi" }
        if {!$H(authz) && $W(dynvlan)} { lappend out "aaa authorization network default group unifi" }
        if {!$H(mab) && $W(mab)} { lappend out "mab request format attribute 1 groupsize 12 separator - uppercase" }
        if {!$H(dot1x)} { lappend out "dot1x system-auth-control" }
    } elseif {[string equal $when last]} {
        if {[string equal $W(dot1x) off]} {
            if {$H(dot1x)} { lappend out "no dot1x system-auth-control" }
            if {$H(authc)} { lappend out "no aaa authentication dot1x default" }
        }
        if {$H(authz) && ([string equal $W(dot1x) off] || !$W(dynvlan))} { lappend out "no aaa authorization network default group unifi" }
        if {[string equal $W(dot1x) off] && ![string equal $H(group) -]} { lappend out "no aaa group server radius unifi" }
        foreach n [minus $H(radius) $W(radius)] { lappend out "no radius server $n" }
    }
    step switch "802.1X" $out
}
proc plan_querier {} {
    global W H ST
    upvar S S
    set out {}; set kinds {immediate-leave {querier address} {querier max-response-time} {querier query-interval}}
    foreach l [minus $H(igmp) $W(igmp)] { if {[lsearch $W(vlans) [lindex $l 0]] >= 0} { foreach k $kinds {
        if {[string match "$k*" [lrange $l 1 end]] && [lsearch -glob $W(igmp) "[lindex $l 0] $k*"] < 0} { lappend out "no ip igmp snooping vlan [lindex $l 0] $k" } } } }
    # The querier of the whole switch asks in every VLAN that does not say no
    set silent [minus $W(vlans) $W(queriers)]
    if {[llength $W(queriers)]} {
        if {[llength [minus $W(queriers) [minus $W(queriers) $H(silent)]]]} { lappend out "no ip igmp snooping querier" "ip igmp snooping querier"; set H(silent) {} } elseif {!$H(querier)} { lappend out "ip igmp snooping querier" }
        foreach v [minus $silent $H(silent)] { lappend out "no ip igmp snooping vlan $v querier" }
    } elseif {$H(querier) && [llength $H(silent)]} { lappend out "no ip igmp snooping querier" }
    foreach l [minus $W(igmp) $H(igmp)] { lappend out "ip igmp snooping vlan $l" }
    step switch "IGMP querier" $out
}
proc allowed {spec} {
    set out {}; set cur ""; set add ""
    foreach r [split $spec ,] {
        if {[string length "$cur,$r"] > 180} { lappend out "switchport trunk allowed vlan $add$cur"; set add "add "; set cur "" }
        set cur [expr {[string equal $cur ""] ? $r : "$cur,$r"}]
    }
    return [lappend out "switchport trunk allowed vlan $add$cur"]
}

# What to type: {where what {line line ...}} in order. Nothing the agent did not make is ever removed.
proc plan {} {
    global W H ST UPLINK SW HOLD SET
    set S {}; set HOLD {}
    keep_snooping
    proc step {where what lines} { upvar S S; if {[llength $lines]} { lappend S [list $where $what $lines] } }
    set odd {1002 1003 1004 1005}
    foreach n $ST(sessions) { if {[lsearch $H(sessions) $n] >= 0 && ![info exists W(mirror)]} { step switch mirror [list "no monitor session $n"] } }
    if {!$H(lldp)} { step switch LLDP {{lldp run}} }
    if {[info exists W(hostname)] && ![string equal $W(hostname) $H(hostname)]} { step switch name [list "hostname $W(hostname)"] }
    if {[info exists W(jumbo)] && !$H(jumbo)} { step switch "jumbo frames (work after a restart of the switch)" {{system mtu jumbo 9198}} }
    if {[info exists W(mode)] && ![string equal $H(mode) mst] && ![string equal $H(mode) $W(mode)]} { step switch "spanning tree mode" [list "spanning-tree mode $W(mode)"] }
    if {[info exists W(priority)] && $W(priority) != $H(priority)} {
        step switch "spanning tree priority" [list "spanning-tree [expr {[string equal $H(mode) mst] ? "mst 0" : "vlan 1-4094"}] priority $W(priority)"] }
    if {$W(guard) && !$H(guard)} { step switch "BPDU guard recovery" {{errdisable recovery cause bpduguard}} }
    if {$W(loops) && !$H(loops)} { step switch "loop recovery" {{errdisable recovery cause loopback}} }
    foreach v [plan_vtp [minus $W(vlans) [concat $H(vlans) $odd]]] { step switch "VLAN $v" [list "vlan $v" exit] }

    # The uplink must carry every VLAN. The untagged one stays what it is, so that the switch keeps its address.
    set up [lindex $UPLINK end]
    if {[llength $UPLINK] && [info exists H($up,mode)] && !$H($up,routed) && [llength $W(vlans)] > 1} {
        if {![string equal $H($up,mode) trunk]} {
            step uplink "$up becomes a trunk, untagged VLAN $H($up,native) stays" [list "interface $up" "switchport trunk native vlan $H($up,native)" "switchport mode trunk"]
        } else {
            set more [minus [concat $W(vlans)] [ids [lindex $H($up,vlan) 2]]]
            if {[llength $more]} { step uplink "$up also carries VLAN [ranges $more]" [list "interface $up" "switchport trunk allowed vlan add [ranges $more]"] }
        }
    }
    plan_routing
    plan_radius first
    if {![info exists W(kept)] && (![string equal $W(snoop) $H(snoop)] || (![string equal $W(snoop) ""] && $H(option82)))} {
        if {![string equal $H(snoop) ""]} { step switch "DHCP snooping" {{no ip dhcp snooping} {no ip dhcp snooping vlan 1-4094}} }
        if {![string equal $W(snoop) ""]} {
            foreach p $UPLINK { step $p "trusted for DHCP" [list "interface $p" "ip dhcp snooping trust"] }
            set snoop {{no ip dhcp snooping information option}}
            foreach r [split $W(snoop) ,] { lappend snoop "ip dhcp snooping vlan $r" }
            lappend snoop "ip dhcp snooping"
        }
    }
    foreach p $W(ports) {
        if {![info exists H($p,vlan)]} { if {[string match Po* $p]} { have_port $p {} } else continue }
        if {$H($p,routed)} { continue }
        set out {}; set what {}
        set front {}
        foreach k {lag description voice vlan portfast bpdufilter bpduguard isolated storm poe speed flow med limit keepalive secure dot1x acl shutdown} {
            if {![info exists W($p,$k)]} continue
            set v $W($p,$k); set h $H($p,$k)
            if {[string equal $k acl] && ![string equal $h ""] && ![string match unifi-* $h]} {
                if {![string equal $v ""]} { lappend HOLD "$p has an access list of its own ($h); UniFi's rules are not on it" }
                continue
            }
            # portfast is spelled differently on a trunk, so a port that changes between the two needs it again
            set again [expr {[string equal $k portfast] && $v && !([string equal $SET(apply) auto] && [info exists W($p,vlan)] && [alike $W($p,vlan) [vlan_of $p]]) && [info exists W($p,vlan)] && ![string equal [lindex $W($p,vlan) 0] [lindex $H($p,vlan) 0]]}]
            if {[string equal $v $h] && !$again} continue
            # taken over from the switch and spelled differently in UniFi: it stays as it was typed
            if {[string equal $SET(apply) auto] && [same? $p $k]} continue
            lappend what $k
            switch -exact -- $k {
                lag { if {![string equal $h ""]} { lappend out "no channel-group" } }
                description { lappend out [expr {[string equal $v ""] ? "no description" : "description $v"}] }
                voice { lappend out [expr {[string equal $v ""] ? "no switchport voice vlan" : "switchport voice vlan $v"}] }
                vlan { if {[string equal [lindex $v 0] access]} {
                        lappend out "switchport mode access" "switchport nonegotiate" "switchport access vlan [lindex $v 1]" "no switchport trunk native vlan" "no switchport trunk allowed vlan"
                    } else {
                        lappend out "switchport mode trunk" "switchport nonegotiate" "no switchport access vlan" "switchport trunk native vlan [lindex $v 1]"
                        set out [concat $out [allowed [lindex $v 2]]]
                    } }
                portfast { if {!$v || $again} { lappend out "no spanning-tree portfast" }
                    if {$v} { lappend out "spanning-tree portfast[expr {[info exists W($p,vlan)] && [string match trunk* $W($p,vlan)] ? " trunk" : ""}]" } }
                bpdufilter - bpduguard { lappend out [expr {$v ? "spanning-tree $k enable" : "no spanning-tree $k"}] }
                isolated { lappend out [expr {$v ? "switchport protected" : "no switchport protected"}] }
                storm { foreach kind {broadcast multicast} { if {[lsearch $h $kind] >= 0 && [lsearch $v $kind] < 0} { lappend out "no storm-control $kind level" } }
                    foreach {kind unit n} $v { lappend out "storm-control $kind level [expr {[string equal $unit pps] ? "pps " : ""}]$n" } }
                poe { lappend out "power inline $v" }
                speed { if {[string equal $v "auto auto"]} { lappend out "no duplex" "no speed" } else {
                        lappend out "speed [lindex $v 0]" [expr {[string equal [lindex $v 1] auto] ? "no duplex" : "duplex [lindex $v 1]"}] } }
                flow { lappend out [expr {[string equal $v off] ? "flowcontrol receive off" : "flowcontrol receive $v"}] }
                med { foreach t {network-policy location inventory-management} { lappend out "[expr {$v ? "" : "no "}]lldp med-tlv-select $t" } }
                limit { lappend out [expr {[string equal $v ""] ? "no srr-queue bandwidth limit" : "srr-queue bandwidth limit $v"}] }
                acl { lappend out [expr {[string equal $v ""] ? "no ip access-group $h in" : "ip access-group $v in"}] }
                secure {
                    if {$H($p,secured)} { lappend front "no switchport port-security" }
                    foreach m $H($p,macs) { lappend front "no switchport port-security mac-address $m" }
                    if {[llength $v]} {
                        lappend out "switchport port-security maximum [llength $v]" "switchport port-security violation restrict"
                        foreach m $v { lappend out "switchport port-security mac-address $m" }
                        lappend out "switchport port-security"
                    } else { lappend out "no switchport port-security maximum" "no switchport port-security violation" }
                }
                dot1x {
                    foreach l $h { if {[lsearch -exact $v $l] < 0} { regsub {(port-control|host-mode|reauthenticate|inactivity|fail|no-response|pae) .*$} $l {\1} f; lappend front "no $f" } }
                    foreach l $v { if {[lsearch -exact $h $l] < 0} { lappend out $l } }
                }
                keepalive { lappend out [expr {$v ? "keepalive 10" : "no keepalive"}] }
                shutdown { lappend out [expr {$v ? "shutdown" : "no shutdown"}] }
            }
        }
        if {[info exists W($p,lag)] && ![string equal $W($p,lag) ""] && ![string equal $W($p,lag) $H($p,lag)]} { lappend out "channel-group $W($p,lag) mode active" }
        if {[llength $out] || [llength $front]} { step $p [join $what ", "] [concat [list "interface $p"] $front $out] }
    }
    if {[info exists snoop]} { step switch "DHCP snooping" $snoop }
    foreach g [minus $ST(channels) $W(channels)] { if {[lsearch $H(channels) $g] >= 0} { step switch aggregation [list "no interface Port-channel$g"] } }
    foreach v [minus $W(quiet) $H(quiet)] { step switch "IGMP snooping" [list "no ip igmp snooping vlan $v"] }
    foreach v $H(quiet) { if {[lsearch $W(vlans) $v] >= 0 && [lsearch $W(quiet) $v] < 0} { step switch "IGMP snooping" [list "ip igmp snooping vlan $v"] } }
    if {[info exists W(mirror)]} {
        set n 1
        if {![info exists H(s1,source)] || ![info exists H(s1,destination)] || ![string equal [list $H(s1,source) $H(s1,destination)] $W(mirror)]} {
            if {[lsearch $H(sessions) 1] >= 0} { step switch mirror {{no monitor session 1}} }
            step switch mirror [list "monitor session 1 source interface [lindex $W(mirror) 0] both" "monitor session 1 destination interface [lindex $W(mirror) 1]"]
        }
    }
    foreach d $ST(drops) { if {[lsearch -exact $H(drops) $d] >= 0 && [lsearch -exact $W(drops) $d] < 0} { step switch "unblock client" [list "no mac address-table static [lindex $d 0] vlan [lindex $d 1] drop"] } }
    foreach d [minus $W(drops) $H(drops)] { step switch "block client" [list "mac address-table static [lindex $d 0] vlan [lindex $d 1] drop"] }
    plan_radius last
    plan_querier
    foreach n $H(acls) { if {![string equal $n $W(acl)]} { step switch "old rules" [list "no ip access-list extended $n"] } }
    foreach v [minus $ST(vlans) [concat $W(vlans) $odd 1]] { if {[lsearch $H(vlans) $v] >= 0} { step switch "remove VLAN $v" [list "no vlan $v"] } }
    return $S
}

# Remembered before typing, so that a push that breaks off is still known as the agent's own work.
proc own {} {
    global ST W H
    foreach {k new there} [list vlans $W(vlans) $H(vlans) channels $W(channels) $H(channels) sessions [expr {[info exists W(mirror)] ? 1 : ""}] $H(sessions) drops $W(drops) $H(drops)] {
        set keep {}
        foreach x $ST($k) { if {[lsearch -exact $there $x] >= 0 || [lsearch -exact $new $x] >= 0} { lappend keep $x } }
        foreach x [minus $new $there] { if {[lsearch -exact $keep $x] < 0} { lappend keep $x } }
        set ST($k) $keep
    }
}
# Changes the switch's routes. When the controller cannot be reached afterwards, the same lines are taken back in reverse.
proc route_step {lines} {
    global ST
    foreach l $lines { if {[string equal $l "ip routing"]} { set ST(routing) 1 } }
    save_state
    foreach l $lines { type [list $l] }
    for {set i 0; set ok 0} {$i < 9 && !$ok} {incr i} { after 5000; set ok [reachable] }
    if {$ok} { set ST(noroute) ""; foreach l $lines { if {[string equal $l "no ip routing"]} { set ST(routing) 0 } }; save_state; return }
    log "the controller is gone after changing the routes: changing them back"
    set undo {}
    foreach l $lines { set undo [concat [list [expr {[string match "no *" $l] ? [string range $l 3 end] : "no $l"}]] $undo] }
    foreach l $undo { type [list $l] }
    foreach l $lines { if {[string equal $l "ip routing"]} { set ST(routing) 0 } }
    set ST(noroute) [sum $lines]; save_state
}
proc reachable {} {
    regexp {^http://([^:/]+):([0-9]+)} [inform_url] x h p
    if {[catch {socket $h $p} s]} { return 0 }
    catch {close $s}
    return 1
}
proc push {{once 0}} {
    global HOLD SAID
    set HOLD {}
    set more [push_all $once]
    if {[llength $HOLD] && ![string equal $SAID $HOLD]} { foreach n $HOLD { log "waiting: $n" } }
    set SAID $HOLD
    return $more
}
# `apply auto`: is it time?
proc compare {} {
    global ST DIFF UPLINK
    set was $DIFF
    if {![llength $UPLINK]} { set DIFF "the uplink port is not known; choose it with: unifi uplink" } elseif {[catch {want; have; set d [differ]} e]} { set DIFF $e } elseif {[llength $d]} {
        set n {}; foreach x $d { lappend n "[lindex $x 0] ([join [lindex $x 1] {, }])" }
        set DIFF "UniFi's settings are not those of the switch yet: [join $n {; }]"
    } else {
        if {[catch {backup} b]} { set DIFF "no backup: $b"; if {![string equal $was $DIFF]} { log $DIFF }; return 0 }
        set DIFF ""; set ST(same) 1; save_state
        log "UniFi has the settings of this switch now and configures it from here on. Backup: $b"
        return 1
    }
    if {![string equal $was $DIFF]} { log $DIFF }
    return 0
}
# With once, it types the changes and leaves the check to the next time; then it gives 1.
proc push_all {once} {
    global SET ST UPLINK LEFT H NOUP HOLD
    set LEFT ""
    if {[string equal $SET(apply) auto] && !$ST(same)} { if {![compare]} { return 0 } }
    if {![applying]} { return 0 }
    if {![llength $UPLINK]} { set LEFT "the uplink port is not known; choose it with: unifi uplink"; return 0 }
    foreach try {1 2 3} {
        if {[catch {want; have; set steps [plan]} e]} { set LEFT $e; return 0 }
        set todo {}
        foreach s $steps { if {!([string equal [lindex $s 0] uplink] && [info exists NOUP])} { lappend todo $s } }
        set steps $todo
        if {![llength $steps]} { set LEFT [join $HOLD "; "]; if {[info exists NOUP]} { set LEFT "the uplink could not become a trunk; $LEFT" }; return 0 }
        if {$try == 3} break
        own; save_state
        set names {}
        foreach s $steps { if {[port? [lindex $s 0]]} { lappend names [lindex $s 0] } else { log "[lindex $s 0]: [lindex $s 1]" } }
        if {[llength $names]} { log "setting [llength $names] ports: [join $names]" }
        foreach s $steps {
            foreach {where what lines} $s break
            if {[string equal $where uplink]} {
                set up [lindex $UPLINK end]; set mode $H($up,mode); set spec $H($up,vlan)
                type $lines
                for {set i 0; set ok 0} {$i < 9 && !$ok} {incr i} { after 5000; set ok [reachable] }
                if {!$ok} {
                    log "the controller is gone after changing $up: changing it back"
                    if {[string equal $mode trunk]} { type [concat [list "interface $up"] [allowed [lindex $spec 2]]]
                    } else { type [list "interface $up" [expr {[string match dynamic* $mode] ? "no switchport mode" : "switchport mode $mode"}] "no switchport trunk native vlan"] }
                    set NOUP 1
                }
            } elseif {[string equal $where routing]} { route_step $lines
            } elseif {$try == 1} { type $lines } else {
                # one by one the second time, with IOS 15.2's other spelling, so that one refused line spoils nothing else
                set head [lindex $lines 0]
                if {![string match "interface *" $head]} { type $lines; continue }
                foreach l [lrange $lines 1 end] {
                    type [list $head $l]
                    if {[regexp {^spanning-tree portfast( trunk)?$} $l x t]} { type [list $head "spanning-tree portfast edge$t"] }
                }
            }
        }
        if {$once} { return 1 }
    }
    foreach s $steps { append LEFT "[lindex $s 0]: [lindex $s 1]; " }
    log "not applied: $LEFT"
    append LEFT [join $HOLD "; "]
    return 0
}

# --- UniFi -------------------------------------------------------------------------------------------------------------
proc inform_url {} { global ST SET; return [expr {[string equal $ST(url) ""] ? $SET(inform) : $ST(url)}] }
# As which of Ubiquiti's models UniFi sees it: with as many ports and slots, and PoE only when the switch has it. An adopted switch
# stays what it was adopted as (a switch from before 2.6 has no "shown": then there were only two).
proc model {} {
    global SW ST
    set all {US48PRO {USW-Pro-48-PoE 60263} US48PRO2 {USW-Pro-48 60264} US24PRO {USW-Pro-24-PoE 60214} US24PRO2 {USW-Pro-24 60215}
        USPH24P {USW-Pro-HD-24-PoE 60786} USPH24 {USW-Pro-HD-24 60787} USPM16P {USW-Pro-Max-16-PoE 60784} USPM16 {USW-Pro-Max-16 60785} USLP8P {USW-Pro-8-PoE 60762}}
    set poe [regexp -- {^WS-C?[0-9]+[A-Z]*[-+](SM-)?[A-Z]?[0-9]+[A-SU-Z]} $SW(model)]; set n [llength $SW(ports)]
    if {$SW(copper) > 24} { set k [expr {$poe ? "US48PRO" : "US48PRO2"}]
    } elseif {$SW(copper) > 16} { set k [expr {$SW(slots) <= 2 ? ($poe ? "US24PRO" : "US24PRO2") : ($poe ? "USPH24P" : "USPH24")}]
    } else { set k [expr {$n <= 10 ? "USLP8P" : $poe ? "USPM16P" : "USPM16"}] }
    if {$ST(adopted)} { set k [expr {[string length $ST(shown)] ? $ST(shown) : $SW(copper) == 48 ? "US48PRO" : "USPH24P"}] }
    foreach {code more} $all { if {[string equal $code $k]} { return [concat $code $more] } }
}

# The clients go along only now and then (full): UniFi remembers them, and they are a good part of a report. The same for the
# broadcast and multicast counters, which nearly nobody looks at.
proc payload {{full 1}} {
    global ST SW IF MACS POE STP ERR CH LLDP HW LAST UPLINK FIRMWARE LEFT START LEARNED IPS W AUTHED LOCATE SET VERSION TAKEN DIFF
    set now [clock seconds]; set rows {}; set nr 0
    foreach g [array names CH] { set lead($g) ""; foreach m $CH($g) { set chan([lindex $m 0]) $g; if {[string equal $lead($g) ""]} { set lead($g) [lindex $m 0] } } }
    foreach p $SW(ports) {
        incr nr
        if {![info exists IF($p,up)]} { continue }
        regexp {^(.*/)([0-9]+)$} $p x slot last
        set up $IF($p,up); set cage [cage $p]; set ten [string match Te* $p]
        set r "\"port_idx\":\001$nr,\"name\":\"$slot\001$last\",\001\"enable\":[jb $IF($p,enable)],\"up\":[jb $up],\"media\":\"[expr {$ten ? "SFP+" : $cage ? "SFP" : [string match Fa* $p] ? "FE" : "GE"}]\",\"speed\":$IF($p,speed),\"full_duplex\":[jb $IF($p,full)],\"speed_caps\":[expr {$ten ? 1048928 : [string match Fa* $p] ? 1048591 : 1048623}],\"autoneg\":[jb [expr {!$cage}]],\"is_uplink\":[jb [expr {[string equal $p [lindex $UPLINK 0]]}]]"
        foreach {k n} [expr {$full ? {rxb rx_bytes txb tx_bytes rxp rx_packets txp tx_packets rxe rx_errors txe tx_errors rxd rx_dropped txd tx_dropped rxbc rx_broadcast txbc tx_broadcast rxmc rx_multicast txmc tx_multicast}
            : {rxb rx_bytes txb tx_bytes rxp rx_packets txp tx_packets rxe rx_errors txe tx_errors rxd rx_dropped txd tx_dropped}}] {
            if {$up || ![string equal $IF($p,$k) 0]} { append r ",\"$n\":\001$IF($p,$k)" }
        }
        if {[info exists LAST($p)] && $now > [lindex $LAST($p) 0]} {
            set d [expr {$now - [lindex $LAST($p) 0]}]
            set a [expr {[less $IF($p,rxb) [lindex $LAST($p) 1]] / double($d)}]; set b [expr {[less $IF($p,txb) [lindex $LAST($p) 2]] / double($d)}]
            append r [format ",\"rx_bytes-r\":\001%.0f,\"tx_bytes-r\":\001%.0f,\"bytes-r\":\001%.0f" $a $b [expr {$a + $b}]]
        }
        append r "\001"
        set LAST($p) [list $now $IF($p,rxb) $IF($p,txb)]
        if {$up} {
            set t {forwarding designated 0 0}
            if {[info exists STP($p)]} { set t $STP($p) } elseif {[info exists chan($p)] && [info exists STP(Po$chan($p))]} { set t $STP(Po$chan($p)) }
            append r ",\"stp_state\":\"[lindex $t 0]\",\"stp_role\":\"[lindex $t 1]\",\"stp_pathcost\":[lindex $t 2],\"stp_edge_port\":[jb [lindex $t 3]]"
        } else { append r ",\"stp_state\":\"disabled\"" }
        append r "\001"
        set found {}
        if {[info exists MACS($p)]} { set found $MACS($p) }
        if {[info exists chan($p)]} {
            set g $chan($p); set at [lsearch -glob $CH($g) "$p *"]
            append r ",\"lag_member\":true,\"lag_idx\":$g"
            if {[string equal $lead($g) $p]} {
                append r ",\"aggregate_num_ports\":[llength $CH($g)]"
                if {[info exists MACS(Po$g)]} { set found [concat $found $MACS(Po$g)] }
            } else { append r ",\"aggregated_by\":$SW(idx,$lead($g))" }
        }
        set t {}
        foreach e [lrange $found 0 199] {
            set id "$p,[lindex $e 0]"
            if {![info exists LEARNED($id)]} { set LEARNED($id) $now }
            lappend t "{\"mac\":\001\"[lindex $e 0]\",\"vlan\":[lindex $e 1],\"age\":0,\"static\":false,\"uptime\":\001[expr {$now - $LEARNED($id)}][expr {[info exists IPS([lindex $e 0],[lindex $e 1])] ? ",\"ip\":\"$IPS([lindex $e 0],[lindex $e 1])\"" : ""}]}"
        }
        if {$full && [llength $t]} { append r ",\"mac_table\":\[[join $t ,]\],\"mac_table_count\":[llength $found]" }
        if {[info exists POE($p)]} {
            foreach {a on w c} $POE($p) break
            append r ",\"port_poe\":true,\"poe_caps\":3,\"poe_enable\":[jb $on],\"poe_good\":[jb $on],\"poe_mode\":\"[expr {[regexp {off|never} $a] ? "off" : "auto"}]\""
            if {$on} { append r ",\"poe_power\":\"[format %.2f $w]\",\"poe_class\":\"[expr {[regexp {^[0-9]$} $c] ? "Class $c" : "Unknown"}]\"" }
        } else { append r ",\"port_poe\":false" }
        if {[info exists W($p,control)] && [string equal $W(dot1x) on]} {
            append r ",\"dot1x_mode\":\"[lindex {force_auth force_unauth auto mac_based} [lsearch {force_authorized force_unauthorized auto mac_based} [expr {[string equal $W($p,control) multi_host] ? "auto" : $W($p,control)}]]]\",\"dot1x_status\":\"[expr {[string equal $W($p,control) force_authorized] || [info exists AUTHED($p)] ? "authorized" : "unauthorized"}]\""
        }
        if {[info exists ERR($p)]} { append r ",\"error_disabled\":true,\"error_disabled_reason\":[expr {[string match loop* $ERR($p)] ? 1 : 2}]" }
        lappend rows "{$r}"
    }
    set near {}
    foreach n $LLDP { if {[info exists SW(idx,[lindex $n 0])]} { set i $SW(idx,[lindex $n 0])
        lappend near "{\"chassis_id\":\"[string toupper [lindex $n 1]]\",\"is_wired\":true,\"local_port_idx\":$i,\"local_port_name\":\"Port $i\",\"port_id\":[js [lindex $n 2]]}" } }
    foreach {code name sys} [model] break
    regsub -all : $SW(mac) "" serial
    scan [string range $serial 10 11] %x tail
    # inform_min_interval: a report every minute or so is all this processor can do. UniFi expects one every 20 seconds unless told,
    # and shows the switch as offline when two are missing.
    # Until it is adopted, not the switch's own address, on purpose: with that one, UniFi would adopt by SSH and meet IOS's login there.
    set ip 192.0.2.[expr {$tail % 254 + 1}]
    if {$ST(adopted) && [ip? $SW(ip)]} { set ip $SW(ip) }
    set up [expr {$SW(up) + $now - $START}]
    set b "\"mac\":\"$SW(mac)\",\"serial\":\"[string toupper $serial]\",\"model\":\"$code\",\"model_display\":\"$name\",\"sysid\":$sys,\"version\":\"$FIRMWARE\",\"required_version\":\"[expr {[string length [offered]] ? "4.3.22" : "99.99.99"}]\",\"manufacturer_id\":61,\"board_rev\":20"
    append b ",\"hostname\":[js $SW(host)],\"ip\":\"$ip\",\"netmask\":\"255.255.255.0\",\"inform_url\":[js [inform_url]],\"default\":[jb [expr {!$ST(adopted)}]],\"state\":[expr {$ST(adopted) ? 2 : 1}]"
    append b ",\"cfgversion\":[js $ST(cfgversion)],\"uptime\":$up,\"time\":$now,\"inform_min_interval\":90,\"uplink\":\"eth0\",\"internet\":true,\"has_fan\":[jb [expr {$HW(fans) > 0}]],\"has_temperature\":[jb [expr {![string equal $HW(temp) ""]}]],\"overheating\":[jb $HW(hot)]"
    if {![string equal $HW(temp) ""]} { append b ",\"general_temperature\":$HW(temp)" }
    append b ",\"total_max_power\":[format %.0f $POE(budget)],\"poe_power_used\":\"[format %.2f $POE(used)]\""
    append b ",\"locating\":[jb $LOCATE]"
    if {![string equal $SW(rtmac) ""]} { append b ",\"ethernet_table\":\[{\"name\":\"eth0\",\"mac\":\"$SW(mac)\",\"num_port\":[llength $rows]},{\"name\":\"rt0\",\"mac\":\"$SW(rtmac)\"}\]" }
    append b ",\"if_table\":\[{\"name\":\"eth0\",\"mac\":\"$SW(mac)\",\"ip\":\"$ip\",\"netmask\":\"255.255.255.0\",\"up\":true,\"full_duplex\":true,\"speed\":1000,\"num_port\":[llength $rows]}\]"
    # UniFi drops what it does not know, but not in here; unifi-import.js reads it
    set mine "\"ios_import\":{\"agent\":\"$VERSION\",\"state\":\"[expr {[applying] ? "on" : $SET(apply)}]\",\"left\":[js [string range $DIFF 0 1500]][expr {[string length $TAKEN] && ![applying] ? ",$TAKEN" : ""}]}"
    append b ",\"sys_stats\":{$mine,\"mem_total\":$HW(memt),\"mem_used\":$HW(memu),\"mem_buffer\":0},\"system-stats\":{\"cpu\":\"$HW(cpu)\",\"uptime\":\"$up\",\"mem\":\"[format %.1f [expr {$HW(memt) ? 100.0 * $HW(memu) / $HW(memt) : 0.0}]]\"}"
    # what UniFi may offer: routing 1 (once the switch is ready for it), 802.1X 2, isolation 4, storm control 8, voice VLAN 16, egress limit 32,
    # STP 64, DHCP snooping 128, IGMP snooping 256, MAC filter 512, LACP 8192, jumbo 524288, re-enable port 1048576, IGMP querier 67108864
    append b ",\"switch_caps\":{\"feature_caps\":[expr {2 | 4 | 8 | 16 | 32 | 64 | 256 | 512 | 8192 | 524288 | 1048576 | 67108864 | $SW(l3) | ([llength $UPLINK] ? 128 : 0)}],\"feature_caps2\":0,\"stp_caps\":3,\"storm_control_caps\":1,\"vlan_caps\":6,\"igmp_snoop_caps\":0,\"max_l3_intf\":[expr {$SW(l3) ? 16 : 0}],\"max_static_routes\":[expr {$SW(l3) ? 14 : 0}],\"max_reserved_routes\":0,\"max_global_acls\":32,\"max_custom_ip_acls\":128,\"max_custom_mac_acls\":0,\"max_mirror_sessions\":1,\"max_aggregate_sessions\":24}"
    if {![string equal $LEFT ""]} { append b ",\"commit_errors\":[js [string range $LEFT 0 400]]" }
    return "{$b,\"lldp_table\":\[[join $near ,]\],\"port_table\":\[[join $rows ",\001"]\]}"
}

# A nonce must never repeat under one key. The clock of a switch without NTP starts over at every boot, so the
# traffic counters go in as well, and the key itself makes the 16 bytes out of them.
proc nonce {} {
    global gcm IF NONCE
    incr NONCE
    set sum 0.0
    foreach k [array names IF *b] { if {[regexp {^[0-9]+$} $IF($k)]} { set sum [expr {$sum + double("$IF($k).0")}] } }
    set sum [expr {int($sum - double(int($sum / 2147483647.0)) * 2147483647.0)}]
    return [binary format I4 [aes_block $gcm(w) [clock seconds] [clock clicks] $NONCE [expr {$sum ^ int(rand() * 2147483647)}]]]
}
proc post {url data} {
    if {![regexp {^http://([^:/]+)(?::([0-9]+))?(/.*)?$} $url x host port path]} { error "only http:// addresses work: $url" }
    if {[string equal $port ""]} { set port 8080 }
    if {[string equal $path ""]} { set path /inform }
    set s [socket $host $port]
    if {[catch {
        fconfigure $s -translation binary -buffering full
        puts -nonewline $s "POST $path HTTP/1.0\r\nHost: $host:$port\r\nContent-Type: application/x-binary\r\nContent-Length: [string length $data]\r\nConnection: close\r\n\r\n"
        puts -nonewline $s $data
        flush $s
        set got ""
        while {![eof $s]} {
            append got [read $s 4096]
            # do not wait for the other side to hang up once everything is here
            set end [string first "\r\n\r\n" $got]
            if {$end >= 0 && [regexp -nocase {\ncontent-length:[ ]*([0-9]+)} [string range $got 0 $end] x n] && [string length $got] >= $end + 4 + $n} break
        }
    } e]} { catch {close $s}; error $e }
    catch {close $s}
    set end [string first "\r\n\r\n" $got]
    if {$end < 0 || ![regexp {^HTTP/[0-9.]+ ([0-9]+)} $got x status]} { error "no proper answer" }
    return [list $status [string range $got [expr {$end + 4}] end]]
}
proc contact {text} { global CONTACT TALK; if {![string equal $text $CONTACT]} { set CONTACT $text; log $text; set TALK [string range $text 0 200]; tell_page } }

# The seconds until the next report, 3 or less when UniFi waits for one.
proc inform {{full 1}} {
    global ST SW DEFKEY BAD HEARD
    if {!$ST(adopted) && [llength $ST(found)] > 1} { set ST(found) [concat [lrange $ST(found) 1 end] [lrange $ST(found) 0 0]]; set ST(url) [lindex $ST(found) 0] }
    gcm_key $ST(key)
    set text [snappy [payload $full]]; set iv [nonce]
    regsub -all : $SW(mac) "" m
    set head "TNBU[binary format IH12S 0 $m 13]$iv[binary format II 1 [expr {[string length $text] + 16}]]"
    if {[catch {post [inform_url] "$head[gcm_seal $ST(key) $iv $head $text]"} r]} { contact "no answer from [inform_url]: $r"; return 15 }
    foreach {status raw} $r break
    if {$status == 404 && !$ST(adopted)} { contact "waiting: press Adopt in UniFi"; return [expr {[llength $ST(found)] > 1 ? 5 : 10}] }
    if {$status != 200 || [string length $raw] < 57} {
        if {$status == 400 && $ST(adopted)} { incr BAD }
        contact [expr {$BAD >= 5 ? "the controller does not know this switch any more; if you removed it in UniFi, type: unifi forget" : "the controller answered HTTP $status"}]
        return 10
    }
    set BAD 0
    if {[catch {
        binary scan $raw a4IH12Sa16II magic v hw flags riv x size
        if {![string equal $magic TNBU] || ![string equal $hw $m]} { error "not an answer for this switch" }
        if {($flags & 15) != 9} { error "answer in a form this agent does not know (flags $flags)" }
        json_read [read_answer [gcm_check $ST(key) $riv [string range $raw 0 39] [string range $raw 40 [expr {39 + $size}]]]] R
        if {![info exists R(_type)]} { error "answer without a type" }
    } e]} { contact "answer not readable: $e"; return 10 }
    contact [expr {$ST(adopted) ? "connected" : "being adopted"}]; set HEARD [clock seconds]
    if {[string equal $R(_type) noop]} { return 4 }
    # an old answer played back by someone on the network has an old time in it
    if {$ST(adopted) && [info exists R(server_time_in_utc)] && [regexp {^[0-9]+$} $R(server_time_in_utc)]} {
        if {double("$R(server_time_in_utc).0") <= double("$ST(last).0")} { log "an old answer was ignored"; return 10 }
        set ST(last) $R(server_time_in_utc)
    }
    switch -exact -- $R(_type) {
        setparam { return [setparam R] }
        setdefault { log "UniFi removed this switch; its settings stay as they are"; forget; return 5 }
        cmd { command R; return 1 }
        reboot { global SET
            if {[string equal $SET(restart) on]} { reload "UniFi" } else { log "restart from UniFi ignored (allow it with: unifi restart on)" } }
        upgrade {
            # UniFi names a firmware of its own; what comes is the newest version of this agent
            log "update asked for in UniFi"
            if {[catch {alone update_install} e]} { log "no update: $e" } elseif {[replaced]} { return 0 }
            return 2
        }
    }
    return 10
}
proc reload {who} {
    log "restart, asked by $who"
    if {[info exists ::KRON]} {
        # without EEM: `reload` asks whether to save, when something was changed, and then whether it is sure
        foreach say {"no\n\n" "\n"} { catch {typeahead $say}; catch {exec "reload"}; after 5000 }
        return
    }
    type {{event manager applet unifi-reload} {event none} {action 1.0 reload}}
    show? "event manager run unifi-reload"
}
proc forget {} { global ST; foreach {k v} [list url [expr {[auto?] ? $ST(url) : ""}] found $ST(found) vlans $ST(vlans) channels $ST(channels) sessions $ST(sessions) drops $ST(drops) routing $ST(routing) retry $ST(retry) nr $ST(nr) reset $ST(reset) auto $ST(auto)] { set keep($k) $v }; fresh; array set ST [array get keep]; save_state }

# Turning PoE or a port on or off is what someone stands waiting for. But UniFi sends all settings of all ports every time,
# some 20 KB, and it takes the switch most of twenty seconds to decrypt that and seconds more to read its own configuration.
# So such a change is made as soon as it comes by. push does the rest, and checks these.
proc flip {idx key value} {
    global SW POE UPLINK OLD FLIPPED
    set p [lindex $SW(ports) [expr {$idx - 1}]]
    if {![port? $p] || [lsearch -exact $UPLINK $p] >= 0 || ([string equal $key poe] && ![info exists POE($p)])} return
    # the ports of a group are left to push
    if {![info exists OLD($idx,opmode)] || ![string equal $OLD($idx,opmode) switch]} return
    set off [expr {[string equal $key poe] ? "shutdown" : "disabled"}]
    set was [expr {[info exists OLD($idx,$key)] && [string equal $OLD($idx,$key) $off]}]
    if {[info exists FLIPPED($idx,$key)]} { set was $FLIPPED($idx,$key) }
    set now [string equal $value $off]
    if {$was == $now} return
    set FLIPPED($idx,$key) $now
    set do [expr {[string equal $key poe] ? ($now ? "power inline never" : "power inline auto") : ($now ? "shutdown" : "no shutdown")}]
    log "$p: $do"; type [list "interface $p" $do]
}
proc old_settings {} {
    global ST OLD FLIPPED
    catch {unset OLD}; catch {unset FLIPPED}
    foreach l [split $ST(cfg) "\n"] { if {[regexp {^switch\.port\.([0-9]+)\.(poe|status|opmode)=(.*)$} $l x i k v]} { set OLD($i,$k) $v } }
}
# Gives 1 when nothing else has changed. A line that is gone means: on.
proc at_once {new} {
    global SW ST OLD
    if {![applying]} { return 0 }
    if {![info exists OLD]} { old_settings }
    set d {}; set c {}
    foreach l [split $new "\n"] { if {[regexp {^switch\.port\.([0-9]+)\.(poe|status)=(.*)$} $l x i k v]} { set b($i,$k) $v } else { lappend d $l } }
    foreach l [split $ST(cfg) "\n"] { if {![regexp {^switch\.port\.[0-9]+\.(poe|status)=} $l]} { lappend c $l } }
    set i 0
    foreach p $SW(ports) { incr i; foreach k {poe status} { flip $i $k [expr {[info exists b($i,$k)] ? $b($i,$k) : ""}] } }
    return [string equal [lsort $c] [lsort $d]]
}
# The text of an answer. A long one from the present controller is used while it is being opened, if it is not an old one
# that someone plays back: its time stands at the end.
proc read_answer {open} {
    global ST OLD
    catch {unset OLD}
    set n [expr {([lindex $open 2] + 15) / 16}]
    if {$n < 250} { return [gcm_part $open 0 $n] }
    old_settings
    set text [gcm_part $open 0 32]; set tail [gcm_part $open [expr {$n - 40}] $n]
    if {![applying] || [string equal $ST(cfg) ""] || ![regexp {^\{"_type" *: *"setparam"} $text] || ![regexp {"server_time_in_utc" *: *"?([0-9]+)"?} $tail x t]
        || double("$t.0") <= double("$ST(last).0")} { return $text[gcm_part $open 32 [expr {$n - 40}]]$tail }
    set rest $text
    for {set i 32} {$i < $n - 40} {incr i 80} {
        set part [gcm_part $open $i [expr {$i + 80 < $n - 40 ? $i + 80 : $n - 40}]]
        append text $part; append rest $part
        while {[set at [string first "\\n" $rest]] >= 0} {
            if {[regexp {^switch\.port\.([0-9]+)\.(poe|status)=([a-z]+)$} [string range $rest 0 [expr {$at - 1}]] x p k v]} { flip $p $k $v }
            set rest [string range $rest [expr {$at + 2}] end]
        }
    }
    return $text$tail
}
proc setparam {name} {
    upvar $name R; global ST DEFKEY SET CHECK
    set quick 0; set m(cfgversion) ""
    if {[info exists R(mgmt_cfg)]} { foreach l [split $R(mgmt_cfg) "\n"] { if {[regexp {^([^=]+)=(.*)$} $l x k v]} { set m($k) $v } } }
    if {[info exists R(cfgversion)]} { set m(cfgversion) $R(cfgversion) }
    foreach k {mgmt.servers.1.url servers.1.url} { if {[info exists m($k)] && [regexp {^http://[0-9.]+(:[0-9]+)?/inform$} $m($k)]} { set ST(url) $m($k) } }
    if {[info exists m(authkey)] && [string equal $ST(key) $DEFKEY] && [regexp {^[0-9a-f]+$} $m(authkey)] && [string length $m(authkey)] == 32} {
        set ST(shown) [lindex [model] 0]; set ST(key) $m(authkey); set ST(adopted) 1; set ST(cfgversion) ?; set ST(cfg) ""
        log "adopted[expr {[applying] ? "" : [string equal $SET(apply) auto] ? ". Its settings wait to be taken over in UniFi" : ". Nothing is changed on the switch until you type: unifi apply on"}]"
    }
    set push 0
    if {[info exists R(blocked_sta)]} {
        set b {}; foreach x [split $R(blocked_sta)] { if {![string equal [mac $x] ""]} { lappend b [mac $x] } }
        set b [lsort -unique $b]; if {![string equal $b $ST(blocked)]} { set ST(blocked) $b; set push 1 }
    }
    if {[info exists R(system_cfg)] && $ST(adopted)} {
        set keep {}         ;# accounts and keys for logins this agent does not have are not kept
        foreach l [split $R(system_cfg) "\n"] { if {[regexp {^(switch\.(vlan|port|stp|dhcp_snoop|jumboframes|routing_enabled|routing_interface|netconf|acl|dot1x|radius\.auth)|resolv\.host\.1\.name=)} $l]} { lappend keep $l } }
        if {![string equal $ST(cfg) ""]} { set quick [at_once [join $keep "\n"]] }
        set ST(cfg) [join $keep "\n"]; log "new settings from UniFi"; set ST(noroute) ""
        if {$quick} { set CHECK [expr {[clock seconds] + 60}] } else { set push 1 }
    }
    if {![string equal $m(cfgversion) ""]} { set ST(cfgversion) $m(cfgversion) }
    save_state
    # UniFi waits for a report: the check of what was typed comes after it
    if {$push} { if {[push 1]} { set CHECK 1 }; read_wanted }
    return 1
}
proc command {name} {
    upvar $name R; global SW SET POE UPLINK ST LOCATE
    set p ""; set c ""
    if {[info exists R(cmd)]} { set c $R(cmd) }
    foreach k {port_idx port} { if {[info exists R($k)] && [number $R($k) 1 [llength $SW(ports)]]} { set p [lindex $SW(ports) [expr {$R($k) - 1}]] } }
    if {[regexp {^(un)?block-sta$} $c] && [info exists R(mac)] && ![string equal [mac $R(mac)] ""]} {
        set ST(blocked) [minus $ST(blocked) [list [mac $R(mac)]]]
        if {[string equal $c block-sta]} { set ST(blocked) [lsort [concat $ST(blocked) [mac $R(mac)]]] }
        save_state; push
    } elseif {![string equal $p ""] && [lsearch {power-cycle port-recovery} $c] >= 0} {
        if {![applying] || [lsearch -exact $UPLINK $p] >= 0} { log "$c $p: not done (the uplink, or 'unifi apply' is off)"; return }
        log "$c $p"
        if {[string equal $c port-recovery]} { type [list "interface $p" shutdown "no shutdown"]; return }
        if {![info exists POE($p)] || [regexp {off|never} [lindex $POE($p) 0]]} { log "$p has no PoE to cycle"; return }
        type [list "interface $p" "power inline never"]; after 5000; type [list "interface $p" "power inline auto"]
    } elseif {[string equal $c clear-all-counters] || ([string equal $c clear-counters] && ![string equal $p ""])} {
        # "clear counters" asks for a confirmation; IOS's tclsh can type ahead
        log "reset statistics $p"
        if {[catch {typeahead "y"}]} { log "this IOS cannot answer its own question, so the statistics stay"; return }
        show? [string trim "clear counters $p"]
    } elseif {[regexp {^(un)?set-locate$} $c x off]} { locate [string equal $off ""]
    } else { log "command $c is not supported" }
}

# The blue light on the front. Which command IOS has for it differs per version, so they are tried in turn.
proc locate {on} {
    global LOCATE SW
    regexp {[0-9]+} [lindex $SW(ports) 0] m
    set w [expr {$on ? "on" : "off"}]
    foreach c [list "hw-module beacon switch $m $w" "hw-module beacon $w switch $m" "hw-module switch $m beacon $w"] {
        if {![catch {show $c}]} { set LOCATE $on; log "locate $w"; return }
    }
    log "locate: this IOS has no command for the light"
}

# --- without EEM -------------------------------------------------------------------------------------------------------
# Only the 2960-X has EEM. On the other ones kron starts the agent (KRON is then the name of this run), every two minutes and also
# while it runs. So it says in unifi2960x.on that it is at work, and leaves when that has another name.
proc relieved {} {
    global KRON BEAT FLASH
    if {![info exists KRON]} { return 0 }
    if {![string equal [lindex [read_file ${FLASH}unifi2960x.on] 0] $KRON]} { return 1 }
    set now [clock seconds]
    if {![info exists BEAT] || $now < $BEAT || $now - $BEAT >= 240} { set BEAT $now; write_file ${FLASH}unifi2960x.on "$KRON $now\n" }
    return 0
}
# Without EEM the page cannot start a script. It leaves its question as the name of an empty file: unifi-ask_<number>_<what>_<for what>_<how>
# An answer sets much of what the agent keeps between two reports: after one, the round begins anew.
proc questions {} {
    global KRON FLASH OUT ASKING
    # with EEM they come through the applet, and only the switches whose web server does not start one use this way
    if {![info exists KRON]} { set now [clock seconds]; if {[info exists ASKING] && $now - $ASKING < 10} { return 0 }; set ASKING $now }
    set n 0
    foreach l [split [show? "dir flash:"] "\n"] { if {[regexp {(unifi-ask_([0-9]+)_([a-z]+)_([^_\s]+)_([^_\s]+))\s*$} $l x f id what a b]} {
        if {[string first %Error [show? "delete /force flash:$f"]] >= 0} continue
        if {![info exists KRON]} { catch {exec "event manager run unifi-web $id $what $a $b"}; continue }
        incr n; if {[catch {web $id $what $a $b} e]} { log "a question of the page: $e" } } }
    return $n
}

# --- the start of the switch ----------------------------------------------------------------------------------------------
# The timer of EEM would start the agent only five minutes after a restart. This applet does it as soon as IOS says that it is
# up; and at any other moment when a message with the same word in it comes along, which is how the installer starts it.
proc boot_applet {} {
    global FLASH
    write_file ${FLASH}unifi2960x-boot.tcl "set BOOT 1\nsource flash:unifi2960x-run.tcl\n"
    type [list "event manager applet unifi2960x-boot" "event syslog pattern \"SYS-5-RESTART\" maxrun 900" "action 1.0 cli command \"enable\"" \
        "action 2.0 cli command \"terminal length 0\"" "action 3.0 cli command \"tclsh flash:unifi2960x-boot.tcl\""]
}
# A switch that got this version as an update does not have it yet.
proc boot_too {} {
    if {[info exists ::KRON]} return
    if {![regexp -line {^ip http path flash:/?\s*$} [show? "show running-config | include ip http path"]] && [string first "UniFied" [read_file ${::FLASH}home.html]] >= 0} { type {{ip http path flash:}} }
    set l [show? "show running-config | include event manager applet unifi2960x"]
    if {[string first "applet unifi2960x" $l] < 0 || [string first "unifi2960x-boot" $l] >= 0} return
    boot_applet; log "after a restart of the switch the agent now starts at once. To keep that: write memory"
}
# Then the ports, the addresses and the way to the controller come one after the other. A report before that takes long to fail.
proc wait_net {secs} {
    set began [clock seconds]; set up 0
    set ip [lindex [split [string range [inform_url] 7 end] :/] 0]
    while {[set now [clock seconds]] - $began < $secs} {
        if {[ip? $ip]} { if {[regexp {Success rate is [1-9]} [show? "ping $ip repeat 1 timeout 1"]]} return }
        if {[regexp {\s[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\s[^\n]*up\s+up} [show? "show ip interface brief"]]} {
            if {!$up} { set up $now }
            if {![ip? $ip] || $now - $up >= 30} return       ;# not every controller answers a ping
        }
        after 1000
    }
}

# --- the round ---------------------------------------------------------------------------------------------------------
proc start {} {
    global UPLINK LEFT CONTACT BAD NONCE LOCATE SW SAID TAKEN DIFF START HEARD ASKED
    if {![info exists START]} { set START [clock seconds] }
    set TAKEN ""; set DIFF ""; set UPLINK {}; set LEFT ""; set CONTACT ""; set BAD 0; set NONCE 0; set LOCATE 0; set SAID ""; set SW(rtmac) ""; set HEARD [clock seconds]; set ASKED 0
    expr {srand([clock seconds] % 100000 * 7 + 1)}
    load_set; load_state
    load_upd
    read_version; read_template; read_poe; read_macs; read_slow; find_uplink
}
# Waits, but not longer than until a port changes: a cable pulled out has to show in UniFi soon.
proc pause {secs} {
    global PORTS
    set end [expr {[clock seconds] + $secs}]
    while {[set left [expr {$end - [clock seconds]}]] > 0} {
        after [expr {$left > 2 ? 2000 : $left * 1000}]
        if {[questions]} { set ::AGAIN 1; return 1 }
        if {![string equal [show? "show interfaces status"] $PORTS]} { return 1 }
    }
    return 0
}
proc run {} {
    global SET ST ROUND START VERSION TAKEN MACS PORTS CHECK AGAIN
    global PROVEN BOOT; catch {unset PROVEN}
    set START [clock seconds]
    crypto_init
    # the timer counts from the start of the switch, so this first round is shorter: it ends before the next one begins
    if {[info exists BOOT]} { unset BOOT; set ROUND [expr {$ROUND * 4 / 5}]; load_set; load_state; wait_net 60 }
    start
    tell_page
    set slow $START; set first 1; set quick 0; set clients ""; set told 0; set macs $START; set hot 0; set CHECK 0
    while {[clock seconds] - $START < $ROUND} {
        set began [clock seconds]
        # an update took the place of this version: the loader starts it
        if {[replaced]} { set AGAIN 1; return }
        if {[relieved]} return
        set how [catch {
            load_set; load_upd
            # an older agent kept less of what UniFi sent: have it sent again
            if {![string equal $ST(ver) $VERSION]} { set ST(ver) $VERSION; set ST(cfgversion) ?; save_state; boot_too }
            if {$SET(retry) != $ST(retry)} { set ST(retry) $SET(retry); set ST(noroute) ""; save_state }
            if {$SET(auto) != $ST(auto)} { set ST(auto) $SET(auto); set ST(same) 0; set ST(cfg) ""; set ST(cfgversion) ?; save_state }
            if {$SET(reset) != $ST(reset)} { set ST(reset) $SET(reset); forget; set ST(url) ""; set ST(found) ""; save_state }
            if {$first == 1 || [string equal [inform_url] ""]} { if {![settle]} { return }; set began [clock seconds] }
            set PORTS [show? "show interfaces status"]
            read_ports
            if {$first != 1} { read_poe [expr {$began - $macs >= 20}] }
            if {$began - $macs >= 20} { read_macs; set macs $began }
            if {$began - $slow >= 60} { read_slow; read_wanted; find_uplink; set slow $began }
            # puts back what was changed by hand. While UniFi still takes over, its script needs the outcome in the first report;
            # after that the report goes first, because someone may be waiting
            if {$ST(adopted) && ![string equal $ST(cfg) ""] && ($first == 2 || ($first && ![applying]) || ($CHECK && $began >= $CHECK))} { set CHECK 0; push; read_wanted }
            if {$first && ![applying]} { if {[catch {have; set TAKEN [take]} e]} { log "the settings of the switch are not readable: $e" } }
            set now {}; foreach p [lsort [array names MACS]] { lappend now $p $MACS($p) }
            set full [expr {![string equal $now $clients] || $began - $told >= 45}]
            set wait [inform $full]
            remember; moved
            if {$first != 1} { update_round }
            if {$full} { set clients $now; set told $began }
            set first [expr {$first == 1 && [applying] ? 2 : 0}]
        } e]
        if {$how == 2} return
        if {$how} { contact "problem: $e"; set wait 15 }
        # about half of the switch's time, or a quarter when it has to be calm
        set busy [expr {[clock seconds] - $began}]
        if {$first == 2} { set wait 0
        } elseif {$wait <= 3 && $quick < 6} { incr quick; set hot [expr {$began + 300}]      ;# UniFi has just sent something: report what came of it at once, but not without end
        } else {
            set quick 0; set least [expr {$busy < 3 || $began < $hot ? 3 : $busy}]      ;# someone is at work: for some minutes hardly a pause
            if {[string equal $SET(pace) calm]} { set least [expr {$busy < 5 ? 15 : $busy > 20 ? 60 : $busy * 3}] }
            if {$wait < $least} { set wait $least }
        }
        # the last report comes at the end of the round, because the next round needs a while to begin
        set left [expr {$ROUND - ([clock seconds] - $START) - $busy}]
        if {$wait > $left} { set wait [expr {$left > 0 ? $left : 0}] }
        if {[pause $wait]} {
            if {[info exists AGAIN] && $AGAIN} return
            if {$hot < $began + 60} { set hot [expr {$began + 60}] }
        }
    }
    if {[replaced]} { set AGAIN 1 }
}

# --- what you type -------------------------------------------------------------------------------------------------------
proc say {text} { global OUT; if {[info exists OUT]} { append OUT "$text\n" } else { puts $text } }
proc usage {} {
    say "Project UniFied $::VERSION"
    say "unifi status         what the agent is doing"
    say "unifi plan           what UniFi would change on this switch"
    say "unifi apply on|off   let UniFi configure this switch"
    say "unifi apply auto     the same, as soon as UniFi has taken over the settings of this switch"
    say "unifi backup         copy the configuration to the flash"
    say "unifi uplink <port>  the port towards your network, like Gi1/0/48, or auto"
    say "unifi controller auto       find the UniFi controller by itself (how it starts), or give its address"
    say "unifi routing on     make the switch ready to be the router of networks (needs a restart)"
    say "unifi forget         be adopted again (after removing the switch in UniFi)"
    say "unifi restart on|off let UniFi restart the switch"
    say "unifi pace fast|calm how often it reports to UniFi; calm asks less of the switch"
    say "unifi update         look for a new version of this agent; unifi update install puts it in place"
    say "unifi update offer|auto|off   show new versions in UniFi, install them at night, or no updates at all"
    say "unifi test           how fast this switch does the encryption"
}
proc show_plan {} {
    global NOTES HOLD
    if {[catch {want; have; set steps [plan]} e]} { say "No plan: $e"; return }
    if {![llength $steps]} { say "The switch already has all of UniFi's settings." }
    foreach s $steps { say "\n[lindex $s 0]: [lindex $s 1]"; foreach l [lindex $s 2] { say "    $l" } }
    foreach n $HOLD { say "waiting: $n" }
    foreach n $NOTES { say "note: $n" }
    if {![applying]} {
        set d [differ]
        if {![llength $d]} { say "\nNo port will work differently." } else { say "\nWhat will work differently:"; foreach x $d { say "    [lindex $x 0]: [join [lindex $x 1] {, }]" } }
    }
}
proc console {words} {
    global SET ST SW UPLINK VERSION OUT
    set a [lindex $words 1]
    if {[string equal [lindex $words 0] update]} { load_set; load_upd } elseif {[catch {start} e]} { say "Problem: $e"; return }
    switch -exact -- [lindex $words 0] {
        status {
            say "$SW(model), IOS $SW(ios), agent $VERSION, shown in UniFi as [lindex [model] 1]"
            say "controller  [expr {[string equal [inform_url] ""] ? "not found yet, it goes on looking. Or give its address: unifi controller <address>" : [auto?] ? "[inform_url] (found by itself)" : [inform_url]}]"
            say "adopted     [expr {$ST(adopted) ? "yes" : "no: press Adopt in UniFi"}]"
            say "uplink      [expr {[llength $UPLINK] ? [join $UPLINK {, }] : "NOT FOUND: set it with unifi uplink <port>"}]"
            say "routing     [expr {$SW(l3) ? "ready" : [string match *routing* $SW(next)] ? "ready after a restart of the switch" : "not ready, see: unifi routing on"}]"
            say "UniFi configures this switch: [expr {[applying] ? "yes" : [string equal $SET(apply) auto] ? "as soon as it has taken over the settings" : "no"}]"
            say [show? "show logging | include UNIFI:"]
        }
        plan { show_plan }
        backup { if {[catch {backup} b]} { say "No backup: $b" } else { say "Copied to flash:$b" } }
        apply {
            if {[string equal $a on]} {
                if {![llength $UPLINK]} { say "First set the uplink: unifi uplink <port>"; return }
                if {![info exists OUT]} { show_plan }
                say "\nUplink: [join $UPLINK {, }]. UniFi's port settings are never put on it."
                if {![info exists OUT]} {
                    puts -nonewline "Let UniFi make these changes, now and from here on? (y/n) "; catch {flush stdout}
                    if {![string match -nocase y* [string trim [gets stdin]]]} { say "Nothing changed."; return }
                }
                if {[catch {backup} b]} { say "No backup ($b), so nothing was changed."; return }
                say "Backup of the present configuration: flash:$b"
            } elseif {[string equal $a auto]} { set SET(auto) [expr {$SET(auto) + 1}]
            } elseif {![string equal $a off]} { usage; return }
            set SET(apply) $a; save_set; say "Done. It takes up to five minutes to begin. Then check with: unifi status"
        }
        uplink {
            if {[string equal $a auto]} { set a "" } else {
                set a [now [short $a]]; if {![info exists SW(idx,$a)] && ![regexp {^Po[0-9]+$} $a]} { say "No such port: $a"; return } }
            set SET(uplink) $a; save_set; say "Done."
        }
        controller {
            if {[string equal $a auto]} { set SET(inform) "" } elseif {[regexp {^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$} $a]} { set SET(inform) http://$a:8080/inform
            } else { say "Give the controller's IP address, like 192.168.1.10, or auto"; return }
            set SET(reset) [expr {$SET(reset) + 1}]; save_set; say "Done. The switch now has to be adopted (again)."
        }
        routing {
            if {![string equal $a on]} { usage; return }
            if {$SW(lite)} { say "$SW(model) has the LAN Lite licence, and that cannot route."; return }
            if {[string length $ST(noroute)]} { set SET(retry) [clock seconds]; save_set }
            if {$SW(l3)} { say "Ready. UniFi now offers this switch as the router of a new network."; return }
            type {{sdm prefer lanbase-routing}}
            read_template
            say "Set for the next start: [expr {[string equal $SW(next) ""] ? "(IOS does not say; look at: show sdm prefer)" : $SW(next)}]"
            say "Now restart the switch when that suits you:   write memory   and then   reload"
            say "After that, UniFi offers it as the router of a new network."
        }
        forget { set SET(reset) [expr {$SET(reset) + 1}]; set SET(apply) off; save_set; say "Done. Within five minutes the switch asks to be adopted again." }
        pace { if {[lsearch {fast calm} $a] < 0} { usage; return }; set SET(pace) $a; save_set; say "Done." }
        restart { if {[lsearch {on off} $a] < 0} { usage; return }; set SET(restart) $a; save_set; say "Done." }
        update {
            if {[lsearch {offer auto off} $a] >= 0} { set SET(update) $a; save_set; say "Done."; return }
            if {[lsearch {"" look install} $a] < 0} { usage; return }
            if {[catch {alone [expr {[string equal $a install] ? "update_install" : "update_look"}]} e]} { say "Not done: $e"; return }
            global UPD
            if {[string equal $a install]} { say $e
            } elseif {[string length $e]} { say "Not done: $e"
            } elseif {[newer $UPD(version) $VERSION]} { say "Version $UPD(version) is available. $UPD(news)"
            } else { say "This is the newest version." }
        }
        test { crypto_init; set t [clock seconds]; gcm_key 00112233445566778899aabbccddeeff
            set k [clock seconds]; read_ports; set r [clock seconds]
            set text [payload]; set small [snappy $text]; nonce; gcm_seal 00112233445566778899aabbccddeeff 0123456789abcdef x $small
            say "key [expr {$k - $t}] s, reading the ports [expr {$r - $k}] s, one report of [string length $text] bytes, [string length $small] when compressed, [expr {[clock seconds] - $r}] s" }
        default { usage }
    }
}

# What the page of the switch asks for: IOS starts this through the applet unifi-web, with four words. The answer goes to a file
# that the page reads, because an applet has nowhere to say it. {number of the question, what, for what, how}
proc web {id what a b} {
    global OUT SET SW UPLINK FLASH POE
    if {![regexp {^[0-9]+$} $id]} return
    # the same question can come twice, when the page was not sure that the first one arrived
    if {[string first "\nid=$id\n" [read_file ${FLASH}unifi2960x-out.html]] >= 0} return
    catch {write_file ${FLASH}unifi2960x-out.html [as_page "id=$id\nbusy\n"]}
    set OUT ""
    if {[catch {
        if {[string equal $what port]} {
            regsub -all -- - $a / a
            load_set; load_state; read_version; set p [now [short $a]]
            if {![port? $p] || ![info exists SW(idx,$p)]} { error "no such port" }
            read_poe; read_macs; set UPLINK {}; find_uplink
            set poe [info exists POE($p)]
            set up [expr {[lsearch -exact $UPLINK $p] >= 0}]
            if {[lsearch {off cycle poeoff} $b] >= 0 && $up} { error "$p is the way to your network, so it stays on" }
            if {[lsearch {cycle poeon poeoff} $b] >= 0 && !$poe} { error "$p has no PoE" }
            if {[applying] && ![string equal $b cycle]} { error "UniFi manages the ports now: change it there" }
            log "$p: $b, from the page of the switch"
            switch -exact -- $b {
                on { type [list "interface $p" "no shutdown"] }
                off { type [list "interface $p" shutdown] }
                poeon { type [list "interface $p" "power inline auto"] }
                poeoff { type [list "interface $p" "power inline never"] }
                cycle { type [list "interface $p" "power inline never"]; after 5000; type [list "interface $p" "power inline auto"] }
                default { error "unknown request" }
            }
            say "Done."
        } elseif {[string equal $what reload]} { reload "the page of the switch"
        } elseif {[string equal $what test]} { say "Done."
        } elseif {[lsearch {plan backup apply uplink controller forget pace restart update} $what] >= 0} {
            regsub -all -- - $a / a
            console [list $what $a]
        } else { error "unknown request" }
    } e]} { say "Not done: $e" }
    write_file ${FLASH}unifi2960x.out "id=$id\n$OUT\nend\n"
    write_file ${FLASH}unifi2960x-out.html [as_page "id=$id\n$OUT\n"]
    unset OUT
}

if {![info exists NORUN]} {
    set words {}
    if {[info exists argv]} { set words $argv }
    if {[string equal [lindex $words 0] run]} {
        if {[catch {run} e]} { log "stopped: $e" }
    } elseif {[string equal [lindex $words 0] web]} {
        if {[llength $words] == 5} { web [lindex $words 1] [lindex $words 2] [lindex $words 3] [lindex $words 4] }
    } else {
        if {![llength $words]} { usage; puts -nonewline "\nunifi "; catch {flush stdout}; set words [split [string trim [gets stdin]]] }
        console $words
    }
}
