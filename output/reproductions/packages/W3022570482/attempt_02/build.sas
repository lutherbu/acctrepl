options compress=yes errorabend nodate nonumber ls=180 ps=100 nocenter;
data work.onesource; source=1; run;
data _null_;
  length root $2048 input1-input8 $2048;
  root=strip(sysget('ACCTREPL_SAS_ROOT'));
  input1=strip(sysget('ACCTREPL_INPUT_1'));
  input2=strip(sysget('ACCTREPL_INPUT_2'));
  input3=strip(sysget('ACCTREPL_INPUT_3'));
  input4=strip(sysget('ACCTREPL_INPUT_4'));
  input5=strip(sysget('ACCTREPL_INPUT_5'));
  input6=strip(sysget('ACCTREPL_INPUT_6'));
  input7=strip(sysget('ACCTREPL_INPUT_7'));
  input8=strip(sysget('ACCTREPL_INPUT_8'));
  if lowcase(input1) ne lowcase(cats(root,'/comp/d_na/funda.sas7bdat')) or
     lowcase(input2) ne lowcase(cats(root,'/tfn/worldscope/wrds_ws_funda.sas7bdat')) or
     lowcase(input3) ne lowcase(cats(root,'/tfn/worldscope/wrds_ws_company.sas7bdat')) or
     lowcase(input4) ne lowcase(cats(root,'/crsp/a_stock/dsf.sas7bdat')) or
     lowcase(input5) ne lowcase(cats(root,'/crsp/a_ccm/ccmxpf_linktable.sas7bdat')) or
     lowcase(input6) ne lowcase(cats(root,'/tfn/ds_eq/pricing/wrds_ds2dsf.sas7bdat')) or
     lowcase(input7) ne lowcase(cats(root,'/wrdsapps/linking/wsds2link/ds2ws_linktable.sas7bdat')) then do;
    put 'ERROR: A prepared SAS input binding does not match its declared library member.';
    abort cancel;
  end;
  if not fileexist(input1) or not fileexist(input2) or not fileexist(input3) or
     not fileexist(input4) or not fileexist(input5) or not fileexist(input6) or
     not fileexist(input7) or not fileexist(input8) then do;
    put 'ERROR: A prepared input binding does not resolve to a file.';
    abort cancel;
  end;
run;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname tfn "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname wl "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname out "data";

/* Country inclusion and adoption are code rules from Table 1, not embedded rows. */

/* Bae et al. Table 1B, licensed local reference; blanks mean no departure. */
proc import datafile="%sysget(ACCTREPL_INPUT_8)"
  out=work.bae_raw dbms=csv replace;
  guessingrows=max;
run;
proc contents data=work.bae_raw varnum; run;
data work.bae;
  set work.bae_raw;
  length bcountry $40;
  matrix_ok=1;
  bcountry=strip(country);
  array it[21] item1-item21;
  do ix=1 to 21;
    if missing(it[ix]) then it[ix]=0;
    if it[ix] not in (0,1) then matrix_ok=0;
  end;
  item_total=sum(of item1-item21);
  keep bcountry item1-item21 matrix_ok item_total;
run;
proc sql;
  title 'Bae matrix support and binary check';
  select count(*) as source_countries, count(distinct bcountry) as distinct_countries,
         sum(item_total) as departures,
         sum(matrix_ok=0) as invalid_rows
  from work.bae;
quit;

/* Trim the 8,000-byte raw document label before sorting or joining. */
data work.wsf0;
  set ws.wrds_ws_funda(keep=code year_ freq seq item5350 item1001 item1551 item2001
    item2201 item2999 item3051 item3101 item3260 item4051 item4860 item3501 item7210
    item7220 item7230 item7240 item7536 item6099);
  where freq='A' and item5350 between '01JAN2000'd and '31DEC2008'd;
  length doc $3;
  datadate=item5350;
  fyear=year(item5350);
  doc=upcase(substrn(strip(item6099),1,3));
  if lengthn(strip(item6099))>3 then doc='';
  if item2999>0 and item7230>0 then assetfx=item7230/item2999;
  else assetfx=.;
  if item1001>0 and item7240>0 and not missing(assetfx) then
    salesok=(abs((item7240/item1001)/assetfx-1)<=.0005);
  else salesok=0;
  if item3501 ne 0 and not missing(item3501) and not missing(item7220) and not missing(assetfx) then
    eqok=(abs((item7220/item3501)/assetfx-1)<=.0005);
  else eqok=0;
  corroborated=(salesok or eqok);
  if missing(code) or fyear<2000 or fyear>2008 then delete;
  keep code fyear year_ seq datadate doc assetfx corroborated item1001 item1551 item2001
    item2201 item2999 item3051 item3101 item3260 item4051 item4860 item3501 item7210
    item7220 item7230 item7240 item7536;
run;
proc sort data=work.wsf0; by code fyear datadate seq; run;
data work.wsf;
  set work.wsf0;
  by code fyear;
  if last.fyear;
run;
proc sql;
  title 'Worldscope annual fiscal date and FX coverage';
  select fyear, count(*) as n_rows, sum(year_ ne fyear) as year_label_mismatch,
         sum(not missing(doc)) as nonmissing_currency, sum(corroborated) as corroborated_fx,
         sum(not missing(item1551)) as local_earnings,
         sum(item2999>0) as local_assets,
         sum(item7210>0) as usd_market_cap,
         sum(item7230>0) as usd_total_assets,
         sum(not missing(item4860)) as reported_cfo
  from work.wsf group by fyear order by fyear;
  create table work.eur_ref as
  select datadate, median(assetfx) as eurfx, count(*) as ne
  from work.wsf where doc='EUR' and corroborated=1 and assetfx>0
  group by datadate having count(*)>=20;
quit;
proc sql;
  create table work.wsc as
  select code, upcase(strip(item6026)) as ctry length=32, item7021 as sicraw
  from ws.wrds_ws_company where freq='C' and not missing(code);
quit;
data work.wsc;
  set work.wsc;
  length country $32 baecountry $32;
  country=ctry;
  if country='KOREA (SOUTH)' then country='SOUTH KOREA';
  if country not in ('AUSTRALIA','DENMARK','FINLAND','FRANCE','GERMANY','GREECE','ITALY',
    'NETHERLANDS','NORWAY','PHILIPPINES','SOUTH AFRICA','SPAIN','SWEDEN','UNITED KINGDOM',
    'BRAZIL','CANADA','CHILE','CHINA','INDIA','INDONESIA','JAPAN','MALAYSIA','MEXICO',
    'PAKISTAN','SOUTH KOREA','TAIWAN','THAILAND','TURKEY','UNITED STATES') then delete;
  if not missing(sicraw) and sicraw>=0 and sicraw<100 then sic2=sicraw;
  else if not missing(sicraw) and sicraw>=100 then sic2=floor(sicraw/100);
  if country='NETHERLANDS' then baecountry='The Netherlands';
  else if country='UNITED KINGDOM' then baecountry='The U.K.';
  else if country='UNITED STATES' then baecountry='The U.S.';
  else if country='SOUTH KOREA' then baecountry='Korea';
  else baecountry=propcase(country);
  adopter=(country in ('AUSTRALIA','DENMARK','FINLAND','FRANCE','GERMANY','GREECE','ITALY',
    'NETHERLANDS','NORWAY','PHILIPPINES','SOUTH AFRICA','SPAIN','SWEDEN','UNITED KINGDOM'));
  keep code country baecountry sic2 adopter;
