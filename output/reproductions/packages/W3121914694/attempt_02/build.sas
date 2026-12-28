options nodate nonumber nocenter linesize=200 pagesize=60 compress=yes errorabend;

/* Check every runner-supplied input binding without printing its path. */
data _null_;
  length envname $32 expected $40 p $2048 base $128;
  array envs[8] $32 _temporary_
    ('ACCTREPL_INPUT_1','ACCTREPL_INPUT_2','ACCTREPL_INPUT_3','ACCTREPL_INPUT_4',
     'ACCTREPL_INPUT_5','ACCTREPL_INPUT_6','ACCTREPL_INPUT_7','ACCTREPL_INPUT_8');
  array files[8] $40 _temporary_
    ('ptgdet.sas7bdat','ptgdetu.sas7bdat','dsf.sas7bdat','dsi.sas7bdat',
     'dsenames.sas7bdat','ibcrsphist.sas7bdat','firm_ratio_ibes.sas7bdat','Siccodes48.zip');
  do i=1 to dim(envs);
    envname=strip(envs[i]); expected=strip(files[i]); p=strip(sysget(strip(envname)));
    if missing(p) or fileexist(p)=0 then do;
      putlog 'ERROR: Assigned source binding is absent.' i=;
      abort cancel;
    end;
    slash=findc(strip(p),'/','b');
    if slash<=0 then do;
      putlog 'ERROR: Assigned source binding has no expected filename.' i=;
      abort cancel;
    end;
    base=lowcase(substr(strip(p),slash+1));
    if base ne lowcase(expected) then do;
      putlog 'ERROR: Assigned source binding filename disagrees with the work item.' i=;
      abort cancel;
    end;
  end;
run;

/* Named source libraries are the verified relative locations under the runtime root. */
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname ibes "&root./ibes" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname iblink "&root./wrdsapps/linking/iclink" access=readonly;
libname ratio "&root./wrdsapps/finratio/fr_ibes" access=readonly;
libname out "data";

/* Read and validate the supplied 48-industry interval map. */
filename ffzip zip "%sysget(ACCTREPL_INPUT_8)" member='Siccodes48.txt';
data work.ffinterval;
  length line $512 token $40;
  retain ff48 0;
  infile ffzip lrecl=512 truncover;
  input line $char512.;
  line=strip(line);
  if missing(line) then delete;
  token=scan(line,1,' ');
  if index(token,'-')=0 then do;
    g=input(token,?? best32.);
    if g>=1 and g<=48 then ff48=g;
    return;
  end;
  siclo=input(scan(token,1,'-'),?? 4.);
  sichi=input(scan(token,2,'-'),?? 4.);
  if missing(siclo) or missing(sichi) or missing(ff48) then do;
    putlog 'ERROR: Invalid interval in assigned FF48 map.';
    abort cancel;
  end;
  if siclo>sichi then do;
    putlog 'ERROR: Reversed interval in assigned FF48 map.';
    abort cancel;
  end;
  output;
  keep ff48 siclo sichi;
run;
proc sql noprint;
  select count(*),count(distinct ff48) into :ninterval trimmed,:ngroup trimmed
  from work.ffinterval;
  select count(*) into :nother trimmed from work.ffinterval where ff48=48;
quit;
data _null_;
  if &ninterval ne 598 or &ngroup ne 48 or &nother ne 4 then do;
    putlog 'ERROR: Assigned FF48 interval count differs from the verified crosswalk.';
    abort cancel;
  end;
run;
data work.ffcodes;
  set work.ffinterval;
  do sic=siclo to sichi;
    output;
  end;
  keep sic ff48;
run;
proc sort data=work.ffcodes out=work.ffunique nodupkey dupout=work.ffduplicate;
  by sic;
run;
proc sql noprint;
  select count(*) into :ncode trimmed from work.ffunique;
  select count(*) into :ndupcode trimmed from work.ffduplicate;
quit;
data _null_;
  if &ncode ne 5054 or &ndupcode ne 0 then do;
    putlog 'ERROR: Assigned FF48 SIC expansion has a gap in expected count or duplicate SIC.';
    abort cancel;
  end;
run;
title 'Verified FF48 crosswalk coverage';
proc sql;
  select count(*) as intervals, count(distinct ff48) as groups,
         min(sic) as lowest_sic, max(sic) as highest_sic
  from work.ffunique;
  select ff48, min(sic) as first_sic, max(sic) as last_sic,
         count(*) as mapped_codes
  from work.ffunique group by ff48 order by ff48;
quit;

/* The calendar covers both the one-year prehistory and the 252-day outcomes. */
data work.cal;
  set crsp.dsi(keep=date vwretd vwretx);
  if '01dec1998'd<=date<='31jan2011'd;
  seq+1;
run;
proc sort data=work.cal;
  by date;
run;
proc sql noprint;
  select max(seq) into :maxseq trimmed from work.cal;
quit;
proc sql;
  select count(*) as market_days, count(distinct date) as unique_dates,
         min(date) as first_date format=yymmdd10., max(date) as last_date format=yymmdd10.,
         sum(missing(vwretd)) as missing_vwretd, sum(missing(vwretx)) as missing_vwretx
  from work.cal;
quit;
data work.grid;
  set work.cal;
  prevdate=lag(date);
  if not missing(prevdate) then do anndats=prevdate+1 to date;
    if '01jan2000'd<=anndats<='31dec2009'd then do;
      release_date=date;
      release_seq=seq;
      output;
    end;
  end;
  keep anndats release_date release_seq;
run;
proc sort data=work.grid nodupkey;
  by anndats;
run;

/* Starting U.S. target-price history, retaining the complete historical key. */
data work.rawtp;
  set ibes.ptgdet(keep=ticker cusip actdats acttims anndats anntims estimid horizon
                  value estcur curr amaskcd usfirm);
  if '01jan2000'd<=anndats<='31dec2009'd and usfirm=1;
  obsid+1;
  year=year(anndats);
  half=1+(month(anndats)>6);
  periodkey=year*2+half;
  format anndats date9.;
run;
title 'Comparable I/B/E/S starting population';
proc sql;
  select count(*) as all_horizons,
         sum(horizon='12') as twelve_month,
         sum(horizon ne '12') as other_horizons,
         sum(horizon='12' and amaskcd>0) as positive_analyst,
         sum(horizon='12' and estcur='USD') as usd_twelve_month,
         sum(horizon='12' and curr ne 'USD') as nonusd_company_currency
  from work.rawtp;
