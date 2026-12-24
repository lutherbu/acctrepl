options errorabend nodate nonumber linesize=180 pagesize=70;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
%let lmroot=%sysget(ACCTREPL_LM10X);
%let zipfile=%sysget(ACCTREPL_INPUT_18);
%let zipdir=%substr(&zipfile,1,%eval(%length(&zipfile)-16));
libname cr "&sasroot/crsp/a_stock" access=readonly;
libname cm "&sasroot/crsp/a_ccm" access=readonly;
libname sec "&sasroot/sec" access=readonly;
libname seccom "&sasroot/sec/common" access=readonly;
libname sh "&zipdir" access=readonly;
libname out "data";

/* The original monthly row is a CRSP PERMNO-month.  Retain the December 2001
   lookback and use a calendar-month key for all t-1 measures. */
data msf;
  set cr.msf(keep=permno permco date vol shrout prc ret bid ask
      where=(date>='01dec2001'd and date<='31dec2011'd));
  monthid=12*year(date)+month(date);
  good=(vol>=0 and shrout>0 and not missing(prc) and abs(prc)>0 and
        not missing(ret) and bid>0 and ask>=bid);
run;

proc sql;
  title 'CRSP monthly source coverage and key check';
  select year(date) as year,count(*) as rows,count(distinct date) as months,
         count(distinct permno) as securities
  from msf group by calculated year order by calculated year;
  create table keydup as
  select permno,monthid,count(*) as n
  from msf group by permno,monthid having calculated n>1;
  select count(*) as duplicate_permno_month_keys from keydup;
quit;

/* Dated LC/LU primary links.  A link-end special missing value, including .E,
   is an open end; ambiguous security-month to GVKEY links are omitted. */
data ccm;
  set cm.ccmxpf_linktable(keep=gvkey lpermno lpermco linkprim linktype
                           usedflag linkdt linkenddt);
  where linktype in ('LC','LU') and linkprim in ('P','C');
run;

proc sql;
  create table link0 as
  select distinct a.permno,a.permco,a.date,a.monthid,b.gvkey
  from msf a inner join ccm b
    on a.permno=b.lpermno
   and (missing(b.linkdt) or b.linkdt<=a.date)
   and (missing(b.linkenddt) or b.linkenddt>=a.date)
  where a.monthid>=12*2002+1 and a.monthid<=12*2011+12;
  create table linked as
  select permno,permco,date,monthid,min(gvkey) as gvkey length=6,
         count(distinct gvkey) as ngvkey
  from link0 group by permno,permco,date,monthid
  having calculated ngvkey=1;
  title 'Date-valid CCM linkage';
  select count(*) as linked_security_months,
         count(distinct gvkey) as linked_gvkeys,
         count(distinct permno) as linked_securities
  from linked;
  select count(*) as ambiguous_link_keys from
    (select permno,permco,date,monthid from link0
     group by permno,permco,date,monthid having count(distinct gvkey)>1);
quit;

/* Candidate accession rows are restricted to linked issuers and the original
   window plus one filing year of HQ lookback.  FDATE is the physical filing
   date field in WRDSSEC.EXHIBITS. */
proc sql;
  create table gvkeys as
  select distinct a.gvkey
  from linked a inner join msf m on a.permno=m.permno and a.date=m.date
  where m.good=1;
  create table ciks as
  select distinct w.cik
  from seccom.wciklink_gvkey w inner join gvkeys g on w.gvkey=g.gvkey
  where (missing(w.link_start_date) or w.link_start_date<='31dec2011'd)
    and (missing(w.link_end_date) or w.link_end_date>='01dec2001'd);
  create table ex0 as
  select distinct e.cik,e.accession,e.form,e.fdate
  from sec.exhibits e inner join ciks c on e.cik=c.cik
  where e.fdate>='01jan2001'd and e.fdate<='31dec2011'd
    and e.form in ('10-K','10-K405');
  create table exgv0 as
  select distinct e.cik,e.accession,e.form,e.fdate,w.gvkey
  from ex0 e inner join seccom.wciklink_gvkey w on e.cik=w.cik
  inner join gvkeys g on w.gvkey=g.gvkey
  where (missing(w.link_start_date) or w.link_start_date<=e.fdate)
    and (missing(w.link_end_date) or w.link_end_date>=e.fdate);
  create table exgv as
  select cik,accession,form,fdate,min(gvkey) as gvkey length=6,
         count(distinct gvkey) as ngvkey
  from exgv0 group by cik,accession,form,fdate
  having calculated ngvkey=1;
  title 'Restricted SEC index candidates using physical FDATE';
  select count(*) as candidate_accessions,count(distinct cik) as candidate_ciks
  from exgv;
  select count(*) as ambiguous_cik_gvkey_accessions from
    (select cik,accession,form,fdate from exgv0
     group by cik,accession,form,fdate having count(distinct gvkey)>1);
