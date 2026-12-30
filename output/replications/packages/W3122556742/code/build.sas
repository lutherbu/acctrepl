options nodate nonumber nocenter errorabend compress=yes;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&sasroot./comp/d_na" access=readonly;
libname ccm "&sasroot./crsp/a_ccm" access=readonly;
libname stock "&sasroot./crsp/a_stock" access=readonly;
libname sec "&sasroot./sec/common" access=readonly;
libname items "&sasroot./sec/premium/itemized" access=readonly;
libname nlp "&sasroot./sec/sa" access=readonly;
libname out "data";

/* Keep all dated domestic industrial annual records for exact pair selection.
   CURCD is checked on both matched fiscal records after the pair is formed;
   filtering annual history first could substitute a stale prior report. */
proc sql;
  create table annual0 as
  select distinct gvkey,fyear,datadate,curcd,at,epsfi,epsfx,act,lct,dlc,lt,
    oancf,capx,prcc_f,ajex,csho,cshfd,ib,ni
  from comp.funda
  where fyear between 1995 and 2011 and datadate is not missing
    and indfmt='INDL' and consol='C' and datafmt='STD' and popsrc='D';
  create table annual_keys as
  select gvkey,fyear,count(*) as nrow,count(distinct datadate) as ndate
  from annual0 group by gvkey,fyear;
  create table annual as
  select a.* from annual0 as a inner join annual_keys as k
    on a.gvkey=k.gvkey and a.fyear=k.fyear
  where k.nrow=1 and k.ndate=1;
quit;

proc sql;
  create table pair0 as
  select t.gvkey,t.fyear as study_year,t.datadate as curdate,
    t.curcd as curcd_cur,p.curcd as curcd_prev,
    p.datadate as prevdate,p2.datadate as prev2date,
    t.at as at_cur,p.at as at_prev,t.epsfi as epsfi_cur,p.epsfi as epsfi_prev,
    t.epsfx as epsfx_cur,p.epsfx as epsfx_prev,t.ajex as ajex_cur,
    p.ajex as ajex_prev,t.prcc_f as prcc_f,t.act as act_cur,p.act as act_prev,
    t.lct as lct_cur,p.lct as lct_prev,t.dlc as dlc_cur,p.dlc as dlc_prev,
    t.lt as lt_cur,p.lt as lt_prev,t.oancf as oancf_cur,p.oancf as oancf_prev,
    t.capx as capx_cur,p.capx as capx_prev,t.csho as csho_cur,p.csho as csho_prev,
    t.cshfd as cshfd_cur,p.cshfd as cshfd_prev,t.ib as ib_cur,p.ib as ib_prev,
    t.ni as ni_cur,p.ni as ni_prev
  from annual as t inner join annual as p
    on t.gvkey=p.gvkey and t.fyear=p.fyear+1
  left join annual as p2
    on t.gvkey=p2.gvkey and t.fyear=p2.fyear+2
  where t.fyear between 1997 and 2011;
quit;

data pair_screen;
  set pair0;
  length curcd_cur_code curcd_prev_code $3 fx_status $20;
  curcd_cur_code=upcase(strip(curcd_cur));
  curcd_prev_code=upcase(strip(curcd_prev));
  if missing(curcd_cur_code) and missing(curcd_prev_code) then fx_status='UNKNOWN_BOTH';
  else if missing(curcd_cur_code) then fx_status='UNKNOWN_CURRENT';
  else if missing(curcd_prev_code) then fx_status='UNKNOWN_PRIOR';
  else if curcd_cur_code='USD' and curcd_prev_code='USD' then fx_status='USD_USD';
  else if curcd_cur_code='USD' then fx_status='USD_OTHER';
  else if curcd_prev_code='USD' then fx_status='OTHER_USD';
  else if curcd_cur_code=curcd_prev_code then fx_status='OTHER_SAME';
  else fx_status='OTHER_SWITCH';
  date_ok=(year(curdate)=year(prevdate)+1 and month(curdate)=month(prevdate));
  base_ok=(date_ok and at_cur>0 and at_prev>0 and not missing(epsfi_cur)
    and not missing(epsfi_prev) and not missing(prcc_f) and abs(prcc_f)>=1
    and ajex_cur>0 and ajex_prev>0);
  currency_ok=(curcd_cur_code='USD' and curcd_prev_code='USD');
run;

/* Aggregate initial candidates by fiscal year and paired reporting currency.
   Missing currency is an unknown basis, never an implicit USD observation. */
proc sql;
  title 'Initial adjacent annual pair candidates by date and currency status';
  select study_year,fx_status,count(*) as pair_rows,
    sum(date_ok=1) as date_aligned,
    sum(base_ok=1) as price_eps_asset_eligible,
    sum(base_ok=1 and currency_ok=1) as eligible_usd_usd,
    sum(base_ok=1 and currency_ok=0) as eligible_unsupported_currency
  from pair_screen
  group by study_year,fx_status
  order by study_year,fx_status;
quit;
title;

data comp_pairs;
  set pair_screen;
  /* Exclude unsupported pairs before selecting filing text or constructing
     the document-frequency and length-adjustment samples. The complete
     annual history above remains available for the exact p2 date join. */
  if base_ok and currency_ok=1;
  epsfx_ok=0;
  epsfx_ok=(not missing(epsfx_cur) and not missing(epsfx_prev));
  adj_ratio=ajex_cur/ajex_prev;
  epsfi_change=(epsfi_cur-epsfi_prev*adj_ratio)/abs(prcc_f);
  epsfi_change_raw=(epsfi_cur-epsfi_prev)/abs(prcc_f);
  epsfx_change=(epsfx_cur-epsfx_prev*adj_ratio)/abs(prcc_f);
run;

/* Aggregate filing-item rows and deduplicate WRDS_NLPSA accession metadata. */
data item_rows;
  set items.sec_item_scores(keep=gvkey cik form accession fdate rdate item totalWords);
  where fdate>='01jan1996'd and fdate<='31dec2014'd
    and form in ('10-K','10-K405') and item in ('7','7A')
    and not missing(gvkey) and not missing(cik) and not missing(accession);
  report_year=year(rdate); report_month=month(rdate);