run;
proc sql;
  title 'Worldscope company classification uniqueness';
  select count(*) as n_rows, count(distinct code) as codes,
         sum(missing(country) or missing(sic2)) as missing_country_sic
  from work.wsc;
  create table work.wsc_unique as
  select code, max(country) as country length=32, max(baecountry) as baecountry length=32,
         max(sic2) as sic2, max(adopter) as adopter
  from work.wsc group by code having count(*)=1;
  create table work.countries as
  select country, max(baecountry) as baecountry length=32, max(adopter) as adopter
  from work.wsc group by country;
  title 'Observed country and treatment crosswalk';
  select count(*) as countries, sum(adopter) as adopters,
         sum(not adopter) as controls from work.countries;
  select count(*) as target_bae_rows
  from work.countries as c inner join work.bae as b on c.baecountry=b.bcountry;
  select count(*) as unmatched_target_countries
  from work.countries as c left join work.bae as b on c.baecountry=b.bcountry
  where missing(b.bcountry);
quit;
proc sql noprint;
  select count(*) into :unmatched_bae trimmed
  from work.countries as c left join work.bae as b on c.baecountry=b.bcountry
  where missing(b.bcountry);
  select count(*) into :invalid_bae trimmed from work.bae where matrix_ok=0;
quit;
data _null_;
  if input(symget('unmatched_bae'),best.)>0 or input(symget('invalid_bae'),best.)>0 then do;
    put 'ERROR: Bae country match or binary matrix validation failed.';
    abort cancel;
  end;
run;
proc sort data=work.countries; by country; run;
data work.countries; set work.countries; countryid=_n_; run;

proc sql;
  create table work.ws as
  select f.code, f.fyear, f.datadate, f.doc, f.assetfx, f.corroborated,
         f.item1001, f.item1551, f.item2001, f.item2201, f.item2999, f.item3051,
         f.item3101, f.item3260, f.item4051, f.item4860, f.item7210, f.item7230,
         f.item7536, c.country, c.baecountry, c.sic2,
         (not missing(r.eurfx) and abs(f.assetfx/r.eurfx-1)<=.0005) as eurlike
  from work.wsf as f inner join work.wsc_unique as c on f.code=c.code
  left join work.eur_ref as r on f.datadate=r.datadate;
  create table work.ws0 as
  select a.code, a.country, a.baecountry, a.sic2, a.fyear,
         a.datadate as d1, b.datadate as d0, a.doc as doc1, b.doc as doc0,
         a.assetfx as fx1, b.assetfx as fx0, a.eurlike as el1, b.eurlike as el0,
         a.corroborated as cor1, b.corroborated as cor0,
         a.item1551 as ni, a.item7210 as cap1, b.item7210 as cap0,
         b.item2999 as at0, a.item2201 as ca1, b.item2201 as ca0,
         a.item3101 as cl1, b.item3101 as cl0, a.item2001 as cash1, b.item2001 as cash0,
         a.item3051 as debt1, b.item3051 as debt0, a.item4051 as da1, a.item3260 as prv1,
         b.item3260 as prv0, a.item4860 as cforep, a.item7536 as stdcode
  from work.ws as a inner join work.ws as b
    on a.code=b.code and b.fyear=a.fyear-1
  where a.fyear between 2001 and 2008;
quit;
data work.ws0;
  set work.ws0;
  length firmkey $24;
  firmkey=cats('W',strip(put(code,16.)));
  period=(fyear>=2005);
  same_doc=(not missing(doc1) and doc1=doc0);
  euro_doc1=(doc1 in ('EUR','ATS','BEF','DEM','ESP','FIM','FRF','GRD','IEP','ITL','LUF','NLG','PTE'));
  euro_doc0=(doc0 in ('EUR','ATS','BEF','DEM','ESP','FIM','FRF','GRD','IEP','ITL','LUF','NLG','PTE'));
  euro_ok=(euro_doc1 and euro_doc0 and el1 and el0 and cor1 and cor0);
  currency_ok=same_doc;
  currency_euro_ok=(same_doc or euro_ok);
  adopter=(country in ('AUSTRALIA','DENMARK','FINLAND','FRANCE','GERMANY','GREECE','ITALY',
    'NETHERLANDS','NORWAY','PHILIPPINES','SOUTH AFRICA','SPAIN','SWEDEN','UNITED KINGDOM'));
  if not missing(ni) and fx0>0 and cap0>0 and currency_ok then nibe=ni*fx0/cap0;
  if not missing(ni) and fx1>0 and cap0>0 and currency_ok then nibe_curfx=ni*fx1/cap0;
  if not missing(ni) and cap0>0 and currency_euro_ok then do;
    if same_doc and fx0>0 then nibe_euro=ni*fx0/cap0;
    else if euro_ok and fx1>0 then nibe_euro=ni*fx1/cap0;
  end;
  if at0>0 and currency_ok and not missing(ni) and
      nmiss(ca1,ca0,cl1,cl0,cash1,cash0,debt1,debt0,da1,prv1,prv0)=0 then do;
    accr=(ca1-ca0)-(cl1-cl0)-(cash1-cash0)+(debt1-debt0)-da1-(prv1-prv0);
    accr_np=(ca1-ca0)-(cl1-cl0)-(cash1-cash0)+(debt1-debt0)-da1;
    acc_ta=accr/at0;
    cfo_ta=(ni-accr)/at0;
    acc_np=accr_np/at0;
    cfo_np=(ni-accr_np)/at0;
    if not missing(cforep) then cfo_rep=cforep/at0;
  end;
  else if at0>0 and currency_ok and not missing(ni) and
      nmiss(ca1,ca0,cl1,cl0,cash1,cash0,debt1,debt0,da1)=0 then do;
    accr_np=(ca1-ca0)-(cl1-cl0)-(cash1-cash0)+(debt1-debt0)-da1;
    acc_np=accr_np/at0;
    cfo_np=(ni-accr_np)/at0;
    if not missing(cforep) then cfo_rep=cforep/at0;
  end;
  keep firmkey code country baecountry sic2 fyear period d0 d1 doc0 doc1 same_doc currency_ok
    currency_euro_ok euro_ok adopter
    stdcode nibe nibe_curfx nibe_euro acc_ta cfo_ta acc_np cfo_np cfo_rep
    ni fx0 fx1 cap0 at0;
run;
proc sql;
  title 'Worldscope currency, monetary units, and model input coverage by year';
  select fyear, count(*) as firmyears, sum(same_doc) as same_currency,
         count(distinct doc1) as current_currency_codes, sum(euro_ok) as validated_euro_switch,
         sum(currency_euro_ok) as same_or_validated_euro,
         sum(not currency_ok) as unavailable_switch,
         sum(not missing(ni)) as current_earnings,
         sum(fx0>0) as positive_lag_asset_fx,
         sum(cap0>0) as positive_lag_usd_market_cap,
         sum(not missing(nibe)) as translated_nibe, sum(not missing(nibe_curfx)) as current_fx_nibe,
         sum(not missing(nibe_euro)) as euro_sensitivity_nibe,
         sum(nmiss(acc_ta,cfo_ta)=0) as observed_provision,
         sum(nmiss(acc_np,cfo_np)=0) as no_provision_sensitivity,
         sum(not missing(cfo_rep)) as reported_cfo
  from work.ws0 group by fyear order by fyear;
quit;

/* U.S. annual fundamentals and dated Compustat-to-CRSP link candidates. */
data work.u0;
  set comp.funda(keep=gvkey datadate fyear fyr ib mkvalt at act lct che dlc dp pvt fic sich
    indfmt consol popsrc datafmt);
  where indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
    and fic='USA' and fyear between 2000 and 2008;
  length firmkey $24 country $32 baecountry $32;
  firmkey=cats('U',strip(gvkey));
  country='UNITED STATES'; baecountry='The U.S.';
  if not missing(sich) and sich>=0 and sich<100 then sic2=sich;
  else if not missing(sich) and sich>=100 then sic2=floor(sich/100);
  keep firmkey gvkey country baecountry datadate fyear fyr ib mkvalt at act lct che dlc dp pvt sic2;
