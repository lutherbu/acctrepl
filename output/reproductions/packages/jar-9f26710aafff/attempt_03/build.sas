options errorabend nodate nonumber linesize=172 pagesize=300;

libname cf "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname cc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname cs "%sysget(ACCTREPL_SAS_ROOT)/comp/d_seghist" access=readonly;
libname wx "%sysget(ACCTREPL_SAS_ROOT)/sec" access=readonly;
libname wc "%sysget(ACCTREPL_SAS_ROOT)/sec/common" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/sec/sa" access=readonly;
libname out "data";

%macro check_roster;
  %if &nr ne 277 %then %do;
    %put ERROR: Expected 277 flagged author-roster firms, found &nr.;
    %abort cancel;
  %end;
%mend;
%macro check_a2;
  %if &na2 ne 62 or &nnone ne 9 or &nbad ne 0 or &na2codes ne 62 %then %do;
    %put ERROR: Appendix A2 import/crosswalk integrity check failed.;
    %abort cancel;
  %end;
%mend;
%macro check_trade;
  %if &ntrade ne 1587565 or &ntrade90 ne 40691 or &nmissing90 ne 0 or &nsic90 ne 405 or &nsic2_90 ne 20 %then %do;
    %put ERROR: Schott trade-file row coverage failed the accepted aggregate check.;
    %abort cancel;
  %end;
%mend;
%macro check_tradebytes;
  %if &tradebytes ne 150823390 %then %do;
    %put ERROR: Schott DTA binary member size did not match the verified input.;
    %abort cancel;
  %end;
%mend;
%macro check_tradepath;
  %if &trade_found ne 1 %then %do;
    %put ERROR: The assigned Schott trade input was not present in ACCTREPL_INPUT_LIST.;
    %abort cancel;
  %end;
%mend;
%macro check_exhibits;
  %if &nacc ne 7530 or &nex ne 18720 or &nkey ne 18720 %then %do;
    %put ERROR: SEC EX-10 accession or sequence coverage did not match the assigned frame.;
    %abort cancel;
  %end;
%mend;
%macro check_model;
  %if &nreg=0 %then %do;
    %put ERROR: No complete primary regression observations were constructed.;
    %abort cancel;
  %end;
%mend;
%macro check_parser;
  %if not %sysfunc(fileexist(data/parse_full.ok)) %then %do;
    %put ERROR: Contract parser did not create its completion sentinel.;
    %abort cancel;
  %end;
  %if not %sysfunc(fileexist(data/role_coding_verified.ok)) %then %do;
    %put ERROR: Sealed role-coding verification sentinel is missing.;
    %abort cancel;
  %end;
  filename rver "data/role_coding_verified.ok";
  data _null_;
    infile rver truncover;
    length line $400;
    input line $char400.;
    if index(line,"ROLE_OK sha256=cfd15bb6915f0c29dbf21b77d07eadefae9f73d7fc792ff81a58beaac46d75bc") ne 1 or
       index(line,"rows=817")=0 or index(line,"exact_body_matches=817")=0 or
       index(line,"schema=source_body_sha256,role")=0 or index(line,"codes=S,B,N,U")=0 then do;
      put "ERROR: Sealed role-coding digest, coverage, schema, or role codes failed validation.";
      abort cancel;
    end;
  run;
  filename rver clear;
%mend;
%macro check_role_sheet;
  %if &nrolecols ne 2 or &nrolecolnames ne 2 or &nrole_rows ne 817 or &nrole_keys ne 817 or &nrole_bad ne 0 %then %do;
    %put ERROR: Sealed role-coding sheet schema, key, row count, or code validation failed.;
    %abort cancel;
  %end;
%mend;
%macro check_role_join;
  %if &nrole_body ne 817 or &nrole_missing ne 0 or &nrole_mismatch ne 0 or &nrole_unexpected ne 0 or
      &nrole_s_sheet ne &nrole_s_raw_unique or &nrole_s_sheet ne &nrole_s_join_unique or
      &nrole_b_sheet ne &nrole_b_raw_unique or &nrole_b_sheet ne &nrole_b_join_unique or
      &nrole_n_sheet ne &nrole_n_raw_unique or &nrole_n_sheet ne &nrole_n_join_unique or
      &nrole_u_sheet ne &nrole_u_raw_unique or &nrole_u_sheet ne &nrole_u_join_unique or
      &nrole_rows_raw ne &nrole_rows_join or
      &nrole_s_raw_rows ne &nrole_s_join_rows or &nrole_b_raw_rows ne &nrole_b_join_rows or
      &nrole_n_raw_rows ne &nrole_n_join_rows or &nrole_u_raw_rows ne &nrole_u_join_rows or
      &nred_y_raw ne &nred_y_join or &nred_n_raw ne &nred_n_join or &nred_u_raw ne &nred_u_join or
      &nrole_rows_raw ne 818 or &nrole_rows_raw ne &nrole_rows_final or
      &nrole_s_raw_rows ne &nrole_s_final or &nrole_b_raw_rows ne &nrole_b_final or
      &nrole_n_raw_rows ne &nrole_n_final or &nrole_u_raw_rows ne &nrole_u_final or
      &nred_y_raw ne &nred_y_final or &nred_n_raw ne &nred_n_final or &nred_u_raw ne &nred_u_final or
      &nrole_redact_mismatch ne 0 %then %do;
    %put ERROR: Parsed, imported, and joined role or redaction totals did not reconcile.;
    %abort cancel;
  %end;
  %put NOTE: ROLE_TOTALS unique S=&nrole_s_sheet B=&nrole_b_sheet N=&nrole_n_sheet U=&nrole_u_sheet rows=&nrole_rows_join.;
  %put NOTE: REDACTION_TOTALS candidate_rows=&nrole_rows_join yes=&nred_y_join no=&nred_n_join unknown=&nred_u_join.;
