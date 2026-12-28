/* W2623598673: Ahmed and Duellman (2013), source-mapped annual build. */
options errorabend;

/* Check assigned inputs by ordinal only; never print resolved local filenames. */
data _null_;
  array f[12] $2048 _temporary_;
  f[1]=sysget('ACCTREPL_INPUT_1'); f[2]=sysget('ACCTREPL_INPUT_2');
  f[3]=sysget('ACCTREPL_INPUT_3'); f[4]=sysget('ACCTREPL_INPUT_4');
  f[5]=sysget('ACCTREPL_INPUT_5'); f[6]=sysget('ACCTREPL_INPUT_6');
  f[7]=sysget('ACCTREPL_INPUT_7'); f[8]=sysget('ACCTREPL_INPUT_8');
  f[9]=sysget('ACCTREPL_INPUT_9'); f[10]=sysget('ACCTREPL_INPUT_10');
  f[11]=sysget('ACCTREPL_INPUT_11'); f[12]=sysget('ACCTREPL_INPUT_12');
  do i=1 to 12;
    if missing(strip(f[i])) or not fileexist(strip(f[i])) then do;
      putlog 'ERROR: Assigned preparation input unavailable; input ordinal=' i;
      abort cancel;
    end;
  end;
run;

/* Exact catalog tables, all read-only. */
libname comp    "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname compsec "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/security" access=readonly;
libname crsp    "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm     "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname exec    "%sysget(ACCTREPL_SAS_ROOT)/comp/execcomp" access=readonly;
libname tfn     "%sysget(ACCTREPL_SAS_ROOT)/tfn/insiders" access=readonly;
libname risk    "%sysget(ACCTREPL_SAS_ROOT)/riskmetrics/directors" access=readonly;
filename ffzip zip "%sysget(ACCTREPL_INPUT_12)" member='Siccodes48.txt';

/* Parse and use every interval from the pinned Fama-French 48 SIC file. */
data work.ff48;
  length line $240 ffgroup low_sic high_sic 8;
  retain ffgroup 0;
  infile ffzip truncover lrecl=240;
  input line $char240.;
  if prxmatch('/^\s*[0-9]+\s+/',line) then ffgroup=input(scan(strip(line),1,' '),best12.);
  else if prxmatch('/^\s*[0-9]{4}-[0-9]{4}/',line) then do;
    low_sic=input(substrn(strip(line),1,4),4.);
    high_sic=input(substrn(strip(line),6,4),4.);
    if ffgroup>=1 and ffgroup<=48 then output;
  end;
  keep ffgroup low_sic high_sic;
run;
proc sort data=work.ff48 nodupkey; by ffgroup low_sic high_sic; run;
proc sql noprint;
  select count(*),count(distinct ffgroup) into :ff48_interval_n trimmed,:ff48_group_n trimmed
  from work.ff48;
quit;
data _null_;
  if &ff48_interval_n ne 598 or &ff48_group_n ne 48 then do;
    putlog 'ERROR: Pinned FF48 interval/group count mismatch.';
    abort cancel;
  end;
run;

/* Industrial, domestic, consolidated, standard USD FUNDA history. Do not shorten lags to 1988. */
data work.funda_raw;
  set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd cusip fyr at capx ceq csho dlc dltt dp dpc ib ni oancf revt sale xad xrd sich mkvalt prcc_f lt
                 where=(fyear>=1986 and fyear<=2010 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and curcd='USD'));
  if missing(gvkey) or missing(datadate) or missing(fyear) then delete;
  sic=input(strip(vvalue(sich)),best12.);
  if not missing(sic) then sic2=floor(sic/100);
  me=abs(prcc_f)*csho;
run;
proc sql;
  create table work.funda0 as
  select a.*,b.ffgroup
  from work.funda_raw as a left join work.ff48 as b
    on a.sic>=b.low_sic and a.sic<=b.high_sic;
quit;
proc sort data=work.funda0; by gvkey fyear datadate; run;
/* Keep only an exactly unique eligible FUNDA observation per GVKEY/FYEAR. */
data work.funda;
  set work.funda0;
  by gvkey fyear datadate;
  if first.fyear and last.fyear;
run;
proc sort data=work.funda; by gvkey fyear; run;
data work.funda_lag;
  set work.funda;
  by gvkey;
  retain p_year p_date p_at p_sale p_me p_ni p_ib p_oancf p_rev p_debtlt;
  if first.gvkey then call missing(p_year,p_date,p_at,p_sale,p_me,p_ni,p_ib,p_oancf,p_rev,p_debtlt);
  if not first.gvkey and fyear=p_year+1 and not missing(p_date) and not missing(datadate)
     and intck('month',p_date,datadate)=12 then do;
    lag_date=p_date; lag_at=p_at; lag_sale=p_sale; lag_me=p_me; lag_ni=p_ni; lag_ib=p_ib;
    lag_oancf=p_oancf; lag_rev=p_rev; lag_debtlt=p_debtlt;
  end;
  else call missing(lag_date,lag_at,lag_sale,lag_me,lag_ni,lag_ib,lag_oancf,lag_rev,lag_debtlt);
  if lag_me>0 and not missing(ib) then ni_me=ib/lag_me;
  if lag_at>0 then assetgrowth=(at-lag_at)/lag_at;
  if lag_sale>0 and not missing(sale) then salesgrowth=(sale-lag_sale)/lag_sale;
  if at>0 then do;
    if not missing(lt) then leverage_lt=lt/at;
    if not missing(dlc) or not missing(dltt) then leverage_total=sum(dlc,dltt)/at;
  end;
  if at>0 and lag_at>0 then cfassets=oancf/((at+lag_at)/2);
  if sale>0 and not missing(xrd) and not missing(xad) then rd_ad_sales=(xrd+xad)/sale;
  p_year=fyear; p_date=datadate; p_at=at; p_sale=sale; p_me=me; p_ni=ni; p_ib=ib;
  p_oancf=oancf; p_rev=revt; p_debtlt=lt;
  format datadate lag_date date9.;
run;
/* Two further adjacent fiscal years for the Kim-Skinner growth term and five-year windows. */
proc sql;
  create table work.funda_hist as
  select a.*,b.lag_sale as lag2_sale,b.lag_at as lag2_at,b.lag_date as lag2_date
  from work.funda_lag as a left join work.funda_lag as b
   on a.gvkey=b.gvkey and b.fyear=a.fyear-1 and not missing(b.datadate) and not missing(a.datadate)
    and intck('month',b.datadate,a.datadate)=12;
