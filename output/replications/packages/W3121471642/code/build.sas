options errorabend nocenter nodate nonumber linesize=180 pagesize=90;

libname ib "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname ws "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname cg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname na "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname gs "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/security" access=readonly;
libname sh "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname cr "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname fx "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global/currency" access=readonly;
libname idg "%sysget(ACCTREPL_SAS_ROOT)/ibes/guidance" access=readonly;
libname out "data";

%let pyok=0;
filename pysmk pipe "python -B scripts/fpi_directory.py --smoke";
data _null_;
  length line $200;
  infile pysmk lrecl=200 truncover;
  input line $char200.;
  if strip(line)="OK" then call symputx("pyok",1,"g");
run;
filename pysmk clear;
data _null_;
  if symget("pyok") ne "1" then do;
    putlog "ERROR: SEC directory Python pipe smoke check failed";
    abort cancel;
  end;
run;

%macro build_year(obs_year);
%if &obs_year=1996 %then %let expected_dir_rows=345;
%if &obs_year=1997 %then %let expected_dir_rows=406;
%if &obs_year=1998 %then %let expected_dir_rows=466;
filename pydir pipe "python -B scripts/fpi_directory.py &obs_year";
data fpi_dir;
  length page 8 country $40 company $300 market $40;
  infile pydir dsd dlm="," firstobs=2 lrecl=4096 truncover;
  input page :best12. country :$40. company :$300. market :$40.;
  if not missing(country) and not missing(company);
run;
filename pydir clear;
data _null_;
  if _n_=1 then do;
    if 0 then set fpi_dir nobs=nrows;
    if nrows ne &expected_dir_rows then do;
      putlog "ERROR: SEC directory output row count does not match verified year evidence";
      abort cancel;
    end;
    stop;
  end;
run;
/* Table 1 defines the paper's 28-country geography. The parsed SEC roster
   covers its 26 non-Canada/Israel country labels; the article's p. 8 direct
   listing rule supplies Canada and Israel. This flag is assigned pre-outcome. */
data fpi_country0;
  set fpi_dir(keep=country market);
  if index(upcase(market),"DEBT")=0 and
     (index(upcase(market),"NYSE")>0 or index(upcase(market),"AMEX")>0
      or index(upcase(market),"NMS")>0 or index(upcase(market),"NASDAQ")>0
      or index(upcase(market),"SMCAP")>0);
  country=upcase(strip(country));
  if country="KOREA" then country="KOREA (SOUTH)";
  country_supported=1;
  keep country country_supported;
run;
data direct_country;
  length country $40 country_supported 8;
  country="CANADA"; country_supported=1; output;
  country="ISRAEL"; country_supported=1; output;
run;
data country0;
  set fpi_country0 direct_country;
run;
proc sort data=country0 out=countryok nodupkey;
  by country;
run;
proc sql;
  select count(distinct country) as sec_directory_countries
  from fpi_country0;
  select count(*) as supported_paper_countries
  from countryok;
quit;
filename dircsv "data/fpi_directory.csv";
data _null_;
  set fpi_dir;
  file dircsv dsd dlm="," lrecl=32767;
  if _n_=1 then put "page,country,company,market";
  put page country company market;
run;
filename dircsv clear;
proc sql;
  select count(*) as directory_rows,
         count(distinct country) as directory_countries
  from fpi_dir;
  select country, count(*) as detail_rows
  from fpi_dir group by country order by country;
quit;
data ib0;
  set ib.statsum_epsint(keep=ticker cusip statpers fpedats fiscalp measure fpi estflag usfirm numest medest actual curcode curr_act);
  where year(fpedats)=&obs_year and intck("month",statpers,fpedats)=1
    and fiscalp="ANN" and measure="EPS" and fpi="1" and estflag="P" and usfirm=0;
  if missing(ticker) or lengthn(cusip) ne 8 or numest<=0 or missing(numest)
    or missing(medest) or missing(actual) or missing(curcode) or missing(curr_act) then delete;
  length sed6 $6;
  sed6=substr(upcase(cusip),3,6);
  fym=intnx("month",fpedats,0,"end");
run;
proc sql;
  select count(*) as ibes_primary_rows, count(distinct ticker) as ibes_tickers,
         count(distinct cusip) as ibes_security_ids
  from ib0;
quit;

data fnd0;
  set ws.wrds_ws_funda(keep=code year_ freq seq item5350 item2999 item7230 item6004 item6006 item6008 item6038);
  where year_ between %eval(&obs_year-3) and &obs_year and freq="A";
  if missing(code) or missing(item5350) or year(item5350) ne year_ then delete;
  length sedol $7 sed6 $6 isin $12 ibticker $40 cusip8 $8;
  sedol=upcase(strip(item6006));
  sed6=substr(sedol,1,6);
  isin=upcase(strip(item6008));
  if lengthn(item6004)>=8 then cusip8=upcase(substr(strip(item6004),1,8));
  ibticker=upcase(strip(item6038));
  fym=intnx("month",item5350,0,"end");
run;
data wcomp0;
  set ws.wrds_ws_company(keep=code item6001 item6006 item6008 item6026 item6038 item7021);
  if missing(code) then delete;
  length ws_name $200 country $40 company_sed $7 company_isin $12 ws_ticker $40;
  ws_name=strip(item6001);
  country=upcase(strip(item6026));
  company_sed=upcase(strip(item6006));
  company_isin=upcase(strip(item6008));
  ws_ticker=upcase(strip(item6038));
  sic=item7021;
