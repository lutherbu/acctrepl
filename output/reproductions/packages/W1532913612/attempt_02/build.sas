options errorabend nonumber nodate linesize=160;

/* Inputs required by the frozen work item and catalogued source tables. */
%let input_fundq=%sysget(ACCTREPL_INPUT_1);
%let input_msf=%sysget(ACCTREPL_INPUT_2);
%let input_ccm=%sysget(ACCTREPL_INPUT_3);
%if %length(%superq(input_fundq))=0 or %length(%superq(input_msf))=0 or %length(%superq(input_ccm))=0 %then %do;
  %put ERROR: One or more assigned input paths are empty.;
  %abort cancel;
%end;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname fx "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname out "data";

/* Keep the full pre-2009 quarterly history for lag construction and currency checks. */
proc sql;
  create table qraw as
  select gvkey, datadate, fyearq, fqtr, fyr, fic, iid, hiid, curcdq, curncdq,
         indfmt, datafmt, consol, popsrc, ibq, prccq, cshoq, mkvaltq
  from comp.fundq
  where indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'
    and not missing(gvkey) and not missing(datadate)
    and not missing(fyearq) and fqtr between 1 and 4
    and datadate <= '31DEC2008'd;

  create table qkey as
  select gvkey, fyearq, fqtr, count(*) as nrow,
         count(distinct datadate) as ndate,
         count(distinct ibq) as nibq,
         sum(missing(ibq)) as miss_ibq,
         count(distinct prccq) as nprc,
         sum(missing(prccq)) as miss_prc,
         count(distinct cshoq) as ncsho,
         sum(missing(cshoq)) as miss_csho,
         count(distinct curcdq) as ncurcdq,
         sum(missing(curcdq)) as miss_curcdq,
         count(distinct curncdq) as ncurncdq,
         sum(missing(curncdq)) as miss_curncdq,
         count(distinct hiid) as nhiid,
         sum(missing(hiid)) as miss_hiid,
         count(distinct iid) as niid,
         sum(missing(iid)) as miss_iid
  from qraw
  group by gvkey, fyearq, fqtr;

  create table qgood as
  select distinct a.gvkey, a.datadate, a.fyearq, a.fqtr,
         a.ibq, a.prccq, a.cshoq, a.mkvaltq, a.curcdq, a.curncdq,
         a.hiid, a.iid,
         (a.fyearq*4+a.fqtr) as qix
  from qraw a inner join qkey b
    on a.gvkey=b.gvkey and a.fyearq=b.fyearq and a.fqtr=b.fqtr
  where b.ndate=1
    and b.nibq<=1 and (b.miss_ibq=0 or b.miss_ibq=b.nrow)
    and b.nprc<=1 and (b.miss_prc=0 or b.miss_prc=b.nrow)
    and b.ncsho<=1 and (b.miss_csho=0 or b.miss_csho=b.nrow)
    and b.ncurcdq<=1 and (b.miss_curcdq=0 or b.miss_curcdq=b.nrow)
    and b.ncurncdq<=1 and (b.miss_curncdq=0 or b.miss_curncdq=b.nrow)
    and b.nhiid<=1 and (b.miss_hiid=0 or b.miss_hiid=b.nrow)
    and b.niid<=1 and (b.miss_iid=0 or b.miss_iid=b.nrow);
quit;

proc sql;
  select count(*) as raw_fundq_rows format=comma16. from qraw;
  select count(*) as firm_fiscal_quarter_keys format=comma16.,
         sum(nrow>1) as duplicated_keys format=comma16.,
         sum(nrow>1 and (ndate>1 or nibq>1 or nprc>1 or ncsho>1
                         or ncurcdq>1 or ncurncdq>1 or nhiid>1 or niid>1
                         or (miss_ibq>0 and miss_ibq<nrow)
                         or (miss_prc>0 and miss_prc<nrow)
                         or (miss_csho>0 and miss_csho<nrow)
                         or (miss_curcdq>0 and miss_curcdq<nrow)
                         or (miss_curncdq>0 and miss_curncdq<nrow)
                         or (miss_hiid>0 and miss_hiid<nrow)
                         or (miss_iid>0 and miss_iid<nrow)))
           as materially_ambiguous_keys format=comma16.
  from qkey;
  select count(*) as retained_fundq_keys format=comma16.,
         min(datadate) format=date9. as first_fundq_date,
         max(datadate) format=date9. as last_fundq_date
  from qgood;
