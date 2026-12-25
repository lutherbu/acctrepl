options errorabend;

%macro dyer_preflight;
%let dyer_phase=%sysget(ACCTREPL_DYER_PHASE);
%let dyer_label=%sysget(ACCTREPL_DYER_LABEL);
%if %length(%superq(dyer_phase))=0 %then %let dyer_phase=final;
%if %length(%superq(dyer_label))=0 %then %let dyer_label=dyer_final_v1;
%let dyer_text_mode=%sysget(ACCTREPL_DYER_TEXT_MODE);
%if %length(%superq(dyer_text_mode))=0 %then %let dyer_text_mode=verified-cache;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
%if %length(%superq(sasroot))=0 %then %abort cancel;

libname comp "&sasroot./comp/d_na" access=readonly;
libname wrdssec "&sasroot./sec/common" access=readonly;
libname ccm "&sasroot./crsp/a_ccm" access=readonly;
libname crsp "&sasroot./crsp/a_stock" access=readonly;
libname seg "&sasroot./comp/d_seghist" access=readonly;

%if %upcase(&dyer_phase)=PILOT %then %do;
  x "python3 -B scripts/dyer_header_scan_portable_v1.py --label &dyer_label --pilot-anchors";

  filename hcsv ".work/dyer/headers_&dyer_label..csv" encoding="utf-8";
  data work.dyer_headers;
    infile hcsv dsd dlm=',' firstobs=2 truncover lrecl=65535 termstr=lf;
    length doc_id $24 cik $10 accession $20 filing_date $10 period_date $10
           header_ciks $120 source_path $600 header_sha256 $64 source_mtime_ns $24;
    input doc_id :$24. cik :$10. accession :$20. filing_date :$10.
          period_date :$10. issuer_paths :best32. multi_cik_header :best32.
          header_ciks :$120. source_path :$600. source_bytes :best32.
          source_mtime_ns :$24. header_sha256 :$64.;
    filed=input(filing_date,yymmdd10.);
    period=input(period_date,yymmdd10.);
    format filed period yymmdd10.;
    if missing(doc_id) or missing(cik) or missing(accession) or missing(filed) or missing(period) then abort cancel;
  run;

  proc sql;
    create table work.dyer_link_map as
    select distinct h.doc_id, l.gvkey
    from work.dyer_headers as h
    inner join wrdssec.wciklink_gvkey as l
      on h.cik=l.cik
     and (missing(l.sec_start_date) or l.sec_start_date<=h.filed)
     and (missing(l.sec_end_date) or h.filed<=l.sec_end_date)
     and (missing(l.link_start_date) or l.link_start_date<=h.filed)
     and (missing(l.link_end_date) or h.filed<=l.link_end_date)
     and not missing(l.gvkey);

    create table work.dyer_link_counts as
    select doc_id, count(distinct gvkey) as valid_gvkeys
    from work.dyer_link_map
    group by doc_id;

    create table work.dyer_funda_counts as
    select m.doc_id,
           count(*) as exact_comp_rows,
           sum(case when f.at>0 and not missing(f.ceq) and not missing(f.csho)
                         and not missing(f.prcc_f) and not missing(f.ni)
                         and f.csho*f.prcc_f/f.ceq>=0 then 1 else 0 end) as basic_comp_rows
    from work.dyer_link_map as m
    inner join work.dyer_headers as h on m.doc_id=h.doc_id
    inner join comp.funda as f
      on m.gvkey=f.gvkey and f.datadate=h.period
     and f.indfmt='INDL' and f.consol='C' and f.popsrc='D' and f.datafmt='STD'
     and f.fyear between 1995 and 2013
    group by m.doc_id;

    create table work.dyer_preflight as
    select h.doc_id, h.cik, h.accession, h.filing_date, h.period_date,
           coalesce(l.valid_gvkeys,0) as valid_gvkeys,
           coalesce(f.exact_comp_rows,0) as exact_comp_rows,
           coalesce(f.basic_comp_rows,0) as basic_comp_rows
    from work.dyer_headers as h
    left join work.dyer_link_counts as l on h.doc_id=l.doc_id
    left join work.dyer_funda_counts as f on h.doc_id=f.doc_id;
  quit;

  proc sort data=work.dyer_preflight out=work.dyer_preflight_sorted;
    by doc_id;
  run;

  proc sql noprint;
    select count(*), sum(valid_gvkeys>0), sum(exact_comp_rows>0), sum(basic_comp_rows>0)
      into :n_docs, :n_linked, :n_period, :n_basic
    from work.dyer_preflight_sorted;
  quit;
  %put NOTE: Dyer anchor preflight rows=&n_docs date_valid_link=&n_linked exact_report_period=&n_period basic_compustat=&n_basic;

  libname outlib ".work/dyer";
  data outlib.dyer_preflight;
    set work.dyer_preflight_sorted;
  run;
  libname outlib clear;
  filename hcsv clear;