run;
data ibus0;
  set ib.statsum_epsus(keep=ticker cusip statpers fpedats fiscalp measure fpi estflag usfirm numest medest actual curcode curr_act);
  where year(fpedats)=&obs_year and intck("month",statpers,fpedats)=1
    and fiscalp="ANN" and measure="EPS" and fpi="1" and estflag="P" and usfirm=1;
  if missing(ticker) or lengthn(cusip) ne 8 or numest<=0 or missing(numest)
    or missing(medest) or missing(actual) then delete;
run;
proc sql;
  create table wcomp_n as
  select code, count(*) as nrow
  from wcomp0 group by code;
  create table wcomp as
  select a.* from wcomp0 a inner join wcomp_n b on a.code=b.code
  where b.nrow=1;
  create table idraw as
  select distinct i.ticker, i.cusip, i.statpers, i.fpedats, i.numest,
         i.medest, i.actual, i.curcode, i.curr_act,
         f.code, f.item5350 as fund_fye, f.item7230 as assets_usd,
         f.sedol as fund_sedol, f.isin as fund_isin, f.ibticker as fund_ticker,
         h.gvkey, h.iid, h.efffrom, h.effthru,
         c.ws_name, c.country, c.sic,
         g.isin as g_isin, g.sedol as g_sedol, g.excntry as home_cntry, g.dldtei as delist_date,
         (not missing(f.isin) and strip(f.isin)=strip(g.isin)) as isin_ok,
         (not missing(f.sedol) and strip(f.sedol)=strip(g.sedol)) as sed_ok,
         (not missing(f.ibticker) and f.ibticker=upcase(strip(i.ticker))) as tic_ok
  from ib0 i
  inner join fnd0 f on f.year_=&obs_year and f.fym=i.fym and f.sed6=i.sed6
  inner join sh.sec_idhist h on upcase(h.item)="SEDOL"
    and upcase(strip(h.itemvalue))=upcase(strip(f.sedol))
    and h.efffrom<=i.statpers and (missing(h.effthru) or h.effthru>=i.fpedats)
  inner join wcomp c on c.code=f.code
  inner join gs.g_security g on g.gvkey=h.gvkey and g.iid=h.iid
  where f.item7230>0 and g.excntry not in ("","USA")
    and (missing(g.dldtei) or g.dldtei>=i.fpedats)
    and not missing(c.country) and not missing(c.sic);
  create table histcus as
  select gvkey,iid,item,itemvalue,efffrom,effthru,
         upcase(substr(strip(itemvalue),1,8)) as ncusip length=8
  from sh.sec_idhist
  where upcase(item)="CUSIP" and not missing(efffrom)
    and efffrom<="31DEC&obs_year"d
    and (missing(effthru) or effthru>="01JAN&obs_year"d)
    and lengthn(itemvalue)>=8;
  create table canraw as
  select distinct i.ticker,i.cusip,i.statpers,i.fpedats,i.numest,
         i.medest,i.actual,i.curcode,i.curr_act,
         f.code,f.item5350 as fund_fye,f.item7230 as assets_usd,
         f.sedol as fund_sedol,f.isin as fund_isin,f.ibticker as fund_ticker,
         h.gvkey,h.iid,h.efffrom,h.effthru,c.ws_name,c.country,c.sic,
         "" as g_isin length=12,"" as g_sedol length=7,
         "CAN" as home_cntry length=3,. as delist_date,
         0 as isin_ok,0 as sed_ok,
         (not missing(f.ibticker) and f.ibticker=upcase(strip(i.ticker))) as tic_ok
  from ib0 i inner join fnd0 f on f.year_=&obs_year and f.fym=i.fym
    and f.cusip8=i.cusip
  inner join histcus h on h.ncusip=i.cusip and h.efffrom<=i.statpers
    and (missing(h.effthru) or h.effthru>=i.fpedats)
  inner join sh.security s on s.gvkey=h.gvkey and s.iid=h.iid and s.excntry="CAN"
  inner join wcomp c on c.code=f.code and c.country="CANADA"
  where f.item7230>0 and (missing(s.dldtei) or s.dldtei>=i.fpedats)
    and not missing(c.sic);
  create table canus as
  select distinct a.gvkey,b.ticker,b.cusip,b.statpers,b.fpedats
  from canraw a inner join ibus0 b on a.ticker=b.ticker and a.cusip=b.cusip
    and a.statpers=b.statpers and a.fpedats=b.fpedats;
  select count(*) as canada_int_us_matches,
         count(distinct gvkey) as canada_int_us_firms
  from canus;
  create table idraw_all as
  select * from idraw
  union all
  select * from canraw;
  create table iduniq_g as
  select gvkey, count(*) as n from idraw_all group by gvkey;
  create table iduniq_c as
  select code, count(*) as n from idraw_all group by code;
  create table iduniq_t as
  select ticker, count(*) as n from idraw_all group by ticker;
  create table idu as
  select a.* from idraw_all a
    inner join iduniq_g g on a.gvkey=g.gvkey and g.n=1
    inner join iduniq_c c on a.code=c.code and c.n=1
    inner join iduniq_t t on a.ticker=t.ticker and t.n=1;
  select count(*) as linked_rows, count(distinct gvkey) as linked_firms,
         count(distinct code) as linked_worldscope_codes,
         count(distinct ticker) as linked_ibes_tickers
  from idraw_all;
  select country,count(*) as rows,count(distinct gvkey) as firms
  from idraw_all group by country order by country;
  select count(*) as unambiguous_firms from idu;
quit;

data us0;
  set cr.msenames(keep=permno namedt nameendt ncusip shrcd exchcd comnam);
  where exchcd in (1,2,3) and namedt<="31DEC&obs_year"d and nameendt>="31DEC&obs_year"d;
  if not (shrcd in (10,11,12) or (shrcd>=30 and shrcd<=39)) then delete;
  if lengthn(ncusip) ne 8 then delete;
  ncusip=upcase(strip(ncusip));
