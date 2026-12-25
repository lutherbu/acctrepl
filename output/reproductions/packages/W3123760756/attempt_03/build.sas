options errorabend nodate nonumber;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname compseg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_seghist" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname tfn "%sysget(ACCTREPL_SAS_ROOT)/tfn/s34" access=readonly;
libname fx "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname ff "%sysget(ACCTREPL_SAS_ROOT)/ff" access=readonly;
libname hand "data";
filename ppi_csv "%sysget(ACCTREPL_INPUT_7)" encoding="utf-8";

proc import datafile=ppi_csv out=work.ppi0 dbms=csv replace;
    getnames=yes;
    guessingrows=max;
run;
data work.ppi;
    set work.ppi0;
    ppidate=input(strip(vvalue(observation_date)),yymmdd10.);
    if missing(ppidate) then ppidate=input(strip(vvalue(observation_date)),date9.);
    ppi_value=input(strip(vvalue(PPIFGS)),best32.);
    if ppidate ne . and ppi_value>0;
    pmonth=intnx('month',ppidate,0,'b');
    keep pmonth ppi_value;
    format pmonth date9.;
run;
proc sort data=work.ppi nodupkey; by pmonth; run;

/* The two dated Xpressfeed legs are GBP->source and GBP->USD. Their ratio
   is USD per source-currency unit. Daily quote dates are never advanced. */
proc sql;
    create table work.fx_daily_raw as
    select datadate, tocurd, exratd, exrattpd
    from fx.g_exrt_dly
    where fromcurd='GBP' and tocurd in ('USD','CAD')
      and datadate between '01JAN1977'd and '31DEC1999'd and exratd>0;
    create table work.fx_daily_usd as
    select a.datadate, a.tocurd as ccy length=4,
           case when a.tocurd='USD' then 1 else u.exratd/a.exratd end as usd_per_ccy,
           a.exrattpd as source_rate_type length=3,
           u.exrattpd as usd_rate_type length=3
    from work.fx_daily_raw as a
    left join work.fx_daily_raw as u
      on a.datadate=u.datadate and u.tocurd='USD'
    where a.tocurd in ('USD','CAD');
    create table work.fx_month_raw as
    select datadate, tocurm, exrat1m, exrat12m
    from fx.g_exrt_mth
    where fromcurm='GBP' and tocurm in ('USD','CAD')
      and datadate between '01JAN1977'd and '31DEC1999'd
      and (exrat1m>0 or exrat12m>0);
    create table work.fx_month_usd as
    select a.datadate, a.tocurm as ccy length=4,
           case when a.tocurm='USD' then 1
                when a.exrat12m>0 and u.exrat12m>0 then u.exrat12m/a.exrat12m else . end as usd_12m,
           case when a.tocurm='USD' then 1
                when a.exrat1m>0 and u.exrat1m>0 then u.exrat1m/a.exrat1m else . end as usd_1m
    from work.fx_month_raw as a
    left join work.fx_month_raw as u
      on a.datadate=u.datadate and u.tocurm='USD'
    where a.tocurm in ('USD','CAD');
quit;

/* Restricted annual-source projection. fkey makes date- and currency-rate
   joins explicit even before Compustat duplicate checks. */
data work.funda0;
    set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt
        curcd curncd at xrd csho prcc_f ajex dvpsx_f dvpsp_f dvc prstkc
        iid hiid cusip oibdp
        where=(fyear>=1977 and fyear<=1998 and indfmt='INDL'
               and consol='C' and popsrc='D' and datafmt='STD'));
    fkey+1;
    year=fyear;
    curcd=upcase(strip(curcd));
    curncd=upcase(strip(curncd));
    runmonth=intnx('month',datadate,0,'b');
    format datadate runmonth date9.;
run;
proc sql;
    create table work.funda_dup as
    select gvkey,datadate,count(*) as n
    from work.funda0 group by gvkey,datadate having calculated n>1;
    create table work.funda_fyear_dup as
    select gvkey,fyear,count(*) as n
    from work.funda0 group by gvkey,fyear having calculated n>1;
    create table work.funda as
    select f.* from work.funda0 as f
    inner join (select gvkey,datadate,count(*) as n
                from work.funda0 group by gvkey,datadate) as c
      on f.gvkey=c.gvkey and f.datadate=c.datadate and c.n=1
    inner join (select gvkey,fyear,count(*) as n
                from work.funda0 group by gvkey,fyear) as y
      on f.gvkey=y.gvkey and f.fyear=y.fyear and y.n=1;
    create table work.secm0 as
    select gvkey,iid,datadate,curcdm,curcddvm,prccm
    from comp.secm
    where datadate between '01JAN1977'd and '31DEC1999'd;
    create table work.secm_candidates as
    select f.fkey, s.iid, s.curcdm, s.curcddvm, s.prccm,
           case when not missing(f.hiid) and strip(f.hiid)=strip(s.iid) then 1
                when not missing(f.iid) and strip(f.iid)=strip(s.iid) then 2
                else 9 end as match_priority
    from work.funda as f inner join work.secm0 as s
      on f.gvkey=s.gvkey and f.datadate=s.datadate
     and ((not missing(f.hiid) and strip(f.hiid)=strip(s.iid))
       or (not missing(f.iid) and strip(f.iid)=strip(s.iid)));
    create table work.secm_best_priority as
    select fkey,min(match_priority) as match_priority
    from work.secm_candidates group by fkey;
    create table work.secm_match_count as
    select c.fkey, b.match_priority, count(distinct c.iid) as issue_count,
           count(*) as row_count
    from work.secm_candidates as c inner join work.secm_best_priority as b
      on c.fkey=b.fkey and c.match_priority=b.match_priority
    group by c.fkey,b.match_priority;
    create table work.secm_match as
    select c.fkey, max(upcase(strip(c.curcdm))) as priceccy length=4,
           max(upcase(strip(c.curcddvm))) as divccy length=4,
           max(c.prccm) as monthly_price
    from work.secm_candidates as c inner join work.secm_match_count as n
      on c.fkey=n.fkey and c.match_priority=n.match_priority
     and n.issue_count=1 and n.row_count=1
    group by c.fkey;
quit;

/* Build one report-currency, one price-currency and one dividend-currency
   rate binding per annual record. For balance-sheet and price levels, use the
   latest daily quote in the same month on or before datadate. */
data work.fx_keycurr;
    set work.funda;
    length role $8 ccy $4;
    role='report'; ccy=curcd; output;
    if not missing(fkey); role='price'; ccy=''; output;
    role='flow'; ccy=curcd; output;
    role='dividend'; ccy=''; output;
    keep fkey datadate runmonth role ccy;
run;
proc sql;
    create table work.fx_keycurr2 as
    select k.fkey,k.datadate,k.runmonth,k.role,
           case when k.role='price' then s.priceccy
                when k.role='dividend' then s.divccy else k.ccy end as ccy length=4
    from work.fx_keycurr as k left join work.secm_match as s on k.fkey=s.fkey;
    create table work.fx_day_match as
    select k.fkey,k.role,max(d.datadate) as fxdate format=date9.
    from work.fx_keycurr2 as k left join work.fx_daily_usd as d
      on k.ccy=d.ccy and d.datadate<=k.datadate
     and d.datadate>=k.runmonth
    where k.role in ('report','price')
    group by k.fkey,k.role;
    create table work.fx_day_rates2 as
    select m.fkey,m.role,m.fxdate,k.ccy,
           case when k.ccy='USD' then 1 else u.usd_per_ccy end as usd_per_ccy,
           u.source_rate_type,u.usd_rate_type
    from work.fx_day_match as m
    inner join work.fx_keycurr2 as k on m.fkey=k.fkey and m.role=k.role
    left join work.fx_daily_usd as u on m.fxdate=u.datadate and u.ccy=k.ccy
    ;
    create table work.fx_day_role_dups as
    select fkey,role,count(*) as n
    from work.fx_day_rates2
    group by fkey,role
    having calculated n>1;
    create table work.fx_month_rates as
    select k.fkey,k.role,k.ccy,m.usd_12m,m.usd_1m,m.datadate as fxmonth format=date9.
    from work.fx_keycurr2 as k left join work.fx_month_usd as m
      on k.ccy=m.ccy and k.runmonth=intnx('month',m.datadate,0,'b')
    where k.role in ('flow','dividend');
    create table work.fx_month_role_dups as
    select fkey,role,count(*) as n
    from work.fx_month_rates
    group by fkey,role
    having calculated n>1;
    create table work.fx_day_summary as
    select fkey,
           max(case when role='report' then usd_per_ccy end) as report_fx,
           max(case when role='price' then usd_per_ccy end) as price_fx,
           max(case when role='report' then fxdate end) as report_fx_date format=date9.,
           max(case when role='price' then fxdate end) as price_fx_date format=date9.,
           max(case when role='report' then source_rate_type end) as report_source_rate_type length=3,
           max(case when role='report' then usd_rate_type end) as report_usd_rate_type length=3,
           max(case when role='price' then source_rate_type end) as price_source_rate_type length=3,
           max(case when role='price' then usd_rate_type end) as price_usd_rate_type length=3
    from work.fx_day_rates2
    group by fkey;
    create table work.fx_month_summary as
    select fkey,
           max(case when role='flow' then usd_12m end) as flow_fx,
           max(case when role='dividend' then usd_12m end) as dividend_fx,
           max(case when role='flow' then usd_1m end) as flow_1m_fx,
           max(case when role='dividend' then usd_1m end) as dividend_1m_fx
    from work.fx_month_rates
    group by fkey;
    create table work.funda_rate as
    select f.*, p.priceccy,p.divccy,p.monthly_price,
           d.report_fx,d.price_fx,d.report_fx_date,d.price_fx_date,
           d.report_source_rate_type,d.report_usd_rate_type,
           d.price_source_rate_type,d.price_usd_rate_type,
           m.flow_fx,m.dividend_fx,m.flow_1m_fx,m.dividend_1m_fx
    from work.funda as f
    left join work.secm_match as p on f.fkey=p.fkey
    left join work.fx_day_summary as d on f.fkey=d.fkey
    left join work.fx_month_summary as m on f.fkey=m.fkey;
