options nodate nonumber linesize=200 pagesize=1000 errorabend;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname out "data";

/* Source rows and full issuer announcement history. */
data comp0;
  set comp.fundq(keep=gvkey datadate fyearq fqtr fyr rdq ceqq ibq doq spiq xidoq
      prccq cshoq indfmt consol popsrc datafmt
      where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
             and '01JAN1970'd<=rdq and rdq<='31DEC2000'd));
  if missing(gvkey) or missing(rdq) then delete;
  annyr=year(rdq);
  annq=qtr(rdq);
run;

proc sql;
  title "COMP.FUNDQ event rows and duplicate release keys";
  select count(*) as source_rows,
         count(distinct gvkey) as issuers,
         sum(rdq<datadate) as announcement_before_period_end,
         sum(missing(spiq)) as missing_spiq,
         sum(missing(doq)) as missing_doq
  from comp0 where annyr between 1972 and 1998;
  create table event_key_counts as
  select gvkey,rdq,count(*) as nsrc,count(distinct datadate) as ndatadate
  from comp0 group by gvkey,rdq;
  select sum(nsrc>1) as duplicate_gvkey_rdq,
         sum(nsrc>1 and ndatadate>1) as dup_rows_multi_date
  from event_key_counts;
quit;

/* One announcement event per issuer and RDQ. Keep earliest period-end on duplicate keys. */
proc sort data=comp0 out=comp_sort;
  by gvkey rdq datadate fyearq fqtr;
run;
data comp_events;
  set comp_sort;
  by gvkey rdq;
  if first.rdq;
run;

/* Use distinct CRSP.DSF dates as the stock trading calendar. DSI returns are
   separately left-joined below for AVAR market-model construction. */
data cal0;
  set crsp.dsf(keep=date where=('01JAN1970'd<=date and date<='31DEC2000'd));
  if not missing(date);
run;
proc sort data=cal0 nodupkey;
  by date;
run;
data cal;
  set cal0;
  calix+1;
run;
data dsi0;
  set crsp.dsi(keep=date ewretd ewretx where=('01JAN1970'd<=date and date<='31DEC2000'd));
  if not missing(date);
run;
proc sort data=dsi0 out=dsi nodupkey;
  by date;
run;
proc sql;
  title "CRSP.DSF session dates and CRSP.DSI market-return coverage";
  select count(*) as dsf_sessions,
         sum(not missing(d.ewretd)) as dsf_dates_with_ewretd,
         sum(not missing(d.ewretx)) as dsf_dates_with_ewretx
  from cal c left join dsi d on c.date=d.date;
  select count(*) as dsi_dates,
         sum(missing(c.date)) as dsi_dates_without_dsf
  from dsi d left join cal c on d.date=c.date;
quit;
proc sort data=cal out=cal_desc;
  by descending date;
run;
data all_dates;
  do date='01JAN1970'd to '31DEC2000'd;
    output;
  end;
run;
proc sort data=all_dates;
  by descending date;
run;
data calmap;
  merge all_dates(in=aday) cal_desc(in=asess keep=date calix rename=(calix=nextix));
  by descending date;
  retain futureix;
  if asess then futureix=nextix;
  if aday then do;
    nextix=futureix;
    output;
  end;
  keep date nextix;
run;
proc sql;
  create table all_ev as
  select e.*,m.nextix as eventix,(e.rdq ne c.date) as moved
  from comp_events e left join calmap m on e.rdq=m.date
  left join cal c on m.nextix=c.calix;
quit;

/* Union of all issuer release masks: every announcement, sampled or not, +/-20 sessions. */
data mask_raw;
  set all_ev(keep=gvkey eventix);
  if not missing(eventix) then do;
    calix=eventix-20;
    do while(calix<=eventix+20);
      output;
      calix+1;
    end;
  end;
  keep gvkey calix;
run;
proc sort data=mask_raw out=mask_day nodupkey;
  by gvkey calix;
