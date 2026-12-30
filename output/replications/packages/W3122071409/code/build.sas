options nodate nonumber linesize=180 pagesize=60;

filename i1 "%sysget(ACCTREPL_INPUT_1)";
filename i2 "%sysget(ACCTREPL_INPUT_2)";
filename i3 "%sysget(ACCTREPL_INPUT_3)";
filename i4 "%sysget(ACCTREPL_INPUT_4)";
filename i5 "%sysget(ACCTREPL_INPUT_5)";
filename i6 "%sysget(ACCTREPL_INPUT_6)";
filename i7 "%sysget(ACCTREPL_INPUT_7)";
filename i8 "%sysget(ACCTREPL_INPUT_8)";
filename i9 "%sysget(ACCTREPL_INPUT_9)";
filename i10 "%sysget(ACCTREPL_INPUT_10)";
data _null_;
  array f[10] $8 _temporary_ ('i1','i2','i3','i4','i5','i6','i7','i8','i9','i10');
  do j=1 to dim(f);
    if fexist(f[j])=0 then do;
      put "ERROR: Assigned input file is unavailable for fileref " f[j];
      abort cancel;
    end;
  end;
run;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname comc "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname wrds "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock_v2" access=readonly;
libname out "data";

proc contents data=comp.funda varnum; run;
proc contents data=comc.company varnum; run;
proc contents data=ccm.ccmxpf_linktable varnum; run;
proc contents data=crsp.stksecurityinfohist varnum; run;
proc contents data=ibes.statsum_epsus varnum; run;
proc contents data=wrds.ibcrsphist varnum; run;

data funda0;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt fic sich
      at pi ib ni ceq sale rect ppegt intan gdwl esub mii txfed txfo txs txdi txt
      tlcf oancf dltt dlc csho prcc_f pifo xidoc txpd curcd ibc recch);
  where fyear>=1988 and fyear<=2010
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
run;

proc sql;
  create table fkeys as
  select gvkey, fyear, count(*) as nrows, count(distinct datadate) as ndates
  from funda0
  group by gvkey, fyear;
  create table funda as
  select a.*
  from funda0 as a inner join fkeys as k
    on a.gvkey=k.gvkey and a.fyear=k.fyear
  where k.nrows=1;
quit;
proc sort data=funda; by gvkey fyear; run;

proc sql;
  create table panel0 as
  select a.*,
    b.datadate as date1, b.at as at1, b.pi as pi1, b.ni as ni1, b.ceq as ceq1,
    b.sale as sale1, b.rect as rect1, b.tlcf as tlcf1, b.oancf as oancf1,
    b.xidoc as xidoc1, b.txpd as txpd1, b.prcc_f as prcc_f1, b.csho as csho1,
    b.curcd as curcd1, b.txfo as txfo1, b.txdi as txdi1, b.txs as txs1,
    b.txt as txt1, b.txfed as txfed1, b.esub as esub1, b.mii as mii1,
    c.datadate as date2, c.at as at2, c.ni as ni2, c.prcc_f as prcc_f2,
    c.csho as csho2, c.curcd as curcd2
  from funda as a
  left join funda as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  left join funda as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2;
quit;

data ccm0;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linktype linkprim);
  if not missing(gvkey) and lpermno>0 and linktype in ('LC','LU') and linkprim in ('P','C');
run;
data sih0;
  set crsp.stksecurityinfohist(keep=permno secinfostartdt secinfoenddt usincflg siccd);
  if permno>0;
run;
proc sql;
  create table us_rows as
  select a.gvkey, a.fyear, a.datadate, l.lpermno as permno,
         upcase(strip(h.usincflg)) as usincflg length=8
  from funda as a
  inner join ccm0 as l on a.gvkey=l.gvkey
    and (missing(l.linkdt) or l.linkdt<=a.datadate)
    and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  inner join sih0 as h on l.lpermno=h.permno
    and (missing(h.secinfostartdt) or h.secinfostartdt<=a.datadate)
    and (missing(h.secinfoenddt) or h.secinfoenddt>=a.datadate)
  where not missing(h.usincflg);
  create table us_map as
  select gvkey, fyear, datadate,
         count(distinct permno) as nperm,
         count(distinct usincflg) as nflag,
         min(permno) as permno,
         min(usincflg) as usincflg
  from us_rows
  group by gvkey, fyear, datadate;

  create table sic_rows as
  select a.gvkey, a.fyear, a.datadate, l.lpermno as permno, h.siccd
  from funda as a
  inner join ccm0 as l on a.gvkey=l.gvkey
    and (missing(l.linkdt) or l.linkdt<=a.datadate)
    and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  inner join sih0 as h on l.lpermno=h.permno
    and (missing(h.secinfostartdt) or h.secinfostartdt<=a.datadate)
    and (missing(h.secinfoenddt) or h.secinfoenddt>=a.datadate)
  where h.siccd>0;
  create table sic_map as
  select gvkey, fyear, datadate,
         count(distinct permno) as nsicperm,
         count(distinct siccd) as nsic,
         min(siccd) as siccd,
         min(permno) as sicpermno
  from sic_rows
  group by gvkey, fyear, datadate;

  create table company_map as
  select gvkey, count(distinct stko) as nstko,
         min(stko) as stko_min, max(stko) as stko_max
  from comc.company
  group by gvkey;
quit;

data company_map;
  set company_map;
  if nstko=1 then stko=stko_min;
  else stko=.;
  if nstko=0 then stko_status=0;
  else if nstko=1 then stko_status=1;
  else stko_status=2;
run;

data us_map;
  set us_map;
  inc_permno=.;
  if nperm=1 then inc_permno=permno;
  usinc=.;
  if nperm=1 and nflag=1 then do;
    if usincflg in ('Y','1') then usinc=1;
    else if usincflg in ('N','0') then usinc=0;
  end;
  if nperm=0 then us_status=0;
  else if nperm>1 then us_status=2;
  else if nflag ne 1 or missing(usinc) then us_status=3;
  else us_status=1;
run;

