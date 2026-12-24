options errorabend mprint mlogic symbolgen;
options dlcreatedir;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname fx   "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname out "data";
options nodlcreatedir;

filename f1 "%sysget(ACCTREPL_INPUT_1)";
filename f2 "%sysget(ACCTREPL_INPUT_2)";
filename f3 "%sysget(ACCTREPL_INPUT_3)";
%macro check_inputs;
  %if %sysfunc(fexist(f1))=0 or %sysfunc(fexist(f2))=0 or
      %sysfunc(fexist(f3))=0 %then %do;
    %put ERROR: A reviewed prepared input file is unavailable.;
    %abort cancel;
  %end;
  %let expected1=%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/funda.sas7bdat;
  %let expected2=%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock/msf.sas7bdat;
  %let expected3=%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm/ccmxpf_linktable.sas7bdat;
  %if "%sysfunc(pathname(f1))" ne "&expected1" or
      "%sysfunc(pathname(f2))" ne "&expected2" or
      "%sysfunc(pathname(f3))" ne "&expected3" %then %do;
    %put ERROR: A supplied input filename does not match the read-only catalog library member.;
    %abort cancel;
  %end;
%mend;
%check_inputs;

/* COMP.FUNDA is reduced to the annual source fields used below. */
data out.funda_raw;
  set comp.funda(keep=gvkey fyear datadate indfmt datafmt popsrc consol
      curcd curncd currtr curuscn ajex ib epspx csho prcc_f ceq dltt dlc at dp dpc
      where=(fyear between 1962 and 2005 and indfmt='INDL' and
             datafmt='STD' and popsrc='D' and consol='C'));
  if not missing(gvkey) and not missing(datadate);
run;
proc sort data=out.funda_raw; by gvkey fyear datadate; run;
proc sql;
  create table out.funda_key_counts as
  select gvkey, fyear, count(*) as n_key
  from out.funda_raw group by gvkey, fyear;
quit;
proc sort data=out.funda_key_counts; by gvkey fyear; run;
data out.funda_unique;
  merge out.funda_raw(in=a) out.funda_key_counts(in=b);
  by gvkey fyear;
  if a and b and n_key=1;
run;

/* Exact prior fiscal-year lags; no carry across a gap. */
data out.comp_lag;
  length prev_curcd lag_curcd $4;
  set out.funda_unique;
  by gvkey fyear;
  retain prev_fyear prev_date prev_csho prev_prcc_f prev_at prev_currtr
         prev_curuscn prev_ajex prev_curcd;
  if first.gvkey then call missing(prev_fyear,prev_date,prev_csho,prev_prcc_f,
      prev_at,prev_currtr,prev_curuscn,prev_ajex,prev_curcd);
  lag_ok=(prev_fyear=fyear-1);
  if lag_ok then do;
    lag_datadate=prev_date; lag_csho=prev_csho; lag_prcc_f=prev_prcc_f;
    lag_at=prev_at; lag_currtr=prev_currtr; lag_curuscn=prev_curuscn;
    lag_ajex=prev_ajex; lag_curcd=prev_curcd;
  end;
  else call missing(lag_datadate,lag_csho,lag_prcc_f,lag_at,lag_currtr,
      lag_curuscn,lag_ajex,lag_curcd);
  if not missing(datadate) then curr_fx_month=intnx('month',datadate,0,'e');
  if not missing(lag_datadate) then lag_fx_month=intnx('month',lag_datadate,0,'e');
  prev_fyear=fyear; prev_date=datadate; prev_csho=csho; prev_prcc_f=prcc_f;
  prev_at=at; prev_currtr=currtr; prev_curuscn=curuscn; prev_ajex=ajex; prev_curcd=curcd;
  if fyear>=1963 and fyear<=2005;
run;

/* Currency legs use the catalogued GBP reference; CURCD identifies report currency. */
data out.fx_month_raw;
  set fx.g_exrt_mth(keep=datadate fromcurm tocurm exratm exrat12m
      where=(fromcurm='GBP'));
  curcd=tocurm;
  fx_month=intnx('month',datadate,0,'e');
  format fx_month yymmdd10.;
  keep fx_month curcd exratm exrat12m;
run;
proc sql;
  create table out.fx_month_counts as
  select fx_month, curcd, count(*) as n_leg
  from out.fx_month_raw group by fx_month, curcd;
quit;
proc sort data=out.fx_month_raw; by fx_month curcd; run;
proc sort data=out.fx_month_counts; by fx_month curcd; run;
data out.fx_legs;
  merge out.fx_month_raw(in=a) out.fx_month_counts(in=b);
  by fx_month curcd;
  if a and b and n_leg=1;
  if exratm<=0 then exratm=.;
  if exrat12m<=0 then exrat12m=.;