run;

/* Candidate unit is an issuer x calendar announcement year with four distinct RDQs. */
proc sql;
  create table candidates as
  select gvkey,annyr,count(*) as n_events
  from all_ev
  where annyr between 1972 and 1998
  group by gvkey,annyr
  having count(*)=4;
  title "Eligible issuer-year draw pools before CRSP/accounting screens";
  select annyr,count(*) as candidate_firms from candidates group by annyr order by annyr;
quit;
proc sort data=candidates;
  by annyr gvkey;
run;
proc surveyselect data=candidates out=draw method=srs n=1000 seed=20261225;
  strata annyr;
run;
proc sql;
  create table draw_events0 as
  select e.*
  from all_ev e inner join draw d on e.gvkey=d.gvkey and e.annyr=d.annyr
  where e.annyr between 1972 and 1998;
quit;
proc sort data=draw_events0;
  by annyr gvkey rdq datadate;
run;
data draw_events;
  set draw_events0;
  eventid+1;
run;

/* Effective-dated primary LC/LU, P/C link at the announcement date. */
proc sql;
  create table link_candidate as
  select distinct e.eventid,l.lpermno
  from draw_events e inner join ccm.ccmxpf_linktable
      (keep=gvkey lpermno linkdt linkenddt linktype linkprim) l
    on e.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and not missing(l.lpermno)
   and (missing(l.linkdt) or l.linkdt<=e.rdq)
   and (missing(l.linkenddt) or l.linkenddt>=e.rdq);
  create table link_count as
  select eventid,count(*) as nlink,min(lpermno) as permno
  from link_candidate group by eventid;
  create table event_link as
  select e.*,coalesce(l.nlink,0) as nlink,l.permno
  from draw_events e left join link_count l on e.eventid=l.eventid;
quit;

proc sql;
  title "Sample and dated link counts";
  select count(*) as sampled_events,
         count(distinct cats(annyr,'|',gvkey)) as sampled_issuer_years,
         sum(nlink=1) as exactly_one_dated_permno,
         sum(nlink=0) as no_dated_link,
         sum(nlink>1) as ambiguous_dated_link,
         sum(moved=1) as rdq_mapped_to_next_session,
         sum(rdq<datadate) as rdq_before_fiscal_period_end
  from event_link;
quit;

proc sort data=event_link(where=(nlink=1)) out=perm_source(keep=permno) nodupkey;
  by permno;
run;
data permnos;
  set perm_source;
run;

/* Restrict the named daily file to dated event securities before event-window joins. */
data dsf_sub;
  if _n_=1 then do;
    declare hash hp(dataset:'work.permnos');
    hp.defineKey('PERMNO');
    hp.defineDone();
  end;
  set crsp.dsf(keep=permno date prc vol ret shrout
      where=('01JAN1970'd<=date and date<='31DEC2000'd));
  if hp.check()=0;
run;
proc sort data=dsf_sub;
  by date permno;
run;
proc sort data=cal;
  by date;
run;
proc sort data=dsi;
  by date;
run;
data daily;
  merge dsf_sub(in=stock) cal(in=session) dsi(keep=date ewretd ewretx);
  by date;
  if stock and session;
  if not missing(vol) and shrout>0 then volratio=vol/(shrout*1000);
  else volratio=.;
run;
proc sort data=daily;
  by permno calix;
run;
proc sort data=event_link;
  by permno;
run;
proc sql;
  create table event_daily0 as
  select e.eventid,e.gvkey,e.rdq,e.annyr,e.annq,e.datadate,e.fyearq,e.fqtr,e.fyr,
         e.ceqq,e.ibq,e.doq,e.spiq,e.xidoq,e.prccq,e.cshoq,e.eventix,e.moved,e.nlink,
         d.date,d.calix,d.prc,d.vol,d.volratio,d.ret,d.shrout,d.ewretd,d.ewretx,
         (d.calix-e.eventix) as offset
  from event_link e inner join daily d
    on e.permno=d.permno and d.calix between e.eventix-345 and e.eventix+345
  where e.nlink=1;
  create table event_daily as
  select a.*,(not missing(m.calix)) as masked
  from event_daily0 a left join mask_day m
    on a.gvkey=m.gvkey and a.calix=m.calix;
