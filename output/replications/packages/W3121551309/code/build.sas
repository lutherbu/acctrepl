options errorabend compress=yes validvarname=v7;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname tfn "&root./tfn/insiders" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname comp "&root./comp/d_na" access=readonly;
libname rpa "&root./ravenpack/common" access=readonly;
libname rpfull "&root./ravenpack/full_edition" access=readonly;
libname ff "&root./ff" access=readonly;
libname out "./data";

%let d0='01jan2000'd;
%let d1='31dec2017'd;
%let tr0='01jan2001'd;
%let tr1='30jun2017'd;

/* Base Table 1 population and documented purchase/sale role rules. */
data work.txwin;
    set tfn.table1(keep=DCN SEQNUM FORMTYPE PERSONID SECID TICKER CUSIP6 CUSIP2
        ROLECODE1-ROLECODE4 TRANCODE ACQDISP TRANDATE TPRICE SHARES CLEANSE
        where=(TRANDATE >= &tr0 and TRANDATE <= &tr1));
    trade_id=_n_;
    cusip6=upcase(strip(CUSIP6));
    cusip8=cusip6||upcase(strip(CUSIP2));
    director=0;
    officer=0;
    array r{4} $ ROLECODE1-ROLECODE4;
    do i=1 to 4;
        if upcase(strip(r{i})) in ('CB','D','DO','H','OD','VC','AC','CC','EC','FC','MC','SC') then director=1;
        if upcase(strip(r{i})) in ('AV','CEO','CFO','CI','CO','CT','EVP','O','OB','OP','OS','OT','OX','P','S','SVP','VP') then officer=1;
    end;
    roleok=max(director,officer);
    sale=(upcase(strip(TRANCODE))='S');
    format TRANDATE yymmdd10.;
    drop i;
run;

data work.txform; set work.txwin; if FORMTYPE='4'; run;
data work.txrole; set work.txform; if roleok=1; run;
data work.txvalid; set work.txrole;
    if upcase(strip(CLEANSE)) not in ('A','S') and upcase(strip(TRANCODE)) in ('P','S')
       and SHARES>=100 and TPRICE>=2 and not missing(CUSIP6);
run;

/* Dated CRSP identifiers. Header CUSIP is not used for historical links. */
data work.names;
    set crsp.dsenames(keep=PERMNO PERMCO NAMEDT NAMEENDT SHRCD EXCHCD SICCD NCUSIP
        where=(not missing(NCUSIP)));
    cusip8=upcase(substr(strip(NCUSIP),1,8));
    cusip6=substr(cusip8,1,6);
    name_start=NAMEDT;
    name_end=NAMEENDT;
    if missing(name_start) then name_start=0;
    if missing(name_end) then name_end='31dec9999'd;
    keep PERMNO PERMCO NAMEDT NAMEENDT SHRCD EXCHCD SICCD NCUSIP cusip6 cusip8 name_start name_end;
run;

proc sql;
    create table work.txmatch0 as
    select distinct t.trade_id,t.TRANDATE,t.CUSIP6,t.CUSIP8,t.TPRICE,t.SHARES,t.TRANCODE,
           t.PERSONID,t.SECID,t.DCN,t.SEQNUM,t.director,t.officer,t.sale,
           n.PERMNO,n.PERMCO,n.SHRCD,n.EXCHCD,n.SICCD,n.NAMEDT,
           case when t.CUSIP8=n.CUSIP8 then 2 else 1 end as matchq
    from work.txvalid as t inner join work.names as n
      on t.CUSIP6=n.CUSIP6 and t.TRANDATE between n.name_start and n.name_end;

    create table work.txbestq as
    select trade_id,max(matchq) as bestq from work.txmatch0 group by trade_id;

    create table work.txbest as
    select c.* from work.txmatch0 as c inner join work.txbestq as q
      on c.trade_id=q.trade_id and c.matchq=q.bestq;

    create table work.txmap as
    select trade_id,count(distinct PERMNO) as n_permno,
           count(distinct PERMCO) as n_permco,
           min(PERMNO) as PERMNO,min(PERMCO) as PERMCO,
           min(SHRCD) as SHRCD,min(EXCHCD) as EXCHCD,min(SICCD) as SICCD,
           max(matchq) as matchq
    from work.txbest group by trade_id;

    create table work.txlink as
    select t.*,m.PERMNO,m.PERMCO,m.SHRCD,m.EXCHCD,m.SICCD,m.n_permno,m.n_permco,m.matchq
    from work.txvalid as t left join work.txmap as m on t.trade_id=m.trade_id;
