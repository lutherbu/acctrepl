options nodate nonumber linesize=180 pagesize=60;
%let cdir=%sysfunc(tranwrd(%sysget(ACCTREPL_INPUT_1),funda.sas7bdat,));
%let rdir=%sysfunc(tranwrd(%sysget(ACCTREPL_INPUT_3),msf.sas7bdat,));
%let ldir=%sysfunc(tranwrd(%sysget(ACCTREPL_INPUT_6),ccmxpf_linktable.sas7bdat,));
%let idir=%sysfunc(tranwrd(%sysget(ACCTREPL_INPUT_7),statsum_epsus.sas7bdat,));
%let wdir=%sysfunc(tranwrd(%sysget(ACCTREPL_INPUT_8),ibcrsphist.sas7bdat,));
%let fdir=%sysfunc(tranwrd(%sysget(ACCTREPL_INPUT_9),rates_daily.sas7bdat,));
libname comp "&cdir" access=readonly;
libname crsp "&rdir" access=readonly;
libname ccm "&ldir" access=readonly;
libname ibes "&idir" access=readonly;
libname wrds "&wdir" access=readonly;
libname frb "&fdir" access=readonly;
options dlcreatedir;
libname out "data";
options nodlcreatedir;
filename zmap zip "%sysget(ACCTREPL_INPUT_10)" member="Siccodes48.txt";

data ffmap;
  length ln $256;
  retain indgrp;
  infile zmap lrecl=256 truncover;
  input ln $char256.;
  firsttok=scan(ln,1,' ');
  if not missing(firsttok) then do;
    if index(firsttok,'-')=0 then indgrp=input(firsttok,??8.);
    else do;
      siclo=input(scan(firsttok,1,'-'),??8.);
      sichi=input(scan(firsttok,2,'-'),??8.);
      if not missing(indgrp) and not missing(siclo) and not missing(sichi) then output;
    end;
  end;
  keep indgrp siclo sichi;
run;

data q0;
  set comp.fundq(keep=gvkey datadate fyearq fqtr fyr indfmt consol popsrc datafmt rdq
                     curcdq atq ibq ceqq seqq dlttq dvpsxq ajexq prccq cshoq);
  where datadate between '01JAN1968'd and '30JUN1995'd
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
run;

data a0;
  set comp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt fic exchg sich
                     curcd ib ni at ceq seq dltt dvc);
  where datadate between '01JAN1968'd and '30JUN1995'd
    and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
run;

data names;
  set crsp.msenames(keep=permno namedt nameendt shrcd exchcd siccd ncusip);
  if missing(nameendt) then nameendt='31DEC9999'd;
  if namedt <= '30JUN1995'd and nameendt >= '01JAN1968'd;
run;

data links;
  set ccm.ccmxpf_linktable(keep=gvkey linkprim liid linktype lpermno lpermco usedflag linkdt linkenddt);
  if missing(linkenddt) then linkenddt='31DEC9999'd;
  if linktype in ('LC','LU') and linkprim in ('P','C')
    and linkdt <= '30JUN1995'd and linkenddt >= '01JAN1968'd
    and not missing(gvkey) and not missing(lpermno);
run;

/* Date-valid Compustat SIC; a CRSP name SIC fallback is admitted only when unique. */
proc sql;
  create table sic_rows as
  select a.gvkey,a.datadate,a.sich as sic_comp,n.siccd as sic_crsp
  from a0 as a
  inner join links as l on a.gvkey=l.gvkey and a.datadate between l.linkdt and l.linkenddt
  inner join names as n on n.permno=l.lpermno and a.datadate between n.namedt and n.nameendt;
  create table sic_fallback as
  select gvkey,datadate,min(sic_crsp) as siclo,max(sic_crsp) as sichi
  from sic_rows
  where not missing(sic_crsp)
  group by gvkey,datadate;
  create table a1 as
  select a.*,q.rdq as q4rdq,
         case when a.sich>0 then a.sich
              when f.siclo=f.sichi then f.siclo else . end as sic_date
  from a0 as a
  left join q0 as q on a.gvkey=q.gvkey and a.datadate=q.datadate and q.fqtr=4
  left join sic_fallback as f on a.gvkey=f.gvkey and a.datadate=f.datadate;
quit;

proc sort data=a1 out=asort;
  by gvkey datadate;
run;

data aroes;
  set asort;
  by gvkey;
  length pcur $3;
  retain pceq pyear pcur;
  if first.gvkey then do; pceq=.; pyear=.; pcur=''; end;
  roe=.;
  if not missing(ib) and not missing(pceq) and pceq>0
     and not missing(curcd) and not missing(pcur) and curcd=pcur
     and fyear=pyear+1 then roe=ib/pceq;
  if not missing(curcd) and not missing(pcur) and curcd ne pcur then cur_switch=1;
  else cur_switch=0;
  ff48=.;
  if not missing(sic_date) then do;
    do _i=1 to 1;
    end;
  end;
  pceq=ceq; pyear=fyear; pcur=curcd;
  drop _i;
run;

proc sql;
  create table roe_map as
  select r.gvkey,r.datadate,r.fyear,r.fyr,r.curcd,r.ib,r.ceq,r.q4rdq,r.roe,r.cur_switch,
         m.indgrp as ff48
  from aroes as r
  left join ffmap as m on r.sic_date between m.siclo and m.sichi;
quit;

/* Monthly stock history: dated common-share/exchange screen and NYSE/AMEX VW return. */
data msf0;
  set crsp.msf(keep=permno permco date prc ret retx shrout cfacpr cfacshr hexcd hsiccd);
  where date between '01JAN1973'd and '30JUN1995'd;
  if missing(permco) then permco=permno;
  mcap=abs(prc)*shrout/1000;
run;

proc sql;
  create table msfn0 as
  select m.*,n.shrcd,n.exchcd,n.siccd,n.ncusip
  from msf0 as m inner join names as n
    on m.permno=n.permno and m.date between n.namedt and n.nameendt;
quit;
proc sort data=msfn0 out=msfn nodupkey;
  by permno date;
run;

proc sort data=msfn out=msfsort;
  by permno date;
