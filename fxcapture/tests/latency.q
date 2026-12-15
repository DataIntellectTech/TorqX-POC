/ check 1: subscribe to tickerplant1 like any downstream process for 30 seconds and measure, per row, the time from
/ the exchange (exchtime) and from the tickerplant's stamp (time) to arrival here
base:"J"$getenv`KDBBASEPORT;
lat:([]tab:`symbol$();n:`long$();fromexch:`timespan$();fromtp:`timespan$());
upd:{[t;x] now:.z.p; `lat insert (t;count x;max now-x`exchtime;max now-x`time)};
h:hopen base;
h(`.u.sub;`;`);
start:.z.p;
/ the first timer tick can fire at once, so report only once 30 seconds have passed
.z.ts:{[]
  if[.z.p<start+0D00:00:30;:()];
  -1 "batches received in 30s: ",string count lat;
  -1 "rows received: ",string exec sum n from lat;
  -1 "exchange to subscriber, per batch worst row: median ",(string `timespan$med lat`fromexch),", 99th pct ",(string (asc lat`fromexch) floor 0.99*count lat),", max ",string max lat`fromexch;
  -1 "tickerplant stamp to subscriber: median ",(string `timespan$med lat`fromtp),", 99th pct ",(string (asc lat`fromtp) floor 0.99*count lat),", max ",string max lat`fromtp;
  exit 0};
\t 1000