quit;

/* Build only exact names from the restricted index; no directory enumeration.
   Stop at SEC-HEADER and validate its accession, CIK, and form. */
data filing_paths;
  set exgv;
  length path $1024 yr $4 qtr $4 cikname $12 filepart $256;
  path_ciknum=input(compress(strip(vvaluex('CIK')),,'kd'),?? best32.);
  if not missing(fdate) and not missing(path_ciknum) and
     not missing(form) and not missing(accession) then do;
    yr=strip(put(year(fdate),4.));
    qtr=cats('QTR',put(ceil(month(fdate)/3),1.));
    cikname=strip(put(path_ciknum,best32.));
    filepart=cats(put(fdate,yymmddn8.),'_',strip(form),
                  '_edgar_data_',strip(cikname),'_',strip(accession),'.txt');
    path=catx('/',strip("&lmroot"),strip(yr),strip(qtr),strip(filepart));
  end;
  else call missing(path);
run;

filename lmf "%sysget(ACCTREPL_INPUT_5)";
data filing_headers;
  set filing_paths;
  length line $32767 up $32767 val $80 hacc $24 hform $12 hci $20
         hstate $2 hzip $5;
  call missing(hacc,hform,hci,hstate,hzip);
  file_found=fileexist(path);
  inbusiness=0;
  business_count=0;
  state_count=0;
  zip_count=0;
  if file_found then do;
    infile lmf filevar=path end=eof lrecl=32767 truncover;
    eof=0;
    do until(eof);
      input line $char32767.;
      line=translate(line,'  ','090D'x);
      up=upcase(strip(line));
      if index(up,'ACCESSION NUMBER:')=1 then
        hacc=strip(substr(strip(line),index(strip(line),':')+1));
      else if index(up,'CONFORMED SUBMISSION TYPE:')=1 then
        hform=strip(substr(strip(line),index(strip(line),':')+1));
      else if index(up,'CENTRAL INDEX KEY:')=1 then
        hci=strip(substr(strip(line),index(strip(line),':')+1));
      if index(up,'BUSINESS ADDRESS:')=1 then do;
        inbusiness=1;
        business_count+1;
      end;
      else if index(up,'MAIL ADDRESS:')=1 then inbusiness=0;
      else if index(up,'</HEADER>')>0 or index(up,'</SEC-HEADER')>0 then leave;
      if inbusiness and index(up,'STATE:')=1 then do;
        hstate=upcase(strip(substr(strip(line),index(strip(line),':')+1)));
        state_count+1;
      end;
      if inbusiness and index(up,'ZIP:')=1 then do;
        val=strip(substr(strip(line),index(strip(line),':')+1));
        if prxmatch('/^[0-9]{5}(-[0-9]{4})?$/',strip(val)) then
          hzip=substr(strip(val),1,5);
        zip_count+1;
      end;
    end;
  end;
  acc_match=(strip(hacc)=strip(accession));
  header_ciknum=input(compress(strip(hci),,'kd'),?? best32.);
  cik_match=(not missing(header_ciknum) and not missing(path_ciknum) and
             header_ciknum=path_ciknum);
  form_match=(upcase(strip(hform))=upcase(strip(form)));
  header_match=(file_found and acc_match and cik_match and form_match);
  hzip_num=input(strip(hzip),?? 5.);
  domestic_addr=(business_count=1 and state_count=1 and zip_count=1 and
    hstate in ('AL','AK','AZ','AR','CA','CO','CT','DE','DC','FL','GA','HI','ID',
      'IL','IN','IA','KS','KY','LA','ME','MD','MA','MI','MN','MS','MO','MT','NE',
      'NV','NH','NJ','NM','NY','NC','ND','OH','OK','OR','PA','RI','SC','SD','TN',
      'TX','UT','VT','VA','WA','WV','WI','WY') and
    lengthn(hzip)=5 and not missing(hzip_num));
  domestic=(header_match and domestic_addr);
  keep gvkey fdate file_found acc_match cik_match form_match header_match
       domestic_addr domestic hstate hzip hzip_num;
