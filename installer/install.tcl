# Project UniFied on a Catalyst switch. On the switch itself, in enable mode:
#     tclsh usbflash0:install.tcl          (or flash:install.tcl)
# It finds out which switch this is - a Catalyst 2960 or 3650, whichever model - and puts the version for that switch on
# it: from the USB stick, else from flash:, else from the project on GitHub. Run it again to repair or update. installer/build.py makes this file.
# IOS has Tcl 8.3.4: no eq, ne, dict or {*}. On a real switch flush fails once ios_config has been used ("bad file number"); so it
# may, and nothing is asked after that.
#PAGE#
#ROOTS#
set REPO https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/
set FORMER https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/

proc ask {q} { puts -nonewline $q; catch {flush stdout}; return [string trim [gets stdin]] }
proc stop {why} { puts "\n!! $why"; error "installation stopped" }
# IOS answers with an error of Tcl when a command is not there: then that is the answer
proc run {cmd} { if {[catch {exec $cmd} out]} { return "FAILED: $out" }; return $out }

# {model, version for it}. In a stack the first model counts: that is the switch this runs on.
proc which {v} {
    set model ""
    foreach rx {{Model number\s*:\s*(WS-C[A-Z0-9+-]+)} {cisco (WS-C[A-Z0-9+-]+)} {(WS-C[A-Z0-9+-]+)} {Model number\s*:\s*(\S+)} {cisco ([A-Z0-9][A-Z0-9-]+) \(}} { if {[regexp -nocase $rx $v x model]} break }
    set model [string toupper $model]
    if {[regexp {^WS-C2960[A-Z]*[-+]} $model]} { return [list $model 2960x] }
    if {[regexp {^WS-C3650-} $model]} { return [list $model 3650] }
    return [list $model ""]
}
# what the name of a model says
proc about {model} {
    if {![regexp {^WS-C[0-9]+[A-Z]*[-+](?:SM-)?[A-Z]?(?:([0-9]+)X)?([0-9]+)([A-Z]*)} $model x fast n kind]} { return "" }
    set t "$n ports, [expr {[string match T* $kind] || [string equal $kind ""] ? "no PoE" : [lsearch {PSQ LC LT} $kind] >= 0 ? "8 of them with PoE" : "with PoE"}]"
    if {[string length $fast]} { append t ", $fast of them up to 10 Gbps" }
    return ": $t"
}

# --- the file for this switch -------------------------------------------------------------------------------------------
proc good {file} {
    if {![file exists $file]} { return 0 }
    if {[string match *.tar $file]} {      # README.md is the last thing in it
        set t [run "archive tar /table $file"]
        return [expr {![regexp -nocase {error|premature|checksum} $t] && ([string first agent/agent.py $t] < 0 || [string first README.md $t] >= 0)}]
    }
    set f [open $file r]; set t [read $f]; close $f
    return [expr {[string first "proc gcm_open" $t] >= 0 && [string first "proc console" $t] >= 0}]
}
# {the first whole one, a damaged one}
proc find {name} {
    set bad ""
    foreach d {usbflash0: usbflash1: flash:} { if {[file exists $d$name]} { if {[good $d$name]} { return [list $d$name $bad] }; set bad $d$name } }
    return [list "" $bad]
}
proc remove {name} { if {[file exists flash:$name]} { catch {exec "delete /force flash:$name"} } }

# One file from GitHub to the flash: "" when it is there, else what IOS says. With the new name of the project first, then the old one.
proc copy_from {path to} {
    global REPO FORMER
    foreach from [list $REPO $FORMER] {
        set out [run "copy $from$path flash:$to"]
        if {[regexp {[0-9]+ bytes copied} $out]} { return "" }
        if {![regexp -nocase {no such file|not found|404} $out]} break
    }
    set why ""
    foreach l [split $out "\n"] { if {[regexp {%\s?(\S.*)$} $l x l]} { set why [string trim $l] } }
    return [expr {[string length $why] ? $why : [string range [string trim $out] 0 150]}]
}
# Gets the newest version for this kind of switch, and gives the name of the file. What was set for it is taken back; only the
# certificates that GitHub is signed with stay (crypto pki trustpoint unifi-...).
proc get_file {kind name} {
    puts "   $name is not on a USB stick or in flash:, so the switch gets it from the project on GitHub..."
    set by "Or put $name next to install.tcl on the USB stick, and run this again. It is on https://github.com/HeyvaertSeppe/project-unified in the folder dist[expr {[string equal $kind 2960x] ? "/2960x" : ""}]"
    if {[clock seconds] < 1735689600} { stop "The clock of the switch is wrong, and without the right time no certificate can be checked. Set it:  ntp server pool.ntp.org\n   $by" }
    set host raw.githubusercontent.com; set ips "185.199.108.133 185.199.109.133 185.199.110.133 185.199.111.133"
    set have [run "show running-config"]
    set asks alert; regexp -line {^file prompt (\S+)} $have x asks
    set mine {}; set back [list "file prompt $asks"]
    if {[string first "ip host $host " $have] < 0 && [regexp {Name servers are 255\.255\.255\.255|static mappings} [run "show hosts"]]} { lappend mine "ip host $host $ips"; lappend back "no ip host $host" }
    ios_config "file prompt quiet"
    foreach l $mine { ios_config $l }
    if {[string first "crypto pki trustpoint unifi-" $have] < 0} {
        set f [open flash:unifi-get.ca w]; puts -nonewline $f $::ROOTS; close $f
        run "copy flash:unifi-get.ca running-config"
        remove unifi-get.ca
    }
    set why [copy_from dist/versions.txt unifi-get.lst]
    if {[string length $why] && [regexp {interface GigabitEthernet0/0\s*\n} $have]} {
        # a 3650 whose way to the internet is the management port, which has a routing table of its own
        set was ""; regexp -line {^ip http client source-interface \S+} $have was
        ios_config "ip http client source-interface GigabitEthernet0/0"
        lappend back [expr {[string length $was] ? $was : "no ip http client source-interface"}]
        if {[string first "ip host vrf Mgmt-vrf $host " $have] < 0} { ios_config "ip host vrf Mgmt-vrf $host $ips"; lappend back "no ip host vrf Mgmt-vrf $host" }
        set why [copy_from dist/versions.txt unifi-get.lst]
    }
    set to unifi-get[file extension $name]; set v ""
    if {![string length $why]} {
        set f [open flash:unifi-get.lst r]; set list [read $f]; close $f
        if {![regexp -line "^catalyst-$kind (\\S+) \\S+ (\[0-9\]+) \\S+ (\[0-9a-f\]+) (dist/\\S+) " $list x v size md5 path]} { set why "the list of versions is not complete" } else {
            set why [copy_from $path $to]
            if {![string length $why] && [string first $md5 [string tolower [run "verify /md5 flash:$to"]]] < 0} { set why "the file did not arrive whole" }
        }
    }
    remove unifi-get.lst
    foreach l $back { catch {ios_config $l} }
    if {[string length $why]} { remove $to; stop "The switch could not get it. IOS says: $why\n   $by" }
    puts "   Version $v, and its checksum is right"
    return flash:$to
}
# the file for this switch, wherever it is
proc agent_file {kind name} {
    foreach {me bad} [find $name] break
    if {[string length $bad]} { puts "   $bad is damaged, so that one is not used" }
    if {[string equal $me ""]} { set me [get_file $kind $name] } else { puts "   $me" }
    return $me
}

#PARTS#
proc install {} {
    puts "\nProject UniFied: this switch in UniFi"
    set v [exec "show version"]
    foreach {model kind} [which $v] break
    if {[string equal $kind ""]} {
        set kind [expr {[regexp -nocase {IOS[- ]XE} $v] ? "3650" : "2960x"}]
        puts "\nThis is [expr {[string length $model] ? "a $model" : "a switch that does not say which model it is"}]. Project UniFied is made for the Catalyst 2960 and 3650."
        puts "The version for the Catalyst [expr {[string equal $kind 3650] ? "3650" : "2960"}] comes closest, but nobody has tried that."
        if {![string match -nocase y* [ask "Go on anyway? (y/n) "]]} { stop "nothing was changed" }
        if {[string equal $model ""]} { set model "this switch" }
    } else {
        puts "\nThis is a $model[about $model].\nSo it gets the version for the Catalyst [expr {[string equal $kind 3650] ? "3650" : "2960"}]."
        if {![string match WS-C2960X-* $model]} { puts "It was not tried on a real switch of this kind yet: have a console cable at hand, and a moment when the network may be down." }
    }
    if {[regexp {\(([0-9]+) bytes free\)} [run "dir flash:"] x free] && [string length $free] < 7} { stop "flash: is full: [expr {$free / 1024}] KB free, and this needs 1 MB. Remove an old image first (dir flash:)" }
    install_$kind $model $v
}
if {[catch {install} problem]} { if {![string equal $problem "installation stopped"]} { puts "\n!! $problem" } }
