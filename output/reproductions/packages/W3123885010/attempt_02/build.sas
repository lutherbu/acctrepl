options errorabend nodate nonumber linesize=180;

libname cg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname cgs "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/security" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname dspr "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname wsl "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname sec "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname cna "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname cnah "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname dsn "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname wb xlsx "%sysget(ACCTREPL_INPUT_13)" access=readonly;
libname out "data";

%let first_fy=1995;
%let last_fy=2006;
%let start_ds='01feb1994'd;
%let end_ds='31dec2006'd;

/* Read only one headline monthly index series and reshape actual workbook columns. */
proc sql noprint;
  select cats("'",c.name,"'n") into :cpicols separated by ' '
  from dictionary.columns as c
  where c.libname='WB' and c.memname='HCPI_M'
    and input(compress(c.name,,'kd'),6.) between 199501 and 200712
  order by c.varnum;
quit;

proc sort data=wb.hcpi_m(
    keep=Country_Code Country Indicator_Type Series_Name &cpicols
    where=(upcase(strip(Indicator_Type))='INDEX' and
           upcase(strip(Series_Name))='HEADLINE CONSUMER PRICE INDEX' and
           Country_Code in ('AUT','BEL','CZE','DNK','FIN','FRA','DEU','GRC','HUN',
                            'IRL','ITA','LUX','NLD','POL','PRT','ESP','SWE','GBR')))
    out=cpiwide;
  by Country_Code Country;
run;

proc transpose data=cpiwide out=cpilong(rename=(Col1=cpilevel)) name=monthname;
  by Country_Code Country;
  var &cpicols;
run;

data cpilong;
  set cpilong;
  monthnum=input(compress(monthname,,'kd'),6.);
  yearnum=floor(monthnum/100);
  monnum=mod(monthnum,100);
  monthdate=intnx('month',mdy(monnum,1,yearnum),0,'end');
  if cpilevel>0 and not missing(cpilevel);
  keep Country_Code Country monthdate cpilevel;
run;

proc sort data=cpilong;
  by Country_Code monthdate;
run;

data cpirate;
  set cpilong;
  by Country_Code monthdate;
  retain prevlevel prevmonth;
  if first.Country_Code then do;
    prevlevel=.;
    prevmonth=.;
  end;
  if not missing(prevlevel) and intck('month',prevmonth,monthdate)=1 then do;
    mrate=cpilevel/prevlevel-1;
    fyear=year(monthdate)-1;
    if fyear>=1995 and fyear<=2006 and mrate>-1 then output;
  end;
  prevlevel=cpilevel;
  prevmonth=monthdate;
  keep Country_Code fyear monthdate mrate;
run;

proc sql;
  create table inflation as
  select r.Country_Code as fic length=3,
         r.fyear,
         count(r.mrate) as ninfl,
         median(r.mrate) as med_month,
         12*median(r.mrate) as infl_simple,
         (1+median(r.mrate))**12-1 as infl_med,
         exp(sum(log(1+r.mrate)))-1 as infl_compound
  from cpirate as r
  where r.fyear between 1995 and 2006
  group by r.Country_Code,r.fyear
  having calculated ninfl=12;
  create table inflation_longrun as
  select r.Country_Code as fic length=3,
         median(r.mrate) as longrun_monthly,
         count(r.mrate) as longrun_months,
         count(distinct r.fyear) as longrun_years
  from cpirate as r
  where r.fyear between 1995 and 2006
  group by r.Country_Code
  having calculated longrun_months=144 and calculated longrun_years=12;
  select count(*) as country_year_rows,
         sum(not missing(i.infl_med) and i.infl_med<0) as negative_windows,
         sum(not missing(i.infl_med) and i.infl_med=0) as zero_windows,
         sum(not missing(i.infl_med) and i.infl_med>0) as positive_windows,
         count(distinct i.fic) as countries,
         min(i.fyear) as first_fy,max(i.fyear) as last_fy
  from inflation as i;
  create table inflation_use as
  select i.fic,i.fyear,i.ninfl,i.infl_med as infl_raw,
         i.med_month,i.infl_med,i.infl_simple,i.infl_compound,
         l.longrun_monthly,
         (1+l.longrun_monthly)**12-1 as infl_longrun,
         case when not missing(i.infl_med) and i.infl_med<0 then (1+l.longrun_monthly)**12-1
              else i.infl_med end as infl_terminal,
         case when not missing(i.infl_med) and i.infl_med<0 then 1 else 0 end as infl_replaced
  from inflation as i left join inflation_longrun as l on i.fic=l.fic;
  select count(*) as longrun_countries,
         min(l.longrun_months) as min_months,max(l.longrun_months) as max_months,
         min(l.longrun_years) as min_years,max(l.longrun_years) as max_years
  from inflation_longrun as l;
quit;

/* The paper's INFLA is the median of the next calendar year's monthly rates.
   Keep its signed annualized value intact for the regression control. The separate
   terminal input follows Hail and Leuz (2006): replace negative expected inflation
   with the country median monthly rate over the full 1995-2006 sample window,
   annualized on the same basis. Exactly zero is not replaced. */

/* One source row per firm-year. Select the latest actual fiscal end and update date,
   then drop tied top records instead of hiding an ambiguous match. */
data funda0;
  set cg.g_funda(keep=gvkey iid indfmt datafmt consol popsrc acctstd curcd
                       fyear fyr datadate fdate pdate at lt ceq cshoi ajexi ib dvc dvt
                       fic loc sich isin sedol
    where=(fyear between 1992 and 2006 and indfmt='INDL' and datafmt='HIST_STD'
           and consol='C' and popsrc='I'
           and fic in ('AUT','BEL','CZE','DNK','FIN','FRA','DEU','GRC','HUN',
                       'IRL','ITA','LUX','NLD','POL','PRT','ESP','SWE','GBR')));
  if missing(gvkey) or missing(fyear) or missing(datadate) then delete;
  isin=upcase(strip(isin));
  sedol=upcase(strip(sedol));
  curcd=upcase(strip(curcd));
  fic=upcase(strip(fic));
  loc=upcase(strip(loc));
  fye_month=intnx('month',datadate,0,'end');
  val_month=intnx('month',datadate,7,'end');
  target_month=val_month;
  sic2=floor(sich/100);
  if not missing(sich) then do;
    if sic2 in (13,29) then industry=1;
    else if sic2>=60 and sic2<=69 then industry=2;
    else if sic2 in (25,30,36,37,50,55,57) then industry=3;
    else if sic2 in (10,12,14,24,26,28,33) then industry=4;
    else if sic2 in (1,20,21,54) then industry=5;
    else if (sic2>=15 and sic2<=17) or sic2 in (32,52) then industry=6;
    else if sic2 in (34,35,38) then industry=7;
    else if (sic2>=40 and sic2<=42) or sic2 in (44,45,47) then industry=8;
    else if sic2 in (46,48,49) then industry=9;
    else if sic2 in (22,23,31,51,53,56,59) then industry=10;
    else if sic2 in (72,73,75,80,82,89) then industry=11;
    else if sic2 in (27,58,70,78,79) then industry=12;
  end;
  if missing(sic2) then sector3=.;
  else if sic2>=60 and sic2<=69 then sector3=3;
  else if sic2>=70 and sic2<=89 then sector3=2;
  else sector3=1;
  if not missing(ib) and ib>0 and not missing(dvc) then payratio=dvc/ib;
  else payratio=.;
  if not missing(ib) and not missing(ceq) and ceq>0 then roe=ib/ceq;
  else roe=.;
run;

proc sort data=funda0 out=fundasrt;
  by gvkey fyear descending datadate descending fdate;
run;

data fundatop;
  set fundasrt;
  by gvkey fyear;
  if first.fyear;
run;

proc sql;
  create table fundatopn as
  select t.gvkey,t.fyear,t.datadate,t.fdate,count(f.gvkey) as ntop
  from fundatop as t inner join funda0 as f
    on t.gvkey=f.gvkey and t.fyear=f.fyear and t.datadate=f.datadate
   and (t.fdate=f.fdate or (missing(t.fdate) and missing(f.fdate)))
  group by t.gvkey,t.fyear,t.datadate,t.fdate;
  create table funda as
  select t.*
  from fundatop as t inner join fundatopn as n
    on t.gvkey=n.gvkey and t.fyear=n.fyear and t.datadate=n.datadate
   and (t.fdate=n.fdate or (missing(t.fdate) and missing(n.fdate)))
  where n.ntop=1;
