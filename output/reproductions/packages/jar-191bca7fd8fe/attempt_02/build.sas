options errorabend nodate nonumber fullstimer;

libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname dsn "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname wsl "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

%macro chkfile(v);
  %local p;
  %let p=%sysget(&v);
  %if %sysfunc(fileexist("&p")) ne 1 %then %do;
    %put ERROR: An assigned local source file is not present.;
    %abort cancel;
  %end;
%mend;

/* Normalize names in two stages: uppercase before any character filtering,
   then remove only a terminal corporate form that is a separate token. */
%macro normname(src,dst);
  &dst=upcase(compbl(prxchange('s/[^A-Z0-9]+/ /o',-1,
                                  upcase(strip(&src)))));
  &dst=prxchange('s/ +(LIMITED|LTD|PLC|INCORPORATED|INC|CORPORATION|CORP|GMBH|A *G|B *V|N *V|S *A|S *E)$//o',
                 1,strip(&dst));
  &dst=prxchange('s/[^A-Z0-9]//o',-1,upcase(strip(&dst)));
%mend;

data _null_;
  length raw $80 expected $40 name_key $200;
  length errors tested 8;
  errors=0;
  tested=2;
  raw='Synthetic Sample North Shore Ltd';
  expected='SYNTHETICSAMPLENORTHSHORE';
  %normname(raw,name_key);
  if name_key ne expected then errors+1;
  raw='Synthetic Example FirmQuest AG';
  expected='SYNTHETICEXAMPLEFIRMQUEST';
  %normname(raw,name_key);
  if name_key ne expected then errors+1;
  if errors then do;
    putlog 'ERROR: Name normalization aggregate test failed (' errors '/' tested ').';
    abort cancel;
  end;
  putlog 'Name normalization aggregate test passed (' tested 'synthetic assertions).';
run;

%chkfile(ACCTREPL_INPUT_1);
%chkfile(ACCTREPL_INPUT_2);
%chkfile(ACCTREPL_INPUT_3);
%chkfile(ACCTREPL_INPUT_4);
%chkfile(ACCTREPL_INPUT_5);
%chkfile(ACCTREPL_INPUT_6);
%chkfile(ACCTREPL_INPUT_7);

filename pyv pipe "python3 --version";
data _null_;
  infile pyv lrecl=32767 truncover;
  input pyline $char32767.;
  putlog "Python child: " pyline;
run;
filename pyv clear;

filename pyp pipe "python3 scripts/parse_sec_inputs.py --pilot";
data _null_;
  infile pyp lrecl=32767 truncover;
  input pyline $char32767.;
  putlog "SEC parser pilot: " pyline;
run;
filename pyp clear;

%macro ckpilot;
  %if %sysfunc(fileexist("data/sec_pilot.ok")) ne 1 %then %do;
    %put ERROR: The SEC parser pilot did not complete.;
    %abort cancel;
  %end;
%mend;
%ckpilot;

filename secmap "data/sec_filing_map.tsv";
data _null_;
  if fexist('secmap') then rc=fdelete('secmap');
run;
filename secmap clear;

filename pyf pipe "python3 scripts/parse_sec_inputs.py";
data _null_;
  infile pyf lrecl=32767 truncover;
  input pyline $char32767.;
  putlog "SEC parser: " pyline;
run;
filename pyf clear;

data _null_;
  infile "data/sec_filing_map.tsv" dlm='09'x dsd firstobs=2 truncover
         lrecl=32767 encoding='utf-8' end=eof;
  input;
  n+1;
  if eof and n ne 4003 then do;
    putlog "ERROR: SEC filing map has an unexpected record count." n=;
    abort cancel;
  end;
run;

data work.sec0;
  length input_id $32 input_kind $8 accession $20 filed_char $10 form $24
         subject_role $20 subject_cik $10 subject_name $200 filer_cik $10
         filer_name $200 strong_doc_types $240 strong_input_ids $100
         legacy_case_key case_fixed_key name_key $200;
  infile "data/sec_filing_map.tsv" dlm='09'x dsd firstobs=2 truncover
         lrecl=32767 encoding='utf-8';
  input input_id :$32. input_kind :$8. accession :$20. filed_char :$10.
        form :$24. subject_role :$20. subject_cik :$10. subject_name :$200.
        filer_cik :$10. filer_name :$200. subject_count filer_count multi_flag
        strong_flag mention_flag sponsored_word_flag strong_doc_types :$240.
        strong_input_ids :$100.;
  filed_date=input(filed_char,yymmdd10.);
  format filed_date date9.;
  legacy_case_key=upcase(prxchange('s/[^A-Z0-9]//o',-1,strip(subject_name)));
  case_fixed_key=prxchange('s/[^A-Z0-9]//o',-1,upcase(strip(subject_name)));
  %normname(subject_name,name_key);
  if not missing(filed_date) and substr(upcase(strip(form)),1,3)='F-6';
