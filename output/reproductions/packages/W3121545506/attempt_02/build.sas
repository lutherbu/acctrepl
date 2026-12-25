options errorabend linesize=180 nodate nonumber;
%let root=%sysget(ACCTREPL_SAS_ROOT);

libname aa "&root./audit/audit_comp" access=readonly;
libname comp "&root./comp/d_na" access=readonly;
libname co "&root./comp/d_na/company" access=readonly;
libname seg "&root./comp/d_seghist" access=readonly;
libname sec "&root./sec/common" access=readonly;
libname ni "&root./tfn/sdc_ni" access=readonly;
libname ma "&root./tfn/sdc_ma" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname crspstk "&root./crsp/a_stock" access=readonly;
libname data "data";

data fee0;
    set aa.feed03_audit_fees(
        keep=COMPANY_FKEY AUDITOR_FKEY AUDIT_GIG_KEY FISCAL_YEAR
             FISCAL_YEAR_ENDED AUDIT_FEES CURRENCY_CODE_FKEY RESTATEMENT
             FILE_DATE
        where=(2000 <= FISCAL_YEAR and FISCAL_YEAR <= 2010));
    fee_id = _N_;
    cik_num = input(strip(COMPANY_FKEY), ?? best32.);
    fye = FISCAL_YEAR_ENDED;
    year = FISCAL_YEAR;
    if cik_num > 0 and fye > 0 and AUDIT_FEES > 0
       and upcase(strip(CURRENCY_CODE_FKEY)) = 'USD';
    format fye FILE_DATE yymmdd10.;
run;

proc sql;
    create table fee_key_counts as
    select cik_num, fye, count(*) as n_rows,
           count(distinct AUDIT_GIG_KEY) as n_gigs
    from fee0
    group by cik_num, fye;
    create table fee1 as
    select a.*
    from fee0 as a inner join fee_key_counts as b
      on a.cik_num=b.cik_num and a.fye=b.fye
    where b.n_rows=1 and not missing(a.AUDITOR_FKEY);
quit;

data funda0;
    set comp.funda(
        keep=gvkey cik datadate fyear indfmt consol popsrc datafmt curcd sich
             at sale act lct invt rect dlc dltt ceq mkvalt oiadp ib ni emp auop
        where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
               and 1998 <= fyear and fyear <= 2011));
    cik_num = input(strip(cik), ?? best32.);
run;

data link0;
    set sec.wciklink_gvkey(
        keep=cik gvkey link_start_date link_end_date);
    cik_num = input(strip(cik), ?? best32.);
    if cik_num > 0 and not missing(gvkey);
run;
proc sort data=link0 nodupkey;
    by cik_num gvkey link_start_date link_end_date;
run;

proc sql;
    create table mapcand_all as
    select f.fee_id, f.cik_num, f.AUDITOR_FKEY, f.AUDIT_GIG_KEY,
           f.FISCAL_YEAR, f.fye, f.FILE_DATE, f.AUDIT_FEES,
           f.CURRENCY_CODE_FKEY, f.RESTATEMENT,
           c.gvkey, c.fyear, c.datadate, c.indfmt, c.consol, c.popsrc,
           c.datafmt, c.curcd, c.sich, c.at, c.sale, c.act, c.lct, c.invt,
           c.rect, c.dlc, c.dltt, c.ceq, c.mkvalt, c.oiadp, c.ib, c.ni,
           c.emp, c.auop,
           abs(c.datadate-f.fye) as link_dist
    from fee1 as f inner join link0 as l
      on f.cik_num=l.cik_num and f.fye>=l.link_start_date
         and (missing(l.link_end_date) or f.fye<=l.link_end_date)
    inner join funda0 as c
      on l.gvkey=c.gvkey and c.at>0 and abs(c.datadate-f.fye)<=31;
    create table currsupport as
    select fee_id, 1 as has_any,
           max(upcase(strip(curcd))='USD') as has_usd
    from mapcand_all group by fee_id;
    create table currsupport_all as
    select f.fee_id, coalesce(c.has_any,0) as has_any,
           coalesce(c.has_usd,0) as has_usd
    from fee1 as f left join currsupport as c on f.fee_id=c.fee_id;
    create table mapcand0 as
    select * from mapcand_all where upcase(strip(curcd))='USD';
quit;
proc sort data=mapcand0 nodupkey;
    by fee_id gvkey datadate;
run;
proc sql;
    create table mindist as
    select fee_id, min(link_dist) as link_dist
    from mapcand0 group by fee_id;
quit;
proc sql;
    create table mapnear0 as
    select a.*
    from mapcand0 as a inner join mindist as b
      on a.fee_id=b.fee_id and a.link_dist=b.link_dist;
quit;
proc sort data=mapnear0 nodupkey;
    by fee_id gvkey datadate;
run;
proc sql;
    create table mapcount as
    select fee_id, count(*) as n_candidates
    from mapnear0 group by fee_id;
    create table mapnear1 as
    select a.*
    from mapnear0 as a inner join mapcount as b
      on a.fee_id=b.fee_id and b.n_candidates=1;
    create table firmyear_counts as
    select gvkey, FISCAL_YEAR, count(*) as n_fy
    from mapnear1 group by gvkey, FISCAL_YEAR;
    create table base0 as
    select a.*
    from mapnear1 as a inner join firmyear_counts as b
      on a.gvkey=b.gvkey and a.FISCAL_YEAR=b.FISCAL_YEAR
    where b.n_fy=1;
