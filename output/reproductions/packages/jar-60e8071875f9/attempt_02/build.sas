options errorabend nodate nonumber compress=char;
ods listing;

/* CPI-U monthly values are mapped by series and month; only the assigned 1997-2013 slices are opened. */
libname cpi1 json "%sysget(ACCTREPL_INPUT_56)" access=readonly;
libname cpi2 json "%sysget(ACCTREPL_INPUT_57)" access=readonly;
proc sql;
  create table work.cpi_raw as
  select input(d.year,4.) as year,
         input(substr(d.period,2,2),2.) as month,
         input(d.value,best32.) as cpi
    from cpi1.series_data as d inner join cpi1.results_series as s
      on d.ordinal_series=s.ordinal_series
   where s.seriesID="CUUR0000SA0"
  union all
  select input(d.year,4.) as year,
         input(substr(d.period,2,2),2.) as month,
         input(d.value,best32.) as cpi
    from cpi2.series_data as d inner join cpi2.results_series as s
      on d.ordinal_series=s.ordinal_series
   where s.seriesID="CUUR0000SA0";
quit;
libname cpi1 clear;
libname cpi2 clear;
proc sql;
  create table work.cpi_year as
  select year, mean(cpi) as cpi_avg,
         max(case when month=12 then cpi else . end) as cpi_dec,
         count(cpi) as month_count
    from work.cpi_raw
   group by year;
  select cpi_avg into :cpi2006avg trimmed from work.cpi_year where year=2006;
  select cpi_dec into :cpi2006dec trimmed from work.cpi_year where year=2006;
quit;
data work.cpi_year;
  set work.cpi_year;
  factor_avg=&cpi2006avg/cpi_avg;
  factor_dec=&cpi2006dec/cpi_dec;
run;

/* Import assigned quarterly FR Y-9C files one at a time and retain only named items. */
%macro y9c(num=,year=,qtr=);
  proc import datafile="%sysget(ACCTREPL_INPUT_&num)" out=work.rawq dbms=csv replace;
    getnames=yes;
    guessingrows=50;
  run;
  data work.q&year._&qtr;
    set work.rawq;
    length rssd 8 yr 8 quarter 8 assets 8;
    yr=&year; quarter=&qtr;
    rssd=input(strip(vvaluex('RSSD9001')),??best32.);
    assets=input(strip(vvaluex('BHCK2170')),??best32.);
    %if &qtr=4 %then %do;
      tr_asset=input(strip(vvaluex('BHCK3545')),??best32.);
      afs_asset=input(strip(vvaluex('BHCK1773')),??best32.);
      htm_asset=input(strip(vvaluex('BHCK1754')),??best32.);
      loans=input(strip(vvaluex('BHCK2122')),??best32.);
      npl90=input(strip(vvaluex('BHCK5525')),??best32.);
      nplna=input(strip(vvaluex('BHCK5526')),??best32.);
      gains_afs=input(strip(vvaluex('BHCK3196')),??best32.);
      gains_htm=input(strip(vvaluex('BHCK3521')),??best32.);
      net_income=input(strip(vvaluex('BHCK4340')),??best32.);
      nonint_income=input(strip(vvaluex('BHCK4079')),??best32.);
      tier1=input(strip(vvaluex('BHCK7204')),??best32.);
      home1=input(strip(vvaluex('BHDM1797')),??best32.);
      home2=input(strip(vvaluex('BHDM5367')),??best32.);
      home3=input(strip(vvaluex('BHDM5368')),??best32.);
      core1=input(strip(vvaluex('BHCB2210')),??best32.);
      core2=input(strip(vvaluex('BHCB3187')),??best32.);
      core3=input(strip(vvaluex('BHCB2389')),??best32.);
      core4=input(strip(vvaluex('BHCB6648')),??best32.);
      core5=input(strip(vvaluex('BHOD3189')),??best32.);
      core6=input(strip(vvaluex('BHOD3187')),??best32.);
      core7=input(strip(vvaluex('BHOD2389')),??best32.);
      core8=input(strip(vvaluex('BHOD6648')),??best32.);
      wsf1=input(strip(vvaluex('BHCB2604')),??best32.);
      wsf2=input(strip(vvaluex('BHOD2604')),??best32.);
      wsf3=input(strip(vvaluex('BHFN6631')),??best32.);
      wsf4=input(strip(vvaluex('BHFN6636')),??best32.);
      wsf5=input(strip(vvaluex('BHCK4062')),??best32.);
      wsf6=input(strip(vvaluex('BHDMB993')),??best32.);
      wsf7=input(strip(vvaluex('BHCKB995')),??best32.);
      wsf8=input(strip(vvaluex('BHCK3190')),??best32.);
      if nmiss(home1,home2,home3)=0 then home_loans=sum(home1,home2,home3);
      if nmiss(npl90,nplna)=0 then npl_num=sum(npl90,nplna);
      if nmiss(gains_afs,gains_htm)=0 then gain_sec=sum(gains_afs,gains_htm);
      if nmiss(core1,core2,core3,core4,core5,core6,core7,core8)=0 then
        core_dep=sum(core1,core2,core3,core4,core5,core6,core7,core8);
      if nmiss(wsf1,wsf2,wsf3,wsf4,wsf5,wsf6,wsf7,wsf8)=0 then
        wholesale=sum(wsf1,wsf2,wsf3,wsf4,wsf5,wsf6,wsf7,wsf8);
      %if &year<=2007 %then %do;
        inc1=input(strip(vvaluex('BHCK4010')),??best32.);
        inc2=input(strip(vvaluex('BHCK4059')),??best32.);
        if nmiss(inc1,inc2,nonint_income)=0 and inc1+inc2+nonint_income ne 0 then
          loan_income=(inc1+inc2)/(inc1+inc2+nonint_income);
      %end;
      %else %do;
        inc1=input(strip(vvaluex('BHCK4435')),??best32.);
        inc2=input(strip(vvaluex('BHCK4436')),??best32.);
        inc3=input(strip(vvaluex('BHCKF821')),??best32.);
        inc4=input(strip(vvaluex('BHCK4059')),??best32.);
        if nmiss(inc1,inc2,inc3,inc4,nonint_income)=0 and
           inc1+inc2+inc3+inc4+nonint_income ne 0 then
          loan_income=(inc1+inc2+inc3+inc4)/(inc1+inc2+inc3+inc4+nonint_income);
      %end;
    %end;
    if not missing(rssd) then output;
    %if &qtr=4 %then %do;
      keep yr quarter rssd assets tr_asset afs_asset htm_asset loans npl_num gain_sec net_income
           loan_income tier1 home_loans core_dep wholesale;
    %end;
    %else %do;
      keep yr quarter rssd assets;
    %end;
  run;
  proc datasets lib=work nolist; delete rawq; quit;
