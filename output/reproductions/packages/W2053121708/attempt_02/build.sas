options nodate nonumber msglevel=i errors=50;
%let root=%sysget(ACCTREPL_SAS_ROOT);
%let roster_file=%sysget(ACCTREPL_INPUT_1);
libname cna "&root./comp/d_na" access=readonly;
libname ce "&root./comp/execcomp" access=readonly;
libname frb "&root./frb" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname sec "&root./sec/common" access=readonly;
libname out "data";
filename rosterf "&roster_file";

data _null_;
  length path $2048;
  path=symget('roster_file');
  if fileexist(strip(path))=0 then do;
    put "ERROR: assigned Table 2 roster file is unavailable";
    abort cancel;
  end;
run;

data roster;
  length printed_firm_label $100;
  infile rosterf dsd firstobs=2 lrecl=32767 truncover;
  input case_id printed_firm_label :$100. first_alleged_fraud_year last_alleged_fraud_year;
  if case_id ne .;
  target_year=max(1992,first_alleged_fraud_year-1);
run;

%macro readproxy(case=,idx=);
data proxy_&case;
  length case_id 8 cik $10 filed $8 path $2048 line $32767;
  retain re_cik re_filed;
  if _n_=1 then do;
    re_cik=prxparse('/CENTRAL\s+INDEX\s+KEY:\s*0*([0-9]{1,10})/i');
    re_filed=prxparse('/FILED\s+AS\s+OF\s+DATE:\s*([0-9]{8})/i');
  end;
  case_id=&case;
  path="%sysget(ACCTREPL_INPUT_&idx)";
  if fileexist(strip(path)) then do;
    infile proxyref filevar=path end=eof lrecl=1048576 truncover;
    do until(eof);
      input line $char32767.;
      if missing(cik) and prxmatch(re_cik,line) then do;
        call prxposn(re_cik,1,pos,len);
        cik=put(input(substr(line,pos,len),best.),z10.);
      end;
      if missing(filed) and prxmatch(re_filed,line) then do;
        call prxposn(re_filed,1,pos,len);
        filed=substr(line,pos,len);
      end;
      if not missing(cik) and not missing(filed) then leave;
    end;
    if not missing(cik) then do;
      output;
      stop;
    end;
  end;
  keep case_id cik filed;
run;
%mend;
filename proxyref temp;
%readproxy(case=1,idx=12);
%readproxy(case=2,idx=13);
%readproxy(case=3,idx=14);
%readproxy(case=4,idx=15);
%readproxy(case=5,idx=16);
%readproxy(case=6,idx=17);
%readproxy(case=8,idx=18);
%readproxy(case=9,idx=19);
%readproxy(case=10,idx=20);
%readproxy(case=12,idx=21);
%readproxy(case=13,idx=22);
%readproxy(case=14,idx=23);
%readproxy(case=15,idx=24);
%readproxy(case=16,idx=25);
%readproxy(case=17,idx=26);
%readproxy(case=18,idx=27);
%readproxy(case=19,idx=28);
%readproxy(case=20,idx=29);
%readproxy(case=21,idx=30);
%readproxy(case=23,idx=31);
%readproxy(case=24,idx=32);
%readproxy(case=25,idx=33);
%readproxy(case=26,idx=34);
%readproxy(case=27,idx=35);
%readproxy(case=29,idx=36);
%readproxy(case=30,idx=37);
%readproxy(case=31,idx=38);
%readproxy(case=32,idx=39);
%readproxy(case=33,idx=40);
%readproxy(case=34,idx=41);
%readproxy(case=35,idx=42);
%readproxy(case=36,idx=43);
%readproxy(case=38,idx=44);
%readproxy(case=41,idx=45);
%readproxy(case=43,idx=46);
%readproxy(case=44,idx=47);
%readproxy(case=45,idx=48);
%readproxy(case=46,idx=49);
%readproxy(case=48,idx=50);
%readproxy(case=49,idx=51);
%readproxy(case=50,idx=52);
data proxy_heads;
  set proxy_:;
  cik_norm=put(input(strip(cik),best.),z10.);
run;
proc sort data=proxy_heads;
  by case_id;
run;
data wcik;
  set sec.wciklink_gvkey;
  cik_norm=put(input(strip(cik),best.),z10.);
  gvkey=strip(gvkey);
run;

data funda0;
  length gvkey $6;
  set cna.funda(keep=gvkey datadate fyear curcd sich at act capx oancf dlc dltt prcc_f csho seq ceq ni ib
                    sale aqs ebit lct re lt wcap indfmt datafmt consol popsrc
                    rename=(gvkey=gvkey_raw)
                    where=(fyear>=1989 and fyear<=2002 and indfmt='INDL' and datafmt='STD' and consol='C' and popsrc='D'));
  gvkey=substrn(strip(gvkey_raw),1,6);
  drop gvkey_raw;
run;
proc sort data=funda0;
  by gvkey fyear datadate;
run;
data funda;
  set funda0;
  by gvkey fyear;
  if last.fyear;
run;

data rates_daily;
  set frb.rates_daily(keep=date dgs7);
  if year(date)>=1991 and year(date)<=2004 and not missing(dgs7);
  rate_year=year(date);
run;
proc sort data=rates_daily;
  by rate_year date;
run;
data rates;
  set rates_daily;
  by rate_year;
  if last.rate_year;
  risk_log=log(1+dgs7/100);
  keep rate_year dgs7 risk_log;
run;
data exblack;
  set ce.ex_black(keep=year risk_free_rate);
  if year>=1992 and year<=2004;
  black_log=log(1+risk_free_rate/100);
run;
proc sql;
  create table rate_audit as
  select r.rate_year, r.dgs7, e.risk_free_rate,
         (r.dgs7=e.risk_free_rate) as exact_match
  from rates as r left join exblack as e
    on r.rate_year=e.year
  where r.rate_year>=1992 and r.rate_year<=2004;
quit;

proc sql;
  create table firm_year as
  select a.gvkey, a.fyear, a.datadate, a.sich, a.curcd as curcd_t,
         a.at, a.act, a.capx, a.oancf, a.dlc, a.dltt, a.prcc_f, a.csho,
         a.seq, a.ceq, a.ni, a.ib, a.sale, a.aqs, a.ebit, a.lct, a.re,
         a.lt, a.wcap,
         p1.curcd as curcd_l1, p1.act as act_l1, p1.capx as capx_l1,
         p1.sale as sale_l1,
         p2.curcd as curcd_l2, p2.capx as capx_l2,
         p3.curcd as curcd_l3, p3.capx as capx_l3,
         n1.curcd as curcd_f1, n1.aqs as aqs_f1
  from funda as a
  left join funda as p1 on a.gvkey=p1.gvkey and p1.fyear=a.fyear-1
  left join funda as p2 on a.gvkey=p2.gvkey and p2.fyear=a.fyear-2
  left join funda as p3 on a.gvkey=p3.gvkey and p3.fyear=a.fyear-3
  left join funda as n1 on a.gvkey=n1.gvkey and n1.fyear=a.fyear+1
  where a.fyear>=1992 and a.fyear<=2001;
quit;

