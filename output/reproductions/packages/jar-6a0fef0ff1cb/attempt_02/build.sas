options errorabend nonumber nodate nocenter linesize=180 pagesize=100;
%let sasroot=%sysget(ACCTREPL_SAS_ROOT);

libname ds "&sasroot./tfn/dealscan" access=readonly;
libname cr "&sasroot./crsp/a_stock" access=readonly;
libname cc "&sasroot./crsp/a_ccm" access=readonly;
libname cmp "&sasroot./comp/d_na" access=readonly;
libname cmco "&sasroot./comp/d_na/company" access=readonly;
libname rt "&sasroot./comp/d_na/rating" access=readonly;
libname sec "&sasroot./sec/common" access=readonly;
libname wrdssec "&sasroot./sec" access=readonly;
libname out "data";

data pkg0;
    set ds.package(keep=PackageID BorrowerCompanyID Ticker DealActiveDate Company
        DealAmount Currency ExchangeRate ExcessCFSweep AssetSalesSweep DebtIssuanceSweep
        EquityIssuanceSweep DividendRestrictions InsuranceProceedsSweep
        where=(DealActiveDate between '01jan2008'd and '31dec2012'd));
    length pack_ticker $12 pack_name $125 borrower_name $125 dividend_text $80;
    pack_ticker=strip(upcase(Ticker));
    pack_name=compress(upcase(Company),,'kad');
    borrower_name=strip(Company);
    dividend_text=upcase(compbl(strip(vvalue(DividendRestrictions))));
    format DealActiveDate yymmdd10.;
run;

data names0;
    set cr.msenames(keep=PERMNO TICKER COMNAM NAMEDT NAMEENDT
        where=(NAMEDT<='31dec2012'd and NAMEENDT>='01jan2008'd));
    length name_ticker $12 crsp_name $125;
    name_ticker=strip(upcase(TICKER));
    crsp_name=compress(upcase(COMNAM),,'kad');
run;

data wcik0;
    set sec.wciklink_gvkey(keep=GVKEY CIK LINK_START_DATE LINK_END_DATE);
    length cik_key $10;
    cik_key=strip(CIK);
run;

proc sql;
    create table ticker_link as
    select distinct p.PackageID,p.BorrowerCompanyID,p.DealActiveDate,p.DealAmount,
           p.Currency,p.ExchangeRate,p.pack_ticker,p.pack_name,p.borrower_name,p.dividend_text,
           p.ExcessCFSweep,p.AssetSalesSweep,p.DebtIssuanceSweep,
           p.EquityIssuanceSweep,p.InsuranceProceedsSweep,
           n.PERMNO,n.crsp_name,c.GVKEY
    from pkg0 as p
    inner join names0 as n
      on p.pack_ticker=n.name_ticker and p.pack_ticker ne ''
     and p.DealActiveDate between n.NAMEDT and n.NAMEENDT
    inner join cc.ccmxpf_linktable as c
      on n.PERMNO=c.LPERMNO and c.LINKTYPE in ('LC','LU')
     and c.LINKPRIM in ('P','C')
     and (missing(c.LINKDT) or c.LINKDT<=p.DealActiveDate)
     and (missing(c.LINKENDDT) or c.LINKENDDT>=p.DealActiveDate);

    create table named_link as
    select t.*,compress(upcase(co.CONM),,'kad') as comp_name length=125,
           compress(upcase(co.CONML),,'kad') as comp_long_name length=125,
           (t.pack_name ne '' and
              (t.pack_name=t.crsp_name or t.pack_name=calculated comp_name
               or t.pack_name=calculated comp_long_name)) as exact_name
    from ticker_link as t
    left join cmco.company as co on t.GVKEY=co.GVKEY;

    create table cik_link as
    select a.*,w.cik_key as CIK length=10
    from named_link as a
    inner join wcik0 as w
      on a.GVKEY=w.GVKEY
     and (missing(w.LINK_START_DATE) or w.LINK_START_DATE<=a.DealActiveDate)
     and (missing(w.LINK_END_DATE) or w.LINK_END_DATE>=a.DealActiveDate)
    where a.exact_name=1 and not missing(w.CIK);

    create table issuer_counts as
    select PackageID,count(distinct GVKEY) as ngvkey,
           count(distinct CIK) as ncik
    from cik_link
    group by PackageID;

    create table linked_raw as
    select a.PackageID,a.BorrowerCompanyID,a.GVKEY,a.CIK,a.DealActiveDate,
           a.DealAmount,a.Currency,a.ExchangeRate,a.pack_ticker,a.pack_name,a.borrower_name,
           a.dividend_text,a.ExcessCFSweep,a.AssetSalesSweep,
           a.DebtIssuanceSweep,a.EquityIssuanceSweep,a.InsuranceProceedsSweep
    from cik_link as a inner join issuer_counts as n
      on a.PackageID=n.PackageID
    where n.ngvkey=1 and n.ncik=1;

    create table linked as
    select distinct PackageID,BorrowerCompanyID,GVKEY,CIK,DealActiveDate,
           DealAmount,Currency,ExchangeRate,pack_ticker,pack_name,borrower_name,dividend_text,
           ExcessCFSweep,AssetSalesSweep,DebtIssuanceSweep,
           EquityIssuanceSweep,InsuranceProceedsSweep
    from linked_raw;

    select count(*) as raw_link_rows,count(distinct PackageID) as raw_link_packages
    from linked_raw;
    select count(*) as unique_link_rows,count(distinct PackageID) as unique_link_packages
    from linked;
    select count(*) as package_window_rows,count(distinct PackageID) as package_window_packages
    from pkg0;
    select count(*) as ticker_link_rows,count(distinct PackageID) as ticker_link_packages
    from ticker_link;
    select count(*) as named_link_rows,count(distinct PackageID) as named_link_packages,
           sum(exact_name=1) as exact_name_rows
    from named_link;
    select count(*) as cik_link_rows,count(distinct PackageID) as cik_link_packages
    from cik_link;
quit;

