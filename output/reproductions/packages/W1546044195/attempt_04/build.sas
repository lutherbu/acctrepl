options errorabend nodate nonumber nocenter ls=180 ps=80;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&root/comp/d_na" access=readonly;
libname fx "&root/comp/d_global/currency" access=readonly;
libname crsp "&root/crsp/a_stock" access=readonly;
libname ccm "&root/crsp/a_ccm" access=readonly;
libname ibes "&root/ibes" access=readonly;
libname ic "&root/wrdsapps/linking/iclink" access=readonly;
libname frb "&root/frb" access=readonly;
libname out "data";

filename f48zip zip "%sysget(ACCTREPL_INPUT_15)" member="Siccodes48.txt";
data f48;
 length line $400 ind siclo sichi 8;
 retain ind;
 infile f48zip truncover;
 input line $char400.;
 if prxmatch('/^\s*[0-9]{1,2}\s+\S+/',line) then ind=input(scan(strip(line),1,' '),best.);
 else if prxmatch('/^\s*[0-9]{4}-[0-9]{4}/',line) then do;
   token=scan(strip(line),1,' ');
   siclo=input(scan(token,1,'-'),best.);
   sichi=input(scan(token,2,'-'),best.);
   if not missing(ind) then output;
 end;
 keep ind siclo sichi;
run;

data fx0;
 set fx.g_exrt_mth(keep=datadate fromcurm tocurm exratm);
 if fromcurm='GBP' and tocurm in ('CAD','USD') and not missing(exratm) and exratm>0;
 monthkey=intnx('month',datadate,0,'e');
 keep monthkey tocurm exratm;
run;
proc sql;
 create table fxagg as
 select monthkey,tocurm,count(*) as n,min(exratm) as rate
 from fx0 group by monthkey,tocurm;
 create table fxpair as
 select c.monthkey,c.rate as cad_per_gbp,c.n as ncad,
  u.rate as usd_per_gbp,u.n as nusd
 from fxagg c inner join fxagg u on c.monthkey=u.monthkey
 where c.tocurm='CAD' and u.tocurm='USD';
quit;
data fx1;
 set fxpair;
 if ncad=1 and nusd=1 and cad_per_gbp>0 then rate=usd_per_gbp/cad_per_gbp;
 else rate=.;
run;

