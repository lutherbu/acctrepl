options errorabend compress=yes;
%let root=%sysget(ACCTREPL_SAS_ROOT);
libname ds "&root./tfn/dealscan" access=readonly;
libname comp "&root./comp/d_na" access=readonly;
libname compco "&root./comp/d_na/company" access=readonly;
libname compra "&root./comp/d_na/rating" access=readonly;
libname crsp "&root./crsp/a_stock" access=readonly;
libname ccm "&root./crsp/a_ccm" access=readonly;
libname ibes "&root./ibes" access=readonly;
libname rpa "&root./ravenpack/full_edition" access=readonly;
libname rpc "&root./ravenpack/common" access=readonly;
libname fisd "&root./mergent/fisd" access=readonly;
libname out "data";

%put NOTE: Building assigned private media and private lending reconstruction.;

/* Verify the FISD suffix key on fixed-width SAS strings and complete tokens. */
data _null_;
  length padded oldkey tokenkey suffixkey $120;
  padded='NORTH STAR, INC.';
  oldkey=prxchange('s/(INCORPORATED|CORPORATION|LIMITED|COMPANY|HOLDINGS|HOLDING|CORP|INC|LTD|LLC|LLP|PLC|LP)$//',1,padded);
  tokenkey=strip(compbl(prxchange('s/[^A-Z0-9]+/ /o',-1,upcase(strip(padded)))));
  suffixkey=strip(prxchange('s/ (INCORPORATED|CORPORATION|LIMITED|COMPANY|HOLDINGS?|CORP|INC|LTD|LLC|LLP|PLC|LP)$//o',1,strip(tokenkey)));
  if strip(oldkey) ne strip(padded) or suffixkey ne 'NORTH STAR' then do;
    putlog 'ERROR: FISD suffix normalization failed the padded-string test.';
    abort cancel;
  end;
  padded='PRINC';
  tokenkey=strip(compbl(prxchange('s/[^A-Z0-9]+/ /o',-1,upcase(strip(padded)))));
  suffixkey=strip(prxchange('s/ (INCORPORATED|CORPORATION|LIMITED|COMPANY|HOLDINGS?|CORP|INC|LTD|LLC|LLP|PLC|LP)$//o',1,strip(tokenkey)));
  if suffixkey ne 'PRINC' then do;
    putlog 'ERROR: FISD suffix normalization removed a non-token ending.';
    abort cancel;
  end;
  padded=' ';
  tokenkey=strip(compbl(prxchange('s/[^A-Z0-9]+/ /o',-1,upcase(strip(padded)))));
  suffixkey=strip(prxchange('s/ (INCORPORATED|CORPORATION|LIMITED|COMPANY|HOLDINGS?|CORP|INC|LTD|LLC|LLP|PLC|LP)$//o',1,strip(tokenkey)));
  if not missing(tokenkey) or not missing(suffixkey) then do;
    putlog 'ERROR: FISD suffix normalization generated a blank-key match.';
    abort cancel;
  end;
  putlog 'NOTE: FISD suffix normalization tests passed.';
run;

/* Loan history begins in 1995. Non-USD loans remain usable for binary
   relationship and outstanding-history measures, but not volume weights. */
data out.hist_fac;
  set ds.facility(keep=FacilityID PackageID BorrowerCompanyID FacilityStartDate
    FacilityEndDate LoanType PrimaryPurpose SecondaryPurpose FacilityAmt Currency
    Maturity Secured);
  if FacilityStartDate>='01jan1995'd and FacilityStartDate<='31dec2017'd;
  issue_date=FacilityStartDate;
  end_date=FacilityEndDate;
  usd=(upcase(strip(Currency))='UNITED STATES DOLLARS');
  if usd and FacilityAmt>0 then usd_amt=FacilityAmt;
  else usd_amt=.;
  format issue_date end_date yymmdd10.;
  keep FacilityID PackageID BorrowerCompanyID issue_date end_date LoanType
    PrimaryPurpose SecondaryPurpose FacilityAmt Currency Maturity Secured usd usd_amt;
run;

/* Facility-level sole lead rule; do not select a lead by volume or outcome. */
proc sql;
  create table out.lead_by_fac as
  select FacilityID,
         count(distinct case when upcase(strip(LeadArrangerCredit))='YES'
                             then CompanyID else . end) as n_lead,
         min(case when upcase(strip(LeadArrangerCredit))='YES'
                  then CompanyID else . end) as lead_id
  from ds.lendershares
  group by FacilityID;

  create table out.pkg_base as
  select BorrowerCompanyID, PackageID,
         min(issue_date) as package_date format=yymmdd10.,
         max(end_date) as package_end format=yymmdd10.,
         sum(usd_amt) as package_usd,
         max(1-usd) as has_nonusd,
         max(case when usd=1 and missing(usd_amt) then 1 else 0 end) as has_bad_usd_amt,
         count(distinct FacilityID) as n_fac
  from out.hist_fac
  group by BorrowerCompanyID, PackageID;

  create table out.hist_pairs as
  select distinct f.BorrowerCompanyID, f.PackageID, p.package_date,
         l.CompanyID as lender_id
  from out.hist_fac as f
  inner join out.pkg_base as p
    on f.BorrowerCompanyID=p.BorrowerCompanyID and f.PackageID=p.PackageID
  inner join ds.lendershares as l
    on f.FacilityID=l.FacilityID
  where not missing(l.CompanyID);

  create table out.hist_leads0 as
  select distinct f.BorrowerCompanyID, f.PackageID, p.package_date,
         l.CompanyID as lender_id
  from out.hist_fac as f
  inner join out.pkg_base as p
    on f.BorrowerCompanyID=p.BorrowerCompanyID and f.PackageID=p.PackageID
  inner join ds.lendershares as l
    on f.FacilityID=l.FacilityID
  where upcase(strip(l.LeadArrangerCredit))='YES';

  create table out.hist_leads as
  select BorrowerCompanyID, PackageID, min(package_date) as package_date
           format=yymmdd10., min(lender_id) as lead_id
  from out.hist_leads0
  group by BorrowerCompanyID, PackageID
  having count(distinct lender_id)=1;
quit;

/* Current U.S.-dollar facilities and country/name candidates. */
data out.co_us;
  set ds.company(keep=CompanyID Company Ticker Country);
  if upcase(strip(Country)) in ('UNITED STATES','USA','UNITED STATES OF AMERICA');
  namekey=compress(upcase(Company),'','kad');
  keep CompanyID Company Ticker Country namekey;
run;

