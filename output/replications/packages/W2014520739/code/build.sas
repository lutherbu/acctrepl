options errorabend msglevel=i;

%let study_start=1997-01-01;
%let original_end=2001-12-31;
%let requested_end=2006-12-31;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname fx "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname out "data";

filename gao "%sysget(ACCTREPL_INPUT_6)";
filename siczip zip "%sysget(ACCTREPL_INPUT_7)" member="Siccodes48.txt";
filename ffzip zip "%sysget(ACCTREPL_INPUT_8)" member="F-F_Research_Data_Factors.csv";
%let gao06zip=%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/jar-d147eed3c1ad/gao06_zip/06-1079sp.zip;
filename gao06a zip "&gao06zip" member="file1.dat" encoding="wlatin1";
filename gao06b zip "&gao06zip" member="file2.dat" encoding="wlatin1";

/* Parse the complete GAO table by its repeated ticker-market-date sequence. */
data out.gao_events(keep=event_id ticker market event_date);
  infile gao lrecl=32767 truncover;
  length prior1 prior2 token $80 ticker $8 market $10;
  retain prior1 prior2 active event_id;
  input;
  if index(_infile_,'Company Ticker Market Date') then active=1;
  if active then do i=1 to countw(_infile_,' ','s');
    token=scan(_infile_,i,' ','s');
    if prior1 in ('Nasdaq','NYSE','Amex','OTC')
       and prxmatch('/^[A-Z]{1,5}$/',strip(prior2))
       and prxmatch('~^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$~',strip(token)) then do;
      event_id+1;
      ticker=strip(prior2);
      market=strip(prior1);
      event_date=input(strip(token),mmddyy10.);
      output;
    end;
    prior2=prior1;
    prior1=token;
  end;
  format event_date date9.;
run;

proc sql;
  title 'GAO roster parse checks';
  select count(*) as events,
         count(distinct cats(ticker,'|',put(event_date,yymmddn8.))) as unique_ticker_dates,
         min(event_date) format=date9. as first_date,
         max(event_date) format=date9. as last_date
  from out.gao_events;
  select year(event_date) as calyear, count(*) as events
  from out.gao_events group by calculated calyear order by calculated calyear;
quit;
title;

/* The GAO-06-1079SP continuation has two tab-delimited members with two-digit years. */
data gao06_1_stage(keep=company ticker_field market date_text event_date date_ok ticker_ok market_ok source_member);
  infile gao06a lrecl=32767 truncover dsd dlm='09'x termstr=crlf;
  length company $200 ticker_field $32 market $10 date_text $16 ticker $8 source_member $9;
  input company :$200. ticker_field :$32. market :$10. date_text :$16.;
  source_member='file1.dat';
  company=strip(company);
  ticker_field=strip(ticker_field);
  market=strip(market);
  date_text=strip(date_text);
  ticker=scan(ticker_field,-1,' ');
  ticker_ok=prxmatch('/^[A-Z]{1,5}$/',strip(ticker));
  market_ok=(market in ('Nasdaq','NYSE','Amex','OTC'));
  month_n=input(scan(date_text,1,'/'),?? best12.);
  day_n=input(scan(date_text,2,'/'),?? best12.);
  year2=input(scan(date_text,3,'/'),?? best12.);
  date_ok=0;
  if year2 in (2,3,4,5,6) and month_n>=1 and month_n<=12
     and day_n>=1 and day_n<=31 then do;
    event_year=2000+year2;
    event_date=mdy(month_n,day_n,event_year);
    date_ok=(not missing(event_date) and year(event_date)=event_year
             and month(event_date)=month_n and day(event_date)=day_n);
  end;
  format event_date date9.;
run;

data gao06_2_stage(keep=company ticker_field market date_text event_date date_ok ticker_ok market_ok source_member);
  infile gao06b lrecl=32767 truncover dsd dlm='09'x termstr=crlf;
  length company $200 ticker_field $32 market $10 date_text $16 ticker $8 source_member $9;
  input company :$200. ticker_field :$32. market :$10. date_text :$16.;
  source_member='file2.dat';
  company=strip(company);
  ticker_field=strip(ticker_field);
  market=strip(market);
  date_text=strip(date_text);
  ticker=scan(ticker_field,-1,' ');
  ticker_ok=prxmatch('/^[A-Z]{1,5}$/',strip(ticker));
  market_ok=(market in ('Nasdaq','NYSE','Amex','OTC'));
  month_n=input(scan(date_text,1,'/'),?? best12.);
  day_n=input(scan(date_text,2,'/'),?? best12.);
  year2=input(scan(date_text,3,'/'),?? best12.);
  date_ok=0;
  if year2 in (2,3,4,5,6) and month_n>=1 and month_n<=12
     and day_n>=1 and day_n<=31 then do;
    event_year=2000+year2;
    event_date=mdy(month_n,day_n,event_year);
    date_ok=(not missing(event_date) and year(event_date)=event_year
             and month(event_date)=month_n and day(event_date)=day_n);
  end;
  format event_date date9.;
run;
filename gao06a clear;
filename gao06b clear;

proc sql;
  title 'GAO-06-1079SP member field and date checks';
  select source_member,count(*) as roster_rows,
         sum(not missing(company)) as n_company,
         max(lengthn(strip(company))) as max_company_chars,
         sum(not missing(ticker_field)) as n_ticker_field,
         max(lengthn(strip(ticker_field))) as max_ticker_field_chars,
         sum(ticker_ok=1) as n_valid_ticker,
         sum(market_ok=1) as n_valid_market,
         sum(date_ok=1) as n_valid_date,
         min(event_date) format=date9. as first_date,
         max(event_date) format=date9. as last_date
  from (select * from gao06_1_stage union all select * from gao06_2_stage)
  group by source_member order by source_member;
quit;
title;

proc sql noprint;
  select count(*) into :gao_original_n trimmed from out.gao_events;
  select count(*),sum(not missing(company)),sum(ticker_ok=1),sum(market_ok=1),sum(date_ok=1)
    into :gao06_1_n trimmed,:gao06_1_company trimmed,:gao06_1_ticker trimmed,
         :gao06_1_market trimmed,:gao06_1_date trimmed
  from gao06_1_stage;
  select count(*),sum(not missing(company)),sum(ticker_ok=1),sum(market_ok=1),sum(date_ok=1)
    into :gao06_2_n trimmed,:gao06_2_company trimmed,:gao06_2_ticker trimmed,
         :gao06_2_market trimmed,:gao06_2_date trimmed
  from gao06_2_stage;
