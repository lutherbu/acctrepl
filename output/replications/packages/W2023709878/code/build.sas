options errorabend nocenter nodate nonumber pagesize=100 linesize=180 mprint mlogic symbolgen;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname co "&root/comp/d_na" access=readonly;
libname sg "&root/comp/d_seghist" access=readonly;
libname cc "&root/crsp/a_ccm" access=readonly;
libname cr "&root/crsp/a_stock" access=readonly;
libname aa "&root/audit/audit_comp" access=readonly;
libname se "&root/sec/common" access=readonly;
libname sa "&root/sec/sa" access=readonly;
libname out "data";

data _null_;
 length p $2048;
 p=sysget('ACCTREPL_INPUT_1');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_2');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_3');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_4');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_5');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_6');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_7');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_8');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_9');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_11');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_12');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_13');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_14');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
 p=sysget('ACCTREPL_INPUT_15');
 if missing(p) or not fileexist(strip(p)) then do; put 'ERROR: A bound input is missing.'; abort cancel; end;
run;

/* Full standard annual Compustat history; explicit t−1, t−2, t−3 joins. */
data comp0;
 set co.funda(keep=gvkey datadate fyear sich at pi ib ni ceq sale rect ppegt oancf ivst dltt dlc lt oiadp csho prcc_f xint wcap re che act lct cik datafmt popsrc consol indfmt curcd
   where=(fyear>=1999 and fyear<=2010 and datafmt='STD' and popsrc='D' and consol='C' and indfmt='INDL'));
 ciknum=input(strip(cik),??best32.);
 sic2=floor(sich/100);
run;
proc sql;
 create table comp_n as select gvkey,fyear,count(*) as nr,count(distinct datadate) as nd
 from comp0 group by gvkey,fyear;
 create table comp1 as select a.* from comp0 a inner join comp_n b
 on a.gvkey=b.gvkey and a.fyear=b.fyear where b.nr=1 and b.nd=1;
 select count(*) as comp_rows, count(distinct gvkey) as comp_firms, min(fyear) as first_fy, max(fyear) as last_fy,
        sum(nr>1) as ambiguous_firm_years into :comp_rows,:comp_firms,:comp_min,:comp_max,:comp_dups from comp_n;
 create table compx as select c.gvkey,c.fyear,c.datadate,c.ciknum,c.sich,c.sic2,c.curcd,
   c.at,c.pi,c.ib,c.ni,c.ceq,c.sale,c.rect,c.ppegt,c.oancf,c.ivst,c.dltt,c.dlc,c.lt,c.oiadp,c.csho,c.prcc_f,c.xint,c.wcap,c.re,c.che,c.act,c.lct,
   p1.at as p1_at,p1.ni as p1_ni,p1.ib as p1_ib,p1.sale as p1_sale,p1.oiadp as p1_oiadp,p1.oancf as p1_oancf,p1.curcd as p1_curcd,
   p2.at as p2_at,p2.ni as p2_ni,p2.sale as p2_sale,p2.oancf as p2_oancf,p2.curcd as p2_curcd,
   p3.at as p3_at,p3.sale as p3_sale,p3.oancf as p3_oancf,p3.curcd as p3_curcd
 from comp1 c left join comp1 p1 on c.gvkey=p1.gvkey and p1.fyear=c.fyear-1
 left join comp1 p2 on c.gvkey=p2.gvkey and p2.fyear=c.fyear-2
 left join comp1 p3 on c.gvkey=p3.gvkey and p3.fyear=c.fyear-3;
quit;
data comp;
 set compx;
 currency_ok=(upcase(strip(curcd))='USD' and upcase(strip(p1_curcd))='USD' and p1_at>0);
 jones_currency_ok=(not missing(curcd) and not missing(p1_curcd) and upcase(strip(curcd))=upcase(strip(p1_curcd)) and p1_at>0);
 three_currency_ok=(upcase(strip(curcd))='USD' and upcase(strip(p1_curcd))='USD' and upcase(strip(p2_curcd))='USD' and upcase(strip(p3_curcd))='USD');
 if jones_currency_ok then do;
  ta_ib=.; if not missing(ib) and not missing(oancf) then ta_ib=(ib-oancf)/p1_at;
  ta_ni=.; if not missing(ni) and not missing(oancf) then ta_ni=(ni-oancf)/p1_at;
  drev=.; if not missing(sale) and not missing(p1_sale) then drev=(sale-p1_sale)/p1_at;
  ppe=.; if not missing(ppegt) then ppe=ppegt/p1_at;
  perf=.; if not missing(oiadp) then perf=oiadp/p1_at;
 end;
 if currency_ok then do;
  cfo=.; if not missing(oancf) then cfo=oancf/p1_at;
  debt=.; if at>0 and not missing(lt) then debt=lt/at;
  cash=.; if at>0 and not missing(che) then cash=che/at;
  loss=.; if not missing(oiadp) then loss=(oiadp<0);
  lagloss=.; if not missing(p1_oiadp) then lagloss=(p1_oiadp<0);
  size=.; if at>0 then size=log(at);
  mb=.; if ceq>0 and csho>0 and prcc_f>0 then mb=log((csho*prcc_f)/ceq);
  bankrupt=.; if at>0 and lt>0 and nmiss(wcap,re,pi,xint,ceq,lt,sale)=0 then bankrupt=.717*(wcap/at)+.847*(re/at)+3.107*((pi+xint)/at)+.42*(ceq/lt)+.998*(sale/at);
  sales_growth=.; if p1_sale>0 and not missing(sale) then sales_growth=max(-1,min(2,sale/p1_sale-1));
 end;
 if three_currency_ok and not missing(p1_at) and not missing(p2_at) and not missing(p3_at) then do;
  if nmiss(sale,p1_sale,p2_sale)=0 then sales_vol_raw=min(10,std(sale,p1_sale,p2_sale));
  if nmiss(sale,p1_sale,p2_sale,p1_at,p2_at,p3_at)=0 and p1_at>0 and p2_at>0 and p3_at>0 then
   sales_vol_scaled=min(10,std(sale/p1_at,p1_sale/p2_at,p2_sale/p3_at));
  if p1_sale>0 and p2_sale>0 and p3_sale>0 then
   sales_vol_growth=min(10,std(sale/p1_sale-1,p1_sale/p2_sale-1,p2_sale/p3_sale-1));
  if nmiss(oancf,p1_oancf,p2_oancf,p1_at,p2_at,p3_at)=0 and p1_at>0 and p2_at>0 and p3_at>0 then
   cfo_vol=min(10,std(oancf/p1_at,p1_oancf/p2_at,p2_oancf/p3_at));
 end;
 if fyear>=2003;
 keep gvkey fyear datadate ciknum sich sic2 curcd p1_curcd p2_curcd p3_curcd currency_ok jones_currency_ok three_currency_ok
  at pi ib ni ceq sale rect ppegt oancf ivst dltt dlc lt oiadp csho prcc_f xint wcap re che act lct
  p1_at p1_ni p1_ib p1_sale p1_oiadp p1_oancf p2_at p2_ni p2_sale p2_oancf p3_at p3_sale p3_oancf
  ta_ib ta_ni drev ppe perf cfo cfo_vol sales_growth sales_vol_raw sales_vol_scaled sales_vol_growth
  debt cash loss lagloss size mb bankrupt;
