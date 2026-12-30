options errorabend;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname wrdsapps "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname data "data";

/* Annual Compustat records: use only the current and prior fiscal years for
   signals. Do not use realized next-year Compustat records to choose a
   forecast target or screen the year-t sample. */
data work.funda_raw;
    set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd fyr
        act che lct dlc dp at sale seq ceq pstk pstkl pstkrv txditc ib epspx prcc_f csho sich);
    if 1980 <= fyear <= 2001;
    if indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
    if not missing(gvkey) and not missing(datadate) and not missing(fyear);
run;

proc sql;
    create table work.funda_date_dups as
    select gvkey, fyear, datadate, count(*) as nrow
    from work.funda_raw
    group by gvkey, fyear, datadate
    having count(*) > 1;
    create table work.funda_fy_dups as
    select gvkey, fyear, count(*) as ndate
    from work.funda_raw
    group by gvkey, fyear
    having count(*) > 1;
quit;

proc sort data=work.funda_raw out=work.funda_uniq nodupkey;
    by gvkey fyear datadate;
run;
proc sort data=work.funda_uniq;
    by gvkey fyear datadate;
run;
data work.funda;
    set work.funda_uniq;
    by gvkey fyear;
    if last.fyear;
run;

proc sql;
    create table work.funda_pair as
    select a.gvkey, a.fyear, a.datadate, a.curcd, a.fyr, a.sich,
           a.act, a.che, a.lct, a.dlc, a.dp, a.at, a.sale, a.seq, a.ceq,
           a.pstk, a.pstkl, a.pstkrv, a.txditc, a.ib, a.epspx, a.prcc_f, a.csho,
           b.datadate as lagdate, b.curcd as lagcurcd, b.act as act_lag,
           b.che as che_lag, b.lct as lct_lag, b.dlc as dlc_lag,
           b.at as at_lag
    from work.funda as a
    inner join work.funda as b
      on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    where 1981 <= a.fyear <= 2001;
quit;

data work.accounting;
    set work.funda_pair;
    if curcd='USD' and lagcurcd='USD';
    if sale > 25 and at > 50 and at_lag > 0;
    if not missing(act) and not missing(act_lag) and not missing(che) and not missing(che_lag)
       and not missing(lct) and not missing(lct_lag) and not missing(dlc) and not missing(dlc_lag)
       and not missing(dp);
    avg_at=(at+at_lag)/2;
    if avg_at>0 then accrual=((act-act_lag)-(che-che_lag)-((lct-lct_lag)-(dlc-dlc_lag))-dp)/avg_at;
    if missing(accrual) then delete;
run;

/* One dated primary/secondary LC/LU CCM link per GVKEY-year. Ambiguous
   multiple PERMNO mappings are dropped rather than fieldwise coalesced. */
data work.ccmlinks;
    set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype liid);
    if linkprim in ('P','C') and linktype in ('LC','LU') and not missing(linkdt) and not missing(lpermno);
    if missing(linkenddt) then linkenddt='31dec9999'd;
run;
proc sql;
    create table work.ccm_candidate as
    select a.gvkey, a.fyear, a.datadate, l.lpermno as permno
    from work.accounting as a
    inner join work.ccmlinks as l
      on a.gvkey=l.gvkey and l.linkdt<=a.datadate and l.linkenddt>=a.datadate;
    create table work.ccm_key as
    select gvkey, fyear, datadate, count(distinct permno) as nperm,
           min(permno) as permno
    from work.ccm_candidate
    group by gvkey, fyear, datadate;
    create table work.ccm_one as
    select * from work.ccm_key where nperm=1;
    create table work.ccm_base as
    select a.*, b.permno
    from work.accounting as a
    inner join work.ccm_one as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate;
quit;

/* Use the latest dated CRSP descriptor at fiscal close; reject conflicting
   active codes. SICH is preferred, with dated SICCD for missing SICH. */
data work.names;
    set crsp.dsenames(keep=permno namedt nameendt shrcd exchcd siccd cusip ncusip ticker);
    if missing(nameendt) then nameendt='31dec9999'd;
run;
proc sql;
    create table work.name_active as
    select a.gvkey, a.fyear, a.datadate, a.permno,
           n.namedt, n.shrcd, n.exchcd, n.siccd
    from work.ccm_base as a
    inner join work.names as n
      on a.permno=n.permno and n.namedt<=a.datadate and n.nameendt>=a.datadate;
    create table work.name_maxdate as
    select gvkey, fyear, datadate, permno, max(namedt) as namedt
    from work.name_active
    group by gvkey, fyear, datadate, permno;
    create table work.name_last as
    select a.*
    from work.name_active as a
    inner join work.name_maxdate as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate
     and a.permno=b.permno and a.namedt=b.namedt;
    create table work.name_codes as
    select gvkey, fyear, datadate, permno,
           count(distinct shrcd) as nshr, count(distinct exchcd) as nexch,
           count(distinct siccd) as nsic, max(shrcd) as shrcd,
           max(exchcd) as exchcd, max(siccd) as siccd,
           sum(missing(shrcd)) as nmiss_shr,
           sum(missing(exchcd)) as nmiss_exch,
           sum(missing(siccd)) as nmiss_sic
    from work.name_last
    group by gvkey, fyear, datadate, permno;
    create table work.name_one as
    select n.*
    from work.name_codes as n
    inner join work.ccm_base as a
      on n.gvkey=a.gvkey and n.fyear=a.fyear and n.datadate=a.datadate and n.permno=a.permno
    where n.nshr=1 and n.nexch=1 and n.nmiss_shr=0 and n.nmiss_exch=0
      and (not missing(a.sich) or (n.nsic=1 and n.nmiss_sic=0));
    create table work.named_base as
    select a.*, n.shrcd, n.exchcd, n.siccd
    from work.ccm_base as a
    inner join work.name_one as n
      on a.gvkey=n.gvkey and a.fyear=n.fyear and a.datadate=n.datadate and a.permno=n.permno;
quit;

/* Exact fiscal-close price/shares: the last daily quote on or before the
   statement date. Negative PRC is a bid-ask quote, so use ABS(PRC). */
proc sql;
    create table work.fye_date as
    select a.gvkey, a.fyear, a.datadate, a.permno, max(d.date) as fye_pxdate format=date9.
    from work.named_base as a
    left join crsp.dsf(keep=permno date prc shrout cfacshr) as d
      on a.permno=d.permno and d.date<=a.datadate and d.date>=a.datadate-10
    group by a.gvkey, a.fyear, a.datadate, a.permno;
    create table work.fye_quote as
    select a.*, b.fye_pxdate as fye_pxdate, d.prc as fye_prc,
           abs(d.prc) as fye_price, d.shrout as fye_shrout,
           d.cfacshr as fye_cfac, a.datadate-b.fye_pxdate as price_gap
    from work.named_base as a
    left join work.fye_date as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate and a.permno=b.permno
    left join crsp.dsf(keep=permno date prc shrout cfacshr) as d
      on b.permno=d.permno and b.fye_pxdate=d.date;
