options errorabend nocenter nonumber validvarname=v7;

/* Prepared input variables resolve the four exact registered SAS files. */
%let cf=%sysget(ACCTREPL_INPUT_1);
%let ef=%sysget(ACCTREPL_INPUT_2);
%let mf=%sysget(ACCTREPL_INPUT_3);
%let lf=%sysget(ACCTREPL_INPUT_4);
%let cdir=%substr(&cf,1,%eval(%length(&cf)-15));
%let edir=%substr(&ef,1,%eval(%length(&ef)-17));
%let mdir=%substr(&mf,1,%eval(%length(&mf)-13));
%let ldir=%substr(&lf,1,%eval(%length(&lf)-26));
libname comp "&cdir" access=readonly;
libname exec "&edir" access=readonly;
libname crsp "&mdir" access=readonly;
libname ccm "&ldir" access=readonly;
libname out "data";

proc contents data=comp.funda varnum; run;
proc contents data=exec.anncomp varnum; run;
proc contents data=crsp.msf varnum; run;
proc contents data=ccm.ccmxpf_linktable varnum; run;

data funda0;
    set comp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt
        curcd currtr ib ceq dltt dlc at prcc_f csho sich
        where=(fyear ge 1993 and fyear le 2004));
    if indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
    if missing(gvkey) or missing(fyear) or missing(datadate) then delete;
    if upcase(strip(curcd))='USD' then fxusd=1;
    else if currtr>0 then fxusd=currtr;
    else fxusd=.;
run;

proc sql;
    create table funda_dup as
    select gvkey,fyear,count(*) as nrow
    from funda0 group by gvkey,fyear having count(*)>1;
    create table funda1 as
    select a.* from funda0 as a left join funda_dup as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.gvkey is null;
    select 'FUNDA screened rows',count(*) from funda0;
    select 'FUNDA ambiguous GVKEY-FYEAR keys',count(*) from funda_dup;
    select fyear,upcase(strip(curcd)) as currency,count(*) as rows,
      sum(case when missing(fxusd) then 1 else 0 end) as no_usd_factor
    from funda1 group by fyear,calculated currency order by fyear,calculated currency;
    select fyear,count(*) as rows,
      sum(case when not missing(prcc_f) and prcc_f<0 then 1 else 0 end) as negative_fye_prices,
      sum(case when prcc_f=0 then 1 else 0 end) as zero_fye_prices,
      sum(case when missing(prcc_f) then 1 else 0 end) as missing_fye_prices,
      sum(case when missing(csho) then 1 else 0 end) as missing_yearend_shares
    from funda1 group by fyear order by fyear;
quit;

proc sql;
    create table pair0 as
    select c.gvkey,c.fyear,c.fyr as fyr_t,c.datadate as enddate format=date9.,
      c.ib as ib_t,c.curcd as curcd_t,c.currtr as currtr_t,c.fxusd as fx_t,
      p.datadate as startdate format=date9.,p.fyr as fyr_0,p.curcd as curcd_0,
      p.currtr as currtr_0,p.fxusd as fx_0,p.prcc_f as prcc_f_0,
      p.csho as csho_0,p.ceq as ceq_0,p.dltt as dltt_0,p.dlc as dlc_0,
      p.at as at_0,p.sich as sich_0
    from funda1 as c inner join funda1 as p
      on c.gvkey=p.gvkey and p.fyear=c.fyear-1
    where c.fyear between 1994 and 2004;
    select 'Adjacent fiscal-year Compustat pairs',count(*) from pair0;
quit;

data pair1;
    set pair0;
    nmonths=intck('month',startdate,enddate);
    if nmonths<11 or nmonths>13 then delete;
    if not missing(fx_t) and not missing(ib_t) then ib_usd=ib_t*fx_t;
    if not missing(prcc_f_0) and not missing(csho_0) then mve_local_0=prcc_f_0*csho_0;
    if not missing(mve_local_0) and mve_local_0>0 and not missing(fx_0)
      then mve_0=mve_local_0*fx_0;
    if not missing(mve_0) and mve_0>0 and not missing(ib_usd) then ni=ib_usd/mve_0;
    if not missing(mve_local_0) and mve_local_0>0 and not missing(ceq_0) and ceq_0 ne 0
      then mb_raw=mve_local_0/ceq_0;
    if nmiss(dltt_0,dlc_0,at_0)=0 and at_0>0 then lev_raw=(dltt_0+dlc_0)/at_0;
    if not missing(sich_0) then do;
      lit7370=((sich_0 ge 2833 and sich_0 le 2836) or
        (sich_0 ge 3570 and sich_0 le 3577) or
        (sich_0 ge 3600 and sich_0 le 3674) or
        (sich_0 ge 5200 and sich_0 le 5961) or sich_0=7370);
      lit7374=lit7370 or (sich_0 ge 7370 and sich_0 le 7374);
    end;
