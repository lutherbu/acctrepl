options errorabend errors=0 nonumber nodate nocenter linesize=200;
%let root=%sysget(ACCTREPL_SAS_ROOT);

/* Fail closed if a registered binding no longer resolves to its pinned input. */
data _null_;
  length root $1024 p $1024 want $1024;
  root=sysget('ACCTREPL_SAS_ROOT');
  p=sysget('ACCTREPL_INPUT_1'); want=cats(root,'/comp/d_na/funda.sas7bdat');
  if p ne want or not fileexist(p) then do; putlog 'ERROR: COMP.FUNDA binding mismatch or unavailable'; abort cancel; end;
  p=sysget('ACCTREPL_INPUT_2'); want=cats(root,'/audit/audit_comp/feed08_auditor_during.sas7bdat');
  if p ne want or not fileexist(p) then do; putlog 'ERROR: AUDIT.FEED08_AUDITOR_DURING binding mismatch or unavailable'; abort cancel; end;
  p=sysget('ACCTREPL_INPUT_3'); want=cats(root,'/audit/audit_comp/feed01_auditors.sas7bdat');
  if p ne want or not fileexist(p) then do; putlog 'ERROR: AUDIT.FEED01_AUDITORS binding mismatch or unavailable'; abort cancel; end;
  p=sysget('ACCTREPL_INPUT_4'); want=cats(root,'/tfn/sdc_ma/wrds_ma_details.sas7bdat');
  if p ne want or not fileexist(p) then do; putlog 'ERROR: TFN.WRDS_MA_DETAILS binding mismatch or unavailable'; abort cancel; end;
  p=sysget('ACCTREPL_INPUT_5'); want=cats(root,'/crsp/a_stock/dsenames.sas7bdat');
  if p ne want or not fileexist(p) then do; putlog 'ERROR: CRSP.DSENAMES binding mismatch or unavailable'; abort cancel; end;
  p=sysget('ACCTREPL_INPUT_6'); want=cats(root,'/crsp/a_ccm/ccmxpf_linktable.sas7bdat');
  if p ne want or not fileexist(p) then do; putlog 'ERROR: CRSP.CCMXPF_LINKTABLE binding mismatch or unavailable'; abort cancel; end;
  p=sysget('ACCTREPL_INPUT_7');
  if missing(p) or not fileexist(p) then do; putlog 'ERROR: FF48 crosswalk binding unavailable'; abort cancel; end;
run;

libname comp "&root./comp/d_na" access=readonly;
libname aud "&root./audit/audit_comp" access=readonly;
libname sdc "&root./tfn/sdc_ma" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname out "data";

/* Read the verified FF48 interval file as supplied; do not code an ELSE=48. */
filename ffzip zip "%sysget(ACCTREPL_INPUT_7)" member="Siccodes48.txt";
data ff_int;
  length line $32767 token $80;
  length header_num 8;
  retain ff_ind .;
  infile ffzip lrecl=32767 truncover;
  input line $char32767.;
  line=strip(line);
  if missing(line) then delete;
  token=scan(line,1,' ');
  if index(token,'-') then do;
    siclo=input(scan(token,1,'-'),?? best32.);
    sichi=input(scan(token,2,'-'),?? best32.);
    if not missing(ff_ind) and not missing(siclo) and not missing(sichi)
       and siclo>=0 and siclo<=sichi then do; ff48=ff_ind; output; end;
  end;
  else do;
    header_num=input(token,?? best32.);
    if header_num>=1 and header_num<=48 then ff_ind=header_num;
  end;
  keep ff48 siclo sichi;
run;
data ff_map;
  set ff_int;
  do sic=siclo to sichi;
    output;
  end;
  keep sic ff48;
run;
proc sql;
  create table ff_dups as
    select sic, count(*) as nrow, count(distinct ff48) as ngroup
    from ff_map group by sic
    having calculated ngroup ne 1 or calculated nrow ne 1;
  select count(*) as ff48_groups,
         sum(sichi-siclo+1) as interval_coverage,
         min(ff48) as first_group, max(ff48) as last_group
    from ff_int;
  select count(*) as sic_codes, count(distinct sic) as unique_sic,
         min(sic) as first_sic, max(sic) as last_sic
    from ff_map;
  select count(*) as sic_conflict_rows from ff_dups;
  select count(*) into :ff_nint trimmed from ff_int;
  select count(distinct ff48) into :ff_ngroup trimmed from ff_int;
  select count(*) into :ff_nrow trimmed from ff_map;
  select count(distinct sic) into :ff_nsic trimmed from ff_map;
  select count(*) into :ff_ndup trimmed from ff_dups;
quit;
%if &ff_nint ne 598 or &ff_ngroup ne 48 or &ff_nrow ne 5054 or &ff_nsic ne 5054 or &ff_ndup ne 0 %then %do;
  %put ERROR: FF48 map counts differ from the verified input;
  %abort cancel;
%end;

/* Historical Compustat spine: all U.S. industrial standard consolidated records. */
data funda_raw;
  set comp.funda(keep=gvkey datadate fyear fyr indfmt consol datafmt popsrc fic cik curcd
                 at ib ibc ni sale revt oancf ppent sich au csho prcc_f mkvalt
                 where=(fyear ge 1950 and fyear le 2010 and indfmt='INDL' and consol='C'
                        and datafmt='STD' and popsrc='D' and fic='USA'));
  format datadate date9.;
  au_num=input(strip(au),?? best32.);
  if not missing(sich) and sich>=100 and sich<=9899 then sic2=floor(sich/100);
  else sic2=.;