quit;

/* Original-period estimation-window availability by outcome, with union masks. */
proc sql;
  create table avail as
  select eventid,
    sum(case when offset between -345 and -20 and masked=0 and not missing(volratio) then 1 else 0 end) as vpre,
    sum(case when offset between 20 and 345 and masked=0 and not missing(volratio) then 1 else 0 end) as vpost,
    sum(case when offset between -345 and -20 and masked=0 and not missing(ret) then 1 else 0 end) as rpre,
    sum(case when offset between 20 and 345 and masked=0 and not missing(ret) then 1 else 0 end) as rpost,
    sum(case when offset between -345 and -20 and masked=0 and not missing(ret) and not missing(ewretd) then 1 else 0 end) as mpre,
    sum(case when offset between 20 and 345 and masked=0 and not missing(ret) and not missing(ewretd) then 1 else 0 end) as mpost,
    sum(case when offset between -345 and -20 and masked=0 and not missing(ret) and not missing(ewretx) then 1 else 0 end) as rprex,
    sum(case when offset between 20 and 345 and masked=0 and not missing(ret) and not missing(ewretx) then 1 else 0 end) as rpostx,
    sum(case when offset between -345 and -20 and masked=0 and not missing(ret) then 1 else 0 end) as rawrpre,
    sum(case when offset between 20 and 345 and masked=0 and not missing(ret) then 1 else 0 end) as rawrpost,
    sum(case when offset between -1 and 1 and not missing(volratio) then 1 else 0 end) as vevent,
    sum(case when offset between -1 and 1 and not missing(ret) and not missing(ewretd) then 1 else 0 end) as revent,
    sum(case when offset between -1 and 1 and not missing(ret) and not missing(ewretx) then 1 else 0 end) as reventx
  from event_daily group by eventid;
  create table volstat as
  select eventid,mean(volratio) as vmean,std(volratio) as vsd,count(volratio) as vest_n
  from event_daily
  where masked=0 and ((offset between -345 and -20) or (offset between 20 and 345))
  group by eventid;
quit;

/* Supporting event-level market models, separately for EWRETD and EWRETX. */
proc sql;
  create table fitdata as
  select d.eventid,d.ret,d.ewretd
  from event_daily d inner join avail a on d.eventid=a.eventid
  where a.mpre>=100 and a.mpost>=100 and d.masked=0
    and ((d.offset between -345 and -20) or (d.offset between 20 and 345))
    and not missing(d.ret) and not missing(d.ewretd);
  create table fitdatax as
  select d.eventid,d.ret,d.ewretx
  from event_daily d inner join avail a on d.eventid=a.eventid
  where a.rprex>=100 and a.rpostx>=100 and d.masked=0
    and ((d.offset between -345 and -20) or (d.offset between 20 and 345))
    and not missing(d.ret) and not missing(d.ewretx);
quit;
proc sort data=fitdata;
  by eventid;
run;
proc sort data=fitdatax;
  by eventid;
run;
proc reg data=fitdata outest=fit_retd noprint;
  by eventid;
  model ret=ewretd;
quit;
proc reg data=fitdatax outest=fit_retx noprint;
  by eventid;
  model ret=ewretx;
quit;
data market_retd;
  set fit_retd;
  where _TYPE_='PARMS';
  keep eventid intercept ewretd _RMSE_;
  rename intercept=alpha_retd ewretd=beta_retd _RMSE_=rmse_retd;
run;
data market_retx;
  set fit_retx;
  where _TYPE_='PARMS';
  keep eventid intercept ewretx _RMSE_;
  rename intercept=alpha_retx ewretx=beta_retx _RMSE_=rmse_retx;
