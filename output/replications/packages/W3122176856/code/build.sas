options errorabend nodate nonumber nocenter linesize=180 pagesize=60;
%let root=%sysget(ACCTREPL_SAS_ROOT);

libname wrds "%sysget(ACCTREPL_SAS_ROOT)/tfn/worldscope" access=readonly;
libname dsref "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/reference_tables" access=readonly;
libname dspr "%sysget(ACCTREPL_SAS_ROOT)/tfn/ds_eq/pricing" access=readonly;
libname wslink "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/wsds2link" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_global" access=readonly;
libname out "data";

%macro check_input(n,label);
data _null_;
  length path $4096 bytes $80;
  path=sysget("ACCTREPL_INPUT_&n");
  if not fileexist(path) then do;
    put "ERROR: Assigned source is unavailable: &label";
    abort cancel;
  end;
  rc=filename('srcfile',path,'DISK');
  if rc ne 0 then do;
    put "ERROR: Assigned source cannot be assigned: &label";
    abort cancel;
  end;
  fid=fopen('srcfile','I');
  if fid<=0 then do;
    put "ERROR: Assigned source cannot be opened: &label";
    rc=filename('srcfile');
    abort cancel;
  end;
  bytes=finfo(fid,'File Size (bytes)');
  put "INPUT_BYTE_COUNT &label " bytes;
  rc=fclose(fid);
  rc=filename('srcfile');
run;
%mend;
%check_input(1,ws_funda_local);
%check_input(2,ws_stock_local);
%check_input(3,ws_company_local);
%check_input(4,ds2dsf_local);
%check_input(5,ds_names_local);
%check_input(6,ds2ws_link_local);
%check_input(7,comp_g_funda_local);

proc contents data=comp.g_funda varnum;
run;

/* Annual Worldscope rows, keyed by actual fiscal date and reporting currency. */
data funda0;
  set wrds.wrds_ws_funda(keep=code year_ freq seq item5350 item7536 item6006 item6008
    item6099 item7210 item1001 item1250 item1551 item1751 item2999 item3351 item3480
    item3501 item4860);
  where freq='A' and year_ between 1988 and 2008 and not missing(code) and not missing(item5350);
  length curr $8 sedol $7 isin $12;
  fye=item5350;
  fyear=year(fye);
  if fyear<1989 or fyear>2008 then delete;
  curr=upcase(strip(item6099));
  sedol=upcase(strip(item6006));
  isin=upcase(strip(item6008));
  ias_std=(item7536 in (2,23));
  dom_std=(item7536=1);
  keep code year_ freq seq fye fyear curr sedol isin ias_std dom_std item7536
       item7210 item1001 item1250 item1551 item1751 item2999 item3351 item3480
       item3501 item4860;
run;
proc sql;
  create table fundacnt as select code,fyear,count(*) as n
    from funda0 group by code,fyear;
  create table funda as select a.* from funda0 as a inner join fundacnt as b
    on a.code=b.code and a.fyear=b.fyear where b.n=1;
  select count(*) as unique_firm_years,count(distinct code) as firms,
         sum(fyear ne year_) as yearkey_mismatch,sum(missing(curr)) as missing_currency
  from funda;
quit;

data stock0;
  set wrds.wrds_ws_stock(keep=code year_ freq seq date_ item5202 item5226 item5301
                               item5476 item5491 item8021);
  where freq='A' and year_ between 1988 and 2008 and not missing(code);
  stockdt=date_; eps=item5202; eps_alt=item5226; shares=item5301;
  bvps_alt=item5476; bvps=item5491; closeheld=item8021;
  keep code year_ freq seq stockdt eps eps_alt shares bvps_alt bvps closeheld;
run;
proc sql;
  create table stockcnt as select code,year_,freq,seq,count(*) as n
    from stock0 group by code,year_,freq,seq;
  create table stock as select a.* from stock0 as a inner join stockcnt as b
    on a.code=b.code and a.year_=b.year_ and a.freq=b.freq and a.seq=b.seq
    where b.n=1;
  select count(*) as unique_stock_keys,sum(not missing(stockdt)) as dated,
         sum(not missing(shares) and shares>0) as positive_shares,
         sum(not missing(closeheld) and (closeheld<0 or closeheld>100)) as outside_percent
  from stock;
quit;

data company0;
  set wrds.wrds_ws_company(keep=code freq year_ item6026 item7021);
  where freq='C' and year_=0 and not missing(code);
  length country $80;
  country=upcase(substrn(strip(item6026),1,80));
  sic=round(item7021,1);
  if not missing(sic) and sic>0 then sic2=floor(sic/100);
  keep code country sic sic2;
run;
proc sql;
  create table compcnt as select code,count(*) as n from company0 group by code;
  create table company as select a.* from company0 as a inner join compcnt as b
    on a.code=b.code where b.n=1;
  select count(*) as current_profiles,sum(not missing(country)) as country,
         sum(not missing(sic2)) as sic2 from company;
quit;