data covtype;
    set ds.financialcovenant(keep=PackageID CovenantType)
        ds.networthcovenant(keep=PackageID CovenantType);
    length ctype $100;
    ctype=upcase(compbl(strip(CovenantType)));
    affected_core=(ctype in
       ('MAX. DEBT TO EBITDA','MAX. SENIOR DEBT TO EBITDA',
        'MAX. DEBT TO TANGIBLE NET WORTH','MAX. DEBT TO EQUITY',
        'MIN. CURRENT RATIO','MIN. QUICK RATIO','NET WORTH','TANGIBLE NET WORTH'));
    affected_debt_assets=(ctype in
       ('MAX. LEVERAGE RATIO','MAX. SENIOR LEVERAGE',
        'MAX. DEBT TO ASSETS','MAX. SENIOR DEBT TO ASSETS'));
    affected=(affected_core or affected_debt_assets);
    debt_restrict=(affected_debt_assets or
       ctype in ('MAX. DEBT TO EBITDA','MAX. SENIOR DEBT TO EBITDA',
        'MAX. DEBT TO TANGIBLE NET WORTH','MAX. DEBT TO EQUITY'));
    networth=(ctype in ('NET WORTH','TANGIBLE NET WORTH'));
    earnings=(ctype in ('MIN. INTEREST COVERAGE','MIN. FIXED CHARGE COVERAGE',
        'MIN. DEBT SERVICE COVERAGE','MIN. EBITDA','MIN. CASH INTEREST COVERAGE'));
    liquidity=(ctype in ('MIN. CURRENT RATIO','MIN. QUICK RATIO'));
    capex=(index(ctype,'CAPEX')>0 or index(ctype,'CAPITAL EXPEND')>0
        or index(ctype,'CAPITAL EXP')>0);
run;

data facsrc;
    set ds.facility(keep=PackageID FacilityID FacilityStartDate FacilityEndDate
        LoanType FacilityAmt Currency ExchangeRate Maturity Secured
        where=(FacilityStartDate between '01jan2008'd and '31dec2012'd));
    length secured_text $40 loan_text $120;
    secured_text=upcase(compbl(strip(vvalue(Secured))));
    loan_text=upcase(compbl(strip(vvalue(LoanType))));
run;

proc sql;
    create table cov_pkg as
    select PackageID,max(affected_core) as affected_core,
           max(affected_debt_assets) as affected_debt_assets,
           max(affected) as affected,max(debt_restrict) as debt_restrict,
           max(networth) as networth_covenant,max(earnings) as earnings_covenant,
           max(liquidity) as liquidity_covenant,max(capex) as capex_restrict
    from covtype group by PackageID;

    create table fac0 as
    select f.PackageID,f.FacilityID,f.FacilityStartDate,f.FacilityEndDate,
           f.LoanType,f.FacilityAmt,f.Currency,f.ExchangeRate,
           f.Maturity,f.secured_text,f.loan_text
    from facsrc as f
    inner join linked as p on f.PackageID=p.PackageID
    where f.FacilityStartDate=p.DealActiveDate;

    create table fac_pkg as
    select PackageID,
           max(index(loan_text,'REVOLVER')>0 or index(loan_text,'REVOLVING')>0) as revolver,
           max(index(loan_text,'TERM LOAN B')>0 or index(loan_text,'TERM LOAN C')>0
               or index(loan_text,'TERM LOAN D')>0 or index(loan_text,'TERM LOAN E')>0
               or index(loan_text,'TERM LOAN F')>0 or index(loan_text,'TERM LOAN G')>0
               or index(loan_text,'TERM LOAN H')>0 or index(loan_text,'TERM LOAN I')>0
               or index(loan_text,'TERM LOAN J')>0 or index(loan_text,'TERM LOAN K')>0
               or index(loan_text,'TERM LOAN L')>0 or index(loan_text,'TERM LOAN M')>0
               or index(loan_text,'TERM LOAN N')>0 or index(loan_text,'TERM LOAN O')>0
               or index(loan_text,'TERM LOAN P')>0 or index(loan_text,'TERM LOAN Q')>0
               or index(loan_text,'TERM LOAN R')>0 or index(loan_text,'TERM LOAN S')>0
               or index(loan_text,'TERM LOAN T')>0 or index(loan_text,'TERM LOAN U')>0
               or index(loan_text,'TERM LOAN V')>0 or index(loan_text,'TERM LOAN W')>0
               or index(loan_text,'TERM LOAN X')>0 or index(loan_text,'TERM LOAN Y')>0
               or index(loan_text,'TERM LOAN Z')>0) as inst_tranche,
           max(secured_text='YES' or secured_text='Y') as any_secured,
           max(secured_text='NO' or secured_text='N') as any_unsecured,
           count(distinct FacilityID) as facility_count,
           sum(case when FacilityAmt>0 then FacilityAmt else 0 end) as original_day_positive_face,
           sum(case when FacilityAmt>0 then 1 else 0 end) as original_day_positive_count,
           sum(missing(FacilityAmt) or FacilityAmt<=0) as original_day_bad_amount_count
    from fac0 group by PackageID;

    create table pp_pkg as
    select f.PackageID,max(not missing(p.PerformancePricingType)) as pp
    from fac0 as f
    left join ds.performancepricing as p on f.FacilityID=p.FacilityID
    group by f.PackageID;

    create table lender0 as
    select distinct f.PackageID,l.CompanyID,
           upcase(compbl(strip(l.LenderRole))) as lender_role length=40
    from fac0 as f inner join ds.lendershares as l
      on f.FacilityID=l.FacilityID
    where not missing(l.CompanyID);
    create table lender_pkg as
    select PackageID,count(distinct CompanyID) as lender_count,
           count(distinct case when lender_role='PARTICIPANT' then CompanyID else . end)
                as participant_count,
           sum(missing(lender_role)) as lender_role_missing_count
    from lender0 group by PackageID;

    create table loan_frame as
    select p.*,c.affected_core,c.affected_debt_assets,c.affected,
           c.debt_restrict,c.networth_covenant,c.earnings_covenant,
           c.liquidity_covenant,c.capex_restrict,
           f.revolver,f.inst_tranche,f.any_secured,f.any_unsecured,
           f.facility_count,f.original_day_positive_face,
           f.original_day_positive_count,f.original_day_bad_amount_count,
           pp.pp,l.lender_count,l.participant_count,l.lender_role_missing_count
    from linked as p
    left join cov_pkg as c on p.PackageID=c.PackageID
    left join fac_pkg as f on p.PackageID=f.PackageID
    left join pp_pkg as pp on p.PackageID=pp.PackageID
    left join lender_pkg as l on p.PackageID=l.PackageID;
quit;