quit;
data work.funda_hist;
  set work.funda_hist;
  if lag_me>0 and not missing(ib) then ni_me=ib/lag_me;
  if at>0 then do;
    me=abs(prcc_f)*csho;
    if me>0 and not missing(ceq) and ceq ne 0 then mtb=me/ceq;
    size=log(at);
    if not missing(lt) then leverage_lt=lt/at;
    if not missing(dlc) or not missing(dltt) then leverage_total=sum(dlc,dltt)/at;
  end;
  if lag_at>0 then assetgrowth=(at-lag_at)/lag_at;
  if lag_sale>0 then salesgrowth=(sale-lag_sale)/lag_sale;
  if lag_at>0 and at>0 then cfassets=oancf/((at+lag_at)/2);
  if sale>0 and not missing(xrd) and not missing(xad) then rd_ad_sales=(xrd+xad)/sale;
  if sale>0 then rd_ad_sales_zero=(sum(0,xrd,xad))/sale;
run;

/* Valid dated CCM LC/LU links, preserving primary-link priority without arbitrary identities. */
data work.ccm0;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt);
  if upcase(strip(linktype)) not in ('LC','LU') then delete;
  if upcase(strip(linkprim)) not in ('P','C') then delete;
  if missing(lpermno) then delete;
  if missing(linkdt) then linkdt='01jan1900'd;
  if missing(linkenddt) then linkenddt='31dec9999'd;
run;
proc sql;
  create table work.fp as
  select a.gvkey,a.fyear,a.datadate,count(distinct b.lpermno) as np,max(b.lpermno) as permno_p
  from work.funda_hist as a left join work.ccm0 as b
   on a.gvkey=b.gvkey and b.linkprim='P' and b.linkdt<=a.datadate and a.datadate<=b.linkenddt
  group by a.gvkey,a.fyear,a.datadate;
  create table work.fc as
  select a.gvkey,a.fyear,a.datadate,count(distinct b.lpermno) as nc,max(b.lpermno) as permno_c
  from work.funda_hist as a left join work.ccm0 as b
   on a.gvkey=b.gvkey and b.linkprim='C' and b.linkdt<=a.datadate and a.datadate<=b.linkenddt
  group by a.gvkey,a.fyear,a.datadate;
quit;
proc sort data=work.fp; by gvkey fyear datadate; run;
proc sort data=work.fc; by gvkey fyear datadate; run;
data work.funda_links;
  merge work.fp work.fc;
  by gvkey fyear datadate;
  if np=1 then permno=permno_p;
  else if np=0 and nc=1 then permno=permno_c;
  if not missing(permno);
run;

/* Basu return: monthly observations in months +4 through +15 after t-1 fiscal-end.
   The source-supported +5 through +16 window is retained as a timing sensitivity. */
proc sql;
  create table work.monthwin0 as
  select a.gvkey,a.fyear,a.datadate,a.lag_date,a.me,a.ni_me,a.mtb,a.at,a.lag_at,a.sale,a.lag_sale,
         a.ib,a.oancf,a.dlc,a.dltt,a.lt,a.leverage_lt,a.leverage_total,a.cfassets,a.rd_ad_sales,a.sic,a.sic2,a.ffgroup,a.size,
         l.permno,m.date,m.ret
  from work.funda_hist as a inner join work.funda_links as l
   on a.gvkey=l.gvkey and a.fyear=l.fyear
  inner join crsp.msf as m
   on l.permno=m.permno and not missing(a.lag_date)
    and intck('month',a.lag_date,m.date)>=4 and intck('month',a.lag_date,m.date)<=16
  where a.fyear>=1987 and a.fyear<=2009;
quit;
proc sort data=work.monthwin0; by gvkey fyear date; run;
data work.annret;
  set work.monthwin0;
  by gvkey fyear;
  retain nr nr_alt sumlog sumlog_alt sd_n sd_sum sd_sq sd_cube;
  if first.fyear then do; nr=0; nr_alt=0; sumlog=0; sumlog_alt=0; sd_n=0; sd_sum=0; sd_sq=0; sd_cube=0; end;
  offset=intck('month',lag_date,date);
  if not missing(ret) and ret>-1 then do;
    if offset>=4 and offset<=15 then do;
      nr+1; sumlog+log(1+ret); sd_n+1; sd_sum+ret; sd_sq+ret*ret; sd_cube+ret*ret*ret;
    end;
    if offset>=5 and offset<=16 then do; nr_alt+1; sumlog_alt+log(1+ret); end;
  end;
  if last.fyear then do;
    if nr=12 then buyhold=exp(sumlog)-1; else buyhold=.;
    if nr_alt=12 then buyhold_alt=exp(sumlog_alt)-1; else buyhold_alt=.;
    if sd_n>1 then sd_ret=sqrt(max(0,(sd_sq-sd_sum*sd_sum/sd_n)/(sd_n-1))); else sd_ret=.;
    if sd_n>2 and sd_ret>0 then momskew=((sd_cube-3*(sd_sum/sd_n)*sd_sq+2*sd_n*(sd_sum/sd_n)**3)/sd_n)/(sd_ret**3); else momskew=.;
    output;
  end;
  keep gvkey fyear buyhold buyhold_alt sd_ret momskew nr nr_alt;
run;

/* Kim-Skinner: monthly returns and fiscal close; all monthly index joins use actual MSF.DATE. */
proc sql;
  create table work.kswin0 as
  select a.gvkey,a.fyear,a.lag_date,a.datadate,l.permno,m.date,m.ret,m.vol,m.cfacshr,m.shrout,i.vwretd,
         (m.vol*m.cfacshr) as adjvol
  from work.funda_hist as a inner join work.funda_links as l
   on a.gvkey=l.gvkey and a.fyear=l.fyear
  inner join crsp.msf as m
   on l.permno=m.permno and not missing(a.lag_date)
    and intck('month',a.lag_date,m.date)>=1 and intck('month',a.lag_date,m.date)<=12
  left join crsp.msi as i on m.date=i.date
  where a.fyear>=1987 and a.fyear<=2009;
  create table work.ksbase as
  select a.gvkey,a.fyear,mean(m.shrout*m.cfacshr) as base_shares
  from work.funda_hist as a inner join work.funda_links as l on a.gvkey=l.gvkey and a.fyear=l.fyear
  left join crsp.msf as m on l.permno=m.permno and not missing(a.lag_date) and not missing(m.date)
    and year(m.date)=year(a.lag_date) and month(m.date)=month(a.lag_date)
  where not missing(a.lag_date)
  group by a.gvkey,a.fyear;
quit;
data work.kswin;
  set work.kswin0;
  if not missing(ret) and ret>-1 then lret=log(1+ret);
  if not missing(vwretd) and vwretd>-1 then lmarket=log(1+vwretd);
run;
proc means data=work.kswin nway noprint;
  class gvkey fyear;
  var ret vwretd lret lmarket adjvol;
  output out=work.ksmom(drop=_type_ _freq_)
    n(ret)=ks_nret n(vwretd)=ks_nmkt n(lret)=ks_nlog n(lmarket)=ks_nmlog n(adjvol)=ks_nvol
    std(ret)=ks_sd skewness(ret)=ks_skew sum(lret)=ks_sumlog sum(lmarket)=ks_summkt sum(adjvol)=ks_volume;
