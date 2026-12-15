/ getdata by FX trade date. di.dataaccess reads a date starttime or endtime as a calendar day; .fx.getdata reads it
/ as the FX trade date, 17:00 New York the evening before to 17:00 New York, through the gateway's di.eodtime (the
/ roll settings in default.toml). Timestamps pass through unchanged. Call it as .gw.getdata, sync or async.

.fx.getdata:{[dict]
  / .gw.getdata with date bounds turned into the bounds of those trade dates
  ps:(use`di.eodtime)`getpartitionstart;
  if[-14h=type s:dict`starttime;dict[`starttime]:ps s];
  if[-14h=type e:dict`endtime;dict[`endtime]:-1+ps e+1];
  :.gw.getdata dict;
  };