run;

/* Audit Analytics fee universe and exact signed-office identity. */
data fee0;
 set aa.feed03_audit_fees(keep=company_fkey auditor_fkey auditor_name audit_gig_key fiscal_year fiscal_year_ended audit_fees non_audit_fees total_fees currency_code_fkey
   where=(fiscal_year_ended between '01jun2003'd and '31may2011'd and audit_fees>0 and auditor_fkey>0));
 length firm $48 auditor_txt $32;
 ciknum=input(strip(company_fkey),??best32.);
 auditor_txt=strip(vvalue(auditor_fkey));
 fy=year(fiscal_year_ended)-(month(fiscal_year_ended)<6);
 firm=compress(upcase(auditor_name),,'ka');
 big=(firm in ('DELOITTETOUCHELLP','KPMGLLP','PRICEWATERHOUSECOOPERSLLP','ERNSTYOUNGLLP'));
 fee_id=_n_;
 if ciknum>0;
run;
data op0;
 set aa.feed34_revised_audit_opinions(keep=company_fkey auditor_fkey audit_op_key auditor_name auditor_city auditor_state auditor_country fiscal_year_end_op sig_date_of_op file_date going_concern
   where=(fiscal_year_end_op between '01jun2002'd and '31may2011'd and auditor_fkey>0));
 ciknum=input(strip(company_fkey),??best32.);
 length country $64 city $80 state $20 office $180 gc_txt $40 auditor_txt $32;
 auditor_txt=strip(vvalue(auditor_fkey));
 country=upcase(compbl(strip(auditor_country))); city=upcase(compbl(strip(auditor_city))); state=upcase(compbl(strip(auditor_state)));
 office=catx('|',auditor_txt,state,city,country);
 fy=year(fiscal_year_end_op)-(month(fiscal_year_end_op)<6);
 gc_txt=upcase(strip(vvalue(going_concern)));
 gc=.; if gc_txt in ('1','Y','YES','TRUE') then gc=1; else if gc_txt in ('0','N','NO','FALSE') then gc=0;
 if ciknum>0;
run;
proc sql;
 create table op_office as select ciknum,auditor_fkey,fiscal_year_end_op,
   count(distinct office) as nloc, min(city) as city length=80, min(state) as state length=20, min(country) as country length=64,
   min(office) as office length=180, count(distinct gc) as ngc, min(gc) as gc, count(distinct audit_op_key) as n_op
 from op0 group by ciknum,auditor_fkey,fiscal_year_end_op;
 create table fee_signed as select f.*,o.city,o.state,o.country,o.office,o.nloc,o.ngc,o.gc,o.n_op
 from fee0 f left join op_office o on f.ciknum=o.ciknum and f.auditor_fkey=o.auditor_fkey and f.fiscal_year_ended=o.fiscal_year_end_op;
 create table fee_eligible as select *, catx('|',auditor_txt,state,city,country) as office_key length=180
 from fee_signed where nloc=1 and not missing(city) and not missing(state) and country='USA' and upcase(strip(currency_code_fkey))='USD';
 create table off_tot as select fy,auditor_fkey,office_key,city,state,country,
   sum(audit_fees) as office_audit, sum(total_fees) as office_total, count(*) as client_fee_rows
 from fee_eligible group by fy,auditor_fkey,office_key,city,state,country;
 create table fee_client as select fy,ciknum,company_fkey,auditor_fkey,auditor_txt,auditor_name,firm,big,fiscal_year_ended,office_key,city,state,country,currency_code_fkey,nloc,ngc,gc,
   sum(audit_fees) as client_audit, sum(total_fees) as client_total, count(*) as fee_rows
 from fee_eligible group by fy,ciknum,company_fkey,auditor_fkey,auditor_txt,auditor_name,firm,big,fiscal_year_ended,office_key,city,state,country,currency_code_fkey,nloc,ngc,gc;
 create table fee_client2 as select a.*,b.office_audit,b.office_total,b.client_fee_rows,
   log(b.office_audit) as lnoffice, (a.client_total/b.office_total) as influence
 from fee_client a left join off_tot b on a.fy=b.fy and a.auditor_fkey=b.auditor_fkey and a.office_key=b.office_key;
 select count(*) as positive_fee_records, sum(nloc=1) as exact_signed_office, sum(nloc ne 1 or missing(nloc)) as unsigned_or_ambiguous,
   sum(upcase(strip(currency_code_fkey))='USD') as usd_records, sum(country='USA') as us_signed_records,
   sum(nloc=1 and country='USA' and upcase(strip(currency_code_fkey))='USD') as eligible_fee_records,
   sum(audit_fees*(nloc=1 and country='USA' and upcase(strip(currency_code_fkey))='USD')) as eligible_audit_fees
 from fee_signed;
quit;
data fee_client;
 set fee_client2;
run;

/* Dated CIK–GVKEY mapping and unique contemporaneous Compustat SICH for the full fee frame. */
data links;
 set se.wciklink_gvkey(keep=cik gvkey link_start_date link_end_date);
 ciknum=input(strip(cik),??best32.);
 if ciknum>0 and not missing(gvkey);
run;
proc sql;
 create table fee_gv_candidates as select f.fy,f.ciknum,f.auditor_fkey,f.office_key,f.fiscal_year_ended,
   l.gvkey,c.sich,c.sic2
 from fee_client f inner join links l on f.ciknum=l.ciknum and not missing(l.link_start_date) and l.link_start_date<=f.fiscal_year_ended and (l.link_end_date>=f.fiscal_year_ended or missing(l.link_end_date))
 inner join comp1 c on l.gvkey=c.gvkey and abs(c.datadate-f.fiscal_year_ended)<=7;
 create table fee_sic as select fy,ciknum,auditor_fkey,office_key,fiscal_year_ended,
    count(distinct gvkey) as ngv,count(distinct sich) as nsich,min(gvkey) as gvkey,min(sich) as sich,min(sic2) as sic2
 from fee_gv_candidates group by fy,ciknum,auditor_fkey,office_key,fiscal_year_ended;
 create table fee_gv as select f.*,s.ngv,s.nsich,s.gvkey,s.sich,s.sic2
 from fee_client f left join fee_sic s on f.fy=s.fy and f.ciknum=s.ciknum and f.auditor_fkey=s.auditor_fkey
   and f.office_key=s.office_key and f.fiscal_year_ended=s.fiscal_year_ended;
