options nodate nonumber nocenter linesize=180 errorabend cpucount=2;

%macro inputlib(lib,n);
  %local fil dir;
  %let fil=%sysget(ACCTREPL_INPUT_&n);
  %let dir=%qsubstr(%superq(fil),1,%eval(%length(%superq(fil))-%length(%qscan(%superq(fil),-1,%str(/)))-1));
  libname &lib "%superq(dir)" access=readonly;
%mend;

%inputlib(b1,1)
%inputlib(b2,2)
%inputlib(b3,3)
%inputlib(b4,4)
%inputlib(b5,5)
%inputlib(b6,6)
%inputlib(b7,7)
%inputlib(b8,8)
%inputlib(b9,9)
%inputlib(b10,10)
%inputlib(b11,11)
libname out "data";

/* Filter annual, US-reporting, non-Canadian detail before selecting a coherent share basis.
   Keep the 0/4/8-month panel and the prior-12-month coverage universe. */
data work.fscan;
  set b1.detu_epsus(keep=ticker fpedats estimator analys currfl pdf fpi measure value
                         report_curr anndats anntims actdats acttims);
  where measure='EPS' and pdf in ('P','D') and fpi='1' and report_curr='USD'
        and currfl ne 'C' and analys>0 and estimator>0 and not missing(value)
        and anndats>='01jan1982'd and anndats<='31dec2001'd
        and anndats<=fpedats and fpedats>='01jan1983'd and fpedats<='31dec2001'd
        and ticker ne '';
  h=intck('month',anndats,fpedats);
  covlo=intnx('year',fpedats,-1,'same');
  coverage=(anndats>covlo and anndats<=fpedats);
  if h in (0,4,8) or coverage then output;
  format anndats actdats fpedats yymmdd10.;
run;

data work.fraw work.covraw;
  set work.fscan;
  if h in (0,4,8) then output work.fraw;
  if coverage then output work.covraw;
run;
/* Separate, bounded 90-day sensitivity: last forecast issued and activated by
   each horizon cutoff, within 90 calendar days, with no look-ahead. */
data work.f90raw;
  set work.covraw;
  do h=0,4,8;
    cutoff=min(fpedats,intnx('month',fpedats,-h,'end'));
    if not missing(actdats) and anndats<=cutoff and actdats<=cutoff
       and anndats>=cutoff-90 then output;
  end;
  keep ticker fpedats estimator analys currfl pdf fpi measure value report_curr
       anndats anntims actdats acttims h cutoff;
run;
proc sort data=work.f90raw;
  by ticker fpedats h pdf estimator analys descending anndats descending anntims
     descending actdats descending acttims;
run;
data work.f90raw;
  set work.f90raw;
  by ticker fpedats h pdf estimator analys;
  if first.analys;
  rowid=_n_;
run;
proc sort data=work.fraw;
  by ticker fpedats h pdf estimator analys descending anndats descending anntims
     descending actdats descending acttims;
run;
data work.fraw;
  set work.fraw;
  by ticker fpedats h pdf estimator analys;
  if first.analys;
  rowid=_n_;
  keep rowid ticker fpedats h estimator analys fpi pdf anndats anntims actdats acttims value;
run;
/* Keep primary-only exact-month forecasts as a declared sensitivity. */
data work.frawp;
  set work.fraw;
  if pdf='P';
run;
/* Freeze the F-4 majority share basis for each ticker-target; ties go to P. */
proc sql;
  create table work.bcnt as
  select ticker,fpedats,pdf,count(distinct analys) as n4
  from work.fraw where h=4 group by ticker,fpedats,pdf;
  create table work.b90cnt as
  select ticker,fpedats,pdf,count(distinct analys) as n4
  from work.f90raw where h=4 group by ticker,fpedats,pdf;
quit;
data work.bcnt; set work.bcnt; pfirst=(pdf='P'); run;
data work.b90cnt; set work.b90cnt; pfirst=(pdf='P'); run;
proc sort data=work.bcnt; by ticker fpedats descending n4 descending pfirst; run;
proc sort data=work.b90cnt; by ticker fpedats descending n4 descending pfirst; run;
data work.basis; set work.bcnt; by ticker fpedats; if first.fpedats; keep ticker fpedats pdf; rename pdf=mainpdf; run;
data work.basis90; set work.b90cnt; by ticker fpedats; if first.fpedats; keep ticker fpedats pdf; rename pdf=mainpdf; run;
proc sort data=work.basis; by ticker fpedats; run;
proc sort data=work.basis90; by ticker fpedats; run;
proc sort data=work.fraw; by ticker fpedats; run;
proc sort data=work.f90raw; by ticker fpedats; run;
data work.fraw; merge work.fraw(in=a) work.basis; by ticker fpedats; if a and pdf=mainpdf; drop mainpdf; run;
data work.f90raw; merge work.f90raw(in=a) work.basis90; by ticker fpedats; if a and pdf=mainpdf; drop mainpdf; run;

