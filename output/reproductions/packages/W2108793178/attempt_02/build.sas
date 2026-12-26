options errorabend compress=yes nocenter nodate nonumber validvarname=v7;

libname ws  "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname cfx  "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname dsp  "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname app  "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname ib   "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname out  "data";

/* The helper reads only the three reviewed WDI inputs and emits country-year
   rows. This pipe test executes under the runner's native PATH. */
filename wsmoke pipe "python -B scripts/wdi_extract.py --smoke";
data _null_;
  infile wsmoke truncover lrecl=32767;
  input line :$40.;
  if _n_=1 and strip(line)='OK' then put 'NOTE: WDI pipe smoke check passed.';
  else do;
    put 'ERROR: WDI pipe smoke check failed.';
    abort cancel;
  end;
run;
filename wsmoke clear;

filename wdiin pipe "python -B scripts/wdi_extract.py";
data wdi0;
  length iso3 $3;
  infile wdiin dsd dlm=',' firstobs=2 truncover lrecl=32767;
  input iso3 :$3. yr gdpusd gdpg pctlevel land nlist;
run;
filename wdiin clear;
proc sql;
  create table wdicheck as
  select count(*) as nrows,
         count(distinct iso3) as ncountries,
         count(distinct cats(iso3,':',put(yr,4.))) as country_year_keys,
         sum(yr between 1998 and 2004) as inwindow_rows,
         sum(case when yr between 1998 and 2004 and
                       (missing(gdpusd) or missing(gdpg) or missing(pctlevel))
                  then 1 else 0 end) as missing_core_macro,
         sum(yr between 1998 and 2004 and not missing(land)) as land_nonmissing,
         sum(yr between 1998 and 2004 and not missing(nlist)) as listed_nonmissing
  from wdi0;
  select * from wdicheck;
quit;
data _null_;
  set wdicheck;
  if nrows ne 264 or ncountries ne 33 or country_year_keys ne 264 or
     inwindow_rows ne 231 or missing_core_macro ne 0 then do;
    put 'ERROR: WDI country-year extraction failed the verified coverage guard.';
    abort cancel;
  end;
run;

/* Bae, Tan and Welker (2008), Table 1 Panel B. */
filename baein "%sysget(ACCTREPL_INPUT_9)";
data gdiff0;
  length bname $80 iso3 $3 country_u $80;
  infile baein dsd dlm=',' firstobs=2 truncover lrecl=32767;
  input bname :$80. b1-b21 count_diff;
  country_u=upcase(compbl(strip(bname)));
  select (country_u);
    when ('ARGENTINA') iso3='ARG';
    when ('AUSTRALIA') iso3='AUS';
    when ('AUSTRIA') iso3='AUT';
    when ('BELGIUM') iso3='BEL';
    when ('BRAZIL') iso3='BRA';
    when ('CZECH','CZECH REPUBLIC') iso3='CZE';
    when ('DENMARK') iso3='DNK';
    when ('FINLAND') iso3='FIN';
    when ('FRANCE') iso3='FRA';
    when ('GERMANY') iso3='DEU';
    when ('GREECE') iso3='GRC';
    when ('HONG KONG') iso3='HKG';
    when ('HUNGARY') iso3='HUN';
    when ('INDIA') iso3='IND';
    when ('IRELAND') iso3='IRL';
    when ('ITALY') iso3='ITA';
    when ('JAPAN') iso3='JPN';
    when ('LUXEMBOURG') iso3='LUX';
    when ('MALAYSIA') iso3='MYS';
    when ('MEXICO') iso3='MEX';
    when ('THE NETHERLANDS','NETHERLANDS') iso3='NLD';
    when ('NEW ZEALAND') iso3='NZL';
    when ('NORWAY') iso3='NOR';
    when ('POLAND') iso3='POL';
    when ('PORTUGAL') iso3='PRT';
    when ('RUSSIA','RUSSIAN FEDERATION') iso3='RUS';
    when ('SINGAPORE') iso3='SGP';
    when ('SOUTH AFRICA') iso3='ZAF';
    when ('SPAIN') iso3='ESP';
    when ('SWEDEN') iso3='SWE';
    when ('SWITZERLAND') iso3='CHE';
    when ('TAIWAN') iso3='TWN';
    when ('THAILAND') iso3='THA';
    when ('THE U.K.','UNITED KINGDOM','U.K.') iso3='GBR';
    otherwise iso3='';
  end;
  if not missing(count_diff) then output;
  keep iso3 count_diff country_u;
run;
proc sql;
  create table gdiff as
  select iso3, max(count_diff) as gdiff, count(*) as ngd
  from gdiff0 where not missing(iso3) group by iso3;
  select count(*) as bae_country_rows,
         sum(missing(iso3)) as unmapped_bae_rows
    from gdiff0;
quit;

/* Worldscope annual and interim histories. Keep the five-year ROA history. */
data wsa0;
  set ws.wrds_ws_funda(
    keep=code year_ freq seq item5350 item7536 item1001 item2300 item2999
         item3051 item3251 item4860 item8326 item6099 item6006 item6008
         item6038 item1551 item7210
    where=(year_>=1993 and year_<=2004 and freq='A')
  );
  fyear=year_;
  fye=item5350;
  curcd=upcase(substrn(strip(item6099),1,3));
  isin=upcase(strip(item6008));
  sedol=upcase(strip(item6006));
  ibestic=upcase(substrn(strip(item6038),1,8));
  roaw=item8326/100;
  if not missing(fye) then output wsa0;
  drop item6099 item6006 item6008 item6038;
run;

proc sort data=wsa0 out=wsord;
  by code fyear descending fye descending seq;
run;
data wsann wsdup;
  set wsord;
  by code fyear;
  if first.fyear then output wsann;
  else output wsdup;
run;
proc sql;
  select year(fye) as fye_calendar_year, count(*) as annual_rows,
         sum(year(fye) ne fyear) as calendar_label_differences
    from wsann where fyear between 1993 and 2004 group by calculated fye_calendar_year;
  select count(*) as selected_annual_rows,
         count(distinct code) as selected_firms
    from wsann where fyear between 1993 and 2004;
  select count(*) as competing_annual_records from wsdup;
quit;

/* Current Worldscope company classifications and audit names. */
data wsc0;
  length cc2 $2 cc3 $3 isin $40 sedol $40 ibestic $8
         aud1-aud10 $160 audit_any b4 8;
  set ws.wrds_ws_company(
    keep=code year_ item6010 item6011 item6027 item6006 item6008 item6038
         item7800 item7801 item7802 item7803 item7805 item7806 item7807
         item7810 item7811 item7815 item7816
  );
  if year_=0 or missing(year_);
  industry=item6010;
  isin=upcase(strip(item6008));
  sedol=upcase(strip(item6006));
  ibestic=upcase(substrn(strip(item6038),1,8));
  iso_num=item6027;
  cc3='';
  select (iso_num);
    when (32) cc3='ARG'; when (36) cc3='AUS'; when (40) cc3='AUT';
    when (56) cc3='BEL'; when (76) cc3='BRA'; when (203) cc3='CZE';
    when (208) cc3='DNK'; when (246) cc3='FIN'; when (250) cc3='FRA';
    when (276) cc3='DEU'; when (300) cc3='GRC'; when (344) cc3='HKG';
    when (348) cc3='HUN'; when (356) cc3='IND'; when (372) cc3='IRL';
    when (380) cc3='ITA'; when (392) cc3='JPN'; when (442) cc3='LUX';
    when (458) cc3='MYS'; when (484) cc3='MEX'; when (528) cc3='NLD';
    when (554) cc3='NZL'; when (578) cc3='NOR'; when (616) cc3='POL';
    when (620) cc3='PRT'; when (643) cc3='RUS'; when (702) cc3='SGP';
    when (710) cc3='ZAF'; when (724) cc3='ESP'; when (752) cc3='SWE';
    when (756) cc3='CHE'; when (158) cc3='TWN'; when (764) cc3='THA';
    when (826) cc3='GBR';
    otherwise;
  end;
  if missing(cc3) then do;
    cc2=substrn(isin,1,2);
    select (cc2);
      when ('AR') cc3='ARG'; when ('AU') cc3='AUS'; when ('AT') cc3='AUT';
      when ('BE') cc3='BEL'; when ('BR') cc3='BRA'; when ('CZ') cc3='CZE';
      when ('DK') cc3='DNK'; when ('FI') cc3='FIN'; when ('FR') cc3='FRA';
      when ('DE') cc3='DEU'; when ('GR','EL') cc3='GRC'; when ('HK') cc3='HKG';
      when ('HU') cc3='HUN'; when ('IN') cc3='IND'; when ('IE') cc3='IRL';
      when ('IT') cc3='ITA'; when ('JP') cc3='JPN'; when ('LU') cc3='LUX';
      when ('MY') cc3='MYS'; when ('MX') cc3='MEX'; when ('NL') cc3='NLD';
      when ('NZ') cc3='NZL'; when ('NO') cc3='NOR'; when ('PL') cc3='POL';
      when ('PT') cc3='PRT'; when ('RU') cc3='RUS'; when ('SG') cc3='SGP';
      when ('ZA') cc3='ZAF'; when ('ES') cc3='ESP'; when ('SE') cc3='SWE';
      when ('CH') cc3='CHE'; when ('TW') cc3='TWN'; when ('TH') cc3='THA';
      when ('GB') cc3='GBR'; otherwise;
    end;
  end;
  audit_any=0; b4=0;
  array raw_aud{10} $ item7800 item7801 item7802 item7803 item7805
                      item7806 item7807 item7810 item7811 item7815;
  array aud{10} $ aud1-aud10;
  do ai=1 to dim(aud);
    aud{ai}=substrn(raw_aud{ai},1,160);
    au=upcase(strip(aud{ai}));
    if not missing(au) then do;
      audit_any=1;
      if index(au,'DELOITTE') or index(au,'ERNST') or index(au,'KPMG') or
         index(au,'PRICE WATERHOUSE') or index(au,'PRICEWATERHOUSE') or
         index(au,'PWC') then b4=1;
    end;
  end;
  drop ai au item6010 item6011 item6027 item6006 item6008 item6038
       item7800 item7801 item7802 item7803 item7805 item7806 item7807
       item7810 item7811 item7815 item7816 aud1-aud10;
