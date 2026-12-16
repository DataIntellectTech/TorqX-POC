#!/bin/bash
# fxcapture environment, sourced by bin/fx.sh and by torqx.sh. Layout as TorqX-POC's setenv.sh.
dirpath="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# the kdbx-modules checkout (framework and modules); never copied into the app
export TORQXHOME="$dirpath/../../kdbx-modules"
export TORQXAPPCONFIG="$dirpath/appconfig"
export TORQXAPPHOME="$dirpath"
export TORQXDATAHOME="$dirpath"
# unique per user, so a shared host can run several stacks
export TORQXSTACKID="fxcapture-${USER}"
# launcher logs go to the project, not /tmp
export TORQXLOGDIR="$dirpath/logs"
# every port in process.csv is {KDBBASEPORT}+N; bin/fx.sh checks the block is free before starting
export KDBBASEPORT="${KDBBASEPORT:-31700}"
export QPATH="$TORQXHOME:$HOME/.kx/mod"

case ":$PATH:" in
  *":$TORQXHOME/di/torq/bin:"*) ;;
  *) export PATH="$TORQXHOME/di/torq/bin:$PATH" ;;
esac

# the q binary must be kdb-x (it must have `use`); bin/fx.sh checks it
if [ -z "${QCMD:-}" ]; then
  QCMD="$HOME/.kx/bin/q"
fi
export QCMD