data firm_controls0;
  set firm_year;
  length currency_ok 8 financing 8 leverage mve altman bm ep roa sales_growth freecash 8;
  currency_financial=(upcase(strip(curcd_t))='USD' and upcase(strip(curcd_l1))='USD'
                      and upcase(strip(curcd_l2))='USD' and upcase(strip(curcd_l3))='USD');
  /* Paper p. 14: missing item 249 is zero only for a present USD annual row. */
  currency_aqs_next=(upcase(strip(curcd_f1))='USD');
  aqs_next_missing=(currency_aqs_next and missing(aqs_f1));
  currency_ok=(currency_financial and currency_aqs_next);
  mve=prcc_f*csho;
  if nmiss(dlc,dltt,at)=0 and at>0 then leverage=(dlc+dltt)/at;
  if nmiss(at,wcap,re,ebit,lt,sale,mve)=0 and at>0 and lt>0 and mve>0 then
    altman=.104*(wcap/at*100)+.010*(re/at*100)+.106*(ebit/at*100)
            +.003*(mve/lt*100)-.169*(sale/at);
  if nmiss(seq,mve)=0 and mve>0 then bm=seq/mve;
  if nmiss(ni,mve)=0 and mve>0 then ep=ni/mve;
  if nmiss(ni,at)=0 and at>0 then roa=ni/at;
  if nmiss(sale,sale_l1)=0 and sale_l1>0 then sales_growth=(sale-sale_l1)/sale_l1;
  if nmiss(oancf,capx_l1,capx_l2,capx_l3,act_l1)=0 and act_l1>0 then
    freecash=(oancf-(capx_l1+capx_l2+capx_l3)/3)/act_l1;
  if not missing(freecash) then do;
    financing=(freecash<=-.5);
    financing_strict=(freecash<-.5);
    financing_equal=(freecash=-.5);
  end;
  currency_switch=(not missing(curcd_t) and not missing(curcd_l1) and
                   (upcase(strip(curcd_t)) ne upcase(strip(curcd_l1)) or
                    upcase(strip(curcd_l1)) ne upcase(strip(curcd_l2)) or
                    upcase(strip(curcd_l2)) ne upcase(strip(curcd_l3))));
  if currency_aqs_next then ma_next=(coalesce(aqs_f1,0)>0);
  if currency_aqs_next and not missing(aqs_f1) then ma_next_observed=(aqs_f1>0);
run;

data ann_top;
  set ce.anncomp(keep=gvkey execid year execrankann ceoann titleann becameceo
      shrown_excl_opts opt_unex_exer_num opt_unex_exer_est_val
      opt_unex_unexer_num opt_unex_unexer_est_val stock_unvest_num stock_unvest_val);
  where year>=1992 and year<=2002 and execrankann>=1 and execrankann<=5;
  length gvkey $6 execid $5;
  gvkey=strip(gvkey); execid=strip(execid);
  ceoann_flag=(upcase(strip(ceoann))='CEO');
  title_ceo_flag=(index(upcase(titleann),'CHIEF EXECUTIVE')>0
                  or indexw(upcase(titleann),'CEO')>0);
run;
proc sql;
  create table ann_all_counts as
  select gvkey,year,count(*) as ann_row_count,
         sum(case when execrankann>=1 and execrankann<=5 then 1 else 0 end) as ann_topfive_count,
         sum(case when missing(execrankann) then 1 else 0 end) as ann_unranked_count,
         sum(case when not missing(execrankann) and (execrankann<1 or execrankann>5) then 1 else 0 end)
             as ann_outside_rank_count
  from ce.anncomp
  where year>=1992 and year<=2002
  group by gvkey,year;
  create table ann_counts as
  select gvkey,year,sum(ceoann_flag) as ceoann_count,
         sum(title_ceo_flag) as title_ceo_count
  from ann_top
  group by gvkey,year;
  create table ann_resolved as
  select a.*,n.ceoann_count,n.title_ceo_count,
         x.ann_row_count,x.ann_topfive_count,x.ann_unranked_count,x.ann_outside_rank_count,
         case when n.ceoann_count=1 then a.ceoann_flag
              when n.ceoann_count=0 and n.title_ceo_count=1 then a.title_ceo_flag
              else 0 end as ceo_flag,
         case when n.ceoann_count=1 then 1
              when n.ceoann_count=0 and n.title_ceo_count=1 then 2
              else 0 end as ceo_ident_method
  from ann_top as a inner join ann_counts as n
    on a.gvkey=n.gvkey and a.year=n.year
  left join ann_all_counts as x on a.gvkey=x.gvkey and a.year=x.year;
quit;
data ann_resolved;
  set ann_resolved;
  title_upper=upcase(strip(titleann));
  chair_title_flag=(prxmatch('/(^|[^A-Z])(CHAIRPERSON|CHAIRWOMAN|CHAIRMAN|CHAIR|CHMN)([^A-Z]|$)/',title_upper)>0
                    and prxmatch('/(^|[^A-Z])(VICE|V)[[:space:].,-]*(CHAIRPERSON|CHAIRWOMAN|CHAIRMAN|CHAIR|CHMN)([^A-Z]|$)/',title_upper)=0
                    and (index(title_upper,'COMMITTEE')=0 or index(title_upper,'BOARD')>0));
  chair_flag=(ceo_flag=1 and chair_title_flag=1);
  if ceo_flag then do;
    if not missing(becameceo) then ceo_tenure=max(0,year-year(becameceo));
    else ceo_tenure=.;
    ceo_tenure_missing=missing(becameceo);
  end;
  else do;
    ceo_tenure=.;
    ceo_tenure_missing=.;
  end;
run;

data codir;
  set ce.codirfin(keep=gvkey year nummtgs bs_volatility bs_yield prccf fyr);
  where year>=1992 and year<=2002;
  length gvkey $6;
  gvkey=strip(gvkey);
run;
proc sort data=codir;
  by gvkey year;
run;
data codir;
  set codir;
  by gvkey year;
  if last.year;
run;

proc sql;
  create table grant_rows as
  select g.gvkey, g.execid, g.year, g.numsecur, g.expric, g.exdate, g.mktpric,
         f.prcc_f as spot, f.datadate as close_date,
         c.bs_volatility as sigma, c.bs_yield as yield_pct,r.risk_log
  from ce.stgrttab as g
  left join firm_controls0 as f on strip(g.gvkey)=f.gvkey and g.year=f.fyear
  left join codir as c on strip(g.gvkey)=c.gvkey and g.year=c.year
  left join rates as r on g.year=r.rate_year
  where g.year>=1992 and g.year<=2002;
quit;
data grant_calc;
  set grant_rows;
  length grant_bad 8;
  grant_bad=0;
  if missing(numsecur) or numsecur<0 or missing(close_date) or
     missing(expric) or expric<=0 or missing(exdate) or missing(spot) or spot<=0 or
     missing(sigma) or sigma<=0 or missing(yield_pct) or 1+yield_pct/100<=0 or
     missing(risk_log) then grant_bad=1;
  if grant_bad=0 and numsecur>0 then do;
    t=(exdate-close_date)/365.25;
    if t<=0 then grant_bad=1;
    else do;
      d=log(1+yield_pct/100);
      z=(log(spot/expric)+t*(risk_log-d+sigma*sigma/2))/(sigma*sqrt(t));
      delta=probnorm(z);
      grant_delta=exp(-d*t)*delta*(spot*.01)*numsecur/1000;
      intrinsic=max(spot-expric,0)*numsecur;
    end;
  end;
  if missing(grant_delta) then grant_delta=0;
  if missing(intrinsic) then intrinsic=0;
