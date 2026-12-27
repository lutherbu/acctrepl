options errorabend nodate nonumber nocenter linesize=190 pagesize=100;
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
%put NOTE: INPUT1=%sysget(ACCTREPL_INPUT_1);
%put NOTE: INPUT2=%sysget(ACCTREPL_INPUT_2);
%put NOTE: INPUT3=%sysget(ACCTREPL_INPUT_3);
%put NOTE: INPUT4=%sysget(ACCTREPL_INPUT_4);
%put NOTE: INPUT5=%sysget(ACCTREPL_INPUT_5);
libname co "&sasroot/comp/d_na" access=readonly;
libname ib "&sasroot/ibes" access=readonly;
libname wr "&sasroot/wrdsapps/linking/iclink" access=readonly;
libname cm "&sasroot/crsp/a_ccm" access=readonly;
libname out "data";
data _null_;
 length expected actual $512;
 expected=cats("&sasroot","/comp/d_na/funda.sas7bdat");
 actual=sysget("ACCTREPL_INPUT_1");
 if strip(actual) ne strip(expected) then do; put "ERROR: INPUT1 path mismatch"; abort cancel; end;
 expected=cats("&sasroot","/ibes/statsum_epsus.sas7bdat");
 actual=sysget("ACCTREPL_INPUT_2");
 if strip(actual) ne strip(expected) then do; put "ERROR: INPUT2 path mismatch"; abort cancel; end;
 expected=cats("&sasroot","/ibes/statsumu_epsus.sas7bdat");
 actual=sysget("ACCTREPL_INPUT_3");
 if strip(actual) ne strip(expected) then do; put "ERROR: INPUT3 path mismatch"; abort cancel; end;
 expected=cats("&sasroot","/wrdsapps/linking/iclink/ibcrsphist.sas7bdat");
 actual=sysget("ACCTREPL_INPUT_4");
 if strip(actual) ne strip(expected) then do; put "ERROR: INPUT4 path mismatch"; abort cancel; end;
 expected=cats("&sasroot","/crsp/a_ccm/ccmxpf_linktable.sas7bdat");
 actual=sysget("ACCTREPL_INPUT_5");
 if strip(actual) ne strip(expected) then do; put "ERROR: INPUT5 path mismatch"; abort cancel; end;
 put "NOTE: All five assigned input paths match their declared local files.";
run;

/* FPI=2 is next-December EPS1; derive EPS2 from EPS1 and same-date LTG. */
data work.eps1raw;
 set ib.statsumu_epsus(keep=ticker statpers fpedats fpi fiscalp measure estflag
     curcode medest meanest numest usfirm
     where=(ticker ne ' ' and measure='EPS' and usfirm=1 and estflag='P'
       and curcode='USD' and month(statpers)=12
       and statpers between '01dec1981'd and '31dec1999'd
       and fpi='2' and fiscalp='ANN' and numest>0 and not missing(medest)
       and fpedats=mdy(12,31,year(statpers)+1)));
 yr=year(statpers);
 keep ticker statpers yr fpedats medest meanest numest;
 format statpers fpedats yymmdd10.;
run;
data work.ltgraw;
 set ib.statsumu_epsus(keep=ticker statpers fpi fiscalp measure estflag
     curcode medest meanest numest usfirm
     where=(ticker ne ' ' and measure='EPS' and usfirm=1 and estflag='P'
       and curcode='USD' and month(statpers)=12
       and statpers between '01dec1981'd and '31dec1999'd
       and fpi='0' and fiscalp='LTG' and numest>0 and not missing(medest)));
 yr=year(statpers);
 keep ticker statpers yr medest meanest numest;