run;
proc sql;
  create table funda_key_stats as
    select gvkey,fyear,count(*) as nrow,
           sum(case when au_num>=1 and au_num<=8 then 1 else 0 end) as n_big
    from funda_raw group by gvkey,fyear;
  create table funda_dup_detail as
    select r.gvkey,r.fyear,s.nrow,s.n_big,
           count(distinct r.datadate) as ndatadate,count(distinct r.fyr) as nfyr,
           count(distinct r.curcd) as ncurcd,count(distinct r.au) as nau,
           count(distinct r.sich) as nsich,count(distinct r.at) as nat,
           count(distinct r.ibc) as nibc,count(distinct r.oancf) as noancf,
           min(r.datadate) as first_date,max(r.datadate) as last_date
    from funda_raw as r inner join funda_key_stats as s
      on r.gvkey=s.gvkey and r.fyear=s.fyear
    where s.nrow>1
    group by r.gvkey,r.fyear,s.nrow,s.n_big;
  create table funda_used as
    select r.*
    from funda_raw as r inner join funda_key_stats as s
      on r.gvkey=s.gvkey and r.fyear=s.fyear
    where s.nrow=1 or (s.nrow>1 and s.n_big=1 and r.au_num>=1 and r.au_num<=8);
  create table funda_used_dups as
    select gvkey,fyear,count(*) as n
    from funda_used group by gvkey,fyear having calculated n>1;
  select count(*) as source_rows, count(distinct gvkey) as firms,
         min(fyear) as first_fyear, max(fyear) as last_fyear
    from funda_raw;
  select count(*) as duplicate_key_groups,
         sum(nrow) as duplicate_key_rows,
         sum(n_big=1) as groups_with_one_big_n_row,
         sum(n_big=0) as groups_without_big_n_row,
         sum(n_big>1) as groups_with_multiple_big_n_rows,
         sum(ndatadate>1) as groups_multiple_dates,
         sum(nfyr>1) as groups_multiple_fyr,
         sum(ncurcd>1) as groups_multiple_currency,
         sum(nau>1) as groups_multiple_auditor,
         sum(nsich>1) as groups_multiple_sic,
         sum(nat>1) as groups_multiple_assets,
         sum(nibc>1) as groups_multiple_ibc,
         sum(noancf>1) as groups_multiple_oancf,
         max(last_date-first_date) as largest_date_gap
    from funda_dup_detail;
  select count(*) as analytical_rows,count(distinct gvkey) as analytical_firms
    from funda_used;
  select count(*) as analytical_duplicate_keys from funda_used_dups;
  select fyear, count(*) as rows, count(distinct gvkey) as firms,
         sum(not missing(ibc) and not missing(oancf) and not missing(at)) as joint_ibc_oancf_at,
         sum(curcd='USD') as usd_rows, sum(curcd ne 'USD' and not missing(curcd)) as nonusd_rows
    from funda_used where fyear between 1992 and 2010 group by fyear;
quit;
data _null_;
  set funda_used_dups;
  putlog 'ERROR: analytical COMP.FUNDA GVKEY/FYEAR remains duplicated after explicit auditor-priority screen';
  abort cancel;
run;
proc sort data=funda_used; by gvkey fyear; run;

/* Historical auditor family IDs apply merger dates only from their effective dates. */
data aud_hist;
  set funda_used;
  length audfam 8 ten_family ten_raw 8 prev_fam prev_raw prev_year prev_fyear 8;
  length prior_aud prior_family prior_year family_continue 8;
  cik_num=input(strip(vvalue(cik)),?? best32.);
  if missing(au_num) or au_num<1 or au_num>8 then audfam=.;
  else if datadate ge '01oct1989'd and au_num in (2,4) then audfam=24;
  else if datadate ge '04dec1989'd and au_num in (5,8) then audfam=58;
  else if datadate ge '01jul1998'd and au_num in (3,7) then audfam=37;
  else audfam=au_num;
  by gvkey fyear;
  retain prev_fam prev_raw prev_year prev_fyear ten_family ten_raw;
  if first.gvkey then do; prev_fam=.; prev_raw=.; prev_year=.; prev_fyear=.; ten_family=.; ten_raw=.; end;
  prior_aud=prev_raw; prior_family=prev_fam; prior_year=prev_fyear;
  family_continue=0;
  if not missing(prev_fam) and fyear=prev_fyear+1 then do;
    if audfam=prev_fam then family_continue=1;
    if datadate ge '01oct1989'd and prev_raw in (2,4) and au_num in (2,4) then family_continue=1;
    if datadate ge '04dec1989'd and prev_raw in (5,8) and au_num in (5,8) then family_continue=1;
    if datadate ge '01jul1998'd and prev_raw in (3,7) and au_num in (3,7) then family_continue=1;
  end;
  if missing(audfam) then ten_family=.;
  else if family_continue=1 then ten_family=ten_family+1;
  else ten_family=1;
  if missing(au_num) or au_num<1 or au_num>8 then ten_raw=.;
  else if not missing(prev_raw) and fyear=prev_year+1 and au_num=prev_raw then ten_raw=ten_raw+1;
  else ten_raw=1;
  prev_fam=audfam; prev_raw=au_num; prev_year=fyear; prev_fyear=fyear;
