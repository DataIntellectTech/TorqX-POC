/ FX market conventions, loaded by every process: the trading week runs from 17:00 New York on Sunday to 17:00
/ New York on Friday

.fx.tz:use`di.tz;

.fx.marketopen:{[p]
  / whether UTC timestamps p fall inside the FX trading week
  l:(.fx.tz`gmttolocal)[`$"America/New_York";p];
  / days since a Saturday: 0 Saturday, 1 Sunday ... 6 Friday
  d:(`date$l) mod 7;
  t:`time$l;
  :not (d=0) or ((d=1) and t<17:00) or (d=6) and t>=17:00;
  };