run;

proc sql;
  title "Accepted SEC filing header and signal counts";
  select input_kind, form, count(*) as filings,
         sum(strong_flag) as explicit_unsponsored,
         sum(sponsored_word_flag) as sponsor_word_mentions,
         sum(multi_flag) as flagged_multiple_parties
  from work.sec0
  group by input_kind, form
  order by input_kind, form;
  select case
           when filed_date < '10oct2008'd then 'before rule date'
           when filed_date <= '31dec2009'd then '2008-10-10 through 2009'
           else 'after 2009'
         end as filing_window length=32,
         count(*) as filings, sum(strong_flag) as explicit_unsponsored,
         sum(sponsored_word_flag) as sponsor_word_mentions,
         sum(strong_flag and sponsored_word_flag) as both_text_signals
  from work.sec0
  group by calculated filing_window
  order by calculated filing_window;
  title "Strong filing name-key recovery from uppercase-first normalization";
  select input_kind, count(*) as strong_headers,
         sum(lengthn(legacy_case_key)<5) as legacy_short_keys,
         sum(lengthn(case_fixed_key)<5) as uppercase_first_short_keys,
         sum(lengthn(legacy_case_key)<5 and lengthn(case_fixed_key)>=5)
           as rescued_by_uppercase_first,
         sum(lengthn(name_key)<5) as final_short_keys
  from work.sec0
  where strong_flag=1
  group by input_kind
  order by input_kind;
  title "Strong header roles and multi-party filings";
  select subject_role, multi_flag, count(*) as strong_headers,
         sum(lengthn(name_key)>=5) as usable_name_keys
  from work.sec0
  where strong_flag=1
  group by subject_role, multi_flag
  order by subject_role, multi_flag;
  title "Observed filing-date support for documented adjacent windows";
  select case
           when filed_date between '01jan2006'd and '09oct2008'd
             then '2006-01-01 to 2008-10-09'
           when filed_date between '10oct2008'd and '04nov2010'd
             then '2008-10-10 to 2010-11-04'
           when filed_date between '05nov2010'd and '30nov2010'd
             then '2010-11-05 to 2010-11-30'
           else 'outside documented windows'
         end as support_window length=32,
         count(*) as filing_headers,
         sum(strong_flag) as explicit_unsponsored_headers
  from work.sec0
  group by calculated support_window
  order by calculated support_window;
  select min(filed_date) as earliest_header format=date9.,
         max(filed_date) as latest_header format=date9.,
         count(*) as accepted_headers
  from work.sec0;
quit;

data work.ann0;
  set ws.wrds_ws_funda(
    keep=code year_ freq item5350 item6006 item6008 item7210 item7220
         item7230 item7240 item2999 item3255 item7536
    where=(freq='A' and year_ between 2005 and 2009));
  if not missing(code) and not missing(item5350);
  fye_year=year(item5350);
  year_mismatch=(fye_year ne year_);
run;

proc sort data=work.ann0 out=work.ann1 noduprecs;
  by code year_ freq item5350 item6006 item6008 item7210 item7220
     item7230 item7240 item2999 item3255 item7536;
run;

proc sql;
  create table work.ann_cnt as
  select code, year_, count(*) as nrow
  from work.ann1
  group by code, year_;

  create table work.ann as
  select a.*
  from work.ann1 as a inner join work.ann_cnt as n
    on a.code=n.code and a.year_=n.year_
  where n.nrow=1;

  title "Annual Worldscope support and duplicate keys";
  select year_, count(*) as unique_firm_years,
         sum(not missing(item5350)) as dated_rows,
         sum(year_mismatch) as fye_year_mismatches,
         sum(not missing(item7230)) as assets_rows,
         sum(not missing(item7210)) as market_cap_rows,
         sum(not missing(item7220)) as equity_rows,
         sum(not missing(item7240)) as sales_rows
  from work.ann
  group by year_
  order by year_;
  select year_, count(*) as conflicting_keys
  from work.ann_cnt
  where nrow>1
  group by year_
  order by year_;
