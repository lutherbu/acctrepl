options nodate nonumber nocenter linesize=160 errorabend cpucount=2;

%let root=%sysget(ACCTREPL_SAS_ROOT);

data _null_;
  length f $2048 r $2048;
  r=strip(sysget('ACCTREPL_SAS_ROOT'));
  if missing(r) then do;
    put 'BINDING_CHECK_FAILED root';
    abort abend 3;
  end;
  if not fileexist(cats(r,'/comp/d_na/funda.sas7bdat')) or
     not fileexist(strip(sysget('ACCTREPL_INPUT_1'))) or
     index(strip(sysget('ACCTREPL_INPUT_1')),'/comp/d_na/funda.sas7bdat')=0 then do;
    put 'BINDING_CHECK_FAILED input_comp_funda';
    abort abend 3;
  end;
  if not fileexist(cats(r,'/crsp/a_stock/dsf.sas7bdat')) or
     not fileexist(strip(sysget('ACCTREPL_INPUT_2'))) or
     index(strip(sysget('ACCTREPL_INPUT_2')),'/crsp/a_stock/dsf.sas7bdat')=0 then do;
    put 'BINDING_CHECK_FAILED input_crsp_dsf';
    abort abend 3;
  end;
  if not fileexist(cats(r,'/crsp/a_stock/dsi.sas7bdat')) or
     not fileexist(strip(sysget('ACCTREPL_INPUT_3'))) or
     index(strip(sysget('ACCTREPL_INPUT_3')),'/crsp/a_stock/dsi.sas7bdat')=0 then do;
    put 'BINDING_CHECK_FAILED input_crsp_dsi';
    abort abend 3;
  end;
  if not fileexist(cats(r,'/crsp/a_stock/msf.sas7bdat')) or
     not fileexist(strip(sysget('ACCTREPL_INPUT_4'))) or
     index(strip(sysget('ACCTREPL_INPUT_4')),'/crsp/a_stock/msf.sas7bdat')=0 then do;
    put 'BINDING_CHECK_FAILED input_crsp_msf';
    abort abend 3;
  end;
  if not fileexist(cats(r,'/crsp/a_ccm/ccmxpf_linktable.sas7bdat')) or
     not fileexist(strip(sysget('ACCTREPL_INPUT_5'))) or
     index(strip(sysget('ACCTREPL_INPUT_5')),'/crsp/a_ccm/ccmxpf_linktable.sas7bdat')=0 then do;
    put 'BINDING_CHECK_FAILED input_crsp_linktable';
    abort abend 3;
  end;
  if not fileexist(cats(r,'/crsp/a_stock/dsenames.sas7bdat')) or
     not fileexist(strip(sysget('ACCTREPL_INPUT_6'))) or
     index(strip(sysget('ACCTREPL_INPUT_6')),'/crsp/a_stock/dsenames.sas7bdat')=0 then do;
    put 'BINDING_CHECK_FAILED input_crsp_dsenames';
    abort abend 3;
  end;
run;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname out "data";

data ann0;
  set comp.funda(keep=gvkey datadate fyear indfmt datafmt consol popsrc curcd
      ni ib at ceq act che lct dlc dltt dp txp revt ppegt sich prcc_f csho ajex
      where=(fyear>=1959 and fyear<=2008 and indfmt='INDL' and datafmt='STD'
             and consol='C' and popsrc='D'));
  if missing(gvkey) or missing(datadate) or missing(fyear) then delete;
  curcd=upcase(strip(curcd));
  endmon=intck('month','01jan1949'd,datadate);
  if prcc_f>0 and csho>0 then do;
    mv_comp=prcc_f*csho;
    if ajex>0 then mv_comp_ajex=(prcc_f/ajex)*(csho*ajex);
  end;
  format datadate date9.;
run;

proc sql;
  create table anndup as
  select a.gvkey,a.fyear,count(*) as nrow
  from ann0 as a
  group by a.gvkey,a.fyear;
  select count(*) as repeated_gvkey_fyear,coalesce(sum(a.nrow),0) as repeated_rows
  from anndup as a
  where a.nrow>1;
  create table ann as
  select a.gvkey,a.datadate,a.fyear,a.curcd,a.ni,a.ib,a.at,a.ceq,a.act,a.che,a.lct,
         a.dlc,a.dltt,a.dp,a.txp,a.revt,a.ppegt,a.sich,a.prcc_f,a.csho,a.ajex,
         a.endmon,a.mv_comp,a.mv_comp_ajex
  from ann0 as a inner join anndup as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear
  where b.nrow=1;
  select a.fyear,count(*) as annual_keys,sum(a.curcd='USD') as usd_rows,
         sum(a.at>0 and a.ceq>0) as positive_assets_equity
  from ann as a
  group by a.fyear
  having a.fyear<=1968 or a.fyear>=2004
  order by a.fyear;
quit;

data links;
  set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
  if lpermno<=0 or missing(gvkey) then delete;
  if linkprim not in ('P','C') or linktype not in ('LC','LU') then delete;
  if linkprim='P' and linktype='LC' then linkrank=1;
  else if linkprim='P' and linktype='LU' then linkrank=2;
  else if linkprim='C' and linktype='LC' then linkrank=3;
  else if linkprim='C' and linktype='LU' then linkrank=4;
run;

data msf0;
  set crsp.msf(keep=PERMNO DATE VOL SHROUT PRC RET CFACPR CFACSHR
      where=(DATE>='01jan1957'd and DATE<='31dec2009'd));
  permno=PERMNO;
  mdate=DATE;
  ret=RET;
  vol=VOL;
  shrout=SHROUT;
  price=abs(PRC);
  cfacpr=CFACPR;
  cfacshr=CFACSHR;
  month_id=intck('month','01jan1949'd,mdate);
  if not missing(price) and shrout>0 then mv_month=price*shrout/1000;
  if not missing(vol) and shrout>0 then turn=vol/(10*shrout);
  format mdate date9.;
  keep permno mdate month_id ret vol shrout price cfacpr cfacshr mv_month turn;
run;

proc sql;
  create table msfdup as
  select a.permno,a.mdate,count(*) as nrow
  from msf0 as a
  group by a.permno,a.mdate;
  select count(*) as repeated_permno_month,sum(a.nrow) as repeated_rows
  from msfdup as a where a.nrow>1;
quit;

proc sort data=msf0;
  by permno mdate;
run;

proc sort data=msfdup;
  by permno mdate;
run;

data msf1;
  merge msf0(in=a) msfdup(keep=permno mdate nrow);
  by permno mdate;
  if a and nrow=1;
run;

