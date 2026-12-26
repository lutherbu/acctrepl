options errorabend nodate nonumber mprint mlogic;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname audit "%sysget(ACCTREPL_SAS_ROOT)/audit/corp_legal" access=readonly;
libname sdc "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ni" access=readonly;
libname out "data";

/* The first pipe is a bounded smoke on actual assigned SEC inputs. */
filename secsmk pipe "python -B scripts/ipo_sec_extract.py --preparation preparation.json --smoke --out data/sec_smoke.csv 2>&1" encoding='utf-8';
data _null_;
  infile secsmk lrecl=32767 end=eof;
  input;
  retain ok 0;
  if index(_infile_, 'IPO SEC smoke:') then ok=1;
  if index(_infile_, 'IPO reference smoke:') then ok=ok+1;
  if eof and ok ne 2 then do;
    putlog 'ERROR: bounded SEC/reference pipe did not complete';
    abort abend;
  end;
run;
filename secsmk clear;

/* Full extraction is restricted to the frozen preparation and runner manifest. */
filename secfull pipe "python -B scripts/ipo_sec_extract.py --preparation preparation.json --out data/sec_docs.csv 2>&1" encoding='utf-8';
data _null_;
  infile secfull lrecl=32767 end=eof;
  input;
  retain ok 0;
  if index(_infile_, 'IPO SEC extract:') then ok=1;
  if index(_infile_, 'IPO reference extract:') then ok=ok+1;
  if eof and ok ne 2 then do;
    putlog 'ERROR: full SEC/reference pipe did not complete';
    abort abend;
  end;
run;
filename secfull clear;

proc import datafile="data/sec_docs.csv" out=work.sec dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;
proc import datafile="data/ipo_age_vc.csv" out=work.agevc dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;
proc import datafile="data/sic49.csv" out=work.sic49 dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;

data work.sec1;
  set work.sec;
  length cik_key $10 series $24 form0 $12 name_key $100 body_cusip6 $6 cusip8 $8 body_cusip_norm $9;
  cik_key=put(input(substrn(strip(cik),2),best.),z10.);
  series=strip(file_no);
  if missing(series) then series='NOFILE';
  form0=upcase(strip(form));
  filed_dt=filed;
  accepted_filedate_ok=(not missing(accepted) and not missing(filed_dt) and
    substrn(strip(accepted),1,8)=put(filed_dt,yymmddn8.));
  range_mid=mean(range_low,range_high);
  final_doc=(prxmatch('/^424B[1-5](\/A)?$/i',strip(form0))>0);
  reg_doc=(form0 in ('S-1','S-1/A','S-2','S-2/A','S-3','S-3/A','S-11','S-11/A','SB-2','SB-2/A','F-1','F-1/A'));
  original_reg=(form0 in ('S-1','S-2','S-3','S-11','SB-2','F-1'));
  name_key=compress(upcase(issuer_name),,'kad');
  body_cusip_norm=compress(upcase(body_cusip),,'kad');
  if lengthn(body_cusip_norm)>=6 then body_cusip6=substrn(body_cusip_norm,1,6); else body_cusip6='';
  if lengthn(body_cusip_norm)>=8 then cusip8=substrn(body_cusip_norm,1,8); else cusip8='';
  if filed_dt ne . and (range_low>0 and range_high>range_low) then has_range=1; else has_range=0;
  if final_doc and offer_price>0 and not missing(filed_dt) then has_offer=1; else has_offer=0;
run;

proc sql;
  create table work.range_dates as
  select cik_key, series, min(filed_dt) as range_dt format=yymmdd10.
  from work.sec1 where reg_doc=1 and has_range=1
  group by cik_key,series;
  create table work.range_first0 as
  select a.*,b.range_dt format=yymmdd10. from work.sec1 as a inner join work.range_dates as b
    on a.cik_key=b.cik_key and a.series=b.series and a.filed_dt=b.range_dt
  where a.reg_doc=1 and a.has_range=1;
  create table work.range_terms as
  select cik_key,series,range_dt,
    count(distinct cats(put(range_low,16.6),'|',put(range_high,16.6))) as nterms,
    count(distinct cats(put(offer_shares_cue,20.4),'|',put(secondary_shares_cue,20.4),'|',put(post_shares_cue,20.4))) as nshareterms,
    max(range_n) as max_range_cues,
    count(*) as nrows,
    sum(accepted_filedate_ok) as nclock,
    count(distinct case when accepted_filedate_ok then accepted else '' end) as nclock_unique
  from work.range_first0 group by cik_key,series,range_dt;
  create table work.final_dates as
  select cik_key,series,max(filed_dt) as final_dt format=yymmdd10.
  from work.sec1 where final_doc=1 and has_offer=1 group by cik_key,series;
  create table work.final_last0 as
  select a.*,b.final_dt format=yymmdd10. from work.sec1 as a inner join work.final_dates as b
    on a.cik_key=b.cik_key and a.series=b.series and a.filed_dt=b.final_dt
  where a.final_doc=1 and a.has_offer=1;
  create table work.final_terms as
  select cik_key,series,final_dt,count(distinct put(offer_price,16.6)) as nprices,
         count(distinct cats(put(offer_price,16.6),'|',compress(upcase(body_cusip),,'kad'),'|',
           put(units_cue,1.),'|',put(share_cue,1.),'|',put(ads_cue,1.),'|',
           put(firm_commitment_cue,1.),'|',put(auction_cue,1.),'|',compress(upcase(underwriter),,'kad'))) as n_final_terms,
         count(*) as nrows,sum(accepted_filedate_ok) as nclock,
         count(distinct case when accepted_filedate_ok then accepted else '' end) as nclock_unique
  from work.final_last0 group by cik_key,series,final_dt;
  create table work.orig_reg as
  select cik_key,series,min(filed_dt) as reg_dt format=yymmdd10.
  from work.sec1 where original_reg=1 and not missing(filed_dt) group by cik_key,series;

  create table work.series_flags as
  select cik_key,series,max(firm_commitment_cue) as firm_cue,
         max(auction_cue) as auction_cue,max(units_cue) as reg_units,
         max(file_no_conflict) as file_conflict,max(firm_conflict) as firm_conflict,
         max(accepted_filedate_ok) as has_clock,
         count(*) as n_docs,
         count(distinct case when original_reg=1 then input_id else '' end) as n_orig,
         count(distinct case when final_doc=1 then input_id else '' end) as n_final
  from work.sec1 group by cik_key,series;
quit;

proc sort data=work.range_first0; by cik_key series descending accepted_filedate_ok accepted input_id; run;
data work.range_pick;
  set work.range_first0;
  by cik_key series;
  if first.series;
run;
proc sql;
  create table work.range_first as
  select a.cik_key,a.series,a.range_dt,b.range_low,b.range_high,a.nterms,a.nshareterms,
         a.nrows as range_nrows,a.nclock as range_nclock,a.nclock_unique as range_nclock_unique,
         a.max_range_cues,
         b.offer_shares_cue,b.secondary_shares_cue,b.post_shares_cue,
         b.no_secondary_cue,b.offer_shares_overallot,b.offer_shares_scale,
         b.secondary_shares_scale,b.post_shares_scale,b.share_cue as range_share,
         b.ads_cue as range_ads,b.share_ambig as range_share_ambig,b.accepted,
         b.input_id as range_input_id length=24
  from work.range_terms as a left join work.range_pick as b
    on a.cik_key=b.cik_key and a.series=b.series;
quit;

