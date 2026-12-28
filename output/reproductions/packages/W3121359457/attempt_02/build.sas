options errorabend nodate nonumber;

/* The runner binds every enumerated file and the catalog root before SAS starts. */
data _null_;
  length root full expected $4096;
  root=strip(sysget('ACCTREPL_SAS_ROOT'));
  if missing(root) then do; put 'ERROR: The assigned catalog root is unavailable.'; abort cancel; end;
  if substrn(root,lengthn(root),1)='/' then root=substrn(root,1,lengthn(root)-1);
  full=strip(sysget('ACCTREPL_INPUT_1')); expected=catx('/',root,'comp/d_na/funda.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 1 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_2')); expected=catx('/',root,'ibes/statsum_epsus.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 2 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_3')); expected=catx('/',root,'crsp/a_stock/dsf.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 3 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_4')); expected=catx('/',root,'crsp/a_stock/dsi.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 4 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_5')); expected=catx('/',root,'crsp/a_ccm/ccmxpf_linktable.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 5 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_6')); expected=catx('/',root,'wrdsapps/linking/iclink/ibcrsphist.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 6 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_7')); expected=catx('/',root,'ibes/det_epsus.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 7 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_8')); expected=catx('/',root,'ibes/detu_epsus.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 8 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_9')); expected=catx('/',root,'ibes/act_epsus.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 9 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_10')); expected=catx('/',root,'ibes/actu_epsus.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 10 failed its path check.'; abort cancel; end;
  full=strip(sysget('ACCTREPL_INPUT_11')); expected=catx('/',root,'frb/rates_daily.sas7bdat');
  if full ne expected or fileexist(full) ne 1 then do; put 'ERROR: Assigned input 11 failed its path check.'; abort cancel; end;
run;

libname cpl  "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname wrds "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname frb  "%sysget(ACCTREPL_SAS_ROOT)/frb" access=readonly;
libname out "data";

/* Keep only the named fields and paper-required calendar support. */
data work.comp0;
  set cpl.funda(keep=gvkey datadate fyear at ib ni ceq csho dvc dvt curcd);
  if fyear>=1983 and fyear<=1993;
run;
proc sql;
  create table work.comp_count as
  select gvkey, fyear, count(*) as nrow, count(distinct datadate) as ndate
  from work.comp0 group by gvkey, fyear;
  create table work.compu as
  select c.* from work.comp0 as c inner join work.comp_count as q
    on strip(c.gvkey)=strip(q.gvkey) and c.fyear=q.fyear
  where q.nrow=1;
quit;

data work.detsrc;
  set ibes.det_epsus(keep=TICKER CUSIP MEASURE FPI FPEDATS VALUE ANALYS ESTIMATOR ANNDATS ANNTIMS
                           ACTDATS ACTTIMS REVDATS REVTIMS PDF USFIRM CURR CURRFL report_curr);
  if ANNDATS>='01JAN1985'd and ANNDATS<='31DEC1997'd
     and upcase(strip(MEASURE))='EPS' and USFIRM=1 and upcase(strip(report_curr))='USD'
     and PDF in ('P','D') and not missing(ANALYS) and not missing(ESTIMATOR) and not missing(VALUE)
     and (FPI in ('1','2') or (FPI='0' and missing(FPEDATS)))
     and (missing(FPEDATS) or (FPEDATS>='01JAN1986'd and FPEDATS<='31DEC1996'd));
run;

data work.detsrcu;
  set ibes.detu_epsus(keep=TICKER CUSIP MEASURE FPI FPEDATS VALUE ANALYS ESTIMATOR ANNDATS ANNTIMS
                            ACTDATS ACTTIMS REVDATS REVTIMS PDF USFIRM CURR CURRFL report_curr);
  if ANNDATS>='01JAN1985'd and ANNDATS<='31DEC1997'd
     and upcase(strip(MEASURE))='EPS' and USFIRM=1 and upcase(strip(report_curr))='USD'
     and PDF in ('P','D') and not missing(ANALYS) and not missing(ESTIMATOR) and not missing(VALUE)
     and (FPI in ('1','2') or (FPI='0' and missing(FPEDATS)))
     and (missing(FPEDATS) or (FPEDATS>='01JAN1986'd and FPEDATS<='31DEC1996'd));
run;

data work.actraw;
  set ibes.act_epsus(keep=TICKER CUSIP PENDS MEASURE PDICITY ANNDATS ANNTIMS ACTDATS ACTTIMS VALUE CURR_ACT USFIRM);
  if PENDS>='01JAN1986'd and PENDS<='31DEC1996'd
     and ANNDATS>='01JAN1985'd and ANNDATS<='31DEC1997'd
     and upcase(strip(MEASURE))='EPS' and upcase(strip(PDICITY))='ANN'
     and USFIRM=1 and upcase(strip(CURR_ACT))='USD' and not missing(VALUE)
     and not missing(ANNDATS);
run;

data work.actrawu;
  set ibes.actu_epsus(keep=TICKER CUSIP PENDS MEASURE PDICITY ANNDATS ANNTIMS ACTDATS ACTTIMS VALUE CURR_ACT USFIRM);
  if PENDS>='01JAN1986'd and PENDS<='31DEC1996'd
     and ANNDATS>='01JAN1985'd and ANNDATS<='31DEC1997'd
     and upcase(strip(MEASURE))='EPS' and upcase(strip(PDICITY))='ANN'
     and USFIRM=1 and upcase(strip(CURR_ACT))='USD' and not missing(VALUE)
     and not missing(ANNDATS);
run;

data work.sumsrc;
  set ibes.statsum_epsus(keep=TICKER CUSIP STATPERS MEASURE FISCALP FPI ESTFLAG MEDEST MEANEST FPEDATS USFIRM);
  if STATPERS>='01JAN1985'd and STATPERS<='31DEC1997'd
     and upcase(strip(MEASURE))='EPS' and USFIRM=1 and ESTFLAG='P'
     and FPI in ('1','2') and not missing(FPEDATS) and not missing(MEANEST);
run;

data work.dsf0;
  set crsp.dsf(keep=PERMNO DATE RET PRC SHROUT CUSIP CFACPR CFACSHR);
  if DATE>='01JAN1985'd and DATE<='31DEC1997'd;
run;

data work.dsi0;
  set crsp.dsi(keep=DATE vwretd);
  if DATE>='01JAN1985'd and DATE<='31DEC1997'd;
run;

data work.ibl;
  set wrds.ibcrsphist(keep=TICKER PERMNO ncusip sdate edate SCORE);
  if SCORE>=0 and SCORE<=2;
run;

data work.ccml;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno lpermco linkprim linktype linkdt linkenddt);
  if linktype in ('LC','LU') and linkprim in ('P','C');
run;

data work.rate0;
  set frb.rates_daily(keep=date dgs10);
  if date>='01JAN1985'd and date<='31DEC1994'd and not missing(dgs10);
run;

/* Annual actual first-release rows. Exact timestamp ties with competing values are not resolved arbitrarily. */
proc sort data=work.actraw out=work.actsrt;
  by TICKER PENDS ANNDATS ANNTIMS ACTDATS ACTTIMS CUSIP;
run;
data work.actfirst;
  set work.actsrt;
  by TICKER PENDS;
  if first.PENDS;
  actid=_N_;
run;
proc sql;
  create table work.act_ties as
  select b.actid, count(distinct a.VALUE) as nval, count(distinct a.CUSIP) as ncusip
  from work.actfirst as b inner join work.actsrt as a
    on a.TICKER=b.TICKER and a.PENDS=b.PENDS and a.ANNDATS=b.ANNDATS
   and a.ANNTIMS=b.ANNTIMS and a.ACTDATS=b.ACTDATS and a.ACTTIMS=b.ACTTIMS
  group by b.actid;
  create table work.actfirst_ok as
  select a.* from work.actfirst as a inner join work.act_ties as t on a.actid=t.actid
  where t.nval=1 and t.ncusip<=1;
quit;

/* Date-valid analyst-to-security links; CUSIP is corroborating evidence when present. */
proc sql;
  create table work.ah0 as
  select distinct a.actid, a.TICKER, a.CUSIP, a.PENDS, a.MEASURE, a.PDICITY,
         a.ANNDATS, a.ANNTIMS, a.ACTDATS, a.ACTTIMS, a.VALUE, a.CURR_ACT, a.USFIRM,
         h.PERMNO, h.SCORE, h.ncusip
  from work.actfirst_ok as a inner join work.ibl as h
    on a.TICKER=h.TICKER and h.SCORE>=0 and h.SCORE<=2
   and h.sdate<=a.ANNDATS and (missing(h.edate) or h.edate>=a.ANNDATS)
   and (missing(a.CUSIP) or missing(h.ncusip) or
    (lengthn(strip(a.CUSIP))>=8 and lengthn(strip(h.ncusip))>=8 and
     substrn(strip(a.CUSIP),1,8)=substrn(strip(h.ncusip),1,8)));
  create table work.ahcnt as
  select actid, count(distinct PERMNO) as nperm from work.ah0 group by actid;
  create table work.ah1 as
  select h.* from work.ah0 as h inner join work.ahcnt as c on h.actid=c.actid
  where c.nperm=1;
  create table work.ac0 as
  select distinct h.actid, h.TICKER, h.CUSIP, h.PENDS, h.MEASURE, h.PDICITY,
         h.ANNDATS, h.ANNTIMS, h.ACTDATS, h.ACTTIMS, h.VALUE, h.CURR_ACT, h.USFIRM,
         h.PERMNO, c.gvkey, c.linkprim, c.linktype
  from work.ah1 as h inner join work.ccml as c
    on c.lpermno=h.PERMNO and c.linkdt<=h.ANNDATS
   and (c.linkenddt=.E or c.linkenddt>=h.ANNDATS)
   and c.linktype in ('LC','LU') and c.linkprim in ('P','C');
  create table work.accnt as
  select actid, count(distinct gvkey) as ngvkey from work.ac0 group by actid;
  create table work.amap as
  select a.* from work.ac0 as a inner join work.accnt as c on a.actid=c.actid
  where c.ngvkey=1;
  create table work.evcount as
  select gvkey, PENDS, count(distinct PERMNO) as nperm,
         count(distinct VALUE) as nvalue, count(distinct TICKER) as nticker,
         count(*) as nrow
  from work.amap group by gvkey, PENDS;
  create table work.evok as
  select a.*, e.nticker, e.nrow
  from work.amap as a inner join work.evcount as e on a.gvkey=e.gvkey and a.PENDS=e.PENDS
  where e.nperm=1 and e.nvalue=1 and e.nticker=1;
quit;
proc sort data=work.evok out=work.evsort;
  by gvkey PENDS ANNDATS ANNTIMS TICKER;
run;
data work.evfirst;
  set work.evsort;
  by gvkey PENDS;
  if first.PENDS;
  event_id=_N_;
run;

/* Match each retained actual to its unadjusted product by the exact dated source key. */
proc sql;
  create table work.act_u as
  select e.event_id, count(u.VALUE) as nmatch, count(distinct u.VALUE) as nval,
         min(u.VALUE) as value_u
  from work.evfirst as e left join work.actrawu as u
    on e.TICKER=u.TICKER and e.CUSIP=u.CUSIP and e.PENDS=u.PENDS
   and e.MEASURE=u.MEASURE and e.PDICITY=u.PDICITY and e.ANNDATS=u.ANNDATS
   and e.ANNTIMS=u.ANNTIMS and e.ACTDATS=u.ACTDATS and e.ACTTIMS=u.ACTTIMS
  group by e.event_id;
quit;
data work.evbase;
  merge work.evfirst(in=a) work.act_u;
  by event_id;
  if a;
  raw_actual_ok=(nmatch=1 and nval=1 and not missing(value_u));
  format PENDS ANNDATS ACTDATS date9. ANNTIMS ACTTIMS time8.;
