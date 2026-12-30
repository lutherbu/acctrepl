options errorabend nocenter nodate nonumber linesize=200 pagesize=300 cpucount=2;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname seg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_seghist" access=readonly;
libname sdma "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ma" access=readonly;
libname sdni "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ni" access=readonly;
libname wsec "%sysget(ACCTREPL_SAS_ROOT)/sec/premium/itemized" access=readonly;
libname wcik "%sysget(ACCTREPL_SAS_ROOT)/sec/common" access=readonly;
libname out "data";
%let lmroot=%sysget(ACCTREPL_LM10X);

filename smrec "data/fog_smoke_receipt.txt";
data _null_;
  if fexist('smrec') then do;
    rc=fdelete('smrec');
    if rc ne 0 then abort abend;
  end;
run;
filename pytest pipe "python -B scripts/fog_text.py --smoke";
data _null_;
  infile pytest truncover;
  length line $200;
  input line $char200.;
  if substrn(strip(line),1,8) ne 'SMOKE_OK' then do;
    put 'ERROR: Python filing helper smoke check failed.';
    abort abend;
  end;
  put 'FOG_HELPER_SMOKE=' line;
run;
data _null_;
  length line $200;
  fid=fopen('smrec','I');
  if fid<=0 then do;
    put 'ERROR: Python filing helper smoke receipt is absent.';
    abort abend;
  end;
  rc=fread(fid);
  if rc ne 0 then abort abend;
  rc=fget(fid,line,200);
  if substrn(strip(line),1,8) ne 'SMOKE_OK' then abort abend;
  put 'FOG_HELPER_SMOKE_CHECK=' line;
  rc=fclose(fid);
run;
filename smrec clear;

