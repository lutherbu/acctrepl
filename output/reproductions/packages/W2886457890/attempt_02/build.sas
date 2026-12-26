options nocenter nodate nonumber errorabend linesize=160 msglevel=i;
%let ar=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&ar./comp/d_na" access=readonly;
libname crsp "&ar./crsp/a_stock" access=readonly;
libname ccm "&ar./crsp/a_ccm" access=readonly;
libname wrds "&ar./sec/premium/itemized" access=readonly;
libname sec "&ar./sec/common" access=readonly;
libname aud "&ar./audit/corp_legal" access=readonly;
libname auc "&ar./audit/audit_comp" access=readonly;
libname out "data";

data comp_raw;
  set comp.funda;
  where indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
    and fic='USA' and fyear between 2004 and 2011;
  keep gvkey fyear datadate sich at sale ni ib ceq che ch dltt dlc csho prcc_f au;
run;
proc sort data=comp_raw out=compa nodupkey;
  by gvkey fyear datadate;
run;
data compa;
  set compa;
  by gvkey fyear;
  if last.fyear;
  sic3=floor(sich/10);
  if nmiss(prcc_f,csho)=0 then mve=abs(prcc_f)*csho;
run;

filename txdir 'runtime/text';
data _null_;
  length made $256;
  did=dopen('txdir');
  if did=0 then do;
    made=dcreate('text','runtime');
    if missing(made) then abort abend;
  end;
  else rc=dclose(did);
run;
filename txdir clear;

proc sql;
  create table sec_raw as
  select distinct s.cik, s.gvkey, s.accession, compress(s.accession,,'kd') as accdigits length=18,
         upcase(strip(s.form)) as form length=16, s.fdate, s.rdate,
         year(s.rdate) as fyear, s.item, s.regcount, s.totalwords
  from wrds.sec_item_scores as s
  where not missing(s.cik) and not missing(s.accession) and not missing(s.rdate)
    and s.rdate between '01jan2004'd and '31dec2011'd;

  create table sec_link as
  select d.cik, d.gvkey as score_gvkey, d.accession, d.accdigits, d.form, d.fdate, d.rdate,
         d.fyear, d.item, d.regcount, d.totalwords,
         count(distinct w.gvkey) as linkn, max(w.gvkey) as linkgv length=6
  from sec_raw as d left join sec.wciklink_gvkey as w
    on d.cik=w.cik
   and (missing(w.link_start_date) or w.link_start_date<=d.rdate)
   and (missing(w.link_end_date) or w.link_end_date>=d.rdate)
  group by d.cik, d.gvkey, d.accession, d.accdigits, d.form, d.fdate, d.rdate,
           d.fyear, d.item, d.regcount, d.totalwords;

  create table sec_docs0 as
  select distinct cik, linkgv as gvkey length=6, accession, accdigits, form, fdate, rdate, fyear
  from sec_link
  where linkn=1 and not missing(linkgv)
    and (missing(score_gvkey) or score_gvkey=linkgv);

  create table docs_comp as
  select d.* from sec_docs0 as d inner join compa as c
    on d.gvkey=c.gvkey and d.fyear=c.fyear and abs(d.rdate-c.datadate)<=31;

  create table item0 as
  select distinct cik, linkgv as gvkey length=6, accession, accdigits, fdate, rdate,
         fyear, totalwords as itemwords
  from sec_link
  where linkn=1 and not missing(linkgv) and score_gvkey=linkgv
    and form='10-K' and upcase(strip(item))='1A' and regcount=1 and totalwords>0;

  create table item_comp0 as
  select d.* from item0 as d inner join compa as c
    on d.gvkey=c.gvkey and d.fyear=c.fyear and abs(d.rdate-c.datadate)<=31;

  create table item_counts as
  select gvkey, fyear, count(distinct accdigits) as nacc
  from item_comp0 group by gvkey, fyear;

  create table item_unique as
  select d.* from item_comp0 as d inner join item_counts as n
    on d.gvkey=n.gvkey and d.fyear=n.fyear and n.nacc=1;
quit;
proc sort data=item_unique out=doc_sorted nodupkey;
  by gvkey fyear accession;
run;
data docidx;
  set doc_sorted;
  docid=_n_;
run;

proc sql;
  create table pilot_firms as
  select gvkey, count(distinct fyear) as years
  from docidx group by gvkey having calculated years>=2;
quit;
proc sort data=pilot_firms; by gvkey; run;
data pilot_firms_small;
  set pilot_firms;
  if _n_<=20;
run;
proc sql noprint;
  select count(distinct gvkey) into :pilot_firms_n from pilot_firms_small;
  create table pilotidx as
  select d.* from docidx as d inner join pilot_firms_small as f
    on d.gvkey=f.gvkey;
quit;
filename pilotls 'runtime/text/pilot.tsv' encoding='us-ascii';
data _null_;
  set pilotidx;
  file pilotls lrecl=512;
  if _n_=1 then put 'docid' '09'x 'fyear' '09'x 'gvkey' '09'x 'cik' '09'x
    'accession' '09'x 'fdate' '09'x 'rdate' '09'x 'itemwords';
  put docid z10. '09'x fyear z4. '09'x gvkey $6. '09'x cik $10. '09'x
    accession $20. '09'x fdate yymmddn8. '09'x rdate yymmddn8. '09'x itemwords best12.;
run;
filename pilotpp pipe 'python3 -I -B scripts/text_build.py score runtime/text/pilot.tsv 2>runtime/text/pilot.err' encoding='utf-8';
data pilotdocs pilotpairs;
  length line $32767 kind $12 docstatus $24 gvkey $6 pairstatus $16;
  infile pilotpp lrecl=32767 truncover;
  input line $char32767.;
  kind=scan(line,1,'09'x);
  if kind='DOC' then do;
    docid=input(scan(line,2,'09'x),best32.);
    docstatus=scan(line,3,'09'x);
    nstart=input(scan(line,6,'09'x),best32.);
    nstop=input(scan(line,7,'09'x),best32.);
    recovered=input(scan(line,11,'09'x),best32.);
    output pilotdocs;
  end;
  else if kind='PAIR' then do;
    gvkey=scan(line,2,'09'x);
    leftfy=input(scan(line,3,'09'x),best32.);
    pairstatus=scan(line,6,'09'x);
    if pairstatus='ok' then cosine=input(scan(line,7,'09'x),best32.);
    else cosine=.;
    output pilotpairs;
  end;
