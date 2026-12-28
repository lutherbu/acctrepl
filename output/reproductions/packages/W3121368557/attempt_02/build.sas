options nocenter nodate nonumber linesize=160 pagesize=60 msglevel=i;
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&sasroot/comp/d_na" access=readonly;
libname crsp "&sasroot/crsp/a_stock" access=readonly;
libname ccm "&sasroot/crsp/a_ccm" access=readonly;
libname ff "&sasroot/ff" access=readonly;
libname ibes "&sasroot/ibes" access=readonly;
libname tfn "&sasroot/tfn/s34" access=readonly;
libname audit "&sasroot/audit/audit_comp" access=readonly;
libname sec "&sasroot/sec/common" access=readonly;
libname apps "&sasroot/wrdsapps/linking/iclink" access=readonly;
libname out "data";

%macro checklibs;
%if %sysfunc(libref(comp)) ne 0 or %sysfunc(libref(crsp)) ne 0 or %sysfunc(libref(ccm)) ne 0 or
    %sysfunc(libref(ff)) ne 0 or %sysfunc(libref(ibes)) ne 0 or %sysfunc(libref(tfn)) ne 0 or
    %sysfunc(libref(audit)) ne 0 or %sysfunc(libref(sec)) ne 0 or %sysfunc(libref(apps)) ne 0 or
    %sysfunc(libref(out)) ne 0 %then %do;
  %put ERROR: A required source or output library could not be opened.;
  %abort cancel;
%end;
%mend;
%checklibs;

/* Run the self-contained PDF/HTML parser against the exact prepared input list. */
data _null_;
  if missing(sysget('ACCTREPL_PROJECT_ROOT')) or missing(sysget('ACCTREPL_INPUT_LIST')) then do;
    putlog 'ERROR: Prepared project root or frozen input list is absent from the inherited environment.';
    abort cancel;
  end;
run;
filename smokfil "data/campbell_text_smoke.ok";
data _null_;
  if fexist('smokfil') then do;
    rc=fdelete('smokfil');
    if rc ne 0 or fexist('smokfil') then do;
      putlog 'ERROR: Could not clear a stale parser smoke marker.';
      abort cancel;
    end;
  end;
run;
filename smokfil clear;
filename smjob pipe "python3 -B scripts/campbell_text.py --smoke";
data _null_;
  infile smjob truncover lrecl=32767;
  input line $char32767.;
  putlog line;
run;
filename smjob clear;
%macro checksmoke;
%if %sysfunc(fileexist(data/campbell_text_smoke.ok))=0 %then %do;
  %put ERROR: The parser smoke test did not write its successful completion marker.;
  %abort cancel;
%end;
%mend;
%checksmoke;
filename okfil "data/campbell_text_full.ok";
data _null_;
  if fexist('okfil') then do;
    rc=fdelete('okfil');
    if rc ne 0 or fexist('okfil') then do;
      putlog 'ERROR: Could not clear a stale parser completion marker.';
      abort cancel;
    end;
  end;
run;
filename okfil clear;
filename pyjob pipe "python3 -B scripts/campbell_text.py --full";
data _null_;
  infile pyjob truncover lrecl=32767;
  input line $char32767.;
  putlog line;
run;
filename pyjob clear;
%macro checktext;
%if %sysfunc(fileexist(data/campbell_text_full.ok))=0 %then %do;
  %put ERROR: The Campbell SEC parser did not write its successful completion marker.;
  %abort cancel;
%end;
%mend;
%checktext;

filename txtsrc "data/filing_text_features.tsv";
data text_all;
  infile txtsrc dlm='09'x dsd firstobs=2 truncover lrecl=32767;
  length input_id $48 target_cik $10 accession $18 filed_text $10 period_text $10 form $8 source_kind $12 primary_filename $160 reason $40;
  input input_id :$48. target_cik :$10. accession :$18. filed_text :$10. period_text :$10.
        form :$8. source_kind :$12. primary_filename :$160. header_cik_count target_in_header target_first
        header_accession_match index_match is_html rf_found mda_found item7a_found order_ok all_three_ordered
        rf_options mda_options item7a_options heading_candidates rf_words mda_words all_words rf_kw mda_kw all_kw
        rf_fog mda_fog rest_fog whole_fog reason :$40. rf_kw_overlap_suppressed mda_kw_overlap_suppressed
        all_kw_overlap_suppressed;
  filed_date=input(filed_text,yymmdd10.);
  datadate=input(period_text,yymmdd10.);
  format filed_date datadate yymmdd10.;
  if not missing(filed_date) and not missing(datadate);
run;

proc sql;
  title "Prepared filing and section coverage";
  select count(*) as filing_rows,
         sum(is_html) as html_primaries,
         sum(rf_found) as item1a_found,
         sum(mda_found) as item7_found,
         sum(item7a_found) as item7a_found,
         sum(order_ok) as ordered_item1a_item7,
         sum(all_three_ordered) as ordered_all_three,
         sum(source_kind='standalone') as standalone_primaries,
         sum(source_kind='standalone' and index_match=1) as standalone_index_matches,
         sum(header_cik_count>1) as multi_cik_headers,
         sum(header_cik_count>1 and target_first=0) as target_not_first
    from text_all;
  select reason, count(*) as filings from text_all group by reason order by reason;
quit;
title;

/* Annual domestic industrial consolidated standard-format Compustat records. */
data fund0;
  set comp.funda(keep=gvkey cik datadate fyear indfmt consol popsrc datafmt curcd at csho prcc_f seq dltt dd1 txt ni ib sich au
                 where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and fyear>=2004 and fyear<=2008));
  length cik10 $10;
  if not missing(cik) then cik10=put(input(cik,?? best32.),z10.);
  if curcd='USD' then mve=prcc_f*csho; else mve=.;
  if missing(dltt) then bvd=.; else bvd=dltt+coalesce(dd1,0);
  keep gvkey cik cik10 datadate fyear curcd at csho prcc_f mve seq dltt dd1 bvd txt ni ib sich au;
