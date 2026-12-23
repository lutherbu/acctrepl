options errorabend;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
%let dsenfile=%sysget(ACCTREPL_INPUT_5);
%let dsenpath=%substr(&dsenfile,1,%eval(%length(&dsenfile)-17));
libname dsen "%superq(dsenpath)" access=readonly;
libname out "data/main";
filename ffzip zip "%sysget(ACCTREPL_INPUT_4)" member="Siccodes48.txt";

data ffmap;
  length line $400 label $120;
  retain ff48 .;
  infile ffzip lrecl=400 truncover;
  input line $char400.;
  if prxmatch('/^\s*[0-9]+\s+\S+/',line) then do;
    ff48=input(scan(strip(line),1,' '),best.);
    label=strip(substr(strip(line),index(strip(line),' ')+1));
  end;
  else if prxmatch('/^\s*[0-9]{4}-[0-9]{4}/',line) then do;
    range=scan(strip(line),1,' ');
    siclo=input(scan(range,1,'-'),best.);
    sichi=input(scan(range,2,'-'),best.);
    if ff48 ne . then output;
  end;
  keep ff48 label siclo sichi;
run;

proc sql;
 create table raw0 as select gvkey,fyear,datadate,indfmt,consol,popsrc,datafmt,curcd,curncd,sich,
 at,ceq,dvc,oiadp,prcc_f,csho,dlc,dltt,che,capx,aqc,xrd,sppe,dpc,oancf,
 prstkc,dv,sstk,dltis,dltr,dlcch,chech,ivstch,ivch,siv,ivaco,fiao,exre
 from comp.funda where fyear>=1986 and fyear<=2002 and indfmt='INDL' and consol='C'
 and popsrc='D' and datafmt='STD';
 create table dupkey as select gvkey,fyear,count(*) as nrows from raw0
 group by gvkey,fyear having calculated nrows>1;
quit;
proc sort data=raw0 out=raw1; by gvkey fyear datadate; run;
data funda; set raw1; by gvkey fyear datadate; if last.fyear; run;

proc sql;
 select count(*) as source_rows format=comma12.,sum(missing(at)) as at_missing,
 sum(missing(dpc)) as dpc_missing,sum(missing(xrd)) as xrd_missing,
 sum(missing(sich)) as sich_missing,sum(missing(siv)) as siv_missing,
 sum(missing(ivaco)) as ivaco_missing,sum(missing(dlcch)) as dlcch_missing,
 sum(missing(curcd)) as curcd_missing,sum(missing(curncd)) as curncd_missing,
 sum(not missing(prcc_f) and prcc_f<0) as negative_prccf,
 sum(not missing(prcc_f) and prcc_f=0) as zero_prccf
 from raw0;
 select count(*) as duplicate_gvkey_years format=comma12.,sum(nrows-1) as extra_rows format=comma12. from dupkey;
 select curcd,curncd,count(*) as n format=comma12. from raw0 group by curcd,curncd order by curcd,curncd;
 select fyear,count(*) as raw_n format=comma12.,sum(missing(sich)) as sic_missing,
 sum(missing(xrd)) as xrd_missing,sum(missing(dpc)) as dpc_missing,
 sum(missing(dlcch)) as dlcch_missing,sum(missing(ivaco)) as ivaco_missing,
 sum(missing(siv)) as siv_missing from raw0 group by fyear order by fyear;
quit;

data link0; set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
 if linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno); run;
proc freq data=ccm.ccmxpf_linktable;
 where missing(linkdt);
 tables linkdt / missing;
run;
proc freq data=ccm.ccmxpf_linktable;
 where missing(linkenddt);
 tables linkenddt / missing;
run;
data names0; set dsen.dsenames(keep=permno namedt nameendt shrcd siccd exchcd); run;
data msf0; set crsp.msf(keep=permno date prc ret retx shrout);
 where date<=mdy(12,31,2003); run;

