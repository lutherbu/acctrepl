options errorabend nodate nonumber nocenter linesize=180 pagesize=120 cpucount=2;

%let root=%sysget(ACCTREPL_SAS_ROOT);
filename in1 "%sysget(ACCTREPL_INPUT_1)";
filename in2 "%sysget(ACCTREPL_INPUT_2)";
filename in3 "%sysget(ACCTREPL_INPUT_3)";
filename in4 "%sysget(ACCTREPL_INPUT_4)";
filename in5 "%sysget(ACCTREPL_INPUT_5)";
filename in6 "%sysget(ACCTREPL_INPUT_6)";
filename in7 "%sysget(ACCTREPL_INPUT_7)";
filename in8 "%sysget(ACCTREPL_INPUT_8)";
filename in9 "%sysget(ACCTREPL_INPUT_9)";
filename in10 "%sysget(ACCTREPL_INPUT_10)";
filename in11 "%sysget(ACCTREPL_INPUT_11)";
filename in12 "%sysget(ACCTREPL_INPUT_12)";

%macro guard(ref);
  %if %sysfunc(fexist(&ref))=0 %then %do;
    %put ERROR: Prepared input binding &ref is unavailable.;
    %abort cancel;
  %end;
%mend;
%guard(in1) %guard(in2) %guard(in3) %guard(in4) %guard(in5) %guard(in6)
%guard(in7) %guard(in8) %guard(in9) %guard(in10) %guard(in11) %guard(in12)

libname cm "&root./comp/d_na" access=readonly;
libname sg "&root./comp/d_seghist" access=readonly;
libname ib "&root./ibes" access=readonly;
libname cr "&root./crsp/a_stock" access=readonly;
libname cc "&root./crsp/a_ccm" access=readonly;
libname wc "&root./sec/common" access=readonly;
libname se "&root./sec/sa" access=readonly;
libname il "&root./wrdsapps/linking/iclink" access=readonly;
libname out "data";

data annual0;
  set cm.funda(keep=gvkey datadate fyear fyr indfmt consol datafmt fic curcd sale ib ni
    prcc_f csho sich cusip where=(fyear>=1996 and fyear<=1999 and indfmt='INDL' and consol='C' and datafmt='STD'));
  if fic='USA';
  if not missing(sich) then sic4=put(sich,z4.);
run;

proc sql;
  create table anndup as
    select gvkey,datadate,count(*) as nrow
    from annual0 group by gvkey,datadate;
  create table annual as
    select a.* from annual0 as a inner join anndup as d
      on a.gvkey=d.gvkey and a.datadate=d.datadate
    where d.nrow=1;
  select count(*) as gvkey_datadate_keys,
      sum(nrow>1) as duplicate_annual_keys,
      sum(nrow-1) as duplicate_annual_rows_removed
    from anndup;
  create table eventcand as
    select a.gvkey,year(a.datadate) as adopyr,a.fyear as adopt_fyear,a.datadate as addt,
      a.fyr as adopt_fyr,l.datadate as lagdt,l.fyear as lagyr,l.fyr as lag_fyr,
      l.sale as firm_sale,a.sale as adopt_sale,
      l.ib as firm_ib,l.ni as firm_ni,l.curcd as firm_curcd,
      l.prcc_f,l.csho,l.sich,l.cusip
    from annual as a inner join annual as l
      on a.gvkey=l.gvkey and l.fyear=a.fyear-1
    where year(a.datadate) in (1998,1999)
      and l.datadate between '15DEC1997'd and '14DEC1998'd
      and a.datadate-l.datadate between 335 and 395;
  create table events0 as
    select * from eventcand
    where adopt_fyr=lag_fyr
      and year(addt)=year(lagdt)+1
      and month(addt)=month(lagdt)
      and year(addt)=adopyr;
  select count(*) as date_window_events,count(distinct gvkey) as date_window_firms,
      sum(adopt_fyr ne lag_fyr) as fye_month_changes,
      sum(year(addt) ne year(lagdt)+1 or month(addt) ne month(lagdt)) as date_alignment_exclusions,
      sum(adopt_fyear ne adopyr) as fyear_calendar_disagreements,
      sum(month(lagdt) ne lag_fyr or month(addt) ne adopt_fyr) as datadate_fyr_month_mismatches,
      sum(adopt_fyr=12 and (month(lagdt) ne 12 or month(addt) ne 12)) as december_week_date_mismatches
    from eventcand;
  select count(*) as aligned_events,count(distinct gvkey) as aligned_firms,
      min(addt-lagdt) as min_days,max(addt-lagdt) as max_days
    from events0;
  select year(addt) as adoption_calendar_year,adopt_fyr,count(*) as events,
      count(distinct gvkey) as firms
    from events0 group by calculated adoption_calendar_year,adopt_fyr;
quit;

proc sql;
  create table eventkey as
    select gvkey,count(*) as nrow
    from events0 group by gvkey;
  create table events1 as
    select e.* from events0 as e inner join eventkey as k
      on e.gvkey=k.gvkey
    where k.nrow=1;
  select count(*) as unique_event_keys,
      sum(nrow>1) as duplicate_keys,
      sum(nrow-1) as duplicate_event_rows_removed
    from eventkey;
  select count(*) as retained_events,count(distinct gvkey) as retained_firms
    from events1;
quit;
data events;
  set events1;
  eventid=_n_;
  target_sale_lag20=(not missing(firm_sale) and firm_sale>=20);
  target_sale_adopt20=(not missing(adopt_sale) and adopt_sale>=20);
  target_sale_both20=(target_sale_lag20=1 and target_sale_adopt20=1);
  label target_sale_lag20='Lag FYE target sales at least $20m'
    target_sale_adopt20='Adoption FYE target sales at least $20m'
    target_sale_both20='Both target sales screens pass';
  format lagdt addt date9.;
  market_equity=abs(prcc_f)*csho;
  if not missing(market_equity) and market_equity>0 then logmkt=log(market_equity);
run;
proc sort data=events; by eventid; run;

data secforms;
  set se.wrds_nlpsa(keep=cik fdate accession form where=(fdate>='01JAN1997'd and fdate<='31DEC2000'd));
  if upcase(strip(form)) in ('10-K','10-K405') and not missing(fdate);
  keep cik fdate accession form;
run;

proc sql;
  create table form_old0 as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,
      f.fdate,f.accession,f.form,'OLD' as role length=3
    from secforms as f inner join wc.wciklink_gvkey as l
      on strip(f.cik)=strip(l.cik)
    inner join events as e on strip(e.gvkey)=strip(l.gvkey)
    where f.fdate between e.lagdt+1 and e.lagdt+180
      and (missing(l.link_start_date) or l.link_start_date<=f.fdate)
      and (missing(l.link_end_date) or l.link_end_date>=f.fdate);
  create table form_new0 as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,
      f.fdate,f.accession,f.form,'NEW' as role length=3
    from secforms as f inner join wc.wciklink_gvkey as l
      on strip(f.cik)=strip(l.cik)
    inner join events as e on strip(e.gvkey)=strip(l.gvkey)
    where f.fdate between e.addt+1 and e.addt+180
      and (missing(l.link_start_date) or l.link_start_date<=f.fdate)
      and (missing(l.link_end_date) or l.link_end_date>=f.fdate);
