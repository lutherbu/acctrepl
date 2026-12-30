options errorabend linesize=200 nodate nonumber compress=yes;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname aa "%sysget(ACCTREPL_SAS_ROOT)/audit/audit_comp" access=readonly;
libname cl "%sysget(ACCTREPL_SAS_ROOT)/audit/corp_legal" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname co "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na/company" access=readonly;
libname seg "%sysget(ACCTREPL_SAS_ROOT)/comp/d_seghist" access=readonly;
libname sec "%sysget(ACCTREPL_SAS_ROOT)/sec/common" access=readonly;
libname si "%sysget(ACCTREPL_SAS_ROOT)/sec/premium/itemized" access=readonly;
libname ni "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ni" access=readonly;
libname ma "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ma" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crspstk "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname data "data";
libname att "data/attrition";

/* ---- 1. Compustat annual panel, USD ------------------------------------ */
data funda0;
  set comp.funda(keep=gvkey cik datadate fyear indfmt consol popsrc datafmt curcd sich at sale act lct che invt rect dlc dltt
      ppegt ceq mkvalt prcc_f csho oancf oiadp ib emp auop
      where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and 1993<=fyear<=2018));
  if curcd='USD';
  compcik=input(strip(cik),?? best32.);
  drop indfmt consol popsrc datafmt cik;
run;
proc sort data=funda0; by gvkey fyear datadate; run;
data p0; set funda0; by gvkey fyear; if last.fyear; run;
data co0;
  set co.company(keep=gvkey sic);
  comp_sic=input(strip(sic),?? best32.); drop sic;
run;
proc sort data=co0 nodupkey; by gvkey; run;
data p0;
  merge p0(in=a) co0; by gvkey; if a;
  sic4=sich; if missing(sic4) then sic4=comp_sic;
  if sic4>0 then sic2=floor(sic4/100);
run;
/* one-year and two-year lags and the lead, valid only near the anniversary */
%let lagv=at sale act lct che invt rect dlc oancf ib emp;
proc sql;
  create table p1 as select a.*,
    b.at as l_at, b.sale as l_sale, b.act as l_act, b.lct as l_lct, b.che as l_che, b.invt as l_invt, b.rect as l_rect,
    b.dlc as l_dlc, b.oancf as l_oancf, b.ib as l_ib, b.emp as l_emp, b.datadate as l_date,
    f.oancf as f_oancf
  from p0 as a
  left join p0 as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1 and abs(b.datadate-intnx('year',a.datadate,-1,'same'))<=31
  left join p0 as f on a.gvkey=f.gvkey and f.fyear=a.fyear+1 and abs(f.datadate-intnx('year',a.datadate,1,'same'))<=31;
  create table p2 as select a.*, b.at as l2_at, b.rect as l2_rect, b.invt as l2_invt, b.ib as l2_ib
  from p1 as a left join p1 as m on a.gvkey=m.gvkey and m.fyear=a.fyear-1 and a.l_date=m.datadate
  left join p0 as b on m.gvkey=b.gvkey and b.fyear=m.fyear-1 and b.datadate=m.l_date;
quit;
proc sql; select 'panel rows' as k, count(*) as n, count(distinct catx('|',gvkey,put(fyear,4.))) as keys from p2; quit;

/* ---- 2. Accrual quality, SMOOTH and Equation (3) controls -------------- */
data aq0;
  set p2;
  if 1996<=fyear<=2015 and sic2>.;
  avgat=(at+l_at)/2;
  if avgat>0 and nmiss(act,l_act,che,l_che,lct,l_lct,dlc,l_dlc,l_oancf,oancf,f_oancf,sale,l_sale,ppegt)=0;
  acc=((act-l_act)-(che-l_che)-(lct-l_lct)+(dlc-l_dlc))/avgat;
  cfo_l=l_oancf/avgat; cfo=oancf/avgat; cfo_f=f_oancf/avgat; drev=(sale-l_sale)/avgat; ppe=ppegt/avgat;
  keep gvkey fyear sic2 acc cfo_l cfo cfo_f drev ppe;
run;
%macro wins(in,out,vars,by=);
  %local i v n;
  %let n=%sysfunc(countw(&vars));
  proc univariate data=&in noprint;
    %if &by ne %then %do; by &by; %end;
    var &vars;
    output out=_cut pctlpts=1 99 pctlpre=%do i=1 %to &n; _w&i._ %end; pctlname=lo hi;
  run;
  data &out;
    %if &by ne %then %do; merge &in _cut; by &by; %end;
    %else %do; if _n_=1 then set _cut; set &in; %end;
    %do i=1 %to &n;
      %let v=%scan(&vars,&i);
      if &v>. then &v=min(max(&v,_w&i._lo),_w&i._hi);
    %end;
    drop _w:;
  run;
%mend;
%wins(aq0,aq1,acc cfo_l cfo cfo_f drev ppe);
proc sql;
  create table aqn as select sic2,fyear,count(*) as n from aq1 group by sic2,fyear;
  create table aq2 as select a.* from aq1 as a inner join aqn as b on a.sic2=b.sic2 and a.fyear=b.fyear where b.n>=20 order by sic2,fyear;
  select 'accrual firm-years, all / in cells with 20+' as k, (select count(*) from aq1) as n_all, count(*) as n_used from aq2;
  select 'accrual cells, all / 20+' as k, count(*) as cells, sum(n>=20) as used from aqn;
quit;
proc reg data=aq2 noprint;
  by sic2 fyear;
  model acc=cfo_l cfo cfo_f drev ppe;
  output out=aqr r=resid;