quit;

data base0;
    set base0;
    prev_date = intnx('year', fye, -1, 'same');
    prev2_date = intnx('year', fye, -2, 'same');
    fy_start = prev_date + 1;
    format prev_date prev2_date fy_start yymmdd10.;
run;

proc sql;
    create table lag1curr0 as
    select b.fee_id, 1 as has_any_lag1,
           max(upcase(strip(p.curcd))='USD') as has_usd_lag1
    from base0 as b inner join funda0 as p
      on b.gvkey=p.gvkey and p.fyear=b.fyear-1
         and abs(p.datadate-b.prev_date)<=31
    group by b.fee_id;
    create table lag2curr0 as
    select b.fee_id, 1 as has_any_lag2,
           max(upcase(strip(p.curcd))='USD') as has_usd_lag2
    from base0 as b inner join funda0 as p
      on b.gvkey=p.gvkey and p.fyear=b.fyear-2
         and abs(p.datadate-b.prev2_date)<=31
    group by b.fee_id;
    create table lagcurr_all as
    select b.fee_id, coalesce(a.has_any_lag1,0) as has_any_lag1,
           coalesce(a.has_usd_lag1,0) as has_usd_lag1,
           coalesce(c.has_any_lag2,0) as has_any_lag2,
           coalesce(c.has_usd_lag2,0) as has_usd_lag2
    from base0 as b left join lag1curr0 as a on b.fee_id=a.fee_id
    left join lag2curr0 as c on b.fee_id=c.fee_id;
    create table lag1cand0 as
    select b.fee_id, p.datadate, p.at as lag_at, p.ib as lag_ib1,
           abs(p.datadate-b.prev_date) as dist
    from base0 as b inner join funda0 as p
      on b.gvkey=p.gvkey and p.fyear=b.fyear-1
         and p.curcd=b.curcd and upcase(strip(p.curcd))='USD'
         and abs(p.datadate-b.prev_date)<=31;
    create table lag2cand0 as
    select b.fee_id, p.datadate, p.ib as lag_ib2,
           abs(p.datadate-b.prev2_date) as dist
    from base0 as b inner join funda0 as p
      on b.gvkey=p.gvkey and p.fyear=b.fyear-2
         and p.curcd=b.curcd and upcase(strip(p.curcd))='USD'
         and abs(p.datadate-b.prev2_date)<=31;
quit;
proc sort data=lag1cand0 nodupkey;
    by fee_id datadate;
run;
proc sort data=lag2cand0 nodupkey;
    by fee_id datadate;
run;
proc sql;
    create table lag1mind as
    select fee_id, min(dist) as dist from lag1cand0 group by fee_id;
    create table lag2mind as
    select fee_id, min(dist) as dist from lag2cand0 group by fee_id;
    create table lag1near0 as
    select a.* from lag1cand0 as a inner join lag1mind as b
      on a.fee_id=b.fee_id and a.dist=b.dist;
    create table lag2near0 as
    select a.* from lag2cand0 as a inner join lag2mind as b
      on a.fee_id=b.fee_id and a.dist=b.dist;
quit;
proc sort data=lag1near0 nodupkey;
    by fee_id datadate;
run;
proc sort data=lag2near0 nodupkey;
    by fee_id datadate;
run;
proc sql;
    create table lag1cnt as
    select fee_id, count(*) as n from lag1near0 group by fee_id;
    create table lag2cnt as
    select fee_id, count(*) as n from lag2near0 group by fee_id;
    create table lag1 as
    select a.fee_id, a.lag_at, a.lag_ib1
    from lag1near0 as a inner join lag1cnt as b
      on a.fee_id=b.fee_id and b.n=1;
    create table lag2 as
    select a.fee_id, a.lag_ib2
    from lag2near0 as a inner join lag2cnt as b
      on a.fee_id=b.fee_id and b.n=1;
quit;

data seg_all;
    set seg.wrds_segmerged(
        keep=gvkey datadate srcdate stype sid sales curcds geotp
        where=(datadate>='01JAN1998'd and datadate<='31DEC2011'd
               and stype in ('BUSSEG','GEOSEG')));
run;
proc sql;
    create table geo_vintage as
    select gvkey, datadate, count(distinct srcdate) as n_srcdate
    from seg_all where stype='GEOSEG'
    group by gvkey, datadate;
    create table linked_geo_vintage as
    select b.fee_id, count(distinct s.srcdate) as n_srcdate
    from base0 as b inner join seg_all as s
      on b.gvkey=s.gvkey and b.datadate=s.datadate and s.stype='GEOSEG'
    group by b.fee_id;
quit;
proc sql;
    select count(*) as geo_firmyears,
           sum(n_srcdate=1) as one_source_date,
           sum(n_srcdate>1) as multiple_source_dates,
           max(n_srcdate) as max_source_dates
    from geo_vintage;
    select count(*) as linked_fee_rows_with_geo,
           sum(n_srcdate=1) as one_source_date,
           sum(n_srcdate>1) as multiple_source_dates,
           max(n_srcdate) as max_source_dates
    from linked_geo_vintage;