data out.names;
  set crsp.dsenames(keep=PERMNO NCUSIP TICKER COMNAM NAMEDT NAMEENDT);
  if not missing(NCUSIP) and not missing(COMNAM);
  namekey=compress(upcase(COMNAM),'','kad');
  keep PERMNO NCUSIP TICKER NAMEDT NAMEENDT namekey;
run;

proc sql;
  create table out.us_fac0 as
  select f.*, c.Company as borrower_name, c.Country as borrower_country,
         c.namekey
  from out.hist_fac as f inner join out.co_us as c
    on f.BorrowerCompanyID=c.CompanyID
  where f.issue_date between '01jan2000'd and '31dec2017'd and f.usd=1;

  create table out.name_hits as
  select distinct f.FacilityID, n.PERMNO, n.NCUSIP
  from out.us_fac0 as f inner join out.names as n
    on f.namekey=n.namekey
   and n.NAMEDT<=f.issue_date
   and (missing(n.NAMEENDT) or n.NAMEENDT>=f.issue_date);

  create table out.name_counts as
  select FacilityID, count(distinct PERMNO) as n_perm,
         count(distinct NCUSIP) as n_cusip,
         min(PERMNO) as PERMNO, min(NCUSIP) as NCUSIP
  from out.name_hits group by FacilityID;

  create table out.name_one as
  select n.FacilityID, n.PERMNO, n.NCUSIP, f.issue_date
  from out.name_counts as n inner join out.us_fac0 as f
    on n.FacilityID=f.FacilityID
  where n.n_perm=1 and n.n_cusip=1;

  create table out.ccm_hits as
  select distinct n.FacilityID, n.PERMNO, n.NCUSIP, x.GVKEY
  from out.name_one as n inner join ccm.ccmxpf_linktable as x
    on n.PERMNO=x.LPERMNO
   and (missing(x.LINKDT) or x.LINKDT<=n.issue_date)
   and (missing(x.LINKENDDT) or x.LINKENDDT=.E or x.LINKENDDT>=n.issue_date)
  where x.LINKTYPE in ('LC','LU') and x.LINKPRIM in ('P','C');

  create table out.ccm_counts as
  select FacilityID, count(distinct GVKEY) as n_gv,
         min(GVKEY) as GVKEY, min(PERMNO) as PERMNO, min(NCUSIP) as NCUSIP
  from out.ccm_hits group by FacilityID;

  create table out.ccm_one as
  select FacilityID, GVKEY, PERMNO, NCUSIP
  from out.ccm_counts where n_gv=1;

  create table out.cur_lead as
  select l.FacilityID, l.n_lead, l.lead_id
  from out.lead_by_fac as l
  where l.n_lead=1;

  create table out.loans0 as
  select f.*, c.GVKEY, c.PERMNO, c.NCUSIP, l.lead_id
  from out.us_fac0 as f
  inner join out.ccm_one as c on f.FacilityID=c.FacilityID
  inner join out.cur_lead as l on f.FacilityID=l.FacilityID;
quit;

/* Precompute CUSIP keys and nonempty, complete-token company-name keys. */
data out.loans0;
  length borrower_namekey borrower_tokenkey borrower_suffixkey $512;
  set out.loans0;
  cusip8=substrn(compress(NCUSIP,'','kad'),1,8);
  cusip6=substrn(compress(NCUSIP,'','kad'),1,6);
  borrower_namekey=compress(upcase(borrower_name),'','kad');
  borrower_tokenkey=strip(compbl(prxchange('s/[^A-Z0-9]+/ /o',-1,upcase(strip(borrower_name)))));
  borrower_suffixkey=strip(prxchange('s/ (INCORPORATED|CORPORATION|LIMITED|COMPANY|HOLDINGS?|CORP|INC|LTD|LLC|LLP|PLC|LP)$//o',1,strip(borrower_tokenkey)));
  drop borrower_tokenkey;
run;

/* Loan terms: aggregate only by the source key before merging to facilities. */
proc sql;
  create table out.price0 as
  select FacilityID, count(AllInDrawn) as n_price,
         min(AllInDrawn) as min_spread, max(AllInDrawn) as max_spread
  from ds.currfacpricing
  where upcase(strip(BaseRate))='LIBOR' and AllInDrawn>0
  group by FacilityID;

  create table out.pp0 as
  select distinct FacilityID, 1 as PP
  from ds.performancepricing where not missing(FacilityID);

  create table out.cov0 as
  select PackageID, count(distinct CovenantType) as Covenants
  from ds.financialcovenant where not missing(CovenantType)
  group by PackageID;

  create table out.alloc0 as
  select l.FacilityID, count(distinct l.BankAllocation) as n_alloc,
         min(l.BankAllocation) as lead_alloc
  from ds.lendershares as l inner join out.cur_lead as c
    on l.FacilityID=c.FacilityID and l.CompanyID=c.lead_id
  where upcase(strip(l.LeadArrangerCredit))='YES'
  group by l.FacilityID;
quit;

/* Most recent quarterly Compustat observation dated before issuance. */
data out.fundq0;
  set comp.fundq(keep=GVKEY DATADATE INDFMT CONSOL POPSRC DATAFMT CURCDQ ACTQ ATQ
    CEQQ CSHOQ IBQ LCTQ LTQ OIADPQ REQ SALEQ XINTQ PRCCQ);
  where INDFMT='INDL' and CONSOL='C' and POPSRC='D' and DATAFMT='STD'
    and DATADATE between '01jan1995'd and '31dec2017'd;
run;

