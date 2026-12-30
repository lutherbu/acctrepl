options errorabend msglevel=i pagesize=60 linesize=180;

%let sasroot=%sysget(ACCTREPL_SAS_ROOT);
libname comp "&sasroot/comp/d_na" access=readonly;
libname crsp "&sasroot/crsp/a_stock" access=readonly;
libname ccm "&sasroot/crsp/a_ccm" access=readonly;
libname wrdsapps "&sasroot/wrdsapps/linking/iclink" access=readonly;
libname ibes "&sasroot/ibes" access=readonly;
libname compfx "&sasroot/comp/d_global/currency" access=readonly;
libname out "data";

%macro readcpi(out=,env=,archive=0);
  %if &archive=1 %then %do;
    filename cpiin "%sysget(ACCTREPL_PROJECT_ROOT)/output/reproductions/resources/prepared_inputs/W3122309589/dyer_cpiu/cpi_2007_2013.json";
    filename cpiin list;
  %end;
  %else %do;
    filename cpiin "%sysget(&env)";
  %end;
  data &out;
    length line $32767;
    retain cpyear cpmonth 0;
    infile cpiin lrecl=32767 truncover;
    input line $char32767.;
    scanpos=1;
    linelen=lengthn(line);
    do while(scanpos<=linelen);
      yrel=index(substr(line,scanpos), '"year"');
      prel=index(substr(line,scanpos), '"period"');
      vrel=index(substr(line,scanpos), '"value"');
      if yrel=0 and prel=0 and vrel=0 then leave;
      if yrel>0 then do;
        ypos=scanpos+yrel-1;
        ycolon=ypos+6+index(substr(line,ypos+6),':')-1;
        yopen=ycolon+index(substr(line,ycolon+1),'"');
        yclose=yopen+index(substr(line,yopen+1),'"');
        cpyear=input(substr(line,yopen+1,yclose-yopen-1),4.);
      end;
      if prel>0 then do;
        ppos=scanpos+prel-1;
        pcolon=ppos+8+index(substr(line,ppos+8),':')-1;
        popen=pcolon+index(substr(line,pcolon+1),'"');
        pclose=popen+index(substr(line,popen+1),'"');
        cpmonth=input(substr(line,popen+2,pclose-popen-2),2.);
      end;
      if vrel>0 then do;
        vpos=scanpos+vrel-1;
        vcolon=vpos+7+index(substr(line,vpos+7),':')-1;
        vopen=vcolon+index(substr(line,vcolon+1),'"');
        vclose=vopen+index(substr(line,vopen+1),'"');
        cpival=input(substr(line,vopen+1,vclose-vopen-1),best32.);
        if cpmonth>=1 and cpmonth<=12 and cpyear>=1977 and
           (cpyear<2012 or (cpyear=2012 and cpmonth<=5)) and cpival>0 then output;
        scanpos=vclose+1;
      end;
      else scanpos=linelen+1;
    end;
    keep cpyear cpmonth cpival;
  run;
  filename cpiin clear;
%mend;

%readcpi(out=work.cpi_77_86,env=ACCTREPL_INPUT_7);
%readcpi(out=work.cpi_87_96,env=ACCTREPL_INPUT_8);
%readcpi(out=work.cpi_97_06,env=ACCTREPL_INPUT_9);
%readcpi(out=work.cpi_donor,archive=1);
data work.cpi_month;
  set work.cpi_77_86 work.cpi_87_96 work.cpi_97_06 work.cpi_donor;
run;
proc sql;
  title "CPI source key check before key sort";
  select count(*) as monthly_rows,
         count(distinct cpyear*100+cpmonth) as distinct_year_months
  from work.cpi_month;
quit;
proc sort data=work.cpi_month nodupkey;
  by cpyear cpmonth;
run;
proc sql noprint;
  select mean(cpival) into :cpi_base trimmed
  from work.cpi_month where cpyear=2006;
quit;
proc sql;
  title "CPI-U prepared source coverage";
  select count(*) as month_rows,
         count(distinct cpyear*100+cpmonth) as unique_months,
         min(cpyear) as first_year, max(cpyear) as last_year,
         min(cpival) as minimum_value, max(cpival) as maximum_value,
         &cpi_base as base_2006_avg
  from work.cpi_month;
  create table work.cpi_year as
  select cpyear, mean(cpival) as cpi_avg,
         &cpi_base/mean(cpival) as infl_avg
  from work.cpi_month group by cpyear;
  create table work.cpi_close as
  select cpyear, cpmonth, cpival as cpi_close,
         &cpi_base/cpival as infl_close
  from work.cpi_month;
quit;

data work.comp_raw;
  set comp.funda(keep=gvkey datadate fyear fyr indfmt datafmt popsrc consol
                      curcd curncd curuscn hiid sich sale oiadp ib ni at ceq prcc_f csho emp);
  if fyear<1977 or fyear>2011 then delete;
  if upcase(strip(vvalue(indfmt))) ne 'INDL' then delete;
  if upcase(strip(vvalue(datafmt))) ne 'STD' then delete;
  if upcase(strip(vvalue(popsrc))) ne 'D' then delete;
  if upcase(strip(vvalue(consol))) ne 'C' then delete;
  gvkey=strip(gvkey);
  mv_nom=abs(prcc_f)*csho;
  keep gvkey datadate fyear fyr curcd curncd curuscn hiid sich sale oiadp ib ni at ceq prcc_f csho emp mv_nom;
run;
proc sql;
  title "Compustat duplicate and source coverage checks";
  select count(*) as filtered_rows, count(distinct gvkey) as firms,
         min(fyear) as first_fyear, max(fyear) as last_fyear,
         sum(missing(sich)) as missing_fyear_sich
  from work.comp_raw;
  select upcase(curcd) as reporting_currency,upcase(curncd) as native_currency,
         count(*) as source_rows
  from work.comp_raw group by calculated reporting_currency,calculated native_currency
  order by source_rows desc;
  create table work.comp_dup as
  select gvkey,fyear,count(*) as rows
  from work.comp_raw group by gvkey,fyear having calculated rows>1;
  select count(*) as duplicate_gvkey_fyear_groups from work.comp_dup;
quit;
proc sort data=work.comp_raw;
  by gvkey fyear datadate;
run;
data work.comp_one;
  set work.comp_raw;
  by gvkey fyear datadate;
  if last.fyear;
run;

data work.fx_mth_raw;
  set compfx.g_exrt_mth(keep=datadate fromcurm tocurm exrat12m);
  if datadate>='01jan1977'd and datadate<='31may2012'd and upcase(strip(fromcurm))='GBP';
  curr=upcase(strip(tocurm));
  rate=exrat12m;
  keep datadate curr rate;
run;
proc sql;
  create table work.fx_mth_card as
  select datadate,curr,count(*) as n_rows,count(rate) as n_rates,
         min(rate) as rate_min,max(rate) as rate_max
  from work.fx_mth_raw group by datadate,curr;
quit;
data work.fx_mth;
  set work.fx_mth_card;
  fx_rate=.;
  if n_rates>0 and rate_min>0 and rate_min=rate_max then fx_rate=rate_min;
  keep datadate curr fx_rate n_rows n_rates;
run;

data work.fx_dly_raw;
  set compfx.g_exrt_dly(keep=datadate fromcurd tocurd exratd exrattpd);
  if datadate>='01jan1977'd and datadate<='31may2012'd and upcase(strip(fromcurd))='GBP';
  curr=upcase(strip(tocurd));
  rate=exratd;
  rate_type=strip(upcase(exrattpd));
  keep datadate curr rate rate_type;
run;
proc sql;
  create table work.fx_dly_card as
  select datadate,curr,count(*) as n_rows,count(rate) as n_rates,
         min(rate) as rate_min,max(rate) as rate_max,
         min(rate_type) as type_min length=3,max(rate_type) as type_max length=3
  from work.fx_dly_raw group by datadate,curr;
quit;
data work.fx_dly;
  set work.fx_dly_card;
  fx_rate=.;
  if n_rates>0 and rate_min>0 and rate_min=rate_max then fx_rate=rate_min;
  keep datadate curr fx_rate n_rows n_rates type_min type_max;
run;

/* Tie PRCC_F to the actual historic issue and quote currency at DATADATE. */
data work.sec_month;
  set comp.secm(keep=gvkey iid datadate primiss curcdm prccm);
  if datadate>='01jan1977'd and datadate<='31may2012'd and prccm>0;