run;
proc sql;
  create table wsc_cnt as
  select code, count(*) as nhead,
         count(distinct industry) as nindustry,
         count(distinct cc3) as ncountry,
         max(audit_any) as audit_any, max(b4) as b4,
         max(industry) as industry, max(cc3) as cc3,
         max(isin) as isin, max(sedol) as sedol, max(ibestic) as ibestic
  from wsc0 group by code;
  create table wsc as
  select code,
         case when nindustry=1 then industry else . end as industry,
         case when ncountry=1 then cc3 else '' end as cc3 length=3,
         isin, sedol, ibestic, audit_any, b4,
         (nindustry>1 or ncountry>1) as head_conflict
  from wsc_cnt;
  select sum(head_conflict) as conflicting_company_headers,
         count(*) as company_codes,
         sum(not missing(cc3)) as mapped_company_countries
    from wsc;
quit;

/* Combine annual Worldscope data with the dated/current company header. */
proc sql;
  create table wsfirm as
  select a.code, a.fyear, a.fye, a.seq, a.item7536, a.item1001, a.item2300,
         a.item2999, a.item3051, a.item3251, a.item4860, a.item8326, a.roaw,
         a.item1551, a.item7210, a.curcd, a.isin, a.sedol, a.ibestic,
         b.industry, b.cc3 as country length=3, b.b4 as wsb4,
         b.audit_any as wsaudit, b.head_conflict
  from wsann as a left join wsc as b on a.code=b.code;
quit;

/* Annual Worldscope segments: direct foreign-sales share plus level check. */
data seg0;
  set ws.wrds_ws_segments(keep=code year_ freq seq date_ item7101 item8731 item8735
       item19601 item19611 item19621 item19631 item19641
       item19651 item19661 item19671 item19681 item19691
                          where=(freq='A' and year_>=1993 and year_<=2004));
  fyear=year_;
  segdate=date_;
  if not missing(code) then output;
  keep code fyear seq segdate item7101 item8731 item8735
       item19601 item19611 item19621 item19631 item19641
       item19651 item19661 item19671 item19681 item19691;
run;
proc sort data=seg0 out=segord;
  by code fyear seq descending segdate;
run;
data seg1 segdup;
  set segord;
  by code fyear seq;
  if first.seq then output seg1;
  else output segdup;
run;
proc sql;
  create table wseg as
  select a.*, s.item7101, s.item8731, s.item8735, s.segdate,
         case when not missing(s.item8731) and s.item8731>=0 and s.item8731<=100
              then s.item8731/100 else . end as forsale,
         case when not missing(s.item7101) and a.item1001>0
              then s.item7101/a.item1001 else . end as intshare,
         sum(s.item19601,s.item19611,s.item19621,s.item19631,s.item19641,
             s.item19651,s.item19661,s.item19671,s.item19681,s.item19691) as geosales,
         n(s.item19601,s.item19611,s.item19621,s.item19631,s.item19641,
           s.item19651,s.item19661,s.item19671,s.item19681,s.item19691) as ngeosales,
         case when a.item1001>0 and
              n(s.item19601,s.item19611,s.item19621,s.item19631,s.item19641,
                s.item19651,s.item19661,s.item19671,s.item19681,s.item19691)>0 then
           sum(s.item19601,s.item19611,s.item19621,s.item19631,s.item19641,
               s.item19651,s.item19661,s.item19671,s.item19681,s.item19691)/a.item1001
           else . end as geoshare
  from wsfirm as a left join seg1 as s
    on a.code=s.code and a.fyear=s.fyear and a.seq=s.seq;
  create table wsegframe as
  select * from wseg
  where fyear between 1998 and 2004
    and country in ('ARG','AUS','AUT','BEL','BRA','CZE','DNK','FIN','FRA','DEU','GRC','HKG',
                    'HUN','IND','IRL','ITA','JPN','LUX','MYS','MEX','NLD','NZL','NOR','POL',
                    'PRT','RUS','SGP','ZAF','ESP','SWE','CHE','TWN','THA','GBR')
    and not missing(industry) and industry not in (4,5,6);
  select count(*) as annual_rows,
         sum(not missing(item8731)) as item8731_nonmissing,
         sum(not missing(forsale)) as valid_foreign_share,
         sum(not missing(item8731) and (item8731<0 or item8731>100))
           as out_of_range_foreign_share,
         sum(not missing(item7101)) as international_sales_nonmissing,
         sum(not missing(intshare)) as international_sales_overlap,
         sum(not missing(geosales)) as geographic_sales_nonmissing,
         sum(not missing(geoshare)) as geographic_share_overlap
    from wsegframe;
  select fyear, count(*) as n, mean(forsale) as mean_forsale,
         median(forsale) as median_forsale, min(forsale) as min_forsale,
         max(forsale) as max_forsale, mean(intshare) as mean_intshare,
         median(intshare) as median_intshare, mean(geoshare) as mean_geoshare,
         median(geoshare) as median_geoshare,
         mean(ngeosales) as mean_reported_geographic_fields
    from wsegframe group by fyear;
  select count(*) as direct_and_level_overlap,
         mean(item8731) as mean_direct_pct,
         median(item8731) as median_direct_pct,
         mean(100*intshare) as mean_level_pct,
         median(100*intshare) as median_level_pct,
         mean(100*geoshare) as mean_geographic_share_pct,
         median(100*geoshare) as median_geographic_share_pct,
         mean(item8731-100*intshare) as mean_direct_level_difference,
         mean(abs(item8731-100*intshare)) as mean_abs_direct_level_difference,
         max(abs(item8731-100*intshare)) as max_abs_direct_level_difference,
         sum(abs(item8731-100*intshare)<0.01) as rows_equal_within_0_01_pct,
         sum(geoshare>1) as geographic_sum_above_total_sales
    from wsegframe where not missing(item8731) and not missing(intshare);
quit;

/* Interim periods come from the separate FundQ source. Keep documented Q and S
   codes for primary Freq; retain the undefined @ code for diagnostics. Deduplicate
   repeated dates and exclude the selected annual endpoint. */
proc sql;
  select freq, count(*) as source_rows, count(distinct code) as source_firms
  from ws.wrds_ws_fundq where year_ between 1998 and 2004 group by freq;
quit;
data wi0;
  set ws.wrds_ws_fundq(keep=code year_ freq seq item5350
                       where=(year_>=1998 and year_<=2004 and
                              (freq='Q' or freq='S' or freq='@')));
  fyear=year_;
  intdate=item5350;
  if not missing(code) and not missing(intdate);
  keep code fyear freq seq intdate;
run;
proc sort data=wi0 out=wiord;
  by code fyear freq intdate descending seq;
run;
data widate widup;
  set wiord;
  by code fyear freq intdate;
  if first.intdate then output widate;
  else output widup;
