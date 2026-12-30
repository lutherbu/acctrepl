options errorabend;
libname aa "%sysget(ACCTREPL_SAS_ROOT)/audit/audit_comp" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname out "data";

/* Shift the FEED39 cutoff by the same five calendar years as the sample end. */
%let cutoff='20OCT2016'd;

/* Source metadata checks for the cross-file company key and fee currency. */
proc contents data=aa.feed34_revised_audit_opinions out=out.meta34 noprint; run;
proc contents data=aa.feed03_audit_fees out=out.meta03 noprint; run;
proc contents data=aa.feed39_financial_restatements out=out.meta39 noprint; run;
proc contents data=aa.feed01_auditors out=out.meta01 noprint; run;
proc contents data=aa.feed08_auditor_during out=out.meta08 noprint; run;
proc sql;
  title 'Key field metadata';
  select memname,name,type,length,format
  from out.meta34 where upcase(name) in ('COMPANY_FKEY','AUDITOR_FKEY','FISCAL_YEAR_END_OP','IS_NTH_ADD_OP','FORM_FKEY','MATCHFY_DATE_TTM','MATCHFY_FILING_CODE_TTM')
  union all
  select memname,name,type,length,format
  from out.meta03 where upcase(name) in ('COMPANY_FKEY','AUDITOR_FKEY','AUDIT_GIG_KEY','FISCAL_YEAR_ENDED','CURRENCY_CODE_FKEY')
  union all
  select memname,name,type,length,format
  from out.meta39 where upcase(name) in ('COMPANY_FKEY','FILE_DATE','RES_BEGIN_DATE','RES_END_DATE','RES_PERIOD_OPI_FYE_AUD_FKE_LIS');
  select memname,name,type,length,format
  from out.meta01 where upcase(name) in ('AUDITOR_KEY','AUDITOR_NAME');
  select memname,name,type,length,format
  from out.meta08 where upcase(name) in ('COMPANY_FKEY','AUDITOR_FKEY','EVENT_DATE','DEDUCED_BEGIN_DATE','DEDUCED_END_DATE');
  title 'FEED03 MATCHFY field metadata';
  select name,type,length,format
  from out.meta03 where index(upcase(name),'MATCHFY')=1 order by name;
  title;
quit;

/* Census 2000 metro population and county components, using the accepted files. */
filename msa3 "%sysget(ACCTREPL_INPUT_9)" encoding='utf-8';
filename msa1 "%sysget(ACCTREPL_INPUT_10)" encoding='utf-8';
filename sfgeo zip "%sysget(ACCTREPL_INPUT_11)" member='usgeo.uf1';

data out.msa_pop;
  infile msa3 lrecl=2000 truncover;
  length raw $2000 msa_name $100 token $200 pop_txt $30;
  input raw $char2000.;
  msa_txt=strip(scan(raw,1,'09'x,'m'));
  msa_name=strip(scan(raw,3,'09'x,'m'));
  pop_txt='';
  do scan_idx=4 to 30;
    token=compress(scan(raw,scan_idx,'09'x,'m'),', ');
    if lengthn(strip(token))>0 and notdigit(strip(token))=0 then do;
      pop_txt=token;
      leave;
    end;
  end;
  if lengthn(strip(msa_txt))=4 and notdigit(strip(msa_txt))=0 and lengthn(strip(pop_txt))>0;
  msa_code=input(msa_txt,best32.);
  pop2000=input(pop_txt,best32.);
  if pop2000>0;
  keep msa_code msa_name pop2000;
run;

data out.msa_county;
  infile msa1 lrecl=2000 truncover;
  length raw $2000 msa_txt $8 county $8;
  input raw $char2000.;
  msa_txt=strip(scan(raw,1,'09'x,'m'));
  county=compress(scan(raw,3,'09'x,'m'),' ');
  if lengthn(strip(msa_txt))=4 and notdigit(strip(msa_txt))=0 and
     lengthn(strip(county))=5 and notdigit(strip(county))=0;
  msa_code=input(msa_txt,best32.);
  keep msa_code county;
run;

data out.census_direct out.census_place_names out.census_place_comp out.census_cousub;
  infile sfgeo lrecl=500 truncover;
  length sumlev $3 geocomp $2 state_fips $2 state $2 county $3 place $5 cousub $5
         msa_txt $4 areaname $90 citykey $90 county_key $5;
  input @9 sumlev $3. @12 geocomp $2. @30 state_fips $2. @32 county $3.
        @37 cousub $5. @46 place $5. @107 msa_txt $4. @201 areaname $90.;
  if geocomp='00' and sumlev in ('160','070','155','060') and
     state_fips not in ('00','72','78') and
     lengthn(strip(state_fips))=2 and notdigit(strip(state_fips))=0;
  state=upcase(fipstate(input(state_fips,2.)));
  if missing(state) then delete;
  county_key=cats(state_fips,county);
  if lengthn(strip(msa_txt))=4 and notdigit(strip(msa_txt))=0 then msa_code=input(msa_txt,best32.);
  else msa_code=.;
  citykey=compress(upcase(strip(areaname)),,'kad');
  if length(citykey)>=4 and substr(citykey,length(citykey)-3,4)='CITY' then citykey=substr(citykey,1,length(citykey)-4);
  if length(citykey)>=4 and substr(citykey,length(citykey)-3,4)='TOWN' then citykey=substr(citykey,1,length(citykey)-4);
  if length(citykey)>=7 and substr(citykey,length(citykey)-6,7)='VILLAGE' then citykey=substr(citykey,1,length(citykey)-7);
  if length(citykey)>=7 and substr(citykey,length(citykey)-6,7)='BOROUGH' then citykey=substr(citykey,1,length(citykey)-7);
  if length(citykey)>=8 and substr(citykey,length(citykey)-7,8)='TOWNSHIP' then citykey=substr(citykey,1,length(citykey)-8);
  if length(citykey)>=3 and substr(citykey,length(citykey)-2,3)='CDP' then citykey=substr(citykey,1,length(citykey)-3);
  if length(citykey)>=10 and substr(citykey,length(citykey)-9,10)='COUNTYPART' then citykey=substr(citykey,1,length(citykey)-10);
  if substr(citykey,1,18)='NASHVILLEDAVIDSON' then citykey='NASHVILLEDAVIDSON';
  if substr(citykey,1,16)='LEXINGTONFAYETTE' then citykey='LEXINGTONFAYETTE';
  if index(citykey,'REMAINDER')>0 then delete;
  if sumlev='160' and place not in ('00000','99999') and not missing(msa_code) and msa_code>0 then output out.census_direct;
  if sumlev='070' and not missing(county) and not missing(place) and place not in ('00000','99999') then output out.census_place_names;
  if sumlev='155' and not missing(county) and not missing(place) and place not in ('00000','99999') then output out.census_place_comp;
  if sumlev='060' and not missing(county) and not missing(cousub) and cousub not in ('00000','99999') then output out.census_cousub;
  keep state_fips state county county_key place cousub msa_code areaname citykey sumlev;
run;

/* Read the assigned Audit Analytics and Compustat inputs through read-only libraries. */
data out.auditor_master0;
  set aa.feed01_auditors(keep=auditor_key auditor_name);
  audnum=input(compress(vvalue(auditor_key),,'kd'),best32.);
  audnm=compress(upcase(auditor_name));
  big4=0;
  if index(audnm,'ERNST')>0 then big4=1;
  else if index(audnm,'DELOITTE')>0 then big4=2;
  else if index(audnm,'KPMG')>0 then big4=3;
  else if index(audnm,'PRICEWATERHOUSE')>0 or index(audnm,'PWC')>0 then big4=4;
  if big4>0 and not missing(audnum);
  keep audnum big4;
run;
proc sql;
  create table out.auditor_master as
  select audnum,max(big4) as master_big4,count(distinct big4) as n_big4
  from out.auditor_master0 group by audnum;
