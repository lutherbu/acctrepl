options nodate nonumber nocenter linesize=160 pagesize=60 errorabend cpucount=2;

%macro bind(lib=,env=);
data _null_;
  length full $4096 base $256 dir $4096;
  full=sysget("&env");
  if missing(full) then do;
    put "ERROR: Required input binding &env is empty.";
    abort cancel;
  end;
  base=scan(full,-1,'/');
  dir=substr(full,1,lengthn(full)-lengthn(base)-1);
  call symputx("&lib._dir",dir,'g');
run;
libname &lib "&&&lib._dir" access=readonly;
%mend;

%bind(lib=FND,env=ACCTREPL_INPUT_1)
%bind(lib=CMP,env=ACCTREPL_INPUT_2)
%bind(lib=STK,env=ACCTREPL_INPUT_3)
%bind(lib=DSF,env=ACCTREPL_INPUT_4)
%bind(lib=DNS,env=ACCTREPL_INPUT_5)
%bind(lib=WSL,env=ACCTREPL_INPUT_6)
libname OUT "data";

/* Annual source rows; ITEM5350 is the fiscal-end date, not YEAR_. */
data work.fraw;
  set FND.WRDS_WS_FUNDA(keep=code year_ freq seq ITEM5350 ITEM7536 ITEM6099
      ITEM7210 ITEM1551 ITEM1651 ITEM1751 ITEM1706 ITEM2999 ITEM2300 ITEM3501 ITEM4860);
  where freq='A' and 1991<=year_<=2010 and not missing(ITEM5350);
  fyear=year(ITEM5350);
  length stmtcurr $3;
  stmtcurr=upcase(substrn(strip(ITEM6099),1,3));
  drop ITEM6099;
run;
proc sql;
  select count(*) as annual_source_rows, count(distinct code) as annual_source_codes,
         min(fyear) as min_fyear, max(fyear) as max_fyear
  from work.fraw;
quit;
proc sort data=work.fraw out=work.fsort;
  by code fyear descending ITEM5350 descending seq;
run;
data work.funda0;
  set work.fsort;
  by code fyear;
  if first.fyear;
run;
proc sql;
  select count(*) as duplicate_code_calendar_years
  from (select code,fyear,count(*) as n from work.fraw group by code,fyear having calculated n>1);
quit;

/* Current company profile, retained as an explicit non-point-in-time proxy. */
data work.comp0;
  set CMP.WRDS_WS_COMPANY(keep=code ITEM6026 ITEM6010 ITEM6011 ITEM7021);
  length country $80;
  country=upcase(substrn(strip(ITEM6026),1,80));
  sic=floor(ITEM7021);
  if 100<=sic<1000 then industry=1;
  else if 1000<=sic<1500 then industry=2;
  else if 1500<=sic<1800 then industry=3;
  else if 2000<=sic<4000 then industry=4;
  else if 4920<=sic<4930 then industry=6;
  else if 4900<=sic<5000 then industry=5;
  else if 5200<=sic<6000 then industry=7;
  else if 6000<=sic<6800 then industry=8;
  else if 7000<=sic<9000 then industry=9;
  else if 9100<=sic<10000 then industry=10;
  else industry=.;
  if not missing(sic) then industry2=floor(sic/100);
  usflag=(country in ('US','USA') or index(country,'UNITED STATES')=1);
  keep code country sic industry industry2 usflag;
run;
proc sort data=work.comp0 out=work.comp nodupkey;
  by code;
run;
proc sql;
  select count(*) as current_profile_codes, sum(usflag) as current_us_codes,
         sum(missing(industry)) as missing_sic_group
  from work.comp;
quit;
proc sort data=work.comp(keep=country) out=work.countries nodupkey;
  by country;
run;
data work.countries;
  set work.countries;
  country_id=_n_;
run;

/* Attach the annual stock fields by the Worldscope annual key, selecting the
   closest dated stock row to the actual fiscal end. */
data work.sraw;
  set STK.WRDS_WS_STOCK(keep=code year_ freq seq date_ ITEM5201 ITEM5202
      ITEM5226 ITEM5301 ITEM5476 ITEM5491);
  where freq='A';
run;
proc sql;
  create table work.sf as
  select a.*, s.date_ as stockdate, s.ITEM5201, s.ITEM5202, s.ITEM5226,
         s.ITEM5301, s.ITEM5476, s.ITEM5491,
         abs(s.date_-a.ITEM5350) as stock_gap,
         missing(s.date_) as stock_gap_missing
  from work.funda0 as a left join work.sraw as s
    on a.code=s.code and a.year_=s.year_ and a.freq=s.freq and a.seq=s.seq;
quit;
proc sort data=work.sf out=work.sfs;
  by code fyear stock_gap_missing stock_gap descending stockdate;
run;
data work.annual1;
  set work.sfs;
  by code fyear;
  if first.fyear;
  if stock_gap>366 then call missing(ITEM5201,ITEM5202,ITEM5226,ITEM5301,ITEM5476,ITEM5491);