quit;
data fee_gv;
 set fee_gv;
 sic2_strict=.; if ngv=1 and nsich=1 then sic2_strict=sic2;
run;

/* Exact indexed 10-K headers for all dated fee keys; retain both SIC orderings. */
data secidx0;
 set sa.wrds_nlpsa(keep=fdate form cik accession secfname
   where=(fdate between '01jun2003'd and '30nov2011'd and form='10-K'));
 ciknum=input(strip(cik),??best32.);
 if ciknum>0;
run;
proc sql;
 create table sec_idx as select distinct a.ciknum,a.fiscal_year_ended,s.fdate,s.form,s.cik,s.accession,s.secfname
 from fee_gv a inner join secidx0 s
   on s.ciknum=a.ciknum and s.fdate between a.fiscal_year_ended and a.fiscal_year_ended+183;
quit;
data _null_;
 length pilot $2048; pilot=sysget('ACCTREPL_INPUT_15'); pos=index(pilot,'/2004/QTR1/');
 if pos=0 then do; put 'ERROR: Assigned LM10K pilot path has an unexpected form.'; abort cancel; end;
 call symputx('lm_root',substrn(pilot,1,pos-1),'G');
run;
filename raw dummy;
proc sort data=sec_idx out=sec_files nodupkey;
 by fdate form cik accession secfname;
run;
data sec_path;
 set sec_files;
 length file_name $2048;
 file_name=cats("&lm_root/",put(year(fdate),4.),'/QTR',ceil(month(fdate)/3),'/',put(fdate,yymmddn8.),'_10-K_',tranwrd(strip(secfname),'/','_'));
 file_found=fileexist(strip(file_name));
run;
proc sql;
 select count(*) as distinct_indexed_files,sum(file_found) as reachable_lm_files,sum(file_found=0) as unavailable_lm_files from sec_path;
quit;
data sec_hdr;
 set sec_path;
 length file_name $2048 line $32767 portion $300 header_accession $32 header_form $24 header_filer_cik $10 filer_cik $10 header_sic filer_sic target_cik header_ciknum nmatching_filer report_fye filed_date 8;
 retain sic_re;
 if _n_=1 then sic_re=prxparse('/\[([0-9]{4})\]\s*$/');
 if file_found then do;
  infile raw filevar=file_name end=eof lrecl=32767 truncover;
  header_accession=''; header_form=''; header_filer_cik=''; header_sic=.; header_ciknum=.; report_fye=.; filed_date=.;
  target_cik=input(strip(cik),??best32.); in_filer=0; nmatching_filer=0; filer_cik=''; filer_sic=.;
  do until(eof);
   input line $char32767.;
   line=strip(translate(line,'   ','090D0A'x));
   up_line=upcase(strip(line));
   if index(up_line,'ACCESSION NUMBER:')=1 then header_accession=strip(substr(line,length('ACCESSION NUMBER:')+1));
   if index(up_line,'CONFORMED SUBMISSION TYPE:')=1 then header_form=strip(substr(line,length('CONFORMED SUBMISSION TYPE:')+1));
   if index(up_line,'FILED AS OF DATE:')=1 then do;
    portion=compress(strip(substr(line,length('FILED AS OF DATE:')+1)));
    if lengthn(portion)>=8 then filed_date=input(substrn(portion,1,8),yymmdd8.);
   end;
   if index(up_line,'CONFORMED PERIOD OF REPORT:')=1 then do;
    portion=compress(strip(substr(line,length('CONFORMED PERIOD OF REPORT:')+1)));
    if lengthn(portion)>=8 then report_fye=input(substrn(portion,1,8),yymmdd8.);
   end;
   if up_line in ('FILER:','REPORTING-OWNER:','SUBJECT COMPANY:','FILED BY:','ISSUER:','</SEC-HEADER>') then do;
    if in_filer and input(filer_cik,??best32.)=target_cik then do;
     nmatching_filer=nmatching_filer+1;
     header_filer_cik=put(target_cik,z10.);
     header_ciknum=target_cik;
     header_sic=filer_sic;
    end;
    in_filer=0;
    if up_line='FILER:' then do; in_filer=1; filer_cik=''; filer_sic=.; end;
   end;
   if in_filer and index(up_line,'CENTRAL INDEX KEY:')=1 then do;
    portion=compress(strip(substr(line,length('CENTRAL INDEX KEY:')+1)),,'kd');
    if lengthn(portion)<=10 then filer_cik=put(input(portion,??best32.),z10.);
   end;
   if in_filer and index(up_line,'STANDARD INDUSTRIAL CLASSIFICATION:')=1 then do;
    portion=strip(substr(line,length('STANDARD INDUSTRIAL CLASSIFICATION:')+1));
    if prxmatch(sic_re,portion) then filer_sic=input(prxposn(sic_re,1,portion),??best12.);
   end;
   if index(up_line,'</SEC-HEADER>') then do; output; leave; end;
  end;
 end;
 keep fdate form cik accession secfname file_name header_accession header_form header_filer_cik header_ciknum nmatching_filer header_sic report_fye filed_date;
run;
proc sql;
 create table sec_valid as select s.*,f.ciknum,f.fiscal_year_ended
 from sec_hdr s inner join sec_idx f on s.fdate=f.fdate and s.form=f.form and s.cik=f.cik and s.accession=f.accession and s.secfname=f.secfname
 where s.header_accession=strip(s.accession) and s.header_form='10-K' and s.filed_date=s.fdate and s.report_fye=f.fiscal_year_ended
   and s.nmatching_filer=1 and s.header_ciknum=f.ciknum;
 create table header_sic as select ciknum,fiscal_year_ended,count(distinct header_sic) as nhs,min(header_sic) as header_sic
 from sec_valid where not missing(header_sic) group by ciknum,fiscal_year_ended;
 select count(*) as exact_matching_header_periods,count(distinct accession) as distinct_exact_filings from sec_valid;
 create table cur_candidates as select f.ciknum,f.fiscal_year_ended,c.gvkey,c.sich,c.sic2
 from fee_client f inner join comp1 c on c.ciknum=f.ciknum and abs(c.datadate-f.fiscal_year_ended)<=7;
 create table cur_sic as select ciknum,fiscal_year_ended,count(distinct gvkey) as ncgv,count(distinct sich) as ncsich,min(sic2) as sic2_current
 from cur_candidates group by ciknum,fiscal_year_ended;
 create table fee_full as select f.*,h.header_sic,h.nhs,d.ncgv,d.ncsich,d.sic2_current,
   case when not missing(f.sic2_strict) then f.sic2_strict when h.nhs=1 then floor(h.header_sic/100) else . end as sic2_primary,
   case when h.nhs=1 then floor(h.header_sic/100) else f.sic2_strict end as sic2_header
 from fee_gv f left join header_sic h on f.ciknum=h.ciknum and f.fiscal_year_ended=h.fiscal_year_ended
 left join cur_sic d on f.ciknum=d.ciknum and f.fiscal_year_ended=d.fiscal_year_ended;
