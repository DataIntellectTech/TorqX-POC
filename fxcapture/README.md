# fxcapture: a TorQ-style FX tick capture system on kdb-x modules

A client tick architecture for 20 FX pairs: feed → tickerplant → RDB / WDB → two HDBs, with a chained
tickerplant feeding a real-time engine, one gateway in front of everything and a monitor watching it. It is built
from the Data Intellect kdbx-modules, laid out, configured and started the way the TorqX-POC app is.

| | |
|---|---|
| kdbx-modules | `48fe73592cfe39ed38ba957e62b3f95cf1527410` (main, "Di.torq.gateway getdata input checks (#206)"), unmodified |
| TorqX-POC (reference) | `e7b6fb0127d092998d4eba12c9aaba009cace5df` (main, "Merge pull request #17 … torqx-stack-skill"), unmodified |
| q | `~/.kx/bin/q`: kdb-x 5.0 2026.01.22. `bin/fx.sh` refuses to start with a q that has no `use` |
| Ports | `KDBBASEPORT=31700`, processes on 31700–31709. `bin/fx.sh start` checks every one is free first |
| Location | `~/tickdemo-final/fxcapture`, next to `kdbx-modules` and `TorqX-POC` |

```
bin/fx.sh start | stop | status       # the whole stack, one command each
```

## 1. Architecture

```
                         ┌──────────────── tplog/tp<date> (the day's log)
feed1 ──.u.upd──► tickerplant1 (-t 100) ──┬──► rdb1  (today in memory; replays the log on restart)
 (di.simtick)                             ├──► wdb1  (flushes to wdb/ during the day; end of day: sort, move to
                                          │           hdb/, daily summary, reload hdb1+hdb2, then rdb1)
                                          └──► chainedtp1 ──► rte1 (1-minute bars, spreads; replays
                                               (tplog/chainedtp1_<date>)   chainedtp1's log on restart)
hdb1, hdb2 ── both mount hdb/ (date partitions + hdb/dailysummary)
gateway1 ── one entry point: getdata routes by time to rdb1 / hdb1 (hdb2 on failover); bars and spreads from rte1
monitor1 ── process-up, latency and stale-pair checks; heartbeats; alerts in its log
```

| Requirement | How it is met |
|---|---|
| Capture every trade and quote, downstream within ~0.1 s | Classic `tickerplant` batching every 100 ms (`-t 100`); measured median 88 ms, 99th pct 89 ms TP stamp → subscriber (check 1) |
| Keep a record of the day | Tickerplant log `tplog/tp<date>`; rdb1 and wdb1 replay it on restart |
| Analytics must not slow down or risk capture | rte1 subscribes to `chainedtp1`, not to the tickerplant. The tickerplant has only rdb1, wdb1 and chainedtp1 as subscribers |
| Mock feed, 20 pairs, exchange time on every row | `feed1`: `di.simtick` simulates each pair; `exchtime` column; the tickerplant stamps `time` on arrival |
| Today queryable, survives restart | `rdb1` (`replaylog = true`); check 2 |
| Save down through the day, history at close | `wdb1` (`saveandsort`, `[numtab]` flush thresholds), end-of-day sort and move into `hdb/` |
| Two HDBs, both current once the day is saved | `hdb1`, `hdb2` on the same `hdb/`; wdb1 reloads every connected hdb before the rdb drops the day; check 3 |
| One place to query any time range | `gateway1`: `.gw.getdata` (time ranges, routed rdb/hdb), `.fx.getdata` (the same, with FX trade dates), `.gw.syncexec` for bars |
| FX conventions | Trade date = 17:00 New York to 17:00 New York, labelled by the date it ends; roll, save-down, partitions and `getdata` routing all follow it (section 2) |
| Real-time bars and spreads, recovered on restart | `rte1` (custom), replays chainedtp1's log through the same `upd`; check 2 |
| Daily summary at the top of the HDB | `wdb1`'s `postreplay` hook writes `hdb/dailysummary/` (splayed); check 3 |
| Monitoring | `monitor1`: checks in `appconfig/monitorconfig.csv`, heartbeats every 5 s, alerts in its log; check 5 |
| Logs in the project; query logs | `TORQXLOGDIR=logs/`; `di.querylog` (on by default) writes `logs/querylog_<proc>_<date>.log`; check 6 |
| One command to start, stop, show status | `bin/fx.sh start|stop|status` |

