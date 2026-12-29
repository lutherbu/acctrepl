options errorabend nodate nonumber nocenter ls=180 ps=32000 compress=yes;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname stk "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out 'data';

/* attrition: one row per step and year, plus year 0 for the total */
%macro cnt(step, label, ds, where=1);
  proc sql;
    create table _c as
    select &step as step, "&label" as label length=60, year(datadate) as year, count(*) as n
      from &ds where &where group by year(datadate)
    union all
    select &step, "&label", 0, count(*) from &ds where &where;
  quit;
  proc append base=attrition data=_c force; run;
%mend;

/* 1-2. quarterly records, one per gvkey-datadate */
data q0;
  set comp.fundq(keep=gvkey datadate indfmt datafmt consol popsrc curcdq epspxq ajexq prccq
      where=(indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'
             and datadate>='01JAN1961'd and datadate<='31DEC2001'd));
  drop indfmt datafmt consol popsrc;
run;
%cnt(1, FUNDQ records 1962-2001, q0, where=year(datadate)>=1962);

proc sql;
  create table q1 as
  select gvkey, datadate,
         min(epspxq) as epspxq, min(ajexq) as ajexq, min(curcdq) as curcdq length=4,
         min(prccq) as prccq_lo, max(prccq) as prccq_hi,
         (count(distinct epspxq)>1 or count(distinct ajexq)>1 or count(distinct curcdq)>1) as conflict
    from q0 group by gvkey, datadate order by gvkey, datadate;
quit;
%cnt(2, Distinct gvkey-datadate keys, q1, where=year(datadate)>=1962);
%cnt(3, Without conflicting duplicate values, q1, where=(year(datadate)>=1962 and conflict=0));

/* 3-4. preceding quarter and earnings inputs */
data q2;
  set q1(where=(conflict=0));
  by gvkey datadate;
  if prccq_lo=prccq_hi then prccq=prccq_lo; else prccq=.;
  pd=lag(datadate); ajex_l=lag(ajexq); prccq_l=lag(prccq);
  if first.gvkey then do; pd=.; ajex_l=.; prccq_l=.; end;
  format pd yymmddn8.;
  if year(datadate)>=1962;
  drop prccq prccq_lo prccq_hi conflict;
run;
data q3; set q2; if pd ne . then if intck('month',pd,datadate)=3; if pd ne .; run;
%cnt(4, Preceding record exactly three months earlier, q3);
data q4; set q3; if epspxq ne .; run;
%cnt(5, Nonmissing EPSPXQ, q4);
data q5; set q4; if ajexq>0 and ajex_l>0; run;
%cnt(6, Positive split factor in both quarters, q5);
data q6; set q5; if curcdq='USD'; run;
%cnt(7, USD reporting currency, q6);

/* 5. link */
data lk;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype usedflag);
  if usedflag=1 and linkprim in ('P','C') and linktype in ('LC','LU') and lpermno ne .;
  if linkdt=.B then linkdt=-100000;
  if linkenddt in (.E, .) then linkenddt=100000;
  keep gvkey lpermno linkdt linkenddt;
run;
proc sql;
  create table m as
  select distinct a.gvkey, a.datadate, l.lpermno as permno
    from q6 as a inner join lk as l
      on a.gvkey=l.gvkey and l.linkdt<=a.datadate and a.datadate<=l.linkenddt;
  create table m1 as
  select gvkey, datadate, min(permno) as permno from m
   group by gvkey, datadate having count(*)=1;
  create table q7 as
  select a.*, b.permno from q6 as a inner join m1 as b
      on a.gvkey=b.gvkey and a.datadate=b.datadate;
  create table q8 as
  select a.* from q7 as a
   where exists (select 1 from lk as l where l.gvkey=a.gvkey and l.lpermno=a.permno
                   and l.linkdt<=a.pd and a.pd<=l.linkenddt)
   order by permno, datadate;
  title 'Check: permno-datadate used by more than one gvkey';
  select count(*) as dup from (select permno, datadate from q8 group by permno, datadate having count(*)>1);
