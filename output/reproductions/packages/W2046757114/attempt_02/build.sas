options compress=yes msglevel=n;

%let sroot=%sysget(ACCTREPL_SAS_ROOT);
%let in1=%sysget(ACCTREPL_INPUT_1);
%let in2=%sysget(ACCTREPL_INPUT_2);
%let in3=%sysget(ACCTREPL_INPUT_3);
%let in4=%sysget(ACCTREPL_INPUT_4);

data _null_;
  if missing(strip(symget('sroot'))) or
     fileexist(strip(symget('in1')))=0 or
     fileexist(strip(symget('in2')))=0 or
     fileexist(strip(symget('in3')))=0 or
     fileexist(strip(symget('in4')))=0 then do;
    put 'ERROR: A required assigned input binding is unavailable.';
    abort cancel;
  end;
run;

libname comp "&sroot./comp/d_na" access=readonly;
libname stk "&sroot./crsp/a_stock" access=readonly;
libname idx "&sroot./crsp/a_indexes" access=readonly;
libname ccm "&sroot./crsp/a_ccm" access=readonly;
libname ord "data/rd";
libname osg "data/sga";
libname opr "data/production";
libname oag "data/aggregate";
libname opc "data/production_common";

data work.funda0(compress=yes);
  set comp.funda
    (keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd sich at sale
          cogs xrd xsga ib ni re wcap oancf dp prcc_f csho pstk dltt dlc invt
          invch ceq
     where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
            and fyear >= 1986 and fyear <= 2003));
  if missing(gvkey) or missing(fyear) or missing(datadate) then delete;
run;

proc sort data=work.funda0;
  by gvkey fyear;
run;

proc sql;
  create table work.funda_dups as
  select gvkey, fyear, count(*) as rows_per_key
  from work.funda0
  group by gvkey, fyear
  having count(*) > 1;

  create table work.funda as
  select a.*
  from work.funda0 as a
  inner join
    (select gvkey, fyear
     from work.funda0
     group by gvkey, fyear
     having count(*)=1) as u
  on a.gvkey=u.gvkey and a.fyear=u.fyear;

  select count(*) as screened_funda_rows from work.funda0;
  select count(*) as duplicate_firm_year_keys from work.funda_dups;
  select count(*) as unique_firm_year_rows from work.funda;
quit;

proc sql;
  create table work.t as
  select gvkey, fyear, datadate as datadate_t, curcd as curcd_t,
         sich as sich_t, at as at_t, sale as sale_t, cogs as cogs_t,
         xrd as xrd_t, xsga as xsga_t, ib as ib_t, ni as ni_t, re as re_t,
         wcap as wcap_t, oancf as oancf_t, dp as dp_t, prcc_f as prcc_f_t,
         csho as csho_t, pstk as pstk_t, dltt as dltt_t, dlc as dlc_t,
         invt as invt_t, invch as invch_t, ceq as ceq_t
  from work.funda
  where fyear between 1988 and 2003;

  create table work.l1 as
  select gvkey, fyear+1 as fyear, datadate as datadate_l1,
         curcd as curcd_l1, at as at_l1, sale as sale_l1, xrd as xrd_l1,
         ni as ni_l1, re as re_l1, wcap as wcap_l1, invt as invt_l1
  from work.funda
  where fyear between 1987 and 2002;

  create table work.l2 as
  select gvkey, fyear+2 as fyear, datadate as datadate_l2,
         curcd as curcd_l2, at as at_l2, sale as sale_l2
  from work.funda
  where fyear between 1986 and 2001;
quit;

proc sort data=work.t;  by gvkey fyear; run;
proc sort data=work.l1; by gvkey fyear; run;
proc sort data=work.l2; by gvkey fyear; run;

data work.panel(compress=yes);
  merge work.t(in=target) work.l1 work.l2;
  by gvkey fyear;
  if target;
  match_l1=0;
  match_l2=0;
  if not missing(datadate_t) and not missing(datadate_l1) and
     not missing(curcd_t) and curcd_t=curcd_l1 and
     month(datadate_t)=month(datadate_l1) and
     intck('month',datadate_l1,datadate_t)=12 then match_l1=1;
  if match_l1 and not missing(datadate_l2) and not missing(curcd_l2) and
     curcd_t=curcd_l2 and month(datadate_t)=month(datadate_l2) and
     intck('month',datadate_l2,datadate_t)=24 then match_l2=1;
  sic2=.;
  industry_ok=0;
  if not missing(sich_t) and sich_t>=100 and sich_t<=9999 then do;
    sic2=int(sich_t/100);
    if not ((sich_t>=4400 and sich_t<=5000) or
            (sich_t>=6000 and sich_t<=7000)) then industry_ok=1;
  end;
  if not missing(prcc_f_t) and not missing(csho_t) and
     prcc_f_t>0 and csho_t>0 then mcap_comp=prcc_f_t*csho_t;
  else mcap_comp=.;
run;

title 'Compustat annual support and screen totals';
proc sql;
  select count(*) as rows_1988_2003,
         sum(match_l1=1) as fiscal_month_currency_lag1,
         sum(match_l2=1) as fiscal_month_currency_lag2,
         sum(missing(sich_t)) as missing_historical_sich,
         sum(industry_ok=1) as eligible_industry_rows,
         sum(industry_ok=0) as excluded_or_missing_sich
  from work.panel;
  select fyear, count(*) as rows, sum(match_l1=1) as lag1_match,
         sum(match_l2=1) as lag2_match, sum(missing(sich_t)) as missing_sich
  from work.panel
  group by fyear
  order by fyear;
quit;

data work.perf0(compress=yes);
  set work.panel;
  if fyear < 1988 or fyear > 2003 then delete;
  if match_l1 ne 1 or industry_ok ne 1 or at_l1<=0 then delete;
  roa=.;
  cfo=.;
  if not missing(ib_t) then roa=ib_t/at_l1;
  if not missing(oancf_t) then cfo=oancf_t/at_l1;
run;

proc summary data=work.perf0 nway;
  class fyear sic2;
  var roa cfo;
  output out=work.perfmed(drop=_type_ _freq_)
    median(roa)=medroa median(cfo)=medcfo
    n(roa)=nroa n(cfo)=ncfo;