%mend;
%macro check_parser_smoke;
  %if not %sysfunc(fileexist(data/parse_smoke.ok)) %then %do;
    %put ERROR: Contract parser did not create its SAS/Python smoke sentinel.;
    %abort cancel;
  %end;
%mend;

filename rost zip "%sysget(ACCTREPL_INPUT_3)" member="Final sample (GVKEY).csv";
data work.roster;
  infile rost dsd firstobs=2 lrecl=32767 truncover;
  length gvkeyc $20 redactf $8 callf $8 gvkey $6;
  input gvkeyc :$20. redactf :$8. callf :$8.;
  if strip(redactf) in ('1','1.0');
  gvnum=input(compress(gvkeyc,,'kd'),best12.);
  if not missing(gvnum) then gvkey=put(gvnum,z6.);
  if not missing(gvkey);
  keep gvkey gvnum;
run;
filename rost clear;
proc sort data=work.roster nodupkey; by gvkey; run;
proc sql noprint;
  select count(distinct gvkey) into :nr trimmed from work.roster;
quit;
%check_roster;

filename a2in "%sysget(ACCTREPL_INPUT_2)";
proc import datafile=a2in out=work.a2_raw dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;
filename a2in clear;
data work.a2;
  set work.a2_raw;
  length iso3 $8 yraw $32;
  iso3=upcase(strip(vvaluex('candidate_iso3')));
  if iso3='ROM' then iso3='ROU';
  yraw=strip(vvaluex('year_printed'));
  explicit_none=(lowcase(yraw)='none');
  if explicit_none then lawyear=.;
  else lawyear=input(yraw,??best12.);
  if missing(iso3) or (not explicit_none and missing(lawyear)) then a2bad=1;
  else a2bad=0;
  keep iso3 lawyear explicit_none a2bad;
run;
proc sql noprint;
  select count(*),sum(explicit_none),sum(a2bad),count(distinct iso3)
    into :na2 trimmed,:nnone trimmed,:nbad trimmed,:na2codes trimmed
    from work.a2;
quit;
%check_a2;

%let trade_found=0;
filename il "%sysget(ACCTREPL_INPUT_LIST)";
data _null_;
  infile il dsd dlm='09'x firstobs=2 lrecl=32767 truncover;
  length ordinal $12 input_id $128 srcpath $32767;
  input ordinal :$12. input_id :$128. srcpath :$32767.;
  if input_id='schott_sic87_trade' then do;
    call symputx('tradezip',strip(srcpath));
    call symputx('trade_found',1);
  end;
run;
filename il clear;
%check_tradepath;
filename tr zip "%superq(tradezip)" member="xm_sic87_72_105_20120424.dta";
filename da "%sysfunc(pathname(work))/schott_trade.dta" recfm=n;
data _null_;
  infile tr recfm=f lrecl=4096 length=actual truncover end=last;
  file da recfm=n lrecl=4096;
  input;
  put _infile_ $varying4096. actual;
  amount+actual;
  if last then call symputx('tradebytes',amount);
run;
filename td "%sysfunc(pathname(work))/schott_trade.dta";
filename da clear;
filename tr clear;
%check_tradebytes;
proc import datafile=td out=work.trade_raw dbms=stata replace;
run;
data _null_; if fexist('td') then rc=fdelete('td'); run;
filename td clear;
data work.trade;
  set work.trade_raw(keep=wbcode year sic customs cif x vship);
  length wbcode2 $3;
  sic4=sic;
  wbcode2=upcase(strip(wbcode));
  wbcode=wbcode2;
  if wbcode='ROM' then wbcode='ROU';
  sic2=floor(sic4/100);
  if year=1990 or (year>=2000 and year<=2005);
  keep year sic4 sic2 wbcode customs cif x vship;
run;
proc sql noprint;
  select count(*) into :ntrade trimmed from work.trade_raw;
  select count(*),sum(missing(vship)),count(distinct sic4),count(distinct sic2)
    into :ntrade90 trimmed,:nmissing90 trimmed,:nsic90 trimmed,:nsic2_90 trimmed
    from work.trade where year=1990;
quit;
%check_trade;

proc sql;
  create table work.ship90_4 as
  select sic4,count(distinct vship) as nship,max(vship) as ship
  from work.trade where year=1990 group by sic4;
  create table work.ship90_2 as
  select floor(sic4/100) as sic2,sum(ship) as ship90
  from work.ship90_4 where nship=1 group by calculated sic2;
  create table work.flow90_2 as
  select sic2,sum(customs) as customs90,sum(x) as exports90,
         count(customs) as ncustoms,count(x) as nexports
  from work.trade where year=1990 group by sic2;
  create table work.den90 as
  select a.sic2,a.ship90,b.customs90,b.exports90,b.ncustoms,b.nexports,
         a.ship90+b.customs90-b.exports90 as market90
  from work.ship90_2 a left join work.flow90_2 b on a.sic2=b.sic2;
  create table work.orig90 as
  select sic2,wbcode,sum(customs) as customs90
  from work.trade where year=1990 group by sic2,wbcode;
  create table work.orig_law as
  select t.sic2,t.wbcode,t.customs90,d.market90,a.iso3,a.lawyear,a.explicit_none,
         case when not missing(a.iso3) and
                   (a.explicit_none=1 or not missing(a.lawyear)) then 1 else 0 end as law_known
  from work.orig90 t left join work.den90 d on t.sic2=d.sic2
       left join work.a2 a on t.wbcode=a.iso3;
