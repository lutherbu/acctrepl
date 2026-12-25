options nocenter nonumber nodate mprint mlogic symbolgen;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname out "data";

/* Read the accepted, checksum-bound FF48 member through the runner binding. */
filename ffzip zip "%sysget(ACCTREPL_INPUT_2)" member="Siccodes48.txt";
data ff48;
  length line $512 token $32;
  retain ff_ind;
  infile ffzip lrecl=512 truncover;
  input line $char512.;
  if missing(strip(line)) then delete;
  token=scan(strip(line),1,' ');
  if prxmatch('/^[0-9]{4}-[0-9]{4}$/',strip(token)) then do;
    siclo=input(scan(token,1,'-'),best12.);
    sichi=input(scan(token,2,'-'),best12.);
    output;
  end;
  else do;
    ff_new=input(token,?? best12.);
    if not missing(ff_new) then ff_ind=ff_new;
  end;
  keep ff_ind siclo sichi;
run;
filename ffzip clear;

proc sql noprint;
  select count(*),count(distinct ff_ind)
    into :ff_ranges trimmed,:ff_groups trimmed from ff48;
quit;
%put NOTE: FF48 intervals=&ff_ranges groups=&ff_groups.;
data _null_;
  if &ff_ranges ne 598 or &ff_groups ne 48 then do;
    put 'ERROR: Accepted FF48 member did not parse to the reviewed 598 intervals and 48 groups.';
    abort cancel;
  end;
run;
proc sort data=ff48; by siclo sichi; run;
data _null_;
  set ff48;
  retain prev_hi;
  if _n_>1 and siclo<=prev_hi then do;
    put 'ERROR: FF48 intervals overlap or are not ordered.';
    abort cancel;
  end;
  prev_hi=sichi;
run;

/* Keep the complete 1988-2003 history needed for lags and the lead outcome. */
data raw;
  set comp.funda(keep=gvkey datadate fyear fyr sich curcd sale cogs xsga spi
                      oibdp ib ibc oancf xidoc at ch ivst che ivao dlc dltt
                      ceq pstk mib indfmt consol popsrc datafmt
                 where=(fyear>=1988 and fyear<=2003 and indfmt='INDL'
                        and consol='C' and popsrc='D' and datafmt='STD'));
  if sale>0 then ce=oibdp/sale;
  else ce=.;
  if sale>0 and not missing(cogs) and not missing(xsga) then
    ce_comp=(sale-cogs-xsga)/sale;
  else ce_comp=.;
  if sale>0 and not missing(ibc) and not missing(oancf) then
    acc_i=(ibc-oancf+coalesce(xidoc,0))/sale;
  else acc_i=.;
  if sale>0 and not missing(ib) and not missing(oancf) then
    acc_b=(ib-oancf+coalesce(xidoc,0))/sale;
  else acc_b=.;
  if nmiss(at,ch,ivst,dltt,dlc,ceq,pstk,mib)=0 then
    noa_p=(at-ch-ivst)-(at-dltt-dlc-ceq-pstk-mib);
  else noa_p=.;
  if nmiss(at,che,dltt,dlc,ceq,pstk,mib)=0 then
    noa_che=(at-che)-(at-dltt-dlc-ceq-pstk-mib);
  else noa_che=.;
  if nmiss(at,che,ivao,dltt,dlc,ceq,pstk,mib)=0 then
    noa_lit=(at-che-ivao)-(at-dltt-dlc-ceq-pstk-mib);
  else noa_lit=.;
  if nmiss(at,che,dltt,dlc,ceq)=0 then
    noa_zero=(at-che)-(at-dltt-dlc-ceq-coalesce(pstk,0)-coalesce(mib,0));
  else noa_zero=.;
  if sale>=1 then do;
    if missing(spi) then pctsi=0;
    else pctsi=max(-spi,0)/sale;
  end;
  else pctsi=.;
  if not missing(sich) and sich ne int(sich) then sic=.;
  else sic=sich;
  format datadate date9.;
run;

