options errorabend nodate nonumber linesize=180 nocenter;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

/* One coherent USD annual history; retain 1966-1974 for cited R&D ages. */
data raw;
  set comp.funda(keep=gvkey datadate fyear indfmt datafmt consol popsrc curcd
      prcc_f csho ceq dlc dltt pstk che ivao mib lifr lifrp invt xrd xad oiadp sich
      where=(1966<=fyear and fyear<=2002 and indfmt='INDL' and datafmt='STD'
             and consol='C' and popsrc='D' and curcd='USD'));
  length noa noa_strict 8;
  has_req=(nmiss(ceq,dlc,dltt,che)=0);
  has_all=(nmiss(ceq,dlc,dltt,pstk,che,ivao,mib)=0);
  if has_req then do;
    noa=sum(ceq,dlc,dltt,pstk,-che,-ivao,mib);
    if has_all then noa_strict=ceq+dlc+dltt+pstk-che-ivao+mib;
  end;
  yrend=year(datadate);
  if 1971<=yrend and yrend<=1978 then fed=.48;
  else if 1979<=yrend and yrend<=1986 then fed=.46;
  else if yrend=1987 then fed=.40;
  else if 1988<=yrend and yrend<=1992 then fed=.34;
  /* 35 percent through 1999: Penman, printed p. 151. 1993-2005: Dickinson (2011), printed p. 1994, same definition. */
  else if 1993<=yrend and yrend<=2003 then fed=.35;
  if not missing(fed) then taxrate=fed+.02;
run;

/* Enforce unique accounting firm-year history; gaps and duplicates remain missing. */
proc sql;
  create table h0 as
  select gvkey, fyear, count(*) as nhist,
         min(datadate) as datadate format=date9.,
         min(noa) as noa, min(noa_strict) as noa_strict,
         min(oiadp) as oiadp, min(fed) as fed, min(taxrate) as taxrate,
         min(lifr) as lifr, min(lifrp) as lifrp, min(invt) as invt,
         min(xrd) as xrd, min(xad) as xad
  from raw group by gvkey, fyear;
quit;
data hist;
  set h0;
  if nhist ne 1 then do;
    datadate=.; noa=.; noa_strict=.; oiadp=.; fed=.; taxrate=.;
    lifr=.; lifrp=.; invt=.; xrd=.; xad=.;
  end;
run;

/* Resolve links and names only when exactly one dated chain exists. */
proc sql;
  /* The article's p.245 eligibility language is firm-level: these fields were
     available at some time in 1975-2002. Keep an annual screen separately as
     the preparation's stricter operational interpretation. */
  create table field_scope as
  select gvkey,
         max(nmiss(prcc_f,csho,ceq)=0) as firm_scope
  from raw where 1975<=fyear and fyear<=2002
  group by gvkey;
  create table ky as
  select gvkey, datadate, min(fyear) as fyear, count(*) as nsource
  from raw where 1975<=fyear and fyear<=2002
  group by gvkey, datadate;
  create table lk as
  select k.gvkey, k.datadate,
         count(l.lpermno) as nlink, count(n.permno) as nname,
         min(l.lpermno) as permno, min(n.exchcd) as exchcd,
         min(n.siccd) as siccd
  from ky k
  left join ccm.ccmxpf_linktable l
    on k.gvkey=l.gvkey and l.linkprim in ('P','C') and l.linktype in ('LC','LU')
   and (missing(l.linkdt) or l.linkdt<=k.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=k.datadate)
  left join crsp.msenames n
    on n.permno=l.lpermno and (missing(n.namedt) or n.namedt<=k.datadate)
   and (missing(n.nameendt) or n.nameendt>=k.datadate)
  group by k.gvkey,k.datadate;
  create table dates0 as
  select r.*, fs.firm_scope, k.nsource, l.nlink, l.nname, l.permno, l.exchcd, l.siccd
  from raw r left join ky k on r.gvkey=k.gvkey and r.datadate=k.datadate
  left join lk l on r.gvkey=l.gvkey and r.datadate=l.datadate
  left join field_scope fs on r.gvkey=fs.gvkey
  where 1975<=r.fyear and r.fyear<=2002;
