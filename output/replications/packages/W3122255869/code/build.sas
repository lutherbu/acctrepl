options errorabend nocenter nodate nonumber;
ods graphics off;

%let acctroot=%sysget(ACCTREPL_SAS_ROOT);
libname exec "%sysget(ACCTREPL_SAS_ROOT)/comp/execcomp" access=readonly;
libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;

%let d0='01JAN1988'd;
%let d1='31DEC2016'd;

/* Read the annual domestic industrial consolidated standardized source. */
data work.funda_raw;
    set comp.funda(keep=gvkey datadate fyear sich at sale dltt dlc ib seq ceq prcc_f
        csho mkvalt aqc dv dvc dcvt dcpstk pstk pstkrv oancf rect ppegt curcd curncd
        indfmt datafmt popsrc consol
        where=(datadate >= &d0 and datadate <= &d1 and indfmt='INDL'
            and datafmt='STD' and popsrc='D' and consol='C'));
    if upcase(strip(curcd))='USD';
run;

proc sql;
    create table work.funda_duplicate_dates as
    select gvkey, fyear, datadate, count(*) as n
    from work.funda_raw
    group by gvkey, fyear, datadate
    having calculated n > 1;
    create table work.funda_raw_clean as
    select f.* from work.funda_raw as f
    where not exists (select * from work.funda_duplicate_dates as d
      where d.gvkey=f.gvkey and d.fyear=f.fyear and d.datadate=f.datadate);
    select count(*) as duplicate_gvkey_fyear_dates,
           sum(n) as rows_at_ambiguous_dates
    from work.funda_duplicate_dates;
    select count(*) as unambiguous_compustat_rows from work.funda_raw_clean;
quit;

proc sort data=work.funda_raw_clean out=work.funda_sort;
    by gvkey fyear descending datadate;
run;
data work.funda;
    set work.funda_sort;
    by gvkey fyear descending datadate;
    if first.fyear;
    sic3=floor(sich/10);
    if not missing(mkvalt) and mkvalt>0 then mve=mkvalt;
    else if not missing(prcc_f) and not missing(csho) and csho>0 then mve=abs(prcc_f)*csho;
    else mve=.;
    if not missing(ceq) and ceq>0 then bookeq=ceq;
    else if not missing(seq) and not missing(pstk) and seq-pstk>0 then bookeq=seq-pstk;
    else bookeq=.;
    if not missing(mve) and mve>0 then size=log(mve); else size=.;
    if not missing(mve) and mve>0 and not missing(bookeq) and bookeq>0 then mb=mve/bookeq; else mb=.;
    if not missing(at) and at>0 and not missing(dltt) then lev=dltt/at; else lev=.;
    if not missing(mve) and mve>0 and not missing(dltt) and not missing(dlc) then debt_mve=(dltt+dlc)/mve;
    else debt_mve=.;
    if not missing(dvc) and not missing(mve) and mve>0 then div_yield=dvc/mve; else div_yield=.;
    if not missing(dv) and not missing(mve) and mve>0 then div_yield_dv=dv/mve; else div_yield_dv=.;
    if not missing(dcvt) or not missing(dcpstk) or not missing(pstk) then do;
        if max(dcvt,dcpstk,pstk)>0 then conv_pref=1;
        else if nmiss(dcvt,dcpstk,pstk)=0 then conv_pref=0;
        else conv_pref=.;
    end;
    else conv_pref=.;
    format datadate yymmdd10.;
run;

/* Current CEO firm-years. Multiple CEO rows in a firm-year are held out. */
data work.exec_ceo_all;
    set exec.anncomp(keep=gvkey execid year ceoann salary bonus shrown_excl_opts
        opt_unex_exer_num opt_unex_exer_est_val
        where=(year >= 1992 and year <= 2015));
    if upcase(strip(ceoann))='CEO' and not missing(execid);
run;
proc sql;
    create table work.exec_counts as
    select gvkey, year, count(*) as n_ceo
    from work.exec_ceo_all
    group by gvkey, year;
    create table work.exec_ceo as
    select e.*
    from work.exec_ceo_all as e inner join work.exec_counts as n
        on e.gvkey=n.gvkey and e.year=n.year
    where n.n_ceo=1;
    select year, count(*) as unique_ceo_firmyears
    from work.exec_ceo group by year order by year;
quit;

proc sql;
    create table work.target_gvkeys as
    select distinct gvkey from work.exec_ceo;
    create table work.funda_target as
    select f.*
    from work.funda as f inner join work.target_gvkeys as g on f.gvkey=g.gvkey;
quit;

/* Select a unique, dated primary LC/LU link for each target firm-year. */
proc sql;
    create table work.link_candidates as
    select f.*, l.lpermno as permno, l.linkdt, l.linkenddt, l.linkprim, l.linktype,
        case when l.linkprim='P' then 2 when l.linkprim='C' then 1 else . end as primrank,
        case when l.linktype='LC' then 2 when l.linktype='LU' then 1 else . end as typerank
    from work.funda_target as f left join ccm.ccmxpf_linktable as l
      on f.gvkey=l.gvkey and l.usedflag=1 and l.linkprim in ('P','C')
       and l.linktype in ('LC','LU') and not missing(l.linkdt)
       and l.linkdt<=f.datadate and (missing(l.linkenddt) or l.linkenddt>=f.datadate);
quit;
proc sort data=work.link_candidates out=work.link_candidates_s;
    by gvkey fyear descending datadate descending primrank descending typerank descending linkdt permno;
run;
data work.firmyear_linked;
    set work.link_candidates_s;
    by gvkey fyear descending datadate descending primrank descending typerank descending linkdt permno;
    if first.fyear;
    period_start=intnx('year',datadate,-1,'same')+1;
    monthkey=intnx('month',datadate,0,'beginning');
    format period_start monthkey yymmdd10.;
run;

/* Link-count diagnostics at the assignment's one-row firm-year grain. */
proc sql;
    select count(*) as target_firmyears, count(distinct gvkey) as target_gvkeys,
           sum(missing(permno)) as firmyears_without_dated_link
    from work.firmyear_linked;
    select fyear, count(*) as linked_firmyears, count(distinct permno) as permnos
    from work.firmyear_linked where not missing(permno)
    group by fyear order by fyear;
quit;

/* Monthly CRSP price and turnover. VOL is in hundreds; SHROUT is in thousands. */
data work.msf;
    set crsp.msf(keep=permno date prc vol shrout
        where=(date >= &d0 and date <= &d1));
    monthkey=intnx('month',date,0,'beginning');
    if not missing(vol) and not missing(shrout) and shrout>0 then turnover=vol/(10*shrout);
    else turnover=.;
    if not missing(prc) then absprc=abs(prc); else absprc=.;
    format date monthkey yymmdd10.;
run;
proc sql;
    create table work.msf_duplicate_months as
    select permno, monthkey, count(*) as n
    from work.msf group by permno, monthkey having calculated n>1;
    create table work.msf_s as
    select m.* from work.msf as m
    where not exists (select * from work.msf_duplicate_months as d
      where d.permno=m.permno and d.monthkey=m.monthkey);
    select count(*) as duplicate_permno_months, sum(n) as rows_at_ambiguous_months
    from work.msf_duplicate_months;