quit;
data work.tp12;
  set work.rawtp;
  if horizon='12' and amaskcd>0;
run;

/* Date-valid historical ticker links; collapse duplicate rows only at forecast/PERMNO grain. */
proc sql;
  create table work.linkcand as
  select a.obsid, b.permno, min(b.score) as link_score,
         max(case when not missing(b.ncusip) and substr(a.cusip,1,8)=b.ncusip
                  then 1 else 0 end) as link_cusip,
         count(*) as link_rows
  from work.tp12 as a inner join iblink.ibcrsphist as b
    on strip(a.ticker)=strip(b.ticker)
   and b.sdate<=a.anndats and (b.edate>=a.anndats or missing(b.edate))
   and b.permno>0
  group by a.obsid,b.permno;
  create table work.linkcount as
  select obsid,count(*) as permno_count from work.linkcand group by obsid;
  create table work.linkone as
  select a.*,b.permno,b.link_score,b.link_cusip,b.link_rows
  from work.tp12 as a inner join work.linkcand as b on a.obsid=b.obsid
  inner join work.linkcount as c on b.obsid=c.obsid
  where c.permno_count=1;
quit;
title 'Link quality and date-valid security history';
proc sql;
  select count(*) as ibes_twelve_month, count(distinct obsid) as unique_forecasts,
         sum(link_score=1) as score_one,
         sum(link_cusip=1) as historical_cusip_match,
         sum(link_score=1 and link_cusip=1) as score_one_and_cusip_match
  from work.linkone;
  select count(*) as twelve_month, count(distinct a.obsid) as positive_analyst,
         (count(distinct a.obsid)-count(distinct b.obsid)) as no_unique_permno
  from work.tp12 as a left join work.linkone as b on a.obsid=b.obsid;
quit;

/* Historical SIC from the valid DSENAMES record; retain ambiguous codes as unassigned. */
proc sql;
  create table work.sicsum as
  select l.obsid, count(n.siccd) as name_rows,
         count(distinct n.siccd) as distinct_sic,
         case when count(distinct n.siccd)=1 then max(n.siccd) else . end as siccd,
         max(case when not missing(n.ncusip) and n.ncusip=l.cusip then 1 else 0 end) as name_cusip_match
  from work.linkone as l left join crsp.dsenames as n
    on l.permno=n.permno and n.namedt<=l.anndats
   and (n.nameendt>=l.anndats or missing(n.nameendt))
  group by l.obsid;
  create table work.sicff as
  select a.*,b.ff48 from work.sicsum as a left join work.ffunique as b
    on a.siccd=b.sic;
quit;
title 'Historical SIC and FF48 assignment counts';
proc sql;
  select count(*) as unique_linked_events,
         sum(name_rows=0) as no_active_name_record,
         sum(distinct_sic>1) as ambiguous_sic,
         sum(not missing(siccd)) as one_historical_sic,
         sum(not missing(ff48)) as assigned_ff48,
         sum(missing(ff48)) as unassigned_ff48
  from work.sicff;
quit;

/* One market index window per release date. */
proc sql;
  create table work.mktlog as
  select g.anndats,
         sum(case when c.seq>=g.release_seq+(g.anndats=g.release_date)
                   and c.seq<=g.release_seq+252-(g.anndats<g.release_date)
                   and not missing(c.vwretd) then 1 else 0 end) as nd,
         sum(case when c.seq>=g.release_seq+(g.anndats=g.release_date)
                   and c.seq<=g.release_seq+252-(g.anndats<g.release_date)
                   and not missing(c.vwretx) then 1 else 0 end) as nx,
         sum(case when c.seq>=g.release_seq+(g.anndats=g.release_date)
                   and c.seq<=g.release_seq+252-(g.anndats<g.release_date)
                   and c.vwretd>-1 then log(1+c.vwretd) else 0 end) as ld,
         sum(case when c.seq>=g.release_seq+(g.anndats=g.release_date)
                   and c.seq<=g.release_seq+252-(g.anndats<g.release_date)
                   and c.vwretx>-1 then log(1+c.vwretx) else 0 end) as lx,
         sum(case when c.seq>=g.release_seq+(g.anndats=g.release_date)
                   and c.seq<=g.release_seq+252-(g.anndats<g.release_date)
                   and c.vwretd=-1 then 1 else 0 end) as zd,
         sum(case when c.seq>=g.release_seq+(g.anndats=g.release_date)
                   and c.seq<=g.release_seq+252-(g.anndats<g.release_date)
                   and c.vwretx=-1 then 1 else 0 end) as zx
  from work.grid as g left join work.cal as c
    on c.seq between g.release_seq and g.release_seq+252
  group by g.anndats;
quit;
data work.mktret;
  set work.mktlog;
  if nd=252 then do;
    if zd>0 then mktret_d=-1;
    else mktret_d=exp(ld)-1;
  end;
  if nx=252 then do;
    if zx>0 then mktret_x=-1;
    else mktret_x=exp(lx)-1;
  end;
  keep anndats mktret_d mktret_x nd nx;
run;

/* One price-path calculation per PERMNO/announcement date, shared by repeat forecasts. */
proc sql;
  create table work.eventday0 as
  select distinct permno,anndats from work.linkone where estcur='USD';
  create table work.eventday1 as
  select a.permno,a.anndats,g.release_date,g.release_seq,
         g.release_seq-3 as p0seq,
         g.release_seq+252-(g.anndats<g.release_date) as p12seq,
         g.release_seq+(g.anndats=g.release_date) as poststart,
         g.release_seq-3-251 as stdstart,
         g.release_seq-3-125 as momstart
  from work.eventday0 as a left join work.grid as g on a.anndats=g.anndats;
quit;
data work.eventday;
  set work.eventday1;
  eventid+1;
  if missing(release_seq) or stdstart<1 or p12seq>&maxseq then invalid_window=1;
  else invalid_window=0;
run;
proc sql;
  create table work.permset as select distinct permno from work.eventday where invalid_window=0;
quit;
data work.dsfq;
  if _n_=1 then do;
    declare hash hp(dataset:'work.permset');
    hp.defineKey('permno'); hp.defineDone();
  end;
  set crsp.dsf(keep=permno date prc cfacpr shrout retx
               where=('01dec1998'd<=date<='31jan2011'd));
  if hp.check()=0;
run;
proc sort data=work.dsfq;
  by permno date;