run;
proc sort data=work.evbase out=work.evseq;
  by gvkey PENDS;
run;
data work.evseq;
  set work.evseq;
  by gvkey;
  retain eseq;
  if first.gvkey then eseq=0;
  eseq+1;
run;

/* Event-date share factors are needed by both the P-only and dominant-basis bridges. */
proc sql;
  create table work.efrows as
  select e.event_id, d.DATE as factor_date, d.CFACSHR as factor
  from work.evseq as e inner join work.dsf0 as d
    on d.PERMNO=e.PERMNO and d.DATE<=e.ANNDATS and d.DATE>=e.ANNDATS-7 and d.CFACSHR>0;
quit;
proc sort data=work.efrows; by event_id descending factor_date; run;
data work.efactor; set work.efrows; by event_id descending factor_date; if first.event_id; run;

/* Each analyst-estimator contributes its closest qualifying pre-announcement forecast. */
proc sql;
  create table work.precand as
  select distinct e.event_id, e.gvkey, e.PENDS as target_pends, e.PERMNO as event_permno,
         e.ANNDATS as event_ann, e.ANNTIMS as event_time,
         d.TICKER, d.CUSIP, d.FPI, d.FPEDATS, d.ANALYS, d.ESTIMATOR, d.ANNDATS,
         d.ANNTIMS, d.ACTDATS, d.ACTTIMS, d.REVDATS, d.REVTIMS, d.PDF, d.VALUE
  from work.evseq as e inner join work.detsrc as d
    on d.TICKER=e.TICKER and d.FPEDATS=e.PENDS and d.FPI in ('1','2')
   and d.ANNDATS>=e.ANNDATS-90
   and (d.ANNDATS<e.ANNDATS or (d.ANNDATS=e.ANNDATS and not missing(d.ANNTIMS)
        and not missing(e.ANNTIMS) and d.ANNTIMS<e.ANNTIMS))
   and not missing(d.ACTDATS)
   and (d.ACTDATS<e.ANNDATS or (d.ACTDATS=e.ANNDATS and not missing(d.ACTTIMS)
        and not missing(e.ANNTIMS) and d.ACTTIMS<=e.ANNTIMS))
  inner join work.ibl as h
    on d.TICKER=h.TICKER and h.PERMNO=e.PERMNO and h.SCORE>=0 and h.SCORE<=2
   and h.sdate<=d.ANNDATS and (missing(h.edate) or h.edate>=d.ANNDATS)
   and (missing(d.CUSIP) or missing(h.ncusip) or
    (lengthn(strip(d.CUSIP))>=8 and lengthn(strip(h.ncusip))>=8 and
     substrn(strip(d.CUSIP),1,8)=substrn(strip(h.ncusip),1,8)));
quit;
proc sql;
  create table work.prebasis as
  select event_id, PDF, count(distinct cats(put(ANALYS,z6.),'|',put(ESTIMATOR,z5.))) as n_basis
  from work.precand group by event_id, PDF;
quit;
proc sort data=work.prebasis; by event_id descending n_basis descending PDF; run;
data work.prebasis_pick;
  set work.prebasis;
  by event_id descending n_basis descending PDF;
  if first.event_id;
run;
proc sql;
  create table work.precand_basis as
  select p.* from work.precand as p inner join work.prebasis_pick as b
    on p.event_id=b.event_id and p.PDF=b.PDF;
quit;
proc sort data=work.precand_basis;
  by event_id ANALYS ESTIMATOR descending ANNDATS descending ANNTIMS descending ACTDATS descending ACTTIMS descending REVDATS descending REVTIMS;
run;
data work.pretop;
  set work.precand_basis;
  by event_id ANALYS ESTIMATOR descending ANNDATS descending ANNTIMS descending ACTDATS descending ACTTIMS descending REVDATS descending REVTIMS;
  if first.ESTIMATOR;
  selid=_N_;
run;
proc sql;
  create table work.preties as
  select b.selid, count(distinct c.VALUE) as nval, count(*) as nrow
  from work.pretop as b inner join work.precand_basis as c
    on b.event_id=c.event_id and b.ANALYS=c.ANALYS and b.ESTIMATOR=c.ESTIMATOR
   and b.ANNDATS=c.ANNDATS and b.ANNTIMS=c.ANNTIMS and b.ACTDATS=c.ACTDATS
   and b.ACTTIMS=c.ACTTIMS and b.REVDATS=c.REVDATS and b.REVTIMS=c.REVTIMS
  group by b.selid;
quit;
data work.prekeep;
  merge work.pretop(in=a) work.preties;
  by selid;
  if a and nval=1;
run;
proc sql;
  create table work.pre_mean as
  select event_id, mean(VALUE) as pre_mean, count(*) as n_pre, max(PDF) as pre_pdf
  from work.prekeep group by event_id;
quit;

/* P-only is retained as a separately labeled, common-row sensitivity. */
data work.prepcand; set work.precand; if PDF='P'; run;
proc sort data=work.prepcand;
  by event_id ANALYS ESTIMATOR descending ANNDATS descending ANNTIMS descending ACTDATS descending ACTTIMS descending REVDATS descending REVTIMS;
run;
data work.preptop;
  set work.prepcand;
  by event_id ANALYS ESTIMATOR descending ANNDATS descending ANNTIMS descending ACTDATS descending ACTTIMS descending REVDATS descending REVTIMS;
  if first.ESTIMATOR;
  selidp=_N_;
run;
proc sql;
  create table work.prepties as
  select b.selidp, count(distinct c.VALUE) as nval
  from work.preptop as b inner join work.prepcand as c
    on b.event_id=c.event_id and b.ANALYS=c.ANALYS and b.ESTIMATOR=c.ESTIMATOR
   and b.ANNDATS=c.ANNDATS and b.ANNTIMS=c.ANNTIMS and b.ACTDATS=c.ACTDATS
   and b.ACTTIMS=c.ACTTIMS and b.REVDATS=c.REVDATS and b.REVTIMS=c.REVTIMS
  group by b.selidp;
quit;
data work.prepkeep;
  merge work.preptop(in=a) work.prepties;
  by selidp;
  if a and nval=1;
run;
proc sql;
  create table work.pre_mean_p as
  select event_id, mean(VALUE) as pre_mean_p, count(*) as n_pre_p
  from work.prepkeep group by event_id;
quit;

/* Build current-year anchors and map the next three/previous two annual actual periods. */
proc sql;
  create table work.anchor0 as
  select c.gvkey, c.fyear, c.datadate, c.at, c.ib, c.ni, c.ceq, c.csho, c.dvc, c.dvt, c.curcd,
         e.event_id, e.TICKER, e.CUSIP, e.PERMNO, e.ANNDATS, e.ANNTIMS, e.VALUE as eps0,
         e.value_u as eps0u, e.raw_actual_ok, e.eseq
  from work.compu as c inner join work.evseq as e
    on strip(c.gvkey)=strip(e.gvkey) and c.datadate=e.PENDS
  where c.fyear>=1986 and c.fyear<=1993;
quit;
proc sort data=work.anchor0 out=work.anchor1;
  by gvkey fyear;
run;
data work.anchor1;
  set work.anchor1;
  anchor_id=_N_;
run;
proc sql;
  create table work.chain as
  select a.*, p1.event_id as prev1_id, p1.PENDS as pends_prev1, p1.PERMNO as permno_prev1, p1.VALUE as epsprev1, p1.value_u as epsprev1u,
         p2.event_id as prev2_id, p2.PENDS as pends_prev2, p2.PERMNO as permno_prev2, p2.VALUE as epsprev2, p2.value_u as epsprev2u,
         f1.event_id as fut1_id, f1.PENDS as pends1, f1.PERMNO as permno1, f1.VALUE as eps1a, f1.value_u as eps1u, f1.raw_actual_ok as raw1ok,
         f2.event_id as fut2_id, f2.PENDS as pends2, f2.PERMNO as permno2, f2.VALUE as eps2a, f2.value_u as eps2u, f2.raw_actual_ok as raw2ok,
         f3.event_id as fut3_id, f3.PENDS as pends3, f3.PERMNO as permno3, f3.VALUE as eps3a, f3.value_u as eps3u, f3.raw_actual_ok as raw3ok,
         pr1.pre_mean as pre1, pr1.n_pre as npre1, pr1.pre_pdf as pre_pdf1,
         pr2.pre_mean as pre2, pr2.n_pre as npre2, pr2.pre_pdf as pre_pdf2,
         pf.pre_mean as pre0, pf.n_pre as npre0, pf.pre_pdf as pre_pdf0,
         pr1p.pre_mean_p as pre1p, pr1p.n_pre_p as npre1p,
         pr2p.pre_mean_p as pre2p, pr2p.n_pre_p as npre2p,
         pfp.pre_mean_p as pre0p, pfp.n_pre_p as npre0p
  from work.anchor1 as a
  left join work.evseq as p1 on p1.gvkey=a.gvkey and p1.eseq=a.eseq-1
  left join work.evseq as p2 on p2.gvkey=a.gvkey and p2.eseq=a.eseq-2
  left join work.evseq as f1 on f1.gvkey=a.gvkey and f1.eseq=a.eseq+1
  left join work.evseq as f2 on f2.gvkey=a.gvkey and f2.eseq=a.eseq+2
  left join work.evseq as f3 on f3.gvkey=a.gvkey and f3.eseq=a.eseq+3
  left join work.pre_mean as pr1 on pr1.event_id=p1.event_id
  left join work.pre_mean as pr2 on pr2.event_id=p2.event_id
  left join work.pre_mean as pf on pf.event_id=a.event_id
  left join work.pre_mean_p as pr1p on pr1p.event_id=p1.event_id
  left join work.pre_mean_p as pr2p on pr2p.event_id=p2.event_id
  left join work.pre_mean_p as pfp on pfp.event_id=a.event_id;
quit;

/* Post estimates are selected separately for each exact t+1/t+2 period. */
proc sql;
  create table work.postcand as
  select distinct a.anchor_id, q.target, q.target_pends, a.PERMNO as event_permno,
         a.ANNDATS as event_ann, a.ANNTIMS as event_time, d.TICKER, d.CUSIP, d.FPI,
         d.FPEDATS, d.ANALYS, d.ESTIMATOR, d.PDF, d.ANNDATS, d.ANNTIMS, d.ACTDATS,
         d.ACTTIMS, d.REVDATS, d.REVTIMS, d.VALUE
  from work.chain as a inner join
    (select anchor_id, 1 as target, pends1 as target_pends from work.chain where not missing(pends1)
     union all
     select anchor_id, 2 as target, pends2 as target_pends from work.chain where not missing(pends2)) as q
    on q.anchor_id=a.anchor_id
  inner join work.detsrc as d
    on d.TICKER=a.TICKER and d.FPEDATS=q.target_pends and d.FPI in ('1','2')
   and d.ANNDATS<=a.ANNDATS+90
   and (d.ANNDATS>a.ANNDATS or (d.ANNDATS=a.ANNDATS and not missing(d.ANNTIMS)
        and not missing(a.ANNTIMS) and d.ANNTIMS>a.ANNTIMS))
   and not missing(d.ACTDATS) and
       (d.ACTDATS<d.ANNDATS or (d.ACTDATS=d.ANNDATS and not missing(d.ACTTIMS) and
        not missing(d.ANNTIMS) and d.ACTTIMS<=d.ANNTIMS))
  inner join work.ibl as h
    on d.TICKER=h.TICKER and h.PERMNO=a.PERMNO and h.SCORE>=0 and h.SCORE<=2
   and h.sdate<=d.ANNDATS and (missing(h.edate) or h.edate>=d.ANNDATS)
   and (missing(d.CUSIP) or missing(h.ncusip) or
    (lengthn(strip(d.CUSIP))>=8 and lengthn(strip(h.ncusip))>=8 and
     substrn(strip(d.CUSIP),1,8)=substrn(strip(h.ncusip),1,8)));
