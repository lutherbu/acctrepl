options errorabend nocenter nodate nonumber linesize=192 pagesize=160;

%let f1=%sysget(ACCTREPL_INPUT_1);
%let f2=%sysget(ACCTREPL_INPUT_2);
%let f3=%sysget(ACCTREPL_INPUT_3);
%let f4=%sysget(ACCTREPL_INPUT_4);
%let f5=%sysget(ACCTREPL_INPUT_5);
%let f6=%sysget(ACCTREPL_INPUT_6);
%let f7=%sysget(ACCTREPL_INPUT_7);
%let f8=%sysget(ACCTREPL_INPUT_8);
%let f9=%sysget(ACCTREPL_INPUT_9);
%let f10=%sysget(ACCTREPL_INPUT_10);
%let f11=%sysget(ACCTREPL_INPUT_11);
%let f12=%sysget(ACCTREPL_INPUT_12);
%let f13=%sysget(ACCTREPL_INPUT_13);
%let f14=%sysget(ACCTREPL_INPUT_14);
%let f15=%sysget(ACCTREPL_INPUT_15);
%let f16=%sysget(ACCTREPL_INPUT_16);
%let f17=%sysget(ACCTREPL_INPUT_17);
%let f18=%sysget(ACCTREPL_INPUT_18);
data _null_;
  length p $2048 v $8;
  do i=1 to 18;
    v=cats('f',i);
    p=symget(v);
    if missing(p) or not fileexist(strip(p)) then do;
      put 'ERROR: Missing assigned input file binding ' i;
      abort cancel;
    end;
  end;
run;

libname sdc "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ni" access=readonly;
libname ds "%sysget(ACCTREPL_SAS_ROOT)/tfn/dealscan" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname dsn "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname dsp "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname dsl "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname cr "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/rating" access=readonly;
libname ciq "%sysget(ACCTREPL_SAS_ROOT)/capitaliq/ratings" access=readonly;
libname cih "%sysget(ACCTREPL_SAS_ROOT)/capitaliq/helper" access=readonly;
libname wb json "%sysget(ACCTREPL_INPUT_12)" access=readonly;

/* Source bindings are supplied by the registered runner; never embed their paths. */
proc sql;
  select count(*) as json_members from dictionary.tables where libname='WB';
  select memname,name,type,length from dictionary.columns
    where libname='WB' and upcase(name) in ('COUNTRYISO3CODE','DATE','VALUE')
    order by memname,name;
quit;

data work.wb0;
  set wb.root;
  if not missing(countryiso3code) and not missing(date) and not missing(value);
  code=upcase(countryiso3code);
  year=input(date,4.);
  gdp=value;
  keep code year gdp;
run;
proc sort data=work.wb0 out=work.wb1 nodupkey;
  by code year;
run;
proc sql;
  create table work.growth as
  select a.code,a.year,100*(a.gdp/b.gdp-1) as gdpgrowth
  from work.wb1 as a left join work.wb1 as b
    on a.code=b.code and a.year=b.year+1
  where a.year between 2000 and 2007 and a.gdp>0 and b.gdp>0;
  select count(*) as gdp_rows,count(distinct code) as gdp_countries,
         min(gdpgrowth) as min_growth,max(gdpgrowth) as max_growth,
         mean(gdpgrowth) as mean_growth
  from work.growth;
quit;

data work.mandate0;
  infile "&f18" dsd firstobs=2 truncover lrecl=32767;
  length iso3 $3 country $50 ann_txt adopt_txt $10;
  input iso3 :$3. country :$50. ann_txt :$10. adopt_txt :$10.;
  ann=input(ann_txt,yymmdd10.);
  adoption=input(adopt_txt,yymmdd10.);
  format ann adoption yymmdd10.;
  keep iso3 country ann adoption;
run;

/* Worldscope current company file supplies candidate names and identifiers. */
data work.company;
  set ws.wrds_ws_company(keep=code freq item5601 item6001 item6004
      item6008 item6010 item6011 item6026 item6027 item7021 item7041
      item6035 item6105 where=(freq='C'));
  if missing(code) then delete;
  length cname $200 c6 $6 isin $12 tic $40 nation $80 iso3 $3 keynation $60;
  cname=compress(upcase(strip(item6001)),,'kad');
  c6=substrn(compress(upcase(strip(item6004)),,'kad'),1,6);
  isin=upcase(strip(item6008));
  tic=compress(upcase(strip(item5601)),,'kad');
  nation=upcase(strip(item6026));
  keynation=compress(nation,,'kad');
  select (keynation);
    when ('AUSTRALIA') iso3='AUS'; when ('AUSTRIA') iso3='AUT';
    when ('FINLAND') iso3='FIN'; when ('FRANCE') iso3='FRA';
    when ('GERMANY') iso3='DEU'; when ('HONGKONG','HONGKONGSAR') iso3='HKG';
    when ('IRELAND') iso3='IRL'; when ('ITALY') iso3='ITA';
    when ('NETHERLANDS') iso3='NLD'; when ('PHILIPPINES') iso3='PHL';
    when ('SINGAPORE') iso3='SGP'; when ('SPAIN') iso3='ESP';
    when ('SWEDEN') iso3='SWE'; when ('SWITZERLAND') iso3='CHE';
    when ('UNITEDKINGDOM','UK','GREATBRITAIN') iso3='GBR';
    when ('VENEZUELA','VENEZUELABOLIVARIANREPUBLIC') iso3='VEN';
    when ('BRAZIL') iso3='BRA'; when ('CANADA') iso3='CAN';
    when ('CHILE') iso3='CHL'; when ('CHINA','PEOPLESREPUBLICOFCHINA') iso3='CHN';
    when ('INDIA') iso3='IND'; when ('INDONESIA') iso3='IDN';
    when ('JAPAN') iso3='JPN'; when ('SOUTHKOREA','KOREA','REPUBLICOFKOREA') iso3='KOR';
    when ('MALAYSIA') iso3='MYS'; when ('MEXICO') iso3='MEX';
    when ('PERU') iso3='PER'; when ('TAIWAN') iso3='TWN';
    when ('THAILAND') iso3='THA'; when ('UNITEDSTATES','USA','US') iso3='USA';
    when ('BERMUDA') iso3='BMU'; when ('GREECE') iso3='GRC';
    when ('NORWAY') iso3='NOR'; when ('SOUTHAFRICA') iso3='ZAF';
    when ('NEWZEALAND') iso3='NZL'; otherwise iso3='';
  end;
  sic4=item7021;
  keep code freq tic cname c6 isin item6010 item6011 nation iso3
       item6027 item7021 sic4 item7041 item6035 item6105;
run;
proc sql;
  select count(*) as company_rows,count(distinct code) as company_codes,
         sum(missing(iso3)) as country_unmapped,sum(missing(sic4)) as sic_missing
  from work.company;
quit;

/* SDC public bond offerings; call and conversion fields are screened conservatively. */
data work.bond0;
  set sdc.wrds_ni_details(keep=master_deal_no master_deal_date principalamount
      totdolamt cusip cusip9 isin ninames ticker ds_ticker upticker currency
      market registration_status security nation sicp calltypelong calldate
      callprice callpremium callyears qmaturity maturity maturity_yyyy
      finalmaturity finalmaturity_yyyy cvtdate cvtenddate cvtprice cvtpremium
      cvtshares where=(master_deal_date < '01jan2008'd));
  length issueid $16 issuer6 $6 issuer9_6 $6 bname $200 btic $40 bcurr $3
         ctype $20;
  if missing(master_deal_no) then delete;
  issueid=cats('B',strip(master_deal_no));
  issuer6=substrn(compress(upcase(strip(cusip)),,'kad'),1,6);
  issuer9_6=substrn(compress(upcase(strip(cusip9)),,'kad'),1,6);
  bname=compress(upcase(strip(ninames)),,'kad');
  btic=compress(upcase(strip(ticker)),,'kad');
  bcurr=upcase(strip(currency));
  ctype=upcase(strip(calltypelong));
  dealyear=year(master_deal_date);
  debtsecurity=(upcase(strip(security)) in ('BONDS','FXD/STRAIGHT BD','MEDIUM-TERM NTS','DEBENTURES','NOTES'));
  debtsecurity_broad=(debtsecurity=1 or upcase(strip(security)) in
      ('MDM-TRM FL NTS','FLOAT RATE NTS','GLOBAL MTNS','GLOBAL NOTES',
       'FLT RATE BONDS','GLOBAL BONDS','GLOBAL FRNS'));
  cvtflag=(index(upcase(strip(security)),'CONVERT')>0 or not missing(cvtdate)
      or not missing(cvtenddate) or cvtprice>0 or cvtpremium>0 or cvtshares>0);
  matvalid=(not missing(qmaturity) and qmaturity>master_deal_date);
  callinvalid=(not missing(calldate) and calldate<master_deal_date);
  callable=0;
  if not missing(calldate) and not missing(qmaturity) and calldate<qmaturity
      and calldate>=master_deal_date then callable=1;
  if callprice>0 or callpremium>0 then callable=1;
  if index(ctype,'CALLABLE')>0 and index(ctype,'NON-CALLABLE')=0 then callable=1;
  noncall_ok=0;
  if not missing(calldate) and not missing(qmaturity) and calldate>=qmaturity then noncall_ok=1;
  if index(ctype,'NON-CALLABLE TO')=1 and missing(calldate) and matvalid=1
      and callyears>0 and abs(callyears-(qmaturity-master_deal_date)/365.25)<=.15 then noncall_ok=1;
  callclass=(matvalid=1 and callinvalid=0 and callable=0 and noncall_ok=1);
  publicmkt=0;
  if prxmatch('/(^|[ ])PUBLIC([ ]|$)|(^|[ ])PUBLI([ ]|$)|(^|[ ])PUBL([ ]|$)|(^|[ ])PUB([ ]|$)|(^|[ ])PU([ ]|$)/i',strip(market)) then publicmkt=1;
  truncpub=(publicmkt=1 and not prxmatch('/(^|[ ])PUBLIC([ ]|$)/i',strip(market))); 
  private_mkt=(index(upcase(strip(market)),'PRIVATE')>0 or index(upcase(strip(market)),'144A')>0);
  crossmarket=(publicmkt=1 and private_mkt=1);
  keep issueid master_deal_no master_deal_date dealyear principalamount totdolamt
       cusip cusip9 issuer6 issuer9_6 isin ninames bname ticker btic ds_ticker
       upticker currency bcurr market registration_status security nation sicp
       calltypelong ctype calldate callprice callpremium callyears qmaturity
       maturity maturity_yyyy finalmaturity finalmaturity_yyyy cvtdate cvtenddate
       cvtprice cvtpremium cvtshares cvtflag debtsecurity debtsecurity_broad callinvalid callclass callable noncall_ok publicmkt
       truncpub private_mkt crossmarket matvalid;
  format master_deal_date calldate qmaturity maturity finalmaturity yymmdd10.;
run;

/* Match all supported identifiers to current Worldscope candidates. */
data work.wskey;
  set work.company(keep=code c6 isin tic cname);
  length keytype $1 keyvalue $200;
  if not missing(c6) then do; keytype='C'; keyvalue=c6; output; end;
  if not missing(isin) then do; keytype='I'; keyvalue=isin; output; end;
  if not missing(tic) then do; keytype='T'; keyvalue=tic; output; end;
  if not missing(cname) then do; keytype='N'; keyvalue=cname; output; end;
  keep code keytype keyvalue;
run;
data work.bkey;
  set work.bond0;
  length keytype $1 keyvalue $200 route $12;
  if not missing(issuer6) then do; keytype='C'; keyvalue=issuer6; route='cusip6'; output; end;
  if not missing(isin) then do; keytype='I'; keyvalue=upcase(strip(isin)); route='isin'; output; end;
  if not missing(btic) then do; keytype='T'; keyvalue=btic; route='ticker'; output; end;
  if not missing(bname) then do; keytype='N'; keyvalue=bname; route='name'; output; end;
  keep issueid keytype keyvalue route;
run;
proc sql;
  create table work.bhits as
    select a.issueid,a.route,b.code
    from work.bkey as a inner join work.wskey as b
      on a.keytype=b.keytype and a.keyvalue=b.keyvalue;
  create table work.bcand as
    select issueid,route,count(distinct code) as nc,max(code) as ccode
    from work.bhits group by issueid,route;
  create table work.bwide as
    select issueid,
      max(case when route='cusip6' then nc else 0 end) as ncus,
      max(case when route='cusip6' then ccode else . end) as cuscode,
      max(case when route='isin' then nc else 0 end) as nisin,
      max(case when route='isin' then ccode else . end) as isincode,
      max(case when route='ticker' then nc else 0 end) as ntic,
      max(case when route='ticker' then ccode else . end) as ticcode,
      max(case when route='name' then nc else 0 end) as nnam,
      max(case when route='name' then ccode else . end) as namcode
    from work.bcand group by issueid;
quit;
proc sql;
  create table work.bpair as
  select issueid,code,
    max(case when route='cusip6' then 1 else 0 end) as hc,
    max(case when route='isin' then 1 else 0 end) as hi,
    max(case when route='ticker' then 1 else 0 end) as ht,
    max(case when route='name' then 1 else 0 end) as hn
  from work.bhits group by issueid,code;
  create table work.bmatch as
  select issueid,
    sum(hc and hn) as n_cus_name,max(case when hc and hn then code else . end) as c_cus_name,
    sum(hc and hi) as n_cus_isin,max(case when hc and hi then code else . end) as c_cus_isin,
    sum(hc and ht) as n_cus_ticker,max(case when hc and ht then code else . end) as c_cus_ticker,
    sum(hi and hn) as n_isin_name,max(case when hi and hn then code else . end) as c_isin_name,
    sum(ht and hn) as n_ticker_name,max(case when ht and hn then code else . end) as c_ticker_name,
    sum(hi and ht) as n_isin_ticker,max(case when hi and ht then code else . end) as c_isin_ticker,
    sum(hi and hn) as n_name_isin,max(case when hi and hn then code else . end) as c_name_isin,
    sum(ht and hn) as n_name_ticker,max(case when ht and hn then code else . end) as c_name_ticker
  from work.bpair group by issueid;