data sic_map;
  set sic_map;
  siccd_unique=.;
  if nsicperm=1 and nsic=1 then siccd_unique=siccd;
run;

proc sql;
  create table panel1 as
  select p.*, case when u.nperm=1 then u.permno
                   when s.nsicperm=1 then s.sicpermno else . end as inc_permno,
         u.usinc, u.us_status, s.siccd_unique, s.nsicperm, s.nsic,
         c.stko, c.stko_status, c.nstko
  from panel0 as p
  left join us_map as u on p.gvkey=u.gvkey and p.fyear=u.fyear and p.datadate=u.datadate
  left join sic_map as s on p.gvkey=s.gvkey and p.fyear=s.fyear and p.datadate=s.datadate
  left join company_map as c on p.gvkey=c.gvkey;
quit;

data pmd0;
  set panel1;
  str=.;
  if fyear>=1988 and fyear<=1992 then str=.34;
  else if fyear>=1993 and fyear<=2010 then str=.35;
  txfo0=0; if not missing(txfo) then txfo0=txfo;
  txs0=0; if not missing(txs) then txs0=txs;
  esub0=0; if not missing(esub) then esub0=esub;
  mii0=0; if not missing(mii) then mii0=mii;
  txfed0=txfed;
  if missing(txfed) and not missing(txt) and not missing(txdi)
       then txfed0=txt-txfo0-txs0-txdi;
  int_base=.;
  if intan=.C then int_base=gdwl;
  else if missing(intan) then int_base=0;
  else int_base=intan;
  int_gw=.;
  if missing(intan) and not missing(gdwl) then int_gw=gdwl;
  else if missing(intan) then int_gw=0;
  else int_gw=intan;
  permdiff=.;
  if not missing(pi) and not missing(txfed0) and not missing(txdi) and not missing(str)
    then permdiff=pi-((txfed0+txfo0)/str)-(txdi/str);
  if not missing(tlcf) and not missing(tlcf1) then dnol_obs=tlcf-tlcf1;
  else dnol_obs=.;
  dnol_zero=sum(0,tlcf)-sum(0,tlcf1);
  cur_ok=0;
  if upcase(strip(curcd))='USD' and upcase(strip(curcd1))='USD' then cur_ok=1;
  usd2=0;
  if upcase(strip(curcd))='USD' and upcase(strip(curcd1))='USD'
    and upcase(strip(curcd2))='USD' then usd2=1;
run;

proc sql;
  create table pmd1 as
  select gvkey, fyear, datadate, permdiff, txfo0, txs0, esub0, mii0,
         txfed0, int_base, int_gw, str, dnol_obs, dnol_zero, cur_ok, usd2
  from pmd0;
  create table pmd_lag as
  select a.gvkey, a.fyear, a.datadate, b.permdiff as permdiff1
  from pmd0 as a
  left join pmd0 as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1;

  create table ibsum0 as
  select ticker, statpers, measure, fiscalp, fpi, estflag, numest, medest,
         fpedats, actual, curcode, curr_act, anndats_act
  from ibes.statsum_epsus
  where upcase(strip(measure))='EPS' and upcase(strip(fiscalp))='ANN'
    and fpi='1' and usfirm=1 and upcase(strip(estflag))='P'
    and fpedats between '01JAN1990'd and '31MAY2011'd
    and statpers between '01JAN1990'd and '16FEB2012'd
    and not missing(ticker) and not missing(statpers) and not missing(fpedats)
    and not missing(anndats_act) and statpers<anndats_act;

  create table ibsum_key as
  select ticker, fpedats, statpers, count(*) as nrow,
         count(numest) as nnum, min(numest) as nmin, max(numest) as nmax,
         count(medest) as nmed, min(medest) as mmin, max(medest) as mmax,
         count(actual) as nact, min(actual) as amin, max(actual) as amax,
         min(anndats_act) as annmin, max(anndats_act) as annmax,
         count(distinct curcode) as ncur, count(distinct curr_act) as nactcur,
         min(curcode) as curcode, min(curr_act) as curr_act
  from ibsum0
  group by ticker, fpedats, statpers;
quit;
data ibsum_key;
  set ibsum_key;
  numest=.; medest=.; actual=.;
  if nnum>0 and nmin=nmax then numest=nmin;
  if nmed>0 and mmin=mmax then medest=mmin;
  if nact>0 and amin=amax then actual=amin;
  if annmin=annmax then anndats_act=annmin;
  if nrow ne nnum or nrow ne nmed or nrow ne nact or annmin ne annmax
    or nmin ne nmax or mmin ne mmax or amin ne amax
    or ncur ne 1 or nactcur ne 1 then snap_amb=1;
  else snap_amb=0;
  if nmax>0 then positive=1; else positive=0;
run;
proc sort data=ibsum_key; by ticker fpedats statpers; run;
data ibsum_all;
  set ibsum_key;
  if positive=1 and snap_amb=0;
run;
data ibsum_last0;
  set ibsum_key(where=(positive=1));
  by ticker fpedats;
  if last.fpedats;
run;
data ibsum_last;
  set ibsum_last0;
  if snap_amb=0;
run;