run;
proc sql;
  create table grant_sum as
  select g.gvkey, g.execid, g.year,
         sum(g.numsecur) as grant_num,
         sum(g.intrinsic) as grant_intrinsic,
         sum(g.grant_delta) as grant_delta,
         max(g.grant_bad) as grant_bad,
         count(*) as grant_rows
  from grant_calc as g
  group by g.gvkey,g.execid,g.year;
quit;

proc sql;
  create table manager_join as
  select a.gvkey,a.execid,a.year,a.execrankann,a.ceo_flag,a.chair_flag,
         a.ceoann_flag,a.title_ceo_flag,a.ceoann_count,a.title_ceo_count,a.ceo_ident_method,
         a.ann_row_count,a.ann_topfive_count,a.ann_unranked_count,a.ann_outside_rank_count,a.becameceo,
         a.ceo_tenure,a.ceo_tenure_missing,a.shrown_excl_opts,a.stock_unvest_num,
         a.opt_unex_exer_num,a.opt_unex_exer_est_val,
         a.opt_unex_unexer_num,a.opt_unex_unexer_est_val,
         c.prcc_f as prcc_f,c.datadate as close_date,f.bs_volatility,f.bs_yield,
         coalesce(g.grant_num,0) as grant_num,
         coalesce(g.grant_intrinsic,0) as grant_intrinsic,
         coalesce(g.grant_delta,0) as grant_delta,
         coalesce(g.grant_bad,0) as grant_bad,
         coalesce(g.grant_rows,0) as grant_rows,
         r.risk_log
  from ann_resolved as a
  left join firm_controls0 as c on a.gvkey=c.gvkey and a.year=c.fyear
  left join codir as f on a.gvkey=f.gvkey and a.year=f.year
  left join grant_sum as g on a.gvkey=g.gvkey and a.execid=g.execid and a.year=g.year
  left join rates as r on a.year=r.rate_year;
quit;
data manager_calc;
  set manager_join;
  length manager_ok 8;
  manager_ok=1;
  if nmiss(shrown_excl_opts,stock_unvest_num,opt_unex_exer_num,opt_unex_exer_est_val,
           opt_unex_unexer_num,opt_unex_unexer_est_val,prcc_f,bs_volatility,bs_yield,risk_log)>0 then manager_ok=0;
  if shrown_excl_opts<0 or stock_unvest_num<0 or opt_unex_exer_num<0 or opt_unex_unexer_num<0 or
     opt_unex_exer_est_val<0 or opt_unex_unexer_est_val<0 or prcc_f<=0 or bs_volatility<=0 or
     1+bs_yield/100<=0 then manager_ok=0;
  if (opt_unex_exer_num=0 and opt_unex_exer_est_val>0) or
     (opt_unex_unexer_num=0 and opt_unex_unexer_est_val>0) then manager_ok=0;
  if grant_bad=1 then manager_ok=0;
  new_unex=min(grant_num,opt_unex_unexer_num);
  new_ex=max(0,grant_num-new_unex);
  if grant_num>opt_unex_unexer_num+opt_unex_exer_num then manager_ok=0;
  old_unex=max(0,opt_unex_unexer_num-new_unex);
  old_ex=max(0,opt_unex_exer_num-new_ex);
  intrin_unex=0; intrin_ex=0;
  if grant_num>0 then do;
    intrin_unex=grant_intrinsic*(new_unex/grant_num);
    intrin_ex=grant_intrinsic*(new_ex/grant_num);
  end;
  oldval_unex=opt_unex_unexer_est_val-intrin_unex;
  oldval_ex=opt_unex_exer_est_val-intrin_ex;
  if old_unex>0 then do;
    oldstrike_unex=prcc_f-oldval_unex/old_unex;
    t_unex=9;
    if oldstrike_unex<=0 or oldval_unex<0 then manager_ok=0;
    else do;
      d=log(1+bs_yield/100);
      z=(log(prcc_f/oldstrike_unex)+t_unex*(risk_log-d+bs_volatility*bs_volatility/2))
         /(bs_volatility*sqrt(t_unex));
      delta_unex=probnorm(z);
      old_delta_unex=exp(-d*t_unex)*delta_unex*(prcc_f*.01)*old_unex/1000;
    end;
  end;
  if old_ex>0 then do;
    oldstrike_ex=prcc_f-oldval_ex/old_ex;
    t_ex=6;
    if oldstrike_ex<=0 or oldval_ex<0 then manager_ok=0;
    else do;
      d=log(1+bs_yield/100);
      z=(log(prcc_f/oldstrike_ex)+t_ex*(risk_log-d+bs_volatility*bs_volatility/2))
         /(bs_volatility*sqrt(t_ex));
      delta_ex=probnorm(z);
      old_delta_ex=exp(-d*t_ex)*delta_ex*(prcc_f*.01)*old_ex/1000;
    end;
  end;
  if missing(old_delta_ex) then old_delta_ex=0;
  if missing(old_delta_unex) then old_delta_unex=0;
  new_ex_delta=0;
  if grant_num>0 then new_ex_delta=grant_delta*(new_ex/grant_num);
  sensitivity=shrown_excl_opts*prcc_f*.01/1000+grant_delta+old_delta_ex+old_delta_unex;
  vested= max(shrown_excl_opts-stock_unvest_num,0)*prcc_f*.01/1000+new_ex_delta+old_delta_ex;
  vested_alt=shrown_excl_opts*prcc_f*.01/1000+new_ex_delta+old_delta_ex;
  sensitivity_alt=(shrown_excl_opts+stock_unvest_num)*prcc_f*.01/1000+grant_delta+old_delta_ex+old_delta_unex;
  if shrown_excl_opts<stock_unvest_num then stock_overlap_bad=1; else stock_overlap_bad=0;
  if manager_ok=0 then do; sensitivity=.; vested=.; sensitivity_alt=.; vested_alt=.; end;
run;
proc sql;
  create table exec_firmyear as
  select m.gvkey,m.year as fyear,
         count(*) as rank_rows,
         count(distinct m.execid) as distinct_execids,
         count(distinct m.execrankann) as distinct_ranks,
         min(m.execrankann) as min_rank,
         max(m.execrankann) as max_rank,
         max(m.ann_row_count) as ann_row_count,
         max(m.ann_topfive_count) as ann_topfive_count,
         max(m.ann_unranked_count) as ann_unranked_count,
         max(m.ann_outside_rank_count) as ann_outside_rank_count,
         sum(m.manager_ok) as manager_valid_rows,
         sum(m.sensitivity) as sensitivity,
         sum(m.vested) as vested,
         sum(m.sensitivity_alt) as sensitivity_alt,
         sum(m.vested_alt) as vested_alt,
         sum(m.chair_flag) as ceochair_sum,
         sum(m.ceo_flag) as ceo_count,
         max(m.ceoann_count) as ceoann_count,
         max(m.title_ceo_count) as title_ceo_count,
         max(m.ceo_ident_method) as ceo_ident_method,
         max(m.ceo_tenure) as ceo_tenure,
         max(m.ceo_tenure_missing) as ceo_tenure_missing,
         sum(m.stock_overlap_bad) as stock_overlap_rows,
         sum(m.grant_bad) as grant_bad_rows,
         sum(m.grant_rows) as grant_row_count,
         sum(m.grant_num) as grant_qty,
         sum(m.grant_rows=0) as managers_without_grant_rows,
         sum(m.grant_rows>0) as managers_with_grant_rows,
         sum(m.grant_rows>0 and m.grant_num=0) as managers_explicit_zero_qty
  from manager_calc as m
  group by m.gvkey,m.year;