quit;
%if &gao_original_n ne 919 or &gao06_1_n ne 1390 or &gao06_2_n ne 396
    or &gao06_1_company ne 1390 or &gao06_2_company ne 396
    or &gao06_1_ticker ne 1390 or &gao06_2_ticker ne 396
    or &gao06_1_market ne 1390 or &gao06_2_market ne 396
    or &gao06_1_date ne 1390 or &gao06_2_date ne 396 %then %do;
  %put ERROR: GAO roster parse or required-field counts do not match the verified source roster.;
  %abort cancel;
%end;

data gao06_add(keep=event_id ticker market event_date company source_member);
  length ticker $8;
  set gao06_1_stage gao06_2_stage;
  retain added_seq 0;
  added_seq+1;
  event_id=919+added_seq;
  ticker=scan(ticker_field,-1,' ');
  if not (not missing(company) and ticker_ok=1 and market_ok=1 and date_ok=1) then delete;
  format event_date date9.;
run;

data gao_source_pool(keep=event_id ticker market event_date);
  set out.gao_events gao06_add;
run;
proc sql;
  title 'Combined GAO announcement roster checks';
  select count(*) as events,
         count(distinct cats(ticker,'|',market,'|',put(event_date,yymmddn8.))) as unique_event_keys,
         calculated events-calculated unique_event_keys as duplicate_event_keys,
         min(event_date) format=date9. as first_date,
         max(event_date) format=date9. as last_date
  from gao_source_pool;
  select year(event_date) as calyear,count(*) as events
  from gao_source_pool group by calculated calyear order by calculated calyear;
quit;
title;
proc sql noprint;
  select count(*),count(distinct cats(ticker,'|',market,'|',put(event_date,yymmddn8.)))
    into :gao_combined_n trimmed,:gao_combined_unique trimmed
  from gao_source_pool;
quit;
%if &gao_combined_n ne 2705 or &gao_combined_unique ne 2705 %then %do;
  %put ERROR: Combined GAO roster must contain 2,705 unique ticker-market-date events.;
  %abort cancel;
%end;

/* Keep both dated CRSP ticker fields; exact TICKER takes priority. */
data names;
  set crsp.dsenames(keep=permno permco namedt nameendt ticker tsymbol shrcd exchcd siccd);
  length tickkey $12 role $1;
  if not missing(ticker) then do;
    tickkey=compress(upcase(strip(ticker)),,'kad');
    role='T';
    if not missing(tickkey) then output;
  end;
  if not missing(tsymbol) and strip(tsymbol) ne strip(ticker) then do;
    tickkey=compress(upcase(strip(tsymbol)),,'kad');
    role='S';
    if not missing(tickkey) then output;
  end;
  format namedt nameendt date9.;
run;

data evkey;
  set gao_source_pool;
  length tickkey $12;
  tickkey=compress(upcase(strip(ticker)),,'kad');
run;

proc sql;
  create table mt as
  select a.event_id,a.event_date,a.market,a.ticker,b.permno,b.permco
  from evkey as a inner join names as b
    on a.tickkey=b.tickkey and b.role='T'
   and (b.namedt<=a.event_date or b.namedt in (.,.B))
   and (b.nameendt>=a.event_date or b.nameendt in (.,.E));
  create table ms as
  select a.event_id,a.event_date,a.market,a.ticker,b.permno,b.permco
  from evkey as a inner join names as b
    on a.tickkey=b.tickkey and b.role='S'
   and (b.namedt<=a.event_date or b.namedt in (.,.B))
   and (b.nameendt>=a.event_date or b.nameendt in (.,.E));
  create table tc as
  select event_id,count(distinct permno) as nt,count(distinct permco) as ntco,
         min(permno) as tpermno,min(permco) as tpermco
  from mt group by event_id;
  create table sc as
  select event_id,count(distinct permno) as ns,count(distinct permco) as nsco,
         min(permno) as spermno,min(permco) as spermco
  from ms group by event_id;
quit;

proc sort data=evkey; by event_id; run;
proc sort data=tc; by event_id; run;
proc sort data=sc; by event_id; run;

data event_link;
  merge evkey(in=a) tc sc;
  by event_id;
  if a;
  if missing(nt) then nt=0;
  if missing(ns) then ns=0;
  permno=.; permco=.; match_type=''; ambiguous=0;
  if nt=1 then do;
    permno=tpermno; permco=tpermco; match_type='TICKER';
  end;
  else if nt=0 and ns=1 then do;
    permno=spermno; permco=spermco; match_type='TSYMBOL';
  end;
  else if nt>1 or (nt=0 and ns>1) then ambiguous=1;
  event_month=intnx('month',event_date,0,'b');
  format event_date event_month date9.;
run;

proc sql;
  title 'Date-valid GAO to CRSP match counts';
  select count(*) as gao_events,
         sum(nt=1) as unique_ticker,
         sum(nt=0 and ns=1) as unique_tsymbol_fallback,
         sum(not missing(permno)) as unique_permno,
         sum(ambiguous=1) as ambiguous_events,
         sum(missing(permno) and ambiguous=0) as unmatched_events
  from event_link;
  select market,count(*) as events,sum(not missing(permno)) as linked,
         sum(ambiguous=1) as ambiguous
  from event_link group by market order by market;
quit;
title;

/* Minimal event-time roster; all candidate events remain in the audit file. */
data event_h1;
  set event_link;
  if put(event_date,yymmdd10.) >= "&study_start"
     and put(event_date,yymmdd10.) <= "&requested_end"
     and not missing(permno);
run;

/* Import the supplied FF48 SIC intervals. */
data sicmap(keep=ff48 siclo sichi);
  infile siczip lrecl=256 truncover;
  length line $256 firsttok $32;
  retain ff48;
  input;
  line=_infile_;
  firsttok=scan(strip(line),1,' ');
  if index(firsttok,'-') then do;
    siclo=input(scan(firsttok,1,'-'),best12.);
    sichi=input(scan(firsttok,2,'-'),best12.);
    if not missing(ff48) and not missing(siclo) and not missing(sichi) then output;
  end;
  else if not missing(input(firsttok,?? best12.)) then ff48=input(firsttok,best12.);
run;

proc sql;
  title 'FF48 mapping checks';
  select count(*) as sic_intervals,count(distinct ff48) as groups,
         min(siclo) as minimum_sic,max(sichi) as maximum_sic
  from sicmap;
quit;
title;

/* Annual accounting history: source filters and last dated row within GVKEY-year. */
proc sql;
  title 'Compustat currency-field source labels';
  select name,label,format
  from dictionary.columns
  where libname='COMP' and memname='FUNDA'
    and upcase(name) in ('CURCD','CURRTR','CURUSCN','AT')
  order by varnum;
