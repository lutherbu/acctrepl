options errorabend compress=yes;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
%let hlmfile=%sysget(ACCTREPL_INPUT_1);

libname comp "&sasroot./comp/d_na" access=readonly;
libname compco "&sasroot./comp/d_na/company" access=readonly;
libname frb "&sasroot./frb" access=readonly;
libname crsp "&sasroot./crsp/a_stock" access=readonly;
libname ccm "&sasroot./crsp/a_ccm" access=readonly;
libname ibes "&sasroot./ibes" access=readonly;
libname wrdsapps "&sasroot./wrdsapps/linking/iclink" access=readonly;
libname sdc "&sasroot./tfn/sdc_ni" access=readonly;
libname risk "&sasroot./riskmetrics/directors" access=readonly;
libname tfn "&sasroot./tfn/s34" access=readonly;
libname audit "&sasroot./audit/audit_comp" access=readonly;
libname out "data";

%put NOTE: Preparing HLM event labels and matched period intervals.;
data work.hlm;
    length company_name $256 ticker $32 restate_s $32 cik_s $20
           gvkey_s $20 eventid_s $20 duplicate_id_s $20
           duplicate_rest_s $64 irregularity_s $16;
    infile "&hlmfile" dsd dlm=',' firstobs=2 lrecl=32767 truncover;
    input company_name :$256. ticker :$32. restate_s :$32.
          cik_s :$20. gvkey_s :$20. eventid_s :$20.
          duplicate_id_s :$20. duplicate_rest_s :$64.
          irregularity_s :$16.;
    cik_n=input(strip(cik_s),best32.);
    gvkey_n=input(strip(gvkey_s),best32.);
    event_id=input(strip(eventid_s),best32.);
    announce_date=input(strip(restate_s),anydtdte32.);
    irregularity=input(strip(irregularity_s),best32.);
    if irregularity not in (0,1) then irregularity=.;
    format announce_date yymmdd10.;
    keep event_id cik_n gvkey_n announce_date irregularity duplicate_id_s;
run;

proc sql;
    create table work.aa_periods as
    select distinct input(strip(company_fkey),best32.) as cik_n,
           event_date as announce_date,
           res_begin_date_num as period_start,
           res_end_date_num as period_end
    from audit.feed39_financial_restatements
    where event_date between '01jan1997'd and '30jun2006'd
      and not missing(input(strip(company_fkey),best32.))
      and not missing(event_date)
      and not missing(res_begin_date_num)
      and not missing(res_end_date_num)
      and res_begin_date_num<=res_end_date_num;
quit;

proc sql;
    create table work.event_intervals as
    select h.event_id,h.cik_n,h.gvkey_n,h.announce_date,
           h.irregularity,h.duplicate_id_s,
           a.period_start,a.period_end
    from work.hlm as h
    inner join work.aa_periods as a
      on h.cik_n=a.cik_n and h.announce_date=a.announce_date
    where not missing(h.cik_n) and not missing(a.cik_n)
      and not missing(h.announce_date) and not missing(a.announce_date);

    create table work.matched_events as
    select distinct event_id
    from work.event_intervals;

    create table work.unknown_gvkeys as
    select distinct h.gvkey_n
    from work.hlm as h
    left join work.matched_events as m
      on h.event_id=m.event_id
    where missing(m.event_id) and not missing(h.gvkey_n);

    create table work.event_counts as
    select count(*) as hlm_rows,
           count(distinct event_id) as hlm_ids,
           sum(missing(gvkey_n)) as no_gvkey,
           sum(missing(irregularity)) as no_label
    from work.hlm;

    create table work.interval_counts as
    select count(*) as matched_rows,
           count(distinct event_id) as matched_ids,
           count(distinct cats(put(event_id,best32.),':',
                               put(period_start,yymmddn8.),':',
                               put(period_end,yymmddn8.))) as distinct_intervals,
           sum(period_start<='31dec2005'd and period_end>='01jan1996'd)
             as target_overlap_rows
    from work.event_intervals;
quit;

title "HLM and exact Audit Analytics period linkage counts";
proc print data=work.event_counts noobs; run;
proc print data=work.interval_counts noobs; run;
proc sql;
    select count(*) as unresolved_hlm_events,
           count(distinct gvkey_n) as unresolved_gvkeys
    from work.hlm as h
    left join work.matched_events as m on h.event_id=m.event_id
    where missing(m.event_id);
quit;
title;

%put NOTE: Building the standard Compustat firm-quarter population.;
data work.fundq_raw;
    set comp.fundq(keep=gvkey datadate fyearq fqtr saleq ceqq curcdq curuscnq
                         indfmt datafmt popsrc consol);
    if datadate<'01jan1995'd or datadate>'31jan2006'd then delete;
    if indfmt ne 'INDL' or datafmt ne 'STD'
       or popsrc ne 'D' or consol ne 'C' then delete;
    gvkey_n=input(gvkey,best32.);
    curcdq=upcase(strip(curcdq));
    if missing(gvkey_n) or missing(datadate) then delete;
    qstart=intnx('month',datadate,-2,'b');
    qmid=qstart+floor((datadate-qstart)/2);
    qcal=intck('qtr','01jan1960'd,qmid);
    calyear=year(qmid);
    format datadate qstart yymmdd10. qcal yyq6.;
    keep gvkey gvkey_n datadate fyearq fqtr saleq ceqq curcdq curuscnq
         qstart qcal calyear;
run;

proc sql;
    create table work.fundq_currency0 as
    select gvkey_n,datadate,
           count(distinct curcdq) as n_curcdq,
           min(curcdq) as one_curcdq length=3,
           count(distinct case when curuscnq>0 then curuscnq else . end)
             as n_curuscnq,
           min(case when curuscnq>0 then curuscnq else . end)
             as one_curuscnq
    from work.fundq_raw
    group by gvkey_n,datadate;
quit;

data work.fundq_currency;
    set work.fundq_currency0;
    length curcdq $3;
    if n_curcdq=1 then curcdq=one_curcdq;
    else curcdq='';
    if n_curuscnq=1 then curuscnq=one_curuscnq;
    else curuscnq=.;
    drop one_curcdq one_curuscnq;
run;

proc sort data=work.fundq_raw out=work.fundq_exact nodupkey;
    by gvkey_n datadate fyearq fqtr saleq ceqq;
run;

proc sql;
    create table work.fundq_badkeys as
    select gvkey_n,datadate
    from work.fundq_exact
    group by gvkey_n,datadate
    having count(*)>1;

    create table work.fundq as
    select f.gvkey,f.gvkey_n,f.datadate,f.fyearq,f.fqtr,f.saleq,f.ceqq,
           c.curcdq,c.curuscnq,c.n_curcdq,c.n_curuscnq,
           f.qstart,f.qcal,f.calyear
    from work.fundq_exact as f
    left join work.fundq_currency as c
      on f.gvkey_n=c.gvkey_n and f.datadate=c.datadate
    left join work.fundq_badkeys as b
      on f.gvkey_n=b.gvkey_n and f.datadate=b.datadate
    where missing(b.gvkey_n);

    create table work.fundq_quarter_dupes as
    select gvkey_n,fyearq,fqtr,count(*) as n_rows
    from work.fundq
    group by gvkey_n,fyearq,fqtr
    having count(*)>1;
quit;

data work.frb_fx_raw;
    set frb.fx_daily(keep=date dexcaus);
    if date<'01jan1995'd or date>'31jan2006'd then delete;
    if missing(dexcaus) or dexcaus<=0 then delete;
    keep date dexcaus;
run;

