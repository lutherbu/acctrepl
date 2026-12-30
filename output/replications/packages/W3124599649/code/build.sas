options nonumber nodate nocenter linesize=220 pagesize=80 cpucount=2;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname dl "&root./tfn/dealscan" access=readonly;
libname ni "&root./tfn/sdc_ni" access=readonly;
libname co "&root./comp/d_na" access=readonly;
libname ra "&root./comp/d_na/rating" access=readonly;
libname cr "&root./crsp/a_stock" access=readonly;
libname cc "&root./crsp/a_ccm" access=readonly;
libname fi "&root./mergent/fisd" access=readonly;
libname fr "&root./frb" access=readonly;
libname out "data";

/* Supplied FF48 intervals. No default code is assigned to an unmatched SIC. */
filename ff48 zip "%sysget(ACCTREPL_INPUT_19)" member="Siccodes48.txt";
data ffmap;
  length line $32767;
  retain ind re;
  if _n_=1 then re=prxparse('/([0-9]{4})-([0-9]{4})/');
  infile ff48 lrecl=32767 truncover;
  input line $char32767.;
  if prxmatch('/^\s*[0-9]{1,2}\s+[A-Za-z]/',line) and not prxmatch('/[0-9]{4}-[0-9]{4}/',line) then ind=input(scan(strip(line),1,' '),best12.);
  if prxmatch(re,line) then do;
    call prxposn(re,1,p1,l1); call prxposn(re,2,p2,l2);
    siclo=input(substr(line,p1,l1),best12.); sichi=input(substr(line,p2,l2),best12.);
    output;
  end;
  keep ind siclo sichi;
run;
proc sql;
  title "FF48 map verification";
  select count(*) as intervals, count(distinct ind) as industries,
         sum(sichi-siclo+1) as mapped_codes, min(siclo) as min_sic, max(sichi) as max_sic
  from ffmap;
  create table ffov as
    select a.ind as i1,b.ind as i2,a.siclo as lo1,a.sichi as hi1,b.siclo as lo2,b.sichi as hi2
    from ffmap a, ffmap b
    where a.ind<b.ind and a.siclo<=b.sichi and b.siclo<=a.sichi;
  select count(*) as overlapping_interval_pairs from ffov;
quit;

