options errorabend yearcutoff=1920;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname sasroot "%sysget(ACCTREPL_SAS_ROOT)" access=readonly;
libname out "data";

%macro libfrom(env,lib);
  data _null_;
    length full dir $2048;
    full=strip(sysget("&env"));
    if missing(full) then do;
      put "ERROR: missing prepared input variable &env";
      abort cancel;
    end;
    p=findc(full,'/','b');
    if p<2 then do;
      put "ERROR: invalid prepared input locator for &env";
      abort cancel;
    end;
    dir=substr(full,1,p-1);
    call symputx("p_&lib",dir,'g');
  run;
  libname &lib "&&p_&lib" access=readonly;
%mend;

%libfrom(ACCTREPL_INPUT_1,feed);
%libfrom(ACCTREPL_INPUT_2,brole);
%libfrom(ACCTREPL_INPUT_3,bcomm);
%libfrom(ACCTREPL_INPUT_4,bprofdir);
%libfrom(ACCTREPL_INPUT_5,bnet);
%libfrom(ACCTREPL_INPUT_6,bann);
%libfrom(ACCTREPL_INPUT_7,bprof);
%libfrom(ACCTREPL_INPUT_8,comp);
%libfrom(ACCTREPL_INPUT_9,msf);
%libfrom(ACCTREPL_INPUT_10,msi);
%libfrom(ACCTREPL_INPUT_11,cname);
%libfrom(ACCTREPL_INPUT_12,cgkey);
%libfrom(ACCTREPL_INPUT_13,ccm);
%libfrom(ACCTREPL_INPUT_14,stock);
%libfrom(ACCTREPL_INPUT_15,bown);
%libfrom(ACCTREPL_INPUT_16,risk);
%libfrom(ACCTREPL_INPUT_17,tfn);

filename gaofile "%sysget(ACCTREPL_INPUT_18)" lrecl=32767 encoding='utf-8';
data out.gao_all(keep=ticker market event_date);
  length prev prev2 token $64 ticker $8 market $10;
  retain prev prev2 active;
  infile gaofile lrecl=32767 truncover;
  input;
  if index(_infile_,'Company Ticker Market Date') then active=1;
  if active=1 then do i=1 to countw(_infile_,' ','s');
    token=scan(_infile_,i,' ','s');
    if upcase(prev) in ('NASDAQ','NYSE','AMEX','OTC') and
       prxmatch('/^[A-Z]{1,5}$/',strip(prev2)) and
       prxmatch('/^[0-9]{1,2}\/[0-9]{1,2}\/[0-9]{4}$/',strip(token)) then do;
      ticker=upcase(strip(prev2));
      market=upcase(strip(prev));
      event_date=input(strip(token),?? mmddyy10.);
      if not missing(event_date) then output;
    end;
    prev2=prev;
    prev=token;
  end;
run;
proc sort data=out.gao_all out=out.gao_all_u nodupkey;
  by ticker market event_date;
run;
proc sql;
  title 'GAO official ticker-date event roster';
  select count(*) as total_events from out.gao_all_u;
  select year(event_date) as event_year, count(*) as event_rows
  from out.gao_all_u group by calculated event_year order by calculated event_year;
  select market,count(*) as event_rows from out.gao_all_u group by market order by market;
quit;

%let gaozip_path=%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/jar-d147eed3c1ad/gao06_zip/06-1079sp.zip;
%macro read_gao_member(member=,out=,fields=);
  filename gaozip zip "&gaozip_path" member="&member" encoding='wlatin1' lrecl=32767;
  data out.&out(keep=company_name ticker market event_date);
    length line $32767 company_name $512 ticker_field $128 ticker $8 market $10
           date_text $16 date_mm $2 date_dd $2 date_yy $2;
    infile gaozip lrecl=32767 truncover termstr=crlf;
    input line $char32767.;
    if countw(line,'09'x,'m') ne &fields then do;
      put "ERROR: Unexpected field count in GAO continuation member &member";
      abort cancel;
    end;
    company_name=strip(scan(line,1,'09'x,'m'));
    ticker_field=strip(scan(line,2,'09'x,'m'));
    market=upcase(strip(scan(line,3,'09'x,'m')));
    date_text=strip(scan(line,4,'09'x,'m'));
    ticker=scan(ticker_field,-1,' ','s');
    if missing(company_name) or missing(ticker) then do;
      put "ERROR: Missing GAO continuation company name or ticker in &member";
      abort cancel;
    end;
    if prxmatch('/^[A-Z]{1,5}$/',strip(ticker))=0 then do;
      put "ERROR: Final GAO ticker token fails the accepted parser in &member";
      abort cancel;
    end;
    if market not in ('NASDAQ','NYSE','AMEX','OTC') then do;
      put "ERROR: Market fails the accepted GAO parser in &member";
      abort cancel;
    end;
    date_mm=strip(scan(date_text,1,'/'));
    date_dd=strip(scan(date_text,2,'/'));
    date_yy=strip(scan(date_text,3,'/'));
    if lengthn(date_yy) ne 2 or notdigit(date_yy) ne 0 or
       notdigit(date_mm) ne 0 or notdigit(date_dd) ne 0 then do;
      put "ERROR: GAO continuation date does not have a two-digit year in &member";
      abort cancel;
    end;
    select (date_yy);
      when ('02') date_year=2002;
      when ('03') date_year=2003;
      when ('04') date_year=2004;
      when ('05') date_year=2005;
      when ('06') date_year=2006;
      otherwise do;
        put "ERROR: GAO continuation year is outside 2002-2006 in &member";
        abort cancel;
      end;
    end;
    month_number=input(date_mm,?? 2.);
    day_number=input(date_dd,?? 2.);
    event_date=mdy(month_number,day_number,date_year);
    if missing(event_date) or year(event_date) ne date_year or
       month(event_date) ne month_number or day(event_date) ne day_number then do;
      put "ERROR: Invalid GAO continuation calendar date in &member";
      abort cancel;
    end;
    ticker=upcase(strip(ticker));
    format event_date date9.;
  run;
  filename gaozip clear;
  proc sort data=out.&out out=out.&out._u nodupkey dupout=out.&out._dups;
    by ticker market event_date;
  run;
  proc sql;
    title "GAO continuation member &member audit";
    select count(*) as parsed_rows,
           count(distinct company_name) as company_names,
           sum(missing(company_name)) as missing_names
    from out.&out;
    select year(event_date) as event_year,count(*) as event_rows
    from out.&out._u group by calculated event_year order by calculated event_year;
    select count(*) as duplicate_announcement_keys from out.&out._dups;
  quit;
%mend;

%read_gao_member(member=file1.dat,out=gao_cont1,fields=9);
%read_gao_member(member=file2.dat,out=gao_cont2,fields=4);

data out.gao_ext_raw;
  length company_name $512;
  set out.gao_all_u(in=original) out.gao_cont1_u out.gao_cont2_u;
  if original then call missing(company_name);
run;
proc sort data=out.gao_ext_raw out=out.gao_ext_u nodupkey dupout=out.gao_ext_dups;
  by ticker market event_date;
run;
proc sql;
  title 'GAO original and continuation roster before eligibility screens';
  select count(*) as raw_events,
         min(event_date) as first_event format=date9.,
         max(event_date) as last_event format=date9.
  from out.gao_ext_raw;
  select count(*) as unique_events from out.gao_ext_u;
  select count(*) as duplicate_announcement_keys from out.gao_ext_dups;
  select year(event_date) as event_year,count(*) as event_rows
  from out.gao_ext_u group by calculated event_year order by calculated event_year;
quit;

data out.gao;
  set out.gao_ext_u;
  if event_date>='01jan1998'd and event_date<='30jun2006'd;
run;

data out.stnames;
  set stock.stocknames(keep=permno permco cusip ncusip ticker namedt nameenddt shrcd exchcd);
  if shrcd in (10,11) and exchcd in (1,2,3);
run;
proc sql;
  create table out.linkcrsp as
  select g.ticker,g.market,g.event_date,
         count(distinct s.permno) as n_permno,
         count(distinct s.permco) as n_permco,
         count(distinct s.cusip) as n_cusip,
         count(distinct c.gvkey) as n_gvkey,
         min(s.permno) as permno,
         min(s.permco) as permco,
         min(s.cusip) as cusip,
         min(c.gvkey) as gvkey
  from out.gao as g
  left join out.stnames as s
    on g.ticker=upcase(strip(s.ticker))
   and g.event_date>=s.namedt and g.event_date<=coalesce(s.nameenddt,'31dec9999'd)
  left join ccm.ccmxpf_linktable as c
    on s.permno=c.lpermno
   and g.event_date>=coalesce(c.linkdt,'01jan1900'd)
   and g.event_date<=coalesce(c.linkenddt,'31dec9999'd)
   and upcase(c.linktype) in ('LC','LU')
   and upcase(c.linkprim) in ('P','C')
  group by g.ticker,g.market,g.event_date;
quit;

data out.gvlinks;
  set cgkey.wciklink_gvkey(keep=cik gvkey sec_start_date sec_end_date link_start_date link_end_date);
  lo=max(sec_start_date,link_start_date);
  hi=min(sec_end_date,link_end_date);
  if missing(lo) then lo='01jan1900'd;
  if missing(hi) then hi='31dec9999'd;