quit;
data out.op_all0;
  set aa.feed34_revised_audit_opinions(keep=company_fkey audit_op_key auditor_fkey
      auditor_name auditor_affilname auditor_country auditor_city auditor_state
      fiscal_year_end_op sig_date_of_op is_nth_add_op form_fkey
      matchfy_date_ttm matchfy_filing_code_ttm matchfy_balsh_assets
      matchfy_incmst_netinc_ttm);
  length audnm $160 city $50 state $2;
  audnm=compress(upcase(catx(' ',auditor_name,auditor_affilname)));
  big4=0;
  if index(audnm,'ERNST')>0 then big4=1;
  else if index(audnm,'DELOITTE')>0 then big4=2;
  else if index(audnm,'KPMG')>0 then big4=3;
  else if index(audnm,'PRICEWATERHOUSE')>0 or index(audnm,'PWC')>0 then big4=4;
  us_office=(upcase(compress(auditor_country)) in
     ('UNITEDSTATES','UNITEDSTATESOFAMERICA','USA','US'));
  city=strip(auditor_city); state=upcase(strip(auditor_state));
  audnum=input(compress(vvalue(auditor_fkey),,'kd'),best32.);
  fye=fiscal_year_end_op;
  fy=year(fye)-(month(fye)<=5);
  ciknum=input(compress(vvalue(company_fkey),,'kd'),best32.);
  if us_office and not missing(fye) and fy>=2002 and fy<=2016;
  keep company_fkey ciknum audit_op_key auditor_fkey audnum auditor_name auditor_country
       city state fye fy sig_date_of_op is_nth_add_op form_fkey matchfy_date_ttm
       matchfy_filing_code_ttm matchfy_balsh_assets matchfy_incmst_netinc_ttm big4;
run;
proc sql;
  create table out.op_all_join as
  select a.*,m.master_big4,m.n_big4
  from out.op_all0 a left join out.auditor_master m on a.audnum=m.audnum;
quit;
data out.op_all;
  set out.op_all_join;
  if big4=0 and n_big4=1 then big4=master_big4;
  drop master_big4 n_big4;
run;

/* Validate the FEED34 original auditor spell against FEED08 dated intervals. */
data out.spell0;
  set aa.feed08_auditor_during(keep=company_fkey auditor_fkey event_type event_date
      deduced_begin_date deduced_end_date);
  ciknum=input(compress(vvalue(company_fkey),,'kd'),best32.);
  audnum=input(compress(vvalue(auditor_fkey),,'kd'),best32.);
  if not missing(ciknum) and not missing(audnum) and not missing(deduced_begin_date)
     and not missing(deduced_end_date) and deduced_begin_date<=deduced_end_date;
run;
proc sql;
  create table out.op_spell as
  select o.ciknum,o.audit_op_key,o.fy,count(s.ciknum) as spell_matches
  from (select distinct ciknum,audit_op_key,audnum,fye,fy from out.op_all) o
  left join out.spell0 s on o.ciknum=s.ciknum and o.audnum=s.audnum and
       o.fye between s.deduced_begin_date and s.deduced_end_date
  group by o.ciknum,o.audit_op_key,o.fy;
quit;

data out.comp_map0;
  set comp.company(keep=cik gvkey fic);
  length fic3 $3;
  ciknum=input(compress(vvalue(cik),,'kd'),best32.);
  fic3=upcase(strip(fic));
  if not missing(ciknum) and not missing(gvkey);
  keep ciknum gvkey fic3;
run;
proc sort data=out.comp_map0 nodupkey; by ciknum gvkey fic3; run;
proc sql;
  create table out.comp_map as
  select ciknum,min(gvkey) as gvkey length=7,min(fic3) as fic3 length=3,
         count(distinct gvkey) as n_gvkey,count(distinct fic3) as n_fic
  from out.comp_map0 group by ciknum
  having calculated n_gvkey=1 and calculated n_fic<=1;
  create table out.comp_cik as
  select ciknum,
         case when count(distinct fic3)=1 then min(fic3) else '' end as fic3 length=3,
         count(distinct gvkey) as n_gvkey,count(distinct fic3) as n_fic
  from out.comp_map0 group by ciknum;
quit;

data out.sich0;
  set comp.co_industry(keep=gvkey year sich);
  if year>=2002 and year<=2016 and sich>0;
  sic2=floor(sich/100);
  if sic2>=1 and sic2<=99;
  keep gvkey year sich sic2;
run;
proc sql;
  create table out.sich as
  select gvkey,year,min(sich) as sich,min(sic2) as sic2,
         count(distinct sich) as n_sich,count(distinct sic2) as n_sic2
  from out.sich0 group by gvkey,year
  having calculated n_sic2=1;
  create table out.sic_cikyr0 as
  select m.ciknum,s.year,min(s.sic2) as sic2,
         count(distinct s.sic2) as n_sic2,
         count(distinct m.gvkey) as n_gvkey_sic,
         c.n_gvkey,c.n_fic,(c.n_gvkey>1) as sic_multi_gvkey
  from out.comp_map0 m inner join out.sich s on m.gvkey=s.gvkey
  inner join out.comp_cik c on m.ciknum=c.ciknum
  where c.n_fic<=1
  group by m.ciknum,s.year,c.n_gvkey,c.n_fic;
  create table out.sic_cikyr as
  select ciknum,year,sic2,sic_multi_gvkey,n_gvkey,n_fic
  from out.sic_cikyr0
  where n_sic2=1 and n_gvkey_sic=n_gvkey;
quit;

/* Build supported Census city-to-MSA links via place/county components. */
data out.city_universe;
  set out.op_all;
  if city ne '' and state ne '';
  citykey=compress(upcase(strip(city)),,'kad');
  if citykey='NASHVILLE' then citykey='NASHVILLEDAVIDSON';
  if citykey='LEXINGTON' then citykey='LEXINGTONFAYETTE';
  if citykey='PARSIPPANY' then citykey='PARSIPPANYTROYHILLS';
  if citykey='MOUNTLAUREL' then citykey='MOUNTLAUREL';
  keep city state citykey;
run;
proc sort data=out.city_universe nodupkey; by state citykey; run;
proc sql;
  create table out.city_msa_direct as
  select distinct u.state,u.city,u.citykey,1 as source_rank,d.msa_code
  from out.city_universe u inner join out.census_direct d
    on u.state=d.state and u.citykey=d.citykey;
  create table out.city_msa_place as
  select distinct u.state,u.city,u.citykey,2 as source_rank,m.msa_code
  from out.city_universe u inner join out.census_place_names n
    on u.state=n.state and u.citykey=n.citykey
  inner join out.census_place_comp p on n.state=p.state and n.place=p.place
  inner join out.msa_county m on p.county_key=m.county;
  create table out.city_msa_cousub as
  select distinct u.state,u.city,u.citykey,3 as source_rank,m.msa_code
  from out.city_universe u inner join out.census_cousub c
    on u.state=c.state and u.citykey=c.citykey
  inner join out.msa_county m on c.county_key=m.county;
  create table out.city_msa0 as
  select * from out.city_msa_direct
  union all select * from out.city_msa_place
  union all select * from out.city_msa_cousub;
  create table out.city_msa_rank as
  select state,city,citykey,min(source_rank) as source_rank
  from out.city_msa0 group by state,city,citykey;
  create table out.city_msa_unique as
  select a.state,a.city,a.citykey,min(a.msa_code) as msa_code,
         count(distinct a.msa_code) as n_msa
  from out.city_msa0 a inner join out.city_msa_rank b
    on a.state=b.state and a.citykey=b.citykey and a.source_rank=b.source_rank
  group by a.state,a.city,a.citykey;
  create table out.city_msa as
  select a.state,a.city,a.citykey,a.msa_code,b.pop2000,b.msa_name,
         (a.n_msa=1 and b.pop2000>0) as msa_ok
  from out.city_msa_unique a left join out.msa_pop b on a.msa_code=b.msa_code;