run;

proc sql;
  create table item_docs0 as
  select gvkey,cik,form,accession,fdate,rdate,report_year,report_month,
    max(item='7') as has7,max(item='7A') as has7a,
    sum(case when totalWords>0 then totalWords else 0 end) as meta_words
  from item_rows
  group by gvkey,cik,form,accession,fdate,rdate,report_year,report_month;
quit;

data nlp0;
  set nlp.wrds_nlpsa(keep=cik accession form fdate);
  where fdate>='01jan1996'd and fdate<='31dec2014'd
    and form in ('10-K','10-K405') and not missing(cik)
    and not missing(accession);
run;
proc sort data=nlp0 out=nlp_keys nodupkey;
  by cik accession form fdate;
run;

proc sql;
  create table item_docs as
  select d.*, (n.cik ne '') as nlp_ok,
    case when exists(select * from sec.wciklink_gvkey as l
      where l.cik=d.cik and l.gvkey=d.gvkey
        and (missing(l.link_start_date) or l.link_start_date<=d.fdate)
        and (missing(l.link_end_date) or l.link_end_date>=d.fdate)
        and (missing(l.sec_start_date) or l.sec_start_date<=d.fdate)
        and (missing(l.sec_end_date) or l.sec_end_date>=d.fdate))
      then 1 else 0 end as link_ok
  from item_docs0 as d left join nlp_keys as n
    on d.cik=n.cik and d.accession=n.accession and d.form=n.form and d.fdate=n.fdate
  where d.has7=1;
quit;

proc sort data=item_docs(where=(link_ok=1 and nlp_ok=1)) out=docs_sorted;
  by gvkey cik report_year report_month fdate form accession;
run;
data docs_period;
  set docs_sorted;
  by gvkey cik report_year report_month;
  if first.report_month;
run;

/* Require the same CIK for the current/prior filing pair. */
proc sql;
  create table docpair0 as
  select c.gvkey,c.study_year,c.curdate,c.prevdate,c.prev2date,
    c.at_cur,c.at_prev,c.epsfi_cur,c.epsfi_prev,c.epsfx_cur,c.epsfx_prev,
    c.ajex_cur,c.ajex_prev,c.adj_ratio,c.prcc_f,c.act_cur,c.act_prev,
    c.lct_cur,c.lct_prev,c.dlc_cur,c.dlc_prev,c.lt_cur,c.lt_prev,
    c.oancf_cur,c.oancf_prev,c.capx_cur,c.capx_prev,c.csho_cur,c.csho_prev,
    c.cshfd_cur,c.cshfd_prev,c.ib_cur,c.ib_prev,c.ni_cur,c.ni_prev,
    c.curcd_cur,c.curcd_prev,c.curcd_cur_code,c.curcd_prev_code,
    c.fx_status,c.currency_ok,
    d.cik,d.accession as cur_acc,d.form as cur_form,d.fdate as cur_fdate,
    d.meta_words as cur_meta_words,p.accession as prev_acc,
    p.form as prev_form,p.fdate as prev_fdate,p.meta_words as prev_meta_words
  from comp_pairs as c inner join docs_period as d
    on c.gvkey=d.gvkey and year(c.curdate)=d.report_year
      and month(c.curdate)=d.report_month
  inner join docs_period as p
    on c.gvkey=p.gvkey and d.cik=p.cik
      and year(c.prevdate)=p.report_year and month(c.prevdate)=p.report_month;
quit;

proc sort data=docpair0 out=docpair_sorted;
  by gvkey study_year cur_fdate cur_form cur_acc prev_fdate prev_form prev_acc;
run;
data docpair;
  set docpair_sorted;
  by gvkey study_year;
  if first.study_year;
run;

/* Exact LM10X path from accepted filing metadata; no directory scan. */
%let lmroot=%sysget(ACCTREPL_LM10X);
data cur_side;
  set docpair;
  length fullpath $1024 cik_num 8 cik_file $12 qtr 8;
  cik_num=input(cik,?? best32.);
  cik_file=strip(put(cik_num,best32.));
  accession=cur_acc; form=cur_form; fdate=cur_fdate; reportdate=curdate;
  meta_words=cur_meta_words;
  qtr=ceil(month(fdate)/3);
  fullpath=cats(strip(symget('lmroot')),'/',put(year(fdate),4.),
    '/QTR',put(qtr,1.),'/',put(fdate,yymmddn8.),'_',strip(form),
    '_edgar_data_',strip(cik_file),'_',strip(accession),'.txt');
  side='C';
  output cur_side;
run;
data prev_side;
  set docpair;
  length fullpath $1024 cik_num 8 cik_file $12 qtr 8;
  cik_num=input(cik,?? best32.);
  cik_file=strip(put(cik_num,best32.));
  accession=prev_acc; form=prev_form; fdate=prev_fdate; reportdate=prevdate;
  meta_words=prev_meta_words;
  qtr=ceil(month(fdate)/3);
  fullpath=cats(strip(symget('lmroot')),'/',put(year(fdate),4.),
    '/QTR',put(qtr,1.),'/',put(fdate,yymmddn8.),'_',strip(form),
    '_edgar_data_',strip(cik_file),'_',strip(accession),'.txt');
  side='P';
  output prev_side;
run;
data docs;
  set cur_side prev_side;
run;
proc sort data=docs out=docs_key nodupkey;
  by cik accession form fdate;
run;
data docs;
  set docs_key;
  doc_id=_n_;
  length file_exists 3;
  rc=filename('lmchk',strip(fullpath));
  file_exists=fexist('lmchk');
  rc=filename('lmchk');
run;

proc sql;
  create table docpair_id as
  select p.*,c.doc_id as cur_docid,c.file_exists as cur_exists,
    q.doc_id as prev_docid,q.file_exists as prev_exists
  from docpair as p
  left join docs as c on p.cik=c.cik and p.cur_acc=c.accession
    and p.cur_form=c.form and p.cur_fdate=c.fdate
  left join docs as q on p.cik=q.cik and p.prev_acc=q.accession
    and p.prev_form=q.form and p.prev_fdate=q.fdate;
