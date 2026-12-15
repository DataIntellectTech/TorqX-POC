/ check 1: one line of what each process holds, to run every minute while data flows
base:"J"$getenv`KDBBASEPORT;
r:hopen base+4; w:hopen base+5; e:hopen base+6; tp:hopen base; c:hopen base+1;
mem:w"(count trade;count quote)";
disk:w"{[d] {[d;t] $[()~key p:` sv d,t,`;0;count get p]}[d] each `trade`quote} ` sv .wdb.savedir,`$string .wdb.currentpartition";
-1 (string .z.p)," tp msgs ",(string tp".u.i"),
  " | chainedtp msgs ",(string c".u.i"),
  " | rdb trade/quote ",(" " sv string r"(count trade;count quote)"),
  " | wdb in memory ",(" " sv string mem)," on disk ",(" " sv string disk),
  " | rte bars ",(string e"count bars")," pairs ",string e"count spreads";
exit 0
