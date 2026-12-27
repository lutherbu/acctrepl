options errorabend nodate nonumber ps=180 ls=180;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname compsec "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname ccm  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname crs2 "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock_v2" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname wrds "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname frb  "%sysget(ACCTREPL_SAS_ROOT)/frb" access=readonly;
libname out "data";

data work.years;
  do issueyr=1982 to 1999;
    output;
  end;
run;

/* Unadjusted I/B/E/S Summary: raw EPS in current STATPERS share units. */
data work.fcast;
  set ibes.statsumu_epsus
    (keep=ticker cusip statpers measure fiscalp fpi estflag curcode meanest fpedats
     where=(statpers>='01APR1982'd and statpers<='30APR1999'd
       and month(statpers)=4 and measure='EPS' and estflag='P'
       and curcode='USD' and not missing(meanest)));
  if (fpi in ('1','2','3','4','5') and fiscalp='ANN')
     or (fpi='0' and fiscalp='LTG');
run;
proc sql;
  create table work.fwide as
  select ticker,statpers,
    count(case when fpi='1' then 1 end) as n1,
    count(case when fpi='2' then 1 end) as n2,
    count(case when fpi='0' then 1 end) as ng,
    max(case when fpi='1' then meanest else . end) as eps1,
    max(case when fpi='2' then meanest else . end) as eps2,
    max(case when fpi='3' then meanest else . end) as eps3raw,
    max(case when fpi='4' then meanest else . end) as eps4raw,
    max(case when fpi='5' then meanest else . end) as eps5raw,
    max(case when fpi='0' then meanest/100 else . end) as growth,
    max(case when fpi='1' then fpedats else . end) as fy1 format=date9.,
    max(case when fpi='2' then fpedats else . end) as fy2 format=date9.,
    count(case when fpi='3' then 1 end) as n3,
    count(case when fpi='4' then 1 end) as n4,
    count(case when fpi='5' then 1 end) as n5
  from work.fcast
  group by ticker,statpers
  having calculated n1=1 and calculated n2=1 and calculated ng=1;
quit;
data work.fwide;
  set work.fwide;
  if n3 ne 1 then eps3raw=.;
  if n4 ne 1 then eps4raw=.;
  if n5 ne 1 then eps5raw=.;
run;

/* Adjusted Summary is retained only for the paired product-version check. */
data work.ufcast;
  set ibes.statsum_epsus
    (keep=ticker statpers measure fiscalp fpi estflag curcode meanest fpedats
     where=(statpers>='01APR1982'd and statpers<='30APR1999'd
       and month(statpers)=4 and measure='EPS' and estflag='P'
       and curcode='USD' and not missing(meanest)));
  if (fpi in ('1','2','3','4','5') and fiscalp='ANN')
     or (fpi='0' and fiscalp='LTG');
run;
proc sql;
  create table work.uwide as
  select ticker,statpers,
    count(case when fpi='1' then 1 end) as nu1,
    count(case when fpi='2' then 1 end) as nu2,
    count(case when fpi='0' then 1 end) as nug,
    count(case when fpi='3' then 1 end) as nu3,
    count(case when fpi='4' then 1 end) as nu4,
    count(case when fpi='5' then 1 end) as nu5,
    max(case when fpi='1' then meanest else . end) as eps1adj,
    max(case when fpi='2' then meanest else . end) as eps2adj,
    max(case when fpi='3' then meanest else . end) as eps3adj,
    max(case when fpi='4' then meanest else . end) as eps4adj,
    max(case when fpi='5' then meanest else . end) as eps5adj,
    max(case when fpi='0' then meanest/100 else . end) as growthadj
  from work.ufcast
  group by ticker,statpers
  having calculated nu1=1 and calculated nu2=1 and calculated nug=1;
quit;

/* Exact local accounting population. */
data work.funda;
  set comp.funda
    (keep=gvkey datadate fyear indfmt datafmt popsrc consol curcd
          act che lct dlc dltt pstk tstkp dvpa ib ceq sale oibdp xint txt
          csho epspx ajex
     where=(indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C'
       and curcd='USD' and datadate>='01JAN1971'd and datadate<='31DEC1999'd));
run;
data work.q4src;
  set comp.fundq
    (keep=gvkey datadate fqtr rdq indfmt datafmt popsrc consol curcdq
     where=(indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C'
       and curcdq='USD' and fqtr=4 and datadate>='01JAN1971'd
       and datadate<='31DEC1999'd and not missing(rdq)));
run;
proc sql;
  create table work.q4 as
  select gvkey,datadate,count(distinct rdq) as nrdq,
         max(rdq) as rdq format=date9.
  from work.q4src
  group by gvkey,datadate;
quit;

