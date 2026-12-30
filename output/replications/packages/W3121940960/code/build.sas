options errorabend nodate nonumber linesize=180 pagesize=55;

libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname ib "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname cg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname out "data";

data _null_;
  length got want $512 root $256;
  root=strip(sysget('ACCTREPL_SAS_ROOT'));
  got=strip(sysget('ACCTREPL_INPUT_1'));
  want=cats(root,'/ibes/statsum_epsint.sas7bdat');
  if got ne want then do; put 'ERROR: input 1 binding mismatch'; abort cancel; end;
  got=strip(sysget('ACCTREPL_INPUT_2'));
  want=cats(root,'/ibes/act_epsint.sas7bdat');
  if got ne want then do; put 'ERROR: input 2 binding mismatch'; abort cancel; end;
  got=strip(sysget('ACCTREPL_INPUT_3'));
  want=cats(root,'/tfn/worldscope/wrds_ws_funda.sas7bdat');
  if got ne want then do; put 'ERROR: input 3 binding mismatch'; abort cancel; end;
  got=strip(sysget('ACCTREPL_INPUT_4'));
  want=cats(root,'/tfn/worldscope/wrds_ws_stock.sas7bdat');
  if got ne want then do; put 'ERROR: input 4 binding mismatch'; abort cancel; end;
  got=strip(sysget('ACCTREPL_INPUT_5'));
  want=cats(root,'/tfn/worldscope/wrds_ws_company.sas7bdat');
  if got ne want then do; put 'ERROR: input 5 binding mismatch'; abort cancel; end;
  got=strip(sysget('ACCTREPL_INPUT_6'));
  want=cats(root,'/comp/d_global/g_funda.sas7bdat');
  if got ne want then do; put 'ERROR: input 6 binding mismatch'; abort cancel; end;
  if fileexist(cats(root,'/ibes/statsumu_epsint.sas7bdat')) ne 1 then do;
    put 'ERROR: unadjusted summary source is unavailable'; abort cancel;
  end;
  if fileexist(cats(root,'/ibes/actu_epsint.sas7bdat')) ne 1 then do;
    put 'ERROR: unadjusted actual source is unavailable'; abort cancel;
  end;
run;

data work.wsc0;
  set ws.wrds_ws_company(keep=code item6026);
  length country $24;
  country=upcase(strip(item6026));
  if not missing(code) and country in
    ('AUSTRALIA','CANADA','DENMARK','FINLAND','FRANCE','HONG KONG',
     'JAPAN','MALAYSIA','NORWAY','SINGAPORE','SPAIN','SWEDEN','SWITZERLAND');
  keep code country;
run;

proc sql;
  create table work.wsc as
  select c.code, min(c.country) as country length=24,
         count(distinct c.country) as n_country
  from work.wsc0 as c
  group by c.code;
quit;

data work.wsf;
  set ws.wrds_ws_funda(keep=code year_ freq item5350 item7536 item6006
    item6038 item6099 item7210);
  where freq='A' and year_>=1984 and year_<=1998 and not missing(item5350)
    and not missing(code);
  fye_year=year(item5350);
  fye_month=month(item5350);
  if fye_year>=1984 and fye_year<=1998;
  length ticker $12 sedol6 $6 doccur $3;
  ticker=upcase(strip(item6038));
  if lengthn(strip(item6006))>=6 then
    sedol6=substrn(upcase(strip(item6006)),1,6);
  else sedol6='';
  doccur='';
  if lengthn(strip(item6099))>=3 then
    doccur=substrn(upcase(strip(item6099)),1,3);
  keep code year_ fye_year fye_month item5350 item7536 ticker sedol6
       doccur item7210;
run;

proc sql;
  create table work.wsy as
  select w.code, w.fye_year,
         count(*) as nrow,
         count(distinct w.item7536) as nstd,
         max(w.item7536) as std,
         min(w.item5350) as fye_min,
         max(w.item5350) as fye_max,
         min(w.year_) as year_min,
         max(w.year_) as year_max
  from work.wsf as w
  group by w.code, w.fye_year;

  create table work.transitions as
  select a.code, a.fye_year as adopt, c.country
  from work.wsy as a
  inner join work.wsy as p
    on p.code=a.code and p.fye_year=a.fye_year-1
  inner join work.wsc as c on c.code=a.code and c.n_country=1
  where a.fye_year between 1990 and 1998
    and a.nrow=1 and a.nstd=1 and a.std=2
    and p.nrow=1 and p.nstd=1 and p.std=1
    and not exists
      (select b.code from work.wsy as b
       where b.code=a.code and b.fye_year<a.fye_year and b.std in (2,23));

  select count(*) as transition_rows,
         count(distinct t.code) as transition_firms,
         count(distinct t.country) as transition_countries
  from work.transitions as t;
quit;