/* Pull a bounded annual Compustat panel and retain one dated record per GVKEY/FYEAR. */
data fund0;
  set co.funda(keep=gvkey datadate fyear fyr aco act ap at ceq che cogs csho dlc dltt dp ebit ib ibc invt lct lt ppegt ppent rect revt sale seq txdb txp wcap sich prcc_f indfmt consol popsrc datafmt oancf xidoc recch invch apalch txach aoloch re ni
              where=(fyear between 1986 and 2009 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
  if not missing(gvkey) and not missing(datadate) and not missing(fyear);
run;
proc sort data=fund0 out=fund1 nodupkey; by gvkey fyear datadate; run;
proc sort data=fund1; by gvkey fyear descending datadate; run;
data fund;
  set fund1;
  by gvkey fyear;
  if first.fyear;
run;
proc sql;
  title "Compustat annual support";
  select count(*) as firm_years, count(distinct gvkey) as firms,
         min(fyear) as first_fyear, max(fyear) as last_fyear,
         sum(not missing(ibc)) as ibc_nonmissing, sum(not missing(xidoc)) as xidoc_nonmissing,
         sum(not missing(oancf)) as oancf_nonmissing
  from fund;
quit;

/* Build lags/leads by exact consecutive fiscal year. */
proc sql;
  create table comp0 as
  select a.*,
         b.at as lag_at, b.revt as lag_revt, b.rect as lag_rect, b.ni as lag_ni, b.oancf as lag_oancf, b.xidoc as lag_xidoc,
         d.oancf as lead_oancf, d.xidoc as lead_xidoc,
         a.sich as sic
  from fund a
  left join fund b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
  left join fund d on a.gvkey=d.gvkey and d.fyear=a.fyear+1;
quit;
data comp0;
  set comp0;
  cfo=.; tc=.; ta=.; avg_at=.; dcfo_l=.; dcfo_t=.; dcfo_f=.; d_sale=.; d_rect=.;
  if not missing(oancf) and not missing(xidoc) then cfo=oancf-xidoc;
  if nmiss(recch,invch,apalch,txach,aoloch)=0 then tc=-(recch+invch+apalch+txach+aoloch);
  if not missing(ibc) and not missing(cfo) then ta=ibc-cfo;
  if at>0 and lag_at>0 then avg_at=(at+lag_at)/2;
  if not missing(lag_oancf) and not missing(lag_xidoc) then dcfo_l=lag_oancf-lag_xidoc;
  if not missing(lead_oancf) and not missing(lead_xidoc) then dcfo_f=lead_oancf-lead_xidoc;
  dcfo_t=cfo;
  if not missing(revt) and not missing(lag_revt) then d_sale=revt-lag_revt;
  if not missing(rect) and not missing(lag_rect) then d_rect=rect-lag_rect;
run;
proc sql;
  create table comp1 as
  select a.*, b.ind as ff48
  from comp0 a left join ffmap b on a.sic between b.siclo and b.sichi;
  title "Compustat industry coverage";
  select count(*) as firm_years, sum(not missing(ff48)) as mapped,
         sum(missing(ff48)) as unmapped, count(distinct ff48) as industries
  from comp1;
quit;

/* Cross-sectional accrual models use all eligible Compustat industry-years. */
data accr;
  set comp1;
  tca_avg=.; cfo_l=.; cfo_t=.; cfo_f=.; tca_lag=.; ta_lag=.; inv_lag=.; ds_lag=.; dr_lag=.; ppe_lag=.;
  if avg_at>0 and not missing(tc) then tca_avg=tc/avg_at;
  if avg_at>0 and not missing(dcfo_l) then cfo_l=dcfo_l/avg_at;
  if avg_at>0 and not missing(dcfo_t) then cfo_t=dcfo_t/avg_at;
  if avg_at>0 and not missing(dcfo_f) then cfo_f=dcfo_f/avg_at;
  if lag_at>0 and not missing(tc) then tca_lag=tc/lag_at;
  if lag_at>0 and not missing(ta) then ta_lag=ta/lag_at;
  if lag_at>0 then inv_lag=1/lag_at;
  if lag_at>0 and not missing(d_sale) then ds_lag=d_sale/lag_at;
  if lag_at>0 and not missing(d_rect) then dr_lag=d_rect/lag_at;
  if lag_at>0 and not missing(ppegt) then ppe_lag=ppegt/lag_at;
run;
proc sql;
  create table ddn as select ff48,fyear,count(*) as n
    from accr where not missing(ff48) and nmiss(tca_avg,cfo_l,cfo_t,cfo_f)=0 group by ff48,fyear;
  create table twn as select ff48,fyear,count(*) as n
    from accr where not missing(ff48) and nmiss(tca_lag,inv_lag,ds_lag,dr_lag)=0 group by ff48,fyear;
  create table mjn as select ff48,fyear,count(*) as n
    from accr where not missing(ff48) and nmiss(ta_lag,inv_lag,ds_lag,dr_lag,ppe_lag)=0 group by ff48,fyear;
  create table ddin as select a.* from accr a inner join ddn b on a.ff48=b.ff48 and a.fyear=b.fyear where b.n>=10 and nmiss(a.tca_avg,a.cfo_l,a.cfo_t,a.cfo_f)=0;
  create table twin as select a.* from accr a inner join twn b on a.ff48=b.ff48 and a.fyear=b.fyear where b.n>=10 and nmiss(a.tca_lag,a.inv_lag,a.ds_lag,a.dr_lag)=0;
  create table mjin as select a.* from accr a inner join mjn b on a.ff48=b.ff48 and a.fyear=b.fyear where b.n>=10 and nmiss(a.ta_lag,a.inv_lag,a.ds_lag,a.dr_lag,a.ppe_lag)=0;
  title "Accrual regression populations";
  select 'DD' as model,count(*) as rows,count(distinct 10000*ff48+fyear) as groups from ddin
  union all select 'Teoh',count(*),count(distinct 10000*ff48+fyear) from twin
  union all select 'Modified Jones',count(*),count(distinct 10000*ff48+fyear) from mjin;
quit;
proc sort data=ddin; by ff48 fyear; run;
proc reg data=ddin noprint;
  by ff48 fyear;
  model tca_avg=cfo_l cfo_t cfo_f;
  output out=ddout r=sadd;
run;
proc sort data=twin; by ff48 fyear; run;
proc reg data=twin outest=twcoef noprint;
  by ff48 fyear;
  model tca_lag=inv_lag ds_lag / noint;
  output out=twout r=twraw;
run;
proc sort data=mjin; by ff48 fyear; run;
proc reg data=mjin outest=mjcoef noprint;
  by ff48 fyear;
  model ta_lag=inv_lag ds_lag ppe_lag / noint;
  output out=mjout r=mjraw;
run;
data twcoef2; set twcoef; if _type_='PARMS'; keep ff48 fyear ds_lag; rename ds_lag=tw_brev; run;
data mjcoef2; set mjcoef; if _type_='PARMS'; keep ff48 fyear ds_lag; rename ds_lag=mj_brev; run;
proc sort data=twout; by ff48 fyear; run; proc sort data=twcoef2; by ff48 fyear; run;
proc sort data=mjout; by ff48 fyear; run; proc sort data=mjcoef2; by ff48 fyear; run;
data twadj;
  merge twout(keep=gvkey fyear ff48 dr_lag twraw) twcoef2; by ff48 fyear;
  sattww=twraw+tw_brev*dr_lag;
  keep gvkey fyear sattww;
run;
data mjadj;
  merge mjout(keep=gvkey fyear ff48 dr_lag mjraw) mjcoef2; by ff48 fyear;
  saamj=mjraw+mj_brev*dr_lag;
  keep gvkey fyear saamj;
run;
proc sort data=ddout(keep=gvkey fyear sadd); by gvkey fyear; run;
proc sort data=twadj; by gvkey fyear; run;
proc sort data=mjadj; by gvkey fyear; run;
data uaa0;
  merge ddout(keep=gvkey fyear sadd) twadj mjadj;
  by gvkey fyear;
  if nmiss(sadd,sattww,saamj)=0;
  uaadd=abs(sadd); uaattww=abs(sattww); uaamj=abs(saamj);
run;
proc univariate data=uaa0 noprint;
  var sadd; output out=cuts1 p1=saddlo p99=saddhi;
run;
proc univariate data=uaa0 noprint;
  var sattww; output out=cuts2 p1=twlo p99=twhi;
run;
proc univariate data=uaa0 noprint;
  var saamj; output out=cuts3 p1=mjlo p99=mjhi;
run;
proc univariate data=uaa0 noprint;
  var uaadd; output out=cuts4 p1=udlo p99=udhi;
run;
proc univariate data=uaa0 noprint;
  var uaattww; output out=cuts5 p1=utlo p99=uthi;
run;
proc univariate data=uaa0 noprint;
  var uaamj; output out=cuts6 p1=umlo p99=umhi;
run;
data allcuts;
  merge cuts1 cuts2 cuts3 cuts4 cuts5 cuts6;
run;
data uaa;
  if _n_=1 then set allcuts;
  set uaa0;
  sadd_w=max(saddlo,min(sadd,saddhi));
  sattww_w=max(twlo,min(sattww,twhi));
  saamj_w=max(mjlo,min(saamj,mjhi));
  uaadd_w=max(udlo,min(abs(sadd_w),udhi));
  uaattww_w=max(utlo,min(abs(sattww_w),uthi));
  uaamj_w=max(umlo,min(abs(saamj_w),umhi));
  drop saddlo saddhi twlo twhi mjlo mjhi udlo udhi utlo uthi umlo umhi;
run;
proc princomp data=uaa out=aqpc outstat=aqstat n=1;
  var uaadd_w uaattww_w uaamj_w;
run;
proc corr data=aqpc noprint outp=aqcorr;
  var uaadd_w uaattww_w uaamj_w; with prin1;
run;
data aqsgn;
  set aqcorr;
  if upcase(_type_)='CORR' and upcase(_name_)='PRIN1';
  orient=sign(sum(of uaadd_w uaattww_w uaamj_w));
  keep orient;
run;
data aqfirm;
  if _n_=1 then set aqsgn;
  set aqpc(keep=gvkey fyear prin1 uaadd_w uaattww_w uaamj_w);
  aq=-orient*prin1;
  label aq='Accounting quality (oriented first PC)';
run;
proc sql;
  title "AQ component diagnostics";
  select count(*) as firm_years, mean(aq) as mean_aq, std(aq) as sd_aq,
         min(aq) as min_aq, max(aq) as max_aq
  from aqfirm;
  select _type_,_name_,uaadd_w,uaattww_w,uaamj_w from aqstat where upcase(_type_)='SCORE';
quit;

/* Dated annual rating state. Blank rows replace prior nonblank grades as of that month. */
data ratevent;
  set ra.adsprate(keep=gvkey datadate splticrm spsdrm spsticrm where=(datadate between '01jan1987'd and '31dec2008'd));
  if not missing(gvkey) and not missing(datadate);
  grade=upcase(strip(splticrm)); event=0;
  keep gvkey datadate grade event;
run;
data fyevent;
  set comp1;
  event=1;
  keep gvkey datadate fyear at act lct lt ceq csho prcc_f wcap re ebit sale ni lag_ni dlc dltt dp ppent cogs cfo tc ff48 sic;
run;
data ratevents; length gvkey $7; set ratevent fyevent; run;
proc sort data=ratevents; by gvkey datadate event; run;
data firmstate;
  set ratevents;
  by gvkey datadate event;
  length lastgrade $15;
  retain lastgrade ratingdate ratingseen;
  if first.gvkey then do; call missing(lastgrade,ratingdate); ratingseen=0; end;
  if event=0 then do; lastgrade=grade; ratingdate=datadate; ratingseen=1; end;
  else do;
    grade=lastgrade; ratedate=ratingdate; rating_seen=ratingseen;
    if not missing(grade) and grade not in ('N.M.','SUSPENDED') then nr=0; else nr=1;
    ig=(grade in ('AAA','AA+','AA','AA-','A+','A','A-','BBB+','BBB'));
    ig_broad=(ig or grade='BBB-');
    nr_appx=1-nr;
    if at>0 then do;
      if nmiss(wcap,re,ebit,prcc_f,csho,lt,sale)=0 and lt>0 then zscore=1.2*wcap/at+1.4*re/at+3.3*ebit/at+0.6*(prcc_f*csho)/lt+sale/at;
      if nmiss(at,lt,wcap,lct,act,ni,lag_ni)=0 and at>0 and act>0 and (abs(ni)+abs(lag_ni))>0 then oscore=-1.32-.407*log(at)+6.03*lt/at-1.43*wcap/at+.076*lct/act-1.72*(lt>at)-.521*(ni-lag_ni)/(abs(ni)+abs(lag_ni));
      if nmiss(act,lct,ppent,cogs,dp)=0 and act+ppent>0 and cogs>0 and dp>0 then assetmat=(act/(act+ppent))*(act/cogs)+(ppent/(act+ppent))*(ppent/dp);
    end;
    output;
  end;
  keep gvkey fyear datadate grade ratedate rating_seen nr nr_appx ig ig_broad zscore oscore assetmat at act lct lt ceq csho prcc_f wcap re ebit sale ni lag_ni dlc dltt dp ppent cogs cfo tc ff48 sic;
run;
proc sort data=firmstate nodupkey; by gvkey fyear; run;
proc sql;
  title "Rating coverage in fiscal-year frame";
  select count(*) as firm_years, sum(rating_seen=0) as no_source_row,
         sum(grade='') as latest_blank, sum(grade='N.M.') as nm_value,
         sum(grade='SUSPENDED') as suspended, sum(grade='BBB-') as bbb_minus,
         sum(ig=1) as literal_bbb_or_higher, sum(ig_broad=1) as broad_bbb_or_higher
  from firmstate;
quit;

/* CRSP link history is read now; daily and monthly paths are limited to debt-linked firm-years below. */
data ccm0;
  set cc.ccmxpf_linktable(keep=gvkey linkprim lpermno linktype linkdt linkenddt
       where=(linktype in ('LC','LU') and linkprim in ('P','C')));
run;

/* Screen DealScan facilities and retain one complete LIBOR All-in-Drawn price per facility. */
data company;
  set dl.company(keep=companyid company ticker publicprivate country primarysiccode);
  if upcase(strip(country))='USA';
  sic=input(strip(vvalue(primarysiccode)),??best12.);
  namekey=compress(upcase(company),'','kad');
  ctick=upcase(strip(ticker));
  keep companyid company ticker publicprivate country sic namekey ctick;
run;
data fac0;
  set dl.facility(keep=facilityid packageid borrowercompanyid ticker facilitystartdate facilityenddate primarypurpose secondarypurpose facilityamt maturity secured loantype seniority currency
      where=(facilitystartdate between '01jan1988'd and '31dec2008'd));
  if not missing(facilityid) and not missing(borrowercompanyid);
  ftick=upcase(strip(ticker));
run;
data price0;
  set dl.currfacpricing(keep=facilityid baserate allindrawn where=(upcase(strip(baserate))='LIBOR' and not missing(allindrawn)));
run;
proc sort data=price0 out=price1 nodupkey; by facilityid baserate allindrawn; run;
proc sql;
  create table pricecnt as select facilityid,count(*) as n from price1 group by facilityid;
  create table price as select a.* from price1 a inner join pricecnt b on a.facilityid=b.facilityid where b.n=1;
  create table loan0 as
  select f.facilityid,f.packageid,f.borrowercompanyid,f.facilitystartdate as issue_date,
         f.facilityenddate,f.primarypurpose,f.secondarypurpose,f.facilityamt,f.maturity,
         f.secured,f.loantype,f.seniority,f.currency,f.ftick,c.company,c.namekey,c.ctick,
         c.sic,p.allindrawn as spread,k.borrowercompanyid as package_borrower
  from fac0 f inner join company c on f.borrowercompanyid=c.companyid
  inner join price p on f.facilityid=p.facilityid
  left join dl.package k on f.packageid=k.packageid
  where upcase(strip(c.publicprivate))='PUBLIC' and
        not ((c.sic between 4900 and 4999) or (c.sic between 6000 and 6999)) and
        (index(upcase(f.loantype),'TERM LOAN')=1 or index(upcase(f.loantype),'REVOLVER/LINE')=1 or upcase(strip(f.loantype))='364-DAY FACILITY') and
        upcase(strip(f.seniority))='SENIOR' and (missing(k.borrowercompanyid) or k.borrowercompanyid=f.borrowercompanyid);
  title "DealScan facility and price screens";
  select count(*) as rows,count(distinct facilityid) as facilities,count(distinct borrowercompanyid) as companies,
         sum(not missing(secured)) as collateral_nonmissing,sum(not missing(spread)) as priced
  from loan0;
  select upcase(strip(secured)) as secured_value,count(*) as n from loan0 group by calculated secured_value;
quit;

/* DATA-step key construction precedes all exact company-name matches. */
data stock;
  set cr.dsenames(keep=permno namedt nameendt shrcd ncusip ticker comnam
     where=(shrcd in (10,11) and namedt<='31dec2008'd and (missing(nameendt) or nameendt>='01jan1988'd)));
  namekey=compress(upcase(comnam),'','kad');
  tkey=upcase(strip(ticker));
  cusip6=substrn(upcase(strip(ncusip)),1,6);
  if missing(namekey) then delete;
run;
data stockhist;
  set cr.dsenames(keep=permno namedt nameendt shrcd ncusip ticker comnam where=(shrcd in (10,11) and namedt<='31dec2008'd));
  cusip6=substrn(upcase(strip(ncusip)),1,6);
  if not missing(cusip6);
  keep permno namedt nameendt shrcd cusip6 ticker comnam;
run;
data loans_key;
  set loan0;
  issue_year=year(issue_date);
  if missing(facilityid) or missing(namekey) then delete;
run;
proc sql;
  create table lncand as
  select distinct a.facilityid,a.issue_date,a.namekey,a.ftick,a.ctick,
         s.permno,l.gvkey, (not missing(a.ftick) and a.ftick=s.tkey) as ticker_agree
  from loans_key a inner join stock s on a.namekey=s.namekey and s.namedt<=a.issue_date and (missing(s.nameendt) or s.nameendt>=a.issue_date)
  inner join ccm0 l on s.permno=l.lpermno and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
       and (missing(l.linkdt) or l.linkdt<=a.issue_date) and (missing(l.linkenddt) or l.linkenddt>=a.issue_date);
  create table lgv as select facilityid,gvkey,max(ticker_agree) as ticker_agree from lncand group by facilityid,gvkey;
  create table lcnt as select facilityid,count(distinct gvkey) as ngv from lgv group by facilityid;
  create table loans_link as select a.*,b.gvkey,b.ticker_agree,c.ngv from loans_key a
    inner join lgv b on a.facilityid=b.facilityid inner join lcnt c on a.facilityid=c.facilityid where c.ngv=1;
  title "DealScan dated issuer links";
  select count(*) as eligible_facilities,sum(ngv=1) as unique_name_gvkey,
         sum(ticker_agree=1) as exact_name_ticker_agree,
         sum(ticker_agree=0) as exact_name_only
  from loans_link;
quit;

/* SDC bond sample: issuer CUSIP6 is for equity linkage; CUSIP9 is not. */
data bond0;
  set ni.wrds_ni_details(keep=master_deal_no master_deal_date principalamount bpspread cusip cusip9 isin currency market nation calltypelong cvtdate cvtenddate cvtprice cvtshares qmaturity security sicp description tranche_id
       where=(master_deal_date between '01jan1988'd and '31dec2008'd));
  length sec_text $256;
  c6=substrn(upcase(strip(cusip)),1,6); c9=upcase(strip(cusip9));
  sec_text=upcase(strip(security));
  issue_year=year(master_deal_date); shortcut_fyear=issue_year-1;
  if index(sec_text,'BOND')=0 and index(sec_text,'NOTE')=0 and index(sec_text,'NTS')=0 and
     index(sec_text,'DEBT')=0 and index(sec_text,'DEBENT')=0 and index(sec_text,'CERT')=0 and
     index(sec_text,'COMMERCIAL PAPER')=0 then delete;
  bond_amt=principalamount; spread=bpspread;
  if market ne 'U.S. Public' or nation ne 'United States' or currency ne 'US' then delete;
  if missing(principalamount) or principalamount<=0 or missing(bpspread) then delete;
  if nmiss(cvtdate,cvtenddate,cvtprice,cvtshares)<4 then delete;
  if upcase(substrn(strip(calltypelong),1,15)) ne 'NON-CALLABLE TO' then delete;
  if not missing(qmaturity) and qmaturity>master_deal_date then mat_months=(qmaturity-master_deal_date)/30.4375;
  else mat_months=.;
  coll_sdc=.;
  if index(sec_text,'UNSECURED')>0 then coll_sdc=0;
  else if index(sec_text,'SECURED')>0 then coll_sdc=1;
  if missing(tranche_id) then bond_key=strip(vvalue(master_deal_no));
  else bond_key=strip(vvalue(tranche_id));
  if not missing(c6);
run;
proc sql;
  title "SDC issue term screen";
  select count(*) as bonds,count(distinct bond_key) as distinct_bond_keys,
         sum(not missing(mat_months)) as maturity_available,
         sum(not missing(coll_sdc)) as direct_security_classified
  from bond0;
  select sec_text,count(*) as n,sum(coll_sdc=1) as direct_secured,sum(coll_sdc=0) as direct_unsecured
  from bond0 group by sec_text order by n desc;
quit;
proc sql;
  create table bondcand as
  select distinct b.bond_key,b.master_deal_date,b.c6,b.c9,s.permno,l.gvkey
  from bond0 b inner join stock s on b.c6=s.cusip6 and s.namedt<=b.master_deal_date and (missing(s.nameendt) or s.nameendt>=b.master_deal_date)
  inner join ccm0 l on s.permno=l.lpermno and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
      and (missing(l.linkdt) or l.linkdt<=b.master_deal_date) and (missing(l.linkenddt) or l.linkenddt>=b.master_deal_date);
  create table bgv as select distinct bond_key,gvkey from bondcand;
  create table bcnt as select bond_key,count(distinct gvkey) as ngv from bgv group by bond_key;
  create table bonds_link as select b.*,g.gvkey,c.ngv from bond0 b inner join bgv g on b.bond_key=g.bond_key
      inner join bcnt c on b.bond_key=c.bond_key where c.ngv=1;
  title "SDC dated issuer links";
  select count(*) as bonds,sum(ngv=1) as unique_gvkey,count(distinct gvkey) as firms from bonds_link;
quit;

/* Exact-issue FISD validation is separate from SDC issuer linkage. */
data fisd0;
  set fi.fisd_mergedissue(keep=complete_cusip issuer_id issue_id offering_date offering_amt security_level security_pledge maturity asset_backed bond_type convertible rule_144a redeemable);
  c9=upcase(strip(complete_cusip));
  if not missing(c9) and not missing(issue_id) and not missing(offering_date);
run;
proc sql;
  create table fmatch0 as
  select b.bond_key,b.c9,b.master_deal_date,b.qmaturity,b.principalamount,
         f.issue_id,f.security_level,f.security_pledge,f.offering_date,f.offering_amt,f.maturity as fisd_maturity,
         f.asset_backed,f.bond_type,f.convertible,f.rule_144a,f.redeemable,
         abs(b.master_deal_date-f.offering_date) as date_gap,
         abs(b.qmaturity-f.maturity) as maturity_gap,
         abs(b.principalamount*1000-f.offering_amt) as amount_gap
  from bond0 b inner join fisd0 f on b.c9=f.c9
  where not missing(b.principalamount) and not missing(b.qmaturity) and
        not missing(f.offering_amt) and not missing(f.maturity) and
        abs(b.master_deal_date-f.offering_date)<=14 and
        abs(b.qmaturity-f.maturity)<=31 and abs(b.principalamount*1000-f.offering_amt)<10;
  create table fcnt as select bond_key,count(distinct issue_id) as n_issue from fmatch0 group by bond_key;
  create table fmatch as select a.* from fmatch0 a inner join fcnt b on a.bond_key=b.bond_key and b.n_issue=1;
  create table fstatus as
  select bond_key,max(issue_id) as issue_id,max(security_level) as security_level,
         max(security_pledge) as security_pledge,max(redeemable) as redeemable,
         max(rule_144a) as rule_144a,max(convertible) as convertible,max(asset_backed) as asset_backed,
         max(case when security_level='SS' then 1 when security_level='SEN' then 0 else . end) as coll_fisd
  from fmatch group by bond_key;
  title "Unique exact FISD issue confirmation";
  select count(*) as matched_sdc_bonds,sum(coll_fisd=1) as SS_secured,sum(coll_fisd=0) as SEN_unsecured,
         sum(missing(coll_fisd)) as unclear_security
  from fstatus;
  select security_level,count(*) as n,sum(redeemable='N') as nonredeemable,
         sum(rule_144a='N') as non144a,sum(convertible='N') as nonconvertible,sum(asset_backed='N') as nonassetbacked
  from fmatch group by security_level;
quit;
proc sort data=fstatus; by bond_key; run;
proc sort data=bonds_link; by bond_key; run;
data bonds_link;
  length collateral_source $36;
  merge bonds_link(in=a) fstatus(keep=bond_key issue_id security_level security_pledge redeemable rule_144a convertible asset_backed coll_fisd);
  by bond_key;
  if a;
  collateral=coll_sdc;
  collateral_source='SDC explicit security';
  if missing(collateral) and not missing(coll_fisd) then do; collateral=coll_fisd; collateral_source='FISD unique exact issue'; end;
  if missing(collateral) then collateral_source='Unknown';
run;

/* Assemble one instrument row per distinct facility or bond issue. */
data loanrows;
  length type $8 instrument_id $80 purpose $120 collateral_source $36;
  set loans_link;
  type='Loan'; instrument_id=cats('L',strip(vvalue(facilityid)));
  obs_date=issue_date; year=year(obs_date); shortcut_fyear=year(obs_date)-1; public=0;
  if not missing(primarypurpose) then purpose=upcase(strip(primarypurpose));
  else if not missing(secondarypurpose) then purpose=upcase(strip(secondarypurpose));
  else purpose='Loan purpose unavailable';
  amount=facilityamt/1000000;
  if maturity>0 and maturity<=600 then mat_months=maturity;
  else if facilityenddate>issue_date then mat_months=intck('month',issue_date,facilityenddate,'c');
  else mat_months=.;
  collateral=.;
  if upcase(strip(secured))='YES' then do; collateral=1; collateral_source='DealScan Yes/No'; end;
  else if upcase(strip(secured))='NO' then do; collateral=0; collateral_source='DealScan Yes/No'; end;
  else collateral_source='Unknown';
  exact_name_ticker=ticker_agree;
  keep type instrument_id obs_date year public shortcut_fyear facilityid packageid gvkey spread amount mat_months collateral collateral_source purpose exact_name_ticker;
run;
data bondrows;
  length type $8 instrument_id $80 purpose $120 collateral_source $36;
  set bonds_link;
  type='Bond'; instrument_id=cats('B',strip(bond_key));
  obs_date=master_deal_date; year=year(obs_date); public=1;
  purpose='Public bond purpose unavailable'; amount=bond_amt;
  keep type instrument_id obs_date year public shortcut_fyear bond_key gvkey spread amount mat_months collateral collateral_source purpose;
run;
data debt0raw;
  set loanrows bondrows;
  obs_id=_n_;
  label obs_id='Debt observation key' public='Public bond choice' spread='AIS Drawn or Treasury spread (bp)'
        collateral='Collateral indicator' mat_months='Maturity (months)' amount='Issue amount (native USD millions)';
run;
proc sql;
  create table fiscal_assigned as
  select d.*,f.fyear,f.datadate as accounting_datadate,g.datadate as next_datadate,
         f.ratedate as rating_date,
         f.sic as issuer_sic,(f.fyear ne d.shortcut_fyear) as shortcut_disagree,
         d.obs_date-f.datadate as days_since_accounting_fye,
         g.datadate-f.datadate as fiscal_period_days,(d.obs_date=g.datadate) as issue_on_fye
  from debt0raw d inner join firmstate f
    on d.gvkey=f.gvkey and d.obs_date>f.datadate and d.obs_date-f.datadate<=548
  inner join firmstate g
    on f.gvkey=g.gvkey and g.fyear=f.fyear+1 and g.datadate>=d.obs_date
       and g.datadate>f.datadate and g.datadate-f.datadate between 300 and 550;
  create table debt0 as
  select * from fiscal_assigned
  where not missing(issuer_sic) and not ((issuer_sic between 4900 and 4999) or (issuer_sic between 6000 and 6999));
  title "Assigned rating dates after the original 31DEC2002 guard";
  select year,type,count(*) as debt_rows,
         sum(not missing(rating_date) and rating_date>'31dec2002'd) as rating_after_guard,
         sum(missing(rating_date)) as no_rating_date,
         min(rating_date) as first_rating_date format=date9.,
         max(rating_date) as last_rating_date format=date9.
  from fiscal_assigned
  group by year,type order by year,type;
quit;
proc sort data=debt0 nodupkey; by obs_id; run;
proc sql;
  title "Debt issuer-link population";
  select count(*) as linked_before_fiscal_assignment from debt0raw;
  select count(*) as assigned_to_fiscal_calendar,
         sum(shortcut_disagree) as differs_from_calendar_minus_one,
         median(days_since_accounting_fye) as median_days_after_prior_fye,
         min(fiscal_period_days) as min_adjacent_fy_days,max(fiscal_period_days) as max_adjacent_fy_days,
         sum(issue_on_fye) as issues_exactly_on_next_fye
  from fiscal_assigned;
  select count(*) as screened_rows,sum(public=0) as loan_facilities,sum(public=1) as public_bonds,
         count(distinct gvkey) as gvkeys,min(year) as first_issue_year,max(year) as last_issue_year
  from debt0;
  select year,type,count(*) as n,sum(not missing(spread)) as spread_n,sum(not missing(mat_months)) as maturity_n,
         sum(not missing(collateral)) as collateral_n
  from debt0 group by year,type order by year,type;
quit;

/* Debt-linked annual states define the bounded daily and monthly EDF pull. */
proc sql;
  create table needed_fy as
  select distinct d.gvkey,d.fyear,f.datadate,f.dlc,f.dltt,f.prcc_f,f.csho,
         f.prcc_f*f.csho as comp_equity_m,
         (f.dlc+.5*f.dltt)*1000 as face_k
  from debt0 d inner join firmstate f on d.gvkey=f.gvkey and d.fyear=f.fyear;
  create table linkcand as
  select distinct n.gvkey,n.fyear,n.datadate,n.dlc,n.dltt,n.prcc_f,n.csho,n.comp_equity_m,n.face_k,
         l.lpermno as permno,l.linkprim,l.linkdt,l.linkenddt
  from needed_fy n inner join ccm0 l on n.gvkey=l.gvkey
  where l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    and (missing(l.linkdt) or l.linkdt<=n.datadate)
    and (missing(l.linkenddt) or l.linkenddt>=n.datadate)
    and n.dlc>=0 and n.dltt>=0 and n.face_k>0;
  create table linkcnt as
  select gvkey,fyear,datadate,
         count(distinct case when linkprim='P' then permno else . end) as np,
         count(distinct case when linkprim='C' then permno else . end) as nc
  from linkcand group by gvkey,fyear,datadate;
  create table linkchoose as
  select a.*,
         case when a.linkprim='P' then 'P' else 'C' end as link_source length=1
  from linkcand a inner join linkcnt b on a.gvkey=b.gvkey and a.fyear=b.fyear and a.datadate=b.datadate
  where (b.np=1 and a.linkprim='P') or (b.np=0 and b.nc=1 and a.linkprim='C');
quit;
proc sort data=linkchoose; by gvkey fyear datadate permno descending linkdt descending linkenddt; run;
data firmperm;
  set linkchoose;
  by gvkey fyear datadate permno;
  if first.permno;
run;
proc sql;
  title "Unique debt-year CRSP links before daily pull";
  select count(*) as eligible_firm_years,count(distinct gvkey) as firms,
         sum(link_source='P') as unique_primary,sum(link_source='C') as unique_secondary
  from firmperm;
  create table deq as
  select p.gvkey,p.fyear,p.datadate,p.permno,p.link_source,p.linkdt,p.linkenddt,
         p.dlc,p.dltt,p.prcc_f,p.csho,p.comp_equity_m,p.face_k,
         d.date,abs(d.prc)*d.shrout as equity_k
  from firmperm p inner join cr.dsf d
    on p.permno=d.permno and d.date<=p.datadate and d.date>=p.datadate-365
       and (missing(p.linkdt) or d.date>=p.linkdt)
       and (missing(p.linkenddt) or d.date<=p.linkenddt)
  where d.prc ne . and d.shrout>0;
  create table dailydates as
  select gvkey,fyear,datadate,permno,max(date) as daily_date
  from deq group by gvkey,fyear,datadate,permno;
  create table daily_equity as
  select a.gvkey,a.fyear,a.datadate,a.permno,a.daily_date,count(d.date) as date_matches,
         min(d.equity_k) as equity_daily_k
  from dailydates a left join deq d
    on a.gvkey=d.gvkey and a.fyear=d.fyear and a.datadate=d.datadate and a.permno=d.permno and a.daily_date=d.date
  group by a.gvkey,a.fyear,a.datadate,a.permno,a.daily_date;
  create table msfdates as
  select p.gvkey,p.fyear,p.datadate,p.permno,max(m.date) as msfdate
  from firmperm p inner join cr.msf m
    on p.permno=m.permno and m.date<=p.datadate and m.date>=p.datadate-31
       and (missing(p.linkdt) or m.date>=p.linkdt)
       and (missing(p.linkenddt) or m.date<=p.linkenddt)
  where m.prc ne . and m.shrout>0
  group by p.gvkey,p.fyear,p.datadate,p.permno;
  create table msfeq as
  select a.gvkey,a.fyear,a.datadate,a.permno,a.msfdate,abs(m.prc)*m.shrout as equity_msf_k
  from msfdates a inner join cr.msf m on a.permno=m.permno and a.msfdate=m.date
  where m.prc ne . and m.shrout>0;
  title "USD-million amount diagnostics";
  select type,count(*) as records,median(d.amount) as median_amount_usd_m,median(f.at) as median_assets_compustat_m,
         median(d.amount/f.at) as median_amount_to_assets
  from debt0 d left join firmstate f on d.gvkey=f.gvkey and d.fyear=f.fyear
  group by d.type;
  select count(*) as unique_fisd_matches,
         median(principalamount) as median_sdc_principal_m,median(offering_amt) as median_fisd_offering_k,
         median(offering_amt/(principalamount*1000)) as median_fisd_to_sdc_scale,
         max(abs(offering_amt-principalamount*1000)) as max_native_amount_gap_k
  from fmatch;
quit;
data _null_;
  set daily_equity;
  if date_matches ne 1 then do;
    put 'ERROR: DEQ does not have exactly one selected-date row for a firm-year-security.';
    abort cancel 8;
  end;
run;
proc sort data=deq; by date; run;
data rates;
  set fr.rates_daily(keep=date dgs1 dtb1yr where=(date between '01jan1986'd and '31dec2008'd));
  evt=0;
  keep date evt dgs1 dtb1yr;
run;
data eqevents;
  set deq;
  evt=1; dgs1=.; dtb1yr=.;
run;
data evall; set rates eqevents; run;
proc sort data=evall; by date evt; run;
data eqrate;
  set evall;
  retain lastdgs lastdtb;
  if evt=0 then do;
    if not missing(dgs1) then lastdgs=dgs1;
    if not missing(dtb1yr) then lastdtb=dtb1yr;
  end;
  else do;
    dgs1=lastdgs; dtb1yr=lastdtb;
    if not missing(dgs1) and equity_k>0 then output;
  end;
  keep gvkey fyear datadate permno link_source linkdt linkenddt date equity_k dgs1 dtb1yr dlc dltt prcc_f csho comp_equity_m face_k;
run;
proc sort data=eqrate; by gvkey fyear date; run;
data edf_solved;
  set eqrate;
  by gvkey fyear date;
  array eq[300] _temporary_;
  array rate[300] _temporary_;
  retain n;
  length edf_status $24;
  if first.fyear then do; n=0; call missing(edf_status); end;
  if n<300 then do; n+1; eq[n]=equity_k; rate[n]=log(1+dgs1/100); end;
  if last.fyear then do;
    edf_status='NO_DAILY_SUPPORT';
    if n>=200 and dlc>=0 and dltt>=0 and face_k>0 and eq[n]>0 then do;
      sumr=0; sumsq=0; nr=0;
      do i=2 to n;
        if eq[i]>0 and eq[i-1]>0 then do;
          rr=log(eq[i]/eq[i-1]); sumr=sumr+rr; sumsq=sumsq+rr*rr; nr+1;
        end;
      end;
      if nr>=199 then do;
        sigmae=sqrt(max(0,(sumsq-sumr*sumr/nr)/(nr-1)))*sqrt(252);
        sigma=sigmae*eq[n]/(eq[n]+face_k);
        edf_status='NOT_CONVERGED';
        if sigma<=0 then edf_status='ZERO_INITIAL_VOL';
        do outer=1 to 100 while(sigma>0);
          sumr=0; sumsq=0; nr=0; prevv=.; bad=0;
          do i=1 to n;
            e=eq[i]; rrisk=rate[i]; disc=face_k*exp(-rrisk);
            lo=e; hi=e+disc; v=hi; val=.;
            do inner=1 to 90;
              d1=(log(v/face_k)+rrisk+.5*sigma*sigma)/sigma;
              d2=d1-sigma;
              cval=v*probnorm(d1)-disc*probnorm(d2);
              val=cval-e;
              if abs(val)<=1e-11*e then leave;
              if val>0 then hi=v; else lo=v;
              deriv=probnorm(d1);
              if deriv>1e-12 then nxt=v-val/deriv; else nxt=.5*(lo+hi);
              if not (nxt>lo and nxt<hi) then nxt=.5*(lo+hi);
              v=nxt;
            end;
            if inner>90 or v<=0 or missing(val) then do; bad=1; leave; end;
            if i>1 and prevv>0 then do;
              rr=log(v/prevv); sumr=sumr+rr; sumsq=sumsq+rr*rr; nr+1;
            end;
            prevv=v;
          end;
          if bad or nr<199 then do; edf_status='ROOT_OR_RETURN_FAIL'; leave; end;
          sigma_new=sqrt(max(0,(sumsq-sumr*sumr/nr)/(nr-1)))*sqrt(252);
          mu=sumr/nr*252; change=abs(sigma_new-sigma);
          if sigma_new<=0 then do; edf_status='ZERO_ASSET_VOL'; leave; end;
          sigma=sigma_new;
          if change<.001 then do;
            e=eq[n]; rrisk=rate[n]; disc=face_k*exp(-rrisk);
            lo=e; hi=e+disc; finalv=hi; finalr=.;
            do inner2=1 to 90;
              d1=(log(finalv/face_k)+rrisk+.5*sigma*sigma)/sigma;
              d2=d1-sigma;
              finalr=finalv*probnorm(d1)-disc*probnorm(d2)-e;
              if abs(finalr)<=1e-11*e then leave;
              if finalr>0 then hi=finalv; else lo=finalv;
              deriv=probnorm(d1);
              if deriv>1e-12 then nxt=finalv-finalr/deriv; else nxt=.5*(lo+hi);
              if not (nxt>lo and nxt<hi) then nxt=.5*(lo+hi);
              finalv=nxt;
            end;
            if inner2<=90 and finalv>0 and not missing(finalr) then do;
              finalr=finalv*probnorm((log(finalv/face_k)+rrisk+.5*sigma*sigma)/sigma)-disc*probnorm((log(finalv/face_k)+rrisk+.5*sigma*sigma)/sigma-sigma)-e;
              dd=(log(finalv/face_k)+mu-.5*sigma*sigma)/sigma;
              edf=probnorm(-dd); edf_status='CONVERGED'; leave;
            end;
            else do; edf_status='FINAL_ROOT_FAIL'; leave; end;
          end;
        end;
      end;
      else edf_status='TOO_FEW_RETURNS';
    end;
    else if n<200 then edf_status='NO_DAILY_SUPPORT';
    else edf_status='INVALID_FACE_OR_EQUITY';
    equity_comp_k=comp_equity_m*1000;
    if n>0 then do;
      if equity_comp_k>0 and eq[n]>0 then scale_ratio=eq[n]/equity_comp_k;
    end;
    output;
  end;
  keep gvkey fyear datadate permno link_source linkdt linkenddt n sigmae sigma mu dd edf edf_status change face_k finalv finalr equity_k equity_comp_k scale_ratio;
  rename face_k=face;
run;
proc sql;
  create table edf_firm as
  select n.gvkey,n.fyear,n.datadate,n.dlc,n.dltt,n.prcc_f,n.csho,n.comp_equity_m,n.face_k as face,
         p.permno,p.link_source,p.linkdt,p.linkenddt,e.n,e.sigmae,e.sigma,e.mu,e.dd,e.edf,
         case when n.dlc<0 or n.dltt<0 or n.face_k<=0 then 'INVALID_FACE'
              when missing(p.permno) then 'NO_UNIQUE_LINK'
              when missing(e.edf_status) then 'NO_DAILY_SUPPORT' else e.edf_status end as edf_status length=24,
         e.change,e.finalv,e.finalr,d.daily_date,d.equity_daily_k as equity_k,
         n.comp_equity_m*1000 as equity_comp_k,
         case when n.comp_equity_m>0 and d.equity_daily_k>0 then d.equity_daily_k/(n.comp_equity_m*1000) else . end as scale_ratio,
          (not missing(d.daily_date) and d.daily_date=n.datadate) as same_date_daily_comp,
          case when not missing(d.daily_date) and d.daily_date=n.datadate and n.comp_equity_m>0 and d.equity_daily_k>0 then d.equity_daily_k/(n.comp_equity_m*1000) else . end as daily_comp_exact_ratio,
          n.datadate-d.daily_date as daily_fye_gap_days,
         m.msfdate,m.equity_msf_k,
         case when m.equity_msf_k>0 and d.equity_daily_k>0 then d.equity_daily_k/m.equity_msf_k else . end as daily_to_monthly,
          case when not missing(d.daily_date) and not missing(m.msfdate) and d.daily_date=m.msfdate and m.equity_msf_k>0 and d.equity_daily_k>0 then d.equity_daily_k/m.equity_msf_k else . end as daily_msf_exact_ratio,
         case when m.equity_msf_k>0 and n.comp_equity_m>0 then m.equity_msf_k/(n.comp_equity_m*1000) else . end as monthly_to_compustat,
         (not missing(d.daily_date) and not missing(m.msfdate) and d.daily_date=m.msfdate) as same_date_daily_monthly,
          (not missing(m.msfdate) and m.msfdate=n.datadate) as same_date_monthly_comp,
          case when not missing(m.msfdate) and m.msfdate=n.datadate and m.equity_msf_k>0 and n.comp_equity_m>0 then m.equity_msf_k/(n.comp_equity_m*1000) else . end as monthly_comp_exact_ratio
  from needed_fy n left join firmperm p on n.gvkey=p.gvkey and n.fyear=p.fyear
  left join edf_solved e on n.gvkey=e.gvkey and n.fyear=e.fyear
  left join daily_equity d on n.gvkey=d.gvkey and n.fyear=d.fyear
  left join msfeq m on n.gvkey=m.gvkey and n.fyear=m.fyear;
  title "EDF diagnostics and native equity scale";
  select edf_status,count(*) as firm_years,mean(n) as mean_daily_n,min(n) as min_daily_n,max(n) as max_daily_n,
         mean(edf) as mean_edf,median(edf) as median_edf
  from edf_firm group by edf_status;
   select count(scale_ratio) as nearest_fye_daily_comp_checks,median(scale_ratio) as med_near_fye_daily_comp_ratio,
          median(daily_fye_gap_days) as median_daily_fye_gap_days,
          sum(same_date_daily_comp=1) as exact_date_daily_comp_checks,median(daily_comp_exact_ratio) as median_exact_daily_comp_ratio
   from edf_firm;
   select count(monthly_to_compustat) as nearest_fye_monthly_comp_checks,median(monthly_to_compustat) as med_near_fye_monthly_comp_ratio,
          sum(same_date_monthly_comp=1) as exact_date_monthly_comp_checks,median(monthly_comp_exact_ratio) as median_exact_monthly_comp_ratio,
          sum(same_date_daily_monthly=1) as same_date_daily_monthly_checks,median(daily_msf_exact_ratio) as median_exact_daily_monthly_ratio
   from edf_firm;
quit;

/* Public-market access: any linked public SDC issue strictly before the focal debt date. */
data hist0;
  set ni.wrds_ni_details(keep=master_deal_date cusip market nation currency security principalamount qmaturity
      where=(master_deal_date between '01jan1962'd and '31dec2008'd and market='U.S. Public' and nation='United States' and currency='US'));
  length sec_text $256;
  issue_date=master_deal_date; c6=substrn(upcase(strip(cusip)),1,6); sec_text=upcase(strip(security));
  debt_type=(index(sec_text,'BOND')>0 or index(sec_text,'NOTE')>0 or index(sec_text,'NTS')>0 or
             index(sec_text,'DEBT')>0 or index(sec_text,'DEBENT')>0 or index(sec_text,'CERT')>0 or
             index(sec_text,'COMMERCIAL PAPER')>0);
  if not missing(c6) and debt_type and principalamount>0 and not missing(qmaturity) and qmaturity>issue_date;
  keep issue_date c6 sec_text;
run;
proc sql;
  create table histcand as
  select distinct h.issue_date,l.gvkey
  from hist0 h inner join stockhist s on h.c6=s.cusip6 and s.namedt<=h.issue_date and (missing(s.nameendt) or s.nameendt>=h.issue_date)
  inner join ccm0 l on s.permno=l.lpermno and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
      and (missing(l.linkdt) or l.linkdt<=h.issue_date) and (missing(l.linkenddt) or l.linkenddt>=h.issue_date);
  create table cap as
  select d.obs_id,max(case when not missing(h.issue_date) and h.issue_date<d.obs_date then 1 else 0 end) as capital_access
  from debt0 d left join histcand h on d.gvkey=h.gvkey and h.issue_date<d.obs_date
  group by d.obs_id;
quit;

/* Join the preceding fiscal year and construct firm controls in Compustat units. */
proc sql;
  create table debt1 as
  select d.*,f.at,f.act,f.lct,f.lt,f.ceq,f.csho,f.prcc_f,f.wcap,f.re,f.ebit,f.sale,f.ni,f.lag_ni,
         f.dlc,f.dltt,f.dp,f.ppent,f.cogs,f.assetmat,f.zscore,f.oscore,f.nr,f.nr_appx,f.ig,f.ig_broad,
         f.grade,f.ratedate,f.rating_seen,f.sic,f.ff48,a.aq,a.uaadd_w,a.uaattww_w,a.uaamj_w,
         e.edf,e.edf_status,e.n as edf_daily_n,e.sigmae,e.sigma,e.mu,e.dd,e.face,e.finalv,e.finalr,
         e.daily_date,e.equity_k,e.equity_comp_k,e.scale_ratio,e.msfdate,e.equity_msf_k,
         e.daily_to_monthly,e.daily_msf_exact_ratio,e.monthly_to_compustat,e.same_date_daily_monthly,
          e.same_date_daily_comp,e.daily_comp_exact_ratio,e.daily_fye_gap_days,
          e.same_date_monthly_comp,e.monthly_comp_exact_ratio,
         c.capital_access
  from debt0 d left join firmstate f on d.gvkey=f.gvkey and d.fyear=f.fyear
  left join aqfirm a on d.gvkey=a.gvkey and d.fyear=a.fyear
  left join edf_firm e on d.gvkey=e.gvkey and d.fyear=e.fyear
  left join cap c on d.obs_id=c.obs_id;
quit;
data debt2;
  set debt1;
  if at>0 then log_assets=log(at);
  if at>0 and nmiss(ceq,prcc_f,csho)=0 then market_book=(at-ceq+prcc_f*csho)/at;
  if at>0 and not missing(dltt) then leverage=dltt/at;
  if at>0 and not missing(ppent) then tangibility=ppent/at;
  if at>0 and nmiss(act,lct)=0 and lct>0 then current_ratio=act/lct;
  if amount>0 and at>0 then concentration=log(amount/at);
  if amount>0 then log_amount=log(amount);
  if mat_months>0 then log_maturity=log(mat_months);
  if not missing(capital_access) then cap_access=capital_access;
  if nmiss(aq,log_assets,market_book,leverage,tangibility,cap_access)=0 then choice_base=1; else choice_base=0;
  label log_assets='Log assets' market_book='Market-to-book' leverage='Leverage' tangibility='Tangibility'
        current_ratio='Current ratio' log_amount='Log amount' log_maturity='Log maturity';
run;

/* Pooled issue-weighted PCA and literal published-weight alternative. */
data riskpool;
  set debt2;
  if nmiss(zscore,oscore,edf,ig,nr)=0;
run;
proc standard data=riskpool mean=0 std=1 out=riskstd;
  var zscore oscore edf ig nr;
run;
data riskstd;
  set riskstd;
  risk_printed=.3064*zscore+.5141*oscore+.4317*edf+.4258*nr+.5237*ig;
run;
proc princomp data=riskpool out=riskpc outstat=riskstat n=1;
  var zscore oscore edf ig nr;
run;
proc corr data=riskpc noprint outp=riskcorr;
  var zscore oscore edf ig nr; with prin1;
run;
data risksign;
  set riskcorr;
  if upcase(_type_)='CORR' and upcase(_name_)='PRIN1';
  direction=-zscore+oscore+edf-ig+nr;
  orient=sign(direction);
  keep orient;
run;
proc sort data=riskpc; by obs_id; run;
proc sort data=riskstd(keep=obs_id risk_printed); by obs_id; run;
data riskfinal;
  if _n_=1 then set risksign;
  merge riskpc(keep=obs_id prin1) riskstd(keep=obs_id risk_printed);
  by obs_id;
  defrisk=orient*prin1;
  label defrisk='Default risk (oriented first PC)' risk_printed='Default risk (literal printed weights)';
run;
proc princomp data=riskpool out=riskpc_broad outstat=riskstat_broad n=1;
  var zscore oscore edf ig_broad nr;
run;
proc corr data=riskpc_broad noprint outp=riskcorr_broad;
  var zscore oscore edf ig_broad nr; with prin1;
run;
data risksign_broad;
  set riskcorr_broad;
  if upcase(_type_)='CORR' and upcase(_name_)='PRIN1';
  orient=sign(-zscore+oscore+edf-ig_broad+nr);
  keep orient;
run;
proc sort data=riskpc_broad; by obs_id; run;
data riskfinal_broad;
  if _n_=1 then set risksign_broad;
  set riskpc_broad(keep=obs_id prin1);
  defrisk_broad=orient*prin1;
  keep obs_id defrisk_broad;
run;
proc princomp data=riskpool out=riskpc_nrappx outstat=riskstat_nrappx n=1;
  var zscore oscore edf ig nr_appx;
run;
proc corr data=riskpc_nrappx noprint outp=riskcorr_nrappx;
  var zscore oscore edf ig nr_appx; with prin1;
run;
data risksign_nrappx;
  set riskcorr_nrappx;
  if upcase(_type_)='CORR' and upcase(_name_)='PRIN1';
  orient=sign(-zscore+oscore+edf-ig-nr_appx);
  keep orient;
run;
proc sort data=riskpc_nrappx; by obs_id; run;
data riskfinal_nrappx;
  if _n_=1 then set risksign_nrappx;
  set riskpc_nrappx(keep=obs_id prin1);
  defrisk_nrappx=orient*prin1;
  keep obs_id defrisk_nrappx;
run;
proc sort data=riskfinal; by obs_id; run;
proc sort data=riskfinal_broad; by obs_id; run;
proc sort data=riskfinal_nrappx; by obs_id; run;
data riskfinal_all;
  merge riskfinal riskfinal_broad riskfinal_nrappx;
  by obs_id;
run;
proc sql;
  title "Default-risk component diagnostics";
  select count(*) as issue_rows,mean(defrisk) as mean_score,std(defrisk) as sd_score,
         mean(risk_printed) as literal_mean,std(risk_printed) as literal_sd
  from riskfinal_all;
  select _type_,_name_,zscore,oscore,edf,ig,nr from riskstat where upcase(_type_)='SCORE';
  select count(*) as broad_rating_support,mean(defrisk_broad) as broad_mean,std(defrisk_broad) as broad_sd from riskfinal_all;
  select count(*) as appendix_nr_support,mean(defrisk_nrappx) as appendix_nr_mean,std(defrisk_nrappx) as appendix_nr_sd,
         max(abs(defrisk-defrisk_nrappx)) as max_nr_recode_pc_difference from riskfinal_all;
quit;
proc sort data=riskfinal; by obs_id; run;
proc sort data=debt2; by obs_id; run;
data final0;
  merge debt2(in=a) riskfinal_all(keep=obs_id defrisk risk_printed defrisk_broad defrisk_nrappx);
  by obs_id;
  if a;
  if nmiss(aq,log_assets,market_book,defrisk,tangibility,leverage,cap_access)=0 then choice_sample=1; else choice_sample=0;
  if nmiss(spread,log_amount,log_maturity,collateral,current_ratio,defrisk)=0 then t5_obs=1; else t5_obs=0;
  if nmiss(log_maturity,log_amount,assetmat,collateral,defrisk)=0 then t6_obs=1; else t6_obs=0;
  if not missing(collateral) then t7_observed=1; else t7_observed=0;
  if choice_sample=1 and t5_obs=1 then t5_sample=1; else t5_sample=0;
  if choice_sample=1 and t6_obs=1 then t6_sample=1; else t6_sample=0;
  if choice_sample=1 then t7_sample=1; else t7_sample=0;
  if t5_sample=1 then choice_t5=public; else choice_t5=.;
  if t6_sample=1 then choice_t6=public; else choice_t6=.;
  if public=0 and t7_sample=1 then coll_loan=collateral; else coll_loan=.;
  if public=1 and t7_sample=1 then coll_bond=collateral; else coll_bond=.;
  if t7_sample=1 then loan_selected=1-public; else loan_selected=.;
  if t7_sample=1 then bond_selected=public; else bond_selected=.;
  label choice_sample='Complete Table 4 selection frame' t5_sample='Table 5 complete observed terms'
        t6_sample='Table 6 complete observed terms' t7_sample='Table 7 full selection frame'
        coll_loan='Loan collateral flag' coll_bond='Bond collateral flag'
        capital_access='Prior public-debt access';
run;
proc sql;
  title "Model-specific attrition and benchmark counts";
  select count(*) as link_rows,sum(choice_sample) as table4_n,sum(choice_sample and public=0) as table4_loan,
         sum(choice_sample and public=1) as table4_bond,sum(choice_sample and public=1)/sum(choice_sample) as bond_share format=percent8.2
  from final0;
  select count(*) as all_linked,sum(choice_sample=0) as loss_choice_inputs,
         sum(t5_sample=1) as table5_total,sum(t5_sample=1 and public=0) as table5_loan,sum(t5_sample=1 and public=1) as table5_bond,
         sum(t6_sample=1) as table6_total,sum(t6_sample=1 and public=0) as table6_loan,sum(t6_sample=1 and public=1) as table6_bond,
         sum(t7_sample=1) as table7_frame,sum(not missing(coll_loan)) as loan_collateral_n,sum(not missing(coll_bond)) as bond_collateral_n
  from final0;
  select year,type,count(*) as n,sum(choice_sample=1) as choice_n,sum(t5_sample=1) as t5_n,
         sum(t6_sample=1) as t6_n,sum(t7_observed=1) as collateral_n
  from final0 group by year,type order by year,type;
  select type,collateral_source,count(*) as n,sum(collateral=1) as secured,sum(collateral=0) as unsecured
  from final0 group by type,collateral_source;
quit;
proc sort data=final0; by obs_id; run;
data final0;
  set final0;
  length purpose_group $120;
  purpose_group=purpose;
  if missing(purpose_group) then purpose_group='Purpose missing';
run;

/* Frozen single SAS-to-Stata handoff. */
data out.debt_panel;
  set final0;
  keep obs_id gvkey year obs_date accounting_datadate next_datadate fyear shortcut_fyear shortcut_disagree days_since_accounting_fye fiscal_period_days issue_on_fye public spread collateral mat_months amount log_amount log_maturity
       aq uaadd_w uaattww_w uaamj_w defrisk risk_printed leverage log_assets tangibility collateral
       market_book current_ratio concentration assetmat cap_access choice_sample t5_sample t6_sample t7_sample
       coll_loan coll_bond loan_selected bond_selected purpose_group exact_name_ticker
       edf edf_status edf_daily_n sigmae sigma mu dd face finalv finalr daily_date equity_k equity_comp_k scale_ratio
       msfdate equity_msf_k daily_to_monthly daily_msf_exact_ratio monthly_to_compustat same_date_daily_monthly
        same_date_daily_comp daily_comp_exact_ratio daily_fye_gap_days same_date_monthly_comp monthly_comp_exact_ratio
       defrisk_broad defrisk_nrappx zscore oscore grade ratedate rating_seen ig ig_broad nr nr_appx collateral_source;
  rename public=choice;
  label public='Public bond choice indicator' aq='Accounting quality' defrisk='Default risk'
        spread='AIS Drawn or Treasury basis-point spread' mat_months='Maturity in months'
        amount='Debt amount (USD millions)' collateral='Collateral indicator';
run;

/* Summary counts only; no issuer/facility records are printed. */
proc contents data=out.debt_panel varnum; run;
proc sql;
  title "Final handoff summary";
  select count(*) as observations,count(distinct obs_id) as unique_obs,count(distinct gvkey) as firms,
         min(year) as first_year,max(year) as last_year,sum(choice_sample) as t4_eligible,
         sum(t5_sample) as t5_eligible,sum(t6_sample) as t6_eligible,sum(t7_sample) as t7_frame
  from out.debt_panel;
quit;
