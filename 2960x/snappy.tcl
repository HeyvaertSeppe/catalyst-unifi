# Snappy, the compression that UniFi's own devices use. A report says nearly the same about every port, and what is
# compressed away need not be encrypted. The text comes with marks (\001) where it pays to cut; they are not sent. It is cut
# there and at commas, and only whole pieces are looked up: comparing characters would cost the switch more than it saves.

proc snap_literal {s} {
    set n [expr {[string length $s] - 1}]
    if {$n < 60} { return [binary format ca* [expr {$n << 2}] $s] }
    return [binary format csa* -12 $n $s]           ;# 61 << 2: the length is in two bytes
}
proc snap_copy {off n} {
    set out ""
    while {$n > 64} { append out [binary format cs -2 $off]; incr n -64 }
    return $out[binary format cs [expr {(($n - 1) << 2) | 2}] $off]
}
# Only this way: UniFi never compresses its answers. Only for plain ASCII. A copy reaches back 65535 characters at most.
proc snappy {marked} {
    regsub -all "\001" $marked "" text
    set size [string length $text]; set out ""
    for {set n $size} {$n > 127} {set n [expr {$n >> 7}]} { append out [binary format c [expr {($n & 127) | 128}]] }
    append out [binary format c $n]
    set lit ""; set at 0; set from 0; set run 0     ;# text still to be written; the place; the copy in progress
    foreach line [split $marked "\001"] {
        set start $at
        if {[info exists seen($line)]} { set pieces [list $line] } else {
            set pieces {}
            foreach p [split $line ,] { lappend pieces $p, }
            set pieces [lreplace $pieces end end [string range $line [expr {[string last , $line] + 1}] end]]
        }
        foreach p $pieces {
            set n [string length $p]
            if {!$n} continue
            if {$run && [string equal [string range $text $from [expr {$from + $n - 1}]] $p]} {
                incr run $n; incr from $n
            } else {
                if {$run} { append out [snap_copy [expr {$at - $from}] $run]; set run 0 }
                if {$n > 3 && [info exists seen($p)] && $at - $seen($p) < 65536} {
                    if {![string equal $lit ""]} { append out [snap_literal $lit]; set lit "" }
                    set from [expr {$seen($p) + $n}]; set run $n
                } else {
                    append lit $p
                    if {[string length $lit] > 30000} { append out [snap_literal $lit]; set lit "" }
                }
            }
            set seen($p) $at; incr at $n
        }
        set seen($line) $start
    }
    if {$run} { append out [snap_copy [expr {$at - $from}] $run] }
    if {![string equal $lit ""]} { append out [snap_literal $lit] }
    return $out
}
