options errorabend mprint mlogic symbolgen;

data _null_;
  length v $32 p $2048;
  do i=1 to 7;
    v=cats('ACCTREPL_INPUT_',i);
    p=sysget(strip(v));
    if missing(p) or fileexist(p)=0 then do;
      put "ERROR: An assigned Compustat, CRSP, CCM, or RISK input did not resolve.";
      abort abend;
    end;
  end;
  p=sysget('ACCTREPL_INPUT_9');
  if missing(p) or fileexist(p)=0 then do;
    put "ERROR: The assigned local four-form frame did not resolve.";
    abort abend;
  end;
  if missing(sysget('ACCTREPL_LM10X')) then do;
    put "ERROR: The assigned LM10X root did not resolve.";
    abort abend;
  end;
  put "NOTE: Preflight passed for seven native tables, the four-form frame, and the LM10X root.";
run;
%let input1=%sysget(ACCTREPL_INPUT_1);
%let input2=%sysget(ACCTREPL_INPUT_2);
%let input3=%sysget(ACCTREPL_INPUT_3);
%let input4=%sysget(ACCTREPL_INPUT_4);
%let input5=%sysget(ACCTREPL_INPUT_5);
%let input6=%sysget(ACCTREPL_INPUT_6);
%let input7=%sysget(ACCTREPL_INPUT_7);
%let dir1=%sysfunc(tranwrd(%superq(input1),%str(/funda.sas7bdat),));
%let dir2=%sysfunc(tranwrd(%superq(input2),%str(/wrds_segmerged.sas7bdat),));
%let dir3=%sysfunc(tranwrd(%superq(input3),%str(/company.sas7bdat),));
%let dir4=%sysfunc(tranwrd(%superq(input4),%str(/dsf.sas7bdat),));
%let dir5=%sysfunc(tranwrd(%superq(input5),%str(/dsenames.sas7bdat),));
%let dir6=%sysfunc(tranwrd(%superq(input6),%str(/ccmxpf_linktable.sas7bdat),));
%let dir7=%sysfunc(tranwrd(%superq(input7),%str(/directors.sas7bdat),));
libname comp "&dir1" access=readonly;
libname cmpco "&dir3" access=readonly;
libname compseg "&dir2" access=readonly;
data _null_;
  if symget('dir4') ne symget('dir5') then do;
    put "ERROR: Assigned CRSP inputs do not share the cataloged stock library.";
    abort abend;
  end;
run;
libname crsp "&dir4" access=readonly;
libname ccm "&dir6" access=readonly;
libname risk "&dir7" access=readonly;
libname out "data";

/* Annual records.  Keep the full 20-year history needed by Appendix pp. 50–51. */
data funda_all;
  set comp.funda(keep=gvkey datadate fyear fyr at sale capx ppent oancf ebit ceq seq lt dlc dltt
      dltis dltr dlcch pstk pstkrv csho che xrd intan dvc sstk prstkc sich cik indfmt consol popsrc datafmt curcd);
  where upcase(indfmt)='INDL' and upcase(consol)='C' and upcase(popsrc)='D'
        and upcase(datafmt)='STD' and fyear between 1974 and 2001;
  fyear=input(strip(put(fyear,best12.)),best12.);
  if not missing(gvkey) and not missing(fyear) and not missing(datadate);
run;
proc sql;
  title "Funda currency support before the USD population screen";
  select upcase(strip(curcd)) as currency,count(*) as annual_records,
         min(fyear) as first_fyear,max(fyear) as last_fyear
  from funda_all group by calculated currency order by calculated currency;
  title;
quit;
proc sql;
  title "U.S. company Funda currency support";
  select upcase(strip(f.curcd)) as currency,count(*) as annual_records,
         min(f.fyear) as first_fyear,max(f.fyear) as last_fyear
  from funda_all as f inner join cmpco.company as c on f.gvkey=c.gvkey
  where upcase(strip(c.fic))='USA'
  group by calculated currency order by calculated currency;
  title;
quit;
proc sql;
  create table ccy_adopt as
  select distinct f.gvkey,case when f.fyr=12 then 1998 else 1999 end as adopt_year
  from funda_all as f inner join cmpco.company as c on f.gvkey=c.gvkey
  where f.fyear=1998 and not missing(f.fyr) and upcase(strip(c.fic))='USA';
  create table ccy_window0 as
  select a.gvkey,a.adopt_year,f.fyear,upcase(strip(f.curcd)) as source_currency length=8
  from ccy_adopt as a inner join funda_all as f
    on a.gvkey=f.gvkey and f.fyear between a.adopt_year-2 and a.adopt_year+1
  inner join cmpco.company as c on f.gvkey=c.gvkey
  where upcase(strip(c.fic))='USA';
  create table ccy_window1 as
  select gvkey,adopt_year,fyear,count(*) as nrows,
         count(distinct source_currency) as ncurr,min(source_currency) as source_currency length=8
  from ccy_window0 group by gvkey,adopt_year,fyear;
  create table ccy_window as
  select *,case when ncurr=0 then 'MISSING' when ncurr>1 then 'MULTIPLE'
                else source_currency end as currency length=8
  from ccy_window1;
  title "U.S. adoption-window currency keys before the USD screen";
  select currency,count(*) as firm_year_keys,count(distinct gvkey) as firms,
         min(fyear) as first_fyear,max(fyear) as last_fyear
  from ccy_window group by currency order by currency;
quit;
proc sort data=ccy_window; by gvkey adopt_year fyear; run;
data ccy_switch;
  length prev_currency $8;
  set ccy_window;
  by gvkey adopt_year fyear;
  retain prev_fyear prev_currency prev_ncurr;
  if first.adopt_year then call missing(prev_fyear,prev_currency,prev_ncurr);
  currency_pair_observed=0;
  currency_switch=0;
  if ncurr=1 and prev_ncurr=1 and fyear=prev_fyear+1 then do;
    currency_pair_observed=1;
    if currency ne prev_currency then currency_switch=1;
  end;
  prev_fyear=fyear; prev_currency=currency; prev_ncurr=ncurr;
run;
proc sql;
  title "Consecutive fiscal-year currency switches in U.S. adoption windows";
  select adopt_year,sum(currency_pair_observed) as adjacent_single_currency_pairs,
         sum(currency_switch) as observed_switches,
         count(distinct case when currency_pair_observed=1 then gvkey else '' end) as paired_firms,
         count(distinct case when currency_switch=1 then gvkey else '' end) as switching_firms
  from ccy_switch group by adopt_year order by adopt_year;
  title;
quit;
data funda0; set funda_all; where upcase(curcd)='USD'; run;

proc sql;
  create table funda as
  select f.*, c.fic, input(strip(c.sic),best12.) as comp_sic
  from funda0 as f inner join cmpco.company as c on f.gvkey=c.gvkey
  where upcase(strip(c.fic))='USA';
quit;
proc sql;
  create table funda_key_count as
  select gvkey,fyear,count(*) as nrows from funda group by gvkey,fyear;
  create table funda_u as
  select f.* from funda as f inner join funda_key_count as n
    on f.gvkey=n.gvkey and f.fyear=n.fyear where n.nrows=1;
  select count(*) as ambiguous_gvkey_fyear_keys from funda_key_count where nrows>1;
quit;
proc sort data=funda_u; by gvkey fyear; run;