quit;
data exec_firmyear;
  set exec_firmyear;
  manager_short_complete=(rank_rows>=1 and rank_rows<5 and distinct_execids=rank_rows and
    distinct_ranks=rank_rows and manager_valid_rows=rank_rows and min_rank=1 and max_rank=rank_rows and
    ann_row_count=rank_rows and ann_topfive_count=rank_rows and ann_unranked_count=0 and ann_outside_rank_count=0);
  if rank_rows=5 and distinct_execids=5 and distinct_ranks=5 and manager_valid_rows=5 then manager_complete=1;
  else manager_complete=0;
  manager_expanded_complete=(manager_complete=1 or manager_short_complete=1);
  if ceo_count=1 then do;
    ceochair=ceochair_sum;
    if ceo_tenure_missing=1 then ceo_tenure=0;
  end;
  else do;
    ceochair=.;
    ceo_tenure_missing=.;
  end;
run;

proc sql;
  create table first_crsp_date as
  select n.permno,min(n.namedt) as first_trade_date format=yymmdd10.
  from crsp.dsenames as n
  where not missing(n.namedt)
  group by n.permno;
  create table ccm_at_date as
  select f.gvkey,f.fyear,f.datadate,
         count(distinct n.permno) as n_active_permno,
         min(h.first_trade_date) as candidate_first_trade_date format=yymmdd10.
  from firm_controls0 as f
  left join ccm.ccmxpf_linktable as l
    on strip(f.gvkey)=strip(l.gvkey) and l.linkprim in ('P','C')
       and l.linktype in ('LC','LU')
       and l.linkdt<=f.datadate and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  left join crsp.dsenames as n
    on l.lpermno=n.permno and n.namedt<=f.datadate
       and (missing(n.nameendt) or n.nameendt>=f.datadate)
  left join first_crsp_date as h on l.lpermno=h.permno
  group by f.gvkey,f.fyear,f.datadate;
quit;
data age;
  set ccm_at_date;
  if n_active_permno=1 then first_trade_date=candidate_first_trade_date;
  else first_trade_date=.;
  if n_active_permno=1 and not missing(first_trade_date) then firm_age=year(datadate)-year(first_trade_date);
run;
proc sql;
  create table missing_bsvol_links as
  select f.gvkey,f.fyear,f.datadate,l.lpermno
  from firm_controls0 as f
  left join codir as c on f.gvkey=c.gvkey and f.fyear=c.year
  inner join ccm.ccmxpf_linktable as l
    on strip(f.gvkey)=strip(l.gvkey) and l.linkprim in ('P','C') and l.linktype in ('LC','LU')
       and l.linkdt<=f.datadate and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  where missing(c.bs_volatility);
  create table missing_bsvol_returns as
  select v.gvkey,v.fyear,v.datadate,v.lpermno,m.date,m.ret
  from missing_bsvol_links as v
  inner join crsp.msf as m
    on v.lpermno=m.permno and m.date<=v.datadate
       and m.date>intnx('month',v.datadate,-60,'end');
  create table crsp_vol_check as
  select r.gvkey,r.fyear,r.lpermno,count(r.ret) as ret_months,std(r.ret) as crsp_sd60
  from missing_bsvol_returns as r
  group by r.gvkey,r.fyear,r.lpermno;
quit;

proc sql;
  create table panel0 as
  select f.gvkey,f.fyear,f.datadate,f.sich,f.curcd_t,f.curcd_l1,f.curcd_l2,f.curcd_l3,f.curcd_f1,
         f.currency_ok,f.currency_financial,f.currency_aqs_next,f.currency_switch,
         f.aqs_next_missing,f.ma_next_observed,
         f.financing,f.financing_strict,f.financing_equal,
         f.leverage,f.mve,f.altman,f.bm,f.ep,f.roa,f.sales_growth,
         f.freecash,f.ma_next,f.at,
         e.sensitivity,e.vested,e.sensitivity_alt,e.vested_alt,e.manager_complete,
         e.rank_rows,e.distinct_execids,e.distinct_ranks,e.min_rank,e.max_rank,e.manager_valid_rows,
         e.ann_row_count,e.ann_topfive_count,e.ann_unranked_count,e.ann_outside_rank_count,
         e.manager_short_complete,e.manager_expanded_complete,e.ceochair,e.ceo_tenure,e.ceo_tenure_missing,
         e.ceo_count,e.ceoann_count,e.title_ceo_count,e.ceo_ident_method,
         e.grant_row_count,e.grant_qty,e.grant_bad_rows,
         e.managers_without_grant_rows,e.managers_with_grant_rows,e.managers_explicit_zero_qty,
         c.nummtgs as nummtgs,c.bs_volatility as bs_volatility,c.bs_yield as bs_yield,
         a.firm_age,a.n_active_permno
  from firm_controls0 as f
  left join exec_firmyear as e on f.gvkey=e.gvkey and f.fyear=e.fyear
  left join codir as c on f.gvkey=c.gvkey and f.fyear=c.year
  left join age as a on f.gvkey=a.gvkey and f.fyear=a.fyear
  where f.fyear>=1992 and f.fyear<=2001;
quit;

proc sql;
  create table case_cik_rows as
  select r.case_id,r.first_alleged_fraud_year,r.last_alleged_fraud_year,r.target_year,
         r.printed_firm_label,strip(w.gvkey) as gvkey length=6,
         f.datadate,f.sich,l.lpermno,n.comnam,p.cik,p.filed,1 as proxy_cik_used
  from roster as r
  inner join proxy_heads as p on r.case_id=p.case_id
  inner join wcik as w
    on p.cik_norm=w.cik_norm
   and input(p.filed,yymmdd8.) between w.sec_start_date and coalesce(w.sec_end_date,'31DEC9999'd)
   and input(p.filed,yymmdd8.) between w.link_start_date and coalesce(w.link_end_date,'31DEC9999'd)
  inner join panel0 as f on strip(w.gvkey)=f.gvkey and r.target_year=f.fyear
   and input(p.filed,yymmdd8.)>f.datadate
  inner join ccm.ccmxpf_linktable as l
    on strip(f.gvkey)=strip(l.gvkey) and l.linkprim in ('P','C') and l.linktype in ('LC','LU')
       and l.linkdt<=f.datadate and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  inner join crsp.dsenames as n
    on l.lpermno=n.permno and n.namedt<=f.datadate
       and (missing(n.nameendt) or n.nameendt>=f.datadate);