proc sql;
  create table mcan as
  select distinct l.gvkey,m.month_id,m.mdate,m.permno,m.ret,m.vol,m.shrout,
         m.price,m.mv_month,m.turn,l.linkrank
  from msf1 as m inner join links as l
    on m.permno=l.lpermno
   and (missing(l.linkdt) or l.linkdt<=m.mdate)
   and (missing(l.linkenddt) or l.linkenddt>=m.mdate);
  create table mbest as
  select a.gvkey,a.month_id,min(a.linkrank) as best_rank
  from mcan as a
  group by a.gvkey,a.month_id;
  create table mcount as
  select a.gvkey,a.month_id,count(distinct a.permno) as nperm
  from mcan as a inner join mbest as b
    on a.gvkey=b.gvkey and a.month_id=b.month_id and a.linkrank=b.best_rank
  group by a.gvkey,a.month_id;
  select sum(a.nperm>1) as ambiguous_gvkey_months
  from mcount as a;
  create table mfirm as
  select distinct a.gvkey,a.month_id,a.mdate,a.permno,a.ret,a.vol,a.shrout,
         a.price,a.mv_month,a.turn
  from mcan as a inner join mbest as b
    on a.gvkey=b.gvkey and a.month_id=b.month_id and a.linkrank=b.best_rank
  inner join mcount as c
    on a.gvkey=c.gvkey and a.month_id=c.month_id
  where c.nperm=1;
  create table annlag as
  select a.gvkey,a.datadate,a.fyear,a.curcd,a.ni,a.ib,a.at,a.ceq,a.act,a.che,a.lct,
         a.dlc,a.dltt,a.dp,a.txp,a.revt,a.ppegt,a.sich,a.prcc_f,a.csho,a.ajex,
         a.endmon,a.mv_comp,a.mv_comp_ajex,
         b.datadate as prevdate,b.fyear as prevyear,b.curcd as curcd0,
         b.ni as ni0,b.ib as ib0,b.at as at0,b.ceq as ceq0,b.act as act0,
         b.che as che0,b.lct as lct0,b.dlc as dlc0,b.dltt as dltt0,
         b.dp as dp0,b.txp as txp0,b.revt as revt0,b.ppegt as ppegt0,
         b.prcc_f as prcc_f0,b.csho as csho0,b.mv_comp as mv_comp0,
         b.mv_comp_ajex as mv_comp_ajex0,b.endmon as endmon0
  from ann as a left join ann as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear+1;
  create table amret0 as
  select a.gvkey,a.fyear,
         count(distinct case when m.month_id>=a.endmon-11 and m.month_id<=a.endmon
                              and not missing(m.ret) and m.ret>=-1 then m.month_id else . end) as nret,
         sum(case when m.month_id>=a.endmon-11 and m.month_id<=a.endmon
                  and not missing(m.ret) and m.ret>-1 then log(1+m.ret) else . end) as logret,
         sum(case when m.month_id>=a.endmon-11 and m.month_id<=a.endmon
                  and not missing(m.ret) and m.ret=-1 then 1 else 0 end) as nret_m1,
         count(distinct case when m.month_id>=a.endmon-11 and m.month_id<=a.endmon
                              and not missing(m.turn) then m.month_id else . end) as ntur,
         sum(case when m.month_id>=a.endmon-11 and m.month_id<=a.endmon
                  then m.turn else . end) as sumtur,
         count(distinct case when m.month_id>=a.endmon-23 and m.month_id<=a.endmon-12
                              and not missing(m.turn) then m.month_id else . end) as ntur0,
         sum(case when m.month_id>=a.endmon-23 and m.month_id<=a.endmon-12
                  then m.turn else . end) as sumtur0
  from ann as a left join mfirm as m
    on a.gvkey=m.gvkey and m.month_id>=a.endmon-23 and m.month_id<=a.endmon
  group by a.gvkey,a.fyear;
  create table amret as
  select a.gvkey,a.fyear,a.nret,a.logret,a.nret_m1,a.ntur,a.sumtur,a.ntur0,a.sumtur0,
         a2.endmon
  from amret0 as a inner join ann as a2
    on a.gvkey=a2.gvkey and a.fyear=a2.fyear;
quit;

data amret;
  set amret;
  if nret=12 then do;
    if nret_m1>0 then r_month=-1;
    else r_month=exp(logret)-1;
  end;
  if ntur=12 then turnbar=sumtur/12;
  if ntur0=12 then turnbar0=sumtur0/12;
  if not missing(turnbar) and not missing(turnbar0) then dturn=turnbar-turnbar0;
run;

data dsf0;
  set crsp.dsf(keep=PERMNO DATE RET PRC SHROUT CFACPR CFACSHR
      where=(DATE>='01jan1957'd and DATE<='31dec2009'd));
  permno=PERMNO;
  ddate=DATE;
  ret=RET;
  price=abs(PRC);
  shrout=SHROUT;
  cfacpr=CFACPR;
  cfacshr=CFACSHR;
  week_end=intnx('week',ddate,0,'end');
  week_id=intck('week','01jan1960'd,week_end);
  format ddate week_end date9.;
  keep permno ddate ret price shrout cfacpr cfacshr week_end week_id;
run;

proc sql;
  create table dsfdup as
  select a.permno,a.ddate,count(*) as nrow
  from dsf0 as a
  group by a.permno,a.ddate;
  select count(*) as repeated_permno_day,sum(a.nrow) as repeated_rows
  from dsfdup as a where a.nrow>1;
quit;

proc sort data=dsf0;
  by permno ddate;
run;

proc sort data=dsfdup;
  by permno ddate;
run;

data dsf1;
  merge dsf0(in=a) dsfdup(keep=permno ddate nrow);
  by permno ddate;
  if a and nrow=1;
run;

data annretperiod;
  set ann;
  retstart=intnx('month',datadate,-12,'same');
  format retstart date9.;
  keep gvkey fyear datadate retstart;
run;

