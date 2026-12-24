options errorabend msglevel=i;

libname gsrc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname nsrc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ssrc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/security" access=readonly;
libname csrc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/company" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;

filename grow "%sysget(ACCTREPL_INPUT_8)" encoding="utf-8" recfm=v lrecl=32767;
filename dfl "%sysget(ACCTREPL_INPUT_9)" encoding="utf-8" recfm=v lrecl=32767;
libname wgr json fileref=grow;
libname wdf json fileref=dfl;

proc sql noprint;
  select memname into :growmem trimmed
  from dictionary.columns
  where libname='WGR' and upcase(name) in ('COUNTRYISO3CODE','DATE','VALUE')
  group by memname having count(distinct upcase(name))=3;
  %let ngrowmem=&sqlobs;
  select memname into :dflmem trimmed
  from dictionary.columns
  where libname='WDF' and upcase(name) in ('COUNTRYISO3CODE','DATE','VALUE')
  group by memname having count(distinct upcase(name))=3;
  %let ndflmem=&sqlobs;
quit;
%macro check_wdi_members;
%if &ngrowmem ne 1 %then %do;
  %put ERROR: Expected one country-year WDI growth observation member;
  %abort cancel;
%end;
%if &ndflmem ne 1 %then %do;
  %put ERROR: Expected one country-year WDI deflator observation member;
  %abort cancel;
%end;
%mend;
%check_wdi_members;
%put NOTE: WDI JSON observation members &growmem and &dflmem, country.value is joined by ordinal_root;

data work.growth0;
  set wgr.&growmem;
  length fic $3;
  fic=upcase(strip(countryiso3code));
  fyear=input(strip(vvalue(date)),4.);
  gdpgrowth=value;
  if missing(countryiso3code) and missing(date) and missing(value) then delete;
  keep ordinal_root fic fyear gdpgrowth;
run;
data work.growth_country;
  set wgr.country(keep=ordinal_root value);
  length country_name $80;
  country_name=compbl(strip(value));
  keep ordinal_root country_name;
run;
proc sort data=work.growth0; by ordinal_root; run;
proc sort data=work.growth_country; by ordinal_root; run;
data work.growth;
  merge work.growth0(in=a) work.growth_country(in=b);
  by ordinal_root;
  if a and b;
run;
data work.deflator;
  set wdf.&dflmem;
  length fic $3;
  fic=upcase(strip(countryiso3code));
  fyear=input(strip(vvalue(date)),4.);
  gdpdef=value;
  if missing(countryiso3code) and missing(date) and missing(value) then delete;
  keep fic fyear gdpdef;
run;

proc sql noprint;
  select count(*) into :ngrowth trimmed from work.growth;
  select count(*) into :ndupgrowth trimmed from
    (select fic,fyear from work.growth group by fic,fyear having count(*) ne 1);
  select count(*) into :ncountryrows trimmed from work.growth_country;
  select count(distinct ordinal_root) into :ncountrykeys trimmed from work.growth_country;
  select sum(missing(country_name)) into :ncountrymissing trimmed from work.growth_country;
  select count(distinct country_name) into :nwdinames trimmed from work.growth;
  select count(*) into :ndefl trimmed from work.deflator;
  select count(*) into :ndupdefl trimmed from
    (select fic,fyear from work.deflator group by fic,fyear having count(*) ne 1);
quit;
%put NOTE: Verified WDI growth rows=&ngrowth duplicate_keys=&ndupgrowth;
%put NOTE: Verified WDI country.value rows=&ncountryrows unique_ordinal_root=&ncountrykeys missing_name=&ncountrymissing unique_names=&nwdinames;
%put NOTE: Verified WDI deflator rows=&ndefl duplicate_keys=&ndupdefl;
%macro check_wdi_coverage;
%if &ngrowth ne 361 or &ndupgrowth ne 0 %then %do;
  %put ERROR: GDP growth coverage differs from the assigned receipt;
  %abort cancel;
%end;
%if &ncountryrows ne 361 or &ncountrykeys ne 361 or &ncountrymissing ne 0 or &nwdinames ne 19 %then %do;
  %put ERROR: WDI country.value metadata does not map one-to-one to 19 country ISO3 observations;
  %abort cancel;
%end;
%if &ndefl ne 399 or &ndupdefl ne 0 %then %do;
  %put ERROR: GDP deflator coverage differs from the assigned receipt;
  %abort cancel;
%end;
%mend;
%check_wdi_coverage;

/* Extract the assigned OECD Table 2.A2.4 directly from PDF page 115. */
filename oecdtxt pipe "env -u LD_LIBRARY_PATH -u LD_PRELOAD pdftotext -layout -f 115 -l 115 ""%sysget(ACCTREPL_INPUT_7)"" -"
  encoding='utf-8' recfm=v lrecl=32767;
