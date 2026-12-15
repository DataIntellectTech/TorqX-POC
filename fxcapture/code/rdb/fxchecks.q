/ queries the monitor runs on the rdb (appconfig/monitorconfig.csv)

.fx.maxlatency:{[w]
  / the largest feed-to-tickerplant latency (time-exchtime) of the trades and quotes stamped in the last w, in ms
  st:.z.p-w;
  l:{[t;st] exec max time-exchtime from t where i>=t[`time] binr st}[;st] each (trade;quote);
  :0^(`long$max l) div 1000000;
  };

.fx.stalepairs:{[age]
  / the pairs seen today whose last trade or quote is older than age; none while the FX market is shut
  if[not .fx.marketopen .z.p;:`symbol$()];
  st:.z.p-age;
  l:(select tt:last time by sym from trade) uj select qt:last time by sym from quote;
  :exec sym from l where st>tt|qt;
  };