quit;
data form0;
  set form_old0 form_new0;
run;
proc sql;
  create table formstats as
    select eventid,role,min(fdate) as filing_date,count(distinct fdate) as nfiling
    from form0 group by eventid,role;
quit;
proc sort data=formstats; by eventid role; run;
proc transpose data=formstats out=formwide(drop=_name_) prefix=filing_;
  by eventid;
  id role;
  var filing_date;
run;
proc transpose data=formstats out=formcount(drop=_name_) prefix=nfiling_;
  by eventid;
  id role;
  var nfiling;
run;
proc sort data=formwide; by eventid; run;
proc sort data=formcount; by eventid; run;
data evfile;
  merge events formwide formcount;
  by eventid;
  if not missing(filing_OLD) and not missing(filing_NEW);
  format filing_OLD filing_NEW date9.;
run;

data segbase;
  set sg.wrds_segmerged(keep=gvkey datadate srcdate stype sid sales ops curcds sics1 snms
    where=(stype='BUSSEG' and datadate>='01JAN1996'd and datadate<='31DEC1999'd));
  if not missing(sid);
  sicok=(prxmatch('/^[0-9]{4}$/',strip(sics1))>0);
  nameok=(prxmatch('/\b(CORP(ORATE)?|OTHERS?)\b/i',strip(snms))>0);
run;

proc sql;
  create table sold as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,'14' as vintage length=3,
      s.sid,s.sales,s.ops,s.curcds,s.sics1,s.snms,s.sicok,s.nameok
    from evfile as e inner join segbase as s
      on e.gvkey=s.gvkey and s.datadate=e.lagdt and s.srcdate=e.lagdt;
  create table snew as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,'131' as vintage length=3,
      s.sid,s.sales,s.ops,s.curcds,s.sics1,s.snms,s.sicok,s.nameok
    from evfile as e inner join segbase as s
      on e.gvkey=s.gvkey and s.datadate=e.lagdt and s.srcdate=e.addt;
quit;
data segrows;
  set sold snew;
run;
proc sql;
  create table sold_unique as
    select eventid,sid,max(sics1) as sics1,max(sales) as sales,max(ops) as ops
    from sold group by eventid,sid having count(*)=1;
  create table snew_unique as
    select eventid,sid,max(sics1) as sics1,max(sales) as sales,max(ops) as ops
    from snew group by eventid,sid having count(*)=1;
  create table segcmp as
    select coalesce(a.eventid,b.eventid) as eventid,
      a.sid as sid14,b.sid as sid131,a.sics1 as sic14,b.sics1 as sic131,
      a.sales as sales14,b.sales as sales131,a.ops as ops14,b.ops as ops131
    from sold_unique as a full join snew_unique as b on a.eventid=b.eventid and a.sid=b.sid;
  create table segdelta as
    select eventid,
      sum(missing(sid14)) as n_newonly_sid,
      sum(missing(sid131)) as n_oldonly_sid,
      sum(not missing(sid14) and not missing(sid131)) as n_common_sid,
      sum(not missing(sid14) and not missing(sid131) and
          not missing(sic14) and not missing(sic131) and strip(sic14) ne strip(sic131)) as n_sic_changed,
      sum(not missing(sid14) and not missing(sid131) and
          not missing(sales14) and not missing(sales131) and
          abs(sales14-sales131)>1e-8*max(1,abs(sales14),abs(sales131))) as n_sales_changed,
      sum(not missing(sid14) and not missing(sid131) and
          not missing(ops14) and not missing(ops131) and
          abs(ops14-ops131)>1e-8*max(1,abs(ops14),abs(ops131))) as n_ops_changed
    from segcmp group by eventid;
quit;
proc sort data=segdelta; by eventid; run;
proc sort data=segrows out=segrows_s;
  by eventid vintage sid;
run;

proc sql;
  create table segsum0 as
    select eventid,vintage,count(*) as nrow,count(distinct sid) as nsid,
      count(sales) as nsales,count(ops) as nops,
      sum(sales) as segsales,sum(ops) as segops,
      sum(case when curcds='USD' then 1 else 0 end) as nusd,
      sum(sicok) as nsic,
      sum(case when sicok=1 or nameok=1 then 1 else 0 end) as nname
    from segrows_s group by eventid,vintage;
quit;
proc sort data=segsum0; by eventid vintage; run;
proc sort data=segrows_s; by eventid vintage; run;
proc sort data=segsum0; by eventid vintage; run;
data segshare;
  merge segrows_s segsum0;
  by eventid vintage;
  if not missing(segsales) and segsales ne 0 then hpart=(sales/segsales)**2;
run;
proc summary data=segshare nway;
  class eventid vintage;
  var hpart;
  output out=herf(drop=_type_ _freq_) sum=herf;
run;
proc sort data=herf; by eventid vintage; run;
data segsum;
  merge segsum0 herf;
  by eventid vintage;
run;
proc sql;
  create table seg14 as
    select eventid,nrow as nrow14,nsid as nsid14,nsales as nsales14,nops as nops14,
      segsales as segsales14,segops as segops14,nusd as nusd14,nsic as nsic14,
      nname as nname14,herf as herf14
    from segsum where vintage='14';
  create table seg131 as
    select eventid,nrow as nrow131,nsid as nsid131,nsales as nsales131,nops as nops131,
      segsales as segsales131,segops as segops131,nusd as nusd131,nsic as nsic131,
      nname as nname131,herf as herf131
    from segsum where vintage='131';
  create table segwide as
    select e.eventid,a.nrow14,a.nsid14,a.nsales14,a.nops14,a.segsales14,a.segops14,
      a.nusd14,a.nsic14,a.nname14,a.herf14,
      b.nrow131,b.nsid131,b.nsales131,b.nops131,b.segsales131,b.segops131,
      b.nusd131,b.nsic131,b.nname131,b.herf131
    from evfile as e left join seg14 as a on e.eventid=a.eventid
    left join seg131 as b on e.eventid=b.eventid;
quit;
proc sort data=segwide; by eventid; run;
data evseg;
  merge evfile segwide segdelta;
  by eventid;
  if nrow14>0 and nrow131>0;
  idok=(nrow14=nsid14 and nrow131=nsid131);
  complete=(nrow14=nsales14 and nrow131=nsales131 and nrow14=nops14 and nrow131=nops131);
  usok=(nusd14=nrow14 and nusd131=nrow131 and firm_curcd='USD');
  strict=(nsic14=nrow14 and nsic131=nrow131);
  namedok=(nname14=nrow14 and nname131=nrow131);
  pass1=(not missing(segsales131) and segsales131 ne 0 and
         not missing(segops131) and segops131 ne 0 and
         abs(segsales14-segsales131)<=.01*abs(segsales131) and
         abs(segops14-segops131)<=.01*abs(segops131));
  if not missing(firm_sale) and not missing(segsales14) and segsales14 ne 0 then
    sale_dev14=(firm_sale-segsales14)/segsales14;
  if not missing(firm_sale) and not missing(segsales131) and segsales131 ne 0 then
    sale_dev131=(firm_sale-segsales131)/segsales131;
  if not missing(firm_ib) and not missing(segops14) and segops14 ne 0 then
    earn_dev14=(firm_ib-segops14)/segops14;
  if not missing(firm_ib) and not missing(segops131) and segops131 ne 0 then
    earn_dev131=(firm_ib-segops131)/segops131;
  rchange=(nsid14 ne nsid131 or abs(herf14-herf131)>1e-8);
  nchange=(nsid14 ne nsid131);
  denomok=(segsales14 ne 0 and segsales131 ne 0 and segops14 ne 0 and segops131 ne 0);
  strictpair=(complete and idok and usok and strict and pass1 and denomok);
  namedpair=(complete and idok and usok and namedok and pass1 and denomok);
  if missing(rchange) then rchange=0;
  label nchange='Different segment count';