quit;
data work.sample_pre;
    set work.fye_quote;
    if not missing(sich) then industry=sich;
    else industry=siccd;
    if missing(industry) then delete;
    if 6000 <= industry <= 6999 then delete;
    if shrcd not in (10,11) or exchcd not in (1,2,3) then delete;
    if not missing(fye_price) and 1 <= fye_price <= 250 and fye_shrout>0 and fye_cfac>0;
    fye_me=fye_price*fye_shrout/1000;
    if fye_me<=0 then delete;
    lnmv=log(fye_me);
    if ceq>0 then lnbm=log(ceq/fye_me);
    if not missing(ib) then ep=100*ib/fye_me;
    if prcc_f>0 and not missing(epspx) then ep_eps=100*epspx/prcc_f;
    if not missing(seq) and not missing(txditc) then do;
        if not missing(pstkrv) then pref=pstkrv;
        else if not missing(pstkl) then pref=pstkl;
        else if not missing(pstk) then pref=pstk;
        if not missing(pref) then book_alt=seq-pref+txditc;
    end;
    if book_alt>0 then lnbm_alt=log(book_alt/fye_me);
    format datadate fye_pxdate date9.;
run;

/* Forecast target is dated from information available in year t, not from
   the realized t+1 Compustat report. Use the separate year-t fiscal target
   only to retrieve its actual earnings-announcement date. */
data work.sample_target;
    set work.sample_pre;
    targetdate=intnx('month',datadate,12,'same');
    formation1=intnx('month',datadate,4,'b');
    format targetdate formation1 date9.;
run;

/* Keep the raw same-target FPI timeline intact until the endpoint dates are
   selected. Currency, source flag, analyst count and consensus validity are
   checked only after identifying the event-defined first/last observations. */
data work.ibes_timeline;
    set ibes.statsum_epsus(keep=ticker fpedats statpers measure fiscalp fpi estflag curcode
        numest meanest usfirm anndats_act);
    if upcase(strip(measure))='EPS' and upcase(strip(fiscalp))='ANN'
       and fpi in ('1','2') and not missing(fpedats) and not missing(statpers)
       and not missing(ticker);
run;
proc sql;
    create table work.ibes_endpoint as
    select ticker, fpedats, statpers, fpi,
           min(meanest) as meanest, max(meanest) as meanest_max,
           min(numest) as numest, max(numest) as numest_max,
           min(curcode) as curcode length=8, max(curcode) as curcode_max length=8,
           min(estflag) as estflag length=8, max(estflag) as estflag_max length=8,
           min(usfirm) as usfirm, max(usfirm) as usfirm_max,
           count(*) as nrow,
           count(distinct meanest) as nmean, sum(missing(meanest)) as nmiss_mean,
           count(distinct numest) as nnum, sum(missing(numest)) as nmiss_num,
           count(distinct curcode) as ncur, sum(missing(curcode)) as nmiss_cur,
           count(distinct estflag) as nest, sum(missing(estflag)) as nmiss_est,
           count(distinct usfirm) as nus, sum(missing(usfirm)) as nmiss_us
    from work.ibes_timeline
    group by ticker, fpedats, statpers, fpi;
    create table work.ibes_ann_raw as
    select ticker, fpedats, statpers, anndats_act
    from work.ibes_timeline
    where fpi='1';
    create table work.ibes_ann as
    select ticker, fpedats,
           min(anndats_act) as ann_min format=date9.,
           max(anndats_act) as ann_max format=date9.,
           count(distinct anndats_act) as nann_date,
           sum(missing(anndats_act)) as nann_missing,
           count(*) as nann_row
    from work.ibes_ann_raw
    group by ticker, fpedats;
quit;
data work.ibes_endpoint;
    set work.ibes_endpoint;
    endpoint_ok=(nmean=1 and nmiss_mean=0 and nnum=1 and nmiss_num=0
        and ncur=1 and nmiss_cur=0 and nest=1 and nmiss_est=0
        and nus=1 and nmiss_us=0 and meanest=meanest_max
        and numest=numest_max and curcode=curcode_max
        and estflag=estflag_max and usfirm=usfirm_max
        and not missing(meanest) and numest>0 and strip(curcode)='USD'
        and strip(estflag)='P' and usfirm=1);
    drop meanest_max numest_max curcode_max estflag_max usfirm_max;
run;

/* A missing or contradictory year-t ANNDATS_ACT is not replaced with a
   forecast-month heuristic. Link the ticker to the current PERMNO at the
   dated announcement, then choose the final pre-announcement FY2 and first
   post-announcement FY1 for the same t+1 target. */
data work.ibhist;
    set wrdsapps.ibcrsphist(keep=ticker permno sdate edate score ncusip);
    if score>=0 and score<=2 and not missing(sdate) and not missing(permno);
    if missing(edate) then edate='31dec9999'd;