run;
filename pilotpp clear;
filename pilotls clear;
proc sql noprint;
  select count(*) into :pilot_n from pilotdocs;
  select count(*) into :pilot_ok from pilotdocs where docstatus='ok';
  select count(*) into :pilot_pair from pilotpairs where pairstatus='ok' and not missing(cosine);
quit;
title 'Short exact-file text and cosine smoke test';
proc sql;
  select &pilot_firms_n as pilot_firms, count(*) as exact_documents,
         sum(docstatus='ok') as valid_sections, sum(nstart>1) as multiple_item1a_starts,
         sum(nstop>1) as multiple_item1b_or_item2_stops,
         sum(nstart>1 and nstop>1) as repeated_heading_documents,
         sum(docstatus='cross_reference') as cross_reference_sections,
         sum(recovered=1) as wordcount_recovered_sections
  from pilotdocs;
  select docstatus, count(*) as documents from pilotdocs group by docstatus;
  select count(*) as adjacent_pairs, sum(pairstatus='ok') as valid_cosines
  from pilotpairs;
  select pairstatus, count(*) as pairs from pilotpairs group by pairstatus;
quit;
title;
data _null_;
  if &pilot_n<2 or &pilot_ok<2 or &pilot_pair<1 or &pilot_firms_n<2 then abort abend;
run;

proc sql;
  create table filing_counts as
  select fyear, count(*) as tenk_filers, count(distinct gvkey) as tenk_gvkeys
  from docs_comp where form='10-K' and fyear between 2005 and 2011
  group by fyear;
  create table item_counts_year as
  select fyear, count(*) as item_docs, count(distinct gvkey) as item_firms
  from docidx group by fyear;
quit;
title 'Exact 10-K and Item 1A coverage after dated CIK/GVKEY and Compustat checks';
proc print data=filing_counts noobs; run;
proc print data=item_counts_year noobs; run;
title;

proc sql;
  create table comp_period as
  select c.gvkey, c.fyear, c.datadate, p.datadate as prevdate
  from compa as c left join compa as p
    on c.gvkey=p.gvkey and p.fyear=c.fyear-1
  where c.fyear between 2005 and 2011 and not missing(p.datadate);

  create table comp_ccm as
  select c.gvkey, c.fyear, c.prevdate, c.datadate,
         l.lpermno as permno, l.linkdt, l.linkenddt
  from comp_period as c inner join ccm.ccmxpf_linktable as l
    on l.gvkey=c.gvkey
   and l.linktype in ('LC','LU') and l.linkprim in ('P','C') and l.usedflag=1
   and (missing(l.linkdt) or l.linkdt<=c.datadate)
   and (missing(l.linkenddt) or l.linkenddt>c.prevdate);

  create table month_link0 as
  select c.gvkey, c.fyear, m.date, m.permno, m.ret, i.vwretd, i.sprtrn
  from comp_ccm as c inner join crsp.msf as m
    on m.permno=c.permno and m.date>c.prevdate and m.date<=c.datadate
   and intck('month',c.prevdate,m.date) between 1 and 12
   and (missing(c.linkdt) or c.linkdt<=m.date)
   and (missing(c.linkenddt) or c.linkenddt>=m.date)
  inner join crsp.msi as i on m.date=i.date;

  create table month_link as
  select gvkey, fyear, date, count(distinct permno) as permn,
         max(ret) as ret, max(vwretd) as vwretd, max(sprtrn) as sprtrn
  from month_link0 group by gvkey, fyear, date;

  create table market_linked as
  select gvkey, fyear, date, ret, vwretd, sprtrn
  from month_link where permn=1;
  create table market_n as
  select gvkey, fyear, count(*) as months,
         sum(not missing(ret) and not missing(vwretd) and not missing(sprtrn)) as complete_months
  from market_linked group by gvkey, fyear;
  create table market_complete as
  select m.* from market_linked as m inner join market_n as n
    on m.gvkey=n.gvkey and m.fyear=n.fyear and n.months=12 and n.complete_months=12;
quit;
proc sort data=market_complete; by gvkey fyear date; run;
proc reg data=market_complete noprint;
  by gvkey fyear;
  model ret=vwretd;
  output out=resid_vw r=eps_vw;
run;
quit;
proc means data=resid_vw noprint;
  by gvkey fyear;
  var eps_vw;
  output out=std_vw(drop=_type_ _freq_) std=stdret_vw;
run;
proc reg data=market_complete noprint;
  by gvkey fyear;
  model ret=sprtrn;
  output out=resid_sp r=eps_sp;
run;
quit;
proc means data=resid_sp noprint;
  by gvkey fyear;
  var eps_sp;
  output out=std_sp(drop=_type_ _freq_) std=stdret_sp;
run;
data annualret;
  set market_complete;
  by gvkey fyear;
  retain prod n;
  if first.fyear then do; prod=1; n=0; end;
  prod=prod*(1+ret); n+1;
  if last.fyear then do;
    if n=12 then return=prod-1;
    else return=.;
    output;
  end;
  keep gvkey fyear return;
run;
proc sort data=annualret nodupkey; by gvkey fyear; run;
proc sort data=std_vw; by gvkey fyear; run;
proc sort data=std_sp; by gvkey fyear; run;
data market_stats;
  merge annualret std_vw std_sp;
  by gvkey fyear;
run;
title 'Date-valid monthly CRSP market-model support';
proc sql;
  select fyear, count(*) as firm_years, sum(months=12) as twelve_month_links,
         sum(complete_months=12) as twelve_month_complete
  from market_n group by fyear order by fyear;
  select fyear, count(*) as firm_years, mean(return) as mean_fy_return,
         mean(stdret_vw) as mean_stdret_vw, mean(stdret_sp) as mean_stdret_sp
  from market_stats group by fyear order by fyear;
quit;
title;


proc sql;
  create table letter_join0 as
  select a.cl_con_id, a.company_fkey, a.cl_letter_ftpfilekey,
         a.file_date, a.file_dis_date, a.iss_riskfact_keys,
         a.list_form_fkey_ed, a.list_file_date_ed, a.list_http_nmetext_ed,
         a.list_ciks_reclet,
         b.first_letter_fkey, b.first_letter_date,
         b.list_ref_ftp_fkey
  from aud.feed25_comment_letters as a inner join aud.feed26_comment_letter_conversati as b
    on a.cl_con_id=b.cl_con_id and a.company_fkey=b.company_fkey
   and a.cl_letter_ftpfilekey=b.first_letter_fkey
  where a.form_fkey='UPLOAD' and a.file_date between '01jan1996'd and '31dec2013'd;