run; quit;
data m1;
  set p2;
  if l_at>0 then do; x=ib/l_at; c=oancf/l_at; end;
  keep gvkey fyear x c;
run;
proc sql;
  create table aqsd as select a.gvkey, a.fyear, std(b.resid) as aq, count(b.resid) as nres
    from p2 as a inner join aqr as b on a.gvkey=b.gvkey and a.fyear-4<=b.fyear<=a.fyear
    where 2000<=a.fyear<=2015 group by a.gvkey,a.fyear having count(b.resid)=5;
  create table sm as select a.gvkey, a.fyear, std(b.x) as sdx, std(b.c) as sdc, count(b.x) as nx, count(b.c) as nc
    from p2 as a inner join m1 as b on a.gvkey=b.gvkey and a.fyear-4<=b.fyear<=a.fyear
    where 2000<=a.fyear<=2015 group by a.gvkey,a.fyear;
quit;
data ctl;
  set p2;
  if 2000<=fyear<=2015;
  if l_at>0 then do;
    if l2_at>0 then do;
      drec=rect/l_at - l_rect/l2_at;
      dinv=invt/l_at - l_invt/l2_at;
    end;
    dnibe=(ib-l_ib)/l_at;
  end;
  cs=sale-(rect-l_rect); csl=l_sale-(l_rect-l2_rect);
  if csl>0 and cs>. then dcsales=(cs-csl)/csl;
  if l_emp>0 and l_at>0 and emp>. and at>. then demp=(emp-l_emp)/l_emp - (at-l_at)/l_at;
  if prcc_f>0 and csho>0 and ceq>. then btm=ceq/(prcc_f*csho);
  if mkvalt>0 and ceq>. then btm_mk=ceq/mkvalt;
  keep gvkey fyear datadate sic2 at drec dinv dcsales dnibe demp btm btm_mk;
run;
proc sql;
  create table ctl1 as select a.*, q.aq,
    case when s.nx=5 and s.nc=5 and s.sdc>0 then s.sdx/s.sdc else . end as smooth,
    case when s.nc=5 then s.sdc else . end as scfo
  from ctl as a left join aqsd as q on a.gvkey=q.gvkey and a.fyear=q.fyear
  left join sm as s on a.gvkey=s.gvkey and a.fyear=s.fyear;
quit;

/* ---- 3. Dated CIK-GVKEY firm-year panel -------------------------------- */
data l0; set sec.wciklink_gvkey(keep=cik gvkey link_start_date link_end_date);
  n=input(strip(cik),?? best32.); if n>0 and gvkey ne ''; drop cik; rename n=cik; run;
proc sort data=l0 nodupkey; by cik gvkey link_start_date link_end_date; run;
proc sql;
  create table fy0 as select distinct f.gvkey, f.fyear, f.datadate, f.compcik, l.cik from p0 as f inner join l0 as l
    on f.gvkey=l.gvkey and f.datadate>=l.link_start_date and (l.link_end_date=. or f.datadate<=l.link_end_date)
    where f.at>0;
  create table fy1 as select *, count(distinct gvkey) as ng from fy0 group by cik, datadate;
quit;
data fy1; set fy1; if ng=1 or compcik=cik; fyb=intnx('year',datadate,-1,'same')+1; format datadate fyb yymmdd10.; run;
proc sort data=fy1; by cik gvkey fyear datadate; run;
data fy; set fy1; by cik gvkey fyear; if last.fyear; keep cik gvkey fyear datadate fyb; run;

/* ---- 4. Audit fee model ------------------------------------------------ */
data fee0;
  set aa.feed03_audit_fees(keep=COMPANY_FKEY AUDITOR_FKEY FISCAL_YEAR FISCAL_YEAR_ENDED AUDIT_FEES CURRENCY_CODE_FKEY FILE_DATE
      where=(2000<=FISCAL_YEAR<=2015));
  cik=input(strip(COMPANY_FKEY),?? best32.); fye=FISCAL_YEAR_ENDED;
  if cik>0 and fye>0 and AUDIT_FEES>0 and upcase(strip(CURRENCY_CODE_FKEY))='USD' and not missing(AUDITOR_FKEY);
  format fye FILE_DATE yymmdd10.;
run;
proc sort data=fee0; by cik fye FILE_DATE descending AUDIT_FEES AUDITOR_FKEY; run;
data fee1; set fee0; by cik fye; if first.fye; fee_id=_n_; run;
proc sql;
  create table fm as select f.fee_id, f.cik, f.fye, f.FILE_DATE, f.AUDITOR_FKEY, f.AUDIT_FEES, f.FISCAL_YEAR,
      y.gvkey, y.fyear, y.datadate, abs(y.datadate-f.fye) as dist
    from fee1 as f inner join fy as y on f.cik=y.cik and abs(y.datadate-f.fye)<=31;
  create table fm2 as select * from fm group by fee_id having dist=min(dist);
  create table fm3 as select * from fm2 group by fee_id having count(*)=1;
quit;
proc sort data=fm3; by gvkey fyear dist descending fye fee_id; run;
data base0; set fm3; by gvkey fyear; if first.fyear; run;
proc sql;
  select 'fee rows: positive USD with auditor / one per company-FYE / linked / one per gvkey-year' as k,
   (select count(*) from fee0) as a, (select count(*) from fee1) as b, (select count(*) from fm3) as c, (select count(*) from base0) as d from (select count(*) as z from fee1);
  create table base1a as select b.*, p.at, p.sale, p.act, p.lct, p.invt, p.rect, p.dlc, p.dltt, p.ceq, p.mkvalt, p.prcc_f, p.csho,
      p.oiadp, p.ib, p.l_ib, p.l2_ib, p.emp, p.auop, p.sic4, p.sic2, p.l_at
    from base0 as b inner join p2 as p on b.gvkey=p.gvkey and b.fyear=p.fyear;
