options nodate nonumber nocenter errorabend;
%let root=%sysget(ACCTREPL_SAS_ROOT);

libname comp "&root./comp/d_na" access=readonly;
libname ibes "&root./ibes" access=readonly;
libname apps "&root./wrdsapps/linking/iclink" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname fx "&root./comp/d_global/currency" access=readonly;
libname out "data";

/* Quarterly Compustat statements; preserve fiscal history for q-1 and q-4. */
data work.q0;
    set comp.fundq(keep=gvkey datadate fyearq fqtr cshprq cshoq seqq cheq
                   dlcq dlttq saleq niq prccq curcdq curncdq indfmt consol
                   popsrc datafmt);
    where indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
      and '01jan1992'd<=datadate and datadate<'01jan2000'd
      and fqtr in (1,2,3,4);
    length ccyq $3;
    ccyq=upcase(strip(curcdq));
run;

proc sql;
    create table work.qdup as
    select gvkey, fyearq, fqtr, datadate, count(*) as n
    from work.q0
    group by gvkey, fyearq, fqtr, datadate
    having count(*)>1;
    select count(*) as duplicate_quarter_keys from work.qdup;
    create table work.qkeydup as
    select gvkey, fyearq, fqtr, count(*) as n,
           count(distinct datadate) as n_dates,
           count(distinct seqq) as n_seqq,
           count(distinct saleq) as n_saleq,
           count(distinct niq) as n_niq,
           count(distinct curcdq) as n_curcdq
    from work.q0
    group by gvkey, fyearq, fqtr
    having count(*)>1;
    select count(*) as duplicate_gvkey_fyearq_fqtr from work.qkeydup;
    select fyearq, count(*) as duplicate_key_groups,
           sum(n) as duplicate_source_rows,
           sum(n_dates>1) as different_period_dates,
           sum(n_seqq>1) as different_equity,
           sum(n_saleq>1) as different_sales,
           sum(n_niq>1) as different_income,
           sum(n_curcdq>1) as different_currency
    from work.qkeydup group by fyearq order by fyearq;
    create table work.q0_unique as
    select q.*
    from work.q0 as q
    left join work.qkeydup as d
      on q.gvkey=d.gvkey and q.fyearq=d.fyearq and q.fqtr=d.fqtr
    where missing(d.gvkey);
    select fyearq, count(*) as unique_quarter_rows
    from work.q0_unique group by fyearq order by fyearq;
    create table work.qdatadup as
    select gvkey, datadate, count(*) as n,
           count(distinct fyearq) as n_fyearq,
           count(distinct fqtr) as n_fqtr
    from work.q0_unique
    group by gvkey, datadate
    having count(*)>1;
    select count(*) as duplicate_gvkey_datadate_keys,
           sum(n_fyearq>1 or n_fqtr>1) as conflicting_fiscal_periods
    from work.qdatadup;
    create table work.q0_clean as
    select q.*
    from work.q0_unique as q
    left join work.qdatadup as d
      on q.gvkey=d.gvkey and q.datadate=d.datadate
    where missing(d.gvkey);
    select fyearq, count(*) as clean_quarter_rows
    from work.q0_clean group by fyearq order by fyearq;
    select c.fyearq, count(*) as unique_current_quarters,
           sum(not missing(b1.gvkey)) as ambiguous_q1_lags,
           sum(not missing(b4.gvkey)) as ambiguous_q4_lags
    from work.q0_clean as c
    left join work.qkeydup as b1
      on c.gvkey=b1.gvkey and
         ((c.fqtr>1 and b1.fyearq=c.fyearq and b1.fqtr=c.fqtr-1) or
          (c.fqtr=1 and b1.fyearq=c.fyearq-1 and b1.fqtr=4))
    left join work.qkeydup as b4
      on c.gvkey=b4.gvkey and b4.fyearq=c.fyearq-1 and b4.fqtr=c.fqtr
    where 1993<=c.fyearq and c.fyearq<=1999
    group by c.fyearq order by c.fyearq;
    select fyearq, count(*) as source_rows,
           count(distinct gvkey) as firms,
           sum(not missing(cshprq)) as cshprq_present,
           sum(not missing(prccq) and not missing(cshoq)) as price_size_present,
           sum(upcase(strip(curcdq))='USD') as usd_currency,
           sum(not missing(curcdq) and upcase(strip(curcdq)) ne 'USD') as nonusd_currency,
           sum(missing(curcdq)) as missing_currency
    from work.q0
    group by fyearq
    order by fyearq;
quit;

/* Annual firm auditor code. AU is the firm code; AUOP is not used. */
data work.au0;
    set comp.funda(keep=gvkey fyear datadate au sich indfmt consol popsrc datafmt);
    where indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
      and 1991<=fyear and fyear<=2000;
    au_num=input(strip(au),?? best12.);
run;

proc sql;
    create table work.au1 as
    select gvkey, fyear, min(datadate) as audit_date format=yymmdd10.,
           max(datadate) as audit_date_max format=yymmdd10.,
           count(*) as au_rows,
           count(distinct datadate) as au_dates,
           count(distinct au_num) as au_codes,
           max(au_num) as au_num,
           max(sich) as sich
    from work.au0
    group by gvkey, fyear;

    select fyear, count(*) as annual_firm_years,
           sum(au_codes=1 and au_dates=1) as one_code_one_date,
           sum(au_codes=0) as no_auditor_code,
           sum(au_codes>1 or au_dates>1) as ambiguous_auditor_rows,
           sum(au_num=0) as au_zero,
           sum(au_num=9) as au_other,
           sum(au_num in (1,2,3,4,5,6,7,8)) as named_major_code
    from work.au1
    group by fyear
    order by fyear;