run;
proc sort data=work.u0; by gvkey fyear datadate; run;
data work.u0; set work.u0; by gvkey fyear; if last.fyear; run;
proc sql;
  title 'U.S. annual row and PVT support';
  select fyear, count(*) as n_rows, sum(not missing(ib)) as income,
         sum(mkvalt>0) as positive_market_value, sum(not missing(pvt)) as provisions
  from work.u0 group by fyear order by fyear;
  create table work.uspan as
  select a.firmkey, a.gvkey, a.country, a.baecountry, a.sic2, a.fyear,
         a.datadate as d1, b.datadate as d0, a.ib as ni, b.mkvalt as cap0
  from work.u0 as a inner join work.u0 as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  where a.fyear between 2001 and 2008;
  create table work.ucand as
  select distinct a.firmkey, a.gvkey, a.country, a.baecountry, a.sic2,
         a.fyear, a.d0, a.d1, l.lpermno as permno,
         case when l.linkprim='P' then 1 else 2 end as pri
  from work.uspan as a inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and (missing(l.linkdt) or l.linkdt<=a.d0)
   and (missing(l.linkenddt) or l.linkenddt>=a.d1);
  create table work.ubpri as
  select c.firmkey,c.gvkey,c.fyear,min(c.pri) as bestpri
  from work.ucand as c group by c.firmkey,c.gvkey,c.fyear;
  create table work.ubest as
  select a.* from work.ucand as a inner join work.ubpri as b
   on a.firmkey=b.firmkey and a.fyear=b.fyear and a.pri=b.bestpri;
  create table work.ulink as
  select a.firmkey,a.gvkey,a.country,a.baecountry,a.sic2,a.fyear,
         min(a.permno) as permno,min(a.d0) as d0,min(a.d1) as d1
  from work.ubest as a group by a.firmkey,a.gvkey,a.country,a.baecountry,a.sic2,a.fyear
  having count(distinct a.permno)=1;
quit;

/* Worldscope-to-Datastream links are top-ranked and must span both fiscal ends. */
proc sql;
  create table work.wcand as
  select distinct a.firmkey,a.code,a.country,a.baecountry,a.sic2,a.fyear,a.d0,a.d1,
         l.InfoCode as infocode
  from work.ws0 as a inner join wl.ds2ws_linktable as l
   on a.code=l.code and l.coderank=1 and l.inforank=1
   and (missing(l.startdate) or l.startdate<=a.d0)
   and (missing(l.enddate) or l.enddate>=a.d1)
  where a.fyear between 2001 and 2008;
  create table work.wlink as
  select c.firmkey,c.code,c.country,c.baecountry,c.sic2,c.fyear,c.d0,c.d1,
         min(c.infocode) as infocode
  from work.wcand as c group by c.firmkey,c.code,c.country,c.baecountry,c.sic2,c.fyear,c.d0,c.d1
  having count(distinct c.infocode)=1;
quit;

/* Restrict daily sources to named, dated firm windows; keep only narrow columns. */
data work.dsraw;
  set tfn.wrds_ds2dsf(keep=InfoCode MarketDate RI ret currency
    where=(MarketDate between '01DEC1999'd and '31JAN2009'd));
  length dcurr $8;
  dcurr=upcase(strip(currency));
  keep InfoCode MarketDate RI ret dcurr;
run;
proc sql;
  create table work.dsdup as
  select d.InfoCode,d.MarketDate,count(*) as nrow,count(distinct d.dcurr) as ncurr
  from work.dsraw as d group by d.InfoCode,d.MarketDate having count(*)>1;
  title 'Datastream daily key and currency uniqueness';
  select (select count(*) from work.dsraw) as dated_rows,
         (select count(*) from work.dsdup) as duplicate_infocode_dates,
         (select sum(ncurr>1) from work.dsdup) as conflicting_currency_dates
  from work.onesource;
  create table work.ds0 as
  select d.InfoCode,d.MarketDate,d.RI,d.ret,d.dcurr
  from work.dsraw as d left join work.dsdup as u
   on d.InfoCode=u.InfoCode and d.MarketDate=u.MarketDate
  where missing(u.InfoCode);
quit;
proc sql;
  create table work.dsint as
  select w.firmkey,w.fyear,w.infocode,d.MarketDate as mdate,d.ret as dret,d.dcurr
  from work.wlink as w inner join work.ds0 as d
   on w.infocode=d.InfoCode and d.MarketDate>w.d0 and d.MarketDate<=w.d1
  where not missing(d.ret) and d.ret>=-1;
  create table work.dsend as
  select w.firmkey,w.fyear,w.infocode,
         max(case when d.MarketDate<=w.d0 and d.MarketDate>=w.d0-10 and d.RI>0
                  then d.MarketDate else . end) as ri0date,
         max(case when d.MarketDate<=w.d1 and d.MarketDate>=w.d1-10 and d.RI>0
                  then d.MarketDate else . end) as ri1date
  from work.wlink as w left join work.ds0 as d
   on w.infocode=d.InfoCode and d.MarketDate>=w.d0-10 and d.MarketDate<=w.d1
  group by w.firmkey,w.fyear,w.infocode;
  create table work.dsri as
  select e.firmkey,e.fyear,e.ri0date,e.ri1date,a.RI as ri0,b.RI as ri1
  from work.dsend as e
  left join work.ds0 as a on e.infocode=a.InfoCode and e.ri0date=a.MarketDate
  left join work.ds0 as b on e.infocode=b.InfoCode and e.ri1date=b.MarketDate;
quit;
proc sort data=work.dsint; by firmkey fyear mdate; run;
data work.dsret;
  set work.dsint; by firmkey fyear;
  retain fac nret firstret lastret;
  if first.fyear then do; fac=1; nret=0; firstret=.; lastret=.; end;
  if missing(firstret) then firstret=mdate;
  lastret=mdate; nret+1;
  if dret=-1 then fac=0; else fac=fac*(1+dret);
  if last.fyear then do; ret=fac-1; output; end;
  keep firmkey fyear ret nret firstret lastret;
run;
proc sql;
  create table work.dsccy as
  select x.firmkey,x.fyear,count(distinct x.dcurr) as daily_ccy
  from work.dsint as x group by x.firmkey,x.fyear;
  create table work.wret as
  select a.firmkey,a.fyear,a.d0,a.d1,a.country,a.baecountry,a.sic2,
         r.ret,r.nret,r.firstret,r.lastret,
         case when b.ri0>0 and b.ri1>0 then b.ri1/b.ri0-1 else . end as ret_ri,
         b.ri0date,b.ri1date,c.daily_ccy
  from work.wlink as a left join work.dsret as r
   on a.firmkey=r.firmkey and a.fyear=r.fyear
  left join work.dsri as b on a.firmkey=b.firmkey and a.fyear=b.fyear
  left join work.dsccy as c on a.firmkey=c.firmkey and a.fyear=c.fyear;
quit;
data work.wret;
  set work.wret;
  ret_ok=(nret>=180 and daily_ccy=1 and firstret>d0 and firstret-d0<=10 and lastret<=d1 and d1-lastret<=10);
  if not ret_ok then do; ret=.; ret_ri=.; end;
run;
proc sql;
  title 'Datastream return-window currency descriptor counts';
  select daily_ccy,count(*) as windows from work.wret where ret_ok=1
  group by daily_ccy order by daily_ccy;
quit;

data work.cr0;
  set crsp.dsf(keep=PERMNO DATE RET where=(DATE between '01DEC1999'd and '31JAN2009'd));
run;
proc sql;
  create table work.crdup as
  select d.PERMNO,d.DATE,count(*) as nrow from work.cr0 as d
  group by d.PERMNO,d.DATE having count(*)>1;
  title 'CRSP daily key uniqueness';
  select (select count(*) from work.cr0) as dated_rows,
         (select count(*) from work.crdup) as duplicate_permno_dates
  from work.onesource;
  create table work.cru as
  select d.PERMNO,d.DATE,d.RET from work.cr0 as d
  left join work.crdup as u on d.PERMNO=u.PERMNO and d.DATE=u.DATE
  where missing(u.PERMNO);
