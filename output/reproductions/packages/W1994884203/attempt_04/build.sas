options errorabend nomprint nosymbolgen;
ods listing;

%let root=%sysget(ACCTREPL_SAS_ROOT);

%macro bindfile(env,lib,memvar);
  %local full leaf folder;
  %global &memvar;
  %let full=%sysget(&env);
  %let leaf=%scan(%superq(full),-1,/);
  %let folder=%substr(%superq(full),1,%eval(%length(%superq(full))-%length(%superq(leaf))-1));
  %let &memvar=%scan(%superq(leaf),1,.);
  libname &lib "%superq(folder)" access=readonly;
%mend;

%bindfile(ACCTREPL_INPUT_1,cfin,cfmem)
%bindfile(ACCTREPL_INPUT_2,msfin,msmem)
%bindfile(ACCTREPL_INPUT_3,stsin,stsmem)
%bindfile(ACCTREPL_INPUT_4,detin,detmem)
%bindfile(ACCTREPL_INPUT_5,ccmin,ccmmem)
%bindfile(ACCTREPL_INPUT_6,iclin,icmem)
%bindfile(ACCTREPL_INPUT_7,audin,audmem)
%bindfile(ACCTREPL_INPUT_8,namIn,namemem)
%bindfile(ACCTREPL_INPUT_9,unIn,unmem)

options nomprint nosymbolgen;

libname mkt "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname aux "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname outmain "data";

%put W199 INPUTS RESOLVED;

data funda0;
  set cfin.&cfmem(keep=gvkey datadate fyear fic sich indfmt consol popsrc datafmt fyr scf
      at act lct dltt dlc lt ceq seq ib ni sale rect ppent oancf xidoc cik au curcd
      prcc_f csho ajex);
  if datadate>='01JAN1984'd and datadate<='31DEC2008'd;
  if indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD';
  if missing(gvkey) or missing(fyear) then delete;
  sic2=floor(sich/100);
  if missing(cik) then ciknum=.;
  else ciknum=input(compress(cik,,'kd'),best32.);
run;

proc sql;
  create table funda1 as select distinct * from funda0;
  create table funda_key as
    select gvkey,fyear,count(*) as nrec
    from funda1 group by gvkey,fyear;
  select count(*) as source_rows format=comma14.,
         sum(case when nrec=1 then 1 else 0 end) as unique_firm_years format=comma14.,
         sum(case when nrec>1 then 1 else 0 end) as ambiguous_firm_years format=comma14.
    from funda_key;
  create table funda as
    select a.* from funda1 as a inner join funda_key as k
      on a.gvkey=k.gvkey and a.fyear=k.fyear
    where k.nrec=1;
quit;

data aud_ev;
  set audin.&audmem(keep=company_fkey auditor_fkey deduced_begin_date deduced_end_date
      event_date event_type);
  company_num=.;
  if not missing(company_fkey) and notdigit(strip(company_fkey))=0 then
    company_num=input(strip(company_fkey),best32.);
  if missing(auditor_fkey) then delete;
  if missing(deduced_begin_date) or missing(deduced_end_date) then delete;
run;

data aud_name;
  set namIn.&namemem(keep=auditor_key auditor_name);
  if missing(auditor_key) or missing(auditor_name) then delete;
  auditor_name=strip(auditor_name);
run;

proc sql;
  create table aud_active as
    select distinct f.gvkey,f.fyear,f.datadate,e.auditor_fkey,n.auditor_name
    from funda as f inner join aud_ev as e
      on f.ciknum=e.company_num
     and e.deduced_begin_date<=f.datadate
     and e.deduced_end_date>=f.datadate
    inner join aud_name as n on e.auditor_fkey=n.auditor_key
    where f.fyear between 1984 and 2008;
  create table aud_count as
    select gvkey,fyear,datadate,
           count(distinct auditor_fkey) as aud_keys,
           count(distinct auditor_name) as aud_names,
           min(auditor_name) as aud_name length=87
    from aud_active group by gvkey,fyear,datadate;
quit;

data aud_family;
  set aud_count;
  length family $8;
  family='';
  if aud_keys=1 and aud_names=1 then do;
    nm=upcase(strip(aud_name));
    if index(nm,'ARTHUR ANDERSEN')>0 then family='ANDERSEN';
    else if index(nm,'ERNST')>0 and index(nm,'YOUNG')>0 then family='EY';
    else if index(nm,'PRICEWATERHOUSE')>0 or index(nm,'PRICE WATERHOUSE')>0 or index(nm,'COOPER')>0 then family='PWC';
    else if index(nm,'DELOITTE')>0 or index(nm,'TOUCHE ROSS')>0 then family='DELOITTE';
    else if index(nm,'KPMG')>0 or index(nm,'PEAT MARWICK')>0 then family='KPMG';
    else family='OTHER';
    if family='ANDERSEN' and datadate<='31AUG2002'd then name_big=1;
    else if family in ('EY','PWC','DELOITTE','KPMG') then name_big=1;
    else name_big=0;
  end;
  drop nm;
run;

proc sql;
  create table aud_merge as
    select f.*,a.aud_keys,a.aud_names,a.aud_name,a.family,a.name_big
    from funda as f left join aud_family as a
      on f.gvkey=a.gvkey and f.fyear=a.fyear and f.datadate=a.datadate;
quit;

data audited;
  set aud_merge;
  length aucode $12;
  aucode=strip(au);
  big4=.;
  big4_noaa=.;
  big4_au9small=.;
  if not missing(aud_keys) and (aud_keys ne 1 or aud_names ne 1) then do;
    big4=.;
    big4_noaa=.;
  end;
  else if aud_keys=1 and aud_names=1 then do;
    big4=name_big;
    if family='ANDERSEN' then big4_noaa=0;
    else big4_noaa=name_big;
    big4_au9small=name_big;
  end;
  else if aucode in ('1','2','3','4','5','6','7','8') then do;
    if aucode='1' and datadate>'31AUG2002'd then big4=.;
    else big4=1;
    if aucode='1' then big4_noaa=0;
    else big4_noaa=1;
    big4_au9small=big4;
  end;
  else if aucode='9' then big4_au9small=0;
  label big4='BIG4' big4_noaa='BIG4 excluding Andersen';
  drop aucode;
run;

proc sql;
  select fyear,big4,count(*) as n format=comma12.
    from audited where fyear between 1988 and 2006
    group by fyear,big4 order by fyear,big4;
  select fyear,count(*) as n format=comma12.,
         sum(case when aud_keys=1 and aud_names=1 then 1 else 0 end) as one_named format=comma12.,
         sum(case when aud_keys>1 or aud_names>1 then 1 else 0 end) as ambiguous format=comma12.
    from audited where fyear between 1988 and 2006 group by fyear order by fyear;
quit;

proc sql;
  create table ann0 as
    select t.*,m1.datadate as date_m1,m1.at as at_m1,m1.act as act_m1,m1.lct as lct_m1,
           m1.dltt as dltt_m1,m1.dlc as dlc_m1,m1.lt as lt_m1,m1.ib as ib_m1,
           m1.ni as ni_m1,m1.sale as sale_m1,m1.rect as rect_m1,m1.curcd as curcd_m1,
           m2.datadate as date_m2,m2.at as at_m2,m2.ni as ni_m2,m2.curcd as curcd_m2
    from audited as t
      left join audited as m1 on t.gvkey=m1.gvkey and m1.fyear=t.fyear-1
      left join audited as m2 on t.gvkey=m2.gvkey and m2.fyear=t.fyear-2
    where t.fyear between 1988 and 2007;
quit;

data ann1;
  set ann0;
  atavg_m1=(at_m1+at_m2)/2;
  if missing(curcd) or missing(curcd_m1) or missing(curcd_m2) then delete;
  if curcd ne 'USD' or curcd_m1 ne 'USD' or curcd_m2 ne 'USD' then delete;
  if missing(at) or missing(at_m1) or missing(at_m2) or min(at,at_m1,at_m2)<=0 then delete;
  if missing(sale) or sale<0 or missing(sale_m1) or sale_m1<0 then delete;
  if missing(dltt) or missing(dlc) or dltt<0 or dlc<0 then delete;
  if missing(dltt_m1) or missing(dlc_m1) or dltt_m1<0 or dlc_m1<0 then delete;
  log_assets=log(at);
  aturn=sale/at_m1;
  if not missing(act) and not missing(lct) and lct>0 then curr=act/lct;
  lev=(dltt+dlc)/atavg_m1;
  roa=ni/atavg_m1;
  if not missing(ib_m1) and atavg_m1>0 then roa_lag=ib_m1/atavg_m1;
  if atavg_m1>0 then lev_lag=(dltt_m1+dlc_m1)/atavg_m1;
  if not missing(act_m1) and not missing(lct_m1) and lct_m1>0 then curr_lag=act_m1/lct_m1;
  if not missing(ni_m1) and not missing(atavg_m1) and atavg_m1>0 then roa_m1=ni_m1/atavg_m1;
  log_mkt=.; mkt=.;
  if not missing(prcc_f) and not missing(csho) and prcc_f ne 0 and csho>0 then do;
    mkt=abs(prcc_f)*csho;
    if mkt>0 then log_mkt=log(mkt);
  end;
  if missing(mkt) or mkt<=0 then delete;