quit;
data work.dsf;
    set crsp.dsf(keep=permno date ret prc where=(date >= '01JAN1990'd and date <= &d1));
    week_end=date+(6-weekday(date));
    if not missing(ret) and ret>-1 then do; valid=1; logret=log(1+ret); end;
    else do; valid=0; logret=0; end;
    if not missing(prc) then absprc=abs(prc); else absprc=.;
    format date week_end yymmdd10.;
run;
proc sql;
    create table work.dsf_duplicate_days as
    select permno, date, count(*) as n
    from work.dsf group by permno, date having calculated n>1;
    create table work.dsf_clean as
    select d.* from work.dsf as d
    where not exists (select * from work.dsf_duplicate_days as x
      where x.permno=d.permno and x.date=d.date);
    select count(*) as duplicate_permno_days, sum(n) as rows_at_ambiguous_days
    from work.dsf_duplicate_days;
quit;

proc sql;
    create table work.price_dates as
    select f.gvkey, f.fyear, f.permno, max(d.date) as price_date format=yymmdd10.
    from work.firmyear_linked as f left join work.dsf_clean as d
      on f.permno=d.permno and d.date<=f.datadate and d.date>=f.datadate-7
    group by f.gvkey, f.fyear, f.permno;
    create table work.firmyear_price as
    select f.*, d.absprc as yearend_price, p.price_date
    from work.firmyear_linked as f
      left join work.price_dates as p on f.gvkey=p.gvkey and f.fyear=p.fyear and f.permno=p.permno
      left join work.dsf_clean as d on p.permno=d.permno and p.price_date=d.date;
    create table work.turn_annual0 as
    select f.gvkey, f.fyear, f.permno, mean(m.turnover) as turn_mean,
           count(m.turnover) as n_months
    from work.firmyear_linked as f left join work.msf_s as m
      on f.permno=m.permno
     and m.monthkey between intnx('month',f.datadate,-11,'beginning') and f.monthkey
    group by f.gvkey, f.fyear, f.permno;
    create table work.turn_annual as
    select a.gvkey, a.fyear, a.permno, a.turn_mean, a.n_months,
           a.turn_mean-p.turn_mean as dturnover,
           a.n_months as n_months_current, p.n_months as n_months_prior
    from work.turn_annual0 as a left join work.turn_annual0 as p
      on a.gvkey=p.gvkey and p.fyear=a.fyear-1;
quit;
data work.turn_annual;
    set work.turn_annual;
    if n_months_current<10 or n_months_prior<10 then dturnover=.;
run;

/* Compustat history used for excess investment and the opacity control. */
proc sort data=work.funda out=work.funda_s;
    by gvkey fyear;
run;
proc sql;
    create table work.funda_lag as
    select c.*, p.at as lag_at, p.sale as lag_sale, p.rect as lag_rect,
           p.ib as lag_ib, p.oancf as lag_oancf
    from work.funda_s as c left join work.funda_s as p
      on c.gvkey=p.gvkey and p.fyear=c.fyear-1;
quit;
data work.funda_growth;
    set work.funda_lag;
    if not missing(at) and at>0 and not missing(lag_at) and lag_at>0 then asset_growth=(at-lag_at)/lag_at;
    else asset_growth=.;
    if not missing(sale) and sale>0 and not missing(lag_sale) and lag_sale>0 then sales_growth=(sale-lag_sale)/lag_sale;
    else sales_growth=.;
    if not missing(aqc) and not missing(lag_at) and lag_at>0 then acq_intensity=aqc/lag_at;
    else acq_intensity=.;
    if not missing(at) and at>0 and not missing(ib) and not missing(oancf) and not missing(lag_at) and lag_at>0 then do;
        ta=(ib-oancf)/lag_at;
        inv_lagat=1/lag_at;
        if not missing(sale) and not missing(lag_sale) and not missing(rect) and not missing(lag_rect) then
            drev_net=((sale-lag_sale)-(rect-lag_rect))/lag_at;
        else drev_net=.;
        if not missing(ppegt) then ppe_scaled=ppegt/lag_at; else ppe_scaled=.;
        roa_current=ib/at;
    end;
    else do; ta=.; inv_lagat=.; drev_net=.; ppe_scaled=.; roa_current=.; end;
run;

proc sort data=work.funda_growth out=work.excess_in;
    by sic3 fyear;
    where not missing(sic3) and not missing(asset_growth) and not missing(sales_growth);
run;
proc sql;
    create table work.excess_n as
    select sic3, fyear, count(*) as n_excess
    from work.excess_in group by sic3, fyear;
quit;
proc sort data=work.excess_n;
    by sic3 fyear;
run;
data work.excess_in;
    merge work.excess_in(in=a) work.excess_n;
    by sic3 fyear;
    if a and n_excess>=8;
run;
proc reg data=work.excess_in outest=work.excess_rank edf noprint;
    by sic3 fyear;
    model asset_growth=sales_growth;
    output out=work.excess_fit r=excess_investment;
quit;
proc sql;
    select fyear, count(*) as sic_year_groups,
           sum(_P_=2) as full_rank_groups, sum(_P_<2) as reduced_rank_groups,
           min(_P_) as min_rank, max(_P_) as max_rank
    from work.excess_rank where _TYPE_='PARMS' group by fyear order by fyear;
quit;
proc sql;
    create table work.funda_occ as
    select g.*, x.excess_investment
    from work.funda_growth as g left join work.excess_fit as x
      on g.gvkey=x.gvkey and g.fyear=x.fyear;
quit;

proc sort data=work.funda_growth out=work.acc_in;
    by sic3 fyear;
    where not missing(sic3) and not missing(ta) and not missing(inv_lagat)
      and not missing(drev_net) and not missing(ppe_scaled);
run;
proc sql;
    create table work.acc_n as
    select sic3, fyear, count(*) as n_acc
    from work.acc_in group by sic3, fyear;
quit;
proc sort data=work.acc_n;
    by sic3 fyear;
run;
data work.acc_in;
    merge work.acc_in(in=a) work.acc_n;
    by sic3 fyear;
    if a and n_acc>=8;
run;
proc reg data=work.acc_in outest=work.acc_rank edf noprint;
    by sic3 fyear;
    model ta=inv_lagat drev_net ppe_scaled;
    output out=work.dacc_primary r=dacc;
quit;
proc sql;
    select fyear, count(*) as sic_year_groups,
           sum(_P_=4) as full_rank_groups, sum(_P_<4) as reduced_rank_groups,
           min(_P_) as min_rank, max(_P_) as max_rank
    from work.acc_rank where _TYPE_='PARMS' group by fyear order by fyear;
quit;

proc sort data=work.funda_growth out=work.acc_roa_in;
    by sic3 fyear;
    where not missing(sic3) and not missing(ta) and not missing(inv_lagat)
      and not missing(drev_net) and not missing(ppe_scaled) and not missing(roa_current);
run;
proc sql;
    create table work.acc_roa_n as
    select sic3, fyear, count(*) as n_acc_roa
    from work.acc_roa_in group by sic3, fyear;
quit;
proc sort data=work.acc_roa_n;
    by sic3 fyear;
run;
data work.acc_roa_in;
    merge work.acc_roa_in(in=a) work.acc_roa_n;
    by sic3 fyear;
    if a and n_acc_roa>=8;
