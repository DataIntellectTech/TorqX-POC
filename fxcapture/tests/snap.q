/ check 2, before: rdb counts per pair and the rte's state, cut one second in the past so in-flight rows don't count
/ usage: q tests/snap.q -q <file>
f:hsym`$first .z.x;
base:"J"$getenv`KDBBASEPORT;
r:hopen base+4; e:hopen base+6;
T:.z.p-0D00:00:01;
rc:r({[T] (select n:count i by sym from trade where time<T;select n:count i by sym from quote where time<T)};T);
/ bars wholly before T
eb:e({[T] select from bars where time<T-0D00:01};T);
f set (T;rc;eb);
-1 "snapshot at ",(string T),": trades ",(string exec sum n from rc 0),", quotes ",(string exec sum n from rc 1),", complete bars ",string count eb;
exit 0