quit;
data base1a; set base1a; fy_start=intnx('year',fye,-1,'same')+1; format fy_start yymmdd10.; run;

/* segments */
data seg0;
  set seg.wrds_segmerged(keep=gvkey datadate srcdate stype sid sales curcds geotp
      where=('01JAN1999'd<=datadate<='31DEC2016'd and stype in ('BUSSEG','GEOSEG')));
  if srcdate=datadate;
run;
proc sql;
  create table bus0 as select b.fee_id, count(distinct s.sid) as bus_n from base1a as b left join seg0 as s
    on b.gvkey=s.gvkey and b.datadate=s.datadate and s.stype='BUSSEG' and not missing(s.sid) group by b.fee_id;
  create table geo0 as select b.fee_id, sum(case when s.geotp='3' and s.sales>. then s.sales else 0 end) as foreign_sales
    from base1a as b left join seg0 as s on b.gvkey=s.gvkey and b.datadate=s.datadate and s.stype='GEOSEG' and s.curcds='USD'
    group by b.fee_id;
quit;
/* auditor family and tenure */
data aud0; set aa.feed01_auditors(keep=AUDITOR_KEY AUDITOR_NAME);
  nm=upcase(AUDITOR_NAME);
  big=(index(nm,'ANDERSEN')>0 or index(nm,'DELOITTE')>0 or index(nm,'ERNST')>0 or index(nm,'KPMG')>0 or index(nm,'PRICE WATERHOUSE')>0
       or index(nm,'PRICEWATERHOUSE')>0 or index(nm,'COOPERS')>0 or index(nm,'PWC')>0);
  andersen=(index(nm,'ANDERSEN')>0);
run;
proc sql; create table audmap as select AUDITOR_KEY, max(big) as big4, max(andersen) as andersen from aud0 group by AUDITOR_KEY; quit;
data hist0; set aa.feed08_auditor_during(keep=COMPANY_FKEY AUDITOR_FKEY EVENT_DATE DEDUCED_BEGIN_DATE DEDUCED_END_DATE);
  cik=input(strip(COMPANY_FKEY),?? best32.); hstart=DEDUCED_BEGIN_DATE; hrawend=DEDUCED_END_DATE;
  if cik>0 and not missing(AUDITOR_FKEY) and not missing(hstart);
run;
proc sql;
  create table hm as select b.fee_id, b.fye, b.FILE_DATE, h.hstart, h.hrawend from base1a as b inner join hist0 as h
    on b.cik=h.cik and b.AUDITOR_FKEY=h.AUDITOR_FKEY
    where b.FILE_DATE>. and h.hstart<=b.fye and h.hstart<=b.FILE_DATE and (h.EVENT_DATE=. or h.EVENT_DATE<=b.FILE_DATE);
quit;
data hm; set hm; hend=hrawend; if hend=. or hend>FILE_DATE then hend=FILE_DATE; if hend>=hstart; run;
proc sort data=hm; by fee_id hstart hend; run;
data hc; set hm; by fee_id; retain rs re;
  if first.fee_id then do; rs=hstart; re=hend; end;
  else if hstart<=re+1 then re=max(re,hend);
  else do; output; rs=hstart; re=hend; end;
  if last.fee_id then output;
  keep fee_id fye rs re;
run;
proc sql;
  create table ten as select fee_id, year(min(fye))-year(min(rs))+1 as client_years from hc where rs<=fye<=re
    group by fee_id having count(*)=1;
quit;
/* SDC issuer links */
data cus0; set sec.wciklink_cusip(keep=CIK CUSIP CIKDATE1 CIKDATE2 VALIDATED where=(VALIDATED=3) rename=(cik=cikc));
  cik=input(strip(cikc),?? best32.); length issuer $6; issuer=substr(upcase(strip(CUSIP)),1,6); lo=CIKDATE1; hi=CIKDATE2;
  if cik>0 and lengthn(issuer)=6 and lo>.; keep cik issuer lo hi; run;
data ccm0; set ccm.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt);
  if linkprim in ('P','C') and linktype in ('LC','LU') and lpermno>0; run;
data dsen0; set crspstk.dsenames(keep=permno ncusip namedt nameendt); length issuer $6;
  if lengthn(strip(ncusip))=8; issuer=substr(upcase(strip(ncusip)),1,6); run;
proc sql;
  create table rowcu as select distinct b.fee_id, c.issuer, c.lo, c.hi from base1a as b inner join cus0 as c
    on b.cik=c.cik and c.lo<=b.fye and (c.hi=. or c.hi>=b.fy_start);
  create table altv as select distinct b.fee_id, n.issuer,
      max(coalesce(l.linkdt,b.fy_start), coalesce(n.namedt,b.fy_start), b.fy_start) as lo,
      min(coalesce(l.linkenddt,b.fye), coalesce(n.nameendt,b.fye), b.fye) as hi
    from base1a as b inner join ccm0 as l on b.gvkey=l.gvkey inner join dsen0 as n on l.lpermno=n.permno
    where calculated lo<=calculated hi;
  create table routeall as
    select fee_id, issuer, lo, hi from rowcu
    union
    select fee_id, issuer, lo, hi from altv
      where fee_id not in (select fee_id from rowcu)
        and fee_id in (select fee_id from altv group by fee_id having count(distinct issuer)=1);