quit;
data dates1;
  set dates0;
  if not missing(sich) and 100<=sich and sich<=9999 then do;
    sic=sich; sic_src=1;
  end;
  else if not missing(siccd) and 100<=siccd and siccd<=9999 then do;
    sic=siccd; sic_src=2;
  end;
  else do; sic=.; sic_src=.; end;
  if not missing(sic) then sic2=floor(sic/100);
  exchok=(nlink=1 and nname=1 and exchcd in (1,2));
  dateok=(nsource=1 and nlink=1 and nname=1);
  nonfin=(not missing(sic) and not (6000<=sic and sic<=6999));
  preflight_scope=(nmiss(prcc_f,csho,ceq)=0);
run;
proc sql;
  create table fyct as
  select gvkey, fyear, count(*) as ndate
  from dates1 where dateok=1 and exchok=1 and nonfin=1
                    and not missing(sic2)
  group by gvkey,fyear;
  create table dated as
  select a.*, b.ndate
  from dates1 a left join fyct b on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;

/* Compare the article's firm-level availability screen with the prepared
   annual PRCC_F/CSHO/CEQ interpretation before constructing peer medians. */
proc sql;
  create table peer_scope as
  select fyear, sic2,
         sum(firm_scope=1) as n_article_scope,
         sum(firm_scope=1 and preflight_scope=1) as n_annual_scope,
         sum(firm_scope=1 and preflight_scope=0) as n_annual_exclusions,
         sum(firm_scope ne 1) as n_no_joint_fields_in_window
  from dated
  where dateok=1 and exchok=1 and nonfin=1 and not missing(sic2)
    and ndate=1 and has_req=1 and noa>0
  group by fyear,sic2;
  title 'Peer-pool comparison of article firm scope and annual field scope';
  select fyear, sum(n_article_scope) as n_article_scope,
         sum(n_annual_scope) as n_annual_scope,
         sum(n_annual_exclusions) as n_annual_exclusions,
         sum(n_no_joint_fields_in_window) as n_no_joint_fields_in_window
  from peer_scope group by fyear order by fyear;
  select count(*) as sic_year_cells,
         sum(n_annual_exclusions>0) as cells_with_annual_exclusions,
         sum(n_annual_exclusions) as total_annual_exclusions,
         max(n_annual_exclusions) as max_annual_exclusions,
         sum(n_no_joint_fields_in_window) as rows_outside_article_scope
  from peer_scope;
quit;
title;

/* Require positive NOA to define reserve ratios; all other optional fields remain distinct. */
data base;
  set dated;
  if dateok=1 and exchok=1 and nonfin=1 and not missing(sic2)
      and ndate=1 and has_req=1 and noa>0 and firm_scope=1;
  if sic2=28 then nrd=8;
  else if sic2=35 then nrd=6;
  else if sic2=36 then nrd=7;
  else if sic2=37 then nrd=6;
  else if sic2=38 then nrd=4;
  else nrd=5;
run;

/* Join only actual fiscal-year history; no row-position or future-SIC fills. */
proc sql;
  create table wide as
  select a.*,
         h0.xrd as rd0, h1.xrd as rd1, h2.xrd as rd2, h3.xrd as rd3,
         h4.xrd as rd4, h5.xrd as rd5, h6.xrd as rd6, h7.xrd as rd7,
         h0.xad as ad0, h1.xad as ad1
  from base a
  left join hist h0 on a.gvkey=h0.gvkey and h0.fyear=a.fyear
  left join hist h1 on a.gvkey=h1.gvkey and h1.fyear=a.fyear-1
  left join hist h2 on a.gvkey=h2.gvkey and h2.fyear=a.fyear-2
  left join hist h3 on a.gvkey=h3.gvkey and h3.fyear=a.fyear-3
  left join hist h4 on a.gvkey=h4.gvkey and h4.fyear=a.fyear-4
  left join hist h5 on a.gvkey=h5.gvkey and h5.fyear=a.fyear-5
  left join hist h6 on a.gvkey=h6.gvkey and h6.fyear=a.fyear-6
  left join hist h7 on a.gvkey=h7.gvkey and h7.fyear=a.fyear-7;
quit;

