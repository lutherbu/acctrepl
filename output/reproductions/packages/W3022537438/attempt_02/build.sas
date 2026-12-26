options errorabend nocenter nodate nonumber;
libname co "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname cm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname ms "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock_v2" access=readonly;
libname out "data";

data work.raw0;
  set co.funda(keep=gvkey datadate fyear fyr curcd indfmt datafmt consol popsrc
    at sale che txtubend pifo txfo txpd pi spi tlcf wcap dltt dlc oibdp ceq csho
    prcc_f dvc dvt dv dp ib oancf capx aqc xint txt xrd sich);
  where indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'
    and fyear>=2002 and fyear<=2014 and not missing(gvkey)
    and not missing(fyear);
run;

proc sql;
  title "Annual source fiscal-date support";
  select count(*) as rows_with_key,
         sum(missing(datadate)) as rows_missing_fye,
         sum(not missing(datadate)) as rows_with_fye
  from work.raw0;
quit;
title;

data work.raw;
  set work.raw0;
  if not missing(datadate);
run;

proc sql;
  create table work.key0 as
  select gvkey, fyear, count(*) as n_source, max(datadate) as maxdate format=date9.
  from work.raw
  group by gvkey, fyear;

  create table work.key1 as
  select a.gvkey, a.fyear, a.n_source, a.maxdate,
         count(b.gvkey) as n_latest
  from work.key0 as a left join work.raw as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.maxdate=b.datadate
  group by a.gvkey, a.fyear, a.n_source, a.maxdate;

  create table work.ann as
  select a.*
  from work.raw as a inner join work.key1 as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.maxdate
  where b.n_latest=1;
quit;

proc sql;
  title "Source key and dated identifier diagnostics";
  select count(*) as selected_annual_rows,
         count(distinct gvkey) as distinct_companies
  from work.ann;
  select sum(n_source>1) as duplicate_firm_year_keys,
         sum(n_source-1) as excess_firm_year_rows,
         sum(n_latest ne 1) as ambiguous_latest_keys
  from work.key1;
  select sum(linkdt=.B) as link_start_open_B,
         sum(linkdt=.E) as link_start_open_E,
         sum(missing(linkdt) and linkdt ne .B and linkdt ne .E) as link_start_other_missing,
         sum(linkenddt=.B) as link_end_open_B,
         sum(linkenddt=.E) as link_end_open_E,
         sum(missing(linkenddt) and linkenddt ne .B and linkenddt ne .E) as link_end_other_missing
  from cm.ccmxpf_linktable(keep=linkdt linkenddt);
  select sum(SecInfoStartDt=.B) as sec_start_open_B,
         sum(SecInfoStartDt=.E) as sec_start_open_E,
         sum(missing(SecInfoStartDt) and SecInfoStartDt ne .B and SecInfoStartDt ne .E) as sec_start_other_missing,
         sum(SecInfoEndDt=.B) as sec_end_open_B,
         sum(SecInfoEndDt=.E) as sec_end_open_E,
         sum(missing(SecInfoEndDt) and SecInfoEndDt ne .B and SecInfoEndDt ne .E) as sec_end_other_missing
  from ms.stksecurityinfohist(keep=SecInfoStartDt SecInfoEndDt);
quit;
title;