quit;

data work.comp0;
  length country $160 name_l name_s $200;
  set ws.wrds_ws_company(
    keep=code freq item6001 item6003 item6026 item6027 item7021
    where=(freq='C'));
  country=upcase(compbl(strip(item6026)));
  country_id=item6027;
  sic2=floor(item7021/100);
  %normname(item6001,name_l);
  %normname(item6003,name_s);
  if not missing(code) and not missing(country_id) and country_id ne 840
     and sic2 ge 1 and sic2 le 99;
  keep code country country_id sic2 name_l name_s;
run;

proc sort data=work.comp0 out=work.comp1 noduprecs;
  by code country country_id sic2 name_l name_s;
run;

proc sql;
  create table work.comp_cnt as
  select code, count(*) as nrow
  from work.comp1
  group by code;

  create table work.comp as
  select c.code, c.country, c.country_id, c.sic2, c.name_l, c.name_s
  from work.comp1 as c inner join work.comp_cnt as n
    on c.code=n.code
  where n.nrow=1 and not missing(c.country_id) and c.country_id ne 840
        and not missing(c.sic2);

  title "Static Worldscope firm characteristics";
  select count(*) as eligible_nonus_codes,
         count(distinct country_id) as countries,
         count(distinct sic2) as industries
  from work.comp;
  select count(*) as ambiguous_or_missing_codes
  from work.comp_cnt
  where nrow ne 1;
quit;

data work.link0;
  set wsl.ds2ws_linktable(
    keep=code infocode coderank inforank startdate enddate dstype wstype
    where=(startdate le '30nov2010'd and
           (enddate ge '01jan2000'd or missing(enddate))));
  if upcase(strip(dstype))='EQ' and upcase(strip(wstype))='C';
run;

data work.dsn0;
  length cmpy_key qt_key $200;
  set dsn.wrds_ds_names(
    keep=infocode typecode isprimqt region cmpyctrycode dscmpyname dsqtname
         startdate enddate isin
    where=(startdate le '30nov2010'd and
           (enddate ge '01jan2000'd or missing(enddate))));
  %normname(dscmpyname,cmpy_key);
  %normname(dsqtname,qt_key);
run;

proc sql;
  create table work.home0 as
  select distinct a.code, a.year_, l.infocode, n.isin
  from work.ann as a inner join work.link0 as l
    on a.code=l.code
   and (missing(l.startdate) or a.item5350 ge l.startdate)
   and (missing(l.enddate) or a.item5350 le l.enddate)
  inner join work.dsn0 as n
    on l.infocode=n.infocode
   and (missing(n.startdate) or a.item5350 ge n.startdate)
   and (missing(n.enddate) or a.item5350 le n.enddate)
  where n.isprimqt=1 and upcase(strip(n.typecode))='EQ'
    and upcase(strip(n.region))=upcase(strip(n.cmpyctrycode))
    and not missing(n.isin) and upcase(strip(a.item6008))=upcase(strip(n.isin));

  create table work.home_cnt as
  select code, year_, count(distinct infocode) as n_info,
         count(distinct isin) as n_isin
  from work.home0
  group by code, year_;

  create table work.home as
  select h.code, h.year_
  from work.home_cnt as h
  where h.n_info=1 and h.n_isin=1;

  title "Annual home primary equity ISIN support";
  select year_, count(*) as matched_firm_years,
         count(distinct code) as distinct_firms
  from work.home
  group by year_
  order by year_;
  select year_, count(*) as ambiguous_security_keys
  from work.home_cnt
  where n_info ne 1 or n_isin ne 1
  group by year_
  order by year_;
quit;

data work.stk0;
  set ws.wrds_ws_stock(
    keep=code year_ freq item6006 item6008 item8002
    where=(freq='A' and year_ between 2007 and 2009));
  if not missing(code) and not missing(year_);
run;

proc sql;
  create table work.stkchk as
  select a.code, a.year_,
         max(case when not missing(s.item8002) then 1 else 0 end) as has_local_cap,
         max(case when not missing(a.item6008) and
                       upcase(strip(a.item6008))=upcase(strip(s.item6008))
                  then 1 else 0 end) as isin_agree
  from work.ann as a left join work.stk0 as s
    on a.code=s.code and a.year_=s.year_
  where a.year_ between 2007 and 2009
  group by a.code, a.year_;

  title "Worldscope annual versus stock identifier cross-check";
  select year_, count(*) as annual_rows,
         sum(has_local_cap) as rows_with_local_cap,
         sum(isin_agree) as rows_with_agreeing_isin
  from work.stkchk
  group by year_
  order by year_;

  create table work.stkcap as
  select code, year_, count(distinct item8002) as n_local_cap,
         min(item8002) as local_cap
  from work.stk0
  where not missing(item8002)
  group by code, year_;