proc sort data=work.final_last0; by cik_key series descending accepted_filedate_ok descending accepted input_id; run;
data work.final_pick;
  set work.final_last0;
  by cik_key series;
  if first.series;
run;
proc sql;
  create table work.final_last as
  select a.cik_key,a.series,a.final_dt,b.offer_price,a.nprices,a.n_final_terms,
    a.nrows as final_nrows,a.nclock as final_nclock,a.nclock_unique as final_nclock_unique,
    b.body_cusip,b.body_cusip6,b.cusip8,b.issuer_name,b.name_key,b.units_cue as final_units,
    b.share_cue as final_share,b.ads_cue as final_ads,b.share_ambig as final_share_ambig,
    b.underwriter,b.underwriter_matches,b.underwriter_ambig,b.underwriter_source,
    b.rank0104,b.rank0507,b.rank0809,b.rank1011,b.rank1217,
    b.input_id as final_input_id length=24
  from work.final_terms as a left join work.final_pick as b
    on a.cik_key=b.cik_key and a.series=b.series;
quit;

proc sort data=work.range_first; by cik_key series; run;
proc sort data=work.final_last; by cik_key series; run;
proc sort data=work.orig_reg; by cik_key series; run;
proc sort data=work.series_flags; by cik_key series; run;
data work.series0;
  merge work.range_first(in=r) work.final_last(in=f) work.orig_reg work.series_flags;
  by cik_key series;
  if r and f;
  range_ambig=(max_range_cues>1 or ((nterms>1 or nshareterms>1) and not (range_nclock=range_nrows and range_nclock_unique=range_nclock)));
  final_ambig=((nprices>1 or n_final_terms>1) and not (final_nclock=final_nrows and final_nclock_unique=final_nclock));
  if missing(reg_dt) then reg_dt=range_dt;
  range_mid=mean(range_low,range_high);
  price_revision=100*(offer_price-range_mid)/range_mid;
run;

/* AA.COMPANY_FKEY gives the CIK for the dated AA/SDC event crosswalk. */
data work.aa_all;
  set audit.feed19_ipo(keep=ipo_info_key company_fkey ipo_date ipo_date_raw ipo_name ipo_tick
    ipo_price ipo_type eventdate_aud_fkey eventdate_aud_name auditor_fkey_at_ipo aud_name_ipo_date);
  if ipo_date<'01JAN1999'd or ipo_date>'31DEC2013'd then delete;
  length cik_key $10 aa_tick $10 aa_namekey $100 aa_type $40;
  if missing(compress(company_fkey,,'kd')) then delete;
  cik_key=put(input(compress(company_fkey,,'kd'),best.),z10.);
  aa_tick=compress(upcase(ipo_tick),,'kad');
  aa_namekey=compress(upcase(ipo_name),,'kad');
  aa_type=upcase(strip(ipo_type));
run;
data work.aa0;
  set work.aa_all;
  if ipo_date<'01JAN2001'd or ipo_date>'31DEC2013'd then delete;
  if aa_type ne 'TRADITIONAL' then delete;
  if missing(cik_key) or aa_tick='' then delete;
run;

/* Keep only dated US SDC New Issues rows with its strict IPO flag. */
data work.sdc0;
  set sdc.wrds_ni_details(keep=master_deal_no master_deal_date main_tranche ipo nation bfo
    cusip cusip9 ticker ninames security sicp sicdesc exchange hightech founded offerpric
    primaryshares seconshares shares spincusip spinbefore spinafter);
  if strip(upcase(ipo)) ne 'YES' then delete;
  if master_deal_date<'01JAN2001'd or master_deal_date>'31DEC2013'd then delete;
  length name_key $100 ticker_key $10 sdc_cusip6 $6 sdc_cusip8 $8 cusip9_clean $9 nation0 $40 security0 $50 sicp_clean $12;
  name_key=compress(upcase(ninames),,'kad');
  ticker_key=compress(upcase(ticker),,'kad');
  sdc_cusip6=compress(upcase(cusip),,'kad');
  if lengthn(sdc_cusip6)<6 then sdc_cusip6='';
  cusip9_clean=compress(upcase(cusip9),,'kad');
  if lengthn(cusip9_clean)>=8 then sdc_cusip8=substrn(cusip9_clean,1,8); else sdc_cusip8='';
  nation0=upcase(strip(nation));
  security0=upcase(strip(security));
  is_us=(nation0='UNITED STATES');
  sicp_clean=compress(upcase(strip(sicp)),,'kad');
  sicnum=input(sicp_clean,?? best.);
  sic_alpha=(prxmatch('/^\d{3}[A-Z]$/',strip(sicp_clean))>0);
  is_fin=(sicnum>=6000 and sicnum<=6999);
  is_unit=(index(security0,'UNIT')>0);
  is_ads=(index(security0,'ADS')>0 or index(security0,'DEPOSITARY')>0);
  is_share=(index(security0,'STOCK')>0 or index(security0,'SHARE')>0);
  sdc_offerprice=input(compress(strip(offerpric),'$,'),?? best32.);
run;
proc sql;
  create table work.sdc_deal_n as
  select master_deal_no,count(*) as nrows,
    sum(case when upcase(strip(main_tranche)) in ('Y','YES','1') then 1 else 0 end) as nmain
  from work.sdc0 group by master_deal_no;
  create table work.sdc1 as
  select a.* from work.sdc0 as a inner join work.sdc_deal_n as b
    on a.master_deal_no=b.master_deal_no
  where b.nrows=1 or (b.nmain=1 and upcase(strip(a.main_tranche)) in ('Y','YES','1'));
quit;