proc sql;
  create table work.links as
  select distinct a.gvkey, a.fyear, a.datadate, b.lpermno as permno
  from work.ann as a
  inner join cm.ccmxpf_linktable(keep=gvkey lpermno linkprim linktype linkdt linkenddt) as b
    on a.gvkey=b.gvkey
  where a.fyear>=2007 and a.fyear<=2014
    and b.linktype in ('LC','LU') and b.linkprim in ('P','C')
    and not missing(b.lpermno)
    and (b.linkdt=.B or b.linkdt<=a.datadate)
    and (b.linkenddt=.E or b.linkenddt>=a.datadate);

  create table work.linkct as
  select gvkey, fyear, datadate, count(distinct permno) as nperm
  from work.links
  group by gvkey, fyear, datadate;

  create table work.linkone as
  select a.gvkey, a.fyear, a.datadate, a.permno
  from work.links as a inner join work.linkct as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate
  where b.nperm=1;

  create table work.usspan as
  select distinct a.gvkey, a.fyear, a.datadate, a.permno, b.USIncFlg as usflg
  from work.linkone as a
  inner join ms.stksecurityinfohist(keep=PERMNO USIncFlg SecInfoStartDt SecInfoEndDt) as b
    on a.permno=b.PERMNO
  where (b.SecInfoStartDt=.B or b.SecInfoStartDt<=a.datadate)
    and (b.SecInfoEndDt=.E or b.SecInfoEndDt>=a.datadate);

  create table work.usct as
  select gvkey, fyear, datadate, count(distinct usflg) as nflag,
         max(usflg) as usflg length=1,
         sum(case when missing(usflg) or usflg not in ('Y','N') then 1 else 0 end) as nbad
  from work.usspan
  group by gvkey, fyear, datadate;

  create table work.panel as
  select a.*, coalesce(b.nperm,0) as nperm,
         coalesce(c.nflag,0) as nflag, coalesce(c.nbad,0) as nbad, c.usflg
  from work.ann as a
  left join work.linkct as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate
  left join work.usct as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear and a.datadate=c.datadate;

  create table work.base as
  select *
  from work.panel
  where fyear>=2007 and fyear<=2014
    and nflag=1 and nbad=0 and usflg='Y' and curcd='USD'
    and at>0 and sale>0 and not missing(txtubend) and txtubend>=0
    and not missing(sich)
    and (sich<4900 or (sich>4999 and sich<6000) or sich>6999);
quit;

proc sql;
  create table work.yrpairs as
  select a.gvkey, a.fyear, a.fyr as fyr_now, a.datadate as date_now format=date9.,
         b.fyear as fyear_prev, b.fyr as fyr_prev,
         b.datadate as date_prev format=date9.,
         case when not missing(b.fyear) then intck('month',b.datadate,a.datadate) else . end as month_span
  from work.ann as a
  left join work.ann as b
    on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  where a.fyear>=2003 and a.fyear<=2014;

  title "FYE date, fiscal-month, and consecutive-year diagnostics";
  select fyear, count(*) as current_rows,
         sum(missing(fyr_now)) as missing_current_fyr,
         sum(not missing(fyr_now) and month(date_now) ne fyr_now) as cur_mth_fyr_diff,
         sum(not missing(fyear_prev)) as adjacent_firm_year_pairs,
         sum(not missing(fyear_prev) and (missing(fyr_now) or missing(fyr_prev))) as pairs_missing_fyr,
         sum(not missing(fyear_prev) and not missing(fyr_now) and not missing(fyr_prev)
             and fyr_now ne fyr_prev) as pairs_with_fyr_shift,
         sum(not missing(fyear_prev) and month_span ne 12) as pairs_not_12_calendar_months,
         sum(not missing(fyear_prev) and not missing(fyr_now) and not missing(fyr_prev) and
             (month(date_now) ne fyr_now or month(date_prev) ne fyr_prev)) as pairs_with_date_month_mismatch
  from work.yrpairs
  group by fyear
  order by fyear;
quit;
title;

proc sql;
  title "Annual candidate counts by fiscal year";
  select fyear, count(*) as dated_rows,
         sum(usflg='Y') as dated_us,
         sum(usflg='N') as dated_nonus,
         sum(nperm=0) as no_unique_link,
         sum(nperm>1) as ambiguous_links,
         sum(nperm=1 and (nflag ne 1 or nbad>0)) as unresolved_us_status,
         sum(nperm=1 and nflag>1) as conflicting_us_status,
         sum(nflag=1 and nbad=0 and usflg='Y' and curcd='USD') as us_usd,
         sum(nflag=1 and nbad=0 and usflg='Y' and curcd='USD' and at>0 and sale>0) as positive_assets_sales,
         sum(nflag=1 and nbad=0 and usflg='Y' and curcd='USD' and at>0 and sale>0
             and not missing(txtubend) and txtubend>=0) as utb_eligible,
         sum(nflag=1 and nbad=0 and usflg='Y' and curcd='USD' and at>0 and sale>0
             and not missing(txtubend) and txtubend>=0 and not missing(sich)
             and (sich<4900 or (sich>4999 and sich<6000) or sich>6999)) as paper_screen
  from work.panel
  where fyear>=2007 and fyear<=2014
  group by fyear
  order by fyear;
quit;
title;