run;
proc sql;
  select fyear,prior_aud,au_num,count(*) as transitions,
         sum(family_continue=1) as continued
    from aud_hist
    where fyear in (1989,1990,1998,1999) and prior_year=fyear-1
      and ((fyear in (1989,1990) and prior_aud in (2,4,5,8) and au_num in (2,4,5,8))
        or (fyear in (1998,1999) and prior_aud in (3,7) and au_num in (3,7)))
    group by fyear,prior_aud,au_num;
  select count(*) as broad_big_n_firm_years,
         sum(ten_family) as broad_tenure_sum,
         max(ten_family) as broad_max_tenure,
         sum(ten_family=1) as broad_first_tenures
    from aud_hist where fyear between 1993 and 2009 and au_num>=1 and au_num<=8;
quit;

data funda_age;
  set comp.funda(keep=gvkey fyear indfmt consol datafmt popsrc
                 where=(fyear ge 1950 and fyear le 2010 and indfmt='INDL'
                        and consol='C' and datafmt='STD' and popsrc='D'));
run;
proc sql;
  create table age_hist as
    select gvkey, min(fyear) as first_year
    from funda_age group by gvkey;
quit;

/* Read and resolve the documented SDC deal parties to unique dated GVKEYs. */
data ma_party;
  set sdc.wrds_ma_details(keep=master_deal_no dateeff acusip master_cusip form status repurch
                         where=(dateeff ge '01jan1992'd and dateeff le '31may2010'd));
  if upcase(strip(status)) ne 'COMPLETED' then delete;
  if upcase(strip(repurch))='Y' then delete;
  if upcase(strip(form)) in ('BUYBACK','RECAPITALIZATION') then delete;
  if upcase(strip(form)) not in ('MERGER','ACQUISITION','ACQ. MAJ. INT.','ACQ. REM. INT.','ACQ. OF ASSETS') then delete;
  length deal_id $64 role $1 cus6 $6 id_fallback 8;
  deal_id=strip(vvalue(master_deal_no));
  id_fallback=0;
  if missing(master_deal_no) then do;
    deal_id=cats('ROW-',put(_n_,z12.));
    id_fallback=1;
  end;
  role='A'; cus6=substrn(upcase(compress(strip(acusip),,'kad')),1,6); output;
  role='T'; cus6=substrn(upcase(compress(strip(master_cusip),,'kad')),1,6); output;
  keep deal_id dateeff role cus6 form id_fallback;
run;
proc sort data=ma_party nodupkey; by deal_id dateeff role cus6; run;
proc sql;
  select role,count(*) as party_keys,sum(missing(cus6)) as missing_cusip_keys
    from ma_party group by role;
  select sum(id_fallback=1) as fallback_party_rows from ma_party;
  select count(distinct deal_id) as fallback_source_rows
    from ma_party where id_fallback=1;
quit;

data ds_hist;
  set crsp.dsenames(keep=permno ncusip namedt nameendt
                    where=(namedt le '31may2010'd));
  if missing(nameendt) or nameendt ge '01jan1992'd;
  length cus6 $6;
  cus6=substrn(upcase(compress(strip(ncusip),,'kad')),1,6);
  if lengthn(cus6)=6;
  keep permno cus6 namedt nameendt;
run;
data ccm_hist;
  set ccm.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt);
  if linktype in ('LC','LU') and linkprim in ('P','C') and lpermno>0;
run;
proc sql;
  create table ma_link0 as
    select distinct d.deal_id,d.dateeff,d.role,d.cus6,n.permno,l.gvkey
    from ma_party as d
    left join ds_hist as n
      on d.cus6=n.cus6 and n.namedt le d.dateeff and (missing(n.nameendt) or n.nameendt ge d.dateeff)
    left join ccm_hist as l
      on n.permno=l.lpermno and (missing(l.linkdt) or l.linkdt le d.dateeff)
         and (missing(l.linkenddt) or l.linkenddt ge d.dateeff);
  create table ma_match as
    select deal_id,dateeff,role,count(distinct gvkey) as ngv,
           count(distinct permno) as nperm,min(gvkey) as gvkey length=12
    from ma_link0 group by deal_id,dateeff,role;
  create table ma_firm as
    select distinct m.deal_id,m.dateeff,m.role,m.gvkey
    from ma_match as m where m.ngv=1;
  select role,count(*) as resolved_parties,
         sum(ngv=1) as one_gvkey,sum(ngv>1) as ambiguous,
         sum(ngv=0) as no_link,count(distinct year(dateeff)) as years
    from ma_match group by role;
  select count(*) as event_party_rows,count(distinct deal_id) as distinct_deals,
         min(dateeff) as first_effective,max(dateeff) as last_effective
    from ma_party;
quit;

/* Build current-year, lead, lag and second-lag accounting support by GVKEY/FYEAR. */
proc sql;
  create table panel as
    select t.gvkey,t.cik,t.fyear,t.datadate,t.fyr,t.fic,t.curcd,t.au,t.au_num,t.audfam,
           t.ten_family as tenure,t.ten_raw as tenure_raw,t.sich,t.sic2,
           t.at,t.ib,t.ibc,t.ni,t.sale,t.revt,t.oancf,t.ppent,t.csho,t.prcc_f,t.mkvalt,
           l.datadate as datadate_lag,l.fyear as fyear_lag,l.curcd as curcd_lag,
           l.at as at_lag,l.ib as ib_lag,l.ni as ni_lag,l.sale as sale_lag,l.oancf as oancf_lag,
           ll.datadate as datadate_lag2,ll.curcd as curcd_lag2,ll.at as at_lag2,
           n.datadate as datadate_lead,n.fyear as fyear_lead,n.curcd as curcd_lead,
           n.at as at_lead,n.oancf as oancf_lead,
           h.first_year
    from aud_hist as t
    left join aud_hist as l on t.gvkey=l.gvkey and l.fyear=t.fyear-1
    left join aud_hist as ll on t.gvkey=ll.gvkey and ll.fyear=t.fyear-2
    left join aud_hist as n on t.gvkey=n.gvkey and n.fyear=t.fyear+1
    left join age_hist as h on t.gvkey=h.gvkey
    where t.fyear between 1993 and 2009;