/* Count source items before defining any numeric helper variables. */
data funda0;
  set comp.funda(
    where=(fyear between 1994 and 2017
      and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD')
  );
  array raw_num _numeric_;
  array raw_chr _character_;
  nitems=n(of raw_num[*]);
  nitems_nonzero=0;
  do i=1 to dim(raw_num);
    if not missing(raw_num[i]) and raw_num[i] ne 0 then nitems_nonzero+1;
  end;
  nitems_nometa=nitems-n(datadate,fyear,fyr,sich);
  nitems_all=nitems+dim(raw_chr)-cmiss(of raw_chr[*]);
  if curcd='USD';
  keep gvkey datadate pdate fyear fyr sich cik curcd at ib oibdp oiadp spi
       epspx epsfx ajex ajp ceq lt csho prcc_f nitems nitems_nonzero
       nitems_nometa nitems_all;
run;

proc sql;
  create table fyear_n as
    select gvkey,fyear,count(*) as n
    from funda0
    where not missing(gvkey) and not missing(fyear)
    group by gvkey,fyear;
  select count(*) as unique_firmyears format=comma12.,
         sum(n>1) as ambiguous_firmyears format=comma12.,
         sum(n) as source_rows format=comma12.
    from fyear_n;
quit;



proc sql;
  create table funda as
    select f.*
    from funda0 as f inner join fyear_n as n
      on f.gvkey=n.gvkey and f.fyear=n.fyear
    where n.n=1;
  create table ratios as
    select a.gvkey,a.fyear,a.datadate,a.sich,a.cik,a.curcd,a.at,
           a.ib,a.oibdp,a.oiadp,a.spi,a.epspx,a.epsfx,a.ajex,a.ajp,
           a.ceq,a.lt,a.csho,a.prcc_f,a.nitems,a.nitems_nonzero,
           a.nitems_nometa,a.nitems_all,b.datadate as prevdate,
           b.epspx as prev_epspx,b.epsfx as prev_epsfx,
           b.ajex as prev_ajex,b.ajp as prev_ajp,b.at as prev_at,
           case when b.at>0 then a.ib/b.at else . end as earn,
           case when b.at>0 then a.oibdp/b.at else . end as earn_oibdp,
           case when b.at>0 then a.oiadp/b.at else . end as earn_oiadp,
           case when a.at>0 then a.ib/a.at else . end as earn_end
    from funda as a left join funda as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear+1;
  create table earnvol0 as
    select a.gvkey,a.fyear,
           count(b.earn) as nearn,count(b.earn_oibdp) as noibdp,
           count(b.earn_oiadp) as noiadp,count(distinct b.fyear) as nyears,
           std(b.earn) as earnvol,std(b.earn_oibdp) as earnvol_oibdp,
           std(b.earn_oiadp) as earnvol_oiadp
    from ratios as a left join ratios as b
      on a.gvkey=b.gvkey and b.fyear between a.fyear-5 and a.fyear-1
    where a.fyear between 2000 and 2017
    group by a.gvkey,a.fyear;
  create table epspairs as
    select a.*,b.datadate as eps_prevdate,b.epspx as pair_prev_epspx,
           b.epsfx as pair_prev_epsfx,b.ajex as pair_prev_ajex,
           b.ajp as pair_prev_ajp,
           case when nmiss(a.epspx,b.epspx)=0
             then round((a.epspx-b.epspx)*100,1) else . end as delta_cents,
           case when nmiss(a.epsfx,b.epsfx)=0
             then round((a.epsfx-b.epsfx)*100,1) else . end as delta_fx_cents,
           case when nmiss(a.epspx,b.epspx,a.ajex,b.ajex)=0
             and a.ajex>0 and b.ajex>0
             then round((a.epspx-b.epspx*a.ajex/b.ajex)*100,1) else . end as delta_adj_cents,
           case when nmiss(a.epspx,b.epspx,a.ajp,b.ajp)=0
             and a.ajp>0 and b.ajp>0
             then round((a.epspx-b.epspx*a.ajp/b.ajp)*100,1) else . end as delta_adjpay_cents
    from ratios as a left join ratios as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear+1
    where a.fyear between 2000 and 2017;
quit;

data epspairs;
  set epspairs;
  pair12=(not missing(eps_prevdate) and intck('month',eps_prevdate,datadate)=12);
  if not pair12 then do;
    delta_cents=.; delta_fx_cents=.; delta_adj_cents=.; delta_adjpay_cents=.;
  end;
  if not missing(delta_cents) then do;
    negchg=(delta_cents<0);
    mbe1=(delta_cents>=0 and delta_cents<=1);
    mbe2=(delta_cents>=0 and delta_cents<=2);
    mbe3=(delta_cents>=0 and delta_cents<=3);
  end;
  if not missing(delta_fx_cents) then do;
    negchg_fx=(delta_fx_cents<0);
    mbe_fx1=(delta_fx_cents>=0 and delta_fx_cents<=1);
    mbe_fx2=(delta_fx_cents>=0 and delta_fx_cents<=2);
    mbe_fx3=(delta_fx_cents>=0 and delta_fx_cents<=3);
  end;
  if not missing(delta_adj_cents) then do;
    negchg_adj=(delta_adj_cents<0);
    mbe_adj1=(delta_adj_cents>=0 and delta_adj_cents<=1);
    mbe_adj2=(delta_adj_cents>=0 and delta_adj_cents<=2);
    mbe_adj3=(delta_adj_cents>=0 and delta_adj_cents<=3);
  end;
  if not missing(delta_adjpay_cents) then do;
    negchg_adjpay=(delta_adjpay_cents<0);
    mbe_adjpay1=(delta_adjpay_cents>=0 and delta_adjpay_cents<=1);
    mbe_adjpay2=(delta_adjpay_cents>=0 and delta_adjpay_cents<=2);
    mbe_adjpay3=(delta_adjpay_cents>=0 and delta_adjpay_cents<=3);
  end;
run;

/* Source score records and the date-valid historical CIK-to-GVKEY link. */
data score0;
  set wsec.sec_item_scores(
    keep=gvkey cik form item accession fdate rdate regcount totalWords totalSents
         totalComplexWords Fog item_scores
    where=(item='7' and form in ('10-K','10-K405')
      and rdate between '01jan2000'd and '31may2018'd and regcount=1)
  );
  length cik10 $10 cik_txt $20;
  cik_txt=strip(vvalue(cik));
  if missing(gvkey) or missing(cik_txt) or missing(accession) or fdate<rdate then delete;
  if missing(Fog) or missing(totalWords) or missing(totalSents) or
     missing(totalComplexWords) or totalWords<=0 or totalSents<=0 or
     totalComplexWords<0 or totalComplexWords>totalWords then delete;
  cik10=put(input(cik_txt,?? best12.),z10.);
  ryear=year(rdate);
  keep gvkey cik_txt cik10 form item accession fdate rdate ryear regcount
       totalWords totalSents totalComplexWords Fog;
run;

data wcik0;
  set wcik.wciklink_gvkey;
  length cik10 $10;
  cik10=put(input(strip(vvalue(cik)),?? best12.),z10.);
  keep cik10 gvkey sec_start_date sec_end_date link_start_date link_end_date;
run;

proc sql;
  create table score_wci as
    select distinct s.gvkey as score_gvkey,s.cik10,s.cik_txt as cik,s.form,s.item,
           s.accession,s.fdate,s.rdate,s.ryear,s.totalWords,s.totalSents,
           s.totalComplexWords,s.Fog,w.gvkey as link_gvkey
    from score0 as s inner join wcik0 as w
      on s.cik10=w.cik10
     and not missing(w.sec_start_date) and w.sec_start_date<=s.fdate
     and (missing(w.sec_end_date) or w.sec_end_date>=s.fdate)
     and not missing(w.link_start_date) and w.link_start_date<=s.fdate
     and (missing(w.link_end_date) or w.link_end_date>=s.fdate);
  create table score_link_n as
    select cik10,accession,fdate,rdate,count(distinct link_gvkey) as nlink,
           max(link_gvkey=score_gvkey) as nscorelink
    from score_wci
    group by cik10,accession,fdate,rdate;
  select count(*) as valid_score_rows format=comma12.,
         count(distinct accession) as distinct_accessions format=comma12.
    from score0;
  select count(*) as mapped_score_rows format=comma12.,
         sum(nlink=1 and nscorelink=1) as unique_agree format=comma12.,
         sum(nlink ne 1 or nscorelink ne 1) as ambiguous_or_disagree format=comma12.
    from score_link_n;
quit;

proc sql;
  create table score_ok0 as
    select s.*
    from score_wci as s inner join score_link_n as n
      on s.cik10=n.cik10 and s.accession=n.accession
     and s.fdate=n.fdate and s.rdate=n.rdate
    where n.nlink=1 and n.nscorelink=1;
  create table score_funda0 as
    select s.*,f.datadate,f.pdate,f.fyear,f.fyr,f.sich,f.curcd,f.at,f.ib,
           f.oibdp,f.oiadp,f.spi,f.epspx,f.epsfx,f.ajex,f.ajp,f.ceq,f.lt,
           f.csho,f.prcc_f,f.nitems,f.nitems_nonzero,f.nitems_nometa,f.nitems_all
    from score_ok0 as s inner join funda as f
      on s.link_gvkey=f.gvkey and s.rdate=f.datadate
    where f.fyear between 2000 and 2017;
  create table score_funda_n as
    select link_gvkey as gvkey,rdate,count(*) as nrows,
           count(distinct accession) as naccessions
    from score_funda0
    group by link_gvkey,rdate;
  select count(*) as joined_score_funda_rows format=comma12.,
         count(distinct link_gvkey) as gvkeys format=comma12.
    from score_funda0;
  select sum(nrows>1) as multiple_score_rows format=comma12.,
         sum(naccessions>1) as multiple_accessions format=comma12.
    from score_funda_n;
quit;

/* The earliest original filing is used when multiple records share a
   report date. The review log counts those cases explicitly. */
proc sort data=score_funda0 out=score_funda_s;
  by link_gvkey rdate fdate form accession;
run;
data score_funda;
  set score_funda_s;
  by link_gvkey rdate;
  if first.rdate;
  if missing(sich) then delete;
  if (sich>=4400 and sich<=5000) or (sich>=6000 and sich<=6999) then delete;
run;

/* These are exact paths from assigned score keys, never directory searches. */
data file_manifest;
  set score_funda;
  length filename $1024 cikfile $12 qtrdir $8;
  cikfile=strip(put(input(strip(cik),best12.),best12.));
  qtrdir=cats('QTR',qtr(fdate));
  filename=cats(strip("&lmroot"),'/',strip(put(year(fdate),4.)),'/',
                qtrdir,'/',put(fdate,yymmddn8.),'_',strip(form),
                '_edgar_data_',strip(cikfile),'_',strip(accession),'.txt');
  rdate_text=put(rdate,yymmddn8.);
  keep cik accession form rdate_text totalWords filename;
  rename rdate_text=rdate;
run;
data _null_;
  file "data/filing_manifest.tsv" dsd dlm='09'x lrecl=4096;
  if _n_=1 then put 'cik' '09'x 'accession' '09'x 'form' '09'x
    'rdate' '09'x 'wrdswords' '09'x 'filename';
  set file_manifest;
  format totalWords best12.;
  put cik accession form rdate totalWords filename;
run;

filename textrec "data/text_receipt.txt";
data _null_;
  if fexist('textrec') then do;
    rc=fdelete('textrec');
    if rc ne 0 then do;
      put 'ERROR: Could not clear the prior text receipt.';
      abort abend;
    end;
  end;
run;
filename pytext pipe "python -B scripts/fog_text.py --run data/filing_manifest.tsv data/text_scores.tsv";
data _null_;
  infile pytext truncover;
  length line $200;
  input line $char200.;
  if substrn(strip(line),1,10)='TEXT_ERROR' then do;
    put 'ERROR: Python text helper failed: ' line;
    abort abend;
  end;
  if substrn(strip(line),1,12) ne 'TEXT_SUMMARY' then do;
    put 'ERROR: Python filing helper did not return its aggregate receipt.';
    abort abend;
  end;
  put 'FOG_TEXT_RECEIPT=' line;
run;
filename pytext clear;
data _null_;
  length line $300;
  fid=fopen('textrec','I');
  if fid<=0 then do;
    put 'ERROR: Python text helper receipt is absent.';
    abort abend;
  end;
  rc=fread(fid);
  if rc ne 0 then do;
    put 'ERROR: Python text helper receipt could not be read.';
    abort abend;
  end;
  rc=fget(fid,line,300);
  if substrn(strip(line),1,12) ne 'TEXT_SUMMARY' then do;
    put 'ERROR: Python text helper receipt is malformed.';
    abort abend;
  end;
  put 'FOG_TEXT_RECEIPT_CHECK=' line;
  rc=fclose(fid);
run;
filename textrec clear;

data text_scores;
  infile "data/text_scores.tsv" dlm='09'x dsd firstobs=2 truncover lrecl=4096;
  length cik $20 accession $20 rdate $8 state $2;
  input cik :$10. accession :$20. rdate :$8. file_ok header_ok state :$2.
        text_ok fog_text words sentences complex_words known_words word_ratio;
  rdate_num=input(rdate,yymmdd8.);
run;
proc sql;
  create table manifest_n as select count(*) as n from file_manifest;
  create table text_n as select count(*) as n from text_scores;
quit;
data text_card;
  merge manifest_n(rename=(n=manifest_rows)) text_n(rename=(n=text_rows));
run;
data _null_;
  set text_card;
  if manifest_rows ne text_rows then do;
    put 'ERROR: Filing manifest and text output row counts differ.'
        manifest_rows= text_rows=;
    abort abend;
  end;
  put 'TEXT_CARDINALITY_OK=' manifest_rows;
run;
proc sql;
  select count(*) as requested_headers format=comma12.,
         sum(file_ok) as exact_files_found format=comma12.,
         sum(header_ok) as exact_headers_valid format=comma12.,
         sum(header_ok=1 and not missing(state)) as incorporation_codes format=comma12.,
         sum(text_ok) as valid_text_sections format=comma12.,
         sum(word_ratio<0.5 and not missing(word_ratio)) as text_words_below_half format=comma12.,
         sum(word_ratio>1.5 and not missing(word_ratio)) as text_words_above_onehalf format=comma12.
    from text_scores;
  select median(word_ratio) as median_text_word_ratio,
         median(known_words/words) as median_cmu_coverage,
         median(fog_text) as median_direct_text_fog
    from text_scores where text_ok=1 and words>0;
quit;
filename pytest clear;

proc sql;
  create table scored0 as
    select s.*,t.state,t.text_ok,t.fog_text,t.words as text_words,
           t.sentences as text_sentences,t.complex_words as text_complex,
           t.known_words as text_known,t.word_ratio
    from score_funda as s left join text_scores as t
      on strip(s.cik)=strip(t.cik) and s.accession=t.accession
     and s.rdate=t.rdate_num;
quit;
data scored;
  set scored0;
  if not missing(state) then delaware=(upcase(state)='DE');
  else delaware=.;
  length score_measure $18;
  score_measure='WRDS item score';
run;

data ff48_map;
  infile "data/ff48_map.tsv" dlm='09'x firstobs=2 truncover lrecl=100;
  input sic_low sic_high ff48;
run;
proc sql;
  create table sic_cand as
    select distinct s.link_gvkey as gvkey,s.fyear,m.ff48
    from scored as s inner join ff48_map as m
      on s.sich between m.sic_low and m.sic_high;
  create table sic_n as
    select gvkey,fyear,count(distinct ff48) as nind
    from sic_cand group by gvkey,fyear;
  create table sic_unique as
    select c.gvkey,c.fyear,c.ff48
    from sic_cand as c inner join sic_n as n
      on c.gvkey=n.gvkey and c.fyear=n.fyear
    where n.nind=1;
  create table sic_need as
    select distinct link_gvkey as gvkey,fyear from scored;
  create table sic_audit as
    select n.gvkey,n.fyear,m.nind
    from sic_need as n left join sic_n as m
      on n.gvkey=m.gvkey and n.fyear=m.fyear;
  select count(*) as score_firmyears format=comma12.,
         sum(nind=1) as uniquely_mapped format=comma12.,
         sum(nind>1) as ambiguous_sic format=comma12.,
         sum(missing(nind)) as unmatched_sic format=comma12.
    from sic_audit;
  select ff48,count(*) as firmyears format=comma12.
    from sic_unique group by ff48 order by ff48;
quit;

/* Valid CCM links at fiscal year end; prefer primary links and retain only
   unambiguous GVKEY-PERMNO matches. */
data ccm0;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkprim linktype linkdt linkenddt);
  if linktype in ('LC','LU') and linkprim in ('P','C')
     and not missing(gvkey) and not missing(lpermno) and not missing(linkdt);
  lpriority=(linkprim ne 'P');