run;
proc sql;
  select freq, count(*) as raw_rows from wi0 group by freq;
  select freq, count(*) as unique_report_dates from widate group by freq;
  create table wiint as
  select q.code,q.fyear,q.freq,q.intdate,q.seq
  from widate as q inner join wsann as a
    on q.code=a.code and q.fyear=a.fyear
  where q.intdate ne a.fye;
  select q.freq, count(*) as excluded_annual_endpoints
  from widate as q inner join wsann as a
    on q.code=a.code and q.fyear=a.fyear
  where q.intdate=a.fye group by q.freq;
  create table wicount as
  select code,fyear,freq,count(*) as ndate
  from wiint group by code,fyear,freq;
  select freq,count(*) as source_firmyears,mean(ndate) as mean_unique_dates,
         median(ndate) as median_unique_dates,max(ndate) as max_unique_dates
  from wicount group by freq;
  create table qcnt as
  select code,fyear,count(*) as nq from wiint
  where freq='Q' group by code,fyear;
  create table scnt as
  select code,fyear,count(*) as ns from wiint
  where freq='S' group by code,fyear;
  create table acnt as
  select code,fyear,count(*) as na from wiint
  where freq='@' group by code,fyear;
  create table fkeys as
  select code,fyear from qcnt
  union select code,fyear from scnt
  union select code,fyear from acnt;
  create table fcnt as
  select k.code,k.fyear,q.nq,s.ns,a.na,
         case when q.nq>0 then q.nq when s.ns>0 then s.ns
              when a.na>0 then . else 0 end as report_freq,
          coalesce(q.nq,0)+coalesce(s.ns,0)+coalesce(a.na,0) as report_freq_all,
         case when (missing(q.nq) or q.nq=0) and (missing(s.ns) or s.ns=0)
                    and a.na>0 then 1 else 0 end as freq_unknown
  from fkeys as k left join qcnt as q on k.code=q.code and k.fyear=q.fyear
  left join scnt as s on k.code=s.code and k.fyear=s.fyear
  left join acnt as a on k.code=a.code and k.fyear=a.fyear;
  select sum(freq_unknown) as firmyears_with_undefined_at_code,
         sum(report_freq=0) as no_interim_periods,
         sum(report_freq>0) as firmyears_with_documented_q_or_s
  from fcnt;
quit;

/* Dated top-ranked links for the primary weekly-return construction. */
data lnk;
  set app.ds2ws_linktable(keep=InfoCode code startdate enddate coderank inforank
                          where=(not missing(startdate) and startdate<='31DEC2004'd and
                                 (missing(enddate) or enddate>='01JAN1997'd)));
  if coderank=1 and inforank=1 and not missing(InfoCode) and not missing(code);
  keep InfoCode code startdate enddate coderank inforank;
run;
proc sql;
  select count(*) as ranked_valid_link_rows,
         count(distinct InfoCode) as link_infocodes,
         count(distinct code) as link_worldscope_codes
    from lnk;
quit;

/* Daily Datastream total returns, date restricted to the 34 target markets. */
data dsd0;
  set dsp.wrds_ds2dsf(
    keep=InfoCode dscode Region MarketDate ret mktcap_usd IsPrimQt
    where=(MarketDate>='01JAN1997'd and MarketDate<='31DEC2004'd and IsPrimQt=1 and
      Region in ('ARG','AR','AUS','AU','AUT','AT','BEL','BE','BRA','BR','CZE','CZ',
       'DNK','DK','FIN','FI','FRA','FR','DEU','DE','GRC','GR','HKG','HK','HUN','HU',
       'IND','IN','IRL','IE','ITA','IT','JPN','JP','LUX','LU','MYS','MY','MEX','MX',
       'NLD','NL','NZL','NZ','NOR','NO','POL','PL','PRT','PT','RUS','RU','SGP','SG',
       'ZAF','ZA','ESP','ES','SWE','SE','CHE','CH','TWN','TW','THA','TH','GBR','GB'))
  );
  region_u=upcase(strip(Region));
  select (region_u);
    when ('ARG','AR') country='ARG'; when ('AUS','AU') country='AUS';
    when ('AUT','AT') country='AUT'; when ('BEL','BE') country='BEL';
    when ('BRA','BR') country='BRA'; when ('CZE','CZ') country='CZE';
    when ('DNK','DK') country='DNK'; when ('FIN','FI') country='FIN';
    when ('FRA','FR') country='FRA'; when ('DEU','DE') country='DEU';
    when ('GRC','GR') country='GRC'; when ('HKG','HK') country='HKG';
    when ('HUN','HU') country='HUN'; when ('IND','IN') country='IND';
    when ('IRL','IE') country='IRL'; when ('ITA','IT') country='ITA';
    when ('JPN','JP') country='JPN'; when ('LUX','LU') country='LUX';
    when ('MYS','MY') country='MYS'; when ('MEX','MX') country='MEX';
    when ('NLD','NL') country='NLD'; when ('NZL','NZ') country='NZL';
    when ('NOR','NO') country='NOR'; when ('POL','PL') country='POL';
    when ('PRT','PT') country='PRT'; when ('RUS','RU') country='RUS';
    when ('SGP','SG') country='SGP'; when ('ZAF','ZA') country='ZAF';
    when ('ESP','ES') country='ESP'; when ('SWE','SE') country='SWE';
    when ('CHE','CH') country='CHE'; when ('TWN','TW') country='TWN';
    when ('THA','TH') country='THA'; when ('GBR','GB') country='GBR';
    otherwise country='';
  end;
  if not missing(InfoCode) and not missing(MarketDate) and not missing(ret) and
     ret>=-1 and mktcap_usd>0 and not missing(country) then do;
    week_end=intnx('week.2',MarketDate,0,'end');
    output;
  end;
  keep InfoCode country MarketDate week_end ret mktcap_usd;
run;

/* Collapse repeated security-date rows only when the key is unique. */
proc sort data=dsd0 out=dsdord;
  by InfoCode country MarketDate;
run;
data dsd dsdamb;
  set dsdord;
  by InfoCode country MarketDate;
  if first.MarketDate and last.MarketDate then output dsd;
  else if first.MarketDate then output dsdamb;
run;
proc sql;
  select count(*) as daily_security_rows,
         count(distinct InfoCode) as daily_infocodes
    from dsd;
  select count(*) as duplicate_security_date_groups from dsdamb;
quit;

/* Daily-to-week compounding for every primary security in the target markets. */
proc sort data=dsd out=dsdweek;
  by InfoCode country week_end MarketDate;
run;
data wkissue;
  set dsdweek;
  by InfoCode country week_end;
  retain prod nday cap lastdate;
  if first.week_end then do; prod=1; nday=0; cap=.; lastdate=.; end;
  prod=prod*(1+ret);
  nday+1;
  cap=mktcap_usd;
  lastdate=MarketDate;
  if last.week_end then do;
    wret=prod-1;
    if nday>0 and cap>0 then output;
  end;
  keep InfoCode country week_end lastdate nday wret cap;
run;

/* Resolve each weekly issue to one time-valid highest-ranked Worldscope code. */
data wklink wkamb;
  if _n_=1 then do;
    declare hash lh(dataset:'lnk', multidata:'y');
    lh.defineKey('InfoCode');
    lh.defineData('code','startdate','enddate','coderank','inforank');
    lh.defineDone();
    call missing(code,startdate,enddate,coderank,inforank);
  end;
  set wkissue;
  nlink=0; code=.; rc=lh.find();
  do while(rc=0);
    if startdate<=lastdate and (missing(enddate) or enddate>=lastdate) and
       coderank=1 and inforank=1 then do;
      nlink+1; pickcode=code;
    end;
    rc=lh.find_next();
  end;
  if nlink=1 then do; code=pickcode; output wklink; end;
  else if nlink>1 then output wkamb;
  else do; code=.; output wklink; end;
  drop rc pickcode startdate enddate coderank inforank;
run;
proc sql;
  create table wkcls as
  select a.*, b.industry, b.cc3 as homecountry length=3
  from wklink as a left join wsc as b on a.code=b.code;
  select count(*) as weekly_issue_rows,
         sum(not missing(code)) as linked_weekly_issues,
         sum(missing(code)) as unlinked_weekly_issues,
         sum(not missing(code) and missing(homecountry)) as unknown_home_country,
         sum(not missing(code) and not missing(homecountry) and country ne homecountry)
           as foreign_market_issue_rows
    from wkcls;
  select count(*) as ambiguous_weekly_link_rows from wkamb;
quit;

/* Country market returns include all primary quote securities; industry returns
   aggregate to a firm first and remove that firm from its weighted industry. */
proc sql;
  create table mktwk as
  select country, week_end,
         sum(cap*wret)/sum(cap) as mktret,
         sum(cap) as mktcap, count(*) as nsec
  from wkcls where cap>0 and not missing(wret)
  group by country, week_end;
  create table firmwk as
  select code, country, industry, week_end,
         sum(cap*wret)/sum(cap) as fret,
         sum(cap) as fcap, count(*) as nissue
  from wkcls where not missing(code) and not missing(industry) and cap>0
  group by code, country, industry, week_end;
  create table indwk as
  select country, industry, week_end,
         sum(fcap*fret) as weighted_sum, sum(fcap) as all_cap,
         count(*) as nfirms
  from firmwk group by country, industry, week_end;
  create table firmwk2 as
  select a.code, a.country, a.industry, a.week_end, a.fret, a.fcap,
         m.mktret,
         case when i.all_cap>a.fcap then (i.weighted_sum-a.fcap*a.fret)/(i.all_cap-a.fcap)
              else . end as indret,
         i.nfirms
  from firmwk as a
  left join mktwk as m on a.country=m.country and a.week_end=m.week_end
  left join indwk as i on a.country=i.country and a.industry=i.industry and a.week_end=i.week_end;
  create table focalwk as
  select a.*
  from firmwk2 as a inner join wsc as b on a.code=b.code and a.country=b.cc3;
  create table wkmodel as
  select a.code, a.country, a.industry, a.week_end, year(a.week_end) as fyear,
         a.fret, a.mktret, a.indret,
         b.mktret as lmkt, b.indret as lind
  from focalwk as a left join firmwk2 as b
    on a.code=b.code and a.country=b.country and b.week_end=a.week_end-7;