/* AA and SDC must be one-to-one by stripped ticker and offer dates within one day. */
proc sql;
  create table work.aa_sdc0 as
  select a.ipo_info_key,a.cik_key,a.ipo_date as aa_date format=yymmdd10.,a.ipo_price,
         a.ipo_name,a.aa_namekey,a.aa_tick,a.eventdate_aud_fkey,a.eventdate_aud_name,a.aa_type,
         b.master_deal_no,b.master_deal_date as offer_date format=yymmdd10.,b.ninames as sdc_name,
         b.ticker,b.ticker_key,b.cusip as sdc_cusip,b.sdc_cusip6,b.sdc_cusip8,b.cusip9 as sdc_cusip9,b.security,b.security0,
         b.sicp,b.sicnum,b.exchange,b.hightech,b.founded,b.primaryshares,b.seconshares,b.shares,
         b.spincusip,b.bfo,b.sdc_offerprice,b.is_us,b.is_fin,b.is_unit,b.is_ads,b.is_share,
         abs(a.ipo_date-b.master_deal_date) as aa_sdc_day_gap
  from work.aa0 as a inner join work.sdc1 as b
    on a.aa_tick=b.ticker_key and abs(a.ipo_date-b.master_deal_date)<=1
  where b.is_us=1 and b.is_fin=0 and b.is_unit=0 and b.is_ads=0;
  create table work.aa_sdc_by_aa as
  select ipo_info_key,count(*) as n_sdc from work.aa_sdc0 group by ipo_info_key;
  create table work.aa_sdc_by_sdc as
  select master_deal_no,count(*) as n_aa from work.aa_sdc0 group by master_deal_no;
  create table work.frame as
  select p.*,a.n_sdc,s.n_aa
  from work.aa_sdc0 as p inner join work.aa_sdc_by_aa as a on p.ipo_info_key=a.ipo_info_key
    inner join work.aa_sdc_by_sdc as s on p.master_deal_no=s.master_deal_no
  where a.n_sdc=1 and s.n_aa=1;

  create table work.file_candidates0 as
  select a.*,e.series,e.range_dt,e.range_low,e.range_high,e.range_mid,e.price_revision,e.nterms,e.nshareterms,
         e.range_ambig,e.final_ambig,e.offer_shares_cue,e.secondary_shares_cue,e.post_shares_cue,
         e.no_secondary_cue,e.offer_shares_overallot,e.offer_shares_scale,e.secondary_shares_scale,
         e.post_shares_scale,e.range_share,e.range_ads,e.range_share_ambig,e.range_input_id,
         e.final_dt,e.offer_price,e.nprices,e.body_cusip,
         e.issuer_name as sec_name,e.name_key as sec_name_key,e.final_units,e.final_share,e.final_ads,
         e.final_share_ambig,e.underwriter,
         e.underwriter_matches,e.underwriter_ambig,e.underwriter_source,
         e.rank0104,e.rank0507,e.rank0809,e.rank1011,e.rank1217,
         e.final_input_id,e.reg_dt,e.firm_cue,e.firm_conflict,e.file_conflict,e.auction_cue,e.reg_units,e.n_docs,e.n_orig,e.n_final,
         (not missing(a.sdc_cusip8) and not missing(e.cusip8) and e.cusip8=a.sdc_cusip8) as cusip8_match,
         (not missing(a.sdc_cusip6) and not missing(e.body_cusip6) and e.body_cusip6=a.sdc_cusip6) as cusip6_match,
         ((not missing(a.sdc_cusip8) and not missing(e.cusip8) and e.cusip8=a.sdc_cusip8) or
          (not missing(a.sdc_cusip6) and not missing(e.body_cusip6) and e.body_cusip6=a.sdc_cusip6)) as cusip_match,
         (not missing(a.sdc_cusip8) and not missing(e.cusip8) and e.cusip8 ne a.sdc_cusip8) as cusip8_disagree,
         (not missing(a.sdc_cusip8) and not missing(e.cusip8) and e.cusip8 ne a.sdc_cusip8 and
          (missing(a.sdc_cusip6) or missing(e.body_cusip6) or e.body_cusip6 ne a.sdc_cusip6)) as cusip_conflict,
         (not missing(e.name_key) and not missing(a.aa_namekey) and
          (index(e.name_key,a.aa_namekey)>0 or index(a.aa_namekey,e.name_key)>0)) as aa_name_match,
         (not missing(e.name_key) and not missing(a.sdc_name) and
          (index(e.name_key,compress(upcase(a.sdc_name),,'kad'))>0 or
           index(compress(upcase(a.sdc_name),,'kad'),e.name_key)>0)) as sdc_name_match,
         (missing(a.sdc_offerprice) or abs(a.sdc_offerprice-e.offer_price)<=0.01) as sdc_price_match
  from work.frame as a inner join work.series0 as e
    on a.cik_key=e.cik_key and e.final_dt between a.offer_date-3 and a.offer_date+12
  where (e.series ne 'NOFILE' or (e.n_orig=1 and e.n_final=1))
    and (missing(a.sdc_cusip8) or missing(e.cusip8) or e.cusip8=a.sdc_cusip8 or
         (not missing(a.sdc_cusip6) and not missing(e.body_cusip6) and e.body_cusip6=a.sdc_cusip6) or
         ((not missing(a.aa_namekey) and not missing(e.name_key) and
           (index(e.name_key,a.aa_namekey)>0 or index(a.aa_namekey,e.name_key)>0)) and
          (not missing(a.sdc_name) and not missing(e.name_key) and
           (index(e.name_key,compress(upcase(a.sdc_name),,'kad'))>0 or
            index(compress(upcase(a.sdc_name),,'kad'),e.name_key)>0))))
    and (missing(a.ipo_price) or abs(a.ipo_price-e.offer_price)<=0.01)
    and (missing(a.sdc_offerprice) or abs(a.sdc_offerprice-e.offer_price)<=0.01)
    and (missing(e.name_key) or
      ((missing(a.aa_namekey) or index(e.name_key,a.aa_namekey)>0 or index(a.aa_namekey,e.name_key)>0)
       and (missing(a.sdc_name) or index(e.name_key,compress(upcase(a.sdc_name),,'kad'))>0 or
        index(compress(upcase(a.sdc_name),,'kad'),e.name_key)>0)) or
      (not missing(a.sdc_cusip8) and not missing(e.cusip8) and e.cusip8=a.sdc_cusip8) or
      (not missing(a.sdc_cusip6) and not missing(e.body_cusip6) and e.body_cusip6=a.sdc_cusip6));
  create table work.file_candidate_counts as
  select ipo_info_key,count(*) as n_series from work.file_candidates0 group by ipo_info_key;
  create table work.file_candidates as
  select a.*,b.n_series from work.file_candidates0 as a inner join work.file_candidate_counts as b
    on a.ipo_info_key=b.ipo_info_key where b.n_series=1;
quit;

/* Reparse first-range share allocation with exact matched CIK-series frame aliases. */
data work.share_aliases;
  set work.file_candidates;
  keep range_input_id cik_key series ipo_name sdc_name sec_name;
run;
proc export data=work.share_aliases outfile="data/share_aliases.csv" dbms=csv replace;
  putnames=yes;
run;
filename sharefix pipe "python -B scripts/ipo_sec_extract.py --preparation preparation.json --share-aliases data/share_aliases.csv --out data/share_updates.csv 2>&1" encoding='utf-8';
data _null_;
  infile sharefix lrecl=32767 end=eof;
  input;
  retain ok 0;
  if index(_infile_, 'IPO share alias extract:') then ok=1;
  if eof and ok ne 1 then do;
    putlog 'ERROR: matched-frame SEC share reparse did not complete';
    abort abend;
  end;
run;
filename sharefix clear;
proc import datafile="data/share_updates.csv" out=work.share_updates dbms=csv replace;
  guessingrows=max;
  getnames=yes;
