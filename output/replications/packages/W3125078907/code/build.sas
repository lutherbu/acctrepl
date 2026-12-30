options errorabend mprint;

libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname wrdsapps "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname outlib "data";

filename cpi65 "%sysget(ACCTREPL_INPUT_8)" encoding="utf-8";
filename cpi75 "%sysget(ACCTREPL_INPUT_9)" encoding="utf-8";
filename cpi77 "%sysget(ACCTREPL_INPUT_10)" encoding="utf-8";
filename cpi87 "%sysget(ACCTREPL_INPUT_11)" encoding="utf-8";
filename cpi97 "%sysget(ACCTREPL_INPUT_12)" encoding="utf-8";

%macro readcpi(ref,out);
data &out;
  length line $32767 periodc $3;
  retain reid;
  if _n_=1 then reid=prxparse('/"year":"([0-9]{4})","period":"(M[0-9]{2})","periodName":"[^"]+","value":"([0-9.]+)"/');
  infile &ref lrecl=32767 truncover;
  input line $char32767.;
  start=1;
  stop=lengthn(line);
  call prxnext(reid,start,stop,line,pos,mlen);
  do while (pos>0);
    call prxposn(reid,1,p1,l1);
    call prxposn(reid,2,p2,l2);
    call prxposn(reid,3,p3,l3);
    year=input(substr(line,p1,l1),4.);
    periodc=substr(line,p2,l2);
    month=input(substr(periodc,2,2),2.);
    value=input(substr(line,p3,l3),best32.);
    cpidate=mdy(month,1,year);
    format cpidate date9.;
    output;
    call prxnext(reid,start,stop,line,pos,mlen);
  end;
  keep year month value cpidate;
run;
%mend;
%readcpi(cpi65,cpi_65);
%readcpi(cpi75,cpi_75);
%readcpi(cpi77,cpi_77);
%readcpi(cpi87,cpi_87);
%readcpi(cpi97,cpi_97);
data cpi_raw;
  set cpi_65 cpi_75 cpi_77 cpi_87 cpi_97;
run;

proc sql noprint;
  select mean(value) into :cpi01 trimmed from cpi_raw where year=2001;
  select count(*), count(distinct cpidate), sum(missing(value)), min(cpidate), max(cpidate)
    into :cpi_n, :cpi_nd, :cpi_missing, :cpi_min, :cpi_max
    from cpi_raw;
quit;
%put CPI checks: rows=&cpi_n distinct=&cpi_nd missing=&cpi_missing 2001mean=&cpi01 first=&cpi_min last=&cpi_max;

data mraw;
  set crsp.msf(keep=PERMNO PERMCO DATE RET PRC VOL SHROUT CFACPR CFACSHR
      where=(date>='01JAN1959'd and date<='31MAY2007'd));
  mth=intnx('month',date,0,'b');
  format mth date9.;
  capusd=abs(prc)*shrout*1000;
  monthid=(year(mth)-1960)*12+month(mth)-1;
run;

data cap0;
  set mraw;
  if '01DEC1964'd<=mth<='01NOV2006'd;
  fmonth=intnx('month',mth,1,'b');
  size_mth=mth;
  cap_bom=capusd;
  format fmonth size_mth date9.;
  keep PERMNO PERMCO fmonth size_mth cap_bom;
run;

proc sql;
  create table capcpi as
  select a.*, b.value as cpi_mth,
         a.cap_bom*(&cpi01/b.value) as cap_2001_security
  from cap0 as a left join cpi_raw as b
    on (case when a.size_mth<'01JAN1965'd then '01JAN1965'd else a.size_mth end)=b.cpidate;
quit;

data names;
  set crsp.dsenames(keep=PERMNO NAMEDT NAMEENDT SHRCD EXCHCD SICCD CUSIP NCUSIP TICKER);
run;

proc sql;
  create table name_matches as
  select a.*, n.NAMEDT, n.NAMEENDT, n.SHRCD, n.EXCHCD, n.SICCD,
         n.CUSIP, n.NCUSIP, n.TICKER
  from capcpi as a inner join names as n
    on a.PERMNO=n.PERMNO
   and n.NAMEDT<=a.fmonth
   and (missing(n.NAMEENDT) or n.NAMEENDT>=a.fmonth);
  create table name_counts as
  select PERMNO, fmonth, count(*) as n_name_intervals
  from name_matches group by PERMNO,fmonth;
  create table form_names as
  select a.*
  from name_matches as a inner join name_counts as b
    on a.PERMNO=b.PERMNO and a.fmonth=b.fmonth
  where b.n_name_intervals=1;
quit;