quit;
data wkcomplete;
  set wkmodel;
  if fyear>=1998 and fyear<=2004 and nmiss(fret,mktret,indret,lmkt,lind)=0;
  ret=fret;
  drop fret;
run;
proc sql;
  create table weekn as
  select code, country, fyear, count(*) as nweek
  from wkcomplete group by code, country, fyear;
  select fyear, count(*) as complete_week_rows,
         count(distinct code) as firms_with_week_rows
  from wkcomplete group by fyear;
  select fyear, sum(nweek>=40) as firm_years_40weeks,
         count(*) as firm_years_with_any_week
  from weekn group by fyear;
  create table wkfit as
  select a.*
  from wkcomplete as a inner join weekn as b
    on a.code=b.code and a.country=b.country and a.fyear=b.fyear
  where b.nweek>=40;
quit;

/* Inspect near-constant regressors in eligible firm-country-years. */
proc summary data=wkfit nway;
  class code country fyear;
  var ret mktret indret lmkt lind;
  output out=wkrange(drop=_type_ _freq_)
    min=min_ret min_mktret min_indret min_lmkt min_lind
    max=max_ret max_mktret max_indret max_lmkt max_lind
    mean=mean_ret mean_mktret mean_indret mean_lmkt mean_lind;
run;
data wkrange;
  set wkrange;
  range_ret=max_ret-min_ret;
  range_mktret=max_mktret-min_mktret;
  range_indret=max_indret-min_indret;
  range_lmkt=max_lmkt-min_lmkt;
  range_lind=max_lind-min_lind;
  if abs(mean_ret)>0 then relrange_ret=range_ret/abs(mean_ret);
  if abs(mean_mktret)>0 then relrange_mktret=range_mktret/abs(mean_mktret);
  if abs(mean_indret)>0 then relrange_indret=range_indret/abs(mean_indret);
  if abs(mean_lmkt)>0 then relrange_lmkt=range_lmkt/abs(mean_lmkt);
  if abs(mean_lind)>0 then relrange_lind=range_lind/abs(mean_lind);
run;
proc sql;
  select count(*) as eligible_regression_groups,
         sum(min_ret=max_ret) as constant_ret_groups,
         sum(min_mktret=max_mktret) as constant_mktret_groups,
         sum(min_indret=max_indret) as constant_indret_groups,
         sum(min_lmkt=max_lmkt) as constant_lmkt_groups,
         sum(min_lind=max_lind) as constant_lind_groups
  from wkrange;
  select min(relrange_ret) as min_relrange_ret,
         min(relrange_mktret) as min_relrange_mktret,
         min(relrange_indret) as min_relrange_indret,
         min(relrange_lmkt) as min_relrange_lmkt,
         min(relrange_lind) as min_relrange_lind
  from wkrange;
quit;
proc sort data=wkfit out=wkfitord;
  by code country fyear week_end;
run;
proc reg data=wkfitord outest=regout rsquare edf noprint;
  by code country fyear;
  model ret=mktret lmkt indret lind;
quit;
data syn0;
  set regout;
  if upcase(_TYPE_)='PARMS';
  r2=_RSQ_;
  keep code country fyear r2 _EDF_;
run;
proc sql;
  create table syn as
  select a.code, a.country, a.fyear, a.nweek, b.r2,
         case when b.r2>0 and b.r2<1 then log(b.r2/(1-b.r2)) else . end as synch
  from weekn as a left join syn0 as b on a.code=b.code and a.fyear=b.fyear
    and a.country=b.country
  where a.nweek>=40;
  select fyear, count(*) as eligible_synch_rows,
         sum(not missing(r2)) as r2_nonmissing,
         sum(missing(r2)) as r2_missing,
         mean(r2) as mean_r2, mean(synch) as mean_synch,
         sum(missing(synch)) as missing_synch
  from syn group by fyear;
  select count(*) as synch_firm_years,
         mean(r2) as mean_r2, mean(synch) as mean_synch,
         min(r2) as min_r2, max(r2) as max_r2
  from syn;
quit;

/* Current/fiscal year market values and annual foreign-exchange legs. */
data stock0;
  set ws.wrds_ws_stock(keep=code year_ freq seq date_ item8001 item8002
                       where=(freq='A' and year_>=1998 and year_<=2004));
  fyear=year_;
  stockdate=date_;
  if not missing(code) then output;
  keep code fyear seq stockdate item8001 item8002;
run;
proc sort data=stock0 out=stockord;
  by code fyear descending stockdate descending seq;
run;
data stock1 stockdup;
  set stockord;
  by code fyear;
  if first.fyear then output stock1;
  else output stockdup;
run;

/* Build same-date positive GBP cross-rates. Reported EUR and XEU amounts use
   the common euro basis; GBP uses the target leg directly. */
data fx0;
  set cfx.g_exrt_dly(keep=datadate fromcurd tocurd exratd
                     where=(fromcurd='GBP' and datadate>='01JAN1997'd and datadate<='31DEC2004'd));
  cur=upcase(strip(tocurd));
  rate=exratd;
  if not missing(cur) and rate>0 then output;
  keep datadate cur rate;
run;
proc sort data=fx0 out=fxord;
  by cur datadate;
run;
data fx1 fxdup;
  set fxord;
  by cur datadate;
  if first.datadate and last.datadate then output fx1;
  else if first.datadate then output fxdup;
run;
proc sql;
  create table fxtgt as
  select datadate,cur as tgt length=3,rate as tgtrate
  from fx1 where cur in ('EUR','XEU') and rate>0;
  create table fxpair_other as
  select s.cur,t.datadate,t.tgt,t.tgtrate/s.rate as factor
  from fx1 as s inner join fxtgt as t on s.datadate=t.datadate
  where s.cur not in ('EUR','XEU','GBP') and s.rate>0 and t.tgtrate>0;
  create table fxpair_gbp as
  select 'GBP' as cur length=3,datadate,tgt,tgtrate as factor
  from fxtgt where tgtrate>0;
  create table fxpair as
  select cur,datadate,tgt,factor from fxpair_other
  union all
  select cur,datadate,tgt,factor from fxpair_gbp;
  create table stockc as
  select s.code,s.fyear,s.stockdate,s.item8001,s.item8002,
         a.curcd,a.item7210,
         case when s.fyear=1998 then 'XEU' else 'EUR' end as tgt length=3
  from stock1 as s inner join wsann as a
    on s.code=a.code and s.fyear=a.fyear;
  create table stockkeys as
  select distinct curcd,tgt,stockdate from stockc
  where not missing(curcd) and curcd not in ('EUR','XEU') and not missing(stockdate);
  select count(*) as stock_currency_date_keys from stockkeys;
  create table fxdups as
  select cur,tgt,datadate,count(*) as n
  from fxpair group by cur,tgt,datadate having calculated n>1;
  select count(*) as duplicate_crossrate_keys from fxdups;
quit;
proc sort data=fxpair out=fxpairord;
  by cur tgt datadate;
run;
data fxrequest;
  set stockkeys;
  do back=0 to 5;
    fxdate=stockdate-back;
    output;
  end;
  keep curcd tgt stockdate fxdate;
run;
data fxreqmerge;
  set fxrequest;
  cur=curcd;
  datadate=fxdate;
  keep cur tgt stockdate datadate;
run;
proc sort data=fxreqmerge;
  by cur tgt datadate;
run;
data fxmatched;
  merge fxreqmerge(in=req) fxpairord(in=rate);
  by cur tgt datadate;
  if req and rate;
run;
proc sort data=fxmatched out=fxmatchord;
  by cur tgt stockdate descending datadate;
run;
data fxlookup;
  set fxmatchord;
  by cur tgt stockdate;
  if first.stockdate;
  curcd=cur;
  fxdate=datadate;
  eur_factor=factor;
  keep curcd tgt stockdate fxdate eur_factor;
run;
proc sql;
  create table ssize as
  select s.code,s.fyear,s.stockdate,s.item8001,s.item8002,s.curcd,s.item7210,
         x.fxdate,
         case when s.curcd in ('EUR','XEU') then 1 else x.eur_factor end as eur_factor,
         case when s.curcd in ('EUR','XEU') then 0 else s.stockdate-x.fxdate end as fx_age
  from stockc as s left join fxlookup as x
    on s.curcd=x.curcd and s.tgt=x.tgt and s.stockdate=x.stockdate;
  select count(*) as stock_rows,
         sum(not missing(item8001) and item8001>0) as positive_year_end_size,
         sum(not missing(eur_factor)) as currency_converted,
         sum(missing(eur_factor)) as missing_currency_rate,
         sum(not missing(fx_age) and fx_age<0) as future_rate_uses,
         min(fx_age) as min_fx_age_days,max(fx_age) as max_fx_age_days
  from ssize;
quit;
data ssize2;
  set ssize;
  if item8001>0 and eur_factor>0 then size1=log(item8001*eur_factor/1000000);
  if item8002>0 and eur_factor>0 then size2=log(item8002*eur_factor/1000000);
  if item7210>0 and curcd='USD' then size7210=log(item7210/1000000);