run;
proc sql;
  select count(*) as annual_keys, sum(not missing(ITEM5301) and ITEM5301>0) as positive_shares,
         sum(case when not missing(ITEM5491) and not missing(ITEM5301) and ITEM5301>0
                         and not missing(ITEM3501) and ITEM3501 ne 0
                         and abs(ITEM5491*ITEM5301/ITEM3501-1)<=.02 then 1 else 0 end)
             as bve_unit_agree_2pct,
         sum(case when not missing(ITEM5491) and not missing(ITEM5301) and ITEM5301>0
                         and not missing(ITEM3501) and ITEM3501 ne 0
                         then (abs(ITEM5491*ITEM5301/ITEM3501-1)<=.02) else 0 end)
             / max(1,sum(case when not missing(ITEM5491) and not missing(ITEM5301)
                         and ITEM5301>0 and not missing(ITEM3501) and ITEM3501 ne 0
                         then 1 else 0 end)) as bve_unit_share format=percent8.2
  from work.annual1;
quit;
proc sql;
  create table work.annual as
  select a.*, c.country, k.country_id, c.sic, c.industry, c.industry2, c.usflag,
         p.ITEM5350 as lagfye, p.ITEM7536 as lagstd, p.ITEM1551 as lagni,
         p.ITEM1751 as lagni_common, p.ITEM2999 as lagta, p.ITEM2300 as lagta_alt,
         p.ITEM5301 as lagshares,
         p.stmtcurr as lagcurr,
         n.ITEM5350 as leadfye, n.ITEM4860 as leadcfo,n.stmtcurr as leadcurr,
         n.ITEM2999 as leadta, n.ITEM2300 as leadta_alt
  from work.annual1 as a
  left join work.comp as c on a.code=c.code
  left join work.countries as k on c.country=k.country
  left join work.annual1 as p on a.code=p.code and a.fyear=p.fyear+1
  left join work.annual1 as n on a.code=n.code and a.fyear=n.fyear-1;
quit;
data work.annual;
  set work.annual;
  if not missing(lagfye) and not (330<=ITEM5350-lagfye<=400) then
    call missing(lagstd,lagni,lagni_common,lagta,lagta_alt,lagshares,lagcurr);
  if not missing(leadfye) and not (330<=leadfye-ITEM5350<=400) then
    call missing(leadcfo,leadta,leadta_alt);
run;

proc sql;
  create table work.firstifrs as
  select code,min(fyear) as adopt_year
  from work.annual where ITEM7536 in (2,23) group by code;
  create table work.case0 as
  select a.code as case_code, a.fyear as adopt_year, a.ITEM5350 as adop_fye,
         a.ITEM7210 as case_mkt, a.country as case_country, a.country_id as case_country_id,
         a.sic as case_sic, a.industry as industry, a.industry2 as industry2,
         a.lagstd as prior_std, a.stmtcurr as stmtcurr
  from work.firstifrs f inner join work.annual a
    on f.code=a.code and f.adopt_year=a.fyear
  where 1995<=a.fyear<=2006 and a.ITEM7536 in (2,23)
    and not missing(a.lagstd) and a.lagstd not in (2,23)
    and a.country ne '' and a.usflag=0 and not missing(a.industry)
    and a.ITEM7210>0 and not missing(a.ITEM7210)
    and 330<=a.ITEM5350-a.lagfye<=400;
quit;
proc sql;
  select count(*) as first_ifrs_candidates, count(distinct case_code) as first_ifrs_firms,
         sum(missing(case_sic)) as no_sic, sum(missing(case_mkt)) as no_market_value
  from work.case0;
quit;

/* Positive US cross-list evidence: unique primary link, unique company ID,
   date-valid US exchange name and a positive primary daily quote near adoption. */
data work.links0;
  set WSL.DS2WS_LINKTABLE(keep=code InfoCode coderank inforank startdate enddate
      PrimISO PrimISOCurrCode ExchIntCode);
  where coderank=1 and inforank=1 and not missing(InfoCode) and not missing(startdate);
run;
proc sql;
  create table work.namemap0 as
  select InfoCode, min(DsCmpyCode) as DsCmpyCode,
         count(distinct DsCmpyCode) as ncmpy
  from DNS.WRDS_DS_NAMES where not missing(DsCmpyCode)
  group by InfoCode having calculated ncmpy=1;
  create table work.case_links as
  select c.case_code,c.adopt_year,c.adop_fye,l.InfoCode,l.startdate,l.enddate,
         m.DsCmpyCode
  from work.case0 c inner join work.links0 l on c.case_code=l.code
       inner join work.namemap0 m on l.InfoCode=m.InfoCode
  where l.startdate<=c.adop_fye+14 and (l.enddate>=c.adop_fye-14 or missing(l.enddate));
  create table work.us_name_candidate as
  select distinct c.case_code,c.adopt_year,c.adop_fye,n.InfoCode as us_InfoCode,
         n.StartDate as name_start,n.EndDate as name_end,n.PrimExchMnem
  from work.case_links c inner join DNS.WRDS_DS_NAMES n
    on c.DsCmpyCode=n.DsCmpyCode
  where upcase(n.Region)='US' and n.PrimExchMnem in ('NYS','ASE','NAS','NMS','ARC')
    and n.StartDate<=c.adop_fye+14 and n.EndDate>=c.adop_fye-14;
