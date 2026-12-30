options errorabend nodate nonumber ls=150 ps=70;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
%let lmroot=%sysget(ACCTREPL_LM10X);
%let rawroot=%sysget(ACCTREPL_SEC_RAW);
%let tab1=%sysget(ACCTREPL_INPUT_3);

libname comp "&sasroot/comp/d_na" access=readonly;
libname sec "&sasroot/sec" access=readonly;
libname outreg 'data/multinational';
libname outalt 'data/multinational_alt';

filename pysmoke pipe 'python -B scripts/parse_exhibits.py --smoke 2>&1';
data _null_;
  infile pysmoke lrecl=200 truncover;
  input line $char200.;
  if _n_=1 then do;
    if strip(line) ne 'PYTHON_PIPE_OK' then do;
      putlog 'ERROR: Python smoke test through the SAS pipe failed.' line;
      abort cancel;
    end;
    putlog 'Python pipe smoke test passed.';
  end;
run;
filename pysmoke clear;

data work.funda0;
  set comp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt at cik fic curcd
    txfed txs txfo txt txdi pi pidom pifo tlcf xad xrd dltt
    where=(fyear between 1995 and 2012 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if missing(gvkey) or missing(fyear) or missing(datadate) then delete;
  if missing(cik) or notdigit(strip(cik)) ne 0 then delete;
  ciknum=input(strip(cik),best32.);
  if missing(ciknum) or ciknum<=0 then delete;
  if fic ne 'USA' or at<10 or strip(curcd) ne 'USD' then delete;
  cik10=put(ciknum,z10.);
  length txww0 txfed0 8;
  txww0=.;
  if nmiss(txt,txdi)=0 then txww0=txt-txdi;
  txfed0=.;
  if not missing(txfed) then do;
    txs0=0;
    if not missing(txs) then txs0=txs;
    txfed0=txfed+txs0;
  end;
  label txww0='Worldwide current tax expense before asset scaling'
        txfed0='Federal plus state current tax expense before asset scaling';
run;

data work.laghist;
  set comp.funda(keep=gvkey fyear indfmt consol popsrc datafmt fic curcd tlcf
    where=(fyear between 1994 and 2011 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if fic='USA' and strip(curcd)='USD' and not missing(gvkey) then do;
    prior_fyear=fyear;
    keep gvkey prior_fyear tlcf;
    output;
  end;
run;

proc sql;
  create table work.finraw as
  select a.*, b.tlcf as lag_tlcf
  from work.funda0 as a left join work.laghist as b
    on a.gvkey=b.gvkey and b.prior_fyear=a.fyear-1;
  create table work.fin_dups as
  select a.gvkey, a.fyear, count(*) as nrows
  from work.finraw as a group by a.gvkey, a.fyear;
  create table work.unique_fin as
  select a.* from work.finraw as a inner join work.fin_dups as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and b.nrows=1;
quit;

data work.tax1;
  set work.unique_fin;
  txww=txww0; txfed1=txfed0; txfo1=txfo;
  pi1=pi; pidom1=pidom; pifo1=pifo;
  txww3=txww0; txfed3=txfed0; txfo3=txfo;
  pi3=pi; pidom3=pidom; pifo3=pifo;
  direct6=(nmiss(txww0,txfed0,txfo,pi,pidom,pifo)=0);
  txdisc=.; pidisc=.;
  if direct6=1 then do;
    txdisc=abs(txww0-txfed0-txfo);
    pidisc=abs(pi-pidom-pifo);
  end;
  r4_trigger=0; r4_overwrite=0; r9_trigger=0;

  if missing(txfo1) and nmiss(txfed1,txww)=0 and txfed1=txww then txfo1=0;
  if missing(txfo1) and nmiss(pi1,pidom1)=0 and pi1=pidom1 then txfo1=0;
  if missing(pifo1) and nmiss(pi1,pidom1)=0 and pi1=pidom1 then pifo1=0;
  if missing(pifo1) and nmiss(txfed1,txww)=0 and txfed1=txww then do;
    r4_trigger=1;
    r4_overwrite=(not missing(txfo1) and txfo1 ne 0);
    txfo1=0;
  end;
  if missing(pifo1) and nmiss(pi1,pidom1)=0 then pifo1=pi1-pidom1;
  if missing(pidom1) and nmiss(pi1,pifo1)=0 then pidom1=pi1-pifo1;
  if missing(pi1) and nmiss(pidom1,pifo1)=0 then pi1=pidom1+pifo1;
  if missing(txfed1) and nmiss(txfo1,txww)=0 then txfed1=txww-txfo1;
  if missing(txfo1) and nmiss(txfed1,txww)=0 then do;
    r9_trigger=1;
    /* Printed Rule 9 is self-referential; the resulting TXFO stays missing. */
    txfo1=.;
  end;
  if missing(txww) and nmiss(txfed1,txfo1)=0 then txww=txfed1+txfo1;

  if missing(txfo3) and nmiss(txfed3,txww3)=0 and txfed3=txww3 then txfo3=0;
  if missing(txfo3) and nmiss(pi3,pidom3)=0 and pi3=pidom3 then txfo3=0;
  if missing(pifo3) and nmiss(pi3,pidom3)=0 and pi3=pidom3 then pifo3=0;
  if missing(pifo3) and nmiss(txfed3,txww3)=0 and txfed3=txww3 then pifo3=0;
  if missing(pifo3) and nmiss(pi3,pidom3)=0 then pifo3=pi3-pidom3;
  if missing(pidom3) and nmiss(pi3,pifo3)=0 then pidom3=pi3-pifo3;
  if missing(pi3) and nmiss(pidom3,pifo3)=0 then pi3=pidom3+pifo3;
  if missing(txfed3) and nmiss(txfo3,txww3)=0 then txfed3=txww3-txfo3;
  if missing(txfo3) and nmiss(txfed3,txww3)=0 then txfo3=txww3-txfed3;
  if missing(txww3) and nmiss(txfed3,txfo3)=0 then txww3=txfed3+txfo3;

  tax1_complete=(nmiss(txww,txfed1,txfo1,pi1,pidom1,pifo1)=0);
  tax3_complete=(nmiss(txww3,txfed3,txfo3,pi3,pidom3,pifo3)=0);
  multi1=(tax1_complete and (txfo1 ne 0 or pifo1 ne 0));
  multi3=(tax3_complete and (txfo3 ne 0 or pifo3 ne 0));
  nol=0; if not missing(lag_tlcf) then nol=(lag_tlcf>0);
  nol_obs=.; if not missing(lag_tlcf) then nol_obs=(lag_tlcf>0);
  xad0=0; if not missing(xad) then xad0=xad;
  xrd0=0; if not missing(xrd) then xrd0=xrd;
  dltt0=0; if not missing(dltt) then dltt0=dltt;
  if at>0 then do;
    txww_at=txww/at; txfed_at=txfed1/at; txfo_at=txfo1/at;
    txww3_at=txww3/at; txfed3_at=txfed3/at; txfo3_at=txfo3/at;
    pi_at=pi1/at; pidom_at=pidom1/at; pifo_at=pifo1/at;
    pi3_at=pi3/at; pidom3_at=pidom3/at; pifo3_at=pifo3/at;
    xad_at=xad0/at; xrd_at=xrd0/at; dltt_at=dltt0/at;
    lnat=log(at);
  end;
run;

proc sql;
  create table work.finkeys as
  select a.*, put(input(strip(a.cik),best32.),z10.) as ck length=10, a.datadate as rdate
  from work.tax1 as a where a.multi1=1 or a.multi3=1;
  create table work.ckcount as
  select a.ck, a.rdate, count(*) as nkey
  from work.finkeys as a group by a.ck, a.rdate;
  create table work.finkeys_u as
  select a.* from work.finkeys as a inner join work.ckcount as b
    on a.ck=b.ck and a.rdate=b.rdate and b.nkey=1;
  create table work.keylist as select distinct a.ck, a.rdate from work.finkeys_u as a;
quit;

data work.ex21;
  length ck $10;
  if _n_=1 then do;
    if 0 then set work.keylist;
    declare hash h(dataset:'work.keylist');
    h.definekey('ck','rdate'); h.definedone();
    retain exreg; exreg=prxparse('/^EX[ -]?21(?![0-9])/i');
  end;
  set sec.exhibits(keep=cik accession rdate fdate form type removed fsize sequence
    where=(fdate between '01jan1995'd and '31dec2014'd and form in ('10-K','10-K405') and removed='N'));
  if missing(cik) or notdigit(strip(cik)) ne 0 or missing(rdate) or missing(fdate) then delete;
  if fdate<=rdate or fdate-rdate>365 or missing(accession) then delete;
  ck=put(input(strip(cik),best32.),z10.);
  if h.check() ne 0 or prxmatch(exreg,strip(type))=0 then delete;
  keep ck rdate fdate accession form fsize;
run;

proc sql;
  create table work.filekeys as
  select a.ck, a.rdate, a.accession, min(a.form) as form length=8,
         min(a.fdate) as fdate format=yymmdd10., max(a.fsize) as fsize,
         count(*) as nex21
  from work.ex21 as a group by a.ck, a.rdate, a.accession;
  create table work.filecounts as
  select a.ck, a.rdate, count(*) as naccessions
  from work.filekeys as a group by a.ck, a.rdate;
  create table work.link0 as
  select a.*, coalesce(b.naccessions,0) as naccessions,
         c.accession, c.form, c.fdate, c.fsize, c.nex21
  from work.finkeys_u as a left join work.filecounts as b
    on a.ck=b.ck and a.rdate=b.rdate
  left join work.filekeys as c
    on a.ck=c.ck and a.rdate=c.rdate and b.naccessions=1;
quit;

data work.manifest0;
  set work.link0;
  if naccessions ne 1 then delete;
  length lm_path raw_path $1200 form_c $8 acc_nodash $20;
  ciknum=input(ck,best32.);
  form_c=strip(form);
  acc_nodash=compress(strip(accession),'-');
  quarter=ceil(month(fdate)/3);
  lm_path=cats(strip(symget('lmroot')),'/',put(year(fdate),4.),'/QTR',quarter,'/',
    put(fdate,yymmddn8.),'_',strip(form_c),'_edgar_data_',strip(put(ciknum,best32.)),'_',strip(accession),'.txt');
  raw_path=cats(strip(symget('rawroot')),'/',strip(put(ciknum,best32.)),'/',
    strip(acc_nodash),'/',strip(accession),'.txt');
  fykey=put(fyear,z4.);
  sortkey=put(md5(cats('PILOT_EX21_20261227',strip(accession))),hex32.);
run;

proc sort data=work.manifest0 out=work.pilotsort;
  by fyear sortkey;
run;
data work.pilot_manifest;
  set work.pilotsort;
  by fyear;
  if first.fyear;
run;

filename pilottsv 'data/manifest_pilot.tsv' encoding='utf-8' lrecl=4096;
data _null_;
  set work.pilot_manifest;
  file pilottsv dlm='09'x dsd lrecl=4096;
  format fyear z4. rdate yymmddn8. fsize best16.;
  if _n_=1 then put 'gvkey' '09'x 'fyear' '09'x 'cik10' '09'x 'accession' '09'x 'form' '09'x 'rdate' '09'x 'fsize' '09'x 'lm_path' '09'x 'raw_path';
  put gvkey fyear ck accession form rdate fsize lm_path raw_path;
run;
filename pilottsv clear;

filename py_pilot pipe "python -B scripts/parse_exhibits.py --manifest data/manifest_pilot.tsv --table1 ""&tab1"" --output data/exhibit_flags_pilot.tsv 2>&1";
data _null_;
  infile py_pilot lrecl=500 truncover;
  input line $char500.;
  putlog line;
run;
filename py_pilot clear;

data work.pilot_flags;
  infile 'data/exhibit_flags_pilot.tsv' dlm='09'x dsd firstobs=2 truncover lrecl=4096;
  length gvkey $6 fyear 8 cik10 $10 accession $20 rdate $8 text_ok 8 text_status $24 source $8;
  input gvkey $ fyear cik10 $ accession $ rdate $ text_ok text_status $ source $ haven_lit haven_broad nlisted_lit nlisted_broad nj_hits crossline_hits;
run;
proc sql noprint;
  select count(*), count(distinct fyear), sum(text_ok=1)
    into :npilot, :nyearpilot, :nusablepilot from work.pilot_flags;
quit;
data _null_;
  if input(symget('npilot'),best32.) ne 18 or input(symget('nyearpilot'),best32.) ne 18 or input(symget('nusablepilot'),best32.)=0 then do;
    putlog 'ERROR: Bounded annual Exhibit 21 pilot gate failed.';
    abort cancel;
  end;
  putlog 'Bounded annual Exhibit 21 pilot passed: ' "&npilot" ' indexed rows; ' "&nusablepilot" ' usable texts.';
run;

filename fulltsv 'data/manifest.tsv' encoding='utf-8' lrecl=4096;
data _null_;
  set work.manifest0;
  file fulltsv dlm='09'x dsd lrecl=4096;
  format fyear z4. rdate yymmddn8. fsize best16.;
  if _n_=1 then put 'gvkey' '09'x 'fyear' '09'x 'cik10' '09'x 'accession' '09'x 'form' '09'x 'rdate' '09'x 'fsize' '09'x 'lm_path' '09'x 'raw_path';
  put gvkey fyear ck accession form rdate fsize lm_path raw_path;
run;
filename fulltsv clear;

filename py_full pipe "python -B scripts/parse_exhibits.py --manifest data/manifest.tsv --table1 ""&tab1"" --output data/exhibit_flags.tsv 2>&1";
data _null_;
  infile py_full lrecl=500 truncover;
  input line $char500.;
  putlog line;
run;
filename py_full clear;

data work.exhibit_flags;
  infile 'data/exhibit_flags.tsv' dlm='09'x dsd firstobs=2 truncover lrecl=4096;
  length gvkey $6 fyear 8 cik10 $10 accession $20 rdate $8 text_ok 8 text_status $24 source $8;
  input gvkey $ fyear cik10 $ accession $ rdate $ text_ok text_status $ source $ haven_lit haven_broad nlisted_lit nlisted_broad nj_hits crossline_hits;
run;

proc sql;
  create table work.all_flags as
  select a.*, b.text_ok, b.text_status, b.source, b.haven_lit, b.haven_broad,
         b.nlisted_lit, b.nlisted_broad, b.nj_hits, b.crossline_hits
  from work.link0 as a left join work.exhibit_flags as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.ck=b.cik10
       and a.accession=b.accession and a.rdate=input(b.rdate,yymmdd8.);
  create table work.firm_haven1 as
  select a.gvkey, count(*) as eligible_years,
         sum(a.text_ok=1) as usable_years,
         sum(a.text_ok ne 1) as unavailable_years,
         sum(a.text_ok=1 and a.haven_broad=1) as broad_positive_years,
         sum(a.text_ok=1 and a.haven_lit=1) as literal_positive_years
  from work.all_flags as a where a.multi1=1 group by a.gvkey;
  create table work.firm_haven3 as
  select a.gvkey, count(*) as eligible_years3,
         sum(a.text_ok=1) as usable_years3,
         sum(a.text_ok ne 1) as unavailable_years3,
         sum(a.text_ok=1 and a.haven_broad=1) as broad_positive_years3,
         sum(a.text_ok=1 and a.haven_lit=1) as literal_positive_years3
  from work.all_flags as a where a.multi3=1 group by a.gvkey;
quit;

data work.firm_haven1;
  set work.firm_haven1;
  havenfirm=.; havenfirml=.;
  if broad_positive_years>0 then havenfirm=1;
  else if unavailable_years=0 then havenfirm=0;
  if literal_positive_years>0 then havenfirml=1;
  else if unavailable_years=0 then havenfirml=0;
run;
data work.firm_haven3;
  set work.firm_haven3;
  havenfirm3=.; havenfirml3=.;
  if broad_positive_years3>0 then havenfirm3=1;
  else if unavailable_years3=0 then havenfirm3=0;
  if literal_positive_years3>0 then havenfirml3=1;
  else if unavailable_years3=0 then havenfirml3=0;
run;

proc sql;
  create table work.joined as
  select a.*, b.eligible_years, b.usable_years, b.unavailable_years,
         b.broad_positive_years, b.literal_positive_years, b.havenfirm, b.havenfirml,
         c.eligible_years3, c.usable_years3, c.unavailable_years3,
         c.broad_positive_years3, c.literal_positive_years3, c.havenfirm3, c.havenfirml3
  from work.all_flags as a left join work.firm_haven1 as b on a.gvkey=b.gvkey
  left join work.firm_haven3 as c on a.gvkey=c.gvkey;
quit;

data work.model_sample;
  set work.joined;
  if multi1 ne 1 or text_ok ne 1 then delete;
  if nmiss(txww_at,txfed_at,txfo_at,pi_at,pidom_at,pifo_at,lnat,dltt_at,xad_at,xrd_at,
           haven_broad,havenfirm,nol)=0;
  haveyear=haven_broad; haveyearl=haven_lit;
  textusable=text_ok;
  pifo_sign=(pifo1>0); pidom_sign=(pidom1>0); pi_sign=(pi1>0);
  tax3common=(tax3_complete=1 and multi3=1);
  directcommon=(direct6=1 and (txfo ne 0 or pifo ne 0));
  haven_both=(not missing(havenfirm) and not missing(havenfirml));
  if missing(lag_tlcf) then nol_obs=.;
  label txww_at='TXWW divided by assets' txfed_at='TXFED divided by assets'
        txfo_at='TXFO divided by assets' pi_at='PI divided by assets'
        pidom_at='PIDOM divided by assets' pifo_at='PIFO divided by assets'
        haveyear='Broad Table 1 haven match' haveyearl='Literal Table 1 haven match'
        havenfirm='Broad haven firm indicator' havenfirml='Literal haven firm indicator'
        nol='Missing lagged TLCF coded zero' nol_obs='NOL using observed lagged TLCF';
  keep gvkey fyear at txww_at txfed_at txfo_at txww3_at txfed3_at txfo3_at
       pi_at pidom_at pifo_at pi3_at pidom3_at pifo3_at pi1 pidom1 pifo1
       pi_sign pidom_sign pifo_sign haveyear haveyearl havenfirm havenfirml
       havenfirm3 havenfirml3
       nol nol_obs lnat dltt_at xad_at xrd_at textusable tax3common directcommon haven_both
       eligible_years usable_years unavailable_years broad_positive_years literal_positive_years
       nlisted_lit nlisted_broad nj_hits crossline_hits;
run;

data work.model_altfull;
  set work.joined;
  if multi3 ne 1 or text_ok ne 1 then delete;
  if nmiss(txww3_at,txfed3_at,txfo3_at,pi3_at,pidom3_at,pifo3_at,
           lnat,dltt_at,xad_at,xrd_at,haven_broad,havenfirm3,nol)=0;
  txww_at=txww3_at; txfed_at=txfed3_at; txfo_at=txfo3_at;
  pi_at=pi3_at; pidom_at=pidom3_at; pifo_at=pifo3_at;
  haveyear=haven_broad; haveyearl=haven_lit;
  havenfirm=havenfirm3; havenfirml=havenfirml3;
  textusable=text_ok;
  pi_sign=(pi3>0); pidom_sign=(pidom3>0); pifo_sign=(pifo3>0);
  tax3common=1;
  directcommon=(direct6=1 and (txfo ne 0 or pifo ne 0));
  haven_both=(not missing(havenfirm) and not missing(havenfirml));
  if missing(lag_tlcf) then nol_obs=.;
  keep gvkey fyear at txww_at txfed_at txfo_at pi_at pidom_at pifo_at
       pi3 pidom3 pifo3 pi_sign pidom_sign pifo_sign haveyear haveyearl
       havenfirm havenfirml nol nol_obs lnat dltt_at xad_at xrd_at textusable
       tax3common directcommon haven_both eligible_years3 usable_years3
       unavailable_years3 broad_positive_years3 literal_positive_years3
       nlisted_lit nlisted_broad nj_hits crossline_hits;
run;

proc sql;
  title 'Financial and link attrition (aggregate only)';
  select count(*) as all_funda_keys,
         sum(direct6=1) as directly_observed_six,
         sum(tax1_complete=1) as literal_rules_complete,
         sum(r4_trigger=1) as literal_rule4_triggers,
         sum(r4_overwrite=1) as literal_rule4_nonzero_overwrites,
         sum(r9_trigger=1) as literal_rule9_triggers,
         sum(txdisc>0.0010001) as direct_tax_identity_discrepancy,
         sum(pidisc>0.0010001) as direct_pi_id_disc,
         sum(multi1=1) as literal_multinational,
         sum(multi3=1) as corrected_multinational,
         sum(multi1=1 and multi3=1) as both_rule_methods,
         sum(multi1=1 and multi3=0) as literal_only_keys,
         sum(multi1=0 and multi3=1) as corrected_only_keys
  from work.tax1;
  select count(*) as candidate_keys, sum(naccessions=0) as no_accession,
         sum(naccessions>1) as multiple_accession, sum(naccessions=1) as one_accession
  from work.link0;
  select count(*) as linked_keys, sum(text_ok=1) as text_usable,
         sum(text_status='identity_mismatch') as identity_mismatch,
         sum(text_status='unreadable') as unreadable, sum(text_status='missing') as body_missing,
         sum(text_status='explicit_none') as explicit_none_bodies,
         sum(source='raw') as raw_fallback, sum(source='lm') as lm_text,
         sum(haven_broad=1) as broad_haven, sum(haven_lit=1) as literal_haven,
         sum(nj_hits) as new_jersey_mentions, sum(crossline_hits) as crossline_mentions
  from work.joined where naccessions=1;
  select sum(multi1=1) as baseline_financial_keys,
         sum(multi1=1 and text_ok=1 and not missing(havenfirm)) as broad_primary_support,
         sum(multi1=1 and text_ok=1 and not missing(havenfirml)) as literal_primary_support,
         sum(multi1=1 and text_ok=1 and not missing(havenfirm) and not missing(havenfirml)) as common_country_support,
         sum(multi1=1 and text_ok=1 and missing(havenfirm)) as broad_firm_unknown,
         sum(multi1=1 and text_ok=1 and missing(havenfirml)) as literal_firm_unknown
  from work.joined;
  select fyear, count(*) as financial_candidates,
         sum(naccessions=1) as one_accession, sum(text_ok=1) as usable_text,
         sum(haven_broad=1) as broad_positive, sum(haven_lit=1) as literal_positive
  from work.joined group by fyear order by fyear;
  select count(*) as final_rows, count(distinct gvkey) as final_firms,
         sum(pi1>0) as pi_positive, sum(pi1<=0) as pi_nonpositive,
         sum(not missing(nol_obs)) as observed_lagged_tlcf,
         sum(haven_both=1) as common_country_rows,
         sum(haven_both=0) as country_intersection_excluded,
         sum(missing(havenfirml)) as literal_firm_unknown
  from work.model_sample;
  select count(*) as corrected_universe_rows, count(distinct gvkey) as corrected_universe_firms,
         sum(pi_sign=1) as pi_positive, sum(pi_sign=0) as pi_nonpositive
  from work.model_altfull;
  select count(*) as broad_literal_year_agreement,
         sum(haveyear ne haveyearl) as broad_literal_year_disagreement,
         sum(not missing(havenfirml)) as both_firm_flags_known,
         sum(not missing(havenfirml) and havenfirm ne havenfirml) as known_firm_flag_disagreement,
         sum(missing(havenfirml)) as literal_firm_unknown
  from work.model_sample;
  select count(*) as tax_method_common,
         sum(txww_at ne txww3_at) as worldwide_rate_difference,
         sum(txfed_at ne txfed3_at) as federal_rate_difference,
         sum(txfo_at ne txfo3_at) as foreign_rate_difference
  from work.model_sample where tax3common=1;
  title;
quit;

proc means data=work.model_sample n nmiss mean std p25 median p75;
  var txww_at txfed_at txfo_at pi_at pidom_at pifo_at lnat dltt_at xad_at xrd_at nol;
run;

data outreg.reg;
  set work.model_sample;
run;
proc export data=outreg.reg outfile='data/multinational/reg.dta' dbms=stata replace;
run;
data outalt.reg;
  set work.model_altfull;
run;
proc export data=outalt.reg outfile='data/multinational_alt/reg.dta' dbms=stata replace;
run;