run;
proc sql;
  create table out.fx_rates as
  select c.fx_month, c.curcd,
         u.exratm/c.exratm as point_usd_rate,
         u.exrat12m/c.exrat12m as flow_usd_rate,
         c.exratm as gbp_to_report_rate,
         c.exrat12m as gbp_to_report_flow_rate,
         u.exratm as gbp_to_usd_rate,
         u.exrat12m as gbp_to_usd_flow_rate
  from out.fx_legs as c inner join out.fx_legs as u
    on c.fx_month=u.fx_month and u.curcd='USD'
  where c.exratm>0 and u.exratm>0 and c.exrat12m>0 and u.exrat12m>0;
quit;
proc sort data=out.fx_rates; by fx_month curcd; run;

/* Join flow and point rates separately for the current and exact prior year. */
proc sql;
  create table out.comp_fx as
  select c.*, f.point_usd_rate as fx_point,
         f.flow_usd_rate as fx_flow,
         p.point_usd_rate as lag_fx_point,
         p.flow_usd_rate as lag_fx_flow
  from out.comp_lag as c
  left join out.fx_rates as f
    on c.curr_fx_month=f.fx_month and c.curcd=f.curcd
  left join out.fx_rates as p
    on c.lag_fx_month=p.fx_month and c.lag_curcd=p.curcd;
quit;
data out.comp_fx;
  set out.comp_fx;
  if curcd='USD' then do; fx_point=1; fx_flow=1; end;
  if lag_curcd='USD' then do; lag_fx_point=1; lag_fx_flow=1; end;
run;

/* Monthly CRSP issue file with prior-month issue market equity. */
data out.msf_lag;
  set crsp.msf(keep=permno permco date ret prc shrout
      where=(date >= '01JAN1961'd and date <= '31DEC2007'd));
  by permno date;
  month=intnx('month',date,0,'b'); format month yymmn6.;
  issue_mve=abs(prc)*shrout/1000;
  retain prev_date prev_mve;
  if first.permno then call missing(prev_date,prev_mve);
  if not missing(prev_date) and intck('month',prev_date,date)=1 then lag_issue_mve=prev_mve;
  else lag_issue_mve=.;
  prev_date=date; prev_mve=issue_mve;
  keep permno permco date month ret prc shrout issue_mve lag_issue_mve;
run;

/* Enforce one dated common-stock descriptor per PERMNO/month. */
proc sql;
  create table out.common_name_count as
  select m.permno, m.date, count(*) as n_name
  from out.msf_lag as m inner join crsp.dsenames as n
    on m.permno=n.permno and (missing(n.namedt) or m.date>=n.namedt)
      and (missing(n.nameendt) or m.date<=n.nameendt)
  where n.shrcd in (10,11) and n.exchcd in (1,2,3)
  group by m.permno, m.date;
quit;
proc sort data=out.common_name_count; by permno date; run;
proc sort data=out.msf_lag; by permno date; run;
data out.msf_common;
  merge out.msf_lag(in=a) out.common_name_count(in=b);
  by permno date;
  if a and b and n_name=1;
run;

/* Date-effective CCM links; ranking is prespecified and uses no future dates. */
proc sql;
  create table out.link_candidates_all as
  select m.gvkey, s.permno, s.permco, s.date, s.month, s.ret, s.prc,
         s.issue_mve, s.lag_issue_mve, m.linkprim, m.linktype,
         m.lpermco as link_permco,
         (not missing(m.lpermco) and m.lpermco=s.permco) as permco_match,
         (m.linkprim='P') as prim_rank,
         (m.linktype='LC') as type_rank
  from out.msf_common as s inner join ccm.ccmxpf_linktable as m
    on s.permno=m.lpermno
  where m.linktype in ('LC','LU') and m.linkprim in ('P','C')
    and (missing(m.linkdt) or s.date>=m.linkdt)
    and (missing(m.linkenddt) or s.date<=m.linkenddt);
  create table out.link_candidates as
  select * from out.link_candidates_all where permco_match=1;
quit;
proc sql;
  create table out.link_best1 as
  select gvkey, permno, date, max(prim_rank) as prim_rank
  from out.link_candidates group by gvkey, permno, date;
  create table out.link_best2 as
  select a.gvkey, a.permno, a.date, a.prim_rank, max(c.type_rank) as type_rank
  from out.link_best1 as a inner join out.link_candidates as c
    on a.gvkey=c.gvkey and a.permno=c.permno and a.date=c.date
       and a.prim_rank=c.prim_rank
  group by a.gvkey, a.permno, a.date, a.prim_rank;
  create table out.link_top as
  select c.* from out.link_candidates as c inner join out.link_best2 as b
    on c.gvkey=b.gvkey and c.permno=b.permno and c.date=b.date
       and c.prim_rank=b.prim_rank and c.type_rank=b.type_rank;