quit;

/* Keep the earliest dated actual for each ticker-quarter to avoid later revisions. */
data work.act0;
    set ibes.act_epsus(keep=ticker cusip pends measure pdicity anndats anntims
                       actdats value curr_act usfirm);
    where measure='EPS' and pdicity='QTR' and usfirm=1
      and '01jan1992'd<=pends and pends<'01jan2000'd
      and not missing(value) and not missing(anndats);
    length actccy $3;
    actccy=upcase(strip(curr_act));
run;

proc sql;
    create table work.actdate as
    select ticker, pends, min(anndats) as ann_date format=yymmdd10.
    from work.act0
    group by ticker, pends;

    create table work.acttime as
    select d.ticker, d.pends, d.ann_date,
           min(a.anntims) as ann_time format=time8.
    from work.actdate as d
    inner join work.act0 as a
      on d.ticker=a.ticker and d.pends=a.pends and d.ann_date=a.anndats
    group by d.ticker, d.pends, d.ann_date;

    create table work.act1 as
    select t.ticker, t.pends, t.ann_date, t.ann_time,
           count(*) as first_rows,
           count(distinct a.value) as first_values,
           count(distinct a.actccy) as first_currencies,
           max(a.value) as actual_eps,
           max(a.actccy) as actccy,
           max(a.actdats) as actdats format=yymmdd10.
    from work.acttime as t
    inner join work.act0 as a
      on t.ticker=a.ticker and t.pends=a.pends and t.ann_date=a.anndats
     and ((missing(t.ann_time) and missing(a.anntims)) or a.anntims=t.ann_time)
    group by t.ticker, t.pends, t.ann_date, t.ann_time;

    select year(pends) as year, count(*) as ticker_periods,
           sum(first_values>1 or first_currencies>1) as ambiguous_first_actuals,
           sum(not missing(actual_eps)) as actual_values,
           sum(not missing(ann_date)) as announcement_dates,
           sum(actccy='USD') as usd_actuals,
           sum(missing(actccy)) as actual_currency_missing
    from work.act1
    group by calculated year
    order by calculated year;
quit;

/* Primary quarterly consensus candidates and the latest strictly pre-announcement row. */
data work.sum0;
    set ibes.statsum_epsus(keep=ticker statpers fpedats fpi fiscalp measure estflag
                           curcode numest meanest stdev usfirm);
    where measure='EPS' and fiscalp='QTR' and fpi='6' and estflag='P' and usfirm=1
      and '01jan1992'd<=fpedats and fpedats<'01jan2000'd
      and not missing(statpers);
    length foreccy $3;
    foreccy=upcase(strip(curcode));
run;

proc sql;
    create table work.sumlast as
    select a.ticker, a.pends,
           max(s.statpers) as statpers format=yymmdd10.
    from work.act1 as a
    left join work.sum0 as s
      on a.ticker=s.ticker and a.pends=s.fpedats and s.statpers<a.ann_date
    group by a.ticker, a.pends;

    create table work.sum1 as
    select d.ticker, d.pends, d.statpers,
           count(*) as sum_rows,
           count(distinct s.meanest) as n_mean,
           count(distinct s.numest) as n_num,
           count(distinct s.stdev) as n_sd,
           count(distinct s.foreccy) as n_ccy,
           max(s.meanest) as meanest,
           max(s.numest) as numest,
           max(s.stdev) as stdev,
           max(s.foreccy) as foreccy
    from work.sumlast as d
    left join work.sum0 as s
      on d.ticker=s.ticker and d.pends=s.fpedats and d.statpers=s.statpers
    group by d.ticker, d.pends, d.statpers;

    select year(pends) as year, count(*) as selected_periods,
           sum(not missing(statpers)) as strict_preannouncement,
           sum(n_mean>1 or n_num>1 or n_sd>1 or n_ccy>1) as ambiguous_summary,
           sum(not missing(meanest) and numest>0) as complete_mean_count,
           sum(foreccy='USD') as usd_forecasts,
           sum(missing(foreccy)) as forecast_currency_missing
    from work.sum1
    group by calculated year
    order by calculated year;
quit;

/* The approved local daily cross-rates use GBP as the primary currency. */
data work.fx0;
    set fx.g_exrt_dly(keep=datadate fromcurd tocurd exratd exrattpd);
    where '01jan1992'd<=datadate and datadate<'01jan2000'd
      and upcase(strip(fromcurd))='GBP' and not missing(exratd) and exratd>0;
    length toccy $3 fxtype $2;
    toccy=upcase(strip(tocurd));
    fxtype=upcase(strip(exrattpd));
run;

proc sql;
    create table work.fx1 as
    select datadate, toccy,
           count(*) as quote_rows,
           count(distinct exratd) as distinct_rates,
           count(distinct fxtype) as rate_types,
           max(exratd) as fxrate,
           max(fxtype) as fxtype
    from work.fx0
    group by datadate, toccy;

    select toccy, count(*) as date_currency_pairs,
           sum(quote_rows>1) as repeated_quote_rows,
           sum(distinct_rates>1) as conflicting_rate_pairs,
           sum(rate_types>1) as multiple_rate_types
    from work.fx1
    group by toccy
    order by toccy;
