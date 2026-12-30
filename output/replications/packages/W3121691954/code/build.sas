options errorabend;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname apps "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname frb "%sysget(ACCTREPL_SAS_ROOT)/frb" access=readonly;
libname sdc "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ni" access=readonly;
libname out "data";

/* Annual accounting records: choose the latest unique report date per firm-year. */
data comp_src;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd
    sale xrd xad xopr intan dp at prcc_f csho ceq dvc ni sich);
  where fyear >= 1977 and fyear <= 2001
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
run;

proc sql;
  create table comp_max as
  select gvkey,fyear,max(datadate) as datadate
  from comp_src group by gvkey,fyear;
  create table comp_latest as
  select a.* from comp_src as a inner join comp_max as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate;
  create table comp_ties as
  select gvkey,fyear,count(*) as n
  from comp_latest group by gvkey,fyear;
  create table comp_base as
  select a.* from comp_latest as a inner join comp_ties as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear
  where b.n=1;
  select count(*) as annual_rows, count(distinct gvkey) as annual_firms
  from comp_base;
  select fyear,curcd,count(*) as firm_years
  from comp_base group by fyear,curcd order by fyear,curcd;
  select fyear,count(*) as latest_date_ties
  from comp_ties where n>1 group by fyear order by fyear;
quit;

/* Date-valid SICH fallback. Keep only a unique SIC across eligible dated links. */
proc sql;
  create table sic_cand as
  select distinct a.gvkey,a.fyear,n.siccd
  from comp_base as a inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.linktype in ('LC','LU')
      and l.linkprim in ('P','C') and l.usedflag=1
      and (missing(l.linkdt) or l.linkdt<=a.datadate)
      and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  inner join crsp.dsenames as n
    on l.lpermno=n.permno
      and (missing(n.namedt) or n.namedt<=a.datadate)
      and (missing(n.nameendt) or n.nameendt>=a.datadate)
  where n.siccd>=100 and n.siccd<=9899;
  create table sic_agg as
  select gvkey,fyear,count(distinct siccd) as nsic,min(siccd) as sic_crsp
  from sic_cand group by gvkey,fyear;
  create table comp_class as
  select a.*, b.nsic,b.sic_crsp,
    case when a.sich>=100 and a.sich<=9899 then a.sich
         when (missing(a.sich) or a.sich<=0) and b.nsic=1 then b.sic_crsp
         else . end as sic_used,
    case when a.sich>=100 and a.sich<=9899 then a.sich else . end as sic_sich
  from comp_base as a left join sic_agg as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;

data ind_base;
  set comp_class;
  if curcd='USD' and sale>1 and sic_used>=100 and sic_used<=9899
    and not (sic_used>=4900 and sic_used<=4999)
    and not (sic_used>=6000 and sic_used<=6999);
run;
data ind_sich;
  set comp_class;
  if curcd='USD' and sale>1 and sic_sich>=100 and sic_sich<=9899
    and not (sic_sich>=4900 and sic_sich<=4999)
    and not (sic_sich>=6000 and sic_sich<=6999);
run;

data ind_y;
  set ind_base(keep=gvkey fyear sic_used);
  length histkey $12;
  sic=sic_used;
  histkey=cats(strip(gvkey),put(fyear,4.));
  keep gvkey fyear sic histkey;
run;
data ind_ys;
  set ind_sich(keep=gvkey fyear sic_sich);
  length histkey $12;
  sic=sic_sich;
  histkey=cats(strip(gvkey),put(fyear,4.));
  keep gvkey fyear sic histkey;
run;
proc sql;
  create table q_all as
  select a.fyear,a.sic,count(distinct b.histkey) as histn
  from ind_y as a left join ind_y as b
    on a.sic=b.sic and b.fyear>=a.fyear-5 and b.fyear<=a.fyear-1
  where a.fyear>=1983 and a.fyear<=1999
  group by a.fyear,a.sic;
  create table q_sich as
  select a.fyear,a.sic,count(distinct b.histkey) as histn_sich
  from ind_ys as a left join ind_ys as b
    on a.sic=b.sic and b.fyear>=a.fyear-5 and b.fyear<=a.fyear-1
  where a.fyear>=1983 and a.fyear<=1999
  group by a.fyear,a.sic;
  select fyear,sum(histn>=50) as qualifying_firm_years
  from (select a.gvkey,a.fyear,a.sic_used,q.histn
        from ind_base as a left join q_all as q
          on a.fyear=q.fyear and a.sic_used=q.sic
        where a.fyear>=1983 and a.fyear<=1999)
  group by fyear order by fyear;
  select fyear,sum(histn_sich>=50) as strict_sich_firm_years
  from (select a.gvkey,a.fyear,a.sic_sich,q.histn_sich
        from ind_sich as a left join q_sich as q
          on a.fyear=q.fyear and a.sic_sich=q.sic
        where a.fyear>=1983 and a.fyear<=1999)
  group by fyear order by fyear;
quit;

/* Annual ratios are formed before I/B/E/S, market, and valuation screens. */
proc sql;
  create table indrat as
  select fyear,sic_used,
    sum(case when xopr>0 then coalesce(xrd,0) else . end)
      /sum(case when xopr>0 then xopr else . end) as rdi,
    sum(case when xopr>0 then coalesce(xad,0) else . end)
      /sum(case when xopr>0 then xopr else . end) as advi,
    sum(case when not missing(xrd) and xopr>0 then xrd else . end)
      /sum(case when not missing(xrd) and xopr>0 then xopr else . end) as rdi_cd,
    sum(case when not missing(xad) and xopr>0 then xad else . end)
      /sum(case when not missing(xad) and xopr>0 then xopr else . end) as advi_cd
  from ind_base group by fyear,sic_used;
  select count(*) as industry_years,
    sum(rdi=0) as zero_rdi_primary,sum(advi=0) as zero_advi_primary,
    sum(rdi_cd=0) as zero_rdi_disclosed,sum(advi_cd=0) as zero_advi_disclosed,
    mean(100*rdi) as mean_rdi_primary,mean(100*advi) as mean_advi_primary,
    mean(100*rdi_cd) as mean_rdi_disclosed,mean(100*advi_cd) as mean_advi_disclosed
  from indrat;
