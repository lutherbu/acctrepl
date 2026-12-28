options errorabend compress=yes nocenter nonumber;

%macro libfrom(env,lib);
data _null_;
  length full dir $2048;
  full=strip(sysget("&env"));
  if missing(full) then do;
    put "ERROR: Missing prepared input variable &env";
    abort cancel;
  end;
  p=findc(full,'/','b');
  if p<2 then do;
    put "ERROR: Invalid prepared input locator for &env";
    abort cancel;
  end;
  dir=substr(full,1,p-1);
  call symputx("dir_&lib",dir,'g');
run;
libname &lib "&&dir_&lib" access=readonly;
%mend;

%libfrom(ACCTREPL_INPUT_1,comp);
%libfrom(ACCTREPL_INPUT_2,ibesadj);
%libfrom(ACCTREPL_INPUT_3,msf);
%libfrom(ACCTREPL_INPUT_4,lk);
%libfrom(ACCTREPL_INPUT_5,ccm);
%libfrom(ACCTREPL_INPUT_6,ibesraw);
%libfrom(ACCTREPL_INPUT_7,actu);
%libfrom(ACCTREPL_INPUT_8,dsf);
libname out "data";

/* Annual records use the exact INDL / C / D / STD population. */
data comp0;
  set comp.funda(keep=gvkey datadate fyear fyr curcd indfmt consol popsrc datafmt
    at ibc oancf recch invch apalch txach aoloch oibdp oiadp xint dlc dltt seq
    auop au rect invt txp
    where=(fyear>=1987 and fyear<=2001));
  if indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
  if missing(gvkey) or missing(datadate) or missing(fyear) or missing(fyr) then delete;
run;

proc sql;
  create table compdup as
  select gvkey,fyear,count(*) as nrow
  from comp0 group by gvkey,fyear having count(*)>1;
  create table fund1 as
  select a.* from comp0 as a left join compdup as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear
  where b.gvkey is null;
  title 'Annual accounting source and distinct fiscal-year keys';
  select count(*) as screened_rows from comp0;
  select count(*) as ambiguous_gvkey_fyear_keys from compdup;
  select fyear,count(*) as unique_rows from fund1
    group by fyear order by fyear;
quit;
title;

/* A true one-year lag requires exact fiscal year adjacency, stable close month
   and currency, plus an 11–13 month date interval. */
proc sql;
  create table fundpair as
  select c.*,p.datadate as lagdate format=date9.,p.at as atlag,
    p.rect as rectlag,p.invt as invtlag,p.txp as txplag
  from fund1 as c left join fund1 as p
    on c.gvkey=p.gvkey and p.fyear=c.fyear-1 and p.fyr=c.fyr
    and p.curcd=c.curcd and intck('month',p.datadate,c.datadate) between 11 and 13;
  create table baseall as
  select *, (at+atlag)/2 as avgat,
    -(recch+invch+apalch+txach+aoloch)/((at+atlag)/2) as wcacc,
    rect-rectlag as drect,invt-invtlag as dinvt,txp-txplag as dtxp,
    -recch as negrec,-invch as neginv,-apalch as negapal,
    -txach as negtxa,-aoloch as negaolo
  from fundpair
  where fyear between 1988 and 1998 and at>0 and atlag>0
    and nmiss(recch,invch,apalch,txach,aoloch,ibc,oancf,oibdp)=0;
  create table baseusd as
  select * from baseall where upcase(strip(curcd))='USD';
  title 'Strict annual working-capital population and USD subset';
  select fyear,count(*) as complete_cfs_rows,
    sum(upcase(strip(curcd))='USD') as usd_rows
  from baseall group by fyear order by fyear;
  select count(*) as strict_complete_rows from baseall;
  select count(*) as strict_usd_rows from baseusd;
  select sum(missing(lagdate)) as no_adjacent_currency_month_lag,
    sum(missing(recch)) as missing_recch,
    sum(missing(invch)) as missing_invch,
    sum(missing(apalch)) as missing_apalch,
    sum(missing(txach)) as missing_txach,
    sum(missing(aoloch)) as missing_aoloch
  from fundpair where fyear between 1988 and 1998;