quit;
title;
data funda0;
  set comp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt curcd curncd currtr curuscn
                 fic at act lct che dlc ib ni oancf sale revt ppegt dp rect invt cogs sich);
  where upcase(indfmt)='INDL' and upcase(consol)='C' and upcase(popsrc)='D'
        and upcase(datafmt)='STD' and fyear>=1983 and fyear<=2009
        and datadate<='31may2010'd;
run;

/* Exact-date GBP-to-USD/CAD rate legs for consistent Eq. (6) asset size. */
proc sql;
  create table fxday0 as
  select datadate,tocurd as curcd length=3,count(*) as n_rate,
         min(exratd) as fxrate,max(exratd) as fxrate_max
  from fx.g_exrt_dly
  where fromcurd='GBP' and tocurd in ('USD','CAD')
    and datadate between '01jan1983'd and '31may2010'd
  group by datadate,tocurd;
  title 'Dated GBP exchange-rate leg uniqueness';
  select curcd,count(*) as date_keys,
         sum(n_rate=1 and fxrate>0) as unique_positive_dates,
         sum(n_rate>1) as duplicate_dates,
         min(datadate) format=date9. as first_date,
         max(datadate) format=date9. as last_date
  from fxday0 group by curcd order by curcd;
quit;
title;
data fxday;
  set fxday0;
  if n_rate ne 1 or missing(fxrate) or fxrate<=0 or fxrate ne fxrate_max then fxrate=.;
run;

proc sql;
  title 'Compustat source periods and currencies';
  select fyear,count(*) as rows,count(distinct gvkey) as firms,
         sum(missing(oancf)) as no_direct_cfo
  from funda0 group by fyear order by fyear;
  select curcd,count(*) as rows
  from funda0 group by curcd order by curcd;
  select curcd,count(currtr) as ncurrtr,min(currtr) as min_currtr,
         median(currtr) as med_currtr,max(currtr) as max_currtr,
         count(curuscn) as ncuruscn,min(curuscn) as min_curuscn,
         median(curuscn) as med_curuscn,max(curuscn) as max_curuscn
  from funda0 group by curcd order by curcd;
  select fyear,curcd,count(*) as rows
  from funda0 group by fyear,curcd order by fyear,curcd;
quit;
title;

proc sort data=funda0 out=funda_s;
  by gvkey fyear datadate;
run;
data annual;
  set funda_s;
  by gvkey fyear;
  if last.fyear;
run;

proc sql;
  title 'Compustat annual key and complete-field counts';
  select count(*) as rows,count(distinct cats(gvkey,'|',put(fyear,4.))) as gvkey_years,
         sum(missing(at)) as no_at,sum(missing(act)) as no_act,
         sum(missing(lct)) as no_lct,sum(missing(che)) as no_che,
         sum(missing(dlc)) as no_dlc,sum(missing(ib)) as no_ib,
         sum(missing(dp)) as no_dp,sum(missing(sale)) as no_sale,
         sum(missing(ppegt)) as no_ppegt,sum(missing(sich)) as no_sich
  from annual;
quit;
title;

/* Construct indirect CFO, sales, TCA, and operating-cycle inputs from exact fiscal lags. */
proc sql;
  create table rawacct as
  select a.gvkey,a.datadate,a.fyear,a.fyr,a.curcd,a.curncd,a.currtr,a.curuscn,a.fic,
         fu.fxrate as fx_usd,fu.n_rate as n_fx_usd,fc.fxrate as fx_cad,fc.n_rate as n_fx_cad,
         a.at,a.act,a.lct,a.che,a.dlc,a.ib,a.ni,a.oancf,a.sale,a.revt,
         a.ppegt,a.dp,a.rect,a.invt,a.cogs,a.sich,
         b.datadate as lagdate,b.curcd as lagcurcd,b.at as lagat,b.act as lagact,b.lct as laglct,
         b.che as lagche,b.dlc as lagdlc,b.ib as lagib,b.sale as lagsale,
         b.rect as lagrect,b.invt as laginvt,
         c.datadate as leaddate,c.oancf as lead_oancf
  from annual as a
  left join annual as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  left join annual as c on a.gvkey=c.gvkey and c.fyear=a.fyear+1
  left join fxday as fu on a.datadate=fu.datadate and fu.curcd='USD'
  left join fxday as fc on a.datadate=fc.datadate and fc.curcd='CAD';
quit;

data rawacct;
  set rawacct;
  if curcd='USD' and not missing(at) and at>0 then at_usd=at;
  else if curcd='CAD' and not missing(at) and at>0
       and n_fx_usd=1 and n_fx_cad=1 and fx_usd>0 and fx_cad>0
       then at_usd=at*fx_usd/fx_cad;
  if not missing(at) and not missing(lagat) then avgat=(at+lagat)/2;
  if not missing(curcd) and not missing(lagcurcd) and curcd=lagcurcd
     and not missing(act) and not missing(lagact) and not missing(lct) and not missing(laglct)
     and not missing(che) and not missing(lagche) and not missing(dlc) and not missing(lagdlc)
     then tca=(act-lagact)-(lct-laglct)-(che-lagche)+(dlc-lagdlc);
  if not missing(tca) and not missing(dp) then ta=tca-dp;
  if not missing(ib) and not missing(ta) then cfo=ib-ta;
  if not missing(curcd) and not missing(lagcurcd) and curcd=lagcurcd and not missing(avgat) and avgat>0 then do;
    if not missing(cfo) then cfo_s=cfo/avgat;
    if not missing(sale) then sale_s=sale/avgat;
    if not missing(tca) then tca_s=tca/avgat;
    if not missing(sale) and not missing(lagsale) then drev_s=(sale-lagsale)/avgat;
    if not missing(ppegt) then ppe_s=ppegt/avgat;
  end;
  if not missing(oancf) and not missing(avgat) and avgat>0 then ocfo_s=oancf/avgat;
  if not missing(curcd) and not missing(lagcurcd) and curcd=lagcurcd
     and not missing(rect) and not missing(lagrect) and not missing(sale) and sale>0
     and not missing(invt) and not missing(laginvt) and not missing(cogs) and cogs>0 then do;
    days_ar=((rect+lagrect)/2)/sale*365;
    days_inv=((invt+laginvt)/2)/cogs*365;
    if days_ar+days_inv>0 then oper_cycle=log(days_ar+days_inv);
    days_inv_end=invt/cogs*365;
    if days_ar+days_inv_end>0 then oper_cycle_end=log(days_ar+days_inv_end);
  end;
