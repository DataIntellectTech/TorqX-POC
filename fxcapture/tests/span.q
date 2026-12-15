/ check 4: a gateway getdata spanning the roll, compared row for row with the tickerplant's logs of both trade
/ dates, which hold every row captured. usage: q tests/span.q -q <minutes before the roll to start from>
base:"J"$getenv`KDBBASEPORT;
g:hopen base+8; tp:hopen base;
D:tp".u.d";
roll:g({(use`di.eodtime)[`getpartitionstart] x};D);
st:roll-`minute$"J"$first .z.x;
et:.z.p-0D00:00:02;
-1 "getdata from ",(string st)," to ",(string et),", across the roll at ",string roll;
/ every row in the tickerplant logs of the two trade dates
\l database.q
upd:{[t;x] t insert x};
{[f] n:-11!(-2;f); -11!(first n;f)} each hsym `$"tplog/tp",/:string D-1 0;
check:{[t]
  r:g(`.gw.getdata;`tablename`starttime`endtime!(t;st;et));
  e:`time`sym`exchtime xasc select from (value t) where time within (st;et);
  a:`time`sym`exchtime xasc delete date from r;
  -1 (string t),": gateway rows ",(string count r),", tickerplant log rows ",(string count e),
    ", duplicates ",(string count[a]-count distinct a),", identical to the log: ",string e~a;
  -1 (string t),": rows per date ",-3!exec count i by date from r;
  -1 (string t),": every row on the right trade date: ",string all (r`date)=D-roll>r`time;
  };
check each `trade`quote;
exit 0
