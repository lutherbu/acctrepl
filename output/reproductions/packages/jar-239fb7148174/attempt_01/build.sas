options errorabend nodate nonumber;
ods listing file='logs/build.lst';
libname cp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname cr "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname lk "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;

/* Current local vintage, restricted to the paper's domestic annual statements. */
data source;
  set cp.funda(keep=gvkey datadate fyear curcd indfmt consol datafmt popsrc
                   sich at act che lct dlc dp ib ibc oancf sale aqs);
  where fyear between 1962 and 2014
    and indfmt='INDL' and consol='C' and datafmt='STD' and popsrc='D'
    and not missing(gvkey) and not missing(fyear) and not missing(datadate);
run;

/* Use the latest dated record within GVKEY/fiscal year; discard tied latest keys. */
proc sql;
  create table fymax as
    select gvkey, fyear, max(datadate) as datadate format=date9.
    from source group by gvkey, fyear;
  create table latest as
    select a.* from source as a inner join fymax as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate;
  create table latest_n as
    select gvkey, fyear, count(*) as n_latest
    from latest group by gvkey, fyear;
  create table funda as
    select a.* from latest as a inner join latest_n as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.n_latest=1;
  create table source_audit as
    select fyear, count(*) as source_rows
    from source group by fyear;
  create table key_audit as
    select fyear, count(*) as latest_fy_keys,
           sum(n_latest=1) as unique_latest_keys,
           sum(n_latest>1) as tied_latest_keys
    from latest_n group by fyear;
quit;

/* Historical SIC fallback for missing/invalid Compustat historical SIC. */
proc sql;
  create table need_sic as
    select gvkey, datadate from funda
    where missing(sich) or sich<1 or sich>9999;
  create table link_candidates as
    select distinct a.gvkey, a.datadate, b.lpermno, b.linkprim,
           case when b.linkprim='P' then 1 else 2 end as link_priority
    from need_sic as a inner join lk.ccmxpf_linktable as b
      on a.gvkey=b.gvkey
    where b.linktype in ('LC','LU') and b.linkprim in ('P','C')
      and (missing(b.linkdt) or b.linkdt<=a.datadate)
      and (missing(b.linkenddt) or b.linkenddt>=a.datadate);
  create table best_priority as
    select gvkey, datadate, min(link_priority) as link_priority
    from link_candidates group by gvkey, datadate;
  create table best_links as
    select distinct a.gvkey, a.datadate, a.lpermno
    from link_candidates as a inner join best_priority as b
      on a.gvkey=b.gvkey and a.datadate=b.datadate
     and a.link_priority=b.link_priority;
  create table dated_sic as
    select a.gvkey, a.datadate,
           min(b.siccd) as sic_min, max(b.siccd) as sic_max,
           count(distinct b.siccd) as n_sic,
           count(distinct a.lpermno) as n_permno
    from best_links as a left join cr.dsenames as b
      on a.lpermno=b.permno and b.namedt<=a.datadate
     and (missing(b.nameendt) or b.nameendt>=a.datadate)
     and b.siccd between 1 and 9999
    group by a.gvkey, a.datadate;
  create table sic_map as
    select a.gvkey, a.fyear, a.datadate,
      case when a.sich between 1 and 9999 then a.sich
           when b.n_sic=1 and b.sic_min=b.sic_max then b.sic_min
           else . end as industry_sic,
      case when a.sich between 1 and 9999 then 1
           when b.n_sic=1 and b.sic_min=b.sic_max then 2
           else 0 end as sic_source,
      coalesce(b.n_permno,0) as n_permno,
      coalesce(b.n_sic,0) as n_sic
    from funda as a left join dated_sic as b
      on a.gvkey=b.gvkey and a.datadate=b.datadate;
quit;

/* Fiscal-year keyed lags and leads. No row-order or gap-filling assumptions. */
proc sql;
  create table with_lag as
    select a.*, p.datadate as prior_datadate format=date9.,
           p.curcd as prior_curcd, p.at as prior_at,
           p.act as prior_act, p.che as prior_che,
           p.lct as prior_lct, p.dlc as prior_dlc
    from funda as a left join funda as p
      on a.gvkey=p.gvkey and p.fyear=a.fyear-1;