quit;

/* Preserve all audited client-year rows when constructing the broad office-size denominator. */
data out.op_big4_src;
  set out.op_all;
  if big4>0 and fy>=2003 and fy<=2013;
  if missing(ciknum) then delete;
  if missing(is_nth_add_op) then add_priority=1;
  else if is_nth_add_op=0 then add_priority=0;
  else add_priority=2;
run;
proc sort data=out.op_big4_src out=out.op_big4_sort;
  by ciknum fy add_priority sig_date_of_op audit_op_key;
run;
data out.client_fy;
  set out.op_big4_sort;
  by ciknum fy;
  if first.fy;
run;

/* Audit fee records: one latest accepted record per Audit GIG, then exact FYE or unique FY-city match. */
data out.fee0;
  set aa.feed03_audit_fees(keep=company_fkey auditor_fkey audit_gig_key fiscal_year
      fiscal_year_ended audit_fees non_audit_fees total_fees currency_code_fkey file_date
      matchfy_balsh_assets matchfy_incmst_netinc_ttm matchfy_date_ttm matchfy_filing_code_ttm);
  ciknum=input(compress(vvalue(company_fkey),,'kd'),best32.);
  audnum=input(compress(vvalue(auditor_fkey),,'kd'),best32.);
  fye=fiscal_year_ended;
  fy=year(fye)-(month(fye)<=5);
  if fy>=2003 and fy<=2013 and not missing(ciknum) and not missing(audnum);
run;
proc sort data=out.fee0; by ciknum audit_gig_key descending file_date; run;
data out.fee0;
  set out.fee0;
  by ciknum audit_gig_key;
  if first.audit_gig_key;
run;

data out.office_link0;
  set out.op_all;
  if missing(ciknum) or missing(audnum) then delete;
  audnum=input(compress(vvalue(auditor_fkey),,'kd'),best32.);
  if missing(is_nth_add_op) then add_priority=1;
  else if is_nth_add_op=0 then add_priority=0;
  else add_priority=2;
run;
proc sort data=out.office_link0 out=out.office_link_sort;
  by ciknum audnum fye add_priority sig_date_of_op audit_op_key;
run;
data out.office_link;
  set out.office_link_sort;
run;
proc sort data=out.office_link; by ciknum audnum fye add_priority sig_date_of_op audit_op_key; run;
data out.office_link;
  set out.office_link;
  by ciknum audnum fye;
  if first.fye;
run;
proc sql;
  create table out.fee_exact as
  select f.*,o.big4,o.auditor_name,o.city,o.state,o.audit_op_key
  from out.fee0 f inner join out.office_link o
    on f.ciknum=o.ciknum and f.audnum=o.audnum and f.fye=o.fye;
  create table out.fee_exact_keys as
  select distinct ciknum,audit_gig_key from out.fee_exact;
  create table out.fee_missing as
  select f.* from out.fee0 f
  left join out.fee_exact_keys e on f.ciknum=e.ciknum and f.audit_gig_key=e.audit_gig_key
  where missing(e.audit_gig_key);
  create table out.city_by_fy as
  select ciknum,audnum,fy,count(distinct cats(city,'|',state)) as n_city
  from out.office_link group by ciknum,audnum,fy;
quit;
proc sort data=out.office_link out=out.office_link_fy_sort;
  by ciknum audnum fy add_priority sig_date_of_op fye audit_op_key;
run;
data out.office_link_fy_one;
  set out.office_link_fy_sort;
  by ciknum audnum fy;
  if first.fy;
run;
proc sql;
  create table out.fee_fallback as
  select f.*,o.big4,o.auditor_name,o.city,o.state,o.audit_op_key
  from out.fee_missing f inner join out.office_link_fy_one o
    on f.ciknum=o.ciknum and f.audnum=o.audnum and f.fy=o.fy
  inner join out.city_by_fy c on o.ciknum=c.ciknum and o.audnum=c.audnum and o.fy=c.fy
  where c.n_city=1 and o.city ne '' and o.state ne '';
quit;
data out.fee_office;
  set out.fee_exact(in=exact_link) out.fee_fallback(in=fallback_link);
  fee_link_exact=exact_link;
  if upcase(currency_code_fkey) ne 'USD' then delete;
  if missing(total_fees) and nmiss(audit_fees,non_audit_fees)=0 then total_fees=sum(audit_fees,non_audit_fees);
  if total_fees>=0;
  if missing(currency_code_fkey) then currency_missing=1; else currency_missing=0;
run;

/* Historical SIC is linked through normalized CIK and year, with no current-SIC substitution. */
proc sql;
  create table out.fee_sic as
  select f.*,m.fic3,m.n_gvkey,m.n_fic,s.sic2,s.sic_multi_gvkey
  from out.fee_office f left join out.comp_cik m on f.ciknum=m.ciknum
  left join out.sic_cikyr s on f.ciknum=s.ciknum and f.fy=s.year;
  create table out.fee_matchfy as
  select ciknum,audnum,fy,
         count(distinct fye) as n_fye,
         count(distinct matchfy_date_ttm) as n_date,
         min(matchfy_date_ttm) as fee_matchfy_date format=yymmdd10.,
         count(distinct matchfy_balsh_assets) as n_assets,
         min(matchfy_balsh_assets) as fee_matchfy_assets,
         count(distinct matchfy_incmst_netinc_ttm) as n_netinc,
         min(matchfy_incmst_netinc_ttm) as fee_matchfy_netinc,
         count(distinct matchfy_filing_code_ttm) as n_code,
         min(matchfy_filing_code_ttm) as fee_matchfy_code length=12,
         sum(missing(matchfy_date_ttm)) as missing_date,
         sum(missing(matchfy_balsh_assets)) as missing_assets,
         sum(missing(matchfy_incmst_netinc_ttm)) as missing_netinc,
         sum(missing(matchfy_filing_code_ttm)) as missing_code
  from out.fee_sic where fee_link_exact=1 and currency_code_fkey='USD'
  group by ciknum,audnum,fy;
quit;
proc sql;
  create table out.nat_fee as
  select fy,sic2,cats('B',put(big4,1.)) as audgroup length=16,
       sum(audit_fees) as audfees
  from out.fee_sic where big4>0 and (fic3='USA' or missing(fic3)) and
       not missing(sic2) and not missing(audit_fees) and audit_fees>=0
  group by fy,sic2,calculated audgroup;
  create table out.nat_top as
  select fy,sic2,max(audfees) as topfee from out.nat_fee group by fy,sic2;
  create table out.nat_leader as
  select a.fy,a.sic2,a.audgroup,(a.audfees=b.topfee) as national_leader
  from out.nat_fee a inner join out.nat_top b on a.fy=b.fy and a.sic2=b.sic2;
  create table out.city_fee as
  select fy,sic2,city,state,cats('B',put(big4,1.)) as audgroup length=16,
       sum(audit_fees) as audfees
  from out.fee_sic where big4>0 and (fic3='USA' or missing(fic3)) and
       not missing(sic2) and city ne '' and state ne '' and
       not missing(audit_fees) and audit_fees>=0
  group by fy,sic2,city,state,calculated audgroup;
  create table out.city_top as
  select fy,sic2,city,state,max(audfees) as topfee from out.city_fee
  group by fy,sic2,city,state;
  create table out.city_leader as
  select a.fy,a.sic2,a.city,a.state,a.audgroup,(a.audfees=b.topfee) as city_leader
  from out.city_fee a inner join out.city_top b
    on a.fy=b.fy and a.sic2=b.sic2 and a.city=b.city and a.state=b.state;
  create table out.office_revenue as
  select big4,city,state,fy,sum(total_fees) as office_fee
  from out.fee_sic where big4>0 and
       city ne '' and state ne '' and not missing(total_fees)
  group by big4,city,state,fy;
  create table out.office_revenue_dom as
  select big4,city,state,fy,sum(total_fees) as office_fee_domestic
  from out.fee_sic where big4>0 and (fic3='USA' or missing(fic3)) and
       city ne '' and state ne '' and not missing(total_fees)
  group by big4,city,state,fy;
  create table out.client_fee as
  select ciknum,audnum,fy,sum(audit_fees) as audit_fee,
         sum(non_audit_fees) as nonaudit_fee,sum(total_fees) as total_fee,
         count(distinct audit_gig_key) as fee_gigs,
         max(currency_missing) as currency_missing
  from out.fee_sic group by ciknum,audnum,fy;