quit;
data letters;
  set letter_join0;
  risk=(not missing(iss_riskfact_keys));
  ref10=(prxmatch('/(^|[|,; ])10[- ]?K($|[ |,;\/])/i',strip(list_form_fkey_ed))>0);
  dis_date=.;
  dis_date=input(substrn(strip(file_dis_date),1,10),??yymmdd10.);
  if missing(dis_date) then dis_date=input(scan(file_dis_date,1,' '),??anydtdte.);
  format file_date first_letter_date dis_date date9.;
run;

data refparts;
  set letters;
  length reference $64 refdigits $18;
  retain refre;
  array reftext[2] $ list_http_nmetext_ed list_ref_ftp_fkey;
  if _n_=1 then refre=prxparse('/[0-9]{10}[-_]?[0-9]{2}[-_]?[0-9]{6}/');
  do ref_source=1 to 2;
    start=1; stop=lengthn(reftext[ref_source]);
    if stop>0 then call prxnext(refre,start,stop,reftext[ref_source],pos,len);
    else pos=0;
    do while(pos>0);
      reference=substr(reftext[ref_source],pos,len);
      refdigits=compress(reference,,'kd');
      output;
      call prxnext(refre,start,stop,reftext[ref_source],pos,len);
    end;
  end;
  keep cl_con_id company_fkey cl_letter_ftpfilekey first_letter_fkey
       first_letter_date file_date dis_date risk ref10 ref_source refdigits;
run;

data recipient_parts;
  set letters;
  length cik $10;
  retain cikre;
  if _n_=1 then cikre=prxparse('/[0-9]{1,10}/');
  start=1; stop=lengthn(list_ciks_reclet);
  if stop>0 then call prxnext(cikre,start,stop,list_ciks_reclet,pos,len);
  else pos=0;
  do while(pos>0);
    ciknum=input(substr(list_ciks_reclet,pos,len),??best32.);
    if not missing(ciknum) and ciknum>0 then do;
      cik=put(ciknum,z10.);
      output;
    end;
    call prxnext(cikre,start,stop,list_ciks_reclet,pos,len);
  end;
  keep cl_con_id company_fkey cl_letter_ftpfilekey first_letter_fkey
       first_letter_date dis_date risk cik;
run;
proc sort data=recipient_parts out=recipient nodupkey;
  by cl_con_id company_fkey cl_letter_ftpfilekey first_letter_fkey cik;
run;

proc sql;
  create table refcandidate as
  select distinct r.cl_con_id, r.company_fkey, r.cl_letter_ftpfilekey,
         r.first_letter_fkey, r.first_letter_date, r.file_date, r.dis_date,
         r.risk, r.ref10, r.ref_source, r.refdigits, d.cik, d.gvkey,
         d.form, d.fyear, d.rdate, d.fdate
  from refparts as r inner join recipient as q
    on r.cl_con_id=q.cl_con_id and r.company_fkey=q.company_fkey
   and r.cl_letter_ftpfilekey=q.cl_letter_ftpfilekey
   and r.first_letter_fkey=q.first_letter_fkey
  inner join sec_docs0 as d
    on r.refdigits=d.accdigits and q.cik=d.cik;

  create table refmatch as
  select * from refcandidate
  where not missing(first_letter_date) and not missing(fdate)
    and fdate<=first_letter_date;

  create table riskrefs as
  select distinct r.*
  from refmatch as r inner join item_comp0 as i
    on r.refdigits=compress(i.accession,,'kd') and r.cik=i.cik
   and r.gvkey=i.gvkey and r.fyear=i.fyear
  where r.form='10-K';

  create table letter_cik_match as
  select distinct cl_con_id, company_fkey, cl_letter_ftpfilekey, first_letter_fkey, cik
  from refmatch where ref_source=1;

  create table comment_any as
  select gvkey, fyear,
         max(1) as any_letter,
         max(case when form ne '10-K' then 1 else 0 end) as other_letter
  from refmatch where ref_source=1 group by gvkey, fyear;

  create table comment_risk as
  select gvkey, fyear,
         max(case when form='10-K' and risk=1 then 1 else 0 end) as risk10k,
         max(case when form='10-K' and risk=0 then 1 else 0 end) as nonrisk10k,
         min(case when form='10-K' and risk=1 then first_letter_date else . end) as risk_first_date format=date9.,
         min(case when form='10-K' and risk=1 then dis_date else . end) as risk_release format=date9.
  from riskrefs where ref_source=1 group by gvkey, fyear;

  create table comment_fy as
  select a.gvkey, a.fyear, a.any_letter, r.risk10k, r.nonrisk10k,
         a.other_letter, r.risk_first_date, r.risk_release
  from comment_any as a left join comment_risk as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear;

  create table comment_any_conv as
  select gvkey, fyear, max(1) as any_letter,
         max(case when form ne '10-K' then 1 else 0 end) as other_letter
  from refmatch where ref_source=2 group by gvkey, fyear;

  create table comment_risk_conv as
  select gvkey, fyear,
         max(case when form='10-K' and risk=1 then 1 else 0 end) as risk10k,
         max(case when form='10-K' and risk=0 then 1 else 0 end) as nonrisk10k,
         min(case when form='10-K' and risk=1 then first_letter_date else . end) as risk_first_date format=date9.,
         min(case when form='10-K' and risk=1 then dis_date else . end) as risk_release format=date9.
  from riskrefs where ref_source=2 group by gvkey, fyear;

  create table comment_fy_conv as
  select a.gvkey, a.fyear, a.any_letter, r.risk10k, r.nonrisk10k,
         a.other_letter, r.risk_first_date, r.risk_release
  from comment_any_conv as a left join comment_risk_conv as r
    on a.gvkey=r.gvkey and a.fyear=r.fyear;

  create table risk_letter_stats as
  select ref_source, cl_con_id, company_fkey, cl_letter_ftpfilekey, first_letter_fkey,
         max(risk) as risk, max(ref10) as formlist_10k,
         count(distinct refdigits) as n10k,
         count(distinct fyear) as nyear
  from riskrefs where form='10-K'
  group by ref_source, cl_con_id, company_fkey, cl_letter_ftpfilekey, first_letter_fkey;

  create table acc_filer_n as
  select ref_source, refdigits, count(distinct cik) as nrecip
  from refmatch group by ref_source, refdigits;

  create table refyr as
  select ref_source, fyear, count(distinct refdigits) as exact_chronology_accessions
  from refmatch group by ref_source, fyear;
  create table tenyr as
  select ref_source, fyear, count(distinct refdigits) as matched_10k_accessions
  from refmatch where form='10-K' group by ref_source, fyear;
  create table itemyr as
  select ref_source, fyear, count(distinct refdigits) as screened_item1a_accessions
  from riskrefs group by ref_source, fyear;
  create table riskyr as
  select ref_source, fyear, count(distinct refdigits) as risk_coded_exact_refs
  from riskrefs where risk=1 group by ref_source, fyear;