quit;
data ind_meas;
  set ind_base;
  if at>0 and not missing(intan) then intanrat=intan/at;
  if xopr>0 and not missing(dp) then deprrat=dp/xopr;
run;
proc sort data=ind_meas; by fyear sic_used; run;
proc means data=ind_meas noprint;
  by fyear sic_used;
  var intanrat deprrat;
  output out=indmed(drop=_type_ _freq_) median=medint meddepr;
run;
proc sql;
  create table cqual as
  select a.*,q.histn,qs.histn_sich,
    (q.histn>=50) as industry_ok,
    (qs.histn_sich>=50 and not missing(a.sic_sich)) as industry_sich
  from ind_base as a
  left join q_all as q on a.fyear=q.fyear and a.sic_used=q.sic
  left join q_sich as qs on a.fyear=qs.fyear and a.sic_sich=qs.sic
  where a.fyear>=1983 and a.fyear<=1999;
  create table sich_qa as
  select y.fyear,
    coalesce(q.np_sich_usd,0) as np_sich_usd,
    coalesce(q.np_sich_match,0) as np_sich_match,
    coalesce(q.np_sich_industry,0) as np_sich_industry
  from (select distinct fyear from comp_base
        where fyear>=1983 and fyear<=1999) as y
  left join (
    select a.fyear,
      sum(case when not missing(a.sich) and a.sich<=0
                 and a.curcd='USD' and a.sale>1 then 1 else 0 end)
        as np_sich_usd,
      sum(case when not missing(a.sich) and a.sich<=0
                 and a.curcd='USD' and a.sale>1 and a.nsic=1 then 1 else 0 end)
        as np_sich_match,
      sum(case when not missing(a.sich) and a.sich<=0
                 and a.curcd='USD' and a.sale>1 and a.nsic=1
                 and h.histn>=50
                 and not (a.sic_used>=4900 and a.sic_used<=4999)
                 and not (a.sic_used>=6000 and a.sic_used<=6999)
               then 1 else 0 end)
        as np_sich_industry
    from comp_class as a left join q_all as h
      on a.fyear=h.fyear and a.sic_used=h.sic
    where a.fyear>=1983 and a.fyear<=1999
    group by a.fyear
  ) as q on y.fyear=q.fyear
  order by y.fyear;
  select * from sich_qa;
  create table acct as
  select a.*,r.rdi,r.advi,r.rdi_cd,r.advi_cd,m.medint,m.meddepr,
    case when a.xopr>0 then 100*(coalesce(a.xrd,0)/a.xopr-r.rdi) else . end as rd_f,
    case when a.xopr>0 then 100*(coalesce(a.xad,0)/a.xopr-r.advi) else . end as adv_f,
    case when not missing(a.xrd) and a.xopr>0
      then 100*(a.xrd/a.xopr-r.rdi_cd) else . end as rd_f_cd,
    case when not missing(a.xad) and a.xopr>0
      then 100*(a.xad/a.xopr-r.advi_cd) else . end as adv_f_cd,
    100*(a.intan/a.at-m.medint) as intan_f,
    100*(a.dp/a.xopr-m.meddepr) as depr_f,
    100*r.rdi as rdi_pct,100*r.advi as advi_pct,
    100*r.rdi_cd as rdi_cd_pct,100*r.advi_cd as advi_cd_pct,
    100*m.medint as intani,100*m.meddepr as depri
  from cqual as a left join indrat as r
    on a.fyear=r.fyear and a.sic_used=r.sic_used
  left join indmed as m
    on a.fyear=m.fyear and a.sic_used=m.sic_used
  where a.sale>1 and a.curcd='USD' and a.industry_ok=1
    and not (a.sic_used>=4900 and a.sic_used<=4999)
    and not (a.sic_used>=6000 and a.sic_used<=6999);
quit;
proc sql;
  select fyear,curcd,count(*) as eligible_firm_years,
    sum(industry_sich) as strict_sich_rows,
    sum(missing(sich)) as missing_sich_rows,
    sum(nsic>1) as ambiguous_dated_sic_rows
  from acct group by fyear,curcd order by fyear,curcd;
  select fyear,curcd,count(*) as usd_common_linked
  from comp_base as a inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.linktype in ('LC','LU')
      and l.linkprim in ('P','C') and l.usedflag=1
      and (missing(l.linkdt) or l.linkdt<=a.datadate)
      and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  inner join crsp.dsenames as n
    on l.lpermno=n.permno and n.shrcd in (10,11) and n.exchcd in (1,2,3)
      and (missing(n.namedt) or n.namedt<=a.datadate)
      and (missing(n.nameendt) or n.nameendt>=a.datadate)
  where a.fyear>=1983 and a.fyear<=1999 and not missing(a.curcd)
  group by fyear,curcd order by fyear,curcd;
quit;

/* Filter the relevant I/B/E/S summaries before applying dated ticker and CCM links. */
data sum0;
  set ibes.statsum_epsus(keep=ticker statpers fpedats anndats_act numest
    measure fiscalp fpi estflag meanest);
  where measure='EPS' and fiscalp='ANN' and fpi='1' and estflag='P'
    and numest>0 and not missing(statpers) and not missing(anndats_act)
    and statpers<anndats_act and fpedats>='01jan1983'd
    and fpedats<='31may2000'd;