quit;
%cnt(8, One CRSP PERMNO linked at quarter end, q7);
%cnt(9, Same PERMNO linked at preceding quarter end, q8);

/* 6-9 and 11. price, return window and DOM from one pass of the daily file */
data cal;
  set stk.dsi(keep=date where=(date>='01JAN1961'd and date<='31DEC2001'd));
run;
proc sort data=cal nodupkey; by date; run;

data daily / view=daily;
  set stk.dsf(keep=permno date prc ret where=(date>='01JAN1961'd and date<='31DEC2001'd));
run;

data w;
  length date 8;
  if _n_=1 then do;
    /* session number of each calendar date, and last session on or before it */
    array sess{0:16000} _temporary_;   /* session number if the date is a session */
    array lsess{0:16000} _temporary_;  /* last session on or before the date */
    array sdate{0:11000} _temporary_;  /* date of a session number */
    do until(endc);
      set cal end=endc;
      ns+1;
      sess{date}=ns; sdate{ns}=date;
    end;
    prev=.;
    do d=0 to 16000;
      if sess{d} ne . then prev=sess{d};
      lsess{d}=prev;
    end;
  end;
  array has{0:11000} _temporary_;
  array rr{0:11000} _temporary_;
  array pp{0:11000} _temporary_;
  call missing(of has{*}, of rr{*}, of pp{*});

  /* daily rows of one PERMNO come first, then its firm-quarters */
  do until(last.permno);
    set daily(in=isd) q8(in=isq);
    by permno;
    if isd then do;
      s=sess{date};
      if s ne . then do;
        has{s}=1; pp{s}=prc;
        if ret>=-1 then rr{s}=ret;
      end;
    end;
    else do;
      s0=lsess{pd}; s1=lsess{datadate};
      price=.; nsess=0; nrow=0; nvalid=0; lastok=0;
      over=0; ret_q=.; dom10=.; dom5=.; dom1=.; dom10s=.; dom5s=.; dom1s=.; dom10x=.; dom5x=.; dom1x=.;
      if s0 ne . then do;
        if pd-sdate{s0}<=7 and pp{s0} ne . and pp{s0} ne 0 then price=abs(pp{s0});
      end;
      if s0 ne . and s1 ne . then do;
        nsess=s1-s0;
        do k=s0+1 to s1;
          if has{k}=1 then nrow+1;
          if rr{k} ne . then nvalid+1;
        end;
        if nsess>0 then lastok=(rr{s1} ne .);
      end;
      full=(nsess>0 and nrow=nsess);
      if full and lastok then do;
        gross=1;
        do k=s0+1 to s1;
          if rr{k} ne . then gross=gross*(1+rr{k});
        end;
        ret_q=gross-1;
        /* RET is stored with about single precision: exactly offsetting days leave residues near 1e-9 */
        if abs(ret_q)<1e-6 then ret_q=0;
        array ilen{3} _temporary_ (10 5 1);
        array dm{3} dom10 dom5 dom1;          /* primary: compounded */
        array ds{3} dom10s dom5s dom1s;       /* V2: arithmetic sums */
        array dx{3} dom10x dom5x dom1x;       /* V3: short last block dropped */
        do j=1 to 3;
          len=ilen{j};
          up=1; dn=1; sup=0; sdn=0; xup=1; xdn=1; xall=1; nfull=0;
          g=1; cnt=0;
          do k=s0+1 to s1;
            if rr{k} ne . then g=g*(1+rr{k});
            cnt+1;
            if cnt=len or k=s1 then do;
              rb=g-1; if abs(rb)<1e-6 then rb=0;
              if rb>0 then do; up=up*(1+rb); sup=sup+rb; end;
              else if rb<0 then do; dn=dn*(1+rb); sdn=sdn+rb; end;
              if cnt=len then do;
                nfull+1; xall=xall*(1+rb);
                if rb>0 then xup=xup*(1+rb);
                else if rb<0 then xdn=xdn*(1+rb);
              end;
              g=1; cnt=0;
            end;
          end;
          den=max(abs(up-1), abs(dn-1));
          if den>0 then do; over=max(over, abs(ret_q)/den); dm{j}=min(1, round(abs(ret_q)/den, 1e-10)); end;
          den=max(abs(sup), abs(sdn));
          if den>0 then ds{j}=min(1, round(abs(sup+sdn)/den, 1e-10));
          den=max(abs(xup-1), abs(xdn-1));
          xr=xall-1; if abs(xr)<1e-6 then xr=0;
          if nfull>0 and den>0 then dx{j}=min(1, round(abs(xr)/den, 1e-10));
        end;
      end;
      output;
    end;
  end;
  keep gvkey datadate pd permno epspxq ajexq ajex_l prccq_l price nsess nrow nvalid full lastok
       over ret_q dom10 dom5 dom1 dom10s dom5s dom1s dom10x dom5x dom1x;
