/ end-of-day daily summary, called by wdb1's postreplay hook (appconfig/settings/wdb1.q) once the day's partition
/ is in the hdb and before the hdbs reload: one row per pair per trade date in hdb/dailysummary, a splayed table at
/ the top level of the hdb

.fx.log:use`di.util.log;

.fx.summary:{[db;pt]
  / the summary of trade date pt, read from the sorted trade and quote partitions of hdb db
  p:` sv db,`$string pt;
  s:get ` sv db,`sym;
  t:([]sym:s `long$get ` sv p,`trade`sym;price:get ` sv p,`trade`price;size:get ` sv p,`trade`size);
  q:([]sym:s `long$get ` sv p,`quote`sym;bid:get ` sv p,`quote`bid;ask:get ` sv p,`quote`ask);
  / partitions are sorted by sym then time, so first and last are the open and close
  ts:select open:first price,high:max price,low:min price,close:last price,vwap:size wavg price,
    volume:sum size,tradecount:count i by sym from t;
  qs:select quotecount:count i,avgspread:avg ask-bid by sym from q;
  r:0!ts uj qs;
  :`date xcols update date:pt,volume:0^volume,tradecount:0^tradecount,quotecount:0^quotecount from r;
  };

.fx.writesummary:{[db;pt]
  / append trade date pt to db/dailysummary, or rewrite the table if pt is already there (end of day run again)
  f:` sv db,`dailysummary,`;
  r:.Q.en[db] .fx.summary[db;pt];
  $[()~key f;f set r;pt in exec date from get f;f set (select from get f where date<>pt),r;f upsert r];
  .fx.log[`info][`dailysummary;"saved ",(string count r)," pairs for ",(string pt)," to ",1_string f];
  };

.fx.dailysummary:{[hdbdir;pt]
  / the postreplay hook; a failure is logged and does not stop the end of day reloads
  db:hsym $[10h=type hdbdir;`$hdbdir;hdbdir];
  .[.fx.writesummary;(db;pt);{[pt;e] .fx.log[`error][`dailysummary;"failed for ",(string pt),": ",e]}[pt]];
  };