data loan_frame;
    set loan_frame;
    year=year(DealActiveDate);
    if missing(affected) then affected=0;
    if missing(affected_core) then affected_core=0;
    if missing(affected_debt_assets) then affected_debt_assets=0;
    if missing(debt_restrict) then debt_restrict=0;
    if missing(networth_covenant) then networth_covenant=0;
    if missing(earnings_covenant) then earnings_covenant=0;
    if missing(liquidity_covenant) then liquidity_covenant=0;
    if missing(capex_restrict) then capex_restrict=0;
    if missing(pp) then pp=0;
    if missing(revolver) and facility_count>0 then revolver=0;
    if missing(inst_tranche) and facility_count>0 then inst_tranche=0;
    if any_secured=1 then collateral=1;
    else if any_unsecured=1 and any_secured=0 then collateral=0;
    else collateral=.;
    if not missing(lender_count) then do;
       syndicate_size=log(1+lender_count);
       syndicate_size_allloan=log(lender_count);
       if lender_count=1 then syndicate_size_bilateral0=0;
       else syndicate_size_bilateral0=log(1+lender_count);
    end;
    if not missing(participant_count) and lender_role_missing_count=0 then
       syndicate_size_participants=log(1+participant_count);
    if original_day_bad_amount_count=0
       and original_day_positive_count=facility_count
       and original_day_positive_face>0 then do;
       debt_size=log(original_day_positive_face/1000000);
       debt_size_complete=1;
    end;
    else debt_size_complete=0;
    if not missing(DealAmount) and DealAmount>0 then
       debt_size_dealamount=log(DealAmount/1000000);
    if dividend_text in ('YES','Y','1') then dividend_restriction=1;
    else if dividend_text in ('NO','N','0') then dividend_restriction=0;
    else dividend_restriction=.;
    dividend_recorded=not missing(dividend_restriction);
    dividend_paper0=coalesce(dividend_restriction,0);
    sweep_known=nmiss(ExcessCFSweep,AssetSalesSweep,DebtIssuanceSweep,
        EquityIssuanceSweep,InsuranceProceedsSweep)<5;
    /* Table 1 defines package presence and zero otherwise.  Keep the source
       observation flag so the blank-as-zero interpretation is auditable. */
    sweep_covenant=0;
    if max(ExcessCFSweep,AssetSalesSweep,DebtIssuanceSweep,
       EquityIssuanceSweep,InsuranceProceedsSweep)>0 then sweep_covenant=1;
    sweep_recorded=sweep_covenant;
    if not sweep_known then sweep_recorded=.;
    sweep_missing_zero=sweep_covenant;
    dividend_missing_zero=(dividend_restriction=1);
    collateral_missing_zero=(collateral=1);
    collateral_recorded=not missing(collateral);
    collateral_paper0=coalesce(collateral,0);
run;

data qsrc;
    set cmp.fundq(keep=GVKEY DATADATE INDFMT CONSOL POPSRC DATAFMT
        FYEARQ FQTR FYR DATAFQTR PDATEQ UPDQ
        CURCDQ RDQ ATQ IBQ DLCQ DLTTQ
        RECTQ IVSTQ IVAEQQ IVAOQ APQ CISECGLQ AOL2Q AUL3Q AQPL1Q LQPL1Q
        LOL2Q LUL3Q
        where=(DATADATE between '01jan2007'd and '31dec2012'd
          and INDFMT='INDL' and CONSOL='C' and POPSRC='D' and DATAFMT='STD'));
run;

data asrc;
    set cmp.funda(keep=GVKEY DATADATE INDFMT CONSOL POPSRC DATAFMT FYR
        CURCD SICH AT IB RECT IVST IVAEQ IVAO
        AP DLC DLTT MRC1 MRC2 MRC3 MRC4 MRC5 CISECGL AOL2 AUL3 AQPL1
        LQPL1 LOL2 LUL3 CLFC CLFX CLL CLG CLIS CLLC
        where=(DATADATE between '01jan2006'd and '31dec2012'd
          and INDFMT='INDL' and CONSOL='C' and POPSRC='D' and DATAFMT='STD'));
run;

data ratings0;
    set rt.adsprate(keep=GVKEY DATADATE SPLTICRM SPSTICRM
        where=(DATADATE between '01jan2006'd and '31dec2012'd));
    length lt_text st_text $20;
    lt_text=upcase(compbl(strip(vvalue(SPLTICRM))));
    st_text=upcase(compbl(strip(vvalue(SPSTICRM))));
    rating_present=(not missing(SPLTICRM) and
       lt_text not in ('NR','N/A','NM','N.M.','NONE','.') )
       or (not missing(SPSTICRM) and
       st_text not in ('NR','N/A','NM','N.M.','NONE','.'));
run;

proc sql;
    create table qdups as
    select GVKEY,DATADATE,count(*) as n,
           count(distinct FYEARQ) as n_fyear,
           count(distinct FQTR) as n_fqtr,
           count(distinct FYR) as n_fyr,
           count(distinct DATAFQTR) as n_datafqtr,
           count(distinct PDATEQ) as n_pdate,
           count(distinct RDQ) as n_rdq,
           count(distinct UPDQ) as n_upd,
           count(distinct CURCDQ) as n_currency,
           count(distinct ATQ) as n_assets,
           count(distinct IBQ) as n_ib,
           count(distinct DLCQ) as n_dlc,
           count(distinct DLTTQ) as n_dltt
    from qsrc group by GVKEY,DATADATE having calculated n>1;
    create table adups as
    select GVKEY,DATADATE,count(*) as n
    from asrc group by GVKEY,DATADATE having calculated n>1;
    create table rdups as
    select GVKEY,DATADATE,count(*) as n
    from ratings0 group by GVKEY,DATADATE having calculated n>1;
    select count(*) into :nqdups trimmed from qdups;
    select count(*) into :nadups trimmed from adups;
    select count(*) into :nrdups trimmed from rdups;
quit;

proc sql;
    select count(*) as duplicate_quarter_keys,
           sum(n) as duplicate_quarter_rows,
           sum(n_fyear>1) as differing_fiscal_year,
           sum(n_fqtr>1) as differing_fiscal_quarter,
           sum(n_fyr>1) as differing_fiscal_year_end,
           sum(n_datafqtr>1) as differing_report_period,
           sum(n_pdate>1) as differing_preliminary_date,
           sum(n_rdq>1) as differing_release_date,
           sum(n_upd>1) as differing_update_code,
           sum(n_currency>1) as differing_currency,
           sum(n_assets>1) as differing_assets,
           sum(n_ib>1) as differing_income,
           sum(n_dlc>1) as differing_current_debt,
           sum(n_dltt>1) as differing_long_debt
    from qdups;
quit;

proc sort data=qsrc out=q_exact nodupkey;
    by GVKEY DATADATE CURCDQ RDQ ATQ IBQ DLCQ DLTTQ RECTQ IVSTQ IVAEQQ IVAOQ APQ
       CISECGLQ AOL2Q AUL3Q AQPL1Q LQPL1Q LOL2Q LUL3Q;
run;

proc sql;
    create table qkey_n as
    select GVKEY,DATADATE,count(*) as qrows
    from q_exact group by GVKEY,DATADATE;

    select count(*) as duplicate_quarter_keys_global,
           sum(n) as duplicate_quarter_rows_global,
           sum(n_fyear>1) as differing_fiscal_year_global,
           sum(n_fqtr>1) as differing_fiscal_quarter_global,
           sum(n_fyr>1) as differing_fiscal_year_end_global,
           sum(n_datafqtr>1) as differing_report_period_global,
           sum(n_rdq>1) as differing_release_date_global,
           sum(n_currency>1) as differing_currency_global,
           sum(n_assets>1) as differing_assets_global,
           sum(n_ib>1) as differing_income_global,
           sum(n_dlc>1) as differing_current_debt_global,
           sum(n_dltt>1) as differing_long_debt_global
    from qdups;
    select count(*) as q_consumed_conflicts_all
    from qkey_n where qrows>1;
    select count(*) as annual_duplicate_keys_global from adups;
    select count(*) as rating_duplicate_keys_global from rdups;