run;
proc sql;
  title 'Eq. (6) total-assets USD translation support';
  select curcd,count(*) as rows,sum(not missing(at) and at>0) as positive_at,
         sum(not missing(at_usd) and at_usd>0) as positive_usd_at,
         sum(not missing(at) and at>0 and missing(at_usd)) as missing_translation
  from rawacct group by curcd order by curcd;
quit;
title;
proc sql;
  title 'Compustat fiscal-lag currency alignment';
  select count(*) as rows_with_lags,
         sum(not missing(curcd) and not missing(lagcurcd) and curcd ne lagcurcd) as currency_changes,
         sum(not missing(act) and not missing(lagact) and not missing(lct) and not missing(laglct)
             and not missing(che) and not missing(lagche) and not missing(dlc) and not missing(lagdlc)
             and not missing(curcd) and not missing(lagcurcd) and curcd ne lagcurcd) as complete_tca_currency_mismatches,
         sum(not missing(sale) and not missing(lagsale) and not missing(curcd) and not missing(lagcurcd)
             and curcd ne lagcurcd) as sales_currency_mismatches,
         sum(not missing(rect) and not missing(lagrect) and not missing(invt) and not missing(laginvt)
             and not missing(curcd) and not missing(lagcurcd) and curcd ne lagcurcd) as opcycle_cur_mismatches
  from rawacct;
quit;
title;

/* Map fiscal SICH to FF48 and retain a dated primary CRSP common-share link. */
proc sql;
  create table ann_ind as
  select a.*,m.ff48
  from rawacct as a left join sicmap as m
    on int(a.sich)>=m.siclo and int(a.sich)<=m.sichi;
  create table link_cand as
  select a.gvkey,a.datadate,a.fyear,l.lpermno,l.lpermco,l.linkprim,l.linktype,l.usedflag
  from ann_ind as a inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey
   and (l.linkdt<=a.datadate or l.linkdt in (.,.B))
   and (l.linkenddt>=a.datadate or l.linkenddt in (.,.E))
  where l.linktype in ('LC','LU') and l.linkprim in ('P','C') and not missing(l.lpermno);
  create table link_n as
  select gvkey,datadate,fyear,count(distinct lpermno) as npermno,
         count(distinct lpermco) as npermco,
         min(lpermno) as permno,min(lpermco) as permco
  from link_cand group by gvkey,datadate,fyear;
  create table ann_link0 as
  select a.*,n.permno,n.permco,n.npermno,n.npermco
  from ann_ind as a left join link_n as n
    on a.gvkey=n.gvkey and a.datadate=n.datadate and a.fyear=n.fyear;
  create table name_n as
  select a.gvkey,a.datadate,a.fyear,count(distinct d.permno) as nname,
         count(distinct d.shrcd) as nshrcd,count(distinct d.exchcd) as nexch,
         min(d.shrcd) as shrcd,min(d.exchcd) as exchcd,min(d.siccd) as siccd
  from ann_link0 as a left join crsp.dsenames as d
    on a.permno=d.permno
   and (d.namedt<=a.datadate or d.namedt in (.,.B))
   and (d.nameendt>=a.datadate or d.nameendt in (.,.E))
  group by a.gvkey,a.datadate,a.fyear;
  create table ann_link as
  select a.*,n.nname,n.nshrcd,n.nexch,n.shrcd,n.exchcd,n.siccd
  from ann_link0 as a left join name_n as n
    on a.gvkey=n.gvkey and a.datadate=n.datadate and a.fyear=n.fyear;
quit;

proc sql;
  title 'Dated CCM and CRSP common-share support';
  select fyear,count(*) as annual_rows,
         sum(not missing(npermno)) as with_ccm,
         sum(npermno=1) as unique_ccm,
         sum(npermno>1) as ambiguous_ccm,
         sum(npermno=1 and nname=1 and shrcd in (10,11) and exchcd in (1,2,3)) as listed_common
  from ann_link group by fyear order by fyear;
quit;
title;
proc sql;
  title 'Eq. (6) listed-firm currency-size support';
  select curcd,count(*) as listed_firm_years,
         sum(not missing(at_usd) and at_usd>0) as usd_size_rows,
         sum(missing(at_usd) or at_usd<=0) as missing_usd_size_rows
  from ann_link
  where fyear between 1993 and 2008 and npermno=1 and nname=1
    and shrcd in (10,11) and exchcd in (1,2,3)
    and not missing(ff48) and (sich<6000 or sich>6999)
  group by curcd order by curcd;
quit;
title;

/* Create adjacent CFO scalars for Eq. 5 using continuous fiscal years. */
proc sql;
  create table eq5x as
  select a.gvkey,a.datadate,a.fyear,a.ff48,a.permno,a.sich,a.tca_s,a.drev_s,a.ppe_s,
         a.cfo_s,b.cfo_s as cfo_s_lag,c.cfo_s as cfo_s_lead
  from ann_link as a
  left join ann_link as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  left join ann_link as c on a.gvkey=c.gvkey and c.fyear=a.fyear+1
  where a.fyear>=1988 and a.fyear<=2008 and a.npermno=1 and a.nname=1
    and a.shrcd in (10,11) and a.exchcd in (1,2,3)
    and not missing(a.ff48) and (a.sich<6000 or a.sich>6999)
    and not missing(a.tca_s) and not missing(a.cfo_s) and not missing(a.drev_s)
    and not missing(a.ppe_s);
quit;

proc sql;
  create table n5x as
  select fyear,ff48,count(*) as n5
  from eq5x where not missing(cfo_s_lag) and not missing(cfo_s_lead)
  group by fyear,ff48;
  create table eq5fit2 as
  select a.* from eq5x as a inner join n5x as b
    on a.fyear=b.fyear and a.ff48=b.ff48
  where b.n5>=20 and not missing(a.cfo_s_lag) and not missing(a.cfo_s_lead);
  title 'Eq. 5 complete industry-year fit counts';
  select min(fyear) as first_year,max(fyear) as last_year,
         count(*) as firm_years,count(distinct cats(fyear,'|',ff48)) as industry_years
  from eq5fit2;
  select fyear,count(*) as industry_years,sum(n5>=20) as groups_ge20
  from n5x group by fyear order by fyear;
quit;
proc sort data=eq5fit2 out=eq5sort2;
  by fyear ff48;
run;
ods select none;
proc reg data=eq5sort2 noprint;
  by fyear ff48;
  model tca_s=cfo_s_lag cfo_s cfo_s_lead drev_s ppe_s;
  output out=eq5res r=resid;
quit;
ods select all;