run;
proc sql;
  create table out.linkcik as
  select a.*, count(distinct l.cik) as n_cik, min(l.cik) as cik
  from out.linkcrsp as a
  left join out.gvlinks as l
    on a.gvkey=l.gvkey and a.event_date>=l.lo and a.event_date<=l.hi
  group by a.ticker,a.market,a.event_date,a.n_permno,a.n_permco,a.n_cusip,a.n_gvkey,
           a.permno,a.permco,a.cusip,a.gvkey;
quit;
proc sql;
  title 'Identifier chain attrition';
  select count(*) as gao_events,
         sum(n_permno=1) as unique_permno,
         sum(n_permco=1) as unique_permco,
         sum(n_gvkey=1) as unique_gvkey,
         sum(n_cik=1) as unique_date_valid_cik
  from out.linkcik;
quit;

data out.linkname;
  set cname.wciklink_names(keep=cik gvkey first_cik_date last_cik_date first_gvkey_date last_gvkey_date);
  lo=max(first_cik_date,first_gvkey_date);
  hi=min(last_cik_date,last_gvkey_date);
  if missing(lo) then lo='01jan1900'd;
  if missing(hi) then hi='31dec9999'd;
run;
proc sql;
  create table out.linknmcheck as
  select a.*,count(distinct n.cik) as n_namecik
  from out.linkcik as a
  left join out.linkname as n
    on a.cik=n.cik and a.gvkey=n.gvkey and a.event_date>=n.lo and a.event_date<=n.hi
  group by a.ticker,a.market,a.event_date,a.n_permno,a.n_permco,a.n_cusip,a.n_gvkey,
           a.permno,a.permco,a.cusip,a.gvkey,a.n_cik,a.cik;
quit;
proc sort data=out.linknmcheck(where=(n_permno=1 and n_permco=1 and n_cusip=1 and n_gvkey=1 and n_cik=1 and n_namecik=1))
          out=out.identified0;
  by cik event_date ticker market;
run;
proc sort data=out.identified0 out=out.identified nodupkey;
  by cik event_date;
run;
data out.identified;
  set out.identified;
  retain event_id 0;
  event_id+1;
  event_year=year(event_date);
  cusip8=substr(cusip,1,8);
  cusip6=substr(cusip,1,6);
  format event_date date9.;
run;
proc sql;
  title 'Identified unique issuer-date events';
  select count(*) as unique_linked_events,
         count(distinct cik) as unique_linked_firms,
         sum(n_namecik=1) as crosschecked_name_links
  from out.identified;
  select event_year,count(*) as linked_events,count(distinct cik) as firms
  from out.identified group by event_year order by event_year;
quit;
proc sql;
  create table out.feedagg as
  select e.event_id,
         count(f.company_fkey) as n_feed,
         min(f.res_begin_date) as res_begin format=date9.,
         max(f.res_end_date) as res_end format=date9.,
         min(f.change_cum_net_income_usd) as change_ni,
         min(f.initial_cum_net_income_usd) as initial_ni,
         min(f.restated_cum_net_income_usd) as restated_ni
  from out.identified as e
  left join feed.feed39_financial_restatements as f
    on strip(e.cik)=strip(f.company_fkey) and e.event_date=f.event_date
  group by e.event_id;
quit;
data out.exact_events;
  merge out.identified(in=a) out.feedagg;
  by event_id;
  if a;
  length direction_source $24;
  exact_feed=(n_feed=1);
  has_change=(exact_feed and not missing(change_ni));
  direction_delta=.;
  direction_source='';
  if exact_feed and not missing(change_ni) then do;
    direction_delta=change_ni;
    direction_source='CHANGE_FIELD';
  end;
  else if exact_feed and not missing(initial_ni) and not missing(restated_ni) then do;
    direction_delta=restated_ni-initial_ni;
    direction_source='INITIAL_RESTATED';
  end;
  has_direction=not missing(direction_delta);
  income_decr=.;
  if has_direction then income_decr=(direction_delta<0);
  pair_check=.;
  if has_change and not missing(initial_ni) and not missing(restated_ni) then
    pair_check=(abs(change_ni-(restated_ni-initial_ni))<=max(1,abs(change_ni)*1e-6));
  if n_feed ne 1 then call missing(res_begin,res_end,change_ni,initial_ni,restated_ni,direction_delta);
  if res_begin ne . and res_end ne . and res_end>=res_begin then duration=intck('qtr',res_begin,res_end)+1;
  else duration=.;
  follow_date=intnx('year',event_date,3,'same');
  format res_begin res_end follow_date date9.;
run;
proc sort data=out.exact_events(where=(exact_feed=1)) out=out.exact_order;
  by cik event_date event_id;
run;
data out.exact_selected;
  set out.exact_order;
  by cik;
  if first.cik;
run;
proc sql;
  title 'Exact restatement-date direction and severity support';
  select count(*) as linked_events,
         sum(exact_feed) as unique_exact_feed,
         sum(has_change) as observed_change,
         sum(has_direction) as observed_direction,
         sum(direction_source='INITIAL_RESTATED') as pair_derived_direction,
         sum(pair_check=1) as pair_consistent,
         sum(income_decr) as income_decreasing
  from out.exact_events;
  select event_year,count(*) as events,
         sum(exact_feed) as exact_feed,
         sum(has_change) as observed_change,
         sum(has_direction) as observed_direction,
         sum(direction_source='INITIAL_RESTATED') as pair_derived_direction,
         sum(pair_check=1) as pair_consistent,
         sum(income_decr) as income_decreasing
  from out.exact_events group by event_year order by event_year;
quit;

data out.asset0;
  set comp.funda(keep=gvkey datadate at curcd indfmt consol popsrc datafmt fyear
                 where=(datadate>='01jan1996'd and datadate<='30jun2006'd));
  if indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and upcase(curcd)='USD';
  if at>0;
run;
proc sql;
  create table out.assetdt as
  select e.event_id,max(f.datadate) as datadate format=date9.
  from out.exact_selected as e inner join out.asset0 as f
  on e.gvkey=f.gvkey and f.fyear=e.event_year-1 and f.datadate<e.event_date
  where e.income_decr=1
  group by e.event_id;
  create table out.assets as
  select e.event_id,f.at as prior_at,f.at/1000 as size_bil,f.datadate as asset_date format=date9.
  from out.exact_selected as e inner join out.assetdt as d
    on e.event_id=d.event_id
  inner join out.asset0 as f
    on e.gvkey=f.gvkey and f.datadate=d.datadate and f.fyear=e.event_year-1;
quit;

data out.perf0;
  set out.exact_selected(keep=event_id event_date permno income_decr);
  if income_decr=1;
  event_month=intnx('month',event_date,0,'b');
  format event_month date9.;
run;
proc sql;
  create table out.retwin as
  select e.event_id,e.event_month,s.date,s.ret,m.vwretd,
         intck('month',e.event_month,intnx('month',s.date,0,'b')) as moff
  from out.perf0 as e
  inner join msf.msf as s on e.permno=s.permno
  inner join msi.msi as m on s.date=m.date
  where calculated moff>=1 and calculated moff<=36;
quit;
data out.retwin;
  set out.retwin;
  if ret ne . and ret>-1 then lret=log(1+ret); else lret=.;
  if vwretd ne . and vwretd>-1 then lmkt=log(1+vwretd); else lmkt=.;
run;
proc sql;
  create table out.performance as
  select event_id,count(distinct date) as n_months,
         count(lret) as n_stock,count(lmkt) as n_market,
         sum(lret)-sum(lmkt) as performance
  from out.retwin group by event_id;
quit;
proc sql;
  create table out.event_primary as
  select e.*,a.prior_at,a.size_bil,a.asset_date,p.n_months,p.n_stock,p.n_market,p.performance
  from out.exact_selected as e
  left join out.assets as a on e.event_id=a.event_id
  left join out.performance as p on e.event_id=p.event_id
  where e.income_decr=1;
  title 'Primary event source and financial follow-up';
  select count(*) as direction_supported,
         sum(not missing(prior_at)) as prior_assets,
         sum(n_months=36 and n_stock=36 and n_market=36) as full_return_windows
  from out.event_primary;
quit;
data out.event_primary;
  set out.event_primary;
  cik_num=input(strip(cik),?? best32.);
  if not missing(prior_at) and prior_at>0 and not missing(change_ni)
    then magnitude=abs(change_ni)/(prior_at*1000000);
  else magnitude=.;
run;

proc sql;
  create table out.risk_all0 as
  select e.event_id,e.event_date,e.event_year,e.cik,e.permco,e.cusip6,
         r.year,r.rt_id,r.legacy_director_id,r.fullname,r.first_name,r.last_name,
         r.classification,r.audit_membership,r.age,r.dirsince,r.intercomp,
         r.employment_ceo,r.employment_cfo,r.employment_treasurer,r.prititle,r.othertitle,r.primary_employer,
         r.business_transaction,r.relative_yn,r.prof_services_yn,r.otherlink,r.year_of_termination,
         r.num_of_shares,r.votecref,r.outside_public_boards,r.legacy_pps_id
  from out.event_primary as e
  inner join risk.directors as r
    on r.year=e.event_year and strip(r.cusip)=e.cusip6;