proc sql;
  create table first_name as
  select PERMNO, min(NAMEDT) as first_name format=date9.
  from names where not missing(NAMEDT) group by PERMNO;
  create table first_msf as
  select PERMNO,min(intnx('month',DATE,0,'b')) as first_msf format=date9.
  from crsp.msf(keep=PERMNO DATE where=(DATE<='31DEC2006'd))
  group by PERMNO;
  create table age_dates as
  select a.PERMNO,a.first_name,b.first_msf,
         intck('month',intnx('month',a.first_name,0,'b'),intnx('month',b.first_msf,0,'b')) as name_vs_msf_months
  from first_name as a left join first_msf as b on a.PERMNO=b.PERMNO;
  create table form_named0 as
  select a.*, b.first_name,c.first_msf,
         intck('month',intnx('month',c.first_msf,0,'b'),a.fmonth) as age_months,
         (a.EXCHCD=3) as nasdaq
  from form_names as a left join first_name as b on a.PERMNO=b.PERMNO
  left join first_msf as c on a.PERMNO=c.PERMNO
  where a.SHRCD in (10,11) and a.EXCHCD in (1,2,3)
    and (missing(a.SICCD) or a.SICCD not in (6722,6726,6798));

  /* Bounded check of the new group/join on one month before the full history. */
  create table bounded_firmcap as
  select PERMCO,fmonth,count(distinct PERMNO) as n_share_classes,
         count(cap_bom) as n_cap_bom,count(cap_2001_security) as n_cap_2001,
         sum(cap_bom) as cap_firm_bom,sum(cap_2001_security) as cap_firm_2001
  from form_named0
  where fmonth='01JAN2001'd and not missing(PERMCO)
  group by PERMCO,fmonth;
  select count(*),sum(n_share_classes>1),max(n_share_classes),
         sum(n_share_classes),sum(n_cap_bom),sum(cap_firm_bom)
    into :npilotfirms,:npilotmulti,:pilotmaxclass,:npilotstocks,:npilotcaps,:npilotcap
    from bounded_firmcap;
  %put Bounded PERMCO check JAN2001: firms=&npilotfirms multiclass_firms=&npilotmulti max_classes=&pilotmaxclass summed_classes=&npilotstocks valued_classes=&npilotcaps summed_cap=&npilotcap;

  create table firmcap as
  select PERMCO,fmonth,
         count(distinct PERMNO) as n_share_classes,
         count(cap_bom) as n_cap_bom,
         count(cap_2001_security) as n_cap_2001,
         sum(cap_bom) as cap_firm_bom,
         sum(cap_2001_security) as cap_firm_2001
  from form_named0
  where not missing(PERMCO)
  group by PERMCO,fmonth;

  create table form_named as
  select a.*,b.n_share_classes,b.n_cap_bom,b.n_cap_2001,
         b.cap_firm_bom,b.cap_firm_2001
  from form_named0 as a inner join firmcap as b
    on a.PERMCO=b.PERMCO and a.fmonth=b.fmonth
  where b.n_cap_bom=b.n_share_classes
    and b.n_cap_2001=b.n_share_classes
    and b.cap_firm_2001>=150000000;

  create table formhcnt as
  select a.PERMNO,a.fmonth,count(h.mth) as n_hist_months,
         count(h.ret) as n_hist_returns
  from form_named as a left join mraw as h
    on a.PERMNO=h.PERMNO
   and h.mth between intnx('month',a.fmonth,-12,'b') and intnx('month',a.fmonth,-1,'b')
  group by a.PERMNO,a.fmonth;

  create table formhist as
  select a.*,h.n_hist_months,h.n_hist_returns
  from form_named as a left join formhcnt as h
    on a.PERMNO=h.PERMNO and a.fmonth=h.fmonth;

  create table formbase as
  select * from formhist
  where n_hist_months=12 and n_hist_returns=12 and age_months>=12;
quit;

proc sort data=formbase(keep=PERMNO) out=permset nodupkey;
  by PERMNO;
run;

data d0;
  if _n_=1 then do;
    declare hash h(dataset:'work.permset');
    h.defineKey('PERMNO');
    h.defineDone();
  end;
  set crsp.dsf(keep=PERMNO DATE RET VOL SHROUT CFACPR CFACSHR
      where=(date>='01JAN1964'd and date<='30NOV2006'd));
  if h.check() ne 0 then delete;
  dmonth=intnx('month',DATE,0,'b');
  jmonth=intnx('month',DATE+7,0,'b');
  if VOL>=0 and SHROUT>0 then turnover=100*VOL/(SHROUT*1000);
  else turnover=.;
  if RET=-1 then wipe=1; else wipe=0;
  if not missing(RET) and RET < -1 then badret=1; else badret=0;
  if RET>-1 then loggross=log(1+RET); else loggross=0;
  format dmonth jmonth date9.;
run;

proc means data=d0 nway noprint;
  class PERMNO dmonth;
  var turnover;
  output out=volmon(drop=_TYPE_) n=nturn sum=sumturn;
run;
data volmon;
  set volmon;
  nrows=_FREQ_;
  drop _FREQ_;
run;

proc sql;
  create table volagg as
  select f.PERMNO,f.fmonth,
         sum(v.sumturn) as sumturn,
         sum(v.nturn) as nturn,
         sum(v.nrows) as nrows,
         count(v.dmonth) as n_months
  from formbase as f left join volmon as v
    on f.PERMNO=v.PERMNO
   and v.dmonth between intnx('month',f.fmonth,-6,'b') and intnx('month',f.fmonth,-1,'b')
  group by f.PERMNO,f.fmonth;
