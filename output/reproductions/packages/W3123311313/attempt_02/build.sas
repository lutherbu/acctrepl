options errorabend;
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname bk "&sasroot./comp/d_bank" access=readonly;
libname fu "&sasroot./comp/d_na" access=readonly;
libname cs "&sasroot./crsp/a_stock" access=readonly;
libname cm "&sasroot./crsp/a_ccm" access=readonly;
libname out "data";

/* Exact source inputs and calendar-quarter keys. */
data bankraw;
  set bk.bank_fundq(keep=gvkey curcdq datadate fqtr atq capr1q cshoq dptcq lntalq npatq
    piq pllq niq rclq sic indfmt consol popsrc datafmt dlttq ceqq);
  where indfmt='BANK' and consol='C' and popsrc='D' and datafmt='STD' and curcdq='USD'
    and datadate between '01jan1990'd and '31dec2009'd;
  qdate=intnx('qtr',datadate,0,'b');
  qid=intck('qtr','01jan1960'd,qdate);
  format datadate yymmdd10. qdate yyq6.;
run;

proc sql;
  create table bankkey as
  select gvkey,qid,count(*) as nkey
  from bankraw group by gvkey,qid;
  select count(*) as bank_quarter_keys format=comma12.,
         sum(nkey) as source_rows format=comma12.,
         sum(nkey>1) as duplicate_keys format=comma12.,
         sum(nkey-1) as excess_rows format=comma12.
  from bankkey;
quit;
/* The preflight documented 42 ambiguous rows across 21 GVKEY x calendar-quarter keys; drop each key. */
proc sql;
  create table bank0 as
  select a.* from bankraw as a inner join bankkey as k
  on a.gvkey=k.gvkey and a.qid=k.qid and k.nkey=1;
quit;
proc sort data=bank0; by gvkey qid; run;

/* Direct calendar joins preserve gaps and do not shift records across missing quarters. */
proc sql;
  create table banklag as
  select a.*, p.datadate as date_l1 format=yymmdd10.,
    p.atq as atq_l1, p.lntalq as lntal_l1, p.capr1q as cap_l1,
    p.dptcq as dptc_l1, p.npatq as npat_l1, p.rclq as rcl_l1,
    p.cshoq as csho_l1, p.niQ as ni_l1, p.ceqq as ceq_l1, p.dlttq as dltt_l1,
    pp.capr1q as cap_l2, pp.lntalq as lntal_l2, pp.npatq as npat_l2,
    ppp.lntalq as lntal_l3, ppp.npatq as npat_l3,
    n.npatq as npat_f1, n.lntalq as lntal_f1
  from bank0 as a
  left join bank0 as p on a.gvkey=p.gvkey and p.qid=a.qid-1
  left join bank0 as pp on a.gvkey=pp.gvkey and pp.qid=a.qid-2
  left join bank0 as ppp on a.gvkey=ppp.gvkey and ppp.qid=a.qid-3
  left join bank0 as n on a.gvkey=n.gvkey and n.qid=a.qid+1;
quit;

data banklag;
  set banklag;
  nla=atq-lntalq;
  nla_l1=atq_l1-lntal_l1;
  if lntal_l1>0 then do;
    provision=pllq/lntal_l1;
    ebp=(piq+pllq)/lntal_l1;
    dnpl=(npatq-npat_l1)/lntal_l1;
  end;
  if lntal_l2>0 then dnpl_l1=(npat_l1-npat_l2)/lntal_l2;
  if lntal_l3>0 then dnpl_l2=(npat_l2-npat_l3)/lntal_l3;
  if lntalq>0 then dnpl_f1=(npat_f1-npatq)/lntalq;
  if nla_l1>0 and not missing(nla) then nla_growth=nla/nla_l1-1;
  if not missing(nla_growth) and nla_growth<=.10 then pass_nla=1;
  else if not missing(nla_growth) then pass_nla=0;
  else pass_nla=.;
  if not missing(cap_l1) then capital=cap_l1/100;
  if not missing(cap_l2) then capital_lag=cap_l2/100;
  keep gvkey qid datadate curcdq atq capr1q cshoq dptcq lntalq npatq piq pllq niq rclq
    dlttq ceqq sic indfmt consol popsrc datafmt date_l1 atq_l1 lntal_l1 cap_l1 dptc_l1
    npat_l1 rcl_l1 csho_l1 ni_l1 ceq_l1 dltt_l1 cap_l2 lntal_l2 npat_l2 lntal_l3 npat_l3 npat_f1 lntal_f1
    nla nla_l1 nla_growth pass_nla provision ebp dnpl dnpl_l1 dnpl_l2 dnpl_f1 capital capital_lag;
  format datadate date_l1 yymmdd10.;