%mend;

%y9c(num=51,year=2002,qtr=4);
%y9c(num=52,year=2003,qtr=1);
%y9c(num=53,year=2003,qtr=2);
%y9c(num=54,year=2003,qtr=3);
%y9c(num=22,year=2003,qtr=4);
%y9c(num=23,year=2004,qtr=1);
%y9c(num=24,year=2004,qtr=2);
%y9c(num=25,year=2004,qtr=3);
%y9c(num=26,year=2004,qtr=4);
%y9c(num=27,year=2005,qtr=1);
%y9c(num=28,year=2005,qtr=2);
%y9c(num=29,year=2005,qtr=3);
%y9c(num=30,year=2005,qtr=4);
%y9c(num=31,year=2006,qtr=1);
%y9c(num=32,year=2006,qtr=2);
%y9c(num=33,year=2006,qtr=3);
%y9c(num=34,year=2006,qtr=4);
%y9c(num=35,year=2007,qtr=1);
%y9c(num=36,year=2007,qtr=2);
%y9c(num=37,year=2007,qtr=3);
%y9c(num=38,year=2007,qtr=4);
%y9c(num=39,year=2008,qtr=1);
%y9c(num=40,year=2008,qtr=2);
%y9c(num=41,year=2008,qtr=3);
%y9c(num=42,year=2008,qtr=4);
%y9c(num=43,year=2009,qtr=1);
%y9c(num=44,year=2009,qtr=2);
%y9c(num=45,year=2009,qtr=3);
%y9c(num=46,year=2009,qtr=4);
%y9c(num=47,year=2010,qtr=1);
%y9c(num=48,year=2010,qtr=2);
%y9c(num=49,year=2010,qtr=3);
%y9c(num=50,year=2010,qtr=4);

data work.qassets;
  set work.q2002_4 work.q2003_1 work.q2003_2 work.q2003_3 work.q2003_4
      work.q2004_1 work.q2004_2 work.q2004_3 work.q2004_4
      work.q2005_1 work.q2005_2 work.q2005_3 work.q2005_4
      work.q2006_1 work.q2006_2 work.q2006_3 work.q2006_4
      work.q2007_1 work.q2007_2 work.q2007_3 work.q2007_4
      work.q2008_1 work.q2008_2 work.q2008_3 work.q2008_4
      work.q2009_1 work.q2009_2 work.q2009_3 work.q2009_4
      work.q2010_1 work.q2010_2 work.q2010_3 work.q2010_4;
  period_index=yr*4+quarter;
  keep yr quarter rssd assets period_index;
run;
data work.fin_raw;
  set work.q2002_4 work.q2003_4 work.q2004_4 work.q2005_4 work.q2006_4
      work.q2007_4 work.q2008_4 work.q2009_4 work.q2010_4;
  keep yr rssd assets tr_asset afs_asset htm_asset loans npl_num gain_sec net_income
       loan_income tier1 home_loans core_dep wholesale;
run;
proc sql;
  create table work.fin_dups as
  select yr, rssd, count(*) as nrows from work.fin_raw group by yr,rssd having count(*)>1;
  create table work.fin_q4 as
  select r.* from work.fin_raw r
   where not exists (select 1 from work.fin_dups d where d.yr=r.yr and d.rssd=r.rssd);
  create table work.q_asset_dups as
  select yr, quarter, rssd, count(*) as nrows from work.qassets
   group by yr,quarter,rssd having count(*)>1;
  create table work.qasset_unique as
  select q.* from work.qassets q
   where not exists (select 1 from work.q_asset_dups d
                     where d.yr=q.yr and d.quarter=q.quarter and d.rssd=q.rssd);
  create table work.findupsum as
  select yr as year, count(*) as q4_y9c_duplicate_id_groups,
         sum(nrows) as q4_y9c_duplicate_records
    from work.fin_dups group by yr;
  create table work.qdup4sum as
  select yr as year, count(*) as q4_quarter_duplicate_id_groups,
         sum(nrows) as q4_quarter_duplicate_records
    from work.q_asset_dups where quarter=4 group by yr;