quit;
proc sql;
  create table work.usint as
  select w.firmkey,w.fyear,w.permno,d.date as mdate,d.ret as dret
  from work.ulink as w inner join work.cru as d
   on w.permno=d.permno and d.date>w.d0 and d.date<=w.d1
  where not missing(d.ret) and d.ret>=-1;
quit;
proc sort data=work.usint; by firmkey fyear mdate; run;
data work.usret;
  set work.usint; by firmkey fyear;
  retain fac nret firstret lastret;
  if first.fyear then do; fac=1; nret=0; firstret=.; lastret=.; end;
  if missing(firstret) then firstret=mdate;
  lastret=mdate; nret+1;
  if dret=-1 then fac=0; else fac=fac*(1+dret);
  if last.fyear then do; ret=fac-1; output; end;
  keep firmkey fyear ret nret firstret lastret;
run;
proc sql;
  create table work.uret as
  select a.firmkey,a.fyear,a.d0,a.d1,a.country,a.baecountry,a.sic2,
         case when b.nret>=180 and b.firstret>a.d0 and b.firstret-a.d0<=10
            and b.lastret<=a.d1 and a.d1-b.lastret<=10 then b.ret else . end as ret,
         b.nret,b.firstret,b.lastret
  from work.ulink as a left join work.usret as b
   on a.firmkey=b.firmkey and a.fyear=b.fyear;
quit;

proc sql;
  create table work.wmodel0 as
  select a.firmkey,a.code,a.country,a.baecountry,a.sic2,a.fyear,a.period,a.adopter,
         case when a.country ne 'UNITED STATES' then a.nibe else . end as nibe,
         case when a.country ne 'UNITED STATES' then a.nibe_curfx else . end as nibe_curfx,
         case when a.country ne 'UNITED STATES' then a.nibe_euro else . end as nibe_euro,
         a.acc_ta,a.cfo_ta,a.acc_np,a.cfo_np,a.cfo_rep,
         r.ret,r.ret_ri,a.currency_ok,a.currency_euro_ok,a.euro_ok,a.stdcode
  from work.ws0 as a left join work.wret as r
   on a.firmkey=r.firmkey and a.fyear=r.fyear;
  create table work.umodel0 as
  select a.firmkey,a.gvkey,'UNITED STATES' as country length=32,
         'The U.S.' as baecountry length=32,a.sic2,a.fyear,(a.fyear>=2005) as period,
         0 as adopter,
         case when a.cap0>0 and not missing(a.ni) then a.ni/a.cap0 else . end as nibe,
         case when a.cap0>0 and not missing(a.ni) then a.ni/a.cap0 else . end as nibe_curfx,
         case when a.cap0>0 and not missing(a.ni) then a.ni/a.cap0 else . end as nibe_euro,
         r.ret,r.ret as ret_ri,1 as currency_ok,1 as currency_euro_ok,0 as euro_ok,.
         as acc_ta, . as cfo_ta, . as acc_np, . as cfo_np, . as cfo_rep, . as stdcode
  from work.uspan as a left join work.uret as r
   on a.firmkey=r.firmkey and a.fyear=r.fyear;
quit;
data work.firm0;
  set work.wmodel0 work.umodel0;
  if adopter=1 and fyear<2005 and stdcode=23 then voluntary=1;
  else voluntary=0;
run;
proc sql;
  create table work.volfirms as
  select firmkey,max(voluntary) as anyvol from work.firm0 group by firmkey;
  create table work.firm1 as
  select a.* from work.firm0 as a left join work.volfirms as b on a.firmkey=b.firmkey
  where coalesce(b.anyvol,0)=0;
  title 'Voluntary IFRS exclusions';
  select count(distinct firmkey) as excluded_firms from work.volfirms where anyvol=1;
  title 'Annual model input counts';
  select fyear,count(*) as firmyears,
         sum(nmiss(nibe,ret)=0) as DKV_rows,
         sum(nmiss(acc_ta,cfo_ta,ret)=0) as CFCOMP_rows,
         sum(nmiss(acc_np,cfo_np,ret)=0) as no_provision_rows,
         sum(nmiss(acc_ta,cfo_rep,ret)=0) as reported_CFO_rows
  from work.firm1 group by fyear order by fyear;
quit;

proc sort data=work.firm1(keep=firmkey) out=work.firmkeys nodupkey; by firmkey; run;
data work.firmkeys; set work.firmkeys; firm_id=_n_; run;
proc sql;
  create table work.firm as
  select a.*,b.firm_id,c.countryid
  from work.firm1 as a inner join work.firmkeys as b on a.firmkey=b.firmkey
  inner join work.countries as c on a.country=c.country;
  create table work.d0 as
  select * from work.firm where nmiss(nibe,ret)=0 and currency_ok=1;
  create table work.dids as
  select firm_id from work.d0 group by firm_id having count(distinct fyear)=8;
  create table work.dfull as
  select a.* from work.d0 as a inner join work.dids as b on a.firm_id=b.firm_id;
  create table work.dcountry as
  select country,count(distinct firm_id) as nf from work.dfull group by country
  having count(distinct firm_id)>=50;
  create table work.dkv as
  select a.* from work.dfull as a inner join work.dcountry as b on a.country=b.country;
  create table work.c0 as
  select * from work.firm where nmiss(acc_ta,cfo_ta,ret)=0 and currency_ok=1;
  create table work.cids as
  select firm_id from work.c0 group by firm_id having count(distinct fyear)=8;
  create table work.cfull as
  select a.* from work.c0 as a inner join work.cids as b on a.firm_id=b.firm_id;
  create table work.ccountry as
  select country,count(distinct firm_id) as nf from work.cfull group by country
  having count(distinct firm_id)>=50;
  create table work.cfmain as
  select a.* from work.cfull as a inner join work.ccountry as b on a.country=b.country;
  create table work.n0 as
  select * from work.firm where nmiss(acc_np,cfo_np,ret)=0 and currency_ok=1;
  create table work.nids as
  select firm_id from work.n0 group by firm_id having count(distinct fyear)=8;
  create table work.nfull as
  select a.* from work.n0 as a inner join work.nids as b on a.firm_id=b.firm_id;
  create table work.ncountry as
  select country,count(distinct firm_id) as nf from work.nfull group by country
  having count(distinct firm_id)>=50;
  create table work.cfnop as
  select a.* from work.nfull as a inner join work.ncountry as b on a.country=b.country;
  create table work.r0 as
  select * from work.firm where nmiss(acc_ta,cfo_rep,ret)=0 and currency_ok=1;
  create table work.rids as
  select firm_id from work.r0 group by firm_id having count(distinct fyear)=8;
  create table work.rfu as
  select a.* from work.r0 as a inner join work.rids as b on a.firm_id=b.firm_id;
  create table work.rcountry as
  select country,count(distinct firm_id) as nf from work.rfu group by country
  having count(distinct firm_id)>=50;
  create table work.cfrep as
  select a.* from work.rfu as a inner join work.rcountry as b on a.country=b.country;
  title 'Balanced support after accounting and returns';
  select 'DKV' as construct length=32,count(distinct firm_id) as firms,
         count(*) as firmyears,count(distinct country) as countries from work.dkv;
  select 'CFCOMP observed provisions' as construct length=32,count(distinct firm_id) as firms,
         count(*) as firmyears,count(distinct country) as countries from work.cfmain;
  select 'CFCOMP no-provision sensitivity' as construct length=32,count(distinct firm_id) as firms,
         count(*) as firmyears,count(distinct country) as countries from work.cfnop;
  select 'CFCOMP reported-CFO sensitivity' as construct length=32,count(distinct firm_id) as firms,
         count(*) as firmyears,count(distinct country) as countries from work.cfrep;
  title 'Observed-provision CFCOMP balanced firms by country before the 50-firm threshold';
  select country,count(distinct firm_id) as firms from work.cfull group by country order by country;
  title 'Observed-provision CFCOMP retained country support';
  select country,count(distinct firm_id) as firms from work.cfmain group by country order by country;
  title 'DKV balanced firms by country before the 50-firm threshold';
  select country,count(distinct firm_id) as firms from work.dfull group by country order by country;
  title 'DKV retained country support';
  select country,count(distinct firm_id) as firms from work.dkv group by country order by country;
  title 'No-provision CFCOMP balanced firms by country before the 50-firm threshold';
  select country,count(distinct firm_id) as firms from work.nfull group by country order by country;
  title 'No-provision CFCOMP retained country support';
  select country,count(distinct firm_id) as firms from work.cfnop group by country order by country;
  create table work.deuro0 as
  select * from work.firm where nmiss(nibe_euro,ret)=0 and currency_euro_ok=1;
  create table work.deuroid as
  select firm_id from work.deuro0 group by firm_id having count(distinct fyear)=8;
  create table work.deurofull as
  select a.* from work.deuro0 as a inner join work.deuroid as b on a.firm_id=b.firm_id;
  create table work.deurocountry as
  select country,count(distinct firm_id) as nf from work.deurofull group by country
  having count(distinct firm_id)>=50;
  create table work.deuro as
  select a.* from work.deurofull as a inner join work.deurocountry as b on a.country=b.country;
  title 'Validated Euro-continuity coverage sensitivity';
  select count(distinct firm_id) as firms,count(*) as firmyears,
         count(distinct country) as countries from work.deuro;