quit;

proc sql;
    create table qlatest as
    select p.PackageID,p.GVKEY,max(q.DATADATE) as qdate format=date9.
    from loan_frame as p left join qkey_n as q
      on p.GVKEY=q.GVKEY and q.DATADATE<p.DealActiveDate
    group by p.PackageID,p.GVKEY;
    create table qlatest_n as
    select p.PackageID,p.qdate,q.qrows
    from qlatest as p left join qkey_n as q
      on p.GVKEY=q.GVKEY and p.qdate=q.DATADATE;
    create table alatest as
    select p.PackageID,max(a.DATADATE) as adate format=date9.
    from loan_frame as p left join asrc as a
      on p.GVKEY=a.GVKEY and a.DATADATE<p.DealActiveDate
    group by p.PackageID;
    create table rlatest as
    select p.PackageID,max(r.DATADATE) as rdate format=date9.
    from loan_frame as p left join ratings0 as r
      on p.GVKEY=r.GVKEY and r.DATADATE<p.DealActiveDate
    group by p.PackageID;

    create table period_data as
    select p.*,q0.qdate,q0.qrows,a0.adate,r0.rdate,
      q.CURCDQ,q.RDQ,q.ATQ,q.IBQ,q.DLCQ,q.DLTTQ,q.RECTQ,q.IVSTQ,
      q.IVAEQQ,q.IVAOQ,q.APQ,q.CISECGLQ,q.AOL2Q,q.AUL3Q,
      q.AQPL1Q,q.LQPL1Q,q.LOL2Q,q.LUL3Q,
      a.CURCD,a.SICH,a.AT,a.IB,a.DLC,a.DLTT,a.RECT,a.IVST,a.IVAEQ,
      a.IVAO,a.AP,a.CISECGL,a.MRC1,a.MRC2,a.MRC3,a.MRC4,a.MRC5,
      a.AOL2,a.AUL3,a.AQPL1,a.LQPL1,a.LOL2,a.LUL3,
      a.CLFC,a.CLFX,a.CLL,a.CLG,a.CLIS,a.CLLC,
      r.SPLTICRM,r.SPSTICRM,r.rating_present
    from loan_frame as p
    left join qlatest_n as q0 on p.PackageID=q0.PackageID
    left join q_exact as q on p.GVKEY=q.GVKEY and q0.qdate=q.DATADATE
       and q0.qrows=1
    left join alatest as a0 on p.PackageID=a0.PackageID
    left join asrc as a on p.GVKEY=a.GVKEY and a0.adate=a.DATADATE
    left join rlatest as r0 on p.PackageID=r0.PackageID
    left join ratings0 as r on p.GVKEY=r.GVKEY and r0.rdate=r.DATADATE;
quit;