quit;

/* Match each quarterly quote to the dated historical primary issue. A header-IID
   fallback is accepted only when HIID is absent, the issue is dated primary,
   and its price exactly agrees with PRCCQ. */
proc sql;
  create table sec0 as
  select gvkey, datadate, iid, curcdm, prccm, primiss
  from comp.secm
  where datadate between '01JAN1960'd and '31DEC2008'd
    and not missing(gvkey) and not missing(iid);

  create table seckey as
  select gvkey, datadate, iid,
         count(*) as nrow,
         count(distinct curcdm) as ncurm,
         sum(missing(curcdm)) as miss_curm,
         count(distinct prccm) as nprcm,
         sum(missing(prccm)) as miss_prcm,
         count(distinct primiss) as nprim,
         max(curcdm) as curcdm,
         max(prccm) as prccm,
         max(primiss) as primiss
  from sec0
  group by gvkey, datadate, iid;

  create table qsec as
  select q.*,
         case when not missing(q.hiid) and h.ncurm=1 and h.miss_curm=0
                    and h.nprcm=1 and h.miss_prcm=0 then h.curcdm
              when missing(q.hiid) and not missing(q.iid) and d.nprim=1
                    and d.primiss='P' and d.ncurm=1 and d.miss_curm=0
                    and d.nprcm=1 and d.miss_prcm=0
                    and not missing(q.prccq)
                    and abs(abs(d.prccm)-abs(q.prccq))<0.00001 then d.curcdm
              else '' end as price_curcdm length=4,
         case when not missing(q.hiid) and h.ncurm=1 and h.miss_curm=0
                    and h.nprcm=1 and h.miss_prcm=0 then h.prccm
              when missing(q.hiid) and not missing(q.iid) and d.nprim=1
                    and d.primiss='P' and d.ncurm=1 and d.miss_curm=0
                    and d.nprcm=1 and d.miss_prcm=0
                    and not missing(q.prccq)
                    and abs(abs(d.prccm)-abs(q.prccq))<0.00001 then d.prccm
              else . end as verified_prccm,
         case when not missing(q.hiid) and h.ncurm=1 and h.miss_curm=0
                    and h.nprcm=1 and h.miss_prcm=0 then 'HIID'
              when missing(q.hiid) and not missing(q.iid) and d.nprim=1
                    and d.primiss='P' and d.ncurm=1 and d.miss_curm=0
                    and d.nprcm=1 and d.miss_prcm=0
                    and not missing(q.prccq)
                    and abs(abs(d.prccm)-abs(q.prccq))<0.00001 then 'HEADER_PRICE'
              else 'UNVERIFIED' end as price_issue_source length=12
  from qgood q
  left join seckey h
    on q.gvkey=h.gvkey and q.datadate=h.datadate and q.hiid=h.iid
  left join seckey d
    on q.gvkey=d.gvkey and q.datadate=d.datadate and q.iid=d.iid;

  /* EXRATD is a currency-per-GBP rate. Retain actual/carried-forward type
     descriptors as provenance, but use a leg only when its observed rate is
     unique and positive on the exact prior-quarter price date. */
  create table fxg as
  select datadate, tocurd, count(*) as nrow,
         count(distinct exratd) as nrate,
         sum(missing(exratd)) as miss_rate,
         count(distinct exrattpd) as ntypes,
         sum(missing(exrattpd)) as miss_type,
         max(exratd) as rate
  from fx.g_exrt_dly
  where fromcurd='GBP' and datadate between '01JAN1960'd and '31DEC2008'd
  group by datadate, tocurd;