proc sql;
  create table work.sgrows as
  select a.gvkey, a.fyear, a.fyr, floor(a.sich/10) as sic3,
         a.sale, b.sale as sale_lag,
         a.sale/b.sale-1 as sg
  from work.ann as a inner join work.ann as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear+1 and a.fyr=b.fyr
  where a.curcd='USD' and b.curcd='USD'
    and a.sich>0 and not missing(a.sich)
    and a.sale>=0 and b.sale>0;

  create table work.isgbroad as
  select fyear, sic3, mean(sg) as isg
  from work.sgrows
  group by fyear, sic3;

  create table work.isgnarrow as
  select g.fyear, g.sic3, mean(g.sg) as isg_narrow
  from work.sgrows as g inner join work.base as b
    on g.gvkey=b.gvkey and g.fyear=b.fyear
  group by g.fyear, g.sic3;

  create table work.laghist as
  select a.gvkey, a.fyear, a.fyr, a.datadate,
         a.at as at0, a.che as che0, a.oibdp as oibdp0,
         a.pifo as pifo0, a.txfo as txfo0, a.txpd as txpd0,
         a.pi as pi0, a.spi as spi0,
         b.fyear as hist_fyear, a.fyear-b.fyear as lag,
         b.at as at_h, b.che as che_h, b.oibdp as oibdp_h,
         b.pifo as pifo_h, b.txfo as txfo_h,
         b.txpd as txpd_h, b.pi as pi_h, b.spi as spi_h,
         b.curcd as curcd_h
  from work.base as a
  left join work.ann as b
    on a.gvkey=b.gvkey and a.fyr=b.fyr
    and b.fyear>=a.fyear-5 and b.fyear<=a.fyear
    and b.curcd='USD';

  create table work.histfeat as
  select gvkey, fyear, max(at0) as at0,
         max(oibdp0) as oibdp0,
         max(case when lag=1 then oibdp_h else . end) as oibdp1,
         max(case when lag=2 then oibdp_h else . end) as oibdp2,
         max(case when lag=3 then oibdp_h else . end) as oibdp3,
         max(case when lag=4 then oibdp_h else . end) as oibdp4,
         max(case when lag=5 then oibdp_h else . end) as oibdp5,
         max(case when lag=1 then at_h-che_h else . end) as nca1,
         max(case when lag=2 then at_h-che_h else . end) as nca2,
         max(case when lag=3 then at_h-che_h else . end) as nca3,
         max(case when lag=4 then at_h-che_h else . end) as nca4,
         sum(case when lag>=0 and lag<=4 and not missing(pifo_h) and not missing(txfo_h)
                  then .35*pifo_h-txfo_h else 0 end) as repat_pair_raw,
         sum(case when lag>=0 and lag<=4 then .35*coalesce(pifo_h,0)-coalesce(txfo_h,0)
                  else 0 end) as repat_sep_raw,
         sum(case when lag>=0 and lag<=4 and not missing(pifo_h) and not missing(txfo_h)
                  then 1 else 0 end) as n_repat_pair,
         sum(case when lag>=0 and lag<=4 and not missing(txpd_h) and not missing(pi_h) and not missing(spi_h)
                  then txpd_h else 0 end) as txpd_pair,
         sum(case when lag>=0 and lag<=4 and not missing(txpd_h) and not missing(pi_h) and not missing(spi_h)
                  then pi_h-spi_h else 0 end) as piadj_pair,
         sum(case when lag>=0 and lag<=4 and not missing(txpd_h) and not missing(pi_h) and not missing(spi_h)
                  then 1 else 0 end) as n_etr_pair,
         sum(case when lag>=0 and lag<=4 and not missing(txpd_h) then txpd_h else 0 end) as txpd_sep,
         sum(case when lag>=0 and lag<=4 and not missing(pi_h) and not missing(spi_h)
                  then pi_h-spi_h else 0 end) as piadj_sep,
         sum(case when lag>=0 and lag<=4 and not missing(txpd_h) then 1 else 0 end) as n_txpd,
         sum(case when lag>=0 and lag<=4 and not missing(pi_h) and not missing(spi_h)
                  then 1 else 0 end) as n_piadj
  from work.laghist
  group by gvkey, fyear;
quit;