run;
proc sql;
  create table avarstat as
  select d.eventid,
    sum(case when m.rmse_retd>0 and not missing(d.ewretd) and not missing(d.ret)
             then (d.ret-(m.alpha_retd+m.beta_retd*d.ewretd))**2/(m.rmse_retd**2) else . end) as avar,
    sum(case when x.rmse_retx>0 and not missing(d.ewretx) and not missing(d.ret)
             then (d.ret-(x.alpha_retx+x.beta_retx*d.ewretx))**2/(x.rmse_retx**2) else . end) as avarx,
    sum(not missing(d.ret) and not missing(d.ewretd)) as avar_event_n,
    max(m.rmse_retd**2) as residual_var,
    max(x.rmse_retx**2) as residual_varx,
    max(m.rmse_retd) as rmse_retd,
    max(x.rmse_retx) as rmse_retx
  from event_daily d left join market_retd m on d.eventid=m.eventid
                      left join market_retx x on d.eventid=x.eventid
  where d.offset between -1 and 1
  group by d.eventid;
quit;

/* Paper screens: joint pre/post daily availability, negative CEQ, then E/P tails. */
proc sort data=event_link; by eventid; run;
proc sort data=avail; by eventid; run;
proc sort data=volstat; by eventid; run;
data epdata;
  merge event_link(in=e) avail volstat;
  by eventid;
  if e;
  /* IBQ is before extraordinary items; subtract separately reported discontinued operations
     and special items. Missing components are treated as unreported zero in the primary. */
  if not missing(ibq) then do;
    core0=ibq-coalesce(doq,0)-coalesce(spiq,0);
    if not missing(prccq) and prccq>0 and not missing(cshoq) and cshoq>0 then ep0=core0/(prccq*cshoq);
    if not missing(spiq) and not missing(doq) then do;
      corecc=ibq-doq-spiq;
      if not missing(prccq) and prccq>0 and not missing(cshoq) and cshoq>0 then epcc=corecc/(prccq*cshoq);
    end;
  end;
  estavail=(vpre>=100 and vpost>=100 and rpre>=100 and rpost>=100);
  nonnegceq=(ceqq>=0 or missing(ceqq));
run;
proc sort data=epdata;
  by annyr annq;
run;
proc rank data=epdata out=ep_rank groups=200;
  by annyr annq;
  var ep0;
  ranks epbin;
run;
proc rank data=ep_rank out=ep_rank2 groups=200;
  by annyr annq;
  var epcc;
  ranks epbincc;
run;
data reg0;
  set ep_rank2;
  time=annyr-1972+72;
  caldum=(fyr=12);
  caltime=caldum*time;
  qindex=4*fyearq+fqtr;
  baseok=(nlink=1 and estavail=1 and nonnegceq=1 and not missing(ep0) and epbin>0 and epbin<199);
  basecc=(nlink=1 and estavail=1 and nonnegceq=1 and not missing(epcc) and epbincc>0 and epbincc<199);
run;
proc sql;
  create table final0 as
  select b.*,a.avar,a.avarx,a.avar_event_n,a.residual_var,a.residual_varx,
         a.rmse_retd,a.rmse_retx
  from reg0 b left join avarstat a on b.eventid=a.eventid;
quit;
/* Recalculate AVOL from event days and retain every sampled event with separate flags. */
proc sql;
  create table avol_value as
  select d.eventid,sum((d.volratio-s.vmean)/s.vsd) as avol,count(d.volratio) as avol_n
  from event_daily d inner join volstat s on d.eventid=s.eventid
  where d.offset between -1 and 1 and not missing(d.volratio) and s.vsd>0
  group by d.eventid;
  create table final1 as
  select f.*,v.avol,v.avol_n
  from final0 f left join avol_value v on f.eventid=v.eventid;