run;
/* The staged joins prevent an FPEDATS-only match against every annual firm row. */
proc sql;
  create table sumhist as
  select distinct s.ticker,s.statpers,s.fpedats,s.anndats_act,
    s.numest,s.meanest,h.permno,h.score
  from sum0 as s inner join apps.ibcrsphist as h
    on upcase(strip(h.ticker))=upcase(strip(s.ticker))
      and (missing(h.sdate) or h.sdate<=s.statpers)
      and (missing(h.edate) or h.edate>=s.statpers)
  ;
  create table sumlink as
  select distinct h.ticker,h.statpers,h.fpedats,h.anndats_act,
    h.numest,h.meanest,h.permno,h.score,l.gvkey
  from sumhist as h inner join ccm.ccmxpf_linktable as l
    on h.permno=l.lpermno
      and l.linktype in ('LC','LU') and l.linkprim in ('P','C') and l.usedflag=1
      and (missing(l.linkdt) or l.linkdt<=h.statpers)
      and (missing(l.linkenddt) or l.linkenddt>=h.statpers);
  create table map0 as
  select distinct a.gvkey,a.fyear,a.datadate,s.ticker,s.statpers,
    s.anndats_act,s.numest,s.meanest,s.permno,s.score
  from sumlink as s inner join acct as a
    on s.gvkey=a.gvkey and s.fpedats=a.datadate
  where a.fyear>=1983 and a.fyear<=1999 and not missing(s.score);
  create table mapbest as
  select ticker,statpers,min(score) as bestscore
  from map0 group by ticker,statpers;
  create table map1 as
  select distinct a.* from map0 as a inner join mapbest as b
    on a.ticker=b.ticker and a.statpers=b.statpers and a.score=b.bestscore;
  create table mapunique as
  select q.ticker,q.statpers,count(distinct q.gvkey) as ngv,
    min(q.gvkey) as gvkey,count(distinct q.permno) as nperm,
    min(q.permno) as permno
  from map1 as q group by q.ticker,q.statpers;
  create table sumcand as
  select distinct m.gvkey,a.fyear,a.datadate,s.ticker,s.statpers,
    s.anndats_act,s.numest,s.meanest,m.permno,m.nperm
  from mapunique as m inner join ibes.statsum_epsus as s
    on m.ticker=s.ticker and m.statpers=s.statpers
  inner join acct as a on a.gvkey=m.gvkey and a.datadate=s.fpedats
  where m.ngv=1 and s.measure='EPS' and s.fiscalp='ANN'
    and s.fpi='1' and s.estflag='P' and s.numest>0
    and s.statpers<s.anndats_act and not missing(s.anndats_act);
  create table summax as
  select gvkey,fyear,max(statpers) as statpers
  from sumcand group by gvkey,fyear;
  create table sumlast as
  select s.* from sumcand as s inner join summax as m
    on s.gvkey=m.gvkey and s.fyear=m.fyear and s.statpers=m.statpers;
  create table sumtie as
  select gvkey,fyear,count(distinct ticker) as ntic
  from sumlast group by gvkey,fyear;
  create table anchor as
  select s.gvkey,s.fyear,s.datadate,s.ticker,s.statpers,s.anndats_act as ann_t,
    max(s.numest) as cov,max(s.permno) as map_permno,max(s.nperm) as nperm
  from sumlast as s inner join sumtie as t
    on s.gvkey=t.gvkey and s.fyear=t.fyear
  where t.ntic=1
  group by s.gvkey,s.fyear,s.datadate,s.ticker,s.statpers,s.anndats_act;
  select fyear,count(*) as anchors,mean(cov) as mean_cov,
    sum(nperm>1) as multiple_permno_firms
  from anchor group by fyear order by fyear;
quit;

/* Detail releases and active records both must be available by the summary snapshot. */
%macro roster(ds=,tag=);
  data det_&tag;
    set &ds(keep=ticker fpedats actdats anndats estimator analys fpi measure value);
    where fpedats>='01jan1983'd and fpedats<='31may2000'd
      and fpi='1' and measure='EPS' and analys>0 and estimator>0;
  run;
  proc sql;
    select year(fpedats) as target_year,count(*) as relevant_detail_rows,
      sum(missing(actdats)) as missing_actdats,
      sum(missing(anndats)) as missing_anndats,
      sum(not missing(actdats)) as present_actdats,
      sum(not missing(anndats)) as present_anndats
    from det_&tag group by calculated target_year order by calculated target_year;
    create table foc0_&tag as
    select a.gvkey,a.fyear,a.ticker,a.statpers,d.analys,d.estimator,
      d.actdats,d.anndats,d.fpedats
    from anchor as a inner join det_&tag as d
      on upcase(strip(a.ticker))=upcase(strip(d.ticker))
        and a.datadate=d.fpedats and d.actdats<=a.statpers
        and d.anndats<=a.statpers and not missing(d.actdats)
        and not missing(d.anndats);
    create table focact_&tag as
    select a.gvkey,a.fyear,d.analys
    from anchor as a inner join det_&tag as d
      on upcase(strip(a.ticker))=upcase(strip(d.ticker))
        and a.datadate=d.fpedats and d.actdats<=a.statpers
        and not missing(d.actdats);
    create table actcnt_&tag as
    select gvkey,fyear,count(distinct analys) as nact
    from focact_&tag group by gvkey,fyear;
    create table focmax_&tag as
    select gvkey,fyear,analys,max(actdats) as actdats
    from foc0_&tag group by gvkey,fyear,analys;
    create table foclast0_&tag as
    select a.* from foc0_&tag as a inner join focmax_&tag as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.analys=b.analys
        and a.actdats=b.actdats;
    create table foclast1_&tag as
    select gvkey,fyear,analys,max(anndats) as anndats
    from foclast0_&tag group by gvkey,fyear,analys;
    create table foclast_&tag as
    select a.* from foclast0_&tag as a inner join foclast1_&tag as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.analys=b.analys
        and a.anndats=b.anndats;
    create table focal_&tag as
    select gvkey,fyear,analys,count(distinct estimator) as nest,
      min(estimator) as estimator
    from foclast_&tag group by gvkey,fyear,analys;
    create table roster0_&tag as
    select d.ticker,d.fpedats,d.analys,d.estimator,d.actdats,d.anndats,
      year(d.fpedats) as fyear
    from det_&tag as d
    where not missing(d.actdats) and not missing(d.anndats)
      and d.actdats<=mdy(12,31,year(d.fpedats))
      and d.anndats<=mdy(12,31,year(d.fpedats));
    create table rostermax_&tag as
    select ticker,fpedats,analys,max(actdats) as actdats
    from roster0_&tag group by ticker,fpedats,analys;
    create table rosterlast0_&tag as
    select a.* from roster0_&tag as a inner join rostermax_&tag as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats and a.analys=b.analys
        and a.actdats=b.actdats;
    create table rosterlast1_&tag as
    select ticker,fpedats,analys,max(anndats) as anndats
    from rosterlast0_&tag group by ticker,fpedats,analys;
    create table rosterlast_&tag as
    select distinct a.ticker,a.fpedats,a.analys,a.estimator,year(a.fpedats) as fyear
    from rosterlast0_&tag as a inner join rosterlast1_&tag as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats and a.analys=b.analys
        and a.anndats=b.anndats;
    create table load_&tag as
    select fyear,analys,count(distinct ticker) as nfirm
    from rosterlast_&tag group by fyear,analys;
    create table broker_&tag as
    select fyear,estimator,count(distinct analys) as nanalyst
    from rosterlast_&tag group by fyear,estimator;
    create table eff_&tag as
    select f.gvkey,f.fyear,-mean(l.nfirm) as eff
    from focal_&tag as f inner join load_&tag as l
      on f.fyear=l.fyear and f.analys=l.analys
    group by f.gvkey,f.fyear;
    create table brk_&tag as
    select f.gvkey,f.fyear,mean(b.nanalyst) as broker
    from (select distinct gvkey,fyear,estimator from focal_&tag
          where nest=1 and not missing(estimator)) as f
    inner join broker_&tag as b
      on f.fyear=b.fyear and f.estimator=b.estimator
    group by f.gvkey,f.fyear;
    create table dcnt_&tag as
    select gvkey,fyear,count(distinct analys) as ndetail,
      sum(nest>1) as n_multi_est
    from focal_&tag group by gvkey,fyear;
  quit;