quit;
data panel;
  set panel;
  avg_at=(at+at_lag)/2;
  avg_at_lag=(at_lag+at_lag2)/2;
  avg_at_lead=(at+at_lead)/2;
  if not missing(fyear) and not missing(first_year) then do;
    age_raw=fyear-first_year+1;
    if age_raw>0 then age=log(age_raw);
  end;
  if not missing(tenure) and tenure>0 then tenure_log=log(tenure);
  if not missing(tenure_raw) and tenure_raw>0 then tenure_raw_log=log(tenure_raw);
  usd_support=(curcd='USD' and curcd_lag='USD' and curcd_lag2='USD' and curcd_lead='USD');
  if not missing(sich) and sich>=100 and sich<=9899 then sic2=floor(sich/100);
run;

/* The paper's two-digit SIC accrual support model uses all usable U.S. firms. */
data accrual0;
  set panel;
  if usd_support and not missing(sic2) and at>0 and at_lag>0 and at_lag2>0
     and avg_at>0 and avg_at_lag>0;
  if nmiss(ibc,oancf,oancf_lag,oancf_lead,sale,sale_lag,ppent,ib_lag)=0;
  acc=(ibc-oancf)/avg_at;
  cfo=oancf/avg_at;
  cfo_lag=oancf_lag/avg_at;
  cfo_lead=oancf_lead/avg_at;
  drev=(sale-sale_lag)/avg_at;
  ppe=ppent/avg_at;
  roa_lag=ib_lag/avg_at_lag;
  roa_lag_ni=ni_lag/avg_at_lag;
  delta_cfo=cfo-cfo_lag;
  delta_next=cfo_lead-cfo;
  if not missing(delta_cfo) then do;
    if delta_cfo<0 then dneg=1; else dneg=0;
  end;
  if not missing(delta_next) then do;
    if delta_next<0 then dneg_next=1; else dneg_next=0;
  end;
  int_delta=delta_cfo*dneg;
  int_next=delta_next*dneg_next;
  cfo_own=oancf/avg_at;
  cfo_lag_own=oancf_lag/avg_at_lag;
  cfo_lead_own=oancf_lead/avg_at_lead;
  delta_own=cfo_own-cfo_lag_own;
  if not missing(delta_own) then do;
    if delta_own<0 then dneg_own=1; else dneg_own=0;
  end;
  int_own=delta_own*dneg_own;
run;
proc sql;
  create table support_groups as
    select fyear,sic2,count(*) as n
    from accrual0
    where nmiss(acc,cfo,cfo_lag,cfo_lead,drev,ppe,roa_lag,delta_cfo,dneg,int_delta)=0
    group by fyear,sic2
    having calculated n>=20;
  create table support_full as
    select a.*,g.n as group_n from accrual0 as a inner join support_groups as g
      on a.fyear=g.fyear and a.sic2=g.sic2
    where nmiss(a.acc,a.cfo,a.cfo_lag,a.cfo_lead,a.drev,a.ppe,a.roa_lag,a.delta_cfo,a.dneg,a.int_delta)=0;
quit;
proc sort data=support_full; by fyear sic2 gvkey; run;
proc reg data=support_full noprint;
  by fyear sic2;
  model acc=cfo cfo_lag cfo_lead drev ppe roa_lag delta_cfo dneg int_delta;
  output out=res_full r=eps_full;
quit;
proc reg data=support_full noprint;
  by fyear sic2;
  model acc=cfo cfo_lead drev ppe roa_lag delta_cfo dneg int_delta;
  output out=res_drop r=eps_drop;
quit;
proc sql;
  create table residual_compare as
    select a.gvkey,a.fyear,abs(a.eps_full-b.eps_drop) as adiff
    from res_full as a inner join res_drop as b on a.gvkey=b.gvkey and a.fyear=b.fyear;
  select count(*) as full_fit_rows,count(distinct cats(fyear,'-',sic2)) as qualifying_sic2_years,
         min(group_n) as smallest_qualifying_group,max(group_n) as largest_qualifying_group
    from support_full;
  select count(*) as compared_residuals,
         sum(adiff>1e-8) as residual_diffs_over_1e_8,
         max(adiff) as max_abs_residual_difference
    from residual_compare;
quit;
data res_full;
  set res_full;
  abstda=abs(eps_full)*100;
  keep gvkey fyear eps_full abstda;
run;