data work.oecd_rows;
  length line $32767 country_name $100;
  retain title_found 0;
  infile oecdtxt end=eof truncover lrecl=32767;
  input;
  line=compbl(strip(_infile_));
  if index(line,'Table 2.A2.4. Summary indicators of the strictness of employment protection legislation')>0 then title_found=1;
  nword=countw(line,' ');
  if nword>13 then do;
    country_name='';
    do i=1 to nword-13;
      country_name=catx(' ',country_name,scan(line,i,' '));
    end;
    reg_late=input(scan(line,-12,' '),??best32.);
    temp_late=input(scan(line,-9,' '),??best32.);
    epl_v1=input(scan(line,-4,' '),??best32.);
    if not missing(reg_late) and not missing(temp_late) and not missing(epl_v1) then output;
  end;
  if eof then call symputx('oecd_title_found',title_found,'g');
  keep country_name reg_late temp_late epl_v1;
run;
filename oecdtxt clear;

proc sort data=work.growth(keep=fic country_name) out=work.wdi_names nodupkey;
  by country_name fic;
run;
proc sort data=work.oecd_rows; by country_name; run;
proc sql noprint;
  select count(*) into :nwdi_names trimmed from work.wdi_names;
  select count(distinct country_name) into :nwdi_unique trimmed from work.wdi_names;
  select count(*) into :noecd_rows trimmed from work.oecd_rows;
quit;
%macro check_oecd_text;
%if &oecd_title_found ne 1 %then %do;
  %put ERROR: The assigned OECD Table 2.A2.4 title was not found on page 115;
  %abort cancel;
%end;
%if &nwdi_names ne 19 or &nwdi_unique ne 19 %then %do;
  %put ERROR: WDI growth country.value names do not map uniquely to 19 ISO3 countries;
  %abort cancel;
%end;
%if &noecd_rows lt 19 %then %do;
  %put ERROR: OECD page 115 yielded fewer than 19 numeric country rows;
  %abort cancel;
%end;
%mend;
%check_oecd_text;

/* Match OECD country names to the country.value metadata on WDI observations. */
data work.epl_pre;
  merge work.oecd_rows(in=o) work.wdi_names(in=w);
  by country_name;
  if o and w;
  epl_component=mean(reg_late,temp_late);
run;
proc sort data=work.epl_pre out=work.epl_sorted; by fic; run;
data work.epl;
  set work.epl_sorted;
  country=_n_;
  law=(fic in ('AUS','CAN','IRL','GBR','USA'));
run;
proc sql noprint;
  select count(*) into :nepl trimmed from work.epl;
  select count(*) into :nepldup trimmed from
    (select fic from work.epl group by fic having count(*) ne 1);
  select sum(missing(reg_late) or missing(temp_late) or missing(epl_v1))
    into :neplmiss trimmed from work.epl;
quit;
%put NOTE: OECD PDF page 115 matched rows=&nepl duplicate_keys=&nepldup missing_components=&neplmiss;
%macro check_epl;
%if &nepl ne 19 or &nepldup ne 0 or &neplmiss ne 0 %then %do;
  %put ERROR: OECD EPL PDF extraction did not yield 19 complete unique WDI country matches;
  %abort cancel;
%end;
%mend;
%check_epl;

/* Restrict input fields and source definitions before constructing histories. */
proc sql noprint;
  select count(*) into :na_hasloc trimmed
  from dictionary.columns
  where libname='NSRC' and memname='FUNDA' and upcase(name)='LOC';
quit;
%if &na_hasloc=1 %then %do;
  %let na_lockeep=loc;
  %let na_loccode=loc_check=upcase(strip(loc));
%end;
%else %do;
  %let na_lockeep=;
  %let na_loccode=loc_check='';
%end;
%put NOTE: North America source contains LOC field flag=&na_hasloc;

data work.na0;
  length src $2 loc_check $3;
  set nsrc.funda(keep=gvkey datadate fyear indfmt datafmt consol popsrc fic &na_lockeep
      curcd sich at sale xopr prcc_f
    where=(indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'
      and fyear between 1988 and 2008 and fic in ('CAN','USA')));
  src='NA';
  fic=upcase(strip(fic));
  &na_loccode;
  curcd=upcase(strip(curcd));
  calyear=year(datadate);
run;

data work.g0;
  length src $2 loc_check $3;
  set gsrc.g_funda(keep=gvkey datadate fyear indfmt datafmt consol popsrc fic loc curcd
      sich at sale xopr hiid iid cshoi
    where=(indfmt='INDL' and datafmt='HIST_STD' and consol='C' and popsrc='I'
      and fyear between 1988 and 2008
      and fic in ('AUS','AUT','BEL','CHE','DEU','DNK','ESP','FIN','FRA','GBR','IRL','ITA','JPN','NLD','NOR','PRT','SWE')));
  src='GL';
  fic=upcase(strip(fic));
  loc_check=upcase(strip(loc));
  curcd=upcase(strip(curcd));
  calyear=year(datadate);