quit;
data ma0; set ma.wrds_ma_details(keep=DATEEFF STATUS ACUSIP MASTER_CUSIP
      where=('01JAN1999'd<=DATEEFF<='31DEC2016'd and upcase(strip(STATUS))='COMPLETED'));
  length issuer $6;
  issuer=substr(upcase(strip(ACUSIP)),1,6); if lengthn(issuer)=6 then output;
  issuer=substr(upcase(strip(MASTER_CUSIP)),1,6); if lengthn(issuer)=6 then output;
  keep issuer DATEEFF;
run;
data ni0; set ni.wrds_ni_details(keep=MASTER_DEAL_DATE CUSIP IPO SECURITY MARKET PRIMARYSHARES WITHDRAWN_DATE SETTLEMENT_DATE
      where=('01JAN1999'd<=MASTER_DEAL_DATE<='31DEC2016'd));
  length issuer $6; issuer=substr(upcase(strip(CUSIP)),1,6); sec=upcase(SECURITY);
  common=(index(sec,'COMMON')>0);
  debt=(index(sec,'NOTE')>0 or index(sec,'NTS')>0 or index(sec,'BOND')>0 or index(sec,'DEBENT')>0 or index(sec,'COMMERCIAL PAPER')>0);
  if lengthn(issuer)=6 and SETTLEMENT_DATE>. and WITHDRAWN_DATE=.
     and upcase(strip(MARKET)) in ('U.S. PUBLIC','EURO PUBLIC','FOREIGN PUBLIC','CAN. PUBLIC');
  keep issuer MASTER_DEAL_DATE IPO common debt PRIMARYSHARES;
run;
proc sql;
  create table mah as select distinct b.fee_id from base1a as b inner join routeall as c on b.fee_id=c.fee_id
    inner join ma0 as e on e.issuer=c.issuer
    where e.DATEEFF>intnx('year',b.fye,-1,'same') and e.DATEEFF<=b.fye;
  create table nif as select b.fee_id,
      max(upcase(strip(d.IPO))='YES' and d.common=1 and d.PRIMARYSHARES>0) as ipo,
      max(upcase(strip(d.IPO))='NO' and d.common=1 and d.PRIMARYSHARES>0) as seo,
      max(d.debt=1) as issuance
    from base1a as b inner join routeall as c on b.fee_id=c.fee_id inner join ni0 as d on d.issuer=c.issuer
    where d.MASTER_DEAL_DATE>intnx('year',b.fye,-1,'same') and d.MASTER_DEAL_DATE<=b.fye
    group by b.fee_id;
  create table base2 as select b.*, a.big4, a.andersen, t.client_years, bus.bus_n, geo.foreign_sales,
      (m.fee_id>.) as merger, coalesce(n.ipo,0) as ipo, coalesce(n.seo,0) as seo, coalesce(n.issuance,0) as issuance
    from base1a as b left join audmap as a on b.AUDITOR_FKEY=a.AUDITOR_KEY
    left join ten as t on b.fee_id=t.fee_id left join bus0 as bus on b.fee_id=bus.fee_id
    left join geo0 as geo on b.fee_id=geo.fee_id left join mah as m on b.fee_id=m.fee_id
    left join nif as n on b.fee_id=n.fee_id;
  select 'fee firm-years after support merges' as k, count(*) as n, count(distinct fee_id) as ids, sum(andersen) as andersen,
    sum(merger) as merger, sum(ipo) as ipo, sum(seo) as seo, sum(issuance) as issuance from base2;
quit;
/* SDC deals count when the issuer is linked to the firm at any time overlapping the fiscal year (the routeall
   selection); no link on the deal date is required (decided after the first run, see design.md).
   Diagnostic: IPO indicator against Compustat IPODATE. */
proc sql;
  create table ipod as select gvkey, min(ipodate) as ipodate from co.company(keep=gvkey ipodate where=(ipodate>.)) group by gvkey;
  create table ipochk as select b.ipo, i.ipodate, (intnx('year',b.fye,-1,'same')<i.ipodate<=b.fye) as inyear
    from base2 as b left join ipod as i on b.gvkey=i.gvkey;
  select 'IPO indicator vs IPODATE: fee years containing IPODATE, of them flagged, flagged, flagged without IPODATE, flagged and contradicted' as k,
    sum(inyear) as ipodate_years, sum(inyear and ipo=1) as flagged_of_them, sum(ipo=1) as flagged,
    sum(ipo=1 and ipodate=.) as no_ipodate, sum(ipo=1 and ipodate>. and not inyear) as contradicted from ipochk;