/* Five exact residual years yield AQ. */
proc sql;
  create table aq5 as
  select a.gvkey,a.datadate,a.fyear,a.permno,a.ff48,
         count(b.fyear) as nres,std(b.resid) as aq
  from eq5res as a inner join eq5res as b
    on a.gvkey=b.gvkey and b.fyear>=a.fyear-4 and b.fyear<=a.fyear
  group by a.gvkey,a.datadate,a.fyear,a.permno,a.ff48
  having calculated nres=5;
quit;

/* Eq. (6) rolling innate factors, requiring ten actual consecutive fiscal years. */
proc sql;
  create table innbase as
  select a.gvkey,a.datadate,a.fyear,a.permno,a.permco,a.ff48,a.curcd,a.at_usd,a.cfo_s,a.sale_s,
         a.oper_cycle,a.oper_cycle_end,a.ib,a.ni,q.aq,
         count(b.fyear) as n10,count(b.cfo_s) as ncfo,count(b.sale_s) as nsale,
         sum(case when b.ib<0 then 1 else 0 end) as neg10,
         std(b.cfo_s) as sigcfo,std(b.sale_s) as sigsale
  from ann_link as a inner join rawacct as b
    on a.gvkey=b.gvkey and b.fyear>=a.fyear-9 and b.fyear<=a.fyear
  inner join aq5 as q on a.gvkey=q.gvkey and a.fyear=q.fyear
  where a.npermno=1 and a.nname=1 and a.shrcd in (10,11) and a.exchcd in (1,2,3)
    and not missing(a.ff48) and (a.sich<6000 or a.sich>6999)
  group by a.gvkey,a.datadate,a.fyear,a.permno,a.permco,a.ff48,a.curcd,a.at_usd,a.cfo_s,
           a.sale_s,a.oper_cycle,a.oper_cycle_end,a.ib,a.ni,q.aq
  having calculated n10=10 and calculated ncfo=10 and calculated nsale=10;
quit;

data innbase;
  set innbase;
  if at_usd>0 then size=log(at_usd);
  if not missing(aq) and not missing(size) and not missing(sigcfo)
     and not missing(sigsale) and not missing(oper_cycle) and not missing(neg10);
run;

proc sort data=innbase out=innsort;
  by fyear;
run;
proc means data=innsort noprint;
  by fyear;
  var aq size sigcfo sigsale oper_cycle oper_cycle_end neg10;
  output out=inncuts
    p1=aq_lo size_lo sigcfo_lo sigsale_lo op_lo opend_lo neg_lo
    p99=aq_hi size_hi sigcfo_hi sigsale_hi op_hi opend_hi neg_hi;
run;
data inncuts;
  set inncuts;
  drop _TYPE_ _FREQ_;
run;
data innwin;
  merge innsort(in=a) inncuts;
  by fyear;
  if a;
  aqw=min(max(aq,aq_lo),aq_hi);
  sizew=min(max(size,size_lo),size_hi);
  cfo_w=min(max(sigcfo,sigcfo_lo),sigcfo_hi);
  sale_w=min(max(sigsale,sigsale_lo),sigsale_hi);
  op_w=min(max(oper_cycle,op_lo),op_hi);
  opend_w=min(max(oper_cycle_end,opend_lo),opend_hi);
  neg_w=min(max(neg10,neg_lo),neg_hi);
run;
proc sql;
  create table n6_opend as
  select fyear,ff48,count(*) as n6_opend
  from innwin where not missing(opend_w) group by fyear,ff48;
  create table innfit_opend as
  select a.* from innwin as a inner join n6_opend as b
    on a.fyear=b.fyear and a.ff48=b.ff48
  where b.n6_opend>=7 and not missing(a.opend_w);
  title 'Eq. (6) ending-inventory operating-cycle alternative';
  select min(fyear) as first_year,max(fyear) as last_year,
         count(*) as firm_years,count(distinct cats(fyear,'|',ff48)) as industry_years
  from innfit_opend;
  select fyear,count(*) as industry_years,sum(n6_opend>=7) as groups_ge7
  from n6_opend group by fyear order by fyear;
quit;
title;

proc sql;
  create table n6 as
  select fyear,ff48,count(*) as n6
  from innwin group by fyear,ff48;
  create table innfit as
  select a.* from innwin as a inner join n6 as b
    on a.fyear=b.fyear and a.ff48=b.ff48
  where b.n6>=7;
  title 'Eq. 6 complete industry-year fit counts';
  select min(fyear) as first_year,max(fyear) as last_year,
         count(*) as firm_years,count(distinct cats(fyear,'|',ff48)) as industry_years
  from innfit;
  select fyear,count(*) as industries,sum(n6>=7) as groups_ge7
  from n6 group by fyear order by fyear;
quit;
title;
proc sort data=innfit out=innfit_s;
  by fyear ff48;
run;
ods select none;
proc reg data=innfit_s noprint;
  by fyear ff48;
  model aqw=sizew cfo_w sale_w op_w neg_w;
  output out=aqparts p=innate_aq r=discaq;
quit;
proc sort data=innfit_opend out=innfit_opend_s;
  by fyear ff48;
run;
ods select none;
proc reg data=innfit_opend_s noprint;
  by fyear ff48;
  model aqw=sizew cfo_w sale_w opend_w neg_w;
  output out=aqparts_opend p=innate_opend r=discaq_opend;
quit;
ods select all;
ods select all;

/* Monthly FF factors (percent units) are converted to decimal returns. */
data ffm(keep=month rf smb hml mktrf);
  infile ffzip lrecl=512 truncover;
  length line $512 tok $24;
  input;
  line=_infile_;
  tok=strip(scan(line,1,','));
  yymm=input(tok,?? best12.);
  if yymm>=199401 and yymm<=200906 then do;
    month=mdy(mod(yymm,100),1,int(yymm/100));
    mktrf=input(strip(scan(line,2,',')),best32.)/100;
    smb=input(strip(scan(line,3,',')),best32.)/100;
    hml=input(strip(scan(line,4,',')),best32.)/100;
    rf=input(strip(scan(line,5,',')),best32.)/100;
    output;
  end;
  format month date9.;
run;

data msf;
  set crsp.msf(keep=permno permco date ret retx hexcd);
  if date>='01jan1994'd and date<='30jun2009'd;
  month=intnx('month',date,0,'b');
  calyear=year(date);
  format date month date9.;
run;

proc sql;
  create table msf_month_n as
  select permno,month,count(*) as nrows from msf group by permno,month;
  title 'CRSP monthly return key uniqueness';
  select count(*) as permno_months,sum(nrows>1) as duplicated_permno_months,
         max(nrows) as maximum_rows_per_permno_month
  from msf_month_n;
quit;
title;