%mend;
%roster(ds=ibes.det_epsus,tag=adj);
%roster(ds=ibes.detu_epsus,tag=unadj);

/* Monthly CRSP volume: VOL units are hundreds of shares. */
proc sql;
  create table gvperm as
  select distinct a.gvkey,a.fyear,a.datadate,l.lpermno as permno
  from comp_base as a inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.linktype in ('LC','LU')
      and l.linkprim in ('P','C') and l.usedflag=1
      and (missing(l.linkdt) or l.linkdt<=a.datadate)
      and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  where a.fyear>=1977 and a.fyear<=1999;
  create table volmon as
  select distinct g.gvkey,g.fyear,m.permno,m.date,m.vol
  from gvperm as g inner join crsp.msf as m
    on g.permno=m.permno and m.date>intnx('month',g.datadate,-12,'same')
      and m.date<=g.datadate and not missing(m.vol)
  inner join crsp.dsenames as n
    on m.permno=n.permno
      and (missing(n.namedt) or m.date>=n.namedt)
      and (missing(n.nameendt) or m.date<=n.nameendt)
      and n.shrcd in (10,11) and n.exchcd in (1,2,3);
  create table volyr as
  select gvkey,fyear,sum(vol)*100/1000000 as vol
  from volmon group by gvkey,fyear;
quit;

/* Annual market value and a true-year sales CAGR with three-to-five-year fallback. */
proc sql;
  create table sales_hist as
  select a.gvkey,a.fyear,a.datadate,a.curcd,a.sale,
    p1.sale as sale1,p1.curcd as curr1,
    p4.sale as sale4,p4.curcd as curr4,
    p5.sale as sale5,p5.curcd as curr5,
    p6.sale as sale6,p6.curcd as curr6
  from comp_base as a
  left join comp_base as p1 on a.gvkey=p1.gvkey and p1.fyear=a.fyear-1
  left join comp_base as p4 on a.gvkey=p4.gvkey and p4.fyear=a.fyear-4
  left join comp_base as p5 on a.gvkey=p5.gvkey and p5.fyear=a.fyear-5
  left join comp_base as p6 on a.gvkey=p6.gvkey and p6.fyear=a.fyear-6
  where a.fyear>=1983 and a.fyear<=1999;
  create table mkt_growth as
  select a.gvkey,a.fyear,
    case when a.prcc_f>0 and a.csho>0 then log(a.prcc_f*a.csho) else . end as mv,
    case when a.curcd='USD' and h.curr1='USD' and h.curr6='USD'
        and h.sale1>0 and h.sale6>0
      then 100*((h.sale1/h.sale6)**(1/5)-1)
      when a.curcd='USD' and h.curr1='USD' and h.curr5='USD'
        and h.sale1>0 and h.sale5>0 then 100*((h.sale1/h.sale5)**(1/4)-1)
      when a.curcd='USD' and h.curr1='USD' and h.curr4='USD'
        and h.sale1>0 and h.sale4>0 then 100*((h.sale1/h.sale4)**(1/3)-1)
      else . end as growth
  from comp_base as a inner join sales_hist as h
    on a.gvkey=h.gvkey and a.fyear=h.fyear;
quit;

/* SDC issue event links: positive proceeds and dated issuer CUSIP, no settlement gate. */
data deal0;
  set sdc.wrds_ni_details(keep=master_deal_no master_deal_date security market
    cusip cusip9 proceedsoversold withdrawn_date postponed_date
    registration_status settlement_date description);
  where market='U.S. Public' and master_deal_date>='01jan1982'd
    and master_deal_date<='31dec2000'd
    and proceedsoversold>0;
  length sec $40 cus6 $6;
  sec=upcase(strip(security));
  if missing(cusip) then cus6=substr(strip(cusip9),1,6);
  else cus6=substr(strip(cusip),1,6);
  if not missing(withdrawn_date) or not missing(postponed_date) then delete;
  if index(sec,'PASS-THROUGH') or index(sec,'PASS THROUGH')
    or index(sec,'MORTGAGE') or index(sec,'ASSET-BACKED')
    or index(sec,'ASSET BACKED') then delete;
  if not (index(sec,'DEBT') or index(sec,'EQUITY') or index(sec,'STOCK')
    or index(sec,'SHARE') or index(sec,'BOND') or index(sec,'NOTE')
    or index(sec,'DEBENTURE') or index(sec,'PREFERRED')) then delete;
  if missing(cus6) then delete;