data model_frame;
    set period_data;
    q_gap=DealActiveDate-qdate;
    a_gap=DealActiveDate-adate;
    r_gap=DealActiveDate-rdate;
    q_recent=(not missing(qdate) and qrows=1 and q_gap>=0 and q_gap<=125
        and upcase(strip(CURCDQ))='USD');
    q_conflict=(qrows>1);
    a_recent=(not missing(adate) and a_gap>=0 and a_gap<=420
        and upcase(strip(CURCD))='USD');

    /* The paper's main accounts use the last prior quarter; the annual
       year-end is used when a quarterly item is unavailable. */
    total_assets=.;
    income_before_extra=.;
    current_debt=.;
    long_debt=.;
    if q_recent then do;
        if not missing(ATQ) then total_assets=ATQ;
        if not missing(IBQ) then income_before_extra=IBQ;
        if not missing(DLCQ) then current_debt=DLCQ;
        if not missing(DLTTQ) then long_debt=DLTTQ;
    end;
    if not q_recent and a_recent then do;
        if missing(total_assets) and not missing(AT) then total_assets=AT;
        if missing(income_before_extra) and not missing(IB) then income_before_extra=IB;
        if missing(current_debt) and not missing(DLC) then current_debt=DLC;
        if missing(long_debt) and not missing(DLTT) then long_debt=DLTT;
    end;
    if q_recent and a_recent then do;
        if missing(total_assets) and not missing(AT) then total_assets=AT;
        if missing(income_before_extra) and not missing(IB) then income_before_extra=IB;
        if missing(current_debt) and not missing(DLC) then current_debt=DLC;
        if missing(long_debt) and not missing(DLTT) then long_debt=DLTT;
    end;
    if total_assets<=0 then total_assets=.;

    rect_i=.; ivst_i=.; ivaeq_i=.; ivao_i=.; ap_i=.; dlc_i=.; dltt_i=.;
    if q_recent then do;
        rect_i=RECTQ; if missing(rect_i) and a_recent then rect_i=RECT;
        ivst_i=IVSTQ; if missing(ivst_i) and a_recent then ivst_i=IVST;
        ivaeq_i=IVAEQQ; if missing(ivaeq_i) and a_recent then ivaeq_i=IVAEQ;
        ivao_i=IVAOQ; if missing(ivao_i) and a_recent then ivao_i=IVAO;
        ap_i=APQ; if missing(ap_i) and a_recent then ap_i=AP;
        dlc_i=DLCQ; if missing(dlc_i) and a_recent then dlc_i=DLC;
        dltt_i=DLTTQ; if missing(dltt_i) and a_recent then dltt_i=DLTT;
    end;
    else if not q_recent and a_recent then do;
        rect_i=RECT; ivst_i=IVST; ivaeq_i=IVAEQ; ivao_i=IVAO;
        ap_i=AP; dlc_i=DLC; dltt_i=DLTT;
    end;
    eligible_count=n(rect_i,ivst_i,ivaeq_i,ivao_i,ap_i,dlc_i,dltt_i);
    eligible_fv=.;
    if eligible_count=7 and total_assets>0 then
       eligible_fv=sum(rect_i,ivst_i,ivaeq_i,ivao_i,ap_i,dlc_i,dltt_i)/total_assets;
    eligible_fv_annual=.;
    annual_eligible_count=n(RECT,IVST,IVAEQ,IVAO,AP,DLC,DLTT);
    if a_recent and annual_eligible_count=7 and AT>0 then
       eligible_fv_annual=sum(RECT,IVST,IVAEQ,IVAO,AP,DLC,DLTT)/AT;

    aol2_i=.; aul3_i=.; lol2_i=.; lul3_i=.; aqpl1_i=.; lqpl1_i=.;
    if q_recent then do;
        aol2_i=AOL2Q; if missing(aol2_i) and a_recent then aol2_i=AOL2;
        aul3_i=AUL3Q; if missing(aul3_i) and a_recent then aul3_i=AUL3;
        lol2_i=LOL2Q; if missing(lol2_i) and a_recent then lol2_i=LOL2;
        lul3_i=LUL3Q; if missing(lul3_i) and a_recent then lul3_i=LUL3;
        aqpl1_i=AQPL1Q; if missing(aqpl1_i) and a_recent then aqpl1_i=AQPL1;
        lqpl1_i=LQPL1Q; if missing(lqpl1_i) and a_recent then lqpl1_i=LQPL1;
    end;
    else if not q_recent and a_recent then do;
        aol2_i=AOL2; aul3_i=AUL3; lol2_i=LOL2; lul3_i=LUL3;
        aqpl1_i=AQPL1; lqpl1_i=LQPL1;
    end;
    fv_components=n(aqpl1_i,aol2_i,aul3_i,lqpl1_i,lol2_i,lul3_i);
    fv_num=sum(aol2_i,aul3_i,lol2_i,lul3_i);
    fv_den=sum(aqpl1_i,aol2_i,aul3_i,lqpl1_i,lol2_i,lul3_i);
    fv_missing_zero=(fv_components=0);
    fv_zero_den=(not missing(fv_den) and fv_den=0 and fv_num=0);
    if fv_components=0 then fv_ratio=0;
    else if fv_den>0 then fv_ratio=fv_num/fv_den;
    else if fv_den=0 and fv_num=0 then fv_ratio=0;
    else fv_ratio=.;

    /* Annual-only sensitivity uses one preceding fiscal-year record for all
       fair-value components; the mixed quarter/annual values above remain primary. */
    annual_fv_components=n(AQPL1,AOL2,AUL3,LQPL1,LOL2,LUL3);
    annual_fv_num=sum(AOL2,AUL3,LOL2,LUL3);
    annual_fv_den=sum(AQPL1,AOL2,AUL3,LQPL1,LOL2,LUL3);
    fv_ratio_annual=.;
    if a_recent then do;
       if annual_fv_components=0 then fv_ratio_annual=0;
       else if annual_fv_den>0 then fv_ratio_annual=annual_fv_num/annual_fv_den;
       else if annual_fv_den=0 and annual_fv_num=0 then fv_ratio_annual=0;
    end;

    if total_assets>0 then do;
       size=total_assets/1000;
       size_log=log(size);
       if n(current_debt,long_debt)=2 then leverage=(current_debt+long_debt)/total_assets;
       if not missing(income_before_extra) then roa=income_before_extra/total_assets;
    end;

    mrc_count=n(MRC1,MRC2,MRC3,MRC4,MRC5);
    lease=.;
    if mrc_count=5 and total_assets>0 then
       lease=(MRC1/1.1)+(MRC2/(1.1**2))+(MRC3/(1.1**3))
             +(MRC4/(1.1**4))+(MRC5/(1.1**5));
    if total_assets>0 and mrc_count=5 then lease=lease/total_assets;

    cont_field_count=n(CLFC,CLFX,CLL,CLG,CLIS,CLLC);
    cont_all_fields_missing=(cont_field_count=0);
    cont_max=max(abs(CLFC),abs(CLFX),abs(CLL),abs(CLG),abs(CLIS),abs(CLLC));
    if missing(cont_max) then contingent=0;
    else contingent=(cont_max>0);
    cgl=.;
    if q_recent then do;
        cgl=CISECGLQ;
        if missing(cgl) and a_recent then cgl=CISECGL;
    end;
    else if not q_recent and a_recent then cgl=CISECGL;
    if not missing(cgl) and total_assets>0 then unrealized=abs(cgl)/total_assets;
    rating_source_observed=not missing(rdate);
    rating_available=.;
    if rating_source_observed and r_gap>=0 then do;
       if r_gap<=420 then rating_available=(rating_present=1);
       else rating_available=0;
    end;

    /* Exact four-digit ranges from the verified FF48 definition. */
    ff_industry=.;
    if not missing(SICH) then do;
       if (2800<=SICH<=2829) or (2850<=SICH<=2879)
          or (2890<=SICH<=2899) then ff_industry=14;
       else if (1000<=SICH<=1039) or (1050<=SICH<=1119)
          or (1400<=SICH<=1499) then ff_industry=28;
       else if SICH=1300 or (1310<=SICH<=1339)
          or (1370<=SICH<=1382) or SICH=1389
          or (2900<=SICH<=2912) or (2990<=SICH<=2999) then ff_industry=30;
       else if SICH=4900 or (4910<=SICH<=4911)
          or (4920<=SICH<=4925) or (4930<=SICH<=4932)
          or (4939<=SICH<=4942) then ff_industry=31;
       else ff_industry=0;
    end;
    if missing(SICH) then hedge_industry=.;
    else hedge_industry=(ff_industry in (14,28,30,31));

    /* Unclassified package flags remain missing; missing-as-zero variants
       are retained for aggregate support checks. */
    sweep_any0=sweep_missing_zero;
    div_any0=dividend_missing_zero;
    coll_any0=collateral_missing_zero;
    exclude=.;
    format DealActiveDate qdate adate rdate RDQ date9.;
run;

proc import datafile='data/contract_pairs.csv'
    out=contract_pairs_import dbms=csv replace;
    getnames=yes;
    guessingrows=max;
run;

data contract_pairs;
    set contract_pairs_import;
run;

proc sql;
    create table package_doc_counts as
    select p.PackageID,p.BorrowerCompanyID,p.GVKEY,p.CIK,p.borrower_name,
           p.DealActiveDate,count(c.PackageID) as candidate_link_count,
           count(distinct c.acc_norm) as candidate_submission_count
    from linked as p left join contract_pairs as c on p.PackageID=c.PackageID
    group by p.PackageID,p.BorrowerCompanyID,p.GVKEY,p.CIK,p.borrower_name,p.DealActiveDate;
    select count(*) as linked_packages,
           sum(candidate_link_count>0) as packages_with_14day_ex10,
           sum(candidate_link_count=0) as packages_without_14day_ex10
    from package_doc_counts;
quit;

data pkgdoc_status;
    set package_doc_counts;
    length candidate_status $40;
    if candidate_link_count>0 then candidate_status='candidate EX10 found';
    else candidate_status='no candidate in prepared 0-14d frame';
    format DealActiveDate yymmdd10.;
run;

proc export data=pkgdoc_status
    outfile='data/package_document_candidate_status_rebuilt.csv' dbms=csv replace;
run;

proc import datafile='data/document_review_import_20261227/package_adjudication_reviewed.csv'
    out=review_import dbms=csv replace;
    getnames=yes;
    guessingrows=max;
run;