quit;

proc sort data=work.dkv; by firm_id period fyear; run;
proc reg data=work.dkv outest=work.rd rsquare noprint;
  by firm_id period;
  model nibe=ret;
run; quit;
proc sort data=work.cfmain; by firm_id period fyear; run;
proc reg data=work.cfmain outest=work.rc rsquare noprint;
  by firm_id period;
  model acc_ta=cfo_ta;
run; quit;
proc sort data=work.cfnop; by firm_id period fyear; run;
proc reg data=work.cfnop outest=work.rn rsquare noprint;
  by firm_id period;
  model acc_np=cfo_np;
run; quit;
proc sort data=work.cfrep; by firm_id period fyear; run;
proc reg data=work.cfrep outest=work.rr rsquare noprint;
  by firm_id period;
  model acc_ta=cfo_rep;
run; quit;

data work.fitd0; set work.rd; where _type_='PARMS'; alpha=Intercept; beta=ret; model_ok=(_edf_=2 and nmiss(alpha,beta)=0); keep firm_id period alpha beta model_ok _edf_ _rsq_; run;
data work.fitc0; set work.rc; where _type_='PARMS'; alpha=Intercept; beta=cfo_ta; model_ok=(_edf_=2 and nmiss(alpha,beta)=0); keep firm_id period alpha beta model_ok _edf_ _rsq_; run;
data work.fitn0; set work.rn; where _type_='PARMS'; alpha=Intercept; beta=cfo_np; model_ok=(_edf_=2 and nmiss(alpha,beta)=0); keep firm_id period alpha beta model_ok _edf_ _rsq_; run;
data work.fitr0; set work.rr; where _type_='PARMS'; alpha=Intercept; beta=cfo_rep; model_ok=(_edf_=2 and nmiss(alpha,beta)=0); keep firm_id period alpha beta model_ok _edf_ _rsq_; run;
proc means data=work.fitd0(where=(model_ok=1)) noprint p1 p99; var alpha beta; output out=work.cd p1=alow blow p99=ahigh bhigh; run;
proc means data=work.fitc0(where=(model_ok=1)) noprint p1 p99; var alpha beta; output out=work.cc p1=alow blow p99=ahigh bhigh; run;
proc means data=work.fitn0(where=(model_ok=1)) noprint p1 p99; var alpha beta; output out=work.cn p1=alow blow p99=ahigh bhigh; run;
proc means data=work.fitr0(where=(model_ok=1)) noprint p1 p99; var alpha beta; output out=work.cr p1=alow blow p99=ahigh bhigh; run;
data work.fitd;
  if _n_=1 then set work.cd(keep=alow blow ahigh bhigh);
  set work.fitd0;
  if model_ok and alpha>=alow and alpha<=ahigh and beta>=blow and beta<=bhigh;
run;
data work.fitc;
  if _n_=1 then set work.cc(keep=alow blow ahigh bhigh);
  set work.fitc0;
  if model_ok and alpha>=alow and alpha<=ahigh and beta>=blow and beta<=bhigh;
run;
data work.fitn;
  if _n_=1 then set work.cn(keep=alow blow ahigh bhigh);
  set work.fitn0;
  if model_ok and alpha>=alow and alpha<=ahigh and beta>=blow and beta<=bhigh;
run;
data work.fitr;
  if _n_=1 then set work.cr(keep=alow blow ahigh bhigh);
  set work.fitr0;
  if model_ok and alpha>=alow and alpha<=ahigh and beta>=blow and beta<=bhigh;
run;
proc sql;
  title 'Firm-period supporting regression counts and fit diagnostics';
  select 'NIBE on RET, before tail rule' as equation length=32,count(*) as fits,
         sum(_edf_=2) as target_residual_df,mean(_rsq_) as mean_r2,
         median(_rsq_) as median_r2 from work.fitd0;
  select 'NIBE on RET, after tail rule' as equation length=32,count(*) as fits,
         mean(_rsq_) as mean_r2,median(_rsq_) as median_r2 from work.fitd;
  select 'ACC_TA on CFO_TA, before tail rule' as equation length=40,count(*) as fits,
         sum(_edf_=2) as target_residual_df,mean(_rsq_) as mean_r2,
         median(_rsq_) as median_r2 from work.fitc0;
  select 'ACC_TA on CFO_TA, after tail rule' as equation length=40,count(*) as fits,
         mean(_rsq_) as mean_r2,median(_rsq_) as median_r2 from work.fitc;
  select 'ACC_TA on reported CFO sensitivity' as equation length=40,count(*) as fits,
         mean(_rsq_) as mean_r2 from work.fitr;
quit;

/* Common-support CFCOMP definitions isolate accrual and cash-flow choices. */
proc sql;
  create table work.cfcommon0 as
  select a.firm_id,a.countryid,a.country,a.sic2,a.fyear,a.period,
         a.acc_ta,a.cfo_ta,b.acc_np,b.cfo_np,c.cfo_rep
  from work.cfmain as a
  inner join work.cfnop as b on a.firm_id=b.firm_id and a.fyear=b.fyear
  inner join work.cfrep as c on a.firm_id=c.firm_id and a.fyear=c.fyear
  where nmiss(a.acc_ta,a.cfo_ta,b.acc_np,b.cfo_np,c.cfo_rep)=0;
  create table work.cfcommonid as
  select firm_id from work.cfcommon0 group by firm_id
  having count(distinct fyear)=8;
  create table work.cfcommonfull as
  select a.* from work.cfcommon0 as a inner join work.cfcommonid as b
  on a.firm_id=b.firm_id;
  create table work.cfcommoncountry as
  select country,count(distinct firm_id) as nf
  from work.cfcommonfull group by country having count(distinct firm_id)>=50;
  create table work.cfcommon as
  select a.* from work.cfcommonfull as a inner join work.cfcommoncountry as b
  on a.country=b.country;
  title 'CFCOMP common firm set for definition sensitivities';
  select count(distinct firm_id) as firms,count(*) as firmyears,
         count(distinct country) as countries from work.cfcommon;
quit;