quit;
proc sql;
  create table work.us_cross_daily as
  select distinct c.case_code,c.adopt_year,d.InfoCode,d.MarketDate,d.close
  from work.us_name_candidate c inner join DSF.WRDS_DS2DSF d
    on c.us_InfoCode=d.InfoCode and d.MarketDate between c.adop_fye-14 and c.adop_fye+14
  where upcase(d.Region)='US' and d.IsPrimQt=1 and d.close>0
    and d.MarketDate between c.name_start and c.name_end;
  create table work.xlist as
  select distinct case_code,1 as xlist_known from work.us_cross_daily;
  create table work.cases as
  select c.*,coalesce(x.xlist_known,0) as xlist_known
  from work.case0 c left join work.xlist x on c.case_code=x.case_code
  where missing(x.xlist_known);
quit;
proc sql;
  select count(*) as cases_before_xlist,
         sum(xlist_known) as xlist_removed
  from (select c.case_code,coalesce(x.xlist_known,0) as xlist_known
        from work.case0 c left join work.xlist x on c.case_code=x.case_code);
  select count(*) as cases_after_xlist from work.cases;
quit;

/* Annual controls at the adopter's calendar adoption year. */
proc sql;
  create table work.controls as
  select a.code as us_code,a.fyear as adopt_year,a.ITEM5350 as us_fye,
         a.ITEM7210 as us_mkt,a.industry,a.industry2,a.country_id
  from work.annual a
  where a.usflag=1 and not missing(a.industry) and a.ITEM7210>0
    and not missing(a.ITEM7210) and not missing(a.lagstd) and not missing(a.ITEM7536)
    and a.lagstd not in (2,23) and a.ITEM7536 not in (2,23);
  create table work.edges0 as
  select c.case_code,c.adopt_year,c.industry,c.case_mkt,
         u.us_code,u.us_mkt,abs(u.us_mkt-c.case_mkt) as cost
  from work.cases c inner join work.controls u
    on c.adopt_year=u.adopt_year and c.industry=u.industry
  where c.case_code ne u.us_code and c.case_mkt>0 and u.us_mkt>0;
  create table work.ncases as
  select industry,count(distinct case_code) as ncase
  from work.cases group by industry;
quit;
proc sql;
  select count(*) as feasible_case_control_edges,
         count(distinct case_code) as cases_with_matching_support,
         count(distinct us_code) as distinct_us_candidates
  from work.edges0;
quit;
/* Full eligible adoption-year / industry edges are retained. A two-stage
   minimum-cost flow first maximizes matches via a dummy unmatched route,
   then minimizes original absolute USD gaps over that fixed cardinality.
   Cost weights are scaled to USD millions for stable numeric optimization. */
data work.globalmatch;
  length case_code us_code cost selected 8;
  stop;
run;
%macro solveblocks;
%do g=1 %to 10;
  proc sql noprint;
    select count(*) into :m trimmed from work.cases where industry=&g;
    select count(*) into :nerr trimmed from work.cases
      where industry=&g and (missing(case_code) or case_code<=0 or case_code>=1e12 or missing(case_mkt));
    select count(*) into :merr trimmed from work.controls
      where industry=&g and (missing(us_code) or us_code<=0 or us_code>=1e12 or missing(us_mkt));
  quit;
  %if %sysevalf(&m>0) %then %do;
    %if %sysevalf(&nerr+&merr>0) %then %abort cancel;
    proc sql;
      create table work.nodes as
      select case_code as nid,1 as supply from work.cases where industry=&g
      union all
      select distinct -us_code as nid,0 as supply from work.edges0 where industry=&g;
    quit;
    data work.nodes;
      set work.nodes end=last;
      output;
      if last then do;
        nid=0; supply=0; output;
        nid=-1e12; supply=-&m; output;
      end;
    run;
    data work.edges;
      set work.edges0(where=(industry=&g));
      src=case_code; dst=-us_code; cap=1; value=abs(cost)/1e6;
      keep src dst cap value;
    run;
    data work.bypass;
      set work.nodes;
      src=nid; cap=1; value=0;
      if src>0 then dst=0;
      else if src<0 and src>-1e12 then dst=-1e12;
      else delete;
      keep src dst cap value;
    run;
    %do phase=1 %to 2;
      data work.arcs;
        set work.edges work.bypass end=last;
        %if &phase=1 %then %do; value=0; %end;
        output;
        if last then do;
          src=0; dst=-1e12;
          %if &phase=1 %then %do;
            cap=&m; value=1; output;
          %end;
          %else %do;
            cap=&h; value=0; output;
          %end;
        end;
      run;
      proc optnet direction=directed data_links=work.arcs data_nodes=work.nodes
                  out_links=work.flowout;
        data_links_var from=src to=dst upper=cap weight=value;
        data_nodes_var node=nid weight=supply;
        mincostflow;
      run;
      %put FLOW_BLOCK=&g PHASE=&phase &_OROPTNET_;
      data _null_;
        length flow_status $200;
        flow_status=compress(symget('_OROPTNET_'),' ');
        if flow_status ne 'STATUS=OKMCF=OPTIMAL' then do;
          put 'ERROR: Nonoptimal minimum-cost-flow status: ' flow_status;
          abort cancel;
        end;
      run;
      %if &phase=1 %then %do;
        proc sql noprint;
          select round(mcf_flow) into :h trimmed
          from work.flowout where src=0 and dst=-1e12;
        quit;
      %end;
      %else %do;
        proc sql;
          create table work.blocksol as
          select f.src as case_code,-f.dst as us_code,e.cost,f.mcf_flow as selected
          from work.flowout f inner join work.edges0 e
            on f.src=e.case_code and -f.dst=e.us_code and e.industry=&g
          where f.src>0 and f.dst<0 and f.mcf_flow>0.5;
          select &g as industry,&m as candidate_cases,&h as unmatched,
                 count(*) as pairs,count(distinct case_code) as distinct_cases,
                 count(distinct us_code) as distinct_us,
                 sum(cost) as absolute_usd_cost format=22.2,
                 sum(abs(selected-1)>1e-8) as fractional_assignments
          from work.blocksol;
        quit;
        proc append base=work.globalmatch data=work.blocksol force; run;
      %end;
    %end;
  %end;