run;
data mktstocks;
  set msfsort;
  by permno;
  retain lagcap;
  if first.permno then lagcap=.;
  prevcap=lagcap;
  lagcap=mcap;
  if shrcd in (10,11) and exchcd in (1,2) and ret ne . and prevcap>0;
  keep permno permco date ret retx prc shrout cfacshr hsiccd siccd shrcd exchcd mcap prevcap;
run;

proc sql;
  create table vwret as
  select date,sum(ret*prevcap)/sum(prevcap) as vwret
  from mktstocks
  group by date
  having sum(prevcap)>0;
quit;

/* I/B/E/S adjusted primary consensus and unadjusted EPS on matched period keys. */
data ibadj;
  set ibes.statsum_epsus(keep=ticker statpers measure fiscalp fpi numest meanest stdev fpedats curcode usfirm estflag);
  where measure='EPS' and usfirm=1 and curcode='USD'
    and statpers between '01JAN1978'd and '30JUN1995'd
    and ((fpi in ('1','2') and fiscalp='ANN') or (fpi='0' and fiscalp='LTG'));
run;

data ibun;
  set ibes.statsumu_epsus(keep=ticker statpers measure fiscalp fpi numest meanest fpedats curcode usfirm estflag);
  where measure='EPS' and usfirm=1 and curcode='USD'
    and statpers between '01JAN1978'd and '30JUN1995'd
    and fpi in ('1','2') and fiscalp='ANN';
run;

proc sql;
  create table a1f as
  select ticker,statpers,fpedats as fpe1,meanest as adj1,stdev as sd1,numest as n1,estflag as flag1
  from ibadj where fpi='1';
  create table a2f as
  select ticker,statpers,fpedats as fpe2,meanest as adj2,numest as n2
  from ibadj where fpi='2';
  create table u1f as
  select ticker,statpers,fpedats as fpe1,meanest as eps1,numest as un1
  from ibun where fpi='1';
  create table u2f as
  select ticker,statpers,fpedats as fpe2,meanest as eps2,numest as un2
  from ibun where fpi='2';
  create table ltgf as
  select ticker,statpers,meanest as ltg_pct
  from ibadj where fpi='0' and fiscalp='LTG';
  create table fpair0 as
  select u1.ticker,u1.statpers,u1.fpe1,u2.fpe2,u1.eps1,u2.eps2,
         a1.sd1,a1.adj1,a1.n1,a2.n2,l.ltg_pct
  from u1f as u1
  inner join u2f as u2 on u1.ticker=u2.ticker and u1.statpers=u2.statpers
  inner join a1f as a1 on u1.ticker=a1.ticker and u1.statpers=a1.statpers
                       and u1.fpe1=a1.fpe1 and u1.un1=a1.n1
  inner join a2f as a2 on u2.ticker=a2.ticker and u2.statpers=a2.statpers
                       and u2.fpe2=a2.fpe2 and u2.un2=a2.n2
  left join ltgf as l on u1.ticker=l.ticker and u1.statpers=l.statpers
  where u2.fpe2=intnx('month',u1.fpe1,12,'end');
quit;

data fpair1;
  set fpair0;
  year=year(statpers);
  if month(statpers)=6 and fpe2>fpe1 and not missing(eps1) and not missing(eps2);
  if missing(ltg_pct) and eps1>0 and eps2>0 then growth=eps2/eps1-1;
  else if not missing(ltg_pct) then growth=ltg_pct/100;
  disp=.;
  if not missing(sd1) and not missing(adj1) and adj1>0 then disp=sd1/adj1;
  if disp<=0 then disp=.;
run;

proc sort data=fpair1;
  by ticker year descending statpers;
run;
data fpair;
  set fpair1;
  by ticker year descending statpers;
  if first.year;
run;

/* Dated I/B/E/S to CRSP and CCM bridge; require a unique firm/security at formation. */
proc sql;
  create table imap0 as
  select f.*,i.permno,i.score
  from fpair as f inner join wrds.ibcrsphist as i
    on f.ticker=i.ticker and f.statpers between i.sdate and i.edate
  where i.score in (0,1);
  create table cmap0 as
  select i.*,l.gvkey,l.lpermco,l.linkprim,l.linktype
  from imap0 as i inner join links as l
    on i.permno=l.lpermno and i.statpers between l.linkdt and l.linkenddt;
  create table cmapn as
  select ticker,year,count(distinct permno) as np,count(distinct gvkey) as ng
  from cmap0 group by ticker,year;
  create table cgvn as
  select gvkey,year,count(distinct ticker) as nticker
  from cmap0 group by gvkey,year;
  create table cand0 as
  select c.*
  from cmap0 as c inner join cmapn as n
    on c.ticker=n.ticker and c.year=n.year
  inner join cgvn as g on c.gvkey=g.gvkey and c.year=g.year
  where n.np=1 and n.ng=1 and g.nticker=1;
quit;

proc sort data=cand0 out=cand1 nodupkey;
  by ticker year;
run;
proc sql noprint;
  select count(*) into :npair trimmed from fpair;
  select count(*) into :nlink trimmed from cand1;
quit;
%put NOTE: June forecast pairs=&npair unique dated links=&nlink;

/* Date-valid June CRSP session and company market equity. */
proc sql;
  create table junstock0 as
  select c.ticker,c.year,c.gvkey,c.permno,c.lpermco as permco,c.statpers,c.fpe1,c.fpe2,
         c.eps1,c.eps2,c.growth,c.disp,c.sd1,c.adj1,
         m.date,m.prc,m.shrout,m.cfacshr,m.hsiccd,m.siccd,m.mcap,
         pm.cfacshr as prior_month_cfacshr,
         n.shrcd,n.exchcd
  from cand1 as c inner join msfn as m
    on c.permno=m.permno and year(m.date)=c.year and month(m.date)=6
  inner join names as n on m.permno=n.permno and m.date between n.namedt and n.nameendt
  left join msf0 as pm on m.permno=pm.permno
       and intnx('month',pm.date,0,'end')=intnx('month',m.date,-1,'end')
  where n.shrcd in (10,11) and n.exchcd in (1,2);
  create table companyme as
  select year(m.date) as year,m.permco,sum(m.mcap) as me
  from msfn as m
  where month(m.date)=6 and m.shrcd in (10,11) and m.exchcd in (1,2) and m.mcap>0
  group by calculated year,m.permco;
  create table jun0 as
  select j.*,cm.me
  from junstock0 as j left join companyme as cm
    on j.year=cm.year and j.permco=cm.permco;