/* One score-1, date-valid IBES ticker/PERMNO and one valid CCM GVKEY. */
proc sql;
  create table work.iperm0 as
  select f.ticker,f.statpers,count(distinct i.permno) as nperm,
         max(i.permno) as permno
  from work.fwide as f left join wrds.ibcrsphist as i
    on f.ticker=i.ticker and i.score=1
   and (missing(i.sdate) or i.sdate<=f.statpers)
   and (missing(i.edate) or i.edate>=f.statpers)
  group by f.ticker,f.statpers
  having calculated nperm=1;

  create table work.gvkey0 as
  select p.ticker,p.statpers,p.permno,count(distinct l.gvkey) as ngv,
         max(l.gvkey) as gvkey
  from work.iperm0 as p left join ccm.ccmxpf_linktable as l
    on p.permno=l.lpermno and l.linktype in ('LC','LU')
   and l.linkprim in ('P','C')
   and (missing(l.linkdt) or l.linkdt<=p.statpers)
   and (missing(l.linkenddt) or l.linkenddt>=p.statpers)
  group by p.ticker,p.statpers,p.permno
  having calculated ngv=1;

  create table work.fmatch0 as
  select g.*,f.fy1,f.fy2,f.eps1,f.eps2,f.eps3raw,f.eps4raw,f.eps5raw,
         f.growth,f.n3,f.n4,f.n5
  from work.gvkey0 as g inner join work.fwide as f
    on g.ticker=f.ticker and g.statpers=f.statpers;

  create table work.fmatch_count as
  select a.ticker,a.statpers,a.gvkey,count(b.datadate) as nclose
  from work.fmatch0 as a left join work.funda as b
    on a.gvkey=b.gvkey and intck('month',b.datadate,a.fy1)=12
   and b.datadate<a.statpers
  group by a.ticker,a.statpers,a.gvkey;

  create table work.fmatch as
  select a.*,b.datadate,b.fyear,b.act,b.che,b.lct,b.dlc,b.dltt,b.ib,b.ceq,
         b.pstk,b.tstkp,b.dvpa,b.sale,b.oibdp,b.xint,b.txt,b.csho,b.epspx,b.ajex
  from work.fmatch0 as a inner join work.fmatch_count as c
    on a.ticker=c.ticker and a.statpers=c.statpers and a.gvkey=c.gvkey
   and c.nclose=1
  inner join work.funda as b
    on a.gvkey=b.gvkey and intck('month',b.datadate,a.fy1)=12
   and b.datadate<a.statpers;

  create table work.pricedate as
  select a.ticker,a.statpers,a.permno,max(d.date) as pdate format=date9.
  from work.fmatch as a inner join crsp.dsf as d
    on a.permno=d.permno and d.date<=a.statpers
   and d.date>=a.statpers-5 and not missing(d.prc)
  group by a.ticker,a.statpers,a.permno;

  create table work.price as
  select a.ticker,a.statpers,a.permno,d.date as pdate,d.prc,d.cfacpr as issuecf,
         d.cfacshr as issuesh,abs(d.prc) as price
  from work.pricedate as a inner join crsp.dsf as d
    on a.permno=d.permno and a.pdate=d.date and not missing(d.prc)
  inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers and a.permno=f.permno;

  create table work.mdate as
  select a.ticker,a.statpers,a.permno,max(m.date) as mdate format=date9.
  from work.fmatch as a inner join crsp.msf as m
    on a.permno=m.permno and m.date<=a.statpers and not missing(m.prc)
  group by a.ticker,a.statpers,a.permno;

  create table work.mprice as
  select a.ticker,a.statpers,a.permno,m.date as mdate,m.prc as mprc,
         m.cfacpr as monthcf,
         m.cfacshr as monthsh,abs(m.prc) as pmonth
  from work.mdate as a inner join crsp.msf as m
    on a.permno=m.permno and a.mdate=m.date and not missing(m.prc)
  inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers and a.permno=f.permno;

  create table work.sic as
  select f.ticker,f.statpers,f.permno,count(distinct n.siccd) as nsic,
         max(n.siccd) as siccd
  from work.fmatch as f left join crsp.dsenames as n
    on f.permno=n.permno and n.shrcd in (10,11) and n.exchcd in (1,2,3)
   and n.siccd>0 and (missing(n.namedt) or n.namedt<=f.statpers)
   and (missing(n.nameendt) or n.nameendt>=f.statpers)
  group by f.ticker,f.statpers,f.permno
  having calculated nsic=1;

  create table work.retcheck as
  select f.ticker,f.statpers,f.permno,count(m.ret) as nret
  from work.fmatch as f left join crsp.msf as m
    on f.permno=m.permno and not missing(m.ret)
   and intck('month',m.date,mdy(4,1,year(f.statpers))) between 1 and 60
  group by f.ticker,f.statpers,f.permno;

  create table work.stmtdate as
  select f.ticker,f.statpers,f.permno,max(d.date) as sdate format=date9.
  from work.fmatch as f inner join crsp.dsf as d
    on f.permno=d.permno and d.date<=f.datadate
   and d.date>=f.datadate-5 and not missing(d.cfacpr)
  group by f.ticker,f.statpers,f.permno;

  create table work.stmtfac as
  select a.ticker,a.statpers,a.permno,a.sdate,d.cfacpr as stmtcf
  from work.stmtdate as a inner join crsp.dsf as d
    on a.permno=d.permno and a.sdate=d.date and not missing(d.cfacpr)
  inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers and a.permno=f.permno;
quit;

/* Adjusted I/B/E/S actual; ACTU dates are primary; Q4 RDQ fallback only
   when both direct announcement and activation dates are absent. */
data work.actval;
  set ibes.actu_epsus
    (keep=ticker pends measure pdicity anndats actdats value curr_act
     where=(pends>='01JAN1971'd and pends<='31DEC1999'd
       and measure='EPS' and pdicity='ANN' and curr_act='USD'
       and not missing(value)));
run;
data work.actdate;
  set ibes.act_epsus
    (keep=ticker pends measure pdicity anndats actdats value curr_act
     where=(pends>='01JAN1971'd and pends<='31DEC1999'd
       and measure='EPS' and pdicity='ANN' and curr_act='USD'));
run;
proc sql;
  create table work.actv as
  select ticker,pends,count(*) as nact,max(value) as iactadj,
         max(anndats) as ann_act format=date9.,
         max(actdats) as rep_act format=date9.
  from work.actdate group by ticker,pends
  having calculated nact=1;

  create table work.actu as
  select ticker,pends,count(*) as nactu,max(value) as iact,
         max(anndats) as ann_u format=date9.,
         max(actdats) as rep_u format=date9.
  from work.actval group by ticker,pends
  having calculated nactu=1;

  create table work.actumatch as
  select f.ticker,f.statpers,count(distinct u.pends) as npendu,
         max(u.nactu) as nactu,max(u.iact) as iact,
         max(u.ann_u) as ann_u format=date9.,
         max(u.rep_u) as rep_u format=date9.
  from work.fmatch as f left join work.actu as u
    on f.ticker=u.ticker and intck('month',f.datadate,u.pends)=0
  group by f.ticker,f.statpers;

  create table work.actmatch as
  select f.ticker,f.statpers,count(distinct a.pends) as npenda,
         max(a.nact) as nact,max(a.iactadj) as iactadj,
         max(a.ann_act) as ann_act format=date9.,
         max(a.rep_act) as rep_act format=date9.
  from work.fmatch as f left join work.actv as a
    on f.ticker=a.ticker and intck('month',f.datadate,a.pends)=0
  group by f.ticker,f.statpers;

  create table work.actual0 as
  select f.*,u.iact,u.ann_u,u.rep_u,u.nactu,u.npendu,
         a.iactadj,a.ann_act,a.rep_act,a.nact,a.npenda,q.nrdq,q.rdq
  from work.fmatch as f
  left join work.actmatch as a
    on f.ticker=a.ticker and f.statpers=a.statpers
  left join work.actumatch as u
    on f.ticker=u.ticker and f.statpers=u.statpers
  left join work.q4 as q
    on f.gvkey=q.gvkey and f.datadate=q.datadate;
quit;