proc sql;
  create table work.calc0 as
  select a.*, h.oibdp0, h.oibdp1, h.oibdp2, h.oibdp3, h.oibdp4, h.oibdp5,
         h.nca1, h.nca2, h.nca3, h.nca4,
         h.repat_pair_raw, h.repat_sep_raw, h.n_repat_pair,
         h.txpd_pair, h.piadj_pair, h.n_etr_pair,
         h.txpd_sep, h.piadj_sep, h.n_txpd, h.n_piadj,
         g.isg, n.isg_narrow, s.sg
  from work.base as a
  left join work.histfeat as h
    on a.gvkey=h.gvkey and a.fyear=h.fyear
  left join work.isgbroad as g
    on a.fyear=g.fyear and floor(a.sich/10)=g.sic3
  left join work.isgnarrow as n
    on a.fyear=n.fyear and floor(a.sich/10)=n.sic3
  left join work.sgrows as s
    on a.gvkey=s.gvkey and a.fyear=s.fyear;
quit;

data work.rawvars;
  set work.calc0;
  length sic2 8 sic3 8;
  sic2=floor(sich/100);
  sic3=floor(sich/10);
  cash=che/at;
  taxunc=txtubend/at;
  if at>0 then do;
    costnumer=max(0,repat_pair_raw);
    costnumer_sep=max(0,repat_sep_raw);
    repat=costnumer/at;
    repat_sep=costnumer_sep/at;
    nol=coalesce(tlcf,0)/at;
    nwc=(wcap-che)/at;
    if not missing(dltt) and not missing(dlc) then lev=(dltt+dlc)/at;
    if not missing(csho) and not missing(prcc_f) and not missing(ceq) then
      mtb=(csho*prcc_f+(at-ceq))/at;
    lnat=log(at);
    if not missing(capx) then capx_a=capx/at;
    if not missing(aqc) then aqc_a=aqc/at;
    if not missing(oibdp) and not missing(xint) and not missing(txt) and not missing(dvc) then
      aftercf=(oibdp-xint-txt-dvc)/at;
    rd=coalesce(xrd,0)/at;
    if not missing(oancf) then cfo_at=oancf/at;
  end;

  if not missing(pi) then loss=(pi<0);
  if not missing(dvc) then divpay=(dvc>0);
  if not missing(dvc) or not missing(dvt) or not missing(dv) then do;
    divpos=0;
    if (not missing(dvc) and dvc>0) or (not missing(dvt) and dvt>0)
       or (not missing(dv) and dv>0) then divpos=1;
  end;
  if at>0 and not missing(dltt) and not missing(ib) and not missing(dp)
     and not missing(sg) and not missing(divpos) and not missing(isg) then
    ww=.021*(dltt/at)-.044*log(at)-.035*sg-.091*((ib+dp)/at)-.062*divpos+.102*isg;
  if at>0 and not missing(dltt) and not missing(ib) and not missing(dp)
     and not missing(sg) and not missing(divpos) and not missing(isg) and not missing(oancf) then
    ww_cf=.021*(dltt/at)-.044*log(at)-.035*sg-.091*(oancf/at)-.062*divpos+.102*isg;
  if at>0 and not missing(dltt) and not missing(ib) and not missing(dp)
     and not missing(sg) and not missing(dvc) and not missing(isg) then
    ww_dvc=.021*(dltt/at)-.044*log(at)-.035*sg-.091*((ib+dp)/at)-.062*(dvc>0)+.102*isg;
  if at>0 and not missing(dltt) and not missing(ib) and not missing(dp)
     and not missing(sg) and not missing(divpos) and not missing(isg_narrow) then
    ww_narrow=.021*(dltt/at)-.044*log(at)-.035*sg-.091*((ib+dp)/at)-.062*divpos+.102*isg_narrow;

  if n_etr_pair>0 and not missing(txpd_pair) and not missing(piadj_pair) and piadj_pair ne 0 then do;
    etr_raw=txpd_pair/piadj_pair;
    etr=max(0,min(1,etr_raw));
  end;
  if n_txpd>0 and n_piadj>0 and not missing(txpd_sep) and not missing(piadj_sep) and piadj_sep ne 0 then do;
    etr_sep_raw=txpd_sep/piadj_sep;
    etr_sep=max(0,min(1,etr_sep_raw));
  end;

  nca_mean=mean(nca1,nca2,nca3,nca4);
  if nmiss(oibdp1,oibdp2,oibdp3,oibdp4,oibdp5,nca1,nca2,nca3,nca4)=0
     and not missing(nca_mean) and nca_mean ne 0 then do;
    d1=oibdp1-oibdp2;
    d2=oibdp2-oibdp3;
    d3=oibdp3-oibdp4;
    d4=oibdp4-oibdp5;
    vol=std(d1,d2,d3,d4)/nca_mean;
  end;

  if not missing(pifo) then pifo_nonzero=(pifo ne 0);
  else pifo_nonzero=0;
  has_cost=(repat>0);
  domestic=(pifo_nonzero=0 and has_cost=0);
  has_cost_sep=(repat_sep>0);
  domestic_sep=(pifo_nonzero=0 and has_cost_sep=0);

  if nmiss(cash,taxunc,repat,etr,ww,nol,loss,nwc,lev,vol,mtb,lnat,divpay,
           capx_a,aqc_a,aftercf,rd)=0 then complete=1;
  else complete=0;