%end;
%mend;
%solveblocks
proc sql;
  select count(*) as assigned_pairs,
         count(distinct case_code) as distinct_cases,
         count(distinct us_code) as distinct_us_controls,
         sum(abs(selected-1)>1e-8) as fractional_assignments,
         sum(cost) as total_absolute_usd_cost format=comma22.2
  from work.globalmatch;
quit;

/* Nearest-per-case with reuse is a labeled matching sensitivity. */
proc sort data=work.edges0 out=work.edge_nearest;
  by case_code cost us_code;
run;
data work.reusematch;
  set work.edge_nearest;
  by case_code;
  if first.case_code;
  selected=1;
run;
data work.matchall;
  set work.globalmatch(in=g) work.reusematch(in=r);
  if g then match_mode=1;
  else match_mode=2;
run;
proc sql;
  create table work.pairbase as
  select m.match_mode,m.case_code,m.us_code,m.cost,
         c.adopt_year,c.case_mkt,u.us_mkt,
         abs(c.case_mkt-u.us_mkt) as size_gap,
         calculated size_gap/c.case_mkt as cal_ifrs,
         calculated size_gap/((c.case_mkt+u.us_mkt)/2) as cal_mean,
         calculated size_gap/u.us_mkt as cal_us
  from work.matchall m inner join work.cases c on m.case_code=c.case_code
       inner join work.controls u on m.us_code=u.us_code and c.adopt_year=u.adopt_year;
quit;
data work.pairs;
  set work.pairbase;
  if cal_ifrs<=.5 then do; caliper_mode=1; output; end;
  if cal_mean<=.5 then do; caliper_mode=2; output; end;
  if cal_us<=.5 then do; caliper_mode=3; output; end;
run;
proc sql;
  select match_mode,caliper_mode,count(*) as pairs,
         count(distinct case_code) as distinct_ifrs,
         count(distinct us_code) as distinct_us,
         sum(size_gap) as total_absolute_gap format=comma20.2,
         mean(cal_ifrs) as mean_ifrs_caliper format=8.4,
         max(cal_ifrs) as max_ifrs_caliper format=8.4
  from work.pairs group by match_mode,caliper_mode;
quit;

/* Common annual overlap. */
proc sql;
  create table work.pairyear as
  select p.match_mode,p.caliper_mode,p.case_code as pair_id,p.adopt_year,
         p.case_mkt,p.us_mkt,p.size_gap,p.cal_ifrs,p.cost,
         c.code as case_code,c.fyear,c.ITEM5350 as case_fye,
         u.code as us_code,u.ITEM5350 as us_fye
  from work.pairs p
  inner join work.annual c on c.code=p.case_code and 1992<=c.fyear<=2009
  inner join work.annual u on u.code=p.us_code and u.fyear=c.fyear;
quit;
proc sql;
  select match_mode,caliper_mode,
         count(*) as common_pairyears,
         count(distinct pair_id) as pairs_with_common_data,
         sum(fyear=adopt_year) as transition_pairyears
  from work.pairyear group by match_mode,caliper_mode;
quit;

/* Unique annual events, with the selected price link active at the fiscal end. */
proc sql;
  create table work.events0 as
  select distinct case_code as code,fyear,case_fye as fye from work.pairyear
  union
  select distinct us_code as code,fyear,us_fye as fye from work.pairyear;
  create table work.events1 as
  select distinct e.code,e.fyear,e.fye,l.InfoCode,l.startdate,l.enddate
  from work.events0 e inner join work.links0 l
    on e.code=l.code and l.startdate<=e.fye and (l.enddate>=e.fye or missing(l.enddate));
  create table work.eventcount as
  select e.code,e.fyear,e.fye,count(distinct l.InfoCode) as nlink
  from work.events0 e left join work.events1 l
    on e.code=l.code and e.fyear=l.fyear and e.fye=l.fye
  group by e.code,e.fyear,e.fye;