quit;
proc sort data=work.qasset_unique out=work.qsort; by rssd period_index; run;
data work.qgrowth;
  set work.qsort;
  by rssd;
  retain prev_assets prev_period;
  if first.rssd then call missing(prev_assets,prev_period);
  growth=.;
  if not missing(assets) and not missing(prev_assets) and period_index=prev_period+1 and prev_assets>0 then
    growth=assets/prev_assets-1;
  if not missing(assets) then do; prev_assets=assets; prev_period=period_index; end;
  else call missing(prev_assets,prev_period);
run;
proc sql;
  create table work.growth_year as
  select rssd, yr, count(growth) as n_growth, max(growth) as max_growth
    from work.qgrowth
   where quarter between 1 and 4
   group by rssd,yr;
  create table work.fin as
  select f.*, c.cpi_avg, c.cpi_dec, c.factor_avg, c.factor_dec
    from work.fin_q4 f left join work.cpi_year c on f.yr=c.year;
quit;

/* Same-year Panel NIC respondent RSSD to same-year Q4 Call parent mapping. */
%macro linkyear(yr=,pnum=,cnum=,pmem=,cmem=,ctab=);
  filename czip zip "%sysget(ACCTREPL_INPUT_&cnum)" member="&cmem";
  filename ctmp "data/calltemp.xpt" recfm=f lrecl=80;
  data _null_;
    infile czip recfm=f lrecl=80;
    file ctmp recfm=f lrecl=80;
    input xptchunk $char80.;
    put xptchunk $char80.;
  run;
  libname cx xport "data/calltemp.xpt";
  proc sql;
    create table work.callraw&yr as
    select rssd9001, rssd9348, rssd9364 from cx.&ctab;
    create table work.callbase&yr as
    select rssd9001,
           case when count(rssd9348)=0 then .
                when min(rssd9348)=max(rssd9348) then min(rssd9348) else . end as parent9348,
           case when count(rssd9348)=0 and count(rssd9364)>0 and min(rssd9364)=max(rssd9364)
                then min(rssd9364) else . end as parent9364,
           count(*) as call_rows,
           case when count(rssd9348)=0 then 1 else 0 end as primary_absent,
           case when count(rssd9348)>0 and min(rssd9348) ne max(rssd9348) then 1 else 0 end as primary_conflict,
           case when count(rssd9364)>0 and min(rssd9364) ne max(rssd9364) then 1 else 0 end as fallback_conflict
      from work.callraw&yr where not missing(rssd9001) group by rssd9001;
  quit;
  libname cx clear;
  data _null_; rc=fdelete('ctmp'); run;
  filename ctmp clear;
  filename czip clear;
  filename pan "%sysget(ACCTREPL_INPUT_&pnum)";
  data work.panel&yr;
    length rec $276 respondent $10 agency $1 lender $11;
    infile pan lrecl=276 termstr=crlf truncover;
    input rec $char276.;
    respondent=substr(rec,1,10);
    agency=substr(rec,16,1);
    rssd=input(substr(rec,160,10),??10.);
    lender=cat(respondent,agency);
    output;
    keep respondent agency lender rssd;
  run;
  proc sql;
    create table work.panelraw&yr as
    select p.lender, p.rssd as panel_rssd, c.rssd9001,
           c.parent9348, c.parent9364, coalesce(c.parent9348,c.parent9364) as parent_rssd
      from work.panel&yr p left join work.callbase&yr c on p.rssd=c.rssd9001;
    create table work.panelby&yr as
    select lender, count(*) as lender_rows, count(panel_rssd) as panel_rssd_rows,
           count(rssd9001) as call_match_rows, count(parent_rssd) as parent_rows,
           min(parent_rssd) as parent_min, max(parent_rssd) as parent_max
      from work.panelraw&yr group by lender;
    create table work.linktmp&yr as
    select p.lender, min(p.parent_rssd) as chosen_parent, count(*) as link_rows
      from work.panelraw&yr as p
     where not missing(p.parent_rssd)
     group by p.lender
    having min(p.parent_rssd)=max(p.parent_rssd);
    create table work.linksummary&yr as
    select &yr as year, count(*) as panel_rows,
           count(rssd9001) as call_matches,
           count(parent9348) as primary_parent,
           sum(case when parent9348=. and parent9364 ne . then 1 else 0 end) as fallback_parent,
           count(parent_rssd) as parent_rows
      from work.panelraw&yr;
    create table work.panelaudit&yr as
    select &yr as year, sum(lender_rows) as panel_rows, count(*) as panel_lenders,
           sum(case when lender_rows>1 then 1 else 0 end) as duplicate_lender_keys,
           sum(case when parent_rows>0 and parent_rows<lender_rows then 1 else 0 end) as partially_unmatched_lender_keys,
           sum(case when parent_rows>1 and parent_min ne parent_max then 1 else 0 end) as conflicting_parent_lender_keys,
           sum(call_match_rows) as panel_rows_matched_to_call,
           sum(case when call_match_rows>0 then 1 else 0 end) as panel_lenders_matched_to_call,
           sum(case when parent_rows>0 then 1 else 0 end) as panel_lenders_with_parent
      from work.panelby&yr;
    create table work.callaudit&yr as
    select &yr as year, count(*) as call_id_groups, sum(call_rows) as call_records,
           sum(case when call_rows>1 then 1 else 0 end) as duplicate_call_id_groups,
           sum(primary_absent) as call_ids_without_primary_parent,
           sum(primary_conflict) as call_ids_conflict_primary,
           sum(case when not missing(parent9364) then 1 else 0 end) as call_ids_using_fallback_parent,
           sum(fallback_conflict) as call_ids_conflict_fallback
      from work.callbase&yr;
  quit;
  data work.link&yr;
    set work.linktmp&yr;
    rename chosen_parent=parent_rssd;
  run;
  filename pan clear;
