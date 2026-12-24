options compress=yes;

%let root=%sysget(ACCTREPL_SAS_ROOT);
%let lmroot=%sysget(ACCTREPL_LM10X);
%let inputcsv=%sysget(ACCTREPL_INPUT_1);

libname comp "&root/comp/d_na" access=readonly;
libname sec  "&root/sec/common" access=readonly;
libname crsp "&root/crsp/a_stock" access=readonly;
libname ccm  "&root/crsp/a_ccm" access=readonly;
libname out 'data/s_main';

filename frfile "&inputcsv" encoding='utf-8';
filename lm dummy;

/* The registered full run reads the verified 190,191-row frame. The private
   native smoke run supplies a deterministic form-year-stratified subset. */
data frame0;
  infile frfile dsd dlm=',' firstobs=2 truncover lrecl=32767;
  length date_text $10 form $8 accession $20 cik_text $12 issuer_paths 8;
  length cik $10 filename $256 cik_file $16 accession_file $20;
  input date_text :$10. form :$8. accession :$20. cik_text :$12. issuer_paths :best32.;
  filing_date=input(date_text,yymmdd10.);
  cik_num=input(strip(cik_text),?? best12.);
  if not missing(filing_date) and not missing(cik_num) then do;
    cik=put(cik_num,z10.);
    year=year(filing_date);
    qtr=ceil(month(filing_date)/3);
    cik_file=strip(put(cik_num,best12.));
    accession_file=strip(accession);
    filename=cats(put(year,4.),'/QTR',put(qtr,1.),'/',put(filing_date,yymmddn8.),'_',strip(form),
      '_edgar_data_',strip(cik_file),'_',strip(accession_file),'.txt');
    output;
  end;
  format filing_date yymmdd10.;
  keep cik filing_date form accession issuer_paths year filename;
run;

/* Read each exact named author-maintained Stage One file through end of file.
   LENGTH= observes the actual record size even when the SAS character buffer
   is capped at 32,767. Hold each physical record and read longer lines
   in whitespace-delimited slices. This avoids cutting words or NON-GAAP.
   Do not silently accept a truncated record or an unsplittable token. */
