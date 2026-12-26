options errorabend nodate nonumber linesize=180 msglevel=i compress=yes;

%macro bind(lib=,env=,expect=);
  %local full dir leaf member;
  %let full=%sysget(&env);
  %let dir=%sysfunc(prxchange(s#/[^/]+$##,1,&full));
  %let leaf=%scan(&full,-1,%str(/));
  %let member=%scan(&leaf,1,.);
  %if %upcase(&member) ne %upcase(&expect) %then %do;
    %put ERROR: &env supplied &member, expected &expect.;
    %abort cancel;
  %end;
  libname &lib "&dir" access=readonly;
  %put NOTE: Assigned &env bound to read-only &lib..&member..;
%mend;

%bind(lib=w1,env=ACCTREPL_INPUT_1,expect=wrds_ws_funda)
%bind(lib=w2,env=ACCTREPL_INPUT_2,expect=wrds_ws_stock)
%bind(lib=i3,env=ACCTREPL_INPUT_3,expect=statsum_epsint)
%bind(lib=d4,env=ACCTREPL_INPUT_4,expect=wrds_ds2dsf)
%bind(lib=w5,env=ACCTREPL_INPUT_5,expect=wrds_ws_company)
%bind(lib=l6,env=ACCTREPL_INPUT_6,expect=dswslink)
%bind(lib=l7,env=ACCTREPL_INPUT_7,expect=ds2ws_linktable)
/* EPSUS is the approved local regional supplement in the same I/B/E/S library. */
libname ius "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;

filename paperpdf "%sysget(ACCTREPL_INPUT_10)";
data _null_;
  if not fexist('paperpdf') then do;
    put 'ERROR: assigned published-country-index source is missing.';
    abort cancel;
  end;
  put 'NOTE: assigned published-country-index source is readable.';
run;

filename macropip pipe 'python -B scripts/import_macro.py data/macro_country_year.csv';
data _null_;
  infile macropip truncover;
  input;
  put _infile_;
run;
filename macropip clear;

proc import datafile='data/macro_country_year.csv' out=macro_country_year dbms=csv replace;
  guessingrows=max;
run;

/* The portable helper extracts Table 1 index values into this private aggregate CSV. */
proc import datafile='data/country_index.csv' out=country_index dbms=csv replace;
  guessingrows=max;
run;

/* Preserve input-key conflicts; collapse only identical full rows. */
data funda_raw;
  set w1.wrds_ws_funda(
    keep=code freq year_ seq ITEM5350 ITEM2999 ITEM3501 ITEM7210 ITEM7220 ITEM8301 ITEM7536
         ITEM6004 ITEM6006 ITEM6008
    where=(freq='A' and 1987<=year_ and year_<=2001 and not missing(ITEM5350))
  );
  fye=ITEM5350;
  fyear=year(fye);
  if fyear<1987 or fyear>2001 then delete;
  length normc $200 norms $200 cusip8 $8 sedol6 $6 isin12 $12;
  normc=upcase(compress(strip(ITEM6004),' -'));
  norms=upcase(compress(strip(ITEM6006),' -'));
  if lengthn(normc)>=8 then cusip8=substrn(normc,1,8); else cusip8='';
  if lengthn(norms)>=6 then sedol6=substrn(norms,1,6); else sedol6='';
  isin12=upcase(compress(strip(ITEM6008),' -'));
  keep code fye fyear year_ seq ITEM2999 ITEM3501 ITEM7210 ITEM7220 ITEM8301 ITEM7536
       cusip8 sedol6 isin12;
run;
proc sort data=funda_raw out=funda_exact noduprecs dupout=funda_identical_removed;
  by _all_;
run;
proc sql;
  create table funda_key_count as
    select code,fye,count(*) as distinct_rows
    from funda_exact group by code,fye;
  create table funda_key_valid as
    select a.* from funda_exact as a inner join funda_key_count as b
      on a.code=b.code and a.fye=b.fye where b.distinct_rows=1;
quit;

data stock_raw;
  set w2.wrds_ws_stock(
    keep=code year_ freq seq date_ ITEM5101 ITEM5210 ITEM10010 ITEM5301 ITEM5476 ITEM5491
    where=(freq='A' and 1987<=year_ and year_<=2001)
  );
  fyear=year_;
  if ITEM5210 ne . then eps=ITEM5210;
  else eps=ITEM10010;
  dps=ITEM5101;
  if not missing(ITEM5491) then do; bvps=ITEM5491; bvps_source=1; end;
  else if not missing(ITEM5476) then do; bvps=ITEM5476; bvps_source=2; end;
  keep code year_ fyear seq date_ eps dps bvps bvps_source ITEM5301 ITEM5476 ITEM5491;
run;
proc sort data=stock_raw out=stock_exact noduprecs dupout=stock_identical_removed;
  by _all_;
run;
proc sql;
  create table stock_key_count as
    select code,year_,seq,count(*) as distinct_rows
    from stock_exact group by code,year_,seq;
  create table stock_key_valid as
    select a.* from stock_exact as a inner join stock_key_count as b
      on a.code=b.code and a.year_=b.year_ and a.seq=b.seq where b.distinct_rows=1;
quit;

data company_raw;
  set w5.wrds_ws_company(keep=code ITEM6026 ITEM7021 ITEM7022 ITEM7041);
  length nation $200 iso3 $3;
  nation=upcase(compbl(strip(ITEM6026)));
  iso3='';
  select (nation);
    when('ARGENTINA') iso3='ARG'; when('AUSTRALIA') iso3='AUS';
    when('AUSTRIA') iso3='AUT'; when('BELGIUM') iso3='BEL';
    when('BRAZIL') iso3='BRA'; when('CANADA') iso3='CAN';
    when('CHILE') iso3='CHL'; when('DENMARK') iso3='DNK';
    when('EGYPT') iso3='EGY'; when('FINLAND') iso3='FIN';
    when('FRANCE') iso3='FRA'; when('GERMANY') iso3='DEU';
    when('GREECE') iso3='GRC'; when('HONG KONG') iso3='HKG';
    when('HONG KONG SAR') iso3='HKG'; when('INDIA') iso3='IND';
    when('INDONESIA') iso3='IDN'; when('IRELAND') iso3='IRL';
    when('ISRAEL') iso3='ISR'; when('ITALY') iso3='ITA';
    when('JAPAN') iso3='JPN'; when('KOREA (SOUTH)') iso3='KOR';
    when('KOREA, SOUTH') iso3='KOR'; when('SOUTH KOREA') iso3='KOR';
    when('REPUBLIC OF KOREA') iso3='KOR'; when('KOREA, REPUBLIC OF') iso3='KOR';
    when('MALAYSIA') iso3='MYS'; when('MEXICO') iso3='MEX';
    when('NETHERLANDS') iso3='NLD'; when('NEW ZEALAND') iso3='NZL';
    when('NORWAY') iso3='NOR'; when('PAKISTAN') iso3='PAK';
    when('PERU') iso3='PER'; when('PHILIPPINES') iso3='PHL';
    when('PORTUGAL') iso3='PRT'; when('SINGAPORE') iso3='SGP';
    when('SOUTH AFRICA') iso3='ZAF'; when('SPAIN') iso3='ESP';
    when('SRI LANKA') iso3='LKA'; when('SWEDEN') iso3='SWE';
    when('SWITZERLAND') iso3='CHE'; when('TAIWAN') iso3='TWN';
    when('THAILAND') iso3='THA'; when('UNITED KINGDOM') iso3='GBR';
    when('UNITED STATES') iso3='USA'; when('UNITED STATES OF AMERICA') iso3='USA';
    otherwise;
  end;
  sic=ITEM7021;
  if missing(sic) then sic=ITEM7022;
  if sic>=100 and sic<=9999 then sic2=floor(sic/100);
  else sic2=.; /* shorter numeric headers are ambiguous and remain unclassified */
  if not missing(iso3);
  keep code iso3 sic sic2 ITEM7021 ITEM7022 ITEM7041;
run;
proc sort data=company_raw out=company_exact noduprecs;
  by _all_;
run;
proc sql;
  create table company_key as
    select code,count(distinct iso3) as n_country,max(iso3) as iso3 length=3,
      count(distinct sic) as n_sic,max(sic) as sic,
      count(distinct sic2) as n_sic2,max(sic2) as sic2
    from company_exact group by code;
  create table company_key_valid as
    select * from company_key where n_country=1;
quit;

proc sort data=funda_key_valid; by code fye; run;
proc sort data=company_key_valid; by code; run;
data ws_key;
  merge funda_key_valid(in=a) company_key_valid(in=b);
  by code;
  if a and b and n_country=1;
  if 1992<=fyear and fyear<=2001;
  snapmonth=intnx('month',fye,10,'begin');
  snap=snapmonth+mod(5-weekday(snapmonth)+7,7)+14;
  fy1month=intnx('month',fye,12,'begin');
  keep code fye fyear year_ seq snap snapmonth fy1month iso3 sic sic2 ITEM2999 ITEM3501 ITEM7210 ITEM7220
       ITEM8301 ITEM7536 cusip8 sedol6 isin12;
run;
proc sort data=ws_key; by code; run;

data fc_int;
  length source $6 cusip8 $8 normc $40;
  set i3.statsum_epsint(
    keep=TICKER STATPERS MEASURE FISCALP FPI ESTFLAG CURCODE NUMEST MEANEST FPEDATS
         ACTUAL CURR_ACT CUSIP ACTDATS_ACT ANNDATS_ACT
    where=(STATPERS>='01jan1992'd and STATPERS<='31dec2002'd and
           upcase(MEASURE)='EPS' and upcase(ESTFLAG)='P' and FPI in ('0','1','2','3','4','5'))
  );
  source='EPSINT';
  if missing(TICKER) or missing(MEANEST) or not(NUMEST>0) then delete;
  snapmonth=intnx('month',STATPERS,0,'begin');
  third=snapmonth+mod(5-weekday(snapmonth)+7,7)+14;
  strict_thu=(STATPERS=third);
  normc=upcase(compress(strip(CUSIP),' -'));
  if lengthn(normc)>=8 then cusip8=substrn(normc,1,8); else cusip8='';
  keep source TICKER STATPERS FISCALP FPI CURCODE NUMEST MEANEST FPEDATS ACTUAL CURR_ACT
       CUSIP ACTDATS_ACT ANNDATS_ACT cusip8 strict_thu;
run;
data fc_us;
  length source $6 cusip8 $8 normc $40;
  set ius.statsum_epsus(
    keep=TICKER STATPERS MEASURE FISCALP FPI ESTFLAG CURCODE NUMEST MEANEST FPEDATS
         ACTUAL CURR_ACT CUSIP ACTDATS_ACT ANNDATS_ACT USFIRM
    where=(STATPERS>='01jan1992'd and STATPERS<='31dec2002'd and
           upcase(MEASURE)='EPS' and upcase(ESTFLAG)='P' and FPI in ('0','1','2','3','4','5') and USFIRM=1)
  );
  source='EPSUS';
  if missing(TICKER) or missing(MEANEST) or not(NUMEST>0) then delete;
  snapmonth=intnx('month',STATPERS,0,'begin');
  third=snapmonth+mod(5-weekday(snapmonth)+7,7)+14;
  strict_thu=(STATPERS=third);
  normc=upcase(compress(strip(CUSIP),' -'));
  if lengthn(normc)>=8 then cusip8=substrn(normc,1,8); else cusip8='';
  keep source TICKER STATPERS FISCALP FPI CURCODE NUMEST MEANEST FPEDATS ACTUAL CURR_ACT
       CUSIP ACTDATS_ACT ANNDATS_ACT cusip8 strict_thu;
run;
data fc0;
  set fc_int fc_us;
run;
proc sort data=fc0 out=fc_exact noduprecs dupout=fc_identical_removed;
  by _all_;
run;
proc sql;
  create table fpi_key as
    select source,TICKER,STATPERS,FPI,count(*) as n_rows,
      count(distinct MEANEST) as n_mean,count(distinct FPEDATS) as n_period,
      count(distinct CURCODE) as n_currency
    from fc_exact group by source,TICKER,STATPERS,FPI;
  create table fpi_ok as
    select * from fpi_key where n_rows=1 and n_mean=1 and n_currency=1 and
      (FPI='0' or n_period=1);
  create table forecast_ok as
    select a.* from fc_exact as a inner join fpi_ok as b
      on a.source=b.source and a.TICKER=b.TICKER and a.STATPERS=b.STATPERS and a.FPI=b.FPI;
  create table key_quality_adj as
    select 'adjusted' as series length=10,k.source,k.FPI,
      count(*) as source_keys,
      sum(k.n_rows=1) as unique_nonidentical_keys,
      sum(k.n_rows>1) as conflicting_nonidentical_keys,
      sum(case when k.n_rows>1 then k.n_rows else 0 end) as conflicting_rows,
      coalesce(d.exact_duplicate_rows,0) as exact_duplicate_rows
    from fpi_key as k left join
      (select source,FPI,count(*) as exact_duplicate_rows
       from fc_identical_removed group by source,FPI) as d
      on k.source=d.source and k.FPI=d.FPI
    group by k.source,k.FPI,d.exact_duplicate_rows;
quit;

/* Unadjusted counterparts are used only for per-share basis diagnostics and sensitivity eligibility. */
data fc_unadj_int;
  length source $6;
  set i3.statsumu_epsint(
    keep=TICKER STATPERS MEASURE FISCALP FPI ESTFLAG CURCODE NUMEST MEANEST FPEDATS
    where=(STATPERS>='01jan1992'd and STATPERS<='31dec2002'd and
           upcase(MEASURE)='EPS' and upcase(ESTFLAG)='P' and FPI in ('1','2','3','4','5') and
           upcase(FISCALP)='ANN')
  );
  source='EPSINT';
  if missing(TICKER) or missing(MEANEST) or not(NUMEST>0) then delete;
  keep source TICKER STATPERS FISCALP FPI CURCODE NUMEST MEANEST FPEDATS;
run;
data fc_unadj_us;
  length source $6;
  set ius.statsumu_epsus(
    keep=TICKER STATPERS MEASURE FISCALP FPI ESTFLAG CURCODE NUMEST MEANEST FPEDATS USFIRM
    where=(STATPERS>='01jan1992'd and STATPERS<='31dec2002'd and
           upcase(MEASURE)='EPS' and upcase(ESTFLAG)='P' and FPI in ('1','2','3','4','5') and
           upcase(FISCALP)='ANN' and USFIRM=1)
  );
  source='EPSUS';
  if missing(TICKER) or missing(MEANEST) or not(NUMEST>0) then delete;
  keep source TICKER STATPERS FISCALP FPI CURCODE NUMEST MEANEST FPEDATS;
run;
data fc_unadj;
  set fc_unadj_int fc_unadj_us;
run;
proc sort data=fc_unadj out=fc_unadj_exact noduprecs dupout=fc_unadj_identical_removed;
  by _all_;
run;
proc sql;
  create table unadj_key as
    select source,TICKER,STATPERS,FPI,count(*) as n_rows,
      count(distinct MEANEST) as n_mean,count(distinct FPEDATS) as n_period,
      count(distinct CURCODE) as n_currency
    from fc_unadj_exact group by source,TICKER,STATPERS,FPI;
  create table unadj_ok as
    select a.* from fc_unadj_exact as a inner join unadj_key as b
      on a.source=b.source and a.TICKER=b.TICKER and a.STATPERS=b.STATPERS and a.FPI=b.FPI
    where b.n_rows=1 and b.n_mean=1 and b.n_period=1 and b.n_currency=1;
  create table key_quality_unadj as
    select 'unadjusted' as series length=10,k.source,k.FPI,
      count(*) as source_keys,
      sum(k.n_rows=1) as unique_nonidentical_keys,
      sum(k.n_rows>1) as conflicting_nonidentical_keys,
      sum(case when k.n_rows>1 then k.n_rows else 0 end) as conflicting_rows,
      coalesce(d.exact_duplicate_rows,0) as exact_duplicate_rows
    from unadj_key as k left join
      (select source,FPI,count(*) as exact_duplicate_rows
       from fc_unadj_identical_removed group by source,FPI) as d
      on k.source=d.source and k.FPI=d.FPI
    group by k.source,k.FPI,d.exact_duplicate_rows;
quit;
data key_quality;
  set key_quality_adj key_quality_unadj;
run;

/* Stable horizon order after grouping by key and FPI. */
proc sort data=unadj_ok; by source TICKER STATPERS FPI; run;
data unadj_wide;
  set unadj_ok;
  by source TICKER STATPERS;
  array uv[5] unadj1-unadj5;
  array uc[5] $3 unadjcurr1-unadjcurr5;
  fpi_n=input(FPI,1.);
  retain unadj1-unadj5 unadjcurr1-unadjcurr5;
  if first.STATPERS then do;
    call missing(of unadj1-unadj5);
    call missing(of unadjcurr1-unadjcurr5);
  end;
  if 1<=fpi_n and fpi_n<=5 then do;
    uv[fpi_n]=MEANEST;
    uc[fpi_n]=CURCODE;
  end;
  if last.STATPERS then output;
  keep source TICKER STATPERS unadj1-unadj5 unadjcurr1-unadjcurr5;
run;

/* Precompute month-aligned, nonblank identifiers, then use disjoint exact equijoins. */
data ws_cusip;
  set ws_key(where=(not missing(cusip8)));
  fye_month=intnx('month',fye,0,'begin');
  keep code fye fyear year_ seq iso3 snapmonth sic sic2 cusip8 fye_month;
run;
data ws_sedol;
  set ws_key(where=(not missing(sedol6)));
  fye_month=intnx('month',fye,0,'begin');
  keep code fye fyear year_ seq iso3 snapmonth sic sic2 sedol6 fye_month;
run;
data ibes_fp1;
  length cusip8 $8 sedol6 $6 normc $40;
  set forecast_ok(where=(FPI='1' and upcase(FISCALP)='ANN'));
  normc=upcase(compress(strip(CUSIP),' -'));
  if lengthn(CUSIP) ne 8 or lengthn(normc) ne 8 then delete;
  statmonth=intnx('month',STATPERS,0,'begin');
  fye_month=intnx('month',FPEDATS,-12,'begin');
  cusip8=substrn(normc,1,8);
  sedol6=substrn(cusip8,3,6);
  keep source TICKER STATPERS FPEDATS CURCODE MEANEST strict_thu
       cusip8 sedol6 statmonth fye_month;
run;
proc sql;
  create table fp1_cusip as
    select e.source,e.TICKER,e.STATPERS,e.FPEDATS,e.CURCODE,e.MEANEST,
      'CUSIP' as idroute length=5,
      count(distinct w.code) as n_codes,min(w.code) as code,
      count(distinct w.fye) as n_fye,
      max(w.fye) as fye,max(w.fyear) as fyear,max(w.year_) as year_,max(w.seq) as seq,
      max(w.iso3) as iso3 length=3,
      max(w.snapmonth) as snapmonth,max(w.sic) as sic,max(w.sic2) as sic2,
      max(e.strict_thu) as strict_thu
    from ibes_fp1 as e inner join ws_cusip as w
      on e.statmonth=w.snapmonth and e.fye_month=w.fye_month and e.cusip8=w.cusip8
    where (e.source='EPSUS' and w.iso3='USA') or (e.source='EPSINT' and w.iso3='CAN')
    group by e.source,e.TICKER,e.STATPERS,e.FPEDATS,e.CURCODE,e.MEANEST;
  create table fp1_sedol as
    select e.source,e.TICKER,e.STATPERS,e.FPEDATS,e.CURCODE,e.MEANEST,
      'SEDOL' as idroute length=5,
      count(distinct w.code) as n_codes,min(w.code) as code,
      count(distinct w.fye) as n_fye,
      max(w.fye) as fye,max(w.fyear) as fyear,max(w.year_) as year_,max(w.seq) as seq,
      max(w.iso3) as iso3 length=3,
      max(w.snapmonth) as snapmonth,max(w.sic) as sic,max(w.sic2) as sic2,
      max(e.strict_thu) as strict_thu
    from ibes_fp1 as e inner join ws_sedol as w
      on e.statmonth=w.snapmonth and e.fye_month=w.fye_month and e.sedol6=w.sedol6
    where e.source='EPSINT' and w.iso3 not in ('USA','CAN')
    group by e.source,e.TICKER,e.STATPERS,e.FPEDATS,e.CURCODE,e.MEANEST;
  create table epsus_can_candidates as
    select e.TICKER,e.STATPERS,e.FPEDATS,e.CURCODE,e.MEANEST,
      count(distinct w.code) as n_codes,count(distinct w.fye) as n_fye
    from ibes_fp1 as e inner join ws_cusip as w
      on e.statmonth=w.snapmonth and e.fye_month=w.fye_month and e.cusip8=w.cusip8
    where e.source='EPSUS' and w.iso3='CAN'
    group by e.TICKER,e.STATPERS,e.FPEDATS,e.CURCODE,e.MEANEST;
quit;
data fp1_candidates;
  set fp1_cusip fp1_sedol;
run;
proc sql;
  create table fp1_route_summary as
    select source,idroute,iso3,fyear,strict_thu,count(*) as fp1_route_keys,
      sum(n_codes>1) as multiple_worldscope_code_keys,
      sum(n_codes=1 and n_fye=1) as unique_worldscope_code_fye_keys,
      sum(n_codes=1 and n_fye>1) as one_code_multiple_fye_keys
    from fp1_candidates group by source,idroute,iso3,fyear,strict_thu;
  create table epsus_can_summary as
    select count(*) as EPSUS_Canadian_candidate_keys,
      sum(n_codes>1) as distinct_code_ambiguous_keys,
      sum(n_fye>1) as one_code_multiple_FYE_keys
    from epsus_can_candidates;
  create table ibes_key as
    select source,idroute,TICKER,STATPERS,min(code) as code,min(fye) as fye,
      min(fyear) as fyear,min(year_) as year_,min(seq) as seq,
      min(iso3) as iso3,min(snapmonth) as snapmonth,min(sic) as sic,min(sic2) as sic2,
      max(strict_thu) as strict_thu,
      count(distinct code) as n_code_assignments,
      count(distinct fye) as n_fye_assignments,
      count(distinct year_) as n_year_assignments,
      count(distinct seq) as n_seq_assignments
    from fp1_candidates where n_codes=1 and n_fye=1
    group by source,idroute,TICKER,STATPERS;
  create table ibes_key_valid as
    select * from ibes_key where n_code_assignments=1 and n_fye_assignments=1
      and n_year_assignments=1 and n_seq_assignments=1;
  create table dated_candidates as
    select k.*,min(d.InfoCode) as InfoCode,
      max(d.startdate) as startdate,max(d.enddate) as enddate,
      max(d.PrimISO) as PrimISO length=3,max(d.PrimISOCurrCode) as PrimISOCurrCode length=3,
      count(distinct d.InfoCode) as n_infocodes,
      max(case when d.PrimISO=k.iso3 then 1 else 0 end) as country_match,
      max(case when d.DStype='EQ' then 1 else 0 end) as equity_match
    from ibes_key_valid as k left join l7.ds2ws_linktable as d
      on k.code=d.code and d.coderank=1 and d.inforank=1
     and not missing(d.startdate) and d.startdate<=k.STATPERS
     and (missing(d.enddate) or k.STATPERS<=d.enddate)
    group by k.source,k.idroute,k.TICKER,k.STATPERS,k.code,k.fye,k.fyear,k.year_,k.seq,
      k.iso3,k.snapmonth,k.sic,k.sic2,k.strict_thu,k.n_code_assignments,
      k.n_fye_assignments,k.n_year_assignments,k.n_seq_assignments;
  create table dated_one as
    select * from dated_candidates where n_infocodes=1 and country_match=1 and equity_match=1;
  create table link_month as
    select code,InfoCode,min(startdate) as startdate,max(enddate) as enddate,
       max(PrimISO) as PrimISO length=3,max(PrimISOCurrCode) as PrimISOCurrCode length=3
    from l7.ds2ws_linktable
    where coderank=1 and inforank=1 and DStype='EQ' and not missing(startdate)
    group by code,InfoCode;
  create table link_match as
    select k.*,d.InfoCode,d.PrimISO,d.PrimISOCurrCode,d.startdate,d.enddate
    from ibes_key_valid as k inner join link_month as d on k.code=d.code
      and d.startdate<=k.STATPERS and (missing(d.enddate) or k.STATPERS<=d.enddate)
      and d.PrimISO=k.iso3;
  create table dswslink_check as
    select k.source,k.iso3,k.fyear,count(*) as linked_keys,
       sum(not missing(x.Code)) as has_current_dswslink,
       sum(x.Code=k.code) as current_link_agrees
    from ibes_key_valid as k left join l6.dswslink as x
      on upcase(strip(x.Ibtic))=upcase(strip(k.TICKER)) and x.Code=k.code
    group by k.source,k.iso3,k.fyear;
quit;

/* Bundle the exact forecast horizons and currencies after all key ambiguity checks. */
proc sql;
  create table bundle0 as
    select k.source,k.idroute,k.TICKER,k.STATPERS,k.code,k.fye,k.fyear,k.year_,k.seq,
      k.iso3,k.sic,k.sic2,k.strict_thu,
      max(case when f.FPI='0' and upcase(f.FISCALP)='LTG' then f.MEANEST else . end) as ltg_raw,
      max(case when f.FPI='1' and upcase(f.FISCALP)='ANN' then f.MEANEST else . end) as eps1,
      max(case when f.FPI='2' and upcase(f.FISCALP)='ANN' then f.MEANEST else . end) as eps2,
      max(case when f.FPI='3' and upcase(f.FISCALP)='ANN' then f.MEANEST else . end) as eps3,
      max(case when f.FPI='4' and upcase(f.FISCALP)='ANN' then f.MEANEST else . end) as eps4,
      max(case when f.FPI='5' and upcase(f.FISCALP)='ANN' then f.MEANEST else . end) as eps5,
      max(case when f.FPI='0' then f.CURCODE else '' end) as curr0 length=3,
      max(case when f.FPI='1' then f.CURCODE else '' end) as curr1 length=3,
      max(case when f.FPI='2' then f.CURCODE else '' end) as curr2 length=3,
      max(case when f.FPI='3' then f.CURCODE else '' end) as curr3 length=3,
      max(case when f.FPI='4' then f.CURCODE else '' end) as curr4 length=3,
      max(case when f.FPI='5' then f.CURCODE else '' end) as curr5 length=3,
      max(case when f.FPI='1' then f.FPEDATS else . end) as fped1,
      max(case when f.FPI='2' then f.FPEDATS else . end) as fped2,
      max(case when f.FPI='3' then f.FPEDATS else . end) as fped3,
      max(case when f.FPI='4' then f.FPEDATS else . end) as fped4,
      max(case when f.FPI='5' then f.FPEDATS else . end) as fped5,
      max(case when f.FPI='1' then f.ACTUAL else . end) as actual1,
      max(case when f.FPI='1' then f.CURR_ACT else '' end) as actualcurr length=3,
      max(case when f.FPI='1' then f.MEANEST else . end) as mean1,
      max(case when f.FPI='1' then f.NUMEST else . end) as numest1
    from ibes_key_valid as k left join forecast_ok as f
      on k.source=f.source and k.TICKER=f.TICKER and k.STATPERS=f.STATPERS
    group by k.source,k.idroute,k.TICKER,k.STATPERS,k.code,k.fye,k.fyear,k.year_,k.seq,
      k.iso3,k.sic,k.sic2,k.strict_thu;
  create table bundle as
    select a.*,d.InfoCode,d.PrimISOCurrCode,d.PrimISO,d.startdate,d.enddate,
      u.unadj1,u.unadj2,u.unadj3,u.unadj4,u.unadj5,
      u.unadjcurr1,u.unadjcurr2,u.unadjcurr3,u.unadjcurr4,u.unadjcurr5
    from bundle0 as a inner join dated_one as d
      on a.source=d.source and a.idroute=d.idroute and a.TICKER=d.TICKER and
         a.STATPERS=d.STATPERS and a.code=d.code and a.fye=d.fye
         and a.year_=d.year_ and a.seq=d.seq
    left join unadj_wide as u
      on a.source=u.source and a.TICKER=u.TICKER and a.STATPERS=u.STATPERS;
quit;

/* FPI horizons are calendar-month aligned to FYE; FPI 0 is dimensionless LTG and has no FPEDATS. */
data bundle_screen;
  set bundle;
  period_screen=(not missing(fped1) and intck('month',fye,fped1)=12 and
                 not missing(fped2) and intck('month',fye,fped2)=24);
  if not missing(eps3) then period_screen=period_screen and
    (not missing(fped3) and intck('month',fye,fped3)=36);
  if not missing(eps4) then period_screen=period_screen and
    (not missing(fped4) and intck('month',fye,fped4)=48);
  if not missing(eps5) then period_screen=period_screen and
    (not missing(fped5) and intck('month',fye,fped5)=60);
  currency_bundle=(not missing(curr1) and not missing(curr2) and curr1=curr2 and
                   (missing(curr0) or curr0=curr1) and
                   (missing(eps3) or curr3=curr1) and
                   (missing(eps4) or curr4=curr1) and
                   (missing(eps5) or curr5=curr1) and
                   (missing(actualcurr) or actualcurr=curr1));
  positive12=(not missing(eps1) and eps1>0 and not missing(eps2) and eps2>0);
  ltg=ltg_raw/100;
  growth_imputed=0;
  if missing(ltg) and eps2>0 and eps3>0 then do;
    ltg=eps3/eps2-1;
    growth_imputed=1;
  end;
  eps3_imputed=0;
  if missing(eps3) and eps2>0 and not missing(ltg) and ltg>0 then do;
    eps3=eps2*(1+ltg);
    eps3_imputed=1;
  end;
  eps4_imputed=0;
  if missing(eps4) and eps3>0 and not missing(ltg) and ltg>0 then do;
    eps4=eps3*(1+ltg);
    eps4_imputed=1;
  end;
  eps5_imputed=0;
  if missing(eps5) and eps4>0 and not missing(ltg) and ltg>0 then do;
    eps5=eps4*(1+ltg);
    eps5_imputed=1;
  end;
  positive_growth=(not missing(ltg) and ltg>0);
  positive_all=((eps1>0) and (eps2>0) and (eps3>0) and (eps4>0) and (eps5>0) and (ltg>0));
  positive_ct=positive_all;
  positive_gls=(eps1>0 and eps2>0 and eps3>0);
  positive_oj=(eps1>0 and eps2>eps1 and ltg>0);
  positive_peg=(eps1>0 and eps2>0);
  if 60<=sic2 and sic2<70 then sector=3;
  else if 70<=sic2 and sic2<90 then sector=2;
  else sector=1;
  section_nonnegative=(not missing(eps1) and eps1>=0 and not missing(eps2) and eps2>=0 and
    ((not missing(eps3) and eps3>=0) or (not missing(ltg_raw) and ltg_raw>=0)));
  ct_input_ok=(period_screen=1 and currency_bundle=1 and positive_ct=1);
  gls_input_ok=(period_screen=1 and currency_bundle=1 and positive_gls=1);
  oj_input_ok=(period_screen=1 and currency_bundle=1 and positive_oj=1);
  peg_input_ok=(period_screen=1 and currency_bundle=1 and positive_peg=1);
  keep source idroute TICKER STATPERS code fye fyear year_ seq iso3 sic sic2 strict_thu InfoCode PrimISOCurrCode PrimISO
       startdate enddate eps1-eps5 ltg_raw ltg actual1 actualcurr curr0-curr5 numest1
       unadj1-unadj5 unadjcurr1-unadjcurr5
       mean1
       period_screen currency_bundle positive12 positive_growth positive_all
       positive_ct positive_gls positive_oj positive_peg
       ct_input_ok gls_input_ok oj_input_ok peg_input_ok
       section_nonnegative growth_imputed eps3_imputed eps4_imputed eps5_imputed sector;
run;

/* Worldscope three-year payout history and three-year country-sector ROE targets. */
proc sql;
  /* Pair historical STOCK amounts to the annual FUNDA fiscal period before taking ratios. */
  create table payout_period as
    select f.code,f.year_,f.seq,f.fye,year(f.fye) as fiscal_year,
      s.eps,s.dps,
      case when not missing(s.eps) and s.eps ne 0 and not missing(s.dps) then s.dps/s.eps else . end as payout_ratio
    from funda_key_valid as f inner join stock_key_valid as s
      on f.code=s.code and f.year_=s.year_ and f.seq=s.seq;
  create table payout_history as
    select cur.code,cur.fye,cur.fyear,cur.iso3,
      count(hist.payout_ratio) as payout_n,
      count(distinct case when not missing(hist.payout_ratio) then hist.fiscal_year else . end) as payout_year_n,
      mean(hist.payout_ratio) as payout_raw
    from ws_key as cur left join payout_period as hist
      on cur.code=hist.code and hist.fiscal_year between cur.fyear-2 and cur.fyear
      and hist.fye<=cur.fye
    group by cur.code,cur.fye,cur.fyear,cur.iso3;
  create table roe_firm3 as
    select cur.code,cur.fyear as target_year,cur.iso3,cur.sic2,
      mean(hist.ITEM8301) as roe3,count(hist.ITEM8301) as roe_n,
      count(distinct case when not missing(hist.ITEM8301) then year(hist.fye) else . end) as roe_year_n
    from ws_key as cur left join funda_key_valid as hist
      on cur.code=hist.code and year(hist.fye) between cur.fyear-3 and cur.fyear-1
      and hist.fye<cur.fye and not missing(hist.ITEM8301)
    group by cur.code,cur.fyear,cur.iso3,cur.sic2;
quit;
data payout_history;
  set payout_history;
  if payout_n ne 3 or payout_year_n ne 3 then payout_raw=.;
run;
data roe_firm3;
  set roe_firm3;
  if 60<=sic2 and sic2<70 then sector=3;
  else if 70<=sic2 and sic2<90 then sector=2;
  else sector=1;
  if roe_n=3 and roe_year_n=3;
run;
proc means data=roe_firm3 noprint nway;
  class iso3 target_year sector;
  var roe3;
  output out=roe_sector(drop=_type_ _freq_) median=roe_target n=roe_target_n;
run;
proc means data=roe_firm3 noprint nway;
  class iso3 target_year;
  var roe3;
  output out=roe_country(drop=_type_ _freq_) median=roe_country_target n=roe_country_n;
run;

/* Build one bounded InfoCode list per FYE year before accessing the large daily table. */
proc sort data=bundle_screen(where=(period_screen=1 and currency_bundle=1 and
       positive12=1 and positive_growth=1 and not missing(InfoCode)))
       out=daily_keys nodupkey;
  by fyear InfoCode;
run;
%macro pull_daily;
%do y=1992 %to 2001;
  proc sql noprint;
    select InfoCode into :idlist separated by ','
    from daily_keys where fyear=&y;
    select count(*) into :nid trimmed from daily_keys where fyear=&y;
  quit;
  %if &nid>0 %then %do;
    %if %length(%superq(idlist))>60000 %then %do;
      %put ERROR: Daily InfoCode list exceeded the SAS macro-variable limit for FYE year &y.;
      %abort cancel;
    %end;
    %let ylo=%eval(&y-1);
    %let yhi=%eval(&y+1);
    data daily_&y;
      set d4.wrds_ds2dsf(keep=InfoCode MarketDate RI close adjclose CumAdjFactor AdjType
        currency IsPrimQt
        where=(InfoCode in (&idlist) and MarketDate>="01jan&ylo"d and MarketDate<="31dec&yhi"d));
      if not missing(InfoCode) and not missing(MarketDate) and not missing(RI);
    run;
  %end;
  %else %do;
    data daily_&y;
      length InfoCode MarketDate RI close adjclose CumAdjFactor AdjType IsPrimQt 8 currency $3;
      stop;
    run;
  %end;
%end;
%mend;
%pull_daily
data daily_stack;
  set daily_1992-daily_2001;
run;
proc sort data=daily_stack out=daily_unique nodupkey;
  by InfoCode MarketDate;
run;

/* Thirteen levels: month+10 snapshot (or the latest preceding day) and twelve prior month-end levels. */
data target_months;
  set bundle_screen(where=(period_screen=1 and currency_bundle=1 and positive12=1 and positive_growth=1));
  snapmonth=intnx('month',STATPERS,0,'begin');
  do offset=0 to 12;
    target_month=intnx('month',snapmonth,-offset,'begin');
    if offset=0 then target_date=STATPERS;
    else target_date=intnx('month',target_month,0,'end');
    target_low=intnx('month',target_month,0,'begin');
    output;
  end;
  format target_month target_date target_low date9.;
run;
proc sql;
  create table endpoint_dates as
    select t.source,t.TICKER,t.STATPERS,t.code,t.fye,t.fyear,t.iso3,t.sic,t.InfoCode,t.offset,
      max(d.MarketDate) as endpoint format=date9.
    from target_months as t left join daily_unique as d
      on t.InfoCode=d.InfoCode and d.MarketDate>=t.target_low and d.MarketDate<=t.target_date
    group by t.source,t.TICKER,t.STATPERS,t.code,t.fye,t.fyear,t.iso3,t.sic,t.InfoCode,t.offset;
  create table endpoints as
    select a.*,d.RI,d.close,d.adjclose,d.CumAdjFactor,d.AdjType,d.currency,d.IsPrimQt
    from endpoint_dates as a left join daily_unique as d
      on a.InfoCode=d.InfoCode and a.endpoint=d.MarketDate;
quit;
proc sort data=endpoints; by source TICKER STATPERS code fye offset; run;
data price_return;
  set endpoints;
  by source TICKER STATPERS code fye;
  array rlev[13] ri0-ri12;
  array clv[13] close0-close12;
  array cyv[13] $3 currency0-currency12;
  array adlv[13] adjclose0-adjclose12;
  array cfv[13] factor0-factor12;
  array atv[13] adjtype0-adjtype12;
  array monthret[12] monthret1-monthret12;
  retain ri0-ri12 close0-close12 currency0-currency12 adjclose0-adjclose12 factor0-factor12 adjtype0-adjtype12;
  if first.fye then call missing(of ri0-ri12 close0-close12 currency0-currency12
    adjclose0-adjclose12 factor0-factor12 adjtype0-adjtype12);
  rlev[offset+1]=RI;
  clv[offset+1]=close;
  cyv[offset+1]=currency;
  adlv[offset+1]=adjclose;
  cfv[offset+1]=CumAdjFactor;
  atv[offset+1]=AdjType;
  if last.fye then do;
    ri_n=n(of ri0-ri12);
    price=close0;
    price_currency=currency0;
    adjprice=adjclose0;
    split_factor=factor0;
    price_adjtype=adjtype0;
    retvar=.;
    if ri_n=13 then do;
      do k=1 to 12;
        monthret[k]=rlev[k]/rlev[k+1]-1;
      end;
      retvar=std(of monthret1-monthret12);
    end;
    output;
  end;
  keep source TICKER STATPERS code fye fyear iso3 sic InfoCode price price_currency
       adjprice split_factor price_adjtype retvar ri_n ri0-ri12 close0-close12 currency0-currency12;
run;
/* Merge annual Worldscope data, payouts, ROE target, macro series and daily price returns. */
proc sql;
  create table firm_inputs0 as
    select x.*,s.eps as ws_eps,s.dps as ws_dps,s.bvps,s.bvps_source,
      s.date_ as stock_date,s.ITEM5301 as stock_shares,s.ITEM5476 as bvps_5476,s.ITEM5491 as bvps_5491,
      f.ITEM2999,f.ITEM3501,f.ITEM7210,f.ITEM7220,f.ITEM8301,
      p.payout_n,p.payout_raw,
      r.roe_target,r.roe_target_n,rc.roe_country_target,rc.roe_country_n,
      m.infl,m.infl_ann,m.infl_alt,m.infl_source,m.infl_hist,m.cpi_months,m.gdp_sd,m.gdp_n,m.fx_cv,m.fx_n,
      i.DISREQ,i.SECREG,i.LAW,
      q.price,q.price_currency,q.adjprice,q.split_factor,q.price_adjtype,q.retvar,q.ri_n
    from bundle_screen as x
    inner join ws_key as f on x.code=f.code and x.fye=f.fye
    left join stock_key_valid as s on x.code=s.code and x.year_=s.year_ and x.seq=s.seq
    left join payout_history as p on x.code=p.code and x.fye=p.fye
    left join roe_sector as r on x.iso3=r.iso3 and x.fyear=r.target_year and r.sector=x.sector
    left join roe_country as rc on x.iso3=rc.iso3 and x.fyear=rc.target_year
    left join macro_country_year as m on x.iso3=m.iso3 and x.fyear=m.year
    left join country_index as i on x.iso3=i.iso3
    left join price_return as q on x.source=q.source and x.TICKER=q.TICKER and
      x.STATPERS=q.STATPERS and x.code=q.code and x.fye=q.fye;
quit;

/* Country-year medians determine payout fallback and MACVAR inputs. */
proc sort data=firm_inputs0; by iso3 fyear; run;
proc means data=firm_inputs0 noprint nway;
  class iso3 fyear;
  var payout_raw;
  output out=payout_country(drop=_type_ _freq_) median=payout_country_median n=payout_country_n;
run;
proc sort data=payout_country; by iso3 fyear; run;
data firm_inputs;
  merge firm_inputs0 payout_country;
  by iso3 fyear;
  scale_case=0;
  scale_factor=1;
  payout=payout_raw;
  if missing(payout) or payout<0 or payout>1 then payout=payout_country_median;
  if payout<0 or payout>1 then payout=.;
  if missing(roe_target) or roe_target<0 then roe_target=roe_country_target;
  infl_rep=infl;
  if not missing(infl) and infl<0 and not missing(infl_hist) then infl_rep=infl_hist;
  infl_rep_alt=infl_alt;
  if not missing(infl_alt) and infl_alt<0 and not missing(infl_hist) then infl_rep_alt=infl_hist;
  stock_date_available=(not missing(stock_date) and stock_date<=STATPERS);
  stock_date_future=(not missing(stock_date) and stock_date>STATPERS);
  if not missing(stock_shares) and stock_shares>0 and not missing(ITEM3501) and ITEM3501>0 then
    implied_bvps=ITEM3501/stock_shares;
  if not missing(bvps) and not missing(implied_bvps) and implied_bvps>0 then
    bvps_basis_ratio=bvps/implied_bvps;
  if ITEM2999>0 and ITEM7210>0 then do;
    size=log(ITEM7210);
    bmr=ITEM7220/ITEM7210;
  end;
  if price>0 and not missing(actual1) and actualcurr=curr1 then fbias=(mean1-actual1)/price;
  if not missing(price) and price>0 and not missing(eps1) and eps1>0 then price_eps1=price/eps1;
  if not missing(price) and price>0 and not missing(ws_eps) and ws_eps>0 then price_ws_eps=price/ws_eps;
  if not missing(eps1) and eps1>0 and not missing(ws_eps) and ws_eps>0 then forecast_ws_eps=eps1/ws_eps;
  if price_currency ne curr1 then currency_price_match=0; else currency_price_match=1;
  if PrimISO ne iso3 then country_link_match=0; else country_link_match=1;
  if price>0 and not missing(adjprice) then adj_price_ratio=adjprice/price;
  if not missing(unadj1) and unadj1 ne 0 then forecast_basis1=eps1/unadj1;
  if not missing(unadj2) and unadj2 ne 0 then forecast_basis2=eps2/unadj2;
  stable_basis=0;
  if not missing(forecast_basis1) and not missing(forecast_basis2) and
     unadjcurr1=curr1 and unadjcurr2=curr2 and not missing(adj_price_ratio) and
     not missing(bvps_basis_ratio) and abs(forecast_basis1-1)<=.01 and
     abs(forecast_basis2-1)<=.01 and abs(adj_price_ratio-1)<=.01 and
     abs(bvps_basis_ratio-1)<=.01 then stable_basis=1;
  if stable_basis=1 and eps3_imputed=0 and not missing(eps3) then do;
    if missing(unadj3) or unadj3=0 or unadjcurr3 ne curr3 or abs(eps3/unadj3-1)>.01 then stable_basis=0;
  end;
  if stable_basis=1 and eps4_imputed=0 and not missing(eps4) then do;
    if missing(unadj4) or unadj4=0 or unadjcurr4 ne curr4 or abs(eps4/unadj4-1)>.01 then stable_basis=0;
  end;
  if stable_basis=1 and eps5_imputed=0 and not missing(eps5) then do;
    if missing(unadj5) or unadj5=0 or unadjcurr5 ne curr5 or abs(eps5/unadj5-1)>.01 then stable_basis=0;
  end;
run;
proc sql;
  create table currency_check as
    select iso3,idroute,fyear,curr0,curr1,curr2,curr3,curr4,curr5,
      actualcurr,price_currency,PrimISOCurrCode,
      count(*) as linked_firmyears,
      sum(currency_bundle=1) as bundle_currency_match,
      sum(not missing(price_currency) and not missing(curr1) and price_currency=curr1) as price_currency_match,
      sum(country_link_match=1) as country_match,
      sum(not missing(PrimISOCurrCode) and not missing(curr1) and curr1=PrimISOCurrCode) as latest_currency_match,
      sum(missing(PrimISOCurrCode)) as missing_link_currency,
      sum(not missing(split_factor)) as split_factor_present
    from firm_inputs group by iso3,idroute,fyear,curr0,curr1,curr2,curr3,curr4,curr5,
      actualcurr,price_currency,PrimISOCurrCode;
  create table basis_check as
    select source,idroute,iso3,fyear,count(*) as linked_firmyears,
      sum(not missing(unadj1) and not missing(eps1)) as matched_fy1_unadjusted,
      sum(not missing(unadj2) and not missing(eps2)) as matched_fy2_unadjusted,
      sum(not missing(forecast_basis1)) as fy1_basis_ratio_count,
      sum(not missing(forecast_basis2)) as fy2_basis_ratio_count,
      sum(stable_basis=1) as stable_basis_firmyears,
      sum(stock_date_available) as stock_date_available,
      sum(stock_date_future) as stock_date_future,
      sum(bvps_source=1) as item5491_primary,
      sum(bvps_source=2) as item5476_fallback
    from firm_inputs group by source,idroute,iso3,fyear;
  create table worldscope_quality as
    select 'FUNDA' as source length=5,count(*) as source_keys,
      sum(distinct_rows=1) as unique_keys,sum(distinct_rows>1) as conflicting_keys,
      (select count(*) from funda_identical_removed) as exact_duplicate_rows
    from funda_key_count
    union all
    select 'STOCK' as source length=5,count(*) as source_keys,
      sum(distinct_rows=1) as unique_keys,sum(distinct_rows>1) as conflicting_keys,
      (select count(*) from stock_identical_removed) as exact_duplicate_rows
    from stock_key_count;
quit;
proc means data=firm_inputs noprint nway;
  class source idroute iso3 fyear;
  var forecast_basis1 forecast_basis2 adj_price_ratio bvps_basis_ratio;
  output out=basis_distribution(drop=_type_ _freq_)
    n(forecast_basis1)=n_fy1 median(forecast_basis1)=med_fy1 p10(forecast_basis1)=p10_fy1 p90(forecast_basis1)=p90_fy1
    n(forecast_basis2)=n_fy2 median(forecast_basis2)=med_fy2 p10(forecast_basis2)=p10_fy2 p90(forecast_basis2)=p90_fy2
    n(adj_price_ratio)=n_price median(adj_price_ratio)=med_price p10(adj_price_ratio)=p10_price p90(adj_price_ratio)=p90_price
    n(bvps_basis_ratio)=n_bvps median(bvps_basis_ratio)=med_bvps p10(bvps_basis_ratio)=p10_bvps p90(bvps_basis_ratio)=p90_bvps;
run;
proc means data=firm_inputs noprint nway missing;
  class iso3 fyear curr1 price_currency;
  var price_eps1 price_ws_eps forecast_ws_eps;
  output out=currency_scale_distribution(drop=_type_ _freq_)
    n(price_eps1)=n_price_eps1 median(price_eps1)=med_price_eps1 p10(price_eps1)=p10_price_eps1 p90(price_eps1)=p90_price_eps1
    n(price_ws_eps)=n_price_ws_eps median(price_ws_eps)=med_price_ws_eps p10(price_ws_eps)=p10_price_ws_eps p90(price_ws_eps)=p90_price_ws_eps
    n(forecast_ws_eps)=n_forecast_ws_eps median(forecast_ws_eps)=med_forecast_ws_eps p10(forecast_ws_eps)=p10_forecast_ws_eps p90(forecast_ws_eps)=p90_forecast_ws_eps;
run;
proc means data=firm_inputs(where=(iso3='GBR' and curr1='BPN' and price_currency='GBP')) noprint nway;
  class fyear;
  var bvps_basis_ratio price_eps1 price_ws_eps forecast_ws_eps;
  output out=bpn_scale_distribution(drop=_type_ _freq_)
    n(bvps_basis_ratio)=n_bvps median(bvps_basis_ratio)=med_bvps p10(bvps_basis_ratio)=p10_bvps p90(bvps_basis_ratio)=p90_bvps
    n(price_eps1)=n_price_eps1 median(price_eps1)=med_price_eps1
    n(price_ws_eps)=n_price_ws_eps median(price_ws_eps)=med_price_ws_eps
    n(forecast_ws_eps)=n_forecast_ws_eps median(forecast_ws_eps)=med_forecast_ws_eps;
run;

/* FCMP evaluates the four Appendix A valuation equations at their own annualized return. */
proc fcmp outlib=work.funcs.values;
  function ct_value(r,bv0,p,g,payout,e1,e2,e3,e4,e5);
    array e[5] / nosymbols; array b[5] / nosymbols;
    e[1]=e1; e[2]=e2; e[3]=e3; e[4]=e4; e[5]=e5;
    if r<=g then return(.);
    b[1]=bv0; pv=bv0;
    do t=1 to 5;
      ri=e[t]-r*b[t];
      pv=pv+ri/(1+r)**t;
      if t<5 then b[t+1]=b[t]+e[t]-payout*e[t];
    end;
    terminal=(e5-r*b[5])*(1+g)/((r-g)*(1+r)**5);
    return(pv+terminal-p/(1+r)**(10/12));
  endsub;
  function gls_value(r,bv0,p,payout,target,e1,e2,e3);
    array e[12] / nosymbols; array b[12] / nosymbols; array q[12] / nosymbols;
    e[1]=e1; e[2]=e2; e[3]=e3; b[1]=bv0; pv=bv0;
    bv1=bv0+e1*(1-payout);
    bv2=bv1+e2*(1-payout);
    roe3x=e3/bv2;
    targetx=target/100;
    do t=1 to 12;
      if t=1 then e[t]=e1;
      else if t=2 then e[t]=e2;
      else if t=3 then e[t]=e3;
      else do;
        roet=roe3x+(targetx-roe3x)*(t-3)/9;
        e[t]=roet*b[t];
      end;
      q[t]=e[t]-r*b[t];
      if t<=11 then pv=pv+q[t]/(1+r)**t;
      if t<12 then b[t+1]=b[t]+e[t]-payout*e[t];
    end;
    terminal=q[12]/(r*(1+r)**11);
    return(pv+terminal-p/(1+r)**(10/12));
  endsub;
  function oj_value(r,p,g,payout,e1,e2,gs);
    if r<=g then return(.);
    return((e1/r)*(gs+r*payout-g)/(r-g)-p/(1+r)**(10/12));
  endsub;
  function peg_value(r,p,payout,e1,e2);
    if r<=0 then return(.);
    return((e2+r*payout*e1-e1)/(r*r)-p/(1+r)**(10/12));
  endsub;
run;
options cmplib=work.funcs;

/* Compute root success and residual-income model counts without tuning to published values. */
%macro run_roots(in=,out=);
data &out;
  set &in;
  length ravg root_alt 8;
  call missing(of r_ct r_gls r_oj r_peg n_ct n_gls n_oj n_peg
       resid_ct resid_gls resid_oj resid_peg ok_ct ok_gls ok_oj ok_peg ravg root_alt
       peg_change_positive);
  if not(period_screen or 0) then do; model_screen=1; output; return; end;
  if not(currency_bundle or 0) then do; model_screen=2; output; return; end;
  if not(positive12 or 0) then do; model_screen=3; output; return; end;
  if not(positive_growth or 0) then do; model_screen=4; output; return; end;
  if not(positive_all or 0) then do; model_screen=5; output; return; end;
  if nmiss(eps1,eps2,eps3,eps4,eps5,ltg,payout,bvps,price,infl_alt,retvar,
           size,bmr,fbias)=0 and
     (infl_alt>=0 or not missing(infl_hist)) then model_screen=0;
  else model_screen=6;
  if model_screen ne 0 then do; output; return; end;
  g_terminal=infl_alt;
  if not missing(g_terminal) and g_terminal<0 then g_terminal=infl_hist;
  if g_terminal>.25 then do; model_screen=7; output; return; end;
  if payout=. then do; model_screen=8; output; return; end;
  if bvps<=0 or price<=0 then do; model_screen=9; output; return; end;
  if currency_price_match ne 1 then do; model_screen=10; output; return; end;
  if country_link_match ne 1 then do; model_screen=11; output; return; end;

  /* CT: scan positive rates above terminal growth, then bisect the unique bracket. */
  lower=max(.0000001,g_terminal+1e-7); upper=5; roots=0; root=.;
  step=(upper-lower)/1000; last_r=lower;
  r=last_r; ct_f=ct_value(r,bvps,price,g_terminal,payout,eps1,eps2,eps3,eps4,eps5);
  last_f=ct_f;
  if not missing(last_f) and last_f=0 then do; roots+1; root=last_r; end;
  do grid=1 to 1000;
    r=lower+grid*step;
    ct_f=ct_value(r,bvps,price,g_terminal,payout,eps1,eps2,eps3,eps4,eps5);
    if not missing(last_f) and not missing(ct_f) then do;
      if ct_f=0 and last_f ne 0 then do; roots+1; root=r; end;
      else if last_f ne 0 and last_f*ct_f<0 then do;
        roots+1; lo=last_r; hi=r; flo=last_f;
        do iter=1 to 60;
          mid=(lo+hi)/2;
          mid_f=ct_value(mid,bvps,price,g_terminal,payout,eps1,eps2,eps3,eps4,eps5);
          if abs(mid_f)<1e-12 then leave;
          if flo*mid_f<=0 then hi=mid; else do; lo=mid; flo=mid_f; end;
        end;
        root=(lo+hi)/2;
      end;
    end;
    last_r=r; last_f=ct_f;
  end;
  n_ct=roots; r_ct=root;
  if not missing(r_ct) then resid_ct=ct_value(r_ct,bvps,price,g_terminal,payout,eps1,eps2,eps3,eps4,eps5);
  if n_ct=1 and not missing(r_ct) and r_ct>g_terminal and r_ct>0 and not missing(resid_ct) and abs(resid_ct)<=.001 then ok_ct=1; else ok_ct=0;

  /* GLS: three explicit years, ROE fades linearly to the country-sector target by year 12. */
  if not missing(roe_target) then do;
    lower=.0000001; upper=5; roots=0; root=.; step=(upper-lower)/1000; last_r=lower;
    r=last_r; gls_f=gls_value(r,bvps,price,payout,roe_target,eps1,eps2,eps3);
    last_f=gls_f;
    if not missing(last_f) and last_f=0 then do; roots+1; root=last_r; end;
    do grid=1 to 1000;
      r=lower+grid*step;
      gls_f=gls_value(r,bvps,price,payout,roe_target,eps1,eps2,eps3);
      if not missing(last_f) and not missing(gls_f) then do;
        if gls_f=0 and last_f ne 0 then do; roots+1; root=r; end;
        else if last_f ne 0 and last_f*gls_f<0 then do;
          roots+1; lo=last_r; hi=r; flo=last_f;
          do iter=1 to 60;
            mid=(lo+hi)/2;
            mid_f=gls_value(mid,bvps,price,payout,roe_target,eps1,eps2,eps3);
            if abs(mid_f)<1e-12 then leave;
            if flo*mid_f<=0 then hi=mid; else do; lo=mid; flo=mid_f; end;
          end;
          root=(lo+hi)/2;
        end;
      end;
      last_r=r; last_f=gls_f;
    end;
    n_gls=roots; r_gls=root;
    if not missing(r_gls) then resid_gls=gls_value(r_gls,bvps,price,payout,roe_target,eps1,eps2,eps3);
    if n_gls=1 and not missing(r_gls) and r_gls>0 and not missing(resid_gls) and abs(resid_gls)<=.001 then ok_gls=1; else ok_gls=0;
  end;

  /* OJ retains its inflation lower bound; the part-year price correction makes the root nonlinear. */
  gs=((eps2/eps1-1)+ltg)/2;
  if eps2>eps1 then do;
    lower=max(.0000001,g_terminal+1e-7); upper=5; roots=0; root=.; step=(upper-lower)/1000; last_r=lower;
    r=last_r; oj_f=oj_value(r,price,g_terminal,payout,eps1,eps2,gs); last_f=oj_f;
    if not missing(last_f) and last_f=0 then do; roots+1; root=last_r; end;
    do grid=1 to 1000;
      r=lower+grid*step; oj_f=oj_value(r,price,g_terminal,payout,eps1,eps2,gs);
      if not missing(last_f) and not missing(oj_f) then do;
        if oj_f=0 and last_f ne 0 then do; roots+1; root=r; end;
        else if last_f ne 0 and last_f*oj_f<0 then do;
          roots+1; lo=last_r; hi=r; flo=last_f;
          do iter=1 to 60;
            mid=(lo+hi)/2; mid_f=oj_value(mid,price,g_terminal,payout,eps1,eps2,gs);
            if abs(mid_f)<1e-12 then leave;
            if flo*mid_f<=0 then hi=mid; else do; lo=mid; flo=mid_f; end;
          end;
          root=(lo+hi)/2;
        end;
      end;
      last_r=r; last_f=oj_f;
    end;
    n_oj=roots; r_oj=root;
    if not missing(r_oj) then resid_oj=oj_value(r_oj,price,g_terminal,payout,eps1,eps2,gs);
    if n_oj=1 and not missing(r_oj) and r_oj>g_terminal and r_oj>0 and not missing(resid_oj) and abs(resid_oj)<=.001 then ok_oj=1; else ok_oj=0;
  end; else do; n_oj=0; ok_oj=0; end;

  d1=payout*eps1;
  lower=.0000001; upper=5; roots=0; root=.; step=(upper-lower)/1000; last_r=lower;
  r=last_r; peg_f=peg_value(r,price,payout,eps1,eps2); last_f=peg_f;
  if not missing(last_f) and last_f=0 then do; roots+1; root=last_r; end;
    do grid=1 to 1000;
      r=lower+grid*step; peg_f=peg_value(r,price,payout,eps1,eps2);
      if not missing(last_f) and not missing(peg_f) then do;
        if peg_f=0 and last_f ne 0 then do; roots+1; root=r; end;
        else if last_f ne 0 and last_f*peg_f<0 then do;
          roots+1; lo=last_r; hi=r; flo=last_f;
          do iter=1 to 60;
            mid=(lo+hi)/2; mid_f=peg_value(mid,price,payout,eps1,eps2);
            if abs(mid_f)<1e-12 then leave;
            if flo*mid_f<=0 then hi=mid; else do; lo=mid; flo=mid_f; end;
          end;
          root=(lo+hi)/2;
        end;
      end;
      last_r=r; last_f=peg_f;
    end;
  n_peg=roots; r_peg=root;
  if not missing(r_peg) then do;
    resid_peg=peg_value(r_peg,price,payout,eps1,eps2);
    peg_change_positive=(eps2+r_peg*d1-eps1)>0;
  end;
  if n_peg=1 and not missing(r_peg) and r_peg>0 and peg_change_positive=1 and
     not missing(resid_peg) and abs(resid_peg)<=.001 then ok_peg=1; else ok_peg=0;
  if ok_ct=1 and ok_gls=1 and ok_oj=1 and ok_peg=1 then do;
    ravg=mean(r_ct,r_gls,r_oj,r_peg);
    model_screen=0;
  end;
  else model_screen=12;
  output;
  keep source idroute TICKER STATPERS code fye fyear iso3 sic sic2 sector strict_thu InfoCode
       r_ct r_gls r_oj r_peg ravg root_alt n_ct n_gls n_oj n_peg
       ok_ct ok_gls ok_oj ok_peg resid_ct resid_gls resid_oj resid_peg
       model_screen price retvar size bmr fbias infl infl_rep infl_hist g_terminal payout
       ITEM7210 ITEM7220 ITEM2999 ITEM3501 ITEM8301 roe_target roe_target_n
       stock_date stock_date_available stock_date_future stock_shares bvps bvps_source implied_bvps bvps_basis_ratio
       adj_price_ratio forecast_basis1 forecast_basis2 stable_basis split_factor price_adjtype
       currency_bundle currency_price_match country_link_match period_screen
       positive12 positive_growth positive_all section_nonnegative growth_imputed eps3_imputed eps4_imputed eps5_imputed
       positive_ct positive_gls positive_oj positive_peg
       ct_input_ok gls_input_ok oj_input_ok peg_input_ok peg_change_positive
       infl_ann infl_alt infl_source infl_rep_alt cpi_months gdp_sd fx_cv gdp_n fx_n DISREQ SECREG LAW
       ri_n scale_case scale_factor;
run;
%mend run_roots;

%run_roots(in=firm_inputs,out=firm_root);

/* Separate GBP/BPN sensitivity: forecasts stay in pence; GBP price and book/share are converted once. */
data firm_inputs_bpn;
  set firm_inputs(where=(iso3='GBR' and curr1='BPN' and price_currency='GBP'));
  scale_case=1;
  scale_factor=100;
  price=100*price;
  bvps=100*bvps;
  currency_price_match=1;
  fbias=.;
  if price>0 and not missing(actual1) and actualcurr=curr1 then fbias=(mean1-actual1)/price;
run;
%run_roots(in=firm_inputs_bpn,out=firm_root_bpn);

/* Country-year aggregation precedes minimum-cell, inflation and institutional screens. */
proc means data=firm_root(where=(model_screen=0)) noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl gdp_sd fx_cv strict_thu
      disreq secreg law;
  output out=countryyear0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl)=infl median(infl_rep)=infl_rep
    min(strict_thu)=strict_thu
    median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv median(disreq)=disreq
    median(secreg)=secreg median(law)=law;
run;
data countryyear0;
  set countryyear0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;

/* Campbell 1996 SIC grouping, and country-year percentage shares. */
data firm_industry;
  set firm_root(where=(model_screen=0));
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry where not missing(group) group by iso3,fyear,group;
  create table industry_total as
    select iso3,fyear,count(*) as n_industry
    from firm_root where model_screen=0 group by iso3,fyear;
  create table industry_share as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts as a inner join industry_total as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share; by iso3 fyear group; run;
data industry_wide;
  set industry_share;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide;
  set industry_wide;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear0; by iso3 fyear; run;
proc sort data=industry_wide; by iso3 fyear; run;
data countryyear_screen;
  merge countryyear0(in=a) industry_wide;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  screen_infl_negative=(not missing(infl) and infl<0);
  screen_infl_zero=(not missing(infl) and infl=0);
  countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table countryyear_attrition as
    select fyear,count(*) as countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_inflation,
      sum(screen_infl_gt25) as raw_inflation_over_25,
      sum(screen_infl_negative) as negative_raw_inflation,
      sum(screen_infl_zero) as zero_raw_inflation,
      sum(strict_thu=1) as strict_thursday_countryyears,
      sum(strict_thu=0) as non_thursday_countryyears,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(countryyear_pass) as passed_countryyear_screen
    from countryyear_screen
    group by fyear;
quit;
data countryyear1;
  set countryyear_screen(where=(countryyear_pass=1));
run;

/* Annual fallback sample keeps monthly inflation where observed and fills missing months with the annual headline rate. */
proc means data=firm_root(where=(model_screen=0)) noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl_alt infl_rep_alt gdp_sd fx_cv strict_thu
      disreq secreg law;
  output out=countryyear_ann0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl_alt)=infl median(infl_rep_alt)=infl_rep
    min(strict_thu)=strict_thu median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv
    median(disreq)=disreq median(secreg)=secreg median(law)=law;