quit;
data out.risk_all;
  set out.risk_all0;
  if missing(legacy_director_id) then delete;
  length name_key first_key last_key $80;
  name_key=upcase(compress(fullname,,'ka'));
  first_key=upcase(compress(cats(first_name,last_name),,'ka'));
  last_key=upcase(compress(cats(last_name,first_name),,'ka'));
  outside=.;
  if classification in ('E','L') then outside=0;
  else if classification='I' then do;
    outside=1;
    if not missing(intercomp) then outside=0;
    if business_transaction=1 or relative_yn=1 or prof_services_yn=1 or otherlink=1 then outside=0;
  end;
  audit_comm=audit_membership;
  if not missing(num_of_shares) and votecref>0 then dir_share=100*num_of_shares/votecref;
  else dir_share=.;
  tenure=event_year-dirsince;
  if tenure<0 then tenure=.;
  if age<=0 then age=.;
  termination_year=.;
  if 1000<=year_of_termination<=2100 then termination_year=year_of_termination;
  else if 0<=year_of_termination<=99 then termination_year=1900+year_of_termination;
  keep event_id event_date event_year cik permco cusip6 rt_id legacy_director_id
       fullname first_name last_name name_key first_key last_key classification
       outside audit_comm age dirsince tenure num_of_shares votecref dir_share
       business_transaction relative_yn prof_services_yn intercomp otherlink
       outside_public_boards legacy_pps_id year_of_termination termination_year employment_ceo employment_cfo employment_treasurer prititle othertitle primary_employer;
run;
proc sort data=out.risk_all out=out.risk_u nodupkey;
  by event_id legacy_director_id;
run;
proc sql;
  create table out.boardstat as
  select event_id,count(*) as board_size,
         sum(outside) as outside_n,count(outside) as outside_nobs,
         count(*) as board_n,
         count(num_of_shares) as shares_n,
         count(votecref) as votec_n,
         min(votecref) as votec_min,max(votecref) as votec_max,
         sum(num_of_shares) as board_shares
  from out.risk_u group by event_id;
quit;
data out.boardstat;
  set out.boardstat;
  if board_n>0 and outside_nobs=board_n then outsiders=outside_n/board_n;
  else outsiders=.;
  if shares_n=board_n and votec_n=board_n and votec_min=votec_max and votec_max>0
    then board_share=100*board_shares/votec_max;
  else board_share=.;
run;

data out.profile0;
  set bprof.na_wrds_company_profile(keep=boardid boardname cikcode orgtype);
  cik_num=input(strip(cikcode),?? best32.);
run;
proc sql;
  create table out.bmap0 as
  select e.event_id,count(distinct p.boardid) as n_boardid,min(p.boardid) as boardid,
         min(p.boardname) as boardname
  from out.event_primary as e left join out.profile0 as p
    on e.cik_num=p.cik_num
  group by e.event_id;
quit;
data out.bmap;
  set out.bmap0;
  if n_boardid=1;
run;
proc sql;
  title 'BoardEx company and director identity support';
  select count(*) as direction_supported,
         sum(n_boardid=1) as unique_boardid
  from out.bmap0;
  select count(distinct e.event_id) as event_companies_with_roles
  from out.event_primary as e inner join out.bmap as b on e.event_id=b.event_id
  inner join brole.na_wrds_org_composition as r on b.boardid=r.companyid;
quit;

data out.role_raw;
  set brole.na_wrds_org_composition(keep=companyid directorid directorname rolename seniority datestartrole dateendrole
      where=(datestartrole<='30jun2009'd and (missing(dateendrole) or dateendrole>='01jan1998'd)));
  length role_u seniority_u $100 name_key $80;
  role_u=upcase(strip(rolename));
  seniority_u=upcase(strip(seniority));
  name_key=upcase(compress(directorname,,'ka'));
  board_role=(index(role_u,'DIRECTOR')>0 or index(role_u,'CHAIR')>0 or
              index(role_u,'BOARD MEMBER')>0 or index(role_u,'NON-EXECUTIVE')>0 or
              index(seniority_u,'DIRECTOR')>0);
  ned_role=(index(role_u,'NON-EXECUTIVE')>0 or index(role_u,'INDEPENDENT')>0 or
            index(seniority_u,'NON-EXECUTIVE')>0 or index(seniority_u,'INDEPENDENT')>0 or
            index(seniority_u,'NED')>0);
  ceo_role=(index(role_u,'CEO')>0 or index(role_u,'CHIEF EXECUTIVE')>0);
  founder_role=(index(role_u,'FOUNDER')>0 or index(role_u,'FOUNDING FAMILY')>0);
run;
data out.bxprof0;
  set bprofdir.na_dir_profile_details(keep=directorid forename1 forename2 usualname surname suffixtitle dob dobflag);
  length profile_key $500 first_key usual_key surname_key middle_key suffix_key $100;
  profile_key=catx('|',upcase(strip(forename1)),upcase(strip(forename2)),upcase(strip(usualname)),
                   upcase(strip(surname)),upcase(strip(suffixtitle)),put(dob,yymmddn8.));
  first_key=upcase(compress(forename1,,'ka'));
  usual_key=upcase(compress(usualname,,'ka'));
  surname_key=upcase(compress(surname,,'ka'));
  middle_key=upcase(compress(forename2,,'ka'));
  suffix_key=upcase(compress(suffixtitle,,'ka'));
  first_init=substr(first_key,1,1);
  usual_init=substr(usual_key,1,1);
  middle_init=substr(middle_key,1,1);
run;
proc sql;
  create table out.bxprof as
  select directorid,count(distinct profile_key) as n_profiles,
         min(first_key) as first_key,min(usual_key) as usual_key,
         min(surname_key) as surname_key,min(middle_init) as middle_init,
         min(suffix_key) as suffix_key,min(dob) as dob format=date9.,
         min(dobflag) as dobflag
  from out.bxprof0 group by directorid;
quit;
data out.bxprof;
  set out.bxprof;
  first_init=substr(first_key,1,1);
  usual_init=substr(usual_key,1,1);
  if n_profiles ne 1 then call missing(first_key,usual_key,surname_key,middle_init,suffix_key,dob,first_init,usual_init);
run;
proc sql;
  create table out.risk_people as
  select r.*,e.follow_date,e.res_begin,e.res_end,e.duration,e.magnitude,
         e.prior_at,e.size_bil,e.performance,e.n_months,e.n_stock,e.n_market,
         e.change_ni,e.direction_source,b.boardid,b.boardname
  from out.risk_u as r
  inner join out.event_primary as e on r.event_id=e.event_id
  left join out.bmap as b on r.event_id=b.event_id
  where r.outside=1;
quit;
data out.risk_people;
  set out.risk_people;
  length surname_key first_init middle_init suffix_key $80;
  surname_key=upcase(compress(last_name,,'ka'));
  first_init=substr(upcase(compress(first_name,,'ka')),1,1);
  if countw(strip(first_name),' ')=2 then middle_init=substr(upcase(compress(scan(first_name,2,' '),,'ka')),1,1);
  else middle_init='';
  suffix_key=upcase(compress(scan(fullname,-1,' '),,'ka'));
  if suffix_key not in ('JR','SR','II','III','IV','V') then suffix_key='';
run;
proc sql;
  create table out.bxcand0 as
  select r.event_id,r.legacy_director_id as risk_id,r.boardid,
         q.directorid as bex_id,q.datestartrole,q.dateendrole,q.rolename,q.seniority,
         r.event_date,r.follow_date,r.res_begin,r.res_end,r.age as risk_age,
         r.first_key as risk_first_key,r.last_key as risk_last_key,r.name_key as risk_name_key,
         r.surname_key as risk_surname_key,r.first_init as risk_first_init,
         r.middle_init as risk_middle_init,r.suffix_key as risk_suffix_key,
         q.name_key as bex_name,p.first_key as bex_first_key,p.usual_key as bex_usual_key,
         p.surname_key as bex_surname_key,p.middle_init as bex_middle_init,p.suffix_key as bex_suffix_key,
         p.dob as bex_dob format=date9.,p.dobflag,
         case when r.first_key=q.name_key or r.last_key=q.name_key or r.name_key=q.name_key then 1 else 2 end as match_type,
         case when not missing(p.dob) then year(r.event_date)-year(p.dob)-
              (mdy(month(p.dob),day(p.dob),year(r.event_date))>r.event_date) else . end as bex_age
  from out.risk_people as r inner join out.role_raw as q
    on r.boardid=q.companyid
  left join out.bxprof as p on q.directorid=p.directorid
  where q.board_role=1 and not missing(q.datestartrole)
    and q.datestartrole<=r.event_date
    and (missing(q.dateendrole) or q.dateendrole>=r.event_date)
    and (r.first_key=q.name_key or r.last_key=q.name_key or r.name_key=q.name_key or
         (p.n_profiles=1 and r.surname_key=p.surname_key and
          (r.first_init=p.first_init or r.first_init=p.usual_init) and
          (missing(r.middle_init) or missing(p.middle_init) or r.middle_init=p.middle_init) and
          (missing(r.suffix_key) or missing(p.suffix_key) or r.suffix_key=p.suffix_key)));
quit;
data out.bxcand_all;
  set out.bxcand0;
  age_diff=abs(risk_age-bex_age);
  age_ok=(missing(risk_age) or missing(bex_age) or age_diff<=2);
run;
data out.bxcand;
  set out.bxcand_all;
  if age_ok;