data review_pkg;
    set review_import;
    length outcome_class $48 outcome_supported 8 outcome_value 8;
    PackageID=input(strip(vvalue(package_id)),best32.);
    outcome_class=strip(decision_class);
    if outcome_class='fair_value_exclusion_supported' then do;
       outcome_supported=1;
       outcome_value=1;
    end;
    else if outcome_class in ('complete_definition_no_fair_value_exclusion',
       'fvo_election_restriction_only','generic_gaap_freeze_only',
       'other_covenant_exclusion_not_fair_value') then do;
       outcome_supported=1;
       outcome_value=0;
    end;
    else if outcome_class in ('uncertain_or_incomplete',
       'inapplicable_wrong_party_date_or_scope') then do;
       outcome_supported=0;
       outcome_value=.;
    end;
    else do;
       outcome_supported=-1;
       outcome_value=.;
    end;
    keep PackageID outcome_class outcome_supported outcome_value
         borrower_verified contract_date_verified operative_definition_complete;
run;

proc sort data=review_pkg;
    by PackageID;
run;

proc import datafile='data/document_review_import_20261227/document_adjudication_reviewed.csv'
    out=document_review_import dbms=csv replace;
    getnames=yes;
    guessingrows=max;
run;

data document_shared;
    set document_review_import;
    PackageID=input(strip(vvalue(package_id)),best32.);
    length borrower_key $40 dealdate_key $32 body_hash $64;
    borrower_key=strip(vvalue(borrower_company_id));
    dealdate_key=strip(vvalue(dealscan_date));
    body_hash=lowcase(strip(exhibit_content_sha256));
    doc_complete=(operative_definition_complete='yes');
    doc_operative=(agreement_status in
       ('operative_original','amendment_operating','operative_restated'));
    if borrower_match='yes' and contract_date_match='yes' and doc_operative
       and not missing(body_hash);
    keep PackageID borrower_key dealdate_key body_hash doc_complete;
run;

proc sql;
    create table shared_group_rows as
    select d.borrower_key,d.dealdate_key,d.body_hash,d.PackageID,
           max(d.doc_complete=1 and p.operative_definition_complete='yes')
                as complete_doc
    from document_shared as d
    inner join review_pkg as p on d.PackageID=p.PackageID
    where p.borrower_verified='yes' and p.contract_date_verified='yes'
    group by d.borrower_key,d.dealdate_key,d.body_hash,d.PackageID;

    create table shared_all_keys as
    select borrower_key,dealdate_key,body_hash,count(distinct PackageID) as member_n
    from shared_group_rows
    group by borrower_key,dealdate_key,body_hash
    having calculated member_n>1;

    create table shared_complete_keys as
    select borrower_key,dealdate_key,body_hash,count(distinct PackageID) as member_n
    from shared_group_rows
    where complete_doc=1
    group by borrower_key,dealdate_key,body_hash
    having calculated member_n>1;

    create table shared_all_pkg as
    select distinct d.PackageID,1 as shared_any
    from shared_group_rows as d
    inner join shared_all_keys as k
      on d.borrower_key=k.borrower_key and d.dealdate_key=k.dealdate_key
     and d.body_hash=k.body_hash;

    create table shared_complete_pkg as
    select distinct d.PackageID,1 as shared_complete
    from shared_group_rows as d
    inner join shared_complete_keys as k
      on d.borrower_key=k.borrower_key and d.dealdate_key=k.dealdate_key
     and d.body_hash=k.body_hash
    where d.complete_doc=1;

    select count(*) as operative_shared_keys,
           sum(member_n) as operative_key_memberships
    from shared_all_keys;
    select count(*) as operative_shared_package_ids
    from shared_all_pkg;
    select count(*) as complete_shared_keys,
           sum(member_n) as complete_key_memberships
    from shared_complete_keys;
    select count(*) as complete_shared_package_ids
    from shared_complete_pkg;
quit;

proc sql;
    create table review_counts as
    select count(*) as n_review,
           count(distinct PackageID) as n_unique,
           sum(outcome_supported=-1) as n_unmapped
    from review_pkg;
quit;

data _null_;
    set review_counts;
    if n_review ne 1238 or n_unique ne 1238 or n_unmapped ne 0 then do;
       put 'ERROR: Documentary package decisions do not match frozen candidate classes.';
       abort cancel;
    end;
run;

proc sql;
    create table model_frame_reviewed as
    select m.*,r.outcome_class,r.outcome_supported,
           r.outcome_value as reviewed_exclude,
           coalesce(a.shared_any,0) as shared_any,
           coalesce(c.shared_complete,0) as shared_complete,
           (not missing(r.outcome_class)) as candidate_doc
    from model_frame as m
    left join review_pkg as r on m.PackageID=r.PackageID
    left join shared_all_pkg as a on m.PackageID=a.PackageID
    left join shared_complete_pkg as c on m.PackageID=c.PackageID;
quit;

data model_frame;
    set model_frame_reviewed;
    exclude=reviewed_exclude;
    drop reviewed_exclude;
    base_controls_complete=(nmiss(revolver,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_covenant,
       dividend_paper0,collateral_paper0,debt_size)=0);
    baseline_full_cc=(outcome_supported=1 and base_controls_complete=1
       and not missing(fv_ratio));
    rating_available_paper0=rating_available;
    if missing(rating_available_paper0) and not rating_source_observed then
       rating_available_paper0=0;
run;

data _null_;
    set model_frame end=eof;
    retain n_candidates 0;
    n_candidates+candidate_doc;
    if eof and n_candidates ne 1238 then do;
       put 'ERROR: Candidate package merge does not reconcile to frozen frame.';
       abort cancel;
    end;
run;

proc means data=model_frame noprint;
    where baseline_full_cc=1;
    var fv_ratio;
    output out=median_primary(drop=_TYPE_ _FREQ_)
       median=median_primary n=n_primary;
run;
proc means data=model_frame noprint;
    where outcome_supported=1 and not missing(fv_ratio);
    var fv_ratio;
    output out=median_supported(drop=_TYPE_ _FREQ_)
       median=median_supported n=n_supported;
run;
proc means data=model_frame noprint;
    where candidate_doc=1 and not missing(fv_ratio);
    var fv_ratio;
    output out=median_candidate(drop=_TYPE_ _FREQ_)
       median=median_candidate n=n_candidate;
run;
proc means data=model_frame noprint;
    where not missing(fv_ratio);
    var fv_ratio;
    output out=median_linked(drop=_TYPE_ _FREQ_)
       median=median_linked n=n_linked;
run;
proc means data=model_frame noprint;
    where outcome_supported=1 and fv_den>0 and not missing(fv_ratio);
    var fv_ratio;
    output out=median_strict(drop=_TYPE_ _FREQ_)
       median=median_strict n=n_strict;
run;
proc means data=model_frame noprint;
    where baseline_full_cc=1 and not missing(fv_ratio_annual);
    var fv_ratio_annual;
    output out=median_fvannual(drop=_TYPE_ _FREQ_)
       median=median_fvannual n=n_fvannual;