run;
proc sql;
  create table linkcand as
    select f.gvkey,f.fyear,f.datadate,c.lpermno as permno,c.linkprim,
           c.lpriority
    from funda as f inner join ccm0 as c
      on f.gvkey=c.gvkey and c.linkdt<=f.datadate
     and (missing(c.linkenddt) or c.linkenddt>=f.datadate)
    where f.fyear between 2000 and 2017;
  create table linkprio as
    select gvkey,fyear,min(lpriority) as bestprio
    from linkcand group by gvkey,fyear;
  create table linkbest0 as
    select c.*
    from linkcand as c inner join linkprio as p
      on c.gvkey=p.gvkey and c.fyear=p.fyear and c.lpriority=p.bestprio;
  create table linkn as
    select gvkey,fyear,count(distinct permno) as npermno
    from linkbest0 group by gvkey,fyear;
  create table link_fye as
    select distinct b.gvkey,b.fyear,b.datadate,b.permno,b.linkprim
    from linkbest0 as b inner join linkn as n
      on b.gvkey=n.gvkey and b.fyear=n.fyear
    where n.npermno=1;
  select count(*) as fye_links format=comma12.,
         sum(npermno ne 1) as ambiguous_fye_keys format=comma12.
    from linkn;
quit;

/* Full-history CRSP first dates define age. The monthly window ends at the
   fiscal-year-end month and must contain twelve observed returns. */