run;
proc sql;
  create table work.ksyear as
  select a.*,b.base_shares,
    case when a.ks_nret=12 and a.ks_nmkt=12 and a.ks_nlog=12 and a.ks_nmlog=12 then exp(a.ks_sumlog)-exp(a.ks_summkt) else . end as ks_mktadjret,
    case when a.ks_nvol=12 and b.base_shares>0 then a.ks_volume/(10*b.base_shares) else . end as ks_turnover
  from work.ksmom as a left join work.ksbase as b on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;


/* Membership: last cross-sectional SEC_SPIND trading date, then dated meeting CUSIP links. */
proc sql;
  create table work.spind_close as
  select year(datadate) as year,max(datadate) as chosen format=date9.
  from compsec.sec_spind
  where datadate>='01jan1993'd and datadate<='31dec2001'd and sphmid in (400,500,600)
    and (year(datadate)>=1996 or sphmid=500)
  group by calculated year;
  create table work.spind_members as
  select distinct c.year,s.gvkey,s.sphmid as idx
  from work.spind_close as c inner join compsec.sec_spind as s on s.datadate=c.chosen
  where not missing(s.gvkey) and ((c.year<1996 and s.sphmid=500) or (c.year>=1996 and s.sphmid in (400,500,600)));
quit;
data work.risk_raw0;
  length key6 $6 key8 $8 idx 8 label_text $40;
  set risk.directors(in=old keep=year cusip meetingdate indexname where=(year>=2002 and year<=2006) rename=(cusip=cusip_s))
      risk.rmdirectors(in=newer keep=year cusip meetingdate indexname where=(year>=2007 and year<=2009) rename=(cusip=cusip_l));
  if missing(meetingdate) or missing(indexname) then delete;
  if old then do; key6=substrn(compress(upcase(cusip_s),' -'),1,6); key8=''; end;
  if newer then do; key6=substrn(compress(upcase(cusip_l),' -'),1,6); key8=substrn(compress(upcase(cusip_l),' -'),1,8); end;
  label_text=upcase(strip(indexname));
  if index(label_text,'500') then idx=500;
  else if index(label_text,'400') or index(label_text,'MID') then idx=400;
  else if index(label_text,'600') or index(label_text,'SMALL') then idx=600;
  else delete;
  if missing(key6) then delete;
  keep year key6 key8 meetingdate idx;
run;
proc sort data=work.risk_raw0 nodupkey; by year key6 key8 meetingdate idx; run;
data work.risk_raw;
  set work.risk_raw0;
  rid=_n_;
run;
proc sql;
  create table work.risk_exact as
  select r.rid,r.year,r.key6,r.key8,r.meetingdate,r.idx,
    count(distinct l.gvkey) as n_gvkey,count(distinct m.permno) as n_permno,max(l.gvkey) as gvkey
  from work.risk_raw as r left join crsp.msenames as m
   on substrn(compress(upcase(m.ncusip),' -'),1,6)=r.key6
   and (r.key8='' or compress(upcase(m.ncusip),' -')=r.key8)
   and m.namedt<=r.meetingdate and (missing(m.nameendt) or m.nameendt>=r.meetingdate)
  left join work.ccm0 as l on m.permno=l.lpermno and l.linkdt<=r.meetingdate and l.linkenddt>=r.meetingdate
  group by r.rid,r.year,r.key6,r.key8,r.meetingdate,r.idx;
  create table work.risk6 as
  select r.rid,count(distinct l.gvkey) as n_gvkey,count(distinct m.permno) as n_permno,max(l.gvkey) as gvkey
  from work.risk_raw as r left join crsp.msenames as m
   on substrn(compress(upcase(m.ncusip),' -'),1,6)=r.key6
   and m.namedt<=r.meetingdate and (missing(m.nameendt) or m.nameendt>=r.meetingdate)
  left join work.ccm0 as l on m.permno=l.lpermno and l.linkdt<=r.meetingdate and l.linkenddt>=r.meetingdate
  where r.key8 ne '' group by r.rid;
  create table work.risk_members as
  select distinct year,gvkey,idx from work.risk_exact where n_gvkey=1 and n_permno=1
  union
  select distinct r.year,f.gvkey,r.idx
  from work.risk_raw as r inner join work.risk_exact as e on r.rid=e.rid
  inner join work.risk6 as f on r.rid=f.rid
  where r.key8 ne '' and e.n_gvkey=0 and e.n_permno=0 and f.n_gvkey=1 and f.n_permno=1;
  create table work.membership0 as
  select members.year,members.gvkey,max(members.idx) as idx,
    count(distinct members.idx) as n_idx
  from (
    select year,gvkey,idx from work.spind_members
    union all
    select year,gvkey,idx from work.risk_members
  ) as members
  group by members.year,members.gvkey
  having calculated n_idx=1;
quit;


/* Unique CEOANN='CEO' firm-year records, dated names and same-company person history. */
data work.ceo_raw;
  set exec.anncomp(keep=gvkey execid year ceoann exec_lname exec_fname exec_fullname becameceo leftofc
       shrown_excl_opts shrown_excl_opts_pct shrown_tot shrown_tot_pct opt_unex_exer_num opt_unex_exer_est_val);
  if ceoann ne 'CEO' or missing(gvkey) or missing(execid) then delete;
  execid_c=strip(vvalue(execid));
  ceo_lname=compress(upcase(strip(exec_lname)),,'ka');
  ceo_fname=compress(upcase(strip(exec_fname)),,'ka');
  ceo_name=catx(' ',strip(exec_fname),strip(exec_lname));
  own_direct=shrown_excl_opts_pct/100;
  own_shares=shrown_excl_opts;
  keep gvkey year execid_c ceo_lname ceo_fname ceo_name becameceo leftofc own_direct own_shares shrown_tot shrown_tot_pct opt_unex_exer_num opt_unex_exer_est_val;
run;
proc sql;
  create table work.unique_ceo_keys as
  select gvkey,year,count(*) as n_ceo
  from work.ceo_raw group by gvkey,year having count(*)=1;
quit;
proc sql;
  create table work.ceo0 as
  select a.* from work.ceo_raw as a inner join work.unique_ceo_keys as b
   on a.gvkey=b.gvkey and a.year=b.year;
quit;
proc sort data=work.ceo0; by gvkey execid_c year; run;
data work.ceo;
  set work.ceo0;
  by gvkey execid_c year;
  retain py phold pown;
  if first.execid_c then call missing(py,phold,pown);
  if not first.execid_c and year=py+1 then do; prior_hold=phold; prior_own=pown; end;
  else call missing(prior_hold,prior_own);
  py=year; phold=own_shares; pown=own_direct;
run;

/* Holder67 uses option value/number over price less option value/number.
   Main onset is first high year, conditional on two distinct high years. */