quit;

/* Read CRSP only for companies reached through the dated trade identifier link. */
proc sql;
    create table work.target_co as
    select distinct PERMCO from work.txlink where n_permno=1 and n_permco=1 and not missing(PERMCO);

    create table work.dsfbase as
    select d.PERMNO,d.PERMCO,d.DATE,d.PRC,d.VOL,d.SHROUT,d.RET,d.BIDLO,d.ASKHI
    from crsp.dsf as d inner join work.target_co as p on d.PERMCO=p.PERMCO
    where d.DATE between &d0 and &d1;
quit;

proc sql;
    create table work.txday0 as
    select t.*,d.DATE as dsf_date,d.PRC,d.VOL,d.SHROUT,d.RET as day_ret,
           d.BIDLO,d.ASKHI,d.PERMCO as dsf_permco
    from work.txlink as t left join work.dsfbase as d
      on t.PERMNO=d.PERMNO and t.TRANDATE=d.DATE;
quit;

data work.txcheck;
    set work.txday0;
    price_ok=0; shares_ok=0; volume_ok=0; common_ok=0; exch_ok=0; sic_ok=0;
    if not missing(PERMNO) and n_permno=1 and n_permco=1 and not missing(dsf_date) then do;
        common_ok=(SHRCD in (10,11));
        exch_ok=(EXCHCD in (1,2,3));
        if not missing(BIDLO) and not missing(ASKHI) and not missing(TPRICE) then
            price_ok=(TPRICE>=min(abs(BIDLO),abs(ASKHI)) and TPRICE<=max(abs(BIDLO),abs(ASKHI)));
        if not missing(SHROUT) and not missing(SHARES) then shares_ok=(SHARES<=SHROUT*1000);
        if not missing(VOL) and not missing(SHARES) then volume_ok=(SHARES<=VOL);
        sic_ok=(not missing(SICCD) and (SICCD<4900 or SICCD>4999)
                and (SICCD<6000 or SICCD>6999));
    end;
    sample_core=(common_ok and exch_ok and price_ok and shares_ok and volume_ok and sic_ok);
    trade_year=year(TRANDATE);
    industry=floor(SICCD/100);
    trade_size=log(TPRICE*SHARES);
    format TRANDATE yymmdd10.;
run;
data work.txscreen;
    set work.txcheck;
    if sample_core;
    keep trade_id TRANDATE trade_year industry PERMNO PERMCO PERSONID SECID DCN SEQNUM
         TPRICE SHARES TRANCODE sale matchq CUSIP6 CUSIP8 SICCD SHRCD EXCHCD
         sample_core price_ok shares_ok volume_ok common_ok exch_ok sic_ok trade_size;
run;

/* Firm-level common-equity market value at each observed date; PRC*SHROUT is USD thousands. */
proc sql;
    create table work.capday as
    select d.PERMCO,d.DATE,sum(abs(d.PRC)*d.SHROUT) as me_th
    from work.dsfbase as d inner join work.names as n
      on d.PERMNO=n.PERMNO and d.DATE between n.name_start and n.name_end
    where n.SHRCD in (10,11) and n.EXCHCD in (1,2,3)
      and not missing(d.PRC) and d.SHROUT>0 and not missing(d.PERMCO)
    group by d.PERMCO,d.DATE;

    create table work.priordate as
    select t.trade_id,max(d.DATE) as prior_date
    from work.txscreen as t inner join work.dsfbase as d
      on t.PERMNO=d.PERMNO and d.DATE<t.TRANDATE and d.DATE>=t.TRANDATE-7
    group by t.trade_id;

    create table work.capvars as
    select t.trade_id,p.prior_date,c.me_th,
           case when c.me_th>0 then log(c.me_th/1000) else . end as size
    from work.txscreen as t left join work.priordate as p on t.trade_id=p.trade_id
      left join work.capday as c on t.PERMCO=c.PERMCO and p.prior_date=c.DATE;
quit;

