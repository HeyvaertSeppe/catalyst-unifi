#!/bin/sh
# Makes unifi3650.tar, the one file that goes to the switch.
set -e
cd "$(dirname "$0")"; mkdir -p dist
tar --format=ustar --owner=0 --group=0 --numeric-owner --exclude=__pycache__ --exclude='*.pyc' \
    -cf dist/unifi3650.tar agent LICENSE NOTICE -C 3650 README.md
cp install.tcl dist/; ls -l dist