run;
data countryyear_ann0;
  set countryyear_ann0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;

/* Annual-fallback sample industry shares use its own contributing firm roots. */
data firm_industry_ann;
  set firm_root(where=(model_screen=0));
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts_ann as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry_ann where not missing(group) group by iso3,fyear,group;
  create table industry_total_ann as
    select iso3,fyear,count(*) as n_industry
    from firm_root where model_screen=0 group by iso3,fyear;
  create table industry_share_ann as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts_ann as a inner join industry_total_ann as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share_ann; by iso3 fyear group; run;
data industry_wide_ann;
  set industry_share_ann;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide_ann;
  set industry_wide_ann;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear_ann0; by iso3 fyear; run;
proc sort data=industry_wide_ann; by iso3 fyear; run;
data countryyear_ann_screen;
  merge countryyear_ann0(in=a) industry_wide_ann;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  screen_infl_negative=(not missing(infl) and infl<0);
  screen_infl_zero=(not missing(infl) and infl=0);
  ann_countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table countryyear_ann_attrition as
    select fyear,count(*) as countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_annual_or_monthly_infl,
      sum(screen_infl_gt25) as inflation_over_25,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(ann_countryyear_pass) as passed_countryyear_screen
    from countryyear_ann_screen group by fyear;