/* Matched adjusted-detail sensitivity, retained only on the raw selected event keys. */
data work.adjraw;
  set b8.det_epsus(keep=ticker fpedats estimator analys pdf fpi measure value
                        anndats anntims actdats acttims report_curr currfl);
  where measure='EPS' and pdf='P' and fpi='1' and report_curr='USD'
        and currfl ne 'C' and analys>0 and estimator>0 and not missing(value)
        and fpedats>='01jan1983'd and fpedats<='31dec2001'd and anndats<=fpedats;
  h=intck('month',anndats,fpedats);
  if h in (0,4,8);
  keep ticker fpedats h estimator analys fpi pdf anndats anntims actdats acttims value;
run;
proc sort data=work.adjraw;
  by ticker fpedats h estimator analys descending anndats descending anntims
     descending actdats descending acttims;
run;
data work.adjraw;
  set work.adjraw;
  by ticker fpedats h estimator analys;
  if first.analys;
run;
proc sql;
  create table work.fadj as
  select r.rowid, a.value as adjvalue
  from work.fraw as r left join work.adjraw as a
    on r.ticker=a.ticker and r.fpedats=a.fpedats and r.h=a.h
   and r.estimator=a.estimator and r.analys=a.analys and r.fpi=a.fpi and r.pdf=a.pdf
   and r.anndats=a.anndats and r.anntims=a.anntims
   and r.actdats=a.actdats and r.acttims=a.acttims;
quit;
proc sort data=work.fraw; by rowid; run;
proc sort data=work.fadj; by rowid; run;
data work.fraw;
  merge work.fraw work.fadj;
  by rowid;
run;

/* Analyst coverage over the preceding fiscal-year window, keyed by forecast target. */
proc sort data=work.covraw out=work.covkey nodupkey;
  by ticker fpedats estimator analys;
run;
proc sql;
  create table work.cov as
  select ticker, fpedats, count(*) as cov
  from work.covkey group by ticker, fpedats;
quit;

/* Annual actuals use the first available annual EPS report for each target period. */
data work.araw;
  set b2.actu_epsus(keep=ticker pends measure pdicity anndats anntims actdats acttims
                         value curr_act usfirm);
  where usfirm=1 and measure='EPS' and pdicity='ANN' and curr_act='USD'
        and not missing(value) and pends>='01jan1983'd and pends<='31dec2001'd
        and not missing(anndats) and anndats>=pends and ticker ne '';
  format pends anndats actdats yymmdd10.;
run;
proc sort data=work.araw;
  by ticker pends anndats anntims actdats acttims;
run;
data work.araw;
  set work.araw;
  by ticker pends;
  if first.pends;
  rowid=_n_;
  keep rowid ticker pends anndats anntims actdats acttims value;
run;

/* Provider-adjusted actual sensitivity, matched to the chosen raw actual event. */
data work.aadjraw;
  set b9.act_epsus(keep=ticker pends measure pdicity anndats anntims actdats acttims
                         value curr_act usfirm);
  where usfirm=1 and measure='EPS' and pdicity='ANN' and curr_act='USD'
        and not missing(value) and pends>='01jan1983'd and pends<='31dec2001'd;
run;
proc sql;
  create table work.aadj as
  select r.rowid, a.value as adjactual
  from work.araw as r left join work.aadjraw as a
    on r.ticker=a.ticker and r.pends=a.pends and r.anndats=a.anndats
   and r.anntims=a.anntims and r.actdats=a.actdats and r.acttims=a.acttims;
quit;
proc sort data=work.araw; by rowid; run;
proc sort data=work.aadj; by rowid; run;
data work.araw;
  merge work.araw work.aadj;
  by rowid;
run;