quit;
data seg0;
    set seg_all;
    if srcdate=datadate;
run;
proc sql;
    create table bus0 as
    select m.fee_id, count(distinct s.sid) as bus_n
    from base0 as m left join seg0 as s
      on m.gvkey=s.gvkey and m.datadate=s.datadate
         and s.stype='BUSSEG' and not missing(s.sid)
    group by m.fee_id;
    create table geo0 as
    select m.fee_id,
           sum(case when s.stype='GEOSEG' and s.geotp='3'
                         and not missing(s.sales) then s.sales else 0 end)
               as foreign_sales,
           sum(case when s.stype='GEOSEG' and s.geotp in ('2','3')
                         and not missing(s.sales) then 1 else 0 end)
               as geo_n
    from base0 as m left join seg0 as s
      on m.gvkey=s.gvkey and m.datadate=s.datadate
         and s.curcds=m.curcd
    group by m.fee_id;
quit;
proc sql;
    create table segmax0 as
    select gvkey, datadate, stype, max(srcdate) as latest_src
    from seg_all group by gvkey, datadate, stype;
    create table seglatest0 as
    select s.*
    from seg_all as s inner join segmax0 as m
      on s.gvkey=m.gvkey and s.datadate=m.datadate
         and s.stype=m.stype and s.srcdate=m.latest_src;
    create table bus_latest0 as
    select m.fee_id, count(distinct s.sid) as bus_n_latest
    from base0 as m left join seglatest0 as s
      on m.gvkey=s.gvkey and m.datadate=s.datadate
         and s.stype='BUSSEG' and not missing(s.sid)
    group by m.fee_id;
    create table geo_latest0 as
    select m.fee_id,
           sum(case when s.stype='GEOSEG' and s.geotp='3'
                         and not missing(s.sales) then s.sales else 0 end)
               as foreign_sales_latest,
           sum(case when s.stype='GEOSEG' and s.geotp in ('2','3')
                         and not missing(s.sales) then 1 else 0 end)
               as geo_n_latest
    from base0 as m left join seglatest0 as s
      on m.gvkey=s.gvkey and m.datadate=s.datadate
         and s.curcds=m.curcd
    group by m.fee_id;
quit;

data aud0;
    set aa.feed01_auditors(keep=AUDITOR_KEY AUDITOR_NAME);
    family=0;
    if index(upcase(AUDITOR_NAME),'ANDERSEN')>0 then family=2;
    else if index(upcase(AUDITOR_NAME),'DELOITTE')>0
         or index(upcase(AUDITOR_NAME),'ERNST')>0
         or index(upcase(AUDITOR_NAME),'KPMG')>0
         or index(upcase(AUDITOR_NAME),'PRICE WATERHOUSE')>0
         or index(upcase(AUDITOR_NAME),'PRICEWATERHOUSE')>0
         or index(upcase(AUDITOR_NAME),'COOPERS')>0
         or index(upcase(AUDITOR_NAME),'PWC')>0 then family=1;
run;
proc sql;
    create table audmap as
    select AUDITOR_KEY, count(distinct AUDITOR_NAME) as n_names,
           min(family) as fmin, max(family) as fmax
    from aud0 group by AUDITOR_KEY;
quit;
data audmap;
    set audmap;
    if n_names=1 or fmin=fmax then family=fmin;
    else family=.;
    keep AUDITOR_KEY family;
run;

data hist0;
    set aa.feed08_auditor_during(
        keep=COMPANY_FKEY AUDITOR_FKEY EVENT_DATE
             DEDUCED_BEGIN_DATE DEDUCED_END_DATE);
    cik_num=input(strip(COMPANY_FKEY), ?? best32.);
    hstart=DEDUCED_BEGIN_DATE;
    hrawend=DEDUCED_END_DATE;
    if cik_num>0 and not missing(AUDITOR_FKEY) and not missing(hstart);
run;
proc sql;
    create table hmatch0 as
    select m.fee_id, m.fye, m.FILE_DATE,
           h.hstart, h.hrawend
    from base0 as m inner join hist0 as h
      on m.cik_num=h.cik_num and m.AUDITOR_FKEY=h.AUDITOR_FKEY
    where not missing(m.FILE_DATE) and h.hstart<=m.fye
      and h.hstart<=m.FILE_DATE
      and (missing(h.EVENT_DATE) or h.EVENT_DATE<=m.FILE_DATE);
quit;
data hmatch0;
    set hmatch0;
    hend=hrawend;
    if missing(hend) or hend>FILE_DATE then hend=FILE_DATE;
    if hend>=hstart;
    format hstart hend yymmdd10.;
run;
proc sort data=hmatch0;
    by fee_id hstart hend;
run;
data hclusters;
    set hmatch0;
    by fee_id;
    retain run_start run_end;
    if first.fee_id then do;
        run_start=hstart;
        run_end=hend;
    end;
    else if hstart<=run_end+1 then do;
        if hend>run_end then run_end=hend;
    end;
    else do;
        output;
        run_start=hstart;
        run_end=hend;
    end;
    if last.fee_id then output;
    keep fee_id fye run_start run_end;
    format run_start run_end fye yymmdd10.;