quit;
proc sort data=base2; by FISCAL_YEAR at gvkey fye; run;
proc sql; create table szn as select FISCAL_YEAR, count(*) as nfy from base2 where at>0 group by FISCAL_YEAR order by FISCAL_YEAR; quit;
data base3;
  merge base2 szn; by FISCAL_YEAR; retain seq;
  if first.FISCAL_YEAR then seq=0; seq+1;
  decile=floor((seq-1)*10/nfy)+1;
  lnfee=log(AUDIT_FEES); lnassets=log(at);
  bus_seg=sqrt(max(bus_n,1));
  if foreign_sales=0 then fgn=0; else if sale>0 then fgn=foreign_sales/sale;
  if l_at>0 then do;
    inv=invt/l_at; rec=rect/l_at; lev=(dlc+dltt)/l_at; roa=oiadp/l_at;
  end;
  if act>. and lct>0 then cr=act/lct;
  if ceq>. and prcc_f>0 and csho>0 then btm=ceq/(prcc_f*csho);
  if ceq>. and mkvalt>0 then btm_mk=ceq/mkvalt;
  if emp>=0 then empls=sqrt(emp);
  if ib>. then loss=(ib<0 or (l_ib>.z and l_ib<0) or (l2_ib>.z and l2_ib<0));
  if auop ne '' then opin=(auop ne '1');
  if client_years>=0 then client=sqrt(client_years);
  decye=(month(fye) ne 12);
  if sic4>0 then do;
    litrisk=(2833<=sic4<=2836 or 3570<=sic4<=3577 or 3600<=sic4<=3674 or 5200<=sic4<=5961 or 7370<=sic4<=7374);
  end;
run;
%let xv=big4 lnassets bus_seg fgn inv rec cr btm lev empls merger decye roa loss opin client ipo seo issuance litrisk;
proc means data=base3 n nmiss; var lnfee &xv btm_mk sic2; title 'audit fee inputs among linked fee firm-years'; run; title;

%macro feemodel(tag,btmvar);
  data f0;
    set base3;
    btm=&btmvar;
    if nmiss(of lnfee &xv sic2)=0;
  run;
  %wins(f0,f1,lnfee lnassets bus_seg fgn inv rec cr btm lev empls roa client);
  proc sort data=f1; by FISCAL_YEAR decile; run;
  ods listing close;
  ods output OverallANOVA=anova_&tag NObs=nobs_&tag;
  proc glm data=f1;
    by FISCAL_YEAR decile;
    class sic2;
    model lnfee=&xv sic2;
    output out=r_&tag r=uaf_&tag;
  run; quit;
  ods listing;
  proc sql;
    create table dfe_&tag as select FISCAL_YEAR, decile, DF as dfe from anova_&tag where Source='Error';
    create table uaf_&tag as select a.gvkey, a.fyear, a.FISCAL_YEAR, a.decile,
        case when d.dfe>0 then a.uaf_&tag else . end as uaf_&tag
      from r_&tag as a left join dfe_&tag as d on a.FISCAL_YEAR=d.FISCAL_YEAR and a.decile=d.decile;
    select "audit fee model &tag: complete firm-years, regressions, regressions without residual df, smallest and largest cell" as k,
      (select count(*) from f1) as n, count(*) as regs, sum(dfe<=0) as not_run from dfe_&tag;
    select min(n) as min_cell, max(n) as max_cell, count(*) as cells from (select count(*) as n from f1 group by FISCAL_YEAR,decile);
    select count(*) as firm_years_with_uaf, count(distinct catx('|',gvkey,put(fyear,4.))) as keys from uaf_&tag where uaf_&tag>.;
  quit;
  proc means data=uaf_&tag n mean std p25 median p75; var uaf_&tag; run;
%mend;
%feemodel(pf,btm);
%feemodel(mk,btm_mk);

/* ---- 5. Events --------------------------------------------------------- */
data hlm;
  infile "%sysget(ACCTREPL_INPUT_18)" dsd firstobs=2 truncover lrecl=2000;
  length name $200 tick $40 d $20;
  input name tick d cik gvkey id dup_id dup_re irr;
  gao=input(strip(d),?? mmddyy10.);
  keep cik gao irr;
run;
data r0;
  set aa.feed39_financial_restatements(keep=COMPANY_FKEY RESTATEMENT_NOTIFICATION_KEY FILE_DATE RES_BEGIN_DATE_NUM RES_END_DATE_NUM RES_FRAUD);
  cik=input(strip(COMPANY_FKEY),?? best32.); beg=RES_BEGIN_DATE_NUM; en=RES_END_DATE_NUM; rk=RESTATEMENT_NOTIFICATION_KEY;
  if cik>0 and en>. and (beg=. or en>=beg);
  keep cik rk beg en FILE_DATE RES_FRAUD;
run;
/* Restated period ends are matched to fiscal year-ends with a 15-day tolerance (52/53-week years). */
proc sql;
  create table c1n as select r.rk, r.cik, r.en, y.datadate, abs(y.datadate-r.en) as dist from r0 as r inner join fy as y
    on r.cik=y.cik and abs(y.datadate-r.en)<=15 order by rk, cik, en, dist, datadate;
  create table c1c as select r.rk, r.cik, r.en, min(y.datadate) as datadate from r0 as r inner join fy as y
    on r.cik=y.cik and y.fyb<=r.en<=y.datadate group by r.rk, r.cik, r.en;
  create table ck as select distinct l.cik, a.datadate from l0 as l inner join funda0 as a on l.gvkey=a.gvkey;
  create table c2 as select r.rk, r.cik, r.en, month(c.datadate) as m, abs(c.datadate-r.en) as dist from r0 as r
    inner join ck as c on r.cik=c.cik order by rk, cik, en, dist, m;
quit;
data c1n; set c1n; by rk cik en; if first.en; run;
data c2; set c2; by rk cik en; if first.en;
  fye_der=intnx('month',en,mod(m-month(en)+12,12),'end');
  prev=intnx('month',fye_der,-12,'end'); if en-prev<=15 then fye_der=prev;
  keep rk cik en fye_der;
