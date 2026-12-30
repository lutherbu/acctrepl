options errorabend nodate nonumber nocenter linesize=168 pagesize=72 cpucount=2;
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
data _null_;
 length root $2048 filename $2048 dirname $2048 member $32;
 array env[9] $32 _temporary_
 ('ACCTREPL_INPUT_1','ACCTREPL_INPUT_2','ACCTREPL_INPUT_3',
  'ACCTREPL_INPUT_4','ACCTREPL_INPUT_5','ACCTREPL_INPUT_6',
  'ACCTREPL_INPUT_7','ACCTREPL_INPUT_8','ACCTREPL_INPUT_9');
 root=strip(sysget('ACCTREPL_SAS_ROOT'));
 if missing(root) then do;
  put 'ERROR: Required SAS root binding is not available.';
  abort cancel;
 end;
 do i=1 to dim(env);
  filename=strip(sysget(strip(env[i])));
  if missing(filename) or fileexist(filename)=0 then do;
   put 'ERROR: An assigned input binding is not available.';
   abort cancel;
  end;
  slash=findc(filename,'/','b');
  if slash<2 then do;
   put 'ERROR: An assigned input filename has no usable parent directory.';
   abort cancel;
  end;
  dirname=substr(filename,1,slash-1);
  member=scan(substr(filename,slash+1),1,'.');
  if missing(member) then do;
   put 'ERROR: An assigned input filename has no SAS member name.';
   abort cancel;
  end;
  call symputx(cats('indir',i),dirname,'g');
  call symputx(cats('inmem',i),member,'g');
 end;
run;
%macro mount(lib,n);
 libname &lib "&&indir&n" access=readonly;
%mend;
%mount(L1,1)
%mount(L2,2)
%mount(L3,3)
%mount(L4,4)
%mount(L5,5)
%mount(L6,6)
%mount(L7,7)
%mount(L8,8)
%mount(L9,9)
libname out 'data';

data nlp0;
 set L8.&inmem8(keep=fdate accession form cik word_count sentence_count syllable_count
  ari flesch_kincaid_grade_level lix rix gunning_fog_index smog_index);
 where fdate between '01jan1995'd and '31dec2017'd and form in ('10-K','10-K405');
 if not missing(cik) and not missing(accession) and word_count>0
  and nmiss(flesch_kincaid_grade_level,lix,rix,gunning_fog_index,ari,smog_index)=0;
 if flesch_kincaid_grade_level=-1 and lix=-1 and rix=-1
  and gunning_fog_index=-1 and ari=-1 and smog_index=-1 then delete;
 lnwords=log(word_count);
run;
proc sql;
 create table nlp_key as
 select cik,accession,form,fdate,count(*) as nkey
 from nlp0 group by cik,accession,form,fdate;
 create table nlp1 as
 select a.* from nlp0 as a inner join nlp_key as b
 on a.cik=b.cik and a.accession=b.accession and a.form=b.form and a.fdate=b.fdate
 where b.nkey=1;
 select count(*) as readable_rows,
  sum(nkey>1) as ambiguous_source_keys,
  sum(nkey=1) as unique_source_keys
 from nlp_key;
quit;
proc sort data=nlp1; by fdate cik accession form; run;
data filings;
 set nlp1;
 file_id+1;
 filing_year=year(fdate);
run;

data ex0;
 set L9.&inmem9(keep=fdate cik accession form rdate);
 where fdate between '01jan1995'd and '31dec2017'd and form in ('10-K','10-K405');
 if not missing(cik) and not missing(accession);
run;
proc sql;
 create table ex_key as
 select cik,accession,form,fdate,count(*) as n_ex,
  count(distinct rdate) as n_rdate,min(rdate) as rdate format=date9.
 from ex0 group by cik,accession,form,fdate;
 create table filing_rdate as
 select a.*,b.n_ex,b.n_rdate,b.rdate,a.fdate-b.rdate as lagdays
 from filings as a left join ex_key as b
 on a.cik=b.cik and a.accession=b.accession and a.form=b.form and a.fdate=b.fdate;
 select count(*) as positive_word_filings,
  sum(n_ex>0) as exhibit_matched,
  sum(n_rdate=0 or missing(n_rdate)) as no_report_date,
  sum(n_rdate>1) as competing_report_dates,
  sum(n_rdate=1 and lagdays between 1 and 365) as reportdate_eligible,
  sum(n_rdate=1 and lagdays<=0) as reportdate_after_filing,
  sum(n_rdate=1 and lagdays>365) as reportdate_over_365
 from filing_rdate;
quit;
data report_ok;
 set filing_rdate;
 if n_rdate=1 and 1<=lagdays<=365;
run;

data wcik0;
 set L7.&inmem7(keep=cik gvkey sec_start_date sec_end_date link_start_date link_end_date);
 if not missing(cik) and not missing(gvkey);
run;
proc sql;
 create table cikgv as
 select distinct a.file_id,a.fdate,a.filing_year,a.cik,a.accession,a.form,a.rdate,a.lagdays,
  a.word_count,a.lnwords,a.flesch_kincaid_grade_level,a.lix,a.rix,
  a.gunning_fog_index,a.ari,a.smog_index,b.gvkey
 from report_ok as a left join wcik0 as b on a.cik=b.cik
  and (missing(b.sec_start_date) or b.sec_start_date<=a.fdate)
  and (missing(b.sec_end_date) or b.sec_end_date>=a.fdate)
  and (missing(b.link_start_date) or b.link_start_date<=a.fdate)
  and (missing(b.link_end_date) or b.link_end_date>=a.fdate);
 create table cik_cnt as
 select file_id,count(distinct gvkey) as ngvkey from cikgv group by file_id;
 create table cik_one as
 select a.* from cikgv as a inner join cik_cnt as b
 on a.file_id=b.file_id and b.ngvkey=1
 where not missing(a.gvkey);
 select count(*) as reportdate_filings,
  sum(ngvkey=0) as no_dated_gvkey,
  sum(ngvkey>1) as ambiguous_dated_gvkey,
  sum(ngvkey=1) as unique_dated_gvkey
 from cik_cnt;