/* Support-model variants use the same observations within each pair. */
proc sql;
  create table support_ni0 as
    select * from accrual0
    where nmiss(acc,cfo,cfo_lag,cfo_lead,drev,ppe,roa_lag,roa_lag_ni,delta_cfo,dneg,int_delta)=0;
  create table support_ni_grp as
    select fyear,sic2,count(*) as n from support_ni0 group by fyear,sic2
    having calculated n>=20;
  create table support_ni as
    select a.* from support_ni0 as a inner join support_ni_grp as g
    on a.fyear=g.fyear and a.sic2=g.sic2;
  create table support_own0 as
    select * from accrual0
    where avg_at>0 and avg_at_lag>0 and avg_at_lead>0
      and nmiss(acc,cfo_own,cfo_lag_own,cfo_lead_own,drev,ppe,roa_lag,delta_own,dneg_own,int_own)=0;
  create table support_own_grp as
    select fyear,sic2,count(*) as n from support_own0 group by fyear,sic2
    having calculated n>=20;
  create table support_own as
    select a.* from support_own0 as a inner join support_own_grp as g
    on a.fyear=g.fyear and a.sic2=g.sic2;
  create table support_next0 as
    select * from accrual0
    where nmiss(acc,cfo,cfo_lag,cfo_lead,drev,ppe,roa_lag,delta_next,dneg_next,int_next)=0;
  create table support_next_grp as
    select fyear,sic2,count(*) as n from support_next0 group by fyear,sic2
    having calculated n>=20;
  create table support_next as
    select a.* from support_next0 as a inner join support_next_grp as g
    on a.fyear=g.fyear and a.sic2=g.sic2;
quit;
proc sort data=support_ni; by fyear sic2 gvkey; run;
proc reg data=support_ni noprint;
  by fyear sic2;
  model acc=cfo cfo_lag cfo_lead drev ppe roa_lag delta_cfo dneg int_delta;
  output out=res_ib_common r=eps_ib_common;
quit;
proc reg data=support_ni noprint;
  by fyear sic2;
  model acc=cfo cfo_lag cfo_lead drev ppe roa_lag_ni delta_cfo dneg int_delta;
  output out=res_ni r=eps_ni;
quit;
proc sort data=support_own; by fyear sic2 gvkey; run;
proc reg data=support_own noprint;
  by fyear sic2;
  model acc=cfo cfo_lag cfo_lead drev ppe roa_lag delta_cfo dneg int_delta;
  output out=res_anchor_common r=eps_anchor_common;
quit;
proc reg data=support_own noprint;
  by fyear sic2;
  model acc=cfo_own cfo_lag_own cfo_lead_own drev ppe roa_lag delta_own dneg_own int_own;
  output out=res_own r=eps_own;
quit;
proc sort data=support_next; by fyear sic2 gvkey; run;
proc reg data=support_next noprint;
  by fyear sic2;
  model acc=cfo cfo_lag cfo_lead drev ppe roa_lag delta_cfo dneg int_delta;
  output out=res_prev_common r=eps_prev_common;
quit;
proc reg data=support_next noprint;
  by fyear sic2;
  model acc=cfo cfo_lag cfo_lead drev ppe roa_lag delta_next dneg_next int_next;
  output out=res_next r=eps_next;
quit;
data res_ib_common; set res_ib_common; abstda_ib_common=abs(eps_ib_common)*100; keep gvkey fyear abstda_ib_common; run;
data res_ni; set res_ni; abstda_ni=abs(eps_ni)*100; keep gvkey fyear abstda_ni; run;
data res_anchor_common; set res_anchor_common; abstda_anchor_common=abs(eps_anchor_common)*100; keep gvkey fyear abstda_anchor_common; run;
data res_own; set res_own; abstda_own=abs(eps_own)*100; keep gvkey fyear abstda_own; run;
data res_prev_common; set res_prev_common; abstda_prev_common=abs(eps_prev_common)*100; keep gvkey fyear abstda_prev_common; run;
data res_next; set res_next; abstda_next=abs(eps_next)*100; keep gvkey fyear abstda_next; run;

/* FF48 sales growth uses the same USD firm set in current and prior years. */
proc sql;
  create table ind_sales as
    select p.fyear,p.ff48,sum(p.sale) as sale_t,sum(p.sale_lag) as sale_lag,
           count(*) as peer_n
    from (select a.*,m.ff48 from panel as a left join ff_map as m on a.sich=m.sic) as p
    where p.fyear between 1993 and 2009 and p.curcd='USD' and p.curcd_lag='USD' and not missing(p.ff48)
      and not missing(p.sale) and not missing(p.sale_lag)
    group by p.fyear,p.ff48;
  create table ind_grow as
    select fyear,ff48,sale_t,sale_lag,peer_n,
           case when sale_lag>0 then sale_t/sale_lag else . end as indgrow
    from ind_sales;
  create table sic2_sales as
    select fyear,sic2,sum(sale) as sale_t,sum(sale_lag) as sale_lag,count(*) as peer_n
    from panel
    where fyear between 1993 and 2009 and curcd='USD' and curcd_lag='USD'
      and not missing(sic2) and not missing(sale) and not missing(sale_lag)
    group by fyear,sic2;
  create table sic2_grow as
    select fyear,sic2,sale_t,sale_lag,peer_n,
           case when sale_lag>0 then sale_t/sale_lag else . end as indgrow_sic2
    from sic2_sales;
quit;