run;
filename lmf clear;

proc sql;
  title 'Exact local SEC header availability';
  select year(fdate) as filing_year,count(*) as indexed_accessions,
         sum(file_found) as exact_files_found,sum(acc_match) as accession_matches,
         sum(cik_match) as cik_matches,sum(form_match) as form_matches,
         sum(header_match) as exact_header_matches,
         sum(domestic_addr) as domestic_addresses,
         sum(domestic) as domestic_state_zip_headers
  from filing_headers group by calculated filing_year order by calculated filing_year;
  create table hq0 as
  select gvkey,fdate,count(distinct cats(hstate,'|',hzip)) as naddr,
         case when calculated naddr=1 then max(hstate) else '' end as hstate length=2,
         case when calculated naddr=1 then max(hzip) else '' end as hzip length=5,
         case when calculated naddr=1 then max(hzip_num) else . end as hzip_num
  from filing_headers where domestic=1 group by gvkey,fdate;
  create table hq0dup as
  select gvkey,fdate,count(*) as n from hq0
  group by gvkey,fdate having calculated n>1;
  title 'Dated headquarters filing-key checks';
  select count(*) as hq0_gvkey_fdate_rows,sum(naddr>1) as conflicting_address_dates
  from hq0;
  select count(*) as duplicate_hq0_keys from hq0dup;
  create table hq_dates as
  select a.permno,a.permco,a.date,a.monthid,a.gvkey,
         m.vol,m.shrout,m.prc,m.ret,m.bid,m.ask,
         max(b.fdate) as hdate format=date9.
  from linked a inner join msf m
    on a.permno=m.permno and a.date=m.date
  left join hq0 b on a.gvkey=b.gvkey and b.fdate<=a.date
  group by a.permno,a.permco,a.date,a.monthid,a.gvkey,
           m.vol,m.shrout,m.prc,m.ret,m.bid,m.ask;
  create table hqdatesdup as
  select permno,monthid,count(*) as n from hq_dates
  group by permno,monthid having calculated n>1;
  create table hq_join as
  select a.*,b.naddr,b.hstate,b.hzip,b.hzip_num
  from hq_dates a left join hq0 b on a.gvkey=b.gvkey and a.hdate=b.fdate;
  create table hqjoindup as
  select permno,monthid,count(*) as n from hq_join
  group by permno,monthid having calculated n>1;
  title 'As-of headquarters monthly-key checks';
  select count(*) as hq_dates_rows,
         sum(case when not missing(hdate) and hdate>date then 1 else 0 end) as future_hq_dates
  from hq_dates;
  select count(*) as hq_dates_duplicate_month_keys from hqdatesdup;
  select count(*) as hq_join_rows from hq_join;
  select count(*) as hq_join_duplicate_month_keys from hqjoindup;
quit;

/* County mapping from the exact assigned ZIP/state source. */
proc sql;
  create table zip0 as
  select zip,statecode,count(*) as nzip,
         min(county) as county,min(msa) as msa,min(timezone) as timezone,
         min(gmtoffset) as gmtoffset,min(dst) as dst
  from sh.zipcode group by zip,statecode;
  title 'ZIP/state key validation';
  select count(*) as zip_state_keys,sum(nzip>1) as repeated_zip_state_keys,
         sum(not missing(timezone) and not missing(gmtoffset)) as timezone_keys,
         sum(msa>0) as positive_msa_keys
  from zip0;
quit;

/* Explicit state-to-FIPS map; ZIP is matched by both state and numeric ZIP. */
proc sql;
  create table hq_geo as
  select a.*,z.county,z.msa,z.timezone,z.gmtoffset,z.dst
  from hq_join a left join zip0 z
    on a.hzip_num=z.zip and a.hstate=z.statecode;
quit;

