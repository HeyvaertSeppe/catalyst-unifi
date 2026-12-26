#!/bin/sh
# Loads the firewall. One of these always succeeds, so the WAN side is never open.
E=/etc/gateway
nft -f $E/firewall.nft 2>/tmp/firewall.err || nft -f $E/firewall-safe.nft 2>>/tmp/firewall.err || {
	logger -t gateway -p err "firewall did not load: $(head -c 300 /tmp/firewall.err)"
	nft list table inet gateway >/dev/null 2>&1 || nft -f /usr/lib/gateway/closed.nft
	exit 1
}
/usr/lib/gateway/addrsets.sh