quit;
proc sort data=countryyear_ann_screen; by iso3 fyear; run;
data countryyear_ann1;
  set countryyear_ann_screen(where=(ann_countryyear_pass=1));
run;

/* MACVAR component medians are estimated on the firm-years that can enter rAVG. */
proc sql;
  create table component_firm as
    select a.code,a.fye,c.iso3,a.fyear,a.ITEM2999,a.ITEM7210,a.ITEM8301,
      s.eps as ws_eps,s.ITEM5301
    from funda_key_valid as a inner join company_key_valid as c on a.code=c.code and c.n_country=1
    left join stock_key_valid as s on a.code=s.code and a.year_=s.year_ and a.seq=s.seq;
  create table component_history as
    select cur.code,cur.fye,cur.iso3,cur.fyear,
      std(hist.ws_eps) as eps_sd,count(hist.ws_eps) as eps_n,
      count(distinct case when not missing(hist.ws_eps) then hist.fyear else . end) as eps_year_n,
      std(hist.ITEM8301) as roe_sd,count(hist.ITEM8301) as roe_n,
      count(distinct case when not missing(hist.ITEM8301) then hist.fyear else . end) as roe_year_n,
      cur.ITEM2999/cur.ITEM5301 as assets_ps
    from component_firm as cur left join component_firm as hist
      on cur.code=hist.code and hist.fyear between cur.fyear-4 and cur.fyear
      and hist.fye<=cur.fye and hist.ITEM5301>0
    group by cur.code,cur.fye,cur.iso3,cur.fyear,cur.ITEM2999,cur.ITEM7210,cur.ITEM8301,cur.ITEM5301;
  create table history_window_diagnostic as
    select 'payout3' as history length=12,count(*) as target_count,
      sum(payout_n=3) as count_only_count,
      sum(payout_n=3 and payout_year_n=3) as distinct_fye_count
    from payout_history
    union all
    select 'gls_roe3' as history length=12,count(*) as target_count,
      sum(roe_n=3) as count_only_count,
      sum(roe_n=3 and roe_year_n=3) as distinct_fye_count
    from roe_firm3
    union all
    select 'macvar_eps5' as history length=12,count(*) as target_count,
      sum(eps_n=5) as count_only_count,
      sum(eps_n=5 and eps_year_n=5) as distinct_fye_count
    from component_history
    union all
    select 'macvar_roe5' as history length=12,count(*) as target_count,
      sum(roe_n=5) as count_only_count,
      sum(roe_n=5 and roe_year_n=5) as distinct_fye_count
    from component_history;
  create table component_final as
    select h.*,m.gdp_sd,m.fx_cv
    from component_history as h inner join firm_root as r
      on h.code=r.code and h.fye=r.fye and r.model_screen=0 and not missing(r.infl)
    left join macro_country_year as m on h.iso3=m.iso3 and h.fyear=m.year;
  create table component_final_alt as
    select h.*,m.gdp_sd,m.fx_cv
    from component_history as h inner join firm_root as r
      on h.code=r.code and h.fye=r.fye and r.model_screen=0
    left join macro_country_year as m on h.iso3=m.iso3 and h.fyear=m.year;