run;
proc sort data=work.file_candidates out=work.file_candidates_share0; by range_input_id; run;
proc sort data=work.share_updates; by range_input_id; run;
data work.file_candidates_share;
  merge work.file_candidates_share0(in=c)
    work.share_updates(in=u rename=(offer_shares_cue=new_offer
      secondary_shares_cue=new_secondary post_shares_cue=new_post
      all_primary_cue=new_all_primary no_secondary_cue=new_no_secondary
      share_ambig=new_share_ambig offer_shares_overallot=new_overallot
      named_secondary_cue=new_named_secondary post_class_ambig_cue=new_post_class_ambig
      secondary_evidence_cue=new_secondary_evidence
      option_only_secondary_cue=new_option_only_secondary));
  by range_input_id;
  if c;
  length share_alias_source share_alias_conflict share_parser_update share_parser_disagree share_parser_missing
    share_parser_old_valid share_parser_new_valid share_parser_agree share_named_secondary share_secondary_evidence
    share_option_only_secondary post_class_ambig 8;
  old_offer=offer_shares_cue*offer_shares_scale;
  if no_secondary_cue=1 and missing(secondary_shares_cue) then old_secondary=0;
  else old_secondary=secondary_shares_cue*secondary_shares_scale;
  old_post=post_shares_cue*post_shares_scale;
  share_old_valid=(not missing(old_offer) and old_offer>0 and not missing(old_secondary) and
    old_secondary>=0 and old_secondary<=old_offer and not missing(old_post) and old_post>=old_offer and
    share_ambig ne 1 and offer_shares_overallot ne 1);
  share_alias_source=alias_source;
  share_alias_conflict=alias_conflict;
  if missing(share_alias_source) then share_alias_source=0;
  if missing(share_alias_conflict) then share_alias_conflict=0;
  share_new_valid=(not missing(new_offer) and new_offer>0 and not missing(new_secondary) and
    new_secondary>=0 and new_secondary<=new_offer and not missing(new_post) and new_post>=new_offer and
    new_share_ambig ne 1 and new_overallot ne 1 and
    share_alias_conflict=0);
  share_parser_old_valid=share_old_valid;
  share_parser_new_valid=share_new_valid;
  share_named_secondary=new_named_secondary;
  share_secondary_evidence=new_secondary_evidence;
  share_option_only_secondary=new_option_only_secondary;
  post_class_ambig=new_post_class_ambig;
  if missing(share_named_secondary) then share_named_secondary=0;
  if missing(share_secondary_evidence) then share_secondary_evidence=0;
  if missing(share_option_only_secondary) then share_option_only_secondary=0;
  if missing(post_class_ambig) then post_class_ambig=0;
  share_parser_update=0; share_parser_disagree=0; share_parser_missing=0;
  share_parser_agree=0;
  if share_old_valid then do;
    if post_class_ambig=1 or new_share_ambig=1 then do;
      share_parser_disagree=1;
      share_parser_update=1;
      call missing(offer_shares_cue,secondary_shares_cue,post_shares_cue);
      share_ambig=1;
    end;
    else if not share_new_valid then share_parser_missing=1;
    else if abs(old_offer-new_offer)>0.5 or abs(old_secondary-new_secondary)>0.5 or abs(old_post-new_post)>0.5 then do;
      share_parser_disagree=1;
      if share_named_secondary=1 or share_secondary_evidence=1 or share_option_only_secondary=1 then do;
        offer_shares_cue=new_offer;
        secondary_shares_cue=new_secondary;
        post_shares_cue=new_post;
        offer_shares_scale=1;
        secondary_shares_scale=1;
        post_shares_scale=1;
        all_primary_cue=new_all_primary;
        no_secondary_cue=new_no_secondary;
        offer_shares_overallot=new_overallot;
        share_ambig=0;
        share_parser_update=1;
      end;
    end;
    else share_parser_agree=1;
  end;
  else if share_new_valid then do;
    offer_shares_cue=new_offer;
    secondary_shares_cue=new_secondary;
    post_shares_cue=new_post;
    offer_shares_scale=1;
    secondary_shares_scale=1;
    post_shares_scale=1;
    all_primary_cue=new_all_primary;
    no_secondary_cue=new_no_secondary;
    offer_shares_overallot=new_overallot;
    share_ambig=0;
    share_parser_update=1;
  end;
  else if new_share_ambig=1 then do;
    call missing(offer_shares_cue,secondary_shares_cue,post_shares_cue);
    share_ambig=1;
    share_parser_disagree=1;
    share_parser_update=1;
  end;
  drop old_offer old_secondary old_post new_offer new_secondary new_post new_option_only_secondary
    share_old_valid share_new_valid alias_source alias_conflict;
run;
proc sql;
  select count(*) as share_alias_rows,
    sum(share_alias_conflict) as share_alias_conflicts,
    sum(share_parser_old_valid) as share_parser_old_valid,
    sum(share_parser_new_valid) as share_parser_new_complete,
    sum(share_parser_agree) as share_parser_agree,
    sum(share_parser_update) as share_parser_gains,
    sum(share_parser_disagree) as share_prev_disagree,
    sum(share_parser_missing) as share_prev_unavail
  from work.file_candidates_share;
quit;
data work.file_candidates;
  set work.file_candidates_share;
run;

/* Aggregate AA/FEED14 auditor support by the documented event-date auditor key. */
proc sql;
  create table work.aud_groups as
  select auditor_key,count(distinct compress(upcase(strip(auditor_group)),' .-')) as ngroups,
         min(compress(upcase(strip(auditor_group)),' .-')) as auditor_group length=8
  from audit.feed14_company_legal_party_feed
  where not missing(auditor_group) group by auditor_key;
  create table work.event0 as
  select a.*,g.auditor_group,g.ngroups as audit_groups
  from work.file_candidates as a left join work.aud_groups as g
    on a.eventdate_aud_fkey=g.auditor_key;
quit;

/* Deal events are kept only when the linked CIK/file series is unique. */
proc sql;
  create table work.event0_ff as
  select a.*,m.ff49 as ff49
  from work.event0 as a left join work.sic49 as m
    on a.sicnum=m.sic;
quit;
data work.event1;
  set work.event0_ff;
  if range_ambig or final_ambig then delete;
  if file_conflict=1 then delete;
  if not is_us then delete;
  if is_fin or is_unit or is_ads then delete;
  if final_share ne 1 or final_units=1 or final_ads=1 then delete;
  if range_share ne 1 or range_ads=1 then delete;
  if not missing(share_ambig) and share_ambig=1 then delete;
  if range_mid<5 or range_mid<=0 then delete;
  price_gt5=(range_mid>5);
  price_ge5=(range_mid>=5);
  if offer_date<range_dt or offer_date-range_dt>365 then delete;
  if offer_price<=0 or range_mid<=0 then delete;
  if firm_cue ne 1 or firm_conflict=1 or auction_cue=1 or reg_units=1 or final_units=1 or final_ads=1 then delete;
  if ff49=. then delete;
  if year(offer_date)>=2001 and year(offer_date)<=2004 then period_rank=rank0104;
  else if year(offer_date)>=2005 and year(offer_date)<=2007 then period_rank=rank0507;
  else if year(offer_date)>=2008 and year(offer_date)<=2009 then period_rank=rank0809;
  else if year(offer_date)>=2010 and year(offer_date)<=2011 then period_rank=rank1011;
  else if year(offer_date)>=2012 and year(offer_date)<=2013 then period_rank=rank1217;
  if underwriter_matches ne 1 or underwriter_ambig=1 then period_rank=.;
  if period_rank ne . and period_rank ne -9 then topuw=(period_rank>=8);
  else topuw=.;
  age=.; age_source=.; sdc_found_year=.;
  if not missing(founded) and founded>='01JAN1800'd and founded<=offer_date then do;
    sdc_found_year=year(founded);
    age=year(offer_date)-sdc_found_year;
    age_source=1;
  end;
  if not missing(spincusip) then carve=1; else carve=0;
  if upcase(strip(exchange)) in ('NYSE','AMEX','NEW YORK','AMERICAN') then nyseamex=1; else nyseamex=0;
  offer_shares=offer_shares_cue*offer_shares_scale;
  if no_secondary_cue=1 and missing(secondary_shares_cue) then secondary_shares=0;
  else secondary_shares=secondary_shares_cue*secondary_shares_scale;
  post_shares=post_shares_cue*post_shares_scale;
  share_valid=(not missing(offer_shares) and offer_shares>0 and
    not missing(secondary_shares) and secondary_shares>=0 and secondary_shares<=offer_shares and
    not missing(post_shares) and post_shares>=offer_shares and share_ambig ne 1 and offer_shares_overallot ne 1);
  if share_valid then do;
    proceeds=(range_mid*offer_shares)/1000000;
    sellshr=100*secondary_shares/offer_shares;
    retain=100*(1-offer_shares/post_shares);
  end;
  else do; call missing(offer_shares,secondary_shares,post_shares,proceeds,sellshr,retain); end;
  if audit_groups=1 and not missing(auditor_group) then do;
    if auditor_group in ('BIG4','FOUR') then bign=1;
    else bign=0;
    if auditor_group in ('BIG4','BIG5','FOUR','FIVE') then bign5=1;
    else bign5=0;
  end;
  else do; bign=.; bign5=.; end;
  if not missing(age) and age>=0 then lnage=log(age+1); else lnage=.;
  if proceeds>0 then lnproceeds=log(proceeds); else lnproceeds=.;
  length hightech_part $80;
  hightech01=.; hightech_mixed=0; hightech_pos=0; hightech_neg=0;
  do i_hi=1 to countw(strip(hightech),'|;');
    hightech_part=upcase(strip(scan(hightech,i_hi,'|;')));
    if hightech_part ne '' then do;
      if hightech_part in ('N','NO','0','NOT HI-TECH','NOT HIGH-TECH') or
         prxmatch('/\bNOT\s+(?:HI|HIGH)[- ]?TECH\b/i',hightech_part)>0 then hightech_neg=1;
      else hightech_pos=1;
    end;
  end;
  if hightech_pos then hightech01=1;
  else if hightech_neg then hightech01=0;
  hightech_mixed=(hightech_pos=1 and hightech_neg=1);
  range_dt_char=put(range_dt,yymmdd10.);
  offer_year=year(offer_date);