quit;
/* Same PERMNO/GVKEY/date duplicates collapse; ambiguous GVKEY mappings do not. */
proc sort data=out.link_top out=out.link_one nodupkey;
  by gvkey permno date;
run;
proc sql;
  create table out.permno_link_count as
  select permno, date, count(distinct gvkey) as n_gvkey
  from out.link_one group by permno, date;
quit;
proc sort data=out.permno_link_count; by permno date; run;
proc sort data=out.link_one; by permno date; run;
data out.link_one;
  merge out.link_one(in=a) out.permno_link_count(in=b);
  by permno date;
  if a and b and n_gvkey=1;
run;
proc sort data=out.link_one; by gvkey permno date; run;

/* Weighted company returns within a unique date-valid PERMCO, plus primary issue. */
proc sql;
  create table out.co_by_permco as
  select gvkey, month, permco,
         count(distinct permno) as n_issues,
         sum(case when issue_mve>0 then 1 else 0 end) as n_mve,
         sum(issue_mve) as co_mve,
         sum(lag_issue_mve) as weight_sum,
         sum(case when lag_issue_mve>0 and not missing(ret)
                  then ret*lag_issue_mve else 0 end) as weighted_ret_sum,
         sum(case when lag_issue_mve>0 then 1 else 0 end) as n_weighted,
         sum(case when lag_issue_mve>0 and not missing(ret) then 1 else 0 end) as n_ret
  from out.link_one
  group by gvkey, month, permco;
  create table out.co_counts as
  select gvkey, month, count(distinct permco) as n_permco
  from out.co_by_permco group by gvkey, month;
quit;
proc sort data=out.co_by_permco; by gvkey month; run;
proc sort data=out.co_counts; by gvkey month; run;
data out.co_month;
  merge out.co_by_permco(in=a) out.co_counts(in=b);
  by gvkey month;
  if a and b and n_permco=1;
  if n_issues=0 or n_mve ne n_issues then co_mve=.;
  if n_weighted>0 and n_ret=n_weighted and weight_sum>0
    then co_ret=weighted_ret_sum/weight_sum;
  else co_ret=.;
  keep gvkey month co_mve co_ret n_permco n_issues n_mve n_weighted n_ret;
run;
proc sql;
  create table out.primary_best1 as
  select gvkey, month, max(prim_rank) as prim_rank
  from out.link_one group by gvkey, month;
  create table out.primary_best2 as
  select a.gvkey, a.month, a.prim_rank, max(l.type_rank) as type_rank
  from out.primary_best1 as a inner join out.link_one as l
    on a.gvkey=l.gvkey and a.month=l.month and a.prim_rank=l.prim_rank
  group by a.gvkey, a.month, a.prim_rank;
  create table out.primary_top0 as
  select l.* from out.link_one as l inner join out.primary_best2 as b
    on l.gvkey=b.gvkey and l.month=b.month and l.prim_rank=b.prim_rank
       and l.type_rank=b.type_rank;
  create table out.primary_top_counts as
  select gvkey, month, count(distinct permno) as n_top
  from out.primary_top0 group by gvkey, month;
quit;
proc sort data=out.primary_top0; by gvkey month; run;
proc sort data=out.primary_top_counts; by gvkey month; run;
data out.primary_top;
  merge out.primary_top0(in=a) out.primary_top_counts(in=b);
  by gvkey month;
  if a and b and n_top=1;
  primary_ret=ret; primary_prc=abs(prc); primary_permno=permno;
  keep gvkey month primary_ret primary_prc primary_permno n_top;
run;
proc sort data=out.primary_top; by gvkey month; run;
data out.crsp_month;
  merge out.co_month(in=a) out.primary_top(in=b);
  by gvkey month;
  if a;
  if not b then call missing(primary_ret,primary_prc,primary_permno);
run;