run;

proc sql;
  title "Primary controls and unmatched history by year";
  select fyear, count(*) as base_n,
         sum(n_repat_pair=0) as no_matched_foreign_cost_year,
         sum(n_etr_pair=0) as no_matched_cash_tax_year,
         sum(missing(ww)) as missing_ww,
         sum(missing(vol)) as missing_volatility,
         sum(missing(divpay)) as missing_common_payout,
         sum(complete=1) as complete_primary
  from work.rawvars
  group by fyear
  order by fyear;
quit;
title;

data work.missdiag;
  set work.rawvars;
  miss_cash=missing(cash);
  miss_etr=missing(etr);
  miss_ww=missing(ww);
  miss_vol=missing(vol);
  miss_divpay=missing(divpay);
  miss_loss=missing(loss);
  miss_nwc=missing(nwc);
  miss_lev=missing(lev);
  miss_mtb=missing(mtb);
  miss_capx=missing(capx_a);
  miss_aqc=missing(aqc_a);
  miss_aftercf=missing(aftercf);
  miss_rd=missing(rd);
run;

proc means data=work.missdiag sum;
  class fyear;
  var miss_cash miss_etr miss_ww miss_vol miss_divpay miss_loss miss_nwc
      miss_lev miss_mtb miss_capx miss_aqc miss_aftercf miss_rd;
  title "Marginal missing-control counts before the pooled UTB cut";
run;
title;

proc univariate pctldef=5 data=work.rawvars(where=(complete=1)) noprint;
  var taxunc;
  output out=work.taxcut pctlpts=99 pctlpre=tax_ pctlname=p99;
run;

data work.top_screen;
  if _n_=1 then set work.taxcut(keep=tax_p99);
  set work.rawvars;
  if complete=1 and not missing(tax_p99);
  top_tax=(taxunc>tax_p99);
run;

data work.pre_top;
  set work.top_screen;
  if top_tax=0;
run;

proc sql;
  title "Pooled upper-tail UTB exclusion and final samples by year";
  select fyear, count(*) as final_n,
         sum(domestic=1) as domestic_n,
         sum(domestic=0) as multinational_n,
         sum(domestic_sep ne domestic) as different_tax_class,
         sum(domestic_sep=1) as dom_sep_rule_n,
         sum(domestic_sep=0) as mne_sep_rule_n
  from work.pre_top
  group by fyear
  order by fyear;
  select max(tax_p99) as taxunc_p99 format=best16.,
         count(*) as n_before_strict_top_cut,
         sum(taxunc>tax_p99) as rows_strictly_above,
         sum(taxunc=tax_p99) as rows_tied_at_cut
  from work.rawvars, work.taxcut
  where complete=1;
  select sum(domestic=1) as n_domestic,
         sum(domestic=0) as n_multinational,
         sum(domestic_sep ne domestic) as changed_classification
  from work.pre_top;
quit;
title;

proc means data=work.pre_top noprint;
  var ww;
  output out=work.med_base median=wwmed;
run;

data work.wwcommon;
  set work.pre_top;
  if nmiss(ww,ww_cf,ww_dvc,ww_narrow)=0;
run;