/* Current-period company market value and the longer historical listing origin are separate joins. */
proc sql;
 create table linked as select distinct a.gvkey,a.fyear,a.datadate,l.lpermno
 from funda a inner join link0 l on a.gvkey=l.gvkey
 and (missing(l.linkdt) or l.linkdt<=a.datadate)
 and (missing(l.linkenddt) or l.linkenddt>=a.datadate);
 create table fye0 as select distinct b.gvkey,b.fyear,b.datadate,b.lpermno,m.date,
 abs(m.prc) as crsp_prc,m.shrout as crsp_shares,abs(m.prc)*m.shrout/1000 as mvsec
 from linked b inner join msf0 m on b.lpermno=m.permno
 inner join names0 n on n.permno=m.permno
 and (missing(n.namedt) or n.namedt<=m.date)
 and (missing(n.nameendt) or n.nameendt>=m.date) and n.shrcd in (10,11)
 where year(m.date)=year(b.datadate) and month(m.date)=month(b.datadate)
 and not missing(m.prc) and not missing(m.shrout);
 create table crspmv as select gvkey,fyear,datadate,sum(mvsec) as mve_crsp,
 count(distinct lpermno) as crsp_permnos from fye0 group by gvkey,fyear,datadate;
 create table pricecheck as select a.gvkey,a.fyear,a.datadate,a.curcd,a.curncd,
 abs(a.prcc_f) as comp_price,a.csho as comp_shares,p.crsp_prc,p.crsp_shares,
 abs(p.crsp_prc-abs(a.prcc_f))/abs(a.prcc_f) as rel_price_gap
 from funda a inner join fye0 p on a.gvkey=p.gvkey and a.fyear=p.fyear and a.datadate=p.datadate
 where a.curcd='USD' and a.curncd='USD' and not missing(a.prcc_f) and abs(a.prcc_f)>0;
 create table permfirst as select m.permno,min(m.date) as first_crsp
 from msf0 m inner join names0 n on n.permno=m.permno
 and (missing(n.namedt) or n.namedt<=m.date)
 and (missing(n.nameendt) or n.nameendt>=m.date) and n.shrcd in (10,11)
 group by m.permno;
 create table agecand as select a.gvkey,a.fyear,a.datadate,l.lpermno,l.linkdt,l.linkenddt,
 p.first_crsp,
 case when not missing(l.linkdt) and l.linkdt>p.first_crsp then l.linkdt
      else p.first_crsp end as link_first
 from funda a inner join link0 l on a.gvkey=l.gvkey
 and (missing(l.linkdt) or l.linkdt<=a.datadate)
 inner join permfirst p on l.lpermno=p.permno and p.first_crsp<=a.datadate;
 create table age0 as select gvkey,fyear,datadate,min(link_first) as first_crsp
 from agecand where missing(linkenddt) or linkenddt>=link_first
 group by gvkey,fyear,datadate;
 create table ann0 as select a.*,c.mve_crsp,c.crsp_permnos,g.first_crsp
 from funda a left join crspmv c on a.gvkey=c.gvkey and a.fyear=c.fyear and a.datadate=c.datadate
 left join age0 g on a.gvkey=g.gvkey and a.fyear=g.fyear and a.datadate=g.datadate;
quit;

/* Fiscal-year lagged accounting and market values retain their actual dates. */
proc sql;
 create table ann1 as select a.*,p.at as at_lag,
        p.csho*abs(coalesce(p.prcc_f,0)) as mve_comp_lag,p.mve_crsp as mve_crsp_lag
 from ann0 a left join ann0 p on a.gvkey=p.gvkey and p.fyear=a.fyear-1;
 create table ann2 as select a.*, f.ff48
 from ann1 a left join ffmap f on a.sich between f.siclo and f.sichi;