proc sql;
  create table out.fund_dates_all as
  select l.FacilityID, max(q.DATADATE) as use_date_all format=yymmdd10.
  from out.loans0 as l inner join out.fundq0 as q
    on l.GVKEY=q.GVKEY and q.DATADATE<l.issue_date
  group by l.FacilityID;

  create table out.fund_dates as
  select l.FacilityID, max(q.DATADATE) as use_date format=yymmdd10.
  from out.loans0 as l inner join out.fundq0 as q
    on l.GVKEY=q.GVKEY and q.DATADATE<l.issue_date
   and q.DATADATE>=intnx('month',l.issue_date,-3,'same')
  group by l.FacilityID;

  create table out.fund_one as
  select d.FacilityID,
         max(q.GVKEY) as GVKEY,
         max(q.DATADATE) as DATADATE format=yymmdd10.,
         case when count(q.CURCDQ)=count(*) and count(distinct q.CURCDQ)=1
              then max(q.CURCDQ) else '' end as comp_curcdq length=3,
         case when count(q.CURCDQ)=count(*) and count(distinct q.CURCDQ)=1
              then 1 else 0 end as comp_currency_ok,
         case when count(q.ACTQ)=count(*) and count(distinct q.ACTQ)=1 then max(q.ACTQ) else . end as ACTQ,
         case when count(q.ATQ)=count(*) and count(distinct q.ATQ)=1 then max(q.ATQ) else . end as ATQ,
         case when count(q.CEQQ)=count(*) and count(distinct q.CEQQ)=1 then max(q.CEQQ) else . end as CEQQ,
         case when count(q.CSHOQ)=count(*) and count(distinct q.CSHOQ)=1 then max(q.CSHOQ) else . end as CSHOQ,
         case when count(q.IBQ)=count(*) and count(distinct q.IBQ)=1 then max(q.IBQ) else . end as IBQ,
         case when count(q.LCTQ)=count(*) and count(distinct q.LCTQ)=1 then max(q.LCTQ) else . end as LCTQ,
         case when count(q.LTQ)=count(*) and count(distinct q.LTQ)=1 then max(q.LTQ) else . end as LTQ,
         case when count(q.OIADPQ)=count(*) and count(distinct q.OIADPQ)=1 then max(q.OIADPQ) else . end as OIADPQ,
         case when count(q.REQ)=count(*) and count(distinct q.REQ)=1 then max(q.REQ) else . end as REQ,
         case when count(q.SALEQ)=count(*) and count(distinct q.SALEQ)=1 then max(q.SALEQ) else . end as SALEQ,
         case when count(q.XINTQ)=count(*) and count(distinct q.XINTQ)=1 then max(q.XINTQ) else . end as XINTQ,
         case when count(q.PRCCQ)=count(*) and count(distinct q.PRCCQ)=1 then max(q.PRCCQ) else . end as PRCCQ,
         count(*) as comp_tie_rows,
         case when count(*)>1 and (
                    count(q.ACTQ)<count(*) or count(distinct q.ACTQ)>1
                    or count(q.ATQ)<count(*) or count(distinct q.ATQ)>1
                    or count(q.CEQQ)<count(*) or count(distinct q.CEQQ)>1
                    or count(q.CSHOQ)<count(*) or count(distinct q.CSHOQ)>1
                    or count(q.IBQ)<count(*) or count(distinct q.IBQ)>1
                    or count(q.LCTQ)<count(*) or count(distinct q.LCTQ)>1
                    or count(q.LTQ)<count(*) or count(distinct q.LTQ)>1
                    or count(q.OIADPQ)<count(*) or count(distinct q.OIADPQ)>1
                    or count(q.REQ)<count(*) or count(distinct q.REQ)>1
                    or count(q.SALEQ)<count(*) or count(distinct q.SALEQ)>1
                    or count(q.XINTQ)<count(*) or count(distinct q.XINTQ)>1
                    or count(q.PRCCQ)<count(*) or count(distinct q.PRCCQ)>1
                    or count(q.CURCDQ)<count(*) or count(distinct q.CURCDQ)>1)
              then 1 else 0 end as comp_ambiguous
  from out.fund_dates as d inner join out.loans0 as l on d.FacilityID=l.FacilityID
  inner join out.fundq0 as q on q.GVKEY=l.GVKEY and q.DATADATE=d.use_date
  group by d.FacilityID;

  create table out.ind_dates as
  select l.FacilityID, max(i.DATADATE) as use_date format=yymmdd10.
  from out.loans0 as l inner join compco.co_industry as i
    on l.GVKEY=i.GVKEY and i.DATADATE<l.issue_date
  group by l.FacilityID;

  create table out.ind_one as
  select d.FacilityID, i.SICH
  from out.ind_dates as d inner join out.loans0 as l on d.FacilityID=l.FacilityID
  inner join compco.co_industry as i on l.GVKEY=i.GVKEY and i.DATADATE=d.use_date;
quit;

/* RavenPack COMP/CUSIP mapping must cover the full lagged news window. */
data out.rp_map0;
  set rpc.rp_entity_mapping(keep=RP_ENTITY_ID ENTITY_TYPE DATA_TYPE DATA_VALUE
      RANGE_START RANGE_END);
  if upcase(strip(ENTITY_TYPE))='COMP' and upcase(strip(DATA_TYPE))='CUSIP';
  cusip8=substrn(compress(DATA_VALUE,'','kad'),1,8);
  if lengthn(strip(RANGE_START))=10 then map_start=input(RANGE_START,yymmdd10.);
  else map_start=.;
  map_end=RANGE_END;
  if missing(map_end) then map_end='31dec9999'd;
  if not missing(cusip8) and not missing(map_start);
  keep RP_ENTITY_ID cusip8 map_start map_end;
run;

proc sql;
  create table out.rp_hits as
  select l.FacilityID, m.RP_ENTITY_ID
  from out.loans0 as l inner join out.rp_map0 as m
    on l.cusip8=m.cusip8 and not missing(l.cusip8)
   and m.map_start<=l.issue_date-180 and m.map_end>=l.issue_date-1;

  create table out.rp_counts as
  select FacilityID, count(distinct RP_ENTITY_ID) as n_rp,
         min(RP_ENTITY_ID) as RP_ENTITY_ID
  from out.rp_hits group by FacilityID;

  create table out.rp_one as
  select r.FacilityID, r.RP_ENTITY_ID
  from out.rp_counts as r inner join out.loans0 as l
    on r.FacilityID=l.FacilityID
  where r.n_rp=1 and l.issue_date-180>='01jan2000'd;

  create table out.rp_windows as
  select l.FacilityID, r.RP_ENTITY_ID, l.issue_date,
         l.issue_date-180 as win_start, l.issue_date-1 as win_end
  from out.loans0 as l inner join out.rp_one as r
    on l.FacilityID=r.FacilityID;

  create table out.rp_ids as
  select distinct RP_ENTITY_ID from out.rp_windows;
quit;

/* Filter each partition by linked COMP entity, type, product and time before
   joining to individual loan windows. */
%macro rpyear(yr);
  data out.rp_&yr;
    if _n_=1 then do;
      declare hash ids(dataset:'out.rp_ids');
      ids.defineKey('RP_ENTITY_ID'); ids.defineDone();
    end;
    set rpa.rp_equities_&yr(keep=RPNA_DATE_UTC RP_ENTITY_ID ENTITY_TYPE
      RELEVANCE NEWS_TYPE PRODUCT_KEY CSS);
    if ids.check()=0 and upcase(strip(ENTITY_TYPE))='COMP'
      and RPNA_DATE_UTC>='01jan2000'd and RPNA_DATE_UTC<='31dec2017'd
      and not missing(CSS);
    format RPNA_DATE_UTC yymmdd10.;
  run;