run;
proc sql noprint;
  create table work.dsfdup as
  select permno,date,count(*) as n from work.dsfq group by permno,date having count(*)>1;
  select count(*) into :ndsfdup trimmed from work.dsfdup;
quit;
data _null_;
  if &ndsfdup>0 then do;
    putlog 'ERROR: CRSP DSF has duplicate PERMNO/date observations in the used window.';
    abort cancel;
  end;
run;
proc sql;
  create table work.releasefactor as
  select e.eventid, max(d.cfacpr) as fe
  from work.eventday as e left join work.dsfq as d
    on e.permno=d.permno and e.release_date=d.date
  where e.invalid_window=0
  group by e.eventid;
  create table work.price_metrics0 as
  select e.eventid,e.permno,e.anndats,e.release_date,e.release_seq,
         e.p0seq,e.p12seq,e.poststart,e.stdstart,e.momstart,f.fe,
         max(case when c.seq=e.p0seq and d.prc ne 0 and not missing(d.prc)
                        and d.cfacpr>0 and f.fe>0
                  then abs(d.prc)*f.fe/d.cfacpr else . end) as p0_event,
         max(case when c.seq=e.p0seq and d.prc ne 0 and not missing(d.prc)
                        and d.cfacpr>0 then abs(d.prc) else . end) as p0_raw,
         max(case when c.seq=e.p0seq and not missing(d.prc) and d.prc<0 then 1 else 0 end) as p0_bidask,
         max(case when c.seq=e.p0seq and d.cfacpr>0 then d.cfacpr else . end) as f0,
         max(case when c.seq=e.p0seq and d.shrout>0 then d.shrout else . end) as shrout0,
         max(case when c.seq=e.p12seq and d.prc ne 0 and not missing(d.prc)
                        and d.cfacpr>0 and f.fe>0
                  then abs(d.prc)*f.fe/d.cfacpr else . end) as p12_event,
         max(case when c.seq=e.p12seq and d.prc ne 0 and not missing(d.prc)
                        and d.cfacpr>0 then abs(d.prc) else . end) as p12_raw,
         max(case when c.seq=e.p12seq and not missing(d.prc) and d.prc<0 then 1 else 0 end) as p12_bidask,
         max(case when c.seq=e.p12seq and d.cfacpr>0 then d.cfacpr else . end) as f12,
         sum(case when c.seq between e.stdstart and e.p0seq and d.prc ne 0
                       and not missing(d.prc) and d.cfacpr>0 and f.fe>0
                  then 1 else 0 end) as n_std,
         std(case when c.seq between e.stdstart and e.p0seq and d.prc ne 0
                       and not missing(d.prc) and d.cfacpr>0 and f.fe>0
                  then abs(d.prc)*f.fe/d.cfacpr else . end) as stdprc,
         sum(case when c.seq between e.momstart and e.p0seq and not missing(d.retx)
                  then 1 else 0 end) as n_retx,
         sum(case when c.seq between e.momstart and e.p0seq and d.retx=-1
                  then 1 else 0 end) as n_retx_zero,
         sum(case when c.seq between e.momstart and e.p0seq and not missing(d.retx) and d.retx<-1
                  then 1 else 0 end) as n_retx_bad,
         sum(case when c.seq between e.momstart and e.p0seq and d.retx>-1
                       and not missing(d.retx)
                  then log(1+d.retx) else 0 end) as log_mom,
         sum(case when c.seq between e.poststart and e.p12seq and d.prc ne 0
                       and not missing(d.prc) and d.cfacpr>0 and f.fe>0
                  then 1 else 0 end) as n_path,
         max(case when c.seq between e.poststart and e.p12seq and d.prc ne 0
                       and not missing(d.prc) and d.cfacpr>0 and f.fe>0
                  then abs(d.prc)*f.fe/d.cfacpr else . end) as pmax_event,
         sum(case when c.seq between e.poststart and e.p12seq and not missing(d.prc) and d.prc<0
                  then 1 else 0 end) as n_path_bidask
  from work.eventday as e
  left join work.releasefactor as f on e.eventid=f.eventid
  inner join work.cal as c on c.seq between e.stdstart and e.p12seq
  left join work.dsfq as d on e.permno=d.permno and c.date=d.date
  where e.invalid_window=0
  group by e.eventid,e.permno,e.anndats,e.release_date,e.release_seq,
           e.p0seq,e.p12seq,e.poststart,e.stdstart,e.momstart,f.fe;
quit;
data work.price_metrics;
  set work.price_metrics0;
  if n_retx=126 and n_retx_bad=0 then do;
    if n_retx_zero>0 then prcmom=-1;
    else prcmom=exp(log_mom)-1;
  end;
  if p0_raw>0 and shrout0>0 then logmv=log(p0_raw*shrout0);
  else logmv=.;
run;

/* Matched PTGDETU is kept as a separate release-basis sensitivity. */
proc sql;
  create table work.ptu_match as
  select a.obsid,count(b.ticker) as n_ptu,max(b.value) as tp_unadj
  from work.tp12 as a left join ibes.ptgdetu as b
    on a.ticker=b.ticker and a.cusip=b.cusip and a.amaskcd=b.amaskcd
   and a.estimid=b.estimid and a.anndats=b.anndats and a.anntims=b.anntims
   and a.actdats=b.actdats and a.acttims=b.acttims and a.horizon=b.horizon
   and a.estcur=b.estcur and a.curr=b.curr and a.usfirm=b.usfirm
  group by a.obsid;
  create table work.eventbase as
  select l.*,s.siccd,s.distinct_sic,s.name_rows,s.name_cusip_match,s.ff48,
         p.tp_unadj,p.n_ptu,m.fe,m.p0_event,m.p0_raw,m.p0_bidask,m.f0,m.shrout0,
         m.p12_event,m.p12_raw,m.p12_bidask,m.f12,m.n_std,m.stdprc,
         m.n_retx,m.n_retx_zero,m.n_retx_bad,m.log_mom,m.prcmom,
         m.n_path,m.pmax_event,m.n_path_bidask,m.logmv,r.mktret_d,r.mktret_x,
         r.nd as mkt_days_d,r.nx as mkt_days_x
  from work.linkone as l
  left join work.sicff as s on l.obsid=s.obsid
  left join work.ptu_match as p on l.obsid=p.obsid
  left join work.eventday as e on l.permno=e.permno and l.anndats=e.anndats
  left join work.price_metrics as m on e.eventid=m.eventid
  left join work.mktret as r on l.anndats=r.anndats
  where l.estcur='USD';