quit;
data ann3;
 set ann2;
 if not missing(at) and not missing(at_lag) and at>0 and at_lag>0 then avg_at=(at+at_lag)/2;
 else avg_at=.;
 if nmiss(capx,aqc,xrd,sppe,dpc)=0 and avg_at>0 then inew=(capx+aqc+xrd-sppe-dpc)/avg_at;
 if nmiss(capx,aqc,sppe,dpc)=0 and avg_at>0 then inew_xrd0=(capx+aqc+coalesce(xrd,0)-sppe-dpc)/avg_at;
 if nmiss(capx,aqc,xrd,sppe)=0 and avg_at>0 then inew_dpc0=(capx+aqc+xrd-sppe-coalesce(dpc,0))/avg_at;
 if nmiss(capx,aqc,sppe)=0 and avg_at>0 then inew_both0=(capx+aqc+coalesce(xrd,0)-sppe-coalesce(dpc,0))/avg_at;
 if nmiss(oancf,dpc,xrd)=0 and avg_at>0 then cfaip=(oancf-dpc+xrd)/avg_at;
 if nmiss(oancf,dpc)=0 and avg_at>0 then cfaip_xrd0=(oancf-dpc+coalesce(xrd,0))/avg_at;
 if nmiss(oancf,xrd)=0 and avg_at>0 then cfaip_dpc0=(oancf-coalesce(dpc,0)+xrd)/avg_at;
 if nmiss(oancf)=0 and avg_at>0 then cfaip_both0=(oancf-coalesce(dpc,0)+coalesce(xrd,0))/avg_at;
 if nmiss(ceq,dvc,oiadp,csho,prcc_f)=0 then do;
   if csho>0 and abs(prcc_f)>0
     then vp=((1-1.24*.12)*ceq+1.24*(1+.12)*oiadp-1.24*.12*dvc)/(csho*abs(prcc_f));
 end;
 if nmiss(dlc,dltt,ceq)=0 and dlc+dltt+ceq ne 0 then lev=(dlc+dltt)/(dlc+dltt+ceq);
 if nmiss(che,at)=0 and at>0 then cash=che/at;
 if at>0 then size=log(at);
 if not missing(first_crsp) and datadate>first_crsp then years_listed=(datadate-first_crsp)/365.25;
 if years_listed>0 then age=log(years_listed);
 if not missing(mve_crsp) and not missing(mve_crsp_lag) and mve_crsp_lag>0
   then stockret_crsp=(mve_crsp-mve_crsp_lag)/mve_crsp_lag;
 if not missing(prcc_f) then do;
   if not missing(csho) and csho>0 and abs(prcc_f)>0 then mve_comp=csho*abs(prcc_f);
 end;
 if not missing(mve_comp) and not missing(mve_comp_lag) and mve_comp_lag>0
   then stockret_comp=(csho*abs(prcc_f)-mve_comp_lag)/mve_comp_lag;
run;

proc sql;
 select fyear,count(*) as matched_market_values format=comma12.,
 count(mve_crsp) as crsp_company_mv format=comma12.,count(mve_comp) as compustat_mv format=comma12.,
 median(mve_crsp/mve_comp) as median_crsp_to_comp_mv format=8.3,
 mean(mve_crsp/mve_comp) as mean_crsp_to_comp_mv format=8.3,
 sum(abs(mve_crsp/mve_comp-1)<=.10) as within_ten_percent format=comma12.,
 sum(crsp_permnos>1) as multiple_crsp_classes format=comma12.
 from ann3 where curcd='USD' and curncd='USD' and mve_crsp>0 and mve_comp>0
 group by fyear order by fyear;
 select fyear,count(*) as linked_price_rows format=comma12.,
 sum(rel_price_gap<=.10) as within_ten_percent format=comma12.,
 median(rel_price_gap) as median_relative_price_gap format=8.3,
 sum(case when not missing(comp_shares) and comp_shares>0 and
   crsp_shares/1000/comp_shares between .9 and 1.1 then 1 else 0 end)
   as share_counts_within_ten_percent format=comma12.
 from pricecheck group by fyear order by fyear;
quit;

proc sql;
 create table model0 as select a.*,p.vp as vp_lag,p.lev as lev_lag,p.cash as cash_lag,
 p.age as age_lag,p.size as size_lag,p.inew as inew_lag,
 p.inew_xrd0 as inew_xrd0_lag,p.inew_dpc0 as inew_dpc0_lag,p.inew_both0 as inew_both0_lag,
 p.stockret_comp as stockret_comp_lag,p.stockret_crsp as stockret_crsp_lag,
 p.curcd as curcd_lag,p.curncd as curncd_lag,
 q.curcd as curcd_lag2,q.curncd as curncd_lag2
 from ann3 a left join ann3 p on a.gvkey=p.gvkey and p.fyear=a.fyear-1
 left join ann3 q on a.gvkey=q.gvkey and q.fyear=a.fyear-2;