quit;
proc sort data=work.events1 out=work.events1_s;
  by code fyear fye InfoCode descending startdate descending enddate;
run;
data work.events1_one;
  set work.events1_s;
  by code fyear fye InfoCode;
  if first.InfoCode;
run;
proc sql;
  create table work.events as
  select e.code,e.fyear,e.fye,l.InfoCode,l.startdate as link_start,
         l.enddate as link_end,coalesce(c.nlink,0) as nlink
  from work.events0 e left join work.eventcount c
    on e.code=c.code and e.fyear=c.fyear and e.fye=c.fye
  left join work.events1_one l
    on e.code=l.code and e.fyear=l.fyear and e.fye=l.fye
  where calculated nlink in (0,1);
quit;
data work.events;
  set work.events;
  if nlink ne 1 then call missing(InfoCode,link_start,link_end);
  t6=intnx('month',fye,6,'same');
  tbeg=intnx('month',fye,-12,'same');
  tr0=intnx('month',fye,-9,'same');
  tr1=intnx('month',fye,3,'same');
  format fye t6 tbeg tr0 tr1 link_start link_end date9.;
run;
proc sql;
  select count(*) as firm_year_events,count(*)-sum(nlink=1) as nonunique_or_missing_fye_link
  from work.events;
quit;

/* The event-specific range and InfoCode join bounds the 134.6 GB daily source
   to the dated primary links and the original return/price windows. */
proc sql;
  create table work.daily_event as
  select e.code,e.fyear,e.fye,e.InfoCode,e.t6,e.tbeg,e.tr0,e.tr1,
         d.MarketDate,d.close,d.close_usd,d.currency,d.CumAdjFactor,d.AdjType,
         d.ri,d.ri_usd,d.numshrs,d.mktcap_usd,d.Region,d.IsPrimQt
  from work.events e inner join DSF.WRDS_DS2DSF d
    on e.InfoCode=d.InfoCode
  where e.nlink=1 and d.MarketDate between e.tbeg-14 and e.t6+14
    and d.MarketDate>=e.link_start and (d.MarketDate<=e.link_end or missing(e.link_end))
    and d.IsPrimQt=1 and d.close>0 and d.ri>0;
quit;
proc sql;
  create table work.daily_counts as
  select code,fyear,MarketDate,count(*) as nquotes
  from work.daily_event group by code,fyear,MarketDate;
  create table work.daily_event_s as
  select d.* from work.daily_event d inner join work.daily_counts c
    on d.code=c.code and d.fyear=c.fyear and d.MarketDate=c.MarketDate
  where c.nquotes=1;
  select count(*) as daily_event_dates,sum(nquotes>1) as ambiguous_primary_dates
  from work.daily_counts;
quit;
proc sort data=work.daily_event_s;
  by code fyear MarketDate;
run;
proc sql;
  create table work.qdates as
  select e.code,e.fyear,e.fye,e.InfoCode,e.t6,e.tbeg,e.tr0,e.tr1,
    max(case when d.MarketDate<=e.fye and d.MarketDate>=e.fye-14 then d.MarketDate else . end) as fye_q,
    min(case when d.MarketDate>=e.t6 and d.MarketDate<=e.t6+14 then d.MarketDate else . end) as six_q,
    min(case when d.MarketDate>=e.tbeg and d.MarketDate<=e.tbeg+14 then d.MarketDate else . end) as beg_q,
    max(case when d.MarketDate<=e.tr0 and d.MarketDate>=e.tr0-14 then d.MarketDate else . end) as ret0_q,
    min(case when d.MarketDate>=e.tr1 and d.MarketDate<=e.tr1+14 then d.MarketDate else . end) as ret1_q
  from work.events e left join work.daily_event_s d
    on e.code=d.code and e.fyear=d.fyear and e.InfoCode=d.InfoCode
  group by e.code,e.fyear,e.fye,e.InfoCode,e.t6,e.tbeg,e.tr0,e.tr1;
  create table work.market0 as
  select q.*,
    f.close as fye_close,f.close_usd as fye_close_usd,f.currency as fye_curr,
    f.CumAdjFactor as fye_factor,f.AdjType as fye_adjtype,f.numshrs as fye_numshrs,
    s.close as six_close,s.close_usd as six_close_usd,s.currency as six_curr,
    s.CumAdjFactor as six_factor,s.AdjType as six_adjtype,
    b.close as beg_close,b.close_usd as beg_close_usd,b.currency as beg_curr,
    b.CumAdjFactor as beg_factor,b.AdjType as beg_adjtype,
    r0.ri as ri_start,r1.ri as ri_end,
    f.mktcap_usd as ds_mktcap_usd
  from work.qdates q
  left join work.daily_event_s f on q.code=f.code and q.fyear=f.fyear and q.fye_q=f.MarketDate
  left join work.daily_event_s s on q.code=s.code and q.fyear=s.fyear and q.six_q=s.MarketDate
  left join work.daily_event_s b on q.code=b.code and q.fyear=b.fyear and q.beg_q=b.MarketDate
  left join work.daily_event_s r0 on q.code=r0.code and q.fyear=r0.fyear and q.ret0_q=r0.MarketDate
  left join work.daily_event_s r1 on q.code=r1.code and q.fyear=r1.fyear and q.ret1_q=r1.MarketDate;