quit;
data out.quarterly_sample;
  set final1;
  avol_ok=(baseok=1 and avol_n=3);
  avar_ok=(baseok=1 and mpre>=100 and mpost>=100 and revent=3 and not missing(avar) and residual_var>0);
  avol_cc=(basecc=1 and avol_n=3);
  avar_cc=(basecc=1 and mpre>=100 and mpost>=100 and revent=3 and not missing(avar) and residual_var>0);
  avol_strict=(avol_ok=1 and moved=0);
  avar_strict=(avar_ok=1 and moved=0);
  avar_ex=avarx;
  avar_ex_ok=(baseok=1 and rprex>=100 and rpostx>=100 and reventx=3 and not missing(avarx) and residual_varx>0);
  keep eventid gvkey rdq datadate annyr annq fyearq fqtr fyr time caldum caltime qindex moved nlink
       ceqq ibq doq spiq xidoq prccq cshoq core0 corecc ep0 epcc epbin epbincc
       vpre vpost rpre rpost mpre mpost rprex rpostx rawrpre rawrpost estavail nonnegceq baseok basecc
       vmean vsd vest_n vevent revent reventx avol avol_n avar avarx avar_ex
       residual_var residual_varx rmse_retd rmse_retx avol_ok avar_ok avol_cc avar_cc
       avol_strict avar_strict avar_ex_ok;
run;

proc sql;
  title "Reconstruction attrition and metric counts";
  select count(*) as draw_events,
         sum(nlink=1) as one_link,
         sum(estavail=1) as joint_100_day_support,
         sum(nlink=1 and estavail=1) as after_link_and_estimation,
         sum(nlink=1 and mpre>=100 and mpost>=100) as paired_market_100_day_support,
         sum(nlink=1 and estavail=1 and ceqq<0) as negative_ceq,
         sum(baseok=1) as after_primary_ep_screen,
         sum(avol_ok=1) as final_avol,
         sum(avar_ok=1) as final_avar,
         sum(basecc=1) as complete_core_ep_screen,
         sum(avol_cc=1) as complete_core_avol,
         sum(avar_cc=1) as complete_core_avar,
         sum(moved=1) as mapped_rdq,
         sum(avol_strict=1) as strict_date_avol,
         sum(avar_strict=1) as strict_date_avar,
         sum(avar_ex_ok=1) as ewretx_avar
  from out.quarterly_sample;
  select annyr,count(*) as sampled_events,
         sum(avol_ok=1) as avol_n,sum(avar_ok=1) as avar_n
  from out.quarterly_sample group by annyr order by annyr;
  select count(*) as market_fit_events,
         sum(residual_var>0) as positive_residual_variance,
         min(residual_var) as min_variance,median(residual_var) as med_variance,
         max(residual_var) as max_variance
  from out.quarterly_sample where baseok=1 and mpre>=100 and mpost>=100;
quit;

proc means data=out.quarterly_sample n mean std p1 p50 p99 max;
  var avol avar ep0 epcc vpre vpost rpre rpost residual_var;
  where avol_ok=1 or avar_ok=1;
run;

proc sort data=out.quarterly_sample out=key_check;
  by gvkey qindex;
run;
data key_check;
  set key_check;
  by gvkey qindex;
  if first.qindex and last.qindex then uniqueq=1;
  else uniqueq=0;
run;
proc sql;
  title "Within-issuer fiscal-quarter key diagnostics";
  select sum(avol_ok=1) as avol_rows,
         sum(avar_ok=1) as avar_rows,
         sum(avol_ok=1 and missing(qindex)) as avol_missing_qindex,
         sum(avar_ok=1 and missing(qindex)) as avar_missing_qindex,
         sum(avol_ok=1 and uniqueq=0) as avol_collision_rows,
         sum(avar_ok=1 and uniqueq=0) as avar_collision_rows,
         sum(rdq<datadate) as rdq_before_fiscal_close
  from key_check;
quit;

title;