quit;
data model0;
 set model0;
 if missing(curcd) or missing(curcd_lag) or missing(curcd_lag2) or
    missing(curncd) or missing(curncd_lag) or missing(curncd_lag2) then currency_chain=0;
 else if curcd=curcd_lag and curcd_lag=curcd_lag2 and
    curncd=curncd_lag and curncd_lag=curncd_lag2 then currency_chain=1;
 else currency_chain=0;
 if currency_chain=1 and curcd_lag=curncd_lag and curcd='USD' then currency_ok=1;
 else currency_ok=0;
 if missing(sich) then finance=.;
 else if sich>=6000 and sich<=6999 then finance=1;
 else finance=0;
 if fyear>=1988 and fyear<=2002 and finance=0 then base_nonfin=1; else base_nonfin=0;
 if base_nonfin=1 and currency_ok=1 then stage_usd=1; else stage_usd=0;
 if stage_usd=1 and not missing(ff48) then stage_industry=1; else stage_industry=0;
 if stage_industry=1 and not missing(inew) then stage_inew=1; else stage_inew=0;
 if stage_inew=1 and not missing(vp_lag) then stage_vp=1; else stage_vp=0;
 if stage_vp=1 and nmiss(lev_lag,cash_lag,age_lag,size_lag)=0 then stage_controls=1; else stage_controls=0;
 if stage_controls=1 and nmiss(inew_lag,stockret_comp_lag)=0 then support0=1; else support0=0;
 if fyear>=1988 and fyear<=2002 and finance=0 and currency_ok=1 and
   nmiss(inew_xrd0,vp_lag,lev_lag,cash_lag,age_lag,size_lag,inew_xrd0_lag,stockret_comp_lag,ff48)=0
   then support_xrd0=1; else support_xrd0=0;
 if fyear>=1988 and fyear<=2002 and finance=0 and currency_ok=1 and
   nmiss(inew_dpc0,vp_lag,lev_lag,cash_lag,age_lag,size_lag,inew_dpc0_lag,stockret_comp_lag,ff48)=0
   then support_dpc0=1; else support_dpc0=0;
 if fyear>=1988 and fyear<=2002 and finance=0 and currency_ok=1 and
   nmiss(inew_both0,vp_lag,lev_lag,cash_lag,age_lag,size_lag,inew_both0_lag,stockret_comp_lag,ff48)=0
   then support_both0=1; else support_both0=0;
run;

proc univariate data=model0(where=(support0=1)) noprint;
 var vp_lag; output out=vppctl pctlpts=1 99 pctlpre=vp_p;
run;
proc univariate data=model0(where=(support_xrd0=1)) noprint;
 var vp_lag; output out=vpxctl pctlpts=1 99 pctlpre=vpx_p;
run;
data model1;
 if _n_=1 then set vppctl;
 if _n_=1 then set vpxctl;
 set model0;
 if vp_lag<vp_p1 then vp_lag_w=vp_p1;
 else if vp_lag>vp_p99 then vp_lag_w=vp_p99; else vp_lag_w=vp_lag;
 if vp_lag<vpx_p1 then vp_lag_w_xrd0=vpx_p1;
 else if vp_lag>vpx_p99 then vp_lag_w_xrd0=vpx_p99; else vp_lag_w_xrd0=vp_lag;
run;
proc glm data=model1(where=(support0=1));
 class fyear ff48;
 model inew=vp_lag_w lev_lag cash_lag age_lag size_lag stockret_comp_lag inew_lag fyear ff48;
 output out=fit0 p=inew_hat r=inew_resid;
quit;
proc glm data=model1(where=(support_xrd0=1));
 class fyear ff48;
 model inew_xrd0=vp_lag_w_xrd0 lev_lag cash_lag age_lag size_lag stockret_comp_lag inew_xrd0_lag fyear ff48;
 output out=fitx p=inew_hat_xrd0 r=inew_resid_xrd0;
quit;
proc sql;
 create table score0 as select a.*,b.inew_hat,b.inew_resid,
 c.inew_hat_xrd0,c.inew_resid_xrd0
 from model1 a left join fit0 b on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate
 left join fitx c on a.gvkey=c.gvkey and a.fyear=c.fyear and a.datadate=c.datadate;