run;
proc sql;
    create table activehist0 as
    select * from hclusters where run_start<=fye and run_end>=fye;
    create table activehistcnt as
    select fee_id, count(*) as n from activehist0 group by fee_id;
    create table tenure as
    select a.fee_id,
           year(a.fye)-year(a.run_start)+1 as client_years
    from activehist0 as a inner join activehistcnt as b
      on a.fee_id=b.fee_id and b.n=1;
quit;

data cus0;
    set sec.wciklink_cusip(
        keep=CIK CUSIP CUSIP_FULL CIKDATE1 CIKDATE2 VALIDATED
        where=(VALIDATED=3));
    cik_num=input(strip(CIK), ?? best32.);
    length issuer $6;
    issuer=substr(upcase(strip(CUSIP)),1,6);
    lo=CIKDATE1;
    hi=CIKDATE2;
    if cik_num>0 and lengthn(issuer)=6 and not missing(lo);
run;
proc sort data=cus0 nodupkey;
    by cik_num issuer lo hi;
run;
proc sql;
    create table rowcu0 as
    select distinct b.fee_id, c.issuer, c.lo, c.hi
    from base0 as b inner join cus0 as c
      on b.cik_num=c.cik_num and c.lo<=b.fye
         and (missing(c.hi) or c.hi>=b.fy_start);
    create table cusupport as
    select fee_id, count(distinct issuer) as n_cusip
    from rowcu0 group by fee_id;
quit;

data ccm0;
    set ccm.ccmxpf_linktable(
        keep=gvkey lpermno linktype linkprim linkdt linkenddt);
    if linkprim in ('P','C') and linktype in ('LC','LU') and lpermno>0;
run;
data dsen0;
    set crspstk.dsenames(keep=permno ncusip namedt nameendt);
    length issuer $6;
    if lengthn(strip(ncusip))=8;
    issuer=substr(upcase(strip(ncusip)),1,6);
    if (missing(namedt) or namedt<='31DEC2011'd)
       and (missing(nameendt) or nameendt>='01JAN1998'd);
run;
proc sql;
    create table altvia0 as
    select distinct b.fee_id, n.issuer,
           max(coalesce(l.linkdt,b.fy_start),
               coalesce(n.namedt,b.fy_start),b.fy_start) as lo,
           min(coalesce(l.linkenddt,b.fye),
               coalesce(n.nameendt,b.fye),b.fye) as hi
    from base0 as b inner join ccm0 as l on b.gvkey=l.gvkey
    inner join dsen0 as n on l.lpermno=n.permno
    where calculated lo<=calculated hi;
    create table altcnt0 as
    select fee_id, count(distinct issuer) as n_alt
    from altvia0 group by fee_id;
    create table sdcroute_counts as
    select b.fee_id, coalesce(o.n_cusip,0) as n_cusip,
           coalesce(a.n_alt,0) as n_alt
    from base0 as b left join cusupport as o on b.fee_id=o.fee_id
    left join altcnt0 as a on b.fee_id=a.fee_id;
    create table altadded0 as
    select v.fee_id, v.issuer, v.lo, v.hi
    from altvia0 as v inner join sdcroute_counts as c on v.fee_id=c.fee_id
    where c.n_cusip=0 and c.n_alt=1;
    create table oldunique0 as
    select v.fee_id, max(v.issuer) as old_issuer
    from rowcu0 as v inner join sdcroute_counts as c on v.fee_id=c.fee_id
    where c.n_cusip=1 group by v.fee_id;
    create table altunique0 as
    select v.fee_id, max(v.issuer) as alt_issuer
    from altvia0 as v inner join sdcroute_counts as c on v.fee_id=c.fee_id
    where c.n_alt=1 group by v.fee_id;
    create table unique_compare0 as
    select o.fee_id, o.old_issuer, a.alt_issuer,
           (o.old_issuer=a.alt_issuer) as issuer_agrees
    from oldunique0 as o inner join altunique0 as a on o.fee_id=a.fee_id;
    create table routeall as
    select distinct fee_id, issuer, lo, hi from rowcu0
    union
    select distinct fee_id, issuer, lo, hi from altadded0;
    create table sdc_support as
    select b.fee_id, c.n_cusip, c.n_alt,
           case when c.n_cusip>0 then c.n_cusip
                when c.n_alt=1 then 1 else 0 end as n_sdcissuer
    from base0 as b left join sdcroute_counts as c on b.fee_id=c.fee_id;
    create table alt_fy_detail as
    select b.fee_id, b.fy_start, b.fye, v.issuer, v.lo, v.hi,
           max(case when v.lo<=b.fy_start and v.hi>=b.fye then 1 else 0 end)
               as covers_full_year,
           max(case when v.lo<=b.fye and v.hi>=b.fye then 1 else 0 end)
               as covers_fye
    from base0 as b inner join altvia0 as v on b.fee_id=v.fee_id
    group by b.fee_id, b.fy_start, b.fye, v.issuer, v.lo, v.hi;