proc sql;
  create table annretcan as
  select distinct a.gvkey,a.fyear,d.ddate,d.permno,d.ret,l.linkrank
  from annretperiod as a inner join links as l
    on a.gvkey=l.gvkey and l.lpermno>0
  inner join dsf1 as d
    on d.permno=l.lpermno and d.ddate>a.retstart and d.ddate<=a.datadate
   and (missing(l.linkdt) or l.linkdt<=d.ddate)
   and (missing(l.linkenddt) or l.linkenddt>=d.ddate);
  create table annretbest as
  select a.gvkey,a.fyear,a.ddate,min(a.linkrank) as best_rank
  from annretcan as a
  group by a.gvkey,a.fyear,a.ddate;
  create table annretcount as
  select a.gvkey,a.fyear,a.ddate,count(distinct a.permno) as nperm
  from annretcan as a inner join annretbest as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.ddate=b.ddate
   and a.linkrank=b.best_rank
  group by a.gvkey,a.fyear,a.ddate;
  create table annretdaily as
  select distinct a.gvkey,a.fyear,a.ddate,a.ret
  from annretcan as a inner join annretbest as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.ddate=b.ddate
   and a.linkrank=b.best_rank
  inner join annretcount as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear and a.ddate=c.ddate
  where c.nperm=1;
  create table annret0 as
  select a.gvkey,a.fyear,
         count(distinct case when not missing(d.ret) and d.ret>=-1 then d.ddate else . end) as ndret,
         sum(case when not missing(d.ret) and d.ret>-1 then log(1+d.ret) else . end) as logret,
         sum(case when not missing(d.ret) and d.ret=-1 then 1 else 0 end) as ndret_m1,
         count(distinct d.ddate) as daily_dates
  from annretperiod as a left join annretdaily as d
    on a.gvkey=d.gvkey and a.fyear=d.fyear
  group by a.gvkey,a.fyear;
quit;

data annret;
  set annret0;
  if ndret>0 then do;
    if ndret_m1>0 then r_year=-1;
    else r_year=exp(logret)-1;
  end;
run;

proc sort data=dsf1;
  by permno week_id ddate;
run;

data wkperm;
  set dsf1;
  by permno week_id ddate;
  retain prodret badret daycount;
  if first.week_id then do;
    prodret=1;
    badret=0;
    daycount=0;
  end;
  daycount+1;
  if missing(ret) then badret=1;
  else prodret=prodret*(1+ret);
  if last.week_id then do;
    stockret=.;
    if daycount>0 and badret=0 then stockret=prodret-1;
    weekdate=ddate;
    output;
  end;
  keep permno week_id week_end weekdate stockret daycount badret;
  format weekdate week_end date9.;
run;

proc sort data=crsp.dsi(keep=DATE vwretd
    where=(DATE>='01jan1957'd and DATE<='30sep2009'd)) out=dsi0;
  by DATE;
run;

data dsi0;
  set dsi0;
  ddate=DATE;
  week_end=intnx('week',ddate,0,'end');
  week_id=intck('week','01jan1960'd,week_end);
  mret=vwretd;
  format ddate week_end date9.;
  keep ddate week_end week_id mret;
run;

proc sort data=dsi0;
  by week_id ddate;
run;

data mktwk0;
  set dsi0;
  by week_id ddate;
  retain prodm badm nday;
  if first.week_id then do;
    prodm=1;
    badm=0;
    nday=0;
  end;
  nday+1;
  if missing(mret) then badm=1;
  else prodm=prodm*(1+mret);
  if last.week_id then do;
    marketret=.;
    if nday>0 and badm=0 then marketret=prodm-1;
    output;
  end;
  keep week_id week_end marketret nday badm;
  format week_end date9.;
run;

proc sql;
  select count(*) as market_weeks,count(distinct a.week_id) as distinct_weeks,
         sum(missing(a.marketret)) as missing_week_returns
  from mktwk0 as a;
  create table mktx as
  select a.week_id,a.week_end,a.marketret,
         b.marketret as m_l2,c.marketret as m_l1,d.marketret as m_0,
         e.marketret as m_f1,f.marketret as m_f2
  from mktwk0 as a
  left join mktwk0 as b on b.week_id=a.week_id-2
  left join mktwk0 as c on c.week_id=a.week_id-1
  left join mktwk0 as d on d.week_id=a.week_id
  left join mktwk0 as e on e.week_id=a.week_id+1
  left join mktwk0 as f on f.week_id=a.week_id+2;
  create table wcan as
  select distinct l.gvkey,w.week_id,w.week_end,w.weekdate,w.stockret,
         x.m_l2,x.m_l1,x.m_0,x.m_f1,x.m_f2,l.lpermno as permno,l.linkrank
  from wkperm as w inner join mktx as x
    on w.week_id=x.week_id
  inner join links as l
    on w.permno=l.lpermno
   and (missing(l.linkdt) or l.linkdt<=w.weekdate)
   and (missing(l.linkenddt) or l.linkenddt>=w.weekdate);
  create table wbest as
  select a.gvkey,a.week_id,min(a.linkrank) as best_rank
  from wcan as a
  group by a.gvkey,a.week_id;
  create table wcount as
  select a.gvkey,a.week_id,count(distinct a.permno) as nperm
  from wcan as a inner join wbest as b
    on a.gvkey=b.gvkey and a.week_id=b.week_id and a.linkrank=b.best_rank
  group by a.gvkey,a.week_id;
  select sum(a.nperm>1) as ambiguous_gvkey_week
  from wcount as a;
  create table wfirm as
  select distinct a.gvkey,a.week_id,a.week_end,a.weekdate,a.stockret,
         a.m_l2,a.m_l1,a.m_0,a.m_f1,a.m_f2
  from wcan as a inner join wbest as b
    on a.gvkey=b.gvkey and a.week_id=b.week_id and a.linkrank=b.best_rank
  inner join wcount as c
    on a.gvkey=c.gvkey and a.week_id=c.week_id
  where c.nperm=1;
quit;

proc sql;
  create table fye_can as
  select distinct a.gvkey,a.fyear,a.datadate,d.ddate,d.permno,d.price,d.shrout,
         d.cfacpr,d.cfacshr,l.linkrank
  from ann as a inner join links as l
    on a.gvkey=l.gvkey and l.lpermno>0
  inner join dsf1 as d
    on d.permno=l.lpermno and d.ddate<=a.datadate
   and intck('month',d.ddate,a.datadate)=0
   and (missing(l.linkdt) or l.linkdt<=d.ddate)
   and (missing(l.linkenddt) or l.linkenddt>=d.ddate);
  create table fyerank as
  select a.gvkey,a.fyear,min(a.linkrank) as best_rank
  from fye_can as a
  group by a.gvkey,a.fyear;
  create table fyebest0 as
  select a.gvkey,a.fyear,b.best_rank,max(a.ddate) as price_date format=date9.
  from fye_can as a inner join fyerank as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.linkrank=b.best_rank
  group by a.gvkey,a.fyear,b.best_rank;
  create table fyecount as
  select a.gvkey,a.fyear,count(distinct a.permno) as nperm
  from fye_can as a inner join fyebest0 as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.linkrank=b.best_rank and a.ddate=b.price_date
  group by a.gvkey,a.fyear;
  create table fye_px as
  select distinct a.gvkey,a.fyear,a.datadate,a.ddate as price_date format=date9.,
         a.permno,a.price,a.shrout,a.cfacpr,a.cfacshr,
         case when not missing(a.price) and a.shrout>0 then a.price*a.shrout/1000 else . end as mv_crsp
  from fye_can as a inner join fyebest0 as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.linkrank=b.best_rank and a.ddate=b.price_date
  inner join fyecount as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear
  where c.nperm=1;
  select count(*) as dated_fiscal_close_keys,
         sum(a.price>1) as price_above_one,
         sum(not missing(a.cfacpr) and not missing(a.cfacshr)) as factor_support
  from fye_px as a;