quit;

proc sql;
  select count(*) as statement_rows, count(distinct f.gvkey) as firms,
         count(distinct f.fyear) as fiscal_years,
         sum(not missing(f.industry)) as mapped_industry_rows,
         sum(not missing(f.payratio)) as payout_input_rows
  from funda as f;
  select f.fyear,count(*) as rows,count(distinct f.gvkey) as firms
  from funda as f where f.fyear between 1995 and 2006 group by f.fyear;
quit;

/* Historical three-year payout average; gaps and missing inputs stay missing. */
proc sort data=funda out=fundasort;
  by gvkey fyear;
run;

data payout_hist;
  set fundasort;
  by gvkey fyear;
  retain p1 p2 p3 y1 y2 y3;
  if first.gvkey then call missing(p1,p2,p3,y1,y2,y3);
  payout3=.;
  if not missing(y1) and not missing(y2) and not missing(y3)
     and fyear-1=y1 and fyear-2=y2 and fyear-3=y3
     and nmiss(p1,p2,p3)=0 then payout3=mean(p1,p2,p3);
  p3=p2; y3=y2;
  p2=p1; y2=y1;
  p1=payratio; y1=fyear;
run;

proc sql;
  create table paymed as
  select h.fic,h.fyear,median(h.payout3) as paymed,count(h.payout3) as nvalid
  from payout_hist as h
  where h.payout3 between 0 and 1
  group by h.fic,h.fyear;
  create table funda2 as
  select a.*, b.paymed, b.nvalid as n_paymed,
         case when a.payout3 between 0 and 1 then a.payout3 else b.paymed end as payout
  from payout_hist as a left join paymed as b
    on a.fic=b.fic and a.fyear=b.fyear;
quit;

/* Worldscope annual record grain is code–actual fiscal end; retain only unique rows. */
data wsraw;
  set ws.wrds_ws_funda(keep=code freq year_ item5350 item6006 item6008
                            item7536 item7230
    where=(freq='A' and year_ between 1992 and 2007 and not missing(code)
           and not missing(item5350)));
  length wsedol $12 wsin $12;
  wsedol=upcase(strip(item6006));
  wsin=upcase(strip(item6008));
  fye_month=intnx('month',item5350,0,'end');
  if lengthn(wsedol)=7 and lengthn(wsin)=12;
run;

proc sql;
  create table wsdup as
  select w.code,w.item5350,count(*) as nrow,
         count(distinct w.item7536) as nstd,
         count(distinct w.item7230) as nasset,
         count(distinct w.wsedol) as nsd,
         count(distinct w.wsin) as nis
  from wsraw as w group by w.code,w.item5350;
  create table wsuniq as
  select a.*
  from wsraw as a inner join wsdup as b
    on a.code=b.code and a.item5350=b.item5350
  where b.nrow=1 and b.nstd<=1 and b.nasset<=1 and b.nsd=1 and b.nis=1;
  create table wsmatch as
  select f.gvkey,f.fyear,f.datadate,f.fye_month,
         count(distinct w.code) as ncode,
         count(distinct w.item7536) as nwsstd,
         count(distinct w.item7230) as nwsasset,
         max(w.code) as wscode,
         max(w.wsedol) as wsedol,
         max(w.wsin) as wsin,
         max(w.item7536) as wsstd,
         max(w.item7230) as atusd
  from funda2 as f left join wsuniq as w
    on f.fye_month=w.fye_month and f.sedol=w.wsedol and f.isin=w.wsin
  group by f.gvkey,f.fyear,f.datadate,f.fye_month;
  create table wsmatch1 as
  select m.* from wsmatch as m where m.ncode=1 and m.nwsasset=1;
  create table secraw as
  select s.gvkey,s.iid,upcase(strip(s.cusip)) as sec_cusip length=12,
         upcase(strip(s.ibtic)) as ib_ticker length=14,
         upcase(strip(s.isin)) as sec_isin length=12,
         upcase(strip(s.sedol)) as sec_sedol length=7,
         upcase(strip(s.tpci)) as tpci,s.exchg,s.excntry,s.dldtei
  from cgs.g_security as s
  where not missing(s.gvkey) and not missing(s.iid);
  create table secuniq as
  select s.gvkey,s.iid,count(distinct s.sec_cusip) as ncusip,
         count(distinct s.ib_ticker) as nticker,
         count(distinct s.sec_isin) as nis,
         count(distinct s.sec_sedol) as nsedol,
         count(distinct s.dldtei) as ndldtei,
         max(s.sec_cusip) as sec_cusip,max(s.ib_ticker) as ib_ticker,
         max(s.sec_isin) as sec_isin,max(s.sec_sedol) as sec_sedol,
         max(s.tpci) as tpci,max(s.exchg) as exchg,max(s.excntry) as excntry,
         max(s.dldtei) as dldtei
  from secraw as s group by s.gvkey,s.iid;
  create table fundasec as
  select f.*,s.sec_cusip,s.ib_ticker,s.sec_isin,s.sec_sedol,s.tpci,
         s.exchg as security_exchg,s.excntry as security_country,
         (s.nticker=1 and s.nis=1 and s.nsedol=1 and s.ndldtei<=1
          and (missing(s.dldtei) or s.dldtei>=f.val_month)) as sec_unique
  from funda2 as f left join secuniq as s
    on f.gvkey=s.gvkey and f.iid=s.iid
   and f.isin=s.sec_isin and f.sedol=s.sec_sedol;
  create table funda3 as
  select f.*,w.wscode,w.wsstd,w.atusd,w.ncode,w.nwsstd,
         case when not missing(w.wsstd) then 1 else 0 end as wsstd_seen,
         case when not missing(w.wsstd) then (w.wsstd=23) else . end as ws_ifrs
  from fundasec as f left join wsmatch1 as w
    on f.gvkey=w.gvkey and f.fyear=w.fyear and f.datadate=w.datadate;
quit;

proc sql;
  select count(*) as fundayears,count(distinct f.gvkey) as firms,
         sum(not missing(f.wscode)) as worldscope_matches,
         sum(not missing(f.atusd) and f.atusd>0) as positive_usd_assets,
         sum(f.wsstd_seen) as standards_crosschecks,
         sum(f.wsstd_seen and ((f.acctstd in ('DI','DA','DT')) ne (f.ws_ifrs=1))) as standards_conflicts
  from funda3 as f where f.fyear between 1995 and 2006;
quit;

/* Unique dated Worldscope-to-Datastream links spanning the entire 12-month return window. */
proc sql;
  create table ds_link0 as
  select f.gvkey,f.iid,f.fyear,f.datadate,f.wscode,
         l.InfoCode,l.startdate,l.enddate,l.coderank,l.inforank
  from funda3 as f inner join wsl.ds2ws_linktable as l
    on f.wscode=l.code and l.coderank=1 and l.inforank=1
   and l.startdate<=intnx('month',f.datadate,-11,'b')
   and (missing(l.enddate) or l.enddate>=f.datadate)
  where f.fyear between 1995 and 2006 and not missing(f.wscode);
  create table ds_linkcnt as
  select d.gvkey,d.fyear,count(distinct d.InfoCode) as ninfo
  from ds_link0 as d group by d.gvkey,d.fyear;
  create table ds_fy_link as
  select a.*
  from ds_link0 as a inner join ds_linkcnt as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear
  where c.ninfo=1;
  create table ds_codes0 as
  select d.InfoCode,count(distinct d.gvkey) as ngv,count(distinct d.iid) as niid
  from ds_fy_link as d group by d.InfoCode;
  create table ds_codes as
  select distinct d.InfoCode
  from ds_fy_link as d inner join ds_codes0 as c on d.InfoCode=c.InfoCode
  where c.ngv=1 and c.niid=1;
  create table ds_fy_link1 as
  select d.*
  from ds_fy_link as d inner join ds_codes as c on d.InfoCode=c.InfoCode;
quit;

proc sql;
  select count(*) as eligible_dated_links,
         count(distinct d.gvkey) as firms,
         count(distinct d.InfoCode) as infocodes
  from ds_fy_link1 as d;
quit;