quit;
proc sql;
  create table work.postbasis as
  select anchor_id, target, PDF, count(distinct cats(put(ANALYS,z6.),'|',put(ESTIMATOR,z5.))) as n_basis
  from work.postcand group by anchor_id, target, PDF;
quit;
proc sort data=work.postbasis; by anchor_id target descending n_basis descending PDF; run;
data work.postbasis_pick;
  set work.postbasis;
  by anchor_id target descending n_basis descending PDF;
  if first.target;
run;
proc sql;
  create table work.postcand_basis as
  select p.* from work.postcand as p inner join work.postbasis_pick as b
    on p.anchor_id=b.anchor_id and p.target=b.target and p.PDF=b.PDF;
quit;
proc sort data=work.postcand_basis;
  by anchor_id target ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
run;
data work.posttop;
  set work.postcand_basis;
  by anchor_id target ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
  if first.ESTIMATOR;
  selid=_N_;
run;
proc sql;
  create table work.postties as
  select b.selid, count(distinct c.VALUE) as nval, count(*) as nrow
  from work.posttop as b inner join work.postcand_basis as c
    on b.anchor_id=c.anchor_id and b.target=c.target and b.ANALYS=c.ANALYS and b.ESTIMATOR=c.ESTIMATOR
   and b.ANNDATS=c.ANNDATS and b.ANNTIMS=c.ANNTIMS and b.ACTDATS=c.ACTDATS
   and b.ACTTIMS=c.ACTTIMS and b.REVDATS=c.REVDATS and b.REVTIMS=c.REVTIMS
  group by b.selid;
quit;
data work.postkeep;
  merge work.posttop(in=a) work.postties;
  by selid;
  if a and nval=1;
run;
proc sql;
  create table work.post_mean as
  select anchor_id, target, mean(VALUE) as post_mean, count(*) as n_post, max(PDF) as post_pdf
  from work.postkeep group by anchor_id, target;
quit;

data work.postpcand; set work.postcand; if PDF='P'; run;
proc sort data=work.postpcand;
  by anchor_id target ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
run;
data work.postptop;
  set work.postpcand;
  by anchor_id target ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
  if first.ESTIMATOR;
  selidp=_N_;
run;
proc sql;
  create table work.postpties as
  select b.selidp, count(distinct c.VALUE) as nval
  from work.postptop as b inner join work.postpcand as c
    on b.anchor_id=c.anchor_id and b.target=c.target and b.ANALYS=c.ANALYS and b.ESTIMATOR=c.ESTIMATOR
   and b.ANNDATS=c.ANNDATS and b.ANNTIMS=c.ANNTIMS and b.ACTDATS=c.ACTDATS
   and b.ACTTIMS=c.ACTTIMS and b.REVDATS=c.REVDATS and b.REVTIMS=c.REVTIMS
  group by b.selidp;
quit;
data work.postpkeep;
  merge work.postptop(in=a) work.postpties;
  by selidp;
  if a and nval=1;
run;
proc sql;
  create table work.post_mean_p as
  select anchor_id, target, mean(VALUE) as post_mean_p, count(*) as n_post_p
  from work.postpkeep group by anchor_id, target;
quit;

proc sql;
  create table work.post_u_p as
  select p.selidp, count(u.VALUE) as nmatch, count(distinct u.VALUE) as nval,
         min(u.VALUE) as value_u
  from work.postpkeep as p left join work.detsrcu as u
    on p.TICKER=u.TICKER and p.CUSIP=u.CUSIP and p.FPI=u.FPI and p.FPEDATS=u.FPEDATS
   and p.ANALYS=u.ANALYS and p.ESTIMATOR=u.ESTIMATOR and p.ANNDATS=u.ANNDATS
   and p.ANNTIMS=u.ANNTIMS and p.ACTDATS=u.ACTDATS and p.ACTTIMS=u.ACTTIMS
   and p.REVDATS=u.REVDATS and p.REVTIMS=u.REVTIMS and p.PDF=u.PDF
  group by p.selidp;
  create table work.qfrows_p as
  select p.selidp, d.DATE as factor_date, d.CFACSHR as factor
  from work.postpkeep as p inner join work.dsf0 as d
    on d.PERMNO=p.event_permno and d.DATE<=p.ANNDATS and d.DATE>=p.ANNDATS-7 and d.CFACSHR>0;
quit;
proc sort data=work.qfrows_p; by selidp descending factor_date; run;
data work.qfactor_p; set work.qfrows_p; by selidp descending factor_date; if first.selidp; run;
data work.post_pair_p;
  merge work.postpkeep(in=a) work.post_u_p(rename=(nmatch=raw_nmatch nval=raw_nvalue value_u=forecast_raw))
        work.qfactor_p(rename=(factor_date=forecast_factor_date factor=forecast_factor));
  by selidp;
  if a;
run;
proc sql;
  create table work.post_bridge_p as
  select p.anchor_id,p.target,
         mean(p.forecast_raw*e.factor/p.forecast_factor) as post_raw_p,
         count(*) as nsel,
         sum(p.raw_nmatch=1 and p.raw_nvalue=1 and not missing(p.forecast_raw)
           and not missing(p.forecast_factor) and not missing(e.factor)) as nfull,
         sum(e.factor ne p.forecast_factor) as nsplit,
         min(p.forecast_factor_date) as factor_date_min,
         max(p.forecast_factor_date) as factor_date_max
  from work.post_pair_p as p left join work.chain as a on p.anchor_id=a.anchor_id
  left join work.efactor as e on a.event_id=e.event_id
  group by p.anchor_id,p.target;
quit;

/* FPI=0 LTG is intentionally selected without a target-period date. */
proc sql;
  create table work.lgtcand as
  select distinct a.anchor_id, a.PERMNO as event_permno, a.ANNDATS as event_ann,
         a.ANNTIMS as event_time, d.TICKER, d.CUSIP, d.FPI, d.FPEDATS, d.ANALYS,
         d.ESTIMATOR, d.PDF, d.ANNDATS, d.ANNTIMS, d.ACTDATS, d.ACTTIMS, d.REVDATS, d.REVTIMS, d.VALUE
  from work.chain as a inner join work.detsrc as d
    on d.TICKER=a.TICKER and d.FPI='0' and missing(d.FPEDATS)
   and d.ANNDATS<=a.ANNDATS+90
   and (d.ANNDATS>a.ANNDATS or (d.ANNDATS=a.ANNDATS and not missing(d.ANNTIMS)
        and not missing(a.ANNTIMS) and d.ANNTIMS>a.ANNTIMS))
   and not missing(d.ACTDATS) and
       (d.ACTDATS<d.ANNDATS or (d.ACTDATS=d.ANNDATS and not missing(d.ACTTIMS) and
        not missing(d.ANNTIMS) and d.ACTTIMS<=d.ANNTIMS))
  inner join work.ibl as h
    on d.TICKER=h.TICKER and h.PERMNO=a.PERMNO and h.SCORE>=0 and h.SCORE<=2
   and h.sdate<=d.ANNDATS and (missing(h.edate) or h.edate>=d.ANNDATS)
   and (missing(d.CUSIP) or missing(h.ncusip) or
    (lengthn(strip(d.CUSIP))>=8 and lengthn(strip(h.ncusip))>=8 and
     substrn(strip(d.CUSIP),1,8)=substrn(strip(h.ncusip),1,8)));
quit;
proc sql;
  create table work.lgtbasis as
  select anchor_id, PDF, count(distinct cats(put(ANALYS,z6.),'|',put(ESTIMATOR,z5.))) as n_basis
  from work.lgtcand group by anchor_id, PDF;
quit;
proc sort data=work.lgtbasis; by anchor_id descending n_basis descending PDF; run;
data work.lgtbasis_pick;
  set work.lgtbasis;
  by anchor_id descending n_basis descending PDF;
  if first.anchor_id;
run;
proc sql;
  create table work.lgtcand_basis as
  select l.* from work.lgtcand as l inner join work.lgtbasis_pick as b
    on l.anchor_id=b.anchor_id and l.PDF=b.PDF;
quit;
proc sort data=work.lgtcand_basis;
  by anchor_id ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
run;
data work.lgttop;
  set work.lgtcand_basis;
  by anchor_id ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
  if first.ESTIMATOR;
  selid=_N_;
run;
proc sql;
  create table work.lgtties as
  select b.selid, count(distinct c.VALUE) as nval, count(*) as nrow
  from work.lgttop as b inner join work.lgtcand_basis as c
    on b.anchor_id=c.anchor_id and b.ANALYS=c.ANALYS and b.ESTIMATOR=c.ESTIMATOR
   and b.ANNDATS=c.ANNDATS and b.ANNTIMS=c.ANNTIMS and b.ACTDATS=c.ACTDATS
   and b.ACTTIMS=c.ACTTIMS and b.REVDATS=c.REVDATS and b.REVTIMS=c.REVTIMS
  group by b.selid;
quit;
data work.lgtkeep;
  merge work.lgttop(in=a) work.lgtties;
  by selid;
  if a and nval=1;
run;
proc sql;
  create table work.lgt_mean as
  select anchor_id, mean(VALUE) as ltg, count(*) as n_ltg, max(PDF) as ltg_pdf
  from work.lgtkeep group by anchor_id;
quit;

data work.lgtpcand; set work.lgtcand; if PDF='P'; run;
proc sort data=work.lgtpcand;
  by anchor_id ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
run;
data work.lgtptop;
  set work.lgtpcand;
  by anchor_id ANALYS ESTIMATOR ANNDATS ANNTIMS ACTDATS ACTTIMS REVDATS REVTIMS;
  if first.ESTIMATOR;
  selidp=_N_;
run;
proc sql;
  create table work.lgtpties as
  select b.selidp, count(distinct c.VALUE) as nval
  from work.lgtptop as b inner join work.lgtpcand as c
    on b.anchor_id=c.anchor_id and b.ANALYS=c.ANALYS and b.ESTIMATOR=c.ESTIMATOR
   and b.ANNDATS=c.ANNDATS and b.ANNTIMS=c.ANNTIMS and b.ACTDATS=c.ACTDATS
   and b.ACTTIMS=c.ACTTIMS and b.REVDATS=c.REVDATS and b.REVTIMS=c.REVTIMS
  group by b.selidp;
quit;
data work.lgtpkeep;
  merge work.lgtptop(in=a) work.lgtpties;
  by selidp;
  if a and nval=1;
run;
proc sql;
  create table work.lgt_mean_p as
  select anchor_id, mean(VALUE) as ltg_p, count(*) as n_ltg_p
  from work.lgtpkeep group by anchor_id;
quit;

proc sql;
  create table work.lgt_u_p as
  select p.selidp,count(u.VALUE) as nmatch,count(distinct u.VALUE) as nval,min(u.VALUE) as value_u
  from work.lgtpkeep as p left join work.detsrcu as u
    on p.TICKER=u.TICKER and p.CUSIP=u.CUSIP and p.FPI=u.FPI and missing(u.FPEDATS)
   and p.ANALYS=u.ANALYS and p.ESTIMATOR=u.ESTIMATOR and p.ANNDATS=u.ANNDATS
   and p.ANNTIMS=u.ANNTIMS and p.ACTDATS=u.ACTDATS and p.ACTTIMS=u.ACTTIMS
   and p.REVDATS=u.REVDATS and p.REVTIMS=u.REVTIMS and p.PDF=u.PDF
  group by p.selidp;
  create table work.lgt_bridge_p as
  select p.anchor_id,mean(u.value_u) as ltg_raw_p,count(*) as nsel,
         sum(u.nmatch=1 and u.nval=1 and not missing(u.value_u)) as nfull
  from work.lgtpkeep as p left join work.lgt_u_p as u on p.selidp=u.selidp
  group by p.anchor_id;
quit;

