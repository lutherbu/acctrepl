options errorabend nodate nonumber;
libname out "private/data";
libname aa "%sysget(ACCTREPL_SAS_ROOT)/audit/audit_comp" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname seg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_seghist" access=readonly;

/* Read the first twelve approved columns from the frozen author ICFR.csv member. Its dates are day/month/year. */
data icfr_raw;
 length firm $120 keytxt $24 rpttxt $24 ntxt $24 btxt $40 etxt $40 ytxt $12 dtx $40
        sampletxt $24 totaltxt $24 gctxt $24 ictxt $24;
 infile "%sysget(JAR_ICFR_CSV)" dlm=',' dsd firstobs=2 lrecl=32767 truncover termstr=crlf;
 input firm :$120. keytxt :$24. rpttxt :$24. ntxt :$24. btxt :$40. etxt :$40.
       ytxt :$12. dtx :$40. sampletxt :$24. totaltxt :$24. gctxt :$24. ictxt :$24.;
 auditor_id=input(strip(keytxt),?? best32.);
 report_no=input(strip(rpttxt),?? best32.);
 no_reports=input(strip(ntxt),?? best32.);
 inspect_begin=input(strip(btxt),?? ddmmyy10.);
 inspect_end=input(strip(etxt),?? ddmmyy10.);
 inspect_year=input(strip(ytxt),?? best32.);
 report_date=input(strip(dtx),?? ddmmyy10.);
 sample_n=input(strip(sampletxt),?? best32.);
 total_def=input(strip(totaltxt),?? best32.);
 icfr_def=input(strip(ictxt),?? best32.);
 format inspect_begin inspect_end report_date date9.;
 keep firm auditor_id report_no no_reports inspect_begin inspect_end inspect_year report_date sample_n total_def icfr_def;
run;

/* Every printed inspection date must be read, and in order: begin, end, report. */
proc sql noprint;
select sum(missing(inspect_begin) or missing(inspect_end) or missing(report_date)),
       sum(inspect_begin>inspect_end), sum(inspect_end>report_date)
 into :date_missing trimmed,:date_begin_after_end trimmed,:date_end_after_report trimmed
from icfr_raw;
quit;
%macro check_dates;
 %if &date_missing ne 0 %then %do;
  %put ERROR: Some inspection dates could not be read as day/month/year.;
  %abort cancel;
 %end;
 %put NOTE: Inspection dates: missing=&date_missing begin_after_end=&date_begin_after_end end_after_report=&date_end_after_report.;
%mend;
%check_dates;

/* Screened-source auditor aliases normalize only the ICFR inspection key. */
data aud_alias;
 infile "private/ICFR_auditor_alias.csv" dlm=',' dsd firstobs=2 truncover;
 input old_key :best32. new_key :best32.;
run;
proc sql noprint;
select count(*),count(distinct old_key),
       sum(case when missing(old_key) or missing(new_key) then 1 else 0 end)
 into :alias_n trimmed,:alias_unique trimmed,:alias_missing trimmed
from aud_alias;
quit;
%macro check_alias;
 %if &alias_n ne 69 or &alias_unique ne 69 or &alias_missing ne 0 %then %do;
  %put ERROR: The private auditor crosswalk failed row-count, key-uniqueness or missing-key checks.;
  %abort cancel;
 %end;
 %put NOTE: Alias input integrity: rows=&alias_n distinct_old_keys=&alias_unique missing_keys=&alias_missing.;
%mend;
%check_alias;
proc sql;
create table icfr_date as
select coalesce(m.new_key,i.auditor_id) as auditor_key,
       i.report_date,
       count(*) as n_rows,
       count(distinct i.firm) as n_names,
       count(i.sample_n) as n_sample,
       min(i.sample_n) as sample_n,
       count(i.total_def) as n_total,
       min(i.total_def) as total_def,
       max(i.total_def) as total_def_max,
       count(i.icfr_def) as n_icfr,
       min(i.icfr_def) as icfr_def,
       max(i.icfr_def) as icfr_def_max