run;
proc reg data=work.acc_roa_in outest=work.acc_roa_rank edf noprint;
    by sic3 fyear;
    model ta=inv_lagat drev_net ppe_scaled roa_current;
    output out=work.dacc_roa r=dacc_roa;
quit;
proc sql;
    select fyear, count(*) as sic_year_groups,
           sum(_P_=5) as full_rank_groups, sum(_P_<5) as reduced_rank_groups,
           min(_P_) as min_rank, max(_P_) as max_rank
    from work.acc_roa_rank where _TYPE_='PARMS' group by fyear order by fyear;
quit;

proc sql;
    create table work.dacc as
    select a.gvkey, a.fyear, a.dacc, b.dacc_roa
    from work.dacc_primary as a left join work.dacc_roa as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear;
    create table work.opaque as
    select a.gvkey, a.fyear,
           case when nmiss(a.dacc,b.dacc,c.dacc)=0
                then abs(a.dacc)+abs(b.dacc)+abs(c.dacc) else . end as opaque,
           case when nmiss(a.dacc_roa,b.dacc_roa,c.dacc_roa)=0
                then abs(a.dacc_roa)+abs(b.dacc_roa)+abs(c.dacc_roa) else . end as opaque_roa
    from work.dacc as a
      inner join work.dacc as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
      inner join work.dacc as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2;
quit;

/* Industry-year ranks and the two paper-grounded OC_SZ benchmarks. */
proc sort data=work.funda_occ out=work.ocrank_in;
    by sic3 fyear;
    where not missing(sic3);
run;
proc rank data=work.ocrank_in out=work.ocrank groups=4;
    by sic3 fyear;
    var excess_investment acq_intensity debt_mve aqc;
    ranks q_excess q_acq q_debt q_acq_level;
run;
proc sql;
    create table work.ocgroup_n as
    select sic3, fyear,
      sum(not missing(excess_investment)) as n_excess,
      sum(not missing(acq_intensity)) as n_acq,
      sum(not missing(debt_mve)) as n_debt,
      sum(not missing(aqc)) as n_acq_level
    from work.ocrank group by sic3, fyear;
quit;
proc sort data=work.ocgroup_n;
    by sic3 fyear;
run;
data work.ocsz;
    merge work.ocrank(in=a) work.ocgroup_n;
    by sic3 fyear;
    if not a then delete;
    if not missing(excess_investment) and n_excess>=8 then c_excess=(q_excess=3); else c_excess=.;
    if not missing(acq_intensity) and n_acq>=8 then c_acq=(q_acq=3); else c_acq=.;
    if not missing(debt_mve) and n_debt>=8 then c_debt=(q_debt=3); else c_debt=.;
    if not missing(aqc) and n_acq_level>=8 then c_acq_level=(q_acq_level=3); else c_acq_level=.;
    if not missing(conv_pref) then c_conv=conv_pref; else c_conv=.;
    if not missing(div_yield) then c_div=(div_yield=0); else c_div=.;
    if nmiss(c_excess,c_acq,c_debt,c_conv,c_div)=0 then do;
        ocsz_score=sum(c_excess,c_acq,c_debt,c_conv,c_div);
        ocsz=(ocsz_score>=3);
    end;
    else do; ocsz_score=.; ocsz=.; end;
    if nmiss(c_excess,c_acq_level,c_debt,c_conv,c_div)=0 then do;
        ocsz_level_score=sum(c_excess,c_acq_level,c_debt,c_conv,c_div);
        ocsz_level=(ocsz_level_score>=3);
    end;
    else do; ocsz_level_score=.; ocsz_level=.; end;
    keep gvkey fyear sic3 q_excess q_acq q_debt excess_investment acq_intensity debt_mve conv_pref div_yield
        c_excess c_acq c_debt c_acq_level c_conv c_div ocsz_score ocsz ocsz_level_score ocsz_level;
run;

/* Median peer-cutoff variant: rank groups 0/1 are the lower half; 2/3 the upper half. */
data work.ocsz_median;
    set work.ocsz;
    if not missing(c_excess) and nmiss(excess_investment)=0 then c_excess_med=(q_excess>=2); else c_excess_med=.;
    if not missing(c_acq) then c_acq_med=(q_acq>=2); else c_acq_med=.;
    if not missing(c_debt) then c_debt_med=(q_debt>=2); else c_debt_med=.;
    if nmiss(c_excess_med,c_acq_med,c_debt_med,c_conv,c_div)=0 then do;
        ocsz_med_score=sum(c_excess_med,c_acq_med,c_debt_med,c_conv,c_div);
        ocsz_med=(ocsz_med_score>=3);
    end;
    else do; ocsz_med_score=.; ocsz_med=.; end;
    keep gvkey fyear q_excess q_acq q_debt c_excess c_acq c_debt c_conv c_div
        ocsz_med_score ocsz_med;
run;
proc sql;
    select fyear, count(*) as peer_firmyears, count(distinct gvkey) as peer_firms,
      count(distinct sic3) as three_digit_industries,
      sum(not missing(c_excess)) as excess_investment_supported,
      sum(not missing(c_acq)) as scaled_aqc_supported,
      sum(not missing(c_acq_level)) as level_aqc_supported,
      sum(not missing(c_debt)) as debt_to_mve_supported,
      sum(not missing(c_conv)) as convertible_preferred_supported,
      sum(not missing(c_div)) as zero_dividend_supported,
      sum(c_acq=1) as scaled_aqc_top_quartile,
      sum(c_acq_level=1) as level_aqc_top_quartile,
      sum(not missing(c_acq) and not missing(c_acq_level)) as acquisition_rank_common,
      sum(c_acq=1 and not missing(c_acq_level)) as scaled_top_common,
      sum(c_acq_level=1 and not missing(c_acq)) as level_top_common,
      sum(c_acq ne . and c_acq_level ne . and c_acq ne c_acq_level) as acquisition_rank_disagreements
    from work.ocsz group by fyear order by fyear;
    select sum(not missing(dcvt)) as dcvt_reported,
      sum(dcvt=0) as dcvt_zero, sum(dcvt>0) as dcvt_positive,
      sum(missing(dcvt)) as dcvt_unreported,
      sum(not missing(dcpstk)) as dcpstk_reported,
      sum(dcpstk=0) as dcpstk_zero, sum(dcpstk>0) as dcpstk_positive,
      sum(missing(dcpstk)) as dcpstk_unreported,
      sum(not missing(pstk)) as pstk_reported,
      sum(pstk=0) as pstk_zero, sum(pstk>0) as pstk_positive,
      sum(missing(pstk)) as pstk_unreported,
      sum(not missing(dvc)) as common_dividends_reported,
      sum(dvc=0) as common_dividends_zero, sum(dvc>0) as common_dividends_positive,
      sum(missing(dvc)) as common_dividends_unreported,
      sum(not missing(dv)) as total_dividends_reported,
      sum(dv=0) as total_dividends_zero, sum(dv>0) as total_dividends_positive,
      sum(missing(dv)) as total_dividends_unreported,
      sum(div_yield=0) as exact_zero_yield_ties,
      sum(div_yield>0) as positive_dividend_yields,
      sum(missing(div_yield)) as unavailable_dividend_yields,
      sum(not missing(div_yield) and not missing(div_yield_dv)) as common_definition_support,
      sum(div_yield=0 and not missing(div_yield_dv)) as dvc_zero_on_common_support,
      sum(div_yield_dv=0 and not missing(div_yield)) as dv_zero_on_common_support,
      sum(not missing(div_yield) and not missing(div_yield_dv)
          and (div_yield=0) ne (div_yield_dv=0)) as dividend_zero_disagreements
    from work.funda where fyear between 1992 and 2014;
