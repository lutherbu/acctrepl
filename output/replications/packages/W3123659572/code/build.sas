options nocenter nodate nonumber linesize=180 pagesize=55;

%macro bindlib(libref, envname, fileref);
  filename &fileref "%sysget(&envname)";
  data _null_;
    length fullpath $2048;
    fullpath=pathname("&fileref");
    cut=findc(fullpath,'/','b');
    if cut>1 then call symputx("dir_&libref",substr(fullpath,1,cut-1),'g');
  run;
  %let dirvar=dir_&libref;
  libname &libref "&&&dirvar" access=readonly;
%mend;

%bindlib(gfund,ACCTREPL_INPUT_1,src1)
%bindlib(gsecd,ACCTREPL_INPUT_2,src2)
%bindlib(nafunda,ACCTREPL_INPUT_3,src3)
%bindlib(epsint,ACCTREPL_INPUT_4,src4)
%bindlib(epsus,ACCTREPL_INPUT_5,src5)
%bindlib(fxsrc,ACCTREPL_INPUT_6,src6)
filename tab2 "%sysget(ACCTREPL_INPUT_7)";

libname out "data";

data work.country;
  length iso3 $3 country $40;
  infile tab2 dsd firstobs=2 lrecl=32767 truncover;
  input iso3 :$3. country :$40. ifrs strong law_score pdf_page;
  iso3=upcase(strip(iso3));
run;

proc sql;
  title "Printed Table 2 partition integrity";
  select count(*) as country_rows,
         count(distinct iso3) as distinct_iso3,
         sum(ifrs=1) as adopter_countries,
         sum(ifrs=1 and strong=1) as strong_adopter_countries,
         sum(ifrs=1 and strong=0) as weak_adopter_countries,
         sum(ifrs=0 and strong=1) as strong_benchmark_countries,
         sum(ifrs=0 and strong=0) as weak_benchmark_countries
  from work.country;
quit;

data work.annual0;
  length src $1 curcd curcdi fic loc iid $4 cusip $21 sedol $21;
  set gfund.g_funda
      (in=gg keep=gvkey datadate fyear indfmt datafmt consol acctstd curcd curcdi
                at act che lct dlc txp dp ib sale revt ceq lt dltt cshoi fic loc
                sich rect ppegt iid sedol popsrc
       where=(fyear between 2000 and 2013 and indfmt='INDL' and
              datafmt='HIST_STD' and consol='C'))
      nafunda.funda
      (in=nn keep=gvkey datadate fyear indfmt datafmt consol popsrc acctstd curcd
                at act che lct dlc txp dp ib sale revt ceq lt dltt csho fic
                sich rect ppegt iid cusip prcc_f
       where=(fyear between 2000 and 2013 and indfmt='INDL' and
              datafmt='STD' and consol='C' and popsrc='D'));
  if gg then do;
    src='G';
    if fic in ('USA','CAN') then delete;
    cusip='';
  end;
  else if nn then do;
    src='N';
    if fic not in ('USA','CAN') then delete;
    loc=fic;
    curcdi=curcd;
    sedol='';
  end;
  if missing(gvkey) or missing(datadate) or missing(fyear) then delete;
  fic=upcase(strip(fic));
  loc=upcase(strip(loc));
  iid=strip(iid);
  curcd=upcase(strip(curcd));
  curcdi=upcase(strip(curcdi));
  if src='N' then curcdi=curcd;
run;

proc sql;
  create table work.annual_country as
  select a.*, c.ifrs as ifrs_country, c.strong as enforcement
  from work.annual0 as a
  inner join work.country as c
    on a.fic=c.iso3
  ;

  create table work.annual_counts as
  select src, gvkey, fyear, count(*) as nrec,
         sum(case when upcase(strip(acctstd))='DI' then 1 else 0 end) as n_di,
         sum(case when missing(acctstd) then 1 else 0 end) as n_std_missing,
         count(distinct upcase(strip(acctstd))) as n_std_values
  from work.annual_country
  group by src, gvkey, fyear;

  create table work.status_2013 as
  select src, gvkey,
         max(case when fyear=2013 and nrec=1 then 1 else 0 end) as has_unique_13,
         max(case when fyear=2013 and nrec=1 and n_std_missing>0 then 1 else 0 end)
           as std_missing_13,
         max(case when fyear=2013 and nrec>1 and n_di>0 then 1 else 0 end)
           as ambig_di_13,
         max(case when fyear=2013 and nrec>1 and n_di>0 and
                       (n_std_values>1 or n_std_missing>0) then 1 else 0 end)
           as conflict_di_13
  from work.annual_counts
  group by src, gvkey;

  create table work.annual_unique as
  select a.*
  from work.annual_country as a
  inner join work.annual_counts as k
    on a.src=k.src and a.gvkey=k.gvkey and a.fyear=k.fyear
  where k.nrec=1
  ;

  title "Annual key integrity and country support";
  select src, count(*) as retained_annual_rows,
         count(distinct gvkey) as firms,
         sum(fyear between 2002 and 2004) as pre_rows,
         sum(fyear in (2006,2007,2008,2009,2010,2011,2012)) as post_rows
  from work.annual_unique
  group by src;
  select src, sum(nrec>1) as ambiguous_gvkey_fyear_keys,
         sum(nrec-1) as excess_duplicate_rows
  from work.annual_counts
  group by src;
quit;

