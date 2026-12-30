options errorabend nodate nonumber;

%let f1=%sysget(ACCTREPL_INPUT_1);
%let f2=%sysget(ACCTREPL_INPUT_2);
%let f3=%sysget(ACCTREPL_INPUT_3);
%let d1=%substr(&f1,1,%eval(%length(&f1)-%length(%scan(&f1,-1,/))));
%let d2=%substr(&f2,1,%eval(%length(&f2)-%length(%scan(&f2,-1,/))));
%let d3=%substr(&f3,1,%eval(%length(&f3)-%length(%scan(&f3,-1,/))));
libname cs "&d1" access=readonly;
libname ec "&d2" access=readonly;
libname eg "&d3" access=readonly;
libname out "data";

/* Read only the verified source fields and original-period/history envelope. */
data work.comp0;
  length gvkey6 $6;
  set cs.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt at sale xad capx ppegt pifo intan dltt dlc tlcf xsga xrd txt pi spi txpd optosby optosey optexd optex optgr optca
               where=(indfmt="INDL" and consol="C" and popsrc="D" and datafmt="STD" and fyear>=1991 and fyear<=2009));
  gvkey6=substr(strip(gvkey),1,6);
  drop gvkey;
  if missing(gvkey6) or missing(fyear) then delete;
run;
proc sort data=work.comp0 out=work.comp nodupkey dupout=work.compdup;
  by gvkey6 fyear;
run;
proc sql noprint;
  select count(*) into :ndupc trimmed from work.compdup;
quit;
%if &ndupc>0 %then %do;
  %put ERROR: Duplicate Compustat GVKEY x FYEAR keys were found.;
  %abort cancel;
%end;

/* Use annual ExecuComp records for the mover screen and option totals. */
data work.ann0;
  length gvkey6 $6 execid5 $5;
  set ec.anncomp(keep=gvkey execid year opt_exer_val opt_exer_num opt_unex_exer_num opt_unex_unexer_num title titleann
                 where=(year>=1992 and year<=2009));
  gvkey6=substr(strip(gvkey),1,6);
  execid5=strip(execid);
  if missing(gvkey6) or missing(execid5) or missing(year) then delete;
run;
proc sort data=work.ann0 out=work.ann nodupkey dupout=work.anndup;
  by gvkey6 execid5 year;
run;
proc sql noprint;
  select count(*) into :ndupe trimmed from work.anndup;
quit;
%if &ndupe>0 %then %do;
  %put ERROR: Duplicate ExecuComp GVKEY x EXECID x YEAR keys were found.;
  %abort cancel;
%end;

/* Three observed years at each of two or more companies. */
proc sql;
  create table work.tenure as
    select execid5, gvkey6, count(distinct year) as n_years
    from work.ann
    group by execid5, gvkey6;
  create table work.qual_any as
    select execid5, count(*) as n_long_firms
    from work.tenure
    where n_years>=3
    group by execid5
    having calculated n_long_firms>=2;
quit;
proc sort data=work.ann out=work.annbyfirm;
  by execid5 gvkey6 year;
run;
data work.runmax;
  set work.annbyfirm;
  by execid5 gvkey6;
  retain run_len max_run prev_year;
  if first.gvkey6 then do;
    run_len=1;
    max_run=1;
    prev_year=year;
  end;
  else do;
    if year=prev_year+1 then run_len+1;
    else run_len=1;
    prev_year=year;
    if run_len>max_run then max_run=run_len;
  end;
  if last.gvkey6 then output;
  keep execid5 gvkey6 max_run;
run;
proc sql;
  create table work.qual as
    select execid5, count(*) as n_long_firms
    from work.runmax
    where max_run>=3
    group by execid5
    having calculated n_long_firms>=2;
  create table work.elig_any as
    select a.gvkey6, a.execid5, a.year
    from work.ann as a inner join work.qual_any as q
      on a.execid5=q.execid5;
  create table work.elig as
    select a.gvkey6, a.execid5, a.year
    from work.ann as a inner join work.qual as q
      on a.execid5=q.execid5
    inner join work.runmax as r
      on a.execid5=r.execid5 and a.gvkey6=r.gvkey6
    where r.max_run>=3;
quit;