proc sql;
    create table work.frb_fx_daily0 as
    select date,count(*) as n_rows,count(distinct dexcaus) as n_quotes,
           min(dexcaus) as dexcaus
    from work.frb_fx_raw
    group by date;

    create table work.frb_fx_daily as
    select date,dexcaus,n_rows,n_quotes
    from work.frb_fx_daily0
    where n_quotes=1;

    create table work.cad_fx_latest as
    select f.gvkey_n,f.datadate,max(r.date) as fxdate
    from work.fundq as f
    left join work.frb_fx_daily as r
      on r.date>=intnx('month',f.datadate,0,'b')
     and r.date<=f.datadate
    where f.curcdq='CAD'
    group by f.gvkey_n,f.datadate;

    create table work.fundq_fx as
    select f.*,l.fxdate,r.dexcaus,
           case when f.curcdq='USD' then 0
                when f.curcdq='CAD' and f.curuscnq>0 then 1
                when f.curcdq='CAD' and r.dexcaus>0 then 2
                when f.curcdq='CAD' then 3
                else 4 end as q_fx_source,
           case when f.curcdq='USD' then f.ceqq
                when f.curcdq='CAD' and f.curuscnq>0
                  then f.ceqq*f.curuscnq
                when f.curcdq='CAD' and r.dexcaus>0
                  then f.ceqq/r.dexcaus
                else . end as ceqq_usd
    from work.fundq as f
    left join work.cad_fx_latest as l
      on f.gvkey_n=l.gvkey_n and f.datadate=l.datadate
    left join work.frb_fx_daily as r
      on l.fxdate=r.date;

    create table work.currency_rate_coverage as
    select year(intnx('qtr','01jan1960'd,qcal,'b')) as year,
           curcdq,q_fx_source,count(*) as candidate_rows,
           sum(not missing(ceqq_usd)) as usable_usd_book_value,
           sum(curcdq='CAD' and curuscnq>0) as positive_comp_rate,
           sum(curcdq='CAD' and not missing(fxdate) and dexcaus>0)
             as positive_same_month_fed_rate
    from work.fundq_fx
    where qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                   and intck('qtr','01jan1960'd,'31dec2005'd)
    group by calculated year,curcdq,q_fx_source;

    select count(*) as fx_quote_dates,
           sum(n_rows>1) as repeated_source_date_rows,
           sum(n_quotes>1) as conflicting_positive_quote_dates
    from work.frb_fx_daily0;

    select count(*) as cad_comp_and_fed_quotes,
           sum(abs(curuscnq*dexcaus-1)<0.01) as reciprocal_within_001
    from work.fundq_fx
    where curcdq='CAD' and curuscnq>0 and dexcaus>0;
quit;

title 'CAD book-value translation support by current quarter';
proc print data=work.currency_rate_coverage noobs; run;
title;

proc sort data=work.fundq_fx out=work.fundq_by_quarter;
    by gvkey_n fyearq fqtr datadate;
run;

data work.fundq_prior;
    set work.fundq_by_quarter;
    by gvkey_n fyearq fqtr datadate;
    if last.fqtr;
    keep gvkey_n fyearq fqtr saleq datadate curcdq;
run;

proc sql;
    create table work.fq_lag as
    select f.*,
           l.saleq as saleq_lag,
           l.datadate as saleq_lag_date,
           l.curcdq as saleq_lag_curcdq length=3,
           f.datadate-l.datadate as saleq_lag_days
    from work.fundq_fx as f
    left join work.fundq_prior as l
      on f.gvkey_n=l.gvkey_n
     and f.fqtr=l.fqtr
     and f.fyearq=l.fyearq+1;
quit;

proc sql;
    create table work.sales_currency_pairs as
    select year(intnx('qtr','01jan1960'd,qcal,'b')) as year,
           curcdq,saleq_lag_curcdq,count(*) as candidate_rows,
           sum(missing(curcdq)) as missing_current_currency,
           sum(missing(saleq_lag)) as missing_selected_lag_sales,
           sum(missing(saleq_lag_curcdq)) as missing_selected_lag_currency,
           sum(not missing(curcdq) and not missing(saleq_lag_curcdq)
               and curcdq=saleq_lag_curcdq) as same_currency_pairs,
           sum(not missing(curcdq) and not missing(saleq_lag_curcdq)
               and curcdq ne saleq_lag_curcdq) as currency_switch_pairs,
           sum(curcdq='USD' and saleq_lag_curcdq='USD') as usd_pairs,
           sum(curcdq='CAD' and saleq_lag_curcdq='CAD') as cad_pairs,
           sum(saleq_lag_days<330) as gaps_under_330_days,
           sum(saleq_lag_days>400) as gaps_over_400_days,
           min(saleq_lag_days) as min_fiscal_gap_days,
           max(saleq_lag_days) as max_fiscal_gap_days
    from work.fq_lag
    where qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                   and intck('qtr','01jan1960'd,'31dec2005'd)
    group by calculated year,curcdq,saleq_lag_curcdq;
quit;

title 'Prior-year fiscal-quarter sales currency and spacing counts';
proc print data=work.sales_currency_pairs noobs; run;
title;

%put NOTE: Assigning dated GICS group, with earliest available prehistory fallback.;
data work.gics_raw;
    set compco.co_hgic(keep=gvkey ggroup indfrom indthru);
    gvkey_n=input(gvkey,best32.);
    ggroup=strip(ggroup);
    if missing(gvkey_n) or missing(ggroup) then delete;
    keep gvkey_n ggroup indfrom indthru;
run;

proc sql;
    create table work.gics_earliest_date as
    select gvkey_n,min(indfrom) as first_from
    from work.gics_raw
    where not missing(indfrom)
    group by gvkey_n;

    create table work.gics_earliest as
    select g.gvkey_n,e.first_from,
           count(distinct g.ggroup) as n_first_group,
           min(g.ggroup) as first_group length=4
    from work.gics_raw as g
    inner join work.gics_earliest_date as e
      on g.gvkey_n=e.gvkey_n and g.indfrom=e.first_from
    group by g.gvkey_n,e.first_from;

    create table work.gics_hits as
    select f.gvkey_n,f.datadate,g.ggroup
    from work.fq_lag as f
    inner join work.gics_raw as g
      on f.gvkey_n=g.gvkey_n
     and (missing(g.indfrom) or g.indfrom<=f.datadate)
     and (missing(g.indthru) or g.indthru>=f.datadate);

    create table work.gics_bydate as
    select gvkey_n,datadate,
           count(distinct ggroup) as n_dated_group,
           min(ggroup) as gics_dated length=4
    from work.gics_hits
    group by gvkey_n,datadate;

    create table work.fq_gics0 as
    select f.*,d.gics_dated,d.n_dated_group,
           e.first_from,e.first_group,e.n_first_group
    from work.fq_lag as f
    left join work.gics_bydate as d
      on f.gvkey_n=d.gvkey_n and f.datadate=d.datadate
    left join work.gics_earliest as e
      on f.gvkey_n=e.gvkey_n;
quit;

data work.fq_gics;
    set work.fq_gics0;
    length ggroup $4;
    gics_pre=0;
    if n_dated_group=1 then ggroup=gics_dated;
    else if n_dated_group>1 then ggroup='';
    else if not missing(first_from) and datadate<first_from
            and n_first_group=1 then do;
        ggroup=first_group;
        gics_pre=1;
    end;
    else ggroup='';
    if n_dated_group=1 then gics_dated_ok=1;
    else gics_dated_ok=0;
    sale_currency_ok=(not missing(curcdq)
                      and not missing(saleq_lag_curcdq)
                      and curcdq=saleq_lag_curcdq);
    if sale_currency_ok=1 and saleq_lag>0 and saleq>=0
       then sale_growth=saleq/saleq_lag-1;
    else sale_growth=.;
    if sale_currency_ok=1 and not missing(saleq_lag)
       and saleq_lag ne 0 and not missing(saleq)
       then sale_growth_all=saleq/saleq_lag-1;
    else sale_growth_all=.;
    format datadate qstart yymmdd10. qcal yyq6.;
run;

proc sql;
    select count(*) as fundq_rows,
           count(distinct gvkey_n) as fundq_gvkeys,
           (select count(*) from work.fundq_badkeys) as conflicting_firm_dates,
           (select count(*) from work.fundq_quarter_dupes)
             as repeated_fiscal_quarter_keys,
           (select sum(n_rows) from work.fundq_quarter_dupes)
             as rows_in_repeated_fiscal_quarters,
           sum(missing(saleq_lag)) as no_q4_sales_lag,
           sum(missing(ggroup)) as missing_gics,
           sum(ggroup ne '' and gics_pre=1) as gics_prehistory_rows,
           sum(n_dated_group>1) as ambiguous_gics_rows
    from work.fq_gics
    where qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                   and intck('qtr','01jan1960'd,'31dec2005'd);
quit;

%put NOTE: Loading date-valid CRSP security and CCM histories.;
data work.ccm_links;
    set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt
                                  linktype linkprim);
    if linktype not in ('LC','LU') or linkprim not in ('P','C')
       or missing(lpermno) then delete;
    gvkey_n=input(gvkey,best32.);
    permno=lpermno;
    if missing(gvkey_n) then delete;
    keep gvkey_n permno linkdt linkenddt linktype linkprim;
run;

data work.crsp_names;
    set crsp.dsenames(keep=permno namedt nameendt cusip ncusip ticker
                           shrcd exchcd);
    if missing(permno) then delete;
    ncusip=upcase(strip(ncusip));
    cusip=upcase(strip(cusip));
    keep permno namedt nameendt cusip ncusip ticker shrcd exchcd;
run;

data work.msf;
    set crsp.msf(keep=permno date prc vol shrout cfacpr cfacshr);
    if date<'01jan1995'd or date>'30sep2006'd then delete;
    keep permno date prc vol shrout cfacpr cfacshr;
run;