/* Summary snapshot comparison: latest primary annual snapshot before the same t announcement. */
proc sql;
  create table work.sumcand as
  select distinct a.anchor_id, s.STATPERS, s.MEANEST
  from work.chain as a inner join work.sumsrc as s
    on s.TICKER=a.TICKER and s.FPEDATS=a.datadate and s.STATPERS>=a.ANNDATS-90
   and s.STATPERS<=a.ANNDATS and s.FPI in ('1','2');
quit;
proc sort data=work.sumcand;
  by anchor_id descending STATPERS;
run;
data work.sumpick;
  set work.sumcand;
  by anchor_id descending STATPERS;
  if first.anchor_id;
run;

/* Pair selected detail estimates with exact unadjusted records. */
proc sql;
  create table work.pre_u as
  select p.selid, count(u.VALUE) as nmatch, count(distinct u.VALUE) as nval, min(u.VALUE) as value_u
  from work.prekeep as p left join work.detsrcu as u
    on p.TICKER=u.TICKER and p.CUSIP=u.CUSIP and p.FPI=u.FPI and p.FPEDATS=u.FPEDATS
   and p.ANALYS=u.ANALYS and p.ESTIMATOR=u.ESTIMATOR and p.ANNDATS=u.ANNDATS
   and p.ANNTIMS=u.ANNTIMS and p.ACTDATS=u.ACTDATS and p.ACTTIMS=u.ACTTIMS
   and p.REVDATS=u.REVDATS and p.REVTIMS=u.REVTIMS and p.PDF=u.PDF
  group by p.selid;
  create table work.post_u as
  select p.selid, count(u.VALUE) as nmatch, count(distinct u.VALUE) as nval, min(u.VALUE) as value_u
  from work.postkeep as p left join work.detsrcu as u
    on p.TICKER=u.TICKER and p.CUSIP=u.CUSIP and p.FPI=u.FPI and p.FPEDATS=u.FPEDATS
   and p.ANALYS=u.ANALYS and p.ESTIMATOR=u.ESTIMATOR and p.ANNDATS=u.ANNDATS
   and p.ANNTIMS=u.ANNTIMS and p.ACTDATS=u.ACTDATS and p.ACTTIMS=u.ACTTIMS
   and p.REVDATS=u.REVDATS and p.REVTIMS=u.REVTIMS and p.PDF=u.PDF
  group by p.selid;
  create table work.lgt_u as
  select p.selid, count(u.VALUE) as nmatch, count(distinct u.VALUE) as nval, min(u.VALUE) as value_u
  from work.lgtkeep as p left join work.detsrcu as u
    on p.TICKER=u.TICKER and p.CUSIP=u.CUSIP and p.FPI=u.FPI and missing(u.FPEDATS)
   and p.ANALYS=u.ANALYS and p.ESTIMATOR=u.ESTIMATOR and p.ANNDATS=u.ANNDATS
   and p.ANNTIMS=u.ANNTIMS and p.ACTDATS=u.ACTDATS and p.ACTTIMS=u.ACTTIMS
   and p.REVDATS=u.REVDATS and p.REVTIMS=u.REVTIMS and p.PDF=u.PDF
  group by p.selid;
quit;

/* Last observed CRSP share factor on or before each actual/forecast announcement. */
proc sql;
  create table work.pfrows as
  select p.selid, d.DATE as factor_date, d.CFACSHR as factor
  from work.prekeep as p inner join work.dsf0 as d
    on d.PERMNO=p.event_permno and d.DATE<=p.ANNDATS and d.DATE>=p.ANNDATS-7 and d.CFACSHR>0;
  create table work.qfrows as
  select p.selid, d.DATE as factor_date, d.CFACSHR as factor
  from work.postkeep as p inner join work.dsf0 as d
    on d.PERMNO=p.event_permno and d.DATE<=p.ANNDATS and d.DATE>=p.ANNDATS-7 and d.CFACSHR>0;
  create table work.lfrows as
  select p.selid, d.DATE as factor_date, d.CFACSHR as factor
  from work.lgtkeep as p inner join work.dsf0 as d
    on d.PERMNO=p.event_permno and d.DATE<=p.ANNDATS and d.DATE>=p.ANNDATS-7 and d.CFACSHR>0;
quit;
proc sort data=work.pfrows; by selid descending factor_date; run;
data work.pfactor; set work.pfrows; by selid descending factor_date; if first.selid; run;
proc sort data=work.qfrows; by selid descending factor_date; run;
data work.qfactor; set work.qfrows; by selid descending factor_date; if first.selid; run;
proc sort data=work.lfrows; by selid descending factor_date; run;
data work.lfactor; set work.lfrows; by selid descending factor_date; if first.selid; run;
proc sql;
  create table work.pre_u_p as
  select p.selidp, count(u.VALUE) as nmatch, count(distinct u.VALUE) as nval,
         min(u.VALUE) as value_u
  from work.prepkeep as p left join work.detsrcu as u
    on p.TICKER=u.TICKER and p.CUSIP=u.CUSIP and p.FPI=u.FPI and p.FPEDATS=u.FPEDATS
   and p.ANALYS=u.ANALYS and p.ESTIMATOR=u.ESTIMATOR and p.ANNDATS=u.ANNDATS
   and p.ANNTIMS=u.ANNTIMS and p.ACTDATS=u.ACTDATS and p.ACTTIMS=u.ACTTIMS
   and p.REVDATS=u.REVDATS and p.REVTIMS=u.REVTIMS and p.PDF=u.PDF
  group by p.selidp;
  create table work.pfrows_p as
  select p.selidp, d.DATE as factor_date, d.CFACSHR as factor
  from work.prepkeep as p inner join work.dsf0 as d
    on d.PERMNO=p.event_permno and d.DATE<=p.ANNDATS and d.DATE>=p.ANNDATS-7 and d.CFACSHR>0;
quit;
proc sort data=work.pfrows_p; by selidp descending factor_date; run;
data work.pfactor_p; set work.pfrows_p; by selidp descending factor_date; if first.selidp; run;
data work.pre_pair_p;
  merge work.prepkeep(in=a) work.pre_u_p(rename=(nmatch=raw_nmatch nval=raw_nvalue value_u=forecast_raw))
        work.pfactor_p(rename=(factor_date=forecast_factor_date factor=forecast_factor));
  by selidp;
  if a;
run;

/* Recompute the raw aligned consensus after carrying both date factors on each selected analyst row. */
data work.pre_pair;
  merge work.prekeep(in=a) work.pre_u(rename=(nmatch=raw_nmatch nval=raw_nvalue value_u=forecast_raw))
        work.pfactor(rename=(factor_date=forecast_factor_date factor=forecast_factor));
  by selid;
  if a;
run;
proc sql;
  create table work.pre_bridge as
  select p.event_id, mean(p.VALUE) as adjmean_common, mean(p.forecast_raw) as rawmean_unaligned,
         mean(p.forecast_raw*ea.factor/p.forecast_factor) as rawmean_bridge,
         mean(p.VALUE/p.forecast_raw) as ibes_adj_ratio,
         mean(ea.factor/p.forecast_factor) as crsp_factor_ratio,
         mean(abs(p.VALUE/p.forecast_raw-ea.factor/p.forecast_factor)) as mean_factor_gap,
         min(p.forecast_factor_date) as forecast_factor_date_min,
         max(p.forecast_factor_date) as forecast_factor_date_max,
         count(*) as nsel, sum(p.raw_nmatch=1 and p.raw_nvalue=1 and not missing(p.forecast_raw)
           and not missing(p.forecast_factor) and not missing(ea.factor)) as nfull,
         sum(ea.factor ne p.forecast_factor) as nsplit
  from work.pre_pair as p left join work.efactor as ea on p.event_id=ea.event_id
  group by p.event_id;
  create table work.event_meet as
  select b.event_id, b.adjmean_common, b.rawmean_unaligned, b.rawmean_bridge,
         b.ibes_adj_ratio,b.crsp_factor_ratio,b.mean_factor_gap,
         b.forecast_factor_date_min,b.forecast_factor_date_max,b.nsel,b.nfull,b.nsplit,
         e.VALUE as actual_adj, e.value_u as actual_raw, e.raw_actual_ok,
         ef.factor as fact_actual, ef.factor_date as actual_factor_date,
         e.VALUE-b.adjmean_common as diff_adj_unrounded,
         e.value_u-b.rawmean_unaligned as diff_unaligned_unrounded,
         e.value_u-b.rawmean_bridge as diff_bridge_unrounded,
         round(e.VALUE-b.adjmean_common,0.0000001) as diff_adj,
         round(e.value_u-b.rawmean_unaligned,0.0000001) as diff_unaligned,
         round(e.value_u-b.rawmean_bridge,0.0000001) as diff_bridge,
         (round(e.VALUE-b.adjmean_common,0.0000001)>=-0.005) as meet_adj,
         (round(e.value_u-b.rawmean_unaligned,0.0000001)>=-0.005) as meet_unaligned,
         (round(e.value_u-b.rawmean_bridge,0.0000001)>=-0.005) as meet_bridge,
         ((e.VALUE-b.adjmean_common)>=-0.005) as meet_adj_unrounded,
         ((e.value_u-b.rawmean_unaligned)>=-0.005) as meet_unaligned_unrounded,
         ((e.value_u-b.rawmean_bridge)>=-0.005) as meet_bridge_unrounded,
         ((round(e.VALUE-b.adjmean_common,0.0000001)>=-0.005) ne ((e.VALUE-b.adjmean_common)>=-0.005)) as round_recoded_adj,
         ((round(e.value_u-b.rawmean_unaligned,0.0000001)>=-0.005) ne ((e.value_u-b.rawmean_unaligned)>=-0.005)) as round_recoded_unaligned,
         ((round(e.value_u-b.rawmean_bridge,0.0000001)>=-0.005) ne ((e.value_u-b.rawmean_bridge)>=-0.005)) as round_recoded_bridge,
         (abs(round(e.VALUE-b.adjmean_common,0.0000001)+0.005)<=0.00000005) as halfcent_adj,
         (abs(round(e.value_u-b.rawmean_unaligned,0.0000001)+0.005)<=0.00000005) as halfcent_unaligned,
         (abs(round(e.value_u-b.rawmean_bridge,0.0000001)+0.005)<=0.00000005) as halfcent_bridge,
         (round(e.VALUE-b.adjmean_common,0.0000001) ne round(e.value_u-b.rawmean_unaligned,0.0000001)) as recoded_unaligned,
         (round(e.VALUE-b.adjmean_common,0.0000001) ne round(e.value_u-b.rawmean_bridge,0.0000001)) as recoded
  from work.pre_bridge as b inner join work.evseq as e on b.event_id=e.event_id
  left join work.efactor as ef on e.event_id=ef.event_id;
quit;
proc sql;
  create table work.pre_bridge_p as
  select p.event_id,
         mean(p.forecast_raw*e.factor/p.forecast_factor) as pre_raw_p,
         count(*) as nsel,
         sum(p.raw_nmatch=1 and p.raw_nvalue=1 and not missing(p.forecast_raw)
           and not missing(p.forecast_factor) and not missing(e.factor)) as nfull
  from work.pre_pair_p as p left join work.efactor as e on p.event_id=e.event_id
  group by p.event_id;
quit;

/* Forecast bridge means are based on the same selected analysts as adjusted estimates. */
data work.post_pair;
  merge work.postkeep(in=a) work.post_u(rename=(nmatch=raw_nmatch nval=raw_nvalue value_u=forecast_raw))
        work.qfactor(rename=(factor_date=forecast_factor_date factor=forecast_factor));
  by selid;
  if a;
