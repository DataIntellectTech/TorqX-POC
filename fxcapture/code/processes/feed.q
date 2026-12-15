/ feed: a mock FX feed. di.simtick simulates every pair's trades and quotes a chunk of time ahead; each row is
/ published to the tickerplant once its exchange time has passed, carrying that exchange time in exchtime.
/ The tickerplant stamps time on arrival, so time-exchtime is the feed-to-tickerplant latency.
/ Nothing is published while the FX market is shut (.fx.marketopen, code/common/fx.q).

\d .feed

cfg:use`di.util.cfg;
sim:use`di.simtick;

/ rows simulated but not yet published, in exchange-time order
trades:([]exchtime:`timestamp$();sym:`symbol$();price:`float$();size:`long$());
quotes:([]exchtime:`timestamp$();sym:`symbol$();bid:`float$();ask:`float$();bsize:`long$();asize:`long$());

/ round a price to 5 decimal places
rnd:{[x] 1e-5*floor 0.5+x*1e5};

simulate:{[s;px;st]
  / one chunk of pair s from start time st at price px, as (trades;quotes) on the real clock
  r:(sim`run) simcfg,enlist[`startprice]!enlist px;
  / q-sql resolves globals at root, so the rounding function is taken as a local
  f:rnd;
  sh:st-simcfg[`tradingdate]+`timespan$simcfg`openingtime;
  t:select exchtime:time+sh,sym:s,price:f price,size:qty from r`trade;
  q:select exchtime:time+sh,sym:s,bid:f bid,ask:f ask,bsize:bidsize,asize:asksize from r`quote;
  :(t;q);
  };

extend:{[]
  / simulate the next chunk for every pair, starting where the last chunk ended and at its last price
  r:simulate[;;chunkend]'[pairs;lastpx];
  trades::`exchtime xasc trades,raze r[;0];
  quotes::`exchtime xasc quotes,raze r[;1];
  lastpx::lastpx^{last x`price} each r[;0];
  chunkend::chunkend+chunk;
  };

publish:{[]
  / send the rows whose exchange time has passed; while the market is shut they are dropped
  now:.z.p;
  if[chunkend<now+chunk%2;extend[]];
  h:(svc`gethandlebytype)[`tickerplant;`any];
  / with no tickerplant the rows wait, and go late when it is back
  if[null h;:()];
  t:select from trades where exchtime<=now;
  q:select from quotes where exchtime<=now;
  trades::select from trades where exchtime>now;
  quotes::select from quotes where exchtime>now;
  if[not .fx.marketopen now;:()];
  / columns in database.q order, less time, which the tickerplant stamps
  if[count t;neg[h](`.u.upd;`trade;value flip select sym,exchtime,price,size from t)];
  if[count q;neg[h](`.u.upd;`quote;value flip select sym,exchtime,bid,ask,bsize,asize from q)];
  };

init:{[config;deps]
  / read the pairs and the simulation settings, wait for the tickerplant, then publish on the timer
  logdep::deps`log;
  pairs::(cfg`assym) config`syms;
  lastpx::"f"$config`prices;
  if[not count[pairs]=count lastpx;'"feed: syms and prices differ in length"];
  chunk::(cfg`astimespan)[`second;config`chunk];
  / di.simtick's default preset, made flat through the day, with the app's [sim] overrides
  presets:(sim`loadconfig) hsym `$getenv[`TORQXHOME],"/di/simtick/presets.csv";
  flat:`openmult`midmult`closemult`spreadopenmult`spreadmidmult`spreadclosemult!6#1f;
  / a chunk is one simulated session from midnight; vol stays annual over 252 days of whole chunks
  sess:`tradingdate`openingtime`closingtime`tradingdays`generatequotes`drift`seed;
  sess:sess!(2000.01.01;00:00;`minute$chunk;252*`long$1D%chunk;1b;0f;0);
  base:{[d;k;v] d[k]:$[-9h=type d k;"f"$v;-7h=type d k;"j"$v;v];d}/[presets`default;key config`sim;value config`sim];
  simcfg::(base,flat),sess;
  chunkend::.z.p;
  extend[];
  svc::deps`servers;
  (svc`startup)[config];
  timeout:$[`waittimeout in key config;"j"$config`waittimeout;30000];
  if[not (svc`waitfortype)[`tickerplant;timeout;500];'"feed: no tickerplant within ",(string timeout),"ms"];
  / rows whose exchange time passed while the feed was starting are never sent
  trades::select from trades where exchtime>.z.p;
  quotes::select from quotes where exchtime>.z.p;
  period:(cfg`astimespan)[`second;config`publishinterval];
  (deps[`timer]`addjob)[`feedpublish;`.feed.publish;();period;1h;()!()];
  logdep[`info][`feed;"publishing ",(string count pairs)," pairs every ",(string period),", simulating ",(string chunk)," ahead"];
  };

\d .
