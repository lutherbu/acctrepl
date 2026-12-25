options errorabend nodate nonumber msglevel=n;
libname tfn "%sysget(ACCTREPL_SAS_ROOT)/tfn/s34" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

%let qlo=1981*4+1;
%let qhi=2004*4+4;

/* Read the French 48-industry daily VW returns. Values enter in percent. */
filename zff zip "%sysget(ACCTREPL_INPUT_5)" member="48_Industry_Portfolios_Daily.csv";
filename zfo zip "%sysget(ACCTREPL_INPUT_6)" member="48_Industry_Portfolios_Daily.csv";
filename zsic zip "%sysget(ACCTREPL_INPUT_7)" member="Siccodes48.txt";
data ff48p;
  infile zff firstobs=11 dsd dlm=',' truncover lrecl=32767;
  array f[48] f1-f48;
  input ymd :8. f1-f48;
  if missing(ymd) then stop;
  date=input(put(ymd,z8.),yymmdd8.);
  do j=1 to 48;
    if f[j] in (-99.99,-999) then f[j]=.;
  end;
  if date>='01JAN1980'd and date<='31DEC2004'd then output;
  format date date9.;
  drop ymd j;
run;
data ff48o;
  infile zfo firstobs=11 dsd dlm=',' truncover lrecl=32767;
  array o[48] o1-o48;
  input ymd :8. o1-o48;
  if missing(ymd) then stop;
  date=input(put(ymd,z8.),yymmdd8.);
  do j=1 to 48;
    if o[j] in (-99.99,-999) then o[j]=.;
  end;
  if date>='01JAN1980'd and date<='31DEC2004'd then output;
  format date date9.;
  drop ymd j;
run;

data sicrange;
  infile zsic lrecl=32767 truncover;
  length line $512 tok $16;
  retain indno;
  input line $char512.;
  tok=scan(line,1,' ');
  if index(tok,'-') then do;
    slo=input(scan(tok,1,'-'),4.);
    shi=input(scan(tok,2,'-'),4.);
    output;
  end;
  else if not missing(input(tok,best32.)) then indno=input(tok,best32.);
  keep indno slo shi;
run;
data sicmap0;
  set sicrange;
  do sic=slo to shi;
    output;
  end;
  keep sic indno;
run;
proc sql noprint;
  create table sicdup as select sic,count(*) as n from sicmap0
    group by sic having count(*)>1;
  select count(*) into :nsicdup trimmed from sicdup;
  select count(*) into :nranges trimmed from sicrange;
  select count(distinct indno) into :nind trimmed from sicrange;
quit;
data _null_;
  if &nsicdup.>0 or &nranges. ne 598 or &nind. ne 48 then do;
    putlog 'ERROR: SIC48 source has unexpected range count, industry count, or overlapping SIC support.';
    abort cancel;
  end;
run;
proc sort data=sicmap0 out=sicmap;
  by sic;
run;
proc sql noprint;
  select count(*) into :nsic trimmed from sicmap;
quit;
%put NOTE: SIC48 ranges=&nranges. industries=&nind. mapped_codes=&nsic.;

data ff48pc;
  set ff48p;
  if date>='01JAN1981'd and date<='31DEC2004'd;
  full48=(nmiss(of f1-f48)=0);
run;
data ff48oc;
  set ff48o;
  if date>='01JAN1981'd and date<='31DEC2004'd;
  full48=(nmiss(of o1-o48)=0);
run;
proc sql noprint;
  select count(*),count(distinct date),sum(full48) into :nrowp,:ndatep,:nfullp from ff48pc;
  select count(*),count(distinct date),sum(full48) into :nrowo,:ndateo,:nfullo from ff48oc;
quit;
data ffcheck;
  length vintage $8;
  vintage='202609'; rows=&nrowp.; dates=&ndatep.; all_48=&nfullp.; output;
  vintage='202412'; rows=&nrowo.; dates=&ndateo.; all_48=&nfullo.; output;
run;
data _null_;
  set ffcheck;
  if rows ne 6059 or dates ne 6059 or all_48 ne 6059 then do;
    putlog 'ERROR: French 48-industry daily support does not match the pinned 1981-2004 coverage.';
    abort cancel;
  end;
run;
proc print data=ffcheck noobs; run;

/* Quarter-end report universe and date-valid historical CUSIP crosswalk. */
data qdates;
  do qdate=intnx('qtr','01JAN1980'd,0,'end') to '31DEC2005'd by 1;
    if qdate=intnx('qtr',qdate,0,'end') then do;
      qidx=year(qdate)*4+qtr(qdate);
      mindex=year(qdate)*12+qtr(qdate)*3;
      output;
    end;
  end;
  format qdate date9.;