data funda_hist;
  set funda_u;
  by gvkey fyear;
  retain prev_fy prev_at prev_capx prev_fyr prev_date;
  if first.gvkey then call missing(prev_fy,prev_at,prev_capx,prev_fyr,prev_date);
  begin_at=.; capx_lag=.; fyear_start=.; fyr_stable=0;
  if not missing(prev_fy) and fyear=prev_fy+1 then do;
    begin_at=prev_at;
    capx_lag=prev_capx;
    fyr_stable=(fyr=prev_fyr);
    fyear_start=prev_date+1;
  end;
  else if not missing(datadate) and not missing(fyr) then
    fyear_start=intnx('month',datadate,-12,'same')+1;
  prev_fy=fyear; prev_at=at; prev_capx=capx; prev_fyr=fyr; prev_date=datadate;
  sic1=floor(comp_sic/1000); sic2=floor(comp_sic/100); sic3=floor(comp_sic/10); sic4=comp_sic;
  sich2=floor(sich/100); sich3=floor(sich/10); sich4=sich;
  if comp_sic<=0 then call missing(sic1,sic2,sic3,sic4);
  if sich<=0 then call missing(sich2,sich3,sich4);
run;

/* Exact source-date BUSSEG rows and article's named-row exclusions. */
data seg0;
  set compseg.wrds_segmerged(keep=gvkey datadate srcdate stype sid snms sales ias capxs ops sics1 curcds);
  where upcase(strip(stype))='BUSSEG' and srcdate=datadate
        and datadate between '31DEC1973'd and '31DEC2001'd;
  segsic=input(strip(sics1),best12.);
  sic_invalid=(missing(segsic) or segsic<100 or segsic>9999);
  if sic_invalid then call missing(segsic);
  name_u=upcase(strip(snms));
  if prxmatch('/^(ELIMINATION|UNALLOCATED|RECONCILIATION|RECONCILING|INTRA-GROUP|NOT CLASSIFIED)/',name_u) then delete;
  if prxmatch('/^(OTHER|ALL OTHER|GENERAL CORPORATE|CORP|CORPORATE)/',name_u)
     and (missing(segsic) or sales<0 or ias<0 or capxs<0) then delete;
run;
proc sql;
  title "BUSSEG SIC and segment-currency support before complete-row screens";
  select sum(sic_invalid) as missing_or_invalid_sic_rows,
         count(*)-sum(sic_invalid) as valid_sic_rows
  from seg0;
  select upcase(strip(curcds)) as segment_currency,count(*) as segment_rows
  from seg0 group by calculated segment_currency order by calculated segment_currency;
  title;
quit;

proc sql;
  create table seg_by_year as
  select f.gvkey,f.fyear,f.datadate,f.fyr,f.cik,f.at,f.sale,f.capx,f.ppent,f.ebit,f.dltt,f.dlc,f.pstk,f.pstkrv,
         f.ceq,f.oancf,f.che,f.xrd,f.intan,f.dvc,f.sstk,f.prstkc,f.dltis,f.dltr,f.dlcch,
         f.comp_sic,f.sich,f.sic2,f.sic3,f.sic4,f.sich2,f.sich3,f.sich4,
         s.sid,s.snms,s.sales as seg_sales,s.ias as seg_assets,s.capxs as seg_capx,s.ops as seg_ops,s.segsic,s.curcds as seg_curcd,f.curcd,
         sum(s.sales) as seg_sales_sum, sum(s.ias) as seg_assets_sum
  from funda_hist as f inner join seg0 as s
    on f.gvkey=s.gvkey and f.datadate=s.datadate and f.datadate=s.srcdate
  group by f.gvkey,f.fyear,f.datadate,f.fyr,f.cik,f.at,f.sale,f.capx,f.ppent,f.ebit,f.dltt,f.dlc,f.pstk,f.pstkrv,
         f.ceq,f.oancf,f.che,f.xrd,f.intan,f.dvc,f.sstk,f.prstkc,f.dltis,f.dltr,f.dlcch,
         f.comp_sic,f.sich,f.sic2,f.sic3,f.sic4,f.sich2,f.sich3,f.sich4,f.curcd,
         s.sid,s.snms,s.sales,s.ias,s.capxs,s.ops,s.segsic,s.curcds;
quit;

/* Segment totals and row completeness at the firm-year key. */
proc sql;
  create table seg_tot as
  select gvkey,fyear,datadate,fyr,max(cik) as cik length=11,
         max(at) as at,max(sale) as sale,max(capx) as capx,max(ppent) as ppent,max(ebit) as ebit,
         max(comp_sic) as comp_sic,max(sich) as sich,max(sic2) as sic2,max(sic3) as sic3,max(sic4) as sic4,
         max(sich2) as sich2,max(sich3) as sich3,max(sich4) as sich4,
         count(*) as nrows,count(distinct sid) as nsid,
         sum(missing(seg_sales) or missing(seg_assets) or missing(seg_capx) or missing(segsic) or missing(seg_ops)
             or missing(seg_curcd) or upcase(strip(seg_curcd)) ne 'USD') as nmiss,
         sum(seg_sales) as sum_sales,sum(seg_assets) as sum_assets,sum(seg_capx) as sum_capx
  from seg_by_year group by gvkey,fyear,datadate,fyr;
  create table seg_clean as
  select a.*,b.nrows,b.nsid,b.nmiss,b.sum_sales,b.sum_assets,b.sum_capx,
         case when b.sum_sales>0 then a.sale/b.sum_sales else . end as sales_gross,
         case when b.sum_assets>0 then a.at/b.sum_assets else . end as assets_gross,
         case when b.sum_capx ne 0 then a.capx/b.sum_capx else . end as capx_gross
  from seg_by_year as a inner join seg_tot as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate
  where b.nsid>=2 and b.nmiss=0 and b.nrows=b.nsid and b.sum_sales>0 and b.sum_assets>0
    and b.sale>0 and b.at>0 and abs(b.sum_sales-b.sale)/b.sale<=0.01
    and abs(b.sum_assets-b.at)/b.at<=0.25;
quit;

/* Date-valid CCM link, independent market-value screen, then dated SIC/NCUSIP intersection. */
proc sql;
  create table link_options as
  select distinct f.gvkey,f.fyear,f.datadate,l.lpermno as permno
  from funda_hist as f inner join ccm.ccmxpf_linktable as l on f.gvkey=l.gvkey
  where l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    and (missing(l.linkdt) or l.linkdt<=f.datadate)
    and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
    and not missing(l.lpermno);
  create table link_unique as
  select gvkey,fyear,count(distinct permno) as nperm
  from link_options group by gvkey,fyear having calculated nperm=1;
  create table market_value_options as
  select l.gvkey,l.fyear,l.datadate,l.permno,d.date,d.prc,d.shrout,d.ret
  from link_options as l inner join link_unique as u on l.gvkey=u.gvkey and l.fyear=u.fyear
    inner join crsp.dsf as d on l.permno=d.permno and d.date<=l.datadate and d.date>=l.datadate-7
  where not missing(d.prc) and abs(d.prc)>0 and not missing(d.shrout) and d.shrout>0;
  create table market_value_topdate as
  select gvkey,fyear,max(date) as topdate
  from market_value_options group by gvkey,fyear;
  create table market_value_top as
  select distinct m.* from market_value_options as m inner join market_value_topdate as t
    on m.gvkey=t.gvkey and m.fyear=t.fyear and m.date=t.topdate;
  create table market_value as
  select gvkey,fyear,datadate,permno,date as mktdate,prc,shrout,ret,
         abs(prc)*shrout/1000 as mktval
  from market_value_top;
  create table market_name_options as
  select m.*,n.siccd,n.ncusip
  from market_value as m inner join crsp.dsenames as n
    on m.permno=n.permno and n.namedt<=m.mktdate and n.nameendt>=m.mktdate;
  create table market_name_counts as
  select gvkey,fyear,count(distinct siccd) as n_sic,count(distinct ncusip) as n_ncusip
  from market_name_options group by gvkey,fyear;
  create table market_unique as
  select distinct m.* from market_name_options as m inner join market_name_counts as c
    on m.gvkey=c.gvkey and m.fyear=c.fyear
  where c.n_sic=1 and c.n_ncusip=1 and not missing(m.ncusip) and not missing(m.siccd);