quit;

/* Resolve score-1 I/B/E/S to CRSP links and date-valid CCM links. */
proc sql;
    create table work.ibcrsp0 as
    select distinct a.ticker, a.pends, l.permno, l.sdate, l.edate, l.score
    from work.act1 as a
    inner join apps.ibcrsphist as l
      on a.ticker=l.ticker and l.score=1
     and l.sdate<=a.pends and (missing(l.edate) or l.edate>=a.pends);

    create table work.ccmcand as
    select distinct i.ticker, i.pends, c.gvkey, c.lpermno as permno,
           c.linkprim, c.linktype
    from work.ibcrsp0 as i
    inner join ccm.ccmxpf_linktable as c
      on i.permno=c.lpermno
     and c.linkdt<=i.pends and (missing(c.linkenddt) or c.linkenddt>=i.pends)
    where c.linkprim in ('P','C') and c.linktype in ('LC','LU');

    create table work.linkmap as
    select ticker, pends,
           min(gvkey) as gvkey,
           case
             when count(distinct case when linkprim='P' then permno else . end)=1
               then max(case when linkprim='P' then permno else . end)
             when count(distinct gvkey)=1 and count(distinct permno)=1
               then max(permno)
             else .
           end as permno,
           count(distinct gvkey) as n_gvkey,
           count(distinct permno) as n_permno,
           count(distinct case when linkprim='P' then permno else . end) as n_primary
    from work.ccmcand
    group by ticker, pends;

    select year(pends) as year, count(*) as ticker_periods,
           sum(n_gvkey=1) as one_gvkey,
           sum(not missing(permno)) as selected_permno,
           sum(n_gvkey>1) as multiple_gvkey,
           sum(n_primary>1) as multiple_primary_permno
    from work.linkmap
    group by calculated year
    order by calculated year;
quit;

/* Join I/B/E/S periods to one Compustat firm-quarter; competing tickers are not guessed. */
proc sql;
    create table work.ibesgv0 as
    select a.ticker, a.pends, m.gvkey, m.permno,
           a.ann_date, a.ann_time, a.actual_eps, a.actccy,
           s.statpers, s.meanest, s.numest, s.stdev, s.foreccy,
           (a.first_values>1 or a.first_currencies>1) as act_ambig,
           (s.n_mean>1 or s.n_num>1 or s.n_sd>1 or s.n_ccy>1) as sum_ambig,
           (m.n_gvkey=1 and not missing(m.permno)) as link_ok
    from work.act1 as a
    left join work.linkmap as m on a.ticker=m.ticker and a.pends=m.pends
    left join work.sum1 as s on a.ticker=s.ticker and a.pends=s.pends;

    create table work.ibesgv as
    select gvkey, pends,
           count(distinct ticker) as n_ticker,
           max(ticker) as ticker,
           max(permno) as permno,
           max(ann_date) as ann_date format=yymmdd10.,
           max(ann_time) as ann_time format=time8.,
           max(actual_eps) as actual_eps,
           max(actccy) as actccy,
           max(statpers) as statpers format=yymmdd10.,
           max(meanest) as meanest,
           max(numest) as numest,
           max(stdev) as stdev,
           max(foreccy) as foreccy,
           max(act_ambig) as act_ambig,
           max(sum_ambig) as sum_ambig,
           max(link_ok) as link_ok
    from work.ibesgv0
    where not missing(gvkey)
    group by gvkey, pends;

    create table work.sic0 as
    select p.permno, p.pends,
           count(distinct n.siccd) as n_sic,
           max(n.siccd) as siccd
    from work.ibesgv as p
    left join crsp.dsenames as n
      on p.permno=n.permno and n.namedt<=p.pends
     and (missing(n.nameendt) or n.nameendt>=p.pends)
    group by p.permno, p.pends;

    create table work.period0 as
    select q.gvkey, q.datadate, q.fyearq, q.fqtr,
           q.cshprq, q.cshoq, q.seqq, q.cheq, q.dlcq, q.dlttq,
           q.saleq, q.niq, q.prccq, q.curcdq, q.curncdq, q.ccyq,
           i.ticker, i.permno, i.n_ticker, i.ann_date, i.ann_time,
           i.actual_eps, i.actccy, i.statpers, i.meanest, i.numest,
           i.stdev, i.foreccy, i.act_ambig, i.sum_ambig, i.link_ok,
           s.n_sic, s.siccd,
           a.audit_date, a.audit_date_max, a.au_num, a.au_codes, a.au_dates,
           a.sich
    from work.q0_clean as q
    left join work.ibesgv as i on q.gvkey=i.gvkey and q.datadate=i.pends
    left join work.sic0 as s on i.permno=s.permno and q.datadate=s.pends
    left join work.au1 as a on q.gvkey=a.gvkey and q.fyearq=a.fyear;
quit;

/* Same-day rates: duplicates with differing rate values are left unavailable. */
proc sql;
    create table work.periodfx as
    select p.*, u.fxrate as gbpusd, u.distinct_rates as usd_nrate,
           u.rate_types as usd_ntype, u.fxtype as usd_type,
           x.fxrate as gbpccy, x.distinct_rates as ccy_nrate,
           x.rate_types as ccy_ntype, x.fxtype as ccy_type
    from work.period0 as p
    left join work.fx1 as u
      on p.datadate=u.datadate and u.toccy='USD'
    left join work.fx1 as x
      on p.datadate=x.datadate and x.toccy=p.ccyq;