quit;
data fee_full;
 set fee_full;
 if ncgv ne 1 or ncsich ne 1 then sic2_current=.;
run;

/* Industry leadership on the full eligible signed fee population, with documented SIC versions. */
data fee_industry;
 set fee_full;
 length sic_version 8 sic2 8;
 sic_version=1; sic2=sic2_strict; if not missing(sic2) then output;
 sic_version=2; sic2=sic2_primary; if not missing(sic2) then output;
 sic_version=3; sic2=sic2_header; if not missing(sic2) then output;
 sic_version=4; sic2=sic2_current; if not missing(sic2) then output;
 keep fy ciknum auditor_fkey office_key fiscal_year_ended big client_audit sic_version sic2;
run;
proc sql;
 create table nat_fee as select sic_version,fy,sic2,auditor_fkey,sum(client_audit) as sic_fees
 from fee_industry group by sic_version,fy,sic2,auditor_fkey;
 create table nat_max as select sic_version,fy,sic2,max(sic_fees) as max_fee
 from nat_fee group by sic_version,fy,sic2;
 create table nat_lead as select a.*,(a.sic_fees=b.max_fee) as national_leader
 from nat_fee a inner join nat_max b on a.sic_version=b.sic_version and a.fy=b.fy and a.sic2=b.sic2;
 create table city_fee as select sic_version,fy,sic2,office_key,sum(client_audit) as sic_fees
 from fee_industry group by sic_version,fy,sic2,office_key;
 create table city_max as select sic_version,fy,sic2,max(sic_fees) as max_fee
 from city_fee group by sic_version,fy,sic2;
 create table city_lead as select a.*,(a.sic_fees=b.max_fee) as city_leader
 from city_fee a inner join city_max b on a.sic_version=b.sic_version and a.fy=b.fy and a.sic2=b.sic2;
 create table nat_known2 as select fy,sic2_primary as sic2,auditor_fkey,sum(client_audit) as known_fee
 from fee_full where not missing(sic2_primary) group by fy,sic2_primary,auditor_fkey;
 create table nat_unclass2 as select fy,auditor_fkey,sum(client_audit) as unclassified_fee
 from fee_full where missing(sic2_primary) group by fy,auditor_fkey;
 create table nat_roster2 as select distinct fy,auditor_fkey from fee_full;
 create table nat_test2 as select distinct k.* from nat_known2 k inner join fee_full f on k.fy=f.fy and k.auditor_fkey=f.auditor_fkey and f.big=1;
 create table nat_grid2 as select t.fy,t.sic2,t.auditor_fkey as focal,b.auditor_fkey as rival,
   coalesce(k.known_fee,0) as rival_known,coalesce(u.unclassified_fee,0) as rival_unknown
 from nat_test2 t inner join nat_roster2 b on t.fy=b.fy and b.auditor_fkey ne t.auditor_fkey
 left join nat_known2 k on b.fy=k.fy and b.auditor_fkey=k.auditor_fkey and t.sic2=k.sic2
 left join nat_unclass2 u on b.fy=u.fy and b.auditor_fkey=u.auditor_fkey;
 create table nat_bounds as select t.fy,t.sic2,t.auditor_fkey,t.known_fee,
   coalesce(u.unclassified_fee,0) as focal_unknown,max(g.rival_known) as rival_lower,max(g.rival_known+g.rival_unknown) as rival_upper,
   (t.known_fee>max(g.rival_known)) as nominal_first,(t.known_fee=max(g.rival_known)) as nominal_tie,
   (t.known_fee>max(g.rival_known+g.rival_unknown)) as secure_first,
   (t.known_fee+coalesce(u.unclassified_fee,0)<max(g.rival_known)) as secure_other
 from nat_test2 t left join nat_unclass2 u on t.fy=u.fy and t.auditor_fkey=u.auditor_fkey
 left join nat_grid2 g on t.fy=g.fy and t.sic2=g.sic2 and t.auditor_fkey=g.focal
 group by t.fy,t.sic2,t.auditor_fkey,t.known_fee,u.unclassified_fee;
 create table city_known2 as select fy,sic2_primary as sic2,office_key,sum(client_audit) as known_fee
 from fee_full where not missing(sic2_primary) group by fy,sic2_primary,office_key;
 create table city_unclass2 as select fy,office_key,sum(client_audit) as unclassified_fee
 from fee_full where missing(sic2_primary) group by fy,office_key;
 create table city_roster2 as select distinct fy,office_key from fee_full;
 create table city_test2 as select distinct k.* from city_known2 k inner join fee_full f on k.fy=f.fy and k.office_key=f.office_key and f.big=1;
 create table city_grid2 as select t.fy,t.sic2,t.office_key as focal,b.office_key as rival,
   coalesce(k.known_fee,0) as rival_known,coalesce(u.unclassified_fee,0) as rival_unknown
 from city_test2 t inner join city_roster2 b on t.fy=b.fy and b.office_key ne t.office_key
 left join city_known2 k on b.fy=k.fy and b.office_key=k.office_key and t.sic2=k.sic2
 left join city_unclass2 u on b.fy=u.fy and b.office_key=u.office_key;
 create table city_bounds as select t.fy,t.sic2,t.office_key,t.known_fee,
   coalesce(u.unclassified_fee,0) as focal_unknown,max(g.rival_known) as rival_lower,max(g.rival_known+g.rival_unknown) as rival_upper,
   (t.known_fee>max(g.rival_known)) as nominal_first,(t.known_fee=max(g.rival_known)) as nominal_tie,
   (t.known_fee>max(g.rival_known+g.rival_unknown)) as secure_first,
   (t.known_fee+coalesce(u.unclassified_fee,0)<max(g.rival_known)) as secure_other
 from city_test2 t left join city_unclass2 u on t.fy=u.fy and t.office_key=u.office_key
 left join city_grid2 g on t.fy=g.fy and t.sic2=g.sic2 and t.office_key=g.focal
 group by t.fy,t.sic2,t.office_key,t.known_fee,u.unclassified_fee;
 select count(*) as national_test_cells,sum(nominal_first) as nominal_first,sum(nominal_tie) as nominal_tie,
   sum(secure_first) as secure_first,sum(secure_other) as secure_other
 from nat_bounds;
 select count(*) as city_test_cells,sum(nominal_first) as nominal_first,sum(nominal_tie) as nominal_tie,
   sum(secure_first) as secure_first,sum(secure_other) as secure_other
 from city_bounds;
 select sic_version,count(*) as fee_cells,sum(big) as big4_fee_cells,sum(client_audit) as classified_fees from fee_industry group by sic_version;
 select count(*) as all_fee_rows,sum(missing(sic2_strict)) as missing_sich,sum(missing(sic2_primary)) as missing_primary,
   sum(client_audit) as eligible_total_fees,sum(client_audit*missing(sic2_primary)) as residual_unclassified_fees
 from fee_full;