quit;
proc sort data=market_unique; by gvkey fyear; run;
data market;
  set market_unique;
  siccd2=floor(siccd/100); siccd3=floor(siccd/10); siccd4=siccd;
  if siccd<=0 then call missing(siccd2,siccd3,siccd4);
  if mktval<=0 then call missing(mktval);
run;

/* Contemporaneous classification: compare (SID,SIC) sets at adoption-1 and adoption. */
proc sql;
  create table adoption_firms as
  select distinct gvkey,case when fyr=12 then 1998 else 1999 end as adopt_year
  from funda_hist where fyear=1998 and not missing(fyr);
  create table adoption_pairs as
  select distinct a.gvkey,a.adopt_year,s.fyear,s.sid,s.segsic
  from adoption_firms as a inner join seg_clean as s
    on a.gvkey=s.gvkey and (s.fyear=a.adopt_year-1 or s.fyear=a.adopt_year)
  where not missing(s.sid) and not missing(s.segsic);
  create table class_stats as
  select a.gvkey,a.adopt_year,
    sum(case when c.fyear=a.adopt_year and not exists
      (select 1 from adoption_pairs as p where p.gvkey=c.gvkey and p.fyear=a.adopt_year-1 and p.sid=c.sid and p.segsic=c.segsic)
      then 1 else 0 end) as new_pairs,
    sum(case when c.fyear=a.adopt_year and not exists
      (select 1 from adoption_pairs as p where p.gvkey=c.gvkey and p.fyear=a.adopt_year-1 and p.segsic=c.segsic)
      then 1 else 0 end) as new_sic,
    sum(case when c.fyear=a.adopt_year and not exists
      (select 1 from adoption_pairs as p where p.gvkey=c.gvkey and p.fyear=a.adopt_year-1 and p.sid=c.sid)
      then 1 else 0 end) as new_sid
  from adoption_firms as a inner join adoption_pairs as c
    on a.gvkey=c.gvkey and c.fyear=a.adopt_year
  group by a.gvkey,a.adopt_year;
  create table class as
  select a.gvkey,a.adopt_year,
    case when not missing(n0.nprev) and not missing(n1.ncur) and n0.nprev>=2 and n1.ncur>=2
               and not missing(c.new_pairs) and not missing(c.new_sic) and c.new_pairs>0 and c.new_sic>0 then 1
         when not missing(n0.nprev) and not missing(n1.ncur) and n0.nprev>=2 and n1.ncur>=2 then 0 else . end as change_primary,
    case when not missing(n0.nprev) and not missing(n1.ncur) and n0.nprev>=2 and n1.ncur>=2
               and not missing(c.new_sid) and c.new_sid>0 then 1
         when not missing(n0.nprev) and not missing(n1.ncur) and n0.nprev>=2 and n1.ncur>=2 then 0 else . end as change_sidonly
  from adoption_firms as a left join class_stats as c on a.gvkey=c.gvkey and a.adopt_year=c.adopt_year
  left join (select gvkey,adopt_year,count(*) as nprev from adoption_pairs where fyear=adopt_year-1 group by gvkey,adopt_year) as n0
    on a.gvkey=n0.gvkey and a.adopt_year=n0.adopt_year
  left join (select gvkey,adopt_year,count(*) as ncur from adoption_pairs where fyear=adopt_year group by gvkey,adopt_year) as n1
    on a.gvkey=n1.gvkey and a.adopt_year=n1.adopt_year;
quit;

/* Original lag-year BUSSEG sums are exported with adoption-year numeric anchors. */
proc sql;
  create table orig_lag_sum as
  select c.gvkey,c.adopt_year,sum(o.seg_sales) as orig_sales,sum(o.seg_ops) as orig_ops,
         count(distinct o.sid) as orig_n
  from class as c left join seg_clean as o on c.gvkey=o.gvkey and o.fyear=c.adopt_year-1
  group by c.gvkey,c.adopt_year;
  create table adoption_names as
  select distinct s.gvkey,s.cik,c.adopt_year,s.datadate,s.sid,s.segsic as sic,s.snms as segment_name,
         s.seg_sales,s.seg_ops,s.seg_assets,s.seg_capx,o.orig_sales,o.orig_ops,o.orig_n
  from seg_clean as s inner join class as c on s.gvkey=c.gvkey and s.fyear=c.adopt_year
  left join orig_lag_sum as o on c.gvkey=o.gvkey and c.adopt_year=o.adopt_year
  where c.change_primary=1 and not missing(s.cik);
quit;
proc export data=adoption_names outfile="data/cho_adoption_candidates.csv" dbms=csv replace; run;

/* Smoke-test the exact Python pipe before the assigned filing text read. */
filename py_smoke pipe "python scripts/cho_restate.py --smoke";
data _null_;
  infile py_smoke truncover;
  input status $2.;
  if status ne 'OK' then do; put "ERROR: Python pipe smoke check failed."; abort abend; end;
  put "NOTE: Python pipe smoke check passed under the registered runner PATH.";
run;
filename py_smoke clear;

filename py_text pipe "python scripts/cho_restate.py";
data _null_;
  infile py_text truncover;
  input line $char400.;
  put line;
run;
filename py_text clear;

data restated;
  length gvkey $7 segment_name $256 accession $20;
  infile "data/cho_restate.csv" dsd firstobs=2 truncover lrecl=32767;
  input gvkey :$7. adopt_year period_year sid sic segment_name :$256. sales ops assets capx accession :$20.;
run;

/* Contamination check from p. 16: 1% of the restated lag-year sum, sales and earnings. */
proc sql;
  create table rest_lag_sum as
  select gvkey,adopt_year,sum(sales) as rest_sales,sum(ops) as rest_ops,count(*) as rest_n
  from restated where period_year=adopt_year-1 group by gvkey,adopt_year;
  create table pure_check as
  select c.gvkey,c.adopt_year,c.change_primary,c.change_sidonly,
         r.rest_sales,r.rest_ops,r.rest_n,o.orig_sales,o.orig_ops,o.orig_n
  from class as c left join rest_lag_sum as r on c.gvkey=r.gvkey and c.adopt_year=r.adopt_year
  left join orig_lag_sum as o on c.gvkey=o.gvkey and c.adopt_year=o.adopt_year;
  create table class_final as
  select c.*,p.rest_sales,p.rest_ops,p.orig_sales,p.orig_ops,p.rest_n,
    case when c.change_primary=1 and nmiss(p.rest_n,p.rest_sales,p.rest_ops,p.orig_sales,p.orig_ops)=0
          and p.rest_n>0 and p.rest_sales>0 and p.rest_ops ne 0
          and p.orig_sales>0 and p.orig_ops ne 0
          and abs(p.orig_sales-p.rest_sales)/abs(p.rest_sales)<=0.01
          and abs(p.orig_ops-p.rest_ops)/abs(p.rest_ops)<=0.01 then 1
         when c.change_primary=0 then 0 else . end as pure_status
  from class as c left join pure_check as p on c.gvkey=p.gvkey and c.adopt_year=p.adopt_year;