data hq_geo;
  set hq_geo;
  length statefp $2 county3 $3 county_fips $5;
  select (hstate);
    when ('AL') statefp='01'; when ('AK') statefp='02'; when ('AZ') statefp='04';
    when ('AR') statefp='05'; when ('CA') statefp='06'; when ('CO') statefp='08';
    when ('CT') statefp='09'; when ('DE') statefp='10'; when ('DC') statefp='11';
    when ('FL') statefp='12'; when ('GA') statefp='13'; when ('HI') statefp='15';
    when ('ID') statefp='16'; when ('IL') statefp='17'; when ('IN') statefp='18';
    when ('IA') statefp='19'; when ('KS') statefp='20'; when ('KY') statefp='21';
    when ('LA') statefp='22'; when ('ME') statefp='23'; when ('MD') statefp='24';
    when ('MA') statefp='25'; when ('MI') statefp='26'; when ('MN') statefp='27';
    when ('MS') statefp='28'; when ('MO') statefp='29'; when ('MT') statefp='30';
    when ('NE') statefp='31'; when ('NV') statefp='32'; when ('NH') statefp='33';
    when ('NJ') statefp='34'; when ('NM') statefp='35'; when ('NY') statefp='36';
    when ('NC') statefp='37'; when ('ND') statefp='38'; when ('OH') statefp='39';
    when ('OK') statefp='40'; when ('OR') statefp='41'; when ('PA') statefp='42';
    when ('RI') statefp='44'; when ('SC') statefp='45'; when ('SD') statefp='46';
    when ('TN') statefp='47'; when ('TX') statefp='48'; when ('UT') statefp='49';
    when ('VT') statefp='50'; when ('VA') statefp='51'; when ('WA') statefp='53';
    when ('WV') statefp='54'; when ('WI') statefp='55'; when ('WY') statefp='56';
    otherwise statefp='';
  end;
  if county>0 then county3=put(county,z3.);
  else county3='';
  if statefp ne '' and county3 ne '' then county_fips=cats(statefp,county3);
  hq_ok=(not missing(hdate) and naddr=1 and lengthn(hstate)=2 and lengthn(hzip)=5);
  if hq_ok then hq_age_months=12*(year(date)-year(hdate))+month(date)-month(hdate);
  else hq_age_months=.;
  msa_ok=(msa>0);
  timezone_ok=(not missing(gmtoffset));
  if timezone_ok then do;
    hours_behind=-5-gmtoffset;
    if hours_behind>=0 then tzlog=log(1+hours_behind);
    else tzlog=.;
  end;
run;

/* Paper-coded Table 1.  Primary starts DD Law in the first effective month;
   the two history tables preserve most-recent and durable exceptions. */
filename lawfile "%sysget(ACCTREPL_INPUT_19)";
proc import datafile=lawfile out=lawraw dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;

data lawrows;
  set lawraw;
  length lawstate $2;
  lawstate=upcase(strip(state));
  /* PROC IMPORT has already parsed the CSV YYYY-MM-DD field as a SAS date. */
  lawdate=printed_date;
  monthid=12*year(lawdate)+month(lawdate);
  hf=(handsfree=1);
  pc=(parked=1);
  texting=(texting=1);
  talking=(talking=1);
  if not missing(lawdate) and lawstate ne '';
run;

proc sql;
  create table lawmonthrows as
  select lawstate,monthid,min(lawdate) as lawdate format=date9.,
         count(distinct hf) as nhf,count(distinct pc) as npc,
         case when calculated nhf=1 then max(hf) else . end as hf,
         case when calculated npc=1 then max(pc) else . end as pc
  from lawrows group by lawstate,monthid;
  title 'Paper-coded law input checks';
  select count(*) as paper_law_rows,count(distinct lawstate) as law_states,
         count(distinct lawdate) as distinct_law_dates
  from lawrows;
  select count(*) as conflicting_exception_months from lawmonthrows
  where nhf>1 or npc>1;
  create table lawstates as select distinct lawstate from lawmonthrows;
quit;

data months;
  do monthid=12*2002+1 to 12*2011+12;
    output;
  end;
run;