proc sql;
  create table crsp_first as
    select permno,min(date) as first_crsp format=date9.
    from crsp.msf group by permno;
  create table retvol0 as
    select l.gvkey,l.fyear,l.permno,count(m.ret) as nret,std(m.ret) as retvol
    from link_fye as l left join crsp.msf as m
      on l.permno=m.permno
     and m.date between intnx('month',l.datadate,-11,'b')
                    and intnx('month',l.datadate,0,'e')
    group by l.gvkey,l.fyear,l.permno;
  create table crsp_ctrl as
    select l.gvkey,l.fyear,l.permno,
           case when r.nret=12 then r.retvol else . end as retvol,
           case when f.first_crsp is not missing
             then year(l.datadate)-year(f.first_crsp) else . end as age
    from link_fye as l left join retvol0 as r
      on l.gvkey=r.gvkey and l.fyear=r.fyear and l.permno=r.permno
    left join crsp_first as f on l.permno=f.permno;
  select count(*) as crsp_linked format=comma12.,
         sum(not missing(retvol)) as full_12_month_returns format=comma12.,
         sum(not missing(age)) as age_support format=comma12.
    from crsp_ctrl;
quit;

data seg0;
  set seg.wrds_segmerged(keep=gvkey datadate srcdate stype sid);
  length sidtxt $40;
  sidtxt=strip(vvalue(sid));
  if datadate>='01jan2000'd and datadate<='31may2018'd and srcdate=datadate;