proc sql;
  create table panel0 as
  select f.*,s.stockdt,s.eps,s.eps_alt,s.shares,s.bvps_alt,s.bvps,s.closeheld,
         c.country,c.sic,c.sic2
  from funda as f left join stock as s
    on f.code=s.code and f.year_=s.year_ and f.freq=s.freq and f.seq=s.seq
  left join company as c on f.code=c.code;

  /* The keyed annual join uses one complete fiscal year; gaps remain gaps. */
  create table panel as
  select c.*,p.curr as curr_prev,p.fye as fye_prev,p.item1250 as op_prev,
         p.item4860 as cf_prev,p.item2999 as assets_prev,p.item1001 as sales_prev,
         p.item3480 as cstock_prev,p.item3351 as liab_prev,p.item7536 as standards_prev
  from panel0 as c left join panel0 as p
    on c.code=p.code and p.fyear=c.fyear-1 and intck('month',p.fye,c.fye)=12;

  /* First IAS use follows an observed domestic-standard year. */
  create table adopt0 as
  select c.code,c.fyear as adopt_year
  from panel as c
  inner join panel as p on c.code=p.code and p.fyear=c.fyear-1
    and intck('month',p.fye,c.fye)=12 and p.dom_std=1
  where c.fyear between 1994 and 2003 and c.ias_std=1
    and not exists (select 1 from panel as e
                    where e.code=c.code and e.fyear between 1990 and c.fyear-1 and e.ias_std=1);
  create table adopters as
  select code,min(adopt_year) as adopt_year from adopt0 group by code;
  /* Persistence is a separately reported sensitivity. The IAS adopter cohort
     remains 1994-2003; its t+1 row classifies persistence, not cohort membership. */
  create table adopt_single0 as
  select c.code,c.fyear as adopt_year
  from panel as c inner join panel as p on c.code=p.code and p.fyear=c.fyear-1
    and intck('month',p.fye,c.fye)=12 and p.dom_std=1
  inner join panel as n on c.code=n.code and n.fyear=c.fyear+1
    and intck('month',c.fye,n.fye)=12 and n.ias_std=1
  where c.fyear between 1994 and 2003 and c.ias_std=1
    and not exists (select 1 from panel as e
                    where e.code=c.code and e.fyear between 1990 and c.fyear-1 and e.ias_std=1);
  create table adopters_single as
  select code,min(adopt_year) as adopt_year from adopt_single0 group by code;
  create table nonias as
  select code from panel where fyear between 1990 and 2003
  group by code having sum(ias_std)=0 and sum(dom_std)>0;
  create table case0 as
  select a.code as adop_code,b.adopt_year,a.country,a.sic2,a.item7210 as cap_case
  from panel as a inner join adopters as b
    on a.code=b.code and a.fyear=b.adopt_year
  where not missing(a.country) and not missing(a.sic2) and a.item7210>0;
  create table case0_single as
  select a.code as adop_code,b.adopt_year,a.country,a.sic2,a.item7210 as cap_case
  from panel as a inner join adopters_single as b
    on a.code=b.code and a.fyear=b.adopt_year
  where not missing(a.country) and not missing(a.sic2) and a.item7210>0;
  /* Eligible industries contain an IAS adopter. The paper then matches by
     country and equity value; it does not require the control's SIC2 to equal
     that particular adopter's SIC2. */
  create table eligible_industry as
  select distinct a.sic2
  from adopters as d inner join panel as a
    on d.code=a.code and d.adopt_year=a.fyear
  where not missing(a.sic2);

  /* A control's year-end value is taken in the adoption year when available,
     otherwise the closest available annual value within two years. */
  create table capcand0 as
  select c.adop_code,c.adopt_year,c.country,c.sic2,c.cap_case,
         n.code as ctrl_code,n.fyear as ctrl_cap_year,n.item7210 as cap_ctrl,
         abs(n.fyear-c.adopt_year) as cap_year_distance
  from case0 as c inner join nonias as z on 1=1
  inner join panel as n on n.code=z.code and n.country=c.country
  inner join eligible_industry as h on h.sic2=n.sic2
  where n.fyear between c.adopt_year-2 and c.adopt_year+2 and n.fyear<=2004
    and n.item7210>0
    and n.code ne c.adop_code;

  /* Retain the old exact-SIC2 candidate pool as a diagnostic sensitivity. */
  create table capcand0_sic2 as
  select c.adop_code,c.adopt_year,c.country,c.sic2,c.cap_case,
         n.code as ctrl_code,n.fyear as ctrl_cap_year,n.item7210 as cap_ctrl,
         abs(n.fyear-c.adopt_year) as cap_year_distance
  from case0 as c inner join nonias as z on 1=1
  inner join panel as n on n.code=z.code and n.country=c.country and n.sic2=c.sic2
  where n.fyear between c.adopt_year-2 and c.adopt_year+2 and n.fyear<=2004
    and n.item7210>0
    and n.code ne c.adop_code;
quit;
proc sql;
  select count(*) as first_ias_adopters,
         sum(adopt_year=2003) as first_ias_adopters_2003
  from adopters;
  select count(*) as persistence_adopters,
         sum(adopt_year=2003) as persistence_adopters_2003
  from adopters_single;
  select count(distinct adop_code) as first_ias_size_eligible,
         sum(adopt_year=2003) as first_ias_size_eligible_2003
  from case0;
  select count(distinct adop_code) as persistence_size_eligible,
         sum(adopt_year=2003) as persistence_size_eligible_2003
  from case0_single;
quit;
proc sort data=capcand0 out=capcand1;
  by adop_code ctrl_code cap_year_distance ctrl_cap_year;