quit;
proc sql noprint;
    select count(*) into :funda_n trimmed from work.funda;
    select count(*),count(distinct fkey) into :funda_rate_n trimmed,:funda_rate_keys trimmed
    from work.funda_rate;
    select count(*) into :fx_day_dup_n trimmed from work.fx_day_role_dups;
    select count(*) into :fx_month_dup_n trimmed from work.fx_month_role_dups;
quit;
data _null_;
    put "NOTE: Currency role keys FUNDA=&funda_n FUNDA_RATE=&funda_rate_n unique_FKEY=&funda_rate_keys";
    put "NOTE: Duplicate daily role keys=&fx_day_dup_n duplicate monthly role keys=&fx_month_dup_n";
    if &funda_n ne &funda_rate_n or &funda_rate_n ne &funda_rate_keys
       or &fx_day_dup_n ne 0 or &fx_month_dup_n ne 0 then do;
        put "ERROR: Currency role key check failed before annual history construction.";
        abort cancel;
    end;
run;
data work.funda_rate;
    set work.funda_rate;
    if curcd='USD' then do; report_fx=1; flow_fx=1; end;
    if priceccy='USD' then price_fx=1;
    if divccy='USD' then dividend_fx=1;
    if not missing(at) and report_fx>0 then at_usd=at*report_fx;
    if not missing(oibdp) and flow_fx>0 then oibdp_usd=oibdp*flow_fx;
    if not missing(xrd) and flow_fx>0 then xrd_usd=xrd*flow_fx;
    if not missing(prcc_f) and price_fx>0 then price_usd=prcc_f*price_fx;
    if not missing(dvpsx_f) and dividend_fx>0 then dvpsx_usd=dvpsx_f*dividend_fx;
    if not missing(dvpsp_f) and dividend_fx>0 then dvpsp_usd=dvpsp_f*dividend_fx;
    if not missing(prstkc) and flow_fx>0 then prstkc_usd=prstkc*flow_fx;
    if not missing(dvc) and flow_fx>0 then dvc_usd=dvc*flow_fx;
    report_rate_ok=(curcd='USD' or (curcd='CAD' and report_fx>0 and not missing(report_fx_date)));
    flow_rate_ok=(curcd='USD' or (curcd='CAD' and flow_fx>0));
    price_rate_ok=(priceccy='USD' or (priceccy='CAD' and price_fx>0 and not missing(price_fx_date)));
    dividend_zero_ok=((not missing(dvpsx_f) and dvpsx_f=0)
        or (missing(dvpsx_f) and not missing(dvc) and dvc=0));
    dividend_rate_ok=(dividend_zero_ok or divccy='USD'
        or (divccy='CAD' and dividend_fx>0));
    price_quote_agree=(not missing(monthly_price) and not missing(prcc_f)
        and abs(monthly_price-prcc_f)<=max(0.01,abs(prcc_f)*0.00001));
    fx_record_ok=(curcd in ('USD','CAD') and priceccy in ('USD','CAD')
        and (dividend_zero_ok or divccy in ('USD','CAD'))
        and report_rate_ok and flow_rate_ok
        and price_rate_ok and dividend_rate_ok and price_quote_agree);
    usd_record_ok=(curcd='USD' and priceccy='USD'
        and (dividend_zero_ok or divccy='USD') and price_quote_agree);
    if ajex>0 then do;
        adjprice=price_usd/ajex;
        if not missing(dvpsx_usd) then adjdiv=dvpsx_usd/ajex;
        else if not missing(dvpsx_f) and dvpsx_f=0 then adjdiv=0;
        else if dvc=0 and not missing(dvc) then adjdiv=0;
        if not missing(prstkc_usd) and csho>0 then adjrep=prstkc_usd/(csho*ajex);
    end;
run;

/* Segment lines with one common CURCDS can be ranked in that currency.
   Mixed-currency lines need supported USD conversions. */
proc sql;
    create table work.seg0 as
    select gvkey,datadate,stype,sid,sales,sics1,curcds
    from compseg.wrds_segmerged
    where stype='BUSSEG' and datadate between '01JAN1977'd and '31DEC1998'd;
    create table work.seg_key as
    select gvkey,datadate,stype,sid,sics1,count(*) as source_rows,
           min(sales) as sales_min,max(sales) as sales_max,
           min(upcase(strip(curcds))) as ccy_min length=4,
           max(upcase(strip(curcds))) as ccy_max length=4
    from work.seg0 where not missing(sales) and not missing(sics1)
    group by gvkey,datadate,stype,sid,sics1;
    create table work.seg_currency_n as
    select gvkey,datadate,count(distinct ccy_min) as nccy
    from work.seg_key group by gvkey,datadate;
    create table work.seg_rate as
    select s.gvkey,s.datadate,s.stype,s.sid,s.sics1,
           s.sales_min as sales,s.ccy_min as curcds,
           s.ccy_min as segccy length=4,n.nccy,
           case when s.ccy_min='USD' then 1
                when s.ccy_min='CAD' then m.usd_12m else . end as seg_fx,
           case when n.nccy=1 and not missing(s.ccy_min) then s.sales_min
                when s.ccy_min='USD' then s.sales_min
                when s.ccy_min='CAD' and m.usd_12m>0 then s.sales_min*m.usd_12m
                else . end as sales_rank
    from work.seg_key as s inner join work.seg_currency_n as n
      on s.gvkey=n.gvkey and s.datadate=n.datadate
    left join work.fx_month_usd as m
      on s.ccy_min=m.ccy
     and intnx('month',s.datadate,0,'b')=intnx('month',m.datadate,0,'b')
    where s.sales_min=s.sales_max and s.ccy_min=s.ccy_max;
quit;
data work.seg_rate;
    set work.seg_rate;
    if not missing(sales) and not missing(sics1);
    sic4=input(strip(sics1),best12.);
    if sic4>=0 and sic4<=9999 then sic2=floor(sic4/100);
    else call missing(sic4,sic2);
run;
proc sort data=work.seg_rate nodupkey out=work.seg_lines;
    by gvkey datadate sid sics1;
run;
proc sql;
    create table work.seg_expected as
    select gvkey,datadate,count(*) as n_expected
    from work.seg_key
    group by gvkey,datadate;
    create table work.seg_n as
    select gvkey,datadate,count(distinct sic4) as nseg
    from work.seg_lines where not missing(sic4) and not missing(sales_rank)
    group by gvkey,datadate;
    create table work.seg_have as
    select gvkey,datadate,count(*) as n_rankable
    from work.seg_lines where not missing(sales_rank) and not missing(sic4)
    group by gvkey,datadate;
    create table work.seg_complete as
    select e.gvkey,e.datadate,e.n_expected,h.n_rankable
    from work.seg_expected as e inner join work.seg_have as h
      on e.gvkey=h.gvkey and e.datadate=h.datadate
    where e.n_expected=h.n_rankable and e.n_expected>0;
quit;
proc sort data=work.seg_lines; by gvkey datadate descending sales_rank sic4; run;
data work.seg_primary0;
    set work.seg_lines;
    by gvkey datadate;
    if first.datadate;
    keep gvkey datadate sic4 sic2;
run;
proc sql;
    create table work.seg_primary as
    select a.gvkey,a.datadate,a.sic4,a.sic2,b.nseg
    from work.seg_primary0 as a inner join work.seg_n as b
      on a.gvkey=b.gvkey and a.datadate=b.datadate
    inner join work.seg_complete as c on a.gvkey=c.gvkey and a.datadate=c.datadate;
    create table work.linkcand as
    select f.fkey,l.lpermno,l.lpermco,l.linkprim,l.linktype
    from work.funda_rate as f inner join ccm.ccmxpf_linktable as l
      on f.gvkey=l.gvkey and l.linktype in ('LC','LU')
     and l.linkprim in ('P','C') and l.linkdt<=f.datadate
     and (missing(l.linkenddt) or l.linkenddt=.E or l.linkenddt>=f.datadate);
    create table work.linkn as
    select fkey,count(distinct lpermno) as npermno,min(lpermno) as permno,
           min(lpermco) as permco
    from work.linkcand group by fkey;
    create table work.annual_base0 as
    select f.*,s.sic4,s.sic2,s.nseg,l.permno,l.permco
    from work.funda_rate as f
    inner join work.seg_primary as s on f.gvkey=s.gvkey and f.datadate=s.datadate
    inner join work.linkn as l on f.fkey=l.fkey and l.npermno=1;
    create table work.annual_name_cand as
    select a.fkey,upcase(strip(n.ncusip)) as ncusip length=8,n.shrcd
    from work.annual_base0 as a inner join crsp.dsenames as n
      on a.permno=n.permno and n.namedt<=a.datadate
     and (missing(n.nameendt) or n.nameendt=.E or n.nameendt>=a.datadate)
    where n.shrcd in (10,11) and lengthn(strip(n.ncusip))=8
      and substr(upcase(strip(n.ncusip)),7,2) in ('10','11');
    create table work.annual_name_one as
    select fkey,count(distinct ncusip) as n_cusip,min(ncusip) as ncusip length=8,
           min(shrcd) as shrcd
    from work.annual_name_cand group by fkey;
    create table work.annual_base as
    select a.*,n.ncusip,n.shrcd
    from work.annual_base0 as a inner join work.annual_name_one as n
      on a.fkey=n.fkey and n.n_cusip=1;