quit;

/* Build Compustat-year baseline controls and merge source-supported audit data. */
proc sql;
 create table comp_office as select c.*,f.ciknum as aa_cik,f.auditor_fkey,f.firm,f.office_key,f.city,f.state,f.country,
   f.client_audit,f.client_total,f.office_audit,f.office_total,f.lnoffice,f.influence,f.sic2_primary,f.sic2_strict,f.sic2_header,f.sic2_current,f.gc as gcreport,f.ngc as gcreport_n,
   f.fy as aa_fy
 from comp c inner join fee_full f on c.ciknum=f.ciknum and c.fyear=f.fy and c.datadate=f.fiscal_year_ended
 where f.big=1 and f.country='USA' and f.currency_code_fkey='USD' and f.nloc=1
   and c.sich>=100 and c.sich<9900 and not ((c.sich>=4400 and c.sich<=4999) or (c.sich>=6000 and c.sich<=6999));
quit;
/* Exact link to full-population national and city leadership using the primary SIC version. */
proc sql;
 create table main as select a.*,
   n.national_leader,c.city_leader,ns.national_leader as national_sich,cs.city_leader as city_sich,nh.national_leader as national_header,ch.city_leader as city_header,nc.national_leader as national_current,ccity.city_leader as city_current,
   nb.secure_first as national_secure_first,nb.secure_other as national_secure_other,cb.secure_first as city_secure_first,cb.secure_other as city_secure_other
 from comp_office a
 left join nat_lead n on n.sic_version=2 and n.fy=a.fyear and n.sic2=a.sic2_primary and n.auditor_fkey=a.auditor_fkey
 left join city_lead c on c.sic_version=2 and c.fy=a.fyear and c.sic2=a.sic2_primary and c.office_key=a.office_key
 left join nat_bounds nb on nb.fy=a.fyear and nb.sic2=a.sic2_primary and nb.auditor_fkey=a.auditor_fkey
 left join city_bounds cb on cb.fy=a.fyear and cb.sic2=a.sic2_primary and cb.office_key=a.office_key
 left join nat_lead ns on ns.sic_version=1 and ns.fy=a.fyear and ns.sic2=a.sic2_strict and ns.auditor_fkey=a.auditor_fkey
 left join city_lead cs on cs.sic_version=1 and cs.fy=a.fyear and cs.sic2=a.sic2_strict and cs.office_key=a.office_key
 left join nat_lead nh on nh.sic_version=3 and nh.fy=a.fyear and nh.sic2=a.sic2_header and nh.auditor_fkey=a.auditor_fkey
 left join city_lead ch on ch.sic_version=3 and ch.fy=a.fyear and ch.sic2=a.sic2_header and ch.office_key=a.office_key
 left join nat_lead nc on nc.sic_version=4 and nc.fy=a.fyear and nc.sic2=a.sic2_current and nc.auditor_fkey=a.auditor_fkey
 left join city_lead ccity on ccity.sic_version=4 and ccity.fy=a.fyear and ccity.sic2=a.sic2_current and ccity.office_key=a.office_key;
quit;
proc sql;
 create table main_count as select gvkey,fyear,count(*) as nr,count(distinct office_key) as noff from main group by gvkey,fyear;
 create table main_one as select a.* from main a inner join main_count b on a.gvkey=b.gvkey and a.fyear=b.fyear where b.nr=1 and b.noff=1;
 select count(*) as signed_big4_candidates,sum(nr>1) as duplicate_firm_years,sum(noff>1) as multi_office_firm_years from main_count;
quit;

/* Same-close material control weaknesses; conflicting or unobserved counts remain missing. */
data weak0;
 set aa.feed11_sox_404_internal_controls(keep=company_fkey fye_ic_op count_weak
  where=(fye_ic_op between '01jun2003'd and '31may2011'd));
 ciknum=input(strip(company_fkey),??best32.);
 if ciknum>0;
run;
proc sql;
 create table weak as select ciknum,fye_ic_op,count(distinct count_weak) as nw,count(*) as nr,
   case when count(distinct count_weak)=1 then min(count_weak) else . end as weakness
 from weak0 group by ciknum,fye_ic_op;
quit;

/* Contemporaneous segment counts; the source-vintage check requires SRCDate=DATADATE. */
data seg0;
 set sg.wrds_segmerged(keep=gvkey datadate srcdate stype geotp snms
  where=(datadate between '01jun2003'd and '31may2011'd and srcdate=datadate));
 st=upcase(strip(stype));
run;
proc freq data=seg0; tables st / missing; run;
proc sql;
 create table op_counts as select gvkey,datadate,count(distinct snms) as opseg_raw
 from seg0 where st='OPSEG' group by gvkey,datadate;
 create table geo_counts as select gvkey,datadate,count(distinct snms) as geoseg_raw
 from seg0 where st='GEOSEG' group by gvkey,datadate;
quit;

/* Dated CRSP links and monthly returns; require a complete twelve-date window for volatility. */
data link0;
 set cc.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linktype linkprim
  where=(linktype in ('LC','LU') and linkprim in ('P','C')));
 permno=lpermno;
 if missing(linkdt) then linkdt='01jan1900'd;
 if missing(linkenddt) then linkenddt='31dec2099'd;
run;
proc sql;
 create table perm as select a.gvkey,a.fyear,a.datadate,count(distinct l.permno) as np,min(l.permno) as permno
 from main_one a left join link0 l on a.gvkey=l.gvkey and l.linkdt<=a.datadate and l.linkenddt>=a.datadate
 group by a.gvkey,a.fyear,a.datadate;
 create table mret as select p.gvkey,p.fyear,p.datadate,r.date,r.ret
 from perm p inner join cr.msf r on p.permno=r.permno
 where p.np=1 and r.date between intnx('month',p.datadate,-23,'b') and p.datadate;
 create table mstats as select gvkey,fyear,datadate,
   count(distinct case when date between intnx('month',datadate,-11,'b') and datadate then date else . end) as ncur,
   std(case when date between intnx('month',datadate,-11,'b') and datadate then ret else . end) as volatility,
   count(distinct case when date between intnx('month',datadate,-23,'b') and intnx('month',datadate,-12,'e') then date else . end) as nprior,
   case when sum(case when date between intnx('month',datadate,-23,'b') and intnx('month',datadate,-12,'e') and ret=-1 then 1 else 0 end)>0 then -1
    else exp(sum(case when date between intnx('month',datadate,-23,'b') and intnx('month',datadate,-12,'e') and ret>-1 then log(1+ret) else 0 end))-1 end as lagreturn
 from mret where not missing(ret) group by gvkey,fyear,datadate;
