/ check 3: start before the 17:00 New York roll, under the same clock as the stack. It waits for the roll, takes
/ rdb1's counts of the ending trade date between the tickerplant's end of day and wdb1's reload (rdb1 keeps the day
/ until then), waits for both hdbs to list the date, then compares counts and checks the daily summary
base:"J"$getenv`KDBBASEPORT;
r:hopen base+4; h1:hopen base+2; h2:hopen base+3; tp:hopen base; g:hopen base+8;
/ poll f every 50ms until it returns true
waitfor:{[f] {[f;x] system"sleep 0.05"; f[]}[f]/[not;f[]]};
D:tp".u.d";
roll:g({(use`di.eodtime)[`getpartitionstart] x};D+1);
-1 "trade date ",(string D),", roll at ",(string roll)," UTC; now ",string .z.p;
/ from just before the roll, read rdb1 in a tight loop: its partitions and the day's counts in one call. The last
/ reading that shows both dates is the day as rdb1 held it after the tickerplant's end of day, before wdb1's reload
waitfor {[] .z.p>roll-0D00:00:01};
q:{[roll] (.proc.getattributes[]`partition;select n:count i by sym from trade where time<roll;select n:count i by sym from quote where time<roll)};
reads:{[q;roll;x] x,enlist r(q;roll)}[q;roll]/[{[x] c:count each x[;0]; not (any 2=c) and 1=last c};enlist r(q;roll)];
both:reads where 2=count each reads[;0];
if[not count both;-1 "rdb1 was never seen holding both days; reload too fast for the poll";exit 1];
rc:1_last both;
-1 "tickerplant rolled to ",(string tp".u.d"),"; ",(string count both)," reads of rdb1 holding both days, the last at about ",string .z.p;
waitfor {[] all {[D;h] D in h"@[value;`.Q.pv;`date$()]"}[D] each (h1;h2)};
-1 "hdb1 and hdb2 list ",(string D)," at ",string .z.p;
hq:{[d] (select n:count i by sym from trade where date=d;select n:count i by sym from quote where date=d)};
{[nm;h;rc;D;hq] c:h(hq;D);
  -1 nm," trades per pair match rdb1: ",(string (c 0)~rc 0),", quotes: ",(string (c 1)~rc 1),"  (",(string exec sum n from c 0)," trades, ",(string exec sum n from c 1)," quotes)";
  }[;;rc;D;hq]'[("hdb1";"hdb2");(h1;h2)];
-1 "rdb1 after the reload, rows before the roll: ",string r({[roll] (count select from trade where time<roll)+count select from quote where time<roll};roll);
/ the daily summary against a recalculation from the hdb partition, ordered by time
recalc:{[d]
  t:`sym`time xasc select sym,time,price,size from trade where date=d;
  qq:select sym,bid,ask from quote where date=d;
  a:select open:first price,high:max price,low:min price,close:last price,vwap:size wavg price,volume:sum size,tradecount:count i by sym from t;
  b:select quotecount:count i,avgspread:avg ask-bid by sym from qq;
  0!a uj b};
ds:h1({[d] select from dailysummary where date=d};D);
rs:h1(recalc;D);
-1 "dailysummary rows for ",(string D),": ",string count ds;
show ds;
k:`sym`open`high`low`close`volume`tradecount`quotecount;
a:`sym xasc ds; b:`sym xasc rs;
-1 "dailysummary matches the recalculation: open, high, low, close, volume and counts exact: ",(string (k#a)~k#b),
  "; vwap and avgspread within 1e-12: ",string all 1e-12>abs raze (a`vwap`avgspread)-b`vwap`avgspread;
-1 "hdb2 sees dailysummary: ",string count h2({[d] select from dailysummary where date=d};D);
`:out/eod.result set `D`roll!(D;roll);
exit 0