quit;

data volagg;
  set volagg;
  if n_months=6 and nturn=nrows and nturn>0 then volume_pct=sumturn/nturn;
  else volume_pct=.;
run;

proc sort data=d0 out=d0s;
  by PERMNO dmonth DATE;
run;
data droll;
  set d0s;
  by PERMNO dmonth DATE;
  array q[25] _temporary_;
  retain nday pos nvalid sumret sumsq;
  if first.PERMNO then do;
    nday=0; pos=0; nvalid=0; sumret=0; sumsq=0;
    do k=1 to 25; q[k]=.; end;
  end;
  nday+1;
  pos=mod(pos,25)+1;
  oldret=q[pos];
  if not missing(oldret) then do;
    nvalid=nvalid-1; sumret=sumret-oldret; sumsq=sumsq-oldret*oldret;
  end;
  q[pos]=RET;
  if not missing(RET) then do;
    nvalid=nvalid+1; sumret=sumret+RET; sumsq=sumsq+RET*RET;
  end;
  if nday>=25 and nvalid=25 then
    volatility=sqrt(max(0,(sumsq-sumret*sumret/25)/24));
  else volatility=.;
  if last.dmonth then do;
    nday25=min(nday,25);
    output;
  end;
  keep PERMNO dmonth volatility nday25;
run;
proc sql;
  create table volstat as
  select f.PERMNO,f.fmonth,d.volatility,d.nday25
  from formbase as f left join droll as d
    on f.PERMNO=d.PERMNO and intnx('month',f.fmonth,-1,'b')=d.dmonth;

  create table jmon as
  select PERMNO,jmonth,count(DATE) as nday,count(RET) as nret,
         sum(loggross) as sumlog,sum(wipe) as nwipe,sum(badret) as nbad
  from d0 group by PERMNO,jmonth;
  create table jmonret as
  select *,
         (case when nday>0 and nday=nret and nbad=0
               then (case when nwipe>0 then -1 else exp(sumlog)-1 end)
               else . end) as jmonthret
  from jmon;
  create table j6agg as
  select f.PERMNO,f.fmonth,count(j.jmonth) as n_intervals,
         count(j.jmonthret) as n_valid,mean(j.jmonthret) as j6
  from formbase as f left join jmonret as j
    on f.PERMNO=j.PERMNO
   and j.jmonth between intnx('month',f.fmonth,-6,'b') and intnx('month',f.fmonth,-1,'b')
  group by f.PERMNO,f.fmonth;
quit;
data j6agg;
  set j6agg;
  if n_intervals ne 6 or n_valid ne 6 then j6=.;
run;

proc sql;
  create table futura as
  select f.PERMNO,f.fmonth,
         count(m.mth) as n_future_months,
         count(m.ret) as n_future_returns,
         mean(m.ret) as ret6
  from formbase as f left join mraw as m
    on f.PERMNO=m.PERMNO
   and m.mth between f.fmonth and intnx('month',f.fmonth,5,'b')
  group by f.PERMNO,f.fmonth;
quit;
data futura;
  set futura;
  if n_future_months ne 6 or n_future_returns ne 6 then ret6=.;
run;

data funda0;
  set comp.funda(keep=GVKEY DATADATE FYEAR CEQ SEQ CURCD INDFMT CONSOL POPSRC DATAFMT
    where=(datadate>='01JAN1959'd and datadate<='31DEC2006'd));
  if INDFMT='INDL' and CONSOL='C' and POPSRC='D' and DATAFMT='STD';
  keep GVKEY DATADATE FYEAR CEQ SEQ CURCD;
run;
proc sql;
  create table funda_ct as
  select GVKEY,DATADATE,count(*) as nrec
  from funda0 group by GVKEY,DATADATE;
  create table funda_u as
  select a.* from funda0 as a inner join funda_ct as b
    on a.GVKEY=b.GVKEY and a.DATADATE=b.DATADATE
  where b.nrec=1;

  create table linkraw as
  select f.GVKEY,f.DATADATE,f.FYEAR,f.CEQ,f.SEQ,f.CURCD,
         l.lpermno as PERMNO,l.linkprim,l.linktype,
         (case when l.linkprim='P' then 0 else 1 end) as prirank,
         (case when l.linktype='LC' then 0 else 1 end) as typerank
  from funda_u as f inner join ccm.ccmxpf_linktable as l
    on f.GVKEY=l.GVKEY
   and (missing(l.linkdt) or l.linkdt<=f.DATADATE)
   and (missing(l.linkenddt) or l.linkenddt>=f.DATADATE)
  where l.linkprim in ('P','C') and l.linktype in ('LC','LU');

  create table linkrank as
  select GVKEY,DATADATE,min(prirank) as bestpri,min(typerank) as besttype
  from linkraw group by GVKEY,DATADATE;
  create table linkbest as
  select distinct a.GVKEY,a.DATADATE,a.FYEAR,a.CEQ,a.SEQ,a.CURCD,a.PERMNO
  from linkraw as a inner join linkrank as b
    on a.GVKEY=b.GVKEY and a.DATADATE=b.DATADATE
   and a.prirank=b.bestpri and a.typerank=b.besttype;
  create table link_one as
  select distinct * from linkbest;
  create table linkpermc as
  select PERMNO,DATADATE,count(distinct GVKEY) as ngvkey
  from link_one group by PERMNO,DATADATE;
  create table book_one as
  select a.* from link_one as a inner join linkpermc as b
    on a.PERMNO=b.PERMNO and a.DATADATE=b.DATADATE
  where b.ngvkey=1;