run;
data cusip0;
  set sh.sec_idhist(keep=gvkey iid item itemvalue efffrom effthru);
  where upcase(item)="CUSIP" and efffrom<="31DEC&obs_year"d
    and (missing(effthru) or effthru>="31DEC&obs_year"d);
  if lengthn(itemvalue)<8 then delete;
  length ncusip $8;
  ncusip=upcase(substr(strip(itemvalue),1,8));
run;
proc sql;
  create table usraw as
  select distinct h.gvkey, h.iid, u.permno, u.ncusip, u.shrcd,
         u.exchcd, u.comnam, u.namedt, u.nameendt
  from us0 u inner join cusip0 h on u.ncusip=h.ncusip;
  create table uscnt as
  select gvkey, count(distinct permno) as n_us
  from usraw group by gvkey;
  create table usdr as
  select distinct gvkey, permno from usraw where shrcd>=30 and shrcd<=39;
  create table drcnt as
  select gvkey, count(*) as n_dr from usdr group by gvkey;
  create table cprep as
  select a.gvkey, a.country, a.ws_name,
         coalesce(b.n_us,0) as n_us, coalesce(d.n_dr,0) as n_dr,
         a.isin_ok, a.sed_ok,
         u.permno, u.shrcd, u.exchcd, u.comnam
  from idu a left join uscnt b on a.gvkey=b.gvkey
    left join drcnt d on a.gvkey=d.gvkey
    left join usraw u on a.gvkey=u.gvkey;
quit;
filename candcsv "data/candidates.csv";
data _null_;
  set cprep;
  file candcsv dsd dlm="," lrecl=32767;
  if _n_=1 then put "gvkey,country,ws_name,n_us,n_dr,isin_ok,sed_ok,permno,shrcd,exchcd,comnam";
  put gvkey country ws_name n_us n_dr isin_ok sed_ok permno shrcd exchcd comnam;
run;
filename candcsv clear;
%let classok=0;
filename cpipe pipe "python -B scripts/adr_classify.py data/candidates.csv data/fpi_directory.csv data/classified.csv";
data _null_;
  length line $300;
  infile cpipe lrecl=300 truncover;
  input line $char300.;
  if index(line,"CLASSIFIED")=1 then do;
    call symputx("classok",1,"l");
    putlog "NOTE: " line;
  end;
run;
filename cpipe clear;
data _null_;
  if symget("classok") ne "1" then do;
    putlog "ERROR: dated listing classification did not complete";
    abort cancel;
  end;
run;
data adrclass;
  length gvkey $6 list_status $40;
  infile "data/classified.csv" dsd dlm="," firstobs=2 lrecl=1000 truncover;
  input gvkey :$6. xlist :best12. xlist_strict :best12.
        direct_listing :best12. list_status :$40. name_total :best12.
        name_us :best12. name_home :best12.;
run;
proc sql;
  select list_status, count(*) as firms, sum(xlist=1) as listed,
         sum(xlist=0) as controls, sum(missing(xlist)) as unresolved
  from adrclass group by list_status order by list_status;
  select country, xlist, count(*) as firms
  from cprep left join adrclass on cprep.gvkey=adrclass.gvkey
  group by country, xlist order by country, xlist;
quit;

data hws0;
  set ws.wrds_ws_stock(keep=code year_ seq date_ item5201 item5202 item5192 item5085 freq);
  where freq="A" and year_ between %eval(&obs_year-3) and %eval(&obs_year-1);
  if missing(code) or missing(item5202) then delete;
run;
proc sql;
  create table ws_hist0 as
  select u.gvkey, u.code, u.fpedats, u.statpers, f.year_, f.item5350,
         f.seq, v.date_ as stock_date, v.item5202 as ws_eps
  from idu u inner join fnd0 f on u.code=f.code and f.year_ between %eval(&obs_year-3) and %eval(&obs_year-1)
    and intck("month",f.item5350,u.fpedats)=12*(&obs_year-f.year_)
  inner join hws0 v on f.code=v.code and f.year_=v.year_ and f.seq=v.seq
  where f.item5350<=v.date_ and v.date_<=u.statpers;
  /* DATE_ is a conservative observed-date cutoff, not the fiscal-period key.
     Keep a separate same-period, same-SEQ panel without that availability gate. */
  create table ws_hist_nd0 as
  select u.gvkey, u.code, u.fpedats, u.statpers, f.year_, f.item5350,
         f.seq, v.date_ as stock_date, v.item5202 as ws_eps
  from idu u inner join fnd0 f on u.code=f.code and f.year_ between %eval(&obs_year-3) and %eval(&obs_year-1)
    and intck("month",f.item5350,u.fpedats)=12*(&obs_year-f.year_)
  inner join hws0 v on f.code=v.code and f.year_=v.year_ and f.seq=v.seq
  where f.item5350<=u.statpers;
  create table ws_hist_n as
  select gvkey, count(*) as nrow, count(distinct year_) as nyear,
         count(distinct ws_eps) as neps
  from ws_hist0 group by gvkey;
  create table ws_hist as
  select a.* from ws_hist0 a inner join ws_hist_n b on a.gvkey=b.gvkey
  where b.nrow=3 and b.nyear=3 and b.neps>1;
  create table ws_hist_nd_n as
  select gvkey, count(*) as nrow, count(distinct year_) as nyear,
         count(distinct ws_eps) as neps
  from ws_hist_nd0 group by gvkey;
  create table ws_hist_nd as
  select a.* from ws_hist_nd0 a inner join ws_hist_nd_n b on a.gvkey=b.gvkey
  where b.nrow=3 and b.nyear=3 and b.neps>1;
  select count(distinct gvkey) as firms_with_3y_worldscope_eps
  from ws_hist;
  select count(distinct gvkey) as ws_firms_nodate
  from ws_hist_nd;