run;
proc sql;
    /* Restrict the I/B/E/S target-date join to tickers whose dated link
       overlaps the year-t event/formation interval. */
    create table work.sample_ticker as
    select distinct s.*, l.ticker
    from work.sample_target as s
    inner join work.ibhist as l
      on s.permno=l.permno and l.sdate<=s.formation1 and l.edate>=s.datadate;
    create table work.ann_support as
    select s.gvkey, s.fyear, s.permno, s.datadate, s.targetdate, s.formation1,
           s.fye_price, s.fye_shrout, s.fye_cfac, s.fye_pxdate, s.ticker,
           a.ann_min as ann_min format=date9., a.ann_max as ann_max format=date9.,
           a.nann_date, a.nann_missing
    from work.sample_ticker as s
    left join work.ibes_ann as a
      on s.ticker=a.ticker and a.fpedats=s.datadate;
    create table work.ann_candidate as
    select distinct gvkey, fyear, permno, datadate, targetdate, formation1,
           fye_price, fye_shrout, fye_cfac, fye_pxdate, ticker,
           ann_min as ann_date
             format=date9., nann_date, nann_missing
    from work.ann_support
    where nann_date=1 and ann_min>=datadate;
    create table work.pair_timeline as
    select a.gvkey, a.fyear, a.permno, a.datadate, a.targetdate,
           a.formation1, a.fye_price, a.fye_shrout, a.fye_cfac, a.fye_pxdate,
           a.ticker, a.ann_date, a.nann_date, a.nann_missing,
           max(case when t.fpi='2' and t.statpers<=a.ann_date then t.statpers else . end)
               as stat2 format=date9.,
           min(case when t.fpi='1' and t.statpers>=a.ann_date then t.statpers else . end)
               as stat1 format=date9.
    from work.ann_candidate as a
    left join work.ibes_endpoint as t
      on a.ticker=t.ticker and a.targetdate=t.fpedats
    group by a.gvkey, a.fyear, a.permno, a.datadate, a.targetdate,
             a.formation1, a.fye_price, a.fye_shrout, a.fye_cfac, a.fye_pxdate,
             a.ticker, a.ann_date, a.nann_date, a.nann_missing;
    create table work.pair_endpoints as
    select p.*, u1.meanest as mean1, u1.numest as n1, u1.curcode as cur1,
           u1.estflag as flag1, u1.usfirm as us1, u1.nrow as nrow1,
           u1.endpoint_ok as endpoint1_ok, u2.meanest as mean2, u2.numest as n2,
           u2.curcode as cur2, u2.estflag as flag2, u2.usfirm as us2,
           u2.nrow as nrow2, u2.endpoint_ok as endpoint2_ok
    from work.pair_timeline as p
    left join work.ibes_endpoint as u1
      on p.ticker=u1.ticker and p.targetdate=u1.fpedats
     and p.stat1=u1.statpers and u1.fpi='1'
    left join work.ibes_endpoint as u2
      on p.ticker=u2.ticker and p.targetdate=u2.fpedats
     and p.stat2=u2.statpers and u2.fpi='2';
quit;
data work.pair_endpoints;
    set work.pair_endpoints;
    bracket_ok=(not missing(stat2) and not missing(stat1)
        and stat2<=ann_date and ann_date<=stat1);
    strict_ok=(not missing(stat2) and not missing(stat1)
        and stat2<ann_date and ann_date<stat1);
    same_day_fpi2=(not missing(stat2) and stat2=ann_date);
    same_day_fpi1=(not missing(stat1) and stat1=ann_date);
    event_month_ok=(not missing(stat2) and not missing(stat1)
        and stat2<ann_date and ann_date<stat1
        and year(stat1)=year(ann_date) and month(stat1)=month(ann_date)
        and intck('month',stat2,stat1)=1);
    timely=(not missing(stat1) and stat1<formation1);
    endpoints_ok=(endpoint1_ok=1 and endpoint2_ok=1 and cur1='USD' and cur2='USD'
        and flag1='P' and flag2='P' and us1=1 and us2=1
        and n1>0 and n2>0 and not missing(mean1) and not missing(mean2));
run;
proc sql;
    create table work.link_checks as
    select p.*,
           count(distinct case when l.sdate<=p.ann_date and l.edate>=p.ann_date
                               then l.permno else . end) as nlink_ann,
           min(case when l.sdate<=p.ann_date and l.edate>=p.ann_date
                    then l.permno else . end) as link_ann,
           count(distinct case when l.sdate<=p.stat2 and l.edate>=p.stat2
                               then l.permno else . end) as nlink2,
           min(case when l.sdate<=p.stat2 and l.edate>=p.stat2
                    then l.permno else . end) as link2,
           count(distinct case when l.sdate<=p.stat1 and l.edate>=p.stat1
                               then l.permno else . end) as nlink1,
           min(case when l.sdate<=p.stat1 and l.edate>=p.stat1
                    then l.permno else . end) as link1
    from work.pair_endpoints as p
    left join work.ibhist as l on p.ticker=l.ticker
    group by p.gvkey,p.fyear,p.permno,p.datadate,p.targetdate,
             p.formation1,p.fye_price,p.fye_shrout,p.fye_cfac,p.fye_pxdate,
             p.ticker,p.ann_date,p.nann_date,p.nann_missing,
             p.stat2,p.stat1,p.mean1,p.n1,p.cur1,p.flag1,p.us1,p.nrow1,p.endpoint1_ok,
             p.mean2,p.n2,p.cur2,p.flag2,p.us2,p.nrow2,p.endpoint2_ok,
             p.bracket_ok,p.strict_ok,p.same_day_fpi2,p.same_day_fpi1,
             p.event_month_ok,p.timely,p.endpoints_ok;
    create table work.linked_endpoints as
    select * from work.link_checks
    where nlink_ann=1 and nlink2=1 and nlink1=1
      and link_ann=permno and link2=permno and link1=permno;
    create table work.linked_counts as
    select gvkey,fyear,count(distinct ticker) as nlinked_tickers
    from work.linked_endpoints
    where strict_ok=1 and timely=1
    group by gvkey,fyear;
quit;

/* Dated daily CRSP share factors anchor each monthly I/B/E/S snapshot to the
   last trading date on or before STATPERS. The same-factor flag supplies a
   transparent no-share-change sensitivity for the adjusted summary series. */
proc sql;
    create table work.factor_dates as
    select p.gvkey, p.fyear, p.permno, p.ticker, p.targetdate, p.stat1, p.stat2,
           max(case when d.date<=p.stat1 and d.date>=p.stat1-7 then d.date else . end)
               as factor_date1 format=date9.,
           max(case when d.date<=p.stat2 and d.date>=p.stat2-7 then d.date else . end)
               as factor_date2 format=date9.
    from work.pair_endpoints as p
    left join crsp.dsf(keep=permno date cfacshr) as d
      on p.permno=d.permno and
         ((d.date<=p.stat1 and d.date>=p.stat1-7) or
          (d.date<=p.stat2 and d.date>=p.stat2-7))
    group by p.gvkey,p.fyear,p.permno,p.ticker,p.targetdate,p.stat1,p.stat2;
    create table work.factor_values as
    select a.*, d1.cfacshr as cfac1, d2.cfacshr as cfac2,
           a.stat1-a.factor_date1 as factor_gap1,
           a.stat2-a.factor_date2 as factor_gap2
    from work.factor_dates as a
    left join crsp.dsf(keep=permno date cfacshr) as d1
      on a.permno=d1.permno and a.factor_date1=d1.date
    left join crsp.dsf(keep=permno date cfacshr) as d2
      on a.permno=d2.permno and a.factor_date2=d2.date;
quit;
data work.factor_values;
    set work.factor_values;
    split_same=(cfac1>0 and cfac2>0 and cfac1=cfac2
        and factor_gap1<=7 and factor_gap2<=7);
run;

/* Select the unique linked pair on actual dates first. Same-day endpoint
   records remain the selected endpoints but are excluded because monthly
   STATPERS has no intraday ordering. The adjacent-month example is retained
   as a separate sample branch after the primary dated rule. */