%mend;
%rpyear(2000); %rpyear(2001); %rpyear(2002); %rpyear(2003);
%rpyear(2004); %rpyear(2005); %rpyear(2006); %rpyear(2007);
%rpyear(2008); %rpyear(2009); %rpyear(2010); %rpyear(2011); %rpyear(2012);
%rpyear(2013); %rpyear(2014); %rpyear(2015); %rpyear(2016); %rpyear(2017);

data out.rp_all;
  set out.rp_2000-out.rp_2017;
  is_news=(upcase(strip(NEWS_TYPE))='FULL-ARTICLE' and
           upcase(strip(PRODUCT_KEY))='DJ-EQ');
  is_press=(upcase(strip(NEWS_TYPE))='PRESS-RELEASE');
run;

proc sql;
  create table out.media0 as
  select w.FacilityID,
         mean(case when a.is_news=1 and a.RELEVANCE>=75 then a.CSS else . end) as css_news,
         mean(case when a.is_press=1 and a.RELEVANCE>=90 then a.CSS else . end) as css_press,
         sum(case when a.is_news=1 and a.RELEVANCE>=75 then 1 else 0 end) as n_news,
         sum(case when a.is_press=1 and a.RELEVANCE>=90 then 1 else 0 end) as n_press
  from out.rp_windows as w left join out.rp_all as a
    on w.RP_ENTITY_ID=a.RP_ENTITY_ID and a.RPNA_DATE_UTC between w.win_start and w.win_end
  group by w.FacilityID;
quit;

/* Analyst following: any EPS forecast announcement in the prior calendar
   month for the date-linked borrower CUSIP; an absent forecast is zero. */
data out.ibes0;
  set ibes.det_epsus(keep=CUSIP ANALYS MEASURE ANNDATS);
  if upcase(strip(MEASURE))='EPS' and not missing(ANALYS) and not missing(ANNDATS);
  cusip8=substrn(compress(CUSIP,'','kad'),1,8);
  if lengthn(compress(CUSIP,'','kad'))>=8 and not missing(cusip8);
  keep cusip8 ANALYS ANNDATS;
run;

proc sql;
  create table out.analyst as
  select l.FacilityID, count(distinct i.ANALYS) as n_analyst
  from out.loans0 as l left join out.ibes0 as i
    on l.cusip8=i.cusip8 and not missing(l.cusip8)
   and i.ANNDATS between intnx('month',l.issue_date,-1,'b')
                     and intnx('month',l.issue_date,-1,'e')
  group by l.FacilityID;
quit;

/* Senior agency ratings: build dated CUSIP6 candidates with active issues,
   then require a unique FISD issuer linked to a dated CRSP security and GVKEY.
   Keep exact-name and suffix-name checks alongside the observable CUSIP route. */
data out.fisd_issue0;
  length issue_namekey issue_tokenkey issue_suffixkey $512;
  set fisd.fisd_mergedissue(keep=ISSUE_ID ISSUER_ID ISSUER_CUSIP SECURITY_LEVEL
    OFFERING_DATE MATURITY PROSPECTUS_ISSUER_NAME);
  issuer_cusip6=substrn(compress(ISSUER_CUSIP,'','kad'),1,6);
  issue_namekey=compress(upcase(PROSPECTUS_ISSUER_NAME),'','kad');
  if not missing(ISSUE_ID) and not missing(ISSUER_ID)
     and lengthn(issuer_cusip6)=6 and not missing(issue_namekey)
     and upcase(strip(SECURITY_LEVEL))='SEN';
  issue_tokenkey=strip(compbl(prxchange('s/[^A-Z0-9]+/ /o',-1,upcase(strip(PROSPECTUS_ISSUER_NAME)))));
  issue_suffixkey=strip(prxchange('s/ (INCORPORATED|CORPORATION|LIMITED|COMPANY|HOLDINGS?|CORP|INC|LTD|LLC|LLP|PLC|LP)$//o',1,strip(issue_tokenkey)));
  keep ISSUE_ID ISSUER_ID issuer_cusip6 OFFERING_DATE MATURITY
       issue_namekey issue_suffixkey;
run;

proc sql;
  create table out.fisd_candidates as
  select l.FacilityID, l.GVKEY, l.PERMNO, l.issue_date,
         l.borrower_namekey, l.borrower_suffixkey,
         i.ISSUE_ID, i.ISSUER_ID, i.issue_namekey, i.issue_suffixkey
  from out.loans0 as l inner join out.fisd_issue0 as i
    on l.cusip6=i.issuer_cusip6 and not missing(l.cusip6)
   and i.OFFERING_DATE<=l.issue_date and not missing(i.OFFERING_DATE)
   and i.MATURITY>=l.issue_date and not missing(i.MATURITY);

  create table out.fisd_counts as
  select FacilityID, count(distinct ISSUER_ID) as fisd_issuer_count,
         max(not missing(issue_namekey) and not missing(borrower_namekey)
             and issue_namekey=borrower_namekey) as exact_name,
         max(not missing(issue_suffixkey) and not missing(borrower_suffixkey)
             and issue_suffixkey=borrower_suffixkey) as suffix_name,
         max(not missing(issue_namekey) and not missing(borrower_namekey)) as name_observed
  from out.fisd_candidates group by FacilityID;

  create table out.fisd_name as
  select FacilityID, fisd_issuer_count,
         case when fisd_issuer_count=1 and name_observed=1 and exact_name=1 then 1 else 0 end as fisd_name_exact,
         case when fisd_issuer_count=1 and name_observed=1 and exact_name=0 and suffix_name=1 then 1 else 0 end as fisd_name_suffix,
         case when fisd_issuer_count=1 and name_observed=1 and exact_name=0 and suffix_name=0 then 1 else 0 end as fisd_name_disagree,
         case when fisd_issuer_count>1 then 1 else 0 end as fisd_issuer_ambiguous
  from out.fisd_counts;

  create table out.fisd_unique as
  select c.*
  from out.fisd_candidates as c inner join out.fisd_counts as n
    on c.FacilityID=n.FacilityID and n.fisd_issuer_count=1;

  create table out.fisd_hits as
  select u.FacilityID, u.ISSUE_ID, u.ISSUER_ID, u.issue_namekey,
         u.borrower_namekey, r.RATING, r.RATING_TYPE, r.RATING_DATE
  from out.fisd_unique as u inner join fisd.fisd_ratings as r
    on u.ISSUE_ID=r.ISSUE_ID
  where not missing(r.RATING_DATE) and r.RATING_DATE<=u.issue_date
    and upcase(strip(r.RATING_TYPE)) in ('MR','FR','SPR');

  create table out.fisd_dates as
  select FacilityID, ISSUE_ID, RATING_TYPE, max(RATING_DATE) as asof_date format=yymmdd10.
  from out.fisd_hits group by FacilityID, ISSUE_ID, RATING_TYPE;

  create table out.fisd_latest as
  select h.FacilityID, h.ISSUE_ID, h.ISSUER_ID, h.issue_namekey,
         h.borrower_namekey, h.RATING_TYPE, h.RATING, h.RATING_DATE
  from out.fisd_hits as h inner join out.fisd_dates as d
    on h.FacilityID=d.FacilityID and h.ISSUE_ID=d.ISSUE_ID
   and h.RATING_TYPE=d.RATING_TYPE and h.RATING_DATE=d.asof_date;

  create table out.rating as
  select FacilityID,
    case when max(case when not missing(RATING) and upcase(strip(RATING)) not in ('NR','NA') then 1 else 0 end)=1 then 1
         when max(case when upcase(strip(RATING))='NR' then 1 else 0 end)=1 then 0
         else . end as rated
  from out.fisd_latest group by FacilityID;

  create table out.rating_strict as
  select FacilityID,
    case when max(case when not missing(RATING) and upcase(strip(RATING)) not in ('NR','NA') then 1 else 0 end)=1 then 1
         when max(case when upcase(strip(RATING))='NR' then 1 else 0 end)=1 then 0
         else . end as rated_strict
  from out.fisd_latest
  where issue_namekey=borrower_namekey
  group by FacilityID;

  create table out.sp_rating as
  select l.FacilityID,
         case when count(a.DATADATE)>0 then 1 else 0 end as sp_lticrm_seen
  from out.loans0 as l left join compra.adsprate as a
    on l.GVKEY=a.GVKEY and a.DATADATE<=l.issue_date
   and a.DATADATE>=l.issue_date-365 and not missing(a.SPLTICRM)
  group by l.FacilityID;
