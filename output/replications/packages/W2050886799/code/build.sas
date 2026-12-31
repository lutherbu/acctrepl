options errorabend nonumber nodate msglevel=i;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname ds "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname dc "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/index_constituents" access=readonly;
libname lk "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname ib "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname out "data";
libname fitdiag "runtime";

/* Parse the accepted wide CPI/SDMX files to compact local CSVs before SAS construction. */
filename pyout pipe "python -B scripts/parse_inputs.py";
data _null_;
  infile pyout truncover;
  input parsed_line $char512.;
  putlog parsed_line;
run;
filename pyout clear;

proc import datafile="%sysget(ACCTREPL_INPUT_11)" out=work.mandate_raw dbms=csv replace;
  guessingrows=max; getnames=yes;
run;
data work.mandate;
  set work.mandate_raw;
  length iso3 $3 country_name $80;
  country_name=strip(country);
  if vtype(announcement)='N' then announce_date=announcement;
  else announce_date=input(strip(vvalue(announcement)),anydtdte.);
  if vtype(adoption)='N' then adopt_date=adoption;
  else adopt_date=input(strip(vvalue(adoption)),anydtdte.);
  format announce_date adopt_date date9.;
  if missing(iso3) or missing(announce_date) or missing(adopt_date) then delete;
  keep iso3 country_name announce_date adopt_date;
run;
proc sql;
  create table work.mandate_guard as
  select count(*) as n_rows,count(distinct iso3) as n_iso3,
         sum(missing(announce_date) or missing(adopt_date) or missing(iso3)) as n_missing
  from work.mandate;
quit;
data _null_;
  set work.mandate_guard;
  if n_rows ne 26 or n_iso3 ne 26 or n_missing ne 0 then do;
    putlog 'ERROR: The mandate-date input must contain 26 valid unique ISO3 records.';
    abort cancel;
  end;
run;

/* Annual statements keep the highest available sequence per actual fiscal end. */
data work.funda0;
  length doccur $3 sedol $6 ibticker $7;
  set ws.wrds_ws_funda(keep=code year_ freq seq ITEM5350 ITEM2999 ITEM3351 ITEM3501 ITEM7220 ITEM7230 ITEM7536 ITEM8256 ITEM8301 ITEM6099 ITEM6006 ITEM6038 ITEM7210);
  where upcase(freq)='A' and year_>=1995 and year_<=2010 and not missing(ITEM5350);
  fye=ITEM5350; fyear=year(fye); stdcode=ITEM7536;
  assets=ITEM2999; liabilities=ITEM3351; equity=ITEM3501;
  equity_usd=ITEM7220; assets_usd=ITEM7230; payout=ITEM8256; roe=ITEM8301;
  doccur=upcase(strip(ITEM6099));
  if stdcode in (2,6,8,12,16,18,19,23) then ifrs=1;
  else if not missing(stdcode) then ifrs=0;
  else ifrs=.;
  if stdcode in (2,23) then ifrs_narrow=1;
  else if not missing(stdcode) then ifrs_narrow=0;
  else ifrs_narrow=.;
  if stdcode in (3,13,20) then usgaap_code=1; else if not missing(stdcode) then usgaap_code=0; else usgaap_code=.;
  format fye date9.;
  sedol=upcase(strip(ITEM6006)); ibticker=upcase(strip(ITEM6038));
  keep code year_ seq fye fyear stdcode ifrs ifrs_narrow usgaap_code assets liabilities equity equity_usd assets_usd payout roe doccur sedol ibticker ITEM7210;
run;
proc sort data=work.funda0 out=work.funda1;
  by code fye descending year_ descending seq;
run;

/* The annual stock row carries the fiscal book value/share and share count. */
data work.stock0;
  set ws.wrds_ws_stock(keep=code year_ freq seq date_ ITEM5301 ITEM5491);
  where upcase(freq)='A' and year_>=1995 and year_<=2010;
  shares_ws=ITEM5301; bveps=ITEM5491; stockdate=date_;
  if not missing(code) and not missing(year_) and not missing(seq);
  keep code year_ freq seq stockdate shares_ws bveps;
run;
proc sql;
  create table work.stock_n as
  select code,year_,freq,seq,count(*) as nstock
  from work.stock0 group by code,year_,freq,seq;
  create table work.stock as
  select a.* from work.stock0 as a inner join work.stock_n as n
  on a.code=n.code and a.year_=n.year_ and a.freq=n.freq and a.seq=n.seq
  where n.nstock=1;
quit;
data work.funda;
  set work.funda1; by code fye; if first.fye;
run;

/* Company header country and SIC are static/current-vintage fields. */
data work.company0;
  set ws.wrds_ws_company(keep=code ITEM6026 ITEM6027 ITEM7021 ITEM7022 Year_);
  length ctry $80 iso3 $3;
  ctry=upcase(strip(ITEM6026));
  select (ctry);
    when ('ARGENTINA') iso3='ARG'; when ('BERMUDA') iso3='BMU'; when ('BRAZIL') iso3='BRA';
    when ('CANADA') iso3='CAN'; when ('CHILE') iso3='CHL'; when ('CHINA') iso3='CHN';
    when ('COLOMBIA') iso3='COL'; when ('EGYPT') iso3='EGY'; when ('INDIA') iso3='IND';
    when ('INDONESIA') iso3='IDN'; when ('ISRAEL') iso3='ISR'; when ('JAPAN') iso3='JPN';
    when ('KOREA') iso3='KOR'; when ('KOREA (SOUTH)') iso3='KOR'; when ('REPUBLIC OF KOREA') iso3='KOR';
    when ('MALAYSIA') iso3='MYS'; when ('MEXICO') iso3='MEX'; when ('MOROCCO') iso3='MAR';
    when ('NEW ZEALAND') iso3='NZL'; when ('PAKISTAN') iso3='PAK'; when ('PERU') iso3='PER';
    when ('RUSSIA') iso3='RUS'; when ('RUSSIAN FEDERATION') iso3='RUS'; when ('SRI LANKA') iso3='LKA';
    when ('TAIWAN') iso3='TWN'; when ('THAILAND') iso3='THA'; when ('TURKEY') iso3='TUR';
    when ('UNITED STATES') iso3='USA'; when ('UNITED STATES OF AMERICA') iso3='USA';
    when ('AUSTRALIA') iso3='AUS'; when ('AUSTRIA') iso3='AUT'; when ('BELGIUM') iso3='BEL';
    when ('CZECH REPUBLIC') iso3='CZE'; when ('CZECHIA') iso3='CZE'; when ('DENMARK') iso3='DNK';
    when ('FINLAND') iso3='FIN'; when ('FRANCE') iso3='FRA'; when ('GERMANY') iso3='DEU';
    when ('GREECE') iso3='GRC'; when ('HONG KONG') iso3='HKG'; when ('HUNGARY') iso3='HUN';
    when ('IRELAND') iso3='IRL'; when ('ITALY') iso3='ITA'; when ('LUXEMBOURG') iso3='LUX';
    when ('NETHERLANDS') iso3='NLD'; when ('NORWAY') iso3='NOR'; when ('PHILIPPINES') iso3='PHL';
    when ('POLAND') iso3='POL'; when ('PORTUGAL') iso3='PRT'; when ('SINGAPORE') iso3='SGP';
    when ('SOUTH AFRICA') iso3='ZAF'; when ('SPAIN') iso3='ESP'; when ('SWEDEN') iso3='SWE';
    when ('SWITZERLAND') iso3='CHE'; when ('UNITED KINGDOM') iso3='GBR'; when ('VENEZUELA') iso3='VEN';
    otherwise iso3='';
  end;
  sic=floor(ITEM7021); if missing(sic) then sic=floor(ITEM7022); sic2=floor(sic/100);
  if sic2 in (13,29) then industry=1;
  else if sic2>=60 and sic2<=69 then industry=2;
  else if sic2 in (25,30,36,37,50,55,57) then industry=3;
  else if sic2 in (10,12,14,24,26,28,33) then industry=4;
  else if sic2 in (1,20,21,54) then industry=5;
  else if sic2 in (15,16,17,32,52) then industry=6;
  else if sic2 in (34,35,38) then industry=7;
  else if sic2 in (40,41,42,44,45,47) then industry=8;
  else if sic2 in (46,48,49) then industry=9;
  else if sic2 in (22,23,31,51,53,56,59) then industry=10;
  else if sic2 in (72,73,75,80,82,89) then industry=11;
  else if sic2 in (27,58,70,78,79) then industry=12;
  else if not missing(sic2) then industry=13;
  keep code ctry iso3 ITEM6027 ITEM7021 ITEM7022 Year_ sic sic2 industry;
run;
proc sort data=work.company0 out=work.company nodupkey; by code; run;
data work.stock_header0;
  set ws.wrds_ws_stock_header(keep=code freq year_ ITEM5427 ITEM5661);
  where upcase(freq)='C' and year_=0;
  exchange_vector_present=not missing(ITEM5427);
  index_vector_present=not missing(ITEM5661);
  us_market_flag=.;
  if not missing(ITEM5427) then do;
    us_market_flag=0;
    do _p=1 to 9;
      if substr(ITEM5427,_p,1)='X' then us_market_flag=1;
    end;
  end;
  keep code exchange_vector_present index_vector_present us_market_flag;
run;
proc sort data=work.stock_header0 out=work.stock_header nodupkey; by code; run;
proc sql;
  title 'Static Worldscope header coverage';
  select count(*) as header_codes,sum(exchange_vector_present) as nonblank_exchange_vectors,
         sum(index_vector_present) as nonblank_index_vectors
  from work.stock_header;
quit;
title;
proc import datafile="data/cpi_long.csv" out=work.cpi_raw dbms=csv replace;
  guessingrows=max; getnames=yes;
run;
data work.cpi_raw;
  set work.cpi_raw;
  length source $3 iso3 $3;
  source=upcase(strip(source)); iso3=upcase(strip(iso3));
  month_date=mdy(mod(ym,100),1,floor(ym/100));
  if ym>=198001 and ym<=201212 and index_value>0 and not missing(iso3);
  format month_date date9.;
run;
proc sql;
  create table work.cpi_dups as
  select iso3,source,ym,count(*) as nrec
  from work.cpi_raw group by iso3,source,ym;
  create table work.cpi_level as
  select a.* from work.cpi_raw as a inner join work.cpi_dups as d
  on a.iso3=d.iso3 and a.source=d.source and a.ym=d.ym where d.nrec=1;
  create table work.cpi_cov as
  select iso3,source,count(*) as nlev
  from work.cpi_level where month_date between '01jan1980'd and '31dec2012'd
  group by iso3,source;
quit;
proc sort data=work.cpi_cov; by iso3 descending nlev descending source; run;
data work.cpi_choice;
  set work.cpi_cov; by iso3;
  if first.iso3;
  length source_alt $3;
  if source='WBG' then source_alt='BIS'; else source_alt='WBG';
run;
data work.cpi_gyear;
  do gyear=2001 to 2012; output; end;
run;
proc sql;
  create table work.cpi_fwd as
  select a.iso3,a.source,a.month_date,year(a.month_date) as start_year,
         (b.index_value/a.index_value)-1 as infl12
  from work.cpi_level as a inner join work.cpi_level as b
  on a.iso3=b.iso3 and a.source=b.source
   and intnx('month',a.month_date,12,'same')=b.month_date
  where a.index_value>0 and b.index_value>0;
  create table work.cpi_year as
  select iso3,source,start_year,median(infl12) as med_infl,count(infl12) as n_months
  from work.cpi_fwd group by iso3,source,start_year;
  create table work.cpi_hist as
  select iso3,source,median(infl12) as hist_infl,count(infl12) as n_hist
  from work.cpi_fwd where start_year>=1980 and start_year<=2005
  group by iso3,source;
  create table work.cpi_yeargrid as
  select c.iso3,c.source as primary_source,c.source_alt,y.gyear
  from work.cpi_choice as c,work.cpi_gyear as y;
  create table work.cpi_expect0 as
  select g.iso3,g.gyear,g.primary_source,g.source_alt,
         p.med_infl as primary_raw,p.n_months as primary_n,h.hist_infl as primary_hist,h.n_hist as primary_hist_n,
         a.med_infl as alt_raw,a.n_months as alt_n,j.hist_infl as alt_hist,j.n_hist as alt_hist_n
  from work.cpi_yeargrid as g
  left join work.cpi_year as p on g.iso3=p.iso3 and g.primary_source=p.source and g.gyear=p.start_year
  left join work.cpi_hist as h on g.iso3=h.iso3 and g.primary_source=h.source
  left join work.cpi_year as a on g.iso3=a.iso3 and g.source_alt=a.source and g.gyear=a.start_year
  left join work.cpi_hist as j on g.iso3=j.iso3 and g.source_alt=j.source;
quit;
data work.cpi_expect;
  set work.cpi_expect0;
  if primary_n=12 then do;
    if primary_raw<0 then g_primary=primary_hist; else g_primary=primary_raw;
    if g_primary<=0 then g_primary=.;
  end;
  if alt_n=12 then do;
    if alt_raw<0 then g_alt=alt_hist; else g_alt=alt_raw;
    if g_alt<=0 then g_alt=.;
  end;
  label g_primary='Primary-source country inflation growth' g_alt='Other-provider inflation growth';