proc sql;
  create table lawgrid as select s.lawstate,m.monthid from lawstates s,months m;
  create table lawhist0 as
  select g.lawstate,g.monthid,min(e.monthid) as firstmonth,
         max(e.monthid) as latestmonth,
         max(case when e.hf=1 then 1 else 0 end) as hf_durable,
         max(case when e.pc=1 then 1 else 0 end) as pc_durable
  from lawgrid g left join lawmonthrows e
    on g.lawstate=e.lawstate and e.monthid<=g.monthid
  group by g.lawstate,g.monthid;
  create table lawhist as
  select a.*,
         case when missing(a.latestmonth) then 0 else b.hf end as hf_latest,
         case when missing(a.latestmonth) then 0 else b.pc end as pc_latest,
         case when not missing(a.firstmonth) then 1 else 0 end as dd,
         case when not missing(a.firstmonth) and a.monthid>a.firstmonth then 1 else 0 end as dd_full,
         coalesce(a.hf_durable,0) as hf_durable0,
         coalesce(a.pc_durable,0) as pc_durable0
  from lawhist0 a left join lawmonthrows b
    on a.lawstate=b.lawstate and a.latestmonth=b.monthid;

  create table lawrows_nonc as
  select * from lawrows
  where not (lawstate='NC' and lawdate='01oct2009'd);
  create table lawmonth_nonc as
  select lawstate,monthid,min(lawdate) as lawdate format=date9.,
         count(distinct hf) as nhf,count(distinct pc) as npc,
         case when calculated nhf=1 then max(hf) else . end as hf,
         case when calculated npc=1 then max(pc) else . end as pc
  from lawrows_nonc group by lawstate,monthid;
  create table lawhist0_nonc as
  select g.lawstate,g.monthid,min(e.monthid) as firstmonth,
         max(e.monthid) as latestmonth
  from lawgrid g left join lawmonth_nonc e
    on g.lawstate=e.lawstate and e.monthid<=g.monthid
  group by g.lawstate,g.monthid;
  create table lawhist_nonc as
  select a.lawstate,a.monthid,
         case when not missing(a.firstmonth) then 1 else 0 end as dd_nonc,
         case when missing(a.latestmonth) then 0 else b.hf end as hf_nonc,
         case when missing(a.latestmonth) then 0 else b.pc end as pc_nonc
  from lawhist0_nonc a left join lawmonth_nonc b
    on a.lawstate=b.lawstate and a.latestmonth=b.monthid;
quit;

/* Exact 2000-geography county assignment from all assigned PUMEQ state files. */
%macro readpuma(n);
  filename eqf "%sysget(ACCTREPL_INPUT_&n)";
  data eq&n;
    length line $1024 sl $3 statefp $2 puma $5 county3 $3 county_fips $5;
    infile eqf lrecl=1024 truncover;
    input line $char1024.;
    sl=scan(strip(line),1,' ');
    if sl='781' then do;
      statefp=scan(strip(line),2,' ');
      puma=scan(strip(line),4,' ');
      county3=scan(strip(line),5,' ');
      if lengthn(statefp)=2 and lengthn(puma)=5 and lengthn(county3)=3 then do;
        county_fips=cats(statefp,county3);
        output;
      end;
    end;
    keep statefp puma county_fips;
  run;
  filename eqf clear;
%mend;

%macro readallpuma;
  %do n=22 %to 72;
    %readpuma(&n);
  %end;
%mend;
%readallpuma;

data puma_raw;
  set eq22-eq72;
run;

proc sql;
  create table puma_count as
  select statefp,puma,count(distinct county_fips) as county_count
  from puma_raw group by statefp,puma;
  create table puma_one as
  select r.statefp,r.puma,min(r.county_fips) as county_fips length=5
  from puma_raw r inner join puma_count p
    on r.statefp=p.statefp and r.puma=p.puma
  where p.county_count=1
  group by r.statefp,r.puma;
  create table county_max as
  select r.county_fips,max(p.county_count) as max_puma_county_count
  from puma_raw r inner join puma_count p
    on r.statefp=p.statefp and r.puma=p.puma
  group by r.county_fips;
  create table exact_county as
  select county_fips from county_max where max_puma_county_count=1;
  create table exact_puma as
  select a.statefp,a.puma,a.county_fips
  from puma_one a inner join exact_county b on a.county_fips=b.county_fips;
  title '2000 PUMA exact county crosswalk';
  select count(*) as summary_level_781_rows,
         count(distinct cats(statefp,'|',puma)) as distinct_state_pumas
  from puma_raw;
  select count(*) as distinct_pumas,
         sum(county_count=1) as wholly_contained_pumas,
         sum(county_count>1) as multi_county_pumas
  from puma_count;
  select count(*) as county_equivalents
  from county_max;
  select count(*) as exact_counties
  from exact_county;
  select count(*) as pumas_in_exact_counties,count(distinct county_fips) as counties_in_exact_pumas
  from exact_puma;
quit;

/* Stream only needed ACS person fields from the assigned national ZIP member. */
filename pfile zip "%sysget(ACCTREPL_INPUT_20)" member='ss05pus.csv';
data pums_person;
  length p1-p238 $20 statefp $2 puma $5;
  infile pfile dsd firstobs=2 dlm=',' truncover lrecl=32767;
  input p1-p238 :$20.;
  statefp=strip(p5);
  puma=strip(p4);
  pwgtp=input(p7,?? best32.);
  agep=input(p8,?? best32.);
  jwmnp=input(p23,?? best32.);
  jwrip=strip(p24);
  jwtr=strip(p25);
  allocation=(p128='1' or p129='1' or p130='1');
  if jwrip='01' and jwtr='01' and agep>=16 and 1<=jwmnp<=200 and pwgtp>0;
  keep statefp puma pwgtp agep jwmnp allocation;