proc sql;
    create table work.revision_candidate as
    select a.*, f.factor_date1, f.factor_date2, f.cfac1, f.cfac2,
           f.factor_gap1, f.factor_gap2, f.split_same
    from work.linked_endpoints as a
    inner join work.linked_counts as c
      on a.gvkey=c.gvkey and a.fyear=c.fyear and c.nlinked_tickers=1
    left join work.factor_values as f
      on a.gvkey=f.gvkey and a.fyear=f.fyear and a.permno=f.permno
     and a.ticker=f.ticker and a.targetdate=f.targetdate
     and a.stat1=f.stat1 and a.stat2=f.stat2
    where a.strict_ok=1 and a.timely=1
      and a.endpoints_ok=1 and f.cfac1>0 and f.cfac2>0
      and f.factor_gap1<=7 and f.factor_gap2<=7;
    create table work.revision_counts as
    select gvkey, fyear, count(*) as n_candidate,
           count(distinct ticker) as nticker
    from work.revision_candidate
    group by gvkey,fyear;
    create table work.revision_one as
    select a.*, c.n_candidate, c.nticker
    from work.revision_candidate as a
    inner join work.revision_counts as c
      on a.gvkey=c.gvkey and a.fyear=c.fyear and c.n_candidate=1 and c.nticker=1;
quit;
data work.revision;
    set work.revision_one;
    revision=mean1-mean2;
    if fye_price>0 then rev_scaled=revision/fye_price;
    if fye_cfac>0 and cfac1>0 then price_stat1_basis=fye_price*cfac1/fye_cfac;
    if fye_cfac>0 and cfac2>0 then price_stat2_basis=fye_price*cfac2/fye_cfac;
    if not missing(rev_scaled);
    drop n_candidate nticker;
    format datadate targetdate ann_date stat1 stat2 factor_date1 factor_date2 date9.;
run;
data work.revision_cal;
    set work.revision;
    if event_month_ok=1;
run;
/* Trailing volume and 60-month monthly CAPM beta, both keyed to fiscal close. */
proc sql;
    create table work.vol_sum as
    select s.gvkey, s.fyear, count(distinct m.date) as nmonth,
           count(distinct case when m.vol>=0 and m.cfacshr>0 then m.date else . end) as nadj,
           count(distinct case when m.vol>=0 then m.date else . end) as nraw,
           count(distinct case when m.vol>=0 and m.shrout>0 then m.date else . end) as nturn,
           sum(case when m.vol>=0 and m.cfacshr>0 then m.vol*m.cfacshr else . end) as vol_adj,
           sum(case when m.vol>=0 then m.vol else . end) as vol_raw,
           sum(case when m.vol>=0 and m.shrout>0 then m.vol/(10*m.shrout) else . end) as turn_month
    from work.sample_pre as s
    left join crsp.msf(keep=permno date vol shrout cfacshr) as m
      on s.permno=m.permno and intck('month',m.date,s.datadate) between 0 and 11
    group by s.gvkey, s.fyear;
    create table work.vols as
    select a.gvkey, a.fyear,
           case when a.nmonth=12 and a.nadj=12 and a.vol_adj is not null
                     and b.fye_shrout>0 and b.fye_cfac>0
                then a.vol_adj/(10*b.fye_shrout*b.fye_cfac) else . end as vol,
           case when a.nmonth=12 and a.nraw=12 and a.vol_raw is not null and b.fye_shrout>0
                then a.vol_raw/(10*b.fye_shrout) else . end as vol_raw_alt,
           case when a.nmonth=12 and a.nturn=12 then a.turn_month else . end as vol_monthsum
    from work.vol_sum as a
    inner join work.sample_pre as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear;
    create table work.beta_m_pairs as
    select s.gvkey, s.fyear, m.date, m.ret, i.vwretd
    from work.sample_pre as s
    inner join crsp.msf(keep=permno date ret) as m
      on s.permno=m.permno and m.date<=s.datadate and m.date>intnx('month',s.datadate,-60,'same')
    inner join crsp.msi(keep=date vwretd) as i on m.date=i.date
    where not missing(m.ret) and not missing(i.vwretd);
    create table work.beta_m_n as
    select gvkey, fyear, count(*) as nobs
    from work.beta_m_pairs group by gvkey, fyear having count(*)>=24;
quit;
proc sort data=work.beta_m_pairs; by gvkey fyear date; run;
proc sort data=work.beta_m_n; by gvkey fyear; run;
data work.beta_m_use;
    merge work.beta_m_pairs(in=a) work.beta_m_n(in=b);
    by gvkey fyear;
    if a and b;
run;
proc reg data=work.beta_m_use outest=work.beta_monthly noprint rsquare;
    by gvkey fyear;
    model ret=vwretd;
run;
data work.beta_monthly;
    set work.beta_monthly;
    if _type_='PARMS';
    beta_m=vwretd;
    keep gvkey fyear beta_m _rsq_ _edf_;
run;

/* Daily beta is a predeclared one-trading-year alternative, not the baseline. */
proc sql;
    create table work.beta_d_pairs as
    select s.gvkey, s.fyear, d.date, d.ret, i.vwretd
    from work.sample_pre as s
    inner join crsp.dsf(keep=permno date ret) as d
      on s.permno=d.permno and d.date<=s.datadate and d.date>s.datadate-366
    inner join crsp.dsi(keep=date vwretd) as i on d.date=i.date
    where not missing(d.ret) and not missing(i.vwretd);
    create table work.beta_d_n as
    select gvkey, fyear, count(*) as nobs
    from work.beta_d_pairs group by gvkey, fyear having count(*)>=120;
quit;
proc sort data=work.beta_d_pairs; by gvkey fyear date; run;
proc sort data=work.beta_d_n; by gvkey fyear; run;
data work.beta_d_use;
    merge work.beta_d_pairs(in=a) work.beta_d_n(in=b);
    by gvkey fyear;
    if a and b;
run;
proc reg data=work.beta_d_use outest=work.beta_daily noprint rsquare;
    by gvkey fyear;
    model ret=vwretd;
run;
data work.beta_daily;
    set work.beta_daily;
    if _type_='PARMS';
    beta_d=vwretd;
    keep gvkey fyear beta_d _rsq_ _edf_;
run;

/* Two independently ranked samples: primary exact-date brackets and the
   adjacent calendar-month illustration as a distinct sensitivity. */