quit;

proc sort data=recipient out=thread_cik nodupkey;
  by cl_con_id company_fkey cl_letter_ftpfilekey first_letter_fkey cik;
run;
proc sql;
  create table thread_link0 as
  select t.cl_con_id, t.company_fkey, t.cl_letter_ftpfilekey, t.first_letter_fkey,
         t.first_letter_date, t.dis_date, t.risk, t.cik,
         count(distinct w.gvkey) as linkn, max(w.gvkey) as gvkey length=6
  from thread_cik as t left join sec.wciklink_gvkey as w
    on t.cik=w.cik
   and (missing(w.link_start_date) or w.link_start_date<=t.first_letter_date)
   and (missing(w.link_end_date) or w.link_end_date>=t.first_letter_date)
  group by t.cl_con_id, t.company_fkey, t.cl_letter_ftpfilekey, t.first_letter_fkey,
           t.first_letter_date, t.dis_date, t.risk, t.cik;
  create table thread_link as
  select * from thread_link0 where linkn=1 and not missing(gvkey);
  create table unmatched_threads as
  select distinct t.gvkey, t.cik, t.first_letter_date, t.dis_date
  from thread_link as t left join letter_cik_match as m
    on t.cl_con_id=m.cl_con_id and t.company_fkey=m.company_fkey
   and t.cl_letter_ftpfilekey=m.cl_letter_ftpfilekey
   and t.first_letter_fkey=m.first_letter_fkey and t.cik=m.cik
  where missing(m.cik);
  create table company_cik as
  select distinct company_fkey, cik from thread_link;
quit;

title 'Exact comment-reference and history coverage';
proc sql;
  select year(file_date) as yr, count(*) as exact_initial_threads,
         sum(risk) as risk_factor_letters,
         sum(not missing(dis_date)) as dated_public_releases,
         sum(not missing(list_file_date_ed)) as with_indexed_filing_dates
  from letters group by calculated yr order by calculated yr;
  select fyear, count(*) as matched_referenced_documents,
         sum(risk10k) as risk_10k_firm_years,
         sum(nonrisk10k) as nonrisk_10k_firm_years,
         sum(other_letter) as other_letter_firm_years
  from comment_fy group by fyear order by fyear;
  select ref_source, count(*) as accession_recipient_candidates,
         sum(not missing(fdate) and not missing(first_letter_date) and fdate>first_letter_date) as post_letter_filings,
         sum(missing(fdate)) as missing_filing_date
  from refcandidate group by ref_source;
  select a.ref_source, a.fyear, a.exact_chronology_accessions,
         b.matched_10k_accessions, c.screened_item1a_accessions, d.risk_coded_exact_refs
  from refyr as a left join tenyr as b on a.ref_source=b.ref_source and a.fyear=b.fyear
  left join itemyr as c on a.ref_source=c.ref_source and a.fyear=c.fyear
  left join riskyr as d on a.ref_source=d.ref_source and a.fyear=d.fyear
  order by a.ref_source, a.fyear;
  select ref_source, count(*) as exact_item1a_letter_sets,
         sum(risk=1) as risk_letter_sets,
         sum(risk=1 and n10k>1) as risk_letters_multiple_10k_refs,
         sum(risk=1 and nyear>1) as risk_letters_multiple_fy_refs,
         sum(risk=1 and formlist_10k=1) as risk_letter_listform_10k_marker
  from risk_letter_stats group by ref_source;
  select ref_source, count(*) as referenced_accessions,
         sum(nrecip>1) as multi_recipient_accessions,
         max(nrecip) as maximum_recipient_ciks
  from acc_filer_n group by ref_source;
quit;
title;

data rest0;
  set auc.feed39_financial_restatements;
  where compress(upcase(strip(form_fkey)),'- /') in ('10K','10Q')
    and not missing(company_fkey) and not missing(file_date)
    and file_date between '01jan2005'd and '31dec2012'd;
  keep restatement_notification_key company_fkey file_date event_date form_fkey;
run;
proc sql;
  create table restmap0 as
  select r.restatement_notification_key, r.company_fkey, r.file_date, r.event_date,
         count(distinct w.gvkey) as linkn, max(w.gvkey) as gvkey length=6
  from rest0 as r inner join company_cik as c on r.company_fkey=c.company_fkey
  left join sec.wciklink_gvkey as w
    on c.cik=w.cik
   and (missing(w.link_start_date) or w.link_start_date<=r.file_date)
   and (missing(w.link_end_date) or w.link_end_date>=r.file_date)
  group by r.restatement_notification_key, r.company_fkey, r.file_date, r.event_date;
  create table restmap as
  select * from restmap0 where linkn=1 and not missing(gvkey);
  create table restfile as
  select gvkey, year(file_date) as fyear, max(1) as restate_file
  from restmap group by gvkey, calculated fyear;
  create table restevent as
  select gvkey, year(event_date) as fyear, max(1) as restate_event
  from restmap where not missing(event_date) group by gvkey, calculated fyear;
quit;


filename doclist 'runtime/text/doclist.tsv' encoding='us-ascii';
data _null_;
  set docidx;
  file doclist lrecl=512;
  if _n_=1 then put 'docid' '09'x 'fyear' '09'x 'gvkey' '09'x 'cik' '09'x
    'accession' '09'x 'fdate' '09'x 'rdate' '09'x 'itemwords';
  put docid z10. '09'x fyear z4. '09'x gvkey $6. '09'x cik $10. '09'x
    accession $20. '09'x fdate yymmddn8. '09'x rdate yymmddn8. '09'x itemwords best12.;