run;
proc sql;
  title 'RiskMetrics to BoardEx candidate and collision diagnostics';
  select count(*) as candidate_rows,
         count(distinct cats(event_id,'|',risk_id)) as risk_people_with_candidates,
         count(distinct cats(event_id,'|',bex_id)) as candidate_bex_ids,
         sum(match_type=1) as exact_name_rows,
         sum(match_type=2) as canonical_rows,
         sum(not missing(age_diff) and age_diff>2) as age_conflict_rows
  from out.bxcand_all;
  create table out.bx_rn as
  select event_id,risk_id,count(distinct bex_id) as n_bex
  from out.bxcand group by event_id,risk_id;
  create table out.bx_nr as
  select event_id,bex_id,count(distinct risk_id) as n_risk
  from out.bxcand group by event_id,bex_id;
  title 'BoardEx identity collisions after the age screen';
  select count(*) as risk_event_pairs,
         sum(n_bex=1) as pairs_with_one_boardex_id,
         sum(n_bex>1) as pairs_with_multiple_boardex_ids
  from out.bx_rn;
  select count(*) as boardex_event_pairs,
         sum(n_risk=1) as ids_with_one_risk_person,
         sum(n_risk>1) as ids_with_multiple_risk_people
  from out.bx_nr;
  select count(distinct cats(event_id,'|',risk_id)) as age_conflict_people
  from out.bxcand_all where not age_ok;
quit;
proc sql;
  create table out.bxlink as
  select c.event_id,c.risk_id,c.bex_id,c.boardid,
         min(c.event_date) as event_date format=date9.,
         min(c.follow_date) as follow_date format=date9.,
         min(c.res_begin) as res_begin format=date9.,
         max(c.res_end) as res_end format=date9.
  from out.bxcand as c inner join out.bx_rn as a
    on c.event_id=a.event_id and c.risk_id=a.risk_id and a.n_bex=1
  inner join out.bx_nr as b
    on c.event_id=b.event_id and c.bex_id=b.bex_id and b.n_risk=1
  group by c.event_id,c.risk_id,c.bex_id,c.boardid;
quit;
proc sql;
  title 'RiskMetrics outside directors and one-to-one BoardEx links';
  select count(*) as risk_outside_rows,
         count(distinct event_id) as firms_with_outsiders
  from out.risk_people;
  select count(*) as unique_identity_links,
         count(distinct event_id) as companies_with_linked_directors
  from out.bxlink;
quit;
proc sql;
  create table out.role_intervals0 as
  select m.event_id,m.risk_id,m.bex_id,m.boardid,m.event_date,m.follow_date,m.res_begin,m.res_end,
         q.datestartrole as start_date format=date9.,q.dateendrole as end_date format=date9.
  from out.bxlink as m inner join out.role_raw as q
    on m.boardid=q.companyid and m.bex_id=q.directorid
  where q.board_role=1 and not missing(q.datestartrole)
    and q.datestartrole<=m.follow_date
    and (missing(q.dateendrole) or q.dateendrole>=min(m.res_begin,m.event_date));
quit;
data out.role_intervals;
  set out.role_intervals0;
  interval_end=coalesce(end_date,follow_date);
run;
proc sort data=out.role_intervals out=out.role_int_u nodupkey;
  by event_id risk_id bex_id start_date interval_end;
run;
proc sort data=out.role_int_u;
  by event_id risk_id start_date interval_end;
run;
data out.role_union;
  set out.role_int_u;
  by event_id risk_id;
  retain u_start u_end;
  if first.risk_id then do;
    u_start=start_date;
    u_end=interval_end;
  end;
  else if start_date<=u_end+1 then u_end=max(u_end,interval_end);
  else do;
    output;
    u_start=start_date;
    u_end=interval_end;
  end;
  if last.risk_id then output;
  keep event_id risk_id bex_id boardid event_date follow_date res_begin res_end u_start u_end;
run;
proc sql;
  create table out.rolesum as
  select event_id,risk_id,bex_id,boardid,
         min(case when u_start<=event_date and u_end>=event_date then u_start else . end) as active_start format=date9.,
         max(case when u_start<=event_date and u_end>=event_date then u_end else . end) as active_end format=date9.,
         min(follow_date) as follow_date format=date9.,
         sum(case when u_start<=res_end and u_end>=res_begin
                  then intck('qtr',max(u_start,res_begin),min(u_end,res_end))+1 else 0 end) as restqtr
  from out.role_union group by event_id,risk_id,bex_id,boardid;
quit;
data out.rolesum;
  set out.rolesum;
  if not missing(active_end) then departure=(active_end<follow_date);
  else departure=.;
run;
data out.risk_followyears;
  set out.event_primary(keep=event_id event_year permco);
  do follow_year=event_year+1 to event_year+3;
    year_start=mdy(1,1,follow_year);
    year_end=mdy(12,31,follow_year);
    output;
  end;
  format year_start year_end date9.;
run;
proc sql;
  create table out.risk_followcusips as
  select distinct y.event_id,y.event_year,y.follow_year,y.permco,
         substr(s.cusip,1,6) as follow_cusip6 length=6
  from out.risk_followyears as y inner join out.stnames as s
    on y.permco=s.permco and s.namedt<=y.year_end
   and coalesce(s.nameenddt,'31dec9999'd)>=y.year_start
  where not missing(s.cusip);
  create table out.risk_followrows as
  select c.event_id,c.event_year,c.follow_year,c.follow_cusip6,
         r.legacy_director_id,r.year_of_termination
  from out.risk_followcusips as c left join risk.directors as r
    on r.year=c.follow_year and strip(r.cusip)=c.follow_cusip6;
  create table out.risk_followcover as
  select event_id,follow_year,count(distinct legacy_director_id) as observed_ids
  from out.risk_followrows group by event_id,follow_year;
  create table out.risk_presence as
  select p.event_id,p.legacy_director_id,
         count(distinct case when f.legacy_director_id=p.legacy_director_id then f.follow_year else . end) as present_years
  from out.risk_people as p left join out.risk_followrows as f
    on p.event_id=f.event_id
  group by p.event_id,p.legacy_director_id;
  create table out.riskcover_summary as
  select event_id,count(distinct case when observed_ids>0 then follow_year else . end) as covered_years
  from out.risk_followcover group by event_id;
  create table out.riskdep0 as
  select p.event_id,p.legacy_director_id,p.event_year,p.termination_year,
         c.covered_years,h.present_years
  from out.risk_people as p
  left join out.riskcover_summary as c on p.event_id=c.event_id
  left join out.risk_presence as h on p.event_id=h.event_id and p.legacy_director_id=h.legacy_director_id;
quit;
data out.riskdep;
  set out.riskdep0;
  if covered_years=3 then risk_depart=(present_years<3);
  else if event_year<termination_year<=event_year+3 then risk_depart=1;
  else risk_depart=.;
run;
proc sql;
  title 'Observed RiskMetrics follow-up rosters';
  select count(*) as outside_directors,
         sum(covered_years=3) as full_three_year_rosters,
         sum(not missing(risk_depart)) as departure_outcomes,
         sum(risk_depart=1) as observed_departures
  from out.riskdep;
quit;

proc sql;
  create table out.ceo0 as
  select e.event_id,e.event_date,e.follow_date,b.boardid,
         q.directorid,q.datestartrole,q.dateendrole,q.rolename,q.founder_role
  from out.event_primary as e inner join out.bmap as b on e.event_id=b.event_id
  inner join out.role_raw as q on b.boardid=q.companyid
  where q.ceo_role=1 and not missing(q.datestartrole)
    and q.datestartrole<=e.event_date
    and (missing(q.dateendrole) or q.dateendrole>=e.event_date);
  create table out.ceosum as
  select event_id,min(datestartrole) as ceo_start format=date9.,
         max(founder_role) as ceo_founder,
         max(case when not missing(dateendrole) and dateendrole<follow_date then 1 else 0 end) as ceo_turnover
  from out.ceo0 group by event_id;
quit;
data out.risk_people;
  set out.risk_people;
  risk_title=upcase(cats(prititle,' ',othertitle));
  risk_primary_key=upcase(compress(primary_employer,,'ka'));
  board_name_key=upcase(compress(boardname,,'ka'));
run;
proc sql;
  create table out.emp_hist as
  select m.event_id,m.risk_id,m.bex_id,m.boardid,m.event_date,
         h.companyid,h.companyname,h.datestartrole,h.dateendrole,
         h.datestartroleflag,h.dateendroleflag,h.brdposition,h.rolename,
         h.orgtype,h.rowtype,h.ned,h.leadershipteam
  from out.bxlink as m inner join brole.na_wrds_dir_profile_emp as h
    on m.bex_id=h.directorid
  where h.datestartrole>'31dec1900'd and h.datestartrole<=m.event_date
    and (missing(h.dateendrole) or h.dateendrole<='31dec2099'd);
  create table out.emp_hist_follow as
  select m.event_id,m.risk_id,m.bex_id,m.boardid,m.event_date,m.follow_date,
         h.companyid,h.companyname,h.datestartrole,h.dateendrole,
         h.datestartroleflag,h.dateendroleflag,h.brdposition,h.rolename,
         h.orgtype,h.rowtype,h.ned,h.leadershipteam
  from out.bxlink as m inner join brole.na_wrds_dir_profile_emp as h
    on m.bex_id=h.directorid
  where h.datestartrole>'31dec1900'd and h.datestartrole<=m.follow_date;