run;
data capcand;
  set capcand1;
  by adop_code ctrl_code;
  if first.ctrl_code;
  size_distance=abs(cap_case-cap_ctrl);
run;
proc sort data=capcand out=caporder;
  by adopt_year adop_code size_distance ctrl_code;
run;
proc sort data=capcand out=reuse_fallback_order;
  by adop_code size_distance ctrl_code;
run;
data reuse_fallback;
  set reuse_fallback_order;
  by adop_code;
  if first.adop_code;
run;

/* Greedy without-replacement assignment in adoption-year and code order. */
data pairs0;
  if 0 then set caporder;
  if _n_=1 then do;
    declare hash used();
    used.defineKey('ctrl_code');
    used.defineDone();
  end;
  set caporder;
  by adopt_year adop_code;
  retain chosen;
  if first.adop_code then chosen=0;
  if chosen=0 then do;
    rc=used.check();
    if rc ne 0 then do;
      rc=used.add(); chosen=1; output;
    end;
  end;
  keep adop_code ctrl_code adopt_year country sic2 cap_case cap_ctrl
       ctrl_cap_year cap_year_distance size_distance;
run;
data pairs;
  set pairs0;
  pair_id=_n_;
run;

proc sort data=capcand0_sic2 out=capcand1_sic2;
  by adop_code ctrl_code cap_year_distance ctrl_cap_year;
run;
data capcand_sic2;
  set capcand1_sic2;
  by adop_code ctrl_code;
  if first.ctrl_code;
  size_distance=abs(cap_case-cap_ctrl);
run;
proc sort data=capcand_sic2 out=caporder_sic2;
  by adopt_year adop_code size_distance ctrl_code;
run;
data pairs_sic2;
  if 0 then set caporder_sic2;
  if _n_=1 then do;
    declare hash used();
    used.defineKey('ctrl_code');
    used.defineDone();
  end;
  set caporder_sic2;
  by adopt_year adop_code;
  retain chosen;
  if first.adop_code then chosen=0;
  if chosen=0 then do;
    rc=used.check();
    if rc ne 0 then do;
      rc=used.add(); chosen=1; output;
    end;
  end;
run;

/* Note 10 sensitivity pairs: reuse with exact-year value, and exact-year
   value without reuse. The combined note-10 variant is the reuse sample. */
proc sql;
  create table capexact as
  select c.adop_code,c.adopt_year,c.country,c.sic2,c.cap_case,
         n.code as ctrl_code,n.fyear as ctrl_cap_year,n.item7210 as cap_ctrl,
         abs(c.cap_case-n.item7210) as size_distance
  from case0 as c inner join nonias as z on 1=1
  inner join panel as n on n.code=z.code and n.country=c.country
  inner join eligible_industry as h on h.sic2=n.sic2
    and n.fyear=c.adopt_year and n.item7210>0;
quit;
proc sort data=capexact out=exact_reuse;
  by adop_code size_distance ctrl_code;
run;
data exact_reuse;
  set exact_reuse;
  by adop_code;
  if first.adop_code;
run;
proc sort data=capexact out=exact_order;
  by adopt_year adop_code size_distance ctrl_code;
run;
data exact_noreuse;
  if 0 then set exact_order;
  if _n_=1 then do;
    declare hash used(); used.defineKey('ctrl_code'); used.defineDone();
  end;
  set exact_order;
  by adopt_year adop_code;
  retain chosen;
  if first.adop_code then chosen=0;
  if chosen=0 then do;
    rc=used.check();
    if rc ne 0 then do; rc=used.add(); chosen=1; output; end;
  end;
  keep adop_code ctrl_code adopt_year country sic2 cap_case cap_ctrl ctrl_cap_year size_distance;
run;
proc sql;
  select count(*) as baseline_pairs from pairs;
  select count(*) as exact_sic2_pairs from pairs_sic2;
  select count(*) as reuse_fallback_pairs from reuse_fallback;
  select count(*) as reuse_exact_pairs from exact_reuse;
  select count(*) as exact_noreuse_pairs from exact_noreuse;
  select count(distinct adop_code) as eligible_adopters from case0;
quit;

/* Historical auditor match: exact ISIN/SEDOL and fiscal month. */
data cg0;
  set comp.g_funda(keep=gvkey indfmt datafmt consol datadate fyear isin sedol au);
  where year(datadate) between 1989 and 2008 and indfmt in ('INDL','FS')
    and datafmt='HIST_STD' and consol='C' and not missing(gvkey) and not missing(au);
  fiscal=intnx('month',datadate,0,'end');
  au_code=input(strip(au),?? best32.);
  keep gvkey fiscal isin sedol au au_code;
run;
/* Keep common pre- and post-adoption pair-years for the source-defined cutoff pool. */
proc sql;
  create table pairyear0 as
  select p.pair_id,p.adop_code,p.ctrl_code,p.adopt_year,1 as ias,a.*
  from pairs as p inner join panel as a on a.code=p.adop_code
  inner join panel as b on b.code=p.ctrl_code and b.fyear=a.fyear
  where a.fyear between 1990 and 2008
  union all
  select p.pair_id,p.adop_code,p.ctrl_code,p.adopt_year,0 as ias,b.*
  from pairs as p inner join panel as a on a.code=p.adop_code
  inner join panel as b on b.code=p.ctrl_code and b.fyear=a.fyear
  where b.fyear between 1990 and 2008;