data scores0;
  set wide;
  li_sc=.; rd_sc=.; rd5_sc=.; ad_sc=.; ad_del=.; li_free=.;
  if not missing(lifr) then do; li_sc=lifr/noa; li_free=li_sc; end;
  else if not missing(invt) and invt=0 then li_free=0;
  rd_asset=.; rd5_asset=.;
  if sic2=28 and nmiss(rd0,rd1,rd2,rd3,rd4,rd5,rd6,rd7)=0 then
    rd_asset=(918*rd0+785*rd1+627*rd2+466*rd3+319*rd4+198*rd5+112*rd6+52*rd7)/1000;
  else if sic2=35 and nmiss(rd0,rd1,rd2,rd3,rd4,rd5)=0 then
    rd_asset=(894*rd0+726*rd1+534*rd2+348*rd3+191*rd4+76*rd5)/1000;
  else if sic2=36 and nmiss(rd0,rd1,rd2,rd3,rd4,rd5,rd6)=0 then
    rd_asset=(886*rd0+710*rd1+514*rd2+331*rd3+185*rd4+90*rd5+40*rd6)/1000;
  else if sic2=37 and nmiss(rd0,rd1,rd2,rd3,rd4,rd5)=0 then
    rd_asset=(928*rd0+805*rd1+650*rd2+480*rd3+309*rd4+147*rd5)/1000;
  else if sic2=38 and nmiss(rd0,rd1,rd2,rd3)=0 then
    rd_asset=(865*rd0+658*rd1+418*rd2+174*rd3)/1000;
  else if sic2 not in (28,35,36,37,38) and nmiss(rd0,rd1,rd2,rd3,rd4)=0 then
    rd_asset=(890*rd0+714*rd1+509*rd2+304*rd3+127*rd4)/1000;
  if not missing(rd_asset) then rd_sc=rd_asset/noa;
  if nmiss(rd0,rd1,rd2,rd3)=0 then do;
    rd5_asset=(10*rd0+6*rd1+3*rd2+rd3)/15;
    rd5_sc=rd5_asset/noa;
  end;
  /* Immediate two-year SYD: one-third of current XAD remains at year end. */
  if not missing(ad0) then ad_sc=(ad0/3)/noa;
  /* One-year deferred-start alternative, retained only where both vintages exist. */
  if nmiss(ad0,ad1)=0 then ad_del=(ad0+ad1/3)/noa;
run;

/* Recreate the annual-field-scope peer medians as a fitted sensitivity. This
   keeps the row-screen alternative independent of the primary firm-level
   peer pools and permits the final models to be compared on shared support. */
proc sort data=scores0; by fyear sic2; run;
proc means data=scores0 noprint;
  where preflight_scope=1;
  by fyear sic2;
  var li_sc li_free rd_sc rd5_sc ad_sc ad_del;
  output out=row_meds(drop=_type_ _freq_)
    median=med_li_r med_lf_r med_rd_r med_rd5_r med_ad_r med_ad_del_r
    n=n_li_r n_lf_r n_rd_r n_rd5_r n_ad_r n_ad_del_r;
run;
data row_scores1;
  merge scores0 row_meds;
  by fyear sic2;
  cscore_row=.; nonlifo_drop_row=0;
  if preflight_scope=1 then do;
    li_row=li_sc; rd_row=rd_sc; ad_row=ad_sc;
    if missing(li_row) and n_li_r>0 then li_row=med_li_r;
    if missing(rd_row) and n_rd_r>0 then rd_row=med_rd_r;
    if missing(ad_row) and n_ad_r>0 then ad_row=med_ad_r;
    if nmiss(li_sc,rd_sc,ad_sc)<3 and nmiss(li_row,rd_row,ad_row)=0 then
      cscore_row=li_row+rd_row+ad_row;
    if not missing(lifr) and lifr=0 and missing(rd_row) and missing(ad_row) then
      nonlifo_drop_row=1;
  end;
run;
proc sort data=row_scores1; by fyear sic2; run;
proc means data=row_scores1 noprint;
  where preflight_scope=1;
  by fyear sic2;
  var cscore_row;
  output out=row_medc(drop=_type_ _freq_) median=med_c_row;
run;
data row_scores2;
  merge row_scores1 row_medc;
  by fyear sic2;
run;