run;
proc sql;
  create table work.post_bridge as
  select p.anchor_id, p.target,
         mean(p.VALUE) as post_adj_common,
         mean(p.forecast_raw*ea.factor/p.forecast_factor) as post_raw_bridge,
         count(*) as nsel,
         sum(p.raw_nmatch=1 and p.raw_nvalue=1 and not missing(p.forecast_raw)
           and not missing(p.forecast_factor) and not missing(ea.factor)) as nfull,
         sum(ea.factor ne p.forecast_factor) as nsplit,
         min(p.forecast_factor_date) as forecast_factor_date_min,
         max(p.forecast_factor_date) as forecast_factor_date_max
  from work.post_pair as p left join work.chain as a on p.anchor_id=a.anchor_id
  left join work.efactor as ea on a.event_id=ea.event_id
  group by p.anchor_id,p.target;
  create table work.lgt_pair as
  select l.selid, l.anchor_id, l.VALUE, u.value_u as value_u,
         u.nmatch as raw_nmatch, u.nval as raw_nvalue,
         f.factor_date as fdate, f.factor as ffactor
  from work.lgtkeep as l left join work.lgt_u as u on l.selid=u.selid
  left join work.lfactor as f on l.selid=f.selid;
  create table work.lgt_bridge as
  select p.anchor_id, mean(p.VALUE) as ltg_adj, mean(p.value_u) as ltg_raw,
         count(*) as nsel,
         sum(p.raw_nmatch=1 and p.raw_nvalue=1 and not missing(p.value_u)) as nfull,
         min(p.fdate) as forecast_factor_date_min,max(p.fdate) as forecast_factor_date_max
  from work.lgt_pair as p group by p.anchor_id;
quit;

/* Unique Compustat firm/fiscal-year rows; ambiguous year rows are not hidden. */
proc sql;
  create table work.paywide as
  select c.gvkey,c.fyear,c.datadate,c.at,c.ib,c.ni,c.ceq,c.csho,c.dvc,c.dvt,c.curcd,
         l1.at as at1,l1.ib as ib1,l1.ni as ni1,l1.dvc as dvc1,l1.dvt as dvt1,l1.curcd as cur1,
         l2.at as at2,l2.ib as ib2,l2.ni as ni2,l2.dvc as dvc2,l2.dvt as dvt2,l2.curcd as cur2,
         l3.at as at3,l3.ib as ib3,l3.ni as ni3,l3.dvc as dvc3,l3.dvt as dvt3,l3.curcd as cur3
  from work.compu as c
  left join work.compu as l1 on strip(l1.gvkey)=strip(c.gvkey) and l1.fyear=c.fyear-1
  left join work.compu as l2 on strip(l2.gvkey)=strip(c.gvkey) and l2.fyear=c.fyear-2
  left join work.compu as l3 on strip(l3.gvkey)=strip(c.gvkey) and l3.fyear=c.fyear-3;
quit;

/* Price/date joins are explicit calendar-month comparisons. */
proc sql;
  create table work.price_month_rows as
  select a.anchor_id, d.DATE as price_date, abs(d.PRC) as price_raw0,
         d.CFACSHR as price_factor, d.CFACPR as price_factor_pr,
         d.SHROUT as shrout_price
  from work.anchor1 as a inner join work.dsf0 as d
    on d.PERMNO=a.PERMNO and year(d.DATE)=year(intnx('month',a.datadate,3,'same'))
   and month(d.DATE)=month(intnx('month',a.datadate,3,'same'))
  where not missing(d.PRC) and d.CFACSHR>0;
  create table work.price_exact_rows as
  select a.anchor_id, d.DATE as price_exact_date, abs(d.PRC) as price_exact_raw,
         d.CFACSHR as price_exact_factor
  from work.anchor1 as a inner join work.dsf0 as d
    on d.PERMNO=a.PERMNO and d.DATE>=intnx('month',a.datadate,3,'same')
   and d.DATE<=intnx('month',a.datadate,3,'same')+7
  where not missing(d.PRC) and d.CFACSHR>0;
  create table work.fye_rows as
  select a.anchor_id, d.DATE as fye_factor_date, d.CFACSHR as fye_factor,
         d.SHROUT as crsp_shrout_fye
  from work.anchor1 as a inner join work.dsf0 as d
    on d.PERMNO=a.PERMNO and d.DATE<=a.datadate and d.DATE>=a.datadate-7 and d.CFACSHR>0;
quit;
proc sort data=work.price_month_rows; by anchor_id descending price_date; run;
data work.price_month; set work.price_month_rows; by anchor_id descending price_date; if first.anchor_id; run;
proc sort data=work.price_exact_rows; by anchor_id price_exact_date; run;
data work.price_exact; set work.price_exact_rows; by anchor_id price_exact_date; if first.anchor_id; run;
proc sort data=work.fye_rows; by anchor_id descending fye_factor_date; run;
data work.fye_factor; set work.fye_rows; by anchor_id descending fye_factor_date; if first.anchor_id; run;

/* Risk-free rate: last available rate at close and fiscal-month average sensitivity. */
proc sql;
  create table work.rfrows as
  select a.anchor_id, r.date as rfdate, r.dgs10
  from work.anchor1 as a inner join work.rate0 as r
    on r.date<=a.datadate and r.date>=a.datadate-7;
  create table work.rfavg as
  select a.anchor_id, mean(r.dgs10) as rf_month_pct, count(r.dgs10) as n_rf_month
  from work.anchor1 as a left join work.rate0 as r
    on year(r.date)=year(a.datadate) and month(r.date)=month(a.datadate)
  group by a.anchor_id;
quit;
proc sort data=work.rfrows; by anchor_id descending rfdate; run;
data work.rf_last; set work.rfrows; by anchor_id descending rfdate; if first.anchor_id; run;

/* Select the 250 market sessions first, then count matched firm/index returns. */
proc sql;
  create table work.mktdays0 as
  select a.anchor_id, i.DATE, i.vwretd
  from work.anchor1 as a inner join work.dsi0 as i
    on i.DATE<a.ANNDATS;
quit;
proc sort data=work.mktdays0; by anchor_id descending DATE; run;
data work.mktdays;
  set work.mktdays0;
  by anchor_id descending DATE;
  retain nday;
  if first.anchor_id then nday=0;
  nday+1;
  if nday<=250 then output;
run;
proc sql;
  create table work.betrows0 as
  select m.anchor_id, a.PERMNO, m.DATE, d.RET, m.vwretd
  from work.mktdays as m inner join work.anchor1 as a on m.anchor_id=a.anchor_id
  left join work.dsf0 as d on d.PERMNO=a.PERMNO and d.DATE=m.DATE;
quit;
data work.betrows;
  set work.betrows0;
  if not missing(RET) and not missing(vwretd);
run;
proc sort data=work.betrows; by anchor_id DATE; run;
proc reg data=work.betrows outest=work.beta_est rsquare noprint;
  by anchor_id;
  model RET=vwretd;
run;
proc sql;
  create table work.betan as select anchor_id, count(*) as n_beta
    from work.betrows group by anchor_id;
  create table work.mktn as select anchor_id, count(*) as n_market_days
    from work.mktdays group by anchor_id;
quit;
proc sort data=work.beta_est; by anchor_id; run;
proc sort data=work.betan; by anchor_id; run;
proc sort data=work.mktn; by anchor_id; run;
data work.beta;
  merge work.beta_est(in=a) work.betan work.mktn;
  by anchor_id;
  if a and _TYPE_='PARMS' and n_beta=250 and n_market_days=250 and _EDF_=248;
  beta=vwretd;
  keep anchor_id beta _RSQ_ _EDF_ n_beta n_market_days;
run;

/* Primary and alternative payout histories; no zero-fill for missing dividends or income. */
data work.payout;
  set work.paywide;
  array nn[3] ni1-ni3; array ii[3] ib1-ib3;
  array aa[3] at1-at3; array dc[3] dvc1-dvc3; array dt[3] dvt1-dvt3;
  array cc[3] $ cur1-cur3;
  array rn[3] rn1-rn3; array ri[3] ri1-ri3; array rd[3] rd1-rd3;
  array rt[3] rt1-rt3;
  do j=1 to 3;
    rn[j]=.; ri[j]=.; rd[j]=.; rt[j]=.;
    if cc[j]='USD' and not missing(dc[j]) and not missing(nn[j]) then do;
      den=nn[j]; if den<0 and aa[j]>0 then den=0.06*aa[j]; else if den<0 then den=.;
      if den>0 then rn[j]=dc[j]/den;
    end;
    if cc[j]='USD' and not missing(dc[j]) and not missing(ii[j]) then do;
      den=ii[j]; if den<0 and aa[j]>0 then den=0.06*aa[j]; else if den<0 then den=.;
      if den>0 then ri[j]=dc[j]/den;
    end;
    if cc[j]='USD' and not missing(dt[j]) and not missing(nn[j]) then do;
      den=nn[j]; if den<0 and aa[j]>0 then den=0.06*aa[j]; else if den<0 then den=.;
      if den>0 then rd[j]=dt[j]/den;
    end;
    if cc[j]='USD' and not missing(dt[j]) and not missing(ii[j]) then do;
      den=ii[j]; if den<0 and aa[j]>0 then den=0.06*aa[j]; else if den<0 then den=.;
      if den>0 then rt[j]=dt[j]/den;
    end;
  end;
  payout_ni_dvc=.; payout_ib_dvc=.; payout_ni_dvt=.; payout_ib_dvt=.;
  if nmiss(of rn1-rn3)=0 then payout_ni_dvc=mean(of rn1-rn3);
  if nmiss(of ri1-ri3)=0 then payout_ib_dvc=mean(of ri1-ri3);
  if nmiss(of rd1-rd3)=0 then payout_ni_dvt=mean(of rd1-rd3);
  if nmiss(of rt1-rt3)=0 then payout_ib_dvt=mean(of rt1-rt3);
  drop j den rn1-rn3 ri1-ri3 rd1-rd3 rt1-rt3;
run;