quit;
proc sort data=jun0 out=jun nodupkey;
  by ticker year;
run;

/* Latest public quarterly balance sheet by the exact June STATPERS cutoff. */
proc sql;
  create table qpub0 as
  select c.ticker,c.year,c.gvkey,q.datadate,q.rdq,q.curcdq,q.atq,q.ibq,q.ceqq,q.seqq,
         q.dlttq,q.dvpsxq,q.fyearq,q.fqtr
  from jun as c inner join q0 as q
    on c.gvkey=q.gvkey and q.datadate<=c.statpers and q.rdq<c.statpers;
quit;
proc sort data=qpub0 out=qpubs;
  by ticker year descending datadate;
run;
data qlatest;
  set qpubs;
  by ticker year descending datadate;
  if first.year;
run;

/* Latest annual statement with a public Q4 reporting date, and past annual ROE. */
proc sql;
  create table apub0 as
  select c.ticker,c.year,c.gvkey,a.datadate,a.q4rdq,a.curcd,a.ib,a.at,a.dvc,a.ceq,a.seq,a.sic_date,a.fyear
  from jun as c inner join a1 as a
    on c.gvkey=a.gvkey and a.datadate<=c.statpers and a.q4rdq<c.statpers;
quit;
proc sort data=apub0 out=apubs;
  by ticker year descending datadate;
run;
data alatest;
  set apubs;
  by ticker year descending datadate;
  if first.year;
run;

proc sql;
  create table cur0 as
  select j.*,q.datadate as bookdate,q.curcdq,q.atq,q.ibq,q.ceqq,q.seqq,q.dlttq,q.fyearq,
         a.datadate as anndate,a.curcd,a.ib,a.at,a.dvc,a.ceq,a.fyear,a.sic_date
  from jun as j
  left join qlatest as q on j.ticker=q.ticker and j.year=q.year
  left join alatest as a on j.ticker=a.ticker and j.year=a.year;
quit;

/* Match unadjusted realized EPS for the just completed FPI-1 fiscal year. */
data actu0;
  set ibes.actu_epsus(keep=ticker measure pdicity pends anndats actdats value curr_act usfirm);
  where usfirm=1 and measure='EPS' and pdicity='ANN' and curr_act='USD';
run;
proc sql;
  create table actmatch0 as
  select c.ticker,c.year,c.statpers,c.fpe1,
         a.pends,a.anndats,a.actdats,a.value as actual_eps,a.curr_act
  from cur0 as c left join actu0 as a
    on c.ticker=a.ticker and a.pends=intnx('month',c.fpe1,-12,'end');
quit;
data actann0;
  set actmatch0;
  if not missing(anndats) and anndats<statpers;
run;
proc sort data=actann0 out=actanns;
  by ticker year descending anndats;
run;
data actann;
  set actanns;
  by ticker year descending anndats;
  if first.year;
  keep ticker year pends anndats;
run;
data actval0;
  set actmatch0;
  if not missing(anndats) and anndats<statpers
     and not missing(actdats) and actdats<statpers;
run;
proc sort data=actval0 out=actvals;
  by ticker year descending actdats descending anndats;
run;
data actval;
  set actvals;
  by ticker year descending actdats descending anndats;
  if first.year;
  keep ticker year pends anndats actdats actual_eps;
run;

/* A synthetic book is attempted only inside the stated announcement-to-four-month window. */
proc sql;
  create table synreq as
  select c.*,a.pends,a.anndats as window_anndats,
         v.pends as actual_pends,v.anndats as actual_anndats,v.actdats,v.actual_eps,
         case when not missing(a.pends) and not missing(a.anndats)
                   and c.statpers>=a.anndats and c.statpers<=intnx('month',a.pends,4,'end')
              then 1 else 0 end as syn_window
  from cur0 as c left join actann as a
    on c.ticker=a.ticker and c.year=a.year
  left join actval as v on c.ticker=v.ticker and c.year=v.year;
  create table synbook0 as
  select s.ticker,s.year,s.gvkey,s.statpers,s.pends,s.actual_eps,
         q.datadate as prevdate,q.rdq as prevrdq,q.curcdq as prevcur,q.ceqq as prevceq,
         q.dvpsxq,q.fqtr,q.fyearq
  from synreq as s left join q0 as q
    on s.gvkey=q.gvkey and q.datadate=intnx('month',s.pends,-12,'same')
       and q.fqtr=4 and q.rdq<s.statpers;
quit;
proc sort data=synbook0 out=synbooks;
  by ticker year descending prevdate;
run;
data synprev;
  set synbooks;
  by ticker year descending prevdate;
  if first.year;
run;

/* Convert quarterly ex-date dividends to the fiscal-year-end share basis. */
proc sql;
  create table synfye as
  select s.ticker,s.year,count(q.gvkey) as nfye,
         min(q.ajexq) as min_fye_ajex,max(q.ajexq) as max_fye_ajex
  from synreq as s left join q0 as q
    on s.gvkey=q.gvkey and q.datadate=s.pends and q.fqtr=4
  where s.syn_window=1
  group by s.ticker,s.year;
  create table synq0 as
  select s.ticker,s.year,s.gvkey,s.pends,s.statpers,q.datadate,q.rdq,q.curcdq,
         q.dvpsxq,q.ajexq,q.fqtr
  from synreq as s inner join q0 as q
    on s.gvkey=q.gvkey and q.datadate>intnx('month',s.pends,-12,'same') and q.datadate<=s.pends
       and q.rdq<s.statpers
  where s.syn_window=1;
  create table syndiv as
  select q.ticker,q.year,count(*) as nrows,count(distinct q.datadate) as nq,
         sum(q.dvpsxq*y.min_fye_ajex/q.ajexq) as dps,
         sum(q.dvpsxq) as dps_raw,
         sum(q.ajexq ne y.min_fye_ajex) as n_adjquarter,
         min(q.curcdq) as cmin,max(q.curcdq) as cmax,
         sum(missing(q.dvpsxq)) as nmiss,
         sum(missing(q.ajexq) or q.ajexq<=0) as nbad_ajex
  from synq0 as q left join synfye as y
    on q.ticker=y.ticker and q.year=y.year
  group by q.ticker,q.year;