quit;

proc sql noprint;
  select distinct quote(strip(gvkey)) into :glist separated by ","
  from idu where country ne "CANADA";
  select distinct quote(strip(gvkey)) into :canlist separated by ","
  from idu where country="CANADA";
quit;
%let glist_length=%length(%superq(glist));
%let canlist_length=%length(%superq(canlist));
data _null_;
  global_length=&glist_length;
  canada_length=&canlist_length;
  putlog "NOTE: GVKEY macro-list lengths=" global_length canada_length;
  if global_length>65534 or canada_length>65534 then do;
    putlog "ERROR: daily price GVKEY list exceeds the SAS macro limit";
    abort cancel;
  end;
  stop;
run;
data dailyg;
  set cg.g_secd(keep=gvkey iid datadate prccd trfd curcdd ajexdi qunit monthend);
  where gvkey in (&glist) and datadate between "01JAN%eval(&obs_year-4)"d and "31DEC&obs_year"d;
  if prccd<=0 or ajexdi<=0 or qunit<=0 or missing(curcdd) then delete;
  length daily_src $1;
  daily_src="G";
run;
data dailyn;
  set na.secd(keep=gvkey iid datadate prccd trfd curcdd ajexdi);
  where gvkey in (&canlist) and datadate between "01JAN%eval(&obs_year-4)"d and "31DEC&obs_year"d;
  if prccd<=0 or ajexdi<=0 or missing(curcdd) then delete;
  length daily_src $1;
  qunit=1;
  monthend=0;
  daily_src="N";
run;
data daily0;
  set dailyg dailyn;
run;
proc sql;
  create table p0 as
  select u.gvkey, u.iid, u.statpers, d.datadate, d.prccd, d.trfd,
         d.curcdd, d.ajexdi, d.qunit
  from idu u inner join daily0 d on u.gvkey=d.gvkey and u.iid=d.iid
  where intck("month",u.statpers,d.datadate)=0 and d.datadate<=u.statpers;
  create table pdate as
  select gvkey, max(datadate) as price_date format=date9.
  from p0 group by gvkey;
  create table p1 as
  select a.* from p0 a inner join pdate b on a.gvkey=b.gvkey and a.datadate=b.price_date;
  create table sraw as
  select u.gvkey, u.fpedats, intck("month",u.fpedats,d.datadate) as off,
         d.datadate, d.prccd, d.trfd, d.curcdd, d.ajexdi, d.qunit,
         d.monthend,d.daily_src,
         d.prccd*d.trfd/(d.qunit*d.ajexdi) as total_index
  from idu u inner join daily0 d on u.gvkey=d.gvkey and u.iid=d.iid
  where d.trfd>0 and intck("month",u.fpedats,d.datadate) between -48 and -12;
  create table seriesg as
  select gvkey,fpedats,off,datadate,prccd,trfd,curcdd,ajexdi,qunit,total_index
  from sraw where daily_src="G" and monthend=1;
  create table nmonth as
  select gvkey,off,max(datadate) as datadate format=date9.
  from sraw where daily_src="N" group by gvkey,off;
  create table seriesn as
  select a.gvkey,a.fpedats,a.off,a.datadate,a.prccd,a.trfd,a.curcdd,
         a.ajexdi,a.qunit,a.total_index
  from sraw a inner join nmonth b on a.gvkey=b.gvkey and a.off=b.off
    and a.datadate=b.datadate where a.daily_src="N";
  create table series0 as
  select * from seriesg union all select * from seriesn;
  create table sercheck as
  select gvkey, count(*) as nlevel, count(distinct off) as noff,
         count(distinct curcdd) as ncur, count(distinct qunit) as nunit,
         min(qunit) as minunit, count(distinct total_index) as nindex
  from series0 group by gvkey;
quit;
proc sort data=series0 out=series;
  by gvkey off;
run;
data retm0;
  set series;
  by gvkey;
  retain prev_index prev_off;
  if first.gvkey then call missing(prev_index,prev_off);
  ret_m=.;
  if not missing(prev_index) and off=prev_off+1 then ret_m=total_index/prev_index-1;
  prev_index=total_index;
  prev_off=off;
  keep gvkey off ret_m;
run;
proc summary data=retm0 nway;
  class gvkey;
  var ret_m;
  output out=retmstat(drop=_type_ _freq_) n=nretm std=retstd_m;
run;
proc sql;
  create table rety0 as
  select a.gvkey, year(intnx("month",a.fpedats,a.off,"end")) as year_,
         a.total_index/b.total_index-1 as ret_y
  from series0 a inner join series0 b on a.gvkey=b.gvkey and a.off=b.off+12
  where a.off in (-36,-24,-12);
  create table retystat as
  select gvkey, count(*) as nrety, count(distinct year_) as nyrety,
         std(ret_y) as retstd_y
  from rety0 group by gvkey;
  create table pair0 as
  select r.gvkey, r.year_, r.ret_y, h.ws_eps
  from rety0 r inner join ws_hist h on r.gvkey=h.gvkey and r.year_=h.year_;
  create table pairn as
  select gvkey, count(*) as npair, count(distinct year_) as nyear,
         count(distinct ret_y) as nretvar, count(distinct ws_eps) as nepsvar
  from pair0 group by gvkey;
  create table pairfit as
  select a.* from pair0 a inner join pairn b on a.gvkey=b.gvkey
  where b.npair=3 and b.nyear=3 and b.nretvar>1 and b.nepsvar>1;
  create table pair_nd0 as
  select r.gvkey, r.year_, r.ret_y, h.ws_eps
  from rety0 r inner join ws_hist_nd h on r.gvkey=h.gvkey and r.year_=h.year_;
  create table pair_ndn as
  select gvkey, count(*) as npair, count(distinct year_) as nyear,
         count(distinct ret_y) as nretvar, count(distinct ws_eps) as nepsvar
  from pair_nd0 group by gvkey;
  create table pair_ndfit as
  select a.* from pair_nd0 a inner join pair_ndn b on a.gvkey=b.gvkey
  where b.npair=3 and b.nyear=3 and b.nretvar>1 and b.nepsvar>1;