quit;

/* FEED39 period-to-original-opinion mapping; do not use notification-date auditor for the original issue. */
data out.rest0;
  set aa.feed39_financial_restatements(keep=restatement_notification_key restatement_type
      res_begin_date res_end_date quarterly_restated_only
      res_period_opi_fye_aud_fke_lis company_fkey file_date event_date
      res_adverse res_improves initial_cum_net_income restated_cum_net_income);
  if not missing(file_date) and file_date<=&cutoff;
  valid_period=(not missing(res_begin_date) and not missing(res_end_date) and res_begin_date<=res_end_date);
  financial=(index(upcase(restatement_type),'FINANCIAL')>0 and index(upcase(restatement_type),'FIN 48')=0);
  fin48=(index(upcase(restatement_type),'FIN 48')>0 or index(upcase(restatement_type),'FIN48')>0);
  broad_type=(financial or index(upcase(restatement_type),'OUT OF PERIOD')>0 or
              index(upcase(restatement_type),'SAB 108')>0 or fin48);
  ciknum=input(compress(vvalue(company_fkey),,'kd'),best32.);
  orig_aud_list=upcase(compbl(res_period_opi_fye_aud_fke_lis));
  if broad_type and not missing(ciknum);
run;

/* All unique original opinion periods, with prior fiscal end for quarter-only coverage. */
data out.op_period0;
  set out.op_all;
  if missing(is_nth_add_op) then add_priority=1;
  else if is_nth_add_op=0 then add_priority=0;
  else delete;
  if missing(ciknum) then delete;
run;
proc sort data=out.op_period0 out=out.op_period_sort;
  by ciknum fye add_priority sig_date_of_op audit_op_key;
run;
data out.op_period;
  set out.op_period_sort;
  by ciknum fye;
  retain last_fye;
  if first.ciknum then prior_fye=.; else prior_fye=last_fye;
  if first.fye then do;
    output;
    last_fye=fye;
  end;
run;
proc sql;
  create table out.rest_candidates0 as
  select e.restatement_notification_key,e.ciknum,e.restatement_type,e.financial,e.fin48,
         e.valid_period,e.res_begin_date,e.res_end_date,e.file_date,e.orig_aud_list,
         e.quarterly_restated_only,e.res_adverse,e.res_improves,e.broad_type,
         a.company_fkey,a.fye,a.fy,a.sig_date_of_op,a.auditor_fkey,a.audnum,
         a.big4,a.city,a.state,a.audit_op_key,a.prior_fye
  from out.rest0 e inner join out.op_period a on e.ciknum=a.ciknum and
       ((e.valid_period=1 and a.fye between e.res_begin_date and e.res_end_date) or
        (e.valid_period=1 and e.quarterly_restated_only=1 and
         a.fye>e.res_end_date and not missing(a.prior_fye) and a.prior_fye<e.res_end_date))
  where e.file_date>a.sig_date_of_op;
quit;
data out.rest_candidates;
  set out.rest_candidates0;
  aud_txt=strip(put(audnum,best12.));
  aud_z8=strip(put(audnum,z8.));
  list_match=(not missing(audnum) and not missing(orig_aud_list) and
       (findw(orig_aud_list,aud_txt,', ;/|:', 'it')>0 or
        findw(orig_aud_list,aud_z8,', ;/|:', 'it')>0));
  fy=year(fye)-(month(fye)<=5);
  if fy>=2003 and fy<=2013;
run;
proc sql;
  create table out.rest_event_fy0 as
  select restatement_notification_key,ciknum,fy,max(list_match) as exact_event_match,
         max(not missing(orig_aud_list)) as list_present,
         count(distinct fye) as candidate_fyes,
         count(distinct audnum) as candidate_auditors,
         max(financial) as financial,max(broad_type) as broad_type
  from out.rest_candidates group by restatement_notification_key,ciknum,fy;
quit;
data out.rest_event_fy;
  set out.rest_event_fy0;
  unique_no_list=(list_present=0 and candidate_fyes=1 and candidate_auditors=1);
  event_match=(exact_event_match=1 or unique_no_list=1);
run;
proc sql;
  create table out.rest_fye as
  select c.*
  from out.rest_candidates c inner join out.rest_event_fy e
    on c.restatement_notification_key=e.restatement_notification_key and c.ciknum=e.ciknum and c.fy=e.fy
  where c.list_match=1 or e.unique_no_list=1;
  create table out.rest_fye_list as
  select * from out.rest_candidates where list_match=1;
  create table out.rest_by_fy as
  select ciknum,fy,
         max(financial) as rest_fin,
         max(broad_type) as rest_broad,
         count(distinct restatement_notification_key) as rest_notices,
         count(distinct case when financial=1 then audnum else . end) as rest_fin_auditors,
         count(distinct case when broad_type=1 then audnum else . end) as rest_broad_auditors
  from out.rest_fye group by ciknum,fy;
  create table out.rest_by_fy_list as
  select ciknum,fy,
         max(financial) as rest_fin_list,
         max(broad_type) as rest_broad_list,
         count(distinct case when broad_type=1 then audnum else . end) as rest_broad_list_auditors
  from out.rest_fye_list group by ciknum,fy;
  create table out.restcase_keys as
  select ciknum,fy,min(audnum) as original_auditor,
         count(distinct audnum) as n_original_auditors
  from out.rest_fye group by ciknum,fy;
  create table out.case_audit0 as
  select distinct a.*
  from out.op_period a inner join out.restcase_keys k
    on a.ciknum=k.ciknum and a.fy=k.fy and a.audnum=k.original_auditor
  where k.n_original_auditors=1;
  create table out.unmatched_by_fy as
  select ciknum,fy,1 as unknown_original_link,
         max(financial) as unknown_financial
  from out.rest_event_fy where event_match=0 group by ciknum,fy;
  create table out.unmatched_list_by_fy as
  select distinct ciknum,fy,1 as unknown_exact_list
  from out.rest_event_fy where exact_event_match=0;
  create table out.unknown_by_company as
  select e.ciknum,a.fy,
         max(e.fin48) as unknown_fin48,
         max(e.broad_type) as unknown_broad_date,
         max(e.financial) as unknown_financial_date
  from out.rest0 e inner join out.op_period a on e.ciknum=a.ciknum
  where e.broad_type=1 and e.valid_period=0 and e.file_date>a.sig_date_of_op and
        a.fy between 2003 and 2013
  group by e.ciknum,a.fy;
quit;
proc sort data=out.case_audit0; by ciknum fy sig_date_of_op fye audit_op_key; run;
data out.case_audit;
  set out.case_audit0;
  by ciknum fy;
  if first.fy;
  rename auditor_fkey=case_auditor audnum=case_audnum big4=case_big4 city=case_city state=case_state
         fye=case_fye sig_date_of_op=case_sig audit_op_key=case_op
         form_fkey=case_form matchfy_date_ttm=case_matchfy_date
         matchfy_filing_code_ttm=case_matchfy_code
         matchfy_balsh_assets=case_assets matchfy_incmst_netinc_ttm=case_netinc;