run;
proc sql;
  create table seg_raw as
    select gvkey,datadate,
      count(distinct case when upcase(stype)='BUSSEG'
                          then sidtxt else '' end) as nbseg_bus,
      count(distinct case when upcase(stype)='OPSEG'
                          then sidtxt else '' end) as nopseg,
      count(distinct case when upcase(stype)='GEOSEG'
                          then sidtxt else '' end) as ngseg,
      count(distinct case when upcase(stype) in ('BUSSEG','OPSEG')
                          then sidtxt else '' end) as nbseg_union
    from seg0 group by gvkey,datadate;
  create table seg_ctrl as
    select r.*,
      case when nbseg_bus>0 then nbseg_bus else nopseg end as nbseg,
      (nbseg_bus>0 and nopseg>0) as both_bus_op,
      (nbseg_bus=0 and nopseg>0) as opseg_only,
      (ngseg>0 and nbseg_bus=0 and nopseg>0) as geoseg_opseg_no_bus
    from seg_raw as r;
  create table seg_counts as
    select count(*) as segment_firmyears format=comma12.,
           sum(nbseg_bus>0) as busseg_firmyears format=comma12.,
           sum(nopseg>0) as opseg_firmyears format=comma12.,
           sum(ngseg>0) as geoseg_firmyears format=comma12.,
           sum(opseg_only) as opseg_only_firmyears format=comma12.,
           sum(both_bus_op) as busseg_opseg_firmyears format=comma12.,
           sum(geoseg_opseg_no_bus) as geoseg_opseg_no_bus format=comma12.,
           sum(nbseg_union>0) as business_support_union format=comma12.
    from seg_ctrl;
  select * from seg_counts;
quit;

/* Dated issuer CUSIP links for announced M&A and common-share SEOs. */
data secnames0;
  set crsp.dsenames(keep=permno namedt nameendt ncusip);
  length cusip6 $6;
  cusip6=substrn(compress(upcase(strip(vvalue(ncusip))),'- '),1,6);
  if lengthn(cusip6)=6 and not missing(permno) and not missing(namedt)
    and (missing(nameendt) or nameendt>='01jan1999'd)
    and namedt<='31may2018'd;
run;
data ccm_evt;
  set ccm0;
  if (missing(linkenddt) or linkenddt>='01jan1999'd)
    and linkdt<='31may2018'd;
run;

data ma0;
  set sdma.wrds_ma_details(keep=master_deal_no dateann acusip status);
  length dealkey $40 cusip6 $6 status_txt $80;
  dealkey=strip(vvalue(master_deal_no));
  cusip6=substrn(compress(upcase(strip(vvalue(acusip))),'- '),1,6);
  status_txt=strip(vvalue(status));
  if dateann>='01jan1999'd and dateann<='31may2018'd and lengthn(cusip6)=6
    and not missing(dealkey);
  complete=(index(upcase(status_txt),'COMPLETE')>0);
  event_id=cats('M',dealkey);
  event_date=dateann;
  keep event_id event_date cusip6 complete;
run;

data ni0;
  set sdni.wrds_ni_details(
    keep=master_deal_no master_deal_date cusip cusip9 ipo security
  );
  length dealkey $40 cusip6 $6 cusip9_6 $6 ipo_txt $12 sec_txt $100;
  dealkey=strip(vvalue(master_deal_no));
  cusip6=substrn(compress(upcase(strip(vvalue(cusip))),'- '),1,6);
  cusip9_6=substrn(compress(upcase(strip(vvalue(cusip9))),'- '),1,6);
  ipo_txt=upcase(strip(vvalue(ipo)));
  sec_txt=upcase(strip(vvalue(security)));
  if master_deal_date>='01jan1999'd and master_deal_date<='31may2018'd
    and not missing(dealkey);
  broad_no=(ipo_txt='NO');
  common_class=((index(sec_txt,'COMMON')>0 or index(sec_txt,'ORDINARY')>0
    or index(sec_txt,'ORD')>0)
    and index(sec_txt,'UNIT')=0 and index(sec_txt,'WARRANT')=0
    and index(sec_txt,'PREFERRED')=0 and index(sec_txt,'DEBT')=0
    and index(sec_txt,'BOND')=0 and index(sec_txt,'NOTE')=0);
  primary_seo=(broad_no and common_class and lengthn(cusip6)=6);
  cusip9_seo=(broad_no and common_class and lengthn(cusip9_6)=6);
  if lengthn(cusip6)=6 and lengthn(cusip9_6)=6 then
    cusip_stem_mismatch=(cusip6 ne cusip9_6);
  else cusip_stem_mismatch=.;
  event_date=master_deal_date;
  keep dealkey event_date cusip6 cusip9_6 ipo_txt sec_txt broad_no
       primary_seo cusip9_seo cusip_stem_mismatch;
