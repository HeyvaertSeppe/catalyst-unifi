#!/bin/bash
# Builds the images in dist/eap245/ and dist/eap225/ from OpenWrt's official ImageBuilder and unifi-openwrt (GPL-2.0-or-later,
# https://github.com/antoniocosta/unifi-openwrt), both at a fixed version. Needs Linux, Go 1.26+, and: make gawk rsync zstd python3
#   ./build.sh            EAP245 v3 and v1, EAP225 v4 and v3
# VERSION is the number that the access points compare with dist/versions.txt; ../release.sh writes both.
#   BUILDER=<folder>  UOW=<folder>     what is already there
set -euo pipefail
cd "$(dirname "$0")"
V=25.12.7; COMMIT=b19a8e0; HERE=$PWD; W=${WORK:-$HERE/build}; T=${TARGET:-ath79}; ST=${SUBTARGET:-generic}; OUT=${OUT:-$HERE/../dist}
mkdir -p "$W" "$OUT"
N=openwrt-imagebuilder-$V-$T-$ST.Linux-x86_64; U=https://downloads.openwrt.org/releases/$V/targets/$T/$ST
BUILDER=${BUILDER:-$W/$N}; UOW=${UOW:-$W/unifi-openwrt}
if [ ! -d "$BUILDER" ]; then
	curl -fsS -o "$W/$N.tar.zst" "$U/$N.tar.zst"
	(cd "$W" && curl -fsS "$U/sha256sums" | grep " \*$N.tar.zst\$" | sha256sum -c && tar --zstd -xf "$N.tar.zst" && rm "$N.tar.zst")
fi
[ -d "$UOW" ] || git clone -q https://github.com/antoniocosta/unifi-openwrt "$UOW"
# a copy with the changes for the EAP245 (finding the controller, the web page, WPA Enterprise, meshing in both directions, the two-colour light)
SRC=$W/src; rm -rf "$SRC"; git clone -q "$UOW" "$SRC"; git -C "$SRC" checkout -q $COMMIT; git -C "$SRC" apply "$HERE/unifi-openwrt.patch"
F=$W/files; rm -rf "$F"; mkdir -p "$F/usr/bin"
cp -r "$SRC/packaging/files/." "$F/"; cp -r files/. "$F/"
sed -i "s/option discovery '0'/option discovery '1'/; s/option enabled '0'/option enabled '1'/; s/option mesh_uplink '0'/option mesh_uplink '1'/; s|option inform_url '.*'|option inform_url 'auto'|" "$F/etc/config/unifi-openwrt"
printf "\t# new versions of this software: 'offer' them on the page and in UniFi, 'auto' = install them at night, 'off' = no updates at all\n\toption update 'offer'\n\t# where they are, for a copy of the repository ('' = the one it comes from)\n\toption update_url ''\n" >> "$F/etc/config/unifi-openwrt"
(cd "$SRC" && GOTOOLCHAIN=local CGO_ENABLED=0 GOOS=linux GOARCH=mips GOMIPS=softfloat go build -trimpath -ldflags '-s -w' -o "$F/usr/bin/uow" ./cmd/uow)
echo "$(date -u +%Y.%m.%d) (OpenWrt $V)" > "$F/etc/ap-build"; cp VERSION "$F/etc/ap-version"
chmod 755 "$F/etc/init.d/"* "$F/usr/bin/"* "$F/usr/libexec/"*
P="-wpad-basic-mbedtls wpad-mbedtls -ppp -ppp-mod-pppoe hostapd-utils kmod-nft-bridge kmod-veth usteer tc-tiny kmod-sched-core kmod-ifb lldpd rpcd rpcd-mod-iwinfo ${EXTRA:-}"
for p in ${PROFILES:-tplink_eap245-v3 tplink_eap245-v1 tplink_eap225-v4 tplink_eap225-v3}; do
	make -C "$BUILDER" image PROFILE="$p" PACKAGES="$P" FILES="$F" BIN_DIR="$W/out-$p" > "$W/$p.log" 2>&1 || { tail -30 "$W/$p.log"; exit 1; }
	ls -l "$W/out-$p" | grep -E "bin|img|elf" || true
	[ "$T" = ath79 ] || continue
	for k in rpcd rpcd-mod-iwinfo wpad-mbedtls swconfig dropbear; do
		grep -q "^$k - " "$W/out-$p"/*.manifest || { echo "$p: $k is not in the image"; exit 1; }
	done
	s=${p#tplink_}; s=${s/-/}		# a short name: some versions of TP-Link's page refuse a long one
	O=$OUT/${s%v*}; mkdir -p "$O"
	cp "$W/out-$p"/*-factory.bin "$O/$s-install.bin"; cp "$W/out-$p"/*-sysupgrade.bin "$O/$s-update.bin"
	# what is in it, for whoever wants to know or needs the source (see ../SOURCES.md)
	python3 - "$W/out-$p"/*.bom.cdx.json "$W/out-$p"/*.manifest "$F/etc/ap-version" > "$O/$s-components.txt" <<-'END'
	import json, sys
	known = {}
	for c in json.load(open(sys.argv[1]))["components"]:
	    known[c["name"]] = " / ".join(sorted(set(x.get("license", {}).get("name") or x.get("license", {}).get("id") or x.get("expression", "") for x in c.get("licenses", []))))
	print("Every package in this image of version %s: name, version, licence. Where the source is: SOURCES.md\n" % open(sys.argv[3]).read().strip())
	for l in open(sys.argv[2]):
	    name, version = l.split(" - ")
	    what = known.get(name) or known.get(name.rstrip("0123456789")) or known.get(name[:-1].rstrip("0123456789-"))      # libuci20250120 is libuci
	    print("%-30s %-42s %s" % (name, version.strip(), what or ("Qualcomm Atheros, see licenses/ath10k-firmware.txt" if name.startswith("ath10k") else "see its source")))
	print("%-30s %-42s %s" % ("uow (unifi-openwrt, changed)", "b19a8e0 with eap245/unifi-openwrt.patch", "GPL-2.0-or-later; Go and golang.org/x: BSD-3-Clause"))
	END
	(cd "$O" && sha256sum *.bin > sha256sums.txt && ls -l "$s"-*)
done