/* Monthly CRSP market value and primary price at the actual FYE month. */
data out.return_windows;
  set out.comp_fx;
  call missing(align_start,align_end,old_align_end,old_expected_align,
      fwd_start,fwd_end,expected_align,expected_fwd,fye_month,lag_fye_month);
  if not missing(lag_datadate) then do;
    align_start=intnx('month',lag_datadate,4,'b');
    lag_fye_month=intnx('month',lag_datadate,0,'b');
  end;
  if not missing(datadate) then do;
    if not missing(align_start) then do;
      old_align_end=intnx('month',datadate,3,'b');
      old_expected_align=intck('month',align_start,old_align_end)+1;
      align_end=intnx('month',align_start,11,'b');
    end;
    fwd_start=intnx('month',datadate,4,'b');
    fwd_end=intnx('month',datadate,15,'b');
    fye_month=intnx('month',datadate,0,'b');
  end;
  if not missing(align_start) and not missing(align_end)
    then expected_align=intck('month',align_start,align_end)+1;
  if not missing(fwd_start) and not missing(fwd_end)
    then expected_fwd=intck('month',fwd_start,fwd_end)+1;
  format align_start align_end fwd_start fwd_end fye_month lag_fye_month yymmn6.;
run;
proc sql;
  create table out.fye_join as
  select a.*, m.co_mve as crsp_mve, m.primary_prc as crsp_primary_prc,
         m.n_issues as crsp_n_issues, m.n_permco as crsp_n_permco,
         m.n_mve as crsp_n_mve, p.co_mve as lag_crsp_mve
  from out.return_windows as a
  left join out.crsp_month as m
    on a.gvkey=m.gvkey and a.fye_month=m.month
  left join out.crsp_month as p
    on a.gvkey=p.gvkey and a.lag_fye_month=p.month;
  create table out.window_months as
  select a.gvkey, a.fyear, a.datadate, a.expected_align as expected,
         a.old_expected_align as old_expected, a.align_start as start_month,
         a.align_end as end_month, 'A' as timing,
         m.month, m.co_ret as company_ret, m.primary_ret
  from out.return_windows as a left join out.crsp_month as m
    on a.gvkey=m.gvkey and m.month between a.align_start and a.align_end
  union all
  select a.gvkey, a.fyear, a.datadate, a.expected_fwd as expected,
         . as old_expected, a.fwd_start as start_month, a.fwd_end as end_month, 'F' as timing,
         m.month, m.co_ret as company_ret, m.primary_ret
  from out.return_windows as a left join out.crsp_month as m
    on a.gvkey=m.gvkey and m.month between a.fwd_start and a.fwd_end;
quit;
proc sort data=out.window_months; by gvkey fyear timing month; run;
data out.window_returns;
  set out.window_months;
  by gvkey fyear timing;
  retain n_month n_company n_primary gross_company gross_primary;
  if first.timing then do;
    n_month=0; n_company=0; n_primary=0;
    gross_company=1; gross_primary=1;
  end;
  if not missing(month) then n_month+1;
  if not missing(company_ret) then do;
    n_company+1; gross_company=gross_company*(1+company_ret);
  end;
  if not missing(primary_ret) then do;
    n_primary+1; gross_primary=gross_primary*(1+primary_ret);
  end;
  if last.timing then do;
    ret_company=.; ret_primary=.;
    if n_month=expected and expected=12 and n_company=12
      then ret_company=gross_company-1;
    if n_month=expected and expected=12 and n_primary=12
      then ret_primary=gross_primary-1;
    output;
  end;
  keep gvkey fyear timing expected old_expected start_month end_month n_month n_company
       n_primary ret_company ret_primary;
run;
proc sort data=out.window_returns; by gvkey fyear; run;
data out.returns_wide;
  set out.window_returns;
  by gvkey fyear;
  retain ret_aligned ret_forward ret_primary_aligned ret_primary_forward
         aligned_old_expected aligned_months forward_months aligned_expected forward_expected
         aligned_start aligned_end forward_start forward_end;
  if first.fyear then call missing(ret_aligned,ret_forward,ret_primary_aligned,
       ret_primary_forward,aligned_old_expected,aligned_months,forward_months,aligned_expected,forward_expected,
       aligned_start,aligned_end,forward_start,forward_end);
  if timing='A' then do;
    ret_aligned=ret_company; ret_primary_aligned=ret_primary;
    aligned_old_expected=old_expected; aligned_months=n_month; aligned_expected=expected;
    aligned_start=start_month; aligned_end=end_month;
  end;
  else do;
    ret_forward=ret_company; ret_primary_forward=ret_primary;
    forward_months=n_month; forward_expected=expected;
    forward_start=start_month; forward_end=end_month;
  end;
  if last.fyear then output;
  keep gvkey fyear ret_aligned ret_forward ret_primary_aligned ret_primary_forward
       aligned_old_expected aligned_months forward_months aligned_expected forward_expected
       aligned_start aligned_end forward_start forward_end;