proc sql;
  create table work.ceo_funda as
  select a.*,c.execid_c,c.ceo_lname,c.ceo_fname,c.ceo_name,c.becameceo,c.leftofc,
         c.own_direct,c.own_shares,c.prior_hold,c.prior_own,c.shrown_tot,c.shrown_tot_pct,
         c.opt_unex_exer_num,c.opt_unex_exer_est_val,
         case when not missing(a.lag_date) and (missing(c.becameceo) or c.becameceo<=a.lag_date)
                   and (missing(c.leftofc) or c.leftofc>=a.datadate) then 1 else 0 end as role_full_year
  from work.funda_hist as a inner join work.ceo as c on a.gvkey=c.gvkey and a.fyear=c.year;
quit;
data work.ceo_options0;
  set work.ceo_funda;
  if not missing(opt_unex_exer_num) and opt_unex_exer_num=0 then holder_high=0;
  else if not missing(opt_unex_exer_num) and opt_unex_exer_num>0 and not missing(opt_unex_exer_est_val) and not missing(prcc_f) then do;
    opt_avg=opt_unex_exer_est_val/opt_unex_exer_num;
    opt_strike=abs(prcc_f)-opt_avg;
    if opt_strike>0 then holder_high=(opt_avg/opt_strike>0.67);
  end;
run;
proc sort data=work.ceo_options0; by gvkey execid_c fyear; run;
data work.holder_dates;
  set work.ceo_options0;
  by gvkey execid_c;
  retain high_n first_high second_high;
  if first.execid_c then do; high_n=0; call missing(first_high,second_high); end;
  if fyear>=1993 and fyear<=2009 and holder_high=1 then do;
    high_n+1;
    if high_n=1 then first_high=fyear;
    if high_n=2 then second_high=fyear;
  end;
  if last.execid_c then output;
  keep gvkey execid_c high_n first_high second_high;
run;
proc sql;
  create table work.holder_flags as
  select a.gvkey,a.fyear,a.execid_c,a.holder_high,b.high_n,b.first_high,b.second_high,
    case when b.high_n>=2 and a.fyear>=b.first_high then 1
         when b.high_n>=2 and a.fyear<b.first_high then 0
         when not missing(a.holder_high) then 0 else . end as oc_holder,
    case when b.high_n>=2 and a.fyear>=b.second_high then 1
         when b.high_n>=2 and a.fyear<b.second_high then 0
         when not missing(a.holder_high) then 0 else . end as oc_holder_second,
    case when b.high_n>=1 and a.fyear>=b.first_high then 1
         when b.high_n>=1 and a.fyear<b.first_high then 0
         when not missing(a.holder_high) then 0 else . end as oc_holder_one
  from work.ceo_options0 as a left join work.holder_dates as b
   on a.gvkey=b.gvkey and a.execid_c=b.execid_c;
quit;

/* Split-consistent same-CEO share increase; direct percentage remains the Own measure. */
proc sql;
  create table work.own_split as
  select c.gvkey,c.fyear,c.execid_c,c.own_shares,c.prior_hold,c.role_full_year,
         prev.role_full_year as prior_role_full_year,
         l.permno as cur_permno,pl.permno as prior_permno,m.cfacshr as cur_cfac,pm.cfacshr as prior_cfac
  from work.ceo_options0 as c
  left join work.ceo_options0 as prev
    on c.gvkey=prev.gvkey and prev.fyear=c.fyear-1 and c.execid_c=prev.execid_c
  left join work.funda_links as l on c.gvkey=l.gvkey and c.fyear=l.fyear
  left join work.funda_links as pl on c.gvkey=pl.gvkey and pl.fyear=c.fyear-1
  left join crsp.msf as m on l.permno=m.permno and not missing(l.datadate) and not missing(m.date)
    and year(m.date)=year(l.datadate) and month(m.date)=month(l.datadate)
  left join crsp.msf as pm on pl.permno=pm.permno and not missing(pl.datadate) and not missing(pm.date)
    and year(pm.date)=year(pl.datadate) and month(pm.date)=month(pl.datadate);
quit;
data work.own_split;
  set work.own_split;
  if role_full_year=1 and cur_permno=prior_permno and cur_cfac>0 and prior_cfac>0 and prior_hold>0 and own_shares>=0 then
    own_increase=(own_shares*cur_cfac)/(prior_hold*prior_cfac)-1;
  else own_increase=.;
run;

/* TFN open-market trades: exact CUSIP6+CUSIP2, valid dated names/CCM, role/date/name checks. */
data work.tfn0;
  set tfn.table1(keep=dcn seqnum formtype fdate maintdate amend cleanse ownership personid owner cusip6 cusip2 trancode acqdisp trandate shares shares_adj sharesheld sharesheld_adj optionsell sectitle rolecode1 rolecode2 rolecode3 rolecode4
                 where=(trandate>='01jan1992'd and trandate<='31dec2009'd and trancode in ('P','S')));
  if whichc('CEO',rolecode1,rolecode2,rolecode3,rolecode4)=0 then delete;
  if (trancode='P' and acqdisp ne 'A') or (trancode='S' and acqdisp ne 'D') then delete;
  if optionsell='Y' then delete;
  if index(upcase(strip(sectitle)),'COM')=0 then delete;
  cusip8=upcase(cats(strip(cusip6),strip(cusip2)));
  owner_norm=compress(upcase(strip(owner)),,'ka');
  if not missing(shares_adj) then signed_adj=shares_adj*(1-2*(trancode='S'));
  if not missing(shares) then signed_raw=shares*(1-2*(trancode='S'));
  keep dcn seqnum formtype fdate maintdate amend cleanse ownership personid owner owner_norm cusip8 trancode acqdisp trandate shares shares_adj signed_adj signed_raw sectitle optionsell;
run;
proc sort data=work.tfn0;
  by dcn seqnum personid cusip8 trandate trancode descending maintdate descending fdate descending amend;
run;
data work.tfn_tx;
  set work.tfn0;
  by dcn seqnum personid cusip8 trandate trancode;
  if missing(dcn) or missing(seqnum) or first.trancode;
  txid=_n_;
run;
proc sql;
  create table work.txmap as
  select t.txid,count(distinct l.gvkey) as n_gvkey,count(distinct m.permno) as n_permno,
         max(l.gvkey) as gvkey,max(m.permno) as permno
  from work.tfn_tx as t left join crsp.msenames as m
   on t.cusip8=compress(upcase(m.ncusip),' -') and m.namedt<=t.trandate and (missing(m.nameendt) or m.nameendt>=t.trandate)
  left join work.ccm0 as l on m.permno=l.lpermno and l.linkdt<=t.trandate and l.linkenddt>=t.trandate
  group by t.txid;
  create table work.trade_link as
  select t.*,x.gvkey,x.permno
  from work.tfn_tx as t inner join work.txmap as x on t.txid=x.txid
  where x.n_gvkey=1 and x.n_permno=1;
  create table work.trade_ceo0 as
  select t.*,c.year as fyear,c.execid_c,c.ceo_lname,c.ceo_fname,c.becameceo,c.leftofc,
         f.lag_date,f.datadate
  from work.trade_link as t inner join work.ceo as c on t.gvkey=c.gvkey
  inner join work.funda_hist as f on f.gvkey=c.gvkey and f.fyear=c.year
  where not missing(f.lag_date) and t.trandate>f.lag_date and t.trandate<=f.datadate
    and (missing(c.becameceo) or c.becameceo<=t.trandate)
    and (missing(c.leftofc) or t.trandate<=c.leftofc);