/* Daily Datastream rows are filtered to the vetted InfoCode set before monthly aggregation. */
data dsday0;
  if _n_=1 then do;
    declare hash dh(dataset:'ds_codes');
    dh.defineKey('InfoCode');
    dh.defineDone();
  end;
  set dspr.wrds_ds2dsf(keep=InfoCode MarketDate ret IsPrimQt
    where=(MarketDate between &start_ds and &end_ds));
  if dh.check() ne 0 then delete;
  if IsPrimQt=1 and not missing(ret) and ret>-1;
  if missing(InfoCode) or missing(MarketDate) then delete;
  monthdate=intnx('month',MarketDate,0,'end');
run;

data month_offsets;
  do k=0 to 11;
    output;
  end;
run;

proc sql;
  create table dsday as
  select d.InfoCode,d.MarketDate,d.monthdate,count(*) as nrow,
         count(distinct d.ret) as nret,max(d.ret) as ret
  from dsday0 as d group by d.InfoCode,d.MarketDate,d.monthdate
  having calculated nrow=1 and calculated nret=1;
  create table dsmon as
  select d.InfoCode,d.monthdate,
         exp(sum(log(1+d.ret)))-1 as mret,
         count(*) as ndays
  from dsday as d
  group by d.InfoCode,d.monthdate;
  create table ds_month_keys as
  select d.gvkey,d.iid,d.fyear,d.datadate,d.InfoCode,
         intnx('month',d.datadate,-o.k,'end') as monthdate format=date9.
  from ds_fy_link1 as d,month_offsets as o;
  create table ds_join as
  select k.gvkey,k.iid,k.fyear,k.datadate,k.InfoCode,k.monthdate,m.mret
  from ds_month_keys as k left join dsmon as m
    on k.InfoCode=m.InfoCode and k.monthdate=m.monthdate;
  create table retvar as
  select j.gvkey,j.fyear,count(j.mret) as n_months,
         count(distinct j.monthdate) as n_month_dates,
         std(j.mret) as retvar
  from ds_join as j group by j.gvkey,j.fyear
  having calculated n_months=12 and calculated n_month_dates=12;
quit;

proc sql;
  select count(*) as full_year_volatility_rows,
         count(distinct r.gvkey) as firms,
         min(r.fyear) as first_fy,max(r.fyear) as last_fy
  from retvar as r;
quit;

/* Current-vintage daily local price in the exact month +7 valuation window. */
proc sql;
  create table sec_ids as
  select distinct f.gvkey,f.iid
  from fundasec as f
  where not missing(f.iid) and f.sec_unique=1 and f.fyear between 1995 and 2006;
quit;

data secday0;
  if _n_=1 then do;
    declare hash sh(dataset:'sec_ids');
    sh.defineKey('gvkey','iid');
    sh.defineDone();
  end;
  set cg.g_secd(keep=gvkey iid datadate curcdd prccd ajexdi monthend
    where=(datadate between '01aug1995'd and '31jul2007'd));
  if sh.check() ne 0 then delete;
  if monthend=1 and not missing(prccd) and prccd>0 and
     not missing(ajexdi) and ajexdi>0;
  price_month=intnx('month',datadate,0,'end');
  price_adj=prccd/ajexdi;
  curcdd=upcase(strip(curcdd));
  keep gvkey iid datadate price_month price_adj curcdd ajexdi;
run;

proc sql;
  create table pricecnt as
  select s.gvkey,s.iid,s.price_month,count(*) as nprice,
         count(distinct s.curcdd) as ncur,count(distinct s.price_adj) as nval,
         max(s.price_adj) as price,max(s.curcdd) as pricecur,
         max(s.ajexdi) as ajexdi,max(s.datadate) as price_date
  from secday0 as s group by s.gvkey,s.iid,s.price_month;
  create table prices as
  select p.* from pricecnt as p where p.nprice=1 and p.ncur=1 and p.nval=1;
quit;

/* EPS FPI=1–5 have dated annual periods. FPI=0 is the separate LTG percent item. */
data ibes0;
  set ibes.statsum_epsint(keep=ticker cusip statpers measure fiscalp fpi estflag
                              curcode numest meanest fpedats
    where=(statpers between '01jan1995'd and '31dec2007'd));
  ticker=upcase(strip(ticker));
  cusip=upcase(compress(strip(cusip),'- '));
  curcode=upcase(strip(curcode));
  measure=upcase(strip(measure));
  fiscalp=upcase(strip(fiscalp));
  fpi_n=input(strip(fpi),?? best32.);
  stat_month=intnx('month',statpers,0,'end');
  if not missing(ticker) and not missing(cusip) and not missing(curcode)
     and not missing(statpers) and upcase(strip(estflag))='P'
     and fpi_n in (0,1,2,3,4,5) and numest>0 and measure='EPS'
     and ((fpi_n=0 and fiscalp='LTG' and missing(fpedats))
       or (fpi_n>=1 and fpi_n<=5 and fiscalp='ANN' and not missing(fpedats)));
  keep ticker cusip statpers measure fiscalp fpi_n curcode numest meanest
       fpedats stat_month;
run;

proc sql;
  select i.fpi_n,i.fiscalp,count(*) as rows,
         count(distinct i.ticker) as tickers,count(distinct i.curcode) as currencies,
         sum(not missing(i.meanest) and i.meanest>0) as positive_rows,
         sum(not missing(i.meanest) and i.meanest<=0) as nonpositive_rows,
         sum(missing(i.meanest)) as missing_rows
  from ibes0 as i group by i.fpi_n,i.fiscalp;
  create table fc_match0 as
  select f.gvkey,f.iid,f.fyear,f.datadate,f.target_month,
         f.fyr,f.curcd,f.wscode,f.atusd,f.wsstd,
         f.sec_cusip,f.ib_ticker,f.sec_sedol,f.sec_isin,
         i.ticker,i.cusip,i.statpers,i.fpi_n,i.curcode,i.numest,i.meanest,
         i.fpedats
  from funda3 as f inner join wsmatch1 as w
    on f.gvkey=w.gvkey and f.fyear=w.fyear and f.datadate=w.datadate
  inner join secuniq as s
    on f.gvkey=s.gvkey and f.iid=s.iid and f.sedol=s.sec_sedol and f.isin=s.sec_isin
  inner join ibes0 as i
    on s.ib_ticker=i.ticker and w.wscode=f.wscode
   and w.wscode is not missing
   and w.ncode=1 and w.nwsasset=1
   and w.fye_month=intnx('month',f.datadate,0,'end')
   and lengthn(i.cusip)=8
   and substr(i.cusip,3,6)=substr(w.wsedol,1,6)
   and i.stat_month=f.target_month
   and i.curcode=f.curcd
   and ((i.fpi_n=0 and i.fiscalp='LTG' and missing(i.fpedats))
     or (i.fpi_n>=1 and i.fpi_n<=5 and i.fiscalp='ANN'
         and intnx('month',i.fpedats,0,'end')=
             intnx('month',f.datadate,12*i.fpi_n,'end')))
  where f.fyear between 1995 and 2006 and s.nticker=1 and s.nis=1 and s.nsedol=1;
  create table fc_ready as
  select f.gvkey,f.fyear,f.statpers,
         max(case when f.fpi_n=1 and not missing(f.meanest) and f.meanest>0 then 1 else 0 end) as positive_eps1,
         max(case when f.fpi_n=2 and not missing(f.meanest) and f.meanest>0 then 1 else 0 end) as positive_eps2
  from fc_match0 as f group by f.gvkey,f.fyear,f.statpers
  having calculated positive_eps1=1 and calculated positive_eps2=1;
  create table fc_max as
  select f.gvkey,f.fyear,max(f.statpers) as statpers format=date9.
  from fc_ready as f group by f.gvkey,f.fyear;
  create table fc_last0 as
  select a.*
  from fc_match0 as a inner join fc_max as m
    on a.gvkey=m.gvkey and a.fyear=m.fyear and a.statpers=m.statpers;
  create table fc_last as
  select f.gvkey,f.fyear,f.fpi_n,count(*) as nrow,
         count(distinct f.ticker) as nticker,
         count(distinct f.curcode) as ncur,
         count(f.fpedats) as nfpe_obs,
         count(distinct f.fpedats) as nfpe,
         count(distinct f.meanest) as nmean,
         max(f.meanest) as meanest,
         max(f.curcode) as curcode,
         max(f.ticker) as ticker,
         max(f.statpers) as statpers format=date9.,
         max(f.fpedats) as fpedats format=date9.
  from fc_last0 as f group by f.gvkey,f.fyear,f.fpi_n;
  create table fc_unique as
  select f.* from fc_last as f
  where f.nrow=1 and f.nticker=1 and f.ncur=1
    and ((f.fpi_n=0 and f.nfpe_obs=0) or (f.fpi_n>=1 and f.nfpe=1));
  create table fcwide as
  select u.gvkey,u.fyear,
         max(case when u.fpi_n=1 and not missing(u.meanest) and u.meanest>0 then u.meanest end) as eps1,
         max(case when u.fpi_n=2 and not missing(u.meanest) and u.meanest>0 then u.meanest end) as eps2,
         max(case when u.fpi_n=3 and not missing(u.meanest) and u.meanest>0 then u.meanest end) as eps3,
         max(case when u.fpi_n=4 and not missing(u.meanest) and u.meanest>0 then u.meanest end) as eps4,
         max(case when u.fpi_n=5 and not missing(u.meanest) and u.meanest>0 then u.meanest end) as eps5,
         max(case when u.fpi_n=0 and not missing(u.meanest) and u.meanest>0 then u.meanest/100 end) as ltg,
         max(case when u.fpi_n=1 and not missing(u.meanest) and u.meanest<=0 then 1 else 0 end) as neg1,
         max(case when u.fpi_n=2 and not missing(u.meanest) and u.meanest<=0 then 1 else 0 end) as neg2,
         max(case when u.fpi_n=3 and not missing(u.meanest) and u.meanest<=0 then 1 else 0 end) as neg3,
         max(case when u.fpi_n=4 and not missing(u.meanest) and u.meanest<=0 then 1 else 0 end) as neg4,
         max(case when u.fpi_n=5 and not missing(u.meanest) and u.meanest<=0 then 1 else 0 end) as neg5,
         max(case when u.fpi_n=0 and not missing(u.meanest) and u.meanest<=0 then 1 else 0 end) as negltg,
         max(case when u.fpi_n=1 and not missing(u.meanest) then 1 else 0 end) as eps1_seen,
         max(case when u.fpi_n=2 and not missing(u.meanest) then 1 else 0 end) as eps2_seen,
         max(case when u.fpi_n=3 and not missing(u.meanest) then 1 else 0 end) as eps3_seen,
         max(case when u.fpi_n=4 and not missing(u.meanest) then 1 else 0 end) as eps4_seen,
         max(case when u.fpi_n=5 and not missing(u.meanest) then 1 else 0 end) as eps5_seen,
         max(case when u.fpi_n=0 and not missing(u.meanest) then 1 else 0 end) as ltg_seen,
         max(case when u.fpi_n=0 and missing(u.meanest) then 1 else 0 end) as ltg_missing,
         max(case when u.fpi_n=1 then u.fpedats end) as fpe1 format=date9.,
         max(case when u.fpi_n=2 then u.fpedats end) as fpe2 format=date9.,
         max(case when u.fpi_n=3 then u.fpedats end) as fpe3 format=date9.,
         max(case when u.fpi_n=4 then u.fpedats end) as fpe4 format=date9.,
         max(case when u.fpi_n=5 then u.fpedats end) as fpe5 format=date9.,
         count(distinct u.ticker) as nticker,
         count(distinct u.curcode) as ncur,
         min(u.statpers) as forecast_first format=date9.,
         max(u.statpers) as forecast_last format=date9.,
         count(distinct u.fpi_n) as nfpi
  from fc_unique as u group by u.gvkey,u.fyear;