run;

proc import datafile="data/imf_rates_long.csv" out=work.imf_raw dbms=csv replace;
  guessingrows=max; getnames=yes;
run;
proc import datafile="data/euribor_long.csv" out=work.eur_raw dbms=csv replace;
  guessingrows=max; getnames=yes;
run;
data work.imf_rates;
  length country $3 indicator $40;
  set work.imf_raw(rename=(country=raw_country indicator=raw_indicator));
  country=upcase(strip(raw_country)); indicator=upcase(strip(raw_indicator));
  rate_year=floor(ym/100); rate_month=mod(ym,100);
  if frequency='M' and rate_year>=2001 and rate_year<=2007 and rate_month>=1 and rate_month<=12 and rate_value ne .;
  if indicator='GSTBILY_S3M_RT_PT_A_PT' then rate_rank=1;
  else if indicator='GSTBILY_RT_PT_A_PT' then rate_rank=2;
  else if indicator='MMRT_RT_PT_A_PT' then rate_rank=3;
  else delete;
  drop raw_country raw_indicator;
run;
proc sql;
  create table work.imf_ranks as
  select country,indicator,rate_rank,count(*) as n_months
  from work.imf_rates group by country,indicator,rate_rank;
quit;
proc sort data=work.imf_ranks(where=(rate_rank<=2)); by country rate_rank descending n_months; run;
data work.imf_choice;
  set work.imf_ranks; by country;
  if first.country;
run;
proc sql;
  create table work.imf_selected as
  select a.* from work.imf_rates as a inner join work.imf_choice as c
  on a.country=c.country and a.indicator=c.indicator;
  create table work.imf_year as
  select country,rate_year,median(rate_value) as med_rate,count(rate_value) as n_months,
         max(indicator) as rate_source
  from work.imf_selected group by country,rate_year;
  create table work.imf_alt as
  select country,rate_year,median(rate_value) as med_rate,count(rate_value) as n_months,
         max(indicator) as rate_source
  from work.imf_rates where rate_rank=3 group by country,rate_year;
  create table work.eur_month as
  select floor(ym/100) as rate_year,rate_value
  from work.eur_raw
  where upcase(strip(ref_area))='U2' and upcase(strip(currency))='EUR'
    and upcase(strip(instrument))='MM' and upcase(strip(data_type))='HSTA'
    and upcase(strip(unit))='PCPA' and floor(ym/100) between 2001 and 2007;
  create table work.eur_year as
  select rate_year,median(rate_value) as med_rate,count(rate_value) as n_months
  from work.eur_month group by rate_year;
quit;
data work.euro_countries;
  length iso3 $3 euro_codes $47;
  euro_codes='AUT BEL FIN FRA DEU GRC IRL ITA LUX NLD PRT ESP';
  do euro_i=1 to 12;
    iso3=scan(euro_codes,euro_i,' ');
    output;
  end;
  drop euro_codes euro_i;
run;
proc sql;
  create table work.rate_grid0 as
  select distinct iso3,2001 as rate_year from work.company
  where not missing(iso3)
  union select distinct iso3,2002 from work.company where not missing(iso3)
  union select distinct iso3,2003 from work.company where not missing(iso3)
  union select distinct iso3,2004 from work.company where not missing(iso3)
  union select distinct iso3,2005 from work.company where not missing(iso3)
  union select distinct iso3,2006 from work.company where not missing(iso3)
  union select distinct iso3,2007 from work.company where not missing(iso3);
  create table work.rate_grid1 as
  select g.iso3,g.rate_year,not missing(e.iso3) as euro_area,
         i.med_rate as imf_rate,i.n_months as imf_n,i.rate_source,
         a.med_rate as imf_alt_rate,a.n_months as imf_alt_n,a.rate_source as imf_alt_source,
         u.med_rate as eur_rate,u.n_months as eur_n
  from work.rate_grid0 as g left join work.euro_countries as e on g.iso3=e.iso3
  left join work.imf_year as i on g.iso3=i.country and g.rate_year=i.rate_year
  left join work.imf_alt as a on g.iso3=a.country and g.rate_year=a.rate_year
  left join work.eur_year as u on g.rate_year=u.rate_year;
quit;
data work.rate_grid;
  set work.rate_grid1;
  length rate_source_used rate_source_alt $48;
  if euro_area=1 then do;
    if rate_year>=2001 and eur_n=12 then do; rf=eur_rate/100; rate_source_used='EURIBOR 3m'; end;
  end;
  else if imf_n=12 then do; rf=imf_rate/100; rate_source_used=rate_source; end;
  if euro_area=1 and eur_n=12 then do; rf_alt=rf; rate_source_alt='EURIBOR 3m'; end;
  else if imf_n=12 then do; rf_alt=imf_rate/100; rate_source_alt=rate_source; end;
  else if imf_alt_n=12 then do; rf_alt=imf_alt_rate/100; rate_source_alt=imf_alt_source; end;
  label rf='Annual median local nominal short rate';
run;

proc sql;
  create table work.firmyears0 as
  select a.code,a.year_,a.seq,a.fye,a.fyear,a.stdcode,a.ifrs,a.ifrs_narrow,a.usgaap_code,
         a.assets,a.liabilities,a.equity,a.equity_usd,a.assets_usd,a.payout,a.roe,a.doccur,
         a.sedol,a.ibticker,a.ITEM7210,s.stockdate,s.shares_ws,s.bveps,
         c.ctry,c.iso3,c.sic,c.sic2,c.industry,c.ITEM6027,c.Year_ as company_year,
         h.exchange_vector_present,h.index_vector_present,h.us_market_flag
  from work.funda as a left join work.company as c on a.code=c.code
  left join work.stock_header as h on a.code=h.code
  left join work.stock as s on a.code=s.code and a.year_=s.year_ and a.seq=s.seq and upcase(s.freq)='A';
  create table work.firmyears1 as
  select a.*,d.announce_date,d.adopt_date
  from work.firmyears0 as a left join work.mandate as d on a.iso3=d.iso3;
quit;
data work.firmyears2;
  set work.firmyears1;
  treat=not missing(adopt_date);
  benchmark=(iso3 in ('ARG','BMU','BRA','CAN','CHL','CHN','COL','EGY','IND','IDN','ISR','JPN','MYS','MEX','MAR','NZL','PAK','PER','RUS','LKA','TWN','THA','TUR','USA','KOR'));
  post=(treat and fye>=adopt_date);
run;
proc sql;
  create table work.firstifrs as select code,min(fye) as first_ifrs format=date9.
  from work.firmyears2 where ifrs=1 group by code;
  create table work.firstifrs_n as select code,min(fye) as first_ifrs_n format=date9.
  from work.firmyears2 where ifrs_narrow=1 group by code;
quit;
proc sql;
  create table work.firmyears3 as
  select a.*,b.first_ifrs,c.first_ifrs_n
  from work.firmyears2 as a left join work.firstifrs as b on a.code=b.code
  left join work.firstifrs_n as c on a.code=c.code;
quit;
data work.firmyears4;
  set work.firmyears3;
  if missing(us_market_flag) or missing(iso3) then uslisting=.;
  else if iso3='USA' then uslisting=0;
  else uslisting=(us_market_flag=1);
  major_index=(index_vector_present=1);
  if treat then do;
    earlyv=(ifrs=1 and first_ifrs<announce_date and fye<adopt_date);
    latev=(ifrs=1 and first_ifrs>=announce_date and first_ifrs<adopt_date and fye<adopt_date);
    earlypost=(ifrs=1 and first_ifrs<announce_date and fye>=adopt_date);
    latepost=(ifrs=1 and first_ifrs>=announce_date and first_ifrs<adopt_date and fye>=adopt_date);
    if earlypost=1 then earlyv=1;
    if latepost=1 then latev=1;
    firstmand=(ifrs=1 and first_ifrs>=adopt_date and fye>=adopt_date);
    earlyv_n=(ifrs_narrow=1 and first_ifrs_n<announce_date and fye<adopt_date);
    latev_n=(ifrs_narrow=1 and first_ifrs_n>=announce_date and first_ifrs_n<adopt_date and fye<adopt_date);
    earlypost_n=(ifrs_narrow=1 and first_ifrs_n<announce_date and fye>=adopt_date);
    latepost_n=(ifrs_narrow=1 and first_ifrs_n>=announce_date and first_ifrs_n<adopt_date and fye>=adopt_date);
    if earlypost_n=1 then earlyv_n=1;
    if latepost_n=1 then latev_n=1;
    firstmand_n=(ifrs_narrow=1 and first_ifrs_n>=adopt_date and fye>=adopt_date);
  end;
  else do;
    earlyv=0; latev=0; earlypost=0; latepost=0; firstmand=0;
    earlyv_n=0; latev_n=0; earlypost_n=0; latepost_n=0; firstmand_n=0;
  end;
  if missing(stdcode) or missing(iso3) then usgaap=.;
  else if iso3='USA' then usgaap=0;
  else usgaap=(usgaap_code=1);
run;
proc sql;
  create table work.benchmarkfirms as
  select distinct code,iso3 from work.firmyears4
  where fyear>=2001 and fyear<=2010 and benchmark=1 and missing(first_ifrs);
quit;
proc sort data=work.benchmarkfirms; by iso3 code; run;
data work.benchmarkrand;
  if _n_=1 then call streaminit(2050886799);
  set work.benchmarkfirms;
  drawa=rand('uniform'); drawb=rand('uniform');
run;
proc sort data=work.benchmarkrand; by iso3 drawa; run;
data work.bench_a;
  set work.benchmarkrand; by iso3;
  if first.iso3 then ranka=0; ranka+1;
  if ranka<=150; keep code iso3;
run;
proc sort data=work.benchmarkrand; by iso3 drawb; run;
data work.bench_b;
  set work.benchmarkrand; by iso3;
  if first.iso3 then rankb=0; rankb+1;
  if rankb<=150; keep code iso3;
run;
proc sql;
  create table work.firmyears as
  select a.*,(a.treat=1 or not missing(b.code)) as sample_a,
             (a.treat=1 or not missing(c.code)) as sample_b
  from work.firmyears4 as a left join work.bench_a as b on a.code=b.code
  left join work.bench_b as c on a.code=c.code;
quit;

/* Dated top-ranked price links; competing primary candidates remain unmatched. */
data work.link0;
  set lk.ds2ws_linktable(keep=code coderank InfoCode inforank startdate enddate PrimISO ExchIntCode);
  where coderank=1 and inforank=1 and not missing(code) and not missing(InfoCode);
  if missing(startdate) then startdate='01jan1900'd;
  if missing(enddate) then enddate='31dec2100'd;
run;
proc sql;
  create table work.fy_link0 as
  select f.code,f.fye,f.iso3,l.InfoCode,l.startdate,l.enddate
  from work.firmyears as f inner join work.link0 as l on f.code=l.code
  where f.fyear>=2000 and f.fyear<=2010 and l.enddate>=intnx('month',f.fye,-5,'b')
    and l.startdate<=intnx('month',f.fye,7,'e');
  create table work.fy_link_n as
  select code,fye,count(distinct InfoCode) as n_info from work.fy_link0 group by code,fye;
  create table work.fy_link as
  select a.* from work.fy_link0 as a inner join work.fy_link_n as n
  on a.code=n.code and a.fye=n.fye where n.n_info=1;
quit;

/* The 1999-2012 date envelope includes the required windows and the original source buffer. */
data work.dsdaily;
  set ds.wrds_ds2dsf(keep=InfoCode MarketDate Region ExchIntCode IsPrimQt Volume close_usd mktcap_usd ret bid ask currency adjclose CumAdjFactor AdjType numshrs);
  where MarketDate>='01jan1999'd and MarketDate<='31dec2012'd and IsPrimQt=1;
  if missing(InfoCode) or missing(MarketDate) then delete;
  dollar_volume=Volume*close_usd;
  if ret>-1 then loggross=log(1+ret); else loggross=.;
  month_end=intnx('month',MarketDate,0,'e');
  format MarketDate month_end date9.;
  drop IsPrimQt;
  keep InfoCode MarketDate Region ExchIntCode Volume close_usd mktcap_usd ret bid ask currency adjclose CumAdjFactor AdjType numshrs dollar_volume loggross month_end;
run;
proc summary data=work.dsdaily nway;
  class Region MarketDate; var ret;
  output out=work.market_daily(drop=_type_ _freq_) mean=rm;
run;
data work.market_daily;
  set work.market_daily;
  abs_rm=abs(rm);
run;
proc univariate data=work.market_daily noprint;
  where not missing(abs_rm);
  var abs_rm;
  output out=work.market_all_quant pctlpts=99 pctlpre=absrm_ pctlname=p99;
run;
proc univariate data=work.market_daily noprint;
  where MarketDate between '01jul2000'd and '31jul2011'd and not missing(abs_rm);
  var abs_rm;
  output out=work.market_model_quant pctlpts=99 pctlpre=absrm_ pctlname=p99;