run;

proc sort data=work.perf0;   by fyear sic2; run;
proc sort data=work.perfmed; by fyear sic2; run;

data work.perf(compress=yes);
  merge work.perf0(in=source) work.perfmed;
  by fyear sic2;
  if source;
  adjroa=.;
  adjcfo=.;
  if not missing(roa) and not missing(medroa) then adjroa=roa-medroa;
  if not missing(cfo) and not missing(medcfo) then adjcfo=cfo-medcfo;
run;

data work.msf0(compress=yes);
  set stk.msf(keep=permno date ret prc shrout
    where=(date>='01JAN1987'd and date<='31DEC2003'd));
  mkey=year(date)*12+month(date);
  if not missing(prc) and not missing(shrout) and shrout>0 then
    mcap_crsp=abs(prc)*shrout/1000;
  else mcap_crsp=.;
run;

proc sql;
  create table work.msf_dups as
  select permno, mkey, count(*) as rows_per_key
  from work.msf0
  group by permno, mkey
  having count(*) > 1;

  create table work.msf_unique as
  select a.*
  from work.msf0 as a
  inner join
    (select permno, mkey
     from work.msf0
     group by permno, mkey
     having count(*)=1) as u
  on a.permno=u.permno and a.mkey=u.mkey;
  select count(*) as msf_rows, count(distinct mkey) as observed_calendar_months,
         sum(missing(ret)) as missing_returns, sum(ret < -1) as below_minus_one_returns
  from work.msf0;
  select count(*) as ambiguous_permno_month_keys from work.msf_dups;
quit;

proc sql;
  create table work.ccm0(compress=yes) as
  select gvkey, linkprim, linktype, lpermno, linkdt, linkenddt
  from ccm.ccmxpf_linktable
  where linktype in ('LC','LU') and linkprim in ('P','C')
    and not missing(gvkey) and not missing(lpermno) and not missing(linkdt)
    and linkdt<='31DEC2003'd
    and (missing(linkenddt) or linkenddt>='01JAN1987'd);
quit;

data work.ccm0;
  set work.ccm0;
  if missing(linkenddt) then linkenddt='31DEC9999'd;
run;

proc sql;
  create table work.ann_link0 as
  select distinct a.gvkey, a.fyear, a.datadate_t, a.mcap_comp,
         c.lpermno as permno
  from work.panel as a
  inner join work.ccm0 as c
    on a.gvkey=c.gvkey and a.datadate_t between c.linkdt and c.linkenddt
  where a.fyear between 1988 and 2003;

  create table work.ann_link_count as
  select gvkey, fyear, count(distinct permno) as nperm
  from work.ann_link0
  group by gvkey, fyear;

  create table work.ann_link as
  select distinct a.*
  from work.ann_link0 as a
  inner join work.ann_link_count as n
    on a.gvkey=n.gvkey and a.fyear=n.fyear
  where n.nperm=1;

  create table work.mktcheck as
  select distinct a.gvkey, a.fyear, a.mcap_comp, m.mcap_crsp,
         (m.mcap_crsp/a.mcap_comp)-1 as rel_diff
  from work.ann_link as a
  inner join work.msf_unique as m
    on a.permno=m.permno and
       year(a.datadate_t)=year(m.date) and month(a.datadate_t)=month(m.date)
  where a.mcap_comp>0 and m.mcap_crsp>0 and not missing(m.ret) and m.ret>=-1;

  select count(*) as dated_market_value_pairs,
         count(distinct gvkey) as linked_firms
  from work.mktcheck;
quit;

title 'Calendar-month aligned market-value differences; diagnostic only';
proc means data=work.mktcheck n mean median p25 p75;
  var rel_diff;
run;

data work.msix0(compress=yes);
  set idx.msix(keep=caldt decret1-decret10
    where=(caldt>='01JAN1987'd and caldt<='31DEC2003'd));
  mkey=year(caldt)*12+month(caldt);
run;

proc sql;
  select count(*) as msix_rows, count(distinct mkey) as msix_calendar_months,
         sum(nmiss(decret1,decret2,decret3,decret4,decret5,decret6,
                   decret7,decret8,decret9,decret10)=0) as all_deciles_present
  from work.msix0;
quit;

proc sort data=work.msf_unique;
  by permno mkey date;
run;

data work.msf_lagcap(compress=yes);
  set work.msf_unique;
  by permno mkey;
  retain previous_cap previous_mkey;
  if first.permno then do;
    previous_cap=.;
    previous_mkey=.;
  end;
  lag_mcap=.;
  if not missing(previous_mkey) and previous_mkey=mkey-1 then lag_mcap=previous_cap;
  if not missing(prc) and not missing(shrout) and shrout>0 then
    current_cap=abs(prc)*shrout/1000;
  else current_cap=.;
  previous_cap=current_cap;
  previous_mkey=mkey;
  if missing(ret) or ret < -1 or missing(lag_mcap) or lag_mcap<=0 then delete;
run;

proc sort data=work.msf_lagcap;
  by mkey;
run;

proc rank data=work.msf_lagcap out=work.size_rank groups=10 ties=mean;
  by mkey;
  var lag_mcap;
  ranks size_group;
run;

data work.size_rank(compress=yes);
  set work.size_rank;
  size_decile=size_group+1;
  keep permno mkey size_decile;
run;

proc sql;
  select count(*) as lagged_size_security_months,
         count(distinct mkey) as ranked_calendar_months,
         min(size_decile) as smallest_decile,
         max(size_decile) as largest_decile
  from work.size_rank;
quit;

proc sql;
  create table work.linkret0(compress=yes) as
  select distinct c.gvkey, m.permno, m.mkey, m.ret
  from work.ccm0 as c
  inner join work.msf_unique as m
    on c.lpermno=m.permno and m.date between c.linkdt and c.linkenddt
  where not missing(m.ret) and m.ret>=-1;

  create table work.linkcount as
  select gvkey, mkey, count(distinct permno) as nperm
  from work.linkret0
  group by gvkey, mkey;

  create table work.firmmonth(compress=yes) as
  select distinct l.gvkey, l.permno, l.mkey, l.ret, r.size_decile
  from work.linkret0 as l
  inner join work.linkcount as n
    on l.gvkey=n.gvkey and l.mkey=n.mkey
  inner join work.size_rank as r
    on l.permno=r.permno and l.mkey=r.mkey
  where n.nperm=1;

  select count(*) as linked_gvkey_months,
         sum(nperm>1) as ambiguous_gvkey_months
  from work.linkcount;
  select count(*) as unique_linked_ranked_months,
         count(distinct gvkey) as linked_firms
  from work.firmmonth;