quit;

/* Primary adjusted target basis. The ratio percentile is before the analyst-period minimum. */
data work.main_pre;
  set work.eventbase;
  if not missing(p0_event) and not missing(p12_event) and fe>0 and f0>0 and f12>0;
  tp_event=value*fe;
  ratio=tp_event/p0_event;
  signed_error=(p12_event-tp_event)/p0_event;
  abserr=abs(signed_error);
  forecast_return=(tp_event-p0_event)/p0_event;
  realized_return=(p12_event-p0_event)/p0_event;
  metend=(p12_event>=tp_event);
  if n_path=252 then metany=(pmax_event>=tp_event);
  else metany=.;
  p0_atleast1=(p0_raw>=1);
run;
proc univariate data=work.main_pre noprint;
  where p0_atleast1=1 and not missing(ratio);
  var ratio;
  output out=work.main_cut pctlpts=1 pctlpre=pp_;
run;
data _null_;
  set work.main_cut;
  call symputx('p1_main',pp_1,'g');
run;
data work.main_ratio;
  set work.main_pre;
  if p0_atleast1=1 and not missing(ratio) and ratio>=&p1_main and ratio<=4;
run;
proc sql;
  create table work.main_nper as
  select amaskcd,periodkey,count(*) as nforecast
  from work.main_ratio group by amaskcd,periodkey;
  create table work.main_table1 as
  select a.*,b.nforecast
  from work.main_ratio as a inner join work.main_nper as b
    on a.amaskcd=b.amaskcd and a.periodkey=b.periodkey
  where b.nforecast>=3;
quit;

title 'Primary Table 1 sample attrition';
proc sql;
  select count(*) as local_all_horizons from work.rawtp;
  select sum(horizon='12') as twelve_month,
         sum(horizon='12' and amaskcd>0) as positive_analyst
  from work.rawtp;
  select count(*) as unique_links,
         sum(estcur='USD') as usd,
         sum(not missing(p0_event)) as p0_and_factor,
         sum(not missing(p12_event)) as p252_and_factor,
         sum(p0_atleast1=1) as p0_at_least_one,
         sum(p0_atleast1=1 and not missing(ratio) and ratio>=&p1_main and ratio<=4) as ratio_pass,
         sum(p0_atleast1=1 and not missing(ratio) and ratio>=&p1_main and ratio<=4
             and n_path=252) as complete_forward_path
  from work.main_pre;
  select count(*) as ratio_pass,
         sum(b.nforecast>=3) as eligible_rows,
         count(distinct case when b.nforecast>=3 then a.amaskcd else . end) as analysts,
         count(distinct case when b.nforecast>=3 then a.periodkey else . end) as periods
  from work.main_ratio as a left join work.main_nper as b
    on a.amaskcd=b.amaskcd and a.periodkey=b.periodkey;
  select count(*) as final_table1_rows,
         count(distinct obsid) as unique_forecasts,
         sum(p0_bidask=1) as p0_bidask_midpoints,
         sum(p12_bidask=1) as p252_bidask_midpoints,
         sum(ratio<1) as targets_below_p0,
         sum(n_path=252 and metend=1 and metany=0) as complete_end_hit_not_any,
         sum(missing(ff48)) as no_historical_ff48,
         sum(n_path<252) as missing_forward_path,
         sum(n_std<252) as short_pre_price_window,
         sum(n_retx<126) as incomplete_momentum_window
  from work.main_table1;
  select year,count(*) as final_rows from work.main_table1 group by year order by year;
quit;

/* Analyst-period means are ranked within their actual half-year; the lag is exactly t-3. */
proc sql;
  create table work.main_perf as
  select amaskcd,periodkey,
         mean(abserr) as mean_abs,count(abserr) as n_abs,
         mean(metend) as mean_end,count(metend) as n_end,
         mean(metany) as mean_any,count(metany) as n_any
  from work.main_table1 group by amaskcd,periodkey;
quit;
proc sort data=work.main_perf;
  by periodkey;
run;
proc rank data=work.main_perf out=work.main_abs_rank groups=5 ties=mean;
  by periodkey;
  var mean_abs;
  ranks q_abs;
run;
proc rank data=work.main_perf out=work.main_end_rank groups=5 ties=mean;
  by periodkey;
  var mean_end;
  ranks q_end;
run;
data work.main_any_perf;
  set work.main_perf;
  if n_any>=3 and not missing(mean_any);
run;
proc rank data=work.main_any_perf out=work.main_any_rank groups=5 ties=mean;
  by periodkey;
  var mean_any;
  ranks q_any;
run;
data work.main_abs_score;
  set work.main_abs_rank;
  if n_abs>=3 and not missing(q_abs);
  lagtperf_abs=q_abs/4;
  keep amaskcd periodkey lagtperf_abs;
run;
data work.main_end_score;
  set work.main_end_rank;
  if n_end>=3 and not missing(q_end);
  lagtperf_end=q_end/4;
  keep amaskcd periodkey lagtperf_end;
run;
data work.main_any_score;
  set work.main_any_rank;
  if not missing(q_any);
  lagtperf_any=q_any/4;
  keep amaskcd periodkey lagtperf_any;
run;

/* The TPRANK period outcome uses Spearman midranks and is one row per analyst/period. */
proc sql;
  create table work.broad_ff_industry as
  select amaskcd,periodkey,count(distinct ff48) as n_ff48,
         count(*) as linked_forecasts
  from work.eventbase
  where not missing(ff48)
  group by amaskcd,periodkey;
quit;
title 'Industry span in broad uniquely linked USD analyst-half-years';
proc sql;
  select count(*) as analyst_half_years_with_ff48,
         sum(n_ff48>1) as halves_multi_ff48,
         sum(n_ff48=1) as halves_one_ff48
  from work.broad_ff_industry where linked_forecasts>=3;
quit;

proc sort data=work.main_table1 out=work.main_rank_input;
  by amaskcd periodkey;
run;
proc rank data=work.main_rank_input out=work.main_ranked ties=mean;
  by amaskcd periodkey;
  var forecast_return realized_return;
  ranks rank_forecast rank_realized;
run;
proc sql;
  create table work.main_rank_mom as
  select amaskcd,periodkey,count(*) as n_forecasts,
         sum(rank_forecast) as sf,sum(rank_realized) as sr,
         sum(rank_forecast*rank_realized) as sxy,
         sum(rank_forecast*rank_forecast) as sx2,
         sum(rank_realized*rank_realized) as sy2
  from work.main_ranked group by amaskcd,periodkey;
