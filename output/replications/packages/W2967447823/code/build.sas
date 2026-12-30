options errorabend;
%macro bind(env,lib);
 %let src=%sysget(&env);
 %let dir=%sysfunc(prxchange(s/[^\/]+$//,1,%superq(src)));
 libname &lib "%superq(dir)" access=readonly;
%mend;
%bind(ACCTREPL_INPUT_1,ca)
%bind(ACCTREPL_INPUT_2,cq)
%bind(ACCTREPL_INPUT_3,ex)
%bind(ACCTREPL_INPUT_4,bd)
%bind(ACCTREPL_INPUT_5,gs)
%bind(ACCTREPL_INPUT_6,tf)
%bind(ACCTREPL_INPUT_7,cr)
%bind(ACCTREPL_INPUT_8,cc)
%bind(ACCTREPL_INPUT_9,cm)
%bind(ACCTREPL_INPUT_10,ff)
libname out 'data';
%macro filebytes(n);
 filename f&n "%sysget(ACCTREPL_INPUT_&n)";
 data _null_; fid=fopen("f&n",'I',1,'B'); if fid>0 then do; b=input(finfo(fid,'File Size (bytes)'),best32.); put "CONFIRMED_INPUT_BYTES_&n=" b comma32.0; rc=fclose(fid); end; else put "ERROR: input byte check failed for source index &n"; run;
 filename f&n clear;
%mend;
%filebytes(1) %filebytes(2) %filebytes(3) %filebytes(4) %filebytes(5)
%filebytes(6) %filebytes(7) %filebytes(8) %filebytes(9) %filebytes(10)

/* Annual issuer records are filtered in the source read, then reduced to one fiscal-year record. */
data araw;
 set ca.funda(keep=gvkey datadate fyear fyr sich indfmt consol popsrc datafmt curcd at act dltt sale revt ib oancf xidoc capx ppent ppegt dpact lifr rect xrd ceq seq prcc_f csho au where=(fyear>=1988 and fyear<=2006 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and curcd='USD'));
 if not missing(sich) then sic2=floor(sich/100);
run;
proc sort data=araw; by gvkey fyear descending datadate; run;
data a0; set araw; by gvkey fyear; if first.fyear; run;
proc sort data=a0; by gvkey fyear; run;
data a1;
 set a0; by gvkey fyear;
 retain lagat lagsale lagrect lagcfo lagfy;
 if first.gvkey then call missing(lagat,lagsale,lagrect,lagcfo,lagfy);
 else if fyear ne lagfy+1 then call missing(lagat,lagsale,lagrect,lagcfo);
 if lagat>0 then do;
   ta=(ib-(oancf-xidoc))/lagat; invat=1/lagat;
   drev=(sale-lagsale-rect+lagrect)/lagat; ppe=ppegt/lagat;
   dcfo=((oancf-xidoc)-lagcfo)/lagat; cfoop=oancf/lagat; roa=ib/lagat;
 end;
 lagat=at; lagsale=sale; lagrect=rect; lagcfo=oancf-xidoc; lagfy=fyear;
 keep gvkey datadate fyear sic2 curcd at act dltt sale ib oancf xidoc capx ppent ppegt dpact lifr rect xrd ceq seq prcc_f csho au ta invat drev ppe dcfo cfoop roa;
run;
proc sql;
 create table gsz as select sic2,fyear,count(*) as n from a1 where nmiss(ta,invat,drev,ppe,dcfo)=0 group by sic2,fyear;
 create table amod as select a.* from a1 a inner join gsz g on a.sic2=g.sic2 and a.fyear=g.fyear where g.n>=10 and a.fyear between 1993 and 2003 and not (a.sic2>=60 and a.sic2<=69) and nmiss(a.ta,a.invat,a.drev,a.ppe,a.dcfo)=0;
quit;
proc sort data=amod; by sic2 fyear; run;
proc reg data=amod outest=abcoef noprint;
 by sic2 fyear; model ta=invat drev ppe dcfo; output out=abres r=abres;
run; quit;
data abres; set abres; absab=abs(abres); keep gvkey fyear absab; run;

/* Base year t, discretion t+1:t+3, operating outcomes t+4:t+6. */
proc sql;
 create table base as select gvkey,fyear as year,datadate,sic2,curcd,at,act,dltt,sale,ib,oancf,xidoc,capx,rect,xrd,ceq,seq,prcc_f,csho,au,ppegt,dpact,lifr,
 case when at>0 then dltt/at end as lev,
 case when sale>0 then log(sale) end as lnsales,
 case when csho>0 and prcc_f>0 then ceq/(csho*prcc_f) end as bm,
 cfoop as cfo0,roa as roa0,
 case when at>0 and not missing(dpact) and not missing(lifr) and not missing(ppegt) and at+dpact+lifr>0 then 1-ppegt/(at+dpact+lifr) end as labor,
 case when at>0 and not missing(ppegt) then 1-ppegt/at end as labor_txt,
 case when at>0 then xrd/at end as rd_at,
 case when sale>0 then xrd/sale end as rd_sale,
 (sic2=24 or sic2=25 or (sic2>=32 and sic2<=39)) as ddur
 from a1 where fyear between 1992 and 2000 and not missing(gvkey) and not missing(sic2) and curcd='USD' and not (sic2>=60 and sic2<=69);
 create table capwin as select b.gvkey,b.year,mean(a.capx) as capavg,count(a.capx) as ncap from base b left join a1 a on b.gvkey=a.gvkey and a.fyear between b.year-3 and b.year-1 group by b.gvkey,b.year;
 create table prev as select b.gvkey,b.year,a.oancf as cfo_prev,a.act as act_prev from base b left join a1 a on b.gvkey=a.gvkey and a.fyear=b.year-1;
 create table fwd as select b.gvkey,b.year,mean(a.cfoop) as futcfo,mean(a.roa) as futroa,count(a.fyear) as nyout from base b left join a1 a on b.gvkey=a.gvkey and a.fyear between b.year+4 and b.year+6 group by b.gvkey,b.year;
 create table abwin as select b.gvkey,b.year,mean(a.absab) as dabacc,count(a.fyear) as nab from base b left join abres a on b.gvkey=a.gvkey and a.fyear between b.year+1 and b.year+3 group by b.gvkey,b.year;
 create table aud as select fyear,sic2,au,sum(sale) as audsale,count(distinct gvkey) as audfirms from a1 where not missing(au) group by fyear,sic2,au;
 create table audtot as select fyear,sic2,sum(sale) as totalsale,count(distinct gvkey) as totalfirms from a1 group by fyear,sic2;
 create table audshare as select a.fyear as year,a.sic2,a.au,
 (a.audsale/t.totalsale>=0.15) as audexp_sales,
 (a.audfirms/t.totalfirms>0.15) as audexp_firms
 from aud a inner join audtot t on a.fyear=t.fyear and a.sic2=t.sic2;
quit;

/* Quarterly CFO uses YTD differences only within consecutive quarters of one fiscal year. */
data qraw;
 set cq.fundq(keep=gvkey datadate fyearq fqtr datafqtr indfmt consol popsrc datafmt curcdq atq actq ibq niq oancfy xidocy capxy saleq revtq rectq xrdq where=(fyearq>=1990 and fyearq<=2003 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and curcdq='USD'));
 qdate=intnx('qtr',datadate,0,'end'); format qdate date9.;
run;
proc sort data=qraw; by gvkey fyearq fqtr descending datadate; run;
data q0; set qraw; by gvkey fyearq fqtr; if first.fqtr; run;
proc sort data=q0; by gvkey qdate; run;
data q1;
 set q0; by gvkey;
 retain po px pat pfy pq pdate;
 if first.gvkey then call missing(po,px,pat,pfy,pq,pdate);
 if fqtr=1 then cfoq=oancfy-xidocy;
 else if fyearq=pfy and fqtr=pq+1 then cfoq=(oancfy-po)-(xidocy-px);
 else cfoq=.;
 if not missing(pdate) and intck('qtr',pdate,qdate)=1 then lagatq=pat; else lagatq=.;
 if lagatq>0 then do; cfos=cfoq/lagatq; roaq=niq/lagatq; end;
 po=oancfy; px=xidocy; pat=atq; pfy=fyearq; pq=fqtr; pdate=qdate;
 keep gvkey qdate fyearq fqtr niq ibq atq oancfy xidocy cfoq lagatq cfos roaq;
run;
proc sql;
 create table qsur as select q.gvkey,q.qdate,(q.niq-q4.niq)/q5.atq as surpr
 from q1 q inner join q1 q4 on q.gvkey=q4.gvkey and intck('qtr',q4.qdate,q.qdate)=4
 inner join q1 q5 on q.gvkey=q5.gvkey and intck('qtr',q5.qdate,q.qdate)=5 and q5.atq>0;
 create table qctrl as select b.gvkey,b.year,std(q.cfos) as sigcfo,count(q.cfos) as nqcf from base b left join q1 q on b.gvkey=q.gvkey and q.fyearq between b.year-2 and b.year group by b.gvkey,b.year;
 create table aroa as select b.gvkey,b.year,std(a.roa) as sigroa,count(a.roa) as nroa from base b left join a1 a on b.gvkey=a.gvkey and a.fyear between b.year-2 and b.year group by b.gvkey,b.year;
 create table qdisc as select b.gvkey,b.year,std(q.cfos)/std(q.niq/q.lagatq) as dsmooth,
 mean(case when not missing(s.surpr) then (s.surpr>0 and s.surpr<0.0025) else . end) as freq,count(q.cfos) as nqdisc,count(q.niq/q.lagatq) as nqearn,count(s.surpr) as nqfreq
 from base b left join q1 q on b.gvkey=q.gvkey and q.fyearq between b.year+1 and b.year+3
 left join qsur s on q.gvkey=s.gvkey and q.qdate=s.qdate group by b.gvkey,b.year;
quit;

/* Pooled one-factor score for the Table 1 stakeholder inputs, based on the printed Table 1 definition. */
proc sql; create table facin as select distinct b.gvkey,b.year,b.ddur,b.rd_at,b.labor from base b inner join (select distinct gvkey,year from ex.anncomp where year between 1992 and 2000) e on b.gvkey=e.gvkey and b.year=e.year where nmiss(b.ddur,b.rd_at,b.labor)=0; quit;
proc sort data=facin; by gvkey year; run;
proc factor data=facin method=principal nfactors=1 score outstat=facstat;
 var ddur rd_at labor;
run;
proc score data=facin score=facstat out=facscore;
 var ddur rd_at labor;
 id gvkey year;
run;
proc sql; create table facin2 as select distinct b.gvkey,b.year,b.ddur,b.rd_sale as rd_text,b.labor_txt from base b inner join (select distinct gvkey,year from ex.anncomp where year between 1992 and 2000) e on b.gvkey=e.gvkey and b.year=e.year where nmiss(b.ddur,b.rd_sale,b.labor_txt)=0; quit;
proc sort data=facin2; by gvkey year; run;
proc factor data=facin2 method=principal nfactors=1 score outstat=facstat2;
 var ddur rd_text labor_txt;
run;
proc score data=facin2 score=facstat2 out=facalt;
 var ddur rd_text labor_txt;
 id gvkey year;
run;
/* Explicit XRD/LIFR missing-as-zero sensitivity; primary STCLAIM above keeps these missing. */
proc sql;
 create table facin0 as select distinct b.gvkey,b.year,b.ddur,
 coalesce(b.xrd,0)/b.at as rd_zero,
 1-b.ppegt/(b.at+b.dpact+coalesce(b.lifr,0)) as labor_zero
 from base b inner join (select distinct gvkey,year from ex.anncomp where year between 1992 and 2000) e
 on b.gvkey=e.gvkey and b.year=e.year
 where b.at>0 and not missing(b.ddur) and not missing(b.ppegt) and not missing(b.dpact)
 and b.at+b.dpact+coalesce(b.lifr,0)>0;
 select year,count(*) as n_observed from facin group by year;
 select year,count(*) as n_zero_proxy from facin0 group by year;
quit;
proc sort data=facin0; by gvkey year; run;
proc factor data=facin0 method=principal nfactors=1 score outstat=facstat0;
 var ddur rd_zero labor_zero;
run;
proc score data=facin0 score=facstat0 out=faczero;
 var ddur rd_zero labor_zero;
 id gvkey year;
run;

/* Dated security names and CCM links. GSET uses date-valid first-six NCUSIP and latest available vintage. */
data names;
 set cr.msenames(keep=permno namedt nameendt ncusip cusip where=(not missing(permno) and not missing(namedt) and not missing(ncusip)));
 if missing(nameendt) then nameendt='31DEC9999'd;
 if lengthn(strip(ncusip))>=6 then cn6=substrn(strip(ncusip),1,6); else call missing(cn6);
 if lengthn(strip(ncusip))>=8 then cn8=substrn(strip(ncusip),1,8); else call missing(cn8);
run;
proc sql;
 select count(*) as n_names,sum(missing(cn6)) as missing_cn6,sum(missing(cn8)) as missing_cn8 from names;
quit;
data links;
 set cc.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linktype linkprim usedflag where=(not missing(gvkey) and not missing(lpermno)));
 if missing(linkdt) then linkdt='01JAN1900'd; if missing(linkenddt) then linkenddt='31DEC9999'd;
 if linktype in ('LC','LU') and linkprim in ('P','C'); permno=lpermno;
 keep gvkey permno linkdt linkenddt linkprim;
run;
proc sql;
 create table gscand as select b.gvkey,b.year,g.year as vintage,g.gindex
 from base b inner join links l on b.gvkey=l.gvkey and mdy(12,31,b.year) between l.linkdt and l.linkenddt
 inner join names n on n.permno=l.permno and mdy(12,31,b.year) between n.namedt and n.nameendt
 inner join gs.gset g on n.cn6=g.cn6 and mdy(12,31,b.year) between g.date1 and g.date2 and g.year<=b.year;
 create table gslatest as select gvkey,year,max(vintage) as vintage from gscand group by gvkey,year;
 create table govscore as select g.gvkey,g.year,
 case when count(distinct g.gindex)=1 then min(g.gindex) else . end as gindex,
 count(distinct g.gindex) as nscore,count(*) as nlink
 from gscand g inner join gslatest x on g.gvkey=x.gvkey and g.year=x.year and g.vintage=x.vintage group by g.gvkey,g.year;
quit;

/* Select first FDATE for each MGRNO x RDATE file key before filtering positions. */
data hraw;
 set tf.s34(keep=cusip rdate fdate shares shrout1 shrout2 mgrno where=(rdate>='01JAN1991'd and rdate<='31MAY2001'd and not missing(cusip) and not missing(rdate) and not missing(fdate) and not missing(mgrno)));
 if lengthn(strip(cusip))>=8 then cn8=substrn(strip(cusip),1,8); else call missing(cn8);
 short_cusip8=(lengthn(strip(cusip))<8);
run;
proc sort data=hraw(keep=mgrno rdate fdate) out=hkeys nodupkey; by mgrno rdate fdate; run;
data hfirst; set hkeys; by mgrno rdate; if first.rdate; run;
proc sql;
 create table hselected as select h.* from hraw h inner join hfirst f on h.mgrno=f.mgrno and h.rdate=f.rdate and h.fdate=f.fdate;
quit;
data hpos; set hselected; if shares>0; keep mgrno rdate fdate cn8 shares shrout1 shrout2; run;
/* Historical CUSIP8 to name and CCM links; ambiguous security or issuer matches are excluded and counted. */
proc sql;
 create table hmap as select h.mgrno,h.rdate,h.fdate,h.cn8,h.shares,h.shrout1,h.shrout2,
 min(n.permno) as permno,count(distinct n.permno) as nperm
 from hpos h inner join names n on h.cn8=n.cn8 and h.rdate between n.namedt and n.nameendt
 group by h.mgrno,h.rdate,h.fdate,h.cn8,h.shares,h.shrout1,h.shrout2;
 create table hlink0 as select h.mgrno,h.rdate,h.fdate,h.cn8,h.shares,h.shrout1,h.shrout2,h.permno,
 min(l.gvkey) as gvkey,count(distinct l.gvkey) as ngv
 from hmap h inner join links l on h.permno=l.permno and h.rdate between l.linkdt and l.linkenddt
 where h.nperm=1 group by h.mgrno,h.rdate,h.fdate,h.cn8,h.shares,h.shrout1,h.shrout2,h.permno;
 create table hlinked as select * from hlink0 where ngv=1;
 /* Use one common report quarter per issuer-year. Do not carry forward managers with a different report date. */
 create table holddate as select b.gvkey,b.year,max(h.rdate) as rdate
 from base b inner join hlinked h on h.gvkey=b.gvkey and h.rdate<=b.datadate and h.rdate>=intnx('month',b.datadate,-12,'same')
 group by b.gvkey,b.year;
 create table hcommon as select d.gvkey,d.year,d.rdate,h.mgrno,h.fdate,h.permno,h.shares,h.shrout1,h.shrout2
 from holddate d inner join hlinked h on d.gvkey=h.gvkey and d.rdate=h.rdate;
 create table hcr as select h.*,m.shrout as crsh
 from hcommon h left join (select permno,intnx('month',date,0,'beginning') as mon,shrout from cm.msf where shrout>0) m
 on h.permno=m.permno and intnx('month',h.rdate,0,'beginning')=m.mon;
 /* Collapse positions to one PERMNO before computing firm ownership; use period-end CRSP shares, with SHROUT1 fallback. */
 create table hsec as
 select gvkey,year,rdate,permno,
 sum(shares) as heldshares,max(crsh) as crsh,median(case when shrout1>0 then shrout1 else . end) as sh1med,
 sum(case when shrout1>0 then 0 else 1 end) as no_sh1,count(*) as npositions
 from hcr group by gvkey,year,rdate,permno;
 create table hsec2 as select *,case when crsh>0 then crsh*1000 when sh1med>0 then sh1med*1000000 else . end as denom,
 case when crsh>0 then 1 when sh1med>0 then 2 else . end as den_source
 from hsec;
 create table inst0 as select gvkey,year,rdate,sum(heldshares) as heldshares,sum(denom) as shares_out,
 sum(no_sh1) as no_sh1,sum(case when missing(denom) then 1 else 0 end) as no_denom,
 sum(case when heldshares/denom>1 then 1 else 0 end) as over100,
 sum(case when crsh>0 and sh1med>0 and abs(crsh*1000-sh1med*1000000)>0.10*(case when crsh*1000>sh1med*1000000 then crsh*1000 else sh1med*1000000 end) then 1 else 0 end) as denominator_dif,
 sum(case when den_source=1 then 1 else 0 end) as n_crspden,
 sum(case when den_source=2 then 1 else 0 end) as n_sh1den
 from hsec2 group by gvkey,year,rdate;
 create table inst as select gvkey,year,rdate,case when no_denom=0 and shares_out>0 then heldshares/shares_out else . end as inst,
 no_sh1,no_denom,over100,denominator_dif,n_crspden,n_sh1den from inst0;
quit;

/* Annual CEO-specific incentives and top-five team measures. TDC1 ranks the team; exact ties at rank five are included. */
data e0;
 set ex.anncomp(keep=gvkey execid year ceoann execdir interlock execrankann salary bonus othann tdc1 shrown_excl_opts shrown_excl_opts_pct opt_unex_exer_est_val opt_unex_unexer_est_val titleann where=(year>=1992 and year<=2000));
 title=upcase(strip(titleann)); ceochair=.;
 if ceoann='CEO' and not missing(titleann) then do;
  ceochair=0;
  if prxmatch('/CHMN|CHAIRMAN|CHAIR|(^|[^A-Z])CHM([^A-Z]|$)|(^|[^A-Z])CHR([^A-Z]|$)/',title) and not prxmatch('/VICE|SUBSIDIARY|ASSISTANT/',title) then ceochair=1;
 end;
run;
proc sort data=e0 out=esort; by gvkey year descending tdc1 execid; run;
data ecut; set esort; by gvkey year; retain nr; if first.year then nr=0; nr+1; if nr=5 then do; cutpay=tdc1; output; end; keep gvkey year cutpay; run;
proc sql;
 create table esmall as select e.gvkey,e.year,min(e.tdc1) as cutpay from e0 e group by e.gvkey,e.year having count(e.execid)<5;
 create table cuts as select * from ecut union all select * from esmall;
 create table etop as select e.* from e0 e inner join cuts c on e.gvkey=c.gvkey and e.year=c.year where e.tdc1>=c.cutpay;
 create table team as select gvkey,year,mean(execdir) as onboard,mean(interlock) as interlock,count(*) as ntop,
 sum(shrown_excl_opts) as mgrshares,sum(missing(shrown_excl_opts)) as missmgr from etop group by gvkey,year;
 create table ceo as select gvkey,year,max(ceochair) as ceochair,
 max(case when ceoann='CEO' then salary else . end) as csal,
 max(case when ceoann='CEO' then bonus else . end) as cbonus,
 max(case when ceoann='CEO' then othann else . end) as cothann,
 max(case when ceoann='CEO' then shrown_excl_opts else . end) as cshares,
 max(case when ceoann='CEO' then opt_unex_exer_est_val else . end) as copt_ex,
 max(case when ceoann='CEO' then opt_unex_unexer_est_val else . end) as copt_un,
 count(case when ceoann='CEO' then execid else '' end) as nceo from e0 group by gvkey,year;
 create table execsum as select t.*,c.ceochair,c.csal,c.cbonus,c.cothann,c.cshares,c.copt_ex,c.copt_un,c.nceo,b.numMtgs as meetings
 from team t left join ceo c on t.gvkey=c.gvkey and t.year=c.year
 left join (select gvkey,year,numMtgs from bd.codirfin) b on t.gvkey=b.gvkey and t.year=b.year;
quit;

/* Assemble one firm-year row. Report unfilled link values as missing, never as zero. */
proc sql;
 create table panel0 as select b.*,f.futcfo,f.futroa,f.nyout,a.dabacc,a.nab,c.capavg,c.ncap,
 q.sigcfo,r.sigroa,q.nqcf,r.nroa,d.dsmooth,d.freq,d.nqdisc,d.nqearn,d.nqfreq,
 case when p.act_prev>0 and not missing(p.cfo_prev) and c.ncap=3 then ((p.cfo_prev-c.capavg)/p.act_prev < -0.50) else . end as dcap,
 s.factor1 as stclaim,s2.factor1 as stalt,s3.factor1 as stzero,g.gindex,case when not missing(g.gindex) then 1 else 0 end as dg,
 case when not missing(g.gindex) then g.gindex else 0 end as dgxg,
 i.inst,i.no_sh1,i.no_denom,i.over100,i.denominator_dif,i.n_crspden,i.n_sh1den,
 e.ceochair,e.onboard,e.interlock,e.meetings,e.ntop,e.missmgr,e.nceo,
 case when e.missmgr=0 and b.csho>0 then e.mgrshares/(b.csho*1000) else . end as mgr,
 case when nmiss(e.csal,e.cbonus,e.cothann,e.cshares,e.copt_ex,e.copt_un,b.prcc_f)=0 then
  e.csal+e.cbonus+e.cothann+e.cshares*b.prcc_f+e.copt_ex+e.copt_un else . end as ceowealth,
 case when calculated ceowealth>0 then e.cbonus/calculated ceowealth else . end as bonus,
 case when calculated ceowealth>0 then e.copt_ex/calculated ceowealth else . end as exopt,
 case when e.missmgr=0 and nmiss(e.csal,e.cbonus,e.cothann,e.mgrshares,e.copt_ex,e.copt_un,b.csho,b.prcc_f)=0 and b.csho>0 and b.prcc_f>0 then
  e.csal+e.cbonus+e.cothann+(e.mgrshares/(b.csho*1000))*(b.csho*1000*b.prcc_f)+e.copt_ex+e.copt_un else . end as ceowealth_alt,
 case when calculated ceowealth_alt>0 then e.cbonus/calculated ceowealth_alt else . end as bonus_alt,
 case when calculated ceowealth_alt>0 then e.copt_ex/calculated ceowealth_alt else . end as exopt_alt,
 u.audexp_sales as audexp,v.audexp_firms as audexp_alt
 from base b left join fwd f on b.gvkey=f.gvkey and b.year=f.year
 left join abwin a on b.gvkey=a.gvkey and b.year=a.year
 left join capwin c on b.gvkey=c.gvkey and b.year=c.year
 left join prev p on b.gvkey=p.gvkey and b.year=p.year
 left join qctrl q on b.gvkey=q.gvkey and b.year=q.year
 left join aroa r on b.gvkey=r.gvkey and b.year=r.year
 left join qdisc d on b.gvkey=d.gvkey and b.year=d.year
 left join facscore s on b.gvkey=s.gvkey and b.year=s.year
 left join facalt s2 on b.gvkey=s2.gvkey and b.year=s2.year
 left join faczero s3 on b.gvkey=s3.gvkey and b.year=s3.year
 left join govscore g on b.gvkey=g.gvkey and b.year=g.year
 left join inst i on b.gvkey=i.gvkey and b.year=i.year
 left join execsum e on b.gvkey=e.gvkey and b.year=e.year
 left join audshare u on b.year=u.year and b.au=u.au and b.sic2=u.sic2
 left join audshare v on b.year=v.year and b.au=v.au and b.sic2=v.sic2;
quit;
proc sort data=panel0 out=panel1; by year gvkey; run;
data panel1; set panel1;
 if nqdisc<6 or nqearn<6 then call missing(dsmooth);
 if nroa<3 then call missing(sigroa);
 if nyout<3 then call missing(futcfo,futroa);
 if nqfreq<6 then call missing(freq);
 if nab<3 then call missing(dabacc);
 if nceo ne 1 then call missing(ceochair,bonus,exopt,bonus_alt,exopt_alt);
 if ntop<5 then call missing(onboard,interlock,mgr,bonus_alt,exopt_alt);
 if missmgr>0 then call missing(mgr,bonus_alt,exopt_alt);
run;
proc rank data=panel1 out=ranked ties=mean;
 by year; var dabacc dsmooth freq; ranks rab rsmooth rfreq;
run;
proc sql; create table rankn as select year,count(dabacc) as nabn,count(dsmooth) as nsn,count(freq) as nfn from ranked group by year; quit;
proc sort data=ranked; by year; run;
data mainall;
 merge ranked(in=a) rankn; by year; if a;
 if nabn>0 and nsn>0 and nfn>0 and nmiss(rab,rsmooth,rfreq)=0 then discind=mean(rab/nabn,rsmooth/nsn,rfreq/nfn);
 if not missing(audexp) then audexp=(audexp=1);
 complete_main=(not missing(gvkey) and nmiss(year,sic2,dabacc,dsmooth,freq,discind,lev,bm,stclaim,dcap,lnsales,sigcfo,sigroa,cfo0,roa0,futcfo,futroa,dg,dgxg,ceochair,onboard,interlock,meetings,inst,mgr,bonus,exopt,audexp)=0);
 complete_zero=(not missing(gvkey) and nmiss(year,sic2,dabacc,dsmooth,freq,discind,lev,bm,stzero,dcap,lnsales,sigcfo,sigroa,cfo0,roa0,futcfo,futroa,dg,dgxg,ceochair,onboard,interlock,meetings,inst,mgr,bonus,exopt,audexp)=0);
 keep gvkey year datadate sic2 dabacc dsmooth freq discind lev bm stclaim stalt stzero dcap lnsales sigcfo sigroa cfo0 roa0 futcfo futroa dg dgxg ceochair onboard interlock meetings inst mgr bonus exopt bonus_alt exopt_alt audexp audexp_alt complete_main complete_zero;
run;
proc sql;
 select year,count(*) as n_panel,sum(complete_main) as n_observed_stclaim,sum(complete_zero) as n_zero_proxy,sum(complete_zero)-sum(complete_main) as added_firmyears from mainall group by year;
 select count(*) as n_panel,sum(complete_main) as n_observed_stclaim,sum(complete_zero) as n_zero_proxy,sum(complete_zero)-sum(complete_main) as added_firmyears from mainall;
quit;
data main; set mainall; if complete_main=1; drop complete_main complete_zero; run;

/* One dated GVKEY-PERMNO per cohort and timing; calendar-month keys preserve overlap. */
data months; do k=1 to 36; output; end; run;
proc sql;
 create table firmperm as
 select a.gvkey,a.year,0 as early,min(l.permno) as permno from main a inner join links l on a.gvkey=l.gvkey and l.linkprim='P' and mdy(12,31,a.year+3) between l.linkdt and l.linkenddt group by a.gvkey,a.year having count(distinct l.permno)=1
 union all
 select a.gvkey,a.year,1 as early,min(l.permno) as permno from main a inner join links l on a.gvkey=l.gvkey and l.linkprim='P' and mdy(12,31,a.year) between l.linkdt and l.linkenddt group by a.gvkey,a.year having count(distinct l.permno)=1;
 create table rgrid as select a.*,p.permno,p.early,m.k from main a inner join firmperm p on a.gvkey=p.gvkey and a.year=p.year,months m;
quit;
data rgrid; set rgrid;
 if early=0 then mdate=intnx('month',mdy(4,1,year+4),k-1,'end');
 else mdate=intnx('month',mdy(4,1,year+1),k-1,'end');
 cal=intnx('month',mdate,0,'beginning'); format mdate cal yymmn6.;
run;
data mret; set cm.msf(keep=permno date ret prc shrout where=(year(date)>=1993 and year(date)<=2007)); cal=intnx('month',date,0,'beginning'); format cal yymmn6.; run;
data factors; set ff.factors_monthly(keep=date mktrf smb hml rf umd where=(year(date)>=1993 and year(date)<=2007)); cal=intnx('month',date,0,'beginning'); format cal yymmn6.; run;
proc sql;
 create table returns as select r.gvkey,r.year,r.sic2,r.k,r.early,r.cal,r.mdate,r.dabacc,r.dsmooth,r.freq,r.discind,
 r.lev,r.bm,r.stclaim,r.stalt,r.dcap,r.lnsales,r.sigcfo,r.sigroa,r.cfo0,r.roa0,r.dg,r.dgxg,r.ceochair,r.onboard,r.interlock,r.meetings,r.inst,r.mgr,r.bonus,r.exopt,r.audexp,
 m.ret,f.mktrf,f.smb,f.hml,f.rf,f.umd
 from rgrid r left join mret m on r.permno=m.permno and r.cal=m.cal left join factors f on r.cal=f.cal;
quit;
proc sort data=returns nodupkey; by gvkey year early cal; run;
data out.main; set main; run;
data out.returns; set returns; run;
proc sql;
 select count(*) as n_main,count(distinct gvkey) as firms from main;
 select year,count(*) as n, sum(missing(dabacc)) as miss_abacc,sum(missing(dsmooth)) as miss_smooth,sum(missing(freq)) as miss_freq,sum(missing(inst)) as miss_inst,sum(missing(ceochair)) as miss_ceo,sum(missing(meetings)) as miss_meet,sum(missing(mgr)) as miss_mgr,sum(missing(bonus)) as miss_bonus,sum(missing(audexp)) as miss_audexp from panel1 group by year;
 select early,count(*) as n_rows,count(distinct cal) as n_months,sum(missing(ret)) as missing_returns from returns group by early;
 select count(*) as first_file_positions,sum(short_cusip8) as short_cusip8_positions,sum(case when shrout2>0 then 1 else 0 end) as positive_shrout2,sum(case when intck('qtr',rdate,fdate)>0 then 1 else 0 end) as later_quarter_fdate from hselected;
 select count(*) as linked_firm_years,sum(over100) as over100_security_classes,sum(no_denom) as miss_den_classes,sum(denominator_dif) as denominator_dif_security_classes,sum(n_crspden) as crsp_den_security_classes,sum(n_sh1den) as sh1_den_security_classes from inst;
quit;
proc sql;
 create table unitcheck as select e.shrown_excl_opts,e.shrown_excl_opts_pct,b.csho,
 (100*e.shrown_excl_opts/(1000*b.csho))/e.shrown_excl_opts_pct as ratio
 from ex.anncomp e inner join base b on e.gvkey=b.gvkey and e.year=b.year
 where e.year between 1992 and 2000 and e.shrown_excl_opts>0 and e.shrown_excl_opts_pct>0 and b.csho>0;
quit;
proc means data=unitcheck n median p25 p75 maxdec=5; var ratio; title 'Aggregate ExecuComp stock ownership unit check'; run; title;