proc sql;
  create table work.pre as
  select t.code, t.adopt, t.country,
         w.fye_year as pre_year, w.fye_month as pre_month,
         w.item5350 as pre_date, w.item7536 as pre_std,
         w.ticker, w.sedol6, w.doccur, w.item7210 as mve_usd,
         p.nrow as pre_rows, p.nstd as pre_standards
  from work.transitions as t
  inner join work.wsy as p
    on p.code=t.code and p.fye_year=t.adopt-1 and p.nrow=1 and p.nstd=1
  inner join work.wsf as w
    on w.code=t.code and w.fye_year=t.adopt-1
  where p.std=1;

  select count(*) as pre_rows,
         count(distinct p.code) as pre_firms,
         sum(p.pre_month=12) as december_fye,
         sum(not missing(p.ticker)) as annual_ticker,
         sum(p.mve_usd>0) as positive_usd_cap,
         sum(not missing(p.doccur)) as document_currency
  from work.pre as p;
quit;

proc sql;
  create table work.tickerkey as
  select upcase(strip(p.ticker)) as ticker_key length=12,
         p.adopt, count(distinct p.code) as ncode_ticker
  from work.pre as p
  where not missing(p.ticker)
  group by calculated ticker_key, p.adopt;
quit;

data work.comp0;
  set cg.g_funda(keep=gvkey fyear datadate fic curcd sedol indfmt datafmt
    consol popsrc);
  where fyear>=1989 and fyear<=1998 and indfmt='INDL'
    and datafmt='HIST_STD' and consol='C' and popsrc='I'
    and not missing(sedol);
  length sedol6 $6 fic3 $3 cur3 $3;
  sedol6=''; fic3=''; cur3='';
  if lengthn(strip(sedol))>=6 then
    sedol6=substrn(upcase(strip(sedol)),1,6);
  if lengthn(strip(fic))>=3 then
    fic3=substrn(upcase(strip(fic)),1,3);
  if lengthn(strip(curcd))>=3 then
    cur3=substrn(upcase(strip(curcd)),1,3);
  keep gvkey fyear datadate sedol6 fic3 cur3;
run;

proc sql;
  create table work.gmatch as
  select p.code, p.adopt, p.country,
         count(g.gvkey) as nrows,
         count(distinct g.gvkey) as ngvkey,
         min(g.gvkey) as gvkey length=7,
         count(distinct g.fic3) as nfic,
         min(g.fic3) as fic length=3,
         count(distinct g.cur3) as ncur,
         min(g.cur3) as curcd length=3
  from work.pre as p
  left join work.comp0 as g
    on not missing(p.sedol6) and not missing(g.sedol6)
   and g.sedol6=p.sedol6 and g.fyear=p.pre_year and g.datadate=p.pre_date
  group by p.code, p.adopt, p.country;
quit;

data work.issuer;
  set work.gmatch;
  length expfic $3;
  if country='AUSTRALIA' then expfic='AUS';
  else if country='CANADA' then expfic='CAN';
  else if country='DENMARK' then expfic='DNK';
  else if country='FINLAND' then expfic='FIN';
  else if country='FRANCE' then expfic='FRA';
  else if country='HONG KONG' then expfic='HKG';
  else if country='JAPAN' then expfic='JPN';
  else if country='MALAYSIA' then expfic='MYS';
  else if country='NORWAY' then expfic='NOR';
  else if country='SINGAPORE' then expfic='SGP';
  else if country='SPAIN' then expfic='ESP';
  else if country='SWEDEN' then expfic='SWE';
  else if country='SWITZERLAND' then expfic='CHE';
  length disclose methods iasset 8;
  if country='AUSTRALIA' then do; disclose=1; methods=2; end;
  else if country='CANADA' then do; disclose=0; methods=0; end;
  else if country='DENMARK' then do; disclose=2; methods=2; end;
  else if country='FINLAND' then do; disclose=6; methods=4; end;
  else if country='FRANCE' then do; disclose=4; methods=3; end;
  else if country='HONG KONG' then do; disclose=3; methods=1; end;
  else if country='JAPAN' then do; disclose=2; methods=2; end;
  else if country='MALAYSIA' then do; disclose=2; methods=0; end;
  else if country='NORWAY' then do; disclose=7; methods=1; end;
  else if country='SINGAPORE' then do; disclose=2; methods=0; end;
  else if country='SPAIN' then do; disclose=3; methods=1; end;
  else if country='SWEDEN' then do; disclose=5; methods=2; end;
  else if country='SWITZERLAND' then do; disclose=4; methods=4; end;
  iasset=disclose+methods;
  keep code adopt country expfic nrows ngvkey gvkey nfic fic ncur curcd
       disclose methods iasset;
run;

data work.stock0;
  set ws.wrds_ws_stock(keep=code year_ freq date_ item5001 item5015
    item5070 item5301 item5576 item8001 item8002);
  where freq='A' and year_>=1988 and year_<=1997 and not missing(code);
  keep code year_ date_ item5001 item5015 item5070 item5301 item5576
       item8001 item8002;
run;