from icfr_raw as i left join aud_alias as m on i.auditor_id=m.old_key
where not missing(i.report_date)
group by calculated auditor_key,i.report_date;
quit;
data icfr_date;
 set icfr_date;
 usable=(n_names=1 and n_sample=n_rows and n_total=n_rows and n_icfr=n_rows
         and sample_n>0 and total_def=total_def_max and icfr_def=icfr_def_max);
 drop total_def_max icfr_def_max;
run;

/* Original auditor IC opinions: retain the original adverse/clean report and one earliest report per client/FYE. */
data icop_raw;
 set aa.feed11_sox_404_internal_controls(
     keep=company_fkey fye_ic_op sig_date_ic_op ic_op_type ic_is_effective is_nth_restate auditor_fkey);
 if fye_ic_op>='01jan2004'd and fye_ic_op<='31dec2013'd
    and lowcase(strip(ic_op_type))='a' and is_nth_restate=0
    and upcase(strip(ic_is_effective)) in ('Y','N');
 ciknum=input(strip(company_fkey),?? best32.);
 if ciknum<=0 then delete;
 cik=put(ciknum,z10.);
 fye=fye_ic_op;
 sigdate=sig_date_ic_op;
 fy=year(fye);
 sigyear=year(sigdate);
 auditor_ic=auditor_fkey;
 icop=(upcase(strip(ic_is_effective))='N');
 format fye sigdate date9.;
 keep cik ciknum fye sigdate fy sigyear auditor_ic icop;
run;
proc sort data=icop_raw out=icop_sort;
 by cik fye sigdate auditor_ic;
run;
data icop_one;
 set icop_sort;
 by cik fye;
 if first.fye;
run;

/* Original audit opinion rows provide the auditor key and market capitalization. */
data op_raw;
 set aa.feed34_revised_audit_opinions(
     keep=company_fkey fiscal_year_end_op sig_date_of_op is_nth_add_op auditor_fkey
          matchfy_balsh_assets matchfy_tso_markcap);
 if fiscal_year_end_op>='01jan2004'd and fiscal_year_end_op<='31dec2013'd and is_nth_add_op=0;
 ciknum=input(strip(company_fkey),?? best32.);
 if ciknum<=0 then delete;
 cik=put(ciknum,z10.);
 fye=fiscal_year_end_op;
 sigdate=sig_date_of_op;
 fy=year(fye);
 auditor_key=auditor_fkey;
 keep cik fye sigdate fy auditor_key matchfy_balsh_assets matchfy_tso_markcap;
run;
proc sql;
create table op_key as
select cik,fye,sigdate,auditor_key,
       count(*) as op_rows,
       count(matchfy_tso_markcap) as n_mcap,
       count(distinct matchfy_tso_markcap) as distinct_mcap,
       max(matchfy_tso_markcap) as mcap,
       max(matchfy_balsh_assets) as bal_assets
from op_raw
group by cik,fye,sigdate,auditor_key;
quit;
data op_key;
 set op_key;
 op_conflict=(distinct_mcap>1);
run;

/* Match the internal-control opinion to the same client, FYE, auditor key and signature date. */
proc sql;
create table panel0 as
select i.cik,i.ciknum,i.fye,i.fy,i.sigdate,i.sigyear,i.icop,i.auditor_ic,
       o.auditor_key,o.mcap,o.bal_assets,o.op_rows,o.op_conflict,
       (not missing(o.auditor_key)) as f34_match
from icop_one as i
left join op_key as o
  on i.cik=o.cik and i.fye=o.fye and i.sigdate=o.sigdate and i.auditor_ic=o.auditor_key;
quit;

/* Audit fee rows are matched on exact CIK, FYE and auditor key. */
data fee_raw;
 set aa.feed03_audit_fees(keep=company_fkey fiscal_year_ended auditor_fkey audit_fees non_audit_fees);
 if fiscal_year_ended>='01jan2004'd and fiscal_year_ended<='31dec2013'd;
 ciknum=input(strip(company_fkey),?? best32.);
 if ciknum<=0 then delete;
 cik=put(ciknum,z10.);
 fye=fiscal_year_ended;
 auditor_key=auditor_fkey;
 keep cik fye auditor_key audit_fees non_audit_fees;