/* Retain one unambiguous dated common-share row per PERMNO-month. */
proc sql;
  create table stocknames as
  select a.permno,a.date,a.month,a.calyear,a.ret,
         count(distinct b.permco) as n_permco,count(*) as n_name_rows,
         count(distinct b.shrcd) as n_shrcd,count(distinct b.exchcd) as n_exchcd,
         min(b.shrcd) as shrcd,min(b.exchcd) as exchcd
  from msf as a inner join crsp.dsenames as b
    on a.permno=b.permno
   and (b.namedt<=a.date or b.namedt in (.,.B))
   and (b.nameendt>=a.date or b.nameendt in (.,.E))
  where not missing(a.ret)
  group by a.permno,a.date,a.month,a.calyear,a.ret
  having calculated n_permco=1 and calculated n_shrcd=1 and calculated n_exchcd=1;
  create table stock1 as
  select a.*,f.rf,f.smb,f.hml,f.mktrf,b.vwretd,b.vwretd-f.rf as market_ex,
         n.nrows as n_permno_month_rows
  from stocknames as a
  inner join msf_month_n as n on a.permno=n.permno and a.month=n.month
  left join ffm as f on a.month=f.month
  left join crsp.msi as b on a.month=intnx('month',b.date,0,'b')
  where a.shrcd in (10,11) and a.exchcd in (1,2,3) and n.nrows=1;
  create table stock0 as select * from stock1 where not missing(rf) and not missing(ret);
  title 'Date-valid portfolio universe uniqueness';
  select count(*) as portfolio_rows,
         count(distinct cats(permno,'|',put(month,yymmddn8.))) as unique_permno_months,
         sum(n_permno_month_rows>1) as source_duplicate_keys
  from stock0;
quit;
title;

/* Winsorize returns before portfolio formation, using the same common-share universe. */
proc sort data=stock0 out=stock_s;
  by month;
run;
proc means data=stock_s noprint;
  by month;
  var ret;
  output out=retcut p1=ret_lo p99=ret_hi;
run;
data stockw;
  merge stock_s(in=a) retcut;
  by month;
  if a;
  ret_w=min(max(ret,ret_lo),ret_hi);
  exret=ret_w-rf;
run;
proc sql;
  create table msi as
  select intnx('month',date,0,'b') as month format=date9.,vwretd
  from crsp.msi where date>='01jan1994'd and date<='30jun2009'd;
quit;

/* Firm-specific fiscal-year periods are the primary portfolio timing. */
proc sql;
  create table scores as
  select a.gvkey,a.permno,a.fyear,a.datadate,a.aq,b.discaq,b.innate_aq,
         e.discaq_opend,e.innate_opend
  from aq5 as a left join aqparts as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear
  left join aqparts_opend as e
    on a.gvkey=e.gvkey and a.fyear=e.fyear;
quit;
data scores;
  set scores;
  date_start=intnx('month',datadate,1,'b');
  date_end=intnx('month',datadate,12,'b');
  lag6_start=intnx('month',datadate,7,'b');
  lag6_end=intnx('month',datadate,18,'b');
  format date_start date_end lag6_start lag6_end date9.;
run;

%macro make_spread(metric=,tag=,timing=);
proc sql;
  %if &timing=actual %then %do;
    create table &tag._cand as
    select s.permno,s.month,s.ret_w,s.rf,s.exret,q.gvkey,q.fyear,q.datadate as score_date,
           q.&metric as score
    from stockw as s inner join scores as q
      on s.permno=q.permno and s.month between q.date_start and q.date_end
    where not missing(q.&metric);
  %end;
  %else %if &timing=lag6 %then %do;
    create table &tag._cand as
    select s.permno,s.month,s.ret_w,s.rf,s.exret,q.gvkey,q.fyear,q.datadate as score_date,
           q.&metric as score
    from stockw as s inner join scores as q
      on s.permno=q.permno and s.month between q.lag6_start and q.lag6_end
    where not missing(q.&metric);
  %end;
  %else %do;
    create table &tag._cand as
    select s.permno,s.month,s.ret_w,s.rf,s.exret,q.gvkey,q.fyear,q.datadate as score_date,
           q.&metric as score
    from stockw as s inner join scores as q
      on s.permno=q.permno and q.fyear=year(s.month)-1
    where not missing(q.&metric);
  %end;
  create table &tag._maxdate as
  select permno,month,max(score_date) as score_date
  from &tag._cand group by permno,month;
  create table &tag._topcand as
  select a.* from &tag._cand as a inner join &tag._maxdate as b
    on a.permno=b.permno and a.month=b.month and a.score_date=b.score_date;
  create table &tag._topn as
  select permno,month,count(distinct gvkey) as n_gvkey
  from &tag._topcand group by permno,month;
  create table &tag._latest as
  select a.* from &tag._topcand as a inner join &tag._topn as b
    on a.permno=b.permno and a.month=b.month
  where b.n_gvkey=1;
quit;
proc sort data=&tag._latest out=&tag._sort;
  by month;
run;
proc rank data=&tag._sort out=&tag._rank groups=5;
  by month;
  var score;
  ranks quintile;
run;
proc sql;
  create table &tag._qmeans as
  select month,quintile,mean(exret) as q_exret,count(*) as n
  from &tag._rank where not missing(quintile)
  group by month,quintile;
  create table &tag._spread as
  select month,
    mean(case when quintile in (3,4) then q_exret else . end) as high_q,
    mean(case when quintile in (0,1) then q_exret else . end) as low_q,
    sum(case when quintile in (3,4) then q_exret*n else 0 end)
      /sum(case when quintile in (3,4) then n else 0 end) as high_pool,
    sum(case when quintile in (0,1) then q_exret*n else 0 end)
      /sum(case when quintile in (0,1) then n else 0 end) as low_pool,
    count(distinct quintile) as observed_quintiles,
    sum(n) as scored_stocks
  from &tag._qmeans group by month;
quit;
%mend;

%make_spread(metric=aq,tag=aq_date,timing=actual);
%make_spread(metric=discaq,tag=disc_date,timing=actual);
%make_spread(metric=innate_aq,tag=inn_date,timing=actual);
%make_spread(metric=discaq_opend,tag=disc_opend,timing=actual);
%make_spread(metric=innate_opend,tag=inn_opend,timing=actual);
%make_spread(metric=aq,tag=aq_lag6,timing=lag6);
%make_spread(metric=discaq,tag=disc_lag6,timing=lag6);
%make_spread(metric=innate_aq,tag=inn_lag6,timing=lag6);
%make_spread(metric=aq,tag=aq_cal,timing=calendar);
%make_spread(metric=discaq,tag=disc_cal,timing=calendar);
%make_spread(metric=innate_aq,tag=inn_cal,timing=calendar);