proc sort data=raw; by gvkey fyear; run;
data _null_;
  set raw;
  by gvkey fyear;
  if not first.fyear then do;
    put 'ERROR: COMP.FUNDA contains repeated GVKEY/fiscal-year keys in the selected population.';
    abort cancel;
  end;
run;

/* This is an exact shifted-key join, not a row-position or SAS LAG queue. */
data lagraw;
  set raw;
  fyear=fyear+1;
  sale_l1=sale; ce_l1=ce; acc_i_l1=acc_i; acc_b_l1=acc_b;
  noa_p_l1=noa_p; noa_che_l1=noa_che; noa_lit_l1=noa_lit;
  noa_zero_l1=noa_zero; fyr_l1=fyr; curcd_l1=curcd;
  keep gvkey fyear sale_l1 ce_l1 acc_i_l1 acc_b_l1 noa_p_l1 noa_che_l1
       noa_lit_l1 noa_zero_l1 fyr_l1 curcd_l1;
run;
proc sort data=lagraw; by gvkey fyear; run;

data basep;
  merge raw(in=cur) lagraw;
  by gvkey fyear;
  if cur;
  if not missing(sale) and not missing(sale_l1) and sale_l1>0 then
    gr=(sale-sale_l1)/sale_l1;
  else gr=.;
  if not missing(ce) and not missing(ce_l1) then dce=ce-ce_l1;
  else dce=.;
  if nmiss(noa_p,noa_p_l1)=0 and (noa_p+noa_p_l1)/2>0 then
    ato_p=sale/((noa_p+noa_p_l1)/2);
  else ato_p=.;
  if nmiss(noa_che,noa_che_l1)=0 and (noa_che+noa_che_l1)/2>0 then
    ato_che=sale/((noa_che+noa_che_l1)/2);
  else ato_che=.;
  if nmiss(noa_lit,noa_lit_l1)=0 and (noa_lit+noa_lit_l1)/2>0 then
    ato_lit=sale/((noa_lit+noa_lit_l1)/2);
  else ato_lit=.;
  if nmiss(noa_zero,noa_zero_l1)=0 and (noa_zero+noa_zero_l1)/2>0 then
    ato_zero=sale/((noa_zero+noa_zero_l1)/2);
  else ato_zero=.;
run;
proc sort data=basep; by gvkey fyear; run;

data lagp;
  set basep;
  fyear=fyear+1;
  ato_p_l1=ato_p; ato_che_l1=ato_che; ato_lit_l1=ato_lit;
  ato_zero_l1=ato_zero; dce_l1=dce;
  keep gvkey fyear ato_p_l1 ato_che_l1 ato_lit_l1 ato_zero_l1 dce_l1;
run;
proc sort data=lagp; by gvkey fyear; run;

data panel0;
  merge basep(in=cur) lagp;
  by gvkey fyear;
  if cur;
run;

/* Map historical SICH at the estimation date. The limited reversal is separate. */
proc sql;
  create table mapped as
  select a.*, b.ff_ind as indcur
  from panel0 as a left join ff48 as b
    on a.sic>=b.siclo and a.sic<=b.sichi;
quit;
data panel;
  set mapped;
  indrev=indcur;
  if sic>=7510 and sic<=7515 then indrev=34;
  else if sic>=4220 and sic<=4229 then indrev=40;
  else if sic=6726 then indrev=.;
run;
proc sort data=panel; by gvkey fyear; run;

/* Define the Table 6 index-year eligibility window on t. Eq. (2) is later
   estimated at y=t+1, so attach the t-1 fiscal-year-end/currency values there. */
data nextp;
  set raw(keep=gvkey fyear fyr curcd);
  fyear=fyear-1;
  fyr_f1=fyr; curcd_f1=curcd;
  keep gvkey fyear fyr_f1 curcd_f1;
run;
proc sort data=nextp; by gvkey fyear; run;
data lag2p;
  set raw(keep=gvkey fyear fyr curcd);
  fyear=fyear+2;
  fyr_l2=fyr; curcd_l2=curcd;
  keep gvkey fyear fyr_l2 curcd_l2;