quit;

proc sql;
  select study_year,count(*) as candidate_pairs,
    sum(cur_exists=1 and prev_exists=1) as exact_file_pairs,
    sum(cur_exists=0 or prev_exists=0) as missing_exact_file_pair
  from docpair_id group by study_year order by study_year;
quit;

/* Validate SEC headers and collect explicit item headings. Do not let a
   repeated Item 7 in exhibits keep a section open through the filing. */
filename lmread dummy;
options nonotes;
data doc_headers(keep=doc_id gvkey study_year cik accession form fdate reportdate
                       path2 acc_ok form_ok cik_ok per_ok header_ok)
     doc_heads(keep=doc_id line_no cum_chars item_no is7 is7a is8 toc_page bare_item);
  set docs(where=(file_exists=1));
  length pre $180 headtxt $180 item_token $10 path2 readpath $1024 acc_h $20 form_h $25 headval $40;
  length cik_h per_h 8;
  length acc_ok form_ok cik_ok per_ok header_ok in_table is7 is7a is8 toc_page bare_item 3;
  length line_no l cum_chars item_no 8;
  readpath=fullpath;
  infile lmread filevar=readpath end=eof lrecl=32767 truncover;
  call missing(acc_h,form_h,cik_h,per_h);
  acc_ok=0; form_ok=0; cik_ok=0; per_ok=0; in_table=0;
  line_no=0; cum_chars=0; cik_ok=0;
  do until(eof);
    input;
    line_no+1;
    l=lengthn(_infile_);
    if not l then continue;
    pre=upcase(left(translate(substrn(_infile_,1,180),'   ','090D0A'x)));
    if index(pre,'<TABLE') then in_table=1;
    if line_no<220 then do;
      if index(pre,'ACCESSION NUMBER:') or index(pre,'ACCESSION:') then do;
        headval=strip(scan(pre,2,':'));
        acc_h=compress(headval,,'kd');
        if acc_h=compress(accession,,'kd') then acc_ok=1;
      end;
      if index(pre,'CONFORMED SUBMISSION TYPE:') or
         index(pre,'SUBMISSION TYPE:') or index(pre,'FORM TYPE:') then do;
        form_h=strip(scan(pre,2,':'));
        if upcase(form_h)=upcase(strip(form)) then form_ok=1;
      end;
      if index(pre,'CENTRAL INDEX KEY:') or index(pre,'CENTRAL INDEX:') or
         index(pre,'CIK:') then do;
        headval=strip(scan(pre,2,':'));
        cik_h=input(compress(headval,,'kd'),?? best32.);
        if cik_h=cik_num then cik_ok=1;
      end;
      if index(pre,'CONFORMED PERIOD OF REPORT:') or
         index(pre,'PERIOD OF REPORT:') or index(pre,'REPORT PERIOD:') then do;
        headval=strip(scan(pre,2,':'));
        per_h=input(headval,?? anydtdte32.);
        if not missing(per_h) and per_h=reportdate then per_ok=1;
      end;
    end;
    bare_item=(prxmatch('/^(<PAGE>\s*)?(PART\s+II[\.:]?\s*)?ITEM\s*[0-9]{1,2}[A]?[\.:]?\s*$/o',
      strip(upcase(_infile_)))>0);
    toc_page=(prxmatch('/PAGE\s+[0-9]+\s*$/o',strip(upcase(_infile_)))>0 or
              (prxmatch('/[[:space:]][0-9]{1,4}\s*$/o',strip(upcase(_infile_)))>0 and bare_item=0));
    is7=0; is7a=0; is8=0; item_no=.;
    if not in_table then do;
      is7=(prxmatch('/^(<PAGE>\s*)?(PART\s+II[\.:]?\s*)?ITEM\s*7(\.|:|\s|$)/o',pre)>0 and
           index(pre,'REFER TO ITEM')=0 and index(pre,'PLEASE REFER')=0 and toc_page=0);
      is7a=(prxmatch('/^(<PAGE>\s*)?(PART\s+II[\.:]?\s*)?ITEM\s*7A(\.|:|\s|$)/o',pre)>0 and toc_page=0);
      is8=(prxmatch('/^(<PAGE>\s*)?(PART\s+II[\.:]?\s*)?ITEM\s*8(\.|:|\s|$)/o',pre)>0 and toc_page=0);
      if is7 or is7a then item_no=7;
      else if is8 then item_no=8;
      else if prxmatch('/^(<PAGE>\s*)?(PART\s+II[\.:]?\s*)?ITEM\s+(9|10|11|12|13|14|15)(\.|:|\s|$)/o',pre)>0 then do;
        headtxt=prxchange('s/^<PAGE>\s*//',1,pre);
        headtxt=prxchange('s/^PART\s+II[\.:]?\s*//',1,headtxt);
        item_token=scan(headtxt,2,' .:');
        item_no=input(item_token,?? best32.);
      end;
    end;
    if not in_table then cum_chars+l;
    if item_no>0 then output doc_heads;
    if index(pre,'</TABLE>') then in_table=0;
  end;
  header_ok=(acc_ok=1 and form_ok=1 and cik_ok=1 and per_ok=1);
  if mod(_n_,500)=0 then putlog 'LM10X header and section files scanned=' _n_;
  path2=fullpath;
  output doc_headers;
run;
filename lmread clear;
options notes;

/* Retain page-suffix checks for explicit contents entries; the span minimum
   below handles brief Item 7–8 entries. Later Item 9–15 proximity is not a
   sufficient reason to reject a closed Item 7/Item 7A section. */
proc sort data=doc_heads out=heads_order;
  by doc_id line_no;
run;
proc sql;
  select sum(bare_item=1 and is7=1) as bare_item7_headings,
    sum(bare_item=1 and is8=1) as bare_item8_headings
  from doc_heads;