quit;
proc sort data=work.bond0; by issueid; run;
proc sort data=work.bwide; by issueid; run;
proc sort data=work.bmatch; by issueid; run;
data work.blink;
  merge work.bond0(in=a) work.bwide work.bmatch;
  by issueid;
  if a;
  length linkroute $24;
  code_cusip=.; code=.; code_alt=.; linkroute='unlinked';
  if ncus=1 then do;
    code_cusip=cuscode;
    if nnam=1 and namcode ne cuscode then do;
      if n_cus_isin=1 or n_cus_ticker=1 then do; code=cuscode; linkroute='cusip_corrob'; end;
      else linkroute='cusip_name_conflict';
      if n_name_isin=1 or n_name_ticker=1 then code_alt=namcode;
    end;
    else do; code=cuscode; code_alt=cuscode; linkroute='cusip6'; end;
  end;
  else if n_ticker_name=1 then do; code=c_ticker_name; code_alt=code; linkroute='ticker_name'; end;
  else if n_isin_name=1 then do; code=c_isin_name; code_alt=code; linkroute='isin_name'; end;
  else if n_isin_ticker=1 then do; code=c_isin_ticker; code_alt=code; linkroute='isin_ticker'; end;
  else if ntic=1 and nnam=0 and nisin=0 then linkroute='ticker_only_unconfirmed';
  else if nisin=1 and nnam=0 and ntic=0 then do; code=isincode; code_alt=code; linkroute='isin'; end;
  else if nnam=1 and ntic=0 and nisin=0 then do; code=namcode; code_alt=code; linkroute='name_only'; end;
  if missing(code_alt) and not missing(code) then code_alt=code;
  if not missing(issuer9_6) then cusip9only=(ncus=0 and nisin=0 and ntic=0 and nnam=0);
run;
proc sql;
  create table work.c6coverage as
  select c6,count(distinct code) as n_code9_prefix
  from work.company
  where not missing(c6)
  group by c6;
  create table work.cusip9qa as
  select b.issueid,
         case when missing(b.issuer9_6) then . else coalesce(c.n_code9_prefix,0) end as n_code9_prefix
  from work.blink as b left join work.c6coverage as c
    on b.issuer9_6=c.c6 and not missing(b.issuer9_6);
  select linkroute,count(*) as n,sum(publicmkt) as public_n
  from work.blink group by linkroute order by n desc;
  select count(*) as sdc_issues,sum(ncus=1) as unique_cusip,
         sum(ncus=1 and nnam=1 and namcode ne cuscode) as name_conflict,
         sum(ncus=1 and linkroute='cusip_name_conflict') as unresolved_conflict,
         sum(ncus=0 and issuer9_6 ne '') as cusip9_only_candidates,
         sum(linkroute='cusip_corrob') as cusip_name_corr,
         sum(not missing(code_alt) and missing(code)) as alt_name_resolutions,
         sum(publicmkt=1) as public_market,sum(truncpub=1) as trunc_public
  from work.blink where dealyear between 2000 and 2007;
  select count(*) as issues_2000_07,
         sum(not missing(cusip)) as cusip6_present,sum(not missing(cusip9)) as cusip9_present,
         sum(not missing(issuer6) and not missing(issuer9_6) and issuer6 ne issuer9_6) as prefix6_disagree,
         sum(not missing(ticker)) as issuer_ticker_present,sum(not missing(upticker)) as parent_ticker_present,
         sum(not missing(ticker) and not missing(upticker) and upcase(strip(ticker)) ne upcase(strip(upticker))) as ticker_parent_disagree,
         sum(missing(maturity)) as maturity_missing,sum(missing(maturity_yyyy)) as maturity_yyyy_missing,
         sum(not missing(qmaturity)) as qmaturity_present,sum(not missing(calldate)) as calldate_present,
         sum(not missing(calldate) and not missing(qmaturity) and calldate<qmaturity) as call_before_qmaturity,
         sum(debtsecurity=1) as debt_security_rows,sum(publicmkt=1) as positive_public,
         sum(private_mkt=1) as private_or_144a,sum(crossmarket=1) as ambiguous_crossmarket
  from work.blink where dealyear between 2000 and 2007;
  select ctype,count(*) as n from work.blink
    where dealyear between 2000 and 2007 group by ctype order by n desc;
  select ctype,callclass,noncall_ok,callable,matvalid,cvtflag,count(*) as n
  from work.blink where dealyear between 2000 and 2007 and publicmkt=1 and debtsecurity=1
  group by ctype,callclass,noncall_ok,callable,matvalid,cvtflag
  order by ctype,callclass,noncall_ok,callable,matvalid,cvtflag;
  select bcurr,count(*) as public_straight_noncallable_rows
  from work.blink where dealyear between 2000 and 2007 and publicmkt=1 and debtsecurity=1
    and callclass=1 and cvtflag=0 and index(upcase(strip(registration_status)),'WITHDRAW')=0
  group by bcurr order by public_straight_noncallable_rows desc;
  select market,registration_status,security,count(*) as n from work.blink
    where dealyear between 2000 and 2007 group by market,registration_status,security order by n desc;
  select sum(n_code9_prefix>0) as prefix6_coverage_rows,sum(n_code9_prefix>1) as prefix6_ambiguous
    from work.cusip9qa as q inner join work.blink as b on q.issueid=b.issueid
    where b.dealyear between 2000 and 2007;
quit;

/* Senior term loans, revolvers, and 364-day facilities; FACILITYAMT is USD dollars. */
data work.loan0;
  set ds.facility(keep=facilityid packageid borrowercompanyid ticker company
      facilitystartdate facilityenddate loantype facilityamt currency exchangerate
      maturity secured seniority countryofsyndication
      where=(facilitystartdate < '01jan2008'd));
  length issueid $24 lt $60 lnam $200 ltic $20;
  if missing(facilityid) then delete;
  issueid=cats('L',put(facilityid,18.));
  lnam=compress(upcase(strip(company)),,'kad');
  ltic=compress(upcase(strip(ticker)),,'kad');
  lt=upcase(strip(loantype));
  dealyear=year(facilitystartdate);
  senior=(index(upcase(strip(seniority)),'SENIOR')>0 and index(upcase(strip(seniority)),'SUBORDINATED')=0);
  loanelig=(index(lt,'TERM LOAN')>0 or index(lt,'REVOLVER')>0
      or index(lt,'364-DAY FACILITY')>0 or index(lt,'364 DAY FACILITY')>0);
  if senior and loanelig;
  keep issueid facilityid packageid borrowercompanyid ticker company lnam ltic
       facilitystartdate facilityenddate dealyear loantype lt facilityamt currency
       exchangerate maturity secured seniority countryofsyndication;
  format facilitystartdate facilityenddate yymmdd10.;
run;
data work.lkey;
  set work.loan0;
  length keytype $1 keyvalue $200 route $24;
  if not missing(ltic) then do; keytype='T'; keyvalue=ltic; route='ticker'; output; end;
  if not missing(lnam) then do; keytype='N'; keyvalue=lnam; route='name'; output; end;
  keep issueid keytype keyvalue route;
run;
proc sql;
  create table work.lhits as
    select a.issueid,a.route,b.code
    from work.lkey as a inner join work.wskey as b
      on a.keytype=b.keytype and a.keyvalue=b.keyvalue;
  create table work.lcand as
    select issueid,route,count(distinct code) as nc,max(code) as ccode
    from work.lhits group by issueid,route;
  create table work.lwide as
    select issueid,
      max(case when route='ticker' then nc else 0 end) as ntic,
      max(case when route='ticker' then ccode else . end) as ticcode,
      max(case when route='name' then nc else 0 end) as nnam,
      max(case when route='name' then ccode else . end) as namcode
    from work.lcand group by issueid;
quit;
proc sql;
  create table work.lpair as
  select issueid,code,
    max(case when route='ticker' then 1 else 0 end) as ht,
    max(case when route='name' then 1 else 0 end) as hn
  from work.lhits group by issueid,code;
  create table work.lmatch as
  select issueid,sum(ht and hn) as n_intersect,
         max(case when ht and hn then code else . end) as c_intersect
  from work.lpair group by issueid;
quit;
proc sort data=work.loan0; by issueid; run;
proc sort data=work.lwide; by issueid; run;
proc sort data=work.lmatch; by issueid; run;
data work.llink;
  merge work.loan0(in=a) work.lwide work.lmatch;
  by issueid;
  if a;
  if missing(ntic) then ntic=0;
  if missing(nnam) then nnam=0;
  if missing(n_intersect) then n_intersect=0;
  length linkroute $24;
  code=.; linkroute='unlinked';
  if n_intersect=1 then do; code=c_intersect; linkroute='ticker_name_intersect'; end;
  else if nnam=1 and ntic=0 then do; code=namcode; linkroute='name_only'; end;
  else if nnam=1 and n_intersect=0 then linkroute='name_ticker_conflict';
  else if ntic=1 and nnam=0 then linkroute='ticker_only_unconfirmed';
  else if n_intersect>1 or (nnam>0 and ntic>0) then linkroute='ambiguous';
run;
proc sql;
  create table work.wsnamekey as
  select code,count(distinct cname) as n_names,max(cname) as cname
  from work.company where not missing(code) group by code;
  create table work.llink_alt as
  select l.*,w.cname as ticker_wsname,w.n_names,
    case when not missing(l.code) then l.code
         when l.nnam=1 and l.n_intersect=0 then l.namcode
         when l.ntic=1 and l.nnam=0 and w.n_names=1 and lengthn(l.lnam)>=5
           and substr(l.lnam,1,5)=substr(w.cname,1,5) then l.ticcode else . end as code_alt,
    case when not missing(l.code) then l.linkroute
         when l.nnam=1 and l.n_intersect=0 then 'name_ticker_conflict_alt'
         when l.ntic=1 and l.nnam=0 and w.n_names=1 and lengthn(l.lnam)>=5
           and substr(l.lnam,1,5)=substr(w.cname,1,5) then 'ticker_name_prefix5_alt'
         else l.linkroute end as linkroute_alt length=24
  from work.llink as l left join work.wsnamekey as w
    on l.ticcode=w.code and not missing(l.ticcode);
  select linkroute,count(*) as n,sum(missing(code)) as unlinked
    from work.llink group by linkroute order by n desc;
  select linkroute_alt,count(*) as n,count(distinct borrowercompanyid) as borrowers,
         sum(not missing(code_alt)) as alternate_linked
  from work.llink_alt group by linkroute_alt order by n desc;
  select count(*) as loans,sum(facilityamt>0) as positive_amount,
         sum(missing(facilityamt)) as amount_missing,
         sum(facilityamt<=0 and not missing(facilityamt)) as amount_nonpositive,
         count(distinct facilityid) as distinct_facility
    from work.llink;
  select currency,count(*) as facilities,
         sum(not missing(code)) as primary_identifier_links,
         sum(not missing(code_alt)) as alt_links
  from work.llink_alt group by currency order by facilities desc;
  create table work.loanborrowermap as
  select borrowercompanyid,count(distinct code) as n_main_code,
         count(distinct year(facilitystartdate)) as n_years
  from work.llink where not missing(borrowercompanyid) and not missing(code)
  group by borrowercompanyid;
  select count(*) as borrower_ids,sum(n_main_code>1) as borrower_ids_multi_code,
         sum(n_years>1 and n_main_code=1) as borrower_ids_stable_across_years
  from work.loanborrowermap;
  create table work.loanborrowermap_alt as
  select borrowercompanyid,count(distinct code_alt) as n_alt_code,
         count(distinct year(facilitystartdate)) as n_years
  from work.llink_alt where not missing(borrowercompanyid) and not missing(code_alt)
  group by borrowercompanyid;
  select count(*) as borrower_ids_alt,sum(n_alt_code>1) as borrower_ids_multi_alt_code,
         sum(n_years>1 and n_alt_code=1) as borrowers_stable_alt
  from work.loanborrowermap_alt;
quit;

proc sql;
  create table work.pkg0 as
  select packageid,count(distinct borrowercompanyid) as n_borrowers,
         max(borrowercompanyid) as borrowercompanyid,max(dealactivedate) as dealactivedate format=yymmdd10.,
         max(active) as active,max(refinancingindicator) as refinancingindicator
  from ds.package where not missing(packageid) group by packageid;
  select count(*) as facility_n,
      sum(not missing(p.packageid)) as package_match,
      sum(not missing(p.packageid) and (l.borrowercompanyid ne p.borrowercompanyid or p.n_borrowers>1)) as borrower_disagree,
      sum(not missing(p.packageid) and not missing(p.dealactivedate)
          and abs(l.facilitystartdate-p.dealactivedate)>366) as date_gap_gt_year
  from work.llink as l left join work.pkg0 as p on l.packageid=p.packageid;
quit;

/* Annual issuer fundamentals and identifiers. Keep annual frequency and the exact Worldscope code/year/sequence key. */
data work.funda;
  set ws.wrds_ws_funda(keep=code year_ freq seq item5350 item1651 item2201 item2501 item2999 item3101
      item3251 item3351 item3501 item5376 item6099 item7536 item18191 item7230 where=(freq='A' and year_ between 1998 and 2007));
  if missing(code) or missing(year_) then delete;
  fye=item5350;
  assets=item2999; liabilities=item3351; ltd=item3251; equity=item3501;
  ppe=item2501; currentassets=item2201; currentliab=item3101;
  netincome=item1651; ebit=item18191; assetsusd=item7230;
  if missing(item5376) then dividend=.; else dividend=(item5376>0);
  accounting=item7536; doccurrency=item6099;
  call missing(levratio,size,tangibility,roa);
  if not missing(assets) and assets>0 then do;
    levratio=ltd/assets; tangibility=ppe/assets; roa=ebit/assets;
  end;
  if not missing(assetsusd) and assetsusd>0 then size=log(assetsusd);
  keep code year_ seq fye assets liabilities ltd equity ppe currentassets currentliab
       netincome ebit assetsusd dividend accounting doccurrency levratio size tangibility roa;
  format fye yymmdd10.;
run;
proc sort data=work.funda; by code year_ seq; run;
proc sort data=ws.wrds_ws_stock(keep=code year_ freq seq date_ item8001 where=(freq='A' and year_ between 1998 and 2007))
          out=work.cap0; by code year_ seq; run;
data work.funda;
  merge work.funda(in=a) work.cap0(keep=code year_ seq item8001);
  by code year_ seq;
  if a;
  marketcap=item8001;
  if assets>0 then mb=(assets-equity+marketcap)/assets;
run;
proc sql;
  select count(*) as funda_rows, count(distinct code) as funda_codes,
         sum(missing(fye)) as fye_missing, sum(missing(assets)) as assets_missing,
         sum(missing(marketcap)) as marketcap_missing,
         sum(missing(accounting)) as gaap_missing
    from work.funda;
quit;
proc sql;
  select count(*) as codeyears,count(distinct cats(code,'|',year_)) as unique_codeyears,
         sum(missing(fye)) as missing_actual_fye
  from work.funda;
quit;
proc sort data=work.funda out=work.fundasort; by code year_ fye seq; run;
data work.funda_one;
  set work.fundasort; by code year_ fye seq;
  if last.year_;
run;
data work.funda; set work.funda_one; run;