run;

data da_cutpartition;
  set ann1(where=(fyear>=1988 and fyear<=2006));
  length cutoff_population $24;
  if missing(sich) or sich<100 or sich>9899 then cutoff_population='other SIC exclusion';
  else if sich>=6000 and sich<=6999 then cutoff_population='financial';
  else cutoff_population='eligible nonfinancial';
run;
proc sql;
  select cutoff_population,
         count(*) as firm_years format=comma14.,
         count(distinct gvkey) as firms format=comma14.
    from da_cutpartition
    group by cutoff_population order by cutoff_population;
  select count(*) as annual_screened_all_sic format=comma14.,
         count(distinct gvkey) as annual_screened_firms format=comma14.
    from da_cutpartition;
quit;
data da_cutpop;
  set da_cutpartition;
  if cutoff_population ne 'eligible nonfinancial' then delete;
  if atavg_m1<=0 then delete;
run;
proc sql;
  select count(*) as nonfinancial_cutpoint_firm_years format=comma14.,
         count(distinct gvkey) as nonfinancial_cutpoint_firms format=comma14.
    from da_cutpop;
quit;

proc univariate data=da_cutpop noprint;
  var at act lct dltt dlc ib ni sale rect ppent oancf xidoc prcc_f csho;
  output out=da_rawcut pctlpts=1 99
    pctlpre=AT ACT LCT DLTT DLC IB NI SALE RECT PPE OANCF XIDOC PRCC CSHO
    pctlname=P1 P99;
run;
data ann1_da;
  if _n_=1 then set da_rawcut;
  set da_cutpop;
  array source[24] at at_m1 at_m2 sale sale_m1 rect rect_m1 ppent ib ib_m1 ni ni_m1
                    oancf xidoc act act_m1 lct lct_m1 dltt dltt_m1 dlc dlc_m1 prcc_f csho;
  array low[24] ATP1 ATP1 ATP1 SALEP1 SALEP1 RECTP1 RECTP1 PPEP1 IBP1 IBP1 NIP1 NIP1
                 OANCFP1 XIDOCP1 ACTP1 ACTP1 LCTP1 LCTP1 DLTTP1 DLTTP1 DLCP1 DLCP1 PRCCP1 CSHOP1;
  array high[24] ATP99 ATP99 ATP99 SALEP99 SALEP99 RECTP99 RECTP99 PPEP99 IBP99 IBP99 NIP99 NIP99
                  OANCFP99 XIDOCP99 ACTP99 ACTP99 LCTP99 LCTP99 DLTTP99 DLTTP99 DLCP99 DLCP99 PRCCP99 CSHOP99;
  do i=1 to dim(source);
    if not missing(source[i]) and not missing(low[i]) and not missing(high[i]) then do;
      if source[i]<low[i] then source[i]=low[i];
      else if source[i]>high[i] then source[i]=high[i];
    end;
  end;
  drop i;
  atavg_m1=(at_m1+at_m2)/2;
  log_assets=.; aturn=.; curr=.; lev=.; roa=.; roa_lag=.; lev_lag=.; curr_lag=.; roa_m1=.;
  log_mkt=.; mkt=.;
  if at>0 then log_assets=log(at);
  if at_m1>0 then aturn=sale/at_m1;
  if not missing(act) and not missing(lct) and lct>0 then curr=act/lct;
  if atavg_m1>0 then do;
    lev=(dltt+dlc)/atavg_m1;
    roa=ni/atavg_m1;
    roa_lag=ib_m1/atavg_m1;
    lev_lag=(dltt_m1+dlc_m1)/atavg_m1;
    roa_m1=ni_m1/atavg_m1;
  end;
  if not missing(act_m1) and not missing(lct_m1) and lct_m1>0 then curr_lag=act_m1/lct_m1;
  if not missing(prcc_f) and not missing(csho) then do;
    mkt=abs(prcc_f)*csho;
    if mkt>0 then log_mkt=log(mkt);
  end;
run;
proc print data=da_rawcut noobs; run;

proc sql;
  create table da_fit0 as
    select *,
      (sale-sale_m1)/atavg_m1 as dsale,
      (rect-rect_m1)/atavg_m1 as drec,
      ppent/atavg_m1 as ppeavg,
      (ib-(oancf-xidoc))/atavg_m1 as tacc_cont,
      (ib-oancf)/atavg_m1 as tacc_oancf
    from ann1_da
    where fyear between 1988 and 2006 and sich>=100 and sich<=9899
      and not (sich>=6000 and sich<=6999)
      and atavg_m1>0;
  create table da_fit0_raw as
    select *,
      (sale-sale_m1)/atavg_m1 as dsale,
      (rect-rect_m1)/atavg_m1 as drec,
      ppent/atavg_m1 as ppeavg,
      (ib-(oancf-xidoc))/atavg_m1 as tacc_cont,
      (ib-oancf)/atavg_m1 as tacc_oancf
    from ann1
    where fyear between 1988 and 2006 and sich>=100 and sich<=9899
      and not (sich>=6000 and sich<=6999)
      and atavg_m1>0;
quit;

data da_reg_cont;
  set da_fit0;
  if not missing(roa) and not missing(ib) and not missing(oancf) and not missing(xidoc)
     and not missing(dsale) and not missing(drec) and not missing(ppeavg) then do;
    invavg=1/atavg_m1; drec_sale=dsale-drec; output;
  end;
  keep gvkey fyear datadate sic2 big4 big4_noaa big4_au9small curcd curcd_m1 curcd_m2 at at_m1 at_m2
       act lct dltt dlc lt ib ni sale rect ppent oancf xidoc prcc_f csho mkt log_assets aturn
       curr lev roa log_mkt roa_lag lev_lag curr_lag roa_m1 invavg dsale drec drec_sale ppeavg tacc_cont;
run;
data da_reg_cont_raw;
  set da_fit0_raw;
  if not missing(roa) and not missing(ib) and not missing(oancf) and not missing(xidoc)
     and not missing(dsale) and not missing(drec) and not missing(ppeavg) then do;
    invavg=1/atavg_m1; drec_sale=dsale-drec; output;
  end;
  keep gvkey fyear datadate sic2 invavg drec_sale ppeavg tacc_cont;
run;
data da_reg_oancf;
  set da_fit0;
  if not missing(roa) and not missing(ib) and not missing(oancf)
     and not missing(dsale) and not missing(drec) and not missing(ppeavg) then do;
    invavg=1/atavg_m1; drec_sale=dsale-drec; output;
  end;
  keep gvkey fyear datadate sic2 big4 big4_noaa big4_au9small curcd curcd_m1 curcd_m2 at at_m1 at_m2
       act lct dltt dlc lt ib ni sale rect ppent oancf xidoc prcc_f csho mkt log_assets aturn
       curr lev roa log_mkt roa_lag lev_lag curr_lag roa_m1 invavg dsale drec drec_sale ppeavg tacc_oancf;
run;

proc sort data=da_reg_cont; by fyear sic2; run;
proc sort data=da_reg_cont_raw; by fyear sic2; run;
proc sort data=da_reg_oancf; by fyear sic2; run;
ods exclude all;
ods output ANOVA=da_anova NObs=da_nobs;
proc reg data=da_reg_cont outest=da_parm rsquare;
  by fyear sic2;
  model tacc_cont=invavg drec_sale ppeavg;
  output out=da_res r=pre_cont h=hatwin;
quit;
ods output ANOVA=da_raw_anova NObs=da_raw_nobs;
proc reg data=da_reg_cont_raw outest=da_raw_parm rsquare;
  by fyear sic2;
  model tacc_cont=invavg drec_sale ppeavg;
  output out=da_raw_res r=pre_cont_raw h=hatraw;
quit;
ods output ANOVA=dao_anova NObs=dao_nobs;
proc reg data=da_reg_oancf outest=dao_parm rsquare;
  by fyear sic2;
  model tacc_oancf=invavg drec_sale ppeavg;
  output out=dao_res r=pre_oancf;