run;
proc sql;
 create table work.eps1 as
 select ticker,statpers,yr,min(medest) as eps1_med,
        min(meanest) as eps1_mean,min(numest) as n_eps1,count(*) as n2
 from work.eps1raw group by ticker,statpers,yr;
 create table work.ltg as
 select ticker,statpers,yr,min(medest) as ltg_med,
        min(meanest) as ltg_mean,min(numest) as n_ltg,count(*) as ng
 from work.ltgraw group by ticker,statpers,yr;
 create table work.eps1a_raw as
 select ticker,statpers,min(medest) as eps1_adj,count(*) as na2
 from ib.statsum_epsus(keep=ticker statpers fpedats fpi fiscalp measure estflag
      curcode medest numest usfirm
      where=(ticker ne ' ' and measure='EPS' and usfirm=1 and estflag='P'
       and curcode='USD' and month(statpers)=12
       and statpers between '01dec1981'd and '31dec1999'd
       and fpi='2' and fiscalp='ANN' and numest>0 and not missing(medest)
       and fpedats=mdy(12,31,year(statpers)+1)))
 group by ticker,statpers;
 create table work.ltg_a_raw as
 select ticker,statpers,min(medest) as ltg_adj,count(*) as nag
 from ib.statsum_epsus(keep=ticker statpers fpi fiscalp measure estflag
      curcode medest numest usfirm
      where=(ticker ne ' ' and measure='EPS' and usfirm=1 and estflag='P'
       and curcode='USD' and month(statpers)=12
       and statpers between '01dec1981'd and '31dec1999'd
       and fpi='0' and fiscalp='LTG' and numest>0 and not missing(medest)))
 group by ticker,statpers;
 create table work.pairs as
 select e.*,l.ltg_med,l.ltg_mean,l.n_ltg,l.ng,a.eps1_adj,a.na2,
        g.ltg_adj,g.nag
 from work.eps1 e inner join work.ltg l
   on e.ticker=l.ticker and e.statpers=l.statpers
 left join work.eps1a_raw a on e.ticker=a.ticker and e.statpers=a.statpers
 left join work.ltg_a_raw g on e.ticker=g.ticker and e.statpers=g.statpers
 where e.n2=1 and l.ng=1;
quit;
proc sql;
 select yr,count(distinct statpers) as december_dates,
        min(statpers) as first_date format=yymmdd10.,
        max(statpers) as last_date format=yymmdd10.,
        sum(eps1_med<0) as negative_eps1,sum(eps1_med=0) as zero_eps1,
        sum(ltg_med<=0) as nonpositive_ltg,count(*) as exact_fpi2_ltg_pairs
 from work.pairs group by yr;
 select yr,count(*) as rows,sum(na2=1 and nag=1) as adjusted_pair_rows,
        sum(na2>1 or nag>1) as adjusted_duplicate_rows
 from work.pairs group by yr;
quit;

proc sql;
 create table work.permmap as
 select p.ticker,p.statpers,count(distinct h.permno) as nperm,
        min(h.permno) as permno
 from work.pairs p left join wr.ibcrsphist h
   on p.ticker=h.ticker and h.score in (0,1)
   and (missing(h.sdate) or h.sdate<=p.statpers)
   and (missing(h.edate) or h.edate>=intnx('month',p.statpers,0,'end'))
 group by p.ticker,p.statpers;
 create table work.gvmap as
 select p.ticker,p.statpers,count(distinct c.gvkey) as ngv,
        min(c.gvkey) as gvkey
 from work.permmap p left join cm.ccmxpf_linktable c
   on p.nperm=1 and p.permno=c.lpermno
   and c.linktype in ('LC','LU') and c.linkprim in ('P','C')
   and (c.linkdt=.B or c.linkdt<=p.statpers)
   and (c.linkenddt=.E or c.linkenddt>=p.statpers)
 group by p.ticker,p.statpers;
quit;
proc sql;
 select p.yr,count(*) as exact_fpi2_ltg_pairs,
        sum(m.nperm=1) as unique_ibcrsp_links,
        sum(m.nperm=0) as missing_ibcrsp_links,
        sum(m.nperm>1) as ambiguous_ibcrsp_links
 from work.pairs p left join work.permmap m
 on p.ticker=m.ticker and p.statpers=m.statpers
 group by p.yr;
 select p.yr,count(*) as exact_fpi2_ltg_pairs,
        sum(m.nperm=1) as unique_ibcrsp_links,
        sum(g.ngv=1) as unique_ccm_gvkeys,
        sum(g.ngv=0) as missing_ccm_gvkeys,
        sum(g.ngv>1) as ambiguous_ccm_gvkeys
 from work.pairs p left join work.permmap m
 on p.ticker=m.ticker and p.statpers=m.statpers
 left join work.gvmap g on p.ticker=g.ticker and p.statpers=g.statpers
 group by p.yr;