quit;

/* Limit the historical auditor lookup to matched common-year rows. */
proc sql;
  create table au_isin as
  select distinct p.code,p.fyear,g.gvkey,g.au,g.au_code
  from pairyear0 as p inner join cg0 as g
    on intnx('month',p.fye,0,'end')=g.fiscal and p.isin=g.isin and lengthn(p.isin)=12;
  create table au_sedol as
  select distinct p.code,p.fyear,g.gvkey,g.au,g.au_code
  from pairyear0 as p inner join cg0 as g
    on intnx('month',p.fye,0,'end')=g.fiscal and p.sedol=g.sedol and lengthn(p.sedol)=7;
  create table aucand as select * from au_isin union all select * from au_sedol;
  create table aucnt as
  select code,fyear,count(distinct gvkey) as n_gvkey,count(distinct au) as n_au,
         min(au_code) as au_code
  from aucand group by code,fyear;
  create table audmap as
  select code,fyear,
    case when au_code in (1,3,4,6,8,10,11,12,13,14,15,16) then 1
         when au_code in (2,5,7,9,17) then 0 else . end as aud
  from aucnt where n_gvkey=1 and n_au=1;
quit;

proc sort data=pairyear0; by code fyear; run;
proc sort data=audmap; by code fyear; run;
data pairyear;
  merge pairyear0(in=a) audmap;
  by code fyear;
  if a;
  strict_match=(ias=1 and ias_std=1) or (ias=0 and dom_std=1);
  if ias=1 then do;
    ias_reversal=(dom_std=1);
    ias_unknown=missing(item7536);
    ias_other=(not ias_std and not dom_std and not missing(item7536));
  end;
  if ias=0 then nias_non_domestic=(dom_std ne 1);
  if item2999>0 and not missing(item1250) and not missing(op_prev)
     and assets_prev>0 and not missing(curr) and curr=curr_prev then
       am=item1250/item2999-op_prev/assets_prev;
  if item2999>0 and not missing(item4860) and not missing(cf_prev)
     and assets_prev>0 and not missing(curr) and curr=curr_prev then
       acf=item4860/item2999-cf_prev/assets_prev;
  if item2999>0 and not missing(item4860) then cf=item4860/item2999;
  if item2999>0 and not missing(item1250) and not missing(item4860) then
       acc=(item1250-item4860)/item2999;
  if item2999>0 and not missing(item1250) then ni_ta=item1250/item2999;
  if not missing(ni_ta) then do;
    spos=(ni_ta>=0 and ni_ta<=.01);
    lneg=(ni_ta<-.20);
  end;
  if item7210>0 then size=log(item7210/1000000);
  if not missing(item1001) and sales_prev>0 and curr=curr_prev then
       growth=(item1001-sales_prev)/sales_prev;
  if not missing(item3480) and cstock_prev>0 and curr=curr_prev then
       eissue=(item3480-cstock_prev)/cstock_prev;
  if item2999>0 and not missing(item3351) and item3501>0 then lev=item3351/item3501;
  if not missing(item3351) and liab_prev>0 and curr=curr_prev then
       dissue=(item3351-liab_prev)/liab_prev;
  if item2999>0 and not missing(item1001) then turn=item1001/item2999;
  close=closeheld;
  post=(fyear>=adopt_year);
run;

proc sql;
  create table pairstd as
  select pair_id,fyear,min(strict_match) as strict_pair,max(post) as post,
         sum(ias=1) as adopter_rows,sum(ias=0) as control_rows
  from pairyear group by pair_id,fyear;
  select sum(ias=1 and post=1) as assigned_ias_post,
         sum(ias=1 and post=1 and ias_std=1) as current_ias_post,
         sum(ias=1 and post=1 and ias_reversal=1) as ias_domestic_reversals,
         sum(ias=1 and post=1 and ias_unknown=1) as ias_unknown_post,
         sum(ias=1 and post=1 and ias_other=1) as ias_other_post,
         sum(ias=0 and post=1) as assigned_nias_post,
         sum(ias=0 and post=1 and dom_std=1) as current_nias_post,
         sum(ias=0 and post=1 and nias_non_domestic=1) as nias_non_domestic_post
  from pairyear;
  select sum(post=1 and strict_pair=1) as strict_pair_years
  from pairstd;
quit;
proc sort data=pairyear; by pair_id fyear; run;
proc sort data=pairstd; by pair_id fyear; run;
data pairyear;
  merge pairyear(in=a) pairstd;
  by pair_id fyear;
  if a;
run;

/* Added-year support and current annual standards within the fixed matched pairs. */
proc sql;
  select fyear,count(distinct pair_id) as common_pairs,
         sum(ias=1) as adopter_rows,sum(ias=0) as control_rows,
         sum(ias=1 and ias_std=1) as adopter_ias,
         sum(ias=1 and dom_std=1) as adopter_domestic,
         sum(ias=1 and missing(item7536)) as adopter_unknown,
         sum(ias=1 and not missing(item7536) and not ias_std and not dom_std) as adopter_other,
         sum(ias=0 and dom_std=1) as control_domestic,
         sum(ias=0 and ias_std=1) as control_ias,
         sum(ias=0 and missing(item7536)) as control_unknown,
         sum(ias=0 and not missing(item7536) and not ias_std and not dom_std) as control_other
  from pairyear where fyear between 2004 and 2008 group by fyear;