%mend;
%linkyear(yr=2004,pnum=8,cnum=15,pmem=,cmem=Call0412.xpt,ctab=call0412);
%linkyear(yr=2005,pnum=9,cnum=16,pmem=,cmem=Call0512.xpt,ctab=call0512);
%linkyear(yr=2006,pnum=10,cnum=17,pmem=,cmem=call0612.xpt,ctab=call0612);
%linkyear(yr=2007,pnum=11,cnum=18,pmem=,cmem=call0712.xpt,ctab=call0712);
%linkyear(yr=2008,pnum=12,cnum=19,pmem=,cmem=CALL0812.xpt,ctab=call0812);
%linkyear(yr=2009,pnum=13,cnum=20,pmem=,cmem=CALL0912.xpt,ctab=call0912);
%linkyear(yr=2010,pnum=14,cnum=21,pmem=,cmem=CALL1012.xpt,ctab=call1012);

/* Apply the published Cochran finite-population formula and declared sample-year or lag-year screens. */
%macro bankyear(yr=);
  proc sql;
    create table work.bkyraw&yr as
    select &yr as year, d.parent_rssd as rssd,
           d.n_all, d.n_decided, d.n_action13, d.n_denied,
           c.rssd as current_y9c_rssd, l.rssd as prior_y9c_rssd,
           c.assets as cur_assets, c.home_loans as cur_home, c.loans as cur_loans,
           c.cpi_avg as cur_cpiavg, c.cpi_dec as cur_cpidec,
           c.factor_avg as cur_factor_avg, c.factor_dec as cur_factor_dec,
           l.assets as lag_assets, l.home_loans as lag_home, l.loans as lag_loans,
           l.tr_asset as lag_tr_asset, l.afs_asset as lag_afs_asset,
           l.htm_asset as lag_htm_asset, l.npl_num as lag_npl_num,
           l.gain_sec as lag_gain_sec, l.net_income as lag_net_income,
           l.loan_income as lag_loan_income, l.tier1 as lag_tier1,
           l.core_dep as lag_core_dep, l.wholesale as lag_wholesale,
           l.cpi_avg as lag_cpiavg, l.cpi_dec as lag_cpidec,
           l.factor_avg as lag_factor_avg, l.factor_dec as lag_factor_dec,
           l2.assets as lag2_assets, l2.wholesale as lag2_wholesale,
           gc.n_growth as cur_n_growth, gc.max_growth as cur_max_growth,
           gl.n_growth as lag_n_growth, gl.max_growth as lag_max_growth
      from work.den&yr d
      left join work.fin c on c.rssd=d.parent_rssd and c.yr=&yr
      left join work.fin l on l.rssd=d.parent_rssd and l.yr=&yr-1
      left join work.fin l2 on l2.rssd=d.parent_rssd and l2.yr=&yr-2
      left join work.growth_year gc on gc.rssd=d.parent_rssd and gc.yr=&yr
      left join work.growth_year gl on gl.rssd=d.parent_rssd and gl.yr=&yr-1;
  quit;
  data work.bky&yr;
    set work.bkyraw&yr;
    p_all=.; p_dec=.; p_13=.; target_main=0; target_dec=0; target_13=0;
    if n_all>0 then do;
      p_all=n_denied/n_all;
      n0=1.96**2*p_all*(1-p_all)/0.01**2;
      if n0>0 then target_main=min(n_all,ceil(n0/(1+(n0-1)/n_all)));
    end;
    if n_decided>0 then do;
      p_dec=n_denied/n_decided;
      n0=1.96**2*p_dec*(1-p_dec)/0.01**2;
      if n0>0 then target_dec=min(n_decided,ceil(n0/(1+(n0-1)/n_decided)));
    end;
    if n_action13>0 then do;
      p_13=n_denied/n_action13;
      n0=1.96**2*p_13*(1-p_13)/0.01**2;
      if n0>0 then target_13=min(n_action13,ceil(n0/(1+(n0-1)/n_action13)));
    end;
    screen_main=0; screen_lag=0;
    cpi_app_avg_factor=cur_factor_avg; cpi_app_dec_factor=cur_factor_dec;
    if not missing(cur_assets) and not missing(cur_home) and not missing(cur_loans) and cur_loans>0 and
       not missing(cur_factor_avg) and cur_assets*cur_factor_avg>=500000 and
       cur_home/cur_loans>=0.25 and cur_n_growth=4 and cur_max_growth<=0.10 then screen_main=1;
    if not missing(lag_assets) and not missing(lag_home) and not missing(lag_loans) and lag_loans>0 and
       not missing(lag_factor_avg) and lag_assets*lag_factor_avg>=500000 and
       lag_home/lag_loans>=0.25 and lag_n_growth=4 and lag_max_growth<=0.10 then screen_lag=1;
    ok_main=(screen_main=1 and target_main>=200);
    ok_dec=(screen_main=1 and target_dec>=200);
    ok_13=(screen_main=1 and target_13>=200);
    ok_lag=(screen_lag=1 and target_main>=200);
    avg_lag_assets=(lag_assets+lag2_assets)/2;
    if not missing(lag_tr_asset) and not missing(lag_assets) and lag_assets>0 then tradefv=lag_tr_asset/lag_assets;
    if not missing(lag_afs_asset) and not missing(lag_assets) and lag_assets>0 then afsfv=lag_afs_asset/lag_assets;
    if not missing(lag_htm_asset) and not missing(lag_assets) and lag_assets>0 then htmbv=lag_htm_asset/lag_assets;
    loaninc=lag_loan_income;
    if not missing(lag_npl_num) and not missing(lag_loans) and lag_loans>0 then npl=lag_npl_num/lag_loans;
    if not missing(lag_gain_sec) and not missing(avg_lag_assets) and avg_lag_assets>0 then realized_sec=lag_gain_sec/avg_lag_assets;
    if not missing(lag_net_income) and not missing(lag_gain_sec) and not missing(avg_lag_assets) and avg_lag_assets>0 then
      realized_nonsec=(lag_net_income-lag_gain_sec)/avg_lag_assets;
    if not missing(lag_core_dep) and not missing(lag_assets) and lag_assets>0 then coredep=lag_core_dep/lag_assets;
    if not missing(lag_wholesale) and not missing(lag2_wholesale) and not missing(avg_lag_assets) and avg_lag_assets>0 then
      wsf_growth=(lag_wholesale-lag2_wholesale)/avg_lag_assets;
    tier1=lag_tier1;
    if not missing(lag_assets) and lag_assets>0 then do;
      if not missing(lag_cpiavg) then banksize_avg=log(lag_assets*1000*(&cpi2006avg/lag_cpiavg));
      if not missing(lag_cpidec) then banksize_dec=log(lag_assets*1000*(&cpi2006dec/lag_cpidec));
    end;
    keep year rssd n_all n_decided n_action13 n_denied current_y9c_rssd prior_y9c_rssd p_all p_dec p_13 target_main target_dec target_13
         screen_main screen_lag ok_main ok_dec ok_13 ok_lag cpi_app_avg_factor cpi_app_dec_factor cur_assets cur_home cur_loans cur_max_growth cur_n_growth
         lag_assets lag_home lag_loans lag_max_growth lag_n_growth tradefv afsfv htmbv loaninc npl realized_sec
         realized_nonsec coredep wsf_growth tier1 banksize_avg banksize_dec;
  run;
  proc sql;
    create table work.bkysummary&yr as
    select year, count(*) as linked_bhc_years,
           sum(not missing(current_y9c_rssd)) as current_y9c_matched_bhc_years,
           sum(missing(current_y9c_rssd)) as current_y9c_unmatched_bhc_years,
           sum(not missing(prior_y9c_rssd)) as prior_y9c_matched_bhc_years,
           sum(missing(prior_y9c_rssd)) as prior_y9c_unmatched_bhc_years,
           sum(screen_main) as sample_year_screen,
           sum(screen_lag) as lag_year_screen,
           sum(ok_main) as main_eligible_strata,
           sum(ok_dec) as decided_eligible_strata,
           sum(ok_13) as action13_eligible_strata,
           sum(ok_lag) as lag_eligible_strata,
           sum(target_main*ok_main) as main_target_n,
           sum(target_dec*ok_dec) as decided_target_n,
           sum(target_13*ok_13) as action13_target_n,
           sum(target_main*ok_lag) as lag_target_n
      from work.bky&yr group by year;
  quit;
