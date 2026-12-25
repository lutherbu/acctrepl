options errorabend nodate nonumber nocenter ls=160 ps=100;

/* Original-period reconstruction.  All inputs are opened read-only. */
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&sasroot./comp/d_na" access=readonly;
libname crsp "&sasroot./crsp/a_stock" access=readonly;
libname ccm "&sasroot./crsp/a_ccm" access=readonly;
libname risk "&sasroot./riskmetrics/governance" access=readonly;
libname tfn "&sasroot./tfn/s34" access=readonly;
libname frb "&sasroot./frb" access=readonly;

/* Annual Compustat amounts are retained in their dated reporting currency.
   Standard consolidated industrial records are restricted to the years needed
   for the centered windows, lagged controls, and the R&D reserve. */
data anraw;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd
      at lt ceq prcc_f csho xrd xad lifr pstk dvpa dlc dltt che ivao mib
      ni dp oancf recch invch apalch txach sich
      where=(datadate>='01JAN1975'd and datadate<='31DEC1998'd and
             indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if missing(fyear) then fyear=year(datadate);
  year=year(datadate);
  if year>=1975 and year<=1998 and not missing(gvkey) and not missing(datadate);
run;

proc sql noprint;
  select count(*) into :andup trimmed from
    (select gvkey,year from anraw group by gvkey,year having count(*)>1);
quit;
%put NOTE: Annual company-calendar-year groups with more than one standard record=&andup;

proc sort data=anraw out=anall;
  by gvkey year datadate;
run;
data anall;
  set anall;
  by gvkey year datadate;
  if last.year;
  sic2=floor(sich/100);
  acc_y=.;
  if not missing(curcd) and at>0 and
     nmiss(ni,dp,oancf,recch,invch,apalch,txach)=0 then
       acc_y=(ni+dp-oancf+recch+invch+apalch+txach)/at;
  lifr0=coalesce(lifr,0);
  xrd0=coalesce(xrd,0);
  xad0=coalesce(xad,0);
  noa=coalesce(ceq,.)-coalesce(dvpa,0)+coalesce(dlc,0)+coalesce(dltt,0)
      +coalesce(pstk,0)+coalesce(dvpa,0)-coalesce(che,0)-coalesce(ivao,0)
      +coalesce(mib,0);
run;
proc sql;
  create table fydup as
  select gvkey,fyear,count(*) as n
  from anraw group by gvkey,fyear having count(*)>1;
  select count(*) as duplicated_gvkey_fyear_groups,
         sum(n-1) as excess_fiscal_year_rows
  from fydup;
quit;
proc sort data=anraw out=anfy0;
  by gvkey fyear datadate;
run;
data anfy;
  set anfy0;
  by gvkey fyear datadate;
  if last.fyear;
  xrd0=coalesce(xrd,0);
run;
proc sort data=anfy; by gvkey datadate; run;
data fygaps;
  set anfy;
  by gvkey;
  retain prevdate prevfyear;
  if first.gvkey then do; prevdate=.; prevfyear=.; end;
  month_gap=.; fye_change=.; fiscal_jump=.;
  if not first.gvkey then do;
    month_gap=intck('month',prevdate,datadate);
    fye_change=(month(prevdate) ne month(datadate));
    fiscal_jump=(fyear-prevfyear ne 1);
  end;
  prevdate=datadate; prevfyear=fyear;
run;
proc sql;
  select count(*) as consecutive_fyear_links,
         sum(month_gap ne 12) as links_not_12_months,
         sum(fye_change=1) as fiscal_year_end_month_changes,
         sum(fiscal_jump=1) as nonconsecutive_fyear_links
  from fygaps where not missing(month_gap);
quit;

/* Annual negative non-operating accruals: five fiscal years centered on t,
   including 1992 where needed, with at least two usable annual ratios. */
proc sql;
  create table accwin as
  select t.gvkey,t.year,x.acc_y
  from anall as t left join anall as x
    on t.gvkey=x.gvkey and x.year between t.year-2 and t.year+2
  where t.year between 1988 and 1996;
quit;
proc sort data=accwin; by gvkey year; run;
proc means data=accwin noprint;
  by gvkey year;
  var acc_y;
  output out=accr0(drop=_type_ _freq_) n=nacc mean=meanacc;
run;
data accr;
  set accr0;
  if nacc>=2 then c_accr=-meanacc;
  else c_accr=.;
run;

/* Convert Compustat quarterly year-to-date OANCFY to a single-quarter flow.
   A difference is made only against the immediately preceding fiscal quarter
   in the same currency. */
data qraw;
  set comp.fundq(keep=gvkey datadate fyearq fqtr indfmt consol popsrc datafmt
      curcdq ibq oancfy
      where=(datadate>='01JAN1985'd and datadate<='31DEC1998'd and
             indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if fyearq>=1985 and fyearq<=1998 and fqtr>=1 and fqtr<=4;
  year=year(datadate);
run;
proc sql noprint;
  select count(*) into :qdup trimmed from
    (select gvkey,fyearq,fqtr from qraw group by gvkey,fyearq,fqtr having count(*)>1);
quit;
%put NOTE: Quarterly company-fiscal-quarter groups with more than one standard record=&qdup;
proc sort data=qraw out=qbase;
  by gvkey fyearq fqtr datadate;
run;
data qbase;
  set qbase;
  by gvkey fyearq fqtr datadate;
  if last.fqtr;
run;
proc sql;
  create table qflow as
  select q.gvkey,q.datadate,q.year,q.fyearq,q.fqtr,q.curcdq,q.ibq,q.oancfy,
    case
      when q.fqtr=1 and not missing(q.oancfy) then q.oancfy
      when q.fqtr>1 and p.fqtr=q.fqtr-1 and q.curcdq=p.curcdq and
           not missing(q.oancfy) and not missing(p.oancfy)
        then q.oancfy-p.oancfy
      else .
    end as cfoq
  from qbase as q left join qbase as p
    on q.gvkey=p.gvkey and q.fyearq=p.fyearq and p.fqtr=q.fqtr-1;
quit;

/* The skewness ratio uses the centered twenty-quarter window.  Only quarters
   with a common currency equal to the observation-year reporting currency
   enter the two skewness calculations. */
proc sql;
  create table skwin0 as
  select t.gvkey,t.year,t.curcd as targetcur,q.curcdq,q.ibq,q.cfoq,q.oancfy
  from anall as t inner join qflow as q
    on t.gvkey=q.gvkey and q.year between t.year-2 and t.year+2
  where t.year between 1988 and 1996 and not missing(t.curcd)
    and not missing(q.ibq);
  create table skwin as
  select gvkey,year,targetcur,ibq,cfoq from skwin0
  where curcdq=targetcur and not missing(cfoq);
  create table skwinlit as
  select gvkey,year,targetcur,ibq,oancfy from skwin0
  where curcdq=targetcur and not missing(oancfy);
  create table skcurcounts as
  select gvkey,year,
         sum(not missing(cfoq) and curcdq=targetcur) as n_singleq_same,
         sum(not missing(cfoq) and curcdq ne targetcur) as n_singleq_currency_out,
         sum(not missing(oancfy) and curcdq=targetcur) as n_literal_ytd_same,
         sum(not missing(oancfy) and curcdq ne targetcur) as n_literal_ytd_currency_out
  from skwin0 group by gvkey,year;
quit;
proc sort data=skwin; by gvkey year; run;
proc means data=skwin noprint;
  by gvkey year;
  var ibq cfoq;
  output out=skew0(drop=_type_ _freq_) n=nibq ncfoq skewness=skibq skcfoq;
run;
data skew;
  set skew0;
  if nibq>=5 and ncfoq>=5 and not missing(skcfoq) and abs(skcfoq)>1e-12 then
    c_skew=-skibq/skcfoq;
  else c_skew=.;
run;
proc sort data=skwinlit; by gvkey year; run;
proc means data=skwinlit noprint;
  by gvkey year;
  var ibq oancfy;
  output out=skewlit0(drop=_type_ _freq_) n=nibq ncy skewness=skibq_lit skcfoy;
run;
data skewlit;
  set skewlit0;
  if nibq>=5 and ncy>=5 and not missing(skcfoy) and abs(skcfoy)>1e-12 then
    c_skew_lit=-skibq_lit/skcfoy;
  else c_skew_lit=.;
run;

/* Historical firm status.  The GSET state is joined through a date-valid CCM
   GVKEY-PERMNO link and date-valid CRSP NCUSIP, never by a current issuer key. */
proc sql;
  create table stlink0 as
  select distinct a.gvkey,a.year,a.datadate,l.lpermno as permno,
         m.ncusip,g.state,g.de_inc
  from anall as a
  left join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=a.datadate)
       and (missing(l.linkenddt) or a.datadate<=l.linkenddt)
  left join crsp.msenames as m
    on l.lpermno=m.permno and m.shrcd in (10,11)
       and a.datadate between m.namedt and m.nameendt
  left join risk.gset as g
    on substr(m.ncusip,1,6)=g.cn6 and a.datadate between g.date1 and g.date2
  where a.year between 1988 and 1996;
quit;
proc sql;
  create table stcheck as
  select gvkey,year,count(distinct permno) as nperm,
         count(distinct upcase(strip(state))) as nstate,
         count(distinct de_inc) as ndeinc,
         min(upcase(strip(state))) as state length=12,
         min(de_inc) as de_inc_min,max(de_inc) as de_inc_max
  from stlink0 group by gvkey,year;
quit;
data state;
  set stcheck;
  if nperm=1 and nstate=1 and ndeinc=1 and not missing(state) and
     ((state='DE' and de_inc_min=1 and de_inc_max=1) or
      (state ne 'DE' and de_inc_min=0 and de_inc_max=0));
  del=(state='DE');
run;
proc sql;
  create table statefirm0 as
  select gvkey,count(*) as nyears,min(del) as mindel,max(del) as maxdel
  from state where year ne 1992 group by gvkey;
quit;
data statefirm;
  set statefirm0;
  stable_state=(nyears>=2 and mindel=maxdel);
run;

/* Dated 1993 Merton EDF.  Equity, debt, the Treasury rate, and volatility use
   one issuer-specific 1993 valuation date: the Compustat DATADATE for debt,
   the latest eligible CRSP price at or before that date, a rate no later than
   that price date, and daily volatility over the trailing 365 calendar days. */
proc sql;
  create table ebase0 as
  select distinct a.gvkey,a.datadate,a.dlc,a.dltt,l.lpermno as permno
  from anall as a inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=a.datadate)
       and (missing(l.linkenddt) or a.datadate<=l.linkenddt)
  inner join crsp.msenames as m
    on l.lpermno=m.permno and m.shrcd in (10,11)
       and a.datadate between m.namedt and m.nameendt
  where a.year=1993 and a.curcd='USD';
  create table ebase1 as
  select gvkey,count(distinct permno) as nperm,min(datadate) as datadate,
         min(dlc) as dlc,max(dltt) as dltt,min(permno) as permno
  from ebase0 group by gvkey having calculated nperm=1;
quit;
data dsf93;
  set crsp.dsf(keep=permno date prc shrout
      where=(date>='01JAN1993'd and date<='31DEC1993'd));
run;
proc sql;
  create table eqcand as
  select e.gvkey,e.datadate,e.dlc,e.dltt,e.permno,d.date,d.prc,d.shrout
  from ebase1 as e inner join dsf93 as d
    on e.permno=d.permno and d.date<=e.datadate and d.date>=e.datadate-7
  inner join crsp.msenames as m
    on d.permno=m.permno and m.shrcd in (10,11) and d.date between m.namedt and m.nameendt;
  create table eqdate as
  select gvkey,datadate,permno,max(date) as pxdate,min(dlc) as dlc,max(dltt) as dltt
  from eqcand group by gvkey,datadate,permno;
  create table eqbase as
  select e.gvkey,e.datadate,e.dlc,e.dltt,e.permno,d.prc,d.shrout,e.pxdate
  from eqdate as e inner join eqcand as d
    on e.gvkey=d.gvkey and e.datadate=d.datadate and e.permno=d.permno
       and e.pxdate=d.date;
  create table volcand as
  select e.gvkey,e.datadate,e.permno,e.pxdate,d.ret
  from eqbase as e inner join crsp.dsf as d
    on e.permno=d.permno and d.date<=e.pxdate and d.date>=e.pxdate-365
  where not missing(d.ret);
  create table vol93 as
  select gvkey,datadate,permno,pxdate,count(ret) as nret,std(ret) as sret
  from volcand group by gvkey,datadate,permno,pxdate;
  create table ratebase as
  select e.gvkey,e.datadate,e.dlc,e.dltt,e.permno,e.prc,e.shrout,e.pxdate,
         max(r.date) as rdate
  from eqbase as e left join frb.rates_daily as r
    on r.date<=e.pxdate and not missing(r.dgs1)
  group by e.gvkey,e.datadate,e.dlc,e.dltt,e.permno,e.prc,e.shrout,e.pxdate;
  create table edf_input as
  select e.gvkey,e.datadate,e.permno,e.prc,e.shrout,e.dlc,e.dltt,e.pxdate,
         r.dgs1 as ratepct
  from ratebase as e left join frb.rates_daily as r on e.rdate=r.date;
quit;
proc sort data=edf_input; by gvkey datadate permno pxdate; run;
proc sort data=vol93; by gvkey datadate permno pxdate; run;
data edf_iter0;
  merge edf_input(in=a) vol93(in=b);
  by gvkey datadate permno pxdate;
  if a and b;
  e_m=abs(prc)*shrout/1000;
  debt=coalesce(dlc,0)+0.5*coalesce(dltt,0);
  rf=ratepct/100;
  sigmae=sret*sqrt(252);
  edf=.; converged=0; iter=0; va=.; siga=.;
  if not missing(e_m) and e_m>0 and not missing(ratepct) and nret>=100
     and not (missing(dlc) and missing(dltt)) and debt>=0 and sigmae>0 then do;
    if debt=0 then do; edf=0; converged=1; end;
    else do;
      va=e_m+debt;
      siga=max(sigmae*e_m/va,1e-6);
      do iter=1 to 500 while (converged=0);
        if va<=0 or siga<=0 then leave;
        d1=(log(va/debt)+rf+0.5*siga*siga)/siga;
        d2=d1-siga;
        n1=probnorm(d1);
        n2=probnorm(d2);
        if n1<=1e-12 then leave;
        vanew=(e_m+debt*exp(-rf)*n2)/n1;
        signew=sigmae*e_m/(vanew*n1);
        delta=max(abs(vanew-va)/max(va,1e-9),abs(signew-siga));
        if vanew<=0 or signew<=0 or signew>5 then leave;
        va=vanew; siga=signew;
        if delta<1e-7 then converged=1;
      end;
      if converged then do;
        d1=(log(va/debt)+rf+0.5*siga*siga)/siga;
        d2=d1-siga;
        edf=probnorm(-d2);
      end;
    end;
  end;
  keep gvkey edf converged iter nret sigmae debt e_m rf pxdate;
run;
proc sql;
  create table edf0 as
  select gvkey,min(edf) as edf,min(converged) as converged,
         max(nret) as nret,max(iter) as iter
  from edf_iter0 group by gvkey having count(*)=1;
quit;
proc univariate data=edf0(where=(converged=1 and not missing(edf))) noprint;
  var edf;
  output out=edfthr pctlpts=75 pctlpre=edf_ pctlname=p75;
run;
data edf93;
  if _n_=1 then set edfthr;
  set edf0;
  if converged=1 and not missing(edf) then hedf93=(edf>=edf_p75);
  else hedf93=.;
run;
proc sql;
  create table edfsummary as
  select count(*) as n_linked_firms,
         sum(nret>=100) as n_vol_eligible,
         sum(not missing(edf)) as n_edf_observed,
         sum(converged=1) as n_converged,
         sum(converged=0) as n_not_converged,
         sum(edf=0) as n_zero_edf,sum(edf=1) as n_unit_edf,
         min(edf) as min_edf,max(edf) as max_edf
  from edf93;
  create table edfcut as
  select min(edf_p75) as cutoff,sum(hedf93=1) as n_high_risk,
         sum(edf=edf_p75) as n_cutoff_ties,count(*) as n_converged_edf
  from edf93 where converged=1 and not missing(edf);
  select count(distinct gvkey) as n_1993_equity_debt_links from ebase1;
  select count(distinct gvkey) as n_with_eligible_price from eqbase;
  select count(distinct gvkey) as n_with_dated_rate from edf_input;
  select count(distinct gvkey) as n_with_trailing_vol from edf_iter0;
quit;

/* Historical Spectrum 13F holdings from TFN.S34.  RDATE is the exact
   quarter-end.  Select the first FDATE for each MGRNO x RDATE and retain all
   of that file's positions.  FDATE is a vendor vintage, not a public release
   date.  Position shares are actual shares on the FDATE basis.  CRSP CFACSHR
   converts them to the common adjusted basis used for quarter-end sharesout. */
data s34raw;
  set tfn.s34(keep=rdate fdate mgrno cusip shares shrout1 shrout2);
  where rdate>='01JAN1987'd and rdate<='31DEC1995'd;
  if rdate=intnx('qtr',rdate,0,'end') and not missing(mgrno) and not missing(fdate);
run;
proc sql;
  create table mgrfirst as
  select mgrno,rdate,min(fdate) as fdate format=date9.,count(distinct fdate) as n_versions
  from s34raw group by mgrno,rdate;
  create table s34first0 as
  select s.* from s34raw as s inner join mgrfirst as f
    on s.mgrno=f.mgrno and s.rdate=f.rdate and s.fdate=f.fdate;
quit;
proc sql;
  select count(*) as manager_quarters,sum(n_versions>1) as manager_quarters_multiversion,
         sum(n_versions) as version_rows
  from mgrfirst;
  select count(*) as first_file_rows,
         sum(not missing(cusip) and shares>0) as positive_cusip_positions,
         sum(shrout1>0) as positive_shrout1,
         sum(shrout2>0) as positive_shrout2,
         sum(shrout1>0 and shrout2>0) as both_shareout_units,
         sum(shrout1>0 and shrout2>0 and abs(shrout2-shrout1*1000)<=1000) as shareout_units_agree
  from s34first0;
quit;
proc sort data=s34first0 out=s34exact nodupkey dupout=s34dups;
  by mgrno rdate fdate cusip shares;
run;
proc sql;
  select count(*) as exact_duplicate_position_rows from s34dups;
quit;
data s34pos;
  set s34exact;
  if not missing(cusip) and shares>0;
  cusip8=substr(strip(cusip),1,8);
  if lengthn(cusip8)=8;
run;
proc sql;
  create table ownpos as
  select mgrno,rdate,fdate,cusip8,
         sum(shares) as sharesheld,count(*) as nlines,
         max(shrout1) as shrout1,max(shrout2) as shrout2
  from s34pos group by mgrno,rdate,fdate,cusip8;
  create table ownmap0 as
  select distinct h.mgrno,h.rdate,h.fdate,h.cusip8,h.sharesheld,h.nlines,
         h.shrout1,h.shrout2,m.permno,l.gvkey
  from ownpos as h
  inner join crsp.msenames as m
    on not missing(m.ncusip) and h.cusip8=substr(strip(m.ncusip),1,8)
       and m.shrcd in (10,11)
       and h.rdate between m.namedt and m.nameendt
  inner join ccm.ccmxpf_linktable as l
    on m.permno=l.lpermno and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=h.rdate)
       and (missing(l.linkenddt) or h.rdate<=l.linkenddt);
  create table ownmapkey as
  select rdate,cusip8,
         count(distinct gvkey) as ngvkey,count(distinct permno) as nperm
  from ownmap0 group by rdate,cusip8;
  create table owncids as select distinct rdate,cusip8 from ownpos;
  create table ownmapstatus as
  select a.rdate,a.cusip8,coalesce(k.ngvkey,0) as ngvkey,coalesce(k.nperm,0) as nperm
  from owncids as a left join ownmapkey as k
    on a.rdate=k.rdate and a.cusip8=k.cusip8;
  select count(*) as input_cusip_quarters,
         sum(ngvkey=0) as unmapped_cusip_quarters,
         sum(ngvkey>1 or nperm>1) as ambiguous_cusip_quarters,
         sum(ngvkey=1 and nperm=1) as unique_cusip_quarters
  from ownmapstatus;
  select count(*) as duplicate_ownpos_keys from
    (select mgrno,rdate,cusip8 from ownpos group by mgrno,rdate,cusip8 having count(*)>1);
  select count(*) as duplicate_ownmapkey_keys from
    (select rdate,cusip8 from ownmapkey group by rdate,cusip8 having count(*)>1);
  create table ownlink as
  select a.* from ownmap0 as a inner join ownmapkey as k
    on a.rdate=k.rdate and a.cusip8=k.cusip8
  where k.ngvkey=1 and k.nperm=1;
  create table gvq as select distinct gvkey,rdate from ownlink;
  create table badkey as
  select rdate,cusip8 from ownmapstatus
  where ngvkey ne 1 or nperm ne 1;
  create table badprefix0 as
  select distinct k.rdate,k.cusip8,l.gvkey
  from badkey as k inner join crsp.msenames as m
    on not missing(m.ncusip) and substr(strip(k.cusip8),1,6)=substr(strip(m.ncusip),1,6)
       and m.shrcd in (10,11) and k.rdate between m.namedt and m.nameendt
  inner join ccm.ccmxpf_linktable as l
    on m.permno=l.lpermno and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=k.rdate)
       and (missing(l.linkenddt) or k.rdate<=l.linkenddt);
  create table badq as
  select gvkey,rdate,count(distinct cusip8) as n_bad_cusips
  from badprefix0 group by gvkey,rdate;
  create table permq0 as
  select distinct q.gvkey,q.rdate,l.lpermno as permno
  from gvq as q inner join ccm.ccmxpf_linktable as l
    on l.gvkey=q.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=q.rdate)
       and (missing(l.linkenddt) or q.rdate<=l.linkenddt)
  inner join crsp.msenames as n
    on l.lpermno=n.permno and n.shrcd in (10,11)
       and q.rdate between n.namedt and n.nameendt;
  create table denomc0 as
  select p.gvkey,p.rdate,p.permno,m.date,m.shrout
  from permq0 as p left join crsp.msf as m
    on p.permno=m.permno and year(m.date)=year(p.rdate)
       and month(m.date)=month(p.rdate) and m.date<=p.rdate;