quit;

data work.comp0;
 set co.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt fic fyr curcd
       prcc_f csho dvc dvt dvpsx_f ajex
       where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
         and fic='USA' and fyr=12 and datadate between '01dec1981'd and '31dec1999'd));
 if not missing(gvkey) and month(datadate)=12;
 yr=year(datadate);
run;
proc sql;
 create table work.compmax as
 select gvkey,yr,max(datadate) as datadate format=yymmdd10.
 from work.comp0 group by gvkey,yr;
 create table work.compmaxrows as
 select a.* from work.comp0 a inner join work.compmax b
 on a.gvkey=b.gvkey and a.yr=b.yr and a.datadate=b.datadate;
 create table work.compcnt as
 select gvkey,yr,datadate,count(*) as ncomp
 from work.compmaxrows group by gvkey,yr,datadate;
 create table work.comp as
 select a.* from work.compmaxrows a inner join work.compcnt b
 on a.gvkey=b.gvkey and a.yr=b.yr and a.datadate=b.datadate
 where b.ncomp=1;
 create table work.joined as
 select p.*,m.permno,m.nperm,g.gvkey,g.ngv,
        c.datadate as comp_date,c.curcd as comp_currency,c.prcc_f as price,
        c.dvpsx_f,c.dvc,c.csho,c.ajex,c.fyear
 from work.pairs p
 left join work.permmap m on p.ticker=m.ticker and p.statpers=m.statpers
 left join work.gvmap g on p.ticker=g.ticker and p.statpers=g.statpers
 left join work.comp c on g.gvkey=c.gvkey and p.yr=c.yr
 where m.nperm=1 and g.ngv=1;
quit;

data work.accounted0;
 set work.joined;
 if not missing(dvpsx_f) then do; dps0=dvpsx_f; dps_source=1; end;
 else if not missing(dvc) and dvc=0 and csho>0 then do; dps0=0; dps_source=2; end;
 else if not missing(dvc) and dvc>0 and csho>0 then do; dps0=dvc/csho; dps_source=3; end;
 if not missing(eps1_adj) and eps1_med ne 0 then basis_ratio=eps1_adj/eps1_med;
run;
proc sql;
 select yr,count(*) as unique_link_rows,
        sum(not missing(comp_date)) as comp_matched,
        sum(not missing(price) and price<=0) as nonpositive_price,
        sum(not missing(dps0)) as observed_dividend_rows,
        sum(dps_source=1) as direct_dvpsx,
        sum(dps_source=2) as observed_zero_dvc,
        sum(dps_source=3) as dvc_per_share_fallback,
        sum(not missing(comp_date) and comp_date>statpers) as price_date_after_statpers,
        min(comp_date-statpers) as minimum_price_date_gap_days,
        max(comp_date-statpers) as maximum_price_date_gap_days,
        sum(not missing(fyear) and fyear ne yr) as fyear_calendar_year_mismatch,
        sum(not missing(basis_ratio)) as split_basis_pairs,
        median(basis_ratio) as median_adjusted_unadjusted_ratio,
        median(ajex) as median_compustat_ajex
 from work.accounted0 group by yr;
quit;
data work.accounted;
 set work.accounted0;
 if not missing(price) and price>0 and not missing(dps0);
run;

data work.medianbase;
 set work.accounted;
 if eps1_med>0 and ltg_med>0;
 eps1=eps1_med; ltg=ltg_med/100;
 eps2=eps1*(1+ltg);
 x=eps1/price; z=eps2/price; d=dps0/price;
 peg_rank=price/eps1/ltg_med;
 peg=peg_rank;
 if nmiss(x,z,d,peg)=0 and peg>0;
 keep ticker statpers yr gvkey permno comp_date comp_currency price dps0 dps_source
      ajex eps1 eps1_med eps1_mean eps1_adj ltg ltg_med ltg_mean eps2 x z d peg peg_rank basis_ratio;