quit;
data component_final;
  set component_final;
  if eps_n=5 and eps_year_n=5 and roe_n=5 and roe_year_n=5 and assets_ps>0 then do;
    epsvar=eps_sd/assets_ps;
    roevar=roe_sd;
  end;
run;
proc means data=component_final(where=(not missing(epsvar) and not missing(roevar))) noprint nway;
  class iso3 fyear;
  var epsvar roevar gdp_sd fx_cv;
  output out=component_median(drop=_type_ _freq_)
       median(epsvar)=epsvar median(roevar)=roevar median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv
       n(epsvar)=epsvar_n n(roevar)=roevar_n n(gdp_sd)=gdp_n n(fx_cv)=fx_n;
run;
data component_final_alt;
  set component_final_alt;
  if eps_n=5 and eps_year_n=5 and roe_n=5 and roe_year_n=5 and assets_ps>0 then do;
    epsvar=eps_sd/assets_ps;
    roevar=roe_sd;
  end;
run;
proc means data=component_final_alt(where=(not missing(epsvar) and not missing(roevar))) noprint nway;
  class iso3 fyear;
  var epsvar roevar gdp_sd fx_cv;
  output out=component_median_alt(drop=_type_ _freq_)
       median(epsvar)=epsvar median(roevar)=roevar median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv
       n(epsvar)=epsvar_n n(roevar)=roevar_n n(gdp_sd)=gdp_n n(fx_cv)=fx_n;