quit;
data work.annual_series;
    set work.funda_rate;
    length spec spec_usd $3;
    if fyear>=1977 and fyear<=1998;
    if fx_record_ok then spec='FX'; else spec='';
    if usd_record_ok then spec_usd='USD'; else spec_usd='';
    if price_usd>0 and ajex>0 then adjprice=price_usd/ajex;
    if not missing(dvpsx_usd) and ajex>0 then adjdiv=dvpsx_usd/ajex;
    else if not missing(dvpsx_f) and dvpsx_f=0 and ajex>0 then adjdiv=0;
    else if dvc=0 and not missing(dvc) and ajex>0 then adjdiv=0;
    if not missing(prstkc_usd) and csho>0 and ajex>0 then adjrep=prstkc_usd/(csho*ajex);
    else if prstkc=0 and not missing(prstkc) then adjrep=0;
    if not missing(adjdiv) and not missing(adjrep) then dividend=adjdiv+adjrep;
run;
data work.annual_base;
    set work.annual_base;
    length spec spec_usd $3;
    if fyear>=1977 and fyear<=1998;
    if fx_record_ok then spec='FX'; else spec='';
    if usd_record_ok then spec_usd='USD'; else spec_usd='';
    if price_usd>0 and ajex>0 then adjprice=price_usd/ajex;
    if not missing(dvpsx_usd) and ajex>0 then adjdiv=dvpsx_usd/ajex;
    else if not missing(dvpsx_f) and dvpsx_f=0 and ajex>0 then adjdiv=0;
    else if dvc=0 and not missing(dvc) and ajex>0 then adjdiv=0;
    if not missing(prstkc_usd) and csho>0 and ajex>0 then adjrep=prstkc_usd/(csho*ajex);
    else if prstkc=0 and not missing(prstkc) then adjrep=0;
    if not missing(adjdiv) and not missing(adjrep) then dividend=adjdiv+adjrep;
run;
proc sort data=work.annual_series; by gvkey fyear; run;
data work.annual_change;
    length lastcurcd $4 lastspec $3 lastspecusd $3;
    set work.annual_series;
    by gvkey;
    retain lastyear lastoibdp lastprice lastshares lastadjprice lastadjdiv
           lastdividend lastat lastflowfx lastcurcd lastspec lastspecusd;
    if first.gvkey then do;
        call missing(lastyear,lastoibdp,lastprice,lastshares,lastadjprice,
                     lastadjdiv,lastdividend,lastat,lastflowfx,lastcurcd,
                     lastspec,lastspecusd);
    end;
    echange=.; annualret=.;
    if not missing(lastyear) and fyear=lastyear+1 then do;
        if lastprice>0 and lastshares>0 and not missing(oibdp) and not missing(lastoibdp)
           and lastflowfx>0 and curcd=lastcurcd then
            echange=(oibdp-lastoibdp)*lastflowfx/(lastprice*lastshares);
        if not missing(adjprice) and not missing(adjdiv) and lastadjprice>0 then
            annualret=(adjprice+adjdiv-lastadjprice)/lastadjprice;
    end;
    if fyear=lastyear+1 and spec='FX' and lastspec='FX' then fx_contiguous=1;
    else fx_contiguous=0;
    if fyear=lastyear+1 and spec_usd='USD' and lastspecusd='USD' then usd_contiguous=1;
    else usd_contiguous=0;
    if fx_contiguous=1 and curcd=lastcurcd then fx_e_contiguous=1;
    else fx_e_contiguous=0;
    if usd_contiguous=1 and curcd=lastcurcd then usd_e_contiguous=1;
    else usd_e_contiguous=0;
    lastyear=fyear; lastoibdp=oibdp; lastflowfx=flow_fx; lastcurcd=curcd;
    lastprice=price_usd;
    lastshares=csho; lastadjprice=adjprice; lastadjdiv=adjdiv;
    lastdividend=dividend; lastat=at_usd; lastspec=spec; lastspecusd=spec_usd;
    keep fkey gvkey fyear datadate curcd priceccy divccy
         at_usd xrd_usd prcc_f ajex csho oibdp oibdp_usd flow_fx price_usd adjprice adjdiv
         prstkc_usd dvc_usd dividend echange annualret fx_record_ok usd_record_ok
         fx_contiguous usd_contiguous fx_e_contiguous usd_e_contiguous
         spec spec_usd report_fx_date price_fx_date;
run;

/* Exact keyed history, leads, lagged values and rolling volatility. */
data work.annual_supported;
    set work.annual_change;
    if fx_record_ok then do; spec='FX'; output; end;
    if usd_record_ok then do; spec='USD'; output; end;
run;
proc sql;
    create table work.annual_spec as
    select a.*,b.permno,b.permco,b.sic4,b.sic2,b.nseg
    from work.annual_supported as a inner join work.annual_base as b
      on a.fkey=b.fkey
    where 1983<=a.fyear<=1995
      and ((a.spec='FX' and b.fx_record_ok=1)
        or (a.spec='USD' and b.usd_record_ok=1));
    create table work.firm_history as
    select a.spec,a.gvkey,a.fyear as year,a.datadate,a.permno,a.permco,a.sic4,a.sic2,a.nseg,
           a.curcd,a.priceccy,a.divccy,a.fx_record_ok,a.usd_record_ok,
           a.at_usd,a.xrd_usd,a.ajex,a.csho,
           a.price_usd,a.adjprice,a.adjdiv,a.prstkc_usd,a.dividend,
           a.echange as e0_raw,a.annualret as r0_raw,
           a.fx_contiguous,a.usd_contiguous,a.fx_e_contiguous,a.usd_e_contiguous,
           b.echange as e1,b.annualret as r1,c.echange as e2,c.annualret as r2,
           d.echange as e3,d.annualret as r3,
           p1.echange as e_l1,p2.echange as e_l2,p3.echange as e_l3,
           p4.echange as e_l4,p5.echange as e_l5,
           p1.annualret as r_l1,p1.adjprice as p_l1,p1.csho as csho_l1,
           p1.price_usd as rawp_l1,p1.ajex as ajex_l1,
           p2.price_usd as rawp_l2,p2.csho as csho_l2,
           b.fx_contiguous as fx1,c.fx_contiguous as fx2,d.fx_contiguous as fx3,
           b.usd_contiguous as usd1,c.usd_contiguous as usd2,d.usd_contiguous as usd3,
           b.fx_e_contiguous as fx_e1,c.fx_e_contiguous as fx_e2,d.fx_e_contiguous as fx_e3,
           b.usd_e_contiguous as usd_e1,c.usd_e_contiguous as usd_e2,d.usd_e_contiguous as usd_e3,
           b.fx_record_ok as fx_ok1,c.fx_record_ok as fx_ok2,d.fx_record_ok as fx_ok3,
           b.usd_record_ok as usd_ok1,c.usd_record_ok as usd_ok2,d.usd_record_ok as usd_ok3,
           p1.fx_contiguous as fx_l1,p2.fx_contiguous as fx_l2,p3.fx_contiguous as fx_l3,
           p4.fx_contiguous as fx_l4,p5.fx_contiguous as fx_l5,
           p1.usd_contiguous as usd_l1,p2.usd_contiguous as usd_l2,
           p3.usd_contiguous as usd_l3,p4.usd_contiguous as usd_l4,
           p5.usd_contiguous as usd_l5,
           case when a.dividend is not missing then a.dividend else . end as div0,
           b.dividend as div1,c.dividend as div2,d.dividend as div3,
           p1.at_usd as at_l1
    from work.annual_spec as a
    left join work.annual_change as b on a.gvkey=b.gvkey and b.fyear=a.fyear+1
    left join work.annual_change as c on a.gvkey=c.gvkey and c.fyear=a.fyear+2
    left join work.annual_change as d on a.gvkey=d.gvkey and d.fyear=a.fyear+3
    left join work.annual_change as p1 on a.gvkey=p1.gvkey and p1.fyear=a.fyear-1
    left join work.annual_change as p2 on a.gvkey=p2.gvkey and p2.fyear=a.fyear-2
    left join work.annual_change as p3 on a.gvkey=p3.gvkey and p3.fyear=a.fyear-3
    left join work.annual_change as p4 on a.gvkey=p4.gvkey and p4.fyear=a.fyear-4
    left join work.annual_change as p5 on a.gvkey=p5.gvkey and p5.fyear=a.fyear-5
    where a.fyear between 1983 and 1995;
    create table work.firm_vol as
    select a.spec,a.gvkey,a.year,a.sic4,a.permno,std(b.echange) as ve,
           count(b.echange) as nve
    from work.firm_history as a left join work.annual_change as b
      on a.gvkey=b.gvkey and b.fyear between a.year-5 and a.year-1
     and ((a.spec='FX' and b.fx_e_contiguous=1)
       or (a.spec='USD' and b.usd_e_contiguous=1))
    group by a.spec,a.gvkey,a.year,a.sic4,a.permno;
quit;
data work.firm_history;
    set work.firm_history;
    if spec='FX' then do;
        if fx_e_contiguous then e0=e0_raw; else call missing(e0);
        if fx_contiguous then r0=r0_raw; else call missing(r0);
        if not fx_e1 then call missing(e1);
        if not fx_e2 then call missing(e2);
        if not fx_e3 then call missing(e3);
        if not fx1 then call missing(r1);
        if not fx2 then call missing(r2);
        if not fx3 then call missing(r3);
        if not fx_ok1 then call missing(div1);
        if not fx_ok2 then call missing(div2);
        if not fx_ok3 then call missing(div3);
        if not fx_l1 then call missing(r_l1,p_l1,csho_l1,rawp_l1,ajex_l1);
    end;
    else if spec='USD' then do;
        if usd_e_contiguous then e0=e0_raw; else call missing(e0);
        if usd_contiguous then r0=r0_raw; else call missing(r0);
        if not usd_e1 then call missing(e1);
        if not usd_e2 then call missing(e2);
        if not usd_e3 then call missing(e3);
        if not usd1 then call missing(r1);
        if not usd2 then call missing(r2);
        if not usd3 then call missing(r3);
        if not usd_ok1 then call missing(div1);
        if not usd_ok2 then call missing(div2);
        if not usd_ok3 then call missing(div3);
        if not usd_l1 then call missing(r_l1,p_l1,csho_l1,rawp_l1,ajex_l1);
    end;