## 2. FX conventions

`appconfig/settings/default.toml`, read by every process:

```toml
rolltimezone = "America/New_York"
datatimezone = "GMT"            # the tickerplant stamps time in UTC
rolltimeoffset = "-0D07:00:00"
```

The negative offset rolls at 17:00 New York and labels each trading day by the date it **ends**: the session that
opens 17:00 New York on 14 December is trade date 2026.12.15 (22:00 UTC 14th to 22:00 UTC 15th in winter; di.eodtime
moves it to 21:00 UTC in summer). The tickerplant rolls its log and sends end of day then, so the WDB writes partition
`2026.12.15` holding exactly that session, and the gateway's getdata routing uses the same partition bounds.

Two more conventions are app code:

- **The trading week** (`code/common/fx.q`, `.fx.marketopen`): Sunday 17:00 to Friday 17:00 New York. The feed
  publishes nothing outside it, and the stale-pair check does not alert outside it.
- **Querying by trade date** (`code/gateway/fxgetdata.q`, `.fx.getdata`): di.dataaccess treats a date `starttime`/
  `endtime` as a calendar day (documented), which for FX is the wrong day. `.fx.getdata` turns a date into the bounds
  of that FX trade date through the gateway's own di.eodtime instance, then calls `.gw.getdata`.

## 3. Processes and the modules they use

Built-in process types are kdbx-modules modules started by `di.torq` (via `torqx.sh` and `torqx_init.q`); every process
also gets `di.torq`'s injected `di.util.log`, `di.timer`, `di.torq.handlers` and `di.torq.servers`, plus
`di.clienttracking`, `di.torq.heartbeat`, `di.querylog` and `di.subcut`.

| Process | Proctype → module | Other modules | App config | App code |
|---|---|---|---|---|
| tickerplant1 | `tickerplant` → `di.torq.proc.tickerplant` | `di.pubsub`, `di.tplogmgr`, `di.eodtime`, `di.tz` | `tickerplant1.toml`, `database.q`, `-t 100` | none |
| chainedtp1 | `chainedtp` → `di.torq.proc.chainedtp` | `di.pubsub`, `di.subscriptions` | `chainedtp1.toml` | none |
| rdb1 | `rdb` → `di.torq.proc.rdb` | `di.subscriptions`, `di.tplogmgr`, `di.dbwrite` | `rdb1.toml` | `code/rdb/fxchecks.q` (monitor queries) |
| wdb1 | `wdb` → `di.torq.proc.wdb` | `di.subscriptions`, `di.dbwrite`, `di.merge`, `di.os` | `wdb1.toml`, `wdb1.q` (hook) | `code/wdb/dailysummary.q` |
| hdb1, hdb2 | `hdb` → `di.torq.proc.hdb` | | `hdb.toml` (by proctype, so both) | none |
| gateway1 | `gateway` → `di.torq.proc.gateway` | `di.serverselect`, `di.asyncdispatch`, `di.dataaccess`, `di.eodtime` | `gateway1.toml` | `code/gateway/fxgetdata.q` |
| monitor1 | `monitor` → `di.torq.proc.monitor` | `di.torq.heartbeat`, `di.asyncutil`, `di.html` | `monitor1.toml`, `monitorconfig.csv` | `code/monitor/alerts.q` |
| feed1 | custom `feed` | `di.simtick`, `di.util.cfg` | `feed1.toml` | `code/processes/feed.q` |
| rte1 | custom `rte` | `di.subscriptions`, `di.util.cfg` | `rte1.toml` | `code/processes/rte.q` |
| all | | `di.tz` | `default.toml` | `code/common/fx.q` |

Settings worth noting (all in `appconfig/settings/`):

