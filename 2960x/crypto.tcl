# AES-128-GCM in plain Tcl. IOS contains Tcl 8.3.4 and offers scripts no crypto, and UniFi accepts nothing else from an
# adopted device. The procs doing the work are written out by loops, because a loop inside them costs the switch time.
# Every number is masked to 32 bits, so the same code runs on Tcl 8.3 (32-bit integers) and newer ones.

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

# One block: s0..s3 in, o0..o3 out. This text becomes the body of the procs below.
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
    # GHASH: a table for each of the 16 bytes of a block, so that no shifting is left for the loop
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

# The key in use is kept: making its tables takes longer than using them.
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

# Opening goes in two steps, so that the agent can use the beginning of a long answer while the rest is still closed:
# gcm_check says whether all of it is genuine, gcm_part gives the blocks of 16 bytes from..to-1.
proc gcm_check {hex iv aad data} {
    global gcm
    set size [expr {[string length $data] - 16}]
    if {$size < 1} { error "answer too short" }
    set j [gcm_start $hex $iv]
    binary scan [pad16 [string range $data 0 [expr {$size - 1}]]] I* w
    if {[string compare [gcm_tag $j $aad $w $size] [string range $data $size end]] != 0} { error "answer is not from this controller" }
    return [list $j $w $size]
}
proc gcm_part {open from to} {
    global gcm
    foreach {j w size} $open break
    set d [expr {([lindex $j 3] + $from) & 0xffffffff}]
    set out [binary format I* [aes_ctr $gcm(w) [lreplace $j 3 3 $d] [lrange $w [expr {$from * 4}] [expr {$to * 4 - 1}]]]]
    if {$to * 16 > $size} { set out [string range $out 0 [expr {$size - $from * 16 - 1}]] }
    return $out
}
proc gcm_open {hex iv aad data} {
    set o [gcm_check $hex $iv $aad $data]
    return [gcm_part $o 0 [expr {([lindex $o 2] + 15) / 16}]]
}