/* Exact duplicate firm-year paths imply collinear executive indicators. */
proc sort data=work.elig out=work.pathrows nodupkey;
  by execid5 year gvkey6;
run;
data work.paths;
  length path $4000;
  set work.pathrows;
  by execid5;
  retain path;
  if first.execid5 then path='';
  path=catx('|',path,cats(put(year,4.),':',gvkey6));
  if last.execid5 then output;
  keep execid5 path;
run;
proc sql;
  create table work.pathdup as
    select path, count(*) as n_exec
    from work.paths
    group by path
    having calculated n_exec>1;
  create table work.teamdrop as
    select p.execid5, d.n_exec
    from work.paths as p inner join work.pathdup as d
      on p.path=d.path;
  create table work.eligible as
    select p.execid5, p.path
    from work.paths as p left join work.teamdrop as t
      on p.execid5=t.execid5
    where t.execid5 is null;
  create table work.elig_final as
    select e.gvkey6, e.execid5, e.year
    from work.elig as e inner join work.eligible as q
      on e.execid5=q.execid5;
  create table work.gaps as
    select execid5, max(year)-min(year)+1-count(distinct year) as gap_years
    from work.elig_any
    group by execid5;
  create table work.concurrent as
    select execid5, year, count(distinct gvkey6) as n_firms
    from work.elig_any
    group by execid5, year
    having calculated n_firms>1;
quit;

/* Last nonmissing annual title inside the supported 1992-2009 window classifies title groups. */
proc sort data=work.ann out=work.titlesort;
  by execid5 year gvkey6;
run;
data work.titlelast;
  length titlelast $80;
  set work.titlesort;
  by execid5;
  retain titlelast;
  if first.execid5 then titlelast='';
  if not missing(titleann) then titlelast=strip(titleann);
  if last.execid5 then do;
    if missing(titlelast) then titlelast=strip(title);
    output;
  end;
  keep execid5 titlelast;
run;
proc sort data=work.eligible out=work.elig_mgr;
  by execid5;
run;
proc sort data=work.titlelast;
  by execid5;
run;
data work.mgr0;
  length role $3 fevar $7;
  merge work.eligible(in=a) work.titlelast;
  by execid5;
  if a;
  if index(upcase(titlelast),'CEO')>0 or index(upcase(titlelast),'CHIEF EXECUTIVE')>0 then role='CEO';
  else if index(upcase(titlelast),'CFO')>0 or index(upcase(titlelast),'CHIEF FINANCIAL')>0 or index(upcase(titlelast),'FINANCE OFFICER')>0 or index(upcase(titlelast),'FINANCIAL OFFICER')>0 then role='CFO';
  else role='OTH';
run;
proc sort data=work.mgr0;
  by role execid5;
run;
data work.mgr;
  set work.mgr0;
  by role;
  retain seq;
  if first.role then seq=0;
  seq+1;
  if role='CEO' then fevar=cats('ceo',put(seq,z4.));
  else if role='CFO' then fevar=cats('cfo',put(seq,z4.));
  else fevar=cats('oth',put(seq,z4.));
run;

/* Firm-years for all firms reached by a qualifying mover, including years outside tenure. */
proc sql;
  create table work.firms as
    select distinct e.gvkey6
    from work.elig_final as e inner join work.eligible as q
      on e.execid5=q.execid5;
  create table work.mactive0 as
    select distinct e.gvkey6, e.year, m.fevar, 1 as active
    from work.elig_final as e inner join work.mgr as m
      on e.execid5=m.execid5;
quit;
proc sort data=work.mactive0 out=work.mactive nodupkey;
  by gvkey6 year fevar;
run;
proc transpose data=work.mactive out=work.mwide(drop=_name_);
  by gvkey6 year;
  id fevar;
  var active;
run;

/* Fiscal t/t-1 average assets, with periods aligned by GVKEY and FYEAR. */
proc sql;
  create table work.compavg as
    select a.*, b.at as at_lag, (a.at+b.at)/2 as avg_at
    from work.comp as a left join work.comp as b
      on a.gvkey6=b.gvkey6 and b.fyear=a.fyear-1;
quit;