quit;
data work.orig_weight;
  set work.orig_law;
  if market90>0 and not missing(customs90) then weight=customs90/market90;
  if missing(weight) then weight=.;
run;
proc sql;
  create table work.exp_diag as
  select sic2,sum(case when law_known=1 then weight else . end) as known_weight,
         sum(case when law_known=0 and customs90>0 then weight else 0 end) as unresolved_weight,
         sum(case when law_known=0 and customs90>0 then 1 else 0 end) as unresolved_codes,
         sum(case when law_known=1 then 1 else 0 end) as matched_codes,
         max(market90) as market90
  from work.orig_weight group by sic2;
quit;
data work.years; do fyear=2000 to 2012; output; end; run;
proc sql;
  create table work.fl0 as
  select d.sic2,y.fyear,d.known_weight,d.unresolved_weight,d.unresolved_codes,
         sum(case when o.law_known=1 and
                       (o.explicit_none=1 or y.fyear<o.lawyear) then 0
                  when o.law_known=1 and y.fyear>=o.lawyear then o.weight
                  else . end) as foreign
  from work.exp_diag d, work.years y, work.orig_weight o
  where d.sic2=o.sic2
  group by d.sic2,y.fyear,d.known_weight,d.unresolved_weight,d.unresolved_codes;
quit;
data work.fl; set work.fl0; upper_exposure=foreign+unresolved_weight; run;
proc export data=work.exp_diag outfile="data/exposure_diagnostics.csv" dbms=csv replace; run;
proc export data=work.fl outfile="data/foreign_leniency_bounds.csv" dbms=csv replace; run;
proc export data=work.orig_weight(where=(law_known=0 and customs90>0))
            outfile="data/exposure_unresolved_origins.csv" dbms=csv replace; run;
proc sql;
  create table work.a2_cov as
  select a.iso3,a.lawyear,a.explicit_none,count(distinct t.sic2) as sic2_with_trade,
         sum(t.customs90) as customs90
  from work.a2 a left join work.orig90 t on a.iso3=t.wbcode
  group by a.iso3,a.lawyear,a.explicit_none;
quit;
proc export data=work.a2_cov outfile="data/a2_crosswalk_coverage.csv" dbms=csv replace; run;

data work.seg0;
  set cs.wrds_segmerged(keep=gvkey datadate stype sid sales sics1
                       where=(upcase(stype)='BUSSEG' and not missing(datadate) and sales>0));
  length gvkey6 $6;
  gvkey6=substr(strip(gvkey),1,6);
  segsic=input(compress(strip(sics1),,'kd'),best12.);
  if missing(segsic) then delete;
  keep gvkey6 datadate sid sales segsic;
  rename gvkey6=gvkey;
run;
proc sort data=work.seg0 nodupkey; by gvkey datadate sid; run;
proc sql;
  create table work.segmax as
  select gvkey,datadate,max(sales) as maxsales
  from work.seg0 group by gvkey,datadate;
  create table work.segtop0 as
  select a.gvkey,a.datadate,a.segsic
  from work.seg0 a inner join work.segmax b
    on a.gvkey=b.gvkey and a.datadate=b.datadate and a.sales=b.maxsales;
  create table work.segtop as
  select gvkey,datadate,count(*) as ntop,min(segsic) as topsic
  from work.segtop0 group by gvkey,datadate;
quit;

proc sql;
  create table work.co_name as
  select substr(strip(gvkey),1,6) as gvkey length=6,conm,sic
  from cc.company;
  create table work.f0 as
  select substr(strip(f.gvkey),1,6) as gvkey length=6,
         input(strip(f.gvkey),best12.) as gvnum,
         f.fyear,f.datadate,f.at,f.sale,f.ib,f.sich,c.sic as sic_hdr,c.conm
  from cf.funda f left join work.co_name c
    on substr(strip(f.gvkey),1,6)=c.gvkey
  where f.indfmt='INDL' and f.datafmt='STD' and f.popsrc='D' and f.consol='C'
    and f.curcd='USD' and f.fic='USA' and f.at>=0.5 and
        (missing(f.sale) or f.sale>=0) and f.fyear>=1998 and f.fyear<=2012;
quit;
proc sort data=work.f0 out=work.f1; by gvkey fyear descending datadate; run;
proc sort data=work.f1 out=work.funda nodupkey; by gvkey fyear; run;
proc sql;
  create table work.fundadup as
  select gvkey,fyear,count(*) as records
  from work.f0 group by gvkey,fyear having calculated records>1;
quit;
proc export data=work.fundadup outfile="data/funda_duplicate_firmyears.csv" dbms=csv replace; run;
proc sql;
  create table work.fseg as
  select f.*,s.ntop,s.topsic
  from work.funda f left join work.segtop s
    on f.gvkey=s.gvkey and f.datadate=s.datadate;