run;
proc sort data=lag2p; by gvkey fyear; run;
data panel;
  merge panel(in=cur) nextp lag2p;
  by gvkey fyear;
  if cur;
  stable_fyr=(not missing(fyr_l1) and not missing(fyr) and not missing(fyr_f1)
              and fyr_l1=fyr and fyr=fyr_f1);
  stable_curcd=(not missing(curcd_l1) and not missing(curcd) and not missing(curcd_f1)
                and curcd_l1=curcd and curcd=curcd_f1);
  h1_qual=(fyear>=1989 and fyear<=2002 and sale>=1
           and stable_fyr=1 and stable_curcd=1 and not missing(pctsi));
run;
proc sort data=panel; by gvkey fyear; run;
data h1prev;
  set panel(keep=gvkey fyear h1_qual);
  fyear=fyear+1;
  h1_qual_l1=h1_qual;
  keep gvkey fyear h1_qual_l1;
run;
proc sort data=h1prev; by gvkey fyear; run;
data panel;
  merge panel(in=cur) h1prev;
  by gvkey fyear;
  if cur;
run;
proc sort data=panel; by gvkey fyear; run;
data _null_;
  set panel;
  by gvkey fyear;
  if not first.fyear then do;
    put 'ERROR: Temporal or FF48 join changed the unique GVKEY/fiscal-year key.';
    abort cancel;
  end;
run;

/* Source and adjacent-period checks are aggregate only. */
proc sql;
  create table data_source_summary as
  select fyear, count(*) as n_source,
         sum(missing(fyr)) as n_missing_fyr,
         sum(missing(curcd)) as n_missing_curcd,
         sum(missing(sic)) as n_missing_sich,
         sum(not missing(sic) and missing(indcur)) as n_unassigned_sic,
         sum(sale>=1 and not missing(ce) and not missing(ce_comp)
             and abs(ce-ce_comp)>1e-5) as n_ce_component_diff
  from panel group by fyear;
  create table data_adjacent_summary as
  select fyear, count(*) as n_rows,
         sum(not missing(fyr) and not missing(fyr_l1) and fyr=fyr_l1) as n_stable_fyr_prev,
         sum(not missing(curcd) and not missing(curcd_l1) and curcd=curcd_l1) as n_stable_currency_prev,
         sum(not missing(ce) and not missing(ce_l1)) as n_ce_pairs,
         sum(not missing(acc_i) and not missing(acc_i_l1)) as n_accrual_pairs
  from panel group by fyear;
quit;
proc sql;
  create table eq1_coverage as
  select count(*) as n_index_eligible,
         sum(missing(indcur)) as n_missing_industry,
         sum(missing(ce)) as n_missing_ce_target,
         sum(missing(ce_l1)) as n_missing_ce_lag,
         sum(missing(ato_p)) as n_missing_ato,
         sum(missing(acc_i)) as n_missing_accrual_current,
         sum(missing(acc_i_l1)) as n_missing_accrual_lag,
         sum(missing(gr)) as n_missing_sales_growth
  from panel where h1_qual=1;
  create table eq2_coverage as
  select count(*) as n_index_eligible,
         sum(missing(indcur)) as n_missing_industry,
         sum(missing(ce)) as n_missing_ce_target,
         sum(missing(ce_l1)) as n_missing_ce_lag,
         sum(missing(dce_l1)) as n_missing_lagged_change,
         sum(missing(ato_p)) as n_missing_ato_current,
         sum(missing(ato_p_l1)) as n_missing_ato_lag,
         sum(missing(acc_i)) as n_missing_accrual_current,
         sum(missing(acc_i_l1)) as n_missing_accrual_lag,
         sum(missing(gr)) as n_missing_sales_growth
  from panel where h1_qual_l1=1;
quit;
title 'Aggregate complete-case losses among Table 6 eligible index-year support';
proc print data=eq1_coverage noobs; run;
proc print data=eq2_coverage noobs; run;
title;
title 'Selected source, field coverage, and observed adjacent-period support by fiscal year';
proc print data=data_source_summary noobs; run;
proc print data=data_adjacent_summary noobs; run;
title;

