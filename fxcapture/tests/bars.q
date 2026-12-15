/ the real-time engine's bars against bars recalculated from rdb1's trades, for complete minutes
base:"J"$getenv`KDBBASEPORT;
r:hopen base+4; e:hopen base+6;
T:0D00:01 xbar .z.p-0D00:00:01;
eb:e({[T] select from bars where time<T};T);
rb:r({[T] select open:first price,high:max price,low:min price,close:last price,volume:sum size,tradecount:count i,
  vwap:size wavg price by sym,time:0D00:01 xbar time from trade where time<T};T);
k:`open`high`low`close`volume`tradecount;
eb:`sym`time xasc 0!eb; rb:`sym`time xasc 0!rb;
if[not (`sym`time#eb)~`sym`time#rb;-1 "bar keys differ";exit 1];

-1 "complete bars before ",(string T),": rte ",(string count eb),", recalculated ",string count rb;
-1 "open, high, low, close, volume, trade count identical: ",(string (k#eb)~k#rb),"; vwap within 1e-9: ",string all 1e-9>abs (eb`vwap)-rb`vwap;
exit 0