quit;
proc sort data=book_one out=book_desc;
  by PERMNO descending DATADATE;
run;
data book_ranges;
  set book_desc;
  by PERMNO descending DATADATE;
  nextdate=lag(DATADATE);
  if first.PERMNO then nextdate=.;
  start4=intnx('month',DATADATE,4,'b');
  start_exact=intnx('month',DATADATE,0,'b');
  if missing(nextdate) then do;
    end4='31DEC2006'd;
    end_exact='31DEC2006'd;
  end;
  else do;
    end4=intnx('month',nextdate,4,'b')-1;
    end_exact=intnx('month',nextdate,0,'b')-1;
  end;
  format start4 end4 start_exact end_exact date9.;
run;
proc sql;
  create table bmclass4 as
  select distinct f.PERMCO,f.PERMNO,f.fmonth,b.GVKEY,b.DATADATE,b.FYEAR,
         b.CEQ,b.SEQ,b.CURCD
  from form_named0 as f inner join book_ranges as b
    on f.PERMNO=b.PERMNO and f.fmonth between b.start4 and b.end4
  where not missing(f.PERMCO);
  create table bmfirm4 as
  select distinct PERMCO,fmonth,GVKEY,DATADATE,FYEAR,CEQ,SEQ,CURCD
  from bmclass4;
  create table bmfirm4_count as
  select PERMCO,fmonth,count(*) as n_book_records
  from bmfirm4 group by PERMCO,fmonth;
  create table bmfirm4_unique as
  select a.* from bmfirm4 as a inner join bmfirm4_count as b
    on a.PERMCO=b.PERMCO and a.fmonth=b.fmonth
  where b.n_book_records=1;

  create table bmclassexact as
  select distinct f.PERMCO,f.PERMNO,f.fmonth,b.GVKEY,b.DATADATE,b.FYEAR,
         b.CEQ,b.SEQ,b.CURCD
  from form_named0 as f inner join book_ranges as b
    on f.PERMNO=b.PERMNO and f.fmonth between b.start_exact and b.end_exact
  where not missing(f.PERMCO);
  create table bmfirmexact as
  select distinct PERMCO,fmonth,GVKEY,DATADATE,FYEAR,CEQ,SEQ,CURCD
  from bmclassexact;
  create table bmexact_count as
  select PERMCO,fmonth,count(*) as n_book_records
  from bmfirmexact group by PERMCO,fmonth;
  create table bmfirmexact_unique as
  select a.* from bmfirmexact as a inner join bmexact_count as b
    on a.PERMCO=b.PERMCO and a.fmonth=b.fmonth
  where b.n_book_records=1;

  create table bmdata as
  select f.PERMNO,f.PERMCO,f.fmonth,f.cap_bom as cap_security_bom,
         f.cap_firm_bom,
         b4.DATADATE as bookdate4,b4.FYEAR as bookfyear4,b4.CEQ as ceq4,
         b4.SEQ as seq4,b4.CURCD as curcd4,
         be.DATADATE as bookdate_exact,be.FYEAR as bookfyear_exact,
         be.CEQ as ceq_exact,be.SEQ as seq_exact,be.CURCD as curcd_exact
  from formbase as f
  left join bmfirm4_unique as b4
    on f.PERMCO=b4.PERMCO and f.fmonth=b4.fmonth
  left join bmfirmexact_unique as be
    on f.PERMCO=be.PERMCO and f.fmonth=be.fmonth;
quit;
data bmdata_u;
  set bmdata;
  if curcd4='USD' and not missing(ceq4) and cap_firm_bom>0 then bm=ceq4*1000000/cap_firm_bom;
  else bm=.;
  if curcd4='USD' and not missing(ceq4) and cap_security_bom>0 then bm_security=ceq4*1000000/cap_security_bom;
  else bm_security=.;
  if curcd4='USD' and not missing(seq4) and cap_firm_bom>0 then bm_seq=seq4*1000000/cap_firm_bom;
  else bm_seq=.;
  if curcd_exact='USD' and not missing(ceq_exact) and cap_firm_bom>0 then bm_exact=ceq_exact*1000000/cap_firm_bom;
  else bm_exact=.;
run;