quit;
data work.codes;
  set work.fseg;
  sic_h=input(compress(strip(sic_hdr),,'kd'),best12.);
  sic_p=sich;
  sic_s=sic_h;
  if not missing(sich) and mod(sich,10) in (0,9) and ntop=1 and floor(topsic/100)=floor(sich/100) then sic_p=topsic;
  if not missing(sic_h) and mod(sic_h,10) in (0,9) and ntop=1 and floor(topsic/100)=floor(sic_h/100) then sic_s=topsic;
  sic2p=floor(sic_p/100); sic4p=sic_p;
  sic2s=floor(sic_s/100); sic4s=sic_s;
  if sic2p>=20 and sic2p<=39 then manuf_p=1; else manuf_p=0;
  if sic2s>=20 and sic2s<=39 then manuf_s=1; else manuf_s=0;
  keep gvkey gvnum fyear datadate at sale ib sich sic_h sic_p sic_s sic2p sic4p sic2s sic4s manuf_p manuf_s ntop topsic conm;
run;

proc sql;
  create table work.hhi_p_tot as
  select sic2p as sic2,fyear,sum(sale) as totsales
  from work.codes where manuf_p=1 and sale>0 group by sic2p,fyear;
  create table work.hhi_p as
  select a.sic2p as sic2,a.fyear,sum((a.sale/b.totsales)**2) as hhi
  from work.codes a inner join work.hhi_p_tot b on a.sic2p=b.sic2 and a.fyear=b.fyear
  where a.manuf_p=1 and a.sale>0 group by a.sic2p,a.fyear;
  create table work.hhi_s_tot as
  select sic2s as sic2,fyear,sum(sale) as totsales
  from work.codes where manuf_s=1 and sale>0 group by sic2s,fyear;
  create table work.hhi_s as
  select a.sic2s as sic2,a.fyear,sum((a.sale/b.totsales)**2) as hhi_hdr
  from work.codes a inner join work.hhi_s_tot b on a.sic2s=b.sic2 and a.fyear=b.fyear
  where a.manuf_s=1 and a.sale>0 group by a.sic2s,a.fyear;
quit;
proc sort data=work.codes; by gvkey fyear; run;
data work.lagged;
  set work.codes;
  by gvkey fyear;
  retain p_at p_ib p_year pp_at pp_year;
  if first.gvkey then call missing(p_at,p_ib,p_year,pp_at,pp_year);
  size=.; lroa=.;
  if p_year=fyear-1 and p_at>0 then size=log(p_at);
  if p_year=fyear-1 and pp_year=fyear-2 and pp_at>0 then lroa=p_ib/pp_at;
  pp_at=p_at; pp_year=p_year;
  p_at=at; p_ib=ib; p_year=fyear;
run;

data work.penraw;
  set work.trade(where=(year>=2000 and year<=2005));
run;
proc sql;
  create table work.pen0 as
  select sic4,year,count(cif) as ncif,count(x) as nx,
         count(distinct vship) as nship,max(vship) as ship,
         sum(cif) as imports_cif,sum(x) as exports
  from work.penraw group by sic4,year;
quit;
data work.pen;
  set work.pen0;
  den=imports_cif+ship-exports;
  pen=.;
  if ncif>0 and nx>0 and nship=1 and den>0 then pen=imports_cif/den;
  if year<2005 then do; fyear=year; output; end;
  else if year=2005 then do; do fyear=2005 to 2012; output; end; end;
  keep sic4 fyear pen imports_cif exports ship den ncif nx nship;
run;

proc sql;
  create table work.roster_panel as
  select a.*,b.gvnum as gvnum_roster
  from work.lagged a inner join work.roster b on a.gvkey=b.gvkey
  where a.fyear>=2000 and a.fyear<=2012;
  create table work.ex_links as
  select distinct b.gvkey,b.cik,b.link_start_date,b.link_end_date
  from work.roster a inner join wc.wciklink_gvkey b on a.gvkey=substr(strip(b.gvkey),1,6)
  where not missing(b.cik) and b.link_start_date<='31dec2012'd and b.link_end_date>='01jan2000'd;
  create table work.filings as
  select distinct strip(f.accession) as accession length=20,strip(f.cik) as cik length=10,
         upcase(strip(f.form)) as form length=25,f.fdate as nlpsa_fdate
  from ws.wrds_nlpsa f
  where upcase(f.form) in ('10-K','10-Q','8-K') and f.fdate>='01jan2000'd and f.fdate<='31dec2012'd;
  create table work.ex_f as
  select distinct x.accession,x.sequence,x.filename,x.description,x.cik,x.fdate,x.form,x.type,x.removed,
         l.gvkey,coalescec(c.conm,'') as company_name length=70
  from wx.exhibits x inner join work.filings f
    on strip(x.accession)=f.accession and input(x.cik,best12.)=input(f.cik,best12.) and upcase(strip(x.form))=f.form
  inner join work.ex_links l
    on input(x.cik,best12.)=input(l.cik,best12.) and x.fdate>=l.link_start_date and x.fdate<=l.link_end_date
  left join work.co_name c on l.gvkey=c.gvkey
  where upcase(x.form) in ('10-K','10-Q','8-K') and x.fdate>='01jan2000'd and x.fdate<='31dec2012'd
    and substr(upcase(strip(x.type)),1,5)='EX-10'
    and substr(upcase(strip(x.type)),1,6) not in ('EX-100','EX-101');
  create table work.ex_unique as
  select distinct accession,sequence,filename,description,cik,fdate,form,type,removed,gvkey,company_name
  from work.ex_f;
  select count(distinct accession),count(*),count(distinct cats(accession,'|',sequence))
    into :nacc trimmed,:nex trimmed,:nkey trimmed from work.ex_unique;