/* Run one first-stage equation with annual 1/99 winsorization before cell screen. */
%macro fit1(tag,ato,acc,accl,industry,mincell,outvar);
  data s1_&tag;
    set panel;
    if fyear>=1989 and fyear<=2002 and h1_qual=1 and sale_l1>0;
    ind=&industry;
    dep=ce; x1=ce_l1; x2=&ato; x3=&accl; x4=&acc; x5=gr;
    if not missing(gr) then x6=min(gr,0); else x6=.;
    if nmiss(ind,dep,x1,x2,x3,x4,x5,x6)=0 then output;
    keep gvkey fyear ind dep x1 x2 x3 x4 x5 x6;
  run;
  proc sql noprint;
    select count(*) into :ncomplete1_&tag trimmed from s1_&tag;
  quit;
  %put NOTE: Eq1 &tag complete_support=&&ncomplete1_&tag.;
  proc sort data=s1_&tag; by fyear; run;
  proc univariate data=s1_&tag noprint;
    by fyear; var dep x1 x2 x3 x4 x5 x6;
    output out=c1_&tag pctlpts=1 99
      pctlpre=dep_ x1_ x2_ x3_ x4_ x5_ x6_ pctlname=p1 p99;
  run;
  data w1_&tag;
    merge s1_&tag c1_&tag; by fyear;
    array v[7] dep x1 x2 x3 x4 x5 x6;
    array lo[7] dep_p1 x1_p1 x2_p1 x3_p1 x4_p1 x5_p1 x6_p1;
    array hi[7] dep_p99 x1_p99 x2_p99 x3_p99 x4_p99 x5_p99 x6_p99;
    do j=1 to 7;
      if v[j]<lo[j] then v[j]=lo[j];
      else if v[j]>hi[j] then v[j]=hi[j];
    end;
    drop j dep_p1 dep_p99 x1_p1 x1_p99 x2_p1 x2_p99 x3_p1 x3_p99
         x4_p1 x4_p99 x5_p1 x5_p99 x6_p1 x6_p99;
  run;
  proc sql;
    create table ccell_&tag as
    select fyear,ind,count(*) as celln from w1_&tag group by fyear,ind;
    create table in1_&tag as
    select a.*,b.celln from w1_&tag as a inner join ccell_&tag as b
      on a.fyear=b.fyear and a.ind=b.ind where b.celln>=&mincell;
    select sum(celln),count(*),min(celln),
           sum(celln=&mincell),sum(case when celln=&mincell then celln else 0 end)
      into :n1_&tag trimmed,:k1_&tag trimmed,:mn1_&tag trimmed,
           :b1_&tag trimmed,:bn1_&tag trimmed from ccell_&tag
      where celln>=&mincell;
  quit;
  %put NOTE: Eq1 &tag eligible=&&n1_&tag cells=&&k1_&tag min_cell=&&mn1_&tag boundary_cells=&&b1_&tag boundary_rows=&&bn1_&tag minimum=&mincell.;
  proc sort data=in1_&tag; by fyear ind gvkey; run;
  proc reg data=in1_&tag outest=e1_&tag noprint;
    by fyear ind;
    model dep=x1 x2 x3 x4 x5 x6;
    output out=r1_&tag press=press h=lev r=resid;
  quit;
  data rank1_&tag;
    set e1_&tag;
    where _type_='PARMS';
    rankok=(nmiss(intercept,x1,x2,x3,x4,x5,x6)=0);
    keep fyear ind rankok;
  run;
  proc sort data=r1_&tag; by fyear ind gvkey; run;
  proc sort data=rank1_&tag; by fyear ind; run;
  data u1_&tag;
    merge r1_&tag(in=a) rank1_&tag;
    by fyear ind;
    if a and rankok and not missing(press) and not missing(lev) and lev<1-1e-10;
    &outvar=press;
    keep gvkey fyear &outvar;
  run;
  proc sort data=u1_&tag; by gvkey fyear; run;
  proc sql noprint;
    select count(*) into :np1_&tag trimmed from u1_&tag;
    select count(*) into :nr1_&tag trimmed from rank1_&tag where rankok=0;
  quit;
  %put NOTE: Eq1 &tag PRESS_rows=&&np1_&tag rank_failed_cells=&&nr1_&tag.;