run;
filename pfile clear;

proc sql;
  create table pums_county as
  select e.county_fips,count(*) as person_rows,sum(p.pwgtp) as denominator_weight,
         sum(case when p.jwmnp>30 then p.pwgtp else 0 end) as numerator_gt30,
         sum(case when not p.allocation then p.pwgtp else 0 end) as unalloc_den,
         sum(case when p.jwmnp>30 and not p.allocation then p.pwgtp else 0 end) as unalloc_gt30
  from pums_person p inner join exact_puma e
    on p.statefp=e.statefp and p.puma=e.puma
  group by e.county_fips;
  title 'ACS exact-county commute aggregate';
  select count(*) as counties_with_person_support,
         sum(denominator_weight>0) as positive_denominator_counties,
         sum(person_rows) as eligible_person_rows,
         sum(denominator_weight) as total_denominator_weight,
         sum(numerator_gt30) as total_strict_gt30_weight
  from pums_county;
quit;

data commute;
  set pums_county;
  if denominator_weight>0 then commute_ratio=numerator_gt30/denominator_weight;
  else commute_ratio=.;
  if unalloc_den>0 then commute_unalloc=unalloc_gt30/unalloc_den;
  else commute_unalloc=.;
run;

/* Join dated HQ, law histories and county ratio to the monthly CRSP panel. */
proc sql;
  create table geo_law as
  select a.*,coalesce(l.dd,0) as dd_law,coalesce(l.dd_full,0) as dd_full,
         case when coalesce(l.dd,0)=0 then 0 else l.hf_latest end as hf_latest,
         case when coalesce(l.dd,0)=0 then 0 else l.pc_latest end as pc_latest,
         case when coalesce(l.dd,0)=0 then 0 else coalesce(l.hf_durable0,0) end as hf_durable,
         case when coalesce(l.dd,0)=0 then 0 else coalesce(l.pc_durable0,0) end as pc_durable,
         coalesce(n.dd_nonc,0) as dd_nonc,
         case when coalesce(n.dd_nonc,0)=0 then 0 else n.hf_nonc end as hf_nonc,
         case when coalesce(n.dd_nonc,0)=0 then 0 else n.pc_nonc end as pc_nonc,
         c.commute_ratio,c.commute_unalloc,c.denominator_weight,
         c.unalloc_den
  from hq_geo a
  left join lawhist l on a.hstate=l.lawstate and a.monthid=l.monthid
  left join lawhist_nonc n on a.hstate=n.lawstate and a.monthid=n.monthid
  left join commute c on a.county_fips=c.county_fips;
quit;

proc sql;
  create table lagged as
  select a.*,b.date as lagdate format=date9.,b.monthid as lagmonth,
         b.vol as lagvol,b.shrout as lagshrout,b.prc as lagprc,
         b.bid as lagbid,b.ask as lagask
  from geo_law a left join msf b
    on a.permno=b.permno and b.monthid=a.monthid-1;
quit;

data analysis0;
  set lagged;
  valid_current=(vol>=0 and shrout>0 and not missing(prc) and abs(prc)>0 and not missing(ret));
  valid_lag=(not missing(lagdate) and lagmonth=monthid-1 and lagvol>=0 and
             lagshrout>0 and not missing(lagprc) and abs(lagprc)>0 and
             lagbid>0 and lagask>=lagbid);
  if valid_current then do;
    turnover=0.1*vol/shrout;
    lnprice=log(abs(prc));
    lnshares=log(shrout);
    absret=abs(ret);
    signedret=ret;
  end;
  if valid_lag then do;
    lagturn=0.1*lagvol/lagshrout;
    lagmcap=log(abs(lagprc)*lagshrout);
    lagspread=(lagask-lagbid)/((lagask+lagbid)/2);
  end;
  m1_ok=(hq_ok and msa>0 and valid_current and valid_lag and not missing(dd_law) and
         not missing(turnover) and not missing(lagturn) and not missing(lagmcap) and
         not missing(lagspread) and not missing(signedret) and not missing(absret) and
         not missing(lnprice) and not missing(lnshares));
  m6_ok=(m1_ok and timezone_ok and not missing(tzlog) and not missing(commute_ratio) and
         not missing(hf_latest) and not missing(pc_latest));
  if m1_ok then do;
    dd_hf=dd_law*hf_latest;
    dd_pc=dd_law*pc_latest;
    dd_hf_dur=dd_law*hf_durable;
    dd_pc_dur=dd_law*pc_durable;
    dd_hf_nonc=dd_nonc*hf_nonc;
    dd_pc_nonc=dd_nonc*pc_nonc;
    dd_hf_full=dd_full*hf_latest;
    dd_pc_full=dd_full*pc_latest;
    dd_commute=dd_law*commute_ratio;
    dd_tz=dd_law*tzlog;
    dd_commute_full=dd_full*commute_ratio;
    dd_tz_full=dd_full*tzlog;
    dd_commute_nonc=dd_nonc*commute_ratio;
    dd_tz_nonc=dd_nonc*tzlog;
  end;