proc sql;
  create table work.firm_status as
  select a.src, a.gvkey,
         max(a.ifrs_country) as ifrs_country,
         max(a.enforcement) as enforcement,
         min(case when upcase(strip(a.acctstd))='DI' then a.fyear else . end)
           as first_di,
         sum(case when upcase(strip(a.acctstd))='DI' then 1 else 0 end)
           as di_years,
         max(s.has_unique_13) as has_unique_13,
         max(s.std_missing_13) as std_missing_13,
         case when max(s.has_unique_13)=1 and max(s.std_missing_13)=0 then 0
              else 1 end as status_gap_13,
         max(s.ambig_di_13) as ambig_di_13,
         max(s.conflict_di_13) as conflict_di_13
  from work.annual_unique as a
  left join work.status_2013 as s on a.src=s.src and a.gvkey=s.gvkey
  group by a.src, a.gvkey;

  create table work.eligible_annual as
  select a.*, f.first_di, f.di_years, f.has_unique_13,
         f.std_missing_13, f.status_gap_13, f.ambig_di_13, f.conflict_di_13,
         case when f.ifrs_country=1 then 1 else 0 end as ifrs
  from work.annual_unique as a
  inner join work.firm_status as f
    on a.src=f.src and a.gvkey=f.gvkey
  where (f.ifrs_country=1 and f.first_di=2005) or
        (f.ifrs_country=0 and f.di_years=0);
quit;

data work.fx_raw;
  set fxsrc.g_exrt_dly
      (keep=fromcurd tocurd datadate exratd
       where=(fromcurd='GBP' and datadate between '01jan1999'd and '31dec2013'd));
  fromcurd=upcase(strip(fromcurd));
  tocurd=upcase(strip(tocurd));
run;

proc sql;
  create table work.fx_count as
  select datadate, tocurd, count(*) as n_pair,
         min(exratd) as rate_min, max(exratd) as rate_max
  from work.fx_raw
  group by datadate, tocurd;
quit;

data work.fx_rate;
  set work.fx_count;
  length ccy $4;
  ccy=tocurd;
  if n_pair=1 and rate_min>0 and rate_min=rate_max then rate=rate_min;
  else rate=.;
  keep datadate ccy rate n_pair rate_min rate_max;
run;

proc sql;
  title "GBP quote uniqueness and identity checks";
  select sum(tocurd='GBP' and n_pair>1) as duplicate_gbp_keys,
         sum(tocurd='GBP' and n_pair=1 and rate_min ne 1) as nonunit_gbp_identity_keys,
         sum(tocurd='USD' and n_pair>1) as duplicate_gbp_usd_keys
  from work.fx_count;

  create table work.annual_fx as
  select a.*,
         c.rate as r_curcd, c.n_pair as n_curcd,
         i.rate as r_curcdi, i.n_pair as n_curcdi,
         u.rate as r_usd, u.n_pair as n_usd
  from work.eligible_annual as a
  left join work.fx_rate as c
    on a.datadate=c.datadate and a.curcd=c.ccy
  left join work.fx_rate as i
    on a.datadate=i.datadate and a.curcdi=i.ccy
  left join work.fx_rate as u
    on a.datadate=u.datadate and u.ccy='USD'
  ;

  title "Exact-date annual currency support";
  select src, fyear, curcd, curcdi, count(*) as annual_rows,
         sum(curcd='USD') as usd_balance_rows,
         sum(curcdi='USD') as usd_income_rows,
         sum(curcd ne 'USD' and (missing(r_curcd) or missing(r_usd)))
           as unsup_bal_ccy_rows,
         sum(curcdi ne 'USD' and (missing(r_curcdi) or missing(r_usd)))
           as unsup_inc_ccy_rows
  from work.annual_fx
  where fyear between 2002 and 2012
  group by src, fyear, curcd, curcdi;
quit;

data work.annual_fx;
  set work.annual_fx;
  if curcd='USD' then usd_per_curcd=1;
  else if r_curcd>0 and r_usd>0 then usd_per_curcd=r_usd/r_curcd;
  else usd_per_curcd=.;
  if not missing(curcd) and curcd=curcdi then income_to_balance=1;
  else if r_curcd>0 and r_curcdi>0 then income_to_balance=r_curcd/r_curcdi;
  else income_to_balance=.;
  if not missing(prcc_f) and not missing(csho) and csho>0 and
     not missing(usd_per_curcd) then na_mve_usd=abs(prcc_f)*csho*usd_per_curcd;
  else na_mve_usd=.;
run;

data work.issue_need;
  set work.eligible_annual
      (keep=gvkey fyear datadate iid src
       where=(src='G' and fyear between 2000 and 2012 and not missing(iid)));
  length primary_iid $4;
  primary_iid=strip(iid);
  fiscal_date=datadate;
  do gap=0 to 10;
    quote_date=fiscal_date-gap;
    output;
  end;
  keep gvkey fyear fiscal_date primary_iid gap quote_date;
run;

data work.issue_days;
  if 0 then set work.issue_need;
  call missing(fyear,fiscal_date,primary_iid,gap);
  length issue_iid $4;
  if _n_=1 then do;
    declare hash need(dataset:'work.issue_need', multidata:'y');
    need.defineKey('gvkey','quote_date');
    need.defineData('fyear','fiscal_date','primary_iid','gap');
    need.defineDone();
  end;
  set gsecd.g_secd
      (keep=gvkey iid datadate cshoc prccd curcdd qunit ajexdi exchg prcstd sedol
       where=(datadate between '01dec1999'd and '31dec2013'd));
  quote_date=datadate;
  issue_iid=strip(iid);
  rc=need.find();
  do while(rc=0);
    output;
    rc=need.find_next();
  end;
  keep gvkey fyear fiscal_date primary_iid issue_iid quote_date gap
       cshoc prccd curcdd qunit ajexdi exchg prcstd sedol;
run;

data work.issue_usable;
  set work.issue_days;
  curcdd=upcase(strip(curcdd));
  sedol=upcase(strip(sedol));
  if missing(issue_iid) or missing(quote_date) or missing(curcdd) then delete;
  if missing(prccd) or missing(cshoc) then delete;
  if not (prccd>0 and cshoc>0) then delete;
  if missing(qunit) or missing(exchg) then delete;
  if not (qunit>0) then delete;
run;