quit;

/* CRSP daily market-adjusted buy-and-hold return; require all observed
   market sessions in the 180-day window to have a borrower return. */
proc sql;
  create table out.ret_rows as
  select l.FacilityID, m.DATE, d.RET, m.VWRETD
  from out.loans0 as l
  inner join crsp.dsi as m on m.DATE between l.issue_date-180 and l.issue_date-1
  left join crsp.dsf as d on d.PERMNO=l.PERMNO and d.DATE=m.DATE;
quit;

data out.ret_rows;
  set out.ret_rows;
  market_missing=missing(VWRETD);
  stock_missing=missing(RET);
  stock_zero=(RET=-1);
  if not missing(RET) and RET>-1 then lstock=log(1+RET);
  if not missing(VWRETD) and VWRETD>-1 then lmarket=log(1+VWRETD);
run;

proc sql;
  create table out.ret0 as
  select FacilityID, count(*) as n_mkt,
         sum(market_missing) as n_mktmiss,
         sum(stock_missing) as n_stockmiss,
         sum(stock_zero) as n_stockzero,
         sum(lstock) as lstock,
         sum(lmarket) as lmarket
  from out.ret_rows group by FacilityID;
quit;

proc sql;
  create table out.ret_counts as
  select l.FacilityID, count(m.DATE) as expected_days
  from out.loans0 as l left join crsp.dsi as m
    on m.DATE between l.issue_date-180 and l.issue_date-1
   and not missing(m.VWRETD)
  group by l.FacilityID;
quit;

/* Historical borrower packages and relationship measures. */
proc sql;
  create table out.borrow_hist as
  select c.FacilityID,
         sum(case when h.package_date>=intnx('year',c.issue_date,-5,'same') then 1 else 0 end) as prior_packages,
         sum(case when h.package_date>=intnx('year',c.issue_date,-5,'same') then h.package_usd else 0 end) as prior_usd,
         max(case when h.package_date>=intnx('year',c.issue_date,-5,'same') then h.has_nonusd else 0 end) as prior_nonusd,
         max(case when h.package_date>=intnx('year',c.issue_date,-5,'same') then h.has_bad_usd_amt else 0 end) as prior_bad_amt,
         max(h.package_date) as prior_date format=yymmdd10.
  from out.loans0 as c
  left join out.pkg_base as h
    on c.BorrowerCompanyID=h.BorrowerCompanyID and h.PackageID ne c.PackageID
   and h.package_date<c.issue_date
  group by c.FacilityID;

  create table out.open0 as
  select c.FacilityID, count(f.FacilityID) as n_prior_fac,
         max(case when f.FacilityID is not null and not missing(f.end_date)
                       and f.end_date>=c.issue_date then 1 else 0 end) as has_open,
         max(case when f.FacilityID is not null and missing(f.end_date) then 1 else 0 end) as unknown_end
  from out.loans0 as c left join out.hist_fac as f
    on c.BorrowerCompanyID=f.BorrowerCompanyID and f.PackageID ne c.PackageID
   and f.issue_date<c.issue_date
  group by c.FacilityID;

  create table out.open_hist as
  select FacilityID,
         case when has_open=1 then 1
              when n_prior_fac=0 then 0
              when unknown_end=1 then . else 0 end as Outstanding
  from out.open0;

  create table out.lead_hist as
  select c.FacilityID, sum(case when h.lead_id=c.lead_id then p.package_usd else 0 end) as lead_usd,
         count(p.PackageID) as n_prior_lead
  from out.loans0 as c
  left join out.pkg_base as p
    on c.BorrowerCompanyID=p.BorrowerCompanyID and p.PackageID ne c.PackageID
   and p.package_date<c.issue_date
   and p.package_date>=intnx('year',c.issue_date,-5,'same')
  left join out.hist_leads as h
    on p.BorrowerCompanyID=h.BorrowerCompanyID and p.PackageID=h.PackageID
  group by c.FacilityID;

  create table out.first_lead as
  select c.FacilityID, max(h.package_date) as last_lead_date format=yymmdd10.
  from out.loans0 as c left join out.hist_leads0 as h
    on h.lender_id=c.lead_id and h.package_date<c.issue_date
  group by c.FacilityID;
quit;

/* SLOOS XML: extract only the documented C&I large/mid market standards
   series from the checksum-verified official archive. */