run;
proc sort data=evseg; by eventid; run;

proc sql;
  select count(*) as n_events,
    sum(not missing(filing_OLD)) as old_filing,
    sum(not missing(filing_NEW)) as new_filing,
    sum(nrow14>0 and nrow131>0) as paired_busseg,
    sum(complete=1) as complete_sales_profit,
    sum(pass1=1) as pass_one_percent,
    sum(strictpair=1) as strict_sic_pairs,
    sum(namedpair=1) as named_exception_pairs,
    sum(namedpair=1 and nchange=1) as count_changes
  from evseg;
  select count(*) as paired_event_roster,
    sum(target_sale_lag20=1) as lag_fye_sales_ge20,
    sum(target_sale_adopt20=1) as adoption_fye_sales_ge20,
    sum(target_sale_both20=1) as both_fyes_sales_ge20,
    sum(target_sale_lag20=0) as lag_fye_below20_or_missing,
    sum(target_sale_adopt20=0) as adoption_fye_below20_or_missing,
    sum(namedpair=1 and target_sale_lag20=1) as named_lag_screen,
    sum(namedpair=1 and target_sale_adopt20=1) as named_adoption_screen,
    sum(namedpair=1 and target_sale_both20=1) as named_both_screen
  from evseg;
  select count(*) as vintage_groups,
    sum(nrow ne nsid) as groups_with_repeated_segment_id
  from segsum0;
quit;

/* Appendix B peer panel: annual stand-alone firms and diversified BUSSEG segments. */
proc sql;
  create table seghistn as
    select gvkey,datadate,count(distinct sid) as nseg
    from segbase where srcdate=datadate
    group by gvkey,datadate;
  create table peer_solo0 as
    select a.gvkey,a.fyear as year,a.sic4,a.sale as sales
    from annual as a inner join seghistn as n
      on a.gvkey=n.gvkey and a.datadate=n.datadate
    where n.nseg=1 and not missing(a.sic4) and a.sale>=20;
  create table peer_seg0 as
    select s.gvkey,s.sid,a.fyear as year,s.sics1 as sic4,s.sales
    from segbase as s inner join annual as a
      on s.gvkey=a.gvkey and s.datadate=a.datadate
    inner join seghistn as n
      on s.gvkey=n.gvkey and s.datadate=n.datadate
    where s.srcdate=s.datadate and n.nseg>1 and s.sales>=20
      and prxmatch('/^[0-9]{4}$/',strip(s.sics1))>0;
quit;
data peersolo;
  set peer_solo0;
  length unitid $40;
  unitid=cats('F',gvkey);
run;
data peerseg;
  set peer_seg0;
  length unitid $40;
  unitid=cats('S',gvkey,'_',put(sid,12.));
run;
data peerunit;
  length sic4 $4;
  set peersolo(rename=(sic4=sic_solo)) peerseg(rename=(sic4=sic_seg));
  if not missing(sic_solo) then sic4=strip(sic_solo);
  else if lengthn(strip(sic_seg))=4 then sic4=strip(sic_seg);
  if year>=1996 and year<=1999;
  sic3=substr(sic4,1,3);
  sic2=substr(sic4,1,2);
  sic1=substr(sic4,1,1);
  drop sic_solo sic_seg;
run;
proc sql;
  create table peerkey as
    select unitid,year,count(*) as nrow
    from peerunit group by unitid,year;
  create table peeruniq as
    select p.* from peerunit as p inner join peerkey as k
      on p.unitid=k.unitid and p.year=k.year
    where k.nrow=1;
  select count(*) as peer_unit_years,
    sum(nrow>1) as repeated_peer_unit_years
  from peerkey;
quit;
proc sql;
  create table peergr0 as
    select a.unitid,a.year as baseyear,a.sic4,a.sic3,a.sic2,a.sic1,
      a.sales as sales0,b.sales as sales1,(b.sales/a.sales)-1 as g
    from peeruniq as a inner join peeruniq as b
      on a.unitid=b.unitid and b.year=a.year+1
    where a.year>=1996 and a.year<=1998 and a.sales>=20 and b.sales>=20;
quit;
proc means data=peergr0 nway noprint;
  class baseyear sic4;
  var g;
  output out=med4(drop=_type_ _freq_) median=g4 n=n4;
run;
proc means data=peergr0 nway noprint;
  class baseyear sic3;
  var g;
  output out=med3(drop=_type_ _freq_) median=g3 n=n3;
run;
proc means data=peergr0 nway noprint;
  class baseyear sic2;
  var g;
  output out=med2(drop=_type_ _freq_) median=g2 n=n2;
run;
proc means data=peergr0 nway noprint;
  class baseyear sic1;
  var g;
  output out=med1(drop=_type_ _freq_) median=g1 n=n1;
run;
proc sql;
  create table targ0 as
    select s.*,
      substr(s.sics1,1,4) as sic4 length=4,
      substr(s.sics1,1,3) as sic3 length=3,
      substr(s.sics1,1,2) as sic2 length=2,
      substr(s.sics1,1,1) as sic1 length=1,
      e.adopyr-1 as baseyear
    from segrows_s as s inner join evseg as e on s.eventid=e.eventid
    where e.namedpair=1;
  create table targ1 as
    select t.*,a.g4,a.n4,b.g3,b.n3,c.g2,c.n2,d.g1,d.n1
    from targ0 as t
    left join med4 as a on t.baseyear=a.baseyear and t.sic4=a.sic4
    left join med3 as b on t.baseyear=b.baseyear and t.sic3=b.sic3
    left join med2 as c on t.baseyear=c.baseyear and t.sic2=c.sic2
    left join med1 as d on t.baseyear=d.baseyear and t.sic1=d.sic1;
quit;
data targ;
  set targ1;
  if nameok=1 and sicok=0 then do;
    growth=0; growth2=0; tier='CORP0'; npeer=0;
  end;
  else do;
    if n4>=5 then do; growth=g4; tier='SIC4'; npeer=n4; end;
    else if n3>=5 then do; growth=g3; tier='SIC3'; npeer=n3; end;
    else if n2>=5 then do; growth=g2; tier='SIC2'; npeer=n2; end;
    else if n1>=5 then do; growth=g1; tier='SIC1'; npeer=n1; end;
    else do; growth=.; tier=''; npeer=0; end;
    if n2>=5 then growth2=g2; else growth2=.;
  end;
  if not missing(sales) and not missing(growth) then exp_sales=sales*(1+growth);
  else exp_sales=.;
  if not missing(sales) and not missing(growth2) then exp_sales2=sales*(1+growth2);
  else exp_sales2=.;
  if not missing(ops) and not missing(growth) then do;
    if sales=0 and ops=0 then exp_ops=0;
    else if sales ne 0 and ops>0 then exp_ops=ops*(1+growth);
    else if sales ne 0 and ops<0 then exp_ops=ops+abs(ops)*growth;
    else if sales ne 0 and ops=0 then exp_ops=0;
    else exp_ops=.;
  end;
  if not missing(ops) and not missing(growth2) then do;
    if sales=0 and ops=0 then exp_ops2=0;
    else if sales ne 0 and ops>0 then exp_ops2=ops*(1+growth2);
    else if sales ne 0 and ops<0 then exp_ops2=ops+abs(ops)*growth2;
    else if sales ne 0 and ops=0 then exp_ops2=0;
    else exp_ops2=.;
  end;
  have_sales_growth=not missing(exp_sales);
  have_earn_growth=not missing(exp_ops);
  have_growth=(have_sales_growth and have_earn_growth);
  have_sales_growth2=not missing(exp_sales2);
  have_earn_growth2=not missing(exp_ops2);
  have_growth2=(have_sales_growth2 and have_earn_growth2);