data filing_text;
  set frame0;
  length fullpath $512 line $32767 upper $32767 bodypart $32767 clean $32767 wordline $32767;
  length file_present header_closed header_ok identity_ok field_identity_ok filename_identity_ok filename_conflict non_gaap 8;
  length accession_field_match form_field_match filename_match gross_file_size word_count max_line lines_read 8;
  length line_length eof in_tag pos closepos lastopen lastclose nwords 8;
  length size_text $64 found_accession $20 found_form $8 found_filename $256;
  retain re_size re_accession re_form re_filename re_tag re_words;
  if _n_=1 then do;
    re_size=prxparse('/<GROSSFILESIZE>\s*([0-9,]+)\s*<\/GROSSFILESIZE>/i');
    re_accession=prxparse('/ACCESSION[- ]NUMBER[^0-9]*([0-9]{10}-[0-9]{2}-[0-9]{6})/i');
    re_form=prxparse('/CONFORMED SUBMISSION TYPE[^A-Z0-9]*(10KSB40|10KSB|10-KSB40|10-KSB|10-K405|10-K)/i');
    re_filename=prxparse('/<FILENAME>\s*([^<\r\n]+)/i');
    re_tag=prxparse('s/<[^>]*>/ /i');
    re_words=prxparse('s/[^A-Za-z]+/ /o');
  end;
  fullpath=cats(strip("&lmroot"),'/',strip(filename));
  file_present=fileexist(fullpath);
  header_closed=0; header_ok=0; identity_ok=0; field_identity_ok=0; filename_identity_ok=0;
  accession_field_match=0; form_field_match=0; filename_match=0; filename_conflict=0;
  found_accession=''; found_form=''; found_filename='';
  non_gaap=0; gross_file_size=.; word_count=0; max_line=0; lines_read=0; in_tag=0;
  if file_present then do;
    eof=0;
    infile lm filevar=fullpath end=eof lrecl=1048576 length=line_length truncover;
    do until(eof);
      input @;
      lines_read+1;
      max_line=max(max_line,line_length);
      if line_length>=1048576 then do;
        put 'ERROR: Filing reaches the physical line buffer limit.';
        abort cancel;
      end;
      if header_closed and word_count>=2000 then do;
        if non_gaap then do;
          input;
          continue;
        end;
        if line_length<=32767 and in_tag=0 then do;
          input @1 line $char32767. @;
          if indexc(trimn(line),'<')=0 then do;
            if find(trimn(line),'NON-GAAP','i')>0 then non_gaap=1;
            input;
            continue;
          end;
        end;
      end;
      offset=1;
      do while(offset<=line_length);
        width=min(line_length-offset+1,32767);
        input @offset line $varying32767. width @;
        if offset+width-1<line_length then do;
          width=findc(line,' ','bs');
          if width<1 then do;
            put 'ERROR: No whitespace boundary available for a long physical line.';
            abort cancel;
          end;
          line=substr(line,1,width);
        end;
        offset=offset+width;
        if not header_closed then do;
          upper=upcase(trimn(line));
          if prxmatch(re_size,trimn(line)) then do;
            size_text=compress(prxposn(re_size,1,trimn(line)),',');
            gross_file_size=input(size_text,best32.);
          end;
          if prxmatch(re_accession,trimn(line)) then found_accession=prxposn(re_accession,1,trimn(line));
          if prxmatch(re_form,trimn(line)) then found_form=upcase(prxposn(re_form,1,trimn(line)));
          if prxmatch(re_filename,trimn(line)) then do;
            found_filename=strip(prxposn(re_filename,1,trimn(line)));
            if lowcase(found_filename)=lowcase(scan(filename,-1,'/')) then filename_match=1;
            else filename_conflict=1;
          end;
          pos=find(upper,'</HEADER>');
          if pos>0 then do;
            header_closed=1;
            bodypart=substr(line,pos+9);
          end;
          else bodypart='';
        end;
        else bodypart=line;
        if header_closed and not (word_count>=2000 and non_gaap) then do;
          if in_tag or index(trimn(bodypart),'<')>0 then do;
            if in_tag then do;
              closepos=findc(bodypart,'>');
              if closepos=0 then bodypart='';
              else do;
                bodypart=substr(bodypart,closepos+1);
                in_tag=0;
              end;
            end;
            if lengthn(trimn(bodypart))>0 then do;
              lastopen=findc(trimn(bodypart),'<','b');
              lastclose=findc(trimn(bodypart),'>','b');
              if lastopen>lastclose then do;
                in_tag=1;
                if lastopen>1 then bodypart=substr(bodypart,1,lastopen-1);
                else bodypart='';
              end;
              clean=prxchange(re_tag,-1,trimn(bodypart));
              if non_gaap=0 and find(trimn(clean),'NON-GAAP','i')>0 then non_gaap=1;
              if word_count<2000 then do;
                wordline=prxchange(re_words,-1,trimn(clean));
                nwords=countw(wordline,' ');
                word_count=min(2000,word_count+nwords);
              end;
            end;
          end;
          else do;
            if non_gaap=0 and find(trimn(bodypart),'NON-GAAP','i')>0 then non_gaap=1;
            if word_count<2000 then do;
              wordline=prxchange(re_words,-1,trimn(bodypart));
              nwords=countw(wordline,' ');
              word_count=min(2000,word_count+nwords);
            end;
          end;
        end;
      end;
      input;
    end;
  end;
  accession_field_match=(not missing(found_accession) and upcase(strip(found_accession))=upcase(strip(accession)));
  form_field_match=(not missing(found_form) and upcase(strip(found_form))=upcase(strip(form)));
  field_identity_ok=(accession_field_match and form_field_match);
  filename_identity_ok=(filename_match and not filename_conflict
                        and (missing(found_accession) or accession_field_match)
                        and (missing(found_form) or form_field_match));
  identity_ok=(field_identity_ok or filename_identity_ok);
  header_ok=(header_closed and identity_ok);
  keep cik filing_date form accession issuer_paths year filename file_present header_ok
       header_closed identity_ok field_identity_ok filename_identity_ok filename_conflict
       accession_field_match form_field_match gross_file_size non_gaap word_count max_line lines_read;
  format filing_date yymmdd10.;