%put NOTE: Constructing quarter-end equity value and turnover for all eligible CCM links.;
proc sql;
    create table work.fq_crsp_dates as
    select f.gvkey_n,f.datadate,f.qstart,f.qcal,
           max(d.date) as trade_date
    from work.fq_gics as f
    left join (select distinct date from work.msf) as d
      on d.date>=intnx('month',f.datadate,0,'b') and d.date<=f.datadate
    group by f.gvkey_n,f.datadate,f.qstart,f.qcal;

    create table work.fq_perm0 as
    select distinct f.gvkey_n,f.datadate,f.qstart,f.qcal,f.trade_date,l.permno
    from work.fq_crsp_dates as f
    inner join work.ccm_links as l
      on f.gvkey_n=l.gvkey_n
     and not missing(f.trade_date)
     and (missing(l.linkdt) or l.linkdt<=f.trade_date)
     and (missing(l.linkenddt) or l.linkenddt>=f.trade_date)
    inner join work.crsp_names as n
      on l.permno=n.permno
     and (missing(n.namedt) or n.namedt<=f.trade_date)
     and (missing(n.nameendt) or n.nameendt>=f.trade_date);

    create table work.fq_perm_conflict as
    select datadate,permno,count(distinct gvkey_n) as n_gvkey
    from work.fq_perm0
    group by datadate,permno
    having calculated n_gvkey>1;

    create table work.fq_bad_firm as
    select distinct p.gvkey_n,p.datadate
    from work.fq_perm0 as p
    inner join work.fq_perm_conflict as c
      on p.datadate=c.datadate and p.permno=c.permno;

    create table work.fq_perm as
    select p.*
    from work.fq_perm0 as p
    left join work.fq_bad_firm as b
      on p.gvkey_n=b.gvkey_n and p.datadate=b.datadate
    where missing(b.gvkey_n);

    create table work.fq_perm_us as
    select distinct p.gvkey_n,p.datadate,p.permno
    from work.fq_perm as p
    inner join work.crsp_names as n
      on p.permno=n.permno
     and (missing(n.namedt) or n.namedt<=p.trade_date)
     and (missing(n.nameendt) or n.nameendt>=p.trade_date)
     and n.shrcd in (10,11) and n.exchcd in (1,2,3);

    create table work.msf_enddate as
    select p.gvkey_n,p.datadate,p.qstart,p.trade_date,p.permno,
           max(m.date) as end_date
    from work.fq_perm as p
    left join work.msf as m
      on p.permno=m.permno and m.date=p.trade_date
    group by p.gvkey_n,p.datadate,p.qstart,p.trade_date,p.permno;

    create table work.qsec as
    select x.gvkey_n,x.datadate,x.permno,x.end_date,
           e.prc,e.shrout,e.cfacshr,
           case when not missing(e.prc) and not missing(e.shrout)
                     and e.shrout>0
                then abs(e.prc)*e.shrout/1000 else . end as mcap_m,
           case when not missing(e.shrout) and e.shrout>0
                then e.shrout*1000 else . end as shares_end,
           sum(m.vol*100*m.cfacshr/e.cfacshr) as vol_endbasis,
           count(m.date) as n_months,
           sum(missing(m.vol) or missing(m.cfacshr) or missing(e.cfacshr)
               or e.cfacshr<=0) as n_bad_volume
    from work.msf_enddate as x
    left join work.msf as e
      on x.permno=e.permno and x.end_date=e.date
    left join work.msf as m
      on x.permno=m.permno
     and m.date>=x.qstart and m.date<=x.datadate
    group by x.gvkey_n,x.datadate,x.permno,x.end_date,
             e.prc,e.shrout,e.cfacshr;

    create table work.market_fq0 as
    select gvkey_n,datadate,
           count(distinct permno) as n_link_permno,
           count(mcap_m) as n_price_permno,
           sum(mcap_m) as mcap_m,
           sum(vol_endbasis) as vol_endbasis,
           sum(shares_end) as shares_end,
           sum(n_months ne 3 or n_bad_volume>0) as n_incomplete_volume
    from work.qsec
    group by gvkey_n,datadate;

    create table work.market_fq_us0 as
    select q.gvkey_n,q.datadate,
           count(distinct q.permno) as n_link_permno,
           count(q.mcap_m) as n_price_permno,
           sum(q.mcap_m) as mcap_m,
           sum(q.vol_endbasis) as vol_endbasis,
           sum(q.shares_end) as shares_end,
           sum(q.n_months ne 3 or q.n_bad_volume>0) as n_incomplete_volume
    from work.qsec as q
    inner join work.fq_perm_us as u
      on q.gvkey_n=u.gvkey_n and q.datadate=u.datadate
     and q.permno=u.permno
    group by q.gvkey_n,q.datadate;
quit;

proc sql noprint;
    select count(*),sum(missing(trade_date))
      into :n_fq_dates trimmed,:n_missing_fq_dates trimmed
    from work.fq_crsp_dates;
    select count(*) into :n_fq_perm_conflicts trimmed
    from work.fq_perm_conflict;
    select count(*) into :n_fq_bad_firms trimmed
    from work.fq_bad_firm;
quit;
%put NOTE: Firm-quarter CRSP date map has &n_fq_dates rows and &n_missing_fq_dates missing sessions. &n_fq_perm_conflicts PERMNO-date collisions affect &n_fq_bad_firms firm-quarter rows and are excluded.;
%if &n_missing_fq_dates ne 0 %then %do;
    %put ERROR: A Compustat quarter end has no same-month CRSP session date.;
    %abort cancel;
%end;

data work.market_fq;
    set work.market_fq0;
    if n_link_permno=0 or n_price_permno ne n_link_permno then do;
        mcap_m=.;
        vol_endbasis=.;
        shares_end=.;
    end;
    if not missing(mcap_m) and mcap_m>0 then mv=log(mcap_m);
    else mv=.;
    if not missing(mcap_m) and mcap_m>0
       and not missing(shares_end) and shares_end>0
       and not missing(vol_endbasis) and n_incomplete_volume=0
       then turnover=vol_endbasis/shares_end;
    else turnover=.;
run;

data work.market_fq_us;
    set work.market_fq_us0;
    if n_link_permno=0 or n_price_permno ne n_link_permno then do;
        mcap_m=.;
        vol_endbasis=.;
        shares_end=.;
    end;
    if not missing(mcap_m) and mcap_m>0 then mv=log(mcap_m);
    else mv=.;
    if not missing(mcap_m) and mcap_m>0
       and not missing(shares_end) and shares_end>0
       and not missing(vol_endbasis) and n_incomplete_volume=0
       then turnover=vol_endbasis/shares_end;
    else turnover=.;
run;

proc sql;
    select year(intnx('qtr','01jan1960'd,f.qcal,'b')) as year,
           count(*) as target_firm_quarters,
           sum(missing(m.n_link_permno)) as no_any_primary_link,
           sum(not missing(m.n_link_permno) and m.n_price_permno=0)
             as all_links_without_price,
           sum(m.n_price_permno>0 and m.n_price_permno<m.n_link_permno)
             as partial_link_prices,
           sum(m.n_price_permno=m.n_link_permno and m.n_price_permno>0)
             as all_link_prices,
           sum(m.mcap_m>0) as positive_market_value,
           sum(m.mcap_m>0 and f.ceqq>0) as q_observed,
           sum(not missing(u.n_link_permno)) as us_common_primary_links,
           sum(u.n_price_permno=u.n_link_permno and u.n_price_permno>0)
             as us_all_links_priced,
           sum(u.mcap_m>0 and f.ceqq>0) as us_q_observed
    from work.fq_gics as f
    left join work.market_fq as m
      on f.gvkey_n=m.gvkey_n and f.datadate=m.datadate
    left join work.market_fq_us as u
      on f.gvkey_n=u.gvkey_n and f.datadate=u.datadate
    where f.qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                     and intck('qtr','01jan1960'd,'31dec2005'd)
    group by calculated year;
quit;

%put NOTE: Constructing I/B/E/S analyst-count measures.;
data work.ibes_raw;
    set ibes.statsum_epsus(keep=ticker cusip statpers fpi numest);
    if statpers<'01jan1995'd or statpers>'31jan2006'd then delete;
    if fpi ne '1' then delete;
    ticker=upcase(strip(ticker));
    cusip=upcase(strip(cusip));
    if missing(ticker) or missing(numest) or numest<0 then delete;
run;