run;
filename docpipe pipe 'python3 -I -B scripts/text_build.py score runtime/text/doclist.tsv 2>runtime/text/text.err' encoding='utf-8';
data textdocs textpairs textmeta;
  length line $32767 kind $12 docstatus $24 gvkey $6;
  infile docpipe lrecl=32767 truncover;
  input line $char32767.;
  kind=scan(line,1,'09'x);
  if kind='DOC' then do;
    docid=input(scan(line,2,'09'x),best32.);
    docstatus=scan(line,3,'09'x);
    filebytes=input(scan(line,4,'09'x),best32.);
    maxline=input(scan(line,5,'09'x),best32.);
    nstart=input(scan(line,6,'09'x),best32.);
    nstop=input(scan(line,7,'09'x),best32.);
    words=input(scan(line,8,'09'x),best32.);
    itemwords=input(scan(line,9,'09'x),best32.);
    stems=input(scan(line,10,'09'x),best32.);
    recovered=input(scan(line,11,'09'x),best32.);
    output textdocs;
  end;
  else if kind='PAIR' then do;
    gvkey=scan(line,2,'09'x);
    leftfy=input(scan(line,3,'09'x),best32.);
    doc0=input(scan(line,4,'09'x),best32.);
    doc1=input(scan(line,5,'09'x),best32.);
    pairstatus=scan(line,6,'09'x);
    cosine=.;
    if pairstatus='ok' then cosine=input(scan(line,7,'09'x),best32.);
    common=input(scan(line,8,'09'x),best32.);
    output textpairs;
  end;
  else if kind in ('ENDDOCS','END') then do;
    record_count=input(scan(line,2,'09'x),best32.);
    valid_count=input(scan(line,3,'09'x),best32.);
    detail_count=input(scan(line,4,'09'x),best32.);
    output textmeta;
  end;
run;
filename docpipe clear;
filename doclist clear;

proc sql;
  create table doc_text as
  select d.*, t.docstatus, t.filebytes, t.maxline, t.nstart, t.nstop,
         t.words as rawwords, t.itemwords as checked_itemwords, t.stems, t.recovered
  from docidx as d left join textdocs as t on d.docid=t.docid;
  create table pair_text as
  select p.gvkey, p.leftfy, p.leftfy+1 as out_fy, p.doc0, p.doc1,
         p.pairstatus, p.cosine, 1-p.cosine as modif,
         case when p.pairstatus='ok' then (a.recovered=1 or b.recovered=1) else . end as boundary_recovered,
         a.words as words0, b.words as words1,
         case when p.pairstatus='ok' and a.words>0 then abs(b.words-a.words)/a.words else . end as dlength
  from textpairs as p
  left join textdocs as a on p.doc0=a.docid
  left join textdocs as b on p.doc1=b.docid;
quit;

title 'Exact-path text and pair diagnostics';
proc sql;
  select fyear, count(*) as indexed_documents,
         sum(docstatus='ok') as valid_sections,
         sum(docstatus='missing') as missing_paths,
         sum(docstatus='header_mismatch') as header_mismatch,
         sum(docstatus='ambiguous') as ambiguous_sections,
         sum(docstatus='no_boundary') as no_boundary,
         sum(docstatus='wordcount_mismatch') as wordcount_mismatch,
         sum(docstatus='cross_reference') as cross_reference_only_sections,
         sum(recovered=1) as wordcount_recovered_sections,
         sum(itemwords>0 and rawwords/itemwords>=0.8 and rawwords/itemwords<=1.2) as within_twenty_percent
  from doc_text group by fyear order by fyear;
  select out_fy, count(*) as adjacent_pairs,
         sum(pairstatus='ok') as usable_pairs,
         sum(pairstatus='text_missing') as missing_text_pairs,
         sum(pairstatus='cross_reference') as cross_reference_pairs,
         sum(pairstatus='zero_norm') as zero_norm_pairs
  from pair_text group by out_fy order by out_fy;
quit;
title;