run;
proc sql;
  select count(*) as dated_ni_records format=comma12.,
         sum(broad_no) as ipo_no_records format=comma12.,
         sum(primary_seo) as common_share_seo_records format=comma12.,
         sum(cusip_stem_mismatch=1) as cusip_stem_mismatches format=comma12.
    from ni0;
quit;

proc sql;
  create table ma_sec0 as
    select distinct e.event_id,e.event_date,e.complete,d.permno,c.gvkey,
           c.linkprim,c.lpriority
    from ma0 as e inner join secnames0 as d
      on e.cusip6=d.cusip6 and d.namedt<=e.event_date
     and (missing(d.nameendt) or d.nameendt>=e.event_date)
    inner join ccm_evt as c
      on d.permno=c.lpermno and c.linkdt<=e.event_date
     and (missing(c.linkenddt) or c.linkenddt>=e.event_date);
  create table ma_prio as
    select event_id,min(lpriority) as bestprio from ma_sec0 group by event_id;
  create table ma_best as
    select s.* from ma_sec0 as s inner join ma_prio as p
      on s.event_id=p.event_id and s.lpriority=p.bestprio;
  create table ma_mapn as
    select event_id,count(distinct gvkey) as ngvkey,max(complete) as complete
    from ma_best group by event_id;
  create table ma_event as
    select distinct b.event_id,b.event_date,b.gvkey,b.complete
    from ma_best as b inner join ma_mapn as n
      on b.event_id=n.event_id where n.ngvkey=1;

  create table ni_sec0 as
    select distinct e.dealkey,e.event_date,e.primary_seo,e.broad_no,
           d.permno,c.gvkey,c.linkprim,c.lpriority
    from ni0 as e inner join secnames0 as d
      on e.cusip6=d.cusip6 and e.primary_seo=1 and d.namedt<=e.event_date
     and (missing(d.nameendt) or d.nameendt>=e.event_date)
    inner join ccm_evt as c
      on d.permno=c.lpermno and c.linkdt<=e.event_date
     and (missing(c.linkenddt) or c.linkenddt>=e.event_date);
  create table ni_prio as
    select dealkey,min(lpriority) as bestprio from ni_sec0 group by dealkey;
  create table ni_best as
    select s.* from ni_sec0 as s inner join ni_prio as p
      on s.dealkey=p.dealkey and s.lpriority=p.bestprio;
  create table ni_mapn as
    select dealkey,count(distinct gvkey) as ngvkey,
           max(broad_no) as broad_no,max(primary_seo) as primary_seo
    from ni_best group by dealkey;
  create table ni_event as
    select distinct b.dealkey,b.event_date,b.gvkey,b.broad_no,b.primary_seo
    from ni_best as b inner join ni_mapn as n
      on b.dealkey=n.dealkey where n.ngvkey=1;

  create table ni_broad0 as
    select distinct e.dealkey,e.event_date,d.permno,c.gvkey,c.linkprim,c.lpriority
    from ni0 as e inner join secnames0 as d
      on e.cusip6=d.cusip6 and e.broad_no=1 and d.namedt<=e.event_date
     and (missing(d.nameendt) or d.nameendt>=e.event_date)
    inner join ccm_evt as c
      on d.permno=c.lpermno and c.linkdt<=e.event_date
     and (missing(c.linkenddt) or c.linkenddt>=e.event_date);
  create table ni_bprio as
    select dealkey,min(lpriority) as bestprio from ni_broad0 group by dealkey;
  create table ni_bbest as
    select s.* from ni_broad0 as s inner join ni_bprio as p
      on s.dealkey=p.dealkey and s.lpriority=p.bestprio;
  create table ni_bmapn as
    select dealkey,count(distinct gvkey) as ngvkey
    from ni_bbest group by dealkey;
  create table ni_event_broad as
    select distinct b.dealkey,b.event_date,b.gvkey
    from ni_bbest as b inner join ni_bmapn as n
      on b.dealkey=n.dealkey where n.ngvkey=1;

  select count(*) as mapped_ma_deals format=comma12.,
         sum(complete) as mapped_completed_ma format=comma12.
    from ma_event;
  select count(*) as mapped_common_share_seos format=comma12.
    from ni_event;
  select count(*) as mapped_broad_ipo_no format=comma12.
    from ni_event_broad;
quit;