quit;

data work.target_return(compress=yes);
  set work.panel;
  if fyear<1988 or fyear>2002 or industry_ok ne 1 then delete;
  start_m=year(datadate_t)*12+month(datadate_t)-11;
  end_m=year(datadate_t)*12+month(datadate_t);
  keep gvkey fyear start_m end_m;
run;

proc sql;
  create table work.return_months(compress=yes) as
  select a.gvkey, a.fyear, a.start_m, a.end_m, x.mkey,
         f.permno, f.ret, f.size_decile,
         x.decret1, x.decret2, x.decret3, x.decret4, x.decret5,
         x.decret6, x.decret7, x.decret8, x.decret9, x.decret10
  from work.target_return as a
  inner join work.msix0 as x
    on x.mkey between a.start_m and a.end_m
  left join work.firmmonth as f
    on a.gvkey=f.gvkey and x.mkey=f.mkey;
quit;

proc sort data=work.return_months;
  by gvkey fyear mkey;
run;

data work.returns(compress=yes);
  set work.return_months;
  by gvkey fyear mkey;
  array dec[10] decret1-decret10;
  retain rawprod monthprod annualprod nraw nmonth nannual fixed_dec;
  if first.fyear then do;
    rawprod=1;
    monthprod=1;
    annualprod=1;
    nraw=0;
    nmonth=0;
    nannual=0;
    fixed_dec=.;
  end;
  if mkey=start_m then fixed_dec=size_decile;
  if not missing(ret) and ret>=-1 then do;
    rawprod=rawprod*(1+ret);
    nraw=nraw+1;
  end;
  if not missing(size_decile) and size_decile>=1 and size_decile<=10 then do;
    if not missing(dec[size_decile]) then do;
      monthprod=monthprod*(1+dec[size_decile]);
      nmonth=nmonth+1;
    end;
  end;
  if not missing(fixed_dec) and fixed_dec>=1 and fixed_dec<=10 then do;
    if not missing(dec[fixed_dec]) then do;
      annualprod=annualprod*(1+dec[fixed_dec]);
      nannual=nannual+1;
    end;
  end;
  if last.fyear then do;
    return_month=.;
    return_annual=.;
    if nraw=12 and nmonth=12 then return_month=rawprod-monthprod;
    if nraw=12 and nannual=12 then return_annual=rawprod-annualprod;
    output;
  end;
  keep gvkey fyear return_month return_annual nraw nmonth nannual fixed_dec;
run;

title 'Twelve-month firm and size-decile return support';
proc sql;
  select count(*) as target_firm_years,
         sum(nraw=12) as complete_firm_returns,
         sum(nmonth=12) as complete_monthly_decile_returns,
         sum(nannual=12) as complete_fixed_decile_returns,
         sum(not missing(return_month) and not missing(return_annual)) as common_complete_return_paths
  from work.returns;
  select fyear, count(*) as target_rows,
         sum(not missing(return_month)) as monthly_assignment_rows,
         sum(not missing(return_annual)) as annual_assignment_rows,
         sum(not missing(return_month) and not missing(return_annual)) as common_rows
  from work.returns
  group by fyear
  order by fyear;
quit;

data work.stage(compress=yes);
  set work.panel;
  if fyear<1988 or fyear>2002 or industry_ok ne 1 or match_l1 ne 1 then delete;
  if missing(at_t) or missing(at_l1) or at_t<=0 or at_l1<=0 then delete;
  inv_at=1/at_l1;
  logmv=.;
  tobinq=.;
  intfund=.;
  if not missing(mcap_comp) and mcap_comp>0 then logmv=log(mcap_comp);
  if not missing(mcap_comp) and nmiss(pstk_t,dltt_t,dlc_t)=0 and at_t>0 then
    tobinq=(mcap_comp+pstk_t+dltt_t+dlc_t)/at_t;
  if nmiss(ib_t,xrd_t,dp_t)=0 then intfund=(ib_t+xrd_t+dp_t)/at_l1;
  ds=.;
  ds_at=.;
  dsdd=.;
  dd=.;
  if not missing(sale_t) and not missing(sale_l1) then do;
    ds=sale_t-sale_l1;
    ds_at=ds/at_l1;
    dd=(sale_t<sale_l1);
    dsdd=ds_at*dd;
  end;
  ds_l1_at=.;
  if match_l2=1 and not missing(sale_l1) and not missing(sale_l2) then
    ds_l1_at=(sale_l1-sale_l2)/at_l1;
  rdy=.;
  sga_y=.;
  prod_y=.;
  prod_plus=.;
  prod_minus=.;
  prod_delta=.;
  if not missing(xrd_t) and not missing(xrd_l1) then rdy=xrd_t/at_l1;
  if not missing(xsga_t) then sga_y=xsga_t/at_l1;
  if not missing(cogs_t) and not missing(invch_t) then prod_y=(cogs_t+invch_t)/at_l1;
  if not missing(cogs_t) and not missing(invch_t) then prod_plus=(cogs_t+invch_t)/at_l1;
  if not missing(cogs_t) and not missing(invch_t) then prod_minus=(cogs_t-invch_t)/at_l1;
  if not missing(cogs_t) and not missing(invt_t) and not missing(invt_l1) then
    prod_delta=(cogs_t+(invt_t-invt_l1))/at_l1;
run;

data work.rd0(compress=yes);
  set work.stage;
  if missing(xrd_t) or xrd_t=0 then delete;
  if nmiss(rdy,inv_at,logmv,tobinq,intfund,xrd_l1)=0;
  rdlag=xrd_l1/at_l1;
  if missing(rdlag) then delete;
  keep gvkey fyear sic2 rdy inv_at logmv tobinq intfund rdlag;