quit;
title;

proc corr data=baseusd spearman nosimple;
  var negrec neginv negapal negtxa negaolo;
  with drect dinvt dtxp;
  title 'Statement-of-cash-flows sign checks against balance-sheet changes';
run;
title;

proc sort data=baseusd out=baseusds;
  by fyear;
run;
proc rank data=baseusds out=ranked groups=10;
  by fyear;
  var wcacc;
  ranks wcdec;
run;
data ranked;
  set ranked;
  portwcacc=wcdec/9;
  label portwcacc='PortWCAcc';
run;

proc sql;
  title 'AUOP is the opinion field; AU is the auditor identifier';
  select auop,count(*) as rows,count(distinct au) as distinct_auditor_codes
  from ranked group by auop order by auop;
  select count(*) as rows_with_opinion_and_auditor,
    sum(missing(auop)) as opinion_missing,
    sum(missing(au)) as auditor_missing
  from ranked;
quit;
title;

/* Date-valid CRSP / Compustat issue links. Prefer a unique primary link and
   fall back to a unique non-primary link only when no primary is available. */
data ccmraw;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype);
  if linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno);
run;
proc sql;
  create table ccmcand as
  select a.gvkey,a.fyear,a.datadate,a.fyr,a.curcd,a.portwcacc,
    l.lpermno,l.linkprim
  from ranked as a inner join ccmraw as l
    on a.gvkey=l.gvkey
  where (missing(l.linkdt) or l.linkdt<=a.datadate)
    and (missing(l.linkenddt) or a.datadate<=l.linkenddt);
  create table ccmhasp as
  select gvkey,fyear,max(linkprim='P') as hasp
  from ccmcand group by gvkey,fyear;
  create table ccmchoose as
  select c.* from ccmcand as c inner join ccmhasp as p
    on c.gvkey=p.gvkey and c.fyear=p.fyear
  where (p.hasp=1 and c.linkprim='P') or (p.hasp=0 and c.linkprim='C');
  create table ccmone as
  select gvkey,fyear,min(datadate) as datadate format=date9.,
    min(fyr) as fyr,min(curcd) as curcd,min(portwcacc) as portwcacc,
    min(lpermno) as permno,count(distinct lpermno) as nperm
  from ccmchoose group by gvkey,fyear
  having count(distinct lpermno)=1;
  create table ccmcnt as
  select a.gvkey,a.fyear,count(distinct c.lpermno) as nperm
  from ranked as a left join ccmcand as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear
  group by a.gvkey,a.fyear;
  select count(*) as annual_anchors from ranked;
  select count(*) as unique_date_valid_ccm_links from ccmone;
  select sum(nperm=0) as no_date_valid_ccm_link,
    sum(nperm>1) as ambiguous_ccm_link
  from ccmcnt;
quit;
title;

/* Annual unadjusted actuals define both announcement dates and the actual EPS. */
data act0;
  set actu.actu_epsus(keep=ticker measure pdicity curr_act usfirm value pends anndats
    where=(pends between '01jan1988'd and '31dec2000'd and measure='EPS' and pdicity='ANN'
      and curr_act='USD' and usfirm=1));
  if missing(ticker) or missing(value) or missing(anndats) then delete;
  if anndats<=pends or anndats>pends+180 then delete;