run;
proc sql noprint;
  select count(*) into :n_sec_month_dup trimmed
  from (select gvkey,iid,datadate,count(*) as rows
        from work.sec_month group by gvkey,iid,datadate having calculated rows>1);
quit;
data _null_;
  if &n_sec_month_dup>0 then do;
    put "ERROR: Duplicate COMP.SECM GVKEY/IID/DATADATE keys";
    abort cancel;
  end;
run;
proc sql;
  create table work.price_hiid as
  select a.gvkey,a.datadate,a.hiid,a.prcc_f,a.curcd,a.curncd,a.curuscn,
         b.primiss as hiid_primiss,b.curcdm as hiid_cur,b.prccm as hiid_price
  from work.comp_one as a
  left join work.sec_month as b
    on not missing(a.hiid) and a.gvkey=b.gvkey and a.datadate=b.datadate
   and strip(a.hiid)=strip(b.iid);
  create table work.sec_primary as
  select gvkey,datadate,count(*) as n_primary,min(iid) as p_iid length=4
  from work.sec_month where upcase(strip(primiss))='P'
  group by gvkey,datadate;
  create table work.price_primary as
  select a.gvkey,a.datadate,a.hiid,a.prcc_f,b.primiss as p_primiss,
         b.curcdm as p_cur,b.prccm as p_price,c.n_primary
  from work.comp_one as a
  left join work.sec_primary as c on a.gvkey=c.gvkey and a.datadate=c.datadate
  left join work.sec_month as b on c.n_primary=1 and a.gvkey=b.gvkey
   and a.datadate=b.datadate and c.p_iid=b.iid;
quit;
proc sort data=work.price_hiid; by gvkey datadate; run;
proc sort data=work.price_primary; by gvkey datadate; run;
data work.price_routes;
  merge work.price_hiid(in=a) work.price_primary(keep=gvkey datadate p_primiss p_cur p_price n_primary);
  by gvkey datadate;
  length price_cur $3 price_route $32;
  price_cur=''; price_route='NO_SUPPORTED_ROUTE'; price_quote=.;
  source_price_ok=0;
  if not missing(hiid) then do;
    if missing(hiid_price) then price_route='HIID_NO_DATED_QUOTE';
    else if not missing(hiid_primiss) and upcase(strip(hiid_primiss)) ne 'P' then
      price_route='HIID_EXPLICIT_NONP';
    else if hiid_price>0 and prcc_f>0 and abs(prcc_f-hiid_price)<=0.00005 then do;
      price_cur=upcase(strip(hiid_cur)); price_quote=hiid_price;
      source_price_ok=1;
      if upcase(strip(hiid_primiss))='P' then price_route='HIID_DATED_P';
      else price_route='HIID_NO_MARKER';
    end;
    else price_route='HIID_PRICE_MISMATCH';
  end;
  else if n_primary=1 and upcase(strip(p_primiss))='P' and p_price>0 and
          prcc_f>0 and abs(prcc_f-p_price)<=0.00005 then do;
    price_cur=upcase(strip(p_cur)); price_quote=p_price;
    source_price_ok=1; price_route='UNIQUE_DATED_P';
  end;
  else if n_primary>1 then price_route='MULTIPLE_DATED_P';
  keep gvkey datadate hiid hiid_primiss hiid_cur hiid_price n_primary p_cur p_price
       prcc_f curcd curncd curuscn price_cur price_quote source_price_ok price_route;
run;
proc sql;
  title "Dated issue price and currency evidence";
  select price_route,source_price_ok,count(*) as firm_years
  from work.price_routes group by price_route,source_price_ok order by firm_years desc;
  select upcase(strip(curcd)) as reporting_currency,
         upcase(strip(curncd)) as native_currency,price_cur,count(*) as firm_years
  from work.price_routes group by calculated reporting_currency,
       calculated native_currency,price_cur order by firm_years desc;
quit;

proc sql;
  create table work.comp_fx_join as
  select a.*,p.price_cur,p.price_quote,p.source_price_ok,p.price_route,
         mc.fx_rate as gbp_cur_flow,mu.fx_rate as gbp_usd_flow,
         dc.fx_rate as gbp_cur_point,du.fx_rate as gbp_usd_point,
         dp.fx_rate as gbp_price_point,dup.fx_rate as gbp_usd_price
  from work.comp_one as a
  left join work.price_routes as p on a.gvkey=p.gvkey and a.datadate=p.datadate
  left join work.fx_mth as mc
    on mc.datadate=intnx('month',a.datadate,0,'end') and mc.curr=upcase(strip(a.curcd))
  left join work.fx_mth as mu
    on mu.datadate=intnx('month',a.datadate,0,'end') and mu.curr='USD'
  left join work.fx_dly as dc
    on dc.datadate=a.datadate and dc.curr=upcase(strip(a.curcd))
  left join work.fx_dly as du
    on du.datadate=a.datadate and du.curr='USD'
  left join work.fx_dly as dp
    on dp.datadate=a.datadate and dp.curr=p.price_cur
  left join work.fx_dly as dup
    on dup.datadate=a.datadate and dup.curr='USD';
quit;
data work.comp_currency;
  set work.comp_fx_join;
  flow_cv=.; stock_cv=.; price_cv=.;
  if upcase(strip(curcd))='USD' then do; flow_cv=1; stock_cv=1; end;
  else if upcase(strip(curcd))='GBP' then do;
    if gbp_usd_flow>0 then flow_cv=gbp_usd_flow;
    if gbp_usd_point>0 then stock_cv=gbp_usd_point;
  end;
  else if not missing(curcd) then do;
    if gbp_cur_flow>0 and gbp_usd_flow>0 then flow_cv=gbp_usd_flow/gbp_cur_flow;
    if gbp_cur_point>0 and gbp_usd_point>0 then stock_cv=gbp_usd_point/gbp_cur_point;
  end;
  if upcase(strip(price_cur))='USD' then price_cv=1;
  else if upcase(strip(price_cur))='GBP' then price_cv=gbp_usd_price;
  else if not missing(price_cur) and gbp_price_point>0 and gbp_usd_price>0 then
    price_cv=gbp_usd_price/gbp_price_point;
  price_usd=.; mv_usd=.; at_usd=.;
  if not missing(prcc_f) and price_cv>0 then price_usd=abs(prcc_f)*price_cv;
  if not missing(price_usd) and not missing(csho) then mv_usd=price_usd*csho;
  if not missing(at) and stock_cv>0 then at_usd=at*stock_cv;
  price_ok=(source_price_ok=1 and price_usd>1 and mv_usd>0);
run;
proc sql;
  title "Currency conversion coverage and CURUSCN cross-check";
  select upcase(strip(curcd)) as reporting_currency,
         upcase(strip(curncd)) as native_currency,count(*) as rows,
         sum(flow_cv>0) as annual_flow_usd_rate,
         sum(stock_cv>0) as point_stock_usd_rate,
         sum(price_ok=1) as dated_price_usd,
         sum(missing(curuscn)=0) as curuscn_present
  from work.comp_currency
  group by calculated reporting_currency,calculated native_currency
  order by rows desc;
  select count(*) as cad_rows,mean(curuscn) as mean_curuscn,
         mean(flow_cv) as mean_cross_usd_per_cad,
         mean(abs(curuscn-flow_cv)) as direct_absolute_gap,
         mean(abs(curuscn-(1/flow_cv))) as reciprocal_absolute_gap
  from work.comp_currency where upcase(strip(curcd))='CAD'
    and curuscn>0 and flow_cv>0;
  select count(*) as fx_monthly_keys,sum(n_rows>1) as repeated_monthly_keys,
         sum(missing(fx_rate)) as inconsistent_monthly_keys
  from work.fx_mth;
  select count(*) as fx_daily_keys,sum(n_rows>1) as repeated_daily_keys,
         sum(missing(fx_rate)) as inconsistent_daily_keys
  from work.fx_dly;
quit;

proc sql;
  create table work.comp_cpi as
  select a.*, ya.cpi_avg, ya.infl_avg, yc.infl_close
  from work.comp_currency as a
  left join work.cpi_year as ya on a.fyear=ya.cpyear
  left join work.cpi_close as yc
    on year(a.datadate)=yc.cpyear and month(a.datadate)=yc.cpmonth;
  create table work.sic_candidates as
  select distinct a.gvkey, a.datadate, b.lpermno as permno, d.siccd
  from work.comp_one as a
  inner join ccm.ccmxpf_linktable as b
    on a.gvkey=b.gvkey
   and (missing(b.linkdt) or a.datadate>=b.linkdt)
   and (missing(b.linkenddt) or a.datadate<=b.linkenddt)
   and b.linktype in ('LC','LU') and b.linkprim in ('P','C')
  inner join crsp.dsenames as d
    on b.lpermno=d.permno
   and (missing(d.namedt) or a.datadate>=d.namedt)
   and (missing(d.nameendt) or a.datadate<=d.nameendt)
  where not missing(d.siccd);
  create table work.sic_bydate as
  select gvkey,datadate,count(distinct permno) as n_perm,
         count(distinct siccd) as n_sic,max(siccd) as sic_crsp
  from work.sic_candidates group by gvkey,datadate;