quit;
/* Pair each Item 7 with the first following Item 8 in one ordered scan. A later
   Item 7 replaces an open start; any intervening Item 7A is retained. */
data span_candidates(keep=doc_id start_line end_line span_chars has7a);
  set heads_order;
  by doc_id line_no;
  retain start_line start_chars has7a;
  if first.doc_id then call missing(start_line,start_chars,has7a);
  if is7=1 then do;
    start_line=line_no; start_chars=cum_chars; has7a=0;
  end;
  else if not missing(start_line) then do;
    if is7a=1 then has7a=1;
    if is8=1 then do;
      end_line=line_no; span_chars=cum_chars-start_chars;
      output;
      call missing(start_line,start_chars,has7a);
    end;
  end;
run;
proc sql;
  create table heading_doc_flags as
  select doc_id,max(is7=1) as has7,max(is7a=1) as has7a
  from doc_heads group by doc_id;
  create table span_doc_flags as
  select distinct doc_id from span_candidates;
  select sum(h.has7=1) as docs_with_item7,
    sum(h.has7a=1) as docs_with_item7a,
    sum(h.has7=1 and missing(s.doc_id)) as item7_docs_without_item8_close
  from heading_doc_flags as h left join span_doc_flags as s on h.doc_id=s.doc_id;
  create table clean_candidates as
  select c.* from span_candidates as c
  where c.span_chars>=1500;
  select count(*) as raw_closed_spans,count(distinct doc_id) as docs_with_closed_span,
    sum(has7a=1) as closed_spans_with_item7a
  from span_candidates;
  select count(*) as usable_spans,count(distinct doc_id) as docs_with_usable_span,
    sum(has7a=1) as usable_spans_with_item7a
  from clean_candidates;
quit;
proc sort data=clean_candidates out=clean_order;
  by doc_id start_line;
run;
data selected_span;
  set clean_order;
  by doc_id;
  if first.doc_id;
run;
proc sql;
  create table doc_bounds as
  select h.*,s.start_line as best_start,s.end_line as best_end,
    coalesce(s.span_chars,0) as best_chars,
    (h.header_ok=1 and not missing(s.start_line)) as section_ok
  from doc_headers as h left join selected_span as s on h.doc_id=s.doc_id;
  select count(*) as closed_candidates,
    sum(has7a=1) as closed_candidates_with_item7a
  from span_candidates;
quit;

proc sql;
  select study_year,count(*) as pair_docs,
    sum(cur_exists=1 and prev_exists=1) as exact_file_pairs,
    sum(cur_exists=0 or prev_exists=0) as no_exact_file_pairs
  from docpair_id group by study_year order by study_year;
  select p.study_year,count(*) as candidate_pairs,
    sum(c.acc_ok=1) as current_acc_match,
    sum(c.form_ok=1) as current_form_match,
    sum(c.cik_ok=1) as current_cik_match,
    sum(c.per_ok=1) as current_period_match,
    sum(c.acc_ok=1 and c.form_ok=1 and c.cik_ok=1 and c.per_ok=1) as current_headers_ok,
    sum(q.acc_ok=1) as prior_acc_match,
    sum(q.form_ok=1) as prior_form_match,
    sum(q.cik_ok=1) as prior_cik_match,
    sum(q.per_ok=1) as prior_period_match,
    sum(q.acc_ok=1 and q.form_ok=1 and q.cik_ok=1 and q.per_ok=1) as prior_headers_ok,
    sum(c.section_ok=1 and q.section_ok=1) as paired_sections_ok
  from docpair_id as p left join doc_bounds as c on p.cur_docid=c.doc_id
    left join doc_bounds as q on p.prev_docid=q.doc_id
  group by p.study_year order by p.study_year;
quit;

/* Tokenize each validated span with one word definition; keep sparse counts. */
filename lmread dummy;
options nonotes;
data doc_words(keep=doc_id id tf)
     doc_counts(keep=doc_id word_count sec_chars max_word_width)
     forms(keep=id word);
  set doc_bounds(where=(section_ok=1)) end=last_doc;
  length pre $140 word $1024;
  length in_table 3 line_no word_count tf rc pos match_pos match_len stop nsum max_word_width oldpos 8;
  length rxword id next_id 8;
  retain rxword next_id 0;
  if _n_=1 then do;
    rxword=prxparse('/[A-Za-z]+/');
    if missing(rxword) then do; putlog 'ERROR: word expression did not compile'; abort cancel; end;
    declare hash vocab(hashexp:16);
    vocab.defineKey('word');
    vocab.defineData('word','id');
    vocab.defineDone();
    declare hiter viter('vocab');
    declare hash h(hashexp:12);
    h.defineKey('id');
    h.defineData('id','tf');
    h.defineDone();
    declare hiter iter('h');
  end;
  rc=h.clear();
  if rc then do; putlog 'ERROR: document hash clear failed'; abort cancel; end;
  word_count=0; nsum=0; line_no=0; in_table=0; max_word_width=0;
  infile lmread filevar=path2 end=eof lrecl=32767 truncover;
  do until(eof);
    input;
    line_no+1;
    if line_no>=best_start and line_no<best_end then do;
      pre=upcase(substrn(_infile_,1,140));
      if index(pre,'<TABLE') then in_table=1;
      if not in_table then do;
        stop=lengthn(_infile_);
        pos=1;
        do while(pos<=stop);
          oldpos=pos;
          call prxnext(rxword,pos,stop,_infile_,match_pos,match_len);
          if missing(match_pos) or missing(match_len) or match_pos<=0 or match_len<=0 then leave;
          if pos<=oldpos then do;
            putlog 'ERROR: PRXNEXT did not advance the token cursor';
            abort cancel;
          end;
          if match_len>1024 then do;
            putlog 'ERROR: alphabetic token exceeds the full-word key width';
            abort cancel;
          end;
          word=lowcase(substrn(_infile_,match_pos,match_len));
          max_word_width=max(max_word_width,match_len);
          word_count+1;
          rc=vocab.find();
          if rc ne 0 then do;
            next_id+1; id=next_id; rc=vocab.add();
            if rc then do; putlog 'ERROR: vocabulary key add failed'; abort cancel; end;
          end;
          rc=h.find();
          if rc=0 then do; tf+1; rc=h.replace(); end;
          else do; tf=1; rc=h.add(); end;
          if rc then do; putlog 'ERROR: document word-count hash update failed'; abort cancel; end;
        end;
      end;
      if index(pre,'</TABLE>') then in_table=0;
    end;
  end;
  sec_chars=best_chars;
  output doc_counts;
  if mod(_n_,500)=0 then putlog 'LM10X token files processed=' _n_;
  rc=iter.first();
  do while(rc=0);
    nsum+tf;
    output doc_words;
    rc=iter.next();
  end;
  if nsum ne word_count then do; putlog 'ERROR: token frequency total mismatch'; abort cancel; end;
  if last_doc then do;
    rc=viter.first();
    do while(rc=0);
      output forms;
      rc=viter.next();
    end;
  end;