run;
proc sort data=fund0 out=fund1;
  by gvkey fyear datadate;
run;
data funda;
  set fund1;
  by gvkey fyear;
  if last.fyear;
run;
proc sort data=funda;
  by gvkey fyear;
run;
data funda;
  set funda;
  by gvkey;
  length lag_curcd $3 prev_curcd $3;
  retain prev_fyear prev_mve prev_at prev_curcd;
  if first.gvkey then call missing(prev_fyear,prev_mve,prev_at,prev_curcd);
  lag_mve=.; lag_at=.; lag_fyear=.; lag_curcd='';
  if prev_fyear=fyear-1 then do;
    lag_fyear=prev_fyear;
    lag_curcd=prev_curcd;
    if curcd='USD' and prev_curcd='USD' then do;
      lag_mve=prev_mve;
      lag_at=prev_at;
    end;
  end;
  prev_fyear=fyear; prev_mve=mve; prev_at=at; prev_curcd=curcd;
  format datadate yymmdd10.;
run;
proc sql;
  title "Compustat USD currency and exact annual lag support";
  select fyear, count(*) as firm_years,
         sum(curcd='USD') as current_usd_records,
         sum(not missing(curcd) and curcd ne 'USD') as current_nonusd_records,
         sum(missing(curcd)) as missing_currency_records,
         sum(curcd='USD' and lag_fyear=fyear-1 and lag_curcd='USD') as exact_prior_usd,
         sum(curcd='USD' and lag_fyear=fyear-1 and not missing(lag_curcd) and lag_curcd ne 'USD') as prior_nonusd,
         sum(curcd='USD' and missing(lag_fyear)) as no_exact_prior_year,
         sum(curcd='USD' and lag_fyear=fyear-1 and lag_curcd='USD' and missing(lag_mve)) as prior_usd_missing_mve,
         sum(missing(cik10)) as missing_cik,
         sum(missing(sich)) as missing_sic,
         sum(missing(at)) as missing_assets,
         sum(missing(mve)) as missing_mve,
         sum(missing(bvd)) as missing_book_debt,
         sum(missing(ni)) as missing_ni,
         sum(missing(seq)) as missing_book_equity,
         sum(missing(lag_mve) or missing(lag_at)) as missing_lagged_mve_or_assets
    from funda where fyear between 2005 and 2008 group by fyear order by fyear;
quit;
title;

/* Match parsed 10-K sections by target CIK and period end, using the dated SEC link. */
data text_elig;
  set text_all;
  where form='10-K' and reason='ok' and is_html=1 and order_ok=1 and rf_found=1 and mda_found=1;
run;
data wci;
  set sec.wciklink_gvkey(keep=cik gvkey link_start_date link_end_date);
  length cik10 $10;
  if not missing(cik) then cik10=put(input(cik,?? best32.),z10.);
  keep cik10 gvkey link_start_date link_end_date;
run;
proc sql;
  create table sec_funda_raw as
  select t.input_id, t.target_cik, t.accession, t.filed_date, t.datadate,
         t.rf_found, t.mda_found, t.item7a_found, t.order_ok, t.all_three_ordered,
         t.rf_words, t.mda_words, t.all_words,
         t.rf_kw, t.mda_kw, t.all_kw, t.rf_fog, t.mda_fog, t.rest_fog, t.whole_fog,
         t.rf_kw_overlap_suppressed, t.mda_kw_overlap_suppressed, t.all_kw_overlap_suppressed,
         f.gvkey, f.fyear, f.cik10, f.at, f.csho, f.prcc_f, f.mve, f.seq, f.dltt, f.dd1, f.bvd,
         f.txt, f.ni, f.ib, f.sich, f.au, f.curcd, f.lag_mve, f.lag_at, f.lag_fyear, f.lag_curcd,
         w.link_start_date, w.link_end_date,
         (f.cik10=t.target_cik) as compustat_cik_match
    from text_elig as t
    inner join wci as w
      on t.target_cik=w.cik10
     and (missing(w.link_start_date) or w.link_start_date<=t.filed_date)
     and (missing(w.link_end_date) or w.link_end_date>=t.filed_date)
    inner join funda as f
      on strip(f.gvkey)=strip(w.gvkey) and f.datadate=t.datadate and f.cik10=t.target_cik
    where f.fyear between 2005 and 2008;
quit;
proc sort data=sec_funda_raw out=sec_funda_s;
  by gvkey fyear filed_date input_id;
run;
data sec_funda_cand;
  set sec_funda_s;
  by gvkey fyear;
  if first.fyear;
run;
proc sql;
  title "Selected filing currency and exact prior-year MVE support";
  select fyear, count(*) as selected_firm_years,
         sum(curcd='USD') as current_usd,
         sum(not missing(curcd) and curcd ne 'USD') as current_nonusd,
         sum(missing(curcd)) as missing_currency,
         sum(curcd='USD' and lag_fyear=fyear-1 and lag_curcd='USD') as exact_prior_usd,
         sum(curcd='USD' and lag_fyear=fyear-1 and not missing(lag_curcd) and lag_curcd ne 'USD') as prior_nonusd,
         sum(curcd='USD' and missing(lag_fyear)) as no_exact_prior,
         sum(curcd='USD' and lag_fyear=fyear-1 and lag_curcd='USD' and missing(lag_mve)) as prior_usd_missing_mve
    from sec_funda_cand group by fyear order by fyear;