quit;

proc sql;
  select count(*) as firm_years,count(distinct f.gvkey) as firms,
         sum(not missing(f.eps1) and not missing(f.eps2)) as positive_horizon12,
         sum(not missing(f.ltg)) as with_ltg,
         sum(f.ltg_seen=1) as observed_ltg,
         sum(f.ltg_missing=1) as missing_ltg_mean,
         sum(not missing(f.eps3)) as with_eps3,
         sum(not missing(f.eps4)) as with_eps4,
         sum(not missing(f.eps5)) as with_eps5
  from fcwide as f;
quit;

/* Inflation, exact FYE+7 price and latest forecast inputs join 1:1 to annual firms. */
proc sql;
  create table price_join as
  select f.gvkey,f.fyear,f.datadate,
         count(p.price) as nprice,count(distinct p.pricecur) as npricecur,
         count(distinct p.price) as npricevalue,
         max(p.price) as price,max(p.pricecur) as pricecur,
         max(p.ajexdi) as ajexdi,max(p.price_date) as price_date
  from funda3 as f left join prices as p
    on f.gvkey=p.gvkey and f.iid=p.iid and f.target_month=p.price_month
  where f.fyear between 1995 and 2006
  group by f.gvkey,f.fyear,f.datadate;
  create table annual0 as
  select f.*,i.infl_simple,i.infl_med,i.infl_compound,i.infl_raw,
         i.med_month,i.longrun_monthly,i.infl_longrun,i.infl_terminal,i.infl_replaced,
         i.ninfl,
         p.price,p.pricecur,p.ajexdi,p.price_date,p.nprice,
         c.eps1,c.eps2,c.eps3,c.eps4,c.eps5,c.ltg,
         c.neg1,c.neg2,c.neg3,c.neg4,c.neg5,c.negltg,
         c.eps1_seen,c.eps2_seen,c.eps3_seen,c.eps4_seen,c.eps5_seen,
         c.ltg_seen,c.ltg_missing,c.fpe1,c.fpe2,c.fpe3,c.fpe4,c.fpe5,
         c.nticker as forecast_tickers,c.ncur as forecast_currencies,
         c.forecast_first,c.forecast_last,c.nfpi,
         r.retvar,r.n_months,
         case when f.wsstd_seen=1 and ((f.acctstd in ('DI','DA','DT')) ne (f.ws_ifrs=1))
              then 1 else 0 end as ws_conflict
  from funda3 as f
  left join inflation_use as i on f.fic=i.fic and f.fyear=i.fyear
  left join price_join as p on f.gvkey=p.gvkey and f.fyear=p.fyear and f.datadate=p.datadate
  left join fcwide as c on f.gvkey=c.gvkey and f.fyear=c.fyear
  left join retvar as r on f.gvkey=r.gvkey and f.fyear=r.fyear
  where f.fyear between 1995 and 2006;
quit;

data annual0;
  set annual0;
  neg_ltg=negltg;
  drop negltg;
  if not missing(atusd) and atusd>0 then size=log(atusd);
  else size=.;
  if not missing(at) and at>0 and not missing(lt) then leverage=lt/at;
  else leverage=.;
  if not missing(cshoi) and cshoi>0 and not missing(ajexi) and ajexi>0
     and not missing(ceq) then bv0=ceq/(cshoi*ajexi);
  else bv0=.;
  if not missing(price) and price>0 and not missing(pricecur)
     and pricecur=curcd then price_ok=1;
  else price_ok=0;
  if not missing(eps1) and eps1>0 and not missing(eps2) and eps2>0 then forecast_req=1;
  else forecast_req=0;
run;

/* Complete explicit/long-term forecast horizon without replacing observed negative forecasts. */
data annual1;
  set annual0;
  bad_forecast=0;
  if neg1=1 or neg2=1 or neg3=1 or neg4=1 or neg5=1 or neg_ltg=1 then bad_forecast=1;
  if missing(eps3) and neg3=0 and not missing(ltg) and ltg>0 and not missing(eps2) then eps3=eps2*(1+ltg);
  if missing(eps4) and neg4=0 and not missing(ltg) and ltg>0 and not missing(eps3) then eps4=eps3*(1+ltg);
  if missing(eps5) and neg5=0 and not missing(ltg) and ltg>0 and not missing(eps4) then eps5=eps4*(1+ltg);
  if nmiss(eps1,eps2,eps3,eps4,eps5)=0 and min(eps1,eps2,eps3,eps4,eps5)>0
     and bad_forecast=0 then forecast5_ok=1;
  else forecast5_ok=0;
  if not missing(pricecur) and not missing(forecast_currencies)
     and forecast_currencies=1 and price_ok=1 then currency_ok=1;
  else currency_ok=0;
run;

/* Three-year country-year ROE targets for the GLS fade; sector is industrial,
   services, or financial and is based only on historical annual records. */