run;
filename lmread clear;
options notes;

%let scratch=%sysfunc(pathname(work));
data _null_;
  file "&scratch./forms.txt" encoding='us-ascii' dlm='09'x;
  set forms;
  put id word;
run;
filename port pipe "python3 -I -B -c 'from nltk.stem.porter import PorterStemmer as P; import sys; stem=P(mode=P.ORIGINAL_ALGORITHM).stem; from collections import deque; deque((print(i+chr(9)+w.strip()+chr(9)+(r or w.strip())+chr(9)+str(int(not r))) for i,w in (line.rstrip(chr(10)).split(chr(9),1) for line in sys.stdin) for r in [stem(w.strip())]),maxlen=0)' < '&scratch./forms.txt' 2> '&scratch./porter_stderr.txt'" encoding='utf-8';
data stemmap;
  infile port dlm='09'x lrecl=4096 truncover end=last;
  length id 8 word stem $1024 emptyfix 8;
  input id :best32. word :$1024. stem :$1024. emptyfix :best32.;
  if missing(word) or missing(stem) then bad=1;
run;
filename port clear;

proc sql noprint;
  select count(*),count(distinct id) into :n_forms trimmed,:n_form_ids trimmed from forms;
  select count(*),count(distinct id) into :n_stems trimmed,:n_stem_ids trimmed from stemmap;
  select sum(missing(word) or missing(stem)) into :n_bad trimmed from stemmap;
  select coalesce(sum(emptyfix),0) into :n_emptyfix trimmed from stemmap;
  select count(*) into :n_keybad trimmed
  from forms as f left join stemmap as s on f.id=s.id
  where missing(s.id) or f.word ne s.word;
quit;
data _null_;
  if &n_forms ne &n_form_ids or &n_forms ne &n_stems or
     &n_forms ne &n_stem_ids or &n_bad>0 or &n_keybad>0 then abort abend;
  putlog "Empty original-Porter stems mapped to their source token: &n_emptyfix";
  putlog "Vocabulary-to-stem key mismatches: &n_keybad";
run;
proc means data=doc_counts n mean min p99 max;
  var word_count sec_chars max_word_width;
run;

proc sql;
  create table pair_text0 as
  select p.*,c.best_chars as cur_chars,q.best_chars as prev_chars,
    c.section_ok as cur_secok,q.section_ok as prev_secok
  from docpair_id as p
  inner join doc_bounds as c on p.cur_docid=c.doc_id
  inner join doc_bounds as q on p.prev_docid=q.doc_id;
  create table pair_text as
  select p.*,c.word_count as cur_words,q.word_count as prev_words
  from pair_text0 as p
  inner join doc_counts as c on p.cur_docid=c.doc_id
  inner join doc_counts as q on p.prev_docid=q.doc_id
  where p.cur_secok=1 and p.prev_secok=1 and c.word_count>0 and q.word_count>0;
  create table doc_used0 as
  select cur_docid as doc_id from pair_text
  union
  select prev_docid as doc_id from pair_text;
  create table doc_used as
  select distinct doc_id from doc_used0;
  select count(*) into :n_docs trimmed from doc_used;
quit;

/* Preserve full stem strings once, but use an exact one-to-one numeric key in
   document-frequency and cosine joins to avoid sorting long strings per row. */
proc sort data=stemmap(keep=stem) out=stem_dict0 nodupkey;
  by stem;
run;
data stem_dict(keep=stem stem_id);
  set stem_dict0;
  stem_id=_n_;
run;
proc sql noprint;
  select count(*),count(distinct stem_id),count(distinct stem)
    into :n_dict_rows trimmed,:n_dict_ids trimmed,:n_dict_stems trimmed
  from stem_dict;
  create table stemmap_id as
  select m.id as word_id,d.stem_id
  from stemmap as m left join stem_dict as d on m.stem=d.stem;
  select count(*),count(distinct word_id),sum(missing(stem_id))
    into :n_map_rows trimmed,:n_map_ids trimmed,:n_map_bad trimmed
  from stemmap_id;
quit;
data _null_;
  if &n_dict_rows ne &n_dict_ids or &n_dict_rows ne &n_dict_stems or
     &n_map_rows ne &n_forms or &n_map_ids ne &n_forms or &n_map_bad ne 0 then abort abend;
  putlog "Distinct exact stem IDs: &n_dict_rows";
  putlog "Vocabulary words mapped one-to-one: &n_map_ids";
run;

