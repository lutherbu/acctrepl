options errorabend nodate nonumber nocenter linesize=180;

%let file1=%sysget(ACCTREPL_INPUT_1);
%let file2=%sysget(ACCTREPL_INPUT_2);
%let file3=%sysget(ACCTREPL_INPUT_3);
%let file5=%sysget(ACCTREPL_INPUT_5);
%let file6=%sysget(ACCTREPL_INPUT_6);
%let file7=%sysget(ACCTREPL_INPUT_7);
%let file8=%sysget(ACCTREPL_INPUT_8);
libname funda "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file1)))" access=readonly;
libname cust "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file2)))" access=readonly;
libname seg "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file3)))" access=readonly;
libname ccm "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file5)))" access=readonly;
libname crsp "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file6)))" access=readonly;
libname fx "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file7)))" access=readonly;
libname secm "%sysfunc(prxchange(s#[^/]+$##,1,%superq(file8)))" access=readonly;
libname out "data";

/* Annual statement history supports the exact lag and first-observed age. */
data f0;
 set funda.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd ib at ceq seq sale prcc_f csho sich oibdp hiid iid
   where=(indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD' and fyear between 1950 and 2006));
run;
proc sort data=f0; by gvkey datadate; run;
proc sql;
 create table fdup as
 select gvkey,datadate,count(*) as n
 from f0 group by gvkey,datadate having calculated n>1;
 select count(*) into :ndup trimmed from fdup;
 select count(*) as annual_history_rows,min(year(datadate)) as first_date_year,max(year(datadate)) as last_date_year,
        min(fyear) as first_fyear,max(fyear) as last_fyear
 from f0;
 select curcd,count(*) as n from f0 where fyear between 1976 and 2006 group by curcd;
quit;
%macro checkfdup;
 %if &ndup>0 %then %do;
  %put ERROR: Duplicate COMP.FUNDA GVKEY by DATADATE keys.;
  %abort cancel;
 %end;
%mend;
%checkfdup;
proc sql;
 create table firstyr as select gvkey,min(fyear) as firstfy from f0 group by gvkey;
 create table annual as
 select a.gvkey,a.datadate,a.fyear,a.curcd,a.ib,a.at,a.ceq,a.seq,a.sale,a.prcc_f,a.csho,a.sich,a.oibdp,a.hiid,a.iid,
        p.datadate as prior_date,p.curcd as prior_curcd,p.at as at0,p.ceq as ceq0,p.seq as seq0,p.sale as sale0,
        y.firstfy,(a.fyear-y.firstfy+1) as age
 from f0 as a
 left join f0 as p on a.gvkey=p.gvkey and p.datadate=intnx('month',a.datadate,-12,'same') and p.fyear=a.fyear-1
 left join firstyr as y on a.gvkey=y.gvkey
 where a.fyear between 1977 and 2006;
quit;

/* Every reported company-customer row contributes to CC; missing sales stay missing. */
proc sql;
 select ctype,count(*) as rows,count(salecs) as nonmissing_sales,sum(salecs>0) as positive_sales
 from cust.wrds_seg_customer
 where srcdate between '01JAN1977'd and '31DEC2007'd
 group by ctype order by ctype;
 create table cc as
 select a.gvkey,a.srcdate as datadate format=date9.,count(*) as nrel,
        sum(case when missing(a.salecs) then 1 else 0 end) as nmiss,
        sum(case when not missing(a.salecs) and a.salecs<0 then 1 else 0 end) as nneg,
        sum(case when missing(a.cid) then 1 else 0 end) as nmissid,
        count(distinct a.cid) as nuniqid,
        sum(case when missing(a.cnms) then 1 else 0 end) as nmissnm,
        sum(a.salecs) as custtot,sum(a.salecs*a.salecs) as custsq
 from cust.wrds_seg_customer as a
 where a.ctype='COMPANY' and a.srcdate between '01JAN1977'd and '31DEC2007'd
 group by a.gvkey,a.srcdate;
 create table ccdup as
 select a.gvkey,a.srcdate,a.cid,count(*) as n
 from cust.wrds_seg_customer as a
 where a.ctype='COMPANY' and a.srcdate between '01JAN1977'd and '31DEC2007'd and not missing(a.cid)
 group by a.gvkey,a.srcdate,a.cid having calculated n>1;
 select count(*) as duplicate_customer_keys from ccdup;
 create table cnamerep as
 select a.gvkey,a.srcdate,upcase(strip(a.cnms)) as nm,count(*) as n,count(distinct a.salecs) as nval
 from cust.wrds_seg_customer as a
 where a.ctype='COMPANY' and a.srcdate between '01JAN1977'd and '31DEC2007'd and not missing(a.cnms)
 group by a.gvkey,a.srcdate,calculated nm having calculated n>1;
 create table nameagg as
 select gvkey,srcdate,count(*) as nrep,sum(n) as nreprows,sum(nval=1) as nrep_same
 from cnamerep group by gvkey,srcdate;
 create table cnamevdup as
 select a.gvkey,a.srcdate,upcase(strip(a.cnms)) as nm,a.salecs,count(*) as n
 from cust.wrds_seg_customer as a
 where a.ctype='COMPANY' and a.srcdate between '01JAN1977'd and '31DEC2007'd
   and not missing(a.cnms) and not missing(a.salecs)
 group by a.gvkey,a.srcdate,calculated nm,a.salecs having calculated n>1;
 create table namevalagg as
 select gvkey,srcdate,sum(n-1) as nvaldup,sum((n-1)*salecs) as drop_sales,
        sum((n-1)*salecs*salecs) as drop_sq
 from cnamevdup group by gvkey,srcdate;
 select count(*) as repeated_customer_name_groups,sum(n) as rows_in_repeated_name_groups,
        sum(nval=1) as repeat_nm_same_sales
 from cnamerep;
 select count(*) as repeated_name_value_groups,sum(n-1) as excess_rows,
        sum((n-1)*salecs) as excess_customer_sales,sum((n-1)*salecs*salecs) as excess_squared_sales
 from cnamevdup;
quit;

/* Current reporting-vintage business and operating segment counts use distinct SIDs. */
proc sql;
 create table bus as
 select a.gvkey,a.datadate,count(distinct a.sid) as bus_n
 from seg.wrds_segmerged as a
 where a.stype='BUSSEG' and a.datadate=a.srcdate and a.datadate between '01JAN1977'd and '31DEC2006'd
 group by a.gvkey,a.datadate;
 create table opseg as
 select a.gvkey,a.datadate,count(distinct a.sid) as op_n
 from seg.wrds_segmerged as a
 where a.stype='OPSEG' and a.datadate=a.srcdate and a.datadate between '01JAN1977'd and '31DEC2006'd
 group by a.gvkey,a.datadate;
quit;

/* Resolve annual PRCC_F to contemporaneous issue-level COMP.SECM currency. */
proc sql;
 create table pmatch as
 select a.gvkey,a.datadate,
        count(m.prccm) as nprice,
        sum(case when not missing(a.hiid) and not missing(m.iid) and a.hiid=m.iid then 1 else 0 end) as nhist,
        count(distinct case when not missing(a.hiid) and not missing(m.iid) and a.hiid=m.iid then m.curcdm end) as nhcur,
        min(case when not missing(a.hiid) and not missing(m.iid) and a.hiid=m.iid then m.curcdm end) as hcur,
        sum(case when not missing(a.iid) and not missing(m.iid) and a.iid=m.iid then 1 else 0 end) as niid,
        count(distinct case when not missing(a.iid) and not missing(m.iid) and a.iid=m.iid then m.curcdm end) as nicur,
        min(case when not missing(a.iid) and not missing(m.iid) and a.iid=m.iid then m.curcdm end) as icur
 from annual as a
 left join secm.secm as m
   on a.gvkey=m.gvkey and a.datadate=m.datadate and m.prccm>0 and abs(a.prcc_f-m.prccm)<0.00001
 group by a.gvkey,a.datadate;
 create table curtmp as
 select a.gvkey,a.datadate,p.nprice,p.nhist,p.nhcur,p.hcur,p.niid,p.nicur,p.icur,
        (p.nhist>0 and p.nhcur>1) as histconf,
        (p.nhist=0 and p.niid>0 and p.nicur>1) as iidconf
 from annual as a left join pmatch as p on a.gvkey=p.gvkey and a.datadate=p.datadate;
 create table cadkeys as select gvkey,datadate from curtmp where
   (nhist>0 and nhcur=1 and hcur='CAD') or (nhist=0 and niid>0 and nicur=1 and icur='CAD');
 create table fxdate as
 select a.gvkey,a.datadate,max(b.date) as fxdate format=date9.
 from cadkeys as a left join fx.fx_daily(keep=date dexcaus) as b
   on b.dexcaus>0 and b.date between intnx('month',a.datadate,0,'beginning') and a.datadate
 group by a.gvkey,a.datadate;
 create table fxmatch as
 select a.gvkey,a.datadate,a.fxdate,b.dexcaus
 from fxdate as a left join fx.fx_daily(keep=date dexcaus) as b on a.fxdate=b.date;
quit;
proc sort data=annual; by gvkey datadate; run;
proc sort data=curtmp; by gvkey datadate; run;
data pcurr;
 merge annual(in=a) curtmp;
 by gvkey datadate;
 length pricecur $3 curroute $10;
 if a;
 if nhist>0 and nhcur=1 then do; pricecur=hcur; curroute='HIID'; end;
 else if nhist=0 and niid>0 and nicur=1 then do; pricecur=icur; curroute='IID'; end;
 else do; call missing(pricecur); curroute='UNRESOLVED'; end;
run;
proc sql;
 create table market as
 select a.*,x.fxdate,x.dexcaus,
        case when a.pricecur='USD' then a.prcc_f*a.csho
             when a.pricecur='CAD' and x.dexcaus>0 then (a.prcc_f*a.csho)/x.dexcaus else . end as mve,
        case when a.pricecur='USD' then 1 when a.pricecur='CAD' and x.dexcaus>0 then 1 else 0 end as mveok
 from pcurr as a left join fxmatch as x on a.gvkey=x.gvkey and a.datadate=x.datadate;
quit;

/* Supplier SIC uses SICH first, then one unique dated CRSP SIC2. */
proc sql;
 create table crsic as
 select a.gvkey,a.datadate,
        count(distinct case when n.siccd between 100 and 9999 then floor(n.siccd/100) end) as ncrsic,
        min(case when n.siccd between 100 and 9999 then floor(n.siccd/100) end) as crsic2
 from annual as a
 left join ccm.ccmxpf_linktable(keep=gvkey lpermno linktype linkprim linkdt linkenddt) as l
   on a.gvkey=l.gvkey and l.linktype in ('LC','LU') and l.linkprim in ('P','C') and l.lpermno>0
  and (missing(l.linkdt) or l.linkdt<=a.datadate)
  and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
 left join crsp.msenames(keep=permno namedt nameendt siccd) as n
   on n.permno=l.lpermno and n.namedt<=a.datadate and (missing(n.nameendt) or n.nameendt>=a.datadate)
 group by a.gvkey,a.datadate;
quit;

proc sql;
 create table base as
 select a.*,c.nrel,c.nmiss,c.nneg,c.nmissid,c.nuniqid,c.nmissnm,c.custtot,c.custsq,
        x.nrep,x.nreprows,x.nrep_same,y.nvaldup,y.drop_sales,y.drop_sq,
        b.bus_n,o.op_n,m.nprice,m.nhist,m.nhcur,m.hcur,m.niid,m.nicur,m.icur,m.pricecur,m.curroute,
        m.histconf,m.iidconf,m.fxdate,m.dexcaus,m.mve,m.mveok,s.ncrsic,s.crsic2,
        case when a.sich between 100 and 9999 then floor(a.sich/100) else . end as sich2,
        case when a.sich between 100 and 9999 then floor(a.sich/100)
             when s.ncrsic=1 then s.crsic2 else . end as sic2,
        case when not missing(c.nrel) and c.nrel>0 and c.nmiss=0 and a.sale>0 then 1 else 0 end as ccok,
        case when not missing(a.ib) and a.at0>0 and a.seq0>0 and a.sale0>0
                    and not missing(a.curcd) and a.curcd=a.prior_curcd and a.sale>0
                    and not missing(a.seq) and a.seq>=0 and not missing(a.oibdp) and a.oibdp>=0
                    and not missing(a.age) and a.age>0 then 1 else 0 end as finok,
        case when not missing(a.ib) and a.at0>0 and a.ceq0>0 and a.sale0>0
                    and not missing(a.curcd) and a.curcd=a.prior_curcd and a.sale>0
                    and not missing(a.ceq) and a.ceq>=0 and not missing(a.oibdp) and a.oibdp>=0
                    and not missing(a.age) and a.age>0 then 1 else 0 end as finok_ceq,
        case when not missing(m.pricecur) and m.pricecur in ('USD','CAD') and m.mveok=1 and m.mve>0 then 1 else 0 end as marketok,
        case when (a.sich between 100 and 9999) or s.ncrsic=1 then 1 else 0 end as sicavailable,
        case when b.bus_n>0 then 1 else 0 end as busavailable,
        case when o.op_n>0 then 1 else 0 end as opavailable
 from annual as a
 left join cc as c on a.gvkey=c.gvkey and a.datadate=c.datadate
 left join nameagg as x on a.gvkey=x.gvkey and a.datadate=x.srcdate
 left join namevalagg as y on a.gvkey=y.gvkey and a.datadate=y.srcdate
 left join bus as b on a.gvkey=b.gvkey and a.datadate=b.datadate
 left join opseg as o on a.gvkey=o.gvkey and a.datadate=o.datadate
 left join market as m on a.gvkey=m.gvkey and a.datadate=m.datadate
 left join crsic as s on a.gvkey=s.gvkey and a.datadate=s.datadate;
quit;
data base;
 set base;
 if ccok=1 then cc=custsq/(sale*sale); else cc=.;
 if ccok=1 then do;
  cc_dedup=(custsq-coalesce(drop_sq,0))/(sale*sale);
  custtot_dedup=custtot-coalesce(drop_sales,0);
 end;
 else call missing(cc_dedup,custtot_dedup);
 if finok=1 then do;
  roa=ib/at0; roe=ib/seq0; flev=at0/seq0; sg=(sale/sale0)-1; lnage=log(age);
 end;
 else call missing(roa,roe,flev,sg,lnage);
 if finok_ceq=1 then do;
  roe_ceq=ib/ceq0; flev_ceq=at0/ceq0;
 end;
 else call missing(roe_ceq,flev_ceq);
 if marketok=1 then lnmv=log(mve); else lnmv=.;
 if bus_n>0 then conglo=(bus_n>=2); else conglo=.;
 if bus_n>0 then conglo_op=(bus_n>=2); else if op_n>0 then conglo_op=(op_n>=2); else conglo_op=.;
 if missing(sic2) or sic2<1 or sic2>99 then sicok=0;
 else if sic2>=60 and sic2<=69 then sicok=0;
 else sicok=1;
 if missing(sich2) or sich2<1 or sich2>99 or (sich2>=60 and sich2<=69) then sichok=0;
 else sichok=1;
 mainok=(ccok and finok and marketok and sicok and busavailable);
 ceqfit=(ccok and finok_ceq and marketok and sicok and busavailable);
 commonfit=(mainok and ceqfit);
 opok=(ccok and finok and marketok and sicok and (busavailable or opavailable));
 sichfit=(mainok and sichok);
 nonegfit=(mainok and nneg=0);
 salesokfit=(mainok and nneg=0 and custtot<=sale);
 dedupfit=(mainok and not missing(cc_dedup));
 if busavailable and bus_n>=2 then conglo=1;
 if busavailable and bus_n=1 then conglo=0;
 if not missing(cc) and cc>1 then ccgt1=1; else ccgt1=0;
 if not missing(custtot) and sale>0 and custtot>sale then totgt=1; else totgt=0;
 if not missing(curcd) and not missing(pricecur) and curcd ne pricecur then curmismatch=1; else curmismatch=0;
 if pricecur='CAD' and dexcaus>0 then cadfx=1; else cadfx=0;
 if pricecur='CAD' and fxdate=datadate then cadexact=1; else cadexact=0;
run;

/* Rank CC inside each specification's eligible annual cross-section. */
proc sort data=base(where=(mainok=1)) out=mainrank; by fyear; run;
proc rank data=mainrank out=mainrank groups=10; by fyear; var cc; ranks rank_main; run;
data mainrank; set mainrank; rank_main=rank_main/9; keep gvkey datadate rank_main; run;
proc sort data=base(where=(sichfit=1)) out=sichrank; by fyear; run;
proc rank data=sichrank out=sichrank groups=10; by fyear; var cc; ranks rank_sich; run;
data sichrank; set sichrank; rank_sich=rank_sich/9; keep gvkey datadate rank_sich; run;
proc sort data=base(where=(opok=1)) out=oprank; by fyear; run;
proc rank data=oprank out=oprank groups=10; by fyear; var cc; ranks rank_op; run;
data oprank; set oprank; rank_op=rank_op/9; keep gvkey datadate rank_op; run;
proc sort data=base(where=(nonegfit=1)) out=negrank; by fyear; run;
proc rank data=negrank out=negrank groups=10; by fyear; var cc; ranks rank_noneg; run;
data negrank; set negrank; rank_noneg=rank_noneg/9; keep gvkey datadate rank_noneg; run;
proc sort data=base(where=(salesokfit=1)) out=salesrank; by fyear; run;
proc rank data=salesrank out=salesrank groups=10; by fyear; var cc; ranks rank_salesok; run;
data salesrank; set salesrank; rank_salesok=rank_salesok/9; keep gvkey datadate rank_salesok; run;
proc sort data=base(where=(commonfit=1)) out=commonrank; by fyear; run;
proc rank data=commonrank out=commonrank groups=10; by fyear; var cc; ranks rank_common; run;
data commonrank; set commonrank; rank_common=rank_common/9; keep gvkey datadate rank_common; run;
proc sort data=base(where=(dedupfit=1)) out=deduprank; by fyear; run;
proc rank data=deduprank out=deduprank groups=10; by fyear; var cc_dedup; ranks rank_dedup; run;
data deduprank; set deduprank; rank_dedup=rank_dedup/9; keep gvkey datadate rank_dedup; run;
proc sql;
 create table final as
 select a.*,m.rank_main,s.rank_sich,o.rank_op,n.rank_noneg,v.rank_salesok,c.rank_common,d.rank_dedup
 from base as a
 left join mainrank as m on a.gvkey=m.gvkey and a.datadate=m.datadate
 left join sichrank as s on a.gvkey=s.gvkey and a.datadate=s.datadate
 left join oprank as o on a.gvkey=o.gvkey and a.datadate=o.datadate
 left join negrank as n on a.gvkey=n.gvkey and a.datadate=n.datadate
 left join salesrank as v on a.gvkey=v.gvkey and a.datadate=v.datadate
 left join commonrank as c on a.gvkey=c.gvkey and a.datadate=c.datadate
 left join deduprank as d on a.gvkey=d.gvkey and a.datadate=d.datadate
 where a.mainok=1 or a.opok=1 or a.ceqfit=1;
 create table finaldup as
 select gvkey,fyear,count(*) as n from final group by gvkey,fyear having calculated n>1;
 select count(*) into :nfinaldup trimmed from finaldup;
 select fyear,count(*) as all_annual_rows,
        sum(ccok) as company_cc_complete,sum(finok) as financial_complete,sum(marketok) as market_value_complete,
        sum(sicok) as dated_sic_nonfinancial,sum(busavailable) as busseg_available,
        sum(mainok) as main_eligible,sum(ceqfit) as ceq_definition_eligible,
        sum(commonfit) as common_eq_eligible,sum(dedupfit) as dedup_eligible,
        sum(salesokfit) as sales_consistent_eligible,sum(sichfit) as sich_only_eligible,
        sum(opok) as opseg_fallback_eligible,sum(nonegfit) as noneg_elig
 from base group by fyear order by fyear;
 select count(*) as final_rows,count(distinct gvkey||put(fyear,4.)) as firm_years,
        sum(mainok) as main_rows,sum(ceqfit) as ceq_definition_rows,
        sum(commonfit) as common_equity_definition_rows,sum(dedupfit) as dedup_rows,
        sum(salesokfit) as customer_sales_consistent_rows,
        sum(sichfit) as sich_only_rows,sum(opok) as opseg_fallback_rows,
        sum(nonegfit) as no_negative_customer_sales_rows,
        sum(nneg>0) as neg_customer_sales_dates,sum(totgt) as custtot_gt_sale,
        sum(ccgt1) as cc_over_one,sum(nmissid>0) as dates_missing_customer_id,sum(nmissnm>0) as dates_missing_customer_name,
        sum(mainok and nneg>0) as main_negative_sales_dates,
        sum(mainok and totgt) as main_total_gt_sale,
        sum(mainok and ccgt1) as main_cc_over_one,
        sum(salesokfit and ccgt1) as salesok_cc_over_one,
        max(case when mainok=1 then cc else . end) as main_max_cc,
        max(case when salesokfit=1 then cc else . end) as salesok_max_cc,
        sum(mainok and nrep>0) as main_repeat_nm,
        sum(mainok and nrep_same>0) as main_repeat_nm_same,
        sum(mainok and nvaldup>0) as main_repeat_name_value
 from base;
 select fyear,count(*) as n,sum(nneg>0) as neg_sales_dates,sum(totgt) as total_gt_supplier,
        sum(ccgt1) as cc_over_one,sum(curmismatch) as price_account_currency_mismatch,
        sum(curroute='HIID') as hiid_currency,sum(curroute='IID') as iid_fallback_currency,
        sum(curroute='UNRESOLVED') as unresolved_currency,sum(histconf) as conflicting_hiid_currency,
        sum(iidconf) as conflicting_iid_currency,sum(pricecur='CAD') as cad_prices,
        sum(pricecur='CAD' and cadfx=1) as cad_fx_available,sum(pricecur='CAD' and cadexact=1) as cad_fx_exact_date
 from base group by fyear order by fyear;
 select curroute,pricecur,count(*) as n from base group by curroute,pricecur order by curroute,pricecur;
 select count(*) as matches,sum(nprice>0) as exact_price_candidates,sum(nhist>0) as hiid_candidates,
        sum(nhist=0 and niid>0) as iid_fallback_candidates,sum(histconf) as hiid_conflicts,
        sum(iidconf) as iid_conflicts from base;
 select count(*) as missing_fx from base where pricecur='CAD' and missing(dexcaus);
 select count(*) into :nfinal trimmed from final;
quit;
%macro checkfinaldup;
 %if &nfinaldup>0 %then %do;
  %put ERROR: Final supplier GVKEY by FYEAR key is not unique.;
  %abort cancel;
 %end;
%mend;
%checkfinaldup;

/* Final units and ranges are diagnostics; no winsorization is applied. */
proc means data=base n mean std p5 p25 p50 p75 p95 min max;
 var cc roa roe lnmv lnage sg conglo flev;
 where mainok=1;
 title 'Main estimation input distributions';
run;
proc freq data=base;
 where mainok=1;
 tables curcd*pricecur / missing;
 title 'Main-sample reporting and security currency';
run;
proc freq data=base;
 tables mainok sichfit opok nonegfit pricecur curroute / missing;
 title 'Aggregate construction eligibility and price currency';
run;

data out.supplier_firm_years;
 set final;
 keep gvkey fyear datadate roa roe roe_ceq cc rank_main rank_sich rank_op rank_noneg rank_salesok rank_common lnmv lnage sg conglo conglo_op flev flev_ceq sic2
      mainok ceqfit commonfit salesokfit sichfit opok nonegfit nrel nneg custtot sale curcd pricecur curroute mve dexcaus fxdate bus_n op_n sich2
      seq ceq seq0 ceq0 roe_ceq flev_ceq nrep nreprows nrep_same nvaldup drop_sales drop_sq cc_dedup custtot_dedup dedupfit rank_dedup;
 label gvkey='Compustat supplier identifier' fyear='Fiscal year'
       roa='Income before extraordinary items / beginning total assets'
       roe='Income before extraordinary items / beginning book equity'
       cc='Customer-base concentration' rank_main='Annual CC decile rank, scaled 0 to 1'
       rank_sich='Annual CC decile rank within SICH-only sample'
       rank_op='Annual CC decile rank within OPSEG-fallback sample'
       rank_noneg='Annual CC decile rank excluding negative customer sales'
       lnmv='Natural log of market equity, USD millions'
       lnage='Natural log of Compustat tenure proxy'
       sg='Annual sales growth' conglo='At least two business segments'
       conglo_op='BUSSEG, with OPSEG fallback where BUSSEG unavailable'
       flev='Beginning total assets / beginning book equity';
run;