proc sql;
  create table ibmap_all as
  select s.*, count(distinct h.permno) as nperm, min(h.permno) as permno
  from ibsum_key as s
  left join wrds.ibcrsphist as h on upcase(strip(s.ticker))=upcase(strip(h.ticker))
    and h.permno>0
    and (missing(h.sdate) or h.sdate<=s.statpers)
    and (missing(h.edate) or h.edate>=s.statpers)
  group by s.ticker, s.fpedats, s.statpers, s.nrow, s.nnum, s.nmin, s.nmax,
           s.nmed, s.mmin, s.mmax, s.nact, s.amin, s.amax, s.annmin, s.annmax,
           s.ncur, s.nactcur, s.curcode, s.curr_act, s.numest, s.medest, s.actual, s.anndats_act,
           s.snap_amb, s.positive;

  create table ibgv_all as
  select a.*, count(distinct l.gvkey) as ngvkey, min(l.gvkey) as gvkey
  from ibmap_all as a
  left join ccm0 as l on a.nperm=1 and a.permno=l.lpermno
    and (missing(l.linkdt) or l.linkdt<=a.fpedats)
    and (missing(l.linkenddt) or l.linkenddt>=a.fpedats)
  group by a.ticker, a.fpedats, a.statpers, a.nrow, a.nnum, a.nmin, a.nmax,
           a.nmed, a.mmin, a.mmax, a.nact, a.amin, a.amax, a.annmin, a.annmax,
           a.ncur, a.nactcur, a.curcode, a.curr_act, a.numest, a.medest, a.actual, a.anndats_act,
           a.snap_amb, a.positive, a.nperm, a.permno;

  create table iblast as
  select a.*
  from ibgv_all as a inner join ibsum_last as s
    on a.ticker=s.ticker and a.fpedats=s.fpedats and a.statpers=s.statpers
  where a.ngvkey=1 and a.nperm=1;

  create table ibgv as
  select gvkey, fpedats, count(distinct ticker) as nticker,
         max(numest) as num_last, max(medest) as medest, max(actual) as actual,
         max(curcode) as curcode, max(curr_act) as curr_act,
         max(anndats_act) as anndats_act, max(statpers) as statpers
  from iblast
  group by gvkey, fpedats;

  create table ibpeak as
  select gvkey, fpedats, count(distinct ticker) as npeak_ticker,
         max(numest) as num_peak
  from ibgv_all
  where ngvkey=1 and nperm=1 and snap_amb=0 and positive=1
  group by gvkey, fpedats;

  create table covrows as
  select distinct p.gvkey, p.fyear, p.datadate, strip(h.ticker) as ticker length=16
  from panel1 as p
  left join wrds.ibcrsphist as h on p.inc_permno=h.permno
    and p.inc_permno>0
    and (missing(h.sdate) or h.sdate<=p.datadate)
    and (missing(h.edate) or h.edate>=p.datadate)
  where not missing(h.ticker);
  create table covmap as
  select gvkey, fyear, datadate, count(distinct ticker) as nticker
  from covrows group by gvkey, fyear, datadate;
quit;

proc sort data=ibgv_all; by ticker fpedats statpers; run;
data ibgv_last_any;
  set ibgv_all(where=(positive=1));
  by ticker fpedats;
  if last.fpedats;
run;

proc sql;
  create table ibconf as
  select gvkey, fpedats, count(distinct ticker) as nconf
  from ibgv_last_any
  where ngvkey=1 and nperm=1 and snap_amb=1
  group by gvkey, fpedats;
  create table ibunmapped as
  select c.gvkey, c.fyear, c.datadate, count(distinct c.ticker) as nunmapped
  from covrows as c inner join ibgv_last_any as b
    on c.ticker=b.ticker and c.datadate=b.fpedats
  where b.nperm ne 1 or b.ngvkey ne 1 or b.gvkey ne c.gvkey or b.snap_amb=1
  group by c.gvkey, c.fyear, c.datadate;
quit;

data ibgv;
  set ibgv;
  if nticker=1 then ibmatch=1; else ibmatch=0;
run;
proc sql;
  create table panel2a as
  select p.*, i.num_last, i.medest as ib_med, i.actual as ib_act,
         i.curcode as ib_cur, i.curr_act as ib_actcur, i.statpers as ib_stat,
         i.anndats_act as ib_ann, i.nticker as ib_nticker,
         c.nticker as cov_ticker, q.num_peak, q.npeak_ticker,
         z.nconf as ib_nconf, u.nunmapped as ib_unmapped
  from panel1 as p
  left join ibgv as i on p.gvkey=i.gvkey and p.datadate=i.fpedats
  left join covmap as c on p.gvkey=c.gvkey and p.fyear=c.fyear and p.datadate=c.datadate
  left join ibpeak as q on p.gvkey=q.gvkey and p.datadate=q.fpedats
  left join ibconf as z on p.gvkey=z.gvkey and p.datadate=z.fpedats
  left join ibunmapped as u on p.gvkey=u.gvkey and p.fyear=u.fyear and p.datadate=u.datadate;
  create table panel2 as
  select p.*, d.permdiff, d.txfo0, d.txs0, d.esub0, d.mii0, d.txfed0,
         d.int_base, d.int_gw, d.str, d.dnol_obs, d.dnol_zero,
         d.cur_ok, d.usd2, l.permdiff1
  from panel2a as p
  left join pmd1 as d on p.gvkey=d.gvkey and p.fyear=d.fyear and p.datadate=d.datadate
  left join pmd_lag as l on p.gvkey=l.gvkey and p.fyear=l.fyear and p.datadate=l.datadate;
quit;