quit;
title;
data sec_funda;
  set sec_funda_cand;
  if curcd ne 'USD' then delete;
  if rf_words>0 then rfdisc_words=log(rf_words); else rfdisc_words=.;
  if mda_words>0 then mdadisc_words=log(mda_words); else mdadisc_words=.;
  if all_words>0 then alldisc_words=log(all_words); else alldisc_words=.;
  if rf_kw>0 then rfdisc_kw=log(rf_kw); else rfdisc_kw=.;
  if mda_kw>0 then mdadisc_kw=log(mda_kw); else mdadisc_kw=.;
  if all_kw>0 then alldisc_kw=log(all_kw); else alldisc_kw=.;
  if mve>0 then size=log(mve); else size=.;
  if mve>0 then btm=seq/mve; else btm=.;
  if at>0 and not missing(bvd) then lev=bvd/at; else lev=.;
  if not missing(txt) and not missing(ni) and ni+txt ne 0 then etr_ni=txt/(ni+txt); else etr_ni=.;
  if not missing(txt) and not missing(ib) and ib+txt ne 0 then etr_ib=txt/(ib+txt); else etr_ib=.;
  if curcd='USD' and lag_curcd='USD' and lag_fyear=fyear-1 and lag_mve>0 then dni_ni=ni/lag_mve; else dni_ni=.;
  if curcd='USD' and lag_curcd='USD' and lag_fyear=fyear-1 and lag_mve>0 then dni_ib=ib/lag_mve; else dni_ib=.;
  if not missing(au) then do;
    if input(strip(au),?? best32.) in (4,5,6,7) then bign=1;
    else bign=0;
  end;
  else bign=.;
  format filed_date datadate yymmdd10.;
run;
proc sql;
  title "Dated CIK-GVKEY and filing match cardinalities";
  select count(*) as dated_sec_funda_candidates,
         count(distinct cats(gvkey,'-',put(fyear,4.))) as firm_years,
         sum(compustat_cik_match=1) as direct_cik_matches,
         count(distinct input_id) as distinct_filings
    from sec_funda_raw;
  select gvkey, fyear, count(*) as dated_candidates
    from sec_funda_raw group by gvkey,fyear having count(*)>1;
quit;
title;

/* Dated CCM link selection: primary P before C, then LC before LU. */
proc sql;
  create table ccm_cand as
  select a.*, b.lpermno as permno, b.linktype, b.linkprim, b.linkdt, b.linkenddt,
         case when b.linkprim='P' then 1 else 2 end as prim_rank,
         case when b.linktype='LC' then 1 else 2 end as type_rank,
         (case when b.linkprim='P' then 10 else 20 end)+
         (case when b.linktype='LC' then 1 else 2 end) as link_rank
    from sec_funda as a inner join ccm.ccmxpf_linktable as b
      on strip(a.gvkey)=strip(b.gvkey)
     and (missing(b.linkdt) or b.linkdt<=a.filed_date)
     and (missing(b.linkenddt) or b.linkenddt>=a.filed_date)
   where b.linktype in ('LC','LU') and b.linkprim in ('P','C') and b.lpermno>0;
  create table ccm_rank as
  select gvkey, fyear, min(link_rank) as best_rank
    from ccm_cand group by gvkey,fyear;
  create table ccm_best as
  select c.* from ccm_cand as c inner join ccm_rank as r
    on strip(c.gvkey)=strip(r.gvkey) and c.fyear=r.fyear and c.link_rank=r.best_rank;
  create table ccm_nperm as
  select gvkey, fyear, count(distinct permno) as nperm
    from ccm_best group by gvkey,fyear;
  create table ccm_unique as
  select b.* from ccm_best as b inner join ccm_nperm as n
    on strip(b.gvkey)=strip(n.gvkey) and b.fyear=n.fyear and n.nperm=1;
quit;
proc sort data=ccm_unique out=ccm_s;
  by gvkey fyear descending linkdt permno;
run;
data events0;
  set ccm_s;
  by gvkey fyear;
  if first.fyear;
  event_id=_n_;
run;
proc sql;
  title "Dated CRSP-Compustat link candidate counts";
  select count(*) as ccm_candidates,
         count(distinct cats(gvkey,'-',put(fyear,4.))) as candidate_firm_years,
         count(distinct permno) as distinct_permnos
    from ccm_cand;
  select count(*) as selected_unambiguous_firm_years,
         count(distinct permno) as selected_permnos
    from events0;
  select sum(nperm>1) as conflict_best_links,
         max(nperm) as maximum_best_rank_permnos
    from ccm_nperm;
quit;
title;

/* Restrict price reads to the selected securities and the last week before filing. */
proc sql;
  create table px_cand as
  select e.event_id, d.date as price_date, abs(d.prc) as crsp_price
    from events0 as e inner join crsp.dsf as d
      on e.permno=d.permno and d.date between e.filed_date-7 and e.filed_date
   where not missing(d.prc);
quit;
proc sort data=px_cand out=px_s;
  by event_id descending price_date;
run;
data px_one;
  set px_s;
  by event_id;
  if first.event_id;
run;
proc sort data=events0; by event_id; run;
proc sort data=px_one; by event_id; run;
data events1;
  merge events0(in=e) px_one;
  by event_id;
  if e;
  if mve>0 then comp_price=abs(prcc_f); else comp_price=.;
run;

/* Common Fama-French session index is assigned before firm-return availability is checked. */
proc sort data=ff.factors_daily(keep=date mktrf rf) out=ff_ses nodupkey;
  by date;
run;
data ff_ses;
  set ff_ses;
  session+1;
run;
proc sql;
  create table anchor_cand as
  select e.event_id, f.date as anchor_date, f.session as anchor_session
    from events1 as e inner join ff_ses as f
      on f.date between e.filed_date and e.filed_date+10;
quit;
proc sort data=anchor_cand out=anchor_s;
  by event_id anchor_date;
run;
data anchor_one;
  set anchor_s;
  by event_id;
  if first.event_id;