run;
data qdates;
  set qdates;
  if qidx>=1980*4+1 and qidx<=2005*4+4;
run;
data qmap0;
  set crsp.dsenames(keep=permno namedt nameendt ncusip shrcd exchcd siccd hsiccd
    where=(not missing(permno) and not missing(namedt) and namedt<='31DEC2004'd
      and (missing(nameendt) or nameendt>='31DEC1980'd)));
  length cusip8 $8;
  if not missing(ncusip) then cusip8=upcase(substr(strip(ncusip),1,8));
  qlo1=max(namedt,'31DEC1980'd);
  qhi1=ifn(missing(nameendt),'31DEC2004'd,min(nameendt,'31DEC2004'd));
  qdate=intnx('qtr',qlo1,0,'end');
  do while(qdate<=qhi1);
    if qdate>=namedt and qdate<=qhi1 then do;
      qidx=year(qdate)*4+qtr(qdate);
      mindex=year(qdate)*12+qtr(qdate)*3;
      output;
    end;
    qdate=intnx('qtr',qdate,1,'end');
  end;
  format qdate date9.;
  keep qidx qdate mindex permno cusip8 shrcd exchcd siccd hsiccd;
run;
proc sql;
  create table qmap1 as
  select qidx,permno,cusip8,min(qdate) as qdate format=date9.,
         min(mindex) as mindex,min(shrcd) as shrcd,min(exchcd) as exchcd,
         min(siccd) as siccd,min(hsiccd) as hsiccd,
         count(*) as nrow,count(shrcd) as nshr,count(exchcd) as nexch,
         count(distinct shrcd) as nshru,count(distinct exchcd) as nexchu
  from qmap0 where not missing(cusip8)
  group by qidx,permno,cusip8;
  create table qcusipn as
  select qidx,cusip8,count(distinct permno) as nperm from qmap1 group by qidx,cusip8;
  create table qmap as
  select a.qidx,a.qdate,a.mindex,a.permno,a.cusip8,a.shrcd,a.exchcd,a.siccd,a.hsiccd,
         a.nrow,a.nshr,a.nexch,a.nshru,a.nexchu
  from qmap1 a inner join qcusipn b
    on a.qidx=b.qidx and a.cusip8=b.cusip8 and b.nperm=1;
  create table qpermn as
  select qidx,permno,count(distinct cusip8) as ncus from qmap
  group by qidx,permno;
  create table secq as
  select distinct a.qidx,a.qdate,a.mindex,a.permno,a.cusip8,a.shrcd,a.exchcd
  from qmap a inner join qpermn b on a.qidx=b.qidx and a.permno=b.permno and b.ncus=1
  where a.shrcd in (10,11) and a.nshr=a.nrow and a.nexch=a.nrow
    and a.nshru=1 and a.nexchu=1;
  create table qactive1 as
  select q0.qidx,q0.permno,min(q0.qdate) as qdate format=date9.,min(q0.mindex) as mindex,
         min(q0.shrcd) as shrcd,min(q0.exchcd) as exchcd,
         count(*) as nrow,count(q0.shrcd) as nshr,count(q0.exchcd) as nexch,
         count(distinct q0.shrcd) as nshru,count(distinct q0.exchcd) as nexchu
  from qmap0 q0 group by q0.qidx,q0.permno;
  create table qactive as
  select qidx,qdate,mindex,permno,shrcd,exchcd
  from qactive1 where nshr=nrow and nexch=nrow and nshru=1 and nexchu=1
    and shrcd in (10,11);
quit;

/* TFN: first available file date per manager and report date; retain every
   positive position in that file, then collapse duplicate manager-security lines. */
proc sql;
  create table firstf as
  select mgrno,rdate,min(fdate) as fdate format=date9.
  from tfn.s34
  where rdate>='31MAR1981'd and rdate<='31DEC2004'd and not missing(mgrno) and not missing(fdate)
  group by mgrno,rdate;
  create table filers as
  select distinct mgrno,year(rdate)*4+qtr(rdate) as qidx
  from firstf;
  create table filer_n as
  select qidx,count(*) as nstart from filers group by qidx;
  create table hbase as
  select mgrno,rdate,fdate,cusip,shares
  from tfn.s34
  where rdate>='31MAR1981'd and rdate<='31DEC2004'd and shares>0 and not missing(mgrno)
    and not missing(fdate) and not missing(cusip);
  create table hfirst as
  select a.mgrno,a.rdate,a.fdate,a.cusip,a.shares,
         year(a.rdate)*4+qtr(a.rdate) as qidx
  from hbase a inner join firstf b
    on a.mgrno=b.mgrno and a.rdate=b.rdate and a.fdate=b.fdate;