run;
proc sort data=work.firm_vol; by spec gvkey year sic4 permno; run;
proc sort data=work.firm_history; by spec gvkey year sic4 permno; run;
data work.firm_history;
    merge work.firm_history work.firm_vol;
    by spec gvkey year sic4 permno;
    if nve=5 then ve5=ve; else call missing(ve5);
    drop ve nve;
    if 1983<=year<=1995 and not (4900<=sic4<=4999 or 6000<=sic4<=6999);
run;

/* Quarter-level 13F holdings: preserve FDATE, date the NCUSIP match at RDATE,
   require a unique historical PERMNO, then join a CCM link valid at RDATE. */
data work.tfn0;
    set tfn.s34(keep=fdate rdate cusip shares shrout1 mgrno typecode
        where=(rdate between '01JAN1983'd and '31DEC1995'd));
    cusip_key=upcase(strip(cusip));
    if lengthn(cusip_key)=8 and not missing(shares) and not missing(shrout1);
    format fdate rdate date9.;
run;
proc sort data=work.tfn0 nodupkey dupout=work.tfn_exact_dups;
    by fdate rdate mgrno cusip_key shares shrout1 typecode;
run;
proc sql;
    create table work.hold_cand as
    select t.fdate,t.rdate,t.cusip_key,t.shares,t.shrout1,t.mgrno,t.typecode,
           n.permno,n.permco,n.namedt,n.nameendt
    from work.tfn0 as t inner join crsp.dsenames as n
      on t.cusip_key=upcase(strip(n.ncusip)) and lengthn(strip(n.ncusip))=8
     and n.namedt<=t.rdate and (missing(n.nameendt) or n.nameendt=.E or n.nameendt>=t.rdate);
    create table work.hold_key as
    select fdate,rdate,cusip_key,mgrno,typecode,count(distinct permno) as nperm,
           count(distinct shares) as n_share_values,count(*) as name_rows,
           min(permno) as permno,min(permco) as permco,
           max(shares) as shares,max(shrout1) as shrout1
    from work.hold_cand group by fdate,rdate,cusip_key,mgrno,typecode;
    create table work.hold_link_cand as
    select distinct h.fdate,h.rdate,h.cusip_key,h.shares,h.shrout1,h.mgrno,h.typecode,
           h.permno,h.permco,l.gvkey
    from work.hold_key as h inner join ccm.ccmxpf_linktable as l
      on h.permno=l.lpermno and l.linktype in ('LC','LU')
     and l.linkprim in ('P','C') and l.linkdt<=h.rdate
     and (missing(l.linkenddt) or l.linkenddt=.E or l.linkenddt>=h.rdate)
    where h.nperm=1 and h.n_share_values=1;
    create table work.hold_gvkey_n as
    select fdate,rdate,permno,mgrno,count(distinct gvkey) as ngv
    from work.hold_link_cand group by fdate,rdate,permno,mgrno;
    create table work.hold_manager_filing as
    select h.gvkey,h.permno,h.rdate,h.fdate,h.mgrno,
           sum(h.shares) as shares,max(h.shrout1) as shrout1
    from work.hold_link_cand as h inner join work.hold_gvkey_n as g
      on h.fdate=g.fdate and h.rdate=g.rdate and h.permno=g.permno
     and h.mgrno=g.mgrno and g.ngv=1
    group by h.gvkey,h.permno,h.rdate,h.fdate,h.mgrno;
    create table work.hold_latest as
    select gvkey,permno,rdate,mgrno,max(fdate) as fdate format=date9.
    from work.hold_manager_filing group by gvkey,permno,rdate,mgrno;
    create table work.hold_final as
    select h.gvkey,h.permno,h.rdate,h.mgrno,
           h.shares,h.shrout1,
           h.shares/(h.shrout1*1000000) as owner_rate,
           h.shares/(h.shrout1*1000) as owner_rate_if_shares_in_1000s
    from work.hold_manager_filing as h inner join work.hold_latest as l
      on h.gvkey=l.gvkey and h.permno=l.permno and h.rdate=l.rdate
     and h.mgrno=l.mgrno and h.fdate=l.fdate
    where h.shrout1>0;
    create table work.hold_qtr as
    select gvkey,permno,rdate,sum(owner_rate) as ownership
    from work.hold_final group by gvkey,permno,rdate;
    create table work.hold_qtr_last as
    select h.gvkey,h.permno,h.rdate,h.ownership
    from work.hold_qtr as h inner join
      (select gvkey,permno,year(rdate) as holdyear,qtr(rdate) as holdq,
              max(rdate) as last_rdate format=date9.
       from work.hold_qtr group by gvkey,permno,year(rdate),qtr(rdate)) as q
      on h.gvkey=q.gvkey and h.permno=q.permno and h.rdate=q.last_rdate;
quit;
proc sort data=work.firm_history(keep=gvkey year permno) out=work.sample_firms nodupkey;
    by gvkey year permno;
run;
data work.sample_quarters;
    set work.sample_firms;
    do q=1 to 4;
        qmonth=3*q;
        qdate=intnx('month',mdy(qmonth,1,year),0,'e');
        output;
    end;
    format qdate date9.;
run;
proc sql;
    create table work.own_year as
    select q.gvkey,q.year,q.permno,mean(coalesce(h.ownership,0)) as inst,
           count(h.ownership) as n_reported_quarters
    from work.sample_quarters as q left join work.hold_qtr_last as h
      on q.gvkey=h.gvkey and q.permno=h.permno
     and year(h.rdate)=q.year and qtr(h.rdate)=q.q
    group by q.gvkey,q.year,q.permno;
quit;
proc sort data=work.own_year nodupkey; by gvkey year permno; run;
proc sort data=work.firm_history; by gvkey year permno; run;
data work.firm_history;
    merge work.firm_history(in=a) work.own_year;
    by gvkey year permno;
    if a;
    if missing(inst) then inst=0;
run;

/* The FF monthly one-month bill return is compounded over calendar days.
   Each monthly firm beta uses all available daily observations within month;
   all twelve non-collinear month fits are required for the annual SD. */
proc sql;
    create table work.rf_month as
    select date as rfmonth,rf,year,month
    from ff.factors_monthly
    where date between '01JAN1982'd and '31DEC1995'd and rf>-1;
    create table work.beta_day0 as
    select d.permno,d.permco,d.date,d.ret,d.prc,d.shrout,n.shrcd,
           m.rf,m.rfmonth,m.year as fyear,m.month,
           i.vwretd
    from crsp.dsf as d inner join crsp.dsenames as n
      on d.permno=n.permno and n.namedt<=d.date
     and (missing(n.nameendt) or n.nameendt=.E or n.nameendt>=d.date)
    inner join work.rf_month as m
      on intnx('month',d.date,0,'b')=m.rfmonth
    inner join crsp.dsi as i on d.date=i.date
    where d.date between '01JAN1983'd and '31DEC1995'd
      and n.shrcd in (10,11) and d.ret>=-1 and not missing(i.vwretd);
quit;
data work.beta_day;
    set work.beta_day0;
    days=intnx('month',date,0,'e')-intnx('month',date,0,'b')+1;
    if rf>-1 and days>0;
    rfday=exp(log(1+rf)/days)-1;
    rex=ret-rfday;
    gap=ret-vwretd;
    mktx=vwretd-rfday;
    format date date9.;
run;
proc sort data=work.beta_day; by permno fyear month date; run;
proc sql;
    create table work.beta_n as
    select permno,fyear,month,count(*) as nobs,
           min(rex) as rex_min,max(rex) as rex_max,
           min(gap) as gap_min,max(gap) as gap_max,
           min(mktx) as mktx_min,max(mktx) as mktx_max
    from work.beta_day
    group by permno,fyear,month;
quit;
proc sort data=work.beta_n; by permno fyear month; run;
proc reg data=work.beta_day outest=work.beta_print noprint;
    by permno fyear month;
    model rex=gap;
run;
quit;
proc reg data=work.beta_day outest=work.beta_conventional noprint;
    by permno fyear month;
    model rex=mktx;
run;
quit;
data work.beta_print;
    set work.beta_print;
    if _type_='PARMS' and not missing(gap);
    beta_print=gap;
    keep permno fyear month beta_print;
run;
data work.beta_conventional;
    set work.beta_conventional;
    if _type_='PARMS' and not missing(mktx);
    beta_conventional=mktx;
    keep permno fyear month beta_conventional;
run;
proc sql;
    create table work.beta_year as
    select p.permno,p.fyear,count(p.beta_print) as n_beta,
           std(p.beta_print) as beta_sd, var(p.beta_print) as beta_var,
           std(case when n.nobs>2 and n.mktx_max>n.mktx_min
                    then c.beta_conventional else . end) as beta_sd_conventional,
           sum(case when not missing(c.beta_conventional) and n.nobs>2
                         and n.mktx_max>n.mktx_min then 1 else 0 end) as n_beta_conventional
    from work.beta_print as p
    inner join work.beta_n as n on p.permno=n.permno and p.fyear=n.fyear
      and p.month=n.month and n.nobs>2 and n.gap_max>n.gap_min
    left join work.beta_conventional as c
      on p.permno=c.permno and p.fyear=c.fyear and p.month=c.month
    group by p.permno,p.fyear;
quit;
proc sort data=work.beta_year nodupkey; by permno fyear; run;
proc sort data=work.firm_history; by permno year; run;
data work.firm_history;
    merge work.firm_history(in=a) work.beta_year(rename=(fyear=year));
    by permno year;
    if a;
    if n_beta ne 12 then call missing(beta_sd,beta_var);
    if n_beta_conventional ne 12 then call missing(beta_sd_conventional);
run;

/* Assign exactly two highest and two lowest firm-level psi values per
   four-digit industry/year, then pool the selected firms at SIC2/year. */
