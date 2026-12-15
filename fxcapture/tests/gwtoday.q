/ rows of the current trade date the gateway returns, against rdb1's own count
base:"J"$getenv`KDBBASEPORT;
g:hopen base+8; r:hopen base+4;
et:.z.p-0D00:00:01;
c:{[g;t;et] count g(`.fx.getdata;`tablename`starttime`endtime!(t;.z.d;et))}[g;;et] each `trade`quote;
rc:r({[et] (count select from trade where time<=et;count select from quote where time<=et)};et);
-1 (string .z.p)," gateway trade/quote ",(" " sv string c),"  rdb1 trade/quote ",(" " sv string rc),"  match: ",string c~rc;
exit 0