proc sort data=scores0; by fyear sic2; run;
proc means data=scores0 noprint;
  by fyear sic2;
  var li_sc li_free rd_sc rd5_sc ad_sc ad_del;
  output out=meds(drop=_type_ _freq_)
    median=med_li med_lf med_rd med_rd5 med_ad med_ad_del
    n=n_li n_lf n_rd n_rd5 n_ad n_ad_del;
run;
data scores1;
  merge scores0 meds;
  by fyear sic2;
  li_use=li_sc; rd_use=rd_sc; ad_use=ad_sc;
  li_free_use=li_free; rd5_use=rd5_sc; ad_del_use=ad_del;
  if missing(li_use) and n_li>0 then li_use=med_li;
  if missing(rd_use) and n_rd>0 then rd_use=med_rd;
  if missing(ad_use) and n_ad>0 then ad_use=med_ad;
  if missing(li_free_use) and n_lf>0 then li_free_use=med_lf;
  if missing(rd5_use) and n_rd5>0 then rd5_use=med_rd5;
  if missing(ad_del_use) and n_ad_del>0 then ad_del_use=med_ad_del;
  if nmiss(li_sc,rd_sc,ad_sc)<3 and nmiss(li_use,rd_use,ad_use)=0 then
    cscore=li_use+rd_use+ad_use;
  if nmiss(li_free,rd_sc,ad_sc)<3 and nmiss(li_free_use,rd_use,ad_use)=0 then
    c_free=li_free_use+rd_use+ad_use;
  if nmiss(li_sc,rd5_sc,ad_sc)<3 and nmiss(li_use,rd5_use,ad_use)=0 then
    c_syd=li_use+rd5_use+ad_use;
  if nmiss(li_sc,rd_sc,ad_del)<3 and nmiss(li_use,rd_use,ad_del_use)=0 then
    c_ad_del=li_use+rd_use+ad_del_use;
  if not missing(lifr) and lifr=0 and missing(rd_use) and missing(ad_use) then
    nonlifo_drop=1;
  else nonlifo_drop=0;
run;

proc sort data=scores1; by fyear sic2; run;
proc means data=scores1 noprint;
  by fyear sic2;
  var cscore c_free c_syd c_ad_del;
  output out=medc(drop=_type_ _freq_)
    median=med_c med_cf med_syd med_ad_del;
run;
data scores2;
  merge scores1 medc;
  by fyear sic2;
run;
proc sql;
  create table scores2a as
  select a.*, b.cscore_row, b.med_c_row, b.nonlifo_drop_row
  from scores2 a left join row_scores2 b
    on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;

/* Exact keyed prior-year joins preserve gaps and permit interval diagnostics. */
proc sql;
  create table cpanel as
  select a.*, b.cscore as c_lag, b.c_free as cf_lag,
         b.c_syd as csyd_lag, b.c_ad_del as cad_lag,
         b.cscore_row as c_row_lag,
         b.datadate as date_lag format=date9., b.lifr as lifr_lag,
         b.lifrp as lifrp_lag
  from scores2a a left join scores2a b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1;
quit;
data qpanel;
  set cpanel;
  month_lag=intck('month',date_lag,datadate);
  q_a=cscore-c_lag; q_b=cscore-med_c;
  qscore=.; qfree=.; qsyd=.; qad_del=.; qscore_row=.;
  qafree=c_free-cf_lag; qbfree=c_free-med_cf;
  qasyd=c_syd-csyd_lag; qbsyd=c_syd-med_syd;
  qa_del=c_ad_del-cad_lag; qb_del=c_ad_del-med_ad_del;
  if month_lag=12 then do;
    if nmiss(cscore,c_lag,med_c)=0 then qscore=.5*q_a+.5*q_b;
    if nmiss(cscore_row,c_row_lag,med_c_row)=0 then
      qscore_row=.5*(cscore_row-c_row_lag)+.5*(cscore_row-med_c_row);
    if nmiss(c_free,cf_lag,med_cf)=0 then qfree=.5*qafree+.5*qbfree;
    if nmiss(c_syd,csyd_lag,med_syd)=0 then qsyd=.5*qasyd+.5*qbsyd;
    if nmiss(c_ad_del,cad_lag,med_ad_del)=0 then qad_del=.5*qa_del+.5*qb_del;
  end;
  lifrp_diff=(nmiss(lifrp,lifr_lag)=0 and lifrp ne lifr_lag);
  lifrp_increment=(missing(lifr_lag) and not missing(lifrp));
  if nonlifo_drop=1 then do;
    qscore=.; qfree=.; qsyd=.; qad_del=.; q_a=.; q_b=.;
    qafree=.; qbfree=.; qasyd=.; qbsyd=.; qa_del=.; qb_del=.;
  end;
  if nonlifo_drop_row=1 then qscore_row=.;