proc sql;
  create table work.issue_counts as
  select gvkey, fyear, issue_iid, quote_date, count(*) as nrows
  from work.issue_usable
  group by gvkey, fyear, issue_iid, quote_date;

  create table work.issue_unique as
  select s.*
  from work.issue_usable as s
  inner join work.issue_counts as k
    on s.gvkey=k.gvkey and s.fyear=k.fyear and
       s.issue_iid=k.issue_iid and s.quote_date=k.quote_date
  where k.nrows=1
  ;

  create table work.issue_fx as
  select s.*,
         c.rate as r_issue, c.n_pair as n_issue_rate,
         u.rate as r_usd_issue, u.n_pair as n_usd_rate
  from work.issue_unique as s
  left join work.fx_rate as c
    on s.quote_date=c.datadate and s.curcdd=c.ccy
  left join work.fx_rate as u
    on s.quote_date=u.datadate and u.ccy='USD'
  ;
quit;

data work.issue_fx;
  set work.issue_fx;
  if curcdd='USD' then usd_per_issue=1;
  else if r_issue>0 and r_usd_issue>0 then usd_per_issue=r_usd_issue/r_issue;
  else usd_per_issue=.;
  if not missing(usd_per_issue) and qunit>0 then
    issue_mve_usd=(prccd/qunit)*cshoc*usd_per_issue/1000000;
  else issue_mve_usd=.;
  if qunit=1 then q1_mve_usd=issue_mve_usd;
  else q1_mve_usd=.;
run;

proc sort data=work.issue_fx(where=(issue_iid=primary_iid and not missing(issue_mve_usd)))
          out=work.primary_sort;
  by gvkey fyear descending quote_date;
run;

data work.primary_issue;
  set work.primary_sort;
  by gvkey fyear descending quote_date;
  if first.fyear;
  keep gvkey fyear primary_iid issue_iid quote_date fiscal_date gap
       issue_mve_usd q1_mve_usd qunit curcdd sedol ajexdi exchg prcstd;
run;

proc sort data=work.issue_fx(where=(issue_iid=primary_iid and qunit=1 and
                                     not missing(issue_mve_usd)))
          out=work.q1_sort;
  by gvkey fyear descending quote_date;
run;

data work.primary_q1;
  set work.q1_sort;
  by gvkey fyear descending quote_date;
  if first.fyear;
  rename issue_mve_usd=mve_q1_usd quote_date=q1_quote_date gap=q1_gap;
  keep gvkey fyear quote_date gap issue_mve_usd;
run;

proc sql;
  create table work.issue_multiclass as
  select p.gvkey, p.fyear, p.quote_date,
         count(distinct x.issue_iid) as valid_issue_classes
  from work.primary_issue as p
  left join work.issue_fx as x
    on p.gvkey=x.gvkey and p.fyear=x.fyear and p.quote_date=x.quote_date
       and not missing(x.issue_mve_usd)
  group by p.gvkey, p.fyear, p.quote_date;

  create table work.global_mve as
  select p.gvkey, p.fyear, p.issue_mve_usd as mve_usd,
         q.mve_q1_usd, q.q1_quote_date, q.q1_gap,
         p.qunit, p.curcdd as issue_currency,
         p.quote_date, p.fiscal_date, p.gap as market_gap,
         p.sedol as dated_sedol, p.issue_iid as selected_iid,
         m.valid_issue_classes
  from work.primary_issue as p
  left join work.primary_q1 as q
    on p.gvkey=q.gvkey and p.fyear=q.fyear
  left join work.issue_multiclass as m
    on p.gvkey=m.gvkey and p.fyear=m.fyear
  ;
quit;

proc sql;
  create table work.annual_prev as
  select a.*,
         b.datadate as prev_date, b.curcd as prev_curcd,
         b.curcdi as prev_curcdi, b.act as prev_act, b.at as prev_at,
         b.che as prev_che, b.lct as prev_lct, b.dlc as prev_dlc,
         b.txp as prev_txp, b.dp as prev_dp, b.ib as prev_ib,
         b.sale as prev_sale, b.revt as prev_revt, b.rect as prev_rect,
         b.ceq as prev_ceq,
         b.lt as prev_lt, b.cshoi as prev_cshoi, b.csho as prev_csho,
         b.r_curcd as prev_r_curcd, b.r_curcdi as prev_r_curcdi,
         nc.rate as curr_curcd_at_prev, ni.rate as curr_curcdi_at_prev
  from work.annual_fx as a
  left join work.annual_fx as b
    on a.src=b.src and a.gvkey=b.gvkey and a.fyear=b.fyear+1
  left join work.fx_rate as nc
    on b.datadate=nc.datadate and a.curcd=nc.ccy
  left join work.fx_rate as ni
    on b.datadate=ni.datadate and a.curcdi=ni.ccy
  ;
quit;

proc sql;
  create table work.annual_joined as
  select a.*, g.mve_usd as global_mve_usd,
         g.mve_q1_usd as global_q1_mve_usd,
         g.qunit, g.issue_currency, g.quote_date, g.fiscal_date,
         g.market_gap, g.q1_quote_date, g.q1_gap,
         g.dated_sedol, g.selected_iid, g.valid_issue_classes,
         case when a.src='N' then a.na_mve_usd else g.mve_usd end as mve_usd,
         case when a.src='N' then a.na_mve_usd else g.mve_q1_usd end as mve_q1_usd
  from work.annual_prev as a
  left join work.global_mve as g
    on a.src='G' and a.gvkey=g.gvkey and a.fyear=g.fyear
  ;
quit;