run;
proc sql;
  create table r2 as select r.*, coalesce(n.datadate,c.datadate,c2.fye_der) as fye_last,
      (n.datadate=. and c.datadate=. and c2.fye_der>.) as derived
    from r0 as r left join c1n as n on r.rk=n.rk and r.cik=n.cik and r.en=n.en
    left join c1c as c on r.rk=c.rk and r.cik=c.cik and r.en=c.en
    left join c2 on r.rk=c2.rk and r.cik=c2.cik and r.en=c2.en;
  create table mm as select h.gao, a.* from (select distinct cik,gao from hlm where irr=1) as h inner join r2 as a on h.cik=a.cik;
quit;
/* event firm-years over all years; ann = earliest announcement */
%macro ev(out,src,cond,annvar);
  proc sql;
    create table &out as select y.gvkey, y.fyear, min(a.&annvar) as ann
      from &src as a inner join fy as y on a.cik=y.cik
        and ((a.beg>. and min(a.en,y.datadate)-max(a.beg,y.fyb)+1>15) or (a.beg=. and y.datadate=a.fye_last))
      where &cond group by y.gvkey, y.fyear;
  quit;
%mend;
%ev(e_irr,mm,a.fye_last>. and a.fye_last<a.gao,gao);
%ev(e_end,mm,a.en<a.gao,gao);
%ev(e_365,mm,a.fye_last>. and a.fye_last<a.gao and a.FILE_DATE>. and abs(a.FILE_DATE-a.gao)<=365,gao);
%ev(e_fr,r2,a.RES_FRAUD eq 1,FILE_DATE);

/* comment letters */
%let allf=('10-K','10-K/A','10-KT','10-KT/A','10-K405','10-Q','10-Q/A','10-QT');
%let kf=('10-K','10-K/A','10-KT','10-KT/A','10-K405');
data t0;
  set cl.feed26_comment_letter_conversati(keep=COMPANY_FKEY CL_CON_ID LIST_FORM_DATES);
  cik=input(strip(COMPANY_FKEY),?? best32.); length item form $60;
  do i=1 to countw(LIST_FORM_DATES,'|');
    item=scan(LIST_FORM_DATES,i,'|'); form=upcase(strip(scan(item,1,'('))); fdate=input(scan(item,2,'()'),?? yymmdd10.);
    if form in &allf then output;
  end;
  keep cik CL_CON_ID form fdate;
run;
proc sql;
  create table up as select distinct CL_CON_ID from cl.feed25_comment_letters(keep=CL_CON_ID FORM_FKEY where=(FORM_FKEY='UPLOAD'));
  create table refs as select distinct t.cik, t.form, t.fdate from t0 as t inner join up as u on t.CL_CON_ID=u.CL_CON_ID where t.fdate>. and t.cik>0;
quit;
data s0;
  set si.sec_item_scores(keep=cik form fdate rdate where=(formc in &allf) rename=(cik=cikc form=formc));
  length form $10;
  cik=input(cikc,?? best32.); form=upcase(formc);
  if rdate>.; keep cik form fdate rdate;
run;
proc sort data=s0 nodupkey; by cik form fdate rdate; run;
proc sql;
  create table kp as select a.cik, a.form, a.fdate, b.rdate, y.gvkey, y.fyear, abs(y.datadate-b.rdate) as dist
    from refs as a inner join s0 as b on a.cik=b.cik and a.form=b.form and a.fdate=b.fdate
    left join fy as y on a.cik=y.cik and abs(y.datadate-b.rdate)<=15
    where a.form in &kf order by cik, form, fdate, rdate, dist, gvkey;
quit;
data kp; set kp; by cik form fdate rdate; if first.rdate; run;
proc sql;
  create table kfb as select a.cik, a.form, a.fdate, y.gvkey, y.fyear, y.datadate from refs as a inner join fy as y
      on a.cik=y.cik and y.datadate<a.fdate and a.fdate-y.datadate<=455
    where a.form in &kf and not exists(select 1 from s0 as b where a.cik=b.cik and a.form=b.form and a.fdate=b.fdate)
    group by a.cik, a.form, a.fdate having y.datadate=max(y.datadate);
  create table qq as select y.gvkey, y.fyear from refs as a inner join fy as y on a.cik=y.cik and y.fyb<=a.fdate<=y.datadate
    where a.form not in &kf;
  create table e_cl as select distinct gvkey, fyear, . as ann from kp where gvkey ne ''
    union select distinct gvkey, fyear, . as ann from kfb
    union select distinct gvkey, fyear, . as ann from qq;
  /* filings with a known period that match no firm-year: firm-years they would have added under the filing-date rule */
  create table um as select distinct a.cik, a.form, a.fdate from kp as a
    where not exists(select 1 from kp as b where a.cik=b.cik and a.form=b.form and a.fdate=b.fdate and b.gvkey ne '');
  create table uf as select y.gvkey, y.fyear from um as a inner join fy as y on a.cik=y.cik and y.datadate<a.fdate and a.fdate-y.datadate<=455
    group by a.cik, a.form, a.fdate having y.datadate=max(y.datadate);
  select 'comment letter firm-years left out because the known period matches none (2000-2015)' as k, count(*) as n from
    (select distinct gvkey,fyear from uf where 2000<=fyear<=2015 except select gvkey,fyear from e_cl);
  select 'event firm-years 2000-2015: irregularity, period-end, 365-day, fraud, comment letter' as k,
    (select count(*) from e_irr where 2000<=fyear<=2015) as irr, (select count(*) from e_end where 2000<=fyear<=2015) as periodend,
    (select count(*) from e_365 where 2000<=fyear<=2015) as w365, (select count(*) from e_fr where 2000<=fyear<=2015) as fraud,
    (select count(*) from e_cl where 2000<=fyear<=2015) as cl from (select count(*) as z from e_irr);