proc sql;
  create table work.stockyr as
  select s.code, s.year_,
         count(*) as nrows,
         count(distinct s.date_) as ndate,
         min(s.date_) as date_min,
         max(s.date_) as date_max,
         count(distinct s.item5001) as nprice,
         min(s.item5001) as price,
         count(distinct s.item5070) as ndecprice,
         min(s.item5070) as decprice,
         count(distinct s.item5015) as njan,
         min(s.item5015) as jan_price,
         count(distinct s.item5301) as nshares,
         min(s.item5301) as shares,
         count(distinct s.item8001) as ncap,
         min(s.item8001) as cap,
         count(distinct s.item8002) as ncapfye,
         min(s.item8002) as capfye,
         count(distinct s.item5576) as nfactor,
         min(s.item5576) as factor
  from work.stock0 as s
  group by s.code, s.year_;
quit;

proc sql;
  create table work.prices as
  select p.code, p.adopt, p.country,
         p.pre_date, p.pre_month, p.ticker, p.mve_usd,
         b.price as px_start, b.date_min as px_start_date,
         b.decprice as px_start_dec, b.shares as shares_start,
         b.nshares as start_nshares, b.cap as cap_start,
         b.ncap as start_ncap, b.capfye as capfye_start,
         b.ncapfye as start_ncapfye,
         b.ndecprice as start_ndecprice,
         b.nrows as start_rows, b.ndate as start_ndate,
         b.nprice as start_nprice,
         b.nfactor as start_nfactor,
         case when b.nfactor=1 then b.factor else . end as factor_start,
         y.price as px_end, y.date_min as px_end_date,
         y.decprice as px_end_dec, y.cap as cap_end, y.capfye as capfye_end,
         y.ncap as end_ncap, y.ncapfye as end_ncapfye,
         y.ndecprice as end_ndecprice,
         case when y.njan=1 then y.jan_price else . end as jan_price,
         y.nrows as end_rows, y.ndate as end_ndate,
         y.nprice as end_nprice,
         y.njan as end_njan, y.nshares, y.shares,
         y.nfactor as end_nfactor,
         case when y.nfactor=1 then y.factor else . end as factor_end,
         b.nrows as start_nrows
  from work.pre as p
  left join work.stockyr as b
    on b.code=p.code and b.year_=p.adopt-2
  left join work.stockyr as y
    on y.code=p.code and y.year_=p.adopt-1;
quit;

data work.ibadj0;
  set ib.statsum_epsint(keep=ticker cusip statpers fpedats measure fiscalp fpi
    curcode numest medest actual actdats_act anndats_act curr_act);
  where fpedats>='01jan1989'd and fpedats<='31dec1997'd
    and measure='EPS' and fiscalp='ANN' and fpi='1'
    and not missing(statpers) and statpers<=fpedats;
  fpe_month=intnx('month',fpedats,0,'end');
  lagm=intck('month',statpers,fpe_month);
  if lagm>=0 and lagm<=11;
  length ticker_u $6 cusip_u $8 cur_u $3 actcur_u $3;
  ticker_u=upcase(strip(ticker));
  cusip_u=upcase(strip(cusip));
  cur_u=upcase(strip(curcode));
  actcur_u=upcase(strip(curr_act));
  keep ticker_u cusip_u statpers fpedats fpe_month lagm cur_u numest medest
       actual actdats_act anndats_act actcur_u;
run;

proc sql;
  create table work.adjkey0 as
  select p.code, p.adopt, s.fpedats, s.fpe_month, s.statpers, s.lagm,
         count(*) as nrows,
         count(distinct s.cusip_u) as ncusip,
         min(s.cusip_u) as cusip length=8,
         count(distinct s.cur_u) as ncur,
         min(s.cur_u) as curcode length=3,
         count(distinct s.medest) as nmedian,
         min(s.medest) as medmin,
         count(distinct s.numest) as nnum,
         min(s.numest) as nummin,
         count(distinct s.actual) as nactual,
         min(s.actual) as actmin,
         count(distinct s.actcur_u) as nactcur,
         min(s.actcur_u) as actcur length=3,
         count(distinct s.actdats_act) as nactdate,
         min(s.actdats_act) as actdate,
         count(distinct s.anndats_act) as nann,
         min(s.anndats_act) as anndate format=date9.
  from work.prices as p
  inner join work.ibadj0 as s
    on s.ticker_u=upcase(strip(p.ticker))
   and year(s.fpedats)=p.adopt-1 and month(s.fpedats)=p.pre_month
  group by p.code, p.adopt, s.fpedats, s.fpe_month, s.statpers, s.lagm;
quit;

data work.adjkey;
  set work.adjkey0;
  medest=.; numest=.; actual=.;
  if nmedian=1 then medest=medmin;
  if nnum=1 then numest=nummin;
  if nactual=1 then actual=actmin;
  if ncusip ne 1 then cusip='';
  if ncur ne 1 then curcode='';
  if nactcur ne 1 then actcur='';
  keep code adopt fpedats fpe_month statpers lagm nrows ncusip cusip ncur
       curcode nmedian medest nnum numest nactual actual nactcur actcur
       nactdate actdate nann anndate;