quit;
data hfirst;
  set hfirst;
  length cusip8 $8;
  if lengthn(strip(cusip))>=8 then cusip8=upcase(substr(strip(cusip),1,8));
  if not missing(cusip8);
  keep mgrno qidx cusip8;
run;
proc sort data=hfirst nodupkey out=huniq;
  by mgrno qidx cusip8;
run;
data holdmap;
  length permno 8;
  if _n_=1 then do;
    declare hash hm(dataset:'qmap');
    hm.defineKey('qidx','cusip8');
    hm.defineData('permno');
    hm.defineDone();
  end;
  set huniq;
  permno=.;
  if hm.find()=0 then output;
  keep mgrno qidx permno;
run;
proc sort data=holdmap out=holdmgr;
  by mgrno qidx permno;
run;
proc sql;
  create table holdup as
  select count(*) as n
  from holdmgr h group by h.mgrno,h.qidx,h.permno having count(*)>1;
  create table allhold as
  select qidx,permno,count(*) as nhold from holdmgr group by qidx,permno;
  select count(*) into :nhdup trimmed from holdup;
  select count(*) into :nuniq trimmed from huniq;
  select count(*) into :nlinked trimmed from holdmap;
  select count(*) into :nfil trimmed from firstf;
  select count(*) into :nsec trimmed from secq;
quit;
data holdcheck;
  unique_position_keys=&nuniq.;
  linked_position_keys=&nlinked.;
  manager_quarters=&nfil.;
  security_quarters=&nsec.;
run;
data _null_;
  if &nhdup.>0 then do;
    putlog 'ERROR: Duplicate manager-quarter PERMNO keys after the dated CUSIP map.';
    abort cancel;
  end;
run;
proc print data=holdcheck noobs; run;

/* Cross-sectional time-pair specifications for the three Table 5 breadth changes. */
data pairs;
  length panel 8 pos 8;
  pairid=0;
  do modelq=1982*4+2 to 2004*4+3;
    do pos=1 to 3;
      pairid+1; panel=1; qstart=modelq+pos-3; qend=qstart+1; output;
    end;
  end;
  do modelq=1983*4+1 to 2003*4+4;
    do pos=1 to 3;
      pairid+1; panel=2; qstart=modelq-8+4*(pos-1); qend=qstart+4; output;
    end;
  end;
run;
proc sql;
  create table commonm as
  select p.pairid,p.panel,p.pos,p.modelq,p.qstart,p.qend,f0.mgrno
  from pairs p inner join filers f0 on p.qstart=f0.qidx
  inner join filers f1 on f0.mgrno=f1.mgrno and p.qend=f1.qidx;
  create table commonn as
  select pairid,count(*) as ncommon from commonm group by pairid;
  create table cstart as
  select c.pairid,h.permno,count(*) as nhs
  from commonm c inner join holdmgr h
    on c.mgrno=h.mgrno and c.qstart=h.qidx
  group by c.pairid,h.permno;
  create table cend as
  select c.pairid,h.permno,count(*) as nhe
  from commonm c inner join holdmgr h
    on c.mgrno=h.mgrno and c.qend=h.qidx
  group by c.pairid,h.permno;
  create table pairsec as
  select p.pairid,p.panel,p.pos,p.modelq,p.qstart,p.qend,s0.permno
  from pairs p inner join secq s0 on p.qstart=s0.qidx
  inner join secq s1 on p.qend=s1.qidx and s0.permno=s1.permno;
  create table breadth0 as
  select s.pairid,s.panel,s.pos,s.modelq,s.permno,c.ncommon,
         coalesce(a.nhs,0) as hs,coalesce(b.nhe,0) as he,
         coalesce(a.nhs,0)/c.ncommon as breadths,
         coalesce(b.nhe,0)/c.ncommon as breadthe
  from pairsec s inner join commonn c on s.pairid=c.pairid
  left join cstart a on s.pairid=a.pairid and s.permno=a.permno
  left join cend b on s.pairid=b.pairid and s.permno=b.permno;
  create table breadthall0 as
  select s.pairid,s.permno,
         coalesce(a.nhold,0) as has,
         coalesce(b.nhold,0) as hae,
         x.nstart,
         (coalesce(b.nhold,0)-coalesce(a.nhold,0))/x.nstart as dball
  from pairsec s inner join filer_n x on s.qstart=x.qidx
  left join allhold a on a.qidx=s.qstart and a.permno=s.permno
  left join allhold b on b.qidx=s.qend and b.permno=s.permno;
  create table breadth as
  select s.pairid,s.panel,s.pos,s.modelq,s.permno,
         (s.breadthe-s.breadths) as dbcommon,
         a.dball,s.ncommon,a.nstart
  from breadth0 s inner join breadthall0 a
    on s.pairid=a.pairid and s.permno=a.permno;
  create table pairsec_dup as
  select count(*) as n from pairsec p
  group by p.pairid,p.permno having count(*)>1;
  create table b0_dup as
  select count(*) as n from breadth0 b0
  group by b0.pairid,b0.permno having count(*)>1;
  create table ba_dup as
  select count(*) as n from breadthall0 ba
  group by ba.pairid,ba.permno having count(*)>1;
  create table pairelig as
  select s.pairid,s.permno from pairsec s
  inner join commonn c on s.pairid=c.pairid and c.ncommon>0;
  select count(*) into :ndps trimmed from pairsec_dup;
  select count(*) into :ndb0 trimmed from b0_dup;
  select count(*) into :ndba trimmed from ba_dup;
  select count(*) into :nps trimmed from pairsec;
  select count(*) into :nelig trimmed from pairelig;
  select count(*) into :nb0 trimmed from breadth0;
  select count(*) into :nba trimmed from breadthall0;
  select count(*) into :nbreadth trimmed from breadth;
  select count(*) into :nmissall trimmed from pairsec s
    left join breadthall0 a on s.pairid=a.pairid and s.permno=a.permno
    where missing(a.permno);
  select count(*) into :nmisscommon trimmed from pairelig s
    left join breadth0 b on s.pairid=b.pairid and s.permno=b.permno
    where missing(b.permno);