/* Sum all covered executives' exercise value and option inventory by firm-year. */
proc sql;
  create table work.annfirm as
    select gvkey6, year, count(*) as n_exec,
           sum(case when missing(opt_exer_val) then 1 else 0 end) as nmiss_val,
           sum(opt_exer_val) as val_sum,
           sum(case when missing(opt_unex_exer_num) or missing(opt_unex_unexer_num) then 1 else 0 end) as nmiss_inv,
           sum(opt_unex_exer_num+opt_unex_unexer_num) as inv_sum
    from work.ann
    group by gvkey6, year;
quit;

/* Grant-flow option share is a separate diagnostic, never the primary measure. */
data work.grants0;
  length gvkey6 $6 execid5 $5;
  set eg.stgrttab(keep=gvkey execid year grntnum numsecur pcttotopt
                  where=(year>=1992 and year<=2006));
  gvkey6=substr(strip(gvkey),1,6);
  execid5=strip(execid);
  if missing(gvkey6) or missing(execid5) or missing(year) then delete;
run;
proc sort data=work.grants0 out=work.grants nodupkey dupout=work.grantdup;
  by gvkey6 execid5 year grntnum;
run;
proc sql noprint;
  select count(*) into :ndupg trimmed from work.grantdup;
quit;
%if &ndupg>0 %then %do;
  %put ERROR: Duplicate ExecuComp grant keys were found.;
  %abort cancel;
%end;
proc sql;
  create table work.grantfirm as
    select gvkey6, year, count(*) as n_grant,
           sum(case when missing(pcttotopt) then 1 else 0 end) as nmiss_pct,
           sum(case when pcttotopt<0 or pcttotopt>100 then 1 else 0 end) as nbad_pct,
           sum(pcttotopt) as pct_sum,
           sum(numsecur) as numsecur_sum
    from work.grants
    group by gvkey6, year;
quit;

/* Assemble the mover panel and retain availability flags for both option definitions. */
proc sql;
  create table work.panel0 as
    select c.*, o.n_exec, o.nmiss_val, o.val_sum, o.nmiss_inv, o.inv_sum,
           g.n_grant, g.nmiss_pct, g.nbad_pct, g.pct_sum, g.numsecur_sum
    from work.compavg as c inner join work.firms as f
      on c.gvkey6=f.gvkey6
    left join work.annfirm as o
      on c.gvkey6=o.gvkey6 and c.fyear=o.year
    left join work.grantfirm as g
      on c.gvkey6=g.gvkey6 and c.fyear=g.year
    where c.fyear>=1992 and c.fyear<=2009 and not missing(c.at);
quit;
proc sort data=work.panel0; by gvkey6 fyear; run;
data work.mwide2;
  set work.mwide;
  fyear=year;
  drop year;
run;
proc sort data=work.mwide2; by gvkey6 fyear; run;
data work.panel0;
  merge work.panel0(in=a) work.mwide2;
  by gvkey6 fyear;
  if a;
run;

proc sql noprint;
  select name into :mgrvars separated by ' '
  from dictionary.columns
  where libname='WORK' and memname='PANEL0'
    and (substr(upcase(name),1,3)='CEO' or substr(upcase(name),1,3)='CFO' or substr(upcase(name),1,3)='OTH')
  order by varnum;
quit;