quit;
data cfac_need0;
  length endpoint $1;
  set ownlink(keep=permno rdate fdate);
  targetdt=rdate; endpoint='R'; output;
  targetdt=fdate; endpoint='F'; output;
  keep permno targetdt endpoint;
run;
data cfac_need_d;
  length endpoint $1;
  set permq0(keep=permno rdate);
  targetdt=rdate; endpoint='R';
  keep permno targetdt endpoint;
run;
data cfac_need;
  set cfac_need0 cfac_need_d;
run;
proc sort data=cfac_need nodupkey; by permno endpoint targetdt; run;
proc sql;
  create table cfac_last as
  select n.permno,n.targetdt,n.endpoint,max(d.date) as cdate
  from cfac_need as n left join crsp.dsf as d
    on n.permno=d.permno and d.date<=n.targetdt and d.date>=n.targetdt-10
       and not missing(d.cfacshr) and d.cfacshr>0
  group by n.permno,n.targetdt,n.endpoint;
  create table cfac_end as
  select a.permno,a.targetdt,a.endpoint,a.cdate,d.cfacshr
  from cfac_last as a left join crsp.dsf as d
    on a.permno=d.permno and a.cdate=d.date;
  create table ownlinkc0 as
  select h.*,f.cfacshr as cfac_f,r.cfacshr as cfac_r,
         f.cdate as cfac_f_date,r.cdate as cfac_r_date
  from ownlink as h
  left join cfac_end as f
    on h.permno=f.permno and h.fdate=f.targetdt and f.endpoint='F'
  left join cfac_end as r
    on h.permno=r.permno and h.rdate=r.targetdt and r.endpoint='R';
  create table ownlinkc as
  select *,sharesheld*cfac_f as shares_adj
  from ownlinkc0;
  create table s34shrcheck0 as
  select distinct h.permno,h.rdate,h.fdate,h.cusip8,h.shrout1,m.shrout
  from ownlinkc as h left join crsp.msf as m
    on h.permno=m.permno and m.date=h.rdate
  where h.fdate=h.rdate and h.shrout1>0;
  create table s34shrcheck as
  select count(*) as exact_date_pairs,count(shrout) as crsp_match,
         sum(abs(shrout1*1000000-shrout*1000)<=0.01*shrout1*1000000) as within_one_pct,
         mean(shrout1*1000000/(shrout*1000)) as mean_s34_to_crsp
  from s34shrcheck0;
  create table ownnum as
  select gvkey,rdate,sum(sharesheld) as shares_raw,
         sum(shares_adj) as shares_adj,count(*) as npositions,
         count(shares_adj) as n_factor_positions,
         count(distinct cusip8) as n_cusips,
         sum(fdate ne rdate) as n_fdate_diff,
         sum(missing(cfac_f) or missing(cfac_r)) as n_missing_factor
  from ownlinkc group by gvkey,rdate;
  create table denomc1 as
  select d.*,f.cfacshr as cfac_r
  from denomc0 as d left join cfac_end as f
    on d.permno=f.permno and d.rdate=f.targetdt and f.endpoint='R';
