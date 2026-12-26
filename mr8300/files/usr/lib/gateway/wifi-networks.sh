#!/bin/sh
# After the networks changed: is every Wi-Fi network still in the bridge of its VLAN? If not, start the Wi-Fi again.
n=0
while [ $n -lt 10 ]; do
	bad=
	for i in $(ubus call network.wireless status 2>/dev/null | jsonfilter -e '@[*].interfaces[*].ifname'); do
		[ -e "/sys/class/net/$i" ] && [ ! -e "/sys/class/net/$i/master" ] && bad=$i
	done
	[ -n "$bad" ] || exit 0
	n=$((n + 1)); sleep 1
done
logger -t gateway "the Wi-Fi interface $bad is in no network; starting the Wi-Fi again"
wifi reload