data work.annual_metrics;
  set work.annual_joined;
  length sic2 8;
  if not missing(sich) then sic2=floor(sich/100);
  else sic2=.;

  if missing(curcd) or missing(prev_curcd) then bs_factor=.;
  else if curcd=prev_curcd then bs_factor=1;
  else if prev_r_curcd>0 and curr_curcd_at_prev>0 then
    bs_factor=curr_curcd_at_prev/prev_r_curcd;
  else bs_factor=.;

  if missing(curcdi) or missing(prev_curcdi) then is_factor=.;
  else if curcdi=prev_curcdi then is_factor=1;
  else if prev_r_curcdi>0 and curr_curcdi_at_prev>0 then
    is_factor=curr_curcdi_at_prev/prev_r_curcdi;
  else is_factor=.;

  if not missing(income_to_balance) then ib_balance=ib*income_to_balance;
  else ib_balance=.;
  if not missing(income_to_balance) then dp_balance=dp*income_to_balance;
  else dp_balance=.;
  if not missing(income_to_balance) then sale_balance=sale*income_to_balance;
  else sale_balance=.;
  if not missing(income_to_balance) then revt_balance=revt*income_to_balance;
  else revt_balance=.;

  if not missing(at) and not missing(prev_at) and not missing(bs_factor) then
    at_avg=(at+prev_at*bs_factor)/2;
  else at_avg=.;
  if at_avg>0 and not missing(ib_balance) then ni=ib_balance/at_avg;
  else ni=.;

  if nmiss(act,prev_act,che,prev_che,lct,prev_lct,dp_balance,at_avg)=0
     and not missing(bs_factor) and at_avg>0 then do;
    dact=act-prev_act*bs_factor;
    dche=che-prev_che*bs_factor;
    dlct=lct-prev_lct*bs_factor;
    if nmiss(dlc,prev_dlc,txp,prev_txp)>0 then do;
      ddlc=0;
      dtxp=0;
    end;
    else do;
      ddlc=dlc-prev_dlc*bs_factor;
      dtxp=txp-prev_txp*bs_factor;
    end;
    acc=(dact-dche-dlct+ddlc+dtxp-dp_balance)/at_avg;
  end;
  else acc=.;
  if not missing(ni) and not missing(acc) then cf=ni-acc;
  else cf=.;

  if not missing(prev_sale) and not missing(is_factor) and prev_sale ne 0
     and not missing(sale_balance) then
    growth=(sale_balance-prev_sale*is_factor*income_to_balance)/
           (prev_sale*is_factor*income_to_balance);
  else growth=.;

  if src='G' then current_shares=cshoi;
  else current_shares=csho;
  if src='G' then lag_shares=prev_cshoi;
  else lag_shares=prev_csho;
  if not missing(current_shares) and not missing(lag_shares) and lag_shares>0
     then eissue=(current_shares-lag_shares)/lag_shares;
  else eissue=.;

  if not missing(lt) and not missing(prev_lt) and not missing(bs_factor)
     and prev_lt ne 0 then dissue=(lt-prev_lt*bs_factor)/(prev_lt*bs_factor);
  else dissue=.;
  if not missing(lt) and not missing(ceq) and ceq ne 0 then lev=lt/ceq;
  else lev=.;
  if not missing(sale_balance) and at>0 then turn=sale_balance/at;
  else turn=.;
  if not missing(mve_usd) and mve_usd>0 then size=log(mve_usd);
  else size=.;
  if not missing(mve_q1_usd) and mve_q1_usd>0 then size_q1=log(mve_q1_usd);
  else size_q1=.;
  if not missing(ceq) and not missing(usd_per_curcd) and not missing(mve_usd)
     and mve_usd>0 then btm=(ceq*usd_per_curcd)/mve_usd;
  else btm=.;
  if not missing(ceq) and not missing(usd_per_curcd) and
     not missing(mve_q1_usd) and mve_q1_usd>0 then
       btm_q1=(ceq*usd_per_curcd)/mve_q1_usd;
  else btm_q1=.;
  if not missing(at) and at>0 and not missing(usd_per_curcd) then
    invassets=1/(at*usd_per_curcd);
  else invassets=.;
  if not missing(ppegt) and not missing(at_avg) and at_avg>0 then
    ppe=ppegt/at_avg;
  else ppe=.;

  if not missing(revt_balance) and not missing(prev_revt) and
     not missing(is_factor) and not missing(income_to_balance) and
      not missing(rect) and not missing(prev_rect) and at_avg>0 then do;
    drev=(revt_balance-prev_revt*is_factor*income_to_balance)/at_avg;
    drec=(rect-prev_rect*bs_factor)/at_avg;
    drev_drec=drev-drec;
  end;
  else drev_drec=.;

  if not missing(ni) then spos=(ni>=0 and ni<=0.01);
  else spos=.;
  post=(fyear in (2006,2007,2008,2009,2010,2011,2012));

  if not missing(ni) and not missing(growth) and not missing(eissue) and
     not missing(lev) and not missing(dissue) and not missing(turn) and
     not missing(size) and not missing(cf) and not missing(sic2) and
     not missing(spos) then core_ok=1;
  else core_ok=0;
  if core_ok=1 and not missing(mve_q1_usd) and not missing(size_q1) and
     not missing(btm_q1) then q1_core_ok=1;
  else q1_core_ok=0;
  if core_ok=1 and nmiss(acc,drev_drec,ppe,invassets,btm)=0 then acc_ok=1;
  else acc_ok=0;
  if q1_core_ok=1 and nmiss(acc,drev_drec,ppe,invassets,btm_q1)=0 then
    q1_acc_ok=1;
  else q1_acc_ok=0;
run;

data work.epsint;
  length epssrc $1 ibcusip $8;
  set epsint.statsum_epsint
      (keep=cusip statpers measure fiscalp fpi numest medest fpedats actual
            actdats_act anndats_act curr_act curcode
       where=(fpedats between '01jan2002'd and '31dec2013'd and
              upcase(strip(measure))='EPS' and upcase(strip(fiscalp))='ANN' and
              strip(fpi)='1' and numest>0 and not missing(medest) and
              not missing(actual) and not missing(anndats_act) and
              statpers<anndats_act and upcase(strip(curcode))=upcase(strip(curr_act))));
  epssrc='G';
  ibcusip=upcase(strip(cusip));