run;

data work.ibun0;
  set ib.statsumu_epsint(keep=ticker cusip statpers fpedats measure fiscalp fpi
    curcode numest medest);
  where fpedats>='01jan1989'd and fpedats<='31dec1997'd
    and measure='EPS' and fiscalp='ANN' and fpi='1'
    and not missing(statpers) and statpers<=fpedats;
  fpe_month=intnx('month',fpedats,0,'end');
  lagm=intck('month',statpers,fpe_month);
  if lagm>=0 and lagm<=11;
  length ticker_u $6 cusip_u $8 cur_u $3;
  ticker_u=upcase(strip(ticker));
  cusip_u=upcase(strip(cusip));
  cur_u=upcase(strip(curcode));
  keep ticker_u cusip_u statpers fpedats fpe_month lagm cur_u numest medest;
run;

proc sql;
  create table work.unkey0 as
  select p.code, p.adopt, s.fpedats, s.fpe_month, s.statpers, s.lagm,
         count(*) as nrows,
         count(distinct s.cusip_u) as ncusip,
         min(s.cusip_u) as cusip length=8,
         count(distinct s.cur_u) as ncur,
         min(s.cur_u) as curcode length=3,
         count(distinct s.medest) as nmedian,
         min(s.medest) as medmin,
         count(distinct s.numest) as nnum,
         min(s.numest) as nummin
  from work.prices as p
  inner join work.ibun0 as s
    on s.ticker_u=upcase(strip(p.ticker))
   and year(s.fpedats)=p.adopt-1 and month(s.fpedats)=p.pre_month
  group by p.code, p.adopt, s.fpedats, s.fpe_month, s.statpers, s.lagm;
quit;

data work.unkey;
  set work.unkey0;
  medest=.; numest=.;
  if nmedian=1 then medest=medmin;
  if nnum=1 then numest=nummin;
  if ncusip ne 1 then cusip='';
  if ncur ne 1 then curcode='';
  keep code adopt fpedats fpe_month statpers lagm nrows ncusip cusip ncur
       curcode nmedian medest nnum numest;
run;

proc sql;
  create table work.fye as
  select a.code, a.adopt,
         count(*) as nfye,
         count(distinct a.numest) as nnum,
         min(a.numest) as num,
         count(distinct a.actual) as nactual,
         min(a.actual) as actual,
         count(distinct a.curcode) as nfcurr,
         min(a.curcode) as fcurr length=3,
         count(distinct a.actcur) as nactcurr,
         min(a.actcur) as actcurr length=3,
         count(distinct a.cusip) as nfye_cusip,
         min(a.cusip) as cusip length=8,
         count(distinct a.actdate) as nactdate,
         min(a.actdate) as actdate,
         count(distinct a.anndate) as nann,
         min(a.anndate) as anndate
  from work.adjkey as a
  where a.lagm=0
  group by a.code, a.adopt;

  create table work.adjwin as
  select a.code, a.adopt, a.lagm, a.medest
  from work.adjkey as a
  inner join work.issuer as i on i.code=a.code and i.adopt=a.adopt
  inner join work.fye as h on h.code=a.code and h.adopt=a.adopt
  where a.nmedian=1 and a.ncusip=1 and a.ncur=1
    and h.nfye_cusip=1 and a.cusip=h.cusip
    and a.curcode=i.curcd and i.ncur=1 and not missing(a.medest);

  create table work.unwin as
  select u.code, u.adopt, u.lagm, u.medest
  from work.unkey as u
  inner join work.issuer as i on i.code=u.code and i.adopt=u.adopt
  inner join work.fye as h on h.code=u.code and h.adopt=u.adopt
  where u.nmedian=1 and u.ncusip=1 and u.ncur=1
    and h.nfye_cusip=1 and u.cusip=h.cusip
    and u.curcode=i.curcd and i.ncur=1 and not missing(u.medest);
quit;

proc sql;
  create table work.adjmonth0 as
  select a.code, a.adopt, a.lagm,
         count(*) as month_rows,
         count(distinct a.medest) as nvalue,
         min(a.medest) as medest
  from work.adjwin as a
  group by a.code, a.adopt, a.lagm;

  create table work.unmonth0 as
  select u.code, u.adopt, u.lagm,
         count(*) as month_rows,
         count(distinct u.medest) as nvalue,
         min(u.medest) as medest
  from work.unwin as u
  group by u.code, u.adopt, u.lagm;
quit;

data work.adjmonth;
  set work.adjmonth0;
  validmed=.;
  if month_rows=1 and nvalue=1 then validmed=medest;
  keep code adopt lagm month_rows nvalue validmed;
run;

data work.unmonth;
  set work.unmonth0;
  validmed=.;
  if month_rows=1 and nvalue=1 then validmed=medest;
  keep code adopt lagm month_rows nvalue validmed;