quit;
proc sort data=denomc1; by gvkey rdate permno date; run;
data denom1;
  set denomc1;
  by gvkey rdate permno date;
  if last.permno;
  if not missing(date) and shrout>0 then sharesout_raw=shrout*1000;
  else sharesout_raw=.;
  if not missing(date) and shrout>0 and not missing(cfac_r) and cfac_r>0 then
    sharesout_adj=shrout*1000*cfac_r;
  else sharesout_adj=.;
run;
proc sql;
  create table denomq as
  select gvkey,rdate,count(distinct permno) as nsec,
         count(sharesout_raw) as nsec_with_shareout,
         count(sharesout_adj) as nsec_with_factor,
         sum(sharesout_raw) as sharesout_raw,sum(sharesout_adj) as sharesout_adj
  from denom1 group by gvkey,rdate;
  create table ownq0 as
  select n.gvkey,n.rdate,n.shares_raw,n.shares_adj,n.npositions,n.n_factor_positions,
         n.n_cusips,n.n_fdate_diff,n.n_missing_factor,
         d.sharesout_raw,d.sharesout_adj,d.nsec,d.nsec_with_shareout,d.nsec_with_factor,
         coalesce(b.n_bad_cusips,0) as n_bad_cusips,
         case when d.nsec>0 and d.nsec=d.nsec_with_shareout and d.sharesout_raw>0
              then n.shares_raw/d.sharesout_raw else . end as instq_raw,
         case when n.npositions=n.n_factor_positions and d.nsec>0
                   and d.nsec=d.nsec_with_factor and d.sharesout_adj>0
              then n.shares_adj/d.sharesout_adj else . end as instq_adj,
         case when n.npositions=n.n_factor_positions and d.nsec>0
                   and d.nsec=d.nsec_with_factor and d.sharesout_adj>0
                   and coalesce(b.n_bad_cusips,0)=0
              then n.shares_adj/d.sharesout_adj else . end as instq,
         (n.npositions=n.n_factor_positions and d.nsec>0 and d.nsec=d.nsec_with_factor
             and d.nsec=d.nsec_with_shareout and coalesce(b.n_bad_cusips,0)=0) as completeq
  from ownnum as n left join denomq as d
    on n.gvkey=d.gvkey and n.rdate=d.rdate
  left join badq as b on n.gvkey=b.gvkey and n.rdate=b.rdate;
  create table inst0 as
  select gvkey,year(rdate) as year,count(*) as nq,mean(instq) as instown
  from ownq0 where not missing(instq)
  group by gvkey,calculated year;
  create table instflags as
  select i.gvkey,i.year+1 as year,
         sum(o.instq>1) as instq_gt1_n,max(o.instq) as instq_max,
         count(o.instq) as instq_n,sum(o.n_fdate_diff) as inst_fdate_diff_n,
         sum(o.instq_raw>1) as instq_raw_gt1_n,
         sum(o.instq_adj>1) as instq_adj_gt1_n,
         sum(o.instq_raw>1 and o.instq_adj<=1) as instq_raw_gt1_adj_le1_n,
         sum(o.instq_raw<=1 and o.instq_adj>1) as instq_raw_le1_adj_gt1_n
  from inst0 as i left join ownq0 as o
    on i.gvkey=o.gvkey and year(o.rdate)=i.year and not missing(o.instq)
  group by i.gvkey,calculated year;
  create table ownqyears as
  select year(rdate) as report_year,count(distinct rdate) as quarters,
         count(*) as firm_quarters,count(distinct gvkey) as firms,
         sum(nsec ne nsec_with_shareout) as incomplete_shareout_denominators,
         sum(nsec ne nsec_with_factor) as missing_rdate_factors,
         sum(npositions ne n_factor_positions) as missing_fdate_factors,
         sum(n_bad_cusips>0) as fq_unresolved_pos,
         sum(missing(instq)) as missing_ownership_ratios
  from ownq0 group by calculated report_year;