/* Dated IBES-to-CRSP links: retain a record only when exactly one eligible PERMNO applies. */
proc sql;
  create table work.fcand as
  select f.rowid, l.permno
  from work.fraw as f left join b6.ibcrsphist as l
    on f.ticker=l.ticker and l.score in (0,1) and l.permno>0
   and l.sdate<=f.anndats and (missing(l.edate) or l.edate>=f.anndats);
  create table work.flnk as
  select rowid, count(distinct permno) as nlink, max(permno) as permno
  from work.fcand group by rowid;
  create table work.fpcand as
  select f.rowid, l.permno
  from work.frawp as f left join b6.ibcrsphist as l
    on f.ticker=l.ticker and l.score in (0,1) and l.permno>0
   and l.sdate<=f.anndats and (missing(l.edate) or l.edate>=f.anndats);
  create table work.fplnk as
  select rowid,count(distinct permno) as nlink,max(permno) as permno
  from work.fpcand group by rowid;
  create table work.f90cand as
  select f.rowid, l.permno
  from work.f90raw as f left join b6.ibcrsphist as l
    on f.ticker=l.ticker and l.score in (0,1) and l.permno>0
   and l.sdate<=f.anndats and (missing(l.edate) or l.edate>=f.anndats);
  create table work.f90lnk as
  select rowid,count(distinct permno) as nlink,max(permno) as permno
  from work.f90cand group by rowid;
  create table work.acand as
  select a.rowid, l.permno
  from work.araw as a left join b6.ibcrsphist as l
    on a.ticker=l.ticker and l.score in (0,1) and l.permno>0
   and l.sdate<=a.anndats and (missing(l.edate) or l.edate>=a.anndats);
  create table work.alnk as
  select rowid, count(distinct permno) as nlink, max(permno) as permno
  from work.acand group by rowid;
quit;
proc sort data=work.flnk; by rowid; run;
proc sort data=work.fplnk; by rowid; run;
proc sort data=work.f90lnk; by rowid; run;
proc sort data=work.alnk; by rowid; run;
data work.fplnk;
  merge work.frawp(in=a) work.fplnk;
  by rowid;
  if a and nlink=1;
  fyear=year(fpedats);
  eventdate=anndats;
run;
data work.flnk;
  merge work.fraw(in=a) work.flnk;
  by rowid;
  if a and nlink=1;
  fyear=year(fpedats);
  eventdate=anndats;
run;
data work.alnk;
  merge work.araw(in=a) work.alnk;
  by rowid;
  if a and nlink=1;
  fpedats=pends;
  fyear=year(pends);
  eventdate=anndats;
  refdate=intnx('year',pends,-1,'same');
run;
data work.f90lnk;
  merge work.f90raw(in=a) work.f90lnk;
  by rowid;
  if a and nlink=1;
  fyear=year(fpedats);
  eventdate=anndats;
run;

/* Calendar map chooses the same trading date when available, otherwise the prior session. */
proc sort data=b11.dsi(keep=date where=(date>='01jan1982'd and date<='31dec2002'd))
          out=work.dsi;
  by descending date;
run;
data work.cal;
  set work.dsi;
  nextday=lag(date);
  if not missing(nextday) then do eventdate=date to nextday-1;
    trading=date;
    output;
  end;
  keep eventdate trading;
run;
proc sql;
  create table work.fevt as
  select f.*, c.trading
  from work.flnk as f left join work.cal as c on f.eventdate=c.eventdate;
  create table work.aevt as
  select a.*, c.trading
  from work.alnk as a left join work.cal as c on a.eventdate=c.eventdate;
  create table work.ref0 as
  select a.ticker,a.pends,a.fyear,a.permno,a.refdate,c.trading as reftrading
  from work.alnk as a left join work.cal as c on a.refdate=c.eventdate;
  create table work.fpevt as
  select f.*,c.trading
  from work.fplnk as f left join work.cal as c on f.eventdate=c.eventdate;
  create table work.f90evt as
  select f.*,c.trading
  from work.f90lnk as f left join work.cal as c on f.eventdate=c.eventdate;
quit;
proc sort data=work.ref0 nodupkey; by ticker pends permno; run;

/* Restrict the 1982–2002 daily CRSP scan to the exact firm/date keys requested above. */
data work.wanted0;
  set work.fevt(keep=permno trading rename=(trading=date))
      work.aevt(keep=permno trading rename=(trading=date))
      work.f90evt(keep=permno trading rename=(trading=date))
      work.fpevt(keep=permno trading rename=(trading=date))
      work.ref0(keep=permno reftrading rename=(reftrading=date));
  if permno>0 and not missing(date);
run;
proc sort data=work.wanted0 out=work.wanted nodupkey;
  by permno date;
run;
data work.dvals;
  if _n_=1 then do;
    declare hash wanted(dataset:'work.wanted');
    wanted.defineKey('permno','date');
    wanted.defineDone();
  end;
  set b10.dsf(keep=permno date cfacshr prc
              where=(date>='01jan1982'd and date<='31dec2002'd));
  if wanted.check()=0 and cfacshr>0;