quit;
data work.trade_hits;
  set work.trade_ceo0;
  owner_norm=compress(upcase(strip(owner)),,'ka');
  last_first=(index(owner_norm,cats(strip(ceo_lname),strip(ceo_fname)) )=1);
  first_last=(index(owner_norm,strip(ceo_fname))=1 and index(owner_norm,strip(ceo_lname))>lengthn(strip(ceo_fname)));
  surname_initial=(index(owner_norm,cats(strip(ceo_lname),substrn(strip(ceo_fname),1,1)))=1);
  full_name=max(last_first,first_last);
  if surname_initial and not missing(personid) and not missing(ceo_lname) and not missing(ceo_fname);
run;
proc sql;
  create table work.trade_person as
  select gvkey,fyear,execid_c,personid,count(*) as tx_n,count(signed_adj) as adj_n,count(signed_raw) as raw_n,
         sum(trancode='P') as buy_n,sum(trancode='S') as sell_n,max(full_name) as full_name_hit,
         case when count(signed_adj)=count(*) then sum(signed_adj) else . end as net_adj,
         case when count(signed_raw)=count(*) then sum(signed_raw) else . end as net_raw
  from work.trade_hits group by gvkey,fyear,execid_c,personid;
  create table work.trade_ids as
  select gvkey,fyear,execid_c,count(distinct personid) as n_person
  from work.trade_person group by gvkey,fyear,execid_c;
  create table work.trade_year0 as
  select a.* from work.trade_person as a inner join work.trade_ids as b
   on a.gvkey=b.gvkey and a.fyear=b.fyear and a.execid_c=b.execid_c
  where b.n_person=1;
quit;
proc sort data=work.trade_year0; by fyear; run;
proc rank data=work.trade_year0 out=work.trade_rank groups=5 ties=mean;
  by fyear; var net_adj net_raw; ranks purchase_q_adj purchase_q_raw;
run;
data work.trade_rank;
  set work.trade_rank;
  oc_purchase_rank=(purchase_q_adj=4);
  oc_purchase_raw_rank=(purchase_q_raw=4);
run;


/* CAPEX/AT compared with broad FF48-by-year median; CEO-universe median is separate. */
data work.capex_broad;
  set work.funda_hist;
  if lag_at>0 and not missing(capx) and not missing(ffgroup) then capex=capx/lag_at;
  else capex=.;
run;
proc sort data=work.capex_broad; by fyear ffgroup; run;
proc means data=work.capex_broad noprint;
  by fyear ffgroup; var capex; output out=work.capex_median(drop=_type_ _freq_) median=capex_med;
run;
proc sql;
  create table work.capex_ceo_med as
  select a.fyear,a.ffgroup,median(a.capex) as capex_ceo_med
  from work.capex_broad as a inner join work.ceo_options0 as c on a.gvkey=c.gvkey and a.fyear=c.fyear
  where a.fyear>=1993 and c.role_full_year=1 and not missing(c.opt_unex_exer_num) and not missing(a.sic) and (a.sic<6000 or a.sic>7000) and not missing(a.capex)
  group by a.fyear,a.ffgroup;
  create table work.capex_flags as
  select a.gvkey,a.fyear,a.capex,b.capex_med,c.capex_ceo_med,
    case when not missing(a.capex) and not missing(b.capex_med) then (a.capex>b.capex_med) else . end as oc_capex,
    case when not missing(a.capex) and not missing(c.capex_ceo_med) then (a.capex>c.capex_ceo_med) else . end as oc_capex_ceo
  from work.capex_broad as a left join work.capex_median as b on a.fyear=b.fyear and a.ffgroup=b.ffgroup
  left join work.capex_ceo_med as c on a.fyear=c.fyear and a.ffgroup=c.ffgroup;
quit;

/* Overinvestment residuals, broad annual population; two-digit SIC is primary, FF48 is sensitivity. */
proc sql;
  create table work.oi_sic as
  select * from work.funda_hist
  where not missing(sic2) and not missing(assetgrowth) and not missing(salesgrowth);
  create table work.oi_sic_n as
  select fyear,sic2,count(*) as n_group from work.oi_sic group by fyear,sic2 having count(*)>=3;
  create table work.oi_ff as
  select * from work.funda_hist
  where not missing(ffgroup) and not missing(assetgrowth) and not missing(salesgrowth);
  create table work.oi_ff_n as
  select fyear,ffgroup,count(*) as n_group from work.oi_ff group by fyear,ffgroup having count(*)>=3;
quit;
proc sql;
  create table work.oi_sic_fit as select a.* from work.oi_sic as a inner join work.oi_sic_n as b on a.fyear=b.fyear and a.sic2=b.sic2;
  create table work.oi_ff_fit as select a.* from work.oi_ff as a inner join work.oi_ff_n as b on a.fyear=b.fyear and a.ffgroup=b.ffgroup;
quit;
proc sort data=work.oi_sic_fit; by fyear sic2; run;
proc reg data=work.oi_sic_fit noprint;
  by fyear sic2; model assetgrowth=salesgrowth; output out=work.oi_sic_resid r=oi_sic_resid;
quit;
proc sort data=work.oi_ff_fit; by fyear ffgroup; run;
proc reg data=work.oi_ff_fit noprint;
  by fyear ffgroup; model assetgrowth=salesgrowth; output out=work.oi_ff_resid r=oi_ff_resid;
quit;
data work.overinvest;
  set work.oi_sic_resid;
  if not missing(oi_sic_resid) then oc_overinvest=(oi_sic_resid>0);
  keep gvkey fyear oi_sic_resid oc_overinvest;
run;
data work.overinvest_ff48;
  set work.oi_ff_resid;
  if not missing(oi_ff_resid) then oc_overinvest_ff48=(oi_ff_resid>0);
  keep gvkey fyear oi_ff_resid oc_overinvest_ff48;
run;


/* Annual Basu auxiliary model for C-Score, broad eligible Compustat/CRSP observations. */
proc sql;
  create table work.cs_in as
  select a.*,r.buyhold
  from work.funda_hist as a left join work.annret as r on a.gvkey=r.gvkey and a.fyear=r.fyear;