run;

/* Generate period candidates without Compustat filing-date screens. The exact
   SEC final prospectus must corroborate signed amounts and dates below. */
data work.fa0;
  set comp.funda(keep=gvkey cik datadate fdate pdate fyear indfmt datafmt popsrc consol curcd at ni oancf);
  if indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C' and curcd='USD';
  if datadate>='01JAN1998'd and datadate<='31DEC2013'd;
  if missing(datadate) or missing(fyear) then delete;
  if missing(compress(cik,,'kd')) then delete;
  cik_key=put(input(compress(cik,,'kd'),best.),z10.);
  if not missing(cik_key);
run;
data work.fq0;
  set comp.fundq(keep=gvkey cik datadate fdateq pdateq fyearq fqtr indfmt datafmt popsrc consol curcdq atq niq niy oancfy);
  if indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C' and curcdq='USD';
  if datadate>='01JAN1998'd and datadate<='31DEC2013'd and fqtr in (1,2,3);
  if missing(datadate) or missing(fyearq) or missing(fqtr) then delete;
  if missing(compress(cik,,'kd')) then delete;
  cik_key=put(input(compress(cik,,'kd'),best.),z10.);
  if not missing(cik_key);
run;
proc sql;
  create table work.fa_pairs as
  select e.ipo_info_key,e.cik_key,e.series,e.offer_date,e.range_dt,e.final_dt,e.final_input_id,
         a.gvkey,a.datadate format=yymmdd10.,a.fdate,a.pdate,a.at as cur_at,a.ni as net,a.oancf as cash,
         p.datadate as opening format=yymmdd10.,p.at as prior_at,e.offer_date-a.datadate as age,
         0 as fqtr,'ANNUAL' as route length=8
  from work.event1 as e inner join work.fa0 as a
    on e.cik_key=a.cik_key and not missing(a.datadate) and a.datadate<e.offer_date
  inner join work.fa0 as p
    on a.gvkey=p.gvkey and a.fyear=p.fyear+1 and p.datadate<a.datadate
      and a.datadate-p.datadate between 350 and 380
  where a.at>0 and p.at>0 and not missing(a.ni) and not missing(a.oancf)
    and calculated age between 1 and 134;

  create table work.fq_event as
  select e.ipo_info_key,e.cik_key,e.series,e.offer_date,e.range_dt,e.final_dt,e.final_input_id,
         q.gvkey,q.fyearq,q.fqtr,q.datadate,q.fdateq,q.pdateq,q.atq as cur_at,q.niq,q.niy,q.oancfy as cash,
         e.offer_date-q.datadate as age
  from work.event1 as e inner join work.fq0 as q
    on e.cik_key=q.cik_key and not missing(q.datadate) and q.datadate<e.offer_date
  where q.atq>0 and not missing(q.oancfy) and calculated age between 1 and 197;

  create table work.fq_ytd as
  select f.ipo_info_key,f.cik_key,f.series,f.offer_date,f.range_dt,f.final_dt,f.final_input_id,
         f.gvkey,f.fqtr,f.datadate format=yymmdd10.,f.fdateq as fdate,f.pdateq as pdate,f.cur_at,
         f.niy as net,sum(i.niq) as niq_sum_check,
         count(i.fqtr) as n_qrows,count(distinct i.fqtr) as n_qtr,
         count(i.niq) as n_ni,min(i.fqtr) as min_qtr,max(i.fqtr) as max_qtr,
         f.cash,p.datadate as opening format=yymmdd10.,p.at as prior_at,f.age,
         'INTERIM' as route length=8
  from work.fq_event as f left join work.fq0 as i
    on f.gvkey=i.gvkey and f.fyearq=i.fyearq and i.curcdq='USD'
      and i.fqtr<=f.fqtr and i.datadate<=f.datadate
      and intck('month',i.datadate,f.datadate)=3*(f.fqtr-i.fqtr)
  inner join work.fa0 as p
    on f.gvkey=p.gvkey and f.fyearq=p.fyear+1 and p.datadate<f.datadate
      and intck('month',p.datadate,f.datadate)=3*f.fqtr
  group by f.ipo_info_key,f.cik_key,f.series,f.offer_date,f.range_dt,f.final_dt,f.final_input_id,
           f.gvkey,f.fqtr,f.datadate,f.fdateq,f.pdateq,f.cur_at,f.niy,f.cash,f.age,p.datadate,p.at
  having not missing(f.niy) and p.at>0;

  create table work.acc_candidates0 as
  select ipo_info_key,cik_key,series,offer_date,range_dt,final_dt,final_input_id,gvkey,
         datadate,fdate,pdate,cur_at,net,cash,opening,prior_at,age,fqtr,route
  from work.fa_pairs
  union all corr
  select ipo_info_key,cik_key,series,offer_date,range_dt,final_dt,final_input_id,gvkey,
         datadate,fdate,pdate,cur_at,net,cash,opening,prior_at,age,fqtr,route
  from work.fq_ytd;
quit;

data work.acc_candidates;
  set work.acc_candidates0;
  length cand_id $32 key_text $500;
  if missing(datadate) or missing(opening) or missing(final_input_id) then delete;
  if missing(cur_at) or cur_at<=0 or missing(prior_at) or prior_at<=0 or missing(net) or missing(cash) then delete;
  key_text=catx('|',put(ipo_info_key,best32.),route,strip(gvkey),put(datadate,yymmdd10.),put(opening,yymmdd10.),
    strip(final_input_id),put(cur_at,best32.),put(prior_at,best32.),put(net,best32.),put(cash,best32.),
    put(fdate,yymmdd10.),put(pdate,yymmdd10.));
  cand_id=put(md5(key_text),$hex32.);
  keep cand_id ipo_info_key final_input_id route gvkey datadate opening cur_at prior_at net cash age fqtr fdate pdate offer_date;
run;
proc sort data=work.acc_candidates nodupkey; by cand_id; run;
proc export data=work.acc_candidates outfile='data/accounting_targets.csv' dbms=csv replace; run;
filename secver pipe "python -B scripts/ipo_sec_extract.py --preparation preparation.json --verify data/accounting_targets.csv --out data/accounting_verified.csv 2>&1" encoding='utf-8';
data _null_;
  infile secver lrecl=32767 end=eof;
  input;
  retain ok 0;
  if index(_infile_, 'IPO statement verification:') then ok=1;
  if eof and ok ne 1 then do;
    putlog 'ERROR: exact-prospectus statement verification did not complete';
    abort abend;
  end;