quit;

data work.period1;
    set work.periodfx;
    length big5 big5_strict big5_au0zero big5_au9miss sic_ok sic_excl 8;
    length mve_local mve_usd mktcap pb eps_fx eps_actual_usd eps_mean_usd 8;
    length surprise_raw surprise 8;
    length ccy_match fx_ok price_fx_ok 8;
    ccy_match=(not missing(actccy) and not missing(foreccy) and actccy=foreccy);
    if ccy_match and actccy='USD' then do;
        eps_fx=1;
        fx_ok=1;
    end;
    else if ccy_match and actccy='GBP' and not missing(gbpusd)
            and usd_nrate=1 then do;
        eps_fx=gbpusd;
        fx_ok=1;
    end;
    else if ccy_match and not missing(actccy) and actccy not in ('USD','GBP')
            and not missing(gbpusd) and not missing(gbpccy)
            and usd_nrate=1 and ccy_nrate=1 and gbpccy>0 then do;
        eps_fx=gbpusd/gbpccy;
        fx_ok=1;
    end;
    else do;
        eps_fx=.;
        fx_ok=0;
    end;

    if not missing(actual_eps) and not missing(meanest) and fx_ok=1 then do;
        eps_actual_usd=actual_eps*eps_fx;
        eps_mean_usd=meanest*eps_fx;
        surprise_raw=(round(eps_actual_usd,0.01)-round(eps_mean_usd,0.01))*100;
        surprise=round(surprise_raw,1);
        if surprise<=-5 then surprise=-5;
        else if surprise>=5 then surprise=5;
    end;
    else surprise=.;

    if not missing(stdev) and not missing(meanest) and meanest>0 then
        cv_forecast=stdev/meanest;
    else cv_forecast=.;

    mve_local=prccq*cshoq;
    if not missing(mve_local) and mve_local>0 and ccyq='USD' then do;
        mve_usd=mve_local;
        price_fx_ok=1;
    end;
    else if not missing(mve_local) and mve_local>0 and ccyq='GBP'
            and not missing(gbpusd) and usd_nrate=1 then do;
        mve_usd=mve_local*gbpusd;
        price_fx_ok=1;
    end;
    else if not missing(mve_local) and mve_local>0 and not missing(ccyq)
            and ccyq not in ('USD','GBP') and not missing(gbpusd)
            and not missing(gbpccy) and usd_nrate=1 and ccy_nrate=1
            and gbpccy>0 then do;
        mve_usd=mve_local*(gbpusd/gbpccy);
        price_fx_ok=1;
    end;
    else do;
        mve_usd=.;
        price_fx_ok=0;
    end;
    if mve_usd>0 then mktcap=log(mve_usd);
    else mktcap=.;
    if not missing(mve_local) and not missing(seqq) and seqq ne 0 then
        pb=mve_local/seqq;
    else pb=.;

    sic_ok=(not missing(siccd) and siccd>0 and n_sic=1 and n_ticker=1);
    sic_excl=0;
    if sic_ok then do;
        sic2=floor(siccd/100);
        if sic2=49 or (60<=sic2 and sic2<=67) then sic_excl=1;
        ltgn_risk=0;
        if (2833<=siccd and siccd<=2836) or (8731<=siccd and siccd<=8734) or
           (3570<=siccd and siccd<=3577) or (7370<=siccd and siccd<=7374) or
           (3600<=siccd and siccd<=3674) or (5200<=siccd and siccd<=5961) then ltgn_risk=1;
    end;
    else ltgn_risk=.;

    if au_codes=1 and au_dates=1 and not missing(au_num) and au_num ne 0 then do;
        if au_num in (1,4,5,6,7) then big5=1;
        else if au_num=2 and audit_date>='01oct1989'd then big5=1;
        else if au_num=8 and audit_date>='04dec1989'd then big5=1;
        else if au_num=3 and audit_date>='01jul1998'd then big5=1;
        else if au_num in (1,2,3,4,5,6,7,8,9) then big5=0;
        else big5=.;
        if au_num in (1,4,5,6,7) then big5_strict=1;
        else if au_num in (2,3,8,9) then big5_strict=0;
        else big5_strict=.;
        big5_au0zero=big5;
        if au_num=9 then big5_au9miss=.;
        else big5_au9miss=big5;
    end;
    else if au_codes=1 and au_dates=1 and au_num=0 then do;
        big5=.;
        big5_strict=.;
        big5_au0zero=0;
        big5_au9miss=.;
    end;
    else do;
        big5=.;
        big5_strict=.;
        big5_au0zero=.;
        big5_au9miss=.;
    end;
    format datadate audit_date audit_date_max yymmdd10.;
run;