quit;
data control_status;
  set pairyear(keep=pair_id code fyear ias ias_std dom_std item7536
    where=(ias=0 and fyear between 2003 and 2008));
  by pair_id fyear;
  retain seen_ias 0;
  if first.pair_id then seen_ias=0;
  returned_domestic=0;
  if fyear>=2004 then do;
    if seen_ias=1 and dom_std=1 then returned_domestic=1;
    if dom_std=1 then seen_ias=0;
    else if ias_std=1 then seen_ias=1;
  end;
run;
proc sql;
  select fyear,count(*) as common_controls,
         sum(dom_std=1) as domestic_rows,sum(ias_std=1) as ias_rows,
         sum(missing(item7536)) as unknown_rows,
         sum(not missing(item7536) and not ias_std and not dom_std) as other_rows,
         sum(returned_domestic=1) as returned_to_domestic
  from control_status where fyear between 2004 and 2008 group by fyear;
quit;

/* Candidate company identity comes from unique historical InfoCode associations.
   All price selection below uses the actual daily quote and active link dates. */
data names0;
  set dsref.wrds_ds_names(keep=infocode dscmpycode region isprimqt startdate enddate
                                security_delistdate primexchmnem primisocurrcode isin);
  if not missing(infocode) and not missing(dscmpycode);
  keep infocode dscmpycode region isprimqt startdate enddate security_delistdate
       primexchmnem primisocurrcode isin;
run;
proc sql;
  create table namecnt as
  select infocode,count(distinct dscmpycode) as n from names0 group by infocode;
  create table idmap as
  select distinct a.infocode,a.dscmpycode
  from names0 as a inner join namecnt as b on a.infocode=b.infocode where b.n=1;

  create table direct_link as
  select distinct y.code,y.fyear,y.fye,l.infocode,l.startdate,l.enddate
  from pairyear as y inner join wslink.ds2ws_linktable as l
    on y.code=l.code and l.coderank=1 and l.inforank=1
   and (missing(l.startdate) or l.startdate<=y.fye)
   and (missing(l.enddate) or l.enddate>=y.fye);
  create table primary_company as
  select a.code,a.fyear,min(b.dscmpycode) as dscmpycode,
         count(distinct b.dscmpycode) as company_count
  from direct_link as a inner join idmap as b on a.infocode=b.infocode
  group by a.code,a.fyear;

  create table qtargets as
  select code,fyear,fye,'FYE' as qkind length=8,fye as target from pairyear
  union all select code,fyear,fye,'P6' as qkind length=8,intnx('month',fye,6,'same') as target from pairyear
  union all select code,fyear,fye,'P0' as qkind length=8,intnx('month',fye,-12,'same') as target from pairyear
  union all select code,fyear,fye,'PM9' as qkind length=8,intnx('month',fye,-9,'same') as target from pairyear
  union all select code,fyear,fye,'PP3' as qkind length=8,intnx('month',fye,3,'same') as target from pairyear;

  /* A target link can start or end inside the quote window; the actual quote
     date is checked again after daily observations are read. */
  create table target_links as
  select distinct t.code,t.fyear,t.fye,t.qkind,t.target,l.infocode,l.startdate,l.enddate,
         l.primisocurrcode
  from qtargets as t inner join wslink.ds2ws_linktable as l
    on t.code=l.code and l.coderank=1 and l.inforank=1
   and (missing(l.startdate) or l.startdate<=t.target)
   and (missing(l.enddate) or l.enddate>=t.target-14);

  create table info_keep as
  select distinct infocode from target_links
  union
  select distinct m.infocode
  from primary_company as p inner join idmap as a on p.dscmpycode=a.dscmpycode
    inner join idmap as m on a.dscmpycode=m.dscmpycode
  where p.company_count=1;
  select min(target-14),max(target) into :mindate,:maxdate from qtargets;
  select distinct strip(put(infocode,best18.)) into :infolist separated by ','
  from info_keep where not missing(infocode);
quit;

/* The daily source has an InfoCode index; scan only assigned security IDs and
   the candidate target-date range. */
data dsmini;
  set dspr.wrds_ds2dsf(keep=infocode dscode region isprimqt marketdate close adjclose
                             adjtype cumadjfactor ri currency exchintcode numshrs volume
                       where=(infocode in (&infolist) and marketdate between &mindate and &maxdate)
                       idxname=InfoCode);
  if not missing(marketdate);
run;

/* Price observations are effective only when the Worldscope link covers the
   actual MarketDate. Dated names are not used to extend a price-link interval. */
proc sql;
  create table qcand0 as
  select t.code,t.fyear,t.fye,t.qkind,t.target,t.infocode,t.primisocurrcode,
         d.marketdate,d.close,d.adjclose,d.adjtype,d.cumadjfactor,d.ri,d.currency,
         d.exchintcode,d.isprimqt,d.numshrs,
         (t.target-d.marketdate) as days_before
  from target_links as t inner join dsmini as d
    on t.infocode=d.infocode and d.marketdate<=t.target and d.marketdate>=t.target-14
   and (missing(t.startdate) or t.startdate<=d.marketdate)
   and (missing(t.enddate) or d.marketdate<=t.enddate)
  where d.close>0 and d.isprimqt=1
    and (strip(d.currency)=strip(t.primisocurrcode)
      or (strip(t.primisocurrcode)='GBP' and strip(d.currency) in ('GBp','GBX'))
      or (strip(t.primisocurrcode)='ZAR' and strip(d.currency)='ZAc'));

  create table qdaycnt as
  select code,fyear,qkind,marketdate,count(*) as nrows,count(distinct infocode) as ninfo
  from qcand0 group by code,fyear,qkind,marketdate;
  create table qcand as
  select a.* from qcand0 as a inner join qdaycnt as b
    on a.code=b.code and a.fyear=b.fyear and a.qkind=b.qkind
   and a.marketdate=b.marketdate where b.ninfo=1 and b.nrows=1;