run;

data exec0;
    set exec.anncomp(keep=gvkey year execid ceoann salary bonus
        shrown_excl_opts shrown_excl_opts_pct execrankann execrank
        where=(year ge 1993 and year le 2003));
    if not missing(gvkey) and not missing(execid);
run;
proc sql;
    create table exec_dup as
    select gvkey,year,execid,count(*) as nrow from exec0
      group by gvkey,year,execid having count(*)>1;
    create table exec1 as
    select a.* from exec0 as a left join exec_dup as b
      on a.gvkey=b.gvkey and a.year=b.year and a.execid=b.execid
    where b.execid is null;
    create table ceo_own as
    select gvkey,year,count(*) as nceo,max(shrown_excl_opts) as ceo_sh
    from exec1 where strip(ceoann)='CEO' group by gvkey,year;
quit;

proc sort data=exec1(where=(not missing(salary))) out=exec_salary;
    by gvkey year descending salary execid;
run;
data salary5_rows;
    set exec_salary;
    by gvkey year;
    if first.year then salary_rank=0;
    salary_rank+1;
    if salary_rank le 5 then output;
run;
proc sql;
    create table salary5 as
    select gvkey,year,count(*) as n5,
      sum(case when strip(ceoann)='CEO' then 1 else 0 end) as nceo5,
      sum(case when missing(shrown_excl_opts) then 1 else 0 end) as nmiss5,
      sum(shrown_excl_opts) as sh5
    from salary5_rows group by gvkey,year;
    create table bonus5 as
    select gvkey,year,count(*) as n5b,count(distinct execrankann) as nrankb,
      sum(case when strip(ceoann)='CEO' then 1 else 0 end) as nceob,
      sum(case when missing(shrown_excl_opts) then 1 else 0 end) as nmissb,
      sum(shrown_excl_opts) as sh5b
    from exec1 where execrankann ge 1 and execrankann le 5
    group by gvkey,year;
    select year,count(*) as firms,sum(case when nceo=1 then 1 else 0 end) as unique_ceo
      from ceo_own group by year order by year;
    select year,count(*) as firms,sum(case when n5=5 and nceo5=1 and nmiss5=0 then 1 else 0 end)
      as salary_top5_complete from salary5 group by year order by year;
    select year,count(*) as executives,
      sum(case when missing(salary) then 1 else 0 end) as missing_salary
      from exec1 group by year order by year;
    select year,count(*) as salary_groups,
      sum(case when n5=5 and nmiss5>0 then 1 else 0 end) as five_ranked_missing_shares,
      sum(case when n5<5 then 1 else 0 end) as fewer_than_five_ranked
      from salary5 group by year order by year;
quit;

data link0;
    set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype);
    if linktype in ('LC','LU') and linkprim in ('P','C') and not missing(lpermno);
run;
proc sql;
    select 'CCM ordinary missing LINKENDDT',count(*) from link0 where linkenddt=.;
    select 'CCM special .E LINKENDDT',count(*) from link0 where linkenddt=.E;
    select 'CCM missing LINKDT open starts',count(*) from link0 where missing(linkdt);
    create table winlink0 as
    select p.gvkey,p.fyear,p.startdate,p.enddate,p.nmonths,l.lpermno
    from pair1 as p inner join link0 as l
      on p.gvkey=l.gvkey and (missing(l.linkdt) or l.linkdt le p.startdate)
      and (missing(l.linkenddt) or l.linkenddt ge p.enddate);
    create table link_counts as
    select gvkey,fyear,count(distinct lpermno) as nperm,
      count(*) as nlinkrows from winlink0 group by gvkey,fyear;
    create table winlink1 as
    select distinct a.gvkey,a.fyear,a.startdate,a.enddate,a.nmonths,a.lpermno
    from winlink0 as a inner join link_counts as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear where b.nperm=1;
    select fyear,nperm,count(*) as firmyears from link_counts
      group by fyear,nperm order by fyear,nperm;
quit;

data msf0;
    set crsp.msf(keep=permno date ret where=(date ge '01jan1993'd and date le '31dec2005'd));
    if missing(permno) or missing(date) then delete;