/* Dated Worldscope-to-Datastream primary links; one eligible InfoCode per issuer-year. */
proc sql;
  create table work.dscand as
  select f.code,f.year_,f.fye,l.infocode,l.coderank,l.inforank,l.startdate,l.enddate
  from work.funda as f inner join dsl.ds2ws_linktable as l
    on f.code=l.code and l.coderank=1 and l.inforank=1
   and (missing(l.startdate) or l.startdate<=intnx('month',f.fye,-12,'begin'))
   and (missing(l.enddate) or l.enddate>=f.fye)
  where not missing(l.infocode) and not missing(f.fye);
  create table work.dsnamekey as
  select distinct infocode from dsn.wrds_ds_names where not missing(infocode);
  create table work.dslinkn as
  select code,year_,count(distinct infocode) as ninfo,max(infocode) as infocode
  from work.dscand group by code,year_;
  create table work.dspick as
  select a.code,a.year_,a.ninfo,a.infocode
  from work.dslinkn as a inner join work.dsnamekey as n on a.infocode=n.infocode
  where a.ninfo=1;
quit;
proc sql;
  create table work.dsmonthly0 as
  select p.infocode,d.marketdate,d.ri,
         intnx('month',d.marketdate,0,'end') as monthend format=yymmdd10.
  from (select distinct infocode from work.dspick) as p
  inner join dsp.wrds_ds2dsf as d on p.infocode=d.infocode
  where d.marketdate between '01jan1997'd and '31dec2007'd and d.ri>0;
quit;
proc sort data=work.dsmonthly0 out=work.dsmonthly1; by infocode monthend marketdate; run;
data work.dsmonthly;
  set work.dsmonthly1; by infocode monthend;
  if first.monthend;
  keep infocode monthend marketdate ri;
run;
proc sql;
  create table work.dsannual0 as
  select f.code,f.year_,f.fye,
    max(m0.ri) as ri0,max(m12.ri) as ri12,
    max(m0.marketdate) as ri0date format=yymmdd10.,
    max(m12.marketdate) as ri12date format=yymmdd10.,
    std(m.ri) as rivol,count(m.ri) as nmonths
  from work.funda as f inner join work.dspick as p
    on f.code=p.code and f.year_=p.year_
  left join work.dsmonthly as m on p.infocode=m.infocode
   and m.monthend between intnx('month',f.fye,-11,'end') and intnx('month',f.fye,0,'end')
  left join work.dsmonthly as m0 on p.infocode=m0.infocode
   and m0.monthend=intnx('month',f.fye,0,'end')
  left join work.dsmonthly as m12 on p.infocode=m12.infocode
   and m12.monthend=intnx('month',f.fye,-12,'end')
  group by f.code,f.year_,f.fye;
quit;
data work.dsannual;
  set work.dsannual0;
  if ri0>0 and ri12>0 then returns=log(ri0/ri12);
  else returns=.;
  if nmonths ne 12 then rivol=.;
  exact_ri0=(ri0date=intnx('month',fye,0,'begin'));
  exact_ri12=(ri12date=intnx('month',fye,-12,'begin'));
run;
proc sql;
  select count(*) as ds_linked_firmyears,sum(nmonths=12) as full_12months,
         sum(missing(returns)) as returns_missing,sum(missing(rivol)) as volatility_missing,
         sum(exact_ri0=1) as ri0_exact_first_day,sum(exact_ri12=1) as ri12_exact_first_day
  from work.dsannual;
quit;
proc sql;
  create table work.fundads as
  select f.*,d.returns,d.rivol,d.nmonths,d.ri0date,d.ri12date,d.exact_ri0,d.exact_ri12
  from work.funda as f left join work.dsannual as d
    on f.code=d.code and f.year_=d.year_;
quit;
data work.funda; set work.fundads; run;

/* Date-valid CIQ company crosswalks; keep the number of candidates by route. */
data work.ch_cusip;
  set cih.wrds_cusip(keep=companyid cusip startdate enddate);
  length keyvalue $20 keytype $1;
  keyvalue=substrn(compress(upcase(strip(cusip)),,'kad'),1,6); keytype='C';
  if keyvalue ne '';
  keep companyid keyvalue keytype startdate enddate;
run;
data work.ch_isin;
  set cih.wrds_isin(keep=companyid isin startdate enddate);
  length keyvalue $20 keytype $1;
  keyvalue=upcase(strip(isin)); keytype='I'; if keyvalue ne '';
  keep companyid keyvalue keytype startdate enddate;
run;
data work.ch_ticker;
  set cih.wrds_ticker(keep=companyid ticker startdate enddate);
  length keyvalue $20 keytype $1;
  keyvalue=compress(upcase(strip(ticker)),,'kad'); keytype='T'; if keyvalue ne '';
  keep companyid keyvalue keytype startdate enddate;
run;
data work.ch_all; set work.ch_cusip work.ch_isin work.ch_ticker; run;
data work.wsannualkey;
  set work.funda(keep=code year_ fye);
  if missing(fye) or fye<'01jan1998'd or fye>'31dec2007'd then delete;
run;
data work.wsid;
  set work.company(keep=code c6 isin tic);
  length keyvalue $20 keytype $1;
  if c6 ne '' then do; keytype='C';keyvalue=c6;output;end;
  if isin ne '' then do; keytype='I';keyvalue=upcase(isin);output;end;
  if tic ne '' then do; keytype='T';keyvalue=tic;output;end;
  keep code keytype keyvalue;
run;
proc sql;
  create table work.cihits as
  select a.code,a.year_,b.keytype,h.companyid
  from work.wsannualkey as a inner join work.wsid as b on a.code=b.code
  inner join work.ch_all as h on b.keytype=h.keytype and b.keyvalue=h.keyvalue
    and (missing(h.startdate) or h.startdate<=a.fye)
    and (missing(h.enddate) or h.enddate>=a.fye)
  where not missing(a.fye);
  create table work.cicount as
  select code,year_,keytype,count(distinct companyid) as nciq,max(companyid) as cicomp
  from work.cihits group by code,year_,keytype;
  create table work.ciwide as
  select code,year_,
    max(case when keytype='C' then nciq else 0 end) as nc,
    max(case when keytype='C' then cicomp else . end) as cc,
    max(case when keytype='I' then nciq else 0 end) as ni,
    max(case when keytype='I' then cicomp else . end) as ic,
    max(case when keytype='T' then nciq else 0 end) as nt,
    max(case when keytype='T' then cicomp else . end) as tc
  from work.cicount group by code,year_;
  create table work.cilink as
  select a.code,a.year_,a.fye,b.nc,b.cc,b.ni,b.ic,b.nt,b.tc,
    case when b.nc=1 and (b.ni=0 or (b.ni=1 and b.ic=b.cc)) then b.cc
         when b.nc=0 and b.ni=1 then b.ic else . end as companyid,
    case when b.nc>1 or b.ni>1 or
           ((missing(b.nc) or b.nc=0) and (missing(b.ni) or b.ni=0) and b.nt>1)
         then 1 else 0 end as ciq_ambiguous
  from work.wsannualkey as a left join work.ciwide as b
    on a.code=b.code and a.year_=b.year_;
  create table work.ciqfirmid as
  select code,year_,companyid,1 as ciq_company_link
  from work.cilink where not missing(companyid);
  create table work.citicker_cn0 as
  select distinct a.code,a.year_,h.companyid
  from work.wsannualkey as a inner join work.company as w on a.code=w.code
  inner join work.ch_ticker as h
    on not missing(w.tic) and not missing(h.keyvalue) and substr(w.tic,1,20)=h.keyvalue
   and (missing(h.startdate) or h.startdate<=a.fye)
   and (missing(h.enddate) or h.enddate>=a.fye)
  inner join ciq.wrds_entity_info as i on h.companyid=i.ciqcompanyid
  where not missing(a.fye) and not missing(w.iso3) and not missing(w.cname)
    and upcase(strip(i.countrycode))=upcase(strip(w.iso3))
    and compress(upcase(strip(i.entname)),,'kad')=w.cname;
  create table work.citicker_cncount as
  select code,year_,count(distinct companyid) as n_country_name,max(companyid) as companyid
  from work.citicker_cn0 group by code,year_;
  create table work.citicker_cnalt as
  select c.code,c.year_,t.companyid
  from work.cilink as c inner join work.citicker_cncount as t
    on c.code=t.code and c.year_=t.year_
  where t.n_country_name=1 and missing(c.companyid) and c.ciq_ambiguous=0
    and not (c.nc=1 and c.ni=1 and c.cc ne c.ic);
quit;
proc sql;
  create table work.entitymap as
  select distinct c.code,c.year_,i.entity_id,i.ciqcompanyid
  from work.cilink as c inner join ciq.wrds_entity_info as i on c.companyid=i.ciqcompanyid
  where not missing(c.companyid);
  select count(*) as annual_ciqlinks,sum(ciq_ambiguous) as ambiguous_routes,
         sum(nc=1 and ni=1 and cc ne ic) as cusip_isin_conflict,
         sum(nc=1 and nt=1 and cc ne tc) as cusip_ticker_conflict
  from work.cilink;
  select count(*) as name_ctry_ticker_candidates,
         count(distinct code) as candidate_codes
  from work.citicker_cnalt;
quit;

/* Firm ratings: global STDLONG at fiscal year-end, with global FCLONG fallback. */
proc sql;
  create table work.firmevents as
  select distinct m.code,m.year_,r.entity_id,r.ratingdate,r.ratingtime,r.ratingdetailid,
         r.ratingsymbol,r.ratingactionword,r.ratingtypecode
  from work.entitymap as m inner join ciq.wrds_entity_info as i on m.entity_id=i.entity_id
  inner join ciq.wrds_erating as r on m.entity_id=r.entity_id
  inner join work.funda as f on m.code=f.code and m.year_=f.year_
  where r.ratingtypecode in ('STDLONG','FCLONG') and r.orgdebttypecode='ICR' and r.longtermflag=1
    and r.globalornationalscaleind='G' and not missing(r.ratingdate) and r.ratingdate<=f.fye
    and (missing(i.subsectorcode) or i.subsectorcode not in ('SOV','SOVR'));
  create table work.firmdetailmax as
  select code,year_,ratingtypecode,entity_id,ratingdate,ratingtime,max(ratingdetailid) as ratingdetailid
  from work.firmevents
  group by code,year_,ratingtypecode,entity_id,ratingdate,ratingtime;
  create table work.firmdetail as
  select e.* from work.firmevents as e inner join work.firmdetailmax as k
    on e.code=k.code and e.year_=k.year_ and e.ratingtypecode=k.ratingtypecode
    and e.entity_id=k.entity_id and e.ratingdate=k.ratingdate and e.ratingtime=k.ratingtime
    and (e.ratingdetailid=k.ratingdetailid or (missing(e.ratingdetailid) and missing(k.ratingdetailid)));
  create table work.firmratkey as
  select code,year_,ratingtypecode,ratingdate,ratingtime,
         count(distinct upcase(strip(ratingsymbol))) as n_symbols,
         max(upcase(strip(ratingsymbol))) as rtsym,
         max(ratingactionword) as raw_action
  from work.firmdetail
  group by code,year_,ratingtypecode,ratingdate,ratingtime;
quit;
proc sort data=work.firmratkey out=work.firmratkey_s;
  by code year_ ratingtypecode descending ratingdate descending ratingtime;
run;
data work.firmseries;
  set work.firmratkey_s;
  by code year_ ratingtypecode;
  if first.ratingtypecode;
  length rating_status $16;
  rating=.; rating_status='unmapped';
  if n_symbols>1 then rating_status='ambiguous';
  else if index(upcase(strip(raw_action)),'WITHDRAW')>0 or rtsym in ('NR','NR/NR','R') then rating_status='not_rated';
  else do;
    select(rtsym);
      when('AAA') rating=2; when('AA+') rating=3; when('AA') rating=4; when('AA-','AA−') rating=5;
      when('A+') rating=6; when('A') rating=7; when('A-','A−') rating=8;
      when('BBB+') rating=9; when('BBB') rating=10; when('BBB-','BBB−') rating=11;
      when('BB+') rating=12; when('BB') rating=13; when('BB-','BB−') rating=14;
      when('B+') rating=15; when('B') rating=16; when('B-','B−') rating=17;
      when('CCC+') rating=18; when('CCC') rating=19; when('CCC-','CCC−') rating=20;
      when('CC') rating=21; when('C') rating=22; when('SD') rating=26; when('D') rating=27;
      otherwise;
    end;
    if not missing(rating) then rating_status='rated';
  end;
  format ratingdate yymmdd10.;
run;
proc sql;
  create table work.firmstd as
  select code,year_,rating as std_rating,rating_status as std_status,
         ratingdate as std_date,ratingtime as std_time
  from work.firmseries where ratingtypecode='STDLONG';
  create table work.firmfc as
  select code,year_,rating as fc_rating,rating_status as fc_status,
         ratingdate as fc_date,ratingtime as fc_time
  from work.firmseries where ratingtypecode='FCLONG';
  create table work.firmlink as
  select code,year_,count(distinct entity_id) as n_entities,1 as ciq_linked
  from work.entitymap group by code,year_;
quit;
proc sort data=work.firmlink; by code year_; run;
proc sort data=work.firmstd; by code year_; run;
proc sort data=work.firmfc; by code year_; run;
data work.firmrat;
  merge work.firmlink(in=linked) work.firmstd work.firmfc;
  by code year_;
  if linked;
  length rating_source $16;
  rating=.; rated=0; rating_source='unrated_linked'; grade_disagree=0;
  if std_status in ('ambiguous','unmapped') or fc_status in ('ambiguous','unmapped') then do;
    rated=.; rating_source='grade_unresolved';
  end;
  if not missing(std_rating) then do; rating=std_rating; rated=1; rating_source='STDLONG'; end;
  else if not missing(fc_rating) then do; rating=fc_rating; rated=1; rating_source='FCLONG_fallback'; end;
  if not missing(std_rating) and not missing(fc_rating) then grade_disagree=(std_rating ne fc_rating);
  keep code year_ rating rated rating_source ciq_linked n_entities std_rating fc_rating
       std_status fc_status std_date fc_date grade_disagree;
  format std_date fc_date yymmdd10.;
run;
proc sql;
  create table work.ciratingaudit0 as
  select c.code,c.year_,
    case when c.ciq_ambiguous=1 then 'candidate_ambiguous'
         when not missing(c.companyid) and c.nc=1 then 'CUSIP6'
         when not missing(c.companyid) and c.nc=0 and c.ni=1 then 'ISIN'
         when not missing(t.companyid) then 'ticker_name_country'
         when (c.nc=1 and ((c.ni=1 and c.ic ne c.cc) or (c.nt=1 and c.tc ne c.cc)))
           or (c.nc=0 and c.ni=1 and c.nt=1 and c.ic ne c.tc) then 'route_conflict'
         when c.nc=0 and c.ni=0 and c.nt=1 then 'ticker_only'
         else 'unmatched' end as linkroute,
    r.rating_source,r.std_status,r.fc_status,r.rated
  from work.cilink as c left join work.firmrat as r
    on c.code=r.code and c.year_=r.year_
  left join work.citicker_cnalt as t on c.code=t.code and c.year_=t.year_;
quit;
data work.ciratingaudit;
  set work.ciratingaudit0;
  if missing(rating_source) then rating_source='no_primary_row';
  if missing(std_status) then std_status='no_event';
  if missing(fc_status) then fc_status='no_event';