quit;
ods exclude none;

proc sql;
  create table da_fullrank as
    select fyear,sic2,max(df) as model_df from da_anova
    where upcase(source)='MODEL' group by fyear,sic2 having calculated model_df=3;
  create table da_raw_fullrank as
    select fyear,sic2,max(df) as model_df from da_raw_anova
    where upcase(source)='MODEL' group by fyear,sic2 having calculated model_df=3;
  create table dao_fullrank as
    select fyear,sic2,max(df) as model_df from dao_anova
    where upcase(source)='MODEL' group by fyear,sic2 having calculated model_df=3;
  create table da_ok as select r.* from da_res as r inner join da_fullrank as a
    on r.fyear=a.fyear and r.sic2=a.sic2;
  create table da_raw_ok as select r.* from da_raw_res as r inner join da_raw_fullrank as a
    on r.fyear=a.fyear and r.sic2=a.sic2;
  create table da_both as
    select w.*,r.pre_cont_raw from da_ok as w left join da_raw_ok as r
      on w.gvkey=r.gvkey and w.fyear=r.fyear;
  create table dao_ok as select r.* from dao_res as r inner join dao_fullrank as a
    on r.fyear=a.fyear and r.sic2=a.sic2;
  select count(*) as source_winsor_groups format=comma10.,
         min(_RSQ_) as min_r2 format=8.4,median(_RSQ_) as med_r2 format=8.4,
         max(_RSQ_) as max_r2 format=8.4,max(_RMSE_) as max_rmse format=12.4
    from da_parm where _type_='PARMS';
  select count(*) as raw_groups format=comma10.,
         min(_RSQ_) as min_r2 format=8.4,median(_RSQ_) as med_r2 format=8.4,
         max(_RSQ_) as max_r2 format=8.4,max(_RMSE_) as max_rmse format=12.4
    from da_raw_parm where _type_='PARMS';
quit;
proc univariate data=da_reg_cont noprint;
  var invavg drec_sale ppeavg tacc_cont;
  output out=da_ratio_profile pctlpts=50 90 99 pctlpre=IV DS PP TA
    pctlname=P50 P90 P99 max=IVMAX DSMAX PPMAX TAMAX;
run;
proc univariate data=da_res noprint;
  var hatwin;
  output out=da_hat_profile pctlpts=50 90 99 99.9 pctlpre=H pctlname=P50 P90 P99 P999 max=HMAX;
run;
proc univariate data=da_raw_res noprint;
  var hatraw;
  output out=da_raw_hat_profile pctlpts=50 90 99 99.9 pctlpre=H pctlname=P50 P90 P99 P999 max=HMAX;
run;
proc print data=da_ratio_profile noobs; run;
proc print data=da_hat_profile noobs; run;
proc print data=da_raw_hat_profile noobs; run;

proc sort data=da_both out=da_roa_sort; by fyear sic2 roa gvkey; run;
data da_prev;
  set da_roa_sort; by fyear sic2;
  prev_roa=lag(roa); prev_res=lag(pre_cont); prev_res_raw=lag(pre_cont_raw); prev_gv=lag(gvkey);
  if first.sic2 then call missing(prev_roa,prev_res,prev_res_raw,prev_gv);
  keep gvkey fyear sic2 roa roa_m1 prev_roa prev_res prev_res_raw prev_gv pre_cont pre_cont_raw log_assets aturn curr lev log_mkt
       roa_lag lev_lag curr_lag big4 big4_noaa big4_au9small curcd curcd_m1 curcd_m2;
run;
proc sort data=da_both out=da_roa_rev; by fyear sic2 descending roa descending gvkey; run;
data da_next;
  set da_roa_rev; by fyear sic2;
  next_roa=lag(roa); next_res=lag(pre_cont); next_res_raw=lag(pre_cont_raw); next_gv=lag(gvkey);
  if first.sic2 then call missing(next_roa,next_res,next_res_raw,next_gv);
  keep gvkey fyear sic2 next_roa next_res next_res_raw next_gv;
run;
proc sort data=da_prev; by gvkey fyear; run;
proc sort data=da_next; by gvkey fyear; run;
data da_match0;
  length match_gv $6;
  merge da_prev(in=a) da_next; by gvkey fyear; if a;
  call missing(match_gv,match_pre,match_pre_raw); dist_prev=.; dist_next=.;
  if not missing(prev_gv) and not missing(prev_roa) and prev_gv ne gvkey then dist_prev=abs(roa-prev_roa);
  if not missing(next_gv) and not missing(next_roa) and next_gv ne gvkey then dist_next=abs(roa-next_roa);
  if not missing(dist_prev) and (missing(dist_next) or dist_prev<dist_next or
      (dist_prev=dist_next and prev_gv<next_gv)) then do; match_gv=prev_gv; match_pre=prev_res; match_pre_raw=prev_res_raw; end;
  else if not missing(dist_next) then do; match_gv=next_gv; match_pre=next_res; match_pre_raw=next_res_raw; end;
  if not missing(match_gv) and match_gv ne gvkey then do;
    da=abs(pre_cont-match_pre);
    if not missing(pre_cont_raw) and not missing(match_pre_raw) then da_rawstage=abs(pre_cont_raw-match_pre_raw);
  end;
run;

proc sort data=dao_ok out=dao_roa_sort; by fyear sic2 roa gvkey; run;
data dao_prev;
  set dao_roa_sort; by fyear sic2;
  prev_roa=lag(roa); prev_res=lag(pre_oancf); prev_gv=lag(gvkey);
  if first.sic2 then call missing(prev_roa,prev_res,prev_gv);
  keep gvkey fyear roa pre_oancf prev_roa prev_res prev_gv;
run;
proc sort data=dao_ok out=dao_roa_rev; by fyear sic2 descending roa descending gvkey; run;
data dao_next;
  set dao_roa_rev; by fyear sic2;
  next_roa=lag(roa); next_res=lag(pre_oancf); next_gv=lag(gvkey);
  if first.sic2 then call missing(next_roa,next_res,next_gv);
  keep gvkey fyear next_roa next_res next_gv;
run;
proc sort data=dao_prev; by gvkey fyear; run;
proc sort data=dao_next; by gvkey fyear; run;
data dao_match0;
  length match_gv_o $6;
  merge dao_prev(in=a) dao_next; by gvkey fyear; if a;
  call missing(match_gv_o,match_oancf); dist_prev=.; dist_next=.;
  if not missing(prev_gv) and not missing(prev_roa) and prev_gv ne gvkey then dist_prev=abs(roa-prev_roa);
  if not missing(next_gv) and not missing(next_roa) and next_gv ne gvkey then dist_next=abs(roa-next_roa);
  if not missing(dist_prev) and (missing(dist_next) or dist_prev<dist_next or
      (dist_prev=dist_next and prev_gv<next_gv)) then do; match_gv_o=prev_gv; match_oancf=prev_res; end;
  else if not missing(dist_next) then do; match_gv_o=next_gv; match_oancf=next_res; end;
  if not missing(match_gv_o) and match_gv_o ne gvkey then da_oancf=abs(pre_oancf-match_oancf);
run;
proc sort data=dao_match0; by gvkey fyear; run;
proc sql;
  create table dao_match1 as
    select d.gvkey,d.fyear,d.da_oancf,d.match_gv_o,a.sic2,a.big4,a.big4_noaa,a.big4_au9small,
           a.curcd,a.curcd_m1,a.curcd_m2,a.log_assets,a.aturn,a.curr,a.lev,a.roa,
           a.log_mkt,a.roa_lag,a.lev_lag,a.curr_lag,a.roa_m1
    from dao_match0 as d inner join ann1_da as a on d.gvkey=a.gvkey and d.fyear=a.fyear
    where a.fyear between 1988 and 2006 and 100<=a.sich<=9899 and not (6000<=a.sich<=6999);
quit;
data dao_match1;
  set dao_match1;
  if missing(big4) or missing(da_oancf) or missing(log_mkt) or missing(roa_lag) or missing(lev_lag) or missing(curr_lag) then delete;
  if missing(log_assets) or missing(aturn) or missing(curr) or missing(lev) or missing(roa) then delete;
  if curcd ne 'USD' or curcd_m1 ne 'USD' or curcd_m2 ne 'USD' then delete;
