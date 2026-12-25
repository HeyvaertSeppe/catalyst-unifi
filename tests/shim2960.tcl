# tclsh tests/shim2960.tcl <script> <port of fake2960.py> <folder as flash:> [words]   - IOS's tclsh, pretended
foreach {script port FLASH} $argv break
set argv [lrange $argv 3 end]; set argc [llength $argv]
append FLASH /
set ios_sock [socket 127.0.0.1 $port]; fconfigure $ios_sock -buffering line
proc ios_ask {args} {
    global ios_sock
    binary scan [join $args \x1f] H* h; puts $ios_sock $h
    set a [binary format H* [gets $ios_sock]]
    if {[string match 1* $a]} { error [string range $a 1 end] }
    return [string range $a 1 end]
}
proc exec {cmd} { return [ios_ask exec $cmd] }
proc typeahead {text} { ios_ask ahead $text }
proc ios_config {args} { return [eval ios_ask conf $args] }
if {[info exists env(ROUND)]} {
    rename after real_after
    proc after {ms} { real_after [expr {$ms / 100}] }
}
if {[info exists env(HOSTS)]} {
    # which addresses take connections on port 8080: {address port-on-this-computer ...}
    rename socket real_socket
    proc socket {h p} { global env; array set at $env(HOSTS); if {![info exists at($h)] || $p != 8080} { error "couldn't open socket: connection refused" }; return [real_socket 127.0.0.1 $at($h)] }
}
source $script