quit;

/* Historical split-factor continuity over the synthetic actual/dividend periods. */
proc sql;
  create table synfac0 as
  select s.ticker,s.year,s.gvkey,s.pends,j.cfacshr as june_fac,
         m.cfacshr as fye_fac
  from synreq as s inner join jun as j on s.ticker=j.ticker and s.year=j.year
  left join msf0 as m on j.permno=m.permno
       and year(m.date)=year(s.pends) and month(m.date)=month(s.pends)
  where s.syn_window=1;
quit;
proc sort data=synfac0 out=synfac;
  by ticker year;
run;
data synfac1;
  set synfac;
  by ticker year;
  if first.year;
run;

/* Use the quarterly reported book except where the paper requires a synthetic value. */
proc sql;
  create table preval as
  select s.*,p.prevdate,p.prevcur,p.prevceq,d.nrows,d.nq,d.dps,d.dps_raw,
         d.n_adjquarter,d.cmin,d.cmax,
         d.nmiss,d.nbad_ajex,y.nfye,y.min_fye_ajex,y.max_fye_ajex,
         f.june_fac,f.fye_fac,
         case when s.syn_window=1 and not missing(s.actual_eps)
                    and s.actual_pends=s.pends
                    and s.actual_anndats<s.statpers and s.actdats<s.statpers
                    and not missing(p.prevceq)
                    and p.prevceq>0 and p.prevcur='USD'
                    and d.nrows=4 and d.nq=4 and d.nmiss=0 and d.nbad_ajex=0
                    and d.cmin='USD' and d.cmax='USD'
                    and y.nfye=1 and y.min_fye_ajex>0
                    and y.min_fye_ajex=y.max_fye_ajex
                    and not missing(f.june_fac) and not missing(f.fye_fac)
                    and f.june_fac=f.fye_fac
                    and not missing(s.cfacshr) and not missing(s.prior_month_cfacshr)
                    and s.cfacshr=s.prior_month_cfacshr
              then 1 else 0 end as syn_ok
  from synreq as s
  left join synprev as p on s.ticker=p.ticker and s.year=p.year
  left join syndiv as d on s.ticker=d.ticker and s.year=d.year
  left join synfye as y on s.ticker=y.ticker and s.year=y.year
  left join synfac1 as f on s.ticker=f.ticker and s.year=f.year;
quit;

data bookval;
  set preval;
  if not missing(cfacshr) and not missing(prior_month_cfacshr)
     and cfacshr=prior_month_cfacshr then month_basis_ok=1;
  else month_basis_ok=0;
  book_total=ceqq;
  book_source=1;
  if syn_window=1 then do;
    book_source=2;
    if syn_ok=1 then book_total=prevceq+(actual_eps-dps)*shrout/1000;
    else book_total=.;
  end;
  if curcdq ne 'USD' then book_total=.;
  if not missing(book_total) and shrout>0 then bookps=book_total*1000/shrout;
  else bookps=.;
  if not missing(seqq) and seqq>0 and me>0 then lbm_seq=log(seqq/me);
  else lbm_seq=.;
  if not missing(book_total) and book_total>0 and me>0 then lbm=log(book_total/me);
  else lbm=.;
  if not missing(dlttq) and dlttq>0 and me>0 then ldm=log(dlttq/me);
  else ldm=.;
  if me>0 then lsize=log(me); else lsize=.;
  if not missing(curcdq) and curcdq ne 'USD' then cur_nonusd=1;
  else cur_nonusd=0;
run;

/* Most recent public payout inputs and current FF48 classification. */
proc sql;
  create table curind0 as
  select b.*,a.sic_date as sic_ann,n.siccd as sic_june,m.hsiccd as sic_header
  from bookval as b
  left join alatest as a on b.ticker=a.ticker and b.year=a.year
  left join names as n on b.permno=n.permno and b.date between n.namedt and n.nameendt
  left join msf0 as m on b.permno=m.permno and b.date=m.date;
  create table curind1 as
  select c.*,case when c.sic_ann>0 then c.sic_ann else c.sic_june end as sic_primary
  from curind0 as c;
  create table curind2 as
  select c.*,m.indgrp as ff48
  from curind1 as c left join ffmap as m on c.sic_primary between m.siclo and m.sichi;
  create table curind3 as
  select c.*,m.indgrp as ff48_hdr
  from curind2 as c left join ffmap as m on c.sic_header between m.siclo and m.sichi;
quit;

/* Annual target ROE uses only public historical reports and same-currency adjacent statements. */
proc sql;
  create table target0 as
  select c.ticker,c.year,c.ff48,
         median(r.roe) as target_roe,count(distinct r.fyear) as ny_hist,
         count(r.roe) as n_roe
  from curind3 as c left join roe_map as r
    on c.ff48=r.ff48 and r.fyear between c.year-10 and c.year-1
       and r.q4rdq<c.statpers and r.roe>0
  group by c.ticker,c.year,c.ff48
  having calculated ny_hist>=5;
  create table payout0 as
  select c.ticker,c.year,a.dvc,a.ib,a.at,a.curcd
  from curind3 as c left join alatest as a on c.ticker=a.ticker and c.year=a.year;
quit;

proc sql;
  create table base0 as
  select c.*,t.target_roe,t.ny_hist,t.n_roe,p.ib as last_ib,p.at as last_at
  from curind3 as c left join target0 as t on c.ticker=t.ticker and c.year=t.year
  left join payout0 as p on c.ticker=p.ticker and c.year=p.year;
quit;