run;
proc sort data=da_match0; by gvkey fyear; run;
data da_match1;
  merge da_match0(in=a) dao_match0(keep=gvkey fyear da_oancf match_gv_o); by gvkey fyear;
  if a;
  if missing(big4) or missing(da) or missing(log_mkt) or missing(roa_lag) or missing(lev_lag) or missing(curr_lag) then delete;
  if missing(log_assets) or missing(aturn) or missing(curr) or missing(lev) or missing(roa) then delete;
  if curcd ne 'USD' or curcd_m1 ne 'USD' or curcd_m2 ne 'USD' then delete;
  label da='ADA' da_oancf='ADA using OANCF' big4='BIG4' log_mkt='LOG_MKT'
        roa_lag='ROA lagged' lev_lag='LEV lagged' curr_lag='CURR lagged';
run;
proc sql;
  select fyear,count(*) as complete_n format=comma12.,
         sum(big4=1) as big4_n format=comma12.,sum(big4=0) as nonbig_n format=comma12.,
         sum(missing(da_oancf)) as no_oancf_variant format=comma12.
    from da_match1 group by fyear order by fyear;
  select count(*) as da_n format=comma14.,count(distinct match_gv) as distinct_roa_targets format=comma14.,
         sum(match_gv=gvkey) as self_matches format=comma14. from da_match1;
  select count(*) as oancf_n format=comma14.,count(distinct match_gv_o) as distinct_oancf_targets format=comma14.,
         sum(match_gv_o=gvkey) as self_matches format=comma14. from dao_match1;
quit;
proc sort data=da_match1; by gvkey fyear; run;
proc sort data=dao_match1; by gvkey fyear; run;
data work.da_reg;
  merge da_match1(in=a) dao_match1(in=b); by gvkey fyear;
  if a or b;
  keep gvkey fyear sic2 big4 big4_noaa big4_au9small da da_rawstage da_oancf log_assets aturn curr lev roa log_mkt
       roa_lag lev_lag curr_lag roa_m1;
run;

data ccm0;
  set ccmin.&ccmmem(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
  if upcase(linktype) in ('LC','LU') and upcase(linkprim) in ('P','C');
  if missing(gvkey) or missing(lpermno) then delete;
run;

proc sql;
  create table ccm_date as
    select distinct a.gvkey,a.fyear,a.datadate,l.lpermno as permno
    from audited as a inner join ccm0 as l on a.gvkey=l.gvkey
    where a.fyear between 1984 and 2008
      and (l.linkdt=.B or l.linkdt<=a.datadate)
      and (l.linkenddt=.E or l.linkenddt>=a.datadate);
  create table ccm_count as
    select gvkey,fyear,count(distinct permno) as npermno
    from ccm_date group by gvkey,fyear;
  create table ccm_one as
    select d.* from ccm_date as d inner join ccm_count as c
      on d.gvkey=c.gvkey and d.fyear=c.fyear where c.npermno=1;
quit;

data ibhist;
  set iclin.&icmem(keep=ticker permno ncusip sdate edate score);
  ticker=upcase(strip(ticker));
  ncusip=upcase(strip(ncusip));
  if missing(ticker) or missing(permno) or missing(sdate) or missing(edate) or missing(score) then delete;
run;

data msf0;
  set msfin.&msmem(keep=permno permco cusip date prc ret retx shrout cfacpr cfacshr);
  if date>='01JAN1984'd and date<='31DEC2008'd;
  mth=intnx('month',date,0,'b');
run;
proc sort data=msf0; by permno date; run;
data msf;
  set msf0;
  by permno;
  lagcf=lag(cfacshr);
  lagpr=lag(cfacpr);
  if first.permno then call missing(lagcf,lagpr);
  splitm=.; splitshr=.; splitpr=.;
  if not missing(lagcf) and not missing(cfacshr) then do;
    splitshr=0;
    if cfacshr ne lagcf then splitshr=1;
  end;
  if not missing(lagpr) and not missing(cfacpr) then do;
    splitpr=0;
    if cfacpr ne lagpr then splitpr=1;
  end;
  if splitshr=1 or splitpr=1 then splitm=1;
  else if splitshr=0 and splitpr=0 then splitm=0;
run;

data msi;
  set mkt.msi(keep=date vwretd ewretd);
  if date>='01JAN1985'd and date<='31DEC2008'd;
run;
proc sql;
  create table mret as select a.permno,a.date,a.mth,a.prc,a.ret,a.shrout,a.cfacpr,a.cfacshr,a.splitm,a.splitshr,a.splitpr,
         b.vwretd,b.ewretd
    from msf as a left join msi as b on a.date=b.date;
quit;

proc sql;
  create table ccm_t as select distinct gvkey,fyear,datadate,permno
    from ccm_one where fyear between 1988 and 2007;
  create table beta_m0 as
    select c.gvkey,c.fyear,c.datadate,c.permno,m.date,m.ret,m.vwretd,m.ewretd
    from ccm_t as c inner join mret as m on c.permno=m.permno
    where intck('month',c.datadate,m.date) between -35 and 0
      and not missing(m.ret) and not missing(m.vwretd) and not missing(m.ewretd);
  create table beta_n as select gvkey,fyear,count(distinct date) as nmonth
    from beta_m0 group by gvkey,fyear having calculated nmonth=36;
  create table beta_m as select m.* from beta_m0 as m inner join beta_n as n
    on m.gvkey=n.gvkey and m.fyear=n.fyear;
quit;

proc sort data=beta_m; by gvkey fyear date; run;
proc reg data=beta_m outest=beta_vw noprint;
  by gvkey fyear;
  model ret=vwretd;
quit;
proc reg data=beta_m outest=beta_ew noprint;
  by gvkey fyear;
  model ret=ewretd;
quit;
data beta_vw1; set beta_vw; if _type_='PARMS'; beta_vw=vwretd; keep gvkey fyear beta_vw; run;
data beta_ew1; set beta_ew; if _type_='PARMS'; beta_ew=ewretd; keep gvkey fyear beta_ew; run;

proc sql;
  create table fye_price as
    select c.gvkey,c.fyear,c.datadate,c.permno,m.date,m.prc,m.cfacpr,m.cfacshr,m.splitm,m.splitshr,m.splitpr,
           m.shrout,m.ret,m.vwretd,m.ewretd
    from ccm_t as c inner join mret as m on c.permno=m.permno
    where intck('month',c.datadate,m.date)=0;
  create table fye_price_n as select gvkey,fyear,count(*) as nprice
    from fye_price group by gvkey,fyear;
  create table fye_price1 as select p.* from fye_price as p inner join fye_price_n as n
    on p.gvkey=n.gvkey and p.fyear=n.fyear where n.nprice=1;
quit;

data sumraw;
  set unIn.&unmem(keep=ticker cusip statpers measure fiscalp estflag fpi numest meanest medest stdev fpedats usfirm curcode);
  ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip));
  if '01JAN1988'd<=statpers<='31DEC2008'd and usfirm=1 and upcase(strip(estflag))='P'
     and upcase(strip(fiscalp))='ANN' and upcase(strip(measure))='EPS' and upcase(strip(curcode))='USD'
     and not missing(ticker) and not missing(cusip) and not missing(fpedats)
     and not missing(meanest) and numest>0;
run;
data sumadj;
  set stsin.&stsmem(keep=ticker cusip statpers measure fiscalp estflag fpi numest meanest stdev fpedats usfirm curcode curr_act);
  ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip));
  if '01JAN1988'd<=statpers<='31DEC2008'd and usfirm=1 and upcase(strip(estflag))='P'
     and upcase(strip(fiscalp))='ANN' and upcase(strip(measure))='EPS' and upcase(strip(curcode))='USD'
     and upcase(strip(curr_act))='USD' and not missing(ticker) and not missing(cusip)
     and not missing(fpedats) and not missing(meanest) and numest>0;
run;