quit;
proc sort data=qcand out=qcand_s;
  by code fyear qkind descending marketdate infocode;
run;
data qbest;
  set qcand_s;
  by code fyear qkind;
  if first.qkind;
run;

/* Observable fiscal-month exchange coverage. US exchange codes are checked
   against dated quotes; OTC code 147 is not counted as an exchange. */
proc sql;
  create table venue0 as
  select y.code,y.fyear,d.region,d.exchintcode,d.infocode,
         max(case when d.region='US' and d.exchintcode in (12,135,145,244) then 1 else 0 end) as us_exchange
  from pairyear as y inner join primary_company as p
    on y.code=p.code and y.fyear=p.fyear and p.company_count=1
  inner join idmap as x on p.dscmpycode=x.dscmpycode
  inner join dsmini as d on d.infocode=x.infocode
    and year(d.marketdate)=year(y.fye) and month(d.marketdate)=month(y.fye)
  where d.close>0 and not missing(d.exchintcode)
  group by y.code,y.fyear,d.region,d.exchintcode,d.infocode;

  create table venues as
  select code,fyear,count(distinct infocode) as numsec,
         count(distinct cats(region,':',put(exchintcode,best12.))) as numex,
         max(us_exchange) as anyus
  from venue0 group by code,fyear;

  create table origin0 as
  select y.code,y.fyear,max(case when d.region='US' and d.exchintcode in (12,135,145,244)
                                then 1 else 0 end) as mainus
  from pairyear as y inner join direct_link as l
    on y.code=l.code and y.fyear=l.fyear
  inner join dsmini as d on d.infocode=l.infocode
    and year(d.marketdate)=year(y.fye) and month(d.marketdate)=month(y.fye)
   and (missing(l.startdate) or l.startdate<=d.marketdate)
   and (missing(l.enddate) or d.marketdate<=l.enddate)
  where d.close>0 and d.isprimqt=1 group by y.code,y.fyear;
quit;
proc sort data=venues; by code fyear; run;
proc sort data=origin0; by code fyear; run;
data listing;
  merge venues(in=v) origin0;
  by code fyear;
  if v;
  if not missing(anyus) and not missing(mainus) then xlist=(anyus=1 and mainus=0);
run;

proc sql;
  create table qwide as
  select code,fyear,
    max(case when qkind='FYE' then marketdate else . end) as qfye,
    max(case when qkind='FYE' then infocode else . end) as idfye,
    max(case when qkind='FYE' then close else . end) as cfye,
    max(case when qkind='FYE' then numshrs else . end) as ds_shares_fye,
    max(case when qkind='FYE' then adjtype else . end) as typefye,
    max(case when qkind='FYE' then cumadjfactor else . end) as facfye,
    max(case when qkind='FYE' then currency else ' ' end) as curfye length=3,
    max(case when qkind='P6' then marketdate else . end) as q6,
    max(case when qkind='P6' then infocode else . end) as id6,
    max(case when qkind='P6' then close else . end) as close6,
    max(case when qkind='P6' then adjclose else . end) as adj6,
    max(case when qkind='P6' then numshrs else . end) as ds_shares6,
    max(case when qkind='P6' then adjtype else . end) as type6,
    max(case when qkind='P6' then cumadjfactor else . end) as fac6,
    max(case when qkind='P6' then currency else ' ' end) as cur6 length=3,
    max(case when qkind='P0' then marketdate else . end) as q0,
    max(case when qkind='P0' then infocode else . end) as id0,
    max(case when qkind='P0' then close else . end) as close0,
    max(case when qkind='P0' then adjtype else . end) as type0,
    max(case when qkind='P0' then cumadjfactor else . end) as fac0,
    max(case when qkind='P0' then currency else ' ' end) as cur0 length=3,
    max(case when qkind='PM9' then marketdate else . end) as qm9,
    max(case when qkind='PM9' then infocode else . end) as idm9,
    max(case when qkind='PM9' then ri else . end) as rim9,
    max(case when qkind='PP3' then marketdate else . end) as qp3,
    max(case when qkind='PP3' then infocode else . end) as idp3,
    max(case when qkind='PP3' then ri else . end) as rip3
  from qbest group by code,fyear;