/* Beginning equity for q is the prior-quarter close and shares, converted to
   q's reporting currency only when the dated price currency differs. */
  create table qbase as
  select q.gvkey, q.datadate, q.fyearq, q.fqtr, q.qix,
         q.ibq, q.prccq, q.cshoq, q.mkvaltq, q.curcdq, q.curncdq,
         p.datadate as prev_date,
         p.prccq as prev_prccq, p.cshoq as prev_cshoq,
         p.mkvaltq as prev_mkvaltq, p.verified_prccm as prev_verified_prccm,
         p.price_curcdm as prev_price_curcdm,
         p.price_issue_source as prev_price_issue_source,
         fs.rate as gbp_to_price_currency, ft.rate as gbp_to_earn_currency,
         fs.nrate as price_rate_nunique, ft.nrate as earnings_rate_nunique,
         fs.ntypes as price_rate_types, ft.ntypes as earnings_rate_types,
         case when missing(q.curcdq) or missing(p.price_curcdm) then 'UNVERIFIED'
              when q.curcdq=p.price_curcdm then 'SAME'
              when fs.nrate=1 and fs.miss_rate=0 and fs.rate>0
                   and ft.nrate=1 and ft.miss_rate=0 and ft.rate>0 then 'FX'
              else 'FX_UNSUPPORTED' end as currency_status length=16,
         case when not missing(q.curcdq) and not missing(p.price_curcdm)
                    and q.curcdq=p.price_curcdm then 1
              when not missing(q.curcdq) and not missing(p.price_curcdm)
                    and q.curcdq ne p.price_curcdm
                    and fs.nrate=1 and fs.miss_rate=0 and fs.rate>0
                    and ft.nrate=1 and ft.miss_rate=0 and ft.rate>0 then ft.rate/fs.rate
              else . end as price_fx_factor,
         abs(p.prccq)*p.cshoq*case
           when not missing(q.curcdq) and not missing(p.price_curcdm)
                and q.curcdq=p.price_curcdm then 1
           when not missing(q.curcdq) and not missing(p.price_curcdm)
                and q.curcdq ne p.price_curcdm
                and fs.nrate=1 and fs.miss_rate=0 and fs.rate>0
                and ft.nrate=1 and ft.miss_rate=0 and ft.rate>0 then ft.rate/fs.rate
           else . end as beg_me,
         case when not missing(q.ibq) and abs(p.prccq)*p.cshoq>0
                    and not missing(q.curcdq) and not missing(p.price_curcdm)
                    and (q.curcdq=p.price_curcdm
                         or (fs.nrate=1 and fs.miss_rate=0 and fs.rate>0
                             and ft.nrate=1 and ft.miss_rate=0 and ft.rate>0))
              then q.ibq/(abs(p.prccq)*p.cshoq*case
                   when q.curcdq=p.price_curcdm then 1 else ft.rate/fs.rate end)
              else . end as earnings
  from qsec q left join qsec p
    on q.gvkey=p.gvkey and p.qix=q.qix-1
  left join fxg fs on fs.datadate=p.datadate and fs.tocurd=p.price_curcdm
  left join fxg ft on ft.datadate=p.datadate and ft.tocurd=q.curcdq;
quit;

/* Keep a return quarter only when its fiscal period spans three monthly periods. */
data qgrid;
  set qbase;
  if not missing(prev_date) and datadate>prev_date
     and intck('month',prev_date,datadate)=3 then do;
    do j=-2 to 0;
      monthkey=intnx('month',datadate,j,'b');
      output;
    end;
  end;
  format monthkey date9.;
  keep gvkey datadate fyearq fqtr qix prev_date beg_me earnings monthkey
       curcdq curncdq prev_price_curcdm prev_price_issue_source currency_status
       price_fx_factor gbp_to_price_currency gbp_to_earn_currency
       price_rate_nunique earnings_rate_nunique price_rate_types earnings_rate_types
       prev_prccq prev_cshoq
       prev_mkvaltq prev_verified_prccm;
run;

/* Monthly CRSP returns are matched at the actual monthly CRSP date to effective CCM links. */
data msf0;
  set crsp.msf(keep=permno permco date ret retx);
  where date >= '01JAN1960'd and date <= '31DEC2008'd and not missing(permno);
  monthkey=intnx('month',date,0,'b');
  format monthkey date9.;
run;