proc means data=work.wwcommon noprint;
  var ww ww_cf ww_dvc ww_narrow;
  output out=work.med_alt median=wwbase_common wwcf_common wwdvc_common wwnarrow_common;
run;

proc means data=work.wwcommon noprint;
  class fyear;
  var ww;
  output out=work.med_year median=wwmed_year;
run;

data work.med_year;
  set work.med_year;
  if _type_=1;
  keep fyear wwmed_year;
run;

data work.withflags;
  if _n_=1 then set work.med_base(keep=wwmed);
  if _n_=1 then set work.med_alt(keep=wwbase_common wwcf_common wwdvc_common wwnarrow_common);
  set work.pre_top;
  if not missing(ww) then fc=(ww>wwmed);
  if not missing(ww_cf) and not missing(wwcf_common) then fc_cf=(ww_cf>wwcf_common);
  if not missing(ww_dvc) and not missing(wwdvc_common) then fc_dvc=(ww_dvc>wwdvc_common);
  if not missing(ww_narrow) and not missing(wwnarrow_common) then fc_narrow=(ww_narrow>wwnarrow_common);
  alt_common=(nmiss(ww,ww_cf,ww_dvc,ww_narrow)=0);
  if alt_common then fc_base_common=(ww>wwbase_common);
run;

proc sort data=work.withflags; by fyear; run;
proc sort data=work.med_year; by fyear; run;
data work.final0;
  merge work.withflags(in=a) work.med_year;
  by fyear;
  if a;
  if not missing(ww) and not missing(wwmed_year) then fc_annual=(ww>wwmed_year);
run;

proc univariate pctldef=5 data=work.final0 noprint;
  var cash taxunc repat etr nol nwc lev vol mtb lnat capx_a aqc_a aftercf rd
      repat_sep etr_sep;
  output out=work.cuts
    pctlpts=1 99
    pctlpre=cash_ tax_ rep_ etr_ nol_ nwc_ lev_ vol_ mtb_ siz_ cap_ aqc_ cf_ rd_
            reps_ etrs_
    pctlname=lo hi;
run;

data work.final;
  if _n_=1 then set work.cuts;
  set work.final0;
  if not missing(cash) then do; if cash<cash_lo then cash=cash_lo; else if cash>cash_hi then cash=cash_hi; end;
  if not missing(taxunc) then do; if taxunc<tax_lo then taxunc=tax_lo; else if taxunc>tax_hi then taxunc=tax_hi; end;
  if not missing(repat) then do; if repat<rep_lo then repat=rep_lo; else if repat>rep_hi then repat=rep_hi; end;
  if not missing(etr) then do; if etr<etr_lo then etr=etr_lo; else if etr>etr_hi then etr=etr_hi; end;
  if not missing(nol) then do; if nol<nol_lo then nol=nol_lo; else if nol>nol_hi then nol=nol_hi; end;
  if not missing(nwc) then do; if nwc<nwc_lo then nwc=nwc_lo; else if nwc>nwc_hi then nwc=nwc_hi; end;
  if not missing(lev) then do; if lev<lev_lo then lev=lev_lo; else if lev>lev_hi then lev=lev_hi; end;
  if not missing(vol) then do; if vol<vol_lo then vol=vol_lo; else if vol>vol_hi then vol=vol_hi; end;
  if not missing(mtb) then do; if mtb<mtb_lo then mtb=mtb_lo; else if mtb>mtb_hi then mtb=mtb_hi; end;
  if not missing(lnat) then do; if lnat<siz_lo then lnat=siz_lo; else if lnat>siz_hi then lnat=siz_hi; end;
  if not missing(capx_a) then do; if capx_a<cap_lo then capx_a=cap_lo; else if capx_a>cap_hi then capx_a=cap_hi; end;
  if not missing(aqc_a) then do; if aqc_a<aqc_lo then aqc_a=aqc_lo; else if aqc_a>aqc_hi then aqc_a=aqc_hi; end;
  if not missing(aftercf) then do; if aftercf<cf_lo then aftercf=cf_lo; else if aftercf>cf_hi then aftercf=cf_hi; end;
  if not missing(rd) then do; if rd<rd_lo then rd=rd_lo; else if rd>rd_hi then rd=rd_hi; end;
  if not missing(repat_sep) then do; if repat_sep<reps_lo then repat_sep=reps_lo; else if repat_sep>reps_hi then repat_sep= reps_hi; end;
  if not missing(etr_sep) then do; if etr_sep<etrs_lo then etr_sep=etrs_lo; else if etr_sep>etrs_hi then etr_sep=etrs_hi; end;
  label cash="Cash to assets"
        taxunc="Tax uncertainty"
        repat="Five-year repatriation cost"
        etr="Five-year cash ETR"
        fc="Financially constrained"
        nol="NOL to assets"
        loss="Loss firm"
        nwc="Net working capital"
        lev="Leverage"
        vol="Cash flow volatility"
        mtb="Market to book"
        lnat="Firm size"
        divpay="Dividend payout"
        capx_a="Capital expenditures"
        aqc_a="Acquisitions"
        aftercf="After-tax cash flow"
        rd="R and D"
        fc_annual="Financially constrained (yearly WW median)"
        fc_cf="Financially constrained (OANCF/AT WW)"
        fc_dvc="Financially constrained (DVC-only WW payout)"
        fc_narrow="Financially constrained (restricted ISG)"
        repat_sep="Five-year repatriation cost (separate components)"
        etr_sep="Five-year cash ETR (separate component years)";
  keep gvkey fyear datadate fyr curcd sich sic2 sic3 usflg nperm nflag
       cash taxunc repat etr fc nol loss nwc lev vol mtb lnat divpay capx_a aqc_a
       aftercf rd domestic domestic_sep fc_annual fc_cf fc_dvc fc_narrow
       ww ww_cf ww_dvc ww_narrow alt_common fc_base_common
       repat_sep etr_sep n_repat_pair n_etr_pair n_txpd n_piadj
       pifo_nonzero top_tax tax_p99 wwmed wwmed_year
       repat_pair_raw repat_sep_raw costnumer costnumer_sep txpd_pair piadj_pair txpd_sep piadj_sep
       oibdp0 oibdp1 oibdp2 oibdp3 oibdp4 oibdp5 nca1 nca2 nca3 nca4 nca_mean
       sic3 isg isg_narrow sg;