run;
proc sql;
  create table dname as
  select permno,ncusip,namedt,nameendt
  from crsp.dsenames where not missing(ncusip);
  create table dealcand as
  select distinct d.master_deal_no,d.master_deal_date,d.cus6,l.gvkey
  from deal0 as d inner join dname as n
    on substr(strip(n.ncusip),1,6)=d.cus6
      and (missing(n.namedt) or n.namedt<=d.master_deal_date)
      and (missing(n.nameendt) or n.nameendt>=d.master_deal_date)
  inner join ccm.ccmxpf_linktable as l
    on n.permno=l.lpermno and l.linktype in ('LC','LU')
      and l.linkprim in ('P','C') and l.usedflag=1
      and (missing(l.linkdt) or l.linkdt<=d.master_deal_date)
      and (missing(l.linkenddt) or l.linkenddt>=d.master_deal_date);
  create table deallink as
  select master_deal_no,master_deal_date,count(distinct gvkey) as ngv,
    min(gvkey) as gvkey
  from dealcand group by master_deal_no,master_deal_date;
  create table deal_ok as
  select gvkey,master_deal_date,year(master_deal_date) as issue_year
  from deallink where ngv=1;
  select count(*) as screened_deals from deal0;
  select count(*) as unique_gvkey_deals from deallink where ngv=1;
  select count(*) as ambiguous_gvkey_deals from deallink where ngv>1;
  create table issue as
  select a.gvkey,a.fyear,max(case when d.issue_year between a.fyear-1 and a.fyear+1
    then 1 else 0 end) as dissue0
  from acct as a left join deal_ok as d on a.gvkey=d.gvkey
  group by a.gvkey,a.fyear;
quit;

/* Select one historical PERMNO for the market model only when the mapping is unique. */
proc sql;
  create table permc0 as
  select distinct a.gvkey,a.fyear,a.statpers,l.lpermno as permno,h.score
  from anchor as a inner join apps.ibcrsphist as h
    on upcase(strip(a.ticker))=upcase(strip(h.ticker))
      and (missing(h.sdate) or h.sdate<=a.statpers)
      and (missing(h.edate) or h.edate>=a.statpers)
  inner join ccm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and h.permno=l.lpermno
      and l.linktype in ('LC','LU') and l.linkprim in ('P','C') and l.usedflag=1
      and (missing(l.linkdt) or l.linkdt<=a.statpers)
      and (missing(l.linkenddt) or l.linkenddt>=a.statpers);
  create table permc1 as
  select a.* from permc0 as a inner join
    (select gvkey,fyear,min(score) as score from permc0 group by gvkey,fyear) as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.score=b.score;
  create table permc as
  select gvkey,fyear,count(distinct permno) as nperm,min(permno) as permno
  from permc1 group by gvkey,fyear;
  create table anperm as
  select a.*,p.permno,p.nperm as nperm_beta
  from anchor as a left join permc as p on a.gvkey=p.gvkey and a.fyear=p.fyear
  where p.nperm=1;
quit;

data mkt_day;
  set crsp.dsi(keep=date vwretd ewretd);
  where date>='01jan1978'd and date<='31may2002'd;
run;
proc sql;
  create table bday as
  select a.gvkey,a.fyear,d.date,d.ret,m.vwretd,m.ewretd
  from anperm as a inner join crsp.dsf as d
    on a.permno=d.permno and d.date<a.statpers
      and d.date>=intnx('year',a.statpers,-5,'same')
  inner join mkt_day as m on d.date=m.date
  where not missing(d.ret) and not missing(m.vwretd);
  create table bcount as
  select gvkey,fyear,count(*) as n_beta
  from bday group by gvkey,fyear;
quit;
proc sort data=bday; by gvkey fyear; run;
proc reg data=bday outest=betavw0 noprint;
  by gvkey fyear;
  model ret=vwretd;
quit;
data betavw0;
  set betavw0;
  if _type_='PARMS';
  beta=vwretd;
  keep gvkey fyear beta;
run;
proc sort data=betavw0; by gvkey fyear; run;
proc sort data=bcount; by gvkey fyear; run;
data betavw;
  merge betavw0(in=a) bcount;
  by gvkey fyear;
  if a;
  if n_beta<100 then beta=.;
run;
proc reg data=bday outest=betaew0 noprint;
  by gvkey fyear;
  model ret=ewretd;
quit;
data betaew0;
  set betaew0;
  if _type_='PARMS';
  beta_ew=ewretd;
  keep gvkey fyear beta_ew;
run;
proc sort data=betaew0; by gvkey fyear; run;
data betaew;
  merge betaew0(in=a) bcount;
  by gvkey fyear;
  if a;
  if n_beta<100 then beta_ew=.;
  n_ew=n_beta;
  keep gvkey fyear beta_ew n_ew;
run;

/* Carry the latest dated ten-year Treasury yield to each valuation snapshot. */
data rf_src;
  set frb.rates_daily(keep=date dgs10);
  where date>='01jan1978'd and date<='31may2002'd;
  statpers=date;
  rf_pct=dgs10;
  keep statpers rf_pct;
run;
data ratemix;
  set anperm(in=ia keep=gvkey fyear statpers)
      rf_src(in=ir);
  length ord 8 is_anchor 8;
  if ia then do; ord=1; is_anchor=1; rf_pct=.; end;
  else do; ord=0; is_anchor=0; end;
run;
proc sort data=ratemix; by statpers ord; run;
data rate_map;
  set ratemix;
  retain last_rf;
  if not missing(rf_pct) then last_rf=rf_pct;
  if is_anchor then do; rf=last_rf/100; output; end;
  keep gvkey fyear statpers rf;
run;