proc sql;
  create table msfkey as
  select permno, monthkey, count(*) as nrow,
         count(distinct date) as ndate,
         count(distinct ret) as nret, sum(missing(ret)) as miss_ret,
         count(distinct retx) as nretx, sum(missing(retx)) as miss_retx,
         count(distinct permco) as nco
  from msf0
  group by permno, monthkey;

  create table msf as
  select distinct a.permno, a.permco, a.date, a.monthkey, a.ret, a.retx
  from msf0 a inner join msfkey b
    on a.permno=b.permno and a.monthkey=b.monthkey
  where b.ndate=1 and b.nco<=1 and b.nret<=1 and b.nretx<=1
    and (b.miss_ret=0 or b.miss_ret=b.nrow)
    and (b.miss_retx=0 or b.miss_retx=b.nrow);

  create table link0 as
  select distinct gvkey, lpermno as permno, lpermco as permco,
         linkdt, linkenddt, linkprim, linktype
  from ccm.ccmxpf_linktable
  where not missing(gvkey) and not missing(lpermno)
    and linktype in ('LC','LU') and linkprim in ('P','C')
    and (missing(linkdt) or linkdt <= '31DEC2008'd)
    and (missing(linkenddt) or linkenddt >= '01JAN1960'd);

  create table linkm0 as
  select distinct l.gvkey, m.permno, m.permco, m.monthkey, m.date,
         m.ret, m.retx, l.linkprim, l.linktype
  from link0 l inner join msf m
    on l.permno=m.permno
   and (missing(l.linkdt) or l.linkdt<=m.date)
   and (missing(l.linkenddt) or l.linkenddt>=m.date);

  create table permm as
  select permno, monthkey, count(distinct gvkey) as n_gvkey
  from linkm0
  group by permno, monthkey;

  create table linkm as
  select a.*
  from linkm0 a inner join permm b
    on a.permno=b.permno and a.monthkey=b.monthkey
  where b.n_gvkey=1;

  create table qmonth as
  select q.gvkey, q.fyearq, q.fqtr, q.qix, q.datadate, q.prev_date,
         q.beg_me, q.earnings, q.monthkey, q.curcdq, q.curncdq,
         q.prev_price_curcdm, q.prev_price_issue_source, q.currency_status,
         q.price_fx_factor, q.gbp_to_price_currency, q.gbp_to_earn_currency,
         q.price_rate_nunique, q.earnings_rate_nunique,
         q.price_rate_types, q.earnings_rate_types,
         q.prev_prccq, q.prev_cshoq, q.prev_mkvaltq, q.prev_verified_prccm,
         count(distinct l.permno) as n_permno,
         count(distinct case when l.linkprim='P' then l.permno end) as n_p,
         count(distinct case when l.linkprim='C' then l.permno end) as n_c,
         max(case when l.linkprim='P' then l.permno else . end) as p_permno,
         max(case when l.linkprim='C' then l.permno else . end) as c_permno,
         max(case when l.linkprim='P' then l.retx else . end) as p_retx,
         max(case when l.linkprim='P' then l.ret else . end) as p_ret,
         max(case when l.linkprim='C' then l.retx else . end) as c_retx,
         max(case when l.linkprim='C' then l.ret else . end) as c_ret
  from qgrid q left join linkm l
    on q.gvkey=l.gvkey and q.monthkey=l.monthkey
  group by q.gvkey, q.fyearq, q.fqtr, q.qix, q.datadate,
           q.prev_date, q.beg_me, q.earnings, q.monthkey,
           q.curcdq, q.curncdq, q.prev_price_curcdm, q.prev_price_issue_source,
           q.currency_status, q.price_fx_factor, q.gbp_to_price_currency,
           q.gbp_to_earn_currency, q.price_rate_nunique, q.earnings_rate_nunique,
           q.price_rate_types, q.earnings_rate_types, q.prev_prccq, q.prev_cshoq,
           q.prev_mkvaltq, q.prev_verified_prccm;
quit;

data qmonth2;
  set qmonth;
  if n_p=1 then do;
    use_permno=p_permno;
    retx_m=p_retx;
    ret_m=p_ret;
  end;
  else if n_p=0 and n_c=1 then do;
    use_permno=c_permno;
    retx_m=c_retx;
    ret_m=c_ret;
  end;
  else do;
    use_permno=.;
    retx_m=.;
    ret_m=.;
  end;
run;

proc sort data=qmonth2;
  by gvkey qix monthkey;
run;