quit;

/* Daily market and FIZ industry source values, retaining the original units. */
data work.dsi;
    set crsp.dsi(keep=date vwretd where=(date >= '01JAN1990'd and date <= &d1));
    if not missing(vwretd) and vwretd>-1;
    week_end=date+(6-weekday(date));
    log_mkt=log(1+vwretd);
    format date week_end yymmdd10.;
run;
proc sql noprint;
    create table work.dsi_duplicate_dates as
    select date, count(*) as n from work.dsi
    group by date having calculated n>1;
    select count(*) into :dsi_duplicate_n trimmed from work.dsi_duplicate_dates;
quit;
data _null_;
    if input(symget('dsi_duplicate_n'),best32.) ne 0 then do;
        put 'ERROR: CRSP DSI has duplicate nonmissing dates in the assigned window.';
        abort abend;
    end;
    put 'NOTE: CRSP DSI duplicate nonmissing dates=0';
run;
filename ffzip zip "%sysget(ACCTREPL_INPUT_7)" member="48_Industry_Portfolios_Daily.csv";
data work.ff_long;
    infile ffzip lrecl=4096 truncover;
    length line $4096 dstr $8;
    retain in_daily data_started 0;
    input @1 line $char4096.;
    if index(line,'Average Value Weighted Returns -- Daily') then in_daily=1;
    else if in_daily then do;
        dstr=substr(line,1,8);
        if notdigit(substr(line,1,8))=0 then do;
            data_started=1;
            dnum=input(dstr,8.);
            date=mdy(mod(floor(dnum/100),100),mod(dnum,100),floor(dnum/10000));
            if date >= '01JAN1990'd and date <= &d1 then do;
                array r[48] agric food soda beer smoke toys fun books hshld clths hlth medeq drugs chems rubbr txtls bldmt cnstr steel fabpr mach elceq autos aero ships guns gold mines coal oil util telcm persv bussv comps chips labeq paper boxes trans whlsl rtail meals banks insur rl_est fin other;
                do ind48=1 to 48;
                    value_pp=input(scan(line,ind48+1,','),best32.);
                    if not missing(value_pp) and value_pp not in (-99.99,-999) then do;
                        r[ind48]=value_pp/100;
                        industry_ret=r[ind48];
                        week_end=date+(6-weekday(date));
                        output;
                    end;
                end;
            end;
        end;
        else if data_started and missing(strip(line)) then stop;
    end;
    keep date week_end ind48 industry_ret;
    format date week_end yymmdd10.;
run;
filename ffzip clear;
proc sql noprint;
    create table work.ff_date_counts as
    select date, count(*) as n_industries
    from work.ff_long group by date;
    select count(*), sum(n_industries) into :ff_dates trimmed, :ff_rows trimmed
    from work.ff_date_counts;
    select count(*) into :ff_bad_dates trimmed
    from work.ff_date_counts where n_industries ne 48;
quit;
data _null_;
    if input(symget('ff_dates'),best32.) ne 6805 or
       input(symget('ff_rows'),best32.) ne 326640 or
       input(symget('ff_bad_dates'),best32.) ne 0 then do;
        put 'ERROR: FIZ first daily value-weighted panel failed the verified date/industry counts.';
        abort abend;
    end;
run;
proc sql noprint;
    select count(*), sum(industry_ret) format=best32.
      into :ff_daily_rows trimmed, :ff_daily_sum trimmed
    from work.ff_long;
quit;
data _null_;
    if input(symget('ff_daily_rows'),best32.) ne 326640 or
       abs(input(symget('ff_daily_sum'),best32.)-150.8492000000)>1e-9 then do;
        put 'ERROR: FIZ first-block daily return aggregates differ from the verified source check.';
        abort abend;
    end;
    put 'NOTE: FIZ first-block daily rows=326640 return sum=150.8492000000';
run;

/* UTF-8 SIC ranges are expanded only to their named inclusive codes. */
filename siczip zip "%sysget(ACCTREPL_INPUT_8)" member="Siccodes48.txt" encoding="utf-8";
data work.sic_range;
    infile siczip lrecl=2048 truncover encoding='utf-8';
    length line $2048 tok $64;
    retain industry_id .;
    input @1 line $char2048.;
    tok=scan(line,1,' ');
    if not missing(tok) and not index(tok,'-') and not missing(input(tok,?? best32.)) then industry_id=input(tok,best32.);
    else do;
        do _j=1 to countw(line,' ');
            tok=scan(line,_j,' ');
            if index(tok,'-')>0 then do;
                sic_lo=input(scan(tok,1,'-'),?? best32.);
                sic_hi=input(scan(tok,2,'-'),?? best32.);
                if not missing(sic_lo) and not missing(sic_hi) and not missing(industry_id) then output;
            end;
        end;
    end;
    keep industry_id sic_lo sic_hi;
run;
filename siczip clear;
data work.sic_lookup_raw;
    set work.sic_range;
    do sic4=sic_lo to sic_hi;
        output;
    end;
    keep industry_id sic4;
run;
proc sql noprint;
    select count(*) into :sic_range_count trimmed from work.sic_range;
    select count(*), count(distinct sic4)
      into :sic_code_rows trimmed, :sic_unique_codes trimmed
    from work.sic_lookup_raw;
    select count(*) into :sic_other_ranges trimmed
    from work.sic_range where industry_id=48;
quit;
data _null_;
    if input(symget('sic_range_count'),best32.) ne 598 or
       input(symget('sic_code_rows'),best32.) ne 5054 or
       input(symget('sic_unique_codes'),best32.) ne 5054 or
       input(symget('sic_other_ranges'),best32.) ne 4 then do;
        put 'ERROR: UTF-8 FF48 SIC map failed the verified ranges/codes/Other check.';
        abort abend;
    end;
    put 'NOTE: FF48 map ranges=598 SIC codes=5054 exact Other ranges=4';
run;
data work.sic_lookup;
    set work.sic_lookup_raw;
run;

/* Formation-year SICH and CCM link for each target GVKEY. */
data work.form_dates;
    do formation_year=1990 to 2015;
        formation_date=mdy(6,30,formation_year);
        output;
    end;
    format formation_date yymmdd10.;
run;
proc sql;
    create table work.form_comp_candidates as
    select f.gvkey, y.formation_year, y.formation_date, f.datadate, f.sich
    from work.funda_target as f, work.form_dates as y
    where f.datadate < y.formation_date
      and f.datadate >= intnx('year',y.formation_date,-2,'same')
      and not missing(f.sich);
quit;
proc sort data=work.form_comp_candidates;
    by gvkey formation_year descending datadate;
run;
data work.form_comp;
    set work.form_comp_candidates;
    by gvkey formation_year descending datadate;
    if first.formation_year;
    sic4=floor(sich);