%macro makefit(ds=,y=,x=,tag=);
  proc sort data=&ds out=work.mf_&tag; by firm_id period fyear; run;
  proc reg data=work.mf_&tag outest=work.me_&tag rsquare noprint;
    by firm_id period;
    model &y=&x;
  run; quit;
  data work.mf0_&tag;
    set work.me_&tag;
    where _type_='PARMS';
    alpha=Intercept; beta=&x;
    model_ok=(_edf_=2 and nmiss(alpha,beta)=0);
    keep firm_id period alpha beta model_ok _edf_ _rsq_;
  run;
  proc means data=work.mf0_&tag(where=(model_ok=1)) noprint p1 p99;
    var alpha beta;
    output out=work.mc_&tag p1=alow blow p99=ahigh bhigh;
  run;
  data work.fit_&tag;
    if _n_=1 then set work.mc_&tag(keep=alow blow ahigh bhigh);
    set work.mf0_&tag;
    if model_ok and alpha>=alow and alpha<=ahigh and beta>=blow and beta<=bhigh;
  run;
  proc sql;
    title "Additional firm-period fits: &tag";
    select count(*) as parms_rows,sum(model_ok) as identified_edf2,
           mean(_rsq_) as mean_r2,median(_rsq_) as median_r2
    from work.mf0_&tag;
    select count(*) as retained_fits,count(distinct firm_id) as firms
    from work.fit_&tag;
  quit;
%mend;

%makefit(ds=work.dkv,y=nibe_curfx,x=ret,tag=dcur);
%makefit(ds=work.deuro,y=nibe_euro,x=ret,tag=deuro);
%makefit(ds=work.cfcommon,y=acc_ta,x=cfo_ta,tag=cc);
%makefit(ds=work.cfcommon,y=acc_np,x=cfo_np,tag=nc);
%makefit(ds=work.cfcommon,y=acc_ta,x=cfo_rep,tag=rc);
proc sql;
  create table work.cfcommon_fitids as
  select firm_id from work.fit_cc group by firm_id
    having count(*)=2 and count(distinct period)=2
  intersect
  select firm_id from work.fit_nc group by firm_id
    having count(*)=2 and count(distinct period)=2
  intersect
  select firm_id from work.fit_rc group by firm_id
    having count(*)=2 and count(distinct period)=2;
  create table work.fit_cccommon as
  select a.* from work.fit_cc as a inner join work.cfcommon_fitids as b
  on a.firm_id=b.firm_id;
  create table work.fit_ncommon as
  select a.* from work.fit_nc as a inner join work.cfcommon_fitids as b
  on a.firm_id=b.firm_id;
  create table work.fit_rcommon as
  select a.* from work.fit_rc as a inner join work.cfcommon_fitids as b
  on a.firm_id=b.firm_id;
  title 'Common CFCOMP firms after all coefficient tail screens';
  select count(*) as firms from work.cfcommon_fitids;
quit;

/* Ordered firm-pair measures, with the focal i shock used in both predictions. */
%macro pairout(tag=,src=,fit=,shock=);
  proc sql;
    create table work.&tag.fit2 as
    select firm_id,count(*) as n_fit,count(distinct period) as n_period
    from &fit group by firm_id having count(*)=2 and count(distinct period)=2;
    create table work.&tag.fits as
    select a.firm_id,a.period,a.alpha,a.beta
    from &fit as a inner join work.&tag.fit2 as b on a.firm_id=b.firm_id;
    create table work.&tag.annual as
    select a.firm_id,a.period,a.fyear,a.&shock as shock
    from &src as a inner join work.&tag.fit2 as b on a.firm_id=b.firm_id
    where not missing(a.&shock);
    create table work.&tag.attr as
    select firm_id,countryid,sic2
    from &src where fyear=2008 and not missing(sic2);
    create table work.&tag.pairannual as
    select a.firm_id as id_i,b.firm_id as id_j,
           c.countryid as ci,d.countryid as cj,c.sic2 as sic2,
           a.period as period,x.fyear as fyear,
           abs((a.alpha+a.beta*x.shock)-(b.alpha+b.beta*x.shock)) as gap,
           (a.alpha+a.beta*x.shock) as pred_i,
           (b.alpha+b.beta*x.shock) as pred_j
    from work.&tag.fits as a
    inner join work.&tag.fits as b
      on a.period=b.period and a.firm_id ne b.firm_id
    inner join work.&tag.attr as c on a.firm_id=c.firm_id
    inner join work.&tag.attr as d on b.firm_id=d.firm_id
    inner join work.&tag.annual as x
      on a.firm_id=x.firm_id and a.period=x.period
    where c.sic2=d.sic2;
    create table work.&tag.pairper0 as
    select id_i,id_j,ci,cj,sic2,period,
           count(*) as nyears,mean(gap) as mean_year_gap,
           abs(mean(pred_i)-mean(pred_j)) as mean_period_gap
    from work.&tag.pairannual
    group by id_i,id_j,ci,cj,sic2,period;
    create table work.&tag.pairper as
    select * from work.&tag.pairper0 where nyears=4;
  quit;
  proc sort data=work.&tag.pairper out=work.&tag.rankin_pool; by sic2; run;
  proc rank data=work.&tag.rankin_pool out=work.&tag.rank_pool ties=mean;
    by sic2; var mean_year_gap; ranks r_pool;
  run;
  proc sort data=work.&tag.pairper out=work.&tag.rankin_period; by sic2 period; run;
  proc rank data=work.&tag.rankin_period out=work.&tag.rank_period ties=mean;
    by sic2 period; var mean_year_gap; ranks r_period;
  run;
  proc sql;
    create table work.&tag.npool as
    select sic2,count(*) as npool from work.&tag.pairper group by sic2;
    create table work.&tag.nperiod as
    select sic2,period,count(*) as nperiod from work.&tag.pairper
    group by sic2,period;
    create table work.&tag.rankpair as
    select a.id_i,a.id_j,a.ci,a.cj,a.sic2,a.period,
           a.mean_year_gap,a.mean_period_gap,
           case when b.npool>1 then -((c.r_pool-1)/(b.npool-1)) else . end as rank_pool,
           case when d.nperiod>1 then -((e.r_period-1)/(d.nperiod-1)) else . end as rank_period
    from work.&tag.pairper as a
    inner join work.&tag.rank_pool as c
      on a.id_i=c.id_i and a.id_j=c.id_j and a.ci=c.ci and a.cj=c.cj
     and a.sic2=c.sic2 and a.period=c.period
    inner join work.&tag.npool as b on a.sic2=b.sic2
    inner join work.&tag.rank_period as e
      on a.id_i=e.id_i and a.id_j=e.id_j and a.ci=e.ci and a.cj=e.cj
     and a.sic2=e.sic2 and a.period=e.period
    inner join work.&tag.nperiod as d on a.sic2=d.sic2 and a.period=d.period;
    create table work.&tag.cell0 as
    select ci,cj,sic2,period,
           -mean(mean_year_gap) as level,
           -mean(mean_period_gap) as periodmean,
           mean(rank_pool) as ranklevel,
           mean(rank_period) as rankperiod,
           count(*) as npair,
           count(distinct id_i) as n_i,
           count(distinct id_j) as n_j,
           case when ci=cj then count(distinct id_i)
                else count(distinct id_i)+count(distinct id_j) end as nfirm
    from work.&tag.rankpair group by ci,cj,sic2,period;
    create table work.&tag.cellmain as
    select * from work.&tag.cell0 where nfirm>=3;
    create table work.&tag.cellpair as
    select * from work.&tag.cell0 where nfirm>=3 and npair>=3;
    create table work.&tag.cell3each as
    select * from work.&tag.cell0 where n_i>=3 and n_j>=3;
    create table work.&tag.change as
    select a.ci,a.cj,a.sic2,a.level as pre,b.level as post,
           (b.level-a.level) as d_level,
           a.periodmean as pre_periodmean,b.periodmean as post_periodmean,
           (b.periodmean-a.periodmean) as d_periodmean,
           a.ranklevel as pre_rank,b.ranklevel as post_rank,
           (b.ranklevel-a.ranklevel) as d_rank,
           a.rankperiod as pre_rankperiod,b.rankperiod as post_rankperiod,
           (b.rankperiod-a.rankperiod) as d_rankperiod,
           a.npair as npair_pre,b.npair as npair_post,
           a.nfirm as nfirm_pre,b.nfirm as nfirm_post,
           a.n_i as ni_pre,b.n_i as ni_post,a.n_j as nj_pre,b.n_j as nj_post
    from work.&tag.cellmain as a inner join work.&tag.cellmain as b
      on a.ci=b.ci and a.cj=b.cj and a.sic2=b.sic2
    where a.period=0 and b.period=1;
    create table work.&tag.changepair as
    select a.ci,a.cj,a.sic2,
           (b.level-a.level) as d_level,(b.ranklevel-a.ranklevel) as d_rank
    from work.&tag.cellpair as a inner join work.&tag.cellpair as b
      on a.ci=b.ci and a.cj=b.cj and a.sic2=b.sic2
    where a.period=0 and b.period=1;
    create table work.&tag.change3each as
    select a.ci,a.cj,a.sic2,(b.level-a.level) as d_level
    from work.&tag.cell3each as a inner join work.&tag.cell3each as b
      on a.ci=b.ci and a.cj=b.cj and a.sic2=b.sic2
    where a.period=0 and b.period=1;
    title "Ordered firm-pair and cell support: &tag";
    select (select count(*) from work.&tag.fits) as eligible_fit_periods,
           (select count(*) from work.&tag.pairannual) as pair_year_rows,
           (select count(*) from work.&tag.pairper0) as pair_period_rows,
           (select count(*) from work.&tag.pairper) as four_year_pair_periods,
           (select count(*) from work.&tag.cell0 where period=0) as pre_cells_all,
           (select count(*) from work.&tag.cellmain where period=0) as pre_cells_combined3,
           (select count(*) from work.&tag.cellpair where period=0) as pre_cells_pair3,
           (select count(*) from work.&tag.cellmain where period=1) as post_cells_combined3,
           (select count(*) from work.&tag.change) as common_change_cells,
           (select count(*) from work.&tag.changepair) as pair3_change_cells,
           (select count(*) from work.&tag.change3each) as three_each_change_cells
    from work.onesource;
  quit;
  proc datasets library=work nolist;
    delete &tag.fit2 &tag.fits &tag.annual &tag.attr &tag.pairannual
           &tag.pairper0 &tag.pairper &tag.rankin_pool &tag.rankin_period
           &tag.rank_pool &tag.rank_period &tag.npool &tag.nperiod &tag.rankpair;
  quit;