run;

data work.sga0(compress=yes);
  set work.stage;
  if missing(xsga_t) or xsga_t=0 then delete;
  if nmiss(sga_y,inv_at,logmv,tobinq,intfund,ds_at,dsdd,dd)=0;
  keep gvkey fyear sic2 sga_y inv_at logmv tobinq intfund ds_at dsdd;
run;

data work.prod0(compress=yes);
  set work.stage;
  if missing(cogs_t) or cogs_t=0 or missing(invt_t) or invt_t=0 or
     missing(invch_t) then delete;
  if match_l2 ne 1 then delete;
  sale_at=sale_t/at_l1;
  if nmiss(prod_y,inv_at,logmv,tobinq,sale_at,ds_at,ds_l1_at)>0 then delete;
  keep gvkey fyear sic2 prod_y inv_at logmv tobinq sale_at ds_at ds_l1_at;
run;

data work.prodvar0(compress=yes);
  set work.stage;
  if missing(cogs_t) or cogs_t=0 or missing(invch_t) or
     missing(invt_t) or invt_t=0 or missing(invt_l1) or invt_l1=0 then delete;
  if match_l2 ne 1 then delete;
  if nmiss(prod_plus,prod_minus,prod_delta,inv_at,logmv,tobinq,
           sale_t,ds_at,ds_l1_at)=0;
  sale_at=sale_t/at_l1;
  if missing(sale_at) then delete;
  keep gvkey fyear sic2 prod_plus prod_minus prod_delta inv_at logmv
       tobinq sale_at ds_at ds_l1_at;
run;

title 'First-stage samples and INVCH sign reconciliation';
proc sql;
  select count(*) as rd_nonzero_complete_rows from work.rd0;
  select count(*) as sga_nonzero_complete_rows from work.sga0;
  select count(*) as prod_invch_rows from work.prod0;
  select count(*) as prod_common_rows from work.prodvar0;
  select sum(not missing(xsga_t) and xsga_t ne 0) as nonzero_sga_candidates,
         sum(not missing(xsga_t) and xsga_t ne 0 and missing(xrd_t)) as missing_xrd,
         sum(not missing(xsga_t) and xsga_t ne 0 and
             (missing(ib_t) or missing(dp_t))) as int_missing
  from work.stage;
  select count(*) as invch_inventory_pairs,
         sum((invt_t-invt_l1>0 and invch_t<0) or
             (invt_t-invt_l1<0 and invch_t>0)) as opposite_sign_pairs,
         sum(abs((invt_t-invt_l1)+invch_t)<=0.0001) as close_after_negation,
         sum(abs((invt_t-invt_l1)-invch_t)<=0.0001) as close_without_negation
  from work.stage
  where match_l1=1 and nmiss(invt_t,invt_l1,invch_t)=0
    and invt_t ne 0 and invt_l1 ne 0;
quit;

%macro cutone(data=,var=,prefix=,out=);
  proc univariate data=&data noprint;
    var &var;
    output out=&out
      pctlpts=1 99 pctlpre=&prefix pctlname=p1 p99;
  run;
%mend;

%cutone(data=work.rd0,var=rdy,prefix=rdy_,out=work.rd_c1);
%cutone(data=work.rd0,var=inv_at,prefix=inv_,out=work.rd_c2);
%cutone(data=work.rd0,var=logmv,prefix=logmv_,out=work.rd_c3);
%cutone(data=work.rd0,var=tobinq,prefix=q_,out=work.rd_c4);
%cutone(data=work.rd0,var=intfund,prefix=intfund_,out=work.rd_c5);
%cutone(data=work.rd0,var=rdlag,prefix=rdlag_,out=work.rd_c6);
data work.rd_cuts;
  merge work.rd_c1 work.rd_c2 work.rd_c3 work.rd_c4 work.rd_c5 work.rd_c6;
run;
data work.rd_w(compress=yes);
  if _n_=1 then set work.rd_cuts;
  set work.rd0;
  rdy=min(max(rdy,rdy_p1),rdy_p99);
  inv_at=min(max(inv_at,inv_p1),inv_p99);
  logmv=min(max(logmv,logmv_p1),logmv_p99);
  tobinq=min(max(tobinq,q_p1),q_p99);
  intfund=min(max(intfund,intfund_p1),intfund_p99);
  rdlag=min(max(rdlag,rdlag_p1),rdlag_p99);
  drop rdy_p1 rdy_p99 inv_p1 inv_p99 logmv_p1 logmv_p99 q_p1 q_p99
       intfund_p1 intfund_p99 rdlag_p1 rdlag_p99;
run;

%cutone(data=work.sga0,var=sga_y,prefix=sga_,out=work.sga_c1);
%cutone(data=work.sga0,var=inv_at,prefix=inv_,out=work.sga_c2);
%cutone(data=work.sga0,var=logmv,prefix=logmv_,out=work.sga_c3);
%cutone(data=work.sga0,var=tobinq,prefix=q_,out=work.sga_c4);
%cutone(data=work.sga0,var=intfund,prefix=intfund_,out=work.sga_c5);
%cutone(data=work.sga0,var=ds_at,prefix=ds_,out=work.sga_c6);
%cutone(data=work.sga0,var=dsdd,prefix=dsdd_,out=work.sga_c7);
data work.sga_cuts;
  merge work.sga_c1 work.sga_c2 work.sga_c3 work.sga_c4 work.sga_c5 work.sga_c6 work.sga_c7;
run;
data work.sga_w(compress=yes);
  if _n_=1 then set work.sga_cuts;
  set work.sga0;
  sga_y=min(max(sga_y,sga_p1),sga_p99);
  inv_at=min(max(inv_at,inv_p1),inv_p99);
  logmv=min(max(logmv,logmv_p1),logmv_p99);
  tobinq=min(max(tobinq,q_p1),q_p99);
  intfund=min(max(intfund,intfund_p1),intfund_p99);
  ds_at=min(max(ds_at,ds_p1),ds_p99);
  dsdd=min(max(dsdd,dsdd_p1),dsdd_p99);
  drop sga_p1 sga_p99 inv_p1 inv_p99 logmv_p1 logmv_p99 q_p1 q_p99
       intfund_p1 intfund_p99 ds_p1 ds_p99 dsdd_p1 dsdd_p99;