proc sort data=ffm; by month; run;
proc sort data=msi; by month; run;
proc sort data=aq_date_spread; by month; run;
proc sort data=disc_date_spread; by month; run;
proc sort data=inn_date_spread; by month; run;
proc sort data=disc_opend_spread; by month; run;
proc sort data=inn_opend_spread; by month; run;
proc sort data=aq_lag6_spread; by month; run;
proc sort data=disc_lag6_spread; by month; run;
proc sort data=inn_lag6_spread; by month; run;
proc sort data=aq_cal_spread; by month; run;
proc sort data=disc_cal_spread; by month; run;
proc sort data=inn_cal_spread; by month; run;
data riskfac;
  merge ffm(in=a) msi
        aq_date_spread(rename=(high_q=aq_hi low_q=aq_lo high_pool=aq_hi_pool low_pool=aq_lo_pool scored_stocks=n_aq))
        disc_date_spread(rename=(high_q=disc_hi low_q=disc_lo high_pool=disc_hi_pool low_pool=disc_lo_pool scored_stocks=n_disc))
        inn_date_spread(rename=(high_q=inn_hi low_q=inn_lo high_pool=inn_hi_pool low_pool=inn_lo_pool scored_stocks=n_inn))
        disc_opend_spread(drop=observed_quintiles scored_stocks rename=(high_q=disc_hi_opend low_q=disc_lo_opend high_pool=disc_hi_opend_pool low_pool=disc_lo_opend_pool))
        inn_opend_spread(drop=observed_quintiles scored_stocks rename=(high_q=inn_hi_opend low_q=inn_lo_opend high_pool=inn_hi_opend_pool low_pool=inn_lo_opend_pool))
        aq_lag6_spread(drop=observed_quintiles scored_stocks rename=(high_q=aq_hi6 low_q=aq_lo6 high_pool=aq_hi6_pool low_pool=aq_lo6_pool))
        disc_lag6_spread(drop=observed_quintiles scored_stocks rename=(high_q=disc_hi6 low_q=disc_lo6 high_pool=disc_hi6_pool low_pool=disc_lo6_pool))
        inn_lag6_spread(drop=observed_quintiles scored_stocks rename=(high_q=inn_hi6 low_q=inn_lo6 high_pool=inn_hi6_pool low_pool=inn_lo6_pool))
        aq_cal_spread(drop=observed_quintiles scored_stocks rename=(high_q=aq_hi_cal low_q=aq_lo_cal high_pool=aq_hi_cal_pool low_pool=aq_lo_cal_pool))
        disc_cal_spread(drop=observed_quintiles scored_stocks rename=(high_q=disc_hi_cal low_q=disc_lo_cal high_pool=disc_hi_cal_pool low_pool=disc_lo_cal_pool))
        inn_cal_spread(drop=observed_quintiles scored_stocks rename=(high_q=inn_hi_cal low_q=inn_lo_cal high_pool=inn_hi_cal_pool low_pool=inn_lo_cal_pool));
  by month;
  if a;
  aqir=aq_hi-aq_lo;
  discir=disc_hi-disc_lo;
  innateir=inn_hi-inn_lo;
  discir_opend=disc_hi_opend-disc_lo_opend;
  innateir_opend=inn_hi_opend-inn_lo_opend;
  aqir_pool=aq_hi_pool-aq_lo_pool;
  discir_pool=disc_hi_pool-disc_lo_pool;
  innateir_pool=inn_hi_pool-inn_lo_pool;
  aqir_lag6=aq_hi6-aq_lo6;
  discir_lag6=disc_hi6-disc_lo6;
  innateir_lag6=inn_hi6-inn_lo6;
  aqir_lag6_pool=aq_hi6_pool-aq_lo6_pool;
  discir_lag6_pool=disc_hi6_pool-disc_lo6_pool;
  innateir_lag6_pool=inn_hi6_pool-inn_lo6_pool;
  aqir_cal=aq_hi_cal-aq_lo_cal;
  discir_cal=disc_hi_cal-disc_lo_cal;
  innateir_cal=inn_hi_cal-inn_lo_cal;
  aqir_cal_pool=aq_hi_cal_pool-aq_lo_cal_pool;
  discir_cal_pool=disc_hi_cal_pool-disc_lo_cal_pool;
  innateir_cal_pool=inn_hi_cal_pool-inn_lo_cal_pool;
  market_ex=vwretd-rf;
  format month date9.;
run;
proc sql;
  title 'Monthly factor coverage and units';
  select year(month) as calyear,count(*) as months,
         sum(not missing(vwretd)) as market_months,
         sum(not missing(smb) and not missing(hml) and not missing(rf)) as ff_months,
         sum(not missing(discir)) as discir_months,
         sum(not missing(innateir)) as innateir_months,
         sum(not missing(discir_lag6)) as lag6_discir_months,
         sum(not missing(discir_cal)) as calendar_discir_months,
         sum(not missing(discir_opend)) as ending_inventory_discir_months,
         mean(abs(discir-discir_pool)) as mean_abs_disc_quintile_pool_gap,
         max(abs(discir-discir_pool)) as max_abs_disc_quintile_pool_gap,
         mean(vwretd) as mean_crsp_vwretd,mean(rf) as mean_rf
  from riskfac group by calculated calyear order by calculated calyear;
quit;
title;

proc sql;
  title 'Monthly portfolio rank coverage and pooling diagnostic';
  select min(observed_quintiles) as minimum_quintiles,
         max(observed_quintiles) as maximum_quintiles,
         mean(abs(high_q-low_q-high_pool+low_pool)) as mean_abs_spread_gap,
         max(abs(high_q-low_q-high_pool+low_pool)) as max_abs_spread_gap
  from disc_date_spread;
quit;
title;