quit;
data case_cik_rows;
  set case_cik_rows;
  length norm_label norm_company $100;
  norm_label=compress(upcase(strip(printed_firm_label)),,'kad');
  norm_company=compress(upcase(strip(comnam)),,'kad');
  name_ok=(lengthn(norm_label)>=5 and lengthn(norm_company)>=5 and
           (index(norm_label,norm_company)>0 or index(norm_company,norm_label)>0
            or spedis(norm_label,norm_company)<=20));
run;
proc sql;
  create table case_cik_byfirm as
  select c.case_id,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
         c.printed_firm_label,c.gvkey,min(c.datadate) as datadate format=yymmdd10.,
         max(c.sich) as sich,max(c.lpermno) as lpermno,max(c.comnam) as comnam,
         max(c.proxy_cik_used) as proxy_cik_used,max(c.name_ok) as name_ok
  from case_cik_rows as c
  group by c.case_id,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
           c.printed_firm_label,c.gvkey;
  create table case_cik_counts as
  select c.case_id,count(distinct c.gvkey) as n_cik_gvkey,
         sum(c.name_ok) as n_name_validated
  from case_cik_byfirm as c
  group by c.case_id;
  create table case_map_cik as
  select c.case_id,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
         c.printed_firm_label,c.gvkey,c.datadate,c.sich,c.lpermno,c.comnam,
         c.proxy_cik_used,c.name_ok,n.n_cik_gvkey,n.n_name_validated
  from case_cik_byfirm as c
  inner join case_cik_counts as n on c.case_id=n.case_id
  where n.n_cik_gvkey=1 or (n.n_cik_gvkey>1 and n.n_name_validated=1 and c.name_ok=1);
  create table case_name_rows as
  select r.case_id,r.first_alleged_fraud_year,r.last_alleged_fraud_year,r.target_year,
         r.printed_firm_label,f.gvkey,f.datadate,f.sich,l.lpermno,n.comnam,0 as proxy_cik_used
  from roster as r
  inner join panel0 as f on r.target_year=f.fyear
  inner join ccm.ccmxpf_linktable as l
    on strip(f.gvkey)=strip(l.gvkey) and l.linkprim in ('P','C') and l.linktype in ('LC','LU')
       and l.linkdt<=f.datadate and (missing(l.linkenddt) or l.linkenddt>=f.datadate)
  inner join crsp.dsenames as n
    on l.lpermno=n.permno and n.namedt<=f.datadate
       and (missing(n.nameendt) or n.nameendt>=f.datadate)
  left join case_cik_counts as z on r.case_id=z.case_id
  where missing(z.case_id);
quit;
data case_name_rows;
  set case_name_rows;
  length norm_label norm_company $100;
  norm_label=compress(upcase(strip(printed_firm_label)),,'kad');
  norm_company=compress(upcase(strip(comnam)),,'kad');
  name_ok=(lengthn(norm_label)>=5 and lengthn(norm_company)>=5 and
           (index(norm_label,norm_company)>0 or index(norm_company,norm_label)>0
            or spedis(norm_label,norm_company)<=20));
run;
proc sql;
  create table case_name_byfirm as
  select c.case_id,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
         c.printed_firm_label,c.gvkey,min(c.datadate) as datadate format=yymmdd10.,
         max(c.sich) as sich,max(c.lpermno) as lpermno,max(c.comnam) as comnam,
         max(c.name_ok) as name_ok,0 as proxy_cik_used
  from case_name_rows as c
  where c.name_ok=1
  group by c.case_id,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
           c.printed_firm_label,c.gvkey;
  create table case_name_counts as
  select c.case_id,count(distinct c.gvkey) as n_name_gvkey
  from case_name_byfirm as c
  group by c.case_id;
  create table case_map_name as
  select c.case_id,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
         c.printed_firm_label,c.gvkey,c.datadate,c.sich,c.lpermno,c.comnam,
         c.proxy_cik_used,c.name_ok,n.n_name_gvkey
  from case_name_byfirm as c
  inner join case_name_counts as n on c.case_id=n.case_id
  where n.n_name_gvkey=1;
  create table case_gvkeys_all as
  select distinct c.case_id,c.gvkey from case_cik_byfirm as c
  union
  select distinct n.case_id,n.gvkey from case_name_rows as n where n.name_ok=1;
quit;
data case_map;
  set case_map_cik case_map_name;
run;
proc sort data=case_map;
  by case_id;
run;

proc sql;
  create table case_aqs as
  select c.case_id,c.gvkey,c.first_alleged_fraud_year,
         f.fyear as fraud_fyear,f.curcd as fraud_curcd,f.aqs as aqs_fraud,
         (not missing(f.fyear)) as fraud_row_present
  from case_map as c
  left join funda as f
    on c.gvkey=f.gvkey and c.first_alleged_fraud_year=f.fyear;
quit;
/* Attach fraud-year acquisition data separately from target-year accounting controls. */
proc sql;
  create table cases1 as
  select c.case_id,c.gvkey,c.first_alleged_fraud_year,c.last_alleged_fraud_year,c.target_year,
         p.datadate,p.sich,p.curcd_t,p.curcd_l1,p.curcd_l2,p.curcd_l3,p.curcd_f1,p.currency_ok,
         p.currency_financial,p.currency_aqs_next,p.currency_switch,p.aqs_next_missing,p.ma_next_observed,
         p.financing,p.financing_strict,p.financing_equal,
         p.leverage,p.mve,p.altman,p.bm,p.ep,p.roa,p.sales_growth,p.freecash,p.at,
         p.sensitivity,p.vested,p.sensitivity_alt,p.vested_alt,p.manager_complete,p.rank_rows,
         p.min_rank,p.max_rank,p.ann_row_count,p.ann_topfive_count,p.ann_unranked_count,p.ann_outside_rank_count,
         p.manager_short_complete,p.manager_expanded_complete,
         p.manager_valid_rows,p.ceochair,p.ceo_count,p.ceoann_count,p.title_ceo_count,p.ceo_ident_method,
         p.grant_row_count,p.grant_qty,p.grant_bad_rows,
         p.managers_without_grant_rows,p.managers_with_grant_rows,p.managers_explicit_zero_qty,
         p.ceo_tenure,p.ceo_tenure_missing,p.nummtgs,p.bs_volatility,p.bs_yield,
         p.firm_age,p.n_active_permno,
         a.fraud_fyear,a.fraud_curcd,a.aqs_fraud,a.fraud_row_present,
         (upcase(strip(a.fraud_curcd))='USD' and missing(a.aqs_fraud)) as fraud_aqs_missing,
         case when upcase(strip(a.fraud_curcd))='USD'
              then (coalesce(a.aqs_fraud,0)>0) else . end as ma_first,
         case when upcase(strip(a.fraud_curcd))='USD' and not missing(a.aqs_fraud)
              then (a.aqs_fraud>0) else . end as ma_first_observed
  from case_map as c
  left join panel0 as p on c.gvkey=p.gvkey and c.target_year=p.fyear
  left join case_aqs as a on c.case_id=a.case_id and c.gvkey=a.gvkey
  where not missing(p.datadate);