run;

%cutone(data=work.prod0,var=prod_y,prefix=prod_,out=work.prod_c1);
%cutone(data=work.prod0,var=inv_at,prefix=inv_,out=work.prod_c2);
%cutone(data=work.prod0,var=logmv,prefix=logmv_,out=work.prod_c3);
%cutone(data=work.prod0,var=tobinq,prefix=q_,out=work.prod_c4);
%cutone(data=work.prod0,var=sale_at,prefix=sale_,out=work.prod_c5);
%cutone(data=work.prod0,var=ds_at,prefix=ds_,out=work.prod_c6);
%cutone(data=work.prod0,var=ds_l1_at,prefix=ds_l1_,out=work.prod_c7);
data work.prod_cuts;
  merge work.prod_c1 work.prod_c2 work.prod_c3 work.prod_c4 work.prod_c5 work.prod_c6 work.prod_c7;
run;
data work.prod_w(compress=yes);
  if _n_=1 then set work.prod_cuts;
  set work.prod0;
  prod_y=min(max(prod_y,prod_p1),prod_p99);
  inv_at=min(max(inv_at,inv_p1),inv_p99);
  logmv=min(max(logmv,logmv_p1),logmv_p99);
  tobinq=min(max(tobinq,q_p1),q_p99);
  sale_at=min(max(sale_at,sale_p1),sale_p99);
  ds_at=min(max(ds_at,ds_p1),ds_p99);
  ds_l1_at=min(max(ds_l1_at,ds_l1_p1),ds_l1_p99);
  drop prod_p1 prod_p99 inv_p1 inv_p99 logmv_p1 logmv_p99 q_p1 q_p99
       sale_p1 sale_p99 ds_p1 ds_p99 ds_l1_p1 ds_l1_p99;
run;

%cutone(data=work.prodvar0,var=prod_plus,prefix=plus_,out=work.pv_c1);
%cutone(data=work.prodvar0,var=prod_minus,prefix=minus_,out=work.pv_c2);
%cutone(data=work.prodvar0,var=prod_delta,prefix=delta_,out=work.pv_c3);
%cutone(data=work.prodvar0,var=inv_at,prefix=inv_,out=work.pv_c4);
%cutone(data=work.prodvar0,var=logmv,prefix=logmv_,out=work.pv_c5);
%cutone(data=work.prodvar0,var=tobinq,prefix=q_,out=work.pv_c6);
%cutone(data=work.prodvar0,var=sale_at,prefix=sale_,out=work.pv_c7);
%cutone(data=work.prodvar0,var=ds_at,prefix=ds_,out=work.pv_c8);
%cutone(data=work.prodvar0,var=ds_l1_at,prefix=ds_l1_,out=work.pv_c9);
data work.pv_cuts;
  merge work.pv_c1 work.pv_c2 work.pv_c3 work.pv_c4 work.pv_c5
        work.pv_c6 work.pv_c7 work.pv_c8 work.pv_c9;
run;
data work.prodvar_w(compress=yes);
  if _n_=1 then set work.pv_cuts;
  set work.prodvar0;
  prod_plus=min(max(prod_plus,plus_p1),plus_p99);
  prod_minus=min(max(prod_minus,minus_p1),minus_p99);
  prod_delta=min(max(prod_delta,delta_p1),delta_p99);
  inv_at=min(max(inv_at,inv_p1),inv_p99);
  logmv=min(max(logmv,logmv_p1),logmv_p99);
  tobinq=min(max(tobinq,q_p1),q_p99);
  sale_at=min(max(sale_at,sale_p1),sale_p99);
  ds_at=min(max(ds_at,ds_p1),ds_p99);
  ds_l1_at=min(max(ds_l1_at,ds_l1_p1),ds_l1_p99);
  drop plus_p1 plus_p99 minus_p1 minus_p99 delta_p1 delta_p99
       inv_p1 inv_p99 logmv_p1 logmv_p99 q_p1 q_p99 sale_p1 sale_p99
       ds_p1 ds_p99 ds_l1_p1 ds_l1_p99;
run;

proc sql;
  create table work.rd_groups as
  select fyear, sic2, count(*) as group_n
  from work.rd_w
  group by fyear, sic2
  having count(*)>15;
  create table work.rd_fit as
  select a.* from work.rd_w as a inner join work.rd_groups as g
    on a.fyear=g.fyear and a.sic2=g.sic2;

  create table work.sga_groups as
  select fyear, sic2, count(*) as group_n
  from work.sga_w
  group by fyear, sic2
  having count(*)>15;
  create table work.sga_fit as
  select a.* from work.sga_w as a inner join work.sga_groups as g
    on a.fyear=g.fyear and a.sic2=g.sic2;

  create table work.prod_groups as
  select fyear, sic2, count(*) as group_n
  from work.prod_w
  group by fyear, sic2
  having count(*)>15;
  create table work.prod_fit as
  select a.* from work.prod_w as a inner join work.prod_groups as g
    on a.fyear=g.fyear and a.sic2=g.sic2;

  create table work.prodvar_groups as
  select fyear, sic2, count(*) as group_n
  from work.prodvar_w
  group by fyear, sic2
  having count(*)>15;
  create table work.prodvar_fit as
  select a.* from work.prodvar_w as a inner join work.prodvar_groups as g
    on a.fyear=g.fyear and a.sic2=g.sic2;
  select count(*) as rd_first_stage_rows, count(distinct fyear) as rd_years
    from work.rd_fit;
  select count(*) as sga_first_stage_rows, count(distinct fyear) as sga_years
    from work.sga_fit;
  select count(*) as production_first_stage_rows, count(distinct fyear) as production_years
    from work.prod_fit;
  select count(*) as production_variant_common_rows, count(distinct fyear) as production_variant_years
    from work.prodvar_fit;
  select count(*) as rd_groups_with_exactly_15
  from (select fyear, sic2 from work.rd_w group by fyear, sic2 having count(*)=15) as g;
  select count(*) as sga_groups_with_exactly_15
  from (select fyear, sic2 from work.sga_w group by fyear, sic2 having count(*)=15) as g;
  select count(*) as prod_groups_15
  from (select fyear, sic2 from work.prod_w group by fyear, sic2 having count(*)=15) as g;