run;
proc sort data=anchor_one; by event_id; run;
data events;
  merge events1(in=e) anchor_one;
  by event_id;
  if e;
  if not missing(anchor_session);
run;
proc sql;
  title "Event anchor and filing-date price coverage";
  select count(*) as events_with_session_anchor,
         sum(missing(crsp_price)) as missing_release_price,
         sum(crsp_price<2) as price_below_two,
         sum(comp_price<2) as compustat_price_below_two,
         sum(anchor_date ne filed_date) as non_session_filing_dates
    from events;
  select count(*) as total_event_keys,
         count(distinct cats(gvkey,'-',put(fyear,4.))) as distinct_firm_years
    from events;
quit;
title;

/* Two 250-session market models, using common FF dates and not extending gaps. */
proc sql;
  create table riskday0 as
  select e.event_id, e.gvkey, e.fyear, e.permno, e.anchor_session,
         f.session-e.anchor_session as rel_session, f.date, f.mktrf, f.rf,
         d.ret, d.vol, d.shrout, d.prc
    from events as e inner join crsp.dsf as d
      on e.permno=d.permno and d.date between '01jan2004'd and '31dec2010'd
    inner join ff_ses as f on d.date=f.date
   where abs(f.session-e.anchor_session) between 2 and 251;
quit;
data riskday;
  set riskday0;
  if rel_session>=-251 and rel_session<=-2 then period=0;
  else if rel_session>=2 and rel_session<=251 then period=1;
  else delete;
  if not missing(ret) and not missing(rf) then rex=ret-rf; else rex=.;
  if not missing(vol) and shrout>0 then turn=vol/(10*shrout); else turn=.;
run;
proc sort data=riskday;
  by event_id period date;
run;
proc sql;
  title "Common-session coverage before checking firm daily returns";
  select period, count(*) as firm_sessions,
         count(distinct cats(event_id,'-',put(date,yymmddn8.))) as distinct_firm_sessions,
         sum(not missing(ret)) as nonmissing_raw_returns,
         sum(not missing(rex)) as nonmissing_excess_returns,
         sum(not missing(turn)) as nonmissing_turnover
    from riskday group by period order by period;
quit;
title;
proc sql;
  create table riskday_fit as
  select d.* from riskday as d inner join
       (select event_id, period, count(ret) as nret
          from riskday where not missing(ret)
          group by event_id,period having count(ret)=250) as n
    on d.event_id=n.event_id and d.period=n.period;
quit;
proc sort data=riskday_fit; by event_id period date; run;
proc reg data=riskday_fit outest=estraw noprint;
  by event_id period;
  model ret=mktrf;
  output out=fitraw residual=resid_raw;
run;
quit;
proc reg data=riskday_fit outest=estexc noprint;
  by event_id period;
  model rex=mktrf;
  output out=fitexc residual=resid_exc;
run;
quit;
proc means data=fitraw noprint;
  by event_id period;
  var ret resid_raw turn;
  output out=statraw n(ret)=nret n(resid_raw)=nresid n(turn)=nturn
         std(resid_raw)=stderet skewness(ret)=skew mean(turn)=turn;
run;
proc means data=fitexc noprint;
  by event_id period;
  var rex resid_exc;
  output out=statexc n(rex)=nrex n(resid_exc)=nresid_exc
         std(resid_exc)=stderet_exc;
run;
data betaraw;
  set estraw;
  where _type_='PARMS';
  beta=mktrf;
  keep event_id period beta;
run;
data betaexc;
  set estexc;
  where _type_='PARMS';
  beta_exc=mktrf;
  keep event_id period beta_exc;
run;
proc sort data=betaraw; by event_id period; run;
proc sort data=betaexc; by event_id period; run;
data risklong;
  merge statraw betaraw statexc betaexc;
  by event_id period;
run;
data riskpre;
  set risklong;
  where period=0;
  rename beta=beta_pre stderet=stderet_pre skew=skew_pre turn=turn_pre
         beta_exc=beta_exc_pre stderet_exc=stderet_exc_pre nret=nret_pre nrex=nrex_pre
         nresid=nresid_pre nresid_exc=nresidex_pre;
  keep event_id beta stderet skew turn beta_exc stderet_exc nret nrex nturn nresid nresid_exc;
run;
data riskpost;
  set risklong;
  where period=1;
  rename beta=beta_post stderet=stderet_post beta_exc=beta_exc_post
         stderet_exc=stderet_exc_post nret=nret_post nrex=nrex_post
         nresid=nresid_post nresid_exc=nresidex_post;
  keep event_id beta stderet beta_exc stderet_exc nret nrex nresid nresid_exc;
run;
proc sort data=riskpre; by event_id; run;
proc sort data=riskpost; by event_id; run;
data riskwide;
  merge riskpre riskpost;
  by event_id;
  full_raw=(nret_pre=250 and nret_post=250 and nresid_pre=250 and nresid_post=250);
  full_exc=(nrex_pre=250 and nrex_post=250 and nresidex_pre=250 and nresidex_post=250);
run;
proc sql;
  title "Daily market-model support";
  select count(*) as risk_events,
         sum(full_raw) as raw_250_windows,
         sum(full_exc) as exc_250_windows,
         sum(missing(beta_pre) or missing(stderet_pre)) as missing_pre_risk,
         sum(missing(beta_post) or missing(stderet_post)) as missing_post_risk
    from riskwide;
quit;
title;

/* Twelve consecutive monthly CRSP returns, fiscal month -8 through +3. */
proc sort data=crsp.msf(keep=permno date ret where=(date between '01jan2004'd and '31dec2009'd))
          out=msf0 nodupkey dupout=msf_dups;
  by permno date;
run;
proc sql;
  select count(*) as duplicate_permno_month_rows from msf_dups;
  create table mret0 as
  select e.event_id, intck('month',intnx('month',e.datadate,0,'beginning'),intnx('month',m.date,0,'beginning')) as rel_month,
         m.ret
    from events as e inner join msf0 as m
      on e.permno=m.permno
   where calculated rel_month between -8 and 3;