run;
proc sql;
  create table work.market_all_count as
  select count(*) as n_market,sum(abs_rm>1) as n_abs_rm_gt1,max(abs_rm) as max_abs_rm
  from work.market_daily where not missing(abs_rm);
  create table work.market_model_count as
  select count(*) as n_market,sum(abs_rm>1) as n_abs_rm_gt1,max(abs_rm) as max_abs_rm
  from work.market_daily where MarketDate between '01jul2000'd and '31jul2011'd and not missing(abs_rm);
  create table work.market_all_report as
  select 'source_1999_2012' as scope length=20,
         c.n_market,q.absrm_p99 as p99_abs_rm,c.max_abs_rm,c.n_abs_rm_gt1,
         case when c.n_market>0 then 100*c.n_abs_rm_gt1/c.n_market else . end as pct_abs_rm_gt1
  from work.market_all_count as c,work.market_all_quant as q;
  create table work.market_model_report as
  select 'model_envelope' as scope length=20,
         c.n_market,q.absrm_p99 as p99_abs_rm,c.max_abs_rm,c.n_abs_rm_gt1,
         case when c.n_market>0 then 100*c.n_abs_rm_gt1/c.n_market else . end as pct_abs_rm_gt1
  from work.market_model_count as c,work.market_model_quant as q;
quit;
data out.market_return_diagnostics;
  set work.market_all_report work.market_model_report;
  length market_filter $48;
  market_filter='Primary Datastream returns; nonmissing; equal weight by Region-day';
run;
proc sql;
  create table work.panel_daily0 as
  select f.code,f.fye,f.InfoCode,
         d.MarketDate,d.Region,d.ExchIntCode,d.Volume,d.close_usd,d.adjclose,
         d.CumAdjFactor,d.AdjType,d.numshrs,d.mktcap_usd,d.ret,d.bid,d.ask,d.currency,d.dollar_volume,d.loggross,d.month_end,m.rm
  from work.fy_link as f inner join work.dsdaily as d on f.InfoCode=d.InfoCode
  left join work.market_daily as m on d.Region=m.Region and d.MarketDate=m.MarketDate
  where d.MarketDate between intnx('month',f.fye,-5,'b') and intnx('month',f.fye,7,'e')
    and d.MarketDate between f.startdate and f.enddate;
quit;
proc sort data=work.panel_daily0 out=work.panel_daily nodupkey;
  by code fye InfoCode MarketDate;
run;

/* New Markets: positive dated trades/constituents only; unknown venue status stays missing. */
proc sql;
  create table work.newmkt_trade as
  select code,fye,iso3,
    max(case when (iso3='SGP' and Region='SG' and ExchIntCode=187) or
                  (iso3='MYS' and Region='MY' and ExchIntCode=91) or
                  (iso3='SWE' and Region='SE' and ExchIntCode=129) then 1 else 0 end) as nm_pos,
    max(case when (iso3='SGP' and Region='SG' and ExchIntCode in (181,187)) or
                  (iso3='MYS' and Region='MY' and ExchIntCode in (90,91,93)) or
                  (iso3='SWE' and Region='SE' and ExchIntCode in (129,188)) then 1 else 0 end) as nm_known
  from (select f.code,f.fye,f.iso3,d.Region,d.ExchIntCode,d.Volume,d.MarketDate
        from work.fy_link as f inner join work.dsdaily as d on f.InfoCode=d.InfoCode
        where d.Volume>0 and d.MarketDate<=f.fye
          and d.MarketDate>=intnx('month',f.fye,-12,'same')
          and d.MarketDate between f.startdate and f.enddate) as x
  group by code,fye,iso3;
quit;
data work.growth_const;
  set dc.wrds_ds_indexconstmerged_mth(keep=indexlistintcode date_ infocode);
  where indexlistintcode in (4226,6186) and not missing(date_) and not missing(infocode);
  length growthiso $3;
  if indexlistintcode=4226 then growthiso='NZL'; else if indexlistintcode=6186 then growthiso='JPN';
run;
proc sql;
  create table work.newmkt_const as
  select f.code,f.fye,f.iso3,max(1) as nm_pos
  from work.fy_link as f inner join work.growth_const as c on f.InfoCode=c.infocode and f.iso3=c.growthiso
  where c.date_<=f.fye and c.date_>=intnx('month',f.fye,-12,'same')
  group by f.code,f.fye,f.iso3;
  create table work.newmkt as
  select f.code,f.fye,
    case when f.iso3 in ('BRA','ITA','JPN','IRL','THA','MYS','DEU','SWE','ESP','NZL','SGP') then
      case when coalesce(c.nm_pos,t.nm_pos,0)=1 then 1 when t.nm_known=1 then 0 else . end
      else 0 end as newmarket,
    case when coalesce(c.nm_pos,t.nm_pos,0)=1 then 1 else 0 end as newmarket_detect
  from work.firmyears as f left join work.newmkt_trade as t on f.code=t.code and f.fye=t.fye
  left join work.newmkt_const as c on f.code=c.code and f.fye=c.fye;
quit;

proc sql;
  create table work.fy_region0 as
  select code,fye,count(distinct Region) as n_region,max(Region) as Region length=8
  from work.panel_daily where not missing(Region) group by code,fye;
  create table work.fy_region as select * from work.fy_region0 where n_region=1;
  create table work.potential13 as
  select f.code,f.fye,count(*) as n_potential13
  from work.fy_region as f inner join work.market_daily as m on f.Region=m.Region
  where m.MarketDate between intnx('month',f.fye,-5,'b') and intnx('month',f.fye,7,'e')
    and not missing(m.rm) group by f.code,f.fye;
  create table work.potential12 as
  select f.code,f.fye,count(*) as n_potential12
  from work.fy_region as f inner join work.market_daily as m on f.Region=m.Region
  where m.MarketDate between intnx('month',f.fye,-4,'b') and intnx('month',f.fye,7,'e')
    and not missing(m.rm) group by f.code,f.fye;
  create table work.liq13_obs as
  select code,fye,count(ret) as nret13,
    sum(case when ret=0 then 1 else 0 end) as nzero13,
    median(case when ret ne 0 and dollar_volume>0 then abs(ret)*100/(dollar_volume/1000)*1000 else . end) as pi13,
    median(case when bid>0 and ask>=bid and ask+bid>0 then (ask-bid)/((ask+bid)/2) else . end) as spread13,
    sum(case when MarketDate>=intnx('month',fye,-4,'b') and MarketDate<=intnx('month',fye,7,'e') and dollar_volume>0 then dollar_volume else 0 end) as vol12
  from work.panel_daily group by code,fye;
  create table work.liq13 as
  select a.*,p.n_potential13,
    case when p.n_potential13>0 then 100*a.nzero13/p.n_potential13 else . end as zero13
  from work.liq13_obs as a left join work.potential13 as p on a.code=p.code and a.fye=p.fye;
  create table work.liq12_obs as
  select code,fye,count(ret) as nret12,
    sum(case when ret=0 then 1 else 0 end) as nzero12,
    median(case when ret ne 0 and dollar_volume>0 then abs(ret)*100/(dollar_volume/1000)*1000 else . end) as pi12,
    median(case when bid>0 and ask>=bid and ask+bid>0 then (ask-bid)/((ask+bid)/2) else . end) as spread12
  from work.panel_daily where MarketDate>=intnx('month',fye,-4,'b') group by code,fye;
  create table work.liq12 as
  select a.*,p.n_potential12,
    case when p.n_potential12>0 then 100*a.nzero12/p.n_potential12 else . end as zero12
  from work.liq12_obs as a left join work.potential12 as p on a.code=p.code and a.fye=p.fye;
  create table work.lot_n as
  select code,fye,count(ret) as nlot,
    sum(case when ret ne 0 then 1 else 0 end) as nzlot,
    sum(case when ret>0 then 1 else 0 end) as npos,
    sum(case when ret<0 then 1 else 0 end) as nneg
  from work.panel_daily where not missing(ret) and not missing(rm) group by code,fye;
  create table work.lot_n12 as
  select code,fye,count(ret) as nlot12,
    sum(case when ret ne 0 then 1 else 0 end) as nzlot12,
    sum(case when ret>0 then 1 else 0 end) as npos,
    sum(case when ret<0 then 1 else 0 end) as nneg
  from work.panel_daily where MarketDate>=intnx('month',fye,-4,'b') and not missing(ret) and not missing(rm)
  group by code,fye;
  create table work.lotfit13 as
  select d.code,d.fye,'13m' as lot_window length=3,'baseline' as lot_variant length=12,
         100*d.ret as ret,100*d.rm as rm,abs(d.rm) as abs_rm
  from work.panel_daily as d inner join work.lot_n as n
  on d.code=n.code and d.fye=n.fye
  where n.nlot>=24 and n.nzlot>=0.20*n.nlot and n.npos>0 and n.nneg>0
    and not missing(d.ret) and not missing(d.rm);
  create table work.lotfit12 as
  select d.code,d.fye,'12m' as lot_window length=3,'window_12m' as lot_variant length=12,
         100*d.ret as ret,100*d.rm as rm,abs(d.rm) as abs_rm
  from work.panel_daily as d inner join work.lot_n12 as n
  on d.code=n.code and d.fye=n.fye
  where d.MarketDate>=intnx('month',d.fye,-4,'b') and n.nlot12>=24 and n.nzlot12>=0.20*n.nlot12
    and n.npos>0 and n.nneg>0
    and not missing(d.ret) and not missing(d.rm);
quit;

/*
*/
data work.lot_groups0;
  set work.lot_n(in=a) work.lot_n12(in=b);
  length lot_window $3 lot_variant $12;
  if a then do; lot_window='13m'; lot_variant='baseline'; lot_nobs=nlot; lot_nz=nzlot; end;
  else do; lot_window='12m'; lot_variant='window_12m'; lot_nobs=nlot12; lot_nz=nzlot12; end;
  nlot=lot_nobs; nzlot=lot_nz;
  n_pos=npos; n_neg=nneg;
  keep code fye lot_window lot_variant nlot nzlot n_pos n_neg;
run;
proc sort data=work.lot_groups0 nodupkey out=work.lot_groups1; by code fye lot_window lot_variant; run;
data work.lot_groups;
  set work.lot_groups1;
  lot_id=_n_;
run;
proc sql;
  create table work.lotfit13_id as
  select f.*,g.lot_id from work.lotfit13 as f inner join work.lot_groups as g
  on f.code=g.code and f.fye=g.fye and f.lot_window=g.lot_window and f.lot_variant=g.lot_variant;
  create table work.lotfit12_id as
  select f.*,g.lot_id from work.lotfit12 as f inner join work.lot_groups as g
  on f.code=g.code and f.fye=g.fye and f.lot_window=g.lot_window and f.lot_variant=g.lot_variant;
quit;
data work.lotfit; set work.lotfit13_id work.lotfit12_id; run;
proc sort data=work.lotfit; by lot_id code fye lot_window lot_variant; run;
/* Private output-only checkpoint for bounded fit diagnostics. The build always
   recomputes this table from the accepted sources and never reads the copy. */
data fitdiag.lotfit_checkpoint;
  set work.lotfit;
run;
proc sql;
  create table fitdiag.lotfit_checkpoint_meta as
  select count(*) as n_pairs,count(distinct lot_id) as n_groups,
         count(distinct code) as n_firms,min(lot_id) as min_lot_id,max(lot_id) as max_lot_id
  from work.lotfit;
quit;
proc sort data=work.lotfit(keep=lot_window lot_variant abs_rm) out=work.lotfit_abs_sorted;
  by lot_window lot_variant;
run;
proc univariate data=work.lotfit_abs_sorted noprint;
  by lot_window lot_variant;
  var abs_rm;
  output out=work.lot_market_quant pctlpts=99 pctlpre=absrm_ pctlname=p99;
run;
proc sql;
  create table work.lot_market_group as
  select lot_id,lot_window,lot_variant,count(*) as n_pairs,
         sum(abs_rm>1) as n_abs_rm_gt1,max(abs_rm) as group_max_abs_rm
  from work.lotfit group by lot_id,lot_window,lot_variant;
  create table work.lot_market_group_summary as
  select lot_window,lot_variant,count(*) as n_fit_groups,sum(n_pairs) as n_pairs,
         sum(n_abs_rm_gt1) as n_abs_rm_gt1,sum(n_abs_rm_gt1>0) as n_groups_exposed,
         max(group_max_abs_rm) as max_abs_rm
  from work.lot_market_group group by lot_window,lot_variant;
  create table out.lot_market_extremes as
  select g.lot_window as window length=3,g.lot_variant as variant length=12,
         g.n_fit_groups,g.n_pairs,q.absrm_p99 as p99_abs_rm,g.max_abs_rm,
         g.n_abs_rm_gt1,g.n_groups_exposed,
         case when g.n_pairs>0 then 100*g.n_abs_rm_gt1/g.n_pairs else . end as pct_pairs_abs_rm_gt1,
         case when g.n_fit_groups>0 then 100*g.n_groups_exposed/g.n_fit_groups else . end as pct_groups_exposed
  from work.lot_market_group_summary as g left join work.lot_market_quant as q
    on g.lot_window=q.lot_window and g.lot_variant=q.lot_variant;