run;

/* Audit GVKEY/FYEAR uniqueness; keep only unique rows or exact copies. */
proc sql;
  create table work.na_keyaudit as
  select gvkey,fyear,count(*) as key_n,
    min(fic) as min_fic,max(fic) as max_fic,sum(missing(fic)) as miss_fic,
    min(loc_check) as min_loc,max(loc_check) as max_loc,sum(missing(loc_check)) as miss_loc,
    min(curcd) as min_cur,max(curcd) as max_cur,sum(missing(curcd)) as miss_cur,
    min(datadate) as min_date,max(datadate) as max_date,sum(missing(datadate)) as miss_date,
    min(sich) as min_sich,max(sich) as max_sich,sum(missing(sich)) as miss_sich,
    min(at) as min_at,max(at) as max_at,sum(missing(at)) as miss_at,
    min(sale) as min_sale,max(sale) as max_sale,sum(missing(sale)) as miss_sale,
    min(xopr) as min_xopr,max(xopr) as max_xopr,sum(missing(xopr)) as miss_xopr,
    min(prcc_f) as min_price,max(prcc_f) as max_price,sum(missing(prcc_f)) as miss_price
  from work.na0 group by gvkey,fyear;
  create table work.g_keyaudit as
  select gvkey,fyear,count(*) as key_n,
    min(fic) as min_fic,max(fic) as max_fic,sum(missing(fic)) as miss_fic,
    min(loc_check) as min_loc,max(loc_check) as max_loc,sum(missing(loc_check)) as miss_loc,
    min(curcd) as min_cur,max(curcd) as max_cur,sum(missing(curcd)) as miss_cur,
    min(datadate) as min_date,max(datadate) as max_date,sum(missing(datadate)) as miss_date,
    min(sich) as min_sich,max(sich) as max_sich,sum(missing(sich)) as miss_sich,
    min(at) as min_at,max(at) as max_at,sum(missing(at)) as miss_at,
    min(sale) as min_sale,max(sale) as max_sale,sum(missing(sale)) as miss_sale,
    min(xopr) as min_xopr,max(xopr) as max_xopr,sum(missing(xopr)) as miss_xopr,
    min(hiid) as min_hiid,max(hiid) as max_hiid,sum(missing(hiid)) as miss_hiid,
    min(iid) as min_iid,max(iid) as max_iid,sum(missing(iid)) as miss_iid,
    min(cshoi) as min_cshoi,max(cshoi) as max_cshoi,sum(missing(cshoi)) as miss_cshoi
  from work.g0 group by gvkey,fyear;
quit;

data work.na_keyaudit;
  set work.na_keyaudit;
  same_key=(min_fic=max_fic and (miss_fic=0 or miss_fic=key_n)
    and min_loc=max_loc and (miss_loc=0 or miss_loc=key_n)
    and min_cur=max_cur and (miss_cur=0 or miss_cur=key_n)
    and min_date=max_date and (miss_date=0 or miss_date=key_n)
    and min_sich=max_sich and (miss_sich=0 or miss_sich=key_n)
    and min_at=max_at and (miss_at=0 or miss_at=key_n)
    and min_sale=max_sale and (miss_sale=0 or miss_sale=key_n)
    and min_xopr=max_xopr and (miss_xopr=0 or miss_xopr=key_n)
    and min_price=max_price and (miss_price=0 or miss_price=key_n));
  safe_key=(key_n=1 or same_key=1);
run;
data work.g_keyaudit;
  set work.g_keyaudit;
  same_key=(min_fic=max_fic and (miss_fic=0 or miss_fic=key_n)
    and min_loc=max_loc and (miss_loc=0 or miss_loc=key_n)
    and min_cur=max_cur and (miss_cur=0 or miss_cur=key_n)
    and min_date=max_date and (miss_date=0 or miss_date=key_n)
    and min_sich=max_sich and (miss_sich=0 or miss_sich=key_n)
    and min_at=max_at and (miss_at=0 or miss_at=key_n)
    and min_sale=max_sale and (miss_sale=0 or miss_sale=key_n)
    and min_xopr=max_xopr and (miss_xopr=0 or miss_xopr=key_n)
    and min_hiid=max_hiid and (miss_hiid=0 or miss_hiid=key_n)
    and min_iid=max_iid and (miss_iid=0 or miss_iid=key_n)
    and min_cshoi=max_cshoi and (miss_cshoi=0 or miss_cshoi=key_n));
  safe_key=(key_n=1 or same_key=1);
