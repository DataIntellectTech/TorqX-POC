/ rows of the previous trade date the gateway returns from the hdbs, and which hdb answered
base:"J"$getenv`KDBBASEPORT;
g:hopen base+8; tp:hopen base;
D:tp".u.d";
c:count g(`.fx.getdata;`tablename`starttime`endtime!(`trade;D-1;D-1));
w:g(`.gw.syncexec;"string result`procname";`hdb);
-1 (string .z.p)," gateway trades for trade date ",(string D-1),": ",(string c),", hdb query answered by ",w;
exit 0