proc sql;
  create table sectroe as
  select f.fic,f.sector3,f.fyear,median(f.roe) as medroe,count(f.roe) as nroe
  from funda as f
  where not missing(f.sector3) and not missing(f.roe)
  group by f.fic,f.sector3,f.fyear;
  create table targetroe0 as
  select a.gvkey,a.fyear,
         mean(s.medroe) as targetroe,
         count(s.medroe) as nroe_years
  from annual1 as a left join sectroe as s
    on a.fic=s.fic and a.sector3=s.sector3
   and s.fyear between a.fyear-3 and a.fyear-1
  group by a.gvkey,a.fyear;
  create table countryroe as
  select s.fic,s.fyear,median(s.medroe) as countryroe
  from sectroe as s group by s.fic,s.fyear;
  create table targetroe as
  select a.gvkey,a.fyear,
         case when t.nroe_years=3 and not missing(t.targetroe) and t.targetroe>0 then t.targetroe
              when t.nroe_years=3 and not missing(t.targetroe) and t.targetroe<=0 then c.countryroe
              else . end as targetroe,
         t.nroe_years
  from annual1 as a left join targetroe0 as t
    on a.gvkey=t.gvkey and a.fyear=t.fyear
  left join countryroe as c on a.fic=c.fic and c.fyear=a.fyear;
quit;

proc sql;
  create table annual2 as
  select a.*,t.targetroe,t.nroe_years
  from annual1 as a left join targetroe as t
    on a.gvkey=t.gvkey and a.fyear=t.fyear;
quit;

/* Four conventional implied-cost estimates. Root finding uses a bounded bisection
   in a DATA step; no custom estimator or per-observation export is used. */
data coc0;
  set annual2;
  array eps[5] eps1-eps5;
  array bct[6] bct0-bct5;
  array bgls[13] bgls0-bgls12;
  array egls[12] egls1-egls12;
  dps1=payout*eps1;
  r_ct=.; r_ct_signed=.; r_gls=.; r_oj=.; r_oj_signed=.; r_peg=.;
  /* CT uses expected inflation as terminal growth. Apply the cited negative-
     inflation fallback for the primary estimate, while the sensitivity uses
     observed CPI only when it is strictly positive. */
  do ct_input=1 to 2;
    if ct_input=1 then gct=infl_terminal;
    else gct=infl_med;
    rtmp=.;
    if nmiss(gct,payout,bv0,price,eps1,eps2,eps3,eps4,eps5)=0
      and gct>0 and gct<1 and payout>=0 and payout<=1 and bv0>0 and price>0
      and min(of eps1-eps5)>0 then do;
      bct[1]=bv0;
      do h=1 to 5;
        bct[h+1]=bct[h]+eps[h]*(1-payout);
      end;
      lo=max(0.000001,gct+0.000001);
      hi=5;
      if lo<hi then do;
        mid=lo;
        pv=0;
        do h=1 to 5;
          pv+(eps[h]-mid*bct[h])/((1+mid)**h);
        end;
        predlo=bct[1]+pv+(eps[5]-mid*bct[5])*(1+gct)/
                         ((mid-gct)*((1+mid)**5));
        mid=hi;
        pv=0;
        do h=1 to 5;
          pv+(eps[h]-mid*bct[h])/((1+mid)**h);
        end;
        predhi=bct[1]+pv+(eps[5]-mid*bct[5])*(1+gct)/
                         ((mid-gct)*((1+mid)**5));
        flo=predlo-price;
        fhi=predhi-price;
        if flo=0 then rtmp=lo;
        else if fhi=0 then rtmp=hi;
        else if not missing(flo) and not missing(fhi) and flo*fhi<0 then do;
          rootfail=0;
          do iter=1 to 80;
            mid=(lo+hi)/2;
            pv=0;
            do h=1 to 5;
              pv+(eps[h]-mid*bct[h])/((1+mid)**h);
            end;
            predmid=bct[1]+pv+(eps[5]-mid*bct[5])*(1+gct)/
                              ((mid-gct)*((1+mid)**5));
            fmid=predmid-price;
            if missing(fmid) then do;
              rootfail=1;
              leave;
            end;
            else do;
              if not missing(flo) and not missing(fmid) and flo*fmid<=0 then do;
                hi=mid;
                fhi=fmid;
              end;
              else do;
                lo=mid;
                flo=fmid;
              end;
            end;
          end;
          if rootfail=0 then rtmp=(lo+hi)/2;
        end;
      end;
    end;
    if ct_input=1 then r_ct=rtmp;
    else r_ct_signed=rtmp;
  end;

  /* GLS has no CPI term, so its component validity does not use inflation. */
  if nmiss(payout,bv0,price,eps1,eps2,eps3,targetroe)=0
     and payout>=0 and payout<=1 and bv0>0 and price>0
     and eps1>0 and eps2>0 and eps3>0
     and nroe_years=3 then do;
    bgls[1]=bv0;
    egls[1]=eps1; egls[2]=eps2; egls[3]=eps3;
    do h=1 to 3;
      bgls[h+1]=bgls[h]+egls[h]*(1-payout);
    end;
    roe3=egls[3]/bgls[3];
    do h=4 to 11;
      roe_h=roe3+(targetroe-roe3)*(h-3)/9;
      egls[h]=roe_h*bgls[h];
      bgls[h+1]=bgls[h]+egls[h]*(1-payout);
    end;
    egls[12]=targetroe*bgls[12];
    bgls[13]=bgls[12]+egls[12]*(1-payout);
    lo=0.000001;
    hi=5;
    mid=lo;
    pv=0;
    do h=1 to 11;
      pv+(egls[h]-mid*bgls[h])/((1+mid)**h);
    end;
    ri12=egls[12]-mid*bgls[12];
    predlo=bgls[1]+pv+ri12/(mid*((1+mid)**11));
    mid=hi;
    pv=0;
    do h=1 to 11;
      pv+(egls[h]-mid*bgls[h])/((1+mid)**h);
    end;
    ri12=egls[12]-mid*bgls[12];
    predhi=bgls[1]+pv+ri12/(mid*((1+mid)**11));
    flo=predlo-price;
    fhi=predhi-price;
    if flo=0 then r_gls=lo;
    else if fhi=0 then r_gls=hi;
    else if not missing(flo) and not missing(fhi) and flo*fhi<0 then do;
      rootfail=0;
      do iter=1 to 80;
        mid=(lo+hi)/2;
        pv=0;
        do h=1 to 11;
          pv+(egls[h]-mid*bgls[h])/((1+mid)**h);
        end;
        ri12=egls[12]-mid*bgls[12];
        predmid=bgls[1]+pv+ri12/(mid*((1+mid)**11));
        fmid=predmid-price;
        if missing(fmid) then do;
          rootfail=1;
          leave;
        end;
        else do;
          if not missing(flo) and not missing(fmid) and flo*fmid<=0 then do;
            hi=mid;
            fhi=fmid;
          end;
          else do;
            lo=mid;
            flo=fmid;
          end;
        end;
      end;
      if rootfail=0 then r_gls=(lo+hi)/2;
    end;
  end;

  /* OJ uses expected inflation as its long-term growth lower bound. */
  do oj_input=1 to 2;
    if oj_input=1 then glt=infl_terminal;
    else glt=infl_med;
    if nmiss(glt,payout,price,eps1,eps2,ltg)=0 and
       glt>0 and glt<1 and payout>=0 and payout<=1 and
       price>0 and eps1>0 and eps2>0 then do;
      if ltg>0 and eps2>eps1 then do;
        gst=((eps2/eps1-1)+ltg)/2;
        a_oj=(glt+dps1/price)/2;
        disc_oj=a_oj**2+(eps1/price)*(gst-glt);
        if disc_oj>=0 then do;
          rtmp=a_oj+sqrt(disc_oj);
          if rtmp>glt then do;
            if oj_input=1 then r_oj=rtmp;
            else r_oj_signed=rtmp;
          end;
        end;
      end;
    end;
  end;

  /* PEG has no CPI input; keep its own forecast-growth and cost screens. */
  if nmiss(payout,price,eps1,eps2)=0 and
     payout>=0 and payout<=1 and price>0 and eps1>0 and eps2>0 then do;
    if eps2>eps1 then do;
      disc_peg=dps1**2+4*price*(eps2-eps1);
      if disc_peg>=0 then r_peg=(dps1+sqrt(disc_peg))/(2*price);
    end;
  end;

  if not missing(r_ct) and r_ct>=0 and r_ct<=1 then ct_ok=1; else ct_ok=0;
  if not missing(r_ct_signed) and r_ct_signed>=0 and r_ct_signed<=1 then ct_signed_ok=1; else ct_signed_ok=0;
  if not missing(r_gls) and r_gls>=0 and r_gls<=1 then gls_ok=1; else gls_ok=0;
  if not missing(r_oj) and r_oj>=0 and r_oj<=1 then oj_ok=1; else oj_ok=0;
  if not missing(r_oj_signed) and r_oj_signed>=0 and r_oj_signed<=1 then oj_signed_ok=1; else oj_signed_ok=0;
  if not missing(r_peg) and r_peg>=0 and r_peg<=1 then peg_ok=1; else peg_ok=0;
  if ct_ok=1 and gls_ok=1 and oj_ok=1 and peg_ok=1 then coc=mean(r_ct,r_gls,r_oj,r_peg);
  else coc=.;
  if not missing(coc) and coc>=0 and coc<=1 then coc_ok=1; else coc_ok=0;
  if ct_signed_ok=1 and gls_ok=1 and oj_signed_ok=1 and peg_ok=1
     then coc_signed=mean(r_ct_signed,r_gls,r_oj_signed,r_peg);
  else coc_signed=.;
  if not missing(coc_signed) and coc_signed>=0 and coc_signed<=1 then signed_coc_ok=1;
  else signed_coc_ok=0;
  drop h iter mid pv predlo predhi predmid flo fhi fmid lo hi ri12 roe_h rootfail
       a_oj disc_oj disc_peg glt gst ct_input oj_input gct rtmp;