data work.daily_ds0;
    set crsp.dsf(keep=permno permco date ret prc shrout
       where=(date between '01JAN1982'd and '31DEC1995'd));
    if not missing(permco) then company=permco; else company=permno;
    if not missing(ret) and ret>=-1 and not missing(prc) and not missing(shrout)
       and shrout>0 then do;
        cap=abs(prc)*shrout;
        year=year(date);
    end;
    format date date9.;
run;
proc sql;
    create table work.daily_ds1 as
    select d.permno,d.permco,d.company,d.date,d.year,d.ret,d.prc,d.shrout,d.cap,
           n.shrcd,n.exchcd,n.siccd,
           case when not missing(n.siccd) and n.siccd>=0 then floor(n.siccd/100) else . end as name_sic2
    from work.daily_ds0 as d inner join crsp.dsenames as n
      on d.permno=n.permno and n.namedt<=d.date
     and (missing(n.nameendt) or n.nameendt=.E or n.nameendt>=d.date)
    where n.shrcd in (10,11);
    create table work.week_count as
    select year(date) as year,count(distinct intnx('week',date,0,'b')) as market_weeks
    from crsp.dsi
    where date between '01JAN1983'd and '31DEC1995'd and not missing(vwretd)
    group by calculated year;
quit;
proc sort data=work.daily_ds1; by permno date; run;
data work.daily_weight;
    set work.daily_ds1;
    by permno;
    retain priorcap;
    if first.permno then cap_lag=.; else cap_lag=priorcap;
    priorcap=cap;
    if not missing(cap_lag) and cap_lag>0 and ret>=-1 then do;
        weighted_return=cap_lag*ret;
        valid_weight=1;
    end;
    else do; call missing(weighted_return); valid_weight=0; end;
    week=intnx('week',date,0,'b');
    format week date9.;
run;
proc sql;
    create table work.daily_company as
    select date,year,company,sum(cap_lag) as own_cap,
           sum(weighted_return) as own_num
    from work.daily_weight where valid_weight=1
    group by date,year,company;
    create table work.daily_market as
    select date,year,sum(own_cap) as market_cap,sum(own_num) as market_num
    from work.daily_company group by date,year;
    create table work.perm_sic_check as
    select permno,fyear as year,count(distinct gvkey) as ngvkey,
           count(distinct sic2) as nsic2,min(sic2) as sic2
    from work.annual_base where not missing(sic2)
    group by permno,fyear;
    create table work.perm_sic as
    select permno,year,sic2 from work.perm_sic_check
    where ngvkey=1 and nsic2=1;
    create table work.daily_target0 as
    select d.*,p.sic2
    from work.daily_weight as d
    inner join work.perm_sic as p on d.permno=p.permno and d.year=p.year;
    create table work.daily_industry as
    select d.date,d.year,d.sic2,d.company,sum(d.cap_lag) as ind_cap,
           sum(d.weighted_return) as ind_num
    from work.daily_target0 as d where d.valid_weight=1 and not missing(d.sic2)
    group by d.date,d.year,d.sic2,d.company;
    create table work.daily_ind_total as
    select date,year,sic2,sum(ind_cap) as industry_cap,
           sum(ind_num) as industry_num
    from work.daily_industry group by date,year,sic2;
    create table work.daily_company_sic as
    select d.date,d.year,d.sic2,d.company,d.ind_cap as own_ind_cap,
           d.ind_num as own_ind_num
    from work.daily_industry as d;
    create table work.daily_for_week as
    select d.permno,d.permco,d.company,d.date,d.year,d.week,d.ret,
           case when m.market_cap>c.own_cap and not missing(c.own_cap)
                then (m.market_num-c.own_num)/(m.market_cap-c.own_cap) else . end as mkt_loo,
           case when t.industry_cap>s.own_ind_cap and not missing(s.own_ind_cap)
                then (t.industry_num-s.own_ind_num)/(t.industry_cap-s.own_ind_cap) else . end as ind_loo,
           d.sic2
    from work.daily_target0 as d
    left join work.daily_market as m on d.date=m.date and d.year=m.year
    left join work.daily_company as c on d.date=c.date and d.year=c.year and d.company=c.company
    left join work.daily_ind_total as t on d.date=t.date and d.year=t.year and d.sic2=t.sic2
    left join work.daily_company_sic as s on d.date=s.date and d.year=s.year
         and d.sic2=s.sic2 and d.company=s.company;
quit;
data work.daily_for_week;
    set work.daily_for_week;
    if not missing(ret) and ret>-1 and not missing(mkt_loo) and mkt_loo>-1
       and not missing(ind_loo) and ind_loo>-1;
    lfirm=log(1+ret); lmkt=log(1+mkt_loo); lind=log(1+ind_loo);
run;
proc sql;
    create table work.weekly as
    select permno,year,sic2,week,count(*) as ndays,
           exp(sum(lfirm))-1 as firm_ret,
           exp(sum(lmkt))-1 as market_ret,
           exp(sum(lind))-1 as industry_ret
    from work.daily_for_week
    group by permno,year,sic2,week;
quit;
proc sql;
    create table work.weekly_full as
    select w.*,c.market_weeks
    from work.weekly as w inner join work.week_count as c on w.year=c.year;
    create table work.weekly_n as
    select permno,year,sic2,count(*) as nweeks,min(market_weeks) as market_weeks,
           min(market_ret) as market_min,max(market_ret) as market_max,
           min(industry_ret) as industry_min,max(industry_ret) as industry_max,
           min(firm_ret) as firm_min,max(firm_ret) as firm_max
    from work.weekly_full group by permno,year,sic2;
quit;
proc sort data=work.weekly_full; by permno year week; run;
ods select none;
ods output ANOVA=work.week_anova;
proc reg data=work.weekly_full outest=work.week_coef;
    by permno year;
    model firm_ret=market_ret industry_ret;
    output out=work.week_res r=weekly_resid;
run;
quit;
ods select all;
ods output close;
data work.week_rank;
    set work.week_anova;
    if upcase(strip(source))='MODEL';
    model_df=df;
    keep permno year model_df;
run;
proc sql;
    create table work.week_fit as
    select c.permno,c.year,n.nweeks-3 as residual_df,
           n.nweeks,n.market_weeks,n.market_min,n.market_max,
           n.industry_min,n.industry_max
    from work.week_coef as c inner join work.weekly_n as n
      on c.permno=n.permno and c.year=n.year
    inner join work.week_rank as r on c.permno=r.permno and c.year=r.year
    where c._type_='PARMS' and not missing(c.market_ret) and not missing(c.industry_ret)
      and n.nweeks=n.market_weeks and n.market_max>n.market_min
      and n.industry_max>n.industry_min and r.model_df=2;
    create table work.psi as
    select r.permno,r.year,min(r.sic2) as sic2,
           sum(r.weekly_resid*r.weekly_resid) as rss,
           sum((r.firm_ret-m.mean_ret)*(r.firm_ret-m.mean_ret)) as tss,
           count(r.weekly_resid) as nfit,min(n.market_weeks) as expected_weeks,
           min(n.nweeks) as observed_weeks
    from work.week_res as r
    inner join (select permno,year,mean(firm_ret) as mean_ret from work.weekly_full group by permno,year) as m
      on r.permno=m.permno and r.year=m.year
    inner join work.weekly_n as n on r.permno=n.permno and r.year=n.year
    inner join work.week_fit as f on r.permno=f.permno and r.year=f.year
    where n.nweeks=n.market_weeks and n.nweeks>=40 and not missing(r.weekly_resid)
    group by r.permno,r.year;
quit;
data work.psi;
    set work.psi;
    if tss>0 and nfit=expected_weeks then psi=rss/tss;
    if not missing(psi) and not missing(sic2);
run;
proc sql;
    create table work.firmpsi as
    select p.permno,p.year,p.sic2,p.rss,p.tss,p.psi,p.nfit,
           f.spec,f.gvkey,f.sic4,f.nseg,f.at_usd,f.xrd_usd,
           f.price_usd,f.adjprice,f.ajex,f.csho,f.e0,f.r0,f.e1,f.r1,
           f.e2,f.r2,f.e3,f.r3,f.div0,f.div1,f.div2,f.div3,
           f.r_l1,f.rawp_l1,f.csho_l1,f.ve5,f.beta_sd,f.beta_var,
           f.rawp_l2,f.csho_l2,
           f.beta_sd_conventional,f.inst,f.datadate,f.fx_record_ok,
           f.usd_record_ok,f.curcd,f.priceccy,f.divccy,f.dividend,f.prstkc_usd
    from work.psi as p inner join work.firm_history as f
      on p.permno=f.permno and p.year=f.year and p.sic2=f.sic2;
    create table work.sic4n as
    select spec,sic4,year,count(distinct permno) as nfirm
    from work.firmpsi group by spec,sic4,year;
quit;
proc sort data=work.firmpsi; by spec sic4 year psi permno; run;
proc sort data=work.sic4n; by spec sic4 year; run;
data work.ranked;
    merge work.firmpsi(in=a) work.sic4n;
    by spec sic4 year;
    if a;
    retain pos;
    if first.year then pos=0;
    pos+1;
run;
data work.pools;
    set work.ranked;
    if nfirm>=4 and pos<=2 then pool='L';
    else if nfirm>=4 and pos>nfirm-2 then pool='H';
    else delete;
run;

/* Verify the four firm slots are distinct and exact. Ties in psi are ordered
   by PERMNO above: lower PERMNO breaks the low-pool boundary; higher PERMNO
   breaks the high-pool boundary. Ranking is within each year, not rolling. */