/* Construct previous-quarter and same-fiscal-quarter q-4 keys without row-position lags. */
proc sql;
    create table work.qhistory as
    select c.*,
           p.datadate as date_q1 format=yymmdd10.,
           p.seqq as seq_q1, p.cheq as cheq_q1, p.dlcq as dlcq_q1,
           p.dlttq as dlttq_q1, p.saleq as saleq_q1,
           p.curcdq as cur_q1,
           y.datadate as date_q4 format=yymmdd10.,
           y.saleq as saleq_q4, y.niq as niq_q4, y.seqq as seqq_q4,
           y.curcdq as cur_q4,
           p.datadate as date_qprev format=yymmdd10.,
           p.curcdq as cur_qprev
    from work.period1 as c
    left join work.q0_clean as p
      on c.gvkey=p.gvkey and
         ((c.fqtr>1 and p.fyearq=c.fyearq and p.fqtr=c.fqtr-1) or
          (c.fqtr=1 and p.fyearq=c.fyearq-1 and p.fqtr=4))
    left join work.q0_clean as y
      on c.gvkey=y.gvkey and y.fyearq=c.fyearq-1 and y.fqtr=c.fqtr
    ;

    create table work.outcome_keydiag as
    select gvkey, datadate, count(*) as n_rows,
           count(distinct surprise) as n_surprise,
           sum(missing(surprise)) as n_missing_surprise
    from work.period1
    group by gvkey, datadate
    having count(*)>1;
    select count(*) as duplicate_outcome_keys,
           sum(n_surprise>1 or
               (n_missing_surprise>0 and n_missing_surprise<n_rows)) as conflicting_outcomes
    from work.outcome_keydiag;

    create table work.outcomes0 as
    select gvkey, datadate, max(surprise) as surprise,
           count(*) as n_rows, count(distinct surprise) as n_surprise,
           sum(missing(surprise)) as n_missing_surprise
    from work.period1
    group by gvkey, datadate;

    create table work.period_keydiag as
    select gvkey, datadate, count(*) as n_rows,
           count(distinct ann_date) as n_ann_dates
    from work.period1
    group by gvkey, datadate
    having count(*)>1;
    select count(*) as duplicate_period_dates,
           sum(n_ann_dates>1) as conflicting_announcement_dates
    from work.period_keydiag;

    create table work.period_anchor0 as
    select gvkey, datadate, max(ann_date) as ann_date format=yymmdd10.,
           count(distinct ann_date) as n_ann_dates
    from work.period1
    group by gvkey, datadate;

quit;

data work.outcomes;
    set work.outcomes0;
    if n_surprise>1 or
       (n_missing_surprise>0 and n_missing_surprise<n_rows) then delete;
    keep gvkey datadate surprise;
run;

data work.period_anchor;
    set work.period_anchor0;
    if n_ann_dates>1 then delete;
    keep gvkey datadate ann_date;
run;

proc sql;
    create table work.qperiods as
    select c.gvkey, c.datadate as pends, c.fyearq, c.fqtr, c.ticker,
           c.ann_date, c.date_q1, p.ann_date as prev_ann,
           c.datadate as qend
    from work.qhistory as c
    left join work.period_anchor as p
      on c.gvkey=p.gvkey and c.date_q1=p.datadate;
quit;

/* Detail revisions: order reported estimates within the same analyst and fiscal period. */
data work.det0;
    set ibes.det_epsus(keep=ticker estimator analys fpi measure value fpedats
                       anndats anntims revdats revtims);
    where measure='EPS' and fpi='6' and not missing(value)
      and not missing(anndats)
      and '01jan1992'd<=fpedats and fpedats<'01jan2000'd;
run;

proc sql;
    create table work.detdayamb as
    select ticker, fpedats, estimator, analys, anndats,
           count(distinct value) as n_values,
           sum(missing(anntims)) as n_missing_times,
           count(distinct anntims) as n_times
    from work.det0
    group by ticker, fpedats, estimator, analys, anndats
    having count(distinct value)>1 and
          (sum(missing(anntims))>0 or count(distinct anntims)<2);
quit;

proc sort data=work.det0 out=work.detuniq nodupkey;
    by ticker fpedats estimator analys anndats anntims value;
run;
proc sort data=work.detuniq; by ticker fpedats estimator analys anndats anntims; run;
proc sort data=work.detdayamb; by ticker fpedats estimator analys anndats; run;

data work.detclean;
    merge work.detuniq(in=a) work.detdayamb(in=b);
    by ticker fpedats estimator analys anndats;
    if a and not b;
run;

data work.detpairs;
    set work.detclean;
    where not missing(estimator) and not missing(analys);
    by ticker fpedats estimator analys;
    retain prev_value;
    if first.analys then call missing(prev_value);
    has_prior=(not missing(prev_value));
    down_pair=(has_prior and value<prev_value);
    if not missing(value) then prev_value=value;
run;

proc sql;
    create table work.revagg as
    select q.gvkey, q.pends, q.fyearq, q.fqtr,
           sum(case when d.anndats<q.ann_date and not missing(d.value) then 1 else 0 end)
             as detail_before,
           sum(case when d.has_prior=1 and d.down_pair=1 and
                         d.anndats>q.prev_ann and d.anndats<q.ann_date
                    then 1 else 0 end) as down_ann,
           sum(case when d.has_prior=1 and d.down_pair=1 and
                         d.anndats>q.prev_ann and d.anndats<q.qend
                    then 1 else 0 end) as down_qend,
           sum(case when d.has_prior=1 and d.down_pair=1 and
                         d.anndats>q.prev_ann and d.anndats<q.ann_date and
                         d.anntims is missing
                    then 1 else 0 end) as down_ann_no_time
    from work.qperiods as q
    left join work.detpairs as d
      on q.ticker=d.ticker and q.pends=d.fpedats
    group by q.gvkey, q.pends, q.fyearq, q.fqtr;

    create table work.analysis0 as
    select h.*, o.surprise as prev_surprise,
           r.detail_before, r.down_ann, r.down_qend, r.down_ann_no_time
    from work.qhistory as h
    left join work.outcomes as o
      on h.gvkey=o.gvkey and h.date_q1=o.datadate
    left join work.revagg as r
      on h.gvkey=r.gvkey and h.datadate=r.pends;