run;

proc summary data=work.adjmonth(where=(lagm>=0 and lagm<=5)) nway;
  class code adopt;
  var validmed;
  output out=work.adj05(drop=_type_ _freq_) n=n05 median=forecast05;
run;

proc summary data=work.adjmonth(where=(lagm>=1 and lagm<=6)) nway;
  class code adopt;
  var validmed;
  output out=work.adj16(drop=_type_ _freq_) n=n16 median=forecast16;
run;

proc summary data=work.unmonth(where=(lagm>=0 and lagm<=5)) nway;
  class code adopt;
  var validmed;
  output out=work.un05(drop=_type_ _freq_) n=nu05 median=forecastu;
run;

proc sql;
  create table work.win05 as
  select code, adopt, count(*) as n05_rows,
         count(distinct lagm) as n05_distinct,
         min(lagm) as min05, max(lagm) as max05,
         sum(case when month_rows=1 and nvalue=1 and not missing(validmed)
                  then 1 else 0 end) as n05_complete
  from work.adjmonth where lagm>=0 and lagm<=5
  group by code, adopt;

  create table work.win16 as
  select code, adopt, count(*) as n16_rows,
         count(distinct lagm) as n16_distinct,
         min(lagm) as min16, max(lagm) as max16,
         sum(case when month_rows=1 and nvalue=1 and not missing(validmed)
                  then 1 else 0 end) as n16_complete
  from work.adjmonth where lagm>=1 and lagm<=6
  group by code, adopt;

  create table work.winu05 as
  select code, adopt, count(*) as nu05_rows,
         count(distinct lagm) as nu05_distinct,
         min(lagm) as umin05, max(lagm) as umax05,
         sum(case when month_rows=1 and nvalue=1 and not missing(validmed)
                  then 1 else 0 end) as nu05_complete
  from work.unmonth where lagm>=0 and lagm<=5
  group by code, adopt;
quit;

proc sort data=work.adjmonth(where=(lagm>=0 and lagm<=11 and not missing(validmed)))
    out=work.adjear;
  by code adopt descending lagm;
run;

data work.firstfc;
  set work.adjear;
  by code adopt descending lagm;
  if first.adopt;
  rename validmed=forecast_first lagm=first_lagm;
  keep code adopt validmed lagm;
run;

data work.actd;
  set ib.act_epsint(keep=ticker cusip pends measure pdicity anndats actdats value curr_act);
  where measure='EPS' and pdicity='ANN' and pends>='01jan1989'd
    and pends<='31dec1997'd;
  length ticker_u $6 cusip_u $8 cur_u $3;
  ticker_u=upcase(strip(ticker));
  cusip_u=upcase(strip(cusip));
  cur_u=upcase(strip(curr_act));
  pmonth=intnx('month',pends,0,'end');
  keep ticker_u cusip_u pends pmonth anndats actdats value cur_u;
run;

data work.actu;
  set ib.actu_epsint(keep=ticker cusip pends measure pdicity anndats actdats value curr_act);
  where measure='EPS' and pdicity='ANN' and pends>='01jan1989'd
    and pends<='31dec1997'd;
  length ticker_u $6 cusip_u $8 cur_u $3;
  ticker_u=upcase(strip(ticker));
  cusip_u=upcase(strip(cusip));
  cur_u=upcase(strip(curr_act));
  pmonth=intnx('month',pends,0,'end');
  keep ticker_u cusip_u pends pmonth anndats actdats value cur_u;
run;

proc sql;
  create table work.actcheck as
  select f.code, f.adopt,
         count(d.ticker_u) as n_detail_candidates,
         sum(case when d.actdats=f.actdate and d.anndats=f.anndate
                  then 1 else 0 end) as n_detail_dates,
         sum(case when d.actdats=f.actdate and d.anndats=f.anndate
                       and d.cur_u=f.actcurr
                  then 1 else 0 end) as n_detail_datecurrency,
         sum(case when d.actdats=f.actdate and d.anndats=f.anndate
                       and d.cur_u=f.actcurr and d.value=f.actual
                  then 1 else 0 end) as n_detail,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       and d.value=f.actual then d.value end)
                       as n_detail_value,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       and d.value=f.actual then d.actdats end)
                       as n_detail_actdate,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       and d.value=f.actual then d.anndats end)
                       as n_detail_anndate,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       and d.value=f.actual then d.cur_u end)
                       as n_detail_currency
  from work.fye as f
  inner join work.prices as p on p.code=f.code and p.adopt=f.adopt
  left join work.actd as d
    on d.ticker_u=upcase(strip(p.ticker)) and d.cusip_u=f.cusip
   and d.pmonth=intnx('month',p.pre_date,0,'end')
  group by f.code, f.adopt;

  create table work.unactcheck as
  select f.code, f.adopt,
         count(d.ticker_u) as n_unact_candidates,
         sum(case when d.actdats=f.actdate and d.anndats=f.anndate
                  then 1 else 0 end) as n_unact_dates,
         sum(case when d.actdats=f.actdate and d.anndats=f.anndate
                       and d.cur_u=f.actcurr
                  then 1 else 0 end) as n_unact_datecurrency,
         sum(case when d.actdats=f.actdate and d.anndats=f.anndate
                       and d.cur_u=f.actcurr
                  then 1 else 0 end) as n_unact,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       then d.value end) as n_unact_value,
         min(case when d.actdats=f.actdate and d.anndats=f.anndate
                       and d.cur_u=f.actcurr then d.value end) as actualu,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       then d.actdats end)
                       as n_unact_actdate,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       then d.anndats end)
                       as n_unact_anndate,
         count(distinct case when d.actdats=f.actdate
                       and d.anndats=f.anndate and d.cur_u=f.actcurr
                       then d.cur_u end)
                       as n_unact_currency
  from work.fye as f
  inner join work.prices as p on p.code=f.code and p.adopt=f.adopt
  left join work.actu as d
    on d.ticker_u=upcase(strip(p.ticker)) and d.cusip_u=f.cusip
   and d.pmonth=intnx('month',p.pre_date,0,'end')
  group by f.code, f.adopt;
