# Runs on a Catalyst 2960-X under IOS's own tclsh and makes it appear in UniFi Network as a PoE switch.
proc aes_tables {} {
    global S TE
    set p 1; set q 1; set S {}
    for {set i 0} {$i < 256} {incr i} { set box($i) 0 }
    while 1 {
        set p [expr {($p ^ ($p << 1) ^ ($p & 0x80 ? 0x11b : 0)) & 255}]
        set q [expr {$q ^ ($q << 1)}]; set q [expr {$q ^ ($q << 2)}]; set q [expr {($q ^ ($q << 4)) & 255}]
        if {$q & 0x80} { set q [expr {$q ^ 9}] }
        set r [expr {$q | ($q << 8)}]
        set box($p) [expr {($q ^ ($r >> 7) ^ ($r >> 6) ^ ($r >> 5) ^ ($r >> 4) ^ 0x63) & 255}]
        if {$p == 1} break
    }
    set box(0) 0x63
    foreach n {0 1 2 3} { set TE($n) {} }
    for {set i 0} {$i < 256} {incr i} {
        set s [expr {$box($i)}]; lappend S $s
        set d [expr {(($s << 1) ^ ($s & 0x80 ? 0x11b : 0)) & 255}]; set t [expr {$d ^ $s}]
        lappend TE(0) [expr {(($d << 24) | ($s << 16) | ($s << 8) | $t) & 0xffffffff}]
        lappend TE(1) [expr {(($t << 24) | ($d << 16) | ($s << 8) | $s) & 0xffffffff}]
        lappend TE(2) [expr {(($s << 24) | ($t << 16) | ($d << 8) | $s) & 0xffffffff}]
        lappend TE(3) [expr {(($s << 24) | ($s << 16) | ($t << 8) | $d) & 0xffffffff}]
    }
}
proc aes_key {hex} {
    global S
    binary scan [binary format H32 $hex] I4 w
    set rc 1
    for {set i 4} {$i < 44} {incr i} {
        set t [lindex $w end]
        if {$i % 4 == 0} {
            set t [expr {(([lindex $S [expr {($t >> 16) & 255}]] ^ $rc) << 24) | ([lindex $S [expr {($t >> 8) & 255}]] << 16)
                | ([lindex $S [expr {$t & 255}]] << 8) | [lindex $S [expr {($t >> 24) & 255}]]}]
            set rc [expr {(($rc << 1) ^ ($rc & 0x80 ? 0x11b : 0)) & 255}]
        }
        lappend w [expr {([lindex $w [expr {$i - 4}]] ^ $t) & 0xffffffff}]
    }
    return $w
}
proc aes_rounds {} {
    set b "foreach {k0 k1 k2 k3} \$mid {\n"
    foreach n {0 1 2 3} {
        append b "set t$n \[expr {"
        foreach j {0 1 2 3} { append b "\[lindex \$E$j \[expr {(\$s[expr {($n + $j) % 4}] >> [expr {24 - 8 * $j}]) & 255}\]\] ^ " }
        append b "\$k$n}\]\n"
    }
    append b "set s0 \$t0; set s1 \$t1; set s2 \$t2; set s3 \$t3\n}\n"
    foreach n {0 1 2 3} {
        append b "set o$n \[expr {("
        foreach j {0 1 2 3} {
            append b "(\[lindex \$S \[expr {(\$s[expr {($n + $j) % 4}] >> [expr {24 - 8 * $j}]) & 255}\]\] << [expr {24 - 8 * $j}]) | " }
        append b "0) ^ \$f$n}\]\n"
    }
    return $b
}
proc crypto_init {} {
    aes_tables
    set head {
        global S TE
        set E0 $TE(0); set E1 $TE(1); set E2 $TE(2); set E3 $TE(3)
        foreach {i0 i1 i2 i3} [lrange $w 0 3] break
        foreach {f0 f1 f2 f3} [lrange $w 40 43] break
        set mid [lrange $w 4 39]
    }
    proc aes_block {w a b c d} "$head
        set s0 \[expr {\$a ^ \$i0}\]; set s1 \[expr {\$b ^ \$i1}\]; set s2 \[expr {\$c ^ \$i2}\]; set s3 \[expr {\$d ^ \$i3}\]
        [aes_rounds]
        return \[list \[expr {\$o0 & 0xffffffff}\] \[expr {\$o1 & 0xffffffff}\] \[expr {\$o2 & 0xffffffff}\] \[expr {\$o3 & 0xffffffff}\]\]"
    proc aes_ctr {w j words} "$head
        foreach {a b c d} \$j break
        set a \[expr {\$a ^ \$i0}\]; set b \[expr {\$b ^ \$i1}\]; set c \[expr {\$c ^ \$i2}\]
        set out {}
        foreach {x0 x1 x2 x3} \$words {
            set d \[expr {(\$d + 1) & 0xffffffff}\]
            set s0 \$a; set s1 \$b; set s2 \$c; set s3 \[expr {\$d ^ \$i3}\]
            [aes_rounds]
            lappend out \[expr {(\$o0 ^ \$x0) & 0xffffffff}\] \[expr {(\$o1 ^ \$x1) & 0xffffffff}\] \[expr {(\$o2 ^ \$x2) & 0xffffffff}\] \[expr {(\$o3 ^ \$x3) & 0xffffffff}\]
        }
        return \$out"
    set vars {}
    foreach n {0 1 2 3} { for {set p 0} {$p < 16} {incr p} { append vars " G${n}_$p" } }
    set b "global$vars\nset z0 0; set z1 0; set z2 0; set z3 0\nforeach {x0 x1 x2 x3} \$words {\n"
    for {set p 0} {$p < 16} {incr p} {
        append b "set b$p \[expr {((\$z[expr {$p / 4}] ^ \$x[expr {$p / 4}]) >> [expr {24 - 8 * ($p % 4)}]) & 255}\]\n" }
    foreach n {0 1 2 3} {
        set t {}
        for {set p 0} {$p < 16} {incr p} { lappend t "\[lindex \$G${n}_$p \$b$p\]" }
        append b "set z$n \[expr {[join $t { ^ }]}\]\n"
    }
    proc ghash {words} "$b}\nreturn \[list \$z0 \$z1 \$z2 \$z3\]"
}
proc ghash_key {h} {
    foreach {a b c d} $h break
    for {set i 0} {$i < 128} {incr i} {
        set P($i) [list $a $b $c $d]
        set low [expr {$d & 1}]
        set d [expr {(($d >> 1) & 0x7fffffff) | (($c & 1) << 31)}]
        set c [expr {(($c >> 1) & 0x7fffffff) | (($b & 1) << 31)}]
        set b [expr {(($b >> 1) & 0x7fffffff) | (($a & 1) << 31)}]
        set a [expr {(($a >> 1) & 0x7fffffff) ^ ($low ? 0xe1000000 : 0)}]
    }
    for {set p 0} {$p < 16} {incr p} {
        foreach n {0 1 2 3} { set T$n {0} }
        for {set v 1} {$v < 256} {incr v} {
            set rest [expr {$v & ($v - 1)}]
            set bit 0; set x [expr {$v ^ $rest}]
            while {$x < 128} { set x [expr {$x << 1}]; incr bit }
            foreach n {0 1 2 3} y $P([expr {$p * 8 + $bit}]) { lappend T$n [expr {[lindex [set T$n] $rest] ^ $y}] }
        }
        foreach n {0 1 2 3} { global G${n}_$p; set G${n}_$p [set T$n] }
    }
}
proc gcm_key {hex} {
    global gcm
    if {[info exists gcm(hex)] && [string equal $gcm(hex) $hex]} return
    set gcm(w) [aes_key $hex]
    ghash_key [aes_block $gcm(w) 0 0 0 0]
    set gcm(hex) $hex
}
proc pad16 {s} {
    set n [expr {(16 - [string length $s] % 16) % 16}]
    return $s[binary format x$n]
}
proc gcm_tag {j aad words size} {
    global gcm
    binary scan [pad16 $aad] I* a
    set t [ghash [concat $a $words [list 0 [expr {[string length $aad] * 8}] 0 [expr {$size * 8}]]]]
    set out {}
    foreach x $t y [eval aes_block [list $gcm(w)] $j] { lappend out [expr {($x ^ $y) & 0xffffffff}] }
    return [binary format I4 $out]
}
proc gcm_start {hex iv} {
    gcm_key $hex
    binary scan $iv I4 w
    return [ghash [concat $w {0 0 0 128}]]          ;# UniFi's nonces are 16 bytes long
}
proc gcm_seal {hex iv aad text} {
    global gcm
    set j [gcm_start $hex $iv]
    set size [string length $text]
    binary scan [pad16 $text] I* w
    set c [string range [binary format I* [aes_ctr $gcm(w) $j $w]] 0 [expr {$size - 1}]]
    binary scan [pad16 $c] I* w
    return $c[gcm_tag $j $aad $w $size]
}
proc gcm_open {hex iv aad data} {
    global gcm
    set size [expr {[string length $data] - 16}]
    if {$size < 1} { error "answer too short" }
    set j [gcm_start $hex $iv]
    set c [string range $data 0 [expr {$size - 1}]]
    binary scan [pad16 $c] I* w
    if {[string compare [gcm_tag $j $aad $w $size] [string range $data $size end]] != 0} { error "answer is not from this controller" }
    return [string range [binary format I* [aes_ctr $gcm(w) $j $w]] 0 [expr {$size - 1}]]
}
set VERSION 1.0
set FIRMWARE 7.1.26.15869
set DEFKEY ba86f2bbe107c7c57eb5f2690775c712
set ROUND 270
if {[info exists env(ROUND)]} { set ROUND $env(ROUND) }
if {![info exists FLASH]} { set FLASH "flash:" }
proc show {cmd} {
    if {[catch {exec $cmd} out]} { error "$cmd: failed" }
    if {[regexp {%[ ]?(Invalid input|Incomplete command|Ambiguous)} $out]} { error "$cmd: not supported by this IOS" }
    regsub -all "\r" $out "" out
    return $out
}
proc show? {cmd} { if {[catch {show $cmd} out]} { return "" }; return $out }
proc type {lines} {
    foreach l $lines { if {![regexp {^[ -~]+$} $l] || [string first "?" $l] >= 0} { log "refused to type a line with odd characters"; return } }
    if {[catch {eval ios_config $lines} out]} { log "IOS did not take: [lindex $lines 0]" }
}
proc log {text} {
    regsub -all {["?\r\n]} [string range $text 0 200] " " text
    catch {exec "send log 5 UNIFI: $text"}
}
proc short {name} {
    foreach {long s} {TenGigabitEthernet Te GigabitEthernet Gi Port-channel Po} { regsub "^$long" $name $s name }
    return $name
}
proc port? {name} { return [regexp {^(Gi|Te)[0-9]+/0/[0-9]+$} $name] }
proc mac {m} {
    regsub -all {[^0-9a-fA-F]} $m "" m
    if {[string length $m] != 12} { return "" }
    set m [string tolower $m]; set out {}
    foreach i {0 2 4 6 8 10} { lappend out [string range $m $i [expr {$i + 1}]] }
    return [join $out :]
}
proc dotted {m} { regsub -all ":" $m "" m; return [string range $m 0 3].[string range $m 4 7].[string range $m 8 11] }
proc less {a b} { set v [expr {double("$a.0") - double("$b.0")}]; return [format %.0f [expr {$v < 0 ? 0.0 : $v}]] }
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
    array set SET {apply off uplink "" inform "" reset 0 restart off}
    foreach l [split [read_file ${FLASH}unifi2960x.set] "\n"] { if {[regexp {^([a-z]+)=(.*)$} $l x k v]} { set SET($k) $v } }
}
proc save_set {} {
    global SET FLASH
    set t ""
    foreach k [lsort [array names SET]] { append t "$k=$SET($k)\n" }
    write_file ${FLASH}unifi2960x.set $t
}
proc fresh {} {
    global ST DEFKEY
    array set ST [list key $DEFKEY adopted 0 cfgversion ? url "" cfg "" blocked "" vlans "" channels "" sessions "" drops "" last 0 reset 0 nr 0]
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
proc save_state {} {
    global ST FLASH STEXT
    set t [state_text]
    if {[string equal $t $STEXT]} return
    set ST(nr) [expr {$ST(nr) + 1}]
    if {[catch {write_file ${FLASH}unifi2960x.[lindex {a b} [expr {$ST(nr) % 2}]] "${t}last=$ST(last)\nnr=$ST(nr)\nend\n"} e]} { log "cannot write to flash: $e"; return }
    set STEXT $t
}
proc js {s} {
    regsub -all {[^ -~]} $s " " s
    return "\"[string map [list \\ \\\\ \" \\\"] $s]\""
}
proc jb {v} { return [expr {$v ? "true" : "false"}] }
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
    set names {}
    foreach l [split [show "show interfaces status"] "\n"] {
        if {[regexp {^(Gi|Te)([0-9]+)/0/([0-9]+)\s} $l x k m n]} { lappend names [format "%03d %d %03d %s" $m [string equal $k Te] $n $k$m/0/$n] }
    }
    set names [lsort $names]
    if {![llength $names]} { error "no ports found in show interfaces status" }
    if {[string equal $SW(mac) ""]} { error "no base MAC address in show version" }
    set first [lindex [lindex $names 0] 0]; set SW(ports) {}
    foreach n $names { if {[string equal [lindex $n 0] $first] && [llength $SW(ports)] < 52} { lappend SW(ports) [lindex $n 3] } }
    set SW(copper) [expr {[lsearch -glob $SW(ports) "Gi*/0/25"] >= 0 && [lsearch -glob $SW(ports) "Gi*/0/40"] >= 0 ? 48 : 24}]
    set i 0; catch {unset SW(idx)}
    foreach p $SW(ports) { incr i; set SW(idx,$p) $i }
}
proc cage {p} { global SW; regexp {^(Gi|Te)[0-9]+/0/([0-9]+)$} $p x k n; return [expr {[string equal $k Te] || $n > $SW(copper)}] }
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
proc read_poe {} {
    global POE
    catch {unset POE}
    set POE(budget) 0.0; set POE(used) 0.0
    foreach l [split [show? "show power inline"] "\n"] {
        if {[regexp {^\s*[0-9]+\s+([0-9.]+)\s+[0-9.]+\s+[0-9.]+\s*$} $l x b]} { set POE(budget) [expr {$POE(budget) + $b}]
        } elseif {[regexp {^(\S+)\s+(auto|static|off|never)\s+(\S+)\s+([0-9.]+)\s+(.*\S)\s+(\S+)\s+[0-9.]+\s*$} $l x p a o w d c] && [port? $p]} {
            set POE($p) [list $a [string equal $o on] $w $c]
        }
    }
    foreach l [split [show? "show power inline police"] "\n"] {
        if {[regexp {^(\S+)\s.*\s([0-9.]+)\s*$} $l x p w] && [info exists POE($p)] && $w > 0} { set POE($p) [lreplace $POE($p) 2 2 $w] }
    }
    foreach p [array names POE */*] { if {[lindex $POE($p) 1]} { set POE(used) [expr {$POE(used) + [lindex $POE($p) 2]}] } }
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
        while {[regexp {((?:Gi|Te)[0-9/]+)\(([A-Za-z]+)\)(.*)$} $l x p f l]} { lappend CH($g) [list $p $f] }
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
proc find_uplink {} {
    global SET MACS SW UPLINK CH
    set was $UPLINK
    set UPLINK {}
    set p $SET(uplink)
    if {[string equal $p ""]} {
        set ip [lindex [split [string range [inform_url] 7 end] :/] 0]
        set arp [show? "show ip arp"]
        set hop ""
        foreach l [split $arp "\n"] { if {[string equal [lindex [split [string trim $l]] 0] Internet]} {
            if {[regexp {^Internet\s+(\S+)\s+\S+\s+([0-9a-f.]+)\s} $l x a m]} { set seen($a) [mac $m] } } }
        if {[info exists seen($ip)]} { set hop $seen($ip) } else {
            set gw ""
            if {![regexp {Gateway of last resort is ([0-9.]+)} [show? "show ip route"] x gw]} { regexp -line {^ip default-gateway (\S+)} [show? "show running-config | include default-gateway"] x gw }
            if {[string equal $gw ""]} { regexp {([0-9]+\.[0-9.]+)} [show? "show ip default-gateway"] x gw }
            if {[info exists seen($gw)]} { set hop $seen($gw) }
        }
        foreach n [array names MACS] { foreach e $MACS($n) { if {[string equal [lindex $e 0] $hop]} { set p $n } } }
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
proc want {} {
    global ST SW W NOTES UPLINK POE
    catch {unset W}; set NOTES {}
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
    set idx 0; set W(channels) {}; set W(ports) {}; set W(guard) 0; set W(loops) 0
    foreach p $SW(ports) {
        incr idx
        if {[lsearch -exact $UPLINK $p] >= 0} { continue }
        lappend W(ports) $p
        array set o {status enabled name "" pvid "" stp.port_mode enabled stp.edge auto stp.bpdu_guard disabled isolation disabled stormctrl.status disabled
            stormctrl.type rate stormctrl.bcast "" stormctrl.mcast "" stormctrl.ucast "" poe auto autoneg enabled speed "" duplex enabled opmode switch lag "" keepalive ""}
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
            if {[string equal $o(speed) 1000]} { set W($p,speed) "1000 auto"
            } elseif {[lsearch {10 100} $o(speed)] >= 0} { set W($p,speed) "$o(speed) [expr {[string equal $o(duplex) enabled] ? "full" : "half"}]" }
        }
        if {[string equal $o(keepalive) enabled] && ![cage $p]} { set W($p,keepalive) 1; set W(loops) 1 }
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
    foreach {k what} {switch.acl.* "ACL rules" switch.dot1x.status "802.1X"} {
        foreach n [array names c $k] { if {![string equal $c($n) disabled]} { lappend NOTES "NOT applied: $what"; break } }
    }
    if {[info exists c(switch.routing_enabled)] && [string equal $c(switch.routing_enabled) true]} { lappend NOTES "NOT applied: routing on the switch" }
}
proc have_port {p lines} {
    global H
    array set H [list $p,shutdown 0 $p,description "" $p,portfast 0 $p,bpdufilter 0 $p,bpduguard 0 $p,isolated 0 $p,storm {} $p,poe auto $p,lag "" $p,voice "" $p,trust 0 $p,routed 0 $p,keepalive 1]
    set mode dynamic; set acc 1; set nat 1; set all ""; set sp auto; set du auto; set st {}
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
            "storm-control * level *" {
                if {[regexp {^storm-control (broadcast|multicast) level (pps )?([0-9.]+)([km]?)} $l x k pps n u]} {
                    set n [expr {$n * [lindex {1 1000 1000000} [lsearch {{} k m} $u]]}]
                    lappend st [list $k [expr {[string equal $pps ""] ? "level" : "pps"}] [format %.0f $n]]
                }
            }
        }
    }
    foreach s [lsort $st] { set H($p,storm) [concat $H($p,storm) $s] }
    if {[string equal $mode access]} { set H($p,vlan) "access $acc" } elseif {[string equal $mode trunk]} {
        set H($p,vlan) "trunk $nat [expr {[string equal $all ""] ? "1-4094" : [string equal $all none] ? "" : [ranges [ids $all]]}]"
    } else { set H($p,vlan) "$mode $acc" }
    set H($p,mode) $mode; set H($p,native) [expr {[string equal $mode trunk] ? $nat : $acc}]
    set H($p,speed) "$sp $du"
}
proc have {} {
    global H
    catch {unset H}
    array set H {vlans {} channels {} hostname "" priority 32768 mode pvst snoopon 0 snoop "" option82 1 quiet {} drops {} guard 0 loops 0 lldp 0 sessions {} jumbo 0}
    set run [show "show running-config"]
    if {![regexp -line {^end\s*$} $run]} { error "the running configuration did not come through whole" }
    set p ""; set lines {}
    foreach l [concat [split $run "\n"] [list "!"]] {
        if {[string match " *" $l]} { if {![string equal $p ""]} { lappend lines [string trim $l] }; continue }
        if {![string equal $p ""]} { have_port $p $lines; set p "" }
        set l [string trim $l]
        switch -glob -- $l {
            "interface *" { set p [short [lindex [split $l] 1]]; set lines {}
                if {[regexp {^Po([0-9]+)$} $p x g]} { lappend H(channels) $g } elseif {![port? $p]} { set p "" } }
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
    foreach l [split [show "show vlan brief"] "\n"] { if {[regexp {^([0-9]+)\s+\S.*\s(active|suspended|act/|sus/)} $l x v]} { lappend H(vlans) $v } }
    if {![llength $H(vlans)]} { error "show vlan brief lists no VLANs" }
}
proc allowed {spec} {
    set out {}; set cur ""; set add ""
    foreach r [split $spec ,] {
        if {[string length "$cur,$r"] > 180} { lappend out "switchport trunk allowed vlan $add$cur"; set add "add "; set cur "" }
        set cur [expr {[string equal $cur ""] ? $r : "$cur,$r"}]
    }
    return [lappend out "switchport trunk allowed vlan $add$cur"]
}
proc plan {} {
    global W H ST UPLINK SW
    set S {}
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
    foreach v [minus $W(vlans) [concat $H(vlans) $odd]] { step switch "VLAN $v" [list "vlan $v" exit] }
    set up [lindex $UPLINK end]
    if {[llength $UPLINK] && [info exists H($up,mode)] && !$H($up,routed) && [llength $W(vlans)] > 1} {
        if {![string equal $H($up,mode) trunk]} {
            step uplink "$up becomes a trunk, untagged VLAN $H($up,native) stays" [list "interface $up" "switchport trunk native vlan $H($up,native)" "switchport mode trunk"]
        } else {
            set more [minus [concat $W(vlans)] [ids [lindex $H($up,vlan) 2]]]
            if {[llength $more]} { step uplink "$up also carries VLAN [ranges $more]" [list "interface $up" "switchport trunk allowed vlan add [ranges $more]"] }
        }
    }
    if {![string equal $W(snoop) $H(snoop)] || (![string equal $W(snoop) ""] && $H(option82))} {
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
        foreach k {lag description voice vlan portfast bpdufilter bpduguard isolated storm poe speed keepalive shutdown} {
            if {![info exists W($p,$k)]} continue
            set v $W($p,$k); set h $H($p,$k)
            set again [expr {[string equal $k portfast] && $v && [info exists W($p,vlan)] && ![string equal [lindex $W($p,vlan) 0] [lindex $H($p,vlan) 0]]}]
            if {[string equal $v $h] && !$again} continue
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
                keepalive { lappend out [expr {$v ? "keepalive 10" : "no keepalive"}] }
                shutdown { lappend out [expr {$v ? "shutdown" : "no shutdown"}] }
            }
        }
        if {[info exists W($p,lag)] && ![string equal $W($p,lag) ""] && ![string equal $W($p,lag) $H($p,lag)]} { lappend out "channel-group $W($p,lag) mode active" }
        if {[llength $out]} { step $p [join $what ", "] [concat [list "interface $p"] $out] }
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
    foreach v [minus $ST(vlans) [concat $W(vlans) $odd 1]] { if {[lsearch $H(vlans) $v] >= 0} { step switch "remove VLAN $v" [list "no vlan $v"] } }
    return $S
}
proc own {} {
    global ST W H
    foreach {k new there} [list vlans $W(vlans) $H(vlans) channels $W(channels) $H(channels) sessions [expr {[info exists W(mirror)] ? 1 : ""}] $H(sessions) drops $W(drops) $H(drops)] {
        set keep {}
        foreach x $ST($k) { if {[lsearch -exact $there $x] >= 0 || [lsearch -exact $new $x] >= 0} { lappend keep $x } }
        foreach x [minus $new $there] { if {[lsearch -exact $keep $x] < 0} { lappend keep $x } }
        set ST($k) $keep
    }
}
proc reachable {} {
    regexp {^http://([^:/]+):([0-9]+)} [inform_url] x h p
    if {[catch {socket $h $p} s]} { return 0 }
    catch {close $s}
    return 1
}
proc push {} {
    global SET UPLINK LEFT H NOUP
    set LEFT ""
    if {![string equal $SET(apply) on]} return
    if {![llength $UPLINK]} { set LEFT "the uplink port is not known; choose it with: unifi uplink"; return }
    foreach try {1 2 3} {
        if {[catch {want; have; set steps [plan]} e]} { set LEFT $e; return }
        set todo {}
        foreach s $steps { if {!([string equal [lindex $s 0] uplink] && [info exists NOUP])} { lappend todo $s } }
        set steps $todo
        if {![llength $steps]} { if {[info exists NOUP]} { set LEFT "the uplink could not become a trunk" }; return }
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
            } elseif {$try == 1} { type $lines } else {
                set head [lindex $lines 0]
                if {![string match "interface *" $head]} { type $lines; continue }
                foreach l [lrange $lines 1 end] {
                    type [list $head $l]
                    if {[regexp {^spanning-tree portfast( trunk)?$} $l x t]} { type [list $head "spanning-tree portfast edge$t"] }
                }
            }
        }
    }
    foreach s $steps { append LEFT "[lindex $s 0]: [lindex $s 1]; " }
    log "not applied: $LEFT"
}
proc inform_url {} { global ST SET; return [expr {[string equal $ST(url) ""] ? $SET(inform) : $ST(url)}] }
proc model {} { global SW; return [lindex {{USPH24P USW-Pro-HD-24-PoE 60786} {US48PRO USW-Pro-48-PoE 60263}} [expr {$SW(copper) == 48}]] }
proc payload {} {
    global ST SW IF MACS POE STP ERR CH LLDP HW LAST UPLINK FIRMWARE LEFT START LEARNED
    set now [clock seconds]; set rows {}; set nr 0
    foreach g [array names CH] { set lead($g) ""; foreach m $CH($g) { set chan([lindex $m 0]) $g; if {[string equal $lead($g) ""]} { set lead($g) [lindex $m 0] } } }
    foreach p $SW(ports) {
        incr nr
        if {![info exists IF($p,up)]} { continue }
        set up $IF($p,up); set cage [cage $p]; set ten [string match Te* $p]
        set r "\"port_idx\":$nr,\"name\":\"$p\",\"enable\":[jb $IF($p,enable)],\"up\":[jb $up],\"media\":\"[expr {$ten ? "SFP+" : $cage ? "SFP" : "GE"}]\",\"speed\":$IF($p,speed),\"full_duplex\":[jb $IF($p,full)],\"speed_caps\":[expr {$ten ? 1048928 : 1048623}],\"autoneg\":[jb [expr {!$cage}]],\"is_uplink\":[jb [expr {[string equal $p [lindex $UPLINK 0]]}]]"
        foreach {k n} {rxb rx_bytes txb tx_bytes rxp rx_packets txp tx_packets rxbc rx_broadcast txbc tx_broadcast rxmc rx_multicast txmc tx_multicast rxe rx_errors txe tx_errors rxd rx_dropped txd tx_dropped} {
            if {$up || ![string equal $IF($p,$k) 0]} { append r ",\"$n\":$IF($p,$k)" }
        }
        if {[info exists LAST($p)] && $now > [lindex $LAST($p) 0]} {
            set d [expr {$now - [lindex $LAST($p) 0]}]
            set a [expr {[less $IF($p,rxb) [lindex $LAST($p) 1]] / double($d)}]; set b [expr {[less $IF($p,txb) [lindex $LAST($p) 2]] / double($d)}]
            append r [format {,"rx_bytes-r":%.1f,"tx_bytes-r":%.1f,"bytes-r":%.1f} $a $b [expr {$a + $b}]]
        }
        set LAST($p) [list $now $IF($p,rxb) $IF($p,txb)]
        if {$up} {
            set t {forwarding designated 0 0}
            if {[info exists STP($p)]} { set t $STP($p) } elseif {[info exists chan($p)] && [info exists STP(Po$chan($p))]} { set t $STP(Po$chan($p)) }
            append r ",\"stp_state\":\"[lindex $t 0]\",\"stp_role\":\"[lindex $t 1]\",\"stp_pathcost\":[lindex $t 2],\"stp_edge_port\":[jb [lindex $t 3]]"
        } else { append r ",\"stp_state\":\"disabled\"" }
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
            lappend t "{\"mac\":\"[lindex $e 0]\",\"vlan\":[lindex $e 1],\"age\":0,\"static\":false,\"uptime\":[expr {$now - $LEARNED($id)}]}"
        }
        if {[llength $t]} { append r ",\"mac_table\":\[[join $t ,]\],\"mac_table_count\":[llength $found]" }
        if {[info exists POE($p)]} {
            foreach {a on w c} $POE($p) break
            append r ",\"port_poe\":true,\"poe_caps\":3,\"poe_enable\":[jb $on],\"poe_good\":[jb $on],\"poe_mode\":\"[expr {[regexp {off|never} $a] ? "off" : "auto"}]\""
            if {$on} { append r ",\"poe_power\":\"[format %.2f $w]\",\"poe_class\":\"[expr {[regexp {^[0-9]$} $c] ? "Class $c" : "Unknown"}]\"" }
        } else { append r ",\"port_poe\":false" }
        if {[info exists ERR($p)]} { append r ",\"error_disabled\":true,\"error_disabled_reason\":[expr {[string match loop* $ERR($p)] ? 1 : 2}]" }
        lappend rows "{$r}"
    }
    set near {}
    foreach n $LLDP { if {[info exists SW(idx,[lindex $n 0])]} { set i $SW(idx,[lindex $n 0])
        lappend near "{\"chassis_id\":\"[string toupper [lindex $n 1]]\",\"is_wired\":true,\"local_port_idx\":$i,\"local_port_name\":\"Port $i\",\"port_id\":[js [lindex $n 2]]}" } }
    foreach {code name sys} [model] break
    regsub -all : $SW(mac) "" serial
    scan [string range $serial 10 11] %x tail
    set ip 192.0.2.[expr {$tail % 254 + 1}]
    set up [expr {$SW(up) + $now - $START}]
    set b "\"mac\":\"$SW(mac)\",\"serial\":\"[string toupper $serial]\",\"model\":\"$code\",\"model_display\":\"$name\",\"sysid\":$sys,\"version\":\"$FIRMWARE\",\"required_version\":\"4.3.22\",\"manufacturer_id\":61,\"board_rev\":20"
    append b ",\"hostname\":[js $SW(host)],\"ip\":\"$ip\",\"netmask\":\"255.255.255.0\",\"inform_url\":[js [inform_url]],\"default\":[jb [expr {!$ST(adopted)}]],\"state\":[expr {$ST(adopted) ? 2 : 1}]"
    append b ",\"cfgversion\":[js $ST(cfgversion)],\"uptime\":$up,\"time\":$now,\"uplink\":\"eth0\",\"internet\":true,\"has_fan\":[jb [expr {$HW(fans) > 0}]],\"has_temperature\":[jb [expr {![string equal $HW(temp) ""]}]],\"overheating\":[jb $HW(hot)]"
    if {![string equal $HW(temp) ""]} { append b ",\"general_temperature\":$HW(temp)" }
    append b ",\"total_max_power\":[format %.0f $POE(budget)],\"poe_power_used\":\"[format %.2f $POE(used)]\""
    append b ",\"if_table\":\[{\"name\":\"eth0\",\"mac\":\"$SW(mac)\",\"ip\":\"$ip\",\"netmask\":\"255.255.255.0\",\"up\":true,\"full_duplex\":true,\"speed\":1000,\"num_port\":[llength $rows]}\]"
    append b ",\"sys_stats\":{\"mem_total\":$HW(memt),\"mem_used\":$HW(memu),\"mem_buffer\":0},\"system-stats\":{\"cpu\":\"$HW(cpu)\",\"uptime\":\"$up\",\"mem\":\"[format %.1f [expr {$HW(memt) ? 100.0 * $HW(memu) / $HW(memt) : 0.0}]]\"}"
    append b ",\"switch_caps\":{\"feature_caps\":[expr {4 | 8 | 16 | 64 | 256 | 8192 | 524288 | 1048576 | ([llength $UPLINK] ? 128 : 0)}],\"feature_caps2\":0,\"stp_caps\":3,\"storm_control_caps\":1,\"vlan_caps\":6,\"max_mirror_sessions\":1,\"max_aggregate_sessions\":24}"
    if {![string equal $LEFT ""]} { append b ",\"commit_errors\":[js [string range $LEFT 0 400]]" }
    return "{$b,\"lldp_table\":\[[join $near ,]\],\"port_table\":\[[join $rows ,]\]}"
}
proc nonce {} {
    global gcm IF NONCE
    incr NONCE
    set sum 0.0
    foreach k [array names IF *b] { if {[regexp {^[0-9]+$} $IF($k)]} { set sum [expr {$sum + double("$IF($k).0")}] } }
    set sum [expr {int(fmod($sum, 2147483647.0))}]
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
            set end [string first "\r\n\r\n" $got]
            if {$end >= 0 && [regexp -nocase {\ncontent-length:[ ]*([0-9]+)} [string range $got 0 $end] x n] && [string length $got] >= $end + 4 + $n} break
        }
    } e]} { catch {close $s}; error $e }
    catch {close $s}
    set end [string first "\r\n\r\n" $got]
    if {$end < 0 || ![regexp {^HTTP/[0-9.]+ ([0-9]+)} $got x status]} { error "no proper answer" }
    return [list $status [string range $got [expr {$end + 4}] end]]
}
proc contact {text} { global CONTACT; if {![string equal $text $CONTACT]} { set CONTACT $text; log $text } }
proc inform {} {
    global ST SW DEFKEY BAD
    gcm_key $ST(key)
    set text [payload]; set iv [nonce]
    regsub -all : $SW(mac) "" m
    set head "TNBU[binary format IH12S 0 $m 9]$iv[binary format II 1 [expr {[string length $text] + 16}]]"
    if {[catch {post [inform_url] "$head[gcm_seal $ST(key) $iv $head $text]"} r]} { contact "no answer from [inform_url]: $r"; return 15 }
    foreach {status raw} $r break
    if {$status == 404 && !$ST(adopted)} { contact "waiting: press Adopt in UniFi"; return 10 }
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
        json_read [gcm_open $ST(key) $riv [string range $raw 0 39] [string range $raw 40 [expr {39 + $size}]]] R
        if {![info exists R(_type)]} { error "answer without a type" }
    } e]} { contact "answer not readable: $e"; return 10 }
    contact [expr {$ST(adopted) ? "connected" : "being adopted"}]
    if {[string equal $R(_type) noop]} {
        if {[info exists R(interval)] && [number $R(interval) 1 60]} { return $R(interval) }
        return 10
    }
    if {$ST(adopted) && [info exists R(server_time_in_utc)] && [regexp {^[0-9]+$} $R(server_time_in_utc)]} {
        if {double("$R(server_time_in_utc).0") <= double("$ST(last).0")} { log "an old answer was ignored"; return 10 }
        set ST(last) $R(server_time_in_utc)
    }
    switch -exact -- $R(_type) {
        setparam { return [setparam R] }
        setdefault { log "UniFi removed this switch; its settings stay as they are"; forget; return 5 }
        cmd { command R; return 3 }
        reboot { global SET
            if {[string equal $SET(restart) on]} { log "restart, asked by UniFi"
                type {{event manager applet unifi-reload} {event none} {action 1.0 reload}}
                show? "event manager run unifi-reload"
            } else { log "restart from UniFi ignored (allow it with: unifi restart on)" } }
        upgrade { log "firmware update ignored: this is a Catalyst (turn off automatic updates for it in UniFi)" }
    }
    return 10
}
proc forget {} { global ST; foreach {k v} [list vlans $ST(vlans) channels $ST(channels) sessions $ST(sessions) drops $ST(drops) nr $ST(nr) reset $ST(reset)] { set keep($k) $v }; fresh; array set ST [array get keep]; save_state }
proc setparam {name} {
    upvar $name R; global ST DEFKEY SET
    set m(cfgversion) ""
    if {[info exists R(mgmt_cfg)]} { foreach l [split $R(mgmt_cfg) "\n"] { if {[regexp {^([^=]+)=(.*)$} $l x k v]} { set m($k) $v } } }
    if {[info exists R(cfgversion)]} { set m(cfgversion) $R(cfgversion) }
    foreach k {mgmt.servers.1.url servers.1.url} { if {[info exists m($k)] && [regexp {^http://[0-9.]+(:[0-9]+)?/inform$} $m($k)]} { set ST(url) $m($k) } }
    if {[info exists m(authkey)] && [string equal $ST(key) $DEFKEY] && [regexp {^[0-9a-f]+$} $m(authkey)] && [string length $m(authkey)] == 32} {
        set ST(key) $m(authkey); set ST(adopted) 1; set ST(cfgversion) ?; set ST(cfg) ""
        log "adopted[expr {[string equal $SET(apply) on] ? "" : ". Nothing is changed on the switch until you type: unifi apply on"}]"
    }
    set push 0
    if {[info exists R(blocked_sta)]} {
        set b {}; foreach x [split $R(blocked_sta)] { if {![string equal [mac $x] ""]} { lappend b [mac $x] } }
        set b [lsort -unique $b]; if {![string equal $b $ST(blocked)]} { set ST(blocked) $b; set push 1 }
    }
    if {[info exists R(system_cfg)] && $ST(adopted)} {
        set keep {}         ;# accounts and keys for logins this agent does not have are not kept
        foreach l [split $R(system_cfg) "\n"] { if {[regexp {^(switch\.(vlan|port|stp|dhcp_snoop|jumboframes|routing_enabled|acl|dot1x\.status)|resolv\.host\.1\.name=)} $l]} { lappend keep $l } }
        set ST(cfg) [join $keep "\n"]; log "new settings from UniFi"; set push 1
    }
    if {![string equal $m(cfgversion) ""]} { set ST(cfgversion) $m(cfgversion) }
    save_state
    if {$push} { push }
    return 2
}
proc command {name} {
    upvar $name R; global SW SET POE UPLINK ST
    set p ""; set c ""
    if {[info exists R(cmd)]} { set c $R(cmd) }
    foreach k {port_idx port} { if {[info exists R($k)] && [number $R($k) 1 [llength $SW(ports)]]} { set p [lindex $SW(ports) [expr {$R($k) - 1}]] } }
    if {[regexp {^(un)?block-sta$} $c] && [info exists R(mac)] && ![string equal [mac $R(mac)] ""]} {
        set ST(blocked) [minus $ST(blocked) [list [mac $R(mac)]]]
        if {[string equal $c block-sta]} { set ST(blocked) [lsort [concat $ST(blocked) [mac $R(mac)]]] }
        save_state; push
    } elseif {![string equal $p ""] && [lsearch {power-cycle port-recovery} $c] >= 0} {
        if {![string equal $SET(apply) on] || [lsearch -exact $UPLINK $p] >= 0} { log "$c $p: not done (the uplink, or 'unifi apply' is off)"; return }
        log "$c $p"
        if {[string equal $c port-recovery]} { type [list "interface $p" shutdown "no shutdown"]; return }
        if {![info exists POE($p)] || [regexp {off|never} [lindex $POE($p) 0]]} { log "$p has no PoE to cycle"; return }
        type [list "interface $p" "power inline never"]; after 5000; type [list "interface $p" "power inline auto"]
    } else { log "command $c is not supported" }
}
proc start {} {
    global UPLINK LEFT CONTACT BAD NONCE START
    set UPLINK {}; set LEFT ""; set CONTACT ""; set BAD 0; set NONCE 0; set START [clock seconds]
    expr {srand([clock seconds] % 100000 * 7 + 1)}
    load_set; load_state
    read_version; read_poe; read_macs; read_slow; find_uplink
}
proc run {} {
    global SET ST ROUND START
    crypto_init
    start
    if {[string equal [inform_url] ""]} { log "no controller set: type unifi"; return }
    set slow $START; set first 1
    while {[clock seconds] - $START < $ROUND} {
        set began [clock seconds]
        if {[catch {
            load_set
            if {$SET(reset) != $ST(reset)} { set ST(reset) $SET(reset); forget }
            read_ports; read_macs; read_poe
            if {$began - $slow >= 60} { read_slow; find_uplink; set slow $began }
            if {$first && $ST(adopted) && ![string equal $ST(cfg) ""]} { push }     ;# puts back what was changed by hand
            set first 0
            set wait [inform]
        } e]} { contact "problem: $e"; set wait 15 }
        set busy [expr {[clock seconds] - $began}]
        if {$wait > 4 && $wait < 15} { set wait 15 }
        if {$wait < $busy * 3} { set wait [expr {$busy * 3}] }
        if {$wait > 60} { set wait 60 }
        after [expr {$wait * 1000}]
    }
}
proc usage {} {
    puts "unifi status         what the agent is doing"
    puts "unifi plan           what UniFi would change on this switch"
    puts "unifi apply on|off   let UniFi configure this switch"
    puts "unifi uplink <port>  the port towards your network, like Gi1/0/48, or auto"
    puts "unifi controller <address>"
    puts "unifi forget         be adopted again (after removing the switch in UniFi)"
    puts "unifi restart on|off let UniFi restart the switch"
    puts "unifi test           how fast this switch does the encryption"
}
proc show_plan {} {
    global NOTES
    if {[catch {want; have; set steps [plan]} e]} { puts "No plan: $e"; return }
    if {![llength $steps]} { puts "The switch already has all of UniFi's settings." }
    foreach s $steps { puts "\n[lindex $s 0]: [lindex $s 1]"; foreach l [lindex $s 2] { puts "    $l" } }
    foreach n $NOTES { puts "note: $n" }
}
proc console {words} {
    global SET ST SW UPLINK VERSION
    set a [lindex $words 1]
    if {[catch {start} e]} { puts "Problem: $e"; return }
    switch -exact -- [lindex $words 0] {
        status {
            puts "$SW(model), IOS $SW(ios), agent $VERSION"
            puts "controller  [inform_url]"
            puts "adopted     [expr {$ST(adopted) ? "yes" : "no: press Adopt in UniFi"}]"
            puts "uplink      [expr {[llength $UPLINK] ? [join $UPLINK {, }] : "NOT FOUND: set it with unifi uplink <port>"}]"
            puts "UniFi configures this switch: $SET(apply)"
            puts [show? "show logging | include UNIFI:"]
        }
        plan { show_plan }
        apply {
            if {[string equal $a on]} {
                if {![llength $UPLINK]} { puts "First set the uplink: unifi uplink <port>"; return }
                show_plan
                puts "\nUplink: [join $UPLINK {, }]. UniFi's port settings are never put on it."
                puts -nonewline "Let UniFi make these changes, now and from here on? (y/n) "; flush stdout
                if {![string match -nocase y* [string trim [gets stdin]]]} { puts "Nothing changed."; return }
            } elseif {![string equal $a off]} { usage; return }
            set SET(apply) $a; save_set; puts "Done. It takes up to five minutes to begin. Then check with: unifi status"
        }
        uplink {
            if {[string equal $a auto]} { set a "" } else {
                set a [short $a]; if {![info exists SW(idx,$a)] && ![regexp {^Po[0-9]+$} $a]} { puts "No such port: $a"; return } }
            set SET(uplink) $a; save_set; puts "Done."
        }
        controller {
            if {![regexp {^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$} $a]} { puts "Give the controller's IP address, like 192.168.1.10"; return }
            set SET(inform) http://$a:8080/inform; set SET(reset) [expr {$SET(reset) + 1}]; save_set; puts "Done. The switch now has to be adopted (again)."
        }
        forget { set SET(reset) [expr {$SET(reset) + 1}]; set SET(apply) off; save_set; puts "Done. Within five minutes the switch asks to be adopted again." }
        restart { if {[lsearch {on off} $a] < 0} { usage; return }; set SET(restart) $a; save_set; puts "Done." }
        test { crypto_init; set t [clock seconds]; gcm_key 00112233445566778899aabbccddeeff
            set k [clock seconds]; read_ports; set r [clock seconds]
            set text [payload]; gcm_seal 00112233445566778899aabbccddeeff 0123456789abcdef x $text
            puts "key [expr {$k - $t}] s, reading the ports [expr {$r - $k}] s, one report of [string length $text] bytes [expr {[clock seconds] - $r}] s" }
        default { usage }
    }
}
if {![info exists NORUN]} {
    set words {}
    if {[info exists argv]} { set words $argv }
    if {[string equal [lindex $words 0] run]} {
        if {[catch {run} e]} { log "stopped: $e" }
    } else {
        if {![llength $words]} { usage; puts -nonewline "\nunifi "; flush stdout; set words [split [string trim [gets stdin]]] }
        console $words
    }
}