run;
proc export data=history_window_diagnostic outfile='data/history_window_diagnostic.csv' dbms=csv replace; run;
proc princomp data=component_median out=pc_scores outstat=pc_stat noprint;
  var epsvar roevar gdp_sd fx_cv;
run;
proc export data=pc_stat outfile='data/macvar_primary_pc.csv' dbms=csv replace; run;
data _null_;
  set pc_stat(where=(_TYPE_='SCORE' and _NAME_='Prin1'));
  if epsvar<0 then call symputx('pcsign',-1,'g'); else call symputx('pcsign',1,'g');
run;
data macvar;
  set pc_scores;
  macvar=Prin1*&pcsign;
  keep iso3 fyear macvar;
run;
proc sql;
  create table component_final_bpn as
    select h.*,m.gdp_sd,m.fx_cv
    from component_history as h inner join firm_root_bpn as r
      on h.code=r.code and h.fye=r.fye and r.model_screen=0 and not missing(r.infl)
    left join macro_country_year as m on h.iso3=m.iso3 and h.fyear=m.year;
quit;
data component_final_bpn;
  set component_final_bpn;
  if eps_n=5 and eps_year_n=5 and roe_n=5 and roe_year_n=5 and assets_ps>0 then do;
    epsvar=eps_sd/assets_ps;
    roevar=roe_sd;
  end;