run;
proc sql;
  create table actone as
  select ticker,pends,min(anndats) as ann format=date9.,min(value) as acteps
  from act0 group by ticker,pends
  having min(anndats)=max(anndats) and min(value)=max(value);
  create table actpair as
  select a.ticker,a.pends as pends0 format=date9.,a.ann as ann0 format=date9.,
    b.pends as pends1 format=date9.,b.ann as ann1 format=date9.,b.acteps as act1
  from actone as a inner join actone as b
    on a.ticker=b.ticker and year(b.pends)=year(a.pends)+1
      and month(b.pends)=month(a.pends)
  where a.ann<b.ann;
  create table ibmap as
  select p.ticker,p.pends0,p.pends1,p.ann0,p.ann1,p.act1,
    min(l.permno) as permno,count(distinct l.permno) as nperm
  from actpair as p inner join lk.ibcrsphist as l
    on p.ticker=l.ticker and not missing(l.permno)
      and (missing(l.sdate) or l.sdate<=p.ann0)
      and (missing(l.edate) or p.ann1<=l.edate)
  group by p.ticker,p.pends0,p.pends1,p.ann0,p.ann1,p.act1
  having count(distinct l.permno)=1;
  create table cpair0 as
  select c.gvkey,c.fyear,c.datadate,c.fyr,c.curcd,c.portwcacc,
    i.ticker,i.pends0,i.pends1,i.ann0,i.ann1,i.act1,c.permno
  from ccmone as c inner join ibmap as i
    on c.permno=i.permno and year(c.datadate)=year(i.pends0)
      and month(c.datadate)=month(i.pends0) and c.fyr=month(i.pends0)
      and year(i.pends1)=year(i.pends0)+1 and month(i.pends1)=month(i.pends0);
  create table cpaircnt as
  select gvkey,fyear,count(*) as npair
  from cpair0 group by gvkey,fyear;
  create table cpair as
  select c.* from cpair0 as c inner join cpaircnt as n
    on c.gvkey=n.gvkey and c.fyear=n.fyear
  where n.npair=1;
  title 'Dated link and annual actual attrition';
  select count(*) as consecutive_ibes_actual_pairs from actpair;
  select count(*) as ib_map_one from ibmap;
  select count(*) as comp_fc_anchors from cpair;
  select sum(npair>1) as ambig_comp_fc
  from cpaircnt;
quit;
title;

/* Primary annual USD forecasts. The last available snapshot in each relative
   calendar month is retained, but each month is allowed to be absent. */
data sum0;
  set ibesraw.statsumu_epsus(keep=ticker statpers fpedats measure fiscalp fpi
    estflag curcode usfirm numest medest
    where=(fpedats between '01jan1989'd and '31dec2000'd and measure='EPS' and fiscalp='ANN'
      and fpi='1' and estflag='P' and curcode='USD' and usfirm=1));
  if missing(ticker) or missing(statpers) or missing(medest) or numest<=0 then delete;
run;
proc sql;
  create table sumone as
  select s.ticker,s.fpedats,s.statpers,
    min(s.numest) as nummin,min(s.medest) as medmin
  from sum0 as s group by s.ticker,s.fpedats,s.statpers
  having min(s.numest)=max(s.numest) and min(s.medest)=max(s.medest);
  create table fc0 as
  select c.gvkey,c.fyear,c.fyr,c.curcd,c.portwcacc,c.permno,
    c.ticker,c.pends0,c.pends1,c.ann0,c.ann1,c.act1,
    s.statpers,s.nummin as numest,s.medmin as medest,
    intck('month',c.ann0,s.statpers) as fmonth
  from cpair as c inner join sumone as s
    on c.ticker=s.ticker and c.pends1=s.fpedats
  where c.ann0<s.statpers and s.statpers<c.ann1
    and intck('month',c.ann0,s.statpers) between 1 and 12;
  create table fclast as
  select gvkey,fyear,fmonth,max(statpers) as lastpers format=date9.
  from fc0 group by gvkey,fyear,fmonth;
  create table fcsel as
  select f.* from fc0 as f inner join fclast as l
    on f.gvkey=l.gvkey and f.fyear=l.fyear and f.fmonth=l.fmonth
      and f.statpers=l.lastpers;
  select fmonth,count(*) as latest_monthly_snapshots
  from fcsel group by fmonth order by fmonth;
