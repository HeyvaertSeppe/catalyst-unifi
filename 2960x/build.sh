#!/bin/bash
# One file for the switch: the encryption and the agent, without the comments that only cost flash and memory.
set -e
cd "$(dirname "$0")"
mkdir -p ../dist/2960x
{ head -1 agent.tcl; cat crypto.tcl agent.tcl | grep -v '^ *#' | grep -v '^$'; } > ../dist/2960x/unifi2960x.tcl
[ ! -f install.tcl ] || cp install.tcl ../dist/2960x/
ls -l ../dist/2960x