quit;
ods exclude all;
ods output ConvergenceStatus=work.lot_health ParameterEstimates=work.lot_params
           AdditionalEstimates=work.lot_add Hessian=work.lot_hess CovMatParmEst=work.lot_cov;
proc nlmixed data=work.lotfit maxiter=1000 hess cov;
  by lot_id code fye lot_window lot_variant;
  parms b=0 c1=-0.5459815 c2=0.5459815 q=0.5459815;
  bounds c1<0, c2>0, 2.061153622e-11<=q<=4851651.954;
  lo=c1-b*rm; hi=c2-b*rm;
  if ret<0 then do; z=q*ret+lo; ll=log(q)-0.9189385332046727-0.5*z*z; end;
  else if ret>0 then do; z=q*ret+hi; ll=log(q)-0.9189385332046727-0.5*z*z; end;
  else do;
    if lo+hi>=0 then u=lo; else u=-hi;
    width=c2-c1; v=u+width; mmid=u+0.5*width; mw=mmid*width;
    if width<=0 then ll=-1e100;
    else if width+mw<0.005 then do;
      d2=(mw*mw-width*width)/24;
      d4=(mw**4-6*mw*mw*width*width+3*width**4)/1920;
      ll=log(width)-0.9189385332046727-0.5*mmid*mmid+log(1+d2+d4);
    end;
    else if u<=8 then do;
      mass=cdf('normal',-u)-cdf('normal',-v);
      ll=log(mass);
    end;
    else do;
      hu=u+1/(u+2/(u+3/(u+4/(u+5/(u+6/(u+7/(u+8/(u+9/(u+10/(u+11/(u+12/(u+13/(u+14/(u))))))))))))));
      first=-0.9189385332046727-0.5*u*u-log(hu);
      if mw>36 then ll=first;
      else do;
        hv=v+1/(v+2/(v+3/(v+4/(v+5/(v+6/(v+7/(v+8/(v+9/(v+10/(v+11/(v+12/(v+13/(v+14/(v))))))))))))));
        ll=first+log(1-exp(-mw)*hu/hv);
      end;
    end;
  end;
  model ret ~ general(ll);
  estimate 'lot_cost' (c2-c1)/q/100;
run;
ods exclude none;
proc sort data=work.lot_hess; by lot_id Row; run;
data work.lot_hess_pd;
  set work.lot_hess; by lot_id;
  retain h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  array h[4,4] h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  array l[4,4] _temporary_; array d[4] _temporary_;
  if first.lot_id then do;
    call missing(h11,h12,h13,h14,h21,h22,h23,h24,h31,h32,h33,h34,h41,h42,h43,h44);
    do i=1 to 4; d[i]=.; do j=1 to 4; l[i,j]=0; end; end;
  end;
  select (upcase(strip(Parameter)));
    when ('B') do; h[1,1]=b; h[1,2]=c1; h[1,3]=c2; h[1,4]=q; end;
    when ('C1') do; h[2,1]=b; h[2,2]=c1; h[2,3]=c2; h[2,4]=q; end;
    when ('C2') do; h[3,1]=b; h[3,2]=c1; h[3,3]=c2; h[3,4]=q; end;
    when ('Q') do; h[4,1]=b; h[4,2]=c1; h[4,3]=c2; h[4,4]=q; end;
    otherwise;
  end;
  if last.lot_id then do;
    pd_hessian=.;
    if nmiss(h11,h12,h13,h14,h21,h22,h23,h24,h31,h32,h33,h34,h41,h42,h43,h44)=0 then do;
      pd_hessian=1; scale=max(abs(h11),abs(h22),abs(h33),abs(h44));
      if missing(scale) or scale<=0 then pd_hessian=0;
      else do;
        do i=1 to 4; d[i]=.; do j=1 to 4; l[i,j]=0; end; end;
        do i=1 to 4;
          if pd_hessian=1 then do;
            pivot=h[i,i]/scale;
            do k=1 to i-1; pivot=pivot-l[i,k]*l[i,k]*d[k]; end;
            if missing(pivot) or pivot<=0 then pd_hessian=0;
            else do;
              d[i]=pivot;
              do j=i+1 to 4;
                value=h[j,i]/scale;
                do k=1 to i-1; value=value-l[j,k]*l[i,k]*d[k]; end;
                l[j,i]=value/pivot;
              end;
            end;
          end;
        end;
      end;
    end;
    output;
  end;
  keep lot_id pd_hessian h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  drop i j k pivot scale value;
run;
proc sort data=work.lot_cov; by lot_id Row; run;
data work.lot_covmat;
  set work.lot_cov; by lot_id;
  retain c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  array c[4,4] c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  if first.lot_id then call missing(c11,c12,c13,c14,c21,c22,c23,c24,c31,c32,c33,c34,c41,c42,c43,c44);
  select (upcase(strip(Parameter)));
    when ('B') do; c[1,1]=b; c[1,2]=c1; c[1,3]=c2; c[1,4]=q; end;
    when ('C1') do; c[2,1]=b; c[2,2]=c1; c[2,3]=c2; c[2,4]=q; end;
    when ('C2') do; c[3,1]=b; c[3,2]=c1; c[3,3]=c2; c[3,4]=q; end;
    when ('Q') do; c[4,1]=b; c[4,2]=c1; c[4,3]=c2; c[4,4]=q; end;
    otherwise;
  end;
  if last.lot_id then output;
  keep lot_id c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
run;
proc sql;
  create table work.lot_hc0 as
  select h.lot_id,h.pd_hessian,h.h11,h.h12,h.h13,h.h14,h.h21,h.h22,h.h23,h.h24,
         h.h31,h.h32,h.h33,h.h34,h.h41,h.h42,h.h43,h.h44,
         c.c11,c.c12,c.c13,c.c14,c.c21,c.c22,c.c23,c.c24,
         c.c31,c.c32,c.c33,c.c34,c.c41,c.c42,c.c43,c.c44
  from work.lot_hess_pd as h left join work.lot_covmat as c on h.lot_id=c.lot_id;
quit;
data work.lot_hc;
  set work.lot_hc0;
  array h[4,4] h11 h12 h13 h14 h21 h22 h23 h24 h31 h32 h33 h34 h41 h42 h43 h44;
  array c[4,4] c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  hess_finite=1; cov_finite=1;
  do i=1 to 4; do j=1 to 4;
    if missing(h[i,j]) then hess_finite=0;
    if missing(c[i,j]) then cov_finite=0;
  end; end;
  hcov_resid=.; hcov_trace=.; hess_cov_fullrank=0;
  if hess_finite=1 and cov_finite=1 then do;
    hcov_resid=0; hcov_trace=0;
    do i=1 to 4; do j=1 to 4;
      product=0; absproduct=0;
      do k=1 to 4;
        term=h[i,k]*c[k,j]; product=product+term; absproduct=absproduct+abs(term);
      end;
      if i=j then target=1; else target=0;
      residual=product-target;
      hcov_resid=max(hcov_resid,abs(residual)/max(1,absproduct));
      if i=j then hcov_trace=hcov_trace+product;
    end; end;
    if hcov_resid<=1e-8 and abs(hcov_trace-4)<=1e-6 then hess_cov_fullrank=1;
  end;
  keep lot_id pd_hessian hess_finite cov_finite hcov_resid hcov_trace hess_cov_fullrank;
  drop i j k term product absproduct target residual;
run;
proc sql;
  create table work.lot_gradient as
  select lot_id,
         max(case when upcase(strip(Parameter))='B' then Gradient else . end) as g_b,
         max(case when upcase(strip(Parameter))='C1' then Gradient else . end) as g_c1,
         max(case when upcase(strip(Parameter))='C2' then Gradient else . end) as g_c2,
         max(case when upcase(strip(Parameter))='Q' then Gradient else . end) as g_q,
         sum(case when missing(Gradient) then 1 else 0 end) as n_gradient_missing
  from work.lot_params group by lot_id;
  create table work.lot_score0 as
  select c.*,g.g_b,g.g_c1,g.g_c2,g.g_q,g.n_gradient_missing
  from work.lot_covmat as c left join work.lot_gradient as g on c.lot_id=g.lot_id;
quit;
data work.lot_stationarity;
  set work.lot_score0;
  array g[4] g_b g_c1 g_c2 g_q;
  array c[4,4] c11 c12 c13 c14 c21 c22 c23 c24 c31 c32 c33 c34 c41 c42 c43 c44;
  score_norm=.; stationarity_available=0; stationarity_ok=0;
  if n_gradient_missing=0 and nmiss(g_b,g_c1,g_c2,g_q,
      c11,c12,c13,c14,c21,c22,c23,c24,c31,c32,c33,c34,c41,c42,c43,c44)=0 then do;
    score2=0; score_abs=0;
    do i=1 to 4; do j=1 to 4;
      term=g[i]*c[i,j]*g[j]; score2=score2+term; score_abs=score_abs+abs(term);
    end; end;
    if score2>=-1e-12*max(1,score_abs) then do;
      score_norm=sqrt(max(0,score2)); stationarity_available=1;
      stationarity_ok=(score_norm<=0.01);
    end;
  end;
  keep lot_id g_b g_c1 g_c2 g_q score_norm stationarity_available stationarity_ok n_gradient_missing;
  drop i j term score2 score_abs;
run;
proc sql;
  create table work.lot_est0 as
  select lot_id,code,fye,lot_window,lot_variant,
    max(case when upcase(Parameter)='B' then Estimate else . end) as b,
    max(case when upcase(Parameter)='C1' then Estimate else . end) as c1,
    max(case when upcase(Parameter)='C2' then Estimate else . end) as c2,
    max(case when upcase(Parameter)='Q' then Estimate else . end) as q
  from work.lot_params group by lot_id,code,fye,lot_window,lot_variant;
  create table work.lot_param_diag as
  select lot_id,count(*) as n_parameters,
         sum(case when missing(Estimate) or missing(StandardError) or StandardError<=0 then 1 else 0 end) as n_bad_parameter_se,
         sum(case when missing(Gradient) then 1 else 0 end) as n_gradient_missing,
         sum(case when not missing(Gradient) and abs(Gradient)>1e-3 then 1 else 0 end) as n_gradient_gt_1e3,
         max(abs(Gradient)) as max_abs_gradient
  from work.lot_params group by lot_id;
  create table work.lot_status as
  select lot_id,max(Status) as status from work.lot_health group by lot_id;
quit;
data work.lot_est;
  set work.lot_est0;
  if q>0 then do;
    a1=c1/(100*q); a2=c2/(100*q); beta=b/q; logsd=-log(100*q);
  end;
run;
proc sql;
  create table work.lotdiag0 as
  select g.code,g.fye,g.lot_id,g.lot_window,g.lot_variant,g.nlot,g.nzlot,g.n_pos,g.n_neg,h.status,
         e.a1,e.a2,e.beta,e.logsd,e.b,e.c1,e.c2,e.q,
         a.Estimate as lot_cost,a.StandardError as lot_se,d.n_parameters,d.n_bad_parameter_se,
         d.n_gradient_missing,d.n_gradient_gt_1e3,d.max_abs_gradient,
         x.pd_hessian,x.hess_finite,x.cov_finite,x.hcov_resid,x.hcov_trace,x.hess_cov_fullrank,
         s.g_b,s.g_c1,s.g_c2,s.g_q,s.score_norm,s.stationarity_available,s.stationarity_ok
  from work.lot_groups as g left join work.lot_status as h on g.lot_id=h.lot_id
  left join work.lot_est as e on g.lot_id=e.lot_id
  left join work.lot_add as a on g.lot_id=a.lot_id
  left join work.lot_param_diag as d on g.lot_id=d.lot_id
  left join work.lot_hc as x on g.lot_id=x.lot_id
  left join work.lot_stationarity as s on g.lot_id=s.lot_id;
quit;
data work.lotdiag;
  set work.lotdiag0; lot_converged=(status=0);
  gradient_note=(n_gradient_gt_1e3>0);
  logsd_guard_hit=(not missing(logsd) and abs(logsd)>=19.999);
  lot_sign_estimable=(n_pos>0 and n_neg>0);
  lot_used_rank=(lot_sign_estimable=1 and lot_converged=1 and not missing(lot_cost) and lot_cost>0 and lot_se>0 and
            n_parameters=4 and n_bad_parameter_se=0 and logsd_guard_hit=0 and pd_hessian=1 and
            hess_finite=1 and cov_finite=1 and hess_cov_fullrank=1);
  lot_used=(lot_used_rank=1 and stationarity_available=1 and stationarity_ok=1);
  lot_stationarity_excluded=(lot_used_rank=1 and lot_used=0);
  lot_excluded=(lot_used=0);
run;
data out.lot_diagnostics;
  set work.lotdiag; length window $3 variant $12;
  window=lot_window; variant=lot_variant;
  label score_norm='sqrt(gradient covariance gradient)' stationarity_ok='Score norm <= 0.01'
        lot_used_rank='Prior rank-only eligibility' lot_used='Score-gated primary eligibility';
  keep code fye lot_id window variant nlot nzlot n_pos n_neg status lot_converged lot_sign_estimable
       q b c1 c2 a1 a2 beta logsd lot_cost lot_se
       n_parameters n_bad_parameter_se n_gradient_missing n_gradient_gt_1e3 max_abs_gradient gradient_note
       logsd_guard_hit pd_hessian hess_finite cov_finite hcov_resid hcov_trace
       hess_cov_fullrank score_norm stationarity_available stationarity_ok lot_used_rank
       lot_stationarity_excluded lot_used lot_excluded;