/* Same snapshot forecasts for t+1, t+2 and long-term growth. */
proc sql;
  create table fcast as
  select a.gvkey,a.fyear,
    max(s1.meanest) as eps1,max(s2.meanest) as eps2,
    max(s1u.meanest) as eps1u,max(s2u.meanest) as eps2u,
    max(sl.meanest) as ltg_pct
  from anchor as a
  left join comp_base as c1 on c1.gvkey=a.gvkey and c1.fyear=a.fyear+1
  left join ibes.statsum_epsus as s1
    on s1.ticker=a.ticker and s1.statpers=a.statpers and s1.fpedats=c1.datadate
      and s1.measure='EPS' and s1.fiscalp='ANN' and s1.fpi='2'
      and s1.estflag='P' and s1.curcode='USD'
  left join comp_base as c2 on c2.gvkey=a.gvkey and c2.fyear=a.fyear+2
  left join ibes.statsum_epsus as s2
    on s2.ticker=a.ticker and s2.statpers=a.statpers and s2.fpedats=c2.datadate
      and s2.measure='EPS' and s2.fiscalp='ANN' and s2.fpi='3'
      and s2.estflag='P' and s2.curcode='USD'
  left join ibes.statsumu_epsus as s1u
    on s1u.ticker=a.ticker and s1u.statpers=a.statpers and s1u.fpedats=c1.datadate
      and s1u.measure='EPS' and s1u.fiscalp='ANN' and s1u.fpi='2'
      and s1u.estflag='P' and s1u.curcode='USD'
  left join ibes.statsumu_epsus as s2u
    on s2u.ticker=a.ticker and s2u.statpers=a.statpers and s2u.fpedats=c2.datadate
      and s2u.measure='EPS' and s2u.fiscalp='ANN' and s2u.fpi='3'
      and s2u.estflag='P' and s2u.curcode='USD'
  left join ibes.statsum_epsus as sl
    on sl.ticker=a.ticker and sl.statpers=a.statpers
      and sl.measure='EPS' and sl.fiscalp='LTG' and sl.fpi='0'
      and sl.estflag='P' and sl.curcode='USD'
  group by a.gvkey,a.fyear;
  select fyear,count(*) as forecast_anchors,
    sum(not missing(eps1u)) as usd_fpi2_unadjusted,
    sum(not missing(eps2u)) as usd_fpi3_unadjusted,
    sum(not missing(ltg_pct)) as usd_ltg_fpi0,
    sum(not missing(eps1)) as usd_fpi2_adjusted,
    sum(not missing(eps2)) as usd_fpi3_adjusted
  from fcast group by fyear order by fyear;
  create table payout as
  select a.gvkey,a.fyear,mean(case
      when not missing(d.ni) and d.ni<0 and d.at>0
        and not missing(d.dvc) then d.dvc/(0.06*d.at)
      when not missing(d.ni) and d.ni>0
        and not missing(d.dvc) then d.dvc/d.ni
      else . end) as payout,
    sum(case when not missing(d.dvc) and
      ((not missing(d.ni) and d.ni<0 and d.at>0)
       or (not missing(d.ni) and d.ni>0)) then 1 else 0 end) as npay,
    count(distinct d.fyear) as ny
  from comp_base as a inner join comp_base as d
    on a.gvkey=d.gvkey and d.fyear>=a.fyear-3 and d.fyear<=a.fyear-1
  where a.fyear>=1983 and a.fyear<=1999 and a.curcd='USD'
    and d.curcd='USD'
  group by a.gvkey,a.fyear;
  select fyear,count(*) as payout_firm_years,
    sum(npay=3 and ny=3) as complete_three_year_payouts
  from payout group by fyear order by fyear;
quit;
proc sql;
  create table cfac_fye0 as
  select a.gvkey,a.fyear,max(d.date) as fye_date
  from anperm as a inner join crsp.dsf as d
    on a.permno=d.permno and d.date<=a.datadate and not missing(d.cfacshr)
  group by a.gvkey,a.fyear;
  create table cfac_snap0 as
  select a.gvkey,a.fyear,max(d.date) as snap_date
  from anperm as a inner join crsp.dsf as d
    on a.permno=d.permno and d.date<=a.statpers and not missing(d.cfacshr)
  group by a.gvkey,a.fyear;
  create table cfac as
  select f.gvkey,f.fyear,df.cfacshr as cf_fye,ds.cfacshr as cf_snap,
    case when df.cfacshr>0 and ds.cfacshr>0
      then df.cfacshr/ds.cfacshr else . end as splitmult
  from cfac_fye0 as f inner join cfac_snap0 as s
    on f.gvkey=s.gvkey and f.fyear=s.fyear
  inner join anperm as a on f.gvkey=a.gvkey and f.fyear=a.fyear
  inner join crsp.dsf as df on a.permno=df.permno and f.fye_date=df.date
  inner join crsp.dsf as ds on a.permno=ds.permno and s.snap_date=ds.date;
quit;
proc sort data=anchor; by gvkey fyear; run;
proc sort data=acct; by gvkey fyear; run;
proc sort data=fcast; by gvkey fyear; run;
proc sort data=payout; by gvkey fyear; run;
proc sort data=betavw; by gvkey fyear; run;
proc sort data=rate_map; by gvkey fyear; run;
proc sort data=cfac; by gvkey fyear; run;
data val0;
  merge acct(in=a) anchor fcast payout betavw rate_map cfac
    anperm(keep=gvkey fyear nperm_beta);
  by gvkey fyear;
  if a;
  if nperm_beta=1 and not missing(beta) and not missing(rf)
    and not missing(eps1u) and not missing(eps2u) and not missing(ltg_pct)
    and not missing(splitmult) and splitmult>0
    and not missing(payout) and npay=3 and ny=3 and not missing(ceq)
    and csho>0 and prcc_f>0 then do;
    r=max(rf+beta*0.076,rf);
    bv0=ceq/(csho*splitmult);
    grow=ltg_pct/100;
    eps3=eps2u*(1+grow);
    eps4=eps3*(1+grow);
    eps5=eps4*(1+grow);
    bv1=bv0+eps1u*(1-payout);
    bv2=bv1+eps2u*(1-payout);
    bv3=bv2+eps3*(1-payout);
    bv4=bv3+eps4*(1-payout);
    av=bv0+(eps1u-r*bv0)/(1+r)
      +(eps2u-r*bv1)/((1+r)**2)
      +(eps3-r*bv2)/((1+r)**3)
      +(eps4-r*bv3)/((1+r)**4)
      +(eps5-r*bv4)/(((1+r)**4)*r);
    if not missing(av) and av<0 then av=0;
    pval=prcc_f/splitmult;
    vdif=(av-pval)/pval;
  end;
run;

/* A2: the Appendix specifies year fixed effects and a year-specific intercept. */
data a2in;
  set val0;
  if not missing(vdif) and nmiss(rd_f,adv_f,intan_f,depr_f,
      rdi_pct,advi_pct,intani,depri)=0;
  d85=(fyear=1985); d86=(fyear=1986); d87=(fyear=1987);
  d88=(fyear=1988); d89=(fyear=1989); d90=(fyear=1990);
  d91=(fyear=1991); d92=(fyear=1992); d93=(fyear=1993);
  d94=(fyear=1994); d95=(fyear=1995); d96=(fyear=1996);
  d97=(fyear=1997); d98=(fyear=1998); d99=(fyear=1999);