data controls;
  set panel2;
  if missing(cov_ticker) then cov_ticker=0;
  analyst_status=0;
  if ib_nticker=1 then analyst_status=1;
  else if ib_nticker>1 then analyst_status=3;
  else if not missing(ib_nconf) then analyst_status=4;
  else if not missing(ib_unmapped) then analyst_status=4;
  else if cov_ticker=1 then analyst_status=2;
  if ib_nticker=1 and not missing(num_last) then do;
    af_d=(num_last>=1);
    if at1>0 and cur_ok=1 then num_an=num_last/at1;
    else num_an=.;
  end;
  else if analyst_status=2 then do;
    af_d=0; num_an=0;
  end;
  else do;
    af_d=.; num_an=.;
  end;
  em3=.; em3_raw=.;
  if not missing(ib_act) and not missing(ib_med)
    and upcase(strip(ib_cur))='USD' and upcase(strip(ib_actcur))='USD' then do;
    epsdiff=ib_act-ib_med;
    em3=(round(epsdiff,1e-7)>0 and round(epsdiff,1e-7)<=.01);
    em3_raw=(epsdiff>0 and epsdiff<=.01);
  end;
  else if analyst_status=2 then do;
    em3=0; em3_raw=0;
  end;
  if not missing(pi) and at1>0 and cur_ok=1 then ptroa=pi/at1;
  else ptroa=.;
  nold=0; nold_obs=.;
  if not missing(tlcf1) then do;
    nold=(tlcf1>0); nold_obs=nold;
  end;
  for_d=0; for_d_obs=.;
  if not missing(pifo) then do;
    for_d=(abs(pifo)>0); for_d_obs=for_d;
  end;
  lev=.; if not missing(dltt) and not missing(dlc) and at>0 and cur_ok=1 then lev=(dltt+dlc)/at;
  mtb=.; if not missing(prcc_f1) and not missing(csho1) and not missing(ceq1)
      and ceq1>0 and cur_ok=1 then mtb=(prcc_f1*csho1)/ceq1;
  em1=.; em1_raw=.; em2=.; em2_raw=.;
  mv1=.; mv2=.;
  if not missing(prcc_f1) and not missing(csho1) and cur_ok=1 then mv1=prcc_f1*csho1;
  if not missing(prcc_f2) and not missing(csho2) and usd2=1 then mv2=prcc_f2*csho2;
  if not missing(ni) and mv1>0 and cur_ok=1 then do;
    em1ratio=ni/mv1;
    em1=(round(em1ratio,1e-7)>0 and round(em1ratio,1e-7)<=.01);
    em1_raw=(em1ratio>0 and em1ratio<=.01);
  end;
  if not missing(ni) and not missing(ni1) and mv2>0 and usd2=1 then do;
    em2ratio=(ni-ni1)/mv2;
    em2=(round(em2ratio,1e-7)>0 and round(em2ratio,1e-7)<=.01);
    em2_raw=(em2ratio>0 and em2ratio<=.01);
  end;
  ptcfo=.; ptcfo1=.; dptcfo=.;
  if not missing(oancf) and not missing(xidoc) and not missing(txpd) then ptcfo=oancf-xidoc+txpd;
  if not missing(oancf1) and not missing(xidoc1) and not missing(txpd1) then ptcfo1=oancf1-xidoc1+txpd1;
  if not missing(ptcfo) and not missing(ptcfo1) and at1>0 and cur_ok=1 then dptcfo=(ptcfo-ptcfo1)/at1;
  size=.; if at>0 and cur_ok=1 then size=log(at);
  num_an_peak=.;
  if npeak_ticker=1 and not missing(num_peak) and at1>0 and cur_ok=1
    then num_an_peak=num_peak/at1;
  else if analyst_status=2 then num_an_peak=0;
run;

data branch0;
  set controls;
  if fyear>=1991 and fyear<=2010;
  if not missing(sich) then sicfb=sich;
  else if nsicperm=1 and nsic=1 then sicfb=siccd_unique;
  subok=(missing(stko) or (stko ne 1 and stko ne 2));
  pubok=(stko=0 or stko=3);
  datedok=(usinc=1);
  ficok=(upcase(strip(fic))='USA');
run;

%macro make_branch(tag=, inc=, own=, sicvar=);
data br_&tag;
  set branch0;
  if &inc and &own and not missing(&sicvar) and ceq>0;
  sic_use=&sicvar;
  sic2=floor(sic_use/100);
  if sic2=49 or (sic2>=60 and sic2<=69) then delete;
  if missing(at1) or at1<=0 then delete;
  invat=1/at1;
  pmds=.; intbase_s=.; intgw_s=.; uncon_s=.; mi_s=.; cste_s=.;
  lagp1=.; lagp2=.; dnols=.; dnolz=.;
  if not missing(permdiff) and cur_ok=1 then pmds=permdiff/at1;
  if not missing(int_base) then intbase_s=int_base/at1;
  if not missing(int_gw) then intgw_s=int_gw/at1;
  if not missing(esub0) then uncon_s=esub0/at1;
  if not missing(mii0) then mi_s=mii0/at1;
  if not missing(txs0) then cste_s=txs0/at1;
  if not missing(permdiff1) and at1>0 and upcase(strip(curcd1))='USD' then lagp1=permdiff1/at1;
  if not missing(permdiff1) and at2>0 and usd2=1 then lagp2=permdiff1/at2;
  if not missing(dnol_obs) then dnols=dnol_obs/at1;
  dnolz=dnol_zero/at1;
  btd=.;
  if not missing(pi) and not missing(txfed0) and not missing(str) and not missing(txfo0) and cur_ok=1
    then btd=(pi-((txfed0+txfo0)/str))/at1;
  tacc=.;
  if not missing(ibc) and not missing(txt) and not missing(oancf) and not missing(txpd) and not missing(xidoc)
    then tacc=(ibc+txt)-((oancf+txpd)-xidoc);
  taccs=.; if not missing(tacc) and cur_ok=1 then taccs=tacc/at1;
  drevrec=.; drevrect=.;
  if not missing(sale) and not missing(sale1) and not missing(recch)
      then drevrec=(sale-sale1)+recch;
  if not missing(sale) and not missing(sale1) and not missing(rect) and not missing(rect1)
      then drevrect=(sale-sale1)-(rect-rect1);
  drs=.; drts=.; ppes=.;
  if not missing(drevrec) and cur_ok=1 then drs=drevrec/at1;
  if not missing(drevrect) and cur_ok=1 then drts=drevrect/at1;
  if not missing(ppegt) and cur_ok=1 then ppes=ppegt/at1;
run;
proc sort data=br_&tag; by fyear; run;
proc rank data=br_&tag out=rank_&tag groups=10;
  by fyear; var ptroa; ranks ptdec;
run;
data br_&tag;
  set rank_&tag;
run;
%mend;

%make_branch(tag=main, inc=datedok, own=subok, sicvar=sich);
%make_branch(tag=fic, inc=ficok, own=subok, sicvar=sich);
%make_branch(tag=pub, inc=datedok, own=pubok, sicvar=sich);
%make_branch(tag=sicfb, inc=datedok, own=subok, sicvar=sicfb);

%macro fittax(tag=, b=, intv=, dnol=, lagv=);
data txin_&tag;
  set &b;
  if not missing(pmds) and not missing(invat) and not missing(&intv)
    and not missing(uncon_s) and not missing(mi_s) and not missing(cste_s)
    and not missing(&dnol) and not missing(&lagv);