quit;
data screen0;
 set score0;
 if nmiss(cfaip,inew_hat)=0 then fcf=cfaip-inew_hat;
 if nmiss(cfaip_xrd0,inew_hat_xrd0)=0 then fcf_xrd0=cfaip_xrd0-inew_hat_xrd0;
 if nmiss(prstkc,dv,sstk)=0 and avg_at>0 then dequity=(prstkc+dv-sstk)/avg_at;
 if nmiss(dltr,dltis,dlcch)=0 and avg_at>0 then ddebtt=(dltr-dltis-dlcch)/avg_at;
 if nmiss(chech,ivstch)=0 and avg_at>0 then dfinasset=(chech-ivstch)/avg_at;
 if nmiss(ivch,siv)=0 and avg_at>0 then otherinv=(ivch-siv)/avg_at;
 if nmiss(ivaco,fiao,exre)=0 and avg_at>0 then otheruse=(-ivaco-fiao-exre)/avg_at;
 if nmiss(fcf,inew_resid,dequity,ddebtt,dfinasset,otherinv,otheruse)=0 then
   identity_gap=fcf-(inew_resid+dequity+ddebtt+dfinasset+otherinv+otheruse);
 if support0=1 and nmiss(fcf,inew_resid,dequity,ddebtt,dfinasset,otherinv,otheruse)=0 and
   abs(fcf)<=1 and abs(inew_resid)<=1 and abs(dequity)<=1 and abs(ddebtt)<=1 and
   abs(dfinasset)<=1 and abs(otherinv)<=1 and abs(otheruse)<=1 then eligible=1;
 else eligible=0;
 if nmiss(fcf,inew_resid,dequity,dfinasset,otherinv,otheruse)=0 and avg_at>0 then do;
   ddebtt0=(coalesce(dltr,0)-coalesce(dltis,0)-coalesce(dlcch,0))/avg_at;
   if support0=1 and abs(fcf)<=1 and abs(inew_resid)<=1 and abs(dequity)<=1 and
      abs(ddebtt0)<=1 and abs(dfinasset)<=1 and abs(otherinv)<=1 and abs(otheruse)<=1
      then eligible_debt0=1;
   else eligible_debt0=0;
 end;
 if nmiss(fcf,inew_resid)=0 and avg_at>0 then do;
   dequity0=(coalesce(prstkc,0)+coalesce(dv,0)-coalesce(sstk,0))/avg_at;
   ddebtt_all0=(coalesce(dltr,0)-coalesce(dltis,0)-coalesce(dlcch,0))/avg_at;
   dfinasset0=(coalesce(chech,0)-coalesce(ivstch,0))/avg_at;
   otherinv0=(coalesce(ivch,0)-coalesce(siv,0))/avg_at;
   otheruse0=(-coalesce(ivaco,0)-coalesce(fiao,0)-coalesce(exre,0))/avg_at;
   if support0=1 and abs(fcf)<=1 and abs(inew_resid)<=1 and abs(dequity0)<=1 and
      abs(ddebtt_all0)<=1 and abs(dfinasset0)<=1 and abs(otherinv0)<=1 and abs(otheruse0)<=1
      then eligible_alluse0=1;
   else eligible_alluse0=0;
 end;
 if support_xrd0=1 and nmiss(fcf_xrd0,inew_resid_xrd0,dequity,ddebtt,dfinasset,otherinv,otheruse)=0 and
   abs(fcf_xrd0)<=1 and abs(inew_resid_xrd0)<=1 and abs(dequity)<=1 and abs(ddebtt)<=1 and
   abs(dfinasset)<=1 and abs(otherinv)<=1 and abs(otheruse)<=1 then eligible_xrd0=1;
 else eligible_xrd0=0;
run;