run;

data out.cash_holdings_utb;
  set work.final;
run;

proc sql;
  title "Final sample counts and estimation-variable support by year";
  select fyear, count(*) as final_n,
         sum(domestic=1) as domestic_n,
         sum(domestic=0) as multinational_n,
         sum(alt_common=1) as ww_common_n,
         sum(domestic_sep ne domestic) as tax_class_switches
  from work.final
  group by fyear
  order by fyear;
  select count(*) as full_sample_n,
         count(distinct gvkey) as full_firms,
         sum(domestic=1) as domestic_n,
         sum(domestic=0) as multinational_n
  from work.final;
  select count(distinct gvkey) as domestic_firms
  from work.final where domestic=1;
  select count(distinct gvkey) as multinational_firms
  from work.final where domestic=0;
  select count(*) as common_variant_n,
         sum(missing(fc_cf)) as no_cf_variant,
         sum(missing(fc_dvc)) as no_dvc_variant,
         sum(missing(fc_narrow)) as no_narrow_industry_variant,
         sum(missing(etr_sep)) as no_separate_etr_variant
  from work.final;
  select max(abs(cash*at-che)) as max_cash_identity_error,
         max(abs(repat*at-costnumer)) as max_repat_identity_error,
         max(abs(etr_raw*piadj_pair-txpd_pair)) as max_etr_identity_error
  from work.rawvars where complete=1;
quit;
title;

proc means data=work.final n mean std p1 p25 median p75 p99 min max;
  class fyear;
  var cash taxunc repat etr fc nol loss nwc lev vol mtb lnat divpay capx_a aqc_a aftercf rd;
  title "Pooled winsorized final model-variable distributions by year";
run;
title;

proc means data=work.final n mean std p1 p25 median p75 p99 min max;
  var cash taxunc repat etr nol nwc lev vol mtb lnat capx_a aqc_a aftercf rd;
  title "Pooled winsorized final model-variable distributions";
run;
title;

proc freq data=work.final;
  tables domestic domestic_sep fc fc_annual fc_cf fc_dvc fc_narrow / missing;
  title "Pooled classification and index-indicator counts";
run;
title;

proc contents data=out.cash_holdings_utb;
run;