/* CCM mapping preserves effective dates and open-ended special missings. */
proc sql;
    create table work.gv_candidates as
    select distinct t.trade_id,l.GVKEY,l.LINKPRIM,l.LINKTYPE
    from work.txscreen as t inner join ccm.ccmxpf_linktable as l
      on t.PERMNO=l.LPERMNO
    where l.LINKTYPE in ('LC','LU','LS') and l.LINKPRIM in ('P','C')
      and (missing(l.LINKDT) or l.LINKDT<=t.TRANDATE)
      and (missing(l.LINKENDDT) or l.LINKENDDT>=t.TRANDATE);

    create table work.gv_count as
    select trade_id,count(distinct GVKEY) as n_gvkey,min(GVKEY) as GVKEY
    from work.gv_candidates group by trade_id;

    create table work.funda_raw as
    select GVKEY,DATADATE,CEQ,XRD,CURCD,FDATE
    from comp.funda
    where INDFMT='INDL' and CONSOL='C' and POPSRC='D' and DATAFMT='STD'
      and DATADATE between '31dec1990'd and &d1;

    create table work.funda_latest as
    select a.GVKEY,a.DATADATE,a.CEQ,a.XRD,a.CURCD,a.FDATE
    from work.funda_raw as a inner join
      (select GVKEY,DATADATE,max(FDATE) as FDATE from work.funda_raw group by GVKEY,DATADATE) as b
      on a.GVKEY=b.GVKEY and a.DATADATE=b.DATADATE and a.FDATE=b.FDATE;
quit;
proc sort data=work.funda_latest out=work.funda_unique nodupkey;
    by GVKEY DATADATE FDATE CEQ XRD CURCD;
run;
proc sql;
    create table work.funda_key as
    select GVKEY,DATADATE,count(*) as n_versions from work.funda_unique group by GVKEY,DATADATE;

    create table work.funda as
    select f.GVKEY,f.DATADATE,f.CEQ,f.XRD,f.CURCD
    from work.funda_unique as f inner join work.funda_key as k
      on f.GVKEY=k.GVKEY and f.DATADATE=k.DATADATE and k.n_versions=1;

    create table work.funda_conflict as
    select count(*) as conflicting_gvkey_dates from work.funda_key where n_versions>1;

    create table work.fundadate as
    select t.trade_id,max(f.DATADATE) as DATADATE
    from work.txscreen as t inner join work.gv_count as g
      on t.trade_id=g.trade_id and g.n_gvkey=1
      inner join work.capvars as c on t.trade_id=c.trade_id
      inner join work.funda as f on f.GVKEY=g.GVKEY and f.DATADATE<=c.prior_date
    group by t.trade_id;

    create table work.fundvars as
    select d.trade_id,f.CEQ,f.XRD,f.CURCD,
           /* Compustat CEQ is USD millions; CRSP me_th is USD thousands. */
           case when f.CURCD='USD' and not missing(f.CEQ) and c.me_th>0 then f.CEQ/(c.me_th/1000) else . end as mb,
           case when f.XRD>0 then 1 else 0 end as rnd
    from work.fundadate as d inner join work.gv_count as g on d.trade_id=g.trade_id and g.n_gvkey=1
      inner join work.funda as f on g.GVKEY=f.GVKEY and d.DATADATE=f.DATADATE
      inner join work.capvars as c on d.trade_id=c.trade_id;
quit;

/* Date-effective RavenPack CUSIPs link news entities to CRSP PERMCO. */
data work.rp_cusip;
    set rpa.rp_entity_mapping(keep=RP_ENTITY_ID ENTITY_TYPE DATA_TYPE DATA_VALUE RANGE_START RANGE_END
        where=(ENTITY_TYPE='COMP' and DATA_TYPE='CUSIP'));
    cusip6=upcase(substr(strip(DATA_VALUE),1,6));
    map_start=input(strip(RANGE_START),?? anydtdte10.);
    map_end=RANGE_END;
    if missing(map_start) then map_start=0;
    if missing(map_end) then map_end='31dec9999'd;
    if not missing(cusip6);
    keep RP_ENTITY_ID cusip6 map_start map_end RANGE_START;
run;

proc sql;
    create table work.rp_link0 as
    select distinct m.RP_ENTITY_ID,n.PERMCO,
           case when m.map_start>n.name_start then m.map_start else n.name_start end as link_start,
           case when m.map_end<n.name_end then m.map_end else n.name_end end as link_end
    from work.rp_cusip as m inner join work.names as n on m.cusip6=n.cusip6
    where m.map_start<=n.name_end and m.map_end>=n.name_start
      and n.SHRCD in (10,11) and n.EXCHCD in (1,2,3)
      and not missing(n.PERMCO);

    create table work.rp_link as
    select distinct l.RP_ENTITY_ID,l.PERMCO,l.link_start,l.link_end
    from work.rp_link0 as l inner join work.target_co as p on l.PERMCO=p.PERMCO
    where l.link_start<=&d1 and l.link_end>=&d0;

    create table work.target_entities as
    select distinct RP_ENTITY_ID from work.rp_link;
quit;

