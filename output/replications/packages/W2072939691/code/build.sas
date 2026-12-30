options errorabend nodate nonumber nocenter linesize=180 pagesize=70;

/* Verify the exact prepared input bindings before opening any source tables. */
data _null_;
  length root expected actual $2048;
  root = sysget('ACCTREPL_SAS_ROOT');
  expected = catx('/', root, 'comp/d_na/funda.sas7bdat');
  actual = sysget('ACCTREPL_INPUT_1');
  if actual ne expected then do; putlog 'ERROR: Compustat binding mismatch.'; abort cancel; end;
  expected = catx('/', root, 'crsp/a_ccm/ccmxpf_linktable.sas7bdat');
  actual = sysget('ACCTREPL_INPUT_2');
  if actual ne expected then do; putlog 'ERROR: CCM binding mismatch.'; abort cancel; end;
  expected = catx('/', root, 'crsp/a_stock/dsenames.sas7bdat');
  actual = sysget('ACCTREPL_INPUT_3');
  if actual ne expected then do; putlog 'ERROR: DSENAMES binding mismatch.'; abort cancel; end;
  expected = catx('/', root, 'comp/d_na/company/co_industry.sas7bdat');
  actual = sysget('ACCTREPL_INPUT_4');
  if actual ne expected then do; putlog 'ERROR: CO_INDUSTRY binding mismatch.'; abort cancel; end;
  expected = catx('/', root, 'comp/d_na/company/company.sas7bdat');
  actual = sysget('ACCTREPL_INPUT_5');
  if actual ne expected then do; putlog 'ERROR: COMPANY binding mismatch.'; abort cancel; end;
run;

libname cmp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname co  "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

/* Standard-format annual Compustat observations cover adjacent-year support. */
data work.funda0;
  set cmp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt curcd sich au
      at act che lct dlc txp dp sale revt rect ppent oancf ib ni lt dltt csho ajex
      prcc_f epsfi epsfx ceq seq
      where=(fyear>=1981 and fyear<=2004 and indfmt='INDL' and consol='C'
             and popsrc='D' and datafmt='STD'));
  length au_num 8;
  if not missing(au) and verify(strip(au),'0123456789')=0 then au_num=input(strip(au),best32.);
  else au_num=.;
  curcd=upcase(strip(curcd));
run;

/* Ambiguous duplicate firm-years are counted and withheld from temporal joins. */
proc sql;
  create table work.keycnt as
  select f.gvkey, f.fyear, count(*) as nrow
  from work.funda0 as f
  group by f.gvkey, f.fyear;
  create table work.funda1 as
  select f.*
  from work.funda0 as f inner join work.keycnt as k
    on f.gvkey=k.gvkey and f.fyear=k.fyear
  where k.nrow=1;
quit;

/* Exact-date historical SIC fallback: only a unique valid dated SIC is eligible. */
data work.links;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt
      where=(linktype in ('LC','LU') and linkprim in ('P','C')
             and (missing(linkdt) or linkdt<='31DEC2005'd)
             and (missing(linkenddt) or linkenddt>='01JAN1981'd)));
  if lpermno>0;
run;
data work.dsnames;
  set crp.dsenames(keep=permno namedt nameendt siccd
      where=((missing(namedt) or namedt<='31DEC2005'd)
             and (missing(nameendt) or nameendt>='01JAN1981'd)));
  if siccd>=100 and siccd<=9899;