run;
proc sql;
    create table msf_dup as
    select permno,date,count(*) as nrow from msf0 group by permno,date having count(*)>1;
    create table msf1 as
    select a.* from msf0 as a left join msf_dup as b
      on a.permno=b.permno and a.date=b.date where b.permno is null;
    create table retmonth as
    select w.gvkey,w.fyear,w.nmonths,w.lpermno,m.date,m.ret
    from winlink1 as w inner join msf1 as m
      on w.lpermno=m.permno and intck('month',w.startdate,m.date) ge 1
      and intck('month',w.startdate,m.date) le w.nmonths;
    select 'CRSP duplicate PERMNO-DATE keys',count(*) from msf_dup;
quit;
proc sort data=retmonth; by gvkey fyear date; run;
data annualret;
    set retmonth;
    by gvkey fyear;
    retain retprod nret nmissret;
    if first.fyear then do; retprod=1; nret=0; nmissret=0; end;
    nret+1;
    if missing(ret) or ret < -1 then nmissret+1;
    else retprod=retprod*(1+ret);
    if last.fyear then do;
      ret_year=.;
      if nret=nmonths and nmissret=0 then ret_year=retprod-1;
      output;
    end;
    keep gvkey fyear nmonths nret nmissret ret_year;
run;

proc sql;
    create table panel0 as
    select p.*,r.ret_year,
      c.nceo,c.ceo_sh,s.n5,s.nceo5,s.nmiss5,s.sh5,
      b.n5b,b.nrankb,b.nceob,b.nmissb,b.sh5b
    from pair1 as p left join annualret as r
      on p.gvkey=r.gvkey and p.fyear=r.fyear
    left join ceo_own as c on p.gvkey=c.gvkey and c.year=p.fyear-1
    left join salary5 as s on p.gvkey=s.gvkey and s.year=p.fyear-1
    left join bonus5 as b on p.gvkey=b.gvkey and b.year=p.fyear-1;
quit;
data panel1;
    set panel0;
    own_denom=csho_0*1000;
    ceo_own_raw=.; top5_own_raw=.; bonus_own_raw=.;
    if nceo=1 and not missing(ceo_sh) and ceo_sh ge 0 and own_denom>0
      then ceo_own_raw=ceo_sh/own_denom;
    if n5=5 and nceo5=1 and nmiss5=0 and not missing(sh5) and sh5 ge 0 and own_denom>0
      then top5_own_raw=sh5/own_denom;
    if n5b=5 and nrankb=5 and nceob=1 and nmissb=0 and not missing(sh5b)
      and sh5b ge 0 and own_denom>0 then bonus_own_raw=sh5b/own_denom;
    if ceo_own_raw<0 or ceo_own_raw>1 then ceo_own_raw=. ;
    if top5_own_raw<0 or top5_own_raw>1 then top5_own_raw=. ;
    if bonus_own_raw<0 or bonus_own_raw>1 then bonus_own_raw=. ;
    if not missing(ret_year) then do;
      ret=ret_year;
      neg=(ret<0);
    end;
run;

data commonbase;
    set panel1;
    if not missing(ceo_own_raw) and not missing(top5_own_raw)
      and not missing(mb_raw) and not missing(lev_raw)
      and not missing(mve_0) and mve_0>0;
    keep gvkey fyear ceo_own_raw top5_own_raw mb_raw lev_raw mve_0;
run;
proc sql;
    select fyear,count(*) as com_rank_n
    from commonbase group by fyear order by fyear;
quit;
proc sort data=commonbase; by fyear; run;
proc rank data=commonbase out=commonrank0 groups=10;
    by fyear; var ceo_own_raw top5_own_raw mb_raw lev_raw mve_0;
    ranks cown_d town_d cmb_d clev_d csize_d;
run;
data commonranks;
    set commonrank0(keep=gvkey fyear cown_d town_d cmb_d clev_d csize_d);
    ceo_own=cown_d/9; t5_own=town_d/9;
    ceo_mb=cmb_d/9; t5_mb=cmb_d/9;
    ceo_lev=clev_d/9; t5_lev=clev_d/9;
    ceo_size=csize_d/9; t5_size=csize_d/9;
    keep gvkey fyear ceo_own ceo_mb ceo_lev ceo_size
         t5_own t5_mb t5_lev t5_size;
run;

data fitbase;
    set panel1;
    if not missing(ceo_own_raw) and not missing(top5_own_raw)
      and not missing(ni) and not missing(ret) and not missing(mb_raw)
      and not missing(lev_raw) and not missing(mve_0) and mve_0>0
      and not missing(lit7370);
    keep gvkey fyear ceo_own_raw top5_own_raw mb_raw lev_raw mve_0;