quit;
proc sql;
  create table instown as
  select i.gvkey,i.year+1 as year,i.nq,i.instown,
         f.instq_gt1_n,f.instq_max,f.instq_n,f.inst_fdate_diff_n,
         f.instq_raw_gt1_n,f.instq_adj_gt1_n,
         f.instq_raw_gt1_adj_le1_n,f.instq_raw_le1_adj_gt1_n
  from inst0 as i left join instflags as f
    on i.gvkey=f.gvkey and i.year+1=f.year
  where i.nq=4;
  create table ownqcheck as
  select count(*) as mapped_firm_quarters,
         sum(completeq) as complete_firm_quarters,
         sum(completeq and n_fdate_diff>0) as complete_with_fdate_change,
         sum(completeq and instq_raw>1) as raw_gt1,
         sum(completeq and instq_adj>1) as adjusted_gt1,
         sum(completeq and instq_raw>1 and instq_adj<=1) as raw_gt1_adjusted_not_gt1,
         sum(completeq and instq_raw<=1 and instq_adj>1) as raw_not_gt1_adjusted_gt1,
         sum(n_missing_factor>0) as num_factor_missing_q,
         sum(nsec ne nsec_with_factor) as den_factor_missing_q,
         sum(n_bad_cusips>0) as prefix_candidate_q
  from ownq0;
quit;

/* Beginning-of-year controls: t-1 annual statement for LEV, BTM, and MVE;
   AT growth uses t and t-1 and therefore requires a matching currency. */
proc sql;
  create table ctl0 as
  select t.gvkey,t.year,t.curcd as curcd_t,p.curcd as curcd_p,
         t.sich,t.at as at_t,p.at as at_p,p.lt,p.ceq,p.prcc_f,p.csho,p.datadate as pdatadate
  from anall as t left join anall as p
    on t.gvkey=p.gvkey and p.year=t.year-1
  where t.year between 1988 and 1996;
quit;
data controls;
  set ctl0;
  sic2=floor(sich/100);
  mve=prcc_f*csho;
  currency_ok=(curcd_t='USD' and curcd_p='USD');
  ctrl_numeric=(at_t>0 and at_p>0 and lt>=0 and not missing(ceq)
                and prcc_f>0 and csho>0 and mve>0 and not missing(sic2));
  if currency_ok and ctrl_numeric then do;
    lnmve=log(mve);
    lev=lt/at_p;
    btm=ceq/mve;
    growth=(at_t-at_p)/at_p;
  end;
  else do; lnmve=.; lev=.; btm=.; growth=.; end;
  litig=.;
  if (sich>=2833 and sich<=2836) or (sich>=3570 and sich<=3577) or
     (sich>=3600 and sich<=3674) or (sich>=5200 and sich<=5961) or
     (sich>=7370 and sich<=7374) then litig=1;
  else if not missing(sich) then litig=0;
  keep gvkey year curcd_t curcd_p currency_ok ctrl_numeric sich sic2
       lnmve lev btm growth litig mve;