run;
proc means data=component_final_bpn(where=(not missing(epsvar) and not missing(roevar))) noprint nway;
  class iso3 fyear;
  var epsvar roevar gdp_sd fx_cv;
  output out=component_median_bpn(drop=_type_ _freq_)
       median(epsvar)=epsvar median(roevar)=roevar median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv
       n(epsvar)=epsvar_n n(roevar)=roevar_n n(gdp_sd)=gdp_n n(fx_cv)=fx_n;
run;
proc score data=component_median_bpn score=pc_stat out=pc_scores_bpn type=score;
  var epsvar roevar gdp_sd fx_cv;
run;
data macvar_bpn;
  set pc_scores_bpn;
  macvar=Prin1*&pcsign;
  keep iso3 fyear macvar;
run;
proc princomp data=component_median_alt out=pc_scores_alt outstat=pc_stat_alt noprint;
  var epsvar roevar gdp_sd fx_cv;
run;
data _null_;
  set pc_stat_alt(where=(_TYPE_='SCORE' and _NAME_='Prin1'));
  if epsvar<0 then call symputx('pcsign_alt',-1,'g'); else call symputx('pcsign_alt',1,'g');
run;
data macvar_alt;
  set pc_scores_alt;
  macvar_alt=Prin1*&pcsign_alt;
  keep iso3 fyear macvar_alt;
run;
proc sort data=countryyear1; by iso3 fyear; run;
proc sort data=macvar; by iso3 fyear; run;
proc sort data=country_index(keep=iso3) out=country_ids nodupkey; by iso3; run;
data country_ids;
  set country_ids;
  country_id_num=_n_;
  keep iso3 country_id_num;
run;
proc sort data=country_ids; by iso3; run;
data countryyear0_pc;
  merge countryyear1(in=a) macvar;
  by iso3 fyear;
  if a and not missing(macvar);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar,
           strict_thu,ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  year=fyear;
run;
proc sort data=countryyear0_pc; by iso3; run;
data countryyear;
  merge countryyear0_pc(in=a) country_ids;
  by iso3;
  if a;
run;

proc sort data=countryyear_ann1; by iso3 fyear; run;
proc sort data=macvar_alt; by iso3 fyear; run;
data countryyear_ann_pc;
  merge countryyear_ann1(in=a) macvar_alt;
  by iso3 fyear;
  if a and not missing(macvar_alt);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar_alt,
           strict_thu,ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  macvar=macvar_alt;
  year=fyear;
run;
proc sort data=countryyear_ann_pc; by iso3; run;
data countryyear_ann_final;
  merge countryyear_ann_pc(in=a) country_ids;
  by iso3;
  if a;
run;

/* Keep all primary non-UK country-years; rebuild UK from matched roots plus unique BPN roots. */
proc sql;
  create table bpn_overlap as
    select distinct b.code,b.fye
    from firm_root_bpn as b inner join firm_root as p
      on b.code=p.code and b.fye=p.fye and b.model_screen=0 and not missing(b.infl)
      and p.model_screen=0 and not missing(p.infl);
  create table bpn_overlap_summary as
    select count(*) as bpn_code_fye_overlaps_primary
    from bpn_overlap;
  create table bpn_key_count as
    select code,fye,count(*) as n_roots
    from firm_root_bpn where model_screen=0 and not missing(infl)
    group by code,fye;
  create table bpn_ambig_summary as
    select sum(n_roots>1) as bpn_multi_root_code_fye
    from bpn_key_count;
  create table firm_root_bpn_unique as
    select b.* from firm_root_bpn as b inner join bpn_key_count as c
      on b.code=c.code and b.fye=c.fye
    left join bpn_overlap as o on b.code=o.code and b.fye=o.fye
    where c.n_roots=1 and missing(o.code) and b.model_screen=0 and not missing(b.infl);
quit;
data firm_root_uk_scale;
  set firm_root(where=(iso3='GBR' and model_screen=0 and not missing(infl)))
      firm_root_bpn_unique(where=(model_screen=0 and not missing(infl)));
run;

/* GBP/BPN scale sensitivity: monthly CPI only; retain every primary non-UK row downstream. */
proc means data=firm_root_uk_scale noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl infl_rep gdp_sd fx_cv strict_thu
      disreq secreg law;
  output out=countryyear_bpn0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl)=infl median(infl_rep)=infl_rep
    min(strict_thu)=strict_thu median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv
    median(disreq)=disreq median(secreg)=secreg median(law)=law;
run;
data countryyear_bpn0;
  set countryyear_bpn0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;
data firm_industry_bpn;
  set firm_root_uk_scale;
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts_bpn as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry_bpn where not missing(group) group by iso3,fyear,group;
  create table industry_total_bpn as
    select iso3,fyear,count(*) as n_industry
    from firm_root_uk_scale group by iso3,fyear;
  create table industry_share_bpn as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts_bpn as a inner join industry_total_bpn as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share_bpn; by iso3 fyear group; run;
data industry_wide_bpn;
  set industry_share_bpn;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide_bpn;
  set industry_wide_bpn;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear_bpn0; by iso3 fyear; run;