run;

/* Accepted monthly BLS files, read through the assigned environment variables. */
filename bfile1 "%sysget(ACCTREPL_INPUT_6)" encoding='utf-8';
filename bfile2 "%sysget(ACCTREPL_INPUT_7)" encoding='utf-8';
libname bj1 json fileref=bfile1;
libname bj2 json fileref=bfile2;
proc sql noprint;
  select distinct memname into :blsmem1 trimmed from dictionary.columns
    where libname='BJ1' and upcase(name)='YEAR' and memname in
      (select memname from dictionary.columns where libname='BJ1' and upcase(name)='PERIOD')
      and memname in (select memname from dictionary.columns where libname='BJ1' and upcase(name)='VALUE');
  select distinct memname into :blsmem2 trimmed from dictionary.columns
    where libname='BJ2' and upcase(name)='YEAR' and memname in
      (select memname from dictionary.columns where libname='BJ2' and upcase(name)='PERIOD')
      and memname in (select memname from dictionary.columns where libname='BJ2' and upcase(name)='VALUE');
quit;
data blsm;
  length year $4 period $8 value $32;
  set bj1.&blsmem1 bj2.&blsmem2;
  yr=input(year,4.); mo=input(substr(period,2,2),2.); rate=input(value,best32.);
  mdate=mdy(mo,1,yr); qdate=intnx('qtr',mdate,0,'b');
  qid=intck('qtr','01jan1960'd,qdate); qmo=mod(mo-1,3)+1;
  keep qid qmo rate mdate;
run;
proc summary data=blsm nway;
  class qid; var rate; output out=blsq(keep=qid ur_mean) mean=ur_mean;
run;
proc sort data=blsm; by qid qmo; run;
data blsend(keep=qid ur_end);
  set blsm; by qid qmo; if last.qid; ur_end=rate;
run;
proc sql;
  create table blschange as
  select a.qid, a.ur_mean-b.ur_mean as dun_mean, c.ur_end-d.ur_end as dun_qend
  from blsq as a left join blsq as b on a.qid=b.qid+1
  left join blsend as c on a.qid=c.qid
  left join blsend as d on a.qid=d.qid+1;
quit;

/* Previous-quarter daily-return SD; require a unique link valid through that full quarter. */
data dailyr;
  set cs.dsf(keep=permno date ret where=(date between '01jan1992'd and '31dec2009'd));
  qdate=intnx('qtr',date,0,'b'); qid=intck('qtr','01jan1960'd,qdate);
  if not missing(ret);
  keep permno qid ret;
run;
proc summary data=dailyr nway;
  class permno qid; var ret; output out=dq(keep=permno qid nret sret) n=nret std=sret;
run;
proc sql;
  create table daily_link0 as
  select a.gvkey,a.qid,max(l.lpermno) as permno,count(distinct l.lpermno) as nlink
  from banklag as a inner join cm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.lpermno>0 and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    and (missing(l.linkdt) or l.linkdt<=intnx('qtr',a.datadate,-1,'b'))
    and (missing(l.linkenddt) or l.linkenddt>=intnx('qtr',a.datadate,-1,'end'))
  where a.qid between intck('qtr','01jan1960'd,'01jan1993'd) and intck('qtr','01jan1960'd,'30jun2009'd)
  group by a.gvkey,a.qid;
  create table daily_link as select gvkey,qid,max(permno) as permno
    from daily_link0 where nlink=1 group by gvkey,qid;
  create table sret as
  select l.gvkey,l.qid,d.nret,d.sret from daily_link as l
  inner join dq as d on l.permno=d.permno and d.qid=l.qid-1;