quit;
data work.cs_pop;
  set work.cs_in;
  if fyear<1987 or fyear>2009 then delete;
  if lag_me>0 and not missing(ib) and not missing(buyhold) and me>0 and at>0 and not missing(ceq) and ceq ne 0
     and (not missing(dlc) or not missing(dltt)) then do;
    ni_me=ib/lag_me; if not missing(buyhold) then down=(buyhold<0); else down=.; mv=log(me); cs_mtb=me/ceq; cs_lev=sum(dlc,dltt)/at;
    d_mv=down*mv; d_mtb=down*cs_mtb; d_lev=down*cs_lev;
    ret_mv=buyhold*mv; ret_mtb=buyhold*cs_mtb; ret_lev=buyhold*cs_lev;
    d_ret=down*buyhold; d_ret_mv=down*buyhold*mv; d_ret_mtb=down*buyhold*cs_mtb; d_ret_lev=down*buyhold*cs_lev;
  end; else delete;
run;
proc sort data=work.cs_pop; by fyear; run;
proc reg data=work.cs_pop outest=work.cs_beta noprint;
  by fyear;
  model ni_me=down buyhold mv cs_mtb cs_lev d_mv d_mtb d_lev ret_mv ret_mtb ret_lev d_ret d_ret_mv d_ret_mtb d_ret_lev;
quit;
data work.cs_beta2;
  set work.cs_beta;
  if _TYPE_='PARMS';
  keep fyear d_ret d_ret_mv d_ret_mtb d_ret_lev;
run;
proc sql;
  create table work.cscore as
  select a.gvkey,a.fyear,
    (b.d_ret+b.d_ret_mv*log(a.me)+b.d_ret_mtb*(a.me/a.ceq)+b.d_ret_lev*(sum(a.dlc,a.dltt)/a.at)) as cscore
  from work.cs_pop as a inner join work.cs_beta2 as b on a.fyear=b.fyear
  where a.me>0 and not missing(a.ceq) and a.ceq ne 0 and a.at>0 and not missing(a.ni_me) and not missing(a.buyhold);
quit;


/* Rolling variables built on complete adjacent histories before member-year filtering. */
proc sort data=work.funda_hist; by gvkey fyear; run;
data work.rolling;
  set work.funda_hist;
  by gvkey;
  retain pyear pdate a1 a2 a3 r1 r2 r3 r4 r5 c1 c2 c3 c4 c5 e1 e2 e3 e4 e5 ca1 ca2 ca3 ca4 ca5 ea1 ea2 ea3 ea4 ea5;
  if first.gvkey or fyear ne pyear+1 or intck('month',pdate,datadate) ne 12 then do;
    call missing(a1,a2,a3,r1,r2,r3,r4,r5,c1,c2,c3,c4,c5,e1,e2,e3,e4,e5,ca1,ca2,ca3,ca4,ca5,ea1,ea2,ea3,ea4,ea5);
  end;
  avg_at=(at+lag_at)/2;
  if not missing(at) and at>0 then do; cash_scaled=oancf/at; earn_scaled=ib/at; end;
  else call missing(cash_scaled,earn_scaled);
  if avg_at>0 then do; cash_avg=oancf/avg_at; earn_avg=ib/avg_at; end; else call missing(cash_avg,earn_avg);
  if avg_at>0 then conacc_part=(ib-oancf+dp)/avg_at; else conacc_part=.;
  if not missing(sale) and sale>0 then logrev=log(sale); else logrev=.;
  /* At t, previous-three-year Con-ACC and revenue dispersion use years through t-1. */
  if n(of a1-a3)=3 then conacc=-(a1+a2+a3)/3; else conacc=.;
  if n(of r1-r5)=5 then sd_logrev=std(of r1-r5); else sd_logrev=.;
  array rr[5] r1-r5; array cc[5] c1-c5; array ee[5] e1-e5; array ca[5] ca1-ca5; array ea[5] ea1-ea5;
  do j=1 to 4; rr[j]=rr[j+1]; cc[j]=cc[j+1]; ee[j]=ee[j+1]; ca[j]=ca[j+1]; ea[j]=ea[j+1]; end;
  rr[5]=logrev; cc[5]=cash_scaled; ee[5]=earn_scaled; ca[5]=cash_avg; ea[5]=earn_avg;
  /* Current standardized cube uses the current observation and four prior years. */
  if n(of c1-c5)=5 and n(of e1-e5)=5 then do;
    cmean=mean(of c1-c5); emean=mean(of e1-e5);
    csd=std(of c1-c5); esd=std(of e1-e5);
    if csd>0 and esd>0 then do;
      skewness=((c5-cmean)/csd)**3-((e5-emean)/esd)**3;
      c_m2=mean((c1-cmean)**2,(c2-cmean)**2,(c3-cmean)**2,(c4-cmean)**2,(c5-cmean)**2);
      e_m2=mean((e1-emean)**2,(e2-emean)**2,(e3-emean)**2,(e4-emean)**2,(e5-emean)**2);
      c_m3=mean((c1-cmean)**3,(c2-cmean)**3,(c3-cmean)**3,(c4-cmean)**3,(c5-cmean)**3);
      e_m3=mean((e1-emean)**3,(e2-emean)**3,(e3-emean)**3,(e4-emean)**3,(e5-emean)**3);
      if c_m2>0 and e_m2>0 then skewness_conventional=(c_m3/(c_m2**1.5)*sqrt(5*4)/3)-(e_m3/(e_m2**1.5)*sqrt(5*4)/3);
      ca_mean=mean(of ca1-ca5); ea_mean=mean(of ea1-ea5); ca_sd=std(of ca1-ca5); ea_sd=std(of ea1-ea5);
      if n(of ca1-ca5)=5 and n(of ea1-ea5)=5 and ca_sd>0 and ea_sd>0 then skewness_avgassets=((ca5-ca_mean)/ca_sd)**3-((ea5-ea_mean)/ea_sd)**3;
    end;
  end;
  /* Shift every year, including missing source values, so gaps cannot carry stale accruals. */
  a1=a2; a2=a3; a3=conacc_part;
  if n(of a1-a3)=3 then conacc_incl_t=-(a1+a2+a3)/3; else conacc_incl_t=.;
  pyear=fyear; pdate=datadate;
  keep gvkey fyear conacc conacc_incl_t skewness skewness_conventional skewness_avgassets sd_logrev;
run;


/* Daily CRSP moments on the dated member/unique-CEO population, for frequency sensitivity only. */
proc sql;
  create table work.daily_target as
  select f.gvkey,f.fyear,f.lag_date,f.datadate,l.permno,k.base_shares
  from work.funda_hist as f inner join work.membership0 as m on f.gvkey=m.gvkey and f.fyear=m.year
  inner join work.ceo as c on f.gvkey=c.gvkey and f.fyear=c.year
  inner join work.funda_links as l on f.gvkey=l.gvkey and f.fyear=l.fyear
  left join work.ksbase as k on f.gvkey=k.gvkey and f.fyear=k.fyear
  where f.fyear>=1995 and f.fyear<=2009 and not missing(f.lag_date);
  create table work.ksdaily0 as
  select t.gvkey,t.fyear,t.base_shares,d.date,d.ret,(d.vol*d.cfacshr) as adjvol
  from work.daily_target as t inner join crsp.dsf as d
   on t.permno=d.permno and d.date>t.lag_date and d.date<=t.datadate;