quit;

/* Build the actual firm-year panel; pre-years for change firms use the adoption filing's recast rows. */
proc sql;
  create table panel_firm as
  select f.*,m.permno,m.mktdate,m.prc,m.shrout,m.ret,m.siccd,m.siccd2,m.ncusip,m.mktval,
         c.change_primary,c.change_sidonly,c.pure_status,c.adopt_year,
         case when f.fyear>=c.adopt_year then 1 else 0 end as post131,
         (f.comp_sic>=4900 and f.comp_sic<=4999) as comp_utility,
         (f.comp_sic>=6000 and f.comp_sic<=6999) as comp_financial,
         (m.siccd>=4900 and m.siccd<=4999) as crsp_utility,
         (m.siccd>=6000 and m.siccd<=6999) as crsp_financial
  from funda_hist as f inner join market as m on f.gvkey=m.gvkey and f.fyear=m.fyear
  inner join class_final as c on f.gvkey=c.gvkey and f.fyear between 1996 and 2000
  where f.fyear between c.adopt_year-2 and c.adopt_year+1;
  create table panel_seg_comp as
  select p.*,s.sid,s.snms,s.segsic,s.seg_sales,s.seg_assets,s.seg_capx,s.seg_ops,
         s.sales_gross,s.assets_gross,s.capx_gross,
         s.seg_sales*s.sales_gross as gross_sales,
         s.seg_assets*s.assets_gross as gross_assets,
         s.seg_capx*s.capx_gross as gross_capx,
         0 as is_pre_change
  from panel_firm as p inner join seg_clean as s on p.gvkey=s.gvkey and p.fyear=s.fyear
  where p.change_primary=0 or p.fyear>=p.adopt_year;
  create table rest_tot as
  select gvkey,adopt_year,period_year,count(*) as nrows,count(distinct sid) as nsid,
         sum(missing(sales) or missing(ops) or missing(assets) or missing(capx)) as nmiss,
         sum(sales) as sum_sales,sum(assets) as sum_assets,sum(capx) as sum_capx
  from restated group by gvkey,adopt_year,period_year;
  create table panel_seg_restate0 as
  select p.*,r.sid,r.segment_name as snms,r.sic as segsic,
         r.sales as seg_sales,r.assets as seg_assets,r.capx as seg_capx,r.ops as seg_ops,
         t.nrows,t.nsid,t.nmiss,t.sum_sales,t.sum_assets,t.sum_capx
  from panel_firm as p inner join restated as r
    on p.gvkey=r.gvkey and p.adopt_year=r.adopt_year and p.fyear=r.period_year
  inner join rest_tot as t on r.gvkey=t.gvkey and r.adopt_year=t.adopt_year and r.period_year=t.period_year
  where p.change_primary=1 and p.pure_status=1 and p.fyear<p.adopt_year;
  create table panel_seg_restate as
  select *,seg_sales*sale/sum_sales as gross_sales,
         seg_assets*at/sum_assets as gross_assets,
         case when sum_capx ne 0 then seg_capx*capx/sum_capx else . end as gross_capx,
         . as sales_gross,. as assets_gross,. as capx_gross,1 as is_pre_change
  from panel_seg_restate0
  where nrows=nsid and nmiss=0 and sale>0 and at>0 and sum_sales>0 and sum_assets>0
    and abs(sum_sales-sale)/sale<=0.01 and abs(sum_assets-at)/at<=0.25;
  create table panel_seg as
  select c.gvkey,c.fyear,c.datadate,c.fyr,c.cik,c.at,c.sale,c.capx,c.ppent,c.oancf,c.ebit,c.ceq,c.seq,c.lt,c.dlc,c.dltt,c.dltis,c.dltr,c.dlcch,
         c.pstk,c.pstkrv,c.csho,c.che,c.xrd,c.intan,c.dvc,c.sstk,c.prstkc,c.sich,c.comp_sic,c.sic2,c.sic3,c.sic4,c.sich2,c.sich3,c.sich4,
         c.permno,c.mktdate,c.prc,c.shrout,c.ret,c.siccd,c.siccd2,c.ncusip,c.change_primary,c.change_sidonly,c.pure_status,c.adopt_year,c.post131,
         c.sid,c.snms,c.segsic,c.seg_sales,c.seg_assets,c.seg_capx,c.seg_ops,c.sales_gross,c.assets_gross,c.capx_gross,c.gross_sales,c.gross_assets,c.gross_capx,c.is_pre_change
  from panel_seg_comp as c
  union all
  select r.gvkey,r.fyear,r.datadate,r.fyr,r.cik,r.at,r.sale,r.capx,r.ppent,r.oancf,r.ebit,r.ceq,r.seq,r.lt,r.dlc,r.dltt,r.dltis,r.dltr,r.dlcch,
         r.pstk,r.pstkrv,r.csho,r.che,r.xrd,r.intan,r.dvc,r.sstk,r.prstkc,r.sich,r.comp_sic,r.sic2,r.sic3,r.sic4,r.sich2,r.sich3,r.sich4,
         r.permno,r.mktdate,r.prc,r.shrout,r.ret,r.siccd,r.siccd2,r.ncusip,r.change_primary,r.change_sidonly,r.pure_status,r.adopt_year,r.post131,
         r.sid,r.snms,r.segsic,r.seg_sales,r.seg_assets,r.seg_capx,r.seg_ops,r.sales_gross,r.assets_gross,r.capx_gross,r.gross_sales,r.gross_assets,r.gross_capx,r.is_pre_change
  from panel_seg_restate as r;
quit;

/* Single-segment q reference firms and narrowest SIC peer medians. */
proc sql;
  create table seg_count_q as
  select gvkey,fyear,max(sale) as sale,max(at) as at,max(comp_sic) as comp_sic,
         max(sic2) as sic2,max(sic3) as sic3,max(sic4) as sic4,
         count(*) as nrows,count(distinct sid) as nsid,
         sum(missing(seg_sales) or missing(seg_assets) or missing(segsic) or missing(seg_curcd)
             or upcase(strip(seg_curcd)) ne 'USD') as nmiss,
         sum(seg_sales) as sum_sales,sum(seg_assets) as sum_assets
  from seg_by_year group by gvkey,fyear;
  create table seg_count_hhi as
  select gvkey,fyear,max(sale) as sale,max(sic2) as sic2,
         count(*) as nrows,count(distinct sid) as nsid,
         sum(missing(seg_sales) or missing(segsic) or missing(seg_curcd) or upcase(strip(seg_curcd)) ne 'USD') as nmiss,
         sum(seg_sales) as sum_sales
  from seg_by_year group by gvkey,fyear;
  create table seg_count_all as
  select * from seg_count_q
  where nrows=nsid and nmiss=0 and nsid>=1 and sale>0 and at>0
    and sum_sales>0 and sum_assets>0 and abs(sum_sales-sale)/sale<=0.01
    and abs(sum_assets-at)/at<=0.25;
  create table q_single as
  select p.gvkey,p.fyear,p.sic4,p.sic3,p.sic2,p.sic1,p.mktval,p.at,p.dltt,p.dlc,p.pstkrv,p.pstk,p.pref,p.qsic
  from (select f.gvkey,f.fyear,f.sic4,f.sic3,f.sic2,f.sic1,m.mktval,f.at,f.dltt,f.dlc,f.pstkrv,f.pstk,
           case when not missing(f.pstkrv) then f.pstkrv else f.pstk end as pref,
           case when not missing(f.sic4) then f.sic4 else . end as qsic
        from funda_hist as f inner join market_value as m on f.gvkey=m.gvkey and f.fyear=m.fyear
        inner join seg_count_all as n on f.gvkey=n.gvkey and f.fyear=n.fyear
        where n.nsid=1 and f.at>0 and m.mktval>0) as p;
