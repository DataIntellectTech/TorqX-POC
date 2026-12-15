#!/bin/bash
# fxcapture: start, stop or show the whole stack with one command.
#   bin/fx.sh start     check kdb-x and the port block, then start every process in process.csv order,
#                       waiting for each to finish its init before the next
#   bin/fx.sh stop      stop every process
#   bin/fx.sh status    torqx.sh status, plus whether each process answers a query
# torqx.sh does the starting and stopping; this script adds the checks and the waits it leaves out.
set -u
cd "$(dirname "$0")/.." || exit 1
source ./setenv.sh

procs() { tail -n +2 "$TORQXAPPCONFIG/process.csv" | cut -d, -f4; }
port() { # process.csv port of $1, with {KDBBASEPORT} expanded
  local p; p=$(awk -F, -v n="$1" '$4==n{print $2}' "$TORQXAPPCONFIG/process.csv")
  p=${p//\{KDBBASEPORT\}/$KDBBASEPORT}; echo $(( p ))
}
# the procname a process reports once di.torq.init has finished, or nothing
ask() { "$QCMD" -q <<<"r:@[{h:hopen(x;1000);r:h\"string result\`procname\";hclose h;r};\`\$\"::$1\";\"\"]; -1 r; exit 0" 2>/dev/null; }

checkkdbx() {
  if ! echo 'exit $[`fail~@[value;"use";`fail];1;0]' | "$QCMD" -q >/dev/null 2>&1; then
    echo "fx.sh: $QCMD is not kdb-x (no use); set QCMD to a kdb-x q" >&2; exit 1
  fi
}

checkports() {
  local busy=0 p n
  for n in $(procs); do
    p=$(port "$n")
    if ss -ltn "( sport = :$p )" | tail -n +2 | grep -q .; then
      echo "fx.sh: port $p for $n is in use; choose another KDBBASEPORT" >&2; busy=1
    fi
  done
  [ $busy = 0 ] || exit 1
}

start() {
  checkkdbx
  checkports
  mkdir -p hdb wdb tplog logs
  local n p i
  for n in $(procs); do
    torqx.sh start "$n" >/dev/null
    p=$(port "$n")
    for i in $(seq 1 120); do
      [ "$(ask "$p")" = "$n" ] && break
      sleep 0.5
    done
    if [ "$(ask "$p")" = "$n" ]; then echo "started $n on $p"
    else echo "fx.sh: $n did not come up; see logs/torqx_${TORQXSTACKID}_$n.log" >&2; exit 1; fi
  done
}

status() {
  torqx.sh status
  local n p r
  printf "\n%-14s %-6s %s\n" PROCESS PORT ANSWERS
  for n in $(procs); do
    p=$(port "$n"); r=$(ask "$p")
    printf "%-14s %-6s %s\n" "$n" "$p" "$([ "$r" = "$n" ] && echo yes || echo no)"
  done
}

case "${1:-}" in
  start) start ;;
  stop) torqx.sh stop ;;
  status) status ;;
  *) echo "usage: bin/fx.sh start|stop|status" >&2; exit 2 ;;
esac