proc sql;
  create table ma_fy as
    select distinct f.gvkey,f.fyear,e.event_id,e.complete
    from ratios as f inner join ma_event as e
      on e.gvkey=f.gvkey and not missing(f.prevdate)
     and e.event_date<=f.datadate and e.event_date>f.prevdate
    where f.fyear between 2000 and 2017;
  create table ma_flags as
    select gvkey,fyear,1 as ma,max(complete) as ma_completed
    from ma_fy group by gvkey,fyear;
  create table ni_fy as
    select distinct f.gvkey,f.fyear,e.dealkey,e.broad_no,e.primary_seo
    from ratios as f inner join ni_event as e
      on e.gvkey=f.gvkey and not missing(f.prevdate)
     and e.event_date<=f.datadate and e.event_date>f.prevdate
    where f.fyear between 2000 and 2017;
  create table ni_flags as
    select distinct gvkey,fyear,1 as seo from ni_fy;
  create table ni_broad_fy as
    select distinct f.gvkey,f.fyear,e.dealkey
    from ratios as f inner join ni_event_broad as e
      on e.gvkey=f.gvkey and not missing(f.prevdate)
     and e.event_date<=f.datadate and e.event_date>f.prevdate
    where f.fyear between 2000 and 2017;
  create table ni_broad_flags as
    select distinct gvkey,fyear,1 as seo_broad
    from ni_broad_fy;
  create table issuer_support as
    select distinct l.gvkey,l.fyear
    from link_fye as l inner join secnames0 as d
      on l.permno=d.permno and d.namedt<=l.datadate
     and (missing(d.nameendt) or d.nameendt>=l.datadate);
  select count(*) as issuer_supported_firmyears format=comma12.,
         count(distinct gvkey) as issuer_supported_firms format=comma12.
    from issuer_support;
  create table ma_rows as select count(*) as n_ma_rows from ma_flags;
  create table ma_keys0 as select distinct gvkey,fyear from ma_flags;
  create table ma_keys as select count(*) as n_ma_keys from ma_keys0;
  create table ni_rows as select count(*) as n_ni_rows from ni_flags;
  create table ni_keys0 as select distinct gvkey,fyear from ni_flags;
  create table ni_keys as select count(*) as n_ni_keys from ni_keys0;
  create table broad_rows as select count(*) as n_broad_rows from ni_broad_flags;
  create table broad_keys0 as select distinct gvkey,fyear from ni_broad_flags;
  create table broad_keys as select count(*) as n_broad_keys from broad_keys0;
quit;
data _null_;
  merge ma_rows ma_keys ni_rows ni_keys broad_rows broad_keys;
  if n_ma_rows ne n_ma_keys or n_ni_rows ne n_ni_keys or
     n_broad_rows ne n_broad_keys then do;
    put 'ERROR: Event flags contain duplicate firm-year keys.';
    abort abend;
  end;
  put 'EVENT_FLAG_KEYS_OK=' n_ma_rows= n_ni_rows= n_broad_rows=;
run;

proc sql;
  create table main0 as
    select s.*,e.delta_cents,e.delta_fx_cents,e.delta_adj_cents,
           e.delta_adjpay_cents,e.mbe1,e.mbe2,e.mbe3,e.negchg,
           e.mbe_fx1,e.mbe_fx2,e.mbe_fx3,e.negchg_fx,
           e.mbe_adj1,e.mbe_adj2,e.mbe_adj3,e.negchg_adj,
           e.mbe_adjpay1,e.mbe_adjpay2,e.mbe_adjpay3,e.negchg_adjpay,
           r.prev_at,r.earn,r.earn_oibdp,r.earn_oiadp,r.earn_end,
           v.nearn,v.noibdp,v.noiadp,v.nyears,
           v.earnvol,v.earnvol_oibdp,v.earnvol_oiadp,
           g.nbseg,g.nbseg_bus,g.nopseg,g.nbseg_union,g.ngseg,
           c.permno,c.retvol,c.age,
           case when not missing(m.ma) then 1
                when not missing(i.gvkey) and not missing(r.prevdate) then 0
                else . end as ma,
           case when m.ma_completed=1 then 1
                when not missing(i.gvkey) and not missing(r.prevdate) then 0
                else . end as ma_completed,
           case when not missing(n.seo) then 1
                when not missing(i.gvkey) and not missing(r.prevdate) then 0
                else . end as seo,
           case when not missing(b.seo_broad) then 1
                when not missing(i.gvkey) and not missing(r.prevdate) then 0
                else . end as seo_broad,
           f.ff48
    from scored as s
    left join epspairs as e
      on s.link_gvkey=e.gvkey and s.fyear=e.fyear
    left join ratios as r
      on s.link_gvkey=r.gvkey and s.fyear=r.fyear
    left join earnvol0 as v
      on s.link_gvkey=v.gvkey and s.fyear=v.fyear
    left join seg_ctrl as g
      on s.link_gvkey=g.gvkey and s.datadate=g.datadate
    left join crsp_ctrl as c
      on s.link_gvkey=c.gvkey and s.fyear=c.fyear
    left join ma_flags as m
      on s.link_gvkey=m.gvkey and s.fyear=m.fyear
    left join ni_flags as n
      on s.link_gvkey=n.gvkey and s.fyear=n.fyear
    left join ni_broad_flags as b
      on s.link_gvkey=b.gvkey and s.fyear=b.fyear
    left join issuer_support as i
      on s.link_gvkey=i.gvkey and s.fyear=i.fyear
    left join sic_unique as f
      on s.link_gvkey=f.gvkey and s.fyear=f.fyear;
quit;

