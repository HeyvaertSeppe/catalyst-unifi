#!/bin/sh
# The light on top while OpenWrt starts, in the place of OpenWrt's own: UniFi's flashing white is amber here, and steady amber means
# started. From there the access point half has the light: blue = adopted and all is well. Red is only for OpenWrt's failsafe mode.
. /lib/functions/leds.sh

A=amber:programming; B=blue:power; R=red:alarm

set_state() {
	[ -e "/sys/class/leds/$A" ] || return 0
	case "$1" in
	preinit|preinit_regular) led_off $B; led_off $R; led_timer $A 500 500 ;;
	done) led_off $B; led_off $R; led_on $A ;;
	failsafe) led_off $A; led_off $B; led_timer $R 50 50 ;;
	upgrade) led_timer $A 500 500; led_timer $B 500 500 ;;
	esac
}