proc sql;
  create table pair_ind as
  select p.gvkey, p.out_fy as fyear, c.sic3, p.modif, p.dlength, p.words1
  from pair_text as p inner join compa as c
    on p.gvkey=c.gvkey and p.out_fy=c.fyear
  where p.pairstatus='ok' and not missing(c.sic3);
  create table indmeans as
  select fyear, sic3, sum(modif) as sum_modif, count(modif) as n_modif,
         sum(dlength) as sum_dlength, count(dlength) as n_dlength
  from pair_ind group by fyear, sic3;

  create table focal0 as
  select p.gvkey, p.leftfy as fyear, p.doc0, p.doc1, p.pairstatus,
         p.modif as modif_next, p.dlength as length_next,
         p.boundary_recovered,
         p.words0 as length_t, p.words1 as length_t1,
         d0.cik, d0.fdate as fdate_t, d1.fdate as fdate_t1,
         c0.datadate as datadate_t, c1.datadate as datadate_t1,
         c0.sic3, c0.sich as sich_t, c0.at as at_t, c1.at as at_t1,
         c0.sale as sale_t, c0.ni as ni_t, c1.ni as ni_t1,
         c0.ib as ib_t, c1.ib as ib_t1,
         c0.ceq as ceq_t, c0.che as che_t, c1.che as che_t1,
         c0.ch as ch_t, c1.ch as ch_t1,
         c0.dltt as dltt_t, c1.dltt as dltt_t1,
         c0.dlc as dlc_t, c1.dlc as dlc_t1,
         c0.prcc_f as price_t, c0.csho as shares_t,
         cprev.sale as sale_lag, cprev.prcc_f as price_lag, cprev.csho as shares_lag,
         c0.au as au_t, c1.au as au_t1
  from pair_text as p inner join docidx as d0 on p.doc0=d0.docid
  inner join docidx as d1 on p.doc1=d1.docid
  inner join compa as c0 on p.gvkey=c0.gvkey and p.leftfy=c0.fyear
  inner join compa as c1 on p.gvkey=c1.gvkey and p.leftfy+1=c1.fyear
  left join compa as cprev on p.gvkey=cprev.gvkey and p.leftfy-1=cprev.fyear
  where p.leftfy between 2005 and 2010
    and d0.rdate between '01dec2005'd and '31dec2010'd;

  create table unknown_focal as
  select f.gvkey, f.fyear, max(1) as unknown_letter
  from focal0 as f inner join unmatched_threads as u
    on f.gvkey=u.gvkey and u.first_letter_date>f.fdate_t
   and u.first_letter_date<=f.fdate_t1
  group by f.gvkey, f.fyear;

  create table focal_letter_dates as
  select f.gvkey, f.fyear,
         max(case when not missing(r.refdigits) and r.first_letter_date<=f.fdate_t1 then 1 else . end) as letter_by_t1,
         max(case when not missing(r.refdigits) and r.first_letter_date>f.fdate_t1 then 1 else . end) as letter_after_t1
  from focal0 as f left join refmatch as r
    on f.gvkey=r.gvkey and f.fyear=r.fyear and r.ref_source=1
  group by f.gvkey, f.fyear;

  create table hist_focal as
  select f.gvkey, f.fyear,
         max(t.first_letter_date) as last_comment format=date9.
  from focal0 as f left join thread_link as t
    on f.gvkey=t.gvkey and t.first_letter_date<f.fdate_t1
  group by f.gvkey, f.fyear;

  create table first10k as
  select gvkey, min(fyear) as first10k
  from docs_comp where form='10-K' group by gvkey;

  create table focal_history as
  select f.*, h.last_comment, i.first10k,
         case when not missing(h.last_comment) then year(f.fdate_t1)-year(h.last_comment) else . end as nyears,
         case when missing(h.last_comment) then 1 else 0 end as no_history,
         case when not missing(h.last_comment) then year(f.fdate_t1)-year(h.last_comment)
              else max(0,year(f.fdate_t1)-max(2005,i.first10k)) end as nyears_lb,
         u.unknown_letter,
         case when missing(cf.any_letter) and missing(u.unknown_letter) then 1 else 0 end as noletter,
         fd.letter_by_t1, fd.letter_after_t1,
         case when missing(fd.letter_by_t1) and not missing(fd.letter_after_t1) then 1 else 0 end as late_only,
         case when missing(fd.letter_by_t1) and missing(u.unknown_letter) then 1 else 0 end as noletter_t1,
         coalesce(cf.any_letter,0) as any_letter,
         coalesce(cf.risk10k,0) as risk10k,
         coalesce(cf.nonrisk10k,0) as nonrisk10k,
         coalesce(cf.other_letter,0) as other_letter,
         cf.risk_release
  from focal0 as f
  left join hist_focal as h on f.gvkey=h.gvkey and f.fyear=h.fyear
  left join first10k as i on f.gvkey=i.gvkey
  left join comment_fy as cf on f.gvkey=cf.gvkey and f.fyear=cf.fyear
  left join focal_letter_dates as fd on f.gvkey=fd.gvkey and f.fyear=fd.fyear
  left join unknown_focal as u on f.gvkey=u.gvkey and f.fyear=u.fyear;

  create table peer_year as
  select c.gvkey, c.fyear, c.sic3, c.at, c.sale, c.mve, c.au,
         coalesce(cf.risk10k,0) as risk10k, cf.risk_first_date, cf.risk_release
  from compa as c left join comment_fy as cf on c.gvkey=cf.gvkey and c.fyear=cf.fyear
  where c.fyear between 2005 and 2010 and not missing(c.sic3);
  create table peer_year_conv as
  select c.gvkey, c.fyear, c.sic3, c.at, c.sale, c.mve, c.au,
         coalesce(cf.risk10k,0) as risk10k, cf.risk_first_date, cf.risk_release
  from compa as c left join comment_fy_conv as cf
    on c.gvkey=cf.gvkey and c.fyear=cf.fyear
  where c.fyear between 2005 and 2010 and not missing(c.sic3);
  create table industry_sales as
  select fyear, sic3, sum(sale) as total_sale
  from peer_year where sale>0 group by fyear, sic3;

  create table freq as
  select f.gvkey, f.fyear, count(distinct p.gvkey) as freq_rl
  from focal_history as f left join peer_year as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey and p.risk10k=1
   and not missing(p.risk_release) and p.risk_release<f.fdate_t1
  group by f.gvkey, f.fyear;
  create table common_aud as
  select f.gvkey, f.fyear,
         max(case when p.gvkey ne '' then 1 else 0 end) as com_auditor
  from focal_history as f left join peer_year as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey and p.risk10k=1
   and not missing(f.au_t) and p.au=f.au_t
   and not missing(p.risk_first_date) and p.risk_first_date<f.fdate_t1
  group by f.gvkey, f.fyear;

  create table freq_conv as
  select f.gvkey, f.fyear, count(distinct p.gvkey) as freq_conv
  from focal_history as f left join peer_year_conv as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey and p.risk10k=1
   and not missing(p.risk_release) and p.risk_release<f.fdate_t1
  group by f.gvkey, f.fyear;
  create table common_aud_conv as
  select f.gvkey, f.fyear,
         max(case when p.gvkey ne '' then 1 else 0 end) as com_aud_conv
  from focal_history as f left join peer_year_conv as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey and p.risk10k=1
   and not missing(f.au_t) and p.au=f.au_t
   and not missing(p.risk_first_date) and p.risk_first_date<f.fdate_t1
  group by f.gvkey, f.fyear;
quit;

proc sql;
  create table leader0 as
  select f.gvkey as focal, f.fyear, f.fdate_t1,
         p.gvkey as peer, p.mve as peer_mve, p.risk10k, p.risk_release
  from focal_history as f inner join industry_sales as s
    on f.fyear=s.fyear and f.sic3=s.sic3
  inner join peer_year as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey
  where p.sale>0 and p.sale/s.total_sale>=0.20;
  create table rival0 as
  select f.gvkey as focal, f.fyear, f.fdate_t1, f.at_t,
         p.gvkey as peer, p.at as peer_at, p.mve as peer_mve,
         abs(p.at-f.at_t)/f.at_t as asset_gap,
         p.risk10k, p.risk_release
  from focal_history as f inner join peer_year as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey
  where f.at_t>0 and p.at>0 and abs(p.at-f.at_t)/f.at_t<=0.10;

  create table leader0_conv as
  select f.gvkey as focal, f.fyear, f.fdate_t1,
         p.gvkey as peer, p.mve as peer_mve, p.risk10k, p.risk_release
  from focal_history as f inner join industry_sales as s
    on f.fyear=s.fyear and f.sic3=s.sic3
  inner join peer_year_conv as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey
  where p.sale>0 and p.sale/s.total_sale>=0.20;
  create table rival0_conv as
  select f.gvkey as focal, f.fyear, f.fdate_t1, f.at_t,
         p.gvkey as peer, p.at as peer_at, p.mve as peer_mve,
         abs(p.at-f.at_t)/f.at_t as asset_gap,
         p.risk10k, p.risk_release
  from focal_history as f inner join peer_year_conv as p
    on f.fyear=p.fyear and f.sic3=p.sic3 and p.gvkey ne f.gvkey
  where f.at_t>0 and p.at>0 and abs(p.at-f.at_t)/f.at_t<=0.10;