quit;
proc sql;
    select sum(n_cusip>0) as sec_cusip_fy_support,
           sum(n_alt>0) as ccm_ncusip_fy_support,
           sum(n_cusip=0 and n_alt=1) as added_unique,
           sum(n_cusip=0 and n_alt>1) as added_ambiguous,
           sum(n_cusip=0 and n_alt=0) as unsupported,
           sum(n_cusip=1 and n_alt=1) as unique_on_both
    from sdcroute_counts;
    select sum(issuer_agrees) as unique_agree,
           sum(not issuer_agrees) as unique_conflict
    from unique_compare0;
    select count(distinct d.fee_id) as added_with_full_fy_link
    from alt_fy_detail as d inner join sdcroute_counts as c
      on d.fee_id=c.fee_id
    where c.n_cusip=0 and c.n_alt=1 and d.covers_full_year=1;
    select count(distinct d.fee_id) as added_with_fy_close_link
    from alt_fy_detail as d inner join sdcroute_counts as c
      on d.fee_id=c.fee_id
    where c.n_cusip=0 and c.n_alt=1 and d.covers_fye=1;
quit;

data ma0;
    set ma.wrds_ma_details(
        keep=MASTER_DEAL_NO DATEANN DATEEFF STATUS ACUSIP MASTER_CUSIP
        where=(DATEEFF>='01JAN1998'd and DATEEFF<='31DEC2011'd
               and upcase(strip(STATUS))='COMPLETED'));
    length acq target $6;
    acq=substr(upcase(strip(ACUSIP)),1,6);
    target=substr(upcase(strip(MASTER_CUSIP)),1,6);
    if lengthn(acq)=6 or lengthn(target)=6;
run;
data maevents0;
    set ma0;
    length issuer $6 role $1;
    if lengthn(acq)=6 then do;
        issuer=acq;
        role='A';
        output;
    end;
    if lengthn(target)=6 then do;
        issuer=target;
        role='T';
        output;
    end;
    keep MASTER_DEAL_NO DATEANN DATEEFF issuer role;
run;
proc sql;
    create table mahits_strict0 as
    select distinct b.fee_id, e.role
    from base0 as b inner join routeall as c on b.fee_id=c.fee_id
    inner join maevents0 as e on e.issuer=c.issuer
    where e.DATEEFF>=c.lo and (missing(c.hi) or e.DATEEFF<=c.hi)
      and e.DATEEFF>intnx('year',b.fye,-1,'same') and e.DATEEFF<=b.fye
      and not missing(e.issuer);
    create table mahits_fy0 as
    select distinct b.fee_id, e.role
    from base0 as b inner join routeall as c on b.fee_id=c.fee_id
    inner join maevents0 as e on e.issuer=c.issuer
    where e.DATEEFF>intnx('year',b.fye,-1,'same') and e.DATEEFF<=b.fye
      and not missing(e.issuer);
    create table maagg_strict0 as
    select fee_id, max(role='A') as ma_acq,
           max(role='T') as ma_target
    from mahits_strict0 group by fee_id;
    create table maagg_fy0 as
    select fee_id, max(role='A') as ma_acq_fy,
           max(role='T') as ma_target_fy
    from mahits_fy0 group by fee_id;
    create table maflag0 as
    select b.fee_id, coalesce(s.ma_acq,0) as ma_acq,
           coalesce(s.ma_target,0) as ma_target,
           coalesce(y.ma_acq_fy,0) as ma_acq_fy,
           coalesce(y.ma_target_fy,0) as ma_target_fy
    from base0 as b left join maagg_strict0 as s on b.fee_id=s.fee_id
    left join maagg_fy0 as y on b.fee_id=y.fee_id;
quit;

data ni0;
    set ni.wrds_ni_details(
        keep=MASTER_DEAL_NO MASTER_DEAL_DATE CUSIP IPO SECURITY MARKET
             PRIMARYSHARES WITHDRAWN_DATE SETTLEMENT_DATE FILINGDATE IPODATE
        where=(MASTER_DEAL_DATE>='01JAN1998'd
               and MASTER_DEAL_DATE<='31DEC2011'd));
    length issuer $6;
    issuer=substr(upcase(strip(CUSIP)),1,6);
    public_market=(upcase(strip(MARKET)) in
        ('U.S. PUBLIC','EURO PUBLIC','FOREIGN PUBLIC','CAN. PUBLIC'));
    common_security=(index(upcase(SECURITY),'COMMON')>0
                     or index(upcase(SECURITY),'ORD/COMMON')>0);
    debt_security=(index(upcase(SECURITY),'NOTE')>0
                   or index(upcase(SECURITY),'NTS')>0
                   or index(upcase(SECURITY),'BOND')>0
                   or index(upcase(SECURITY),'DEBENT')>0
                   or index(upcase(SECURITY),'COMMERCIAL PAPER')>0);
    completed=(not missing(SETTLEMENT_DATE) and missing(WITHDRAWN_DATE));
    if lengthn(issuer)=6 and completed and public_market;