quit;

data funda0;
 set L2.&inmem2(keep=gvkey datadate fyear indfmt datafmt popsrc consol curcd
  at ib ni dlc dltt lt spi sich prcc_f csho);
 where datadate between '01dec1993'd and '31dec2017'd
  and indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C' and curcd='USD';
 if not missing(gvkey) and not missing(datadate) and not missing(fyear);
run;
proc sql;
 create table funda_key as select gvkey,datadate,count(*) as nrow
 from funda0 group by gvkey,datadate;
 create table funda1 as
 select a.* from funda0 as a inner join funda_key as b
 on a.gvkey=b.gvkey and a.datadate=b.datadate where b.nrow=1;
 select count(*) as usd_indl_rows,
  sum(nrow>1) as repeated_gvkey_date,
  sum(nrow=1) as unique_gvkey_dates
 from funda_key;
 create table annual_near as
 select a.file_id,a.gvkey,a.cik,a.accession,a.form,a.fdate,a.filing_year,
  a.rdate,a.lagdays,a.word_count,a.lnwords,
  a.flesch_kincaid_grade_level,a.lix,a.rix,a.gunning_fog_index,a.ari,a.smog_index,
  b.datadate,b.fyear,b.curcd,b.at,b.ib,b.ni,b.dlc,b.dltt,b.lt,b.spi,b.sich,
  b.prcc_f,b.csho,abs(b.datadate-a.rdate) as rdate_gap
 from cik_one as a inner join funda1 as b on a.gvkey=b.gvkey
 where b.datadate<a.fdate and abs(b.datadate-a.rdate)<=7;
 create table annual_gap as
 select file_id,min(rdate_gap) as min_gap from annual_near group by file_id;
 create table annual_best as
 select a.* from annual_near as a inner join annual_gap as b
 on a.file_id=b.file_id and a.rdate_gap=b.min_gap;
 create table annual_count as
 select file_id,count(distinct datadate) as ndates from annual_best group by file_id;
 create table annual_unique as
 select a.* from annual_best as a inner join annual_count as b
 on a.file_id=b.file_id and b.ndates=1;
 select count(*) as unique_cik_gvkey_filings,
  sum(missing(b.ndates)) as no_funda_within_7,
  sum(b.ndates>1) as ambiguous_nearest_funda,
  sum(b.ndates=1) as unique_nearest_funda
 from cik_one as a left join annual_count as b on a.file_id=b.file_id;
quit;

proc sql;
 create table fy_gap as
 select gvkey,fyear,min(rdate_gap) as best_gap
 from annual_unique group by gvkey,fyear;
 create table fy_bestgap as
 select a.* from annual_unique as a inner join fy_gap as b
 on a.gvkey=b.gvkey and a.fyear=b.fyear and a.rdate_gap=b.best_gap;
 create table fy_date as
 select gvkey,fyear,min(fdate) as first_fdate format=date9.
 from fy_bestgap group by gvkey,fyear;
 create table fy_bestdate as
 select a.* from fy_bestgap as a inner join fy_date as b
 on a.gvkey=b.gvkey and a.fyear=b.fyear and a.fdate=b.first_fdate;
 create table fy_form as
 select gvkey,fyear,min(case when form='10-K' then 0 else 1 end) as form_priority
 from fy_bestdate group by gvkey,fyear;
 create table fy_finalcand as
 select a.* from fy_bestdate as a inner join fy_form as b
 on a.gvkey=b.gvkey and a.fyear=b.fyear
 and (case when a.form='10-K' then 0 else 1 end)=b.form_priority;
 create table fy_ties as
 select gvkey,fyear,count(*) as n_final
 from fy_finalcand group by gvkey,fyear;
 create table annual_one as
 select a.* from fy_finalcand as a inner join fy_ties as b
 on a.gvkey=b.gvkey and a.fyear=b.fyear and b.n_final=1;
 select count(*) as firmyears_before_final_tie,
  sum(n_final>1) as unresolved_firmyear_ties,
  sum(n_final=1) as selected_firmyears,
  sum(form='10-K405') as selected_10k405
 from fy_finalcand as a inner join fy_ties as b
 on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;
proc sort data=annual_one; by gvkey fyear; run;

data pca_pop;
 set annual_one;
 fk=flesch_kincaid_grade_level;
 fog=gunning_fog_index;
 smog=smog_index;
 if word_count>0 and nmiss(fk,lix,rix,fog,ari,smog)=0;
run;
data pca_pop10;
 set pca_pop;
 if form='10-K';
run;
proc sql;
 select count(*) as pca_k405_population,
  min(filing_year) as first_filing_year,
  max(filing_year) as last_filing_year
 from pca_pop;
 select count(*) as pca_10k_population
 from pca_pop10;
quit;
proc standard data=pca_pop mean=0 std=1 out=pca_z;
 var fk lix rix fog ari smog;
run;
proc princomp data=pca_z out=pca_score outstat=pca_stats n=1 noprint;
 var fk lix rix fog ari smog;
run;
data _null_;
 set pca_stats;
 if _type_='EIGENVAL' then call symputx('pc_eigen',fk,'g');
 if _type_='SCORE' and upcase(_name_)='PRIN1' then call symputx('pc_sign',sign(fk),'g');
run;
proc standard data=pca_pop10 mean=0 std=1 out=pca_z10;
 var fk lix rix fog ari smog;
run;
proc princomp data=pca_z10 out=pca_score10 outstat=pca_stats10 n=1 noprint;
 var fk lix rix fog ari smog;
run;
proc means data=pca_pop10 noprint;
 var fk lix rix fog ari smog;
 output out=pca_parms
  mean=mn_fk mn_lix mn_rix mn_fog mn_ari mn_smog
  std=sd_fk sd_lix sd_rix sd_fog sd_ari sd_smog;