quit;

data work.modelraw;
    set work.analysis0;
    length noa shares big5m big5s pb risk analysts prevmb cv downann
           salesgrw roe droeq4 droeq1 mktcap 8;
    noa=.; shares=.; pb=.; risk=.; analysts=.; prevmb=.; cv=.;
    downann=.; salesgrw=.; roe=.; droeq4=.; droeq1=.;

    if not missing(seq_q1) and not missing(cheq_q1) and not missing(dlcq_q1)
       and not missing(dlttq_q1) and not missing(saleq_q1) and saleq_q1 ne 0 then
        noa=(seq_q1-cheq_q1+dlcq_q1+dlttq_q1)/saleq_q1;
    if not missing(cshprq) and cshprq>0 then shares=cshprq;
    big5m=big5;
    big5s=big5_strict;
    if sic_ok=1 then risk=ltgn_risk;
    if not missing(numest) and numest>0 then analysts=numest;
    if not missing(prev_surprise) then prevmb=(prev_surprise>=0);
    if not missing(stdev) and not missing(meanest) and meanest>0 then cv=stdev/meanest;
    if detail_before>0 then downann=(down_ann>0);
    if not missing(saleq) and not missing(saleq_q4) and saleq_q4 ne 0
       and not missing(curcdq) and not missing(cur_q4) and
       upcase(strip(curcdq))=upcase(strip(cur_q4)) then salesgrw=saleq/saleq_q4-1;
    if not missing(niq) and not missing(seqq) and seqq ne 0 then roe=niq/seqq;
    if not missing(roe) and not missing(niq_q4) and not missing(seqq_q4) and seqq_q4 ne 0
       then droeq4=roe-niq_q4/seqq_q4;
    if mve_usd>0 then mktcap=log(mve_usd);
    if not missing(mve_local) and not missing(seqq) and seqq ne 0 then pb=mve_local/seqq;

    sample_period=(1993<=fyearq and fyearq<=1999);
    sample_sic=(sic_ok=1 and sic_excl=0);
    sample_noau=sample_period and sample_sic and n_ticker=1 and link_ok=1 and
        act_ambig=0 and sum_ambig=0 and ccy_match=1 and fx_ok=1 and
        not missing(surprise) and not missing(noa) and not missing(shares) and
        not missing(pb) and not missing(risk) and
        not missing(analysts) and not missing(prevmb) and not missing(cv) and
        not missing(downann) and not missing(salesgrw) and not missing(roe) and
        not missing(droeq4) and not missing(mktcap);
    sample_base=sample_noau and not missing(big5m);
    sample_au0=sample_noau and not missing(big5_au0zero);
    sample_au9=sample_noau and not missing(big5_au9miss);
    sample_diag=sample_period and sample_sic and n_ticker=1 and link_ok=1 and
        act_ambig=0 and sum_ambig=0 and ccy_match=1 and fx_ok=1 and
        not missing(surprise) and not missing(noa) and not missing(shares) and
        not missing(big5m) and not missing(big5s) and not missing(pb) and
        not missing(risk) and not missing(analysts) and not missing(prevmb) and
        not missing(cv) and not missing(downann) and not missing(down_qend) and
        not missing(salesgrw) and not missing(roe) and not missing(droeq4) and
        not missing(droeq1) and not missing(mktcap);
run;

/* Fill q-1 ROE from an explicit fiscal-period join; do not use SAS LAG queues. */
proc sql;
    create table work.modelraw2 as
    select c.*, p.niq as ni_q1, p.seqq as seqq_l1
    from work.modelraw as c
    left join work.q0_clean as p
      on c.gvkey=p.gvkey and
         ((c.fqtr>1 and p.fyearq=c.fyearq and p.fqtr=c.fqtr-1) or
          (c.fqtr=1 and p.fyearq=c.fyearq-1 and p.fqtr=4));
quit;

data work.modelraw3;
    set work.modelraw2;
    if not missing(roe) and not missing(ni_q1) and not missing(seqq_l1) and seqq_l1 ne 0
        then droeq1=roe-ni_q1/seqq_l1;
    else droeq1=.;
    sample_base=sample_period and sample_sic and n_ticker=1 and link_ok=1 and
        act_ambig=0 and sum_ambig=0 and ccy_match=1 and fx_ok=1 and
        not missing(surprise) and not missing(noa) and not missing(shares) and
        not missing(big5m) and not missing(pb) and not missing(risk) and
        not missing(analysts) and not missing(prevmb) and not missing(cv) and
        not missing(downann) and not missing(salesgrw) and not missing(roe) and
        not missing(droeq4) and not missing(mktcap);
    sample_diag=sample_period and sample_sic and n_ticker=1 and link_ok=1 and
        act_ambig=0 and sum_ambig=0 and ccy_match=1 and fx_ok=1 and
        not missing(surprise) and not missing(noa) and not missing(shares) and
        not missing(big5m) and not missing(big5s) and not missing(pb) and
        not missing(risk) and not missing(analysts) and not missing(prevmb) and
        not missing(cv) and not missing(downann) and not missing(down_qend) and
        not missing(salesgrw) and not missing(roe) and not missing(droeq4) and
        not missing(droeq1) and not missing(mktcap);