data qret;
  set qmonth2;
  by gvkey qix;
  retain n_month n_unmatched n_ambig n_miss_retx n_miss_ret gross_retx gross_ret;
  if first.qix then do;
    n_month=0; n_unmatched=0; n_ambig=0;
    n_miss_retx=0; n_miss_ret=0;
    gross_retx=1; gross_ret=1;
  end;
  n_month+1;
  if n_p>1 or (n_p=0 and n_c>1) then n_ambig+1;
  if missing(use_permno) then n_unmatched+1;
  else do;
    if missing(retx_m) then n_miss_retx+1;
    else gross_retx=gross_retx*(1+retx_m);
    if missing(ret_m) then n_miss_ret+1;
    else gross_ret=gross_ret*(1+ret_m);
  end;
  if last.qix then do;
    retx_q=.; ret_q=.;
    if n_month=3 and n_unmatched=0 and n_miss_retx=0 then retx_q=gross_retx-1;
    if n_month=3 and n_unmatched=0 and n_miss_ret=0 then ret_q=gross_ret-1;
    output;
  end;
  keep gvkey fyearq fqtr qix datadate prev_date beg_me earnings
       curcdq curncdq prev_price_curcdm prev_price_issue_source currency_status
       price_fx_factor gbp_to_price_currency gbp_to_earn_currency
       price_rate_nunique earnings_rate_nunique price_rate_types earnings_rate_types
       prev_prccq prev_cshoq
       prev_mkvaltq prev_verified_prccm
       retx_q ret_q n_month n_unmatched n_ambig n_miss_retx n_miss_ret;
run;

proc sql;
  create table qpanel as
  select q.gvkey, q.datadate, q.fyearq, q.fqtr, q.qix,
         q.ibq, q.prccq, q.cshoq, q.prev_date, q.beg_me, q.earnings,
         q.curcdq, q.curncdq, q.prev_price_curcdm, q.prev_price_issue_source,
         q.currency_status, q.price_fx_factor,
         q.gbp_to_price_currency, q.gbp_to_earn_currency,
         q.price_rate_nunique, q.earnings_rate_nunique,
         q.price_rate_types, q.earnings_rate_types,
         q.prev_prccq, q.prev_cshoq, q.prev_mkvaltq, q.prev_verified_prccm,
         r.retx_q, r.ret_q, r.n_month, r.n_unmatched, r.n_ambig,
         r.n_miss_retx, r.n_miss_ret
  from qbase q left join qret r
    on q.gvkey=r.gvkey and q.qix=r.qix;
quit;

/* Two explicitly labeled interpretations of the 16-quarter timing. */
proc sql;
  create table win_inc as
  select a.gvkey, a.fyearq as fit_year, a.datadate as anchor_date,
         0 as timing, q.qix as quarter_index, q.fyearq, q.fqtr,
         q.datadate, q.earnings, q.retx_q, q.ret_q,
         q.curcdq, q.curncdq, q.prev_price_curcdm, q.prev_price_issue_source,
         q.currency_status, q.price_fx_factor, q.gbp_to_price_currency,
         q.gbp_to_earn_currency, q.price_rate_nunique, q.earnings_rate_nunique,
         q.price_rate_types, q.earnings_rate_types,
         q.prev_prccq, q.prev_cshoq, q.prev_mkvaltq, q.prev_verified_prccm
  from qpanel a inner join qpanel q
    on a.gvkey=q.gvkey and q.qix between a.qix-15 and a.qix
  where a.fqtr=4 and a.fyearq<=2008 and a.datadate<='31DEC2008'd;

  create table win_prior as
  select a.gvkey, a.fyearq as fit_year, a.datadate as anchor_date,
         1 as timing, q.qix as quarter_index, q.fyearq, q.fqtr,
         q.datadate, q.earnings, q.retx_q, q.ret_q,
         q.curcdq, q.curncdq, q.prev_price_curcdm, q.prev_price_issue_source,
         q.currency_status, q.price_fx_factor, q.gbp_to_price_currency,
         q.gbp_to_earn_currency, q.price_rate_nunique, q.earnings_rate_nunique,
         q.price_rate_types, q.earnings_rate_types,
         q.prev_prccq, q.prev_cshoq, q.prev_mkvaltq, q.prev_verified_prccm
  from qpanel a inner join qpanel q
    on a.gvkey=q.gvkey and q.qix between a.qix-16 and a.qix-1
  where a.fqtr=4 and a.fyearq<=2008 and a.datadate<='31DEC2008'd;