run;
proc sql;
create table fee_key as
select cik,fye,auditor_key,count(*) as fee_rows,
       count(distinct audit_fees) as n_audit_values,
       count(distinct non_audit_fees) as n_nas_values,
       max(audit_fees) as audit_fees,
       max(non_audit_fees) as non_audit_fees
from fee_raw
group by cik,fye,auditor_key;
quit;
data fee_key;
 set fee_key;
 fee_conflict=(n_audit_values>1 or n_nas_values>1);
run;

/* Compustat controls: select one consolidated industrial company record per CIK/calendar year. */
data funda_raw;
 set comp.funda(keep=gvkey datadate indfmt consol datafmt popsrc cik at acqcshi acqgdwl
                    rca rceps rcp rcd revt invt ni sstk dltis fca);
 if indfmt='INDL' and consol='C' and datafmt='STD' and popsrc='D'
    and datadate>='01jan2003'd and datadate<='31dec2013'd;
 ciknum=input(strip(cik),?? best32.);
 if ciknum<=0 then delete;
 cik=put(ciknum,z10.);
 fye=datadate;
 fy=year(datadate);
 keep cik gvkey fye fy at acqcshi acqgdwl rca rceps rcp rcd revt invt ni sstk dltis fca;
run;
proc sort data=funda_raw out=funda_sort;
 by cik fy fye gvkey;
run;
data funda_one;
 set funda_sort;
 by cik fy;
 if first.fy;
run;
proc sql;
create table funda_prev as
select a.*,p.revt as prev_revt
from funda_one as a
left join funda_one as p on a.cik=p.cik and p.fy=a.fy-1;
create table seg_count as
select f.cik,f.fy,count(*) as busseg
from funda_one as f inner join seg.wrds_segmerged as s
  on f.gvkey=s.gvkey and f.fye=s.datadate and s.stype='BUSSEG'
group by f.cik,f.fy;
quit;
proc sort data=funda_prev; by cik fy; run;
proc sort data=seg_count; by cik fy; run;
data controls;
 merge funda_prev(in=a) seg_count;
 by cik fy;
 if a;
 acq=0;
 if not missing(acqcshi) or not missing(acqgdwl) then acq=1;
 restruct=0;
 if not missing(rca) or not missing(rceps) or not missing(rcp) or not missing(rcd) then restruct=1;
 if not missing(ni) then loss=(ni<0); else loss=.;
 if not missing(at) and at ne 0 then inventory=invt/at; else inventory=.;
 sstk0=coalesce(sstk,0);
 dltis0=coalesce(dltis,0);
 if not missing(at) and at ne 0 then xtfin=(sstk0+dltis0)/at; else xtfin=.;
 if not missing(fca) then foreign=(fca ne 0); else foreign=.;
 if not missing(revt) and not missing(prev_revt) and (revt+prev_revt) ne 0
    then salesg=2*(revt-prev_revt)/(revt+prev_revt);
    else salesg=.;
 keep cik fy gvkey fye at acq restruct loss inventory xtfin foreign salesg busseg;
run;

/* Join controls by CIK/calendar year and form author-code winsorized inputs. */
proc sql;
create table panel1 as
select p.*,c.gvkey,c.at,c.acq,c.restruct,c.loss,c.inventory,c.xtfin,c.foreign,c.salesg,c.busseg,
       (not missing(c.gvkey)) as funda_match,
       (not missing(c.busseg)) as segment_match,
       f.audit_fees,f.non_audit_fees,f.fee_rows,f.fee_conflict,
       (not missing(f.auditor_key)) as fee_match
from panel0 as p
left join controls as c on p.cik=c.cik and p.fy=c.fy
left join fee_key as f on p.cik=f.cik and p.fye=f.fye and p.auditor_key=f.auditor_key;
quit;
data panel1;
 set panel1;
 if not missing(audit_fees) and audit_fees>0 then lnaf=log(audit_fees); else lnaf=.;
 if not missing(non_audit_fees) and (1+non_audit_fees)>0 then lnnas=log(1+non_audit_fees); else lnnas=.;
 if not missing(mcap) and mcap>0 then lnmktval=log(1+mcap/1000); else lnmktval=.;