run;

data work.epsus;
  length epssrc $1 ibcusip $8;
  set epsus.statsum_epsus
      (keep=cusip statpers measure fiscalp fpi numest medest fpedats actual
            actdats_act anndats_act curr_act curcode
       where=(fpedats between '01jan2002'd and '31dec2013'd and
              upcase(strip(measure))='EPS' and upcase(strip(fiscalp))='ANN' and
              strip(fpi)='1' and numest>0 and not missing(medest) and
              not missing(actual) and not missing(anndats_act) and
              statpers<anndats_act and upcase(strip(curcode))=upcase(strip(curr_act))));
  epssrc='N';
  ibcusip=upcase(strip(cusip));
run;

data work.eps_all;
  set work.epsint work.epsus;
run;

data work.idmap_g;
  set work.primary_issue;
  length idstem $8 epssrc src $1;
  epssrc='G';
  src='G';
  if lengthn(strip(sedol))<6 then delete;
  idstem=substrn(upcase(strip(sedol)),1,6);
  if missing(idstem) then delete;
  fpedats=fiscal_date;
  keep gvkey fyear epssrc src idstem fpedats;
run;

data work.idmap_n;
  set work.annual_fx(where=(src='N'));
  length idstem $8 epssrc src $1;
  epssrc='N';
  src='N';
  if lengthn(strip(cusip))<8 then delete;
  idstem=substrn(upcase(strip(cusip)),1,8);
  fpedats=datadate;
  if missing(idstem) then delete;
  keep gvkey fyear epssrc src idstem fpedats;
run;

data work.idmap;
  length idstem $8 epssrc src $1;
  set work.idmap_g work.idmap_n;
run;

proc sql;
  create table work.idmap_key_count as
  select epssrc, fpedats, idstem, count(distinct cats(src,gvkey)) as n_issuers
  from work.idmap
  group by epssrc, fpedats, idstem;

  create table work.idmap_unique as
  select m.*
  from work.idmap as m
  inner join work.idmap_key_count as k
    on m.epssrc=k.epssrc and m.fpedats=k.fpedats and m.idstem=k.idstem
  where k.n_issuers=1;

  create table work.ibes_candidate as
  select m.src, m.gvkey, m.fyear, m.epssrc, m.idstem,
         e.statpers, e.fpedats, e.actual, e.medest, e.anndats_act,
         e.actdats_act, e.numest, e.curcode, e.curr_act
  from work.idmap_unique as m
  inner join work.eps_all as e
    on m.epssrc=e.epssrc and m.fpedats=e.fpedats and
       ((m.epssrc='G' and m.idstem=substr(e.ibcusip,3,6)) or
        (m.epssrc='N' and m.idstem=e.ibcusip))
  ;

  create table work.ibes_latest as
  select gvkey, fyear, epssrc, max(statpers) as latest_statpers
  from work.ibes_candidate
  group by gvkey, fyear, epssrc;

  create table work.ibes_at_latest as
  select a.*
  from work.ibes_candidate as a
  inner join work.ibes_latest as m
    on a.gvkey=m.gvkey and a.fyear=m.fyear and a.epssrc=m.epssrc
       and a.statpers=m.latest_statpers
  ;

  create table work.ibes_counts as
  select gvkey, fyear, epssrc, count(*) as n_latest
  from work.ibes_at_latest
  group by gvkey, fyear, epssrc;

  create table work.ibes_unique as
  select a.gvkey, a.fyear, a.epssrc,
         (a.actual>=a.medest) as mbe,
         a.actual, a.medest, a.statpers, a.anndats_act, a.actdats_act,
         a.curcode, a.numest
  from work.ibes_at_latest as a
  inner join work.ibes_counts as c
    on a.gvkey=c.gvkey and a.fyear=c.fyear and a.epssrc=c.epssrc
  where c.n_latest=1;

  title "Unique same-currency dated I/B/E/S links";
  select epssrc, fyear, count(*) as unique_firm_year_links,
         count(distinct gvkey) as linked_firms
  from work.ibes_unique
  group by epssrc, fyear;
  select epssrc, count(*) as identifier_period_keys,
         sum(n_issuers>1) as cross_issuer_ambiguous_keys
  from work.idmap_key_count
  group by epssrc;

  create table work.annual_ibes as
  select a.*, e.mbe, e.actual as eps_actual, e.medest as eps_median,
         e.statpers as eps_statpers, e.anndats_act as eps_announcement,
         e.actdats_act as eps_activation, e.curcode as eps_currency,
         e.numest as eps_numest
  from work.annual_metrics as a
  left join work.ibes_unique as e
    on a.src=e.epssrc and a.gvkey=e.gvkey and a.fyear=e.fyear and
       ((a.src='G' and e.epssrc='G') or (a.src='N' and e.epssrc='N'))
  ;
quit;

data work.annual_ibes;
  set work.annual_ibes;
  mbe_ok=(core_ok=1 and not missing(mbe));
  q1_mbe_ok=(q1_core_ok=1 and not missing(mbe));
run;

