#!/bin/sh
# OpenVPN calls this with a file holding the user name and the password.
{ IFS= read -r u; IFS= read -r p; } < "$1"
[ -n "$u" ] && [ -n "$p" ] || exit 1
u=$u p=$p awk 'BEGIN { FS = "\t"; ok = 1 } $1 == ENVIRON["u"] && $2 == ENVIRON["p"] { ok = 0 } END { exit ok }' /etc/gateway/vpn-users