run;

proc sql;
  title 'Signed Li CPI control and estimator-specific terminal inflation support';
  select count(*) as country_year_windows,
         sum(not missing(i.infl_med) and i.infl_med<0) as negative_windows,
         sum(not missing(i.infl_med) and i.infl_med=0) as zero_windows,
         sum(not missing(i.infl_med) and i.infl_med>0) as positive_windows,
         sum(i.infl_replaced=1) as neg_terminal_fallback,
         sum(not missing(i.infl_longrun) and i.infl_longrun<=0) as nonpositive_longrun_medians
  from inflation_use as i;
  select count(*) as input_rows,
         sum(c.price_ok=1) as positive_price_rows,
         sum(c.currency_ok=1) as same_currency_rows,
         sum(c.forecast_req=1) as base_forecast_rows,
         sum(c.forecast5_ok=1) as filled_or_explicit_5y_rows,
         sum(not missing(c.payout)) as payout_rows,
         sum(not missing(c.retvar)) as return_variability_rows,
         sum(not missing(c.infl_med) and c.infl_med<0) as negative_cpi_firmyears,
         sum(not missing(c.infl_med) and c.infl_med=0) as zero_cpi_firmyears,
         sum(not missing(c.infl_med) and c.infl_med>0) as positive_cpi_firmyears,
         sum(c.infl_replaced=1) as terminal_fallback_firmyears,
         sum(c.ct_ok=1) as claus_thomas_rows,
         sum(c.ct_signed_ok=1) as claus_thomas_signed_rows,
         sum(c.gls_ok=1) as gebhardt_rows,
         sum(c.oj_ok=1) as gode_mohanram_rows,
         sum(c.oj_signed_ok=1) as gode_mohanram_signed_rows,
         sum(c.peg_ok=1) as easton_rows,
         sum(c.coc_ok=1) as all_four_rows,
         sum(c.signed_coc_ok=1) as signed_cpi_all_four_rows
  from coc0 as c;
  select c.fyear,count(*) as rows,
         sum(c.ct_ok=1) as ct,sum(c.gls_ok=1) as gls,
         sum(c.oj_ok=1) as oj,sum(c.peg_ok=1) as peg,
         sum(c.coc_ok=1) as all_four
  from coc0 as c group by c.fyear;
quit;

proc means data=coc0 n mean std min p1 p50 p99 max;
  var r_ct r_gls r_oj r_peg coc infl_med infl_simple infl_compound retvar leverage;
run;

/* The union of fully supported firm-years is the basis for the original two-period rule. */
data candidate;
  set coc0;
  if fyear>=1995 and fyear<=2006;
  if not missing(acctstd) and not missing(industry) and not missing(atusd) and atusd>0
     and not missing(infl_med) and not missing(infl_simple) and not missing(infl_compound)
     and not missing(retvar) and n_months=12 and not missing(leverage)
     and not missing(coc) and coc_ok=1 and currency_ok=1
     and not missing(payout) and price_ok=1 and forecast5_ok=1 then complete0=1;
  else complete0=0;
  if not missing(neg1) and neg1=0 and not missing(neg2) and neg2=0 then forecast12=1;
  else forecast12=0;
run;

proc sql;
  create table adop as
  select f.gvkey,
         max(case when f.fyear<2005 and not missing(f.acctstd) then 1 else 0 end) as pre_std_seen,
         max(case when f.fyear<2005 and f.acctstd='DI' then 1 else 0 end) as pre_di,
         max(case when f.fyear<2005 and f.acctstd in ('DI','DA','DT') then 1 else 0 end) as pre_dadt
  from funda as f
  where f.fyear between 1992 and 2004
  group by f.gvkey;
  create table candidate1 as
  select c.*,a.pre_std_seen,a.pre_di,a.pre_dadt,
         case when a.pre_std_seen=1 and a.pre_di=1 then 0
              when a.pre_std_seen=1 and a.pre_di=0 then 1 else . end as mandatory,
         case when a.pre_std_seen=1 and a.pre_dadt=1 then 0
              when a.pre_std_seen=1 and a.pre_dadt=0 then 1 else . end as mandatory_alt,
         (c.fyear>=2005) as post
  from candidate as c left join adop as a on c.gvkey=a.gvkey;
  create table candidate2 as
  select c.*,c.mandatory*c.post as did,
         c.mandatory_alt*c.post as did_alt
  from candidate1 as c
  where c.complete0=1 and not missing(c.mandatory) and not missing(c.mandatory_alt);
  create table period_support as
  select c.gvkey,
         max(case when c.fyear<2005 then 1 else 0 end) as has_pre,
         max(case when c.fyear>=2005 then 1 else 0 end) as has_post,
         count(*) as n_candidate
  from candidate2 as c group by c.gvkey;
  create table common0 as
  select c.*
  from candidate2 as c inner join period_support as p on c.gvkey=p.gvkey
  where p.has_pre=1 and p.has_post=1;
quit;

/* Descriptive row screens and the independent standards conflict flag. */
proc sql;
  select count(*) as complete_rows,count(distinct c.gvkey) as firms,
         sum(c.ws_conflict=1) as ws_conflict_rows,
         sum(c.wsstd_seen=1) as ws_crosscheck_rows,
         count(distinct c.fic) as countries,
         min(c.fyear) as first_fy,max(c.fyear) as last_fy
  from common0 as c;
  select c.fyear,count(*) as rows,count(distinct c.gvkey) as firms,
         sum(c.mandatory=1) as mandatory_rows,
         sum(c.mandatory=0) as voluntary_rows,
         sum(c.ws_conflict=1) as standards_conflicts
  from common0 as c group by c.fyear;
  select c.fic,count(*) as rows,count(distinct c.gvkey) as firms,
         mean(c.coc) as mean_coc,median(c.coc) as median_coc
  from common0 as c group by c.fic;
quit;

/* Record dated positive ADR evidence through issuer-level, contemporaneous issue siblings. */
data sec_hist_cusip;
  set sec.sec_idhist(keep=gvkey iid item itemvalue efffrom effthru
    where=(upcase(strip(item))='CUSIP' and not missing(itemvalue)));
  length clean_cusip $20;
  length cusip8 $8;
  clean_cusip=upcase(compress(strip(itemvalue),'- '));
  if lengthn(clean_cusip)>=8 then cusip8=substr(clean_cusip,1,8);
  if lengthn(cusip8)=8;
  drop clean_cusip;
run;

data sec_hist_exch;
  set cnah.sec_history(keep=gvkey iid item itemvalue effdate thrudate
    where=(upcase(strip(item))='EXCHG' and not missing(itemvalue)));
  if not missing(gvkey) and not missing(iid) and not missing(effdate);
run;

data crspnames;
  set crsp.msenames(keep=permno namedt nameendt shrcd exchcd ncusip);
  length clean_ncusip $8;
  length ncusip8 $8;
  clean_ncusip=upcase(compress(strip(ncusip),'- '));
  if lengthn(clean_ncusip)>=8 then ncusip8=substr(clean_ncusip,1,8);
  if lengthn(ncusip8)=8 and not missing(namedt);
  drop clean_ncusip;