run;
proc sql noprint;
  select sum(key_n>1),sum(key_n>1 and safe_key=1),sum(key_n>1 and safe_key=0)
    into :na_dup_groups trimmed,:na_exact_groups trimmed,:na_conflict_groups trimmed
    from work.na_keyaudit;
  select sum(key_n>1),sum(key_n>1 and safe_key=1),sum(key_n>1 and safe_key=0)
    into :g_dup_groups trimmed,:g_exact_groups trimmed,:g_conflict_groups trimmed
    from work.g_keyaudit;
  select sum(not missing(loc_check) and loc_check ne fic) into :na_loc_diff trimmed from work.na0;
  select sum(not missing(loc_check) and loc_check ne fic) into :g_loc_diff trimmed from work.g0;
quit;
%put NOTE: NA GVKEY/FYEAR duplicate groups=&na_dup_groups exact=&na_exact_groups conflicting=&na_conflict_groups FIC_LOC_differences=&na_loc_diff;
%put NOTE: Global GVKEY/FYEAR duplicate groups=&g_dup_groups exact=&g_exact_groups conflicting=&g_conflict_groups FIC_LOC_differences=&g_loc_diff;

data work.na_safe;
  set work.na_keyaudit;
  if safe_key=1;
  keep gvkey fyear;
run;
data work.g_safe;
  set work.g_keyaudit;
  if safe_key=1;
  keep gvkey fyear;
run;
proc sort data=work.na0 out=work.nasort; by gvkey fyear; run;
proc sort data=work.g0 out=work.gsort; by gvkey fyear; run;
proc sort data=work.na_safe; by gvkey fyear; run;
proc sort data=work.g_safe; by gvkey fyear; run;
data work.na_unique;
  merge work.nasort(in=a) work.na_safe(in=b);
  by gvkey fyear;
  if a and b and first.fyear;
run;
data work.g_unique;
  merge work.gsort(in=a) work.g_safe(in=b);
  by gvkey fyear;
  if a and b and first.fyear;
run;

/* Aggregate security/company keys so ambiguous historical security joins are excluded. */
data work.sec0;
  set ssrc.g_security(keep=gvkey iid exchg dldtei tpci);
  tpci_zero=(strip(vvalue(tpci))='0');
  /* Xpressfeed identifies 0, 1, and 4 as non-trading record types. */
  exchg_listed=(not missing(exchg) and exchg not in (0,1,4));
run;
proc sql;
  create table work.sec_key as
  select gvkey, iid, count(*) as sec_n,
         max(exchg_listed) as exchg_ok,
         max(dldtei) as sec_dldtei,
         max(tpci_zero) as tpci_zero
  from work.sec0
  where not missing(gvkey) and not missing(iid)
  group by gvkey,iid;
  create table work.co_key as
  select gvkey, count(*) as co_n, min(ipodate) as ipo_first,
         max(dldte) as co_dldte
  from csrc.g_company
  where not missing(gvkey)
  group by gvkey;
  create table work.g_link as
  select a.*, s.sec_n, s.exchg_ok, s.sec_dldtei, s.tpci_zero,
         c.co_n, c.ipo_first, c.co_dldte
  from work.g_unique as a
  left join work.sec_key as s
    on a.gvkey=s.gvkey and a.hiid=s.iid
  left join work.co_key as c
    on a.gvkey=c.gvkey;
quit;

data work.na_list;
  set work.na_unique;
  listing=(prcc_f>0);
  tight_listing=listing;
  sic_fin=(not missing(sich) and 6000<=sich<=6999);
run;
data work.g_list;
  set work.g_link;
  listing=(sec_n=1 and exchg_ok=1
    and (missing(sec_dldtei) or sec_dldtei>datadate)
    and (missing(co_dldte) or co_dldte>datadate)
    and (missing(ipo_first) or ipo_first<=datadate));
  tight_listing=(listing=1 and tpci_zero=1 and cshoi>0);
  sic_fin=(not missing(sich) and 6000<=sich<=6999);
run;

/* Convert accepted domestic/euro accounting amounts into a stable native/euro unit. */
data work.na_cur;
  set work.na_list;
  euro_units=.;
  select (fic);
    when ('USA') if curcd='USD' then euro_units=1;
    when ('CAN') if curcd='CAD' then euro_units=1;
    otherwise;
  end;
  cur_ok=(not missing(euro_units));
  if cur_ok then do;
    at_curr=at/euro_units;
    sale_curr=sale/euro_units;
    xopr_curr=xopr/euro_units;
  end;
  samecode=curcd;
  legacy=0;
  source_global=0;
  keep gvkey fyear datadate calyear fic loc_check curcd samecode src sich sic_fin
    at_curr sale_curr xopr_curr listing tight_listing cur_ok legacy source_global;
run;