%mend;

%pairout(tag=d,src=work.dkv,fit=work.fitd,shock=ret);
%pairout(tag=c,src=work.cfmain,fit=work.fitc,shock=cfo_ta);
%pairout(tag=nwide,src=work.cfnop,fit=work.fitn,shock=cfo_np);
%pairout(tag=dcur,src=work.dkv,fit=work.fit_dcur,shock=ret);
%pairout(tag=deuro,src=work.deuro,fit=work.fit_deuro,shock=ret);
%pairout(tag=cc,src=work.cfcommon,fit=work.fit_cccommon,shock=cfo_ta);
%pairout(tag=nc,src=work.cfcommon,fit=work.fit_ncommon,shock=cfo_np);
%pairout(tag=rc,src=work.cfcommon,fit=work.fit_rcommon,shock=cfo_rep);

/* Verify the negative-distance scale on all 49 source rows before screening. */
proc sql;
  create table work.gall_raw as
  select a.bcountry as ci length=40,b.bcountry as cj length=40,
         a.item1 as i1,b.item1 as j1,a.item2 as i2,b.item2 as j2,
         a.item3 as i3,b.item3 as j3,a.item4 as i4,b.item4 as j4,
         a.item5 as i5,b.item5 as j5,a.item6 as i6,b.item6 as j6,
         a.item7 as i7,b.item7 as j7,a.item8 as i8,b.item8 as j8,
         a.item9 as i9,b.item9 as j9,a.item10 as i10,b.item10 as j10,
         a.item11 as i11,b.item11 as j11,a.item12 as i12,b.item12 as j12,
         a.item13 as i13,b.item13 as j13,a.item14 as i14,b.item14 as j14,
         a.item15 as i15,b.item15 as j15,a.item16 as i16,b.item16 as j16,
         a.item17 as i17,b.item17 as j17,a.item18 as i18,b.item18 as j18,
         a.item19 as i19,b.item19 as j19,a.item20 as i20,b.item20 as j20,
         a.item21 as i21,b.item21 as j21
  from work.bae as a cross join work.bae as b;
  create table work.g29_raw as
  select a.countryid as ci,b.countryid as cj,a.country as country_i length=32,
         b.country as country_j length=32,a.baecountry as bcountry_i length=40,
         b.baecountry as bcountry_j length=40,a.adopter as adopt_i,b.adopter as adopt_j,
         x.item1 as i1,y.item1 as j1,x.item2 as i2,y.item2 as j2,
         x.item3 as i3,y.item3 as j3,x.item4 as i4,y.item4 as j4,
         x.item5 as i5,y.item5 as j5,x.item6 as i6,y.item6 as j6,
         x.item7 as i7,y.item7 as j7,x.item8 as i8,y.item8 as j8,
         x.item9 as i9,y.item9 as j9,x.item10 as i10,y.item10 as j10,
         x.item11 as i11,y.item11 as j11,x.item12 as i12,y.item12 as j12,
         x.item13 as i13,y.item13 as j13,x.item14 as i14,y.item14 as j14,
         x.item15 as i15,y.item15 as j15,x.item16 as i16,y.item16 as j16,
         x.item17 as i17,y.item17 as j17,x.item18 as i18,y.item18 as j18,
         x.item19 as i19,y.item19 as j19,x.item20 as i20,y.item20 as j20,
         x.item21 as i21,y.item21 as j21
  from work.countries as a inner join work.bae as x on a.baecountry=x.bcountry
  cross join work.countries as b inner join work.bae as y on b.baecountry=y.bcountry;
quit;
data work.gall;
  set work.gall_raw;
  array vi[21] i1-i21; array vj[21] j1-j21;
  pre_diff=0;
  do ix=1 to 21; if vi[ix] ne vj[ix] then pre_diff+1; end;
  keep ci cj pre_diff;
run;
data work.g29;
  set work.g29_raw;
  array vi[21] i1-i21; array vj[21] j1-j21;
  pre_diff=0;
  do ix=1 to 21; if vi[ix] ne vj[ix] then pre_diff+1; end;
  post_diff=pre_diff;
  if adopt_i=1 and adopt_j=0 then post_diff=sum(of j1-j21);
  else if adopt_i=0 and adopt_j=1 then post_diff=sum(of i1-i21);
  else if adopt_i=1 and adopt_j=1 then post_diff=0;
  gaap_pre=-pre_diff/18;
  gaap_post=-post_diff/18;
  if pre_diff=0 then gaap_pre=0;
  if post_diff=0 then gaap_post=0;
  keep ci cj country_i country_j bcountry_i bcountry_j adopt_i adopt_j
       pre_diff post_diff gaap_pre gaap_post;
run;
proc means data=work.gall noprint; var pre_diff; output out=work.gmaxall max=maxall; run;
proc means data=work.g29 noprint; var pre_diff; output out=work.gmax29 max=max29; run;
proc means data=work.g29 noprint; var pre_diff; output out=work.gmaxanalytic max=maxanalytic; run;
data work.g29_effect;
  if _n_=1 then set work.gmaxanalytic(keep=maxanalytic);
  set work.g29;
  if maxanalytic>0 then ifrs_effect_premax=(pre_diff-post_diff)/maxanalytic;
  else ifrs_effect_premax=0;
  ifrs_effect=gaap_post-gaap_pre;
  ifrs_effect_post14=(-post_diff/14)-(-pre_diff/18);