run;
data out.lot_covariance; set work.lot_cov; run;
data fitdiag.lot_parameters;
  set work.lot_params;
  keep lot_id code fye lot_window lot_variant parameter estimate standarderror gradient activebc;
run;
proc sql;
  create table out.lot_attrition as
  select window,variant,count(*) as n_groups,
         sum(lot_sign_estimable) as n_two_sided,
         sum(lot_converged) as n_converged,
         sum(lot_used_rank) as n_rank_used,
         sum(lot_stationarity_excluded) as n_stationarity_excluded,
         sum(case when lot_used_rank=1 and stationarity_available ne 1 then 1 else 0 end) as n_score_unavailable,
         sum(lot_used) as n_used,
         sum(gradient_note) as n_gradient_note,
         sum(case when missing(status) then 1 else 0 end) as n_not_fit,
         sum(case when not missing(status) and status ne 0 then 1 else 0 end) as n_nonconverged
  from out.lot_diagnostics group by window,variant;
quit;
proc print data=out.lot_attrition noobs; run;
proc sql;
  create table work.lotwide as
  select code,fye,
         max(case when lot_window='13m' and lot_used=1 then lot_cost else . end) as lot_cost13,
         max(case when lot_window='13m' then lot_used else . end) as lot_used13,
         max(case when lot_window='13m' and lot_used_rank=1 then lot_cost else . end) as lot_cost13_rank,
         max(case when lot_window='13m' then lot_used_rank else . end) as lot_used13_rank,
         max(case when lot_window='12m' and lot_used=1 then lot_cost else . end) as lot_cost12,
         max(case when lot_window='12m' then lot_used else . end) as lot_used12,
         max(case when lot_window='12m' and lot_used_rank=1 then lot_cost else . end) as lot_cost12_rank,
         max(case when lot_window='12m' then lot_used_rank else . end) as lot_used12_rank,
         max(case when lot_window='13m' then nlot else . end) as nlot13,
         max(case when lot_window='13m' then nzlot else . end) as nzlot13,
         max(case when lot_window='12m' then nlot else . end) as nlot12
  from work.lotdiag group by code,fye;
quit;

proc sql;
  create table work.cap_fye_date as
  select code,fye,max(MarketDate) as capdate format=date9.
  from work.panel_daily where MarketDate<=fye and mktcap_usd>0 group by code,fye;
  create table work.cap_fye as
  select a.code,a.fye,b.mktcap_usd as mve_fye,b.numshrs as ds_numshrs_fye,
         b.CumAdjFactor as cumadj_fye,b.currency as ds_curr_fye,b.MarketDate as capdate_fye
  from work.cap_fye_date as a inner join work.panel_daily as b
  on a.code=b.code and a.fye=b.fye and a.capdate=b.MarketDate;
  create table work.cap_p7_date as
  select code,fye,max(MarketDate) as capdate format=date9.
  from work.panel_daily where MarketDate between intnx('month',fye,7,'b') and intnx('month',fye,7,'e')
    and mktcap_usd>0 and adjclose>0
  group by code,fye;
  create table work.cap_p7 as
  select a.code,a.fye,b.mktcap_usd as mve_p7,b.adjclose as adjprice_p7,b.currency as price_currency,
         b.CumAdjFactor as cumadj_p7,b.numshrs as ds_numshrs_p7,b.MarketDate as p7_date
  from work.cap_p7_date as a inner join work.panel_daily as b
  on a.code=b.code and a.fye=b.fye and a.capdate=b.MarketDate;
quit;
data work.panel_month(keep=code fye month_end MarketDate loggross);
  set work.panel_daily(keep=code fye month_end MarketDate loggross);
  if MarketDate>=intnx('month',fye,-4,'b') and MarketDate<=intnx('month',fye,7,'e');
run;
proc summary data=work.panel_month nway;
  class code fye month_end; var loggross;
  output out=work.monthret(drop=_type_ _freq_) sum=logret;
run;
data work.monthret; set work.monthret; if not missing(logret) then mret=exp(logret)-1; run;
proc summary data=work.monthret nway;
  class code fye; var mret;
  output out=work.retvol(drop=_type_ _freq_) std=retvol;
run;
proc sql;
  create table work.metrics0 as
  select f.code,f.fye,f.fyear,f.iso3,f.ctry,f.sample_a,f.sample_b,f.treat,f.post,f.benchmark,
         f.earlyv,f.latev,f.earlypost,f.latepost,f.firstmand,f.earlyv_n,f.latev_n,f.earlypost_n,f.latepost_n,f.firstmand_n,
         f.ifrs,f.ifrs_narrow,f.usgaap,f.uslisting,f.major_index,f.industry,
         f.assets,f.liabilities,f.equity,f.assets_usd,f.equity_usd,f.roe,f.payout,f.stdcode,
         l.nret13,l.nzero13,l.zero13,l.pi13,l.spread13,l.vol12,q.zero12,q.pi12,q.spread12,
         e.lot_cost13 as lot_cost,e.lot_used13 as lot_used,e.lot_cost13_rank,e.lot_used13_rank as lot_used_rank,
         e.lot_cost12,e.lot_used12,e.lot_cost12_rank,e.lot_used12_rank as lot_used12_rank,
         e.nlot13 as nlot,e.nzlot13 as nzlot,e.nlot12 as nlot12,
         cf.mve_fye,cp.mve_p7,rv.retvol,
         case when cp.mve_p7>0 then l.vol12/cp.mve_p7 else . end as turnover12,
         case when f.assets>0 then f.liabilities/f.assets else . end as leverage,
         case when f.assets_usd>0 then (f.assets_usd-f.equity_usd+cp.mve_p7)/f.assets_usd else . end as q_raw,
         case when f.assets_usd>0 then (f.assets_usd-f.equity_usd+cf.mve_fye)/f.assets_usd else . end as q_fye
  from work.firmyears as f left join work.liq13 as l on f.code=l.code and f.fye=l.fye
  left join work.liq12 as q on f.code=q.code and f.fye=q.fye
  left join work.lotwide as e on f.code=e.code and f.fye=e.fye
  left join work.cap_fye as cf on f.code=cf.code and f.fye=cf.fye
  left join work.cap_p7 as cp on f.code=cp.code and f.fye=cp.fye
  left join work.retvol as rv on f.code=rv.code and f.fye=rv.fye
  where f.fyear>=2000 and f.fyear<=2010;
quit;
proc sort data=work.metrics0; by code fye; run;
data work.metrics1;
  set work.metrics0; by code;
  prevyear=lag(fyear); prev_mve=lag(mve_fye); prev_turn=lag(turnover12); prev_retvol=lag(retvol); prev_assets=lag(assets_usd);
  if first.code or fyear-prevyear ne 1 then call missing(prev_mve,prev_turn,prev_retvol,prev_assets);
  if prev_mve>0 then log_mve_l1=log(prev_mve); else log_mve_l1=.;
  if prev_turn>0 then log_turn_l1=log(prev_turn); else log_turn_l1=.;
  if prev_retvol>0 then log_retvol_l1=log(prev_retvol); else log_retvol_l1=.;
  if assets_usd>0 and prev_assets>0 then asset_growth=(assets_usd-prev_assets)/prev_assets; else asset_growth=.;
run;
proc sql;
  create table work.metrics2 as
  select a.*,b.newmarket,b.newmarket_detect
  from work.metrics1 as a left join work.newmkt as b on a.code=b.code and a.fye=b.fye;
  create table work.indq as
  select fyear,industry,median(q_raw) as industry_q
  from work.metrics2 where not missing(industry) group by fyear,industry;
  create table work.cindq as
  select iso3,fyear,industry,median(q_raw) as country_industry_q
  from work.metrics2 where not missing(industry) and not missing(iso3) group by iso3,fyear,industry;
  create table work.reg0 as
  select a.*,q.industry_q,cq.country_industry_q,year(a.fye)*100+a.industry as indyr,
         case when a.assets_usd>0 then log(a.assets_usd) else . end as log_assets
  from work.metrics2 as a left join work.indq as q on a.fyear=q.fyear and a.industry=q.industry
  left join work.cindq as cq on a.iso3=cq.iso3 and a.fyear=cq.fyear and a.industry=cq.industry
  where a.fyear>=2001 and a.fyear<=2010;
quit;
data work.reg_liq;
  set work.reg0;
  if missing(pi13) or pi13<=0 then log_pi13=.; else log_pi13=100*log(pi13);
  if missing(lot_cost) or lot_cost<=0 or lot_used ne 1 then log_lot13=.; else log_lot13=100*log(lot_cost);
  if missing(lot_cost13_rank) or lot_cost13_rank<=0 or lot_used_rank ne 1 then log_lot13_rank=.; else log_lot13_rank=100*log(lot_cost13_rank);
  if missing(spread13) or spread13<=0 then log_spread13=.; else log_spread13=100*log(spread13);
  if missing(pi12) or pi12<=0 then log_pi12=.; else log_pi12=100*log(pi12);
  if missing(lot_cost12) or lot_cost12<=0 or lot_used12 ne 1 then log_lot12=.; else log_lot12=100*log(lot_cost12);
  if missing(lot_cost12_rank) or lot_cost12_rank<=0 or lot_used12_rank ne 1 then log_lot12_rank=.; else log_lot12_rank=100*log(lot_cost12_rank);
  if missing(spread12) or spread12<=0 then log_spread12=.; else log_spread12=100*log(spread12);
  newmarket_proxy=coalesce(newmarket,newmarket_detect);
  sample_base=(sample_a=1 and not missing(industry) and not missing(newmarket) and not missing(uslisting));
  sample_proxy=(sample_a=1 and not missing(industry) and not missing(newmarket_proxy) and not missing(uslisting));
  sample_draw2=(sample_b=1 and not missing(industry) and not missing(newmarket) and not missing(uslisting));
  sample_narrow=(sample_base=1);
  sample_lot13_rank=(sample_base=1 and not missing(log_lot13_rank));
  sample_lot12_rank=(sample_base=1 and not missing(log_lot12_rank));
  label zero13='Zero returns (percent)' log_pi13='Log price impact' log_lot13='Log total trading costs'
        log_lot13_rank='Log total trading costs rank-only'
        log_spread13='Log bid-ask spread' log_pi12='Log price impact 12-month' log_spread12='Log bid-ask spread 12-month';
  keep code fye fyear iso3 ctry industry indyr stdcode ifrs ifrs_narrow usgaap uslisting major_index benchmark earlyv latev earlypost latepost firstmand post
       earlyv_n latev_n earlypost_n latepost_n firstmand_n
       newmarket newmarket_proxy newmarket_detect sample_a sample_b sample_base sample_proxy sample_draw2
       zero13 log_pi13 log_lot13 log_lot13_rank log_spread13 zero12 log_pi12 log_lot12 log_lot12_rank log_spread12
       log_mve_l1 log_turn_l1 log_retvol_l1 log_assets leverage asset_growth q_raw q_fye industry_q country_industry_q
       nret13 nzero13 nlot nzlot nlot12 lot_used lot_used_rank lot_used12 lot_used12_rank
       sample_lot13_rank sample_lot12_rank mve_fye mve_p7 retvol;
run;

/* Three-year Worldscope payout and ROE histories use unique annual firm-years. */
proc sql;
  create table work.fy_year_count as
  select code,fyear,count(*) as n_fy from work.firmyears group by code,fyear;
  create table work.fy_unique as
  select a.* from work.firmyears as a inner join work.fy_year_count as n
  on a.code=n.code and a.fyear=n.fyear where n.n_fy=1;
  create table work.hist3 as
  select a.code,a.fye,a.fyear,a.iso3,a.industry,a.payout as pay0,b.payout as pay1,c.payout as pay2,
         a.roe as roe0,b.roe as roe1,c.roe as roe2
  from work.fy_unique as a
  left join work.fy_unique as b on a.code=b.code and b.fyear=a.fyear-1
  left join work.fy_unique as c on a.code=c.code and c.fyear=a.fyear-2
  where a.fyear between 2001 and 2010;
quit;
data work.hist3;
  set work.hist3;
  if nmiss(pay0,pay1,pay2)=0 then payout3=mean(pay0,pay1,pay2)/100; else payout3=.;
  if nmiss(roe0,roe1,roe2)=0 then roe3=mean(roe0,roe1,roe2)/100; else roe3=.;
run;
proc sql;
  create table work.pay_med as
  select iso3,fyear,median(payout3) as pay_med,count(payout3) as pay_n
  from work.hist3 where payout3 between 0 and 1 group by iso3,fyear;
  create table work.roe_cell as
  select iso3,industry,fyear,median(roe3) as roe_cell,count(roe3) as roe_n
  from work.hist3 where not missing(industry) group by iso3,industry,fyear;
  create table work.roe_ci as
  select iso3,industry,median(roe3) as roe_ci,count(roe3) as roe_ci_n
  from work.hist3 where not missing(industry) group by iso3,industry;
  create table work.cost_fy0 as
  select h.*,p.pay_med,p.pay_n,c.roe_cell,c.roe_n,i.roe_ci,i.roe_ci_n
  from work.hist3 as h left join work.pay_med as p on h.iso3=p.iso3 and h.fyear=p.fyear
  left join work.roe_cell as c on h.iso3=c.iso3 and h.industry=c.industry and h.fyear=c.fyear
  left join work.roe_ci as i on h.iso3=i.iso3 and h.industry=i.industry;