run;
proc sql;
  select rating_source,count(*) as linked_firmyears,sum(grade_disagree) as grade_disagreements,
         sum(std_status='not_rated') as std_not_rated,sum(fc_status='not_rated') as fc_not_rated,
         sum(std_status='ambiguous') as std_ambiguous,sum(fc_status='ambiguous') as fc_ambiguous
  from work.firmrat group by rating_source;
  select linkroute,rating_source,std_status,fc_status,count(*) as firmyears,
         sum(rated=1) as graded_firmyears
  from work.ciratingaudit
  group by linkroute,rating_source,std_status,fc_status
  order by linkroute,rating_source,std_status,fc_status;
  select year_,count(*) as train_n
  from work.firmrat where rated=1 group by year_;
quit;

/* Estimate the appendix's annual grade-prediction equation from observed firm grades. */
proc sql;
  create table work.rate_train as
  select f.code,f.year_,f.assets,f.netincome,f.ltd,f.dividend,r.rating,
         case when f.assets>0 then f.netincome/f.assets else . end as ni_ta,
         case when f.assets>0 then f.ltd/f.assets else . end as ltd_ta
  from work.funda as f inner join work.firmrat as r on f.code=r.code and f.year_=r.year_
  where r.rated=1 and f.assets>0 and not missing(f.netincome) and not missing(f.ltd)
    and not missing(f.dividend);
  create table work.ratecounts as select year_,count(*) as fit_n from work.rate_train group by year_;
quit;
proc sort data=work.rate_train; by year_; run;
proc reg data=work.rate_train outest=work.ratecoef0 noprint;
  by year_; model rating=assets ni_ta ltd_ta dividend / rsquare;
quit;
proc sql;
  create table work.ratecoef as
  select c.year_,c.intercept,c.assets,c.ni_ta,c.ltd_ta,c.dividend,c._edf_ as fit_df,c._rsq_ as fit_r2,
         n.fit_n
  from work.ratecoef0 as c left join work.ratecounts as n on c.year_=n.year_
  where c._type_='PARMS';
quit;
data work.ratecoef;
  set work.ratecoef;
  fit_rank=fit_n-fit_df;
  coef_ok=(not missing(fit_n) and not missing(fit_df) and fit_n>5 and fit_rank=5
    and not missing(intercept) and not missing(assets) and not missing(ni_ta)
    and not missing(ltd_ta) and not missing(dividend) and not missing(fit_r2));
run;
proc sql;
  select year_,fit_n,fit_df,fit_rank,fit_r2,coef_ok from work.ratecoef order by year_;
  create table work.ratingall0 as
  select f.code,f.year_,r.rating,r.rated,r.rating_source,r.ciq_linked,r.std_rating,r.fc_rating,
         r.std_status,r.fc_status,r.grade_disagree,h.ciq_company_link,
         f.assets,f.netincome,f.ltd,f.dividend,
         case when f.assets>0 then f.netincome/f.assets else . end as ni_ta,
         case when f.assets>0 then f.ltd/f.assets else . end as ltd_ta,
         c.intercept,c.assets as ca,c.ni_ta as cn,c.ltd_ta as cl,c.dividend as cd,c.coef_ok
  from work.funda as f left join work.firmrat as r on f.code=r.code and f.year_=r.year_
  left join work.ratecoef as c on f.year_=c.year_
  left join work.ciqfirmid as h on f.code=h.code and f.year_=h.year_;
quit;
data work.ratingall;
  set work.ratingall0;
  if missing(rated) then do;
    if ciq_linked=1 and std_status not in ('ambiguous','unmapped')
      and fc_status not in ('ambiguous','unmapped') then rated=0;
    else rated=.;
  end;
  rating_used=rating;
  if missing(rating) and rated=0 and coef_ok=1 and assets>0
      and not missing(intercept) and not missing(ca) and not missing(cn)
      and not missing(cl) and not missing(cd) and not missing(ni_ta)
      and not missing(ltd_ta) and not missing(dividend) then do;
    pred=intercept+ca*assets+cn*ni_ta+cl*ltd_ta+cd*dividend;
    if not missing(pred) then do;
      pred=round(pred,1);
      if pred<2 then pred=2;
      if pred>27 then pred=27;
      rating_used=pred;
      rating_source='predicted';
    end;
  end;
  if not missing(rating_used) then ig=(rating_used<=11); else ig=.;
  rated_company=rated;
  if missing(rated_company) and ciq_company_link=1
      and std_status not in ('ambiguous','unmapped')
      and fc_status not in ('ambiguous','unmapped') then rated_company=0;
  rating_used_company=rating_used;
  pred_company=.;
  if missing(rating_used_company) and rated_company=0 and coef_ok=1 and assets>0
      and not missing(intercept) and not missing(ca) and not missing(cn)
      and not missing(cl) and not missing(cd) and not missing(ni_ta)
      and not missing(ltd_ta) and not missing(dividend) then do;
    pred_company=intercept+ca*assets+cn*ni_ta+cl*ltd_ta+cd*dividend;
    if not missing(pred_company) then do;
      pred_company=round(pred_company,1);
      if pred_company<2 then pred_company=2;
      if pred_company>27 then pred_company=27;
      rating_used_company=pred_company;
    end;
  end;
  if not missing(rating_used_company) then ig_company=(rating_used_company<=11); else ig_company=.;
  keep code year_ rating rated rating_used rating_source ig ciq_linked std_rating fc_rating
       std_status fc_status grade_disagree pred coef_ok ciq_company_link
       rated_company rating_used_company ig_company pred_company;
run;
proc sql;
  select year_,count(*) as firmyears,
         sum(ciq_company_link=1) as strong_company_id,
         sum(ciq_company_link=1 and ciq_linked=1) as rating_entity_link,
         sum(ciq_company_link=1 and missing(ciq_linked)) as no_rating_entity_row,
         sum(ciq_linked=1 and rated=1) as observed_rated,
         sum(ciq_linked=1 and rated=0) as linked_unrated,
         sum(not missing(rated_company)) as coverage_alt_grade_status
  from work.ratingall group by year_ order by year_;
quit;

/* Country-year ratings: strict sovereign entities, historical ICR global-scale events, no backfill. */
data work.yearset; do year_=2000 to 2007; output; end; run;
proc sql;
  create table work.sov_events as
  select i.countrycode as iso3,r.ratingdate,r.ratingtime,r.ratingdetailid,
         r.ratingsymbol,r.ratingtypecode,r.ratingactionword
  from ciq.wrds_entity_info as i inner join ciq.wrds_erating as r on i.entity_id=r.entity_id
  where i.subsectorcode='SOV' and r.ratingtypecode in ('FCLONG','STDLONG')
    and r.orgdebttypecode='ICR' and r.longtermflag=1 and r.globalornationalscaleind='G'
    and not missing(r.ratingdate);
  create table work.sovyr as
  select a.iso3,y.year_,a.ratingtypecode,max(a.ratingdate) as ratingdate format=yymmdd10.
  from work.sov_events as a, work.yearset as y
  where a.ratingdate<=mdy(12,31,y.year_)
  group by a.iso3,y.year_,a.ratingtypecode;
  create table work.sovlast as
  select a.*,y.year_ from work.sov_events as a inner join work.sovyr as y
    on a.iso3=y.iso3 and a.ratingtypecode=y.ratingtypecode and a.ratingdate=y.ratingdate;
  create table work.sov_ties as
  select iso3,year_,ratingtypecode,ratingdate,ratingtime,count(*) as n_events
  from work.sovlast group by iso3,year_,ratingtypecode,ratingdate,ratingtime having count(*)>1;
quit;
proc sort data=work.sovlast; by iso3 year_ ratingtypecode ratingdate ratingtime ratingdetailid; run;
data work.sovrating0;
  set work.sovlast; by iso3 year_ ratingtypecode ratingdate ratingtime ratingdetailid;
  if last.ratingtypecode;
  length sym $12; sym=upcase(compress(strip(ratingsymbol)));
  sovrating=.;
  select(sym);
    when('AAA') sovrating=2; when('AA+') sovrating=3; when('AA') sovrating=4; when('AA-','AA−') sovrating=5;
    when('A+') sovrating=6; when('A') sovrating=7; when('A-','A−') sovrating=8;
    when('BBB+') sovrating=9; when('BBB') sovrating=10; when('BBB-','BBB−') sovrating=11;
    when('BB+') sovrating=12; when('BB') sovrating=13; when('BB-','BB−') sovrating=14;
    when('B+') sovrating=15; when('B') sovrating=16; when('B-','B−') sovrating=17;
    when('CCC+') sovrating=18; when('CCC') sovrating=19; when('CCC-','CCC−') sovrating=20;
    when('CC') sovrating=21; when('C') sovrating=22; when('SD') sovrating=26; when('D') sovrating=27;
    otherwise;
  end;
  if not missing(sovrating) then sovlog=log(20)*(27-sovrating)/25; else sovlog=.;
run;
proc sql;
  create table work.sovwide as
  select iso3,year_,
    max(case when ratingtypecode='FCLONG' then sovrating else . end) as sovrating,
    max(case when ratingtypecode='FCLONG' then sovlog else . end) as sovlog,
    max(case when ratingtypecode='STDLONG' then sovrating else . end) as sovrating_std,
    max(case when ratingtypecode='STDLONG' then sovlog else . end) as sovlog_std
  from work.sovrating0 group by iso3,year_;
  select ratingtypecode,count(*) as countryyears,sum(missing(sovrating)) as unrated_events
  from work.sovrating0 group by ratingtypecode;
quit;

/* IFRS status history is preserved back through the available annual files. ITEM07536=23 is IFRS. */
data work.ifrshist;
  set ws.wrds_ws_funda(keep=code year_ freq item7536 item5350
      where=(freq='A' and year_ between 1980 and 2007));
  if missing(code) or missing(year_) or missing(item5350) then delete;
  first_ifrs=(item7536 in (2,6,8,12,16,18,19,23));
  first_ifrs23=(item7536=23);
  if first_ifrs or first_ifrs23;
  first_ifrs_date=item5350;
  keep code year_ first_ifrs first_ifrs23 first_ifrs_date;
  format first_ifrs_date yymmdd10.;
run;
proc sql;
  create table work.firstifrs as
  select code,min(case when first_ifrs=1 then first_ifrs_date else . end) as first_ifrs_date format=yymmdd10.,
         min(case when first_ifrs23=1 then first_ifrs_date else . end) as first_ifrs23_date format=yymmdd10.
  from work.ifrshist group by code;
quit;

/* Financial inputs: firm accounting controls lag by one Worldscope annual label. */
proc sql;
  create table work.fundac0 as
  select f.*,p.netincome as lag_ni,p.doccurrency as lag_currency
  from work.funda as f left join work.funda as p
    on f.code=p.code and f.year_=p.year_+1;
  create table work.fundac1 as
  select f.*,c.iso3,c.sic4
  from work.fundac0 as f left join work.company as c on f.code=c.code;
quit;
data work.fundac;
  set work.fundac1;
  wc=currentassets-currentliab;
  o_wc=.; o_clca=.; o_ni=.; oscore=.; oscore_zero0=.;
  if assets>0 then o_wc=wc/assets;
  if currentassets>0 then o_clca=currentliab/currentassets;
  if not missing(doccurrency) and not missing(lag_currency)
      and not missing(netincome) and not missing(lag_ni) and doccurrency=lag_currency then do;
    den_ni=abs(netincome)+abs(lag_ni);
    if den_ni>0 then o_ni=(netincome-lag_ni)/den_ni;
  end;
  if assets>0 and not missing(liabilities) and not missing(o_wc) and not missing(o_clca)
      and not missing(o_ni) then do;
    oscore=-1.32-.407*log(assets)+6.03*(liabilities/assets)-1.43*o_wc
      +.076*o_clca-1.72*(liabilities>assets)-.521*o_ni;
    oscore_zero0=oscore;
  end;
  if assets>0 and not missing(liabilities) and not missing(o_wc) and not missing(o_clca)
      and missing(o_ni) and not missing(netincome) and not missing(lag_ni)
      and not missing(doccurrency) and not missing(lag_currency)
      and doccurrency=lag_currency and abs(netincome)+abs(lag_ni)=0 then do;
    oscore_zero0=-1.32-.407*log(assets)+6.03*(liabilities/assets)-1.43*o_wc
      +.076*o_clca-1.72*(liabilities>assets);
  end;
  sic2=floor(sic4/100);
  keep code year_ fye iso3 sic4 sic2 assets liabilities ltd equity ppe currentassets currentliab
       netincome ebit assetsusd dividend accounting doccurrency marketcap levratio size tangibility
       roa mb returns rivol oscore oscore_zero0;
  format fye yymmdd10.;
run;
proc sql;
  select count(*) as control_rows,count(distinct code) as control_codes,
         sum(missing(fye)) as missing_fye,sum(missing(oscore)) as oscore_missing,
         sum(missing(oscore_zero0)) as oscore_zero0_missing,
         sum(missing(iso3)) as country_missing
  from work.fundac;
quit;

/* Compustat North America S&P domestic issuer ratings are a US-only source sensitivity. */
data work.ch_gvkey;
  set cih.wrds_gvkey(keep=companyid gvkey startdate enddate);
  if missing(companyid) or missing(gvkey) then delete;
  gvkey=upcase(strip(gvkey));
run;
proc sql;
  create table work.ws_gvkey0 as
  select c.code,c.year_,c.fye,g.gvkey
  from work.cilink as c inner join work.fundac as f
    on c.code=f.code and c.year_=f.year_ and c.fye=f.fye and f.iso3='USA'
  inner join work.ch_gvkey as g on c.companyid=g.companyid
  where not missing(c.companyid) and not missing(c.fye)
    and (missing(g.startdate) or g.startdate<=c.fye)
    and (missing(g.enddate) or g.enddate>=c.fye);
  create table work.ws_gvkey_count as
  select code,year_,count(distinct gvkey) as n_gvkey,max(gvkey) as gvkey
  from work.ws_gvkey0 group by code,year_;
quit;
data work.sprate_src;
  set cr.adsprate(keep=gvkey datadate splticrm where=(datadate<='31dec2007'd));
  gvkey=upcase(strip(gvkey));
  if missing(gvkey) or missing(datadate) then delete;
run;
proc sql;
  create table work.spratehit as
  select w.code,w.year_,f.fye,w.gvkey,r.datadate,r.splticrm
  from work.ws_gvkey_count as w inner join work.sprate_src as r on w.gvkey=r.gvkey
  inner join work.funda as f on w.code=f.code and w.year_=f.year_
  where w.n_gvkey=1 and r.datadate<=f.fye;
  create table work.spratelast as
  select code,year_,max(datadate) as datadate
  from work.spratehit group by code,year_;
  create table work.spratekey as
  select h.code,h.year_,h.datadate,
         count(distinct upcase(strip(h.splticrm))) as n_symbols,
         max(upcase(strip(h.splticrm))) as rtsym
  from work.spratehit as h inner join work.spratelast as l
    on h.code=l.code and h.year_=l.year_ and h.datadate=l.datadate
  group by h.code,h.year_,h.datadate;
