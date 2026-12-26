# --- Catalyst 3650: the agent is a Python program in Guest Shell, kept going by an EEM applet -------------------------------
proc install_3650 {model v} {
    if {[regexp {Version (0?3\.[0-9.]+[A-Z]*)} $v x old]} { stop "This switch runs IOS-XE $old, which has no Guest Shell. Put IOS-XE 16.12 on it first." }

    puts "\n== Backup of the running configuration: flash:before-unifi.cfg"
    if {![file exists "flash:before-unifi.cfg"]} { run "show running-config | redirect flash:before-unifi.cfg" }

    set port [run "show running-config interface GigabitEthernet0/0"]
    if {![regexp {ip address (\d|dhcp)} $port]} {
        puts "\n== The management port Gi0/0 has no address: asking for one by DHCP"
        ios_config "interface GigabitEthernet0/0" "ip address dhcp" "no shutdown"
    }
    ios_config "lldp run"

    puts "\n== The version for this switch"
    foreach {tar bad} [find unifi3650.tar] break
    if {[string equal $tar ""]} { for {set i 0} {$i < 6 && ![regexp {GigabitEthernet0/0 +[0-9]+\.} [run "show ip interface brief"]]} {incr i} { after 5000 } }
    set tar [agent_file 3650 unifi3650.tar]

    if {![regexp {IOx service[^\n]*: *Running} [run "show iox-service"]]} {
        puts "\n== Starting IOx, this takes a few minutes"
        ios_config "iox"
        for {set i 0} {$i < 40} {incr i} {
            after 10000
            if {[regexp {IOx service[^\n]*: *Running} [run "show iox-service"]]} break
        }
        if {$i == 40} { stop "IOx did not start. See: show iox-service" }
    }
    if {![regexp {ready} [run "guestshell run echo ready"]]} {
        puts "\n== Turning on Guest Shell, this takes a few minutes"
        puts [run "guestshell enable"]
        for {set i 0} {$i < 30} {incr i} {
            if {[regexp {ready} [run "guestshell run echo ready"]]} break
            after 10000
        }
        if {$i == 30} { stop "Guest Shell did not start. See: show app-hosting list" }
    }

    puts "\n== Copying the agent"
    set ctl "guestshell run python /flash/unifi3650/agent/ctl.py"
    set fresh [expr {![file exists "flash:unifi3650/state/config.json"]}]
    if {!$fresh} {
        ios_config "no event manager applet unifi-agent"
        run "$ctl stop"
        run "delete /recursive /force flash:unifi3650/agent"
    }
    run "archive tar /xtract $tar flash:unifi3650"
    remove unifi-get.tar

    puts "\n== Checking what this switch can do"
    set check [run "$ctl check"]
    puts $check
    if {![regexp {IOS access: ok} $check]} { stop "The agent cannot read this switch. Nothing was started; please report the lines above" }
    if {$fresh} { puts [run "$ctl password"] }

    puts "\n== Starting the agent, now and after every reload"
    ios_config "event manager applet unifi-agent authorization bypass" "event timer watchdog time 120 maxrun 100" \
        "action 1.0 cli command \"enable\"" "action 2.0 cli command \"guestshell run python /flash/unifi3650/agent/boot.py\""
    puts [run "guestshell run python /flash/unifi3650/agent/boot.py"]

    puts "\n== Its page takes the place of Cisco's, on port 443"
    set was {}
    foreach l [split [run "show running-config | include ^ip http"] "\n"] { set l [string trim $l]; if {[regexp {^ip http (secure-)?server$} $l]} { lappend was $l } }
    ios_config "no ip http secure-server" "no ip http server"
    set page ""
    for {set i 0} {$i < 6} {incr i} {
        after 5000
        set page [run "$ctl web"]
        if {[regexp {443: ok} $page]} break
    }
    if {[regexp {443: ok} $page] && ![regexp {IOS access: ok} [run "$ctl check"]]} { set page "the agent needs Cisco's web server to be on" }
    set https [regexp {443: ok} $page]
    if {!$https} {
        puts "The page cannot use port 443: $page"
        run "$ctl unweb"
        foreach l $was { ios_config $l }
    }

    set address "the address of Gi0/0"
    regexp {GigabitEthernet0/0 +(\d+\.\d+\.\d+\.\d+)} [run "show ip interface brief"] all address
    if {$https} {
        puts "\nDone. Cisco's page is gone. The new one:  https://$address"
        puts "(the browser warns once about its certificate; if it cannot be opened, use http://$address:8880)"
    } else { puts "\nDone. The page of the switch:  http://$address:8880" }
    puts "The agent looks for your UniFi controller by itself. In UniFi, press Adopt."
    puts "To keep this after a reload, type:  write memory"
}