run;
proc sort data=fitbase; by fyear; run;
proc rank data=fitbase out=fitrank0 groups=10;
    by fyear; var ceo_own_raw top5_own_raw mb_raw lev_raw mve_0;
    ranks fcown_d ftown_d fcmb_d fclev_d fcsize_d;
run;
data fitranks;
    set fitrank0(keep=gvkey fyear fcown_d ftown_d fcmb_d fclev_d fcsize_d);
    ceo_own_fc=fcown_d/9; t5_own_fc=ftown_d/9;
    ceo_mb_fc=fcmb_d/9; t5_mb_fc=fcmb_d/9;
    ceo_lev_fc=fclev_d/9; t5_lev_fc=fclev_d/9;
    ceo_size_fc=fcsize_d/9; t5_size_fc=fcsize_d/9;
    keep gvkey fyear ceo_own_fc ceo_mb_fc ceo_lev_fc ceo_size_fc
         t5_own_fc t5_mb_fc t5_lev_fc t5_size_fc;
run;

data top5common;
    set panel1;
    if not missing(top5_own_raw) and not missing(bonus_own_raw)
      and not missing(ni) and not missing(ret_year) and not missing(mb_raw)
      and not missing(lev_raw) and not missing(mve_0) and mve_0>0
      and not missing(lit7370);
    keep gvkey fyear top5_own_raw bonus_own_raw mb_raw lev_raw mve_0;
run;
proc sort data=top5common; by fyear; run;
proc rank data=top5common out=bonusrank0 groups=10;
    by fyear; var top5_own_raw bonus_own_raw mb_raw lev_raw mve_0;
    ranks tcown_d tbown_d tcmb_d tclev_d tcsize_d;
run;
data bonusranks;
    set bonusrank0(keep=gvkey fyear tcown_d tbown_d tcmb_d tclev_d tcsize_d);
    tc_own=tcown_d/9; tb_own=tbown_d/9;
    tc_mb=tcmb_d/9; tc_lev=tclev_d/9; tc_size=tcsize_d/9;
    keep gvkey fyear tc_own tb_own tc_mb tc_lev tc_size;
run;