run;

/* Cross-check the currency and per-share basis of Compustat PRCC_F against the
   dated CRSP USD closing price. This is diagnostic; the baseline uses PRCC_F. */
proc sql;
  create table pchk_base as
  select c.gvkey,c.year,c.curcd_p,c.prcc_f,l.lpermno as permno,d.date,d.prc
  from ctl0 as c inner join ccm.ccmxpf_linktable as l
    on c.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=c.pdatadate)
       and (missing(l.linkenddt) or c.pdatadate<=l.linkenddt)
  inner join crsp.msenames as m
    on l.lpermno=m.permno and m.shrcd in (10,11)
       and c.pdatadate between m.namedt and m.nameendt
  inner join crsp.dsf as d
    on m.permno=d.permno and d.date<=c.pdatadate and d.date>=c.pdatadate-7
       and year(d.date)=year(c.pdatadate)
  where c.year between 1988 and 1996 and not missing(c.prcc_f) and c.prcc_f>0;
  create table pchk_date as
  select gvkey,year,curcd_p,prcc_f,permno,max(date) as pxdate
  from pchk_base group by gvkey,year,curcd_p,prcc_f,permno;
  create table pcheck as
  select p.curcd_p,p.prcc_f,d.prc,p.prcc_f/abs(d.prc) as price_ratio
  from pchk_date as p inner join pchk_base as d
    on p.gvkey=d.gvkey and p.year=d.year and p.permno=d.permno and p.pxdate=d.date
  where not missing(d.prc) and d.prc ne 0;
quit;

proc sort data=accr; by gvkey year; run;
proc sort data=skew; by gvkey year; run;
proc sort data=skewlit; by gvkey year; run;
proc sort data=skcurcounts; by gvkey year; run;
proc sort data=controls; by gvkey year; run;
proc sort data=state; by gvkey year; run;
proc sort data=instown; by gvkey year; run;
proc sort data=edf93; by gvkey; run;
proc sql;
  create table pzlag as
  select t.gvkey,t.year,t.curcd,t.lifr0,t.xad0,t.noa,t.sich,t.sic2,
         p.year as lagyr,p.curcd as lagcur,p.xad0 as xadlag
  from anall as t left join anall as p
    on t.gvkey=p.gvkey and p.year=t.year-1
  where t.year between 1988 and 1996;
quit;

/* R&D reserve schedule from Lev and Sougiannis (1996), 1991 coefficients.
   The primary age is fiscal-year distance. We retain one latest-dated annual
   statement per GVKEY x FYEAR; the target panel's calendar year remains the
   outcome label. The calendar-age calculation is retained as a diagnostic. */
proc sql;
  create table rdmat as
  select t.gvkey,t.year,t.fyear as targetfy,t.sic2,t.curcd as targetcur,
         x.year as invyear,x.fyear as invfyear,x.curcd as invcur,x.xrd0,x.xrd
  from anall as t left join anfy as x
    on t.gvkey=x.gvkey and x.fyear between t.fyear-8 and t.fyear
  where t.year between 1988 and 1996;
quit;
%macro rdsched(agevar,wvar,nvar);
  &wvar=.; &nvar=.;
  if missing(sic2) then do; &wvar=.; &nvar=.; end;
  else if sic2=28 then do;
    &nvar=8;
    if &agevar=0 then &wvar=.918; else if &agevar=1 then &wvar=.785;
    else if &agevar=2 then &wvar=.627; else if &agevar=3 then &wvar=.466;
    else if &agevar=4 then &wvar=.319; else if &agevar=5 then &wvar=.198;
    else if &agevar=6 then &wvar=.112; else if &agevar=7 then &wvar=.052;
  end;
  else if sic2=35 then do;
    &nvar=6;
    if &agevar=0 then &wvar=.894; else if &agevar=1 then &wvar=.726;
    else if &agevar=2 then &wvar=.534; else if &agevar=3 then &wvar=.348;
    else if &agevar=4 then &wvar=.191; else if &agevar=5 then &wvar=.076;
  end;
  else if sic2=36 then do;
    &nvar=7;
    if &agevar=0 then &wvar=.886; else if &agevar=1 then &wvar=.710;
    else if &agevar=2 then &wvar=.514; else if &agevar=3 then &wvar=.331;
    else if &agevar=4 then &wvar=.185; else if &agevar=5 then &wvar=.090;
    else if &agevar=6 then &wvar=.040;
  end;
  else if sic2=37 then do;
    &nvar=6;
    if &agevar=0 then &wvar=.928; else if &agevar=1 then &wvar=.805;
    else if &agevar=2 then &wvar=.650; else if &agevar=3 then &wvar=.480;
    else if &agevar=4 then &wvar=.309; else if &agevar=5 then &wvar=.147;
  end;
  else if sic2=38 then do;
    &nvar=4;
    if &agevar=0 then &wvar=.865; else if &agevar=1 then &wvar=.658;
    else if &agevar=2 then &wvar=.418; else if &agevar=3 then &wvar=.174;
  end;
  else do;
    &nvar=5;
    if &agevar=0 then &wvar=.890; else if &agevar=1 then &wvar=.714;
    else if &agevar=2 then &wvar=.509; else if &agevar=3 then &wvar=.304;
    else if &agevar=4 then &wvar=.127;
  end;
%mend;
data rdparts;
  set rdmat;
  age=targetfy-invfyear;
  age_cal=year-invyear;
  %rdsched(age,weight,nexpect);
  %rdsched(age_cal,weight_cal,nexpect_cal);
  curbad=(missing(invcur) or invcur ne targetcur);
  nmissx=missing(xrd);
  rdpart=0; rdpart_cal=0;
  if weight>0 then rdpart=xrd0*weight;
  if weight_cal>0 then rdpart_cal=xrd0*weight_cal;
  if weight>0 or weight_cal>0 then output;
run;
proc sql;
  create table rdstock as
  select gvkey,year,sic2,sum(rdpart) as rdstock,sum(rdpart_cal) as rdstock_cal,
         sum(weight>0) as nhist,max(nexpect) as nexpect,
         sum(weight_cal>0) as nhist_cal,max(nexpect_cal) as nexpect_cal,
         sum((weight>0) and curbad) as ncurbad,
         sum((weight_cal>0) and curbad) as ncurbad_cal,
         sum((weight>0) and nmissx) as nmissx,
         sum((weight>0 or weight_cal>0) and age ne age_cal) as n_age_diff
  from rdparts group by gvkey,year,sic2;
  create table pz0 as
  select p.*,r.rdstock,r.rdstock_cal,r.nhist,r.nexpect,r.ncurbad,r.nmissx,
         r.nhist_cal,r.nexpect_cal,r.ncurbad_cal,r.n_age_diff
  from pzlag as p left join rdstock as r
    on p.gvkey=r.gvkey and p.year=r.year;
quit;
data pz;
  set pz0;
  adstock=xad0+coalesce(xadlag,0)/3;
  pz_cur_mismatch=(missing(curcd) or missing(lagcur) or curcd ne lagcur);
  c_pz=.; c_pz_cal=.;
  if not missing(sic2) and not missing(curcd) and curcd=lagcur
     and not missing(lagyr) and noa>0 then do;
    if not missing(rdstock) and nhist=nexpect and ncurbad=0 then
      c_pz=(lifr0+rdstock+adstock)/noa;
    if not missing(rdstock_cal) and nhist_cal=nexpect_cal and ncurbad_cal=0 then
      c_pz_cal=(lifr0+rdstock_cal+adstock)/noa;
  end;
  keep gvkey year c_pz c_pz_cal noa rdstock rdstock_cal nhist nexpect ncurbad nmissx
       nhist_cal nexpect_cal ncurbad_cal n_age_diff pz_cur_mismatch;