quit;
proc sql;
  select count(*) as quote_events,
    sum(not missing(fye_q)) as fye_quote_n,sum(not missing(six_q)) as six_month_quote_n,
    sum(not missing(beg_q)) as opening_quote_n,
    sum(not missing(ret0_q) and not missing(ret1_q)) as return_endpoint_n,
    sum(not missing(fye_curr) and not missing(six_curr) and fye_curr=six_curr) as stable_currency_n,
    sum(six_adjtype=2) as adjtype2_six_n,
    sum(not missing(fye_factor) and not missing(six_factor) and six_factor>0
        and abs(fye_factor/six_factor-1)>.01) as factor_changed_n
  from work.market0;
quit;
proc sql;
  create table work.metrics0 as
  select a.code,a.fyear,a.ITEM5350 as fye,a.country,a.country_id,a.industry,a.industry2,
         a.stmtcurr,a.ITEM7536 as std_code,a.ITEM1551,a.ITEM1651,a.ITEM1751,a.ITEM1706,
         a.ITEM2999,a.ITEM2300,a.ITEM3501,a.ITEM4860,a.ITEM7210,a.ITEM5301,
         a.ITEM5201,a.ITEM5202,a.ITEM5226,a.ITEM5476,a.ITEM5491,
         a.lagfye,a.lagstd,a.lagni,a.lagni_common,a.lagta,a.lagta_alt,a.lagshares,a.lagcurr,
         a.leadfye,a.leadcfo,a.leadta,a.leadta_alt,a.leadcurr,a.stockdate,a.stock_gap,
         m.fye_q,m.six_q,m.beg_q,m.ret0_q,m.ret1_q,m.fye_close,m.fye_close_usd,m.fye_curr,
         m.fye_factor,m.fye_numshrs,m.fye_adjtype,
         m.six_close,m.six_close_usd,m.six_curr,m.six_factor,m.six_adjtype,
         m.beg_close,m.beg_close_usd,m.beg_curr,m.beg_factor,m.beg_adjtype,m.ri_start,m.ri_end,
         mp.fye_factor as lag_fye_factor,mp.fye_curr as lag_fye_curr,
         m.ds_mktcap_usd
  from work.annual a left join work.market0 m on a.code=m.code and a.fyear=m.fyear
  left join work.market0 mp on a.code=mp.code and a.fyear=mp.fyear+1;
quit;
data work.metrics;
  set work.metrics0;
  length fxrate 8;
  if not missing(fye_close) and fye_close>0 and not missing(fye_close_usd) then fxrate=fye_close_usd/fye_close;
  if stmtcurr ne '' and stmtcurr=fye_curr and stmtcurr=six_curr and
     ITEM5301>0 and not missing(ITEM5301) and not missing(ITEM5491) and
     fye_factor>0 and six_factor>0 and fye_adjtype=six_adjtype and fxrate>0 then do;
    share_to_six=fye_factor/six_factor;
    price_usd=six_close_usd;
    ni_usd=(ITEM1551/ITEM5301)*share_to_six*fxrate;
    bve_usd=ITEM5491*share_to_six*fxrate;
    ni_eps_alt_usd=ITEM5202*share_to_six*fxrate;
    bve_alt_usd=ITEM5476*share_to_six*fxrate;
  end;
  if not missing(stmtcurr) and stmtcurr=fye_curr and stmtcurr=beg_curr and
     fye_factor>0 and beg_factor>0 and fye_adjtype=beg_adjtype and ITEM5301>0 and beg_close>0 then do;
    eps_beg=(ITEM1551/ITEM5301)*(fye_factor/beg_factor);
    ni_yield=eps_beg/beg_close;
    if not missing(lagni) and lagshares>0 and lagcurr=stmtcurr and lag_fye_curr=stmtcurr
       and lag_fye_factor>0 then do;
      eps_lag_beg=(lagni/lagshares)*(lag_fye_factor/beg_factor);
      dni_beg=(eps_beg-eps_lag_beg)/beg_close;
    end;
    if not missing(ni_yield) then loss=(ni_yield<0);
  end;
  if not missing(ri_start) and not missing(ri_end) and ri_start>0 then ret_total=ri_end/ri_start-1;
  if not missing(ITEM4860) and not missing(ITEM2999) and ITEM2999>0 then cf_now=ITEM4860/ITEM2999;
  if not missing(leadcfo) and not missing(ITEM2999) and ITEM2999>0
     and leadcurr=stmtcurr then cf_fwd=leadcfo/ITEM2999;
  if not missing(ITEM1551) and not missing(lagta) and lagta>0
     and lagcurr=stmtcurr then ni_ta=ITEM1551/lagta;
  if not missing(ITEM1751) and not missing(lagta) and lagta>0
     and lagcurr=stmtcurr then ni_common_ta=ITEM1751/lagta;
  if not missing(leadcfo) and not missing(ITEM2300) and ITEM2300>0
     and leadcurr=stmtcurr then cf_alt=leadcfo/ITEM2300;
  if not missing(ITEM1551) and not missing(lagta_alt) and lagta_alt>0
     and lagcurr=stmtcurr then ni_ta_alt=ITEM1551/lagta_alt;
  if fye_factor>0 and six_factor>0 then factor_ratio=fye_factor/six_factor;
  factor_stable=(not missing(factor_ratio) and abs(factor_ratio-1)<=.01);
  share_ratio=.;
  if fye_numshrs>0 and fye_factor>0 and ITEM5301>0 then share_ratio=ITEM5301/(fye_numshrs*fye_factor);
  if stmtcurr ne fye_curr then currency_match=0;
  else if stmtcurr='' or fye_curr='' then currency_match=.;
  else currency_match=1;
  keep code fyear fye country country_id industry industry2 stmtcurr std_code
       ITEM1551 ITEM1651 ITEM1751 ITEM1706 ITEM2999 ITEM2300 ITEM3501 ITEM4860 ITEM7210
       ITEM5301 ITEM5201 ITEM5202 ITEM5226 ITEM5476 ITEM5491 lagfye lagstd lagni
       lagni_common lagta lagta_alt lagshares lagcurr leadfye leadcfo leadta leadta_alt leadcurr
       stockdate stock_gap fye_q six_q beg_q ret0_q ret1_q fye_close fye_close_usd
       fye_curr fye_factor fye_numshrs fye_adjtype six_close six_close_usd six_curr six_factor
       six_adjtype beg_close beg_close_usd beg_curr beg_factor beg_adjtype ri_start ri_end
       lag_fye_factor lag_fye_curr ds_mktcap_usd
       fxrate share_to_six price_usd ni_usd bve_usd ni_eps_alt_usd bve_alt_usd eps_beg
       eps_lag_beg ni_yield dni_beg loss ret_total cf_now cf_fwd ni_ta ni_common_ta
       cf_alt ni_ta_alt factor_ratio factor_stable share_ratio currency_match;