quit;
data work.compsnprating;
  set work.spratekey;
  length comp_status $16;
  comp_rating=.; comp_status='unmapped';
  if n_symbols>1 then comp_status='ambiguous';
  else if rtsym in ('NR','NR/NR','R','NR/NA') then comp_status='not_rated';
  else do;
    select(rtsym);
      when('AAA') comp_rating=2; when('AA+') comp_rating=3; when('AA') comp_rating=4; when('AA-','AA−') comp_rating=5;
      when('A+') comp_rating=6; when('A') comp_rating=7; when('A-','A−') comp_rating=8;
      when('BBB+') comp_rating=9; when('BBB') comp_rating=10; when('BBB-','BBB−') comp_rating=11;
      when('BB+') comp_rating=12; when('BB') comp_rating=13; when('BB-','BB−') comp_rating=14;
      when('B+') comp_rating=15; when('B') comp_rating=16; when('B-','B−') comp_rating=17;
      when('CCC+') comp_rating=18; when('CCC') comp_rating=19; when('CCC-','CCC−') comp_rating=20;
      when('CC') comp_rating=21; when('C') comp_rating=22; when('SD') comp_rating=26; when('D') comp_rating=27;
      otherwise;
    end;
    if not missing(comp_rating) then comp_status='rated';
  end;
  format datadate yymmdd10.;
run;
proc sql;
  create table work.ratingall_comp0 as
  select r.*,c.comp_rating,c.comp_status,c.datadate as comp_rating_date,
         g.n_gvkey as comp_gvkey_candidates
  from work.ratingall as r left join work.compsnprating as c
    on r.code=c.code and r.year_=c.year_
  left join work.ws_gvkey_count as g on r.code=g.code and r.year_=g.year_;
  select n_gvkey,count(*) as firmyears from work.ws_gvkey_count group by n_gvkey;
  select comp_status,count(*) as firmyears from work.compsnprating group by comp_status;
quit;
data work.ratingall;
  set work.ratingall_comp0;
  rating_used_comp=rating_used;
  if not missing(comp_rating) then rating_used_comp=comp_rating;
  if not missing(rating_used_comp) then ig_comp=(rating_used_comp<=11); else ig_comp=.;
  if not missing(comp_rating) then rated_comp=1;
  else if not missing(rated) then rated_comp=rated;
  else rated_comp=.;
  keep code year_ rating rated rating_used rating_source ig ciq_linked std_rating fc_rating
       std_status fc_status grade_disagree pred coef_ok ciq_company_link
       rated_company rating_used_company ig_company pred_company
       comp_rating comp_status comp_rating_date
       comp_gvkey_candidates rating_used_comp ig_comp rated_comp;
  format comp_rating_date yymmdd10.;
run;

/* Eligible source events: SDC principal and TOTDOLAMT are USD millions; Dealscan FACILITYAMT is USD dollars. */
data work.bondevent;
  length issueid $24 debt_type $1 source_market $80;
  set work.blink;
  if (missing(code) and missing(code_alt)) or publicmkt ne 1 or private_mkt=1 or debtsecurity ne 1 or callclass ne 1 or cvtflag ne 0 then delete;
  if index(upcase(strip(registration_status)),'WITHDRAW')>0 then delete;
  debt_type='B'; issue_date=master_deal_date; issueyear=dealyear;
  amount_usd=.; amount_tot_usd=.;
  if principalamount>0 then amount_usd=principalamount*1000000;
  if totdolamt>0 then amount_tot_usd=totdolamt*1000000;
  source_market=strip(market);
  keep issueid debt_type code code_alt issue_date issueyear amount_usd amount_tot_usd
       source_market master_deal_no principalamount totdolamt linkroute;
  format issue_date yymmdd10.;
run;
data work.privatebondevent;
  length issueid $24 debt_type $1 source_market $80;
  set work.blink;
  if (missing(code) and missing(code_alt)) or publicmkt ne 0 or private_mkt ne 1
      or debtsecurity ne 1 or callclass ne 1 or cvtflag ne 0 then delete;
  if index(upcase(strip(registration_status)),'WITHDRAW')>0 then delete;
  debt_type='B'; issue_date=master_deal_date; issueyear=dealyear;
  amount_usd=.; amount_tot_usd=.;
  if principalamount>0 then amount_usd=principalamount*1000000;
  if totdolamt>0 then amount_tot_usd=totdolamt*1000000;
  source_market=strip(market);
  keep issueid debt_type code code_alt issue_date issueyear amount_usd amount_tot_usd
       source_market master_deal_no principalamount totdolamt linkroute;
  format issue_date yymmdd10.;
run;
/* Broader public debt history retains callable and convertible public debt for capital-access diagnostics. */
data work.publicbond_all;
  length issueid $24;
  set work.blink;
  if (missing(code) and missing(code_alt)) or publicmkt ne 1 or debtsecurity_broad ne 1 then delete;
  if index(upcase(strip(registration_status)),'WITHDRAW')>0 then delete;
  issue_date=master_deal_date; issueyear=dealyear;
  keep issueid code code_alt issue_date issueyear callclass cvtflag linkroute
       principalamount totdolamt security;
  format issue_date yymmdd10.;
run;
proc sql;
  select count(*) as all_public_debt_history,
         sum(callclass=1 and cvtflag=0) as straight_noncallable_rows,
         sum(missing(callclass) or callclass ne 1 or missing(cvtflag) or cvtflag ne 0) as outside_baseline_subset,
         sum(missing(callclass)) as missing_call_class,
         sum(missing(cvtflag)) as missing_conversion_flag
  from work.publicbond_all;
quit;
data work.bondevent_broad;
  length debt_type $1 source_market $80;
  set work.publicbond_all;
  if callclass ne 1 or cvtflag ne 0 then delete;
  debt_type='B'; amount_usd=.; amount_tot_usd=.;
  if principalamount>0 then amount_usd=principalamount*1000000;
  if totdolamt>0 then amount_tot_usd=totdolamt*1000000;
  source_market='Positive public SDC bond or MTN';
  keep issueid debt_type code code_alt issue_date issueyear amount_usd amount_tot_usd
       source_market security linkroute;
run;
data work.loanevent;
  length debt_type $1 source_market $80;
  set work.llink_alt;
  if missing(code) and missing(code_alt) then delete;
  debt_type='L'; issue_date=facilitystartdate; issueyear=dealyear;
  amount_usd=.; amount_tot_usd=.;
  if facilityamt>0 then amount_usd=facilityamt;
  linkroute=linkroute_alt; source_market='Dealscan senior facility';
  keep issueid debt_type code code_alt issue_date issueyear amount_usd amount_tot_usd
       source_market facilityid facilityamt linkroute;
  format issue_date yymmdd10.;
run;
data work.debt_events0;
  length issueid $24 debt_type $1 source_market $80;
  set work.bondevent work.loanevent;
run;
data work.debt_events_broad0;
  length issueid $24 debt_type $1 source_market $80;
  set work.bondevent_broad work.loanevent;
run;
proc sort data=work.debt_events0 out=work.debt_events nodupkey;
  by issueid;
run;
proc sort data=work.debt_events_broad0 out=work.debt_events_broad nodupkey;
  by issueid;
run;
proc sql;
  select debt_type,count(*) as events,count(distinct code) as issuers,
         min(issueyear) as earliest_observed_year,max(issueyear) as latest_observed_year,
         sum(issueyear<2000) as preperiod_events,
         sum(missing(amount_usd)) as amount_missing,
         sum(not missing(amount_usd) and amount_usd<=0) as amount_nonpositive
  from work.debt_events group by debt_type;
  select min(master_deal_date) as first_sdc_date format=yymmdd10.,
         max(master_deal_date) as last_sdc_date format=yymmdd10.,
         min(dealyear) as earliest_public_bond_year,
         sum(dealyear<2000) as historical_public_bond_rows,
         count(distinct code) as issuer_links
  from work.blink where publicmkt=1 and debtsecurity=1 and not missing(code);
  select registration_status,market,count(*) as public_rows
  from work.blink where publicmkt=1 group by registration_status,market;
quit;
/* Country scope is the Table 2 union: 34 WDI sample countries plus Taiwan, whose WDI value is absent. */
proc sql;
  create table work.scope0 as select distinct code as iso3 from work.wb1;
quit;
data work.country_scope;
  set work.scope0 end=eof;
  output;
  if eof then do; iso3='TWN'; output; end;
run;

/* Country >=20 is calculated separately for bonds and loans on raw events with complete core firm controls. */
proc sql;
  create table work.source_main0 as
  select e.issueid,e.debt_type,e.code,e.code_alt,e.issue_date,e.issueyear,e.amount_usd,e.amount_tot_usd,
         e.linkroute,f.fye as control_fye,f.iso3,f.sic4,f.levratio,f.size,f.tangibility,f.mb,f.roa,
         f.returns,f.rivol,f.oscore,f.accounting,r.ig,r.rated,r.ig_company,r.rated_company
  from work.debt_events as e left join work.fundac as f
    on e.code=f.code and f.year_=e.issueyear-1
  left join work.ratingall as r on e.code=r.code and r.year_=e.issueyear-1
  where e.issueyear between 2000 and 2007 and not missing(e.code);
  create table work.source_alt0 as
  select e.issueid,e.debt_type,e.code_alt as code,e.code as maincode,e.code_alt,
         e.issue_date,e.issueyear,e.amount_usd,e.amount_tot_usd,e.linkroute,
         f.fye as control_fye,f.iso3,f.sic4,f.levratio,f.size,f.tangibility,f.mb,f.roa,
         f.returns,f.rivol,f.oscore,f.accounting,r.ig,r.rated,r.ig_company,r.rated_company
  from work.debt_events as e left join work.fundac as f
    on e.code_alt=f.code and f.year_=e.issueyear-1
  left join work.ratingall as r on e.code_alt=r.code and r.year_=e.issueyear-1
  where e.issueyear between 2000 and 2007 and not missing(e.code_alt);
  create table work.source_private0 as
  select e.issueid,e.debt_type,e.code,e.code_alt,e.issue_date,e.issueyear,e.amount_usd,e.amount_tot_usd,
         e.linkroute,f.fye as control_fye,f.iso3,f.sic4,f.levratio,f.size,f.tangibility,f.mb,f.roa,
         f.returns,f.rivol,f.oscore,f.accounting,r.ig,r.rated,r.ig_company,r.rated_company
  from work.privatebondevent as e left join work.fundac as f
    on e.code=f.code and f.year_=e.issueyear-1
  left join work.ratingall as r on e.code=r.code and r.year_=e.issueyear-1
  where e.issueyear between 2000 and 2007 and not missing(e.code);
  create table work.source_private_alt0 as
  select e.issueid,e.debt_type,e.code_alt as code,e.code as maincode,e.code_alt,
         e.issue_date,e.issueyear,e.amount_usd,e.amount_tot_usd,e.linkroute,
         f.fye as control_fye,f.iso3,f.sic4,f.levratio,f.size,f.tangibility,f.mb,f.roa,
         f.returns,f.rivol,f.oscore,f.accounting,r.ig,r.rated,r.ig_company,r.rated_company
  from work.privatebondevent as e left join work.fundac as f
    on e.code_alt=f.code and f.year_=e.issueyear-1
  left join work.ratingall as r on e.code_alt=r.code and r.year_=e.issueyear-1
  where e.issueyear between 2000 and 2007 and not missing(e.code_alt);
  create table work.source_broad0 as
  select e.issueid,e.debt_type,e.code,e.code_alt,e.issue_date,e.issueyear,e.amount_usd,e.amount_tot_usd,
         e.linkroute,e.security,f.fye as control_fye,f.iso3,f.sic4,f.levratio,f.size,
         f.tangibility,f.mb,f.roa,f.returns,f.rivol,f.oscore,f.accounting,r.ig,r.rated
  from work.debt_events_broad as e left join work.fundac as f
    on e.code=f.code and f.year_=e.issueyear-1
  left join work.ratingall as r on e.code=r.code and r.year_=e.issueyear-1
  where e.issueyear between 2000 and 2007 and not missing(e.code);
quit;
data work.source_main;
  set work.source_main0;
  core_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig) and not missing(rated)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
  core_company_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig_company) and not missing(rated_company)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
run;
data work.source_alt;
  set work.source_alt0;
  core_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig) and not missing(rated)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
  core_company_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig_company) and not missing(rated_company)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
run;
data work.source_private;
  set work.source_private0;
  core_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig) and not missing(rated)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
  core_company_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig_company) and not missing(rated_company)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
run;
data work.source_private_alt;
  set work.source_private_alt0;
  core_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig) and not missing(rated)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
  core_company_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig_company) and not missing(rated_company)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
run;
data work.source_broad;
  set work.source_broad0;
  core_ok=(not missing(control_fye) and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns)
    and not missing(rivol) and not missing(oscore) and not missing(ig) and not missing(rated)
    and not missing(accounting) and not missing(sic4) and not (sic4>=6000 and sic4<=6999)
    and not missing(iso3));
