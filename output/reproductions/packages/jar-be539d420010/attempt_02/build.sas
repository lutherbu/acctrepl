options errorabend;

libname out "data";

/* Read the pinned parsed paper and extract only the paired Table 3 Panel A
   rows on PDF page 12.  Country labels/codes are mapped; index values are
   read from the text and are never entered as literals. */
filename papf "%sysget(ACCTREPL_PROJECT_ROOT)/papers/parsed/jar-be539d420010.json";
libname paper json fileref=papf;

data page12;
    set paper.pages;
    where page=12;
    keep text;
run;

data accidx0;
    set page12;
    length line country1 country2 $40 iso1 iso2 $3 score1 score2 8;
    retain in_panel 0 rownum 0 order_err 0;
    array expected[26] $3 _temporary_
        ('AUS','JPN','AUT','KOR','BEL','NLD','CAN','NZL','CZE','POL',
         'DNK','PRT','FIN','SVK','FRA','SVN','DEU','ESP','GRC','SWE',
         'HUN','CHE','IRL','GBR','ITA','USA');
    if _n_=1 then number_re=prxparse('/[0-9]\.[0-9]{3}/');
    do line_no=1 to countw(text,'0A'x,'m');
        line=scan(text,line_no,'0A'x,'m');
        if index(line,'Panel A: Tax accrual index') then in_panel=1;
        else if index(line,'Panel B: Validation') then in_panel=0;
        else if in_panel then do;
            pos1=prxmatch(number_re,line);
            if pos1>0 then do;
                pos2rel=prxmatch(number_re,substr(line,pos1+5));
                if pos2rel>0 then do;
                    pos2=pos1+5+pos2rel-1;
                    country1=strip(substr(line,1,pos1-1));
                    country2=strip(substr(line,pos1+5,pos2-(pos1+5)));
                    score1=input(substr(line,pos1,5),best32.);
                    score2=input(substr(line,pos2,5),best32.);
                    select (country1);
                        when ('Australia') iso1='AUS';
                        when ('Austria') iso1='AUT';
                        when ('Belgium') iso1='BEL';
                        when ('Canada') iso1='CAN';
                        when ('Czech Republic') iso1='CZE';
                        when ('Denmark') iso1='DNK';
                        when ('Finland') iso1='FIN';
                        when ('France') iso1='FRA';
                        when ('Germany') iso1='DEU';
                        when ('Greece') iso1='GRC';
                        when ('Hungary') iso1='HUN';
                        when ('Ireland') iso1='IRL';
                        when ('Italy') iso1='ITA';
                        when ('Japan') iso1='JPN';
                        when ('Korean') iso1='KOR';
                        when ('Netherlands') iso1='NLD';
                        when ('New Zealand') iso1='NZL';
                        when ('Poland') iso1='POL';
                        when ('Portugal') iso1='PRT';
                        when ('Slovak Republic') iso1='SVK';
                        when ('Slovenia') iso1='SVN';
                        when ('Spain') iso1='ESP';
                        when ('Sweden') iso1='SWE';
                        when ('Switzerland') iso1='CHE';
                        when ('United Kingdom') iso1='GBR';
                        when ('United States') iso1='USA';
                        otherwise iso1='';
                    end;
                    select (country2);
                        when ('Australia') iso2='AUS';
                        when ('Austria') iso2='AUT';
                        when ('Belgium') iso2='BEL';
                        when ('Canada') iso2='CAN';
                        when ('Czech Republic') iso2='CZE';
                        when ('Denmark') iso2='DNK';
                        when ('Finland') iso2='FIN';
                        when ('France') iso2='FRA';
                        when ('Germany') iso2='DEU';
                        when ('Greece') iso2='GRC';
                        when ('Hungary') iso2='HUN';
                        when ('Ireland') iso2='IRL';
                        when ('Italy') iso2='ITA';
                        when ('Japan') iso2='JPN';
                        when ('Korean') iso2='KOR';
                        when ('Netherlands') iso2='NLD';
                        when ('New Zealand') iso2='NZL';
                        when ('Poland') iso2='POL';
                        when ('Portugal') iso2='PRT';
                        when ('Slovak Republic') iso2='SVK';
                        when ('Slovenia') iso2='SVN';
                        when ('Spain') iso2='ESP';
                        when ('Sweden') iso2='SWE';
                        when ('Switzerland') iso2='CHE';
                        when ('United Kingdom') iso2='GBR';
                        when ('United States') iso2='USA';
                        otherwise iso2='';
                    end;
                    rownum+1;
                    if iso1 ne expected[(rownum-1)*2+1] then order_err+1;
                    if iso2 ne expected[(rownum-1)*2+2] then order_err+1;
                    iso3=iso1; accruals=score1; output;
                    iso3=iso2; accruals=score2; output;
                end;
            end;
        end;
    end;
    call symputx('index_order_errors',order_err,'g');
    keep iso3 accruals;