quit;
proc sort data=pairfit;
  by gvkey;
run;
proc corr data=pairfit outp=pcorr noprint;
  by gvkey;
  var ret_y ws_eps;
run;
data earncorr;
  set pcorr;
  where _type_="CORR" and upcase(_name_)="RET_Y";
  earn_corr=ws_eps;
  keep gvkey earn_corr;
run;
proc sort data=pair_ndfit;
  by gvkey;
run;
proc corr data=pair_ndfit outp=pcorr_nd noprint;
  by gvkey;
  var ret_y ws_eps;
run;
data earncorr_nd;
  set pcorr_nd;
  where _type_="CORR" and upcase(_name_)="RET_Y";
  earn_corr_nd=ws_eps;
  keep gvkey earn_corr_nd;
run;

data acta;
  set ib.act_epsint(keep=ticker cusip measure pdicity usfirm pends anndats actdats value curr_act);
  where pends between "01JAN%eval(&obs_year-1)"d and "31DEC&obs_year"d and measure="EPS"
    and pdicity="ANN" and usfirm=0;
  if missing(value) or missing(ticker) or lengthn(cusip) ne 8 then delete;
run;
proc sql;
  create table prev0 as
  select u.gvkey, u.ticker, u.fpedats, u.statpers,
         a.pends, a.anndats, a.actdats, a.value as prior_actual,
         a.curr_act as prior_curr
  from idu u inner join acta a on u.ticker=a.ticker and u.cusip=a.cusip
  where intck("month",a.pends,u.fpedats)=12 and a.anndats<=u.statpers
    and a.actdats<=u.statpers and not missing(a.actdats);
quit;
proc sort data=prev0;
  by gvkey pends anndats actdats;
run;
data prev1;
  set prev0;
  by gvkey pends;
  if last.pends then output;
run;
proc sql;
  create table prev_n as
  select gvkey, count(*) as nprev from prev1 group by gvkey;
  create table prev as
  select a.* from prev1 a inner join prev_n b on a.gvkey=b.gvkey
  where b.nprev=1;
  select count(distinct gvkey) as firms_with_known_prior_actual
  from prev;
quit;

data ccy0;
  set ib.hdxrati(keep=anndats curr exrat curnam);
  where anndats between "01JAN%eval(&obs_year-1)"d and "31DEC&obs_year"d;
  if missing(curr) or missing(curnam) then delete;
  curr=upcase(strip(curr));
  curnam=strip(curnam);
run;
proc sql;
  create table ccy_n as
  select curr, count(distinct curnam) as nn, max(curnam) as curnam length=80
  from ccy0 group by curr;
quit;
data ccy;
  set ccy_n;
  length base_curr $3;
  if nn ne 1 then delete;
  pence=(index(upcase(curnam),"PENCE")>0);
  if pence then do;
    if index(upcase(curnam),"BRITISH") then base_curr="GBP";
    else if index(upcase(curnam),"IRISH") then base_curr="IEP";
    else base_curr="";
  end;
  else base_curr=curr;
  if missing(base_curr) then delete;
  keep curr curnam base_curr pence;
run;
data fx0;
  set fx.g_exrt_dly(keep=fromcurd tocurd datadate exratd exrattpd);
  where fromcurd="GBP"
    and datadate between "01JAN%eval(&obs_year-4)"d and "31DEC&obs_year"d and exratd>0;
  tocurd=upcase(strip(tocurd));
  exrattpd=upcase(strip(exrattpd));
run;
proc sql;
  create table fxn as
  select datadate, tocurd, count(distinct exratd) as nr,
         count(distinct exrattpd) as ntype, min(exratd) as rate
  from fx0 group by datadate,tocurd;
  create table fxu as
  select datadate,tocurd,rate,ntype from fxn where nr=1 and tocurd ne "GBP";
  create table fxdate as select distinct datadate from fxu;
  create table fxgb as select datadate, "GBP" as tocurd length=3, 1 as rate from fxdate;
  create table fxall as select datadate,tocurd,rate from fxu
    union all select datadate,tocurd,rate from fxgb;
  select count(*) as unique_gbp_cross_rates,
         sum(nr>1) as ambiguous_date_currency_pairs,
         max(ntype) as max_rate_type_descriptors
  from fxn;
  create table money0 as
  select u.gvkey, u.fpedats, u.statpers, u.numest as analysts,
         u.medest, u.actual, u.curcode, u.curr_act,
         p.datadate as price_date, p.prccd, p.ajexdi, p.qunit,
         p.curcdd as price_curr, v.prior_actual, v.prior_curr,
         ec.base_curr as est_base, ec.pence as est_pence,
         ac.base_curr as act_base, ac.pence as act_pence,
         pc.base_curr as prev_base, pc.pence as prev_pence,
         er.rate as est_rate, qr.rate as quote_rate,
         ar.rate as act_rate, pr.rate as prior_rate
  from idu u inner join p1 p on u.gvkey=p.gvkey
  left join prev v on u.gvkey=v.gvkey
  left join ccy ec on upcase(strip(u.curcode))=ec.curr
  left join ccy ac on upcase(strip(u.curr_act))=ac.curr
  left join ccy pc on upcase(strip(v.prior_curr))=pc.curr
  left join fxall er on er.datadate=p.datadate and er.tocurd=ec.base_curr
  left join fxall qr on qr.datadate=p.datadate and qr.tocurd=upcase(strip(p.curcdd))
  left join fxall ar on ar.datadate=p.datadate and ar.tocurd=ac.base_curr
  left join fxall pr on pr.datadate=p.datadate and pr.tocurd=pc.base_curr;
  create table moneyn as
  select gvkey,count(*) as nrow from money0 group by gvkey;
  create table moneyu as
  select a.* from money0 a inner join moneyn b on a.gvkey=b.gvkey
  where b.nrow=1;
  select count(*) as money_rows, count(distinct gvkey) as money_firms
  from money0;
  select count(*) as money_keys, sum(nrow>1) as ambiguous_currency_join_firms
  from moneyn;