data ibraw;
  set ibes.statsum_epsus(keep=TICKER CUSIP STATPERS MEASURE FISCALP FPI ESTFLAG
    CURCODE NUMEST MEANEST MEDEST FPEDATS USFIRM
    where=(statpers>='01AUG1976'd and statpers<='30NOV2006'd));
  if MEASURE='EPS' and USFIRM=1 and CURCODE='USD' and ESTFLAG='P'
     and FISCALP='ANN' and FPI in ('1','2');
  monthkey=intnx('month',STATPERS,0,'b');
  fpemon=intnx('month',FPEDATS,0,'b');
  monthid=(year(monthkey)-1960)*12+month(monthkey)-1;
  format monthkey fpemon date9.;
run;
proc sql;
  create table ibkeycount as
  select TICKER,STATPERS,FPI,fpemon,count(*) as nrow
  from ibraw group by TICKER,STATPERS,FPI,fpemon;
  create table ibunique as
  select a.* from ibraw as a inner join ibkeycount as b
    on a.TICKER=b.TICKER and a.STATPERS=b.STATPERS
   and a.FPI=b.FPI and a.fpemon=b.fpemon
  where b.nrow=1;

  create table ilinkraw as
  select distinct a.TICKER,a.STATPERS,l.PERMNO,l.SCORE
  from ibunique as a inner join wrdsapps.ibcrsphist as l
    on a.TICKER=l.TICKER
   and (missing(l.sdate) or l.sdate<=a.STATPERS)
   and (missing(l.edate) or l.edate>=a.STATPERS)
  where l.SCORE in (0,1);
  create table ilinkbest as
  select TICKER,STATPERS,min(SCORE) as bestscore
  from ilinkraw group by TICKER,STATPERS;
  create table ilinkc as
  select distinct a.TICKER,a.STATPERS,a.PERMNO
  from ilinkraw as a inner join ilinkbest as b
    on a.TICKER=b.TICKER and a.STATPERS=b.STATPERS and a.SCORE=b.bestscore;
  create table ilinkn as
  select TICKER,STATPERS,count(distinct PERMNO) as npermno
  from ilinkc group by TICKER,STATPERS;
  create table ibmap as
  select a.* from ilinkc as a inner join ilinkn as b
    on a.TICKER=b.TICKER and a.STATPERS=b.STATPERS
  where b.npermno=1;

  create table ibmapped as
  select a.*,b.PERMNO
  from ibunique as a inner join ibmap as b
    on a.TICKER=b.TICKER and a.STATPERS=b.STATPERS;
  create table curr as
  select * from ibmapped where FPI='1';
  create table prev as
  select * from ibmapped where FPI in ('1','2');
  create table prev_candidates as
  select c.PERMNO,c.TICKER,c.STATPERS,c.monthkey,c.monthid,c.fpemon,
         c.NUMEST as num_cur,c.MEANEST as mean_cur,c.MEDEST as med_cur,
         p.STATPERS as prev_statpers,p.FPI as prev_fpi,
         p.NUMEST as num_prev,p.MEANEST as mean_prev,p.MEDEST as med_prev
  from curr as c left join prev as p
    on c.TICKER=p.TICKER and p.monthid=c.monthid-1 and p.fpemon=c.fpemon;
quit;
proc sort data=prev_candidates out=prev_candidates_s;
  by TICKER monthid fpemon prev_fpi;
run;
data prev_one;
  set prev_candidates_s;
  by TICKER monthid fpemon;
  if first.fpemon;
run;
proc sql;
  create table rev_price as
  select a.*,m.PRC as p_raw,m.CFACPR,m.CFACSHR,
         abs(m.PRC)/m.CFACSHR as p_share,
         abs(m.PRC)/m.CFACPR as p_price
  from prev_one as a left join mraw as m
    on a.PERMNO=m.PERMNO and intnx('month',a.monthkey,-1,'b')=m.mth;
quit;
data revrow;
  set rev_price;
  if num_cur>=2 and num_prev>=2 and not missing(mean_cur) and not missing(mean_prev)
     and p_share>0 then rev_sh=(mean_cur-mean_prev)/p_share;
  else rev_sh=.;
  if num_cur>=2 and num_prev>=2 and not missing(mean_cur) and not missing(mean_prev)
     and p_price>0 then rev_pr=(mean_cur-mean_prev)/p_price;
  else rev_pr=.;
  if num_cur>=1 and num_prev>=1 and not missing(mean_cur) and not missing(mean_prev)
     and p_share>0 then rev_min1=(mean_cur-mean_prev)/p_share;
  else rev_min1=.;
  if num_cur>=2 and num_prev>=2 and not missing(med_cur) and not missing(med_prev)
     and p_share>0 then rev_med=(med_cur-med_prev)/p_share;
  else rev_med=.;