proc sort data=sumraw noduprecs; by ticker statpers fpedats fpi meanest stdev numest cusip; run;
proc sort data=sumadj noduprecs; by ticker statpers fpedats fpi meanest stdev numest cusip; run;
proc sql;
  create table sum_raw_key0 as
    select ticker,cusip,statpers,fiscalp,fpedats,fpi,
           min(meanest) as eps_raw,max(meanest) as eps_raw_max,
           min(stdev) as sd_raw,max(stdev) as sd_raw_max,
           min(numest) as n_raw,max(numest) as n_raw_max,count(*) as nraw
    from sumraw group by ticker,cusip,statpers,fiscalp,fpedats,fpi;
  create table sum_raw_key as select * from sum_raw_key0
    where eps_raw=eps_raw_max and sd_raw=sd_raw_max and n_raw=n_raw_max;
  create table sum_adj_key0 as
    select ticker,cusip,statpers,fiscalp,fpedats,fpi,
           min(meanest) as eps_adj,max(meanest) as eps_adj_max,
           min(stdev) as sd_adj,max(stdev) as sd_adj_max,
           min(numest) as n_adj,max(numest) as n_adj_max,count(*) as nadj
    from sumadj group by ticker,cusip,statpers,fiscalp,fpedats,fpi;
  create table sum_link0 as
    select distinct s.*,h.permno,h.score
    from sum_raw_key as s inner join ibhist as h on s.ticker=h.ticker
      and s.cusip=h.ncusip and h.sdate<=s.statpers and h.edate>=s.statpers;
  create table sum_best0 as
    select ticker,statpers,fpedats,fpi,min(score) as bestscore
    from sum_link0 group by ticker,statpers,fpedats,fpi;
  create table sum_best as
    select a.ticker,a.statpers,a.fpedats,a.fpi,a.bestscore,count(distinct b.permno) as npermno
    from sum_best0 as a inner join sum_link0 as b
      on a.ticker=b.ticker and a.statpers=b.statpers and a.fpedats=b.fpedats
       and a.fpi=b.fpi and a.bestscore=b.score
    group by a.ticker,a.statpers,a.fpedats,a.fpi,a.bestscore;
  create table sum_link as
    select distinct a.* from sum_link0 as a inner join sum_best as b
      on a.ticker=b.ticker and a.statpers=b.statpers and a.fpedats=b.fpedats
        and a.fpi=b.fpi and a.score=b.bestscore and b.npermno=1;
  create table sum_fye as
    select c.gvkey,c.fyear,c.datadate,c.permno,s.ticker,s.cusip,s.statpers,s.fpi,s.fpedats,
           s.eps_raw,s.sd_raw,s.n_raw,a.eps_adj,a.eps_adj_max,a.sd_adj,a.sd_adj_max,a.n_adj,
           intck('month',c.datadate,s.fpedats) as hor
    from ccm_t as c inner join sum_link as s on c.permno=s.permno
      left join sum_adj_key0 as a on s.ticker=a.ticker and s.cusip=a.cusip
       and s.statpers=a.statpers and s.fpedats=a.fpedats and s.fpi=a.fpi
    where year(s.statpers)=year(c.datadate) and month(s.statpers)=month(c.datadate)
      and s.statpers<=intnx('month',c.datadate,0,'end')
      and (s.fpedats=intnx('month',c.datadate,12,'same')
           or s.fpedats=intnx('month',c.datadate,24,'same'));
  create table sum12 as select * from sum_fye where hor=12;
  create table sum24 as select * from sum_fye where hor=24;
  create table sum_pair0 as
    select a.gvkey,a.fyear,a.datadate,a.permno,a.ticker,a.statpers,
           min(a.eps_raw) as eps1,max(a.eps_raw) as eps1max,
           min(b.eps_raw) as eps2,max(b.eps_raw) as eps2max,
           min(a.sd_raw) as sd1,max(a.sd_raw) as sd1max,
           min(a.eps_adj) as adj1,max(a.eps_adj) as adj1max,
           min(b.eps_adj) as adj2,max(b.eps_adj) as adj2max,
           min(a.fpi) as fpi1,max(a.fpi) as fpi1max,
           min(b.fpi) as fpi2,max(b.fpi) as fpi2max,
           max(a.n_raw) as n1,max(b.n_raw) as n2,count(*) as npairs
    from sum12 as a inner join sum24 as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.permno=b.permno
        and a.ticker=b.ticker and a.statpers=b.statpers
    group by a.gvkey,a.fyear,a.datadate,a.permno,a.ticker,a.statpers;
  create table sum_pair1 as select * from sum_pair0
    where eps1=eps1max and eps2=eps2max and sd1=sd1max
      and fpi1=fpi1max and fpi2=fpi2max;
  create table sum_latest as
    select gvkey,fyear,max(statpers) as statpers format=date9.
    from sum_pair1 group by gvkey,fyear;
  create table rpeg_sum0 as
    select a.* from sum_pair1 as a inner join sum_latest as l
      on a.gvkey=l.gvkey and a.fyear=l.fyear and a.statpers=l.statpers;
  create table rpeg_latest_count as
    select gvkey,fyear,count(*) as nlatest,count(distinct ticker) as nticker
    from rpeg_sum0 group by gvkey,fyear;
  create table rpeg_sum_one as
    select a.* from rpeg_sum0 as a inner join rpeg_latest_count as c
      on a.gvkey=c.gvkey and a.fyear=c.fyear where c.nlatest=1 and c.nticker=1;
  create table rpeg_price0 as
    select s.*,p.prc,p.date as quote_date,p.cfacpr,p.cfacshr,p.splitm,p.splitshr
    from rpeg_sum_one as s inner join fye_price1 as p
      on s.gvkey=p.gvkey and s.fyear=p.fyear and s.permno=p.permno
      and intck('month',s.statpers,p.date)=0;
  create table rpeg_price as
    select p.*,abs(p.prc) as px
    from rpeg_price0 as p
    where p.prc is not missing and p.prc ne 0
      and (p.splitshr=0 or p.statpers=p.quote_date);
  select count(*) as same_month_quote_rows format=comma14.,
         sum(missing(prc)) as missing_quote_n format=comma14.,
         sum(missing(splitshr) and statpers ne quote_date) as factor_unknown_n format=comma14.,
         sum(splitshr=1 and statpers ne quote_date) as split_interval_unknown_n format=comma14.,
         sum(splitshr=1 and statpers=quote_date) as exact_date_split_n format=comma14.
    from rpeg_price0;
  select count(*) as accepted_quote_rows format=comma14. from rpeg_price;
  create table rpeg_base as
    select a.*,b.beta_vw,e.beta_ew,c.log_assets,c.aturn,c.curr,c.lev,c.roa,
           c.log_mkt,c.mkt,c.atavg_m1,c.dltt,c.dlc,c.ceq,c.big4,c.big4_noaa,c.big4_au9small,c.sic2,c.curcd,
           c.date_m1,c.at_m1,c.at_m2
    from rpeg_price as a
      inner join ann1 as c on a.gvkey=c.gvkey and a.fyear=c.fyear and a.datadate=c.datadate
      left join beta_vw1 as b on a.gvkey=b.gvkey and a.fyear=b.fyear
      left join beta_ew1 as e on a.gvkey=e.gvkey and a.fyear=e.fyear;
quit;

data rpeg0;
  set rpeg_base;
  gap1=.; gap2=.;
  if not missing(adj1) and not missing(eps1) then gap1=abs(adj1-eps1);
  if not missing(adj2) and not missing(eps2) then gap2=abs(adj2-eps2);
  if eps1>0 and eps2>eps1 and px>0 and not missing(beta_vw) and not missing(sd1) then do;
    rpeg=sqrt((eps2-eps1)/px);
    log_lev=.;
    if not missing(dltt) and not missing(dlc) and not missing(atavg_m1) and atavg_m1>0 and dltt+dlc>0 then log_lev=log((dltt+dlc)/atavg_m1);
    if ceq>0 and mkt>0 then log_btm=log(ceq/mkt);
    growth=(eps2-eps1)/eps1;
    var_raw=sd1;
    if eps1 ne 0 then var_cv=sd1/abs(eps1);
  end;
  if fyear<1988 or fyear>2006 then delete;
  if missing(big4) or missing(log_assets) or missing(aturn) or missing(curr) or missing(lev) or missing(roa)
      or missing(beta_vw) or missing(log_lev) or missing(var_raw) or missing(log_mkt) or missing(log_btm)
      or missing(growth) or missing(rpeg) or missing(sic2) then delete;
  label rpeg='RPEG' beta_vw='BETA' log_lev='LOG_LEV' var_raw='VAR'
        log_mkt='LOG_MKT' log_btm='LOG_BTM' growth='GRWTH' big4='BIG4';
run;

proc univariate data=rpeg0 noprint;
  var log_assets aturn curr lev roa beta_vw log_lev var_raw log_mkt log_btm growth rpeg;
  output out=rpcut pctlpts=1 99 pctlpre=AS AT CU LE RO BV LL VA LM LB GR RP pctlname=P1 P99;
run;
data rpeg1;
  if _n_=1 then set rpcut;
  set rpeg0;
  array x[12] log_assets aturn curr lev roa beta_vw log_lev var_raw log_mkt log_btm growth rpeg;
  array lo[12] ASP1 ATP1 CUP1 LEP1 ROP1 BVP1 LLP1 VAP1 LMP1 LBP1 GRP1 RPP1;
  array hi[12] ASP99 ATP99 CUP99 LEP99 ROP99 BVP99 LLP99 VAP99 LMP99 LBP99 GRP99 RPP99;
  do i=1 to 12;
    if not missing(x[i]) then do;
      if x[i]<lo[i] then x[i]=lo[i];
      else if x[i]>hi[i] then x[i]=hi[i];
    end;
  end;
  drop i;