quit;
proc means data=work.ksdaily0 nway noprint;
  class gvkey fyear base_shares;
  var ret adjvol;
  output out=work.ksdaily(drop=_type_ _freq_)
    n(ret)=daily_nret n(adjvol)=daily_nvol std(ret)=ks_sd_daily skewness(ret)=ks_skew_daily sum(adjvol)=daily_volume;
run;
data work.ksdaily;
  set work.ksdaily;
  if daily_nret>=200 and daily_nvol=daily_nret and base_shares>0 then ks_turnover_daily=daily_volume/(1000*base_shares);
  else call missing(ks_turnover_daily,ks_sd_daily,ks_skew_daily);
run;

/* Broad annual controls/proxies and same-CEO t-1 flags; membership is joined only afterward. */
proc sql;
  create table work.broad0 as
  select f.*,c.execid_c,c.ceo_lname,c.ceo_fname,c.ceo_name,c.own_direct,c.own_shares,c.prior_hold,c.prior_own,c.becameceo,c.leftofc,
         c.opt_unex_exer_num,c.opt_unex_exer_est_val,c.role_full_year,
         h.holder_high,h.oc_holder,h.oc_holder_second,h.oc_holder_one,
         ti.own_increase,
         tr.net_adj,tr.net_raw,tr.tx_n,tr.buy_n,tr.sell_n,tr.full_name_hit,
         case when tr.purchase_q_adj=4 and ti.own_increase>=0.10 then 1
              when not missing(tr.purchase_q_adj) and not missing(ti.own_increase) then 0 else . end as oc_purchase,
         case when tr.purchase_q_raw=4 and ti.own_increase>=0.10 then 1
              when not missing(tr.purchase_q_raw) and not missing(ti.own_increase) then 0 else . end as oc_purchase_raw,
         cap.capex,cap.oc_capex,cap.oc_capex_ceo,ov.oi_sic_resid,ov.oc_overinvest,ovf.oi_ff_resid,ovf.oc_overinvest_ff48,
         cs.cscore,ar.buyhold,ar.buyhold_alt,ar.sd_ret,ar.momskew,ar.nr,ar.nr_alt,
         ks.ks_mktadjret,ks.ks_sd,ks.ks_skew,ks.ks_turnover,kd.ks_sd_daily,kd.ks_skew_daily,kd.ks_turnover_daily,kd.daily_nret,
         ro.conacc,ro.conacc_incl_t,ro.skewness,ro.skewness_conventional,ro.skewness_avgassets,ro.sd_logrev
  from work.funda_hist as f
  left join work.ceo_options0 as c on f.gvkey=c.gvkey and f.fyear=c.fyear
  left join work.holder_flags as h on f.gvkey=h.gvkey and f.fyear=h.fyear and c.execid_c=h.execid_c
  left join work.own_split as ti on f.gvkey=ti.gvkey and f.fyear=ti.fyear and c.execid_c=ti.execid_c
  left join work.trade_rank as tr on f.gvkey=tr.gvkey and f.fyear=tr.fyear and c.execid_c=tr.execid_c
  left join work.capex_flags as cap on f.gvkey=cap.gvkey and f.fyear=cap.fyear
  left join work.overinvest as ov on f.gvkey=ov.gvkey and f.fyear=ov.fyear
  left join work.overinvest_ff48 as ovf on f.gvkey=ovf.gvkey and f.fyear=ovf.fyear
  left join work.cscore as cs on f.gvkey=cs.gvkey and f.fyear=cs.fyear
  left join work.annret as ar on f.gvkey=ar.gvkey and f.fyear=ar.fyear
  left join work.ksyear as ks on f.gvkey=ks.gvkey and f.fyear=ks.fyear
  left join work.ksdaily as kd on f.gvkey=kd.gvkey and f.fyear=kd.fyear
  left join work.rolling as ro on f.gvkey=ro.gvkey and f.fyear=ro.fyear;
quit;

/* Kim-Skinner logit: original fiscal-year timing, appendix literal turnover coefficient plus printed sensitivity. */
data work.broad1;
  set work.broad0;
  if not missing(sic) then do;
    fps=0;
    if (sic>=2833 and sic<=2836) or (sic>=8731 and sic<=8734) or (sic>=3570 and sic<=3577) or
       (sic>=7370 and sic<=7374) or (sic>=3600 and sic<=3674) or (sic>=5200 and sic<=5961) then fps=1;
  end;
  if lag_at>0 and not missing(lag2_at) and lag2_at>0 and not missing(lag_sale) and not missing(lag2_sale) then
    ks_salesgrowth=(lag_sale-lag2_sale)/lag2_at;
  if lag_at>0 and not missing(ks_mktadjret) and not missing(ks_sd) and not missing(ks_skew) and not missing(ks_turnover) then do;
    ks_logit=-7.718+0.180*fps+0.463*log(lag_at)+0.553*ks_salesgrowth-0.498*ks_mktadjret
              -0.359*ks_skew+14.437*ks_sd+(0.0004/1000)*ks_turnover;
    litigation=1/(1+exp(-ks_logit));
    ks_logit_printed=-7.718+0.180*fps+0.463*log(lag_at)+0.553*ks_salesgrowth-0.498*ks_mktadjret
              -0.359*ks_skew+14.437*ks_sd+0.0004*ks_turnover;
    litigation_printed=1/(1+exp(-ks_logit_printed));
  end;
  if not missing(own_direct) then ownratio=own_direct;
  if at>0 and csho>0 and not missing(own_shares) and own_shares>=0 then own_implied=own_shares/(1000*csho);
  if not missing(own_direct) then ownratio_fallback=own_direct;
  else if not missing(own_implied) and 0<=own_implied and own_implied<=1 then ownratio_fallback=own_implied;
  if sale>0 then rd_ad_sales_zero=sum(0,xrd,xad)/sale;
  down=ifn(not missing(buyhold),(buyhold<0),.);
  if not missing(ks_salesgrowth) and not missing(ks_mktadjret) and not missing(ks_sd_daily) and not missing(ks_skew_daily) and not missing(ks_turnover_daily) and lag_at>0 then do;
    ks_logit_daily=-7.718+0.180*fps+0.463*log(lag_at)+0.553*ks_salesgrowth-0.498*ks_mktadjret
                   -0.359*ks_skew_daily+14.437*ks_sd_daily+(0.0004/1000)*ks_turnover_daily;
    litigation_daily=1/(1+exp(-ks_logit_daily));
  end;
run;

/* Year-specific control deciles use broad unique CEO/nonfinancial records before index and turnover screens. */
data work.rank_input;
  set work.broad1;
  if fyear>=1992 and fyear<=2009 and not missing(execid_c) and not missing(opt_unex_exer_num) and not missing(sic) and (sic<6000 or sic>7000);