run;

/* Sample-specific 1/99 cutoffs, then winsorized baseline and common-support fields. */
%macro cutvar(v=,flag=,stem=);
    proc univariate data=work.modelraw3 noprint;
        where &flag=1;
        var &v;
        output out=work.cut_&stem._&v pctlpre=p_ pctlpts=1 99;
    run;
    data _null_;
        set work.cut_&stem._&v;
        call symputx("&stem._lo_&v",p_1,'g');
        call symputx("&stem._hi_&v",p_99,'g');
    run;
%mend;

%cutvar(v=noa,flag=sample_base,stem=b);
%cutvar(v=shares,flag=sample_base,stem=b);
%cutvar(v=pb,flag=sample_base,stem=b);
%cutvar(v=analysts,flag=sample_base,stem=b);
%cutvar(v=cv,flag=sample_base,stem=b);
%cutvar(v=salesgrw,flag=sample_base,stem=b);
%cutvar(v=roe,flag=sample_base,stem=b);
%cutvar(v=droeq4,flag=sample_base,stem=b);
%cutvar(v=mktcap,flag=sample_base,stem=b);

%cutvar(v=noa,flag=sample_diag,stem=c);
%cutvar(v=shares,flag=sample_diag,stem=c);
%cutvar(v=pb,flag=sample_diag,stem=c);
%cutvar(v=analysts,flag=sample_diag,stem=c);
%cutvar(v=cv,flag=sample_diag,stem=c);
%cutvar(v=salesgrw,flag=sample_diag,stem=c);
%cutvar(v=roe,flag=sample_diag,stem=c);
%cutvar(v=droeq4,flag=sample_diag,stem=c);
%cutvar(v=droeq1,flag=sample_diag,stem=c);
%cutvar(v=mktcap,flag=sample_diag,stem=c);

data out.earnings_surprise_panel;
    set work.modelraw3;
    if sample_period ne 1 or sample_noau ne 1 then delete;
    noa_b=min(max(noa,&b_lo_noa),&b_hi_noa);
    shares_b=min(max(shares,&b_lo_shares),&b_hi_shares);
    pb_b=min(max(pb,&b_lo_pb),&b_hi_pb);
    analysts_b=min(max(analysts,&b_lo_analysts),&b_hi_analysts);
    cv_b=min(max(cv,&b_lo_cv),&b_hi_cv);
    salesgrw_b=min(max(salesgrw,&b_lo_salesgrw),&b_hi_salesgrw);
    roe_b=min(max(roe,&b_lo_roe),&b_hi_roe);
    droeq4_b=min(max(droeq4,&b_lo_droeq4),&b_hi_droeq4);
    mktcap_b=min(max(mktcap,&b_lo_mktcap),&b_hi_mktcap);

    noa_c=min(max(noa,&c_lo_noa),&c_hi_noa);
    shares_c=min(max(shares,&c_lo_shares),&c_hi_shares);
    pb_c=min(max(pb,&c_lo_pb),&c_hi_pb);
    analysts_c=min(max(analysts,&c_lo_analysts),&c_hi_analysts);
    cv_c=min(max(cv,&c_lo_cv),&c_hi_cv);
    salesgrw_c=min(max(salesgrw,&c_lo_salesgrw),&c_hi_salesgrw);
    roe_c=min(max(roe,&c_lo_roe),&c_hi_roe);
    droeq4_c=min(max(droeq4,&c_lo_droeq4),&c_hi_droeq4);
    droeq1_c=min(max(droeq1,&c_lo_droeq1),&c_hi_droeq1);
    mktcap_c=min(max(mktcap,&c_lo_mktcap),&c_hi_mktcap);
    big5m_c=big5m;
    big5s_c=big5s;
    downann_c=downann;
    downqend_c=down_qend;
    risk_c=risk;
    prevmb_c=prevmb;
    surprise_c=surprise;

    label surprise='SURPRISE category' noa_b='NOA' shares_b='SHARES'
          big5m='BIG5' pb_b='PB' risk='LTGN RISK' analysts_b='ANALYSTS'
          prevmb='PREV MB' cv_b='CV FORECAST' downann='DOWN REV'
          salesgrw_b='SALES GRW' roe_b='ROE' droeq4_b='Change in ROE'
          mktcap_b='MKT CAP' noa_c='NOA' shares_c='SHARES'
          big5m_c='BIG5' pb_c='PB' risk_c='LTGN RISK' analysts_c='ANALYSTS'
          prevmb_c='PREV MB' cv_c='CV FORECAST' downann_c='DOWN REV'
          salesgrw_c='SALES GRW' roe_c='ROE' droeq4_c='Change in ROE'
          droeq1_c='Change in ROE' downqend_c='DOWN REV' big5s_c='BIG5'
          mktcap_c='MKT CAP';
    keep gvkey fyearq fqtr datadate ticker permno siccd au_num ccyq
         surprise sample_period sample_sic sample_base sample_diag
         sample_noau sample_au0 sample_au9
         noa shares big5m big5s big5_au0zero big5_au9miss pb risk analysts
         prevmb cv downann down_qend salesgrw roe droeq4 droeq1 mktcap
         noa_b shares_b pb_b analysts_b cv_b salesgrw_b roe_b droeq4_b mktcap_b
         noa_c shares_c pb_c analysts_c cv_c salesgrw_c roe_c droeq4_c droeq1_c
         mktcap_c big5m_c big5s_c downann_c downqend_c risk_c prevmb_c
         ccy_match fx_ok price_fx_ok act_ambig sum_ambig link_ok n_ticker;