quit;
data money;
  set moneyu;
  length price 8 actual_t prior_t 8;
  px_factor=.; act_factor=.; prev_factor=.;
  if not missing(est_base) and not missing(price_curr) then do;
    if est_base=upcase(strip(price_curr)) then px_factor=1;
    else if est_rate>0 and quote_rate>0 then px_factor=est_rate/quote_rate;
  end;
  if not missing(est_base) and not missing(act_base) then do;
    if est_base=act_base then act_factor=1;
    else if est_rate>0 and act_rate>0 then act_factor=est_rate/act_rate;
  end;
  if not missing(est_base) and not missing(prev_base) then do;
    if est_base=prev_base then prev_factor=1;
    else if est_rate>0 and prior_rate>0 then prev_factor=est_rate/prior_rate;
  end;
  if prccd>0 and ajexdi>0 and qunit>0 and px_factor>0 then
    price=(prccd/(ajexdi*qunit))*px_factor*(ifn(est_pence=1,100,1));
  else price=.;
  if not missing(actual) and act_factor>0 and not missing(est_pence) then
    actual_t=actual*ifn(act_pence=1,0.01,1)*act_factor*ifn(est_pence=1,100,1);
  else actual_t=.;
  if not missing(prior_actual) and prev_factor>0 and not missing(est_pence) then
    prior_t=prior_actual*ifn(prev_pence=1,0.01,1)*prev_factor*ifn(est_pence=1,100,1);
  else prior_t=.;
  accuracy_raw=.; surprise=.;
  if price>0 and not missing(actual_t) and not missing(medest) then
    accuracy_raw=-abs(actual_t-medest)/price;
  if price>0 and not missing(actual_t) and not missing(prior_t) then
    surprise=abs(actual_t-prior_t)/price;
run;
proc sql;
  select count(*) as price_rows, sum(not missing(accuracy_raw)) as accuracy_rows,
         sum(not missing(surprise)) as surprise_rows,
         sum(est_base=upcase(strip(price_curr))) as same_currency_price,
         sum(est_pence=1) as pence_forecasts,
         sum(price_curr not in ("GBP","IEP")) as nonsterling_price
  from money;
quit;

data ibun;
  set ib.statsumu_epsint(keep=ticker cusip statpers fpedats fiscalp measure fpi estflag usfirm numest medest curcode);
  where year(fpedats)=&obs_year and intck("month",statpers,fpedats)=1
    and fiscalp="ANN" and measure="EPS" and fpi="1" and estflag="P" and usfirm=0;
  if missing(ticker) or lengthn(cusip) ne 8 or missing(medest) or missing(curcode) then delete;
run;
data actu;
  set ib.actu_epsint(keep=ticker cusip measure pdicity usfirm pends anndats actdats value curr_act);
  where pends between "01JAN%eval(&obs_year-1)"d and "31DEC&obs_year"d and measure="EPS"
    and pdicity="ANN" and usfirm=0;
  if missing(value) or missing(ticker) or lengthn(cusip) ne 8 then delete;
run;
proc sql;
  create table umatch as
  select u.gvkey, u.medest as med_adj, b.medest as med_unadj,
         u.actual as actual_adj, a.value as actual_unadj,
         u.curcode as cur_adj, b.curcode as cur_unadj,
         a.curr_act as curr_unadj
  from idu u inner join ibun b on u.ticker=b.ticker and u.cusip=b.cusip
    and u.statpers=b.statpers and u.fpedats=b.fpedats
  left join actu a on u.ticker=a.ticker and u.cusip=a.cusip and u.fpedats=a.pends;
  select count(*) as unadjusted_forecast_matches,
         sum(not missing(actual_unadj)) as unadjusted_actual_matches,
         sum(not missing(med_unadj) and not missing(actual_unadj)) as complete_unadjusted_pairs,
         sum(not missing(med_unadj) and abs(med_adj-med_unadj)>1e-8) as forecast_basis_differences,
         sum(not missing(actual_unadj) and abs(actual_adj-actual_unadj)>1e-8) as actual_basis_differences
  from umatch;
quit;