run;
proc sql;
    create table nifeat0 as
    select b.fee_id,
           max(case when upcase(strip(d.IPO))='YES' and d.common_security=1
                         and d.PRIMARYSHARES>0 and d.MASTER_DEAL_DATE>=c.lo
                         and (missing(c.hi) or d.MASTER_DEAL_DATE<=c.hi)
                    then 1 else 0 end) as ipo_event,
           max(case when upcase(strip(d.IPO))='NO' and d.common_security=1
                         and d.PRIMARYSHARES>0 and d.MASTER_DEAL_DATE>=c.lo
                         and (missing(c.hi) or d.MASTER_DEAL_DATE<=c.hi)
                    then 1 else 0 end) as seo_event,
           max(case when d.debt_security=1 and d.MASTER_DEAL_DATE>=c.lo
                         and (missing(c.hi) or d.MASTER_DEAL_DATE<=c.hi)
                    then 1 else 0 end) as debt_event,
           max(case when upcase(strip(d.IPO))='YES' and d.common_security=1
                         and d.PRIMARYSHARES>0 then 1 else 0 end) as ipo_event_fy,
           max(case when upcase(strip(d.IPO))='NO' and d.common_security=1
                         and d.PRIMARYSHARES>0 then 1 else 0 end) as seo_event_fy,
           max(case when d.debt_security=1 then 1 else 0 end) as debt_event_fy
    from base0 as b left join routeall as c on b.fee_id=c.fee_id
    left join ni0 as d on d.issuer=c.issuer
      and d.MASTER_DEAL_DATE>intnx('year',b.fye,-1,'same')
      and d.MASTER_DEAL_DATE<=b.fye
    group by b.fee_id;
quit;

data co0;
    set co.company(keep=gvkey cik ipodate);
    comp_cik=input(strip(cik), ?? best32.);
run;
proc sql;
    create table coagg as
    select gvkey, count(distinct comp_cik) as n_cik,
           min(comp_cik) as comp_cik, min(ipodate) as comp_ipodate
    from co0 group by gvkey;
    create table cofee as
    select b.fee_id, c.n_cik, c.comp_cik, c.comp_ipodate
    from base0 as b left join coagg as c on b.gvkey=c.gvkey;
quit;

proc sort data=base0; by fee_id; run;
proc sort data=lag1; by fee_id; run;
proc sort data=lag2; by fee_id; run;
proc sort data=bus0; by fee_id; run;
proc sort data=geo0; by fee_id; run;
proc sort data=bus_latest0; by fee_id; run;
proc sort data=geo_latest0; by fee_id; run;
proc sort data=lagcurr_all; by fee_id; run;
proc sql;
    create table audfee as
    select b.fee_id, a.family
    from base0 as b left join audmap as a
      on b.AUDITOR_FKEY=a.AUDITOR_KEY;
quit;
proc sort data=audfee; by fee_id; run;
proc sort data=tenure; by fee_id; run;
proc sort data=sdc_support; by fee_id; run;
proc sort data=maflag0; by fee_id; run;
proc sort data=nifeat0; by fee_id; run;
proc sort data=cofee; by fee_id; run;
data base1;
    merge base0(in=a) lag1 lag2 lagcurr_all bus0 geo0
          bus_latest0 geo_latest0
          audfee tenure sdc_support maflag0 nifeat0 cofee;
    by fee_id;
    if a;
    if not missing(family) then do;
        if family=1 then big4=1;
        else if family=2 then big4=(year(fye)<2002);
        else big4=0;
    end;
    if bus_n>0 then bus_seg=sqrt(bus_n);
    if geo_n>0 and sale>0 then fgn=foreign_sales/sale;
    if bus_n_latest>0 then bus_seg_latest=sqrt(bus_n_latest);
    if geo_n_latest>0 and sale>0 then
        fgn_latest=foreign_sales_latest/sale;
    if lag_at>0 then do;
        if not missing(invt) then inv=invt/lag_at;
        if not missing(rect) then rec=rect/lag_at;
        if not missing(dlc) and not missing(dltt) then lev=(dlc+dltt)/lag_at;
        if not missing(oiadp) then roa=oiadp/lag_at;
    end;
    if not missing(act) and lct>0 then cr=act/lct;
    if not missing(ceq) and mkvalt>0 then btm=ceq/mkvalt;
    if emp>=0 then empls=sqrt(emp);
    if not missing(ib) and not missing(lag_ib1) and not missing(lag_ib2)
       then loss=(ib<0 or lag_ib1<0 or lag_ib2<0);
    if not missing(auop) then opin=(auop ne '1');
    if not missing(client_years) and client_years>=0 then client=sqrt(client_years);
    if month(fye)=12 then decye=0; else decye=1;
    if not missing(sich) and sich>0 then sic2=floor(sich/100);
    else sic2=.;
    if n_cik=1 then company_cik_match=(comp_cik=cik_num);
    else company_cik_match=.;
    merger=.; ipo=.; seo=.; issuance=.;
    merger_window=.; ipo_window=.; seo_window=.; issuance_window=.;
    if n_sdcissuer>0 then do;
        merger=max(coalesce(ma_acq,0),coalesce(ma_target,0));
        ipo=coalesce(ipo_event,0);
        seo=coalesce(seo_event,0);
        issuance=coalesce(debt_event,0);
        merger_window=max(coalesce(ma_acq_fy,0),coalesce(ma_target_fy,0));
        ipo_window=coalesce(ipo_event_fy,0);
        seo_window=coalesce(seo_event_fy,0);
        issuance_window=coalesce(debt_event_fy,0);
    end;
    original_sdc_ok=(n_cusip>0);
    augmented_sdc_ok=(n_sdcissuer>0);
    if not missing(merger) and not missing(ipo)
       and not missing(seo) and not missing(issuance) then cusip_ok=1;
    else cusip_ok=0;