run;
proc sql;
  create table work.sic_pairs as
  select distinct f.gvkey, f.datadate, d.siccd
  from work.funda1 as f
  inner join work.links as l
    on f.gvkey=l.gvkey
   and (missing(l.linkdt) or l.linkdt<=f.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  inner join work.dsnames as d
    on d.permno=l.lpermno
   and (missing(d.namedt) or d.namedt<=f.datadate)
   and (missing(d.nameendt) or d.nameendt>=f.datadate);
  create table work.sic_crsp as
  select p.gvkey, p.datadate, count(distinct p.siccd) as n_sic_crsp,
         min(p.siccd) as sic_crsp
  from work.sic_pairs as p
  group by p.gvkey, p.datadate;
quit;

/* Checked nonprimary industry tables are kept only for coverage/disagreement diagnostics. */
data work.coind0;
  set co.co_industry(keep=gvkey datadate year fyr consol popsrc sich
      where=(year>=1981 and year<=2004 and consol='C' and popsrc='D'));
run;
proc sql;
  create table work.coind1 as
  select c.gvkey, c.datadate, count(distinct c.sich) as n_co_sic,
         min(c.sich) as co_sich
  from work.coind0 as c
  group by c.gvkey, c.datadate;
quit;
data work.company0;
  set co.company(keep=gvkey sic);
  length static_sic 8;
  if not missing(sic) and verify(strip(sic),'0123456789')=0 then static_sic=input(strip(sic),best32.);
  else static_sic=.;
  keep gvkey static_sic;
run;
proc sql;
  create table work.company1 as
  select c.gvkey, min(c.static_sic) as static_sic,
         count(distinct c.static_sic) as n_static_sic
  from work.company0 as c
  group by c.gvkey;
  create table work.company2 as
  select c.gvkey, c.static_sic
  from work.company1 as c
  where c.n_static_sic=1;
  create table work.sicdata as
  select f.*, x.n_sic_crsp, x.sic_crsp, c.n_co_sic, c.co_sich, s.static_sic
  from work.funda1 as f
  left join work.sic_crsp as x on f.gvkey=x.gvkey and f.datadate=x.datadate
  left join work.coind1 as c on f.gvkey=c.gvkey and f.datadate=c.datadate
  left join work.company2 as s on f.gvkey=s.gvkey;
quit;
data work.sicdata;
  set work.sicdata;
  length sic_source 8;
  if sich>=100 and sich<=9899 then do; sic_use=sich; sic_source=1; end;
  else if sich=9999 then do; sic_use=9999; sic_source=1; end;
  else if n_sic_crsp=1 then do; sic_use=sic_crsp; sic_source=2; end;
  else do; sic_use=.; sic_source=0; end;
  if not missing(sic_use) then sic2=floor(sic_use/100); else sic2=.;
run;

/* One fiscal-year-end month across the extended 1983-2003 analysis period. */
proc sql;
  create table work.fye as
  select s.gvkey, min(s.fyr) as min_fyr, max(s.fyr) as max_fyr,
         count(*)-count(s.fyr) as nmiss_fyr
  from work.sicdata as s
  where s.fyear>=1983 and s.fyear<=2003
  group by s.gvkey;
  create table work.rawpanel as
  select s.*, f.min_fyr, f.max_fyr, f.nmiss_fyr,
         (f.nmiss_fyr=0 and f.min_fyr=f.max_fyr) as stable_fye
  from work.sicdata as s left join work.fye as f on s.gvkey=f.gvkey;
quit;

/* Bring only adjacent annual values; later construction guards date, FYE and currency. */
proc sql;
  create table work.adj as
  select a.*,
         p.datadate as prev_date, p.fyr as prev_fyr, p.curcd as prev_cur,
         p.at as prev_at, p.act as prev_act, p.che as prev_che, p.lct as prev_lct,
         p.dlc as prev_dlc, p.txp as prev_txp, p.ni as prev_ni, p.ib as prev_ib,
         p.sale as prev_sale, p.revt as prev_revt, p.rect as prev_rect,
         p.ppent as prev_ppent, p.csho as prev_csho, p.ajex as prev_ajex,
         p.au_num as prev_au,
         n.datadate as next_date, n.fyr as next_fyr, n.curcd as next_cur,
         n.au_num as next_au
  from work.rawpanel as a
  left join work.rawpanel as p on a.gvkey=p.gvkey and p.fyear=a.fyear-1
  left join work.rawpanel as n on a.gvkey=n.gvkey and n.fyear=a.fyear+1;
quit;

data work.tac0;
  set work.adj;
  length wc tac cfo_ib cfo_ni cfo_oancf 8;
  wc=.; tac=.; cfo_ib=.; cfo_ni=.; cfo_oancf=.;
  if not missing(datadate) and not missing(prev_date) and prev_date<datadate
     and fyr=prev_fyr and curcd='USD' and prev_cur='USD'
     and nmiss(act,che,lct,dlc,txp,dp,prev_act,prev_che,prev_lct,prev_dlc,prev_txp)=0 then do;
    wc=(act-prev_act)-(che-prev_che)-((lct-prev_lct)-(dlc-prev_dlc)-(txp-prev_txp));
    tac=wc-dp;
  end;
  if not missing(tac) and not missing(ib) then cfo_ib=ib-tac;
  if not missing(tac) and not missing(ni) then cfo_ni=ni-tac;
  if curcd='USD' and not missing(oancf) then cfo_oancf=oancf;
  if not missing(prev_at) and prev_at>0 and not missing(cfo_ib) then cfo_at=cfo_ib/prev_at;
  else cfo_at=.;
  if not missing(prev_at) and prev_at>0 and not missing(cfo_ni) then cfo_ni_at=cfo_ni/prev_at;
  else cfo_ni_at=.;
  if not missing(prev_at) and prev_at>0 and prev_cur='USD' and not missing(cfo_oancf) then cfo_oancf_at=cfo_oancf/prev_at;
  else cfo_oancf_at=.;
  if not missing(prev_at) and prev_at>0 and not missing(tac) then tac_at=tac/prev_at;
  else tac_at=.;
  if not missing(prev_at) and prev_at>0 and nmiss(act,che,lct,dlc,txp,dp)=0 then inv_at=1/prev_at;
  else inv_at=.;
  if not missing(prev_at) and prev_at>0 and nmiss(sale,prev_sale,rect,prev_rect)=0 then
    dsale_at=((sale-prev_sale)-(rect-prev_rect))/prev_at;
  else dsale_at=.;
  if not missing(prev_at) and prev_at>0 and not missing(ppent) then ppe_at=ppent/prev_at;
  else ppe_at=.;
run;

proc sql;
  create table work.eqdata as
  select a.*, p.cfo_ib as prev_cfo_ib, p.cfo_ni as prev_cfo_ni,
         p.cfo_oancf as prev_cfo_oancf, p.prev_cur as prev2_cur, p.prev_fyr as prev2_fyr
  from work.tac0 as a
  left join work.tac0 as p on a.gvkey=p.gvkey and p.fyear=a.fyear-1;
quit;
data work.eqdata;
  set work.eqdata;
  if fyear>=1983 and fyear<=2003 and stable_fye=1 and not missing(sic2)
     and curcd='USD' and prev_cur='USD' and prev2_cur='USD'
     and fyr=prev_fyr and prev_fyr=prev2_fyr and nmiss(cfo_ib,prev_cfo_ib,prev_at)=0
     and prev_at>0 then dcfo_at=(cfo_ib-prev_cfo_ib)/prev_at;
  else dcfo_at=.;
  eq2_ok=(fyear>=1983 and fyear<=2003 and stable_fye=1 and at>=1 and ceq>=0
          and curcd='USD' and not missing(sic_use) and sic_use ne 9999
          and not (sic_use>=4000 and sic_use<=4999)
          and not (sic_use>=5999 and sic_use<=7000)
          and nmiss(tac_at,inv_at,dsale_at,ppe_at,dcfo_at)=0);
run;

/* Eq. (2): no added intercept; cells with fewer than 20 complete firms are not fit. */
proc summary data=work.eqdata nway;
  where eq2_ok=1;
  class fyear sic2;
  var tac_at;
  output out=work.celln(drop=_type_ _freq_) n=cell_n;
run;
proc sql;
  create table work.eqfit as
  select e.* from work.eqdata as e inner join work.celln as c
    on e.fyear=c.fyear and e.sic2=c.sic2
  where e.eq2_ok=1 and c.cell_n>=20;
quit;
proc sort data=work.eqfit; by fyear sic2 gvkey; run;
proc reg data=work.eqfit noprint;
  by fyear sic2;
  model tac_at=inv_at dsale_at ppe_at dcfo_at / noint;
  output out=work.eqout p=ndac r=dac;
quit;

proc sql;
  create table work.withdac as
  select e.*, r.ndac, r.dac
  from work.eqdata as e left join work.eqout as r
    on e.gvkey=r.gvkey and e.fyear=r.fyear and e.sic2=r.sic2;
  create table work.lagged as
  select a.*, p.dac as dac_lag_raw, p.datadate as dac_lag_date
  from work.withdac as a
  left join work.withdac as p on a.gvkey=p.gvkey and p.fyear=a.fyear-1;
quit;

data work.analysis0;
  set work.lagged;
  length b6 8 lev_debt lev_lt size sales_log pe sac_abs lac_abs loss shri shrd shri_eq10 shrd_eq10 shri_ajex_eq10 shrd_ajex_eq10 8;
  analysis=(fyear>=1984 and fyear<=2003);
  audited=(au_num>=1 and au_num<=27);
  b6=.; if au_num>=1 and au_num<=8 then b6=1;
  else if au_num>=9 and au_num<=27 then b6=0;
  if at>=1 and nmiss(dlc,dltt)=0 then lev_debt=(dlc+dltt)/at; else lev_debt=.;
  if at>=1 and not missing(lt) then lev_lt=lt/at; else lev_lt=.;
  if at>0 then size=log(at); else size=.;
  if sale>0 then sales_log=log(sale); else sales_log=.;
  if sale>0 and not missing(wc) then sac_abs=abs(wc)/sale; else sac_abs=.;
  if sale>0 and not missing(dp) then lac_abs=abs(dp)/sale; else lac_abs=.;
  if nmiss(prcc_f,epsfi)=0 and epsfi ne 0 then pe=prcc_f/epsfi; else pe=.;
  loss=.; if nmiss(ni,prev_ni,prev_at)=0 and prev_at>0 and prev_cur='USD' then
    loss=(ni/prev_at<0 and abs(ni-prev_ni)/prev_at>0.10);
  pe_epsfx=.; if nmiss(prcc_f,epsfx)=0 and epsfx ne 0 then pe_epsfx=prcc_f/epsfx;
  shri=.; shrd=.; shri_eq10=.; shrd_eq10=.; shrchg_raw=.;
  if nmiss(csho,prev_csho)=0 and prev_csho>0 then do;
    shrchg_raw=round(csho/prev_csho-1,1e-12);
    shri=(shrchg_raw>0.10);
    shrd=(shrchg_raw<-0.10);
    shri_eq10=(shrchg_raw=0.10);
    shrd_eq10=(shrchg_raw=-0.10);
  end;
  shri_ajex=.; shrd_ajex=.; shri_ajex_eq10=.; shrd_ajex_eq10=.; shrchg_ajex=.;
  if nmiss(csho,prev_csho,ajex,prev_ajex)=0 and prev_csho>0 and ajex>0 and prev_ajex>0 then do;
    shrchg_ajex=round((csho/prev_csho)*(ajex/prev_ajex)-1,1e-12);
    shri_ajex=(shrchg_ajex>0.10);
    shrd_ajex=(shrchg_ajex<-0.10);
    shri_ajex_eq10=(shrchg_ajex=0.10);
    shrd_ajex_eq10=(shrchg_ajex=-0.10);
  end;
  newaud_raw=.; oldaud_raw=.; newaud_merge=.; oldaud_merge=.;
  newaud_strict=.; oldaud_strict=.;
  if au_num>=1 and au_num<=27 then do;
    if prev_au>=1 and prev_au<=27 and not missing(prev_date)
       and fyr=prev_fyr and datadate>prev_date then do;
      newaud_raw=(au_num ne prev_au);
      if au_num ne 9 and prev_au ne 9 then newaud_strict=(au_num ne prev_au);
      merger_same=0;
      if prev_au=2 and au_num=4 and datadate>='01OCT1989'd and prev_date<'01OCT1989'd then merger_same=1;
      if prev_au=8 and au_num=5 and datadate>='04DEC1989'd and prev_date<'04DEC1989'd then merger_same=1;
      if prev_au=3 and au_num=7 and datadate>='01JUL1998'd and prev_date<'01JUL1998'd then merger_same=1;
      newaud_merge=(newaud_raw=1 and merger_same=0);
    end;
    if next_au>=1 and next_au<=27 and not missing(next_date)
       and fyr=next_fyr and next_date>datadate then do;
      oldaud_raw=(au_num ne next_au);
      if au_num ne 9 and next_au ne 9 then oldaud_strict=(au_num ne next_au);
      merger_same=0;
      if au_num=2 and next_au=4 and next_date>='01OCT1989'd and datadate<'01OCT1989'd then merger_same=1;
      if au_num=8 and next_au=5 and next_date>='04DEC1989'd and datadate<'04DEC1989'd then merger_same=1;
      if au_num=3 and next_au=7 and next_date>='01JUL1998'd and datadate<'01JUL1998'd then merger_same=1;
      oldaud_merge=(oldaud_raw=1 and merger_same=0);
    end;
  end;
  baseok=(analysis=1 and stable_fye=1 and at>=1 and ceq>=0 and curcd='USD'
          and audited=1 and not missing(sic_use) and sic_use ne 9999
          and not (sic_use>=4000 and sic_use<=4999)
          and not (sic_use>=5999 and sic_use<=7000));
  if not missing(dac_lag_date) and dac_lag_date>=datadate then dac_lag_raw=.;
  if not missing(dac_lag_date) and fyr ne prev_fyr then dac_lag_raw=.;
  if baseok=0 then do; cfo_at=.; cfo_ni_at=.; end;
run;

proc summary data=work.analysis0 nway;
  where baseok=1 and not missing(cfo_at) and not missing(sic2);
  class fyear sic2;
  var cfo_at;
  output out=work.bench(drop=_type_ _freq_) median=med_cfo n=n_bench;
run;
proc sql;
  create table work.finaldata as
  select a.*, b.med_cfo, b.n_bench
  from work.analysis0 as a left join work.bench as b
    on a.fyear=b.fyear and a.sic2=b.sic2
  where a.fyear>=1983 and a.fyear<=2003 and (a.fyear=1983 or a.baseok=1);
quit;
data out.main;
  set work.finaldata;
  length cp_bench cg_bench tie_bench 8;
  cp_bench=.; cg_bench=.; tie_bench=.;
  if baseok=1 and nmiss(cfo_at,med_cfo)=0 then do;
    cp_bench=(cfo_at<med_cfo);
    cg_bench=(cfo_at>med_cfo);
    tie_bench=(cfo_at=med_cfo);
  end;
  label dac='Discretionary accruals scaled by lagged assets'
        b6='Big 6 auditor'
        lev_debt='Debt to assets (DLC plus DLTT)'
        lev_lt='Total liabilities to assets (LT)'
        size='Log total assets'
        cfo_at='Operating cash flow to lagged assets (IB minus TAC)'
        dac_lag_raw='Lagged discretionary accruals'
        shrd='Share decrease greater than 10 percent'
        shri='Share increase greater than 10 percent'
        newaud_raw='New auditor raw annual code change'
        oldaud_raw='Old auditor raw annual code change'
        newaud_merge='New auditor dated merger-continuity adjustment'
        oldaud_merge='Old auditor dated merger-continuity adjustment'
        cp_bench='Poor performance pre-screen SIC2-year benchmark'
        cg_bench='Good performance pre-screen SIC2-year benchmark'
        tie_bench='CFO equals pre-screen SIC2-year median'
        shri_eq10='Exact raw ten percent share increase'
        shrd_eq10='Exact raw ten percent share decrease'
        shri_ajex_eq10='Exact AJEX ten percent share increase'
        shrd_ajex_eq10='Exact AJEX ten percent share decrease'
        pe_epsfx='Price to EPS before extraordinary items';
run;

title 'W2072939691 aggregate construction and attrition diagnostics';
proc sql;
  select count(*) as standard_source_rows,
         count(distinct gvkey) as source_firms,
         sum(fyear>=1983 and fyear<=2003) as period_rows
  from work.funda0;
  select sum(nrow>1) as ambiguous_firm_year_keys,
         sum(case when nrow>1 then nrow else 0 end) as rows_in_ambiguous_keys
  from work.keycnt;
  select fyear, count(*) as eligible_firms,
         sum(b6=1) as big6, sum(b6=0) as nonbig6,
         sum(missing(sic_use)) as missing_sic,
         sum(missing(dac)) as missing_dac,
         sum(missing(dac_lag_raw)) as missing_lag_dac,
         sum(missing(cfo_at)) as missing_cfo,
         sum(cp_bench=1) as cp_benchmark,
         sum(cg_bench=1) as cg_benchmark,
         sum(tie_bench=1) as median_ties
  from out.main
  where analysis=1
  group by fyear
  order by fyear;
  select sum(baseok=1) as eligible_base_n,
         sum(baseok=1 and missing(dac)) as no_eq2_fit,
         sum(baseok=1 and missing(dac_lag_raw)) as no_lag_dac,
         sum(baseok=1 and missing(lev_debt)) as missing_debt,
         sum(baseok=1 and missing(sales_log)) as missing_sales,
         sum(baseok=1 and missing(pe)) as missing_pe,
         sum(baseok=1 and (missing(shri) or missing(shrd))) as missing_share_change,
         sum(baseok=1 and shri_eq10=1) as raw_exact_ten_pct_up,
         sum(baseok=1 and shrd_eq10=1) as raw_exact_ten_pct_down,
         sum(baseok=1 and shri_ajex_eq10=1) as ajex_exact_ten_pct_up,
         sum(baseok=1 and shrd_ajex_eq10=1) as ajex_exact_ten_pct_down,
         sum(baseok=1 and (missing(newaud_raw) or missing(oldaud_raw))) as missing_auditor_transition,
         sum(baseok=1 and cp_bench=1) as cp_prebenchmark,
         sum(baseok=1 and cg_bench=1) as cg_prebenchmark,
         sum(baseok=1 and tie_bench=1) as performance_ties
  from out.main;
quit;
proc means data=out.main n mean p50 min max;
  where analysis=1 and baseok=1;
  var sic_use sic_crsp co_sich static_sic cfo_at cfo_ni_at cfo_oancf_at
      lev_debt lev_lt shri shrd shri_ajex shrd_ajex shri_eq10 shrd_eq10 shri_ajex_eq10 shrd_ajex_eq10;
run;
proc freq data=out.main;
  where analysis=1 and baseok=1;
  tables sic_source au_num b6 cp_bench cg_bench tie_bench shri shrd shri_eq10 shrd_eq10 shri_ajex shrd_ajex shri_ajex_eq10 shrd_ajex_eq10 / missing;
run;
title;