quit;
data q_single; set q_single;
  if nmiss(mktval,at,pref,dltt,dlc)=0 and at>0 then q=(mktval+pref+dltt+dlc)/at;
  if q<=0 then q=.;
run;
proc means data=q_single noprint nway;
  class fyear sic4; var q; output out=q4 n=n4 median=q4med;
run;
proc means data=q_single noprint nway;
  class fyear sic3; var q; output out=q3 n=n3 median=q3med;
run;
proc means data=q_single noprint nway;
  class fyear sic2; var q; output out=q2 n=n2 median=q2med;
run;
proc means data=q_single noprint nway;
  class fyear sic1; var q; output out=q1 n=n1 median=q1med;
run;

proc sql;
  create table seg_peer as
  select s.*,t.mktval,t.begin_at,t.capx_lag,t.fyr_stable,t.fyear_start,
         q4.n4,q4.q4med,q3.n3,q3.q3med,q2.n2,q2.q2med,q1.n1,q1.q1med
  from panel_seg as s inner join panel_firm as t on s.gvkey=t.gvkey and s.fyear=t.fyear
  left join q4 on s.fyear=q4.fyear and s.segsic=q4.sic4
  left join q3 on s.fyear=q3.fyear and floor(s.segsic/10)=q3.sic3
  left join q2 on s.fyear=q2.fyear and floor(s.segsic/100)=q2.sic2
  left join q1 on s.fyear=q1.fyear and floor(s.segsic/1000)=q1.sic1;
quit;
data seg_peer;
  set seg_peer;
  sic2_seg=floor(segsic/100);
  q_level=.;
  if n4>=5 then do; segq=q4med; q_level=4; end;
  else if n3>=5 then do; segq=q3med; q_level=3; end;
  else if n2>=5 then do; segq=q2med; q_level=2; end;
  else if n1>=5 then do; segq=q1med; q_level=1; end;
  else call missing(segq);
  if missing(segq) then call missing(sic2_seg);
run;
proc sql;
  title "Segment q peer tier selected by source SIC grouping";
  select q_level,count(*) as segment_rows,count(distinct gvkey) as firms
  from seg_peer group by q_level order by q_level;
  title;
quit;

/* Business-industry HHI: diversified businesses are BUSSEG rows; single firms use firm sales. */
proc sql;
  create table hhi_business as
  select s.fyear,floor(s.segsic/100) as sic2,s.seg_sales as sales
  from seg_by_year as s inner join seg_count_hhi as n on s.gvkey=n.gvkey and s.fyear=n.fyear
  where s.fyear between 1996 and 2000 and n.nsid>=2 and n.nrows=n.nsid and n.nmiss=0
    and n.sale>0 and n.sum_sales>0 and abs(n.sum_sales-n.sale)/n.sale<=0.01
    and s.seg_sales>0 and not missing(s.segsic)
    and not missing(s.seg_curcd) and upcase(strip(s.seg_curcd))='USD'
  union all
  select f.fyear,f.sic2,f.sale as sales
  from funda_hist as f inner join seg_count_hhi as n on f.gvkey=n.gvkey and f.fyear=n.fyear
  where f.fyear between 1996 and 2000 and n.nsid=1 and n.nrows=1 and n.nmiss=0
    and f.sale>0 and not missing(f.sic2);
  create table hhi as
  select fyear,sic2,sum(sales*sales)/(sum(sales)*sum(sales)) as hhi
  from hhi_business group by fyear,sic2;
quit;

/* Segment-level and firm-level controls. */
proc sql;
  create table seg_controls0 as
  select s.gvkey,s.fyear,s.adopt_year,s.change_primary,s.change_sidonly,s.pure_status,
         s.sid,s.segsic,s.is_pre_change,s.seg_assets,s.gross_assets,s.gross_sales,s.gross_capx,s.seg_ops,
         p.at,p.sale,p.capx,p.ppent,p.oancf,p.ebit,p.ceq,p.seq,p.lt,p.dlc,p.dltt,p.dltis,p.dltr,p.dlcch,
         p.pstk,p.pstkrv,p.sstk,p.prstkc,p.che,p.xrd,p.intan,p.dvc,p.mktval,p.sic2,p.sich2,p.siccd2,
         p.begin_at,p.capx_lag,p.fyr,p.fyr_stable,p.fyear_start,p.permno,p.ncusip
  from panel_seg as s inner join panel_firm as p on s.gvkey=p.gvkey and s.fyear=p.fyear;
  create table seg_one as
  select a.*,l.gross_assets as lag_seg_assets
  from seg_controls0 as a left join seg_controls0 as l
    on a.gvkey=l.gvkey and a.sid=l.sid and a.fyear=l.fyear+1;
quit;
data seg_one;
  set seg_one;
  seg_roa=.; if lag_seg_assets>0 and not missing(seg_ops) then seg_roa=seg_ops/lag_seg_assets;
run;
proc sql;
  create table seg_summary as
  select gvkey,fyear,adopt_year,change_primary,change_sidonly,pure_status,
         count(distinct sid) as nsegments,
         case when count(seg_roa)=count(*) and count(*)>=2 then max(seg_roa)-min(seg_roa) else . end as profitvar,
                 count(distinct floor(segsic/100)) as n_industry,
         sum(gross_assets) as aset_sum
  from seg_one group by gvkey,fyear,adopt_year,change_primary,change_sidonly,pure_status;
  create table seg_industry as
  select gvkey,fyear,adopt_year,change_primary,change_sidonly,pure_status,
                 floor(segsic/100) as sic2_seg,
         sum(gross_assets) as ind_assets
  from seg_one group by gvkey,fyear,adopt_year,change_primary,change_sidonly,pure_status,
         calculated sic2_seg;
  create table seg_hhi as
  select a.*,h.hhi
  from seg_industry as a left join hhi as h on a.fyear=h.fyear and a.sic2_seg=h.sic2;
quit;
proc sql;
  create table firm_seg_controls as
  select a.gvkey,a.fyear,a.adopt_year,a.change_primary,a.change_sidonly,a.pure_status,
    b.nsegments,b.profitvar,b.n_industry/b.nsegments as diversity,
    case when count(a.hhi)=count(*) then sum(a.ind_assets*a.hhi)/sum(a.ind_assets) else . end as concentration
  from seg_hhi as a inner join seg_summary as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.adopt_year=b.adopt_year
  group by a.gvkey,a.fyear,a.adopt_year,a.change_primary,a.change_sidonly,a.pure_status,
    b.nsegments,b.profitvar,b.n_industry;
quit;