run;

/* Unique Compustat Global identifiers and annual records. */
data cg0;
  length isinc $40 sedolc $40 audc $24 ficc $4 curcc $4;
  set comp.g_funda(keep=gvkey datadate fyear at dlc dltt ib oancf
                           curcd fic loc au rank ISIN SEDOL);
  isinc=upcase(strip(ISIN));
  sedolc=upcase(strip(SEDOL));
  audc=upcase(strip(au));
  ficc=upcase(strip(fic));
  curcc=upcase(strip(curcd));
  if fyear>=1993 and fyear<=2004 and not missing(gvkey) and not missing(datadate);
  keep gvkey datadate fyear at dlc dltt ib oancf rank isinc sedolc audc ficc curcc;
run;
proc sql;
  create table isincand as
  select a.code, a.fyear, a.fye, b.gvkey, b.datadate, b.at, b.dlc, b.dltt,
         b.ib, b.oancf, b.rank, b.audc, b.ficc, b.curcc,
         1 as idp,
         abs(a.fye-b.datadate) as dategap
  from wsfirm as a inner join cg0 as b
    on a.fyear=b.fyear and a.isin=b.isinc
  where a.fyear between 1993 and 2004 and not missing(a.fye) and
        not missing(a.isin);
  create table sedcand as
  select a.code, a.fyear, a.fye, b.gvkey, b.datadate, b.at, b.dlc, b.dltt,
         b.ib, b.oancf, b.rank, b.audc, b.ficc, b.curcc,
         2 as idp,
         abs(a.fye-b.datadate) as dategap
  from wsfirm as a inner join cg0 as b
    on a.fyear=b.fyear and a.sedol=b.sedolc
  where a.fyear between 1993 and 2004 and not missing(a.fye) and
        not missing(a.sedol) and
        not (not missing(a.isin) and a.isin=b.isinc);
  create table ccand as
  select code,fyear,fye,gvkey,datadate,at,dlc,dltt,ib,oancf,rank,audc,ficc,curcc,idp,dategap
    from isincand
  union all
  select code,fyear,fye,gvkey,datadate,at,dlc,dltt,ib,oancf,rank,audc,ficc,curcc,idp,dategap
    from sedcand;
  create table cbestp as
  select code, fyear, min(idp) as idp from ccand group by code,fyear;
  create table cbestg as
  select a.code, a.fyear, a.idp, min(b.dategap) as dategap
  from cbestp as a inner join ccand as b
    on a.code=b.code and a.fyear=b.fyear and a.idp=b.idp
  group by a.code,a.fyear,a.idp;
  create table cbest as
  select b.code,b.fyear,b.gvkey,b.datadate,b.at,b.dlc,b.dltt,b.ib,b.oancf,
         b.rank,b.audc,b.ficc,b.curcc,a.idp,a.dategap
  from cbestg as a inner join ccand as b
    on a.code=b.code and a.fyear=b.fyear and a.idp=b.idp and a.dategap=b.dategap;
quit;
proc sort data=cbest out=cbestord nodupkey dupout=cbestdups;
  by code fyear gvkey datadate at dlc dltt ib oancf rank audc ficc curcc idp dategap;
run;
proc sql;
  create table cbestn as
  select code,fyear,count(*) as nbest,count(distinct gvkey) as ngv
  from cbestord group by code,fyear;
  create table cuniq as
  select a.code,a.fyear,a.gvkey,a.datadate,a.at,a.dlc,a.dltt,a.ib,a.oancf,
         a.rank,a.audc,a.ficc,a.curcc,a.idp,a.dategap,b.ngv
  from cbestord as a inner join cbestn as b
    on a.code=b.code and a.fyear=b.fyear
  where b.nbest=1 and b.ngv=1;
  select count(*) as comp_global_annual_records from cg0;
  select count(*) as isin_candidate_rows from isincand;
  select count(*) as sedol_candidate_rows from sedcand;
  select count(*) as total_candidate_rows from ccand;
  select count(*) as best_priority_date_rows from cbest;
  select count(*) as exact_duplicate_best_rows from cbestdups;
  select count(*) as matched_ws_company_years from cbestn;
  select sum(nbest>1) as same_key_best_row_ties from cbestn;
  select sum(ngv>1) as ambiguous_best_company_years from cbestn;
  select count(*) as accepted_unique_comp_global_rows from cuniq;
quit;

/* A row for each selected Worldscope firm-year, with required controls. */
proc sql;
  create table base0 as
  select a.*, s.size1, s.size2, s.eur_factor, s.item8001, s.item8002,
         c.gvkey, c.ngv, c.at as cat, c.dlc as cdlc, c.dltt as cdltt,
         c.ib as cib, c.oancf as coancf, c.audc, c.ficc, c.curcc,
         case when f.freq_unknown=1 then . else coalesce(f.report_freq,0) end as report_freq,
         coalesce(f.report_freq_all,0) as report_freq_all,
         coalesce(f.freq_unknown,0) as freq_unknown,
         sy.nweek, sy.r2, sy.synch,
         g.gdiff,
         d.forsale, d.intshare
  from wsfirm as a
  left join ssize2 as s on a.code=s.code and a.fyear=s.fyear
  left join cuniq as c on a.code=c.code and a.fyear=c.fyear and c.ngv=1
  left join fcnt as f on a.code=f.code and a.fyear=f.fyear
  left join syn as sy on a.code=sy.code and a.fyear=sy.fyear and a.country=sy.country
  left join gdiff as g on a.country=g.iso3
  left join wseg as d on a.code=d.code and a.fyear=d.fyear and a.seq=d.seq
  where a.fyear between 1998 and 2004;
quit;

/* Full-company annual R&D history is not required; build ROA from the prior
   five completed Worldscope years on the same Worldscope code. */
proc sql;
  create table roah as
  select a.code, a.fyear as target_year, b.fyear as hist_year, b.roaw
  from base0 as a left join wsann as b
    on a.code=b.code and b.fyear>=a.fyear-5 and b.fyear<a.fyear
  where a.country ne '' and a.industry not in (4,5,6);
quit;
proc summary data=roah nway;
  class code target_year;
  var roaw;
  output out=roasum(drop=_type_ _freq_) n=nroa std=sdroa;
run;

/* Country controls: annual means of same-date FX ratios; static land uses the
   first in-window nonmissing value, without filling listed-company counts. */
proc sql;
  create table fxusd as
  select a.datadate,
         case when year(a.datadate)=1998 then b.rate/a.rate else b.rate/a.rate end as eurusd
  from fx1 as a inner join fx1 as b on a.datadate=b.datadate
  where a.cur='USD' and b.cur in ('EUR','XEU') and
        ((year(a.datadate)=1998 and b.cur='XEU') or
         (year(a.datadate)>=1999 and b.cur='EUR'));
  create table fxyear as
  select year(datadate) as yr, mean(eurusd) as eurusd, count(*) as nfx
  from fxusd group by calculated yr;
  create table wdim as
  select a.iso3,a.yr,a.gdpusd,a.gdpg,a.pctlevel,a.land,a.nlist,x.eurusd,x.nfx,
         (a.gdpusd*x.eurusd)/1000 as gdpeurk,
         case when a.gdpusd>0 and x.eurusd>0 then log((a.gdpusd*x.eurusd)/1000) else . end as gdp,
         case when a.gdpusd>0 and x.eurusd>0 then log(a.gdpusd*x.eurusd) else . end as gdpeur
  from wdi0 as a left join fxyear as x on a.yr=x.yr;
  create table landstatic as
  select iso3, min(yr) as landyr
  from wdim where yr between 1998 and 2004 and land>0 group by iso3;
  create table landfinal as
  select a.iso3,b.land as land0
  from landstatic as a inner join wdim as b on a.iso3=b.iso3 and a.landyr=b.yr;
  create table vgd as
  select iso3, case when count(gdpg)=7 then var(gdpg) else . end as vargdp,
         count(gdpg) as ngrowth
  from wdim where yr between 1998 and 2004 group by iso3;
  create table wdimfinal as
  select a.iso3,a.yr,a.gdp,a.gdpeur,a.nlist,b.land0,c.vargdp,
         a.gdpg,a.pctlevel,a.eurusd,a.nfx
  from wdim as a left join landfinal as b on a.iso3=b.iso3
  left join vgd as c on a.iso3=c.iso3
  where a.yr between 1998 and 2004;
  select yr, count(*) as countries, sum(missing(gdp)) as missing_gdp,
         sum(missing(nlist)) as missing_nlist, sum(missing(land0)) as missing_land,
         mean(eurusd) as mean_eur_per_usd, min(eurusd) as min_eur_per_usd,
         max(eurusd) as max_eur_per_usd
  from wdimfinal group by yr;
quit;