run;
filename secver clear;
proc import datafile='data/accounting_verified.csv' out=work.acc_verified dbms=csv replace;
  guessingrows=max; getnames=yes;
run;
proc sql;
  create table work.acc_join as
  select a.*,v.assets_pair_match,v.net_match,v.cash_match,v.all_values_exact_date,
         a.offer_date-a.opening as stale_days
  from work.acc_candidates as a inner join work.acc_verified as v on a.cand_id=v.cand_id
  ;
  create table work.acc_proof as
  select * from work.acc_join where all_values_exact_date=1;
  create table work.acc_dedup as
  select distinct ipo_info_key,route,datadate,gvkey,final_input_id,opening,cur_at,prior_at,net,cash,age,fqtr,
         offer_date,stale_days
  from work.acc_proof;
  create table work.acc_dates as
  select ipo_info_key,route,max(datadate) as datadate format=yymmdd10.
  from work.acc_dedup group by ipo_info_key,route;
  create table work.acc_last0 as
  select a.* from work.acc_dedup as a inner join work.acc_dates as b
    on a.ipo_info_key=b.ipo_info_key and a.route=b.route and a.datadate=b.datadate;
  create table work.acc_lastn as
  select ipo_info_key,route,count(*) as n_versions,count(distinct gvkey) as n_gvkey
  from work.acc_last0 group by ipo_info_key,route;
  create table work.acc_last as
  select a.* from work.acc_last0 as a inner join work.acc_lastn as n
    on a.ipo_info_key=n.ipo_info_key and a.route=n.route
  where n.n_versions=1 and n.n_gvkey=1;
  create table work.acc_pick as
  select a.* from work.acc_last as a
  where (a.route='ANNUAL' and not missing(a.age) and a.age<=134)
     or (a.route='INTERIM' and not missing(a.stale_days) and a.stale_days>134);
  create table work.fin0 as
  select e.*,a.datadate as stmt_date,a.opening as prior_date,a.cur_at as stmt_assets,a.prior_at as prior_assets,
         a.net as stmt_net,a.cash as stmt_ocf,a.fqtr,a.route as acct_route,a.age as stmt_age,
         a.stale_days
  from work.event1 as e left join work.acc_pick as a on e.ipo_info_key=a.ipo_info_key;
quit;
data work.fin1;
  set work.fin0;
  period_months=12;
  if acct_route='INTERIM' then do;
    period_months=intck('month',prior_date,stmt_date);
    if period_months>=1 and period_months<=12 then do;
      annual_ni=stmt_net*12/period_months;
      annual_ocf=stmt_ocf*12/period_months;
    end;
    else do; annual_ni=.; annual_ocf=.; end;
  end;
  else if acct_route='ANNUAL' then do;
    annual_ni=stmt_net;
    annual_ocf=stmt_ocf;
  end;
  if not missing(stmt_assets) and stmt_assets>0 and not missing(prior_assets) and prior_assets>0 then do;
    avg_assets=mean(stmt_assets,prior_assets);
    niassets=100*annual_ni/avg_assets;
    ocfassets=100*annual_ocf/avg_assets;
    lnassets=log(stmt_assets);
  end;
run;

/* Field–Ritter codes are joined on offer date and issue identity. */
data work.agevc0;
  set work.agevc;
  length age_tick $10 age_cusip6 $6 age_cusip8 $8 age_cusip_norm $12;
  age_date=input(put(offerkey,8.),yymmdd8.);
  age_tick=compress(upcase(ticker),,'kad');
  age_cusip_norm=compress(upcase(cusip),,'kad');
  if lengthn(age_cusip_norm)>=6 then age_cusip6=substrn(age_cusip_norm,1,6); else age_cusip6='';
  if lengthn(age_cusip_norm)>=8 then age_cusip8=substrn(age_cusip_norm,1,8); else age_cusip8='';
  vc_code=vc;
  if not missing(founding) and founding>=1800 and founding<=2013 then found_year=founding;
run;
proc sql;
  create table work.vc_match0 as
  select e.ipo_info_key,v.vc_code,v.found_year,count(*) as n_match
  from work.fin1 as e inner join work.agevc0 as v
    on v.age_date=e.offer_date and v.age_tick=compress(upcase(e.ticker),,'kad')
   and ((not missing(v.age_cusip8) and not missing(e.sdc_cusip8) and v.age_cusip8=e.sdc_cusip8) or
        (not missing(v.age_cusip6) and not missing(e.sdc_cusip6) and v.age_cusip6=e.sdc_cusip6) or
        ((missing(v.age_cusip8) or missing(e.sdc_cusip8)) and
         (missing(v.age_cusip6) or missing(e.sdc_cusip6))))
  group by e.ipo_info_key,v.vc_code,v.found_year;
  create table work.vc_match as
  select ipo_info_key,count(distinct vc_code) as n_vc_codes,min(vc_code) as vc_code,
         count(distinct found_year) as n_found_year,min(found_year) as found_year
  from work.vc_match0 group by ipo_info_key;
quit;
proc sort data=work.fin1; by ipo_info_key; run;
proc sort data=work.vc_match; by ipo_info_key; run;
data work.base0;
  merge work.fin1(in=e) work.vc_match;
  by ipo_info_key;
  if e;
  if n_found_year ne 1 then found_year=.;
  if n_vc_codes=1 and vc_code in (0,1,2) then do; vc=(vc_code in (1,2)); vc_narrow=(vc_code=1); end;
  else do; vc=.; vc_narrow=.; end;
  if missing(age) and not missing(found_year) and found_year<=offer_year then do;
    age=offer_year-found_year; age_source=2;
  end;
  if not missing(sdc_found_year) and not missing(found_year) then age_year_diff=sdc_found_year-found_year;
  else age_year_diff=.;
  if not missing(age) and age>=0 then lnage=log(age+1); else lnage=.;
run;

/* Date-valid daily CRSP common-stock returns produce an equal-weighted FF49 portfolio return. */
data work.crsp_names;
  set crsp.dsenames(keep=permno namedt nameendt shrcd siccd ticker
    where=(shrcd in (10,11) and nameendt>='01JAN1999'd and namedt<='31DEC2013'd));
  length ticker_key $10;
  ticker_key=compress(upcase(ticker),,'kad');
run;
data work.crsp_dsf;
  set crsp.dsf(keep=permno date ret prc vol
    where=(date>='01JAN1999'd and date<='31DEC2013'd));
  if not missing(ret) and ret < -1 then ret=.;
run;
proc sql;
  create table work.crsp_named0 as
  select d.permno,d.date,d.ret,d.prc,n.shrcd,n.siccd,n.ticker_key
  from work.crsp_dsf as d inner join work.crsp_names as n
    on d.permno=n.permno and d.date between n.namedt and n.nameendt;
  create table work.crsp_name_count as
  select permno,date,count(*) as n_name from work.crsp_named0 group by permno,date;
  create table work.crsp_named as
  select a.*,m.ff49
  from work.crsp_named0 as a inner join work.crsp_name_count as c
    on a.permno=c.permno and a.date=c.date and c.n_name=1
  left join work.sic49 as m on a.siccd=m.sic;
quit;
proc means data=work.crsp_named nway noprint;
  where ff49 ne .;
  class ff49 date;
  var ret;
  output out=work.ffday(drop=_type_ _freq_) mean=day_ret;
run;
data work.ffday;
  set work.ffday;
  if not missing(day_ret) and day_ret>-1 then logret=log(1+day_ret);
  else logret=.;
  zero_ret=(not missing(day_ret) and day_ret<=-1);