run;
proc sql;
  create table txgrp_&tag as
  select sic2, fyear, count(*) as ncell
  from txin_&tag
  group by sic2, fyear
  having calculated ncell>=15;
  create table txfit_&tag as
  select a.*
  from txin_&tag as a inner join txgrp_&tag as g
    on a.sic2=g.sic2 and a.fyear=g.fyear;
quit;
proc sort data=txfit_&tag; by sic2 fyear; run;
proc reg data=txfit_&tag noprint;
  by sic2 fyear;
  model pmds=invat &intv uncon_s mi_s cste_s &dnol &lagv / noint;
  output out=txres_&tag r=dtax_&tag;
run;
quit;
data txkeep_&tag;
  set txres_&tag(keep=gvkey fyear dtax_&tag);
run;
proc sql;
  select "&tag" as tax_fit length=24, count(*) as observations format=comma12.,
         count(distinct cats(sic2,'-',fyear)) as first_stage_groups format=comma8.
  from txfit_&tag;
quit;
%mend;

%macro fitacc(tag=, b=, x=, extra=1);
data acin_&tag;
  set &b;
  if &extra and not missing(taccs) and not missing(invat)
    and not missing(&x) and not missing(ppes);
run;
proc sql;
  create table acgrp_&tag as
  select sic2, fyear, count(*) as ncell
  from acin_&tag
  group by sic2, fyear
  having calculated ncell>=10;
  create table acfit_&tag as
  select a.*
  from acin_&tag as a inner join acgrp_&tag as g
    on a.sic2=g.sic2 and a.fyear=g.fyear;
quit;
proc sort data=acfit_&tag; by sic2 fyear; run;
proc reg data=acfit_&tag noprint;
  by sic2 fyear;
  model taccs=invat &x ppes / noint;
  output out=acres_&tag r=eta_&tag;
run;
quit;
data ack_&tag;
  set acres_&tag(keep=gvkey fyear sic2 ptdec eta_&tag);
run;
proc sql;
  select "&tag" as accrual_fit length=24, count(*) as observations format=comma12.,
         count(distinct cats(sic2,'-',fyear)) as first_stage_groups format=comma8.
  from acfit_&tag;
quit;
%mend;

%macro adjfin(tag=);
proc sort data=ack_&tag; by sic2 fyear ptdec eta_&tag; run;
data aord_&tag;
  set ack_&tag;
  if missing(ptdec) then delete;
  by sic2 fyear ptdec;
  if first.ptdec then ord=0;
  ord+1;
run;
proc sql;
  create table an_&tag as
  select sic2, fyear, ptdec, count(*) as ng
  from aord_&tag
  group by sic2, fyear, ptdec;
  create table awn_&tag as
  select a.*, b.ng
  from aord_&tag as a inner join an_&tag as b
    on a.sic2=b.sic2 and a.fyear=b.fyear and a.ptdec=b.ptdec;
  create table acent_&tag as
  select sic2, fyear, ptdec, ng,
    max(case when ord=floor(ng/2) then eta_&tag else . end) as xlow,
    max(case when ord=ceil(ng/2) then eta_&tag else . end) as xmid,
    max(case when ord=ceil(ng/2)+1 then eta_&tag else . end) as xhigh
  from awn_&tag
  group by sic2, fyear, ptdec, ng;
quit;
proc sort data=awn_&tag; by sic2 fyear ptdec; run;
proc sort data=acent_&tag; by sic2 fyear ptdec; run;
data adj_&tag;
  merge awn_&tag(in=a) acent_&tag;
  by sic2 fyear ptdec;
  if a;
  if mod(ng,2)=0 then medall=(xmid+xhigh)/2;
  else medall=xmid;
  medloo=.;
  if ng>1 then do;
    if mod(ng,2)=0 then do;
      if ord<=ng/2 then medloo=xhigh;
      else medloo=xlow;
    end;
    else do;
      if ord<=floor(ng/2) then medloo=(xmid+xhigh)/2;
      else if ord=ceil(ng/2) then medloo=(xlow+xhigh)/2;
      else medloo=(xlow+xmid)/2;
    end;
  end;
  dfin=eta_&tag-medloo;
  dfin_inc=eta_&tag-medall;
  keep gvkey fyear dfin dfin_inc;
run;
%mend;

%fittax(tag=main, b=br_main, intv=intbase_s, dnol=dnols, lagv=lagp1);
%fittax(tag=main_gw, b=br_main, intv=intgw_s, dnol=dnols, lagv=lagp1);
%fittax(tag=main_lag2, b=br_main, intv=intbase_s, dnol=dnols, lagv=lagp2);
%fittax(tag=main_nol0, b=br_main, intv=intbase_s, dnol=dnolz, lagv=lagp1);
%fittax(tag=fic, b=br_fic, intv=intbase_s, dnol=dnols, lagv=lagp1);
%fittax(tag=pub, b=br_pub, intv=intbase_s, dnol=dnols, lagv=lagp1);
%fittax(tag=sicfb, b=br_sicfb, intv=intbase_s, dnol=dnols, lagv=lagp1);

%fitacc(tag=main, b=br_main, x=drs);
%fitacc(tag=main_reccommon, b=br_main, x=drs, extra=(not missing(drevrect)));
%fitacc(tag=main_rect, b=br_main, x=drts, extra=(not missing(drevrec) and not missing(drevrect)));
%fitacc(tag=fic, b=br_fic, x=drs);
%fitacc(tag=pub, b=br_pub, x=drs);
%fitacc(tag=sicfb, b=br_sicfb, x=drs);

%adjfin(tag=main);
%adjfin(tag=main_reccommon);
%adjfin(tag=main_rect);
%adjfin(tag=fic);
%adjfin(tag=pub);
%adjfin(tag=sicfb);

