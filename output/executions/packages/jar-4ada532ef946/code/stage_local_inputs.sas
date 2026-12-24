options nocenter validvarname=v7;
libname compq "@@ACCTREPL_SAS_ROOT@@/comp/d_na" access=readonly;
libname crspx "@@ACCTREPL_SAS_ROOT@@/crsp/a_ccm" access=readonly;
libname crspm "@@ACCTREPL_SAS_ROOT@@/crsp/a_stock_v2" access=readonly;
libname ibes "@@ACCTREPL_SAS_ROOT@@/ibes" access=readonly;
libname sec8k "@@ACCTREPL_SAS_ROOT@@/sec" access=readonly;

%let outdir=@@ACCTREPL_WORK@@/analysis/InFiles;

/* Stage the original target window plus author-required history and one-year leads. */
data work.fundq_raw;
  set compq.fundq(keep=gvkey datadate fyearq fqtr fyr indfmt consol popsrc datafmt tic cusip rdq
    atq ceqq cshfdq cshoq cshprq doq dpq dvpsxq epsfxq epspxq gdwlamq gdwliaq gdwlq ibq
    intanq niq oepsxq oiadpq piq prccq req revtq saleq seqq spiq stkcoq stkcpaq txtq
    xidoq xintq xrdq xsgaq cogsq oancfy ivncfy iid cik fic);
  where datadate >= '01JAN2002'd and datadate <= '31DEC2015'd;
run;

/* Historical annual SIC map: aligned INDL/STD/D/C USA observations only. */
proc sql;
  create table work.sich_map0 as
  select gvkey, fyear,
         count(sich) as sich_nobs,
         count(distinct sich) as sich_ndistinct,
         max(sich) as sich_value
  from compq.funda
  where indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C'
    and fic='USA' and datadate >= '01JAN2002'd and datadate <= '31DEC2015'd
  group by gvkey, fyear;
quit;
data work.sich_map;
  set work.sich_map0;
  fyearq=fyear;
  keep gvkey fyearq sich_nobs sich_ndistinct sich_value;
run;

/* Exact author security key: FUNDQ.IID = CCM.LIID, date-valid LC/LU, P/C, positive PERMNO. */
proc sql;
  create table work.link_candidates as
  select distinct f.gvkey, f.iid, f.datadate, l.liid, l.lpermno
  from work.fundq_raw as f
  inner join crspx.ccmxpf_linktable as l
    on f.gvkey=l.gvkey and strip(f.iid)=strip(l.liid)
   and f.datadate >= coalesce(l.linkdt,'01JAN1900'd)
   and f.datadate <= coalesce(l.linkenddt,'31DEC9999'd)
  where not missing(f.iid) and not missing(l.liid)
    and l.linktype in ('LC','LU') and l.linkprim in ('P','C') and l.lpermno>0;
  create table work.link_rollup as
  select gvkey, iid, datadate,
         count(distinct lpermno) as link_n,
         min(lpermno) as candidate_lpermno,
         max(liid) as candidate_liid
  from work.link_candidates
  group by gvkey, iid, datadate;
quit;
proc sort data=work.fundq_raw out=work.fundq_s;
  by gvkey iid datadate;
run;
proc sort data=work.link_rollup;
  by gvkey iid datadate;
run;
data work.fundq_l;
  merge work.fundq_s(in=in_f) work.link_rollup;
  by gvkey iid datadate;
  if in_f;
  if missing(link_n) then link_n=0;
  if link_n=1 then do;
    lpermno=candidate_lpermno;
    liid=candidate_liid;
  end;
  else do;
    lpermno=.;
    liid='';
  end;
  drop candidate_lpermno candidate_liid;
run;
proc sort data=work.fundq_l;
  by gvkey fyearq;
run;
proc sort data=work.sich_map;
  by gvkey fyearq;