/* Last nonmissing June DGS10 on the selected date; no max(yield) or July value. */
data rate0;
  set frb.rates_daily(keep=date dgs10);
  where year(date) between 1978 and 1995 and month(date)=6 and not missing(dgs10);
  year=year(date);
run;
proc sort data=rate0;
  by year descending date;
run;
data rates;
  set rate0;
  by year descending date;
  if first.year;
  rf=dgs10/100;
  keep year date dgs10 rf;
run;
proc sql;
  create table base1 as
  select b.*,r.date as rate_date,r.dgs10,r.rf
  from base0 as b left join rates as r on b.year=r.year;
quit;

data base2_all;
  set base1;
  /* Preserve the predecessor formula only as an aggregate impact comparator. */
  legacy_raw=.;
  if last_ib>0 then legacy_raw=dvc/last_ib;
  else if last_at>0 then legacy_raw=dvc/(0.06*last_at);
  legacy_missing=missing(legacy_raw);
  legacy_payout=legacy_raw;
  if legacy_payout<0 then legacy_payout=0;
  if legacy_payout>1 then legacy_payout=1;

  /* Follow the paper: positive earnings use earnings; negative earnings use 6% of assets.
     Zero or missing earnings, missing dividends, and invalid asset denominators stay missing. */
  payout=.; payden=.; paystate=0;
  if missing(dvc) then paystate=3;
  else if missing(last_ib) then paystate=4;
  else if last_ib=0 then paystate=5;
  else if last_ib>0 then do;
    payden=last_ib; payout=dvc/payden; paystate=1;
  end;
  else if last_ib<0 then do;
    if not missing(last_at) and last_at>0 then do;
      payden=0.06*last_at; payout=dvc/payden; paystate=2;
    end;
    else paystate=6;
  end;
  if not missing(payout) then do;
    if payout<0 then payout=0;
    if payout>1 then payout=1;
  end;
  payotherok=(not missing(bookps) and bookps>0 and
              not missing(target_roe) and not missing(growth) and not missing(rf) and
              not missing(eps1) and not missing(eps2) and not missing(me) and me>0 and
              month_basis_ok=1);
  payok=(payotherok=1 and not missing(payout));
  legacyok=(payotherok=1 and not missing(legacy_payout));
run;

proc sql;
  create table work.diag_payout as
  select year,count(*) as n_matched,
         sum(missing(dvc)) as n_missing_dividend_numerator,
         sum(missing(last_ib)) as n_missing_earnings,
         sum(not missing(last_ib) and last_ib=0) as n_zero_earnings,
         sum(not missing(last_ib) and last_ib>0) as n_positive_earnings,
         sum(not missing(last_ib) and last_ib<0) as n_negative_earnings,
         sum(not missing(last_ib) and last_ib<0 and
             (missing(last_at) or last_at<=0)) as n_earnneg_no_asset,
         sum(missing(last_ib) and not missing(last_at) and last_at>0)
             as n_ib_miss_at_pos,
         sum(not missing(last_ib) and last_ib<0 and
             not missing(last_at) and last_at>0) as n_earnneg_asset,
         sum(not missing(payout)) as n_rule_supported_payout,
         sum(not missing(payout) and payout=0) as n_supported_zero_payout,
         sum(not missing(payout) and not missing(dvc) and dvc=0)
             as n_supported_zero_dividend,
         sum(payotherok=1) as n_other_inputs_ready,
         sum(payotherok=1 and missing(dvc)) as n_ready_miss_dvc,
         sum(payotherok=1 and missing(last_ib)) as n_ready_miss_ib,
         sum(payotherok=1 and not missing(last_ib) and last_ib=0)
             as n_ready_zero_ib,
         sum(payotherok=1 and not missing(last_ib) and last_ib>0)
             as n_ready_pos_ib,
         sum(payotherok=1 and not missing(last_ib) and last_ib<0)
             as n_ready_neg_ib,
         sum(payotherok=1 and not missing(last_ib) and last_ib<0 and
             (missing(last_at) or last_at<=0)) as n_ready_neg_noat,
         sum(payotherok=1 and not missing(payout) and not missing(dvc) and dvc=0)
             as n_ready_zero_div,
         sum(payotherok=1 and missing(dvc) and missing(last_ib))
             as n_ready_both_miss,
         sum(payotherok=1 and not missing(dvc) and missing(last_ib))
             as n_ready_miss_ib_div_observed,
         sum(payotherok=1 and missing(dvc) and not missing(last_ib) and last_ib>0)
             as n_ready_miss_dvc_pos_ib,
         sum(payotherok=1 and missing(dvc) and not missing(last_ib) and last_ib<0)
             as n_ready_miss_dvc_neg_ib,
         sum(payok=1) as n_corrected_eligible,
         sum(legacyok=1) as n_predecessor_eligible,
         sum(payotherok=1 and missing(payout) and not missing(legacy_raw))
             as n_old_fallback_value_rejected,
         sum(payotherok=1 and missing(payout) and missing(legacy_raw)
             and legacy_payout=0) as n_missing_ratio_clipped_to_zero,
         sum(payotherok=1 and missing(payout) and not missing(legacy_payout))
             as n_predecessor_only_eligible
  from base2_all group by year;
quit;
proc export data=work.diag_payout outfile="data/diag_payout.csv" dbms=csv replace; run;

data base2;
  set base2_all;
  if payok=1;
run;