quit;
proc sort data=leader0 out=leaders_sorted;
  by focal fyear descending peer_mve peer;
run;
data leader;
  set leaders_sorted;
  by focal fyear;
  if first.fyear;
  leader=0;
  if risk10k=1 and not missing(risk_release) and risk_release<fdate_t1 then leader=1;
  keep focal fyear leader;
run;
proc sort data=rival0 out=rivals_sorted;
  by focal fyear asset_gap descending peer_mve peer;
run;
data rival;
  set rivals_sorted;
  by focal fyear;
  if first.fyear;
  rival=0;
  if risk10k=1 and not missing(risk_release) and risk_release<fdate_t1 then rival=1;
  keep focal fyear rival;
run;
proc sort data=leader0_conv out=leaders_conv_sorted;
  by focal fyear descending peer_mve peer;
run;
data leader_conv;
  set leaders_conv_sorted;
  by focal fyear;
  if first.fyear;
  leader_conv=0;
  if risk10k=1 and not missing(risk_release) and risk_release<fdate_t1 then leader_conv=1;
  keep focal fyear leader_conv;
run;
proc sort data=rival0_conv out=rivals_conv_sorted;
  by focal fyear asset_gap descending peer_mve peer;
run;
data rival_conv;
  set rivals_conv_sorted;
  by focal fyear;
  if first.fyear;
  rival_conv=0;
  if risk10k=1 and not missing(risk_release) and risk_release<fdate_t1 then rival_conv=1;
  keep focal fyear rival_conv;
run;

proc sql;
  create table fkey_support as
  select distinct f.gvkey, f.fyear, 1 as has_fkey
  from focal_history as f inner join company_cik as c on f.cik=c.cik
  inner join sec.wciklink_gvkey as w
    on c.cik=w.cik and w.gvkey=f.gvkey
   and (missing(w.link_start_date) or w.link_start_date<=f.fdate_t1)
   and (missing(w.link_end_date) or w.link_end_date>=f.fdate_t1);

  create table focal_complete0 as
  select f.*, l.leader, r.rival, coalesce(x.freq_rl,0) as freq_rl,
         lc.leader_conv, rc.rival_conv, coalesce(xc.freq_conv,0) as freq_conv,
         case when missing(f.au_t) then . else coalesce(q.com_auditor,0) end as com_auditor,
         case when missing(f.au_t) then . else coalesce(qc.com_aud_conv,0) end as com_aud_conv,
         a.restate_file, e.restate_event, b.has_fkey,
         case when a.restate_file=1 then 1 when b.has_fkey=1 then 0 else . end as restate,
         m0.return as return_t, m0.stdret_vw as stdret_t, m1.stdret_vw as stdret_t1,
         m0.stdret_sp as stdret_sp_t, m1.stdret_sp as stdret_sp_t1,
         case when nmiss(m0.stdret_vw,m1.stdret_vw)=0 then abs(m1.stdret_vw-m0.stdret_vw) else . end as d_stdret,
         case when nmiss(m0.stdret_sp,m1.stdret_sp)=0 then abs(m1.stdret_sp-m0.stdret_sp) else . end as d_stdret_sp
  from focal_history as f
  left join leader as l on f.gvkey=l.focal and f.fyear=l.fyear
  left join rival as r on f.gvkey=r.focal and f.fyear=r.fyear
  left join freq as x on f.gvkey=x.gvkey and f.fyear=x.fyear
  left join common_aud as q on f.gvkey=q.gvkey and f.fyear=q.fyear
  left join leader_conv as lc on f.gvkey=lc.focal and f.fyear=lc.fyear
  left join rival_conv as rc on f.gvkey=rc.focal and f.fyear=rc.fyear
  left join freq_conv as xc on f.gvkey=xc.gvkey and f.fyear=xc.fyear
  left join common_aud_conv as qc on f.gvkey=qc.gvkey and f.fyear=qc.fyear
  left join restfile as a on f.gvkey=a.gvkey and f.fyear+1=a.fyear
  left join restevent as e on f.gvkey=e.gvkey and f.fyear+1=e.fyear
  left join fkey_support as b on f.gvkey=b.gvkey and f.fyear=b.fyear
  left join market_stats as m0 on f.gvkey=m0.gvkey and f.fyear=m0.fyear
  left join market_stats as m1 on f.gvkey=m1.gvkey and f.fyear+1=m1.fyear;

  create table focal_ind as
  select f.*, p.modif as lag_modif, p.dlength as lag_length,
         case when i.n_modif>1 then (i.sum_modif-p.modif)/(i.n_modif-1) else . end as ind_modif,
         case when i.n_dlength>1 then (i.sum_dlength-p.dlength)/(i.n_dlength-1) else . end as ind_length,
         i.n_modif as ind_n
  from focal_complete0 as f
  left join pair_ind as p on f.gvkey=p.gvkey and f.fyear=p.fyear
  left join indmeans as i on f.fyear=i.fyear and f.sic3=i.sic3;
quit;