proc sql;
  create table ibind0 as
  select a.gvkey, g.indnam, g.secnam
  from idu a left join idg.id_guidance g
    on a.ticker=g.ticker and a.cusip=g.cusip and g.usfirm=0
    and g.ibes_tkr_sdate<=a.statpers
    and (missing(g.ibes_tkr_edate) or g.ibes_tkr_edate>=a.statpers)
    and g.mod_date<=a.statpers and not missing(g.indnam) and not missing(g.secnam);
  create table ibind_n as
  select gvkey, count(distinct indnam) as n_ind, count(distinct secnam) as n_sec,
         min(indnam) as indnam length=80, min(secnam) as secnam length=80
  from ibind0 group by gvkey;
  create table ibind as
  select gvkey, n_ind, n_sec,
         (n_ind=1 and n_sec=1) as ib_ind_ok,
         case when n_ind=1 and n_sec=1 then secnam else "" end as ib_sector length=80
  from ibind_n;
  select count(distinct gvkey) as valid_unique_ibes_sector_firms
  from ibind where ib_ind_ok=1;
quit;

proc sql;
  create table all0 as
  select a.gvkey, a.iid, a.ticker, a.code, a.country, a.sic,
         a.assets_usd, a.numest as analysts, a.medest, a.actual,
         a.curcode, a.curr_act, a.fund_fye, co.country_supported,
         c.xlist, c.xlist_strict, c.direct_listing, c.list_status,
         m.price_date, m.price, m.accuracy_raw, m.surprise,
         s.nlevel, s.noff, s.ncur, s.nunit, s.minunit, s.nindex,
         rm.nretm, rm.retstd_m, ry.nrety, ry.nyrety, ry.retstd_y,
         ec.earn_corr, pn.npair, pn.nyear as corr_years,
         wh.nrow as ws_hist_rows, wh.nyear as ws_hist_years, wh.neps as ws_eps_values,
         en.earn_corr_nd, pnn.npair as nd_pair_n, pnn.nyear as nd_pair_years,
         whn.nrow as ws_nd_rows, whn.nyear as ws_nd_years, whn.neps as ws_nd_eps_values,
         p.prior_actual, p.prior_curr, b.ib_ind_ok, b.ib_sector
  from idu a left join adrclass c on a.gvkey=c.gvkey
    left join money m on a.gvkey=m.gvkey
    left join sercheck s on a.gvkey=s.gvkey
    left join retmstat rm on a.gvkey=rm.gvkey
    left join retystat ry on a.gvkey=ry.gvkey
    left join earncorr ec on a.gvkey=ec.gvkey
    left join earncorr_nd en on a.gvkey=en.gvkey
    left join pairn pn on a.gvkey=pn.gvkey
    left join pair_ndn pnn on a.gvkey=pnn.gvkey
    left join ws_hist_n wh on a.gvkey=wh.gvkey
    left join ws_hist_nd_n whn on a.gvkey=whn.gvkey
    left join prev p on a.gvkey=p.gvkey
    left join ibind b on a.gvkey=b.gvkey
    left join countryok co on a.country=co.country;
  select count(*) as joined_rows,
         count(distinct gvkey) as joined_unique_firms
  from all0;
quit;
data all1;
  set all0;
  if not missing(sic) and sic>0 then sic2=floor(sic/100); else sic2=.;
  size_m=.; size_k=.;
  if assets_usd>0 then do;
    size_m=log(assets_usd/1000000);
    size_k=log(assets_usd/1000);
  end;
  history_ok=(nlevel=37 and noff=37 and ncur=1 and nunit=1 and minunit>0 and nindex>1
              and nretm=36 and nrety=3 and nyrety=3 and not missing(retstd_m)
              and not missing(retstd_y));
  ws_ok=(ws_hist_rows=3 and ws_hist_years=3 and ws_eps_values>1);
  corr_ok=(corr_years=3 and npair=3 and not missing(earn_corr));
  ws_ok_nd=(ws_nd_rows=3 and ws_nd_years=3 and ws_nd_eps_values>1);
  corr_ok_nd=(nd_pair_years=3 and nd_pair_n=3 and not missing(earn_corr_nd));
  classified=(xlist in (0,1));
  country_eligible=(country_supported=1);
  model_raw=(classified and ws_ok and history_ok and corr_ok and not missing(sic2)
             and not missing(size_m) and not missing(analysts) and not missing(surprise)
             and not missing(accuracy_raw));
  sample_broad=model_raw;
  sample_ok=(model_raw and country_eligible);
  model_nodate=(classified and ws_ok_nd and history_ok and corr_ok_nd and not missing(sic2)
                and not missing(size_m) and not missing(analysts) and not missing(surprise)
                and not missing(accuracy_raw));
  sample_nodate=(model_nodate and country_eligible);
run;
proc sql;
  select count(*) as unique_link_candidates,
         sum(country_eligible) as supported_country_candidates,
         sum(classified) as classified_listing_status,
         sum(not classified) as unresolved_listing_status,
         sum(ws_ok) as complete_ws_history,
         sum(history_ok) as complete_return_history,
         sum(corr_ok) as complete_returns_earnings_corr,
         sum(not missing(price)) as price_support,
         sum(not missing(surprise)) as surprise_support,
         sum(model_raw) as broad_complete_model_inputs,
         sum(sample_ok) as supported_complete_model_inputs,
         sum(ws_ok_nd) as ws_hist_nodate,
         sum(corr_ok_nd) as corr_nodate,
         sum(model_nodate) as broad_nodate,
         sum(sample_nodate) as supported_nodate
  from all1;
  select count(distinct country) as supported_country_count
  from all1 where country_eligible=1;
  select country, count(*) as candidate_firms,
         sum(country_eligible) as supported_geo_rows,
         sum(xlist=1) as listed, sum(xlist=0) as controls,
         sum(model_raw) as broad_complete_rows,
         sum(sample_ok) as supported_complete_rows
  from all1 group by country order by country;