/* Solve P=B0+PV(RI1..RI11)+PV(perpetual RI12); count sign changes before bisection. */
data risk0;
  set base2;
  array bb[13] b0-b12;
  array ep[12] ep1-ep12;
  array ro[12] ro1-ro12;
  array fv[201] _temporary_;
  array rv[201] _temporary_;
  b0=bookps;
  ep1=eps1; ep2=eps2; ep3=eps2*(1+growth);
  ro1=ep1/b0; b1=b0+ep1*(1-payout);
  if b1>0 then ro2=ep2/b1; else ro2=.;
  b2=b1+ep2*(1-payout);
  if b2>0 then ro3=ep3/b2; else ro3=.;
  b3=b2+ep3*(1-payout);
  badbook=0;
  if b3<=0 or missing(ro3) then badbook=1;
  if badbook=0 then do j=4 to 12;
    ro[j]=ro3+(target_roe-ro3)*(j-3)/9;
    ep[j]=ro[j]*bb[j];
    bb[j+1]=bb[j]+ep[j]*(1-payout);
  end;
  do j=1 to 13;
    if missing(bb[j]) or bb[j]<=0 then badbook=1;
  end;
  if badbook then do;
    nroot=.; converged=0; irr=.; price_err=.; output;
  end;
  else do;
  nroot=0; ilo=.; ihi=.; flo=.; fhi=.;
  do g=1 to 201;
    rv[g]=0.001+(g-1)*0.009995;
    rr=rv[g]; pv=b0;
    do j=1 to 11;
      pv=pv+(ro[j]-rr)*bb[j]/((1+rr)**j);
    end;
    pv=pv+(ro[12]-rr)*bb[12]/(rr*((1+rr)**11));
    fv[g]=pv-abs(prc);
  end;
  do g=1 to 200;
    if fv[g]=0 or fv[g]*fv[g+1]<0 then do;
      nroot=nroot+1;
      if nroot=1 then do; ilo=rv[g]; ihi=rv[g+1]; flo=fv[g]; fhi=fv[g+1]; end;
    end;
  end;
  irr=.; converged=0; price_err=.;
  if nroot=1 then do;
    lo=ilo; hi=ihi; fleft=flo;
    do it=1 to 100;
      mid=(lo+hi)/2; pv=b0;
      do j=1 to 11;
        pv=pv+(ro[j]-mid)*bb[j]/((1+mid)**j);
      end;
      pv=pv+(ro[12]-mid)*bb[12]/(mid*((1+mid)**11));
      fmid=pv-abs(prc);
      if abs(fmid)<1e-8 then do; converged=1; leave; end;
      if fleft*fmid>0 then do; lo=mid; fleft=fmid; end;
      else hi=mid;
      if hi-lo<1e-10 then do; converged=1; mid=(lo+hi)/2; leave; end;
    end;
    irr=mid; price_err=fmid; rp=irr-rf;
  end;
  output;
  end;
  keep ticker year gvkey permno permco statpers date prc shrout me book_total bookps book_source
       curcdq cur_nonusd month_basis_ok syn_window syn_ok pends actual_eps dps
       nrows nq nmiss nbad_ajex nfye min_fye_ajex max_fye_ajex
       eps1 eps2 growth disp sd1 adj1
       fpe1 fpe2 target_roe ny_hist n_roe payout rf rate_date dgs10 ldm lsize lbm lbm_seq
       ff48 ff48_hdr sic_primary sic_header nroot converged irr rp price_err;
run;

/* Counterfactual predecessor payout formulation, retained only for impact diagnostics. */
data risk_legacy;
  set base2_all;
  if legacyok ne 1 then delete;
  payout=legacy_payout;
  array bb[13] b0-b12;
  array ep[12] ep1-ep12;
  array ro[12] ro1-ro12;
  array fv[201] _temporary_;
  array rv[201] _temporary_;
  b0=bookps;
  ep1=eps1; ep2=eps2; ep3=eps2*(1+growth);
  ro1=ep1/b0; b1=b0+ep1*(1-payout);
  if b1>0 then ro2=ep2/b1; else ro2=.;
  b2=b1+ep2*(1-payout);
  if b2>0 then ro3=ep3/b2; else ro3=.;
  b3=b2+ep3*(1-payout);
  badbook=0;
  if b3<=0 or missing(ro3) then badbook=1;
  if badbook=0 then do j=4 to 12;
    ro[j]=ro3+(target_roe-ro3)*(j-3)/9;
    ep[j]=ro[j]*bb[j];
    bb[j+1]=bb[j]+ep[j]*(1-payout);
  end;
  do j=1 to 13;
    if missing(bb[j]) or bb[j]<=0 then badbook=1;
  end;
  if badbook then do;
    nroot=.; converged=0; irr=.; price_err=.; output;
  end;
  else do;
    nroot=0; ilo=.; ihi=.; flo=.; fhi=.;
    do g=1 to 201;
      rv[g]=0.001+(g-1)*0.009995;
      rr=rv[g]; pv=b0;
      do j=1 to 11;
        pv=pv+(ro[j]-rr)*bb[j]/((1+rr)**j);
      end;
      pv=pv+(ro[12]-rr)*bb[12]/(rr*((1+rr)**11));
      fv[g]=pv-abs(prc);
    end;
    do g=1 to 200;
      if fv[g]=0 or fv[g]*fv[g+1]<0 then do;
        nroot=nroot+1;
        if nroot=1 then do; ilo=rv[g]; ihi=rv[g+1]; flo=fv[g]; fhi=fv[g+1]; end;
      end;
    end;
    converged=0; irr=.; price_err=.;
    if nroot=1 then do;
      lo=ilo; hi=ihi; fleft=flo;
      do it=1 to 100;
        mid=(lo+hi)/2; pv=b0;
        do j=1 to 11;
          pv=pv+(ro[j]-mid)*bb[j]/((1+mid)**j);
        end;
        pv=pv+(ro[12]-mid)*bb[12]/(mid*((1+mid)**11));
        fmid=pv-abs(prc);
        if abs(fmid)<1e-8 then do; converged=1; leave; end;
        if fleft*fmid>0 then do; lo=mid; fleft=fmid; end;
        else hi=mid;
        if hi-lo<1e-10 then do; converged=1; mid=(lo+hi)/2; leave; end;
      end;
      irr=mid; price_err=fmid; rp=irr-rf;
    end;
    output;
  end;
  keep ticker year gvkey permno permco statpers date prc shrout me book_total bookps book_source
       curcdq cur_nonusd month_basis_ok syn_window syn_ok pends actual_eps dps
       nrows nq nmiss nbad_ajex nfye min_fye_ajex max_fye_ajex
       eps1 eps2 growth disp sd1 adj1
       fpe1 fpe2 target_roe ny_hist n_roe payout legacy_payout rf rate_date dgs10 ldm lsize lbm lbm_seq
       ff48 ff48_hdr sic_primary sic_header nroot converged irr rp price_err;