quit;
proc sort data=mret0 out=mret_s;
  by event_id rel_month;
run;
data ret12;
  set mret_s;
  by event_id;
  retain prod n_month n_miss;
  if first.event_id then do; prod=1; n_month=0; n_miss=0; end;
  n_month+1;
  if missing(ret) then n_miss+1;
  else prod=prod*(1+ret);
  if last.event_id then do;
    ret_12=.;
    if n_month=12 and n_miss=0 then ret_12=prod-1;
    output;
  end;
  keep event_id ret_12 n_month n_miss;
run;
proc sql;
  title "Monthly return continuity";
  select count(*) as event_keys_with_month_rows,
         sum(n_month=12 and n_miss=0) as events_with_12_valid_months,
         sum(n_month<12) as events_with_missing_month_keys
    from ret12;
quit;
title;

/* Annual I/B/E/S EPS following count linked to the selected security. */
data ibsrc;
  set ibes.statsum_epsus(keep=ticker fpi fiscalp measure estflag numest statpers fpedats curcode
    where=(statpers between '01jan2004'd and '31dec2009'd and fpi='1' and fiscalp='ANN'
           and measure='EPS' and estflag='P' and curcode='USD'));
run;
proc sql;
  create table ibc as
  select e.event_id, e.datadate, i.statpers, i.fpedats, i.ticker, i.numest,
         abs(intck('month',intnx('month',e.datadate,0,'beginning'),intnx('month',i.fpedats,0,'beginning'))) as period_gap
    from events as e inner join apps.ibcrsphist as l
      on e.permno=l.permno
    inner join ibsrc as i
      on l.ticker=i.ticker and i.statpers<=e.datadate
     and (missing(l.sdate) or l.sdate<=i.statpers)
     and (missing(l.edate) or l.edate>=i.statpers)
   where calculated period_gap<=1;
quit;
proc sort data=ibc out=ibc_s;
  by event_id period_gap descending statpers ticker;
run;
data ib_one;
  set ibc_s;
  by event_id;
  if first.event_id;
  if numest>=0 then numest_log=log(1+numest); else numest_log=.;
  keep event_id numest numest_log statpers fpedats period_gap;
run;
proc sql;
  title "I/B/E/S analyst following support";
  select count(distinct event_id) as events_with_ibes_link,
         sum(missing(numest)) as missing_primary_analyst_count,
         mean(numest) as raw_mean,
         mean(numest_log) as log_one_plus_mean
    from ib_one;
quit;
title;

/* TFN first FDATE for each manager and RDATE; retain all positions in that file. */
proc sort data=tfn.s34(keep=mgrno rdate fdate cusip shares stkcd shrout1 shrout2
    where=(rdate between '01jan2004'd and '31dec2008'd and not missing(mgrno) and not missing(fdate))) out=hold0;
  by mgrno rdate fdate;
run;
data hold_first;
  set hold0(keep=mgrno rdate fdate);
  by mgrno rdate fdate;
  if first.rdate;
run;
proc sort data=hold_first nodupkey;
  by mgrno rdate;
run;
proc sql;
  create table hold1 as
  select h.mgrno, h.rdate, h.fdate, h.cusip, h.shares, h.stkcd, h.shrout1, h.shrout2
    from hold0 as h inner join hold_first as f
      on h.mgrno=f.mgrno and h.rdate=f.rdate and h.fdate=f.fdate
   where not missing(h.cusip) and h.shares>0;
  create table report_dates as
  select distinct rdate from hold1;
  create table event_rdate as
  select e.event_id, max(r.rdate) as hold_rdate format=yymmdd10.
    from events as e left join report_dates as r on r.rdate<=e.datadate
   group by e.event_id;
quit;
proc sql;
  title "TFN first-file-date and shares outstanding unit check";
  select count(*) as usable_first_file_positions,
         sum(not missing(shrout1)) as nonmissing_shrout1,
         sum(not missing(shrout2)) as nonmissing_shrout2,
         sum(not missing(shrout1) and not missing(shrout2)) as both_share_fields,
         sum(not missing(shrout1) and not missing(shrout2) and shrout1>0 and shrout2>0 and
             abs(shrout1*1000-shrout2)<=1000) as within_unit_tolerance,
         min(fdate-rdate) as minimum_first_file_lag_days,
         mean(fdate-rdate) as mean_first_file_lag_days,
         max(fdate-rdate) as maximum_first_file_lag_days
    from hold1;
quit;
title;