/* Merge the target sample, current WDI controls, and country-year industry size. */
proc sql;
  create table tgt0 as
  select a.*, w.gdp, w.gdpeur, w.nlist, w.land0, w.vargdp,
         w.gdpg, w.pctlevel, w.eurusd,
         case when a.item7536 in (2,23) then 1
              when a.item7536 in (1,6,8,12,16,18,19) then 0 else . end as adopt,
         case when a.item2999>0 and not missing(a.item3051) and not missing(a.item3251)
              then (a.item3051+a.item3251)/a.item2999
              when a.ngv=1 and a.cat>0 and not missing(a.cdlc) and not missing(a.cdltt)
              then (a.cdlc+a.cdltt)/a.cat else . end as leverage,
         case when not missing(a.item1551) and not missing(a.item4860) and abs(a.item4860)>0
              then abs(a.item1551-a.item4860)/abs(a.item4860)
              when a.ngv=1 and not missing(a.cib) and not missing(a.coancf) and abs(a.coancf)>0
              then abs(a.cib-a.coancf)/abs(a.coancf) else . end as accr,
         case when index(a.audc,'DELOITTE')>0 or index(a.audc,'ERNST')>0 or
                   index(a.audc,'KPMG')>0 or index(a.audc,'PRICEWATERHOUSE')>0 or
                   index(a.audc,'PWC')>0 then 1
              when a.wsaudit=1 then a.wsb4 else . end as big4,
         case when not missing(r.sdroa) and r.nroa=5 then r.sdroa else . end as sdroa,
         case when a.item7210>0 and a.curcd='USD' then log(a.item7210/1000000) else . end as size7210,
         case when w.nlist>0 then log(w.nlist) else . end as lnlist,
         case when w.land0>0 then log(w.land0) else . end as ctysize
  from base0 as a
  left join wdimfinal as w on a.country=w.iso3 and a.fyear=w.yr
  left join roasum as r on a.code=r.code and a.fyear=r.target_year
  where a.country in ('ARG','AUS','AUT','BEL','BRA','CZE','DNK','FIN','FRA','DEU','GRC','HKG',
                      'HUN','IND','IRL','ITA','JPN','LUX','MYS','MEX','NLD','NZL','NOR','POL',
                      'PRT','RUS','SGP','ZAF','ESP','SWE','CHE','TWN','THA','GBR')
    and a.industry not in (4,5,6);
quit;

/* Dated venue sensitivity from every contemporaneous Worldscope–Datastream
   InfoCode link. Positive-volume records only; ambiguous issuer mappings or
   conflicting venue codes cannot establish a home or foreign observation. */
proc sql;
  create table xfirm as
  select distinct a.code,a.fyear,a.country from tgt0 as a;
  create table xlink0 as
  select distinct l.InfoCode,l.code,l.startdate,l.enddate
  from app.ds2ws_linktable(keep=InfoCode code startdate enddate
                           where=(not missing(startdate) and
                                  startdate<='31DEC2004'd and
                                  (missing(enddate) or enddate>='01JAN1998'd))) as l
  where not missing(l.InfoCode) and not missing(l.code);
  create table xtarget as
  select distinct a.code,a.fyear,a.country,l.InfoCode
  from xfirm as a inner join xlink0 as l on a.code=l.code
  where l.startdate<=mdy(12,31,a.fyear) and
        (missing(l.enddate) or l.enddate>=mdy(1,1,a.fyear));
  create table xinfos0 as
  select distinct t.InfoCode from xtarget as t;
  create table xlinks as
  select distinct l.InfoCode,l.code,l.startdate,l.enddate
  from xlink0 as l inner join xinfos0 as i on l.InfoCode=i.InfoCode;
  select count(*) as target_info_codes from xinfos0;
quit;
proc sort data=xinfos0 out=xinfos;
  by InfoCode;
run;
data xinfos;
  set xinfos;
  block=ceil(_n_/2000);
run;
proc sql noprint;
  select coalesce(max(block),0) into :nblocks trimmed from xinfos;
quit;
%macro getxday;
  %if &nblocks>0 %then %do;
    %do k=1 %to &nblocks;
      proc sql noprint;
        select strip(put(InfoCode,best18.)) into :iclist separated by ','
        from xinfos where block=&k order by InfoCode;
      quit;
      data xday&k;
        set dsp.wrds_ds2dsf(keep=InfoCode MarketDate Region Volume
          where=(InfoCode in (&iclist) and MarketDate>='01JAN1998'd and
                 MarketDate<='31DEC2004'd and Volume>0)
          idxname=InfoCode);
        region_u=upcase(strip(Region));
        keep InfoCode MarketDate Region region_u;
      run;
    %end;
    data xdays;
      set %do k=1 %to &nblocks; xday&k %end;;
    run;
  %end;
  %else %do;
    data xdays;
      if 0 then set dsp.wrds_ds2dsf(keep=InfoCode MarketDate Region Volume);
      length region_u $8;
      stop;
      keep InfoCode MarketDate Region region_u;
    run;
  %end;
%mend;
%getxday;
proc sort data=xdays out=xdayuniq nodupkey;
  by InfoCode MarketDate region_u;
run;
proc sql;
  create table xregn as
  select d.InfoCode,d.MarketDate,count(distinct d.region_u) as nregion
  from xdayuniq as d group by d.InfoCode,d.MarketDate;
  create table xmap0 as
  select distinct d.InfoCode,d.MarketDate,l.code
  from xdayuniq as d inner join xlinks as l on d.InfoCode=l.InfoCode
  where d.MarketDate>=l.startdate and
        (missing(l.enddate) or d.MarketDate<=l.enddate);
  create table xmapn as
  select m.InfoCode,m.MarketDate,count(distinct m.code) as ncode
  from xmap0 as m group by m.InfoCode,m.MarketDate;
  create table xobs0 as
  select m.code,m.InfoCode,m.MarketDate,f.country,d.region_u,n.ncode,r.nregion
  from xmap0 as m inner join xmapn as n
    on m.InfoCode=n.InfoCode and m.MarketDate=n.MarketDate
  inner join xdayuniq as d
    on m.InfoCode=d.InfoCode and m.MarketDate=d.MarketDate
  inner join xregn as r
    on m.InfoCode=r.InfoCode and m.MarketDate=r.MarketDate
  inner join xfirm as f
    on m.code=f.code and year(m.MarketDate)=f.fyear;
quit;
data xobs;
  set xobs0;
  home=0; foreign=0; unknown=0;
  home_seen=0; foreign_seen=0;
  ambig_link=(ncode ne 1);
  ambig_region=(nregion ne 1);
  regionknown=(lengthn(region_u) in (2,3) and
               verify(strip(region_u),'ABCDEFGHIJKLMNOPQRSTUVWXYZ')=0);
  if ncode=1 and nregion=1 then do;
    select (country);
      when ('ARG') if region_u in ('ARG','AR') then home=1;
      when ('AUS') if region_u in ('AUS','AU') then home=1;
      when ('AUT') if region_u in ('AUT','AT') then home=1;
      when ('BEL') if region_u in ('BEL','BE') then home=1;
      when ('BRA') if region_u in ('BRA','BR') then home=1;
      when ('CZE') if region_u in ('CZE','CZ') then home=1;
      when ('DNK') if region_u in ('DNK','DK') then home=1;
      when ('FIN') if region_u in ('FIN','FI') then home=1;
      when ('FRA') if region_u in ('FRA','FR') then home=1;
      when ('DEU') if region_u in ('DEU','DE') then home=1;
      when ('GRC') if region_u in ('GRC','GR','EL') then home=1;
      when ('HKG') if region_u in ('HKG','HK') then home=1;
      when ('HUN') if region_u in ('HUN','HU') then home=1;
      when ('IND') if region_u in ('IND','IN') then home=1;
      when ('IRL') if region_u in ('IRL','IE') then home=1;
      when ('ITA') if region_u in ('ITA','IT') then home=1;
      when ('JPN') if region_u in ('JPN','JP') then home=1;
      when ('LUX') if region_u in ('LUX','LU') then home=1;
      when ('MYS') if region_u in ('MYS','MY') then home=1;
      when ('MEX') if region_u in ('MEX','MX') then home=1;
      when ('NLD') if region_u in ('NLD','NL') then home=1;
      when ('NZL') if region_u in ('NZL','NZ') then home=1;
      when ('NOR') if region_u in ('NOR','NO') then home=1;
      when ('POL') if region_u in ('POL','PL') then home=1;
      when ('PRT') if region_u in ('PRT','PT') then home=1;
      when ('RUS') if region_u in ('RUS','RU') then home=1;
      when ('SGP') if region_u in ('SGP','SG') then home=1;
      when ('ZAF') if region_u in ('ZAF','ZA') then home=1;
      when ('ESP') if region_u in ('ESP','ES') then home=1;
      when ('SWE') if region_u in ('SWE','SE') then home=1;
      when ('CHE') if region_u in ('CHE','CH') then home=1;
      when ('TWN') if region_u in ('TWN','TW') then home=1;
      when ('THA') if region_u in ('THA','TH') then home=1;
      when ('GBR') if region_u in ('GBR','GB','UK') then home=1;
      otherwise;
    end;
    if home=1 then home_seen=1;
    else if regionknown then foreign_seen=1;
    else unknown=1;
  end;
  keep code InfoCode MarketDate home_seen foreign_seen unknown
       ambig_link ambig_region;