quit;

proc sql;
  create table work.elig as
  select p.code as ws_code, p.adopt as adopt_year, p.country,
         i.expfic, i.fic, i.curcd, i.gvkey,
         i.ngvkey, i.nfic, i.ncur,
         i.disclose, i.methods, i.iasset,
         tk.ncode_ticker, p.ticker, p.pre_date, p.pre_month,
         p.mve_usd, p.doccur,
         q.px_start, q.px_start_date, q.px_start_dec, q.shares_start,
         q.start_nshares, q.cap_start, q.start_ncap, q.capfye_start,
         q.start_ncapfye, q.start_ndecprice,
         q.px_end, q.px_end_date, q.px_end_dec, q.cap_end, q.capfye_end,
         q.end_ncap, q.end_ncapfye, q.end_ndecprice,
         q.jan_price, q.shares, q.factor_start, q.factor_end,
         q.start_rows, q.start_ndate, q.start_nprice, q.start_nfactor,
         q.end_rows, q.end_ndate, q.end_nprice, q.end_njan,
         q.nshares, q.end_nfactor,
         f.nfye, f.nnum, f.num, f.nactual, f.actual,
         f.nfcurr, f.fcurr, f.nactcurr, f.actcurr,
         f.nfye_cusip, f.cusip, f.nactdate, f.actdate, f.nann, f.anndate,
         a.n_detail_candidates, a.n_detail_dates, a.n_detail_datecurrency,
         a.n_detail, a.n_detail_value, a.n_detail_actdate,
         a.n_detail_anndate, a.n_detail_currency,
         u.n_unact_candidates, u.n_unact_dates, u.n_unact_datecurrency,
         u.n_unact, u.n_unact_value, u.actualu,
         u.n_unact_actdate, u.n_unact_anndate, u.n_unact_currency,
         w5.n05, w5.forecast05, w6.n16, w6.forecast16,
         wu.nu05, wu.forecastu, fe.forecast_first, fe.first_lagm,
         a5.n05_rows, a5.n05_distinct, a5.min05, a5.max05,
         a5.n05_complete, a6.n16_rows, a6.n16_distinct,
         a6.min16, a6.max16, a6.n16_complete,
         au5.nu05_rows, au5.nu05_distinct, au5.umin05, au5.umax05,
         au5.nu05_complete
  from work.pre as p
  inner join work.issuer as i on i.code=p.code and i.adopt=p.adopt
  left join work.tickerkey as tk
    on tk.ticker_key=upcase(strip(p.ticker)) and tk.adopt=p.adopt
  left join work.prices as q on q.code=p.code and q.adopt=p.adopt
  left join work.fye as f on f.code=p.code and f.adopt=p.adopt
  left join work.actcheck as a on a.code=p.code and a.adopt=p.adopt
  left join work.unactcheck as u on u.code=p.code and u.adopt=p.adopt
  left join work.adj05 as w5 on w5.code=p.code and w5.adopt=p.adopt
  left join work.adj16 as w6 on w6.code=p.code and w6.adopt=p.adopt
  left join work.un05 as wu on wu.code=p.code and wu.adopt=p.adopt
  left join work.win05 as a5 on a5.code=p.code and a5.adopt=p.adopt
  left join work.win16 as a6 on a6.code=p.code and a6.adopt=p.adopt
  left join work.winu05 as au5 on au5.code=p.code and au5.adopt=p.adopt
  left join work.firstfc as fe on fe.code=p.code and fe.adopt=p.adopt;
quit;