/* Map every dated common-share CCM issue to unique CRSP historical NCUSIP at TFN RDATE. */
proc sql;
  create table ownlink as
  select e.event_id, e.gvkey, e.fyear, e.datadate, r.hold_rdate, l.lpermno as permno, c.ncusip
    from events as e inner join event_rdate as r on e.event_id=r.event_id
    inner join ccm.ccmxpf_linktable as l
      on strip(e.gvkey)=strip(l.gvkey)
     and (missing(l.linkdt) or l.linkdt<=r.hold_rdate)
     and (missing(l.linkenddt) or l.linkenddt>=r.hold_rdate)
    inner join apps.ibcrsphist as c
      on c.permno=l.lpermno
     and (missing(c.sdate) or c.sdate<=r.hold_rdate)
     and (missing(c.edate) or c.edate>=r.hold_rdate)
   where l.linktype in ('LC','LU') and l.linkprim in ('P','C') and not missing(c.ncusip);
  create table owncus as
  select distinct event_id, permno, hold_rdate, upcase(strip(ncusip)) as own_cusip length=8
    from ownlink;
  create table owncnt as
  select event_id, permno, count(distinct own_cusip) as ncusip_count
    from owncus group by event_id,permno;
  create table ownperm as
  select event_id, own_cusip, count(distinct permno) as npermno
    from owncus group by event_id,own_cusip;
  create table ownuniq as
  select c.* from owncus as c inner join owncnt as n
    on c.event_id=n.event_id and c.permno=n.permno and n.ncusip_count=1
    inner join ownperm as p
      on c.event_id=p.event_id and c.own_cusip=p.own_cusip and p.npermno=1;
  create table ownhead0 as
  select c.event_id, c.permno, c.hold_rdate, c.own_cusip,
         m.date as header_date,
         case when lengthn(strip(m.cusip))>=8
              then upcase(substrn(strip(m.cusip),1,8)) else '' end as header_cusip length=8
    from owncus as c left join crsp.msf as m
      on c.permno=m.permno and m.date<=c.hold_rdate and m.date>=c.hold_rdate-31;
  create table ownhead1 as
  select h.event_id, h.permno, h.hold_rdate, h.own_cusip,
         max(h.header_date) as header_date format=yymmdd10.
    from ownhead0 as h
   group by h.event_id, h.permno, h.hold_rdate, h.own_cusip;
  create table ownhead as
  select a.event_id, a.permno, a.hold_rdate, a.own_cusip, a.header_date,
         max(b.header_cusip) as header_cusip length=8
    from ownhead1 as a left join ownhead0 as b
      on a.event_id=b.event_id and a.permno=b.permno and a.hold_rdate=b.hold_rdate
     and a.own_cusip=b.own_cusip and a.header_date=b.header_date
   group by a.event_id,a.permno,a.hold_rdate,a.own_cusip,a.header_date;
  create table ownhit as
  select e.event_id, h.shares, h.mgrno, h.fdate, h.rdate
    from event_rdate as e inner join ownuniq as s
      on e.event_id=s.event_id and e.hold_rdate=s.hold_rdate
    inner join hold1 as h
      on h.rdate=e.hold_rdate and lengthn(strip(h.cusip))>=8
     and upcase(substrn(strip(h.cusip),1,8))=s.own_cusip;
  create table own_sum as
  select event_id, sum(shares) as inst_shares, count(*) as linked_positions,
         count(distinct mgrno) as linked_managers,
         min(fdate-rdate) as minimum_linked_fdate_lag,
         mean(fdate-rdate) as mean_linked_fdate_lag,
         max(fdate-rdate) as maximum_linked_fdate_lag
    from ownhit group by event_id;
quit;
proc sql;
  title "Institutional ownership source units and match coverage";
  select count(*) as matched_firm_years,
         mean(inst_shares) as mean_institutional_shares,
         mean(linked_managers) as mean_linked_managers,
         max(linked_managers) as maximum_linked_managers,
         mean(minimum_linked_fdate_lag) as mean_min_fdate_lag,
         mean(mean_linked_fdate_lag) as mean_fdate_lag,
         mean(maximum_linked_fdate_lag) as mean_max_fdate_lag
    from own_sum;
  select sum(ncusip_count>1) as ambig_permno_dates,
         max(ncusip_count) as maximum_ncusip_candidates
    from owncnt;
  select sum(npermno>1) as ambiguous_cusip_firm_dates,
         max(npermno) as maximum_permnos_per_cusip
    from ownperm;
  select count(*) as dated_historical_ids,
         sum(not missing(header_cusip)) as rows_with_header,
         sum(not missing(header_cusip) and header_cusip=own_cusip) as header_agreements
    from ownhead;
quit;
title;

/* Dated audit-family evidence is retained as a cross-check, not a replacement for AU. */
data aa_names;
  set audit.feed01_auditors(keep=auditor_key auditor_name);
  length aa_name $100;
  aa_name=upcase(strip(auditor_name));
  aa_bign=(index(aa_name,'DELOITTE')>0 or index(aa_name,'ERNST')>0 or index(aa_name,'KPMG')>0 or
           index(aa_name,'PRICEWATERHOUSE')>0 or index(aa_name,'PWC')>0);
  keep auditor_key auditor_name aa_bign;
run;
proc sql;
  create table aa08_cand as
  select e.event_id, e.gvkey, e.fyear, e.target_cik, e.filed_date,
         d.auditor_fkey, d.deduced_begin_date, d.deduced_end_date, n.auditor_name, n.aa_bign
    from events as e inner join audit.feed08_auditor_during as d
      on strip(d.company_fkey)=e.target_cik
     and (missing(d.deduced_begin_date) or d.deduced_begin_date<=e.filed_date)
     and (missing(d.deduced_end_date) or d.deduced_end_date>=e.filed_date)
    inner join aa_names as n on d.auditor_fkey=n.auditor_key;
  create table aa08_n as
  select event_id, count(distinct auditor_fkey) as naud
    from aa08_cand group by event_id;
  create table aa08_one as
  select c.event_id, c.aa_bign as aa_bign_during, c.auditor_name as aa_name_during
    from aa08_cand as c inner join aa08_n as n on c.event_id=n.event_id and n.naud=1;
  create table aa03_cand as
  select e.event_id, e.gvkey, e.fyear, e.target_cik,
         d.fiscal_year, d.fiscal_year_ended, d.auditor_name, d.audit_fees
    from events as e inner join audit.feed03_audit_fees as d
      on strip(d.company_fkey)=e.target_cik and d.fiscal_year=e.fyear
     and abs(d.fiscal_year_ended-e.datadate)<=45;
  create table aa03_n as
  select event_id, count(distinct auditor_name) as naud
    from aa03_cand group by event_id;
  create table aa03_one as
  select c.event_id, c.auditor_name as aa_name_fee, c.audit_fees as aa_fee
    from aa03_cand as c inner join aa03_n as n on c.event_id=n.event_id and n.naud=1;