run;
proc sql;
  create table fcseg0 as
    select eventid,vintage,count(*) as nseg,
      sum(have_growth) as ngrowth,
      sum(have_growth2) as ngrowth2,
      sum(have_sales_growth) as nsales_growth,
      sum(have_earn_growth) as nearn_growth,
      sum(have_sales_growth2) as nsales_growth2,
      sum(have_earn_growth2) as nearn_growth2,
      sum(exp_sales) as sales_fc,sum(exp_ops) as ops_fc,
      sum(exp_sales2) as sales_fc2,sum(exp_ops2) as ops_fc2,
      sum(case when tier='CORP0' then 1 else 0 end) as ncorp
    from targ group by eventid,vintage;
quit;
data fcseg;
  set fcseg0;
  primary_sales_ok=(nseg=nsales_growth);
  primary_earn_ok=(nseg=nearn_growth);
  tier2_sales_ok=(nseg=nsales_growth2);
  tier2_earn_ok=(nseg=nearn_growth2);
run;
proc sql;
  create table fc14 as
    select eventid,nseg as fc_nseg14,ngrowth as fc_ngrowth14,ngrowth2 as fc_ngrowth2_14,
      sales_fc as fc_sales_fc14,ops_fc as fc_ops_fc14,
      sales_fc2 as fc_sales_fc2_14,ops_fc2 as fc_ops_fc2_14,
      primary_sales_ok as fc_primary_sales_ok14,primary_earn_ok as fc_primary_earn_ok14,
      tier2_sales_ok as fc_tier2_sales_ok14,tier2_earn_ok as fc_tier2_earn_ok14
    from fcseg where vintage='14';
  create table fc131 as
    select eventid,nseg as fc_nseg131,ngrowth as fc_ngrowth131,ngrowth2 as fc_ngrowth2_131,
      sales_fc as fc_sales_fc131,ops_fc as fc_ops_fc131,
      sales_fc2 as fc_sales_fc2_131,ops_fc2 as fc_ops_fc2_131,
      primary_sales_ok as fc_primary_sales_ok131,primary_earn_ok as fc_primary_earn_ok131,
      tier2_sales_ok as fc_tier2_sales_ok131,tier2_earn_ok as fc_tier2_earn_ok131
    from fcseg where vintage='131';
  create table fcwide as
    select e.eventid,a.fc_nseg14,a.fc_ngrowth14,a.fc_ngrowth2_14,
      a.fc_sales_fc14,a.fc_ops_fc14,a.fc_sales_fc2_14,a.fc_ops_fc2_14,
      a.fc_primary_sales_ok14,a.fc_primary_earn_ok14,a.fc_tier2_sales_ok14,a.fc_tier2_earn_ok14,
      b.fc_nseg131,b.fc_ngrowth131,b.fc_ngrowth2_131,
      b.fc_sales_fc131,b.fc_ops_fc131,b.fc_sales_fc2_131,b.fc_ops_fc2_131,
      b.fc_primary_sales_ok131,b.fc_primary_earn_ok131,b.fc_tier2_sales_ok131,b.fc_tier2_earn_ok131
    from evseg as e left join fc14 as a on e.eventid=a.eventid
    left join fc131 as b on e.eventid=b.eventid;