%mend;

/* A hash tally keeps the first LAR pass at aggregate bank-year counts. */
%macro countlar(yr=,num=,member=);
  filename larc zip "%sysget(ACCTREPL_INPUT_&num)" member="&member";
  data work.rawcounts&yr;
    length rec $80 respondent $10 agency $1 lender $11 action $1 parent_rssd 8 rc 8;
    retain raw_rows bad_year act1 act2 act3 act4 act5 act6 act_other linked_proposals unlinked_proposals 0;
    if _n_=1 then do;
      call streaminit(20261225+&yr);
      declare hash link(dataset:"work.link&yr");
      link.defineKey('lender'); link.defineData('parent_rssd'); link.defineDone();
      declare hash den();
      den.defineKey('parent_rssd');
      den.defineData('parent_rssd','n_all','n_decided','n_action13','n_denied');
      den.defineDone();
    end;
    infile larc lrecl=82 termstr=crlf truncover end=eof;
    input rec $char80.;
    raw_rows+1;
    appl_year=input(substr(rec,1,4),??4.);
    if appl_year ne &yr then bad_year+1;
    respondent=substr(rec,5,10); agency=substr(rec,15,1); lender=cat(respondent,agency);
    action=substr(rec,24,1);
    if action='1' then act1+1;
    else if action='2' then act2+1;
    else if action='3' then act3+1;
    else if action='4' then act4+1;
    else if action='5' then act5+1;
    else if action='6' then act6+1;
    else act_other+1;
    if action in ('1','2','3','4','5') then do;
      parent_rssd=.;
      if link.find()=0 then do;
        linked_proposals+1;
        if den.find() ne 0 then do; n_all=0; n_decided=0; n_action13=0; n_denied=0; end;
        n_all+1;
        if action in ('1','2','3') then n_decided+1;
        if action in ('1','3') then n_action13+1;
        if action='3' then n_denied+1;
        rc=den.replace();
      end;
      else unlinked_proposals+1;
    end;
    if eof then do;
      rc=den.output(dataset:"work.den&yr");
      year=&yr;
      output;
    end;
    keep year raw_rows bad_year act1 act2 act3 act4 act5 act6 act_other linked_proposals unlinked_proposals;
  run;
  filename larc clear;