quit;

/* TACC and CFO, using comparable adjacent-currency assets. */
proc sort data=with_lag;
  by gvkey fyear datadate;
run;
proc sort data=sic_map;
  by gvkey fyear datadate;
run;
data constructed;
  merge with_lag(in=in_funda)
        sic_map(keep=gvkey fyear datadate industry_sic sic_source n_permno n_sic);
  by gvkey fyear datadate;
  if in_funda;
  length currency_ok prior_present currency_code_missing currency_changed bad_assets 3;
  prior_present=not missing(prior_datadate);
  currency_code_missing=(missing(curcd) or missing(prior_curcd));
  currency_changed=0;
  if currency_code_missing=0 and curcd ne prior_curcd then currency_changed=1;
  bad_assets=(missing(at) or missing(prior_at) or at<=0 or prior_at<=0);
  currency_ok=0;
  if not missing(curcd) and not missing(prior_curcd) and curcd=prior_curcd
     and at>0 and prior_at>0 then do;
    currency_ok=1;
    avg_at=(at+prior_at)/2;
  end;
  else avg_at=.;
  gap_months=.;
  if not missing(prior_datadate) then gap_months=intck('month',prior_datadate,datadate);
  tacc=.; cfo=.;
  if fyear<=1987 then do;
    if currency_ok=1 and nmiss(act,che,lct,dlc,dp,prior_act,prior_che,prior_lct,prior_dlc)=0 then do;
      tacc=((act-che-prior_act+prior_che)-(lct-dlc-prior_lct+prior_dlc)-dp)/avg_at;
      if not missing(ib) then cfo=ib/avg_at-tacc;
    end;
  end;
  else do;
    if currency_ok=1 and nmiss(ibc,oancf)=0 then do;
      tacc=(ibc-oancf)/avg_at;
      cfo=oancf/avg_at;
    end;
  end;
  if sale>0 and not missing(aqs) then do;
    aqs_ratio=aqs/sale;
    mna_known=1;
    mna_observed_ok=(aqs<=0.05*sale);
    mna_unknown_diag_ok=(aqs<=0.05*sale);
  end;
  else if sale>0 and missing(aqs) then do;
    aqs_ratio=.; mna_known=0; mna_observed_ok=0; mna_unknown_diag_ok=1;
  end;
  else do;
    aqs_ratio=.; mna_known=0; mna_observed_ok=0; mna_unknown_diag_ok=0;
  end;
  mna_footnote7_ok=(sale>0);
  industry_known=(not missing(industry_sic) and industry_sic>=1 and industry_sic<=9999);
  financial=(industry_known and industry_sic>=6000 and industry_sic<=6999);
  industry_ok=(industry_known and not financial);
  strict_ok=(currency_ok=1 and industry_ok=1 and mna_observed_ok=1);
  unknown_aqs_diag_ok=(currency_ok=1 and industry_ok=1 and mna_unknown_diag_ok=1);
  footnote7_ok=(currency_ok=1 and industry_ok=1 and mna_footnote7_ok=1);
  label tacc='Total accruals / average assets'
        cfo='Operating cash flows / average assets'
        strict_ok='Known AQS <= 5% sales, valid nonfinancial SIC and comparable currency'
        unknown_aqs_diag_ok='Diagnostic: unknown AQS retained, observed large M&A excluded';
  keep gvkey fyear datadate curcd prior_curcd prior_datadate gap_months
       sale aqs aqs_ratio mna_known mna_observed_ok mna_unknown_diag_ok mna_footnote7_ok
       industry_sic sic_source industry_known financial industry_ok
       currency_ok prior_present currency_code_missing currency_changed bad_assets
       avg_at tacc cfo strict_ok unknown_aqs_diag_ok footnote7_ok;
run;

proc sql;
  create table laglead as
    select a.*, p.tacc as tacc_lag, p.cfo as cfo_lag,
           n.cfo as cfo_lead,
           a.tacc-p.tacc as dtacc,
           a.cfo-p.cfo as dcfo
    from constructed as a
    left join constructed as p
      on a.gvkey=p.gvkey and p.fyear=a.fyear-1
    left join constructed as n
      on a.gvkey=n.gvkey and n.fyear=a.fyear+1;