%mend;

/* Equation (1): CE_y on CE_(y-1), ATO_y and accrual/growth terms. */
%fit1(base,ato_p,acc_i,acc_i_l1,indcur,15,ue_core);
%fit1(che,ato_che,acc_i,acc_i_l1,indcur,15,ue_core_che);
%fit1(lit,ato_lit,acc_i,acc_i_l1,indcur,15,ue_core_literal);
%fit1(zero,ato_zero,acc_i,acc_i_l1,indcur,15,ue_core_zero);
%fit1(ib,ato_p,acc_b,acc_b_l1,indcur,15,ue_core_ib);
%fit1(rev,ato_p,acc_i,acc_i_l1,indrev,15,ue_core_rev);
%fit1(m16,ato_p,acc_i,acc_i_l1,indcur,16,ue_core_m16);

/* Verify PRESS algebra and 31 explicit holdout refits on actual primary cells. */
%macro verify1;
  proc sql noprint outobs=1;
    select fyear,ind into :vfy1 trimmed,:vid1 trimmed
      from ccell_base where celln>=31 order by celln desc,fyear,ind;
  quit;
  %if %length(&vfy1)>0 %then %do;
    data vr1;
      set r1_base;
      where fyear=&vfy1 and ind=&vid1;
    run;
    proc sort data=vr1; by gvkey; run;
    data vt1;
      set vr1;
      if _n_<=31;
      hid=_n_;
      keep hid gvkey fyear ind dep x1 x2 x3 x4 x5 x6 press;
    run;
    proc sql;
      create table vtrain1 as
      select t.hid,s.dep,s.x1,s.x2,s.x3,s.x4,s.x5,s.x6
      from in1_base as s inner join vt1 as t
        on s.fyear=t.fyear and s.ind=t.ind and s.gvkey ne t.gvkey;
    quit;
    proc sort data=vtrain1; by hid; run;
    proc reg data=vtrain1 outest=vh1 noprint;
      by hid;
      model dep=x1 x2 x3 x4 x5 x6;
    quit;
    data vc1;
      set vh1;
      where _type_='PARMS';
      b0=intercept; b1=x1; b2=x2; b3=x3; b4=x4; b5=x5; b6=x6;
      keep hid b0 b1 b2 b3 b4 b5 b6;
    run;
    proc sort data=vt1; by hid; run;
    proc sort data=vc1; by hid; run;
    data vcheck1;
      merge vt1 vc1;
      by hid;
      refit=dep-(b0+b1*x1+b2*x2+b3*x3+b4*x4+b5*x5+b6*x6);
      absdiff=abs(refit-press);
    run;
    data _null_;
      set vcheck1 end=eof;
      retain maxd 0 n 0;
      n+1;
      if absdiff>maxd then maxd=absdiff;
      if eof then do;
        put 'NOTE: Eq1 explicit actual-cell refits versus PRESS: ' n= maxd=best32.;
        if n ne 31 or maxd>1e-8 then abort cancel;
      end;
    run;
    data vratio1;
      set r1_base;
      if not missing(press) and not missing(resid) and not missing(lev)
        and lev<1-1e-10 then absdiff=abs(press-resid/(1-lev));
      else delete;
    run;
    data _null_;
      set vratio1 end=eof;
      retain maxd 0 n 0;
      n+1;
      if absdiff>maxd then maxd=absdiff;
      if eof then do;
        put 'NOTE: Eq1 all-row PRESS versus residual/(1-leverage): ' n= maxd=best32.;
        if n=0 or maxd>1e-8 then abort cancel;
      end;
    run;
  %end;
  %else %put NOTE: Eq1 primary had no eligible cell of 31, so the explicit holdout check did not run.;
%mend;
%verify1;