%mend;

/* First pass: count bank-year denominators. */
%countlar(yr=2004,num=1,member=u2004lar.public.dat);
%countlar(yr=2005,num=2,member=LARS.ULTIMATE.2005.DAT);
%countlar(yr=2006,num=3,member=LARS.ULTIMATE.2006.DAT);
%countlar(yr=2007,num=4,member=lars.ultimate.2007.dat);
%countlar(yr=2008,num=5,member=lars.ultimate.2008.dat);
%countlar(yr=2009,num=6,member=2009_Ultimate_PUBLIC_LAR.dat);
%countlar(yr=2010,num=7,member=Lars.ultimate.2010.dat);
%bankyear(yr=2004);
%bankyear(yr=2005);
%bankyear(yr=2006);
%bankyear(yr=2007);
%bankyear(yr=2008);
%bankyear(yr=2009);
%bankyear(yr=2010);

/* Second pass: one uniform priority per eligible proposal in original record order. */
%macro sampleyear(yr=,num=,member=);
  filename larc zip "%sysget(ACCTREPL_INPUT_&num)" member="&member";
  data work.cand&yr;
    length rec $80 respondent $10 agency $1 lender $11 action $1 msa $5 sex $1 race1 $1
           purpose $1 occupy $1
           parent_rssd rssd 8 recordno 8 u 8;
    if 0 then set work.bky&yr(keep=rssd target_main target_dec target_13 ok_main ok_dec ok_13 ok_lag
                              tradefv afsfv htmbv loaninc npl realized_sec realized_nonsec coredep wsf_growth
                              tier1 banksize_avg banksize_dec cpi_app_avg_factor cpi_app_dec_factor);
    if _n_=1 then do;
      call streaminit(20261225+&yr);
      declare hash link(dataset:"work.link&yr");
      link.defineKey('lender'); link.defineData('parent_rssd'); link.defineDone();
      declare hash bk(dataset:"work.bky&yr");
      bk.defineKey('rssd');
      bk.defineData('target_main','target_dec','target_13','ok_main','ok_dec','ok_13','ok_lag',
                    'tradefv','afsfv','htmbv','loaninc','npl','realized_sec','realized_nonsec',
                    'coredep','wsf_growth','tier1','banksize_avg','banksize_dec',
                    'cpi_app_avg_factor','cpi_app_dec_factor');
      bk.defineDone();
    end;
    infile larc lrecl=82 termstr=crlf truncover end=eof;
    input rec $char80.;
    recordno=_n_;
    if substr(rec,1,4)="&yr" then do;
      action=substr(rec,24,1);
      if action in ('1','2','3','4','5') then do;
        respondent=substr(rec,5,10); agency=substr(rec,15,1); lender=cat(respondent,agency);
        parent_rssd=.;
        if link.find()=0 then do;
          rssd=parent_rssd;
          if bk.find()=0 and (ok_main or ok_dec or ok_13 or ok_lag) then do;
            yr=&yr;
            msa=substr(rec,25,5);
            purpose=substr(rec,17,1); occupy=substr(rec,18,1);
            amount_raw=input(substr(rec,19,5),??5.);
            sex=substr(rec,42,1); income_raw=input(substr(rec,44,4),??4.);
            race1=substr(rec,57,1);
            if amount_raw<=0 then amount_raw=.;
            if income_raw<=0 or income_raw>=9999 then income_raw=.;
            cpi_avg_factor=cpi_app_avg_factor;
            cpi_dec_factor=cpi_app_dec_factor;
            if not missing(income_raw) and cpi_avg_factor>0 then do;
              ln_income_avg=log(income_raw*cpi_avg_factor);
              ln_income_dec=log(income_raw*cpi_dec_factor);
            end;
            if not missing(amount_raw) and cpi_avg_factor>0 then do;
              ln_amount_avg=log(amount_raw*cpi_avg_factor);
              ln_amount_dec=log(amount_raw*cpi_dec_factor);
            end;
            u=rand('uniform');
            output;
          end;
        end;
      end;
    end;
    keep yr recordno rssd action msa purpose occupy amount_raw income_raw sex race1 u
         target_main target_dec target_13 ok_main ok_dec ok_13 ok_lag cpi_avg_factor cpi_dec_factor
         ln_income_avg ln_income_dec ln_amount_avg ln_amount_dec tradefv afsfv htmbv loaninc npl
         realized_sec realized_nonsec coredep wsf_growth tier1 banksize_avg banksize_dec;
  run;
  filename larc clear;
  /* Uniform scores are assigned in input order to all matching proposals in a second pass. */