/* Firm abnormal ROA histories; industry coefficients use only the prior 20 fiscal years. */
proc sql;
  create table roa0 as
  select f.gvkey,f.fyear,f.sic2,
         case when f.begin_at>0 then f.ebit/f.begin_at else . end as roa
  from funda_hist as f where f.fyear between 1975 and 2000 and f.sic2>0;
  create table sicmed as
  select sic2,fyear,median(roa) as medroa,count(roa) as n_roa
  from roa0 group by sic2,fyear;
  create table abnormal as
  select a.gvkey,a.fyear,a.sic2,a.roa,m.medroa,a.roa-m.medroa as x
  from roa0 as a left join sicmed as m on a.sic2=m.sic2 and a.fyear=m.fyear;
  create table abnormal_lag as
  select a.*,l.x as x_lag
  from abnormal as a left join abnormal as l on a.gvkey=l.gvkey and a.fyear=l.fyear+1;
  create table history_windows as
  select a.gvkey,a.fyear as histyear,t.targetyear,a.sic2,a.x,a.x_lag,
         case when a.x_lag<=0 then a.x_lag else 0 end as x_dn,
         case when a.x_lag>0 then a.x_lag else 0 end as x_dp
  from abnormal_lag as a inner join (select distinct fyear as targetyear from funda_hist where fyear between 1996 and 2000) as t
    on a.fyear>=t.targetyear-20 and a.fyear<=t.targetyear-1
  where not missing(a.x) and not missing(a.x_lag);
quit;
proc sort data=history_windows; by sic2 targetyear; run;
proc reg data=history_windows outest=speed_out noprint;
  by sic2 targetyear;
  model x=x_dn x_dp;
quit;
proc reg data=history_windows outest=persist_out noprint;
  by sic2 targetyear;
  model x=x_lag;
quit;
data speed_ind; set speed_out; speed=x_dp; keep sic2 targetyear speed; run;
data persist_ind; set persist_out; persist=x_lag; keep sic2 targetyear persist; run;
proc sql;
  create table segment_industry_controls as
  select a.gvkey,a.fyear,a.adopt_year,a.change_primary,a.change_sidonly,a.pure_status,
         case when count(s.speed)=count(*) then sum(a.ind_assets*s.speed)/sum(a.ind_assets) else . end as speed_raw,
         case when count(p.persist)=count(*) then sum(a.ind_assets*p.persist)/sum(a.ind_assets) else . end as persist_raw
  from seg_industry as a
  left join speed_ind as s on a.sic2_seg=s.sic2 and a.fyear=s.targetyear
  left join persist_ind as p on a.sic2_seg=p.sic2 and a.fyear=p.targetyear
  group by a.gvkey,a.fyear,a.adopt_year,a.change_primary,a.change_sidonly,a.pure_status;
quit;

/* Board meeting nearest to estimated opening date, with explicit alternatives. */
proc sql;
  create table board_name_options as
  select distinct p.gvkey,p.fyear,p.fyear_start,p.permno,
         substr(strip(n.ncusip),1,6) as cusip6 length=6
  from panel_firm as p inner join crsp.dsenames as n
    on p.permno=n.permno and n.namedt<=p.fyear_start and n.nameendt>=p.fyear_start
  where not missing(p.fyear_start) and not missing(n.ncusip);
  create table board_name_counts as
  select gvkey,fyear,count(distinct cusip6) as n_cusip
  from board_name_options group by gvkey,fyear;
  create table board_names as
  select a.* from board_name_options as a inner join board_name_counts as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear where c.n_cusip=1 and not missing(a.cusip6);
  create table board_links as
  select p.gvkey,p.fyear,p.fyear_start,p.permno,p.cusip6 as namecusip,
         r.meetingdate,r.legacy_director_id,r.classification
  from board_names as p inner join risk.directors as r on p.cusip6=r.cusip
  where not missing(r.legacy_director_id) and r.classification in ('I','E','L');
  create table board_dist as
  select *,abs(meetingdate-fyear_start) as gapdays,
         case when meetingdate<=fyear_start then 0 else 1 end as future
  from board_links;
  create table board_best0 as
  select gvkey,fyear,min(gapdays) as mingap
  from board_dist group by gvkey,fyear;
  create table board_best as
  select d.gvkey,d.fyear,b.mingap,min(d.future) as minfuture
  from board_dist as d inner join board_best0 as b
    on d.gvkey=b.gvkey and d.fyear=b.fyear and d.gapdays=b.mingap
  group by d.gvkey,d.fyear,b.mingap;
  create table board_pick as
  select a.* from board_dist as a inner join board_best as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.gapdays=b.mingap and a.future=b.minfuture;
  create table board_dup as
  select gvkey,fyear,meetingdate,legacy_director_id,max(gapdays) as gapdays,
         count(distinct classification) as nclass,
         min(classification) as classification
  from board_pick group by gvkey,fyear,meetingdate,legacy_director_id;
  create table board_summary as
  select gvkey,fyear,meetingdate,max(gapdays) as gapdays,
         count(*) as n_directors,
         sum(classification='I') as n_independent,
         sum(classification='E') as n_employee,
         sum(classification='L') as n_linked,
         sum(nclass ne 1) as n_class_conflict
  from (select d.gvkey,d.fyear,d.meetingdate,d.gapdays,d.legacy_director_id,
               d.classification,d.nclass from board_dup as d)
  group by gvkey,fyear,meetingdate;
  create table board_prior_best0 as
  select gvkey,fyear,max(meetingdate) as prior_meeting
  from board_links where meetingdate<=fyear_start group by gvkey,fyear;
  create table board_prior_pick as
  select d.* from board_links as d inner join board_prior_best0 as p
    on d.gvkey=p.gvkey and d.fyear=p.fyear and d.meetingdate=p.prior_meeting;
  create table board_prior_dup as
  select gvkey,fyear,meetingdate,legacy_director_id,max(fyear_start-meetingdate) as gapdays,
         count(distinct classification) as nclass,
         min(classification) as classification
  from board_prior_pick group by gvkey,fyear,meetingdate,legacy_director_id;
  create table board_prior_summary as
  select gvkey,fyear,meetingdate,max(gapdays) as gapdays,
         count(*) as n_directors,sum(classification='I') as n_independent,
         sum(classification='E') as n_employee,sum(classification='L') as n_linked,
         sum(nclass ne 1) as n_class_conflict
  from board_prior_dup group by gvkey,fyear,meetingdate;
quit;
data board_summary;
  set board_summary;
  if n_class_conflict=0 and n_independent+n_employee+n_linked=n_directors and n_independent+n_linked>0
    then board_outside=n_independent/(n_independent+n_linked);
  else board_outside=.;
  if n_class_conflict=0 and n_independent+n_employee+n_linked=n_directors and n_directors>0
    then board_whole=n_independent/n_directors;
  else board_whole=.;
run;
data board_prior_summary;
  set board_prior_summary;
  if n_class_conflict=0 and n_independent+n_employee+n_linked=n_directors and n_independent+n_linked>0
    then board_outside=n_independent/(n_independent+n_linked);
  else board_outside=.;
  if n_class_conflict=0 and n_independent+n_employee+n_linked=n_directors and n_directors>0
    then board_whole=n_independent/n_directors;
  else board_whole=.;
run;