run;

proc sql noprint;
    select count(*), count(distinct iso3), sum(missing(accruals))
      into :idx_n trimmed, :idx_u trimmed, :idx_m trimmed
      from accidx0;
quit;
%if &idx_n ne 26 or &idx_u ne 26 or &idx_m ne 0 or &index_order_errors ne 0 %then %do;
    %put ERROR: Published index extraction failed its 26-country completeness or order check.;
    %abort cancel;
%end;
%put NOTE: Published Table 3 index extraction passed 26-country, precision, uniqueness, and row-order checks.;

/* WDI API JSON: select the nested observation member by its required fields. */
filename wdif "%sysget(ACCTREPL_INPUT_2)";
libname wdi json fileref=wdif;
proc contents data=wdi._all_ out=work.wdi_columns(keep=memname name) noprint;
run;
proc sql noprint;
    select memname into :wdi_mem trimmed
    from work.wdi_columns
    group by memname
    having sum(upcase(name)='COUNTRYISO3CODE')=1
       and sum(upcase(name)='DATE')=1
       and sum(upcase(name)='VALUE')=1;
quit;
%if %length(%superq(wdi_mem))=0 %then %do;
    %put ERROR: No WDI JSON observation member with countryiso3code, date, and value was found.;
    %abort cancel;
%end;
data wdi_obs;
    length iso3 $3 year 8 defl_pct 8;
    set wdi.&wdi_mem(keep=countryiso3code date value);
    iso3=upcase(countryiso3code);
    year=input(strip(date),4.);
    defl_pct=value;
    if year>=1995 and year<=2004;
    keep iso3 year defl_pct;
run;
proc sql;
    create table inflation as
    select iso3,
           mean(case when year>=1995 and year<=2004 then defl_pct end)/100 as inflation,
           mean(case when year>=1999 and year<=2003 then defl_pct end)/100 as infl_ref,
           count(distinct case when year>=1995 and year<=2004 then year end) as n_inf,
           count(distinct case when year>=1999 and year<=2003 then year end) as n_ref
    from wdi_obs
    group by iso3;
quit;

/* Prepared OECD SOCX: annual public unemployment programme spending, 2004. */
proc import datafile="%sysget(ACCTREPL_INPUT_3)" out=unemp_src
    dbms=csv replace;
    getnames=yes;
    guessingrows=max;
run;
data unemp_keep;
    length iso3 $3 year 8 unemp_pct 8;
    set unemp_src;
    iso3=upcase(strip(REF_AREA));
    year=input(strip(vvalue(TIME_PERIOD)),4.);
    unemp_pct=OBS_VALUE;
    if MEASURE='SOCX' and FREQ='A' and UNIT_MEASURE='PT_B1GQ'
       and EXPEND_SOURCE='ES10' and SPENDING_TYPE='_T'
       and PROGRAMME_TYPE='TP71' and PRICE_BASE='_Z' and year=2004;
    keep iso3 year unemp_pct;
run;
proc sql;
    create table unemp as
    select iso3, mean(unemp_pct)/100 as unempl, count(*) as n_unemp
    from unemp_keep
    group by iso3;
quit;

/* Prepared OECD Revenue Statistics: VAT and corporate tax, % GDP. */
proc import datafile="%sysget(ACCTREPL_INPUT_4)" out=rev_src
    dbms=csv replace;
    getnames=yes;
    guessingrows=max;
run;
data rev_keep;
    length iso3 $3 year 8 tax_pct 8 revenue $8;
    set rev_src;
    iso3=upcase(strip(REF_AREA));
    year=input(strip(vvalue(TIME_PERIOD)),4.);
    tax_pct=OBS_VALUE;
    revenue=strip(STANDARD_REVENUE);
    if MEASURE='TAX_REV' and SECTOR='S13' and CTRY_SPECIFIC_REVENUE='_T'
       and UNIT_MEASURE='PT_B1GQ' and FREQ='A'
       and 1997<=year and year<=2009
       and revenue in ('T_5111','T_1200');
    keep iso3 year revenue tax_pct;