run;
proc univariate data=panel1 noprint;
 var salesg;
 output out=cut_sales pctlpts=1 99 pctlpre=sg_;
run;
proc univariate data=panel1 noprint;
 var xtfin;
 output out=cut_xtfin pctlpts=1 99 pctlpre=xt_;
run;
proc univariate data=panel1 noprint;
 var busseg;
 output out=cut_busseg pctlpts=1 99 pctlpre=seg_;
run;
data cutoffs;
 merge cut_sales cut_xtfin cut_busseg;
run;
data panel2;
 if _n_=1 then set cutoffs;
 set panel1;
 if not missing(salesg) then wsalesg=max(sg_1,min(salesg,sg_99)); else wsalesg=.;
 if not missing(xtfin) then wxtfin=max(xt_1,min(xtfin,xt_99)); else wxtfin=.;
 if not missing(busseg) then wbusseg=max(seg_1,min(busseg,seg_99)); else wbusseg=.;
 if missing(inventory) then inventory=0;
 if missing(wxtfin) then wxtfin=0;
 if missing(wsalesg) then wsalesg=0;
 if missing(wbusseg) then wbusseg=0;
 if missing(acq) then acq=0;
 if missing(restruct) then restruct=0;
 if missing(loss) then loss=0;
 if missing(foreign) then foreign=0;
 drop sg_1 sg_99 xt_1 xt_99 seg_1 seg_99;
run;

/* Rank matched auditor keys over the 2004–2013 source panel for the author dummy-range diagnostic. */
proc sort data=panel2(keep=auditor_key where=(not missing(auditor_key)))
          out=aud_keys nodupkey;
 by auditor_key;
run;
data aud_keys;
 set aud_keys;
 aud_rank=_n_;
run;
proc sql;
create table panel3 as
select p.*,a.aud_rank
from panel2 as p left join aud_keys as a on p.auditor_key=a.auditor_key;
quit;

/* Restatements announced after the original opinion signature and by May 31, 2015. */
data rest_raw;
 set aa.feed39_financial_restatements(keep=company_fkey event_date res_begin_date_num res_end_date_num);
 if not missing(event_date) and event_date<='31may2015'd
    and res_end_date_num>='01jan2010'd and res_begin_date_num<='31dec2013'd;
 ciknum=input(strip(company_fkey),?? best32.);
 if ciknum<=0 then delete;
 cik=put(ciknum,z10.);
 keep cik event_date res_begin_date_num res_end_date_num;
run;

/* Auditor departures: announcement/file date for the paper and appendix definitions; dismissal date for the source-code window. */
data change_raw;
 set aa.feed02_auditor_changes(keep=company_fkey auditor_resigned file_date dismiss_date);
 if auditor_resigned=1;
 ciknum=input(strip(company_fkey),?? best32.);
 if ciknum<=0 then delete;
 cik=put(ciknum,z10.);
 keep cik file_date dismiss_date;
run;

/* The sample is fiscal years 2010–2013; matching uses the opinion signature date. */
proc sql;
create table target0 as
select * from panel3 where fy>=2010 and fy<=2013;
create table prior_fye as
select c.cik,c.fye,max(p.fye) as prior_fye format=date9.
from target0 as c left join panel3 as p
  on c.cik=p.cik and p.fy=c.fy-1 and p.fye<c.fye
group by c.cik,c.fye;
create table lag_table as
select c.cik,c.fye,p.icop as icop_lag
from target0 as c left join prior_fye as q
  on c.cik=q.cik and c.fye=q.fye
left join panel3 as p
  on c.cik=p.cik and not missing(q.prior_fye) and p.fye=q.prior_fye;
create table latest_report as
select t.cik,t.fye,t.sigdate,t.auditor_key,max(r.report_date) as report_date format=date9.
from target0 as t left join icfr_date as r
  on t.auditor_key=r.auditor_key and r.report_date<=t.sigdate