quit;

proc sql;
  create table siccan as
  select distinct a.gvkey,a.fyear,n.siccd,l.lpermno as permno,l.linkrank
  from ann as a inner join links as l
    on a.gvkey=l.gvkey and l.lpermno>0
   and (missing(l.linkdt) or l.linkdt<=a.datadate)
   and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  inner join crsp.dsenames as n
    on l.lpermno=n.PERMNO and n.NAMEDT<=a.datadate
   and (missing(n.NAMEENDT) or n.NAMEENDT>=a.datadate)
  where missing(a.sich) and n.siccd>0;
  create table sicrank as
  select a.gvkey,a.fyear,min(a.linkrank) as best_rank
  from siccan as a
  group by a.gvkey,a.fyear;
  create table siccount as
  select a.gvkey,a.fyear,count(distinct a.permno) as nperm,
         count(distinct a.siccd) as nsic
  from siccan as a inner join sicrank as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.linkrank=b.best_rank
  group by a.gvkey,a.fyear;
  create table sicone as
  select distinct a.gvkey,a.fyear,a.siccd
  from siccan as a inner join sicrank as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear and a.linkrank=b.best_rank
  inner join siccount as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear
  where c.nperm=1 and c.nsic=1;
quit;

proc sort data=annlag;
  by gvkey fyear;
run;

proc sort data=fye_px;
  by gvkey fyear;
run;

data riskwin;
  merge annlag(in=a) fye_px(keep=gvkey fyear price_date permno price shrout mv_crsp
       rename=(price_date=fye_price_date permno=fye_permno price=fye_price
               shrout=fye_shrout mv_crsp=mv_crsp));
  by gvkey fyear;
  if a;
  if not missing(datadate) then do;
    end3=intnx('month',datadate,3,'same');
    start3=intnx('month',end3,-12,'same');
    e3=intnx('week',end3,0,'end');
    if e3>end3 then e3=intnx('week',end3,-1,'end');
    s3=intnx('week',start3,0,'end');
    if s3<=start3 then s3=intnx('week',start3,1,'end');
    endwk3=intck('week','01jan1960'd,e3);
    startwk3=intck('week','01jan1960'd,s3);
    startwk52=endwk3-51;
    end_fy=datadate;
    start_fy=prevdate;
    if not missing(start_fy) then do;
      ef=intnx('week',end_fy,0,'end');
      if ef>end_fy then ef=intnx('week',end_fy,-1,'end');
      sf=intnx('week',start_fy,0,'end');
      if sf<=start_fy then sf=intnx('week',start_fy,1,'end');
      endwkfy=intck('week','01jan1960'd,ef);
      startwkfy=intck('week','01jan1960'd,sf);
    end;
  end;
  format start3 end3 start_fy end_fy date9.;
  keep gvkey fyear datadate prevdate end3 start3 start_fy end_fy
       startwk3 endwk3 startwk52 endwk3 startwkfy endwkfy;
run;

data riskperiod;
  set riskwin;
  if not missing(startwk3) and startwk3<=endwk3 then do;
    wintype=1;
    firstwk=startwk3;
    lastwk=endwk3;
    output;
    wintype=3;
    firstwk=startwk52;
    lastwk=endwk3;
    output;
  end;
  if not missing(startwkfy) and startwkfy<=endwkfy then do;
    wintype=2;
    firstwk=startwkfy;
    lastwk=endwkfy;
    output;
  end;
  keep gvkey fyear wintype firstwk lastwk;
run;

data winweek;
  set riskperiod;
  do week_id=firstwk to lastwk;
    output;
  end;
  keep gvkey fyear wintype week_id;
run;

proc sql;
  create table riskraw as
  select a.wintype,a.gvkey,a.fyear,a.week_id,b.week_end,b.weekdate,b.stockret,
         b.m_l2,b.m_l1,b.m_0,b.m_f1,b.m_f2
  from winweek as a inner join wfirm as b
    on a.gvkey=b.gvkey and a.week_id=b.week_id
  where nmiss(b.stockret,b.m_l2,b.m_l1,b.m_0,b.m_f1,b.m_f2)=0;
  create table riskn as
  select a.wintype,a.gvkey,a.fyear,count(*) as nreg
  from riskraw as a
  group by a.wintype,a.gvkey,a.fyear;
  select a.wintype,a.fyear,count(*) as firmyears,
         sum(a.nreg>=26) as at_least_26,
         min(a.nreg) as min_weeks,max(a.nreg) as max_weeks
  from riskn as a
  where a.fyear<=1968 or a.fyear>=2004
  group by a.wintype,a.fyear
  order by a.wintype,a.fyear;
quit;

proc sql;
  create table riskreg as
  select a.wintype,a.gvkey,a.fyear,a.week_id,a.week_end,a.weekdate,a.stockret,
         a.m_l2,a.m_l1,a.m_0,a.m_f1,a.m_f2
  from riskraw as a inner join riskn as b
    on a.wintype=b.wintype and a.gvkey=b.gvkey and a.fyear=b.fyear
  where b.nreg>=26;
quit;

proc sort data=riskreg;
  by wintype gvkey fyear week_id;
run;

proc reg data=riskreg outest=riskcoef noprint edf;
  by wintype gvkey fyear;
  model stockret=m_l2 m_l1 m_0 m_f1 m_f2;
  output out=riskres r=eps;
run;
quit;

data riskcoef0;
  set riskcoef;
  if _TYPE_='PARMS';
  param_ok=(nmiss(Intercept,m_l2,m_l1,m_0,m_f1,m_f2)=0 and _P_=6 and _EDF_>0);
  keep wintype gvkey fyear param_ok _P_ _EDF_;
run;

proc sql;
  create table riskvalid as
  select a.wintype,a.gvkey,a.fyear,a.param_ok,b.nreg
  from riskcoef0 as a inner join riskn as b
    on a.wintype=b.wintype and a.gvkey=b.gvkey and a.fyear=b.fyear
  where a.param_ok=1 and b.nreg>=26;
  select a.wintype,count(*) as full_rank_fits,
         sum(a.nreg<26) as under_26
  from riskvalid as a group by a.wintype;
  create table wvals as
  select a.wintype,a.gvkey,a.fyear,a.week_id,a.eps,
         case when a.eps>-1 then log(1+a.eps) else . end as w,
         case when not missing(a.eps) and a.eps<=-1 then 1 else 0 end as badlog
  from riskres as a inner join riskvalid as b
    on a.wintype=b.wintype and a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;