quit;
data work.main_tprank;
  set work.main_rank_mom;
  if n_forecasts>=3 then do;
    vx=sx2-sf*sf/n_forecasts;
    vy=sy2-sr*sr/n_forecasts;
    cv=sxy-sf*sr/n_forecasts;
    if vx>0 and vy>0 then tprank=cv/sqrt(vx*vy);
  end;
  if not missing(tprank);
  drop sf sr sxy sx2 sy2 vx vy cv;
run;
proc sort data=work.main_tprank;
  by periodkey;
run;
proc rank data=work.main_tprank out=work.main_tprank_rank groups=5 ties=mean;
  by periodkey;
  var tprank;
  ranks q_rank;
run;
data work.main_rank_score;
  set work.main_tprank_rank;
  if not missing(q_rank);
  lagtperf_rank=q_rank/4;
  keep amaskcd periodkey lagtperf_rank;
run;

/* Two single-industry definitions for analyst-period fixed effects. */
proc sql;
  create table work.main_evt_counts as
  select amaskcd,periodkey,ff48,count(*) as n_event
  from work.main_table1 where not missing(ff48)
  group by amaskcd,periodkey,ff48;
  create table work.main_evt_max as
  select amaskcd,periodkey,max(n_event) as max_event
  from work.main_evt_counts group by amaskcd,periodkey;
  create table work.main_evt_mode as
  select a.amaskcd,a.periodkey,min(a.ff48) as ff48_event,
         count(*) as event_mode_ties,max(a.max_event) as modal_events
  from (select c.*,m.max_event from work.main_evt_counts as c
        inner join work.main_evt_max as m
          on c.amaskcd=m.amaskcd and c.periodkey=m.periodkey
        where c.n_event=m.max_event) as a
  group by a.amaskcd,a.periodkey;
  create table work.main_sec_keys as
  select distinct amaskcd,periodkey,permno,ff48
  from work.main_table1 where not missing(ff48);
quit;
proc sql;
  create table work.main_sec_counts as
  select amaskcd,periodkey,ff48,count(*) as n_security
  from work.main_sec_keys group by amaskcd,periodkey,ff48;
  create table work.main_sec_max as
  select amaskcd,periodkey,max(n_security) as max_security
  from work.main_sec_counts group by amaskcd,periodkey;
  create table work.main_sec_mode as
  select c.amaskcd,c.periodkey,min(c.ff48) as ff48_security,
         count(*) as security_mode_ties,max(m.max_security) as modal_securities
  from work.main_sec_counts as c inner join work.main_sec_max as m
    on c.amaskcd=m.amaskcd and c.periodkey=m.periodkey
  where c.n_security=m.max_security
  group by c.amaskcd,c.periodkey;
  create table work.main_tprank0 as
  select c.*,e.ff48_event,e.event_mode_ties,e.modal_events,
         s.ff48_security,s.security_mode_ties,s.modal_securities,
         p.tprank as lag_rank_value,
         e2.ff48_event as lag_ff48_event
  from work.main_tprank as c
  left join work.main_evt_mode as e
    on c.amaskcd=e.amaskcd and c.periodkey=e.periodkey
  left join work.main_sec_mode as s
    on c.amaskcd=s.amaskcd and c.periodkey=s.periodkey
  left join work.main_tprank_rank as p
    on c.amaskcd=p.amaskcd and p.periodkey=c.periodkey-3
  left join work.main_evt_mode as e2
    on c.amaskcd=e2.amaskcd and e2.periodkey=c.periodkey-3;
  create table work.main_tprank_sample as
  select a.*,e.lagtperf_rank as lagtperf
  from work.main_tprank0 as a left join work.main_rank_score as e
    on a.amaskcd=e.amaskcd and e.periodkey=a.periodkey-3
  where not missing(a.ff48_event) and not missing(a.ff48_security)
    and not missing(e.lagtperf_rank);
quit;
data work.main_tprank_sample;
  set work.main_tprank_sample;
  lag_mode_diff=(not missing(lag_ff48_event) and lag_ff48_event ne ff48_event);
  event_tie=(event_mode_ties>1);
  security_tie=(security_mode_ties>1);
run;
title 'Primary analyst-period sample and industry assignment diagnostics';
proc sql;
  select count(*) as analyst_periods,count(distinct amaskcd) as analysts,
         sum(event_tie) as event_mode_ties,
         sum(security_tie) as security_mode_ties,
         sum(ff48_event ne ff48_security) as event_security_mode_changes,
         sum(lag_mode_diff) as lag_current_mode_changes
  from work.main_tprank_sample;
quit;

/* Full-control forecast-level primary sample; common complete cases across all outcomes. */
proc sql;
  create table work.main_panelb0 as
  select a.*,x.lagtperf_abs,y.lagtperf_end,z.lagtperf_any
  from work.main_table1 as a
  left join work.main_abs_score as x
    on a.amaskcd=x.amaskcd and x.periodkey=a.periodkey-3
  left join work.main_end_score as y
    on a.amaskcd=y.amaskcd and y.periodkey=a.periodkey-3
  left join work.main_any_score as z
    on a.amaskcd=z.amaskcd and z.periodkey=a.periodkey-3;
quit;
data work.main_panelb;
  set work.main_panelb0;
  if not missing(ff48) and not missing(abserr) and not missing(metend) and not missing(metany)
     and n_path=252 and n_std=252 and n_retx=126
     and not missing(prcmom) and not missing(stdprc)
     and not missing(mktret_d) and not missing(mktret_x) and not missing(logmv)
     and not missing(lagtperf_abs) and not missing(lagtperf_end) and not missing(lagtperf_any);
  keep obsid amaskcd permno anndats periodkey year half ff48 ratio
       abserr metend metany lagtperf_abs lagtperf_end lagtperf_any
       prcmom stdprc mktret_d mktret_x logmv n_path n_std n_retx
       p0_bidask p12_bidask n_path_bidask;
run;
title 'Primary full-control sample';
proc sql;
  select count(*) as full_control_rows,count(distinct amaskcd) as analysts,
         count(distinct periodkey) as current_periods,
         min(year) as first_issue_year,max(year) as last_issue_year,
         sum(metend>metany) as end_hits_not_any,
         sum(n_path<252) as incomplete_path_rows
  from work.main_panelb;
  select year,count(*) as full_rows from work.main_panelb group by year order by year;