data work.elig2;
  set work.elig;
  length strict core core_pre_detail strict_pre_detail 8;
  ccy_ok=(ncur=1 and not missing(curcd) and nfcurr=1 and nactcurr=1
          and curcd=fcurr and curcd=actcurr);
  unit_ok=(n_detail=1 and n_detail_value=1 and n_detail_actdate=1
           and n_detail_anndate=1 and n_detail_currency=1);
  window05_ok=(n05=6 and n05_rows=6 and n05_distinct=6
               and min05=0 and max05=5 and n05_complete=6);
  window16_ok=(n16=6 and n16_rows=6 and n16_distinct=6
               and min16=1 and max16=6 and n16_complete=6);
  unwindow05_ok=(nu05=6 and nu05_rows=6 and nu05_distinct=6
                 and umin05=0 and umax05=5 and nu05_complete=6);
  start_price_date_year_match=(not missing(px_start_date)
                               and year(px_start_date)=adopt_year-2);
  start_price_date_december=(not missing(px_start_date)
                             and month(px_start_date)=12);
  end_price_date_year_match=(not missing(px_end_date)
                             and year(px_end_date)=adopt_year-1);
  end_price_date_december=(not missing(px_end_date)
                           and month(px_end_date)=12);
  core_pre_detail=(pre_month=12 and window05_ok=1 and nnum=1 and num>0
        and nactual=1
        and not missing(actual) and nactdate=1 and nann=1
        and nfye=1 and nfye_cusip=1 and nfcurr=1 and nactcurr=1 and ccy_ok=1
        and ncode_ticker=1 and mve_usd>0 and start_nprice=1 and px_start>0
        and end_nprice=1 and px_end>0 and nshares=1 and shares>0
        and ngvkey=1 and nfic=1 and ncur=1);
  core=(core_pre_detail=1 and unit_ok=1);
  strict_pre_detail=(core_pre_detail=1 and fic=expfic);
  strict=(core=1 and fic=expfic);
  if mve_usd>0 then do;
    logmve_m=log(mve_usd/1000000);
    logmve_k=log(mve_usd/1000);
  end;
  if px_start>0 then ferror=abs(actual-forecast05)/px_start;
  if px_start>0 and n_unact_value=1 and n_unact_actdate=1
    and n_unact_anndate=1 and n_unact_currency=1 and nu05=6
    and n_unact=1 and unwindow05_ok=1
    and not missing(actualu) and not missing(forecastu)
    then ferror_u=abs(actualu-forecastu)/px_start;
  if px_start>0 and window16_ok=1 then
    ferror_16=abs(actual-forecast16)/px_start;
  if px_start>0 and not missing(forecast_first) then
    ferror_first=abs(actual-forecast_first)/px_start;
  if jan_price>0 then ferror_jan=abs(actual-forecast05)/jan_price;
  if not missing(factor_start) and not missing(factor_end) then
    factor_change=(factor_start ne factor_end);
run;

