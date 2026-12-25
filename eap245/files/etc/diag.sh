#!/bin/sh
# The status light while OpenWrt starts, in the place of OpenWrt's own: UniFi's flashing white is amber here, and steady
# amber means started. From there the agent has the light (green is UniFi's blue).
. /lib/functions/leds.sh

led() { for l in /sys/class/leds/*"$1:status"; do [ -e "$l" ] && { echo "${l##*/}"; return; }; done; }

set_state() {
	amber=$(led amber); green=$(led green)
	[ -n "$amber" ] || return 0
	case "$1" in
	preinit|preinit_regular) led_off "$green"; led_timer "$amber" 500 500 ;;
	done) led_off "$green"; led_on "$amber" ;;
	failsafe) led_off "$green"; led_timer "$amber" 50 50 ;;
	upgrade) led_timer "$amber" 500 500; led_timer "$green" 500 500 ;;
	esac
}