quit;
%check_exhibits;
data work.ex_unique; set work.ex_unique; format fdate yymmdd10.; run;
proc export data=work.ex_unique outfile="data/exhibits.csv" dbms=csv replace; run;

filename sent "data/parse_full.ok";
data _null_; if fexist('sent') then rc=fdelete('sent'); run;
filename sent clear;
filename sent "data/parse_smoke.ok";
data _null_; if fexist('sent') then rc=fdelete('sent'); run;
filename sent clear;
x "python -B scripts/parse_contracts.py --metadata data/exhibits.csv --smoke-only --smoke-status data/parse_smoke.ok";
%check_parser_smoke;
x "python -B scripts/parse_contracts.py --metadata data/exhibits.csv --output data/exhibit_results.csv --audit data/exhibit_audit.csv --summary data/exhibit_summary.json --role-coding data/role_coding_extended.csv --role-coding-sha256 cfd15bb6915f0c29dbf21b77d07eadefae9f73d7fc792ff81a58beaac46d75bc --role-form data/role_coding_form.csv --role-verified data/role_coding_verified.ok";
%check_parser;

proc import datafile="data/role_coding_extended.csv" out=work.roles_raw dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;
proc sql noprint;
  select count(*),sum(upcase(name) in ('SOURCE_BODY_SHA256','ROLE'))
    into :nrolecols trimmed,:nrolecolnames trimmed
  from dictionary.columns where libname='WORK' and memname='ROLES_RAW';
  select count(*),count(distinct source_body_sha256),
         sum(missing(source_body_sha256) or lengthn(strip(source_body_sha256)) ne 64 or
             upcase(strip(role)) not in ('S','B','N','U'))
    into :nrole_rows trimmed,:nrole_keys trimmed,:nrole_bad trimmed
  from work.roles_raw;
  select sum(upcase(strip(role))='S'),sum(upcase(strip(role))='B'),
         sum(upcase(strip(role))='N'),sum(upcase(strip(role))='U')
    into :nrole_s_sheet trimmed,:nrole_b_sheet trimmed,:nrole_n_sheet trimmed,:nrole_u_sheet trimmed
  from work.roles_raw;
quit;
%check_role_sheet;

proc import datafile="data/exhibit_results.csv" out=work.labels_raw dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;
proc sql noprint;
  select sum(role_candidate=1),
         sum(role_candidate=1 and role_code='S'),sum(role_candidate=1 and role_code='B'),
         sum(role_candidate=1 and role_code='N'),sum(role_candidate=1 and role_code='U'),
         sum(role_candidate=1 and redact=1),sum(role_candidate=1 and redact=0),
         sum(role_candidate=1 and missing(redact))
    into :nrole_rows_raw trimmed,:nrole_s_raw_rows trimmed,:nrole_b_raw_rows trimmed,
         :nrole_n_raw_rows trimmed,:nrole_u_raw_rows trimmed,
         :nred_y_raw trimmed,:nred_n_raw trimmed,:nred_u_raw trimmed
  from work.labels_raw;
  select count(distinct source_body_sha256) into :nrole_s_raw_unique trimmed
    from work.labels_raw where role_candidate=1 and role_code='S';
  select count(distinct source_body_sha256) into :nrole_b_raw_unique trimmed
    from work.labels_raw where role_candidate=1 and role_code='B';
  select count(distinct source_body_sha256) into :nrole_n_raw_unique trimmed
    from work.labels_raw where role_candidate=1 and role_code='N';
  select count(distinct source_body_sha256) into :nrole_u_raw_unique trimmed
    from work.labels_raw where role_candidate=1 and role_code='U';
quit;
proc sql;
  create table work.role_join as
  select e.*,r.role as sealed_role length=1
  from work.labels_raw e left join work.roles_raw r
    on e.source_body_sha256=r.source_body_sha256;
quit;
proc sql noprint;
  select sum(role_candidate=1),
         sum(role_candidate=1 and sealed_role='S'),sum(role_candidate=1 and sealed_role='B'),
         sum(role_candidate=1 and sealed_role='N'),sum(role_candidate=1 and sealed_role='U')
    into :nrole_rows_join trimmed,:nrole_s_join_rows trimmed,:nrole_b_join_rows trimmed,
         :nrole_n_join_rows trimmed,:nrole_u_join_rows trimmed
  from work.role_join;
  select count(distinct source_body_sha256) into :nrole_body trimmed
  from work.role_join where role_candidate=1 and not missing(sealed_role);
  select sum(role_candidate=1 and missing(sealed_role)) into :nrole_missing trimmed
  from work.role_join;
  select sum(role_candidate=1 and
             (role_code ne sealed_role or
              (sealed_role='S' and supplier ne 1) or
              (sealed_role in ('B','N') and supplier ne 0) or
              (sealed_role='U' and not missing(supplier))))
    into :nrole_mismatch trimmed from work.role_join;
  select sum(role_candidate ne 1 and not missing(sealed_role))
    into :nrole_unexpected trimmed from work.role_join;
  select sum(role_candidate=1 and redact=1),sum(role_candidate=1 and redact=0),
         sum(role_candidate=1 and missing(redact))
    into :nred_y_join trimmed,:nred_n_join trimmed,:nred_u_join trimmed
  from work.role_join;
  select count(distinct source_body_sha256) into :nrole_s_join_unique trimmed
    from work.role_join where role_candidate=1 and sealed_role='S';
  select count(distinct source_body_sha256) into :nrole_b_join_unique trimmed
    from work.role_join where role_candidate=1 and sealed_role='B';
  select count(distinct source_body_sha256) into :nrole_n_join_unique trimmed
    from work.role_join where role_candidate=1 and sealed_role='N';
  select count(distinct source_body_sha256) into :nrole_u_join_unique trimmed
    from work.role_join where role_candidate=1 and sealed_role='U';