run;
proc sort data=out.fye_join; by gvkey fyear; run;
proc sort data=out.returns_wide; by gvkey fyear; run;
data out.analysis0;
  merge out.fye_join(in=a) out.returns_wide(in=b);
  by gvkey fyear;
  if a;
  /* Flow and point-in-time amounts use their documented, dated FX ratios. */
  if not missing(fx_flow) and fx_flow>0 then do;
    ib_usd=ib*fx_flow; dp_usd=dp*fx_flow; dpc_usd=dpc*fx_flow;
  end;
  if not missing(fx_point) and fx_point>0 then do;
    prcc_usd=prcc_f*fx_point; ceq_usd=ceq*fx_point;
    dltt_usd=dltt*fx_point; dlc_usd=dlc*fx_point; at_usd=at*fx_point;
    mve_comp=csho*prcc_usd;
  end;
  if not missing(lag_fx_point) and lag_fx_point>0 then do;
    lag_prcc_usd=lag_prcc_f*lag_fx_point;
    lag_at_usd=lag_at*lag_fx_point;
    lag_mve_comp=lag_csho*lag_prcc_usd;
  end;
  if lag_mve_comp>0 then earnings_mve=ib_usd/lag_mve_comp;
  if not missing(epspx) and fx_flow>0 and ajex>0 and lag_prcc_usd>0 and lag_ajex>0
    then earnings_price=(epspx*fx_flow/ajex)/(lag_prcc_usd/lag_ajex);
  if mve_comp>0 and ceq_usd>0 then mb_comp=mve_comp/ceq_usd;
  if mve_comp>0 and not missing(dltt_usd) and not missing(dlc_usd)
    then lev_comp=(dltt_usd+dlc_usd)/mve_comp;
  if mve_comp>0 then size_comp=log(mve_comp);
  if lag_at_usd>0 and not missing(dp_usd)
    then dp_scaled=dp_usd/lag_at_usd;
  if lag_at_usd>0 and not missing(dpc_usd) then dpc_scaled=dpc_usd/lag_at_usd;
  dp_raw=dp_usd;
  price_comp_ok=(not missing(prcc_usd) and prcc_usd>=1);
  price_crsp_ok=(not missing(crsp_primary_prc) and crsp_primary_prc>=1);
  if crsp_mve>0 then do;
    size_crsp=log(crsp_mve);
    if ceq_usd>0 then mb_crsp=crsp_mve/ceq_usd;
    if not missing(dltt_usd) and not missing(dlc_usd)
      then lev_crsp=(dltt_usd+dlc_usd)/crsp_mve;
  end;
  if crsp_mve>0 and lag_crsp_mve>0 then earnings_crsp=ib_usd/lag_crsp_mve;
  /* Main non-tail eligibility. */
  eligible_base=(lag_ok and nmiss(ib_usd, csho, prcc_usd, ceq_usd,
      dltt_usd, dlc_usd, at_usd, dp_scaled, earnings_mve, ret_aligned,
      size_comp, mb_comp, lev_comp)=0 and at>=0 and ceq>=0 and
      csho>0 and mve_comp>0 and ceq_usd>0);
  eligible_main=eligible_base and price_comp_ok;
  eligible_forward=(lag_ok and nmiss(ib_usd, csho, prcc_usd, ceq_usd,
      dltt_usd, dlc_usd, at_usd, dp_scaled, earnings_mve, ret_forward,
      size_comp, mb_comp, lev_comp)=0 and at>=0 and ceq>=0 and
      csho>0 and mve_comp>0 and ceq_usd>0 and price_comp_ok);
  common_support=eligible_main and nmiss(ret_forward,ret_primary_aligned,
      ret_primary_forward,earnings_price,earnings_crsp,crsp_mve,size_crsp,mb_crsp,lev_crsp,
      lag_crsp_mve,crsp_primary_prc,dp_raw,dpc_scaled)=0 and price_crsp_ok;
  if not missing(ret_aligned) then d_aligned=(ret_aligned<0);
  if not missing(ret_forward) then d_forward=(ret_forward<0);
  aligned_calendar_ok=(aligned_expected=12 and aligned_months=12);
  forward_calendar_ok=(forward_expected=12 and forward_months=12);
  comp_crsp_price_ratio=.;
  if prcc_usd>0 and crsp_primary_prc>0
    then comp_crsp_price_ratio=prcc_usd/crsp_primary_prc;
  curuscn_point_ratio=.;
  if curcd='CAD' and curuscn>0 and fx_point>0
    then curuscn_point_ratio=curuscn/fx_point;
  curuscn_point_product=.;
  if curcd='CAD' and curuscn>0 and fx_point>0
    then curuscn_point_product=curuscn*fx_point;
  if ajex>0 and lag_ajex>0 then split_adjust_ratio=ajex/lag_ajex;
  format datadate lag_datadate date9.;
run;