quit;

/* Exact-match target source differences before and after the actual Table 1 screens. */
data work.source_compare;
  set work.eventbase;
  if not missing(tp_unadj) and tp_unadj>0 and n_ptu=1 and fe>0 then do;
    tp_adj_event=value*fe;
    adj_diff=abs(tp_adj_event/tp_unadj-1);
    diverge1=(adj_diff>.01);
    diverge10=(adj_diff>.10);
    diverge50=(adj_diff>.50);
    source_end_diff=(p12_event>=tp_adj_event) ne (p12_event>=tp_unadj);
  end;
  else do;
    diverge1=.; diverge10=.; diverge50=.; source_end_diff=.;
  end;
run;
title 'Matched target-source comparison';
proc sql;
  select count(*) as priced_usd_events,
         sum(n_ptu=1 and tp_unadj>0) as positive_unique_ptu,
         sum(n_ptu>1) as multiple_ptu_matches,
         sum(diverge1=1) as difference_over_one_percent,
         sum(diverge10=1) as difference_over_ten_percent,
         sum(diverge50=1) as difference_over_fifty_percent,
         sum(source_end_diff=1) as end_hit_membership_changes
  from work.source_compare where estcur='USD' and not missing(p0_event) and not missing(p12_event);
quit;

/* PTGDETU sensitivity with its own ratio distribution, minimum-count rule and lag scores. */
data work.alt_pre;
  set work.eventbase;
  if n_ptu=1 and not missing(tp_unadj) and tp_unadj>0
     and not missing(p0_event) and not missing(p12_event) and fe>0 and f0>0 and f12>0;
  tp_event=tp_unadj;
  ratio=tp_event/p0_event;
  signed_error=(p12_event-tp_event)/p0_event;
  abserr=abs(signed_error);
  forecast_return=(tp_event-p0_event)/p0_event;
  realized_return=(p12_event-p0_event)/p0_event;
  metend=(p12_event>=tp_event);
  if n_path=252 then metany=(pmax_event>=tp_event);
  else metany=.;
  p0_atleast1=(p0_raw>=1);
run;
proc univariate data=work.alt_pre noprint;
  where p0_atleast1=1 and not missing(ratio);
  var ratio;
  output out=work.alt_cut pctlpts=1 pctlpre=pp_;
run;
data _null_;
  set work.alt_cut;
  call symputx('p1_alt',pp_1,'g');
run;
data work.alt_ratio;
  set work.alt_pre;
  if p0_atleast1=1 and not missing(ratio) and ratio>=&p1_alt and ratio<=4;
run;
proc sql;
  create table work.alt_nper as
  select amaskcd,periodkey,count(*) as nforecast
  from work.alt_ratio group by amaskcd,periodkey;
  create table work.alt_table1 as
  select a.*,b.nforecast
  from work.alt_ratio as a inner join work.alt_nper as b
    on a.amaskcd=b.amaskcd and a.periodkey=b.periodkey
  where b.nforecast>=3;
quit;
title 'PTGDETU branch sample attrition';
proc sql;
  select count(*) as ptu_candidate_rows,
         sum(n_ptu=1 and tp_unadj>0) as positive_unique_matches,
         sum(p0_atleast1=1) as p0_at_least_one,
         sum(p0_atleast1=1 and not missing(ratio) and ratio>=&p1_alt and ratio<=4) as ratio_pass,
         sum(p0_atleast1=1 and not missing(ratio) and ratio>=&p1_alt and ratio<=4
             and n_path=252) as complete_forward_path
  from work.alt_pre;
  select count(*) as final_alt_rows,count(distinct obsid) as unique_forecasts,
         sum(ratio<1) as targets_below_p0,
         sum(n_path=252 and metend=1 and metany=0) as complete_end_hit_not_any,
         sum(missing(ff48)) as no_historical_ff48,
         sum(n_path<252) as missing_forward_path
  from work.alt_table1;
  select year,count(*) as final_rows from work.alt_table1 group by year order by year;
quit;

proc sql;
  create table work.alt_perf as
  select amaskcd,periodkey,
         mean(abserr) as mean_abs,count(abserr) as n_abs,
         mean(metend) as mean_end,count(metend) as n_end,
         mean(metany) as mean_any,count(metany) as n_any
  from work.alt_table1 group by amaskcd,periodkey;
quit;
proc sort data=work.alt_perf;
  by periodkey;
run;
proc rank data=work.alt_perf out=work.alt_abs_rank groups=5 ties=mean;
  by periodkey;
  var mean_abs;
  ranks q_abs;
run;
proc rank data=work.alt_perf out=work.alt_end_rank groups=5 ties=mean;
  by periodkey;
  var mean_end;
  ranks q_end;
run;
data work.alt_any_perf;
  set work.alt_perf;
  if n_any>=3 and not missing(mean_any);
run;
proc rank data=work.alt_any_perf out=work.alt_any_rank groups=5 ties=mean;
  by periodkey;
  var mean_any;
  ranks q_any;
run;
data work.alt_abs_score;
  set work.alt_abs_rank;
  if n_abs>=3 and not missing(q_abs);
  lagtperf_abs=q_abs/4;
  keep amaskcd periodkey lagtperf_abs;
run;
data work.alt_end_score;
  set work.alt_end_rank;
  if n_end>=3 and not missing(q_end);
  lagtperf_end=q_end/4;
  keep amaskcd periodkey lagtperf_end;
run;
data work.alt_any_score;
  set work.alt_any_rank;
  if not missing(q_any);
  lagtperf_any=q_any/4;
  keep amaskcd periodkey lagtperf_any;
run;

proc sort data=work.alt_table1 out=work.alt_rank_input;
  by amaskcd periodkey;
run;
proc rank data=work.alt_rank_input out=work.alt_ranked ties=mean;
  by amaskcd periodkey;
  var forecast_return realized_return;
  ranks rank_forecast rank_realized;
run;
proc sql;
  create table work.alt_rank_mom as
  select amaskcd,periodkey,count(*) as n_forecasts,
         sum(rank_forecast) as sf,sum(rank_realized) as sr,
         sum(rank_forecast*rank_realized) as sxy,
         sum(rank_forecast*rank_forecast) as sx2,
         sum(rank_realized*rank_realized) as sy2
  from work.alt_ranked group by amaskcd,periodkey;