data work.actual0;
  set work.actual0;
  length date_source $4;
  if npendu ne 1 then call missing(nactu,iact,ann_u,rep_u);
  if npenda ne 1 then call missing(nact,iactadj,ann_act,rep_act);
  if npendu=1 and nactu=1 then do;
    ann_used=ann_u;
    rep_used=rep_u;
    date_source='ACTU';
  end;
  ann_diff=.;
  rep_diff=.;
  if not missing(ann_u) and not missing(ann_act) then ann_diff=abs(ann_u-ann_act);
  if not missing(rep_u) and not missing(rep_act) then rep_diff=abs(rep_u-rep_act);
  date_conflict=0;
  if not missing(ann_diff) and ann_diff>7 then date_conflict=1;
  if not missing(rep_diff) and rep_diff>7 then date_conflict=1;
  direct=(npendu=1 and nactu=1 and not missing(ann_used) and not missing(rep_used)
          and ann_used>=datadate and ann_used<statpers and rep_used<=statpers);
  rdq_fallback=(npendu=1 and nactu=1 and missing(ann_u) and missing(rep_u)
          and (npenda=0 or (npenda=1 and nact=1 and missing(ann_act) and missing(rep_act)))
          and nrdq=1 and not missing(rdq)
          and rdq>=datadate and rdq<statpers);
  actual_ok=(direct or rdq_fallback);
  if direct then actbasis=rep_used;
  else if rdq_fallback then actbasis=rdq;
  format ann_used rep_used actbasis rdq ann_u ann_act rep_u rep_act date9.;
run;

proc sql;
  create table work.actbd as
  select a.ticker,a.statpers,a.permno,max(d.date) as actfdate format=date9.
  from work.actual0 as a inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers and a.permno=f.permno
  inner join crsp.dsf as d
    on f.permno=d.permno and d.date<=a.actbasis
   and d.date>=a.actbasis-5 and not missing(d.cfacpr)
  where a.actual_ok=1
  group by a.ticker,a.statpers,a.permno;

  create table work.actfac as
  select a.ticker,a.statpers,a.permno,a.actfdate,d.cfacpr as actcf
  from work.actbd as a inner join crsp.dsf as d
    on a.permno=d.permno and a.actfdate=d.date and not missing(d.cfacpr)
  inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers and a.permno=f.permno;

  create table work.annualprev_count as
  select a.ticker,a.statpers,count(p.datadate) as nprev
  from work.fmatch as a left join work.funda as p
    on a.gvkey=p.gvkey and intck('month',p.datadate,a.datadate)=12
   and p.datadate<a.datadate
  group by a.ticker,a.statpers;

  create table work.annualprev as
  select a.ticker,a.statpers,p.act as act_lag,p.che as che_lag,
         p.lct as lct_lag,p.dlc as dlc_lag
  from work.fmatch as a inner join work.annualprev_count as c
    on a.ticker=c.ticker and a.statpers=c.statpers and c.nprev=1
  inner join work.funda as p
    on a.gvkey=p.gvkey and intck('month',p.datadate,a.datadate)=12
   and p.datadate<a.datadate;
quit;

/* Treasury and CRSP beta construction; no post-April observations are used. */
data work.rfsource;
  set frb.rates_daily(keep=date dgs10);
  if year(date)>=1982 and year(date)<=1999 and dgs10>0 and date<=mdy(4,1,year(date));
  issueyr=year(date);
run;
proc sql;
  create table work.rfdate as
  select issueyr,max(date) as rfdate format=date9.
  from work.rfsource group by issueyr;
  create table work.rates as
  select a.issueyr,a.rfdate,b.dgs10/100 as rf
  from work.rfdate as a inner join work.rfsource as b
    on a.issueyr=b.issueyr and a.rfdate=b.date;
quit;
data work.mkt;
  set crsp.msi(keep=date vwretd);
  if not missing(vwretd);
run;
proc sql;
  create table work.betapanel as
  select s.permno,y.issueyr,s.date,s.ret,m.vwretd
  from crsp.msf as s inner join work.mkt as m
    on s.date=m.date
  inner join work.years as y
    on intck('month',s.date,mdy(4,1,y.issueyr)) between 1 and 60
  where not missing(s.ret) and not missing(m.vwretd);
  create table work.betan as
  select issueyr,permno,count(*) as nmonths
  from work.betapanel
  group by issueyr,permno
  having calculated nmonths>=30;
  create table work.beta30 as
  select a.*
  from work.betapanel as a inner join work.betan as b
    on a.issueyr=b.issueyr and a.permno=b.permno;
quit;
proc sort data=work.beta30;
  by issueyr permno;
run;
proc reg data=work.beta30 outest=work.betaout noprint;
  by issueyr permno;
  model ret=vwretd;
quit;
data work.betaraw;
  set work.betaout;
  if _TYPE_='PARMS' and not missing(vwretd);
  beta=vwretd;
  keep issueyr permno beta;
run;
proc sort data=work.betaraw;
  by issueyr beta permno;
run;
proc rank data=work.betaraw out=work.betadec groups=10;
  by issueyr;
  var beta;
  ranks betadec;
run;
proc means data=work.betadec nway noprint;
  class issueyr betadec;
  var beta;
  output out=work.betamed(drop=_type_ _freq_) median=betamed;
run;
proc sort data=work.betadec;
  by issueyr betadec;
run;
data work.betafinal;
  merge work.betadec(in=a) work.betamed;
  by issueyr betadec;
  if a;
  keep issueyr permno beta betadec betamed;
run;