quit;

proc sql;
  create table work.levels as
  select a.gvkey,a.datadate,a.fyear,a.fyr,a.curcd,a.curncd,a.curuscn,a.price_cur,
         a.price_route,a.price_cv,a.flow_cv,a.stock_cv,a.price_usd,a.mv_usd,a.at_usd,a.price_ok,
         a.sich,a.sale,a.oiadp,a.ib,a.ni,a.at,a.ceq,a.prcc_f,a.csho,a.emp,
         a.infl_avg,a.infl_close,
         p.datadate as datadate_l1,p.curcd as curcd_l1,p.curncd as curncd_l1,
         p.flow_cv as flow_cv_l1,p.stock_cv as stock_cv_l1,p.price_cv as price_cv_l1,
         p.price_cur as price_cur_l1,p.mv_usd as mv_usd_l1,p.sale as sale_l1,p.oiadp as oiadp_l1,
         p.ib as ib_l1,p.ni as ni_l1,p.at as at_l1,p.ceq as ceq_l1,
         p.prcc_f as prcc_l1,p.csho as csho_l1,p.emp as emp_l1,
         p.infl_avg as infl_avg_l1,p.infl_close as infl_close_l1,
         q.datadate as datadate_l2,q.curcd as curcd_l2,q.curncd as curncd_l2,
         q.flow_cv as flow_cv_l2,q.stock_cv as stock_cv_l2,
         q.sale as sale_l2,q.oiadp as oiadp_l2,
         q.ib as ib_l2,q.ni as ni_l2,q.at as at_l2,q.ceq as ceq_l2,
         q.prcc_f as prcc_l2,q.csho as csho_l2,q.emp as emp_l2,
         q.infl_avg as infl_avg_l2,q.infl_close as infl_close_l2,
         dct.fx_rate as gbp_cur_ib_l1,dut.fx_rate as gbp_usd_ib_l1,
         dct2.fx_rate as gbp_cur_ib_l2,dut2.fx_rate as gbp_usd_ib_l2,
         s.n_perm,s.n_sic,s.sic_crsp
  from work.comp_cpi as a
  left join work.comp_cpi as p on a.gvkey=p.gvkey and p.fyear=a.fyear-1
  left join work.comp_cpi as q on a.gvkey=q.gvkey and q.fyear=a.fyear-2
  left join work.fx_dly as dct on dct.datadate=p.datadate and dct.curr=upcase(strip(a.curcd))
  left join work.fx_dly as dut on dut.datadate=p.datadate and dut.curr='USD'
  left join work.fx_dly as dct2 on dct2.datadate=q.datadate and dct2.curr=upcase(strip(p.curcd))
  left join work.fx_dly as dut2 on dut2.datadate=q.datadate and dut2.curr='USD'
  left join work.sic_bydate as s on a.gvkey=s.gvkey and a.datadate=s.datadate
  where 1979<=a.fyear and a.fyear<=2011;
quit;