run;
proc sql;
 select yr,count(*) as pos_eps_price_div_rows
 from work.medianbase group by yr;
quit;
data work.medrows;
 set work.medianbase;
 do variant=1 to 3;
   if variant=3 then groupsize=20; else groupsize=22;
   output;
 end;
run;
data work.meanrows;
 set work.accounted;
 if eps1_med>0 and ltg_med>0 and eps1_mean>0 and ltg_mean>0;
 eps1=eps1_mean; ltg=ltg_mean/100;
 eps2=eps1*(1+ltg);
 x=eps1/price; z=eps2/price; d=dps0/price;
 peg_rank=price/eps1/ltg_mean; peg=peg_rank; variant=4; groupsize=22;
 if nmiss(x,z,d,peg)=0 and peg>0;
 keep ticker statpers yr gvkey permno comp_date comp_currency price dps0 dps_source
      ajex eps1 eps1_med eps1_mean eps1_adj ltg ltg_med ltg_mean eps2 x z d peg peg_rank
      basis_ratio variant groupsize;
run;
data work.vall; set work.medrows work.meanrows; run;
proc sql;
 create table work.vcounts as
 select variant,yr,count(*) as ny
 from work.vall group by variant,yr;
quit;
proc sort data=work.vcounts; by variant yr; run;
proc sort data=work.vall; by variant yr peg_rank gvkey ticker; run;
data work.ranked;
 merge work.vall(in=a) work.vcounts;
 by variant yr;
 if a;
 retain rank;
 if first.yr then rank=0;
 rank+1;
 groupno=floor((rank-1)/groupsize)+1;
 if groupno<=floor(ny/groupsize);
run;
proc sort data=work.ranked;
 by variant yr groupno descending x gvkey ticker;
run;
data work.portrows;
 set work.ranked;
 by variant yr groupno;
 retain within;
 if first.groupno then within=0;
 within+1;
 if variant in (1,4) and within<=2 then delete;
 groupid=variant*1000000+yr*1000+groupno;
 if variant in (1,4) then n_target=20;
 else n_target=groupsize;
run;
proc sql;
 select variant,yr,count(distinct groupid) as complete_portfolios,
        count(*) as regression_stocks
 from work.portrows group by variant,yr;
quit;

proc sort data=work.portrows; by groupid; run;
data work.state;
 set work.portrows(keep=groupid variant yr groupno n_target);
 by groupid;
 if first.groupid;
 r=.12; delta_prev=.; done=0; status=0; iterations=0; root_count=.;
run;
%macro iterate;
%do k=1 %to 100;
 proc sql;
  create table work.iterdata as
  select a.*,b.r as r_use
  from work.portrows a inner join work.state b on a.groupid=b.groupid
  where b.done=0;
 quit;
 data work.iterdata; set work.iterdata; y_iter=z+r_use*d; run;
 proc sort data=work.iterdata; by groupid; run;
 proc reg data=work.iterdata outest=work.coef rsquare noprint;
  by groupid;
  model y_iter=x;
 quit;
 proc sort data=work.state; by groupid; run;
 data work.nextstate;
  merge work.state(in=s) work.coef(where=(_type_='PARMS')
        keep=groupid _type_ intercept x);
  by groupid;
  if s;
  if done=0 then do;
   iterations=&k;
   if missing(_type_) or missing(intercept) or missing(x) then do;
    status=2; done=1;
   end;
   else do;
    delta_new=x-1;
    disc=delta_new*delta_new+4*intercept;
    if disc<0 then do; status=2; done=1; end;
    else do;
     rplus=(delta_new+sqrt(disc))/2;
     rminus=(delta_new-sqrt(disc))/2;
     root_count=(rplus>0)+(rminus>0);
     if root_count=2 then do;
      if abs(rplus-r)<=abs(rminus-r) then do;
       rnew=rplus; lower_branch=0;
      end;
      else do; rnew=rminus; lower_branch=1; end;
     end;
     else if rplus>0 then do; rnew=rplus; lower_branch=0; end;
     else if rminus>0 then do; rnew=rminus; lower_branch=0; end;
     else do; status=2; done=1; end;
     if status=0 then do;
      if not missing(delta_prev) and abs(rnew-r)<=1e-10
           and abs(delta_new-delta_prev)<=1e-10 then do;
       status=1; done=1;
      end;
      r=rnew; delta_prev=delta_new;
      b0_iter=intercept; b1_iter=x;
      lower_root=rminus; upper_root=rplus;
      if root_count=2 then do;
       if lower_branch=1 then r_other=rplus; else r_other=rminus;
      end;
      else r_other=.;
     end;
    end;
   end;
  end;
  drop _type_ intercept x delta_new disc rplus rminus rnew;
 run;
 data work.state; set work.nextstate; run;
 proc sql noprint;
  select count(*) into :open trimmed from work.state where done=0;
 quit;
 %if &open=0 %then %goto stopiter;