- `chainedtp1.toml`: tick by tick (`pubinterval = "0D00:00:00"`), `createlogfile = true` so rte1 can replay, and
  `replay = true` + `clearlogonsubscription = true` so that if chainedtp1 itself restarts it rebuilds its log from
  tickerplant1's rather than continuing a log with a gap.
- `rdb1.toml`: `reloadenabled = true`, because wdb1 owns the end-of-day write; rdb1 keeps the day queryable until
  wdb1 has saved it, then drops exactly those rows.
- `wdb1.toml`: `[numtab] trade = 2000, quote = 5000` (TorQ's default `numtab` would otherwise beat `numrows`),
  `settimer = 10`, `reloadorder = "hdb rdb"`.
- `gateway1.toml`: `backendtypes = "rdb hdb rte"`, `startupdeps = "rdb hdb"`, `synccallsallowed = true`.
- `default.toml`: heartbeats every 5 s (defaults 30 s/10 s) so a dead process is flagged in ~10 s; `retry` 10 s;
  `timerlogcall = false` keeps timer jobs out of the query logs.
- `process.csv`: ports as `{KDBBASEPORT}+N`; `-c 25 2000` on the gateway, rdb, hdbs and rte so `.Q.s1` in the query
  logs does not cut queries at 79 characters.

## 4. Code that had to be written, and why no module covers it

About 190 lines of q (excluding comments and blank lines: feed 59, rte 71, dailysummary 22, alerts 17, fxchecks 11,
fx 7, fxgetdata 6), one settings line and one shell script. Style follows `style.md`/`consistency.md` (custom
processes wrap in `\d .<proctype>`, root writes through `@[`.;…]`/`set`, comment after the signature, 2-space indent,
no loops).

| File | What it does | Why no module or setting does it |
|---|---|---|
| `database.q` | trade and quote schema with `exchtime` | an app's schema is always app code |
| `code/processes/feed.q` | mock FX feed: `di.simtick` simulates each pair 10 minutes ahead (Hawkes arrivals, GBM prices, quotes); rows go to the tickerplant when their exchange time passes; prices rounded to 5 dp; nothing sent while the FX market is shut | di.simtick generates a batch for one instrument; nothing turns it into a live, multi-pair publisher. The TorqX-POC `feed.q` is an equity port with no exchange time |
| `code/processes/rte.q` | real-time engine: per-pair 1-minute bars (open, high, low, close, volume, trade count, VWAP, plus turnover to merge VWAP) and latest bid/ask/spread with the 5-minute average spread; subscribes and replays through `di.subscriptions`; resets at end of day; root tables `bars`, `spreads` for the gateway | no module computes real-time analytics; `di.analytics` has no streaming bars. The 5-minute window is measured back from the latest quote, not the wall clock, so a replay gives the same answer |
| `code/wdb/dailysummary.q` + `appconfig/settings/wdb1.q` | at end of day, after the move and before the reloads, reads the sorted trade and quote partition and writes one row per pair to `hdb/dailysummary/` (splayed, enumerated against `hdb/sym`); appends, or rewrites if the date is already there; a failure is logged and does not stop the reloads | wdb1's `postreplay` hook is the place for end-of-day extras but has no built-in summary; the hook must be a `.q` setting because TOML cannot hold functions |
| `code/monitor/alerts.q` | a 2 s timer job logs each check that newly fails as `ERROR [alert] ALERT …`, and its recovery; result checker `nonelisted` (fail and name what a check returned) | `di.torq.proc.monitor` records results in `checkstatus` but does not log failures (documented in the torqx-stack skill); no built-in checker can name the stale pairs |
| `code/rdb/fxchecks.q` | `.fx.maxlatency[window]` (largest `time-exchtime` in ms over recent rows, found by binary search) and `.fx.stalepairs[age]` | the monitor runs a query you supply; these are the app's queries |
| `code/common/fx.q` | `.fx.marketopen`: the FX trading week, via `di.tz` | no module knows FX market hours; di.eodtime knows the daily roll, not the week |
| `code/gateway/fxgetdata.q` | `.fx.getdata`: date bounds → FX trade-date bounds, then `.gw.getdata` | di.dataaccess documents that dates are calendar days whatever the roll |
| `bin/fx.sh` | checks kdb-x and the port block, creates `hdb/`, starts each process in `process.csv` order and waits until it answers `result\`procname` before the next; `stop`; `status` (torqx.sh status plus "answers a query") | `torqx.sh start` neither waits for init nor checks ports, and `torqx.sh status` only checks the pid |
| `setenv.sh`, `deps.toml` | as TorqX-POC's, plus `TORQXLOGDIR`, `KDBBASEPORT`, `QCMD` | standard app files |

Test scripts are in `tests/` (`flow.q`, `latency.q`, `snap.q`/`compare.q`, `bars.q`, `gwtoday.q`, `eod.q`,
`summary.q`, `span.q`, `hist.q`); their recorded output is in `tests/out/`.

## 5. Checks and results

**How the end of day was run.** The skill guidance is to use a real roll, not `endofday[]`, because a forced roll
leaves the gateway routing by the clock. The stack was therefore started from empty with every process (and every test
client) under libfaketime, the clock shifted so it started at **21:44:00 UTC (16:44 New York)** on 15 December:

```
export LD_PRELOAD=/usr/lib/x86_64-linux-gnu/faketime/libfaketimeMT.so.1 FAKETIME=+<seconds>s   # tests/out/faketime.env
```

so the real FX roll at 17:00 New York (22:00 UTC) arrived 16 minutes in, with the production settings unchanged.
All times below are on that clock.

### Check 1 — all processes up, data flowing ≥ 5 minutes ✅

`bin/fx.sh start` started all ten processes in order and each answered a query (`tests/out/check1_start.txt`).
Sampled every minute (`tests/flow.q`, `tests/out/check1_flow.txt`):

```
21:45:09 tp msgs  1772 | chainedtp msgs 1087 | rdb trade/quote  890  2928 | wdb in memory  890 2928 on disk    0     0 | rte bars  40 pairs 20
21:46:12 tp msgs  3482 | chainedtp msgs 2142 | rdb trade/quote 1827  5885 | wdb in memory 1827  496 on disk    0  5389 | rte bars  60 pairs 20
21:47:14 tp msgs  5160 | chainedtp msgs 3198 | rdb trade/quote 2703  8693 | wdb in memory  590 3304 on disk 2113  5389 | rte bars  80 pairs 20
21:48:18 tp msgs  6847 | chainedtp msgs 4252 | rdb trade/quote 3577 11564 | wdb in memory 1464 1146 on disk 2113 10418 | rte bars 100 pairs 20
21:49:21 tp msgs  8554 | chainedtp msgs 5301 | rdb trade/quote 4523 14494 | wdb in memory  276 4076 on disk 4247 10418 | rte bars 120 pairs 20
21:50:25 tp msgs 10209 | chainedtp msgs 6320 | rdb trade/quote 5371 17316 | wdb in memory 1124 1834 on disk 4247 15482 | rte bars 140 pairs 20
```

6.5 minutes of flow; wdb1's memory + disk equals rdb1's count every time, and its memory stays under the `[numtab]`
thresholds. Latency, from a test subscriber on tickerplant1 for 30 s (`tests/latency.q`, 495 batches, 1757 rows):

```
exchange to subscriber, per batch worst row: median 0D00:00:00.121, 99th pct 0D00:00:00.139, max 0D00:00:01.854
tickerplant stamp to subscriber:             median 0D00:00:00.088, 99th pct 0D00:00:00.089, max 0D00:00:01.809
```

The ~1.8 s maxima are not the stack: this WSL2 host's wall clock steps forward 1.8–2.1 s about every 33 s (measured
against `/proc/uptime` with no faketime: `wall step 1.82s` at 15:08:17, `2.08s` at 15:08:52). A row stamped just
before a step is "received" 1.8 s later. The latency check sees the same steps (check 5).

