#!/bin/bash
# Builds dist/mr8300/ from OpenWrt's official ImageBuilder and unifi-openwrt (GPL-2.0-or-later,
# https://github.com/antoniocosta/unifi-openwrt), both at a fixed version. Needs Linux, Go 1.26+, and: make gawk rsync zstd xz python3
#   ./build.sh
# VERSION is the number that the routers compare with dist/versions.txt; ../release.sh writes both.
#   BUILDER=<folder>  BUILDER0=<folder>  UOW=<folder>     what is already there
set -euo pipefail
cd "$(dirname "$0")"
V=25.12.7; V0=22.03.7; COMMIT=b19a8e0; HERE=$PWD; W=${WORK:-$HERE/build}; T=${TARGET:-ipq40xx}; ST=${SUBTARGET:-generic}; P=${PROFILE:-linksys_mr8300}
O=${OUT:-$HERE/../dist/mr8300}; mkdir -p "$W" "$O"
fetch() {	# version, target, end of the name -> the folder
	local n=openwrt-imagebuilder-$1-${2/\//-}.Linux-x86_64 u=https://downloads.openwrt.org/releases/$1/targets/$2
	if [ ! -d "$W/$n" ]; then
		curl -fsS -o "$W/$n.tar.$3" "$u/$n.tar.$3"
		(cd "$W" && curl -fsS "$u/sha256sums" | grep " \*$n.tar.$3\$" | sha256sum -c >&2 && tar -xf "$n.tar.$3" && rm "$n.tar.$3")
	fi
	echo "$W/$n"
}
image() {	# builder, packages, files, out, log
	make -C "$1" image PROFILE="$P" PACKAGES="$2" FILES="$3" BIN_DIR="$4" > "$W/$5.log" 2>&1 || { tail -30 "$W/$5.log"; exit 1; }
}
BUILDER=${BUILDER:-$(fetch $V "$T/$ST" zst)}; UOW=${UOW:-$W/unifi-openwrt}
[ -d "$UOW" ] || git clone -q https://github.com/antoniocosta/unifi-openwrt "$UOW"

# The access point half: with the changes that all access points here have, and those for a box that is a gateway too
SRC=$W/src; rm -rf "$SRC"; git clone -q "$UOW" "$SRC"; git -C "$SRC" checkout -q $COMMIT
git -C "$SRC" apply "$HERE/../eap245/unifi-openwrt.patch"; git -C "$SRC" apply "$HERE/unifi-openwrt.patch"
F=$W/files; rm -rf "$F"; mkdir -p "$F/usr/bin" "$F/usr/lib/gateway"
cp -r "$SRC/packaging/files/." "$F/"; cp -r files/. "$F/"; cp agent/*.py agent/*.json "$F/usr/lib/gateway/"
C=$F/etc/config/unifi-openwrt
sed -i "s/option enabled '0'/option enabled '1'/; s/option gateway '0'/option gateway '1'/; s/option ssh_port '2222'/option ssh_port '0'/
s/option model 'U7PG2'/option model 'UCXG'/; s|option inform_url '.*'|option inform_url 'auto'|" "$C"
printf "\t# new versions of this software: 'offer' them on the page and in UniFi, 'auto' = install them at night, 'off' = no updates at all\n\toption update 'offer'\n\t# where they are, for a copy of the repository ('' = the one it comes from)\n\toption update_url ''\n" >> "$C"
for x in "enabled '1'" "gateway '1'" "ssh_port '0'" "model 'UCXG'" "inform_url 'auto'" "discovery '0'" "mesh_uplink '0'"; do
	grep -q "option $x" "$C" || { echo "unifi-openwrt's settings changed: no $x"; exit 1; }
done
A=(GOARCH=arm GOARM=7); [ "$T" = x86 ] && A=(GOARCH=amd64)
(cd "$SRC" && env GOTOOLCHAIN=local CGO_ENABLED=0 GOOS=linux "${A[@]}" go build -trimpath -ldflags '-s -w' -o "$F/usr/bin/uow" ./cmd/uow)
echo "$(date -u +%Y.%m.%d) (OpenWrt $V)" > "$F/etc/ap-build"; cp VERSION "$F/etc/ap-version"
[ -z "${MORE:-}" ] || cp -r "$MORE/." "$F/"		# for the tests
chmod 755 "$F/etc/init.d/"* "$F/etc/uci-defaults/"* "$F/usr/bin/"* "$F/usr/sbin/"* "$F/usr/libexec/"* "$F/usr/lib/gateway/"*.sh 2>/dev/null || true
image "$BUILDER" "$(grep -v '^#' packages.txt | tr '\n' ' ') ${EXTRA:-}" "$F" "$W/out" image
[ "$T" = ipq40xx ] || { ls -l "$W/out"; exit 0; }
for k in wpad-mbedtls dnsmasq-full python3-light uboot-envtools ath10k-firmware-qca4019-ct ath10k-firmware-qca9888-ct rpcd-mod-iwinfo ppp-mod-pppoe; do
	grep -q "^$k - " "$W/out"/*.manifest || { echo "$k is not in the image"; exit 1; }
done
! grep -qE "^(firewall4|odhcpd-ipv6only|dnsmasq|wpad-basic-mbedtls) - " "$W/out"/*.manifest || { echo "a package is in the image that has to be out of it"; exit 1; }
cp "$W/out"/*-sysupgrade.bin "$O/mr8300-update.bin"

# The installer: OpenWrt $V0, whose kernel fits in the 3 MB that Linksys's boot loader reads, with the real system in it
BUILDER0=${BUILDER0:-$(fetch $V0 "$T/$ST" xz)}
I=$W/installer; rm -rf "$I"; mkdir -p "$I/usr/share/mr8300"; cp -r installer/. "$I/"
cp "$W/out"/*-factory.bin "$I/usr/share/mr8300/factory.bin"
(cd "$I/usr/share/mr8300" && sha256sum factory.bin > factory.bin.sha256)
image "$BUILDER0" "uhttpd -ppp -ppp-mod-pppoe -wpad-basic-wolfssl -kmod-ath10k-ct -ath10k-firmware-qca4019-ct -ath10k-firmware-qca9888-ct ${EXTRA0:-}" "$I" "$W/out0" installer
cp "$W/out0"/*-factory.bin "$O/mr8300-install.bin"

# What is in it, for whoever wants to know or needs the source (see ../SOURCES.md)
python3 - "$W/out"/*.bom.cdx.json "$W/out"/*.manifest "$F/etc/ap-version" "$W/out0"/*.manifest > "$O/mr8300-components.txt" <<-'END'
	import json, sys
	known = {}
	for c in json.load(open(sys.argv[1]))["components"]:
	    known[c["name"]] = " / ".join(sorted(set(x.get("license", {}).get("name") or x.get("license", {}).get("id") or x.get("expression", "") for x in c.get("licenses", []))))
	def what(name):
	    if name.startswith("ath10k-firmware"):
	        return "Qualcomm Atheros, see licenses/ath10k-firmware.txt"
	    return known.get(name) or known.get(name.rstrip("0123456789")) or known.get(name[:-1].rstrip("0123456789-")) or "see its source"
	print("Every package in this image of version %s: name, version, licence. Where the source is: SOURCES.md\n" % open(sys.argv[3]).read().strip())
	for l in open(sys.argv[2]):
	    name, version = l.split(" - ")
	    print("%-30s %-42s %s" % (name, version.strip(), what(name)))
	print("%-30s %-42s %s" % ("uow (unifi-openwrt, changed)", "b19a8e0 with two patches", "GPL-2.0-or-later; Go and golang.org/x: BSD-3-Clause"))
	print("\n\nThe installer (mr8300-install.bin) is OpenWrt 22.03.7 with the image above in it, and has these packages:\n")
	for l in open(sys.argv[4]):
	    name, version = l.split(" - ")
	    print("%-30s %-42s %s" % (name, version.strip(), what(name)))
END
(cd "$O" && sha256sum *.bin > sha256sums.txt && ls -l)