run;
proc sql;
  create table work.source_count as
  select a.debt_type,a.iso3,count(*) as country_n
  from work.source_main as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_ok=1 group by a.debt_type,a.iso3;
  create table work.source_count_alt as
  select a.debt_type,a.iso3,count(*) as country_n
  from work.source_alt as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_ok=1 group by a.debt_type,a.iso3;
  create table work.source_count_company as
  select a.debt_type,a.iso3,count(*) as country_n
  from work.source_main as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_company_ok=1 group by a.debt_type,a.iso3;
  create table work.source_count_combined as
  select a.iso3,count(*) as country_n
  from work.source_main as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_ok=1 group by a.iso3;
  create table work.source_count_broad as
  select a.debt_type,a.iso3,count(*) as country_n
  from work.source_broad as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_ok=1 group by a.debt_type,a.iso3;
  create table work.model_events as
  select a.* from work.source_main as a inner join work.source_count as n
    on a.debt_type=n.debt_type and a.iso3=n.iso3
  where a.core_ok=1 and n.country_n>=20;
  create table work.model_events_alt as
  select a.* from work.source_alt as a inner join work.source_count_alt as n
    on a.debt_type=n.debt_type and a.iso3=n.iso3
  where a.core_ok=1 and n.country_n>=20;
  create table work.model_events_company as
  select a.* from work.source_main as a inner join work.source_count_company as n
    on a.debt_type=n.debt_type and a.iso3=n.iso3
  where a.core_company_ok=1 and n.country_n>=20;
  create table work.model_events_pooled as
  select a.* from work.source_main as a inner join work.source_count_combined as n on a.iso3=n.iso3
  where a.core_ok=1 and n.country_n>=20;
  create table work.model_events_all as
  select a.* from work.source_main as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_ok=1;
  create table work.model_events_broad as
  select a.* from work.source_broad as a inner join work.source_count_broad as n
    on a.debt_type=n.debt_type and a.iso3=n.iso3
  where a.core_ok=1 and n.country_n>=20;
  create table work.model_events_company_all as
  select a.* from work.source_main as a inner join work.country_scope as c on a.iso3=c.iso3
  where a.core_company_ok=1;
  select debt_type,linkroute,count(*) as screened_events,
         sum(not missing(issue_date) and not missing(control_fye) and issue_date<=control_fye) as issue_on_before_control_fye,
         sum(not missing(issue_date) and not missing(control_fye) and issue_date>control_fye) as issue_after_control_fye
  from work.model_events group by debt_type,linkroute order by debt_type,linkroute;
  select 'main_20' as sample,debt_type,count(*) as eligible_events,count(distinct iso3) as eligible_countries
  from work.model_events group by debt_type;
  select 'main_no_cut' as sample,debt_type,count(*) as eligible_events,count(distinct iso3) as eligible_countries
  from work.model_events_all group by debt_type;
  select 'company_id_coverage_20' as sample,debt_type,count(*) as eligible_events,count(distinct iso3) as eligible_countries
  from work.model_events_company group by debt_type;
  select 'pooled_20_sensitivity' as sample,debt_type,count(*) as eligible_events,count(distinct iso3) as eligible_countries
  from work.model_events_pooled group by debt_type;
  select 'company_id_coverage_no_cut' as sample,debt_type,count(*) as eligible_events,count(distinct iso3) as eligible_countries
  from work.model_events_company_all group by debt_type;
  select 'broad_bond_mtn_20' as sample,debt_type,count(*) as eligible_events,count(distinct iso3) as eligible_countries
  from work.model_events_broad group by debt_type;
  select e.security,count(*) as rows_after_link_core_20,
         sum(case when not missing(m.adoption) and not missing(f.first_ifrs_date)
             and e.control_fye>=m.adoption and f.first_ifrs_date>=m.adoption
             and e.accounting in (2,6,8,12,16,18,19,23) then 1 else 0 end) as mandatory_rows
  from work.model_events_broad as e left join work.mandate0 as m on e.iso3=m.iso3
  left join work.firstifrs as f on e.code=f.code
  where e.debt_type='B' group by e.security order by rows_after_link_core_20 desc;
  select e.debt_type,e.iso3,count(*) as event_n,
         sum(case when not missing(m.adoption) and not missing(f.first_ifrs_date)
             and e.control_fye>=m.adoption and f.first_ifrs_date>=m.adoption
             and e.accounting in (2,6,8,12,16,18,19,23) then 1 else 0 end) as mandatory_n
  from work.model_events as e left join work.mandate0 as m on e.iso3=m.iso3
  left join work.firstifrs as f on e.code=f.code group by e.debt_type,e.iso3;
  select e.debt_type,e.iso3,count(*) as event_n,
         sum(case when not missing(m.adoption) and not missing(f.first_ifrs_date)
             and e.control_fye>=m.adoption and f.first_ifrs_date>=m.adoption
             and e.accounting in (2,6,8,12,16,18,19,23) then 1 else 0 end) as mandatory_n
  from work.model_events_all as e left join work.mandate0 as m on e.iso3=m.iso3
  left join work.firstifrs as f on e.code=f.code group by e.debt_type,e.iso3;
  select e.debt_type,e.iso3,count(*) as event_n,
         sum(case when not missing(m.adoption) and not missing(f.first_ifrs_date)
             and e.control_fye>=m.adoption and f.first_ifrs_date>=m.adoption
             and e.accounting in (2,6,8,12,16,18,19,23) then 1 else 0 end) as mandatory_n
  from work.model_events_company as e left join work.mandate0 as m on e.iso3=m.iso3
  left join work.firstifrs as f on e.code=f.code group by e.debt_type,e.iso3;
  select e.debt_type,e.iso3,count(*) as event_n,
         sum(case when not missing(m.adoption) and not missing(f.first_ifrs_date)
             and e.control_fye>=m.adoption and f.first_ifrs_date>=m.adoption
             and e.accounting in (2,6,8,12,16,18,19,23) then 1 else 0 end) as mandatory_n
  from work.model_events_pooled as e left join work.mandate0 as m on e.iso3=m.iso3
  left join work.firstifrs as f on e.code=f.code group by e.debt_type,e.iso3;
  select e.debt_type,e.iso3,count(*) as event_n,
         sum(case when not missing(m.adoption) and not missing(f.first_ifrs_date)
             and e.control_fye>=m.adoption and f.first_ifrs_date>=m.adoption
             and e.accounting in (2,6,8,12,16,18,19,23) then 1 else 0 end) as mandatory_n
  from work.model_events_company_all as e left join work.mandate0 as m on e.iso3=m.iso3
  left join work.firstifrs as f on e.code=f.code group by e.debt_type,e.iso3;
  create table work.model_private as
   select a.* from work.source_private as a inner join work.source_count as n
     on n.debt_type='B' and a.iso3=n.iso3
   where a.core_ok=1 and n.country_n>=20;
   create table work.model_private_alt as
   select a.* from work.source_private_alt as a inner join work.source_count_alt as n
     on n.debt_type='B' and a.iso3=n.iso3
   where a.core_ok=1 and n.country_n>=20;
   select debt_type,count(*) as pre_dedup_rows,count(distinct code) as issuers
  from work.model_events group by debt_type;
  select debt_type,iso3,country_n from work.source_count order by debt_type,iso3;
quit;
data work.model_events_clean;
  set work.model_events;
  drop control_fye iso3 sic4 levratio size tangibility mb roa returns rivol oscore accounting ig rated core_ok;
run;
data work.model_events; set work.model_events_clean; run;
data work.model_events_alt_clean;
  set work.model_events_alt;
  drop control_fye iso3 sic4 levratio size tangibility mb roa returns rivol oscore accounting ig rated core_ok;
run;
data work.model_events_alt; set work.model_events_alt_clean; run;
proc sql;
  create table work.priorpub as
  select code,min(issueyear) as first_public_year,min(issue_date) as first_public_date format=yymmdd10.
  from work.bondevent where not missing(code) group by code;
  create table work.priorpub_alt as
  select code_alt as code,min(issueyear) as first_public_year,min(issue_date) as first_public_date format=yymmdd10.
  from work.bondevent where not missing(code_alt) group by code_alt;
  create table work.priorpub_any as
  select code,min(issueyear) as first_public_any_year,
         min(issue_date) as first_public_any_date format=yymmdd10.
  from work.publicbond_all where not missing(code) group by code;
  create table work.priorpub_any_alt as
  select code_alt as code,min(issueyear) as first_public_any_year,
         min(issue_date) as first_public_any_date format=yymmdd10.
  from work.publicbond_all where not missing(code_alt) group by code_alt;
  create table work.finyear as
  select code,issueyear as year_,min(issue_date) as first_issue_date format=yymmdd10.,
    sum(debt_type='B') as nbond,sum(debt_type='L') as nloan,
    sum(case when debt_type='B' and amount_usd>0 then amount_usd else 0 end) as public_usd,
    sum(case when debt_type='B' and amount_tot_usd>0 then amount_tot_usd else 0 end) as public_tot_usd,
    sum(case when debt_type='L' and amount_usd>0 then amount_usd else 0 end) as private_usd,
    sum(case when debt_type='B' and (missing(amount_tot_usd) or amount_tot_usd<=0) then 1 else 0 end) as pub_bad_tot,
    sum(case when debt_type='B' and (missing(amount_usd) or amount_usd<=0) then 1 else 0 end) as pub_badamount,
    sum(case when debt_type='L' and (missing(amount_usd) or amount_usd<=0) then 1 else 0 end) as prv_badamount
  from work.model_events group by code,issueyear;
  create table work.finyear_alt as
  select code,issueyear as year_,min(issue_date) as first_issue_date format=yymmdd10.,
    sum(debt_type='B') as nbond,sum(debt_type='L') as nloan,
    sum(case when debt_type='B' and amount_usd>0 then amount_usd else 0 end) as public_usd,
    sum(case when debt_type='B' and amount_tot_usd>0 then amount_tot_usd else 0 end) as public_tot_usd,
    sum(case when debt_type='L' and amount_usd>0 then amount_usd else 0 end) as private_usd,
    sum(case when debt_type='B' and (missing(amount_tot_usd) or amount_tot_usd<=0) then 1 else 0 end) as pub_bad_tot,
    sum(case when debt_type='B' and (missing(amount_usd) or amount_usd<=0) then 1 else 0 end) as pub_badamount,
    sum(case when debt_type='L' and (missing(amount_usd) or amount_usd<=0) then 1 else 0 end) as prv_badamount
  from work.model_events_alt group by code,issueyear;
  create table work.privateyear as
  select code,issueyear as year_,count(*) as n_private_bond,
    sum(case when amount_usd>0 then amount_usd else 0 end) as private_bond_usd,
    sum(case when amount_tot_usd>0 then amount_tot_usd else 0 end) as private_bond_tot_usd,
    sum(case when missing(amount_usd) or amount_usd<=0 then 1 else 0 end) as private_bond_bad,
    sum(case when missing(amount_tot_usd) or amount_tot_usd<=0 then 1 else 0 end) as private_bond_bad_tot
  from work.model_private group by code,issueyear;
  create table work.privateyear_alt as
  select code,issueyear as year_,count(*) as n_private_bond,
    sum(case when amount_usd>0 then amount_usd else 0 end) as private_bond_usd,
    sum(case when amount_tot_usd>0 then amount_tot_usd else 0 end) as private_bond_tot_usd,
    sum(case when missing(amount_usd) or amount_usd<=0 then 1 else 0 end) as private_bond_bad,
    sum(case when missing(amount_tot_usd) or amount_tot_usd<=0 then 1 else 0 end) as private_bond_bad_tot
  from work.model_private_alt group by code,issueyear;

quit;
proc sort data=work.finyear; by code year_; run;
proc sort data=work.privateyear; by code year_; run;
proc sort data=work.finyear_alt; by code year_; run;
proc sort data=work.privateyear_alt; by code year_; run;
data work.finyear_broad;
  merge work.finyear(in=a) work.privateyear;
  by code year_;
  if a;
  if missing(n_private_bond) then do; n_private_bond=0; private_bond_usd=0; private_bond_bad=0; end;
run;
data work.finyear_alt_broad;
  merge work.finyear_alt(in=a) work.privateyear_alt;
  by code year_;
  if a;
  if missing(n_private_bond) then do; n_private_bond=0; private_bond_usd=0; private_bond_bad=0; end;
run;


/* The issue-level specification removes same-firm, same-type issues within one calendar year. */
proc sort data=work.model_events(where=(not missing(code))) out=work.issue_order;
  by code debt_type issue_date issueid;
run;
data work.issue_dedup;
  retain last_kept_date;
  set work.issue_order; by code debt_type;
  if first.debt_type then call missing(last_kept_date);
  if not missing(issue_date) and
      (missing(last_kept_date) or issue_date>=intnx('year',last_kept_date,1,'same')) then do;
    last_kept_date=issue_date;
    output;
  end;
  drop last_kept_date;
run;
proc sort data=work.model_events_alt out=work.issue_alt_order;
  by code debt_type issue_date issueid;
run;
data work.issue_alt_dedup;
  retain last_kept_date;
  set work.issue_alt_order; by code debt_type;
  if first.debt_type then call missing(last_kept_date);
  if not missing(issue_date) and
      (missing(last_kept_date) or issue_date>=intnx('year',last_kept_date,1,'same')) then do;
    last_kept_date=issue_date;
    analysis_code=code;
    output;
  end;
  drop last_kept_date;
run;
proc sql;
  select debt_type,count(*) as issue_rows_before_window
  from work.issue_order group by debt_type;
  select debt_type,count(*) as issue_rows_after_window
  from work.issue_dedup group by debt_type;
  select debt_type,count(*) as issue_rows_before_window_linkalt
  from work.issue_alt_order group by debt_type;
  select debt_type,count(*) as issue_rows_after_window_linkalt
  from work.issue_alt_dedup group by debt_type;
quit;

/* Attach lagged firm controls and issue-year country controls, retaining a separately re-linked financing version. */
proc sql;
  create table work.issue0 as
  select i.*,f.fye as control_fye,f.iso3,f.sic4,f.sic2,
         f.levratio,f.size,f.tangibility,f.mb,f.roa,f.returns,f.rivol,
         f.oscore,f.oscore_zero0,f.accounting,f.doccurrency,f.marketcap,
         r.rating_used as firm_rating,r.ig,r.rated,r.rating_used_company,
         r.ig_comp,r.rated_comp,r.rating_used_comp,
         fi.first_ifrs_date,fi.first_ifrs23_date,m.ann,m.adoption,g.gdpgrowth,co.iso3 as scope_iso3,
         s.sovrating as country_rating,s.sovlog as country_rating_log,
         s.sovrating_std as country_rating_std,
         p.first_public_year,p.first_public_date,
         pa.first_public_any_year,pa.first_public_any_date
  from work.issue_dedup as i
  left join work.fundac as f on i.code=f.code and f.year_=i.issueyear-1
  left join work.ratingall as r on i.code=r.code and r.year_=i.issueyear-1
  left join work.firstifrs as fi on i.code=fi.code
  left join work.mandate0 as m on f.iso3=m.iso3
  left join work.country_scope as co on f.iso3=co.iso3
  left join work.growth as g on f.iso3=g.code and i.issueyear=g.year
  left join work.sovwide as s on f.iso3=s.iso3 and i.issueyear=s.year_
  left join work.priorpub as p on i.code=p.code
  left join work.priorpub_any as pa on i.code=pa.code;
  create table work.issue_alt0 as
  select i.*,f.fye as control_fye,f.iso3,f.sic4,f.sic2,
         f.levratio,f.size,f.tangibility,f.mb,f.roa,f.returns,f.rivol,
         f.oscore,f.oscore_zero0,f.accounting,f.doccurrency,f.marketcap,
         r.rating_used as firm_rating,r.ig,r.rated,r.rating_used_company,
         r.ig_comp,r.rated_comp,r.rating_used_comp,
         fi.first_ifrs_date,fi.first_ifrs23_date,m.ann,m.adoption,g.gdpgrowth,co.iso3 as scope_iso3,
         s.sovrating as country_rating,s.sovlog as country_rating_log,
         s.sovrating_std as country_rating_std,
         p.first_public_year,p.first_public_date,
         pa.first_public_any_year,pa.first_public_any_date
  from work.issue_alt_dedup as i
  left join work.fundac as f on i.analysis_code=f.code and f.year_=i.issueyear-1
  left join work.ratingall as r on i.analysis_code=r.code and r.year_=i.issueyear-1
  left join work.firstifrs as fi on i.analysis_code=fi.code
  left join work.mandate0 as m on f.iso3=m.iso3
  left join work.country_scope as co on f.iso3=co.iso3
  left join work.growth as g on f.iso3=g.code and i.issueyear=g.year
  left join work.sovwide as s on f.iso3=s.iso3 and i.issueyear=s.year_
  left join work.priorpub_alt as p on i.analysis_code=p.code
  left join work.priorpub_any_alt as pa on i.analysis_code=pa.code;