data work.g_cur;
  set work.g_list;
  euro_units=.; legacy=0;
  select (fic);
    when ('AUS') if curcd='AUD' then euro_units=1;
    when ('CHE') if curcd='CHF' then euro_units=1;
    when ('DNK') if curcd='DKK' then euro_units=1;
    when ('GBR') if curcd='GBP' then euro_units=1;
    when ('JPN') if curcd='JPY' then euro_units=1;
    when ('NOR') if curcd='NOK' then euro_units=1;
    when ('SWE') if curcd='SEK' then euro_units=1;
    when ('AUT') do; if curcd='EUR' then euro_units=1; else if curcd='ATS' then do; euro_units=13.7603; legacy=1; end; end;
    when ('BEL') do; if curcd='EUR' then euro_units=1; else if curcd='BEF' then do; euro_units=40.3399; legacy=1; end; end;
    when ('DEU') do; if curcd='EUR' then euro_units=1; else if curcd='DEM' then do; euro_units=1.95583; legacy=1; end; end;
    when ('ESP') do; if curcd='EUR' then euro_units=1; else if curcd='ESP' then do; euro_units=166.386; legacy=1; end; end;
    when ('FIN') do; if curcd='EUR' then euro_units=1; else if curcd='FIM' then do; euro_units=5.94573; legacy=1; end; end;
    when ('FRA') do; if curcd='EUR' then euro_units=1; else if curcd='FRF' then do; euro_units=6.55957; legacy=1; end; end;
    when ('IRL') do; if curcd='EUR' then euro_units=1; else if curcd='IEP' then do; euro_units=0.787564; legacy=1; end; end;
    when ('ITA') do; if curcd='EUR' then euro_units=1; else if curcd='ITL' then do; euro_units=1936.27; legacy=1; end; end;
    when ('NLD') do; if curcd='EUR' then euro_units=1; else if curcd='NLG' then do; euro_units=2.20371; legacy=1; end; end;
    when ('PRT') do; if curcd='EUR' then euro_units=1; else if curcd='PTE' then do; euro_units=200.482; legacy=1; end; end;
    otherwise;
  end;
  cur_ok=(not missing(euro_units));
  if cur_ok then do;
    at_curr=at/euro_units;
    sale_curr=sale/euro_units;
    xopr_curr=xopr/euro_units;
  end;
  samecode=curcd;
  source_global=1;
  keep gvkey fyear datadate calyear fic loc_check curcd samecode src sich sic_fin
    at_curr sale_curr xopr_curr listing tight_listing cur_ok legacy source_global;
run;

data work.annual_base;
  set work.na_cur work.g_cur;
run;

/* FYEAR deflators are primary; calendar DATADATE deflators support timing sensitivity. */
proc sql;
  create table work.annual as
  select a.*, f.gdpdef as defl_fy, c.gdpdef as defl_cal,
         f.gdpdef as gdpdef
  from work.annual_base as a
  left join work.deflator as f
    on a.fic=f.fic and a.fyear=f.fyear
  left join work.deflator as c
    on a.fic=c.fic and a.calyear=c.fyear;
quit;
data work.annual;
  set work.annual;
  def_ok=(not missing(defl_fy) and defl_fy>0);
  if cur_ok and def_ok then do;
    sale_real=sale_curr/defl_fy;
    xopr_real=xopr_curr/defl_fy;
    at_real=at_curr/defl_fy;
  end;
  if cur_ok and not missing(defl_cal) and defl_cal>0 then do;
    sale_real_cal=sale_curr/defl_cal;
    xopr_real_cal=xopr_curr/defl_cal;
  end;
  if at_curr>0 and sale_curr>0 and def_ok then do;
    aint_no_def=log(at_curr/sale_curr);
    aint_def=log(at_real/sale_real);
    aint_diff=abs(aint_no_def-aint_def);
  end;
  cal_fy_match=(calyear=fyear);
  label sale_real='Real sales, FYEAR deflator'
        xopr_real='Real operating costs, FYEAR deflator'
        aint_no_def='Log assets over sales, same currency units';
run;

/* Keep lag histories before any later year-level outlier or sales-change exclusion. */
proc sql;
  create table work.triple as
  select t.gvkey,t.fyear,t.datadate,t.calyear,t.fic,t.loc_check,t.curcd,
         t.cur_ok as cur_ok0,t.def_ok as def_ok0,t.listing,t.tight_listing,
         t.legacy as legacy0,t.sic_fin as sic_fin0,t.sich as sich0,
         t.at_curr,t.cal_fy_match,t.sale_real as sale0,t.xopr_real as xopr0,
         t.sale_real_cal as sale0_cal,t.xopr_real_cal as xopr0_cal,
         t.aint_no_def as aint,t.aint_diff,
         t1.cur_ok as cur_ok1,t1.def_ok as def_ok1,t1.curcd as curcd1,
         t1.legacy as legacy1,t1.sic_fin as sic_fin1,t1.sich as sich1,
         t1.sale_real as sale1,t1.xopr_real as xopr1,
         t1.sale_real_cal as sale1_cal,t1.xopr_real_cal as xopr1_cal,
         t2.cur_ok as cur_ok2,t2.def_ok as def_ok2,t2.curcd as curcd2,
         t2.legacy as legacy2,t2.sic_fin as sic_fin2,t2.sich as sich2,
         t2.sale_real as sale2,t2.xopr_real as xopr2,
         t2.sale_real_cal as sale2_cal,t2.xopr_real_cal as xopr2_cal
  from work.annual as t
  inner join work.annual as t1
    on t.gvkey=t1.gvkey and t.fyear=t1.fyear+1
  inner join work.annual as t2
    on t.gvkey=t2.gvkey and t.fyear=t2.fyear+2
  where t.fyear between 1990 and 2008
    and t.fic=t1.fic and t.fic=t2.fic;