/* Annual 1st/99th percentile deletions on each paper-defined construct. */
proc sort data=out.analysis0; by fyear; run;
proc means data=out.analysis0 noprint;
  where eligible_main;
  by fyear;
  var earnings_mve ret_aligned size_comp mb_comp lev_comp dp_scaled;
  output out=out.cuts_main(drop=_type_ _freq_)
    p1(earnings_mve)=e1 p99(earnings_mve)=e99
    p1(ret_aligned)=r1 p99(ret_aligned)=r99
    p1(size_comp)=s1 p99(size_comp)=s99
    p1(mb_comp)=m1 p99(mb_comp)=m99
    p1(lev_comp)=l1 p99(lev_comp)=l99
    p1(dp_scaled)=d1 p99(dp_scaled)=d99;
run;
proc sort data=out.cuts_main; by fyear; run;
proc means data=out.analysis0 noprint;
  where eligible_forward;
  by fyear;
  var earnings_mve ret_forward size_comp mb_comp lev_comp dp_scaled;
  output out=out.cuts_forward(drop=_type_ _freq_)
    p1(earnings_mve)=e1_fw p99(earnings_mve)=e99_fw
    p1(ret_forward)=r1_fw p99(ret_forward)=r99_fw
    p1(size_comp)=s1_fw p99(size_comp)=s99_fw
    p1(mb_comp)=m1_fw p99(mb_comp)=m99_fw
    p1(lev_comp)=l1_fw p99(lev_comp)=l99_fw
    p1(dp_scaled)=d1_fw p99(dp_scaled)=d99_fw;
run;
proc means data=out.analysis0 noprint;
  where eligible_main;
  by fyear;
  var earnings_mve ret_aligned size_comp mb_comp lev_comp dp_raw;
  output out=out.cuts_raw(drop=_type_ _freq_)
    p1(earnings_mve)=e1_raw p99(earnings_mve)=e99_raw
    p1(ret_aligned)=r1_raw p99(ret_aligned)=r99_raw
    p1(size_comp)=s1_raw p99(size_comp)=s99_raw
    p1(mb_comp)=m1_raw p99(mb_comp)=m99_raw
    p1(lev_comp)=l1_raw p99(lev_comp)=l99_raw
    p1(dp_raw)=d1_raw p99(dp_raw)=d99_raw;
run;
proc means data=out.analysis0 noprint;
  where eligible_main and not missing(dpc_scaled);
  by fyear;
  var earnings_mve ret_aligned size_comp mb_comp lev_comp dpc_scaled;
  output out=out.cuts_dpc(drop=_type_ _freq_)
    p1(earnings_mve)=e1_dpc p99(earnings_mve)=e99_dpc
    p1(ret_aligned)=r1_dpc p99(ret_aligned)=r99_dpc
    p1(size_comp)=s1_dpc p99(size_comp)=s99_dpc
    p1(mb_comp)=m1_dpc p99(mb_comp)=m99_dpc
    p1(lev_comp)=l1_dpc p99(lev_comp)=l99_dpc
    p1(dpc_scaled)=d1_dpc p99(dpc_scaled)=d99_dpc;
run;
proc means data=out.analysis0 noprint;
  where eligible_base and price_crsp_ok;
  by fyear;
  var earnings_mve ret_aligned size_comp mb_comp lev_comp dp_scaled;
  output out=out.cuts_crspprice(drop=_type_ _freq_)
    p1(earnings_mve)=e1_cp p99(earnings_mve)=e99_cp
    p1(ret_aligned)=r1_cp p99(ret_aligned)=r99_cp
    p1(size_comp)=s1_cp p99(size_comp)=s99_cp
    p1(mb_comp)=m1_cp p99(mb_comp)=m99_cp
    p1(lev_comp)=l1_cp p99(lev_comp)=l99_cp
    p1(dp_scaled)=d1_cp p99(dp_scaled)=d99_cp;
run;
proc sort data=out.cuts_raw; by fyear; run;
proc sort data=out.cuts_dpc; by fyear; run;
proc sort data=out.cuts_crspprice; by fyear; run;
proc sort data=out.cuts_forward; by fyear; run;
data out.cuts_all;
  merge out.cuts_main out.cuts_raw out.cuts_dpc out.cuts_crspprice
        out.cuts_forward;
  by fyear;