run;

proc sql;
  title 'Dated headquarters, lag, MSA and analysis support';
  select year(date) as year,count(*) as linked_rows,
         sum(hq_ok) as dated_hq_rows,sum(msa>0) as positive_msa_rows,
         sum(m1_ok) as model1_eligible,sum(m6_ok) as model6_eligible,
         count(distinct case when m1_ok then msa else . end) as m1_clusters,
         count(distinct case when m6_ok then msa else . end) as m6_clusters,
         count(distinct case when m1_ok then date else . end) as m1_months,
         count(distinct case when m6_ok then date else . end) as m6_months
  from analysis0 group by calculated year order by calculated year;
  select count(*) as linked_rows,sum(m1_ok) as model1_rows,
         sum(m6_ok) as model6_rows,
         count(distinct case when m1_ok then msa else . end) as m1_clusters,
         count(distinct case when m6_ok then msa else . end) as m6_clusters,
         count(distinct case when not missing(commute_ratio) then county_fips else '' end) as commute_counties,
         count(distinct case when m6_ok then county_fips else '' end) as m6_counties
  from analysis0;
  create table finaldup as
  select permno,monthid,count(*) as n from analysis0
  group by permno,monthid having calculated n>1;
  select count(*) as duplicate_final_keys from finaldup;
quit;

/* Percentile thresholds are sample-specific.  Model 1's shared-support
   comparison uses Model 6 thresholds, while its main estimate uses its own. */
proc univariate data=analysis0 noprint;
  where m1_ok=1;
  var turnover lagmcap lagspread lagturn signedret absret lnprice lnshares;
  output out=cut1 pctlpts=1 99 pctlpre=t1_ mc1_ sp1_ lt1_ sr1_ ar1_ lp1_ ls1_
         pctlname=p1 p99;
run;
proc univariate data=analysis0 noprint;
  where m6_ok=1;
  var turnover lagmcap lagspread lagturn signedret absret lnprice lnshares commute_ratio tzlog;
  output out=cut6 pctlpts=1 99 pctlpre=t6_ mc6_ sp6_ lt6_ sr6_ ar6_ lp6_ ls6_ com6_ tz6_
         pctlname=p1 p99;
run;