run;
proc sort data=pz; by gvkey year; run;

/* Combine dimensional measures, form each within-year decile rank separately,
   and then average the three 0--9 ranks. Tied source values receive mean ranks. */
proc sql;
  create table measurekeycheck as
  select 'ACCR' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from accr group by gvkey,year having count(*)>1)
  union all
  select 'SKEW' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from skew group by gvkey,year having count(*)>1)
  union all
  select 'SKEWLIT' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from skewlit group by gvkey,year having count(*)>1)
  union all
  select 'SKCURCOUNTS' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from skcurcounts group by gvkey,year having count(*)>1)
  union all
  select 'PZ' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from pz group by gvkey,year having count(*)>1);
quit;
data _null_;
  set measurekeycheck;
  if duplicate_keys>0 then do;
    putlog 'ERROR: Nonunique GVKEY-year key before measures merge: ' source= duplicate_keys=;
    abort cancel;
  end;
run;
proc sort data=accr; by gvkey year; run;
proc sort data=skew; by gvkey year; run;
data measures;
  merge accr(keep=gvkey year c_accr) skew(keep=gvkey year c_skew)
        skewlit(keep=gvkey year c_skew_lit)
        skcurcounts(keep=gvkey year n_singleq_currency_out n_literal_ytd_currency_out)
        pz(keep=gvkey year c_pz c_pz_cal n_age_diff pz_cur_mismatch ncurbad);
  by gvkey year;
run;
/* Sample-specific historical state and common 1993 EDF are merged to the
   outcome and beginning-of-year controls. HEDF93 is fixed by GVKEY. */
proc sql;
  create table panelkeycheck as
  select 'CONTROLS' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from controls group by gvkey,year having count(*)>1)
  union all
  select 'STATE' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from state group by gvkey,year having count(*)>1)
  union all
  select 'INSTOWN' as source length=16,count(*) as duplicate_keys from
    (select gvkey,year from instown group by gvkey,year having count(*)>1)
  union all
  select 'EDF93' as source length=16,count(*) as duplicate_keys from
    (select gvkey from edf93 group by gvkey having count(*)>1)
  union all
  select 'STATEFIRM' as source length=16,count(*) as duplicate_keys from
    (select gvkey from statefirm group by gvkey having count(*)>1);
quit;
data _null_;
  set panelkeycheck;
  if duplicate_keys>0 then do;
    putlog 'ERROR: Nonunique key before rawpanel join: ' source= duplicate_keys=;
    abort cancel;
  end;
run;
proc sql;
  create table rawpanel as
  select r.gvkey,r.year,r.c_accr,r.c_skew,r.c_skew_lit,
         r.c_pz,r.c_pz_cal,r.n_age_diff,r.pz_cur_mismatch,r.ncurbad,
         r.n_singleq_currency_out,r.n_literal_ytd_currency_out,
         c.sich,c.sic2,c.lnmve,c.lev,c.btm,c.growth,c.litig,
         s.del,e.edf as edf93,e.hedf93,i.instown,
         i.instq_gt1_n,i.instq_max,i.instq_n,i.inst_fdate_diff_n,
         i.instq_raw_gt1_n,i.instq_adj_gt1_n,
         i.instq_raw_gt1_adj_le1_n,i.instq_raw_le1_adj_gt1_n,
         c.curcd_t,c.curcd_p,c.currency_ok,c.ctrl_numeric,
         sf.nyears as state_nyears,sf.stable_state
  from measures as r
  left join controls as c on r.gvkey=c.gvkey and r.year=c.year
  left join state as s on r.gvkey=s.gvkey and r.year=s.year
  left join edf93 as e on r.gvkey=e.gvkey
  left join instown as i on r.gvkey=i.gvkey and r.year=i.year
  left join statefirm as sf on r.gvkey=sf.gvkey
  where r.year between 1988 and 1996 and r.year ne 1992;
quit;
data candid;
  set rawpanel;
  if nmiss(c_accr,c_skew,c_pz,del,hedf93,
           lnmve,lev,btm,growth,litig,instown,sic2)=0;
  post=(year>=1993);
run;
proc sql;
  create table firmbalance as
  select gvkey,max(year<=1991) as haspre,max(year>=1993) as haspost
  from candid group by gvkey;
  create table final0 as
  select c.* from candid as c inner join firmbalance as f on c.gvkey=f.gvkey
  where f.haspre=1 and f.haspost=1;
quit;

/* Sample-count counterfactual changes only the PZ schedule age axis. The
   calendar-age branch uses the same fiscal-year-distinct investment records. */
data candid_cal;
  set rawpanel;
  if nmiss(c_accr,c_skew,c_pz_cal,del,hedf93,
           lnmve,lev,btm,growth,litig,instown,sic2)=0;
  post=(year>=1993);
run;
proc sql;
  create table firmbalance_cal as
  select gvkey,max(year<=1991) as haspre,max(year>=1993) as haspost
  from candid_cal group by gvkey;
  create table final_cal as
  select c.* from candid_cal as c inner join firmbalance_cal as f
    on c.gvkey=f.gvkey where f.haspre=1 and f.haspost=1;
  create table pz_final_fy_counts as
  select year,count(*) as n_fiscal_age from final0 group by year order by year;
  create table pz_final_cal_counts as
  select year,count(*) as n_calendar_age from final_cal group by year order by year;
quit;

/* Supporting literal-OANCFY diagnostic on the common set where the primary
   single-quarter flow and literal YTD measure are both constructible. */
data candid_lit;
  set rawpanel;
  if nmiss(c_accr,c_skew,c_skew_lit,c_pz,del,hedf93,
           lnmve,lev,btm,growth,litig,instown,sic2)=0;
  post=(year>=1993);
run;
proc sql;
  create table firmbalance_lit as
  select gvkey,max(year<=1991) as haspre,max(year>=1993) as haspost
  from candid_lit group by gvkey;
  create table final_lit as
  select c.* from candid_lit as c inner join firmbalance_lit as f
    on c.gvkey=f.gvkey where f.haspre=1 and f.haspost=1;
quit;
proc univariate data=final_lit noprint;
  var c_accr c_skew c_skew_lit c_pz edf93 lnmve lev btm growth instown;
  output out=cuts_lit pctlpts=1 99
    pctlpre=accl_ skewc_ skewl_ pzl_ edfl_ lnmvl_ levl_ btml_ growl_ instl_
    pctlname=p1 p99;
run;
data win_lit;
  if _n_=1 then set cuts_lit;
  set final_lit;
  if c_accr<accl_p1 then c_accr=accl_p1; else if c_accr>accl_p99 then c_accr=accl_p99;
  if c_skew<skewc_p1 then c_skew=skewc_p1; else if c_skew>skewc_p99 then c_skew=skewc_p99;
  if c_skew_lit<skewl_p1 then c_skew_lit=skewl_p1;
  else if c_skew_lit>skewl_p99 then c_skew_lit=skewl_p99;
  if c_pz<pzl_p1 then c_pz=pzl_p1; else if c_pz>pzl_p99 then c_pz=pzl_p99;
  if edf93<edfl_p1 then edf93=edfl_p1; else if edf93>edfl_p99 then edf93=edfl_p99;
  if lnmve<lnmvl_p1 then lnmve=lnmvl_p1; else if lnmve>lnmvl_p99 then lnmve=lnmvl_p99;
  if lev<levl_p1 then lev=levl_p1; else if lev>levl_p99 then lev=levl_p99;
  if btm<btml_p1 then btm=btml_p1; else if btm>btml_p99 then btm=btml_p99;
  if growth<growl_p1 then growth=growl_p1; else if growth>growl_p99 then growth=growl_p99;
  if instown<instl_p1 then instown=instl_p1; else if instown>instl_p99 then instown=instl_p99;
  drop accl_p1 accl_p99 skewc_p1 skewc_p99 skewl_p1 skewl_p99
       pzl_p1 pzl_p99 edfl_p1 edfl_p99 lnmvl_p1 lnmvl_p99
       levl_p1 levl_p99 btml_p1 btml_p99 growl_p1 growl_p99 instl_p1 instl_p99;