quit;

data win_raw;
  set win_inc win_prior;
run;

proc sql;
  create table fitstat0 as
  select gvkey, fit_year, timing,
         count(*) as n_rows,
         count(distinct quarter_index) as n_quarters,
         min(quarter_index) as q_min,
         max(quarter_index) as q_max,
         sum(missing(earnings)) as n_miss_e,
         sum(missing(retx_q)) as n_miss_x,
         sum(missing(ret_q)) as n_miss_r,
         sum(currency_status='SAME') as n_same_currency,
         sum(currency_status='FX') as n_fx_converted,
         sum(currency_status='UNVERIFIED') as n_unverified_currency,
         sum(currency_status='FX_UNSUPPORTED') as n_fx_unsupported,
         std(retx_q) as sd_x,
         std(ret_q) as sd_r
  from win_raw
  group by gvkey, fit_year, timing;
quit;

data fitstat;
  set fitstat0;
  complete_x=(n_rows=16 and n_quarters=16 and q_max-q_min=15
              and n_miss_e=0 and n_miss_x=0 and sd_x>0);
  complete_r=(n_rows=16 and n_quarters=16 and q_max-q_min=15
              and n_miss_e=0 and n_miss_r=0 and sd_r>0);
run;

proc sql;
  create table fitboth0 as
  select gvkey, fit_year,
         max(case when timing=0 then complete_x else 0 end) as inc_x,
         max(case when timing=1 then complete_x else 0 end) as prior_x,
         max(case when timing=0 then complete_r else 0 end) as inc_r
  from fitstat
  group by gvkey, fit_year;
quit;

data fitboth;
  set fitboth0;
  common_timing=(inc_x=1 and prior_x=1);
  common_return=(inc_x=1 and inc_r=1);
run;

proc sql;
  create table win_keep as
  select w.*, s.complete_x, s.complete_r, b.common_timing, b.common_return
  from win_raw w inner join fitstat s
    on w.gvkey=s.gvkey and w.fit_year=s.fit_year and w.timing=s.timing
  left join fitboth b
    on w.gvkey=b.gvkey and w.fit_year=b.fit_year
  where s.complete_x=1;
quit;

/* Aggregate-only currency and exact price support for the complete primary fits. */
proc sql;
  create table primary_fitwins as
  select w.*
  from win_raw w inner join fitstat s
    on w.gvkey=s.gvkey and w.fit_year=s.fit_year and w.timing=s.timing
  where s.complete_x=1 and w.timing=0 and w.fit_year<=2005
    and w.anchor_date<='31DEC2005'd;

  create table primary_qkeys as
  select distinct gvkey, quarter_index from primary_fitwins;

  create table primary_qbase as
  select q.*
  from qbase q inner join primary_qkeys k
    on q.gvkey=k.gvkey and q.qix=k.quarter_index;

  select count(*) as distinct_quarter_ratios format=comma16.,
         sum(currency_status='SAME') as same_currency format=comma16.,
         sum(currency_status='FX') as fx_converted format=comma16.,
         sum(currency_status='UNVERIFIED') as unverified format=comma16.,
         sum(currency_status='FX_UNSUPPORTED') as fx_unsupported format=comma16.,
         sum(prev_price_issue_source='HIID') as hiid_price_support format=comma16.,
         sum(prev_price_issue_source='HEADER_PRICE') as exact_header_fallback format=comma16.,
         sum(prev_price_issue_source='UNVERIFIED') as unverified_price_issue format=comma16.,
         sum(not missing(prev_verified_prccm) and not missing(prev_prccq)
             and abs(abs(prev_verified_prccm)-abs(prev_prccq))<0.00001)
             as exact_price_agreement format=comma16.,
         sum(not missing(prev_mkvaltq) and prev_mkvaltq ne 0
             and not missing(prev_prccq) and not missing(prev_cshoq))
             as market_equity_identity_checked format=comma16.,
         sum(not missing(prev_mkvaltq) and prev_mkvaltq ne 0
             and not missing(prev_prccq) and not missing(prev_cshoq)
             and abs(abs(prev_prccq)*prev_cshoq-prev_mkvaltq)/abs(prev_mkvaltq)<=0.01)
             as me_identity_le_1pct format=comma16.
  from primary_qbase;

  select count(*) as repeated_window_quarters format=comma16.,
         sum(currency_status='SAME') as same_currency format=comma16.,
         sum(currency_status='FX') as fx_converted format=comma16.,
         sum(currency_status='UNVERIFIED') as unverified format=comma16.,
         sum(currency_status='FX_UNSUPPORTED') as fx_unsupported format=comma16.
  from primary_fitwins;

  create table primary_fitflags as
  select gvkey, fit_year,
         sum(currency_status='FX') as n_fx_converted,
         sum(currency_status='UNVERIFIED') as n_unverified_currency,
         sum(currency_status='FX_UNSUPPORTED') as n_fx_unsupported
  from primary_fitwins
  group by gvkey, fit_year;

  select count(*) as complete_currency_checked_fits format=comma16.,
         sum(n_fx_converted>0) as fits_fx_converted format=comma16.,
         sum(n_unverified_currency>0) as fits_unverified_currency format=comma16.,
         sum(n_fx_unsupported>0) as fits_fx_unsupported format=comma16.
  from primary_fitflags;