quit;

data work.labels;
  set work.role_join;
  length gvkey6 $6 candc sellc redc hcan hsell hred rolec role_redc $1 red_mismatch 8;
  gvkey6=put(input(vvaluex('gvkey'),??best12.),z6.);
  fyear=input(substr(strip(vvaluex('filing_date')),1,4),??best12.);
  candc=strip(vvaluex('candidate')); sellc=strip(vvaluex('supplier')); redc=strip(vvaluex('redact'));
  hcan=strip(vvaluex('heuristic_candidate'));
  hsell=strip(vvaluex('heuristic_supplier'));
  hred=strip(vvaluex('heuristic_redact'));
  rolec=strip(vvaluex('sealed_role'));
  role_redc=strip(vvaluex('role_redact'));
  red_mismatch=0;
  if candc='.' then candc=''; if sellc='.' then sellc=''; if redc='.' then redc='';
  if role_redc='.' then role_redc='';
  if role_candidate=1 then do;
    if redc ne role_redc then red_mismatch=1;
    candc='1';
    if rolec='S' then sellc='1';
    else if rolec in ('B','N') then sellc='0';
    else if rolec='U' then sellc='';
    redc=role_redc;
  end;
  if hcan='.' then hcan=''; if hsell='.' then hsell=''; if hred='.' then hred='';
  if not missing(gvkey6) and fyear>=2000 and fyear<=2012;
  keep gvkey6 fyear candc sellc redc hcan hsell hred rolec red_mismatch;
  rename gvkey6=gvkey;
run;
proc sql noprint;
  select sum(red_mismatch),sum(rolec='S'),sum(rolec='B'),sum(rolec='N'),sum(rolec='U'),
         sum(rolec in ('S','B','N','U') and redc='1'),
         sum(rolec in ('S','B','N','U') and redc='0'),
         sum(rolec in ('S','B','N','U') and redc=''),
         sum(rolec in ('S','B','N','U'))
    into :nrole_redact_mismatch trimmed,:nrole_s_final trimmed,:nrole_b_final trimmed,:nrole_n_final trimmed,:nrole_u_final trimmed,
         :nred_y_final trimmed,:nred_n_final trimmed,:nred_u_final trimmed,:nrole_rows_final trimmed
  from work.labels;
quit;
%check_role_join;
proc sql;
  create table work.contract_agg as
  select gvkey,fyear,
         sum(sellc='1') as confirmed_supplier,
         sum(sellc='1' and redc='1') as redacted_supplier,
         sum(sellc='1' and redc='') as unresolved_redaction,
         sum(candc='1' and sellc='' and redc='0') as role_unknown_unredacted,
         sum(candc='' or (candc='1' and sellc='' and (redc='1' or redc=''))) as unresolved_candidate,
         sum(candc='1') as candidates,
         sum(hsell='1') as heuristic_supplier,
         sum(hsell='1' and hred='1') as heuristic_redacted_supplier,
         sum(hsell='1' and hred='') as heuristic_unresolved_redaction,
         sum(hcan='1' and hsell='' and hred='0') as h_role_unknown_unred,
         sum(hcan='' or (hcan='1' and hsell='' and (hred='1' or hred=''))) as heuristic_unresolved_candidate
  from work.labels group by gvkey,fyear;
quit;
data work.contract_year;
  length status strict_status heuristic_status $32;
  set work.contract_agg;
  redacted=.; eligible=0; status='no_confirmed_supplier';
  strict_redacted=.; strict_eligible=0; strict_status='no_confirmed_supplier';
  heuristic_redacted=.; heuristic_eligible=0; heuristic_status='no_confirmed_supplier';
  if redacted_supplier>0 then do;
    redacted=1; eligible=1; status='confirmed_redaction';
    strict_redacted=1; strict_eligible=1; strict_status='confirmed_redaction';
  end;
  else do;
    if unresolved_candidate>0 or unresolved_redaction>0 or
       (confirmed_supplier=0 and role_unknown_unredacted>0) then status='unresolved_contract_evidence';
    else if confirmed_supplier>0 then do; redacted=0; eligible=1; status='confirmed_no_request'; end;
    if unresolved_candidate>0 or unresolved_redaction>0 or role_unknown_unredacted>0 then strict_status='unresolved_contract_evidence';
    else if confirmed_supplier>0 then do; strict_redacted=0; strict_eligible=1; strict_status='confirmed_no_request'; end;
  end;
  if heuristic_redacted_supplier>0 then do;
    heuristic_redacted=1; heuristic_eligible=1; heuristic_status='confirmed_redaction';
  end;
  else if heuristic_unresolved_candidate>0 or heuristic_unresolved_redaction>0 or
          (heuristic_supplier=0 and h_role_unknown_unred>0) then heuristic_status='unresolved_contract_evidence';
  else if heuristic_supplier>0 then do;
    heuristic_redacted=0; heuristic_eligible=1; heuristic_status='confirmed_no_request';
  end;