run;

proc sql;
  title 'Filing text and header integrity counts';
  select count(*) as frame_paths,
         sum(file_present) as files_present,
         sum(header_closed) as headers_closed,
         sum(identity_ok) as header_identities_match,
         sum(field_identity_ok) as standard_field_matches,
         sum(filename_identity_ok and not field_identity_ok) as filename_identity_fallbacks,
         sum(header_ok) as verified_headers,
         sum(gross_file_size>0) as positive_original_sizes,
         sum(word_count>=2000) as text_word_eligible,
         sum(non_gaap) as body_non_gaap_hits,
         max(max_line) as maximum_record_characters
  from filing_text;
  title 'Annual form-year filing checks';
  select year, form, count(*) as issuer_paths,
         sum(file_present) as files_present,
         sum(header_closed) as headers_closed,
         sum(identity_ok) as identity_matches,
         sum(word_count>=2000) as text_word_eligible,
         sum(non_gaap) as body_non_gaap_hits
  from filing_text group by year, form order by year, form;
quit;

/* One original form per issuer and calendar filing year; earliest date and
   accession order break ties. Keep issuer CIK as part of the observation key. */
proc sort data=filing_text out=filing_sorted;
  by cik year filing_date accession;
run;
data one_per_year;
  set filing_sorted;
  by cik year filing_date accession;
  if first.year;
  if file_present and header_ok and gross_file_size>0 and word_count>=2000;
  log_file_size=log(gross_file_size/1000000);
run;
proc sort data=one_per_year out=spaced;
  by cik filing_date accession;
run;
data spaced;
  set spaced;
  by cik;
  retain last_keep;
  if first.cik then last_keep=.;
  if missing(last_keep) or filing_date-last_keep>=180 then do;
    output;
    last_keep=filing_date;
  end;
  drop last_keep;
run;

/* Dated SEC CIK-GVKEY history. */
data cik_gvkey;
  set sec.wciklink_gvkey(keep=cik gvkey sec_start_date sec_end_date link_start_date link_end_date);
  cik_num=input(strip(cik),?? best12.);
  if not missing(cik_num) and not missing(gvkey);
  format sec_start_date sec_end_date link_start_date link_end_date yymmdd10.;
run;
proc sql;
  create table cik_gvkey_valid as
  select distinct f.cik, f.accession, f.filing_date, f.form, f.year, f.filename,
         f.gross_file_size, f.log_file_size, f.non_gaap, g.gvkey
  from spaced as f inner join cik_gvkey as g
    on input(f.cik,10.)=g.cik_num
   and f.filing_date>=coalesce(g.sec_start_date,'01JAN1900'd)
   and f.filing_date<=coalesce(g.sec_end_date,'31DEC9999'd)
   and f.filing_date>=coalesce(g.link_start_date,'01JAN1900'd)
   and f.filing_date<=coalesce(g.link_end_date,'31DEC9999'd);
  create table cik_gvkey_count as
  select cik, accession, count(distinct gvkey) as n_gvkey
  from cik_gvkey_valid group by cik, accession;
  create table cik_gvkey_one as
  select v.* from cik_gvkey_valid as v inner join cik_gvkey_count as c
    on v.cik=c.cik and v.accession=c.accession and c.n_gvkey=1;
quit;

/* Dated, primary CRSP/Compustat link history. */
data ccm_valid;
  set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
  if upcase(linktype) in ('LC','LU') and upcase(linkprim) in ('P','C') and not missing(lpermno);
run;
proc sql;
  create table firm_perm_valid as
  select distinct f.cik, f.accession, f.filing_date, f.form, f.year, f.filename,
         f.gross_file_size, f.log_file_size, f.non_gaap, f.gvkey, c.lpermno as permno
  from cik_gvkey_one as f inner join ccm_valid as c
    on f.gvkey=c.gvkey
   and f.filing_date>=coalesce(c.linkdt,'01JAN1900'd)
   and f.filing_date<=coalesce(c.linkenddt,'31DEC9999'd);
  create table firm_perm_count as
  select cik, accession, count(distinct permno) as n_permno
  from firm_perm_valid group by cik, accession;
  create table firm_perm_one as
  select v.* from firm_perm_valid as v inner join firm_perm_count as c
    on v.cik=c.cik and v.accession=c.accession and c.n_permno=1;