quit;
proc sort data=fcwide; by eventid; run;
data forecast0;
  merge evseg fcwide;
  by eventid;
  if namedpair=1;
  mef14=.; mef131=.; mef14_2d=.; mef131_2d=.;
  mrf14=.; mrf131=.; mrf14_2d=.; mrf131_2d=.;
  if not missing(csho) and csho>0 then do;
    if fc_primary_earn_ok14=1 and not missing(firm_ib) and not missing(segops14) and segops14 ne 0 then do;
      if (fc_ops_fc14>0 and firm_ib-segops14>0) or
         (fc_ops_fc14<0 and firm_ib-segops14<0) then egross14=fc_ops_fc14*(1+earn_dev14);
      else egross14=fc_ops_fc14*(1-earn_dev14);
      mef14=(egross14/csho)*100;
    end;
    if fc_primary_earn_ok131=1 and not missing(firm_ib) and not missing(segops131) and segops131 ne 0 then do;
      if (fc_ops_fc131>0 and firm_ib-segops131>0) or
         (fc_ops_fc131<0 and firm_ib-segops131<0) then egross131=fc_ops_fc131*(1+earn_dev131);
      else egross131=fc_ops_fc131*(1-earn_dev131);
      mef131=(egross131/csho)*100;
    end;
    if fc_tier2_earn_ok14=1 and not missing(firm_ib) and not missing(segops14) and segops14 ne 0 then do;
      if (fc_ops_fc2_14>0 and firm_ib-segops14>0) or
         (fc_ops_fc2_14<0 and firm_ib-segops14<0) then egross14_2d=fc_ops_fc2_14*(1+earn_dev14);
      else egross14_2d=fc_ops_fc2_14*(1-earn_dev14);
      mef14_2d=(egross14_2d/csho)*100;
    end;
    if fc_tier2_earn_ok131=1 and not missing(firm_ib) and not missing(segops131) and segops131 ne 0 then do;
      if (fc_ops_fc2_131>0 and firm_ib-segops131>0) or
         (fc_ops_fc2_131<0 and firm_ib-segops131<0) then egross131_2d=fc_ops_fc2_131*(1+earn_dev131);
      else egross131_2d=fc_ops_fc2_131*(1-earn_dev131);
      mef131_2d=(egross131_2d/csho)*100;
    end;
    if fc_primary_sales_ok14=1 and not missing(sale_dev14) and sale_dev14<=.05 then mrf14=(fc_sales_fc14*(1+sale_dev14)/csho)*100;
    if fc_primary_sales_ok131=1 and not missing(sale_dev131) and sale_dev131<=.05 then mrf131=(fc_sales_fc131*(1+sale_dev131)/csho)*100;
    if fc_tier2_sales_ok14=1 and not missing(sale_dev14) and sale_dev14<=.05 then mrf14_2d=(fc_sales_fc2_14*(1+sale_dev14)/csho)*100;
    if fc_tier2_sales_ok131=1 and not missing(sale_dev131) and sale_dev131<=.05 then mrf131_2d=(fc_sales_fc2_131*(1+sale_dev131)/csho)*100;
    if fc_primary_sales_ok14=1 and not missing(sale_dev14) and abs(sale_dev14)<=.05 then mrf14_sym=(fc_sales_fc14*(1+sale_dev14)/csho)*100;
    if fc_primary_sales_ok131=1 and not missing(sale_dev131) and abs(sale_dev131)<=.05 then mrf131_sym=(fc_sales_fc131*(1+sale_dev131)/csho)*100;
  end;
  if not missing(firm_ni) and csho>0 and not missing(segops14) and segops14 ne 0 and not missing(fc_ops_fc14) then do;
    ni_dev14=(firm_ni-segops14)/segops14;
    if (fc_ops_fc14>0 and firm_ni-segops14>0) or
       (fc_ops_fc14<0 and firm_ni-segops14<0) then mef14_ni=(fc_ops_fc14*(1+ni_dev14)/csho)*100;
    else mef14_ni=(fc_ops_fc14*(1-ni_dev14)/csho)*100;
  end;
  if not missing(firm_ni) and csho>0 and not missing(segops131) and segops131 ne 0 and not missing(fc_ops_fc131) then do;
    ni_dev131=(firm_ni-segops131)/segops131;
    if (fc_ops_fc131>0 and firm_ni-segops131>0) or
       (fc_ops_fc131<0 and firm_ni-segops131<0) then mef131_ni=(fc_ops_fc131*(1+ni_dev131)/csho)*100;
    else mef131_ni=(fc_ops_fc131*(1-ni_dev131)/csho)*100;
  end;
  if not missing(firm_ib) and csho>0 and not missing(segops14) and segops14 ne 0 and not missing(fc_ops_fc14) then do;
    earn_dev_abs14=(firm_ib-segops14)/abs(segops14);
    if (fc_ops_fc14>0 and firm_ib-segops14>0) or
       (fc_ops_fc14<0 and firm_ib-segops14<0) then mef14_abs=(fc_ops_fc14*(1+earn_dev_abs14)/csho)*100;
    else mef14_abs=(fc_ops_fc14*(1-earn_dev_abs14)/csho)*100;
  end;
  if not missing(firm_ib) and csho>0 and not missing(segops131) and segops131 ne 0 and not missing(fc_ops_fc131) then do;
    earn_dev_abs131=(firm_ib-segops131)/abs(segops131);
    if (fc_ops_fc131>0 and firm_ib-segops131>0) or
       (fc_ops_fc131<0 and firm_ib-segops131<0) then mef131_abs=(fc_ops_fc131*(1+earn_dev_abs131)/csho)*100;
    else mef131_abs=(fc_ops_fc131*(1-earn_dev_abs131)/csho)*100;
  end;
  label mef14='Mechanical earnings forecast under SFAS 14 cents per share'
    mef131='Mechanical earnings forecast under SFAS 131 cents per share'
    mrf14='Mechanical revenue forecast under SFAS 14 cents per share'
    mrf131='Mechanical revenue forecast under SFAS 131 cents per share'
    logmkt='Log lag-year market equity'
    rchange='Nonzero reporting change'
    strictpair='Strict SIC segment pair'
    namedpair='Named corporate or other exception pair';
run;

proc sql;
  create table link0 as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,e.filing_OLD,e.filing_NEW,
      l.lpermno as permno
    from forecast0 as e inner join cc.ccmxpf_linktable as l
      on e.gvkey=l.gvkey
    where l.linktype in ('LC','LU') and l.linkprim in ('P','C')
      and (missing(l.linkdt) or l.linkdt<=e.lagdt)
      and (missing(l.linkenddt) or l.linkenddt>=e.lagdt);
  create table linkstat as
    select eventid,count(distinct permno) as npermno,min(permno) as permno
    from link0 group by eventid;
  create table evlink as
    select e.*,l.permno
    from forecast0 as e inner join linkstat as l on e.eventid=l.eventid
    where l.npermno=1;
  create table iblink as
    select e.*,h.ticker,h.ncusip,h.sdate,h.edate
    from evlink as e inner join il.ibcrsphist as h on e.permno=h.permno
    where h.score=1 and not missing(h.ticker);
quit;

proc sql;
  create table crspm as
    select permno,date,intnx('month',date,0,'b') as monthkey format=date9.,
      ret,cfacshr,cusip
    from cr.msf
    where date>='01JAN1996'd and date<='31DEC2000'd;
  create table retstat as
    select e.eventid,e.permno,count(m.ret) as nret,std(m.ret) as volatility
    from evlink as e left join crspm as m on e.permno=m.permno
      and year(m.date)>=e.adopyr-2 and year(m.date)<=e.adopyr
    group by e.eventid,e.permno;
quit;
proc sort data=forecast0; by eventid; run;
proc sort data=retstat; by eventid; run;
data withret;
  merge forecast0 retstat;
  by eventid;
  if nret>=24;
run;

proc sql;
  create table ibstat as
    select e.eventid,count(distinct s.ticker) as nsummary,
      max(case when s.curcode='USD' then 1 else 0 end) as summary_usd
    from withret as e left join iblink as h on e.eventid=h.eventid
    left join ib.statsum_epsus as s
      on s.ticker=h.ticker and s.fpedats=e.addt and s.fpi='1' and s.usfirm=1
      and s.measure='EPS' and s.statpers>e.filing_OLD and s.statpers<=e.filing_OLD+180
      and (missing(h.sdate) or s.statpers>=h.sdate)
      and (missing(h.edate) or s.statpers<=h.edate)
    group by e.eventid;
quit;

/* Forecast detail rows: each row must match the dated IBES ticker and CRSP issue. */
data epsadj0;
  set ib.det_epsus(keep=ticker fpedats estimator analys anndats anntims actdats acttims
    value fpi measure curr usfirm report_curr curr_act);
  where fpi='1' and usfirm=1 and measure='EPS' and not missing(value)
    and fpedats>='01JAN1998'd and fpedats<='31DEC1999'd;
  rowid=_n_;
run;
data epsraw0;
  set ib.detu_epsus(keep=ticker fpedats estimator analys anndats anntims actdats acttims
    value fpi measure curr usfirm report_curr);
  where fpi='1' and usfirm=1 and measure='EPS' and not missing(value)
    and fpedats>='01JAN1998'd and fpedats<='31DEC1999'd;
  rowid=_n_;
run;
proc sql;
  create table epsadj1 as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,e.filing_OLD,e.permno,x.rowid,
      h.ticker,h.ncusip,x.fpedats,x.estimator,x.analys,x.anndats,x.anntims,
      x.actdats,x.acttims,x.value as adjusted,x.curr,x.report_curr,x.curr_act
    from epsadj0 as x inner join iblink as h
      on x.ticker=h.ticker and x.fpedats=h.addt
    inner join withret as e on h.eventid=e.eventid
    where x.anndats>e.filing_OLD and x.anndats<=e.filing_OLD+180
      and (missing(h.sdate) or x.anndats>=h.sdate)
      and (missing(h.edate) or x.anndats<=h.edate)
      and x.report_curr='USD' and (missing(x.curr) or x.curr='USD');
  create table epsraw1 as
    select e.eventid,e.gvkey,e.adopyr,e.lagdt,e.addt,e.filing_OLD,e.permno,x.rowid,
      h.ticker,h.ncusip,x.fpedats,x.estimator,x.analys,x.anndats,x.anntims,
      x.actdats,x.acttims,x.value as unadjusted,x.curr,x.report_curr
    from epsraw0 as x inner join iblink as h
      on x.ticker=h.ticker and x.fpedats=h.addt
    inner join withret as e on h.eventid=e.eventid
    where x.anndats>e.filing_OLD and x.anndats<=e.filing_OLD+180
      and (missing(h.sdate) or x.anndats>=h.sdate)
      and (missing(h.edate) or x.anndats<=h.edate)
      and x.report_curr='USD' and (missing(x.curr) or x.curr='USD');