run;
data _null_;
 set pca_stats10;
 if _type_='EIGENVAL' then call symputx('pc10_eigen',fk,'g');
 if _type_='SCORE' and upcase(_name_)='PRIN1' then do;
  call symputx('pc10_sign',sign(fk),'g');
  call symputx('pc10_fk',fk,'g');
  call symputx('pc10_lix',lix,'g');
  call symputx('pc10_rix',rix,'g');
  call symputx('pc10_fog',fog,'g');
  call symputx('pc10_ari',ari,'g');
  call symputx('pc10_smog',smog,'g');
 end;
run;
data pca_index10;
 if _n_=1 then set pca_parms;
 set pca_pop;
 zfk=(fk-mn_fk)/sd_fk;
 zlix=(lix-mn_lix)/sd_lix;
 zrix=(rix-mn_rix)/sd_rix;
 zfog=(fog-mn_fog)/sd_fog;
 zari=(ari-mn_ari)/sd_ari;
 zsmog=(smog-mn_smog)/sd_smog;
 read_index=(zfk*&pc10_fk+zlix*&pc10_lix+zrix*&pc10_rix
  +zfog*&pc10_fog+zari*&pc10_ari+zsmog*&pc10_smog)
  *&pc10_sign/sqrt(&pc10_eigen);
 read_paper=0.17400*zfk+0.17584*zlix+0.17545*zrix
  +0.16306*zfog+0.17321*zari+0.17253*zsmog;
 keep file_id read_index read_paper;
run;
proc sql;
 select count(*) as pca_score_check_n,
  max(abs(a.read_index-b.prin1*&pc10_sign/sqrt(&pc10_eigen))) as max_score_difference
 from pca_index10 as a inner join pca_score10 as b on a.file_id=b.file_id;
quit;
data pca_score405;
 set pca_score;
 read_k405=prin1*&pc_sign/sqrt(&pc_eigen);
 keep file_id read_k405;
run;
proc sort data=pca_index10; by file_id; run;
proc sort data=pca_score405; by file_id; run;
data pca_index;
 merge pca_index10(in=a) pca_score405;
 by file_id;
 if a;
run;
data pca_weights;
 set pca_stats10;
 if _type_='SCORE' and upcase(_name_)='PRIN1';
 array w[6] fk lix rix fog ari smog;
 do i=1 to dim(w); w[i]=w[i]*&pc10_sign/sqrt(&pc10_eigen); end;
 keep fk lix rix fog ari smog;
run;
proc print data=pca_weights noobs label;
 title 'Unit-SD first-PC weights on selected 10-K training population';
 format fk lix rix fog ari smog 12.8;
run;
proc print data=pca_stats10 noobs;
 where _type_='EIGENVAL';
 title 'First-PC eigenvalue on selected 10-K training population';
 format fk lix rix fog ari smog 12.8;
run;
proc print data=pca_stats noobs;
 where _type_='EIGENVAL';
 title 'Alternative first-PC eigenvalue on selected 10-K and 10-K405 population';
 format fk lix rix fog ari smog 12.8;
run;
title;