quit;
data cases_complete;
  set cases1;
  fraud=1;
  fyear=target_year;
  ma_observed=ma_first_observed;
  if currency_financial=1 and upcase(strip(fraud_curcd))='USD' and manager_complete=1 and
     nmiss(sensitivity,vested,ceochair,nummtgs,financing,leverage,
     mve,altman,bm,ep,roa,sales_growth,firm_age,ma_first,bs_volatility,ceo_tenure,ceo_tenure_missing)=0
     and not missing(sich);
run;
data cases_expanded;
  set cases1;
  fraud=1;
  fyear=target_year;
  ma_observed=ma_first_observed;
  if currency_financial=1 and upcase(strip(fraud_curcd))='USD' and manager_expanded_complete=1 and
     nmiss(sensitivity,vested,ceochair,nummtgs,financing,leverage,
     mve,altman,bm,ep,roa,sales_growth,firm_age,ma_first,bs_volatility,ceo_tenure,ceo_tenure_missing)=0
     and not missing(sich);
run;
proc sql;
  create table case_gvkeys as select distinct c.gvkey from case_gvkeys_all as c where not missing(c.gvkey);
  create table controls_complete as
  select p.gvkey,p.fyear,p.datadate,p.sich,p.curcd_t,p.curcd_l1,p.curcd_l2,p.curcd_l3,p.curcd_f1,p.currency_ok,
         p.currency_financial,p.currency_aqs_next,p.aqs_next_missing,p.currency_switch,
         p.financing,p.financing_strict,p.financing_equal,
         p.leverage,p.mve,p.altman,p.bm,p.ep,p.roa,p.sales_growth,p.freecash,
         p.ma_next as ma_first,p.ma_next_observed as ma_observed,
         p.at,p.sensitivity,p.vested,p.sensitivity_alt,p.vested_alt,
         p.manager_complete,p.manager_short_complete,p.manager_expanded_complete,
         p.rank_rows,p.distinct_execids,p.distinct_ranks,p.min_rank,p.max_rank,p.manager_valid_rows,
         p.ann_row_count,p.ann_topfive_count,p.ann_unranked_count,p.ann_outside_rank_count,
         p.ceochair,p.ceo_tenure,p.ceo_tenure_missing,p.nummtgs,p.bs_volatility,p.bs_yield,p.firm_age,0 as fraud
  from panel0 as p
  left join case_gvkeys as k on p.gvkey=k.gvkey
  where missing(k.gvkey) and p.currency_ok=1 and p.manager_complete=1
    and nmiss(p.sensitivity,p.vested,p.ceochair,p.nummtgs,p.financing,p.leverage,p.mve,p.altman,p.bm,p.ep,
       p.roa,p.sales_growth,p.firm_age,p.ma_next,p.bs_volatility,p.ceo_tenure,p.ceo_tenure_missing)=0
    and not missing(p.sich);
  create table controls_expanded as
  select p.gvkey,p.fyear,p.datadate,p.sich,p.curcd_t,p.curcd_l1,p.curcd_l2,p.curcd_l3,p.curcd_f1,p.currency_ok,
         p.currency_financial,p.currency_aqs_next,p.aqs_next_missing,p.currency_switch,
         p.financing,p.financing_strict,p.financing_equal,
         p.leverage,p.mve,p.altman,p.bm,p.ep,p.roa,p.sales_growth,p.freecash,
         p.ma_next as ma_first,p.ma_next_observed as ma_observed,
         p.at,p.sensitivity,p.vested,p.sensitivity_alt,p.vested_alt,
         p.manager_complete,p.manager_short_complete,p.manager_expanded_complete,
         p.rank_rows,p.distinct_execids,p.distinct_ranks,p.min_rank,p.max_rank,p.manager_valid_rows,
         p.ann_row_count,p.ann_topfive_count,p.ann_unranked_count,p.ann_outside_rank_count,
         p.ceochair,p.ceo_tenure,p.ceo_tenure_missing,p.nummtgs,p.bs_volatility,p.bs_yield,p.firm_age,0 as fraud
  from panel0 as p
  left join case_gvkeys as k on p.gvkey=k.gvkey
  where missing(k.gvkey) and p.currency_ok=1 and p.manager_expanded_complete=1
    and nmiss(p.sensitivity,p.vested,p.ceochair,p.nummtgs,p.financing,p.leverage,p.mve,p.altman,p.bm,p.ep,
       p.roa,p.sales_growth,p.firm_age,p.ma_next,p.bs_volatility,p.ceo_tenure,p.ceo_tenure_missing)=0
    and not missing(p.sich);
quit;
data cases_complete;
  set cases_complete;
  sic1=floor(sich/1000);
  sic2=floor(sich/100);
  source_case=1;
run;
data controls_complete;
  set controls_complete;
  sic1=floor(sich/1000);
  sic2=floor(sich/100);
  source_case=0;
run;
data cases_expanded;
  set cases_expanded;
  sic1=floor(sich/1000);
  sic2=floor(sich/100);
  source_case=1;
run;
data controls_expanded;
  set controls_expanded;
  sic1=floor(sich/1000);
  sic2=floor(sich/100);
  source_case=0;
run;

proc sql;
  create table match_candidates as
  select a.case_id,a.gvkey as case_gvkey length=6,a.fyear,a.sic2,a.at as case_at,
         c.gvkey as control_gvkey length=6,c.at as control_at,
         abs(c.at-a.at) as asset_distance,abs(log(c.at)-log(a.at)) as log_distance
  from cases_complete as a
  inner join controls_complete as c on a.fyear=c.fyear and a.sic2=c.sic2;
quit;
proc sort data=match_candidates;
  by case_id asset_distance control_gvkey;
run;
data chosen_controls;
  set match_candidates;
  by case_id;
  retain match_rank;
  if first.case_id then match_rank=0;
  match_rank+1;
  if match_rank<=2;
run;
proc sort data=match_candidates out=match_candidates_log;
  by case_id log_distance control_gvkey;
run;
data chosen_controls_log;
  set match_candidates_log;
  by case_id;
  retain match_rank;
  if first.case_id then match_rank=0;
  match_rank+1;
  if match_rank<=2;
run;
proc sql;
  create table matched_case_ok as
  select c.case_id,c.gvkey,c.fyear
  from cases_complete as c
  inner join chosen_controls as m on c.case_id=m.case_id
  group by c.case_id,c.gvkey,c.fyear
  having count(*)=2;
quit;
proc sql;
  create table matched_cases as
  select c.* from cases_complete as c
  inner join matched_case_ok as k on c.case_id=k.case_id and c.gvkey=k.gvkey and c.fyear=k.fyear;
  create table matched_ctrl as
  select c.*,m.case_id as matched_case_id,m.match_rank
  from chosen_controls as m
  inner join controls_complete as c on m.control_gvkey=c.gvkey and m.fyear=c.fyear
  inner join matched_case_ok as k on m.case_id=k.case_id;
  create table matched_case_ok_log as
  select c.case_id,c.gvkey,c.fyear
  from cases_complete as c
  inner join chosen_controls_log as m on c.case_id=m.case_id
  group by c.case_id,c.gvkey,c.fyear
  having count(*)=2;
  create table matched_cases_log as
  select c.* from cases_complete as c
  inner join matched_case_ok_log as k on c.case_id=k.case_id and c.gvkey=k.gvkey and c.fyear=k.fyear;
  create table matched_ctrl_log as
  select c.*,m.case_id as matched_case_id,m.match_rank
  from chosen_controls_log as m
  inner join controls_complete as c on m.control_gvkey=c.gvkey and m.fyear=c.fyear
  inner join matched_case_ok_log as k on m.case_id=k.case_id;