data main1;
  set main0;
  if not missing(prcc_f) and not missing(csho) and abs(prcc_f*csho)>0
    then size=log(abs(prcc_f*csho)); else size=.;
  if at>0 and nmiss(prcc_f,csho,lt)=0
    then mtb=(abs(prcc_f*csho)+lt)/at; else mtb=.;
  if not missing(earn) then loss=(earn<0); else loss=.;
  if not missing(earn_oibdp) then loss_oibdp=(earn_oibdp<0); else loss_oibdp=.;
  if not missing(earn_oiadp) then loss_oiadp=(earn_oiadp<0); else loss_oiadp=.;
  if not missing(earn_end) then loss_end=(earn_end<0); else loss_end=.;
  if at>0 and not missing(spi) then specitems=spi/at; else specitems=.;
  if not missing(nbseg) and nbseg>0 then nbseg_log=log(nbseg); else nbseg_log=.;
  if not missing(nbseg_union) and nbseg_union>0
    then nbseg_union_log=log(nbseg_union); else nbseg_union_log=.;
  if not missing(ngseg) and ngseg>0 then ngseg_log=log(ngseg); else ngseg_log=.;
  if nearn ne 5 or nyears ne 5 then earnvol=.;
  if noibdp ne 5 or nyears ne 5 then earnvol_oibdp=.;
  if noiadp ne 5 or nyears ne 5 then earnvol_oiadp=.;
  nitems_primary=nitems;
  nitems_alt=nitems_nonzero;
  base_complete=(nmiss(Fog,mbe1,mbe2,mbe3,negchg,earn,loss,size,mtb,
    age,specitems,earnvol,retvol,nbseg_log,ngseg_log,nitems_primary,ma,seo,
    delaware,ff48,fyear)=0);
  wrds_words=totalWords;
  text_common=(base_complete=1 and text_ok=1 and not missing(fog_text));
  text_reliable=(text_common=1 and not missing(word_ratio) and
    word_ratio>=0.8 and word_ratio<=1.2);
  variant_common=(text_common=1 and nmiss(mbe_fx1,mbe_fx2,mbe_fx3,
    negchg_fx,mbe_adj1,mbe_adj2,mbe_adj3,negchg_adj,mbe_adjpay1,
    mbe_adjpay2,mbe_adjpay3,negchg_adjpay,earn_oibdp,earn_oiadp,earn_end,
    loss_oibdp,loss_oiadp,loss_end,earnvol_oibdp,earnvol_oiadp,nitems_alt,
    nitems_nometa,nitems_all,nbseg_union_log,ma_completed,seo_broad)=0);
run;
proc sql;
  create table main_nrows as select count(*) as n_main_rows from main1;
  create table main_keys0 as select distinct link_gvkey,fyear from main1;
  create table main_nkeys as select count(*) as n_main_keys from main_keys0;
  create table main_missing_keys as
    select sum(missing(link_gvkey) or missing(fyear)) as n_missing_keys from main1;
quit;
data _null_;
  merge main_nrows main_nkeys main_missing_keys;
  if n_main_rows ne n_main_keys or n_missing_keys>0 then do;
    put 'ERROR: Regression handoff has duplicate or missing linked firm-year keys.';
    abort abend;
  end;
  put 'MAIN_KEY_COUNT_OK=' n_main_rows= n_main_keys= n_missing_keys=;
run;
proc sql;
  create table build_counts as
    select count(*) as score_firmyears,
           sum(not missing(Fog)) as score_observations,
           sum(base_complete) as baseline_complete,
           sum(text_common) as paired_text_sample,
           sum(text_reliable) as paired_reliable_sample,
           sum(variant_common) as variant_common_sample,
           sum(text_ok) as valid_direct_text
    from main1;
  select * from build_counts;
  create table year_counts as
    select fyear,count(*) as score_rows,
           sum(base_complete) as baseline_complete,
           sum(text_common) as paired_text_sample,
           sum(text_reliable) as paired_reliable_sample,
           sum(variant_common) as variant_common_sample
    from main1 group by fyear order by fyear;
  select * from year_counts;
  select count(distinct ff48) as baseline_clusters
    from main1 where base_complete=1;
  select count(distinct ff48) as paired_text_clusters
    from main1 where text_common=1;
  select count(distinct ff48) as paired_reliable_clusters
    from main1 where text_reliable=1;
  select min(word_ratio) as min_word_ratio,
         median(word_ratio) as median_word_ratio,
         max(word_ratio) as max_word_ratio,
         sum(word_ratio<0.5 and not missing(word_ratio)) as ratio_below_half,
         sum(word_ratio>1.5 and not missing(word_ratio)) as ratio_above_onehalf,
         median(text_known/text_words) as median_cmu_coverage,
         median(fog_text) as median_direct_fog
    from main1 where text_ok=1 and text_words>0;
  select count(*) as all_score_rows format=comma12. from main1;
quit;

data out.reg;
  set main1(keep=link_gvkey fyear datadate Fog text_ok fog_text text_words
    wrds_words text_reliable text_sentences text_complex text_known word_ratio delta_cents
    delta_fx_cents delta_adj_cents delta_adjpay_cents mbe1 mbe2 mbe3 negchg
    mbe_fx1 mbe_fx2 mbe_fx3 negchg_fx mbe_adj1 mbe_adj2 mbe_adj3 negchg_adj
    mbe_adjpay1 mbe_adjpay2 mbe_adjpay3 negchg_adjpay earn earn_oibdp
    earn_oiadp earn_end loss loss_oibdp loss_oiadp loss_end size mtb age
    specitems earnvol earnvol_oibdp earnvol_oiadp retvol nbseg_log nbseg_union_log ngseg_log
    nitems_primary nitems_alt nitems_nometa nitems_all ma ma_completed seo
    seo_broad delaware ff48 base_complete text_common variant_common);
  gvkey=link_gvkey;
  label gvkey='Date-valid CIK-to-GVKEY link';
run;
run;
