#!/bin/bash
# One file for the switch: the encryption and the agent, without the comments that only cost flash and memory.
set -e
cd "$(dirname "$0")"
mkdir -p ../dist/2960x
{ head -1 agent.tcl; cat crypto.tcl snappy.tcl agent.tcl | grep -v '^ *#' | grep -v '^$'; } > ../dist/2960x/unifi2960x.tcl
cp install.tcl unifi-import.js ../dist/2960x/
ls -l ../dist/2960x