quit;
data work.cost_fy;
  set work.cost_fy0;
  if payout3>=0 and payout3<=1 then payout_ratio=payout3; else payout_ratio=pay_med;
  if roe_cell<0 then roe_target=roe_ci; else roe_target=roe_cell;
run;

/* I/B/E/S annual EPS consensus and LTG are keyed at normalized month-end. */
data work.ibes0;
  set ib.statsum_epsint(keep=TICKER STATPERS MEASURE FISCALP FPI CURCODE CURR_ACT MEANEST FPEDATS NUMEST
        ACTUAL ACTDATS_ACT ANNDATS_ACT CUSIP);
  where STATPERS between '01jan2000'd and '31dec2012'd and upcase(strip(MEASURE))='EPS';
  ticker=upcase(strip(TICKER)); curcode=upcase(strip(CURCODE)); curr_act=upcase(strip(CURR_ACT));
  cusip_clean=upcase(strip(CUSIP)); statpers_raw=STATPERS;
  statpers=intnx('month',STATPERS,0,'e');
  horizon=intck('month',statpers,FPEDATS);
  format statpers statpers_raw fpedats actdats_act anndats_act date9.;
run;
proc sql;
  create table work.ann0 as
  select ticker,statpers,horizon,count(*) as nrow,count(distinct statpers_raw) as n_statraw,
         count(distinct MEANEST) as n_mean,count(distinct NUMEST) as n_numest,
         count(distinct CURCODE) as n_cur,count(distinct CUSIP) as n_cusip,
         count(distinct FPEDATS) as n_fpedats,count(distinct ACTUAL) as n_actual,
         count(distinct CURR_ACT) as n_curract,count(distinct ACTDATS_ACT) as n_actdate,
         count(distinct ANNDATS_ACT) as n_anndate,
         max(MEANEST) as meanest,max(NUMEST) as numest,max(CURCODE) as curcode,max(CUSIP) as cusip,
         max(FPEDATS) as fpedats format=date9.,max(ACTUAL) as actual,max(CURR_ACT) as curr_act,
         max(ACTDATS_ACT) as actdats_act format=date9.,max(ANNDATS_ACT) as anndats_act format=date9.
  from work.ibes0 where upcase(FISCALP)='ANN' and horizon in (5,17,29,41,53)
  group by ticker,statpers,horizon;
  create table work.ltg0 as
  select ticker,statpers,count(*) as nrow,count(distinct statpers_raw) as n_statraw,
         count(distinct MEANEST) as n_mean,count(distinct NUMEST) as n_numest,
         count(distinct CURCODE) as n_cur,count(distinct CUSIP) as n_cusip,
         max(MEANEST) as meanest,max(NUMEST) as numest,max(CURCODE) as curcode,max(CUSIP) as cusip
  from work.ibes0 where upcase(FISCALP)='LTG' and strip(FPI)='0'
  group by ticker,statpers;
quit;
data work.ann1;
  set work.ann0;
  horizon_id=(horizon-5)/12+1;
  if lengthn(strip(cusip))>=6 then cusip6=substr(strip(cusip),lengthn(strip(cusip))-5,6); else cusip6='';
  ann_valid=(n_statraw=1 and n_mean=1 and n_numest=1 and n_cur=1 and n_cusip=1 and n_fpedats=1 and
             numest>0 and meanest>0 and not missing(curcode) and not missing(cusip6));
  actual_valid=(n_actual=1 and n_curract=1 and n_actdate=1 and n_anndate=1 and not missing(actual) and
                curr_act=curcode and not missing(actdats_act) and not missing(anndats_act));
run;
data work.ltg1;
  set work.ltg0;
  if lengthn(strip(cusip))>=6 then cusip6=substr(strip(cusip),lengthn(strip(cusip))-5,6); else cusip6='';
  ltg_valid=(n_statraw=1 and n_mean=1 and n_numest=1 and n_cur=1 and n_cusip=1 and
             numest>0 and meanest>0 and not missing(curcode) and not missing(cusip6));
  ltg_decimal=meanest/100;
run;
proc sql;
  title 'I/B/E/S summary input integrity by forecast horizon';
  select horizon,count(*) as ticker_months,sum(ann_valid) as positive_unconflicted,
         sum(actual_valid) as same_record_actuals
  from work.ann1 group by horizon order by horizon;
  select count(*) as ltg_ticker_months,sum(ltg_valid) as positive_unconflicted_ltg
  from work.ltg1;
quit;
title;

/* Direct Worldscope ticker mapping; adjusted month +7 close and the formation-time basis screen. */
proc sql;
  create table work.coc_map0 as
  select f.code,f.fye,f.fyear,f.iso3,f.industry,f.sample_a,f.sample_b,f.treat,f.benchmark,
         f.earlyv,f.latev,f.earlypost,f.latepost,f.firstmand,f.usgaap,f.uslisting,f.ifrs,f.ifrs_narrow,
         f.earlyv_n,f.latev_n,f.earlypost_n,f.latepost_n,f.firstmand_n,
         f.assets,f.assets_usd,f.equity,f.equity_usd,f.liabilities,f.payout,f.roe,f.stdcode,
         f.doccur,f.sedol,f.ibticker,f.ITEM7210,f.shares_ws,f.bveps,h.payout_ratio,h.roe_target,
         c.mve_fye,c.ds_numshrs_fye,c.cumadj_fye,c.ds_curr_fye,c.capdate_fye,
         p.mve_p7,p.adjprice_p7,p.price_currency,p.cumadj_p7,p.ds_numshrs_p7,p.p7_date,
         intnx('month',f.fye,7,'e') as statpers format=date9.,
         year(intnx('month',f.fye,7,'e')) as rate_year,
         g.g_primary,g.g_alt,g.primary_source,g.source_alt,g.primary_n,g.alt_n,g.primary_hist_n,g.alt_hist_n,
         r.rf,r.rf_alt,r.rate_source_used,r.rate_source_alt
  from work.firmyears as f
  left join work.cost_fy as h on f.code=h.code and f.fye=h.fye
  left join work.cap_fye as c on f.code=c.code and f.fye=c.fye
  inner join work.cap_p7 as p on f.code=p.code and f.fye=p.fye
  left join work.cpi_expect as g on f.iso3=g.iso3 and year(intnx('month',f.fye,7,'e'))=g.gyear
  left join work.rate_grid as r on f.iso3=r.iso3 and year(intnx('month',f.fye,7,'e'))=r.rate_year
  where f.fyear between 2001 and 2010;
  create table work.coc_map_count1 as
  select code,statpers,count(distinct ibticker) as n_ticker
  from work.coc_map0 group by code,statpers;
  create table work.coc_map_count2 as
  select statpers,ibticker,count(distinct code) as n_code
  from work.coc_map0 where not missing(ibticker) group by statpers,ibticker;
  create table work.coc_map1 as
  select a.*,x.n_ticker,y.n_code
  from work.coc_map0 as a left join work.coc_map_count1 as x on a.code=x.code and a.statpers=x.statpers
  left join work.coc_map_count2 as y on a.statpers=y.statpers and a.ibticker=y.ibticker;
quit;
data work.coc_map;
  set work.coc_map1;
  if lengthn(strip(sedol))>=6 then sedol6=substrn(upcase(strip(sedol)),1,6); else sedol6='';
  currency_ok=(not missing(doccur) and upcase(strip(doccur))=upcase(strip(price_currency)));
  identity_map_ok=(n_ticker=1 and n_code=1 and not missing(ibticker) and lengthn(sedol6)=6);
  basis_ok=0; cap_basis_diff=.; share_basis_diff=.; book_basis_diff=.;
  if ITEM7210>0 and mve_fye>0 and cumadj_fye>0 and ds_numshrs_fye>0 and shares_ws>0 and
     bveps>0 and equity>0 and not missing(doccur) and doccur=ds_curr_fye then do;
    cap_basis_diff=abs(mve_fye/ITEM7210-1);
    share_basis_diff=abs((ds_numshrs_fye/shares_ws)/cumadj_fye-1);
    book_basis_diff=abs((bveps*shares_ws)/equity-1);
    if cap_basis_diff<=0.05 and share_basis_diff<=0.02 and book_basis_diff<=0.02 then basis_ok=1;
  end;
run;

/* Bias uses last year's +7 one-year EPS consensus and its same-target actual, observed by this +7 date. */
proc sql;
  create table work.fy_ticker_cnt as
  select intnx('month',fye,7,'e') as statpers format=date9.,ibticker,count(distinct code) as n_code
  from work.fy_unique where not missing(ibticker)
  group by calculated statpers,ibticker;
  create table work.bias_map as
  select a.code,a.fye,a.fyear,a.ibticker,a.sedol,a.doccur,a.assets,a.shares_ws as current_shares,
         a.identity_map_ok,z.n_code as n_prior_ticker,
         p.ibticker as prior_ticker,p.sedol as prior_sedol,p.doccur as prior_doccur,
         p.assets as prior_assets,p.shares_ws as prior_shares,
         intnx('month',p.fye,7,'e') as prior_statpers format=date9.,
         intnx('month',a.fye,7,'e') as actual_deadline format=date9.
  from work.coc_map as a inner join work.fy_unique as p
    on a.code=p.code and p.fyear=a.fyear-1 and intnx('month',p.fye,12,'same')=a.fye
  left join work.fy_ticker_cnt as z on z.statpers=intnx('month',p.fye,7,'e') and z.ibticker=p.ibticker
  where a.identity_map_ok=1 and z.n_code=1;
  create table work.bias_link0 as
  select b.code,b.fye,b.fyear,b.prior_statpers,b.actual_deadline,b.prior_assets,b.prior_shares,b.current_shares,
         x.meanest,x.actual,x.curcode,x.curr_act,x.actdats_act,x.anndats_act,x.fpedats,x.cusip6,
         b.prior_sedol,b.prior_doccur
  from work.bias_map as b inner join work.ann1 as x
    on b.prior_ticker=x.ticker and b.prior_statpers=x.statpers and x.horizon=5
  where year(x.fpedats)=year(b.fye) and month(x.fpedats)=month(b.fye)
    and x.ann_valid=1 and x.actual_valid=1
    and b.ibticker=b.prior_ticker and b.sedol=b.prior_sedol and b.doccur=b.prior_doccur;
quit;
data work.bias_link;
  set work.bias_link0;
  if lengthn(strip(prior_sedol))>=6 then sedol6=substrn(upcase(strip(prior_sedol)),1,6); else sedol6='';
  dates_ok=(actdats_act>prior_statpers and actdats_act<=actual_deadline and
            anndats_act>prior_statpers and anndats_act<=actual_deadline);
  currency_ok=(curcode=prior_doccur and curr_act=prior_doccur);
  if dates_ok=1 and currency_ok=1 and sedol6=cusip6 and prior_shares>0 and prior_assets>0 then do;
    forecast_bias_lagshares=(meanest-actual)*prior_shares/prior_assets;
    forecast_bias_currshares=(meanest-actual)*current_shares/prior_assets;
  end;
run;
proc sql;
  create table work.bias as
  select code,fye,max(forecast_bias_lagshares) as forecast_bias,
         max(forecast_bias_currshares) as forecast_bias_currshares,count(forecast_bias_lagshares) as bias_n
  from work.bias_link group by code,fye;
quit;

proc sql;
  create table work.ann_wide as
  select ticker,statpers,max(curcode) as curcode length=3,max(cusip6) as cusip6 length=6,
         count(distinct curcode) as n_cur,count(distinct cusip6) as n_cusip,
         max(case when horizon_id=1 then meanest else . end) as eps1,
         max(case when horizon_id=2 then meanest else . end) as eps2,
         max(case when horizon_id=3 then meanest else . end) as eps3,
         max(case when horizon_id=4 then meanest else . end) as eps4,
         max(case when horizon_id=5 then meanest else . end) as eps5,
         sum(horizon_id=1) as n_eps1,sum(horizon_id=2) as n_eps2,sum(horizon_id=3) as n_eps3,
         sum(horizon_id=4) as n_eps4,sum(horizon_id=5) as n_eps5
  from work.ann1 where ann_valid=1 group by ticker,statpers;
  create table work.ltg_wide as
  select ticker,statpers,max(curcode) as curcode length=3,max(cusip6) as cusip6 length=6,
         count(distinct curcode) as n_cur,count(distinct cusip6) as n_cusip,max(ltg_decimal) as ltg_input
  from work.ltg1 where ltg_valid=1 group by ticker,statpers;
  create table work.coc_panel0 as
  select c.*,a.eps1,a.eps2,a.eps3,a.eps4,a.eps5,a.n_eps1,a.n_eps2,a.n_eps3,a.n_eps4,a.n_eps5,
         l.ltg_input,b.forecast_bias,b.forecast_bias_currshares,b.bias_n,
         a.curcode as ann_currency,a.cusip6 as ann_cusip6,
         l.curcode as ltg_currency,l.cusip6 as ltg_cusip6
  from work.coc_map as c
  left join work.ann_wide as a on c.ibticker=a.ticker and c.statpers=a.statpers
       and a.n_cur=1 and a.n_cusip=1 and a.curcode=c.doccur and a.cusip6=c.sedol6
  left join work.ltg_wide as l on c.ibticker=l.ticker and c.statpers=l.statpers
       and l.n_cur=1 and l.n_cusip=1 and l.curcode=c.doccur and l.cusip6=c.sedol6
  left join work.bias as b on c.code=b.code and c.fye=b.fye;