quit;
data matched_all;
  set matched_cases(in=iscase) matched_ctrl(in=isctrl);
  length analysis_sample 8;
  if iscase then do; matched_case_id=case_id; match_rank=0; end;
  matched=1;
  analysis_sample=1;
run;
data matched_log_all;
  set matched_cases_log(in=iscase) matched_ctrl_log(in=isctrl);
  length analysis_sample 8;
  if iscase then do; matched_case_id=case_id; match_rank=0; end;
  matched=1;
  analysis_sample=2;
run;
data unmatched_all;
  set cases_complete controls_complete;
  length analysis_sample 8;
  matched=0;
  matched_case_id=case_id;
  match_rank=.;
  analysis_sample=0;
run;
data unmatched_expanded_all;
  set cases_expanded controls_expanded;
  length analysis_sample 8;
  matched=0;
  matched_case_id=case_id;
  match_rank=.;
  analysis_sample=3;
run;
data main_all;
  set matched_all unmatched_all matched_log_all unmatched_expanded_all;
run;
proc sort data=main_all;
  by analysis_sample gvkey fyear matched_case_id match_rank;
run;
data out.main;
  set main_all;
  sample_rowid=_n_;
  label fraud='SEC-accused firm-year' sensitivity='Stock and option sensitivity ($ millions)'
        vested='Vested stock and option sensitivity ($ millions)' ceochair='CEO is board chair'
        nummtgs='Board meetings' financing='Financing need indicator'
        financing_strict='Financing need indicator using strict cutoff' leverage='Debt to assets'
        mve='Market value of equity ($ millions)' altman='Altman Z score'
        bm='Book to market' ep='Earnings to price' roa='Return on assets'
        sales_growth='Sales growth' firm_age='Years publicly traded' ma_first='Acquisition in reference year'
        bs_volatility='Stock return volatility' ceo_tenure='CEO tenure' ceo_tenure_missing='CEO tenure missing'
        sic1='One-digit SIC' sic2='Two-digit SIC';
run;

proc sql;
  create table case_attrition as
  select c.case_id,c.gvkey,c.target_year,c.first_alleged_fraud_year,
         c.proxy_cik_used,c.name_ok,p.datadate,p.currency_financial,
         p.rank_rows,p.distinct_execids,p.distinct_ranks,p.min_rank,p.max_rank,p.manager_valid_rows,
         p.ann_row_count,p.ann_topfive_count,p.ann_unranked_count,p.ann_outside_rank_count,
         p.manager_complete,p.manager_short_complete,p.manager_expanded_complete,
         p.ceo_count,p.ceoann_count,p.title_ceo_count,p.ceo_ident_method,p.ceochair,
         p.grant_row_count,p.grant_qty,p.grant_bad_rows,p.managers_without_grant_rows,
         p.managers_with_grant_rows,p.managers_explicit_zero_qty,
         p.ceo_tenure_missing,p.nummtgs,p.bs_volatility,p.sensitivity,p.vested,p.n_active_permno,
         a.fraud_fyear,a.fraud_curcd,a.aqs_fraud,
         cc.case_id as complete_case_id,ce.case_id as expanded_case_id
  from case_map as c
  left join panel0 as p on c.gvkey=p.gvkey and c.target_year=p.fyear
  left join case_aqs as a on c.case_id=a.case_id and c.gvkey=a.gvkey
  left join cases_complete as cc on c.case_id=cc.case_id and c.gvkey=cc.gvkey
  left join cases_expanded as ce on c.case_id=ce.case_id and c.gvkey=ce.gvkey;
quit;
data case_attrition;
  set case_attrition;
  target_row=(not missing(datadate));
  fraud_row_present=(not missing(fraud_fyear));
  fraud_usd=(upcase(strip(fraud_curcd))='USD');
  fraud_aqs_missing=(fraud_usd and missing(aqs_fraud));
  fraud_aqs_observed=(fraud_usd and not missing(aqs_fraud));
  five_distinct_manager_slots=(rank_rows=5 and distinct_execids=5 and distinct_ranks=5);
  complete_five_manager_inputs=(manager_complete=1);
  unique_ceo=(ceo_count=1);
  ceo_unresolved=(ceo_count ne 1);
  complete_case=(not missing(complete_case_id));
  expanded_case=(not missing(expanded_case_id));
run;