quit;
data out.emp_hist_follow;
  set out.emp_hist_follow;
  start_year=year(datestartrole);
  end_year=year(dateendrole);
run;
data out.emp_hist;
  set out.emp_hist;
  length title_u $256;
  title_u=upcase(strip(rolename));
run;
proc sql;
  title 'BoardEx employment-date and outside-board role support';
  select count(*) as n_rows_through_follow_date,
         count(distinct cats(event_id,'|',risk_id)) as linked_people,
         sum(upcase(orgtype)='QUOTED') as quoted_rows,
         sum(upcase(ned)='YES') as ned_rows,
         sum(upcase(orgtype)='QUOTED' and upcase(ned)='YES') as quoted_ned_rows,
         sum(not missing(brdposition)) as brdposition_observed,
         sum(not missing(datestartroleflag)) as start_flag_observed,
         sum(not missing(dateendroleflag)) as end_flag_observed
  from out.emp_hist_follow;
  select strip(brdposition) as brdposition,upcase(orgtype) as orgtype,
         upcase(ned) as ned,count(*) as n_rows
  from out.emp_hist_follow
  where not missing(brdposition)
  group by brdposition,orgtype,ned
  order by n_rows desc;
quit;
proc freq data=out.emp_hist_follow;
  title 'BoardEx date-disclosure flags and role codes';
  tables datestartroleflag dateendroleflag start_year end_year rowtype orgtype ned leadershipteam / missing;
run;
proc means data=out.emp_hist_follow min max n nmiss;
  title 'BoardEx linked employment date range diagnostics';
  var datestartrole dateendrole;
run;
data out.emp_panel0;
  set out.emp_hist_follow;
  do panel=0,3;
    if panel=0 then panel_date=event_date;
    else panel_date=follow_date;
    active_job=(not missing(datestartrole) and year(datestartrole)>1900 and
                datestartrole<=panel_date and
                (missing(dateendrole) or
                 (dateendrole>=panel_date and dateendrole<='31dec2099'd)));
    active_job_open_sens=(not missing(datestartrole) and year(datestartrole)>1900 and
                          datestartrole<=panel_date and year(dateendrole)=9999);
    if active_job or active_job_open_sens then do;
      active_job_sens=(active_job or active_job_open_sens);
      other_quoted_ned=(active_job and upcase(orgtype)='QUOTED' and upcase(ned)='YES' and
                        upcase(brdposition) in ('YES','OUTSIDE') and companyid ne boardid);
      other_quoted_ned_sens=(active_job_sens and upcase(orgtype)='QUOTED' and
                             upcase(ned)='YES' and upcase(brdposition) in ('YES','OUTSIDE') and
                             companyid ne boardid);
      output;
    end;
  end;
  keep event_id risk_id boardid panel companyid active_job active_job_open_sens active_job_sens
       other_quoted_ned other_quoted_ned_sens;
run;
proc sql;
  create table out.emp_panel as
  select event_id,risk_id,panel,sum(active_job) as active_jobs,
         sum(active_job_sens) as active_jobs_open_sens,
         count(distinct case when other_quoted_ned=1 then companyid else . end) as other_quoted_ned,
         count(distinct case when other_quoted_ned_sens=1 then companyid else . end) as other_quoted_ned_sens
  from out.emp_panel0 group by event_id,risk_id,panel;
  create table out.emploss0 as
  select m.event_id,m.risk_id,
         max(case when p.panel=0 then p.active_jobs else . end) as active_jobs0,
         max(case when p.panel=0 then p.other_quoted_ned else . end) as other_ned0,
         max(case when p.panel=3 then p.active_jobs else . end) as active_jobs3,
         max(case when p.panel=3 then p.other_quoted_ned else . end) as other_ned3,
         max(case when p.panel=0 then p.active_jobs_open_sens else . end) as active_jobs0_open_sens,
         max(case when p.panel=0 then p.other_quoted_ned_sens else . end) as other_ned0_open_sens,
         max(case when p.panel=3 then p.active_jobs_open_sens else . end) as active_jobs3_open_sens,
         max(case when p.panel=3 then p.other_quoted_ned_sens else . end) as other_ned3_open_sens
  from out.bxlink as m left join out.emp_panel as p
    on m.event_id=p.event_id and m.risk_id=p.risk_id
  group by m.event_id,m.risk_id;
quit;
data out.emploss;
  set out.emploss0;
  if active_jobs0>0 and active_jobs3>0 then other_loss=other_ned0-other_ned3;
  else other_loss=.;
  if active_jobs0_open_sens>0 and active_jobs3_open_sens>0 then
    other_loss_open_sens=other_ned0_open_sens-other_ned3_open_sens;
  else other_loss_open_sens=.;
run;
proc sql;
  title 'Employment-history other-board outcome support';
  select count(*) as linked_people,
         sum(active_jobs0>0) as event_date_job_coverage,
         sum(active_jobs3>0) as follow_date_job_coverage,
         sum(not missing(other_loss)) as supported_loss_outcomes,
         sum(not missing(other_loss) and other_loss>0) as net_seat_losses,
         sum(not missing(other_loss) and other_loss=0) as no_net_seat_loss,
         sum(not missing(other_loss) and other_loss<0) as net_seat_gains,
         sum(not missing(other_loss_open_sens)) as open_end_sensitivity_outcomes
  from out.emploss;
  select count(*) as open_end_sensitivity_outcomes,
         sum(other_loss_open_sens>0) as open_end_sensitivity_losses,
         sum(other_loss_open_sens=0) as open_end_sensitivity_zero,
         sum(other_loss_open_sens<0) as open_end_sensitivity_gains
  from out.emploss where not missing(other_loss_open_sens);
quit;
proc sql;
  create table out.finexp0 as
  select r.event_id,r.legacy_director_id as risk_id,
         max(case when r.employment_cfo=1 or r.employment_treasurer=1 or
                       index(r.risk_title,'CFO')>0 or index(r.risk_title,'CHIEF FINANCIAL')>0 or
                       index(r.risk_title,'CONTROLLER')>0 or index(r.risk_title,'CHIEF ACCOUNTING')>0 or
                       index(r.risk_title,'ACCOUNTANT')>0 or index(r.risk_title,'AUDITOR')>0 or
                       index(r.risk_title,'CPA')>0 or index(r.risk_title,'TREASURER')>0 or
                       index(r.risk_title,'FINANCE')>0 or index(r.risk_title,'FINANCIAL')>0 then 1 else 0 end) as risk_fin,
         max(case when index(h.title_u,'CFO')>0 or
                       index(h.title_u,'CHIEF FINANCIAL')>0 or
                       index(h.title_u,'CONTROLLER')>0 or
                       index(h.title_u,'CHIEF ACCOUNTING')>0 or
                       index(h.title_u,'ACCOUNTANT')>0 or
                       index(h.title_u,'AUDITOR')>0 or
                       index(h.title_u,'CPA')>0 or
                       index(h.title_u,'TREASURER')>0 or
                       index(h.title_u,'FINANCE')>0 or
                       index(h.title_u,'FINANCIAL')>0 then 1 else 0 end) as history_fin,
         count(h.companyname) as n_history,
         max(case when not missing(r.prititle) or not missing(r.othertitle) or
                           not missing(r.employment_cfo) or not missing(r.employment_treasurer) then 1 else 0 end) as risk_support,
         max(r.employment_ceo) as employment_ceo
  from out.risk_people as r left join out.emp_hist as h
    on r.event_id=h.event_id and r.legacy_director_id=h.risk_id
  group by r.event_id,r.legacy_director_id;
  create table out.otherceo0 as
  select r.event_id,r.legacy_director_id as risk_id,
         max(case when h.companyid ne r.boardid and upcase(h.orgtype)='QUOTED' and
                       not missing(h.datestartrole) and h.datestartrole<=r.event_date and
                       (missing(h.dateendrole) or h.dateendrole>=r.event_date) and
                       upcase(h.ned)='NO' and
                       (prxmatch('/(^|[^A-Z])CEO([^A-Z]|$)/',h.title_u)>0 or
                        index(h.title_u,'CHIEF EXECUTIVE')>0)
                  then 1 else 0 end) as bx_other_ceo,
         max(case when h.companyid ne r.boardid and upcase(h.orgtype)='QUOTED' and
                       not missing(h.datestartrole) and h.datestartrole<=r.event_date and
                       (missing(h.dateendrole) or h.dateendrole>=r.event_date) and
                       upcase(compress(h.companyname,,'ka'))=r.risk_primary_key and
                       r.employment_ceo=1 then 1 else 0 end) as risk_other_ceo,
         max(case when h.companyid ne r.boardid and upcase(h.orgtype)='QUOTED' and
                       not missing(h.datestartrole) and h.datestartrole<=r.event_date and
                       (missing(h.dateendrole) or h.dateendrole>=r.event_date) then 1 else 0 end) as has_public_employment
  from out.risk_people as r left join out.emp_hist as h
    on r.event_id=h.event_id and r.legacy_director_id=h.risk_id
  group by r.event_id,r.legacy_director_id;