quit;
proc sql;
  create table epsfactor0 as
    select x.*,l.cfacshr as lagfac,a.cfacshr as annfac,t.cfacshr as actfac,
      (lengthn(strip(x.ncusip))>=6 and lengthn(strip(a.cusip))>=6 and
       substrn(strip(x.ncusip),1,6)=substrn(strip(a.cusip),1,6)) as cusipok
    from epsadj1 as x
    inner join crspm as l on x.permno=l.permno and l.monthkey=intnx('month',x.lagdt,0,'b')
    inner join crspm as a on x.permno=a.permno and a.monthkey=intnx('month',x.anndats,0,'b')
    left join crspm as t on x.permno=t.permno and t.monthkey=intnx('month',x.actdats,0,'b');
  create table epsfacstat as
    select eventid,rowid,sum(cusipok) as nmatch
    from epsfactor0 group by eventid,rowid;
  create table epsfactor as
    select x.* from epsfactor0 as x inner join epsfacstat as s
      on x.eventid=s.eventid and x.rowid=s.rowid
    where x.cusipok=1 and s.nmatch=1 and x.lagfac>0;
  create table epsadjusted as
    select x.*,x.adjusted*x.lagfac as adj_lag
    from epsfactor as x
    ;
  create table epspair0 as
    select x.*,
      r.unadjusted*x.lagfac/x.annfac as raw_lag,
      case when x.actfac>0 then r.unadjusted*x.lagfac/x.actfac else . end as raw_actlag,
      r.unadjusted,r.curr as raw_curr,r.report_curr as raw_report_curr
    from epsadjusted as x inner join epsraw1 as r
      on x.eventid=r.eventid and x.ticker=r.ticker and x.fpedats=r.fpedats
      and x.estimator=r.estimator and x.analys=r.analys
      and x.anndats=r.anndats and x.anntims=r.anntims
      and x.actdats=r.actdats and x.acttims=r.acttims
    where x.annfac>0;
  create table epspairstat as
    select eventid,rowid,count(*) as nraw
    from epspair0 group by eventid,rowid;
  create table epsrows as
    select p.* from epspair0 as p inner join epspairstat as s
      on p.eventid=s.eventid and p.rowid=s.rowid
    where s.nraw=1;
quit;
proc sort data=epsadjusted;
  by eventid analys descending anndats descending anntims descending actdats descending acttims;
run;
data epsadjlatest;
  set epsadjusted;
  by eventid analys descending anndats descending anntims descending actdats descending acttims;
  if first.analys;
  keep eventid adj_lag;
  rename adj_lag=adj_latest;
run;
proc sort data=epsrows;
  by eventid analys descending anndats descending anntims descending actdats descending acttims;
run;
data epsrawlatest;
  set epsrows;
  by eventid analys descending anndats descending anntims descending actdats descending acttims;
  if first.analys;
  keep eventid adj_lag raw_lag raw_actlag;
  rename adj_lag=adj_pair_latest raw_lag=raw_latest raw_actlag=act_latest;
run;
proc sql;
  create table epsavg as
    select eventid,count(*) as neps,count(distinct analys) as neps_analyst,
      mean(adj_lag)*100 as aef,
      sum(case when abs(lagfac-1)>.01 then 1 else 0 end) as n_nonunit_lag
    from epsadjusted group by eventid;
  create table epspairavg as
    select eventid,count(*) as neps_pair,count(distinct analys) as neps_analyst_pair,
      mean(adj_lag)*100 as aef_pair,mean(raw_lag)*100 as aef_raw,
      mean(raw_actlag)*100 as aef_act,
      sum(case when abs(adj_lag-raw_lag)>.001*max(.1,abs(raw_lag)) then 1 else 0 end) as n_adjrawdiff,
      sum(case when abs(annfac-1)>.01 then 1 else 0 end) as n_nonunit_ann,
      sum(case when abs(actfac-annfac)>.01 then 1 else 0 end) as n_ann_act_factor_diff,
      sum(cusipok=1) as n_cusipok
    from epsrows group by eventid;
quit;
proc sort data=epsavg; by eventid; run;
proc sort data=epspairavg; by eventid; run;
proc sort data=epsadjlatest; by eventid; run;
proc sort data=epsrawlatest; by eventid; run;
proc sql;
  create table epslatestavg as
    select eventid,mean(adj_latest)*100 as aef_latest
    from epsadjlatest group by eventid;
  create table epsrawlatestavg as
    select eventid,mean(raw_latest)*100 as aef_raw_latest,
      mean(act_latest)*100 as aef_act_latest
    from epsrawlatest group by eventid;
quit;
proc sort data=epslatestavg; by eventid; run;
proc sort data=epsrawlatestavg; by eventid; run;
data epsout;
  merge epsavg epspairavg epslatestavg epsrawlatestavg;
  by eventid;
run;

data sal0;
  set ib.det_xepsus(keep=ticker fpedats estimator analys anndats anntims actdats acttims
    value fpi measure curr usfirm report_curr curr_act);
  where fpi='1' and usfirm=1 and measure='SAL' and not missing(value)
    and fpedats>='01JAN1998'd and fpedats<='31DEC1999'd;
  rowid=_n_;
run;
proc sql;
  create table salrows0 as
    select e.eventid,e.gvkey,e.adopyr,e.csho,x.rowid,x.ticker,x.fpedats,x.estimator,x.analys,
      x.anndats,x.anntims,x.actdats,x.acttims,x.value,x.curr,x.report_curr,x.curr_act,
      h.ncusip,(x.value/e.csho)*100 as arf_cents
    from sal0 as x inner join iblink as h
      on x.ticker=h.ticker and x.fpedats=h.addt
    inner join withret as e on h.eventid=e.eventid
    inner join crspm as m on e.permno=m.permno
      and m.monthkey=intnx('month',x.anndats,0,'b')
      and lengthn(strip(h.ncusip))>=6 and lengthn(strip(m.cusip))>=6
      and substrn(strip(h.ncusip),1,6)=substrn(strip(m.cusip),1,6)
    where x.anndats>e.filing_OLD and x.anndats<=e.filing_OLD+180
      and (missing(h.sdate) or x.anndats>=h.sdate)
      and (missing(h.edate) or x.anndats<=h.edate)
      and x.report_curr='USD' and (missing(x.curr) or x.curr='USD') and e.csho>0;
  create table salstat as
    select eventid,rowid,count(*) as nlink
    from salrows0 group by eventid,rowid;
  create table salrows as
    select a.* from salrows0 as a inner join salstat as s
      on a.eventid=s.eventid and a.rowid=s.rowid
    where s.nlink=1;
  create table salavg as
    select eventid,count(*) as nsal,count(distinct analys) as nsal_analyst,
      mean(arf_cents) as arf
    from salrows group by eventid;