run;

/* Build RNOA from accounting history alone; future exchange/SIC is not required. */
proc sql;
  create table rpanel0 as
  select a.gvkey, a.fyear, a.datadate, a.noa, a.noa_strict, a.oiadp,
         a.taxrate, a.fed, b.noa as noa_lag, b.noa_strict as noa_lag_strict,
         b.datadate as date_lag format=date9.,
         c.noa as noa_next, c.noa_strict as noa_next_strict,
         c.oiadp as oiadp_next, c.taxrate as tax_next,
         c.datadate as date_next format=date9.
  from hist a
  left join hist b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  left join hist c on a.gvkey=c.gvkey and c.fyear=a.fyear+1
  where a.nhist=1 and 1975<=a.fyear and a.fyear<=2001;
quit;
data rpanel;
  set rpanel0;
  int_lag=intck('month',date_lag,datadate);
  int_next=intck('month',datadate,date_next);
  avgnoa=(noa_lag+noa)/2;
  avgnoa_next=(noa+noa_next)/2;
  if int_lag=12 and nmiss(oiadp,taxrate,avgnoa)=0 and avgnoa ne 0 then
    rnoa=oiadp*(1-taxrate)/avgnoa;
  if int_next=12 and nmiss(oiadp_next,tax_next,avgnoa_next)=0 and avgnoa_next ne 0 then
    rnoa_next=oiadp_next*(1-tax_next)/avgnoa_next;
  if nmiss(noa_lag_strict,noa_strict,oiadp,taxrate)=0
      and (noa_lag_strict+noa_strict) ne 0 then
    rnoa_strict=oiadp*(1-taxrate)/((noa_lag_strict+noa_strict)/2);
  if nmiss(noa_strict,noa_next_strict,oiadp_next,tax_next)=0
      and (noa_strict+noa_next_strict) ne 0 then
    rnoa_next_strict=oiadp_next*(1-tax_next)/((noa_strict+noa_next_strict)/2);
run;
proc sql;
  create table reg0 as
  select q.*, r.noa_lag, r.noa_next, r.noa_lag_strict, r.noa_next_strict,
         r.avgnoa, r.avgnoa_next,
         r.rnoa, r.rnoa_next, r.rnoa_strict, r.rnoa_next_strict,
         r.int_lag as r_int_lag, r.int_next as r_int_next
  from qpanel q inner join rpanel r
    on q.gvkey=r.gvkey and q.fyear=r.fyear
  where 1976<=q.fyear and q.fyear<=2001;
quit;
data out.reg;
  set reg0;
  if not missing(qscore) and not missing(rnoa) and not missing(rnoa_next);
  keep gvkey fyear datadate permno exchcd sic sic2 sic_src
       noa noa_strict noa_lag noa_next noa_lag_strict noa_next_strict
       avgnoa avgnoa_next
       cscore c_lag med_c q_a q_b qscore qscore_row qfree qsyd qad_del month_lag
       li_sc rd_sc rd5_sc ad_sc ad_del li_free
       rnoa rnoa_next rnoa_strict rnoa_next_strict
       r_int_lag r_int_next lifr lifrp lifr_lag lifrp_lag lifrp_diff lifrp_increment invt
       firm_scope preflight_scope nonlifo_drop;
run;