quit;

/* Current and uniquely observed previous signed FEED34 opinions. */
proc sql;
 create table gc_by as select ciknum,fiscal_year_end_op as fye,count(distinct gc) as ngc,min(gc) as gcreport
 from op0 group by ciknum,fiscal_year_end_op;
 create table gc_prev as select a.gvkey,a.fyear,count(distinct g.fye) as prior_n,
   count(distinct case when g.ngc=1 then g.fye else . end) as prior_usable,count(distinct g.gcreport) as prior_values,min(g.gcreport) as prior_gc
 from main_one a left join comp1 p on a.gvkey=p.gvkey and p.fyear=a.fyear-1
 left join gc_by g on a.aa_cik=g.ciknum and not missing(p.datadate) and not missing(g.fye) and abs(g.fye-p.datadate)<=31
 group by a.gvkey,a.fyear;
quit;
/* Q4 RDQ only, in the post-close earnings-announcement window. */
data q4;
 set co.fundq(keep=gvkey datadate fyearq fqtr rdq where=(fyearq>=2003 and fyearq<=2010 and fqtr=4));
 if not missing(rdq);
run;
proc sql;
 create table q4near as select a.gvkey,a.fyear,a.datadate,count(distinct q.rdq) as nrdq,min(q.rdq) as rdq
 from main_one a left join q4 q on a.gvkey=q.gvkey and q.fyearq=a.fyear and q.datadate=a.datadate and q.rdq>=a.datadate and q.rdq<=a.datadate+183
 group by a.gvkey,a.fyear,a.datadate;
quit;

/* High-confidence tenure from consecutive dated FEED03/FEED34 auditor histories. */
data hist;
 set aa.feed03_audit_fees(keep=company_fkey auditor_fkey fiscal_year_ended audit_fees
       where=(fiscal_year_ended between '01jun2000'd and '31may2011'd and audit_fees>0 and auditor_fkey>0) in=fee)
     aa.feed34_revised_audit_opinions(keep=company_fkey auditor_fkey fiscal_year_end_op
       where=(fiscal_year_end_op between '01jun2000'd and '31may2011'd and auditor_fkey>0) in=op);
 ciknum=input(strip(company_fkey),??best32.);
 if fee then hdate=fiscal_year_ended; else hdate=fiscal_year_end_op;
 fy=year(hdate)-(month(hdate)<6);
 if ciknum>0 and not missing(hdate);
 keep ciknum auditor_fkey hdate fy;
run;
proc sql;
 create table hist_by as select ciknum,fy,count(distinct auditor_fkey) as nh,count(distinct hdate) as nd,
   min(auditor_fkey) as h_aud,min(hdate) as hdate,max(hdate) as hdate_max
 from hist group by ciknum,fy;
 create table tenure_hist as select a.gvkey,a.fyear,a.datadate,a.aa_cik,a.auditor_fkey,
  h0.nh as n0,h0.h_aud as a0,h0.nd as nd0,h0.hdate as d0,h0.hdate_max as d0max,
  h1.nh as n1,h1.h_aud as a1,h1.nd as nd1,h1.hdate as d1,h1.hdate_max as d1max,
  h2.nh as n2,h2.h_aud as a2,h2.nd as nd2,h2.hdate as d2,h2.hdate_max as d2max,
  h3.nh as n3,h3.h_aud as a3,h3.nd as nd3,h3.hdate as d3,h3.hdate_max as d3max
 from main_one a left join hist_by h0 on a.aa_cik=h0.ciknum and a.fyear=h0.fy
 left join hist_by h1 on a.aa_cik=h1.ciknum and a.fyear-1=h1.fy
 left join hist_by h2 on a.aa_cik=h2.ciknum and a.fyear-2=h2.fy
 left join hist_by h3 on a.aa_cik=h3.ciknum and a.fyear-3=h3.fy;
quit;
data engage0;
 set aa.feed02_auditor_changes(keep=company_fkey engaged_auditor_key dismiss_key engage_date dismiss_date
   where=(not missing(engage_date) and engage_date between '01jan2000'd and '31may2011'd));
 ciknum=input(strip(company_fkey),??best32.);
 if ciknum>0 and engaged_auditor_key>0;
 keep ciknum engaged_auditor_key dismiss_key engage_date dismiss_date;
run;
proc sql;
 create table engage_events as select ciknum,engaged_auditor_key,engage_date,
  count(*) as event_rows,count(distinct dismiss_key) as n_dismiss_keys,
  sum(missing(dismiss_key)) as n_missing_dismiss_keys,min(dismiss_key) as dismiss_key
 from engage0 group by ciknum,engaged_auditor_key,engage_date;
 create table engage_near as select a.gvkey,a.fyear,
  count(distinct case when ((e.n_missing_dismiss_keys=0 and e.n_dismiss_keys=1) or
                              (e.n_missing_dismiss_keys=e.event_rows and e.n_dismiss_keys=0))
                            and (missing(e.dismiss_key) or e.dismiss_key ne e.engaged_auditor_key)
                      then e.engage_date else . end) as n_engage,
  min(case when ((e.n_missing_dismiss_keys=0 and e.n_dismiss_keys=1) or
                 (e.n_missing_dismiss_keys=e.event_rows and e.n_dismiss_keys=0))
                and (missing(e.dismiss_key) or e.dismiss_key ne e.engaged_auditor_key)
           then e.engage_date else . end) as engage_date,
  count(distinct case when e.dismiss_key=e.engaged_auditor_key then e.engage_date else . end) as n_samekey
 from tenure_hist a left join engage_events e on a.aa_cik=e.ciknum and a.auditor_fkey=e.engaged_auditor_key
  and e.engage_date<=a.datadate and e.engage_date>=intnx('year',a.datadate,-3,'same')
 group by a.gvkey,a.fyear;
 create table dismiss_near as select a.gvkey,a.fyear,count(distinct e.dismiss_date) as n_dismiss,
  max(e.dismiss_date) as last_dismiss
 from tenure_hist a left join engage0 e on a.aa_cik=e.ciknum and a.auditor_fkey=e.dismiss_key
  and e.dismiss_date<=a.datadate and e.dismiss_date>=intnx('year',a.datadate,-3,'same')
 group by a.gvkey,a.fyear;
quit;
/* FEED08 S/L event windows are retained as a coarse documented sensitivity; O rows are excluded. */
data spellsl;
 set aa.feed08_auditor_during(keep=company_fkey auditor_fkey event_type deduced_begin_date deduced_end_date
   where=(event_type in ('S','L')));
 ciknum=input(strip(company_fkey),??best32.);
 if missing(deduced_end_date) then deduced_end_date='31dec2099'd;
 if ciknum>0 and not missing(deduced_begin_date);
