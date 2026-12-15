/ monitor alerts: di.torq.proc.monitor records each check's result in checkstatus but does not log a failure, so
/ this job logs every check that newly fails as an ALERT, and its recovery

.fx.log:use`di.util.log;
.fx.timer:use`di.timer;

/ the status of each check when last scanned, 1h passed
.fx.seen:(`int$())!`short$();

.fx.scanchecks:{[]
  / log the checks whose status has changed since the last scan; a check that has never run is skipped
  s:select from checkstatus where not null lastrun or 0<count each result;
  f:select from s where status=0h,not 0h=.fx.seen[checkid];
  r:select from s where status=1h,0h=.fx.seen[checkid];
  {.fx.log[`error][`alert;"ALERT ",(string x`family),".",(string x`metric)," on ",(string x`process),": ",x`result]} each 0!f;
  {.fx.log[`info][`alert;"recovered ",(string x`family),".",(string x`metric)," on ",(string x`process)]} each 0!r;
  .fx.seen,:exec checkid!status from s;
  };

.fx.nonelisted:{[p;r]
  / result checker: pass when the check returns an empty list, else fail naming what it returned
  if[0=count r`result;:`status`result!(1h;"")];
  :`status`result!(0h;(string p`varname),": ",", " sv string r`result);
  };

/ the monitor resolves result checkers at root
nonelisted:.fx.nonelisted;

(.fx.timer[`addjob]`custom)[`fxscanchecks;`.fx.scanchecks;();0D00:00:02;1h;()!()];