run;
proc sql;
    create table tax_year0 as
    select iso3, year,
           max(case when revenue='T_5111' then tax_pct end) as vat_year,
           max(case when revenue='T_1200' then tax_pct end) as corp_year,
           sum(case when revenue='T_5111' then 1 else 0 end) as n_vat_year,
           sum(case when revenue='T_1200' then 1 else 0 end) as n_corp_year
    from rev_keep
    group by iso3, year;
    create table tax_year as
    select *, (vat_year>corp_year) as vat_tax_annual
    from tax_year0
    where n_vat_year=1 and n_corp_year=1;
    create table tax_avg as
    select iso3, mean(vat_tax_annual) as vat_tax_yearavg,
           count(*) as n_tax_years
    from tax_year
    group by iso3;
    create table tax_means as
    select iso3,
           mean(case when revenue='T_5111' then tax_pct end)/100 as vat,
           mean(case when revenue='T_1200' then tax_pct end)/100 as corp_tax,
           mean(case when revenue='T_5111' and year=2004 then tax_pct end)/100 as vat04,
           mean(case when revenue='T_1200' and year=2004 then tax_pct end)/100 as corp04,
           sum(case when revenue='T_5111' then 1 else 0 end) as n_vat,
           sum(case when revenue='T_1200' then 1 else 0 end) as n_corp,
           sum(case when revenue='T_5111' and year=2004 then 1 else 0 end) as n_vat04,
           sum(case when revenue='T_1200' and year=2004 then 1 else 0 end) as n_corp04
    from rev_keep as r
    group by iso3;
    create table tax as
    select m.*, a.vat_tax_yearavg, a.n_tax_years
    from tax_means as m left join tax_avg as a on m.iso3=a.iso3;
quit;

proc sort data=accidx0; by iso3; run;
proc sort data=inflation; by iso3; run;
proc sort data=unemp; by iso3; run;
proc sort data=tax; by iso3; run;
data country_all;
    merge accidx0(in=a) inflation(in=b) unemp(in=c) tax(in=d);
    by iso3;
    if a;
    if b and c and d and n_inf=10 and n_ref=5 and n_unemp=1
       and n_vat=13 and n_corp=13 and n_vat04=1 and n_corp04=1
       and n_tax_years=13
       and cmiss(accruals,unempl,inflation,infl_ref,vat,corp_tax,vat04,corp04,vat_tax_yearavg)=0;
    if nmiss(vat,corp_tax)=0 then vat_tax=(vat>corp_tax);
    else vat_tax=.;
    if nmiss(vat04,corp04)=0 then vat_tax04=(vat04>corp04);
    else vat_tax04=.;
    label accruals='Tax accrual index'
          unempl='Unemployment benefits/GDP, 2004'
          inflation='GDP deflator inflation, 1995-2004'
          infl_ref='GDP deflator inflation, 1999-2003'
          vat='VAT revenue/GDP, 1997-2009'
          corp_tax='Corporate tax revenue/GDP, 1997-2009'
          vat_tax='VAT revenue exceeds corporate tax revenue, 1997-2009'
          vat_tax04='VAT revenue exceeds corporate tax revenue, 2004'
          vat_tax_yearavg='Share of years VAT revenue exceeds corporate tax, 1997-2009';
run;

proc sql noprint;
    select count(*), count(distinct iso3),
           sum(missing(accruals)), sum(missing(unempl)), sum(missing(inflation)),
           sum(missing(vat)), sum(missing(vat_tax))
      into :n_all trimmed, :u_all trimmed, :m_idx trimmed, :m_unemp trimmed,
           :m_inf trimmed, :m_vat trimmed, :m_dummy trimmed
      from country_all;
    select count(*) into :n_wdi trimmed from wdi_obs;
    select count(*) into :n_unemp_src trimmed from unemp_keep;
    select count(*) into :n_rev_src trimmed from rev_keep;
quit;
%if &n_all ne 26 or &u_all ne 26 or &m_idx ne 0 or &m_unemp ne 0 or
    &m_inf ne 0 or &m_vat ne 0 or &m_dummy ne 0 or &n_wdi ne 260 or
    &n_unemp_src ne 26 or &n_rev_src ne 676 %then %do;
    %put ERROR: Prepared country-panel coverage, merge, or completeness checks failed.;
    %abort cancel;
%end;
%put NOTE: Source and merge checks passed: 260 WDI annual values, 26 SOCX rows, 676 OECD revenue rows, 26 complete country observations.;

data country_xs;
    set country_all;
    keep iso3 accruals unempl inflation infl_ref vat corp_tax vat04 corp04
         vat_tax vat_tax04 vat_tax_yearavg;
run;
data out.country_xs;
    set country_xs;
run;

proc means data=country_xs n nmiss min max mean std;
    var accruals unempl inflation infl_ref vat corp_tax vat_tax vat_tax04 vat_tax_yearavg;
run;

libname paper clear;
libname wdi clear;
libname out clear;