run;
proc export data=work.contract_year outfile="data/contract_year.csv" dbms=csv replace; run;

proc sql;
  create table work.assignment as
  select a.gvkey,a.fyear,a.sic2p,a.sic4p,a.sic2s,a.sic4s,
         a.manuf_p,a.manuf_s,
         case when a.sic2p=a.sic2s then 1 else 0 end as sic2_agree,
         case when a.sic4p=a.sic4s then 1 else 0 end as sic4_agree
  from work.roster_panel a;
  create table work.sic_diag as
  select fyear,sum(manuf_p=1) as primary_manufacturing_rows,
         sum(manuf_s=1) as header_manufacturing_rows,
         sum(manuf_p=1 and manuf_s=1) as both_manufacturing_rows,
         sum(manuf_p=1 and manuf_s=1 and sic2_agree=1) as same_sic2,
         sum(manuf_p=1 and manuf_s=1 and sic4_agree=1) as same_sic4,
         sum(manuf_p=1 and manuf_s=0) as primary_only,
         sum(manuf_p=0 and manuf_s=1) as header_only
  from work.assignment group by fyear;
  create table work.coverage as
  select r.gvkey,r.gvnum,r.fyear,r.sic2p,r.sic4p,r.sic2s,r.sic4s,r.manuf_p,r.manuf_s,
         r.lroa,r.size,
         c.redacted,coalesce(c.eligible,0) as eligible,
         coalescec(c.status,'no_exhibit_record') as status length=30,c.confirmed_supplier,c.redacted_supplier,
         c.heuristic_redacted,coalesce(c.heuristic_eligible,0) as heuristic_eligible,
         coalescec(c.heuristic_status,'no_exhibit_record') as heuristic_status length=30,
         c.heuristic_supplier,c.heuristic_redacted_supplier,
         c.strict_redacted,coalesce(c.strict_eligible,0) as strict_eligible,
         coalescec(c.strict_status,'no_exhibit_record') as strict_status length=30,
         c.unresolved_candidate,c.unresolved_redaction,c.role_unknown_unredacted
  from work.roster_panel r left join work.contract_year c on r.gvkey=c.gvkey and r.fyear=c.fyear;
  create table work.model0 as
  select a.gvnum as gvkey,a.fyear,a.sic2p as sic2,a.sic4p as sic4,
         a.sic2s as sic2_hdr,a.sic4s as sic4_hdr,a.redacted,a.heuristic_redacted,
         a.strict_redacted,a.strict_eligible,
         a.lroa,a.size,h.hhi,hs.hhi_hdr,p.pen as imppen,
         ph.pen as imppen_hdr,fp.foreign,fs.foreign as foreign_hdr,
         a.confirmed_supplier,a.unresolved_candidate,a.unresolved_redaction
  from work.coverage a
    left join work.hhi_p h on a.sic2p=h.sic2 and a.fyear=h.fyear
    left join work.hhi_s hs on a.sic2s=hs.sic2 and a.fyear=hs.fyear
    left join work.pen p on a.sic4p=p.sic4 and a.fyear=p.fyear
    left join work.pen ph on a.sic4s=ph.sic4 and a.fyear=ph.fyear
    left join work.fl fp on a.sic2p=fp.sic2 and a.fyear=fp.fyear
    left join work.fl fs on a.sic2s=fs.sic2 and a.fyear=fs.fyear
  where a.manuf_p=1 and a.eligible=1;
  create table work.model_hdr as
  select a.gvnum as gvkey,a.fyear,a.sic2s as sic2,a.sic4s as sic4,
         a.redacted,a.heuristic_redacted,a.strict_redacted,a.strict_eligible,a.lroa,a.size,hs.hhi_hdr as hhi,ph.pen as imppen,fs.foreign,
         a.confirmed_supplier,a.unresolved_candidate,a.unresolved_redaction
  from work.coverage a
    left join work.hhi_s hs on a.sic2s=hs.sic2 and a.fyear=hs.fyear
    left join work.pen ph on a.sic4s=ph.sic4 and a.fyear=ph.fyear
    left join work.fl fs on a.sic2s=fs.sic2 and a.fyear=fs.fyear
  where a.manuf_s=1 and a.eligible=1;
quit;
proc export data=work.sic_diag outfile="data/sic_assignment_sensitivity.csv" dbms=csv replace; run;
proc sql;
  create table work.sic_common as
  select p.gvkey,p.fyear,p.sic2,p.sic4,h.sic2 as sic2_hdr,h.sic4 as sic4_hdr,
         p.foreign,h.foreign as foreign_hdr,p.hhi,h.hhi as hhi_hdr,
         p.imppen,h.imppen as imppen_hdr
  from work.model0 p inner join work.model_hdr h on p.gvkey=h.gvkey and p.fyear=h.fyear
  where not missing(p.redacted) and not missing(p.foreign) and not missing(p.lroa) and
        not missing(p.size) and not missing(p.hhi) and not missing(p.imppen) and
        not missing(h.foreign) and not missing(h.hhi) and not missing(h.imppen);
  create table work.model_counts as
  select 'historical_SICH' as method length=16,count(*) as confirmed_supplier_years,
         sum(not missing(redacted) and not missing(foreign) and not missing(lroa) and
             not missing(size) and not missing(hhi) and not missing(imppen)) as complete_n
  from work.model0
  union all
  select 'header_SIC' as method length=16,count(*) as confirmed_supplier_years,
         sum(not missing(redacted) and not missing(foreign) and not missing(lroa) and
             not missing(size) and not missing(hhi) and not missing(imppen)) as complete_n
  from work.model_hdr;