/* Aggregate audit trail: no firm-level rows are printed. */
proc sql;
  title 'Source and dated-screen counts by fiscal year';
  select fyear, count(*) as source_rows, sum(preflight_scope) as preflight_fields,
         sum(dateok=1) as unique_source_linkkeys,
         sum(exchok=1) as unique_nyse_amex,
         sum(exchok=1 and nonfin=1 and not missing(sic2)) as dated_sic_nonfinancial,
         sum(exchok=1 and nonfin=1 and not missing(sic2) and sic_src=2) as dated_sic_fallback,
         sum(exchok=1 and nonfin=1 and not missing(sic2) and nmiss(prcc_f,csho,ceq)=0) as diagnostic_preflight_scope,
         sum(noa>0) as positive_noa
  from dates1 group by fyear order by fyear;
  select count(*) as dated_positive_noa, sum(not missing(lifr)) as reported_lifr,
         sum(lifr=0) as reported_lifr_zero, sum(missing(lifr)) as lifr_unknown,
         sum(missing(lifr) and invt=0) as inventory_free_lifr_unknown,
         sum(not missing(rd_sc)) as rd_supported, sum(not missing(ad_sc)) as ad_supported,
         sum(nmiss(li_sc,rd_sc,ad_sc)<3) as rows_any_direct_subscore,
         sum(not missing(cscore)) as c_score_supported,
         sum(missing(cscore) and nmiss(li_sc,rd_sc,ad_sc)<3) as unsupported_subscore_median,
         sum(nonlifo_drop) as paper_nonlifo_and_rd_ad_missing,
         sum(not missing(qscore)) as q_score_supported,
         sum(not missing(q_a) and not missing(q_b)) as q_before_interval_screen,
         sum(not missing(qfree)) as q_inventory_free_variant,
         sum(not missing(qsyd)) as q_five_year_syd_variant,
         sum(not missing(qad_del)) as q_deferred_ad_variant
  from qpanel;
  select fyear, count(*) as n_q, sum(not missing(qscore)) as n_q_exact_12m,
         sum(not missing(cscore)) as n_c, sum(not missing(qfree)) as n_qfree,
         sum(not missing(qsyd)) as n_qsyd
  from qpanel where 1975<=fyear and fyear<=2002 group by fyear order by fyear;
  select count(*) as n_final, count(distinct gvkey) as firms,
         sum(not missing(qfree)) as n_qfree, sum(not missing(qsyd)) as n_qsyd,
         sum(not missing(qad_del)) as n_qad_del,
         sum(lifrp_diff) as current_lifrp_disagreements,
         sum(lifrp_increment) as current_lifrp_increment,
         sum(month_lag ne 12 and not missing(c_lag)) as non_12_month_q_pairs,
         sum(missing(noa_strict) or missing(noa_lag_strict) or missing(noa_next_strict)) as strict_noa_missing,
         sum(preflight_scope=0) as missing_price_or_shares,
         sum(noa<1) as current_noa_below_1m,
         sum(noa<5) as current_noa_below_5m,
         sum(noa<10) as current_noa_below_10m,
         sum(avgnoa_next<=0) as nonpositive_next_average_noa,
         sum(noa_next<=0) as nonpositive_next_close_noa
  from out.reg;
  select count(*) as shared_model_support,
         sum(abs(qscore-qscore_row)>1e-12) as q_changed_over_1e12,
         mean(abs(qscore-qscore_row)) as mean_abs_q_change,
         median(abs(qscore-qscore_row)) as median_abs_q_change,
         max(abs(qscore-qscore_row)) as max_abs_q_change,
         sum(not missing(qscore_row)) as annual_screen_model_support
  from out.reg where not missing(qscore_row);
  select fyear, count(*) as n, sum(not missing(rnoa)) as current_rnoa,
         sum(not missing(rnoa_next)) as next_rnoa, mean(rnoa_next) as mean_next_rnoa,
         median(rnoa_next) as median_next_rnoa
  from reg0 where not missing(qscore) and not missing(rnoa) and not missing(rnoa_next)
  group by fyear order by fyear;
quit;
title;

/* Aggregate distribution checks for C, Q, and the actual Table 3 model inputs.
   No issuer-level rows are printed. */
title 'C-score distribution in supported years 1975-2002';
proc means data=qpanel n mean std min p1 p5 p25 median p75 p95 p99 max;
  where not missing(cscore);
  var cscore;
run;
title 'Q-score distribution in constructed years 1976-2002';
proc means data=qpanel n mean std min p1 p5 p25 median p75 p95 p99 max;
  where not missing(qscore);
  var qscore cscore noa;
run;
title 'Distributions of actual Table 3 regression inputs';
proc means data=out.reg n mean std min p1 p5 p25 median p75 p95 p99 max;
  var qscore cscore noa noa_lag noa_next avgnoa avgnoa_next rnoa rnoa_next;
run;
title;