quit;

data analysis;
  set laglead;
  level_base=(1964<=fyear and fyear<=2014 and strict_ok=1 and nmiss(tacc,cfo)=0);
  change_base=(1964<=fyear and fyear<=2014 and strict_ok=1 and nmiss(dtacc,dcfo)=0);
  dd_base=(1964<=fyear and fyear<=2013 and strict_ok=1 and nmiss(tacc,cfo_lag,cfo,cfo_lead)=0);
  level_diag=(1964<=fyear and fyear<=2014 and unknown_aqs_diag_ok=1 and nmiss(tacc,cfo)=0);
  change_diag=(1964<=fyear and fyear<=2014 and unknown_aqs_diag_ok=1 and nmiss(dtacc,dcfo)=0);
  dd_diag=(1964<=fyear and fyear<=2013 and unknown_aqs_diag_ok=1 and nmiss(tacc,cfo_lag,cfo,cfo_lead)=0);
  level_f7=(1964<=fyear and fyear<=2014 and footnote7_ok=1 and nmiss(tacc,cfo)=0);
  change_f7=(1964<=fyear and fyear<=2014 and footnote7_ok=1 and nmiss(dtacc,dcfo)=0);
  dd_f7=(1964<=fyear and fyear<=2013 and footnote7_ok=1 and nmiss(tacc,cfo_lag,cfo,cfo_lead)=0);
run;

/* Aggregate screen and timing counts only; no firm identifiers are exported. */
proc sql;
  create table annual_analysis as
    select fyear, count(*) as unique_fy_rows,
      sum(currency_ok=0) as avg_assets_unavailable,
      sum(prior_present=0) as no_prior_fyear,
      sum(currency_code_missing=1) as missing_currency_code,
      sum(currency_changed=1) as changed_currency_code,
      sum(bad_assets=1) as missing_or_nonpositive_assets,
      sum(industry_known=0) as industry_unknown,
      sum(financial=1) as financial_excluded,
      sum(sale<=0 or missing(sale)) as nonpositive_or_missing_sales,
      sum(missing(aqs)) as aqs_missing,
      sum(mna_observed_ok=0 and not missing(aqs) and sale>0) as observed_large_acq,
      sum(strict_ok=1) as strict_screen_rows,
      sum(unknown_aqs_diag_ok=1) as observed_large_exclusion_rows,
      sum(footnote7_ok=1) as no_mna_screen_rows,
      sum(missing(tacc) or missing(cfo)) as missing_current_model_inputs,
      sum(level_base=1) as levels_n,
      sum(change_base=1) as changes_n,
      sum(dd_base=1) as dd_n,
      sum(level_diag=1) as levels_diag_n,
      sum(change_diag=1) as changes_diag_n,
      sum(dd_diag=1) as dd_diag_n,
      sum(level_f7=1) as levels_f7_n,
      sum(change_f7=1) as changes_f7_n,
      sum(dd_f7=1) as dd_f7_n,
      sum(gap_months ne 12 and not missing(gap_months)) as non_12_month_fyear_gaps
    from analysis group by fyear;
  create table source_counts as
    select a.fyear, a.source_rows,
           coalesce(b.latest_fy_keys,0) as latest_fy_keys,
           coalesce(b.unique_latest_keys,0) as unique_latest_keys,
           coalesce(b.tied_latest_keys,0) as tied_latest_keys
    from source_audit as a left join key_audit as b on a.fyear=b.fyear;
quit;
data sample_counts;
  merge source_counts annual_analysis;
  by fyear;
run;
proc export data=sample_counts outfile='tables/sample_counts.csv' dbms=csv replace;
run;

/* Private firm-year handoff for Stata. GVKEY and security identifiers are omitted. */
proc export data=analysis(keep=fyear tacc cfo dtacc dcfo cfo_lag cfo_lead
                               level_base change_base dd_base
                               level_diag change_diag dd_diag
                               level_f7 change_f7 dd_f7)
            outfile='data/reg.csv' dbms=csv replace;
run;
proc print data=sample_counts noobs;
run;
ods listing close;