/* Run Equation (2) separately on its actual y=t+1 support years. */
%macro fit2(tag,ato,atol,acc,accl,industry,mincell,outvar);
  data s2_&tag;
    set panel;
    if fyear>=1990 and fyear<=2003 and h1_qual_l1=1 and sale_l1>0;
    ind=&industry;
    dep=ce-ce_l1; x1=ce_l1; x2=dce_l1; x3=&ato-&atol;
    x4=&accl; x5=&acc; x6=gr;
    if not missing(gr) then x7=min(gr,0); else x7=.;
    if nmiss(ind,dep,x1,x2,x3,x4,x5,x6,x7)=0 then output;
    keep gvkey fyear fyr fyr_l1 curcd curcd_l1 ind dep x1 x2 x3 x4 x5 x6 x7;
  run;
  proc sql noprint;
    select count(*) into :ncomplete2_&tag trimmed from s2_&tag;
  quit;
  %put NOTE: Eq2 &tag complete_support=&&ncomplete2_&tag.;
  proc sort data=s2_&tag; by fyear; run;
  proc univariate data=s2_&tag noprint;
    by fyear; var dep x1 x2 x3 x4 x5 x6 x7;
    output out=c2_&tag pctlpts=1 99
      pctlpre=dep_ x1_ x2_ x3_ x4_ x5_ x6_ x7_ pctlname=p1 p99;
  run;
  data w2_&tag;
    merge s2_&tag c2_&tag; by fyear;
    array v[8] dep x1 x2 x3 x4 x5 x6 x7;
    array lo[8] dep_p1 x1_p1 x2_p1 x3_p1 x4_p1 x5_p1 x6_p1 x7_p1;
    array hi[8] dep_p99 x1_p99 x2_p99 x3_p99 x4_p99 x5_p99 x6_p99 x7_p99;
    do j=1 to 8;
      if v[j]<lo[j] then v[j]=lo[j];
      else if v[j]>hi[j] then v[j]=hi[j];
    end;
    drop j dep_p1 dep_p99 x1_p1 x1_p99 x2_p1 x2_p99 x3_p1 x3_p99
         x4_p1 x4_p99 x5_p1 x5_p99 x6_p1 x6_p99 x7_p1 x7_p99;
  run;
  proc sql;
    create table ccell2_&tag as
    select fyear,ind,count(*) as celln from w2_&tag group by fyear,ind;
    create table in2_&tag as
    select a.*,b.celln from w2_&tag as a inner join ccell2_&tag as b
      on a.fyear=b.fyear and a.ind=b.ind where b.celln>=&mincell;
    select sum(celln),count(*),min(celln),
           sum(celln=&mincell),sum(case when celln=&mincell then celln else 0 end)
      into :n2_&tag trimmed,:k2_&tag trimmed,:mn2_&tag trimmed,
           :b2_&tag trimmed,:bn2_&tag trimmed from ccell2_&tag
      where celln>=&mincell;
  quit;
  %put NOTE: Eq2 &tag eligible=&&n2_&tag cells=&&k2_&tag min_cell=&&mn2_&tag boundary_cells=&&b2_&tag boundary_rows=&&bn2_&tag minimum=&mincell.;
  proc sort data=in2_&tag; by fyear ind gvkey; run;
  proc reg data=in2_&tag outest=e2_&tag noprint;
    by fyear ind;
    model dep=x1 x2 x3 x4 x5 x6 x7;
    output out=r2_&tag press=press h=lev r=resid;
  quit;
  data rank2_&tag;
    set e2_&tag;
    where _type_='PARMS';
    rankok=(nmiss(intercept,x1,x2,x3,x4,x5,x6,x7)=0);
    keep fyear ind rankok;
  run;
  proc sort data=r2_&tag; by fyear ind gvkey; run;
  proc sort data=rank2_&tag; by fyear ind; run;
  data u2_&tag;
    merge r2_&tag(in=a) rank2_&tag;
    by fyear ind;
    if a and rankok and not missing(press) and not missing(lev) and lev<1-1e-10;
    &outvar=press;
    keep gvkey fyear &outvar;
  run;
  proc sql noprint;
    select count(*) into :np2_&tag trimmed from u2_&tag;
    select count(*) into :nr2_&tag trimmed from rank2_&tag where rankok=0;
  quit;
  %put NOTE: Eq2 &tag PRESS_rows=&&np2_&tag rank_failed_cells=&&nr2_&tag.;