run;

data median_values;
    merge median_primary median_supported median_candidate median_linked
       median_strict median_fvannual;
run;

proc print data=median_values noobs;
    var median_primary n_primary median_supported n_supported
        median_candidate n_candidate median_linked n_linked median_strict n_strict
        median_fvannual n_fvannual;
    format median_: 18.12;
run;

data model_frame;
    if _n_=1 then set median_values;
    set model_frame;
    if not missing(fv_ratio) then do;
       unrel_fv=(fv_ratio>median_primary);
       unrel_fv_precontrol=(fv_ratio>median_supported);
       unrel_fv_candidate=(fv_ratio>median_candidate);
       unrel_fv_allmedian=(fv_ratio>median_linked);
    end;
    else do;
       unrel_fv=.;
       unrel_fv_precontrol=.;
       unrel_fv_candidate=.;
       unrel_fv_allmedian=.;
    end;
    unrel_fv_strict=.;
    if fv_den>0 and not missing(fv_ratio) then
       unrel_fv_strict=(fv_ratio>median_strict);
    unrel_fv_annual=.;
    if not missing(fv_ratio_annual) and not missing(median_fvannual) then
       unrel_fv_annual=(fv_ratio_annual>median_fvannual);
    controls_complete_paper=(nmiss(revolver,unrel_fv,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_covenant,
       dividend_paper0,collateral_paper0,debt_size)=0);
    controls_complete_rating0=(nmiss(revolver,unrel_fv,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available_paper0,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_covenant,
       dividend_paper0,collateral_paper0,debt_size)=0);
    controls_complete_recorded=(nmiss(revolver,unrel_fv,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_recorded,
       dividend_restriction,collateral,debt_size)=0);
    controls_complete_strict=(nmiss(revolver,unrel_fv_strict,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_covenant,
       dividend_paper0,collateral_paper0,debt_size)=0);
    controls_strict_recorded=(nmiss(revolver,unrel_fv_strict,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_recorded,
       dividend_restriction,collateral,debt_size)=0);
    controls_efv_annual=(nmiss(revolver,unrel_fv,pp,hedge_industry,
       liquidity_covenant,eligible_fv_annual,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_covenant,
       dividend_paper0,collateral_paper0,debt_size)=0);
    controls_unrel_annual=(nmiss(revolver,unrel_fv_annual,pp,hedge_industry,
       liquidity_covenant,eligible_fv,debt_restrict,networth_covenant,
       earnings_covenant,size,leverage,roa,rating_available,lease,contingent,
       unrealized,syndicate_size,capex_restrict,inst_tranche,sweep_covenant,
       dividend_paper0,collateral_paper0,debt_size)=0);
    controls_complete=controls_complete_paper;
    format unrel_fv unrel_fv_precontrol unrel_fv_candidate unrel_fv_allmedian
       unrel_fv_strict unrel_fv_annual eligible_fv eligible_fv_annual
       leverage roa size lease unrealized fv_ratio fv_ratio_annual
       median_primary median_supported median_candidate median_linked
       median_strict median_fvannual 18.12;
run;

proc sql;
    select count(*) as candidate_package_exhibit_pairs,
           count(distinct PackageID) as candidate_packages,
           count(distinct acc_norm) as candidate_submissions
    from contract_pairs;
    select count(*) as candidate_packages,
           sum(m.fv_den>0) as positive_fv_denominator,
           sum(m.fv_zero_den=1) as observed_zero_zero,
           sum(m.fv_missing_zero=1) as all_fv_components_missing,
           sum(m.sweep_known=1) as sweep_source_observed,
           sum(m.collateral_recorded=1) as collateral_observed,
           sum(m.dividend_recorded=1) as dividend_observed,
           sum(m.controls_complete_paper=1) as paper_note_complete,
           sum(m.controls_complete_recorded=1) as observed_flag_complete,
           sum(m.controls_complete_strict=1) as strict_denominator_complete
    from model_frame as m
    inner join (select distinct PackageID from contract_pairs) as c
      on m.PackageID=c.PackageID;
    select year(DealActiveDate) as year,count(distinct PackageID) as packages,
           sum(affected) as broad_affected,sum(affected_core) as narrow_affected,
           sum(not missing(eligible_fv)) as eligible_fv_available,
           sum(not missing(lease)) as lease_available,
           sum(not missing(unrealized)) as cgl_available,
           sum(rating_available) as rating_available
    from model_frame group by calculated year;
    select count(*) as linked_packages,sum(affected) as broad_affected,
           sum(affected_core) as narrow_affected,
           sum(q_recent) as recent_usd_quarter,sum(a_recent) as recent_usd_annual,
           sum(not missing(eligible_fv)) as eligible_fv_available,
           sum(mrc_count=5) as five_lease_fields,
           sum(not missing(unrealized)) as cgl_available,
           sum(rating_available) as rating_available
    from model_frame;
    select count(*) as document_candidate_packages,
           sum(m.affected) as broad_affected,
           sum(m.affected_core) as narrow_affected,
           sum(m.q_recent) as valid_latest_quarter,
           sum(m.q_conflict) as latest_quarter_conflict,
           sum(not m.q_recent and m.a_recent) as annual_fallback_available,
           sum(m.controls_complete) as all_model_inputs_supported,
           sum(m.controls_complete and m.affected=1) as affected_inputs_supported,
           sum(m.q_recent and not missing(m.RDQ) and m.RDQ<m.DealActiveDate)
                as report_date_precedes_contract,
           sum(m.q_recent and (missing(m.RDQ) or m.RDQ>=m.DealActiveDate))
                as release_date_not_precontract
    from model_frame as m
    inner join (select distinct PackageID from contract_pairs) as c
      on m.PackageID=c.PackageID;
quit;

/* Aggregate-only pre-fit accounting for sealed outcomes, sample support,
   median sensitivity, and original-day lender/amount inputs. */