/* Assemble, classify gaps, and preserve separate board and SIC alternatives. */
proc sql;
  create table final0 as
  select p.*,g.nsegments,g.profitvar,g.diversity,g.concentration,
         si.speed_raw,si.persist_raw,b.board_outside,b.board_whole,b.gapdays,b.meetingdate,
         bp.board_outside as board_prior,bp.board_whole as board_prior_whole,bp.gapdays as board_prior_gap,
         case when p.comp_sic>0 and p.siccd>0 and not (p.comp_utility or p.comp_financial or p.crsp_utility or p.crsp_financial) then 1 else 0 end as sic_primary_ok,
         case when p.sich>0 and p.siccd>0 and not ((p.sich>=4900 and p.sich<=4999) or (p.sich>=6000 and p.sich<=6999) or p.crsp_utility or p.crsp_financial) then 1 else 0 end as sic_sich_ok,
         case when p.siccd>0 and not (p.crsp_utility or p.crsp_financial) then 1 else 0 end as sic_crsp_ok
  from panel_firm as p inner join firm_seg_controls as g
    on p.gvkey=g.gvkey and p.fyear=g.fyear and p.adopt_year=g.adopt_year
  left join segment_industry_controls as si on p.gvkey=si.gvkey and p.fyear=si.fyear
  left join board_summary as b on p.gvkey=b.gvkey and p.fyear=b.fyear
  left join board_prior_summary as bp on p.gvkey=bp.gvkey and p.fyear=bp.fyear;
quit;

/* Segment q and CAE on the matched-source panel. */
proc sql;
  create table ca_seg as
  select s.gvkey,s.fyear,s.adopt_year,s.change_primary,s.change_sidonly,s.pure_status,s.post131,
         s.sid,s.segsic,s.gross_sales,s.gross_assets,s.gross_capx,s.seg_ops,
         p.sale,p.capx,p.at,p.comp_sic,p.sic2,p.sich2,p.siccd2,p.mktval,p.ceq,
         q.segq,q.sic2_seg
  from panel_seg as s inner join final0 as p on s.gvkey=p.gvkey and s.fyear=p.fyear
  left join seg_peer as q on s.gvkey=q.gvkey and s.fyear=q.fyear and s.sid=q.sid
  where p.change_primary=0 or (p.change_primary=1 and p.pure_status=1);
quit;
proc sql;
  create table cae_tot as
  select gvkey,fyear,count(*) as nseg,sum(gross_assets) as firm_seg_assets,
         sum(gross_assets*segq) as total_q_assets
  from ca_seg group by gvkey,fyear;
  create table cae_parts as
  select a.*,t.nseg,t.firm_seg_assets,t.total_q_assets
  from ca_seg as a inner join cae_tot as t on a.gvkey=t.gvkey and a.fyear=t.fyear;
quit;
data cae_parts;
  set cae_parts;
  peer_q=.; signed_dev=.;
  if firm_seg_assets>gross_assets and not missing(segq) and not missing(total_q_assets) then
    peer_q=(total_q_assets-gross_assets*segq)/(firm_seg_assets-gross_assets);
  if not missing(peer_q) and not missing(segq) and capx>0 and sale>0 and gross_assets>0 then do;
    if segq>peer_q then oppsign=1; else oppsign=-1;
    signed_dev=oppsign*((gross_capx/capx)-(gross_sales/sale));
  end;
  cae_piece=(gross_assets/firm_seg_assets)*signed_dev;
run;
proc sql;
  create table cae_firm as
  select gvkey,fyear,adopt_year,change_primary,change_sidonly,pure_status,post131,
         count(*) as qseg_n,count(signed_dev) as qseg_valid,
         case when count(signed_dev)=count(*) then sum(cae_piece) else . end as ca_eff
  from cae_parts group by gvkey,fyear,adopt_year,change_primary,change_sidonly,pure_status,post131;
quit;

/* Annual controls and lagged inputs; every lag is a keyed fiscal-year join. */
proc sql;
  create table control_firm as
  select a.gvkey,a.fyear,a.adopt_year,a.change_primary,a.change_sidonly,a.pure_status,a.post131,
         a.mktval,a.ceq,a.at,a.sale,a.capx,a.ppent,a.oancf,a.ebit,a.curcd,a.begin_at,a.capx_lag,a.fyr_stable,
         a.sstk,a.pstk,a.pstkrv,a.dltis,a.prstkc,a.dltr,a.dlcch,a.dvc,a.che,a.lt,a.dlc,a.dltt,
         a.xrd,a.intan,a.comp_sic,a.sich,a.siccd,a.sic2,a.sich2,a.siccd2,a.ncusip,a.fyear_start,a.permno,
         a.sic_primary_ok,a.sic_sich_ok,a.sic_crsp_ok,
         a.board_prior,
         g.nsegments,g.profitvar,g.diversity,g.concentration,si.speed_raw,si.persist_raw,
         b.board_outside,b.board_whole,b.gapdays,b.meetingdate
  from final0 as a left join firm_seg_controls as g on a.gvkey=g.gvkey and a.fyear=g.fyear
  left join segment_industry_controls as si on a.gvkey=si.gvkey and a.fyear=si.fyear
  left join board_summary as b on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;
data controls;
  set control_firm;
  if mktval>0 then lnmv=log(mktval);
  if mktval>0 and ceq>0 then mtb=mktval/ceq;
  if begin_at>0 then cflow=oancf/begin_at;
  if ppent>0 then capex=capx/ppent;
  if capx_lag>0 then capexchg=(capx-capx_lag)/capx_lag;
  /* Literal Appendix indicator: flag a reported positive amount without filling either amount. */
  noncapex=((not missing(xrd) and xrd>0) or (not missing(intan) and intan>0));
  /* Conservative comparison: a zero requires both source amounts to be observed. */
  if noncapex=1 then noncapex_conservative=1;
  else if nmiss(xrd,intan)=0 then noncapex_conservative=0;
  else noncapex_conservative=.;
  length noncapex_pattern $20;
  if nmiss(xrd,intan)=0 then noncapex_pattern='both_reported';
  else if missing(xrd) and missing(intan) then noncapex_pattern='both_missing';
  else if missing(xrd) then noncapex_pattern='xrd_missing';
  else noncapex_pattern='intan_missing';
  if at>0 and not missing(ppent) then tangibility=ppent/at;
  /* Use debt and stock-flow signs as reported in the source data. */
  if capx>0 and nmiss(sstk,dltis,prstkc,dltr,dlcch,dvc)=0 then
    extfin=(sstk+dltis-prstkc-dltr+dlcch-dvc)/capx;
  if at>0 and not missing(che) then cash=che/at;
  if at>0 and not missing(lt) then leverage=lt/at;
  if not missing(dvc) then dividend=(dvc>0);
  if not missing(board_outside) and not (gapdays>549) then board_gap549=board_outside;
  else board_gap549=.;
  if not missing(speed_raw) then speed=speed_raw;
  if not missing(persist_raw) then persist=persist_raw;
run;

/* Pooled yearly decile ranks are explicit 1–10 ranks. */
proc sort data=controls; by fyear; run;
proc rank data=controls groups=10 out=ranked;
  by fyear;
  var board_outside concentration persist board_whole board_prior board_gap549;
  ranks board_decile conc_decile persist_decile board_whole_decile board_prior_decile board_gap_decile;
run;
data ranked;
  set ranked;
  if not missing(board_decile) then board_decile=board_decile+1;
  if not missing(conc_decile) then conc_decile=conc_decile+1;
  if not missing(persist_decile) then persist_decile=persist_decile+1;
  if not missing(board_whole_decile) then board_whole_decile=board_whole_decile+1;
  if not missing(board_prior_decile) then board_prior_decile=board_prior_decile+1;
  if not missing(board_gap_decile) then board_gap_decile=board_gap_decile+1;
run;