data focal_model;
  set focal_ind;
  if not missing(at_t) and at_t>0 then size=log(at_t); else size=.;
  if nmiss(price_t,shares_t,ceq_t)=0 and shares_t>0 and ceq_t>0 then mtb=(abs(price_t)*shares_t)/ceq_t; else mtb=.;
  if nmiss(price_lag,shares_lag)=0 then mve_lag=abs(price_lag)*shares_lag; else mve_lag=.;
  if nmiss(ni_t,ni_t1)=0 then pl=(ni_t<0 and ni_t1>=0) or (ni_t>=0 and ni_t1<0); else pl=.;
  if nmiss(at_t,at_t1)=0 and at_t>0 then structure=(abs(at_t1-at_t)/at_t>=0.30); else structure=.;
  if cmiss(au_t,au_t1)=0 then auditor_change=(strip(au_t) ne strip(au_t1)); else auditor_change=.;
  if nmiss(at_t,at_t1,ib_t,ib_t1)=0 and at_t>0 and at_t1>0 then d_roa=abs(ib_t1/at_t1-ib_t/at_t); else d_roa=.;
  if nmiss(at_t,at_t1,ni_t,ni_t1)=0 and at_t>0 and at_t1>0 then d_roa_ni=abs(ni_t1/at_t1-ni_t/at_t); else d_roa_ni=.;
  if nmiss(at_t,at_t1,dltt_t,dltt_t1,dlc_t,dlc_t1)=0 and at_t>0 and at_t1>0 then d_lev=abs((dltt_t1+dlc_t1)/at_t1-(dltt_t+dlc_t)/at_t); else d_lev=.;
  if nmiss(at_t,at_t1,che_t,che_t1)=0 and at_t>0 and at_t1>0 then d_cash=abs(che_t1/at_t1-che_t/at_t); else d_cash=.;
  if nmiss(at_t,at_t1,ch_t,ch_t1)=0 and at_t>0 and at_t1>0 then d_cash_ch=abs(ch_t1/at_t1-ch_t/at_t); else d_cash_ch=.;
  if not missing(restate_event) then restate_event_final=restate_event;
  else if has_fkey=1 then restate_event_final=0;
  else restate_event_final=.;
  length gvkey $6;
  if missing(leader) then leader=0;
  if missing(rival) then rival=0;
  if missing(leader_conv) then leader_conv=0;
  if missing(rival_conv) then rival_conv=0;
  label modif_next='Modif t+1' length_next='Absolute change in Item 1A words' leader='Leader' rival='Rival'
    freq_rl='Freq_RL' com_auditor='Com_auditor' size='Size t' mtb='MTB t' pl='PL t+1'
    leader_conv='Leader conversation refs' rival_conv='Rival conversation refs'
    freq_conv='Frequency conversation refs' com_aud_conv='Common auditor conversation refs'
    structure='Structure t+1' auditor_change='DAuditor t+1' d_stdret='Absolute change in Stdret'
    d_roa='Absolute change in ROA' d_lev='Absolute change in leverage' d_cash='Absolute change in cash'
    restate='Restate t+1' length_t='Length t' nyears='NyearsNCL t' lag_modif='Lag Modif t'
    ind_modif='IndModif t' ind_length='Ind DLength t' return_t='Return t';
run;

data focal_flags;
  set focal_model;
  text_ok=(pairstatus='ok' and nmiss(modif_next,length_next)=0);
  lag_ok=nmiss(lag_modif,lag_length)=0;
  size_screen=(nmiss(mve_lag,sale_lag)=0 and mve_lag>=100 and sale_lag>=75);
  sic_screen=(not missing(sic3) and sic3<900);
  baseline_complete=(text_ok and lag_ok and size_screen and sic_screen and noletter=1
    and nmiss(leader,rival,freq_rl,com_auditor,size,mtb,pl,structure,auditor_change,
              d_stdret,d_roa,d_lev,d_cash,restate,length_t,nyears,ind_modif,ind_length,return_t)=0);
  variant_common=(baseline_complete and nmiss(d_stdret_sp,d_roa_ni,d_cash_ch,restate_event_final,
    leader_conv,rival_conv,freq_conv,com_aud_conv)=0);
  timing_common=(text_ok and lag_ok and size_screen and sic_screen and noletter_t1=1
    and nmiss(leader,rival,freq_rl,com_auditor,size,mtb,pl,structure,auditor_change,
              d_stdret,d_roa,d_lev,d_cash,restate,length_t,nyears,ind_modif,ind_length,return_t)=0);
  sensitivity_ncl=(text_ok and lag_ok and size_screen and sic_screen and noletter=1
    and nmiss(leader,rival,freq_rl,com_auditor,size,mtb,pl,structure,auditor_change,
              d_stdret,d_roa,d_lev,d_cash,restate,length_t,nyears_lb,ind_modif,return_t)=0);
run;

title 'Original-period sample attrition and common-support diagnostics';
proc sql;
  select fyear, count(*) as consecutive_item1a_pairs,
         sum(text_ok) as valid_t_t1_text_pairs,
         sum(noletter=1) as noletter_rows,
         sum(noletter=1 and text_ok) as noletter_valid_text,
         sum(noletter=1 and not text_ok) as noletter_text_loss,
         sum(noletter=1 and lag_ok) as observed_predecessor,
         sum(noletter=1 and not lag_ok) as noletter_predecessor_loss,
         sum(noletter=1 and size_screen) as lagged_size_screen,
         sum(noletter=1 and size_screen and sic_screen) as after_sic_screen,
         sum(baseline_complete) as exact_baseline_n,
         sum(variant_common) as exact_variant_common_n,
         sum(noletter_t1=1) as as_of_t1_noletter,
         sum(letter_after_t1=1) as any_initial_letter_after_t1,
         sum(late_only=1) as only_after_t1_initial_letter,
         sum(timing_common) as as_of_t1_timing_common_n,
         sum(sensitivity_ncl) as ncl_lower_bound_n
  from focal_flags group by fyear order by fyear;
  select fyear, count(*) as matched_focal_firm_years,
         sum(any_letter=1) as any_exact_linked_letter,
         sum(risk10k=1) as risk_letter_10k,
         sum(nonrisk10k=1) as nonrisk_letter_10k,
         sum(other_letter=1) as other_file_letter,
         sum(unknown_letter=1) as unresolved_thread
  from focal_flags group by fyear order by fyear;
  select count(*) as rows, count(distinct gvkey) as firms,
         sum(baseline_complete) as primary_model_n,
         sum(variant_common) as common_variant_n,
         sum(noletter_t1=1) as as_of_t1_noletter,
         sum(letter_after_t1=1) as any_initial_letter_after_t1,
         sum(late_only=1) as only_after_t1_initial_letter,
         sum(timing_common) as as_of_t1_timing_common_n,
         sum(sensitivity_ncl) as ncl_lower_bound_n
  from focal_flags;
quit;
title;

data out.reg;
  set focal_flags;
  keep gvkey fyear sic3 noletter text_ok lag_ok size_screen sic_screen baseline_complete
       variant_common timing_common sensitivity_ncl noletter_t1 late_only letter_by_t1 letter_after_t1
       modif_next length_next leader rival freq_rl com_auditor
       leader_conv rival_conv freq_conv com_aud_conv
       boundary_recovered
       size mtb pl structure auditor_change d_stdret d_stdret_sp d_roa d_roa_ni d_lev
       d_cash d_cash_ch restate restate_event_final length_t nyears nyears_lb no_history
       lag_modif lag_length ind_modif ind_length return_t;
run;
proc export data=out.reg outfile='data/reg.dta' dbms=stata replace;
run;

title 'Registered regression input rows by original fiscal year';
proc sql;
  select fyear, count(*) as rows, sum(noletter=1) as noletter,
         sum(baseline_complete) as primary_n, sum(variant_common) as common_variant_n,
         sum(sensitivity_ncl) as ncl_sensitivity_n
  from out.reg group by fyear order by fyear;
quit;
title;


