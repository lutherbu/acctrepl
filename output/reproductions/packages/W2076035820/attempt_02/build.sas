options errorabend nodate nonumber nocenter pagesize=200 linesize=180;

%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root/comp/d_na" access=readonly;
libname co "&root/comp/d_na/company" access=readonly;
libname cs "&root/crsp/a_stock" access=readonly;
libname cc "&root/crsp/a_ccm" access=readonly;
libname outann "data/annual";
libname outmon "data/monthly";

filename ff zip "%sysget(ACCTREPL_INPUT_7)" member='Siccodes48.txt';
data work.sicmap;
  infile ff truncover lrecl=2048;
  length line $256;
  input line $char256.;
  retain ff48;
  if prxmatch('/^\d{1,2}\s+/',strip(line)) then ff48=input(scan(strip(line),1,' '),best32.);
  if prxmatch('/^\d{4}-\d{4}/',strip(line)) then do;
    lo=input(substr(strip(line),1,4),4.);
    hi=input(substr(strip(line),6,4),4.);
    if not (1<=ff48 and ff48<=48 and hi>=lo) then abort cancel;
    do sic4=lo to hi; output; end;
  end;
  keep ff48 sic4 lo hi;
run;
proc sql;
  select count(distinct ff48) as industries,
         count(distinct lo) as ranges,
         count(distinct sic4) as codes,
         count(*) as rows
  from work.sicmap;
quit;

data work.funda0;
  set comp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt curcd
    at act lct che dlc dltt ib ni oiadp xint revt ppegt dp ceq seq pstk pstkl pstkrv
    prcc_f csho sich
    where=(1960<=fyear and fyear<=2002 and 1<=fyr and fyr<=12 and indfmt='INDL' and consol='C'
      and popsrc='D' and datafmt='STD' and curcd='USD'));
run;
proc sql;
  create table work.fydups as
  select gvkey,fyear,count(*) as nrows
  from work.funda0
  group by gvkey,fyear
  having calculated nrows>1;
  select count(*) as duplicate_firm_year_keys,
         sum(nrows) as rows_on_duplicate_keys
  from work.fydups;
quit;
proc sort data=work.funda0 out=work.fundas;
  by gvkey fyear datadate;
run;
data work.base;
  set work.fundas;
  by gvkey fyear;
  if first.fyear and last.fyear;
run;
proc sql;
  select count(*) as unique_annual_rows,
         count(distinct gvkey) as firms,
         min(fyear) as first_fyear,
         max(fyear) as last_fyear
  from work.base;
quit;

data work.companysic0;
  set co.company(keep=gvkey sic);
  static_sic=input(strip(sic),?? best32.);
  if static_sic>0;
  keep gvkey static_sic;
run;
proc sql;
  create table work.companysic as
  select gvkey,count(distinct static_sic) as nsic,
         min(static_sic) as static_sic
  from work.companysic0
  group by gvkey;
quit;
data work.links;
  set cc.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt);
  if linktype in ('LC','LU') and linkprim in ('P','C') and lpermno>0;