proc sql;
  create table work.firm_stats0 as
  select src, gvkey,
         max(ifrs) as ifrs,
         max(enforcement) as enforcement,
         max(case when fyear=2004 then sic2 else . end) as sic2_pre,
         sum(fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) as n_test_years,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and core_ok=1) as n_core,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and mbe_ok=1) as n_mbe,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and acc_ok=1) as n_acc,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and q1_core_ok=1) as n_q1,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and q1_mbe_ok=1) as n_q1_mbe,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and q1_acc_ok=1) as n_q1_acc,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and not missing(mve_usd))
           as n_mve,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and not missing(mve_q1_usd))
           as n_mve_q1,
         sum((fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)) and
              (fyear between 2002 and 2004) and not missing(mve_usd))
           as n_pre_mve,
         sum((fyear between 2002 and 2004) and not missing(btm)) as n_pre_btm,
         sum((fyear between 2002 and 2004) and not missing(ni)) as n_pre_ni,
         sum((fyear between 2002 and 2004) and not missing(mve_q1_usd))
           as n_pre_q1_mve,
         sum((fyear between 2002 and 2004) and not missing(btm_q1)) as n_pre_q1_btm,
         mean(case when fyear between 2002 and 2004 then mve_usd else . end)
           as mve_pre,
         mean(case when fyear between 2002 and 2004 then btm else . end)
           as btm_pre,
         mean(case when fyear between 2002 and 2004 then ni else . end)
           as ni_pre,
         mean(case when fyear between 2002 and 2004 then mve_q1_usd else . end)
           as mve_q1_pre,
         mean(case when fyear between 2002 and 2004 then btm_q1 else . end)
           as btm_q1_pre
  from work.annual_ibes
  where fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)
  group by src, gvkey;
quit;

data work.firm_stats;
  set work.firm_stats0;
  base_complete=(n_test_years=10 and n_core=10 and n_pre_mve=3 and
                 n_pre_btm=3 and n_pre_ni=3 and not missing(sic2_pre) and
                 mve_pre>0 and btm_pre ne 0 and ni_pre ne 0);
  mbe_complete=(base_complete and n_mbe=10);
  acc_complete=(base_complete and n_acc=10);
  q1_complete=(n_test_years=10 and n_q1=10 and n_pre_q1_mve=3 and
               n_pre_q1_btm=3 and n_pre_ni=3 and not missing(sic2_pre) and
               mve_q1_pre>0 and btm_q1_pre ne 0 and ni_pre ne 0);
  q1_mbe_complete=(q1_complete and n_q1_mbe=10);
  q1_acc_complete=(q1_complete and n_q1_acc=10);
run;

proc sql;
  create table work.treat_base as
  select src as ad_src, gvkey as adkey, enforcement as ad_enf, sic2_pre as ad_sic,
         mve_pre as ad_mve, btm_pre as ad_btm, ni_pre as ad_ni
  from work.firm_stats
  where ifrs=1 and base_complete=1;

  create table work.bench_base as
  select src as ben_src, gvkey as benkey, enforcement as ben_enf, sic2_pre as ben_sic,
         mve_pre as ben_mve, btm_pre as ben_btm, ni_pre as ben_ni
  from work.firm_stats
  where ifrs=0 and base_complete=1;

  create table work.treat_q1 as
  select src as ad_src, gvkey as adkey, enforcement as ad_enf, sic2_pre as ad_sic,
         mve_q1_pre as ad_mve, btm_q1_pre as ad_btm, ni_pre as ad_ni
  from work.firm_stats
  where ifrs=1 and q1_complete=1;

  create table work.bench_q1 as
  select src as ben_src, gvkey as benkey, enforcement as ben_enf, sic2_pre as ben_sic,
         mve_q1_pre as ben_mve, btm_q1_pre as ben_btm, ni_pre as ben_ni
  from work.firm_stats
  where ifrs=0 and q1_complete=1;
quit;

%macro greedy(out=, t=, b=, direction=, variant=);
  proc sort data=&t out=work.treat_sorted;
    %if &direction=ASC %then %do;
      by adkey;
    %end;
    %else %do;
      by descending adkey;
    %end;
  run;
  data &out;
    length variant $3 best_same_key best_any_key best_key $6;
    if 0 then set &b;
    call missing(benkey,ben_enf,ben_sic,ben_mve,ben_btm,ben_ni,ben_src);
    if _n_=1 then do;
      declare hash bh(dataset:"&b");
      bh.defineKey('benkey');
      bh.defineData('benkey','ben_enf','ben_sic','ben_mve','ben_btm','ben_ni','ben_src');
      bh.defineDone();
      declare hiter it('bh');
    end;
    set work.treat_sorted;
    retain pair_id 0;
    best_same=.;
    best_any=.;
    best_same_key='';
    best_any_key='';
    adkey_hold=adkey;
    rc=it.first();
    do while(rc=0);
      if ben_enf=ad_enf then do;
        score=((ad_mve-ben_mve)/ad_mve)**2+
              ((ad_btm-ben_btm)/ad_btm)**2+
              ((ad_ni-ben_ni)/ad_ni)**2;
        if missing(best_any) or score<best_any or
           (score=best_any and benkey<best_any_key) then do;
          best_any=score;
          best_any_key=benkey;
        end;
        if ben_sic=ad_sic then do;
          if missing(best_same) or score<best_same or
             (score=best_same and benkey<best_same_key) then do;
            best_same=score;
            best_same_key=benkey;
          end;
        end;
      end;
      rc=it.next();
    end;
    if not missing(best_same) then do;
      best_key=best_same_key;
      chosen_score=best_same;
      relaxed=0;
      rc=bh.find(key:best_key);
      chosen_enf=ben_enf;
      chosen_sic=ben_sic;
      chosen_mve=ben_mve;
      chosen_btm=ben_btm;
      chosen_ni=ben_ni;
    end;
    else if not missing(best_any) then do;
      best_key=best_any_key;
      chosen_score=best_any;
      relaxed=1;
      rc=bh.find(key:best_key);
      chosen_enf=ben_enf;
      chosen_sic=ben_sic;
      chosen_mve=ben_mve;
      chosen_btm=ben_btm;
      chosen_ni=ben_ni;
    end;
    else best_key='';
    if not missing(best_key) then do;
      pair_id+1;
      variant="&variant";
      ad_gvkey=adkey_hold;
      ben_gvkey=best_key;
      rc=bh.find(key:best_key);
      ad_enforcement=ad_enf;
      ad_industry=ad_sic;
      ad_mve_match=ad_mve;
      ad_btm_match=ad_btm;
      ad_ni_match=ad_ni;
      ben_industry=chosen_sic;
      ben_mve_match=chosen_mve;
      ben_btm_match=chosen_btm;
      ben_ni_match=chosen_ni;
      score=chosen_score;
      output;
      rc=bh.remove(key:best_key);
    end;
    keep variant pair_id ad_src ben_src ad_gvkey ben_gvkey ad_enforcement
         ad_industry ben_industry score relaxed ad_mve_match ad_btm_match
         ad_ni_match ben_mve_match ben_btm_match ben_ni_match;
  run;