run;
proc reg data=a2in outest=a2par noprint;
  model vdif=rd_f adv_f intan_f depr_f rdi_pct advi_pct intani depri
    d85 d86 d87 d88 d89 d90 d91 d92 d93 d94 d95 d96 d97 d98 d99;
  output out=a2res r=resid;
quit;
data a2int;
  set a2par;
  if _type_='PARMS';
  do fyear=1984 to 1999;
    yearint=intercept;
    if fyear=1985 then yearint=intercept+d85;
    if fyear=1986 then yearint=intercept+d86;
    if fyear=1987 then yearint=intercept+d87;
    if fyear=1988 then yearint=intercept+d88;
    if fyear=1989 then yearint=intercept+d89;
    if fyear=1990 then yearint=intercept+d90;
    if fyear=1991 then yearint=intercept+d91;
    if fyear=1992 then yearint=intercept+d92;
    if fyear=1993 then yearint=intercept+d93;
    if fyear=1994 then yearint=intercept+d94;
    if fyear=1995 then yearint=intercept+d95;
    if fyear=1996 then yearint=intercept+d96;
    if fyear=1997 then yearint=intercept+d97;
    if fyear=1998 then yearint=intercept+d98;
    if fyear=1999 then yearint=intercept+d99;
    output;
  end;
  keep fyear yearint;
run;
proc sort data=a2res; by fyear; run;
proc sort data=a2int; by fyear; run;
data resavp;
  merge a2res(in=a) a2int;
  by fyear;
  if a;
  if not missing(yearint) and not missing(resid) then resavp=yearint+resid;
  if not missing(resavp) then do;
    resavp_p=max(resavp,0)*100;
    resavp_n=min(resavp,0)*100;
  end;
  keep gvkey fyear resavp resavp_p resavp_n;
run;

/* Complete-disclosure XRD/XAD sensitivity, including its own year-FE A2 residual. */
data a2incd;
  set val0;
  if not missing(vdif) and nmiss(rd_f_cd,adv_f_cd,intan_f,depr_f,
      rdi_cd_pct,advi_cd_pct,intani,depri)=0;
  d85=(fyear=1985); d86=(fyear=1986); d87=(fyear=1987);
  d88=(fyear=1988); d89=(fyear=1989); d90=(fyear=1990);
  d91=(fyear=1991); d92=(fyear=1992); d93=(fyear=1993);
  d94=(fyear=1994); d95=(fyear=1995); d96=(fyear=1996);
  d97=(fyear=1997); d98=(fyear=1998); d99=(fyear=1999);
run;
proc reg data=a2incd outest=a2cdpar noprint;
  model vdif=rd_f_cd adv_f_cd intan_f depr_f rdi_cd_pct advi_cd_pct intani depri
    d85 d86 d87 d88 d89 d90 d91 d92 d93 d94 d95 d96 d97 d98 d99;
  output out=a2cdres r=resid;
quit;
data a2cdint;
  set a2cdpar;
  if _type_='PARMS';
  do fyear=1984 to 1999;
    yearint=intercept;
    if fyear=1985 then yearint=intercept+d85;
    if fyear=1986 then yearint=intercept+d86;
    if fyear=1987 then yearint=intercept+d87;
    if fyear=1988 then yearint=intercept+d88;
    if fyear=1989 then yearint=intercept+d89;
    if fyear=1990 then yearint=intercept+d90;
    if fyear=1991 then yearint=intercept+d91;
    if fyear=1992 then yearint=intercept+d92;
    if fyear=1993 then yearint=intercept+d93;
    if fyear=1994 then yearint=intercept+d94;
    if fyear=1995 then yearint=intercept+d95;
    if fyear=1996 then yearint=intercept+d96;
    if fyear=1997 then yearint=intercept+d97;
    if fyear=1998 then yearint=intercept+d98;
    if fyear=1999 then yearint=intercept+d99;
    output;
  end;
  keep fyear yearint;
run;
proc sort data=a2cdres; by fyear; run;
proc sort data=a2cdint; by fyear; run;
data resavpcd;
  merge a2cdres(in=a) a2cdint;
  by fyear;
  if a;
  if not missing(yearint) and not missing(resid) then resavp_cd=yearint+resid;
  if not missing(resavp_cd) then do;
    resavp_cd_p=max(resavp_cd,0)*100;
    resavp_cd_n=min(resavp_cd,0)*100;
  end;
  keep gvkey fyear resavp_cd resavp_cd_p resavp_cd_n;
run;

/* Three-year payouts, annual volume, sales growth, issue, and roster measures. */
proc sql;
  create table stats0 as
  select a.*,an.cov,c.eff as eff_adj,b.broker as broker_adj,
    d.eff as eff_unadj,e.broker as broker_unadj,
    f.ndetail as n_detail_adj,g.ndetail as n_detail_unadj,
    f.n_multi_est as multi_est_adj,g.n_multi_est as multi_est_unadj,
    fa.nact as n_detail_act_only,fu.nact as n_detail_act_only_u,
    v.vol,mg.mv,mg.growth,i.dissue0,
    r.resavp,r.resavp_p,r.resavp_n,
    rc.resavp_cd,rc.resavp_cd_p,rc.resavp_cd_n,
    fc.eps1,fc.eps2,fc.eps1u,fc.eps2u,fc.ltg_pct,bt.beta,bt.n_beta,
    vv.splitmult,vv.vdif,vv.av,vv.pval,vv.nperm_beta
  from acct as a
  left join anchor as an on a.gvkey=an.gvkey and a.fyear=an.fyear
  left join eff_adj as c on a.gvkey=c.gvkey and a.fyear=c.fyear
  left join brk_adj as b on a.gvkey=b.gvkey and a.fyear=b.fyear
  left join eff_unadj as d on a.gvkey=d.gvkey and a.fyear=d.fyear
  left join brk_unadj as e on a.gvkey=e.gvkey and a.fyear=e.fyear
  left join dcnt_adj as f on a.gvkey=f.gvkey and a.fyear=f.fyear
  left join dcnt_unadj as g on a.gvkey=g.gvkey and a.fyear=g.fyear
  left join actcnt_adj as fa on a.gvkey=fa.gvkey and a.fyear=fa.fyear
  left join actcnt_unadj as fu on a.gvkey=fu.gvkey and a.fyear=fu.fyear
  left join volyr as v on a.gvkey=v.gvkey and a.fyear=v.fyear
  left join mkt_growth as mg on a.gvkey=mg.gvkey and a.fyear=mg.fyear
  left join issue as i on a.gvkey=i.gvkey and a.fyear=i.fyear
  left join resavp as r on a.gvkey=r.gvkey and a.fyear=r.fyear
  left join resavpcd as rc on a.gvkey=rc.gvkey and a.fyear=rc.fyear
  left join fcast as fc on a.gvkey=fc.gvkey and a.fyear=fc.fyear
  left join betavw as bt on a.gvkey=bt.gvkey and a.fyear=bt.fyear
  left join val0 as vv on a.gvkey=vv.gvkey and a.fyear=vv.fyear;