quit;
data work.alt_tprank;
  set work.alt_rank_mom;
  if n_forecasts>=3 then do;
    vx=sx2-sf*sf/n_forecasts;
    vy=sy2-sr*sr/n_forecasts;
    cv=sxy-sf*sr/n_forecasts;
    if vx>0 and vy>0 then tprank=cv/sqrt(vx*vy);
  end;
  if not missing(tprank);
  drop sf sr sxy sx2 sy2 vx vy cv;
run;
proc sort data=work.alt_tprank;
  by periodkey;
run;
proc rank data=work.alt_tprank out=work.alt_tprank_rank groups=5 ties=mean;
  by periodkey;
  var tprank;
  ranks q_rank;
run;
data work.alt_rank_score;
  set work.alt_tprank_rank;
  if not missing(q_rank);
  lagtperf_rank=q_rank/4;
  keep amaskcd periodkey lagtperf_rank;
run;

proc sql;
  create table work.alt_evt_counts as
  select amaskcd,periodkey,ff48,count(*) as n_event
  from work.alt_table1 where not missing(ff48)
  group by amaskcd,periodkey,ff48;
  create table work.alt_evt_max as
  select amaskcd,periodkey,max(n_event) as max_event
  from work.alt_evt_counts group by amaskcd,periodkey;
  create table work.alt_evt_mode as
  select a.amaskcd,a.periodkey,min(a.ff48) as ff48_event,
         count(*) as event_mode_ties
  from (select c.*,m.max_event from work.alt_evt_counts as c
        inner join work.alt_evt_max as m
          on c.amaskcd=m.amaskcd and c.periodkey=m.periodkey
        where c.n_event=m.max_event) as a
  group by a.amaskcd,a.periodkey;
  create table work.alt_sec_keys as
  select distinct amaskcd,periodkey,permno,ff48
  from work.alt_table1 where not missing(ff48);
quit;
proc sql;
  create table work.alt_sec_counts as
  select amaskcd,periodkey,ff48,count(*) as n_security
  from work.alt_sec_keys group by amaskcd,periodkey,ff48;
  create table work.alt_sec_max as
  select amaskcd,periodkey,max(n_security) as max_security
  from work.alt_sec_counts group by amaskcd,periodkey;
  create table work.alt_sec_mode as
  select c.amaskcd,c.periodkey,min(c.ff48) as ff48_security,
         count(*) as security_mode_ties
  from work.alt_sec_counts as c inner join work.alt_sec_max as m
    on c.amaskcd=m.amaskcd and c.periodkey=m.periodkey
  where c.n_security=m.max_security
  group by c.amaskcd,c.periodkey;
  create table work.alt_tprank0 as
  select c.*,e.ff48_event,e.event_mode_ties,s.ff48_security,s.security_mode_ties
  from work.alt_tprank as c
  left join work.alt_evt_mode as e
    on c.amaskcd=e.amaskcd and c.periodkey=e.periodkey
  left join work.alt_sec_mode as s
    on c.amaskcd=s.amaskcd and c.periodkey=s.periodkey;
  create table work.alt_tprank_sample as
  select a.*,e.lagtperf_rank as lagtperf
  from work.alt_tprank0 as a left join work.alt_rank_score as e
    on a.amaskcd=e.amaskcd and e.periodkey=a.periodkey-3
  where not missing(a.ff48_event) and not missing(a.ff48_security)
    and not missing(e.lagtperf_rank);
  create table work.alt_panelb0 as
  select a.*,x.lagtperf_abs,y.lagtperf_end,z.lagtperf_any
  from work.alt_table1 as a
  left join work.alt_abs_score as x
    on a.amaskcd=x.amaskcd and x.periodkey=a.periodkey-3
  left join work.alt_end_score as y
    on a.amaskcd=y.amaskcd and y.periodkey=a.periodkey-3
  left join work.alt_any_score as z
    on a.amaskcd=z.amaskcd and z.periodkey=a.periodkey-3;
quit;
data work.alt_panelb;
  set work.alt_panelb0;
  if not missing(ff48) and not missing(abserr) and not missing(metend) and not missing(metany)
     and n_path=252 and n_std=252 and n_retx=126
     and not missing(prcmom) and not missing(stdprc)
     and not missing(mktret_d) and not missing(mktret_x) and not missing(logmv)
     and not missing(lagtperf_abs) and not missing(lagtperf_end) and not missing(lagtperf_any);
  keep obsid amaskcd permno anndats periodkey year half ff48 ratio
       abserr metend metany lagtperf_abs lagtperf_end lagtperf_any
       prcmom stdprc mktret_d mktret_x logmv n_path n_std n_retx
       p0_bidask p12_bidask n_path_bidask;
run;
title 'PTGDETU sensitivity models and source membership';
proc sql;
  select count(*) as analyst_periods,count(distinct amaskcd) as analysts
  from work.alt_tprank_sample;
  select count(*) as full_control_rows,count(distinct amaskcd) as analysts,
         min(year) as first_issue_year,max(year) as last_issue_year,
         sum(metend>metany) as end_hits_not_any
  from work.alt_panelb;
  select count(*) as common_abs_periods,
         sum(a.q_abs ne b.q_abs) as abs_quintile_changes
  from work.main_abs_rank as a inner join work.alt_abs_rank as b
    on a.amaskcd=b.amaskcd and a.periodkey=b.periodkey
  where not missing(a.q_abs) and not missing(b.q_abs);
  select count(*) as common_end_periods,
         sum(a.q_end ne b.q_end) as end_quintile_changes
  from work.main_end_rank as a inner join work.alt_end_rank as b
    on a.amaskcd=b.amaskcd and a.periodkey=b.periodkey
  where not missing(a.q_end) and not missing(b.q_end);
  select count(*) as common_any_periods,
         sum(a.q_any ne b.q_any) as any_quintile_changes
  from work.main_any_rank as a inner join work.alt_any_rank as b
    on a.amaskcd=b.amaskcd and a.periodkey=b.periodkey
  where not missing(a.q_any) and not missing(b.q_any);
  create table work.source_membership as
  select p.obsid,1 as primary_kept,
         case when a.obsid is not null then 1 else 0 end as ptu_kept
  from work.main_table1 as p left join work.alt_table1 as a on p.obsid=a.obsid
  union all
  select a.obsid,0 as primary_kept,1 as ptu_kept
  from work.alt_table1 as a left join work.main_table1 as p on a.obsid=p.obsid
  where p.obsid is null;
  create table work.source_common as
  select s.obsid,s.adj_diff,s.diverge1,s.source_end_diff,
         case when s.n_path=252
              then (s.pmax_event>=s.tp_adj_event) ne (s.pmax_event>=s.tp_unadj)
              else . end as source_any_diff
  from work.source_compare as s
  inner join work.main_table1 as p on s.obsid=p.obsid
  inner join work.alt_table1 as a on s.obsid=a.obsid;
  create table work.source_summary as
  select count(*) as common_forecasts,
         sum(diverge1=1) as ratio_over_one_percent,
         sum(source_end_diff=1) as end_hit_switches,
         sum(source_any_diff=1) as any_hit_switches,
         sum(missing(source_any_diff)) as incomplete_any_paths
  from work.source_common;
  select count(*) as source_screen_comparison_events,
         sum(primary_kept=1 and ptu_kept=1) as retained_both,
         sum(primary_kept=1 and ptu_kept=0) as only_adjusted_source,
         sum(primary_kept=0 and ptu_kept=1) as only_unadjusted_source
  from work.source_membership;
  select * from work.source_summary;