quit;

proc sql;
  create table work.base0 as
  select a.code, a.year_, a.item5350 as fye format=date9.,
         c.country, c.country_id, c.sic2,
         a.item6006 as sedol, a.item6008 as isin,
         a.item7210 as mktcap, a.item7220 as bookeq,
         a.item7230 as assets, a.item7240 as sales,
         a.item2999 as assets_lc, a.item3255 as debt_lc,
         (a.item7230-a.item7220+a.item7210)/a.item7230 as q,
         case when a.item2999 gt 0 and a.item3255 ge 0
              then a.item3255/a.item2999+a.item7210/a.item7230
              else . end as q_debt
  from work.ann as a inner join work.comp as c
    on a.code=c.code
  inner join work.home as h
    on a.code=h.code and a.year_=h.year_
  where a.year_ between 2005 and 2009
    and a.item7230 ge 10000000 and a.item7210 gt 0
    and not missing(a.item7220) and not missing(a.item7230)
    and not missing(a.item7210);

  create table work.sal0 as
  select a.code, a.year_, a.item7240 as sales,
         case when a.item7240 gt 0 and b.item7240 gt 0 and c.item7240 gt 0
              then ((a.item7240/b.item7240-1)+(b.item7240/c.item7240-1))/2
              else . end as sales_growth
  from work.ann as a
  left join work.ann as b on a.code=b.code and b.year_=a.year_-1
  left join work.ann as c on a.code=c.code and c.year_=a.year_-2
  where a.year_ between 2007 and 2009;

  create table work.grpq as
  select country_id, sic2, year_, mean(q) as ciq, count(q) as n_q
  from work.base0
  where year_ between 2007 and 2009
  group by country_id, sic2, year_;

  create table work.panel_all as
  select b.code, b.year_, b.fye, b.country, b.country_id, b.sic2,
         b.isin, b.q, b.q_debt, g.ciq,
         case when g.ciq gt 0 then b.q/g.ciq else . end as relq,
         case when s.sales gt 0 then log(s.sales/1000000) else . end as logsales,
         s.sales_growth
  from work.base0 as b
  left join work.grpq as g
    on b.country_id=g.country_id and b.sic2=g.sic2 and b.year_=g.year_
  left join work.sal0 as s
    on b.code=s.code and b.year_=s.year_
  where b.year_ between 2007 and 2009;
quit;

data work.evt0;
  set work.sec0;
  if strong_flag=1 and multi_flag=0 and not missing(subject_cik)
     and lengthn(name_key) ge 5;
run;