filename sxml zip "%sysget(ACCTREPL_INPUT_31)" member="sloos_data.xml";
data out.sloos;
  length line $8000 datestr $10 valstr $32;
  retain target 0;
  infile sxml truncover lrecl=8000;
  input line $char8000.;
  if index(line,'<kf:Series') then
    target=(index(line,'SERIES_NAME="SUBLPDCILS_N.Q"')>0 and
            index(line,'BANKSIZE="ALL"')>0 and
            index(line,'LOANTYPE="CILG"')>0 and
            index(line,'MEASURE="STND"')>0 and
            index(line,'PANEL="DOM"')>0);
  if target and index(line,'<frb:Obs') then do;
    call missing(datestr,valstr);
    p=index(line,'TIME_PERIOD="');
    if p>0 then do;
      s=p+length('TIME_PERIOD="'); q=index(substr(line,s),'"');
      datestr=substr(line,s,q-1);
    end;
    p=index(line,'OBS_VALUE="');
    if p>0 then do;
      s=p+length('OBS_VALUE="'); q=index(substr(line,s),'"');
      valstr=substr(line,s,q-1);
    end;
    time_period=input(datestr,yymmdd10.);
    standards=input(valstr,best32.);
    if not missing(time_period) and not missing(standards) then output;
  end;
  keep time_period standards;
  format time_period yymmdd10.;
run;

proc sql;
  create table out.sloos_change as
  select a.time_period, a.standards, a.standards-b.standards as standards_change
  from out.sloos as a left join out.sloos as b
    on b.time_period=intnx('qtr',a.time_period,-1,'e');

  create table out.loan_sloos as
  select l.FacilityID, s.standards_change
  from out.loans0 as l left join out.sloos_change as s
    on s.time_period=intnx('qtr',l.issue_date,0,'e');
quit;

proc univariate data=out.loan_sloos noprint;
  var standards_change;
  output out=out.sloos_q75 pctlpts=75 pctlpre=change_;
run;

/* Assemble one facility record. Keep missing and zero values distinct. */
/* Same-currency financial ratios remain usable. Logged size requires USD
   reporting currency; price-based Z-score/MTB also require verified common
   currency between reporting values and the security-price quote. */
proc sql;
  create table out.facility as
  select l.FacilityID as facility_id, l.PackageID as package_id,
         l.BorrowerCompanyID as borrower_id, l.GVKEY as gvkey,
         l.PERMNO as permno, l.NCUSIP as cusip, l.lead_id,
         l.issue_date, year(l.issue_date) as year,
         intnx('qtr',l.issue_date,0,'e') as qdate format=yymmdd10.,
         year(l.issue_date)*10+qtr(l.issue_date) as qtr,
         l.PrimaryPurpose as purpose,
         l.LoanType as loantype,
         l.FacilityAmt as facility_amt, l.Currency as currency,
         l.end_date as facility_end, l.Maturity as maturity,
         case when not missing(q.DATADATE) then l.issue_date-q.DATADATE else . end as comp_gap_days,
         case when not missing(qa.use_date_all) and missing(q.DATADATE) then 1 else 0 end as comp_stale_excluded,
         l.Secured as secured_src,
         case when upcase(strip(l.Secured)) in ('YES','Y','SECURED') then 1
              when upcase(strip(l.Secured)) in ('NO','N','UNSECURED') then 0 else . end as collateral,
         case when index(upcase(l.LoanType),'REVOLV')>0 or index(upcase(l.LoanType),'LINE OF CREDIT')>0 then 1
              when not missing(l.LoanType) then 0 else . end as revolver,
         case when upcase(strip(l.LoanType)) in ('TERM LOAN B','TERM LOAN C','TERM LOAN D',
              'TERM LOAN E','TERM LOAN F','C','D','E','F') then 1
              when not missing(l.LoanType) then 0 else . end as termloanb,
         case when p.n_price>0 and p.min_spread=p.max_spread then p.min_spread else . end as spread_bps,
         case when p.n_price>0 and p.min_spread=p.max_spread then log(p.min_spread) else . end as spread,
         case when l.FacilityAmt>0 then log(l.FacilityAmt) else . end as amount,
         coalesce(pp.PP,0) as PP, coalesce(cv.Covenants,0) as ncovenants,
         q.IBQ, q.ATQ, q.CEQQ, q.CSHOQ, q.LTQ, q.ACTQ, q.LCTQ, q.OIADPQ,
         q.REQ, q.SALEQ, q.XINTQ, q.PRCCQ, q.DATADATE as comp_date,
         q.comp_curcdq, q.comp_currency_ok,
         q.comp_tie_rows, q.comp_ambiguous,
         case when q.comp_currency_ok=1 and q.ATQ>0 then q.IBQ/q.ATQ else . end as roa,
         case when q.comp_currency_ok=1 and q.XINTQ>0 then q.OIADPQ/q.XINTQ else . end as intcov,
         case when q.comp_currency_ok=1 and q.ATQ>0 then q.LTQ/q.ATQ else . end as leverage,
         case when q.comp_currency_ok=1 and upcase(strip(q.comp_curcdq))='USD' and q.ATQ>0 then log(q.ATQ) else . end as size,
         case when q.comp_currency_ok=1 and upcase(strip(q.comp_curcdq))='USD'
                   and q.ATQ>0 and q.LTQ>0 then
           1.2*(q.ACTQ-q.LCTQ)/q.ATQ + 1.4*q.REQ/q.ATQ +
           3.3*q.OIADPQ/q.ATQ + 0.6*(q.PRCCQ*q.CSHOQ)/q.LTQ +
           0.999*q.SALEQ/q.ATQ else . end as zscore,
         case when not missing(q.CEQQ) then (q.CEQQ<0) else . end as bookneg,
         case when q.comp_currency_ok=1 and upcase(strip(q.comp_curcdq))='USD'
                   and not missing(q.CEQQ) and q.CEQQ ne 0
                   and not missing(q.PRCCQ) and not missing(q.CSHOQ)
              then (q.PRCCQ*q.CSHOQ)/q.CEQQ else . end as mtb,
         case when q.comp_currency_ok=1 and upcase(strip(q.comp_curcdq))='USD'
                   and q.CEQQ>0 and not missing(q.PRCCQ) and not missing(q.CSHOQ)
              then (q.PRCCQ*q.CSHOQ)/q.CEQQ else . end as mtb_pos,
         case when q.comp_currency_ok=1 and not missing(q.IBQ) and q.ATQ>0
              then (q.IBQ/q.ATQ<0) else . end as loss,
         i.SICH as sich,
         case when not missing(i.SICH) then floor(i.SICH/100) else . end as sic2,
         case when m.n_news>0 then (m.css_news-50)/50 else . end as media_sent,
         case when m.n_press>0 then (m.css_press-50)/50 else . end as press_sent,
         r.rated, rs.rated_strict,
         fn.fisd_issuer_count, fn.fisd_name_exact, fn.fisd_name_suffix,
         fn.fisd_name_disagree, fn.fisd_issuer_ambiguous,
         sp.sp_lticrm_seen,
         case when a.n_analyst>0 then 1 else 0 end as analyst_cov,
         case when rt.n_stockmiss=0 and rt.n_mktmiss=0 and rt.n_mkt=ec.expected_days
                   and ec.expected_days>0 then
              (case when rt.n_stockzero>0 then -1 else exp(rt.lstock)-1 end) -
              (exp(rt.lmarket)-1) else . end as ret180,
         case when rt.n_stockmiss=0 and rt.n_mktmiss=0 and rt.n_mkt=ec.expected_days
                   and ec.expected_days>0 then
              ((case when rt.n_stockzero>0 then -1 else exp(rt.lstock)-1 end) -
               (exp(rt.lmarket)-1)<0) else . end as negret,
         bh.prior_packages, bh.prior_usd, bh.prior_nonusd, bh.prior_bad_amt,
         bh.prior_date, oh.Outstanding,
         case when bh.prior_date is not null then l.issue_date-bh.prior_date else . end as time_between,
         lh.lead_usd,
         case when bh.prior_usd>0 and bh.prior_nonusd=0 and bh.prior_bad_amt=0 then (lh.lead_usd/bh.prior_usd<0.5)
              when bh.prior_packages=0 then 1
              when bh.prior_packages>0 and bh.prior_usd=0 and bh.prior_nonusd=0 and bh.prior_bad_amt=0 then 1 else . end as borrlead_nr,
         case when fl.last_lead_date is null then 1 else 0 end as first_time_lead,
         ls.standards_change,
         case when ls.standards_change>=q75.change_75 then 1 else 0 end as tight_credit,
         case when al.n_alloc=1 and al.lead_alloc>0 and al.lead_alloc<=100 then al.lead_alloc else . end as leadshare,
         case when l.Maturity>0 then l.Maturity else . end as maturity_months,
         p.n_price, p.min_spread, p.max_spread, m.n_news, m.n_press,
         ec.expected_days as return_expected, rt.n_mkt as return_observed
  from out.loans0 as l
  left join out.price0 as p on l.FacilityID=p.FacilityID
  left join out.pp0 as pp on l.FacilityID=pp.FacilityID
  left join out.cov0 as cv on l.PackageID=cv.PackageID
  left join out.alloc0 as al on l.FacilityID=al.FacilityID
  left join out.fund_one as q on l.FacilityID=q.FacilityID
  left join out.fund_dates_all as qa on l.FacilityID=qa.FacilityID
  left join out.ind_one as i on l.FacilityID=i.FacilityID
  left join out.media0 as m on l.FacilityID=m.FacilityID
  left join out.rating as r on l.FacilityID=r.FacilityID
  left join out.rating_strict as rs on l.FacilityID=rs.FacilityID
  left join out.fisd_name as fn on l.FacilityID=fn.FacilityID
  left join out.sp_rating as sp on l.FacilityID=sp.FacilityID
  left join out.analyst as a on l.FacilityID=a.FacilityID
  left join out.ret0 as rt on l.FacilityID=rt.FacilityID
  left join out.ret_counts as ec on l.FacilityID=ec.FacilityID
  left join out.borrow_hist as bh on l.FacilityID=bh.FacilityID
  left join out.open_hist as oh on l.FacilityID=oh.FacilityID
  left join out.lead_hist as lh on l.FacilityID=lh.FacilityID
  left join out.first_lead as fl on l.FacilityID=fl.FacilityID
  left join out.loan_sloos as ls on l.FacilityID=ls.FacilityID,
       out.sloos_q75 as q75;