run;
proc sql;
  create table revraw as
  select a.PERMNO,a.TICKER,a.STATPERS,a.monthid,a.monthkey,
         a.rev_sh as r0_sh,b.rev_sh as r1_sh,c.rev_sh as r2_sh,d.rev_sh as r3_sh,
         a.rev_pr as r0_pr,b.rev_pr as r1_pr,c.rev_pr as r2_pr,d.rev_pr as r3_pr,
         a.rev_min1 as r0_m1,b.rev_min1 as r1_m1,c.rev_min1 as r2_m1,d.rev_min1 as r3_m1,
         a.rev_med as r0_md,b.rev_med as r1_md,c.rev_med as r2_md,d.rev_med as r3_md
  from revrow as a
  left join revrow as b on a.PERMNO=b.PERMNO and b.monthid=a.monthid-1
  left join revrow as c on a.PERMNO=c.PERMNO and c.monthid=a.monthid-2
  left join revrow as d on a.PERMNO=d.PERMNO and d.monthid=a.monthid-3
  where not missing(a.rev_sh) and not missing(b.rev_sh)
    and not missing(c.rev_sh) and not missing(d.rev_sh);
quit;
data rev3;
  set revraw;
  fmonth=intnx('month',monthkey,1,'b');
  if STATPERS<fmonth;
  rev3_sum4=r0_sh+r1_sh+r2_sh+r3_sh;
  rev3_mean3=(r0_sh+r1_sh+r2_sh)/3;
  rev3_sum3=r0_sh+r1_sh+r2_sh;
  rev3_pr4=r0_pr+r1_pr+r2_pr+r3_pr;
  rev3_min1=(r0_m1+r1_m1+r2_m1+r3_m1);
  rev3_med=(r0_md+r1_md+r2_md+r3_md);
  format fmonth date9.;
run;
proc sort data=rev3 out=rev3_s;
  by PERMNO fmonth;
run;
data rev3_u;
  set rev3_s;
  by PERMNO fmonth;
  if first.fmonth and last.fmonth;
run;
proc sql;
  create table rev3_loose as
  select a.PERMNO,a.TICKER,a.STATPERS,
         intnx('month',a.monthkey,1,'b') as fmonth format=date9.,
         (a.rev_min1+b.rev_min1+c.rev_min1)/3 as rev3_mean3_n1,
         a.rev_min1+b.rev_min1+c.rev_min1 as rev3_sum3_n1
  from revrow as a
  left join revrow as b on a.PERMNO=b.PERMNO and b.monthid=a.monthid-1
  left join revrow as c on a.PERMNO=c.PERMNO and c.monthid=a.monthid-2
  where not missing(a.rev_min1) and not missing(b.rev_min1)
    and not missing(c.rev_min1);
quit;
proc sort data=rev3_loose out=rev3_loose_s;
  by PERMNO fmonth;
run;
data rev3_loose_u;
  set rev3_loose_s;
  by PERMNO fmonth;
  if first.fmonth and last.fmonth and STATPERS<fmonth;
run;

proc sql;
  create table reg0 as
  select f.PERMNO,f.PERMCO,f.fmonth,f.cap_firm_2001 as cap_2001,
         f.cap_firm_bom,f.cap_bom as cap_security_bom,
         f.n_share_classes,f.age_months,f.nasdaq,
         f.n_hist_months,f.n_hist_returns,
         b.bm,b.bm_security,b.bm_seq,b.bm_exact,b.curcd4 as bmcurcd,
         v.volume_pct as volume,
         x.volatility,x.nday25,
         j.j6,j.n_intervals as n_j6_intervals,j.n_valid as n_j6_valid,
         r.ret6,r.n_future_months,r.n_future_returns,
         z.rev3_sum4,z.rev3_mean3,z.rev3_sum3,z.rev3_pr4,z.rev3_min1,z.rev3_med,
         z.STATPERS as last_statpers,
         l.rev3_mean3_n1,l.rev3_sum3_n1,l.STATPERS as alt_last_statpers
  from formbase as f
  left join bmdata_u as b on f.PERMNO=b.PERMNO and f.fmonth=b.fmonth
  left join volagg as v on f.PERMNO=v.PERMNO and f.fmonth=v.fmonth
  left join volstat as x on f.PERMNO=x.PERMNO and f.fmonth=x.fmonth
  left join j6agg as j on f.PERMNO=j.PERMNO and f.fmonth=j.fmonth
  left join futura as r on f.PERMNO=r.PERMNO and f.fmonth=r.fmonth
  left join rev3_u as z on f.PERMNO=z.PERMNO and f.fmonth=z.fmonth
  left join rev3_loose_u as l on f.PERMNO=l.PERMNO and f.fmonth=l.fmonth;
quit;

data reg0;
  set reg0;
  monthid=(year(fmonth)-1960)*12+month(fmonth)-1;
  age_group=.;
  label ret6="Average monthly returns in the six months after formation"
        PERMNO="CRSP security used for the individual-stock return observation"
        PERMCO="Same-date CRSP company identifier from the prior month"
        cap_2001="Beginning-month PERMCO common-share market equity in 2001 dollars"
        cap_firm_bom="Beginning-month PERMCO common-share market equity, dollars"
        cap_security_bom="Beginning-month individual PERMNO market equity, dollars"
        n_share_classes="Active eligible ordinary PERMNO share classes under PERMCO"
        age_months="Months since first monthly CRSP observation"
        volume="Six-month mean daily turnover, percent"
        volatility="Standard deviation of 25 prior daily returns"
        j6="Mean of six lagged monthly compounded returns"
        bm="Prior available fiscal-year CEQ divided by PERMCO market equity"
        bm_security="Prior available fiscal-year CEQ divided by PERMNO market equity"
        bm_exact="Latest prior fiscal-year CEQ without a four-month reporting lag"
        bm_seq="Prior available fiscal-year SEQ divided by beginning-month market value"
        rev3_sum4="Four consecutive price-scaled same-horizon revisions"
        rev3_mean3="Mean of current and two prior monthly revisions";