run;

proc sort data=base1;
    by FISCAL_YEAR at gvkey fye;
run;
proc sql;
    create table size_counts as
    select FISCAL_YEAR, count(*) as n
    from base1 where at>0 group by FISCAL_YEAR;
quit;
proc sort data=size_counts; by FISCAL_YEAR; run;
data ranked0;
    merge base1(in=a) size_counts;
    by FISCAL_YEAR;
    retain seq;
    if a and at>0;
    if first.FISCAL_YEAR then seq=0;
    seq+1;
    size_decile=floor((seq-1)*10/n)+1;
run;

data complete0;
    set ranked0;
    lnfee=log(AUDIT_FEES);
    lnassets=log(at);
    litrisk=.;
    if (2833<=sich and sich<=2836) or (3570<=sich and sich<=3577)
       or (3600<=sich and sich<=3674) or (5200<=sich and sich<=5961)
       or (7370<=sich and sich<=7374) then litrisk=1;
    else if sic2>0 then litrisk=0;
    array needed {*} lnfee big4 lnassets bus_seg fgn inv rec cr btm lev
                     empls decye roa loss opin client litrisk sic2;
    base_complete=1;
    do j=1 to dim(needed);
        if missing(needed[j]) then base_complete=0;
    end;
    array needed_latest {*} lnfee big4 lnassets bus_seg_latest fgn_latest inv
                           rec cr btm lev empls decye roa loss opin client
                           litrisk sic2;
    latest_base_complete=1;
    do j=1 to dim(needed_latest);
        if missing(needed_latest[j]) then latest_base_complete=0;
    end;
    array needed_nobtm {*} lnfee big4 lnassets bus_seg fgn inv rec cr lev
                          empls decye roa loss opin client litrisk sic2;
    no_btm_complete=1;
    do j=1 to dim(needed_nobtm);
        if missing(needed_nobtm[j]) then no_btm_complete=0;
    end;
    complete=(base_complete=1 and n_sdcissuer>0);
    complete_original=(base_complete=1 and original_sdc_ok=1);
    complete_window=(base_complete=1 and augmented_sdc_ok=1);
    complete_latest=(latest_base_complete=1 and augmented_sdc_ok=1);
    complete_nobtm=(no_btm_complete=1 and augmented_sdc_ok=1);
    drop j;
run;

proc sql;
    select sum(has_any) as any_currency_candidates,
           sum(has_usd) as usable_usd_candidates,
           sum(has_any=1 and has_usd=0) as only_nonusd_candidates,
           sum(has_any=0) as no_funda_candidate
    from currsupport_all;
    select count(*) as positive_usd_company_fye_rows,
           sum(missing(AUDITOR_FKEY)) as missing_auditor_key,
           sum(missing(AUDIT_GIG_KEY)) as missing_engagement_key
    from fee0;
    select count(*) as unique_company_fye_keys,
           sum(n_rows>1) as repeated_company_fye_keys
    from fee_key_counts;
    select count(*) as unique_rows_with_auditor,
           sum(missing(AUDIT_GIG_KEY)) as missing_gig_singletons
    from fee1;
    select 'Nearest unique dated CIK/GVKEY/Funda links', count(*) from mapnear1;
    select 'Exact FYE-date matches among nearest links', count(*)
      from mapnear1 where link_dist=0;
    select 'Unique mapped firm-years', count(*) from base0;
    select 'Rows with a validated CUSIP during fiscal year', count(*)
      from base1 where n_cusip>0;
    select 'Rows with augmented dated issuer support', count(*)
      from base1 where augmented_sdc_ok=1;
    select 'Rows with exact COMPANY CIK corroboration', count(*)
      from base1 where company_cik_match=1;
    select count(*) as rows_after_all_support_merges,
           count(distinct fee_id) as distinct_fee_ids,
           count(*)-count(distinct fee_id) as duplicate_fee_id_rows
    from base1;
    select count(*) as mapped,
           sum(not missing(lag_at) and lag_at>0) as lag_assets,
           sum(has_any_lag1=1 and has_usd_lag1=1) as usd_lag1_candidates,
           sum(has_any_lag1=1 and has_usd_lag1=0) as only_nonusd_lag1,
           sum(has_any_lag1=0) as no_lag1_candidate,
           sum(has_any_lag2=1 and has_usd_lag2=1) as usd_lag2_candidates,
           sum(has_any_lag2=1 and has_usd_lag2=0) as only_nonusd_lag2,
           sum(has_any_lag2=0) as no_lag2_candidate,
           sum(not missing(client_years)) as dated_tenure,
           sum(bus_n>0) as business_segment_support,
           sum(geo_n>0) as geography_support,
           sum(n_cusip>0) as issuer_key_support
    from base1;
    select 'Complete-case rows before winsorization', count(*)
      from complete0 where complete=1;
    select sum(complete_original) as original_link_complete_rows,
           sum(complete) as augmented_strict_complete_rows,
           sum(complete_window) as same_fy_complete_rows,
           sum(complete_latest) as latest_segment_complete_rows,
           sum(complete_nobtm) as complete_without_btm,
           sum(complete_nobtm=1 and missing(btm)) as otherwise_complete_missing_btm
    from complete0;
    select sum(merger ne merger_window) as merger_window_disagreements,
           sum(ipo ne ipo_window) as ipo_window_disagreements,
           sum(seo ne seo_window) as seo_window_disagreements,
           sum(issuance ne issuance_window) as debt_window_disagreements
    from base1 where n_sdcissuer>0;
    select count(*) as mapped_rows,
           sum(missing(big4)) as missing_big4,
           sum(missing(lag_at) or lag_at<=0) as unavailable_usd_lag_assets,
           sum(missing(bus_seg)) as missing_bus_segment,
           sum(missing(fgn)) as missing_foreign_segment,
           sum(missing(inv) or missing(rec) or missing(lev) or missing(roa))
               as missing_lag_asset_ratios,
           sum(missing(loss)) as missing_three_year_loss,
           sum(missing(client)) as missing_tenure,
           sum(missing(opin)) as missing_audit_opinion,
           sum(missing(ipo) or missing(seo) or missing(issuance)
               or missing(merger)) as missing_event_support,
           sum(complete) as final_complete_rows
    from complete0;
    select FISCAL_YEAR, count(*) as clients, sum(complete) as complete_rows
      from complete0 group by FISCAL_YEAR order by FISCAL_YEAR;