proc sort data=br_main; by gvkey fyear; run;
proc sort data=br_fic; by gvkey fyear; run;
proc sort data=br_pub; by gvkey fyear; run;
proc sort data=br_sicfb; by gvkey fyear; run;
proc sort data=txkeep_main; by gvkey fyear; run;
proc sort data=txkeep_main_gw; by gvkey fyear; run;
proc sort data=txkeep_main_lag2; by gvkey fyear; run;
proc sort data=txkeep_main_nol0; by gvkey fyear; run;
proc sort data=txkeep_fic; by gvkey fyear; run;
proc sort data=txkeep_pub; by gvkey fyear; run;
proc sort data=txkeep_sicfb; by gvkey fyear; run;
proc sort data=adj_main; by gvkey fyear; run;
proc sort data=adj_main_reccommon; by gvkey fyear; run;
proc sort data=adj_main_rect; by gvkey fyear; run;
proc sort data=adj_fic; by gvkey fyear; run;
proc sort data=adj_pub; by gvkey fyear; run;
proc sort data=adj_sicfb; by gvkey fyear; run;

data adj_main_rc;
  set adj_main_reccommon(rename=(dfin=dfin_rec_common dfin_inc=dfin_rec_inc));
run;
data adj_main_rt;
  set adj_main_rect(rename=(dfin=dfin_rect dfin_inc=dfin_rect_inc));
run;
data adj_fic_r;
  set adj_fic(rename=(dfin=dfin_fic dfin_inc=dfin_fic_inc));
run;
data adj_pub_r;
  set adj_pub(rename=(dfin=dfin_pub dfin_inc=dfin_pub_inc));
run;
data adj_sicfb_r;
  set adj_sicfb(rename=(dfin=dfin_sicfb dfin_inc=dfin_sicfb_inc));
run;
proc sort data=adj_main_rc; by gvkey fyear; run;
proc sort data=adj_main_rt; by gvkey fyear; run;
proc sort data=adj_fic_r; by gvkey fyear; run;
proc sort data=adj_pub_r; by gvkey fyear; run;
proc sort data=adj_sicfb_r; by gvkey fyear; run;

data outmain;
  merge br_main(in=a) txkeep_main txkeep_main_gw txkeep_main_lag2 txkeep_main_nol0
        adj_main adj_main_rc adj_main_rt;
  by gvkey fyear;
  if a;
run;
data outfic;
  merge br_fic(in=a) txkeep_fic adj_fic_r;
  by gvkey fyear;
  if a;
run;
data outpub;
  merge br_pub(in=a) txkeep_pub adj_pub_r;
  by gvkey fyear;
  if a;
run;
data outsicfb;
  merge br_sicfb(in=a) txkeep_sicfb adj_sicfb_r;
  by gvkey fyear;
  if a;
run;

proc sql;
  create table allkeys as
  select gvkey, fyear, datadate from outmain
  union select gvkey, fyear, datadate from outfic
  union select gvkey, fyear, datadate from outpub
  union select gvkey, fyear, datadate from outsicfb;

  create table reg0 as
  select a.gvkey, a.fyear, a.datadate, a.sich, a.siccd_unique, s.sic_use as sicfb,
         a.usinc, a.us_status, a.fic, a.stko, a.stko_status,
         a.curcd, a.curcd1, a.curcd2, a.cur_ok, a.usd2,
         a.ptroa, a.nold, a.nold_obs, a.for_d, a.for_d_obs,
         a.lev, a.mtb, a.af_d, a.num_an, a.num_an_peak,
         a.em1, a.em1_raw, a.em2, a.em2_raw, a.em3, a.em3_raw,
         a.dptcfo, a.size, a.analyst_status,
         m.btd, m.dtax_main as dtax, m.dtax_main_gw as dtax_gw,
         m.dtax_main_lag2 as dtax_lag2, m.dtax_main_nol0 as dtax_nol0,
         m.dfin, m.dfin_inc, m.dfin_rec_common, m.dfin_rect,
         f.btd as btd_fic, f.dtax_fic, f.dfin_fic,
         p.btd as btd_pub, p.dtax_pub, p.dfin_pub,
         s.btd as btd_sicfb, s.dtax_sicfb, s.dfin_sicfb,
         (not missing(m.gvkey)) as branch_main,
         (not missing(f.gvkey)) as branch_fic,
         (not missing(p.gvkey)) as branch_pub,
         (not missing(s.gvkey)) as branch_sicfb
  from allkeys as k
  inner join controls as a on k.gvkey=a.gvkey and k.fyear=a.fyear and k.datadate=a.datadate
  left join outmain as m on k.gvkey=m.gvkey and k.fyear=m.fyear and k.datadate=m.datadate
  left join outfic as f on k.gvkey=f.gvkey and k.fyear=f.fyear and k.datadate=f.datadate
  left join outpub as p on k.gvkey=p.gvkey and k.fyear=p.fyear and k.datadate=p.datadate
  left join outsicfb as s on k.gvkey=s.gvkey and k.fyear=s.fyear and k.datadate=s.datadate;
quit;