/* Dated annual ROE history has unique CCM, CRSP SIC and prior Q4 RDQ. */
proc sql;
  create table work.histlink0 as
  select f.gvkey,f.datadate,count(distinct l.lpermno) as nhperm,
         max(l.lpermno) as permno
  from work.funda as f left join ccm.ccmxpf_linktable as l
    on f.gvkey=l.gvkey and l.linktype in ('LC','LU')
   and l.linkprim in ('P','C')
   and (missing(l.linkdt) or l.linkdt<=f.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  group by f.gvkey,f.datadate
  having calculated nhperm=1;

  create table work.histsic0 as
  select h.gvkey,h.datadate,h.permno,count(distinct n.siccd) as nsic,
         max(n.siccd) as siccd
  from work.histlink0 as h left join crsp.msenames as n
    on h.permno=n.permno and n.shrcd in (10,11) and n.exchcd in (1,2,3)
   and n.siccd>0 and (missing(n.namedt) or n.namedt<=h.datadate)
   and (missing(n.nameendt) or n.nameendt>=h.datadate)
  group by h.gvkey,h.datadate,h.permno
  having calculated nsic=1;

  create table work.roehist as
  select h.gvkey,h.datadate,h.permno,floor(h.siccd/10) as sic3,
         f.ib/f.ceq as roe,q.rdq
  from work.histsic0 as h inner join work.funda as f
    on h.gvkey=f.gvkey and h.datadate=f.datadate
  inner join work.q4 as q
    on h.gvkey=q.gvkey and h.datadate=q.datadate
  where q.nrdq=1 and q.rdq>=h.datadate and f.ceq>0 and not missing(f.ib);
quit;

/* Latest declared ordinary quarterly USD cash distribution, adjusted within
   the same security using CRSP's dated CFACPR. No future ex-date factor. */
proc sql;
  create table work.anycd as
  select f.ticker,f.statpers,count(d.disdeclaredt) as anycd
  from work.fmatch as f left join crs2.stkdistributions as d
    on f.permno=d.permno and d.distype='CD' and d.disordinaryflg='Y'
   and d.dispaymenttype='USD' and d.disorigcurtype='USD'
   and not missing(d.disdeclaredt) and d.disdeclaredt<=f.statpers
  group by f.ticker,f.statpers;

  create table work.divdate as
  select f.ticker,f.statpers,max(d.disdeclaredt) as divdt format=date9.
  from work.fmatch as f inner join crs2.stkdistributions as d
    on f.permno=d.permno and d.distype='CD' and d.disordinaryflg='Y'
   and d.dispaymenttype='USD' and d.disfreqtype='Q'
   and d.disorigcurtype='USD' and d.disdivamt>0
   and not missing(d.disdeclaredt) and not missing(d.disexdt)
   and d.disdeclaredt<=d.disexdt and d.disdeclaredt<=f.statpers
  group by f.ticker,f.statpers;

  create table work.divrows0 as
  select f.ticker,f.statpers,d.disseqnbr,d.disdeclaredt as disdeclardt,d.disexdt,
         d.disdivamt,d.disfacshr
  from work.fmatch as f inner join work.divdate as a
    on f.ticker=a.ticker and f.statpers=a.statpers
  inner join crs2.stkdistributions as d
    on f.permno=d.permno and d.distype='CD' and d.disordinaryflg='Y'
   and d.dispaymenttype='USD' and d.disfreqtype='Q'
   and d.disorigcurtype='USD' and d.disdivamt>0
   and d.disdeclaredt=a.divdt and d.disdeclaredt<=d.disexdt;

  create table work.divfacdate as
  select a.ticker,a.statpers,a.disseqnbr,a.disdeclardt,a.disexdt,
         a.disdivamt,a.disfacshr,max(d.date) as decfacdate format=date9.
  from work.divrows0 as a inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers
  inner join crsp.dsf as d
    on f.permno=d.permno and d.date<=a.disdeclardt
   and d.date>=a.disdeclardt-5 and not missing(d.cfacpr)
  group by a.ticker,a.statpers,a.disseqnbr,a.disdeclardt,a.disexdt,
           a.disdivamt,a.disfacshr;

  create table work.divfactor as
  select a.ticker,a.statpers,a.disseqnbr,a.disdeclardt,a.disexdt,
         a.disdivamt,a.disfacshr,a.decfacdate,d.cfacpr as declcf,p.issuecf,
         a.disdeclardt-a.decfacdate as divfactorage
  from work.divfacdate as a inner join crsp.dsf as d
    on a.decfacdate=d.date
  inner join work.fmatch as f
    on a.ticker=f.ticker and a.statpers=f.statpers and f.permno=d.permno
  inner join work.price as p
    on a.ticker=p.ticker and a.statpers=p.statpers
  where d.cfacpr>0 and p.issuecf>0;

  create table work.divsum as
  select a.ticker,a.statpers,max(a.divdt) as divdt format=date9.,
         sum(d.disdivamt*d.issuecf/d.declcf) as qdiv,
         max(d.disfacshr) as disfacshr,
         max(d.divfactorage) as divfactorage
  from work.divdate as a inner join work.divfactor as d
    on a.ticker=d.ticker and a.statpers=d.statpers
  group by a.ticker,a.statpers;
quit;
proc sql;
  create table work.divtarget0 as
  select a.ticker,a.statpers,a.anycd,s.divdt,s.qdiv,s.disfacshr,s.divfactorage
  from work.anycd as a left join work.divsum as s
    on a.ticker=s.ticker and a.statpers=s.statpers;
quit;
data work.divtarget;
  set work.divtarget0;
  divage=.;
  if not missing(divdt) then divage=statpers-divdt;
  length divstatus $10;
  if not missing(qdiv) and divage>=0 and divage<=366 and divfactorage<=5 then do;
    div4=4*qdiv;
    divstatus='declared';
  end;
  else if anycd=0 then do;
    div4=0;
    divstatus='no prior CD';
  end;
  else do;
    div4=.;
    divstatus='stale/miss';
  end;
  divadj=(not missing(disfacshr) and not missing(qdiv));
run;

/* SEC_DIVID is a coverage cross-check only; its daily dividend item does not
   replace the most recent quarterly declaration used above. */
proc sql;
  create table work.secdiv as
  select f.ticker,f.statpers,count(s.anncdate) as nsecdiv
  from work.fmatch as f left join compsec.sec_divid as s
    on f.gvkey=s.gvkey and s.curcddv='USD' and s.divd>0
   and not missing(s.anncdate) and s.anncdate<=f.statpers
  group by f.ticker,f.statpers;
quit;

/* Join source evidence at the collection date. */
proc sql;
  create table work.base0 as
  select f.*,p.pdate,p.prc,p.issuecf,p.issuesh,p.price,
         m.mdate,m.mprc,m.monthcf,m.monthsh,m.pmonth,
         sf.sdate,sf.stmtcf,sic.siccd,floor(sic.siccd/100) as sic2,
         floor(sic.siccd/10) as sic3,r.nret,
         a.iact,a.iactadj,a.ann_u,a.rep_u,a.ann_act,a.rep_act,
         a.nactu,a.nact,a.npendu,a.npenda,
         a.ann_used,a.rep_used,a.rdq,a.nrdq,a.direct,a.rdq_fallback,a.actual_ok,a.actbasis,
         a.date_source,a.date_conflict,a.ann_diff,a.rep_diff,
         af.actfdate,af.actcf,rf.rf,b.betamed,
         ap.act_lag,ap.che_lag,ap.lct_lag,ap.dlc_lag,
         qd.div4,qd.divstatus,qd.divage,qd.disfacshr,qd.divadj,
         qd.divfactorage,qd.anycd,sd.nsecdiv,
         uw.eps1adj,uw.eps2adj,uw.eps3adj,uw.eps4adj,uw.eps5adj,
         uw.growthadj
  from work.fmatch as f
  inner join work.price as p
    on f.ticker=p.ticker and f.statpers=p.statpers and f.permno=p.permno
  left join work.mprice as m
    on f.ticker=m.ticker and f.statpers=m.statpers and f.permno=m.permno
  inner join work.stmtfac as sf
    on f.ticker=sf.ticker and f.statpers=sf.statpers and f.permno=sf.permno
  inner join work.sic as sic
    on f.ticker=sic.ticker and f.statpers=sic.statpers and f.permno=sic.permno
  left join work.retcheck as r
    on f.ticker=r.ticker and f.statpers=r.statpers and f.permno=r.permno
  inner join work.actual0 as a
    on f.ticker=a.ticker and f.statpers=a.statpers and f.permno=a.permno
  left join work.actfac as af
    on f.ticker=af.ticker and f.statpers=af.statpers and f.permno=af.permno
  left join work.rates as rf
    on year(f.statpers)=rf.issueyr
  left join work.betafinal as b
    on f.permno=b.permno and year(f.statpers)=b.issueyr
  left join work.divtarget as qd
    on f.ticker=qd.ticker and f.statpers=qd.statpers
  left join work.secdiv as sd
    on f.ticker=sd.ticker and f.statpers=sd.statpers
  left join work.uwide as uw
    on f.ticker=uw.ticker and f.statpers=uw.statpers
  left join work.annualprev as ap
    on f.ticker=ap.ticker and f.statpers=ap.statpers;
quit;

/* A FY1 actual already public at STATPERS is not treated as a forecast.
   ACTU and ACT dates are kept as whole source pairs. */
proc sql;
  create table work.f1raw as
  select f.ticker,f.statpers,f.fy1,
    count(distinct u.pends) as npendu,max(u.nactu) as nactu,
    max(u.ann_u) as ann_u format=date9.,max(u.rep_u) as rep_u format=date9.,
    count(distinct a.pends) as npenda,max(a.nact) as nact,
    max(a.ann_act) as ann_act format=date9.,max(a.rep_act) as rep_act format=date9.,
    count(distinct q.datadate) as nq4,max(q.nrdq) as nrdq,
    max(q.rdq) as rdq format=date9.
  from work.fmatch as f
  left join work.actv as a
    on f.ticker=a.ticker and intck('month',f.fy1,a.pends)=0
  left join work.actu as u
    on f.ticker=u.ticker and intck('month',f.fy1,u.pends)=0
  left join work.q4 as q
    on f.gvkey=q.gvkey and intck('month',f.fy1,q.datadate)=0
  group by f.ticker,f.statpers,f.fy1;
quit;
data work.f1check;
  set work.f1raw;
  f1known_actu=(npendu=1 and nactu=1 and not missing(ann_u)
                and not missing(rep_u) and ann_u>=fy1 and ann_u<statpers
                and rep_u<=statpers);
  f1known_rdq=(npendu=1 and nactu=1 and missing(ann_u) and missing(rep_u)
               and (npenda=0 or (npenda=1 and nact=1
                    and missing(ann_act) and missing(rep_act)))
               and nq4=1 and nrdq=1 and rdq>=fy1 and rdq<statpers);
run;
proc sql;
  create table work.base1 as
  select a.*,case when f.f1known_actu=1 or f.f1known_rdq=1
                  then 1 else 0 end as f1known,
         f.f1known_actu,f.f1known_rdq
  from work.base0 as a left join work.f1check as f
    on a.ticker=f.ticker and a.statpers=f.statpers;

  create table work.tickcnt as
  select gvkey,statpers,count(distinct ticker) as ntick
  from work.base1 group by gvkey,statpers;

  create table work.base2 as
  select a.*,t.ntick
  from work.base1 as a inner join work.tickcnt as t
    on a.gvkey=t.gvkey and a.statpers=t.statpers;

  create table work.roemed as
  select a.ticker,a.statpers,count(r.roe) as nroe,median(r.roe) as medroe
  from work.base2 as a left join work.roehist as r
    on floor(a.siccd/10)=r.sic3
   and year(r.datadate)>=year(a.statpers)-10
   and year(r.datadate)<=year(a.statpers)-1
   and r.rdq<a.statpers
  group by a.ticker,a.statpers;
quit;

proc sort data=work.base2;
  by ticker statpers;
run;
proc sort data=work.roemed;
  by ticker statpers;
run;
data work.core0;
  merge work.base2(in=a) work.roemed;
  by ticker statpers;
  if a;
  issueyr=year(statpers);
  priceage=statpers-pdate;
  stmtage=datadate-sdate;
  actage=.;
  if not missing(actbasis) and not missing(actfdate) then actage=actbasis-actfdate;
  if nmiss(stmtcf,issuecf)=0 and stmtcf>0 and issuecf>0
    then compadj=issuecf/stmtcf;
  else compadj=.;
  if nmiss(actcf,issuecf)=0 and actcf>0 and issuecf>0
    then actadj=issuecf/actcf;
  else actadj=.;

  eps3=eps3raw;
  if missing(eps3) and not missing(eps2) and not missing(growth)
    then eps3=eps2*(1+growth);
  eps4=eps4raw;
  if missing(eps4) and not missing(eps3) and not missing(growth)
    then eps4=eps3*(1+growth);
  eps5=eps5raw;
  if missing(eps5) and not missing(eps4) and not missing(growth)
    then eps5=eps4*(1+growth);

  if not missing(ceq) and csho>0 and not missing(compadj)
    then x_bv=(ceq/csho)*compadj;
  if not missing(sale) and csho>0 and not missing(compadj)
    then x_sales=(sale/csho)*compadj;
  if not missing(oibdp) and csho>0 and not missing(compadj)
    then x_ebitda=(oibdp/csho)*compadj;
  if not missing(epspx) and not missing(compadj)
    then x_cact=epspx*compadj;
  if not missing(iact) and not missing(actadj)
    then x_iact=iact*actadj;

  if nmiss(act,lct,act_lag,lct_lag,oibdp)=0 and csho>0 and not missing(compadj) then do;
    change_wc=(act-coalesce(che,0)-lct+coalesce(dlc,0))
             -(act_lag-coalesce(che_lag,0)-lct_lag+coalesce(dlc_lag,0));
    x_cfo=(oibdp-coalesce(xint,0)-coalesce(txt,0)-change_wc)/csho*compadj;
  end;
  x_eps1=eps1;
  x_eps2=eps2;
  x_eg1=eps2*(1+growth);
  x_eg2=eps2*growth;
  x_ebtp=x_ebitda;
  x_saltp=x_sales;

  if not missing(div4) and eps1>0 then payout=div4/eps1;
  if not missing(payout) then do;
    if payout<0.10 then payout=0.10;
    if payout>0.50 then payout=0.50;
  end;
  if nmiss(dltt,dlc,pstk,tstkp,dvpa)=0 and csho>0 and not missing(compadj)
    then debtps=(dltt+dlc+pstk-tstkp+dvpa)/csho*compadj;
  if not missing(price) and not missing(debtps) then tp=price+debtps;
  if not missing(rf) and not missing(betamed) then k=rf+betamed*0.05;

  if nmiss(eps1,eps2,eps3,eps4,eps5)=0 then do;
    x_es1=sum(eps1,eps2,eps3,eps4,eps5);
    if k>0 then do;
      x_es2=eps1/(1+k)+eps2/(1+k)**2+eps3/(1+k)**3
           +eps4/(1+k)**4+eps5/(1+k)**5;
    end;
  end;

  if not missing(k) and k>0 and not missing(payout) and not missing(x_bv)
     and nmiss(eps1,eps2,eps3,eps4,eps5)=0 then do;
    array ee[5] eps1 eps2 eps3 eps4 eps5;
    array bb[6] b0 b1 b2 b3 b4 b5;
    b0=x_bv;
    do s=1 to 5;
      bb[s+1]=bb[s]+ee[s]*(1-payout);
    end;

    p1=b0;
    p2=b0;
    do s=1 to 5;
      ri=ee[s]-k*bb[s];
      p1=p1+ri/(1+k)**s;
      p2=p2+ri/(1+k)**s;
    end;
    p1=p1+(eps5-k*b4)/(k*(1+k)**5);
    x_p1=p1;
    x_p2=p2;

    if not missing(medroe) and b2>0 then do;
      if medroe<rf then medroe=rf;
      if medroe>0.20 then medroe=0.20;
      roe3=eps3/b2;
      array pb[12] b0 pb1-pb11;
      pb[1]=b0;
      pb[2]=pb[1]+eps1*(1-payout);
      pb[3]=pb[2]+eps2*(1-payout);
      pb[4]=pb[3]+eps3*(1-payout);
      p3=b0+(eps1-k*pb[1])/(1+k)
          +(eps2-k*pb[2])/(1+k)**2;
      do s=3 to 11;
        if s=3 then roef=roe3;
        else roef=roe3+(medroe-roe3)*(s-3)/9;
        p3=p3+(roef-k)*pb[s]/(1+k)**s;
        pb[s+1]=pb[s]*(1+(1-payout)*roef);
      end;
      p3=p3+(medroe-k)*pb[12]/(k*(1+k)**11);
      x_p3=p3;
    end;
  end;

  if not missing(price) and price>0 then do;
    if not missing(x_bv) then r_bv=x_bv/price;
    if not missing(x_cfo) then r_cfo=x_cfo/price;
    if not missing(x_cact) then r_cact=x_cact/price;
    if not missing(x_iact) then r_iact=x_iact/price;
    if not missing(x_ebitda) then r_ebitda=x_ebitda/price;
    if not missing(x_sales) then r_sales=x_sales/price;
    if not missing(x_eps1) then r_eps1=x_eps1/price;
    if not missing(x_eps2) then r_eps2=x_eps2/price;
    if not missing(x_eg1) then r_eg1=x_eg1/price;
    if not missing(x_eg2) then r_eg2=x_eg2/price;
  end;

  monthfac=.;
  if nmiss(issuecf,monthcf)=0 and issuecf>0 and monthcf>0
    then monthfac=monthcf/issuecf;
  if not missing(monthfac) and not missing(pmonth) and not missing(debtps) then do;
    tpmonth=pmonth+debtps*monthfac;
  end;
run;

/* Counts are written to the SAS listing so timing and proxy attrition can be
   checked without printing firm-level rows. */
proc sql;
  select issueyr,count(*) as linked_rows,
    sum(priceage=0) as price_exact,
    sum(priceage>0) as price_prior,
    sum(price>=2 and priceage=0) as exact_price_ge2,
    sum(price>=2 and priceage>0) as prior_price_ge2,
    sum(direct=1) as direct_actual,
    sum(date_source='ACTU' and direct=1) as direct_actu,
    sum(rdq_fallback=1) as q4_proxy,
    sum(date_conflict=1) as act_date_conflict,
    sum(npendu>1) as ambiguous_actu_periods,
    sum(npenda>1) as ambiguous_act_periods,
    sum(f1known_actu=1) as fy1_known_actu,
    sum(f1known_rdq=1) as fy1_known_rdq,
    sum(fy1<statpers) as fy1_period_before_issue,
    sum(fyear ne issueyr-1) as fyear_label_diff,
    sum(year(datadate) ne issueyr-1) as calendar_label_diff,
    sum(nmiss(dltt,dlc,pstk,tstkp,dvpa)=0) as complete_preferred_debt,
    sum(not missing(betamed)) as beta_mapped,
    sum(divstatus='declared') as declared_dividend,
    sum(divstatus='no prior CD') as no_prior_cd,
    sum(divstatus='stale/miss') as stale_dividend
  from work.core0
  group by issueyr
  order by issueyr;

  select count(*) as rows, sum(priceage=0) as exact,
    sum(priceage>0) as prior, sum(price>=2 and priceage=0) as exact_ge2,
    sum(price>=2 and priceage>0) as prior_ge2,
    sum(date_conflict=1) as act_date_conflicts,
    sum(direct=1) as direct_actual, sum(rdq_fallback=1) as rdq_fallback
  from work.core0;

  select count(*) as rows, sum(f1known=1) as fy1_actual_known,
    sum(f1known_actu=1) as via_actu,
    sum(f1known_rdq=1) as via_q4
  from work.base1;
quit;
proc means data=work.core0 nway noprint;
  class issueyr;
  var priceage stmtage actage divage divfactorage;
  output out=work.agecheck(drop=_type_ _freq_)
    n=nprice nstmt nact ndiv ndivfactor
    median=p50price p50stmt p50act p50div p50divfactor
    p95=p95price p95stmt p95act p95div p95divfactor
    max=maxprice maxstmt maxact maxdiv maxdivfactor;
run;
proc print data=work.agecheck noobs label;
  title 'Date alignment age summary in calendar days';
run;
title;
proc means data=work.core0 nway noprint;
  class issueyr;
  var ann_diff rep_diff;
  output out=work.datecheck(drop=_type_ _freq_)
    n=nann nrep median=p50ann p50rep p95=p95ann p95rep
    max=maxann maxrep;
run;
proc print data=work.datecheck noobs label;
  title 'ACTU versus ACT announcement and activation date differences';
run;
title;

/* Paired raw/adjusted forecast and actual product coverage checks. */
data work.forecastdiff;
  set work.core0;
  if not missing(eps1) and not missing(eps1adj) then d_eps1=eps1-eps1adj;
  if not missing(eps2) and not missing(eps2adj) then d_eps2=eps2-eps2adj;
  if n3=1 and not missing(eps3adj) then d_eps3=eps3raw-eps3adj;
  if n4=1 and not missing(eps4adj) then d_eps4=eps4raw-eps4adj;
  if n5=1 and not missing(eps5adj) then d_eps5=eps5raw-eps5adj;
  if not missing(growth) and not missing(growthadj) then d_growth=growth-growthadj;
  if not missing(iact) and not missing(iactadj) then d_iact=iact-iactadj;
  if not missing(d_eps1) then abs_d_eps1=abs(d_eps1);
  if not missing(d_eps2) then abs_d_eps2=abs(d_eps2);
  if not missing(d_eps3) then abs_d_eps3=abs(d_eps3);
  if not missing(d_eps4) then abs_d_eps4=abs(d_eps4);
  if not missing(d_eps5) then abs_d_eps5=abs(d_eps5);
  if not missing(d_growth) then abs_d_growth=abs(d_growth);
  if not missing(d_iact) then abs_d_iact=abs(d_iact);
run;
proc means data=work.forecastdiff n mean median p95 noprint;
  var d_eps1 d_eps2 d_eps3 d_eps4 d_eps5 d_growth d_iact
      abs_d_eps1 abs_d_eps2 abs_d_eps3 abs_d_eps4 abs_d_eps5
      abs_d_growth abs_d_iact;
  output out=work.forecastdiffsum;
run;
proc print data=work.forecastdiffsum noobs;
  title 'Adjusted versus unadjusted Summary forecast differences';
run;
title;

/* Common observed base before the Table 1 driver-specific trimming. */
data work.pretrim;
  set work.core0;
  if year(statpers)>=1982 and year(statpers)<=1999 and month(statpers)=4
     and actual_ok=1 and f1known=0 and ntick=1 and nret>=30
     and priceage>=0 and priceage<=5
     and stmtage>=0 and stmtage<=5 and actage>=0 and actage<=5
     and csho>0 and ajex>0 and nmiss(act,lct,sale,oibdp,csho,ajex,epspx,ceq)=0
     and intck('month',datadate,fy1)=12 and datadate<statpers
     and intck('month',fy1,fy2)=12;
run;

/* Each value driver has 1st/99th cutoffs pooled across firms and years. */
proc means data=work.pretrim noprint;
  var r_bv r_cfo r_cact r_iact r_ebitda r_sales r_eps1 r_eps2 r_eg1 r_eg2;
  output out=work.trimcuts
    p1=bv_lo cfo_lo cact_lo iact_lo ebitda_lo sales_lo eps1_lo eps2_lo eg1_lo eg2_lo
    p99=bv_hi cfo_hi cact_hi iact_hi ebitda_hi sales_hi eps1_hi eps2_hi eg1_hi eg2_hi;
run;
data work.fitpool;
  if _n_=1 then set work.trimcuts;
  set work.core0;
  if year(statpers)>=1982 and year(statpers)<=1999 and month(statpers)=4
     and actual_ok=1 and f1known=0 and ntick=1 and nret>=30
     and price>=2 and priceage>=0 and priceage<=5
     and stmtage>=0 and stmtage<=5 and actage>=0 and actage<=5
     and csho>0 and ajex>0 and nmiss(act,lct,sale,oibdp,csho,ajex,epspx,ceq)=0
     and intck('month',datadate,fy1)=12 and datadate<statpers
     and intck('month',fy1,fy2)=12
     and r_bv>=bv_lo and r_bv<=bv_hi
     and r_cfo>=cfo_lo and r_cfo<=cfo_hi
     and r_cact>=cact_lo and r_cact<=cact_hi
     and r_iact>=iact_lo and r_iact<=iact_hi
     and r_ebitda>=ebitda_lo and r_ebitda<=ebitda_hi
     and r_sales>=sales_lo and r_sales<=sales_hi
     and r_eps1>=eps1_lo and r_eps1<=eps1_hi
     and r_eps2>=eps2_lo and r_eps2<=eps2_hi
     and r_eg1>=eg1_lo and r_eg1<=eg1_hi
     and r_eg2>=eg2_lo and r_eg2<=eg2_hi
     and nmiss(x_bv,x_cfo,x_cact,x_iact,x_ebitda,x_sales,x_eps1,x_eps2,
               x_eg1,x_eg2,x_p1,x_p2,x_p3,x_es1,x_es2,x_ebtp,x_saltp,tp)=0
     and min(x_bv,x_cfo,x_cact,x_iact,x_ebitda,x_sales,x_eps1,x_eps2,
             x_eg1,x_eg2,x_p1,x_p2,x_p3,x_es1,x_es2,x_ebtp,x_saltp,tp)>0
     and not missing(sic2) and not missing(sic3);
  format statpers datadate fy1 fy2 pdate mdate ann_used rep_used actbasis
         actfdate sdate date9.;
run;

/* Eligibility counts after the common screens, plus the exact-day $2 split. */
proc sql;
  select issueyr,count(*) as eligible_rows,
    sum(priceage=0) as exact_day,
    sum(priceage>0 and priceage<=5) as prior_close_1_to_5_days,
    sum(priceage=0 and price>=2) as exact_day_price_ge2,
    sum(priceage>0 and priceage<=5 and price>=2) as prior_close_price_ge2
  from work.fitpool
  group by issueyr
  order by issueyr;
quit;

%let modelids=bv cfo cact iact ebitda sales eps1 eps2 eg1 eg2 p1 p2 p3 es1 es2 ebtp saltp;
%macro mkstats(ds=,out=,keys=,vp=x,p=price,tp=tp,scale=1,where=1);
  %local i id den k1 k2;
  %let k1=%scan(&keys,1);
  %let k2=%scan(&keys,2);
  proc sql;
    create table &out as
    select &k1,&k2,count(*) as gn,
    %do i=1 %to 17;
      %let id=%scan(&modelids,&i);
      %if &i<=15 %then %let den=&p;
      %else %let den=&tp;
      sum((&scale)*&vp._&id/(&den)) as s_&id
      %if &i<17 %then ,;
    %end;
    from &ds
    where &where
    group by &k1,&k2;
  quit;
%mend;

%macro mkerrors(ds=,stats=,out=,keys=,vp=x,p=price,tp=tp,scale=1,suffix=,twhere=1);
  %local i id den k1 k2 outname;
  %let k1=%scan(&keys,1);
  %let k2=%scan(&keys,2);
  %let outname=%scan(&out,2,.);
  proc sql;
    create table work.join_&outname as
    select a.*,b.gn,
    %do i=1 %to 17;
      %let id=%scan(&modelids,&i);
      b.s_&id
      %if &i<17 %then ,;
    %end;
    from &ds as a left join &stats as b
      on a.&k1=b.&k1 and a.&k2=b.&k2
    where &twhere;
  quit;
  data &out;
    set work.join_&outname;
    %do i=1 %to 17;
      %let id=%scan(&modelids,&i);
      %if &i<=15 %then %let den=&p;
      %else %let den=&tp;
      %if &i<=15 %then %do;
      if gn>=5 and not missing(s_&id) and &den>0
         and not missing(&vp._&id) then
        err_&id&suffix=1-((gn-1)/(s_&id-(&scale)*&vp._&id/(&den)))
                         *((&scale)*&vp._&id/(&den));
      %end;
      %else %do;
      if gn>=5 and not missing(s_&id) and &tp>0 and &p>0
         and not missing(&vp._&id) and not missing(debtps) then
        err_&id&suffix=1-((gn-1)/(s_&id-(&scale)*&vp._&id/(&tp)))
                         *((&scale)*&vp._&id/(&p))
                         +debtps*(&scale)/(&p);
      %end;
    %end;
    keep ticker statpers err_bv&suffix err_cfo&suffix err_cact&suffix
      err_iact&suffix err_ebitda&suffix err_sales&suffix err_eps1&suffix
      err_eps2&suffix err_eg1&suffix err_eg2&suffix err_p1&suffix
      err_p2&suffix err_p3&suffix err_es1&suffix err_es2&suffix
      err_ebtp&suffix err_saltp&suffix;
  run;
%mend;

%mkstats(ds=work.fitpool,out=work.g3,keys=sic3 issueyr,vp=x,p=price,tp=tp,scale=1,where=1);
%mkerrors(ds=work.fitpool,stats=work.g3,out=work.e3,keys=sic3 issueyr,
          vp=x,p=price,tp=tp,scale=1,suffix=);
%mkstats(ds=work.fitpool,out=work.g2,keys=sic2 issueyr,vp=x,p=price,tp=tp,scale=1,where=1);
%mkerrors(ds=work.fitpool,stats=work.g2,out=work.e2,keys=sic2 issueyr,
          vp=x,p=price,tp=tp,scale=1,suffix=_sic2);
%mkstats(ds=work.fitpool,out=work.gd,keys=sic3 issueyr,vp=x,p=price,tp=tp,scale=1,where=direct=1);
%mkerrors(ds=work.fitpool,stats=work.gd,out=work.ed,keys=sic3 issueyr,
          vp=x,p=price,tp=tp,scale=1,suffix=_direct,twhere=direct=1);
%mkstats(ds=work.fitpool,out=work.gm,keys=sic3 issueyr,vp=x,p=pmonth,tp=tpmonth,
         scale=monthfac,where=not missing(pmonth) and not missing(monthfac));
%mkerrors(ds=work.fitpool,stats=work.gm,out=work.em,keys=sic3 issueyr,
          vp=x,p=pmonth,tp=tpmonth,scale=monthfac,suffix=_month,
          twhere=not missing(pmonth) and not missing(monthfac));
%mkstats(ds=work.fitpool,out=work.gx,keys=sic3 issueyr,vp=x,p=price,tp=tp,scale=1,
         where=priceage=0);
%mkerrors(ds=work.fitpool,stats=work.gx,out=work.ex,keys=sic3 issueyr,
          vp=x,p=price,tp=tp,scale=1,suffix=_exact,twhere=priceage=0);

proc sort data=work.fitpool; by ticker statpers; run;
proc sort data=work.e3; by ticker statpers; run;
proc sort data=work.e2; by ticker statpers; run;
proc sort data=work.ed; by ticker statpers; run;
proc sort data=work.em; by ticker statpers; run;
proc sort data=work.ex; by ticker statpers; run;
data work.final;
  merge work.fitpool(in=a) work.e3 work.e2 work.ed work.em work.ex;
  by ticker statpers;
  if a and not missing(err_bv);
  label
    err_bv='Pricing error BV/P, daily price and dated SIC3'
    err_cfo='Pricing error CFO/P, daily price and dated SIC3'
    err_cact='Pricing error CACT/P, daily price and dated SIC3'
    err_iact='Pricing error IACT/P, daily price and dated SIC3'
    err_ebitda='Pricing error EBITDA/P, daily price and dated SIC3'
    err_sales='Pricing error Sales/P, daily price and dated SIC3'
    err_eps1='Pricing error EPS1/P, daily price and dated SIC3'
    err_eps2='Pricing error EPS2/P, daily price and dated SIC3'
    err_eg1='Pricing error EG1/P, daily price and dated SIC3'
    err_eg2='Pricing error EG2/P, daily price and dated SIC3'
    err_p1='Pricing error P1 star/P, daily price and dated SIC3'
    err_p2='Pricing error P2 star/P, daily price and dated SIC3'
    err_p3='Pricing error P3 star/P, daily price and dated SIC3'
    err_es1='Pricing error ES1/P, daily price and dated SIC3'
    err_es2='Pricing error ES2/P, daily price and dated SIC3'
    err_ebtp='Equity pricing error for EBITDA/TP, daily price and dated SIC3'
    err_saltp='Equity pricing error for Sales/TP, daily price and dated SIC3'
    err_bv_sic2='Pricing error BV/P with dated SIC2 groups'
    err_bv_direct='Pricing error BV/P on direct-date sample'
    err_bv_month='Pricing error BV/P with prior-month price'
    err_bv_exact='Pricing error BV/P for exact-day price cases';
run;

/* Export the common full-17-driver eligible target base. Stata applies the
   target-specific leave-one-out group threshold and calculates each fit. */
data out.multiples_main;
  set work.fitpool;
  format statpers datadate fy1 fy2 pdate mdate ann_used rep_used actbasis
         actfdate sdate date9.;
run;

/* Aggregate attrition and final key cardinality. */
proc sql;
  select 'All-17 eligible targets with complete SIC3 diagnostics' as stage,count(*) as rows from work.final
  union all select 'Positive trimmed $2 fit pool',count(*) from work.fitpool
  union all select 'Common pre-trim base',count(*) from work.pretrim
  union all select 'Joined date and factor rows',count(*) from work.core0
  union all select 'Unique mapped annual closes',count(*) from work.fmatch
  union all select 'Unique forecast panels',count(*) from work.fwide;

  select count(*) as rows,
         count(distinct catx('|',strip(ticker),put(statpers,yymmddn8.))) as distinct_keys
  from out.multiples_main;

  select issueyr,count(*) as final_targets
  from work.final group by issueyr order by issueyr;
quit;

proc sql;
  select issueyr,count(*) as N, count(distinct gvkey) as firms,
    sum(direct=1) as direct_actual, sum(rdq_fallback=1) as q4_proxy,
    sum(priceage=0) as exact_price, sum(priceage>0) as prior_price,
    sum(f1known=1) as known_fy1_dropped,
    sum(divstatus='declared') as declared_div,
    sum(divstatus='no prior CD') as no_prior_cd,
    sum(divstatus='stale/miss') as stale_div,
    sum(monthfac ne 1) as nonunit_month_price_factor
  from work.final
  group by issueyr order by issueyr;
quit;
proc contents data=out.multiples_main varnum;
  title 'Constructed main-analysis sample schema';
run;
title;