quit;
proc export data=work.source_summary outfile='tables/source_comparison.csv'
  dbms=csv replace;
run;

/* Date-valid, identifier-matched FFI48 comparisons; the historical SIC map remains primary. */
data work.ratio_ffi;
  set ratio.firm_ratio_ibes(keep=permno public_date ffi48 cusip ticker);
  if '01jan1999'd<=public_date<='31dec2009'd and
     not missing(permno) and not missing(ffi48) and ffi48>=1 and ffi48<=48;
run;
proc sql;
  create table work.ffi_dates as
  select a.obsid,a.permno,a.cusip,max(r.public_date) as ffi_date format=date9.
  from work.main_table1 as a left join work.ratio_ffi as r
    on a.permno=r.permno and r.public_date<=a.anndats
   and r.public_date>=a.anndats-366 and not missing(r.cusip)
   and strip(r.cusip)=strip(a.cusip)
  group by a.obsid,a.permno,a.cusip;
  create table work.ffi_modes as
  select a.obsid,count(distinct r.ffi48) as n_ffi48,
         case when count(distinct r.ffi48)=1 then max(r.ffi48) else . end as ffi48,
         max(r.public_date) as ffi_date format=date9.
  from work.ffi_dates as a left join work.ratio_ffi as r
    on r.permno=a.permno and r.cusip=a.cusip
   and r.public_date=a.ffi_date and not missing(a.ffi_date)
  group by a.obsid;
  create table work.ffi_compare as
  select a.obsid,a.ff48,b.ffi48,b.ffi_date,b.n_ffi48,
         case when not missing(a.ff48) and not missing(b.ffi48) and a.ff48=b.ffi48 then 1
              when not missing(a.ff48) and not missing(b.ffi48) then 0 else . end as match_ffi48
  from work.main_table1 as a left join work.ffi_modes as b on a.obsid=b.obsid;
quit;
title 'FF48 mapping comparisons on date-valid identifiers';
proc sql;
  select count(*) as primary_table1_rows,
         sum(not missing(ffi48)) as comparable_ffi48,
         sum(match_ffi48=1) as same_industry,
         sum(match_ffi48=0) as different_industry,
         sum(n_ffi48>1) as ambiguous_ffi48,
         sum(missing(ffi48)) as no_comparison_code
  from work.ffi_compare;
quit;

/* Aggregate screen counts for portable review. */
proc sql;
  create table work.attrition as
  select 1 as order_id,'Local U.S. all-horizon I/B/E/S rows' as stage length=64,
         count(*) as observations from work.rawtp
  union all
  select 2,'Local twelve-month forecasts',sum(horizon='12') from work.rawtp
  union all
  select 3,'Twelve-month positive analyst mask',sum(horizon='12' and amaskcd>0) from work.rawtp
  union all
  select 4,'Unique dated PERMNO links',count(distinct obsid) from work.linkone
  union all
  select 5,'Unique linked USD estimate currency',count(*) from work.eventbase
  union all
  select 6,'P(-3) and P(+252) with positive factors',count(*) from work.main_pre
  union all
  select 7,'P(-3) at least one dollar',sum(p0_atleast1=1) from work.main_pre
  union all
  select 8,'TP/P ratio screen passed',count(*) from work.main_ratio
  union all
  select 9,'At least three forecasts per analyst-half-year',count(*) from work.main_table1
  union all
  select 10,'Complete 252-day forward paths in Table 1 sample',sum(n_path=252) from work.main_table1
  union all
  select 11,'Complete 252-day pre-price windows in Table 1 sample',sum(n_std=252) from work.main_table1
  union all
  select 12,'Full-control common sample',count(*) from work.main_panelb;
quit;
proc sort data=work.attrition;
  by order_id;
run;
proc export data=work.attrition outfile='tables/sample_attrition.csv'
  dbms=csv replace;
run;
data work.one_row;
  dummy=1;
run;
proc sql;
  create table work.industry_check as
  select 'Historical FF48 intervals' as check length=64,&ninterval as count
  from work.one_row
  union all
  select 'Unique FF48 groups',&ngroup
  from work.one_row
  union all
  select 'Unique four-digit SIC codes',&ncode
  from work.one_row
  union all
  select 'Broad linked analyst-half-years with FF48',count(*)
    from work.broad_ff_industry where linked_forecasts>=3
  union all
  select 'Broad linked analyst-half-years spanning multiple FF48',sum(n_ff48>1)
    from work.broad_ff_industry where linked_forecasts>=3
  union all
  select 'Mapped target events in Table 1 sample',sum(not missing(ff48))
    from work.main_table1
  union all
  select 'Unassigned target events in Table 1 sample',sum(missing(ff48))
    from work.main_table1;
quit;
proc export data=work.industry_check outfile='tables/industry_mapping_checks.csv'
  dbms=csv replace;
run;

/* Analysis handoffs are one file per actual observation unit. */
data out.tp_forecasts_12m;
  set work.main_table1;
run;
data out.tprank_main;
  set work.main_tprank_sample;
run;
data out.panelb_main;
  set work.main_panelb;
run;
data out.tp_forecasts_12m_ptgdetu;
  set work.alt_table1;
run;
data out.tprank_ptgdetu;
  set work.alt_tprank_sample;
run;
data out.panelb_ptgdetu;
  set work.alt_panelb;
run;

title;
footnote;