quit;
data _null_;
  if &ndps.>0 or &ndb0.>0 or &ndba.>0 then do;
    putlog 'ERROR: Duplicate pair and PERMNO key in breadth construction.';
    abort cancel;
  end;
  if &nba. ne &nps. or &nmissall.>0 then do;
    putlog 'ERROR: All-filer breadth side does not match the pair-security skeleton.';
    abort cancel;
  end;
  if &nb0. ne &nelig. or &nmisscommon.>0 or &nbreadth. ne &nelig. then do;
    putlog 'ERROR: Common-filer breadth join cardinality differs from eligible pair-security keys.';
    abort cancel;
  end;
run;
data breadthcheck;
  pair_security_keys=&nps.;
  eligible_common_pair_keys=&nelig.;
  common_breadth_rows=&nbreadth.;
  start_filer_breadth_rows=&nba.;
  missing_all_filer_pairs=&nmissall.;
  missing_common_filer_pairs=&nmisscommon.;
  duplicate_pair_security_tables=&ndps.+&ndb0.+&ndba.;
run;
proc print data=breadthcheck noobs; run;
proc sql;
  create table breadthwide as
  select permno,modelq,
    max(case when panel=1 and pos=1 then dbcommon else . end) as dbqm1,
    max(case when panel=1 and pos=2 then dbcommon else . end) as dbq0,
    max(case when panel=1 and pos=3 then dbcommon else . end) as dbqp1,
    max(case when panel=2 and pos=1 then dbcommon else . end) as dbam1,
    max(case when panel=2 and pos=2 then dbcommon else . end) as dba0,
    max(case when panel=2 and pos=3 then dbcommon else . end) as dbap1,
    max(case when panel=1 and pos=1 then dball else . end) as daqm1,
    max(case when panel=1 and pos=2 then dball else . end) as daq0,
    max(case when panel=1 and pos=3 then dball else . end) as daqp1,
    max(case when panel=2 and pos=1 then dball else . end) as daam1,
    max(case when panel=2 and pos=2 then dball else . end) as daa0,
    max(case when panel=2 and pos=3 then dball else . end) as daap1
  from breadth group by permno,modelq;
quit;

/* Date-effective monthly CRSP name map, matched to each actual MSF date. */
data namemon0;
  set crsp.dsenames(keep=permno namedt nameendt shrcd exchcd siccd
    where=(not missing(permno) and not missing(namedt) and namedt<='31DEC2004'd
      and (missing(nameendt) or nameendt>='31DEC1980'd)));
  mend=ifn(missing(nameendt),'31DEC2004'd,min(nameendt,'31DEC2004'd));
  mlo=max(namedt,'31DEC1980'd);
  mdate=intnx('month',mlo,0,'end');
  do while(mdate<=mend);
    output;
    mdate=intnx('month',mdate,1,'end');
  end;
  format mdate date9.;
  keep permno namedt nameendt shrcd exchcd siccd mdate;
run;
proc sort data=namemon0; by permno mdate; run;
data msf0;
  set crsp.msf(keep=permno date ret prc shrout
    where=(not missing(permno) and date between '01JAN1980'd and '31DEC2004'd));
  mdate=intnx('month',date,0,'end');
  mindex=year(date)*12+month(date);
  me=abs(prc)*shrout;
  format date mdate date9.;
run;
proc sort data=msf0; by permno mdate; run;
data msfdups;
  set msf0;
  by permno mdate;
  if first.mdate and not last.mdate;
  keep permno mdate;