/* Assemble source-supported variables and common-row definition sensitivities. */
proc sql;
  create table work.analysis0 as
  select a.*, ch.prev1_id,ch.pends_prev1,ch.permno_prev1,ch.epsprev1,ch.epsprev1u,ch.pre1,ch.npre1,ch.pre_pdf1,
         ch.prev2_id,ch.pends_prev2,ch.permno_prev2,ch.epsprev2,ch.epsprev2u,ch.pre2,ch.npre2,ch.pre_pdf2,
         ch.fut1_id,ch.pends1,ch.permno1,ch.eps1a,ch.eps1u,ch.raw1ok,
         ch.fut2_id,ch.pends2,ch.permno2,ch.eps2a,ch.eps2u,ch.raw2ok,
         ch.fut3_id,ch.pends3,ch.permno3,ch.eps3a,ch.eps3u,ch.raw3ok,
         ch.pre0,ch.npre0,ch.pre_pdf0,ch.pre0p,ch.npre0p,ch.pre1p,ch.npre1p,ch.pre2p,ch.npre2p,
         p1.post_mean as eps1f,p1.n_post as npost1,p1.post_pdf as pdf1f,
         p2.post_mean as eps2f,p2.n_post as npost2,p2.post_pdf as pdf2f,
         pp1.post_mean_p as eps1f_p,pp1.n_post_p as npost1p,
         pp2.post_mean_p as eps2f_p,pp2.n_post_p as npost2p,
         lg.ltg,lg.n_ltg,lg.ltg_pdf,lgp.ltg_p,lgp.n_ltg_p,
         sm.MEANEST as summary_pre, sm.STATPERS as summary_date,
         pb0.PDF as dominant_pre_pdf,pb0.n_basis as dominant_pre_count,
         basis1.PDF as dominant_post1_pdf,basis1.n_basis as dominant_post1_count,
         basis2.PDF as dominant_post2_pdf,basis2.n_basis as dominant_post2_count,
         pbl.PDF as dominant_ltg_pdf,pbl.n_basis as dominant_ltg_count,
         pw.payout_ni_dvc,pw.payout_ib_dvc,pw.payout_ni_dvt,pw.payout_ib_dvt,
         pm.price_date,pm.price_raw0,pm.price_factor,pm.price_factor_pr,pm.shrout_price,
         pe.price_exact_date,pe.price_exact_raw,pe.price_exact_factor,
         ff.fye_factor_date,ff.fye_factor,ff.crsp_shrout_fye,
         rf.rfdate,rf.dgs10 as rf_pct,ra.rf_month_pct,ra.n_rf_month,
         be.beta,be._RSQ_ as beta_r2,be._EDF_ as beta_edf,be.n_beta,be.n_market_days,
         ea.factor as fact0,ea.factor_date as factor0_date,
         e1.factor as fact1,e1.factor_date as factor1_date,
         e2.factor as fact2,e2.factor_date as factor2_date,
         e3.factor as fact3,e3.factor_date as factor3_date,
         em0.meet_adj as meet0_adj,em0.meet_bridge as meet0_bridge,
         em0.meet_unaligned as meet0_unaligned,em0.diff_adj as diff0_adj,
         em0.diff_bridge as diff0_bridge,em0.diff_unaligned as diff0_unaligned,
         em0.diff_adj_unrounded as diff0_adj_unrounded,
         em0.diff_bridge_unrounded as diff0_bridge_unrounded,
         em0.diff_unaligned_unrounded as diff0_unaligned_unrounded,
         em0.round_recoded_adj as round_recoded0_adj,
         em0.round_recoded_bridge as round_recoded0_bridge,
         em0.round_recoded_unaligned as round_recoded0_unaligned,
         ep0.pre_raw_p as pre0p_raw,ep1.pre_raw_p as pre1p_raw,ep2.pre_raw_p as pre2p_raw,
         bp1.post_raw_p as eps1f_p_raw,bp1.nfull as rawpost1p_nfull,bp1.nsel as rawpost1p_nsel,
         bp2.post_raw_p as eps2f_p_raw,bp2.nfull as rawpost2p_nfull,bp2.nsel as rawpost2p_nsel,
         lp.ltg_raw_p,lp.nfull as rawltgp_nfull,lp.nsel as rawltgp_nsel,
         em0.ibes_adj_ratio as ibes_adj_ratio0,em0.crsp_factor_ratio as crsp_factor_ratio0,
         em0.mean_factor_gap as mean_factor_gap0,
         em0.forecast_factor_date_min as forecast_factor_date_min,
         em0.forecast_factor_date_max as forecast_factor_date_max,
         em0.halfcent_adj as halfcent0_adj,em0.halfcent_bridge as halfcent0_bridge,
         em0.halfcent_unaligned as halfcent0_unaligned,em0.recoded as recoded0_bridge,
         em0.recoded_unaligned as recoded0_unaligned,em0.nsel as rawpre0_nsel,
         em0.nfull as rawpre0_nfull,em0.nsplit as rawpre0_nsplit,
         em0.raw_actual_ok as raw0ok,
         em1.meet_adj as meetprev1_adj,em1.meet_bridge as meetprev1_bridge,
         em1.nsel as rawpre1_nsel,em1.nfull as rawpre1_nfull,em1.raw_actual_ok as rawprev1ok,
         em2.meet_adj as meetprev2_adj,em2.meet_bridge as meetprev2_bridge,
         em2.nsel as rawpre2_nsel,em2.nfull as rawpre2_nfull,em2.raw_actual_ok as rawprev2ok,
         pb1.post_raw_bridge as eps1f_raw,pb1.nsel as rawpost1_nsel,pb1.nfull as rawpost1_nfull,
         pb1.nsplit as rawpost1_nsplit,pb1.forecast_factor_date_min as rawpost1_factor_min,
         pb1.forecast_factor_date_max as rawpost1_factor_max,
         pb2.post_raw_bridge as eps2f_raw,pb2.nsel as rawpost2_nsel,pb2.nfull as rawpost2_nfull,
         pb2.nsplit as rawpost2_nsplit,pb2.forecast_factor_date_min as rawpost2_factor_min,
         pb2.forecast_factor_date_max as rawpost2_factor_max,
         lb.ltg_raw,lb.nsel as rawltg_nsel,lb.nfull as rawltg_nfull,
         lb.forecast_factor_date_min as rawltg_factor_min,lb.forecast_factor_date_max as rawltg_factor_max
  from work.anchor1 as a
  inner join work.chain as ch on ch.anchor_id=a.anchor_id
  left join work.post_mean as p1 on p1.anchor_id=a.anchor_id and p1.target=1
  left join work.post_mean as p2 on p2.anchor_id=a.anchor_id and p2.target=2
  left join work.post_mean_p as pp1 on pp1.anchor_id=a.anchor_id and pp1.target=1
  left join work.post_mean_p as pp2 on pp2.anchor_id=a.anchor_id and pp2.target=2
  left join work.lgt_mean as lg on lg.anchor_id=a.anchor_id
  left join work.lgt_mean_p as lgp on lgp.anchor_id=a.anchor_id
  left join work.sumpick as sm on sm.anchor_id=a.anchor_id
  left join work.prebasis_pick as pb0 on pb0.event_id=a.event_id
  left join work.postbasis_pick as basis1 on basis1.anchor_id=a.anchor_id and basis1.target=1
  left join work.postbasis_pick as basis2 on basis2.anchor_id=a.anchor_id and basis2.target=2
  left join work.lgtbasis_pick as pbl on pbl.anchor_id=a.anchor_id
  left join work.payout as pw on strip(pw.gvkey)=strip(a.gvkey) and pw.fyear=a.fyear
  left join work.price_month as pm on pm.anchor_id=a.anchor_id
  left join work.price_exact as pe on pe.anchor_id=a.anchor_id
  left join work.fye_factor as ff on ff.anchor_id=a.anchor_id
  left join work.rf_last as rf on rf.anchor_id=a.anchor_id
  left join work.rfavg as ra on ra.anchor_id=a.anchor_id
  left join work.beta as be on be.anchor_id=a.anchor_id
  left join work.efactor as ea on ea.event_id=a.event_id
  left join work.efactor as e1 on e1.event_id=ch.fut1_id
  left join work.efactor as e2 on e2.event_id=ch.fut2_id
  left join work.efactor as e3 on e3.event_id=ch.fut3_id
  left join work.event_meet as em0 on em0.event_id=a.event_id
  left join work.event_meet as em1 on em1.event_id=ch.prev1_id
  left join work.event_meet as em2 on em2.event_id=ch.prev2_id
  left join work.pre_bridge_p as ep0 on ep0.event_id=a.event_id
  left join work.pre_bridge_p as ep1 on ep1.event_id=ch.prev1_id
  left join work.pre_bridge_p as ep2 on ep2.event_id=ch.prev2_id
  left join work.post_bridge_p as bp1 on bp1.anchor_id=a.anchor_id and bp1.target=1
  left join work.post_bridge_p as bp2 on bp2.anchor_id=a.anchor_id and bp2.target=2
  left join work.lgt_bridge_p as lp on lp.anchor_id=a.anchor_id
  left join work.post_bridge as pb1 on pb1.anchor_id=a.anchor_id and pb1.target=1
  left join work.post_bridge as pb2 on pb2.anchor_id=a.anchor_id and pb2.target=2
  left join work.lgt_bridge as lb on lb.anchor_id=a.anchor_id;
quit;