quit;

/* ---- 6. Candidate firm-years with UAF timing ---------------------------- */
data op0;
  set aa.feed34_revised_audit_opinions(keep=COMPANY_FKEY FISCAL_YEAR_END_OP SIG_DATE_OF_OP);
  cik=input(strip(COMPANY_FKEY),?? best32.);
  if cik>0 and SIG_DATE_OF_OP>=FISCAL_YEAR_END_OP>.;
  keep cik FISCAL_YEAR_END_OP SIG_DATE_OF_OP;
run;
proc sql;
  create table u as select distinct gvkey, fyear from fy where 2000<=fyear<=2015;
  create table opn as select y.gvkey, y.fyear, min(o.SIG_DATE_OF_OP) as sig from fy as y inner join op0 as o
    on y.cik=o.cik and abs(o.FISCAL_YEAR_END_OP-y.datadate)<=7 group by y.gvkey, y.fyear;
  create table filed as select gvkey, fyear, FILE_DATE as filed from base0;
  create table cand as select c.*, o.sig, f.filed,
      a.uaf_pf as uaf_t, b.uaf_pf as uaf_l, am.uaf_mk as uafm_t, bm.uaf_mk as uafm_l,
      (bf.gvkey ne '') as fee_prior, (af.gvkey ne '') as fee_cur
    from u inner join ctl1 as c on u.gvkey=c.gvkey and u.fyear=c.fyear
    left join opn as o on c.gvkey=o.gvkey and c.fyear=o.fyear
    left join filed as f on c.gvkey=f.gvkey and c.fyear=f.fyear
    left join uaf_pf as a on c.gvkey=a.gvkey and c.fyear=a.fyear
    left join uaf_pf as b on c.gvkey=b.gvkey and c.fyear-1=b.fyear
    left join uaf_mk as am on c.gvkey=am.gvkey and c.fyear=am.fyear
    left join uaf_mk as bm on c.gvkey=bm.gvkey and c.fyear-1=bm.fyear
    left join base0 as af on c.gvkey=af.gvkey and c.fyear=af.fyear
    left join base0 as bf on c.gvkey=bf.gvkey and c.fyear-1=bf.fyear;
  select 'candidate firm-years' as k, count(*) as n, count(distinct catx('|',gvkey,put(fyear,4.))) as keys,
    sum(sig=.) as no_opinion_date, sum(sig=. and filed=.) as no_opinion_or_file_date from cand;
quit;