### Check 2 — restart rdb1 and rte1: counts and bars match ✅

`tests/out/check2.txt`. Snapshot at 21:50:37 (rows stamped before a cut-off 1 s in the past; bars wholly before it),
`torqx.sh restart rdb1; torqx.sh restart rte1`, then the same snapshot again:

```
rdb trades per pair match: 1  (5522 before, 5522 after)
rdb quotes per pair match: 1  (17822 before, 17822 after)
rte complete bars match exactly: 1  (120 before, 120 after)
```

rdb1 replayed 10591 messages from `tplog/tp2026.12.15`; rte1 replayed 6578 from `tplog/chainedtp1_2026.12.15` and
rebuilt 140 bars. The bars are compared with `~` (bit-identical, VWAP included). Separately, the bars match a
recalculation from rdb1's raw trades (`tests/bars.q`): open, high, low, close, volume, count identical; VWAP within 1e-9.

The same run shows a gateway problem (section 6, item 1): for ~8 s after the restart `.fx.getdata` for today
returned **0 rows and no error**, then matched rdb1 once the gateway reconnected:

```
21:50:40 gateway trade/quote 0 0        rdb1 trade/quote 5549 17915  match: 0
21:50:45 gateway trade/quote 0 0        rdb1 trade/quote 5636 18141  match: 0
21:50:48 gateway trade/quote 5670 18273 rdb1 trade/quote 5670 18273  match: 1
```