proc sort data=industry_wide_bpn; by iso3 fyear; run;
data countryyear_bpn_screen;
  merge countryyear_bpn0(in=a) industry_wide_bpn;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  bpn_countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table bpn_countryyear_attrition as
    select fyear,count(*) as countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_monthly_infl,
      sum(screen_infl_gt25) as inflation_over_25,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(bpn_countryyear_pass) as passed_countryyear_screen
    from countryyear_bpn_screen group by fyear;
  create table bpn_firm_attrition as
    select fyear,count(*) as bpn_candidates,
      sum(model_screen=0 and not missing(infl)) as four_model_monthly_roots,
      sum(model_screen=0 and missing(infl)) as annual_only_cpi_roots,
      sum(model_screen=1) as bad_period,
      sum(model_screen=2) as forecast_currency_conflict,
      sum(model_screen=3) as nonpositive_fy1_fy2,
      sum(model_screen=4) as no_positive_growth,
      sum(model_screen=5) as nonpositive_forecast_growth,
      sum(model_screen=6) as incomplete_monthly_input,
      sum(model_screen=7) as terminal_growth_over_25,
      sum(model_screen=8) as invalid_payout,
      sum(model_screen=9) as invalid_book_or_price,
      sum(model_screen=10) as price_currency_mismatch,
      sum(model_screen=11) as country_link_mismatch,
      sum(model_screen=12) as root_failure
    from firm_root_bpn group by fyear;
quit;
proc sort data=countryyear_bpn_screen; by iso3 fyear; run;
data countryyear_bpn1;
  set countryyear_bpn_screen(where=(bpn_countryyear_pass=1));
run;
proc sort data=countryyear_bpn1; by iso3 fyear; run;
proc sort data=macvar_bpn; by iso3 fyear; run;
data countryyear_bpn_pc;
  merge countryyear_bpn1(in=a) macvar_bpn;
  by iso3 fyear;
  if a and not missing(macvar);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar,
           strict_thu,ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  year=fyear;
run;
proc sort data=countryyear_bpn_pc; by iso3; run;
data countryyear_bpn_final;
  merge countryyear_bpn_pc(in=a) country_ids;
  by iso3;
  if a;
run;

/* Rebuild the date sensitivity from only firm roots whose STATPERS is the third Thursday. */
proc means data=firm_root(where=(model_screen=0 and not missing(infl) and strict_thu=1)) noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl infl_rep gdp_sd fx_cv disreq secreg law;
  output out=countryyear_strict0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl)=infl median(infl_rep)=infl_rep
    median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv median(disreq)=disreq
    median(secreg)=secreg median(law)=law;
run;
data countryyear_strict0;
  set countryyear_strict0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;
data firm_industry_strict;
  set firm_root(where=(model_screen=0 and not missing(infl) and strict_thu=1));
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts_strict as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry_strict where not missing(group) group by iso3,fyear,group;
  create table industry_total_strict as
    select iso3,fyear,count(*) as n_industry
    from firm_root(where=(model_screen=0 and not missing(infl) and strict_thu=1)) group by iso3,fyear;
  create table industry_share_strict as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts_strict as a inner join industry_total_strict as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share_strict; by iso3 fyear group; run;
data industry_wide_strict;
  set industry_share_strict;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide_strict;
  set industry_wide_strict;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear_strict0; by iso3 fyear; run;
proc sort data=industry_wide_strict; by iso3 fyear; run;
data countryyear_strict_screen;
  merge countryyear_strict0(in=a) industry_wide_strict;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  strict_countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table strict_countryyear_attrition as
    select fyear,count(*) as strict_countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_inflation,
      sum(screen_infl_gt25) as raw_inflation_over_25,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(strict_countryyear_pass) as passed_strict_countryyear_screen
    from countryyear_strict_screen group by fyear;
quit;
proc sort data=countryyear_strict_screen; by iso3 fyear; run;
proc sort data=macvar; by iso3 fyear; run;
data countryyear_strict_pc;
  merge countryyear_strict_screen(in=a) macvar;
  by iso3 fyear;
  if a and strict_countryyear_pass=1 and not missing(macvar);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar,
           ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  year=fyear;
  strict_thu=1;
run;
proc sort data=countryyear_strict_pc; by iso3; run;
data countryyear_strict_final;
  merge countryyear_strict_pc(in=a) country_ids;
  by iso3;
  if a;
run;

/* Rebuild the e3obs sensitivity from eligible firm roots. */
proc means data=firm_root(where=(model_screen=0 and not missing(infl) and eps3_imputed=0)) noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl infl_rep gdp_sd fx_cv disreq secreg law;
  output out=countryyear_e3obs0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl)=infl median(infl_rep)=infl_rep
    median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv median(disreq)=disreq
    median(secreg)=secreg median(law)=law;
run;
data countryyear_e3obs0;
  set countryyear_e3obs0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;
data firm_industry_e3obs;
  set firm_root(where=(model_screen=0 and not missing(infl) and eps3_imputed=0));
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts_e3obs as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry_e3obs where not missing(group) group by iso3,fyear,group;
  create table industry_total_e3obs as
    select iso3,fyear,count(*) as n_industry
    from firm_root(where=(model_screen=0 and not missing(infl) and eps3_imputed=0)) group by iso3,fyear;
  create table industry_share_e3obs as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts_e3obs as a inner join industry_total_e3obs as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share_e3obs; by iso3 fyear group; run;
data industry_wide_e3obs;
  set industry_share_e3obs;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide_e3obs;
  set industry_wide_e3obs;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear_e3obs0; by iso3 fyear; run;
proc sort data=industry_wide_e3obs; by iso3 fyear; run;
data countryyear_e3obs_screen;
  merge countryyear_e3obs0(in=a) industry_wide_e3obs;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  e3obs_countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table e3obs_countryyear_attrition as
    select fyear,count(*) as strict_countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_inflation,
      sum(screen_infl_gt25) as raw_inflation_over_25,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(e3obs_countryyear_pass) as passed_strict_countryyear_screen
    from countryyear_e3obs_screen group by fyear;
quit;
proc sort data=countryyear_e3obs_screen; by iso3 fyear; run;
proc sort data=macvar; by iso3 fyear; run;
data countryyear_e3obs_pc;
  merge countryyear_e3obs_screen(in=a) macvar;
  by iso3 fyear;
  if a and e3obs_countryyear_pass=1 and not missing(macvar);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar,
           ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  year=fyear;
run;
proc sort data=countryyear_e3obs_pc; by iso3; run;
data countryyear_e3obs_final;
  merge countryyear_e3obs_pc(in=a) country_ids;
  by iso3;
  if a;
run;


/* Rebuild the stable sensitivity from eligible firm roots. */
proc means data=firm_root(where=(model_screen=0 and not missing(infl) and stable_basis=1)) noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl infl_rep gdp_sd fx_cv disreq secreg law;
  output out=countryyear_stable0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl)=infl median(infl_rep)=infl_rep
    median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv median(disreq)=disreq
    median(secreg)=secreg median(law)=law;
run;
data countryyear_stable0;
  set countryyear_stable0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;
data firm_industry_stable;
  set firm_root(where=(model_screen=0 and not missing(infl) and stable_basis=1));
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts_stable as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry_stable where not missing(group) group by iso3,fyear,group;
  create table industry_total_stable as
    select iso3,fyear,count(*) as n_industry
    from firm_root(where=(model_screen=0 and not missing(infl) and stable_basis=1)) group by iso3,fyear;
  create table industry_share_stable as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts_stable as a inner join industry_total_stable as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share_stable; by iso3 fyear group; run;
data industry_wide_stable;
  set industry_share_stable;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide_stable;
  set industry_wide_stable;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear_stable0; by iso3 fyear; run;
proc sort data=industry_wide_stable; by iso3 fyear; run;
data countryyear_stable_screen;
  merge countryyear_stable0(in=a) industry_wide_stable;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  stable_countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table stable_countryyear_attrition as
    select fyear,count(*) as strict_countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_inflation,
      sum(screen_infl_gt25) as raw_inflation_over_25,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(stable_countryyear_pass) as passed_strict_countryyear_screen
    from countryyear_stable_screen group by fyear;
quit;
proc sort data=countryyear_stable_screen; by iso3 fyear; run;
proc sort data=macvar; by iso3 fyear; run;
data countryyear_stable_pc;
  merge countryyear_stable_screen(in=a) macvar;
  by iso3 fyear;
  if a and stable_countryyear_pass=1 and not missing(macvar);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar,
           ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  year=fyear;
run;
proc sort data=countryyear_stable_pc; by iso3; run;
data countryyear_stable_final;
  merge countryyear_stable_pc(in=a) country_ids;
  by iso3;
  if a;
run;


/* Rebuild the available sensitivity from eligible firm roots. */
proc means data=firm_root(where=(model_screen=0 and not missing(infl) and stock_date_available=1)) noprint nway;
  class iso3 fyear;
  var ravg r_ct r_gls r_oj r_peg size bmr retvar fbias infl infl_rep gdp_sd fx_cv disreq secreg law;
  output out=countryyear_available0(drop=_type_ _freq_)
    n(ravg)=n_firms median(ravg)=ravg median(r_ct)=rct median(r_gls)=rgls
    median(r_oj)=roj median(r_peg)=rpeg median(size)=size median(bmr)=bmr
    median(retvar)=retvar median(fbias)=fbias median(infl)=infl median(infl_rep)=infl_rep
    median(gdp_sd)=gdp_sd median(fx_cv)=fx_cv median(disreq)=disreq
    median(secreg)=secreg median(law)=law;
run;
data countryyear_available0;
  set countryyear_available0;
  ravg_alt=mean(rct,rgls,roj,rpeg);
run;
data firm_industry_available;
  set firm_root(where=(model_screen=0 and not missing(infl) and stock_date_available=1));
  group=.;
  if sic2 in (13,29) then group=1;
  else if 60<=sic2 and sic2<70 then group=2;
  else if sic2 in (25,30,36,37,50,55,57) then group=3;
  else if sic2 in (10,12,14,24,26,28,33) then group=4;
  else if sic2 in (1,20,21,54) then group=5;
  else if sic2 in (15,16,17,32,52) then group=6;
  else if sic2 in (34,35,38) then group=7;
  else if sic2 in (40,41,42,44,45,47) then group=8;
  else if sic2 in (46,48,49) then group=9;
  else if sic2 in (22,23,31,51,53,56,59) then group=10;
  else if sic2 in (72,73,75,80,82,89) then group=11;
  else if sic2 in (27,58,70,78,79) then group=12;
  if missing(sic) then sic_status=1;
  else if sic<100 or sic>9999 then sic_status=2;
  else if missing(group) then sic_status=3;
  else sic_status=0;
run;
proc sql;
  create table industry_counts_available as
    select iso3,fyear,group,count(*) as n_group
    from firm_industry_available where not missing(group) group by iso3,fyear,group;
  create table industry_total_available as
    select iso3,fyear,count(*) as n_industry
    from firm_root(where=(model_screen=0 and not missing(infl) and stock_date_available=1)) group by iso3,fyear;
  create table industry_share_available as
    select a.iso3,a.fyear,a.group,100*a.n_group/b.n_industry as share
    from industry_counts_available as a inner join industry_total_available as b
      on a.iso3=b.iso3 and a.fyear=b.fyear;
quit;
proc sort data=industry_share_available; by iso3 fyear group; run;
data industry_wide_available;
  set industry_share_available;
  by iso3 fyear;
  array indshare[12] ind01-ind12;
  retain ind01-ind12;
  if first.fyear then call missing(of ind01-ind12);
  indshare[group]=share;
  if last.fyear then output;
  keep iso3 fyear ind01-ind12;
run;
data industry_wide_available;
  set industry_wide_available;
  array indshare[12] ind01-ind12;
  do j=1 to 12;
    if missing(indshare[j]) then indshare[j]=0;
  end;
run;
proc sort data=countryyear_available0; by iso3 fyear; run;
proc sort data=industry_wide_available; by iso3 fyear; run;
data countryyear_available_screen;
  merge countryyear_available0(in=a) industry_wide_available;
  by iso3 fyear;
  if a;
  screen_min5=(n_firms>=5);
  screen_infl_missing=missing(infl);
  screen_infl_gt25=(not missing(infl) and infl>.25);
  screen_institution_missing=(missing(disreq) or missing(secreg) or missing(law));
  screen_industry_missing=(nmiss(ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)>0);
  available_countryyear_pass=(screen_min5=1 and screen_infl_missing=0 and screen_infl_gt25=0 and
    screen_institution_missing=0 and screen_industry_missing=0);
run;
proc sql;
  create table available_countryyear_attrition as
    select fyear,count(*) as strict_countryyear_candidates,
      sum(screen_min5=0) as fewer_than_five,
      sum(screen_infl_missing) as missing_inflation,
      sum(screen_infl_gt25) as raw_inflation_over_25,
      sum(screen_institution_missing) as missing_institutions,
      sum(screen_industry_missing) as missing_industry_shares,
      sum(available_countryyear_pass) as passed_strict_countryyear_screen
    from countryyear_available_screen group by fyear;