run;

data w;
  set w;
  y=.; y_v1=.;
  if price>0 then y=epspxq*ajex_l/ajexq/price;
  if prccq_l>0 then y_v1=epspxq*ajex_l/ajexq/prccq_l;
  win=(full=1 and lastok=1);
  allvalid=(win=1 and nvalid=nsess);
  year=year(datadate);
  yq=year*10+qtr(datadate);
run;

%cnt(10, Price on last session before preceding quarter end, w, where=y ne .);
%cnt(11, CRSP record on every session of the quarter, w, where=(y ne . and full=1));
%cnt(12, Valid return on last session (rows with y and Return), w, where=(y ne . and win=1));

title 'Check: DOM ratio before the cap at 1, and quarters with zero return';
proc sql;
  select max(over) as max_ratio format=best16., sum(over>1.000001) as ratio_above_1,
         sum(win=1 and ret_q=0) as zero_return_rows, sum(win=1 and dom10=. ) as dom10_missing,
         sum(win=1 and dom1=.) as dom1_missing from w;
quit;

/* 10. trimming: each population gets its own cutoffs */
%macro trim(flag, dep, pop, by);
  data _p; set w(keep=gvkey datadate &by ret_q &dep win allvalid);
    if &pop;
  run;
  proc sort data=_p; by &by; run;
  proc univariate data=_p noprint pctldef=5;
    by &by;
    var &dep ret_q;
    output out=_cut pctlpts=1 99 pctlpre=d_ r_;
  run;
  data _k; merge _p _cut; by &by;
    if &dep<d_1 or &dep>d_99 or ret_q<r_1 or ret_q>r_99 then delete;
    keep gvkey datadate;
  run;
  proc sort data=_k; by gvkey datadate; run;
  proc sort data=w; by gvkey datadate; run;
  data w; merge w _k(in=k); by gvkey datadate; &flag=k; run;
%mend;
%trim(t_main, y,    %str(y ne . and win=1),         year);
%trim(t_v1,   y_v1, %str(y_v1 ne . and win=1),      year);
%trim(t_v4,   y,    %str(y ne . and win=1),         yq);
%trim(t_v6,   y,    %str(y ne . and allvalid=1),    year);

/* 12. DOM required for all three interval lengths */
data w;
  set w;
  has_dom=(dom10 ne . and dom5 ne . and dom1 ne .);
  s_main=(t_main=1 and has_dom=1);
  s_v1=(t_v1=1 and has_dom=1);
  s_v2=(t_main=1 and dom10s ne . and dom5s ne . and dom1s ne .);
  s_v3=(t_main=1 and dom10x ne . and dom5x ne . and dom1x ne .);
  s_v4=(t_v4=1 and has_dom=1);
  s_v6=(t_v6=1 and has_dom=1);
run;
%cnt(13, After 1 percent trim by year (rows with y and Return), w, where=t_main=1);
%cnt(14, DOM for all three interval lengths (primary sample), w, where=s_main=1);
%cnt(101, V1 rows with PRCCQ price and complete window, w, where=(y_v1 ne . and win=1));
%cnt(102, V1 sample, w, where=s_v1=1);
%cnt(103, V2 sample, w, where=s_v2=1);
%cnt(104, V3 sample, w, where=s_v3=1);
%cnt(105, V4 sample, w, where=s_v4=1);
%cnt(106, V6 rows with every return valid, w, where=(y ne . and allvalid=1));
%cnt(107, V6 sample, w, where=s_v6=1);