/* Full Big N client-asset rankings, before M&A and model-sample screens. */
proc sql;
  create table spec_univ as
    select h.gvkey,h.fyear,h.datadate,h.sic2,h.audfam,h.at
    from aud_hist as h
    where h.fyear between 1992 and 2009 and h.fic='USA' and h.curcd='USD'
      and h.at>0 and not missing(h.sic2) and not missing(h.audfam);
  create table spec_assets as
    select fyear,sic2,audfam,sum(at) as aud_assets,count(*) as n_clients
    from spec_univ group by fyear,sic2,audfam;
  create table spec_total as
    select fyear,sic2,sum(aud_assets) as industry_assets
    from spec_assets group by fyear,sic2;
  create table spec_share as
    select a.fyear,a.sic2,a.audfam,a.aud_assets,a.n_clients,
           a.aud_assets/t.industry_assets as asset_share
    from spec_assets as a inner join spec_total as t
      on a.fyear=t.fyear and a.sic2=t.sic2;
  create table spec_max as
    select fyear,sic2,max(asset_share) as max_share
    from spec_share group by fyear,sic2;
  create table spec_full as
    select s.fyear,s.sic2,s.audfam,s.asset_share,s.n_clients,
           (s.asset_share=m.max_share) as specialist_full
    from spec_share as s inner join spec_max as m
      on s.fyear=m.fyear and s.sic2=m.sic2;
quit;

/* CIK to Audit Analytics is corroborative only; it never backfills COMP.AU. */
data aa_span;
  set aud.feed08_auditor_during(keep=company_fkey auditor_fkey deduced_begin_date deduced_end_date event_date);
  cik_num=input(strip(vvalue(company_fkey)),?? best32.);
run;
proc sql;
  create table aa_names_dups as
    select auditor_key,count(*) as n from aud.feed01_auditors group by auditor_key having calculated n>1;
  create table aa_names_one as
    select auditor_key,min(auditor_name) as auditor_name
    from aud.feed01_auditors group by auditor_key having count(*)=1;
  create table aa_client as
    select gvkey,datadate,fyear,au_num,audfam,cik,cik_num
    from aud_hist where fyear between 1989 and 2009 and not missing(cik);
  create table aa_rows as
    select c.gvkey,c.fyear,c.datadate,c.au_num,c.audfam,s.auditor_fkey
    from aa_client as c left join aa_span as s
      on c.cik_num=s.cik_num and (missing(s.deduced_begin_date) or s.deduced_begin_date le c.datadate)
      and (missing(s.deduced_end_date) or s.deduced_end_date ge c.datadate);
  create table aa_agg as
    select gvkey,fyear,datadate,au_num,audfam,count(distinct auditor_fkey) as n_aa,
           min(auditor_fkey) as aa_key
    from aa_rows group by gvkey,fyear,datadate,au_num,audfam;
  create table aa_nm as
    select a.*,n.auditor_name
    from aa_agg as a left join aa_names_one as n on a.aa_key=n.auditor_key;
  select count(*) as aa_name_duplicate_keys from aa_names_dups;
  select count(*) as aa_comp_firm_years,sum(n_aa=1) as one_auditor,
         sum(n_aa>1) as multiple_auditors,sum(n_aa=0) as no_auditor
    from aa_agg;
quit;
data aa_nm;
  set aa_nm;
  length aa_name_low $200 aa_family 8;
  aa_name_low=lowcase(strip(auditor_name));
  aa_family=.;
  if index(aa_name_low,'andersen')>0 then aa_family=1;
  else if index(aa_name_low,'arthur young')>0 then do;
    if datadate ge '01oct1989'd then aa_family=24; else aa_family=2;
  end;
  else if index(aa_name_low,'ernst')>0 then do;
    if datadate ge '01oct1989'd then aa_family=24; else aa_family=4;
  end;
  else if index(aa_name_low,'touche')>0 then do;
    if datadate ge '04dec1989'd then aa_family=58; else aa_family=8;
  end;
  else if index(aa_name_low,'deloitte')>0 then do;
    if datadate ge '04dec1989'd then aa_family=58; else aa_family=5;
  end;
  else if index(aa_name_low,'coopers')>0 or index(aa_name_low,'lybrand')>0 then do;
    if datadate ge '01jul1998'd then aa_family=37; else aa_family=3;
  end;
  else if index(aa_name_low,'pricewaterhouse')>0 then do;
    if datadate ge '01jul1998'd then aa_family=37; else aa_family=7;
  end;
  else if index(aa_name_low,'kpmg')>0 or index(aa_name_low,'peat marwick')>0 then aa_family=6;
run;
proc sql;
  select count(*) as aa_unique_company_years,
         sum(n_aa=1 and not missing(auditor_name)) as unique_named_auditors,
         sum(n_aa=1 and not missing(aa_family)) as recognized_big_family,
         sum(n_aa=1 and not missing(aa_family) and aa_family=audfam) as family_agreement,
         sum(n_aa=1 and not missing(aa_family) and aa_family ne audfam) as family_disagreement
    from aa_nm where au_num>=1 and au_num<=8;
quit;