proc sql;
    create table work.firmpsi_keydups as
    select spec,sic4,year,permno,count(*) as n
    from work.firmpsi
    group by spec,sic4,year,permno
    having calculated n>1;
    create table work.pool_counts as
    select spec,sic4,year,
           sum(pool='H') as high_rows,
           count(distinct case when pool='H' then permno else . end) as high_permnos,
           sum(pool='L') as low_rows,
           count(distinct case when pool='L' then permno else . end) as low_permnos,
           count(distinct permno) as all_permnos
    from work.pools
    group by spec,sic4,year;
    create table work.tie_boundary as
    select spec,sic4,year,nfirm,
           max(case when pos=2 then psi else . end) as low_2,
           max(case when pos=3 then psi else . end) as low_3,
           max(case when pos=nfirm-2 then psi else . end) as high_2,
           max(case when pos=nfirm-1 then psi else . end) as high_1
    from work.ranked
    where nfirm>=4
    group by spec,sic4,year,nfirm;
    create table work.pool_count_summary as
    select spec,year,count(*) as sic4_groups,
           sum(high_rows=2 and high_permnos=2) as groups_with_two_high,
           sum(low_rows=2 and low_permnos=2) as groups_with_two_low,
           sum(all_permnos=4) as groups_with_four_distinct
    from work.pool_counts group by spec,year;
    create table work.tie_summary as
    select spec,year,count(*) as sic4_groups,
           sum(low_2=low_3) as exact_low_boundary_ties,
           sum(high_2=high_1) as exact_high_boundary_ties
    from work.tie_boundary group by spec,year;
    select count(*) into :rank_dup_groups trimmed from work.firmpsi_keydups;
    select count(*) into :pool_bad_groups trimmed from work.pool_counts
    where high_rows ne 2 or high_permnos ne 2 or low_rows ne 2
       or low_permnos ne 2 or all_permnos ne 4;
quit;
data _null_;
    put "NOTE: Duplicate firm-year-SIC4 rank keys=&rank_dup_groups";
    put "NOTE: Invalid SIC4 high-low pool counts=&pool_bad_groups";
    if &rank_dup_groups ne 0 or &pool_bad_groups ne 0 then do;
        put "ERROR: Matched-pair firm grain or disjoint-pool check failed.";
        abort cancel;
    end;
run;
proc print data=work.pool_count_summary noobs; title 'Matched-pair pool counts by year'; run;
proc print data=work.tie_summary noobs; title 'Exact Psi ties at selection boundaries'; run;
title;

/* Pool-level characteristics and two-digit industry-year response fits. */
proc sql;
    create table work.pool_stats0 as
    select spec,sic2,year,pool,count(distinct permno) as nselected,
           mean(psi) as psi_mean,
           sum(rss) as rss,sum(tss) as tss,
           mean(log((100/ppi.ppi_value)*at_usd)) as mean_log_assets,
           log(mean((100/ppi.ppi_value)*at_usd)) as log_mean_assets,
           sum(at_usd*nseg)/sum(at_usd) as diversification,
           sum(case when at_usd>0 and not missing(xrd_usd) then xrd_usd end)
             /sum(case when at_usd>0 and not missing(xrd_usd) then at_usd end) as rd_ratio,
           mean(ve5) as ve,
           mean(beta_sd) as beta_sd,mean(beta_var) as beta_var,
           mean(beta_sd_conventional) as beta_sd_conventional,
           sum(at_usd*inst)/sum(at_usd) as inst,
           sum(rawp_l2*csho_l2*r_l1)/sum(case when not missing(r_l1) then rawp_l2*csho_l2 end) as ret_weighted
    from work.pools as p left join work.ppi as ppi
      on intnx('month',p.datadate,0,'b')=ppi.pmonth
    group by spec,sic2,year,pool;
    create table work.pool_psi as
    select spec,sic2,year,pool,sum(rss)/sum(tss) as psi_pool,
           count(distinct permno) as nselected
    from work.pools group by spec,sic2,year,pool;
    create table work.pool_firms as
    select p.spec,p.sic2,p.year,p.pool,p.gvkey,p.permno,p.sic4,
           p.e0,p.r0,p.e1,p.r1,p.e2,p.r2,p.e3,p.r3,
           p.div0,p.div1,p.div2,p.div3,p.r_l1,p.rawp_l2,p.csho_l2,
           p.at_usd,p.xrd_usd,p.nseg,p.ve5,p.beta_sd,p.beta_sd_conventional,
           p.beta_var,p.inst,p.price_usd,p.csho,p.adjprice,p.ajex,p.datadate,
           p.fx_record_ok,p.usd_record_ok
    from work.pools as p;
quit;
proc sort data=work.pool_firms; by spec sic2 year pool; run;
data work.response_complete;
    set work.pool_firms;
    if nmiss(e0,e1,e2,e3,r0,r1,r2,r3)=0;
run;
proc sort data=work.response_complete; by spec sic2 year pool; run;
data work.dividend_complete;
    set work.pool_firms;
    if nmiss(e0,div0,div1,div2,div3)=0;
run;
proc sort data=work.dividend_complete; by spec sic2 year pool; run;
ods select none;
ods output ANOVA=work.response_full_anova FitStatistics=work.response_full_fitstats;
proc reg data=work.response_complete outest=work.response_full;
    by spec sic2 year pool;
    model r0=e0 e1 e2 e3 r1 r2 r3;
    output out=work.response_full_resid r=full_resid;
run;
quit;
ods output ANOVA=work.response_restricted_anova FitStatistics=work.response_restricted_fitstats;
proc reg data=work.response_complete outest=work.response_restricted;
    by spec sic2 year pool;
    model r0=e0;
    output out=work.response_restricted_resid r=restricted_resid;
run;
quit;
ods output ANOVA=work.dividend_anova FitStatistics=work.dividend_fitstats;
proc reg data=work.dividend_complete outest=work.dividend_fit;
    by spec sic2 year pool;
    model e0=div0 div1 div2 div3;
    output out=work.dividend_resid r=dividend_resid;
run;
quit;
ods select all;
ods output close;
data work.response_full;
    set work.response_full;
    if _type_='PARMS' and not missing(e0)
       and not missing(e1) and not missing(e2) and not missing(e3)
       and not missing(r1) and not missing(r2) and not missing(r3);
    ferc=e1+e2+e3;
    keep spec sic2 year pool ferc;
run;
data work.response_restricted;
    set work.response_restricted;
    if _type_='PARMS' and not missing(e0);
    keep spec sic2 year pool;
run;
data work.dividend_fit;
    set work.dividend_fit;
    if _type_='PARMS' and not missing(div0)
       and not missing(div1) and not missing(div2) and not missing(div3);
    keep spec sic2 year pool;
run;
data work.rank_full;
    set work.response_full_anova;
    if upcase(strip(source))='MODEL';
    full_df=df;
    keep spec sic2 year pool full_df;
run;
data work.rank_restricted;
    set work.response_restricted_anova;
    if upcase(strip(source))='MODEL';
    restricted_df=df;
    keep spec sic2 year pool restricted_df;
run;
data work.rank_dividend;
    set work.dividend_anova;
    if upcase(strip(source))='MODEL';
    dividend_df=df;
    keep spec sic2 year pool dividend_df;
run;
data work.proc_r2_full;
    set work.response_full_fitstats;
    if upcase(strip(label2))='R-SQUARE';
    proc_r2=nvalue2;
    keep spec sic2 year pool proc_r2;
run;
data work.proc_r2_restricted;
    set work.response_restricted_fitstats;
    if upcase(strip(label2))='R-SQUARE';
    proc_r2=nvalue2;
    keep spec sic2 year pool proc_r2;
run;
data work.proc_r2_dividend;
    set work.dividend_fitstats;
    if upcase(strip(label2))='R-SQUARE';
    proc_r2=nvalue2;
    keep spec sic2 year pool proc_r2;