proc sql;
  create table doc_stems0 as
  select w.doc_id,s.stem_id,sum(w.tf) as tf
  from doc_words as w inner join stemmap_id as s on w.id=s.word_id
  inner join doc_used as u on w.doc_id=u.doc_id
  group by w.doc_id,s.stem_id;
  create table stem_df as
  select stem_id,count(*) as df from doc_stems0 group by stem_id;
  create table doc_wt as
  select a.doc_id,a.stem_id,a.tf,b.df,
    (a.tf*log(&n_docs/b.df)) as wt
  from doc_stems0 as a inner join stem_df as b on a.stem_id=b.stem_id;
  create table doc_norm as
  select doc_id,sqrt(sum(wt*wt)) as norm from doc_wt group by doc_id;
  create table pair_dot as
  select p.gvkey,p.study_year,p.cur_docid,p.prev_docid,
    coalesce(sum(c.wt*q.wt),0) as dot
  from pair_text as p inner join doc_wt as c on p.cur_docid=c.doc_id
  inner join doc_wt as q on p.prev_docid=q.doc_id and c.stem_id=q.stem_id
  group by p.gvkey,p.study_year,p.cur_docid,p.prev_docid;
  create table pair_raw as
  select p.*,a.norm as norm_cur,b.norm as norm_prev,coalesce(d.dot,0) as dot
  from pair_text as p left join doc_norm as a on p.cur_docid=a.doc_id
  left join doc_norm as b on p.prev_docid=b.doc_id
  left join pair_dot as d on p.gvkey=d.gvkey and p.study_year=d.study_year
      and p.cur_docid=d.cur_docid and p.prev_docid=d.prev_docid;
quit;

data pair_raw;
  set pair_raw;
  if norm_cur>0 and norm_prev>0 then cosine=dot/(norm_cur*norm_prev);
  else cosine=.;
  if not missing(cosine) then do;
    if cosine<0 and cosine>-1e-10 then cosine=0;
    if cosine>1 and cosine<1+1e-10 then cosine=1;
    if cosine<0 or cosine>1 then cosine=.;
  end;
  rawscore=1-cosine;
run;

/* Appendix B: one pooled fifth-order current-length adjustment. */
data score_stage;
  set pair_raw;
  if not missing(rawscore) and cur_words>0;
  length_k=cur_words/1000;
  len2=length_k**2; len3=length_k**3; len4=length_k**4; len5=length_k**5;
run;
proc reg data=score_stage;
  model rawscore=length_k len2 len3 len4 len5;
  output out=score_fit r=score p=raw_fit;
run;
quit;
proc means data=score_fit n mean min p1 p99 max;
  var score rawscore raw_fit cur_words;
run;

/* Refined signed changes, Table 3 zero-fill then winsorization/absolute rank. */
proc sort data=score_fit; by gvkey study_year; run;
proc sort data=comp_pairs; by gvkey study_year; run;
data model_base;
  merge score_fit(in=a) comp_pairs(keep=gvkey study_year act_cur act_prev lct_cur lct_prev
    dlc_cur dlc_prev at_cur at_prev lt_cur lt_prev oancf_cur oancf_prev
    capx_cur capx_prev prcc_f epsfi_cur epsfi_prev epsfx_cur epsfx_prev
    ajex_cur ajex_prev adj_ratio epsfi_change epsfi_change_raw epsfx_change
    cshfd_cur cshfd_prev ib_cur ib_prev ni_cur ni_prev prev2date curdate prevdate
    curcd_cur curcd_prev curcd_cur_code curcd_prev_code fx_status currency_ok);
  by gvkey study_year;
  /* Price/EPS are dollar-denominated; retain only explicitly USD current and
     prior fiscal records before ratio construction, zero filling, or ranks. */
  if a and currency_ok=1;
  filing_order_reversal=(not missing(cur_fdate) and not missing(prev_fdate)
    and cur_fdate<prev_fdate);
  length current_cur current_prev debt_cur debt_prev lev_cur lev_prev fcf_cur fcf_prev 8;
  if lct_cur>0 then current_cur=act_cur/lct_cur; else current_cur=.;
  if lct_prev>0 then current_prev=act_prev/lct_prev; else current_prev=.;
  debt_cur=dlc_cur/at_cur; debt_prev=dlc_prev/at_prev;
  lev_cur=lt_cur/at_cur; lev_prev=lt_prev/at_prev;
  fcf_cur=(oancf_cur-capx_cur)/at_cur;
  fcf_prev=(oancf_prev-capx_prev)/at_prev;
  eps_signed=coalesce(epsfi_change,0);
  cur_signed=coalesce(current_cur-current_prev,0);
  debt_signed=coalesce(debt_cur-debt_prev,0);
  lev_signed=coalesce(lev_cur-lev_prev,0);
  fcf_signed=coalesce(fcf_cur-fcf_prev,0);
  asset_growth=(at_cur-at_prev)/at_prev;
  acquire=(not missing(asset_growth) and asset_growth>=1/3);
  downsize=(not missing(asset_growth) and asset_growth<=-1/3);
  epsfx_ok=(not missing(epsfx_cur) and not missing(epsfx_prev));
  epsfx_signed=coalesce(epsfx_change,0);
  epsfi_raw_signed=coalesce(epsfi_change_raw,0);
  gvkey_n=input(strip(gvkey),?? best32.);
  format asset_growth 12.6;
run;

proc sort data=model_base; by gvkey study_year; run;
data model_base;
  set model_base;
  by gvkey study_year;
run;

/* Dated CCM links for the fiscal-end PERMNO in each consecutive fiscal year. */
proc sql;
  create table link_hits as
  select m.gvkey,m.study_year,'C' as period length=1,
    l.lpermno,l.linkdt,l.linktype,l.linkprim,
    (l.linkprim='C') as prim_rank,(l.linktype='LU') as type_rank
  from model_base as m inner join ccm.ccmxpf_linktable as l
    on m.gvkey=l.gvkey and (missing(l.linkdt) or l.linkdt<=m.curdate)
      and (missing(l.linkenddt) or l.linkenddt>=m.curdate)
  where l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    and not missing(l.lpermno)
  union all
  select m.gvkey,m.study_year,'P' as period length=1,
    l.lpermno,l.linkdt,l.linktype,l.linkprim,
    (l.linkprim='C') as prim_rank,(l.linktype='LU') as type_rank
  from model_base as m inner join ccm.ccmxpf_linktable as l
    on m.gvkey=l.gvkey and (missing(l.linkdt) or l.linkdt<=m.prevdate)
      and (missing(l.linkenddt) or l.linkenddt>=m.prevdate)
  where l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    and not missing(l.lpermno);