run;
proc sort data=win_lit; by year; run;
proc rank data=win_lit out=rank_lit groups=10 ties=mean;
  by year;
  var c_accr c_skew c_skew_lit c_pz;
  ranks crank_accr crank_skew_common crank_skew_literal crank_pz;
run;
data reg_lit;
  set rank_lit;
  crank_all_common=(crank_accr+crank_skew_common+crank_pz)/3;
  crank_all_literal=(crank_accr+crank_skew_literal+crank_pz)/3;
  label crank_skew_common='C_SKEW from single-quarter OANCF'
        crank_skew_literal='C_SKEW from literal OANCFY'
        crank_all_common='Composite using single-quarter OANCF'
        crank_all_literal='Composite using literal OANCFY';
  keep gvkey year sic2 del hedf93 post crank_all_common crank_all_literal
       crank_skew_common crank_skew_literal lnmve lev btm growth litig instown;
run;

/* Winsorize continuous measures and RHS variables at 1% and 99% in the final
   common sample, then rank each dimension by year with mean ties. */
proc univariate data=final0 noprint;
  var c_accr c_skew c_pz edf93 lnmve lev btm growth instown;
  output out=cuts pctlpts=1 99 pctlpre=acc_ skew_ pz_ edf_ lnm_ lev_ btm_ gro_ inst_
         pctlname=p1 p99;
run;
data win0;
  if _n_=1 then set cuts;
  set final0;
  if c_accr<acc_p1 then c_accr=acc_p1; else if c_accr>acc_p99 then c_accr=acc_p99;
  if c_skew<skew_p1 then c_skew=skew_p1; else if c_skew>skew_p99 then c_skew=skew_p99;
  if c_pz<pz_p1 then c_pz=pz_p1; else if c_pz>pz_p99 then c_pz=pz_p99;
  if edf93<edf_p1 then edf93=edf_p1; else if edf93>edf_p99 then edf93=edf_p99;
  if lnmve<lnm_p1 then lnmve=lnm_p1; else if lnmve>lnm_p99 then lnmve=lnm_p99;
  if lev<lev_p1 then lev=lev_p1; else if lev>lev_p99 then lev=lev_p99;
  if btm<btm_p1 then btm=btm_p1; else if btm>btm_p99 then btm=btm_p99;
  if growth<gro_p1 then growth=gro_p1; else if growth>gro_p99 then growth=gro_p99;
  if instown<inst_p1 then instown=inst_p1; else if instown>inst_p99 then instown=inst_p99;
  drop acc_p1 acc_p99 skew_p1 skew_p99 pz_p1 pz_p99 edf_p1 edf_p99
       lnm_p1 lnm_p99 lev_p1 lev_p99 btm_p1 btm_p99 gro_p1 gro_p99
       inst_p1 inst_p99;
run;
proc sort data=win0; by year; run;
proc rank data=win0 out=ranked groups=10 ties=mean;
  by year;
  var c_accr c_skew c_pz;
  ranks crank_accr crank_skew crank_pz;
run;
data reg;
  set ranked;
  if nmiss(crank_accr,crank_skew,crank_pz)=0;
  crank_all=(crank_accr+crank_skew+crank_pz)/3;
  label crank_all='Composite conservatism rank'
        crank_accr='Negative non-operating accrual rank'
        crank_skew='Relative earnings-cash-flow skewness rank'
        crank_pz='Unrecorded reserves rank'
        del='Delaware incorporation' hedf93='1993 estimated default frequency'
        post='Post-ruling period' lnmve='Log beginning-year market value of equity'
        lev='Beginning-year liabilities to assets' btm='Beginning-year book-to-market'
        growth='Annual asset growth' litig='High litigation-risk industry'
        instown='Four-quarter prior-year institutional ownership'
        sic2='Two-digit historical SIC' year='Observation year';
  keep gvkey year sic2 del hedf93 post c_accr c_skew c_pz crank_all crank_accr crank_skew crank_pz
       lnmve lev btm growth litig instown instq_gt1_n instq_max instq_n inst_fdate_diff_n
       instq_raw_gt1_n instq_adj_gt1_n instq_raw_gt1_adj_le1_n instq_raw_le1_adj_gt1_n
       curcd_t curcd_p currency_ok ctrl_numeric stable_state state_nyears
       pz_cur_mismatch ncurbad n_singleq_currency_out n_literal_ytd_currency_out;
run;

proc sql;
  create table ownfitq as
  select r.gvkey,r.year,o.rdate,o.instq_raw,o.instq_adj,o.instq,o.completeq,
         o.n_fdate_diff,o.n_bad_cusips
  from reg as r inner join ownq0 as o
    on r.gvkey=o.gvkey and year(o.rdate)=r.year-1;
  create table ownfitcheck as
  select count(*) as quarter_inputs,count(distinct gvkey) as firms,
         sum(instq_raw>1) as raw_gt1,sum(instq_adj>1) as adjusted_gt1,
         sum(instq_raw>1 and instq_adj<=1) as raw_gt1_adjusted_not_gt1,
         sum(instq_raw<=1 and instq_adj>1) as raw_not_gt1_adjusted_gt1,
         sum(n_fdate_diff>0) as quarter_inputs_with_fdate_change,
         sum(n_fdate_diff) as pos_groups_fdate_diff,
         sum(n_bad_cusips>0) as model_q_prefix_candidate
  from ownfitq;
quit;