run;

/* The lagged-industry peer set is the full valid EBO population, not the final fit sample. */
proc sql;
  create table work.peer_primary as
  select year+1 as year,count(*) as root_observations,
         sum(not missing(ff48)) as peer_observations,
         count(distinct ff48) as peer_industries
  from risk0
  where nroot=1 and converged=1 and not missing(rp)
    and year between 1978 and 1994
  group by year;
  create table work.peer_legacy as
  select year+1 as year,count(*) as root_observations,
         sum(not missing(ff48)) as peer_observations,
         count(distinct ff48) as peer_industries
  from risk_legacy
  where nroot=1 and converged=1 and not missing(rp)
    and year between 1978 and 1994
  group by year;
  create table work.diag_peers as
  select a.year,a.root_observations as corrected_root_observations,
         b.root_observations as predecessor_root_observations,
         a.root_observations-b.root_observations as delta_root_observations,
         a.peer_observations as corrected_peer_observations,
         b.peer_observations as predecessor_peer_observations,
         a.peer_observations-b.peer_observations as delta_peer_observations,
         a.peer_industries as corrected_peer_industries,
         b.peer_industries as predecessor_peer_industries,
         a.peer_industries-b.peer_industries as delta_peer_industries
  from work.peer_primary as a inner join work.peer_legacy as b on a.year=b.year;
quit;
proc export data=work.diag_peers outfile="data/diag_peers.csv" dbms=csv replace; run;

/* Lagged industry premium comes from the preceding June's full EBO-usable population. */
proc sql;
  create table indlag as
  select year+1 as year,ff48,mean(rp) as indus,count(*) as n_ind
  from risk0 where nroot=1 and converged=1 and not missing(rp) and not missing(ff48)
  group by year,ff48;
  create table indhdr as
  select year+1 as year,ff48_hdr,mean(rp) as indus_hdr,count(*) as nhdr
  from risk0 where nroot=1 and converged=1 and not missing(rp) and not missing(ff48_hdr)
  group by year,ff48_hdr;
  create table betapair as
  select r.gvkey,r.year,m.date,m.ret,v.vwret
  from risk0 as r inner join mktstocks as m on r.permno=m.permno
      and intck('month',m.date,r.date) between 0 and 59
  inner join vwret as v on m.date=v.date
  where r.year between 1979 and 1995;
quit;
proc sort data=betapair;
  by gvkey year date;
run;
proc sql;
  create table betan as
  select gvkey,year,count(*) as nbeta
  from betapair group by gvkey,year;
quit;
proc reg data=betapair outest=betar noprint;
  by gvkey year;
  model ret=vwret;
quit;
data betacoef;
  set betar;
  beta=vwret;
  keep gvkey year beta;
run;
proc sort data=betacoef; by gvkey year; run;
proc sort data=betan; by gvkey year; run;
data betaout;
  merge betacoef(in=a) betan;
  by gvkey year;
  if a and nbeta>=48;
run;

proc sql;
  create table main0 as
  select r.*,i.indus,h.indus_hdr,b.beta,b.nbeta
  from risk0 as r
  left join indlag as i on r.year=i.year and r.ff48=i.ff48
  left join indhdr as h on r.year=h.year and r.ff48_hdr=h.ff48_hdr
  left join betaout as b on r.gvkey=b.gvkey and r.year=b.year
  where r.year between 1979 and 1995 and r.nroot=1 and r.converged=1;
quit;

data main1;
  set main0;
  if disp>0 then ldisp=log(disp); else ldisp=.;
  if not missing(beta) and not missing(ldm) and not missing(lsize) and not missing(ldisp)
     and not missing(growth) and not missing(lbm) and not missing(indus) and not missing(rp)
     and not missing(gvkey) and not missing(year);
run;
proc sql;
  create table maincnt as
  select gvkey,year,count(*) as nrows from main1 group by gvkey,year;
  create table mainunique as
  select m.* from main1 as m inner join maincnt as n
    on m.gvkey=n.gvkey and m.year=n.year where n.nrows=1;
quit;
proc sort data=mainunique out=firmids(keep=gvkey) nodupkey;
  by gvkey;
run;
data firmids;
  set firmids;
  firmid=_n_;
run;
proc sort data=firmids; by gvkey; run;
proc sort data=mainunique; by gvkey; run;
data out.reg;
  merge mainunique(in=a) firmids;
  by gvkey;
  if a;
  label rp='Implied risk premium' beta='Market beta' ldm='Log debt to market equity'
        lsize='Log market equity' ldisp='Log forecast dispersion'
        growth='Long-term growth' lbm='Log book to market'
        indus='Lagged industry premium';
run;