quit;

/* Bank fundamentals and exact-date Compustat price for the market score. */
proc sql;
  create table mbase as
  select a.gvkey,a.qid,a.datadate,a.niq,a.dlttq,a.ceqq,a.cshoq,f.prccq,
    a.cshoq*f.prccq as me
  from banklag as a left join fu.fundq as f
    on a.gvkey=f.gvkey and a.datadate=f.datadate and f.indfmt='INDL'
    and f.consol='C' and f.popsrc='D' and f.datafmt='STD' and f.curcdq='USD'
  where a.qid between intck('qtr','01jan1960'd,'01jan1993'd) and intck('qtr','01jan1960'd,'31mar2009'd);
  create table mlink0 as
  select a.gvkey,a.qid,a.datadate,max(l.lpermno) as permno,count(distinct l.lpermno) as nlink,
    intck('month','01jan1960'd,intnx('month',a.datadate,0,'b')) as refm
  from mbase as a inner join cm.ccmxpf_linktable as l
    on a.gvkey=l.gvkey and l.lpermno>0 and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    and (missing(l.linkdt) or l.linkdt<=a.datadate) and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
  group by a.gvkey,a.qid,a.datadate;
  create table mlink as select gvkey,qid,datadate,max(permno) as permno,refm
    from mlink0 where nlink=1 group by gvkey,qid,datadate,refm;
quit;
data msf;
  set cs.msf(keep=permno date ret where=(date between '01jan1993'd and '31jul2009'd));
  mid=intck('month','01jan1960'd,date);
  keep permno mid ret;
run;
proc sql;
  create table mret0 as
  select a.gvkey,a.qid,a.datadate,a.permno,b.mid-a.refm as relm,b.ret
  from mlink as a inner join msf as b on a.permno=b.permno
  where b.mid-a.refm between 2 and 4;
quit;
proc sort data=mret0; by gvkey qid relm; run;
data mret;
  set mret0; by gvkey qid relm; retain nmonth nuniq mult;
  if first.qid then do; nmonth=0; nuniq=0; mult=1; end;
  if first.relm then nuniq+1;
  if not missing(ret) and ret>=-1 then do; nmonth+1; mult=mult*(1+ret); end;
  if last.qid then do; if nmonth=3 and nuniq=3 then ret3=mult-1; else ret3=.; output; end;
  keep gvkey qid ret3 nmonth nuniq;
run;

proc sql;
  create table out.bankq as
  select a.*,b.dun_mean,b.dun_qend,s.sret,s.nret,m.prccq,m.me,m.ret3,m.nmonth,m.nuniq
  from banklag as a left join blschange as b on a.qid=b.qid
  left join sret as s on a.gvkey=s.gvkey and a.qid=s.qid
  left join (select mbase.gvkey,mbase.qid,mbase.prccq,mbase.me,mret.ret3,mret.nmonth,mret.nuniq
             from mbase left join mret on mbase.gvkey=mret.gvkey and mbase.qid=mret.qid) as m
    on a.gvkey=m.gvkey and a.qid=m.qid;
quit;
proc sort data=out.bankq; by gvkey qid; run;
proc sql;
  select count(*) as rows format=comma12., count(distinct gvkey) as banks format=comma12.,
    count(distinct qid) as quarters format=comma8., sum(pass_nla=0) as excluded_nla,
    sum(missing(pass_nla)) as undefined_nla, sum(not missing(sret)) as daily_support,
    sum(not missing(ret3)) as market_return_support,
    sum(not missing(ret3) and nuniq=3) as three_distinct_month_support
  from out.bankq where qid between intck('qtr','01jan1960'd,'01jul1993'd)
    and intck('qtr','01jan1960'd,'01apr2009'd);
quit;