quit;

/* Use adjusted IBES values only for a date-alignment check; they do not define
   the primary unadjusted forecast sample. */
data adj0;
  set ibesadj.statsum_epsus(keep=ticker statpers fpedats measure fiscalp fpi
    estflag curcode curr_act usfirm numest medest actual anndats_act
    where=(fpedats between '01jan1989'd and '31dec2000'd and measure='EPS' and fiscalp='ANN'
      and fpi='1' and estflag='P' and curcode='USD' and curr_act='USD' and usfirm=1));
run;
proc sql;
  create table adjone as
  select s.ticker,s.fpedats,s.statpers,min(s.numest) as nummin,
    min(s.medest) as medmin,min(s.actual) as actmin,
    min(s.anndats_act) as annmin
  from adj0 as s group by s.ticker,s.fpedats,s.statpers
  having min(s.numest)=max(s.numest) and min(s.medest)=max(s.medest)
    and min(s.actual)=max(s.actual) and min(s.anndats_act)=max(s.anndats_act);
  create table adjcheck as
  select f.gvkey,f.fyear,f.ticker,f.pends1,f.ann1,f.statpers,
    a.medmin as adjmed,a.actmin as adjact,a.annmin as adjann
  from fcsel as f left join adjone as a
    on f.ticker=a.ticker and f.pends1=a.fpedats and f.statpers=a.statpers
      and f.numest=a.nummin;
  title 'Adjusted and unadjusted summary-file date alignment';
  select count(*) as unadjusted_forecast_rows,
    sum(not missing(adjmed)) as paired_adjusted_forecasts,
    sum(adjann=ann1) as matched_actual_release_dates
  from adjcheck;
quit;
title;

/* Event dates are forecast STATPERS and following-year ACTU announcements.
   DSF factors use the exact date or the most recent earlier trading date up to
   seven calendar days before the event. */
proc sql;
  create table evreq as
  select distinct permno,statpers as event_date format=date9. from fcsel
  union
  select distinct permno,ann1 as event_date format=date9. from fcsel;
  create table evperm as select distinct permno from evreq;
  create table dayraw as
  select d.permno,d.date,d.cfacpr
  from dsf.dsf as d inner join evperm as p on d.permno=p.permno
  where d.date between '01jan1988'd and '31dec2001'd and d.cfacpr>0;
  create table daypick as
  select e.permno,e.event_date,max(d.date) as match_date format=date9.
  from evreq as e left join dayraw as d
    on e.permno=d.permno and d.date between e.event_date-7 and e.event_date
  group by e.permno,e.event_date;
  create table dayfac as
  select p.permno,p.event_date,p.match_date,d.cfacpr,
    p.event_date-p.match_date as day_gap
  from daypick as p left join dayraw as d
    on p.permno=d.permno and p.match_date=d.date;
  select count(*) as requested_event_dates,
    sum(not missing(cfacpr)) as usable_factor_dates,
    sum(day_gap=0) as exact_factor_dates,
    max(day_gap) as maximum_prior_day_gap
  from dayfac;
quit;

data msfraw;
  set msf.msf(keep=permno date prc cfacpr
    where=(date between '01jan1988'd and '31dec2001'd));
  if missing(permno) or missing(date) or missing(cfacpr) or cfacpr<=0 then delete;
  if missing(prc) or prc=0 then delete;
  monthstart=intnx('month',date,0,'b');