/* Aggregate-only diagnostics, including currency and synthetic-window attrition. */
proc sql;
  create table out.diag_year0 as
  select year,count(*) as n_linked,
         sum(syn_window=1) as n_synth_window,
         sum(syn_window=1 and syn_ok=1) as n_synth_supported,
         sum(cur_nonusd=1) as n_nonusd_q
  from curind3 group by year;
  create table out.diag_ready as
  select year,count(*) as n_linked,
         sum(not missing(bookps) and bookps>0) as n_pos_book,
         sum(not missing(target_roe)) as n_target,
         sum(not missing(dvc)) as n_div,
         sum(not missing(last_ib)) as n_earn,
         sum(not missing(rf)) as n_rate,
         sum(not missing(growth)) as n_growth,
         sum(month_basis_ok=1) as n_month_basis,
         sum(not missing(me) and me>0) as n_me
  from base1 group by year;
  create table out.diag_synthetic as
  select p.year,
         sum(p.syn_window=1) as n_requests,
         sum(p.syn_window=1 and p.nfye=1 and p.min_fye_ajex>0
             and p.min_fye_ajex=p.max_fye_ajex) as n_fye_adjustment_ok,
         sum(p.syn_window=1 and p.nrows=4 and p.nq=4 and p.nmiss=0
             and p.nbad_ajex=0 and p.cmin='USD' and p.cmax='USD') as n_dividend_history_ok,
         sum(p.syn_window=1 and not missing(p.actual_eps)
             and p.actual_pends=p.pends
             and p.actual_anndats<p.statpers and p.actdats<p.statpers) as n_actual_dates_ok,
         sum(p.syn_window=1 and not missing(p.prevceq) and p.prevceq>0
             and p.prevcur='USD') as n_prior_book_ok,
         sum(p.syn_window=1 and not missing(p.june_fac) and not missing(p.fye_fac)
             and p.june_fac=p.fye_fac) as n_fye_crsp_basis_ok,
         sum(p.syn_window=1 and not missing(p.cfacshr)
             and not missing(p.prior_month_cfacshr)
             and p.cfacshr=p.prior_month_cfacshr) as n_june_month_basis_ok,
         sum(p.syn_window=1 and p.syn_ok=1) as n_supported,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)) as n_supported_root,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.beta)) as n_root_with_beta,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.ldm)) as n_root_with_ldm,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.lsize)) as n_root_with_lsize,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.disp) and m.disp>0) as n_root_with_disp,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.growth)) as n_root_with_growth,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.lbm)) as n_root_with_lbm,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(m.ticker)
             and not missing(m.indus)) as n_root_with_indus,
         sum(p.syn_window=1 and p.syn_ok=1 and p.n_adjquarter>0) as n_supported_adjusted,
         sum(p.syn_window=1 and p.syn_ok=1 and abs(p.dps-p.dps_raw)>1e-10)
             as n_supported_dps_changed,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(b.gvkey)) as n_supported_baseline,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(b.gvkey)
             and abs(p.dps-p.dps_raw)>1e-10) as n_baseline_dps_changed,
         sum(p.syn_window=1 and not missing(p.bookdate) and p.bookdate>=p.pends)
             as n_win_pubce,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(p.bookdate)
             and p.bookdate>=p.pends) as n_sup_pubce,
         sum(p.syn_window=1 and p.syn_ok=1 and not missing(b.gvkey)
             and not missing(p.bookdate) and p.bookdate>=p.pends)
             as n_base_pubce
  from preval as p
  left join main0 as m on p.ticker=m.ticker and p.year=m.year
  left join mainunique as b on p.gvkey=b.gvkey and p.year=b.year
  group by p.year;
  create table out.diag_hist as
  select fyear,count(*) as n_hist,
         sum(not missing(curcd)) as n_currency,
         sum(not missing(q4rdq)) as n_public_date,
         sum(not missing(roe)) as n_roe,
         sum(roe>0) as n_positive_roe,
         sum(not missing(ff48)) as n_ff48
  from roe_map group by fyear;
  create table out.diag_year1 as
  select year,count(*) as n_ebo,
         sum(nroot=1 and converged=1) as n_root,
         mean(rp) as mean_rp
  from risk0 group by year;
  create table out.diag_beta as
  select year,count(*) as n_beta,mean(nbeta) as mean_beta_months
  from betaout group by year;
  create table out.diag_year as
  select a.*,b.n_ebo,b.n_root,b.mean_rp,c.n_beta,c.mean_beta_months
  from out.diag_year0 as a left join out.diag_year1 as b on a.year=b.year
  left join out.diag_beta as c on a.year=c.year;
  create table out.diag_currency as
  select year,curcdq,count(*) as n
  from curind3 group by year,curcdq;
  create table out.diag_roots as
  select year,nroot,converged,count(*) as n
  from risk0 group by year,nroot,converged;
  create table out.diag_sample as
  select year,count(*) as n_base,
         sum(not missing(lbm_seq)) as n_seq_alt,
         sum(not missing(indus_hdr)) as n_header_alt,
         sum(syn_window=1) as n_synthetic
  from out.reg group by year;
  create table out.diag_fitcov as
  select year,count(*) as n_ebo_fit,
         sum(not missing(beta)) as n_beta,
         sum(not missing(ldm)) as n_ldm,
         sum(not missing(lsize)) as n_lsize,
         sum(not missing(disp) and disp>0) as n_disp,
         sum(not missing(growth)) as n_growth,
         sum(not missing(lbm)) as n_lbm,
         sum(not missing(indus)) as n_indus,
         sum(not missing(rp)) as n_rp,
         sum(not missing(beta) and not missing(ldm) and not missing(lsize)
             and not missing(disp) and disp>0 and not missing(growth)
             and not missing(lbm) and not missing(indus) and not missing(rp)) as n_complete
  from main0 group by year;
  create table out.diag_switch as
  select fyear,count(*) as n_annual,sum(cur_switch) as n_currency_switches
  from aroes group by fyear;
  create table out.diag_rates as
  select year,date,dgs10,rf from rates;
  create table out.market_compare as
  select year(v.date) as year,count(*) as months,
         mean(abs(v.vwret-m.vwretd)) as mean_abs_gap
  from vwret as v inner join crsp.msi as m on v.date=m.date
  where year(v.date) between 1973 and 1995
  group by calculated year;
quit;
proc export data=out.diag_year outfile="data/diag_year.csv" dbms=csv replace; run;
proc export data=out.diag_currency outfile="data/diag_currency.csv" dbms=csv replace; run;
proc export data=out.diag_roots outfile="data/diag_roots.csv" dbms=csv replace; run;
proc export data=out.diag_sample outfile="data/diag_sample.csv" dbms=csv replace; run;
proc export data=out.diag_fitcov outfile="data/diag_fitcov.csv" dbms=csv replace; run;
proc export data=out.diag_ready outfile="data/diag_ready.csv" dbms=csv replace; run;
proc export data=out.diag_hist outfile="data/diag_hist.csv" dbms=csv replace; run;
proc export data=out.diag_switch outfile="data/diag_switch.csv" dbms=csv replace; run;
proc export data=out.diag_rates outfile="data/diag_rates.csv" dbms=csv replace; run;
proc export data=out.market_compare outfile="data/diag_market.csv" dbms=csv replace; run;
proc export data=out.diag_synthetic outfile="data/diag_synthetic.csv" dbms=csv replace; run;
proc sql noprint;
  select count(*) into :nreg trimmed from out.reg;
quit;
%put NOTE: final complete Table 7 Model 3 cross-section rows=&nreg;