data ccm0;
 set L4.&inmem4(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
 if not missing(gvkey) and lpermno>0
  and upcase(linktype) in ('LC','LU') and upcase(linkprim) in ('P','C');
run;
proc sql;
 create table ccmcand as
 select a.file_id,a.gvkey,a.fyear,a.fdate,a.rdate,a.word_count,a.lnwords,
  a.flesch_kincaid_grade_level,a.lix,a.rix,a.gunning_fog_index,a.ari,a.smog_index,
  b.lpermno as permno,
  case when upcase(b.linkprim)='P' then 0 else 1 end as prim_rank,
  case when upcase(b.linktype)='LC' then 0 else 1 end as type_rank
 from annual_one as a inner join ccm0 as b on a.gvkey=b.gvkey
  and (missing(b.linkdt) or b.linkdt<=a.fdate)
  and (missing(b.linkenddt) or b.linkenddt>=a.fdate);
 create table ccm_prim as
 select file_id,min(prim_rank) as best_prim from ccmcand group by file_id;
 create table ccm_pbest as
 select a.* from ccmcand as a inner join ccm_prim as b
 on a.file_id=b.file_id and a.prim_rank=b.best_prim;
 create table ccm_type as
 select file_id,min(type_rank) as best_type from ccm_pbest group by file_id;
 create table ccm_tbest as
 select a.* from ccm_pbest as a inner join ccm_type as b
 on a.file_id=b.file_id and a.type_rank=b.best_type;
 create table ccm_count as
 select a.file_id,count(distinct b.permno) as nperm
 from annual_one as a left join ccm_tbest as b on a.file_id=b.file_id
 group by a.file_id;
 create table ccm_one as
 select a.* from ccm_tbest as a inner join ccm_count as b
 on a.file_id=b.file_id and b.nperm=1;
 select count(*) as firmyears,
  sum(nperm=0) as no_date_valid_permno,
  sum(nperm>1) as ambiguous_best_permno,
  sum(nperm=1) as unique_best_permno
 from ccm_count;
quit;

data msf0;
 set L3.&inmem3(keep=permno date ret);
 where date between '01jan1994'd and '31dec2017'd;
 if not missing(permno) and not missing(date);
 midx=year(date)*12+month(date);
run;
proc sql;
 create table msf_key as
 select permno,midx,count(*) as nrow,min(date) as date format=date9.,min(ret) as ret
 from msf0 group by permno,midx;
 create table msf_one as
 select permno,midx,date,ret from msf_key where nrow=1;
 create table ret_all as
 select a.file_id,a.permno,b.midx,b.date,b.ret
 from ccm_one as a left join msf_one as b
 on a.permno=b.permno
  and b.midx between (year(a.fdate)*12+month(a.fdate)-12)
  and (year(a.fdate)*12+month(a.fdate)-1);
 create table ret_count as
 select file_id,count(distinct midx) as n_months,
  sum(case when not missing(ret) and ret>=-1 then 1 else 0 end) as n_valid
 from ret_all group by file_id;
 select count(*) as permno_month_keys,
  sum(nrow>1) as ambiguous_permno_months,
  sum(nrow=1) as unique_permno_months
 from msf_key;
quit;
data ret_valid;
 set ret_all;
 if not missing(midx) and not missing(ret) and ret>=-1;
run;
proc sort data=ret_valid; by file_id midx; run;
data ret_product;
 set ret_valid;
 by file_id;
 retain gross nret;
 if first.file_id then do; gross=1; nret=0; end;
 gross=gross*(1+ret);
 nret+1;
 if last.file_id then do;
  buyhold=.;
  if nret=12 then buyhold=gross-1;
  output;
 end;
 keep file_id buyhold nret;
run;
proc means data=ret_valid noprint;
 by file_id;
 var ret;
 output out=ret_stats(drop=_type_ _freq_) n=nret std=sdret;
run;
proc sql;
 create table ret_ok as
 select a.file_id,a.buyhold,b.sdret,c.n_months,c.n_valid
 from ret_product as a inner join ret_stats as b on a.file_id=b.file_id
 inner join ret_count as c on a.file_id=c.file_id
 where a.nret=12 and c.n_months=12 and c.n_valid=12 and b.nret=12
  and not missing(a.buyhold) and not missing(b.sdret);
 select count(*) as ccm_linked_firmyears,
  sum(n_months<12 or n_valid<12) as incomplete_prior_return_windows,
  sum(n_months=12 and n_valid=12) as complete_prior_return_windows
 from ret_count;
quit;

proc sql;
 create table control0 as
 select a.*,p.read_index,p.read_paper,p.read_k405,
  (a.prcc_f*a.csho) as mve,
  log(a.prcc_f*a.csho) as size_raw,
  a.ib/a.at as roa_raw,
  (a.dltt+a.dlc)/a.at as lev_raw,
  (a.prcc_f*a.csho+a.lt)/a.at as mtb_raw,
  case when missing(a.spi) then 0 else a.spi/a.at end as special_raw,
  case when missing(a.spi) then 0 else 1 end as spi_present,
  case when a.ni<0 then 1 else 0 end as loss,
  floor(a.sich/100) as sic2
 from annual_one as a inner join pca_index as p on a.file_id=p.file_id
 where a.at>0 and a.prcc_f>0 and a.csho>0 and a.sich>0
  and not missing(a.ib) and not missing(a.ni) and not missing(a.dlc)
  and not missing(a.dltt) and not missing(a.lt);
 create table roa_ind as
 select fyear,sic2,mean(roa_raw) as roa_mean,median(roa_raw) as roa_median
 from control0 group by fyear,sic2;
 create table control1 as
 select a.*,b.roa_mean,b.roa_median,
  a.roa_raw-b.roa_mean as roa_adj,
  a.roa_raw-b.roa_median as roa_med
 from control0 as a inner join roa_ind as b
 on a.fyear=b.fyear and a.sic2=b.sic2;
 create table model0 as
 select a.*,r.buyhold as returns_raw,r.sdret as sdret_raw,
  r.n_months,r.n_valid
 from control1 as a inner join ret_ok as r on a.file_id=r.file_id;
 select count(*) as selected_funda_firmyears,
  sum(spi_present=0) as missing_spi_firmyears,
  count(distinct gvkey) as firms,
  min(filing_year) as first_filing_year,max(filing_year) as last_filing_year
 from model0;
quit;

data ibhist0;
 set L6.&inmem6(keep=ticker permno sdate edate score);
 if not missing(ticker) and not missing(permno) and not missing(score);
run;
proc sql;
 create table ibhist_cand as
 select a.file_id,a.fdate,a.gvkey,a.fyear,a.permno,b.ticker,b.score,b.edate
 from ccm_one as a inner join ibhist0 as b on a.permno=b.permno
  and (missing(b.sdate) or b.sdate<=a.fdate)
  and (missing(b.edate) or b.edate>=a.fdate);
 create table ibhist_score as
 select file_id,min(score) as best_score from ibhist_cand group by file_id;
 create table ibhist_best as
 select a.* from ibhist_cand as a inner join ibhist_score as b
 on a.file_id=b.file_id and a.score=b.best_score;
 create table ibhist_count as
 select a.file_id,count(distinct b.ticker) as nticker
 from model0 as a left join ibhist_best as b on a.file_id=b.file_id
 group by a.file_id;
 create table ibticker as
 select a.* from ibhist_best as a inner join ibhist_count as b
 on a.file_id=b.file_id and b.nticker=1;
 create table idhist as
 select ticker,ibes_tkr_sdate as id_start,ibes_tkr_edate as id_end
 from L5.&inmem5 where usfirm=1 and not missing(ticker);
 create table id_status as
 select a.file_id,max(not missing(b.ticker)) as id_ever,
  max(not missing(b.ticker) and (missing(b.id_start) or b.id_start<=a.fdate)
   and (missing(b.id_end) or b.id_end>=a.fdate)) as id_at_file,
  max(not missing(b.ticker) and (missing(b.id_start) or b.id_start<=a.fdate)
   and (missing(b.id_end) or b.id_end>=intnx('month',a.fdate,12,'same'))) as id_full_window
 from ibticker as a left join idhist as b on a.ticker=b.ticker
 group by a.file_id;
 select count(*) as candidate_firmyears,
  sum(nticker=0) as no_ibes_ticker,
  sum(nticker>1) as ambiguous_best_score_ticker,
  sum(nticker=1) as unique_best_score_ticker
 from ibhist_count;
 select count(*) as uniquely_ticker_linked,
  sum(id_ever=0) as no_guidance_id_history,
  sum(id_ever=1 and id_at_file=0) as id_not_active_at_filing,
  sum(id_at_file=1) as filing_date_active_guidance_id,
  sum(id_full_window=1) as id_active_thru
 from ibticker as a inner join id_status as b on a.file_id=b.file_id;
quit;

proc sql;
 create table guide_items as
 select a.file_id,a.ticker,d.anndats,d.anntims,d.pdicity,d.measure,d.prd_yr,d.prd_mon,
  max(case when not missing(i.ticker)
   and (missing(i.id_start) or i.id_start<=d.anndats)
   and (missing(i.id_end) or i.id_end>=d.anndats) then 1 else 0 end) as id_ann
 from ibticker as a inner join L1.&inmem1 as d
 on a.ticker=d.ticker and d.usfirm=1
  and d.anndats>a.fdate and d.anndats<=intnx('month',a.fdate,12,'same')
 left join idhist as i on d.ticker=i.ticker
 group by a.file_id,a.ticker,d.anndats,d.anntims,d.pdicity,d.measure,d.prd_yr,d.prd_mon;
 create table guide_activation as
 select a.file_id,a.ticker,d.actdats,d.acttims,d.pdicity,d.measure,d.prd_yr,d.prd_mon,
  max(case when not missing(i.ticker)
   and (missing(i.id_start) or i.id_start<=d.actdats)
   and (missing(i.id_end) or i.id_end>=d.actdats) then 1 else 0 end) as id_act
 from ibticker as a inner join L1.&inmem1 as d
 on a.ticker=d.ticker and d.usfirm=1
  and d.actdats>a.fdate and d.actdats<=intnx('month',a.fdate,12,'same')
 left join idhist as i on d.ticker=i.ticker
 group by a.file_id,a.ticker,d.actdats,d.acttims,d.pdicity,d.measure,d.prd_yr,d.prd_mon;

 create table hist_window as
 select a.file_id,a.fdate,intnx('month',a.fdate,12,'same') as enddt format=date9.,
  c.permno,b.ticker,b.sdate,b.edate,b.score
 from model0 as a inner join ccm_one as c on a.file_id=c.file_id
 inner join ibhist0 as b on c.permno=b.permno
  and (missing(b.sdate) or b.sdate<=intnx('month',a.fdate,12,'same'))
  and (missing(b.edate) or b.edate>a.fdate);
 create table guide_tv_cand as
 select h.file_id,d.ticker,d.anndats,d.anntims,d.pdicity,d.measure,d.prd_yr,d.prd_mon,
  min(h.score) as score
 from hist_window as h inner join L1.&inmem1 as d on h.ticker=d.ticker
  and d.usfirm=1 and d.anndats>h.fdate and d.anndats<=h.enddt
  and (missing(h.sdate) or h.sdate<=d.anndats)
  and (missing(h.edate) or h.edate>=d.anndats)
 group by h.file_id,d.ticker,d.anndats,d.anntims,d.pdicity,d.measure,d.prd_yr,d.prd_mon;
 create table guide_tv_score as
 select file_id,anndats,anntims,pdicity,measure,prd_yr,prd_mon,min(score) as best_score
 from guide_tv_cand
 group by file_id,anndats,anntims,pdicity,measure,prd_yr,prd_mon;
 create table guide_tv_best as
 select a.* from guide_tv_cand as a inner join guide_tv_score as b
 on a.file_id=b.file_id and a.anndats=b.anndats and a.anntims=b.anntims
  and a.pdicity=b.pdicity and a.measure=b.measure and a.prd_yr=b.prd_yr
  and a.prd_mon=b.prd_mon and a.score=b.best_score;
quit;
data guide_keys;
 set guide_items;
 length ev_time ev_notime ev_day $512 atime pkey mkey ykey mo_key $64;
 if not missing(anndats);
 atime=strip(vvalue(anntims)); if missing(atime) then atime='TIME_MISSING';
 pkey=strip(vvalue(pdicity)); if missing(pkey) then pkey='PERIODICITY_MISSING';
 mkey=strip(vvalue(measure)); if missing(mkey) then mkey='MEASURE_MISSING';
 ykey=strip(vvalue(prd_yr)); if missing(ykey) then ykey='YEAR_MISSING';
 mo_key=strip(vvalue(prd_mon)); if missing(mo_key) then mo_key='MONTH_MISSING';
 ev_time=catx('|',strip(ticker),put(anndats,yymmddn8.),atime,pkey,mkey,ykey,mo_key);
 ev_notime=catx('|',strip(ticker),put(anndats,yymmddn8.),pkey,mkey,ykey,mo_key);
 ev_day=catx('|',strip(ticker),put(anndats,yymmddn8.));
run;
data guide_keys_id;
 set guide_keys;
 if id_ann=1;
run;
data guide_actkeys;
 set guide_activation;
 length ev_act $512 atime pkey mkey ykey mo_key $64;
 if not missing(actdats);
 atime=strip(vvalue(acttims)); if missing(atime) then atime='TIME_MISSING';
 pkey=strip(vvalue(pdicity)); if missing(pkey) then pkey='PERIODICITY_MISSING';
 mkey=strip(vvalue(measure)); if missing(mkey) then mkey='MEASURE_MISSING';
 ykey=strip(vvalue(prd_yr)); if missing(ykey) then ykey='YEAR_MISSING';
 mo_key=strip(vvalue(prd_mon)); if missing(mo_key) then mo_key='MONTH_MISSING';
 ev_act=catx('|',strip(ticker),put(actdats,yymmddn8.),atime,pkey,mkey,ykey,mo_key);
run;
data guide_actkeys_id;
 set guide_actkeys;
 if id_act=1;
run;
data guide_tv_keys;
 set guide_tv_best;
 length ev_tv $512 atime pkey mkey ykey mo_key $64;
 if not missing(anndats);
 atime=strip(vvalue(anntims)); if missing(atime) then atime='TIME_MISSING';
 pkey=strip(vvalue(pdicity)); if missing(pkey) then pkey='PERIODICITY_MISSING';
 mkey=strip(vvalue(measure)); if missing(mkey) then mkey='MEASURE_MISSING';
 ykey=strip(vvalue(prd_yr)); if missing(ykey) then ykey='YEAR_MISSING';
 mo_key=strip(vvalue(prd_mon)); if missing(mo_key) then mo_key='MONTH_MISSING';
 ev_tv=catx('|',put(anndats,yymmddn8.),atime,pkey,mkey,ykey,mo_key);
run;
proc sql;
 create table guidance_count as
 select file_id,count(distinct ev_time) as voldisc,
  count(distinct ev_notime) as voldisc_notime,
  count(distinct ev_day) as voldisc_day
 from guide_keys group by file_id;
 create table guidance_id_count as
 select file_id,count(distinct ev_time) as voldisc_idactive
 from guide_keys_id group by file_id;
 create table activation_count as
 select file_id,count(distinct ev_act) as voldisc_act
 from guide_actkeys group by file_id;
 create table activation_id_count as
 select file_id,count(distinct ev_act) as voldisc_act_idactive
 from guide_actkeys_id group by file_id;
 create table guidance_tv_unique as
 select file_id,ev_tv,count(distinct ticker) as n_ticker
 from guide_tv_keys group by file_id,ev_tv;
 create table guidance_tv_count as
 select file_id,count(*) as voldisc_timed,
  sum(n_ticker>1) as multi_ticker_event_keys
 from guidance_tv_unique group by file_id;
 create table model1 as
 select a.*,b.ticker,b.permno,c.id_ever,c.id_at_file,c.id_full_window,
  case when not missing(b.ticker) and
   (missing(b.edate) or b.edate>=intnx('month',a.fdate,12,'same')) then 1 else 0 end as ticker_full_window,
  coalesce(d.voldisc,0) as voldisc,
  coalesce(d.voldisc_notime,0) as voldisc_notime,
  coalesce(d.voldisc_day,0) as voldisc_day,
  coalesce(di.voldisc_idactive,0) as voldisc_idactive,
  coalesce(e.voldisc_act,0) as voldisc_act,
  coalesce(ei.voldisc_act_idactive,0) as voldisc_act_idactive,
  coalesce(tv.voldisc_timed,0) as voldisc_timed,
  coalesce(tv.multi_ticker_event_keys,0) as multi_ticker_event_keys
 from model0 as a left join ibticker as b on a.file_id=b.file_id
 left join id_status as c on a.file_id=c.file_id
 left join guidance_count as d on a.file_id=d.file_id
 left join guidance_id_count as di on a.file_id=di.file_id
 left join activation_count as e on a.file_id=e.file_id
 left join activation_id_count as ei on a.file_id=ei.file_id
 left join guidance_tv_count as tv on a.file_id=tv.file_id;
 select count(*) as accounting_and_return_eligible,
  sum(not missing(ticker)) as unique_ticker_linked,
  sum(id_at_file=1) as id_active_at_filing,
  sum(id_full_window=1) as id_active_through_window,
  sum(not missing(ticker) and voldisc=0 and id_full_window=1 and ticker_full_window=1)
   as zero_full_support,
  sum(not missing(ticker) and voldisc=0 and (id_full_window ne 1 or ticker_full_window ne 1))
   as zero_provisional,
  sum(not missing(ticker) and voldisc>0) as direct_positive_guidance,
  sum(not missing(ticker) and voldisc>voldisc_idactive) as items_id_filtered,
  sum(not missing(ticker) and voldisc_timed ne voldisc) as ticker_date_relink_different,
  sum(not missing(ticker) and ticker_full_window=1) as ticker_full_support,
  sum(missing(ticker)) as unresolved_ticker_links
 from model1;
 select count(*) as id_supported_rows,mean(voldisc) as mean_item_count,
  mean(voldisc_day) as mean_day_count
 from model1 where id_at_file=1;
 select count(*) as guidance_item_keys,
  sum(id_ann=1) as keys_id_active,
  sum(id_ann ne 1) as keys_id_inactive
 from guide_items;
 select sum(multi_ticker_event_keys) as multi_ticker_event_keys
 from guidance_tv_count;
 select filing_year,count(*) as n, sum(id_at_file=1) as id_active,
  sum(not missing(ticker) and voldisc=0 and id_full_window=1 and ticker_full_window=1)
   as zero_full_support,
  sum(not missing(ticker) and voldisc=0 and (id_full_window ne 1 or ticker_full_window ne 1))
   as zero_provisional,
  sum(not missing(ticker) and voldisc>0) as positive
 from model1 group by filing_year;
quit;
data model1;
 set model1;
 if missing(ticker) then call missing(voldisc,voldisc_notime,voldisc_day,voldisc_idactive,
  voldisc_act,voldisc_act_idactive,voldisc_timed,multi_ticker_event_keys);
run;
data model_main;
 set model1;
 if id_at_file=1;
run;

data model_main0;
 set model_main;
run;

proc rank data=model_main0 out=rank_raw groups=10 ties=mean;
 var read_index read_paper read_k405 lnwords size_raw roa_adj roa_med
  lev_raw mtb_raw special_raw returns_raw sdret_raw;
 ranks rr0 rp0 rk4050 rl0 rsize0 rroa0 rroamed0 rlev0 rmtb0 rspe0 rret0 rsdret0;
run;
proc sql;
 create table rank_bounds as
 select min(rr0) as rrmin,max(rr0) as rrmax,
  min(rp0) as rpmin,max(rp0) as rpmax,
  min(rk4050) as rkmin,max(rk4050) as rkmax,
  min(rl0) as rlmin,max(rl0) as rlmax,
  min(rsize0) as rsizemin,max(rsize0) as rsizemax,
  min(rroa0) as rroamin,max(rroa0) as rroamax,
  min(rroamed0) as rrmedmin,max(rroamed0) as rrmedmax,
  min(rlev0) as rlevmin,max(rlev0) as rlevmax,
  min(rmtb0) as rmtbmin,max(rmtb0) as rmtbmax,
  min(rspe0) as rspemin,max(rspe0) as rspemax,
  min(rret0) as rretmin,max(rret0) as rretmax,
  min(rsdret0) as rsdmin,max(rsdret0) as rsdmax
 from rank_raw;
quit;
data rank_pooled;
 if _n_=1 then set rank_bounds;
 set rank_raw;
 if rrmax>rrmin then rank_read=(rr0-rrmin)/(rrmax-rrmin); else rank_read=0;
 if rpmax>rpmin then rank_paper=(rp0-rpmin)/(rpmax-rpmin); else rank_paper=0;
 if rkmax>rkmin then rank_read_k405=(rk4050-rkmin)/(rkmax-rkmin); else rank_read_k405=.;
 if rlmax>rlmin then rank_length=(rl0-rlmin)/(rlmax-rlmin); else rank_length=0;
 if rsizemax>rsizemin then rank_size=(rsize0-rsizemin)/(rsizemax-rsizemin); else rank_size=0;
 if rroamax>rroamin then rank_roa=(rroa0-rroamin)/(rroamax-rroamin); else rank_roa=0;
 if rrmedmax>rrmedmin then rank_roamed=(rroamed0-rrmedmin)/(rrmedmax-rrmedmin); else rank_roamed=0;
 if rlevmax>rlevmin then rank_lev=(rlev0-rlevmin)/(rlevmax-rlevmin); else rank_lev=0;
 if rmtbmax>rmtbmin then rank_mtb=(rmtb0-rmtbmin)/(rmtbmax-rmtbmin); else rank_mtb=0;
 if rspemax>rspemin then rank_special=(rspe0-rspemin)/(rspemax-rspemin); else rank_special=0;
 if rretmax>rretmin then rank_returns=(rret0-rretmin)/(rretmax-rretmin); else rank_returns=0;
 if rsdmax>rsdmin then rank_sdret=(rsdret0-rsdmin)/(rsdmax-rsdmin); else rank_sdret=0;
run;
data rank_yearin;
 set model1;
 if not missing(ticker);
run;
proc sort data=rank_yearin; by filing_year; run;
proc rank data=rank_yearin out=rank_year0 groups=10 ties=mean;
 by filing_year;
 var read_index lnwords size_raw roa_adj lev_raw mtb_raw special_raw returns_raw sdret_raw;
 ranks yrread0 yrlength0 yrsize0 yrroa0 yrlev0 yrmtb0 yrspecial0 yrreturns0 yrsdret0;
run;
proc sql;
 create table rank_year_bounds as
 select filing_year,
  min(yrread0) as rrmin,max(yrread0) as rrmax,
  min(yrlength0) as rlmin,max(yrlength0) as rlmax,
  min(yrsize0) as rsmin,max(yrsize0) as rsmax,
  min(yrroa0) as roamin,max(yrroa0) as roamax,
  min(yrlev0) as levmin,max(yrlev0) as levmax,
  min(yrmtb0) as mtbmin,max(yrmtb0) as mtbmax,
  min(yrspecial0) as spmin,max(yrspecial0) as spmax,
  min(yrreturns0) as retmin,max(yrreturns0) as retmax,
  min(yrsdret0) as sdmin,max(yrsdret0) as sdmax
 from rank_year0 group by filing_year;
quit;
proc sort data=rank_year0; by filing_year; run;
proc sort data=rank_year_bounds; by filing_year; run;
data rank_final;
 merge rank_year0(in=a) rank_year_bounds;
 by filing_year;
 if a;
 if rrmax>rrmin then rank_read_year=(yrread0-rrmin)/(rrmax-rrmin); else rank_read_year=0;
 if rlmax>rlmin then rank_length_year=(yrlength0-rlmin)/(rlmax-rlmin); else rank_length_year=0;
 if rsmax>rsmin then rank_size_year=(yrsize0-rsmin)/(rsmax-rsmin); else rank_size_year=0;
 if roamax>roamin then rank_roa_year=(yrroa0-roamin)/(roamax-roamin); else rank_roa_year=0;
 if levmax>levmin then rank_lev_year=(yrlev0-levmin)/(levmax-levmin); else rank_lev_year=0;
 if mtbmax>mtbmin then rank_mtb_year=(yrmtb0-mtbmin)/(mtbmax-mtbmin); else rank_mtb_year=0;
 if spmax>spmin then rank_special_year=(yrspecial0-spmin)/(spmax-spmin); else rank_special_year=0;
 if retmax>retmin then rank_returns_year=(yrreturns0-retmin)/(retmax-retmin); else rank_returns_year=0;
 if sdmax>sdmin then rank_sdret_year=(yrsdret0-sdmin)/(sdmax-sdmin); else rank_sdret_year=0;
run;

data model_broad0;
 set model1;
 if not missing(ticker);
run;
data model_broad1;
 set model_broad0;
run;
proc rank data=model_broad1 out=rank_broad0 groups=10 ties=mean;
 var read_index read_paper read_k405 lnwords size_raw roa_adj roa_med
  lev_raw mtb_raw special_raw returns_raw sdret_raw;
 ranks br0 bp0 bk4050 bl0 bsize0 broa0 broamed0 blev0 bmtb0 bspe0 bret0 bsdret0;
run;
proc sql;
 create table rank_broad_bounds as
 select min(br0) as rrmin,max(br0) as rrmax,
  min(bp0) as rpmin,max(bp0) as rpmax,
  min(bk4050) as rkmin,max(bk4050) as rkmax,
  min(bl0) as rlmin,max(bl0) as rlmax,
  min(bsize0) as rsizemin,max(bsize0) as rsizemax,
  min(broa0) as rroamin,max(broa0) as rroamax,
  min(broamed0) as rrmedmin,max(broamed0) as rrmedmax,
  min(blev0) as rlevmin,max(blev0) as rlevmax,
  min(bmtb0) as rmtbmin,max(bmtb0) as rmtbmax,
  min(bspe0) as rspemin,max(bspe0) as rspemax,
  min(bret0) as rretmin,max(bret0) as rretmax,
  min(bsdret0) as rsdmin,max(bsdret0) as rsdmax
 from rank_broad0;
quit;
data rank_broad;
 if _n_=1 then set rank_broad_bounds;
 set rank_broad0;
 if rrmax>rrmin then rank_read_broad=(br0-rrmin)/(rrmax-rrmin); else rank_read_broad=0;
 if rpmax>rpmin then rank_paper_broad=(bp0-rpmin)/(rpmax-rpmin); else rank_paper_broad=0;
 if rkmax>rkmin then rank_read_k405_broad=(bk4050-rkmin)/(rkmax-rkmin); else rank_read_k405_broad=.;
 if rlmax>rlmin then rank_length_broad=(bl0-rlmin)/(rlmax-rlmin); else rank_length_broad=0;
 if rsizemax>rsizemin then rank_size_broad=(bsize0-rsizemin)/(rsizemax-rsizemin); else rank_size_broad=0;
 if rroamax>rroamin then rank_roa_broad=(broa0-rroamin)/(rroamax-rroamin); else rank_roa_broad=0;
 if rrmedmax>rrmedmin then rank_roamed_broad=(broamed0-rrmedmin)/(rrmedmax-rrmedmin); else rank_roamed_broad=0;
 if rlevmax>rlevmin then rank_lev_broad=(blev0-rlevmin)/(rlevmax-rlevmin); else rank_lev_broad=0;
 if rmtbmax>rmtbmin then rank_mtb_broad=(bmtb0-rmtbmin)/(rmtbmax-rmtbmin); else rank_mtb_broad=0;
 if rspemax>rspemin then rank_special_broad=(bspe0-rspemin)/(rspemax-rspemin); else rank_special_broad=0;
 if rretmax>rretmin then rank_returns_broad=(bret0-rretmin)/(rretmax-rretmin); else rank_returns_broad=0;
 if rsdmax>rsdmin then rank_sdret_broad=(bsdret0-rsdmin)/(rsdmax-rsdmin); else rank_sdret_broad=0;
run;
data spi_observed;
 set model1;
 if not missing(ticker);
 if spi_present=1;
run;
proc rank data=spi_observed out=spi_rank0 groups=10 ties=mean;
 var special_raw;
 ranks spicc0;
run;
proc sql;
 create table spi_bounds as
 select min(spicc0) as spmin,max(spicc0) as spmax from spi_rank0;
quit;
data spi_rank;
 if _n_=1 then set spi_bounds;
 set spi_rank0;
 if spmax>spmin then rank_special_cc=(spicc0-spmin)/(spmax-spmin);
 else rank_special_cc=0;
 keep file_id rank_special_cc;
run;
proc sql;
 create table model_all0 as
 select a.*,
  p.rank_read as rank_read_main,p.rank_paper as rank_paper_main,
  p.rank_read_k405 as rank_read_k405_main,p.rank_length as rank_length_main,
  p.rank_size as rank_size_main,p.rank_roa as rank_roa_main,
  p.rank_roamed as rank_roamed_main,p.rank_lev as rank_lev_main,
  p.rank_mtb as rank_mtb_main,p.rank_special as rank_special_main,
  p.rank_returns as rank_returns_main,p.rank_sdret as rank_sdret_main,
  m.rank_read_year,m.rank_length_year,m.rank_size_year,m.rank_roa_year,
  m.rank_lev_year,m.rank_mtb_year,m.rank_special_year,m.rank_returns_year,m.rank_sdret_year,
  b.rank_read_broad,b.rank_paper_broad,b.rank_read_k405_broad,b.rank_length_broad,
  b.rank_size_broad,b.rank_roa_broad,b.rank_roamed_broad,b.rank_lev_broad,
  b.rank_mtb_broad,b.rank_special_broad,b.rank_returns_broad,b.rank_sdret_broad,
  s.rank_special_cc
 from model_broad1 as a
 left join rank_pooled as p on a.file_id=p.file_id
 left join rank_final as m on a.file_id=m.file_id
 left join rank_broad as b on a.file_id=b.file_id
 left join spi_rank as s on a.file_id=s.file_id;
quit;

data out.voldisc_main;
 set model_all0;
 keep gvkey fyear filing_year cik accession fdate rdate form permno ticker
  datadate curcd word_count lnwords read_index read_paper read_k405
  at ib ni dlc dltt lt spi spi_present prcc_f csho sich
  voldisc voldisc_idactive voldisc_notime voldisc_day voldisc_act voldisc_act_idactive
  voldisc_timed multi_ticker_event_keys id_ever id_at_file id_full_window ticker_full_window
  mve size_raw roa_raw roa_adj roa_med lev_raw mtb_raw special_raw loss
  returns_raw sdret_raw n_months n_valid
  rank_read_main rank_paper_main rank_read_k405_main rank_length_main
  rank_size_main rank_roa_main rank_roamed_main rank_lev_main rank_mtb_main
  rank_special_main rank_returns_main rank_sdret_main
  rank_read_year rank_length_year rank_size_year rank_roa_year rank_lev_year
  rank_mtb_year rank_special_year rank_returns_year rank_sdret_year
  rank_read_broad rank_paper_broad rank_read_k405_broad rank_length_broad
  rank_size_broad rank_roa_broad rank_roamed_broad rank_lev_broad
  rank_mtb_broad rank_special_broad rank_returns_broad rank_sdret_broad
  rank_special_cc;
 label gvkey='Compustat GVKEY' fyear='Compustat fiscal year'
  filing_year='Calendar filing year' fdate='10-K filing date'
  read_index='ReadIndex PC1 (unit-SD score)' lnwords='ln(10-K word count)'
  voldisc='Guidance items by announcement date/time'
  voldisc_idactive='Items with active ID on announcement date'
  voldisc_day='Unique guidance announcement days'
  voldisc_act='Guidance items by activation date/time'
  voldisc_act_idactive='Activation items with active ID'
  voldisc_timed='Items linked to PERMNO on announcement date'
  loss='Net loss indicator' rank_special_cc='Special Items rank (observed SPI)';
run;
proc sql;
 select count(*) as unique_ticker_linked_firmyears,
  sum(id_at_file=1) as id_active_filing_frame,
  sum(id_at_file=1 and voldisc=0) as verified_id_frame_zeros,
  sum(id_at_file=1 and voldisc>0) as verified_id_frame_positive,
  sum(id_at_file=0 and voldisc=0) as prov_zeros_no_fileid,
  sum(id_at_file=0 and voldisc>0) as pos_events_no_fileid,
  sum(id_full_window=1) as active_id_full_window,
  sum(id_at_file=1 and spi_present=0) as active_id_missing_spi
 from out.voldisc_main;
 select filing_year,count(*) as n,
  sum(id_at_file=1) as n_id_active,
  sum(id_at_file=0) as n_id_not_active,
  sum(id_full_window=1) as n_id_full
 from out.voldisc_main group by filing_year;
quit;