run;

/* Restore paired long observations and retain model-specific complete-case
   flags by construction rather than forcing one equation's screen on all. */
proc sql;
  create table work.pw as
  select p.*,
    c.country_id as c_country,c.industry as c_industry,c.industry2 as c_industry2,
    c.fye as c_fye,c.price_usd as c_price,c.ni_usd as c_ni,c.bve_usd as c_bve,
    c.fye_q as c_fye_q,c.six_q as c_six_q,c.beg_q as c_beg_q,
    c.ret0_q as c_ret0_q,c.ret1_q as c_ret1_q,c.factor_ratio as c_factor_ratio,
    c.six_adjtype as c_adjtype,c.fye_adjtype as c_fye_adjtype,c.beg_adjtype as c_beg_adjtype,
    c.ni_eps_alt_usd as c_ni_alt,c.bve_alt_usd as c_bve_alt,
    c.ret_total as c_ret,c.ni_yield as c_niy,c.dni_beg as c_dniy,c.loss as c_loss,
    c.cf_fwd as c_cf,c.ni_ta as c_nita,c.ni_common_ta as c_nita_common,
    c.cf_alt as c_cf_alt,c.ni_ta_alt as c_nita_alt,c.factor_stable as c_factor_stable,
    c.currency_match as c_curr_match,c.share_ratio as c_share_ratio,
    u.country_id as u_country,u.industry as u_industry,u.industry2 as u_industry2,
    u.fye as u_fye,u.price_usd as u_price,u.ni_usd as u_ni,u.bve_usd as u_bve,
    u.fye_q as u_fye_q,u.six_q as u_six_q,u.beg_q as u_beg_q,
    u.ret0_q as u_ret0_q,u.ret1_q as u_ret1_q,u.factor_ratio as u_factor_ratio,
    u.six_adjtype as u_adjtype,u.fye_adjtype as u_fye_adjtype,u.beg_adjtype as u_beg_adjtype,
    u.ni_eps_alt_usd as u_ni_alt,u.bve_alt_usd as u_bve_alt,
    u.ret_total as u_ret,u.ni_yield as u_niy,u.dni_beg as u_dniy,u.loss as u_loss,
    u.cf_fwd as u_cf,u.ni_ta as u_nita,u.ni_common_ta as u_nita_common,
    u.cf_alt as u_cf_alt,u.ni_ta_alt as u_nita_alt,u.factor_stable as u_factor_stable,
    u.currency_match as u_curr_match,u.share_ratio as u_share_ratio
  from work.pairyear p
  left join work.metrics c on p.case_code=c.code and p.fyear=c.fyear
  left join work.metrics u on p.us_code=u.code and p.fyear=u.fyear;