quit;
proc sort data=aa08_one nodupkey; by event_id; run;
proc sort data=aa03_one nodupkey; by event_id; run;
proc sql;
  title "Independent dated auditor identity cross-check";
  select count(*) as during_candidate_events,
         sum(naud>1) as ambiguous_during_events
    from aa08_n;
  select count(*) as audit_fee_candidate_events,
         sum(naud>1) as ambiguous_fee_events
    from aa03_n;
  select count(*) as unambiguous_during_events,
         sum(aa_bign_during=1) as during_big4
    from aa08_one;
quit;
title;

/* Fama-French 48 SIC mapping from the assigned input. */
filename ffmap "data/ff48_sic_map.tsv";
data sicmap;
  infile ffmap dlm='09'x dsd firstobs=2 truncover lrecl=32767;
  length industry $100;
  input sic_lo sic_hi ff48 industry :$100.;
run;
proc sql;
  title "Assigned FF48 map check";
  select count(*) as sic_ranges, count(distinct ff48) as industries,
         min(sic_lo) as lowest_sic, max(sic_hi) as highest_sic
    from sicmap;
quit;
title;
proc sql;
  create table ff48_by_event as
  select e.event_id, case when count(m.ff48)=1 then max(m.ff48) else . end as ff48,
         count(m.ff48) as ff_matches
    from events as e left join sicmap as m on e.sich between m.sic_lo and m.sic_hi
   group by e.event_id;
quit;

/* Assemble annual controls and keep unmatched source links distinct from zero values. */
proc sort data=events; by event_id; run;
proc sort data=riskwide; by event_id; run;
proc sort data=ret12; by event_id; run;
proc sort data=ib_one; by event_id; run;
proc sort data=own_sum; by event_id; run;
proc sort data=aa08_one; by event_id; run;
proc sort data=aa03_one; by event_id; run;
proc sort data=ff48_by_event; by event_id; run;
data panel0;
  merge events(in=e) riskwide ret12 ib_one own_sum aa08_one aa03_one ff48_by_event;
  by event_id;
  if e;
  gvkey_num=input(strip(gvkey),?? best32.);
  if not missing(inst_shares) and csho>0 then inst_own=inst_shares/(csho*1000000); else inst_own=.;
  if not missing(crsp_price) then crsp_price=abs(crsp_price);
  if not missing(comp_price) then comp_price=abs(comp_price);
  if not missing(ret_12) then ret_ok=1; else ret_ok=0;
  rawrisk_ok=(full_raw=1);
  excess_ok=(full_exc=1);
  keyword_ok=(rf_kw>=10);
  price_ok=(crsp_price>=2);
  compprice_ok=(comp_price>=2);
  text_ok=(rf_found=1 and mda_found=1 and order_ok=1);
  complete_ni=(text_ok and keyword_ok and cmiss(rfdisc_kw,mdadisc_kw,alldisc_kw,
    rfdisc_words,mdadisc_words,alldisc_words,beta_post,stderet_post,beta_pre,stderet_pre,
    skew_pre,turn_pre,ret_12,size,btm,lev,bign,etr_ni,dni_ni,numest_log,inst_own,
    rf_fog,mda_fog,rest_fog,whole_fog,ff48)=0);
  complete_ib=(complete_ni and cmiss(etr_ib,dni_ib)=0);
  complete_altprice=(text_ok and keyword_ok and cmiss(rfdisc_kw,mdadisc_kw,alldisc_kw,
    rfdisc_words,mdadisc_words,alldisc_words,beta_post,stderet_post,beta_pre,stderet_pre,
    skew_pre,turn_pre,ret_12,size,btm,lev,bign,etr_ni,dni_ni,numest_log,inst_own,
    rf_fog,mda_fog,rest_fog,whole_fog,ff48,comp_price)=0 and full_raw=1);
  stage_text=text_ok;
  stage_ret=(stage_text and ret_ok);
  stage_risk=(stage_ret and rawrisk_ok);
  stage_kw=(stage_risk and keyword_ok);
  stage_price=(stage_kw and price_ok);
  stage_complete=(stage_price and complete_ni);
run;
proc sql;
  title "Compustat AU code frequencies and dated auditor-name agreement";
  select au, count(*) as linked_firm_years, sum(bign=1) as coded_big4
    from panel0 group by au order by au;
  select count(*) as unique_dated_auditor_links,
         sum(bign=aa_bign_during) as agreeing_big4_codes,
         sum(bign ne aa_bign_during) as disagreeing_big4_codes
    from panel0 where not missing(bign) and not missing(aa_bign_during);
quit;
title;
proc sql;
  title "Sequential original-period eligibility checks";
  select count(*) as linked_events,
         sum(stage_text) as ordered_html_sections,
         sum(stage_ret) as twelve_month_returns,
         sum(stage_risk) as full_raw_risk_windows,
         sum(stage_kw) as risk_keywords_at_least_ten,
         sum(stage_price) as release_price_at_least_two,
         sum(stage_complete) as complete_case_before_tails,
         sum(stage_price and complete_ib) as common_ni_ib_support,
         sum(complete_altprice and compprice_ok) as compustat_price_support
    from panel0;
quit;
title;

/* Pooled simultaneous 1st/99th percentile deletion; equality at a cutoff is retained. */
data base;
  set panel0;
  if complete_ni and price_ok and rawrisk_ok and ret_ok;
run;
proc means data=base noprint;
  var beta_post stderet_post rfdisc_kw mdadisc_kw alldisc_kw rfdisc_words mdadisc_words alldisc_words
      size btm ret_12 lev stderet_pre beta_pre skew_pre turn_pre etr_ni dni_ni numest_log inst_own rf_fog mda_fog rest_fog;
  output out=tailcut
    p1=bp_lo sdpst_lo rfk_lo mdak_lo allk_lo rfw_lo mdaw_lo allw_lo size_lo btm_lo ret_lo lev_lo
        sdpre_lo betapre_lo skew_lo turn_lo etr_lo dni_lo num_lo own_lo rffog_lo mdafog_lo restfog_lo
    p99=bp_hi sdpst_hi rfk_hi mdak_hi allk_hi rfw_hi mdaw_hi allw_hi size_hi btm_hi ret_hi lev_hi
         sdpre_hi betapre_hi skew_hi turn_hi etr_hi dni_hi num_hi own_hi rffog_hi mdafog_hi restfog_hi;