proc sql;
    create table work.model_base_primary as
    select a.*, r.mean1, r.mean2, r.stat1, r.stat2, r.ann_date, r.formation1,
           r.factor_date1, r.factor_date2, r.factor_gap1, r.factor_gap2,
           r.cfac1, r.cfac2, r.price_stat1_basis, r.price_stat2_basis,
           r.targetdate, r.revision, r.rev_scaled, r.split_same,
           v.vol, v.vol_raw_alt, v.vol_monthsum,
           bm.beta_m, bd.beta_d
    from work.sample_pre as a
    inner join work.revision as r
      on a.gvkey=r.gvkey and a.fyear=r.fyear and a.permno=r.permno
    left join work.vols as v on a.gvkey=v.gvkey and a.fyear=v.fyear
    left join work.beta_monthly as bm on a.gvkey=bm.gvkey and a.fyear=bm.fyear
    left join work.beta_daily as bd on a.gvkey=bd.gvkey and a.fyear=bd.fyear;
    create table work.model_base_cal as
    select a.*, r.mean1, r.mean2, r.stat1, r.stat2, r.ann_date, r.formation1,
           r.factor_date1, r.factor_date2, r.factor_gap1, r.factor_gap2,
           r.cfac1, r.cfac2, r.price_stat1_basis, r.price_stat2_basis,
           r.targetdate, r.revision, r.rev_scaled, r.split_same,
           v.vol, v.vol_raw_alt, v.vol_monthsum,
           bm.beta_m, bd.beta_d
    from work.sample_pre as a
    inner join work.revision_cal as r
      on a.gvkey=r.gvkey and a.fyear=r.fyear and a.permno=r.permno
    left join work.vols as v on a.gvkey=v.gvkey and a.fyear=v.fyear
    left join work.beta_monthly as bm on a.gvkey=bm.gvkey and a.fyear=bm.fyear
    left join work.beta_daily as bd on a.gvkey=bd.gvkey and a.fyear=bd.fyear;
quit;
data work.model_base;
    set work.model_base_primary(in=primary) work.model_base_cal(in=calendar);
    if primary then signal_rule=0;
    else if calendar then signal_rule=1;
    label signal_rule='Forecast announcement bracket rule';
run;
data work.model_base;
    set work.model_base;
    if accrual<0 and rev_scaled>0 then c_signal=1;
    else if accrual>0 and rev_scaled<0 then c_signal=1;
    else c_signal=0;
    c_signal_rank=.;
run;
proc sort data=work.model_base; by signal_rule fyear; run;
proc rank data=work.model_base out=work.ranked groups=10;
    by signal_rule fyear;
    var accrual lnmv lnbm ep beta_m vol lnbm_alt ep_eps beta_d c_signal;
    ranks racc rlnmv rlnbm rep rbeta rvol rlnbm_alt rep_eps rbeta_d rc_rank;
run;
data work.ranked;
    set work.ranked;
    racc=racc/9; rlnmv=rlnmv/9; rlnbm=rlnbm/9; rep=rep/9;
    rbeta=rbeta/9; rvol=rvol/9; rlnbm_alt=rlnbm_alt/9;
    rep_eps=rep_eps/9; rbeta_d=rbeta_d/9; rc_rank=rc_rank/9;
    c_racc=c_signal*racc;
    c_rank_racc=rc_rank*racc;
run;

/* Three separate 12-month horizons. Size breakpoints use the NYSE/AMEX
   sample as the reference universe at each return-window start. */
data work.windows;
    set work.ranked;
    do horizon=1 to 3;
        startdate=intnx('month',datadate,4+12*(horizon-1),'b');
        enddate=intnx('month',startdate,11,'e');
        startidx=year(startdate)*12+month(startdate);
        output;
    end;
    format startdate enddate date9.;
run;
proc sql;
    create table work.window_form as
    select a.signal_rule, a.gvkey, a.fyear, a.permno, a.horizon, a.startdate, a.enddate, a.startidx,
           m.date as formdate format=date9., abs(m.prc) as formprice,
           m.shrout as formsh, m.cfacshr as formcf,
           n.shrcd, n.exchcd
    from work.windows as a
    left join crsp.msf(keep=permno date prc shrout cfacshr) as m
      on a.permno=m.permno and year(m.date)*12+month(m.date)=a.startidx-1
    left join work.names as n
      on a.permno=n.permno and n.namedt<=m.date and n.nameendt>=m.date;
quit;
proc sql;
    create table work.form_stats as
    select signal_rule, gvkey, fyear, permno, horizon, startdate, enddate, startidx,
           count(distinct formdate) as nformdate,
           count(distinct formprice) as nformprice,
           count(distinct formsh) as nformsh,
           count(distinct formcf) as nformcf,
           count(distinct shrcd) as nshr, count(distinct exchcd) as nexch
           ,sum(missing(formdate)) as nmiss_formdate,
           sum(missing(formprice)) as nmiss_formprice,
           sum(missing(formsh)) as nmiss_formsh,
           sum(missing(formcf)) as nmiss_formcf,
           sum(missing(shrcd)) as nmiss_shrcd,
           sum(missing(exchcd)) as nmiss_exchcd
    from work.window_form
    group by signal_rule, gvkey, fyear, permno, horizon, startdate, enddate, startidx;
    create table work.form_ok as
    select a.*
    from work.window_form as a
    inner join work.form_stats as s
      on a.signal_rule=s.signal_rule and a.gvkey=s.gvkey and a.fyear=s.fyear and a.permno=s.permno
     and a.horizon=s.horizon and a.startdate=s.startdate and a.enddate=s.enddate
     and a.startidx=s.startidx
    where s.nformdate=1 and s.nformprice=1 and s.nformsh=1 and s.nformcf=1
      and s.nmiss_formdate=0 and s.nmiss_formprice=0 and s.nmiss_formsh=0
      and s.nmiss_formcf=0 and s.nmiss_shrcd=0 and s.nmiss_exchcd=0;
quit;
proc sort data=work.form_ok out=work.form_unique nodupkey;
    by signal_rule gvkey fyear permno horizon startdate enddate startidx;
run;
data work.form_unique;
    set work.form_unique;
    if formprice>0 and formsh>0 and formcf>0;
    form_me=formprice*formsh/1000;
run;
proc sql;
    create table work.form_ref as
    select a.*
    from work.form_unique as a
    inner join work.form_stats as s
      on a.signal_rule=s.signal_rule and a.gvkey=s.gvkey and a.fyear=s.fyear and a.permno=s.permno
     and a.horizon=s.horizon and a.startdate=s.startdate and a.enddate=s.enddate
     and a.startidx=s.startidx
    where s.nshr=1 and s.nexch=1 and a.shrcd in (10,11) and a.exchcd in (1,2);