run;
proc datasets library=work nolist;
  delete g29;
  change g29_effect=g29;
quit;
proc sql;
  title 'GAAP matrix scale and crosswalk checks';
  select (select count(*) from work.bae) as source_rows,
         (select count(distinct bcountry) from work.bae) as source_countries,
         (select count(*) from work.bae where matrix_ok=0) as invalid_rows,
         (select count(*) from work.countries) as analytic_countries,
         (select count(*) from work.g29) as ordered_pairs,
         (select count(*) from work.g29 where ci=cj and pre_diff ne 0) as diagonal_errors,
         (select count(*) from work.g29 where ci=cj and ifrs_effect ne 0) as diagonal_effect_errors
  from work.onesource;
quit;
proc print data=work.gmaxall label; title 'Maximum GAAP distance, full 49-country matrix'; run;
proc print data=work.gmax29 label; title 'Maximum GAAP distance, 29-country pre-adoption matrix'; run;

/* Assemble the four frozen outcomes and labeled construction sensitivities. */
proc sql;
  create table work.cellkeys as
  select ci,cj,sic2 from work.dchange
  union select ci,cj,sic2 from work.cchange
  union select ci,cj,sic2 from work.nwidechange
  union select ci,cj,sic2 from work.dcurchange
  union select ci,cj,sic2 from work.deurochange
  union select ci,cj,sic2 from work.ccchange
  union select ci,cj,sic2 from work.ncchange
  union select ci,cj,sic2 from work.rcchange;
  create table out.ifrs_comparability_panel as
  select k.ci as country_i,k.cj as country_j,
         a.country as country_i_label,b.country as country_j_label,k.sic2,
         (k.ci=k.cj) as smctry,g.ifrs_effect,g.ifrs_effect_premax,g.ifrs_effect_post14,
         d.d_level as d_dkvcomp,d.d_rank as d_r_dkvcomp,
         d.d_periodmean as d_dkv_periodmean,d.d_rankperiod as d_r_dkv_periodrank,
         x.d_level as d_dkv_currentfx,x.d_rank as d_r_dkv_currentfx,
         e.d_level as d_dkv_euro,e.d_rank as d_r_dkv_euro,
         c.d_level as d_cfcomp,c.d_rank as d_r_cfcomp,
         c.d_periodmean as d_cf_periodmean,c.d_rankperiod as d_r_cf_periodrank,
         z.d_level as d_cf_nop_full,z.d_rank as d_r_cf_nop_full,
         h.d_level as d_cf_common,h.d_periodmean as d_cf_common_periodmean,
         h.d_rankperiod as d_r_cf_common_periodrank,
         n.d_level as d_cf_nop_com,
         n.d_rankperiod as d_r_cf_nop_com,
         r.d_level as d_cf_rep_com,
         r.d_rankperiod as d_r_cf_rep_com,
         d.npair_pre as d_pairs_pre,d.npair_post as d_pairs_post,
         d.nfirm_pre as d_firms_pre,d.nfirm_post as d_firms_post,
         c.npair_pre as c_pairs_pre,c.npair_post as c_pairs_post,
         c.nfirm_pre as c_firms_pre,c.nfirm_post as c_firms_post,
         d3.d_level as d_dkv_3each,c3.d_level as d_cf_3each,
         dp3.d_level as d_dkv_pair3,dp3.d_rank as d_r_dkv_pair3,
         cp3.d_level as d_cf_pair3,cp3.d_rank as d_r_cf_pair3,
         (not missing(d.d_level)) as sample_dkv,
         (not missing(c.d_level)) as sample_cfcomp,
         (not missing(z.d_level)) as sample_cf_nop_full
  from work.cellkeys as k
  left join work.dchange as d on k.ci=d.ci and k.cj=d.cj and k.sic2=d.sic2
  left join work.cchange as c on k.ci=c.ci and k.cj=c.cj and k.sic2=c.sic2
  left join work.nwidechange as z on k.ci=z.ci and k.cj=z.cj and k.sic2=z.sic2
  left join work.dcurchange as x on k.ci=x.ci and k.cj=x.cj and k.sic2=x.sic2
  left join work.deurochange as e on k.ci=e.ci and k.cj=e.cj and k.sic2=e.sic2
  left join work.ccchange as h on k.ci=h.ci and k.cj=h.cj and k.sic2=h.sic2
  left join work.ncchange as n on k.ci=n.ci and k.cj=n.cj and k.sic2=n.sic2
  left join work.rcchange as r on k.ci=r.ci and k.cj=r.cj and k.sic2=r.sic2
  left join work.dchange3each as d3 on k.ci=d3.ci and k.cj=d3.cj and k.sic2=d3.sic2
  left join work.cchange3each as c3 on k.ci=c3.ci and k.cj=c3.cj and k.sic2=c3.sic2
  left join work.dchangepair as dp3 on k.ci=dp3.ci and k.cj=dp3.cj and k.sic2=dp3.sic2
  left join work.cchangepair as cp3 on k.ci=cp3.ci and k.cj=cp3.cj and k.sic2=cp3.sic2
  left join work.g29 as g on k.ci=g.ci and k.cj=g.cj
  left join work.countries as a on k.ci=a.countryid
  left join work.countries as b on k.cj=b.countryid;
  title 'Final cell and baseline fit support';
  select count(*) as union_cells,
         sum(not missing(d_dkvcomp)) as dkv_cells,
         sum(not missing(d_r_dkvcomp)) as ranked_dkv_cells,
         sum(not missing(d_cfcomp)) as cfcomp_cells,
         sum(not missing(d_r_cfcomp)) as ranked_cfcomp_cells,
         sum(not missing(d_cf_nop_full)) as broad_noprovision_cells,
         sum(not missing(d_dkv_euro)) as euro_cells,
         sum(not missing(d_cf_nop_com)) as common_noprovision_cells,
         sum(not missing(d_cf_rep_com)) as common_reported_cells,
         sum(not missing(d_dkv_pair3)) as dkv_pair3_cells,
         sum(not missing(d_r_dkv_pair3)) as ranked_dkv_pair3_cells,
         sum(not missing(d_cf_pair3)) as cfcomp_pair3_cells,
         sum(not missing(d_r_cf_pair3)) as ranked_cfcomp_pair3_cells
  from out.ifrs_comparability_panel;
  select sum(not missing(d_dkvcomp) and not missing(ifrs_effect)) as dkv_reg_rows,
         sum(not missing(d_r_dkvcomp) and not missing(ifrs_effect)) as dkv_rank_reg_rows,
         sum(not missing(d_cfcomp) and not missing(ifrs_effect)) as cf_reg_rows,
         sum(not missing(d_r_cfcomp) and not missing(ifrs_effect)) as cf_rank_reg_rows
  from out.ifrs_comparability_panel;
quit;
data out.ifrs_comparability_panel;
  set out.ifrs_comparability_panel;
  label country_i='Origin country ID' country_j='Peer country ID'
        country_i_label='Origin country' country_j_label='Peer country'
        sic2='Two-digit SIC industry' smctry='Same-country pair'
        ifrs_effect='IFRS-induced change in GAAP proximity'
        ifrs_effect_premax='IFRS effect using analytic pre-period maximum'
        ifrs_effect_post14='IFRS effect using fixed post-period maximum 14'
        d_dkvcomp='Change in DKV comparability'
        d_r_dkvcomp='Change in ranked DKV comparability'
        d_cfcomp='Change in CFCOMP comparability'
        d_r_cfcomp='Change in ranked CFCOMP comparability'
        d_dkv_pair3='DKV pair-rule change'
        d_r_dkv_pair3='Ranked DKV pair-rule change'
        d_cf_pair3='CFCOMP pair-rule change'
        d_r_cf_pair3='Ranked CFCOMP pair-rule change';
run;