run;
data panel1;
  if _n_=1 then set tailcut;
  set panel0;
  array vv[23] beta_post stderet_post rfdisc_kw mdadisc_kw alldisc_kw rfdisc_words mdadisc_words alldisc_words
                size btm ret_12 lev stderet_pre beta_pre skew_pre turn_pre etr_ni dni_ni numest_log inst_own rf_fog mda_fog rest_fog;
  array ll[23] bp_lo sdpst_lo rfk_lo mdak_lo allk_lo rfw_lo mdaw_lo allw_lo size_lo btm_lo ret_lo lev_lo
                sdpre_lo betapre_lo skew_lo turn_lo etr_lo dni_lo num_lo own_lo rffog_lo mdafog_lo restfog_lo;
  array hh[23] bp_hi sdpst_hi rfk_hi mdak_hi allk_hi rfw_hi mdaw_hi allw_hi size_hi btm_hi ret_hi lev_hi
                sdpre_hi betapre_hi skew_hi turn_hi etr_hi dni_hi num_hi own_hi rffog_hi mdafog_hi restfog_hi;
  tail_drop=0;
  if complete_ni and rawrisk_ok and ret_ok then do j=1 to 23;
    if vv[j]<ll[j] or vv[j]>hh[j] then tail_drop=1;
  end;
  else tail_drop=1;
  sample_main=(tail_drop=0 and price_ok);
  sample_ib=(sample_main and complete_ib);
  sample_excess=(sample_main and excess_ok);
  sample_price_common=(sample_main and compprice_ok);
  sample_price_comp=(complete_altprice and compprice_ok and tail_drop=0);
  turn10=turn_pre*10;
  drop j;
run;
proc sql;
  title "Pooled tail cutoffs and simultaneous deletion";
  select count(*) as pre_tail_complete,
         sum(sample_main) as final_main_sample,
         sum(tail_drop=1 and complete_ni and price_ok and rawrisk_ok and ret_ok) as observations_deleted_at_tails,
         sum(sample_ib) as ni_ib_common_sample,
         sum(sample_excess) as excess_return_common_sample,
         sum(sample_price_common) as price_screen_common_sample,
         sum(sample_price_comp) as comp_price_n
    from panel1;
  select mean(beta_post) as mean_beta_post, mean(stderet_post) as mean_vol_post,
         mean(turn_pre) as mean_turn_percent, median(turn_pre) as median_turn_percent,
         mean(dni_ni) as mean_dni, std(dni_ni) as sd_dni, median(dni_ni) as median_dni
    from panel1 where sample_main=1;
quit;
title;

proc sql;
  title "Panel attrition and key event definitions";
  select count(*) as matched_firm_years,
         sum(text_ok) as ordered_text,
         sum(ret_ok) as complete_twelve_month_ret,
         sum(rawrisk_ok) as full_daily_windows,
         sum(keyword_ok) as risk_keyword_screen,
         sum(price_ok) as crsp_price_screen,
         sum(complete_ni) as ni_complete_cases,
         sum(complete_ib) as ib_common_support
    from panel0;
  select fyear, count(*) as panel_rows,
         sum(sample_main) as main_rows,
         sum(sample_ib) as ib_variant_rows,
         sum(sample_excess) as excess_variant_rows,
         sum(sample_price_common) as price_common_rows,
         sum(sample_price_comp) as comp_price_rows
    from panel1 group by fyear order by fyear;
quit;
title;

/* Final private handoff retains flags for common-sample variants. */
data out.risk_factor_10k;
  set panel1;
  label
    beta_post='Post-disclosure market beta'
    stderet_post='Post-disclosure residual return SD'
    beta_pre='Pre-disclosure market beta'
    stderet_pre='Pre-disclosure residual return SD'
    rfdisc_kw='Log Item 1A risk keywords'
    mdadisc_kw='Log Item 7 risk keywords'
    alldisc_kw='Log full filing risk keywords'
    rfdisc_words='Log Item 1A words'
    mdadisc_words='Log Item 7 words'
    alldisc_words='Log full filing words'
    size='Log market value of equity'
    btm='Book-to-market'
    ret_12='Twelve-month stock return'
    lev='Book debt-to-assets'
    skew_pre='Pre-disclosure daily return skewness'
    turn_pre='Pre-disclosure daily turnover percent'
    bign='Big Four auditor'
    etr_ni='Tax expense over NI plus tax expense'
    dni_ni='NI over lagged market equity'
    etr_ib='Tax expense over IB plus tax expense variant'
    dni_ib='IB over lagged market equity variant'
    numest_log='Log one plus analyst count'
    inst_own='Institutional shares over Compustat shares'
    rf_fog='Item 1A Fog index'
    mda_fog='Item 7 Fog index'
    rest_fog='Remainder-of-filing Fog index'
    whole_fog='Whole-filing Fog index'
    turn10='Daily turnover in tenths of a percent';
run;
proc sql;
  title "Final table-5 sample check";
  select count(*) as data_rows,
         count(distinct cats(gvkey,'-',put(fyear,4.))) as distinct_keys,
         sum(sample_main) as baseline_n,
         sum(sample_ib) as ni_ib_common_n,
         sum(sample_excess) as excess_return_n,
         sum(sample_price_common) as price_common_n,
         sum(sample_price_comp) as compustat_price_n
    from out.risk_factor_10k;
quit;
title;