run;
proc sql;
  create table xagg as
  select o.code,year(o.MarketDate) as fyear,
         max(o.home_seen) as home_seen,
         max(o.foreign_seen) as foreign_seen,
         max(o.unknown) as unknown_region_seen,
         max(o.ambig_link) as ambiguous_link_seen,
         max(o.ambig_region) as ambiguous_region_seen,
         count(distinct o.InfoCode) as active_info_codes
  from xobs as o group by o.code,calculated fyear;
  create table cross_ds as
  select a.code,a.fyear,a.country,
         coalesce(x.home_seen,0) as home_seen,
         coalesce(x.foreign_seen,0) as foreign_seen,
         coalesce(x.unknown_region_seen,0) as unknown_region_seen,
         coalesce(x.ambiguous_link_seen,0) as ambiguous_link_seen,
         coalesce(x.ambiguous_region_seen,0) as ambiguous_region_seen,
         coalesce(x.active_info_codes,0) as active_info_codes,
         case when x.home_seen=1 and x.foreign_seen=1 then 1
              when x.home_seen=1 and x.foreign_seen=0 and
                   x.unknown_region_seen=0 and x.ambiguous_link_seen=0 and
                   x.ambiguous_region_seen=0 then 0 else . end as cross_ds
  from xfirm as a left join xagg as x
    on a.code=x.code and a.fyear=x.fyear;
  select c.fyear,count(*) as firmyears,
         sum(c.cross_ds=1) as cross_yes,sum(c.cross_ds=0) as cross_no,
         sum(missing(c.cross_ds)) as cross_unknown,
         sum(c.home_seen=1) as home_observed,
         sum(c.foreign_seen=1) as foreign_observed,
         sum(c.unknown_region_seen=1) as unknown_region,
         sum(c.ambiguous_link_seen=1) as ambiguous_link,
         sum(c.ambiguous_region_seen=1) as ambiguous_region
  from cross_ds as c group by c.fyear;
quit;

/* Source-defined Cross from current Worldscope STOCK_HEADER item 5427.
   Field 05427 maps one-based character positions to exchanges; retain the
   leading blanks. This is a current snapshot, not listing-event history. */
proc sql;
  create table whkey0 as
  select distinct a.code,a.country from tgt0 as a;
  create table whkeyn as
  select k.code,count(*) as nc from whkey0 as k group by k.code;
  create table whkey as
  select k.code,k.country,n.nc
  from whkey0 as k inner join whkeyn as n on k.code=n.code
  where n.nc=1;
  create table whdr0 as
  select k.code,k.country,k.nc,h.freq,h.year_,h.date_,h.item5427
  from whkey as k left join ws.wrds_ws_stock_header as h on k.code=h.code;
  select count(*) as target_unique_code_country_rows,
         sum(n.nc ne 1) as target_country_conflict_codes
  from whkeyn as n;
  select count(*) as selected_header_rows,
         count(distinct h.code) as selected_header_codes,
         sum(not missing(h.freq)) as header_matches,
         sum(missing(h.freq)) as header_unmatched,
         sum(h.freq ne 'C') as noncurrent_frequency,
         sum(h.year_ ne 0) as nonzero_year,
         sum(missing(h.item5427)) as blank_listing_vector,
         min(h.date_) as earliest_header_date format=date9.,
         max(h.date_) as latest_header_date format=date9.
  from whdr0 as h;
quit;
data whdr1;
  set whdr0;
  array marketpos[126] $3 _temporary_ (
    'USA','USA','USA','CHN','USA','USA','USA','USA','USA','CAN',
    'CAN','NLD','ESP','BEL','DNK','DEU','DEU','CHE','FIN','HKG',
    'ZAF','MYS','GBR','ESP','AUS','JAM','MEX','NZL','JPN','NOR',
    'FRA','ITA','KOR','SGP','SWE','AUS','JPN','AUT','???','CHE',
    'GRC','THA','COL','IND','ARG','VEN','TUR','PAK','PER','PRT',
    'PHL','BRA','CHL','BRA','TWN','IDN','???','CHN','IRL','LUX',
    'ISR','???','HUN','POL','JOR','NGA','LKA','ZWE','CZE','RUS',
    'SVK','SVN','???','EGY','MAR','???','???','CAN','JPN','BIH',
    'BIH','SAU','BHR','BGR','CYP','EST','DEU','ISL','IND','JPN',
    'KWT','LVA','MLT','LTU','QAT','ROU','SAU','ARE','ARE','KEN',
    'LBN','OMN','TUN','HRV','KAZ','MUS','SRB','UKR','VNM','VNM',
    'RUS','MKD','PSE','TZA','UGA','AUS','BWA','???','NAM','ZMB',
    'BGD','KOR','UZB','IRQ','RWA','SYR'
  );
  length marker $1;
  xcount=0; nhome=0; nforeign=0; nambig=0; nunusual=0; nextra=0;
  home_seen=0; foreign_seen=0; unknown_flag=0; cross_ws=.;
  if nc=1 and not missing(country) and freq='C' and year_=0 and not missing(item5427) then do;
    do pos=1 to 126;
      marker=substr(item5427,pos,1);
      if marker='X' then do;
        xcount+1;
        if marketpos[pos]='???' then do; nambig+1; unknown_flag=1; end;
        else if marketpos[pos]=country then do; nhome+1; home_seen=1; end;
        else do; nforeign+1; foreign_seen=1; end;
      end;
      else if marker ne ' ' then do; nunusual+1; unknown_flag=1; end;
    end;
    lastpos=lengthn(item5427);
    if lastpos>126 then do pos=127 to lastpos;
      marker=substr(item5427,pos,1);
      if marker ne ' ' then do; nextra+1; unknown_flag=1; end;
    end;
    if foreign_seen=1 then cross_ws=1;
    else if home_seen=1 and unknown_flag=0 then cross_ws=0;
  end;
  blank_vector=missing(item5427);
  no_home_foreign=(cross_ws=1 and home_seen=0);
  bad_header=(freq ne 'C' or year_ ne 0);
  label cross_ws='Worldscope current foreign exchange listing indicator'
        no_home_foreign='Foreign marker with no home marker'
        nambig='Unknown or ambiguous exchange-position markers'
        nunusual='Nonblank non-X markers within mapped positions'
        nextra='Nonblank markers beyond guide position 126';
  keep code country freq year_ date_ cross_ws xcount nhome nforeign
       nambig nunusual nextra home_seen foreign_seen unknown_flag
       blank_vector no_home_foreign bad_header;
run;
proc sql;
  select count(*) as selected_header_codes,
         count(distinct h.code) as unique_header_codes,
         sum(not missing(h.cross_ws)) as cross_classified,
         sum(h.cross_ws=1) as cross_foreign,
         sum(h.cross_ws=0) as cross_home_only,
         sum(missing(h.cross_ws)) as cross_unknown,
         sum(h.blank_vector=1) as blank_vectors,
         sum(h.no_home_foreign=1) as foreign_without_home_marker,
         sum(h.nambig>0) as ambiguous_position_firms,
         sum(h.nunusual>0) as unusual_symbol_firms,
         sum(h.nextra>0) as beyond_126_firms,
         sum(h.bad_header=1) as unexpected_header_records
  from whdr1 as h;
  select h.country,count(*) as firms,
         sum(h.cross_ws=1) as cross_foreign,
         sum(h.cross_ws=0) as cross_home_only,
         sum(missing(h.cross_ws)) as cross_unknown,
         sum(h.no_home_foreign=1) as foreign_without_home_marker
  from whdr1 as h group by h.country;
quit;

/* Long-term growth and an IBES annual EPS observation at the fiscal end. */
data ibes0;
  set ib.statsum_epsint(keep=TICKER CUSIP STATPERS MEASURE FPI FPEDATS MEANEST NUMEST USFIRM
                        where=(USFIRM=0 and MEASURE='EPS' and
                               STATPERS>='01JAN1997'd and STATPERS<='31DEC2004'd and
                               (FPI='0' or FPI='1')));
  ticker_u=upcase(strip(TICKER));
  stat=STATPERS;
  fped=FPEDATS;
  if ticker_u ne '' then output;
  keep ticker_u stat fpi fped meanest numest;