run;

proc sql;
  select fyear,count(*) as complete_n format=comma12.,
         sum(big4=1) as big4_n format=comma12.,sum(big4=0) as nonbig_n format=comma12.,
         sum(fpi1 not in ('2','3') or fpi2 not in ('2','3')) as nonstandard_fpi format=comma12.
    from rpeg1 group by fyear order by fyear;
  select count(*) as raw_rpeg_n format=comma14.,count(adj1) as adj_fy1_n format=comma14.,
         count(adj2) as adj_fy2_n format=comma14.,mean(gap1) as mean_abs_fy1_level_diff format=12.6,
         mean(gap2) as mean_abs_fy2_level_diff format=12.6 from rpeg0;
quit;
data work.rp_reg;
  set rpeg1;
  keep gvkey fyear sic2 big4 big4_noaa big4_au9small rpeg beta_vw beta_ew log_assets aturn curr lev roa
       log_lev var_raw var_cv log_mkt log_btm growth;
run;

proc sql;
  create table base_ac0 as
    select t.*,t1.datadate as datadate1,t1.ni as ni1,t1.at as at1,t1.act as act1,t1.lct as lct1,
           t1.dltt as dltt1,t1.dlc as dlc1,t1.lt as lt1,t1.ceq as ceq1,t1.seq as seq1,
           t1.prcc_f as prcc_f1,t1.csho as csho1,t1.curcd as curcd1,
           l1.permno as permno1,l0.permno as permno0
    from ann1 as t inner join audited as t1 on t.gvkey=t1.gvkey and t1.fyear=t.fyear+1
      inner join ccm_one as l0 on t.gvkey=l0.gvkey and t.fyear=l0.fyear
      inner join ccm_one as l1 on t1.gvkey=l1.gvkey and t1.fyear=l1.fyear and l0.permno=l1.permno
    where t.fyear between 1988 and 2006 and t.sich between 100 and 9899
      and not (6000<=t.sich<=6999) and t.curcd='USD' and t1.curcd='USD'
      and month(t1.datadate)=month(t.datadate)
      and intck('month',t.datadate,t1.datadate) between 10 and 14;
  create table std_hist as
    select t.gvkey,t.fyear,count(distinct c.fyear) as ny,count(c.ni) as nni,count(c.at) as nat,
           std(c.ni) as stdni,std(c.ni/c.at) as stdroa
    from audited as t inner join audited as c on t.gvkey=c.gvkey
       and c.fyear between t.fyear-4 and t.fyear
    where t.fyear between 1988 and 2006 and c.curcd='USD'
      and not missing(c.ni) and not missing(c.at) and c.at>0
    group by t.gvkey,t.fyear
    having calculated ny=5 and calculated nni=5 and calculated nat=5;
  create table accy_base as
    select a.*,s.stdni,s.stdroa
    from base_ac0 as a inner join std_hist as s on a.gvkey=s.gvkey and a.fyear=s.fyear;
quit;

data detu0;
  set aux.detU_epsus(keep=ticker cusip actdats analys measure fpi pdf value fpedats anndats usfirm curr currfl report_curr);
  ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip));
  if '01JAN1988'd<=anndats<='31DEC2008'd and usfirm=1 and upcase(strip(measure))='EPS' and fpi='1'
      and missing(currfl) and upcase(strip(report_curr))='USD'
      and not missing(ticker) and not missing(cusip) and not missing(analys)
      and not missing(fpedats) and not missing(value) and not missing(anndats);
run;

data detadj0;
  set detin.&detmem(keep=ticker cusip actdats analys measure fpi pdf value actual fpedats anndats
                    usfirm curr currfl curr_act report_curr);
  ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip));
  if '01JAN1988'd<=anndats<='31DEC2008'd and usfirm=1 and upcase(strip(measure))='EPS' and fpi='1'
      and missing(currfl) and upcase(strip(report_curr))='USD' and upcase(strip(curr_act))='USD'
      and not missing(ticker) and not missing(cusip) and not missing(analys)
      and not missing(fpedats) and not missing(value) and not missing(anndats);
run;

data actu0;
  set aux.actU_epsus(keep=ticker cusip measure pdicity pends anndats value usfirm curr_act);
  ticker=upcase(strip(ticker)); cusip=upcase(strip(cusip));
  if '01JAN1988'd<=anndats<='31DEC2008'd and usfirm=1 and upcase(strip(measure))='EPS'
      and upcase(strip(pdicity))='ANN' and upcase(strip(curr_act))='USD'
      and not missing(ticker) and not missing(cusip) and not missing(pends)
      and not missing(anndats) and not missing(value);
run;

proc sql;
  create table det_cand0 as
    select distinct d.*,h.permno,h.score
    from detu0 as d inner join ibhist as h
      on d.ticker=h.ticker and d.cusip=h.ncusip and h.sdate<=d.anndats and h.edate>=d.anndats;
  create table det_best0 as
    select ticker,cusip,anndats,actdats,analys,fpedats,pdf,fpi,value,min(score) as bestscore

    from det_cand0 group by ticker,cusip,anndats,actdats,analys,fpedats,pdf,fpi,value;
  create table det_best as
    select a.*,count(distinct d.permno) as npermno
    from det_best0 as a inner join det_cand0 as d
      on a.ticker=d.ticker and a.cusip=d.cusip and a.anndats=d.anndats and a.actdats=d.actdats
       and a.analys=d.analys and a.fpedats=d.fpedats and a.pdf=d.pdf and a.fpi=d.fpi
       and a.value=d.value and a.bestscore=d.score
    group by a.ticker,a.cusip,a.anndats,a.actdats,a.analys,a.fpedats,a.pdf,a.fpi,a.value,a.bestscore;
  create table det_link as
    select distinct d.* from det_cand0 as d inner join det_best as b
      on d.ticker=b.ticker and d.cusip=b.cusip and d.anndats=b.anndats and d.actdats=b.actdats
        and d.analys=b.analys and d.fpedats=b.fpedats and d.pdf=b.pdf and d.fpi=b.fpi
        and d.value=b.value and d.score=b.bestscore and b.npermno=1;
  create table act_cand0 as
    select distinct a.*,h.permno,h.score
    from actu0 as a inner join ibhist as h
      on a.ticker=h.ticker and a.cusip=h.ncusip and h.sdate<=a.anndats and h.edate>=a.anndats;
  create table act_best0 as
    select ticker,cusip,pends,anndats,value,min(score) as bestscore

    from act_cand0 group by ticker,cusip,pends,anndats,value;
  create table act_best as
    select a.*,count(distinct d.permno) as npermno
    from act_best0 as a inner join act_cand0 as d
      on a.ticker=d.ticker and a.cusip=d.cusip and a.pends=d.pends and a.anndats=d.anndats
       and a.value=d.value and a.bestscore=d.score
    group by a.ticker,a.cusip,a.pends,a.anndats,a.value,a.bestscore;
  create table act_link as
    select distinct a.* from act_cand0 as a inner join act_best as b
      on a.ticker=b.ticker and a.cusip=b.cusip and a.pends=b.pends and a.anndats=b.anndats
        and a.value=b.value and a.score=b.bestscore and b.npermno=1;
  create table act_first as
    select ticker,pends,min(anndats) as actdate format=date9.
    from act_link group by ticker,pends;
  create table act_one0 as
    select a.* from act_link as a inner join act_first as x
      on a.ticker=x.ticker and a.pends=x.pends and a.anndats=x.actdate;
  create table act_one as
    select ticker,pends,anndats as actdate,permno,min(value) as actual,max(value) as actualmax,
           count(distinct value) as nactual
    from act_one0 group by ticker,pends,anndats,permno;
  create table det_base as
    select b.gvkey,b.fyear,b.datadate,b.datadate1,b.permno0 as permno,
           d.ticker,d.analys,d.fpedats,d.anndats as estdate,d.actdats,d.fpi,d.pdf,d.value as value_raw,
           d.score,a.actdate,a.actual,a.actualmax,a.nactual,d.cusip
    from accy_base as b inner join det_link as d on d.permno=b.permno0
    inner join act_one as a on a.permno=b.permno0 and a.pends=d.fpedats and a.pends=b.datadate1
      and a.ticker=d.ticker
    where d.fpedats=b.datadate1
      and d.anndats>=intnx('month',a.actdate,-2,'same') and d.anndats<=a.actdate-3;
  create table det_latest as
    select gvkey,fyear,permno,ticker,analys,fpedats,actdate,max(estdate) as last_est format=date9.
    from det_base group by gvkey,fyear,permno,ticker,analys,fpedats,actdate;
  create table det_latest2 as
    select d.* from det_base as d inner join det_latest as l
      on d.gvkey=l.gvkey and d.fyear=l.fyear and d.permno=l.permno and d.ticker=l.ticker
        and d.analys=l.analys and d.fpedats=l.fpedats and d.actdate=l.actdate and d.estdate=l.last_est;
  create table det_latest_act as
    select gvkey,fyear,permno,ticker,analys,fpedats,actdate,max(actdats) as last_act format=date9.

    from det_latest2 group by gvkey,fyear,permno,ticker,analys,fpedats,actdate;
  create table det_latest3 as
    select d.* from det_latest2 as d inner join det_latest_act as l
      on d.gvkey=l.gvkey and d.fyear=l.fyear and d.permno=l.permno and d.ticker=l.ticker
       and d.analys=l.analys and d.fpedats=l.fpedats and d.actdate=l.actdate and d.actdats=l.last_act;
  create table det_tie as
    select gvkey,fyear,permno,ticker,analys,fpedats,actdate,count(distinct value_raw) as nvalue

    from det_latest3 group by gvkey,fyear,permno,ticker,analys,fpedats,actdate;
  create table det_selected as
    select d.* from det_latest3 as d inner join det_tie as t
      on d.gvkey=t.gvkey and d.fyear=t.fyear and d.permno=t.permno and d.ticker=t.ticker
        and d.analys=t.analys and d.fpedats=t.fpedats and d.actdate=t.actdate
    where t.nvalue=1;