run;

proc sql;
  create table na_sibling0 as
  select distinct c.gvkey,c.iid as home_iid,c.fyear,c.val_month,
         s.iid as na_iid,s.tpci,s.exchg
  from common0 as c inner join cna.secm as s
    on c.gvkey=s.gvkey and intnx('month',s.datadate,0,'end')=c.val_month
  where not missing(s.iid);
  create table na_sibling_agg as
  select gvkey,fyear,count(distinct na_iid) as na_iids,
         max(upcase(strip(tpci))='F') as tpci_f_sibling_positive,
         max(na_iid=home_iid and upcase(strip(tpci))='F') as tpci_f_home_iid_positive
  from na_sibling0 group by gvkey,fyear;
  create table crspadrpos0 as
  select distinct a.gvkey,a.fyear,a.na_iid,a.home_iid,n.permno,n.exchcd,n.shrcd
  from na_sibling0 as a inner join sec_hist_cusip as h
    on a.gvkey=h.gvkey and a.na_iid=h.iid
   and h.efffrom<=a.val_month and (missing(h.effthru) or h.effthru>=a.val_month)
  inner join crspnames as n
    on h.cusip8=n.ncusip8 and n.namedt<=a.val_month
   and (missing(n.nameendt) or n.nameendt>=a.val_month)
  where n.shrcd between 30 and 39 and n.exchcd in (1,2,3);
  create table exchpos as
  select distinct a.gvkey,a.fyear,1 as exchpos
  from crspadrpos0 as a;
  create table exchpos_home as
  select distinct a.gvkey,a.fyear,1 as exchpos_home
  from crspadrpos0 as a
  where a.na_iid=a.home_iid;
  create table ds_val_link0 as
  select c.gvkey,c.fyear,c.val_month,c.wscode,l.InfoCode,l.startdate,l.enddate,
         l.coderank,l.inforank
  from common0 as c inner join wsl.ds2ws_linktable as l
    on c.wscode=l.code and l.coderank=1 and l.inforank=1
   and l.startdate<=c.val_month and (missing(l.enddate) or l.enddate>=c.val_month);
  create table dsadrpos0 as
  select distinct l.gvkey,l.fyear,d.InfoCode,d.TypeCode,d.DsSecName,
         d.PrimExchMnem,d.DsCmpyCode,d.Region,d.ISIN
  from ds_val_link0 as l inner join dsn.wrds_ds_names as d
    on l.InfoCode=d.InfoCode and d.StartDate<=l.val_month
   and (missing(d.EndDate) or d.EndDate>=l.val_month)
  where upcase(strip(d.TypeCode))='ADR';
  create table dspos as
  select d.gvkey,d.fyear,
         max(index(upcase(DsSecName),'144A')>0) as pp_label,
         max(upcase(strip(PrimExchMnem))='OTC') as otc_venue_label,
         1 as adr_label_seen
  from dsadrpos0 as d group by d.gvkey,d.fyear;
  create table ds_company0 as
  select distinct c.gvkey,c.fyear,c.val_month,d.DsCmpyCode
  from common0 as c inner join wsl.ds2ws_linktable as l
    on c.wscode=l.code and l.coderank=1 and l.inforank=1
   and l.startdate<=c.val_month and (missing(l.enddate) or l.enddate>=c.val_month)
  inner join dsn.wrds_ds_names as d
    on l.InfoCode=d.InfoCode and d.StartDate<=c.val_month
   and (missing(d.EndDate) or d.EndDate>=c.val_month)
  where not missing(d.DsCmpyCode);
  create table ds_company_cnt as
  select gvkey,fyear,count(distinct DsCmpyCode) as n_ds_company
  from ds_company0 group by gvkey,fyear;
  create table ds_company1 as
  select x.*
  from ds_company0 as x inner join ds_company_cnt as n
    on x.gvkey=n.gvkey and x.fyear=n.fyear
  where n.n_ds_company=1;
  create table ds_company_sibling0 as
  select distinct c.gvkey,c.fyear,c.val_month,c.DsCmpyCode,
         d.InfoCode,d.Region,d.TypeCode,d.DsSecName,d.PrimExchMnem,d.ISIN
  from ds_company1 as c inner join dsn.wrds_ds_names as d
    on c.DsCmpyCode=d.DsCmpyCode and d.StartDate<=c.val_month
   and (missing(d.EndDate) or d.EndDate>=c.val_month)
  where upcase(strip(d.TypeCode))='ADR';
  create table ds_company_agg as
  select gvkey,fyear,count(distinct InfoCode) as dated_adr_quotes,
         max(upcase(strip(Region)) in ('US','USA')) as us_region_adr_positive,
         max(index(upcase(DsSecName),'144A')>0) as pp_144a_label_positive,
         max(upcase(strip(PrimExchMnem))='OTC') as otc_label_positive
  from ds_company_sibling0 group by gvkey,fyear;
  create table ds_security_sibling0 as
  select distinct a.gvkey,a.fyear,a.na_iid,a.val_month,h.cusip8,
         d.InfoCode,d.Region,d.TypeCode,d.DsSecName,d.PrimExchMnem,d.ISIN
  from na_sibling0 as a inner join sec_hist_cusip as h
    on a.gvkey=h.gvkey and a.na_iid=h.iid
   and h.efffrom<=a.val_month and (missing(h.effthru) or h.effthru>=a.val_month)
  inner join dsn.wrds_ds_names as d
    on lengthn(strip(d.ISIN))=12 and upcase(substr(strip(d.ISIN),1,2))='US'
   and upcase(substr(strip(d.ISIN),3,8))=h.cusip8
   and d.StartDate<=a.val_month and (missing(d.EndDate) or d.EndDate>=a.val_month)
  where upcase(strip(d.TypeCode))='ADR';
  create table ds_security_agg as
  select gvkey,fyear,count(distinct InfoCode) as dated_adr_quotes,
         max(upcase(strip(Region)) in ('US','USA')) as us_region_adr_positive,
         max(index(upcase(DsSecName),'144A')>0) as pp_144a_label_positive,
         max(upcase(strip(PrimExchMnem))='OTC') as otc_label_positive
  from ds_security_sibling0 group by gvkey,fyear;
quit;