proc sql;
  select count(*) as inferred_transitions,
         sum(pre_month=12) as december_fye,
         sum(not missing(ticker)) as annual_ticker,
         sum(n05=6 and nnum=1 and num>0 and nactual=1)
             as full_window05_num_actual,
         sum(n05=6 and nnum=1 and num>0 and nactual=1 and
             mve_usd>0 and start_nprice=1 and px_start>0 and
             end_nprice=1 and px_end>0 and nshares=1 and shares>0)
             as full_window05_with_market,
         sum(start_price_date_year_match=1) as start_date_year_matches,
         sum(start_price_date_december=1) as start_dates_in_december,
         sum(end_price_date_year_match=1) as end_date_year_matches,
         sum(end_price_date_december=1) as end_dates_in_december,
         sum(ncode_ticker=1) as unique_ticker_entity,
         sum(core_pre_detail=1) as core_before_detail_exactness,
         sum(strict_pre_detail=1) as strict_before_detail_exactness,
         sum(strict_pre_detail=1 and n_detail_candidates>0)
             as strict_with_detail_candidate,
         sum(strict_pre_detail=1 and n_detail_dates>0)
             as strict_detail_dates_match,
         sum(strict_pre_detail=1 and n_detail_datecurrency>0)
             as strict_detail_datecurrency_match,
         sum(strict_pre_detail=1 and unit_ok=1)
             as strict_detail_exact_match,
         sum(core=1) as issuer_currency_supported,
         sum(strict=1) as strict_country_supported
  from work.elig2;

  select e.country, count(*) as candidates,
         sum(e.core_pre_detail=1) as core_before_detail,
         sum(e.core=1) as core_supported,
         sum(e.strict_pre_detail=1) as strict_before_detail,
         sum(e.strict=1) as strict_supported
  from work.elig2 as e
  group by e.country
  order by e.country;

  select count(*) as strict_firms,
         sum(not missing(e.ferror_u)) as unadjusted_pair,
         sum(not missing(e.ferror_16)) as earlier_six_month_window,
         sum(e.window16_ok=1) as shifted_six_months_complete,
         sum(not missing(e.ferror_first)) as first_available_window,
         sum(not missing(e.ferror_jan)) as january_price
  from work.elig2 as e
  where e.strict=1;

  select count(*) as strict_firms,
         sum(not missing(e.factor_start)) as start_factor,
         sum(not missing(e.factor_end)) as end_factor,
         sum(e.factor_change=1) as factor_changes,
         sum(not missing(e.factor_start) and e.factor_start ne 1)
             as nonunit_start_factor,
         sum(not missing(e.factor_end) and e.factor_end ne 1)
             as nonunit_end_factor,
         sum(not missing(e.px_start_date) and
             e.px_start_date ne intnx('year',e.pre_date,-1,'end'))
             as start_date_diff_calendar_end,
         sum(e.start_price_date_year_match=1) as start_date_year_matches,
         sum(e.start_price_date_december=1) as start_dates_in_december,
         sum(e.end_price_date_year_match=1) as end_date_year_matches,
         sum(e.end_price_date_december=1) as end_dates_in_december
  from work.elig2 as e
  where e.strict=1;

  select count(*) as strict_firms,
         sum(e.start_nprice=1 and e.start_ndecprice=1
             and e.px_start>0 and e.px_start_dec>0
             and e.px_start=e.px_start_dec) as start_5001_equals_5070,
         sum(e.end_nprice=1 and e.end_ndecprice=1
             and e.px_end>0 and e.px_end_dec>0
             and e.px_end=e.px_end_dec) as end_5001_equals_5070,
         sum(e.start_nshares=1 and e.start_ncap=1 and e.cap_start>0
             and e.start_nprice=1 and e.px_start>0 and e.shares_start>0
             and abs(e.px_start*e.shares_start/e.cap_start-1)<=0.05)
             as s_pxs8001_5,
         sum(e.start_nshares=1 and e.start_ncapfye=1 and e.capfye_start>0
             and e.start_nprice=1 and e.px_start>0 and e.shares_start>0
             and abs(e.px_start*e.shares_start/e.capfye_start-1)<=0.05)
             as s_pxs8002_5,
         sum(e.nshares=1 and e.end_ncap=1 and e.cap_end>0
             and e.end_nprice=1 and e.px_end>0 and e.shares>0
             and abs(e.px_end*e.shares/e.cap_end-1)<=0.05)
             as e_pxs8001_5,
         sum(e.nshares=1 and e.end_ncapfye=1 and e.capfye_end>0
             and e.end_nprice=1 and e.px_end>0 and e.shares>0
             and abs(e.px_end*e.shares/e.capfye_end-1)<=0.05)
             as e_pxs8002_5
  from work.elig2 as e
  where e.strict=1;

  select count(*) as strict_firms,
         sum(e.n_detail_candidates>0) as exact_period_identity_candidates,
         sum(e.n_detail_dates>0) as exact_report_dates,
         sum(e.n_detail_datecurrency>0) as exact_dates_and_currency,
         sum(e.unit_ok=1) as exact_detail_values,
         sum(e.n05_rows=6 and e.n05_distinct=6 and e.min05=0
             and e.max05=5 and e.n05_complete=6) as full_months_0_5,
         sum(e.n16_rows=6 and e.n16_distinct=6 and e.min16=1
             and e.max16=6 and e.n16_complete=6) as full_months_1_6
  from work.elig2 as e
  where e.strict_pre_detail=1;
quit;

proc means data=work.elig2 n nmiss mean std min p25 median p75 max;
  where strict=1;
  var ferror num logmve_m disclose methods iasset px_start px_end jan_price
      mve_usd forecast05 forecastu forecast16 forecast_first;
run;

data work.final;
  set work.elig2;
  if strict=1 then extended=1;
  else if core=1 and fic ne expfic then extended=1;
  else extended=0;
  if extended=1;
  label ws_code='Worldscope company code'
        adopt_year='First observed standards transition year'
        ferror='Forecast error'
        ferror_u='Forecast error using unadjusted I/B/E/S pair'
        ferror_16='Forecast error using months one through six'
        ferror_first='Forecast error using first available annual forecast'
        ferror_jan='Forecast error using January closing price'
        num='Analyst count in fiscal year-end month'
        logmve_m='Log market equity in USD millions'
        logmve_k='Log market equity in USD thousands'
        disclose='DISCLOSE country index'
        methods='METHODS country index'
        iasset='IASSET country index'
        px_start='Prior December year-end price'
        px_end='Pre-adoption December year-end price'
        jan_price='Pre-adoption January closing price'
        window05_ok='Complete adjusted forecast months 0 through 5'
        window16_ok='Complete adjusted forecast months 1 through 6'
        strict='Strict historical-country match'
        extended='Strict sample plus eligible country mismatches';
run;

proc sort data=work.final out=out.ias_adopters_80;
  by ws_code;
run;

proc sql;
  select count(*) as handoff_rows,
         sum(f.strict=1) as strict_firms,
         sum(f.extended=1) as extended_firms,
         count(distinct f.ws_code) as distinct_worldscope_codes
  from out.ias_adopters_80 as f;
quit;