quit;

data work.candidate;
  set work.triple;
  length sic_complete same_currency 8;
  sic_complete=(not missing(sich0) and not missing(sich1) and not missing(sich2)
    and sic_fin0=0 and sic_fin1=0 and sic_fin2=0);
  sic_t_valid=(not missing(sich0) and sic_fin0=0);
  finance_any=(sic_fin0=1 or sic_fin1=1 or sic_fin2=1);
  sic_broad=(finance_any=0);
  same_currency=(curcd=curcd1 and curcd=curcd2);
  euro_window=(legacy0 or legacy1 or legacy2);
  euro_transition=(euro_window and same_currency=0);
  ratio0=.; ratio1=.; ratio2=.;
  if not missing(sale0) and sale0>0 then ratio0=xopr0/sale0;
  if not missing(sale1) and sale1>0 then ratio1=xopr1/sale1;
  if not missing(sale2) and sale2>0 then ratio2=xopr2/sale2;
  if cur_ok0=1 and cur_ok1=1 and cur_ok2=1 and
     def_ok0=1 and def_ok1=1 and def_ok2=1 and
     not missing(at_curr) and at_curr>0 and
     not missing(sale0) and sale0>0 and not missing(sale1) and sale1>0 and not missing(sale2) and sale2>0 and
     not missing(xopr0) and xopr0>0 and not missing(xopr1) and xopr1>0 and not missing(xopr2) and xopr2>0 and
     0.5<=ratio0<=2 and 0.5<=ratio1<=2 and 0.5<=ratio2<=2 and
     listing=1;
  dlnxopr=log(xopr0)-log(xopr1);
  dlnsale=log(sale0)-log(sale1);
  dlnsale_lag=log(sale1)-log(sale2);
  if sale0_cal>0 and sale1_cal>0 and sale2_cal>0 and xopr0_cal>0 and xopr1_cal>0 and xopr2_cal>0 then do;
    dlnxopr_cal=log(xopr0_cal)-log(xopr1_cal);
    dlnsale_cal=log(sale0_cal)-log(sale1_cal);
    dlnsale_lag_cal=log(sale1_cal)-log(sale2_cal);
  end;
  else do; dlnxopr_cal=.; dlnsale_cal=.; dlnsale_lag_cal=.; end;
  label dlnxopr='Log change in real XOPR'
        dlnsale='Log change in real SALE'
        dlnsale_lag='Prior-year log change in real SALE'
        aint='Log AT/SALE';
run;

/* Each dated SIC definition gets its own full-sample trimming cutpoints. */
proc univariate data=work.candidate(where=(sic_t_valid=1)) noprint;
  var dlnxopr dlnsale aint;
  output out=work.cut_cur pctlpts=1 99 pctlpre=dx_ ds_ ai_ pctlname=p01 p99;
run;
proc univariate data=work.candidate(where=(sic_complete=1)) noprint;
  var dlnxopr dlnsale aint;
  output out=work.cut_str pctlpts=1 99 pctlpre=dx_ ds_ ai_ pctlname=p01 p99;
run;
proc univariate data=work.candidate(where=(sic_broad=1)) noprint;
  var dlnxopr dlnsale aint;
  output out=work.cut_brd pctlpts=1 99 pctlpre=dx_ ds_ ai_ pctlname=p01 p99;
run;

data work.trim_cur;
  if _n_=1 then set work.cut_cur;
  set work.candidate;
  if sic_t_valid ne 1 then delete;
  if dlnxopr < dx_p01 or dlnxopr > dx_p99 then delete;
  if dlnsale < ds_p01 or dlnsale > ds_p99 then delete;
  if aint < ai_p01 or aint > ai_p99 then delete;
run;
data work.trim_str;
  if _n_=1 then set work.cut_str;
  set work.candidate;
  if sic_complete ne 1 then delete;
  if dlnxopr < dx_p01 or dlnxopr > dx_p99 then delete;
  if dlnsale < ds_p01 or dlnsale > ds_p99 then delete;
  if aint < ai_p01 or aint > ai_p99 then delete;