/* ---- 7. Attrition, matching, winsorizing ------------------------------- */
/* test 1 restatement, 2 fraud, 3 comment letter. variant 0 main, 1 period end, 2 365-day, 3 pair timing, 4 firm exclusion, 5 MKVALT */
%let need=sic2, at, aq, smooth, scfo, drec, dinv, dcsales, dnibe, demp;
%macro one(test,variant,evds);
  proc sql;
    create table w as select c.*, (e.gvkey ne '') as y, e.ann,
        (c.gvkey in (select gvkey from &evds)) as everfirm
      from cand as c left join &evds as e on c.gvkey=e.gvkey and c.fyear=e.fyear;
  quit;
  data w;
    set w;
    %if &variant=5 %then %do; uaf_t=uafm_t; uaf_l=uafm_l; btm=btm_mk; %end;
    cut=coalesce(sig,filed);
    %if &test=3 %then %do; lagged=1; %end;
    %else %do; lagged=(y=1 and ann>. and cut>. and ann<cut); %end;
    if lagged then uaf=uaf_l; else uaf=uaf_t;
    has_uaf=(uaf>.);
    has_x=(nmiss(&need, btm)=0);
    complete=(has_uaf and has_x);
  run;
  data events; set w; if y=1 and complete; run;
  data ctrls; set w; if y=0 %if &variant=4 %then %do; and everfirm=0 %end; ; run;
  %if &variant ne 3 %then %do;
    data ctrls; set ctrls; if complete; u_l=uaf; u_t=uaf; run;
  %end;
  %else %do;
    data ctrls; set ctrls; if has_x; u_l=uaf_l; u_t=uaf_t; run;
  %end;
  proc sort data=events; by fyear sic2 at gvkey; run;
  proc sort data=ctrls; by fyear sic2 at gvkey; run;
  /* greedy nearest total assets without replacement inside fiscal year and industry */
  data pairs(keep=pair egv efy cgv cuaf lagged);
    length egv cgv $6;
    array ca{200000} _temporary_; array cl{200000} _temporary_; array ct{200000} _temporary_; array used{200000} _temporary_;
    array cg{200000} $6 _temporary_;
    array lo{2000:2015,0:99} _temporary_; array hi{2000:2015,0:99} _temporary_;
    do i=1 by 1 until(end1);
      set ctrls(keep=fyear sic2 at gvkey u_l u_t rename=(at=cat gvkey=ckey)) end=end1;
      ca{i}=cat; cl{i}=u_l; ct{i}=u_t; cg{i}=ckey;
      if lo{fyear,sic2}=. then lo{fyear,sic2}=i; hi{fyear,sic2}=i;
    end;
    pair=0;
    do until(end2);
      set events(keep=fyear sic2 at gvkey lagged) end=end2;
      best=.; bd=.;
      if lo{fyear,sic2}>. then do j=lo{fyear,sic2} to hi{fyear,sic2};
        if used{j} ne 1 and (ifn(lagged,cl{j},ct{j})>.) then do;
          d=abs(ca{j}-at);
          if best=. or d<bd or (d=bd and cg{j}<cg{best}) then do; best=j; bd=d; end;
        end;
      end;
      if best>. then do;
        used{best}=1; pair+1; egv=gvkey; efy=fyear; cgv=cg{best}; cuaf=ifn(lagged,cl{best},ct{best}); output;
      end;
    end;
    stop;
  run;
  proc sql;
    create table stacked as
      select &test as test, &variant as variant, p.pair, 1 as y, w.gvkey, w.fyear, w.sic2, w.at, w.uaf, w.aq, w.smooth, w.scfo,
          w.drec, w.dinv, w.dcsales, w.dnibe, w.demp, w.btm, p.lagged
        from pairs as p inner join w on p.egv=w.gvkey and p.efy=w.fyear
      union all
      select &test as test, &variant as variant, p.pair, 0 as y, w.gvkey, w.fyear, w.sic2, w.at, p.cuaf as uaf, w.aq, w.smooth, w.scfo,
          w.drec, w.dinv, w.dcsales, w.dnibe, w.demp, w.btm, p.lagged
        from pairs as p inner join w on p.cgv=w.gvkey and p.efy=w.fyear;
    create table chk as select a.pair, a.fyear=b.fyear as sameyear, a.sic2=b.sic2 as samesic, b.y as cy,
        abs(a.at-b.at) as absdiff, abs(a.at-b.at)/a.at as reldiff, b.gvkey as cg, b.fyear as cf
      from stacked(where=(y=1)) as a inner join stacked(where=(y=0)) as b on a.pair=b.pair;
    create table chk0 as select &test as test, &variant as variant,
        (select count(*) from events) as events, count(*) as pairs, sum(sameyear) as same_year, sum(samesic) as same_sic2,
        count(distinct catx('|',cg,put(cf,4.))) as distinct_controls,
        (select count(*) from &evds as e inner join chk as k on e.gvkey=k.cg and e.fyear=k.cf) as control_has_event
      from chk;
  quit;
  proc append base=checks data=chk0; run;
  title "asset difference, test &test variant &variant (relative = |control-event|/event)";
  proc means data=chk n mean p25 median p75 p90 p99 max maxdec=4; var reldiff absdiff; run; title;
  %wins(stacked,stackedw,uaf aq smooth scfo drec dinv dcsales dnibe demp btm);
  proc append base=matched data=stackedw; run;
  %if &variant=0 %then %do;
    proc sql;
      create table a1 as select &test as test, w.gvkey, w.fyear, 1 as linked,
          (w.fee_cur) as fee_current, (w.fee_prior) as fee_previous, w.lagged, w.has_uaf,
          (w.aq>.) as has_aq, (w.smooth>. and w.scfo>.) as has_smooth_cfo,
          (nmiss(w.drec,w.dinv,w.dcsales,w.dnibe,w.demp,w.btm)=0) as has_controls,
          (w.has_uaf and w.aq>.) as uaf_aq, (w.has_uaf and w.aq>. and w.smooth>. and w.scfo>.) as uaf_aq_smooth,
          w.complete, (p.egv ne '') as matched
        from w left join pairs as p on w.gvkey=p.egv and w.fyear=p.efy where w.y=1;
    quit;
    proc append base=attr_all data=a1; run;
  %end;
%mend;
%one(1,0,e_irr); %one(1,1,e_end); %one(1,2,e_365); %one(1,3,e_irr); %one(1,4,e_irr); %one(1,5,e_irr);
%one(2,0,e_fr); %one(2,3,e_fr); %one(2,4,e_fr); %one(2,5,e_fr);
%one(3,0,e_cl); %one(3,4,e_cl); %one(3,5,e_cl);

title 'linked events with no candidate row (not in Compustat controls panel)';
proc sql;
  select 'irregularity' as k, count(*) as events, sum(c.gvkey ne '') as in_panel from e_irr as e left join cand as c on e.gvkey=c.gvkey and e.fyear=c.fyear where 2000<=e.fyear<=2015
  union all select 'fraud', count(*), sum(c.gvkey ne '') from e_fr as e left join cand as c on e.gvkey=c.gvkey and e.fyear=c.fyear where 2000<=e.fyear<=2015
  union all select 'comment letter', count(*), sum(c.gvkey ne '') from e_cl as e left join cand as c on e.gvkey=c.gvkey and e.fyear=c.fyear where 2000<=e.fyear<=2015;
quit;
title 'matching checks';
proc print data=checks noobs; run;
title 'main-variant attrition by test and fiscal year';
proc means data=attr_all sum maxdec=0 nway; class test fyear; var linked fee_current fee_previous has_uaf has_aq has_smooth_cfo has_controls uaf_aq uaf_aq_smooth complete matched; run;
proc means data=attr_all sum maxdec=0 nway; class test; var linked fee_current fee_previous lagged has_uaf has_aq has_smooth_cfo has_controls uaf_aq uaf_aq_smooth complete matched; run;
title;
data data.matched; set matched; run;
data att.events; set attr_all; run;
proc sql; select count(*) as n, count(distinct catx('|',test,variant,pair,y)) as keys from data.matched;
  select test, variant, count(*) as n, sum(y) as events, sum(lagged and y=1) as lagged_events, sum(nmiss(uaf,aq,smooth,scfo,drec,dinv,dcsales,dnibe,demp,btm)>0) as incomplete
    from data.matched group by test, variant;
quit;