run;
proc sql;
 create table sl as select a.gvkey,a.fyear,
  count(distinct case when s.event_type='S' then s.deduced_begin_date else . end) as ns,
  min(case when s.event_type='S' then s.deduced_begin_date else . end) as bs,
  count(distinct case when s.event_type='L' then s.deduced_begin_date else . end) as nl,
  min(case when s.event_type='L' then s.deduced_begin_date else . end) as bl
 from main_one a left join spellsl s on a.aa_cik=s.ciknum and a.auditor_fkey=s.auditor_fkey
  and s.deduced_begin_date<=a.datadate and s.deduced_end_date>=a.datadate
 group by a.gvkey,a.fyear;
 create table tenure0 as select a.*,e.n_engage,e.engage_date,e.n_samekey,d.n_dismiss,d.last_dismiss,s.ns,s.bs,s.nl,s.bl
 from tenure_hist a left join engage_near e on a.gvkey=e.gvkey and a.fyear=e.fyear
 left join dismiss_near d on a.gvkey=d.gvkey and a.fyear=d.fyear
 left join sl s on a.gvkey=s.gvkey and a.fyear=s.fyear;
quit;
data tenure;
 set tenure0;
 length tenure_source $12;
 tenure_hist_flag=.; tenure_flag=.; tenure_flag_sl=.; tenure_source='';
 hist_valid=(n0=1 and a0=auditor_fkey and nd0>=1 and d0max-d0<=31);
 if hist_valid and n1=1 and nd1>=1 and d1max-d1<=31 and 300<=d0-d1 and d0-d1<=425 then do;
  hist_valid=1;
  if a1 ne a0 then tenure_hist_flag=1;
  else if n2=1 and nd2>=1 and d2max-d2<=31 and 300<=d1-d2 and d1-d2<=425 then do;
   if a2 ne a0 then tenure_hist_flag=1;
   else if n3=1 and nd3>=1 and d3max-d3<=31 and 300<=d2-d3 and d2-d3<=425 then do;
    if a3 ne a0 then tenure_hist_flag=1; else tenure_hist_flag=0;
   end;
  end;
 end;
 if not missing(tenure_hist_flag) then do; tenure_flag=tenure_hist_flag; tenure_source='annual'; end;
 else if n_engage=1 and (n_dismiss=0 or missing(n_dismiss) or engage_date>last_dismiss) then do;
  tenure_flag=1; tenure_source='FEED02';
 end;
 tenure_flag_sl=tenure_flag;
 if missing(tenure_flag_sl) then do;
  bs_recent=.; bl_recent=.;
  if ns=1 then bs_recent=(bs>=intnx('year',datadate,-3,'same'));
  if nl=1 then bl_recent=(bl>=intnx('year',datadate,-3,'same'));
  if not missing(bs_recent) and not missing(bl_recent) and bs_recent=bl_recent then tenure_flag_sl=bs_recent;
  else if not missing(bs_recent) and missing(bl_recent) then tenure_flag_sl=bs_recent;
  else if missing(bs_recent) and not missing(bl_recent) then tenure_flag_sl=bl_recent;
  if not missing(tenure_flag_sl) then tenure_source=catx('+',tenure_source,'S/L');
 end;
 history_years=sum(n0=1,n1=1,n2=1,n3=1);
 begin_date=.; if tenure_flag=1 and tenure_source='FEED02' then begin_date=engage_date;
 keep gvkey fyear tenure_flag tenure_hist_flag tenure_flag_sl tenure_source history_years begin_date n_engage n_samekey n_dismiss last_dismiss ns nl;
run;

/* Fit all eligible Compustat FY × SIC2 cross sections with at least ten observations. */
proc sql;
 create table jones_ib0 as select * from comp where fyear between 2003 and 2010 and jones_currency_ok=1
  and not missing(ta_ib) and not missing(drev) and not missing(ppe) and not missing(perf) and not missing(sic2);
 create table jones_ib_n as select fyear,sic2,count(*) as n from jones_ib0 group by fyear,sic2;
 create table jones_ib as select a.* from jones_ib0 a inner join jones_ib_n b on a.fyear=b.fyear and a.sic2=b.sic2 where b.n>=10;
 create table jones_ni0 as select * from comp where fyear between 2003 and 2010 and jones_currency_ok=1
  and not missing(ta_ni) and not missing(drev) and not missing(ppe) and not missing(perf) and not missing(sic2);
 create table jones_ni_n as select fyear,sic2,count(*) as n from jones_ni0 group by fyear,sic2;
 create table jones_ni as select a.* from jones_ni0 a inner join jones_ni_n b on a.fyear=b.fyear and a.sic2=b.sic2 where b.n>=10;
 select fyear,sum(n) as fitting_n,count(*) as fit_cells from jones_ib_n where n>=10 group by fyear;
 select fyear,sum(n) as fitting_n,count(*) as fit_cells from jones_ni_n where n>=10 group by fyear;
quit;
proc sort data=jones_ib; by fyear sic2 gvkey; run;
proc reg data=jones_ib outest=out.jones_est rsquare adjrsq edf noprint;
 by fyear sic2;
 model ta_ib=drev ppe perf;
 output out=jones_res r=resid;
run; quit;
proc sort data=jones_ni; by fyear sic2 gvkey; run;
proc reg data=jones_ni outest=out.jones_alt_est rsquare adjrsq edf noprint;
 by fyear sic2;
 model ta_ni=drev ppe perf;
 output out=jones_alt_res r=resid_alt;
run; quit;
proc sql;
 create table jones_rawres as select coalescec(a.gvkey,b.gvkey) as gvkey,
  coalesce(a.fyear,b.fyear) as fyear,coalesce(a.datadate,b.datadate) as datadate,
  coalesce(a.sic2,b.sic2) as sic2,a.resid,b.resid_alt
 from jones_res a full join jones_alt_res b on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate;
quit;
data jones_res2;
 set jones_rawres;
 resid_cap=.; absacc=.; resid_alt_cap=.; absacc_alt=.;
 if not missing(resid) then do; resid_cap=max(-.999,min(.999,resid)); absacc=abs(resid_cap); end;
 if not missing(resid_alt) then do; resid_alt_cap=max(-.999,min(.999,resid_alt)); absacc_alt=abs(resid_alt_cap); end;
run;
proc sql;
 select fyear,count(*) as fitted_rows,count(distinct sic2) as fit_cells,sum(missing(absacc)) as missing_primary_residuals,
   sum(missing(absacc_alt)) as missing_alternative_residuals
 from jones_res2 group by fyear;
quit;

