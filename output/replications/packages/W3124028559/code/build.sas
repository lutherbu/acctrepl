options errorabend nodate nonumber linesize=180;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname cr "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ib "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname hist "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname out "data";

/* Daily market calendar used for month-end prices and trading-day endpoints. */
proc sort data=cr.dsi(keep=date vwretd where=(date between '01jan1984'd and '31dec2007'd))
          out=work.trade0;
  by date;
run;
data work.trade;
  set work.trade0;
  trdno=_n_;
  format date date9.;
run;
proc sql;
  create table work.monthend as
  select intnx('month',date,0,'end') as month format=date9., max(date) as mktday format=date9.
  from work.trade
  group by calculated month;
quit;

/* Compustat quarters and source-defined market-to-book inputs. */
data work.comp0;
  set comp.fundq(keep=gvkey datadate fyearq fqtr rdq indfmt consol popsrc datafmt
                      prccq cshoq ceqq curcdq curncdq
                 where=(datadate between '01jan1984'd and '31dec2001'd
                        and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if not missing(gvkey) and not missing(datadate) and not missing(fyearq) and fqtr in (1,2,3,4);
  qseq=4*fyearq+fqtr;
  qcal=intnx('qtr',datadate,0,'end');
  if prccq>0 and cshoq>0 and ceqq>0 and not missing(curcdq) and not missing(curncdq)
     and upcase(strip(curcdq))=upcase(strip(curncdq)) then mb=abs(prccq)*cshoq/ceqq;
  format datadate qcal date9.;
run;
proc sql;
  create table work.comp_dup as
  select gvkey,datadate,count(*) as n
  from work.comp0 group by gvkey,datadate having calculated n ne 1;
  create table work.qseq_dup as
  select gvkey,qseq,count(*) as n
  from work.comp0 group by gvkey,qseq having calculated n ne 1;
  create table work.compq as
  select a.* from work.comp0 as a
  where not exists (select 1 from work.comp_dup as d
                    where d.gvkey=a.gvkey and d.datadate=a.datadate)
    and not exists (select 1 from work.qseq_dup as d
                    where d.gvkey=a.gvkey and d.qseq=a.qseq);
  create table work.ccm_pair as
  select distinct q.gvkey,q.datadate,q.qseq,q.qcal,q.fyearq,q.fqtr,q.rdq,
                  q.prccq,q.cshoq,q.ceqq,q.curcdq,q.curncdq,q.mb,l.lpermno as permno
  from work.compq as q inner join ccm.ccmxpf_linktable as l
    on q.gvkey=l.gvkey
   and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and (l.linkdt=.B or (not missing(l.linkdt) and l.linkdt<=q.datadate))
   and (l.linkenddt=.E or (not missing(l.linkenddt) and l.linkenddt>=q.datadate))
  where l.lpermno>0;
quit;

data work.ccm_special;
  set ccm.ccmxpf_linktable(keep=linkdt linkenddt);
  length boundary $8 code $8;
  if missing(linkdt) then do;
    boundary='LINKDT'; code=strip(put(linkdt,best8.)); output;
  end;
  if missing(linkenddt) then do;
    boundary='LINKENDDT'; code=strip(put(linkenddt,best8.)); output;
  end;
  keep boundary code;
run;
proc freq data=work.ccm_special;
  tables boundary*code / list missing;
  title 'Observed Compustat-CRSP link boundary missing codes';
run;
title;

/* I/B/E/S adjusted summary and detail actuals, one final-month row per ticker-period. */
data work.sum0;
  set ib.statsum_epsus(keep=ticker cusip statpers fpedats fiscalp fpi measure medest actual
                            anndats_act curcode curr_act numest usfirm
                       where=(fpedats between '01jan1984'd and '31dec2001'd
                              and fiscalp='QTR' and measure='EPS' and usfirm=1
                              and not missing(medest) and not missing(actual)
                              and not missing(statpers) and not missing(anndats_act)));
  if intck('month',statpers,fpedats)=0 and statpers<=fpedats;
run;
proc sql;
  create table work.sum_key as
  select ticker,fpedats,count(*) as n
  from work.sum0 group by ticker,fpedats;
  create table work.sum1 as
  select s.* from work.sum0 as s inner join work.sum_key as k
    on s.ticker=k.ticker and s.fpedats=k.fpedats
  where k.n=1;
quit;

data work.act0;
  set ib.act_epsus(keep=ticker pends pdicity measure anndats value curr_act usfirm
                   where=(pends between '01jan1984'd and '31dec2001'd
                          and pdicity='QTR' and measure='EPS' and usfirm=1 and not missing(value)));
run;
proc sql;
  create table work.act_key as
  select ticker,pends,anndats,count(*) as n
  from work.act0 group by ticker,pends,anndats;
  create table work.act1 as
  select a.* from work.act0 as a inner join work.act_key as k
    on a.ticker=k.ticker and a.pends=k.pends and a.anndats=k.anndats
  where k.n=1;
  create table work.sum_adj as
  select s.*,a.value as act_adj,a.curr_act as act_curr,
         (not missing(a.value) and abs(a.value-s.actual)<1e-9) as amt_match
  from work.sum1 as s left join work.act1 as a
    on s.ticker=a.ticker and s.fpedats=a.pends and s.anndats_act=a.anndats;
quit;

/* Separate unadjusted summary and actual inputs for same-row sign diagnostics. */
data work.sumu0;
  set ib.statsumu_epsus(keep=ticker statpers fpedats fiscalp fpi measure medest curcode numest usfirm
                        where=(fpedats between '01jan1984'd and '31dec2001'd
                               and fiscalp='QTR' and measure='EPS' and usfirm=1 and not missing(medest)));
  if intck('month',statpers,fpedats)=0 and statpers<=fpedats;
run;
data work.actu0;
  set ib.actu_epsus(keep=ticker pends pdicity measure anndats value curr_act usfirm
                    where=(pends between '01jan1984'd and '31dec2001'd
                           and pdicity='QTR' and measure='EPS' and usfirm=1 and not missing(value)));
run;
proc sql;
  create table work.sumu_key as
  select ticker,statpers,fpedats,fpi,count(*) as n
  from work.sumu0 group by ticker,statpers,fpedats,fpi;
  create table work.sumu1 as
  select s.* from work.sumu0 as s inner join work.sumu_key as k
    on s.ticker=k.ticker and s.statpers=k.statpers and s.fpedats=k.fpedats and s.fpi=k.fpi
  where k.n=1;
  create table work.actu_key as
  select ticker,pends,anndats,count(*) as n
  from work.actu0 group by ticker,pends,anndats;
  create table work.actu1 as
  select a.* from work.actu0 as a inner join work.actu_key as k
    on a.ticker=k.ticker and a.pends=k.pends and a.anndats=k.anndats
  where k.n=1;
  create table work.sign_src as
  select s.*,u.medest as med_unadj,u.curcode as cur_unadj,u.numest as n_unadj,
         a.value as act_unadj,a.curr_act as curr_unadj,
         (not missing(u.medest) and not missing(a.value)) as unadj_pair
  from work.sum_adj as s
  left join work.sumu1 as u
    on s.ticker=u.ticker and s.statpers=u.statpers and s.fpedats=u.fpedats and s.fpi=u.fpi
  left join work.actu1 as a
    on s.ticker=a.ticker and s.fpedats=a.pends and s.anndats_act=a.anndats;
quit;

/* Match the final-month CRSP price and the unique dated I/B/E/S ticker link. */
proc sql;
  create table work.price_src as
  select s.*,m.mktday
  from work.sign_src as s inner join work.monthend as m
    on intnx('month',s.fpedats,0,'end')=m.month;
  create table work.ib_link_n as
  select s.ticker,s.fpedats,
         count(distinct h.permno) as nperm,
         min(h.permno) as permno,
         min(h.score) as linkscore
  from work.price_src as s inner join hist.ibcrsphist as h
    on s.ticker=h.ticker and h.permno>0 and h.sdate<=s.statpers
   and (missing(h.edate) or h.edate>=s.mktday)
  group by s.ticker,s.fpedats;
  create table work.ib_link as
  select s.*,l.permno,l.linkscore
  from work.price_src as s inner join work.ib_link_n as l
    on s.ticker=l.ticker and s.fpedats=l.fpedats
  where l.nperm=1;
  create table work.ann_date as
  select distinct anndats_act as anndate from work.ib_link where not missing(anndats_act);
  create table work.ann_map as
  select a.anndate,min(t.date) as anntrade format=date9.
  from work.ann_date as a left join work.trade as t on t.date>=a.anndate
  group by a.anndate;
  create table work.price_full as
  select s.*,abs(pm.prc) as p_month,pm.cfacpr as f_month,
         abs(ps.prc) as p_stat,ps.cfacpr as f_stat,
         pa.cfacpr as f_ann
  from work.ib_link as s
  left join cr.dsf as pm on pm.permno=s.permno and pm.date=s.mktday
  left join cr.dsf as ps on ps.permno=s.permno and ps.date=s.statpers
  left join work.ann_map as am on am.anndate=s.anndats_act
  left join cr.dsf as pa on pa.permno=s.permno and pa.date=am.anntrade;
  create table work.ib_ccm_cand as
  select s.*,c.gvkey,c.datadate,c.qseq,c.qcal,c.fyearq,c.fqtr,c.rdq,
         c.prccq,c.cshoq,c.ceqq,c.curcdq,c.curncdq,c.mb
  from work.price_full as s inner join work.ccm_pair as c
    on c.permno=s.permno and c.datadate=s.fpedats;
  create table work.ib_ccm_n as
  select ticker,fpedats,count(distinct gvkey) as ngv,count(*) as nrow
  from work.ib_ccm_cand group by ticker,fpedats;
  create table work.ib_ccm1 as
  select a.* from work.ib_ccm_cand as a inner join work.ib_ccm_n as n
    on a.ticker=n.ticker and a.fpedats=n.fpedats
  where n.ngv=1 and n.nrow=1;
  create table work.company_n as
  select gvkey,datadate,count(distinct ticker) as nticker
  from work.ib_ccm1 group by gvkey,datadate;
  create table work.ib_comp as
  select a.* from work.ib_ccm1 as a inner join work.company_n as n
    on a.gvkey=n.gvkey and a.datadate=n.datadate
  where n.nticker=1;
quit;

/* Verify the quarter-price currency against the linked CRSP U.S. close. */
data work.price_unit0;
  set work.ib_ccm_cand;
  if prccq>0 and p_month>0 then price_ratio=abs(prccq)/p_month;
run;
proc means data=work.price_unit0 n mean p1 p50 p99 noprint;
  class curcdq curncdq;
  var price_ratio;
  output out=work.price_unit_stat n=price_n mean=price_mean p1=price_p1
                                 p50=price_p50 p99=price_p99;
run;
proc print data=work.price_unit_stat noobs;
  where _type_=3;
  var curcdq curncdq price_n price_mean price_p1 price_p50 price_p99;
  title 'Matched Compustat quarter price to CRSP fiscal-month close by currency';
run;
title;

/* Retain the same currency unit, adjusted actual/forecast basis and positive price. */
data work.ib_eligible;
  set work.ib_comp;
  curr_ok=(upcase(strip(curcode)) in ('','USD') and upcase(strip(curr_act))='USD'
           and upcase(strip(act_curr))='USD');
  price_ok=(p_month>0 and not missing(p_month));
  amount_ok=(amt_match=1);
  /* Event rows need a valid EPS/price comparison, not a second MB screen. */
  event_mb_ok=(not missing(mb) and mb>0);
  if curr_ok and price_ok and amount_ok
     and not missing(anndats_act) and anndats_act>statpers;
  good=(act_adj>medest);
  bad=(act_adj<medest);
  neutral=(act_adj=medest);
  unadj_ok=(unadj_pair=1 and upcase(strip(cur_unadj)) in ('','USD')
            and upcase(strip(curr_unadj))='USD');
  factor_ok=(f_stat>0 and f_ann>0 and not missing(f_stat) and not missing(f_ann));
  if unadj_ok then do;
    good_raw=(act_unadj>med_unadj);
    bad_raw=(act_unadj<med_unadj);
    neutral_raw=(act_unadj=med_unadj);
  end;
  if unadj_ok and factor_ok then do;
    med_aligned=med_unadj*(f_ann/f_stat);
    good_aligned=(act_unadj>med_aligned);
    bad_aligned=(act_unadj<med_aligned);
    neutral_aligned=(act_unadj=med_aligned);
    common_sign=1;
    factor_changed=(f_ann ne f_stat);
  end;
  else common_sign=0;
run;

/* Enforce one firm-quarter in the eligible formation pool, then rank by quarter. */
proc sql;
  create table work.form_key as
  select gvkey,datadate,count(*) as n
  from work.ib_eligible group by gvkey,datadate;
  create table work.form1 as
  select a.* from work.ib_eligible as a inner join work.form_key as k
    on a.gvkey=k.gvkey and a.datadate=k.datadate
  where k.n=1 and not missing(a.mb) and a.mb>0;
quit;
proc sort data=work.form1 out=work.form_sort;
  by qcal;
run;
proc rank data=work.form_sort out=work.form_rank groups=5;
  by qcal;
  var mb;
  ranks growth;
run;

/* Build the matched follow-up event and its exact previous fiscal-quarter RDQ. */
proc sql;
  create table work.event0 as
  select e.*,p.rdq as prev_rdq format=date9.,p.datadate as prev_date format=date9.,
         intnx('qtr',e.datadate,0,'b') as qstart format=date9.
  from work.ib_eligible as e inner join work.compq as p
    on p.gvkey=e.gvkey and p.qseq=e.qseq-1
  where not missing(e.rdq) and not missing(p.rdq) and e.rdq>p.rdq
    and e.rdq>e.statpers and e.anndats_act>e.statpers;
  create table work.qbeg_date as
  select distinct qstart from work.event0;
  create table work.qbeg_map as
  select q.qstart,min(t.date) as qbeg_date format=date9.
  from work.qbeg_date as q left join work.trade as t on t.date>=q.qstart
  group by q.qstart;
  create table work.event0_cap as
  select e.*,q.qbeg_date,abs(d.prc)*d.shrout as cap_begin
  from work.event0 as e left join work.qbeg_map as q on q.qstart=e.qstart
  left join cr.dsf(keep=permno date prc shrout
                   where=(date between '01jan1984'd and '31dec2001'd)) as d
    on d.permno=e.permno and d.date=q.qbeg_date;
  create table work.rdq_date as
  select distinct rdq as rdate from work.event0_cap
  union
  select distinct prev_rdq as rdate from work.event0_cap;
  create table work.rdq_map as
  select r.rdate,min(t.trdno) as first_after
  from work.rdq_date as r left join work.trade as t on t.date>r.rdate
  group by r.rdate;
  create table work.int0 as
  select e.*,p.first_after+1 as start_no,c.first_after as end_no
  from work.event0_cap as e
  left join work.rdq_map as p on p.rdate=e.prev_rdq
  left join work.rdq_map as c on c.rdate=e.rdq;
  create table work.intervals as
  select i.*,s.date as start_date format=date9.,t.date as end_date format=date9.,
         t.trdno-s.trdno+1 as expected
  from work.int0 as i
  inner join work.trade as s on s.trdno=i.start_no
  inner join work.trade as t on t.trdno=i.end_no
  where i.end_no>=i.start_no and t.date<='31dec2002'd;
quit;
data work.intervals;
  set work.intervals;
  eventid=_n_;
run;

/* Require the same eligible CCM link to cover both announcement-window endpoints. */
proc sql;
  create table work.ret_link_n as
  select i.eventid,count(distinct l.lpermno) as nperm
  from work.intervals as i left join ccm.ccmxpf_linktable as l
    on l.gvkey=i.gvkey and l.lpermno=i.permno
   and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and (l.linkdt=.B or (not missing(l.linkdt) and l.linkdt<=i.start_date))
   and (l.linkenddt=.E or (not missing(l.linkenddt) and l.linkenddt>=i.end_date))
  group by i.eventid;
  create table work.intervals_linked as
  select i.*,l.nperm as valid_interval_links
  from work.intervals as i inner join work.ret_link_n as l on i.eventid=l.eventid
  where l.nperm=1;
quit;

/* Compound the stock and VWRETD series separately; retain only complete intervals. */
proc sql;
  create table work.ret_days as
  select i.eventid,i.expected,d.permno,d.date,d.ret,m.vwretd
  from work.intervals_linked as i inner join cr.dsf(keep=permno date ret
                                                     where=(date between '01jan1984'd and '31dec2002'd)) as d
    on d.permno=i.permno and d.date between i.start_date and i.end_date
  left join cr.dsi as m on m.date=d.date;
quit;
proc sort data=work.ret_days;
  by eventid date;
run;
data work.ret_compound;
  set work.ret_days;
  by eventid;
  retain nday nmiss stockprod marketprod;
  if first.eventid then do;
    nday=0; nmiss=0; stockprod=1; marketprod=1;
  end;
  nday+1;
  if missing(ret) or missing(vwretd) then nmiss+1;
  else do;
    stockprod=stockprod*(1+ret);
    marketprod=marketprod*(1+vwretd);
  end;
  if last.eventid then do;
    stockret=stockprod-1;
    marketret=marketprod-1;
    fullret=stockret-marketret;
    if nmiss>0 or nday ne expected then fullret=.;
    output;
  end;
  keep eventid nday nmiss stockret marketret fullret;
run;
proc sql;
  create table work.event_ret as
  select i.*,r.nday,r.nmiss,r.stockret,r.marketret,r.fullret
  from work.intervals as i left join work.ret_compound as r on i.eventid=r.eventid;
  create table work.event_eligible as
  select * from work.event_ret where not missing(fullret);
quit;

/* P. 7 size-adjustment diagnostic: rank quarter-begin market cap before cohort repeats. */
proc sql;
  create table work.qstart_link as
  select distinct e.eventid,l.lpermno
  from work.event_eligible as e inner join ccm.ccmxpf_linktable as l
    on l.gvkey=e.gvkey and l.lpermno=e.permno
   and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and (l.linkdt=.B or (not missing(l.linkdt) and l.linkdt<=e.qbeg_date))
   and (l.linkenddt=.E or (not missing(l.linkenddt) and l.linkenddt>=e.qbeg_date))
  where e.cap_begin>0 and not missing(e.cap_begin) and not missing(e.stockret);
  create table work.size_in as
  select e.* from work.event_eligible as e inner join work.qstart_link as l
    on e.eventid=l.eventid and e.permno=l.lpermno;
quit;
proc sort data=work.size_in out=work.size_sort;
  by qcal;
run;
proc rank data=work.size_sort out=work.size_rank groups=10;
  by qcal;
  var cap_begin;
  ranks size_decile;
run;
proc sql;
  create table work.size_port as
  select qcal,size_decile,count(*) as size_n,mean(stockret) as ew_size_ret
  from work.size_rank group by qcal,size_decile;
  create table work.size_event as
  select a.eventid,a.size_decile,p.size_n,p.ew_size_ret,
         a.stockret-p.ew_size_ret as fullret_size
  from work.size_rank as a inner join work.size_port as p
    on a.qcal=p.qcal and a.size_decile=p.size_decile;
  create table work.event_final as
  select e.*,s.size_decile,s.size_n,s.ew_size_ret,s.fullret_size
  from work.event_eligible as e left join work.size_event as s on e.eventid=s.eventid;
quit;

/* Follow each formation cohort through at most 20 later fiscal quarters. */
proc sql;
  create table work.panel0 as
  select f.gvkey,f.datadate as form_date format=date9.,f.fyearq as form_fyear,
         f.fqtr as form_fqtr,f.qseq as form_qseq,f.qcal as form_qcal,
         f.growth,f.mb as form_mb,
         e.datadate as event_date format=date9.,e.fyearq as event_fyear,
         e.fqtr as event_fqtr,e.qseq as event_qseq,e.qcal as event_qcal,
         e.eventid,e.event_mb_ok,e.fullret,e.fullret_size,e.stockret,e.marketret,e.size_decile,e.size_n,
         e.ew_size_ret,e.cap_begin,e.qbeg_date,
         e.good,e.bad,e.neutral,e.good_raw,e.bad_raw,e.neutral_raw,
         e.good_aligned,e.bad_aligned,e.neutral_aligned,e.common_sign,e.factor_changed,
         e.fpi,e.curcode,e.curr_act,e.curcdq,e.curncdq,e.cur_unadj,e.curr_unadj,
         e.amt_match,e.curr_ok,e.price_ok,e.unadj_ok,e.factor_ok,
         e.p_month,e.f_stat,e.f_ann,e.linkscore,e.permno,e.rdq,e.prev_rdq,
         e.start_date,e.end_date,e.expected,e.nday,e.nmiss,
         e.act_adj,e.medest,e.act_unadj,e.med_unadj,e.anndats_act,e.statpers
  from work.form_rank as f inner join work.event_final as e
    on e.gvkey=f.gvkey and e.qseq>f.qseq and e.qseq<=f.qseq+20
  where e.datadate between '01jan1984'd and '31dec2001'd and e.datadate>f.datadate;
quit;
data out.growth_value_quarters;
  set work.panel0;
  event_cyear=year(event_date);
  horizon=event_qseq-form_qseq;
  horizon_year=ceil(horizon/4);
  calendar_horizon=intck('qtr',form_date,event_date);
  horizon_calendar_diff=(calendar_horizon ne horizon);
  size_ok=(not missing(fullret_size));
  goodgrowth=good*growth;
  badgrowth=bad*growth;
  goodrawgrowth=good_raw*growth;
  badrawgrowth=bad_raw*growth;
  goodalignedgrowth=good_aligned*growth;
  badalignedgrowth=bad_aligned*growth;
  label fullret='Market-adjusted fullret'
        event_cyear='Calendar year of event fiscal-period date'
        growth='Formation-quarter MB quintile (0 to 4)'
        good='Adjusted I/B/E/S positive surprise'
        bad='Adjusted I/B/E/S negative surprise'
        goodgrowth='Adjusted good surprise x growth'
        badgrowth='Adjusted bad surprise x growth'
        event_mb_ok='Positive currency-consistent MB available in event quarter'
        common_sign='Unadjusted sign and CRSP factor support'
        size_ok='Quarter-begin market-cap size portfolio available'
        factor_changed='CFACPR changed from STATPERS to announcement';
  format form_date event_date end_date start_date rdq prev_rdq date9.;
run;

/* Aggregate eligibility, units, link, horizon, factor and event-window evidence. */
proc sql;
  title 'Skinner-Sloan source matching and eligibility counts';
  select count(*) as summary_final_month,
         sum(not missing(act_adj)) as adjusted_actual_match_rows,
         sum(amt_match) as adjusted_actual_amount_matches,
         sum(upcase(strip(curcode)) in ('','USD') and upcase(strip(curr_act))='USD') as usd_currency_rows,
         sum(upcase(strip(curcode)) not in ('','USD') or upcase(strip(curr_act)) ne 'USD') as currency_exceptions,
         sum(not missing(p_month) and p_month>0) as positive_month_end_prices,
         sum(not missing(p_stat) and p_stat>0) as positive_statpers_prices,
         sum(not missing(f_stat) and f_stat>0 and not missing(f_ann) and f_ann>0) as positive_factor_pairs,
         sum(not missing(unadj_pair) and unadj_pair=1) as unadjusted_amount_pairs
  from work.price_full;
  select linkscore,count(*) as unique_ticker_periods
  from work.ib_link group by linkscore order by linkscore;
  select fpi,count(*) as unique_period_records
  from work.ib_eligible group by fpi order by fpi;
  select count(*) as company_quarters,
         sum(not missing(rdq)) as nonmissing_rdq,
         sum(rdq>'31dec2002'd) as rdq_after_2002,
         sum(not missing(mb) and mb>0) as positive_currency_consistent_mb
  from work.compq;
  select upcase(strip(curcdq)) as Compustat_currency,
         upcase(strip(curncdq)) as native_currency,
         count(*) as company_quarters,
         sum(not missing(prccq) and prccq>0 and not missing(cshoq) and cshoq>0
             and not missing(ceqq) and ceqq>0) as positive_mb_inputs,
         sum(not missing(mb) and mb>0) as currency_consistent_mb
  from work.comp0
  group by calculated Compustat_currency,calculated native_currency
  order by calculated Compustat_currency,calculated native_currency;
  select count(*) as duplicate_gvkey_qseq_keys,
         sum(n) as dup_qseq_rows
  from work.qseq_dup;
  select count(*) as duplicate_gvkey_datadate_keys,
         sum(n) as dup_datadate_rows
  from work.comp_dup;
  select count(*) as eligible_ibes_comp_quarters,
         sum(anndats_act<=statpers) as ibes_announce_not_after_snapshot,
         sum(rdq<=statpers) as comp_rdq_not_after_snapshot,
         sum(not missing(unadj_ok) and unadj_ok=1) as unadjusted_usd_pairs,
         sum(common_sign) as factor_supported_pairs,
         sum(factor_changed=0 and common_sign=1) as stable_factor_pairs,
         sum(factor_changed=1 and common_sign=1) as changed_factor_pairs
  from work.ib_eligible;
  select count(*) as forecast_price_eligible,
         sum(event_mb_ok) as positive_mb_quarters,
         sum(not missing(ceqq) and ceqq<0 and prccq>0 and cshoq>0
             and not missing(curcdq) and not missing(curncdq)
             and upcase(strip(curcdq))=upcase(strip(curncdq))) as negative_book_quarters,
         sum(not missing(ceqq) and ceqq=0) as zero_book_quarters,
         sum(missing(ceqq)) as missing_book_quarters,
         sum(not missing(ceqq) and not missing(curcdq) and not missing(curncdq)
             and upcase(strip(curcdq)) ne upcase(strip(curncdq))) as currency_mismatch_quarters
  from work.ib_eligible;
  select count(*) as formation_firm_quarters,
         count(distinct gvkey) as distinct_formation_firms,
         min(datadate) as first_formation_date format=date9.,
         max(datadate) as last_formation_date format=date9.
  from work.form_rank;
  select event_mb_ok,
         count(*) as unique_complete_event_windows,
         count(distinct gvkey) as distinct_event_firms
  from work.event_eligible
  group by event_mb_ok order by event_mb_ok;
  select horizon_year,count(*) as rows,min(horizon) as first_quarter,max(horizon) as last_quarter
  from out.growth_value_quarters group by horizon_year order by horizon_year;
  select count(*) as final_panel_rows,
         sum(event_mb_ok) as strict_event_mb_rows,
         sum(not event_mb_ok) as no_event_mb_rows,
         sum(amt_match) as adjusted_actual_amount_matches,
         sum(curr_ok) as same_currency_ibes_pairs,
         sum(price_ok) as positive_fiscal_month_prices,
         sum(unadj_ok) as unadj_ccy_matched,
         sum(factor_ok) as positive_crsp_factor_pairs,
         sum(factor_changed=0 and factor_ok=1) as stable_share_basis_pairs,
         sum(factor_changed=1 and factor_ok=1) as changed_share_basis_pairs
  from out.growth_value_quarters;
  select count(*) as forecast_announcement_candidates,
         sum(rdq>'31dec2002'd) as rdq_after_2002,
         sum(rdq<='31dec2002'd and not missing(rdq)) as rdq_by_2002,
         min(rdq) as first_rdq format=date9.,max(rdq) as last_rdq format=date9.
  from work.event0;
  select count(*) as unique_eligible_event_rows,
         sum(not missing(cap_begin) and cap_begin>0) as quarter_begin_cap_rows,
         sum(missing(cap_begin) or cap_begin<=0) as quarter_begin_cap_missing
  from work.event0_cap;
  select event_mb_ok,count(*) as repeated_panel_rows,
         count(distinct gvkey) as distinct_firms,
         count(distinct eventid) as unique_event_windows
  from out.growth_value_quarters
  group by event_mb_ok order by event_mb_ok;
  select count(*) as size_portfolio_cells,
         sum(size_n) as event_rows_in_size_portfolios,
         min(size_n) as smallest_cell_n,max(size_n) as largest_cell_n
  from work.size_port;
  select qcal,size_decile,size_n,ew_size_ret
  from work.size_port order by qcal,size_decile;
  select count(*) as return_interval_candidates,
         sum(nperm=1) as intervals_valid_ccm_link,
         sum(nperm ne 1) as intervals_no_unique_ccm,
         sum(missing(start_no)) as no_prior_trading_endpoint,
         sum(missing(end_no)) as no_current_trading_endpoint,
         sum(not missing(start_no) and not missing(end_no) and end_no<start_no) as reversed_intervals
  from work.intervals as a left join work.ret_link_n as l on a.eventid=l.eventid;
  select count(*) as return_event_rows,
         sum(not missing(fullret)) as complete_fullret_rows,
         sum(not missing(nday) and missing(fullret)) as incomplete_daily_return_rows,
         sum(nmiss>0) as rows_with_missing_daily_return
  from work.event_ret;
  select year(form_date) as formation_calendar_year,
         year(event_date) as event_calendar_year,
         count(*) as rows,
         min(end_date) as first_return_endpoint format=date9.,
         max(end_date) as last_return_endpoint format=date9.,
         sum(common_sign) as common_sign_rows,
         sum(horizon_calendar_diff) as n_calendar_fiscal_diff
  from out.growth_value_quarters
  group by calculated formation_calendar_year,calculated event_calendar_year
  order by calculated formation_calendar_year,calculated event_calendar_year;
  select horizon_year,count(*) as rows,sum(good) as good,sum(bad) as bad,
         sum(common_sign) as common_sign_rows,
         sum(size_ok) as size_adjusted_rows,
         sum(horizon_calendar_diff) as n_calendar_fiscal_diff
  from out.growth_value_quarters group by horizon_year order by horizon_year;
  select horizon,calendar_horizon,count(*) as rows
  from out.growth_value_quarters where horizon_calendar_diff=1
  group by horizon,calendar_horizon order by horizon,calendar_horizon;
  select fpi,count(*) as final_followup_rows
  from out.growth_value_quarters group by fpi order by fpi;
  select sum(common_sign) as n_common,
         sum(factor_changed=0 and common_sign=1) as n_stable,
         sum(factor_changed=1 and common_sign=1) as n_changed,
         sum((good ne good_raw or bad ne bad_raw) and common_sign=1) as raw_disagreement,
         sum(good*bad_raw+bad*good_raw) as raw_reversal,
         sum((good ne good_aligned or bad ne bad_aligned) and common_sign=1) as aligned_disagreement,
         sum(good*bad_aligned+bad*good_aligned) as aligned_reversal,
         sum(((good ne good_raw or bad ne bad_raw) and common_sign=1) and factor_changed=0) as raw_disagreement_stable,
         sum((good*bad_raw+bad*good_raw) and common_sign=1 and factor_changed=0) as raw_reversal_stable,
         sum(((good ne good_raw or bad ne bad_raw) and common_sign=1) and factor_changed=1) as raw_disagreement_changed,
         sum((good*bad_raw+bad*good_raw) and common_sign=1 and factor_changed=1) as raw_reversal_changed,
         sum(((good ne good_aligned or bad ne bad_aligned) and common_sign=1) and factor_changed=1) as aligned_disagreement_changed,
         sum((good*bad_aligned+bad*good_aligned) and common_sign=1 and factor_changed=1) as aligned_reversal_changed
  from out.growth_value_quarters;
  select min(form_date) as first_formation format=date9.,max(form_date) as last_formation format=date9.,
         min(event_date) as first_event format=date9.,max(event_date) as last_event format=date9.,
         min(start_date) as first_return_start format=date9.,max(end_date) as last_return_end format=date9.,
         count(*) as final_rows,min(horizon) as min_horizon,max(horizon) as max_horizon,
         sum(event_date<=form_date) as nonforward_date_pairs,
         sum(horizon<1 or horizon>20) as horizon_outside_one_to_twenty,
         sum(horizon_calendar_diff) as n_calendar_fiscal_diff,
         sum(size_ok) as size_adjusted_rows
  from out.growth_value_quarters;
  title;
quit;