run;
proc sort data=out.client_fy; by ciknum fy; run;
data out.client_fy_final;
  merge out.client_fy(in=d) out.case_audit(in=c);
  by ciknum fy;
  if d;
  if c then do;
    auditor_fkey=case_auditor; audnum=case_audnum; big4=case_big4; city=case_city; state=case_state;
    fye=case_fye; sig_date_of_op=case_sig; audit_op_key=case_op;
    form_fkey=case_form; matchfy_date_ttm=case_matchfy_date;
    matchfy_filing_code_ttm=case_matchfy_code;
    matchfy_balsh_assets=case_assets; matchfy_incmst_netinc_ttm=case_netinc;
  end;
  if big4>0;
run;
proc sql;
  create table out.office_size as
  select a.big4,a.city,a.state,a.fy,count(distinct a.ciknum) as office
  from out.client_fy_final a left join out.comp_cik m on a.ciknum=m.ciknum
  group by a.big4,a.city,a.state,a.fy;
  create table out.office_size_dom as
  select a.big4,a.city,a.state,a.fy,count(distinct a.ciknum) as office_domestic
  from out.client_fy_final a left join out.comp_cik m on a.ciknum=m.ciknum
  where m.fic3='USA' or missing(m.fic3)
  group by a.big4,a.city,a.state,a.fy;
  create table out.rest_flags as
  select a.ciknum,a.fy,
         case when r.rest_fin=1 and r.rest_fin_auditors=1 then 1
              when r.rest_fin_auditors>1 or coalesce(u.unknown_financial_date,0)=1 or
                   coalesce(x.unknown_financial,0)=1 then .
              else coalesce(r.rest_fin,0) end as rest_fin,
         case when r.rest_broad=1 and r.rest_broad_auditors=1 then 1
              when r.rest_broad_auditors>1 or coalesce(u.unknown_broad_date,0)=1 or
                   coalesce(x.unknown_original_link,0)=1 then .
              else coalesce(r.rest_broad,0) end as rest_broad,
         case when rl.rest_broad_list=1 and rl.rest_broad_list_auditors=1 then 1
              when rl.rest_broad_list_auditors>1 or coalesce(u.unknown_broad_date,0)=1 or
                   coalesce(xl.unknown_exact_list,0)=1 then .
              else coalesce(rl.rest_broad_list,0) end as rest_broad_list,
         coalesce(u.unknown_fin48,0) as unknown_fin48,
         coalesce(u.unknown_broad_date,0) as unknown_broad_date,
         coalesce(u.unknown_financial_date,0) as unknown_financial_date,
         coalesce(x.unknown_original_link,0) as unknown_original_link,
         coalesce(x.unknown_financial,0) as unknown_financial,
         coalesce(r.rest_notices,0) as rest_notices
  from out.client_fy_final a left join out.rest_by_fy r
    on a.ciknum=r.ciknum and a.fy=r.fy
  left join out.unknown_by_company u on a.ciknum=u.ciknum and a.fy=u.fy
  left join out.unmatched_by_fy x on a.ciknum=x.ciknum and a.fy=x.fy
  left join out.rest_by_fy_list rl on a.ciknum=rl.ciknum and a.fy=rl.fy
  left join out.unmatched_list_by_fy xl on a.ciknum=xl.ciknum and a.fy=xl.fy;
quit;

/* FEED02 auditor changes: paper-FY indicator and 365-day text-timing comparison. */
data out.changes;
  set aa.feed02_auditor_changes(keep=company_fkey engage_date dismiss_date
      engaged_auditor_key dismiss_key auditor_change_key);
  if missing(engage_date) then delete;
  ciknum=input(compress(vvalue(company_fkey),,'kd'),best32.);
  change_fy=year(engage_date)-(month(engage_date)<=5);
  if not missing(ciknum);
run;
proc sql;
  create table out.change_fy as
  select ciknum,change_fy as fy,max(1) as auditor_change
  from out.changes group by ciknum,change_fy;
  create table out.change_1y as
  select a.ciknum,a.fy,max(1) as auditor_change_1y
  from out.client_fy_final a inner join out.changes c
    on a.ciknum=c.ciknum and c.engage_date<=a.sig_date_of_op and
       c.engage_date>=a.sig_date_of_op-365
  group by a.ciknum,a.fy;
quit;

/* Attach Census city support and historical SIC to the broad firm-year roster. */
proc sql;
  create table out.sample0 as
  select a.*,o.office,od.office_domestic,m.msa_code,m.msa_name,m.pop2000,
         cm.fic3,cm.n_gvkey,cm.n_fic,si.sic2,si.sic_multi_gvkey,
         compress(upcase(a.city),,'kad') as sec_city length=50,
         (case when cm.fic3='USA' then 1 when cm.fic3 ne '' then 0 else . end) as us_fic,
         (case when missing(a.city) then . when compress(upcase(a.city),,'kad') in
              ('ATLANTA','BOSTON','CHICAGO','DALLAS','FORTWORTH','DALLASFORTWORTH',
               'DENVER','LOSANGELES','MIAMI','NEWYORK','PHILADELPHIA','SALTLAKECITY',
               'SANFRANCISCO','WASHINGTON','WASHINGTONDC') then 0 else 1 end) as sec_reg_far
  from out.client_fy_final a
  left join out.office_size o on a.big4=o.big4 and a.city=o.city and a.state=o.state and a.fy=o.fy
  left join out.office_size_dom od on a.big4=od.big4 and a.city=od.city and a.state=od.state and a.fy=od.fy
  left join out.city_msa m on a.city=m.city and a.state=m.state and m.msa_ok=1
  left join out.comp_cik cm on a.ciknum=cm.ciknum
  left join out.sic_cikyr si on a.ciknum=si.ciknum and a.fy=si.year;
quit;

/* SEC regional-office fixed effects use the 11 post-2007 parent jurisdictions. */
data out.sample1;
  set out.sample0;
  sec_region=.;
  if state in ('AL','GA','NC','SC','TN') then sec_region=1;
  else if state in ('CT','ME','MA','NH','RI','VT') then sec_region=2;
  else if state in ('KY','IL','IN','IA','MI','MN','MO','OH','WI') then sec_region=3;
  else if state in ('CO','NE','NM','ND','SD','WY','KS') then sec_region=4;
  else if state in ('AR','OK','TX') then sec_region=5;
  else if state in ('AZ','HI','NV') then sec_region=6;
  else if state='CA' then do;
    if sec_city in ('LOSANGELES','RIVERSIDE','SANBERNARDINO','SANDIEGO','SANTABARBARA',
                    'VENTURA','OXNARD','PALMSPRINGS','PALMDALE','LANCASTER','BAKERSFIELD') then sec_region=6;
    else if sec_city in ('SANFRANCISCO','OAKLAND','SANJOSE','SACRAMENTO','FRESNO',
                         'STOCKTON','MODESTO','SANTAROSA','SALINAS','CHICO') then sec_region=11;
  end;
  else if state in ('FL','LA','MS') then sec_region=7;
  else if state in ('NY','NJ') then sec_region=8;
  else if state in ('DE','DC','MD','PA','VA','WV') then sec_region=9;
  else if state='UT' then sec_region=10;
  else if state in ('AK','ID','MT','OR','WA') then sec_region=11;
  if missing(is_nth_add_op) then add_priority=1;
  else if is_nth_add_op=0 then add_priority=0;
  else add_priority=2;
  assets=matchfy_balsh_assets;
  netinc=matchfy_incmst_netinc_ttm;
  if assets>0 then size=log(assets); else size=.;
  if not missing(netinc) then loss=(netinc<0); else loss=.;
run;