quit;

proc sort data=work.rd_fit;     by fyear sic2; run;
proc sort data=work.sga_fit;    by fyear sic2; run;
proc sort data=work.prod_fit;   by fyear sic2; run;
proc sort data=work.prodvar_fit; by fyear sic2; run;

proc reg data=work.rd_fit noprint;
  by fyear sic2;
  model rdy=inv_at logmv tobinq intfund rdlag;
  output out=work.rd_res r=rdres;
quit;
proc reg data=work.sga_fit noprint;
  by fyear sic2;
  model sga_y=inv_at logmv tobinq intfund ds_at dsdd;
  output out=work.sga_res r=sgares;
quit;
proc reg data=work.prod_fit noprint;
  by fyear sic2;
  model prod_y=inv_at logmv tobinq sale_at ds_at ds_l1_at;
  output out=work.prod_res r=prodres;
quit;
proc reg data=work.prodvar_fit noprint;
  by fyear sic2;
  model prod_plus=inv_at logmv tobinq sale_at ds_at ds_l1_at;
  output out=work.prodplus_res r=plusres;
quit;
proc reg data=work.prodvar_fit noprint;
  by fyear sic2;
  model prod_minus=inv_at logmv tobinq sale_at ds_at ds_l1_at;
  output out=work.prodminus_res r=minusres;
quit;
proc reg data=work.prodvar_fit noprint;
  by fyear sic2;
  model prod_delta=inv_at logmv tobinq sale_at ds_at ds_l1_at;
  output out=work.proddelta_res r=deltares;
quit;

proc sort data=work.rd_res;       by fyear sic2; run;
proc sort data=work.sga_res;      by fyear sic2; run;
proc sort data=work.prod_res;     by fyear sic2; run;
proc sort data=work.prodplus_res; by fyear sic2; run;
proc sort data=work.prodminus_res; by fyear sic2; run;
proc sort data=work.proddelta_res; by fyear sic2; run;

proc rank data=work.rd_res out=work.rd_rank groups=5 ties=mean;
  by fyear sic2; var rdres; ranks rdgroup;
run;
proc rank data=work.sga_res out=work.sga_rank groups=5 ties=mean;
  by fyear sic2; var sgares; ranks sgagroup;
run;
proc rank data=work.prod_res out=work.prod_rank groups=5 ties=mean;
  by fyear sic2; var prodres; ranks prodgroup;
run;
proc rank data=work.prodplus_res out=work.prodplus_rank groups=5 ties=mean;
  by fyear sic2; var plusres; ranks plusgroup;
run;
proc rank data=work.prodminus_res out=work.prodminus_rank groups=5 ties=mean;
  by fyear sic2; var minusres; ranks minusgroup;
run;
proc rank data=work.proddelta_res out=work.proddelta_rank groups=5 ties=mean;
  by fyear sic2; var deltares; ranks deltagroup;
run;

data work.rd_rm(compress=yes);
  set work.rd_rank;
  if not missing(rdgroup) then rm=(rdgroup=0); else rm=.;
  keep gvkey fyear sic2 rdres rdgroup rm;
run;
data work.sga_rm(compress=yes);
  set work.sga_rank;
  if not missing(sgagroup) then rm=(sgagroup=0); else rm=.;
  keep gvkey fyear sic2 sgares sgagroup rm;
run;
data work.prod_rm(compress=yes);
  set work.prod_rank;
  if not missing(prodgroup) then rm=(prodgroup=4); else rm=.;
  keep gvkey fyear sic2 prodres prodgroup rm;
run;
data work.prodplus_rm(compress=yes);
  set work.prodplus_rank;
  if not missing(plusgroup) then rm_plus=(plusgroup=4); else rm_plus=.;
  keep gvkey fyear sic2 plusres plusgroup rm_plus;
run;
data work.prodminus_rm(compress=yes);
  set work.prodminus_rank;
  if not missing(minusgroup) then rm_minus=(minusgroup=4); else rm_minus=.;
  keep gvkey fyear sic2 minusres minusgroup rm_minus;
run;
data work.proddelta_rm(compress=yes);
  set work.proddelta_rank;
  if not missing(deltagroup) then rm_delta=(deltagroup=4); else rm_delta=.;
  keep gvkey fyear sic2 deltares deltagroup rm_delta;
run;

proc sql;
  create table work.agg_res as
  select r.gvkey, r.fyear, r.sic2, r.rdres, s.sgares, p.prodres,
         r.rdres+s.sgares-p.prodres as aggres
  from work.rd_rm as r
  inner join work.sga_rm as s
    on r.gvkey=s.gvkey and r.fyear=s.fyear and r.sic2=s.sic2
  inner join work.prod_rm as p
    on r.gvkey=p.gvkey and r.fyear=p.fyear and r.sic2=p.sic2;
quit;

proc sort data=work.agg_res; by fyear sic2; run;
proc rank data=work.agg_res out=work.agg_rank groups=5 ties=mean;
  by fyear sic2; var aggres; ranks agggroup;
run;
data work.agg_rm(compress=yes);
  set work.agg_rank;
  if not missing(agggroup) then rm=(agggroup=0); else rm=.;
  keep gvkey fyear sic2 aggres agggroup rm;
run;

proc sql;
  select count(*) as aggregate_intersection_rows,
         count(distinct gvkey) as aggregate_intersection_firms
  from work.agg_res;
  select fyear, count(*) as intersection_rows
  from work.agg_res
  group by fyear
  order by fyear;
quit;

proc sql;
  create table work.firmkeys as
  select distinct gvkey from work.funda;
quit;
proc sort data=work.firmkeys; by gvkey; run;
data work.firmkeys;
  set work.firmkeys;
  firmid=_n_;
run;