quit;
proc export data=work.model_counts outfile="data/sic_model_counts.csv" dbms=csv replace; run;
proc export data=work.sic_common outfile="data/sic_common_observations.csv" dbms=csv replace; run;

data work.reg0;
  set work.model0;
  if not missing(redacted) and not missing(foreign) and not missing(lroa) and
     not missing(size) and not missing(hhi) and not missing(imppen);
run;
proc sql noprint; select count(*) into :nreg trimmed from work.reg0; quit;
%check_model;
proc sql;
  create table work.role_sensitivity_counts as
  select count(*) as manual_complete_n,
         sum(not missing(heuristic_redacted)) as same_population_n,
         sum(heuristic_redacted=1) as heuristic_redacted_n,
         sum(heuristic_redacted=0) as heuristic_unredacted_n
  from work.reg0;
quit;
proc export data=work.role_sensitivity_counts outfile="data/role_sensitivity_counts.csv" dbms=csv replace; run;
data work.reg_strict0;
  set work.model0;
  if strict_eligible=1 and not missing(strict_redacted) and not missing(foreign) and not missing(lroa) and
     not missing(size) and not missing(hhi) and not missing(imppen);
run;
proc sql noprint; select count(*) into :nstrict trimmed from work.reg_strict0; quit;
proc univariate data=work.reg0 noprint;
  var foreign lroa size hhi imppen;
  output out=work.cuts pctlpts=1 99 pctlpre=fl_ lr_ sz_ hh_ ip_;
run;
data _null_;
  set work.cuts;
  call symputx('fl1',fl_1); call symputx('fl99',fl_99);
  call symputx('lr1',lr_1); call symputx('lr99',lr_99);
  call symputx('sz1',sz_1); call symputx('sz99',sz_99);
  call symputx('hh1',hh_1); call symputx('hh99',hh_99);
  call symputx('ip1',ip_1); call symputx('ip99',ip_99);
run;
data work.reg;
  set work.reg0;
  foreign=max(&fl1,min(&fl99,foreign));
  lroa=max(&lr1,min(&lr99,lroa));
  size=max(&sz1,min(&sz99,size));
  hhi=max(&hh1,min(&hh99,hhi));
  imppen=max(&ip1,min(&ip99,imppen));
  label redacted='Redacted Contracts' foreign='Foreign Leniency'
        heuristic_redacted='Frozen heuristic Redacted Contracts'
        lroa='Lagged ROA' size='Lagged Size' hhi='HHI'
        imppen='Import Penetration';
  keep gvkey fyear redacted heuristic_redacted foreign lroa size hhi imppen sic2 sic4;
run;
proc sort data=work.reg; by gvkey fyear; run;
proc export data=work.reg outfile="data/reg.csv" dbms=csv replace; run;
data out.reg; set work.reg; run;

proc sql;
  create table work.counts as
  select count(*) as complete_n,count(distinct gvkey) as firms,
         &nstrict as strict_complete_n,
         min(fyear) as first_year,max(fyear) as last_year,
         mean(redacted) as redaction_mean,mean(foreign) as foreign_mean,
         mean(lroa) as lroa_mean,mean(size) as size_mean,
         mean(hhi) as hhi_mean,mean(imppen) as imppen_mean
  from work.reg;
  create table work.attrition as
  select count(*) as roster_years,
         sum(not missing(c.redacted)) as assigned_outcome,
         sum(not missing(c.strict_redacted)) as strict_assigned_outcome,
         sum(c.status='confirmed_redaction') as redacted_years,
         sum(c.strict_status='confirmed_redaction') as strict_redacted_years,
         sum(c.status='confirmed_no_request') as unredacted_supplier_years,
         sum(c.strict_status='confirmed_no_request') as strict_unredacted_years,
         sum(c.status='unresolved_contract_evidence') as unresolved_years,
         sum(c.strict_status='unresolved_contract_evidence') as strict_unresolved_years,
         sum(c.status='no_confirmed_supplier') as no_confirmed_supplier_years,
         sum(c.heuristic_status='confirmed_redaction') as heuristic_redacted_years,
         sum(c.heuristic_status='confirmed_no_request') as heuristic_unredacted_years,
         sum(c.heuristic_status='unresolved_contract_evidence') as heuristic_unresolved_years,
         sum(c.heuristic_status='no_confirmed_supplier') as heuristic_no_supplier_years,
         sum(c.status='no_exhibit_record') as no_exhibit_record_years,
         sum(c.role_unknown_unredacted) as role_unknown_unredacted_exhibits
  from work.coverage c;
quit;
proc export data=work.counts outfile="data/regression_counts.csv" dbms=csv replace; run;
proc export data=work.attrition outfile="data/contract_attrition.csv" dbms=csv replace; run;

%put NOTE: BUILD_COMPLETE roster=&nr trade=&ntrade exhibits=&nex accessions=&nacc;