run;

proc sort data=reg0 out=rank0;
  by fmonth;
run;
proc rank data=rank0 out=rank1 groups=10;
  by fmonth;
  var cap_2001 bm j6 rev3_sum4 rev3_sum3 rev3_mean3_n1;
  ranks size10 bm10 j610 rev10 revsum3 reval10;
run;
proc sort data=rank1 out=rank1s;
  by fmonth nasdaq;
run;
proc rank data=rank1s out=rank2 groups=3;
  by fmonth nasdaq;
  var volume;
  ranks volumeg;
run;
proc sort data=rank2 out=rank2s;
  by fmonth;
run;
proc rank data=rank2s out=rank3 groups=3;
  by fmonth;
  var volatility age_months;
  ranks volg ageg;
run;
data outlib.iu_firm_months;
  set rank3;
  monthid=(year(fmonth)-1960)*12+month(fmonth)-1;
  size_rank=size10/9;
  bm_rank=bm10/9;
  j6_rank=j610/9;
  rev3_rank=rev10/9;
  rev3_3rank=revsum3/9;
  rev3_alt_rank=reval10/9;
  if missing(volg) or missing(volumeg) then do;
    iulo2=.; iuhigh2=.;
  end;
  else do;
    iulo2=(volg=0 and volumeg=0);
    iuhigh2=(volg=2 and volumeg=2);
  end;
  if missing(volg) or missing(volumeg) or missing(ageg) then do;
    iulo3=.; iuhigh3=.;
  end;
  else do;
    iulo3=(volg=0 and volumeg=0 and ageg=2);
    iuhigh3=(volg=2 and volumeg=2 and ageg=0);
  end;
  j6lo2=j6_rank*iulo2;
  j6hi2=j6_rank*iuhigh2;
  j6lo3=j6_rank*iulo3;
  j6hi3=j6_rank*iuhigh3;
  revlo2=rev3_rank*iulo2;
  revhi2=rev3_rank*iuhigh2;
  revlo3=rev3_rank*iulo3;
  revhi3=rev3_rank*iuhigh3;
  revlo2_3=rev3_3rank*iulo2;
  revhi2_3=rev3_3rank*iuhigh2;
  revlo3_3=rev3_3rank*iulo3;
  revhi3_3=rev3_3rank*iuhigh3;
  revlo2_alt=rev3_alt_rank*iulo2;
  revhi2_alt=rev3_alt_rank*iuhigh2;
  revlo3_alt=rev3_alt_rank*iulo3;
  revhi3_alt=rev3_alt_rank*iuhigh3;
  format fmonth yymmn6.;
  label size_rank="Monthly decile rank of beginning-month size, 0 to 1"
        bm_rank="Monthly decile rank of book-to-market, 0 to 1"
        j6_rank="Monthly decile rank of price momentum, 0 to 1"
        rev3_rank="Monthly decile rank of four-term REV3, 0 to 1"
        rev3_3rank="Monthly decile rank of three-term cumulative REV3, 0 to 1"
        iulo2="Low uncertainty: low volatility and volume"
        iuhigh2="High uncertainty: high volatility and volume"
        iulo3="Low uncertainty: low volatility/volume, old age"
        iuhigh3="High uncertainty: high volatility/volume, young age"
        j6lo2="J6 rank times low-IU2"
        j6hi2="J6 rank times high-IU2"
        j6lo3="J6 rank times low-IU3"
        j6hi3="J6 rank times high-IU3"
        revlo2="REV3 rank times low-IU2"
        revhi2="REV3 rank times high-IU2"
        revlo3="REV3 rank times low-IU3"
        revhi3="REV3 rank times high-IU3"
        revlo2_3="Three-term REV3 rank times low-IU2"
        revhi2_3="Three-term REV3 rank times high-IU2"
        revlo3_3="Three-term REV3 rank times low-IU3"
        revhi3_3="Three-term REV3 rank times high-IU3"
        rev3_alt_rank="Three-term mean REV3 rank, one analyst minimum"
        revlo2_alt="Three-term REV3 mean times low-IU2"
        revhi2_alt="Three-term REV3 mean times high-IU2"
        revlo3_alt="Three-term REV3 mean times low-IU3"
        revhi3_alt="Three-term REV3 mean times high-IU3";
run;