### Check 3 — end of day ✅

`tests/eod.q`, started at 21:51 (`tests/out/check3_eod.txt`, `check3_summary.txt`). From one second before the roll
it read rdb1 in a tight loop; the last read showing both dates (after the tickerplant's end of day, before wdb1's
reload) is rdb1's day as it held it at the roll:

```
trade date 2026.12.15, roll at 2026.12.15D22:00:00.000000000 UTC
tickerplant rolled to 2026.12.16; 73 reads of rdb1 holding both days, the last at about 22:00:00.0836
hdb1 and hdb2 list 2026.12.15 at 22:00:00.0845
hdb1 trades per pair match rdb1: 1, quotes: 1  (13032 trades, 42848 quotes)
hdb2 trades per pair match rdb1: 1, quotes: 1  (13032 trades, 42848 quotes)
rdb1 after the reload, rows before the roll: 0
dailysummary rows for 2026.12.15: 20
dailysummary matches the recalculation: open, high, low, close, volume and counts exact: 1; vwap and avgspread within 1e-12: 1
hdb2 sees dailysummary: 20
```

The recalculation sorts each pair's trades by time and recomputes from the HDB partition with independent code.
The whole end of day (flush, sort, move, summary, reload of both HDBs and rdb1, gateway `reloadstart`/`reloadend`)
took 49 ms (wdb1 log, 22:00:00.034 → 22:00:00.083). On disk: `hdb/2026.12.15/{trade,quote}`, `hdb/sym`,
`hdb/dailysummary/` (columns `date sym open high low close vwap volume tradecount quotecount avgspread`), which both
HDBs mount alongside the partitioned tables. Part of the summary:

```
date       sym    open    high     low      close    vwap      volume    tradecount quotecount avgspread
2026.12.15 EURUSD 1.085   1.0852   1.08455  1.08469  1.084866  730419737 730        2183       4.584059e-05
2026.12.15 USDJPY 151.2   151.3721 151.1979 151.3658 151.2938  652781471 644        2152       0.0063898
```

### Check 4 — a gateway query across the roll returns every row once ✅

`tests/span.q` asks the gateway (`.gw.getdata`) for every trade and every quote from 21:40 to 2 s ago, and compares
them row for row with what the tickerplant logged in `tplog/tp2026.12.15` and `tplog/tp2026.12.16`
(`tests/out/check4.txt`, run 13 s and again 90 s after the roll):

```
getdata from 2026.12.15D21:40:00 to 2026.12.15D22:01:30.755, across the roll at 2026.12.15D22:00:00
trade: gateway rows 14293, tickerplant log rows 14293, duplicates 0, identical to the log: 1
trade: rows per date 2026.12.15 2026.12.16!13032 1261
trade: every row on the right trade date: 1
quote: gateway rows 46861, tickerplant log rows 46861, duplicates 0, identical to the log: 1
quote: rows per date 2026.12.15 2026.12.16!42848 4013
quote: every row on the right trade date: 1
```