quit;

proc sql;
  create table acc_price0 as
    select a.*,p.date as quote_date,p.prc,p.cfacpr,p.cfacshr,p.splitm,p.splitshr
    from accy_base as a inner join fye_price1 as p
      on a.gvkey=p.gvkey and a.fyear=p.fyear and a.permno0=p.permno;
  create table det_factor as
    select d.*,p.cfacshr as cfac_est,p.splitshr as split_est,p.date as estimate_quote_date,
           q.cfacshr as cfac_act,q.splitshr as split_act,q.date as actual_quote_date,
           f.cfacshr as cfac_fye,f.splitshr as split_fye,f.prc as price_fye,f.quote_date as quote_date
    from det_selected as d inner join acc_price0 as f
      on d.gvkey=f.gvkey and d.fyear=f.fyear and d.permno=f.permno0
    inner join mret as p on d.permno=p.permno and intck('month',d.estdate,p.date)=0
    inner join mret as q on d.permno=q.permno and intck('month',d.actdate,q.date)=0;
  select count(*) as detail_factor_keys format=comma14.,
         sum(missing(split_est) and estdate ne estimate_quote_date) as est_factor_unknown format=comma14.,
         sum(missing(split_act) and actdate ne actual_quote_date) as act_factor_unknown format=comma14.,
         sum(missing(split_fye) and datadate ne quote_date) as fye_factor_unknown format=comma14.,
         sum(split_est=1 and estdate ne estimate_quote_date) as est_split_interval_unknown format=comma14.,
         sum(split_act=1 and actdate ne actual_quote_date) as act_split_interval_unknown format=comma14.,
         sum(split_fye=1 and datadate ne quote_date) as fye_split_interval_unknown format=comma14.
    from det_factor;
  create table accy_sum0 as
    select d.gvkey,d.fyear,d.datadate,d.datadate1,d.permno,
           count(distinct d.analys) as nanalyst,count(*) as nrows,
           mean(d.value_raw*d.cfac_fye/d.cfac_est) as mean_forecast,
           min(d.actual*d.cfac_fye/d.cfac_act) as actual_t,
           max(d.actual*d.cfac_fye/d.cfac_act) as actual_tmax,
           count(distinct d.actual) as nactual,
           mean(d.actdate-d.estdate) as avg_horizon,
           max(d.price_fye) as price_fye,
           max(d.cfac_fye) as fcf,max(d.cfac_est) as max_ce,max(d.cfac_act) as max_ca,
           sum(d.split_est) as any_split_est,sum(d.split_act) as any_split_act,max(d.split_fye) as split_fye
    from det_factor as d
    where (d.split_est=0 or d.estdate=d.estimate_quote_date)
      and (d.split_act=0 or d.actdate=d.actual_quote_date)
      and (d.split_fye=0 or d.datadate=d.quote_date)
      and not missing(d.cfac_est) and not missing(d.cfac_act) and not missing(d.cfac_fye)
      and d.cfac_est>0 and d.cfac_act>0 and d.cfac_fye>0 and d.nactual=1
    group by d.gvkey,d.fyear,d.datadate,d.datadate1,d.permno;
  create table detadj_pair0 as
    select d.gvkey,d.fyear,d.datadate,d.datadate1,d.permno,d.ticker,d.cusip,d.analys,d.fpedats,d.fpi,d.pdf,
           d.estdate,d.actdats,d.actdate,d.cfac_est,d.cfac_act,d.cfac_fye,d.price_fye,
           d.value_raw,d.actual,
           min(a.value) as value_adj,max(a.value) as value_adjmax,count(distinct a.value) as nvaladj,
           min(a.actual) as actual_adj,max(a.actual) as actual_adjmax,count(distinct a.actual) as nactadj
    from det_factor as d left join detadj0 as a
      on d.ticker=a.ticker and d.cusip=a.cusip and d.analys=a.analys
       and d.estdate=a.anndats and d.actdats=a.actdats and d.fpedats=a.fpedats
       and d.fpi=a.fpi and d.pdf=a.pdf
    group by d.gvkey,d.fyear,d.datadate,d.datadate1,d.permno,d.ticker,d.cusip,d.analys,d.fpedats,d.fpi,d.pdf,
             d.estdate,d.actdats,d.actdate,d.cfac_est,d.cfac_act,d.cfac_fye,d.price_fye,d.value_raw,d.actual;
  create table detadj_pair1 as
    select *,
           value_raw*cfac_fye/cfac_est as forecast_raw_fye,
           actual*cfac_fye/cfac_act as actual_raw_fye,
           (actual*cfac_fye/cfac_act)/actual_adj as bridge_actual,
           abs(value_adj*cfac_fye-value_raw*cfac_fye/cfac_est) as adj_forecast_gap_naive,
           abs(actual_adj*cfac_fye-actual*cfac_fye/cfac_act) as adj_actual_gap_naive,
           value_adj*((actual*cfac_fye/cfac_act)/actual_adj) as forecast_adj_fye,
           actual_adj*((actual*cfac_fye/cfac_act)/actual_adj) as actual_adj_fye,
           abs(value_adj*((actual*cfac_fye/cfac_act)/actual_adj)-value_raw*cfac_fye/cfac_est) as adj_forecast_gap,
           abs(actual_adj*((actual*cfac_fye/cfac_act)/actual_adj)-actual*cfac_fye/cfac_act) as adj_actual_gap,
           ((actual*cfac_fye/cfac_act)/actual_adj)/cfac_fye as bridge_ratio
    from detadj_pair0
    where nvaladj=1 and nactadj=1 and not missing(value_adj) and not missing(actual_adj)
      and actual_adj ne 0 and not missing(cfac_est) and not missing(cfac_act) and not missing(cfac_fye)
      and cfac_est>0 and cfac_act>0 and cfac_fye>0;
  select count(*) as adjusted_pair_n format=comma14.,
         sum(adj_forecast_gap_naive<=.005) as forecast_gap_005_n format=comma14.,
         sum(adj_forecast_gap_naive<=.01) as forecast_gap_01_n format=comma14.,
         sum(adj_forecast_gap_naive<=.05) as forecast_gap_05_n format=comma14.,
         sum(adj_actual_gap_naive<=.005) as actual_gap_005_n format=comma14.,
         sum(adj_actual_gap_naive<=.01) as actual_gap_01_n format=comma14.,
         sum(adj_actual_gap_naive<=.05) as actual_gap_05_n format=comma14.
    from detadj_pair1;
  create table accy_adj0 as
    select gvkey,fyear,datadate,datadate1,permno,count(distinct analys) as nadj,
           mean(forecast_adj_fye) as mean_adj_forecast,
           min(actual_adj_fye) as actual_adj_t,
           max(actual_adj_fye) as actual_adj_tmax,
           count(distinct actual_adj_fye) as nactual_adj,
           mean(adj_forecast_gap) as adj_forecast_gap,
           mean(adj_actual_gap) as adj_actual_gap,
           mean(bridge_ratio) as mean_bridge_ratio,
           max(price_fye) as price_adj
    from detadj_pair1
    group by gvkey,fyear,datadate,datadate1,permno;
  create table accy_cov as
    select a.*,q.nadj,q.mean_adj_forecast,q.actual_adj_t,q.nactual_adj,q.adj_forecast_gap,q.adj_actual_gap,q.mean_bridge_ratio,
           b.ni as ni0,b.ni1,b.at1,b.act1,b.lct1,b.dltt1,b.dlc1,b.lt1,b.ceq1,b.seq1,
           b.prcc_f1,b.csho1,b.curcd1,b.big4,b.big4_noaa,b.big4_au9small,b.sich,b.sic2,b.log_assets,b.aturn,b.curr,b.lev,b.roa,
           b.log_mkt as log_mkt0,b.mkt as mkt0,b.stdni,b.stdroa,b.roa_m1
    from accy_sum0 as a inner join accy_base as b on a.gvkey=b.gvkey and a.fyear=b.fyear
      left join accy_adj0 as q on a.gvkey=q.gvkey and a.fyear=q.fyear;
  select fyear,count(*) as base_firms format=comma12.
    from accy_base group by fyear order by fyear;
  select fyear,count(*) as window_detail_rows format=comma12.,
         count(distinct analys) as window_analysts format=comma12.
    from det_base group by fyear order by fyear;
  select fyear,count(*) as selected_detail_rows format=comma12.,
         count(distinct analys) as selected_analysts format=comma12.
    from det_selected group by fyear order by fyear;
  select fyear,count(*) as accy_firm_years format=comma12.,mean(nanalyst) as mean_analysts format=8.2
    from accy_sum0 group by fyear order by fyear;
  select fyear,count(*) as adjusted_detail_firm_years format=comma12.,
         mean(nadj) as mean_adjusted_analysts format=8.2,mean(mean_bridge_ratio) as mean_bridge_ratio format=12.6
    from accy_adj0 group by fyear order by fyear;