quit;

proc sql;
  create table link_n as
  select gvkey,study_year,period,count(*) as n_link
  from link_hits group by gvkey,study_year,period;
quit;
proc sort data=link_hits out=link_order;
  by gvkey study_year period prim_rank type_rank descending linkdt lpermno;
run;
data link_best;
  set link_order;
  by gvkey study_year period;
  if first.period;
run;
proc sql;
  create table link_best_n as
  select b.*,n.n_link from link_best as b
  left join link_n as n on b.gvkey=n.gvkey and b.study_year=n.study_year
    and b.period=n.period;
quit;
proc sort data=link_best_n out=perm_source(keep=lpermno) nodupkey;
  by lpermno;
run;
data permnos;
  set perm_source;
  permno=lpermno;
  keep permno;
run;

proc sql;
  create table ret_windows as
  select m.gvkey,m.study_year,l.period,l.lpermno as permno,
    case when l.period='C' then m.prevdate else m.prev2date end as startdate format=date9.,
    case when l.period='C' then m.curdate else m.prevdate end as enddate format=date9.
  from model_base as m inner join link_best as l
    on m.gvkey=l.gvkey and m.study_year=l.study_year
  where not missing(l.lpermno)
    and ((l.period='C' and not missing(m.prevdate)) or
         (l.period='P' and not missing(m.prev2date)));
quit;

/* Compound available daily CRSP returns within Monday-start calendar weeks. */
data daily_pick(keep=permno date ret retx wkid);
  if _n_=1 then do;
    declare hash ph(dataset:'permnos');
    ph.defineKey('permno');
    ph.defineDone();
  end;
  set stock.dsf(keep=permno date ret retx
    where=(date>='01jan1994'd and date<='31dec2012'd));
  if ph.check()=0;
  wkid=intnx('week.2',date,0,'beginning');
run;
proc sort data=daily_pick;
  by permno wkid date;
run;
data week_returns(keep=permno wkid weekdate ret_week retx_week nret nretx);
  set daily_pick;
  by permno wkid;
  retain prod prodx nret nretx weekdate;
  if first.wkid then do;
    prod=1; prodx=1; nret=0; nretx=0; weekdate=.;
  end;
  weekdate=date;
  if not missing(ret) then do; prod=prod*(1+ret); nret+1; end;
  if not missing(retx) then do; prodx=prodx*(1+retx); nretx+1; end;
  if last.wkid then do;
    if nret>0 then ret_week=prod-1; else ret_week=.;
    if nretx>0 then retx_week=prodx-1; else retx_week=.;
    output;
  end;
run;

proc sql;
  create table window_weeks as
  select w.gvkey,w.study_year,w.period,v.ret_week,v.retx_week
  from ret_windows as w inner join week_returns as v
    on w.permno=v.permno and v.weekdate>w.startdate and v.weekdate<=w.enddate;
quit;
proc means data=window_weeks noprint nway;
  class gvkey study_year period;
  var ret_week retx_week;
  output out=vol0(drop=_type_ _freq_)
    n=n_week n_weekx std=stdret stdretx;
run;
data vol_stats;
  set vol0;
  if n_week<20 then stdret=.;
  if n_weekx<20 then stdretx=.;
run;
proc sql;
  create table model_returns0 as
  select m.*,c.stdret as stdret_cur,p.stdret as stdret_prev,
    c.stdretx as stdretx_cur,p.stdretx as stdretx_prev,
    c.n_week as current_weeks,p.n_week as prior_weeks,
    c.n_weekx as current_weeksx,p.n_weekx as prior_weeksx
  from model_base as m
  left join vol_stats as c on m.gvkey=c.gvkey and m.study_year=c.study_year and c.period='C'
  left join vol_stats as p on m.gvkey=p.gvkey and m.study_year=p.study_year and p.period='P';
quit;
data model_returns;
  set model_returns0;
  stdret_change=stdret_cur-stdret_prev;
  stdretx_change=stdretx_cur-stdretx_prev;
  ret_compare_ok=(not missing(stdret_change) and not missing(stdretx_change));
  stdret_signed=coalesce(stdret_change,0);
  stdretx_signed=coalesce(stdretx_change,0);
run;

/* Zero-fill missing change measures, then winsorize signed values and rank abs. */
proc means data=model_returns noprint p1 p99;
  var eps_signed cur_signed debt_signed lev_signed fcf_signed stdret_signed stdretx_signed;
  output out=pool_cut
    p1=eps_p1 cur_p1 debt_p1 lev_p1 fcf_p1 std_p1 stdx_p1
    p99=eps_p99 cur_p99 debt_p99 lev_p99 fcf_p99 std_p99 stdx_p99;
run;
data pool_rank_in;
  if _n_=1 then set pool_cut;
  set model_returns;
  eps_w=max(eps_p1,min(eps_p99,eps_signed));
  cur_w=max(cur_p1,min(cur_p99,cur_signed));
  debt_w=max(debt_p1,min(debt_p99,debt_signed));
  lev_w=max(lev_p1,min(lev_p99,lev_signed));
  fcf_w=max(fcf_p1,min(fcf_p99,fcf_signed));
  std_w=max(std_p1,min(std_p99,stdret_signed));
  stdx_w=max(stdx_p1,min(stdx_p99,stdretx_signed));
  eps_abs=abs(eps_w); cur_abs=abs(cur_w); debt_abs=abs(debt_w);
  lev_abs=abs(lev_w); fcf_abs=abs(fcf_w); std_abs=abs(std_w); stdx_abs=abs(stdx_w);
run;
proc rank data=pool_rank_in out=pool_rank groups=10 ties=mean;
  var eps_abs cur_abs debt_abs lev_abs fcf_abs std_abs stdx_abs;
  ranks eps0 cur0 debt0 lev0 fcf0 std0 stdx0;