run;
proc sql;
    create table work.form_link_candidates as
    select f.gvkey, f.formation_year, f.formation_date, f.sic4,
      l.lpermno as permno, l.linkdt, l.linkprim, l.linktype,
      case when l.linkprim='P' then 2 when l.linkprim='C' then 1 else . end as primrank,
      case when l.linktype='LC' then 2 when l.linktype='LU' then 1 else . end as typerank
    from work.form_comp as f left join ccm.ccmxpf_linktable as l
      on f.gvkey=l.gvkey and l.usedflag=1 and l.linkprim in ('P','C')
       and l.linktype in ('LC','LU') and not missing(l.linkdt)
       and l.linkdt<=f.formation_date and (missing(l.linkenddt) or l.linkenddt>=f.formation_date);
quit;
proc sort data=work.form_link_candidates;
    by gvkey formation_year descending primrank descending typerank descending linkdt permno;
run;
data work.form_link;
    set work.form_link_candidates;
    by gvkey formation_year descending primrank descending typerank descending linkdt permno;
    if first.formation_year;
run;
proc sql;
    create table work.form_industry0 as
    select f.gvkey, f.formation_year, f.permno, f.sic4, s.industry_id as ind48
    from work.form_link as f left join work.sic_lookup as s on f.sic4=s.sic4;
    create table work.form_industry_n as
    select permno, formation_year, count(*) as n
    from work.form_industry0 where not missing(permno) group by permno, formation_year;
    create table work.form_industry as
    select a.gvkey, a.permno, a.formation_year, a.ind48
    from work.form_industry0 as a inner join work.form_industry_n as n
      on a.permno=n.permno and a.formation_year=n.formation_year
    where n.n=1 and not missing(a.ind48);
    select count(*) as sic_ranges from work.sic_range;
    select count(*) as mapped_sic_codes from work.sic_lookup;
    select count(*) as formation_permno_years, sum(missing(ind48)) as unmapped_sic
    from work.form_industry0;
quit;

/* Align exact daily dates, then compound calendar Friday-ending weeks. */
proc sql;
    create table work.market_date_check as
    select coalesce(a.date,b.date) as date format=yymmdd10.,
           a.vwretd, b.n_ff
    from work.dsi as a full join
      (select date, count(*) as n_ff from work.ff_long group by date) as b
      on a.date=b.date;
    select count(*) as joined_dates,
      sum(not missing(vwretd) and not missing(n_ff)) as matched_dates,
      sum(missing(vwretd) and not missing(n_ff)) as ff_only_dates,
      sum(not missing(vwretd) and missing(n_ff)) as crsp_only_dates
    from work.market_date_check;
quit;
proc sql;
    create table work.market_week as
    select week_end, exp(sum(log_mkt))-1 as market_ret, count(*) as n_market_days,
           min(date) as first_market_day, max(date) as last_market_day,
           sum(month(date)=6) as n_june_days, sum(month(date)=7) as n_july_days
    from work.dsi group by week_end;
    create table work.industry_week0 as
    select ind48, week_end, exp(sum(log(1+industry_ret)))-1 as industry_ret,
           count(*) as n_industry_days
    from work.ff_long group by ind48, week_end;
quit;
proc sql;
    select count(*), sum(industry_ret) format=best32.,
           sum(industry_ret*industry_ret) format=best32.
      into :ff_week_rows trimmed, :ff_week_sum trimmed, :ff_week_sumsq trimmed
    from work.industry_week0;
quit;
data _null_;
    if input(symget('ff_week_rows'),best32.) ne 67632 or
       abs(input(symget('ff_week_sum'),best32.)-149.5070690809)>1e-8 or
       abs(input(symget('ff_week_sumsq'),best32.)-75.1709056404)>1e-8 then do;
        put 'ERROR: First-panel FF48 weekly return aggregates differ from the verified source check.';
        abort abend;
    end;
    put 'NOTE: FF48 weekly rows=67632 return sum=149.5070690809 squared-return sum=75.1709056404';
run;
proc sort data=work.market_week out=work.market_week_s;
    by week_end;
run;
data work.market_week_id;
    set work.market_week_s;
    week_id+1;
    retain prior_week;
    if _n_>1 and week_end-prior_week ne 7 then do;
        put 'ERROR: Consecutive Friday-ending market-week keys contain a gap.';
        abort abend;
    end;
    prior_week=week_end;
run;
proc sql noprint;
    select sum(n_market_days=5), sum(n_market_days=4),
           sum(n_market_days=1), sum(n_market_days=3)
      into :market_5day trimmed, :market_4day trimmed,
           :market_1day trimmed, :market_3day trimmed
    from work.market_week_id;
quit;
data _null_;
    if input(symget('market_5day'),best32.) ne 1174 or
       input(symget('market_4day'),best32.) ne 232 or
       input(symget('market_1day'),best32.) ne 1 or
       input(symget('market_3day'),best32.) ne 2 then do;
        put 'ERROR: Observed weekly trading-session distribution differs from verified calendar support.';
        abort abend;
    end;
    put 'NOTE: Market weeks with 5, 4, 1, and 3 sessions: 1174 232 1 2';
run;
proc sql noprint;
    select count(*), min(week_id), max(week_id)
      into :market_week_n trimmed, :market_week_min trimmed, :market_week_max trimmed
    from work.market_week_id;
    select sum(n_june_days>0 and n_july_days>0),
           sum(last_market_day<week_end),
           sum(month(last_market_day) ne month(week_end))
      into :market_jun_jul trimmed, :market_before_friday trimmed,
           :market_month_change trimmed
    from work.market_week_id;
quit;
data _null_;
    if input(symget('market_week_n'),best32.) ne 1409 or
       input(symget('market_week_min'),best32.) ne 1 or
       input(symget('market_week_max'),best32.) ne 1409 or
       input(symget('market_jun_jul'),best32.) ne 16 or
       input(symget('market_before_friday'),best32.) ne 49 or
       input(symget('market_month_change'),best32.) ne 5 then do;
        put 'ERROR: Consecutive calendar-Friday market-week index failed the verified support check.';
        abort abend;
    end;
    put 'NOTE: Consecutive Friday-ending weeks=1409 June/July straddles=16 weeks ending before Friday=49 with month change=5';
run;
proc sql;
    create table work.industry_week as
    select a.*, b.week_id
    from work.industry_week0 as a inner join work.market_week_id as b
      on a.week_end=b.week_end;
quit;
proc sql;
    create table work.factor_week as
    select a.week_id, a.week_end, a.market_ret,
      b.market_ret as mkt_m2, c.market_ret as mkt_m1,
      d.market_ret as mkt_p1, e.market_ret as mkt_p2
    from work.market_week_id as a
      left join work.market_week_id as b on b.week_id=a.week_id-2
      left join work.market_week_id as c on c.week_id=a.week_id-1
      left join work.market_week_id as d on d.week_id=a.week_id+1
      left join work.market_week_id as e on e.week_id=a.week_id+2;
    select min(week_id) as first_week_id, max(week_id) as last_week_id,
           count(*) as market_weeks
    from work.market_week_id;
    select n_market_days, count(*) as weeks
    from work.market_week_id group by n_market_days order by n_market_days;
quit;

proc sql;
    create table work.stock_week0 as
    select permno, week_end, count(*) as n_stock_days, sum(valid) as n_valid_days,
           sum(logret) as log_stock_ret
    from work.dsf_clean group by permno, week_end;