run;
proc sort data=work.dvals; by permno date; run;

/* Attach daily basis factors to forecasts and actuals. */
proc sql;
  create table work.fbase0 as
  select f.*, d.cfacshr as eventshr, d.prc as eventprc,
         r.reftrading, v.cfacshr as refshr, v.prc as refprc
  from work.fevt as f
  left join work.ref0 as r on f.ticker=r.ticker and f.fpedats=r.pends and f.permno=r.permno
  left join work.dvals as d on f.permno=d.permno and f.trading=d.date
  left join work.dvals as v on f.permno=v.permno and r.reftrading=v.date;
  create table work.abase0 as
  select a.*, d.cfacshr as eventshr, d.prc as eventprc,
         r.reftrading, v.cfacshr as refshr, v.prc as refprc
  from work.aevt as a
  left join work.ref0 as r on a.ticker=r.ticker and a.pends=r.pends and a.permno=r.permno
  left join work.dvals as d on a.permno=d.permno and a.trading=d.date
  left join work.dvals as v on a.permno=v.permno and r.reftrading=v.date;
  create table work.fpbase0 as
  select f.*,d.cfacshr as eventshr,d.prc as eventprc,
         r.reftrading,v.cfacshr as refshr,v.prc as refprc
  from work.fpevt as f
  left join work.ref0 as r on f.ticker=r.ticker and f.fpedats=r.pends and f.permno=r.permno
  left join work.dvals as d on f.permno=d.permno and f.trading=d.date
  left join work.dvals as v on f.permno=v.permno and r.reftrading=v.date;
  create table work.f90base0 as
  select f.*,d.cfacshr as eventshr,d.prc as eventprc,
         r.reftrading,v.cfacshr as refshr,v.prc as refprc
  from work.f90evt as f
  left join work.ref0 as r on f.ticker=r.ticker and f.fpedats=r.pends and f.permno=r.permno
  left join work.dvals as d on f.permno=d.permno and f.trading=d.date
  left join work.dvals as v on f.permno=v.permno and r.reftrading=v.date;
quit;
data work.fbase;
  set work.fbase0;
  if not missing(value) and eventshr>0 and refshr>0 then rawbase=value*refshr/eventshr;
  if not missing(adjvalue) then adjbase=adjvalue;
run;
data work.abase;
  set work.abase0;
  if not missing(value) and eventshr>0 and refshr>0 then rawbase=value*refshr/eventshr;
  if not missing(adjactual) then adjbase=adjactual;
run;
data work.fpbase;
  set work.fpbase0;
  if not missing(value) and eventshr>0 and refshr>0 then rawbase=value*refshr/eventshr;
run;
data work.f90base;
  set work.f90base0;
  if not missing(value) and eventshr>0 and refshr>0 then rawbase=value*refshr/eventshr;
run;