%mend;

%sampleyear(yr=2004,num=1,member=u2004lar.public.dat);
%sampleyear(yr=2005,num=2,member=LARS.ULTIMATE.2005.DAT);
%sampleyear(yr=2006,num=3,member=LARS.ULTIMATE.2006.DAT);
%sampleyear(yr=2007,num=4,member=lars.ultimate.2007.dat);
%sampleyear(yr=2008,num=5,member=lars.ultimate.2008.dat);
%sampleyear(yr=2009,num=6,member=2009_Ultimate_PUBLIC_LAR.dat);
%sampleyear(yr=2010,num=7,member=Lars.ultimate.2010.dat);

%macro drawyear(yr=);
  proc sort data=work.cand&yr out=work.sortall&yr; by rssd u recordno; run;
  data work.keysall&yr;
    set work.sortall&yr;
    by rssd;
    retain rank_all;
    if first.rssd then rank_all=0;
    rank_all+1;
    s_main=(ok_main=1 and rank_all<=target_main);
    s_lag=(ok_lag=1 and rank_all<=target_main);
    if s_main or s_lag then output;
    keep yr recordno s_main s_lag;
  run;
  proc sort data=work.cand&yr(where=(action in ('1','2','3'))) out=work.sortdec&yr;
    by rssd u recordno;
  run;
  data work.keysdec&yr;
    set work.sortdec&yr;
    by rssd;
    retain rank_dec;
    if first.rssd then rank_dec=0;
    rank_dec+1;
    s_dec=(ok_dec=1 and rank_dec<=target_dec);
    if s_dec then output;
    keep yr recordno s_dec;
  run;
  proc sort data=work.cand&yr(where=(action in ('1','3'))) out=work.sort13&yr;
    by rssd u recordno;
  run;
  data work.keys13&yr;
    set work.sort13&yr;
    by rssd;
    retain rank_13;
    if first.rssd then rank_13=0;
    rank_13+1;
    s_13=(ok_13=1 and rank_13<=target_13);
    if s_13 then output;
    keep yr recordno s_13;
  run;
  proc sort data=work.keysall&yr; by yr recordno; run;
  proc sort data=work.keysdec&yr; by yr recordno; run;
  proc sort data=work.keys13&yr; by yr recordno; run;
  data work.flags&yr;
    merge work.keysall&yr work.keysdec&yr work.keys13&yr;
    by yr recordno;
    if missing(s_main) then s_main=0;
    if missing(s_lag) then s_lag=0;
    if missing(s_dec) then s_dec=0;
    if missing(s_13) then s_13=0;
    if s_main or s_lag or s_dec or s_13 then output;
  run;
  proc sort data=work.cand&yr out=work.candorder&yr; by yr recordno; run;
  data work.final&yr;
    merge work.candorder&yr(in=incand) work.flags&yr(in=inflag);
    by yr recordno;
    if incand and inflag;
    keep yr recordno rssd action msa purpose occupy amount_raw income_raw sex race1
         ln_income_avg ln_income_dec ln_amount_avg ln_amount_dec cpi_avg_factor cpi_dec_factor
         tradefv afsfv htmbv loaninc npl realized_sec realized_nonsec coredep wsf_growth tier1
         banksize_avg banksize_dec s_main s_dec s_13 s_lag;
  run;
  proc sql;
    create table work.selectedsummary&yr as
    select yr as year,
           sum(s_main) as main_proposals,
           sum(s_main and action='1') as main_originated,
           sum(s_main and action='2') as main_approved_not_taken,
           sum(s_main and action='3') as main_denied,
           sum(s_main and action='4') as main_withdrawn,
           sum(s_main and action='5') as main_incomplete,
           sum(s_dec) as decided_denominator_proposals,
           sum(s_13) as origination_denial_proposals,
           sum(s_lag) as lag_screen_proposals
      from work.final&yr group by yr;
  quit;
%mend;
%drawyear(yr=2004);
%drawyear(yr=2005);
%drawyear(yr=2006);
%drawyear(yr=2007);
%drawyear(yr=2008);
%drawyear(yr=2009);
%drawyear(yr=2010);