quit;
data work.coc_inputs;
  set work.coc_panel0;
  length cpi_source $3;
  if primary_source='WBG' then cpi_source='WBG'; else cpi_source='BIS';
  p7=adjprice_p7; bv0=bveps; payout=payout_ratio; growth=g_primary;
  eps1_use=eps1; eps2_use=eps2;
  if ltg_input>0 then growth_forecast=ltg_input;
  else if eps2>0 and eps3>0 then growth_forecast=eps3/eps2-1;
  if eps1>0 and eps2>0 and (eps3>0 or growth_forecast>0) then do;
    if eps3>0 then eps3_use=eps3; else eps3_use=eps2*(1+growth_forecast);
    if eps4>0 then eps4_use=eps4; else eps4_use=eps3_use*(1+growth_forecast);
    if eps5>0 then eps5_use=eps5; else eps5_use=eps4_use*(1+growth_forecast);
  end;
  else call missing(eps3_use,eps4_use,eps5_use);
  forecast_base=(identity_map_ok=1 and currency_ok=1 and eps1_use>0 and eps2_use>0 and
                 eps3_use>0 and eps4_use>0 and eps5_use>0 and growth_forecast>0 and
                 payout>=0 and payout<=1 and bv0>0 and p7>0);
  roe3f=.;
  bv2=bv0+eps1_use*(1-payout)+eps2_use*(1-payout);
  if bv2>0 and eps3_use>0 then roe3f=eps3_use/bv2;
  if forecast_base and roe_target>0 and roe3f>0 then gls_ok=1; else gls_ok=0;
run;

data work.coc_variants;
  set work.coc_inputs;
  variant=1; growth=g_primary; output;
  if g_alt>0 then do; variant=2; growth=g_alt; output; end;
run;

/* Bisection solves the four published per-share valuation equations, shifting month +7 price back 7/12 year. */
data work.icc_rootvariants;
  set work.coc_variants;
  array fc[5] eps1_use eps2_use eps3_use eps4_use eps5_use;
  array ic[4] icc_ct icc_gls icc_oj icc_peg;
  array err[4] err_ct err_gls err_oj err_peg;
  do method=1 to 4; ic[method]=.; err[method]=.; end;
  if forecast_base and growth>0 then do method=1 to 4;
    if method=2 and gls_ok ne 1 then do; ic[method]=.; err[method]=.; end;
    else do;
    if method in (1,3) then rlo=max(1e-8,growth+1e-8); else rlo=1e-8;
    rhi=max(0.25,2*rlo); call missing(flo,fhi);
    do bound=1 to 2;
      if bound=1 then r=rlo; else r=rhi;
      pv=.;
      if method=1 then do;
        bv=bv0; pv=bv0;
        do tau=1 to 5;
          eps=fc[tau]; ri=eps-r*bv; div=payout*eps;
          pv=pv+ri/(1+r)**tau; bv=bv+eps-div;
        end;
        terminal=ri*(1+growth)/((r-growth)*(1+r)**5); pv=pv+terminal;
      end;
      else if method=2 then do;
        bv=bv0; pv=bv0;
        do tau=1 to 12;
          if tau<=3 then eps=fc[tau];
          else do;
            roe_now=roe3f+(roe_target-roe3f)*(tau-3)/9;
            eps=roe_now*bv;
          end;
          ri=eps-r*bv; div=payout*eps;
          pv=pv+ri/(1+r)**tau; bv=bv+eps-div;
        end;
        pv=pv+ri/(r*(1+r)**12);
      end;
      else if method=3 then do;
        d1=payout*eps1_use;
        gst=0.5*((eps2_use/eps1_use-1)+growth_forecast);
        if r>growth then pv=(eps1_use/r)*((gst+r*d1/eps1_use-growth)/(r-growth));
      end;
      else if method=4 then pv=(eps2_use+r*payout*eps1_use-eps1_use)/(r*r);
      if not missing(pv) then fx=pv*(1+r)**(7/12)-p7; else fx=.;
      if bound=1 then flo=fx; else fhi=fx;
    end;
    /* Expand the positive upper bracket adaptively through a large numerical guard. */
    if not missing(flo) and flo>0 then do expand=1 to 20 while(not missing(fhi) and fhi>0 and rhi<1e6);
      rhi=min(1e6,2*rhi); r=rhi; pv=.;
      if method=1 then do;
        bv=bv0; pv=bv0;
        do tau=1 to 5;
          eps=fc[tau]; ri=eps-r*bv; div=payout*eps;
          pv=pv+ri/(1+r)**tau; bv=bv+eps-div;
        end;
        terminal=ri*(1+growth)/((r-growth)*(1+r)**5); pv=pv+terminal;
      end;
      else if method=2 then do;
        bv=bv0; pv=bv0;
        do tau=1 to 12;
          if tau<=3 then eps=fc[tau];
          else do;
            roe_now=roe3f+(roe_target-roe3f)*(tau-3)/9;
            eps=roe_now*bv;
          end;
          ri=eps-r*bv; div=payout*eps;
          pv=pv+ri/(1+r)**tau; bv=bv+eps-div;
        end;
        pv=pv+ri/(r*(1+r)**12);
      end;
      else if method=3 then do;
        d1=payout*eps1_use;
        gst=0.5*((eps2_use/eps1_use-1)+growth_forecast);
        if r>growth then pv=(eps1_use/r)*((gst+r*d1/eps1_use-growth)/(r-growth));
      end;
      else if method=4 then pv=(eps2_use+r*payout*eps1_use-eps1_use)/(r*r);
      if not missing(pv) then fx=pv*(1+r)**(7/12)-p7; else fx=.;
      fhi=fx;
    end;
    if not missing(flo) and not missing(fhi) and flo>=0 and fhi<=0 then do;
      do iter=1 to 80;
        r=(rlo+rhi)/2; pv=.;
        if method=1 then do;
          bv=bv0; pv=bv0;
          do tau=1 to 5;
            eps=fc[tau]; ri=eps-r*bv; div=payout*eps;
            pv=pv+ri/(1+r)**tau; bv=bv+eps-div;
          end;
          terminal=ri*(1+growth)/((r-growth)*(1+r)**5); pv=pv+terminal;
        end;
        else if method=2 then do;
          bv=bv0; pv=bv0;
          do tau=1 to 12;
            if tau<=3 then eps=fc[tau];
            else do;
              roe_now=roe3f+(roe_target-roe3f)*(tau-3)/9;
              eps=roe_now*bv;
            end;
            ri=eps-r*bv; div=payout*eps;
            pv=pv+ri/(1+r)**tau; bv=bv+eps-div;
          end;
          pv=pv+ri/(r*(1+r)**12);
        end;
        else if method=3 then do;
          d1=payout*eps1_use;
          gst=0.5*((eps2_use/eps1_use-1)+growth_forecast);
          if r>growth then pv=(eps1_use/r)*((gst+r*d1/eps1_use-growth)/(r-growth));
        end;
        else if method=4 then pv=(eps2_use+r*payout*eps1_use-eps1_use)/(r*r);
        if not missing(pv) then fx=pv*(1+r)**(7/12)-p7; else fx=.;
        if missing(fx) then leave;
        if fx>0 then rlo=r; else rhi=r;
        if abs(fx)<=0.001 then leave;
      end;
      if not missing(fx) and abs(fx)<=0.001 and r>0 then do; ic[method]=r; err[method]=abs(fx); end;
    end;
    end;
  end;
  coc_fit_n=4-nmiss(icc_ct,icc_gls,icc_oj,icc_peg);
  if coc_fit_n=4 and min(icc_ct,icc_gls,icc_oj,icc_peg)>0 then icc_all=mean(icc_ct,icc_gls,icc_oj,icc_peg); else icc_all=.;
  keep code fye fyear iso3 statpers p7_date p7 price_currency variant basis_ok cap_basis_diff share_basis_diff book_basis_diff
       identity_map_ok currency_ok eps1 eps2 eps3 eps4 eps5 ltg_input growth growth_forecast payout_ratio roe_target
       rf rf_alt rate_source_used rate_source_alt primary_source source_alt primary_n alt_n primary_hist_n alt_hist_n
       forecast_bias forecast_bias_currshares bias_n icc_ct icc_gls icc_oj icc_peg err_ct err_gls err_oj err_peg
       coc_fit_n icc_all;
run;
proc sql;
  create table work.icc_root_wide as
  select code,fye,
    max(case when variant=1 then icc_ct else . end) as icc_ct,
    max(case when variant=1 then icc_gls else . end) as icc_gls,
    max(case when variant=1 then icc_oj else . end) as icc_oj,
    max(case when variant=1 then icc_peg else . end) as icc_peg,
    max(case when variant=1 then coc_fit_n else . end) as coc_fit_n,
    max(case when variant=1 then icc_all else . end) as icc_all,
    max(case when variant=2 then icc_ct else . end) as icc_ct_alt,
    max(case when variant=2 then icc_gls else . end) as icc_gls_alt,
    max(case when variant=2 then icc_oj else . end) as icc_oj_alt,
    max(case when variant=2 then icc_peg else . end) as icc_peg_alt,
    max(case when variant=2 then coc_fit_n else . end) as coc_fit_n_alt,
    max(case when variant=2 then icc_all else . end) as icc_all_alt
  from work.icc_rootvariants group by code,fye;
  create table work.icc_roots0 as
  select c.*,w.icc_ct,w.icc_gls,w.icc_oj,w.icc_peg,w.coc_fit_n,w.icc_all,
         w.icc_ct_alt,w.icc_gls_alt,w.icc_oj_alt,w.icc_peg_alt,w.coc_fit_n_alt,w.icc_all_alt
  from work.coc_inputs as c left join work.icc_root_wide as w on c.code=w.code and c.fye=w.fye;
quit;
data work.icc_roots;
  set work.icc_roots0;
  if basis_ok=1 then do; icc_strict=icc_all; icc_strict_alt=icc_all_alt; end;
  else do; icc_strict=.; icc_strict_alt=.; end;
run;
data out.icc_diagnostics;
  set work.icc_roots;
  keep code fye fyear identity_map_ok currency_ok basis_ok cap_basis_diff share_basis_diff book_basis_diff
       primary_source source_alt primary_n alt_n primary_hist_n alt_hist_n rate_source_used rate_source_alt
       p7 bv0 eps1 eps2 eps3 eps4 eps5 eps1_use eps2_use eps3_use eps4_use eps5_use ltg_input growth g_alt growth_forecast payout_ratio roe_target gls_ok
       icc_ct icc_gls icc_oj icc_peg icc_ct_alt icc_gls_alt icc_oj_alt icc_peg_alt
       coc_fit_n coc_fit_n_alt icc_all icc_all_alt icc_strict icc_strict_alt;
run;
proc sql;
  title 'ICC aggregate eligibility and basis checks';
  select fyear,count(*) as p7_quotes,sum(identity_map_ok) as direct_ticker_identity,
         sum(currency_ok) as matched_price_currency,sum(basis_ok) as high_confidence_basis,
         sum(coc_fit_n=4) as four_positive_model_roots,sum(not missing(icc_strict)) as strict_cost,
         sum(not missing(forecast_bias)) as realized_bias
  from work.icc_roots group by fyear order by fyear;
quit;
title;

/* Reassemble the handoff, trim continuous variables at pooled P1/P99, then form benchmarks. */
proc sql;
  create table work.reg_join0 as
  select a.*,c.icc_all,c.icc_strict,c.icc_all_alt,c.icc_strict_alt,
         c.icc_ct,c.icc_gls,c.icc_oj,c.icc_peg,c.icc_ct_alt,c.icc_gls_alt,c.icc_oj_alt,c.icc_peg_alt,
         c.coc_fit_n,c.coc_fit_n_alt,
         c.basis_ok,c.cap_basis_diff,c.share_basis_diff,c.book_basis_diff,c.rf,c.rf_alt,
         c.rate_source_used,c.rate_source_alt,c.growth,c.g_alt,c.growth_forecast,c.payout_ratio,c.roe_target,
         c.forecast_bias,c.forecast_bias_currshares,c.bias_n,c.primary_source,c.source_alt,c.primary_n,c.alt_n,
         c.primary_hist_n,c.alt_hist_n,c.identity_map_ok,c.currency_ok
  from work.reg_liq as a left join work.icc_roots as c on a.code=c.code and a.fye=c.fye;