data work.levels;
  set work.levels;
  sale_real=sale*flow_cv*infl_avg;
  sale_l1_real=sale_l1*flow_cv_l1*infl_avg_l1;
  sale_l2_real=sale_l2*flow_cv_l2*infl_avg_l2;
  oc_nom=sale-oiadp;
  oc_l1_nom=sale_l1-oiadp_l1;
  oc_real=oc_nom*flow_cv*infl_avg;
  oc_l1_real=oc_l1_nom*flow_cv_l1*infl_avg_l1;
  ib_real=ib*flow_cv*infl_avg;
  ib_l1_real=ib_l1*flow_cv_l1*infl_avg_l1;
  ni_real=ni*flow_cv*infl_avg;
  ni_l1_real=ni_l1*flow_cv_l1*infl_avg_l1;
  at_real=at*stock_cv*infl_avg;
  mv_nom=abs(prcc_f)*csho;
  mv_nom_l1=abs(prcc_l1)*csho_l1;
  mv_real=mv_usd*infl_avg;
  mv_l1_real=mv_usd_l1*infl_avg_l1;
  sale_close=sale*flow_cv*infl_close;
  sale_l1_close=sale_l1*flow_cv_l1*infl_close_l1;
  oc_close=oc_nom*flow_cv*infl_close;
  oc_l1_close=oc_l1_nom*flow_cv_l1*infl_close_l1;
  ib_close=ib*flow_cv*infl_close;
  ib_l1_close=ib_l1*flow_cv_l1*infl_close_l1;
  ni_close=ni*flow_cv*infl_close;
  ni_l1_close=ni_l1*flow_cv_l1*infl_close_l1;
  mv_close=mv_usd*infl_close;
  mv_l1_close=mv_usd_l1*infl_close_l1;
  core_now=(nmiss(sale,oiadp,ni,at,ceq,prcc_f,csho)=0 and
            sale>0 and at>0 and ceq>0 and mv_usd>0);
  if upcase(strip(curcd))='USD' then ib_common_cv=1;
  else if upcase(strip(curcd))='GBP' then ib_common_cv=gbp_usd_ib_l1;
  else if gbp_cur_ib_l1>0 and gbp_usd_ib_l1>0 then
    ib_common_cv=gbp_usd_ib_l1/gbp_cur_ib_l1;
  else ib_common_cv=.;
  if upcase(strip(curcd_l1))='USD' then flow_l1_cv_at_l2=1;
  else if upcase(strip(curcd_l1))='GBP' then flow_l1_cv_at_l2=gbp_usd_ib_l2;
  else if gbp_cur_ib_l2>0 and gbp_usd_ib_l2>0 then
    flow_l1_cv_at_l2=gbp_usd_ib_l2/gbp_cur_ib_l2;
  else flow_l1_cv_at_l2=.;
  fx_complete=(nmiss(flow_cv,price_cv,flow_cv_l1,flow_cv_l2,ib_common_cv,
                     flow_l1_cv_at_l2)=0 and nmiss(mv_usd,mv_usd_l1)=0);
  sale_common=sale*ib_common_cv;
  sale_l1_common=sale_l1*stock_cv_l1;
  oc_common=(sale-oiadp)*ib_common_cv;
  oc_l1_common=(sale_l1-oiadp_l1)*stock_cv_l1;
  sale_l1_common_l2=sale_l1*flow_l1_cv_at_l2;
  sale_l2_common=sale_l2*stock_cv_l2;
  if sale_common>0 and sale_l1_common>0 and sale_l2_common>0 and
     oc_common>0 and oc_l1_common>0 then do;
    dlnrev=log(sale_common*infl_avg)-log(sale_l1_common*infl_avg_l1);
    dlnoc=log(oc_common*infl_avg)-log(oc_l1_common*infl_avg_l1);
    dlnrev_close=log(sale_common*infl_close)-log(sale_l1_common*infl_close_l1);
    dlnoc_close=log(oc_common*infl_close)-log(oc_l1_common*infl_close_l1);
    revdec=(sale_common*infl_avg<sale_l1_common*infl_avg_l1);
    sucdec=(sale_l1_common_l2*infl_avg_l1<sale_l2_common*infl_avg_l2);
  end;
  else call missing(dlnrev,dlnoc,dlnrev_close,dlnoc_close,revdec,sucdec);
  ib_common=ib*ib_common_cv;
  ib_l1_common=ib_l1*stock_cv_l1;
  ni_common_amount=ni*ib_common_cv;
  ni_l1_common_amount=ni_l1*stock_cv_l1;
  two_lag_ok=(nmiss(sale_l1,oiadp_l1,ni_l1,at_l1,ceq_l1,prcc_l1,csho_l1,
                    sale_l2,oiadp_l2,ni_l2,at_l2,ceq_l2,prcc_l2,csho_l2)=0 and
              sale_l1>0 and sale_l2>0 and at_l1>0 and at_l2>0 and
              ceq_l1>0 and ceq_l2>0 and abs(prcc_l1)>0 and abs(prcc_l2)>0 and
              csho_l1>0 and csho_l2>0 and
              sale_l1-oiadp_l1>0 and sale_l2-oiadp_l2>0);
  sich_industry=(not missing(sich) and not (sich>=6000 and sich<=6999) and
                 not (sich>=4900 and sich<=4999));
  crsp_industry=(n_perm=1 and n_sic=1 and not missing(sic_crsp) and
                 not (sic_crsp>=6000 and sic_crsp<=6999) and
                 not (sic_crsp>=4900 and sic_crsp<=4999));
  sich_crsp_conflict=(n_perm=1 and n_sic=1 and not missing(sich) and
                      not missing(sic_crsp) and sich ne sic_crsp);
  industry_screen_conflict=(n_perm=1 and n_sic=1 and not missing(sich) and
                            not missing(sic_crsp) and sich_industry ne crsp_industry);
  sic_source=0; sic_primary=.;
  if not missing(sich) then do; sic_primary=sich; sic_source=1; end;
  else if n_perm=1 and n_sic=1 and not missing(sic_crsp) then do;
    sic_primary=sic_crsp; sic_source=2;
  end;
  main_industry=(not missing(sic_primary) and not (sic_primary>=6000 and sic_primary<=6999) and
                 not (sic_primary>=4900 and sic_primary<=4999));
  if sale>0 and at>0 then asint=log(at/sale);
  else asint=.;
  if sale_real>0 and emp>0 then empint=log(emp/sale_real);
  else empint=.;
  if nmiss(ib_common,flow_cv,stock_cv_l1,mv_usd_l1)=0 and mv_usd_l1>0 then do;
    loss_ib=((ib_common*infl_avg/(mv_usd_l1*infl_avg_l1)>=0) and
             (ib_common*infl_avg/(mv_usd_l1*infl_avg_l1)<=0.01));
    loss_ib_strict=((ib_common*infl_avg/(mv_usd_l1*infl_avg_l1)>0) and
                    (ib_common*infl_avg/(mv_usd_l1*infl_avg_l1)<=0.01));
    loss_close=(ib_common*infl_close/(mv_usd_l1*infl_close_l1)>=0 and
                ib_common*infl_close/(mv_usd_l1*infl_close_l1)<=0.01);
  end;
  else call missing(loss_ib,loss_ib_strict,loss_close);
  if nmiss(ib_common,ib_l1_common,mv_usd_l1)=0 and mv_usd_l1>0 then do;
    edec_ib=((ib_common*infl_avg-ib_l1_common*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)>=0 and
             (ib_common*infl_avg-ib_l1_common*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)<=0.01);
    edec_ib_strict=((ib_common*infl_avg-ib_l1_common*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)>0 and
                    (ib_common*infl_avg-ib_l1_common*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)<=0.01);
    edec_close=((ib_common*infl_close-ib_l1_common*infl_close_l1)/(mv_usd_l1*infl_close_l1)>=0 and
                (ib_common*infl_close-ib_l1_common*infl_close_l1)/(mv_usd_l1*infl_close_l1)<=0.01);
  end;
  else call missing(edec_ib,edec_ib_strict,edec_close);
  if nmiss(ni_common_amount,mv_usd_l1)=0 and mv_usd_l1>0 then do;
    loss_ni=((ni_common_amount*infl_avg/(mv_usd_l1*infl_avg_l1)>=0) and
             (ni_common_amount*infl_avg/(mv_usd_l1*infl_avg_l1)<=0.01));
    loss_ni_strict=((ni_common_amount*infl_avg/(mv_usd_l1*infl_avg_l1)>0) and
                    (ni_common_amount*infl_avg/(mv_usd_l1*infl_avg_l1)<=0.01));
    loss_ni_close=(ni_common_amount*infl_close/(mv_usd_l1*infl_close_l1)>=0 and
                   ni_common_amount*infl_close/(mv_usd_l1*infl_close_l1)<=0.01);
  end;
  else call missing(loss_ni,loss_ni_strict,loss_ni_close);
  if nmiss(ni_common_amount,ni_l1_common_amount,mv_usd_l1)=0 and mv_usd_l1>0 then do;
    edec_ni=((ni_common_amount*infl_avg-ni_l1_common_amount*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)>=0 and
             (ni_common_amount*infl_avg-ni_l1_common_amount*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)<=0.01);
    edec_ni_strict=((ni_common_amount*infl_avg-ni_l1_common_amount*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)>0 and
                    (ni_common_amount*infl_avg-ni_l1_common_amount*infl_avg_l1)/(mv_usd_l1*infl_avg_l1)<=0.01);
    edec_ni_close=((ni_common_amount*infl_close-ni_l1_common_amount*infl_close_l1)/(mv_usd_l1*infl_close_l1)>=0 and
                   (ni_common_amount*infl_close-ni_l1_common_amount*infl_close_l1)/(mv_usd_l1*infl_close_l1)<=0.01);
  end;
  else call missing(edec_ni,edec_ni_strict,edec_ni_close);
  target_alt=max(loss_ib,edec_ib);
  target_alt_strict=max(loss_ib_strict,edec_ib_strict);
  target_alt_ni=max(loss_ni,edec_ni);
  target_alt_ni_strict=max(loss_ni_strict,edec_ni_strict);
  target_alt_close=max(loss_close,edec_close);
  target_alt_ni_close=max(loss_ni_close,edec_ni_close);
  revdec_dlnrev=revdec*dlnrev;
  sucdec_revdec_dlnrev=sucdec*revdec*dlnrev;
  asint_revdec_dlnrev=asint*revdec*dlnrev;
  empint_revdec_dlnrev=empint*revdec*dlnrev;
  loss_ib_dlnrev=loss_ib*dlnrev;
  loss_ib_revdec_dlnrev=loss_ib*revdec*dlnrev;
  loss_ni_dlnrev=loss_ni*dlnrev;
  loss_ni_revdec_dlnrev=loss_ni*revdec*dlnrev;
  loss_ib_strict_dlnrev=loss_ib_strict*dlnrev;
  loss_ib_strict_revdec_dlnrev=loss_ib_strict*revdec*dlnrev;
  loss_ni_strict_dlnrev=loss_ni_strict*dlnrev;
  loss_ni_strict_revdec_dlnrev=loss_ni_strict*revdec*dlnrev;
  edec_ib_dlnrev=edec_ib*dlnrev;
  edec_ib_revdec_dlnrev=edec_ib*revdec*dlnrev;
  edec_ni_dlnrev=edec_ni*dlnrev;
  edec_ni_revdec_dlnrev=edec_ni*revdec*dlnrev;
  edec_ib_strict_dlnrev=edec_ib_strict*dlnrev;
  edec_ib_strict_revdec_dlnrev=edec_ib_strict*revdec*dlnrev;
  edec_ni_strict_dlnrev=edec_ni_strict*dlnrev;
  edec_ni_strict_revdec_dlnrev=edec_ni_strict*revdec*dlnrev;
  target_alt_dlnrev=target_alt*dlnrev;
  target_alt_revdec_dlnrev=target_alt*revdec*dlnrev;
  target_alt_strict_dlnrev=target_alt_strict*dlnrev;
  target_alt_strict_revdec_dlnrev=target_alt_strict*revdec*dlnrev;
  target_alt_ni_dlnrev=target_alt_ni*dlnrev;
  target_alt_ni_revdec_dlnrev=target_alt_ni*revdec*dlnrev;
  target_alt_ni_strict_dlnrev=target_alt_ni_strict*dlnrev;
  revdec_dlnrev_close=revdec*dlnrev_close;
  sucdec_revdec_dlnrev_close=sucdec*revdec*dlnrev_close;
  asint_revdec_dlnrev_close=asint*revdec*dlnrev_close;
  empint_revdec_dlnrev_close=empint*revdec*dlnrev_close;
  loss_close_dlnrev=loss_close*dlnrev_close;
  loss_close_revdec_dlnrev=loss_close*revdec*dlnrev_close;
  edec_close_dlnrev=edec_close*dlnrev_close;
  edec_close_revdec_dlnrev=edec_close*revdec*dlnrev_close;
  target_alt_close_dlnrev=target_alt_close*dlnrev_close;
  target_alt_close_revdec_dlnrev=target_alt_close*revdec*dlnrev_close;
  loss_ni_close_dlnrev=loss_ni_close*dlnrev_close;
  loss_ni_close_revdec_dlnrev=loss_ni_close*revdec*dlnrev_close;
  edec_ni_close_dlnrev=edec_ni_close*dlnrev_close;
  edec_ni_close_revdec_dlnrev=edec_ni_close*revdec*dlnrev_close;
  target_alt_ni_close_dlnrev=target_alt_ni_close*dlnrev_close;
  alt_ni_close_revdec_dlnrev=target_alt_ni_close*revdec*dlnrev_close;
  core_lags=(core_now=1 and price_ok=1 and two_lag_ok=1 and fx_complete=1);
  main_pre=(core_lags=1 and main_industry=1 and
            nmiss(dlnoc,dlnrev,asint,empint,loss_ni,edec_ni,target_alt_ni)=0);
  sich_pre=(core_lags=1 and sich_industry=1 and
            nmiss(dlnoc,dlnrev,asint,empint,loss_ni,edec_ni,target_alt_ni)=0);
  crsp_pre=(core_lags=1 and crsp_industry=1 and
            nmiss(dlnoc,dlnrev,asint,empint,loss_ni,edec_ni,target_alt_ni)=0);