quit;
data out.finexp;
  merge out.finexp0 out.otherceo0;
  by event_id risk_id;
  if max(risk_fin,history_fin)=1 then fin_expert=1;
  else if risk_support=1 or n_history>0 then fin_expert=0;
  else fin_expert=.;
  if max(bx_other_ceo,risk_other_ceo)=1 then other_ceo=1;
  else if employment_ceo=0 or has_public_employment=1 then other_ceo=0;
  else other_ceo=.;
run;
data out.netrole;
  set bnet.na_wrds_company_networks(keep=boardid companyid directorid conncompanyorgtype
       overlapyearstart_int overlapyearend_int role roleedflag roleboardposition
       where=(overlapyearstart_int<=2009 and
              (missing(overlapyearend_int) or overlapyearend_int>=1998)));
  length role_u roleboard_u $100;
  role_u=upcase(strip(role));
  roleboard_u=upcase(strip(vvaluex('ROLEBOARDPOSITION')));
  boardpos=(index(role_u,'(BRD)')>0 or index(role_u,'DIRECTOR')>0 or index(role_u,'CHAIR')>0 or
            index(roleboard_u,'DIRECTOR')>0 or index(roleboard_u,'CHAIR')>0);
  execpos=(upcase(roleedflag)='ED' or
           (index(role_u,'EXECUTIVE')>0 and index(role_u,'NON-EXECUTIVE')=0) or
           index(role_u,'CEO')>0 or index(role_u,'CFO')>0 or index(role_u,'PRESIDENT')>0 or
           index(role_u,'CHIEF EXECUTIVE')>0);
  outside_pos=(boardpos=1 and execpos=0 and
               (upcase(roleedflag)='SD' or index(role_u,'NON-EXECUTIVE')>0 or
                index(role_u,'INDEPENDENT DIRECTOR')>0 or index(roleboard_u,'SD')>0));
  is_ceo=(index(role_u,'CEO')>0 or index(role_u,'CHIEF EXECUTIVE')>0);
run;
proc sql;
  create table out.netcand as
  select m.event_id,m.risk_id,m.bex_id,m.boardid as target_id,
         e.event_year,n.companyid,n.conncompanyorgtype,n.role,n.roleedflag,
         n.overlapyearstart_int,n.overlapyearend_int,n.outside_pos,n.is_ceo
  from out.bxlink as m inner join out.event_primary as e on m.event_id=e.event_id
  inner join out.netrole as n on m.bex_id=n.directorid and m.boardid=n.boardid
  where n.overlapyearstart_int<=e.event_year+3
    and coalesce(n.overlapyearend_int,2009)>=e.event_year;
quit;
data out.netpanel0;
  set out.netcand;
  do panel=0 to 3 by 3;
    year=event_year+panel;
    if overlapyearstart_int<=year and coalesce(overlapyearend_int,2009)>=year then output;
  end;
  keep event_id risk_id panel companyid target_id conncompanyorgtype role roleedflag outside_pos is_ceo;
run;
proc sql;
  create table out.netpanel as
  select event_id,risk_id,panel,count(*) as net_n,
         count(distinct case when upcase(conncompanyorgtype)='QUOTED' and companyid ne target_id and outside_pos=1 then companyid else . end) as other_dirs,
         max(case when upcase(conncompanyorgtype)='QUOTED' and companyid ne target_id and is_ceo=1 then 1 else 0 end) as other_ceo
  from out.netpanel0 group by event_id,risk_id,panel;
  create table out.netwide0 as
  select m.event_id,m.risk_id,
         max(case when p.panel=0 then p.net_n else . end) as net0,
         max(case when p.panel=0 then p.other_dirs else . end) as dirs0,
         max(case when p.panel=0 then p.other_ceo else . end) as ceo0,
         max(case when p.panel=3 then p.net_n else . end) as net3,
         max(case when p.panel=3 then p.other_dirs else . end) as dirs3
  from out.bxlink as m left join out.netpanel as p
    on m.event_id=p.event_id and m.risk_id=p.risk_id
  group by m.event_id,m.risk_id;
quit;
data out.netwide;
  set out.netwide0;
  if net0>0 then do; other_dirs=dirs0; other_ceo=ceo0; end;
  else call missing(other_dirs,other_ceo);
  if net0>0 and net3>0 then network_loss=dirs0-dirs3;
  else network_loss=.;
run;
proc sql;
  title 'Employment and network other-board outcome comparison support';
  select count(*) as linked_people,
         sum(not missing(l.other_loss)) as employment_loss_outcomes,
         sum(not missing(n.network_loss)) as network_loss_outcomes,
         sum(not missing(l.other_loss) and not missing(n.network_loss)) as both_measures
  from out.bxlink as m left join out.emploss as l
    on m.event_id=l.event_id and m.risk_id=l.risk_id
  left join out.netwide as n on m.event_id=n.event_id and m.risk_id=n.risk_id;
quit;

proc sql;
  create table out.trade_all0 as
  select e.event_id,e.res_begin,e.res_end,e.cusip8,
         t.personid,t.owner,t.cusip6,t.cusip2,t.dcn,t.seqnum,t.amend,
         t.fdate,t.trandate,t.trandate_ar,t.trancode,t.trancode_ar,
         t.acqdisp,t.acqdisp_ar,t.formtype,t.shares,t.sharesheld,
         t.shares_adj,t.sharesheld_adj
  from out.event_primary as e inner join tfn.table1 as t
    on cats(strip(t.cusip6),strip(t.cusip2))=e.cusip8;
quit;
data out.trade_withkey out.trade_missingkey;
  set out.trade_all0;
  if not missing(dcn) and not missing(seqnum) then output out.trade_withkey;
  else output out.trade_missingkey;
run;
proc sort data=out.trade_withkey out=out.tradekey_nodup nodupkey;
  by event_id dcn seqnum;
run;
data out.trade_all;
  set out.tradekey_nodup out.trade_missingkey;
  length owner_key $80 trade_code $4;
  owner_key=upcase(compress(owner,,'ka'));
  trade_code=upcase(strip(trancode));
run;
proc sql;
  title 'TFN source transaction codes and amendment support';
  select count(*) as matched_issuer_records,
         sum(missing(dcn) or missing(seqnum)) as missing_transaction_key_rows,
         sum(upcase(amend)='A') as amended_rows,
         sum(trade_code='S') as sales_code_rows,
         sum(trade_code='P') as purchase_code_rows,
         sum(trade_code not in ('S','P')) as non_purchase_sale_codes
  from out.trade_all;
  create table out.trade_signatures as
  select t.event_id,t.personid,t.trandate,t.trade_code,t.shares_adj,
         count(*) as n_records,
         count(distinct cats(t.dcn,'|',put(t.seqnum,best32.))) as n_transaction_keys,
         sum(upcase(t.amend)='A') as n_amended
  from out.trade_all as t
  where not missing(t.trandate) and not missing(t.dcn) and not missing(t.seqnum)
  group by t.event_id,t.personid,t.trandate,t.trade_code,t.shares_adj;
  title 'Repeated TFN date/code/share signatures retained by DCN and SEQNUM';
  select count(*) as signature_groups,
         sum(n_records>1) as repeated_signature_groups,
         sum(n_records>1 and n_transaction_keys>1) as distinct_key_repeats,
         sum(n_records>1 and n_amended>0) as amended_repeats
  from out.trade_signatures;
  create table out.tfn_candidate as
  select distinct r.event_id,r.legacy_director_id as risk_id,t.personid
  from out.risk_people as r inner join out.trade_all as t
    on r.event_id=t.event_id
   and (r.first_key=t.owner_key or r.last_key=t.owner_key or r.name_key=t.owner_key)
  where not missing(t.personid);
  create table out.tfn_rn as
  select event_id,risk_id,count(distinct personid) as n_personid
  from out.tfn_candidate group by event_id,risk_id;
  create table out.tfn_nr as
  select event_id,personid,count(distinct risk_id) as n_risk
  from out.tfn_candidate group by event_id,personid;
  create table out.tfn_link as
  select distinct c.event_id,c.risk_id,c.personid
  from out.tfn_candidate as c inner join out.tfn_rn as r
    on c.event_id=r.event_id and c.risk_id=r.risk_id and r.n_personid=1
  inner join out.tfn_nr as p
    on c.event_id=p.event_id and c.personid=p.personid and p.n_risk=1;
  title 'TFN owner identity collision and exclusion support';
  select count(*) as candidate_person_links,
         sum(n_personid>1) as risk_multi_tfn_ids,
         sum(n_personid=1) as risk_single_tfn_ids
  from out.tfn_rn;
  select count(*) as candidate_tfn_people,
         sum(n_risk>1) as tfn_multi_risk_ids,
         sum(n_risk=1) as tfn_single_risk_ids
  from out.tfn_nr;
  create table out.tfn_issuer_support as
  select event_id,
         sum(case when not missing(trandate) and trandate>=res_begin and trandate<=res_end then 1 else 0 end) as issuer_in_window_rows,
         sum(case when not missing(trandate) and trandate>=res_begin and trandate<=res_end and trade_code in ('S','P') then 1 else 0 end) as issuer_in_window_ps_rows
  from out.trade_all group by event_id;
  create table out.tfn_person0 as
  select l.event_id,l.risk_id,l.personid,
         sum(case when not missing(t.trandate) and t.trandate<e.res_begin then 1 else 0 end) as owner_pre_rows,
         sum(case when not missing(t.trandate) and t.trandate>e.res_end then 1 else 0 end) as owner_post_rows,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end then 1 else 0 end) as owner_in_window_rows,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code='S' then 1 else 0 end) as sale_rows,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code='P' then 1 else 0 end) as purchase_rows,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code in ('F','G','A','M') then 1 else 0 end) as nonps_rows,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code not in ('S','P','F','G','A','M') then 1 else 0 end) as unclassified_rows,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code in ('S','P') and missing(t.shares_adj) then 1 else 0 end) as ps_missing_amounts,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code in ('F','G','A','M') and missing(t.shares_adj) then 1 else 0 end) as nonps_missing_amounts,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code='S' and not missing(t.shares_adj) then abs(t.shares_adj) else 0 end) as shares_sold,
         sum(case when not missing(t.trandate) and t.trandate>=e.res_begin and t.trandate<=e.res_end and t.trade_code='P' and not missing(t.shares_adj) then abs(t.shares_adj) else 0 end) as shares_purchased
  from out.tfn_link as l inner join out.event_primary as e
    on l.event_id=e.event_id
  left join out.trade_all as t
    on l.event_id=t.event_id and l.personid=t.personid
  group by l.event_id,l.risk_id,l.personid;
  create table out.seller0 as
  select p.*,s.issuer_in_window_rows,s.issuer_in_window_ps_rows
  from out.tfn_person0 as p left join out.tfn_issuer_support as s
    on p.event_id=s.event_id;