run;

/* Aggregate support, missingness, outcome categories, and final input distributions. */
proc sql;
    select fyearq, count(*) as q_rows,
           sum(n_ticker=1) as one_ticker,
           sum(link_ok=1) as valid_link,
           sum(sic_ok=1) as dated_sic,
           sum(sic_excl=1) as excluded_sic,
           sum(ccy_match=1) as same_ibes_currency,
           sum(fx_ok=1) as outcome_fx_ok,
           sum(price_fx_ok=1) as price_fx_ok,
           sum(sample_base=1) as baseline_complete,
           sum(sample_au0=1) as au0_as_zero_complete,
           sum(sample_au9=1) as au9_missing_complete,
           sum(sample_diag=1) as common_diagnostic_complete,
           count(distinct case when sample_base=1 then gvkey else '' end) as baseline_firms
    from work.modelraw3
    where 1993<=fyearq and fyearq<=1999
    group by fyearq
    order by fyearq;

    select fyearq, surprise, count(*) as firm_quarters
    from out.earnings_surprise_panel
    where sample_base=1
    group by fyearq, surprise
    order by fyearq, surprise;

    select sum(sample_base=1) as baseline_n,
           count(distinct case when sample_base=1 then gvkey else '' end) as baseline_firms,
           sum(sample_noau=1) as complete_other_controls,
           sum(sample_au0=1) as au0_zero_n,
           sum(sample_au9=1) as au9_missing_n,
           sum(sample_diag=1) as diagnostic_n,
           sum(au_num=0 and sample_period=1) as au_zero_periods,
           sum(au_num=9 and sample_period=1) as au_other_periods,
           sum(missing(ccyq) and sample_period=1) as missing_price_currency,
           sum(not missing(ccyq) and ccyq ne 'USD' and sample_period=1) as nonusd_price_currency,
           sum(not missing(ccyq) and ccyq ne 'USD' and mve_local>0 and price_fx_ok=0
               and sample_period=1) as nonusd_no_price_fx,
           sum(not missing(ccyq) and ccyq ne 'USD' and
               (missing(mve_local) or mve_local<=0) and sample_period=1)
               as nonusd_mve_bad,
           sum(not missing(actccy) and not missing(foreccy) and actccy ne foreccy
               and sample_period=1) as ibes_currency_conflicts,
           sum((missing(actccy) or missing(foreccy)) and sample_period=1)
               as ibes_currency_missing,
           sum(fx_ok=0 and ccy_match=1 and sample_period=1) as ibes_fx_unavailable,
           sum(curcdq ne cur_q4 and not missing(curcdq) and not missing(cur_q4)
               and sample_period=1) as q4_currency_changes
    from work.modelraw3;
    select ccyq, count(*) as positive_local_price_rows,
           sum(usd_nrate=1) as unique_gbp_usd_quotes,
           sum(ccy_nrate=1) as unique_gbp_currency_quotes,
           sum(price_fx_ok=1) as completed_usd_market_values,
           sum(price_fx_ok=0) as unavailable_market_values
    from work.modelraw3
    where sample_period=1 and not missing(ccyq) and ccyq ne 'USD'
      and mve_local>0
    group by ccyq
    order by ccyq;
    select actccy, foreccy, count(*) as matched_currency_rows,
           sum(fx_ok=1) as usable_announcement_fx,
           sum(fx_ok=0) as unavailable_announcement_fx
    from work.modelraw3
    where sample_period=1 and ccy_match=1
    group by actccy, foreccy
    order by actccy, foreccy;
quit;

proc sql;
    create table work.candidate_keydup as
    select gvkey, fyearq, fqtr, count(*) as n_rows,
           sum(sample_base=1) as base_rows,
           sum(sample_diag=1) as diagnostic_rows,
           sum(sample_au0=1) as au0_rows,
           sum(sample_au9=1) as au9_rows
    from work.modelraw3
    where sample_period=1 and sample_noau=1
    group by gvkey, fyearq, fqtr
    having count(*)>1;
    select count(*) as candidate_duplicate_groups,
           sum(n_rows-1) as candidate_duplicate_extra_rows,
           sum(base_rows>1) as baseline_duplicate_groups,
           sum(case when base_rows>1 then base_rows-1 else 0 end) as baseline_duplicate_rows,
           sum(diagnostic_rows>1) as diagnostic_duplicate_groups,
           sum(case when diagnostic_rows>1 then diagnostic_rows-1 else 0 end)
               as diagnostic_duplicate_rows,
           sum(au0_rows>1) as au0_duplicate_groups,
           sum(case when au0_rows>1 then au0_rows-1 else 0 end) as au0_duplicate_rows,
           sum(au9_rows>1) as au9_duplicate_groups,
           sum(case when au9_rows>1 then au9_rows-1 else 0 end) as au9_duplicate_rows
    from work.candidate_keydup;
quit;

proc means data=out.earnings_surprise_panel n mean std p25 median p75 min max;
    where sample_base=1;
    var surprise noa_b shares_b big5m pb_b risk analysts_b prevmb cv_b
        downann salesgrw_b roe_b droeq4_b mktcap_b;
run;

libname out clear;
libname comp clear;
libname ibes clear;
libname apps clear;
libname crsp clear;
libname ccm clear;
libname fx clear;