run;

data work.ibes_pre;
  set ibes.statsum_epsus(keep=ticker cusip oftic statpers measure fiscalp fpi
                              estflag curcode numest meanest medest usfirm fpedats
                              actual anndats_act anntims_act curr_act);
  if upcase(strip(vvalue(measure))) ne 'EPS' then delete;
  if upcase(strip(vvalue(fiscalp))) ne 'ANN' then delete;
  if strip(vvalue(fpi)) ne '1' then delete;
  if upcase(strip(vvalue(estflag))) ne 'P' then delete;
  if strip(vvalue(usfirm)) ne '1' then delete;
  if numest<2 or missing(numest) then delete;
  if cmiss(ticker,statpers,fpedats,actual,meanest,medest,anndats_act)>0 then delete;
  if statpers>anndats_act then delete;
  if cmiss(curcode,curr_act)>0 then delete;
  if upcase(strip(vvalue(curcode))) ne upcase(strip(vvalue(curr_act))) then delete;
  if fpedats<'01jan1977'd or fpedats>'31may2012'd then delete;
  ticker=upcase(strip(ticker));
  keep ticker statpers fpedats actual meanest medest numest curcode curr_act
       anndats_act anntims_act;
run;
proc sort data=work.ibes_pre out=work.ibes_dedup nodupkey;
  by ticker fpedats statpers actual meanest medest numest curcode curr_act anndats_act;
run;
proc sql;
  title "I/B/E/S exact duplicate and candidate diagnostics";
  select count(*) as before_exact_dedup from work.ibes_pre;
  select count(*) as after_exact_dedup from work.ibes_dedup;
  create table work.ibes_latest_date as
  select ticker,fpedats,max(statpers) as last_statpers
  from work.ibes_dedup group by ticker,fpedats;
  create table work.ibes_latest_all as
  select a.* from work.ibes_dedup as a
  inner join work.ibes_latest_date as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.last_statpers;
  create table work.ibes_latest_counts as
  select ticker,fpedats,statpers,count(*) as nrow
  from work.ibes_latest_all group by ticker,fpedats,statpers;
  create table work.ibes_latest as
  select a.* from work.ibes_latest_all as a
  inner join work.ibes_latest_counts as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers
  where b.nrow=1;
  create table work.ibes_perm_candidates as
  select distinct a.ticker,a.fpedats,a.statpers,a.actual,a.meanest,a.medest,
         a.curcode,a.curr_act,a.anndats_act,a.anntims_act,h.permno
  from work.ibes_latest as a
  inner join wrdsapps.ibcrsphist as h
    on upcase(a.ticker)=upcase(h.ticker)
   and (missing(h.sdate) or a.statpers>=h.sdate)
   and (missing(h.edate) or a.statpers<=h.edate);
  create table work.ibes_perm_counts as
  select ticker,fpedats,statpers,count(distinct permno) as n_perm
  from work.ibes_perm_candidates group by ticker,fpedats,statpers;
  create table work.ibes_perm_unique as
  select a.* from work.ibes_perm_candidates as a
  inner join work.ibes_perm_counts as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers
  where b.n_perm=1;
  create table work.ibes_gvkey_candidates as
  select distinct a.ticker,a.fpedats,a.statpers,a.actual,a.meanest,a.medest,
         a.curcode,a.curr_act,a.anndats_act,a.anntims_act,a.permno,c.gvkey
  from work.ibes_perm_unique as a
  inner join ccm.ccmxpf_linktable as c
    on a.permno=c.lpermno
   and (missing(c.linkdt) or a.fpedats>=c.linkdt)
   and (missing(c.linkenddt) or a.fpedats<=c.linkenddt);
  create table work.ibes_gvkey_counts as
  select ticker,fpedats,statpers,count(distinct gvkey) as n_gvkey
  from work.ibes_gvkey_candidates group by ticker,fpedats,statpers;
  create table work.ibes_gvkey_unique as
  select a.* from work.ibes_gvkey_candidates as a
  inner join work.ibes_gvkey_counts as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers
  where b.n_gvkey=1;
  create table work.ibes_comp_candidates as
  select distinct a.gvkey,a.fpedats,a.actual,a.meanest,a.medest,a.ticker,
         a.statpers,a.anndats_act,a.anntims_act,a.curcode,a.curr_act,
         b.curcd as comp_curcd
  from work.ibes_gvkey_unique as a
  inner join work.comp_one as b
    on a.gvkey=b.gvkey and a.fpedats=b.datadate
   and upcase(strip(a.curcode))=upcase(strip(b.curcd));
  create table work.ibes_comp_counts as
  select gvkey,fpedats,count(*) as n_forecasts
  from work.ibes_comp_candidates group by gvkey,fpedats;
  create table work.ibes_comp_unique as
  select a.gvkey,a.ticker,a.statpers,a.fpedats,a.anndats_act,a.anntims_act,
         a.actual,a.meanest,a.medest,a.curcode,a.curr_act,a.comp_curcd
  from work.ibes_comp_candidates as a
  inner join work.ibes_comp_counts as b
    on a.gvkey=b.gvkey and a.fpedats=b.fpedats
  where b.n_forecasts=1;
quit;
data work.ibes_linked;
  set work.ibes_comp_unique;
  fyear=year(fpedats);
  mbe_med=actual-medest;
  mbe_mean=actual-meanest;
  keep gvkey ticker statpers fpedats fyear anndats_act anntims_act
       actual meanest medest mbe_med mbe_mean curcode curr_act comp_curcd;
run;

data work.ibus_pre;
  set ibes.statsumu_epsus(keep=ticker statpers measure fiscalp fpi estflag
                               curcode numest meanest medest usfirm fpedats);
  if upcase(strip(vvalue(measure))) ne 'EPS' then delete;
  if upcase(strip(vvalue(fiscalp))) ne 'ANN' then delete;
  if strip(vvalue(fpi)) ne '1' then delete;
  if upcase(strip(vvalue(estflag))) ne 'P' then delete;
  if strip(vvalue(usfirm)) ne '1' then delete;
  if numest<2 or missing(numest) then delete;
  if cmiss(ticker,statpers,fpedats,meanest,medest,curcode)>0 then delete;
  if fpedats<'01jan1977'd or fpedats>'31may2012'd then delete;
  ticker=upcase(strip(ticker));
  keep ticker statpers fpedats meanest medest curcode;
run;
proc sort data=work.ibus_pre out=work.ibus_dedup nodupkey;
  by ticker fpedats statpers meanest medest curcode;
run;

data work.actu_pre;
  set ibes.actu_epsus(keep=ticker pends measure pdicity anndats anntims
                           value curr_act usfirm);
  if upcase(strip(vvalue(measure))) ne 'EPS' then delete;
  if upcase(strip(vvalue(pdicity))) ne 'ANN' then delete;
  if strip(vvalue(usfirm)) ne '1' then delete;
  if cmiss(ticker,pends,anndats,value,curr_act)>0 then delete;
  if pends<'01jan1977'd or pends>'31may2012'd then delete;
  ticker=upcase(strip(ticker));
  fpedats=pends;
  anndats_act=anndats;
  keep ticker fpedats anndats_act anntims value curr_act;
run;
proc sort data=work.actu_pre out=work.actu_dedup nodupkey;
  by ticker fpedats anndats_act value curr_act;
run;