/* Fee-office totals are formed before any complete-case screen. */
proc sql;
  create table out.sample2 as
  select a.*,f.audit_fee,f.nonaudit_fee,f.total_fee,f.fee_gigs,f.currency_missing,
         case when f.audit_fee>0 then log(f.audit_fee) else . end as audit,
         case when f.nonaudit_fee>0 then log(f.nonaudit_fee) else . end as nonaudit,
         case when f.nonaudit_fee>=0 then log(1+f.nonaudit_fee) else . end as nonaudit1p,
         r.office_fee,
         case when r.office_fee>0 then f.total_fee/r.office_fee else . end as influence,
         rd.office_fee_domestic,
         case when rd.office_fee_domestic>0 then f.total_fee/rd.office_fee_domestic else . end as influence_domestic,
         n.national_leader,c.city_leader,
         coalesce(ch.auditor_change,0) as auditor_change,
         coalesce(ch1.auditor_change_1y,0) as auditor_change_1y,
         case when a.pop2000>0 then log(a.pop2000) else . end as ln_population,
         x.rest_fin as rest_fin,
         x.rest_broad as restatement,
         x.rest_broad_list as rest_broad_list,
         case when fm.n_fye=1 and fm.n_date=1 and fm.n_assets=1 and fm.n_netinc=1 and
                       fm.n_code=1 and fm.missing_date=0 and fm.missing_assets=0 and
                       fm.missing_netinc=0 and fm.missing_code=0 and fm.fee_matchfy_date=a.fye
              then 1 else 0 end as fee_matchfy_unique,
         case when fm.n_fye=1 and fm.n_date=1 and fm.n_assets=1 and fm.n_netinc=1 and
                       fm.n_code=1 and fm.missing_date=0 and fm.missing_assets=0 and
                       fm.missing_netinc=0 and fm.missing_code=0 and fm.fee_matchfy_date=a.fye
              then fm.fee_matchfy_date else . end as fee_date_exact format=yymmdd10.,
         case when fm.n_fye=1 and fm.n_date=1 and fm.n_assets=1 and fm.n_netinc=1 and
                       fm.n_code=1 and fm.missing_date=0 and fm.missing_assets=0 and
                       fm.missing_netinc=0 and fm.missing_code=0 and fm.fee_matchfy_date=a.fye
              then fm.fee_matchfy_assets else . end as fee_assets_exact,
         case when fm.n_fye=1 and fm.n_date=1 and fm.n_assets=1 and fm.n_netinc=1 and
                       fm.n_code=1 and fm.missing_date=0 and fm.missing_assets=0 and
                       fm.missing_netinc=0 and fm.missing_code=0 and fm.fee_matchfy_date=a.fye
              then fm.fee_matchfy_netinc else . end as fee_netinc_exact,
         case when fm.n_fye=1 and fm.n_date=1 and fm.n_assets=1 and fm.n_netinc=1 and
                       fm.n_code=1 and fm.missing_date=0 and fm.missing_assets=0 and
                       fm.missing_netinc=0 and fm.missing_code=0 and fm.fee_matchfy_date=a.fye
              then fm.fee_matchfy_code else '' end as fee_code_exact length=12,
         coalesce(x.unknown_fin48,0) as unknown_fin48,
         coalesce(x.unknown_broad_date,0) as unknown_broad_date,
         coalesce(x.unknown_financial_date,0) as unknown_financial_date,
         coalesce(x.unknown_original_link,0) as unknown_original_link,
         coalesce(x.unknown_financial,0) as unknown_financial,
         coalesce(x.rest_notices,0) as rest_notices
  from out.sample1 a
  left join out.client_fee f on a.ciknum=f.ciknum and a.audnum=f.audnum and a.fy=f.fy
  left join out.fee_matchfy fm on a.ciknum=fm.ciknum and a.audnum=fm.audnum and a.fy=fm.fy
  left join out.office_revenue r on a.big4=r.big4 and a.city=r.city and a.state=r.state and a.fy=r.fy
  left join out.office_revenue_dom rd on a.big4=rd.big4 and a.city=rd.city and a.state=rd.state and a.fy=rd.fy
  left join out.nat_leader n on a.fy=n.fy and a.sic2=n.sic2 and
       cats('B',put(a.big4,1.))=n.audgroup
  left join out.city_leader c on a.fy=c.fy and a.sic2=c.sic2 and a.city=c.city and
       a.state=c.state and cats('B',put(a.big4,1.))=c.audgroup
  left join out.change_fy ch on a.ciknum=ch.ciknum and a.fy=ch.fy
  left join out.change_1y ch1 on a.ciknum=ch1.ciknum and a.fy=ch1.fy
  left join out.rest_flags x on a.ciknum=x.ciknum and a.fy=x.fy;
quit;

/* Register an auditor-office-year cluster and separate main and sensitivity outcomes. */
proc sort data=out.sample2; by big4 city state fy company_fkey; run;
data out.reg_full;
  set out.sample2;
  by big4 city state fy;
  retain office_cluster;
  if _n_=1 then office_cluster=0;
  if first.fy then office_cluster+1;
  eligible_us=(missing(us_fic) or us_fic=1);
  eligible_sic=(eligible_us and not missing(sic2));
  eligible_size=(eligible_sic and not missing(size));
  eligible_loss=(eligible_size and not missing(loss));
  eligible_auditor=(eligible_loss and not missing(auditor_fkey));
  eligible_audit=(eligible_auditor and not missing(audit));
  eligible_nonaudit=(eligible_audit and not missing(nonaudit));
  eligible_nonaudit1p=(eligible_audit and not missing(nonaudit1p));
  eligible_office=(eligible_nonaudit and not missing(office));
  eligible_population=(eligible_office and not missing(ln_population));
  eligible_sec_far=(eligible_population and not missing(sec_reg_far));
  eligible_influence=(eligible_sec_far and not missing(influence));
  eligible_leaders=(eligible_influence and not missing(national_leader) and not missing(city_leader));
  eligible_controls=eligible_leaders;
  eligible_sec_region=(eligible_controls and not missing(sec_region));
  eligible_dom_controls=(eligible_auditor and not missing(audit) and not missing(nonaudit) and
     not missing(office_domestic) and not missing(ln_population) and not missing(sec_reg_far) and
     not missing(influence_domestic) and not missing(national_leader) and not missing(city_leader));
  eligible1p_controls=(eligible_auditor and not missing(audit) and not missing(nonaudit1p) and
     not missing(office) and not missing(ln_population) and not missing(sec_reg_far) and
     not missing(influence) and not missing(national_leader) and not missing(city_leader));
  eligible=(eligible_controls and not missing(restatement));
  eligible_reg=(eligible_sec_region and not missing(restatement));
  eligible_dom=(eligible_dom_controls and not missing(restatement));
  eligible1p=(eligible1p_controls and not missing(restatement));
  if restatement=1 then rest_broad=1; else if restatement=0 then rest_broad=0; else rest_broad=.;
  keep company_fkey ciknum n_gvkey n_fic sic2 sic_multi_gvkey
       form_fkey matchfy_date_ttm matchfy_filing_code_ttm
       matchfy_balsh_assets matchfy_incmst_netinc_ttm
       audit_op_key auditor_fkey auditor_name big4 city state
       fye fy sig_date_of_op office office_domestic office_cluster assets size netinc loss
       restatement rest_fin rest_broad rest_broad_list unknown_fin48 unknown_broad_date unknown_financial_date
       unknown_original_link unknown_financial rest_notices
       fee_matchfy_unique fee_date_exact fee_assets_exact fee_netinc_exact fee_code_exact
       audit_fee nonaudit_fee total_fee audit nonaudit nonaudit1p influence office_fee
       influence_domestic office_fee_domestic
       national_leader city_leader auditor_change auditor_change_1y sec_reg_far sec_region
       msa_code pop2000 ln_population sic2 us_fic fee_gigs currency_missing
       eligible_us eligible_sic eligible_size eligible_loss eligible_auditor eligible_audit
       eligible_nonaudit eligible_nonaudit1p eligible_office eligible_population eligible_sec_far
       eligible_influence eligible_leaders eligible_sec_region eligible_controls
       eligible_dom_controls eligible1p_controls eligible eligible_reg eligible_dom eligible1p;