quit;
proc sql;
    select count(*) as permno_weeks,
      sum(n_valid_days=n_stock_days) as all_return_days_observed,
      sum(n_valid_days<n_stock_days) as weeks_invalid,
      sum(n_stock_days-n_valid_days) as invalid_or_missing_stock_days
    from work.stock_week0;
quit;
data work.stock_week;
    set work.stock_week0;
    if n_valid_days=n_stock_days then stock_ret=exp(log_stock_ret)-1;
    else stock_ret=.;
run;

proc sql;
    create table work.firm_week0 as
    select f.gvkey, f.fyear, f.permno, s.week_end, s.stock_ret, s.n_stock_days,
           f.datadate, f.period_start,
           case when month(s.week_end)>=7 then year(s.week_end) else year(s.week_end)-1 end as formation_year
    from work.firmyear_linked as f inner join work.stock_week as s
      on f.permno=s.permno and s.week_end>=f.period_start and s.week_end<=f.datadate
    where not missing(f.permno);
    create table work.industry_transition_check as
    select a.gvkey, a.fyear, a.week_end, a.formation_year,
           old.ind48 as old_ind48, new.ind48 as new_ind48
    from work.firm_week0 as a
      inner join work.market_week_id as w on a.week_end=w.week_end
      left join work.form_industry as old
        on a.gvkey=old.gvkey and old.formation_year=a.formation_year-1
      left join work.form_industry as new
        on a.gvkey=new.gvkey and new.formation_year=a.formation_year
    where w.n_june_days>0 and w.n_july_days>0;
    create table work.firm_week1 as
    select a.*, m.week_id, m.market_ret, m.mkt_m2, m.mkt_m1,
           m.market_ret as mkt_0, m.mkt_p1, m.mkt_p2,
           fm0.ind48, i2.industry_ret as ind_m2, i1.industry_ret as ind_m1,
           i0.industry_ret as ind_0, ip1.industry_ret as ind_p1,
           ip2.industry_ret as ind_p2
    from work.firm_week0 as a
      inner join work.factor_week as m on a.week_end=m.week_end
      left join work.form_industry as fm0
        on a.gvkey=fm0.gvkey and a.formation_year=fm0.formation_year
      left join work.market_week_id as wm2 on wm2.week_id=m.week_id-2
      left join work.form_industry as fm2
        on a.gvkey=fm2.gvkey and fm2.formation_year=
           (case when month(wm2.week_end)>=7 then year(wm2.week_end) else year(wm2.week_end)-1 end)
      left join work.industry_week as i2 on m.week_id-2=i2.week_id and fm2.ind48=i2.ind48
      left join work.market_week_id as wm1 on wm1.week_id=m.week_id-1
      left join work.form_industry as fm1
        on a.gvkey=fm1.gvkey and fm1.formation_year=
           (case when month(wm1.week_end)>=7 then year(wm1.week_end) else year(wm1.week_end)-1 end)
      left join work.industry_week as i1 on m.week_id-1=i1.week_id and fm1.ind48=i1.ind48
      left join work.industry_week as i0 on m.week_id=i0.week_id and fm0.ind48=i0.ind48
      left join work.market_week_id as wp1 on wp1.week_id=m.week_id+1
      left join work.form_industry as fp1
        on a.gvkey=fp1.gvkey and fp1.formation_year=
           (case when month(wp1.week_end)>=7 then year(wp1.week_end) else year(wp1.week_end)-1 end)
      left join work.industry_week as ip1 on m.week_id+1=ip1.week_id and fp1.ind48=ip1.ind48
      left join work.market_week_id as wp2 on wp2.week_id=m.week_id+2
      left join work.form_industry as fp2
        on a.gvkey=fp2.gvkey and fp2.formation_year=
           (case when month(wp2.week_end)>=7 then year(wp2.week_end) else year(wp2.week_end)-1 end)
      left join work.industry_week as ip2 on m.week_id+2=ip2.week_id and fp2.ind48=ip2.ind48;
quit;
proc sql noprint;
    create table work.firm_week_duplicate_keys as
    select gvkey, fyear, week_end, count(*) as n
    from work.firm_week1 group by gvkey, fyear, week_end having calculated n>1;
    select count(*) into :firm_week_duplicate_n trimmed
    from work.firm_week_duplicate_keys;
quit;
data _null_;
    if input(symget('firm_week_duplicate_n'),best32.) ne 0 then do;
        put 'ERROR: Weekly factor joins created duplicate GVKEY-fiscal-year-week keys.';
        abort abend;
    end;
    put 'NOTE: Duplicate GVKEY-fiscal-year-week keys after factor joins=0';
run;
proc sql;
    select count(*) as transition_cells,
           sum(not missing(old_ind48) and not missing(new_ind48)) as maps_both,
      sum(not missing(old_ind48) and not missing(new_ind48)
          and old_ind48 ne new_ind48) as cells_changing_industry,
      sum(not missing(old_ind48) and not missing(new_ind48)
          and old_ind48=new_ind48) as cells_same_industry,
      sum(missing(old_ind48) or missing(new_ind48)) as cells_missing_a_mapping
    from work.industry_transition_check;
    select fyear, count(*) as firm_weeks, count(distinct permno) as permnos,
      sum(missing(ind_0)) as missing_ff48_weeks
    from work.firm_week1 group by fyear order by fyear;
    select count(distinct week_id) as jja_weeks,
      count(*) as jja_rows
    from work.firm_week1 where month(week_end)=7 and day(week_end)<=7;
quit;

proc sort data=work.firm_week1 out=work.weekly_reg_in;
    by gvkey fyear week_end;
    where not missing(stock_ret) and not missing(mkt_m2) and not missing(mkt_m1)
      and not missing(mkt_0) and not missing(mkt_p1) and not missing(mkt_p2)
      and not missing(ind_m2) and not missing(ind_m1) and not missing(ind_0)
      and not missing(ind_p1) and not missing(ind_p2);
run;
proc sql;
    create table work.weekly_n as
    select gvkey, fyear, count(*) as n_week_reg
    from work.weekly_reg_in group by gvkey, fyear;
    select fyear, count(*) as firmyears_with_26_weeks
    from work.weekly_n where n_week_reg>=26 group by fyear order by fyear;
quit;
proc sort data=work.weekly_n;
    by gvkey fyear;
run;
data work.weekly_reg_in;
    merge work.weekly_reg_in(in=a) work.weekly_n;
    by gvkey fyear;
    if a and n_week_reg>=26;
run;
proc reg data=work.weekly_reg_in outest=work.weekly_rank edf noprint;
    by gvkey fyear;
    model stock_ret=mkt_m2 mkt_m1 mkt_0 mkt_p1 mkt_p2
                    ind_m2 ind_m1 ind_0 ind_p1 ind_p2;
    output out=work.weekly_resid r=resid;
quit;
proc sql;
    select fyear, count(*) as firm_year_groups,
           sum(_P_=11) as full_rank_groups, sum(_P_<11) as reduced_rank_groups,
           min(_P_) as min_rank, max(_P_) as max_rank
    from work.weekly_rank where _TYPE_='PARMS' group by fyear order by fyear;
quit;

/* Continue with annual crash outcomes and lagged regressors. */
data work.weekly_w;
    set work.weekly_resid;
    if missing(resid) then do; w=.; logfail=.; end;
    else if resid<=-1 then do; w=.; logfail=1; end;
    else do; w=log(1+resid); logfail=0; end;