quit;

/* Participant outcomes use distinct facility-lender pairs and prior-package
   interactions. Part-Lead history can be with a different borrower. */
proc sql;
  create table out.part0 as
  select distinct f.facility_id, f.package_id, f.borrower_id, f.gvkey,
         f.permno, f.issue_date, f.year, f.qtr, f.lead_id, l.CompanyID as company_id
  from out.facility as f inner join ds.lendershares as l
    on f.facility_id=l.FacilityID
  where not missing(l.CompanyID);

  create table out.part_borr_hist as
  select p.facility_id, p.company_id, max(h.package_date) as last_borr_date
  from out.part0 as p left join out.hist_pairs as h
    on p.company_id=h.lender_id and p.borrower_id=h.BorrowerCompanyID
   and h.PackageID ne p.package_id and h.package_date<p.issue_date
   and h.package_date>=intnx('year',p.issue_date,-5,'same')
  group by p.facility_id,p.company_id;

  create table out.part_lead_hist as
  select p.facility_id, p.company_id,
         max(case when l.lender_id=p.lead_id then h.package_date else . end) as last_lead_date
  from out.part0 as p
  left join out.hist_pairs as h
    on p.company_id=h.lender_id and h.PackageID ne p.package_id
   and h.package_date<p.issue_date
   and h.package_date>=intnx('year',p.issue_date,-5,'same')
  left join out.hist_leads0 as l
    on h.BorrowerCompanyID=l.BorrowerCompanyID and h.PackageID=l.PackageID
   and l.lender_id=p.lead_id
  group by p.facility_id,p.company_id;

  create table out.participation as
  select p.facility_id, p.package_id, p.borrower_id, p.gvkey, p.permno,
         p.issue_date, p.year, p.qtr, p.lead_id, p.company_id,
         case when b.last_borr_date is null then 1 else 0 end as part_borr_nr,
         case when l.last_lead_date is null then 1 else 0 end as part_lead_nr,
         f.facility_amt, f.currency, f.comp_curcdq, f.comp_currency_ok,
         f.purpose, f.maturity_months, f.collateral,
         f.revolver, f.termloanb, f.spread_bps, f.spread, f.amount, f.PP,
         f.ncovenants, f.roa, f.intcov, f.leverage, f.size, f.zscore,
         f.mtb, f.mtb_pos, f.bookneg, f.loss, f.sich, f.sic2, f.media_sent, f.press_sent,
         f.rated, f.rated_strict, f.fisd_issuer_count, f.fisd_name_exact,
         f.fisd_name_suffix, f.fisd_name_disagree, f.fisd_issuer_ambiguous,
         f.sp_lticrm_seen, f.analyst_cov, f.ret180, f.negret, f.prior_packages,
         f.prior_usd, f.prior_nonusd, f.prior_bad_amt, f.prior_date, f.Outstanding,
         f.time_between, f.borrlead_nr, f.first_time_lead, f.standards_change,
         f.tight_credit, f.leadshare
  from out.part0 as p
  left join out.part_borr_hist as b on p.facility_id=b.facility_id and p.company_id=b.company_id
  left join out.part_lead_hist as l on p.facility_id=l.facility_id and p.company_id=l.company_id
  left join out.facility as f on p.facility_id=f.facility_id;