proc sql;
  create table work.evt_ws_long0 as
  select distinct e.accession, e.filed_date, e.form, e.subject_role,
         e.subject_cik, e.subject_name, e.name_key, e.multi_flag,
         e.strong_doc_types, e.input_id, c.code
  from work.evt0 as e inner join work.comp as c
    on e.name_key=c.name_l and lengthn(c.name_l) ge 5;

  create table work.evt_ws_short0 as
  select distinct e.accession, e.filed_date, e.form, e.subject_role,
         e.subject_cik, e.subject_name, e.name_key, e.multi_flag,
         e.strong_doc_types, e.input_id, c.code
  from work.evt0 as e inner join work.comp as c
    on e.name_key=c.name_s and lengthn(c.name_s) ge 5;

  create table work.evt_ws_code0 as
  select distinct * from work.evt_ws_long0
  union
  select distinct * from work.evt_ws_short0;

  /* A static Worldscope-name hit still requires a dated active home EQ. */
  create table work.evt_ws_map0 as
  select distinct e.accession, e.filed_date, e.form, e.subject_role,
         e.subject_cik, e.subject_name, e.name_key, e.multi_flag,
         e.strong_doc_types, e.input_id, e.code
  from work.evt_ws_code0 as e
  inner join work.link0 as l
    on e.code=l.code
   and (missing(l.startdate) or e.filed_date ge l.startdate)
   and (missing(l.enddate) or e.filed_date le l.enddate)
  inner join work.dsn0 as n
    on l.infocode=n.infocode
   and (missing(n.startdate) or e.filed_date ge n.startdate)
   and (missing(n.enddate) or e.filed_date le n.enddate)
  where n.isprimqt=1 and upcase(strip(n.typecode))='EQ'
    and upcase(strip(n.region))=upcase(strip(n.cmpyctrycode));

  /* DS aliases retain the same InfoCode and validity intersection used for
     the exact name match; no unrelated active row for the same firm is used. */
  create table work.ds_alias0 as
  select distinct l.code, l.infocode, n.cmpy_key as alias_key length=200,
         max(l.startdate,n.startdate) as alias_start format=date9.,
         min(l.enddate,n.enddate) as alias_end format=date9.
  from work.link0 as l inner join work.dsn0 as n
    on l.infocode=n.infocode
  where n.isprimqt=1 and upcase(strip(n.typecode))='EQ'
    and upcase(strip(n.region))=upcase(strip(n.cmpyctrycode))
    and lengthn(n.cmpy_key) ge 5
    and (missing(l.startdate) or missing(l.enddate) or l.startdate le l.enddate)
    and (missing(n.startdate) or missing(n.enddate) or n.startdate le n.enddate)
    and (missing(l.startdate) or missing(n.enddate) or l.startdate le n.enddate)
    and (missing(n.startdate) or missing(l.enddate) or n.startdate le l.enddate)
  union
  select distinct l.code, l.infocode, n.qt_key as alias_key length=200,
         max(l.startdate,n.startdate) as alias_start format=date9.,
         min(l.enddate,n.enddate) as alias_end format=date9.
  from work.link0 as l inner join work.dsn0 as n
    on l.infocode=n.infocode
  where n.isprimqt=1 and upcase(strip(n.typecode))='EQ'
    and upcase(strip(n.region))=upcase(strip(n.cmpyctrycode))
    and lengthn(n.qt_key) ge 5
    and (missing(l.startdate) or missing(l.enddate) or l.startdate le l.enddate)
    and (missing(n.startdate) or missing(n.enddate) or n.startdate le n.enddate)
    and (missing(l.startdate) or missing(n.enddate) or l.startdate le n.enddate)
    and (missing(n.startdate) or missing(l.enddate) or n.startdate le l.enddate);

  create table work.evt_ds_map0 as
  select distinct e.accession, e.filed_date, e.form, e.subject_role,
         e.subject_cik, e.subject_name, e.name_key, e.multi_flag,
         e.strong_doc_types, e.input_id, d.code
  from work.evt0 as e inner join work.ds_alias0 as d
    on e.name_key=d.alias_key
   and (missing(d.alias_start) or e.filed_date ge d.alias_start)
   and (missing(d.alias_end) or e.filed_date le d.alias_end);

  create table work.evt_map0 as
  select distinct * from work.evt_ws_map0
  union
  select distinct * from work.evt_ds_map0;

  title "Exact-name-first and dated home-primary event map stages";
  select count(distinct accession) as long_name_accessions,
         count(distinct code) as long_name_codes
  from work.evt_ws_long0;
  select count(distinct accession) as short_name_accessions,
         count(distinct code) as short_name_codes
  from work.evt_ws_short0;
  select count(distinct accession) as dated_ws_name_accessions,
         count(distinct code) as dated_ws_name_codes
  from work.evt_ws_map0;
  select count(distinct accession) as dated_ds_name_accessions,
         count(distinct code) as dated_ds_name_codes
  from work.evt_ds_map0;
  select count(distinct accession) as mapped_accessions,
         count(distinct code) as mapped_worldscope_codes
  from work.evt_map0;

  create table work.evt_n as
  select accession, count(distinct code) as n_code
  from work.evt_map0
  group by accession;

  create table work.evt_map as
  select distinct m.accession, m.filed_date, m.form, m.subject_role,
         m.subject_cik, m.subject_name, m.name_key, m.multi_flag,
         m.strong_doc_types, m.input_id, m.code
  from work.evt_map0 as m inner join work.evt_n as n
    on m.accession=n.accession
  where n.n_code=1;

  create table work.evt_firm as
  select code,
         min(case when filed_date lt '10oct2008'd then filed_date else . end)
           as prior_evt format=date9.,
         min(case when filed_date ge '10oct2008'd and
                       filed_date le '31dec2009'd and
                       upcase(strip(form)) in ('F-6','F-6EF') and multi_flag=0
                  then filed_date else . end) as new_evt format=date9.,
         min(case when filed_date ge '01jan2006'd and
                       filed_date le '09oct2008'd and
                       upcase(strip(form)) in ('F-6','F-6EF') and multi_flag=0
                  then filed_date else . end) as event_0608 format=date9.,
         min(case when filed_date ge '10oct2008'd and
                       filed_date le '04nov2010'd and
                       upcase(strip(form)) in ('F-6','F-6EF') and multi_flag=0
                  then filed_date else . end) as event_0810 format=date9.
  from work.evt_map
  group by code;

  title "SEC event mapping and identity diagnostics";
  select count(distinct accession) as explicit_unsponsored_accessions,
         count(distinct code) as mapped_worldscope_codes
  from work.evt_map;
  select m.subject_role,
         count(distinct m.accession) as mapped_accessions,
         count(distinct m.code) as mapped_worldscope_codes,
         count(distinct c.country_id) as represented_countries
  from work.evt_map as m inner join work.comp as c on m.code=c.code
  group by m.subject_role;
  select c.country_id, m.subject_role,
         count(distinct m.accession) as mapped_accessions,
         count(distinct m.code) as mapped_worldscope_codes
  from work.evt_map as m inner join work.comp as c on m.code=c.code
  group by c.country_id, m.subject_role
  order by c.country_id, m.subject_role;
  select count(*) as ambiguous_filing_count
  from work.evt_n
  where n_code ne 1;
  select count(*) as mapped_firms,
         sum(not missing(prior_evt)) as prior_events,
         sum(not missing(new_evt)) as new_post_rule_events,
         sum(not missing(event_0608)) as mapped_2006_08_window_events,
         sum(not missing(event_0810)) as mapped_2008_10_window_events,
         sum(not missing(prior_evt) and not missing(new_evt)) as both_periods
  from work.evt_firm;
  select n_code, count(*) as ambiguous_accessions
  from work.evt_n
  where n_code gt 1
  group by n_code
  order by n_code;