quit;
data work.ifrsrows;
  set work.pw;
  role=1; firm_code=case_code; country_id=c_country; industry=c_industry; industry2=c_industry2;
  fye=c_fye; price_usd=c_price; ni_usd=c_ni; bve_usd=c_bve;
  ni_eps_alt_usd=c_ni_alt; bve_alt_usd=c_bve_alt;
  ret_total=c_ret; ni_yield=c_niy; dni_yield=c_dniy; loss=c_loss;
  cf_fwd=c_cf; ni_ta=c_nita; ni_common_ta=c_nita_common; cf_alt=c_cf_alt; ni_ta_alt=c_nita_alt;
  factor_stable=c_factor_stable; factor_ratio=c_factor_ratio;
  currency_match=c_curr_match; share_ratio=c_share_ratio;
  fye_q=c_fye_q; six_q=c_six_q; beg_q=c_beg_q; ret0_q=c_ret0_q; ret1_q=c_ret1_q;
  six_adjtype=c_adjtype; fye_adjtype=c_fye_adjtype; beg_adjtype=c_beg_adjtype;
  output;
run;
data work.usrows;
  set work.pw;
  role=0; firm_code=us_code; country_id=u_country; industry=u_industry; industry2=u_industry2;
  fye=u_fye; price_usd=u_price; ni_usd=u_ni; bve_usd=u_bve;
  ni_eps_alt_usd=u_ni_alt; bve_alt_usd=u_bve_alt;
  ret_total=u_ret; ni_yield=u_niy; dni_yield=u_dniy; loss=u_loss;
  cf_fwd=u_cf; ni_ta=u_nita; ni_common_ta=u_nita_common; cf_alt=u_cf_alt; ni_ta_alt=u_nita_alt;
  factor_stable=u_factor_stable; factor_ratio=u_factor_ratio;
  currency_match=u_curr_match; share_ratio=u_share_ratio;
  fye_q=u_fye_q; six_q=u_six_q; beg_q=u_beg_q; ret0_q=u_ret0_q; ret1_q=u_ret1_q;
  six_adjtype=u_adjtype; fye_adjtype=u_fye_adjtype; beg_adjtype=u_beg_adjtype;
  output;
run;
data work.long0;
  set work.ifrsrows work.usrows;
  period=(fyear>=adopt_year);
  if fyear<adopt_year then post_strict=0;
  else if fyear>adopt_year then post_strict=1;
  else post_strict=.;
  price_ok=(not missing(price_usd) and not missing(bve_usd) and not missing(ni_usd)
      and not missing(country_id) and not missing(industry));
  return_ok=(not missing(ret_total) and not missing(ni_yield) and not missing(dni_yield)
      and not missing(loss) and not missing(country_id) and not missing(industry));
  cash_ok=(not missing(cf_fwd) and not missing(ni_ta) and not missing(country_id)
      and not missing(industry));
  output;
run;
proc sql;
  create table work.pairflags as
  select match_mode,caliper_mode,pair_id,fyear,
         sum(price_ok) as n_price,
         sum(return_ok) as n_return,
         sum(cash_ok) as n_cash
  from work.long0 group by match_mode,caliper_mode,pair_id,fyear;
  create table work.long1 as
  select a.*,f.n_price,f.n_return,f.n_cash
  from work.long0 a left join work.pairflags f
  on a.match_mode=f.match_mode and a.caliper_mode=f.caliper_mode
     and a.pair_id=f.pair_id and a.fyear=f.fyear;
quit;
proc sql;
  select match_mode,caliper_mode,period,
         count(distinct case when role=1 then pair_id end) as pairs,
         sum(role=1) as pairyears,
         sum(n_price=2 and role=1) as price_pairyears,
         sum(n_return=2 and role=1) as return_pairyears,
         sum(n_cash=2 and role=1) as cash_pairyears,
         sum(role=1 and fyear=adopt_year) as transition_pairyears,
         sum(role=1 and currency_match=0) as currency_mismatch_cases,
         sum(role=1 and not missing(factor_stable) and factor_stable=0) as changing_factor_cases
  from work.long1 group by match_mode,caliper_mode,period;
quit;
proc means data=work.long1 n mean p50 std min max;
  class match_mode caliper_mode role;
  var price_usd ni_usd bve_usd ret_total ni_yield dni_yield cf_fwd ni_ta share_ratio factor_ratio;
run;

data OUT.ifrs_us_pairs;
  set work.long1;
  keep match_mode caliper_mode pair_id adopt_year fyear role firm_code country_id industry industry2
       period post_strict n_price n_return n_cash price_ok return_ok cash_ok
       price_usd bve_usd ni_usd ni_eps_alt_usd bve_alt_usd ret_total ni_yield dni_yield loss
       cf_fwd ni_ta ni_common_ta cf_alt ni_ta_alt factor_stable currency_match share_ratio
       fye fye_q six_q beg_q ret0_q ret1_q factor_ratio fye_adjtype six_adjtype beg_adjtype
       case_mkt us_mkt size_gap cal_ifrs cost;
run;
proc sort data=OUT.ifrs_us_pairs;
  by match_mode caliper_mode pair_id fyear role;
run;
proc sql;
  select match_mode,caliper_mode,period,
         sum(role=1 and n_price=2) as N_price_pairyears,
         sum(role=1 and n_return=2) as N_return_pairyears,
         sum(role=1 and n_cash=2) as N_cashflow_pairyears
  from OUT.ifrs_us_pairs group by match_mode,caliper_mode,period;
quit;