quit;
proc sort data=countryyear_available_screen; by iso3 fyear; run;
proc sort data=macvar; by iso3 fyear; run;
data countryyear_available_pc;
  merge countryyear_available_screen(in=a) macvar;
  by iso3 fyear;
  if a and available_countryyear_pass=1 and not missing(macvar);
  if nmiss(ravg,disreq,secreg,law,size,bmr,retvar,fbias,infl,macvar,
           ind01,ind02,ind03,ind04,ind05,ind06,ind07,ind08,ind09,ind10,ind11,ind12)=0;
  year=fyear;
run;
proc sort data=countryyear_available_pc; by iso3; run;
data countryyear_available_final;
  merge countryyear_available_pc(in=a) country_ids;
  by iso3;
  if a;
run;

/* Add Campbell industry share inputs and fixed effects-ready country-year sample. */
proc sort data=countryyear; by iso3 fyear; run;
data main;
  set countryyear;
  label ravg='Average implied cost of equity capital'
        disreq='Disclosure requirements' secreg='Securities regulation'
        law='Rule of law' size='Log market capitalization (USD thousands)'
        bmr='Book-to-market ratio' retvar='Return variability'
        fbias='Forecast bias' infl='Annualized monthly inflation'
        infl_rep='Historical replacement for negative inflation'
        macvar='Macroeconomic variability';
run;

/* Reproducible aggregate attrition and model-specific screen counts. */
proc sql;
  create table attrition as
    select fyear,count(*) as candidate_firmyears,
      sum(section_nonnegative) as section_nonnegative,
      sum(positive12) as positive_fy1_fy2,
      sum(positive_growth) as positive_growth_input,
      sum(period_screen) as horizon_aligned,
      sum(currency_bundle) as currency_consistent,
      sum(currency_price_match) as price_currency_match,
      sum(ri_n=13) as full_13_ri_levels,
      sum(ok_ct) as CT_roots,sum(ok_gls) as GLS_roots,
      sum(ok_oj) as OJ_roots,sum(ok_peg) as PEG_roots,
      sum(ct_input_ok) as CT_positive_inputs,
      sum(gls_input_ok) as GLS_positive_inputs,
      sum(oj_input_ok) as OJ_positive_inputs,
      sum(peg_input_ok) as PEG_positive_inputs,
      sum(growth_imputed) as LTG_imputed_from_eps3_eps2,
      sum(eps3_imputed) as EPS3_imputed_from_eps2_ltg,
      sum(eps4_imputed) as EPS4_imputed_from_eps3_ltg,
      sum(eps5_imputed) as EPS5_imputed_from_eps4_ltg,
      sum(stable_basis=1) as stable_basis_candidates,
      sum(peg_change_positive=1) as PEG_positive_change_at_root,
      sum(strict_thu=1) as strict_third_thursday,
      sum(strict_thu=0) as non_thursday_month_snapshot,
      sum(not missing(stock_date)) as stock_date_observed,
      sum(stock_date_available) as stock_date_on_or_before_snapshot,
      sum(stock_date_future) as stock_date_after_snapshot,
      sum(model_screen=1) as screen_bad_period,
      sum(model_screen=2) as screen_bad_bundle_currency,
      sum(model_screen=3) as screen_nonpositive_fy1_fy2,
      sum(model_screen=4) as screen_no_positive_growth,
      sum(model_screen=5) as screen_forecast_growth,
      sum(model_screen=6) as screen_missing_value,
      sum(missing(payout)) as missing_payout,
      sum(missing(bvps)) as missing_book_per_share,
      sum(missing(price)) as missing_price,
      sum(missing(infl)) as missing_inflation,
      sum(missing(retvar)) as missing_return_variability,
      sum(missing(size)) as missing_size,
      sum(missing(bmr)) as missing_book_to_market,
      sum(missing(fbias)) as missing_forecast_bias,
      sum(missing(roe_target)) as missing_gls_roe_target,
      sum(model_screen=7) as screen_terminal_growth,
      sum(not missing(infl) and infl<0) as raw_negative_inflation,
      sum(not missing(infl) and infl=0) as raw_zero_inflation,
      sum(not missing(infl) and infl>0 and infl<=.25) as raw_positive_inflation_allowed,
      sum(not missing(infl) and infl<0 and missing(infl_hist)) as missing_neg_infl_fallback,
      sum(not missing(infl_alt) and infl_alt<0 and missing(infl_hist)) as missing_neg_infl_alt_fallback,
      sum(missing(infl) and not missing(infl_alt)) as annual_fallback_input,
      sum(missing(infl_alt)) as no_monthly_or_annual_inflation,
      sum(model_screen=8) as screen_payout,
      sum(model_screen=9) as screen_book_price,
      sum(model_screen=10) as screen_price_currency,
      sum(model_screen=11) as screen_link_country,
      sum(model_screen=12) as screen_root_failure,
      sum(model_screen=0) as four_model_intersection_all_cpi,
      sum(model_screen=0 and not missing(infl)) as four_mod_int_month_cpi,
      sum(model_screen=0 and missing(infl) and not missing(infl_alt)) as annual_fallback_four_model_roots
    from firm_root group by fyear;
  create table cpi_fallback_summary as
    select year,count(*) as countryyears,
      sum(infl_source='monthly') as monthly_cpi,
      sum(infl_source='annual_fallback') as annual_fallback_cpi,
      sum(missing(infl_alt)) as no_monthly_or_annual_cpi
    from macro_country_year group by year;
quit;
proc print data=attrition noobs; title 'Firm-year model screens and four-root intersection'; run;
proc print data=countryyear_attrition noobs; title 'Country-year sample screens; raw inflation drives the 25 percent rule'; run;
proc print data=strict_countryyear_attrition noobs; title 'Strict-third-Thursday country-year sample screens'; run;
proc print data=pc_stat noobs; title 'MACVAR principal component loadings'; run;
proc print data=dswslink_check noobs; title 'Current DSWSLINK cross-check; not a historical key'; run;
proc print data=fp1_route_summary noobs; title 'CUSIP and SEDOL candidate routes and distinct-code ambiguity'; run;
proc print data=epsus_can_summary noobs; title 'EPSUS Canadian candidates excluded by the region rule'; run;
proc print data=currency_check noobs; title 'Forecast, actual, price and dated-link currency aggregates'; run;
proc print data=basis_check noobs; title 'Per-share forecast, price and Worldscope book-basis checks'; run;
proc print data=key_quality noobs; title 'Exact duplicate and conflicting I/B/E/S key counts by feed and FPI'; run;
proc print data=worldscope_quality noobs; title 'Exact duplicate and conflicting Worldscope annual key counts'; run;
proc print data=cpi_fallback_summary noobs; title 'Monthly headline CPI and annual fallback coverage by forward year'; run;
proc print data=currency_scale_distribution noobs; title 'Price and earnings unit scale ratios by country-year and currency'; run;
proc print data=bpn_scale_distribution noobs; title 'GBP/BPN matched price, earnings and book-per-share unit checks'; run;
proc print data=bpn_firm_attrition noobs; title 'UK BPN forecasts with GBP price: 100-to-1 unit sensitivity roots'; run;
proc print data=bpn_countryyear_attrition noobs; title 'UK BPN price-scale country-year screens with monthly CPI only'; run;
proc print data=bpn_overlap_summary noobs; title 'UK BPN roots overlapping strict-currency country firm-years'; run;
proc print data=bpn_ambig_summary noobs; title 'UK BPN roots with multiple candidate estimates per firm-year'; run;
proc sql;
  select count(*) as ws_exact_duplicate_rows from funda_identical_removed;
  select count(*) as ws_conflicting_fye_keys from funda_key_count where distinct_rows>1;
  select count(*) as stock_exact_duplicate_rows from stock_identical_removed;
  select count(*) as stock_conflict_keys from stock_key_count where distinct_rows>1;
  select count(*) as adjusted_eps_dup_rows from fc_identical_removed;
  select count(*) as unadjusted_fpi_keys from unadj_key;
  select count(*) as unadjusted_fpi_conflicting_keys from unadj_key where n_rows>1;
  select count(*) as unadjusted_exact_duplicate_rows from fc_unadj_identical_removed;
  select count(*) as industry_missed_rows from firm_root where model_screen=0 and sic2 is missing;
quit;

data main;
  set main;
  keep iso3 year country_id_num ravg ravg_alt strict_thu disreq secreg law size bmr retvar fbias infl infl_rep macvar
       n_firms ind01-ind12;
run;
libname out 'data';
data out.main; set main; run;
data out.strict; set countryyear_strict_final; run;
data out.e3obs; set countryyear_e3obs_final; run;
data out.stable; set countryyear_stable_final; run;
data out.available; set countryyear_available_final; run;
data out.annual; set countryyear_ann_final; run;
data bpn_main;
  set main(where=(iso3 ne 'GBR')) countryyear_bpn_final;
  keep iso3 year country_id_num ravg ravg_alt strict_thu disreq secreg law size bmr retvar fbias infl infl_rep macvar
       n_firms ind01-ind12;
run;
data out.bpn; set bpn_main; run;
proc sql;
  create table industry_sic_diagnostic as
    select 'main_root_pool' as sample length=20,count(*) as firm_roots,
      sum(sic_status=0) as classified,sum(sic_status=1) as missing_sic,
      sum(sic_status=2) as short_or_invalid_sic,sum(sic_status=3) as outside_campbell
    from firm_industry
    union all
    select 'annual_root_pool' as sample length=20,count(*) as firm_roots,
      sum(sic_status=0) as classified,sum(sic_status=1) as missing_sic,
      sum(sic_status=2) as short_or_invalid_sic,sum(sic_status=3) as outside_campbell
    from firm_industry_ann
    union all
    select 'bpn_root_pool' as sample length=20,count(*) as firm_roots,
      sum(sic_status=0) as classified,sum(sic_status=1) as missing_sic,
      sum(sic_status=2) as short_or_invalid_sic,sum(sic_status=3) as outside_campbell
    from firm_industry_bpn
    union all
    select 'strict_root_pool' as sample length=20,count(*) as firm_roots,
      sum(sic_status=0) as classified,sum(sic_status=1) as missing_sic,
      sum(sic_status=2) as short_or_invalid_sic,sum(sic_status=3) as outside_campbell
    from firm_industry_strict;
quit;
proc export data=industry_sic_diagnostic outfile='data/industry_sic_diagnostic.csv' dbms=csv replace; run;
proc export data=attrition outfile='data/sample_attrition.csv' dbms=csv replace; run;
proc export data=countryyear_attrition outfile='data/countryyear_attrition.csv' dbms=csv replace; run;
proc export data=strict_countryyear_attrition outfile='data/strict_countryyear_attrition.csv' dbms=csv replace; run;
proc export data=e3obs_countryyear_attrition outfile='data/e3obs_countryyear_attrition.csv' dbms=csv replace; run;
proc export data=stable_countryyear_attrition outfile='data/stable_countryyear_attrition.csv' dbms=csv replace; run;
proc export data=available_countryyear_attrition outfile='data/available_countryyear_attrition.csv' dbms=csv replace; run;
proc export data=countryyear_ann_attrition outfile='data/annual_countryyear_attrition.csv' dbms=csv replace; run;
proc export data=bpn_countryyear_attrition outfile='data/bpn_countryyear_attrition.csv' dbms=csv replace; run;
proc export data=bpn_firm_attrition outfile='data/bpn_firm_attrition.csv' dbms=csv replace; run;
proc export data=bpn_overlap_summary outfile='data/bpn_overlap_summary.csv' dbms=csv replace; run;
proc export data=bpn_ambig_summary outfile='data/bpn_ambig_summary.csv' dbms=csv replace; run;
proc export data=fp1_route_summary outfile='data/identifier_route_summary.csv' dbms=csv replace; run;
proc export data=currency_check outfile='data/currency_check.csv' dbms=csv replace; run;
proc export data=currency_scale_distribution outfile='data/currency_scale_distribution.csv' dbms=csv replace; run;
proc export data=bpn_scale_distribution outfile='data/bpn_scale_distribution.csv' dbms=csv replace; run;
proc export data=cpi_fallback_summary outfile='data/cpi_fallback_summary.csv' dbms=csv replace; run;
proc export data=basis_check outfile='data/basis_check.csv' dbms=csv replace; run;
proc export data=basis_distribution outfile='data/basis_distribution.csv' dbms=csv replace; run;
proc export data=key_quality outfile='data/key_quality.csv' dbms=csv replace; run;
proc export data=worldscope_quality outfile='data/worldscope_key_quality.csv' dbms=csv replace; run;
proc export data=pc_stat_alt outfile='data/macvar_annual_fallback_pc.csv' dbms=csv replace; run;