run;

/* Coverage and sample flow, by year; all outputs are aggregate. */
proc sql;
  title 'Census population and component counts';
  select count(*) as metro_rows,min(pop2000) as min_population,max(pop2000) as max_population
  from out.msa_pop;
  select count(*) as county_component_rows,count(distinct county) as unique_counties
  from out.msa_county;
  select count(*) as observed_city_labels,sum(c.msa_ok=1) as uniquely_linked_msa,
         sum(c.msa_ok=0) as ambiguous_or_population_missing
  from out.city_universe u left join out.city_msa c on u.state=c.state and u.citykey=c.citykey;
  title 'City and MSA join diagnostics';
  select count(*) as component_matches,count(distinct cats(state,citykey)) as city_keys
  from out.city_msa0;
  select count(*) as candidate_city_msa_rows,sum(n_msa=1) as one_msa,sum(n_msa>1) as multi_msa
  from out.city_msa_unique;
  select count(*) as city_msa_rows,sum(not missing(pop2000)) as population_matches,
         sum(missing(pop2000)) as population_missing
  from out.city_msa;
  title 'Baseline population flow by fiscal year';
  select fy,count(*) as opinion_rows,count(distinct ciknum) as clients,
         sum(not missing(n_gvkey)) as compustat_linked,
         sum(not missing(sic2)) as sic_history_rows,
         sum(sic_multi_gvkey=1) as multi_gvkey_sic2_agreements,
         sum(not missing(sic2)) as sic2_rows,
         sum(eligible_controls=1) as controls_complete,
         sum(eligible=1) as baseline_eligible,
         sum(eligible1p=1) as log1p_eligible,
         sum(restatement=1) as restatements,
         sum(unknown_fin48=1) as fin48_unknown_years,
         sum(unknown_original_link=1) as unknown_original_link_years,
         sum(unknown_financial=1) as unknown_financial_link_years,
         sum(unknown_broad_date=1) as unknown_broad_date_years,
         sum(missing(restatement)) as unknown_outcome_years,
         sum(missing(sic2)) as missing_sic,sum(missing(office)) as missing_office,
         sum(missing(size)) as missing_size,sum(missing(loss)) as missing_loss,
         sum(missing(ln_population)) as missing_population,
         sum(missing(audit)) as missing_audit,sum(missing(nonaudit)) as missing_nonaudit,
         sum(missing(influence)) as missing_influence,sum(missing(city_leader)) as missing_city_leader,
         sum(missing(sec_region)) as missing_sec_region
  from out.reg_full group by fy order by fy;
  title 'Sequential baseline sample losses and source unknowns';
  select count(*) as broad_rows,
         sum(missing(n_gvkey)) as no_compustat,
         sum(not missing(n_gvkey) and missing(sic2)) as linked_no_historical_sic,
         sum(not missing(sic2)) as historical_sic,
         sum(missing(nonaudit_fee)) as missing_nonaudit_fee,
         sum(nonaudit_fee=0) as zero_nonaudit_fee,
         sum(missing(loss)) as missing_loss_control,
         sum(eligible_us=1) as after_us_fic,
         sum(eligible_sic=1) as after_historical_sic,
         sum(eligible_size=1) as after_size,
         sum(eligible_loss=1) as after_loss,
         sum(eligible_auditor=1) as after_auditor_key,
         sum(eligible_audit=1) as after_positive_audit_fee,
         sum(eligible_nonaudit=1) as after_positive_nonaudit_fee,
         sum(eligible_nonaudit1p=1) as after_nonaudit_log1p,
         sum(eligible_office=1) as after_office,
         sum(eligible_population=1) as after_msa_population,
         sum(eligible_sec_far=1) as after_sec_reg_far,
         sum(eligible_influence=1) as after_influence,
         sum(eligible_leaders=1) as after_leaders,
         sum(eligible_sec_region=1) as after_sec_region,
         sum(eligible_controls=1) as controls_complete,
         sum(eligible=1) as known_outcome_baseline,
         sum(eligible_reg=1) as known_outcome_region,
         sum(eligible_dom=1) as known_outcome_domestic_office,
         sum(eligible1p=1) as known_outcome_log1p,
         sum(eligible_controls=1 and missing(restatement)) as unknown_y_controls,
         sum(eligible_controls=1 and unknown_fin48=1) as fin48_unknown_cc,
         sum(eligible_controls=1 and unknown_original_link=1) as original_link_unknown_cc,
         sum(eligible_controls=1 and unknown_financial=1) as financial_link_unknown_cc,
         sum(eligible_controls=1 and unknown_broad_date=1) as broad_date_unknown_cc
  from out.reg_full;
  title 'Compustat and FEED34 matched fiscal data bridge';
  select count(*) as roster_rows,
         sum(not missing(n_gvkey)) as compustat_linked,
         sum(n_gvkey>1) as multi_gvkey_ciks,
         sum(not missing(matchfy_balsh_assets)) as matched_assets,
         sum(not missing(matchfy_incmst_netinc_ttm)) as matched_net_income,
         sum(missing(matchfy_balsh_assets)) as missing_matched_assets,
         sum(missing(matchfy_incmst_netinc_ttm)) as missing_matched_net_income
  from out.sample1;
  title 'FEED34 form and MatchFY date support';
  select fy,form_fkey,count(*) as opinion_rows,count(distinct ciknum) as clients,
         sum(not missing(matchfy_date_ttm)) as matchfy_date_present,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm=fye) as matchfy_date_equals_fye,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm ne fye) as matchfy_date_differs_fye,
         sum(missing(matchfy_date_ttm)) as matchfy_date_missing
  from out.op_all where big4>0 and fy between 2003 and 2013
  group by fy,form_fkey order by fy,form_fkey;
  select form_fkey,matchfy_filing_code_ttm,count(*) as opinion_rows,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm=fye) as exact_matchfy_date
  from out.op_all where big4>0 and fy between 2003 and 2013
  group by form_fkey,matchfy_filing_code_ttm order by form_fkey,matchfy_filing_code_ttm;
  select fy,form_fkey,count(*) as selected_client_years,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm=fye) as date_equals_fye,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm ne fye) as date_differs_fye,
         sum(missing(matchfy_date_ttm)) as date_missing
  from out.client_fy_final where fy between 2003 and 2013
  group by fy,form_fkey order by fy,form_fkey;
  select count(*) as selected_client_years,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm=fye) as date_equals_fye,
         sum(not missing(matchfy_date_ttm) and matchfy_date_ttm ne fye) as date_differs_fye,
         sum(missing(matchfy_date_ttm)) as date_missing
  from out.client_fy_final where fy between 2003 and 2013;
  select case when missing(matchfy_date_ttm) then 'missing'
              when matchfy_date_ttm=fye then 'equals_fye'
              else 'differs_fye' end as date_status length=12,
         count(*) as client_years,
         sum(not missing(matchfy_balsh_assets)) as assets_present,
         sum(not missing(matchfy_incmst_netinc_ttm)) as netinc_present,
         sum(not missing(matchfy_balsh_assets) and not missing(matchfy_incmst_netinc_ttm)) as both_present,
         min(matchfy_date_ttm-fye) as min_day_difference,
         max(matchfy_date_ttm-fye) as max_day_difference
  from out.client_fy_final where fy between 2003 and 2013
  group by calculated date_status order by calculated date_status;
  title 'Broad and domestic office-year denominator comparison';
  select count(*) as office_years,count(distinct cats(put(big4,1.),'|',city,'|',state,'|',put(fy,4.))) as unique_office_years,
         sum(office) as summed_office_clients,mean(office) as mean_office_clients,
         max(office) as largest_office
  from out.office_size;
  select count(*) as office_years,count(distinct cats(put(big4,1.),'|',city,'|',state,'|',put(fy,4.))) as unique_office_years,
         sum(office_domestic) as summed_office_clients,mean(office_domestic) as mean_office_clients,
         max(office_domestic) as largest_office
  from out.office_size_dom;
  select o.fy,o.big4,max(o.office) as largest_office,max(d.office_domestic) as largest_domestic_office
  from out.office_size o left join out.office_size_dom d
    on o.big4=d.big4 and o.city=d.city and o.state=d.state and o.fy=d.fy
  group by o.fy,o.big4 order by o.fy,o.big4;
  title 'Historical SIC2 mapping support by source';
  select year,sic_multi_gvkey,count(*) as cik_years
  from out.sic_cikyr group by year,sic_multi_gvkey order by year,sic_multi_gvkey;
  select count(*) as mapped_cik_years,
         sum(sic_multi_gvkey=0) as unique_gvkey_years,
         sum(sic_multi_gvkey=1) as multi_gvkey_agreement_years
  from out.sic_cikyr where year between 2003 and 2013;
  title 'FEED03 exact fiscal MatchFY corroboration';
  select count(*) as panel_rows,
         sum(fee_matchfy_unique=1) as exact_unique_rows,
         sum(fee_matchfy_unique=1 and missing(matchfy_balsh_assets) and not missing(fee_assets_exact)) as assets_filled,
         sum(fee_matchfy_unique=1 and missing(matchfy_incmst_netinc_ttm) and not missing(fee_netinc_exact)) as netinc_filled,
         sum(fee_matchfy_unique=1 and not missing(fee_assets_exact) and not missing(assets) and
             fee_assets_exact=assets) as assets_equal,
         sum(fee_matchfy_unique=1 and not missing(fee_netinc_exact) and not missing(netinc) and
             fee_netinc_exact=netinc) as netinc_equal
  from out.reg_full;
  select fee_code_exact,count(*) as rows
  from out.reg_full where fee_matchfy_unique=1 group by fee_code_exact order by fee_code_exact;
  title 'Join-key duplicate counts';
  select count(*) as duplicate_client_fee_keys from
    (select ciknum,audnum,fy from out.client_fee group by ciknum,audnum,fy having count(*)>1) as dup;
  select count(*) as duplicate_matchfy_keys from
    (select ciknum,audnum,fy from out.fee_matchfy group by ciknum,audnum,fy having count(*)>1) as dup;
  select count(*) as duplicate_office_revenue_keys from
    (select big4,city,state,fy from out.office_revenue group by big4,city,state,fy having count(*)>1) as dup;
  select count(*) as duplicate_nat_leader_keys from
    (select fy,sic2,audgroup from out.nat_leader group by fy,sic2,audgroup having count(*)>1) as dup;
  select count(*) as duplicate_city_leader_keys from
    (select fy,sic2,city,state,audgroup from out.city_leader group by fy,sic2,city,state,audgroup having count(*)>1) as dup;
  select count(*) as duplicate_change_fy_keys from
    (select ciknum,fy from out.change_fy group by ciknum,fy having count(*)>1) as dup;
  select count(*) as duplicate_change_1y_keys from
    (select ciknum,fy from out.change_1y group by ciknum,fy having count(*)>1) as dup;
  select count(*) as duplicate_rest_flags_keys from
    (select ciknum,fy from out.rest_flags group by ciknum,fy having count(*)>1) as dup;
  select count(*) as duplicate_sample2_keys from
    (select ciknum,fy from out.sample2 group by ciknum,fy having count(*)>1) as dup;
  title 'Restatement periods by type and date support';
  select restatement_type,count(*) as notices,
         sum(valid_period=1) as ordered_periods,
         sum(valid_period=0) as date_unknown
  from out.rest0 group by restatement_type order by restatement_type;
  title 'Restatement file and event date cutoff diagnostics';
  select restatement_type,count(*) as notices,
         sum(missing(file_date)) as file_date_missing,
         sum(not missing(file_date) and file_date>&cutoff) as file_after_cutoff,
         sum(not missing(file_date) and file_date<=&cutoff) as file_on_or_before_cutoff,
         sum(missing(event_date)) as event_date_missing,
         sum(not missing(event_date) and event_date>&cutoff) as event_after_cutoff,
         sum(not missing(event_date) and event_date<=&cutoff) as event_on_or_before_cutoff,
         sum(not missing(event_date) and event_date>&cutoff and
             not missing(file_date) and file_date<=&cutoff) as event_after_but_file_before
  from aa.feed39_financial_restatements
  group by restatement_type order by restatement_type;
  title 'Matched restatement company-years by type';
  select r.restatement_type,count(distinct e.restatement_notification_key) as notices,
         count(distinct cats(put(e.ciknum,best32.),'|',put(e.fy,4.))) as affected_company_years
  from out.rest_event_fy e inner join out.rest0 r
    on e.restatement_notification_key=r.restatement_notification_key
  where e.event_match=1 group by r.restatement_type order by r.restatement_type;
  title 'Restatement original-auditor match exceptions';
  select count(*) as unresolved_company_years,
         sum(unknown_financial=1) as financial_only_unresolved
  from out.unmatched_by_fy;
  title 'Restatement unknown and positive precedence';
  select sum(restatement=1 and unknown_broad_date=1) as positive_with_unknown_notice,
         sum(missing(restatement) and unknown_broad_date=1) as unknown_broad_outcomes,
         sum(restatement=0 and unknown_broad_date=1) as unknown_marked_zero,
         sum(restatement=0 and unknown_broad_date=0) as known_zero_no_unknown_notice
  from out.reg_full;
  title 'Fee currency-code coverage by year';
  select fy,currency_code_fkey,count(*) as fee_rows,
         sum(missing(total_fees)) as missing_total
  from out.fee0 group by fy,currency_code_fkey order by fy,currency_code_fkey;
  title 'Fee and opinion link counts';
  select 'exact' as link_type,count(*) as n from out.fee_exact
  union all select 'paper_fy_unique_city',count(*) from out.fee_fallback;
  title 'Dated FEED08 opinion spell coverage';
  select fy,count(*) as opinion_rows,
         sum(spell_matches=0) as no_spell,
         sum(spell_matches=1) as one_spell,
         sum(spell_matches>1) as overlapping_spells
  from out.op_spell group by fy order by fy;
  title 'Join and observation-key counts';
  select 'client_fy' as stage length=16,count(*) as rows,
         count(distinct cats(put(ciknum,best32.),'|',put(fy,4.))) as unique_keys from out.client_fy
  union all select 'client_fy_final',count(*),
         count(distinct cats(put(ciknum,best32.),'|',put(fy,4.))) from out.client_fy_final
  union all select 'sample1',count(*),
         count(distinct cats(put(ciknum,best32.),'|',put(fy,4.))) from out.sample1
  union all select 'sample2',count(*),
         count(distinct cats(put(ciknum,best32.),'|',put(fy,4.))) from out.sample2
  union all select 'reg_full',count(*),
         count(distinct cats(put(ciknum,best32.),'|',put(fy,4.))) from out.reg_full;
quit;
title;

proc means data=out.office_size n mean median p25 p75 max;
  var office;
  title 'Broad office-year client counts before complete-case screens';
run;
title;
proc means data=out.office_size_dom n mean median p25 p75 max;
  var office_domestic;
  title 'Domestic-only office-year client counts before complete-case screens';
run;
title;

proc summary data=out.reg_full nway;
  class fy;
  var office office_domestic size loss auditor_change audit nonaudit influence influence_domestic national_leader city_leader
      ln_population sec_reg_far restatement rest_fin;
  output out=out.diag_year(drop=_type_ _freq_) n= mean= / autoname;
run;

data out.full_sample;
  set out.reg_full;
  if not missing(restatement);
run;