quit;
proc sort data=work.form_ref;
    by signal_rule fyear horizon startidx;
run;
proc univariate data=work.form_ref noprint;
    by signal_rule fyear horizon startidx;
    var form_me;
    output out=work.size_cut pctlpts=10 20 30 40 50 60 70 80 90 pctlpre=q;
run;
proc sql;
    create table work.form_rank as
    select a.*, c.q10,c.q20,c.q30,c.q40,c.q50,c.q60,c.q70,c.q80,c.q90
    from work.form_unique as a
    left join work.size_cut as c
      on a.signal_rule=c.signal_rule and a.fyear=c.fyear and a.horizon=c.horizon and a.startidx=c.startidx;
quit;
data work.form_rank;
    set work.form_rank;
    if missing(form_me) or cmiss(q10,q20,q30,q40,q50,q60,q70,q80,q90)>0 then sizeport=.;
    else if form_me<=q10 then sizeport=0;
    else if form_me<=q20 then sizeport=1;
    else if form_me<=q30 then sizeport=2;
    else if form_me<=q40 then sizeport=3;
    else if form_me<=q50 then sizeport=4;
    else if form_me<=q60 then sizeport=5;
    else if form_me<=q70 then sizeport=6;
    else if form_me<=q80 then sizeport=7;
    else if form_me<=q90 then sizeport=8;
    else sizeport=9;
run;
proc sql;
    create table work.size_group_n as
    select signal_rule,fyear,horizon,startidx,count(*) as reference_names
    from work.form_ref group by signal_rule,fyear,horizon,startidx;
    create table work.size_group_keys as
    select distinct signal_rule,fyear,horizon,startidx from work.form_unique;
    create table work.size_group_diag as
    select k.signal_rule,k.fyear,k.horizon,k.startidx,coalesce(n.reference_names,0) as reference_names
    from work.size_group_keys as k
    left join work.size_group_n as n
      on k.signal_rule=n.signal_rule and k.fyear=n.fyear and k.horizon=n.horizon and k.startidx=n.startidx;
quit;

proc sql;
    create table work.ret_rows as
    select a.signal_rule,a.gvkey,a.fyear,a.permno,a.horizon,a.startdate,a.enddate,a.startidx,a.sizeport,
           m.date,m.ret
    from work.form_rank as a
    left join crsp.msf(keep=permno date ret) as m
      on a.permno=m.permno and year(m.date)*12+month(m.date)>=a.startidx
     and year(m.date)*12+month(m.date)<=a.startidx+11;
quit;
proc sort data=work.ret_rows; by gvkey fyear signal_rule horizon date; run;
data work.ret_window;
    set work.ret_rows;
    by gvkey fyear signal_rule horizon;
    retain nmonth nret gross lastret;
    if first.horizon then do;
        nmonth=0; nret=0; gross=1; lastret=.;
    end;
    if not missing(date) then do;
        nmonth=nmonth+1;
        lastret=date;
        if not missing(ret) then do;
            nret=nret+1;
            if ret<=-1 then gross=0;
            else gross=gross*(1+ret);
        end;
    end;
    if last.horizon then do;
        firm_bh=.; firm_bh98=.;
        if nmonth=12 and nret=12 then do;
            if lastret<='31dec2002'd then firm_bh=gross-1;
            if lastret<='31dec2003'd then firm_bh98=gross-1;
        end;
        output;
    end;
    keep signal_rule gvkey fyear permno horizon startdate enddate startidx sizeport nmonth nret lastret firm_bh firm_bh98;
    format startdate enddate lastret date9.;
run;
proc sort data=work.ret_window; by signal_rule fyear horizon startidx sizeport; run;
proc means data=work.ret_window noprint;
    by signal_rule fyear horizon startidx sizeport;
    where not missing(sizeport);
    var firm_bh firm_bh98;
    output out=work.port_return mean=port_bh port_bh98 n=n_bh n_bh98;
run;
proc sql;
    create table work.ret_adj as
    select a.*, b.port_bh, b.port_bh98,
           case when not missing(a.sizeport) and b.n_bh>=1 and not missing(b.port_bh)
                then a.firm_bh-b.port_bh else . end as ret_adj,
           case when not missing(a.sizeport) and b.n_bh98>=1 and not missing(b.port_bh98)
                then a.firm_bh98-b.port_bh98 else . end as ret_adj98
    from work.ret_window as a
    left join work.port_return as b
      on a.signal_rule=b.signal_rule and a.fyear=b.fyear and a.horizon=b.horizon and a.startidx=b.startidx and a.sizeport=b.sizeport;
quit;

proc sql;
    create table work.delist_window as
    select distinct w.gvkey,w.fyear,w.horizon,d.dlstdt,d.dlret
    from work.windows as w
    inner join crsp.msedelist(keep=permno dlstdt dlstcd dlret) as d
      on w.permno=d.permno and d.dlstdt>=w.startdate and d.dlstdt<=w.enddate;
    create table work.delist_count as
    select gvkey,fyear,horizon,count(*) as ndelist
    from work.delist_window group by gvkey,fyear,horizon;
    create table work.ret_wide as
    select signal_rule,gvkey,fyear,
        max(case when horizon=1 then ret_adj end) as ret1,
        max(case when horizon=2 then ret_adj end) as ret2,
        max(case when horizon=3 then ret_adj end) as ret3,
        max(case when horizon=1 then ret_adj98 end) as ret1_98,
        max(case when horizon=2 then ret_adj98 end) as ret2_98,
        max(case when horizon=3 then ret_adj98 end) as ret3_98,
        max(case when horizon=1 then nmonth end) as nmonth1,
        max(case when horizon=2 then nmonth end) as nmonth2,
        max(case when horizon=3 then nmonth end) as nmonth3
    from work.ret_adj group by signal_rule,gvkey,fyear;
    create table work.dl_wide as
    select gvkey,fyear,
        max(case when horizon=1 then ndelist else 0 end) as ndelist1,
        max(case when horizon=2 then ndelist else 0 end) as ndelist2,
        max(case when horizon=3 then ndelist else 0 end) as ndelist3
    from work.delist_count group by gvkey,fyear;
quit;
proc sql;
    create table work.final0 as
    select a.*, r.ret1,r.ret2,r.ret3,r.ret1_98,r.ret2_98,r.ret3_98,
           r.nmonth1,r.nmonth2,r.nmonth3,
           d.ndelist1,d.ndelist2,d.ndelist3
    from work.ranked as a
    left join work.ret_wide as r on a.signal_rule=r.signal_rule and a.gvkey=r.gvkey and a.fyear=r.fyear
    left join work.dl_wide as d on a.gvkey=d.gvkey and a.fyear=d.fyear;