data work.analysis;
  set work.panel0;
  length gvkey $6;
  gvkey=gvkey6;
  year=fyear;
  pretax=.;
  if not missing(pi) then do;
    if missing(spi) then pretax=pi;
    else pretax=pi-spi;
  end;
  gaap_etr=.;
  cash_etr=.;
  if not missing(pretax) and pretax>0 then do;
    if not missing(txt) then gaap_etr=txt/pretax;
    if not missing(txpd) and txpd>=0 then cash_etr=txpd/pretax;
  end;
  if not missing(gaap_etr) then do;
    if gaap_etr<0 then gaap_etr=0;
    if gaap_etr>1 then gaap_etr=1;
  end;
  if not missing(cash_etr) then do;
    if cash_etr<0 then cash_etr=0;
    if cash_etr>1 then cash_etr=1;
  end;

  adv_ratio=.;
  if not missing(xad) and not missing(sale) and sale ne 0 then adv_ratio=xad/sale;
  if missing(adv_ratio) then adv_ratio=0;
  capx_ratio=.;
  if not missing(capx) and not missing(ppegt) and ppegt ne 0 then capx_ratio=capx/ppegt;
  foreign=0;
  if not missing(pifo) and pifo ne 0 then foreign=1;
  intan_ratio=.;
  if not missing(intan) and not missing(at) and at ne 0 then intan_ratio=intan/at;
  lev_ratio=.;
  if not missing(dltt) and not missing(dlc) and not missing(at) and at ne 0 then lev_ratio=(dltt+dlc)/at;
  size=.;
  if not missing(at) and at>0 then size=log(at);
  nol=0;
  if not missing(tlcf) then nol=1;
  ppe_ratio=.;
  if not missing(ppegt) and not missing(at) and at ne 0 then ppe_ratio=ppegt/at;
  sga_ratio=.;
  if not missing(xsga) and not missing(sale) and sale ne 0 then sga_ratio=xsga/sale;
  if missing(sga_ratio) then sga_ratio=0;
  rd_ratio=.;
  if not missing(xrd) and not missing(sale) and sale ne 0 then rd_ratio=xrd/sale;
  if missing(rd_ratio) then rd_ratio=0;

  share_raw=.;
  own_share=.;
  begin_share=.;
  end_begin_ratio=.;
  if not missing(optosby) and optosby>0 and nmiss_inv=0 and not missing(inv_sum) then begin_share=inv_sum/(optosby*1000);
  if not missing(optosby) and optosby>0 and not missing(optosey) and optosey>0 then end_begin_ratio=optosey/optosby;
  if n_exec>0 and nmiss_inv=0 and not missing(inv_sum) and not missing(optosey) and optosey>0 then do;
    share_raw=inv_sum/optosey;
    own_share=inv_sum/(optosey*1000);
  end;
  option_exp=.;
  if not missing(own_share) and own_share>0 and nmiss_val=0 and not missing(val_sum)
     and not missing(avg_at) and avg_at>0 then option_exp=val_sum/(own_share*avg_at*1000);

  grant_share=.;
  if n_grant>0 and nmiss_pct=0 and nbad_pct=0 and not missing(pct_sum) and pct_sum>0 and pct_sum<=100 then grant_share=pct_sum/100;
  grant_exp=.;
  if not missing(grant_share) and grant_share>0 and nmiss_val=0 and not missing(val_sum)
     and not missing(avg_at) and avg_at>0 then grant_exp=val_sum/(grant_share*avg_at*1000);

  nceo=0; ncfo=0; noth=0;
  array fe {*} &mgrvars;
  do _j=1 to dim(fe);
    if missing(fe[_j]) then fe[_j]=0;
  end;
  do _j=1 to dim(fe);
    if fe[_j]>0 then do;
      if upcase(substr(vname(fe[_j]),1,3))='CEO' then nceo+1;
      else if upcase(substr(vname(fe[_j]),1,3))='CFO' then ncfo+1;
      else noth+1;
    end;
  end;

  model_gaap=0; model_cash=0; model_grant_gaap=0; model_grant_cash=0; sens_gaap=0; sens_cash=0;
  if nmiss(gaap_etr,adv_ratio,capx_ratio,option_exp,foreign,intan_ratio,lev_ratio,size,nol,ppe_ratio,sga_ratio,rd_ratio)=0 then model_gaap=1;
  if nmiss(cash_etr,adv_ratio,capx_ratio,option_exp,foreign,intan_ratio,lev_ratio,size,nol,ppe_ratio,sga_ratio,rd_ratio)=0 then model_cash=1;
  if nmiss(gaap_etr,adv_ratio,capx_ratio,grant_exp,foreign,intan_ratio,lev_ratio,size,nol,ppe_ratio,sga_ratio,rd_ratio)=0 then model_grant_gaap=1;
  if nmiss(cash_etr,adv_ratio,capx_ratio,grant_exp,foreign,intan_ratio,lev_ratio,size,nol,ppe_ratio,sga_ratio,rd_ratio)=0 then model_grant_cash=1;
  if model_grant_gaap=1 and model_gaap=1 then sens_gaap=1;
  if model_grant_cash=1 and model_cash=1 then sens_cash=1;
  keep gvkey year gaap_etr cash_etr adv_ratio capx_ratio option_exp foreign intan_ratio lev_ratio size nol ppe_ratio sga_ratio rd_ratio
       share_raw own_share begin_share end_begin_ratio n_exec nmiss_inv nmiss_val inv_sum val_sum avg_at optosey optosby optexd optex optgr optca
       n_grant nmiss_pct nbad_pct pct_sum grant_share grant_exp nceo ncfo noth model_gaap model_cash model_grant_gaap model_grant_cash sens_gaap sens_cash
       &mgrvars;