quit;

data out.eq2_fit_windows;
  set win_keep;
  label fit_year='Fiscal year anchor'
        timing='0=inclusive t-15..t; 1=prior-only t-16..t-1'
        earnings='Quarterly IBQ / beginning-of-quarter equity'
        retx_q='Compounded quarterly CRSP RETX'
        ret_q='Compounded quarterly CRSP RET';
  format anchor_date datadate date9.;
run;

/* Aggregate construction checks retained in the native listing. */
proc sql;
  select count(*) as msf_month_rows format=comma16.,
         sum(nrow>1) as duplicate_permno_months format=comma16.,
         sum(nrow>1 and (ndate>1 or nret>1 or nretx>1 or nco>1
                         or (miss_ret>0 and miss_ret<nrow)
                         or (miss_retx>0 and miss_retx<nrow)))
           as ambiguous_permno_months format=comma16.
  from msfkey;
  select count(*) as dated_month_link_rows format=comma16.,
         count(distinct gvkey) as linked_gvkeys format=comma16.
  from linkm;
  select sum(n_gvkey>1) as permno_month_multi_gvkey format=comma16.
  from permm;
  select count(*) as required_fiscal_months format=comma16.,
         sum(n_p>1 or (n_p=0 and n_c>1)) as ambiguous_month_links format=comma16.,
         sum(missing(use_permno)) as no_unique_month_link format=comma16.
  from qmonth2;
  select count(*) as matched_firm_quarters format=comma16.,
         sum(not missing(retx_q)) as complete_retx_quarters format=comma16.,
         sum(not missing(ret_q)) as complete_ret_quarters format=comma16.,
         sum(n_ambig>0) as quarters_ambig_month format=comma16.,
         sum(n_unmatched>0) as quarters_with_unmatched_months format=comma16.
  from qret;
  select timing, count(*) as candidate_firm_years format=comma16.,
         sum(complete_x) as complete_retx_full_rank format=comma16.,
         sum(complete_r) as complete_ret_full_rank format=comma16.
  from fitstat group by timing;
  select fit_year, timing, count(*) as candidate_firm_years format=comma16.,
         sum(complete_x) as complete_retx_full_rank format=comma16.,
         sum(complete_r) as complete_ret_full_rank format=comma16.
  from fitstat group by fit_year, timing order by fit_year, timing;
  select timing, fit_year, count(*) as fit_window_rows format=comma16.,
         count(distinct gvkey) as firms format=comma16.,
         min(datadate) format=date9. as first_quarter,
         max(datadate) format=date9. as last_quarter
  from out.eq2_fit_windows
  group by timing, fit_year order by timing, fit_year;
quit;

proc sort data=out.eq2_fit_windows out=check_key;
  by gvkey fit_year timing quarter_index;
run;
data _null_;
  set check_key;
  by gvkey fit_year timing quarter_index;
  if not (first.quarter_index and last.quarter_index) then do;
    put 'ERROR: Duplicate final fit-quarter key.' gvkey= fit_year= timing= quarter_index=;
    abort cancel;
  end;
run;