data wvals;
  set wvals;
  if not missing(w) then do;
    w2=w*w;
    w3=w*w*w;
  end;
run;

proc sort data=wvals;
  by wintype gvkey fyear week_id;
run;

proc summary data=wvals nway;
  by wintype gvkey fyear;
  var w w2 w3 badlog;
  output out=riskstat0(drop=_TYPE_ _FREQ_)
    n(w)=nw mean(w)=meanw std(w)=sigma min(w)=minw
    sum(w2)=sumw2 sum(w3)=sumw3 sum(badlog)=badlog;
run;

proc sql;
  create table riskstat1 as
  select a.*,b.nreg
  from riskstat0 as a inner join riskvalid as b
    on a.wintype=b.wintype and a.gvkey=b.gvkey and a.fyear=b.fyear;
  select a.wintype,count(*) as fitted_groups,
         sum(a.nreg=a.nw+a.badlog) as exact_return_domain_match,
         sum(a.nreg ne a.nw+a.badlog) as residual_or_domain_mismatch,
         sum(a.badlog>0) as groups_with_invalid_log,
         sum(a.nw<26) as groups_below_26_valid_w
  from riskstat1 as a
  group by a.wintype;
quit;

data riskstat;
  set riskstat1;
  crash=.; ncskew=.; ret=.;
  if nw>=26 and not missing(sigma) and sigma>0 then do;
    ret=100*meanw;
    crash=0;
    if minw<=meanw-3.2*sigma then crash=1;
    if nw>2 and sumw2>0 then ncskew=-(nw*(nw-1)**1.5*sumw3)/((nw-1)*(nw-2)*(sumw2**1.5));
  end;
run;

proc sql;
  select a.wintype,a.fyear,count(*) as regression_groups,
         sum(a.nw>=26) as groups_with_26_w,
         sum(a.badlog>0) as groups_with_invalid_log,
         sum(missing(a.sigma) or a.sigma=0) as zero_or_missing_sd
  from riskstat as a
  where a.fyear<=1968 or a.fyear>=2004
  group by a.wintype,a.fyear
  order by a.wintype,a.fyear;
quit;

proc sql;
  create table riskwide as
  select a.gvkey,a.fyear,
         max(case when a.wintype=1 then a.nreg else . end) as nreg3,
         max(case when a.wintype=1 then a.nw else . end) as nw3,
         max(case when a.wintype=1 then a.crash else . end) as crash3,
         max(case when a.wintype=1 then a.ncskew else . end) as nc3,
         max(case when a.wintype=1 then a.sigma else . end) as sig3,
         max(case when a.wintype=1 then a.ret else . end) as ret3,
         max(case when a.wintype=2 then a.nreg else . end) as nregfy,
         max(case when a.wintype=2 then a.nw else . end) as nwfy,
         max(case when a.wintype=2 then a.crash else . end) as crashfy,
         max(case when a.wintype=2 then a.ncskew else . end) as ncfy,
         max(case when a.wintype=2 then a.sigma else . end) as sigfy,
         max(case when a.wintype=2 then a.ret else . end) as retfy,
         max(case when a.wintype=3 then a.nreg else . end) as nreg52,
         max(case when a.wintype=3 then a.nw else . end) as nw52,
         max(case when a.wintype=3 then a.crash else . end) as crash52,
         max(case when a.wintype=3 then a.ncskew else . end) as nc52,
         max(case when a.wintype=3 then a.sigma else . end) as sig52,
         max(case when a.wintype=3 then a.ret else . end) as ret52
  from riskstat as a
  group by a.gvkey,a.fyear;
quit;

proc sql;
  create table fyesic0 as
  select distinct a.gvkey,a.fyear,p.permno,p.price_date,n.SICCD
  from fye_px as p inner join ann as a
    on p.gvkey=a.gvkey and p.fyear=a.fyear
  left join crsp.dsenames as n
    on p.permno=n.PERMNO and n.NAMEDT<=p.price_date
   and (missing(n.NAMEENDT) or n.NAMEENDT>=p.price_date)
  where n.SICCD>0;
  create table fyesicn as
  select a.gvkey,a.fyear,count(distinct a.SICCD) as nsic
  from fyesic0 as a group by a.gvkey,a.fyear;
  create table fyesic as
  select distinct a.gvkey,a.fyear,a.SICCD as siccd
  from fyesic0 as a inner join fyesicn as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear
  where b.nsic=1;
  create table panel0 as
  select a.gvkey,a.datadate,a.fyear,a.curcd,a.ni,a.ib,a.at,a.ceq,a.act,a.che,a.lct,
         a.dlc,a.dltt,a.dp,a.txp,a.revt,a.ppegt,a.sich,a.prcc_f,a.csho,a.ajex,
         a.mv_comp,a.mv_comp_ajex,a.prevdate,a.curcd0,a.ni0,a.ib0,a.at0,a.ceq0,a.act0,a.che0,
         a.lct0,a.dlc0,a.dltt0,a.dp0,a.txp0,a.revt0,a.ppegt0,a.prcc_f0,a.csho0,
         a.mv_comp_ajex0,
         a.mv_comp0,a.endmon,a.endmon0,
         p.price_date as fye_price_date,p.permno as fye_permno,p.price as fye_price,
         p.shrout as fye_shrout,p.mv_crsp,p0.mv_crsp as mv_crsp0,
         a1.ib as ib1,a1.at as at1,a1.curcd as curcd1,
         q.r_year,q.ndret,r.nret as nret_month,r.r_month,r.ntur,r.turnbar,r.ntur0,r.turnbar0,r.dturn,
         w.nreg3,w.nw3,w.crash3,w.nc3,w.sig3,w.ret3,
         w.nregfy,w.nwfy,w.crashfy,w.ncfy,w.sigfy,w.retfy,
         w.nreg52,w.nw52,w.crash52,w.nc52,w.sig52,w.ret52,
         f.nreg3 as nreg1,f.nw3 as nw1,f.crash3 as crash1,f.nc3 as nc1,
         f.nregfy as nregfy1,f.nwfy as nwfy1,f.crashfy as crashfy1,f.ncfy as ncfy1,
         f.nreg52 as nreg521,f.nw52 as nw521,f.crash52 as crash521,f.nc52 as nc521,
         coalesce(a.sich,s.siccd) as sic_use
  from annlag as a
  left join fye_px as p on a.gvkey=p.gvkey and a.fyear=p.fyear
  left join fye_px as p0 on a.gvkey=p0.gvkey and p0.fyear=a.fyear-1
  left join ann as a1 on a.gvkey=a1.gvkey and a1.fyear=a.fyear+1
  left join annret as q on a.gvkey=q.gvkey and a.fyear=q.fyear
  left join amret as r on a.gvkey=r.gvkey and a.fyear=r.fyear
  left join riskwide as w on a.gvkey=w.gvkey and a.fyear=w.fyear
  left join riskwide as f on a.gvkey=f.gvkey and f.fyear=a.fyear+1
  left join fyesic as s on a.gvkey=s.gvkey and a.fyear=s.fyear;