proc sql;
    create table work.ibes_linked as
    select distinct s.ticker,s.cusip,s.statpers,s.numest,h.permno
    from work.ibes_raw as s
    inner join wrdsapps.ibcrsphist as h
      on s.ticker=upcase(strip(h.ticker))
     and (missing(h.sdate) or h.sdate<=s.statpers)
     and (missing(h.edate) or h.edate>=s.statpers)
     and (missing(s.cusip) or missing(h.ncusip)
          or s.cusip=upcase(strip(h.ncusip)));

    create table work.ibes_gvkey as
    select distinct b.ticker,b.statpers,b.numest,l.gvkey_n
    from work.ibes_linked as b
    inner join work.ccm_links as l
      on b.permno=l.permno
     and (missing(l.linkdt) or l.linkdt<=b.statpers)
     and (missing(l.linkenddt) or l.linkenddt>=b.statpers);

    create table work.ibes_fq_candidates as
    select f.gvkey_n,f.datadate,a.statpers,a.numest
    from work.fq_gics as f
    inner join work.ibes_gvkey as a
      on f.gvkey_n=a.gvkey_n
     and a.statpers>=f.qstart and a.statpers<=f.datadate
    where f.qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                     and intck('qtr','01jan1960'd,'31dec2005'd);

    create table work.ibes_fq as
    select gvkey_n,datadate,
           max(numest) as analysts_max,
           max(statpers) as latest_statpers
    from work.ibes_fq_candidates
    group by gvkey_n,datadate;

    create table work.ibes_fq_latest as
    select c.gvkey_n,c.datadate,max(c.numest) as analysts_latest
    from work.ibes_fq_candidates as c
    inner join work.ibes_fq as s
      on c.gvkey_n=s.gvkey_n and c.datadate=s.datadate
     and c.statpers=s.latest_statpers
    group by c.gvkey_n,c.datadate;
quit;

%put NOTE: Constructing SDC common-issue and IPO indicators.;
data work.sdc_issues;
    set sdc.wrds_ni_details(keep=master_deal_date cusip security ipo);
    if master_deal_date<'01jan1996'd or master_deal_date>'31jan2006'd then delete;
    length cusip6 $6;
    security=upcase(strip(security));
    cusip6=upcase(substrn(strip(cusip),1,6));
    issue_common=(index(security,'COMMON')>0 or index(security,'ORDINARY')>0);
    issue_ipo=(upcase(strip(ipo)) in ('YES','Y'));
    if not issue_common then delete;
    if missing(cusip6) then delete;
    keep master_deal_date cusip6 issue_common issue_ipo;
run;

proc sql;
    select count(*) as qualifying_sdc_rows,
           count(distinct cats(put(master_deal_date,yymmddn8.),':',cusip6))
             as distinct_date_cusip6,
           sum(issue_ipo=1) as ipo_rows
    from work.sdc_issues;

    create table work.sdc_linked0 as
    select distinct d.master_deal_date,d.cusip6,d.issue_common,d.issue_ipo,
           l.gvkey_n,l.permno
    from work.sdc_issues as d
    inner join work.crsp_names as n
      on d.cusip6=substrn(n.ncusip,1,6)
     and (missing(n.namedt) or n.namedt<=d.master_deal_date)
     and (missing(n.nameendt) or n.nameendt>=d.master_deal_date)
    inner join work.ccm_links as l
      on n.permno=l.permno
     and (missing(l.linkdt) or l.linkdt<=d.master_deal_date)
     and (missing(l.linkenddt) or l.linkenddt>=d.master_deal_date);

    create table work.sdc_cusip_map as
    select master_deal_date,cusip6,
           count(distinct permno) as n_permno,
           count(distinct gvkey_n) as n_gvkey,
           min(gvkey_n) as gvkey_n
    from work.sdc_linked0
    group by master_deal_date,cusip6;

    create table work.sdc_linked as
    select distinct m.gvkey_n,d.master_deal_date,d.issue_common,d.issue_ipo
    from work.sdc_linked0 as d
    inner join work.sdc_cusip_map as m
      on d.master_deal_date=m.master_deal_date and d.cusip6=m.cusip6
    where m.n_gvkey=1;

    create table work.issue_fq as
    select f.gvkey_n,f.datadate,
           max(s.issue_common) as equity_issue,
           max(s.issue_ipo) as equity_ipo
    from work.fq_gics as f
    left join work.sdc_linked as s
      on f.gvkey_n=s.gvkey_n
     and s.master_deal_date>=f.qstart
     and s.master_deal_date<=f.datadate
    where f.qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                     and intck('qtr','01jan1960'd,'31dec2005'd)
    group by f.gvkey_n,f.datadate;

    select count(*) as date_cusip6_maps,
           sum(n_gvkey=1) as unique_gvkey_maps,
           sum(n_gvkey>1) as ambiguous_gvkey_maps
    from work.sdc_cusip_map;

    select count(*) as linked_issue_rows,
           count(distinct gvkey_n) as linked_issue_firms
    from work.sdc_linked;

    select count(*) as firm_quarters,
           sum(equity_issue=1) as common_issue_firm_quarters,
           sum(equity_ipo=1) as ipo_firm_quarters
    from work.issue_fq;
quit;

%put NOTE: Constructing RiskMetrics annual board independence.;
proc sql;
    create table work.risk_link_candidates as
    select distinct upcase(strip(r.cusip)) as cusip6 length=6,
           r.legacy_director_id,r.meetingdate,
           upcase(strip(r.classification)) as classification length=1,
           l.gvkey_n
    from risk.directors as r
    inner join work.crsp_names as n
      on upcase(strip(r.cusip))=substrn(n.ncusip,1,6)
     and (missing(n.namedt) or n.namedt<=r.meetingdate)
     and (missing(n.nameendt) or n.nameendt>=r.meetingdate)
    inner join work.ccm_links as l
      on n.permno=l.permno
     and (missing(l.linkdt) or l.linkdt<=r.meetingdate)
     and (missing(l.linkenddt) or l.linkenddt>=r.meetingdate)
    where r.meetingdate between '01jan1996'd and '31dec2005'd
      and not missing(r.legacy_director_id);

    create table work.risk_link_map as
    select cusip6,legacy_director_id,meetingdate,
           count(distinct gvkey_n) as n_gvkey,
           min(gvkey_n) as gvkey_n
    from work.risk_link_candidates
    group by cusip6,legacy_director_id,meetingdate;

    create table work.risk_linked0 as
    select distinct m.gvkey_n,c.cusip6,c.legacy_director_id,c.meetingdate,
           c.classification
    from work.risk_link_candidates as c
    inner join work.risk_link_map as m
      on c.cusip6=m.cusip6
     and c.legacy_director_id=m.legacy_director_id
     and c.meetingdate=m.meetingdate
    where m.n_gvkey=1;

    select count(*) as risk_candidate_rows,
           count(distinct cusip6) as risk_candidate_cusip6,
           count(distinct gvkey_n) as risk_candidate_firms
    from work.risk_link_candidates;

    select count(*) as risk_resolved_director_meetings,
           count(distinct gvkey_n) as risk_resolved_firms
    from work.risk_linked0;

    create table work.risk_latest_date as
    select gvkey_n,year(meetingdate) as meeting_year,
           max(meetingdate) as meetingdate
    from work.risk_linked0
    group by gvkey_n,calculated meeting_year;

    create table work.risk_latest as
    select distinct r.gvkey_n,year(r.meetingdate) as meeting_year,
           r.meetingdate,r.legacy_director_id,r.classification
    from work.risk_linked0 as r
    inner join work.risk_latest_date as d
      on r.gvkey_n=d.gvkey_n and r.meetingdate=d.meetingdate;

    create table work.risk_director as
    select gvkey_n,meeting_year,legacy_director_id,
           count(distinct classification) as n_class,
           sum(missing(classification)) as n_missing_class,
           max(classification) as classification length=1
    from work.risk_latest
    group by gvkey_n,meeting_year,legacy_director_id;

    create table work.board_fy0 as
    select gvkey_n,meeting_year,
           sum(classification='I' and n_class=1) as n_independent,
           sum(not missing(classification) and n_class=1) as n_classified,
           sum(n_class ne 1 or missing(classification)
               or n_missing_class>0) as n_unknown
    from work.risk_director
    group by gvkey_n,meeting_year;
quit;

data work.board_fy;
    set work.board_fy0;
    if n_unknown=0 and n_classified>0
       then board_pct=100*n_independent/n_classified;
    else board_pct=.;
run;

%put NOTE: Restricting 13F holdings to the 40 target quarter ends.;
data work.qends;
    do qend='31mar1996'd to '31dec2005'd by 1;
        if qend=intnx('qtr',qend,0,'e') then do;
            qcal=intck('qtr','01jan1960'd,qend);
            output;
            qend=intnx('qtr',qend,1,'e')-1;
        end;
    end;
    format qend yymmdd10. qcal yyq6.;
    stop;
run;