quit;
proc sort data=salrows;
  by eventid analys descending anndats descending anntims descending actdats descending acttims;
run;
data sallatest;
  set salrows;
  by eventid analys descending anndats descending anntims descending actdats descending acttims;
  if first.analys;
  keep eventid arf_cents;
  rename arf_cents=arf_latest;
run;
proc sql;
  create table salavg2 as
    select eventid,mean(arf_latest) as arf_latest
    from sallatest group by eventid;
quit;
proc sort data=salavg; by eventid; run;
proc sort data=salavg2; by eventid; run;
data salout;
  merge salavg salavg2;
  by eventid;
run;

/* Actual availability and currency are diagnostic only; they never gate forecasts. */
proc sql;
  create table acteps0 as
    select distinct e.eventid,e.addt,a.ticker,a.pends,a.pdicity,a.curr_act
    from withret as e inner join iblink as h on e.eventid=h.eventid
    inner join ib.act_epsus as a on a.ticker=h.ticker and a.pends=e.addt
    where a.measure='EPS' and a.pdicity='ANN'
      and (missing(h.sdate) or a.anndats>=h.sdate)
      and (missing(h.edate) or a.anndats<=h.edate);
  create table actsal0 as
    select distinct e.eventid,e.addt,a.ticker,a.pends,a.pdicity,a.curr_act
    from withret as e inner join iblink as h on e.eventid=h.eventid
    inner join ib.act_xepsus as a on a.ticker=h.ticker and a.pends=e.addt
    where a.measure='SAL' and a.pdicity='ANN'
      and (missing(h.sdate) or a.anndats>=h.sdate)
      and (missing(h.edate) or a.anndats<=h.edate);
  create table actdiag as
    select eventid,count(distinct ticker) as nepsactual,
      sum(case when curr_act='USD' then 1 else 0 end) as nepsactual_usd
    from acteps0 group by eventid;
  create table actdiag_sal as
    select eventid,count(distinct ticker) as nsalactual,
      sum(case when curr_act='USD' then 1 else 0 end) as nsalactual_usd
    from actsal0 group by eventid;
quit;
proc sort data=withret; by eventid; run;
proc sort data=epsout; by eventid; run;
proc sort data=salout; by eventid; run;
proc sort data=ibstat; by eventid; run;
proc sort data=actdiag; by eventid; run;
proc sort data=actdiag_sal; by eventid; run;
data main;
  merge withret epsout salout ibstat actdiag actdiag_sal;
  by eventid;
  if not missing(mef14) and not missing(mef131) then do;
    raw_dif_eps=(abs(mef131-mef14)>1e-8*max(1,abs(mef14),abs(mef131)));
    dif_eps=raw_dif_eps;
    dif_eps_joint=(raw_dif_eps=1 and rchange=1);
    epspair=(not missing(aef) and not missing(logmkt) and not missing(volatility));
    epsdif=(epspair and dif_eps=1);
    epsdif_joint=(epspair and dif_eps_joint=1);
    epspool=(epspair and (raw_dif_eps=1 or (raw_dif_eps=0 and rchange=0)));
    epspool_joint=(epspair and (dif_eps_joint=1 or (raw_dif_eps=0 and rchange=0)));
  end;
  if not missing(mrf14) and not missing(mrf131) then do;
    raw_dif_sal=(abs(mrf131-mrf14)>1e-8*max(1,abs(mrf14),abs(mrf131)));
    dif_sal=raw_dif_sal;
    dif_sal_joint=(raw_dif_sal=1 and rchange=1);
    salpair=(not missing(arf) and not missing(logmkt) and not missing(volatility));
    saldif=(salpair and dif_sal=1);
    saldif_joint=(salpair and dif_sal_joint=1);
    salpool=(salpair and (raw_dif_sal=1 or (raw_dif_sal=0 and rchange=0)));
    salpool_joint=(salpair and (dif_sal_joint=1 or (raw_dif_sal=0 and rchange=0)));
  end;
  epsstrict=(epspair and strictpair=1);
  salstrict=(salpair and strictpair=1);
  mef14_dif=mef14*dif_eps;
  mrf14_dif=mrf14*dif_sal;
  mef14_dif_joint=mef14*dif_eps_joint;
  mrf14_dif_joint=mrf14*dif_sal_joint;
  label aef='Analyst earnings forecast cents per share'
    arf='Analyst sales forecast cents per lag-year share'
    mef14='Mechanical earnings forecast under SFAS 14 cents per share'
    mef131='Mechanical earnings forecast under SFAS 131 cents per share'
    mrf14='Mechanical revenue forecast under SFAS 14 cents per share'
    mrf131='Mechanical revenue forecast under SFAS 131 cents per share'
    logmkt='Log lag-year market equity'
    volatility='36-month return standard deviation'
    dif_eps='Different mechanical earnings forecast'
    dif_sal='Different mechanical revenue forecast'
    dif_eps_joint='Different mechanical earnings forecast and reporting change'
    dif_sal_joint='Different mechanical revenue forecast and reporting change'
    mef14_dif='SFAS 14 earnings forecast times different forecast indicator'
    mrf14_dif='SFAS 14 revenue forecast times different forecast indicator';
run;