run;
proc sort data=work.rank_input; by fyear; run;
proc rank data=work.rank_input out=work.broad_rank groups=10 ties=mean;
  by fyear; var ownratio ownratio_fallback mtb leverage_lt at; ranks ownrank ownrank_fallback mtbrank leveragerank sizerank;
run;

/* Add adjacent prior-year controls and proxy flags before selecting member-years. */
proc sql;
  create table work.analysis_full as
  select a.*,
    p.ownratio as own_l1,p.own_implied as own_implied_l1,p.mtb as mtb_l1,p.leverage_lt as leverage_lt_l1,p.size as size_l1,
    p.ownrank as ownrank_l1,p.ownrank_fallback as ownrank_fallback_l1,p.mtbrank as mtbrank_l1,p.leveragerank as leveragerank_l1,p.sizerank as sizerank_l1,
    p.litigation as litigation_l1,p.litigation_printed as litigation_printed_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_holder else . end as oc_holder_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_holder_second else . end as oc_holder_second_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_holder_one else . end as oc_holder_one_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_purchase else . end as oc_purchase_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_purchase_raw else . end as oc_purchase_raw_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_capex else . end as oc_capex_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_capex_ceo else . end as oc_capex_ceo_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_overinvest else . end as oc_overinvest_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.oc_overinvest_ff48 else . end as oc_overinvest_ff48_l1,
    case when a.role_full_year=1 and a.execid_c=p.execid_c then p.litigation_daily else . end as litigation_daily_l1,
    p.buyhold_alt as buyhold_alt_l1
  from work.broad_rank as a left join work.broad_rank as p
    on a.gvkey=p.gvkey and p.fyear=a.fyear-1;
quit;

/* Final analytical handoff contains the early 500-only sensitivity and 1996-2009 main population. */
proc sql;
  create table work.final0 as
  select a.*,m.idx as membership_index,m.n_idx,
         (a.sic<6000 or a.sic>7000) as nonfinancial
  from work.analysis_full as a inner join work.membership0 as m
   on a.gvkey=m.gvkey and a.fyear=m.year
  where a.fyear>=1993 and a.fyear<=2009 and not missing(a.sic) and (a.sic<6000 or a.sic>7000)
    and not missing(a.execid_c) and a.role_full_year=1 and not missing(a.opt_unex_exer_num);
quit;
proc sort data=work.final0; by gvkey fyear; run;
data work.final;
  set work.final0;
  if fyear>=1996 and membership_index in (400,500,600) then main1500=1; else main1500=0;
  if fyear>=1993 and fyear<=1995 and membership_index=500 then early500=1; else early500=0;
  label
   ni_me='Income / beginning market equity'
   buyhold='Twelve-month buy-and-hold return'
   down='Negative return indicator'
   ownratio='CEO ownership reported percentage basis'
   own_implied='CEO ownership implied count basis'
   ownratio_fallback='CEO ownership with valid implied fallback'
   leverage_lt='Total liabilities / assets (Compustat LT)'
   leverage_total='Total debt / assets'
   cscore='C-Score'
   conacc='Con-ACC negative prior-three-year mean'
   skewness='Current CFO minus earnings standardized cube divided by total assets'
   sd_logrev='SD of log sales from t-5 through t-1'
   ks_turnover='Fiscal-year adjusted volume / beginning shares'
   litigation='Kim-Skinner litigation probability appendix coefficient'
   litigation_daily='Kim-Skinner probability with daily moments'
   litigation_printed='Kim-Skinner probability with displayed turnover coefficient'
   rd_ad_sales='Research and advertising over sales using observed components'
   rd_ad_sales_zero='Research and advertising over sales with missing components set to zero';
run;

/* Aggregate diagnostics only; no source records or local filenames are printed. */
proc sql;
  title 'W2623598673 aggregate coverage by fiscal year';
  select fyear,count(*) as member_ceo_nonfinancial,
    sum(main1500=1) as main_member_years,sum(early500=1) as early500_years,
    sum(not missing(nr) and nr=12) as complete_basu_return,
    sum(not missing(own_direct)) as direct_own,sum(not missing(own_implied)) as implied_own,
    sum(not missing(opt_unex_exer_num)) as option_count,
    sum(not missing(oc_holder)) as holder_eligible,sum(not missing(oc_purchase)) as purchase_eligible,
    sum(not missing(oc_capex)) as capex_eligible,sum(not missing(oc_overinvest)) as overinvest_eligible,
    sum(not missing(cscore)) as cscore_eligible,sum(not missing(conacc)) as conacc_eligible,
    sum(not missing(skewness)) as skewness_eligible,sum(not missing(litigation)) as litigation_eligible
  from work.final group by fyear order by fyear;
  select count(*) as dated_member_records,sum(n_idx>1) as ambiguous_members
  from work.membership0;
  select count(*) as main_member_years,
    sum(not missing(own_direct)) as direct_ownership,
    sum(not missing(own_implied)) as implied_ownership,
    sum(not missing(ownratio_fallback)) as ownership_with_fallback,
    sum(not missing(own_direct) and not missing(own_implied)) as both_ownership,
    sum(own_implied>1) as implied_above_one,
    sum(not missing(xrd)) as xrd_observed,sum(not missing(xad)) as xad_observed,
    sum(not missing(xrd) and not missing(xad)) as both_expenses_observed,
    sum(missing(xrd) and missing(xad)) as neither_expense_observed,
    sum(not missing(rd_ad_sales_zero)) as zero_fill_expense_eligible
  from work.final where main1500=1;
quit;
proc sql;
  select count(*) as retained_tfn_trades,
    sum(trancode='P') as purchases,sum(trancode='S') as sales,
    sum(optionsell='Y') as option_sale_exclusions
  from work.tfn_tx;
  select fyear,count(*) as member_nonfinancial_funda,
    sum(not missing(execid_c)) as one_ceo_record,
    sum(role_full_year=1) as full_year_ceo,
    sum(not missing(opt_unex_exer_num)) as option_count_reported,
    sum(role_full_year=1 and not missing(opt_unex_exer_num)) as common_ceo_option_eligible
  from work.broad1 as a inner join work.membership0 as m
    on a.gvkey=m.gvkey and a.fyear=m.year
  where a.fyear>=1993 and a.fyear<=2009 and not missing(a.sic) and (a.sic<6000 or a.sic>7000)
  group by fyear order by fyear;
quit;
proc means data=work.final n nmiss mean p25 p50 p75;
  where main1500=1;
  var ni_me buyhold ownratio own_implied ownratio_fallback mtb leverage_lt leverage_total litigation litigation_printed cscore conacc skewness skewness_conventional rd_ad_sales rd_ad_sales_zero cfassets sd_logrev ks_sd ks_skew ks_turnover;
run;

libname out 'data';
data out.main; set work.final; run;