proc sql;
  create table reg0 as
  select a.*,c.ca_eff,c.qseg_n,c.qseg_valid,
         a.post131*a.change_primary as did_primary,
         a.post131*a.change_sidonly as did_sidonly
  from ranked as a left join cae_firm as c on a.gvkey=c.gvkey and a.fyear=c.fyear
  ;
quit;

/* Attrition and identifying-support summaries are aggregate only. */
proc sql;
  title "SFAS 131 construction attrition by fiscal year and adoption cohort";
  select adopt_year,fyear,change_primary,change_sidonly,count(*) as firm_years,
         count(distinct gvkey) as firms,count(ca_eff) as nonmissing_outcome,
         count(board_outside) as nearest_board,count(board_prior) as prior_board,
         count(board_gap549) as board_within_549d
  from reg0 group by adopt_year,fyear,change_primary,change_sidonly order by adopt_year,fyear,change_primary;
  title;
  select change_primary,change_sidonly,count(*) as rows,count(distinct gvkey) as firms
  from reg0 group by change_primary,change_sidonly;
quit;

/* Declare primary and meaningful common-sample diagnostics. */
data out.reg;
  set reg0;
  complete_controls=(fyr_stable=1 and nmiss(lnmv,mtb,cflow,capex,capexchg,noncapex,tangibility,extfin,cash,leverage,dividend,
        nsegments,profitvar,diversity,speed,conc_decile,persist_decile)=0);
  complete_controls_conservative=(fyr_stable=1 and nmiss(lnmv,mtb,cflow,capex,capexchg,noncapex_conservative,tangibility,extfin,cash,leverage,dividend,
        nsegments,profitvar,diversity,speed,conc_decile,persist_decile)=0);
  eligible_primary=(complete_controls and nmiss(ca_eff,board_decile,change_primary,post131,sic2)=0 and sic_primary_ok=1);
  eligible_noncapex_conservative=(complete_controls_conservative and nmiss(ca_eff,board_decile,change_primary,post131,sic2)=0 and sic_primary_ok=1);
  eligible_sid_class_support=(eligible_primary and not missing(change_sidonly));
  eligible_sich=(complete_controls and nmiss(ca_eff,board_decile,change_primary,post131,sich2)=0 and sic_sich_ok=1);
  eligible_crsp=(complete_controls and nmiss(ca_eff,board_decile,change_primary,post131,siccd2)=0 and sic_crsp_ok=1);
  eligible_whole=(complete_controls and nmiss(ca_eff,board_whole_decile,change_primary,post131,sic2)=0 and sic_primary_ok=1);
  eligible_prior=(complete_controls and nmiss(ca_eff,board_prior_decile,change_primary,post131,sic2)=0 and sic_primary_ok=1);
  eligible_gap549=(complete_controls and nmiss(ca_eff,board_gap_decile,change_primary,post131,sic2)=0 and sic_primary_ok=1);
  label ca_eff="Capital Allocation Efficiency" post131="Post 131" did_primary="Post 131 x Change Firm"
    lnmv="Log market value" mtb="Market to book" cflow="Operating cash flows"
    capex="Capital expenditures" capexchg="CAPEX change" noncapex="NonCAPEX"
    noncapex_conservative="NonCAPEX conservative"
    tangibility="Tangibility" extfin="External financing" cash="Cash holding"
    leverage="Leverage" dividend="Dividend" board_decile="Board independence"
    nsegments="Number of segments" profitvar="Segment profit variability"
    diversity="Segment industry diversity" speed="Speed of profit adjustment"
    conc_decile="Concentration ratio" persist_decile="Segment earnings persistence";
run;

proc sql;
  title "Currency status after firm and complete-segment USD guards";
  select upcase(strip(curcd)) as currency,count(*) as candidate_rows,
         sum(eligible_primary) as primary_eligible_rows,
         sum(eligible_primary and upcase(strip(curcd)) ne 'USD') as nonusd_primary_rows,
         count(distinct case when eligible_primary=1 then gvkey else '' end) as primary_firms
  from out.reg group by calculated currency order by calculated currency;
  title;
  select sum(eligible_primary) as baseline_rows,count(distinct case when eligible_primary=1 then gvkey else '' end) as baseline_firms,
         sum(eligible_noncapex_conservative) as conservative_noncapex_rows,
         sum(eligible_sid_class_support) as sid_class_support_rows,sum(eligible_sich) as sich_rows,sum(eligible_crsp) as crsp_sic_rows,
         sum(eligible_whole) as whole_board_rows,sum(eligible_prior) as prior_board_rows,sum(eligible_gap549) as gap549_rows,
         min(fyear) as first_fyear,max(fyear) as last_fyear from out.reg;
  select adopt_year,fyear,change_primary,count(*) as complete_rows,count(distinct gvkey) as complete_firms
  from out.reg where eligible_primary=1 group by adopt_year,fyear,change_primary order by adopt_year,fyear,change_primary;
  select change_primary,change_sidonly,count(*) as candidate_firm_years,
         count(distinct gvkey) as candidate_firms,
         sum(eligible_primary) as primary_eligible_rows,
         count(distinct case when eligible_primary=1 then gvkey else '' end) as primary_eligible_firms
  from out.reg group by change_primary,change_sidonly
  order by change_primary,change_sidonly;
  select adopt_year,fyear,change_primary,change_sidonly,
         sum(eligible_primary) as primary_eligible_rows,
         count(distinct case when eligible_primary=1 then gvkey else '' end) as primary_eligible_firms
  from out.reg where not missing(change_primary) and not missing(change_sidonly)
  group by adopt_year,fyear,change_primary,change_sidonly
  order by adopt_year,fyear,change_primary,change_sidonly;
  title "NonCAPEX reporting coverage by source-field missingness pattern";
  select noncapex_pattern,count(*) as candidate_rows,count(distinct gvkey) as candidate_firms,
         sum(noncapex=1) as literal_positive_rows,sum(noncapex=0) as literal_zero_rows,
         sum(noncapex_conservative=1) as conservative_positive_rows,
         sum(noncapex_conservative=0) as conservative_zero_rows,
         sum(missing(noncapex_conservative)) as conservative_missing_rows,
         sum(eligible_primary) as literal_eligible_rows,
         sum(eligible_primary and noncapex=1) as literal_eligible_positive_rows,
         sum(eligible_primary and noncapex=0) as literal_eligible_zero_rows,
         sum(eligible_noncapex_conservative) as conservative_eligible_rows,
         sum(eligible_noncapex_conservative and noncapex_conservative=1) as cons_eligible_pos_rows,
         sum(eligible_noncapex_conservative and noncapex_conservative=0) as cons_eligible_zero_rows
  from out.reg group by noncapex_pattern order by noncapex_pattern;
  title "Literal and conservative NonCAPEX complete-case support by adoption timing";
  select 'literal' as indicator length=20,adopt_year,fyear,post131,change_primary,
         count(*) as eligible_rows,count(distinct gvkey) as eligible_firms
  from out.reg where eligible_primary=1
  group by adopt_year,fyear,post131,change_primary
  union all
  select 'conservative' as indicator length=20,adopt_year,fyear,post131,change_primary,
         count(*) as eligible_rows,count(distinct gvkey) as eligible_firms
  from out.reg where eligible_noncapex_conservative=1
  group by adopt_year,fyear,post131,change_primary
  order by indicator,adopt_year,fyear,post131,change_primary;
  title;
quit;

proc contents data=out.reg varnum; run;