proc sql;
  title 'Dated ADR positives across all North American issue siblings';
  select count(*) as firm_years,
         count(distinct c.gvkey) as firms,
         sum(not missing(e.exchpos)) as dated_crsp_exchange_positive,
         sum(not missing(eh.exchpos_home)) as dated_crsp_exchange_home_iid,
         sum(a.tpci_f_sibling_positive=1) as monthly_tpci_f_sibling_positive,
         sum(a.tpci_f_home_iid_positive=1) as monthly_tpci_f_home_iid,
         sum(a.na_iids>0) as with_na_issue_month,
         sum(a.na_iids>1) as with_multiple_na_iids,
         sum(d.pp_label=1) as direct_144a_name_positive,
         sum(d.otc_venue_label=1) as direct_otc_name_positive,
         sum(dc.us_region_adr_positive=1) as sibling_us_adr_name_positive,
         sum(dc.pp_144a_label_positive=1) as sibling_144a_name_positive,
         sum(dc.otc_label_positive=1) as sibling_otc_label_positive,
         sum(ds.us_region_adr_positive=1) as dated_cusip_us_adr_positive,
         sum(ds.pp_144a_label_positive=1) as dated_cusip_144a_name_positive,
         sum(ds.otc_label_positive=1) as dated_cusip_otc_label_positive,
         sum(n.n_ds_company=1) as unique_ds_company_code,
         sum(n.n_ds_company>1) as ambiguous_ds_company_code
  from common0 as c
  left join exchpos as e on c.gvkey=e.gvkey and c.fyear=e.fyear
  left join exchpos_home as eh on c.gvkey=eh.gvkey and c.fyear=eh.fyear
  left join na_sibling_agg as a on c.gvkey=a.gvkey and c.fyear=a.fyear
  left join dspos as d on c.gvkey=d.gvkey and c.fyear=d.fyear
  left join ds_company_agg as dc on c.gvkey=dc.gvkey and c.fyear=dc.fyear
  left join ds_security_agg as ds on c.gvkey=ds.gvkey and c.fyear=ds.fyear
  left join ds_company_cnt as n on c.gvkey=n.gvkey and c.fyear=n.fyear;
  select c.fyear,count(*) as firm_years,
         sum(not missing(e.exchpos)) as dated_crsp_exchange_positive,
         sum(a.tpci_f_sibling_positive=1) as monthly_tpci_f_sibling_positive,
         sum(d.pp_label=1) as direct_144a_name_positive,
         sum(d.otc_venue_label=1) as direct_otc_name_positive,
         sum(dc.us_region_adr_positive=1) as sibling_us_adr_name_positive,
         sum(dc.pp_144a_label_positive=1) as sibling_144a_name_positive,
         sum(dc.otc_label_positive=1) as sibling_otc_label_positive,
         sum(ds.us_region_adr_positive=1) as dated_cusip_us_adr_positive,
         sum(ds.pp_144a_label_positive=1) as dated_cusip_144a_name_positive,
         sum(ds.otc_label_positive=1) as dated_cusip_otc_label_positive
  from common0 as c
  left join exchpos as e on c.gvkey=e.gvkey and c.fyear=e.fyear
  left join na_sibling_agg as a on c.gvkey=a.gvkey and c.fyear=a.fyear
  left join dspos as d on c.gvkey=d.gvkey and c.fyear=d.fyear
  left join ds_company_agg as dc on c.gvkey=dc.gvkey and c.fyear=dc.fyear
  left join ds_security_agg as ds on c.gvkey=ds.gvkey and c.fyear=ds.fyear
  group by c.fyear;
  select count(*) as exchange_supported_rows,
         count(distinct c.gvkey) as exchange_supported_firms,
         count(distinct c.fic) as exchange_supported_countries,
         min(c.fyear) as first_year,max(c.fyear) as last_year,
         sum(c.mandatory=1) as mandatory_rows,
         sum(c.mandatory=0) as voluntary_rows,
         sum(c.post=0) as pre_rows,sum(c.post=1) as post_rows,
         sum(c.did=0) as did_zero_rows,sum(c.did=1) as did_one_rows
  from common0 as c inner join exchpos as e
    on c.gvkey=e.gvkey and c.fyear=e.fyear;
  select c.fyear,c.mandatory,c.post,c.did,count(*) as firm_years,
         count(distinct c.gvkey) as firms
  from common0 as c inner join exchpos as e
    on c.gvkey=e.gvkey and c.fyear=e.fyear
  group by c.fyear,c.mandatory,c.post,c.did;
quit;

proc sql;
  create table common0_adr as
  select c.*,e.exchpos as adr_exch_positive
  from common0 as c left join exchpos as e
    on c.gvkey=e.gvkey and c.fyear=e.fyear;
quit;
data common0;
  set common0_adr;
run;

/* Final, row-safe, pooled percentile winsorization (size excluded by the paper). */
proc univariate data=common0 noprint;
  var coc;
  output out=cutcoc pctlpts=1 99 pctlpre=coc_ pctlname=p1 p99;
run;
proc univariate data=common0 noprint;
  var retvar;
  output out=cutret pctlpts=1 99 pctlpre=ret_ pctlname=p1 p99;
run;
proc univariate data=common0 noprint;
  var leverage;
  output out=cutlev pctlpts=1 99 pctlpre=lev_ pctlname=p1 p99;
run;

data cuts;
  merge cutcoc cutret cutlev;
run;

proc sql;
  create table common1 as
  select c.*,x.coc_p1,x.coc_p99,x.ret_p1,x.ret_p99,x.lev_p1,x.lev_p99
  from common0 as c,cuts as x;
quit;

data common1;
  set common1;
  if coc<coc_p1 then coc_w=coc_p1; else if coc>coc_p99 then coc_w=coc_p99; else coc_w=coc;
  if retvar<ret_p1 then retvar_w=ret_p1; else if retvar>ret_p99 then retvar_w=ret_p99; else retvar_w=retvar;
  if leverage<lev_p1 then lev_w=lev_p1; else if leverage>lev_p99 then lev_w=lev_p99; else lev_w=leverage;
  if not missing(coc) and not missing(retvar) and not missing(leverage)
     and not missing(infl_med) and not missing(size) and not missing(industry)
     and not missing(mandatory) then reg_eligible=1;
  else reg_eligible=0;
run;

proc sql;
  select count(*) as baseline_rows,count(distinct c.gvkey) as baseline_firms,
         count(distinct c.fic) as countries,
         min(c.fyear) as first_fy,max(c.fyear) as last_fy,
         sum(c.ws_conflict=1) as ws_conflicts
  from common1 as c where c.reg_eligible=1;
  select c.fyear,count(*) as rows,count(distinct c.gvkey) as firms
  from common1 as c where c.reg_eligible=1 group by c.fyear;
  select c.fic,count(*) as rows,count(distinct c.gvkey) as firms,
         mean(c.coc_w) as mean_coc,median(c.coc_w) as median_coc
  from common1 as c where c.reg_eligible=1 group by c.fic;
quit;

data out.ifrs_coe;
  set common1;
  if reg_eligible=1;
  length country $3;
  format datadate val_month target_month price_date forecast_first forecast_last date9.;
  country=fic;
  label gvkey='Firm' fyear='Fiscal year'
        mandatory='Mandatory IFRS adopter' post='Post adoption period'
        did='Mandatory adopter × post adoption'
        adr_exch_positive='Dated positive U.S. exchange ADR evidence'
        infl_med='Signed next-year inflation control'
        infl_terminal='Terminal inflation input' size='Firm size'
        retvar_w='Return variability' lev_w='Leverage'
        coc_w='Cost of equity'
        r_ct='Claus–Thomas cost of equity'
        r_ct_signed='Claus–Thomas cost of equity, signed CPI'
        r_gls='Gebhardt–Lee–Swaminathan cost of equity'
        r_oj='Gode–Mohanram cost of equity'
        r_oj_signed='Gode–Mohanram cost of equity, signed CPI'
        r_peg='Easton cost of equity';
  keep gvkey fyear fic loc country industry mandatory mandatory_alt post did did_alt
       coc coc_w coc_signed signed_coc_ok r_ct r_ct_signed r_gls r_oj r_oj_signed r_peg
       ct_ok ct_signed_ok gls_ok oj_ok oj_signed_ok peg_ok
         eps1 eps2 eps3 eps4 eps5 ltg eps1_seen eps2_seen eps3_seen eps4_seen eps5_seen
         ltg_seen ltg_missing neg_ltg fpe1 fpe2 fpe3 fpe4 fpe5
                infl_med infl_raw infl_terminal infl_longrun longrun_monthly med_month infl_replaced
         infl_simple infl_compound datadate val_month target_month price_date
         curcd pricecur forecast_first forecast_last forecast_currencies nfpi
       size retvar retvar_w leverage lev_w ws_conflict wsstd_seen ws_ifrs
       price ajexi ajexdi targetroe nroe_years atusd wscode sec_unique
       adr_exch_positive
       pre_std_seen pre_di pre_dadt forecast_req forecast5_ok currency_ok
       price_ok n_months payout payout3 wsstd;
run;

proc sql;
  select count(*) as final_observations,count(distinct o.gvkey) as final_firms,
         count(distinct o.fic) as countries,
         min(o.fyear) as first_fy,max(o.fyear) as last_fy
  from out.ifrs_coe as o;
  select sum(o.ct_ok=1) as n_ct,sum(o.gls_ok=1) as n_gls,
         sum(o.oj_ok=1) as n_oj,sum(o.peg_ok=1) as n_peg,
         count(o.coc_w) as n_all_four
  from out.ifrs_coe as o;
  select o.fyear,count(*) as observations,count(distinct o.gvkey) as firms,
         sum(o.mandatory=1) as mandatory,sum(o.mandatory=0) as voluntary
  from out.ifrs_coe as o group by o.fyear;
quit;

proc means data=out.ifrs_coe n mean std p1 p25 p50 p75 p99 min max;
  var coc_w coc_signed r_ct r_ct_signed r_gls r_oj r_oj_signed r_peg
      mandatory post did infl_med infl_terminal infl_longrun size retvar_w lev_w;
run;

libname wb clear;
libname cg clear;
libname cgs clear;
libname ibes clear;
libname dspr clear;
libname ws clear;
libname wsl clear;
libname crsp clear;
libname sec clear;
libname cna clear;
libname cnah clear;
libname dsn clear;
libname out clear;