run;
data work.trim_brd;
  if _n_=1 then set work.cut_brd;
  set work.candidate;
  if sic_broad ne 1 then delete;
  if dlnxopr < dx_p01 or dlnxopr > dx_p99 then delete;
  if dlnsale < ds_p01 or dlnsale > ds_p99 then delete;
  if aint < ai_p01 or aint > ai_p99 then delete;
run;
data work.sales_cur; set work.trim_cur;
  if dlnsale < log(2/3) or dlnsale > log(3/2) then delete;
  if dlnsale_lag < log(2/3) or dlnsale_lag > log(3/2) then delete;
run;
data work.sales_str; set work.trim_str;
  if dlnsale < log(2/3) or dlnsale > log(3/2) then delete;
  if dlnsale_lag < log(2/3) or dlnsale_lag > log(3/2) then delete;
run;
data work.sales_brd; set work.trim_brd;
  if dlnsale < log(2/3) or dlnsale > log(3/2) then delete;
  if dlnsale_lag < log(2/3) or dlnsale_lag > log(3/2) then delete;
run;

proc sort data=work.sales_cur(keep=gvkey fyear) out=work.key_cur nodupkey; by gvkey fyear; run;
proc sort data=work.sales_str(keep=gvkey fyear) out=work.key_str nodupkey; by gvkey fyear; run;
proc sort data=work.sales_brd(keep=gvkey fyear) out=work.key_brd nodupkey; by gvkey fyear; run;
data work.key_cur; set work.key_cur; sample_current=1; run;
data work.key_str; set work.key_str; sample_strict=1; run;
data work.key_brd; set work.key_brd; sample_broad=1; run;
proc sort data=work.candidate out=work.cand_sort; by gvkey fyear; run;
data work.flagged;
  merge work.cand_sort(in=a) work.key_cur work.key_str work.key_brd;
  by gvkey fyear;
  if a and (not missing(sample_current) or not missing(sample_strict) or not missing(sample_broad));
  if missing(sample_current) then sample_current=0;
  if missing(sample_strict) then sample_strict=0;
  if missing(sample_broad) then sample_broad=0;
run;

proc sql;
  create table work.with_controls as
  select a.*,e.country,e.law,e.epl_v1 as epl,e.epl_component,
         g.gdpgrowth,gc.gdpgrowth as gdpgrowth_cal
  from work.flagged as a
  left join work.epl as e on a.fic=e.fic
  left join work.growth as g on a.fic=g.fic and a.fyear=g.fyear
  left join work.growth as gc on a.fic=gc.fic and a.calyear=gc.fyear;
quit;
data work.reg;
  set work.with_controls;
  if not missing(country) and not missing(epl) and not missing(gdpgrowth);
  label gvkey='Compustat firm key'
        fyear='Compustat fiscal year'
        fic='Country of incorporation'
        country='Country cluster identifier'
        law='Common-law country indicator'
        epl='Late-1990s EPL, printed overall Version 1'
        epl_component='Mean of rounded regular and temporary components'
        gdpgrowth='GDP growth, percent, fiscal-year label'
        gdpgrowth_cal='GDP growth, percent, DATADATE calendar year'
        dlnxopr='Log change in real operating costs'
        dlnsale='Log change in real sales'
        dlnsale_lag='Prior-year log change in real sales'
        aint='Log asset intensity';
run;

/* Dated US listing sensitivity, using the approved CCM and CRSP name history. */
data work.us_base;
  set work.reg(keep=gvkey fyear datadate fic sample_current
    where=(fic='USA' and sample_current=1));
run;
proc sql;
  create table work.us_links as
  select u.gvkey,u.fyear,u.datadate,l.lpermno
  from work.us_base as u
  left join ccm.ccmxpf_linktable as l
    on u.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
      and l.lpermno>0
      and (missing(l.linkdt) or l.linkdt<=u.datadate)
      and (missing(l.linkenddt) or l.linkenddt>=u.datadate);
  create table work.us_names as
  select a.gvkey,a.fyear,a.lpermno,n.exchcd,n.shrcd,n.siccd
  from work.us_links as a
  left join crsp.msenames as n
    on a.lpermno=n.permno and n.namedt<=a.datadate
      and (missing(n.nameendt) or n.nameendt>=a.datadate);
  create table work.us_crsp_flag as
  select gvkey,fyear,
    count(distinct lpermno) as crsp_link_ct,
    count(distinct case when exchcd in (1,2,3) then lpermno else . end) as crsp_major_ct,
    count(distinct case when exchcd in (1,2,3) and shrcd in (10,11) then lpermno else . end) as crsp_common_ct,
    count(distinct case when exchcd in (1,2,3) and shrcd in (10,11)
      and not missing(siccd) and not (6000<=siccd<=6999) then lpermno else . end) as crsp_nonfin_ct
  from work.us_names
  group by gvkey,fyear;