run;

proc sort data=work.analysis out=work.analysis_s;
  by gvkey year;
run;
proc sort data=work.analysis_s out=work.analysis_u dupout=work.paneldup nodupkey;
  by gvkey year;
run;
proc sql noprint;
  select count(*) into :ndupp trimmed from work.paneldup;
quit;
%if &ndupp>0 %then %do;
  %put ERROR: Duplicate output GVKEY x YEAR keys were found.;
  %abort cancel;
%end;

/* Numeric firm identifier for Stata factor notation; manager indicators are wide. */
proc sort data=work.analysis_u(keep=gvkey) out=work.firmids nodupkey;
  by gvkey;
run;
data work.firmids;
  set work.firmids;
  firmid=_n_;
run;
proc sort data=work.firmids;
  by gvkey;
run;
proc sort data=work.analysis_s;
  by gvkey;
run;
data out.execucomp_mover_firm_years;
  merge work.analysis_u(in=a) work.firmids;
  by gvkey;
  if a;
run;

/* Aggregate diagnostic output only: no raw records are printed. */
title "Mover and option availability diagnostics by fiscal year";
proc sql;
  select year, count(*) as panel_n,
         sum(not missing(own_share)) as own_share_n,
         sum(not missing(option_exp)) as option_exp_n,
         sum(own_share>1) as own_share_over1_n,
         sum(not missing(grant_share)) as grant_share_n,
         sum(not missing(grant_exp)) as grant_exp_n,
         sum(model_gaap) as gaap_n,
         sum(model_cash) as cash_n,
         sum(model_grant_gaap) as grant_own_gaap_n,
         sum(model_grant_cash) as grant_own_cash_n,
         sum(sens_gaap) as grant_common_gaap_n,
         sum(sens_cash) as grant_common_cash_n
  from work.analysis_u
  group by year
  order by year;
  select year, count(*) as n_out,
         sum(case when not missing(begin_share) and begin_share<=1 then 1 else 0 end) as begin_inrange,
         min(own_share) as min_end_share, max(own_share) as max_end_share,
         min(begin_share) as min_begin_share, max(begin_share) as max_begin_share,
         min(optosey) as min_optosey, max(optosey) as max_optosey,
         min(optosby) as min_optosby, max(optosby) as max_optosby,
         sum(not missing(end_begin_ratio) and (end_begin_ratio>10 or end_begin_ratio<0.1)) as extreme_stock_change_n
  from work.analysis_u
  where own_share>1
  group by year
  order by year;
  select count(distinct gvkey) as sample_firms,
         count(*) as panel_rows,
         sum(model_gaap) as gaap_n,
         sum(model_cash) as cash_n,
         sum(model_grant_gaap) as grant_own_gaap_n,
         sum(model_grant_cash) as grant_own_cash_n,
         sum(sens_gaap) as grant_common_gaap_n,
         sum(sens_cash) as grant_common_cash_n,
         sum(not missing(own_share)) as own_share_n,
         sum(not missing(grant_share)) as grant_share_n
  from work.analysis_u;
  select count(*) as qualifying_movers_gap_allowed from work.qual_any;
  select count(*) as qualifying_movers_consecutive from work.qual;
  select count(*) as exact_team_mover_ids_removed from work.teamdrop;
  select count(*) as retained_movers from work.eligible;
  select count(distinct gvkey6) as qualifying_firms from work.elig_final;
  select count(*) as concurrent_execyears from work.concurrent;
  select count(*) as movers_with_year_gaps from work.gaps where gap_years>0;
  select role, count(*) as retained_execs from work.mgr group by role order by role;
quit;
proc means data=work.analysis_u n mean std min p25 median p75 p99 max;
  var own_share begin_share share_raw end_begin_ratio option_exp grant_share grant_exp gaap_etr cash_etr avg_at;
run;
title;
