---
name: torqx-stack
description: >
  Assembling a whole TorqX data-capture stack from a requirement: feed,
  tickerplant (classic or segmented), chained TP, RDB, WDB, HDBs, gateway,
  real-time engine and monitor. Covers choosing the processes, wiring their
  settings, end of day and timezones (including the FX trade date), custom
  feed and RTE processes, starting the stack, and proving it works (restart,
  a real end of day, gateway queries across the roll). Use when asked to build
  a capture system, tick stack or TorQ-style stack on kdbx-modules; use with
  torqx-app, which covers the mechanics.
---

# Assembling a TorqX capture stack

`torqx-app` covers the mechanics (setenv.sh, process.csv, torqx.sh, the settings cascade, custom process files). This skill covers what to put in them for a complete stack, and how to prove it works.

**Compose and configure first.** Write code only where no module does the job: usually the feed, the real-time engine, an end-of-day extra such as a daily summary, and alert logging. Never change kdbx-modules; record any module problem in the README instead.

## Before building

- **kdb-x, not kdb+:** the q in `$QCMD` must have `use`. This exits 1 on kdb+:
  ```sh
  echo 'exit $[`fail~@[value;"use";`fail];1;0]' | $QCMD -q
  ```
- **Ports:** pick a free block (`ss -ltn`). The host may be shared.
- **`TORQXSTACKID`** must be unique per stack: torqx.sh keys liveness and log names on it, so two stacks with the same id clash.
- **The app is a sibling of kdbx-modules** (`TORQXHOME=$dirpath/../kdbx-modules`). Set `TORQXLOGDIR=$dirpath/logs` in `setenv.sh` so launcher logs aren't in `/tmp`.

## Choosing the processes

| Requirement | proctype | Key settings |
|---|---|---|
| Capture and log every message | `tickerplant`, or `segmentedtp` | `schemafile = "database.q"`; `-t 100` in the `extras` column batches every 100ms |
| Analytics must not load the main TP | `chainedtp`, or `segmentedchainedtp` | see "Chained TP" below |
| Today in memory, survives restart | `rdb` | `tickerplanttypes`, `replaylog = true`; `reloadenabled = true` when a wdb exists |
| Bounded memory, history at end of day | `wdb` | see "WDB" below |
| History (N copies for resilience) | `hdb` × N | one `hdb.toml` (named by proctype) configures all of them |
| One query entry point | `gateway` | `backendtypes`, `startupdeps`, `synccallsallowed` |
| Bars, spreads, live state | custom, e.g. `rte` | subscribes to the chained TP |
| Mock or real feed | custom, e.g. `feed` | publishes to the TP |
| Alerts (process down, latency, stale data) | `monitor` | `configcsv`, `runcheckinterval` |

- **Classic or segmented TP:** use what the requirement names. `segmentedtp` is TorQ's STP (batching modes, period logs, segmented chaining); the classic `tickerplant` is simpler. If the requirement doesn't say, choose one and say why in the README.
- **Chained TP:**
  - classic: `chainedtp` with `createlogfile = true` (so its subscribers can replay) and `pubinterval = "0D00:00:00"` (tick by tick);
  - segmented: proctype `segmentedchainedtp` with `sctpchainedtp = true`, `sctploggingmode = "create"`, `sctpreplay = true`. **Not `parent` mode** (TorqX-POC's `sctp1` uses it): a subscriber can then replay a message twice, which double-counts bars (`di/subscriptions/subscriptions.md`).
- **WDB:** `mode = "saveandsort"`, `savedir = "wdb"`, `hdbdir = "hdb"`, `replaylog = true`, `settimer`, `reloadorder = "hdb rdb"`, `hdbtypes`/`rdbtypes`/`gatewaytypes`. Flush thresholds go in `[numtab]` per table; its built-in defaults beat `numrows` for trade and quote. An end-of-day hook is `postreplay:{[hdbdir;pt] ...}` in `wdb1.q` (functions can't go in TOML); it runs after the move into the HDB and before the reloads.
- **HDB `dir`:** leave it at the built-in `` `:hdb ``. A TOML string loses its first character (`"hdb"` mounts `db`), so if you set it, keep the colon: `dir = ":hdb"`.
- **Gateway:** sync `getdata`/`syncexec` need `synccallsallowed = true` (default false). On connect it asks every backend for `.proc.getattributes[]`; a custom backend without it logs an `"e"` row in its query log, which is harmless.

## process.csv

```
host,port,proctype,procname,startwithall,extras
localhost,31000,tickerplant,tickerplant1,1,-t 100
localhost,31001,chainedtp,chainedtp1,1,
localhost,31004,hdb,hdb1,1,
localhost,31005,hdb,hdb2,1,
localhost,31002,rdb,rdb1,1,
localhost,31003,wdb,wdb1,1,
localhost,31006,rte,rte1,1,
localhost,31009,feed,feed1,1,
localhost,31007,gateway,gateway1,1,
localhost,31008,monitor,monitor1,1,
```

The order is the start order: tickerplants first, the gateway after its backends, the monitor last.

## End of day and timezones

Put the roll settings in the app's **`default.toml`**: the tickerplants, the WDB, the gateway (`di.dataaccess`) and anything using `di.eodtime` all read them.

```toml
rolltimezone = "America/New_York"
datatimezone = "GMT"            # the tickerplant stamps UTC
rolltimeoffset = "0D17:00:00"   # a string; it becomes a timespan
```

- **Partition D starts at `rolltimeoffset` on D in `rolltimezone`,** so `"0D17:00:00"` labels each day by its **start** date.
- **FX trade date:** the day that starts at 17:00 New York on D-1 is trade date D. Use **`rolltimeoffset = "-0D07:00:00"`**: it rolls at the same moment and labels the new day D+1. The docs' 17:00 NY examples give the start-date label.
- **`getdata` by date uses calendar days, whatever the roll** (`di/dataaccess/dataaccess.md`). With an FX roll, a `starttime`/`endtime` date D gives D 00:00–24:00 UTC, not trade date D. Query with timestamps, or convert a trade date to its bounds with `di.eodtime` in a small gateway wrapper.
- The WDB starts on the host's local `.z.D` and moves to the tickerplant's date once it subscribes. That's harmless, but expect a stray partition date in its first log lines on a host far from UTC.

## Custom processes (feed, RTE)

Write them as `torqx-app` shows (`code/processes/<proctype>.q`, a `\d .<proctype>` block, `init[config;deps]`). Also:

- **A global in a q-sql `where` clause resolves at root, not in the block's namespace** (`'w` error). Copy it to a local first: `c:window; select from t where time>c`.
- **TOML gives strings where `.q` settings give symbols.** Normalise with `assym:{[x] $[11h=abs type x;x;`$x]}`.
- **Feed:** publish `neg[h](`.u.upd;t;value flip rows)` with the columns in `database.q` order, less `time` (the tickerplant stamps it). Keep exchange time in its own column (e.g. `exchtime`) so latency can be measured.
- **RTE:**
  - after `(deps[`servers]`startup)[config]` and `waitfortype`, set the root `upd` with `` @[`.;`upd;:;upd] `` and the root `.u.end` for end of day;
  - then subscribe through `di.subscriptions` with replay on: `upd` gets a table live, and a list of columns on replay;
  - clear its state in `.u.end`.
- **Fast timer jobs:** set `timerlogcall = false` in `default.toml`. Otherwise every 100ms job is written to the query log (24,000 lines in 22 minutes in one run).
- **`di.simtick`** simulates one whole session per call. For a continuous feed, run it window by window and carry each pair's last price forward. `seed = 0` means don't reseed.

## Monitor

`appconfig/monitorconfig.csv` is pipe-separated: `family|metric|process|query|resultchecker|params|period|runtime`. The built-in checkers are `checkcount`, `queuecheck`, `truefalse` and `resulttrue`; see `di/torq/proc/monitor/monitor.md`.

- **The monitor doesn't log a failed check;** it only writes `checkstatus`. To get alerts in the log, wrap a built-in checker in app code (`code/monitor/`) that calls it and logs failures at error level.
- A dead process is noticed through heartbeats. For alerts within seconds, lower `heartbeatpublishinterval` and `heartbeatcheckinterval` (defaults 30s and 10s).

## Starting the stack

- **`torqx.sh start` doesn't wait for init, and `status` only checks the pid.** A process is ready once `` result`procname `` answers over IPC. A small wrapper script should: check kdb-x, check the ports are free, `torqx.sh start`, then poll every port until each answers with its procname.
- **Query logs** are on by default (`[querylog]`, into `logs/`). They record each query with `.Q.s1`, which cuts at the console width (79 characters by default), so add `-c 25 2000` to the `extras` column of the gateway, RDB and HDB rows to keep `getdata` requests whole. For out/err files in the app, add `[logroll]` with `enabled = true` and `dir = "logs"`.

## Proving it works

Save each check's script under `tests/` and its output under `proof/`.

1. **All processes up, data flowing:** row counts grow in the RDB and RTE; latency is measured as TP time minus exchange time.
2. **Restart the RDB and the RTE:** counts and bars after the replay match those before.
3. **End of day, using a real roll.** RDB counts per table and sym before the roll equal each HDB's; any daily summary matches a separate recalculation from the HDB.
4. **A gateway query spanning the roll** equals the HDB part plus the RDB part, with no duplicates and the right date labels.
5. **Stop one process:** the monitor reports it.
6. **Logs and query logs** exist and have entries.

**Test end of day with a real roll, never a forced one.** `endofday[]` or `setnextroll` moves the tickerplant to the next date early, while the gateway still routes by the clock. Until the scheduled roll, `getdata` sends the RDB's new rows to the HDB and misses them (620 rows in one run). To make a real roll happen during the test, either:

- set `rolltimeoffset` a few minutes ahead in a test copy of `default.toml` and restart the stack; or
- shift every process's clock with libfaketime (`FAKETIME=+<seconds>`, `LD_PRELOAD=.../faketime/libfaketime.so.1`), set for **every process and every test client**.

**Timing in checks:** the TP stamps a row on arrival but publishes in batches, so a row stamped just before a snapshot can arrive just after it. Compare "snapshot rows are all in the HDB" rather than exact equality at an instant, and end gateway ranges a second in the past. On WSL2 the wall clock can step about 1.5s every 30–35s, which shows up as false latency alerts.

## README for the stack

- An architecture diagram, and which module each process uses.
- The code you wrote, and why no module covered it.
- Each check, with its output.
- Problems found in the modules or docs, with `file:line` and the workaround.
