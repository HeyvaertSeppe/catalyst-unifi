#!/bin/sh
# Makes unifi3650.tar, what goes on a Catalyst 3650, and the installer.
set -e
cd "$(dirname "$0")"; mkdir -p dist
tar --format=ustar --owner=0 --group=0 --numeric-owner --exclude=__pycache__ --exclude='*.pyc' \
    -cf dist/unifi3650.tar agent LICENSE NOTICE -C 3650 README.md
installer/build.py; ls -l dist