run;
proc sql;
  create table msfdup as
  select permno,monthstart,count(*) as nrow
  from msfraw group by permno,monthstart having count(*)>1;
  create table msfone as
  select m.* from msfraw as m left join msfdup as d
    on m.permno=d.permno and m.monthstart=d.monthstart
  where d.permno is null;
  create table fcprice as
  select f.*,m0.date as m1date format=date9.,abs(m0.prc) as pmonth1,
    m0.cfacpr as fac1,df.cfacpr as facfd,df.match_date as fmatch format=date9.,
    df.day_gap as fgap,da.cfacpr as facad,da.match_date as amatch format=date9.,
    da.day_gap as agap,mf.cfacpr as facfm,ma.cfacpr as facam
  from fcsel as f
  inner join msfone as m0
    on f.permno=m0.permno and m0.monthstart=intnx('month',f.ann0,1,'b')
  left join dayfac as df on f.permno=df.permno and f.statpers=df.event_date
  left join dayfac as da on f.permno=da.permno and f.ann1=da.event_date
  left join msfone as mf
    on f.permno=mf.permno and mf.monthstart=intnx('month',f.statpers,0,'b')
  left join msfone as ma
    on f.permno=ma.permno and ma.monthstart=intnx('month',f.ann1,0,'b');
quit;
data fcerr;
  set fcprice;
  if pmonth1>0 and fac1>0 and facfd>0 and facad>0 then
    fday=(act1*fac1/facad-medest*fac1/facfd)/pmonth1;
  if pmonth1>0 and fac1>0 and facfm>0 and facam>0 then
    ferrmonth=(act1*fac1/facam-medest*fac1/facfm)/pmonth1;
run;

proc sql;
  create table fcwide0 as
  select gvkey,fyear,min(fyr) as fyr,min(curcd) as curcd,
    min(portwcacc) as portwcacc,min(permno) as permno,
    max(case when fmonth=1 then fday end) as ferror1,
    max(case when fmonth=2 then fday end) as ferror2,
    max(case when fmonth=3 then fday end) as ferror3,
    max(case when fmonth=4 then fday end) as ferror4,
    max(case when fmonth=5 then fday end) as ferror5,
    max(case when fmonth=6 then fday end) as ferror6,
    max(case when fmonth=7 then fday end) as ferror7,
    max(case when fmonth=8 then fday end) as ferror8,
    max(case when fmonth=9 then fday end) as ferror9,
    max(case when fmonth=10 then fday end) as ferror10,
    max(case when fmonth=11 then fday end) as ferror11,
    max(case when fmonth=12 then fday end) as ferror12,
    max(case when fmonth=1 then ferrmonth end) as ferrorm1,
    max(case when fmonth=2 then ferrmonth end) as ferrorm2,
    max(case when fmonth=3 then ferrmonth end) as ferrorm3,
    max(case when fmonth=4 then ferrmonth end) as ferrorm4,
    max(case when fmonth=5 then ferrmonth end) as ferrorm5,
    max(case when fmonth=6 then ferrmonth end) as ferrorm6,
    max(case when fmonth=7 then ferrmonth end) as ferrorm7,
    max(case when fmonth=8 then ferrmonth end) as ferrorm8,
    max(case when fmonth=9 then ferrmonth end) as ferrorm9,
    max(case when fmonth=10 then ferrmonth end) as ferrorm10,
    max(case when fmonth=11 then ferrmonth end) as ferrorm11,
    max(case when fmonth=12 then ferrmonth end) as ferrorm12,
    sum(not missing(fday)) as day_months,
    sum(not missing(ferrmonth)) as month_end_months,
    max(fgap) as max_forecast_gap,max(agap) as max_actual_gap
  from fcerr group by gvkey,fyear;
  create table fcwide as
  select * from fcwide0 where not missing(ferror1);
  title 'Forecast error coverage and split-factor sensitivity';
  select count(*) as unique_month1_forecast_anchors,
    sum(not missing(ferrorm1)) as month_end_month1_common_anchors,
    mean(day_months) as mean_daily_covered_months,
    mean(month_end_months) as mean_month_end_covered_months,
    max(max_forecast_gap) as max_forecast_factor_lookback,
    max(max_actual_gap) as max_actual_factor_lookback
  from fcwide;
  select count(*) as paired_month_observations,
    sum(not missing(fday) and not missing(ferrmonth)) as daily_monthly_pairs,
    sum(not missing(fday) and not missing(ferrmonth) and abs(fday-ferrmonth)>.001)
      as errors_differ_by_over_001,
    sum(not missing(fday) and not missing(ferrmonth) and fday*ferrmonth<0)
      as sign_reversals
  from fcerr;