/* Horizon summaries retain separate pair-specific analyst sets. */
proc sql;
  create table work.fsum as
  select ticker, fpedats, permno,
         mean(case when h=4 then rawbase else . end) as f4,
         std(case when h=4 then rawbase else . end) as dispraw,
         count(case when h=4 then rawbase else . end) as n4,
         mean(case when h=4 then adjbase else . end) as f4adj,
         count(case when h=4 then adjbase else . end) as n4adj,
         max(pdf) as mainpdf
  from work.fbase group by ticker, fpedats, permno;
  create table work.p84 as
  select a.ticker,a.fpedats,a.permno,mean(a.rawbase-b.rawbase) as rev84,
         mean(a.adjbase-b.adjbase) as rev84adj,count(*) as n84
  from work.fbase as a inner join work.fbase as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.permno=b.permno
   and a.estimator=b.estimator and a.analys=b.analys and a.h=4 and b.h=8
  where a.rawbase is not missing and b.rawbase is not missing
  group by a.ticker,a.fpedats,a.permno;
  create table work.p40 as
  select a.ticker,a.fpedats,a.permno,mean(a.rawbase-b.rawbase) as rev40,
         mean(a.adjbase-b.adjbase) as rev40adj,count(*) as n40
  from work.fbase as a inner join work.fbase as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.permno=b.permno
   and a.estimator=b.estimator and a.analys=b.analys and a.h=0 and b.h=4
  where a.rawbase is not missing and b.rawbase is not missing
  group by a.ticker,a.fpedats,a.permno;
  create table work.fpsum as
  select ticker,fpedats,permno,
         mean(case when h=4 then rawbase else . end) as f4p,
         std(case when h=4 then rawbase else . end) as disprp,
         count(case when h=4 then rawbase else . end) as n4p
  from work.fpbase group by ticker,fpedats,permno;
  create table work.pp84 as
  select a.ticker,a.fpedats,a.permno,mean(a.rawbase-b.rawbase) as prev84,count(*) as pn84
  from work.fpbase as a inner join work.fpbase as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.permno=b.permno
   and a.estimator=b.estimator and a.analys=b.analys and a.h=4 and b.h=8
  where a.rawbase is not missing and b.rawbase is not missing
  group by a.ticker,a.fpedats,a.permno;
  create table work.pp40 as
  select a.ticker,a.fpedats,a.permno,mean(a.rawbase-b.rawbase) as prev40,count(*) as pn40
  from work.fpbase as a inner join work.fpbase as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.permno=b.permno
   and a.estimator=b.estimator and a.analys=b.analys and a.h=0 and b.h=4
  where a.rawbase is not missing and b.rawbase is not missing
  group by a.ticker,a.fpedats,a.permno;
  create table work.f90sum as
  select ticker,fpedats,permno,
         mean(case when h=4 then rawbase else . end) as f4_90,
         std(case when h=4 then rawbase else . end) as dispraw_90,
         count(case when h=4 then rawbase else . end) as n4_90,
         max(pdf) as mainpdf90
  from work.f90base group by ticker,fpedats,permno;
  create table work.f90p84 as
  select a.ticker,a.fpedats,a.permno,mean(a.rawbase-b.rawbase) as rev84_90,count(*) as n84_90
  from work.f90base as a inner join work.f90base as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.permno=b.permno
   and a.estimator=b.estimator and a.analys=b.analys and a.h=4 and b.h=8
  where a.rawbase is not missing and b.rawbase is not missing
  group by a.ticker,a.fpedats,a.permno;
  create table work.f90p40 as
  select a.ticker,a.fpedats,a.permno,mean(a.rawbase-b.rawbase) as rev40_90,count(*) as n40_90
  from work.f90base as a inner join work.f90base as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.permno=b.permno
   and a.estimator=b.estimator and a.analys=b.analys and a.h=0 and b.h=4
  where a.rawbase is not missing and b.rawbase is not missing
  group by a.ticker,a.fpedats,a.permno;
  create table work.panel0 as
  select a.ticker,a.pends as fpedats,a.fyear,a.permno,
         a.rawbase as actual,a.adjbase as actualadj,a.refshr,a.refprc,
         f.f4,f.dispraw,f.n4,f.f4adj,f.n4adj,
         p.rev84,p.rev84adj,p.n84,q.rev40,q.rev40adj,q.n40,
         g.f4_90,g.dispraw_90,g.n4_90,g.mainpdf90,h.rev84_90,h.n84_90,j.rev40_90,j.n40_90,
         c.cov,f.mainpdf,pp.f4p,pp.disprp,pp.n4p,u.prev84,v.prev40,u.pn84,v.pn40
  from work.abase as a
  left join work.fsum as f on a.ticker=f.ticker and a.pends=f.fpedats and a.permno=f.permno
  left join work.p84 as p on a.ticker=p.ticker and a.pends=p.fpedats and a.permno=p.permno
  left join work.p40 as q on a.ticker=q.ticker and a.pends=q.fpedats and a.permno=q.permno
  left join work.fpsum as pp on a.ticker=pp.ticker and a.pends=pp.fpedats and a.permno=pp.permno
  left join work.pp84 as u on a.ticker=u.ticker and a.pends=u.fpedats and a.permno=u.permno
  left join work.pp40 as v on a.ticker=v.ticker and a.pends=v.fpedats and a.permno=v.permno
  left join work.f90sum as g on a.ticker=g.ticker and a.pends=g.fpedats and a.permno=g.permno
  left join work.f90p84 as h on a.ticker=h.ticker and a.pends=h.fpedats and a.permno=h.permno
  left join work.f90p40 as j on a.ticker=j.ticker and a.pends=j.fpedats and a.permno=j.permno
  left join work.cov as c on a.ticker=c.ticker and a.pends=c.fpedats;