data work.analysis;
  set work.analysis0;
  format datadate ANNDATS pends_prev1 pends_prev2 pends1 pends2 pends3
         price_date price_exact_date fye_factor_date rfdate factor0_date factor1_date
         factor2_date factor3_date summary_date date9.;
  prev1_ok=(not missing(pends_prev1) and datadate-pends_prev1>=330 and datadate-pends_prev1<=400 and not missing(pre1));
  prev2_ok=(prev1_ok and not missing(pends_prev2) and pends_prev1-pends_prev2>=330 and
            pends_prev1-pends_prev2<=400 and not missing(pre2));
  fut1_ok=(not missing(pends1) and pends1-datadate>=330 and pends1-datadate<=400);
  fut2_ok=(fut1_ok and not missing(pends2) and pends2-pends1>=330 and pends2-pends1<=400);
  fut3_ok=(fut2_ok and not missing(pends3) and pends3-pends2>=330 and pends3-pends2<=400);
  same_permno_future=(PERMNO=permno1 and PERMNO=permno2 and PERMNO=permno3);
  meet0=meet0_adj; meetprev1=.; meetprev2=.; meet1=.; meet2=.; meet3=.;
  if prev1_ok then meetprev1=meetprev1_adj;
  if prev2_ok then meetprev2=meetprev2_adj;
  if not missing(meet0) then meet1=meet0;
  if prev1_ok and not missing(meet0) and not missing(meetprev1) then meet2=(meet0=1 and meetprev1=1);
  if prev2_ok and not missing(meet0) and not missing(meetprev1) and not missing(meetprev2) then
    meet3=(meet0=1 and meetprev1=1 and meetprev2=1);
  meet0_p=.; meetprev1_p=.; meetprev2_p=.; meet1_p=.; meet2_p=.; meet3_p=.;
  if not missing(eps0) and not missing(pre0p) then meet0_p=(round(eps0-pre0p,0.0000001)>=-0.005);
  if prev1_ok and not missing(epsprev1) and not missing(pre1p) then meetprev1_p=(round(epsprev1-pre1p,0.0000001)>=-0.005);
  if prev2_ok and not missing(epsprev2) and not missing(pre2p) then meetprev2_p=(round(epsprev2-pre2p,0.0000001)>=-0.005);
  if not missing(meet0_p) then meet1_p=meet0_p;
  if prev1_ok and not missing(meet0_p) and not missing(meetprev1_p) then meet2_p=(meet0_p=1 and meetprev1_p=1);
  if prev2_ok and not missing(meet0_p) and not missing(meetprev1_p) and not missing(meetprev2_p) then
    meet3_p=(meet0_p=1 and meetprev1_p=1 and meetprev2_p=1);
  raw_meet0=meet0_bridge; raw_meetprev1=meetprev1_bridge; raw_meetprev2=meetprev2_bridge;
  raw_meet1=.; raw_meet2=.; raw_meet3=.;
  if not missing(raw_meet0) then raw_meet1=raw_meet0;
  if prev1_ok and not missing(raw_meet0) and not missing(raw_meetprev1) then raw_meet2=(raw_meet0=1 and raw_meetprev1=1);
  if prev2_ok and not missing(raw_meet0) and not missing(raw_meetprev1) and not missing(raw_meetprev2) then
    raw_meet3=(raw_meet0=1 and raw_meetprev1=1 and raw_meetprev2=1);

  rf=rf_pct/100; rf_month=rf_month_pct/100;
  if not missing(ceq) and csho>0 and fye_factor>0 then bve=ceq/(csho*fye_factor);
  if not missing(price_raw0) and price_factor>0 then price=price_raw0/price_factor;
  if not missing(price_exact_raw) and price_exact_factor>0 then price_anniv=price_exact_raw/price_exact_factor;
  if fact0>0 and price_exact_factor>0 and not missing(price_exact_raw) then
    price_anniv_raw=price_exact_raw*(fact0/price_exact_factor);
  if not missing(crsp_shrout_fye) and crsp_shrout_fye>0 and csho>0 then do;
    share_ratio=(csho*1000)/crsp_shrout_fye;
    share_close_1pct=(share_ratio>=0.99 and share_ratio<=1.01);
    share_close_5pct=(share_ratio>=0.95 and share_ratio<=1.05);
  end;
  if not missing(price_date) then price_month_gap=price_date-intnx('month',datadate,3,'same');
  if not missing(rf) and not missing(beta) then r=max(rf,rf+0.076*beta);
  if not missing(rf_month) and not missing(beta) then r_month=max(rf_month,rf_month+0.076*beta);

  if nmiss(bve,eps1f,eps2f,ltg,payout_ni_dvc,r)=0 and r>0 then do;
    b1=bve+eps1f*(1-payout_ni_dvc); b2=b1+eps2f*(1-payout_ni_dvc);
    eps3f=eps2f*ltg/100; eps3f_plus=eps2f*(1+ltg/100);
    pvincome=(eps1f-r*bve)/(1+r)+(eps2f-r*b1)/(1+r)**2+(eps3f-r*b2)/((1+r)**2*r);
    pvincome_plus=(eps1f-r*bve)/(1+r)+(eps2f-r*b1)/(1+r)**2+(eps3f_plus-r*b2)/((1+r)**2*r);
  end;
  if nmiss(bve,eps1a,eps2a,eps3a,payout_ni_dvc,r)=0 and r>0 then do;
    b1_real=bve+eps1a*(1-payout_ni_dvc); b2_real=b1_real+eps2a*(1-payout_ni_dvc);
    actpvinc=(eps1a-r*bve)/(1+r)+(eps2a-r*b1_real)/(1+r)**2+(eps3a-r*b2_real)/((1+r)**2*r);
  end;
  if nmiss(bve,eps1f,eps2f,ltg,payout_ib_dvc,r)=0 and r>0 then do;
    b1_ib=bve+eps1f*(1-payout_ib_dvc); b2_ib=b1_ib+eps2f*(1-payout_ib_dvc);
    pvincome_ib=(eps1f-r*bve)/(1+r)+(eps2f-r*b1_ib)/(1+r)**2+(eps2f*ltg/100-r*b2_ib)/((1+r)**2*r);
  end;
  if nmiss(bve,eps1a,eps2a,eps3a,payout_ib_dvc,r)=0 and r>0 then do;
    b1_ib_real=bve+eps1a*(1-payout_ib_dvc); b2_ib_real=b1_ib_real+eps2a*(1-payout_ib_dvc);
    actpvinc_ib=(eps1a-r*bve)/(1+r)+(eps2a-r*b1_ib_real)/(1+r)**2+(eps3a-r*b2_ib_real)/((1+r)**2*r);
  end;
  if nmiss(bve,eps1f,eps2f,ltg,payout_ni_dvt,r)=0 and r>0 then do;
    b1_dvt=bve+eps1f*(1-payout_ni_dvt); b2_dvt=b1_dvt+eps2f*(1-payout_ni_dvt);
    pvincome_dvt=(eps1f-r*bve)/(1+r)+(eps2f-r*b1_dvt)/(1+r)**2+(eps2f*ltg/100-r*b2_dvt)/((1+r)**2*r);
  end;
  if nmiss(bve,eps1a,eps2a,eps3a,payout_ni_dvt,r)=0 and r>0 then do;
    b1_dvt_real=bve+eps1a*(1-payout_ni_dvt); b2_dvt_real=b1_dvt_real+eps2a*(1-payout_ni_dvt);
    actpvinc_dvt=(eps1a-r*bve)/(1+r)+(eps2a-r*b1_dvt_real)/(1+r)**2+(eps3a-r*b2_dvt_real)/((1+r)**2*r);
  end;
  if nmiss(bve,eps1f,eps2f,ltg,payout_ni_dvc,r_month)=0 and r_month>0 then do;
    b1_rf=bve+eps1f*(1-payout_ni_dvc); b2_rf=b1_rf+eps2f*(1-payout_ni_dvc);
    pvincome_rf=(eps1f-r_month*bve)/(1+r_month)+(eps2f-r_month*b1_rf)/(1+r_month)**2+
      (eps2f*ltg/100-r_month*b2_rf)/((1+r_month)**2*r_month);
  end;
  if nmiss(bve,eps1a,eps2a,eps3a,payout_ni_dvc,r_month)=0 and r_month>0 then do;
    b1_rfr=bve+eps1a*(1-payout_ni_dvc); b2_rfr=b1_rfr+eps2a*(1-payout_ni_dvc);
    actpvinc_rf=(eps1a-r_month*bve)/(1+r_month)+(eps2a-r_month*b1_rfr)/(1+r_month)**2+
      (eps3a-r_month*b2_rfr)/((1+r_month)**2*r_month);
  end;
  if fact0>0 and fye_factor>0 and csho>0 then bve_raw=(ceq/csho)*(fact0/fye_factor);
  if fact0>0 and price_factor>0 and not missing(price_raw0) then price_raw=price_raw0*(fact0/price_factor);
  if fact0>0 and fact1>0 and fact2>0 and fact3>0 and
     nmiss(eps1u,eps2u,eps3u,eps1f_raw,eps2f_raw,ltg_raw,payout_ni_dvc,r,bve_raw,price_raw)=0 and r>0 then do;
    eps1a_raw=eps1u*(fact0/fact1); eps2a_raw=eps2u*(fact0/fact2); eps3a_raw=eps3u*(fact0/fact3);
    eps3f_raw=eps2f_raw*ltg_raw/100;
    b1_raw=bve_raw+eps1f_raw*(1-payout_ni_dvc); b2_raw=b1_raw+eps2f_raw*(1-payout_ni_dvc);
    pvincome_raw=(eps1f_raw-r*bve_raw)/(1+r)+(eps2f_raw-r*b1_raw)/(1+r)**2+
      (eps3f_raw-r*b2_raw)/((1+r)**2*r);
    eps3f_plus_raw=eps2f_raw*(1+ltg_raw/100);
    pvincome_plus_raw=(eps1f_raw-r*bve_raw)/(1+r)+(eps2f_raw-r*b1_raw)/(1+r)**2+
      (eps3f_plus_raw-r*b2_raw)/((1+r)**2*r);
    b1r_raw=bve_raw+eps1a_raw*(1-payout_ni_dvc); b2r_raw=b1r_raw+eps2a_raw*(1-payout_ni_dvc);
    actpvinc_raw=(eps1a_raw-r*bve_raw)/(1+r)+(eps2a_raw-r*b1r_raw)/(1+r)**2+
      (eps3a_raw-r*b2r_raw)/((1+r)**2*r);
    if nmiss(eps1f_raw,eps2f_raw,ltg_raw,payout_ib_dvc)=0 then do;
      b1_ib_raw=bve_raw+eps1f_raw*(1-payout_ib_dvc); b2_ib_raw=b1_ib_raw+eps2f_raw*(1-payout_ib_dvc);
      pvincome_ib_raw=(eps1f_raw-r*bve_raw)/(1+r)+(eps2f_raw-r*b1_ib_raw)/(1+r)**2+
        (eps2f_raw*ltg_raw/100-r*b2_ib_raw)/((1+r)**2*r);
    end;
    if nmiss(eps1a_raw,eps2a_raw,eps3a_raw,payout_ib_dvc)=0 then do;
      b1_ib_real_raw=bve_raw+eps1a_raw*(1-payout_ib_dvc); b2_ib_real_raw=b1_ib_real_raw+eps2a_raw*(1-payout_ib_dvc);
      actpvinc_ib_raw=(eps1a_raw-r*bve_raw)/(1+r)+(eps2a_raw-r*b1_ib_real_raw)/(1+r)**2+
        (eps3a_raw-r*b2_ib_real_raw)/((1+r)**2*r);
    end;
    if nmiss(eps1f_raw,eps2f_raw,ltg_raw,payout_ni_dvt)=0 then do;
      b1_dvt_raw=bve_raw+eps1f_raw*(1-payout_ni_dvt); b2_dvt_raw=b1_dvt_raw+eps2f_raw*(1-payout_ni_dvt);
      pvincome_dvt_raw=(eps1f_raw-r*bve_raw)/(1+r)+(eps2f_raw-r*b1_dvt_raw)/(1+r)**2+
        (eps2f_raw*ltg_raw/100-r*b2_dvt_raw)/((1+r)**2*r);
    end;
    if nmiss(eps1a_raw,eps2a_raw,eps3a_raw,payout_ni_dvt)=0 then do;
      b1_dvt_real_raw=bve_raw+eps1a_raw*(1-payout_ni_dvt); b2_dvt_real_raw=b1_dvt_real_raw+eps2a_raw*(1-payout_ni_dvt);
      actpvinc_dvt_raw=(eps1a_raw-r*bve_raw)/(1+r)+(eps2a_raw-r*b1_dvt_real_raw)/(1+r)**2+
        (eps3a_raw-r*b2_dvt_real_raw)/((1+r)**2*r);
    end;
    if nmiss(eps1f_raw,eps2f_raw,ltg_raw,payout_ni_dvc,r_month)=0 and r_month>0 then do;
      b1_rf_raw=bve_raw+eps1f_raw*(1-payout_ni_dvc); b2_rf_raw=b1_rf_raw+eps2f_raw*(1-payout_ni_dvc);
      pvincome_rf_raw=(eps1f_raw-r_month*bve_raw)/(1+r_month)+(eps2f_raw-r_month*b1_rf_raw)/(1+r_month)**2+
        (eps2f_raw*ltg_raw/100-r_month*b2_rf_raw)/((1+r_month)**2*r_month);
    end;
    if nmiss(eps1a_raw,eps2a_raw,eps3a_raw,payout_ni_dvc,r_month)=0 and r_month>0 then do;
      b1_rfr_raw=bve_raw+eps1a_raw*(1-payout_ni_dvc); b2_rfr_raw=b1_rfr_raw+eps2a_raw*(1-payout_ni_dvc);
      actpvinc_rf_raw=(eps1a_raw-r_month*bve_raw)/(1+r_month)+(eps2a_raw-r_month*b1_rfr_raw)/(1+r_month)**2+
        (eps3a_raw-r_month*b2_rfr_raw)/((1+r_month)**2*r_month);
    end;
  end;
  if nmiss(bve_raw,eps1f_p_raw,eps2f_p_raw,ltg_raw_p,payout_ni_dvc,r)=0 and r>0 then do;
    b1_p_raw=bve_raw+eps1f_p_raw*(1-payout_ni_dvc); b2_p_raw=b1_p_raw+eps2f_p_raw*(1-payout_ni_dvc);
    pvincome_p_raw=(eps1f_p_raw-r*bve_raw)/(1+r)+(eps2f_p_raw-r*b1_p_raw)/(1+r)**2+
      (eps2f_p_raw*ltg_raw_p/100-r*b2_p_raw)/((1+r)**2*r);
  end;
  meet0_p_raw=.; meetprev1_p_raw=.; meetprev2_p_raw=.; meet1_p_raw=.; meet2_p_raw=.; meet3_p_raw=.;
  if not missing(eps0u) and not missing(pre0p_raw) then
    meet0_p_raw=(round(eps0u-pre0p_raw,0.0000001)>=-0.005);
  if prev1_ok and not missing(epsprev1u) and not missing(pre1p_raw) then
    meetprev1_p_raw=(round(epsprev1u-pre1p_raw,0.0000001)>=-0.005);
  if prev2_ok and not missing(epsprev2u) and not missing(pre2p_raw) then
    meetprev2_p_raw=(round(epsprev2u-pre2p_raw,0.0000001)>=-0.005);
  if not missing(meet0_p_raw) then meet1_p_raw=meet0_p_raw;
  if prev1_ok and not missing(meet0_p_raw) and not missing(meetprev1_p_raw) then
    meet2_p_raw=(meet0_p_raw=1 and meetprev1_p_raw=1);
  if prev2_ok and not missing(meet0_p_raw) and not missing(meetprev1_p_raw) and not missing(meetprev2_p_raw) then
    meet3_p_raw=(meet0_p_raw=1 and meetprev1_p_raw=1 and meetprev2_p_raw=1);

  if nmiss(bve,eps1f_p,eps2f_p,ltg_p,payout_ni_dvc,r)=0 and r>0 then do;
    b1_p=bve+eps1f_p*(1-payout_ni_dvc); b2_p=b1_p+eps2f_p*(1-payout_ni_dvc);
    pvincome_p=(eps1f_p-r*bve)/(1+r)+(eps2f_p-r*b1_p)/(1+r)**2+
      (eps2f_p*ltg_p/100-r*b2_p)/((1+r)**2*r);
  end;
  base_ok=(fyear>=1986 and fyear<=1993 and fut3_ok and same_permno_future and
    not missing(meet0) and not missing(pre0) and not missing(eps1f) and not missing(eps2f) and not missing(ltg)
    and not missing(eps1a) and not missing(eps2a) and not missing(eps3a) and not missing(payout_ni_dvc)
    and not missing(bve) and not missing(price) and not missing(beta) and n_beta=250 and n_market_days=250
    and beta_edf=248 and not missing(r) and not missing(pvincome) and not missing(actpvinc));
  raw_ok1=0; raw_ok2=0; raw_ok3=0; p_only_ok1=0; p_only_ok2=0; p_only_ok3=0;
  p_only_raw_ok1=0; p_only_raw_ok2=0; p_only_raw_ok3=0;
  if base_ok then do;
    if nmiss(pre0p,eps1f_p,eps2f_p,ltg_p,pvincome_p,meet0_p)=0 then p_only_ok1=1;
    if p_only_ok1 and prev1_ok and nmiss(pre1p,epsprev1,meetprev1_p)=0 then p_only_ok2=1;
    if p_only_ok2 and prev2_ok and nmiss(pre2p,epsprev2,meetprev2_p)=0 then p_only_ok3=1;
    if nmiss(pre0p_raw,eps1f_p_raw,eps2f_p_raw,ltg_raw_p,pvincome_p_raw,meet0_p_raw)=0 and
       rawpost1p_nfull=rawpost1p_nsel and rawpost2p_nfull=rawpost2p_nsel and rawltgp_nfull=rawltgp_nsel then p_only_raw_ok1=1;
    if p_only_raw_ok1 and prev1_ok and nmiss(pre1p_raw,epsprev1u,meetprev1_p_raw)=0 then p_only_raw_ok2=1;
    if p_only_raw_ok2 and prev2_ok and nmiss(pre2p_raw,epsprev2u,meetprev2_p_raw)=0 then p_only_raw_ok3=1;
    if nmiss(fact0,fact1,fact2,fact3,fye_factor,price_factor,eps0u,eps1u,eps2u,eps3u,
             eps1f_raw,eps2f_raw,ltg_raw,pvincome_raw,actpvinc_raw)=0
       and raw0ok=1 and raw1ok=1 and raw2ok=1 and raw3ok=1
       and rawpre0_nfull=rawpre0_nsel and rawpost1_nfull=rawpost1_nsel
       and rawpost2_nfull=rawpost2_nsel and rawltg_nfull=rawltg_nsel then raw_ok1=1;
    if raw_ok1 and prev1_ok and rawprev1ok=1 and rawpre1_nfull=rawpre1_nsel then raw_ok2=1;
    if raw_ok2 and prev2_ok and rawprev2ok=1 and rawpre2_nfull=rawpre2_nsel then raw_ok3=1;
  end;
  ib_ok=(base_ok and not missing(payout_ib_dvc) and not missing(pvincome_ib) and not missing(actpvinc_ib));
  dvt_ok=(base_ok and not missing(payout_ni_dvt) and not missing(pvincome_dvt) and not missing(actpvinc_dvt));
  price_date_ok=(base_ok and not missing(price_anniv));
  rfmonth_ok=(base_ok and not missing(pvincome_rf) and not missing(actpvinc_rf));
  label price='Price per share (provider-adjusted basis)'
        bve='Book equity per share (provider-adjusted basis)'
        price_raw='Price per share (t-announcement share unit)'
        bve_raw='Book equity per share (t-announcement share unit)'
        pvincome_raw='Expected abnormal earnings PV (t-announcement share unit)'
        actpvinc_raw='Realized abnormal earnings PV (t-announcement share unit)'
        raw_meet1='MEET1 indicator at t announcement'
        raw_meet2='MEET2 indicator at event dates'
        raw_meet3='MEET3 indicator at event dates'
        pvincome='PV of expected abnormal earnings'
        actpvinc='PV of realized abnormal earnings'
        meet1='MEET1 indicator'
        meet2='MEET2 indicator'
        meet3='MEET3 indicator';