quit;
title;

data out.forecast;
  set fcwide;
  label ferror1='Month 1 forecast error' ferror2='Month 2 forecast error'
    ferror3='Month 3 forecast error' ferror4='Month 4 forecast error'
    ferror5='Month 5 forecast error' ferror6='Month 6 forecast error'
    ferror7='Month 7 forecast error' ferror8='Month 8 forecast error'
    ferror9='Month 9 forecast error' ferror10='Month 10 forecast error'
    ferror11='Month 11 forecast error' ferror12='Month 12 forecast error'
    portwcacc='PortWCAcc'
    ferrorm1='Month 1 month-end-factor error'
    ferrorm2='Month 2 month-end-factor error'
    ferrorm3='Month 3 month-end-factor error'
    ferrorm4='Month 4 month-end-factor error'
    ferrorm5='Month 5 month-end-factor error'
    ferrorm6='Month 6 month-end-factor error'
    ferrorm7='Month 7 month-end-factor error'
    ferrorm8='Month 8 month-end-factor error'
    ferrorm9='Month 9 month-end-factor error'
    ferrorm10='Month 10 month-end-factor error'
    ferrorm11='Month 11 month-end-factor error'
    ferrorm12='Month 12 month-end-factor error';
  keep gvkey fyear fyr curcd permno portwcacc ferror1-ferror12
    ferrorm1-ferrorm12 day_months month_end_months max_forecast_gap max_actual_gap;
run;
proc sql;
  title 'Month-one forecast sample by anchor year';
  select fyear,count(*) as forecast_anchors,
    sum(not missing(ferror12)) as month12_rows
  from out.forecast group by fyear order by fyear;
  select count(*) as forecast_sample_n,
    sum(not missing(ferror1)) as month1_n,
    sum(not missing(ferror2)) as month2_n,
    sum(not missing(ferror3)) as month3_n,
    sum(not missing(ferror4)) as month4_n,
    sum(not missing(ferror5)) as month5_n,
    sum(not missing(ferror6)) as month6_n,
    sum(not missing(ferror7)) as month7_n,
    sum(not missing(ferror8)) as month8_n,
    sum(not missing(ferror9)) as month9_n,
    sum(not missing(ferror10)) as month10_n,
    sum(not missing(ferror11)) as month11_n,
    sum(not missing(ferror12)) as month12_n
  from out.forecast;
quit;
title;

/* One year-zero rank is carried forward. Each opinion and its controls are
   matched on exact fiscal-year arithmetic, same close month and USD currency. */
proc sql;
  create table auditraw as
  select a.gvkey,a.fyear,a.fyr,a.curcd,a.portwcacc,
    f0.auop as auop0,f0.at as at0,f0.atlag as atlag0,f0.oancf as oancf0,
    f0.dlc as dlc0,f0.dltt as dltt0,f0.seq as seq0,f0.oiadp as oiadp0,f0.xint as xint0,
    f1.auop as auop1,f1.at as at1,f1.atlag as atlag1,f1.oancf as oancf1,
    f1.dlc as dlc1,f1.dltt as dltt1,f1.seq as seq1,f1.oiadp as oiadp1,f1.xint as xint1,
    f2.auop as auop2,f2.at as at2,f2.atlag as atlag2,f2.oancf as oancf2,
    f2.dlc as dlc2,f2.dltt as dltt2,f2.seq as seq2,f2.oiadp as oiadp2,f2.xint as xint2,
    f3.auop as auop3,f3.at as at3,f3.atlag as atlag3,f3.oancf as oancf3,
    f3.dlc as dlc3,f3.dltt as dltt3,f3.seq as seq3,f3.oiadp as oiadp3,f3.xint as xint3
  from ranked as a
  left join fundpair as f0 on f0.gvkey=a.gvkey and f0.fyear=a.fyear
    and f0.fyr=a.fyr and f0.curcd=a.curcd
  left join fundpair as f1 on f1.gvkey=a.gvkey and f1.fyear=a.fyear+1
    and f1.fyr=a.fyr and f1.curcd=a.curcd
  left join fundpair as f2 on f2.gvkey=a.gvkey and f2.fyear=a.fyear+2
    and f2.fyr=a.fyr and f2.curcd=a.curcd
  left join fundpair as f3 on f3.gvkey=a.gvkey and f3.fyear=a.fyear+3
    and f3.fyr=a.fyr and f3.curcd=a.curcd;