quit;
data work.panel1;
  set work.panel0;
  if refprc ne . and refprc ne 0 then do;
    fe=(actual-f4)/abs(refprc);
    feadj=(actualadj-f4adj)/(abs(refprc)/refshr);
    rev84p=rev84/abs(refprc);
    rev40p=rev40/abs(refprc);
    rev84adjp=rev84adj/(abs(refprc)/refshr);
    rev40adjp=rev40adj/(abs(refprc)/refshr);
    dispp=dispraw/abs(refprc);
    fe_p=(actual-f4p)/abs(refprc);
    rev84_p=prev84/abs(refprc);
    rev40_p=prev40/abs(refprc);
    disp_p=disprp/abs(refprc);
    fe90=(actual-f4_90)/abs(refprc);
    rev84p90=rev84_90/abs(refprc);
    rev40p90=rev40_90/abs(refprc);
    dispp90=dispraw_90/abs(refprc);
  end;
  if n4>=4 then disp=dispp;
  if n4_90>=4 then disp90=dispp90;
  if n4p<4 then disp_p=.;
  keep ticker fpedats fyear permno mainpdf mainpdf90 refshr refprc actual f4 fe feadj rev84 rev40
       rev84p rev40p rev84adjp rev40adjp disp dispp cov n4 n84 n40 f4adj actualadj
       fe_p rev84_p rev40_p disp_p n4p pn84 pn40
       fe90 rev84p90 rev40p90 disp90 f4_90 rev84_90 rev40_90 n4_90 n84_90 n40_90;
run;

/* Prior-year-end accounting values use the exact dated CCM link and USD annual row. */
data work.comp0;
  set b4.funda(keep=gvkey datadate fyear indfmt datafmt popsrc consol curcd csho prcc_f ceq dlc dltt at);
  where indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C'
        and curcd='USD' and datadate>='01jan1982'd and datadate<='31dec2000'd;
run;
proc sql;
  create table work.comp1 as
  select c.gvkey,c.datadate,l.lpermno as permno,c.csho,c.prcc_f,c.ceq,c.dlc,c.dltt,c.at
  from work.comp0 as c inner join b7.ccmxpf_linktable as l
    on c.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and (missing(l.linkdt) or l.linkdt<=c.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=c.datadate);
  create table work.compmap as
  select distinct gvkey,datadate,permno from work.comp1;
  create table work.compcnt as
  select permno,datadate,count(distinct gvkey) as ngvkey
  from work.compmap group by permno,datadate;
  create table work.comp as
  select r.ticker,r.pends,r.permno,c.datadate,c.csho,c.prcc_f,c.ceq,c.dlc,c.dltt,c.at
  from work.ref0 as r left join work.compmap as m
    on r.permno=m.permno and r.refdate=m.datadate
  left join work.comp1 as c on m.gvkey=c.gvkey and m.datadate=c.datadate and m.permno=c.permno
  left join work.compcnt as k on m.permno=k.permno and m.datadate=k.datadate
  where k.ngvkey=1;
quit;
proc sort data=work.comp; by ticker pends permno; run;
data work.comp;
  set work.comp;
  by ticker pends permno;
  if first.permno and not missing(datadate);
  if csho>0 and prcc_f>0 then size=csho*prcc_f;
  if not missing(ceq) and size>0 then bm=ceq/size;
  if not missing(dlc) and not missing(dltt) and at>0 then lev=(dlc+dltt)/at;
  fpedats=pends;
  keep ticker fpedats permno size bm lev;
run;

proc sql;
  create table work.panel1u as
  select p.*
  from work.panel1 as p inner join
       (select permno,fpedats,count(*) as nrow,count(distinct ticker) as nticker
        from work.panel1 group by permno,fpedats having calculated nrow=1 and calculated nticker=1) as k
    on p.permno=k.permno and p.fpedats=k.fpedats;
quit;

/* Six monthly return/volume observations end in the prediction month (FYE−4). */
data work.panelkey;
  set work.panel1u;
  target_id=_n_;
  predmonth=year(intnx('month',fpedats,-4,'same'))*12+month(intnx('month',fpedats,-4,'same'));
run;
data work.monreq;
  set work.panelkey(keep=target_id permno predmonth);
  do k=0 to 5;
    monthid=predmonth-k;
    output;
  end;
  keep target_id permno monthid predmonth;
run;
proc sort data=work.monreq(keep=permno monthid) out=work.mkeys nodupkey;
  by permno monthid;
run;
data work.mvals;
  if _n_=1 then do;
    declare hash mkeys(dataset:'work.mkeys');
    mkeys.defineKey('permno','monthid');
    mkeys.defineDone();
  end;
  set b5.msf(keep=permno date ret prc vol hexcd
             where=(date>='01jan1982'd and date<='31dec2001'd));
  monthid=year(date)*12+month(date);
  if mkeys.check()=0;
  if not missing(prc) and not missing(vol) and vol>=0 then dollarvol=abs(prc)*vol*100/1000000;
  predflag=0;
run;
proc sql;
  create table work.monjoin as
  select r.target_id,r.monthid,r.predmonth,m.ret,m.dollarvol,m.hexcd
  from work.monreq as r left join work.mvals as m
    on r.permno=m.permno and r.monthid=m.monthid;