data reg2;
  set reg0;
  complete_main=(not missing(dtax) and not missing(btd) and not missing(dfin)
    and not missing(ptroa) and not missing(nold) and not missing(for_d)
    and not missing(lev) and not missing(mtb) and not missing(af_d)
    and not missing(num_an) and not missing(em1) and not missing(em2)
    and not missing(em3) and not missing(dptcfo) and not missing(size));
  complete_fic=(not missing(dtax_fic) and not missing(btd_fic) and not missing(dfin_fic)
    and not missing(ptroa) and not missing(nold) and not missing(for_d)
    and not missing(lev) and not missing(mtb) and not missing(af_d)
    and not missing(num_an) and not missing(em1) and not missing(em2)
    and not missing(em3) and not missing(dptcfo) and not missing(size));
  complete_pub=(not missing(dtax_pub) and not missing(btd_pub) and not missing(dfin_pub)
    and not missing(ptroa) and not missing(nold) and not missing(for_d)
    and not missing(lev) and not missing(mtb) and not missing(af_d)
    and not missing(num_an) and not missing(em1) and not missing(em2)
    and not missing(em3) and not missing(dptcfo) and not missing(size));
  complete_sicfb=(not missing(dtax_sicfb) and not missing(btd_sicfb) and not missing(dfin_sicfb)
    and not missing(ptroa) and not missing(nold) and not missing(for_d)
    and not missing(lev) and not missing(mtb) and not missing(af_d)
    and not missing(num_an) and not missing(em1) and not missing(em2)
    and not missing(em3) and not missing(dptcfo) and not missing(size));
  sample_nol0=(not missing(dtax_nol0) and not missing(btd) and not missing(dfin)
    and not missing(ptroa) and not missing(nold) and not missing(for_d)
    and not missing(lev) and not missing(mtb) and not missing(af_d)
    and not missing(num_an) and not missing(em1) and not missing(em2)
    and not missing(em3) and not missing(dptcfo) and not missing(size));
  sample_gw=(complete_main=1 and not missing(dtax_gw));
  sample_lag2=(complete_main=1 and not missing(dtax_lag2));
  sample_tax_common=(complete_main=1 and not missing(dtax_gw)
    and not missing(dtax_lag2) and not missing(dtax_nol0));
  sample_dfin_common=(complete_main=1 and not missing(dfin_rec_common) and not missing(dfin_rect));
  sample_onecent=(complete_main=1 and not missing(em1_raw) and not missing(em2_raw) and not missing(em3_raw));
  sample_onecent_peak=(sample_onecent=1 and not missing(num_an) and not missing(num_an_peak));
  sample_indicators_observed=(complete_main=1 and not missing(nold_obs) and not missing(for_d_obs));
  sample_em3_covered=(complete_main=1 and analyst_status=1);
  sample_em3_noncovered=(complete_main=1 and analyst_status=2);
  sample_analyst_peak=(not missing(dtax) and not missing(btd) and not missing(dfin)
    and not missing(ptroa) and not missing(nold) and not missing(for_d)
    and not missing(lev) and not missing(mtb) and not missing(af_d) and not missing(num_an)
    and not missing(num_an_peak) and not missing(em1) and not missing(em2)
    and not missing(em3) and not missing(dptcfo) and not missing(size));
run;

proc sql;
  select count(*) as rows format=comma12., count(distinct gvkey) as firms format=comma12.
  from funda0 where fyear>=1991 and fyear<=2010;
  select count(*) as rows format=comma12., count(distinct gvkey) as firms format=comma12.
  from funda where fyear>=1991 and fyear<=2010;
  select count(*) as rows format=comma12., count(distinct gvkey) as firms format=comma12.
  from reg2 where complete_main=1;
  select count(*) as annual_rows format=comma12.,
         sum(case when usinc=1 then 1 else 0 end) as dated_us format=comma12.,
         sum(case when usinc=0 then 1 else 0 end) as dated_nonus format=comma12.,
         sum(case when stko in (1,2) then 1 else 0 end) as current_subsidiary format=comma12.,
         sum(case when ceq>0 then 1 else 0 end) as positive_equity format=comma12.,
         sum(case when not missing(sich) and not (floor(sich/100)=49
                    or (floor(sich/100)>=60 and floor(sich/100)<=69)) then 1 else 0 end)
           as valid_primary_sic format=comma12.,
         sum(case when usinc=1 and (missing(stko) or stko not in (1,2))
                    and ceq>0 and not missing(sich)
                    and floor(sich/100) ne 49
                    and not (floor(sich/100)>=60 and floor(sich/100)<=69)
                  then 1 else 0 end) as premeasurement_main format=comma12.
  from panel1 where fyear>=1991 and fyear<=2010;
  select count(*) as main_construct_eligible format=comma12.
  from br_main;
  select count(*) as eq1_complete format=comma12.
  from txin_main;
  select count(*) as eq1_supported format=comma12.
  from txfit_main;
  select count(*) as eq3_complete format=comma12.
  from acin_main;
  select count(*) as eq3_supported format=comma12.
  from acfit_main;
  select fyear, count(*) as n format=comma12., count(distinct gvkey) as firms format=comma10.
  from reg2 where complete_main=1 group by fyear order by fyear;
  select us_status, count(*) as n format=comma12.
  from panel1 where fyear>=1991 and fyear<=2010 group by us_status;
  select stko_status, stko, count(*) as n format=comma12.
  from panel1 where fyear>=1991 and fyear<=2010 group by stko_status, stko;
  select count(*) as all_rows format=comma12.,
         sum(case when not missing(sich) then 1 else 0 end) as sich_rows format=comma12.,
         sum(case when missing(sich) and not missing(siccd_unique) then 1 else 0 end) as dated_sic_fills format=comma12.,
         sum(case when not missing(sich) and not missing(siccd_unique) and floor(sich/100)=floor(siccd_unique/100) then 1 else 0 end) as paired_2digit_agree format=comma12.,
         sum(case when not missing(sich) and not missing(siccd_unique) and floor(sich/100) ne floor(siccd_unique/100) then 1 else 0 end) as paired_2digit_disagree format=comma12.
  from reg2;
  select count(*) as n_main format=comma12. from reg2 where complete_main=1;
  select count(*) as n_fic format=comma12. from reg2 where complete_fic=1;
  select count(*) as n_public_status format=comma12. from reg2 where complete_pub=1;
  select count(*) as n_sic_fallback format=comma12. from reg2 where complete_sicfb=1;
  select count(*) as n_gdwl format=comma12. from reg2 where sample_gw=1;
  select count(*) as n_lag2 format=comma12. from reg2 where sample_lag2=1;
  select count(*) as n_tax_common format=comma12. from reg2 where sample_tax_common=1;
  select count(*) as n_nolzero format=comma12. from reg2 where sample_nol0=1;
  select count(*) as n_dfin_common format=comma12. from reg2 where sample_dfin_common=1;
  select count(*) as n_onecent format=comma12. from reg2 where sample_onecent=1;
  select count(*) as n_onecent_peak format=comma12. from reg2 where sample_onecent_peak=1;
  select count(*) as n_indicators_observed format=comma12.
  from reg2 where sample_indicators_observed=1;
  select analyst_status, af_d, count(*) as n format=comma12.
  from reg2 group by analyst_status, af_d;
  select analyst_status, count(*) as n format=comma12.
  from reg2 group by analyst_status;
  select analyst_status, count(*) as n format=comma12.
  from reg2 where complete_main=1 group by analyst_status;
  select count(*) as n_analyst_peak format=comma12. from reg2 where sample_analyst_peak=1;
  select count(*) as em3_guard_hits format=comma12. from reg2 where complete_main=1 and em3=1;
  select count(*) as em3_raw_hits format=comma12. from reg2 where complete_main=1 and em3_raw=1;
  select sum(af_d) as af_d_ones format=comma12., count(*) as n format=comma12.
  from reg2 where complete_main=1;