run;
proc sql;
  create table ibcand as
  select a.code,a.fyear,a.fye,a.ibestic,b.fpi,b.stat,b.fped,b.meanest,b.numest,
         (a.fye-b.stat) as age,
         abs(b.fped-a.fye) as fped_gap
  from tgt0 as a inner join ibes0 as b
    on a.ibestic=b.ticker_u and b.stat<=a.fye
  where a.fyear between 1998 and 2004;
  create table ibbest as
  select code,fyear,fpi,max(stat) as stat
  from ibcand group by code,fyear,fpi;
  create table ibbest2 as
  select b.code,b.fyear,b.fpi,b.stat,
         case when b.fpi='1' then min(a.fped_gap) else . end as fped_gap
  from ibbest as b inner join ibcand as a
    on b.code=a.code and b.fyear=a.fyear and b.fpi=a.fpi and b.stat=a.stat
  group by b.code,b.fyear,b.fpi,b.stat;
  create table ibfinal as
  select a.code,a.fyear,
         max(case when a.fpi='0' and a.meanest>0 then log(a.meanest/100) else . end) as growth,
         max(case when a.fpi='1' and a.numest>0 then log(1+a.numest) else . end) as foll,
         max(case when a.fpi='1' and a.numest>0 then a.numest else . end) as n_analyst
  from ibcand as a inner join ibbest2 as b
    on a.code=b.code and a.fyear=b.fyear and a.fpi=b.fpi and a.stat=b.stat and
       (a.fpi ne '1' or a.fped_gap=b.fped_gap)
  group by a.code,a.fyear;
  select fyear, count(*) as matched_ibes_rows,
         sum(not missing(growth)) as growth_nonmissing,
         sum(not missing(foll)) as annual_eps_coverage
  from ibfinal group by fyear;
quit;

/* Industry size is global within the Worldscope general-industry/year sample. */
proc sql;
  create table indsize as
  select fyear, industry, count(distinct code) as nind
  from tgt0 where not missing(industry) group by fyear,industry;
  create table final0 as
  select a.*, w.cross_ws as cross, b.growth, b.foll, i.nind,
         d.cross_ds,w.home_seen as cross_home_seen,
         w.foreign_seen as cross_foreign_seen,
         w.no_home_foreign as cross_home_marker_absent,
         w.unknown_flag as cross_unknown_marker,
         case when i.nind>0 then log(i.nind) else . end as lnind,
         case when a.size1 ne . and a.size2 ne . then 1 else 0 end as size_common,
         case when a.vargdp ne . and a.pctlevel ne . then 1 else 0 end as gdpok
  from tgt0 as a
  left join whdr1 as w on a.code=w.code
  left join cross_ds as d on a.code=d.code and a.fyear=d.fyear
  left join ibfinal as b on a.code=b.code and a.fyear=b.fyear
  left join indsize as i on a.fyear=i.fyear and a.industry=i.industry;
quit;

/* Alternative VarGDP computed from the 1997–2004 constant-price per-capita
   levels. Growth is a percentage change, then the 1998–2004 sample variance. */
proc sort data=wdim out=wdimord;
  by iso3 yr;
run;
data wchg;
  set wdimord;
  by iso3;
  prevlev=lag(pctlevel);
  if first.iso3 then prevlev=.;
  if yr>=1998 and yr<=2004 and prevlev>0 and pctlevel>0 then
    level_growth=100*(pctlevel/prevlev-1);
run;
proc summary data=wchg nway;
  class iso3;
  var level_growth;
  output out=vlevel(drop=_type_ _freq_) n=nlev var=vargdpl;
run;
data vlevel;
  set vlevel;
  if nlev ne 7 then vargdpl=.;
run;
proc sql;
  create table final1 as
  select a.*, v.vargdpl, v.nlev
  from final0 as a left join vlevel as v on a.country=v.iso3;
quit;

/* Detailed source/sample attrition and aggregate checks; no raw observations. */
proc sql;
  select fyear, count(*) as ws_nonfinancial_rows,
         sum(not missing(adopt)) as classified_adoption,
         sum(freq_unknown=1) as unknown_interim_frequency,
         sum(missing(report_freq)) as missing_interim_frequency,
         sum(not missing(report_freq)) as known_interim_frequency,
         sum(not missing(synch)) as synch_available,
         sum(not missing(growth)) as growth_available,
         sum(not missing(forsale)) as foreign_sales_available,
         sum(not missing(big4)) as big4_available,
         sum(not missing(size1)) as size_available,
         sum(not missing(leverage)) as leverage_available,
         sum(not missing(accr)) as accr_available,
         sum(not missing(sdroa)) as stdroa_available,
         sum(not missing(gdp)) as gdp_available,
         sum(not missing(nlist)) as nlist_available,
         sum(not missing(land0)) as land_available,
         sum(not missing(vargdp)) as vargdp_available,
         sum(not missing(cross)) as cross_available,
         sum(not missing(cross_ds)) as dated_ds_cross_available,
         sum(cross=1) as cross_foreign,
         sum(cross=0) as cross_home_only,
         sum(cross_home_marker_absent=1) as cross_home_marker_absent,
         sum(cross_unknown_marker=1) as cross_unknown_markers
  from final1 group by fyear;
  select count(*) as source_frame_n,
         count(distinct code) as firms,
         count(distinct country) as countries,
         sum(country='TWN') as taiwan_firmyears,
         sum(not missing(synch)) as synch_n,
         mean(synch) as mean_synch,
         mean(r2) as mean_r2,
         mean(forsale) as mean_forsale,
         mean(sdroa) as mean_sdroa,
         mean(gdp) as mean_gdp_thousands,
         mean(gdpeur) as mean_gdp_eur,
         mean(vargdp) as mean_vargdp,
         mean(lnind) as mean_lnind,
         mean(lnlist) as mean_lnlist,
         mean(ctysize) as mean_ctysize
  from final1;
  select fyear,country,count(*) as firmyears,
         sum(not missing(nlist)) as nlist_n,
         sum(not missing(gdp)) as gdp_n
  from final1 group by fyear,country;
quit;

/* Validate market-cap units against the U.S.-dollar Worldscope field. */
proc sql;
  create table szcheck as
  select code,fyear,size1,size7210,
         exp(size1-size7210) as size_ratio
  from final1 where not missing(size1) and not missing(size7210);
  select count(*) as size_unit_overlap,
         median(size_ratio) as median_size_ratio,
         min(size_ratio) as min_size_ratio,
         max(size_ratio) as max_size_ratio
  from szcheck;
  create table sztime as
  select exp(size2-size1) as fiscal_to_year_end_ratio
  from final1 where not missing(size1) and not missing(size2);
  select count(*) as size_timing_overlap,
         median(fiscal_to_year_end_ratio) as median_fiscal_to_year_end_ratio,
         min(fiscal_to_year_end_ratio) as min_fiscal_to_year_end_ratio,
         max(fiscal_to_year_end_ratio) as max_fiscal_to_year_end_ratio
  from sztime;
quit;

/* The final flags keep stage eligibility separate; Stata reports estimation N. */
data final2;
  set final1;
  baselineok=(not missing(synch) and not missing(adopt) and not missing(accr) and
              not missing(big4) and not missing(size1) and not missing(lnind) and
              not missing(leverage) and not missing(report_freq) and not missing(sdroa) and
              not missing(cross) and not missing(gdiff) and not missing(gdp) and
              not missing(lnlist) and not missing(ctysize) and not missing(vargdp) and
              not missing(growth) and not missing(forsale));
  sizecommon=(baselineok=1 and not missing(size2));
  label code='Worldscope company code'
        fyear='Worldscope year'
        synch='Market-model synchronicity'
        r2='Market-model R-squared'
        adopt='IFRS adoption indicator'
        accr='Absolute accruals scaled by absolute operating cash flow'
        big4='Big Four auditor indicator'
        size1='Log year-end market capitalization in EUR millions'
        size2='Log fiscal-period-end market capitalization in EUR millions'
        lnind='Log global industry-year firm count'
        leverage='Total debt to total assets'
        report_freq='Interim report count'
        report_freq_all='Interim report count including undefined source code'
        freq_unknown='Undefined interim-frequency source code indicator'
        sdroa='Five-year historical ROA standard deviation'
        cross='Worldscope foreign-exchange listing indicator'
        cross_ds='Dated Datastream venue sensitivity'
        cross_home_seen='Worldscope home exchange marker observed'
        cross_foreign_seen='Worldscope foreign exchange marker observed'
        gdiff='Domestic GAAP difference count'
        gdp='Log GDP per capita in EUR thousands'
        gdpeur='Log GDP per capita in EUR'
        nlist='Listed domestic companies'
        lnlist='Log listed domestic companies'
        land0='Land area in square kilometers'
        ctysize='Log land area in square kilometers'
        vargdp='Variance of annual GDP per capita growth'
        vargdpl='Level-derived variance of annual GDP per capita growth'
        growth='Log I/B/E/S long-term EPS growth'
        forsale='Foreign sales share of total sales'
        baselineok='Complete baseline and selection input indicator';
run;
proc sql;
  select fyear,count(*) as firmyears,
         sum(baselineok) as baseline_complete,
         sum(sizecommon) as common_size_complete
  from final2 group by fyear;
  select count(*) as frame_n,sum(baselineok) as baseline_complete_n,
         sum(sizecommon) as common_size_n,
         count(distinct code) as firms
  from final2;
quit;

/* Export one analysis file with separate eligibility flags. */
data out.ifrs_synch_15382;
  set final2;
  keep code fyear country industry synch r2 nweek adopt accr big4 size1 size2
       lnind leverage report_freq report_freq_all freq_unknown sdroa cross gdiff gdp gdpeur
       nlist lnlist land0 ctysize
       vargdp vargdpl growth forsale foll sizecommon baselineok;
run;