quit;
data work.final0;
    set work.final0;
    if missing(ndelist1) then ndelist1=0;
    if missing(ndelist2) then ndelist2=0;
    if missing(ndelist3) then ndelist3=0;
    use1=(cmiss(ret1,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol)=0);
    use2=(cmiss(ret2,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol)=0);
    use3=(cmiss(ret3,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol)=0);
    use1_98=(cmiss(ret1_98,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol)=0);
    use2_98=(cmiss(ret2_98,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol)=0);
    use3_98=(cmiss(ret3_98,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol)=0);
    var1=(cmiss(ret1_98,ret1,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol,rbeta_d,rlnbm_alt,rep_eps,rc_rank)=0);
    var2=(cmiss(ret2_98,ret2,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol,rbeta_d,rlnbm_alt,rep_eps,rc_rank)=0);
    var3=(cmiss(ret3_98,ret3,c_signal,racc,c_racc,rlnmv,rlnbm,rep,rbeta,rvol,rbeta_d,rlnbm_alt,rep_eps,rc_rank)=0);
    c_same_split=(split_same=1);
    format datadate targetdate stat1 stat2 fye_pxdate date9.;
run;
proc sort data=work.final0; by signal_rule fyear; run;
proc sql;
    create table work.fit_counts as
    select signal_rule,fyear,
           sum(use1) as nuse1,sum(use2) as nuse2,sum(use3) as nuse3,
           sum(use1_98) as nuse1_98,sum(use2_98) as nuse2_98,sum(use3_98) as nuse3_98
    from work.final0 group by signal_rule,fyear;
quit;
proc sort data=work.fit_counts; by signal_rule fyear; run;
data work.final0;
    merge work.final0 work.fit_counts;
    by signal_rule fyear;
    fit1=(use1=1 and nuse1>9);
    fit2=(use2=1 and nuse2>9);
    fit3=(use3=1 and nuse3>9);
    fit1_98=(use1_98=1 and nuse1_98>9);
    fit2_98=(use2_98=1 and nuse2_98>9);
    fit3_98=(use3_98=1 and nuse3_98>9);
run;
data work.analysis;
    set work.final0;
    label
        ret1='Size-adjusted annual return t+1'
        ret2='Size-adjusted annual return t+2'
        ret3='Size-adjusted annual return t+3'
        ret1_98='Return t+1 (2003 endpoint sensitivity)'
        ret2_98='Return t+2 (2003 endpoint sensitivity)'
        ret3_98='Return t+3 (2003 endpoint sensitivity)'
        c_signal='Consistent-signal indicator'
        racc='Accrual portfolio rank (0 to 1)'
        c_racc='C times accrual rank'
        rlnmv='lnMV annual decile rank (0 to 1)'
        rlnbm='lnBM CEQ annual decile rank (0 to 1)'
        rep='EP IB over market equity annual decile rank'
        rbeta='Monthly CAPM beta annual decile rank'
        rvol='Annual turnover annual decile rank'
        rbeta_d='Daily CAPM beta annual decile rank'
        rlnbm_alt='Alternative book equity annual decile rank'
        rep_eps='EPSPX over PRCC_F annual decile rank'
        rc_rank='Ranked C sensitivity';
run;
data data.reg;
    set work.analysis;
    keep signal_rule gvkey fyear permno datadate targetdate ann_date formation1 stat1 stat2
         factor_date1 factor_date2 factor_gap1 factor_gap2 cfac1 cfac2
         price_stat1_basis price_stat2_basis
         accrual rev_scaled revision mean1 mean2 split_same
         c_signal c_signal_rank rc_rank racc c_racc c_rank_racc
         lnmv lnbm ep beta_m beta_d vol vol_raw_alt vol_monthsum
         rlnmv rlnbm rep rbeta rvol rlnbm_alt rep_eps rbeta_d
         ret1 ret2 ret3 ret1_98 ret2_98 ret3_98
         nmonth1 nmonth2 nmonth3 ndelist1 ndelist2 ndelist3
         use1 use2 use3 use1_98 use2_98 use3_98
         fit1 fit2 fit3 fit1_98 fit2_98 fit3_98
         var1 var2 var3 c_same_split
         fye_price fye_shrout fye_cfac fye_me price_gap industry shrcd exchcd;
run;