/* Aggregate native diagnostics only; issuer-level working data stay private. */
title 'Aggregate source and construction diagnostics';
proc sql;
  create table yearcounts as
  select year,count(*) as n_all,
         sum(not missing(c_accr) and not missing(c_skew) and not missing(c_pz)) as n_measures,
         sum(not missing(c_skew_lit)) as n_literal_skew,
         sum(not missing(c_pz_cal)) as n_calendar_age_pz,
         sum(n_age_diff>0) as n_rd_age_links_changed,
         sum(pz_cur_mismatch=1) as pz_ccy_tl_mismatch,
         sum(ncurbad>0) as n_pz_rd_currency_mismatch,
         sum(n_singleq_currency_out>0) as n_skew_currency_mismatch_windows,
         sum(n_literal_ytd_currency_out>0) as n_lit_ccy_windows,
         sum(not missing(del)) as n_state,
         sum(not missing(hedf93)) as n_edf,
         sum(not missing(instown)) as n_instown,
         sum(not missing(lnmve) and not missing(lev) and not missing(btm)
             and not missing(growth) and not missing(litig) and not missing(sic2)) as n_controls,
         sum(nmiss(c_accr,c_skew,c_pz,del,hedf93,instown,sic2)=0 and ctrl_numeric=1)
             as n_pre_currency,
         sum(nmiss(c_accr,c_skew,c_pz,del,hedf93,instown,sic2)=0 and ctrl_numeric=1
             and currency_ok=0) as n_currency_excluded,
         sum(nmiss(c_accr,c_skew,c_pz,del,hedf93,instown,sic2)=0 and ctrl_numeric=1
             and currency_ok=0 and curcd_t ne curcd_p) as n_currency_switch_excluded,
         sum(not missing(c_accr) and not missing(c_skew_lit) and not missing(c_pz)
             and not missing(del) and not missing(hedf93) and not missing(instown)
             and not missing(lnmve) and not missing(lev) and not missing(btm)
             and not missing(growth) and not missing(litig) and not missing(sic2))
             as n_before_balance_literal,
         sum(not missing(c_accr) and not missing(c_skew) and not missing(c_pz)
             and not missing(del) and not missing(hedf93)
             and not missing(instown) and not missing(lnmve) and not missing(lev)
             and not missing(btm) and not missing(growth) and not missing(litig)
             and not missing(sic2)) as n_before_balance,
         sum(not missing(c_accr) and not missing(c_skew) and not missing(c_pz_cal)
             and not missing(del) and not missing(hedf93)
             and not missing(instown) and not missing(lnmve) and not missing(lev)
             and not missing(btm) and not missing(growth) and not missing(litig)
             and not missing(sic2)) as n_before_balance_cal
  from rawpanel group by year order by year;
  create table outputcounts as
  select year,count(*) as n_fitted,count(distinct gvkey) as firms
  from reg group by year order by year;
  create table curcounts_raw as
  select year,curcd,count(*) as n
  from anraw where year between 1987 and 1996 group by year,curcd order by year,curcd;
  create table curcounts_selected as
  select year,curcd,count(*) as n
  from anall where year between 1987 and 1996 group by year,curcd order by year,curcd;
  create table annualpop as
  select 'raw_standard_rows' as stage length=32,count(*) as n
  from anraw where year between 1988 and 1996 and year ne 1992
  union all
  select 'latest_calendar_rows' as stage length=32,count(*) as n
  from anall where year between 1988 and 1996 and year ne 1992;
  create table annualgroups as
  select gvkey,year,count(*) as n
  from anraw where year between 1988 and 1996 and year ne 1992
  group by gvkey,year;
  create table annualdup as
  select count(*) as unique_calendar_keys,
         sum(n>1) as multi_record_keys,sum(n-1) as duplicate_excess_rows
  from annualgroups;
  select sum(n_all) as rawpanel_rows_all_target_years from yearcounts;
  create table curpairs as
  select year,count(*) as firm_year_pairs,
         sum(not missing(curcd_t) and not missing(curcd_p)) as both_currency_observed,
         sum(not missing(curcd_t) and not missing(curcd_p) and curcd_t ne curcd_p) as switches,
         sum(currency_ok=1) as usd_pairs
  from controls group by year order by year;
  create table s34datecheck as
  select count(*) as positive_cusip_position_rows,
         sum(fdate ne rdate) as fdate_diff_position_rows,
         sum(fdate=rdate) as fdate_equal_position_rows
  from s34pos;
  create table s34mappedcheck as
  select count(*) as mapped_manager_cusip_groups,
         sum(fdate ne rdate) as mapped_fdate_diff_groups,
         sum(missing(cfac_f)) as missing_fdate_factors,
         sum(missing(cfac_r)) as missing_rdate_factors,
         sum(not missing(cfac_f_date) and cfac_f_date ne fdate) as fdate_factor_asof_dates,
         sum(not missing(cfac_r_date) and cfac_r_date ne rdate) as rdate_factor_asof_dates,
         sum(not missing(cfac_f) and not missing(cfac_r) and cfac_f ne cfac_r) as factor_differences
  from ownlinkc;
  create table badpos0 as
  select distinct p.mgrno,p.rdate,p.fdate,p.cusip8,p.nlines,p.sharesheld
  from ownpos as p inner join badkey as k
    on p.rdate=k.rdate and p.cusip8=k.cusip8;
  create table s34unmappedcheck as
  select count(*) as unresolved_position_groups,
         sum(nlines) as unresolved_position_lines,
         sum(sharesheld) as unresolved_position_shares
  from badpos0;
  create table badprefixcount as
  select count(distinct gvkey) as candidate_gvkeys,
         count(*) as candidate_gvkey_cusip_quarters
  from badprefix0;
  create table skcur_summary as
  select count(*) as gvkey_year_windows,
         sum(n_singleq_currency_out) as singlequarter_currency_out_pairs,
         sum(n_literal_ytd_currency_out) as literal_ytd_currency_out_pairs,
         sum(n_singleq_same>=5) as w5_singleq,
         sum(n_literal_ytd_same>=5) as w5_ytd,
         sum(n_singleq_currency_out>0) as w_singleq_ccy_mismatch,
         sum(n_literal_ytd_currency_out>0) as w_ytd_ccy_mismatch
  from skcurcounts;
  create table pzcursummary as
  select count(*) as gvkey_calendar_years,
         sum(pz_cur_mismatch=1) as target_lag_currency_mismatches,
         sum(ncurbad>0) as rd_history_currency_mismatches,
         sum(not missing(c_pz)) as valid_fiscal_age_pz,
         sum(not missing(c_pz_cal)) as valid_calendar_age_pz
  from pz;
  select sum(stable_state=1) as state_consistent_firms,
         sum(nyears>=2 and mindel ne maxdel) as switch_firms,
         sum(nyears=1) as one_observed_state_year_firms,
         count(*) as firms_with_observed_state
  from statefirm;
  select count(*) as fitted_rows,count(distinct gvkey) as fitted_firms,
         min(year) as first_year,max(year) as last_year,
         sum(post=0) as pre_rows,sum(post=1) as post_rows
  from reg;
  select count(*) as fitted_rows,sum(currency_ok=1) as usd_currency_pairs,
         sum(curcd_t ne curcd_p) as currency_switches,
         sum(instq_gt1_n>0) as fitrows_qgt1,
         sum(instq_gt1_n) as quarter_ratio_gt1_count,
         sum(instown>1) as annual_mean_ownership_gt1,
         sum(stable_state=1) as stable_state_rows,
         sum(stable_state ne 1) as rows_not_stable_or_unobserved
  from reg;
  select count(*) as pz_rows,sum(not missing(c_pz)) as fiscal_age_valid,
         sum(not missing(c_pz_cal)) as calendar_age_valid,
         sum(not missing(c_pz) and not missing(c_pz_cal)
             and abs(c_pz-c_pz_cal)>1e-12) as pz_values_different,
         sum(n_age_diff>0) as rows_with_any_age_difference
  from pz;
  select sum(edf=0) as zero_edf,sum(edf=1) as unit_edf,
         min(edf) as min_edf,max(edf) as max_edf,
         min(hedf93) as min_hedf,max(hedf93) as max_hedf
  from edf93 where converged=1;
  select count(*) as pz_negative_noa from pz where noa<0;
  select count(*) as pz_zero_noa from pz where noa=0;
  select count(*) as incomplete_rd_windows from pz0
    where not missing(rdstock) and (nhist ne nexpect or ncurbad>0);
quit;
proc print data=yearcounts noobs; run;
proc print data=outputcounts noobs; run;
proc print data=measurekeycheck noobs; run;
proc print data=panelkeycheck noobs; run;
proc print data=pz_final_fy_counts noobs; run;
proc print data=pz_final_cal_counts noobs; run;
proc print data=annualpop noobs; run;
proc print data=annualdup noobs; run;
proc print data=curcounts_raw noobs; run;
proc print data=curcounts_selected noobs; run;
proc print data=curpairs noobs; run;
proc print data=ownqcheck noobs; run;
proc print data=ownfitcheck noobs; run;
proc print data=s34datecheck noobs; run;
proc print data=s34mappedcheck noobs; run;
proc print data=s34unmappedcheck noobs; run;
proc print data=badprefixcount noobs; run;
proc print data=s34shrcheck noobs; run;
proc print data=ownqyears noobs; run;
proc print data=edfsummary noobs; run;
proc print data=edfthr noobs; run;
proc print data=edfcut noobs; run;
proc print data=skcur_summary noobs; run;
proc print data=pzcursummary noobs; run;
proc means data=reg n mean std min p25 median p75 max;
  var crank_all crank_accr crank_skew crank_pz del hedf93 lnmve lev btm growth litig instown;
run;
proc means data=ownq0 n mean p1 p50 p99 max;
  var instq_raw instq_adj instq shares_raw shares_adj sharesout_raw sharesout_adj
      npositions n_cusips nsec nsec_with_shareout nsec_with_factor;
run;
proc means data=pcheck n mean p25 median p75;
  class curcd_p;
  var price_ratio;
run;
proc means data=rdstock n mean min max;
  var nhist nexpect ncurbad nmissx nhist_cal nexpect_cal ncurbad_cal n_age_diff;
run;

proc export data=reg outfile='data/reg.dta' dbms=stata replace;
run;
proc export data=reg_lit outfile='data/reg_lit.dta' dbms=stata replace;
run;
libname outdata 'data';
data outdata.reg;
  set reg;
run;
data outdata.reg_lit;
  set reg_lit;
run;
libname outdata clear;
title;