quit;

data eligible0;
    set complete0;
    if complete=1;
    keep gvkey cik_num fyear FISCAL_YEAR fye datadate size_decile sic2
         lnfee big4 lnassets bus_seg fgn inv rec cr btm lev empls merger
         decye roa loss opin client ipo seo issuance litrisk link_dist
         cusip_ok;
run;
proc univariate data=eligible0 noprint;
    var lnfee lnassets bus_seg fgn inv rec cr btm lev empls roa client;
    output out=wincuts pctlpts=1 99
        pctlpre=fee_ la_ bus_ fgn_ inv_ rec_ cr_ btm_ lev_ emp_ roa_ cli_
        pctlname=p1 p99;
run;
data uaf_est;
    if _N_=1 then set wincuts;
    set eligible0;
    if lnfee<fee_p1 then lnfee=fee_p1;
    if lnfee>fee_p99 then lnfee=fee_p99;
    if lnassets<la_p1 then lnassets=la_p1;
    if lnassets>la_p99 then lnassets=la_p99;
    if bus_seg<bus_p1 then bus_seg=bus_p1;
    if bus_seg>bus_p99 then bus_seg=bus_p99;
    if fgn<fgn_p1 then fgn=fgn_p1;
    if fgn>fgn_p99 then fgn=fgn_p99;
    if inv<inv_p1 then inv=inv_p1;
    if inv>inv_p99 then inv=inv_p99;
    if rec<rec_p1 then rec=rec_p1;
    if rec>rec_p99 then rec=rec_p99;
    if cr<cr_p1 then cr=cr_p1;
    if cr>cr_p99 then cr=cr_p99;
    if btm<btm_p1 then btm=btm_p1;
    if btm>btm_p99 then btm=btm_p99;
    if lev<lev_p1 then lev=lev_p1;
    if lev>lev_p99 then lev=lev_p99;
    if empls<emp_p1 then empls=emp_p1;
    if empls>emp_p99 then empls=emp_p99;
    if roa<roa_p1 then roa=roa_p1;
    if roa>roa_p99 then roa=roa_p99;
    if client<cli_p1 then client=cli_p1;
    if client>cli_p99 then client=cli_p99;
    label lnfee='Ln(AUDIT FEE)' big4='BIG4' lnassets='Ln(ASSETS)'
          bus_seg='BUS SEG' fgn='FGN' inv='INV' rec='REC' cr='CR'
          btm='BTM' lev='LEV' empls='EMPLS' merger='MERGER'
          decye='DEC_YE' roa='ROA' loss='LOSS' opin='AUD OPIN'
          client='CLIENT' ipo='IPO' seo='SEO' issuance='ISSUANCE'
          litrisk='LITRISK' sic2='Two-digit SIC'
          size_decile='Annual size decile';
run;

proc sql;
    select FISCAL_YEAR, size_decile, count(*) as N
    from uaf_est group by FISCAL_YEAR, size_decile
    order by FISCAL_YEAR, size_decile;
    select FISCAL_YEAR, count(*) as N
    from uaf_est group by FISCAL_YEAR order by FISCAL_YEAR;
quit;

data data.uaf;
    set uaf_est;
    year=FISCAL_YEAR;
    decile=size_decile;
    keep gvkey fyear year decile fye datadate sic2 lnfee big4
         lnassets bus_seg fgn inv rec cr btm lev empls merger decye roa
         loss opin client ipo seo issuance litrisk;
run;