run;
proc sql;
  create table work.indret0 as
  select e.ipo_info_key,e.cik_key,e.series,
         sum(case when d.date>e.range_dt and d.date<=e.offer_date then d.logret else 0 end) as logret,
         sum(case when d.date>e.range_dt and d.date<=e.offer_date then d.zero_ret else 0 end) as zero_days,
         sum(case when d.date>=e.range_dt and d.date<=e.offer_date then d.logret else 0 end) as logret_inc,
         sum(case when d.date>=e.range_dt and d.date<=e.offer_date then d.zero_ret else 0 end) as zero_days_inc,
         sum(case when d.date>e.range_dt and d.date<=e.offer_date and not missing(d.day_ret) then 1 else 0 end) as days_n
  from work.base0 as e left join work.ffday as d
    on e.ff49=d.ff49 and d.date between e.range_dt and e.offer_date
  group by e.ipo_info_key,e.cik_key,e.series;
quit;
data work.indret;
  set work.indret0;
  if days_n>0 and zero_days=0 then industryreturn=100*(exp(logret)-1);
  else if zero_days>0 then industryreturn=-100;
  if days_n>0 and zero_days_inc=0 then industryreturn_inc=100*(exp(logret_inc)-1);
  else if zero_days_inc>0 then industryreturn_inc=-100;
  if industryreturn>0 then industryreturn_pos=industryreturn; else industryreturn_pos=0;
  if industryreturn_inc>0 then industryreturn_pos_inc=industryreturn_inc; else industryreturn_pos_inc=0;
run;

/* AA Traditional IPO initial returns are independent of the final focal sample. */
proc sql;
  create table work.aapeer0 as
  select ipo_info_key,cik_key,ipo_date as peer_date format=yymmdd10.,ipo_price,aa_tick
  from work.aa_all where aa_type='TRADITIONAL' and ipo_price>0;
quit;
proc sort data=work.crsp_dsf(keep=date) out=work.trade_calendar nodupkey; by date; run;
data work.trade_calendar;
  set work.trade_calendar;
  trade_seq=_n_;
run;
data work.aapeer_start;
  length date trade_seq first_seq delta 8;
  if _n_=1 then do;
    declare hash cal(dataset:"work.trade_calendar");
    cal.defineKey("date");
    cal.defineData("trade_seq");
    cal.defineDone();
  end;
  set work.aapeer0;
  first_seq=.;
  do delta=0 to 30 while(missing(first_seq));
    date=peer_date+delta;
    trade_seq=.;
    if cal.find()=0 then first_seq=trade_seq;
  end;
  drop date trade_seq delta;
run;
proc sql;
  create table work.aapeer_window as
  select a.*,c.date as window_end format=yymmdd10.
  from work.aapeer_start as a left join work.trade_calendar as c on c.trade_seq=a.first_seq+10;
  create table work.aapeer_name_links as
  select distinct a.ipo_info_key,a.cik_key,a.peer_date,a.window_end,a.ipo_price,a.aa_tick,
         n.permno,n.namedt,n.nameendt
  from work.aapeer_window as a inner join work.crsp_names as n
    on a.aa_tick=n.ticker_key and n.namedt<=a.window_end and n.nameendt>=a.peer_date
  where not missing(a.window_end);
  create table work.peer_permnos as
  select distinct permno from work.aapeer_name_links;
  create table work.crsp_peer_dsf as
  select d.* from work.crsp_dsf as d inner join work.peer_permnos as p on d.permno=p.permno;
  create table work.aapeer_px0 as
  select distinct a.ipo_info_key,a.cik_key,a.peer_date,a.ipo_price,a.aa_tick,d.permno,
         d.date as trade_date format=yymmdd10.,d.prc
  from work.aapeer_name_links as a inner join work.crsp_peer_dsf as d
    on d.permno=a.permno and d.date>=a.peer_date and d.date<=a.window_end
       and d.date between a.namedt and a.nameendt
       and not missing(d.prc) and abs(d.prc)>0 and d.vol>0;
  quit;
proc sql;
  create table work.aapeer_firstdate as
  select ipo_info_key,min(trade_date) as first_close format=yymmdd10.
  from work.aapeer_px0 group by ipo_info_key;
  create table work.aapeer_first0 as
  select a.* from work.aapeer_px0 as a inner join work.aapeer_firstdate as b
    on a.ipo_info_key=b.ipo_info_key and a.trade_date=b.first_close;
  create table work.aapeer_firstn as
  select ipo_info_key,count(distinct permno) as n_permno
  from work.aapeer_first0 group by ipo_info_key;
  create table work.aapeer_close as
  select a.* from work.aapeer_first0 as a inner join work.aapeer_firstn as b
    on a.ipo_info_key=b.ipo_info_key where b.n_permno=1;
quit;
data work.aapeer_return;
  set work.aapeer_close;
  if ipo_price>0 then initial_return=100*(abs(prc)/ipo_price-1);
  same_day_close=(trade_date=peer_date);
run;
proc sql;
  create table work.iporet0 as
  select e.ipo_info_key,mean(p.initial_return) as iporeturn,count(p.initial_return) as n_peer_ipos,
         sum(p.same_day_close) as n_peer_same_day
  from work.base0 as e left join work.aapeer_return as p
    on p.peer_date>=e.reg_dt and p.peer_date<e.offer_date and p.trade_date<e.offer_date
       and p.ipo_info_key ne e.ipo_info_key and p.cik_key ne e.cik_key
  group by e.ipo_info_key;
