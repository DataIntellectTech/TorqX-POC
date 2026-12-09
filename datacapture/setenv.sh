#!/bin/bash
# source this for interactive use; torqx.sh sources it on every call
dirpath="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# framework checkout: kdbx-modules main at or after ae5c346; set TORQXHOME first to use another
export TORQXHOME="${TORQXHOME:-$dirpath/../../kdbx-main}"
export TORQXAPPCONFIG="$dirpath/appconfig"
export TORQXAPPHOME="$dirpath"
export TORQXDATAHOME="$dirpath"
export TORQXSTACKID="datacapture-${USER}"
export KDBTPLOG="$TORQXDATAHOME/tplog"
export QPATH="$TORQXHOME:$HOME/.kx/mod"
export PATH="$TORQXHOME/di/torq/bin:$HOME/.kx/bin:$PATH"
# stp1 adds -t 50 from the extras column in process.csv
export QCMD="q"

# the hdb process mounts this at startup
mkdir -p "$TORQXDATAHOME/hdb"
