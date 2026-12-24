options errorabend nodate nonumber pagesize=60 linesize=180;

%macro maplib(ref, env);
  %local path base n dir;
  %let path=%sysget(&env);
  %let base=%scan(&path,-1,/);
  %let n=%eval(%length(&path)-%length(&base)-1);
  %let dir=%substr(&path,1,&n);
  libname &ref "&dir" access=readonly;
%mend;

%maplib(comp, ACCTREPL_INPUT_1);
%maplib(ccm, ACCTREPL_INPUT_2);
%maplib(crsp, ACCTREPL_INPUT_3);
%maplib(ibesadj, ACCTREPL_INPUT_5);
%maplib(ibesun, ACCTREPL_INPUT_7);
%maplib(actadj, ACCTREPL_INPUT_4);
%maplib(actun, ACCTREPL_INPUT_8);
%maplib(ic, ACCTREPL_INPUT_6);
%maplib(crspn, ACCTREPL_INPUT_9);
%maplib(ibsg, ACCTREPL_INPUT_10);
libname out "data";

data work.compq;
  set comp.fundq(keep=gvkey datadate fyearq fqtr rdq ibq ibcomq epspxq cshprq cshoq ajexq prccq curcdq cusip
                 indfmt consol popsrc datafmt
                 where=(datadate>='01jan1984'd and datadate<='31dec1998'd
                   and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if cshoq>0 then do;
    if not missing(ibcomq) then eps_g=ibcomq/cshoq;
    if not missing(ibq) then eps_g_q8q61=ibq/cshoq;
  end;
  if cshprq>0 then do;
    if not missing(ibcomq) then eps_g_q25q15=ibcomq/cshprq;
    if not missing(ibq) then eps_g_q8q15=ibq/cshprq;
  end;
  yr=year(datadate);
run;

title 'Compustat quarterly candidate keys and direct GAAP per-share fields';
proc sql;
  select count(*) as rows,
         count(distinct cats(gvkey,'|',put(datadate,yymmddn8.))) as firm_quarters,
         count(*)-count(distinct cats(gvkey,'|',put(datadate,yymmddn8.))) as duplicate_rows,
         sum(not missing(rdq)) as rdq_rows,
         sum(not missing(eps_g)) as q25_q61_rows,
         sum(not missing(eps_g_q8q61)) as q8_q61_rows,
         sum(not missing(eps_g_q25q15)) as q25_q15_rows,
         sum(not missing(eps_g_q8q15)) as q8_q15_rows,
         sum(not missing(ajexq) and ajexq ne 1) as nonunit_ajexq_rows,
         sum(not missing(epspxq)) as epspxq_rows
  from work.compq;
quit;

proc sql;
  create table work.cc0 as
  select distinct q.gvkey,q.datadate,l.lpermno as permno,l.linkprim as prim
  from work.compq as q inner join ccm.ccmxpf_linktable as l
    on q.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
   and l.lpermno>0
   and (missing(l.linkdt) or l.linkdt<=q.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=q.datadate);

  create table work.ccbest as
  select gvkey,datadate,min(case when prim='P' then 1 else 2 end) as rank_link
  from work.cc0 group by gvkey,datadate;

  create table work.ccpref as
  select c.gvkey,c.datadate,c.permno
  from work.cc0 as c inner join work.ccbest as b
    on c.gvkey=b.gvkey and c.datadate=b.datadate
  where (b.rank_link=1 and c.prim='P') or (b.rank_link=2 and c.prim='C');

  create table work.ccn as
  select gvkey,datadate,count(distinct permno) as nperm
  from work.ccpref group by gvkey,datadate;

  create table work.qsec as
  select distinct c.gvkey,c.datadate,c.permno
  from work.ccpref as c inner join work.ccn as n
    on c.gvkey=n.gvkey and c.datadate=n.datadate
  where n.nperm=1;
quit;

title 'Dated CCM primary-link selection and unique quarterly security support';
proc sql;
  select count(distinct cats(gvkey,'|',put(datadate,yymmddn8.))) as firm_quarters,
         sum(nperm=1) as unique_security_quarters,
         sum(nperm>1) as ambiguous_security_quarters
  from work.ccn;
quit;

data work.fu0;
  set ibesun.statsumu_epsus(keep=ticker cusip statpers fpedats measure fiscalp fpi estflag curcode medest usfirm
      where=(measure='EPS' and fiscalp='QTR' and fpi='6' and estflag='P' and usfirm=1
        and fpedats>='01jan1985'd and fpedats<='31dec1997'd));
  if not missing(ticker) and statpers>=intnx('month',fpedats,0,'b') and statpers<=fpedats;
run;

data work.fa0;
  set ibesadj.statsum_epsus(keep=ticker cusip statpers fpedats measure fiscalp fpi estflag curcode medest usfirm
      where=(measure='EPS' and fiscalp='QTR' and fpi='6' and estflag='P' and usfirm=1
        and fpedats>='01jan1985'd and fpedats<='31dec1997'd));
  if not missing(ticker) and statpers>=intnx('month',fpedats,0,'b') and statpers<=fpedats;
run;

proc sql;
  create table work.fu_last as
  select a.* from work.fu0 as a inner join
    (select ticker,fpedats,max(statpers) as lastsp from work.fu0 group by ticker,fpedats) as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.lastsp;

  create table work.fa_last as
  select a.* from work.fa0 as a inner join
    (select ticker,fpedats,max(statpers) as lastsp from work.fa0 group by ticker,fpedats) as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.lastsp;

  create table work.fan as
  select ticker,fpedats,statpers,count(*) as nrow
  from work.fa_last group by ticker,fpedats,statpers;

  create table work.fa_u as
  select f.* from work.fa_last as f inner join work.fan as n
    on f.ticker=n.ticker and f.fpedats=n.fpedats and f.statpers=n.statpers
  where n.nrow=1;

  create table work.fun as
  select ticker,fpedats,statpers,count(*) as nrow
  from work.fu_last group by ticker,fpedats,statpers;

  create table work.fu_u as
  select f.* from work.fu_last as f inner join work.fun as n
    on f.ticker=n.ticker and f.fpedats=n.fpedats and f.statpers=n.statpers
  where n.nrow=1;

  create table work.fmap0 as
  select f.*,i.permno,i.ncusip,i.score,
         (substr(strip(f.cusip),1,8)=substr(strip(i.ncusip),1,8)) as c8ok
  from work.fu_u as f inner join ic.ibcrsphist as i
    on f.ticker=i.ticker and i.score=1 and i.permno>0
   and (missing(i.sdate) or i.sdate<=f.statpers)
   and (missing(i.edate) or i.edate>=f.statpers);

  create table work.fmapn as
  select ticker,fpedats,statpers,count(distinct permno) as nperm
  from work.fmap0 where c8ok=1 group by ticker,fpedats,statpers;

  create table work.fmap as
  select distinct f.* from work.fmap0 as f inner join work.fmapn as n
    on f.ticker=n.ticker and f.fpedats=n.fpedats and f.statpers=n.statpers
  where f.c8ok=1 and n.nperm=1;

  create table work.base0 as
  select q.gvkey,q.datadate,q.fyearq,q.fqtr,q.rdq,q.ibq,q.ibcomq,q.eps_g,q.eps_g_q8q61,
         q.eps_g_q25q15,q.eps_g_q8q15,q.epspxq,q.cshprq,q.cshoq,q.ajexq,q.prccq,q.curcdq,q.cusip as comp_cusip,
         f.ticker,f.cusip as ibes_cusip,f.statpers,f.fpedats,f.medest as est_u,f.curcode as cur_u,
         a.medest as est_a,a.curcode as cur_a,a.cusip as adj_cusip,f.permno,f.ncusip,f.score,
         (q.datadate=f.fpedats) as period_match
  from work.fmap as f inner join work.qsec as s
    on f.permno=s.permno and f.fpedats=s.datadate
  inner join work.compq as q
    on q.gvkey=s.gvkey and q.datadate=s.datadate
  left join work.fa_u as a
    on f.ticker=a.ticker and f.fpedats=a.fpedats and f.statpers=a.statpers;

  create table work.basen as
  select gvkey,datadate,count(*) as nrow
  from work.base0 group by gvkey,datadate;

  create table work.baseu as
  select b.* from work.base0 as b inner join work.basen as n
    on b.gvkey=n.gvkey and b.datadate=n.datadate
  where n.nrow=1;
quit;

title 'Final-month FPI=6 forecasts, dated IBES links, and unique Compustat overlap';
proc sql;
  select count(*) as fu_last_rows,
         sum(nrow>1) as dup_fu_keys
  from work.fun;
  select count(*) as mapped_rows,
         sum(c8ok=1) as cusip8_matches,
         sum(c8ok=0) as cusip8_mismatches
  from work.fmap0;
  select count(*) as comp_ibes_rows,
         sum(nrow=1) as unique_firm_quarters,
         sum(nrow>1) as ambiguous_firm_quarters
  from work.basen;
quit;

data work.actu0;
  set actun.actu_epsus(keep=ticker cusip pends measure pdicity anndats actdats value curr_act usfirm
      where=(measure='EPS' and pdicity='QTR' and usfirm=1
        and pends>='01jan1985'd and pends<='31dec1997'd));
  if not missing(ticker) and not missing(value) and not missing(anndats) and not missing(actdats);
run;

data work.acta0;
  set actadj.act_epsus(keep=ticker cusip pends measure pdicity anndats actdats value curr_act usfirm
      where=(measure='EPS' and pdicity='QTR' and usfirm=1
        and pends>='01jan1985'd and pends<='31dec1997'd));
  if not missing(ticker) and not missing(value) and not missing(anndats) and not missing(actdats);
run;

proc sql;
  create table work.acand as
  select b.*,a.cusip as act_cusip,a.anndats,a.actdats,a.value as act_u,a.curr_act as cur_act,
         abs(a.anndats-b.rdq) as rdq_gap
  from work.baseu as b inner join work.actu0 as a
    on b.ticker=a.ticker and b.fpedats=a.pends;

  create table work.acn as
  select gvkey,datadate,count(*) as nact,
         count(distinct anndats) as nann,
         count(distinct actdats) as nactdate
  from work.acand group by gvkey,datadate;

  create table work.act1 as
  select c.* from work.acand as c inner join work.acn as n
    on c.gvkey=n.gvkey and c.datadate=n.datadate
  where n.nact=1 and n.nann=1 and n.nactdate=1;

  create table work.actan as
  select ticker,pends,anndats,actdats,count(*) as nrow
  from work.acta0 group by ticker,pends,anndats,actdats;

  create table work.acta_u as
  select a.* from work.acta0 as a inner join work.actan as n
    on a.ticker=n.ticker and a.pends=n.pends and a.anndats=n.anndats and a.actdats=n.actdats
  where n.nrow=1;

  create table work.actm as
  select a.gvkey,a.datadate,a.ticker,a.act_cusip,a.anndats,a.actdats,a.act_u,a.cur_act,a.rdq_gap,
         x.cusip as act_a_cusip,x.value as act_a,x.curr_act as cur_act_a
  from work.act1 as a left join work.acta_u as x
    on a.ticker=x.ticker and a.fpedats=x.pends and a.anndats=x.anndats and a.actdats=x.actdats;
quit;

title 'Actual-date uniqueness and Compustat announcement-date relation';
proc sql;
  select count(*) as candidate_actual_keys,
         sum(nact=1) as unique_actual_rows,
         sum(nact>1) as multiple_actual_rows,
         sum(nann>1) as multiple_anndats,
         sum(nactdate>1) as multiple_actdats
  from work.acn;
  select count(*) as matched_actuals,
         sum(rdq_gap=0) as exact_rdq,
         sum(rdq_gap=1) as one_day_rdq,
         sum(rdq_gap>1) as more_than_one_day
  from work.act1;
quit;

data work.crsp0;
  set crsp.dsf(keep=permno date ret prc cfacpr cfacshr
      where=(date>='01jan1984'd and date<='31dec1998'd));
run;

proc sql;
  create table work.cal0 as
  select distinct date from work.crsp0;
quit;

proc sort data=work.cal0 out=work.cal;
  by date;
run;

data work.cal;
  set work.cal;
  market_day+1;
run;

data work.name0;
  set crspn.msenames(keep=permno namedt nameendt shrcd exchcd
      where=(namedt<='31dec1998'd and (missing(nameendt) or nameendt>='01jan1984'd)));
  if shrcd in (10,11) and exchcd in (1,2,3);
run;

proc sql;
  create table work.nameok as
  select distinct d.permno,d.date
  from work.crsp0 as d inner join work.name0 as n
    on d.permno=n.permno and d.date>=n.namedt
   and (missing(n.nameendt) or d.date<=n.nameendt);
  create table work.daily0 as
  select d.*,case when n.permno>0 then 1 else 0 end as is_common,c.market_day
  from work.crsp0 as d inner join work.cal as c on d.date=c.date
  left join work.nameok as n on d.permno=n.permno and d.date=n.date;
quit;

proc sort data=work.daily0 out=work.daily;
  by permno date;
run;

proc sql;
  create table work.pxday as
  select b.gvkey,b.datadate,max(d.date) as pxdate format=date9.
  from work.baseu as b left join work.daily as d
    on b.permno=d.permno and d.is_common=1 and d.date<=b.statpers
   and d.date>=intnx('month',b.fpedats,0,'b')
  group by b.gvkey,b.datadate;

  create table work.px as
  select b.*,p.pxdate,d.prc,d.cfacshr as cfac_px,
         abs(d.prc) as price_crsp,
         case when not missing(d.prc) and d.prc ne 0 then abs(d.prc) else . end as px_abs
  from work.baseu as b left join work.pxday as p
    on b.gvkey=p.gvkey and b.datadate=p.datadate
  left join work.daily as d
    on b.permno=d.permno and p.pxdate=d.date and d.is_common=1;

  create table work.fday as
  select b.gvkey,b.datadate,max(d.date) as fdate format=date9.
  from work.baseu as b left join work.daily as d
    on b.permno=d.permno and d.date<=b.statpers
  group by b.gvkey,b.datadate;

  create table work.cday as
  select b.gvkey,b.datadate,max(d.date) as cdate format=date9.
  from work.baseu as b left join work.daily as d
    on b.permno=d.permno and d.date<=b.datadate
  group by b.gvkey,b.datadate;

  create table work.aday as
  select a.gvkey,a.datadate,max(d.date) as adate format=date9.
  from work.act1 as a left join work.daily as d
    on a.permno=d.permno and d.date<=a.actdats
  group by a.gvkey,a.datadate;

  create table work.fac as
  select p.*,f.fdate,df.cfacshr as cfac_sp,
         c.cdate,dc.cfacshr as cfac_comp,
         a.adate,da.cfacshr as cfac_act
  from work.px as p
  left join work.fday as f on p.gvkey=f.gvkey and p.datadate=f.datadate
  left join work.daily as df on p.permno=df.permno and f.fdate=df.date
  left join work.cday as c on p.gvkey=c.gvkey and p.datadate=c.datadate
  left join work.daily as dc on p.permno=dc.permno and c.cdate=dc.date
  left join work.aday as a on p.gvkey=a.gvkey and p.datadate=a.datadate
  left join work.daily as da on p.permno=da.permno and a.adate=da.date;

  create table work.adj as
  select f.*,a.act_cusip,a.act_a_cusip,a.act_u,a.cur_act,a.act_a,a.cur_act_a,a.anndats,a.actdats,a.rdq_gap,
         case when not missing(f.cfac_px) and not missing(f.cfac_sp) and f.cfac_px>0 and f.cfac_sp>0
              then f.cfac_px/f.cfac_sp else . end as fac_f,
         case when not missing(f.cfac_px) and not missing(f.cfac_comp) and f.cfac_px>0 and f.cfac_comp>0
              then f.cfac_px/f.cfac_comp else . end as fac_g,
         case when not missing(f.cfac_px) and not missing(f.cfac_act) and f.cfac_px>0 and f.cfac_act>0
              then f.cfac_px/f.cfac_act else . end as fac_a,
         case when not missing(f.eps_g) and not missing(f.cfac_px) and not missing(f.cfac_comp) and f.cfac_px>0 and f.cfac_comp>0
              then f.eps_g*(f.cfac_px/f.cfac_comp) else . end as eps_gaap,
         case when not missing(f.eps_g_q8q61) and not missing(f.cfac_px) and not missing(f.cfac_comp) and f.cfac_px>0 and f.cfac_comp>0
              then f.eps_g_q8q61*(f.cfac_px/f.cfac_comp) else . end as eps_gaap_q8q61,
         case when not missing(f.eps_g_q25q15) and not missing(f.cfac_px) and not missing(f.cfac_comp) and f.cfac_px>0 and f.cfac_comp>0
              then f.eps_g_q25q15*(f.cfac_px/f.cfac_comp) else . end as eps_gaap_q25q15,
         case when not missing(f.eps_g_q8q15) and not missing(f.cfac_px) and not missing(f.cfac_comp) and f.cfac_px>0 and f.cfac_comp>0
              then f.eps_g_q8q15*(f.cfac_px/f.cfac_comp) else . end as eps_gaap_q8q15,
         case when not missing(f.est_u) and not missing(f.cfac_px) and not missing(f.cfac_sp) and f.cfac_px>0 and f.cfac_sp>0
              then f.est_u*(f.cfac_px/f.cfac_sp) else . end as est_px,
         case when not missing(a.act_u) and not missing(f.cfac_px) and not missing(f.cfac_act) and f.cfac_px>0 and f.cfac_act>0
              then a.act_u*(f.cfac_px/f.cfac_act) else . end as act_px,
         case when not missing(a.act_a) and not missing(a.act_u) and a.act_u ne 0
               and a.cur_act_a=a.cur_act
               and substr(strip(a.act_a_cusip),1,8)=substr(strip(f.ibes_cusip),1,8)
              then a.act_a/a.act_u else . end as rat_act,
         case when not missing(f.est_a) and not missing(f.est_u) and f.est_u ne 0
               and f.cur_a=f.cur_u
               and substr(strip(f.adj_cusip),1,8)=substr(strip(f.ibes_cusip),1,8)
              then f.est_a/f.est_u else . end as rat_est
  from work.fac as f left join work.actm as a
    on f.gvkey=a.gvkey and f.datadate=a.datadate;
quit;

data work.m0;
  set work.adj;
  if not missing(eps_gaap) and not missing(est_px) and not missing(px_abs) and px_abs>0 then
    fe_gaap=(eps_gaap-est_px)/px_abs;
  if not missing(eps_gaap_q8q61) and not missing(est_px) and not missing(px_abs) and px_abs>0 then
    fe_gaap_q8q61=(eps_gaap_q8q61-est_px)/px_abs;
  if not missing(eps_gaap_q25q15) and not missing(est_px) and not missing(px_abs) and px_abs>0 then
    fe_gaap_q25q15=(eps_gaap_q25q15-est_px)/px_abs;
  if not missing(eps_gaap_q8q15) and not missing(est_px) and not missing(px_abs) and px_abs>0 then
    fe_gaap_q8q15=(eps_gaap_q8q15-est_px)/px_abs;
  if not missing(act_px) and not missing(est_px) and not missing(px_abs) and px_abs>0 then
    fe_street=(act_px-est_px)/px_abs;
  if not missing(epspxq) and not missing(eps_g) then do;
    eps_check=abs(epspxq-eps_g);
    if not missing(ajexq) and ajexq>0 then do;
      eps_check_div=abs(epspxq-(eps_g/ajexq));
      eps_check_mul=abs(epspxq-(eps_g*ajexq));
    end;
  end;
  if not missing(epspxq) and not missing(eps_g_q8q61) then eps_check_q8q61=abs(epspxq-eps_g_q8q61);
  if not missing(epspxq) and not missing(eps_g_q25q15) then eps_check_q25q15=abs(epspxq-eps_g_q25q15);
  if not missing(epspxq) and not missing(eps_g_q8q15) then eps_check_q8q15=abs(epspxq-eps_g_q8q15);
  if not missing(act_cusip) and not missing(ibes_cusip) then
    actc8=(substr(strip(act_cusip),1,8)=substr(strip(ibes_cusip),1,8));
  else actc8=0;
  if not missing(act_a_cusip) and not missing(ibes_cusip) then
    acta_c8=(substr(strip(act_a_cusip),1,8)=substr(strip(ibes_cusip),1,8));
  else acta_c8=0;
  if curcdq='USD' and cur_u='USD' and cur_act='USD' then ccy_ok=1;
  else ccy_ok=0;
  if not missing(rat_est) and rat_est>0 and not missing(rat_act) and rat_act>0
     and not missing(fac_a) and fac_a>0 and not missing(fac_f) and fac_f>0 then do;
    fe_street_adj=(act_a-est_a)/(px_abs*(rat_est/fac_f));
    fe_gaap_adj=(eps_gaap*(rat_est/fac_f)-est_a)/(px_abs*(rat_est/fac_f));
    rat_a_f=rat_act/rat_est;
    rat_gap=abs(rat_a_f-(fac_a/fac_f));
  end;
  if not missing(prccq) and prccq ne 0 then px_comp=abs(prccq);
  if not missing(cfac_comp) and not missing(cfac_sp) and cfac_comp>0 and cfac_sp>0 then do;
    fac_qf=cfac_comp/cfac_sp;
    if not missing(eps_g) then gaap_q=eps_g;
    if not missing(est_u) then est_q=est_u*fac_qf;
    if not missing(act_u) and not missing(cfac_act) and cfac_act>0 then do;
      fac_qa=cfac_comp/cfac_act;
      act_q=act_u*fac_qa;
    end;
  end;
  if not missing(gaap_q) and not missing(est_q) and not missing(px_comp) and px_comp>0 then
    fe_gaap_q=(gaap_q-est_q)/px_comp;
  if not missing(act_q) and not missing(est_q) and not missing(px_comp) and px_comp>0 then
    fe_street_q=(act_q-est_q)/px_comp;
run;

proc sql;
  create table work.prevq_n as
  select gvkey,fyearq,fqtr,count(*) as nrow
  from work.compq
  where fqtr between 1 and 4
  group by gvkey,fyearq,fqtr;

  create table work.prevq_u as
  select p.* from work.compq as p inner join work.prevq_n as n
    on p.gvkey=n.gvkey and p.fyearq=n.fyearq and p.fqtr=n.fqtr
  where p.fqtr between 1 and 4 and n.nrow=1;

  create table work.ev0 as
  select c.gvkey,c.datadate,c.fyearq,c.fqtr,c.rdq,c.permno,p.datadate as pdate,p.rdq as prdq
  from work.baseu as c
  inner join work.prevq_u as p
    on p.gvkey=c.gvkey and c.fqtr between 1 and 4 and p.fqtr between 1 and 4
   and ((c.fqtr>1 and p.fyearq=c.fyearq and p.fqtr=c.fqtr-1)
     or (c.fqtr=1 and p.fyearq=c.fyearq-1 and p.fqtr=4))
  inner join work.qsec as sp
    on p.gvkey=sp.gvkey and p.datadate=sp.datadate and c.permno=sp.permno
  where c.datadate>='01jan1985'd and c.datadate<='31dec1997'd
    and not missing(c.rdq) and not missing(p.rdq);

  create table work.evid as
  select e.*,b.ticker,b.statpers,b.fpedats,b.est_u,b.est_a,b.cur_u,b.cur_a,b.ibes_cusip,
         b.comp_cusip,b.permno as fpermno,
         b.eps_g,b.eps_g_q8q61,b.eps_g_q25q15,b.eps_g_q8q15,b.epspxq,b.eps_check,
         b.eps_check_div,b.eps_check_mul,b.eps_check_q8q61,b.eps_check_q25q15,b.eps_check_q8q15,
         b.cshprq,b.cshoq,b.ajexq,b.ibq,b.ibcomq,b.curcdq,b.prccq,b.pxdate,b.px_abs,b.price_crsp,b.px_comp,
         b.cfac_px,b.cfac_sp,b.cfac_comp,b.cfac_act,b.fac_f,b.fac_g,b.fac_a,
         b.act_u,b.act_a,b.cur_act,b.cur_act_a,b.anndats,b.actdats,b.rdq_gap,
         b.eps_gaap,b.eps_gaap_q8q61,b.eps_gaap_q25q15,b.eps_gaap_q8q15,
         b.est_px,b.act_px,b.fe_gaap,b.fe_gaap_q8q61,b.fe_gaap_q25q15,b.fe_gaap_q8q15,b.fe_street,
         b.fe_gaap_adj,b.fe_street_adj,b.fe_gaap_q,b.fe_street_q,b.rat_est,b.rat_act,b.rat_a_f,b.rat_gap,
         b.actc8,b.acta_c8,b.ccy_ok
  from work.ev0 as e inner join work.m0 as b
    on e.gvkey=b.gvkey and e.datadate=b.datadate and e.permno=b.permno;

  create table work.prev_td as
  select e.gvkey,e.datadate,min(d.date) as ptd format=date9.
  from work.evid as e inner join work.cal as d
    on d.date>=e.prdq and d.date<=e.prdq+10
  group by e.gvkey,e.datadate;

  create table work.curr_td as
  select e.gvkey,e.datadate,min(d.date) as ctd format=date9.
  from work.evid as e inner join work.cal as d
    on d.date>=e.rdq and d.date<=e.rdq+10
  group by e.gvkey,e.datadate;

  create table work.bound as
  select e.*,p.ptd,c.ctd,dp.market_day as psess,dc.market_day as csess,
         case when not missing(p.ptd) then (p.ptd ne e.prdq) else . end as p_nontrade,
         case when not missing(c.ctd) then (c.ctd ne e.rdq) else . end as c_nontrade
  from work.evid as e
  left join work.prev_td as p on e.gvkey=p.gvkey and e.datadate=p.datadate
  left join work.curr_td as c on e.gvkey=c.gvkey and e.datadate=c.datadate
  left join work.cal as dp on p.ptd=dp.date
  left join work.cal as dc on c.ctd=dc.date;

  create table work.wins as
  select b.*,ds.date as retdate,ds.ret,ds.is_common,ds.market_day
  from work.bound as b left join work.daily as ds
    on b.permno=ds.permno and ds.market_day between b.psess+2 and b.csess+1;

  create table work.wday_n as
  select gvkey,datadate,market_day,count(*) as nrow
  from work.wins
  where not missing(market_day)
  group by gvkey,datadate,market_day;

  create table work.wins_u as
  select w.* from work.wins as w inner join work.wday_n as n
    on w.gvkey=n.gvkey and w.datadate=n.datadate and w.market_day=n.market_day
  where n.nrow=1;

  create table work.rets as
  select gvkey,datadate,count(retdate) as n_days,
         sum(not missing(ret)) as n_ret,
         sum(ret=-1) as n_m1,
         sum(ret< -1) as n_bad,
         sum(is_common=1) as n_common,
         min(retdate) as ret_start format=date9.,max(retdate) as ret_end format=date9.,
         sum(case when not missing(ret) and ret> -1 then log(1+ret) else 0 end) as log_sum
  from work.wins_u group by gvkey,datadate;

  select count(*) as event_day_keys,
         sum(nrow>1) as repeated_event_days,
         sum(case when nrow>1 then nrow-1 else 0 end) as extra_event_day_rows,
         max(nrow) as max_rows_per_event_day
  from work.wday_n;

  create table work.out0 as
  select b.*,r.n_days,r.n_ret,r.n_m1,r.n_bad,r.n_common,r.ret_start,r.ret_end,r.log_sum,
         case when b.psess>0 and b.csess>0 then b.csess-b.psess else . end as expected_days
  from work.bound as b left join work.rets as r
    on b.gvkey=r.gvkey and b.datadate=r.datadate;
quit;

data out.gaap_street_quarters;
  set work.out0;
  yr=year(datadate);
  post92=(yr>=1992);
  post92_f=(fyearq>=1992);
  if n_bad=0 and n_ret=n_days and n_common=n_days and n_days=expected_days and n_days>0 then do;
    if n_m1>0 then ret_bh=-1;
    else ret_bh=exp(log_sum)-1;
  end;
  ret_days=n_days;
  base_ok=(yr>=1985 and yr<=1997 and ccy_ok=1 and actc8=1 and not missing(ret_bh)
    and not missing(fe_street) and not missing(fe_gaap) and not missing(post92));
  lower_ok=(base_ok=1 and yr>=1986);
  form_ok=(base_ok=1 and not missing(fe_gaap_q8q61) and not missing(fe_gaap_q25q15)
    and not missing(fe_gaap_q8q15));
  variant_ok=(base_ok=1 and not missing(fe_street_q) and not missing(fe_gaap_q)
    and acta_c8=1 and not missing(fe_street_adj) and not missing(fe_gaap_adj)
    and not missing(post92_f) and not missing(rat_gap));
  keep gvkey datadate fyearq fqtr yr permno ticker rdq prdq pdate statpers fpedats anndats actdats
       ret_start ret_end ret_days n_days n_ret n_m1 n_bad n_common expected_days p_nontrade c_nontrade
       price_crsp px_comp pxdate eps_g eps_g_q8q61 eps_g_q25q15 eps_g_q8q15 epspxq
       ibq ibcomq cshprq cshoq ajexq eps_check eps_check_div eps_check_mul
       eps_check_q8q61 eps_check_q25q15 eps_check_q8q15
       est_u est_a act_u act_a actc8 acta_c8 eps_gaap eps_gaap_q8q61 eps_gaap_q25q15 eps_gaap_q8q15 est_px act_px
       fe_street fe_gaap fe_gaap_q8q61 fe_gaap_q25q15 fe_gaap_q8q15 fe_street_adj fe_gaap_adj fe_street_q fe_gaap_q
       rat_est rat_act rat_a_f rat_gap fac_f fac_g fac_a cfac_act cfac_sp cfac_comp
       cur_u cur_a cur_act cur_act_a curcdq ccy_ok
       post92 post92_f ret_bh base_ok lower_ok variant_ok form_ok;
run;

title 'Final model candidate and eligibility counts by fiscal-period year';
proc sql;
  select yr,count(*) as candidates,
         sum(base_ok=1) as baseline_complete,
         sum(lower_ok=1) as lower_bound_1986,
         sum(variant_ok=1) as common_variant,
         sum(form_ok=1) as common_gaap_definitions,
         sum(not missing(ret_bh)) as full_returns,
         sum(not missing(price_crsp) and price_crsp>0) as daily_price,
         sum(not missing(fe_street)) as street_error,
         sum(not missing(fe_gaap)) as gaap_error,
         sum(not missing(cfac_act)) as actual_factor
  from out.gaap_street_quarters group by yr order by yr;
quit;

title 'Final baseline outcome window lengths and RDQ calendar mapping';
proc means data=out.gaap_street_quarters n mean median p5 p95 min max;
  where base_ok=1;
  var ret_days;
run;
proc sql;
  select count(*) as baseline_n,
         sum(year(datadate)=1985) as observations_1985,
         sum(p_nontrade=1) as prior_rdq_nontrading,
         sum(c_nontrade=1) as current_rdq_nontrading,
         sum(n_m1>0) as windows_with_minus_one,
         sum(n_bad>0) as windows_ret_below_m1,
         min(ret_days) as min_days,max(ret_days) as max_days
  from out.gaap_street_quarters where base_ok=1;
quit;

title 'Final model variable distributions';
proc means data=out.gaap_street_quarters n mean median p5 p95 min max;
  where base_ok=1;
  var ret_bh fe_street fe_gaap price_crsp eps_g epspxq rat_gap;
run;

title 'I/B/E/S adjusted-to-unadjusted ratios and A-date share-basis consistency';
proc means data=out.gaap_street_quarters n median p5 p95 min max;
  where variant_ok=1;
  var rat_est rat_act fac_a rat_a_f rat_gap;
run;
proc sql;
  select count(*) as common_variant_n,
         sum(rat_gap<1e-6) as exact_factor_matches,
         sum(rat_gap>=1e-6) as factor_mismatches,
         sum(rat_est ne 1) as nonunit_forecast_ratio,
         sum(rat_act ne 1) as nonunit_actual_ratio
  from out.gaap_street_quarters where variant_ok=1;
quit;

title 'CRSP relative factors and I/B/E/S split guidance';
proc sql;
  create table work.spg as
  select b.gvkey,b.datadate,count(s.spdates) as split_events,
         sum(not missing(s.split_fac) and abs((b.fac_a/b.fac_f)-s.split_fac)<1e-6) as factor_same,
         sum(not missing(s.split_fac) and abs((b.fac_a/b.fac_f)-1/s.split_fac)<1e-6) as factor_inverse
  from out.gaap_street_quarters as b left join ibsg.split_guidance as s
    on b.ticker=s.ticker and s.usfirm=1 and s.spdates>b.statpers and s.spdates<=b.actdats
   and not missing(s.split_fac) and s.split_fac ne 0
  where b.base_ok=1 group by b.gvkey,b.datadate;
  select sum(split_events>0) as events_with_split_guidance,
         sum(factor_same>0) as relative_factor_matches,
         sum(factor_inverse>0) as relative_factor_inverse
  from work.spg;
quit;

title 'Compustat GAAP formulas compared with reported basic EPS';
proc means data=out.gaap_street_quarters n median p95 max;
  where base_ok=1;
  var eps_check eps_check_div eps_check_mul eps_check_q8q61 eps_check_q25q15 eps_check_q8q15;
run;

title 'Compustat GAAP formula checks for nonunit split adjustment factors';
proc means data=out.gaap_street_quarters n median p95 max;
  where base_ok=1 and not missing(ajexq) and ajexq ne 1;
  var eps_check eps_check_div eps_check_mul eps_check_q8q61 eps_check_q25q15 eps_check_q8q15;
run;

title;
