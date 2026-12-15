/ check 3, daily summary part: the summary of the last saved trade date against a recalculation from the hdb
base:"J"$getenv`KDBBASEPORT;
h1:hopen base+2; h2:hopen base+3; tp:hopen base;
D:tp[".u.d"]-1;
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
exit 0