run;
proc sql noprint;
  select count(*) into :ndmsf trimmed from msfdups;
quit;
data _null_;
  if &ndmsf.>0 then do;
    putlog 'ERROR: CRSP.MSF has duplicate PERMNO-month rows before the dated name join.';
    abort cancel;
  end;
run;
data msfjoin;
  merge msf0(in=m) namemon0(in=n);
  by permno mdate;
  if m and n and date>=namedt and date<=ifn(missing(nameendt),'31DEC2004'd,nameendt);
run;
proc sql;
  create table msfcnt as
  select permno,mdate,count(*) as ncand from msfjoin group by permno,mdate;
  create table msfn as
  select a.* from msfjoin a inner join msfcnt b
    on a.permno=b.permno and a.mdate=b.mdate and b.ncand=1;
quit;
proc sort data=msfn; by permno mindex; run;
data mret0;
  set msfn;
  qidx=year(date)*4+qtr(date);
  iscommon=(shrcd in (10,11));
  isnyam=(exchcd in (1,2));
run;
data mprev;
  set mret0(keep=permno mindex me);
  mindex=mindex+1;
  prevme=me;
  keep permno mindex prevme;
run;
proc sort data=mprev; by permno mindex; run;
data mret;
  merge mret0(in=a) mprev;
  by permno mindex;
  if a;
run;
proc sql;
  create table form0 as
  select permno,qidx,mindex,me,shrcd,exchcd,isnyam
  from mret
  where iscommon=1 and qidx between 1981*4+1 and 2004*4+4
    and month(date) in (3,6,9,12) and month(date)=qtr(date)*3 and me>0;
quit;
proc sort data=form0; by qidx; run;
proc univariate data=form0(where=(isnyam=1)) noprint;
  by qidx;
  var me;
  output out=cutoff pctlpts=10 20 30 40 50 60 70 80 90
    pctlpre=c_ pctlname=p10 p20 p30 p40 p50 p60 p70 p80 p90;
run;
proc sql;
  create table form1 as
  select a.*,b.c_p10,b.c_p20,b.c_p30,b.c_p40,b.c_p50,b.c_p60,b.c_p70,b.c_p80,b.c_p90
  from form0 a inner join cutoff b on a.qidx=b.qidx;
quit;
data form;
  set form1;
  if me<=c_p10 then sizebin=0;
  else if me<=c_p20 then sizebin=1;
  else if me<=c_p30 then sizebin=2;
  else if me<=c_p40 then sizebin=3;
  else if me<=c_p50 then sizebin=4;
  else if me<=c_p60 then sizebin=5;
  else if me<=c_p70 then sizebin=6;
  else if me<=c_p80 then sizebin=7;
  else if me<=c_p90 then sizebin=8;
  else sizebin=9;
run;

/* Firm and NYSE/AMEX size-decile returns; 3 and 12 monthly returns compound. */
proc sql;
  create table fwdret as
  select s.permno,s.qidx,s.mindex as fidx,m.mindex,m.ret,m.prevme,
         m.ret as firmret,m.me
  from secq s inner join mret m
    on s.permno=m.permno and m.mindex>s.mindex and m.mindex<=s.mindex+12
  where s.qidx between 1982*4+1 and 2004*4+4;
  create table firmret as
  select permno,qidx,
    sum(case when mindex<=fidx+3 and not missing(ret) and ret>-1 then log(1+ret) else 0 end) as l3,
    sum(case when mindex<=fidx+12 and not missing(ret) and ret>-1 then log(1+ret) else 0 end) as l12,
    sum(case when mindex<=fidx+3 and ret=-1 then 1 else 0 end) as z3,
    sum(case when mindex<=fidx+12 and ret=-1 then 1 else 0 end) as z12,
    count(case when mindex<=fidx+3 and not missing(ret) then ret end) as n3,
    count(case when mindex<=fidx+12 and not missing(ret) then ret end) as n12
  from fwdret group by permno,qidx;
  create table portsec as
  select f.qidx,f.sizebin,f.mindex as fidx,m.mindex,m.ret,m.prevme
  from form f inner join mret m
    on f.permno=m.permno and m.mindex>f.mindex and m.mindex<=f.mindex+12
  where f.exchcd in (1,2) and f.shrcd in (10,11)
    and f.qidx between 1982*4+1 and 2004*4+3 and not missing(m.ret) and m.prevme>0;
  create table portmonth as
  select qidx,sizebin,fidx,mindex,
         sum(ret*prevme)/sum(prevme) as vwret
  from portsec group by qidx,sizebin,fidx,mindex;
  create table bench0 as
  select qidx,sizebin,
    count(case when mindex<=fidx+3 then vwret end) as n3,
    sum(case when mindex<=fidx+3 and vwret>-1 then log(1+vwret) else 0 end) as l3,
    max(case when mindex<=fidx+3 and vwret=-1 then 1 else 0 end) as z3,
    count(case when mindex<=fidx+12 then vwret end) as n12,
    sum(case when mindex<=fidx+12 and vwret>-1 then log(1+vwret) else 0 end) as l12,
    max(case when mindex<=fidx+12 and vwret=-1 then 1 else 0 end) as z12
  from portmonth group by qidx,sizebin;