quit;
proc sort data=work.monjoin; by target_id monthid; run;
data work.monsum;
  set work.monjoin;
  by target_id;
  retain nret nvol rprod vol6 dnas;
  if first.target_id then do; nret=0; nvol=0; rprod=1; vol6=0; dnas=.; end;
  if not missing(ret) then do; nret=nret+1; rprod=rprod*(1+ret); end;
  if not missing(dollarvol) then do; nvol=nvol+1; vol6=vol6+dollarvol; end;
  if monthid=predmonth and not missing(hexcd) then dnas=(hexcd=3);
  if last.target_id then do;
    if nret=6 then ret6=rprod-1;
    if nvol=6 then vol=vol6;
    output;
  end;
  keep target_id nret nvol ret6 vol dnas;
run;
proc sort data=work.comp; by ticker fpedats permno; run;
proc sort data=work.panelkey; by ticker fpedats permno; run;
data work.panel2;
  merge work.panelkey(in=a) work.comp;
  by ticker fpedats permno;
  if a;
run;
proc sort data=work.panel2; by target_id; run;
proc sort data=work.monsum; by target_id; run;
data work.panel3;
  merge work.panel2(in=a) work.monsum;
  by target_id;
  if a;
run;

/* Rank each variable in its available annual population; zero-news rows remain in ranks. */
data work.rankbase;
  set work.panel3;
  year=year(fpedats);
  if not missing(rev84p) and rev84p ne 0 then news=sign(rev84p);
  fe0=fe; rev840=rev84p; rev400=rev40p; disp0=disp; size0=size; bm0=bm;
  cov0=cov; lev0=lev; ret60=ret6; vol0=vol;
  feadj0=feadj; rev84a0=rev84adjp; rev40a0=rev40adjp;
  fe90_0=fe90; rev8490_0=rev84p90; rev4090_0=rev40p90; disp90_0=disp90;
  fep0=fe_p; rev84p0=rev84_p; rev40p0=rev40_p; dispp0=disp_p;
run;
proc sort data=work.rankbase; by year; run;
proc rank data=work.rankbase out=work.ranked groups=100 ties=mean;
  by year;
  var fe0 rev840 rev400 disp0 size0 bm0 cov0 lev0 ret60 vol0 feadj0 rev84a0 rev40a0
      fe90_0 rev8490_0 rev4090_0 disp90_0 fep0 rev84p0 rev40p0 dispp0;
  ranks rfe rrev84 rrev40 rdisp rsize rbm rcov rlev rret6 rvol rfeadj rrev84adj rrev40adj
        rfe90 rrev8490 rrev4090 rdisp90 rfe_p rrev84_p rrev40_p rdisp_p;
run;
data work.ranked work.complete;
  set work.ranked;
  array rr rfe rrev84 rrev40 rdisp rsize rbm rcov rlev rret6 rvol rfeadj rrev84adj rrev40adj
          rfe90 rrev8490 rrev4090 rdisp90 rfe_p rrev84_p rrev40_p rdisp_p;
  do over rr; if not missing(rr) then rr=rr/99; end;
  complete=(not missing(fe) and not missing(rev84p) and not missing(rev40p)
            and not missing(disp) and not missing(size) and not missing(bm)
            and not missing(cov) and not missing(lev) and not missing(ret6)
            and not missing(vol) and not missing(dnas) and abs(fe)<=1);
  if complete then output work.complete;
  output work.ranked;
run;
proc rank data=work.complete out=work.commonrank groups=100 ties=mean;
  by year;
  var fe0 rev840 rev400 disp0 size0 bm0 cov0 lev0 ret60 vol0;
  ranks cfe crev84 crev40 cdisp csize cbm ccov clev cret6 cvol;
run;
data work.commonrank;
  set work.commonrank;
  array cr cfe crev84 crev40 cdisp csize cbm ccov clev cret6 cvol;
  do over cr; if not missing(cr) then cr=cr/99; end;
  keep ticker fpedats permno cfe crev84 crev40 cdisp csize cbm ccov clev cret6 cvol;