quit;

proc univariate data=detadj_pair1 noprint;
  var adj_forecast_gap_naive adj_actual_gap_naive bridge_ratio;
  output out=adj_profile pctlpts=50 90 95 99
    pctlpre=FG AP BR pctlname=P50 P90 P95 P99 max=FGMAX APMAX BRMAX;
run;
proc print data=adj_profile noobs; run;

data accy0;
  set accy_cov;
  if not missing(price_fye) and abs(price_fye)>0 and not missing(mean_forecast) and not missing(actual_t) then do;
    accy=-abs(mean_forecast-actual_t)/abs(price_fye);
    el=actual_t;
  end;
  if not missing(ni0) and not missing(ni1) and mkt0>0 then do;
    surprise=(ni1-ni0)/mkt0;
    surprise_abs=abs(ni1-ni0)/mkt0;
  end;
  if not missing(ni1) then netloss=(ni1<0);
  if at1>0 and lct1>0 and not missing(ni1) and not missing(lt1) and not missing(act1) then
    zmij=-4.336-4.513*(ni1/at1)+5.679*(lt1/at1)+0.004*(act1/lct1);
  if at1>0 and lct1>0 and not missing(ni1) and not missing(dltt1) and not missing(dlc1) and not missing(act1) then
    zmij_funded=-4.336-4.513*(ni1/at1)+5.679*((dltt1+dlc1)/at1)+0.004*(act1/lct1);
  if avg_horizon>0 and nanalyst>0 then do;
    horizon=log(avg_horizon);
    nana=log(nanalyst);
  end;
  if not missing(stdni) then stdroe=stdni;
  if not missing(actual_adj_t) and not missing(mean_adj_forecast) and price_fye>0 and nactual_adj=1 then accy_adj=-abs(mean_adj_forecast-actual_adj_t)/abs(price_fye);
  if not missing(stdroa) then stdroa_alt=stdroa;
  log_mkt1=.;
  if not missing(prcc_f1) and not missing(csho1) and prcc_f1 ne 0 and csho1>0 then do;
    mkt1=abs(prcc_f1)*csho1;
    if mkt1>0 then log_mkt1=log(mkt1);
  end;
  if missing(big4) or missing(accy) or missing(log_assets) or missing(aturn) or missing(curr) or missing(lev) or missing(roa)
      or missing(log_mkt1) or missing(surprise) or missing(netloss) or missing(zmij) or missing(horizon)
      or missing(stdroe) or missing(nana) or missing(el) or missing(sic2) then delete;
  if missing(curcd1) or curcd1 ne 'USD' then delete;
  label accy='ACCY' big4='BIG4' log_mkt1='LOG_MKT at t plus 1' surprise='SURPRISE'
        netloss='NETLOSS' zmij='ZMIJ' horizon='HORIZON' stdroe='STDROE' nana='NANA' el='EL';
run;

proc univariate data=accy0 noprint;
  var log_assets aturn curr lev roa log_mkt1 surprise netloss zmij horizon stdroe nana el accy accy_adj;
  output out=accut pctlpts=1 99 pctlpre=AS AT CU LE RO LM SU NL ZM HO ST NA EL AC AJ pctlname=P1 P99;
run;
data accy1;
  if _n_=1 then set accut;
  set accy0;
  array x[15] log_assets aturn curr lev roa log_mkt1 surprise netloss zmij horizon stdroe nana el accy accy_adj;
  array lo[15] ASP1 ATP1 CUP1 LEP1 ROP1 LMP1 SUP1 NLP1 ZMP1 HOP1 STP1 NAP1 ELP1 ACP1 AJP1;
  array hi[15] ASP99 ATP99 CUP99 LEP99 ROP99 LMP99 SUP99 NLP99 ZMP99 HOP99 STP99 NAP99 ELP99 ACP99 AJP99;
  do i=1 to 15;
    if not missing(x[i]) then do;
      if x[i]<lo[i] then x[i]=lo[i];
      else if x[i]>hi[i] then x[i]=hi[i];
    end;
  end;
  drop i;
run;

proc sql;
  select fyear,count(*) as complete_n format=comma12.,
         sum(big4=1) as big4_n format=comma12.,sum(big4=0) as nonbig_n format=comma12.,
         sum(missing(zmij_funded)) as no_funded_variant format=comma12.
    from accy1 group by fyear order by fyear;
quit;
data work.ac_reg;
  set accy1;
  keep gvkey fyear sic2 big4 big4_noaa big4_au9small accy accy_adj adj_forecast_gap adj_actual_gap mean_bridge_ratio log_assets aturn curr lev roa log_mkt1
       surprise surprise_abs netloss zmij zmij_funded horizon stdroe stdroa_alt nana el;
run;

proc sort data=work.da_reg out=final_da; by gvkey fyear; run;
proc sort data=work.rp_reg out=final_rpeg; by gvkey fyear; run;
proc sort data=work.ac_reg out=final_accy; by gvkey fyear; run;
data outmain.main;
  merge final_da(in=a) final_rpeg(in=b) final_accy(in=c);
  by gvkey fyear;
  if a or b or c;
  da_ok=not missing(da);
  da_oancf_ok=not missing(da_oancf);
  rpeg_ok=not missing(rpeg);
  accy_ok=not missing(accy);
  label da_ok='Primary DA fit sample' da_oancf_ok='OANCF DA sample'
        rpeg_ok='RPEG fit sample' accy_ok='ACCY fit sample';
run;
proc sql;
  select count(*) as n format=comma14. from work.da_reg;
  select count(*) as n format=comma14. from work.rp_reg;
  select count(*) as n format=comma14. from work.ac_reg;
  select da_ok,da_oancf_ok,rpeg_ok,accy_ok,count(*) as n format=comma14.
    from outmain.main group by da_ok,da_oancf_ok,rpeg_ok,accy_ok order by da_ok,da_oancf_ok,rpeg_ok,accy_ok;
  select count(*) as adjusted_detail_pairs format=comma14.,mean(adj_forecast_gap) as mean_forecast_gap format=12.6,
         mean(adj_actual_gap) as mean_actual_gap format=12.6,mean(mean_bridge_ratio) as mean_bridge_ratio format=12.6
    from work.ac_reg where not missing(accy_adj);
  select pdf,count(*) as exact_detail_keys format=comma14.,
         sum(nvaladj=1 and nactadj=1) as unique_adjusted_keys format=comma14.
    from detadj_pair0 group by pdf order by pdf;
quit;