proc sql;
    create table work.qend_crsp as
    select q.qcal,q.qend,max(d.date) as trade_date,
           count(d.date) as n_market_dates
    from work.qends as q
    left join (select distinct date from work.msf) as d
      on d.date>=intnx('month',q.qend,0,'b') and d.date<=q.qend
    group by q.qcal,q.qend;
quit;

proc sql noprint;
    select count(*),
           sum(missing(trade_date) or n_market_dates ne 1
               or intnx('month',trade_date,0,'b') ne intnx('month',qend,0,'b'))
      into :n_qend_dates trimmed,:n_bad_qend_dates trimmed
    from work.qend_crsp;
quit;
%put NOTE: CRSP quarter-end session map has &n_qend_dates quarters and &n_bad_qend_dates invalid mappings.;
%if &n_qend_dates ne 40 or &n_bad_qend_dates ne 0 %then %do;
    %put ERROR: Quarter-end CRSP mapping is missing, duplicated, or outside the quarter-end month.;
    %abort cancel;
%end;

data work.tfn_raw;
    set tfn.s34(keep=rdate fdate mgrno cusip shares
                where=(rdate>='31mar1996'd and rdate<='31dec2005'd));
    if rdate ne intnx('qtr',rdate,0,'e') then delete;
    if missing(fdate) or missing(mgrno) or missing(cusip)
       or missing(shares) or shares<=0 then delete;
    cusip=upcase(strip(cusip));
    keep rdate fdate mgrno cusip shares;
run;

proc sql;
    create table work.tfn_fdate_crsp as
    select h.fdate,max(d.date) as trade_date,
           count(d.date) as n_market_dates
    from (select distinct fdate from work.tfn_raw) as h
    left join (select distinct date from work.msf) as d
      on d.date>=intnx('month',h.fdate,0,'b') and d.date<=h.fdate
    group by h.fdate;

    select count(*),
           sum(missing(trade_date) or n_market_dates ne 1
               or intnx('month',trade_date,0,'b') ne intnx('month',fdate,0,'b'))
      into :n_fdate_dates trimmed,:n_bad_fdate_dates trimmed
    from work.tfn_fdate_crsp;

    create table work.tfn_vintage as
    select rdate,mgrno,min(fdate) as fdate_first,
           max(fdate) as fdate_last
    from work.tfn_raw
    group by rdate,mgrno;

    create table work.tfn_first as
    select r.rdate,r.fdate,r.mgrno,r.cusip,sum(r.shares) as shares
    from work.tfn_raw as r
    inner join work.tfn_vintage as v
      on r.rdate=v.rdate and r.mgrno=v.mgrno
     and r.fdate=v.fdate_first
    group by r.rdate,r.fdate,r.mgrno,r.cusip;

    create table work.tfn_last as
    select r.rdate,r.fdate,r.mgrno,r.cusip,sum(r.shares) as shares
    from work.tfn_raw as r
    inner join work.tfn_vintage as v
      on r.rdate=v.rdate and r.mgrno=v.mgrno
     and r.fdate=v.fdate_last
    group by r.rdate,r.fdate,r.mgrno,r.cusip;

    create table work.tfn_map_input as
    select distinct rdate,cusip from work.tfn_first
    union
    select distinct rdate,cusip from work.tfn_last;

    create table work.tfn_cusip_map0 as
    select distinct h.rdate,h.cusip,l.gvkey_n,l.permno
    from work.tfn_map_input as h
    inner join work.qend_crsp as q
      on h.rdate=q.qend
    inner join work.crsp_names as n
      on h.cusip=n.ncusip
     and (missing(n.namedt) or n.namedt<=q.trade_date)
     and (missing(n.nameendt) or n.nameendt>=q.trade_date)
     and n.shrcd in (10,11) and n.exchcd in (1,2,3)
    inner join work.ccm_links as l
      on n.permno=l.permno
     and (missing(l.linkdt) or l.linkdt<=q.trade_date)
     and (missing(l.linkenddt) or l.linkenddt>=q.trade_date);

    create table work.tfn_cusip_map as
    select rdate,cusip,count(distinct permno) as n_permno,
           count(distinct gvkey_n) as n_gvkey,
           min(gvkey_n) as gvkey_n,
           min(permno) as permno
    from work.tfn_cusip_map0
    group by rdate,cusip;
quit;

proc sql;
    create table work.tfn_first_link as
    select h.rdate,h.fdate,h.mgrno,h.cusip,h.shares,m.gvkey_n,m.permno
    from work.tfn_first as h
    inner join work.tfn_cusip_map as m
      on h.rdate=m.rdate and h.cusip=m.cusip
    where m.n_permno=1 and m.n_gvkey=1;

    create table work.tfn_last_link as
    select h.rdate,h.fdate,h.mgrno,h.cusip,h.shares,m.gvkey_n,m.permno
    from work.tfn_last as h
    inner join work.tfn_cusip_map as m
      on h.rdate=m.rdate and h.cusip=m.cusip
    where m.n_permno=1 and m.n_gvkey=1;

    create table work.tfn_first_adj0 as
    select h.gvkey_n,h.rdate,
           count(*) as n_holdings,
           sum(not missing(m.cfacshr) and m.cfacshr>0) as n_factor,
           sum(case when not missing(m.cfacshr) and m.cfacshr>0
                    then h.shares*m.cfacshr else . end) as inst_shares_adj
    from work.tfn_first_link as h
    left join work.tfn_fdate_crsp as d
      on h.fdate=d.fdate and d.n_market_dates=1
    left join work.msf as m
      on h.permno=m.permno and d.trade_date=m.date
    group by h.gvkey_n,h.rdate;

    create table work.tfn_last_adj0 as
    select h.gvkey_n,h.rdate,
           count(*) as n_holdings,
           sum(not missing(m.cfacshr) and m.cfacshr>0) as n_factor,
           sum(case when not missing(m.cfacshr) and m.cfacshr>0
                    then h.shares*m.cfacshr else . end) as inst_shares_adj
    from work.tfn_last_link as h
    left join work.tfn_fdate_crsp as d
      on h.fdate=d.fdate and d.n_market_dates=1
    left join work.msf as m
      on h.permno=m.permno and d.trade_date=m.date
    group by h.gvkey_n,h.rdate;
quit;

data work.tfn_first_adj;
    set work.tfn_first_adj0;
    if n_factor ne n_holdings then inst_shares_adj=.;
run;

data work.tfn_last_adj;
    set work.tfn_last_adj0;
    if n_factor ne n_holdings then inst_shares_adj=.;
run;

%put NOTE: CRSP FDATE session map has &n_fdate_dates FDATE values and &n_bad_fdate_dates invalid mappings.;
%if &n_bad_fdate_dates ne 0 %then %do;
    %put ERROR: S34 FDATE CRSP mapping is missing, duplicated, or outside the FDATE month.;
    %abort cancel;
%end;

proc sql;
    create table work.qend_perm0 as
    select distinct q.qcal,q.qend,q.trade_date,l.gvkey_n,l.permno
    from work.qend_crsp as q
    inner join work.ccm_links as l
      on (missing(l.linkdt) or l.linkdt<=q.trade_date)
     and (missing(l.linkenddt) or l.linkenddt>=q.trade_date)
    inner join work.crsp_names as n
      on l.permno=n.permno
     and (missing(n.namedt) or n.namedt<=q.trade_date)
     and (missing(n.nameendt) or n.nameendt>=q.trade_date)
     and n.shrcd in (10,11) and n.exchcd in (1,2,3);

    create table work.qend_perm_conflict as
    select qcal,permno,count(distinct gvkey_n) as n_gvkey
    from work.qend_perm0
    group by qcal,permno
    having calculated n_gvkey>1;

    create table work.qend_bad_firm as
    select distinct p.gvkey_n,p.qcal
    from work.qend_perm0 as p
    inner join work.qend_perm_conflict as c
      on p.qcal=c.qcal and p.permno=c.permno;

    create table work.qend_perm as
    select p.*
    from work.qend_perm0 as p
    left join work.qend_bad_firm as b
      on p.gvkey_n=b.gvkey_n and p.qcal=b.qcal
    where missing(b.gvkey_n);

    create table work.qend_shares0 as
    select p.gvkey_n,p.qcal,p.qend,p.permno,
           m.shrout*1000*m.cfacshr as shares_adj
    from work.qend_perm as p
    left join work.msf as m
      on p.permno=m.permno and p.trade_date=m.date;

    create table work.qend_shares_dupes as
    select gvkey_n,qcal,permno,count(*) as n_rows
    from work.qend_shares0
    group by gvkey_n,qcal,permno
    having calculated n_rows>1;

    create table work.qend_shares as
    select gvkey_n,qcal,
           count(distinct permno) as n_link_permno,
           count(shares_adj) as n_shares_permno,
           sum(shares_adj) as total_shares_adj
    from work.qend_shares0
    group by gvkey_n,qcal;

    create table work.io_first as
    select h.gvkey_n,q.qcal,
           h.inst_shares_adj/s.total_shares_adj as io
    from work.tfn_first_adj as h
    inner join work.qends as q on h.rdate=q.qend
    inner join work.qend_shares as s
      on h.gvkey_n=s.gvkey_n and q.qcal=s.qcal
    where s.n_link_permno=s.n_shares_permno
      and s.total_shares_adj>0;

    create table work.io_last as
    select h.gvkey_n,q.qcal,
           h.inst_shares_adj/s.total_shares_adj as io
    from work.tfn_last_adj as h
    inner join work.qends as q on h.rdate=q.qend
    inner join work.qend_shares as s
      on h.gvkey_n=s.gvkey_n and q.qcal=s.qcal
    where s.n_link_permno=s.n_shares_permno
      and s.total_shares_adj>0;