quit;

/* Appendix A footnote 28: compare analyst value with the split-aligned price. */
proc corr data=val0 pearson spearman;
  var av pval;
run;

data out.cov10631;
  set stats0;
  eff=eff_adj;
  broker=broker_adj;
  rd_f=rd_f; adv_f=adv_f; intan_f=intan_f; depr_f=depr_f;
  rdi=rdi_pct; advi=advi_pct; intani=intani; depri=depri;
  rdi_cd=rdi_cd_pct; advi_cd=advi_cd_pct;
  vol=vol;
  if not missing(dissue0) then dissue=100*dissue0;
  if not missing(eff) and not missing(broker) then roster_ok=1; else roster_ok=0;
  if industry_sich=1 then strict_sich_ok=1; else strict_sich_ok=0;
  base_ok=(not missing(cov) and cov>0 and nmiss(eff,rd_f,adv_f,intan_f,depr_f,
    rdi,advi,intani,depri,resavp_p,resavp_n,mv,growth,broker,vol,dissue)=0);
  complete_ok=(not missing(cov) and cov>0 and nmiss(eff,rd_f,adv_f,intan_f,depr_f,
    rdi,advi,intani,depri,resavp_p,resavp_n,rd_f_cd,adv_f_cd,rdi_cd,advi_cd,
    resavp_cd_p,resavp_cd_n,mv,growth,broker,vol,dissue)=0);
  alt_unadj=(not missing(cov) and cov>0 and nmiss(eff_unadj,rd_f,adv_f,
    intan_f,depr_f,rdi,advi,intani,depri,resavp_p,resavp_n,mv,growth,
    broker_unadj,vol,dissue)=0);
  if base_ok and strict_sich_ok then strict_ok=1; else strict_ok=0;
  label cov='COV analyst count'
    eff='EFF analyst workload'
    rd_f='R and D firm relative'
    adv_f='Advertising firm relative'
    intan_f='Intangibles firm relative'
    depr_f='Depreciation firm relative'
    rdi='R and D industry'
    advi='Advertising industry'
    intani='Intangibles industry'
    depri='Depreciation industry'
    resavp_p='RESAVP positive component'
    resavp_n='RESAVP negative component'
    rd_f_cd='R and D firm relative, disclosed only'
    adv_f_cd='Advertising firm relative, disclosed only'
    rdi_cd='R and D industry, disclosed only'
    advi_cd='Advertising industry, disclosed only'
    resavp_cd_p='RESAVP positive, disclosed only'
    resavp_cd_n='RESAVP negative, disclosed only'
    mv='Log market value equity'
    growth='Sales growth percent'
    broker='Broker analyst roster size'
    vol='Trading volume millions shares'
    dissue='Public debt or equity issue percent';
  keep gvkey fyear cov eff eff_unadj rd_f adv_f rd_f_cd adv_f_cd
    intan_f depr_f rdi advi rdi_cd advi_cd
    intani depri resavp resavp_p resavp_n mv growth broker broker_unadj
    resavp_cd resavp_cd_p resavp_cd_n
    vol dissue dissue0 base_ok strict_ok alt_unadj industry_sich
    complete_ok
    sic_used sic_sich histn histn_sich curcd n_detail_adj n_detail_unadj
    multi_est_adj multi_est_unadj n_detail_act_only n_detail_act_only_u
    beta n_beta nperm_beta eps1 eps2 eps1u eps2u
    ltg_pct splitmult vdif av pval;
run;

proc sql;
  select fyear,count(*) as eligible_keys,sum(base_ok) as baseline_complete,
    sum(complete_ok) as complete_disclosure_complete,
    sum(strict_ok) as strict_sich_complete,sum(alt_unadj) as unadjusted_complete,
    sum(not missing(vdif)) as vdif_available,sum(not missing(resavp)) as resavp_available,
    sum(not missing(resavp_cd)) as resavp_disclosed_available,
    sum(not missing(beta)) as beta_available,mean(n_beta) as mean_beta_days,
    sum(missing(curcd) or curcd ne 'USD') as nonusd_in_output,
    sum(n_detail_adj ne cov) as summary_detail_disagreement,
    sum(multi_est_adj>0) as multiple_estimator_firms,
    sum(n_detail_act_only ne n_detail_adj) as re_gate_diff,
    sum(not missing(splitmult) and abs(splitmult-1)>0.000001) as nonunit_split_basis,
    mean(eps1u/eps1) as mean_unadj_eps1,
    mean(eps2u/eps2) as mean_unadj_eps2
  from out.cov10631 group by fyear order by fyear;
  select count(*) as final_rows,count(distinct gvkey||put(fyear,4.)) as unique_keys,
    sum(base_ok) as baseline_n,sum(complete_ok) as complete_disclosure_n,
    sum(strict_ok) as strict_n,
    sum(alt_unadj) as unadjusted_n,mean(cov) as mean_cov
  from out.cov10631;
  select mean(resavp) as mean_resavp,median(resavp) as median_resavp,
    mean(rd_f) as mean_rd_f,mean(advi) as mean_advi,mean(vol) as mean_vol
  from out.cov10631 where base_ok=1;
quit;