%mend;

%fit2(base,ato_p,ato_p_l1,acc_i,acc_i_l1,indcur,15,ue_change);
%fit2(che,ato_che,ato_che_l1,acc_i,acc_i_l1,indcur,15,ue_change_che);
%fit2(lit,ato_lit,ato_lit_l1,acc_i,acc_i_l1,indcur,15,ue_change_literal);
%fit2(zero,ato_zero,ato_zero_l1,acc_i,acc_i_l1,indcur,15,ue_change_zero);
%fit2(ib,ato_p,ato_p_l1,acc_b,acc_b_l1,indcur,15,ue_change_ib);
%fit2(rev,ato_p,ato_p_l1,acc_i,acc_i_l1,indrev,15,ue_change_rev);
%fit2(m16,ato_p,ato_p_l1,acc_i,acc_i_l1,indcur,16,ue_change_m16);

%macro verify2;
  proc sql noprint outobs=1;
    select fyear,ind into :vfy2 trimmed,:vid2 trimmed
      from ccell2_base where celln>=31 order by celln desc,fyear,ind;
  quit;
  %if %length(&vfy2)>0 %then %do;
    data vr2;
      set r2_base;
      where fyear=&vfy2 and ind=&vid2;
    run;
    proc sort data=vr2; by gvkey; run;
    data vt2;
      set vr2;
      if _n_<=31;
      hid=_n_;
      keep hid gvkey fyear ind dep x1 x2 x3 x4 x5 x6 x7 press;
    run;
    proc sql;
      create table vtrain2 as
      select t.hid,s.dep,s.x1,s.x2,s.x3,s.x4,s.x5,s.x6,s.x7
      from in2_base as s inner join vt2 as t
        on s.fyear=t.fyear and s.ind=t.ind and s.gvkey ne t.gvkey;
    quit;
    proc sort data=vtrain2; by hid; run;
    proc reg data=vtrain2 outest=vh2 noprint;
      by hid;
      model dep=x1 x2 x3 x4 x5 x6 x7;
    quit;
    data vc2;
      set vh2;
      where _type_='PARMS';
      b0=intercept; b1=x1; b2=x2; b3=x3; b4=x4; b5=x5; b6=x6; b7=x7;
      keep hid b0 b1 b2 b3 b4 b5 b6 b7;
    run;
    proc sort data=vt2; by hid; run;
    proc sort data=vc2; by hid; run;
    data vcheck2;
      merge vt2 vc2;
      by hid;
      refit=dep-(b0+b1*x1+b2*x2+b3*x3+b4*x4+b5*x5+b6*x6+b7*x7);
      absdiff=abs(refit-press);
    run;
    data _null_;
      set vcheck2 end=eof;
      retain maxd 0 n 0;
      n+1;
      if absdiff>maxd then maxd=absdiff;
      if eof then do;
        put 'NOTE: Eq2 explicit actual-cell refits versus PRESS: ' n= maxd=best32.;
        if n ne 31 or maxd>1e-8 then abort cancel;
      end;
    run;
    data vratio2;
      set r2_base;
      if not missing(press) and not missing(resid) and not missing(lev)
        and lev<1-1e-10 then absdiff=abs(press-resid/(1-lev));
      else delete;
    run;
    data _null_;
      set vratio2 end=eof;
      retain maxd 0 n 0;
      n+1;
      if absdiff>maxd then maxd=absdiff;
      if eof then do;
        put 'NOTE: Eq2 all-row PRESS versus residual/(1-leverage): ' n= maxd=best32.;
        if n=0 or maxd>1e-8 then abort cancel;
      end;
    run;
  %end;
  %else %put NOTE: Eq2 primary had no eligible cell of 31, so the explicit holdout check did not run.;
%mend;
%verify2;

/* Move the t+1 residual back to the H1 index year t, retaining t+1 descriptors. */
%macro shift2(tag,outvar);
  data u2s_&tag;
    set u2_&tag;
    fyear=fyear-1;
    keep gvkey fyear &outvar;
  run;
  proc sort data=u2s_&tag; by gvkey fyear; run;