proc sql;
  create table work.ibus_counts as
  select ticker,fpedats,statpers,count(*) as nrows
  from work.ibus_dedup group by ticker,fpedats,statpers;
  create table work.ibus_unique as
  select a.* from work.ibus_dedup as a
  inner join work.ibus_counts as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats and a.statpers=b.statpers
  where b.nrows=1;
  create table work.actu_counts as
  select ticker,fpedats,anndats_act,count(*) as nrows
  from work.actu_dedup group by ticker,fpedats,anndats_act;
  create table work.actu_unique as
  select a.* from work.actu_dedup as a
  inner join work.actu_counts as b
    on a.ticker=b.ticker and a.fpedats=b.fpedats
   and a.anndats_act=b.anndats_act
  where b.nrows=1;
  create table work.penny_pairs as
  select a.gvkey,a.ticker,a.statpers,a.fpedats,a.anndats_act,a.anntims_act,
         a.actual as adj_actual,a.medest as adj_medest,a.curcode as adj_curcode,
         a.curr_act as adj_curr_act,a.comp_curcd,
         u.medest as unadj_medest,u.curcode as unadj_curcode,
         d.value as unadj_actual,d.curr_act as unadj_curr_act,d.anntims as unadj_anntims
  from work.ibes_linked as a
  inner join work.ibus_unique as u
    on a.ticker=u.ticker and a.fpedats=u.fpedats and a.statpers=u.statpers
  inner join work.actu_unique as d
    on a.ticker=d.ticker and a.fpedats=d.fpedats
   and a.anndats_act=d.anndats_act;
quit;

data work.penny_pairs;
  set work.penny_pairs;
  penny_pair=(nmiss(adj_actual,adj_medest,unadj_actual,unadj_medest)=0);
  penny_basis_comparable=.;
  if penny_pair=1 then do;
    penny_basis_comparable=1;
    call missing(ratio_med,ratio_act);
    if unadj_medest=0 then do;
      if adj_medest ne 0 then penny_basis_comparable=0;
    end;
    else do;
      ratio_med=adj_medest/unadj_medest;
      if ratio_med<=0 then penny_basis_comparable=0;
    end;
    if unadj_actual=0 then do;
      if adj_actual ne 0 then penny_basis_comparable=0;
    end;
    else do;
      ratio_act=adj_actual/unadj_actual;
      if ratio_act<=0 then penny_basis_comparable=0;
    end;
    if not missing(ratio_med) and not missing(ratio_act) and
       abs(ratio_med-ratio_act)>1e-6*max(1,abs(ratio_med),abs(ratio_act))
      then penny_basis_comparable=0;
  end;
  if penny_pair=1 and upcase(strip(adj_curcode))='USD' and
     upcase(strip(adj_curr_act))='USD' and upcase(strip(comp_curcd))='USD' and
     upcase(strip(unadj_curcode))='USD' and upcase(strip(unadj_curr_act))='USD'
    then penny_unadj_mbe_usd=unadj_actual-unadj_medest;
  else penny_unadj_mbe_usd=.;
  if not missing(penny_unadj_mbe_usd) then do;
    penny_unadj_round=round(penny_unadj_mbe_usd,1e-10);
    penny_target_unadj=(penny_unadj_round>=0 and penny_unadj_round<=0.01);
  end;
  else call missing(penny_unadj_round,penny_target_unadj);
  keep gvkey fpedats statpers anndats_act unadj_medest unadj_actual
       unadj_curcode unadj_curr_act unadj_anntims penny_pair
       penny_basis_comparable penny_unadj_mbe_usd penny_target_unadj;
run;

proc sql;
  create table work.model_ready as
  select a.*,b.actual,b.meanest,b.medest,b.mbe_med,b.mbe_mean,
         b.statpers as mbe_statpers,b.anndats_act as mbe_anndats_act,
         b.anntims_act as mbe_anntims_act,
         b.curcode as mbe_curcode,b.curr_act as mbe_curr_act,b.comp_curcd,
         c.penny_pair,c.penny_basis_comparable,
         c.penny_unadj_mbe_usd,c.penny_target_unadj,
         c.unadj_medest,c.unadj_actual,c.unadj_curcode,c.unadj_curr_act,
         c.unadj_anntims
  from work.levels as a left join work.ibes_linked as b
    on a.gvkey=b.gvkey and a.datadate=b.fpedats
  left join work.penny_pairs as c
    on a.gvkey=c.gvkey and a.datadate=c.fpedats;
quit;
data work.model_ready;
  set work.model_ready;
  if not missing(mbe_med) and flow_cv>0 then mbe_med_usd=mbe_med*flow_cv;
  else mbe_med_usd=.;
  if not missing(mbe_mean) and flow_cv>0 then mbe_mean_usd=mbe_mean*flow_cv;
  else mbe_mean_usd=.;
  if not missing(mbe_med_usd) then do;
    mbe_med_usd_round=round(mbe_med_usd,1e-10);
    target_mbe_med_raw=(mbe_med_usd>=0 and mbe_med_usd<=0.01);
    target_mbe_med=(mbe_med_usd_round>=0 and mbe_med_usd_round<=0.01);
    target_mbe_med_strict=(mbe_med_usd_round>0 and mbe_med_usd_round<=0.01);
    mbe_med_upper_boundary=(mbe_med_usd>0.01 and mbe_med_usd_round<=0.01);
    mbe_med_lower_boundary=(mbe_med_usd<0 and mbe_med_usd_round>=0);
  end;
  else call missing(mbe_med_usd_round,target_mbe_med_raw,target_mbe_med,
                    target_mbe_med_strict,mbe_med_upper_boundary,mbe_med_lower_boundary);
  if not missing(mbe_mean_usd) then do;
    mbe_mean_usd_round=round(mbe_mean_usd,1e-10);
    target_mbe_mean_raw=(mbe_mean_usd>=0 and mbe_mean_usd<=0.01);
    target_mbe_mean=(mbe_mean_usd_round>=0 and mbe_mean_usd_round<=0.01);
    target_mbe_mean_strict=(mbe_mean_usd_round>0 and mbe_mean_usd_round<=0.01);
    mbe_mean_upper_boundary=(mbe_mean_usd>0.01 and mbe_mean_usd_round<=0.01);
    mbe_mean_lower_boundary=(mbe_mean_usd<0 and mbe_mean_usd_round>=0);
  end;
  else call missing(mbe_mean_usd_round,target_mbe_mean_raw,target_mbe_mean,
                    target_mbe_mean_strict,mbe_mean_upper_boundary,mbe_mean_lower_boundary);
  target_mbe_med_dlnrev=target_mbe_med*dlnrev;
  target_mbe_med_revdec_dlnrev=target_mbe_med*revdec*dlnrev;
  target_mbe_mean_dlnrev=target_mbe_mean*dlnrev;
  target_mbe_mean_revdec_dlnrev=target_mbe_mean*revdec*dlnrev;
  target_mbe_med_dlnrev_close=target_mbe_med*dlnrev_close;
  mbe_med_revdec_dlnrev_close=target_mbe_med*revdec*dlnrev_close;
  target_mbe_mean_dlnrev_close=target_mbe_mean*dlnrev_close;
  mbe_mean_revdec_dlnrev_close=target_mbe_mean*revdec*dlnrev_close;
  analyst_pre=(main_pre=1 and
               nmiss(target_mbe_med,target_mbe_mean,mbe_med_usd,mbe_mean_usd)=0);
  crsp_pre=(crsp_pre=1 and
            nmiss(dlnoc,dlnrev,asint,empint,loss_ni,edec_ni,target_alt_ni)=0);
  sich_pre=(sich_pre=1 and
            nmiss(dlnoc,dlnrev,asint,empint,loss_ni,edec_ni,target_alt_ni)=0);
run;

proc sort data=work.model_ready; by fyear; run;
proc univariate data=work.model_ready(where=(main_pre=1)) noprint;
  by fyear;
  var dlnoc dlnrev asint empint;
  output out=work.main_cut pctlpts=0.5 99.5 pctlpre=oc_ rev_ asi_ emp_ pctlname=low high;
run;
proc univariate data=work.model_ready(where=(sich_pre=1)) noprint;
  by fyear;
  var dlnoc dlnrev asint empint;
  output out=work.sich_cut pctlpts=0.5 99.5 pctlpre=oc_ rev_ asi_ emp_ pctlname=low high;
run;
proc univariate data=work.model_ready(where=(analyst_pre=1)) noprint;
  by fyear;
  var dlnoc dlnrev asint empint;
  output out=work.analyst_cut pctlpts=0.5 99.5 pctlpre=oc_ rev_ asi_ emp_ pctlname=low high;