quit;
proc sort data=pairyear; by code fyear; run;
proc sort data=qwide; by code fyear; run;
proc sort data=listing; by code fyear; run;
data quoted;
  merge pairyear(in=a) qwide listing;
  by code fyear;
  if a;
  length quote_currency $3;
  quote_currency=strip(curr);
  if not missing(cur6) and cur6=quote_currency then currency_ok=1;
  else if quote_currency='GBP' and cur6 in ('GBp','GBX') then currency_ok=1;
  else if quote_currency='ZAR' and cur6='ZAc' then currency_ok=1;
  else currency_ok=0;
  price_scale=1;
  if quote_currency='GBP' and cur6 in ('GBp','GBX') then price_scale=.01;
  if quote_currency='ZAR' and cur6='ZAc' then price_scale=.01;
  if currency_ok and close6>0 then price6=close6*price_scale;
  if curfye=curr or (curr='GBP' and curfye in ('GBp','GBX'))
       or (curr='ZAR' and curfye='ZAc') then currency_fye_ok=1;
  if currency_fye_ok=1 and not missing(item3501) and ds_shares_fye>0 then
       bveps_fye=item3501/ds_shares_fye;
  if currency_fye_ok=1 and not missing(item1751) and ds_shares_fye>0 then
       nips_fye=item1751/ds_shares_fye;
  if typefye=2 and type6=2 and facfye>0 and fac6>0 and idfye=id6 then
       adj_ratio6=facfye/fac6;
  if not missing(adj_ratio6) and not missing(bveps_fye) and not missing(nips_fye) then do;
       bveps=bveps_fye*adj_ratio6;
       nips=nips_fye*adj_ratio6;
       bveps_vendor=bvps*adj_ratio6;
       nips_vendor=eps*adj_ratio6;
  end;
  if typefye=2 and type6=2 and facfye>0 and fac6>0 and facfye=fac6 and idfye=id6 then do;
       bveps_stable=bveps_fye;
       nips_stable=nips_fye;
  end;
  if ds_shares_fye>0 and ds_shares6>0 and not missing(bveps_fye) and not missing(nips_fye) then do;
       shares_ratio=ds_shares_fye/ds_shares6;
       if not missing(adj_ratio6) and abs(log(adj_ratio6/shares_ratio))<=.02 then do;
          share_confirm6=1;
          bveps_share=bveps_fye*shares_ratio;
          nips_share=nips_fye*shares_ratio;
       end;
  end;
  if not missing(ds_shares_fye) and not missing(shares) and facfye>0 then do;
       ws_to_ds=shares*facfye/ds_shares_fye;
       share_confirm=(abs(ws_to_ds-1)<=.02);
  end;
  if not missing(cur0) and (cur0=quote_currency or
        (quote_currency='GBP' and cur0 in ('GBp','GBX')) or
        (quote_currency='ZAR' and cur0='ZAc')) then currency0_ok=1;
  if quote_currency='GBP' and cur0 in ('GBp','GBX') then scale0=.01; else scale0=1;
  if quote_currency='ZAR' and cur0='ZAc' then scale0=.01;
  if typefye=2 and type0=2 and facfye>0 and fac0>0 and idfye=id0 then do;
       price0_basis=close0*scale0*(fac0/facfye);
       if currency0_ok and close0>0 and not missing(nips_fye) then
            ni_p_derived=nips_fye/price0_basis;
       if currency0_ok and close0>0 and facfye=fac0 and not missing(nips_fye) then
            ni_p_stable=nips_fye/(close0*scale0);
  end;
  if idm9=idp3 and rim9>0 and rip3>0 then do;
       return_rel=rip3/rim9;
       if return_rel>0 then ret=log(return_rel);
  end;
  if return_rel>=1 then good=1;
  else if return_rel>0 and return_rel<1 then bad=1;
  if not missing(ni_p_derived) and not missing(ret) then do;
       if good=1 then nip_good=ni_p_derived;
       if bad=1 then nip_bad=ni_p_derived;
  end;
  ni_p=ni_p_derived;
run;

/* Winsorize continuous variables at pooled 5th/95th percentiles over strict
   matched post-adoption firm-years, before Stata applies model-specific pairs. */
proc means data=quoted(where=(post=1 and strict_pair=1)) noprint;
  var am acf cf acc ni_ta size growth eissue lev dissue turn close numex
      price6 bveps nips bveps_stable nips_stable ni_p ni_p_stable ret;
  output out=wcut
    p5=am_p5 acf_p5 cf_p5 acc_p5 ni_ta_p5 size_p5 growth_p5 eissue_p5 lev_p5 dissue_p5 turn_p5 close_p5 numex_p5 price6_p5 bveps_p5 nips_p5 bvestab_p5 nipstab_p5 ni_p_p5 nipstabpi_p5 ret_p5
    p95=am_p95 acf_p95 cf_p95 acc_p95 ni_ta_p95 size_p95 growth_p95 eissue_p95 lev_p95 dissue_p95 turn_p95 close_p95 numex_p95 price6_p95 bveps_p95 nips_p95 bvestab_p95 nipstab_p95 ni_p_p95 nipstabpi_p95 ret_p95;