/* Event return coverage is screened before choosing repeated-event endpoints. */
proc sql;
  create table ev_ret as
  select e.event_id,e.ticker,e.market,e.event_date,e.event_month,e.permno,e.permco,
    sum(case when r.month>=intnx('month',e.event_month,-36,'b')
                  and r.month<intnx('month',e.event_month,0,'b') and not missing(r.ret) then 1 else 0 end) as npre,
    sum(case when r.month>=e.event_month and r.month<=intnx('month',e.event_month,36,'b')
                  and not missing(r.ret) then 1 else 0 end) as npost,
    sum(case when r.month>=intnx('month',e.event_month,-36,'b')
                  and r.month<=intnx('month',e.event_month,36,'b') and not missing(r.ret) then 1 else 0 end) as nall
  from event_h1 as e left join msf as r on e.permno=r.permno
  group by e.event_id,e.ticker,e.market,e.event_date,e.event_month,e.permno,e.permco;
  create table eligible_event as
  select * from ev_ret where npre=36 and npost=37 and nall=73;
  create table firm_span as
  select permno,min(permco) as permco,count(distinct permco) as n_permco,
         min(event_month) as first_event,max(event_month) as last_event,
         count(*) as n_events
  from eligible_event group by permno;
  create table firm_span_original as
  select permno,min(event_month) as original_first_event,
         max(event_month) as original_last_event,count(*) as original_n_events
  from eligible_event
  where event_month<=intnx('month',input("&original_end",yymmdd10.),0,'b')
  group by permno;
  title 'GAO event-window attrition';
  select count(*) as events_requested_period,
         sum(npre=36 and npost=37 and nall=73) as full_return_events,
         count(distinct permno) as linked_securities
  from ev_ret;
  select count(*) as final_firms,sum(n_events>1) as firms_with_repeats,
         sum(n_events) as retained_events
  from firm_span;
quit;
title;

proc sort data=firm_span; by permno; run;
proc sort data=firm_span_original; by permno; run;
data event_panel0;
  merge firm_span(in=a) firm_span_original;
  by permno;
  if a;
  do event_month=-36 to 36;
    if event_month<0 then cal_month=intnx('month',first_event,event_month,'b');
    else if event_month=0 then cal_month=first_event;
    else cal_month=intnx('month',last_event,event_month,'b');
    post=(event_month>=0);
    output;
  end;
  format first_event last_event original_first_event original_last_event cal_month date9.;
run;
proc sql;
  title 'Repeated-event calendar-month sequence checks';
  select count(*) as firms,
         sum(nseq=73 and ncal=73) as firms_with_73_unique_months,
         sum(nseq ne 73 or ncal ne 73) as sequence_exceptions
  from (select permno,count(*) as nseq,count(distinct cal_month) as ncal
        from event_panel0 group by permno) as q;
  select sum(n_permco>1) as securities_with_permco_changes,
         max(n_events) as maximum_events_per_permno
  from firm_span;
quit;
title;
proc sql;
  create table reg0 as
  select a.permno,a.permco,a.n_events,a.first_event,a.last_event,
         a.original_first_event,a.original_last_event,a.original_n_events,
         a.event_month,a.cal_month,a.post,
         b.ret,b.retx,b.hexcd,
         f.rf,f.smb,f.hml,f.discir,f.innateir,f.market_ex,f.vwretd,
         f.aqir,f.n_disc,f.n_inn,
         f.discir_lag6,f.innateir_lag6,f.discir_cal,f.innateir_cal,
         f.discir_opend,f.innateir_opend,
         f.discir_pool,f.innateir_pool,f.discir_lag6_pool,f.innateir_lag6_pool,
         f.discir_cal_pool,f.innateir_cal_pool
  from event_panel0 as a
  left join msf as b on a.permno=b.permno and a.cal_month=b.month
  left join riskfac as f on a.cal_month=f.month;
quit;
data out.reg;
  set reg0;
  y=ret-rf;
  if not missing(market_ex) then mkt=market_ex;
  d_mkt=post*mkt;
  d_smb=post*smb;
  d_hml=post*hml;
  d_disc=post*discir;
  d_inn=post*innateir;
  d_disc_lag6=post*discir_lag6;
  d_inn_lag6=post*innateir_lag6;
  d_disc_cal=post*discir_cal;
  d_inn_cal=post*innateir_cal;
  d_disc_opend=post*discir_opend;
  d_inn_opend=post*innateir_opend;
  complete=cmiss(y,mkt,smb,hml,discir,innateir)=0;
  format first_event last_event original_first_event original_last_event cal_month date9.;
run;

proc sql;
  title 'Final event-time panel checks';
  select count(*) as firm_month_rows,count(distinct permno) as firms,
         count(distinct event_month) as event_months,
         sum(complete=1) as complete_factor_rows,
         sum(missing(ret)) as missing_returns,
         sum(missing(mkt)) as missing_market,
         sum(missing(discir)) as missing_discir,
         sum(missing(innateir)) as missing_innateir
  from out.reg;
  select event_month,count(*) as firms,
         sum(complete=1) as complete_rows
  from out.reg group by event_month order by event_month;
quit;
title;

proc means data=out.reg n mean std p1 p50 p99;
  var y mkt smb hml discir innateir;
  title 'Final analysis variables, decimal monthly returns';
run;
title;

proc datasets library=work nolist;
         delete eq5x n5x eq5fit2 eq5sort2 eq5res aq5 innbase innsort inncuts innwin n6 innfit innfit_s aqparts
         ffm msf msf_month_n stocknames stock0 stock1 stock_s retcut stockw msi scores
         aq_date_cand aq_date_maxdate aq_date_topcand aq_date_topn aq_date_latest aq_date_sort aq_date_rank aq_date_qmeans aq_date_spread
         disc_date_cand disc_date_maxdate disc_date_topcand disc_date_topn disc_date_latest disc_date_sort disc_date_rank disc_date_qmeans disc_date_spread
         inn_date_cand inn_date_maxdate inn_date_topcand inn_date_topn inn_date_latest inn_date_sort inn_date_rank inn_date_qmeans inn_date_spread
         aq_lag6_cand aq_lag6_maxdate aq_lag6_topcand aq_lag6_topn aq_lag6_latest aq_lag6_sort aq_lag6_rank aq_lag6_qmeans aq_lag6_spread
         disc_lag6_cand disc_lag6_maxdate disc_lag6_topcand disc_lag6_topn disc_lag6_latest disc_lag6_sort disc_lag6_rank disc_lag6_qmeans disc_lag6_spread
         inn_lag6_cand inn_lag6_maxdate inn_lag6_topcand inn_lag6_topn inn_lag6_latest inn_lag6_sort inn_lag6_rank inn_lag6_qmeans inn_lag6_spread
         aq_cal_cand aq_cal_maxdate aq_cal_topcand aq_cal_topn aq_cal_latest aq_cal_sort aq_cal_rank aq_cal_qmeans aq_cal_spread
         disc_cal_cand disc_cal_maxdate disc_cal_topcand disc_cal_topn disc_cal_latest disc_cal_sort disc_cal_rank disc_cal_qmeans disc_cal_spread
         inn_cal_cand inn_cal_maxdate inn_cal_topcand inn_cal_topn inn_cal_latest inn_cal_sort inn_cal_rank inn_cal_qmeans inn_cal_spread
         riskfac event_h1 evkey names mt ms tc sc event_link ev_ret eligible_event firm_span firm_span_original event_panel0 reg0;
quit;