quit;
data out.seller;
  set out.seller0;
  length zero_source $32;
  if sale_rows+purchase_rows>0 and ps_missing_amounts=0 then do;
    dir_seller=(shares_sold>shares_purchased);
    dir_seller_alt=dir_seller;
    zero_source='IN_WINDOW_PS';
  end;
  else if sale_rows+purchase_rows=0 and unclassified_rows=0 and nonps_missing_amounts=0 and
          owner_pre_rows>0 and owner_post_rows>0 and issuer_in_window_rows>0 then do;
    dir_seller=0;
    zero_source='PRE_POST_OWNER_AND_ISSUER';
    dir_seller_alt=0;
  end;
  else do;
    dir_seller=.;
    if sale_rows+purchase_rows=0 and nonps_rows>0 and unclassified_rows=0 and
       nonps_missing_amounts=0 and issuer_in_window_rows>0 then do;
      dir_seller_alt=0;
      zero_source='IN_WINDOW_NON_PS_ONLY_ALT';
    end;
    else do;
      dir_seller_alt=.;
      zero_source='UNSUPPORTED';
    end;
  end;
run;
proc sql;
  create table out.code8_rows as
  select s.event_id,s.risk_id,s.personid,t.owner,t.dcn,t.seqnum,t.amend,
         t.formtype,t.trancode,t.trancode_ar,t.acqdisp,t.acqdisp_ar,
         t.shares,t.sharesheld,t.shares_adj,t.sharesheld_adj,t.trandate
  from out.seller as s inner join out.event_primary as e on s.event_id=e.event_id
  inner join out.trade_all as t on s.event_id=t.event_id and s.personid=t.personid
  where missing(s.dir_seller) and t.trandate>=e.res_begin and t.trandate<=e.res_end
    and t.trade_code='8';
  create table out.code8_owner as
  select s.event_id,s.risk_id,s.personid,s.owner_pre_rows,s.owner_post_rows,
         s.owner_in_window_rows,s.sale_rows,s.purchase_rows,s.nonps_rows,
         s.unclassified_rows,s.ps_missing_amounts,
         count(*) as code8_rows,
         sum(not missing(c.formtype)) as formtype_observed_rows,
         sum(c.formtype in ('3','4','5')) as formtype_345_rows,
         sum(missing(c.trancode_ar)) as blank_trancode_ar_rows,
         sum(missing(c.acqdisp)) as blank_acqdisp_rows,
         sum(missing(c.acqdisp_ar)) as blank_acqdisp_ar_rows,
         sum(not missing(c.shares)) as reported_shares_rows,
         sum(not missing(c.sharesheld)) as resulting_holdings_rows,
         sum(not missing(c.shares_adj)) as adjusted_trade_shares_rows,
         sum(not missing(c.sharesheld_adj)) as adjusted_holdings_rows,
         sum(upcase(c.amend)='A') as amended_code8_rows
  from out.seller as s inner join out.code8_rows as c
    on s.event_id=c.event_id and s.risk_id=c.risk_id and s.personid=c.personid
  group by s.event_id,s.risk_id,s.personid,s.owner_pre_rows,s.owner_post_rows,
           s.owner_in_window_rows,s.sale_rows,s.purchase_rows,s.nonps_rows,
           s.unclassified_rows,s.ps_missing_amounts;
  title 'Unsupported linked owners with in-window TRANCODE 8 records';
  select count(*) as owner_events,count(*) as owner_person_links,
         sum(code8_rows) as code8_rows,
         sum(owner_pre_rows>0 and owner_post_rows>0) as owners_with_pre_post,
         sum(sale_rows+purchase_rows=0 and nonps_rows=0 and unclassified_rows=code8_rows) as code8_only_owners,
         sum(sale_rows+purchase_rows=0 and unclassified_rows=code8_rows) as no_ps_with_only_code8_unknown,
         sum(sale_rows+purchase_rows=0 and unclassified_rows=code8_rows and
             owner_pre_rows>0 and owner_post_rows>0) as corroborated_no_ps,
         sum(formtype_observed_rows>0) as formtype_observed_owners,
         sum(formtype_345_rows=code8_rows) as forms_345_only_owners,
         sum(blank_trancode_ar_rows=code8_rows and blank_acqdisp_rows=code8_rows and
             blank_acqdisp_ar_rows=code8_rows) as blank_disposition_owners,
         sum(resulting_holdings_rows>0) as holdings_observed_owners,
         sum(adjusted_holdings_rows>0) as adjhold_owners
  from out.code8_owner;
  title 'Code-8 field evidence by reported form and source flags';
  select formtype,trancode_ar,acqdisp,acqdisp_ar,count(*) as rows,
         count(distinct cats(event_id,'|',risk_id)) as owner_events,
         sum(not missing(shares)) as reported_shares,
         sum(not missing(sharesheld)) as resulting_holdings,
         sum(not missing(shares_adj)) as adjusted_trade_shares,
         sum(not missing(sharesheld_adj)) as adjusted_holdings,
         sum(upcase(amend)='A') as amended_rows
  from out.code8_rows
  group by formtype,trancode_ar,acqdisp,acqdisp_ar
  order by rows desc;
quit;
proc sort data=out.seller; by event_id risk_id personid; run;
proc sort data=out.code8_owner; by event_id risk_id personid; run;
data out.seller;
  merge out.seller(in=base) out.code8_owner;
  by event_id risk_id personid;
  if base;
  dir_seller_strict=dir_seller;
  if missing(dir_seller) and owner_pre_rows>0 and owner_post_rows>0 and
     issuer_in_window_rows>0 and sale_rows+purchase_rows=0 and
     unclassified_rows=code8_rows and nonps_missing_amounts=0 and
     adjusted_trade_shares_rows=0 and reported_shares_rows=0 and
     resulting_holdings_rows=code8_rows and adjusted_holdings_rows=code8_rows and
     formtype_observed_rows=code8_rows and formtype_345_rows=code8_rows and
     blank_trancode_ar_rows=code8_rows and blank_acqdisp_rows=code8_rows and
     blank_acqdisp_ar_rows=code8_rows then do;
    dir_seller=0;
    dir_seller_alt=0;
    zero_source='PREPOST_CODE8_BALANCE';
  end;
run;
proc sql;
  title 'TFN seller status and supported no-trade alternatives';
  select count(*) as unique_owner_links,
         sum(not missing(dir_seller_strict)) as strict_supported_status,
         sum(not missing(dir_seller)) as primary_supported_status,
         sum(dir_seller=1) as net_sellers,
         sum(dir_seller=0) as supported_non_sellers,
         sum(zero_source='PREPOST_CODE8_BALANCE') as code8_balance_non_sellers,
         sum(not missing(dir_seller_alt)) as alternative_supported_status,
         sum(dir_seller_alt=0 and zero_source='IN_WINDOW_NON_PS_ONLY_ALT') as nonps_only_alternative_zeros,
         sum(sale_rows+purchase_rows>0) as observed_ps_owners,
         sum(nonps_rows>0) as observed_nonps_owners,
         sum(unclassified_rows>0) as unclassified_in_window_owners,
         sum(ps_missing_amounts>0 or nonps_missing_amounts>0) as missing_adjusted_share_owners
  from out.seller;
  select zero_source,count(*) as owner_links
  from out.seller group by zero_source order by zero_source;
quit;
proc freq data=out.trade_all;
  title 'TFN transaction codes and amendment indicators';
  tables trade_code trancode_ar acqdisp acqdisp_ar amend / missing;
run;
proc contents data=tfn.table1 varnum;
  title 'TFN TABLE1 field catalog for code-8 balance-only coverage review';
run;
proc sql;
  title 'Director identity, follow-up, network, and transaction attrition';
  select count(*) as risk_outsiders,
         count(distinct event_id) as event_companies
  from out.risk_people;
  select count(*) as boardex_linked_directors,
         count(distinct event_id) as linked_companies
  from out.bxlink;
  select count(*) as supported_dir_seller_directors,
         count(distinct event_id) as supported_dir_seller_companies
  from out.seller where not missing(dir_seller);