run;
proc sql;
    create table work.response_n as
    select spec,sic2,year,pool,count(*) as response_n
    from work.response_complete group by spec,sic2,year,pool;
    create table work.dividend_n as
    select spec,sic2,year,pool,count(*) as dividend_n
    from work.dividend_complete group by spec,sic2,year,pool;
    create table work.response_mean as
    select spec,sic2,year,pool,mean(r0) as mean_r0
    from work.response_complete group by spec,sic2,year,pool;
    create table work.response_tss as
    select c.spec,c.sic2,c.year,c.pool,count(*) as response_n,
           sum((c.r0-m.mean_r0)*(c.r0-m.mean_r0)) as total_ss
    from work.response_complete as c inner join work.response_mean as m
      on c.spec=m.spec and c.sic2=m.sic2 and c.year=m.year and c.pool=m.pool
    group by c.spec,c.sic2,c.year,c.pool;
    create table work.response_full_sse as
    select spec,sic2,year,pool,count(full_resid) as full_res_n,
           sum(full_resid*full_resid) as full_sse
    from work.response_full_resid group by spec,sic2,year,pool;
    create table work.response_restricted_sse as
    select spec,sic2,year,pool,count(restricted_resid) as restricted_res_n,
           sum(restricted_resid*restricted_resid) as restricted_sse
    from work.response_restricted_resid group by spec,sic2,year,pool;
    create table work.response_r2 as
    select t.spec,t.sic2,t.year,t.pool,t.response_n,t.total_ss,
           f.full_res_n,f.full_sse,r.restricted_res_n,r.restricted_sse,
           1-f.full_sse/t.total_ss as full_r2,
           1-r.restricted_sse/t.total_ss as restricted_r2
    from work.response_tss as t
    inner join work.response_full_sse as f
      on t.spec=f.spec and t.sic2=f.sic2 and t.year=f.year and t.pool=f.pool
    inner join work.response_restricted_sse as r
      on t.spec=r.spec and t.sic2=r.sic2 and t.year=r.year and t.pool=r.pool
    where t.total_ss>0 and t.response_n=f.full_res_n and t.response_n=r.restricted_res_n;
    create table work.dividend_mean as
    select spec,sic2,year,pool,mean(e0) as mean_e0
    from work.dividend_complete group by spec,sic2,year,pool;
    create table work.dividend_tss as
    select c.spec,c.sic2,c.year,c.pool,count(*) as dividend_n,
           sum((c.e0-m.mean_e0)*(c.e0-m.mean_e0)) as total_ss
    from work.dividend_complete as c inner join work.dividend_mean as m
      on c.spec=m.spec and c.sic2=m.sic2 and c.year=m.year and c.pool=m.pool
    group by c.spec,c.sic2,c.year,c.pool;
    create table work.dividend_sse as
    select spec,sic2,year,pool,count(dividend_resid) as dividend_res_n,
           sum(dividend_resid*dividend_resid) as dividend_sse
    from work.dividend_resid group by spec,sic2,year,pool;
    create table work.dividend_r2 as
    select t.spec,t.sic2,t.year,t.pool,t.dividend_n,t.total_ss,
           s.dividend_res_n,s.dividend_sse,
           1-s.dividend_sse/t.total_ss as fd
    from work.dividend_tss as t inner join work.dividend_sse as s
      on t.spec=s.spec and t.sic2=s.sic2 and t.year=s.year and t.pool=s.pool
    where t.total_ss>0 and t.dividend_n=s.dividend_res_n;
    create table work.response_full_r2 as
    select c.spec,c.sic2,c.year,c.pool,c.ferc,r.full_r2
    from work.response_full as c inner join work.response_r2 as r
      on c.spec=r.spec and c.sic2=r.sic2 and c.year=r.year and c.pool=r.pool;
    create table work.response_restricted_r2 as
    select c.spec,c.sic2,c.year,c.pool,r.restricted_r2
    from work.response_restricted as c inner join work.response_r2 as r
      on c.spec=r.spec and c.sic2=r.sic2 and c.year=r.year and c.pool=r.pool;
    create table work.dividend_fit_r2 as
    select c.spec,c.sic2,c.year,c.pool,r.fd
    from work.dividend_fit as c inner join work.dividend_r2 as r
      on c.spec=r.spec and c.sic2=r.sic2 and c.year=r.year and c.pool=r.pool;
    create table work.r2_compare as
    select r.spec,r.sic2,r.year,r.pool,
           r.full_r2,p.proc_r2 as full_proc_r2,
           r.restricted_r2,q.proc_r2 as restricted_proc_r2,
           d.fd,s.proc_r2 as dividend_proc_r2,
           rf.full_df,rr.restricted_df,rd.dividend_df
    from work.response_r2 as r
    left join work.proc_r2_full as p on r.spec=p.spec and r.sic2=p.sic2 and r.year=p.year and r.pool=p.pool
    left join work.proc_r2_restricted as q on r.spec=q.spec and r.sic2=q.sic2 and r.year=q.year and r.pool=q.pool
    left join work.dividend_r2 as d on r.spec=d.spec and r.sic2=d.sic2 and r.year=d.year and r.pool=d.pool
    left join work.proc_r2_dividend as s on r.spec=s.spec and r.sic2=s.sic2 and r.year=s.year and r.pool=s.pool
    left join work.rank_full as rf on r.spec=rf.spec and r.sic2=rf.sic2 and r.year=rf.year and r.pool=rf.pool
    left join work.rank_restricted as rr on r.spec=rr.spec and r.sic2=rr.sic2 and r.year=rr.year and r.pool=rr.pool
    left join work.rank_dividend as rd on r.spec=rd.spec and r.sic2=rd.sic2 and r.year=rd.year and r.pool=rd.pool;
quit;
proc sql;
    create table work.pool_response as
    select f.spec,f.sic2,f.year,f.pool,f.ferc,f.full_r2,r.restricted_r2,
           f.full_r2-r.restricted_r2 as finc,
           d.fd,rf.full_df,rr.restricted_df,rd.dividend_df,n.response_n,dn.dividend_n
    from work.response_full_r2 as f
    inner join work.response_restricted_r2 as r
      on f.spec=r.spec and f.sic2=r.sic2 and f.year=r.year and f.pool=r.pool
    inner join work.dividend_fit_r2 as d
      on f.spec=d.spec and f.sic2=d.sic2 and f.year=d.year and f.pool=d.pool
    inner join work.rank_full as rf
      on f.spec=rf.spec and f.sic2=rf.sic2 and f.year=rf.year and f.pool=rf.pool
    inner join work.rank_restricted as rr
      on f.spec=rr.spec and f.sic2=rr.sic2 and f.year=rr.year and f.pool=rr.pool
    inner join work.rank_dividend as rd
      on f.spec=rd.spec and f.sic2=rd.sic2 and f.year=rd.year and f.pool=rd.pool
    inner join work.response_n as n
      on f.spec=n.spec and f.sic2=n.sic2 and f.year=n.year and f.pool=n.pool
    inner join work.dividend_n as dn
      on f.spec=dn.spec and f.sic2=dn.sic2 and f.year=dn.year and f.pool=dn.pool
    where rf.full_df=7 and rr.restricted_df=1 and rd.dividend_df=4
      and n.response_n>8 and dn.dividend_n>5;
    create table work.panel0 as
    select h.spec,h.sic2,h.year,
           h.finc-l.finc as finc,h.ferc-l.ferc as ferc,
           h.full_r2-l.full_r2 as finc_highlow_r2,
           h.response_n,l.response_n as low_response_n,
           max(s.nselected)+min(s.nselected) as nselected,
           sqrt(max(s.nselected)+min(s.nselected)) as industry_structure,
           max(s.psi_pool)-min(s.psi_pool) as dpsi,
           max(st.mean_log_assets)-min(st.mean_log_assets) as dsize,
           max(st.log_mean_assets)-min(st.log_mean_assets) as dsize_logmean,
           max(st.diversification)-min(st.diversification) as ddiv,
           max(st.ve)-min(st.ve) as dve,
           max(st.beta_sd)-min(st.beta_sd) as dbeta,
           max(st.beta_var)-min(st.beta_var) as dbeta_var,
           max(st.beta_sd_conventional)-min(st.beta_sd_conventional) as dbeta_conventional,
           max(st.inst)-min(st.inst) as dins,
           max(st.rd_ratio)-min(st.rd_ratio) as drd,
           max(st.ret_weighted)-min(st.ret_weighted) as dpastret,
           h.fd-l.fd as dfd,
           h.full_r2 as high_full_r2,l.full_r2 as low_full_r2,
           h.restricted_r2 as high_restricted_r2,l.restricted_r2 as low_restricted_r2
    from work.pool_response as h inner join work.pool_response as l
      on h.spec=l.spec and h.sic2=l.sic2 and h.year=l.year and h.pool='H' and l.pool='L'
    inner join work.pool_psi as s on h.spec=s.spec and h.sic2=s.sic2 and h.year=s.year
    inner join work.pool_stats0 as st on h.spec=st.spec and h.sic2=st.sic2 and h.year=st.year
    group by h.spec,h.sic2,h.year,h.finc,l.finc,h.ferc,l.ferc,h.full_r2,l.full_r2,
             h.fd,l.fd,h.response_n,l.response_n,h.restricted_r2,l.restricted_r2;
quit;
data work.panel;
    set work.panel0;
    if nmiss(finc,ferc,dpsi,industry_structure,dsize,ddiv,dve,dbeta,dbeta_var,
             dins,drd,dpastret,dfd)=0;
    label finc='Difference in future earnings incremental R-squared, high minus low'
          ferc='Difference in future earnings response coefficient, high minus low'
          dpsi='Difference in relative firm-specific return variation'
          industry_structure='Square root of total high- and low-pool firms'
          dsize='Difference in mean log inflation-adjusted assets'
          dsize_logmean='Difference in log mean inflation-adjusted assets'
          ddiv='Difference in asset-weighted diversification'
          dve='Difference in five-year earnings-change volatility'
          dbeta='Difference in annual standard deviation of monthly betas'
          dbeta_var='Difference in annual variance of monthly betas'
          dins='Difference in asset-weighted institutional ownership'
          drd='Difference in asset-weighted R&D to assets'
          dpastret='Difference in prior-year value-weighted return'
          dfd='Difference in future-dividend explanatory power';
run;
data work.panel_fx work.panel_usd;
    set work.panel;
    if spec='FX' then output work.panel_fx;
    if spec='USD' then output work.panel_usd;
run;
proc sort data=work.panel_fx nodupkey; by sic2 year; run;
proc sort data=work.panel_usd nodupkey; by sic2 year; run;
data hand.industry_year_fx; set work.panel_fx; run;
data hand.industry_year_usd; set work.panel_usd; run;

/* Diagnostics are aggregates only: source currency and rate coverage, historical
   security currency, weekly and regression attrition, and the two conventions. */