quit;

proc sql;
  create table unadj_sum0 as
  select ticker, fpedats, statpers, medest, curcode
  from ibes.statsumu_epsus
  where upcase(strip(measure))='EPS' and upcase(strip(fiscalp))='ANN'
    and fpi='1' and usfirm=1 and upcase(strip(estflag))='P'
    and fpedats between '01JAN1990'd and '31MAY2011'd
    and statpers between '01JAN1990'd and '16FEB2012'd
    and not missing(ticker) and not missing(statpers) and not missing(fpedats)
    and not missing(medest);
  create table unadj_sum as
  select ticker, fpedats, statpers, count(medest) as nmed,
         min(medest) as medlo, max(medest) as medhi,
         count(distinct curcode) as ncur, min(curcode) as curcode
  from unadj_sum0 group by ticker, fpedats, statpers;
  create table unadj_act0 as
  select ticker, pends, anndats, value, curr_act
  from ibes.actu_epsus
  where upcase(strip(measure))='EPS' and upcase(strip(pdicity))='ANN'
    and usfirm=1 and not missing(ticker) and not missing(pends)
    and not missing(anndats) and not missing(value);
  create table unadj_act as
  select ticker, pends, anndats, count(value) as nval,
         min(value) as vallo, max(value) as valhi,
         count(distinct curr_act) as ncurr, min(curr_act) as curr_act
  from unadj_act0 group by ticker, pends, anndats;
  create table unadj_match0 as
  select l.gvkey, l.fpedats, l.ticker, l.statpers,
         l.medest as adj_med, l.actual as adj_act,
         l.curcode as adj_cur, l.curr_act as adj_actcur,
         s.medlo as unadj_med, a.vallo as unadj_act,
         s.curcode as unadj_cur, a.curr_act as unadj_actcur
  from iblast as l
  inner join unadj_sum as s
    on l.ticker=s.ticker and l.fpedats=s.fpedats and l.statpers=s.statpers
  inner join unadj_act as a
    on l.ticker=a.ticker and l.fpedats=a.pends and l.anndats_act=a.anndats
  where s.nmed=1 and s.ncur=1 and a.nval=1 and a.ncurr=1
    and upcase(strip(l.curcode))=upcase(strip(s.curcode))
    and upcase(strip(l.curr_act))=upcase(strip(a.curr_act));
  create table unadj_flags as
  select r.gvkey, r.fyear, r.complete_main,
         b.fpedats, b.ticker, b.statpers, b.adj_med, b.adj_act,
         b.adj_cur, b.adj_actcur, b.unadj_med, b.unadj_act,
         b.unadj_cur, b.unadj_actcur,
         (round(b.adj_act-b.adj_med,1e-7)>0
           and round(b.adj_act-b.adj_med,1e-7)<=.01) as em3_adj,
         (round(b.unadj_act-b.unadj_med,1e-7)>0
           and round(b.unadj_act-b.unadj_med,1e-7)<=.01) as em3_unadj
  from reg2 as r inner join unadj_match0 as b
    on r.gvkey=b.gvkey and r.datadate=b.fpedats;
  select count(*) as aligned_pairs format=comma12.,
         sum(case when upcase(strip(adj_cur))='USD'
                    and upcase(strip(adj_actcur))='USD'
                    and upcase(strip(unadj_cur))='USD'
                    and upcase(strip(unadj_actcur))='USD' then 1 else 0 end)
           as aligned_usd_pairs format=comma12.,
         sum(case when complete_main=1
                    and upcase(strip(adj_cur))='USD'
                    and upcase(strip(adj_actcur))='USD'
                    and upcase(strip(unadj_cur))='USD'
                    and upcase(strip(unadj_actcur))='USD' then 1 else 0 end)
           as primary_complete_usd_pairs format=comma12.,
         sum(case when complete_main=1 and em3_adj=1 and em3_unadj=0
                    and upcase(strip(adj_cur))='USD'
                    and upcase(strip(adj_actcur))='USD'
                    and upcase(strip(unadj_cur))='USD'
                    and upcase(strip(unadj_actcur))='USD' then 1 else 0 end)
           as adjusted_only format=comma12.,
         sum(case when complete_main=1 and em3_adj=0 and em3_unadj=1
                    and upcase(strip(adj_cur))='USD'
                    and upcase(strip(adj_actcur))='USD'
                    and upcase(strip(unadj_cur))='USD'
                    and upcase(strip(unadj_actcur))='USD' then 1 else 0 end)
           as unadjusted_only format=comma12.
  from unadj_flags;
quit;

data out.reg;
  set reg2;
  label dtax="Discretionary permanent differences"
        btd="Book-tax differences"
        dfin="Performance-matched discretionary accruals"
        ptroa="Pre-tax return on assets"
        nold="Net operating loss carryforwards"
        for_d="Foreign pre-tax income"
        lev="Leverage"
        mtb="Market-to-book"
        af_d="Analyst coverage indicator"
        num_an="Analyst count divided by lagged assets"
        em1="Small positive net income"
        em2="Small positive change in net income"
        em3="Small positive analyst earnings surprise"
        dptcfo="Change in pre-tax operating cash flow"
        size="Log total assets";
run;