quit;

proc sql noprint;
    select count(*) into :n_qend_perm_conflicts trimmed
    from work.qend_perm_conflict;
    select count(*) into :n_qend_bad_firms trimmed
    from work.qend_bad_firm;
    select count(*) into :n_qend_share_dupes trimmed
    from work.qend_shares_dupes;
quit;
%put NOTE: Quarter-end CRSP mapping excluded &n_qend_bad_firms GVKEY-quarter groups with PERMNO collisions. &n_qend_perm_conflicts conflicting PERMNO-quarter keys and &n_qend_share_dupes duplicate denominator-class keys remain.;
%if &n_qend_share_dupes ne 0 %then %do;
    %put ERROR: Quarter-end CRSP denominator contains duplicate GVKEY-quarter-PERMNO rows.;
    %abort cancel;
%end;

%put NOTE: Forming firm-quarter outcomes, industry-quarter controls, and winsorized model sample.;
proc sql;
    create table work.fq_target0 as
    select f.gvkey_n,f.datadate,f.fyearq,f.fqtr,f.saleq,f.saleq_lag,
           f.saleq_lag_date,f.saleq_lag_curcdq,f.saleq_lag_days,
           f.curcdq,f.sale_currency_ok,f.ceqq,f.ceqq_usd,f.q_fx_source,
           f.fxdate,f.dexcaus,
           f.sale_growth,f.sale_growth_all,f.qstart,f.qcal,f.calyear,
           f.ggroup,f.gics_dated_ok,f.gics_pre,
           m.mcap_m,m.mv,m.turnover,
           us.mcap_m as mcap_us,us.mv as mv_us,us.turnover as turnover_us,
           a.analysts_max,al.analysts_latest,
           s.equity_issue,s.equity_ipo,
           b.board_pct,
           i.io as io_first,
           il.io as io_last
    from work.fq_gics as f
    left join work.market_fq as m
      on f.gvkey_n=m.gvkey_n and f.datadate=m.datadate
    left join work.market_fq_us as us
      on f.gvkey_n=us.gvkey_n and f.datadate=us.datadate
    left join work.ibes_fq as a
      on f.gvkey_n=a.gvkey_n and f.datadate=a.datadate
    left join work.ibes_fq_latest as al
      on f.gvkey_n=al.gvkey_n and f.datadate=al.datadate
    left join work.issue_fq as s
      on f.gvkey_n=s.gvkey_n and f.datadate=s.datadate
    left join work.board_fy as b
      on f.gvkey_n=b.gvkey_n and f.calyear=b.meeting_year
    left join work.io_first as i
      on f.gvkey_n=i.gvkey_n and f.qcal=i.qcal
    left join work.io_last as il
      on f.gvkey_n=il.gvkey_n and f.qcal=il.qcal
    where f.qcal between intck('qtr','01jan1960'd,'01jan1996'd)
                     and intck('qtr','01jan1960'd,'31dec2005'd)
      and not missing(f.ggroup);

    create table work.fq_events as
    select f.gvkey_n,f.datadate,f.qcal,f.ggroup,
           max(e.irregularity=1) as has_intentional,
           max(e.irregularity=0) as has_error
    from work.fq_target0 as f
    left join work.event_intervals as e
      on f.gvkey_n=e.gvkey_n
     and f.datadate>=e.period_start
     and f.datadate<=e.period_end
    group by f.gvkey_n,f.datadate,f.qcal,f.ggroup;

    create table work.fq_bias as
    select f.*,
           case when u.gvkey_n is not null then .
                when e.has_intentional=1 and e.has_error=1 then .
                when e.has_intentional=1 then 1
                else 0 end as bias,
           case when e.has_intentional=1 and e.has_error=1 then 1
                else 0 end as mixed_period
    from work.fq_target0 as f
    left join work.fq_events as e
      on f.gvkey_n=e.gvkey_n and f.datadate=e.datadate
    left join work.unknown_gvkeys as u
      on f.gvkey_n=u.gvkey_n;

    create table work.indfirm as
    select distinct gvkey_n,ggroup,qcal
    from work.fq_target0;

    create table work.ind_nfirms as
    select ggroup,qcal,count(distinct gvkey_n) as n_firms
    from work.indfirm
    group by ggroup,qcal;

    create table work.ind_errors0 as
    select distinct e.gvkey_n,f.ggroup,f.qcal
    from work.event_intervals as e
    inner join work.fq_target0 as f
      on e.gvkey_n=f.gvkey_n
     and f.datadate>=e.period_start
     and f.datadate<=e.period_end
    where e.irregularity=0;

    create table work.ind_errors as
    select ggroup,qcal,count(distinct gvkey_n) as n_error
    from work.ind_errors0
    group by ggroup,qcal;

    create table work.board_group as
    select distinct f.gvkey_n,f.ggroup,f.qcal,f.board_pct
    from work.fq_target0 as f
    where not missing(f.board_pct);

    create table work.ind_board as
    select ggroup,qcal,mean(board_pct) as ind_board,
           count(distinct gvkey_n) as board_firms
    from work.board_group
    group by ggroup,qcal;

    create table work.io_group_first0 as
    select distinct f.gvkey_n,f.ggroup,f.qcal,f.io_first
    from work.fq_target0 as f
    where not missing(f.io_first);

    create table work.ind_io_first as
    select ggroup,qcal,mean(io_first) as io_first,
           count(distinct gvkey_n) as io_firms
    from work.io_group_first0
    group by ggroup,qcal;

    create table work.io_group_last0 as
    select distinct f.gvkey_n,f.ggroup,f.qcal,f.io_last
    from work.fq_target0 as f
    where not missing(f.io_last);

    create table work.ind_io_last as
    select ggroup,qcal,mean(io_last) as io_last,
           count(distinct gvkey_n) as io_firms_last
    from work.io_group_last0
    group by ggroup,qcal;
quit;

data work.bankruptcy_events;
    set compco.company(keep=gvkey dlrsn dldte);
    if strip(dlrsn) ne '02' or missing(dldte) then delete;
    if dldte<'01jan1996'd or dldte>'31dec2005'd then delete;
    gvkey_n=input(gvkey,best32.);
    qcal=intck('qtr','01jan1960'd,dldte);
    format dldte yymmdd10. qcal yyq6.;
    keep gvkey_n dldte qcal;
run;