proc sql;
    title 'Annual record, segment, link, name, and currency stages';
    select f.fyear,count(*) as annual_records,
           sum(not missing(s.gvkey)) as segment_matched,
           sum(l.npermno=1) as one_dated_permno,
           sum(l.npermno>1) as ambiguous_dated_permno,
           sum(n.n_cusip=1) as one_historical_common_cusip,
           sum(n.n_cusip>1) as ambiguous_historical_cusip,
           sum(f.fx_record_ok) as fx_supported,
           sum(f.usd_record_ok) as usd_only
    from work.funda_rate as f
    left join work.seg_primary as s on f.gvkey=s.gvkey and f.datadate=s.datadate
    left join work.linkn as l on f.fkey=l.fkey
    left join work.annual_name_one as n on f.fkey=n.fkey
    group by f.fyear;
    select count(*) as ambiguous_compustat_gvkey_dates,
           sum(n-1) as excess_compustat_rows_removed
    from work.funda_dup;
    select count(*) as ambig_compustat_fy,
           sum(n-1) as excess_fiscal_year_rows_removed
    from work.funda_fyear_dup;
    title 'Segment ranking support and name uniqueness';
    select year(e.datadate) as year,count(*) as segment_gvkey_dates,
           sum(c.gvkey is not missing) as fully_ranked_gvkey_dates
    from work.seg_expected as e left join work.seg_complete as c
      on e.gvkey=c.gvkey and e.datadate=c.datadate
    group by calculated year;
    title 'Annual history and currency-contiguous changes';
    select fyear,count(*) as annual_series_rows,
           sum(fx_record_ok) as fx_supported_rows,
           sum(usd_record_ok) as usd_only_rows,
           sum(fx_contiguous=1) as fx_contiguous_change_rows,
           sum(fx_e_contiguous=1) as fx_stable_e_changes,
           sum(fx_contiguous=1 and fx_e_contiguous ne 1) as fx_reporting_currency_changes,
           sum(usd_contiguous=1) as usd_contiguous_change_rows,
           sum(usd_e_contiguous=1) as usd_stable_e_changes
    from work.annual_change group by fyear;
    title 'Full-year weekly-return screen';
    select year,min(market_weeks) as expected_market_weeks,
           count(*) as weekly_firm_years,
           sum(nweeks=market_weeks) as full_year_firm_years,
           sum(market_max=market_min) as zero_market_variation,
           sum(industry_max=industry_min) as zero_industry_variation
    from work.weekly_n group by year;
    select f.spec,f.year,count(*) as eligible_target_firm_years,
           sum(not missing(n.nweeks) and n.nweeks=n.market_weeks) as full_year_target_firm_years
    from work.firm_history as f left join work.weekly_n as n
      on f.permno=n.permno and f.year=n.year and f.sic2=n.sic2
    group by f.spec,f.year;
    select year,count(*) as full_psi_firm_years
    from work.psi group by year;
    title 'Weekly full-rank and positive-variation support';
    select year,count(*) as full_weekly_rank2_fits,
           sum(nweeks>=40) as fits_with_at_least_40_weeks
    from work.week_fit group by year;
    select year,count(*) as synchronicity_firm_years,
           sum(tss>0 and nfit=expected_weeks) as complete_positive_tss_fits
    from work.psi group by year;
    title 'Four-digit selection and high/low pool counts';
    select spec,year,count(*) as eligible_firm_years,
           count(distinct sic4) as four_digit_industries
    from work.firmpsi group by spec,year;
    select spec,year,pool,count(*) as selected_firms,
           count(distinct sic4) as n_sic4
    from work.pools group by spec,year,pool;
    title 'Response-model rank and complete-case coverage';
    select spec,year,pool,count(*) as full_model_groups,
           sum(full_df=7) as full_rank_groups
    from work.rank_full group by spec,year,pool;
    select spec,year,pool,count(*) as restricted_model_groups,
           sum(restricted_df=1) as restricted_rank_groups
    from work.rank_restricted group by spec,year,pool;
    select spec,year,pool,count(*) as dividend_model_groups,
           sum(dividend_df=4) as dividend_rank_groups
    from work.rank_dividend group by spec,year,pool;
    select spec,year,pool,count(*) as response_complete_firm_rows
    from work.response_complete group by spec,year,pool;
    select spec,year,pool,count(*) as dividend_complete_firm_rows
    from work.dividend_complete group by spec,year,pool;
    title 'Twelve monthly beta coverage';
    select spec,year,count(*) as target_firms,
           sum(not missing(beta_sd)) as full_printed_beta_years,
           sum(not missing(beta_sd_conventional)) as full_conventional_beta_years
    from work.firm_history group by spec,year;
    title 'Monthly beta estimation and exact zero-variation checks';
    select n.fyear,count(*) as monthly_groups,
           sum(n.nobs<=2) as fewer_than_three_daily_returns,
           sum(n.gap_max=n.gap_min) as zero_printed_market_variation,
           sum(n.mktx_max=n.mktx_min) as zero_conv_market_var,
           sum(case when n.nobs>2 and n.gap_max>n.gap_min and not missing(p.beta_print)
                    then 1 else 0 end) as fullrank_printed_slopes,
           sum(case when n.nobs>2 and n.mktx_max>n.mktx_min and not missing(c.beta_conventional)
                    then 1 else 0 end) as fullrank_conv_slopes
    from work.beta_n as n
    left join work.beta_print as p
      on n.permno=p.permno and n.fyear=p.fyear and n.month=p.month
    left join work.beta_conventional as c
      on n.permno=c.permno and n.fyear=c.fyear and n.month=c.month
    group by n.fyear;
    select fyear,count(*) as annual_beta_groups,
           sum(n_beta=12) as twelve_month_printed_beta_groups,
           sum(n_beta_conventional=12) as full_12m_conv_beta
    from work.beta_year group by fyear;
    title 'Residual-based versus PROC REG R-squared checks';
    select count(*) as response_group_comparisons,
           sum(not missing(full_proc_r2)) as full_proc_r2_available,
           sum(not missing(restricted_proc_r2)) as restricted_proc_r2_available,
           sum(not missing(dividend_proc_r2)) as dividend_proc_r2_available,
           max(abs(full_r2-full_proc_r2)) as max_abs_full_r2_difference,
           max(abs(restricted_r2-restricted_proc_r2)) as max_abs_restricted_r2_difference,
           max(abs(fd-dividend_proc_r2)) as max_abs_dividend_r2_difference,
           sum(abs(full_r2-full_proc_r2)>1e-8) as full_r2_diff_over_1e8,
           sum(abs(restricted_r2-restricted_proc_r2)>1e-8) as restricted_r2_diff_over_1e8,
           sum(abs(fd-dividend_proc_r2)>1e-8) as dividend_r2_diff_over_1e8,
           sum(full_df=7 and restricted_df=1 and dividend_df=4) as fully_ranked_comparisons,
           max(case when full_df=7 and restricted_df=1 and dividend_df=4
                    then abs(full_r2-full_proc_r2) else . end) as max_full_r2_diff_ranked,
           max(case when full_df=7 and restricted_df=1 and dividend_df=4
                    then abs(restricted_r2-restricted_proc_r2) else . end) as max_rest_r2_diff_ranked,
           max(case when full_df=7 and restricted_df=1 and dividend_df=4
                    then abs(fd-dividend_proc_r2) else . end) as max_div_r2_diff_ranked,
           sum(full_df=7 and restricted_df=1 and dividend_df=4
               and abs(fd-dividend_proc_r2)>1e-8) as ranked_div_r2_diff_over_1e8
    from work.r2_compare;
    title 'Dated holdings match and ownership units';
    select count(*) as source_manager_security_rows from work.tfn0;
    select count(*) as exact_duplicate_rows_removed from work.tfn_exact_dups;
    select count(*) as manager_security_vintages,
           sum(nperm>1) as ambiguous_name_permnos,
           sum(n_share_values>1) as conflicting_share_values,
           sum(name_rows>1) as repeated_name_candidates
    from work.hold_key;
    select count(*) as historical_name_matches,
           count(distinct cusip_key) as historical_cusips
    from work.hold_cand;
    select count(*) as final_manager_security_quarters,
           sum(owner_rate>=0 and owner_rate<=1) as rate_between_zero_one,
           sum(owner_rate>1) as rate_above_one,
           min(owner_rate) as min_rate,median(owner_rate) as median_rate,
           max(owner_rate) as max_rate,
           median(owner_rate_if_shares_in_1000s) as median_if_shares_in_1000s
    from work.hold_final;
    title 'Currency and date coverage by fiscal year';
    select fyear,curcd,priceccy,divccy,count(*) as firm_years,
           sum(fx_record_ok) as fx_supported,
           sum(usd_record_ok) as usd_only,
           sum(missing(priceccy)) as no_price_currency,
           sum(missing(divccy)) as no_dividend_currency,
           sum(missing(report_fx_date)) as no_report_daily_quote,
           sum(missing(price_fx_date)) as no_price_daily_quote
    from work.funda_rate group by fyear,curcd,priceccy,divccy;
    title 'Final panel coverage under the two currency conventions';
    select 'FX-supported' as currency_sample length=16,count(*) as industry_years,
           count(distinct year) as years,min(year) as first_year,max(year) as last_year
    from work.panel_fx
    union all
    select 'USD-only',count(*),count(distinct year),min(year),max(year)
    from work.panel_usd;
    title 'Matched high-low pairs before and after common-control completeness';
    select p.spec,count(*) as paired_groups,
           sum(nmiss(p.finc,p.ferc,p.dpsi,p.industry_structure,p.dsize,p.ddiv,p.dve,
                     p.dbeta,p.dbeta_var,p.dins,p.drd,p.dpastret,p.dfd)=0) as complete_controls,
           sum(nmiss(p.finc,p.ferc,p.dpsi,p.industry_structure,p.dsize,p.ddiv,p.dve,
                     p.dbeta,p.dbeta_var,p.dins,p.drd,p.dpastret,p.dfd)>0) as missing_any_control,
           sum(missing(p.dbeta)) as missing_beta,
           sum(missing(p.dins)) as missing_inst,
           sum(missing(p.dfd)) as missing_dividend_fit
    from work.panel0 as p group by p.spec;
    select p.spec,p.year,count(*) as paired_groups,
           sum(nmiss(p.finc,p.ferc,p.dpsi,p.industry_structure,p.dsize,p.ddiv,p.dve,
                     p.dbeta,p.dbeta_var,p.dins,p.drd,p.dpastret,p.dfd)=0) as complete_controls
    from work.panel0 as p group by p.spec,p.year;
    title 'Full-rank and complete-case response groups';
    select spec,year,pool,count(*) as pool_regressions,
           sum(full_df=7) as full_rank,
           sum(restricted_df=1) as restricted_rank,
           sum(dividend_df=4) as dividend_rank,
           min(response_n) as min_response_n,
           min(dividend_n) as min_dividend_n
    from work.pool_response group by spec,year,pool;
    title 'Final estimation panel by year and currency convention';
    select spec,year,count(*) as industry_years,
           count(distinct sic2) as industries
    from work.panel group by spec,year;
    title;
quit;

proc export data=work.panel_fx outfile='data/panel_fx_aggregate.csv' dbms=csv replace; run;
proc export data=work.panel_usd outfile='data/panel_usd_aggregate.csv' dbms=csv replace; run;