data work.final_sample;
  set work.final2004 work.final2005 work.final2006 work.final2007
      work.final2008 work.final2009 work.final2010;
  year=yr;
  drop yr;
  income_2006_avg=income_raw*cpi_avg_factor;
  income_2006_dec=income_raw*cpi_dec_factor;
  amount_2006_avg=amount_raw*cpi_avg_factor;
  amount_2006_dec=amount_raw*cpi_dec_factor;
  label s_main='Main draw from Action 1 to 5'
        s_dec='Action 1 to 3 denominator draw'
        s_13='Action 1 and 3 denominator draw'
        s_lag='Lag-year financial screen draw'
        income_2006_avg='Applicant income in annual-average 2006 dollars'
        amount_2006_avg='Mortgage amount in annual-average 2006 dollars';
run;
data "data/reg.sas7bdat"(compress=char);
  set work.final_sample;
run;

/* Aggregate construction and attrition checks; no application rows are printed or exported. */
data work.yearraw;
  set work.rawcounts2004 work.rawcounts2005 work.rawcounts2006 work.rawcounts2007
      work.rawcounts2008 work.rawcounts2009 work.rawcounts2010;
run;
data work.linkall;
  set work.linksummary2004 work.linksummary2005 work.linksummary2006 work.linksummary2007
      work.linksummary2008 work.linksummary2009 work.linksummary2010;
run;
data work.bkyall;
  set work.bkysummary2004 work.bkysummary2005 work.bkysummary2006 work.bkysummary2007
      work.bkysummary2008 work.bkysummary2009 work.bkysummary2010;
run;
data work.selectedall;
  set work.selectedsummary2004 work.selectedsummary2005 work.selectedsummary2006
      work.selectedsummary2007 work.selectedsummary2008 work.selectedsummary2009 work.selectedsummary2010;
run;
data work.panelauditall;
  set work.panelaudit2004 work.panelaudit2005 work.panelaudit2006 work.panelaudit2007
      work.panelaudit2008 work.panelaudit2009 work.panelaudit2010;
run;
data work.callauditall;
  set work.callaudit2004 work.callaudit2005 work.callaudit2006 work.callaudit2007
      work.callaudit2008 work.callaudit2009 work.callaudit2010;
run;
proc sql;
  create table work.bridgeaudit as
  select p.year, p.panel_rows, p.panel_lenders, p.duplicate_lender_keys,
         p.partially_unmatched_lender_keys, p.conflicting_parent_lender_keys,
         p.panel_rows_matched_to_call, p.panel_lenders_matched_to_call,
         p.panel_lenders_with_parent, c.call_id_groups, c.call_records,
         c.duplicate_call_id_groups, c.call_ids_without_primary_parent,
         c.call_ids_conflict_primary, c.call_ids_using_fallback_parent,
         c.call_ids_conflict_fallback,
         b.current_y9c_matched_bhc_years, b.current_y9c_unmatched_bhc_years,
         b.prior_y9c_matched_bhc_years, b.prior_y9c_unmatched_bhc_years,
         coalesce(f.q4_y9c_duplicate_id_groups,0) as q4_y9c_duplicate_id_groups,
         coalesce(f.q4_y9c_duplicate_records,0) as q4_y9c_duplicate_records,
         coalesce(q.q4_quarter_duplicate_id_groups,0) as q4_quarter_duplicate_id_groups,
         coalesce(q.q4_quarter_duplicate_records,0) as q4_quarter_duplicate_records
    from work.panelauditall p
    left join work.callauditall c on p.year=c.year
    left join work.bkyall b on p.year=b.year
    left join work.findupsum f on p.year=f.year
    left join work.qdup4sum q on p.year=q.year
   order by p.year;
quit;
proc export data=work.bridgeaudit outfile="tables/link_diagnostics_by_year.csv" dbms=csv replace;
  putnames=yes;
run;
proc sql;
  create table work.attrition as
  select r.year, r.raw_rows, r.bad_year,
         r.act1, r.act2, r.act3, r.act4, r.act5, r.act6, r.act_other,
         r.linked_proposals, r.unlinked_proposals,
         l.panel_rows, l.call_matches, l.primary_parent, l.fallback_parent, l.parent_rows,
         b.linked_bhc_years, b.sample_year_screen, b.lag_year_screen,
         b.main_eligible_strata, b.decided_eligible_strata, b.action13_eligible_strata,
         b.lag_eligible_strata, b.main_target_n, b.decided_target_n, b.action13_target_n, b.lag_target_n,
         s.main_proposals, s.main_originated, s.main_approved_not_taken, s.main_denied,
         s.main_withdrawn, s.main_incomplete, s.decided_denominator_proposals,
         s.origination_denial_proposals, s.lag_screen_proposals
    from work.yearraw r
    left join work.linkall l on r.year=l.year
    left join work.bkyall b on r.year=b.year
    left join work.selectedall s on r.year=s.year
   order by r.year;
quit;
proc export data=work.attrition outfile="tables/sample_attrition_by_year.csv" dbms=csv replace;
  putnames=yes;
run;
proc sql;
  select sum(raw_rows) as observed_lar_records,
         sum(act1+act2+act3+act4+act5) as proposals_action_1_to_5,
         sum(act1+act2+act3) as decided_action_1_to_3,
         sum(act3) as denied_action_3,
         sum(act4+act5) as censored_action_4_or_5,
         sum(main_proposals) as selected_main_proposals,
         sum(main_denied) as selected_main_denials
    from work.attrition;
quit;