/* Map industry code and resolve event flags in separate one-row-per-key tables. */
proc sql;
  create table panel_map as
    select p.*,f.ff48,g.indgrow,s.indgrow_sic2
    from panel as p
    left join ff_map as f on p.sich=f.sic
    left join ind_grow as g on p.fyear=g.fyear and f.ff48=g.ff48
    left join sic2_grow as s on p.fyear=s.fyear and p.sic2=s.sic2;
  create table ma_trail as
    select p.gvkey,p.fyear,p.datadate,
           max(case when m.role='A' then 1 else 0 end) as ma_acq_trail,
           max(case when m.role='T' then 1 else 0 end) as ma_tgt_trail,
           max(case when not missing(m.gvkey) then 1 else 0 end) as ma_trail
    from panel as p left join ma_firm as m on p.gvkey=m.gvkey
      and m.dateeff>intnx('year',p.datadate,-1,'same') and m.dateeff le p.datadate
    group by p.gvkey,p.fyear,p.datadate;
  create table ma_fiscal as
    select p.gvkey,p.fyear,p.datadate,
           max(case when m.role='A' then 1 else 0 end) as ma_acq_fy,
           max(case when m.role='T' then 1 else 0 end) as ma_tgt_fy,
           max(case when not missing(m.gvkey) then 1 else 0 end) as ma_fy
    from panel as p left join aud_hist as prior on p.gvkey=prior.gvkey and prior.fyear=p.fyear-1
    left join ma_firm as m on p.gvkey=m.gvkey
      and not missing(prior.datadate) and m.dateeff>prior.datadate and m.dateeff le p.datadate
    group by p.gvkey,p.fyear,p.datadate;
  create table panel_m as
    select p.*,coalesce(t.ma_acq_trail,0) as ma_acq_trail,
           coalesce(t.ma_tgt_trail,0) as ma_tgt_trail,coalesce(t.ma_trail,0) as ma_trail,
           coalesce(f.ma_acq_fy,0) as ma_acq_fy,
           coalesce(f.ma_tgt_fy,0) as ma_tgt_fy,coalesce(f.ma_fy,0) as ma_fy
    from panel_map as p
    left join ma_trail as t on p.gvkey=t.gvkey and p.fyear=t.fyear and p.datadate=t.datadate
    left join ma_fiscal as f on p.gvkey=f.gvkey and p.fyear=f.fyear and p.datadate=f.datadate;
  create table base0 as
    select p.*,r.abstda,r.eps_full,ri.abstda_ni,rc.abstda_ib_common,
           ra.abstda_anchor_common,ro.abstda_own,rp.abstda_prev_common,rn.abstda_next,
           s.specialist_full,s.asset_share as specialist_share,s.n_clients as specialist_clients
    from panel_m as p
    left join res_full as r on p.gvkey=r.gvkey and p.fyear=r.fyear
    left join res_ni as ri on p.gvkey=ri.gvkey and p.fyear=ri.fyear
    left join res_ib_common as rc on p.gvkey=rc.gvkey and p.fyear=rc.fyear
    left join res_anchor_common as ra on p.gvkey=ra.gvkey and p.fyear=ra.fyear
    left join res_own as ro on p.gvkey=ro.gvkey and p.fyear=ro.fyear
    left join res_prev_common as rp on p.gvkey=rp.gvkey and p.fyear=rp.fyear
    left join res_next as rn on p.gvkey=rn.gvkey and p.fyear=rn.fyear
    left join spec_full as s on p.fyear=s.fyear and p.sic2=s.sic2 and p.audfam=s.audfam;
quit;
data base0;
  set base0;
  if sale_lag>0 and not missing(sale) then grow=sale/sale_lag;
  else grow=.;
  if avg_at>0 and not missing(oancf) then cfo=oancf/avg_at;
  else cfo=.;
  if curcd='USD' and nmiss(prcc_f,csho)=0 and prcc_f>0 and csho>0 then do;
    me_usdm=prcc_f*csho;
    size=me_usdm/10000;
  end;
  else if nmiss(prcc_f,csho)=0 and prcc_f>0 and csho>0 then do;
    me_local_m=prcc_f*csho;
    size_local=me_local_m/10000;
    size=.;
  end;
  if not missing(size) then do; size2=size*size; size3=size*size*size; end;
  else do; size2=.; size3=.; end;
  if not missing(first_year) and first_year<=fyear then do;
    age_raw=fyear-first_year+1;
    if age_raw>0 then age=log(age_raw);
  end;
  if nmiss(abstda,tenure_log,age,size,size2,size3,indgrow,grow,cfo,specialist_full)=0
     and au_num>=1 and au_num<=8 and usd_support then model_complete=1;
  else model_complete=0;
  if model_complete=1 and ma_trail=0 then baseline_eligible=1; else baseline_eligible=0;
  if model_complete=1 then eligible_with_ma=1; else eligible_with_ma=0;
run;

/* Eligible-firm-only benchmark is retained solely as a ranking sensitivity. */
proc sql;
  create table spec_el_assets as
    select fyear,sic2,audfam,sum(at) as aud_assets,count(*) as n_clients
    from base0 where baseline_eligible=1 and at>0 and not missing(sic2) and not missing(audfam)
    group by fyear,sic2,audfam;
  create table spec_el_total as
    select fyear,sic2,sum(aud_assets) as industry_assets
    from spec_el_assets group by fyear,sic2;
  create table spec_el_share as
    select a.fyear,a.sic2,a.audfam,a.aud_assets,a.n_clients,
           a.aud_assets/t.industry_assets as asset_share
    from spec_el_assets as a inner join spec_el_total as t
      on a.fyear=t.fyear and a.sic2=t.sic2;
  create table spec_el_max as
    select fyear,sic2,max(asset_share) as max_share
    from spec_el_share group by fyear,sic2;
  create table spec_eligible as
    select s.fyear,s.sic2,s.audfam,s.asset_share,
           (s.asset_share=m.max_share) as specialist_eligible
    from spec_el_share as s inner join spec_el_max as m
      on s.fyear=m.fyear and s.sic2=m.sic2;
  create table main_data as
    select b.*,e.specialist_eligible,
           case when missing(e.specialist_eligible) then .
                else (e.specialist_eligible ne b.specialist_full) end as specialist_switch,
           a.aa_family,a.n_aa as aa_n
    from base0 as b left join spec_eligible as e
      on b.fyear=e.fyear and b.sic2=e.sic2 and b.audfam=e.audfam
    left join aa_nm as a
      on b.gvkey=a.gvkey and b.fyear=a.fyear and b.datadate=a.datadate
         and b.au_num=a.au_num and b.audfam=a.audfam
    where b.fyear between 1993 and 2009 and b.au_num>=1 and b.au_num<=8;