run;
data work.fundq_stage;
  retain gvkey datadate fyearq fqtr fyr indfmt consol popsrc datafmt tic cusip rdq atq ceqq
    cshfdq cshoq cshprq doq dpq dvpsxq epsfxq epspxq gdwlamq gdwliaq gdwlq ibq intanq niq
    oepsxq oiadpq piq prccq req revtq saleq seqq spiq stkcoq stkcpaq txtq xidoq xintq xrdq
    xsgaq cogsq oancfy ivncfy iid liid lpermno link_n;
  length sic $4;
  retain sic sich_nobs sich_ndistinct cik fic;
  merge work.fundq_l(in=in_f) work.sich_map;
  by gvkey fyearq;
  if in_f;
  if sich_ndistinct=1 then sic=put(sich_value,z4.);
  else sic='';
  format _all_;
  keep gvkey datadate fyearq fqtr fyr indfmt consol popsrc datafmt tic cusip rdq atq ceqq
    cshfdq cshoq cshprq doq dpq dvpsxq epsfxq epspxq gdwlamq gdwliaq gdwlq ibq intanq niq
    oepsxq oiadpq piq prccq req revtq saleq seqq spiq stkcoq stkcpaq txtq xidoq xintq xrdq
    xsgaq cogsq oancfy ivncfy iid liid lpermno link_n sic sich_nobs sich_ndistinct cik fic;
run;

proc sql;
  title "Aggregate staged SIC and link coverage";
  select count(*) as fundq_rows,
         sum(missing(sich_nobs)) as no_annual_key,
         sum(sich_nobs=0) as annual_key_no_sich,
         sum(sich_ndistinct=1) as unique_nonmissing_sich,
         sum(sich_ndistinct>1) as conflicting_sich,
         sum(missing(sic)) as sic_missing_after_mapping,
         sum(link_n=0) as no_valid_iid_link,
         sum(link_n=1) as unique_valid_iid_link,
         sum(link_n>1) as multiple_permno_links
  from work.fundq_stage;
quit;

/* Dates are numeric SAS days; remove SAS display formats before CSV transfer. */
proc datasets library=work nolist;
  modify fundq_stage; format _all_;
quit;
proc export data=work.fundq_stage outfile="&outdir./fundq.csv" dbms=csv replace;
  putnames=yes;
run;

data work.crspm_stage;
  retain permno date prc ret siccd;
  set crspm.msf_v2(keep=permno mthcaldt mthprc mthret siccd);
  where mthcaldt >= '01JAN2002'd and mthcaldt <= '31DEC2016'd;
  date=mthcaldt; prc=mthprc; ret=mthret;
  format _all_;
  keep permno date prc ret siccd;
run;
proc export data=work.crspm_stage outfile="&outdir./crspm.csv" dbms=csv replace;
  putnames=yes;
run;

data work.items8k_stage;
  retain cik fdate nitem fname;
  set sec8k.items8k(keep=cik fdate nitem fname);
  where fdate >= '01JAN2002'd and fdate <= '31DEC2016'd;
  format _all_;
run;
proc export data=work.items8k_stage outfile="&outdir./items8k.csv" dbms=csv replace;
  putnames=yes;
run;

data work.ibes_actu_stage;
  retain cusip pends value anndats ticker;
  set ibes.actu_epsus(keep=cusip pends value anndats ticker measure pdicity);
  where measure='EPS' and pdicity='QTR' and pends >= '01JAN2002'd and pends <= '31DEC2015'd;
  format _all_;
  keep cusip pends value anndats ticker;
run;
proc export data=work.ibes_actu_stage outfile="&outdir./ibes_actu.csv" dbms=csv replace;
  putnames=yes;
run;

data work.ibes_gaap_stage;
  retain cusip pends value anndats;
  set ibes.actu_xepsus(keep=cusip pends value anndats measure pdicity);
  where measure='GPS' and pdicity='QTR' and pends >= '01JAN2002'd and pends <= '31DEC2015'd;
  format _all_;
  keep cusip pends value anndats;
run;
proc export data=work.ibes_gaap_stage outfile="&outdir./ibes_actu_gaap.csv" dbms=csv replace;
  putnames=yes;
run;

data work.ibes_statsumu_stage;
  retain cusip statpers fpedats numest;
  set ibes.statsumu_epsus(keep=cusip statpers fpedats numest fpi measure);
  where fpi='6' and measure='EPS' and numest>0 and fpedats >= '01JAN2002'd and fpedats <= '31DEC2015'd;
  format _all_;
  keep cusip statpers fpedats numest;
run;
proc export data=work.ibes_statsumu_stage outfile="&outdir./ibes_statsumu.csv" dbms=csv replace;
  putnames=yes;
run;

data work.funda_age_stage;
  retain gvkey fyear at;
  set compq.funda(keep=gvkey fyear at);
  where not missing(at);
  format _all_;
run;
proc export data=work.funda_age_stage outfile="&outdir./funda_age.csv" dbms=csv replace;
  putnames=yes;
run;

title;