proc sql;
    create table work.bank_group0 as
    select distinct b.gvkey_n,b.qcal,g.ggroup
    from work.bankruptcy_events as b
    inner join work.gics_raw as g
      on b.gvkey_n=g.gvkey_n
     and (missing(g.indfrom) or g.indfrom<=b.dldte)
     and (missing(g.indthru) or g.indthru>=b.dldte);

    create table work.bank_group_pre as
    select distinct b.gvkey_n,b.qcal,e.first_group as ggroup
    from work.bankruptcy_events as b
    inner join work.gics_earliest as e
      on b.gvkey_n=e.gvkey_n
    where not missing(e.first_from) and b.dldte<e.first_from
      and e.n_first_group=1
      and not exists
          (select * from work.bank_group0 as x
           where x.gvkey_n=b.gvkey_n and x.qcal=b.qcal);

    create table work.bank_group_all as
    select gvkey_n,qcal,ggroup from work.bank_group0
    union
    select gvkey_n,qcal,ggroup from work.bank_group_pre;

    create table work.bank_group as
    select gvkey_n,qcal,
           count(distinct ggroup) as n_group,
           min(ggroup) as ggroup length=4
    from work.bank_group_all
    group by gvkey_n,qcal;

    create table work.bank_counts as
    select ggroup,qcal,count(distinct gvkey_n) as n_bankruptcy
    from work.bank_group
    where n_group=1
    group by ggroup,qcal;

    create table work.bank_prevdate as
    select b.gvkey_n,b.dldte,max(f.datadate) as prev_date
    from work.bankruptcy_events as b
    inner join work.fq_target0 as f
      on b.gvkey_n=f.gvkey_n and f.datadate<b.dldte
    group by b.gvkey_n,b.dldte;

    create table work.bank_prev_group0 as
    select distinct b.gvkey_n,f.qcal,f.ggroup
    from work.bank_prevdate as b
    inner join work.fq_target0 as f
      on b.gvkey_n=f.gvkey_n and b.prev_date=f.datadate;

    create table work.bank_prev_group as
    select gvkey_n,qcal,count(distinct ggroup) as n_group,
           min(ggroup) as ggroup length=4
    from work.bank_prev_group0
    group by gvkey_n,qcal;

    create table work.bank_prev_counts as
    select ggroup,qcal,count(distinct gvkey_n) as n_bankruptcy_prev
    from work.bank_prev_group
    where n_group=1
    group by ggroup,qcal;

    create table work.industry_controls0 as
    select n.ggroup,n.qcal,n.n_firms,
           coalesce(e.n_error,0) as n_error,
           coalesce(b.n_bankruptcy,0) as n_bankruptcy,
           coalesce(bp.n_bankruptcy_prev,0) as n_bankruptcy_prev,
           d.ind_board,d.board_firms,
           i.io_first,i.io_firms,il.io_last,il.io_firms_last
    from work.ind_nfirms as n
    left join work.ind_errors as e
      on n.ggroup=e.ggroup and n.qcal=e.qcal
    left join work.bank_counts as b
      on n.ggroup=b.ggroup and n.qcal=b.qcal
    left join work.bank_prev_counts as bp
      on n.ggroup=bp.ggroup and n.qcal=bp.qcal
    left join work.ind_board as d
      on n.ggroup=d.ggroup and n.qcal=d.qcal
    left join work.ind_io_first as i
      on n.ggroup=i.ggroup and n.qcal=i.qcal
    left join work.ind_io_last as il
      on n.ggroup=il.ggroup and n.qcal=il.qcal;
quit;

data work.industry_controls;
    set work.industry_controls0;
    n_firms_k=n_firms/1000;
    if n_firms>0 then error_pct=100*n_error/n_firms;
    else error_pct=.;
    if not missing(n_bankruptcy) and n_firms>0
       then bankruptcy_pct=100*n_bankruptcy/n_firms;
    else bankruptcy_pct=.;
    if not missing(n_bankruptcy_prev) and n_firms>0
       then bankruptcy_prev_pct=100*n_bankruptcy_prev/n_firms;
    else bankruptcy_prev_pct=.;
    format qcal yyq6.;
run;

proc sql;
    create table work.model_raw as
    select f.gvkey_n,f.datadate,f.qcal,f.ggroup,f.gics_dated_ok,f.gics_pre,
           b.bias,b.mixed_period,
           f.sale_growth,f.curcdq,f.saleq_lag_curcdq,
           f.sale_currency_ok,f.saleq_lag_days,f.q_fx_source,
           f.ceqq,f.ceqq_usd,f.fxdate,f.dexcaus,
           f.sale_growth_all,
           case when f.mcap_m>0 and f.ceqq_usd>0
                then f.mcap_m/f.ceqq_usd else . end as q,
           case when f.mcap_m>0 and not missing(f.ceqq_usd)
                     and f.ceqq_usd ne 0
                then f.mcap_m/f.ceqq_usd else . end as q_all,
           case when f.mcap_us>0 and f.ceqq_usd>0
                then f.mcap_us/f.ceqq_usd else . end as q_us,
           case when f.mcap_m>0 and f.ceqq_usd>0 and f.ceqq>0
                then f.mcap_m/f.ceqq else . end as q_untranslated,
           f.mcap_m,f.mv,f.turnover,
           f.mcap_us,f.mv_us,f.turnover_us,
           coalesce(f.analysts_max,0) as n_analysts,
           coalesce(f.analysts_latest,0) as n_analysts_alt,
           coalesce(f.equity_issue,0) as equity_issue,
           coalesce(f.equity_ipo,0) as equity_ipo,
           g.error_pct,g.n_firms_k,g.bankruptcy_pct,
           g.bankruptcy_prev_pct,g.ind_board,g.io_first as io,
           g.io_last as io_latest,
           g.n_firms,g.n_error,g.n_bankruptcy,
           g.board_firms,g.io_firms,g.io_firms_last
    from work.fq_target0 as f
    inner join work.fq_bias as b
      on f.gvkey_n=b.gvkey_n and f.datadate=b.datadate
    left join work.industry_controls as g
      on f.ggroup=g.ggroup and f.qcal=g.qcal;
quit;

proc means data=work.model_raw noprint;
    var sale_growth sale_growth_all q q_all q_us q_untranslated
        mv mv_us n_analysts turnover turnover_us;
    output out=work.firm_cut
        p1=sg_p1 sga_p1 q_p1 qa_p1 qus_p1 qun_p1 mv_p1 mvus_p1 na_p1
           to_p1 tous_p1
        p99=sg_p99 sga_p99 q_p99 qa_p99 qus_p99 qun_p99 mv_p99 mvus_p99
            na_p99 to_p99 tous_p99;
run;

proc means data=work.industry_controls noprint;
    var error_pct n_firms_k ind_board io_first;
    output out=work.group_cut
        p1=er_p1 nf_p1 ib_p1 io_p1
        p99=er_p99 nf_p99 ib_p99 io_p99;
run;

data work.winsor_cut;
    merge work.firm_cut work.group_cut;
    drop _TYPE_ _FREQ_;
run;

data work.model_winsor;
    if _n_=1 then set work.winsor_cut;
    set work.model_raw;
    if not missing(sale_growth) then do;
        if sale_growth<sg_p1 then sale_growth=sg_p1;
        if sale_growth>sg_p99 then sale_growth=sg_p99;
    end;
    if not missing(sale_growth_all) then do;
        if sale_growth_all<sga_p1 then sale_growth_all=sga_p1;
        if sale_growth_all>sga_p99 then sale_growth_all=sga_p99;
    end;
    if not missing(q) then do;
        if q<q_p1 then q=q_p1;
        if q>q_p99 then q=q_p99;
    end;
    if not missing(q_all) then do;
        if q_all<qa_p1 then q_all=qa_p1;
        if q_all>qa_p99 then q_all=qa_p99;
    end;
    if not missing(q_us) then do;
        if q_us<qus_p1 then q_us=qus_p1;
        if q_us>qus_p99 then q_us=qus_p99;
    end;
    if not missing(q_untranslated) then do;
        if q_untranslated<qun_p1 then q_untranslated=qun_p1;
        if q_untranslated>qun_p99 then q_untranslated=qun_p99;
    end;
    if not missing(mv) then do;
        if mv<mv_p1 then mv=mv_p1;
        if mv>mv_p99 then mv=mv_p99;
    end;
    if not missing(mv_us) then do;
        if mv_us<mvus_p1 then mv_us=mvus_p1;
        if mv_us>mvus_p99 then mv_us=mvus_p99;
    end;
    if not missing(n_analysts) then do;
        if n_analysts<na_p1 then n_analysts=na_p1;
        if n_analysts>na_p99 then n_analysts=na_p99;
    end;
    if not missing(turnover) then do;
        if turnover<to_p1 then turnover=to_p1;
        if turnover>to_p99 then turnover=to_p99;
    end;
    if not missing(turnover_us) then do;
        if turnover_us<tous_p1 then turnover_us=tous_p1;
        if turnover_us>tous_p99 then turnover_us=tous_p99;
    end;
    if not missing(error_pct) then do;
        if error_pct<er_p1 then error_pct=er_p1;
        if error_pct>er_p99 then error_pct=er_p99;
    end;
    if not missing(n_firms_k) then do;
        if n_firms_k<nf_p1 then n_firms_k=nf_p1;
        if n_firms_k>nf_p99 then n_firms_k=nf_p99;
    end;
    if not missing(ind_board) then do;
        if ind_board<ib_p1 then ind_board=ib_p1;
        if ind_board>ib_p99 then ind_board=ib_p99;
    end;
    if not missing(io) then do;
        if io<io_p1 then io=io_p1;
        if io>io_p99 then io=io_p99;
    end;
    error_sq=error_pct*error_pct;
    equity_issue_alt=equity_ipo;
    io_alt=io_latest;
    if not missing(bankruptcy_prev_pct) then
        bankruptcy_alt=bankruptcy_prev_pct;
    else bankruptcy_alt=.;
    if not missing(bias) and not missing(error_pct) and not missing(error_sq)
       and not missing(sale_growth) and not missing(q) and not missing(mv)
       and not missing(n_analysts) and not missing(equity_issue)
       and not missing(turnover) and not missing(n_firms_k)
       and not missing(bankruptcy_pct) and not missing(ind_board)
       and not missing(io) and not missing(ggroup) and not missing(qcal)
       then complete_primary=1;
    else complete_primary=0;
    if not missing(bias) and not missing(error_pct) and not missing(error_sq)
       and not missing(sale_growth_all) and not missing(q_all) and not missing(mv)
       and not missing(n_analysts) and not missing(equity_issue)
       and not missing(turnover) and not missing(n_firms_k)
       and not missing(bankruptcy_pct) and not missing(ind_board)
       and not missing(io) and not missing(ggroup) and not missing(qcal)
       then complete_nonzero_den=1;
    else complete_nonzero_den=0;
    if not missing(bias) and not missing(error_pct) and not missing(error_sq)
       and not missing(sale_growth) and not missing(q_us) and not missing(mv_us)
       and not missing(n_analysts) and not missing(equity_issue)
       and not missing(turnover_us) and not missing(n_firms_k)
       and not missing(bankruptcy_pct) and not missing(ind_board)
       and not missing(io) and not missing(ggroup) and not missing(qcal)
       then complete_primary_us=1;
    else complete_primary_us=0;
    if complete_primary=1 and curcdq='USD'
       and saleq_lag_curcdq='USD' then complete_usd_pair=1;
    else complete_usd_pair=0;
