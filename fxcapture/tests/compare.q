/ check 2, after: the same snapshot again, compared with the one taken before the restart
f:hsym`$first .z.x;
s:get f; T:s 0;
base:"J"$getenv`KDBBASEPORT;
r:hopen base+4; e:hopen base+6;
rc:r({[T] (select n:count i by sym from trade where time<T;select n:count i by sym from quote where time<T)};T);
eb:e({[T] select from bars where time<T-0D00:01};T);
-1 "cut-off time ",string T;
-1 "rdb trades per pair match: ",(string rc[0]~s[1;0]),"  (",(string exec sum n from s[1;0])," before, ",(string exec sum n from rc 0)," after)";
-1 "rdb quotes per pair match: ",(string rc[1]~s[1;1]),"  (",(string exec sum n from s[1;1])," before, ",(string exec sum n from rc 1)," after)";
-1 "rte complete bars match exactly: ",(string eb~s 2),"  (",(string count s 2)," before, ",(string count eb)," after)";
exit 0