quit;

/* Trading-day index and event date: first CRSP index session on or after filing. */
proc sort data=crsp.dsi(keep=date vwretd where=(date between '01JAN1993'd and '31DEC2012'd))
          out=dsi0;
  by date;
run;
data dsi_day;
  set dsi0;
  by date;
  if first.date;
  td+1;
  format date yymmdd10.;
run;
proc sql;
  create table event_date as
  select f.*, min(d.date) as event_date format=yymmdd10.
  from firm_perm_one as f left join dsi_day as d
    on d.date>=f.filing_date and d.date<=f.filing_date+10
  group by f.cik, f.accession, f.filing_date, f.form, f.year, f.filename,
           f.gross_file_size, f.log_file_size, f.non_gaap, f.gvkey, f.permno;
  create table event_index as
  select e.*, d.td as event_td
  from event_date as e left join dsi_day as d on e.event_date=d.date;
  create table day_minus_one as
  select e.cik, e.accession, e.event_date, e.event_td, d.date as date_m1 format=yymmdd10.
  from event_index as e left join dsi_day as d on d.td=e.event_td-1;
quit;

/* Dated share, exchange, and two-digit industry classification on day -1. */
proc sql;
  create table names_valid as
  select distinct e.cik, e.accession, e.event_date, e.event_td, e.date_m1,
         n.permno, n.shrcd, n.exchcd, n.siccd
  from day_minus_one as e inner join firm_perm_one as f
    on e.cik=f.cik and e.accession=f.accession
  inner join crsp.dsenames as n
    on f.permno=n.permno and e.date_m1 between n.namedt and n.nameendt;
  create table names_count as
  select cik, accession, count(distinct cats(permno,'|',shrcd,'|',exchcd,'|',siccd)) as n_names
  from names_valid group by cik, accession;
  create table names_one as
  select v.* from names_valid as v inner join names_count as c
    on v.cik=c.cik and v.accession=c.accession and c.n_names=1
  where v.shrcd in (10,11) and v.exchcd in (1,2,3) and not missing(v.siccd);
quit;

proc sql;
  title 'Dated CRSP name-interval ambiguity checks';
  select count(*) as matched_filing_keys,
         sum(n_names=1) as unambiguous_name_keys,
         sum(n_names>1) as conflicting_name_keys
  from names_count;
quit;

/* Restrict CRSP daily returns to event-linked securities and trading windows. */
proc sql;
  create table event_returns(compress=yes) as
  select e.cik, e.accession, e.filing_date, e.event_date, e.event_td,
         s.date, i.td-e.event_td as event_day, s.ret, i.vwretd,
         s.prc, s.shrout
  from event_index as e inner join crsp.dsf as s
    on e.permno=s.permno and s.date between e.event_date-390 and e.event_date+60
  inner join dsi_day as i on s.date=i.date
  where i.td between e.event_td-257 and e.event_td+28;
quit;

/* Window-specific market models, with ordinary daily stock and VW-index returns. */
data pre_alpha;
  set event_returns;
  if -252<=event_day<=-6 and not missing(ret) and not missing(vwretd);
  ret_pct=100*ret; market_pct=100*vwretd;
run;
proc sort data=pre_alpha; by cik accession; run;
proc sql;
  create table alpha_n as select cik, accession, count(*) as n_alpha
  from pre_alpha group by cik, accession;
quit;
proc sort data=alpha_n; by cik accession; run;
proc reg data=pre_alpha outest=alpha_raw noprint;
  by cik accession;
  model ret_pct=market_pct;
quit;
data alpha_est;
  merge alpha_raw(in=a) alpha_n;
  by cik accession;
  if a and _TYPE_='PARMS' and n_alpha>=60;
  rename intercept=pre_alpha;
  keep cik accession intercept n_alpha;