quit;

proc sort data=work.evt_map out=work.evt_sort;
  by code filed_date accession;
run;

data work.evt_first;
  set work.evt_sort;
  by code filed_date accession;
  if first.code;
  keep code accession filed_date subject_cik subject_name form;
  rename filed_date=first_mapped_date;
run;

data work.crn0;
  length cr_key $200;
  set crsp.msenames(
    keep=permno namedt nameendt shrcd exchcd comnam
    where=(namedt le '31dec2009'd and
           (nameendt ge '01jan2007'd or missing(nameendt))));
  %normname(comnam,cr_key);
run;

proc sql;
  create table work.evt_check as
  select e.code, e.new_evt as event_date format=date9.,
         max(case when r.shrcd=12 and r.exchcd in (1,2,3)
                  then 1 else 0 end) as crsp_adr
  from work.evt_firm as e
  inner join work.evt_map as m on e.code=m.code and e.new_evt=m.filed_date
  left join work.crn0 as r
    on m.name_key=r.cr_key
   and (missing(r.namedt) or e.new_evt ge r.namedt)
   and (missing(r.nameendt) or e.new_evt le r.nameendt)
  where not missing(e.new_evt)
  group by e.code, e.new_evt;
  title "CRSP name-history corroboration for mapped first filings";
  select count(*) as mapped_new_event_codes,
         sum(crsp_adr) as name_matched_crsp_adr_codes
  from work.evt_check;
quit;

proc sql;
  create table work.tstat as
  select c.code, c.prior_evt, c.new_evt,
         case when not missing(c.prior_evt) then 2
              when not missing(c.new_evt) then 1 else 0 end as evt_class
  from work.evt_firm as c;

  create table work.base1 as
  select p.*, t.prior_evt, t.new_evt,
         case when not missing(t.prior_evt) then 2
              when not missing(t.new_evt) then 1 else 0 end as evt_class
  from work.panel_all as p left join work.tstat as t
    on p.code=t.code
  where missing(t.prior_evt) and p.year_ between 2007 and 2009;

  create table work.match_cand as
  select t.code as tcode, c.code as ccode,
         t.country_id, t.sic2, abs(t.q-c.q) as qdiff
  from work.base1 as t inner join work.base1 as c
    on t.country_id=c.country_id and t.sic2=c.sic2 and t.code ne c.code
  where t.year_=2007 and c.year_=2007 and t.evt_class=1 and c.evt_class=0
    and not missing(t.q) and not missing(c.q);

  title "Preregulation eligibility before and after pair construction";
  select sum(case when evt_class=1 then 1 else 0 end) as eligible_treated,
         sum(case when evt_class=0 then 1 else 0 end) as eligible_controls
  from work.base1
  where year_=2007;
  select count(*) as potential_pairs,
         count(distinct tcode) as treated_with_control_candidate,
         count(distinct ccode) as controls_with_treated_candidate
  from work.match_cand;