run;
proc sort data=work.weekly_w;
    by gvkey fyear week_end;
run;
proc means data=work.weekly_w noprint;
    by gvkey fyear;
    var w;
    output out=work.w_summary n=n_w mean=mean_w std=sd_w skewness=skew_w;
run;
data work.w_class;
    merge work.weekly_w(in=a) work.w_summary(keep=gvkey fyear mean_w sd_w);
    by gvkey fyear;
    if a and not missing(w) and not missing(mean_w);
    if w<mean_w then down=1; else down=0;
    if w>mean_w then up=1; else up=0;
    crash_week=(w < mean_w-3.2*sd_w);
run;
proc means data=work.w_class(where=(down=1)) noprint;
    by gvkey fyear;
    var w;
    output out=work.w_down n=n_down std=sd_down;
run;
proc means data=work.w_class(where=(up=1)) noprint;
    by gvkey fyear;
    var w;
    output out=work.w_up n=n_up std=sd_up;
run;
proc sql;
    create table work.w_flags as
    select gvkey, fyear, sum(crash_week) as n_crashweeks
    from work.w_class group by gvkey, fyear;
    create table work.w_logfails as
    select gvkey, fyear, sum(logfail) as n_logfail
    from work.weekly_w group by gvkey, fyear;
    create table work.risk as
    select s.gvkey, s.fyear, s.n_w, s.mean_w, s.sd_w, s.skew_w,
           n.n_week_reg, coalesce(f.n_crashweeks,0) as n_crashweeks,
           coalesce(l.n_logfail,0) as n_logfail,
           case when s.n_w>=26 then (coalesce(f.n_crashweeks,0)>0) else . end as crash,
           case when s.n_w>=26 then -s.skew_w else . end as ncskew,
           case when s.n_w>=26 then s.sd_w else . end as sigma,
           case when s.n_w>=26 then s.mean_w*100 else . end as ret,
           case when s.n_w>=26 and d.n_down>=2 and u.n_up>=2
                     and d.sd_down>0 and u.sd_up>0
                then log(d.sd_down/u.sd_up) else . end as duvol
    from work.w_summary as s
      left join work.weekly_n as n on s.gvkey=n.gvkey and s.fyear=n.fyear
      left join work.w_flags as f on s.gvkey=f.gvkey and s.fyear=f.fyear
      left join work.w_logfails as l on s.gvkey=l.gvkey and s.fyear=l.fyear
      left join work.w_down as d on s.gvkey=d.gvkey and s.fyear=d.fyear
      left join work.w_up as u on s.gvkey=u.gvkey and s.fyear=u.fyear;
    select fyear, count(*) as modeled_firmyears,
       sum(n_logfail) as invalid_log_domain_residuals,
       sum(n_week_reg) as complete_weekly_fit_observations,
       sum(n_logfail=0 and ret>1e-8) as positive_ret_no_logfail,
       min(ret) as min_ret, max(ret) as max_ret
    from work.risk group by fyear order by fyear;
quit;

/* CEO option histories and annual incentive variables. */
proc sql;
    create table work.exec_price as
    select e.*, f.permno, f.sic3, f.yearend_price,
           z.ocsz, z.ocsz_level, zm.ocsz_med,
           case when not missing(e.opt_unex_exer_num) and e.opt_unex_exer_num>0
                     and not missing(e.opt_unex_exer_est_val) and e.opt_unex_exer_est_val>=0
                     and not missing(f.yearend_price) and f.yearend_price>0
                then e.opt_unex_exer_est_val/e.opt_unex_exer_num else . end as value_per_option,
           case when not missing(e.opt_unex_exer_num) and e.opt_unex_exer_num>0
                     and not missing(e.opt_unex_exer_est_val) and e.opt_unex_exer_est_val>=0
                     and not missing(f.yearend_price) and f.yearend_price>0
                     and f.yearend_price-(e.opt_unex_exer_est_val/e.opt_unex_exer_num)>0
                then (e.opt_unex_exer_est_val/e.opt_unex_exer_num)/
                     (f.yearend_price-(e.opt_unex_exer_est_val/e.opt_unex_exer_num)) else . end as moneyness
    from work.exec_ceo as e left join work.firmyear_price as f
      on e.gvkey=f.gvkey and e.year=f.fyear
      left join work.ocsz as z on e.gvkey=z.gvkey and e.year=z.fyear
      left join work.ocsz_median as zm on e.gvkey=zm.gvkey and e.year=zm.fyear;
quit;
data work.exec_incentive;
    set work.exec_price;
    option_available=not missing(moneyness);
    if not missing(yearend_price) and not missing(opt_unex_exer_num)
       and not missing(salary) and not missing(bonus) and opt_unex_exer_num>=0 then do;
        onepct_opt=0.01*yearend_price*opt_unex_exer_num;
        if onepct_opt+salary+bonus>0 then inc_opt=onepct_opt/(onepct_opt+salary+bonus);
        else inc_opt=.;
    end;
    else do; onepct_opt=.; inc_opt=.; end;
    if not missing(yearend_price) and not missing(shrown_excl_opts)
       and not missing(salary) and not missing(bonus) and shrown_excl_opts>=0 then do;
        onepct_stk=0.01*yearend_price*shrown_excl_opts;
        if onepct_stk+salary+bonus>0 then inc_stk=onepct_stk/(onepct_stk+salary+bonus);
        else inc_stk=.;
    end;
    else do; onepct_stk=.; inc_stk=.; end;
run;
proc sql;
    create table work.option_thresholds as
    select execid,
      sum(case when year between 1993 and 2015 and moneyness>1 then 1 else 0 end) as n_gt100_total,
      min(case when year between 1993 and 2015 and moneyness>1 then year else . end) as first_gt100_year,
      sum(case when year between 1993 and 2015 and moneyness>0.67 then 1 else 0 end) as n_gt67_total,
      min(case when year between 1993 and 2015 and moneyness>0.67 then year else . end) as first_gt67_year
    from work.exec_incentive group by execid;
    create table work.exec_history0 as
    select e.*, t.n_gt100_total, t.first_gt100_year, t.n_gt67_total, t.first_gt67_year
    from work.exec_incentive as e left join work.option_thresholds as t on e.execid=t.execid;
quit;
proc sort data=work.exec_history0;
    by execid year;