%mend;
%shift2(base,ue_change);
%shift2(che,ue_change_che);
%shift2(lit,ue_change_literal);
%shift2(zero,ue_change_zero);
%shift2(ib,ue_change_ib);
%shift2(rev,ue_change_rev);
%shift2(m16,ue_change_m16);

data out.main;
  merge panel(in=cur)
        u1_base u1_che u1_lit u1_zero u1_ib u1_rev u1_m16
        u2s_base u2s_che u2s_lit u2s_zero u2s_ib u2s_rev u2s_m16;
  by gvkey fyear;
  if cur and fyear>=1989 and fyear<=2002;
  pctsi_raw=pctsi;
  sample_qual=(sale>=1 and stable_fyr=1 and stable_curcd=1 and not missing(pctsi_raw));
  sample_core=(sample_qual=1 and not missing(ue_core));
  sample_change=(sample_qual=1 and not missing(ue_change));
  sample_table6=(sample_qual=1 and not missing(ue_core) and not missing(ue_change));
  label ue_core='Unexpected core earnings (t)'
        ue_change='Unexpected change in core earnings (t+1)'
        pctsi_raw='Income-decreasing special items / sales (t)'
        sample_core='Primary Table 6 level fit sample'
        sample_change='Primary Table 6 change fit sample'
        sample_table6='Common Table 6 fit sample';
  keep gvkey fyear fyr fyr_l1 fyr_f1 curcd curcd_l1 curcd_f1 sale
       pctsi_raw stable_fyr stable_curcd sample_qual sample_core sample_change sample_table6
       ue_core ue_core_che ue_core_literal ue_core_zero ue_core_ib ue_core_rev ue_core_m16
       ue_change ue_change_che ue_change_literal ue_change_zero ue_change_ib ue_change_rev ue_change_m16;
run;
proc sort data=out.main; by gvkey fyear; run;
data _null_;
  set out.main;
  by gvkey fyear;
  if not first.fyear then do;
    put 'ERROR: Final main sample has repeated GVKEY/fiscal-year keys.';
    abort cancel;
  end;
run;

proc sql;
  create table final_annual as
  select fyear, count(*) as n_h1_candidate,
         sum(sale>=1) as n_sales_at_least_1m,
         sum(sale>=1 and stable_fyr=1) as n_sales_stable_fyr,
         sum(sale>=1 and stable_fyr=1 and stable_curcd=1) as n_sales_stable_fyr_curcd,
         sum(sample_qual) as n_stable_sales_si,
         sum(sample_core) as n_ue_core,
         sum(sample_change) as n_ue_change,
         sum(sample_table6) as n_common_table6,
         sum(sample_core=1 and missing(ue_change)) as n_core_without_change,
         sum(sample_change=1 and missing(ue_core)) as n_change_without_core,
         sum(sample_core and not missing(ue_core_che)) as n_ue_che,
         sum(sample_core and not missing(ue_core_literal)) as n_ue_literal,
         sum(sample_core and not missing(ue_core_zero)) as n_ue_zero,
         sum(sample_core and not missing(ue_core_ib)) as n_ue_ib,
         sum(sample_core and not missing(ue_core_rev)) as n_ue_rev,
         sum(sample_core and not missing(ue_core_m16)) as n_ue_min16
  from out.main group by fyear;
quit;
title 'Final H1 coverage by index year after stability and support requirements';
proc print data=final_annual noobs; run;
title;

proc sql noprint;
  select count(*) into :n_final trimmed from out.main;
  select sum(sample_core),sum(sample_change),sum(stable_fyr=0),sum(stable_curcd=0)
    into :n_core trimmed,:n_change trimmed,:n_fyrdrop trimmed,:n_curdrop trimmed
    from out.main;
quit;
%put NOTE: Final rows=&n_final core_sample=&n_core change_sample=&n_change FYR_failed_or_missing=&n_fyrdrop CURCD_failed_or_missing=&n_curdrop.;