/* Daily RavenPack partitions are restricted to linked target-company entities. */
data work.rp_raw(compress=yes);
    length RP_ENTITY_ID $6 RP_STORY_ID $32 ENTITY_TYPE $4 GROUP $50 TYPE $50 SUB_TYPE $50 CATEGORY $100;
    if _n_=1 then do;
        declare hash h(dataset:'work.target_entities');
        h.defineKey('RP_ENTITY_ID');
        h.defineDone();
    end;
    set rpfull.rp_equities_2000(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2001(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2002(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2003(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2004(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2005(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2006(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2007(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2008(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2009(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2010(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2011(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2012(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2013(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2014(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2015(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2016(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'))
        rpfull.rp_equities_2017(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE RELEVANCE GROUP TYPE SUB_TYPE CATEGORY RP_STORY_ID
            where=(RPNA_DATE_UTC>=&d0 and RPNA_DATE_UTC<=&d1 and RELEVANCE=100 and ENTITY_TYPE='COMP'));
    if h.check()=0;
    newsdate=RPNA_DATE_UTC;
    news_group=GROUP;
    news_type=TYPE;
    itflag=(lowcase(strip(news_group))='insider-trading' and lowcase(strip(news_type)) not in ('insider-gift','insider-trading-lawsuit'));
    drop RELEVANCE ENTITY_TYPE GROUP TYPE SUB_TYPE CATEGORY;
    format newsdate yymmdd10.;
run;

proc sql;
    create table work.rp_story as
    select RP_ENTITY_ID,RP_STORY_ID,newsdate,max(itflag) as itflag,
           max(case when lowcase(strip(news_group))='insider-trading'
                         and lowcase(strip(news_type)) in ('insider-gift','insider-trading-lawsuit') then 1 else 0 end) as dropflag
    from work.rp_raw
    where not missing(RP_STORY_ID)
    group by RP_ENTITY_ID,RP_STORY_ID,newsdate;

    create table work.rp_storymap as
    select s.RP_ENTITY_ID,s.RP_STORY_ID,s.newsdate,s.itflag,s.dropflag,
           count(distinct l.PERMCO) as n_permco,min(l.PERMCO) as PERMCO
    from work.rp_story as s left join work.rp_link as l
      on s.RP_ENTITY_ID=l.RP_ENTITY_ID and s.newsdate between l.link_start and l.link_end
    group by s.RP_ENTITY_ID,s.RP_STORY_ID,s.newsdate,s.itflag,s.dropflag;

    create table work.rp_company0 as
    select PERMCO,RP_STORY_ID,newsdate,max(itflag) as itflag,max(dropflag) as dropflag
    from work.rp_storymap where n_permco=1
    group by PERMCO,RP_STORY_ID,newsdate;

    create table work.rp_company as
    select PERMCO,RP_STORY_ID,newsdate,itflag,
           case when itflag=0 and dropflag=0 then 1 else 0 end as nonitflag,
           1 as coverage_story
    from work.rp_company0;

    create table work.newsdaily as
    select PERMCO,newsdate,sum(itflag) as it_count,sum(nonitflag) as nonit_count,
           count(*) as story_count
    from work.rp_company group by PERMCO,newsdate;

    create table work.tradedaily as
    select PERMCO,TRANDATE,count(*) as trade_count
    from work.txscreen group by PERMCO,TRANDATE;

    create table work.firms as
    select PERMCO from work.target_co
    union select PERMCO from work.rp_company;

    create table work.company_story as
    select PERMCO,sum(coverage_story) as story_count,
           sum(case when newsdate<='31dec2012'd then coverage_story else 0 end) as story_count_2012,
           sum(itflag) as all_it_stories,sum(nonitflag) as all_nonit_stories
    from work.rp_company group by PERMCO;

    create table work.covered as
    select p.PERMCO,1 as rp_map,
           case when coalesce(c.story_count,0)>0 then 1 else 0 end as rp_covered,
           case when coalesce(c.story_count_2012,0)>0 then 1 else 0 end as rp_covered_2012,
           coalesce(c.story_count,0) as story_count,
           coalesce(c.story_count_2012,0) as story_count_2012,
           coalesce(c.all_it_stories,0) as all_it_stories,
           coalesce(c.all_nonit_stories,0) as all_nonit_stories
    from (select distinct PERMCO from work.rp_link) as p
      left join work.company_story as c on p.PERMCO=c.PERMCO;
quit;

/* Dense calendar supports exact rolling 360-calendar-day windows. */
data work.firmdays(compress=yes);
    set work.firms;
    do date=&d0 to &d1;
        output;
    end;
    format date yymmdd10.;
run;

proc sql;
    create table work.daybase as
    select g.PERMCO,g.date,coalesce(n.it_count,0) as it_count,
           coalesce(n.nonit_count,0) as nonit_count,coalesce(t.trade_count,0) as trade_count
    from work.firmdays as g left join work.newsdaily as n
      on g.PERMCO=n.PERMCO and g.date=n.newsdate
      left join work.tradedaily as t on g.PERMCO=t.PERMCO and g.date=t.TRANDATE;
quit;

proc sort data=work.daybase; by PERMCO date; run;
data work.dayroll(compress=yes);
    set work.daybase;
    by PERMCO date;
    array qi{360} _temporary_;
    array qn{360} _temporary_;
    array qt{360} _temporary_;
    retain sit snon st;
    if first.PERMCO then do;
        sit=0; snon=0; st=0;
        do j=1 to 360; qi{j}=0; qn{j}=0; qt{j}=0; end;
    end;
    slot=mod(date-&d0,360)+1;
    sit=sit+it_count-qi{slot};
    snon=snon+nonit_count-qn{slot};
    st=st+trade_count-qt{slot};
    qi{slot}=it_count; qn{slot}=nonit_count; qt{slot}=trade_count;
    roll_it=sit; roll_nonit=snon; roll_trades=st;
    keep PERMCO date roll_it roll_nonit roll_trades;
run;

proc sql;
    create table work.txnews as
    select t.*,c.rp_map,c.rp_covered,c.rp_covered_2012,coalesce(r.roll_it,0)/100 as news_it,
           coalesce(r.roll_nonit,0)/100 as news_nonit,
           coalesce(r.roll_trades,0) as prior_trades
    from work.txscreen as t left join work.covered as c on t.PERMCO=c.PERMCO
      left join work.dayroll as r on t.PERMCO=r.PERMCO and r.date=t.TRANDATE-1;
quit;

proc sql;
    create table work.event_days0 as
    select distinct PERMNO,PERMCO,TRANDATE from work.txnews where rp_covered=1;
quit;
proc sort data=work.event_days0; by PERMNO TRANDATE; run;
data work.event_days;
    set work.event_days0;
    event_id=_n_;
run;
proc sql;
    create table work.txevent as
    select t.*,e.event_id
    from work.txnews as t inner join work.event_days as e
      on t.PERMNO=e.PERMNO and t.PERMCO=e.PERMCO and t.TRANDATE=e.TRANDATE
    where t.rp_covered=1;
quit;

/* Prior-window CRSP return controls, compared against the market-day calendar. */
data work.marketday;
    set crsp.dsi(keep=DATE VWRETD where=(DATE between &d0 and &d1));
    marketday=1;
    keep DATE VWRETD marketday;
run;
data work.calendar;
    do DATE=&d0 to &d1;
        marketday=0; VWRETD=.; output;
    end;
    format DATE yymmdd10.;
run;
proc sql;
    create table work.cal0 as
    select c.DATE,coalesce(m.marketday,0) as marketday,m.VWRETD
    from work.calendar as c left join work.marketday as m on c.DATE=m.DATE;
quit;
proc sort data=work.cal0; by DATE; run;
data work.mktroll;
    set work.cal0;
    array qm{360} _temporary_;
    retain sm 0;
    if _n_=1 then do j=1 to 360; qm{j}=0; end;
    slot=mod(DATE-&d0,360)+1;
    sm=sm+marketday-qm{slot};
    qm{slot}=marketday;
    mkt_360=sm;
    keep DATE mkt_360;
run;
data work.mktroll180;
    set work.cal0;
    array qm{180} _temporary_;
    retain sm 0;
    if _n_=1 then do j=1 to 180; qm{j}=0; end;
    slot=mod(DATE-&d0,180)+1;
    sm=sm+marketday-qm{slot};
    qm{slot}=marketday;
    mkt_180=sm;
    keep DATE mkt_180;
run;

proc sql;
    create table work.pre_daily as
    select t.event_id,d.DATE,d.RET,d.PERMNO,d.PERMCO,m.VWRETD,
           1+d.RET as gross_stock,1+m.VWRETD as gross_market,
           1+d.RET-m.VWRETD as gross_active
    from work.event_days as t inner join work.dsfbase as d
      on t.PERMNO=d.PERMNO and d.DATE between t.TRANDATE-360 and t.TRANDATE-1
      left join work.marketday as m on d.DATE=m.DATE;

quit;
/* PROC SUMMARY has no product statistic in this SAS release. Sum log magnitudes,
   and separately retain zero counts and negative signs for the daily adjusted series. */
data work.pre_log;
    set work.pre_daily;
    log_stock=0; log_market=0; log_active=0;
    stock_zero=(gross_stock=0); market_zero=(gross_market=0);
    active_zero=(gross_active=0); active_negative=(gross_active<0);
    if gross_stock>0 then log_stock=log(gross_stock);
    if gross_market>0 then log_market=log(gross_market);
    if not missing(gross_active) and gross_active ne 0 then log_active=log(abs(gross_active));
run;
proc summary data=work.pre_log nway;
    class event_id;
    var RET VWRETD log_stock log_market log_active stock_zero market_zero active_zero active_negative;
    output out=work.pre_sum0(drop=_TYPE_ _FREQ_)
        n(RET)=nret n(VWRETD)=nmkt std(RET)=stdret
        sum(log_stock)=log_stock sum(log_market)=log_market sum(log_active)=log_active
        sum(stock_zero)=stock_zero_n sum(market_zero)=market_zero_n
        sum(active_zero)=active_zero_n sum(active_negative)=active_negative_n;
run;
data work.pre_sum0;
    set work.pre_sum0;
    if stock_zero_n>0 then stockprod=0; else stockprod=exp(log_stock);
    if market_zero_n>0 then marketprod=0; else marketprod=exp(log_market);
    if active_zero_n>0 then activeprod=0;
    else if mod(active_negative_n,2)=1 then activeprod=-exp(log_active);
    else activeprod=exp(log_active);
    drop log_stock log_market log_active stock_zero_n market_zero_n active_zero_n active_negative_n;
run;
proc sql;
    create table work.pre_sum as
    select p.*,m.mkt_360 as expected,
           case when p.nret=m.mkt_360 and p.nmkt=m.mkt_360 and p.nret>0
                then p.stockprod-p.marketprod else . end as ret_primary,
           case when p.nret=m.mkt_360 and p.nmkt=m.mkt_360 and p.nret>0
                then p.activeprod-1 else . end as ret_alt
    from work.pre_sum0 as p inner join work.event_days as t on p.event_id=t.event_id
      left join work.mktroll as m on m.DATE=t.TRANDATE-1;

    create table work.post_daily as
    select t.event_id,t.TRANDATE,d.DATE,d.PERMNO,d.RET,
           f.rf,f.mktrf,f.smb,f.hml,f.umd,
           d.RET-f.rf as exret
    from work.event_days as t inner join work.dsfbase as d
      on t.PERMNO=d.PERMNO and d.DATE between t.TRANDATE+1 and t.TRANDATE+180
      inner join ff.factors_daily as f on d.DATE=f.DATE
    where not missing(d.RET) and not missing(f.rf)
      and not missing(f.mktrf) and not missing(f.smb) and not missing(f.hml) and not missing(f.umd);

    create table work.post_n as
    select p.event_id,count(*) as n_factor_days,min(p.DATE) as first_factor_date,
           max(p.DATE) as last_factor_date,m.mkt_180 as expected_factor_days
    from work.post_daily as p inner join work.event_days as t on p.event_id=t.event_id
      left join work.mktroll180 as m on m.DATE=t.TRANDATE+180
    group by p.event_id,m.mkt_180;
quit;

proc sort data=work.post_daily; by event_id DATE; run;
proc reg data=work.post_daily outest=work.ff_out noprint;
    by event_id;
    model exret=mktrf smb hml umd;
quit;

proc sql;
    create table work.ff_alpha as
    select e.event_id,252*e.Intercept as alpha_raw,n.n_factor_days
    from work.ff_out as e inner join work.post_n as n on e.event_id=n.event_id
    where e._TYPE_='PARMS' and e._DEPVAR_='exret' and n.n_factor_days>5
      and not missing(e.mktrf) and not missing(e.smb)
      and not missing(e.hml) and not missing(e.umd) and not missing(e.Intercept);
quit;

proc sql;
    create table out.insider_trades as
    select t.trade_id,t.TRANDATE,t.trade_year,t.industry,t.PERMNO,t.PERMCO,
           t.TPRICE,t.SHARES,t.TRANCODE,t.sale,t.SICCD,t.matchq,
           t.trade_size,t.news_it,t.news_nonit,
           c.size,f.mb,f.rnd,
           case when p.nret=p.expected and p.nmkt=p.expected then p.ret_primary else . end as ret,
           case when p.nret=p.expected and p.nmkt=p.expected then p.ret_alt else . end as ret_alt,
           case when p.nret=p.expected and p.nmkt=p.expected then p.stdret else . end as stdret,
           case when a.alpha_raw is not missing and t.sale=1 then -a.alpha_raw else a.alpha_raw end as alpha,
           n.n_factor_days,n.expected_factor_days,p.nret as prior_nret,p.expected as prior_expected,
           t.prior_trades,log(1+t.prior_trades) as trade_freq,
           t.rp_covered
    from work.txevent as t
      left join work.capvars as c on t.trade_id=c.trade_id
      left join work.fundvars as f on t.trade_id=f.trade_id
      left join work.pre_sum as p on t.event_id=p.event_id
      left join work.ff_alpha as a on t.event_id=a.event_id
      left join work.post_n as n on t.event_id=n.event_id;
quit;

/* Coverage and attrition aggregates only; no source observations are printed. */
proc sql;
    create table work.flow as
    select 'trade_window' as stage length=32,count(*) as n from work.txwin
    union all select 'form4',count(*) from work.txform
    union all select 'director_or_officer',count(*) from work.txrole
    union all select 'valid_buy_sell_and_size',count(*) from work.txvalid
    union all select 'unique_crsp_issue',count(*) from work.txlink where n_permno=1 and n_permco=1
    union all select 'crsp_screened_core',count(*) from work.txscreen
    union all select 'ravenpack_covered',count(*) from work.txnews where rp_covered=1;

    create table work.flow_year as
    select trade_year,count(*) as n,mean(alpha) as mean_alpha,std(alpha) as sd_alpha,
           sum(not missing(news_it)) as news_it_n,sum(not missing(ret)) as return_n,
           sum(not missing(alpha)) as alpha_n
    from out.insider_trades group by trade_year;

    create table work.event_day_coverage as
    select a.unique_covered_security_dates,b.ravenpack_covered_trades
    from (select count(*) as unique_covered_security_dates from work.event_days) as a,
         (select count(*) as ravenpack_covered_trades from work.txevent) as b;

    /* For historical trade-screen records through 2012-06-30, compare matched
       company coverage through 2012-12-31 and 2017-12-31. Both cutoffs use the same
       pooled 2000-2017 RavenPack source records and entity/CRSP linkage. This is an
       evidence-only diagnostic; the regression uses the full-period rp_covered flag. */
    create table work.rp_eligibility_change as
    select t.trade_year,count(*) as screened_trade_rows,
           sum(case when t.rp_map=1 then 1 else 0 end) as mapped_trade_rows,
           sum(case when t.rp_map=1 and t.rp_covered_2012=1 then 1 else 0 end) as pooled_covered_2012_rows,
           sum(case when t.rp_map=1 and t.rp_covered_2012=0 and t.rp_covered=1 then 1 else 0 end) as pooled_gain_2013_2017_rows,
           sum(case when t.rp_map=1 and t.rp_covered=1 then 1 else 0 end) as covered_through_2017_rows,
           sum(case when missing(t.rp_map) then 1 else 0 end) as no_mapping_rows
    from work.txnews as t where t.TRANDATE<='30jun2012'd
    group by t.trade_year;

    create table work.screen_flow as
    select count(*) as valid_trade_rows,
           sum(case when n_permno=1 and n_permco=1 then 1 else 0 end) as unique_crsp_security,
           sum(case when not missing(dsf_date) then 1 else 0 end) as exact_trade_day,
           sum(common_ok) as common_stock,
           sum(exch_ok) as nyse_amx_nasdaq,
           sum(price_ok) as trade_price_in_range,
           sum(shares_ok) as shares_not_above_outstanding,
           sum(volume_ok) as shares_not_above_daily_volume,
           sum(sic_ok) as eligible_sic,
           sum(sample_core) as all_crsp_screens
    from work.txcheck;

    create table work.rp_coverage as
    select count(*) as mapped_story_entities,
           sum(case when n_permco=1 then 1 else 0 end) as unique_event_links,
           sum(case when n_permco=0 then 1 else 0 end) as event_unmatched,
           sum(case when n_permco>1 then 1 else 0 end) as event_ambiguous
    from work.rp_storymap;

    create table work.rp_missing_story as
    select count(*) as mapped_target_rows,sum(case when missing(RP_STORY_ID) then 1 else 0 end) as missing_story_id_rows
    from work.rp_raw;

    create table work.fit_summary as
    select count(*) as screened_trades,count(n_factor_days) as factor_window_trades,
           sum(case when n_factor_days>=6 then 1 else 0 end) as sixplus_factor_windows,
           sum(case when n_factor_days=expected_factor_days and expected_factor_days>0 then 1 else 0 end) as complete_post_windows,
           sum(case when not missing(alpha) then 1 else 0 end) as alpha_fits,
           min(n_factor_days) as min_factor_days,max(n_factor_days) as max_factor_days
    from out.insider_trades;

    create table work.rp_trade_status as
    select case when c.rp_map=1 and c.rp_covered=1 then 'mapped_covered'
                when c.rp_map=1 and c.rp_covered=0 then 'mapped_no_relevant_story'
                else 'no_unique_rp_cusip_mapping' end as mapping_status length=32,
           count(*) as n
    from work.txscreen as t left join work.covered as c on t.PERMCO=c.PERMCO
    group by calculated mapping_status;

    create table work.rp_year as
    select year(newsdate) as news_year,count(*) as matched_relevant_rows,
           min(newsdate) as first_target_event format=yymmdd10.,
           max(newsdate) as last_target_event format=yymmdd10.
    from work.rp_raw group by calculated news_year;

    create table work.return_summary as
    select count(*) as ravenpack_covered_trades,
           sum(case when p.nret=p.expected and p.nmkt=p.expected and p.expected>0 then 1 else 0 end) as complete_prior_windows,
           sum(case when p.nret<p.expected and p.expected>0 then 1 else 0 end) as prior_stock_gaps,
           sum(case when p.nret>p.expected then 1 else 0 end) as prior_duplicate_or_overcount
    from work.txevent as t left join work.pre_sum as p on t.event_id=p.event_id;
quit;

proc export data=work.flow outfile='tables/sample_flow.csv' dbms=csv replace; run;
proc export data=work.flow_year outfile='tables/sample_by_year.csv' dbms=csv replace; run;
proc export data=work.screen_flow outfile='tables/crsp_screen_flow.csv' dbms=csv replace; run;
proc export data=work.rp_coverage outfile='tables/ravenpack_mapping_coverage.csv' dbms=csv replace; run;
proc export data=work.rp_missing_story outfile='tables/ravenpack_missing_story_ids.csv' dbms=csv replace; run;
proc export data=work.rp_trade_status outfile='tables/ravenpack_trade_status.csv' dbms=csv replace; run;
proc export data=work.rp_year outfile='tables/ravenpack_year_coverage.csv' dbms=csv replace; run;
proc export data=work.funda_conflict outfile='tables/compustat_vintage_conflicts.csv' dbms=csv replace; run;
proc export data=work.fit_summary outfile='tables/alpha_fit_coverage.csv' dbms=csv replace; run;
proc export data=work.return_summary outfile='tables/return_window_coverage.csv' dbms=csv replace; run;
proc export data=work.event_day_coverage outfile='tables/event_day_coverage.csv' dbms=csv replace; run;
data _null_;
    set work.rp_eligibility_change;
    put "EXT_RP_ELIGIBILITY_W3121551309 "
        trade_year= screened_trade_rows= mapped_trade_rows=
        pooled_covered_2012_rows= pooled_gain_2013_2017_rows=
        covered_through_2017_rows=;
run;

data _null_;
    set work.flow;
    put stage= n= comma12.;
run;
proc print data=work.rp_coverage noobs; run;
proc print data=work.fit_summary noobs; run;
proc print data=work.return_summary noobs; run;
proc print data=work.flow_year noobs; format mean_alpha sd_alpha 12.6; run;
proc print data=work.rp_trade_status noobs; run;

/* The paper defines MB as market equity / book equity. Retain the SAS book-to-market
   field under its accurate name; Stata creates the guarded reciprocal before filtering. */
data out.insider_trades;
    set out.insider_trades(rename=(mb=bm));
run;
proc contents data=out.insider_trades varnum; run;

/* Recount prior-window coverage at the transaction level, including rows with no DSF match. */
proc sql;
    create table work.return_summary as
    select count(*) as ravenpack_covered_trades,
           sum(case when prior_nret=prior_expected and prior_expected>0 then 1 else 0 end) as complete_prior_windows,
           sum(case when prior_nret<prior_expected and prior_expected>0 then 1 else 0 end) as prior_stock_gaps,
           sum(case when missing(prior_nret) or missing(prior_expected) then 1 else 0 end) as no_prior_window_rows,
           sum(case when prior_nret>prior_expected then 1 else 0 end) as prior_duplicate_or_overcount
    from out.insider_trades;
quit;
proc export data=work.return_summary outfile='tables/return_window_coverage.csv' dbms=csv replace; run;