run;
proc sort data=work.commonrank; by ticker fpedats permno; run;
proc sort data=work.ranked; by ticker fpedats permno; run;
data out.forecast_underreact;
  merge work.ranked(in=a) work.commonrank;
  by ticker fpedats permno;
  if a;
  label fe='Forecast error ratio' rev84p='Prior revision ratio' rev40p='Subsequent revision ratio'
        mainpdf='Selected forecast share basis' mainpdf90='Selected 90-day share basis'
        rfe='FE rank' rrev84='REV84 rank' rrev40='REV40 rank' rdisp='Dispersion rank'
        rsize='Size rank' rbm='Book-to-market rank' rcov='Coverage rank'
        rlev='Leverage rank' rret6='Six-month return rank' rvol='Dollar volume rank'
        rfeadj='Vendor-adjusted FE rank' rrev84adj='Vendor-adjusted REV84 rank'
        rrev40adj='Vendor-adjusted REV40 rank' rfe_p='P-only FE rank'
        rrev84_p='P-only REV84 rank' rrev40_p='P-only REV40 rank'
        rdisp_p='P-only dispersion rank' rfe90='90-day FE rank'
        rrev8490='90-day REV84 rank' rrev4090='90-day REV40 rank'
        rdisp90='90-day dispersion rank' dnas='NASDAQ indicator';
run;

/* Aggregate coverage and sample counts only; no input rows are printed. */
proc sql;
  title 'Construction counts';
  select count(*) as annual_actuals format=comma12., count(distinct ticker) as tickers format=comma12.
  from work.araw;
  select pdf,count(*) as selected_detail_rows format=comma12. from work.fraw group by pdf;
  select pdf,count(*) as primary_only_detail_rows format=comma12. from work.frawp group by pdf;
  select mainpdf,count(*) as firm_periods format=comma12. from work.fsum group by mainpdf;
  select mainpdf90,count(*) as firm_periods_90 format=comma12. from work.f90sum group by mainpdf90;
  select count(distinct f.rowid) as exact_raw_forecasts format=comma12.,
         count(distinct l.rowid) as linked_records format=comma12.
  from work.fraw as f left join work.flnk as l on f.rowid=l.rowid;
  select count(*) as actuals_with_daily_basis format=comma12.,
         sum(not missing(actual) and not missing(f4)) as with_actual_and_f4 format=comma12.,
         sum(not missing(rev84p)) as with_rev84 format=comma12.,
         sum(not missing(rev40p)) as with_rev40 format=comma12.,
         sum(not missing(disp)) as with_dispersion format=comma12.
  from work.panel1;
  select count(*) as unique_security_periods format=comma12. from work.panel1u;
  select count(*) as comp_key_rows format=comma12.,
         sum(not missing(size)) as with_size format=comma12.,
         sum(not missing(bm)) as with_bm format=comma12.,
         sum(not missing(lev)) as with_lev format=comma12.
  from work.panel2;
  select count(*) as market_key_rows format=comma12.,
         sum(not missing(ret6)) as with_ret6 format=comma12.,
         sum(not missing(vol)) as with_volume format=comma12.,
         sum(not missing(dnas)) as with_dnas format=comma12.
  from work.panel3;
  select count(*) as complete_control_rows format=comma12.,
         sum(not missing(news) and news<0) as negative_news format=comma12.,
         sum(not missing(news) and news>0) as positive_news format=comma12.,
         sum(not missing(rev84p) and rev84p=0) as zero_news format=comma12.
  from work.ranked where complete=1;
  select count(*) as fe_bad_rows format=comma12.,count(distinct fyear) as fe_bad_years
  from work.ranked
  where nmiss(fe,rfe,rrev84,rdisp,rsize,rbm,rcov,rlev,rret6,rvol,dnas)=0
    and abs(fe)<=1 and rev84p<0;
  select count(*) as fe_good_rows format=comma12.,count(distinct fyear) as fe_good_years
  from work.ranked
  where nmiss(fe,rfe,rrev84,rdisp,rsize,rbm,rcov,rlev,rret6,rvol,dnas)=0
    and abs(fe)<=1 and rev84p>0;
  select count(*) as rev_bad_rows format=comma12.,count(distinct fyear) as rev_bad_years
  from work.ranked
  where nmiss(fe,rev40p,rrev40,rrev84,rdisp,rsize,rbm,rcov,rlev,rret6,rvol,dnas)=0
    and abs(fe)<=1 and rev84p<0;
  select count(*) as rev_good_rows format=comma12.,count(distinct fyear) as rev_good_years
  from work.ranked
  where nmiss(fe,rev40p,rrev40,rrev84,rdisp,rsize,rbm,rcov,rlev,rret6,rvol,dnas)=0
    and abs(fe)<=1 and rev84p>0;
quit;
title;

libname b1 clear; libname b2 clear; libname b3 clear; libname b4 clear;
libname b5 clear; libname b6 clear; libname b7 clear; libname b8 clear;
libname b9 clear; libname b10 clear; libname b11 clear; libname out clear;