quit;
data bench;
  set bench0;
  if n3=3 then do; if z3 then br3=-1; else br3=exp(l3)-1; end;
  if n12=12 then do; if z12 then br12=-1; else br12=exp(l12)-1; end;
  keep qidx sizebin br3 br12 n3 n12;
run;
data firmret;
  set firmret;
  if n3=3 then do; if z3 then fr3=-1; else fr3=exp(l3)-1; end;
  if n12=12 then do; if z12 then fr12=-1; else fr12=exp(l12)-1; end;
  keep permno qidx fr3 fr12 n3 n12;
run;

/* Daily excess returns use month-end date-effective SICCD for the primary
   mapping. DSF.HSICCD and the pinned 202412 FF archive are same-sample variants. */
proc sort data=msfn(keep=permno mdate namedt nameendt shrcd exchcd siccd)
          out=monmap;
  by permno mdate;
run;
data dsf0;
  set crsp.dsf(keep=permno date ret hsiccd
    where=(not missing(permno) and date between '01JAN1980'd and '31DEC2004'd));
  mdate=intnx('month',date,0,'end');
  mindex=year(date)*12+month(date);
  format date mdate date9.;
run;
proc sort data=dsf0; by permno mdate date; run;
data dsfdups;
  set dsf0;
  by permno mdate date;
  if first.date and not last.date;
  keep permno date;
run;
proc sql noprint;
  select count(*) into :nddsf trimmed from dsfdups;
quit;
data _null_;
  if &nddsf.>0 then do;
    putlog 'ERROR: CRSP.DSF has duplicate PERMNO-date rows in the risk window.';
    abort cancel;
  end;
run;
data dailyx;
  length sic indno 8 f1-f48 o1-o48 8;
  if _n_=1 then do;
    declare hash hp(dataset:'ff48p'); hp.defineKey('date'); hp.defineData(all:'yes'); hp.defineDone();
    declare hash ho(dataset:'ff48o'); ho.defineKey('date'); ho.defineData(all:'yes'); ho.defineDone();
    declare hash hs(dataset:'sicmap'); hs.defineKey('sic'); hs.defineData('indno'); hs.defineDone();
  end;
  merge dsf0(in=d) monmap(in=m);
  by permno mdate;
  if d and m and not missing(ret);
  rc=hp.find(key:date);
  if rc ne 0 then delete;
  array fp[48] f1-f48;
  array op[48] o1-o48;
  indno=.; sic=siccd;
  if not missing(sic) then rc1=hs.find(key:sic); else rc1=1;
  if rc1=0 then do;
    fr=fp[indno]/100;
    ex1=ret-fr;
    sq1=ex1*ex1;
  end;
  rc=ho.find(key:date);
  if rc=0 and rc1=0 then do;
    oldr=op[indno]/100;
    exold=ret-oldr;
    sqold=exold*exold;
  end;
  indno=.; sic=hsiccd;
  if not missing(sic) then rc2=hs.find(key:sic); else rc2=1;
  if rc2=0 then do;
    hdr=fp[indno]/100;
    exhdr=ret-hdr;
    sqhdr=exhdr*exhdr;
  end;
  keep permno mindex sq1 sqold sqhdr;
run;
proc summary data=dailyx nway noprint;
  class permno mindex;
  var sq1 sqold sqhdr;
  output out=riskmon(drop=_type_ _freq_)
    sum(sq1)=v3 sum(sqold)=vold sum(sqhdr)=vhdr
    n(sq1)=n3 n(sqold)=no n(sqhdr)=nh;
run;
data riskmon;
  set riskmon;
  if n3=0 then v3=.; if no=0 then vold=.; if nh=0 then vhdr=.;