quit;

/* Native population, join and complete-variable counts. */
proc sql;
  title 'Aggregate facility build counts by issue year';
  select year, count(*) as facilities,
         sum(not missing(media_sent)) as media_nonmissing,
         sum(not missing(press_sent)) as press_nonmissing,
         sum(not missing(spread)) as spread_nonmissing,
         sum(not missing(ret180)) as return_nonmissing,
         sum(not missing(rated)) as rating_nonmissing,
         sum(rated=1) as rating_yes, sum(rated=0) as rating_nr,
         sum(not missing(rated_strict)) as strict_rating_nonmissing,
         sum(rated_strict=1) as strict_rating_yes, sum(rated_strict=0) as strict_rating_nr,
         sum(comp_currency_ok=1 and upcase(strip(comp_curcdq))='USD') as comp_usd_currency,
         sum(comp_currency_ok=1 and upcase(strip(comp_curcdq)) ne 'USD') as comp_nonusd_currency,
         sum(comp_currency_ok=0) as comp_currency_unusable,
         sum(not missing(roa) and (missing(IBQ) or ATQ<=0)) as roa_guard_violations,
         sum(not missing(intcov) and (missing(OIADPQ) or XINTQ<=0)) as intcov_guard_violations,
         sum(not missing(leverage) and (missing(LTQ) or ATQ<=0)) as leverage_guard_violations,
         sum(not missing(zscore) and (missing(ACTQ) or missing(LCTQ) or missing(REQ)
             or missing(OIADPQ) or missing(PRCCQ) or missing(CSHOQ) or missing(SALEQ)
             or missing(ATQ) or missing(LTQ))) as zscore_guard_violations,
         sum(not missing(zscore) and not missing(CEQQ) and CEQQ<0) as zscore_with_negative_book,
         sum(not missing(mtb) and (missing(CEQQ) or CEQQ=0 or missing(PRCCQ) or missing(CSHOQ))) as mtb_guard_violations,
         sum(not missing(mtb) and not missing(CEQQ) and CEQQ<0) as mtb_signed_negative_book,
         sum(not missing(mtb_pos)) as mtb_positive_book_available,
         sum(not missing(loss) and missing(IBQ)) as loss_income_guard_violations,
         sum(loss=1 and missing(IBQ)) as false_loss_from_missing_income,
         sum(fisd_name_exact=1) as exact_name_link,
         sum(fisd_name_suffix=1) as suffix_name_link,
         sum(fisd_name_disagree=1) as name_disagreement,
         sum(fisd_issuer_ambiguous=1) as ambiguous_issuer,
         sum(sp_lticrm_seen=1) as sp_longterm_observed,
         sum(comp_stale_excluded=1) as comp_stale_excluded,
         sum(comp_tie_rows>1) as comp_tied_facilities,
         sum(comp_ambiguous=1) as comp_tie_conflicts,
         sum(not missing(leadshare)) as leadshare_nonmissing
  from out.facility group by year order by year;
  title;
  title 'Aggregate participant build counts by issue year';
  select year, count(*) as participations,
         count(distinct facility_id) as facilities,
         sum(part_borr_nr=1) as no_borrower_relation,
         sum(part_lead_nr=1) as no_lead_relation
  from out.participation group by year order by year;
  title;
  title 'Facility and participant key checks';
  select count(*) as facility_rows, count(distinct facility_id) as distinct_facilities
    from out.facility;
  select count(*) as participant_rows,
         count(distinct cats(put(facility_id,best32.),'|',put(company_id,best32.))) as distinct_pairs
    from out.participation;
  title 'Selected quarterly currency and affected monetary controls';
  select comp_curcdq, count(*) as facilities,
         sum(not missing(size)) as size_available,
         sum(not missing(zscore)) as zscore_available,
         sum(not missing(mtb)) as mtb_available,
         sum(not missing(mtb_pos)) as mtb_positive_book_available
  from out.facility group by comp_curcdq order by comp_curcdq;
  select comp_curcdq, count(*) as participant_rows,
         sum(not missing(size)) as size_available,
         sum(not missing(zscore)) as zscore_available,
         sum(not missing(mtb)) as mtb_available,
         sum(not missing(mtb_pos)) as mtb_positive_book_available
  from out.participation group by comp_curcdq order by comp_curcdq;
  title;
quit;

/* Keep the two analysis files private under this attempt. */
data out.facility;
  set out.facility;
  label media_sent='Media sentiment' press_sent='Press release sentiment'
    borrlead_nr='Borrower-lead no relationship' leadshare='Lead share, percentage points'
    mtb='MTB with signed nonzero book equity' mtb_pos='MTB with positive book equity'
    bookneg='Negative book equity diagnostic indicator'
    ret180='Market-adjusted return'
    negret='Negative return' ncovenants='Number of financial covenants'
    rated='FISD active senior agency rating' rated_strict='Exact-name FISD rating'
    sp_lticrm_seen='S&P long-term issuer record in prior 365 days'
    comp_gap_days='Days since latest eligible prior quarterly date'
    comp_curcdq='Currency of selected quarterly Compustat record'
    comp_currency_ok='Selected quarter has one observed currency'
    comp_stale_excluded='Older prior quarterly record excluded'
    comp_tie_rows='Number of tied prior quarterly records'
    comp_ambiguous='Conflicting values among tied quarters'
    purpose='Primary loan purpose';
run;

data out.participation;
  set out.participation;
  label media_sent='Media sentiment' press_sent='Press release sentiment'
    borrlead_nr='Borrower-lead no relationship'
    mtb='MTB with signed nonzero book equity' mtb_pos='MTB with positive book equity'
    bookneg='Negative book equity diagnostic indicator'
    part_borr_nr='Participant-borrower no relationship'
    part_lead_nr='Participant-lead no relationship'
    ret180='Market-adjusted return' negret='Negative return'
    rated='FISD active senior agency rating' rated_strict='Exact-name FISD rating'
    sp_lticrm_seen='S&P long-term issuer record in prior 365 days'
    ncovenants='Number of financial covenants' purpose='Primary loan purpose';
run;