group by t.cik,t.fye,t.sigdate,t.auditor_key;
create table target1 as
select t.*,l.icop_lag,r.report_date,
       d.sample_n,d.total_def,d.icfr_def,d.usable as report_usable,
       case when d.usable=1 and d.sample_n>0 then d.icfr_def/d.sample_n else . end as post_ic_pct,
       case when d.usable=1 and d.sample_n>0 then (d.total_def-d.icfr_def)/d.sample_n else . end as post_nonic_pct
from target0 as t
left join lag_table as l on t.cik=l.cik and t.fye=l.fye
left join latest_report as r on t.cik=r.cik and t.fye=r.fye and t.sigdate=r.sigdate and t.auditor_key=r.auditor_key
left join icfr_date as d on t.auditor_key=d.auditor_key and r.report_date=d.report_date;
create table mis_flags as
select distinct t.cik,t.fye,1 as misstate
from target1 as t inner join rest_raw as r on t.cik=r.cik
where r.event_date>t.sigdate and r.res_begin_date_num<=t.fye and t.fye<=r.res_end_date_num;
create table resign_flags as
select t.cik,t.fye,t.sigdate,
       max(case when c.file_date>intnx('year',t.fye,-1,'same') and c.file_date<=t.fye then 1 else 0 end) as resign_paper,
       max(case when c.file_date>t.sigdate-365 and c.file_date<=t.sigdate then 1 else 0 end) as resign_appendix,
       max(case when c.dismiss_date>t.sigdate-365 and c.dismiss_date<=t.sigdate then 1 else 0 end) as recent_resign
from target1 as t left join change_raw as c on t.cik=c.cik
group by t.cik,t.fye,t.sigdate;
create table final0 as
select t.*,coalesce(m.misstate,0) as misstate,
       coalesce(r.resign_paper,0) as resign_paper,
       coalesce(r.resign_appendix,0) as resign_appendix,
       coalesce(r.recent_resign,0) as recent_resign
from target1 as t
left join mis_flags as m on t.cik=m.cik and t.fye=m.fye
left join resign_flags as r on t.cik=r.cik and t.fye=r.fye and t.sigdate=r.sigdate;
quit;
data final;
 set final0;
 array author_fe[8] aud_1-aud_7 aud_9;
 do _j=1 to 7; author_fe[_j]=(aud_rank=_j); end;
 author_fe[8]=(aud_rank=9);
 drop _j;
 complete=0;
 if not missing(icop) and not missing(post_ic_pct) and not missing(post_nonic_pct)
    and not missing(icop_lag) and not missing(misstate) and not missing(resign_paper)
    and not missing(lnmktval) and not missing(lnaf) and not missing(lnnas)
    and not missing(loss) and not missing(wbusseg) and not missing(wsalesg)
    and not missing(wxtfin) and not missing(acq) and not missing(restruct)
    and not missing(inventory) and not missing(foreign) and not missing(auditor_key)
    and not missing(sigyear) and not missing(ciknum)
    and coalesce(op_conflict,0)=0 and coalesce(fee_conflict,0)=0 then complete=1;
run;

/* Aggregate key-cardinality checks for source groupings and each sample join. */
%macro keycheck(ds,keys,label);
 proc sql noprint;
  create table _keycheck as select &keys,count(*) as n from &ds group by &keys having calculated n>1;
  select count(*),coalesce(sum(n-1),0) into :_dupkeys trimmed,:_extrarows trimmed from _keycheck;
  select count(*) into :_nrows trimmed from &ds;
 quit;
 %put NOTE: REVIEW_KEYCHECK &label rows=&_nrows duplicated_keys=&_dupkeys excess_rows=&_extrarows.;