data work.cohort(compress=yes);
  set work.panel;
  if fyear<1988 or fyear>2002 or match_l1 ne 1 or industry_ok ne 1 then delete;
  ni_scaled=.;
  dni_scaled=.;
  if at_l1>0 and not missing(ni_t) then ni_scaled=ni_t/at_l1;
  if at_l1>0 and not missing(ni_t) and not missing(ni_l1) then
    dni_scaled=(ni_t-ni_l1)/at_l1;
  bench=.; beat=.; justmiss=.; miss=.;
  if not missing(ni_scaled) or not missing(dni_scaled) then do;
    bench=0; beat=0; justmiss=0;
    if ((not missing(ni_scaled) and ni_scaled>=0 and ni_scaled<0.01) or
        (not missing(dni_scaled) and dni_scaled>=0 and dni_scaled<0.01)) then bench=1;
    if bench=0 and
       ((not missing(ni_scaled) and ni_scaled>=0.01) or
        (not missing(dni_scaled) and dni_scaled>=0.01)) then beat=1;
    if bench=0 and beat=0 and
       ((not missing(ni_scaled) and ni_scaled>=-0.01 and ni_scaled<0) or
        (not missing(dni_scaled) and dni_scaled>=-0.01 and dni_scaled<0)) then justmiss=1;
    miss=1-max(bench,beat,justmiss);
  end;
  size=.; mtb=.; zscore=.;
  if at_t>0 then size=log(at_t);
  if not missing(mcap_comp) and not missing(ceq_t) and ceq_t>0 then mtb=mcap_comp/ceq_t;
  if match_l2=1 and at_l2>0 and
     not missing(ni_l1) and not missing(sale_l1) and
     not missing(re_l1) and not missing(wcap_l1) then
    zscore=3.3*(ni_l1/at_l2)+1.0*(sale_l1/at_l2)+
           1.4*(re_l1/at_l2)+1.2*(wcap_l1/at_l2);
run;

proc sql;
  create table work.cohort_id as
  select a.*, k.firmid
  from work.cohort as a
  inner join work.firmkeys as k on a.gvkey=k.gvkey;

  create table work.base6 as
  select a.gvkey, a.fyear, a.sic2, a.firmid, a.beat, a.justmiss,
         a.bench, a.miss, a.size, a.mtb, a.zscore,
         p.adjroa as adjroa, f.adjroa as adjroa1,
         f.adjcfo as adjcfo1,
         r.return_month as ret_month, r.return_annual as ret_annual
  from work.cohort_id as a
  left join work.perf as p
    on a.gvkey=p.gvkey and a.fyear=p.fyear and a.sic2=p.sic2
  left join work.perf as f
    on a.gvkey=f.gvkey and f.fyear=a.fyear+1
       and month(a.datadate_t)=month(f.datadate_t)
       and intck('month',a.datadate_t,f.datadate_t)=12
       and a.curcd_t=f.curcd_t
  left join work.returns as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear;
quit;

proc sql;
  create table work.rd_base as
  select a.*, r.rdres, r.rdgroup, r.rm
  from work.base6 as a
  inner join work.rd_rm as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear and a.sic2=r.sic2;
  create table work.sga_base as
  select a.*, r.sgares, r.sgagroup, r.rm
  from work.base6 as a
  inner join work.sga_rm as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear and a.sic2=r.sic2;
  create table work.prod_base as
  select a.*, r.prodres, r.prodgroup, r.rm
  from work.base6 as a
  inner join work.prod_rm as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear and a.sic2=r.sic2;
  create table work.agg_base as
  select a.*, r.aggres, r.agggroup, r.rm
  from work.base6 as a
  inner join work.agg_rm as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear and a.sic2=r.sic2;
  create table work.prod_common_base as
  select a.*, p.rm_plus, m.rm_minus, d.rm_delta,
         p.plusres, m.minusres, d.deltares
  from work.base6 as a
  inner join work.prodplus_rm as p
    on a.gvkey=p.gvkey and a.fyear=p.fyear and a.sic2=p.sic2
  inner join work.prodminus_rm as m
    on a.gvkey=m.gvkey and a.fyear=m.fyear and a.sic2=m.sic2
  inner join work.proddelta_rm as d
    on a.gvkey=d.gvkey and a.fyear=d.fyear and a.sic2=d.sic2;
quit;

data work.rd_base; set work.rd_base; bench_rm=bench*rm; run;
data work.sga_base; set work.sga_base; bench_rm=bench*rm; run;
data work.prod_base; set work.prod_base; bench_rm=bench*rm; run;
data work.agg_base; set work.agg_base; bench_rm=bench*rm; run;

data work.prod_common_base;
  set work.prod_common_base;
  rm=rm_plus;
  bench_rm=bench*rm;
  benchrm_plus=bench*rm_plus;
  benchrm_minus=bench*rm_minus;
  benchrm_delta=bench*rm_delta;
run;

