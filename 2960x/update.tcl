# New versions of this agent, from its git repository. dist/versions.txt there has a line for every device: name, version,
# date, size, sha256, md5, file | what is new. Tcl has no encryption that is fit for this, so IOS fetches the files itself,
# over HTTPS and with its own check of the certificate. The MD5 is only there against a damaged download.
#
# Files: flash:unifi2960x.upd   what was found when looking last
#        flash:unifi2960x.try   "<starts> <version>" after an update, "ok" when it worked, "bad <version>" when not
#        flash:unifi2960x.old   the version before. The loader (unifi2960x-run.tcl, see install.tcl) puts it back after three bad starts

set REPO https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/
# its name before; asked when the one above is not there
set FORMER https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/
set DEVICE catalyst-2960x
# who signs certificates for GitHub, as IOS writes it in its own configuration (2960x/build.sh fills this in)
set ROOTS {#ROOTS#}

proc numbers {v} { set n {}; foreach x [split $v .] { scan $x %d i; lappend n $i }; while {[llength $n] < 4} { lappend n 0 }; return $n }
proc newer {a b} { foreach x [numbers $a] y [numbers $b] { if {$x != $y} { return [expr {$x > $y}] } }; return 0 }

proc load_upd {} {
    global UPD FLASH
    catch {unset UPD}
    array set UPD {version 0 size 0 md5 "" pagemd5 "" news "" checked 0 error "" fails 0 night 0 busy 0}
    set t [read_file ${FLASH}unifi2960x.upd]
    if {[regexp {\nend\n$} $t]} { foreach l [split $t "\n"] { if {[regexp {^([a-z0-9]+)=(.*)$} $l x k v]} { set UPD($k) $v } } }
}
proc save_upd {} { global UPD FLASH; set t ""; foreach k [lsort [array names UPD]] { append t "$k=$UPD($k)\n" }; write_file ${FLASH}unifi2960x.upd "${t}end\n"; tell_page }
proc tried {} { global FLASH; return [string trim [read_file ${FLASH}unifi2960x.try]] }

# The version to offer, or nothing.
proc offered {} { global UPD SET VERSION; return [expr {![string equal $SET(update) off] && [newer $UPD(version) $VERSION] ? $UPD(version) : ""}] }

# One file of the repository to the flash. IOS says in words what went wrong, and that is what the page shows.
proc fetch {path to} {
    global SET REPO FORMER ROOTS FLASH
    set base [expr {[info exists SET(source)] ? $SET(source) : $REPO}]
    if {![regexp {^https://([A-Za-z0-9.-]+)/} $base x host]} { error "the address for updates must begin with https://" }
    if {[clock seconds] < 1735689600} { error "the clock of the switch is wrong, so no certificate can be checked. Set it: ntp server pool.ntp.org" }
    set run [show "show running-config"]
    set asks alert; regexp -line {^file prompt (\S+)} $run x asks
    type {{file prompt quiet}}
    set bad [catch {
        if {[string first "crypto pki trustpoint unifi-" $run] < 0} {
            log "the certificates that GitHub is signed with go into the configuration (crypto pki trustpoint unifi-...)"
            write_file ${FLASH}unifi2960x.ca $ROOTS
            show? "copy flash:unifi2960x.ca running-config"
        }
        # without a name server, the addresses that GitHub publishes for this name
        if {[string equal $host raw.githubusercontent.com] && [string first "ip host $host " $run] < 0 && [regexp {Name servers are 255\.255\.255\.255|static mappings} [show? "show hosts"]]} {
            type [list "ip host $host 185.199.108.133 185.199.109.133 185.199.110.133 185.199.111.133"]
        }
        set none {no such file|not found|404}
        foreach from [expr {[string equal $base $REPO] ? [list $REPO $FORMER] : [list $base]}] {
            catch {exec "copy $from$path flash:$to"} out
            if {[regexp {[0-9]+ bytes copied} $out] || ![regexp -nocase $none $out]} break
        }
        if {![regexp {[0-9]+ bytes copied} $out]} {
            set why ""
            foreach l [split $out "\n"] { if {[regexp {^\s*%\s?(\S.*)$} $l x l]} { set why [string trim $l] } }
            if {[regexp -nocase $none $out]} { error "there is no list of versions at that address (yet)" }
            error "the switch could not fetch it. IOS says: [expr {[string length $why] ? $why : [string range [string trim $out] 0 150]}]"
        }
    } e]
    type [list "file prompt $asks"]
    if {$bad} { error $e }
}
proc md5_of {name} { set m ""; regexp {= *([0-9a-fA-F]{32})} [show? "verify /md5 flash:$name"] x m; return [string tolower $m] }

# Updates off: nothing is looked for or installed, whoever asks: the page, UniFi, the clock or the console. The file says it,
# as the setting may have changed since this program began.
proc updates_on {} {
    global FLASH
    if {[regexp {(^|\n)update=off\s*(\n|$)} [read_file ${FLASH}unifi2960x.set]]} { error "updates are off, so nothing is looked for or installed. To turn them on: unifi update offer" }
}

# The page and the agent are two programs: one at a time.
proc alone {what} {
    global UPD
    updates_on
    load_upd
    set ago [expr {[clock seconds] - $UPD(busy)}]
    if {$ago >= 0 && $ago < 280} { error "it is busy with that already" }
    set UPD(busy) [clock seconds]; save_upd
    set bad [catch $what e]
    set UPD(busy) 0; save_upd
    if {$bad} { error $e }
    return $e
}

proc update_look {} {
    global UPD VERSION DEVICE FLASH
    set was $UPD(version)
    if {[catch {
        fetch dist/versions.txt unifi2960x.lst
        set t [read_file ${FLASH}unifi2960x.lst]
        if {![regexp {(^|\n)end\n*$} $t]} { error "the list of versions is not complete" }
        set got 0
        foreach l [split $t "\n"] {
            if {![regexp {^(\S+) ([0-9]+(\.[0-9]+)+) \S+ ([0-9]+) \S+ ([0-9a-f]+) (\S+) \|(.*)$} $l x name v x2 size md5 file news] || [string length $md5] != 32} continue
            if {[string equal $name $DEVICE]} { incr got; set UPD(version) $v; set UPD(size) $size; set UPD(md5) $md5; set UPD(news) [string trim $news] }
            if {[string equal $name $DEVICE-page]} { incr got; set UPD(pagemd5) $md5 }
        }
        if {$got != 2} { error "this switch is not in the list of versions" }
        set UPD(error) ""; set UPD(fails) 0
        if {![string equal $was $UPD(version)] && [newer $UPD(version) $VERSION]} { log "there is a new version of the agent: $UPD(version) (this is $VERSION). $UPD(news)" }
    } e]} { set UPD(error) $e; incr UPD(fails); log "update: $e" }
    set UPD(checked) [clock seconds]
    return $UPD(error)
}

# Puts the new version in the place of this one. The agent that runs sees that, and ends; the loader starts the new one.
proc update_install {} {
    global UPD VERSION FLASH
    if {[string length [set e [update_look]]]} { error $e }
    if {![newer $UPD(version) $VERSION]} { return "This is the newest version." }
    if {[catch {
        if {![string length [read_file ${FLASH}unifi2960x.try]]} { error "this needs the newest install.tcl once: copy it to the switch and run it" }
        log "fetching version $UPD(version)"
        fetch dist/2960x/unifi2960x.tcl unifi2960x.new
        set page [expr {![string equal [md5_of home.html] $UPD(pagemd5)]}]
        if {$page} { fetch dist/2960x/home.html home.new }
        if {![string equal [md5_of unifi2960x.new] $UPD(md5)] || $page && ![string equal [md5_of home.new] $UPD(pagemd5)]} { error "the files do not match the list of versions yet; try again in some minutes" }
        set new [read_file ${FLASH}unifi2960x.new]
        if {![string match "*\nset VERSION $UPD(version)\n*" $new] || [string first "proc console" $new] < 0 || ![info complete $new]} { error "the file is not the agent" }
        if {$page} { set html [read_file ${FLASH}home.new]; if {[string first "</html>" $html] < 0} { error "the file is not the page" } }
        updates_on
        write_file ${FLASH}unifi2960x.old [read_file ${FLASH}unifi2960x.tcl]
        write_file ${FLASH}unifi2960x.try "0 $UPD(version)"
        write_file ${FLASH}unifi2960x.tcl $new
        if {$page} { write_file ${FLASH}home.html $html }
    } e]} { set UPD(error) $e; log "update: $e"; error $e }
    log "version $UPD(version) is in place; it starts within some minutes"
    return "Version $UPD(version) is in place. It starts within some minutes."
}
proc replaced {} { global VERSION; return [expr {[regexp {^[0-9]+ (\S+)$} [tried] x v] && ![string equal $v $VERSION]}] }

# After a round in which all went well: this version works. And when it is time, looking for a newer one: once a day,
# more often after a failure, but not when that goes on.
proc update_round {} {
    global UPD SET VERSION NIGHT PROVEN
    if {![info exists PROVEN]} {
        global FLASH; set PROVEN 1
        set t [tried]
        if {[regexp {^[0-9]+ } $t]} { write_file ${FLASH}unifi2960x.try "ok\n"; tell_page; log "version $VERSION works" }
        if {[regexp {^bad (\S+)$} $t x v] && [string equal $v $UPD(version)] && ![string match "version $v did*" $UPD(error)]} { set UPD(error) "version $v did not work on this switch, so version $VERSION was put back"; save_upd; log "update: $UPD(error)" }
    }
    if {[string equal $SET(update) off]} return
    set ago [expr {[clock seconds] - $UPD(checked)}]
    if {$ago < 0 || $ago > ($UPD(fails) && $UPD(fails) < 6 ? 7200 : 86400)} { catch {alone update_look}; return }
    # by itself: once a night, and never one that has failed here
    if {![string equal $SET(update) auto] || ![string length [offered]] || [string equal [tried] "bad $UPD(version)"] || [clock seconds] - $UPD(night) < 72000} return
    if {[info exists NIGHT] && [clock seconds] - $NIGHT < 600} return
    set NIGHT [clock seconds]
    if {[regexp {(03|04):[0-9][0-9]:[0-9][0-9]} [show? "show clock"]]} { set UPD(night) $NIGHT; catch {alone update_install} }
}