run;
data pre_rmse;
  set event_returns;
  if -257<=event_day<=-6 and not missing(ret) and not missing(vwretd);
  ret_pct=100*ret; market_pct=100*vwretd;
run;
proc sort data=pre_rmse; by cik accession; run;
proc sql;
  create table prermse_n as select cik, accession, count(*) as n_prermse
  from pre_rmse group by cik, accession;
quit;
proc sort data=prermse_n; by cik accession; run;
proc reg data=pre_rmse outest=prermse_raw noprint;
  by cik accession;
  model ret_pct=market_pct;
quit;
data prermse_est;
  merge prermse_raw(in=a) prermse_n;
  by cik accession;
  if a and _TYPE_='PARMS' and n_prermse>=60;
  rename _RMSE_=pre_rmse;
  keep cik accession _RMSE_ n_prermse;
run;
data post_rmse;
  set event_returns;
  if 6<=event_day<=28 and not missing(ret) and not missing(vwretd);
  ret_pct=100*ret; market_pct=100*vwretd;
run;
proc sort data=post_rmse; by cik accession; run;
proc sql;
  create table post_n as select cik, accession, count(*) as n_post
  from post_rmse group by cik, accession;
quit;
proc sort data=post_n; by cik accession; run;
proc reg data=post_rmse outest=post_raw noprint;
  by cik accession;
  model ret_pct=market_pct;
quit;
data post_est;
  merge post_raw(in=a) post_n;
  by cik accession;
  if a and _TYPE_='PARMS' and n_post>=10;
  rename _RMSE_=post_rmse;
  keep cik accession _RMSE_ n_post;
run;

/* Day -1 market capitalization and two-day absolute buy-and-hold abnormal return. */
proc sql;
  create table event_controls as
  select r.cik, r.accession,
         max(case when r.event_day=-1 then abs(r.prc) end) as price_m1,
         max(case when r.event_day=-1 then r.shrout end) as shrout_m1,
         max(case when r.event_day=0 then r.ret end) as ret0,
         max(case when r.event_day=1 then r.ret end) as ret1,
         max(case when r.event_day=0 then r.vwretd end) as vw0,
         max(case when r.event_day=1 then r.vwretd end) as vw1
  from event_returns as r group by r.cik, r.accession;
quit;
data event_controls;
  set event_controls;
  if not missing(price_m1) and not missing(shrout_m1) and shrout_m1>0 then market_cap_m=price_m1*shrout_m1/1000;
  if nmiss(ret0,ret1,vw0,vw1)=0 then abs_filing_return=100*abs((1+ret0)*(1+ret1)-(1+vw0)*(1+vw1));
  if price_m1>=3 and market_cap_m>0 then log_size_m=log(market_cap_m);
run;

/* Most recent available standard annual accounting observation before filing. */
data funda0;
  set comp.funda(keep=gvkey datadate indfmt consol popsrc datafmt seq ceq txditc pstkrv pstkl pstk curcd);
  if indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
     and '01JAN1990'd<=datadate<='31DEC2011'd;
  pref=coalesce(pstkrv,pstkl,pstk);
  if not missing(seq) and not missing(txditc) and not missing(pref) then book_equity=seq+txditc-pref;
  else if missing(seq) and not missing(ceq) and not missing(txditc) then book_equity=ceq+txditc;
  /* Preserve the latest date. Do not backfill an older USD book balance. */
  if curcd ne 'USD' then call missing(book_equity);
  keep gvkey datadate book_equity curcd;