quit;

data panel1;
  set panel0;
  if not missing(sic_use) and sic_use>=100 then sic2=floor(sic_use/100);
  util_fin=0;
  if (sic_use>=4900 and sic_use<=4999) or (sic_use>=6000 and sic_use<=6999) then util_fin=1;
  if ni ne . and mv_crsp0>0 and curcd='USD' and curcd0='USD' then x=ni/mv_crsp0;
  if ni ne . and mv_comp0>0 and curcd='USD' and curcd0='USD' then x_comp=ni/mv_comp0;
  if mv_crsp>0 and ceq>0 and curcd='USD' then mb=mv_crsp/ceq;
  if mv_comp>0 and ceq>0 and curcd='USD' then mb_comp=mv_comp/ceq;
  if at>0 and not missing(dltt) then lev=dltt/at;
  if at>0 then size=log(at);
  if mv_crsp0>0 and ceq0>0 and curcd0='USD' then do;
    mkv0=log(mv_crsp0);
    mb0=mv_crsp0/ceq0;
  end;
  if mv_comp0>0 and ceq0>0 and curcd0='USD' then do;
    mkv0_comp=log(mv_comp0);
    mb0_comp=mv_comp0/ceq0;
  end;
  if ceq0>0 and not missing(dltt0) and curcd0='USD' then lev0=dltt0/ceq0;
  if ceq0>0 and nmiss(dltt0,dlc0)=0 and curcd0='USD' then lev0_total=(dltt0+dlc0)/ceq0;
  if not missing(dturn) and nmiss(nc3,sig3,ret3)=0 then risk_t_ok=1;
  else risk_t_ok=0;
  if nmiss(act,che,lct,dlc,txp,at,act0,che0,lct0,dlc0,txp0,at0)=0
     and at>0 and at0>0 and curcd='USD' and curcd0='USD' then do;
    avgat=(at+at0)/2;
    tca_raw=(act-act0)-(che-che0)-(lct-lct0)+(dlc-dlc0)+(txp-txp0);
    tca=tca_raw/avgat;
  end;
  if nmiss(revt,revt0,at,at0)=0 and at>0 and at0>0 and curcd='USD' and curcd0='USD' then do;
    if missing(avgat) then avgat=(at+at0)/2;
    drev=(revt-revt0)/avgat;
  end;
  if not missing(ppegt) and not missing(avgat) and avgat>0 and curcd='USD' then gppe=ppegt/avgat;
  if nmiss(ib,dp,tca_raw,avgat)=0 and avgat>0 and curcd='USD' then do;
    ta_raw=tca_raw-dp;
    cfraw=(ib-ta_raw)/avgat;
  end;
  if not missing(r_year) then do;
    r=r_year;
    if r<0 then d=1;
    else d=0;
  end;
  if not missing(fye_price) and fye_price>1 then price_ok=1;
  else price_ok=0;
  fyear_window=(fyear>=1960 and fyear<=2008);
  if missing(sic_use) then sic_missing=1; else sic_missing=0;
run;

proc sql;
  create table cfmed as
  select a.fyear,a.sic2,median(a.cfraw) as cfmedian,
         count(*) as industry_n
  from panel1 as a
  where a.fyear>=1959 and a.fyear<=2008 and a.util_fin=0
    and a.sic2>0 and not missing(a.cfraw)
  group by a.fyear,a.sic2;
  create table panel2 as
  select a.*,b.cfmedian,b.industry_n,
         case when nmiss(a.cfraw,b.cfmedian)=0 then a.cfraw-b.cfmedian else . end as cf,
         case when nmiss(a.cfraw,b.cfmedian)=0 then (a.cfraw-b.cfmedian<0) else . end as dcf
  from panel1 as a left join cfmed as b
    on a.fyear=b.fyear and a.sic2=b.sic2;
  select a.fyear,count(*) as candidate_rows,
         sum(not missing(a.tca)) as tca_complete,
         sum(not missing(a.tca) and nmiss(a.drev,a.gppe,a.cf)=0) as accrual_model_complete,
         sum(a.util_fin=1) as fin_utility,
         sum(a.sic_missing=1) as industry_missing
  from panel2 as a
  where a.fyear<=1968 or a.fyear>=2004
  group by a.fyear
  order by a.fyear;
quit;

proc sort data=panel2 out=panel2s;
  by fyear;
run;

proc univariate data=panel2s noprint;
  by fyear;
  var x r mv_crsp mb lev;
  output out=cuts pctlpts=1 99
    pctlpre=x_ r_ mv_ mb_ lev_
    pctlname=p1 p99;
run;

proc sort data=cuts;
  by fyear;
run;