By FX trade date through `.fx.getdata`, and the bars from rte1 through the gateway:

```
date      | trades volume      vwap          sym    time                         | open    high    low     close   volume   tradecount vwap
2026.12.15| 13032  12967319019 38.63194      EURUSD 2026.12.15D22:00:00.000000000| 1.08476 1.08476 1.08464 1.08472 51766372 41         1.084711
2026.12.16| 1279   1217396756  40.83708      EURUSD 2026.12.15D22:01:00.000000000| 1.08477 1.08493 1.08477 1.08493 24415258 22         1.084848
```

### Check 5 — stop a process: the monitor reports it ✅

`torqx.sh stop hdb1` at 22:00:24 (`tests/out/check5.txt`). New monitor log lines:

```
22:00:28.607 [WARN]  [runcheck] no handle connection to hdb1 for checkid 5
22:00:30.308 [ERROR] [alert] ALERT process.up on hdb1: no handle connection
22:00:31.607 [INFO]  [heartbeat] processtype hdb, processname hdb1 has not heartbeated since 22:00:23.800 and has status WARNING
22:00:36.707 [ERROR] [heartbeat] processtype hdb, processname hdb1 has not heartbeated since 22:00:23.800 and has status ERROR
```

While hdb1 was down the gateway served the 13032 trades of trade date 2026.12.15 from hdb2 (`hdb query answered by
hdb2`); after `torqx.sh start hdb1`: `22:01:10 [INFO] [alert] recovered process.up on hdb1`.

The other alerts, also in the monitor log:

- **Stale pairs** (`tests/out/check5_stale.txt`): with feed1 stopped at 22:03:34, at 22:04:44 —
  `ALERT staleness.pairs on rdb1: stalepairs: AUDJPY, AUDNZD, … USDSGD` (all 20; 60 s threshold, 10 s check period);
  `recovered staleness.pairs on rdb1` 10 s after feed1 restarted.
- **Latency** above 1 s: `ALERT latency.feedtotp on rdb1: variable latencyms has count of 1760 but should be less
  than 1000`, then `recovered` 10 s later. In this run it fired every ~32 s, each time with 1.8–2.0 s: the host clock
  steps described in check 1. The alert is right about the data; on a host with a steady clock it would be quiet.
- rdb1 and rte1 restarts in check 2: `ALERT process.up on rdb1 / rte1`, then `recovered`.

### Check 6 — logs and query logs in `logs/`, with entries ✅

`tests/out/check6.txt`. `logs/` holds one launcher log per process (`torqx_fxcapture-dexter_<proc>.log`, 18–161
lines) and one query log per process that has one (`querylog_<proc>_2026.12.15.log`; gateway1 493 lines, rdb1 5251,
hdb1 416, hdb2 410). The tickerplant and chained tickerplant have query logging off, as TorQ's do. Queries run as
user `analyst1`:

```
logs/querylog_gateway1_2026.12.15.log   time|duration|event|status|user|query
22:01:17.922583341|0D00:00:00.000400318|`pg|"c"|`analyst1|"(`.fx.getdata;`tablename`starttime`endtime`aggregations`grouping!(`trade;2026.12.15;2026.12.16;,`n`count`i;`date))"
22:01:17.924748302|0D00:00:00.000048306|`pg|"c"|`analyst1|"(`.gw.syncexec;\"select from bars where sym=`EURUSD\";`rte)"
logs/querylog_rdb1_2026.12.15.log
22:01:17.925809555|0D00:00:00.000051071|`pg|"c"|`analyst1|"select vwap:size wavg price by sym from trade"
logs/querylog_hdb2_2026.12.15.log
22:01:17.927575466|0D00:00:00.001535504|`pg|"c"|`analyst1|"select from dailysummary"
```

Each query has a "b" (before) and "c" (complete) or "e" (error) row with the user, handle, duration, memory and size.

## 6. Problems found in the modules and their documentation

None of these needed a change to kdbx-modules; the workaround, where one was needed, is in the app.

1. **Gateway getdata silently returns partial data when a backend is down.** After an rdb1 restart, `.gw.getdata` /
   `.fx.getdata` for today returned 0 rows and no error for ~8 s, until `di.torq.servers` reconnected (the `retry`
   period) and the gateway re-registered rdb1 (check 2). A client cannot tell a short answer from an empty market.
   It should error, or hold the request, when a partition's backend type has no active server. Not worked around;
   lowering `retry` shortens the window.
2. **The monitor does not log failed checks.** `di.torq.proc.monitor` writes `checkstatus` only, so "alert in the log"
   needs app code (`code/monitor/alerts.q`). Documented in the torqx-stack skill but not in `monitor.md`.
3. **Heartbeat WARNING status is logged at INFO.** `di.torq.heartbeat`'s `warn` writes through `log[`info]`, so a
   process in WARNING appears as `[INFO]` (check 5). ERROR is logged at ERROR.
4. **getdata dates are calendar days whatever the roll** (documented in `dataaccess.md` and `gateway.md`). For FX that
   is the wrong day, so `.fx.getdata` converts trade dates with di.eodtime's `getpartitionstart`. A `tradedate` option
   in di.dataaccess would remove this.
5. **No `VERSION` file in `di.simtick`, `di.tz`, `di.timer` or `di.querylog`**, which `consistency.md` requires, so
   `deps.toml` cannot pin them and `di.torq.depcheck` cannot check them.
6. **An empty HDB is left out of getdata.** Before the first end of day `.Q.pv` does not exist, so the hdbs advertise
   no partition and the gateway logs `left out of getdata as they advertise no partition: hdb`. Correct, but a
   startup warning on every new install; worth a note in `gateway.md`.
7. **Backend query logs show the gateway's user.** The gateway runs client queries on the rdb/hdb as itself (without
   `permissioned`), so only gateway1's query log has the end user; and for deferred-sync calls (`getdata`,
   `syncexec`) its duration is the dispatch time, not the time to answer, because `di.querylog` times the handler,
   which returns before the backends reply.
8. **`.Q.s1` truncation in query logs** at 79 characters unless the process has `-c`; the skill documents it, the
   `torq.md` query-logging section does not.
9. **Doc drift seen while building:** the TorqX-POC README and torqx-app skill say a backend restarted after the
   gateway "is not routed to until the gateway re-registers its backends" and show a manual `.gw.reload` —
   here it was re-registered automatically within `retry` (it is item 1 that bites). The skill also says `torq.md`
   lists only `hdb` in the builtin registry; at this commit `torq.md` is correct (it lists all of them, `monitor` included).

Not module problems, but traps met while writing the app, worth knowing:

- In a `\d .ns` custom process file, globals used in a q-sql `select`/`where` resolve at root, while `from t` resolves
  in the namespace (verified: `select from tb where a>lim` signals `'lim`). The feed takes its rounding function as a
  local for this reason.
- `trim` and `over` are q keywords; using them as names fails the load with `'assign` / `'over`.
- In this kdb-x build the first `.z.ts` tick fires straight after `\t` is set, so a test that exits on its first
  tick exits at once.

## 7. Limitations

- **Bars are not kept after the roll.** rte1 clears `bars` and `spreads` at end of day; history is in the HDB's raw
  data and `dailysummary`, not as stored bars.
- **If chainedtp1 restarts during the day,** it rebuilds its log from tickerplant1's, but rte1 resubscribes without
  replaying, so rte1 misses what arrived while chainedtp1 was down until rte1 is restarted too.
- **Stale-pair check** covers pairs that have ticked today in rdb1, not a configured universe; a pair that never ticks
  all day is not reported.
- **Weekends:** the feed is silent outside the FX week and di.eodtime still rolls daily, so Saturday and Sunday trade
  dates get no data; whether wdb1 writes empty partitions for them was not tested here (the test day is a Tuesday).
- **Faketime:** the results were produced under libfaketime; production use runs on the real clock with no change.