quit;
proc sort data=work.base0; by ipo_info_key; run;
proc sort data=work.indret; by ipo_info_key; run;
proc sort data=work.iporet0; by ipo_info_key; run;
data work.full_ipo_sample;
  merge work.base0(in=b) work.indret work.iporet0;
  by ipo_info_key;
  if b;
  model_a_all=(not missing(price_revision) and not missing(niassets) and not missing(industryreturn) and
    not missing(industryreturn_pos) and not missing(iporeturn) and not missing(retain) and not missing(sellshr) and
    not missing(topuw) and not missing(bign) and not missing(vc) and not missing(lnproceeds) and
    not missing(nyseamex) and not missing(carve) and not missing(lnage) and not missing(hightech01) and
    not missing(lnassets) and not missing(ff49) and not missing(offer_year));
  model_b_all=(not missing(price_revision) and not missing(ocfassets) and not missing(industryreturn) and
    not missing(industryreturn_pos) and not missing(iporeturn) and not missing(retain) and not missing(sellshr) and
    not missing(topuw) and not missing(bign) and not missing(vc) and not missing(lnproceeds) and
    not missing(nyseamex) and not missing(carve) and not missing(lnage) and not missing(hightech01) and
    not missing(lnassets) and not missing(ff49) and not missing(offer_year));
  model_a=(model_a_all=1 and price_gt5=1);
  model_b=(model_b_all=1 and price_gt5=1);
  model_a_ge5=(model_a_all=1 and price_ge5=1);
  model_b_ge5=(model_b_all=1 and price_ge5=1);
  model_a_vc1=(model_a=1 and not missing(vc_narrow));
  model_b_vc1=(model_b=1 and not missing(vc_narrow));
  model_a_indinc=(not missing(price_revision) and not missing(niassets) and not missing(industryreturn_inc) and
    not missing(industryreturn_pos_inc) and not missing(iporeturn) and not missing(retain) and not missing(sellshr) and
    not missing(topuw) and not missing(bign) and not missing(vc) and not missing(lnproceeds) and
    not missing(nyseamex) and not missing(carve) and not missing(lnage) and not missing(hightech01) and
    not missing(lnassets) and not missing(ff49) and not missing(offer_year) and price_gt5=1);
  model_b_indinc=(not missing(price_revision) and not missing(ocfassets) and not missing(industryreturn_inc) and
    not missing(industryreturn_pos_inc) and not missing(iporeturn) and not missing(retain) and not missing(sellshr) and
    not missing(topuw) and not missing(bign) and not missing(vc) and not missing(lnproceeds) and
    not missing(nyseamex) and not missing(carve) and not missing(lnage) and not missing(hightech01) and
    not missing(lnassets) and not missing(ff49) and not missing(offer_year) and price_gt5=1);
  model_a_big5=(not missing(price_revision) and not missing(niassets) and not missing(industryreturn) and
    not missing(industryreturn_pos) and not missing(iporeturn) and not missing(retain) and not missing(sellshr) and
    not missing(topuw) and not missing(bign5) and not missing(vc) and not missing(lnproceeds) and
    not missing(nyseamex) and not missing(carve) and not missing(lnage) and not missing(hightech01) and
    not missing(lnassets) and not missing(ff49) and not missing(offer_year) and price_gt5=1);
  model_b_big5=(not missing(price_revision) and not missing(ocfassets) and not missing(industryreturn) and
    not missing(industryreturn_pos) and not missing(iporeturn) and not missing(retain) and not missing(sellshr) and
    not missing(topuw) and not missing(bign5) and not missing(vc) and not missing(lnproceeds) and
    not missing(nyseamex) and not missing(carve) and not missing(lnage) and not missing(hightech01) and
    not missing(lnassets) and not missing(ff49) and not missing(offer_year) and price_gt5=1);
  label price_revision='Price Revision (%)' niassets='NI / Assets (%)' ocfassets='OCF / Assets (%)'
    industryreturn='Industry Return (%)' industryreturn_pos='Industry Return Positive (%)'
    iporeturn='IPO Return (%)' retain='Retention (%)' sellshr='Secondary Shares (%)'
    topuw='Top Underwriter' bign='Big Four Auditor' vc='Venture Capital'
    lnproceeds='Log Initial Proceeds' nyseamex='NYSE or AMEX' carve='Carve-out IPO'
    lnage='Log Age plus One' hightech01='High Technology' lnassets='Log Assets';
run;

/* Final aggregate build diagnostics; all issuer-level rows remain private in data/. */
proc sql;
  select count(*) as sec_docs, count(distinct cik_key) as sec_ciks,
    sum(has_range) as range_docs, sum(has_offer) as priced_final_docs,
    sum(not missing(accepted)) as exact_acceptance_times,
    sum(header_cik_ok) as cik_headers_ok, sum(header_acc_ok) as accession_headers_ok,
    sum(header_form_ok) as form_headers_ok, sum(header_date_ok) as date_headers_ok
  from work.sec1;
  select count(*) as sdc_ipo_universe, count(distinct master_deal_no) as sdc_deals,
    sum(is_us) as us_records, sum(is_fin) as financial_sic, sum(is_unit) as unit_security,
    sum(is_ads) as ads_security, sum(is_share) as share_records from work.sdc0;
  select count(*) as aa_sdc_pairs,count(distinct ipo_info_key) as aa_events,
    count(distinct master_deal_no) as sdc_events from work.aa_sdc0;
  select count(*) as one_to_one_frame from work.frame;
  select count(*) as file_link_candidates,count(distinct ipo_info_key) as file_linked_ipo,
    sum(cusip8_match) as cusip8_matches,sum(cusip8_disagree) as cusip8_disagreements,
    sum(cusip_conflict) as cusip_conflicts_retained,
    sum(cusip_conflict and aa_name_match and sdc_name_match) as cusip_conf_name_ok,
    sum(aa_name_match and sdc_name_match) as both_names_match from work.file_candidates0;
  select count(*) as unique_file_links from work.file_candidates;
  select count(*) as unique_file_links,
    sum(case when range_ambig=1 then 1 else 0 end) as ambiguous_first_range,
    sum(case when final_ambig=1 then 1 else 0 end) as ambiguous_final_terms,
    sum(case when range_share=1 and range_ads=0 and (missing(range_share_ambig) or range_share_ambig=0) then 1 else 0 end) as common_range_share,
    sum(case when final_share=1 and final_ads=0 and final_units=0 and (missing(final_share_ambig) or final_share_ambig=0) then 1 else 0 end) as common_final_share,
    sum(case when not missing(range_mid) and range_mid>5 then 1 else 0 end) as midpoint_gt5,
    sum(case when firm_cue=1 and firm_conflict=0 and auction_cue=0 and reg_units=0 then 1 else 0 end) as firm_no_auction
  from work.file_candidates;
  select count(*) as screened_events from work.event1;
  select count(*) as screened_events,
    sum(case when share_valid=1 then 1 else 0 end) as valid_share_triples,
    sum(case when not missing(price_revision) then 1 else 0 end) as price_revision_nonmissing,
    sum(case when age_source=1 then 1 else 0 end) as age_from_sdc_date,
    sum(case when age_source=2 then 1 else 0 end) as age_from_field_ritter,
    sum(case when not missing(hightech01) then 1 else 0 end) as hightech_nonmissing,
    sum(case when hightech_mixed=1 then 1 else 0 end) as hightech_mixed_labels
  from work.event1;
  select count(*) as statement_candidates,count(distinct ipo_info_key) as statement_candidate_ipo
    from work.acc_candidates;
  select count(*) as prospectus_verified_candidates,count(distinct ipo_info_key) as prospectus_verified_ipo
    from work.acc_proof;
  select count(*) as interim_ytd_candidates,
    sum(case when n_qtr=fqtr and n_ni=fqtr then 1 else 0 end) as full_niq_sums,
    sum(case when not missing(niq_sum_check) and abs(net-niq_sum_check)<=0.01 then 1 else 0 end) as niy_niq_equal_001,
    sum(case when not missing(niq_sum_check) and abs(net-niq_sum_check)>1 then 1 else 0 end) as niy_niq_diff_over_1
    from work.fq_ytd;
  select route,count(*) as secverify_route_n,
    count(distinct ipo_info_key) as secverify_route_ciks
    from work.acc_proof group by route;
  select route,count(*) as selected_statements from work.acc_pick group by route;
  select count(*) as primary_screen_events,sum(model_a) as fit_ni_n,sum(model_b) as fit_ocf_n
    ,sum(model_a_ge5) as ge5_ni_n,sum(model_b_ge5) as ge5_ocf_n,
     sum(model_a_vc1) as vc1_ni_n,sum(model_b_vc1) as vc1_ocf_n,
     sum(model_a_indinc) as industry_inclusive_ni_n,sum(model_b_indinc) as industry_inclusive_ocf_n,
     sum(model_a_big5) as big5_ni_n,sum(model_b_big5) as big5_ocf_n
  from work.full_ipo_sample;
quit;
proc freq data=work.full_ipo_sample;
  tables acct_route auditor_group underwriter_source*topuw hightech01 hightech_mixed age_source / missing;
run;
proc means data=work.full_ipo_sample n mean median std min p1 p99 max;
  var price_revision niassets ocfassets industryreturn industryreturn_inc iporeturn retain sellshr
      offer_shares secondary_shares post_shares proceeds lnassets lnproceeds age age_year_diff vc;
run;
data out.full_ipo_sample;
  set work.full_ipo_sample;
run;