%mend;

%greedy(out=work.match_fwd,t=work.treat_base,b=work.bench_base,direction=ASC,variant=FWD)
%greedy(out=work.match_rev,t=work.treat_base,b=work.bench_base,direction=DESC,variant=REV)
%greedy(out=work.match_q1,t=work.treat_q1,b=work.bench_q1,direction=ASC,variant=Q1)

data work.matches;
  set work.match_fwd work.match_rev work.match_q1;
run;

proc sql;
  create table work.pair_quality as
  select m.*,
         a.mbe_complete as ad_mbe_complete,
         a.acc_complete as ad_acc_complete,
         a.q1_mbe_complete as ad_q1_mbe_complete,
         a.q1_acc_complete as ad_q1_acc_complete,
         b.mbe_complete as ben_mbe_complete,
         b.acc_complete as ben_acc_complete,
         b.q1_mbe_complete as ben_q1_mbe_complete,
         b.q1_acc_complete as ben_q1_acc_complete
  from work.matches as m
  left join work.firm_stats as a on m.ad_src=a.src and m.ad_gvkey=a.gvkey
  left join work.firm_stats as b on m.ben_src=b.src and m.ben_gvkey=b.gvkey
  ;
quit;

data work.assign_long;
  set work.pair_quality;
  length gvkey $6;
  length src $1;
  pair_mbe=(ad_mbe_complete=1 and ben_mbe_complete=1);
  pair_acc=(ad_acc_complete=1 and ben_acc_complete=1);
  pair_q1_mbe=(ad_q1_mbe_complete=1 and ben_q1_mbe_complete=1);
  pair_q1_acc=(ad_q1_acc_complete=1 and ben_q1_acc_complete=1);
  gvkey=ad_gvkey;
  src=ad_src;
  role='A';
  output;
  gvkey=ben_gvkey;
  src=ben_src;
  role='B';
  output;
  keep src gvkey variant pair_id role relaxed pair_mbe pair_acc
       pair_q1_mbe pair_q1_acc;
run;

proc sql;
  create table work.assign_wide as
  select src, gvkey,
         max(case when variant='FWD' then pair_id else . end) as pair_fwd,
         max(case when variant='REV' then pair_id else . end) as pair_rev,
         max(case when variant='Q1' then pair_id else . end) as pair_q1,
         max(case when variant='FWD' then relaxed else . end) as relax_fwd,
         max(case when variant='REV' then relaxed else . end) as relax_rev,
         max(case when variant='Q1' then relaxed else . end) as relax_q1,
         max(case when variant='FWD' then pair_mbe else . end) as mbe_fwd,
         max(case when variant='FWD' then pair_acc else . end) as acc_fwd,
         max(case when variant='REV' then pair_mbe else . end) as mbe_rev,
         max(case when variant='REV' then pair_acc else . end) as acc_rev,
         max(case when variant='Q1' then pair_q1_mbe else . end) as mbe_q1,
         max(case when variant='Q1' then pair_q1_acc else . end) as acc_q1
  from work.assign_long
  group by src, gvkey;
quit;

proc sql;
  create table work.final0 as
  select a.*, w.pair_fwd, w.pair_rev, w.pair_q1,
         w.relax_fwd, w.relax_rev, w.relax_q1,
         w.mbe_fwd, w.acc_fwd, w.mbe_rev, w.acc_rev,
         w.mbe_q1, w.acc_q1
  from work.annual_ibes as a
  inner join work.assign_wide as w on a.src=w.src and a.gvkey=w.gvkey
  where a.fyear in (2002,2003,2004,2006,2007,2008,2009,2010,2011,2012)
  ;
quit;

data work.final;
  set work.final0;
  sample_spos=(not missing(pair_fwd));
  sample_mbe=(sample_spos and mbe_fwd=1);
  sample_acc=(sample_spos and acc_fwd=1);
  sample_spos_rev=(not missing(pair_rev));
  sample_mbe_rev=(sample_spos_rev and mbe_rev=1);
  sample_acc_rev=(sample_spos_rev and acc_rev=1);
  sample_spos_q1=(not missing(pair_q1));
  sample_mbe_q1=(sample_spos_q1 and mbe_q1=1);
  sample_acc_q1=(sample_spos_q1 and acc_q1=1);
  if max(sample_spos,sample_mbe,sample_acc,sample_spos_rev,
         sample_mbe_rev,sample_acc_rev,sample_spos_q1,
         sample_mbe_q1,sample_acc_q1)=1;
run;