run;
data pool_rank;
  set pool_rank;
  epsfi_rank=eps0+1; current_rank=cur0+1; debt_rank=debt0+1;
  leverage_rank=lev0+1; fcf_rank=fcf0+1; stdret_rank=std0+1; stdretx_rank=stdx0+1;
  lcr=mean(current_rank,debt_rank,leverage_rank,fcf_rank);
run;

/* EPSFI, EPSFX, and raw-EPSFI variants use identical observations and cutoffs. */
proc means data=model_returns(where=(epsfx_ok=1)) noprint p1 p99;
  var eps_signed epsfx_signed epsfi_raw_signed cur_signed debt_signed lev_signed fcf_signed stdret_signed;
  output out=eps_cut
    p1=fi_p1 fx_p1 raw_p1 cur_p1 debt_p1 lev_p1 fcf_p1 std_p1
    p99=fi_p99 fx_p99 raw_p99 cur_p99 debt_p99 lev_p99 fcf_p99 std_p99;
run;
data eps_rank_in;
  if _n_=1 then set eps_cut;
  set model_returns;
  if epsfx_ok=1;
  fi_w=max(fi_p1,min(fi_p99,eps_signed));
  fx_w=max(fx_p1,min(fx_p99,epsfx_signed));
  raw_w=max(raw_p1,min(raw_p99,epsfi_raw_signed));
  cur_w=max(cur_p1,min(cur_p99,cur_signed));
  debt_w=max(debt_p1,min(debt_p99,debt_signed));
  lev_w=max(lev_p1,min(lev_p99,lev_signed));
  fcf_w=max(fcf_p1,min(fcf_p99,fcf_signed));
  std_w=max(std_p1,min(std_p99,stdret_signed));
  fi_abs=abs(fi_w); fx_abs=abs(fx_w); raw_abs=abs(raw_w);
  cur_abs=abs(cur_w); debt_abs=abs(debt_w); lev_abs=abs(lev_w);
  fcf_abs=abs(fcf_w); std_abs=abs(std_w);
run;
proc rank data=eps_rank_in out=eps_rank groups=10 ties=mean;
  var fi_abs fx_abs raw_abs cur_abs debt_abs lev_abs fcf_abs std_abs;
  ranks fi0 fx0 raw0 cur0 debt0 lev0 fcf0 std0;
run;
data eps_rank;
  set eps_rank;
  epsfi_common_rank=fi0+1; epsfx_common_rank=fx0+1;
  epsfi_raw_common_rank=raw0+1; current_common_rank=cur0+1;
  debt_common_rank=debt0+1; leverage_common_rank=lev0+1;
  fcf_common_rank=fcf0+1; stdret_common_rank=std0+1;
  lcr_common=mean(current_common_rank,debt_common_rank,
    leverage_common_rank,fcf_common_rank);
run;

proc sort data=pool_rank; by gvkey study_year; run;
proc sort data=eps_rank; by gvkey study_year; run;
data final_rank;
  merge pool_rank(in=a) eps_rank;
  by gvkey study_year;
  if a;
  eps_compare_ok=(epsfx_ok=1 and not missing(epsfi_change) and not missing(epsfx_change));
run;

proc sql;
  title 'Final score pairs retained for regression by fiscal year and currency';
  select study_year,fx_status,count(*) as regression_rows,
    sum(currency_ok ne 1) as unsupported_currency_rows
  from final_rank
  group by study_year,fx_status
  order by study_year,fx_status;
  title;
  select study_year,count(*) as score_pairs,
    sum(eps_compare_ok=1) as eps_common_pairs,
    sum(ret_compare_ok=1) as return_common_pairs,
    sum(missing(stdret_change)) as return_change_zero_filled,
    sum(missing(current_cur-current_prev)) as current_change_zero_filled,
    sum(missing(debt_cur-debt_prev)) as debt_change_zero_filled,
    sum(missing(lev_cur-lev_prev)) as leverage_change_zero_filled,
    sum(missing(fcf_cur-fcf_prev)) as fcf_change_zero_filled
  from final_rank group by study_year order by study_year;
  select period,count(*) as linked_endpoints,
    sum(n_link>1) as endpoints_with_multiple_links,
    sum(linktype='LU') as selected_lu_links
  from link_best_n group by period;
quit;
proc means data=final_rank n mean std min p1 p25 p50 p75 p99 max;
  var score rawscore raw_fit cur_words eps_signed epsfx_signed stdret_change lcr;
run;
proc means data=final_rank n min max;
  var epsfi_rank current_rank debt_rank leverage_rank fcf_rank stdret_rank stdretx_rank lcr;
run;

data out.mda_reg;
  set final_rank;
  label score='Length-adjusted MD&A modification score'
    rawscore='Raw MD&A difference score'
    epsfi_rank='Absolute split-adjusted diluted EPS change decile'
    epsfx_common_rank='Absolute split-adjusted EPSFX change decile'
    current_rank='Absolute current-ratio change decile'
    debt_rank='Absolute short-term debt change decile'
    leverage_rank='Absolute leverage change decile'
    fcf_rank='Absolute free-cash-flow change decile'
    stdret_rank='Absolute weekly RET volatility change decile'
    stdretx_rank='Absolute weekly RETX volatility change decile'
    lcr='Mean component decile rank for liquidity and capital resources'
    acquire='Asset growth of one-third or more'
    downsize='Asset decrease of one-third or more';
  keep gvkey gvkey_n study_year score rawscore raw_fit cur_words
    filing_order_reversal
    epsfi_rank current_rank debt_rank leverage_rank fcf_rank stdret_rank stdretx_rank lcr
    acquire downsize eps_compare_ok ret_compare_ok
    epsfi_common_rank epsfx_common_rank epsfi_raw_common_rank
    current_common_rank debt_common_rank leverage_common_rank
    fcf_common_rank stdret_common_rank lcr_common
    eps_signed epsfx_signed epsfi_raw_signed current_cur current_prev
    debt_cur debt_prev lev_cur lev_prev fcf_cur fcf_prev
    stdret_cur stdret_prev stdretx_cur stdretx_prev stdret_change stdretx_change;
run;