run;
data winsor;
  if _n_=1 then set wcut;
  set quoted;
  am_raw=am; acf_raw=acf; cf_raw=cf; acc_raw=acc; ni_ta_raw=ni_ta;
  size_raw=size; growth_raw=growth; eissue_raw=eissue; lev_raw=lev;
  dissue_raw=dissue; turn_raw=turn; close_raw=close; numex_raw=numex;
  price6_raw=price6; bveps_raw=bveps; nips_raw=nips;
  bveps_stable_raw=bveps_stable; nips_stable_raw=nips_stable;
  ni_p_raw=ni_p; ni_p_stable_raw=ni_p_stable; ret_raw=ret;
  if not missing(am) then am=min(max(am,am_p5),am_p95);
  if not missing(acf) then acf=min(max(acf,acf_p5),acf_p95);
  if not missing(cf) then cf=min(max(cf,cf_p5),cf_p95);
  if not missing(acc) then acc=min(max(acc,acc_p5),acc_p95);
  if not missing(ni_ta) then ni_ta=min(max(ni_ta,ni_ta_p5),ni_ta_p95);
  if not missing(size) then size=min(max(size,size_p5),size_p95);
  if not missing(growth) then growth=min(max(growth,growth_p5),growth_p95);
  if not missing(eissue) then eissue=min(max(eissue,eissue_p5),eissue_p95);
  if not missing(lev) then lev=min(max(lev,lev_p5),lev_p95);
  if not missing(dissue) then dissue=min(max(dissue,dissue_p5),dissue_p95);
  if not missing(turn) then turn=min(max(turn,turn_p5),turn_p95);
  if not missing(close) then close=min(max(close,close_p5),close_p95);
  if not missing(numex) then numex=min(max(numex,numex_p5),numex_p95);
  if not missing(price6) then price6=min(max(price6,price6_p5),price6_p95);
  if not missing(bveps) then bveps=min(max(bveps,bveps_p5),bveps_p95);
  if not missing(nips) then nips=min(max(nips,nips_p5),nips_p95);
  if not missing(bveps_stable) then bveps_stable=min(max(bveps_stable,bvestab_p5),bvestab_p95);
  if not missing(nips_stable) then nips_stable=min(max(nips_stable,nipstab_p5),nipstab_p95);
  if not missing(ni_p) then ni_p=min(max(ni_p,ni_p_p5),ni_p_p95);
  if not missing(ni_p_stable) then ni_p_stable=min(max(ni_p_stable,nipstabpi_p5),nipstabpi_p95);
  if not missing(ret) then ret=min(max(ret,ret_p5),ret_p95);
run;

/* Aggregated sample, currency, date, share-basis and attrition checks. */
proc sql;
  select count(*) as pair_year_rows,count(distinct code) as matched_firms,
         sum(ias=1) as ias_rows,sum(ias=0) as nias_rows,
         sum(not missing(am)) as am_available,sum(not missing(acf)) as acf_available,
         sum(not missing(cf)) as cf_available,sum(not missing(acc)) as acc_available
  from quoted;
  select ias,count(*) as n,sum(not missing(aud)) as audit_available,
         sum(not missing(close)) as close_available,sum(not missing(numex)) as venue_available,
         sum(not missing(xlist)) as xlist_available,sum(not missing(price6)) as p6_available,
         sum(not missing(nips)) as nips_available,sum(not missing(ni_p_derived)) as nip_available,
         sum(not missing(ret)) as return_available,sum(share_confirm=1) as share_confirmed
  from quoted group by ias;
  select count(*) as price_rows,
         sum(typefye=2 and type6=2 and facfye>0 and fac6>0) as adjfactor_pairs,
         sum(not missing(stockdt) and year(stockdt)=fyear and month(stockdt)=month(fye)) as stock_month_aligned,
         sum(not missing(stockdt)) as stock_date_observed,
         sum(currency_ok=1) as price_currency_match
  from quoted;
  select count(*) as winsor_rows,
         sum(am ne am_raw) as am_clipped,sum(acf ne acf_raw) as acf_clipped,
         sum(price6 ne price6_raw) as p6_clipped,sum(ret ne ret_raw) as return_clipped
  from winsor;
quit;

data out.ias_postadoption(label='Matched common-year IAS and NIAS firm years');
  set winsor;
  label am='Change in operating income scaled by assets'
        acf='Change in operating cash flow scaled by assets'
        cf='Operating cash flow scaled by assets'
        acc='Operating income less operating cash flow scaled by assets'
        ni_ta='Operating income scaled by current assets'
        spos='Small positive operating income indicator'
        lneg='Large negative operating income indicator'
        size='Natural log of USD market capitalization in millions'
        growth='Sales growth as a decimal ratio'
        eissue='Common stock increase as a decimal ratio'
        lev='Liabilities divided by common equity'
        dissue='Change in liabilities as a decimal ratio'
        turn='Sales divided by assets'
        close='Closely held shares percent'
        bveps='Book value per share on adjusted price basis'
        nips='Net income per share on adjusted price basis'
        bveps_stable='Book value per share stable factor'
        nips_stable='Net income per share stable factor'
        bveps_share='Book value per share share-confirmed factor'
        nips_share='Net income per share share-confirmed factor'
        ni_p='Net income per share divided by beginning-year price'
        return_rel='Dividend and split adjusted price relative'
        ret='Log dividend and split adjusted price relative'
        good='Adjusted price relative at least one'
        bad='Adjusted price relative between zero and one';
run;
proc sort data=out.ias_postadoption out=keycheck;
  by code fyear;
run;
data _null_;
  set keycheck;
  by code fyear;
  if not (first.fyear and last.fyear) then do;
    put 'ERROR: Duplicate code by fyear in final sample.';
    abort cancel;
  end;
run;
proc sql;
  select count(*) as final_rows,count(distinct code) as firms,
         sum(ias=1) as ias_rows,sum(ias=0) as nias_rows
  from out.ias_postadoption;
quit;