quit;
/* Final aggregate counts; all row-level inputs stay private in data/. */
proc sql;
  select fyear,count(*) as big_n_candidates,
         sum(curcd='USD') as current_usd,
         sum(usd_support=1) as stable_usd_support,
         sum(model_complete=1) as complete_model,
         sum(ma_trail=1) as ma_trailing,
         sum(ma_acq_trail=1) as acquirer_trailing,
         sum(ma_tgt_trail=1) as target_trailing,
         sum(ma_fy=1) as m_and_a_in_fiscal_year,
         sum(baseline_eligible=1) as baseline_eligible,
         sum(baseline_eligible=1 and abstda=0) as zero_abstda,
         sum(baseline_eligible=1 and abstda>0) as positive_abstda,
         sum(specialist_switch=1) as ranking_switches
    from main_data group by fyear;
  select count(*) as all_candidate_rows,
         sum(baseline_eligible=1) as baseline_eligible,
         sum(baseline_eligible=1 and abstda=0) as baseline_zero,
         sum(baseline_eligible=1 and abstda>0) as baseline_positive,
         sum(eligible_with_ma=1) as complete_with_ma,
         sum(eligible_with_ma=1 and ma_trail=1) as included_ma_rows,
         sum(curcd ne 'USD' and not missing(curcd)) as nonusd_candidates,
         sum(curcd='USD') as current_usd_candidates
    from main_data;
  select curcd,count(*) as rows,sum(baseline_eligible=1) as eligible,
         sum(ma_trail=1) as ma_trailing
    from main_data group by curcd;
  select count(*) as market_equity_overlap,
         mean((me_usdm-mkvalt)/mkvalt) as mean_relative_gap,
         median(abs((me_usdm-mkvalt)/mkvalt)) as median_abs_relative_gap,
         sum(abs((me_usdm-mkvalt)/mkvalt)>0.01) as abs_gap_over_1pct
    from main_data where fyear between 1998 and 2009 and curcd='USD'
      and me_usdm>0 and mkvalt>0;
  select count(*) as eligible_rank_rows,sum(specialist_switch=1) as switches,
         sum(specialist_full=1) as full_rank_specialists,
         sum(specialist_eligible=1) as eligible_rank_specialists
    from main_data where baseline_eligible=1;
  select s.fyear,s.sic2,s.audfam,s.asset_share,s.n_clients
    from spec_share as s inner join spec_max as m
      on s.fyear=m.fyear and s.sic2=m.sic2 and s.asset_share=m.max_share
    where s.fyear between 1993 and 2009;
quit;

/* Preserve source-level crosschecks and minimal final model variables. */
data out.main;
  set main_data;
  label gvkey='Compustat firm identifier' fyear='Fiscal year'
        abstda='Absolute discretionary accruals (percentage points)'
        abstda_ni='ABSTDA: lagged NI in accrual support' abstda_own='ABSTDA: own-year CFO scaling'
        abstda_next='ABSTDA: forward CFO-change indicator'
        tenure_log='Log auditor tenure' tenure_raw_log='Log raw-code tenure'
        age='Log Compustat age' size='Market equity ($10 billion)'
        size2='Market equity squared' size3='Market equity cubed'
        indgrow='Industry sales ratio' grow='Firm sales ratio'
        cfo='Operating cash flow / average assets'
        specialist_full='Specialist: full SIC2 client-asset ranking'
        specialist_eligible='Specialist: eligible-firm ranking'
        aa_family='Audit Analytics corroborating auditor family'
        aa_n='Unique date-valid Audit Analytics auditor spans'
        ma_trail='Completed M and A in trailing 12 months'
        ma_fy='Completed M and A in fiscal year';
  keep gvkey cik fyear datadate fyr curcd fic au au_num audfam sic2 sich ff48
       abstda eps_full abstda_ni abstda_ib_common abstda_anchor_common abstda_own
       abstda_prev_common abstda_next tenure tenure_raw tenure_log tenure_raw_log
       age_raw age me_usdm me_local_m size size_local size2 size3 indgrow indgrow_sic2 grow cfo
       specialist_full specialist_eligible specialist_switch specialist_share specialist_clients
       aa_family aa_n ma_trail ma_acq_trail ma_tgt_trail ma_fy ma_acq_fy ma_tgt_fy model_complete
       baseline_eligible eligible_with_ma usd_support at at_lag at_lag2 at_lead
       sale sale_lag ibc ib ni oancf ppent csho prcc_f mkvalt;
run;
proc sort data=out.main; by gvkey fyear; run;
proc sql;
  select count(*) as rows,count(distinct gvkey) as firms,
         count(distinct cats(gvkey,'-',fyear)) as distinct_firm_years,
         sum(baseline_eligible=1) as baseline_eligible,
         sum(eligible_with_ma=1) as all_mna_eligible
    from out.main;
quit;