run;
data work.ceo_history;
    set work.exec_history0;
    by execid year;
    retain n_gt100 n_gt67 ever_sz ever_szmed ever_szlevel any_missing_sz any_missing_szmed any_missing_szlevel;
    if first.execid then do;
        n_gt100=0; n_gt67=0; ever_sz=0; ever_szmed=0; ever_szlevel=0;
        any_missing_sz=0; any_missing_szmed=0; any_missing_szlevel=0;
    end;
    if year>=1993 and year<=2015 and not missing(moneyness) then do;
        if moneyness>1 then n_gt100+1;
        if moneyness>0.67 then n_gt67+1;
    end;
    if not missing(ocsz) and ocsz=1 then ever_sz=1;
    if not missing(ocsz_med) and ocsz_med=1 then ever_szmed=1;
    if not missing(ocsz_level) and ocsz_level=1 then ever_szlevel=1;
    if missing(ocsz) then any_missing_sz=1;
    if missing(ocsz_med) then any_missing_szmed=1;
    if missing(ocsz_level) then any_missing_szlevel=1;
    if n_gt100_total>=2 and year>=first_gt100_year then oc_cjrs=1; else oc_cjrs=0;
    if n_gt67_total>=2 and year>=first_gt67_year then oc_cjrs67=1; else oc_cjrs67=0;
    if n_gt100>=2 then oc_cjrs_nolook=1; else oc_cjrs_nolook=0;
    if ever_sz=1 then oc_msz=1;
    else if not missing(ocsz) then oc_msz=0;
    else oc_msz=.;
    if ever_sz=1 then oc_msz_strict=1;
    else if any_missing_sz then oc_msz_strict=.;
    else oc_msz_strict=0;
    if ever_szmed=1 then oc_msz_med=1;
    else if not missing(ocsz_med) then oc_msz_med=0;
    else oc_msz_med=.;
    if ever_szlevel=1 then oc_msz_level=1;
    else if not missing(ocsz_level) then oc_msz_level=0;
    else oc_msz_level=.;
run;

proc sql;
    create table work.annual_vars as
    select f.gvkey, f.fyear, f.permno, f.sic3, f.sich, f.yearend_price,
           r.crash, r.ncskew, r.duvol, r.sigma, r.ret, r.n_week_reg, r.n_w, r.n_logfail,
           t.dturnover, f.size, f.mb, f.lev,
           case when not missing(f.ib) and not missing(p.at) and p.at>0 then f.ib/p.at else . end as roa,
           o.opaque, o.opaque_roa,
           e.execid, e.option_available, e.oc_cjrs, e.oc_cjrs67, e.oc_cjrs_nolook,
           e.ocsz, e.ocsz_med, e.ocsz_level, e.oc_msz, e.oc_msz_strict,
           e.oc_msz_med, e.oc_msz_level,
           e.inc_stk, e.inc_opt, e.salary, e.bonus, e.moneyness
    from work.firmyear_price as f
      left join work.risk as r on f.gvkey=r.gvkey and f.fyear=r.fyear
      left join work.turn_annual as t on f.gvkey=t.gvkey and f.fyear=t.fyear
      left join work.opaque as o on f.gvkey=o.gvkey and f.fyear=o.fyear
      left join work.ceo_history as e on f.gvkey=e.gvkey and f.fyear=e.year
      left join work.funda as p on f.gvkey=p.gvkey and p.fyear=f.fyear-1;
quit;

proc sql;
    create table work.reg_raw as
    select c.gvkey, c.fyear, c.permno, c.sic3,
           c.crash, c.ncskew, c.duvol,
           p.oc_cjrs as oc_cjrs, p.ocsz as oc_sz, p.oc_msz as oc_msz,
           p.oc_cjrs67 as oc_cjrs67, p.ocsz_med as oc_sz_med,
           p.ocsz_level as oc_sz_level,
           p.oc_cjrs_nolook as oc_cjrs_nolook,
           p.option_available as option_available_lag,
           p.oc_msz_strict as oc_msz_strict,
           p.oc_msz_med as oc_msz_med, p.oc_msz_level as oc_msz_level,
           p.dturnover, p.ncskew as ncskew_lag, p.sigma as sigma_lag,
           p.ret as ret_lag, p.size as size_lag, p.mb as mb_lag,
           p.lev as lev_lag, p.roa as roa_lag, p.inc_stk as inc_stk_lag,
           p.inc_opt as inc_opt_lag, p.opaque as opaque_lag,
           p.opaque_roa as opaque_roa_lag
    from work.annual_vars as c
      inner join work.exec_ceo as ceo on c.gvkey=ceo.gvkey and c.fyear=ceo.year
      left join work.annual_vars as p on c.gvkey=p.gvkey and p.fyear=c.fyear-1
    where c.fyear between 1993 and 2015 and c.yearend_price>=1;
quit;
data work.reg;
    set work.reg_raw;
    opaque2_lag=opaque_lag*opaque_lag;
    opaque_roa2_lag=opaque_roa_lag*opaque_roa_lag;
    label crash='CRASH'
          ncskew='NCSKEW'
          duvol='DUVOL'
          oc_cjrs='OC CJRS (t-1)'
          oc_sz='OC SZ (t-1)'
          oc_msz='OC MSZ (t-1)'
          oc_msz_strict='OC MSZ strict history (t-1)'
          dturnover='DTURNOVER (t-1)'
          ncskew_lag='NCSKEW (t-1)'
          sigma_lag='SIGMA (t-1)'
          ret_lag='RET (t-1) mean W x 100'
          size_lag='SIZE (t-1)'
          mb_lag='MB (t-1)'
          lev_lag='LEV (t-1)'
          roa_lag='ROA (t-1)'
          inc_stk_lag='INCENTIVE STK (t-1)'
          inc_opt_lag='INCENTIVE OPT (t-1)'
          opaque_lag='OPAQUE (t-1)'
          opaque2_lag='OPAQUE squared (t-1)';
run;

proc sql noprint;
    create table work.reg_duplicate_keys as
    select gvkey, fyear, count(*) as n
    from work.reg group by gvkey, fyear having calculated n>1;
    select count(*) into :reg_duplicate_n trimmed from work.reg_duplicate_keys;
quit;
data _null_;
    if input(symget('reg_duplicate_n'),best32.) ne 0 then do;
        put 'ERROR: Final analysis file has duplicate GVKEY-fiscal-year keys.';
        abort abend;
    end;
    put 'NOTE: Final duplicate GVKEY-fiscal-year keys=0';
run;
proc sort data=work.reg out=work.reg_key;
    by gvkey fyear;
run;
proc sql;
    select count(*) as output_rows, count(distinct gvkey) as firms,
           min(fyear) as first_fyear, max(fyear) as last_fyear
    from work.reg_key;
    select fyear, count(*) as ceo_firmyears,
       sum(not missing(crash)) as crash_available,
       sum(not missing(ncskew)) as ncskew_available,
       sum(not missing(duvol)) as duvol_available
    from work.reg_key group by fyear order by fyear;
    select sum(not missing(crash) and not missing(oc_cjrs) and not missing(dturnover)
        and not missing(ncskew_lag) and not missing(sigma_lag) and not missing(ret_lag)
        and not missing(size_lag) and not missing(mb_lag) and not missing(lev_lag)
        and not missing(roa_lag) and not missing(inc_stk_lag) and not missing(inc_opt_lag)
        and not missing(opaque_lag) and not missing(opaque2_lag) and not missing(sic3)) as cc_crash_cjrs,
      sum(not missing(crash) and not missing(oc_sz) and not missing(dturnover)
        and not missing(ncskew_lag) and not missing(sigma_lag) and not missing(ret_lag)
        and not missing(size_lag) and not missing(mb_lag) and not missing(lev_lag)
        and not missing(roa_lag) and not missing(inc_stk_lag) and not missing(inc_opt_lag)
        and not missing(opaque_lag) and not missing(opaque2_lag) and not missing(sic3)) as cc_crash_sz
    from work.reg_key;
quit;

libname out "data";
data out.reg(label='CEO crash-risk firm-year analysis data');
    set work.reg_key;
run;
proc contents data=out.reg varnum;
run;