quit;
data out.reg_&obs_year;
  set all1;
  fyear=year(fund_fye);
  if fyear ne &obs_year then do;
    putlog "ERROR: output firm-year does not match the selected fiscal-year directory";
    abort cancel;
  end;
  label
    fyear="Fiscal year"
    gvkey="Compustat Global firm"
    country="Worldscope country"
    sic2="Industry SIC 2-digit"
    xlist="U.S. exchange listing"
    xlist_strict="U.S. listing (dual-name support)"
    direct_listing="Canada or Israel direct U.S. listing"
    analysts="I/B/E/S analyst count"
    size_m="Log assets (USD millions)"
    retstd_m="Monthly return standard deviation"
    retstd_y="Annual return standard deviation"
    earn_corr="Returns and earnings correlation"
    earn_corr_nd="Returns and earnings correlation without date cutoff"
    surprise="Earnings surprise"
    ib_sector="I/B/E/S sector"
    country_eligible="Paper Table 1 country geography"
    sample_broad="Complete model inputs (broader observed countries)"
    sample_ok="Complete inputs in supported paper geography"
    sample_nodate="Complete inputs without Worldscope DATE_ cutoff";
run;
%mend build_year;

/* Keep one GVKEY per fiscal year in the annual files; only stack after each
   year uses its own dates and directory. Apply the accepted percentile rules
   once to the pooled supported geography so all firm-years share cutoffs. */
%build_year(1996);
%build_year(1997);
%build_year(1998);

data all_years;
  set out.reg_1996 out.reg_1997 out.reg_1998;
run;
proc sql;
  create table firmyear_counts as
  select gvkey, fyear, count(*) as nrow
  from all_years group by gvkey, fyear;
  select fyear, count(*) as candidate_firmyears,
         count(distinct gvkey) as unique_firms,
         sum(sample_ok) as supported_complete_rows
  from all_years group by fyear order by fyear;
  select count(*) as stacked_firmyears, count(distinct fyear) as years
  from all_years;
quit;
data _null_;
  set firmyear_counts end=last;
  retain duplicate_firmyears 0;
  if nrow>1 then duplicate_firmyears+1;
  if last then do;
    putlog "NOTE: duplicate firm-year groups=" duplicate_firmyears;
    if duplicate_firmyears>0 then do;
      putlog "ERROR: one-issuer-per-year key failed";
      abort cancel;
    end;
  end;
run;
proc univariate data=all_years(where=(sample_ok=1)) noprint;
  var retstd_m accuracy_raw;
  output out=cutoffs pctlpts=5 95 pctlpre=retstd_m_ accuracy_;
run;
data out.reg;
  if _n_=1 then set cutoffs;
  set all_years;
  if not missing(retstd_m) and retstd_m>retstd_m_95 then retstd_m=retstd_m_95;
  if not missing(accuracy_raw) then do;
    if accuracy_raw<accuracy_5 then accuracy=accuracy_5;
    else accuracy=accuracy_raw;
  end;
  sample_broad=model_raw;
  sample_ok=(model_raw and country_eligible);
  ibes_support=(sample_ok=1 and ib_ind_ok=1 and not missing(ib_sector));
  label
    fyear="Fiscal year"
    gvkey="Compustat Global firm"
    country="Worldscope country"
    sic2="Industry SIC 2-digit"
    xlist="U.S. exchange listing"
    xlist_strict="U.S. listing (dual-name support)"
    direct_listing="Canada or Israel direct U.S. listing"
    analysts="I/B/E/S analyst count"
    size_m="Log assets (USD millions)"
    retstd_m="Monthly return standard deviation"
    retstd_y="Annual return standard deviation"
    earn_corr="Returns and earnings correlation"
    earn_corr_nd="Returns and earnings correlation without date cutoff"
    surprise="Earnings surprise"
    accuracy="Forecast accuracy"
    ib_sector="I/B/E/S sector"
    country_eligible="Paper Table 1 country geography"
    sample_broad="Complete model inputs (broader observed countries)"
    sample_ok="Complete inputs in supported paper geography"
    sample_nodate="Complete inputs without Worldscope DATE_ cutoff"
    ibes_support="Unique dated I/B/E/S sector support";
run;
proc sql;
  select fyear, count(*) as firmyears,
         sum(sample_broad) as broad_country_complete,
         sum(sample_ok) as baseline_complete,
         sum(ibes_support) as ibes_sector_complete,
         sum(country_eligible) as supported_country_candidates,
         sum(xlist=1 and sample_ok=1) as baseline_listed,
         sum(xlist=0 and sample_ok=1) as baseline_controls,
         count(distinct sic2) as sic2_groups
  from out.reg group by fyear order by fyear;
  select count(*) as sample_rows,
         sum(sample_broad) as broad_country_complete,
         sum(sample_ok) as baseline_complete,
         sum(ibes_support) as ibes_sector_complete,
         sum(country_eligible) as supported_country_candidates,
         sum(xlist=1 and sample_ok=1) as baseline_listed,
         sum(xlist=0 and sample_ok=1) as baseline_controls,
         count(distinct sic2) as sic2_groups
  from out.reg;
  select count(distinct country) as baseline_countries
  from out.reg where sample_ok=1;
  select count(distinct country) as broad_complete_countries
  from out.reg where sample_broad=1;
  select median(analysts) as median_analyst,
         median(accuracy) as median_accuracy,
         median(assets_usd) as median_assets_usd,
         median(retstd_y) as median_annual_retstd
  from out.reg where sample_ok=1;
  select fyear, xlist, count(*) as firmyears, median(analysts) as median_analysts,
         median(accuracy) as median_accuracy
  from out.reg where sample_ok=1 group by fyear, xlist order by fyear, xlist;
  select fyear, xlist, count(*) as firmyears
  from out.reg where sample_nodate=1 group by fyear, xlist order by fyear, xlist;
quit;