proc sql;
    select outcome_class,count(*) as packages,
           sum(outcome_supported=1) as determinate,
           sum(outcome_value=1) as positive
    from review_pkg
    group by outcome_class;

    select count(*) as candidate_packages_support,
           sum(candidate_doc=1) as candidate_packages,
           sum(outcome_supported=1) as determinate_candidates,
           sum(exclude=1) as positive_candidates,
           sum(outcome_supported=1 and affected=1) as affected_supported,
           sum(outcome_supported=1 and affected=1 and exclude=1)
                as affected_positive,
           sum(outcome_supported=1 and controls_complete_paper=1)
                as main_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_complete_paper=1)
                as affected_full_cc,
           sum(outcome_supported=1 and shared_complete=1
                and controls_complete_paper=1) as shared_complete_full_cc,
           sum(outcome_supported=1 and affected=1 and shared_complete=1
                and controls_complete_paper=1) as shared_complete_affected,
           sum(outcome_supported=1 and shared_any=1
                and controls_complete_paper=1) as shared_any_full_cc,
           sum(outcome_supported=1 and affected=1 and shared_any=1
                and controls_complete_paper=1) as shared_any_affected,
           sum(outcome_supported=1 and controls_complete_rating0=1)
                as rating0_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_complete_rating0=1)
                as rating0_affected,
           sum(outcome_supported=1 and controls_complete_recorded=1)
                as recorded_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_complete_recorded=1)
                as recorded_affected,
           sum(outcome_supported=1 and controls_complete_strict=1)
                as strict_fv_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_complete_strict=1)
                as strict_fv_affected,
           sum(outcome_supported=1 and controls_strict_recorded=1)
                as strict_recorded_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_strict_recorded=1)
                as strict_recorded_affected,
           sum(outcome_supported=1 and controls_efv_annual=1)
                as efv_annual_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_efv_annual=1)
                as efv_annual_affected,
           sum(outcome_supported=1 and controls_unrel_annual=1)
                as unrel_annual_full_cc,
           sum(outcome_supported=1 and affected=1 and controls_unrel_annual=1)
                as unrel_annual_affected,
           sum(outcome_supported=1 and controls_complete_paper=1
                and cont_all_fields_missing=1) as no_cont_fields_full_cc,
           sum(outcome_supported=1 and not rating_source_observed)
                as no_rating_source
    from model_frame
    where candidate_doc=1;

    select sum(baseline_full_cc=1) as primary_median_n,
           sum(baseline_full_cc=1 and fv_ratio=median_primary)
                as primary_median_ties,
           sum(baseline_full_cc=1 and fv_ratio=median_supported)
                as supported_median_ties,
           sum(baseline_full_cc=1 and fv_ratio=median_candidate)
                as candidate_median_ties,
           sum(baseline_full_cc=1 and fv_ratio=median_linked)
                as linked_median_ties,
           sum(baseline_full_cc=1 and unrel_fv ne unrel_fv_precontrol)
                as switches_supported_median,
           sum(baseline_full_cc=1 and unrel_fv ne unrel_fv_candidate)
                as switches_candidate_median,
           sum(baseline_full_cc=1 and unrel_fv ne unrel_fv_allmedian)
                as switches_linked_median,
           sum(baseline_full_cc=1 and fv_den>0
                and unrel_fv ne unrel_fv_strict)
                as switches_strict_positive,
           sum(baseline_full_cc=1 and not missing(fv_ratio_annual)
                and fv_ratio_annual=median_fvannual)
                as annual_only_ties,
           sum(baseline_full_cc=1 and not missing(fv_ratio_annual)
                and unrel_fv ne unrel_fv_annual)
                as switches_annual_only
    from model_frame;

    select sum(candidate_doc=1 and facility_count>0) as cand_pkg_fac,
           sum(case when candidate_doc=1 then facility_count else 0 end)
                as candidate_orig_day_facilities,
           sum(candidate_doc=1 and original_day_bad_amount_count=0
                and original_day_positive_count=facility_count)
                as candidate_complete_face,
           sum(candidate_doc=1 and not missing(debt_size_dealamount))
                as dealamount_sensitivity_available,
           sum(candidate_doc=1 and not missing(lender_count))
                as candidate_lender_ids,
           sum(candidate_doc=1 and not missing(lender_count)
                and lender_role_missing_count=0)
                as candidate_roles_complete,
           sum(candidate_doc=1 and not missing(syndicate_size_participants))
                as candidate_participant_counts,
           sum(case when candidate_doc=1 then lender_count else 0 end)
                as candidate_lender_count_sum,
           sum(candidate_doc=1 and fv_den>0) as positive_fv_denominator,
           sum(candidate_doc=1 and fv_zero_den=1) as observed_zero_zero,
           sum(candidate_doc=1 and fv_missing_zero=1) as all_fv_missing_zero,
           sum(candidate_doc=1 and missing(fv_ratio)) as fv_ratio_missing,
           sum(candidate_doc=1 and not missing(eligible_fv_annual))
                as annual_eligible_available,
           sum(candidate_doc=1 and not missing(fv_ratio_annual))
                as annual_fv_ratio_available,
           sum(candidate_doc=1 and cont_all_fields_missing=1)
                as no_cont_fields_candidates,
           sum(candidate_doc=1 and q_conflict=1) as latest_q_conflict,
           sum(candidate_doc=1 and q_recent=1) as prior_q_available,
           sum(candidate_doc=1 and not q_recent and a_recent)
                as annual_fallback_available
    from model_frame;

    create table cand_lpair as
    select l.PackageID,l.CompanyID,max(missing(l.lender_role)) as role_missing
    from lender0 as l
    inner join (select distinct PackageID from contract_pairs) as c
      on l.PackageID=c.PackageID
    group by l.PackageID,l.CompanyID;
    select count(*) as candidate_pkg_lender_pairs,
           sum(role_missing) as candidate_unknown_roles
    from cand_lpair;

    select min(q_gap) as min_quarter_gap,max(q_gap) as max_quarter_gap,
           min(a_gap) as min_annual_gap,max(a_gap) as max_annual_gap,
           min(r_gap) as min_rating_gap,max(r_gap) as max_rating_gap
    from model_frame
    where baseline_full_cc=1;
quit;

proc export data=contract_pairs
    outfile='data/contract_pairs_rebuilt.csv' dbms=csv replace;
run;
proc export data=model_frame
    outfile='data/model_frame_reviewed.csv' dbms=csv replace;
run;

data out.loan_sample;
    set model_frame;
    label exclude='Fair value estimates excluded from financial covenant definitions'
          revolver='Revolving credit facility'
          unrel_fv='Unreliable fair value estimates'
          pp='Performance pricing provision'
          hedge_industry='Fama-French hedge industry'
          liquidity_covenant='Liquidity covenant'
          eligible_fv='Eligible fair value instruments to total assets'
          eligible_fv_annual='Annual only eligible fair value instruments'
          unrel_fv_annual='Annual only unreliable fair value estimates'
          debt_restrict='Debt restriction covenant'
          networth_covenant='Net worth covenant'
          earnings_covenant='Earnings covenant'
          size='Total assets in USD billions'
          size_log='Log total assets in USD billions'
          leverage='Total debt to total assets'
          roa='Income before extraordinary items to total assets'
          rating_available='S and P rating available'
          lease='Discounted lease payments to total assets'
          contingent='Contingent liabilities'
          unrealized='Absolute unrealized gain or loss to total assets'
          syndicate_size='Log of one plus syndicate lenders'
          capex_restrict='Capital expenditure restriction'
          inst_tranche='Institutional term loan B or higher'
          sweep_covenant='Sweep covenant'
          dividend_restriction='Dividend restriction'
          collateral='Secured facility'
          debt_size='Log debt size';
run;