run;
proc sql;
  title 'Book balance currency diagnostic before linking to the dollar stock price';
  select curcd, count(*) as observations from funda0 group by curcd;
  create table funda_key_stats as
  select gvkey, datadate, count(*) as n_source_rows,
         count(distinct book_equity) as n_book_values,
         sum(missing(book_equity)) as n_missing_book,
         min(book_equity) as min_book_equity,
         max(book_equity) as max_book_equity
  from funda0 group by gvkey, datadate;
  create table funda_clean as
  select gvkey, datadate,
         case when n_book_values<=1 and (n_missing_book=0 or n_book_values=0)
              then min_book_equity else . end as book_equity,
         case when n_book_values>1 or (n_missing_book>0 and n_book_values>0)
              then 1 else 0 end as book_conflict
  from funda_key_stats;
  title 'Compustat dated-key duplicate and conflict checks';
  select count(*) as gvkey_dates,
         sum(n_source_rows>1) as repeated_source_keys,
         sum(n_book_values>1 or (n_missing_book>0 and n_book_values>0)) as conflicting_book_keys
  from funda_key_stats;
quit;
proc sql;
  create table funda_candidates as
  select f.cik, f.accession, f.filing_date, f.gvkey,
         a.datadate, a.book_equity
  from event_index as f inner join funda_clean as a
    on f.gvkey=a.gvkey and a.datadate<=f.filing_date;
  create table funda_latest_date as
  select cik, accession, max(datadate) as datadate
  from funda_candidates group by cik, accession;
  create table funda_latest as
  select c.cik, c.accession, c.book_equity
  from funda_candidates as c inner join funda_latest_date as m
    on c.cik=m.cik and c.accession=m.accession and c.datadate=m.datadate;
quit;

/* Final construction retains all joined candidate keys; Stata marks complete cases. */
proc sql;
  create table final0 as
  select distinct e.cik, e.accession, e.filing_date, e.form, e.year as filing_year,
         e.gvkey, e.permno, e.event_date, e.filename,
         e.gross_file_size, e.log_file_size, e.non_gaap,
         n.siccd, floor(n.siccd/100) as industry, n.exchcd,
         a.pre_alpha, p.pre_rmse, z.post_rmse,
         c.abs_filing_return, c.log_size_m,
         f.book_equity, c.market_cap_m,
         case when f.book_equity>0 and c.market_cap_m>0 then log(f.book_equity/c.market_cap_m) else . end as log_book_to_market,
         case when n.exchcd=3 then 1 else 0 end as nasdaq
  from event_index as e
  inner join names_one as n on e.cik=n.cik and e.accession=n.accession
  left join alpha_est as a on e.cik=a.cik and e.accession=a.accession
  left join prermse_est as p on e.cik=p.cik and e.accession=p.accession
  left join post_est as z on e.cik=z.cik and e.accession=z.accession
  left join event_controls as c on e.cik=c.cik and e.accession=c.accession
  left join funda_latest as f on e.cik=f.cik and e.accession=f.accession;
  create table final_key_counts as
  select cik, accession, count(*) as n_rows
  from final0 group by cik, accession;
  title 'Pre-export key multiplicity check';
  select count(*) as keys, sum(n_rows>1) as repeated_keys, max(n_rows) as max_rows_per_key
  from final_key_counts;
quit;
data _null_;
  set final_key_counts;
  if n_rows>1 then do;
    put 'ERROR: Distinct scientific rows remain for a CIK-accession key; construction stopped before export.';
    abort cancel;
  end;
run;
proc sort data=final0 out=out.sample;
  by cik accession;
run;

proc sql;
  title 'Final key and coverage reconciliation';
  select count(*) as rows,
         count(distinct cats(cik,'|',accession)) as distinct_keys,
         sum(not missing(post_rmse)) as post_rmse,
         sum(not missing(pre_alpha)) as pre_alpha,
         sum(not missing(pre_rmse)) as pre_rmse,
         sum(not missing(abs_filing_return)) as filing_return,
         sum(not missing(log_size_m)) as market_size,
         sum(not missing(log_book_to_market)) as book_to_market,
         sum(not missing(nasdaq)) as exchange_indicator
  from out.sample;
  title 'Complete-case counts by filing year';
  select filing_year, count(*) as joined_keys,
         sum(nmiss(post_rmse,non_gaap,log_file_size,pre_alpha,pre_rmse,
                   abs_filing_return,log_size_m,log_book_to_market,nasdaq,industry)=0) as complete_model_rows
  from out.sample group by filing_year order by filing_year;
quit;
proc contents data=out.sample varnum; run;
title;