proc sql;
  select count(*) as n_events,
    sum(strictpair=1) as strict_pairs,
    sum(namedpair=1) as named_pairs,
    sum(not missing(logmkt)) as positive_lag_market_equity,
    sum(not missing(volatility)) as volatility_24plus,
    sum(epspair=1) as eps_full_support,
    sum(salpair=1) as sal_full_support,
    sum(epspair=1 and raw_dif_eps=1) as eps_raw_different_mechanical,
    sum(salpair=1 and raw_dif_sal=1) as sal_raw_different_mechanical,
    sum(epspair=1 and raw_dif_eps=1 and rchange=0) as eps_dif_no_report_change,
    sum(salpair=1 and raw_dif_sal=1 and rchange=0) as sal_dif_no_report_change,
    sum(epspair=1 and raw_dif_eps=1 and rchange=0 and n_sic_changed>0) as eps_discordant_sic_changes,
    sum(salpair=1 and raw_dif_sal=1 and rchange=0 and n_sic_changed>0) as sal_discordant_sic_changes,
    sum(epspair=1 and raw_dif_eps=1 and rchange=0 and n_sales_changed>0) as eps_discordant_sales_changes,
    sum(salpair=1 and raw_dif_sal=1 and rchange=0 and n_sales_changed>0) as sal_discordant_sales_changes,
    sum(epspair=1 and raw_dif_eps=1 and rchange=0 and n_ops_changed>0) as eps_discordant_ops_changes,
    sum(salpair=1 and raw_dif_sal=1 and rchange=0 and n_ops_changed>0) as sal_discordant_ops_changes,
    sum(epsdif=1) as eps_different_mechanical,
    sum(saldif=1) as sal_different_mechanical,
    sum(epspair=1 and raw_dif_eps=0 and rchange=0) as eps_zero_report_equal_mechanical,
    sum(salpair=1 and raw_dif_sal=0 and rchange=0) as sal_zero_report_equal_mechanical,
    sum(epsdif_joint=1) as eps_joint_changes,
    sum(saldif_joint=1) as sal_joint_changes,
    sum(epspool=1) as eps_pooled_support,
    sum(salpool=1) as sal_pooled_support,
    sum(epspool_joint=1) as eps_joint_pooled_support,
    sum(salpool_joint=1) as sal_joint_pooled_support,
    sum(n_adjrawdiff) as eps_adjustment_discrepancies,
    sum(epspair=1 and nepsactual>0) as eps_actual_available,
    sum(salpair=1 and nsalactual>0) as sal_actual_available
  from main;
  select adopyr,count(*) as n,sum(strictpair) as strict_pairs,
    sum(namedpair) as named_pairs,sum(epspair) as eps_n,sum(salpair) as sal_n,
    sum(epsdif) as eps_dif,sum(saldif) as sal_dif
  from main group by adopyr;
  select count(*) as n_event_rows,
    sum(target_sale_lag20=1) as lag_fye_sales_ge20,
    sum(target_sale_adopt20=1) as adoption_fye_sales_ge20,
    sum(target_sale_both20=1) as both_fyes_sales_ge20,
    sum(epspair=1 and target_sale_lag20=1) as eps_lag_screen,
    sum(epspair=1 and target_sale_adopt20=1) as eps_adoption_screen,
    sum(epspair=1 and target_sale_both20=1) as eps_both_screen,
    sum(epspool=1 and target_sale_lag20=1) as eps_lag_pooled,
    sum(epspool=1 and target_sale_adopt20=1) as eps_adoption_pooled,
    sum(epspool=1 and target_sale_both20=1) as eps_both_pooled,
    sum(salpair=1 and target_sale_lag20=1) as sales_lag_screen,
    sum(salpair=1 and target_sale_adopt20=1) as sales_adoption_screen,
    sum(salpair=1 and target_sale_both20=1) as sales_both_screen,
    sum(salpool=1 and target_sale_lag20=1) as sales_lag_pooled,
    sum(salpool=1 and target_sale_adopt20=1) as sales_adoption_pooled,
    sum(salpool=1 and target_sale_both20=1) as sales_both_pooled,
    sum(epsdif=1 and target_sale_lag20=1) as eps_lag_dif,
    sum(epsdif=1 and target_sale_adopt20=1) as eps_adoption_dif,
    sum(epsdif=1 and target_sale_both20=1) as eps_both_dif,
    sum(saldif=1 and target_sale_lag20=1) as sales_lag_dif,
    sum(saldif=1 and target_sale_adopt20=1) as sales_adoption_dif,
    sum(saldif=1 and target_sale_both20=1) as sales_both_dif,
    sum(epspair=1 and target_sale_lag20=1 and nepsactual>0) as eps_lag_actual_available,
    sum(salpair=1 and target_sale_lag20=1 and nsalactual>0) as sales_lag_actual_available
  from main;
  select count(*) as n_exact_eps_pairs,
    sum(abs(adj_lag-raw_lag)>.001*max(.1,abs(raw_lag))) as n_pairdiff_01pct,
    sum(abs(lagfac-1)>.01) as n_nonunit_lag,
    sum(abs(annfac-1)>.01) as n_nonunit_announcement,
    sum(abs(actfac-annfac)>.01) as n_ann_act_diff,
    sum(missing(curr)) as n_blank_estimate_currency,
    sum(not missing(curr_act)) as n_attached_actual_currency
  from epsrows;
  select sum(epspool=1 and target_sale_lag20=1) as paired_pooled_events,
      sum(case when epspool=1 and target_sale_lag20=1 then neps_pair else 0 end) as paired_detail_rows,
      sum(case when epspool=1 and target_sale_lag20=1 and not missing(aef_pair) and not missing(aef_raw)
        and abs(aef_pair-aef_raw)>1 then 1 else 0 end) as event_means_over_1cent,
      sum(case when epspool=1 and target_sale_lag20=1 and dif_eps=1 and not missing(aef_pair) and not missing(aef_raw)
        and abs(aef_pair-aef_raw)>1 then 1 else 0 end) as different_mf_means_over_1cent,
      max(case when epspool=1 and target_sale_lag20=1 then aef else . end) as max_primary_adjusted_mean,
      max(case when epspool=1 and target_sale_lag20=1 then aef_pair else . end) as max_paired_adjusted_mean,
      max(case when epspool=1 and target_sale_lag20=1 then aef_raw else . end) as max_unadjusted_announcement_mean,
      max(case when epspool=1 and target_sale_lag20=1 then aef_act else . end) as max_unadjusted_activation_mean
    from main;
  select year(e.addt) as adoption_calendar_year,e.addt,p.fpedats,p.anndats,p.actdats,
      p.adjusted*100 as adjusted_feed_cents,p.unadjusted*100 as unadjusted_feed_cents,
      p.adj_lag*100 as adjusted_lag_cents,p.raw_lag*100 as raw_announcement_lag_cents,
      p.raw_actlag*100 as raw_activation_lag_cents,p.lagfac,p.annfac,p.actfac,
      p.curr,p.report_curr,p.raw_curr,p.raw_report_curr,p.curr_act
    from epsrows as p inner join events as e on p.eventid=e.eventid
    where p.adj_lag*100>=9000;
  select sum(nmatch>1) as eps_multisec
  from epsfacstat;
  select sum(nraw>1) as eps_multiraw
  from epspairstat;
  select sum(nlink>1) as sal_multisec
  from salstat;
  select sum(epsdif=1 and target_sale_lag20=1) as eps_dif_support,
    sum(epspool=1 and target_sale_lag20=1) as eps_pooled_support,
    sum(saldif=1 and target_sale_lag20=1) as sal_dif_support,
    sum(salpool=1 and target_sale_lag20=1) as sal_pooled_support
  from main;
quit;

data out.main;
  set main;
  keep eventid gvkey adopyr adopt_fyear lagyr adopt_fyr lag_fyr lagdt addt firm_sale adopt_sale
    target_sale_lag20 target_sale_adopt20 target_sale_both20 filing_OLD filing_NEW
    strictpair namedpair rchange nchange raw_dif_eps raw_dif_sal dif_eps dif_sal
    dif_eps_joint dif_sal_joint epspair epsdif epspool epsdif_joint epspool_joint
    salpair saldif salpool saldif_joint salpool_joint
    epsstrict salstrict aef aef_pair aef_raw aef_act aef_latest aef_raw_latest aef_act_latest
    neps neps_analyst neps_pair neps_analyst_pair
    arf arf_latest nsal nsal_analyst mef14 mef131 mef14_2d mef131_2d mef14_ni mef131_ni mef14_abs mef131_abs
    mrf14 mrf131 mrf14_2d mrf131_2d mrf14_sym mrf131_sym mef14_dif mrf14_dif
    mef14_dif_joint mrf14_dif_joint
    logmkt volatility nret herf14 herf131 n_sic_changed n_sales_changed n_ops_changed
    n_oldonly_sid n_newonly_sid n_common_sid sale_dev14 sale_dev131 earn_dev14 earn_dev131
    n_adjrawdiff n_nonunit_lag n_nonunit_ann n_ann_act_factor_diff n_cusipok
    nepsactual nepsactual_usd nsalactual nsalactual_usd nsummary summary_usd;
  format lagdt addt filing_OLD filing_NEW date9.;
run;