run;
data out.final;
  merge out.analysis0(in=a) out.cuts_all(in=b);
  by fyear;
  if a;
  tail_main=(eligible_main and b and earnings_mve>=e1 and earnings_mve<=e99
      and ret_aligned>=r1 and ret_aligned<=r99
      and size_comp>=s1 and size_comp<=s99 and mb_comp>=m1 and mb_comp<=m99
      and lev_comp>=l1 and lev_comp<=l99 and dp_scaled>=d1 and dp_scaled<=d99);
  tail_common=(common_support and tail_main);
  tail_raw=(eligible_main and b and earnings_mve>=e1_raw and earnings_mve<=e99_raw
      and ret_aligned>=r1_raw and ret_aligned<=r99_raw
      and size_comp>=s1_raw and size_comp<=s99_raw
      and mb_comp>=m1_raw and mb_comp<=m99_raw
      and lev_comp>=l1_raw and lev_comp<=l99_raw
      and dp_raw>=d1_raw and dp_raw<=d99_raw);
  tail_dpc=(eligible_main and b and not missing(dpc_scaled)
      and earnings_mve>=e1_dpc and earnings_mve<=e99_dpc
      and ret_aligned>=r1_dpc and ret_aligned<=r99_dpc
      and size_comp>=s1_dpc and size_comp<=s99_dpc
      and mb_comp>=m1_dpc and mb_comp<=m99_dpc
      and lev_comp>=l1_dpc and lev_comp<=l99_dpc
      and dpc_scaled>=d1_dpc and dpc_scaled<=d99_dpc);
  tail_crspprice=(eligible_base and price_crsp_ok and b
      and earnings_mve>=e1_cp and earnings_mve<=e99_cp
      and ret_aligned>=r1_cp and ret_aligned<=r99_cp
      and size_comp>=s1_cp and size_comp<=s99_cp
      and mb_comp>=m1_cp and mb_comp<=m99_cp
      and lev_comp>=l1_cp and lev_comp<=l99_cp
      and dp_scaled>=d1_cp and dp_scaled<=d99_cp);
  tail_forward=(eligible_forward and b
      and earnings_mve>=e1_fw and earnings_mve<=e99_fw
      and ret_forward>=r1_fw and ret_forward<=r99_fw
      and size_comp>=s1_fw and size_comp<=s99_fw
      and mb_comp>=m1_fw and mb_comp<=m99_fw
      and lev_comp>=l1_fw and lev_comp<=l99_fw
      and dp_scaled>=d1_fw and dp_scaled<=d99_fw);
run;

/* Standard SAS rank check on each final annual baseline cross-section. */
data out.rank_main;
  set out.final(where=(tail_main=1));
  D=(ret_aligned<0); R=ret_aligned;
  r_size=R*size_comp; r_mb=R*mb_comp; r_lev=R*lev_comp;
  d_r=D*R; d_r_size=D*R*size_comp; d_r_mb=D*R*mb_comp;
  d_r_lev=D*R*lev_comp;
  d_size=D*size_comp; d_mb=D*mb_comp; d_lev=D*lev_comp;
run;
proc sort data=out.rank_main; by fyear; run;
ods output ParameterEstimates=out.rank_parameters;
proc reg data=out.rank_main;
  by fyear;
  model earnings_mve=D R r_size r_mb r_lev d_r d_r_size d_r_mb d_r_lev
      size_comp mb_comp lev_comp d_size d_mb d_lev;
quit;
data out.rank_forward;
  set out.final(where=(tail_forward=1));
  D=(ret_forward<0); R=ret_forward;
  r_size=R*size_comp; r_mb=R*mb_comp; r_lev=R*lev_comp;
  d_r=D*R; d_r_size=D*R*size_comp; d_r_mb=D*R*mb_comp;
  d_r_lev=D*R*lev_comp;
  d_size=D*size_comp; d_mb=D*mb_comp; d_lev=D*lev_comp;
run;
proc sort data=out.rank_forward; by fyear; run;
ods output ParameterEstimates=out.rank_parameters_forward;
proc reg data=out.rank_forward;
  by fyear;
  model earnings_mve=D R r_size r_mb r_lev d_r d_r_size d_r_mb d_r_lev
      size_comp mb_comp lev_comp d_size d_mb d_lev;
quit;
ods output close;
proc sql;
  create table out.audit_rank_forward as
  select fyear, count(*) as parameter_rows,
         sum(not missing(Estimate)) as estimable_parameters
  from out.rank_parameters_forward group by fyear;
quit;
ods output close;
proc sql;
  create table out.audit_rank as
  select fyear, count(*) as parameter_rows,
         sum(not missing(Estimate)) as estimable_parameters
  from out.rank_parameters group by fyear;
quit;