data trim0;
  merge panel2s(in=a) cuts;
  by fyear;
  if a;
  if missing(x) then txok=1;
  else txok=(nmiss(x_p1,x_p99)=0 and x>=x_p1 and x<=x_p99);
  if missing(r) then trok=1;
  else trok=(nmiss(r_p1,r_p99)=0 and r>=r_p1 and r<=r_p99);
  if missing(mv_crsp) then tmvok=1;
  else tmvok=(nmiss(mv_p1,mv_p99)=0 and mv_crsp>=mv_p1 and mv_crsp<=mv_p99);
  if missing(mb) then tmbok=1;
  else tmbok=(nmiss(mb_p1,mb_p99)=0 and mb>=mb_p1 and mb<=mb_p99);
  if missing(lev) then tlvok=1;
  else tlvok=(nmiss(lev_p1,lev_p99)=0 and lev>=lev_p1 and lev<=lev_p99);
  tail_ok=(txok and trok and tmvok and tmbok and tlvok);
  if fyear>=1964 and fyear<=2007 then do;
    screen_ok=(curcd='USD' and curcd0='USD' and at>0 and ceq>0 and price_ok=1
               and nregfy>=26 and nregfy ne . and tail_ok=1);
    if screen_ok then do;
      base_ok=1;
      if nmiss(x,r,crash1,nc1,dturn,nc3,sig3,ret3,size,mb,lev)=0 then basu_ok=1;
      else basu_ok=0;
      if basu_ok=1 and nmiss(x_comp,mb_comp)=0 then basu_mve_ok=1;
      else basu_mve_ok=0;
      if util_fin=0 and nmiss(tca,drev,gppe,cf,dcf,crash1,nc1,dturn,nc3,sig3,ret3,size,mb,lev)=0 then ball_ok=1;
      else ball_ok=0;
      if ball_ok=1 and not missing(mb_comp) then ball_mve_ok=1;
      else ball_mve_ok=0;
    end;
    else do;
      base_ok=0; basu_ok=0; basu_mve_ok=0; ball_ok=0; ball_mve_ok=0;
    end;
  end;
  else do;
    screen_ok=0; base_ok=0; basu_ok=0; basu_mve_ok=0; ball_ok=0; ball_mve_ok=0;
  end;
  if fyear>=1960 and fyear<=2007 then do;
    cs_full=(curcd='USD' and curcd0='USD' and at>0 and ceq>0 and price_ok=1
      and nregfy>=26 and nregfy ne . and tail_ok=1 and nmiss(x,r,mkv0,mb0,lev0)=0);
    cs_common=(cs_full and nmiss(x_comp,mkv0_comp,mb0_comp,lev0_total)=0);
  end;
  else do; cs_full=0; cs_common=0; end;
run;

data cspool;
  set trim0;
  if cs_full then do;
    csver=1; xfit=x; mfit=mkv0; bfit=mb0; lfit=lev0; output;
  end;
  if cs_common then do;
    csver=2; xfit=x; mfit=mkv0; bfit=mb0; lfit=lev0; output;
    csver=3; xfit=x; mfit=mkv0; bfit=mb0; lfit=lev0_total; output;
    csver=4; xfit=x_comp; mfit=mkv0_comp; bfit=mb0_comp; lfit=lev0; output;
  end;
run;

data cspool;
  set cspool;
  if nmiss(xfit,mfit,bfit,lfit,r)>0 then delete;
  d_fit=(r<0);
  dr=d_fit*r;
  r_mkv=r*mfit;
  r_mb=r*bfit;
  r_lev=r*lfit;
  dr_mkv=d_fit*r*mfit;
  dr_mb=d_fit*r*bfit;
  dr_lev=d_fit*r*lfit;
  d_mkv=d_fit*mfit;
  d_mb=d_fit*bfit;
  d_lev=d_fit*lfit;
  do targetyear=fyear to fyear+4;
    if targetyear>=1964 and targetyear<=2007 then output;
  end;
run;

proc sort data=cspool;
  by csver targetyear;
run;

proc sql;
  create table csyrs as
  select a.csver,a.targetyear,count(distinct a.fyear) as n_years,count(*) as nobs
  from cspool as a
  group by a.csver,a.targetyear;
  select a.csver,a.targetyear,a.n_years,a.nobs
  from csyrs as a
  where a.targetyear<=1968 or a.targetyear>=2004
  order by a.csver,a.targetyear;
quit;

proc reg data=cspool outest=cscoef noprint edf;
  by csver targetyear;
  model xfit=d_fit r dr r_mkv r_mb r_lev dr_mkv dr_mb dr_lev mfit bfit lfit d_mkv d_mb d_lev;
run;
quit;

data cscoef0;
  set cscoef;
  if _TYPE_='PARMS';
  coeff_ok=(nmiss(dr,dr_mkv,dr_mb,dr_lev)=0 and _P_=16 and _EDF_>0);
  keep csver targetyear dr dr_mkv dr_mb dr_lev coeff_ok _P_ _EDF_;
run;

proc sql;
  create table csok as
  select a.csver,a.targetyear,a.dr,a.dr_mkv,a.dr_mb,a.dr_lev,a._P_,a._EDF_
  from cscoef0 as a inner join csyrs as b
    on a.csver=b.csver and a.targetyear=b.targetyear
  where a.coeff_ok=1 and b.n_years=5;
  select a.csver,count(*) as supported_windows,
         min(a.targetyear) as first_window,max(a.targetyear) as last_window
  from csok as a group by a.csver;
  create table sc1 as
  select a.gvkey,a.fyear,
         b.dr+b.dr_mkv*a.mkv0+b.dr_mb*a.mb0+b.dr_lev*a.lev0 as cscore
  from trim0 as a inner join csok as b
    on b.csver=1 and b.targetyear=a.fyear;
  create table sc2 as
  select a.gvkey,a.fyear,
         b.dr+b.dr_mkv*a.mkv0+b.dr_mb*a.mb0+b.dr_lev*a.lev0 as cscore_common,
         c.dr+c.dr_mkv*a.mkv0+c.dr_mb*a.mb0+c.dr_lev*a.lev0 as cscore_lagwin
  from trim0 as a inner join csok as b
    on b.csver=2 and b.targetyear=a.fyear
  left join csok as c
    on c.csver=2 and c.targetyear=a.fyear-1;
  create table sc3 as
  select a.gvkey,a.fyear,
         b.dr+b.dr_mkv*a.mkv0+b.dr_mb*a.mb0+b.dr_lev*a.lev0_total as cscore_total
  from trim0 as a inner join csok as b
    on b.csver=3 and b.targetyear=a.fyear;
  create table sc4 as
  select a.gvkey,a.fyear,
         b.dr+b.dr_mkv*a.mkv0_comp+b.dr_mb*a.mb0_comp+b.dr_lev*a.lev0 as cscore_comp
  from trim0 as a inner join csok as b
    on b.csver=4 and b.targetyear=a.fyear;
quit;

proc sql;
  create table panel3 as
  select a.*,
         b.cscore,c.cscore_common,c.cscore_lagwin,d.cscore_total,e.cscore_comp
  from trim0 as a
  left join sc1 as b on a.gvkey=b.gvkey and a.fyear=b.fyear
  left join sc2 as c on a.gvkey=c.gvkey and a.fyear=c.fyear
  left join sc3 as d on a.gvkey=d.gvkey and a.fyear=d.fyear
  left join sc4 as e on a.gvkey=e.gvkey and a.fyear=e.fyear;
quit;