proc sql;
 select fyear,count(*) as raw_n format=comma12.,sum(base_nonfin=1) as base_nonfin,
 sum(currency_chain=1) as stable_currency,sum(currency_ok=1) as usd_codes_support,
 sum(stage_industry=1) as industry_support,sum(stage_inew=1) as inew_support,
 sum(stage_vp=1) as vp_support,sum(stage_controls=1) as controls_support,
 sum(support0=1) as support_strict,
 sum(support_xrd0=1) as support_xrd_zero,sum(support_dpc0=1) as support_dpc_zero,
 sum(support_both0=1) as support_both_zero
 from model0 where fyear>=1988 and fyear<=2002 group by fyear order by fyear;
 select sum(support0=1) as support_strict_n,sum(support_xrd0=1) as support_xrd_zero_n,
 sum(support_dpc0=1) as support_dpc_zero_n,sum(support_both0=1) as support_both_zero_n,
 sum(support0=1 and missing(inew_lag)) as lag_inew_missing,
 sum(support0=1 and missing(stockret_comp_lag)) as lag_comp_return_missing
 from model0 where fyear>=1988 and fyear<=2002;
 select sum(support0=1 and missing(xrd)) as xrd_missing,sum(support0=1 and missing(dpc)) as dpc_missing,
 sum(support0=1 and missing(prstkc)) as prstkc_missing,sum(support0=1 and missing(dv)) as dv_missing,
 sum(support0=1 and missing(sstk)) as sstk_missing,sum(support0=1 and missing(dltr)) as dltr_missing,
 sum(support0=1 and missing(dltis)) as dltis_missing,sum(support0=1 and missing(dlcch)) as dlcch_missing,
 sum(support0=1 and missing(chech)) as chech_missing,sum(support0=1 and missing(ivstch)) as ivstch_missing,
 sum(support0=1 and missing(ivch)) as ivch_missing,sum(support0=1 and missing(siv)) as siv_missing,
 sum(support0=1 and missing(ivaco)) as ivaco_missing,sum(support0=1 and missing(fiao)) as fiao_missing,
 sum(support0=1 and missing(exre)) as exre_missing,
 sum(support0=1 and nmiss(prstkc,dv,sstk)=0) as equity_complete,
 sum(support0=1 and nmiss(dltr,dltis,dlcch)=0) as debt_complete,
 sum(support0=1 and nmiss(chech,ivstch)=0) as finasset_complete,
 sum(support0=1 and nmiss(ivch,siv)=0) as otherinv_complete,
 sum(support0=1 and nmiss(ivaco,fiao,exre)=0) as other_complete,
 sum(support0=1 and nmiss(prstkc,dv,sstk,dltr,dltis,dlcch,chech,ivstch,ivch,siv,ivaco,fiao,exre)=0) as all_uses_complete
 from model0 where fyear>=1988 and fyear<=2002;
 select sum(support0) as iv_prefit_n format=comma12.,sum(eligible) as table3_strict_n format=comma12.,
 sum(eligible_debt0) as debt_zero_n format=comma12.,
 sum(eligible_debt0)-sum(eligible) as debt_zero_additional format=comma12.,
 sum(eligible_alluse0) as all_use_zero_n format=comma12.,
 sum(eligible_xrd0) as xrd_zero_n format=comma12.
 from screen0;
 select sum(support0=1 and missing(dlcch) and nmiss(fcf,inew_resid,dequity,dfinasset,otherinv,otheruse)=0)
   as debt_candidate_other_complete,
 sum(support0=1 and nmiss(fcf,inew_resid,dequity,dfinasset,otherinv,otheruse)=0)
   as other_complete_before_debt
 from screen0;
 select fyear,count(*) as support_n format=comma12.,sum(eligible) as table3_n format=comma12.,
 sum(eligible_debt0) as debt_zero_n format=comma12.,sum(eligible_alluse0) as all_use_zero_n format=comma12.,
 sum(eligible_xrd0) as xrd_zero_n format=comma12.
 from screen0 where support0=1 or support_xrd0=1 group by fyear order by fyear;
 select curcd,curncd,count(*) as n format=comma12. from screen0 where eligible=1 group by curcd,curncd;
 select count(*) as identity_n format=comma12.,max(abs(identity_gap)) as max_abs_identity_gap,
 mean(abs(identity_gap)) as mean_abs_identity_gap,sum(identity_gap) as signed_identity_gap
 from screen0 where eligible=1 and not missing(identity_gap);
quit;
proc sql;
 create table topinew as select fyear,avg_at,capx,aqc,xrd,sppe,dpc,
 capx+aqc+xrd-sppe-dpc as inew_numerator,inew,
 (capx+aqc+xrd-sppe-dpc)/avg_at as inew_recomputed,
 inew-(capx+aqc+xrd-sppe-dpc)/avg_at as inew_formula_gap
 from model0 where support0=1 and inew=(select max(inew) from model0 where support0=1);
quit;
proc print data=topinew noobs;
 var fyear avg_at capx aqc xrd sppe dpc inew_numerator inew inew_recomputed inew_formula_gap;
run;
proc univariate data=screen0(where=(eligible=1)); var inew cfaip fcf inew_resid; run;

data out.sample;
 set screen0;
 if support0=1 or support_xrd0=1 or support_dpc0=1 or support_both0=1;
 keep gvkey fyear datadate sich ff48 curcd curncd curcd_lag curncd_lag curcd_lag2 curncd_lag2
   inew inew_xrd0 inew_dpc0 inew_both0 inew_hat inew_resid inew_hat_xrd0 inew_resid_xrd0
   cfaip cfaip_xrd0 cfaip_dpc0 cfaip_both0 fcf fcf_xrd0 identity_gap
   dequity ddebtt dfinasset otherinv otheruse ddebtt0
   vp_lag vp_lag_w vp_lag_w_xrd0 lev_lag cash_lag age_lag size_lag
   stockret_comp_lag stockret_crsp_lag inew_lag inew_xrd0_lag inew_dpc0_lag inew_both0_lag
   support0 support_xrd0 support_dpc0 support_both0 eligible eligible_debt0 eligible_alluse0 eligible_xrd0
   currency_chain currency_ok avg_at mve_crsp crsp_permnos;
run;
proc contents data=out.sample; run;