run;
proc sql;
  create table riskraw as
  select a.qidx,a.permno,a.mindex,
    sum(case when r.mindex between a.mindex-2 and a.mindex then r.v3 else . end) as s3,
    count(case when r.mindex between a.mindex-2 and a.mindex then r.v3 end) as n3,
    sum(case when r.mindex between a.mindex-2 and a.mindex then r.vold else . end) as so3,
    count(case when r.mindex between a.mindex-2 and a.mindex then r.vold end) as no3,
    sum(case when r.mindex between a.mindex-2 and a.mindex then r.vhdr else . end) as sh3,
    count(case when r.mindex between a.mindex-2 and a.mindex then r.vhdr end) as nh3,
    sum(case when r.mindex between a.mindex-11 and a.mindex then r.v3 else . end) as s12,
    count(case when r.mindex between a.mindex-11 and a.mindex then r.v3 end) as n12,
    sum(case when r.mindex between a.mindex-11 and a.mindex then r.vold else . end) as so12,
    count(case when r.mindex between a.mindex-11 and a.mindex then r.vold end) as no12,
    sum(case when r.mindex between a.mindex-11 and a.mindex then r.vhdr else . end) as sh12,
    count(case when r.mindex between a.mindex-11 and a.mindex then r.vhdr end) as nh12
  from qactive a left join riskmon r on a.permno=r.permno
    and r.mindex between a.mindex-11 and a.mindex
  where a.qidx between 1981*4+1 and 2004*4+4
  group by a.qidx,a.permno,a.mindex;
quit;
data riskraw;
  set riskraw;
  if n3=3 then risk3=sqrt(s3);
  if no3=3 then risk3o=sqrt(so3);
  if nh3=3 then risk3h=sqrt(sh3);
  if n12=12 then risk12=sqrt(s12);
  if no12=12 then risk12o=sqrt(so12);
  if nh12=12 then risk12h=sqrt(sh12);
run;
proc sql;
  create table riskheld0 as
  select r.*,coalesce(h.nhold,0) as nheld
  from riskraw r left join allhold h
    on r.qidx=h.qidx and r.permno=h.permno;
quit;
proc sort data=riskraw; by qidx; run;
proc rank data=riskraw out=ranka groups=10;
  by qidx;
  var risk3 risk3o risk3h risk12 risk12o risk12h;
  ranks r3 r3o r3h r12 r12o r12h;
run;
proc sort data=riskheld0; by qidx; run;
proc rank data=riskheld0(where=(nheld>0)) out=rankh groups=10;
  by qidx;
  var risk3 risk12;
  ranks rh3 rh12;
run;
data ranka;
  set ranka;
  r3=r3/9-.5; r3o=r3o/9-.5; r3h=r3h/9-.5;
  r12=r12/9-.5; r12o=r12o/9-.5; r12h=r12h/9-.5;
run;
data rankh;
  set rankh;
  rh3=rh3/9-.5; rh12=rh12/9-.5;
  keep qidx permno rh3 rh12;
run;
proc sort data=ranka; by qidx permno; run;
proc sort data=rankh; by qidx permno; run;
data riskrank;
  merge ranka rankh;
  by qidx permno;
run;
proc sql;
  create table riskdup as
  select count(*) as n from riskrank rr
  group by rr.qidx,rr.permno having count(*)>1;
  create table secqdup as
  select count(*) as n from secq sq
  group by sq.qidx,sq.permno having count(*)>1;
  create table bwidedup as
  select count(*) as n from breadthwide bw
  group by bw.modelq,bw.permno having count(*)>1;
  create table formdup as
  select count(*) as n from form f
  group by f.qidx,f.permno having count(*)>1;
  create table firmdup as
  select count(*) as n from firmret fr
  group by fr.qidx,fr.permno having count(*)>1;
  create table benchdup as
  select qidx,sizebin,count(*) as n from bench
  group by qidx,sizebin having count(*)>1;
  select count(*) into :ndr trimmed from riskdup;
  select count(*) into :nds trimmed from secqdup;
  select count(*) into :ndw trimmed from bwidedup;
  select count(*) into :ndf trimmed from formdup;
  select count(*) into :ndfr trimmed from firmdup;
  select count(*) into :ndb trimmed from benchdup;
quit;
data _null_;
  if &ndr.>0 or &nds.>0 or &ndw.>0 or &ndf.>0 or &ndfr.>0 or &ndb.>0 then do;
    putlog 'ERROR: A base-table key is not unique before the model joins.';
    abort cancel;
  end;
run;