%mend;
%keycheck(icop_one,%str(cik,fye),icop_one_cik_fye)
%keycheck(op_key,%str(cik,fye,sigdate,auditor_key),op_key_full)
%keycheck(icfr_date,%str(auditor_key,report_date),icfr_auditor_date)
%keycheck(target0,%str(cik,fye),target0_cik_fye)
%keycheck(latest_report,%str(cik,fye,sigdate,auditor_key),latest_report_full)
%keycheck(lag_table,%str(cik,fye),lag_table_cik_fye)
%keycheck(target1,%str(cik,fye),target1_cik_fye)
%keycheck(final,%str(cik,fye),final_cik_fye)

/* Aggregate only: no firm-level data or native logs are exported. */
proc sql;
create table attr_y as
select fy,
       count(*) as icop_rows,
       sum(f34_match) as exact_opinion_match,
       sum(coalesce(op_conflict,0)) as opinion_value_conflict,
       sum(coalesce(fee_conflict,0)) as fee_value_conflict,
       sum(not missing(report_date)) as dated_inspection_match,
       sum(not missing(post_ic_pct) and not missing(post_nonic_pct)) as usable_inspection_rates,
       sum(not missing(icop_lag)) as lagged_opinion,
       sum(not missing(lnaf) and not missing(lnnas)) as both_fee_logs,
       sum(funda_match) as compustat_match,
       sum(complete) as complete_case
from final
group by fy;
create table attr_total as
select 9999 as fy,
       count(*) as icop_rows,
       sum(f34_match) as exact_opinion_match,
       sum(coalesce(op_conflict,0)) as opinion_value_conflict,
       sum(coalesce(fee_conflict,0)) as fee_value_conflict,
       sum(not missing(report_date)) as dated_inspection_match,
       sum(not missing(post_ic_pct) and not missing(post_nonic_pct)) as usable_inspection_rates,
       sum(not missing(icop_lag)) as lagged_opinion,
       sum(not missing(lnaf) and not missing(lnnas)) as both_fee_logs,
       sum(funda_match) as compustat_match,
       sum(complete) as complete_case
from final;
create table attrition as
select * from attr_y union all select * from attr_total;
select count(*) as target_rows, count(distinct cik||put(fye,yymmddn8.)) as client_years,
       sum(complete) as complete_candidates, sum(misstate) as restated_client_years,
       sum(resign_paper) as fiscal_year_resignations, sum(recent_resign) as recent_resignations
from final;
quit;
data attrition_public;
 length period $10;
 retain period observations exact_opinion_match opinion_value_conflict fee_value_conflict
        dated_inspection_match usable_inspection_rates lagged_opinion both_fee_logs
        compustat_match complete_case;
 set attrition;
 if fy=9999 then period='All years'; else period=put(fy,4.);
 observations=icop_rows;
 drop fy icop_rows;
run;
proc export data=attrition_public outfile="tables/sample_attrition.csv" dbms=csv replace;
run;
data out.reg;
 set final;
 label icop='Adverse internal-control opinion'
       post_ic_pct='DEF_IC: ICFR deficiencies / audits examined'
       post_nonic_pct='DEF_NOT_IC: other deficiencies / audits examined'
       icop_lag='Lagged adverse internal-control opinion'
       misstate='Subsequent financial-statement restatement'
       resign_paper='Auditor resignation announced in fiscal year ending at FYE'
       resign_appendix='Auditor resignation announced in 365 days before signature'
       recent_resign='Resignation within 365 days before signature'
       lnmktval='Log market capitalization'
       lnaf='Log audit fees'
       lnnas='Log one plus non-audit fees'
       loss='Net loss indicator'
       wbusseg='Winsorized business segment count'
       wsalesg='Winsorized symmetric sales growth'
       wxtfin='Winsorized external financing / assets'
       acq='Acquisition indicator'
       restruct='Restructuring indicator'
       inventory='Inventory / assets'
       foreign='Foreign currency translation indicator'
       auditor_key='Audit firm key'
       sigyear='Signature year'
       aud_1='Source auditor category rank 1'
       aud_2='Source auditor category rank 2'
       aud_3='Source auditor category rank 3'
       aud_4='Source auditor category rank 4'
       aud_5='Source auditor category rank 5'
       aud_6='Source auditor category rank 6'
       aud_7='Source auditor category rank 7'
       aud_9='Source auditor category rank 9';
run;