run;
proc univariate data=work.model_ready(where=(crsp_pre=1)) noprint;
  by fyear;
  var dlnoc dlnrev asint empint;
  output out=work.crsp_cut pctlpts=0.5 99.5 pctlpre=oc_ rev_ asi_ emp_ pctlname=low high;
run;
proc sql;
  create table work.cut_years as
  select fyear from work.main_cut
  union select fyear from work.sich_cut
  union select fyear from work.analyst_cut
  union select fyear from work.crsp_cut;
  create table work.cut_all as
  select k.fyear,a.oc_low as main_oc_low,a.oc_high as main_oc_high,
         a.rev_low as main_rev_low,a.rev_high as main_rev_high,
         a.asi_low as main_asi_low,a.asi_high as main_asi_high,
         a.emp_low as main_emp_low,a.emp_high as main_emp_high,
         d.oc_low as sich_oc_low,d.oc_high as sich_oc_high,
         d.rev_low as sich_rev_low,d.rev_high as sich_rev_high,
         d.asi_low as sich_asi_low,d.asi_high as sich_asi_high,
         d.emp_low as sich_emp_low,d.emp_high as sich_emp_high,
         b.oc_low as analyst_oc_low,b.oc_high as analyst_oc_high,
         b.rev_low as analyst_rev_low,b.rev_high as analyst_rev_high,
         b.asi_low as analyst_asi_low,b.asi_high as analyst_asi_high,
         b.emp_low as analyst_emp_low,b.emp_high as analyst_emp_high,
         c.oc_low as crsp_oc_low,c.oc_high as crsp_oc_high,
         c.rev_low as crsp_rev_low,c.rev_high as crsp_rev_high,
         c.asi_low as crsp_asi_low,c.asi_high as crsp_asi_high,
         c.emp_low as crsp_emp_low,c.emp_high as crsp_emp_high
  from work.cut_years as k
  left join work.main_cut as a on k.fyear=a.fyear
  left join work.sich_cut as d on k.fyear=d.fyear
  left join work.analyst_cut as b on k.fyear=b.fyear
  left join work.crsp_cut as c on k.fyear=c.fyear;
  create table work.ready as
  select a.*,b.main_oc_low,b.main_oc_high,b.main_rev_low,b.main_rev_high,
         b.main_asi_low,b.main_asi_high,b.main_emp_low,b.main_emp_high,
         b.sich_oc_low,b.sich_oc_high,b.sich_rev_low,b.sich_rev_high,
         b.sich_asi_low,b.sich_asi_high,b.sich_emp_low,b.sich_emp_high,
         b.analyst_oc_low,b.analyst_oc_high,b.analyst_rev_low,b.analyst_rev_high,
         b.analyst_asi_low,b.analyst_asi_high,b.analyst_emp_low,b.analyst_emp_high,
         b.crsp_oc_low,b.crsp_oc_high,b.crsp_rev_low,b.crsp_rev_high,
         b.crsp_asi_low,b.crsp_asi_high,b.crsp_emp_low,b.crsp_emp_high
  from work.model_ready as a left join work.cut_all as b on a.fyear=b.fyear;
quit;
data work.ready;
  set work.ready;
  main_sample=(main_pre=1 and dlnoc>main_oc_low and dlnoc<main_oc_high and
               dlnrev>main_rev_low and dlnrev<main_rev_high and
               asint>main_asi_low and asint<main_asi_high and
               empint>main_emp_low and empint<main_emp_high);
  sich_sample=(sich_pre=1 and dlnoc>sich_oc_low and dlnoc<sich_oc_high and
               dlnrev>sich_rev_low and dlnrev<sich_rev_high and
               asint>sich_asi_low and asint<sich_asi_high and
               empint>sich_emp_low and empint<sich_emp_high);
  analyst_sample=(analyst_pre=1 and dlnoc>analyst_oc_low and dlnoc<analyst_oc_high and
                  dlnrev>analyst_rev_low and dlnrev<analyst_rev_high and
                  asint>analyst_asi_low and asint<analyst_asi_high and
                  empint>analyst_emp_low and empint<analyst_emp_high);
  crsp_sample=(crsp_pre=1 and dlnoc>crsp_oc_low and dlnoc<crsp_oc_high and
               dlnrev>crsp_rev_low and dlnrev<crsp_rev_high and
               asint>crsp_asi_low and asint<crsp_asi_high and
               empint>crsp_emp_low and empint<crsp_emp_high);
  main_1987=(sich_sample=1 and fyear>=1987);
  main_usd_sample=(main_sample=1 and upcase(strip(curcd))='USD' and
    upcase(strip(curncd))='USD' and upcase(strip(curcd_l1))='USD' and
    upcase(strip(curncd_l1))='USD' and upcase(strip(curcd_l2))='USD' and
    upcase(strip(curncd_l2))='USD' and upcase(strip(price_cur))='USD' and
    upcase(strip(price_cur_l1))='USD');
  analyst_usd_sample=(analyst_sample=1 and main_usd_sample=1 and
                      upcase(strip(mbe_curcode))='USD');
  penny_same_day=(not missing(mbe_statpers) and not missing(mbe_anndats_act) and
                  mbe_statpers=mbe_anndats_act);
  penny_diag_common=(analyst_sample=1 and penny_pair=1 and
    penny_basis_comparable=1 and not missing(penny_unadj_mbe_usd) and
    not missing(target_mbe_med) and not missing(penny_target_unadj) and
    upcase(strip(curcd))='USD' and upcase(strip(mbe_curcode))='USD' and
    upcase(strip(mbe_curr_act))='USD' and upcase(strip(comp_curcd))='USD' and
    upcase(strip(unadj_curcode))='USD' and upcase(strip(unadj_curr_act))='USD' and
    not missing(mbe_statpers) and not missing(mbe_anndats_act) and
    mbe_statpers<mbe_anndats_act);
  lossni_sample=(main_sample=1 and not missing(loss_ni));
  edecni_sample=(main_sample=1 and not missing(edec_ni));
  ni_ib_common=(main_sample=1 and nmiss(loss_ib,edec_ib,target_alt)=0);
  cpi_close_main=(main_sample=1 and nmiss(dlnoc_close,dlnrev_close,
                          loss_ni_close,edec_ni_close,target_alt_ni_close)=0);
  cpi_close_analyst=(analyst_sample=1 and nmiss(dlnoc_close,dlnrev_close,
                          target_mbe_med)=0);
  label gvkey="Compustat GVKEY" fyear="Fiscal year"
        dlnoc="Change in log operating costs"
        dlnrev="Change in log sales revenue"
        revdec="Revenue decrease"
        sucdec="Successive revenue decrease"
        asint="Log assets to sales"
        empint="Log employees to sales"
        loss_ib="LOSS using IB and inclusive interval"
        edec_ib="EDEC using IB and inclusive interval"
        loss_ni="LOSS using Compustat #172 NI, inclusive interval"
        edec_ni="EDEC using Compustat #172 NI, inclusive interval"
        target_alt_ni="Union of NI-based LOSS and EDEC"
        target_alt="IB-based LOSS or EDEC sensitivity"
        target_mbe_med="MBE using median consensus"
        target_mbe_mean="MBE using mean consensus"
        main_sample="Main sample; SICH with dated CRSP SIC fallback"
        sich_sample="SICH-only sensitivity sample"
        analyst_sample="Analyst MBE estimation sample"
        crsp_sample="Dated CRSP SIC sensitivity sample"
        main_1987="SICH-only sample, 1987-2011"
        main_usd_sample="Main sample, USD reporting and price currencies"
        analyst_usd_sample="Analyst sample, USD reporting and price currencies"
        penny_same_day="I/B/E/S statistical date equals actual announcement date"
        penny_diag_common="USD actual MBE sample; unadjusted values and split basis comparable; strictly pre-announcement consensus";
run;
proc sort data=work.ready out=out.reg;
  by gvkey fyear;
run;
data _null_;
  set out.reg;
  by gvkey fyear;
  if not first.fyear then do;
    put "ERROR: duplicate GVKEY/FYEAR remains in analysis handoff";
    abort cancel;
  end;
run;