data panel4;
  set panel3;
  if nmiss(ib1,at,at1)=0 and at>0 and at1>0 and curcd='USD' and curcd1='USD' then roa_avg=ib1/((at+at1)/2);
  else roa_avg=.;
  if nmiss(ib1,at1)=0 and at1>0 and curcd1='USD' then roa_end=ib1/at1;
  else roa_end=.;
  if fyear>=1964 and fyear<=2007 then do;
    if screen_ok=1 and nmiss(crash1,nc1,cscore,dturn,nc3,sig3,ret3,size,mb,lev,roa_avg)=0 then kw_ok=1;
    else kw_ok=0;
  end;
  else kw_ok=0;
  if fyear>=1964 and fyear<=2007 then do;
    if screen_ok=1 and nmiss(crash1,nc1,cscore_common,cscore_lagwin,cscore_total,cscore_comp,
       dturn,nc3,sig3,ret3,size,mb,lev,roa_avg,roa_end)=0 then var_ok=1;
    else var_ok=0;
  end;
  else var_ok=0;
  if fyear>=1964 and fyear<=2007 then do;
    if screen_ok=1 and nregfy1>=26 and nwfy1>=26 and nmiss(crashfy1,ncfy1,nc3,sig3,ret3)=0 then fiscal_var_ok=1;
    else fiscal_var_ok=0;
    if screen_ok=1 and nreg521>=26 and nw521>=26 and nmiss(crash521,nc521,nc3,sig3,ret3)=0 then week52_var_ok=1;
    else week52_var_ok=0;
    basu_timing_ok=(basu_ok=1 and nmiss(crashfy1,ncfy1,crash521,nc521)=0);
    ball_timing_ok=(ball_ok=1 and nmiss(crashfy1,ncfy1,crash521,nc521)=0);
    kw_fiscal_ok=(kw_ok=1 and nmiss(crashfy1,ncfy1)=0);
    kw_week52_ok=(kw_ok=1 and nmiss(crash521,nc521)=0);
    kw_timing_ok=(kw_ok=1 and nmiss(crashfy1,ncfy1,crash521,nc521)=0);
  end;
  else do;
    fiscal_var_ok=0; week52_var_ok=0; basu_timing_ok=0; ball_timing_ok=0;
    kw_fiscal_ok=0; kw_week52_ok=0; kw_timing_ok=0;
  end;
run;

proc sql;
  select a.fyear,count(*) as panel_rows,
         sum(a.base_ok=1) as base_screen,
         sum(a.basu_ok=1) as basu_sample,
         sum(a.basu_mve_ok=1) as basu_mve_common_sample,
         sum(a.ball_ok=1) as ball_shiv_sample,
         sum(a.ball_mve_ok=1) as ball_mve_common_sample,
         sum(a.kw_ok=1) as kw_sample,
         sum(a.basu_timing_ok=1) as basu_timing_sample,
         sum(a.ball_timing_ok=1) as ball_timing_sample,
         sum(a.kw_fiscal_ok=1) as kw_fiscal_sample,
         sum(a.kw_week52_ok=1) as kw_week52_sample,
         sum(a.kw_timing_ok=1) as kw_timing_sample,
         sum(a.var_ok=1) as common_definition_support,
         sum(a.fiscal_var_ok=1) as actual_fiscal_window_support,
         sum(a.week52_var_ok=1) as fixed52_week_support,
         sum(a.curcd ne 'USD' or a.curcd0 ne 'USD') as currency_rejects,
         sum(a.price_ok=0) as price_not_above_one,
         sum(a.nregfy<26 or missing(a.nregfy)) as below26_fyreg,
         sum(a.nwfy<26 or missing(a.nwfy)) as below26_fyw,
         sum(a.nw3<26 or missing(a.nw3)) as below26_postw
  from panel4 as a
  where a.fyear>=1964 and a.fyear<=2007
  group by a.fyear
  having a.fyear<=1968 or a.fyear>=2004
  order by a.fyear;
  select count(*) as panel_rows,
         sum(a.base_ok=1) as base_screen,
         sum(a.basu_ok=1) as basu_sample,
         sum(a.basu_mve_ok=1) as basu_mve_common_sample,
         sum(a.ball_ok=1) as ball_shiv_sample,
         sum(a.ball_mve_ok=1) as ball_mve_common_sample,
         sum(a.kw_ok=1) as kw_sample,
         sum(a.basu_timing_ok=1) as basu_timing_sample,
         sum(a.ball_timing_ok=1) as ball_timing_sample,
         sum(a.kw_fiscal_ok=1) as kw_fiscal_sample,
         sum(a.kw_week52_ok=1) as kw_week52_sample,
         sum(a.kw_timing_ok=1) as kw_timing_sample,
         sum(a.var_ok=1) as common_definition_support,
         sum(a.fiscal_var_ok=1) as actual_fiscal_window_support,
         sum(a.week52_var_ok=1) as fixed52_week_support
  from panel4 as a
  where a.fyear>=1964 and a.fyear<=2007;
quit;

data out.reg;
  set panel4;
  if fyear<1960 or fyear>2008 then delete;
  keep gvkey fyear datadate prevdate curcd curcd0
       x x_comp r d mv_comp mv_crsp mv_comp0 mv_crsp0 size mb mb_comp lev
       mkv0 mb0 lev0 mkv0_comp mb0_comp lev0_total mv_comp_ajex mv_comp_ajex0 r_month ndret nret_month
       fye_price fye_price_date fye_permno
       dturn crash1 nc1 crashfy1 ncfy1 crash521 nc521 nreg1 nw1 nregfy1 nwfy1 nreg521 nw521
       nc3 sig3 ret3 nreg3 nw3 nregfy nwfy crash3 crashfy ncfy sigfy retfy
       crash52 nc52 sig52 ret52 nw52
       cscore cscore_common cscore_lagwin cscore_total cscore_comp
       tca drev gppe cf dcf util_fin sic_use sic2
       roa_avg roa_end
       screen_ok base_ok basu_ok basu_mve_ok ball_ok ball_mve_ok kw_ok var_ok fiscal_var_ok week52_var_ok
       basu_timing_ok ball_timing_ok kw_fiscal_ok kw_week52_ok kw_timing_ok
       tail_ok txok trok tmvok tmbok tlvok
       act che lct dlc dltt dp txp ib ni at ceq revt ppegt
       risk_t_ok ib1 at1 curcd1;
run;

proc sql;
  select count(*) as reg_rows,count(distinct a.gvkey) as firms,
         sum(a.basu_ok=1) as basu_rows,sum(a.ball_ok=1) as ball_rows,
         sum(a.kw_ok=1) as kw_rows
  from out.reg as a;
  select a.fyear,count(*) as rows,sum(a.basu_ok=1) as basu,
         sum(a.ball_ok=1) as ball_shiv,sum(a.kw_ok=1) as kw
  from out.reg as a
  group by a.fyear
  having a.fyear<=1968 or a.fyear>=2004
  order by a.fyear;
quit;

proc contents data=out.reg varnum;
run;