/* Form panel observations at t and attach aligned predictors/outcomes. */
proc sql;
  create table base0 as
  select s.permno,s.qidx,s.qdate,s.cusip8,s.exchcd,s.shrcd,
    b.dbqm1,b.dbq0,b.dbqp1,b.dbam1,b.dba0,b.dbap1,
    b.daqm1,b.daq0,b.daqp1,b.daam1,b.daa0,b.daap1,
    r1.r3 as riskq_m1,r0.r3 as riskq_0,rp.r3 as riskq_p1,
    r1.r3o as riskq_m1_old,r0.r3o as riskq_0_old,rp.r3o as riskq_p1_old,
    r1.r3h as riskq_m1_hdr,r0.r3h as riskq_0_hdr,rp.r3h as riskq_p1_hdr,
    r1.rh3 as riskq_m1_held,r0.rh3 as riskq_0_held,rp.rh3 as riskq_p1_held,
    a1.r12 as riska_m1,a0.r12 as riska_0,ap.r12 as riska_p1,
    a1.r12o as riska_m1_old,a0.r12o as riska_0_old,ap.r12o as riska_p1_old,
    a1.r12h as riska_m1_hdr,a0.r12h as riska_0_hdr,ap.r12h as riska_p1_hdr,
    a1.rh12 as riska_m1_held,a0.rh12 as riska_0_held,ap.rh12 as riska_p1_held,
    f.fr3,f.fr12,f.n3 as nret3,f.n12 as nret12,
    z.sizebin,z.br3,z.br12,z.n3 as nbm3,z.n12 as nbm12
  from secq s
  left join breadthwide b on s.permno=b.permno and s.qidx=b.modelq
  left join riskrank r1 on s.permno=r1.permno and s.qidx-1=r1.qidx
  left join riskrank r0 on s.permno=r0.permno and s.qidx=r0.qidx
  left join riskrank rp on s.permno=rp.permno and s.qidx+1=rp.qidx
  left join riskrank a1 on s.permno=a1.permno and s.qidx-4=a1.qidx
  left join riskrank a0 on s.permno=a0.permno and s.qidx=a0.qidx
  left join riskrank ap on s.permno=ap.permno and s.qidx+4=ap.qidx
  left join firmret f on s.permno=f.permno and s.qidx=f.qidx
  left join form g on s.permno=g.permno and s.qidx=g.qidx
  left join bench z on g.qidx=z.qidx and g.sizebin=z.sizebin
  where s.qidx between 1982*4+1 and 2004*4+3;
quit;
proc sql;
  select count(*) into :nbaserows trimmed from base0;
  select count(*) into :nexpectedbase trimmed from secq
    where qidx between 1982*4+1 and 2004*4+3;
  create table basedup as
  select permno,qidx,count(*) as n from base0
  group by permno,qidx having count(*)>1;
  select count(*) into :ndbase trimmed from basedup;
quit;
data _null_;
  if &nbaserows. ne &nexpectedbase. or &ndbase.>0 then do;
    putlog 'ERROR: Base model joins changed the unique security-quarter row count.';
    abort cancel;
  end;
run;
data basecheck;
  expected_security_quarters=&nexpectedbase.;
  base_join_rows=&nbaserows.;
  duplicate_base_keys=&ndbase.;
run;
proc print data=basecheck noobs; run;
data out.reg;
  set base0;
  if not missing(fr3) and not missing(br3) then yq=br3-fr3;
  if not missing(fr12) and not missing(br12) then ya=br12-fr12;
  if qidx>=1982*4+2 and qidx<=2004*4+3 then panel_a=1; else panel_a=0;
  if qidx>=1983*4+1 and qidx<=2003*4+4 then panel_b=1; else panel_b=0;
  keep permno qidx qdate cusip8 exchcd shrcd sizebin panel_a panel_b
    yq ya fr3 fr12 br3 br12 nret3 nret12 nbm3 nbm12
    dbqm1 dbq0 dbqp1 dbam1 dba0 dbap1
    daqm1 daq0 daqp1 daam1 daa0 daap1
    riskq_m1 riskq_0 riskq_p1 riskq_m1_old riskq_0_old riskq_p1_old
    riskq_m1_hdr riskq_0_hdr riskq_p1_hdr riskq_m1_held riskq_0_held riskq_p1_held
    riska_m1 riska_0 riska_p1 riska_m1_old riska_0_old riska_p1_old
    riska_m1_hdr riska_0_hdr riska_p1_hdr riska_m1_held riska_0_held riska_p1_held;
run;
proc sort data=out.reg;
  by permno qidx;
run;
proc sql;
  create table finalcheck as
  select count(*) as rows, count(distinct cats(permno,'-',qidx)) as distinct_keys,
    sum(panel_a) as panel_a_q, sum(panel_b) as panel_b_q,
    sum(case when panel_a=1 and nmiss(yq,dbqm1,dbq0,dbqp1,riskq_0,
      riskq_m1,riskq_p1)=0 then 1 else 0 end) as eligible_a,
    sum(case when panel_b=1 and nmiss(ya,dbam1,dba0,dbap1,riska_0,
      riska_m1,riska_p1)=0 then 1 else 0 end) as eligible_b
  from out.reg;
quit;
proc print data=finalcheck noobs; run;
proc means data=out.reg n nmiss mean std min p25 median p75 max;
  var yq ya dbqm1 dbq0 dbqp1 dbam1 dba0 dbap1 riskq_0 riska_0;
run;
proc freq data=out.reg;
  tables qidx*panel_a qidx*panel_b / list missing;
run;