%end;
%else %if %upcase(&dyer_phase)=SCREEN or %upcase(&dyer_phase)=FINAL %then %do;
  x "python3 -B scripts/dyer_header_scan_portable_v1.py --label &dyer_label";
  filename hcsv ".work/dyer/headers_&dyer_label..csv" encoding="utf-8";
  data work.dyer_headers;
    infile hcsv dsd dlm=',' firstobs=2 truncover lrecl=65535 termstr=lf;
    length doc_id $24 cik $10 accession $20 filing_date $10 period_date $10
           header_ciks $120 source_path $600 header_sha256 $64 source_mtime_ns $24;
    input doc_id :$24. cik :$10. accession :$20. filing_date :$10.
          period_date :$10. issuer_paths :best32. multi_cik_header :best32.
          header_ciks :$120. source_path :$600. source_bytes :best32.
          source_mtime_ns :$24. header_sha256 :$64.;
    filed=input(filing_date,yymmdd10.);
    period=input(period_date,yymmdd10.);
    format filed period yymmdd10.;
    if 1995<=year(period) and year(period)<=2013;
  run;

  data work.dyer_funda;
    set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt
                        at intan csho prcc_f ceq dltt dlc ni au sich curcd curuscn curncd final pdate fdate);
    where indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
      and 1995<=fyear and fyear<=2013;
    if at>0 and ceq>0 and not missing(csho) and not missing(prcc_f) and not missing(ni);
    mb=csho*abs(prcc_f)/ceq;
    if mb>=0;
    if missing(intan) then intan=0;
    dltt_raw=dltt;
    dlc_raw=dlc;
    if missing(dltt) then dltt=0;
    if missing(dlc) then dlc=0;
    format datadate yymmdd10.;
  run;

  proc sql;
    create table work.dyer_link_rows as
    select distinct h.doc_id, h.cik, h.accession, h.filing_date, h.period_date,
           h.filed, h.period, h.issuer_paths, h.multi_cik_header,
           h.header_ciks, h.source_path, h.source_bytes, h.header_sha256,
           l.gvkey
    from work.dyer_headers as h
    inner join wrdssec.wciklink_gvkey as l
      on h.cik=l.cik
     and (missing(l.sec_start_date) or l.sec_start_date<=h.filed)
     and (missing(l.sec_end_date) or h.filed<=l.sec_end_date)
     and (missing(l.link_start_date) or l.link_start_date<=h.filed)
     and (missing(l.link_end_date) or h.filed<=l.link_end_date)
     and not missing(l.gvkey);

    create table work.dyer_comp_matches as
    select distinct a.*, f.fyear, f.datadate, f.at, f.intan, f.csho, f.prcc_f,
           f.ceq, f.dltt, f.dlc, f.dltt_raw, f.dlc_raw,
           f.ni, f.au, f.sich, f.curcd, f.curuscn, f.curncd,
           f.mb, f.final, f.pdate, f.fdate
    from work.dyer_link_rows as a
    inner join work.dyer_funda as f
      on a.gvkey=f.gvkey and a.period=f.datadate;

    create table work.dyer_doc_gvkey as
    select doc_id, count(distinct gvkey) as n_period_gvkeys
    from work.dyer_comp_matches group by doc_id;
  quit;

  proc sort data=work.dyer_comp_matches out=work.dyer_comp_unique nodupkey;
    by doc_id gvkey fyear datadate descending final descending pdate descending fdate;
  run;

  data work.dyer_comp_unique;
    merge work.dyer_comp_unique(in=inc) work.dyer_doc_gvkey;
    by doc_id;
    if inc and n_period_gvkeys=1;
  run;

  data work.dyer_ccm;
    set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
    where linkprim in ('P','C') and linktype in ('LC','LU') and not missing(lpermno);
  run;
  data work.dyer_msenames;
    set crsp.msenames(keep=permno namedt nameendt exchcd);
    where not missing(permno) and not missing(exchcd);
  run;

  proc sql;
    create table work.dyer_market_candidates as
    select distinct a.doc_id, a.gvkey, a.fyear, c.lpermno,
           c.linkprim, c.linktype, m.exchcd, m.namedt
    from work.dyer_comp_unique as a
    inner join work.dyer_ccm as c
      on a.gvkey=c.gvkey
     and (missing(c.linkdt) or c.linkdt<=a.period)
     and (missing(c.linkenddt) or a.period<=c.linkenddt)
    inner join work.dyer_msenames as m
      on c.lpermno=m.permno
     and m.namedt<=a.period
     and (missing(m.nameendt) or a.period<=m.nameendt);

    create table work.dyer_market_counts as
    select doc_id, count(distinct lpermno) as n_market_links
    from work.dyer_market_candidates group by doc_id;
  quit;

  proc sort data=work.dyer_market_candidates; by doc_id; run;
  proc sort data=work.dyer_market_counts; by doc_id; run;

  data work.dyer_market_ranked;
    merge work.dyer_market_candidates(in=inc) work.dyer_market_counts;
    by doc_id;
    if inc;
    if linkprim='P' then primrank=1; else primrank=2;
    if linktype='LC' then typerank=1; else typerank=2;
  run;
  proc sort data=work.dyer_market_ranked;
    by doc_id primrank typerank descending namedt lpermno exchcd;
  run;
  data work.dyer_market_one;
    set work.dyer_market_ranked;
    by doc_id;
    if first.doc_id;
  run;

  proc sort data=work.dyer_comp_unique; by doc_id; run;
  proc sort data=work.dyer_market_one; by doc_id; run;
  data work.dyer_market_matched;
    merge work.dyer_comp_unique(in=inc) work.dyer_market_one;
    by doc_id;
    if inc and not missing(exchcd);
  run;

  proc sort data=work.dyer_market_matched;
    by gvkey fyear filed accession cik doc_id;
  run;
  data work.dyer_selected;
    set work.dyer_market_matched;
    by gvkey fyear;
    if first.fyear;
  run;

  proc sql noprint;
    select count(*) into :n_headers from work.dyer_headers;
    select count(*) into :n_linked from work.dyer_link_rows;
    select count(*) into :n_comp from work.dyer_comp_matches;
    select count(*) into :n_basic from work.dyer_comp_unique;
    select count(*) into :n_market from work.dyer_market_matched;
    select count(*) into :n_selected from work.dyer_selected;
    select sum(issuer_paths>1) into :n_multi from work.dyer_headers;
    select sum(n_market_links>1) into :n_market_multi from work.dyer_market_one;
  quit;
  %put NOTE: Dyer official headers=&n_headers date-valid CIK/GVKEY rows=&n_linked exact-period Compustat rows=&n_comp;
  %put NOTE: Dyer post-ambiguity firm filing rows=&n_basic valid market rows=&n_market selected GVKEY/FYEAR=&n_selected;
  %put NOTE: Dyer multi-issuer index rows=&n_multi selected records with multiple active market links=&n_market_multi;

  data work.dyer_financial_roster;
    set work.dyer_selected;
    keep doc_id gvkey fyear cik accession filing_date period_date source_path source_bytes header_sha256
         at intan csho prcc_f ceq dltt dlc ni au sich exchcd n_period_gvkeys n_market_links;
  run;
  proc sort data=work.dyer_financial_roster; by fyear gvkey doc_id; run;
  %if %upcase(&dyer_phase)=FINAL %then %do;
    x "mkdir -p .work/dyer/dyer_final_v1";
    proc export data=work.dyer_financial_roster outfile=".work/dyer/dyer_final_v1/financial_roster.csv"
      dbms=csv replace;
      putnames=yes;
    run;
  %end;
  %else %do;
    proc export data=work.dyer_financial_roster outfile=".work/dyer/financial_roster.csv"
      dbms=csv replace;
      putnames=yes;
    run;
  %end;

  proc sort data=work.dyer_financial_roster out=work.dyer_screen_sample;
    by doc_id;
  run;
  libname outlib ".work/dyer";
  data outlib.dyer_screen;
    set work.dyer_screen_sample(keep=doc_id gvkey fyear cik accession filing_date period_date
                                     n_period_gvkeys n_market_links);
  run;
  libname outlib clear;
  filename hcsv clear;

  %if %upcase(&dyer_phase)=FINAL %then %do;
    %if "%upcase(&dyer_text_mode)"="VERIFIED-CACHE" %then %do;
      x "python3 -B scripts/dyer_verify_numbers_v1.py";
      %if &sysrc ne 0 %then %do;
        %put ERROR: Dyer verified text-cache verification failed.;
        %abort cancel;
      %end;
      %let dyer_text_csv=.work/dyer/dyer_numbers_v1/metrics_extended_v1.csv;
    %end;
    %else %if "%upcase(&dyer_text_mode)"="COLD" %then %do;
      x "python3 -B scripts/dyer_text_portable_v1.py --manifest .work/dyer/dyer_final_v1/financial_roster.csv --java-helper scripts/DyerNER.java --label dyer_cold_v1 --workers 12 --heap-mb 21600 --clean-workers 8";
      %if &sysrc ne 0 %then %do;
        %put ERROR: Dyer cold text construction failed.;
        %abort cancel;
      %end;
      x "python3 -B scripts/dyer_postprocess_v1.py --mode full --source-mode cold --run-dir .work/dyer/dyer_cold_v1 --output-dir .work/dyer/dyer_numbers_cold_v1 --cold-helper scripts/dyer_text_portable_v1.py --candidate-roster .work/dyer/dyer_final_v1/financial_roster.csv --workers 4";
      %if &sysrc ne 0 %then %do;
        %put ERROR: Dyer cold numeric and redundancy post-processing failed.;
        %abort cancel;
      %end;
      %let dyer_text_csv=.work/dyer/dyer_numbers_cold_v1/metrics_extended_v1.csv;
    %end;
    %else %do;
      %put ERROR: Unsupported ACCTREPL_DYER_TEXT_MODE=&dyer_text_mode;
      %abort cancel;
    %end;

    x "python3 -B scripts/dyer_prepare_cpi_v1.py";
    %if &sysrc ne 0 %then %do;
      %put ERROR: Dyer CPI preparation failed.;
      %abort cancel;
    %end;
    filename extcsv "&dyer_text_csv" encoding="utf-8";
    data work.dyer_text_metrics;
      length doc_id $24 gvkey $6 cik $10 accession $20 ner_digest $64 source_sha256 $64 clean_sha256 $64;
      infile extcsv dsd dlm=',' firstobs=2 truncover lrecl=1048576 termstr=lf;
      input doc_id :$24. gvkey :$6. fyear :?? best32. cik :$10. accession :$20.
            word_count :?? best32. redundant_words :?? best32. boiler_words :?? best32.
            sticky_words :?? best32. specificity :?? best32. specificity_tagged :?? best32.
            hard_info_mix :?? best32. informative_numbers :?? best32. fog :?? best32.
            ner_tokens :?? best32. ner_tagged_tokens :?? best32. ner_entity_spans :?? best32.
            ner_digest :$64. source_sha256 :$64. clean_sha256 :$64.
            informative_numbers_revised :?? best32. hard_info_mix_revised :?? best32.
            redundant_words_excess :?? best32. ln_redundant_words_all :?? best32.
            ln1p_redundant_words_all :?? best32. ln_redundant_words_excess :?? best32.
            ln1p_redundant_words_excess :?? best32.;
      if 1996<=fyear and fyear<=2013;
      if word_count>0 then lnwords=log(word_count); else lnwords=.;
      if redundant_words>0 then lnredundant=log(redundant_words); else lnredundant=.;
      lnredundant1p=log(1+redundant_words);
      if redundant_words_excess>0 then lnredundant_excess=log(redundant_words_excess); else lnredundant_excess=.;
      lnredundant_excess1p=log(1+redundant_words_excess);
      if boiler_words>0 then lnboiler=log(boiler_words); else lnboiler=.;
      if sticky_words>0 then lnsticky=log(sticky_words); else lnsticky=.;
      hardinfo=hard_info_mix_revised;
      hardinfo_original=hard_info_mix;
      keep doc_id gvkey fyear word_count redundant_words redundant_words_excess informative_numbers
           informative_numbers_revised specificity specificity_tagged hard_info_mix hard_info_mix_revised
           fog boiler_words sticky_words lnwords lnredundant lnredundant1p lnredundant_excess
           lnredundant_excess1p lnboiler lnsticky hardinfo hardinfo_original clean_sha256 source_sha256;
    run;
    filename extcsv clear;

    proc sql noprint;
      select count(*),count(distinct doc_id),count(distinct gvkey||put(fyear,z4.))
        into :n_textstudy, :n_textkeys, :n_textfirmyears
      from work.dyer_text_metrics;
    quit;
    %if &n_textstudy ne &n_textkeys or &n_textstudy ne &n_textfirmyears %then %do;
      %put ERROR: Dyer text metrics do not have unique document and firm-year keys.;
      %abort cancel;
    %end;

    proc sql noprint;
      select count(*),sum(upcase(strip(curcd))='USD'),sum(upcase(strip(curcd))='CAD'),
             sum(missing(curcd) or upcase(strip(curcd)) not in ('USD','CAD')),
             sum(upcase(strip(curcd))='CAD' and (missing(curuscn) or curuscn<=0))
        into :n_financial_period, :n_fin_usd, :n_fin_cad, :n_fin_other, :n_fin_bad_cad
      from work.dyer_selected where 1996<=fyear and fyear<=2013;
    quit;
    %put NOTE: Dyer pre-text financial candidates=&n_financial_period USD=&n_fin_usd CAD=&n_fin_cad unsupported=&n_fin_other unusable_CAD_rates=&n_fin_bad_cad;

    filename cpicsv ".work/dyer/dyer_final_v1/cpi_annual.csv" encoding="utf-8";
    data work.dyer_cpi_annual;
      infile cpicsv dsd dlm=',' firstobs=2 truncover lrecl=32767 termstr=lf;
      input fyear :?? best32. cpiu_annual_mean :?? best32. usd_1996_factor :?? best32.;
    run;
    filename cpicsv clear;

    data work.dyer_age_source;
      set comp.funda(keep=gvkey fyear indfmt consol popsrc datafmt);
      if not missing(gvkey) and not missing(fyear) and fyear<=2013;
      isstd=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD');
    run;
    proc sql;
      create table work.dyer_age_first as
      select gvkey, min(fyear) as first_fyear,
             min(case when isstd=1 then fyear else . end) as first_std_fyear
      from work.dyer_age_source group by gvkey;

      create table work.dyer_seg_counts as
      select a.doc_id, s.stype, s.geotp, count(distinct s.sid) as nseg
      from work.dyer_selected as a
      inner join seg.wrds_segmerged as s
        on a.gvkey=s.gvkey and a.datadate=s.datadate
      where 1996<=a.fyear and a.fyear<=2013
        and s.stype in ('BUSSEG','GEOSEG') and s.srcdate=s.datadate and not missing(s.sid)
      group by a.doc_id, s.stype, s.geotp;

      create table work.dyer_seg_one as
      select doc_id,
             max(case when stype='BUSSEG' then nseg else 0 end) as busseg,
             max(case when stype='GEOSEG' and geotp='3' then nseg else 0 end) as forseg
      from work.dyer_seg_counts group by doc_id;

      select count(*),min(fyear),max(fyear)
        into :n_cpi, :min_cpi_year, :max_cpi_year
      from work.dyer_cpi_annual;

      create table work.dyer_final_join as
      select s.doc_id, s.gvkey, s.fyear, s.cik, s.accession, s.filing_date, s.period_date,
             s.datadate, s.at, s.intan, s.csho, s.prcc_f, s.ceq, s.dltt, s.dlc,
             s.dltt_raw, s.dlc_raw, s.ni, s.au,
             s.sich, s.curcd, s.curuscn, s.curncd, s.exchcd, s.n_period_gvkeys, s.n_market_links,
             t.word_count, t.redundant_words, t.redundant_words_excess, t.informative_numbers,
             t.informative_numbers_revised, t.specificity, t.specificity_tagged,
             t.hard_info_mix_revised as hardinfo, t.hard_info_mix as hardinfo_original,
             t.fog, t.boiler_words, t.sticky_words,
             t.lnwords, t.lnredundant, t.lnredundant1p, t.lnredundant_excess,
             t.lnredundant_excess1p, t.lnboiler, t.lnsticky,
             a.first_fyear, a.first_std_fyear, g.busseg, g.forseg,
             c.cpiu_annual_mean, c.usd_1996_factor
      from work.dyer_selected as s
      inner join work.dyer_text_metrics as t
        on s.doc_id=t.doc_id and s.gvkey=t.gvkey and s.fyear=t.fyear
      left join work.dyer_age_first as a on s.gvkey=a.gvkey
      left join work.dyer_seg_one as g on s.doc_id=g.doc_id
      left join work.dyer_cpi_annual as c on s.fyear=c.fyear
      where 1996<=s.fyear and s.fyear<=2013;
    quit;
    %if &n_cpi ne 18 or &min_cpi_year ne 1996 or &max_cpi_year ne 2013 %then %do;
      %put ERROR: Dyer annual CPI table does not cover exactly FY1996-2013.;
      %abort cancel;
    %end;

    data work.dyer_final_sample;
      set work.dyer_final_join;
      if curcd='USD' then fx_to_usd=1;
      else if curcd='CAD' and curuscn>0 then fx_to_usd=curuscn;
      else delete;
      if missing(usd_1996_factor) or usd_1996_factor<=0 then delete;
      assets_usd96=at*fx_to_usd*usd_1996_factor;
      if missing(assets_usd96) or assets_usd96<=0 then delete;
      lnassets=log(assets_usd96);
      mtb=csho*abs(prcc_f)/ceq;
      if missing(mtb) or mtb<0 then delete;
      if missing(intan) then intan=0;
      if missing(busseg) then busseg=0;
      if missing(forseg) then forseg=0;
      dltt_was_missing=missing(dltt_raw);
      dlc_was_missing=missing(dlc_raw);
      debt_missing=(dltt_was_missing or dlc_was_missing);
      leverage=sum(0,dltt_raw,dlc_raw)/at;
      if debt_missing then leverage_complete=.;
      else leverage_complete=(dltt_raw+dlc_raw)/at;
      drop dltt_raw dlc_raw;
      auditor_num=input(vvalue(au),?? best32.);
      bign4=(auditor_num in (1,4,6,7));
      bign5=(auditor_num in (1,4,5,6,7));
      loss=(ni<0);
      nyse=(exchcd in (1,2));
      trend=fyear-1996;
      age=fyear-first_fyear;
      age_ind=fyear-first_std_fyear;
      sic_num=input(vvalue(sich),?? best32.);
      if missing(sic_num) then sic2=0; else sic2=floor(sic_num/100);
      gvkey_cluster=input(gvkey,?? best32.);
      label lnwords='LnWords' lnredundant='LnRedundantWords'
            lnredundant1p='Ln(1 + all-instance redundant words)'
            lnredundant_excess='LnRedundantWords, excess instances'
            lnredundant_excess1p='Ln(1 + excess-instance redundant words)'
            lnboiler='LnBoilerWords' lnsticky='LnStickyWords'
            specificity='Specificity: entity spans per 1,000 words'
            hardinfo='Hard_Info_Mix: revised informative numbers per 1,000 words'
            hardinfo_original='Hard_Info_Mix: original parser per 1,000 words'
            fog='Fog' bign4='BigN: four named audit firms' bign5='BigN: four named firms plus Deloitte'
            trend='Trend' lnassets='LnAssets, 1996 USD' mtb='Market-to-book'
            leverage='Leverage, missing debt set to zero'
            leverage_complete='Leverage, complete reported debt only'
            age='Age: first Compustat year across formats'
            age_ind='Age: first industrial-standard Compustat year'
            busseg='Business segments' forseg='Foreign GEOSEG, GEOTP=3'
            nyse='NYSE or AMEX' sic2='Two-digit Compustat SIC';
    run;

    proc sql noprint;
      select count(*),count(distinct doc_id),count(distinct gvkey||put(fyear,z4.))
        into :n_final, :n_final_doc, :n_final_fy
      from work.dyer_final_sample;
      select count(*) into :n_text_overlap from work.dyer_final_join;
      select sum(upcase(strip(curcd))='USD'),sum(upcase(strip(curcd))='CAD'),
             sum(missing(curcd) or upcase(strip(curcd)) not in ('USD','CAD')),
             sum(upcase(strip(curcd))='CAD' and (missing(curuscn) or curuscn<=0))
        into :n_candidate_usd, :n_candidate_cad, :n_other_currency, :n_bad_cad
      from work.dyer_final_join;
      select sum(upcase(strip(curcd))='USD'),sum(upcase(strip(curcd))='CAD')
        into :n_usd, :n_cad from work.dyer_final_sample;
      select sum(redundant_words=0),sum(missing(lnsticky)),sum(debt_missing)
        into :n_redundant_zero, :n_sticky_missing, :n_debt_missing from work.dyer_final_sample;
    quit;
    %if &n_final ne &n_final_doc or &n_final ne &n_final_fy %then %do;
      %put ERROR: Dyer final data do not have unique document and firm-year keys.;
      %abort cancel;
    %end;
    %put NOTE: Dyer text FY1996-2013=&n_textstudy, selected-text joined rows=&n_text_overlap, currency-supported final rows=&n_final;
    %put NOTE: Dyer merged currency rows USD=&n_candidate_usd CAD=&n_candidate_cad unsupported=&n_other_currency unusable CAD rates=&n_bad_cad;
    %put NOTE: Dyer final currency USD=&n_usd CAD=&n_cad, all-instance redundant zeros=&n_redundant_zero, sticky nonpositive/missing logs=&n_sticky_missing, debt missing rows=&n_debt_missing;
    proc sql;
      select fyear, count(*) as rows, sum(curcd='USD') as usd, sum(curcd='CAD') as cad,
             sum(missing(leverage_complete)) as debt_missing,
             sum(missing(lnredundant)) as zero_redundancy,
             sum(missing(lnsticky)) as no_sticky_measure
      from work.dyer_final_sample group by fyear order by fyear;
    quit;

    proc sort data=work.dyer_final_sample out=work.dyer_final_sorted;
      by gvkey fyear doc_id;
    run;
    libname outlib ".work/dyer";
    data outlib.dyer_final;
      set work.dyer_final_sorted;
    run;
    libname outlib clear;
  %end;
%end;
%else %do;
  %put ERROR: Unsupported ACCTREPL_DYER_PHASE=&dyer_phase;
  %abort cancel;
%end;
%mend;

%dyer_preflight;