proc sql;
  title "One-to-one match checks by traversal";
  select variant, count(*) as matched_pairs,
         count(distinct cats(ad_src,ad_gvkey)) as distinct_treated,
         count(distinct cats(ben_src,ben_gvkey)) as distinct_benchmarks,
         sum(relaxed=1) as relaxed_industry_pairs
  from work.matches
  group by variant;

  title "Pair counts and nested five-year eligibility";
  select count(distinct pair_fwd) as base_fwd_pairs,
         count(distinct case when sample_mbe=1 then pair_fwd else . end) as mbe_fwd_pairs,
         count(distinct case when sample_acc=1 then pair_fwd else . end) as acc_fwd_pairs,
         count(distinct case when relax_fwd=1 then pair_fwd else . end)
           as relaxed_base_pairs
  from work.final;
  select count(distinct pair_rev) as base_reverse_pairs,
         count(distinct case when sample_mbe_rev=1 then pair_rev else . end) as mbe_reverse_pairs,
         count(distinct case when sample_acc_rev=1 then pair_rev else . end) as acc_reverse_pairs
  from work.final;
  select count(distinct pair_q1) as q1_pairs,
         count(distinct case when sample_mbe_q1=1 then pair_q1 else . end) as mbe_q1_pairs,
         count(distinct case when sample_acc_q1=1 then pair_q1 else . end) as acc_q1_pairs
  from work.final;
  select enforcement, count(distinct case when sample_spos=1 then pair_fwd else . end) as spos_pairs,
         sum(sample_spos=1) as spos_rows,
         count(distinct case when sample_mbe=1 then pair_fwd else . end) as mbe_pairs,
         sum(sample_mbe=1) as mbe_rows,
         count(distinct case when sample_acc=1 then pair_fwd else . end) as acc_pairs,
         sum(sample_acc=1) as acc_rows
  from work.final
  group by enforcement;
  select src, fyear, count(*) as primary_matched_rows,
         sum(not missing(mbe)) as unique_eps_rows,
         sum(missing(mbe)) as unmatched_eps_rows
  from work.final
  where sample_spos=1
  group by src, fyear;
  select src, count(*) as matched_firm_years,
         sum(src='G' and not missing(qunit) and qunit ne 1) as nonunit_global_rows,
         sum(src='G' and missing(qunit)) as missing_qunit_rows,
         sum(src='G' and market_gap>0) as prior_trade_date_rows,
         sum(src='G' and valid_issue_classes>1) as multi_issue_quote_dates,
         max(market_gap) as max_quote_lag_days
  from work.final
  group by src;
quit;

proc sort data=work.final out=work.final_sorted;
  by gvkey fyear;
run;

data out.ifrs_matched_panel;
  set work.final_sorted;
  keep gvkey fyear src fic loc enforcement ifrs post sic2
       has_unique_13 std_missing_13 status_gap_13 ambig_di_13 conflict_di_13
       pair_fwd pair_rev pair_q1 relax_fwd relax_rev relax_q1
       sample_spos sample_mbe sample_acc
       sample_spos_rev sample_mbe_rev sample_acc_rev
       sample_spos_q1 sample_mbe_q1 sample_acc_q1
       spos mbe acc growth eissue lev dissue turn size size_q1 cf
       drev_drec ppe invassets btm btm_q1
       mve_usd mve_q1_usd qunit issue_currency quote_date fiscal_date
       market_gap q1_quote_date q1_gap dated_sedol selected_iid valid_issue_classes
       curcd curcdi usd_per_curcd income_to_balance bs_factor is_factor
       eps_actual eps_median eps_statpers eps_announcement eps_activation
       eps_currency eps_numest;
run;

proc sql;
  title "Final sample key and exact-period checks";
  select count(*) as rows,
         count(distinct gvkey) as firms,
         count(distinct cats(gvkey,'-',put(fyear,4.))) as firm_year_keys,
         sum(fyear=2005) as adoption_year_rows,
         sum(sample_spos=1 and fyear between 2002 and 2004) as spos_pre,
         sum(sample_spos=1 and fyear in (2006,2007,2008,2009,2010,2011,2012)) as spos_post,
         sum(sample_mbe=1) as mbe_rows,
         sum(sample_acc=1) as acc_rows
  from out.ifrs_matched_panel;
  select gvkey, fyear, count(*) as n
  from out.ifrs_matched_panel
  group by gvkey, fyear
  having count(*)>1;
quit;

%macro status_pairs(variant=, pair=, spos=, mbe=, acc=);
proc sql;
  title "FY2013 status gaps and ambiguous DI in &variant matched pairs";
  select "&variant" as variant length=3, enforcement,
         count(distinct case when ifrs=0 and &spos=1 and
                                  has_unique_13=0 then &pair else . end)
           as spos_no_unique,
         count(distinct case when ifrs=0 and &spos=1 and
                                  std_missing_13=1 then &pair else . end)
           as spos_std_missing,
         count(distinct case when ifrs=0 and &spos=1 and
                                  ambig_di_13=1 then &pair else . end)
           as spos_ambig_di,
         count(distinct case when ifrs=0 and &spos=1 and
                                  conflict_di_13=1 then &pair else . end)
           as spos_conflict,
         count(distinct case when ifrs=0 and &mbe=1 and
                                  has_unique_13=0 then &pair else . end)
           as mbe_no_unique,
         count(distinct case when ifrs=0 and &mbe=1 and
                                  std_missing_13=1 then &pair else . end)
           as mbe_std_missing,
         count(distinct case when ifrs=0 and &mbe=1 and
                                  ambig_di_13=1 then &pair else . end)
           as mbe_ambig_di,
         count(distinct case when ifrs=0 and &mbe=1 and
                                  conflict_di_13=1 then &pair else . end)
           as mbe_conflict,
         count(distinct case when ifrs=0 and &acc=1 and
                                  has_unique_13=0 then &pair else . end)
           as acc_no_unique,
         count(distinct case when ifrs=0 and &acc=1 and
                                  std_missing_13=1 then &pair else . end)
           as acc_std_missing,
         count(distinct case when ifrs=0 and &acc=1 and
                                  ambig_di_13=1 then &pair else . end)
           as acc_ambig_di,
         count(distinct case when ifrs=0 and &acc=1 and
                                  conflict_di_13=1 then &pair else . end)
           as acc_conflict
  from out.ifrs_matched_panel
  group by enforcement;
quit;
%mend;

%status_pairs(variant=FWD,pair=pair_fwd,spos=sample_spos,mbe=sample_mbe,acc=sample_acc)
%status_pairs(variant=REV,pair=pair_rev,spos=sample_spos_rev,mbe=sample_mbe_rev,acc=sample_acc_rev)
%status_pairs(variant=Q1,pair=pair_q1,spos=sample_spos_q1,mbe=sample_mbe_q1,acc=sample_acc_q1)

title;