%macro make6(dsin=,y=,out=,suf=);
  data &out._cc;
    set &dsin;
    if cmiss(&y,adjroa,size,mtb,ret_month,zscore,
             beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0;
  run;
  %cutone(data=&out._cc,var=&y,prefix=&y._&suf._,out=&out._c1);
  %cutone(data=&out._cc,var=adjroa,prefix=adjroa_&suf._,out=&out._c2);
  %cutone(data=&out._cc,var=size,prefix=size_&suf._,out=&out._c3);
  %cutone(data=&out._cc,var=mtb,prefix=mtb_&suf._,out=&out._c4);
  %cutone(data=&out._cc,var=ret_month,prefix=ret_&suf._,out=&out._c5);
  %cutone(data=&out._cc,var=zscore,prefix=z_&suf._,out=&out._c6);
  data &out._cuts;
    merge &out._c1 &out._c2 &out._c3 &out._c4 &out._c5 &out._c6;
  run;
  data &out(compress=yes);
    if _n_=1 then set &out._cuts;
    set &dsin;
    if not missing(&y) then &y._&suf=min(max(&y,&y._&suf._p1),&y._&suf._p99);
    else &y._&suf=.;
    if not missing(adjroa) then adjroa_&suf=min(max(adjroa,adjroa_&suf._p1),adjroa_&suf._p99);
    else adjroa_&suf=.;
    if not missing(size) then size_&suf=min(max(size,size_&suf._p1),size_&suf._p99);
    else size_&suf=.;
    if not missing(mtb) then mtb_&suf=min(max(mtb,mtb_&suf._p1),mtb_&suf._p99);
    else mtb_&suf=.;
    if not missing(ret_month) then ret_&suf=min(max(ret_month,ret_&suf._p1),ret_&suf._p99);
    else ret_&suf=.;
    if not missing(ret_annual) then ret_annual_&suf=min(max(ret_annual,ret_&suf._p1),ret_&suf._p99);
    else ret_annual_&suf=.;
    if not missing(zscore) then zscore_&suf=min(max(zscore,z_&suf._p1),z_&suf._p99);
    else zscore_&suf=.;
    drop &y._&suf._p1 &y._&suf._p99 adjroa_&suf._p1 adjroa_&suf._p99
         size_&suf._p1 size_&suf._p99 mtb_&suf._p1 mtb_&suf._p99
         ret_&suf._p1 ret_&suf._p99
         z_&suf._p1 z_&suf._p99;
  run;
%mend;

%make6(dsin=work.rd_base,y=adjroa1,out=work.rd_a,suf=a);
%make6(dsin=work.rd_base,y=adjcfo1,out=work.rd_b,suf=b);
%make6(dsin=work.sga_base,y=adjroa1,out=work.sga_a,suf=a);
%make6(dsin=work.sga_base,y=adjcfo1,out=work.sga_b,suf=b);
%make6(dsin=work.prod_base,y=adjroa1,out=work.prod_a,suf=a);
%make6(dsin=work.prod_base,y=adjcfo1,out=work.prod_b,suf=b);
%make6(dsin=work.agg_base,y=adjroa1,out=work.agg_a,suf=a);
%make6(dsin=work.agg_base,y=adjcfo1,out=work.agg_b,suf=b);
%make6(dsin=work.prod_common_base,y=adjroa1,out=work.prodc_a,suf=a);
%make6(dsin=work.prod_common_base,y=adjcfo1,out=work.prodc_b,suf=b);

proc sort data=work.rd_a;   by gvkey fyear; run;
proc sort data=work.rd_b;   by gvkey fyear; run;
proc sort data=work.sga_a;  by gvkey fyear; run;
proc sort data=work.sga_b;  by gvkey fyear; run;
proc sort data=work.prod_a; by gvkey fyear; run;
proc sort data=work.prod_b; by gvkey fyear; run;
proc sort data=work.agg_a;  by gvkey fyear; run;
proc sort data=work.agg_b;  by gvkey fyear; run;
proc sort data=work.prodc_a; by gvkey fyear; run;
proc sort data=work.prodc_b; by gvkey fyear; run;

data work.final_rd(compress=yes);
  merge work.rd_a(in=source)
    work.rd_b(keep=gvkey fyear adjcfo1_b adjroa_b size_b mtb_b ret_b ret_annual_b zscore_b);
  by gvkey fyear; if source;
run;
data work.final_sga(compress=yes);
  merge work.sga_a(in=source)
    work.sga_b(keep=gvkey fyear adjcfo1_b adjroa_b size_b mtb_b ret_b ret_annual_b zscore_b);
  by gvkey fyear; if source;
run;
data work.final_prod(compress=yes);
  merge work.prod_a(in=source)
    work.prod_b(keep=gvkey fyear adjcfo1_b adjroa_b size_b mtb_b ret_b ret_annual_b zscore_b);
  by gvkey fyear; if source;
run;
data work.final_agg(compress=yes);
  merge work.agg_a(in=source)
    work.agg_b(keep=gvkey fyear adjcfo1_b adjroa_b size_b mtb_b ret_b ret_annual_b zscore_b);
  by gvkey fyear; if source;
run;
data work.final_prodc(compress=yes);
  merge work.prodc_a(in=source)
    work.prodc_b(keep=gvkey fyear adjcfo1_b adjroa_b size_b mtb_b ret_b ret_annual_b zscore_b);
  by gvkey fyear; if source;
run;

title 'Final model samples and outcome availability';
proc sql;
  select 'R&D' as sample, count(*) as rows,
         sum(not missing(adjroa1_a)) as panel_a_nonmissing,
         sum(not missing(adjcfo1_b)) as panel_b_nonmissing
  from work.final_rd
  union all
  select 'SG&A', count(*), sum(not missing(adjroa1_a)), sum(not missing(adjcfo1_b))
  from work.final_sga
  union all
  select 'Production', count(*), sum(not missing(adjroa1_a)), sum(not missing(adjcfo1_b))
  from work.final_prod
  union all
  select 'Aggregate', count(*), sum(not missing(adjroa1_a)), sum(not missing(adjcfo1_b))
  from work.final_agg;
  select 'R&D' as sample,
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0) as panel_a_month_fit,
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_a)) as panel_a_month_only,
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0) as panel_b_month_fit,
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_b)) as panel_b_month_only
  from work.final_rd;
  select 'SG&A',
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0),
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_a)),
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0),
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_b))
  from work.final_sga;
  select 'Production',
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0),
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_a)),
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0),
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_b))
  from work.final_prod;
  select 'Aggregate',
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0),
         sum(cmiss(adjroa1_a,adjroa_a,size_a,mtb_a,ret_a,zscore_a,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_a)),
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0),
         sum(cmiss(adjcfo1_b,adjroa_b,size_b,mtb_b,ret_b,zscore_b,
                   beat,justmiss,bench,rm,bench_rm,sic2,fyear,firmid)=0
             and missing(ret_annual_b))
  from work.final_agg;
  select count(*) as prod_var_rows,
         sum(rm_plus ne rm_minus) as plus_minus_rm_differences,
         sum(rm_plus ne rm_delta) as plus_delta_rm_differences,
         sum(rm_minus ne rm_delta) as minus_delta_rm_differences
  from work.final_prodc;
quit;

data ord.reg; set work.final_rd; run;
data osg.reg; set work.final_sga; run;
data opr.reg; set work.final_prod; run;
data oag.reg; set work.final_agg; run;
data opc.reg; set work.final_prodc; run;

proc contents data=ord.reg; run;
proc contents data=osg.reg; run;
proc contents data=opr.reg; run;
proc contents data=oag.reg; run;
proc contents data=opc.reg; run;