quit;

proc sort data=work.match_cand;
  by country_id sic2 qdiff tcode ccode;
run;

data work.matches;
  length tcode ccode seen_t seen_c rc1 rc2 8;
  if _n_=1 then do;
    declare hash ht();
    ht.defineKey('tcode');
    ht.defineData('seen_t');
    ht.defineDone();
    declare hash hc();
    hc.defineKey('ccode');
    hc.defineData('seen_c');
    hc.defineDone();
  end;
  set work.match_cand;
  seen_t=1;
  seen_c=1;
  rc1=ht.check(key:tcode);
  rc2=hc.check(key:ccode);
  if rc1 ne 0 and rc2 ne 0 then do;
    rc1=ht.add();
    rc2=hc.add();
    if rc1 ne 0 or rc2 ne 0 then do;
      putlog "ERROR: Greedy one-to-one match hash insertion failed.";
      abort cancel;
    end;
    output;
  end;
  drop seen_t seen_c rc1 rc2;
run;

data work.members;
  set work.matches;
  retain pair_id 0;
  pair_id+1;
  code=tcode;
  treat=1;
  output;
  code=ccode;
  treat=0;
  output;
  keep pair_id code treat tcode ccode country_id sic2 qdiff;
run;

proc sql;
  title "One-to-one match assignment audit before panel availability";
  select count(*) as accepted_pairs,
         count(distinct tcode) as unique_treated_codes,
         count(distinct ccode) as unique_control_codes,
         min(qdiff) as min_abs_q_gap,
         mean(qdiff) as mean_abs_q_gap,
         max(qdiff) as max_abs_q_gap
  from work.matches;
  select treat, count(*) as membership_rows,
         count(distinct code) as unique_firms,
         count(*)-count(distinct code) as duplicate_membership_rows
  from work.members
  group by treat
  order by treat;
quit;

proc sql;
  create table work.panel0 as
  select p.code, p.year_, p.fye, p.country, p.country_id, p.sic2,
         p.isin, p.q, p.q_debt, p.relq, p.ciq, p.logsales, p.sales_growth,
         m.pair_id, m.treat, t.new_evt as event_date format=date9.,
         case when m.treat=1 and not missing(t.new_evt) and p.fye ge t.new_evt
              then 1 else 0 end as treat_after
  from work.panel_all as p inner join work.members as m
    on p.code=m.code
  left join work.tstat as t on p.code=t.code
  where p.year_ between 2007 and 2009;

  create table work.debt_chk as
  select p.code, p.year_, p.q_debt,
         case when s.n_local_cap=1 and a.item2999 gt 0
                    and a.item3255 ge 0 and s.local_cap gt 0
              then (a.item3255+s.local_cap)/a.item2999 else . end
              as q_debt_local
  from work.panel0 as p
  inner join work.ann as a
    on p.code=a.code and p.year_=a.year_
  left join work.stkcap as s
    on p.code=s.code and p.year_=s.year_
  where not missing(p.q_debt);

  title "USD and local-currency debt-q checks on matched firm-years";
  select count(q_debt) as usd_q_rows,
         count(q_debt_local) as local_q_rows,
         mean(q_debt) as usd_debt_q_mean,
         mean(q_debt_local) as local_debt_q_mean,
         mean(q_debt_local-q_debt) as mean_difference,
         max(abs(q_debt_local-q_debt)) as max_abs_difference
  from work.debt_chk;

  title "Direct matched sample attrition by role and year";
  select treat, year_, count(*) as observations,
         count(distinct code) as firms,
         sum(not missing(q)) as q_nonmissing,
         sum(not missing(relq)) as relq_nonmissing,
         sum(not missing(logsales)) as log_sales_nonmissing,
         sum(not missing(sales_growth)) as growth_nonmissing
  from work.panel0
  group by treat, year_
  order by treat, year_;
  select count(distinct tcode) as matched_treated,
         count(distinct ccode) as matched_controls,
         count(*) as one_to_one_pairs
  from work.matches;
quit;

proc corr data=work.debt_chk(where=(not missing(q_debt_local)));
  var q_debt q_debt_local;
run;