quit;
data work.issue_data;
  set work.issue0;
  code_main=code; public_dummy=(debt_type='B');
  if missing(accounting) then call missing(ifrs_now,ifrs23_now,usgaap);
  else do;
    ifrs_now=(accounting in (2,6,8,12,16,18,19,23));
    ifrs23_now=(accounting=23);
    usgaap=(iso3 ne 'USA' and accounting in (3,13,20));
  end;
  benchmark_excl=(missing(adoption) and not missing(first_ifrs_date));
  scope_ok=(not missing(scope_iso3) and not benchmark_excl);
  mandate_post=(not missing(adoption) and not missing(control_fye) and control_fye>=adoption);
  voluntary=(not missing(adoption) and not missing(first_ifrs_date) and first_ifrs_date<adoption and ifrs_now);
  first_mandatory=(mandate_post and ifrs_now and not missing(first_ifrs_date) and first_ifrs_date>=adoption);
  voluntary_x=voluntary*mandate_post;
  if missing(accounting) then call missing(first_mandatory,voluntary,voluntary_x,first_mandatory23,voluntary23,voluntary23_x);
  voluntary23=(not missing(adoption) and not missing(first_ifrs23_date) and first_ifrs23_date<adoption and ifrs23_now);
  voluntary23_x=voluntary23*mandate_post;
  first_mandatory23=(mandate_post and ifrs23_now and not missing(first_ifrs23_date) and first_ifrs23_date>=adoption);
  if missing(accounting) then call missing(first_mandatory23,voluntary23,voluntary23_x);
  capital_access=(not missing(first_public_year) and first_public_year<issueyear);
  capital_access_date=(not missing(first_public_date) and not missing(issue_date)
    and first_public_date<issue_date and first_public_date<=control_fye);
  capital_access_any_date=(not missing(first_public_any_date) and not missing(issue_date)
    and first_public_any_date<issue_date and first_public_any_date<=control_fye);
  countryyear=issueyear;
  indyear=sic2*100+issueyear;
  complete_issue=(not missing(control_fye) and not missing(public_dummy) and not missing(first_mandatory) and not missing(voluntary)
    and not missing(voluntary_x) and not missing(levratio) and not missing(size)
    and not missing(tangibility) and not missing(mb) and not missing(roa)
    and not missing(returns) and not missing(rivol) and not missing(oscore)
    and not missing(ig) and not missing(rated) and not missing(usgaap)
    and not missing(capital_access) and not missing(gdpgrowth) and not missing(country_rating)
    and not missing(iso3) and not missing(scope_ok) and scope_ok and not missing(indyear));
   complete_issue_comp=(complete_issue and not missing(ig_comp) and not missing(rated_comp));
run;
data work.issue_alt;
  set work.issue_alt0;
  code_main=analysis_code; code=analysis_code; public_dummy=(debt_type='B');
  if missing(accounting) then call missing(ifrs_now,ifrs23_now,usgaap);
  else do;
    ifrs_now=(accounting in (2,6,8,12,16,18,19,23));
    ifrs23_now=(accounting=23);
    usgaap=(iso3 ne 'USA' and accounting in (3,13,20));
  end;
  benchmark_excl=(missing(adoption) and not missing(first_ifrs_date));
  scope_ok=(not missing(scope_iso3) and not benchmark_excl);
  mandate_post=(not missing(adoption) and not missing(control_fye) and control_fye>=adoption);
  voluntary=(not missing(adoption) and not missing(first_ifrs_date) and first_ifrs_date<adoption and ifrs_now);
  first_mandatory=(mandate_post and ifrs_now and not missing(first_ifrs_date) and first_ifrs_date>=adoption);
  voluntary_x=voluntary*mandate_post;
  if missing(accounting) then call missing(first_mandatory,voluntary,voluntary_x,first_mandatory23,voluntary23,voluntary23_x);
  voluntary23=(not missing(adoption) and not missing(first_ifrs23_date) and first_ifrs23_date<adoption and ifrs23_now);
  voluntary23_x=voluntary23*mandate_post;
  first_mandatory23=(mandate_post and ifrs23_now and not missing(first_ifrs23_date) and first_ifrs23_date>=adoption);
  if missing(accounting) then call missing(first_mandatory23,voluntary23,voluntary23_x);
  capital_access=(not missing(first_public_year) and first_public_year<issueyear);
  capital_access_date=(not missing(first_public_date) and not missing(issue_date)
    and first_public_date<issue_date and first_public_date<=control_fye);
  capital_access_any_date=(not missing(first_public_any_date) and not missing(issue_date)
    and first_public_any_date<issue_date and first_public_any_date<=control_fye);
  indyear=sic2*100+issueyear;
  complete_issue=(not missing(control_fye) and not missing(public_dummy) and not missing(first_mandatory) and not missing(voluntary)
    and not missing(voluntary_x) and not missing(levratio) and not missing(size)
    and not missing(tangibility) and not missing(mb) and not missing(roa)
    and not missing(returns) and not missing(rivol) and not missing(oscore)
    and not missing(ig) and not missing(rated) and not missing(usgaap)
    and not missing(capital_access) and not missing(gdpgrowth) and not missing(country_rating)
    and not missing(iso3) and not missing(scope_ok) and scope_ok and not missing(indyear));
  complete_issue_comp=(complete_issue and not missing(ig_comp) and not missing(rated_comp));
run;

/* Firm-year access outcome and public debt share sum each underlying facility/issue before reducing the grain. */
data work.fy0;
  set work.finyear_broad;
  public_dummy=(nbond>0);
  mixed_finance=(nbond>0 and nloan>0);
  total_finance_usd=public_usd+private_usd;
  public_share=.; public_share_tot=.; public_share_broad=.;
  if pub_badamount=0 and prv_badamount=0 and total_finance_usd>0 then
    public_share=public_usd/total_finance_usd;
  total_finance_tot_usd=public_tot_usd+private_usd;
  if pub_bad_tot=0 and prv_badamount=0 and total_finance_tot_usd>0 then
    public_share_tot=public_tot_usd/total_finance_tot_usd;
  total_finance_broad=public_usd+private_usd+private_bond_usd;
  if pub_badamount=0 and prv_badamount=0 and private_bond_bad=0 and total_finance_broad>0 then
    public_share_broad=public_usd/total_finance_broad;
run;
data work.fyalt0;
  set work.finyear_alt_broad;
  public_dummy=(nbond>0);
  mixed_finance=(nbond>0 and nloan>0);
  total_finance_usd=public_usd+private_usd;
  public_share=.; public_share_tot=.; public_share_broad=.;
  if pub_badamount=0 and prv_badamount=0 and total_finance_usd>0 then
    public_share=public_usd/total_finance_usd;
  total_finance_tot_usd=public_tot_usd+private_usd;
  if pub_bad_tot=0 and prv_badamount=0 and total_finance_tot_usd>0 then
    public_share_tot=public_tot_usd/total_finance_tot_usd;
  total_finance_broad=public_usd+private_usd+private_bond_usd;
  if pub_badamount=0 and prv_badamount=0 and private_bond_bad=0 and total_finance_broad>0 then
    public_share_broad=public_usd/total_finance_broad;
run;
proc sql;
  create table work.fy1 as
  select y.*,f.fye as control_fye,f.iso3,f.sic4,f.sic2,
         f.levratio,f.size,f.tangibility,f.mb,f.roa,f.returns,f.rivol,
         f.oscore,f.oscore_zero0,f.accounting,f.doccurrency,f.marketcap,
         r.rating_used as firm_rating,r.ig,r.rated,r.ig_company,r.rated_company,r.rating_used_company,
         r.ig_comp,r.rated_comp,r.rating_used_comp,
         fi.first_ifrs_date,fi.first_ifrs23_date,m.ann,m.adoption,g.gdpgrowth,co.iso3 as scope_iso3,
         s.sovrating as country_rating,s.sovlog as country_rating_log,
         s.sovrating_std as country_rating_std,
         p.first_public_year,p.first_public_date,
         pa.first_public_any_year,pa.first_public_any_date
  from work.fy0 as y
  left join work.fundac as f on y.code=f.code and f.year_=y.year_-1
  left join work.ratingall as r on y.code=r.code and r.year_=y.year_-1
  left join work.firstifrs as fi on y.code=fi.code
  left join work.mandate0 as m on f.iso3=m.iso3
  left join work.country_scope as co on f.iso3=co.iso3
  left join work.growth as g on f.iso3=g.code and y.year_=g.year
  left join work.sovwide as s on f.iso3=s.iso3 and y.year_=s.year_
  left join work.priorpub as p on y.code=p.code
  left join work.priorpub_any as pa on y.code=pa.code;
  create table work.fyalt1 as
  select y.*,f.fye as control_fye,f.iso3,f.sic4,f.sic2,
         f.levratio,f.size,f.tangibility,f.mb,f.roa,f.returns,f.rivol,
         f.oscore,f.oscore_zero0,f.accounting,f.doccurrency,f.marketcap,
         r.rating_used as firm_rating,r.ig,r.rated,r.ig_company,r.rated_company,r.rating_used_company,
         r.ig_comp,r.rated_comp,r.rating_used_comp,
         fi.first_ifrs_date,fi.first_ifrs23_date,m.ann,m.adoption,g.gdpgrowth,co.iso3 as scope_iso3,
         s.sovrating as country_rating,s.sovlog as country_rating_log,
         s.sovrating_std as country_rating_std,
         p.first_public_year,p.first_public_date,
         pa.first_public_any_year,pa.first_public_any_date
  from work.fyalt0 as y
  left join work.fundac as f on y.code=f.code and f.year_=y.year_-1
  left join work.ratingall as r on y.code=r.code and r.year_=y.year_-1
  left join work.firstifrs as fi on y.code=fi.code
  left join work.mandate0 as m on f.iso3=m.iso3
  left join work.country_scope as co on f.iso3=co.iso3
  left join work.growth as g on f.iso3=g.code and y.year_=g.year
  left join work.sovwide as s on f.iso3=s.iso3 and y.year_=s.year_
  left join work.priorpub_alt as p on y.code=p.code
  left join work.priorpub_any_alt as pa on y.code=pa.code;
quit;
data work.fy_data;
  set work.fy1;
  issueyear=year_; countryyear=issueyear; indyear=sic2*100+issueyear;
  if missing(accounting) then call missing(ifrs_now,ifrs23_now,usgaap);
  else do;
    ifrs_now=(accounting in (2,6,8,12,16,18,19,23));
    ifrs23_now=(accounting=23);
    usgaap=(iso3 ne 'USA' and accounting in (3,13,20));
  end;
  benchmark_excl=(missing(adoption) and not missing(first_ifrs_date));
  scope_ok=(not missing(scope_iso3) and not benchmark_excl);
  mandate_post=(not missing(adoption) and not missing(control_fye) and control_fye>=adoption);
  voluntary=(not missing(adoption) and not missing(first_ifrs_date) and first_ifrs_date<adoption and ifrs_now);
  first_mandatory=(mandate_post and ifrs_now and not missing(first_ifrs_date) and first_ifrs_date>=adoption);
  voluntary_x=voluntary*mandate_post;
  if missing(accounting) then call missing(first_mandatory,voluntary,voluntary_x,first_mandatory23,voluntary23,voluntary23_x);
  voluntary23=(not missing(adoption) and not missing(first_ifrs23_date) and first_ifrs23_date<adoption and ifrs23_now);
  voluntary23_x=voluntary23*mandate_post;
  first_mandatory23=(mandate_post and ifrs23_now and not missing(first_ifrs23_date) and first_ifrs23_date>=adoption);
  if missing(accounting) then call missing(first_mandatory23,voluntary23,voluntary23_x);
  capital_access=(not missing(first_public_year) and first_public_year<issueyear);
  capital_access_date=(not missing(first_public_date) and not missing(first_issue_date)
    and first_public_date<first_issue_date and first_public_date<=control_fye);
  capital_access_any_date=(not missing(first_public_any_date) and not missing(first_issue_date)
    and first_public_any_date<first_issue_date and first_public_any_date<=control_fye);
  complete_fyprobit=(not missing(control_fye) and not missing(public_dummy) and not missing(first_mandatory) and not missing(voluntary)
    and not missing(voluntary_x) and not missing(levratio) and not missing(size)
    and not missing(tangibility) and not missing(mb) and not missing(roa)
    and not missing(returns) and not missing(rivol) and not missing(oscore)
    and not missing(ig) and not missing(rated) and not missing(usgaap)
    and not missing(capital_access) and not missing(gdpgrowth) and not missing(country_rating)
    and not missing(iso3) and not missing(scope_ok) and scope_ok and not missing(indyear));
  complete_fy_comp=(complete_fyprobit and not missing(ig_comp) and not missing(rated_comp));
  complete_fyols=(complete_fyprobit and not missing(public_share));
  complete_fy_tot=(complete_fyprobit and not missing(public_share_tot));
  complete_fy_broad=(complete_fyprobit and not missing(public_share_broad));
run;
data work.fyalt_data;
  set work.fyalt1;
  issueyear=year_; countryyear=issueyear; indyear=sic2*100+issueyear;
  if missing(accounting) then call missing(ifrs_now,ifrs23_now,usgaap);
  else do;
    ifrs_now=(accounting in (2,6,8,12,16,18,19,23));
    ifrs23_now=(accounting=23);
    usgaap=(iso3 ne 'USA' and accounting in (3,13,20));
  end;
  benchmark_excl=(missing(adoption) and not missing(first_ifrs_date));
  scope_ok=(not missing(scope_iso3) and not benchmark_excl);
  mandate_post=(not missing(adoption) and not missing(control_fye) and control_fye>=adoption);
  voluntary=(not missing(adoption) and not missing(first_ifrs_date) and first_ifrs_date<adoption and ifrs_now);
  first_mandatory=(mandate_post and ifrs_now and not missing(first_ifrs_date) and first_ifrs_date>=adoption);
  voluntary_x=voluntary*mandate_post;
  if missing(accounting) then call missing(first_mandatory,voluntary,voluntary_x,first_mandatory23,voluntary23,voluntary23_x);
  voluntary23=(not missing(adoption) and not missing(first_ifrs23_date) and first_ifrs23_date<adoption and ifrs23_now);
  voluntary23_x=voluntary23*mandate_post;
  first_mandatory23=(mandate_post and ifrs23_now and not missing(first_ifrs23_date) and first_ifrs23_date>=adoption);
  if missing(accounting) then call missing(first_mandatory23,voluntary23,voluntary23_x);
  capital_access=(not missing(first_public_year) and first_public_year<issueyear);
  capital_access_date=(not missing(first_public_date) and not missing(first_issue_date)
    and first_public_date<first_issue_date and first_public_date<=control_fye);
  capital_access_any_date=(not missing(first_public_any_date) and not missing(first_issue_date)
    and first_public_any_date<first_issue_date and first_public_any_date<=control_fye);
  complete_fyprobit=(not missing(control_fye) and not missing(public_dummy) and not missing(first_mandatory) and not missing(voluntary)
    and not missing(voluntary_x) and not missing(levratio) and not missing(size)
    and not missing(tangibility) and not missing(mb) and not missing(roa)
    and not missing(returns) and not missing(rivol) and not missing(oscore)
    and not missing(ig) and not missing(rated) and not missing(usgaap)
    and not missing(capital_access) and not missing(gdpgrowth) and not missing(country_rating)
    and not missing(iso3) and not missing(scope_ok) and scope_ok and not missing(indyear));
  complete_fy_comp=(complete_fyprobit and not missing(ig_comp) and not missing(rated_comp));
  complete_fyols=(complete_fyprobit and not missing(public_share));
  complete_fy_tot=(complete_fyprobit and not missing(public_share_tot));
  complete_fy_broad=(complete_fyprobit and not missing(public_share_broad));