proc sql;
  select count(*),count(distinct PERMNO),count(distinct fmonth)
    into :n_final,:n_perm,:n_month from outlib.iu_firm_months;
  select sum(n_share_classes>1),max(n_share_classes),count(distinct PERMCO)
    into :n_multiclass_rows,:maxclass,:n_permc from outlib.iu_firm_months;
  select count(*),sum(not missing(bm)),sum(not missing(bm_security)),
         sum(not missing(bm) and not missing(bm_security) and abs(bm-bm_security)>1e-12),
         sum(n_share_classes>1 and not missing(bm) and not missing(bm_security) and abs(bm-bm_security)>1e-12)
    into :nbmrows,:nbmfirm,:nbmsec,:nbmdiff,:nbmdiffmulti
    from outlib.iu_firm_months;
  select count(*) into :n_dup from
    (select PERMNO,fmonth,count(*) as n from outlib.iu_firm_months
      group by PERMNO,fmonth having count(*)>1);
  select count(*),min(fmonth),max(fmonth)
    into :n_rev,:rev_min,:rev_max
    from outlib.iu_firm_months where not missing(rev3_sum4);
  select count(*),sum(not missing(CFACPR) and not missing(CFACSHR)),
         sum(not missing(CFACPR) and not missing(CFACSHR) and abs(CFACPR-CFACSHR)>.001)
    into :nfacrows,:nfacvalid,:nfactor_diff
    from rev_price;
  select count(*),count(rev3_sum4),count(rev3_pr4),
         sum(not missing(rev3_sum4) and not missing(rev3_pr4) and abs(rev3_sum4-rev3_pr4)>.0000001),
         count(rev3_alt_rank)
    into :nrevbase,:nrevsh,:nrevpr,:nrevdiff,:nrevalt
    from outlib.iu_firm_months;
  select count(*),sum(name_vs_msf_months>0),sum(name_vs_msf_months<0),
         min(name_vs_msf_months),max(name_vs_msf_months)
    into :nagecheck,:nnameafter,:nnamebefore,:agediffmin,:agediffmax
    from age_dates;
  select count(*) into :njan65 from outlib.iu_firm_months where fmonth='01JAN1965'd;
quit;
%put Final keys=&n_final permnos=&n_perm months=&n_month duplicate_keys=&n_dup;
%put PERMCO rows=&n_permc multiclass_PERMNO_rows=&n_multiclass_rows max_share_classes=&maxclass;
%put BM rows=&nbmrows firm_market_equity=&nbmfirm single_PERMNO_market_equity=&nbmsec differing_ratios=&nbmdiff differing_multiclass_rows=&nbmdiffmulti;
%put REV3 support rows=&n_rev first_month=&rev_min last_month=&rev_max;
%put CPI Jan65 formation rows=&njan65;
%put REV3 factors rows=&nfacrows usable=&nfacvalid CFACPR_CFACSHR_mismatches=&nfactor_diff;
%put REV3 compare baseline_rows=&nrevsh cfacpr_rows=&nrevpr differing_terms=&nrevdiff alt_3term_rows=&nrevalt;
%put Name_vs_first_MSF rows=&nagecheck NAMEDT_after_MSF=&nnameafter NAMEDT_before_MSF=&nnamebefore months_min=&agediffmin months_max=&agediffmax;

proc sql;
  create table work.annual_counts as
  select year(fmonth) as year,
         count(*) as candidate_rows,
         count(distinct PERMNO) as unique_permnos,
         count(distinct PERMCO) as unique_permcos,
         sum(not missing(ret6)) as return6_rows,
         sum(not missing(size_rank) and not missing(bm_rank) and
             not missing(j6_rank) and not missing(iulo2) and not missing(iuhigh2) and
             not missing(ret6)) as panela_iu2_rows,
         sum(not missing(size_rank) and not missing(bm_rank) and
             not missing(j6_rank) and not missing(iulo3) and not missing(iuhigh3) and
             not missing(ageg) and not missing(ret6)) as panela_iu3_rows,
         sum(not missing(size_rank) and not missing(bm_rank) and
             not missing(rev3_rank) and not missing(iulo2) and not missing(iuhigh2) and
             not missing(ret6)) as panelb_iu2_rows,
         sum(not missing(size_rank) and not missing(bm_rank) and
             not missing(rev3_rank) and not missing(iulo3) and not missing(iuhigh3) and
             not missing(ageg) and not missing(ret6)) as panelb_iu3_rows
  from outlib.iu_firm_months group by calculated year;
quit;
proc print data=work.annual_counts noobs;
run;
proc means data=outlib.iu_firm_months n mean median p25 p75;
  var age_months volatility volume n_share_classes cap_2001 cap_security_bom
      bm bm_security bm_exact bm_seq j6 ret6 rev3_sum4 rev3_mean3;
run;
proc means data=work.age_dates n nmiss min median max;
  var name_vs_msf_months;
run;
proc freq data=outlib.iu_firm_months;
  tables fmonth / noprint out=work.monthcounts;
run;
proc sql;
  select count(*) as months_in_dataset,
         min(fmonth) as first_month format=yymmn6.,
         max(fmonth) as last_month format=yymmn6.
  from work.monthcounts;
quit;

proc contents data=outlib.iu_firm_months varnum;
run;