/* One row per accepted firm-year with explicit model flags and provenance. */
proc sql;
 create table final0 as select a.*,j.absacc,j.absacc_alt,j.resid_cap,j.resid_alt_cap,
  w.weakness,w.nw as weakness_values,w.nr as weakness_records, s.opseg_raw,h.geoseg_raw,
  t.history_years,t.tenure_flag,t.tenure_hist_flag,t.tenure_flag_sl,t.begin_date,t.tenure_source,t.n_engage,t.n_samekey,t.n_dismiss,t.last_dismiss,t.ns,t.nl,
  gp.prior_gc,gp.prior_n,gp.prior_usable,gp.prior_values,
  q.nrdq,q.rdq,
  p.np as npermno,m.ncur,m.nprior,m.volatility,m.lagreturn,
  (q.rdq-a.datadate) as reportlag
 from main_one a
 left join jones_res2 j on a.gvkey=j.gvkey and a.fyear=j.fyear and a.datadate=j.datadate
 left join weak w on a.aa_cik=w.ciknum and a.datadate=w.fye_ic_op
 left join op_counts s on a.gvkey=s.gvkey and a.datadate=s.datadate
 left join geo_counts h on a.gvkey=h.gvkey and a.datadate=h.datadate
 left join tenure t on a.gvkey=t.gvkey and a.fyear=t.fyear
 left join gc_prev gp on a.gvkey=gp.gvkey and a.fyear=gp.fyear
 left join q4near q on a.gvkey=q.gvkey and a.fyear=q.fyear and a.datadate=q.datadate
 left join perm p on a.gvkey=p.gvkey and a.fyear=p.fyear and a.datadate=p.datadate
 left join mstats m on a.gvkey=m.gvkey and a.fyear=m.fyear and a.datadate=m.datadate;
quit;
data out.reg;
 set final0;
 length prev_curcd $3;
 prev_at=p1_at; prev_ni=p1_ni; prev_curcd=p1_curcd;
 if missing(opseg_raw) then opseg=1; else opseg=opseg_raw;
 if missing(geoseg_raw) then geoseg=1; else geoseg=geoseg_raw;
 weakness_norecord=.; weakness_unmatched=.;
 if missing(weakness_records) then do; weakness_norecord=0; weakness_unmatched=1; end;
 else if weakness_values=1 then do; weakness_norecord=weakness; weakness_unmatched=0; end;
 else if weakness_values=0 then weakness_unmatched=0;
 if gcreport_n ne 1 then gcreport=.;
 if prior_n ne 1 or prior_usable ne 1 or prior_values ne 1 then prior_gc=.;
 if ncur ne 12 then volatility=.;
 if nprior ne 12 then lagreturn=.;
 if not missing(lagreturn) then lagreturn=min(10,lagreturn);
 if nrdq ne 1 then reportlag=.;
 smallprofit=.; smallinc=.; smallprofit_020=.; smallprofit_030=.; smallprofit_040=.;
 smallinc_010=.; smallinc_015=.; smallinc_020=.;
 if currency_ok and p1_at>0 and not missing(ni) then do;
  smallprofit=(ni/p1_at>=0 and ni/p1_at<=.05);
  smallprofit_020=(ni/p1_at>=0 and ni/p1_at<=.02);
  smallprofit_030=(ni/p1_at>=0 and ni/p1_at<=.03);
  smallprofit_040=(ni/p1_at>=0 and ni/p1_at<=.04);
 end;
 if currency_ok and p1_at>0 and not missing(ni) and not missing(p1_ni) then do;
  smallinc=((ni-p1_ni)/p1_at>=0 and (ni-p1_ni)/p1_at<=.013);
  smallinc_010=((ni-p1_ni)/p1_at>=0 and (ni-p1_ni)/p1_at<=.010);
  smallinc_015=((ni-p1_ni)/p1_at>=0 and (ni-p1_ni)/p1_at<=.015);
  smallinc_020=((ni-p1_ni)/p1_at>=0 and (ni-p1_ni)/p1_at<=.020);
 end;
 keep gvkey fyear datadate aa_cik auditor_fkey firm office_key city state country sic2 sic2_primary sic2_strict sic2_header sic2_current
      client_audit client_total office_audit office_total lnoffice influence national_leader city_leader national_sich city_sich national_header city_header national_current city_current national_secure_first national_secure_other city_secure_first city_secure_other
      absacc absacc_alt weakness weakness_values weakness_records weakness_norecord weakness_unmatched opseg geoseg tenure_flag tenure_hist_flag tenure_flag_sl begin_date tenure_source history_years n_engage ns nl
      gcreport gcreport_n prior_gc prior_n prior_usable prior_values rdq nrdq reportlag npermno ncur nprior volatility lagreturn
      size sales_growth sales_vol_raw sales_vol_scaled sales_vol_growth cfo cfo_vol debt loss lagloss bankrupt cash mb
      ni p1_ni prev_ni prev_at curcd p1_curcd prev_curcd at csho prcc_f ceq currency_ok three_currency_ok
      smallprofit smallinc smallprofit_020 smallprofit_030 smallprofit_040 smallinc_010 smallinc_015 smallinc_020;
run;
proc sql;
 select fyear,count(*) as n, count(distinct gvkey) as firms,
   sum(missing(lnoffice)) as no_office_fee,sum(missing(influence)) as no_influence,
   sum(missing(absacc)) as no_jones,sum(missing(weakness)) as no_weakness,
   sum(weakness_values>1) as conflicting_weakness,sum(missing(weakness_records)) as no_weakness_record,
   sum(missing(weakness_norecord)) as no_counterfactual_weakness,
   sum(missing(national_leader)) as no_natleader,sum(missing(city_leader)) as no_cityleader,
   sum(missing(tenure_flag)) as missing_tenure_main,
   sum(missing(tenure_flag_sl)) as missing_tenure_with_sl,
   sum(ncur ne 12 or missing(ncur)) as no_12_current_returns,
   sum(nprior ne 12 or missing(nprior)) as no_12_prior_returns,
   sum(nrdq ne 1 or missing(nrdq)) as no_unique_q4_rdq,
   sum(prior_n ne 1 or missing(prior_n)) as no_prior_opinion
 from out.reg group by fyear;
 select count(*) as final_rows,count(distinct gvkey) as firms,
   sum(missing(sic2_primary)) as missing_primary_sic,sum(missing(sic2_strict)) as missing_strict_sic,
   sum(missing(sic2_header)) as missing_header_sic,sum(missing(weakness)) as missing_weakness,
   sum(missing(gcreport)) as missing_gcreport,sum(missing(prior_gc)) as missing_prior_gc,
   sum(missing(rdq)) as missing_rdq,sum(curcd ne 'USD' or prev_curcd ne 'USD') as currency_exception
 from out.reg;
quit;