quit;
proc sql;
  select count(*) as current_us,
         sum(crsp_link_ct=0) as no_dated_link,
         sum(crsp_link_ct>1) as ambiguous_dated_links,
         sum(crsp_link_ct>0 and crsp_major_ct=0) as no_major_exchange,
         sum(crsp_major_ct=1 and crsp_common_ct=0) as no_common_share,
         sum(crsp_common_ct=1 and crsp_nonfin_ct=0) as no_observed_nonfinancial_sic,
         sum(crsp_major_ct=1) as major_exchange_rows,
         sum(crsp_common_ct=1) as common_major_exchange_rows,
         sum(crsp_nonfin_ct=1) as common_nonfinancial_rows
  from work.us_crsp_flag;
  create table work.reg_crsp as
  select r.*,u.crsp_link_ct,u.crsp_major_ct,u.crsp_common_ct,u.crsp_nonfin_ct
  from work.reg as r
  left join work.us_crsp_flag as u on r.gvkey=u.gvkey and r.fyear=u.fyear;
quit;
data work.reg;
  set work.reg_crsp;
  if missing(crsp_link_ct) then crsp_link_ct=0;
  if missing(crsp_major_ct) then crsp_major_ct=0;
  if missing(crsp_common_ct) then crsp_common_ct=0;
  if missing(crsp_nonfin_ct) then crsp_nonfin_ct=0;
  if fic='USA' then do;
    sample_crsp_major=(sample_current=1 and crsp_major_ct=1);
    sample_crsp_common=(sample_current=1 and crsp_common_ct=1);
    sample_crsp_nonfin=(sample_current=1 and crsp_nonfin_ct=1);
  end;
  else do;
    sample_crsp_major=sample_current;
    sample_crsp_common=sample_current;
    sample_crsp_nonfin=sample_current;
  end;
run;

/* Aggregate audit only; no accounting source rows or issuer values are printed. */
proc sql;
  select count(*) as rows,
         count(distinct gvkey) as firms,
         count(distinct fic) as countries,
         min(fyear) as first_fyear,
         max(fyear) as last_fyear,
         sum(cal_fy_match) as datadate_year_equal_fyear,
         sum(not cal_fy_match) as datadate_year_differs,
         max(aint_diff) as max_deflator_ratio_difference,
         sum(same_currency=0) as currency_code_transition_windows,
         sum(euro_transition=1) as euro_transition_windows,
         sum(sic_complete=1) as strict_history_rows,
         sum(sic_broad=1) as missing_history_allowed_rows,
         sum(sic_t_valid=1) as current_sich_rows,
         sum(sample_current=1) as current_sich_sample,
         sum(sample_strict=1) as strict_sich_sample,
         sum(sample_broad=1) as broad_sich_sample,
         sum(sample_crsp_major=1) as crsp_major_sample,
         sum(sample_crsp_common=1) as crsp_common_sample,
         sum(sample_crsp_nonfin=1) as crsp_nonfin_sample,
         sum(tight_listing=0) as stricter_listing_failures,
         sum(missing(dlnxopr_cal) or missing(dlnsale_cal) or missing(gdpgrowth_cal)) as calendar_alt_missing
  from work.reg;
  select fic,count(*) as firm_years,count(distinct gvkey) as firms,
         sum(sample_current=1) as current_sich_n,
         sum(sample_crsp_major=1) as crsp_major_n,
         sum(sample_crsp_common=1) as crsp_common_n,
         sum(sample_crsp_nonfin=1) as crsp_nonfin_n
  from work.reg group by fic order by fic;
  select fyear,count(*) as firm_years from work.reg group by fyear order by fyear;
quit;

proc sort data=work.reg out=work.regout;
  by gvkey fyear;
run;

libname out ".";
data out.reg;
  set work.regout;
  keep gvkey fyear datadate calyear fic loc_check country law epl epl_component gdpgrowth gdpgrowth_cal
       dlnxopr dlnsale dlnsale_lag dlnxopr_cal dlnsale_cal dlnsale_lag_cal aint
       sic_complete sic_broad sic_t_valid sample_current sample_strict sample_broad
       sample_crsp_major sample_crsp_common sample_crsp_nonfin
       same_currency euro_transition legacy0 legacy1 legacy2 listing tight_listing;
run;

proc sql noprint;
  select count(*) into :nreg trimmed from out.reg;
  select count(distinct gvkey) into :nfirms trimmed from out.reg;
  select count(distinct fic) into :ncountries trimmed from out.reg;
quit;
%put NOTE: SICH-variant union rows=&nreg firms=&nfirms countries=&ncountries;
%macro check_final;
%if &ncountries ne 19 %then %do;
  %put ERROR: Final country support differs from the assigned paper scope;
  %abort cancel;
%end;
%mend;
%check_final;

libname wgr clear;
libname wdf clear;
filename grow clear;
filename dfl clear;