proc sort data=panel1; by gvkey fyear; run;
proc sort data=commonranks; by gvkey fyear; run;
proc sort data=fitranks; by gvkey fyear; run;
proc sort data=bonusranks; by gvkey fyear; run;
data out.table2;
    merge panel1 commonranks fitranks bonusranks;
    by gvkey fyear;
    if not missing(sich_0) then do;
      lit=lit7370; lit_alt=lit7374;
    end;
    ceo_ok=(not missing(ni) and not missing(ret) and not missing(ceo_own)
      and not missing(ceo_mb) and not missing(ceo_lev) and not missing(ceo_size)
      and not missing(lit));
    top5_ok=(not missing(ni) and not missing(ret) and not missing(t5_own)
      and not missing(t5_mb) and not missing(t5_lev) and not missing(t5_size)
      and not missing(lit));
    common_ok=(ceo_ok and top5_ok);
    complete_rank_ok=(common_ok and not missing(ceo_own_fc) and not missing(t5_own_fc)
      and not missing(ceo_mb_fc) and not missing(ceo_lev_fc) and not missing(ceo_size_fc));
    top5_common_ok=(not missing(ni) and not missing(ret) and not missing(tc_own)
      and not missing(tb_own) and not missing(tc_mb) and not missing(tc_lev)
      and not missing(tc_size) and not missing(lit));
    if ret ne . then neg=(ret<0);
    ceo_neg_own=neg*ceo_own; ceo_neg_mb=neg*ceo_mb;
    ceo_neg_lev=neg*ceo_lev; ceo_neg_size=neg*ceo_size; ceo_neg_lit=neg*lit;
    ceo_ret_own=ret*ceo_own; ceo_ret_mb=ret*ceo_mb; ceo_ret_lev=ret*ceo_lev;
    ceo_ret_size=ret*ceo_size; ceo_ret_lit=ret*lit; ret_neg=ret*neg;
    ceo_ret_neg_own=ret*neg*ceo_own; ceo_ret_neg_mb=ret*neg*ceo_mb;
    ceo_ret_neg_lev=ret*neg*ceo_lev; ceo_ret_neg_size=ret*neg*ceo_size;
    ceo_ret_neg_lit=ret*neg*lit;
    ceo_neg_lit_alt=neg*lit_alt; ceo_ret_lit_alt=ret*lit_alt;
    ceo_ret_neg_lit_alt=ret*neg*lit_alt;
    t5_neg_own=neg*t5_own; t5_neg_mb=neg*t5_mb;
    t5_neg_lev=neg*t5_lev; t5_neg_size=neg*t5_size; t5_neg_lit=neg*lit;
    t5_ret_own=ret*t5_own; t5_ret_mb=ret*t5_mb; t5_ret_lev=ret*t5_lev;
    t5_ret_size=ret*t5_size; t5_ret_lit=ret*lit;
    t5_ret_neg_own=ret*neg*t5_own; t5_ret_neg_mb=ret*neg*t5_mb;
    t5_ret_neg_lev=ret*neg*t5_lev; t5_ret_neg_size=ret*neg*t5_size;
    t5_ret_neg_lit=ret*neg*lit;
    t5_neg_lit_alt=neg*lit_alt; t5_ret_lit_alt=ret*lit_alt;
    t5_ret_neg_lit_alt=ret*neg*lit_alt;
    tc_neg_own=neg*tc_own; tc_neg_mb=neg*tc_mb; tc_neg_lev=neg*tc_lev;
    tc_neg_size=neg*tc_size; tc_neg_lit=neg*lit;
    tc_ret_own=ret*tc_own; tc_ret_mb=ret*tc_mb; tc_ret_lev=ret*tc_lev;
    tc_ret_size=ret*tc_size; tc_ret_lit=ret*lit;
    tc_ret_neg_own=ret*neg*tc_own; tc_ret_neg_mb=ret*neg*tc_mb;
    tc_ret_neg_lev=ret*neg*tc_lev; tc_ret_neg_size=ret*neg*tc_size;
    tc_ret_neg_lit=ret*neg*lit;
    tb_neg_own=neg*tb_own; tb_neg_mb=neg*tc_mb; tb_neg_lev=neg*tc_lev;
    tb_neg_size=neg*tc_size; tb_neg_lit=neg*lit;
    tb_ret_own=ret*tb_own; tb_ret_mb=ret*tc_mb; tb_ret_lev=ret*tc_lev;
    tb_ret_size=ret*tc_size; tb_ret_lit=ret*lit;
    tb_ret_neg_own=ret*neg*tb_own; tb_ret_neg_mb=ret*neg*tc_mb;
    tb_ret_neg_lev=ret*neg*tc_lev; tb_ret_neg_size=ret*neg*tc_size;
    tb_ret_neg_lit=ret*neg*lit;
    label ni='IB over beginning MVE' ret='Fiscal-year buy-and-hold return'
      neg='NEG' ceo_own='CEO ownership rank' t5_own='TOP5 ownership rank'
      ceo_mb='MB rank' ceo_lev='LEV rank' ceo_size='SIZE rank'
      t5_mb='MB rank' t5_lev='LEV rank' t5_size='SIZE rank'
      lit='LIT SIC 7370' lit_alt='LIT SIC 7370-7374';
run;

proc sort data=out.table2; by gvkey fyear; run;
proc sql;
    select fyear,count(*) as linked_pairs,sum(ceo_ok) as CEO_candidate_N,
      sum(top5_ok) as TOP5_candidate_N,sum(common_ok) as Table1_common_N,
      sum(top5_common_ok) as salary_bonus_common_N
    from out.table2 group by fyear order by fyear;
    select 'Final distinct GVKEY-FYEAR keys',count(*) from out.table2;
    select 'Rows with missing NI',sum(case when missing(ni) then 1 else 0 end),
      'Rows with missing RET',sum(case when missing(ret) then 1 else 0 end)
    from out.table2;
    select 'Rows with invalid CEO ownership ratio',sum(case when nceo=1 and not missing(ceo_sh)
      and own_denom>0 and (ceo_sh/own_denom<0 or ceo_sh/own_denom>1) then 1 else 0 end),
      'Rows with invalid TOP5 salary ratio',sum(case when n5=5 and nceo5=1 and nmiss5=0
      and own_denom>0 and (sh5/own_denom<0 or sh5/own_denom>1) then 1 else 0 end)
    from out.table2;
quit;
proc means data=out.table2 n mean std p10 p50 p90;
    var ni ret ceo_own_raw top5_own_raw bonus_own_raw mve_0 mb_raw lev_raw;
run;
proc export data=out.table2 outfile="data/reg.dta" dbms=dta replace;
run;