proc sql;
  title "Aggregate construction diagnostics";
  select count(*) as roster_rows, count(distinct case_id) as roster_cases from roster;
  select count(*) as proxy_heads, count(distinct case_id) as proxy_cases,
         count(cik) as cik_nonmissing from proxy_heads;
  select count(*) as accepted_case_rows, count(distinct case_id) as accepted_cases,
         sum(proxy_cik_used) as proxy_cik_links, sum(name_ok) as names_validated
  from case_map;
  select count(*) as mapped_case_years,
         sum(p.currency_financial=1) as usd_current_and_lags,
         sum(e.rank_rows=5) as five_rank_years,
         sum(e.manager_valid_rows=5) as five_complete_incentive_teams,
         sum(e.ceo_count=1) as unique_annual_ceo_years,
         sum(e.ceoann_count=1) as single_ceoann_years,
         sum(e.ceoann_count=0 and e.title_ceo_count=1) as title_fallback_years,
         sum(e.ceoann_count>1 or (e.ceoann_count=0 and e.title_ceo_count ne 1))
             as unresolved_annual_ceo_years,
         sum(e.ceo_count=1 and e.ceo_tenure_missing=1) as ceo_tenure_missing_years,
         sum(e.ceochair=1) as mapped_ceo_chairs,
         sum(e.manager_complete=1 and e.ceochair=1) as complete_team_ceo_chairs,
         sum(not missing(a.aqs_fraud) and upcase(strip(a.fraud_curcd))='USD') as valid_fraud_year_aqs,
         sum(missing(a.aqs_fraud) and upcase(strip(a.fraud_curcd))='USD') as usd_fraud_year_missing_aqs,
         sum(a.fraud_row_present=0 or missing(a.fraud_row_present)) as no_fraud_year_row,
         sum(e.manager_complete=1 and e.ceo_count=1) as teams_with_unique_ceo
  from case_map as c
  left join panel0 as p on c.gvkey=p.gvkey and c.target_year=p.fyear
  left join exec_firmyear as e on c.gvkey=e.gvkey and c.target_year=e.fyear
  left join case_aqs as a on c.case_id=a.case_id and c.gvkey=a.gvkey;
  select count(*) as ambiguous_cik_cases from case_cik_counts where n_cik_gvkey>1 and n_name_validated ne 1;
  select count(distinct case_id) as name_only_candidates from case_name_counts;
  select count(distinct gvkey) as excluded_case_candidates from case_gvkeys_all;
  select count(*) as complete_case_rows,count(distinct gvkey) as complete_case_firms,
         sum(ceochair=1) as case_ceo_chairs,mean(ceochair) as case_ceochair_share
  from cases_complete;
  select count(*) as complete_control_rows,count(distinct gvkey) as complete_control_firms,
         sum(ceochair=1) as control_ceo_chairs,mean(ceochair) as control_ceochair_share
  from controls_complete;
  select sum(target_row) as target_rows,
         sum(currency_financial=1) as usd_current_and_lags,
         sum(rank_rows=1) as one_rank_rows,
         sum(rank_rows=2) as two_rank_rows,
         sum(rank_rows=3) as three_rank_rows,
         sum(rank_rows=4) as four_rank_rows,
         sum(five_distinct_manager_slots) as five_distinct_slots,
         sum(complete_five_manager_inputs) as complete_five_teams,
         sum(unique_ceo) as unique_ceos,
         sum(ceo_ident_method=1) as ceoann_resolved,
         sum(ceo_ident_method=2) as title_fallback_resolved,
         sum(ceo_unresolved) as unresolved_ceos,
         sum(fraud_usd) as usd_fraud_year_rows,
         sum(fraud_aqs_observed) as fraud_year_aqs_observed,
         sum(fraud_aqs_missing) as fraud_year_aqs_defaulted_zero,
         sum(n_active_permno>1) as cases_multi_permno,
         sum(complete_case) as full_five_complete_cases,
         sum(manager_short_complete=1) as verified_short_team_candidates,
         sum(expanded_case) as nested_expanded_case_rows,
         sum(expanded_case and rank_rows<5) as incremental_short_team_case_rows,
         sum(ann_unranked_count>0) as case_unranked_rows,
         sum(ann_outside_rank_count>0) as case_outside_rank_rows
  from case_attrition;
  select count(*) as expanded_case_rows,count(distinct gvkey) as expanded_case_firms,
         sum(manager_short_complete=1) as added_short_team_cases,
         sum(manager_complete=1) as nested_full_five_cases
  from cases_expanded;
  select count(*) as expanded_control_rows,count(distinct gvkey) as expanded_control_firms,
         sum(manager_short_complete=1) as added_short_team_controls,
         sum(manager_complete=1) as nested_full_five_controls
  from controls_expanded;
  select sum(missing(rank_rows)) as no_execcomp_team_rows,
         sum(rank_rows=1) as one_manager_rows,
         sum(rank_rows=2) as two_manager_rows,
         sum(rank_rows=3) as three_manager_rows,
         sum(rank_rows=4) as four_manager_rows,
         sum(rank_rows=5 and distinct_execids=5 and distinct_ranks=5) as five_distinct_rank_rows,
         sum(manager_complete=1) as complete_five_manager_firmyears,
         sum(n_active_permno>1) as fyears_multi_permno,
         sum(missing(firm_age)) as firmyears_missing_age
  from panel0;
  select sum(grant_row_count=0) as case_no_grant_fyears,
         sum(managers_without_grant_rows) as case_managers_without_grant_rows,
         sum(managers_with_grant_rows) as case_managers_with_grant_rows,
         sum(managers_explicit_zero_qty) as case_mgr_explicit_zero_qty,
         sum(grant_bad_rows) as case_invalid_grant_rows
  from case_attrition;
  select count(*) as matched_rows, count(distinct gvkey) as matched_firms,
         sum(fraud) as matched_fraud_rows from matched_all;
  select count(*) as log_matched_rows, count(distinct gvkey) as log_matched_firms,
         sum(fraud) as log_matched_fraud_rows from matched_log_all;
  select count(*) as raw_log_pair_overlap,
         sum(r.control_gvkey ne l.control_gvkey) as raw_log_different_control
  from chosen_controls as r inner join chosen_controls_log as l
  on r.case_id=l.case_id and r.match_rank=l.match_rank;
  select count(*) as unmatched_rows, count(distinct gvkey) as unmatched_firms,
         sum(fraud) as unmatched_fraud_rows from unmatched_all;
  select count(*) as expanded_unmatched_rows,count(distinct gvkey) as expanded_unmatched_firms,
         sum(fraud) as expanded_unmatched_fraud_rows from unmatched_expanded_all;
  select count(*) as rows, sum(exact_match) as dgs7_exblack_equal from rate_audit;
  select sum(financing_equal) as freecash_at_cutoff from firm_controls0;
  select count(*) as currency_rows, sum(currency_financial) as all_usd_financial_periods,
         sum(currency_ok) as all_usd_with_control_aqs, sum(currency_switch) as currency_switches
  from firm_controls0 where fyear>=1992 and fyear<=2001;
  select sum(rank_rows>=1) as annual_execcomp_firmyears,
         sum(rank_rows>=1 and currency_financial=1) as exec_with_usd_financials,
         sum(rank_rows>=1 and manager_complete=1) as complete_exec_teams,
         sum(rank_rows>=1 and not missing(ma_next_observed)) as observed_next_year_aqs,
         sum(rank_rows>=1 and aqs_next_missing=1) as usd_next_year_missing_aqs,
         sum(rank_rows>=1 and currency_ok=1 and manager_complete=1 and not missing(ma_next))
             as currency_team_and_aqs
  from panel0;
  select count(*) as missing_bsvol_links from missing_bsvol_links;
  select count(*) as missing_bsvol_crsp_window,
         sum(ret_months>=60) as full_60_month_windows from crsp_vol_check;
  select count(*) as manager_rows, sum(grant_row_count=0) as no_current_grant_rows,
         sum(manager_complete) as complete_topfive_firmyears,
         sum(ceo_count=1) as unique_annual_ceo_firmyears,
         sum(ceo_count=1 and ceo_tenure_missing=1) as missing_ceo_tenure_firmyears,
         sum(ceo_count=1 and ceo_tenure_missing=0) as observed_ceo_tenure_firmyears
  from exec_firmyear;
  select sum(managers_without_grant_rows) as manager_years_without_grant_rows,
         sum(managers_with_grant_rows) as manager_years_with_grant_rows,
         sum(managers_explicit_zero_qty) as mgr_year_explicit_zero_qty,
         sum(grant_bad_rows) as fyears_invalid_grants
  from exec_firmyear;
  select case_id,target_year,first_alleged_fraud_year,target_row,currency_financial,
         rank_rows,distinct_execids,distinct_ranks,min_rank,max_rank,ann_row_count,
         ann_topfive_count,ann_unranked_count,ann_outside_rank_count,
         manager_valid_rows,manager_complete,manager_short_complete,manager_expanded_complete,
         grant_row_count,grant_qty,grant_bad_rows,managers_without_grant_rows,
         managers_with_grant_rows,managers_explicit_zero_qty,
         ceoann_count,title_ceo_count,ceo_count,ceo_ident_method,ceochair,ceo_tenure_missing,n_active_permno,
         fraud_fyear,fraud_curcd,aqs_fraud,fraud_aqs_missing,complete_case
  from case_attrition order by case_id;
quit;
title;