/* Aggregate logs/listing diagnostics only: no issuer-level rows are printed. */
proc sql;
    select 'Funda date duplicate keys' as stage, count(*) as n from work.funda_date_dups;
    select 'Funda GVKEY-year multiple dates' as stage, count(*) as n from work.funda_fy_dups;
    select 'Accounting rows with prior year and USD' as stage, count(*) as n from work.accounting;
    select 'Ambiguous dated CCM keys' as stage, count(*) as n from work.ccm_key where nperm>1;
    select 'Fiscal-close keys after unique CCM' as stage, count(*) as n from work.ccm_base;
    select 'Fiscal-close keys after dated descriptors' as stage, count(*) as n from work.named_base;
    select count(*) as named_keys,
           sum(missing(fye_pxdate)) as missing_quote_date,
           sum(missing(fye_price)) as missing_fiscal_close_price,
           sum(missing(fye_shrout)) as missing_fiscal_close_shares,
           sum(missing(fye_cfac)) as missing_fiscal_close_factor,
           sum(not missing(fye_prc) and fye_prc<0) as negative_bid_ask_quotes,
           sum(not missing(price_gap) and price_gap>0) as prior_trading_day_quotes,
           max(price_gap) as maximum_quote_age_days
    from work.fye_quote;
    select 'Fiscal-close keys after price/size/industry' as stage, count(*) as n from work.sample_pre;
    select 'Linked year-t annual target keys with no actual date' as stage,
           count(*) as n from work.ann_support where missing(nann_date) or nann_date=0;
    select 'Linked year-t annual target keys with conflicting actual dates' as stage,
           count(*) as n from work.ann_support where nann_date>1;
    select 'Unique year-t actual dates before the fiscal close' as stage,
           count(*) as n from work.ann_support where nann_date=1 and ann_min<datadate;
    select 'Linked year-t annual targets with one dated and some missing FPI1 rows' as stage,
           count(*) as n from work.ann_support where nann_date=1 and nann_missing>0;
    select count(*) as linked_event_candidates,
           sum(missing(stat2)) as no_pre_event_fpi2,
           sum(missing(stat1)) as no_post_event_fpi1,
           sum(bracket_ok=1) as correctly_bracketed,
           sum(same_day_fpi2=1) as last_fpi2_same_day_as_event,
           sum(same_day_fpi1=1) as first_fpi1_same_day_as_event,
           sum(strict_ok=1) as strict_date_brackets,
           sum(strict_ok=1 and year(stat1)=year(ann_date) and month(stat1)=month(ann_date)) as first_post_same_month,
           sum(strict_ok=1 and intck('month',ann_date,stat1)=1) as first_post_next_month,
           sum(event_month_ok=1) as event_month_and_previous_month,
           sum(timely=1) as first_fpi1_before_t4,
           sum(endpoints_ok=1) as valid_unfiltered_endpoints
    from work.pair_endpoints;
    select fyear,count(*) as fiscal_close_rows
    from work.sample_pre where fyear in (1981,1982) group by fyear order by fyear;
    select fyear,count(*) as dated_announcement_tickers
    from work.ann_candidate where fyear in (1981,1982) group by fyear order by fyear;
    select fyear,count(*) as strict_timely_event_pairs
    from work.pair_endpoints where fyear in (1981,1982) and strict_ok=1 and timely=1
    group by fyear order by fyear;
    select fyear,count(*) as uniquely_linked_strict_pairs
    from work.linked_endpoints where fyear in (1981,1982) and strict_ok=1 and timely=1
    group by fyear order by fyear;
    select fyear,count(*) as valid_primary_revs
    from work.revision_candidate where fyear in (1981,1982) group by fyear order by fyear;
    select fyear,count(*) as unique_valid_primary_revisions
    from work.revision where fyear in (1981,1982) group by fyear order by fyear;
    select count(*) as dated_link_candidates,
           sum(nlink_ann=0) as no_announcement_link,
           sum(nlink_ann>1) as ambiguous_announcement_link,
           sum(nlink2=0) as no_fpi2_link,
           sum(nlink2>1) as ambiguous_fpi2_link,
           sum(nlink1=0) as no_fpi1_link,
           sum(nlink1>1) as ambiguous_fpi1_link
    from work.link_checks;
    select 'Same-target strict-date/timely/valid revision candidates' as stage,
           count(*) as n from work.revision_candidate;
    select 'Rows in primary dated-bracket sample' as stage, count(*) as n from work.revision;
    select 'Rows in adjacent calendar-month sensitivity' as stage, count(*) as n from work.revision_cal;
    select count(*) as rows, count(distinct catx('|',gvkey,fyear)) as distinct_keys,
           sum(split_same=1)
             as unchanged_endpoint_share_factor,
           sum(split_same=0) as changed_endpoint_share_factor,
           sum(rev_scaled=0) as exact_zero_revision,
           sum(missing(price_stat1_basis) or missing(price_stat2_basis)) as missing_carried_price,
           median(price_stat1_basis/fye_price) as median_stat1_price_factor,
           median(price_stat2_basis/fye_price) as median_stat2_price_factor
    from work.revision;
    select signal_rule,fyear, count(*) as firms, sum(use1) as h1, sum(use2) as h2, sum(use3) as h3,
           sum(fit1) as h1_fitsample, sum(fit2) as h2_fitsample, sum(fit3) as h3_fitsample,
           sum(var1) as h1_variants, sum(var2) as h2_variants, sum(var3) as h3_variants
    from work.final0 group by signal_rule,fyear order by signal_rule,fyear;
    select a.signal_rule,a.fyear, a.horizon, a.startidx, count(*) as windows, sum(a.nmonth=12) as twelve_rows,
           sum(not missing(a.firm_bh)) as end_by_2002,
           sum(not missing(a.firm_bh98)) as end_by_2003,
           sum(d.ndelist) as dated_delistings
    from work.ret_window as a
    left join work.delist_count as d
      on a.gvkey=d.gvkey and a.fyear=d.fyear and a.horizon=d.horizon
    group by a.signal_rule,a.fyear,a.horizon,a.startidx order by a.signal_rule,a.fyear,a.horizon,a.startidx;
    select count(*) as unique_gvkey_fyear_rows,
           count(distinct catx('|',signal_rule,gvkey,fyear)) as distinct_rule_gvkey_fyear
    from work.analysis;
    select signal_rule,count(*) as formation_groups,
           sum(reference_names=0) as empty_reference_groups,
           min(reference_names) as min_reference_names,
           max(reference_names) as max_reference_names
    from work.size_group_diag group by signal_rule order by signal_rule;
    select signal_rule,horizon,count(*) as formation_groups,
           sum(reference_names=0) as empty_reference_groups,
           min(reference_names) as min_reference_names,
           max(reference_names) as max_reference_names
    from work.size_group_diag group by signal_rule,horizon order by signal_rule,horizon;
    select count(*) as missing_size_portfolio_rows
    from work.form_rank where missing(sizeport);
    select count(*) as assigned_missing_cutpoints
    from work.form_rank
    where cmiss(q10,q20,q30,q40,q50,q60,q70,q80,q90)>0 and not missing(sizeport);
    select signal_rule,horizon, count(*) as portfolio_cells,
           sum(n_bh=1) as single_member_2002_benchmarks,
           sum(n_bh=0) as no_2002_benchmark_returns,
           min(n_bh) as smallest_2002_return_count,
           max(n_bh) as largest_2002_return_count,
           sum(n_bh98=1) as single_member_2003_benchmarks,
           sum(n_bh98=0) as no_2003_benchmark_returns
    from work.port_return group by signal_rule,horizon order by signal_rule,horizon;
    select signal_rule,count(*) as horizon_rows,
           sum(missing(port_bh) and not missing(sizeport)) as missing_benchmark_join,
           sum(missing(ret_adj) and not missing(firm_bh)) as return_rows_lost_to_benchmark
    from work.ret_adj group by signal_rule order by signal_rule;
quit;
data work.statpers_all;
    set work.pair_endpoints(keep=stat1 stat2);
    length endpoint $4;
    if not missing(stat1) then do;
        endpoint='FPI1'; statpers=stat1; output;
    end;
    if not missing(stat2) then do;
        endpoint='FPI2'; statpers=stat2; output;
    end;
    keep endpoint statpers;
run;
proc sql;
    create table work.statpers_day as
    select endpoint, day(statpers) as day_of_month,
           count(distinct statpers) as snapshot_dates, count(*) as selected_pairs
    from work.statpers_all group by endpoint, calculated day_of_month;
quit;
proc print data=work.statpers_day noobs; run;
proc sort data=work.analysis; by signal_rule; run;
proc means data=work.analysis n mean stddev p25 p50 p75;
    by signal_rule;
    var accrual rev_scaled c_signal racc lnmv lnbm ep beta_m beta_d vol vol_raw_alt vol_monthsum
        ret1 ret2 ret3 ret1_98 ret2_98 ret3_98;
run;