quit;
proc univariate data=work.reg_join0(where=(sample_base=1)) noprint;
  var log_pi13 log_lot13 log_spread13 log_pi12 log_lot12 log_spread12 q_raw q_fye country_industry_q icc_strict icc_all
      icc_strict_alt icc_all_alt log_mve_l1 log_turn_l1 log_retvol_l1 log_assets leverage asset_growth industry_q rf rf_alt forecast_bias;
  output out=work.trimcuts pctlpts=1 99
    pctlpre=pi13_ lot13_ spr13_ pi12_ lot12_ spr12_ q_ qfye_ ciyq_ icc_ iccb_ icca_ iccab_ lmve_ lturn_ lret_ la_ lev_ agr_ iq_ rf_ rfa_ bias_
    pctlname=p1 p99;
run;
proc univariate data=work.reg_join0(where=(sample_base=1)) noprint;
  var log_lot13_rank;
  output out=work.lot13_rank_cut pctlpts=1 99 pctlpre=lot13_rank_ pctlname=p1 p99;
run;
proc univariate data=work.reg_join0(where=(sample_base=1)) noprint;
  var log_lot12_rank;
  output out=work.lot12_rank_cut pctlpts=1 99 pctlpre=lot12_rank_ pctlname=p1 p99;
run;
data work.lot_rank_cuts;
  merge work.lot13_rank_cut work.lot12_rank_cut;
run;
data work.reg_trim;
  if _n_=1 then set work.trimcuts;
  if _n_=1 then set work.lot_rank_cuts;
  set work.reg_join0;
  if not missing(log_pi13) then log_pi13_w=min(max(log_pi13,pi13_p1),pi13_p99);
  if not missing(log_lot13) then log_lot13_w=min(max(log_lot13,lot13_p1),lot13_p99);
  if not missing(log_spread13) then log_spread13_w=min(max(log_spread13,spr13_p1),spr13_p99);
  if not missing(log_pi12) then log_pi12_w=min(max(log_pi12,pi12_p1),pi12_p99);
  if not missing(log_lot12) then log_lot12_w=min(max(log_lot12,lot12_p1),lot12_p99);
  if not missing(log_lot13_rank) then log_lot13_rank_w=min(max(log_lot13_rank,lot13_rank_p1),lot13_rank_p99);
  if not missing(log_lot12_rank) then log_lot12_rank_w=min(max(log_lot12_rank,lot12_rank_p1),lot12_rank_p99);
  if not missing(log_spread12) then log_spread12_w=min(max(log_spread12,spr12_p1),spr12_p99);
  if not missing(q_raw) then q_raw_w=min(max(q_raw,q_p1),q_p99);
  if not missing(q_fye) then q_fye_w=min(max(q_fye,qfye_p1),qfye_p99);
  if not missing(country_industry_q) then country_industry_q_w=min(max(country_industry_q,ciyq_p1),ciyq_p99);
  if not missing(icc_strict) then icc_w=min(max(icc_strict,icc_p1),icc_p99);
  if not missing(icc_all) then icc_broad_w=min(max(icc_all,iccb_p1),iccb_p99);
  if not missing(icc_strict_alt) then icc_alt_w=min(max(icc_strict_alt,icca_p1),icca_p99);
  if not missing(icc_all_alt) then icc_alt_broad_w=min(max(icc_all_alt,iccab_p1),iccab_p99);
  if not missing(log_mve_l1) then log_mve_w=min(max(log_mve_l1,lmve_p1),lmve_p99);
  if not missing(log_turn_l1) then log_turn_w=min(max(log_turn_l1,lturn_p1),lturn_p99);
  if not missing(log_retvol_l1) then log_retvol_w=min(max(log_retvol_l1,lret_p1),lret_p99);
  if not missing(log_assets) then log_assets_w=min(max(log_assets,la_p1),la_p99);
  if not missing(leverage) then leverage_w=min(max(leverage,lev_p1),lev_p99);
  if not missing(asset_growth) then asset_growth_w=min(max(asset_growth,agr_p1),agr_p99);
  if not missing(industry_q) then industry_q_w=min(max(industry_q,iq_p1),iq_p99);
  if not missing(rf) then rf_w=min(max(rf,rf_p1),rf_p99);
  if not missing(rf_alt) then rf_alt_w=min(max(rf_alt,rfa_p1),rfa_p99);
  if not missing(forecast_bias) then forecast_bias_w=min(max(forecast_bias,bias_p1),bias_p99);
  icc_proxy_w=icc_w;
  if not missing(icc_all) then icc_proxy_w=min(max(icc_all,icc_p1),icc_p99);
  sample_coc=(sample_base=1 and not missing(icc_w));
  sample_coc_broad=(sample_base=1 and not missing(icc_broad_w));
  sample_q=(sample_base=1 and not missing(q_raw_w));
  sample_lot13_rank=(sample_base=1 and not missing(log_lot13_rank_w));
  sample_lot12_rank=(sample_base=1 and not missing(log_lot12_rank_w));
  label log_pi13_w='Log Price Impact P1-P99' log_lot13_w='Log Trading Costs P1-P99'
        log_spread13_w='Log Quoted Spread P1-P99' icc_w='Cost of Capital P1-P99'
        q_raw_w='Tobin q at month +7 P1-P99';
run;
proc sql;
  create table work.bm as
  select fyear,mean(zero13) as bm_zero13,mean(log_pi13_w) as bm_pi13,
         mean(log_lot13_w) as bm_lot13,mean(log_spread13_w) as bm_spread13,
         mean(log_lot13_rank_w) as bm_lot13_rank,
         mean(q_raw_w) as bm_q,mean(q_fye_w) as bm_q_fye,mean(icc_w) as bm_icc,
         mean(icc_broad_w) as bm_icc_broad,mean(icc_alt_w) as bm_icc_alt,mean(icc_alt_broad_w) as bm_icc_alt_broad
  from work.reg_trim where sample_base=1 and benchmark=1 group by fyear;
  create table work.bmb as
  select fyear,mean(zero13) as bmb_zero13,mean(log_pi13_w) as bmb_pi13,
         mean(log_lot13_w) as bmb_lot13,mean(log_spread13_w) as bmb_spread13,
         mean(q_raw_w) as bmb_q,mean(q_fye_w) as bmb_q_fye,mean(icc_w) as bmb_icc,
         mean(icc_broad_w) as bmb_icc_broad,mean(icc_alt_w) as bmb_icc_alt,mean(icc_alt_broad_w) as bmb_icc_alt_broad
  from work.reg_trim where sample_draw2=1 and benchmark=1 group by fyear;
  create table work.bm12 as
  select fyear,mean(zero12) as bm_zero12,mean(log_pi12_w) as bm_pi12,
         mean(log_lot12_w) as bm_lot12,mean(log_spread12_w) as bm_spread12,
         mean(log_lot12_rank_w) as bm_lot12_rank
  from work.reg_trim where sample_base=1 and benchmark=1 group by fyear;
  create table work.bmm as
  select fyear,month(fye) as fmonth,mean(zero13) as bm_zero_month,
         mean(log_pi13_w) as bm_pi_month,mean(log_lot13_w) as bm_lot_month,
         mean(log_lot13_rank_w) as bm_lot_month_rank,
         mean(log_spread13_w) as bm_spread_month,mean(q_raw_w) as bm_q_month,mean(icc_w) as bm_icc_month
  from work.reg_trim where sample_base=1 and benchmark=1 group by fyear,calculated fmonth;
  create table work.bmp as
  select fyear,mean(zero13) as bmp_zero13,mean(log_pi13_w) as bmp_pi13,
         mean(log_lot13_w) as bmp_lot13,mean(log_spread13_w) as bmp_spread13,
         mean(q_raw_w) as bmp_q,mean(icc_w) as bmp_icc
  from work.reg_trim where sample_proxy=1 and benchmark=1 group by fyear;
  create table work.reg_final0 as
  select a.*,m.bm_zero13,m.bm_pi13,m.bm_lot13,m.bm_lot13_rank,m.bm_spread13,m.bm_q,m.bm_icc,
         m.bm_q_fye,m.bm_icc_broad,m.bm_icc_alt,m.bm_icc_alt_broad,
         b.bmb_zero13,b.bmb_pi13,b.bmb_lot13,b.bmb_spread13,b.bmb_q,b.bmb_q_fye,b.bmb_icc,
         b.bmb_icc_broad,b.bmb_icc_alt,b.bmb_icc_alt_broad,
         p.bmp_zero13,p.bmp_pi13,p.bmp_lot13,p.bmp_spread13,p.bmp_q,p.bmp_icc,
         n.bm_zero12,n.bm_pi12,n.bm_lot12,n.bm_lot12_rank,n.bm_spread12,
         k.bm_zero_month,k.bm_pi_month,k.bm_lot_month,k.bm_lot_month_rank,k.bm_spread_month,k.bm_q_month,k.bm_icc_month
  from work.reg_trim as a left join work.bm as m on a.fyear=m.fyear
  left join work.bmb as b on a.fyear=b.fyear
  left join work.bmp as p on a.fyear=p.fyear
  left join work.bm12 as n on a.fyear=n.fyear
  left join work.bmm as k on a.fyear=k.fyear and month(a.fye)=k.fmonth;
quit;
data out.reg;
  set work.reg_final0;
  newmarket_proxy=coalesce(newmarket,newmarket_detect);
  sample_proxy=(sample_a=1 and not missing(industry) and not missing(newmarket_proxy) and not missing(uslisting));
  sample_draw2=(sample_b=1 and not missing(industry) and not missing(newmarket) and not missing(uslisting));
  sample_narrow=(sample_a=1 and not missing(industry) and not missing(newmarket) and not missing(uslisting));
  sample_coc_broad=(sample_base=1 and not missing(icc_broad_w));
  keep code fye fyear iso3 ctry industry indyr stdcode ifrs ifrs_narrow usgaap uslisting major_index benchmark
       earlyv latev earlypost latepost firstmand earlyv_n latev_n earlypost_n latepost_n firstmand_n post
       newmarket newmarket_proxy newmarket_detect sample_a sample_b sample_base sample_proxy sample_draw2 sample_narrow
       sample_coc sample_coc_broad sample_q sample_lot13_rank sample_lot12_rank
       zero13 log_pi13_w log_lot13_w log_lot13_rank_w log_spread13_w zero12 log_pi12_w log_lot12_w log_lot12_rank_w log_spread12_w
       bm_zero13 bm_pi13 bm_lot13 bm_lot13_rank bm_spread13 bm_q bm_q_fye bm_icc bm_icc_broad bm_icc_alt bm_icc_alt_broad
       bmb_zero13 bmb_pi13 bmb_lot13 bmb_spread13 bmb_q bmb_q_fye bmb_icc bmb_icc_broad bmb_icc_alt bmb_icc_alt_broad
       bmp_zero13 bmp_pi13 bmp_lot13 bmp_spread13 bmp_q bmp_icc
       bm_zero12 bm_pi12 bm_lot12 bm_lot12_rank bm_spread12
       bm_zero_month bm_pi_month bm_lot_month bm_lot_month_rank bm_spread_month bm_q_month bm_icc_month
       log_mve_w log_turn_w log_retvol_w log_assets_w leverage_w asset_growth_w industry_q_w country_industry_q_w rf_w rf_alt_w forecast_bias_w
       icc_w icc_broad_w icc_alt_w icc_alt_broad_w icc_ct icc_gls icc_oj icc_peg coc_fit_n basis_ok cap_basis_diff share_basis_diff book_basis_diff
       primary_source source_alt primary_n alt_n primary_hist_n alt_hist_n rate_source_used rate_source_alt growth growth_forecast
       payout_ratio roe_target forecast_bias forecast_bias_currshares bias_n identity_map_ok currency_ok
       nret13 nzero13 nlot nzlot nlot12 lot_used lot_used_rank lot_used12 lot_used12_rank
       q_raw_w q_fye_w mve_fye mve_p7 retvol;
run;
proc sql;
  title 'Final aggregate sample, outcome and ICC attrition by year';
  select fyear,count(*) as all_rows,sum(sample_a) as draw_a,sum(sample_b) as draw_b,
         sum(sample_base) as strict_newmarket,sum(sample_proxy) as detection_proxy,
         sum(not missing(zero13)) as zero_n,sum(not missing(log_pi13_w)) as impact_n,
         sum(not missing(log_lot13_w)) as lot_n,sum(not missing(log_lot13_rank_w)) as lot_rank_n,
         sum(not missing(log_spread13_w)) as spread_n,
         sum(not missing(icc_w)) as icc_strict_n,sum(not missing(icc_broad_w)) as icc_broad_n,
         sum(not missing(q_raw_w)) as q_n
  from out.reg group by fyear order by fyear;
  select iso3,count(*) as rows,sum(sample_base) as strict_rows,sum(sample_proxy) as proxy_rows,
         sum(not missing(icc_w)) as icc_rows,sum(not missing(q_raw_w)) as q_rows
  from out.reg group by iso3 order by iso3;
  select fyear,count(*) as codes,sum(basis_ok=1) as high_basis,sum(coc_fit_n=4) as four_roots,
         sum(not missing(forecast_bias)) as bias_rows
  from work.icc_roots group by fyear order by fyear;
quit;
title;