run;

/* Rating-coverage alternative: verified unique CIQ company IDs with no ratings-entity row use rated=0. */
proc sort data=work.model_events_company out=work.issue_company_order;
  by code debt_type issue_date issueid;
run;
data work.issue_company_dedup;
  retain last_kept_date;
  set work.issue_company_order;
  by code debt_type;
  if first.debt_type then call missing(last_kept_date);
  if not missing(issue_date) and
      (missing(last_kept_date) or issue_date>=intnx('year',last_kept_date,1,'same')) then do;
    last_kept_date=issue_date;
    output;
  end;
  drop last_kept_date;
run;
proc sql;
  select count(*) as issue_company_before_window from work.issue_company_order;
  select count(*) as issue_company_after_window from work.issue_company_dedup;
quit;
proc sql;
  create table work.issue_company0 as
  select i.*,fi.first_ifrs_date,fi.first_ifrs23_date,m.ann,m.adoption,
         g.gdpgrowth,co.iso3 as scope_iso3,s.sovrating as country_rating,
         p.first_public_year
  from work.issue_company_dedup as i
  left join work.firstifrs as fi on i.code=fi.code
  left join work.mandate0 as m on i.iso3=m.iso3
  left join work.country_scope as co on i.iso3=co.iso3
  left join work.growth as g on i.iso3=g.code and i.issueyear=g.year
  left join work.sovwide as s on i.iso3=s.iso3 and i.issueyear=s.year_
  left join work.priorpub as p on i.code=p.code;
  create table work.finyear_company as
  select code,issueyear as year_,min(issue_date) as first_issue_date format=yymmdd10.,
    sum(debt_type='B') as nbond,sum(debt_type='L') as nloan,
    sum(case when debt_type='B' and amount_usd>0 then amount_usd else 0 end) as public_usd,
    sum(case when debt_type='L' and amount_usd>0 then amount_usd else 0 end) as private_usd,
    sum(case when debt_type='B' and (missing(amount_usd) or amount_usd<=0) then 1 else 0 end) as pub_badamount,
    sum(case when debt_type='L' and (missing(amount_usd) or amount_usd<=0) then 1 else 0 end) as prv_badamount
  from work.model_events_company group by code,issueyear;
quit;
data work.issue_company;
  set work.issue_company0;
  code_main=code; public_dummy=(debt_type='B'); sic2=floor(sic4/100);
  if missing(accounting) then call missing(ifrs_now,usgaap);
  else do;
    ifrs_now=(accounting in (2,6,8,12,16,18,19,23));
    usgaap=(iso3 ne 'USA' and accounting in (3,13,20));
  end;
  benchmark_excl=(missing(adoption) and not missing(first_ifrs_date));
  scope_ok=(not missing(scope_iso3) and not benchmark_excl);
  mandate_post=(not missing(adoption) and not missing(control_fye) and control_fye>=adoption);
  voluntary=(not missing(adoption) and not missing(first_ifrs_date) and first_ifrs_date<adoption and ifrs_now);
  first_mandatory=(mandate_post and ifrs_now and not missing(first_ifrs_date) and first_ifrs_date>=adoption);
  voluntary_x=voluntary*mandate_post;
  capital_access=(not missing(first_public_year) and first_public_year<issueyear);
  indyear=sic2*100+issueyear;
  complete_issue_company=(not missing(control_fye) and not missing(public_dummy)
    and not missing(first_mandatory) and not missing(voluntary) and not missing(voluntary_x)
    and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns) and not missing(rivol)
    and not missing(oscore) and not missing(ig_company) and not missing(rated_company)
    and not missing(usgaap) and not missing(capital_access) and not missing(gdpgrowth)
    and not missing(country_rating) and not missing(iso3) and scope_ok and not missing(indyear));
run;
proc sort data=work.finyear_company; by code year_; run;
proc sql;
  create table work.fy_company0 as
  select y.*,f.fye as control_fye,f.iso3,f.sic4,f.sic2,
         f.levratio,f.size,f.tangibility,f.mb,f.roa,f.returns,f.rivol,
         f.oscore,f.accounting,r.ig_company,r.rated_company,
         fi.first_ifrs_date,m.adoption,g.gdpgrowth,co.iso3 as scope_iso3,
         s.sovrating as country_rating,p.first_public_year
  from work.finyear_company as y
  left join work.fundac as f on y.code=f.code and f.year_=y.year_-1
  left join work.ratingall as r on y.code=r.code and r.year_=y.year_-1
  left join work.firstifrs as fi on y.code=fi.code
  left join work.mandate0 as m on f.iso3=m.iso3
  left join work.country_scope as co on f.iso3=co.iso3
  left join work.growth as g on f.iso3=g.code and y.year_=g.year
  left join work.sovwide as s on f.iso3=s.iso3 and y.year_=s.year_
  left join work.priorpub as p on y.code=p.code;
quit;
data work.fy_company;
  set work.fy_company0;
  issueyear=year_; public_dummy=(nbond>0); mixed_finance=(nbond>0 and nloan>0);
  total_finance_usd=public_usd+private_usd; public_share=.;
  if pub_badamount=0 and prv_badamount=0 and total_finance_usd>0 then
    public_share=public_usd/total_finance_usd;
  countryyear=issueyear; indyear=sic2*100+issueyear;
  if missing(accounting) then call missing(ifrs_now,usgaap);
  else do;
    ifrs_now=(accounting in (2,6,8,12,16,18,19,23));
    usgaap=(iso3 ne 'USA' and accounting in (3,13,20));
  end;
  benchmark_excl=(missing(adoption) and not missing(first_ifrs_date));
  scope_ok=(not missing(scope_iso3) and not benchmark_excl);
  mandate_post=(not missing(adoption) and not missing(control_fye) and control_fye>=adoption);
  voluntary=(not missing(adoption) and not missing(first_ifrs_date) and first_ifrs_date<adoption and ifrs_now);
  first_mandatory=(mandate_post and ifrs_now and not missing(first_ifrs_date) and first_ifrs_date>=adoption);
  voluntary_x=voluntary*mandate_post;
  capital_access=(not missing(first_public_year) and first_public_year<issueyear);
  complete_fyprobit_company=(not missing(control_fye) and not missing(public_dummy)
    and not missing(first_mandatory) and not missing(voluntary) and not missing(voluntary_x)
    and not missing(levratio) and not missing(size) and not missing(tangibility)
    and not missing(mb) and not missing(roa) and not missing(returns) and not missing(rivol)
    and not missing(oscore) and not missing(ig_company) and not missing(rated_company)
    and not missing(usgaap) and not missing(capital_access) and not missing(gdpgrowth)
    and not missing(country_rating) and not missing(iso3) and scope_ok and not missing(indyear));
  complete_fyols_company=(complete_fyprobit_company and not missing(public_share));
run;

/* Aggregate sample attrition and integrity checkpoints. */
proc sql;
  select debt_type,count(*) as eligible_events,count(distinct code) as issuer_codes,
         sum(core_ok) as strict_complete_core,
         sum(core_company_ok) as company_id_coverage_core
  from work.source_main group by debt_type;
  select debt_type,count(*) as alternate_eligible_events,count(distinct code) as alternate_issuer_codes,
         sum(core_ok) as strict_complete_core,sum(core_company_ok) as company_id_coverage_core
  from work.source_alt group by debt_type;
  select debt_type,iso3,country_n from work.source_count order by debt_type,iso3;
  select debt_type,iso3,country_n as country_n_company_coverage
  from work.source_count_company order by debt_type,iso3;
  select debt_type,count(*) as after_country_cutoff
  from work.model_events group by debt_type;
  select debt_type,count(*) as main_issue_rows,count(distinct cats(code,'|',issueyear,'|',debt_type)) as unique_issue_keys,
         sum(complete_issue=1) as complete_issue_rows
  from work.issue_data group by debt_type;
  select iso3,count(*) as issue_rows,
         sum(complete_issue=1) as complete_issue_rows,
         sum(complete_issue=1 and first_mandatory=1) as mandatory_issue_rows,
         sum(complete_issue=1 and voluntary=1) as voluntary_issue_rows,
         sum(complete_issue=1 and voluntary_x=1) as voluntary_post_issue_rows
  from work.issue_data group by iso3 order by iso3;
  select debt_type,count(*) as complete_issue_support,
         sum(capital_access=1) as calendar_selected_history,
         sum(capital_access_date=1) as dated_selected_history,
         sum(capital_access_any_date=1) as dated_all_public_history,
         sum(capital_access_any_date=1 and capital_access_date=0) as allpub_added,
         sum(missing(capital_access_date)) as dated_selected_missing,
         sum(missing(capital_access_any_date)) as dated_all_public_missing
  from work.issue_data where complete_issue=1 group by debt_type;
  select count(*) as main_firmyears,count(distinct cats(code,'|',issueyear)) as unique_firmyear_keys,
         sum(complete_fyprobit=1) as complete_probit_rows,
         sum(complete_fyols=1) as complete_principal_share_rows,
         sum(complete_fy_tot=1) as complete_totdolamt_rows,
         sum(complete_fy_broad=1) as complete_privateplacement_rows,
         sum(complete_fy_comp=1) as complete_compsnp_rows
  from work.fy_data;
  select iso3,count(*) as firmyears,
         sum(complete_fyprobit=1) as complete_probit_rows,
         sum(complete_fyprobit=1 and first_mandatory=1) as mandatory_firmyears,
         sum(complete_fyprobit=1 and voluntary=1) as voluntary_firmyears,
         sum(complete_fyprobit=1 and voluntary_x=1) as voluntary_post_firmyears
  from work.fy_data group by iso3 order by iso3;
  select count(*) as complete_fy_support,
         sum(capital_access=1) as calendar_selected_history,
         sum(capital_access_date=1) as dated_selected_history,
         sum(capital_access_any_date=1) as dated_all_public_history,
         sum(capital_access_any_date=1 and capital_access_date=0) as allpub_added,
         sum(missing(capital_access_date)) as dated_selected_missing,
         sum(missing(capital_access_any_date)) as dated_all_public_missing
  from work.fy_data where complete_fyprobit=1;
  select count(*) as company_issue_rows,
         sum(complete_issue_company=1) as company_complete_issue,
         sum(complete_issue_company=1 and first_mandatory=1) as company_mandatory_issue
  from work.issue_company;
  select iso3,count(*) as company_firmyears,
         sum(complete_fyprobit_company=1) as company_complete_probit,
         sum(complete_fyprobit_company=1 and first_mandatory=1) as company_mandatory_firmyears,
         sum(complete_fyols_company=1) as company_complete_share
  from work.fy_company group by iso3 order by iso3;
  select count(*) as company_complete_fy,
         sum(complete_fyprobit_company=1 and first_mandatory=1) as company_mandatory_fy,
         sum(complete_fyprobit_company=1 and voluntary=1) as company_voluntary_fy
  from work.fy_company;
  select count(*) as alt_issue_rows,sum(complete_issue=1) as alt_complete_issue_rows
  from work.issue_alt;
  select count(*) as alt_firmyears,sum(complete_fyprobit=1) as alt_complete_probit_rows,
         sum(complete_fyols=1) as alt_complete_share
  from work.fyalt_data;
  select issueyear,count(*) as issue_rows,sum(complete_issue=1) as complete_rows
  from work.issue_data group by issueyear order by issueyear;
  select issueyear,count(*) as firmyears,sum(complete_fyprobit=1) as complete_probit,
         sum(complete_fyols=1) as complete_ols,sum(complete_fy_tot=1) as complete_tot,
         sum(complete_fy_broad=1) as complete_broad
  from work.fy_data group by issueyear order by issueyear;
  select sum(mixed_finance=1) as mixed_public_bond_and_loan,
         sum(pub_badamount>0) as miss_bond_amt_fy,
         sum(prv_badamount>0) as miss_loan_amt_fy,
         sum(n_private_bond>0) as explicit_private_bond_firmyears
  from work.fy_data;
  select rating_source,count(*) as firmyears,sum(grade_disagree) as observed_series_disagreements
  from work.firmrat group by rating_source;
  select std_status,fc_status,count(*) as firmyears
  from work.firmrat group by std_status,fc_status order by firmyears desc;
  select year_,sum(exact_ri0=1) as ri0_exact_firstday,sum(exact_ri12=1) as ri12_exact_firstday,
         count(*) as linked_firmyears,sum(nmonths=12) as full_twelve_months,
         sum(missing(returns)) as missing_return,sum(missing(rivol)) as missing_volatility
  from work.dsannual group by year_ order by year_;
quit;

/* Native handoff tables; runner creates the Stata reg.dta paths from these SAS files. */
libname outi "data/global_debt_issues";
libname outia "data/global_debt_issues_linkalt";
libname outf "data/global_debt_firmyears";
libname outfa "data/global_debt_firmyears_linkalt";
libname outic "data/global_debt_issues_companyrating";
libname outfc "data/global_debt_firmyears_companyrating";
data outi.reg; set work.issue_data; run;
data outia.reg; set work.issue_alt; run;
data outf.reg; set work.fy_data; run;
data outfa.reg; set work.fyalt_data; run;
data outic.reg; set work.issue_company; run;
data outfc.reg; set work.fy_company; run;
proc sql;
  select 'global_debt_issues' as handoff,count(*) as rows from outi.reg;
  select 'global_debt_issues_linkalt' as handoff,count(*) as rows from outia.reg;
  select 'global_debt_firmyears' as handoff,count(*) as rows from outf.reg;
  select 'global_debt_firmyears_linkalt' as handoff,count(*) as rows from outfa.reg;
  select 'global_debt_issues_companyrating' as handoff,count(*) as rows from outic.reg;
  select 'global_debt_firmyears_companyrating' as handoff,count(*) as rows from outfc.reg;
quit;
libname outi clear; libname outia clear; libname outf clear; libname outfa clear;