data f0;
 set comp.funda(keep=gvkey datadate fyear fyr indfmt datafmt consol popsrc curcd
  at dltt ceq seq ib ni dvc dvt dv dvpsp_f dvpsx_f csho prcc_f sich
  where=(datadate between '01jan1972'd and '31dec1999'd
   and indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'));
 if missing(gvkey) or missing(fyear) then delete;
run;
proc sort data=f0; by gvkey fyear datadate; run;
proc sql;
 create table f0cnt as select gvkey,fyear,count(*) as n
 from f0 group by gvkey,fyear;
 create table f1 as select a.*
 from f0 a inner join f0cnt b
 on a.gvkey=b.gvkey and a.fyear=b.fyear and b.n=1;
quit;
proc sql;
 create table f1x as select a.*,b.rate as fxrate
 from f1 a left join fx1 b
 on intnx('month',a.datadate,0,'e')=b.monthkey;
quit;
data f1;
 set f1x;
 if curcd='USD' then do; fxrate=1; cur_ok=1; end;
 else if curcd='CAD' and not missing(fxrate) then cur_ok=1;
 else cur_ok=0;
 if cur_ok then do;
   at_usd=at*fxrate; dltt_usd=dltt*fxrate; ceq_usd=ceq*fxrate;
   seq_usd=seq*fxrate; ib_usd=ib*fxrate; ni_usd=ni*fxrate;
   dvc_usd=dvc*fxrate; dvt_usd=dvt*fxrate; dv_usd=dv*fxrate;
 end;
run;
proc sort data=f1; by gvkey datadate; run;

data lnk;
 set ccm.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno lpermco linkdt linkenddt);
 if linkprim in ('P','C') and linktype in ('LC','LU') and lpermno>0 and not missing(gvkey);
run;
data names;
 set crsp.dsenames(keep=permno namedt nameendt siccd);
 if siccd>0 and siccd<9900;
run;
proc sql;
 create table hs0 as
 select a.gvkey,a.datadate,count(distinct n.siccd) as nsic,min(n.siccd) as crsic
 from f1 a inner join lnk l on a.gvkey=l.gvkey
  and (missing(l.linkdt) or l.linkdt<=a.datadate)
  and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
 inner join names n on n.permno=l.lpermno and n.namedt<=a.datadate
  and (missing(n.nameendt) or n.nameendt>=a.datadate)
 group by a.gvkey,a.datadate;
 create table histind as
 select a.*,h.nsic,h.crsic,
   case when a.sich>0 and a.sich<9900 then a.sich
        when h.nsic=1 then h.crsic else . end as sic_used,
   case when a.sich>0 and a.sich<9900 then 'SICH'
        when h.nsic=1 then 'CRSP dated' else 'Missing' end as sic_source length=16
 from f1 a left join hs0 h on a.gvkey=h.gvkey and a.datadate=h.datadate;
 create table annual as
 select a.*,m.ind as ff48
 from histind a left join f48 m
  on a.sic_used between m.siclo and m.sichi;
quit;
proc sql;
 create table sicdiag as
 select fyear,count(*) as nrows,count(sich) as nsich,
  sum(nsic=1) as ncrunique,sum(nsic>1) as ncrambig,
  count(sic_used) as nany,sum(sich>0 and nsic=1 and int(sich/100) ne int(crsic/100)) as n_sic2diff
 from annual group by fyear;
quit;

data rates;
 set frb.rates_daily(keep=date dgs10 where=(date between '01jan1982'd and '31dec1998'd and not missing(dgs10)));
 if month(date)=6;
 year=year(date);
run;
proc sort data=rates; by year date; run;
data rates;
 set rates; by year date;
 if last.year;
 rf=dgs10/100;
 keep year date rf dgs10;
run;

data ibs0;
 set ibes.statsum_epsus(keep=ticker statpers measure fiscalp fpi estflag curcode usfirm
  numest meanest medest stdev fpedats actual actdats_act anndats_act curr_act
  where=(statpers between '01jan1978'd and '31dec1999'd and measure='EPS'
   and usfirm=1 and estflag='P' and curcode='USD' and ticker ne ' '
   and fpi in ('0','1','2')));
 if fpi='0' and fiscalp ne 'LTG' then delete;
 if fpi ne '0' and (fiscalp ne 'ANN' or missing(fpedats)) then delete;
run;
proc sql;
 create table ibcnt as select ticker,statpers,fpi,count(*) as n
 from ibs0 group by ticker,statpers,fpi;
 create table ibs1 as select a.*
 from ibs0 a inner join ibcnt b on a.ticker=b.ticker and a.statpers=b.statpers
  and a.fpi=b.fpi and b.n=1;
quit;

data ibsu0;
 set ibes.statsumu_epsus(keep=ticker statpers measure fiscalp fpi estflag curcode usfirm
  numest fpedats meanest medest stdev
  where=(statpers between '01jan1983'd and '31dec1998'd and measure='EPS'
   and usfirm=1 and estflag='P' and curcode='USD' and ticker ne ' '
   and fpi in ('1','2')));
 if fiscalp ne 'ANN' or missing(fpedats) then delete;
run;
proc sql;
 create table ibsu1 as
 select ticker,statpers,fpi,count(*) as n,max(numest) as numest,max(fpedats) as fpedats,
  max(meanest) as umean,max(stdev) as ustdev
 from ibsu0 group by ticker,statpers,fpi;
quit;

proc sql;
 create table junstat as
 select ticker,year(statpers) as year,max(statpers) as statpers
 from ibsu1 where month(statpers)=6 and year(statpers) between 1983 and 1998
 group by ticker,calculated year;
 create table fbase as
 select a.ticker,a.statpers,intnx('month',a.statpers,0,'e') as cutoff format=yymmdd10.,
  year(a.statpers) as year,a.fpedats as end1 format=yymmdd10.,a.umean as eps1_raw,
  a.numest,a.ustdev as disp_raw,a.fpi
 from ibsu1 a inner join junstat j on a.ticker=j.ticker and a.statpers=j.statpers
 where a.fpi='1' and a.n=1;
 create table forms0 as
 select a.ticker,a.statpers,a.cutoff,a.year,a.end1,a.eps1_raw,a.numest,a.disp_raw,
  b.fpedats as end2 format=yymmdd10.,b.umean as eps2_raw,b.numest as numest2,
  c.meanest as ltgpts,
  c.meanest/100 as ltg,
  (b.fpedats=intnx('month',a.end1,12,'end')) as gap12,
  (a.end1>=a.statpers) as fwd1,
  d1.medest as eps1_adj_median,d2.medest as eps2_adj_median,
  d1.meanest as eps1_adj_mean,d2.meanest as eps2_adj_mean,
  d1.numest as adj_numest1,d2.numest as adj_numest2,
  (nmiss(d1.medest,d2.medest)=0) as adjmed_pair
 from fbase a inner join ibsu1 b
  on a.ticker=b.ticker and a.statpers=b.statpers and b.fpi='2' and b.n=1 and b.fpedats>a.end1
 inner join ibs1 c
  on a.ticker=c.ticker and a.statpers=c.statpers and c.fpi='0'
 left join ibs1 d1 on a.ticker=d1.ticker and a.statpers=d1.statpers
  and d1.fpi='1' and d1.fpedats=a.end1 and d1.numest=a.numest
 left join ibs1 d2 on a.ticker=d2.ticker and a.statpers=d2.statpers
  and d2.fpi='2' and d2.fpedats=b.fpedats and d2.numest=b.numest
 where nmiss(a.eps1_raw,b.umean,c.meanest)=0
  and c.fpi='0' and c.estflag='P' and c.curcode='USD';
 create table forms1 as select * from forms0;
quit;

proc sql;
 create table iblink0 as
 select distinct a.ticker,a.statpers,i.permno
 from forms1 a inner join ic.ibcrsphist i on i.ticker=a.ticker
 where i.permno>0 and i.score in (0,1)
  and (missing(i.sdate) or i.sdate<=a.statpers)
  and (missing(i.edate) or i.edate>=a.cutoff);
 create table iblink1 as
 select ticker,statpers,count(distinct permno) as nperm,min(permno) as permno
 from iblink0 group by ticker,statpers;
 create table ccm0 as
 select distinct a.ticker,a.statpers,i.permno,l.gvkey
 from forms1 a inner join iblink1 i
 on a.ticker=i.ticker and a.statpers=i.statpers and i.nperm=1
 inner join lnk l on l.lpermno=i.permno
  and (missing(l.linkdt) or l.linkdt<=a.cutoff)
  and (missing(l.linkenddt) or l.linkenddt>=a.cutoff);
 create table ccm1 as
 select ticker,statpers,count(distinct gvkey) as ngv,min(gvkey) as gvkey,
  count(distinct permno) as nperm,min(permno) as permno
 from ccm0 group by ticker,statpers;
 create table mprice0 as
 select permno,intnx('month',date,0,'e') as cutoff format=yymmdd10.,
  count(*) as n, min(prc) as prc,min(shrout) as shrout,min(ret) as mret,
  min(cfacshr) as cfend,min(cfacpr) as cpfend
 from crsp.msf(keep=permno date prc shrout ret cfacshr cfacpr
  where=(date between '01jan1983'd and '31dec1998'd))
 where month(date)=6 group by permno,calculated cutoff;
 create table mprice as select * from mprice0 where n=1;
 create table preccm0 as
 select a.ticker,a.statpers,a.year,a.numest,a.eps1_raw,a.eps2_raw,a.ltg,
  i.permno,p.prc,p.shrout,abs(p.prc)*p.shrout/1000 as mve_m
 from forms1 a inner join iblink1 i on a.ticker=i.ticker and a.statpers=i.statpers and i.nperm=1
 inner join mprice p on p.permno=i.permno and p.cutoff=a.cutoff
 where a.numest>=5 and a.eps1_raw>0 and a.eps2_raw>0 and not missing(a.ltg)
  and not missing(p.prc) and p.prc ne 0 and p.shrout>0
  and abs(p.prc)*p.shrout/1000>=100;
 create table attr_preccm as select a.year,count(*) as n_preccm,
  sum(a.end1<a.statpers) as n_end1_before_statpers
 from preccm0 p inner join forms1 a on p.ticker=a.ticker and p.statpers=a.statpers
 group by a.year;
 create table sf0 as
 select a.ticker,a.statpers,c.permno,d.date,d.cfacshr
 from forms1 a inner join ccm1 c on a.ticker=c.ticker and a.statpers=c.statpers
 inner join crsp.dsf d on d.permno=c.permno and d.date<=a.statpers
  and d.date>=a.statpers-5
 where c.ngv=1 and c.nperm=1 and d.cfacshr>0;
 create table sfmax as
 select ticker,statpers,max(date) as sfdate
 from sf0 group by ticker,statpers;
 create table sfstat as
 select a.ticker,a.statpers,a.permno,a.cfacshr as cfstat
 from sf0 a inner join sfmax b
 on a.ticker=b.ticker and a.statpers=b.statpers and a.date=b.sfdate;
 create table cand0 as
 select a.*,c.gvkey,c.ngv,c.nperm,c.permno,p.prc,p.shrout,p.mret,p.cfend,p.cpfend,
  s.cfstat,p.cfend/s.cfstat as shratio,
  a.eps1_raw*(p.cfend/s.cfstat) as eps1,
  a.eps2_raw*(p.cfend/s.cfstat) as eps2,
  a.disp_raw*(p.cfend/s.cfstat) as disp,
  case when not missing(p.prc) and not missing(p.shrout)
   then abs(p.prc)*p.shrout/1000 else . end as mve_m,
  case when not missing(p.prc) and not missing(p.shrout)
   then abs(p.prc)*p.shrout*1000 else . end as mve_usd,
  (a.numest>=5) as scr_analyst,(a.eps1_raw>0 and a.eps2_raw>0) as scr_eps,
  (not missing(a.ltg)) as scr_ltg
 from forms1 a left join ccm1 c on a.ticker=c.ticker and a.statpers=c.statpers
 left join mprice p on p.permno=c.permno and p.cutoff=a.cutoff
 left join sfstat s on a.ticker=s.ticker and a.statpers=s.statpers and c.permno=s.permno;
 create table cand1 as
 select a.* from cand0 a
 where a.ngv=1 and a.nperm=1 and not missing(a.prc) and a.prc ne 0 and a.shrout>0
  and a.cfend>0 and a.cfstat>0
  and a.mve_m>=100 and a.scr_analyst=1 and a.scr_eps=1 and a.scr_ltg=1;
 create table attr_screen as
 select year,count(*) as n_ibespairs,
  sum(gap12=1) as n_exact_12mo_gap,sum(fwd1=0) as n_expired_fy1,
  sum(adjmed_pair=1) as n_unique_adjusted_medians,
  sum(ngv=1 and nperm=1) as n_unique_link,
  sum(ngv=1 and nperm=1 and not missing(prc) and prc ne 0 and shrout>0
   and cfend>0 and cfstat>0) as n_price_sharebasis,
  sum(ngv=1 and nperm=1 and not missing(prc) and prc ne 0 and shrout>0
   and cfend>0 and cfstat>0 and scr_analyst=1) as n_analysts5,
  sum(ngv=1 and nperm=1 and not missing(prc) and prc ne 0 and shrout>0
   and cfend>0 and cfstat>0 and scr_analyst=1 and scr_eps=1) as n_positive_eps,
  sum(ngv=1 and nperm=1 and not missing(prc) and prc ne 0 and shrout>0
   and cfend>0 and cfstat>0 and scr_analyst=1 and scr_eps=1 and scr_ltg=1) as n_ltg,
  sum(ngv=1 and nperm=1 and not missing(prc) and prc ne 0 and shrout>0
   and cfend>0 and cfstat>0 and scr_analyst=1 and scr_eps=1 and scr_ltg=1
   and mve_m>=100) as n_mve100
 from cand0 group by year;
quit;
proc sort data=cand1; by gvkey year ticker; run;
proc sql;
 create table gcnt as select gvkey,year,count(*) as n
 from cand1 group by gvkey,year;
 create table attr_unique as
 select year,sum(n) as n_after_screens,count(*) as n_firmyears,
  sum(n>1) as n_ambiguous_firmyears,sum(n=1) as n_kept_firmyears
 from gcnt group by year;
 create table cand as select a.* from cand1 a inner join gcnt b
 on a.gvkey=b.gvkey and a.year=b.year and b.n=1;
quit;
data cand;
 set cand;
 pair_verified=0;pair_conflict=0;f1_rawadj=.;f2_rawadj=.;pair_gap_rel=.;pair_other_raw_gap=.;rawadj_factor=.;
 if nmiss(numest,numest2,adj_numest1,adj_numest2,eps1_raw,eps2_raw,
   eps1_adj_mean,eps2_adj_mean)=0 and numest=adj_numest1 and numest2=adj_numest2
   and eps1_adj_mean>0 and eps2_adj_mean>0 then do;
  f1_rawadj=eps1_raw/eps1_adj_mean;f2_rawadj=eps2_raw/eps2_adj_mean;
  if nmiss(f1_rawadj,f2_rawadj)=0 and f1_rawadj>0 and f2_rawadj>0 then do;
   pair_verified=1;pair_gap_rel=abs(f1_rawadj-f2_rawadj)/max(abs(f1_rawadj),abs(f2_rawadj));
   if abs(eps1_adj_mean)>=abs(eps2_adj_mean) then do;
    rawadj_factor=f1_rawadj;pair_other_raw_gap=abs(eps2_adj_mean*rawadj_factor-eps2_raw);
   end;
   else do;
    rawadj_factor=f2_rawadj;pair_other_raw_gap=abs(eps1_adj_mean*rawadj_factor-eps1_raw);
   end;
   pair_conflict=(pair_gap_rel>.05 and pair_other_raw_gap>.05);
  end;
 end;
run;

data perm; set cand(keep=permno); if not missing(permno);run;
proc sort data=perm nodupkey; by permno; run;

data msfsub;
 if 0 then set perm(keep=permno);
 if _n_=1 then do;
   declare hash h(dataset:'perm');
   h.definekey('permno'); h.definedone();
 end;
 set crsp.msf(keep=permno date ret where=(date between '01jun1978'd and '30jun1998'd));
 if h.check()=0;
 monthkey=intnx('month',date,0,'e');
 keep permno date monthkey ret;
run;
data msisub;
 set crsp.msi(keep=date vwretd where=(date between '01jun1978'd and '30jun1998'd));
 monthkey=intnx('month',date,0,'e');
 keep monthkey vwretd;
run;
proc sql;
 create table mret0 as
 select c.gvkey,c.ticker,c.year,c.permno,m.monthkey,m.ret,i.vwretd
 from cand c inner join msfsub m on c.permno=m.permno
 inner join msisub i on m.monthkey=i.monthkey
 where m.monthkey>=intnx('month',c.cutoff,-60,'e')
  and m.monthkey<intnx('month',c.cutoff,0,'e');
 create table mretcnt as
 select gvkey,year,count(*) as n,std(vwretd) as sdmarket
 from mret0 where nmiss(ret,vwretd)=0 group by gvkey,year;
 create table mretfit as
 select a.* from mret0 a inner join mretcnt b
 on a.gvkey=b.gvkey and a.year=b.year
 where b.n=60 and b.sdmarket>0 and nmiss(a.ret,a.vwretd)=0;
quit;
proc sort data=mretfit; by gvkey year monthkey; run;
proc reg data=mretfit outest=beta0 noprint;
 by gvkey year;
 model ret=vwretd;
quit;
data beta1;
 set beta0;
 if _type_='PARMS';
 beta=vwretd;
 keep gvkey year beta;
run;
proc sql;
 create table beta as
 select a.gvkey,a.year,case when b.n=60 and not missing(a.beta) then min(4,max(.2,a.beta)) else . end as beta,
  b.n as nbeta
 from beta1 a left join mretcnt b on a.gvkey=b.gvkey and a.year=b.year;
quit;

data dsfsub;
 if 0 then set perm(keep=permno);
 if _n_=1 then do;
   declare hash h(dataset:'perm');
   h.definekey('permno'); h.definedone();
 end;
 set crsp.dsf(keep=permno date ret where=(date between '01jan1982'd and '30jun1998'd));
 if h.check()=0;
 keep permno date ret;
run;
data dsisub;
 set crsp.dsi(keep=date vwretd where=(date between '01jan1982'd and '30jun1998'd));
 keep date vwretd;
run;
proc sql;
 create table dret0 as
 select c.gvkey,c.year,c.permno,d.date,d.ret,i.vwretd
 from cand c inner join dsfsub d on c.permno=d.permno
 inner join dsisub i on d.date=i.date
 where d.date>intnx('day',c.cutoff,-365,'same') and d.date<=c.cutoff;
 create table dretcnt as
 select gvkey,year,count(*) as n,std(vwretd) as sdmarket
 from dret0 where nmiss(ret,vwretd)=0 group by gvkey,year;
 create table dretfit as
 select a.* from dret0 a inner join dretcnt b
 on a.gvkey=b.gvkey and a.year=b.year
 where b.n>=3 and b.sdmarket>0 and nmiss(a.ret,a.vwretd)=0;
quit;
proc sort data=dretfit; by gvkey year date; run;
proc reg data=dretfit noprint;
 by gvkey year;
 model ret=vwretd;
 output out=dres r=eres;
quit;
proc means data=dres noprint;
 by gvkey year;
 var eres;
 output out=unsyst0(drop=_type_ _freq_) n=ndaily var=unsyst std=unsyst_sd;
run;

data q4;
 set comp.fundq(keep=gvkey datadate fqtr rdq indfmt datafmt consol popsrc curcdq
  where=(datadate between '01jan1977'd and '31dec1998'd and fqtr=4
   and indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'
   and curcdq='USD' and not missing(rdq) and rdq>datadate));
run;
proc sql;
 create table q4cnt as select gvkey,datadate,count(*) as n,min(rdq) as rdq
 from q4 group by gvkey,datadate;
quit;

data h0;
 set ibs1;
 if fpi='1' and nmiss(fpedats,meanest)=0 and statpers<=fpedats;
run;
proc sql;
 create table hdate0 as
 select distinct h.ticker,h.fpedats,h.statpers,h.meanest,h.actual,
  h.anndats_act,h.actdats_act,h.curr_act
 from h0 h;
 create table hdatem as
 select distinct a.*,i.permno,l.gvkey
 from hdate0 a inner join ic.ibcrsphist i on i.ticker=a.ticker
  and i.permno>0 and i.score in (0,1)
  and (missing(i.sdate) or i.sdate<=a.fpedats)
  and (missing(i.edate) or i.edate>=a.fpedats)
 inner join lnk l on l.lpermno=i.permno
  and (missing(l.linkdt) or l.linkdt<=a.fpedats)
  and (missing(l.linkenddt) or l.linkenddt>=a.fpedats);
 create table hcnt as
 select gvkey,fpedats,count(distinct ticker) as nt,count(distinct permno) as np
 from hdatem group by gvkey,fpedats;
 create table hlast as
 select gvkey,fpedats,max(statpers) as laststat
 from hdatem group by gvkey,fpedats;
 create table hist1 as
 select h.* from hdatem h inner join hcnt c
  on h.gvkey=c.gvkey and h.fpedats=c.fpedats and c.nt=1 and c.np=1
 inner join hlast z on h.gvkey=z.gvkey and h.fpedats=z.fpedats and h.statpers=z.laststat;
 create table hist2 as
 select h.*,case when missing(h.anndats_act) and q.n=1 then q.rdq
                 else h.anndats_act end as pubdate,
  (missing(h.anndats_act) and q.n=1) as rdq_used
 from hist1 h left join q4cnt q on h.gvkey=q.gvkey and h.fpedats=q.datadate;
 create table hist4 as select * from hist2
  where not missing(actual) and not missing(meanest) and curr_act='USD';
 create table histfac0 as
 select h.gvkey,h.fpedats,h.statpers,h.permno,d.date,d.cfacshr
 from hist4 h inner join crsp.dsf d on d.permno=h.permno
  and d.date<=h.statpers and d.date>=h.statpers-5 and d.cfacshr>0;
 create table histfacmax as
 select gvkey,fpedats,statpers,max(date) as statdate
 from histfac0 group by gvkey,fpedats,statpers;
 create table histfac as
 select a.gvkey,a.fpedats,a.statpers,a.permno,a.cfacshr as cfstat
 from histfac0 a inner join histfacmax b
 on a.gvkey=b.gvkey and a.fpedats=b.fpedats and a.statpers=b.statpers
 and a.date=b.statdate;
 create table maehist as
 select c.gvkey,c.ticker,c.year,c.end1,c.cutoff,c.cfend,
  h.fpedats,h.meanest,h.actual,h.pubdate,h.rdq_used,h.anndats_act,
  h.meanest as fcast_cur,h.actual as actual_cur,
  abs(h.meanest-h.actual) as errabs,abs(h.actual) as actabs,
  (not missing(h.pubdate) and h.pubdate<=c.cutoff) as known
 from cand c inner join hist4 h on c.gvkey=h.gvkey and h.ticker=c.ticker
 where h.fpedats=intnx('month',c.end1,-12,'e')
  or h.fpedats=intnx('month',c.end1,-24,'e')
  or h.fpedats=intnx('month',c.end1,-36,'e')
  or h.fpedats=intnx('month',c.end1,-48,'e')
  or h.fpedats=intnx('month',c.end1,-60,'e');
 create table hagg as
 select gvkey,year,count(*) as n5,sum(errabs) as sumerr,sum(actabs) as sumact,
  mean(actual_cur) as mean_eps,std(actual_cur) as std_eps,
  mean(abs(actual_cur)) as mean_abs,sum(rdq_used) as rdq_n
 from maehist where known=1 group by gvkey,year;
 create table hagg_strict as
 select gvkey,year,count(*) as nstrict,sum(errabs) as stricterr,sum(actabs) as strictact
 from maehist where known=1 and not missing(anndats_act)
 group by gvkey,year;
 create table earn0 as
 select c.*,case when h.n5=5 and h.sumact>0 then h.sumerr/h.sumact else . end as mae,
  case when h.n5=5 and h.mean_abs>0 then h.std_eps/h.mean_abs else . end as epsvar_abs,
  case when h.n5=5 and h.mean_eps>0 then h.std_eps/h.mean_eps else . end as epsvar_signed,
  h.n5,h.rdq_n,h.mean_eps,h.std_eps,h.mean_abs,
  case when hs.nstrict=5 and hs.strictact>0 then hs.stricterr/hs.strictact else . end as mae_strict,
  c.disp as dispersion
 from cand c left join hagg h on c.gvkey=h.gvkey and c.year=h.year
 left join hagg_strict hs on c.gvkey=hs.gvkey and c.year=hs.year;
quit;
data earn1;
 set earn0;
 if mae>0 and epsvar_abs>0 and dispersion>0 then do;
   lmae=log(mae); lepsvar=log(epsvar_abs); ldisp=log(dispersion);
 end;
 if mae>0 and epsvar_signed>0 and dispersion>0 then do;
   lmae_s=log(mae); lepsvar_s=log(epsvar_signed); ldisp_s=log(dispersion);
 end;
run;
data earn1_fit; set earn1; if year>=1984 and nmiss(lmae,lepsvar,ldisp)=0; run;
data earn1_score; set earn1; if nmiss(lmae,lepsvar,ldisp)=0; run;
data earn1_s_fit; set earn1; if year>=1984 and nmiss(lmae_s,lepsvar_s,ldisp_s)=0; run;
data earn1_s_score; set earn1; if nmiss(lmae_s,lepsvar_s,ldisp_s)=0; run;
proc factor data=earn1_fit method=principal nfactors=1 score outstat=fac1;
 var lmae lepsvar ldisp;
run;
proc score data=earn1_score score=fac1 out=earnscore;
 var lmae lepsvar ldisp;
 id ticker statpers year;
run;
proc factor data=earn1_s_fit method=principal nfactors=1 score outstat=fac2;
 var lmae_s lepsvar_s ldisp_s;
run;
proc score data=earn1_s_score score=fac2 out=earnscore_s;
 var lmae_s lepsvar_s ldisp_s;
 id ticker statpers year;
run;
data earn1_na;
 set earn0;
 if mae>0 and epsvar_abs>0 and disp_raw>0 then do;
   lmae=log(mae);lepsvar=log(epsvar_abs);ldisp=log(disp_raw);
 end;
run;
data earn1_na_fit; set earn1_na; if year>=1984 and nmiss(lmae,lepsvar,ldisp)=0; run;
data earn1_na_score; set earn1_na; if nmiss(lmae,lepsvar,ldisp)=0; run;
proc factor data=earn1_na_fit method=principal nfactors=1 score outstat=fac3;
 var lmae lepsvar ldisp;
run;
proc score data=earn1_na_score score=fac3 out=earnscore_na;
 var lmae lepsvar ldisp;
 id ticker statpers year;
run;
proc sql;
 create table scorebase as select s.ticker,s.statpers,s.factor1,e.lmae
 from earnscore s inner join earn1 e on s.ticker=e.ticker and s.statpers=e.statpers;
 create table scorebase_s as select s.ticker,s.statpers,s.factor1,e.lmae_s as lmae
 from earnscore_s s inner join earn1 e on s.ticker=e.ticker and s.statpers=e.statpers;
 create table scorebase_na as select s.ticker,s.statpers,s.factor1,e.lmae
 from earnscore_na s inner join earn1_na e on s.ticker=e.ticker and s.statpers=e.statpers;
quit;
proc corr data=scorebase outp=scorecorr noprint; var lmae factor1; run;
proc corr data=scorebase_s outp=scorecorr_s noprint; var lmae factor1; run;
proc corr data=scorebase_na outp=scorecorr_na noprint; var lmae factor1; run;
data sign1; set scorecorr; if _type_='CORR' and _name_='lmae';
 direction=ifn(factor1<0,-1,1);keep direction;run;
data sign2; set scorecorr_s; if _type_='CORR' and _name_='lmae';
 direction=ifn(factor1<0,-1,1);keep direction;run;
data sign3; set scorecorr_na; if _type_='CORR' and _name_='lmae';
 direction=ifn(factor1<0,-1,1);keep direction;run;
data earnscore_o;
 if _n_=1 then set sign1;set earnscore;factor1=factor1*direction;drop direction;run;
data earnscore_s_o;
 if _n_=1 then set sign2;set earnscore_s;factor1=factor1*direction;drop direction;run;
data earnscore_na_o;
 if _n_=1 then set sign3;set earnscore_na;factor1=factor1*direction;drop direction;run;

proc sql;
 create table annual_hist as
 select a.gvkey,a.fyear,a.datadate,a.ff48,a.ib_usd,p.ceq_usd as prevceq,
  case when p.ceq_usd>0 and not missing(a.ib_usd) then a.ib_usd/p.ceq_usd else . end as roe
 from annual a left join annual p on a.gvkey=p.gvkey and p.fyear=a.fyear-1
  and a.fyr=p.fyr and a.curcd=p.curcd and p.cur_ok=1
 where a.cur_ok=1 and not missing(a.ff48);
quit;
data roeexp0;
 set annual_hist;
 do year=fyear+1 to fyear+10;
  if year>=1983 and year<=1998 then output;
 end;
run;
proc sql;
 create table roeexp1 as
 select a.*,case when q.n=1 then q.rdq
  else intnx('month',a.datadate,4,'end') end as pubdate format=yymmdd10.
 from roeexp0 a left join q4cnt q
 on a.gvkey=q.gvkey and a.datadate=q.datadate;
quit;
data roeexp; set roeexp1; if pubdate<=mdy(6,30,year); run;
proc means data=roeexp noprint;
 class year ff48;
 var roe;
 output out=roemed(drop=_type_ _freq_) n=nall median=medall;
run;
proc means data=roeexp(where=(roe>=0)) noprint;
 class year ff48;
 var roe;
 output out=roemed1(drop=_type_ _freq_) n=npos median=medpos;
run;
data roemed; set roemed; if missing(ff48) then delete; keep year ff48 nall medall; run;
data roemed1; set roemed1; if missing(ff48) then delete; keep year ff48 npos medpos; run;
proc sort data=roemed; by year ff48; run;
proc sort data=roemed1; by year ff48; run;
data target;
 merge roemed roemed1;
 by year ff48;
 if npos<1 then medpos=.;
 if nall<1 then medall=.;
run;

proc sql;
 create table bookpick as
 select c.gvkey,c.year,max(a.datadate) as bookdate format=yymmdd10.
 from cand c left join annual a on c.gvkey=a.gvkey and a.datadate<c.cutoff
  and a.datadate<c.end1 and a.cur_ok=1
  and intnx('month',a.datadate,4,'end')<=c.cutoff
 group by c.gvkey,c.year;
 create table recentpick as
 select c.gvkey,c.year,max(a.datadate) as recentdate format=yymmdd10.
 from cand c left join annual a on c.gvkey=a.gvkey and a.datadate<c.cutoff
  and a.datadate<c.end1 and a.cur_ok=1
  and intnx('month',a.datadate,4,'end')>c.cutoff
 group by c.gvkey,c.year;
 create table book0 as
 select c.gvkey,c.year,c.cutoff,c.permno,c.shrout,
  a.ceq_usd,a.dltt_usd,a.at_usd,a.dvc_usd,a.fyear,a.fyr,a.datadate as bookdate format=yymmdd10.,
  a.sic_used,a.sic_source,a.ff48 as ff48c,
  a.ceq_usd*1000/c.shrout as bookps,
  a.dltt_usd as debtusd,a.at_usd as assetsusd,a.dvc_usd as divusd
 from cand c left join bookpick b on c.gvkey=b.gvkey and c.year=b.year
 left join annual a on a.gvkey=b.gvkey and a.datadate=b.bookdate;
 create table latesthist as
 select c.gvkey,c.year,max(h.fpedats) as eps0date format=yymmdd10.
 from cand c left join hist4 h on h.gvkey=c.gvkey and h.ticker=c.ticker
  and h.fpedats<c.cutoff and h.fpedats<c.end1
  and not missing(h.pubdate) and h.pubdate<=c.cutoff
 group by c.gvkey,c.year;
 create table f1known as
 select c.gvkey,c.year,count(h.fpedats) as f1match,
  max(h.pubdate) as f1pubdate format=yymmdd10.,max(h.rdq_used) as f1rdq
 from cand c left join hist4 h on h.gvkey=c.gvkey and h.ticker=c.ticker
  and h.fpedats=c.end1 and not missing(h.pubdate) and h.pubdate<=c.cutoff
 group by c.gvkey,c.year;
 create table with_eps as
 select c.*,b.bookdate,b.ceq_usd,b.dltt_usd,b.at_usd,b.dvc_usd,b.fyear as fyear_book,
  b.sic_used,b.sic_source,b.ff48c,b.bookps,
  r.recentdate,ra.dvc_usd as recentdvc,ra.at_usd as recentat,
  ra.fyear as fyear_recent,ra.fyr as fyr_recent,b.fyr as fyr_book,
  h.actual as eps0_adjusted_source,
  h.actual*c.rawadj_factor*(c.cfend/c.cfstat) as eps0,h.pubdate as eps0date,
  h.fpedats as eps0fye,h.rdq_used,
  k.f1match,k.f1pubdate,k.f1rdq
 from cand c left join bookpick p on c.gvkey=p.gvkey and c.year=p.year
 left join book0 b on c.gvkey=b.gvkey and c.year=b.year
 left join recentpick r on c.gvkey=r.gvkey and c.year=r.year
 left join annual ra on ra.gvkey=c.gvkey and ra.datadate=r.recentdate
 left join latesthist x on c.gvkey=x.gvkey and c.year=x.year
 left join hist4 h on c.gvkey=h.gvkey and h.ticker=c.ticker and h.fpedats=x.eps0date
 left join f1known k on c.gvkey=k.gvkey and c.year=k.year;
 create table priced0 as
 select a.*,r.rf,r.date as rate_date,t.medpos,t.npos,t.medall,t.nall
 from with_eps a left join rates r on a.year=r.year
 left join target t on t.year=a.year and t.ff48=a.ff48c;
quit;
data priced1;
 set priced0;
 f1_announced=(f1match>0);
 bookgap_months=intck('month',bookdate,eps0fye);
 dvc_cur=.;at_cur=.;b0=.;book_aligned=0;
 if nmiss(recentdate,eps0fye)=0 and recentdate=eps0fye then do;
  dvc_cur=recentdvc;at_cur=recentat;
 end;
 else if nmiss(bookdate,eps0fye)=0 and bookdate=eps0fye then do;
  dvc_cur=dvc_usd;at_cur=at_usd;
 end;
 if nmiss(dvc_cur,shrout)=0 and shrout>0 then dps0=dvc_cur*1000/shrout;
 if eps0>0 and not missing(dps0) then payout=dps0/eps0;
 else if not missing(eps0) and eps0<=0 and nmiss(dvc_cur,at_cur)=0 and at_cur>0 then payout=dvc_cur/(.06*at_cur);
 if not missing(payout) then payout=min(1,max(0,payout));
 if nmiss(recentdate,eps0fye)=0 and recentdate=eps0fye
   and nmiss(bookdate,bookps,eps0,eps0fye,dps0)=0 and fyear_recent=fyear_book+1
   and fyr_recent=fyr_book then do;
  b0=bookps+eps0-dps0;book_aligned=1;
 end;
 else if nmiss(bookdate,eps0fye)=0 and bookdate=eps0fye and not missing(bookps) then do;
  b0=bookps;book_aligned=1;
 end;
 run;

data values;
 set priced1;
 rpoj=.;rpriv1=.;rpriv2=.;
 rpoj_try=0;rpoj_ok=0;
 rpriv1_try=0;rpriv1_bracket=0;rpriv1_ok=0;
 rpriv2_try=0;rpriv2_bracket=0;rpriv2_ok=0;
 if eps1>0 and eps2>0 and nmiss(ltg,rf,prc,payout)=0 then do;
   rpoj_try=1;
   g2=.5*((eps2/eps1)-1+ltg);
   gp=rf-.03;
   dps1=payout*eps1;
   A=.5*(gp+dps1/abs(prc));
   q=g2-gp;
   rad=A*A+(eps1/abs(prc))*q;
   if rad>=0 then do;
     rpoj0=A+sqrt(rad);
     if rpoj0>0 then do;rpoj=100*(rpoj0-rf);rpoj_ok=1;end;
   end;
 end;
 if b0>0 and eps1>0 and eps2>0 and nmiss(ltg,rf,prc,payout)=0 then do;
   eps3=eps2*(1+ltg);
   b3=b0+(1-payout)*(eps1+eps2);
   if eps3>0 and b3>0 then roe3=eps3/b3;
   else roe3=.;
   do model=1 to 2;
     if model=1 then roet=medpos;
     else if not missing(medall) then roet=min(.20,max(rf,medall));
     else roet=.;
     if not missing(roet) and not missing(roe3) then do;
       if model=1 then rpriv1_try=1;
       else rpriv2_try=1;
       lo=.0001;hi=2;
       rr=lo;b=b0;pv=b0;ri12=.;
       do yr=1 to 3;
         if yr=1 then ep=eps1;
         else if yr=2 then ep=eps2;
         else ep=eps3;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;b=b+ep*(1-payout);
       end;
       do yr=4 to 12;
         roey=roe3+(yr-3)*(roet-roe3)/9;ep=roey*b;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
         b=b+ep*(1-payout);
       end;
       pv+ri12/rr/(1+rr)**12;
       flow=pv-abs(prc);
       rr=hi;b=b0;pv=b0;ri12=.;
       do yr=1 to 3;
         if yr=1 then ep=eps1;
         else if yr=2 then ep=eps2;
         else ep=eps3;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;b=b+ep*(1-payout);
       end;
       do yr=4 to 12;
         roey=roe3+(yr-3)*(roet-roe3)/9;ep=roey*b;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
         b=b+ep*(1-payout);
       end;
       pv+ri12/rr/(1+rr)**12;
       fhi=pv-abs(prc);
       if model=1 then rpriv1_bracket=(flow>0 and fhi<0);
       else rpriv2_bracket=(flow>0 and fhi<0);
       if flow>0 and fhi<0 then do;
         do iter=1 to 80;
           rr=(lo+hi)/2;b=b0;pv=b0;ri12=.;
           do yr=1 to 12;
             if yr=1 then ep=eps1;
             else if yr=2 then ep=eps2;
             else if yr=3 then ep=eps3;
             else do;roey=roe3+(yr-3)*(roet-roe3)/9;ep=roey*b;end;
             ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
             b=b+ep*(1-payout);
           end;
           pv+ri12/rr/(1+rr)**12;
           if pv>abs(prc) then lo=rr;else hi=rr;
         end;
         rr=(lo+hi)/2;b=b0;pv=b0;ri12=.;
         do yr=1 to 12;
           if yr=1 then ep=eps1;
           else if yr=2 then ep=eps2;
           else if yr=3 then ep=eps3;
           else do;roey=roe3+(yr-3)*(roet-roe3)/9;ep=roey*b;end;
           ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
           b=b+ep*(1-payout);
         end;
         pv+ri12/rr/(1+rr)**12;
         rooterr=abs(pv-abs(prc));
         if rr>.0001 and rr<2 and rooterr<=max(.000001,abs(prc)*1e-8) then do;
           if model=1 then do;rpriv1=100*(rr-rf);rpriv1_ok=1;end;
           else do;rpriv2=100*(rr-rf);rpriv2_ok=1;end;
         end;
       end;
     end;
   end;
 end;
run;

data values_na;
 set priced1;
 rpoj_noadj=.;rpriv1_noadj=.;rpriv2_noadj=.;
 rpoj_na_ok=0;rpriv1_na_try=0;rpriv1_na_bracket=0;rpriv1_na_ok=0;
 rpriv2_na_try=0;rpriv2_na_bracket=0;rpriv2_na_ok=0;
 if eps1_raw>0 and eps2_raw>0 and nmiss(ltg,rf,prc,payout)=0 then do;
   g2_na=.5*((eps2_raw/eps1_raw)-1+ltg);
   gp=rf-.03;dps1_na=payout*eps1_raw;
   aa=.5*(gp+dps1_na/abs(prc));qq=g2_na-gp;
   radna=aa*aa+(eps1_raw/abs(prc))*qq;
   if radna>=0 then do;
     rpoj0na=aa+sqrt(radna);
     if rpoj0na>0 then do;rpoj_noadj=100*(rpoj0na-rf);rpoj_na_ok=1;end;
   end;
 end;
 if b0>0 and eps1_raw>0 and eps2_raw>0 and nmiss(ltg,rf,prc,payout)=0 then do;
   eps3na=eps2_raw*(1+ltg);
   b3na=b0+(1-payout)*(eps1_raw+eps2_raw);
   if eps3na>0 and b3na>0 then roena=eps3na/b3na;else roena=.;
   do model=1 to 2;
     if model=1 then roet=medpos;
     else if not missing(medall) then roet=min(.20,max(rf,medall));
     else roet=.;
     if not missing(roet) and not missing(roena) then do;
       if model=1 then rpriv1_na_try=1;else rpriv2_na_try=1;
       lo=.0001;hi=2;rr=lo;b=b0;pv=b0;ri12=.;
       do yr=1 to 3;
         if yr=1 then ep=eps1_raw;else if yr=2 then ep=eps2_raw;else ep=eps3na;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;b=b+ep*(1-payout);
       end;
       do yr=4 to 12;
         roey=roena+(yr-3)*(roet-roena)/9;ep=roey*b;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
         b=b+ep*(1-payout);
       end;
       pv+ri12/rr/(1+rr)**12;flow=pv-abs(prc);
       rr=hi;b=b0;pv=b0;ri12=.;
       do yr=1 to 3;
         if yr=1 then ep=eps1_raw;else if yr=2 then ep=eps2_raw;else ep=eps3na;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;b=b+ep*(1-payout);
       end;
       do yr=4 to 12;
         roey=roena+(yr-3)*(roet-roena)/9;ep=roey*b;
         ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
         b=b+ep*(1-payout);
       end;
       pv+ri12/rr/(1+rr)**12;fhi=pv-abs(prc);
       if model=1 then rpriv1_na_bracket=(flow>0 and fhi<0);
       else rpriv2_na_bracket=(flow>0 and fhi<0);
       if flow>0 and fhi<0 then do;
         do iter=1 to 80;
           rr=(lo+hi)/2;b=b0;pv=b0;ri12=.;
           do yr=1 to 12;
             if yr=1 then ep=eps1_raw;
             else if yr=2 then ep=eps2_raw;
             else if yr=3 then ep=eps3na;
             else do;roey=roena+(yr-3)*(roet-roena)/9;ep=roey*b;end;
             ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
             b=b+ep*(1-payout);
           end;
           pv+ri12/rr/(1+rr)**12;
           if pv>abs(prc) then lo=rr;else hi=rr;
         end;
         rr=(lo+hi)/2;b=b0;pv=b0;ri12=.;
         do yr=1 to 12;
           if yr=1 then ep=eps1_raw;
           else if yr=2 then ep=eps2_raw;
           else if yr=3 then ep=eps3na;
           else do;roey=roena+(yr-3)*(roet-roena)/9;ep=roey*b;end;
           ri=ep-rr*b;pv+ri/(1+rr)**yr;if yr=12 then ri12=ri;
           b=b+ep*(1-payout);
         end;
         pv+ri12/rr/(1+rr)**12;rooterrna=abs(pv-abs(prc));
         if rr>.0001 and rr<2 and rooterrna<=max(.000001,abs(prc)*1e-8) then do;
           if model=1 then do;rpriv1_noadj=100*(rr-rf);rpriv1_na_ok=1;end;
           else do;rpriv2_noadj=100*(rr-rf);rpriv2_na_ok=1;end;
         end;
       end;
     end;
   end;
 end;
 keep gvkey year rpoj_noadj rpriv1_noadj rpriv2_noadj rpoj_na_ok
  rpriv1_na_try rpriv1_na_bracket rpriv1_na_ok
  rpriv2_na_try rpriv2_na_bracket rpriv2_na_ok;
run;
proc sql;
 create table values2 as
 select a.*,b.rpoj_noadj,b.rpriv1_noadj,b.rpriv2_noadj,b.rpoj_na_ok,
  b.rpriv1_na_try,b.rpriv1_na_bracket,b.rpriv1_na_ok,
  b.rpriv2_na_try,b.rpriv2_na_bracket,b.rpriv2_na_ok
 from values a left join values_na b on a.gvkey=b.gvkey and a.year=b.year;
quit;

proc sql;
 create table prem as
 select a.*,b.beta,u.unsyst,u.unsyst_sd,u.ndaily,
  e.factor1 as earnvar,es.factor1 as earnvar_s,ena.factor1 as earnvar_noadj,
  ev.n5,ev.rdq_n,ev.mae,ev.mae_strict,ev.epsvar_abs,ev.epsvar_signed,
  ev.mean_eps,ev.mean_abs,ev.std_eps,ev.lmae,ev.lepsvar,ev.ldisp,
  b.nbeta,
  case when a.mve_m>0 and a.dltt_usd>0 then log(a.dltt_usd/a.mve_m) else . end as lndm,
  case when a.mve_m>0 and a.dltt_usd>=0 then log(1+a.dltt_usd/a.mve_m) else . end as lndm1p,
  case when a.mve_m>0 then log(a.mve_m) else . end as lnm,
  case when a.b0>0 and a.mve_m>0 then log((a.b0*a.shrout/1000)/a.mve_m) else . end as lnbm,
  a.ff48c as ff48
 from values2 a left join beta b on a.gvkey=b.gvkey and a.year=b.year
 left join unsyst0 u on a.gvkey=u.gvkey and a.year=u.year
 left join earnscore_o e on a.ticker=e.ticker and a.statpers=e.statpers
 left join earnscore_s_o es on a.ticker=es.ticker and a.statpers=es.statpers
 left join earnscore_na_o ena on a.ticker=ena.ticker and a.statpers=ena.statpers
 left join earn1 ev on a.ticker=ev.ticker and a.statpers=ev.statpers;
quit;

proc sql;
 create table indmeans as
 select year,ff48,
  count(rpoj) as n_oj,mean(rpoj) as rpind_oj,
  count(rpriv1) as n_r1,mean(rpriv1) as rpind_r1,
  count(rpriv2) as n_r2,mean(rpriv2) as rpind_r2
 from prem where not missing(ff48) group by year,ff48;
 create table final0 as
 select a.*,b.rpind_oj,b.rpind_r1,b.rpind_r2,b.n_oj,b.n_r1,b.n_r2,
  c.rpoj as prior_rpoj,c.rpriv1 as prior_r1,c.rpriv2 as prior_r2,
  case when b.n_oj>1 and not missing(c.rpoj) then (b.rpind_oj*b.n_oj-c.rpoj)/(b.n_oj-1) else . end as rpind_oj_loo,
  case when b.n_r1>1 and not missing(c.rpriv1) then (b.rpind_r1*b.n_r1-c.rpriv1)/(b.n_r1-1) else . end as rpind_r1_loo,
  case when b.n_r2>1 and not missing(c.rpriv2) then (b.rpind_r2*b.n_r2-c.rpriv2)/(b.n_r2-1) else . end as rpind_r2_loo
 from prem a left join indmeans b on b.year=a.year-1 and b.ff48=a.ff48
 left join prem c on c.gvkey=a.gvkey and c.year=a.year-1;
quit;
data out.reg;
 set final0;
 if year>=1984 and year<=1998;
 label rpoj='OJ risk premium (percentage points)'
  rpriv1='RIV1 risk premium (percentage points)'
  rpriv2='RIV2 risk premium (percentage points)'
  beta='Beta'
  unsyst='Unsystematic risk (daily residual variance; decimal returns squared)'
  unsyst_sd='Unsystematic risk (daily residual standard deviation; decimal returns)'
  earnvar='EARNVAR (pooled first factor)'
  earnvar_s='EARNVAR (positive signed CV alternative)'
  earnvar_noadj='EARNVAR (unadjusted dispersion basis)'
  lndm='ln(long-term debt / market equity)'
  lndm1p='ln(1 + long-term debt / market equity)'
  lnm='ln(market equity in USD millions)'
  ltg='Long-term growth (decimal)'
  lnbm='ln(book equity / market equity)'
  rpind_oj='Prior-year industry mean OJ premium (percentage points)'
  rpind_r1='Prior-year industry mean RIV1 premium (percentage points)'
  rpind_r2='Prior-year industry mean RIV2 premium (percentage points)';
run;
proc sql;
 create table attr as
 select year,count(*) as n_final,
  sum(scr_analyst) as n_analyst,sum(scr_eps) as n_positive_pair,
  sum(scr_ltg) as n_ltg,sum(not missing(permno)) as n_link,
  sum(not missing(prc) and prc ne 0 and shrout>0) as n_price,
  sum(mve_m>=100) as n_mve100,
  sum(not missing(rpoj)) as n_rpoj,sum(not missing(rpriv1)) as n_riv1,
  sum(not missing(rpriv2)) as n_riv2,
  sum(rpoj_try=1) as n_rpoj_attempt,sum(rpoj_na_ok=1) as n_rpoj_noadj,
  sum(rpriv1_try=1) as n_riv1_attempt,sum(rpriv1_bracket=1) as n_riv1_bracket,
  sum(rpriv1_ok=1) as n_riv1_root,sum(rpriv2_try=1) as n_riv2_attempt,
  sum(rpriv2_bracket=1) as n_riv2_bracket,sum(rpriv2_ok=1) as n_riv2_root,
  sum(not missing(rpriv1_noadj)) as n_riv1_noadj,sum(not missing(rpriv2_noadj)) as n_riv2_noadj,
  sum(not missing(beta)) as n_beta,sum(not missing(unsyst)) as n_unsyst,
  sum(not missing(earnvar)) as n_earnvar,sum(not missing(earnvar_noadj)) as n_earnvar_noadj,
  sum(pair_verified=1) as n_eps0_ratio_verified,
  sum(pair_conflict=1) as n_eps0_ratio_conflict,
  sum(f1_announced=1) as n_fy1_actual_known,
  sum(f1_announced=1 and not missing(rpriv1)) as n_fy1_known_riv1,
  sum(f1_announced=1 and not missing(rpriv2)) as n_fy1_known_riv2,
  sum(book_aligned=1) as n_book_aligned,
  sum(not missing(bookgap_months) and bookgap_months>12) as n_book_gap_over12,
  sum(fwd1=0) as n_expired_fy1,sum(gap12=1) as n_exact_12mo_gap,
  sum(adjmed_pair=1) as n_adjusted_median_pair,
  sum(not missing(n5)) as n_history5,sum(not missing(mae_strict)) as n_mae_strict,
  sum(rdq_n>0) as n_rdq_history,
  sum(dltt_usd=0) as n_zero_debt,sum(dltt_usd>0) as n_positive_debt,
  sum(not missing(rpind_oj)) as n_rpind
 from out.reg group by year;
quit;
proc print data=attr_preccm noobs; run;
proc print data=attr_screen noobs; run;
proc print data=attr_unique noobs; run;
proc print data=attr noobs; run;
proc print data=sicdiag(where=(fyear between 1972 and 1998)) noobs; run;
proc means data=out.reg n mean median min max;
 var rpoj rpriv1 rpriv2 beta unsyst unsyst_sd earnvar earnvar_s
  lndm lndm1p lnm ltg lnbm rpind_oj rpind_r1 rpind_r2;
run;
proc freq data=out.reg;
 tables year*rdq_used / missing;
run;