data out.monthly_turnover;
  if _n_=1 then do;
    set cut1;
    set cut6;
  end;
  set analysis0;
  if m1_ok then do;
    turn_m1=min(max(turnover,t1_p1),t1_p99);
    mcap_m1=min(max(lagmcap,mc1_p1),mc1_p99);
    spread_m1=min(max(lagspread,sp1_p1),sp1_p99);
    lagturn_m1=min(max(lagturn,lt1_p1),lt1_p99);
    signedret_m1=min(max(signedret,sr1_p1),sr1_p99);
    absret_m1=min(max(absret,ar1_p1),ar1_p99);
    lnprice_m1=min(max(lnprice,lp1_p1),lp1_p99);
    lnshares_m1=min(max(lnshares,ls1_p1),ls1_p99);
  end;
  if m6_ok then do;
    turn_m6=min(max(turnover,t6_p1),t6_p99);
    mcap_m6=min(max(lagmcap,mc6_p1),mc6_p99);
    spread_m6=min(max(lagspread,sp6_p1),sp6_p99);
    lagturn_m6=min(max(lagturn,lt6_p1),lt6_p99);
    signedret_m6=min(max(signedret,sr6_p1),sr6_p99);
    absret_m6=min(max(absret,ar6_p1),ar6_p99);
    lnprice_m6=min(max(lnprice,lp6_p1),lp6_p99);
    lnshares_m6=min(max(lnshares,ls6_p1),ls6_p99);
    commute_m6=min(max(commute_ratio,com6_p1),com6_p99);
    tz_m6=min(max(tzlog,tz6_p1),tz6_p99);
    dd_commute=dd_law*commute_m6;
    dd_tz=dd_law*tz_m6;
    dd_commute_full=dd_full*commute_m6;
    dd_tz_full=dd_full*tz_m6;
    dd_commute_nonc=dd_nonc*commute_m6;
    dd_tz_nonc=dd_nonc*tz_m6;
  end;
  label turnover='Monthly Turnover' lagturn_m1='Lag Turnover'
    mcap_m1='Lag Log(Mkt Cap)' spread_m1='Lag Bid-Ask Spread'
    signedret_m1='Signed Return' absret_m1='Absolute Return'
    lnprice_m1='Log(Share Price)' lnshares_m1='Log(Shares Outstanding)'
    dd_law='DD Law' dd_full='DD Law (First Full Month)'
    dd_hf='DD Law x Hands Free' dd_pc='DD Law x Parked Car'
    dd_hf_dur='DD Law x Durable Hands Free' dd_pc_dur='DD Law x Durable Parked Car'
    dd_hf_nonc='DD Law x Hands Free (NC Omitted)'
    dd_pc_nonc='DD Law x Parked Car (NC Omitted)'
    dd_hf_full='DD Law x Hands Free (Full Month)'
    dd_pc_full='DD Law x Parked Car (Full Month)'
    dd_commute='DD Law x Long Commute Ratio'
    dd_tz='DD Law x Log(1+Hours Behind Eastern Time)'
    dd_commute_full='DD Law x Long Commute Ratio (Full Month)'
    dd_tz_full='DD Law x Log(1+Hours Behind Eastern Time) (Full Month)'
    dd_commute_nonc='DD Law x Long Commute Ratio (NC Omitted)'
    dd_tz_nonc='DD Law x Log(1+Hours Behind Eastern Time) (NC Omitted)';
  keep permno permco gvkey date monthid msa county_fips hq_age_months
       m1_ok m6_ok turnover lagturn lagmcap lagspread signedret absret lnprice lnshares
       commute_ratio commute_unalloc tzlog dd_law dd_full dd_nonc
       hf_latest pc_latest hf_durable pc_durable hf_nonc pc_nonc
       turn_m1 mcap_m1 spread_m1 lagturn_m1 signedret_m1 absret_m1 lnprice_m1 lnshares_m1
       turn_m6 mcap_m6 spread_m6 lagturn_m6 signedret_m6 absret_m6 lnprice_m6 lnshares_m6
       commute_m6 tz_m6 dd_hf dd_pc dd_hf_dur dd_pc_dur dd_hf_nonc dd_pc_nonc
       dd_hf_full dd_pc_full dd_commute dd_tz dd_commute_full dd_tz_full
       dd_commute_nonc dd_tz_nonc;
run;

proc sql;
  title 'Final annual fit eligibility';
  select year(date) as year,sum(m1_ok) as m1_own_support,
         sum(m6_ok) as m6_support,
         sum(m6_ok) as m1_common_support,
         count(distinct case when m1_ok then gvkey else '' end) as m1_firms,
         count(distinct case when m6_ok then gvkey else '' end) as m6_firms
  from out.monthly_turnover group by calculated year order by calculated year;
  select sum(m1_ok) as m1_own_n,sum(m6_ok) as m6_n,
         count(distinct case when m1_ok then msa else . end) as m1_clusters,
         count(distinct case when m6_ok then msa else . end) as m6_clusters
  from out.monthly_turnover;
quit;

title 'Model 1 winsorized regression-input distributions';
proc means data=out.monthly_turnover n mean std min p1 p50 p99 max;
  where m1_ok=1;
  var turn_m1 dd_law mcap_m1 spread_m1 lagturn_m1 signedret_m1 absret_m1
      lnprice_m1 lnshares_m1;
run;
title 'Model 6 winsorized regression-input distributions';
proc means data=out.monthly_turnover n mean std min p1 p50 p99 max;
  where m6_ok=1;
  var turn_m6 dd_law dd_hf dd_pc dd_commute dd_tz mcap_m6 spread_m6
      lagturn_m6 signedret_m6 absret_m6 lnprice_m6 lnshares_m6;
run;

title;
libname cr clear;
libname cm clear;
libname sec clear;
libname seccom clear;
libname sh clear;
libname out clear;