data work.panel;
  set work.panel0;
  if not missing(q) and not missing(relq) and not missing(ciq)
     and not missing(logsales) and not missing(sales_growth);
run;

proc sql;
  create table work.member_stage as
  select m.pair_id, m.code, m.treat,
         case when missing(p.code) then 0 else 1 end as has_panel0,
         case when missing(w.code) then 0 else 1 end as has_complete_case
  from work.members as m
  left join (select distinct code from work.panel0) as p
    on m.code=p.code
  left join (select distinct code from work.panel) as w
    on m.code=w.code;

  create table work.pair_stage as
  select pair_id,
         sum(case when treat=1 then has_complete_case else 0 end)
           as treated_complete,
         sum(case when treat=0 then has_complete_case else 0 end)
           as control_complete
  from work.member_stage
  group by pair_id;

  title "Assigned firms retained after matched-panel availability screens";
  select treat, count(*) as assigned_firms,
         sum(has_panel0) as firms_with_any_panel_row,
         sum(has_complete_case) as firms_with_complete_case_rows
  from work.member_stage
  group by treat
  order by treat;
  title "Complete-case integrity of originally assigned pairs";
  select count(*) as assigned_pairs,
         sum(treated_complete=1 and control_complete=1) as both_sides_retained,
         sum(treated_complete=1 and control_complete=0) as treated_only_retained,
         sum(treated_complete=0 and control_complete=1) as control_only_retained,
         sum(treated_complete=0 and control_complete=0) as neither_side_retained
  from work.pair_stage;

  title "Table-note q versus currency-safe debt-based q on common matched rows";
  select count(*) as common_q_rows,
         mean(q) as table_note_q_mean,
         mean(q_debt) as debt_q_mean,
         mean(q_debt-q) as mean_debt_q_difference
  from work.panel0
  where not missing(q_debt);
quit;

proc corr data=work.panel0(where=(not missing(q_debt)));
  var q q_debt;
run;

proc univariate data=work.panel noprint;
  var q relq ciq logsales sales_growth;
  output out=work.cut pctlpts=1 99
    pctlpre=q_ relq_ ciq_ logs_ sg_
    pctlname=p1 p99;
run;

data out.reg;
  if _n_=1 then set work.cut;
  set work.panel;
  if not missing(q) then do;
    if q lt q_p1 then q=q_p1;
    if q gt q_p99 then q=q_p99;
  end;
  if not missing(relq) then do;
    if relq lt relq_p1 then relq=relq_p1;
    if relq gt relq_p99 then relq=relq_p99;
  end;
  if not missing(ciq) then do;
    if ciq lt ciq_p1 then ciq=ciq_p1;
    if ciq gt ciq_p99 then ciq=ciq_p99;
  end;
  if not missing(logsales) then do;
    if logsales lt logs_p1 then logsales=logs_p1;
    if logsales gt logs_p99 then logsales=logs_p99;
  end;
  if not missing(sales_growth) then do;
    if sales_growth lt sg_p1 then sales_growth=sg_p1;
    if sales_growth gt sg_p99 then sales_growth=sg_p99;
  end;
  label q="Tobin's q"
        relq="Relative Tobin's q"
        ciq="Country-industry q"
        logsales="Log sales in millions of U.S. dollars"
        sales_growth="Average two-year sales growth"
        treat_after="Unsponsored ADR firm after cross-listing"
        code="Worldscope firm code"
        year_="Fiscal year"
        pair_id="Matched pair"
        country_id="Worldscope nation code"
        sic2="Two-digit SIC";
  drop q_p1 q_p99 relq_p1 relq_p99 ciq_p1 ciq_p99
       logs_p1 logs_p99 sg_p1 sg_p99 q_debt;
run;

proc sql;
  title "Final matched analysis sample";
  select count(*) as firm_years,
         count(distinct code) as firms,
         count(distinct pair_id) as pairs,
         count(distinct country_id) as countries,
         count(distinct sic2) as sic_groups,
         min(year_) as first_year, max(year_) as last_year
  from out.reg;
  select year_, count(*) as firm_years,
         count(distinct code) as firms,
         sum(treat) as treated_firm_years,
         sum(treat_after) as treated_post_firm_years
  from out.reg
  group by year_
  order by year_;
  select treat, count(*) as firm_years,
         count(distinct code) as firms,
         sum(treat_after) as post_firm_years
  from out.reg
  group by treat;
quit;

proc sort data=out.reg;
  by code year_;
run;

proc contents data=out.reg varnum;
run;