proc sql;
  title "Annual construction and sample attrition diagnostics";
  select fyear,count(*) as firm_year_rows,
         sum(core_now) as current_complete_positive,
         sum(core_now and price_ok) as price_over_one,
         sum(core_now and price_ok and two_lag_ok and fx_complete) as two_lag_fx_complete,
         sum(main_pre) as main_primary_pretrim,
         sum(main_sample) as main_primary_final,
         sum(sich_pre) as sich_only_pretrim,
         sum(sich_sample) as sich_only_final,
         sum(sic_source=2) as dated_crsp_fallback,
         sum(sich_crsp_conflict) as sic_source_conflicts,
         sum(industry_screen_conflict) as industry_screen_conflicts,
         sum(analyst_pre) as analyst_pretrim,
         sum(analyst_sample) as analyst_final,
         sum(crsp_pre) as crsp_sic_pretrim,
         sum(crsp_sample) as crsp_sic_final,
         sum(main_1987) as sich_only_1987_2011,
         sum(main_usd_sample) as usd_only_sample
  from out.reg group by fyear order by fyear;
  select count(*) as main_primary_final_n,
         count(distinct gvkey) as main_primary_firms,
         min(fyear) as main_first_year,max(fyear) as main_last_year,
         sum(sic_source=2) as dated_crsp_fallback_rows,
         sum(sich_crsp_conflict) as exact_sich_crsp_conflicts,
         sum(industry_screen_conflict) as industry_screen_conflicts
  from out.reg where main_sample=1;
  select count(*) as analyst_final_n,
         count(distinct gvkey) as analyst_firms,
         min(fyear) as analyst_first_year,max(fyear) as analyst_last_year,
         sum(target_mbe_med) as median_target_ones,
         sum(target_mbe_mean) as mean_target_ones,
         sum(mbe_med_upper_boundary) as median_upper_cent_recovered,
         sum(mbe_med_lower_boundary) as median_zero_boundary_recovered,
         sum(mbe_mean_upper_boundary) as mean_upper_cent_recovered,
         sum(mbe_mean_lower_boundary) as mean_zero_boundary_recovered
  from out.reg where analyst_sample=1;
  title "Matched USD one-cent and split-basis diagnostic";
  select sum(analyst_sample=1 and penny_same_day=1) as baseline_same_day_rows,
         sum(analyst_sample=1 and penny_pair=1 and upcase(strip(curcd))='USD' and
             upcase(strip(mbe_curcode))='USD' and upcase(strip(mbe_curr_act))='USD' and
             upcase(strip(comp_curcd))='USD' and upcase(strip(unadj_curcode))='USD' and
             upcase(strip(unadj_curr_act))='USD') as usd_exact_unadjusted_pairs,
         sum(analyst_sample=1 and penny_basis_comparable=1 and
             upcase(strip(curcd))='USD' and upcase(strip(mbe_curcode))='USD' and
             upcase(strip(mbe_curr_act))='USD' and upcase(strip(comp_curcd))='USD' and
             upcase(strip(unadj_curcode))='USD' and upcase(strip(unadj_curr_act))='USD')
             as usd_split_comparable_pairs,
         sum(analyst_sample=1 and penny_basis_comparable=0 and
             upcase(strip(curcd))='USD' and upcase(strip(mbe_curcode))='USD' and
             upcase(strip(mbe_curr_act))='USD' and upcase(strip(comp_curcd))='USD' and
             upcase(strip(unadj_curcode))='USD' and upcase(strip(unadj_curr_act))='USD')
             as usd_split_incomparable_pairs,
         sum(penny_diag_common=1) as diag_common_n,
         sum(penny_diag_common=1 and target_mbe_med=1) as adjusted_penny_targets,
         sum(penny_diag_common=1 and penny_target_unadj=1) as unadjusted_penny_targets
  from out.reg;
  title "Bounded EPS value and interval-tail diagnostics";
  select count(*) as analyst_rows,
         min(mbe_med_usd) as med_error_min_usd,
         max(mbe_med_usd) as med_error_max_usd,
         min(mbe_mean_usd) as mean_error_min_usd,
         max(mbe_mean_usd) as mean_error_max_usd,
         sum(abs(mbe_med_usd)>1) as med_error_gt_1_usd,
         sum(abs(mbe_med_usd)>100) as med_error_gt_100_usd,
         sum(abs(mbe_med_usd)>100000) as med_error_gt_100k_usd,
         sum(abs(mbe_mean_usd)>1) as mean_error_gt_1_usd,
         sum(abs(mbe_mean_usd)>100) as mean_error_gt_100_usd,
         sum(abs(mbe_mean_usd)>100000) as mean_error_gt_100k_usd,
         sum(abs(actual)>100) as actual_gt_100_source_units,
         sum(abs(medest)>100) as medest_gt_100_source_units,
         max(abs(actual)) as max_abs_actual_source_units,
         max(abs(medest)) as max_abs_medest_source_units,
         sum(actual in (-9999999,-999999,-99999,99999,999999,9999999)) as actual_exact_sentinels,
         sum(medest in (-9999999,-999999,-99999,99999,999999,9999999)) as medest_exact_sentinels,
         sum(abs(mbe_med_usd)>100000 and abs(actual)>100 and abs(medest)>100) as extreme_both_eps_large,
         sum(abs(mbe_med_usd)>100000 and abs(actual/medest)>=1.9 and abs(actual/medest)<=2.1) as extreme_ratio_near_2,
         sum(abs(mbe_med_usd)>100000 and abs(actual/medest)>=0.475 and abs(actual/medest)<=0.525) as extreme_ratio_near_half,
         sum(abs(mbe_med_usd)>1 and target_mbe_med=1) as med_extreme_target_rows,
         sum(abs(mbe_mean_usd)>1 and target_mbe_mean=1) as mean_extreme_target_rows
  from out.reg where analyst_sample=1;
  create table work.mbe_actual_freq as
    select actual,count(*) as n from out.reg
    where analyst_sample=1 and abs(mbe_med_usd)>100000
    group by actual;
  create table work.mbe_medest_freq as
    select medest,count(*) as n from out.reg
    where analyst_sample=1 and abs(mbe_med_usd)>100000
    group by medest;
  select count(*) as distinct_extreme_actuals,max(n) as max_repeat_actual
  from work.mbe_actual_freq;
  select count(*) as distinct_extreme_medests,max(n) as max_repeat_medest
  from work.mbe_medest_freq;
  select count(*) as crsp_sic_final_n,
         count(distinct gvkey) as crsp_sic_firms,
         min(fyear) as crsp_first_year,max(fyear) as crsp_last_year
  from out.reg where crsp_sample=1;
  select sum(loss_ni=0) as ni_loss_zero,
         sum(edec_ni=0) as ni_edec_zero,
         sum(loss_ni ne loss_ni_strict) as ni_loss_boundary_changes,
         sum(edec_ni ne edec_ni_strict) as ni_edec_boundary_changes,
         sum(loss_ni) as ni_loss_target_rows,
         sum(edec_ni) as ni_edec_target_rows,
         sum(loss_ib=1) as ib_loss_target_rows,
         sum(edec_ib=1) as ib_edec_target_rows
  from out.reg where main_sample=1;
  select sum(n_perm>1) as ambiguous_sic_permno_gvkey_dates,
         sum(n_sic>1) as ambiguous_sic_codes_gvkey_dates,
         sum(missing(sich)) as rows_without_sich,
         sum(not missing(sic_crsp)) as rows_with_dated_crsp_sic,
         sum(sic_source=2) as fallback_sic_source_rows,
         sum(sich_crsp_conflict) as exact_sich_crsp_conflict_rows
  from out.reg;
  select sum(target_mbe_med) as median_target_count,
         sum(target_mbe_mean) as mean_target_count,
         sum(analyst_usd_sample) as analyst_usd_sample_n,
         count(*) as linked_forecast_count
  from out.reg where nmiss(target_mbe_med,target_mbe_mean)=0;
quit;

proc sql;
  title "Analyst candidate and ambiguity diagnostics";
  select count(*) as latest_candidates from work.ibes_latest;
  select count(*) as candidates_linked_to_permno from work.ibes_perm_unique;
  select count(*) as candidates_linked_to_gvkey from work.ibes_gvkey_unique;
  select count(*) as unique_forecast_keys from work.ibes_comp_unique;
  select count(*) as multiple_permno_keys from work.ibes_perm_counts where n_perm>1;
  select count(*) as multiple_gvkey_keys from work.ibes_gvkey_counts where n_gvkey>1;
  select count(*) as multiple_forecast_keys from work.ibes_comp_counts where n_forecasts>1;
  title "Unadjusted I/B/E/S exact-key diagnostics";
  select count(*) as unadj_summ_ambig_keys
  from work.ibus_counts where nrows>1;
  select count(*) as unadjusted_actual_ambiguous_keys
  from work.actu_counts where nrows>1;
  select count(*) as matched_adjusted_summary_keys from work.penny_pairs;
quit;
title;