/* 13. portfolios: 1 = highest DOM */
%macro port(flag, v10, v5, v1, p10, p5, p1, by=);
  %if &by ne %then %do; proc sort data=w; by &by; run; %end;
  proc rank data=w(where=(&flag=1)) out=_r(keep=gvkey datadate &p10 &p5 &p1)
            groups=3 descending ties=mean;
    %if &by ne %then %do; by &by; %end;
    var &v10 &v5 &v1;
    ranks &p10 &p5 &p1;
  run;
  proc sort data=_r; by gvkey datadate; run;
  proc sort data=w; by gvkey datadate; run;
  data w; merge w _r; by gvkey datadate;
    if &p10 ne . then &p10=&p10+1;
    if &p5 ne . then &p5=&p5+1;
    if &p1 ne . then &p1=&p1+1;
  run;
%mend;
%port(s_main, dom10,  dom5,  dom1,  p10,   p5,   p1);
%port(s_v1,   dom10,  dom5,  dom1,  p10v1, p5v1, p1v1);
%port(s_v2,   dom10s, dom5s, dom1s, p10v2, p5v2, p1v2);
%port(s_v3,   dom10x, dom5x, dom1x, p10v3, p5v3, p1v3);
%port(s_v4,   dom10,  dom5,  dom1,  p10v4, p5v4, p1v4);
%port(s_main, dom10,  dom5,  dom1,  p10v5, p5v5, p1v5, by=yq);
%port(s_v6,   dom10,  dom5,  dom1,  p10v6, p5v6, p1v6);

data out.reg;
  set w;
  if s_main or s_v1 or s_v2 or s_v3 or s_v4 or s_v6;
  dum=(ret_q<0);
  dumret=dum*ret_q;
  label y='EPS(q) / Price(q-1)' y_v1='EPS(q) / PRCCQ(q-1)' ret_q='Return' dum='DUM'
        dumret='DUM x Return' dom10='DOM, 10-day intervals' dom5='DOM, 5-day intervals'
        dom1='DOM, 1-day intervals';
  keep gvkey datadate year yq permno y y_v1 ret_q dum dumret
       dom10 dom5 dom1 dom10s dom5s dom1s dom10x dom5x dom1x
       s_main s_v1 s_v2 s_v3 s_v4 s_v6
       p10 p5 p1 p10v1 p5v1 p1v1 p10v2 p5v2 p1v2 p10v3 p5v3 p1v3
       p10v4 p5v4 p1v4 p10v5 p5v5 p1v5 p10v6 p5v6 p1v6 nsess nvalid;
run;

/* checks */
title 'Check: unique keys in the analysis file';
proc sql;
  select count(*) as rows, count(distinct catx('|',gvkey,put(datadate,yymmddn8.))) as keys,
         sum(s_main) as main, min(datadate) as first format=yymmdd10., max(datadate) as last format=yymmdd10.
    from out.reg;
quit;
title 'Check: distributions in the primary sample';
proc means data=out.reg(where=(s_main=1)) n mean std min p1 p50 p99 max maxdec=6;
  var y ret_q dom10 dom5 dom1 nsess nvalid;
run;
title 'Check: group sizes and DOM range by portfolio';
%macro grp(p, d);
  proc means data=out.reg(where=(s_main=1)) n min mean max maxdec=6 nway;
    class &p; var &d;
  run;
%mend;
%grp(p10, dom10); %grp(p5, dom5); %grp(p1, dom1);

title 'Attrition by step (all years)';
proc sort data=attrition; by step year; run;
proc print data=attrition(where=(year=0)) noobs; var step label n; run;
proc sort data=attrition out=_a; by year step; run;
proc transpose data=_a(where=(year>0)) out=wide prefix=s;
  by year; id step; var n;
run;
title 'Attrition by year (column = step number)';
proc print data=wide(drop=_name_) noobs; run;
proc export data=attrition outfile='tables/attrition.csv' dbms=csv replace; run;