run;
proc sql;
  create table work.datedsic as
  select f.gvkey,f.fyear,
         count(distinct n.siccd) as nsic,
         min(n.siccd) as dated_sic
  from work.base as f
  inner join work.links as l
    on l.gvkey=f.gvkey
   and (missing(l.linkdt) or l.linkdt<=f.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  inner join cs.dsenames as n
    on n.permno=l.lpermno
   and (missing(n.namedt) or n.namedt<=f.datadate)
   and (missing(n.nameendt) or n.nameendt>=f.datadate)
   and n.siccd>0
  group by f.gvkey,f.fyear;
  create table work.industry as
  select f.gvkey,f.datadate,f.fyear,f.fyr,f.curcd,f.sich,
         f.at,f.act,f.lct,f.che,f.dlc,f.dltt,f.ib,f.ni,f.oiadp,f.xint,
         f.revt,f.ppegt,f.dp,f.ceq,f.seq,f.pstk,f.pstkl,f.pstkrv,f.prcc_f,f.csho,
         d.nsic,d.dated_sic,c.static_sic,
         case when f.sich>0 then f.sich
              when d.nsic=1 then d.dated_sic else . end as sic_dated,
         case when f.sich>0 then f.sich
              when c.nsic=1 and c.static_sic>0 then c.static_sic else . end as sic_static
  from work.base as f
  left join work.datedsic as d
    on d.gvkey=f.gvkey and d.fyear=f.fyear
  left join work.companysic as c
    on c.gvkey=f.gvkey;
  create table work.fmap as
  select i.*,m.ff48 as ff48_dated,s.ff48 as ff48_static
  from work.industry as i
  left join work.sicmap as m on m.sic4=i.sic_dated
  left join work.sicmap as s on s.sic4=i.sic_static;
quit;
proc sql;
  select fyear,count(*) as n,
         sum(sich>0) as annual_sich,
         sum(nsic=1) as unique_dated_fallback,
         sum(nsic>1) as ambiguous_dated_fallback,
         sum(ff48_dated>0) as dated_ff48,
         sum(ff48_static>0) as static_ff48
  from work.fmap
  where 1965<=fyear and fyear<=2002
  group by fyear;
quit;
data work.coind0;
  set co.co_industry(keep=gvkey datadate year consol popsrc sich);
  if 1983<=year and year<=1998 and consol='C' and popsrc='D' and sich>0;
run;
proc sql;
  create table work.coind as
  select gvkey,datadate,count(distinct sich) as nsich,min(sich) as sich
  from work.coind0 group by gvkey,datadate;
  select count(*) as exact_date_keys,
         sum(nsich=1) as unique_codes,
         sum(nsich>1) as ambiguous_codes
  from work.coind;
quit;
proc sql;
  select count(*) as funda_keys,
         sum(c.nsich=1) as coindustry_unique_matches,
         sum(c.nsich>1) as coindustry_ambiguous_matches,
         sum(c.nsich=1 and c.sich ne f.sich) as differing_sich
  from work.base as f
  left join work.coind as c on c.gvkey=f.gvkey and c.datadate=f.datadate
  where 1983<=f.fyear and f.fyear<=1998;
quit;

proc sql;
  create table work.fundhist as
  select c.gvkey,c.datadate,c.fyear,c.fyr,c.curcd,c.ff48_dated,c.ff48_static,
         c.at,c.act,c.lct,c.che,c.dlc,c.dltt,c.ib,c.ni,c.oiadp,c.xint,
         c.revt,c.ppegt,c.dp,c.ceq,c.seq,c.pstk,c.pstkl,c.pstkrv,c.prcc_f,c.csho,
         p.datadate as prevdate,p.fyr as prevfyr,p.at as prev_at,
         p.act as prev_act,p.lct as prev_lct,p.che as prev_che,p.dlc as prev_dlc,
         p.revt as prev_revt,
         n.datadate as nextdate,n.fyr as nextfyr,n.dlc as next_dlc,n.dltt as next_dltt,
         n.xint as next_xint
  from work.fmap as c
  left join work.base as p
    on p.gvkey=c.gvkey and p.fyear=c.fyear-1 and p.fyr=c.fyr
  left join work.base as n
    on n.gvkey=c.gvkey and n.fyear=c.fyear+1 and n.fyr=c.fyr;
quit;
data work.annualm;
  set work.fundhist;
  avg_at=mean(at,prev_at);
  if nmiss(at,prev_at)=0 and at>0 and prev_at>0 then do;
    tca=act-prev_act-lct+prev_lct-che+prev_che+dlc-prev_dlc;
    if nmiss(act,prev_act,lct,prev_lct,che,prev_che,dlc,prev_dlc,dp)=0 then do;
      tca_s=tca/avg_at;
      cfo_s=(ib-(tca-dp))/avg_at;
    end;
    if nmiss(revt,prev_revt)=0 then drev_s=(revt-prev_revt)/avg_at;
    if not missing(ppegt) then ppe_s=ppegt/avg_at;
    if not missing(ib) then nibe_s=ib/avg_at;
  end;
  if missing(prevdate) or prevfyr ne fyr then call missing(tca_s,cfo_s,drev_s,nibe_s);
  if missing(nextdate) or nextfyr ne fyr then call missing(next_xint,next_dlc,next_dltt);
  debt_t=.; debt_t1=.; costdebt=.; leverage=.; roa=.; intcov=.; size=.;
  if nmiss(dlc,dltt)=0 then debt_t=dlc+dltt;
  if nmiss(next_dlc,next_dltt)=0 then debt_t1=next_dlc+next_dltt;
  if nmiss(next_xint,debt_t,debt_t1)=0 and mean(debt_t,debt_t1)>0
    then costdebt=next_xint/mean(debt_t,debt_t1);
  if at>0 then do;
    if nmiss(dlc,dltt)=0 then leverage=(dlc+dltt)/at;
    if not missing(ib) then roa=ib/at;
    size=log(at);
  end;
  if not missing(xint) and xint>0 and not missing(oiadp) then intcov=oiadp/xint;
  ep=.; mkteq=.;
  if nmiss(ib,prcc_f,csho)=0 and prcc_f>0 and csho>0 then do;
    mkteq=prcc_f*csho;
    if mkteq>0 then ep=ib/mkteq;
  end;
  pref=coalesce(pstkrv,pstkl,pstk);
  bv_pref=.;
  if nmiss(seq,pref)=0 then bv_pref=seq-pref;
run;

proc sql;
  create table work.eq1long0 as
  select c.gvkey,c.datadate,c.fyear,c.fyr,c.ff48_dated,c.ff48_static,
         c.tca_s,p.cfo_s as cfo_lag,c.cfo_s as cfo_now,n.cfo_s as cfo_lead,
         c.drev_s,c.ppe_s
  from work.annualm as c
  inner join work.annualm as p
    on p.gvkey=c.gvkey and p.fyear=c.fyear-1 and p.fyr=c.fyr
  inner join work.annualm as n
    on n.gvkey=c.gvkey and n.fyear=c.fyear+1 and n.fyr=c.fyr
  where 1966<=c.fyear and c.fyear<=2001
    and nmiss(c.tca_s,p.cfo_s,c.cfo_s,n.cfo_s,c.drev_s,c.ppe_s)=0;
quit;
data work.eq1long;
  set work.eq1long0;
  do scenario=1 to 2;
    if scenario=1 then ff48=ff48_dated;
    else ff48=ff48_static;
    if ff48>0 then output;
  end;
run;
proc sql;
  create table work.eq1cnt as
  select scenario,ff48,fyear,count(*) as n
  from work.eq1long
  group by scenario,ff48,fyear
  having calculated n>=20;
quit;
proc sort data=work.eq1long;
  by scenario ff48 fyear;
run;
proc sort data=work.eq1cnt;
  by scenario ff48 fyear;
run;
data work.eq1fitin;
  merge work.eq1long(in=a) work.eq1cnt(in=b);
  by scenario ff48 fyear;
  if a and b;
run;
proc univariate data=work.eq1fitin noprint;
  by scenario ff48 fyear;
  var tca_s cfo_lag cfo_now cfo_lead drev_s ppe_s;
  output out=work.eq1cut
    pctlpts=1 99
    pctlpre=tca_ lag_ now_ lead_ drev_ ppe_
    pctlname=p1 p99;
run;
data work.eq1win;
  merge work.eq1fitin(in=a) work.eq1cut;
  by scenario ff48 fyear;
  if a;
  array x[6] tca_s cfo_lag cfo_now cfo_lead drev_s ppe_s;
  array lo[6] tca_p1 lag_p1 now_p1 lead_p1 drev_p1 ppe_p1;
  array hi[6] tca_p99 lag_p99 now_p99 lead_p99 drev_p99 ppe_p99;
  do j=1 to 6;
    if x[j]<lo[j] then x[j]=lo[j];
    else if x[j]>hi[j] then x[j]=hi[j];
  end;
  drop j tca_p1 tca_p99 lag_p1 lag_p99 now_p1 now_p99 lead_p1 lead_p99 drev_p1 drev_p99 ppe_p1 ppe_p99;
run;
proc sort data=work.eq1win;
  by scenario ff48 fyear;
run;
proc reg data=work.eq1win outest=work.eq1est rsquare noprint;
  by scenario ff48 fyear;
  model tca_s=cfo_lag cfo_now cfo_lead drev_s ppe_s;
  output out=work.eq1res r=resid;
run;
quit;
data work.eq1rawin;
  set work.eq1fitin;
  if scenario=1;
run;
proc sort data=work.eq1rawin;
  by ff48 fyear;
run;
proc reg data=work.eq1rawin outest=work.eq1rawest rsquare noprint;
  by ff48 fyear;
  model tca_s=cfo_lag cfo_now cfo_lead drev_s ppe_s;
  output out=work.eq1rawres r=resid;
run;
quit;
proc sql;
  select scenario,count(*) as fits,sum(n) as firm_years,
         min(n) as minimum_group_n,max(n) as maximum_group_n
  from work.eq1cnt
  group by scenario;
  select scenario,count(*) as residual_rows,count(distinct fyear) as years
  from work.eq1res
  where not missing(resid)
  group by scenario;
quit;
proc sql;
  create table work.eq1rank as
  select e.scenario,e.ff48,e.fyear,c.n,e._EDF_,
         c.n-e._EDF_ as model_rank,
         (calculated model_rank=6) as full_rank
  from work.eq1est as e
  inner join work.eq1cnt as c
    on c.scenario=e.scenario and c.ff48=e.ff48 and c.fyear=e.fyear
  where e._TYPE_='PARMS';
  create table work.eq1resok as
  select r.* from work.eq1res as r
  inner join work.eq1rank as q
    on q.scenario=r.scenario and q.ff48=r.ff48 and q.fyear=r.fyear
  where q.full_rank=1;
  create table work.eq1rawrank as
  select e.ff48,e.fyear,c.n,e._EDF_,c.n-e._EDF_ as model_rank,
         (calculated model_rank=6) as full_rank
  from work.eq1rawest as e
  inner join work.eq1cnt as c
    on c.scenario=1 and c.ff48=e.ff48 and c.fyear=e.fyear
  where e._TYPE_='PARMS';
  create table work.eq1rawresok as
  select r.* from work.eq1rawres as r
  inner join work.eq1rawrank as q on q.ff48=r.ff48 and q.fyear=r.fyear
  where q.full_rank=1;
  select scenario,count(*) as fitted_cells,
         sum(full_rank=1) as full_rank_cells,
         sum(full_rank=0) as rank_deficient_cells
  from work.eq1rank group by scenario;
  select count(*) as raw_fitted_cells,sum(full_rank=1) as raw_full_rank_cells,
         sum(full_rank=0) as raw_rank_deficient_cells
  from work.eq1rawrank;
quit;

proc sql;
  create table work.resid5d as
  select a.gvkey,a.fyear,a.fyr,
         a.resid as r0,b.resid as r1,c.resid as r2,d.resid as r3,e.resid as r4
  from work.eq1resok as a
  inner join work.eq1res as b on b.scenario=a.scenario and b.gvkey=a.gvkey and b.fyear=a.fyear-1 and b.fyr=a.fyr
  inner join work.eq1res as c on c.scenario=a.scenario and c.gvkey=a.gvkey and c.fyear=a.fyear-2 and c.fyr=a.fyr
  inner join work.eq1res as d on d.scenario=a.scenario and d.gvkey=a.gvkey and d.fyear=a.fyear-3 and d.fyr=a.fyr
  inner join work.eq1res as e on e.scenario=a.scenario and e.gvkey=a.gvkey and e.fyear=a.fyear-4 and e.fyr=a.fyr
  where a.scenario=1 and 1970<=a.fyear and a.fyear<=2001
    and nmiss(a.resid,b.resid,c.resid,d.resid,e.resid)=0;
  create table work.resid5s as
  select a.gvkey,a.fyear,a.fyr,
         a.resid as r0,b.resid as r1,c.resid as r2,d.resid as r3,e.resid as r4
  from work.eq1resok as a
  inner join work.eq1res as b on b.scenario=a.scenario and b.gvkey=a.gvkey and b.fyear=a.fyear-1 and b.fyr=a.fyr
  inner join work.eq1res as c on c.scenario=a.scenario and c.gvkey=a.gvkey and c.fyear=a.fyear-2 and c.fyr=a.fyr
  inner join work.eq1res as d on d.scenario=a.scenario and d.gvkey=a.gvkey and d.fyear=a.fyear-3 and d.fyr=a.fyr
  inner join work.eq1res as e on e.scenario=a.scenario and e.gvkey=a.gvkey and e.fyear=a.fyear-4 and e.fyr=a.fyr
  where a.scenario=2 and 1970<=a.fyear and a.fyear<=2001
    and nmiss(a.resid,b.resid,c.resid,d.resid,e.resid)=0;
  create table work.resid5r as
  select a.gvkey,a.fyear,a.fyr,
         a.resid as r0,b.resid as r1,c.resid as r2,d.resid as r3,e.resid as r4
  from work.eq1rawresok as a
  inner join work.eq1rawres as b on b.gvkey=a.gvkey and b.fyear=a.fyear-1 and b.fyr=a.fyr
  inner join work.eq1rawres as c on c.gvkey=a.gvkey and c.fyear=a.fyear-2 and c.fyr=a.fyr
  inner join work.eq1rawres as d on d.gvkey=a.gvkey and d.fyear=a.fyear-3 and d.fyr=a.fyr
  inner join work.eq1rawres as e on e.gvkey=a.gvkey and e.fyear=a.fyear-4 and e.fyr=a.fyr
  where 1970<=a.fyear and a.fyear<=2001
    and nmiss(a.resid,b.resid,c.resid,d.resid,e.resid)=0;
quit;
data work.aqd;
  set work.resid5d;
  avg_r=mean(of r0-r4);
  aq_primary=sqrt(((r0-avg_r)**2+(r1-avg_r)**2+(r2-avg_r)**2+(r3-avg_r)**2+(r4-avg_r)**2)/4);
  keep gvkey fyear fyr aq_primary;
run;
data work.aqs;
  set work.resid5s;
  avg_r=mean(of r0-r4);
  aq_static=sqrt(((r0-avg_r)**2+(r1-avg_r)**2+(r2-avg_r)**2+(r3-avg_r)**2+(r4-avg_r)**2)/4);
  keep gvkey fyear fyr aq_static;
run;
data work.aqr;
  set work.resid5r;
  avg_r=mean(of r0-r4);
  aq_raw=sqrt(((r0-avg_r)**2+(r1-avg_r)**2+(r2-avg_r)**2+(r3-avg_r)**2+(r4-avg_r)**2)/4);
  keep gvkey fyear fyr aq_raw;
run;

proc sort data=work.aqd; by gvkey fyear; run;
proc sort data=work.aqs; by gvkey fyear; run;
proc sort data=work.aqr; by gvkey fyear; run;
proc sql;
  create table work.nibehist as
  select y.gvkey,y.fyear,h.nibe_s
  from work.annualm as y
  inner join work.annualm as h
    on h.gvkey=y.gvkey and h.fyr=y.fyr
   and h.fyear between y.fyear-9 and y.fyear
  where 1970<=y.fyear and y.fyear<=2001;
quit;
proc summary data=work.nibehist nway;
  class gvkey fyear;
  var nibe_s;
  output out=work.nibesd(drop=_type_ _freq_) n=n_nibe std=sd_nibe;
run;
data work.nibesd;
  set work.nibesd;
  if n_nibe<5 then call missing(sd_nibe);
run;
proc sql;
  create table work.growth as
  select c.gvkey,c.fyear,c.fyr,c.ceq as ceq_now,p.ceq as ceq_5
  from work.base as c
  left join work.base as p
    on p.gvkey=c.gvkey and p.fyear=c.fyear-5 and p.fyr=c.fyr
  where 1970<=c.fyear and c.fyear<=2001;
quit;
data work.growth;
  set work.growth;
  growth=.; growth_plus=.;
  if nmiss(ceq_now,ceq_5)=0 and ceq_now>0 and ceq_5>0 then do;
    growth=log(ceq_now/ceq_5);
    growth_plus=log(1+ceq_now/ceq_5);
  end;
run;
proc sql;
  create table work.growthseq as
  select c.gvkey,c.fyear,c.fyr,c.bv_pref as bv_now,p.bv_pref as bv_5
  from work.annualm as c
  left join work.annualm as p
    on p.gvkey=c.gvkey and p.fyear=c.fyear-5 and p.fyr=c.fyr
  where 1970<=c.fyear and c.fyear<=2001;
quit;
data work.growthseq;
  set work.growthseq;
  growth_seq=.;
  if nmiss(bv_now,bv_5)=0 and bv_now>0 and bv_5>0 then growth_seq=log(bv_now/bv_5);
run;

data work.aqpanel0;
  merge work.aqd work.aqs work.aqr;
  by gvkey fyear;
run;
proc sql;
  select count(*) as aq_union_rows,
         sum(missing(fyr)) as missing_fyr,
         sum(not missing(aq_primary)) as dated_aq_rows,
         sum(not missing(aq_static)) as static_aq_rows,
         sum(not missing(aq_raw)) as raw_aq_rows
  from work.aqpanel0;
quit;
proc sort data=work.aqpanel0;
  by gvkey fyear;
run;
proc sql;
  create table work.aqpanel as
  select a.*,m.datadate,m.curcd,m.ff48_dated,m.ff48_static,
         m.tca_s,m.cfo_s,m.drev_s,m.ppe_s,m.at,m.act,m.lct,m.che,m.dlc,m.dltt,
         m.ib,m.ni,m.oiadp,m.xint,m.revt,m.ppegt,m.dp,m.ceq,m.seq,
         m.pstk,m.pstkl,m.pstkrv,m.prcc_f,m.csho,m.ep,m.bv_pref,m.costdebt,m.leverage,m.roa,m.intcov,m.size,
         g.growth,g.growth_plus,g.ceq_5,n.n_nibe,n.sd_nibe,gs.growth_seq,gs.bv_now,gs.bv_5
  from work.aqpanel0 as a
  inner join work.annualm as m on m.gvkey=a.gvkey and m.fyear=a.fyear
  left join work.growth as g on g.gvkey=a.gvkey and g.fyear=a.fyear
  left join work.nibesd as n on n.gvkey=a.gvkey and n.fyear=a.fyear
  left join work.growthseq as gs on gs.gvkey=a.gvkey and gs.fyear=a.fyear
  where 1970<=a.fyear and a.fyear<=2001;
quit;
proc sort data=work.aqpanel;
  by fyear;
run;
proc rank data=work.aqpanel out=work.ranks groups=10;
  by fyear;
  var aq_primary aq_static aq_raw;
  ranks aq_decile aq_decile_static aq_decile_raw;
run;
data work.ranks;
  set work.ranks;
  if not missing(aq_decile) then aq_decile=aq_decile+1;
  if not missing(aq_decile_static) then aq_decile_static=aq_decile_static+1;
  if not missing(aq_decile_raw) then aq_decile_raw=aq_decile_raw+1;
run;

proc sql;
  create table work.debtbase as
  select a.*,100*a.costdebt as costdebt_pct
  from work.ranks as a
  where 1970<=a.fyear and a.fyear<=2001;
  create table work.epairs as
  select f.gvkey,f.fyear,p.gvkey as peer_gvkey,p.ep as peer_ep
  from work.debtbase as f
  inner join work.annualm as p
    on p.fyear=f.fyear and p.ff48_dated=f.ff48_dated and p.gvkey ne f.gvkey
  where f.ff48_dated>0 and p.ib>0 and not missing(p.ep);
  create table work.epairs_static as
  select f.gvkey,f.fyear,p.gvkey as peer_gvkey,p.ep as peer_ep
  from work.debtbase as f
  inner join work.annualm as p
    on p.fyear=f.fyear and p.ff48_static=f.ff48_static and p.gvkey ne f.gvkey
  where f.ff48_static>0 and p.ib>0 and not missing(p.ep);
quit;
proc summary data=work.epairs nway;
  class gvkey fyear;
  var peer_ep;
  output out=work.eppeer(drop=_type_ _freq_) n=npeer median=peer_median;
run;
proc summary data=work.epairs_static nway;
  class gvkey fyear;
  var peer_ep;
  output out=work.eppstatic(drop=_type_ _freq_) n=npeer_static median=peer_median_static;
run;
proc sql;
  create table work.annual as
  select a.*,p.npeer,p.peer_median,s.npeer_static,s.peer_median_static,
         case when npeer>=5 and ep ne . then ep-peer_median else . end as indep,
         case when npeer_static>=5 and ep ne . then ep-peer_median_static else . end as indep_static,
         case when npeer>=5 and ep ne . and ib>0 then ep-peer_median else . end as indep_pos
  from work.debtbase as a
  left join work.eppeer as p on p.gvkey=a.gvkey and p.fyear=a.fyear
  left join work.eppstatic as s on s.gvkey=a.gvkey and s.fyear=a.fyear;
quit;
proc sort data=work.annual;
  by fyear;
run;
proc rank data=work.annual(where=(nmiss(costdebt_pct,aq_primary,leverage,size,roa,intcov,sd_nibe)=0))
    out=work.debtrank groups=10;
  by fyear;
  var aq_primary;
  ranks aq_decile_cc2;
run;
data work.debtrank;
  set work.debtrank;
  aq_decile_cc2=aq_decile_cc2+1;
  keep gvkey fyear aq_decile_cc2;
run;
proc sql;
  create table work.annual2 as
  select a.*,d.aq_decile_cc2
  from work.annual as a
  left join work.debtrank as d on d.gvkey=a.gvkey and d.fyear=a.fyear;
quit;
proc sql;
  select fyear,count(*) as aq_n,
         sum(aq_decile=1) as rank1,sum(aq_decile=10) as rank10,
         sum(not missing(costdebt_pct)) as costdebt_n,
         sum(not missing(indep)) as indep_n,
         sum(not missing(indep_pos)) as indep_positive_n
  from work.annual2
  group by fyear;
  select count(*) as aq_rows,count(distinct gvkey) as firms,
         min(fyear) as first_year,max(fyear) as last_year
  from work.annual2;
quit;

filename ff2 zip "%sysget(ACCTREPL_INPUT_5)" member='F-F_Research_Data_Factors.csv';
data work.ffact;
  infile ff2 truncover lrecl=512;
  length line $512;
  input line $char512.;
  if prxmatch('/^\s*\d{6},/',line) then do;
    yyyymm=input(scan(line,1,','),6.);
    yr=floor(yyyymm/100);
    mo=mod(yyyymm,100);
    mdate=intnx('month',mdy(mo,1,yr),0,'end');
    mktrf=input(strip(scan(line,2,',')),?? best32.)/100;
    smb=input(strip(scan(line,3,',')),?? best32.)/100;
    hml=input(strip(scan(line,4,',')),?? best32.)/100;
    rf=input(strip(scan(line,5,',')),?? best32.)/100;
    if '01jan1965'd<=mdate and mdate<='31mar2002'd then output;
  end;
  keep mdate mktrf smb hml rf;
run;
proc sql;
  select count(*) as factor_rows,count(distinct mdate) as unique_months,
         min(mdate) as first_month format=yymmn6.,
         max(mdate) as last_month format=yymmn6.,
         sum(nmiss(mktrf,smb,hml,rf)=0) as complete_factor_months
  from work.ffact;
quit;
data work.msi;
  set cs.msi(keep=date vwretd);
  mdate=intnx('month',date,0,'end');
  if '01jan1965'd<=mdate and mdate<='31mar2002'd;
  keep mdate vwretd;
run;
proc sort data=work.msi;
  by mdate;
run;
data work.msf0;
  set cs.msf(keep=permno date ret prc shrout);
  mdate=intnx('month',date,0,'end');
  if '01jan1965'd<=mdate and mdate<='31mar2002'd and permno>0 and not missing(ret);
  keep permno date mdate ret prc shrout;
run;
proc sql;
  create table work.retcand as
  select distinct l.gvkey,m.permno,m.date,m.mdate,m.ret,m.prc,m.shrout,
         f.mktrf,f.smb,f.hml,f.rf,i.vwretd,
         m.ret-f.rf as rex,i.vwretd-f.rf as mktx
  from work.msf0 as m
  inner join work.links as l
    on l.lpermno=m.permno
   and (missing(l.linkdt) or l.linkdt<=m.date)
   and (missing(l.linkenddt) or l.linkenddt>=m.date)
  inner join work.ffact as f on f.mdate=m.mdate
  inner join work.msi as i on i.mdate=m.mdate;
  create table work.retdup as
  select gvkey,permno,mdate,count(*) as nrows
  from work.retcand group by gvkey,permno,mdate
  having calculated nrows>1;
  create table work.retone as
  select r.* from work.retcand as r
  inner join (select gvkey,permno,mdate,count(*) as nrows
              from work.retcand group by gvkey,permno,mdate
              having calculated nrows=1) as u
    on u.gvkey=r.gvkey and u.permno=r.permno and u.mdate=r.mdate;
  create table work.rbygv as
  select gvkey,mdate,count(distinct permno) as nperm
  from work.retone group by gvkey,mdate;
  create table work.rbyperm as
  select permno,mdate,count(distinct gvkey) as ngvkey
  from work.retone group by permno,mdate;
  create table work.rets as
  select r.*
  from work.retone as r
  inner join work.rbygv as g on g.gvkey=r.gvkey and g.mdate=r.mdate and g.nperm=1
  inner join work.rbyperm as p on p.permno=r.permno and p.mdate=r.mdate and p.ngvkey=1;
quit;
proc sql;
  select count(*) as linked_month_rows,
         count(distinct gvkey) as firms,
         count(distinct mdate) as months,
         sum(nmiss(rex,mktrf,smb,hml,rf)=0) as complete_firm_months
  from work.rets;
  select count(*) as ambiguous_company_months
  from work.rbygv where nperm>1;
  select count(*) as ambiguous_security_months
  from work.rbyperm where ngvkey>1;
  select count(*) as repeated_ret_keys from work.retdup;
quit;

proc sql;
  create table work.betain as
  select a.gvkey,a.fyear,r.mdate,r.rex,r.mktx
  from work.annual as a
  inner join work.rets as r
    on r.gvkey=a.gvkey
   and r.mdate between intnx('month',a.datadate,-59,'end') and intnx('month',a.datadate,0,'end')
  where 1970<=a.fyear and a.fyear<=2001
    and not missing(r.rex) and not missing(r.mktx);
  create table work.betacnt as
  select gvkey,fyear,count(*) as nmonths
  from work.betain group by gvkey,fyear;
  create table work.betain18 as
  select b.*
  from work.betain as b
  inner join work.betacnt as c on c.gvkey=b.gvkey and c.fyear=b.fyear
  where c.nmonths>=18;
  select count(*) as beta_windows,count(distinct gvkey) as beta_firms,
         min(nmonths) as minimum_eligible_months,max(nmonths) as maximum_eligible_months
  from work.betacnt where nmonths>=18;
quit;
proc sort data=work.betain18;
  by gvkey fyear mdate;
run;
proc reg data=work.betain18 outest=work.betapar rsquare noprint;
  by gvkey fyear;
  model rex=mktx;
run;
quit;
proc sql;
  create table work.betapar_rank as
  select p.*,c.nmonths,c.nmonths-p._EDF_ as model_rank
  from work.betapar as p
  inner join work.betacnt as c on c.gvkey=p.gvkey and c.fyear=p.fyear
  where p._TYPE_='PARMS';
  select count(*) as beta_parameter_rows,
         sum(nmonths>=18) as eligible_18_month_rows,
         sum(nmonths>=18 and model_rank=2 and not missing(mktx)) as full_rank_eligible_rows,
         sum(nmonths>=18 and model_rank ne 2) as rank_deficient_rows
  from work.betapar_rank;
quit;
data work.beta;
  set work.betapar_rank;
  if nmonths>=18 and model_rank=2 and not missing(mktx) and _EDF_>=16;
  beta=mktx;
  keep gvkey fyear beta _EDF_ _RSQ_;
run;

proc sql;
  create table work.final as
  select a.*,b.beta,b._RSQ_ as beta_r2
  from work.annual2 as a
  left join work.beta as b on b.gvkey=a.gvkey and b.fyear=a.fyear;
quit;
proc sort data=work.final;
  by fyear;
run;
proc rank data=work.final(where=(nmiss(indep,aq_primary,growth,leverage,beta,size)=0))
    out=work.ep_rank groups=10;
  by fyear;
  var aq_primary;
  ranks aq_decile_cc3;
run;
data work.ep_rank;
  set work.ep_rank;
  aq_decile_cc3=aq_decile_cc3+1;
  keep gvkey fyear aq_decile_cc3;
run;
proc sql;
  create table work.final2 as
  select a.*,e.aq_decile_cc3
  from work.final as a
  left join work.ep_rank as e on e.gvkey=a.gvkey and e.fyear=a.fyear;
quit;
data work.final;
  set work.final2;
run;
proc sql noprint;
  select count(*),min(mean(dlc+dltt,next_dlc+next_dltt)),
         max(mean(dlc+dltt,next_dlc+next_dltt)),min(next_xint),max(next_xint),
         max(costdebt)
    into :debt_tail_n,:debt_tail_min,:debt_tail_max,:xint_tail_min,:xint_tail_max,:debt_tail_ratio
  from work.annualm
  where 1970<=fyear and fyear<=2001 and costdebt>10;
  select count(*),min(prcc_f*csho),max(prcc_f*csho),max(abs(ep)),max(abs(indep))
    into :ep_tail_n,:eq_tail_min,:eq_tail_max,:ep_tail_abs,:indep_tail_abs
  from work.final where abs(indep)>10;
quit;
%put NOTE: COSTDEBT_TAIL rows=&debt_tail_n avgdebt_min=&debt_tail_min avgdebt_max=&debt_tail_max xint_min=&xint_tail_min xint_max=&xint_tail_max ratio_fraction_max=&debt_tail_ratio;
%put NOTE: INDEP_TAIL rows=&ep_tail_n equity_min=&eq_tail_min equity_max=&eq_tail_max ep_abs_max=&ep_tail_abs indep_abs_max=&indep_tail_abs;
proc sql;
  select count(*) as rows,
         sum(nmiss(costdebt_pct,aq_decile,leverage,size,roa,intcov,sd_nibe)=0) as eq2_complete,
         sum(nmiss(indep,aq_decile,growth,leverage,beta,size)=0) as eq3_complete,
         sum(nmiss(indep_static,aq_decile,growth,leverage,beta,size)=0) as eq3_static_peer,
         sum(nmiss(indep,aq_decile_static,growth,leverage,beta,size)=0) as eq3_static_aq_rank,
         sum(nmiss(indep,aq_decile,growth_seq,leverage,beta,size)=0) as eq3_seq_growth
  from work.final;
quit;

proc sql;
  create table work.aqsignal0 as
  select a.gvkey,a.fyear,a.datadate,a.aq_primary
  from work.final as a
  where not missing(a.aq_primary);
quit;
data work.sigprimary0 work.sigdelay0;
  set work.aqsignal0;
  do lead=4 to 27;
    mdate=intnx('month',datadate,lead,'end');
    if '30apr1971'd<=mdate and mdate<='31mar2002'd then do;
      if lead<=15 then output work.sigprimary0;
      else output work.sigdelay0;
    end;
  end;
  keep gvkey fyear mdate aq_primary;
run;
proc summary data=work.sigprimary0 nway;
  class gvkey mdate;
  var aq_primary;
  output out=work.sigprimary(drop=_type_ _freq_) n=nsig max=aq_signal;
run;
proc summary data=work.sigdelay0 nway;
  class gvkey mdate;
  var aq_primary;
  output out=work.sigdelay(drop=_type_ _freq_) n=nsig_delay max=aq_delay;
run;
data work.sigprimary;
  set work.sigprimary;
  if nsig ne 1 then call missing(aq_signal);
run;
data work.sigdelay;
  set work.sigdelay;
  if nsig_delay ne 1 then call missing(aq_delay);
run;
proc sql;
  select count(*) as signal_months,count(distinct gvkey) as firms,
         sum(nsig>1) as overlapping_firm_months
  from work.sigprimary;
  select count(*) as delayed_signal_months,count(distinct gvkey) as firms,
         sum(nsig_delay>1) as overlapping_delayed_months
  from work.sigdelay;
quit;
data work.retsort;
  length gvkey $6;
  set work.rets;
run;
data work.sigprimary6;
  set work.sigprimary(rename=(gvkey=gvkey_raw));
  length gvkey $6;
  if missing(gvkey_raw) or lengthn(strip(gvkey_raw))>6 then abort cancel;
  gvkey=strip(gvkey_raw);
  drop gvkey_raw;
run;
data work.sigdelay6;
  set work.sigdelay(rename=(gvkey=gvkey_raw));
  length gvkey $6;
  if missing(gvkey_raw) or lengthn(strip(gvkey_raw))>6 then abort cancel;
  gvkey=strip(gvkey_raw);
  drop gvkey_raw;
run;
proc sort data=work.retsort; by mdate gvkey; run;
proc sort data=work.sigprimary6; by mdate gvkey; run;
proc sort data=work.sigdelay6; by mdate gvkey; run;
data work.ret_sigp;
  merge work.retsort(in=a) work.sigprimary6;
  by mdate gvkey;
  if a;
run;
data work.ret_sigd;
  merge work.retsort(in=a) work.sigdelay6;
  by mdate gvkey;
  if a;
run;
proc sql;
  create table work.sigpdup as
  select gvkey,mdate,count(*) as nrows
  from work.ret_sigp group by gvkey,mdate having calculated nrows>1;
  create table work.sigddup as
  select gvkey,mdate,count(*) as nrows
  from work.ret_sigd group by gvkey,mdate having calculated nrows>1;
  select count(*) as primary_merge_rows,
         sum(not missing(aq_signal)) as primary_signal_matches,
         sum(missing(aq_signal)) as primary_unmatched_returns
  from work.ret_sigp;
  select count(*) as primary_duplicate_keys from work.sigpdup;
  select count(*) as delayed_merge_rows,
         sum(not missing(aq_delay)) as delayed_signal_matches,
         sum(missing(aq_delay)) as delayed_unmatched_returns
  from work.ret_sigd;
  select count(*) as delayed_duplicate_keys from work.sigddup;
quit;
proc sort data=work.ret_sigp;
  by mdate;
run;
proc rank data=work.ret_sigp out=work.rankedp groups=5;
  by mdate;
  var aq_signal;
  ranks quint;
run;
proc summary data=work.rankedp nway;
  class mdate quint;
  var rex;
  output out=work.qretp(drop=_type_ _freq_) n=nret mean=avg_exret;
run;
proc sort data=work.qretp;
  by mdate;
run;
proc transpose data=work.qretp out=work.qwidep prefix=q;
  by mdate;
  id quint;
  var avg_exret;
run;
data work.aqfactorp;
  set work.qwidep;
  if nmiss(q0,q1,q3,q4)=0;
  aqfactor=(q3+q4)/2-(q0+q1)/2;
  keep mdate aqfactor;
run;

proc sort data=work.ret_sigd;
  by mdate;
run;
proc rank data=work.ret_sigd out=work.rankedd groups=5;
  by mdate;
  var aq_delay;
  ranks quint;
run;
proc summary data=work.rankedd nway;
  class mdate quint;
  var rex;
  output out=work.qretd(drop=_type_ _freq_) n=nret mean=avg_exret;
run;
proc sort data=work.qretd;
  by mdate;
run;
proc transpose data=work.qretd out=work.qwided prefix=q;
  by mdate;
  id quint;
  var avg_exret;
run;
data work.aqfactord;
  set work.qwided;
  if nmiss(q0,q1,q3,q4)=0;
  aqfactor_delay=(q3+q4)/2-(q0+q1)/2;
  keep mdate aqfactor_delay;
run;
proc sql;
  select count(*) as primary_factor_months,min(mdate) as first format=yymmn6.,
         max(mdate) as last format=yymmn6.
  from work.aqfactorp;
  select count(*) as delayed_factor_months,min(mdate) as first format=yymmn6.,
         max(mdate) as last format=yymmn6.
  from work.aqfactord;
quit;
proc sql;
  create table outmon.monthly as
  select r.gvkey,r.permno,r.mdate,r.ret,r.rex,r.mktrf,r.smb,r.hml,r.rf,r.mktx,
         p.aq_signal,d.aq_delay,p.nsig,d.nsig_delay,
         f.aqfactor,g.aqfactor_delay,
         case when q.gvkey is not null then 1 else 0 end as aq_any
  from work.rets as r
  left join work.sigprimary as p on p.gvkey=r.gvkey and p.mdate=r.mdate
  left join work.sigdelay as d on d.gvkey=r.gvkey and d.mdate=r.mdate
  left join work.aqfactorp as f on f.mdate=r.mdate
  left join work.aqfactord as g on g.mdate=r.mdate
  left join (select distinct gvkey from work.aqsignal0) as q on q.gvkey=r.gvkey
  where '30apr1971'd<=r.mdate and r.mdate<='31mar2002'd;
quit;
proc sql;
  create table work.eq7firm as
  select gvkey,count(*) as life_months,
         sum(not missing(aq_signal)) as aq_months,
         sum(not missing(aq_delay)) as delay_months
  from outmon.monthly
  group by gvkey;
  select count(*) as linked_firm_months,
         count(distinct gvkey) as firms,
         count(distinct mdate) as months,
         sum(not missing(aq_signal)) as signal_return_months,
         sum(not missing(aq_delay)) as delay_return_months
  from outmon.monthly;
  select sum(life_months>=18) as firms_18_returns,
         sum(life_months>=18 and aq_months>0) as fit18ret_anyaq,
         sum(life_months>=18 and aq_months>=18) as fit18ret_aq18,
         sum(life_months>=18 and aq_months=0) as fit18ret_noaq,
         sum(life_months>=18 and delay_months>0) as fit18ret_delayany,
         sum(life_months>=18 and delay_months>=18) as fit18ret_delay18
  from work.eq7firm;
quit;

proc sql;
  select fyear,count(*) as rows,
         sum(nmiss(aq_primary,aq_static,aq_raw)=0) as common_aq,
         sum(not missing(growth)) as growth_rows,
         sum(npeer>=5) as ep_peer_supported,
         sum(not missing(beta)) as beta_rows
  from work.final
  group by fyear;
quit;

/* Sample files are the only SAS-to-Stata handoffs. */
data outann.main;
  set work.final;
  keep gvkey fyear datadate fyr ff48_dated ff48_static
       aq_primary aq_static aq_raw aq_decile aq_decile_static aq_decile_raw aq_decile_cc2 aq_decile_cc3
       costdebt costdebt_pct leverage size roa intcov sd_nibe n_nibe
       ep indep indep_static indep_pos npeer growth growth_plus growth_seq beta beta_r2
       ceq ceq_5 bv_pref bv_now bv_5;
run;