%end;
%stopiter:
%mend;
%iterate;
data work.state;
 set work.state;
 if done=0 then do; status=3; done=1; end;
run;
proc sql;
 select variant,yr,count(*) as portfolios,
        sum(status=1) as converged,
        sum(status=2) as nonreal_nonpositive_or_singular,
        sum(status=3) as iteration_limit,
        sum(root_count=2) as two_positive_roots,
        sum(root_count=2 and lower_branch=1) as selected_lower_root,
        median(iterations) as median_iterations,max(iterations) as max_iterations
 from work.state group by variant,yr;
quit;
proc sql;
 select variant,count(*) as converged_portfolios,
        sum(root_count=2) as multiroot_ports,
        sum(root_count=2 and lower_branch=1) as selected_lower_branch,
        median(r) as selected_root_median,
        median(r_other) as alternate_root_median
 from work.state where status=1 group by variant;
quit;

data work.finalrows;
 merge work.portrows(in=a) work.state(keep=groupid status r r_other lower_branch iterations root_count);
 by groupid;
 if a and status=1;
 y=z+r*d;
run;
proc sort data=work.finalrows; by groupid; run;
proc reg data=work.finalrows outest=work.zfit rsquare noprint;
 by groupid;
 model z=x;
quit;
proc reg data=work.finalrows outest=work.dfit rsquare noprint;
 by groupid;
 model d=x;
quit;
proc sql;
 create table work.zpar as select groupid,intercept as az,x as bz
 from work.zfit where _type_='PARMS';
 create table work.dpar as select groupid,intercept as ad,x as bd
 from work.dfit where _type_='PARMS';
 create table work.identity as
 select s.groupid,s.variant,s.yr,s.r,s.b0_iter,s.b1_iter,z.az,z.bz,d.ad,d.bd,
        (1-d.bd)*s.r*s.r+(1-z.bz-d.ad)*s.r-z.az as polynomial_error,
        z.az+s.r*d.ad as identity_b0,z.bz+s.r*d.bd as identity_b1
 from work.state s inner join work.zpar z on s.groupid=z.groupid
 inner join work.dpar d on s.groupid=d.groupid
 where s.status=1;
 select variant,count(*) as identity_checks,
        max(abs(polynomial_error)) as max_abs_polynomial_error,
        max(abs(identity_b0-b0_iter)) as max_intercept_difference,
        max(abs(identity_b1-b1_iter)) as max_slope_difference
 from work.identity group by variant;
quit;
data out.peg_portfolios;
 set work.finalrows;
 keep groupid variant yr groupno n_target ticker gvkey permno statpers comp_date
      comp_currency price dps0 dps_source ajex eps1 eps1_med eps1_mean eps1_adj
      ltg ltg_med ltg_mean eps2 x z d peg peg_rank basis_ratio y r r_other
      lower_branch iterations root_count;
 label y='Cum-dividend EPS2 divided by price'
       eps1='Next-December EPS1 forecast'
       eps2='Derived two-period EPS2 forecast'
       r='Portfolio implied return from fixed-point iteration'
       ltg='I/B/E/S long-term growth rate in decimals';
run;
proc sql;
 select variant,yr,count(distinct groupid) as regression_portfolios,
        count(*) as regression_stocks,min(n_target) as intended_n,
        min(iterations) as minimum_iterations,max(iterations) as maximum_iterations
 from out.peg_portfolios group by variant,yr;
quit;