/* Compact aggregate audit tables, kept private under data/. */
proc sql;
  create table out.audit_year as
  select fyear, count(*) as comp_rows,
         sum(lag_ok) as exact_lag_rows,
         sum(eligible_base) as eligible_before_price_tail,
         sum(eligible_main) as eligible_with_comp_price,
         sum(eligible_forward) as eligible_forward,
         sum(tail_main) as baseline_rows,
         sum(tail_forward) as forward_rows,
         sum(tail_crspprice) as crsp_price_screen_rows,
         sum(tail_raw) as raw_dp_screen_rows,
         sum(tail_dpc) as dpc_screen_rows,
         sum(common_support) as common_alternative_support,
         sum(tail_common) as common_baseline_rows,
         sum(eligible_main and aligned_old_expected ne 12) as shifted_fye_eligible,
         sum(tail_main and aligned_old_expected ne 12) as shifted_fye_baseline_rows,
         sum(not missing(ret_aligned)) as aligned_return_rows,
         sum(not missing(ret_forward)) as forward_return_rows,
         sum(not missing(crsp_mve)) as crsp_mve_rows
  from out.final group by fyear;
  create table out.audit_currency as
  select curcd, curncd, count(*) as n,
         sum(fx_point>0) as n_point_rate, sum(fx_flow>0) as n_flow_rate,
         min(fx_point) as min_point_rate, median(fx_point) as median_point_rate,
         max(fx_point) as max_point_rate, median(fx_flow) as median_flow_rate,
         median(curuscn) as median_curuscn, median(curuscn_point_ratio) as median_curuscn_ratio,
         median(currtr) as median_currtr
  from out.analysis0 group by curcd, curncd;
  create table out.audit_link_permco as
  select year(date) as calendar_year, permco_match, count(*) as link_rows
  from out.link_candidates_all group by calculated calendar_year, permco_match;
  create table out.audit_name_counts as
  select n_name, count(*) as permno_months
  from out.common_name_count group by n_name;
  create table out.audit_price_match as
  select curcd, count(comp_crsp_price_ratio) as n_price_pairs,
         median(comp_crsp_price_ratio) as median_comp_crsp_price_ratio,
         median(ajex) as median_ajex,
         median(curuscn_point_ratio) as median_curuscn_ratio,
         median(curuscn_point_product) as median_curuscn_product
  from out.analysis0 group by curcd;
  create table out.audit_windows as
  select fyear, timing, min(start_month) as first_start,
         max(start_month) as last_start, min(end_month) as first_end,
         max(end_month) as last_end, min(expected) as min_expected,
         max(expected) as max_expected, min(n_month) as min_observed,
         max(n_month) as max_observed
  from out.window_returns group by fyear, timing;
  create table out.audit_issue_counts as
  select fyear, crsp_n_issues, count(*) as firm_years
  from out.analysis0 group by fyear, crsp_n_issues;
  create table out.audit_duplicates as
  select n_key, count(*) as key_groups
  from out.funda_key_counts group by n_key;
  create table out.audit_returns as
  select timing, expected, n_month, count(*) as firm_years,
         sum(not missing(ret_company)) as company_complete,
         sum(not missing(ret_primary)) as primary_complete
  from out.window_returns group by timing, expected, n_month;
quit;

/* One private analysis handoff: one GVKEY/fyear row, with explicit flags. */
data out.cscore_main;
  set out.final(keep=gvkey fyear datadate lag_datadate curcd curncd currtr curuscn
      lag_currtr lag_curuscn lag_curcd ajex lag_ajex fx_point fx_flow
      lag_fx_point lag_fx_flow
      eligible_base eligible_main common_support tail_main tail_common
      eligible_forward tail_forward tail_raw tail_dpc tail_crspprice
      ret_aligned ret_forward ret_primary_aligned ret_primary_forward
      aligned_old_expected aligned_months forward_months aligned_expected forward_expected
      aligned_start aligned_end forward_start forward_end
      earnings_mve earnings_price earnings_crsp size_comp mb_comp lev_comp
      size_crsp mb_crsp lev_crsp dp_scaled dpc_scaled dp_raw
      crsp_mve lag_crsp_mve crsp_n_issues crsp_n_permco crsp_n_mve
      crsp_primary_prc prcc_usd comp_crsp_price_ratio curuscn_point_ratio
      curuscn_point_product price_comp_ok price_crsp_ok
      aligned_calendar_ok forward_calendar_ok);
run;
proc sort data=out.cscore_main; by gvkey fyear; run;
proc print data=out.audit_year noobs; run;
proc print data=out.audit_currency noobs; run;
proc print data=out.audit_link_permco noobs; run;
proc print data=out.audit_name_counts noobs; run;
proc print data=out.audit_price_match noobs; run;
proc print data=out.audit_windows noobs; run;
proc print data=out.audit_rank noobs; run;
proc print data=out.audit_rank_forward noobs; run;
proc print data=out.audit_returns noobs; run;
proc print data=out.audit_issue_counts noobs; run;
proc print data=out.audit_duplicates noobs; run;