quit;

%macro t7(h);
  if auop&h in ('1','2','3','4','5') and at&h>0 and atlag&h>0
    and not missing(oancf&h) and not missing(dlc&h) and not missing(dltt&h)
    and not missing(seq&h) and seq&h ne 0 and not missing(oiadp&h)
    and not missing(xint&h) and xint&h ne 0 then do;
    unclean&h=(auop&h ne '1');
    unclean4&h=(auop&h not in ('1','4'));
    ta&h=log(at&h);
    cfo&h=2*oancf&h/(at&h+atlag&h);
    lev&h=(dlc&h+dltt&h)/seq&h;
    tie&h=oiadp&h/xint&h;
  end;
%mend;
data out.audit;
  set auditraw;
  %t7(0)
  %t7(1)
  %t7(2)
  %t7(3)
  label portwcacc='PortWCAcc'
    unclean0='Unclean opinion at year 0' unclean1='Unclean opinion at year 1'
    unclean2='Unclean opinion at year 2' unclean3='Unclean opinion at year 3'
    ta0='Log total assets at year 0' cfo0='Operating cash flow at year 0'
    lev0='Debt to equity at year 0' tie0='Times interest earned at year 0'
    ta1='Log total assets at year 1' cfo1='Operating cash flow at year 1'
    lev1='Debt to equity at year 1' tie1='Times interest earned at year 1'
    ta2='Log total assets at year 2' cfo2='Operating cash flow at year 2'
    lev2='Debt to equity at year 2' tie2='Times interest earned at year 2'
    ta3='Log total assets at year 3' cfo3='Operating cash flow at year 3'
    lev3='Debt to equity at year 3' tie3='Times interest earned at year 3';
  keep gvkey fyear fyr curcd portwcacc
    auop0-auop3 unclean0-unclean3 unclean40 unclean41 unclean42 unclean43
    ta0-ta3 cfo0-cfo3 lev0-lev3 tie0-tie3;
run;
proc sql;
  title 'Audit model eligible rows by exact horizon and outcome year';
  select count(*) as anchor_rows,
    sum(not missing(unclean0) and fyear<=1998) as baseline_h0,
    sum(not missing(unclean1) and fyear+1<=1998) as baseline_h1,
    sum(not missing(unclean2) and fyear+2<=1998) as baseline_h2,
    sum(not missing(unclean3) and fyear+3<=1998) as baseline_h3,
    sum(not missing(unclean1) and fyear+1<=1999) as extension_1999_h1,
    sum(not missing(unclean2) and fyear+2<=1999) as extension_1999_h2,
    sum(not missing(unclean3) and fyear+3<=1999) as extension_1999_h3,
    sum(not missing(unclean3) and fyear+3<=2001) as later_vintage_h3
  from out.audit;
  select auop0,count(*) as outcome_rows,count(distinct unclean0) as categories
  from out.audit where not missing(unclean0) and fyear<=1998
  group by auop0 order by auop0;
quit;
title;

proc contents data=out.forecast varnum; run;
proc contents data=out.audit varnum; run;