quit;

proc sql;
  create table out.director0 as
  select r.event_id,r.permco as company_id,r.legacy_director_id as director_id,
         r.event_year,r.event_date,r.audit_comm,r.age,r.tenure,r.dir_share,
         e.duration,e.magnitude,e.res_begin,e.res_end,e.size_bil,e.performance,
         b.board_size,b.board_share,b.outsiders,
         c.ceo_turnover,c.ceo_founder,
         coalesce(d.risk_depart,s.departure) as departure,
         s.restqtr,
         f.fin_expert,
         r.outside_public_boards as other_dirs,
         f.other_ceo,l.other_loss,n.network_loss,
         v.dir_seller,v.dir_seller_strict,
         case when not missing(s.active_start) and not missing(c.ceo_start)
              then (s.active_start>c.ceo_start) else . end as dir_after
  from out.risk_people as r
  inner join out.event_primary as e on r.event_id=e.event_id
  left join out.boardstat as b on r.event_id=b.event_id
  left join out.ceosum as c on r.event_id=c.event_id
  left join out.rolesum as s on r.event_id=s.event_id and r.legacy_director_id=s.risk_id
  left join out.riskdep as d on r.event_id=d.event_id and r.legacy_director_id=d.legacy_director_id
  left join out.finexp as f on r.event_id=f.event_id and r.legacy_director_id=f.risk_id
  left join out.emploss as l on r.event_id=l.event_id and r.legacy_director_id=l.risk_id
  left join out.netwide as n on r.event_id=n.event_id and r.legacy_director_id=n.risk_id
  left join out.seller as v on r.event_id=v.event_id and r.legacy_director_id=v.risk_id
  where e.n_months=36 and e.n_stock=36 and e.n_market=36 and not missing(e.size_bil);
quit;
data out.director_elig;
  set out.director0;
  eligible_t6_m1=(nmiss(departure,audit_comm,duration,performance,size_bil,ceo_turnover,board_size,
    board_share,outsiders,ceo_founder,age,tenure,dir_share,other_ceo,other_dirs,fin_expert,dir_after,dir_seller)=0);
  eligible_t6_m2=(nmiss(departure,audit_comm,magnitude,performance,size_bil,ceo_turnover,board_size,
    board_share,outsiders,ceo_founder,age,tenure,dir_share,other_ceo,other_dirs,fin_expert,dir_after,dir_seller)=0);
  eligible_t6_m3=(nmiss(departure,audit_comm,restqtr,performance,size_bil,ceo_turnover,board_size,
    board_share,outsiders,ceo_founder,age,tenure,dir_share,other_ceo,other_dirs,fin_expert,dir_after,dir_seller)=0);
  eligible_t9_m1=(nmiss(other_loss,audit_comm,duration,performance,size_bil,age,tenure,
    other_ceo,other_dirs,fin_expert,departure,dir_seller)=0);
  eligible_t9_m2=(nmiss(other_loss,audit_comm,magnitude,performance,size_bil,age,tenure,
    other_ceo,other_dirs,fin_expert,departure,dir_seller)=0);
  eligible_t9_m3=(nmiss(other_loss,audit_comm,restqtr,performance,size_bil,age,tenure,
    other_ceo,other_dirs,fin_expert,departure,dir_seller)=0);
  eligible_t6_m1_strict=(nmiss(departure,audit_comm,duration,performance,size_bil,ceo_turnover,board_size,
    board_share,outsiders,ceo_founder,age,tenure,dir_share,other_ceo,other_dirs,fin_expert,dir_after,dir_seller_strict)=0);
  eligible_t6_m2_strict=(nmiss(departure,audit_comm,magnitude,performance,size_bil,ceo_turnover,board_size,
    board_share,outsiders,ceo_founder,age,tenure,dir_share,other_ceo,other_dirs,fin_expert,dir_after,dir_seller_strict)=0);
  eligible_t6_m3_strict=(nmiss(departure,audit_comm,restqtr,performance,size_bil,ceo_turnover,board_size,
    board_share,outsiders,ceo_founder,age,tenure,dir_share,other_ceo,other_dirs,fin_expert,dir_after,dir_seller_strict)=0);
  eligible_t9_m1_strict=(nmiss(other_loss,audit_comm,duration,performance,size_bil,age,tenure,
    other_ceo,other_dirs,fin_expert,departure,dir_seller_strict)=0);
  eligible_t9_m2_strict=(nmiss(other_loss,audit_comm,magnitude,performance,size_bil,age,tenure,
    other_ceo,other_dirs,fin_expert,departure,dir_seller_strict)=0);
  eligible_t9_m3_strict=(nmiss(other_loss,audit_comm,restqtr,performance,size_bil,age,tenure,
    other_ceo,other_dirs,fin_expert,departure,dir_seller_strict)=0);
  eligible_common=(eligible_t6_m1 and eligible_t6_m2 and eligible_t6_m3 and
                   eligible_t9_m1 and eligible_t9_m2 and eligible_t9_m3);
  eligible_common_strict=(eligible_t6_m1_strict and eligible_t6_m2_strict and eligible_t6_m3_strict and
                          eligible_t9_m1_strict and eligible_t9_m2_strict and eligible_t9_m3_strict);
  eligible_any=(max(eligible_t6_m1,eligible_t6_m2,eligible_t6_m3,
                    eligible_t9_m1,eligible_t9_m2,eligible_t9_m3)=1);
  label company_id='Restating company (CRSP PERMCO)'
        director_id='RiskMetrics director ID'
        departure='Leaves restating-company board within three years'
        other_loss='Net number of other public outside board positions lost'
        network_loss='Network-based other-board loss diagnostic'
        audit_comm='Audit committee member'
        duration='Restated quarters'
        magnitude='Absolute recorded cumulative income change / prior-year assets'
        restqtr='Quarters served during misstatement period'
        performance='Three-year continuously compounded stock return less CRSP VW return'
        size_bil='Prior fiscal-year total assets, billions of dollars'
        ceo_turnover='Restating-company CEO changes within three years'
        board_size='Directors on restating-company board'
        board_share='Board share ownership, percent'
        outsiders='Outside directors / board size'
        ceo_founder='Founder CEO role label (family status unavailable)'
        age='Director age at restatement year'
        tenure='Years on restating-company board'
        dir_share='Director share ownership, percent'
        dir_seller_strict='Strict seller status excluding code-8 balance rows'
        other_ceo='CEO of another quoted company'
        other_dirs='RiskMetrics other major public-company boards'
        fin_expert='Accounting/finance functional-experience proxy'
        dir_after='Director joined after restating-company CEO'
        dir_seller='Net seller in restated-period stock trades';
run;
data out.reg_sample;
  set out.director_elig;
  if eligible_any=1;
run;
proc sort data=out.reg_sample nodupkey;
  by event_id director_id;
run;
proc sql;
  title 'Fit-specific and common-support attrition from full-return and asset support';
  select count(*) as full_return_asset_directors,
         sum(eligible_any) as union_directors,
         count(distinct case when eligible_any=1 then company_id else . end) as union_firms,
         sum(eligible_t6_m1) as table6_model1,
         sum(eligible_t6_m2) as table6_model2,
         sum(eligible_t6_m3) as table6_model3,
         sum(eligible_t9_m1) as table9_model1,
         sum(eligible_t9_m2) as table9_model2,
         sum(eligible_t9_m3) as table9_model3,
         sum(eligible_common) as six_fit_common_support
  from out.director_elig;
  select event_year,count(*) as union_directors,
         sum(eligible_t6_m1) as table6_model1,
         sum(eligible_t6_m2) as table6_model2,
         sum(eligible_t6_m3) as table6_model3,
         sum(eligible_t9_m1) as table9_model1,
         sum(eligible_t9_m2) as table9_model2,
         sum(eligible_t9_m3) as table9_model3,
         sum(eligible_common) as common_support
  from out.director_elig group by event_year order by event_year;
  title 'Fit-specific support under strict seller coding';
  select sum(eligible_t6_m1_strict) as table6_model1,
         sum(eligible_t6_m2_strict) as table6_model2,
         sum(eligible_t6_m3_strict) as table6_model3,
         sum(eligible_t9_m1_strict) as table9_model1,
         sum(eligible_t9_m2_strict) as table9_model2,
         sum(eligible_t9_m3_strict) as table9_model3,
         sum(eligible_common_strict) as six_fit_common
  from out.director_elig;
quit;
proc means data=out.director0 n nmiss;
  title 'Pre-fit support and missing controls among full-return and asset directors';
  var departure other_loss network_loss audit_comm duration magnitude restqtr performance size_bil
      ceo_turnover board_size board_share outsiders ceo_founder age tenure dir_share
      other_ceo other_dirs fin_expert dir_after dir_seller dir_seller_strict;
run;
proc means data=out.reg_sample n nmiss;
  var departure other_loss network_loss audit_comm duration magnitude restqtr performance size_bil
      ceo_turnover board_size board_share outsiders ceo_founder age tenure dir_share
      other_ceo other_dirs fin_expert dir_after dir_seller dir_seller_strict;
run;
proc freq data=out.reg_sample; tables ceo_founder other_ceo / missing; run;
proc corr data=out.director0;
  title 'Employment-based and network-based other-board loss diagnostics';
  var other_loss network_loss;
run;
