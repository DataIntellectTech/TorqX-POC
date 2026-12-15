---
name: torqx-stack
description: >
  Assembling a TorqX data-capture stack on kdbx-modules: which processes to
  use (tickerplant, chained TP, RDB, WDB, HDB, gateway, monitor, custom feeds
  and analytics), the settings that wire them together, end of day and
  timezones, traps in custom processes, starting the stack, and testing it
  (restart replay, a real end of day, queries across the roll). Use when
  building or extending a capture stack; use with torqx-app, which covers the
  mechanics.
---

# Assembling a TorqX capture stack

`torqx-app` covers the mechanics (setenv.sh, process.csv, torqx.sh, the settings cascade, custom process files). This skill covers what to put in them for a working stack, and how to test it.

**Compose and configure first.** Write code only where no module does the job, usually feeds, real-time analytics and end-of-day extras. If a module falls short, work around it in the app rather than changing kdbx-modules.

## Before building

- **kdb-x, not kdb+:** the q in `$QCMD` must have `use`. This exits 1 on kdb+:
  ```sh
  echo 'exit $[`fail~@[value;"use";`fail];1;0]' | $QCMD -q
  ```
- **Ports:** pick a free block (`ss -ltn`). The host may be shared.
- **`TORQXSTACKID`** must be unique per stack: torqx.sh keys liveness and log names on it, so two stacks with the same id clash.
- **Logs:** set `TORQXLOGDIR` in `setenv.sh` (e.g. `$dirpath/logs`) so launcher logs aren't in `/tmp`.

## Choosing the processes

| Requirement | proctype | Key settings |
|---|---|---|
| Capture and log every message | `tickerplant`, or `segmentedtp` | `schemafile = "database.q"`; `-t <ms>` in the `extras` column sets the publish batch interval |
| Subscribers that must not load the main TP | `chainedtp`, or `segmentedchainedtp` | see "Chained TP" below |
| Today in memory, survives restart | `rdb` | `tickerplanttypes`, `replaylog = true`; `reloadenabled = true` when a wdb exists |
| Bounded memory, history at end of day | `wdb` | see "WDB" below |
| History, one or more copies | `hdb` | one `hdb.toml` (named by proctype) configures every hdb |
| One query entry point | `gateway` | `backendtypes`, `startupdeps`, `synccallsallowed` |
| Alerts (process down, thresholds) | `monitor` | `configcsv`, `runcheckinterval` |
| Feeds, real-time analytics | custom proctypes | see "Custom processes" below |

- **Classic or segmented TP:** use what the requirement names. `segmentedtp` is TorQ's STP (batching modes, period logs, segmented chaining); the classic `tickerplant` is simpler. If the requirement doesn't say, choose one and say why.
- **Chained TP:**
  - classic: `chainedtp` with `createlogfile = true` (so its subscribers can replay) and `pubinterval = "0D00:00:00"` (tick by tick);
  - segmented: proctype `segmentedchainedtp` with `sctpchainedtp = true`, `sctploggingmode = "create"`, `sctpreplay = true`. **Not `parent` mode:** a subscriber can then replay a message twice (`di/subscriptions/subscriptions.md`).
- **WDB:** `mode = "saveandsort"`, `savedir`, `hdbdir`, `replaylog = true`, `settimer`, `reloadorder = "hdb rdb"`, `hdbtypes`/`rdbtypes`/`gatewaytypes`. Flush thresholds go in `[numtab]` per table; its built-in defaults beat `numrows` for trade and quote. An end-of-day hook is `postreplay:{[hdbdir;pt] ...}` in a `.q` settings file (functions can't go in TOML); it runs after the move into the HDB and before the reloads.
- **HDB `dir`:** a string `dir` must keep its leading colon (`dir = ":hdb"`), or leave the built-in `` `:hdb ``. The directory must exist before the hdb starts, so create it in the start script.
- **Gateway:** sync `getdata`/`syncexec` need `synccallsallowed = true` (default false). With several servers of one type, the second is failover, not load sharing. On connect the gateway asks every backend for `.proc.getattributes[]`; a custom backend without it logs an `"e"` row in its query log, which is harmless.

## process.csv

```
host,port,proctype,procname,startwithall,extras
localhost,31000,tickerplant,tickerplant1,1,-t 100
localhost,31001,rdb,rdb1,1,-c 25 2000
localhost,31002,wdb,wdb1,1,
localhost,31003,hdb,hdb1,1,-c 25 2000
localhost,31004,gateway,gateway1,1,-c 25 2000
```

Rows start in order: tickerplants first, then their subscribers, the gateway after its backends, the monitor last.

## End of day and timezones

Put the roll settings in the app's **`default.toml`**: the tickerplants, the WDB, the gateway (`di.dataaccess`) and anything using `di.eodtime` all read them. For example, a 17:00 New York roll:

```toml
rolltimezone = "America/New_York"
datatimezone = "GMT"            # the tickerplant stamps UTC
rolltimeoffset = "0D17:00:00"   # a string; it becomes a timespan
```

- **Partition D starts at `rolltimeoffset` on D in `rolltimezone`,** so a positive offset labels each day by the date it **starts**.
- **To label a day by the date it ends,** use a negative offset. For example, in FX the day that starts at 17:00 New York on D-1 is trade date D: `rolltimeoffset = "-0D07:00:00"` rolls at the same moment and labels that day D.
- **`getdata` by date uses calendar days, whatever the roll** (`di/dataaccess/dataaccess.md`). With a non-midnight roll, a `starttime`/`endtime` date D gives D 00:00–24:00 UTC, not the trading day D. Query with timestamps, or convert a trading date to its bounds with `di.eodtime` in a small gateway wrapper.
- The WDB starts on the host's local `.z.D` and moves to the tickerplant's date once it subscribes. That's harmless, but expect a stray partition date in its first log lines on a host far from UTC.

## Custom processes

Write them as `torqx-app` shows (`code/processes/<proctype>.q`, a `\d .<proctype>` block, `init[config;deps]`). Also:

- **A global in a q-sql `where` clause resolves at root, not in the block's namespace.** Copy it to a local first: `c:window; select from t where time>c`.
- **TOML gives strings where `.q` settings give symbols.** Normalise with `assym:{[x] $[11h=abs type x;x;`$x]}`.
- **Publishing:** `neg[h](`.u.upd;t;value flip rows)`, with the columns in `database.q` order, less `time` (the tickerplant stamps it). Keep any source timestamp in its own column so latency can be measured.
- **Subscribing:** after `(deps[`servers]`startup)[config]` and `waitfortype`, set the root `upd` (`` @[`.;`upd;:;upd] ``) and the root `.u.end`, then subscribe through `di.subscriptions` with replay on, as `di.torq.proc.rdb` does: ``.sub.subscribe[tabs;syms;1b;1b;first .sub.getsubscriptionhandles[tptype;`;()!()]]``. `upd` gets a table live and a list of columns on replay. Reset in-memory state in `.u.end`.
- **Fast timer jobs:** set `timerlogcall = false`, or every run of the job is written to the query log.

## Monitor

`appconfig/monitorconfig.csv` is pipe-separated: `family|metric|process|query|resultchecker|params|period|runtime`. The built-in checkers are `checkcount`, `queuecheck`, `truefalse` and `resulttrue`; see `di/torq/proc/monitor/monitor.md`.

- **The monitor doesn't log a failed check;** it only writes `checkstatus`. To get alerts in the log, wrap a built-in checker in app code that calls it and logs failures.
- A dead process is noticed through heartbeats. For faster alerts, lower `heartbeatpublishinterval` and `heartbeatcheckinterval` (defaults 30s and 10s). **Tickerplants publish no heartbeats** (`heartbeatexcludetypes`), so add a process-up check in `monitorconfig.csv` for them.

## Starting the stack

- **`torqx.sh start` doesn't wait for init, and `status` only checks the pid.** A process is ready once `` result`procname `` answers over IPC. A small start script should check kdb-x, check the ports are free, create the hdb directory, run `torqx.sh start`, then poll each port until it answers with its procname.
- **Query logs** are on by default (`[querylog]`, into `logs/`). They record each query with `.Q.s1`, which cuts at the console width (79 characters by default), so add `-c 25 2000` to the `extras` of the gateway and its backends to keep `getdata` requests whole. For out/err files in the app, add `[logroll]` with `enabled = true` and `dir = "logs"`.

## Testing a stack

- **Restart replay:** restart a subscriber (RDB, analytics) and compare its counts and state with those before the restart.
- **End of day:** compare the RDB's counts per table and sym before the roll with each HDB's afterwards.
- **A query spanning the roll** should equal the HDB part plus the RDB part, with no duplicates and the right date labels.
- **Failure:** stop a process and check the monitor reports it and the gateway fails over.

**Use a real roll, never a forced one.** `endofday[]` or `setnextroll` moves the tickerplant to the next date early, while the gateway still routes by the clock, so `getdata` misses the RDB's new rows. To get a real roll during a test, either:

- set `rolltimeoffset` a few minutes ahead in a test copy of `default.toml` and restart the stack; or
- shift every process's clock with libfaketime (`FAKETIME=+<seconds>`, `LD_PRELOAD=.../faketime/libfaketime.so.1`), set for **every process and every test client**.

**Timing:** the tickerplant stamps a row on arrival but publishes in batches, so a row stamped just before a snapshot can arrive just after it. Compare "snapshot rows are all in the HDB" rather than exact equality at an instant, and end query ranges a second in the past. On WSL2 the wall clock can step forward by about a second every 30 seconds or so, which looks like latency.
