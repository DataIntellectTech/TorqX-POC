/ rte: the real-time engine. Subscribes to trade and quote through the chained tickerplant and keeps, per pair,
/ 1-minute trade bars (root table bars) and the latest bid, ask and spread with the average spread over a
/ trailing window (root table spreads). On a restart it replays the chained tickerplant's log of the day through
/ the same upd, so its state is what it would have been with no restart. The gateway queries the root tables.

\d .rte

cfg:use`di.util.cfg;

barschema:([sym:`symbol$();time:`timestamp$()]
  open:`float$();high:`float$();low:`float$();close:`float$();volume:`long$();tradecount:`long$();vwap:`float$();turnover:`float$());
spreadschema:([sym:`symbol$()] time:`timestamp$();bid:`float$();ask:`float$();spread:`float$();avgspread:`float$());

barsize:0D00:01;                                           / bar width
window:0D00:05;                                            / trailing window of the average spread
replaying:0b;                                              / set while the log replays
recent:([]time:`timestamp$();sym:`symbol$();spread:`float$());   / quote spreads, at least the last window

updtrade:{[x]
  / fold a batch of trades into the bars: the open is kept, high and low widen, the close moves on
  bs:barsize;
  b:select open:first price,high:max price,low:min price,close:last price,volume:sum size,tradecount:count i,
    turnover:sum price*size by sym,time:bs xbar time from x;
  n:value b;
  o:(get`bars) key b;
  r:([]open:n[`open]^o`open;high:n[`high]|o`high;low:n[`low]&n[`low]^o`low;close:n`close;
    volume:n[`volume]+0^o`volume;tradecount:n[`tradecount]+0^o`tradecount;turnover:n[`turnover]+0^o`turnover);
  r:select open,high,low,close,volume,tradecount,vwap:turnover%volume,turnover from r;
  @[`.;`bars;upsert;(key b)!r];
  };

updquote:{[x]
  / take the latest quote of each pair, and keep its spreads for the trailing average
  q:select time,sym,bid,ask,spread:ask-bid from x;
  @[`.;`spreads;upsert;select last time,last bid,last ask,last spread by sym from q];
  recent::recent,select time,sym,spread from q;
  prune[];
  if[not replaying;refresh[]];
  };

prune:{[]
  / drop spreads older than the window once they are a window behind, so the cost is spread over many updates
  st:(last recent`time)-window;
  if[(first recent`time)<st-window;recent::select from recent where time>st];
  };

refresh:{[]
  / the average spread of each pair over the window back from the latest quote, so a replay gives the same answer
  st:(last recent`time)-window;
  a:select avgspread:avg spread by sym from recent where time>st;
  @[`.;`spreads;{[s;a] (delete avgspread from s) lj a};a];
  };

upd:{[t;x]
  / root upd for live updates (tables) and the log replay (lists of columns)
  if[not t in `trade`quote;:()];
  x:$[98h=type x;x;flip cols[get t]!x];
  $[t=`trade;updtrade x;updquote x];
  };

reset:{[]
  / empty the state, at start-up and at the end of the day
  @[`.;`bars;:;barschema];
  @[`.;`spreads;:;spreadschema];
  recent::0#recent;
  };

endofday:{[d]
  / the chained tickerplant's end of day: the bars and spreads start again for the new trade date
  logdep[`info][`rte;"end of day ",(string d),": ",(string count get`bars)," bars cleared"];
  reset[];
  };

init:{[config;deps]
  / connect to the chained tickerplant, then subscribe and replay its log through upd
  logdep::deps`log;
  barsize::(cfg`astimespan)[`second;config`barsize];
  window::(cfg`astimespan)[`second;config`spreadwindow];
  reset[];
  svc:deps`servers;
  (svc`startup)[config];
  tpt:first (cfg`assym) config`tickerplanttypes;
  timeout:$[`tpwaittimeout in key config;"j"$config`tpwaittimeout;30000];
  if[not (svc`waitfortype)[tpt;timeout;500];'"rte: no ",(string tpt)," within ",(string timeout),"ms"];
  @[`.;`upd;:;upd];
  set[`.u.end;endofday];
  / what the gateway is told this process holds
  set[`.proc.getattributes;{[] enlist[`tables]!enlist`bars`spreads}];
  (use`di.subscriptions)[`init][config;deps];
  replaying::1b;
  .sub.subscribe[`trade`quote;`;1b;1b;first .sub.getsubscriptionhandles[tpt;`;()!()]];
  replaying::0b;
  if[count recent;refresh[]];
  logdep[`info][`rte;"subscribed to ",(string tpt),"; replayed ",(string count get`bars)," bars"];
  };

\d .