run;

data work.q_rank_source;
    set work.model_winsor;
    if complete_primary=1;
    keep curcdq q q_untranslated;
run;

proc rank data=work.q_rank_source out=work.q_ranks groups=10;
    var q q_untranslated;
    ranks q_corrected_decile q_untranslated_decile;
run;

proc sql;
    create table work.q_rank_counts as
    select curcdq,count(*) as complete_rows,
           sum(q_corrected_decile ne q_untranslated_decile) as changed_deciles,
           mean(q_corrected_decile ne q_untranslated_decile)
             as share_changed_deciles,
           mean(abs(q_corrected_decile-q_untranslated_decile))
             as mean_abs_decile_shift,
           max(abs(q_corrected_decile-q_untranslated_decile))
             as max_abs_decile_shift
    from work.q_ranks
    group by curcdq;
quit;

title 'Same-sample Q decile changes after CAD translation';
proc print data=work.q_rank_counts noobs; run;
title;

data out.main_firm_quarters;
    set work.model_winsor;
    industry=input(ggroup,best32.);
    if missing(industry) then delete;
    label bias="Reporting bias indicator"
          error_pct="Industry error rate (percentage points)"
          error_sq="Industry error rate squared"
          sale_growth="Sales growth"
          sale_growth_all="Sales growth, nonzero denominator"
          q="Tobin Q proxy"
          q_all="Tobin Q, nonzero book equity"
          q_untranslated="Untranslated Q diagnostic"
          mv="Log market value"
          n_analysts="Number of analysts"
          equity_issue="Equity issue indicator"
          turnover="Quarterly stock turnover"
          n_firms_k="Industry firm count (thousands)"
          bankruptcy_pct="Industry bankruptcy percentage"
          ind_board="Industry board independence (percentage points)"
          io="Industry institutional ownership"
          qcal="Calendar quarter"
          industry="GICS industry group";
    format datadate yymmdd10. qcal yyq6.;
run;

proc sort data=out.main_firm_quarters;
    by gvkey_n datadate;
run;

proc sql;
    create table work.year_counts as
    select year(intnx('qtr','01jan1960'd,qcal,'b')) as year,
           count(*) as firm_quarters,
           sum(complete_primary=1) as complete_primary,
           sum(complete_nonzero_den=1) as complete_nonzero_den,
           sum(complete_primary_us=1) as complete_primary_us,
           sum(complete_usd_pair=1) as complete_usd_pair,
           sum(complete_primary=1 and gics_dated_ok=1) as strict_gics,
           sum(complete_primary=1 and not missing(bankruptcy_alt)) as bank_alt,
           sum(complete_primary=1 and not missing(equity_issue_alt)) as issue_alt,
           sum(complete_primary=1 and not missing(io_alt)) as io_alt,
           sum(complete_primary=1 and not missing(n_analysts_alt)) as analyst_alt,
           sum(missing(industry)) as missing_industry,
           sum(missing(qcal)) as missing_quarter
    from out.main_firm_quarters
    group by calculated year;

    create table work.sample_counts as
    select count(*) as population_rows,
           count(distinct gvkey_n) as firms,
           count(distinct qcal) as calendar_quarters,
           sum(complete_primary=1) as complete_rows,
           sum(complete_nonzero_den=1) as nonzero_denominator_rows,
           sum(complete_primary_us=1) as canonical_us_filter_rows,
           sum(complete_usd_pair=1) as usd_currency_pair_rows,
           sum(complete_primary=1 and curcdq='CAD'
               and saleq_lag_curcdq='CAD') as cad_currency_pair_rows,
           sum(complete_primary=1 and bias=1) as intentional_rows,
           sum(complete_primary=1 and bias=0) as control_rows,
           sum(mixed_period=1) as mixed_period_rows,
           sum(gics_pre=1) as gics_fallback_rows,
           sum(complete_primary=1 and gics_dated_ok=1) as strict_gics_rows,
           sum(complete_primary=1 and not missing(bankruptcy_alt)) as bank_alt_rows,
           sum(complete_primary=1 and not missing(equity_issue_alt)) as issue_alt_rows,
           sum(complete_primary=1 and not missing(io_alt)) as io_alt_rows,
           sum(complete_primary=1 and not missing(n_analysts_alt)) as analyst_alt_rows
    from out.main_firm_quarters;

    create table work.variable_attrition as
    select count(*) as population_rows,
           sum(missing(bias)) as missing_bias,
           sum(missing(error_pct)) as missing_error_pct,
           sum(missing(sale_growth)) as missing_sales_growth,
           sum(missing(sale_growth_all)) as missing_sales_growth_nonzero_den,
           sum(missing(q)) as missing_q,
           sum(missing(q_untranslated)) as missing_untranslated_q,
           sum(missing(curcdq)) as missing_current_currency,
           sum(missing(saleq_lag_curcdq)) as missing_selected_lag_currency,
           sum(not missing(curcdq) and not missing(saleq_lag_curcdq)
               and curcdq ne saleq_lag_curcdq) as currency_switch_pairs,
           sum(sale_currency_ok=1) as same_currency_sales_pairs,
           sum(q_fx_source=1) as cad_comp_rate_rows,
           sum(q_fx_source=2) as cad_fed_fallback_rows,
           sum(q_fx_source=3) as cad_untranslated_rows,
           sum(not missing(curcdq) and curcdq not in ('USD','CAD'))
             as unsupported_current_currency,
           sum(complete_usd_pair=1) as usd_pair_complete_rows,
           sum(missing(q_all)) as missing_q_nonzero_book,
           sum(missing(mv)) as missing_market_value,
           sum(missing(turnover)) as missing_turnover,
           sum(missing(ind_board)) as missing_board,
           sum(missing(io)) as missing_io,
           sum(complete_primary=1) as complete_rows
    from work.model_winsor;

    create table work.currency_final_counts as
    select year(intnx('qtr','01jan1960'd,qcal,'b')) as year,
           curcdq,saleq_lag_curcdq,q_fx_source,count(*) as candidate_rows,
           sum(sale_currency_ok=1) as comparable_sales_pairs,
           sum(complete_primary=1) as primary_complete_rows,
           sum(complete_usd_pair=1) as usd_pair_complete_rows,
           sum(complete_primary_us=1) as canonical_crsp_complete_rows,
           sum(q_fx_source=2 and
               (missing(fxdate) or fxdate>datadate
                or intnx('month',fxdate,0,'b') ne
                   intnx('month',datadate,0,'b')))
             as bad_fed_fallback_dates
    from out.main_firm_quarters
    group by calculated year,curcdq,saleq_lag_curcdq,q_fx_source;

    create table out.industry_quarters as
    select * from work.industry_controls;
quit;

proc sort data=out.main_firm_quarters;
    by gvkey_n datadate;
run;

proc sql;
    select count(*) as duplicate_output_keys
    from (select gvkey_n,datadate
          from out.main_firm_quarters
          group by gvkey_n,datadate
          having count(*)>1);
quit;

title "Source, key, and complete-case counts by year";
proc print data=work.year_counts noobs; run;
proc print data=work.sample_counts noobs; run;
proc print data=work.variable_attrition noobs; run;
proc print data=work.currency_final_counts noobs; run;
title;

title "Final variable distribution and scale checks";
proc means data=out.main_firm_quarters n nmiss mean std min p1 p50 p99 max;
    var bias error_pct error_sq sale_growth q q_untranslated mv n_analysts equity_issue
        turnover n_firms_k bankruptcy_pct ind_board io;
run;
title;