run;

/* Export only unique firm-year keys; keep variants on the exact same observations. */
proc sort data=work.analysis out=work.analysis_sorted;
  by gvkey fyear;
run;
data out.meet1 out.meet2 out.meet3;
  set work.analysis_sorted;
  if base_ok and fyear>=1986 and fyear<=1993 then output out.meet1;
  if base_ok and prev1_ok and not missing(meet2) and fyear>=1987 and fyear<=1993 then output out.meet2;
  if base_ok and prev2_ok and not missing(meet3) and fyear>=1988 and fyear<=1993 then output out.meet3;
  keep gvkey fyear datadate event_id anchor_id PERMNO TICKER CUSIP ANNDATS ANNTIMS
       price price_anniv bve pvincome actpvinc meet1 meet2 meet3
       pvincome_plus pvincome_ib actpvinc_ib pvincome_dvt actpvinc_dvt pvincome_rf actpvinc_rf
       price_anniv_raw price_raw bve_raw pvincome_raw pvincome_plus_raw actpvinc_raw
       pvincome_ib_raw actpvinc_ib_raw pvincome_dvt_raw actpvinc_dvt_raw
       pvincome_rf_raw actpvinc_rf_raw raw_meet1 raw_meet2 raw_meet3 raw_ok1 raw_ok2 raw_ok3
       pvincome_p meet1_p meet2_p meet3_p p_only_ok1 p_only_ok2 p_only_ok3
       pvincome_p_raw meet1_p_raw meet2_p_raw meet3_p_raw p_only_raw_ok1 p_only_raw_ok2 p_only_raw_ok3
       b1 b2 b1_real b2_real eps1f eps2f eps3f eps1a eps2a eps3a payout_ni_dvc payout_ib_dvc payout_ni_dvt
       b1_raw b2_raw b1r_raw b2r_raw eps1f_raw eps2f_raw eps3f_raw eps1a_raw eps2a_raw eps3a_raw
       b1_p_raw b2_p_raw b1_ib_raw b2_ib_raw b1_ib_real_raw b2_ib_real_raw
       b1_dvt_raw b2_dvt_raw b1_dvt_real_raw b2_dvt_real_raw b1_rf_raw b2_rf_raw b1_rfr_raw b2_rfr_raw
       beta beta_r2 beta_edf n_beta n_market_days rf_pct rf_month_pct r r_month
       summary_pre summary_date pre0 npre0 npost1 npost2 n_ltg dominant_pre_pdf dominant_pre_count
       dominant_post1_pdf dominant_post1_count dominant_post2_pdf dominant_post2_count dominant_ltg_pdf dominant_ltg_count
       fact0 factor0_date fact1 factor1_date fact2 factor2_date fact3 factor3_date fye_factor fye_factor_date
       price_factor price_factor_pr price_date price_month_gap crsp_shrout_fye share_ratio
       forecast_factor_date_min forecast_factor_date_max rawpost1_factor_min rawpost1_factor_max
       rawpost2_factor_min rawpost2_factor_max rawltg_factor_min rawltg_factor_max rawpost1_nsplit rawpost2_nsplit
       diff0_adj diff0_bridge diff0_unaligned halfcent0_adj halfcent0_bridge halfcent0_unaligned
       recoded0_bridge recoded0_unaligned round_recoded0_adj round_recoded0_bridge round_recoded0_unaligned
       diff0_adj_unrounded diff0_bridge_unrounded diff0_unaligned_unrounded
       ibes_adj_ratio0 crsp_factor_ratio0 mean_factor_gap0 share_close_1pct share_close_5pct
       shrout_price rawpre0_nsel rawpre0_nfull rawpre0_nsplit rawpost1_nsel rawpost1_nfull
       rawpost2_nsel rawpost2_nfull rawltg_nsel rawltg_nfull;
run;
proc sort data=out.meet1; by gvkey fyear; run;
proc sort data=out.meet2; by gvkey fyear; run;
proc sort data=out.meet3; by gvkey fyear; run;

/* Aggregate attrition, source-basis, share, and final-input checks; no row-level printout. */
title 'Source and dated-link attrition counts';
proc sql;
  select count(*) as annual_USD_actual_rows from work.actraw;
  select count(*) as first_ticker_period_rows from work.actfirst;
  select count(*) as unique_analyst_security_rows from work.ah1;
  select count(*) as unique_dated_CCM_rows from work.amap;
  select count(*) as unique_GVKEY_period_actual_rows from work.evseq;
  select count(*) as unique_current_Compustat_rows from work.anchor1;
  select count(*) as selected_pre_analyst_rows from work.prekeep;
  select count(*) as selected_P_only_pre_rows from work.prepkeep;
  select count(*) as selected_P_only_post_rows from work.postpkeep;
  select count(*) as selected_P_only_LTG_rows from work.lgtpkeep;
  select count(*) as selected_post_analyst_rows from work.postkeep;
  select count(*) as selected_FPI0_LTG_analyst_rows from work.lgtkeep;
  select count(*) as event_rows_with_pre_estimates from work.pre_mean;
  select count(*) as anchors_with_post1 from work.post_mean where target=1;
  select count(*) as anchors_with_post2 from work.post_mean where target=2;
  select count(*) as anchors_with_LTG from work.lgt_mean;
quit;
title 'Final samples and unique firm-year counts';
proc sql;
  select 'MEET1' as sample length=8, count(*) as N, count(distinct gvkey) as firms,
         min(fyear) as first_fyear, max(fyear) as last_fyear from out.meet1;
  select 'MEET2' as sample length=8, count(*) as N, count(distinct gvkey) as firms,
         min(fyear) as first_fyear, max(fyear) as last_fyear from out.meet2;
  select 'MEET3' as sample length=8, count(*) as N, count(distinct gvkey) as firms,
         min(fyear) as first_fyear, max(fyear) as last_fyear from out.meet3;
quit;
title 'Annual counts by fiscal year and raw event-unit MEET';
proc freq data=out.meet1; tables fyear*raw_meet1 / missing; run;
proc freq data=out.meet2; tables fyear*raw_meet2 / missing; run;
proc freq data=out.meet3; tables fyear*raw_meet3 / missing; run;
title 'Annual primary-input distribution and projected/realized B1/B2 by event-unit MEET';
proc means data=work.analysis n mean std p25 median p75;
  class raw_meet1;
  var price_raw bve_raw pvincome_raw actpvinc_raw b1_raw b2_raw b1r_raw b2r_raw payout_ni_dvc beta r
      eps1f_raw eps2f_raw eps3f_raw eps1a_raw eps2a_raw eps3a_raw;
  where base_ok=1 and raw_ok1=1;
run;
title 'Adjusted, raw, aligned, exact half-cent, and estimate-basis diagnostics';
proc freq data=work.analysis;
  tables dominant_pre_pdf dominant_post1_pdf dominant_post2_pdf dominant_ltg_pdf
         recoded0_bridge recoded0_unaligned round_recoded0_adj round_recoded0_bridge round_recoded0_unaligned
         halfcent0_adj halfcent0_bridge halfcent0_unaligned share_close_1pct share_close_5pct / missing;
  where not missing(meet0_adj);
run;
proc means data=work.analysis n mean std p25 median p75;
  var diff0_adj diff0_unaligned diff0_bridge diff0_adj_unrounded diff0_unaligned_unrounded diff0_bridge_unrounded
      ibes_adj_ratio0 crsp_factor_ratio0 mean_factor_gap0 price_month_gap price_factor price_factor_pr
      share_ratio shrout_price crsp_shrout_fye fye_factor fact0;
  where base_ok=1;
run;
title 'Compustat and CRSP share-count and price/share-scale check';
proc means data=work.analysis n mean std p25 median p75;
  var csho crsp_shrout_fye share_ratio share_close_1pct share_close_5pct
      price_raw0 price price_anniv price_factor price_factor_pr bve;
  where base_ok=1;
run;
title;
