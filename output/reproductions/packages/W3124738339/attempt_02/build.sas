options errorabend nodate nonumber nocenter linesize=160;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ex  "%sysget(ACCTREPL_SAS_ROOT)/comp/execcomp" access=readonly;
libname cr  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname cc  "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname ib  "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname ap  "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname tf  "%sysget(ACCTREPL_SAS_ROOT)/tfn/s34" access=readonly;
libname sd  "%sysget(ACCTREPL_SAS_ROOT)/tfn/sdc_ma" access=readonly;
libname out "data/ceo_tenure";

/* The accounting construction window includes both lag years and t+1. */
data funda_raw;
    set comp.funda(keep=gvkey datadate fyear indfmt consol popsrc datafmt curcd
        at ceq che csho dlc dltt emp ib ni oancf ppegt revt sale seq xad xrd xsga sich prcc_f
        where=(fyear>=1987 and fyear<=2011 and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
    if missing(gvkey) or missing(datadate) or missing(fyear) then delete;
run;

proc sql;
    create table funda_dups as
    select fyear, count(*) as key_groups, count(distinct gvkey) as firms,
           sum(nkey>1) as duplicate_keys
    from (select gvkey,fyear,count(*) as nkey from funda_raw group by gvkey,fyear)
    group by fyear;
    create table funda as
    select a.* from funda_raw as a inner join
        (select gvkey,fyear from funda_raw group by gvkey,fyear having count(*)=1) as b
    on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;
title 'Unique annual Compustat rows after INDL/C/D/STD screen';
proc print data=funda_dups noobs; run;

proc sql;
    create table panel0 as
    select c.*, p.datadate as dt1, p.curcd as cur1, p.at as at1, p.ceq as ceq1, p.che as che1,
           p.csho as csho1, p.dlc as dlc1, p.dltt as dltt1, p.emp as emp1, p.ib as ib1,
           p.ni as ni1, p.oancf as cfo1, p.ppegt as ppe1, p.revt as revt1, p.sale as sale1,
           p.seq as seq1, p.xad as xad1, p.xrd as xrd1, p.xsga as xsga1, p.prcc_f as prcc1,
           q.datadate as dt2, q.curcd as cur2, q.at as at2, q.sale as sale2,
           r.datadate as dt3, r.curcd as cur3, r.at as at3, r.oancf as cfo3,
           c.fyear as fyear0
    from funda as c
    left join funda as p on c.gvkey=p.gvkey and p.fyear=c.fyear-1
    left join funda as q on c.gvkey=q.gvkey and q.fyear=c.fyear-2
    left join funda as r on c.gvkey=r.gvkey and r.fyear=c.fyear+1
    where c.fyear>=1992 and c.fyear<=2010;
quit;

data panel;
    set panel0;
    length sic2 8;
    if sich>=1000 then sic2=floor(sich/100);
    startdt=dt1+1;
    format startdt date9.;
run;

data eq1;
    set panel;
    if missing(sic2) or missing(curcd) or missing(cur1) or missing(cur2) or missing(cur3) then delete;
    if curcd ne cur1 or cur1 ne cur2 or cur2 ne cur3 then delete;
    if not(at>0 and at1>0 and at2>0) then delete;
    if nmiss(ib,oancf,cfo1,cfo3,revt,revt1,ppe1)>0 then delete;
    acc1=(ib-oancf)/at1;
    cfo_l=cfo1/at2;
    cfo_c=oancf/at1;
    cfo_f=cfo3/at;
    drev=(revt-revt1)/at1;
    ppe=ppe1/at1;
    if nmiss(acc1,cfo_l,cfo_c,cfo_f,drev,ppe)=0;
    keep gvkey fyear sic2 acc1 cfo_l cfo_c cfo_f drev ppe;
run;
proc sort data=eq1; by sic2 fyear gvkey; run;
proc sql;
    create table eq1_n as select sic2,fyear,count(*) as n from eq1 group by sic2,fyear;
    create table eq1_good as select a.* from eq1 as a inner join eq1_n as b
        on a.sic2=b.sic2 and a.fyear=b.fyear where b.n>=10;
    create table eq1_attr as select fyear,count(*) as complete_rows,
        sum(sic2 ne .) as classified_rows from eq1 group by fyear;
    create table eq1_grp as select fyear,count(*) as groups,count(n) as observed_groups,
        sum(n>=10) as fit_groups,sum(n<10) as below10 from eq1_n group by fyear;
quit;
title 'Equation 1 eligible firm-years by year'; proc print data=eq1_attr noobs; run;
title 'Equation 1 industry-year group counts'; proc print data=eq1_grp noobs; run;
proc reg data=eq1_good outest=eq1_est noprint;
    by sic2 fyear;
    model acc1=cfo_l cfo_c cfo_f drev ppe;
    output out=eq1_resid r=da_resid;
run;
quit;
proc sql;
    create table eq1_fit as select sic2,fyear,count(*) as residual_rows,
        sum(da_resid ne .) as nonmissing_resid from eq1_resid group by sic2,fyear;
    create table eq1_out as select a.gvkey,a.fyear,a.da_resid
    from eq1_resid as a inner join eq1_fit as b on a.sic2=b.sic2 and a.fyear=b.fyear
    where b.nonmissing_resid=b.residual_rows;
quit;

data eq2;
    set panel;
    if missing(sic2) or missing(curcd) or missing(cur1) or curcd ne cur1 then delete;
    if not(at1>0) or missing(sale1) then delete;
    if missing(xsga) then delete;
    if not missing(xrd) and not missing(xad) then disexp=sum(xrd,xad,xsga);
    else if missing(xrd) and missing(xad) then disexp=xsga;
    else disexp=.;
    if missing(disexp) then delete;
    invat=1/at1;
    sales_l=sale1/at1;
    dise=disexp/at1;
    if nmiss(dise,invat,sales_l)=0;
    keep gvkey fyear sic2 dise invat sales_l;
run;
proc sort data=eq2; by sic2 fyear gvkey; run;
proc sql;
    create table eq2_n as select sic2,fyear,count(*) as n from eq2 group by sic2,fyear;
    create table eq2_good as select a.* from eq2 as a inner join eq2_n as b
        on a.sic2=b.sic2 and a.fyear=b.fyear where b.n>=10;
    create table eq2_attr as select fyear,count(*) as complete_rows from eq2 group by fyear;
    create table eq2_grp as select fyear,count(*) as groups,sum(n>=10) as fit_groups,
        sum(n<10) as below10 from eq2_n group by fyear;
quit;
title 'Equation 2 eligible firm-years by year'; proc print data=eq2_attr noobs; run;
title 'Equation 2 industry-year group counts'; proc print data=eq2_grp noobs; run;
proc reg data=eq2_good outest=eq2_est noprint;
    by sic2 fyear;
    model dise=invat sales_l;
    output out=eq2_resid r=adexp_resid;
run;
quit;
proc sql;
    create table eq2_fit as select sic2,fyear,count(*) as residual_rows,
        sum(adexp_resid ne .) as nonmissing_resid from eq2_resid group by sic2,fyear;
    create table eq2_out as select a.gvkey,a.fyear,a.adexp_resid
    from eq2_resid as a inner join eq2_fit as b on a.sic2=b.sic2 and a.fyear=b.fyear
    where b.nonmissing_resid=b.residual_rows;
quit;

/* Alternative only: treat each missing R&D/advertising component as zero when SG&A is observed. */
data eq2alt;
    set panel;
    if missing(sic2) or missing(curcd) or missing(cur1) or curcd ne cur1 then delete;
    if not(at1>0) or missing(sale1) or missing(xsga) then delete;
    disexp_alt=sum(xrd,xad,xsga);
    invat=1/at1;
    sales_l=sale1/at1;
    dise_alt=disexp_alt/at1;
    if nmiss(dise_alt,invat,sales_l)=0;
    keep gvkey fyear sic2 dise_alt invat sales_l;
run;
proc sort data=eq2alt; by sic2 fyear gvkey; run;
proc sql;
    create table eq2alt_n as select sic2,fyear,count(*) as n from eq2alt group by sic2,fyear;
    create table eq2alt_good as select a.* from eq2alt as a inner join eq2alt_n as b
        on a.sic2=b.sic2 and a.fyear=b.fyear where b.n>=10;
quit;
proc reg data=eq2alt_good outest=eq2alt_est noprint;
    by sic2 fyear;
    model dise_alt=invat sales_l;
    output out=eq2alt_resid r=adexp_alt_resid;
run;
quit;
proc sql;
    create table eq2alt_out as select gvkey,fyear,adexp_alt_resid from eq2alt_resid;
quit;

/* One unambiguous current CEO per firm and year; lag data are for that person. */
data exraw;
    set ex.anncomp(keep=gvkey execid year ceoann age becameceo leftofc
        shrown_tot_pct shrown_tot shrown_excl_opts shrown_excl_opts_pct
        where=(year>=1991 and year<=2010));
    if missing(gvkey) or missing(execid) or missing(year) then delete;
run;
proc sql;
    create table exgrp as select gvkey,execid,year,
        count(*) as n_obs,
        count(ceoann) as n_ceoann,count(distinct upcase(strip(ceoann))) as ndist_ceoann,
        count(age) as n_age,
        min(age) as age_lo,max(age) as age_hi,
        count(becameceo) as n_bceo,
        min(becameceo) as bceo_lo,max(becameceo) as bceo_hi,
        count(leftofc) as n_left,
        min(leftofc) as left_lo,max(leftofc) as left_hi,
        count(shrown_tot_pct) as n_totpct,
        min(shrown_tot_pct) as totpct_lo,max(shrown_tot_pct) as totpct_hi,
        count(shrown_tot) as n_totamt,
        min(shrown_tot) as totamt_lo,max(shrown_tot) as totamt_hi,
        count(shrown_excl_opts) as n_exclamt,
        min(shrown_excl_opts) as exclamt_lo,max(shrown_excl_opts) as exclamt_hi,
        count(shrown_excl_opts_pct) as n_exclpct,
        min(shrown_excl_opts_pct) as exclpct_lo,max(shrown_excl_opts_pct) as exclpct_hi
    from exraw group by gvkey,execid,year;
quit;
data exscreen;
    set exgrp;
    consistent=(n_ceoann=0 or (n_ceoann=n_obs and ndist_ceoann=1)) and
       (n_age=0 or (n_age=n_obs and age_lo=age_hi)) and
       (n_bceo=0 or (n_bceo=n_obs and bceo_lo=bceo_hi)) and
       (n_left=0 or (n_left=n_obs and left_lo=left_hi)) and
       (n_totpct=0 or (n_totpct=n_obs and totpct_lo=totpct_hi)) and
       (n_totamt=0 or (n_totamt=n_obs and totamt_lo=totamt_hi)) and
       (n_exclamt=0 or (n_exclamt=n_obs and exclamt_lo=exclamt_hi)) and
       (n_exclpct=0 or (n_exclpct=n_obs and exclpct_lo=exclpct_hi));
run;
proc sql;
    create table exconf as select year,count(*) as exec_firm_years,
        sum(n_obs>1) as duplicate_groups,sum(consistent=0) as rejected_groups,
        sum(consistent=1 and n_obs>1) as retained_duplicate_groups
    from exscreen group by year;
quit;
title 'ExecuComp duplicate and missing-pattern conflict screen'; proc print data=exconf noobs; run;
data exone;
    set exscreen;
    if consistent;
    age=age_lo; becameceo=bceo_lo; leftofc=left_lo;
    shrown_tot_pct=totpct_lo; shrown_tot=totamt_lo;
    shrown_excl_opts=exclamt_lo; shrown_excl_opts_pct=exclpct_lo;
    keep gvkey execid year age becameceo leftofc shrown_tot_pct shrown_tot shrown_excl_opts shrown_excl_opts_pct;
run;
proc sql;
    create table ceo_ids as select distinct gvkey,year,execid from exraw
    where upcase(strip(ceoann))='CEO';
    create table ceo_n as select gvkey,year,count(*) as n
    from ceo_ids group by gvkey,year;
    create table ceo1 as select e.gvkey,e.execid,e.year,e.becameceo,e.age,e.leftofc,
        e.shrown_tot_pct,e.shrown_tot,e.shrown_excl_opts,e.shrown_excl_opts_pct
    from ceo_ids as c inner join ceo_n as n on c.gvkey=n.gvkey and c.year=n.year and n.n=1
    inner join exone as e on c.gvkey=e.gvkey and c.execid=e.execid and c.year=e.year;
    create table exlatest as
    select c.gvkey,c.year,c.execid,max(p.year) as prior_year
    from ceo1 as c left join exone as p on c.gvkey=p.gvkey and c.execid=p.execid and p.year<c.year
    group by c.gvkey,c.year,c.execid;
    create table exlag as
    select c.gvkey,c.year,c.execid,p.age as age_prior,p.shrown_excl_opts_pct as own_prior_pct,
        p.shrown_excl_opts as own_prior_amt,p.shrown_tot_pct as tot_prior_pct,
        p.shrown_tot as tot_prior_amt,l.age as age_latest,l.shrown_excl_opts_pct as own_latest_pct,
        l.shrown_excl_opts as own_latest_amt
    from ceo1 as c
    left join exone as p on c.gvkey=p.gvkey and c.execid=p.execid and p.year=c.year-1
    left join exlatest as x on c.gvkey=x.gvkey and c.year=x.year and c.execid=x.execid
    left join exone as l on x.gvkey=l.gvkey and x.execid=l.execid and x.prior_year=l.year;
    create table comp_periods as select c.gvkey,c.fyear,c.datadate,p.datadate as dtprev
    from funda as c left join funda as p on c.gvkey=p.gvkey and p.fyear=c.fyear-1;
    create table first_period as select gvkey,min(datadate) as first_dt format=date9.
        from funda group by gvkey;
    create table start_match as
    select c.gvkey,c.year,c.execid,c.becameceo,max(p.fyear) as start_fyear,count(p.fyear) as nstart
    from ceo1 as c left join comp_periods as p on c.gvkey=p.gvkey and c.becameceo>p.dtprev
        and c.becameceo<=p.datadate
    group by c.gvkey,c.year,c.execid,c.becameceo;
quit;

/* CRSP/Compustat dated links; special missing endpoints are open bounds. */
data ccm0;
    set cc.ccmxpf_linktable(keep=gvkey linkprim linktype lpermno linkdt linkenddt);
    if linktype in ('LC','LU') and linkprim in ('P','C') and not missing(gvkey) and not missing(lpermno);
run;
proc sql;
    create table first_crsp as
    select l.gvkey,min(m.date) as first_crsp_dt format=date9.
    from ccm0 as l inner join cr.msf as m on l.lpermno=m.permno
        and (missing(l.linkdt) or l.linkdt<=m.date)
        and (missing(l.linkenddt) or l.linkenddt>=m.date)
    where m.date<='31DEC2011'd
    group by l.gvkey;
quit;

/* Historical CUSIP-to-security and security-to-firm maps for 13F and SDC. */
data names;
    set cr.dsenames(keep=permno namedt nameendt ncusip shrcd exchcd permco);
    if not missing(ncusip) then do;
        cus8=substr(strip(ncusip),1,8);
        cus6=substr(strip(ncusip),1,6);
    end;
    else do; cus8=''; cus6=''; end;
    if not missing(permno) and lengthn(cus8)=8;
run;

/* Select each manager's first vendor file vintage for each report quarter. */
data hold0;
    set tf.s34(keep=fdate rdate mgrno cusip shares shrout1 shrout2 typecode stkcd exchcd
        where=(rdate>='31DEC1990'd and rdate<='31DEC2010'd));
    if missing(fdate) or missing(rdate) or missing(mgrno) then delete;
    if rdate ne intnx('month',rdate,0,'end') then delete;
    if month(rdate) not in (3,6,9,12) then delete;
    if not missing(cusip) then cus8=substr(strip(cusip),1,8);
    else cus8='';
run;
proc sql;
    create table hfirst as select a.* from hold0 as a inner join
        (select mgrno,rdate,min(fdate) as firstf from hold0 group by mgrno,rdate) as b
    on a.mgrno=b.mgrno and a.rdate=b.rdate and a.fdate=b.firstf;
    create table husable as select * from hfirst where lengthn(cus8)=8 and shares>0;
    create table hdup as select mgrno,rdate,fdate,cus8,count(*) as n,
        max(shares) as maxshares from husable group by mgrno,rdate,fdate,cus8;
    create table hpos as select *, (n>1) as duplicate_position,
        case when n=1 then maxshares else . end as pos_shares from hdup;
quit;

/* Date-effective CRSP common-share issue map, counting ambiguity before use. */
proc sql;
    create table hsec as
    select h.mgrno,h.rdate,h.fdate,h.cus8,h.pos_shares,d.permno
    from hpos as h inner join names as d on h.cus8=d.cus8 and d.shrcd in (10,11)
        and d.namedt<=h.rdate and (missing(d.nameendt) or d.nameendt>=h.rdate)
    where h.duplicate_position=0;
    create table hsec_n as select mgrno,rdate,fdate,cus8,count(distinct permno) as nperm
        from hsec group by mgrno,rdate,fdate,cus8;
    create table hfirm as
    select distinct s.mgrno,s.rdate,s.fdate,s.cus8,s.pos_shares,s.permno,l.gvkey
    from hsec as s inner join hsec_n as n on s.mgrno=n.mgrno and s.rdate=n.rdate
        and s.fdate=n.fdate and s.cus8=n.cus8 and n.nperm=1
    inner join ccm0 as l on s.permno=l.lpermno
        and (missing(l.linkdt) or l.linkdt<=s.rdate)
        and (missing(l.linkenddt) or l.linkenddt>=s.rdate);
    create table hfirm_n as select mgrno,rdate,fdate,cus8,count(distinct gvkey) as ngv
        from hfirm group by mgrno,rdate,fdate,cus8;
    create table hmap0 as select a.* from hfirm as a inner join hfirm_n as b
        on a.mgrno=b.mgrno and a.rdate=b.rdate and a.fdate=b.fdate and a.cus8=b.cus8
    where b.ngv=1;
quit;

/* Put all S34 shares on the report-date basis, then sum numerator and CRSP denominator separately. */
proc sql;
    create table hmap as
    select h.gvkey,h.mgrno,h.rdate,h.fdate,h.cus8,h.permno,h.pos_shares,
           mr.cfacshr as fac_r,mf.cfacshr as fac_f,
           case when mr.cfacshr>0 and mf.cfacshr>0 then h.pos_shares*mf.cfacshr/mr.cfacshr else . end as shares_r
    from hmap0 as h
    left join cr.msf as mr on h.permno=mr.permno and year(mr.date)=year(h.rdate) and month(mr.date)=month(h.rdate)
    left join cr.msf as mf on h.permno=mf.permno and year(mf.date)=year(h.fdate) and month(mf.date)=month(h.fdate);
    create table hnum0 as select gvkey,rdate,sum(shares_r) as held_shares,
        count(distinct mgrno) as linked_managers,
        sum(not missing(shares_r)) as valid_positions,
        sum(missing(shares_r)) as missing_factor_positions
        from hmap group by gvkey,rdate;
    create table hvman as select gvkey,rdate,count(distinct mgrno) as valid_managers
        from hmap where not missing(shares_r) group by gvkey,rdate;
    create table hnum as select a.*,b.valid_managers from hnum0 as a
        inner join hvman as b on a.gvkey=b.gvkey and a.rdate=b.rdate;
    create table csec as
    select distinct m.permno,m.date,intnx('month',m.date,0,'end') as rmonth format=date9.,
           m.shrout,m.cfacshr,d.permco,l.gvkey
    from cr.msf as m inner join names as d on m.permno=d.permno and d.shrcd in (10,11)
        and d.namedt<=m.date and (missing(d.nameendt) or d.nameendt>=m.date)
    inner join ccm0 as l on m.permno=l.lpermno
        and (missing(l.linkdt) or l.linkdt<=m.date)
        and (missing(l.linkenddt) or l.linkenddt>=m.date)
    where m.date between '31DEC1990'd and '31DEC2010'd and month(m.date) in (3,6,9,12) and m.shrout>0;
    create table csec_n as select permno,date,count(distinct gvkey) as ngv
        from csec group by permno,date;
    create table csec_one as select a.* from csec as a inner join csec_n as b
        on a.permno=b.permno and a.date=b.date where b.ngv=1;
    create table csec_issue as select permno,date,rmonth,gvkey,max(shrout) as shrout,
        count(distinct shrout) as shrout_values
        from csec_one group by permno,date,rmonth,gvkey;
    create table hden as select gvkey,rmonth,sum(shrout*1000) as total_shares,
        count(distinct permno) as issues from csec_issue group by gvkey,rmonth;
    create table inst_q as select n.gvkey,n.rdate,n.held_shares,d.total_shares,
        n.linked_managers,n.valid_managers,n.valid_positions,n.missing_factor_positions,d.issues,
        n.held_shares/d.total_shares as inst_own
    from hnum as n inner join hden as d on n.gvkey=d.gvkey
        and intnx('month',n.rdate,0,'end')=d.rmonth
    where d.total_shares>0 and n.valid_positions>0;
    create table hstat as select year(rdate) as report_year,count(*) as gvkey_quarters,
        sum(linked_managers) as manager_links,sum(valid_managers) as valid_managers,
        sum(valid_positions) as valid_positions,sum(missing_factor_positions) as missing_factor_positions,
        sum(held_shares) as holdings_shares,
        sum(total_shares) as denominator_shares,sum(inst_own>1) as ratios_over_one
    from inst_q group by calculated report_year;
quit;
data hstat;
    set hstat;
    format gvkey_quarters manager_links valid_managers valid_positions missing_factor_positions ratios_over_one comma14.0;
    format holdings_shares denominator_shares comma23.0;
run;
title 'First-version S34 holdings by report year, historical links and CRSP share denominators';
proc print data=hstat noobs; run;

/* Latest first-file report quarter represented by filings available by each actual fiscal-year start. */
proc sql;
    create table fy_start as select distinct gvkey,fyear,dt1 as start_dt from panel;
    create table fystart_unique as select distinct fyear,start_dt from fy_start;
    create table hreport as select rdate,min(fdate) as first_fdate format=date9.
        from hfirst group by rdate;
    create table fy_rep_date as select s.fyear,s.start_dt,max(h.rdate) as use_rdate format=date9.
        from fystart_unique as s inner join hreport as h on h.first_fdate<=s.start_dt and h.rdate<=s.start_dt
        group by s.fyear,s.start_dt;
    create table fy_rep as select s.gvkey,s.fyear,s.start_dt,r.use_rdate
        from fy_start as s inner join fy_rep_date as r on s.fyear=r.fyear and s.start_dt=r.start_dt;
    create table hfile as select gvkey,rdate,fdate,sum(shares_r) as held_shares,
        count(distinct mgrno) as managers,count(*) as positions
        from hmap where not missing(shares_r) group by gvkey,rdate,fdate;
    create table fy_num as select f.gvkey,f.fyear,f.start_dt,f.use_rdate,
        sum(h.held_shares) as held_shares,sum(h.managers) as managers,sum(h.positions) as positions
        from fy_rep as f inner join hfile as h on f.gvkey=h.gvkey and f.use_rdate=h.rdate
            and h.fdate<=f.start_dt
        group by f.gvkey,f.fyear,f.start_dt,f.use_rdate;
    create table inst_fy as select n.gvkey,n.fyear,n.start_dt,n.use_rdate,n.held_shares,d.total_shares,
        n.managers,n.positions,d.issues,n.held_shares/d.total_shares as inst_fy
    from fy_num as n inner join hden as d on n.gvkey=d.gvkey
        and intnx('month',n.use_rdate,0,'end')=d.rmonth where d.total_shares>0;
quit;

/* Aggregate the completed FORM descriptions before applying the event filter. */
data eventsrc;
    set sd.wrds_ma_details(keep=master_deal_no dateann dateeff form status acusip master_cusip
        where=((dateeff>='31DEC1990'd and dateeff<='31DEC2011'd) or
               (dateann>='31DEC1990'd and dateann<='31DEC2011'd)));
    if upcase(strip(status)) ne 'COMPLETED' then delete;
run;
title 'Completed SDC FORM categories in the observed event-date window';
proc freq data=eventsrc; tables form / missing; run;

/* SDC completed merger/acquisition forms; effective-date role links are primary. */
data events0;
    set eventsrc;
    length cus6 $6 role 8 evt 8 eventdt 8;
    if index(upcase(strip(form)),'ACQUISITION')=0 and index(upcase(strip(form)),'MERGER')=0 and
       index(upcase(strip(form)),'ACQ.')=0 then delete;
    if index(upcase(strip(form)),'BUYBACK')>0 or index(upcase(strip(form)),'REPURCHASE')>0 or
       index(upcase(strip(form)),'EXCHANGE OFFER')>0 or index(upcase(strip(form)),'RECAPITALIZATION')>0 then delete;
    if not missing(dateeff) then do;
        eventdt=dateeff; evt=1; role=1; cus6=strip(acusip); if not missing(cus6) then output;
        role=2; cus6=strip(master_cusip); if not missing(cus6) then output;
    end;
    if not missing(dateann) then do;
        eventdt=dateann; evt=2; role=1; cus6=strip(acusip); if not missing(cus6) then output;
        role=2; cus6=strip(master_cusip); if not missing(cus6) then output;
    end;
    keep master_deal_no eventdt evt role cus6 form;
run;
proc sql;
    create table event_map0 as
    select e.master_deal_no,e.eventdt,e.evt,e.role,e.cus6,e.form,d.permno,l.gvkey
    from events0 as e inner join names as d on e.cus6=d.cus6 and d.shrcd in (10,11)
        and d.namedt<=e.eventdt and (missing(d.nameendt) or d.nameendt>=e.eventdt)
    inner join ccm0 as l on d.permno=l.lpermno and (missing(l.linkdt) or l.linkdt<=e.eventdt)
        and (missing(l.linkenddt) or l.linkenddt>=e.eventdt);
    create table event_links as select distinct master_deal_no,eventdt,evt,role,cus6,form,gvkey
        from event_map0;
    create table event_amb as select master_deal_no,eventdt,evt,role,cus6,count(distinct gvkey) as ngv
        from event_links group by master_deal_no,eventdt,evt,role,cus6;
    create table event_one as select e.* from event_links as e inner join event_amb as a
        on e.master_deal_no=a.master_deal_no and e.eventdt=a.eventdt and e.evt=a.evt
        and e.role=a.role and e.cus6=a.cus6 where a.ngv=1;
    create table event_eff_fy as select e.*,p.fyear from event_one as e inner join panel as p
        on e.gvkey=p.gvkey and e.evt=1 and e.eventdt>p.dt1 and e.eventdt<=p.datadate;
    create table event_ann_fy as select e.*,p.fyear from event_one as e inner join panel as p
        on e.gvkey=p.gvkey and e.evt=2 and year(e.eventdt)=year(p.datadate);
    create table ma_fy as select gvkey,fyear,
        max(evt=1) as ma_eff_any,max(evt=1 and role=1) as ma_eff_acq,max(evt=1 and role=2) as ma_eff_tgt,
        max(evt=2) as ma_ann_any,max(evt=2 and role=1) as ma_ann_acq,max(evt=2 and role=2) as ma_ann_tgt
    from (select * from event_eff_fy union all select * from event_ann_fy)
    group by gvkey,fyear;
    create table event_summary as select evt,role,count(*) as unique_event_links,
        count(distinct master_deal_no) as deals,count(distinct gvkey) as firms
    from event_one group by evt,role;
    create table event_diag as
    select e.evt,e.role,count(*) as source_role_rows,
        count(distinct e.master_deal_no) as source_deals,
        sum(a.ngv=1) as one_firm_links,sum(a.ngv>1) as ambiguous_links,
        sum(missing(a.ngv)) as unmatched_rows
    from events0 as e left join event_amb as a on e.master_deal_no=a.master_deal_no
        and e.eventdt=a.eventdt and e.evt=a.evt and e.role=a.role and e.cus6=a.cus6
    group by e.evt,e.role;
quit;
title 'Unique date-effective SDC merger/acquisition role links'; proc print data=event_summary noobs; run;
title 'SDC merger/acquisition filtered role link attrition'; proc print data=event_diag noobs; run;

/* Twelve STATPERS months of annual EPS analyst following; score 1 is primary. */
data ibraw;
    set ib.statsum_epsus(keep=ticker cusip statpers measure fiscalp fpi numest usfirm fpedats estflag
        where=(statpers>='01JAN1987'd and statpers<='31DEC2011'd and measure='EPS' and fiscalp='ANN' and fpi='1'
               and estflag='P' and usfirm=1));
    if missing(ticker) or missing(statpers) or missing(numest) then delete;
run;
proc sql;
    create table ibmap0 as
    select b.ticker,b.cusip,b.statpers,b.fpedats,b.numest,h.permno,h.score,h.ncusip,l.gvkey
    from ibraw as b inner join ap.ibcrsphist as h on b.ticker=h.ticker
        and h.sdate<=b.statpers and (missing(h.edate) or h.edate>=b.statpers)
    inner join ccm0 as l on h.permno=l.lpermno
        and (missing(l.linkdt) or l.linkdt<=b.statpers)
        and (missing(l.linkenddt) or l.linkenddt>=b.statpers)
    where h.score between 1 and 6 and (missing(b.cusip) or missing(h.ncusip) or strip(b.cusip)=strip(h.ncusip));
    create table ibscore1 as select distinct gvkey,ticker,statpers,numest,fpedats
        from ibmap0 where score=1;
    create table ibscore1f as select * from ibscore1
        where fpedats>=statpers and fpedats<=intnx('month',statpers,12,'same');
    create table ibmonth as select gvkey,year(statpers) as calyear,month(statpers) as mon,
        max(numest) as numest,count(distinct ticker) as tickers,count(*) as links
    from ibscore1 group by gvkey,calculated calyear,calculated mon;
    create table ibyear as select gvkey,calyear,mean(numest) as analysts,
        count(*) as months
    from ibmonth group by gvkey,calyear having count(*)=12;
    create table ibmonth_fp as select gvkey,year(statpers) as calyear,month(statpers) as mon,
        max(numest) as numest from ibscore1f group by gvkey,calculated calyear,calculated mon;
    create table ibyear_fp as select gvkey,calyear,mean(numest) as analysts_fp,count(*) as months_fp
        from ibmonth_fp group by gvkey,calyear having count(*)=12;
    create table ibloose as select calyear,count(*) as firm_years,sum(months) as observed_months
    from (select gvkey,calyear,count(*) as months from ibmonth group by gvkey,calyear having count(*) between 1 and 11)
    group by calyear;
    create table ibsummary as select year(statpers) as calyear,count(*) as source_rows,
        count(distinct ticker) as tickers,count(distinct statpers) as statpers_dates
    from ibraw group by calculated calyear;
quit;
title 'I/B/E/S annual EPS monthly records after primary historical link'; proc print data=ibsummary noobs; run;
title 'I/B/E/S incomplete 12-month analyst-following histories'; proc print data=ibloose noobs; run;

/* Assemble the original-period firm-year panel and preserve one-row-per-key flags. */
proc sql;
    create table analysis0 as
    select p.*,e.execid,e.becameceo,e.age as age_current,s.start_fyear,s.nstart,
        x.age_prior,x.own_prior_pct,x.own_prior_amt,x.tot_prior_pct,x.tot_prior_amt,
        x.age_latest,x.own_latest_pct,x.own_latest_amt,
        fp.first_dt,f.first_crsp_dt,ma.ma_eff_any,ma.ma_eff_acq,ma.ma_eff_tgt,ma.ma_ann_any,ma.ma_ann_acq,ma.ma_ann_tgt,
        ih.inst_own,ia.inst_fy,ib.analysts,ix.analysts_fp
    from panel as p
    left join ceo1 as e on p.gvkey=e.gvkey and p.fyear=e.year
    left join start_match as s on e.gvkey=s.gvkey and e.year=s.year and e.execid=s.execid
    left join first_period as fp on p.gvkey=fp.gvkey
    left join exlag as x on e.gvkey=x.gvkey and e.year=x.year and e.execid=x.execid
    left join first_crsp as f on p.gvkey=f.gvkey
    left join ma_fy as ma on p.gvkey=ma.gvkey and p.fyear=ma.fyear
    left join inst_q as ih on p.gvkey=ih.gvkey and year(p.datadate)-1=year(ih.rdate)
        and month(ih.rdate)=12 and day(ih.rdate)=31
    left join inst_fy as ia on p.gvkey=ia.gvkey and p.fyear=ia.fyear
    left join ibyear as ib on p.gvkey=ib.gvkey and year(p.datadate)=ib.calyear
    left join ibyear_fp as ix on p.gvkey=ix.gvkey and year(p.datadate)=ix.calyear;
quit;

data analysis1;
    set analysis0;
    length early early_cal own_alt own_latest inst_own_ratio 8;
    if nstart=1 and not missing(start_fyear) then do;
        early=(fyear-start_fyear>=0 and fyear-start_fyear<=2);
    end;
    else if not missing(becameceo) and not missing(first_dt) and becameceo<=first_dt then early=0;
    else early=.;
    if not missing(becameceo) and becameceo<=datadate then do;
        early_cal=(year(datadate)-year(becameceo)>=0 and year(datadate)-year(becameceo)<=2);
    end;
    else early_cal=.;
    if not missing(own_prior_pct) then ceo_own=own_prior_pct/100;
    else ceo_own=.;
    if not missing(tot_prior_pct) then own_total_pct=tot_prior_pct/100; else own_total_pct=.;
    if not missing(own_prior_amt) and csho1>0 then own_alt=own_prior_amt/(csho1*1000);
    else own_alt=.;
    if not missing(tot_prior_amt) and csho1>0 then own_total_amt=tot_prior_amt/(csho1*1000); else own_total_amt=.;
    if not missing(own_latest_pct) then own_latest=own_latest_pct/100;
    else own_latest=.;
    ceo_age=age_prior;
    if not missing(age_prior) then ceo_age_proxy=age_prior;
    else if not missing(age_current) then ceo_age_proxy=age_current-1;
    else ceo_age_proxy=.;
    if first_crsp_dt ne . then firmage=year(datadate)-year(first_crsp_dt);
    else firmage=.;
    marketeq=csho1*prcc1;
    if marketeq>0 and cur1='USD' then ln_mve=log(marketeq); else ln_mve=.;
    if not missing(marketeq) and marketeq>0 and not missing(ceq1) and ceq1>0 and not missing(cur1) then mb_ratio=marketeq/ceq1;
    else mb_ratio=.;
    if not missing(marketeq) and marketeq>0 and not missing(seq1) and seq1>0 and not missing(cur1) then mb_seq=marketeq/seq1;
    else mb_seq=.;
    if at1>0 and not missing(dlc1) and not missing(dltt1) then leverage=(dlc1+dltt1)/at1; else leverage=.;
    if at1>0 and not missing(ib) and curcd=cur1 then roa=ib/at1; else roa=.;
    if not missing(ni) then loss=(ni<0); else loss=.;
    if at1>0 and not missing(oancf) and curcd=cur1 then cfo=oancf/at1; else cfo=.;
    if at1>0 and not missing(ib1) and not missing(cfo1) and cur1=cur2 then lagacc=(ib1-cfo1)/at1; else lagacc=.;
    if not missing(seq1) and not missing(che1) and not missing(dlc1) and not missing(dltt1) and not missing(sale1) and sale1 ne 0 then
        lagnoa=(seq1-che1+dlc1+dltt1)/sale1; else lagnoa=.;
    if not missing(seq1) and not missing(che1) and not missing(dlc1) and not missing(dltt1) and not missing(sale2) and sale2 ne 0 and cur1=cur2 then
        lagnoa_alt=(seq1-che1+dlc1+dltt1)/sale2; else lagnoa_alt=.;
    if at1>0 and not missing(at) and curcd=cur1 then assetgrowth=(at-at1)/at1; else assetgrowth=.;
    if emp1>0 and not missing(emp) then empgrowth=(emp-emp1)/emp1; else empgrowth=.;
    if sich>=1000 then litigation=(sich>=2833 and sich<=2836) or (sich>=3570 and sich<=3577) or
       (sich>=3600 and sich<=3674) or (sich>=5200 and sich<=5961) or (sich>=7370 and sich<=7374);
    else litigation=.;
    if missing(ma_eff_any) then ma_eff_any=0;
    if missing(ma_eff_acq) then ma_eff_acq=0;
    if missing(ma_eff_tgt) then ma_eff_tgt=0;
    if missing(ma_ann_any) then ma_ann_any=0;
    if missing(ma_ann_acq) then ma_ann_acq=0;
    if missing(ma_ann_tgt) then ma_ann_tgt=0;
    if not missing(csho1) and csho1>0 and not missing(csho) and curcd=cur1 then share_issue=((csho-csho1)/csho1>=0.10); else share_issue=.;
    if not missing(dltt1) and dltt1>0 and not missing(dltt) and curcd=cur1 then debt_issue=((dltt-dltt1)/dltt1>=0.20); else debt_issue=.;
    if not missing(first_crsp_dt) then new_crsp=(year(first_crsp_dt)=year(datadate)); else new_crsp=.;
    if ma_eff_any=1 then issuer=0;
    else if share_issue=1 or debt_issue=1 or new_crsp=1 then issuer=1;
    else if share_issue=0 and debt_issue=0 and new_crsp=0 then issuer=0;
    else issuer=.;
    if ma_ann_any=1 then issuer_ann=0;
    else if share_issue=1 or debt_issue=1 or new_crsp=1 then issuer_ann=1;
    else if share_issue=0 and debt_issue=0 and new_crsp=0 then issuer_ann=0;
    else issuer_ann=.;
    if ma_eff_acq=1 then issuer_acq=0;
    else if share_issue=1 or debt_issue=1 or new_crsp=1 then issuer_acq=1;
    else if share_issue=0 and debt_issue=0 and new_crsp=0 then issuer_acq=0;
    else issuer_acq=.;
    if ma_eff_tgt=1 then issuer_tgt=0;
    else if share_issue=1 or debt_issue=1 or new_crsp=1 then issuer_tgt=1;
    else if share_issue=0 and debt_issue=0 and new_crsp=0 then issuer_tgt=0;
    else issuer_tgt=.;
    inst_own_ratio=inst_own;
    fyear=fyear0;
run;

proc sql;
    create table analysis2 as
    select a.*,d.da_resid,e.adexp_resid,z.adexp_alt_resid
    from analysis1 as a
    left join eq1_out as d on a.gvkey=d.gvkey and a.fyear=d.fyear
    left join eq2_out as e on a.gvkey=e.gvkey and a.fyear=e.fyear
    left join eq2alt_out as z on a.gvkey=z.gvkey and a.fyear=z.fyear;
quit;
data analysis3;
    set analysis2;
    if not missing(da_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_own) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa)
       and not missing(assetgrowth) and not missing(empgrowth) then da_main=1; else da_main=0;
    if not missing(da_resid) and not missing(early) and not missing(own_alt) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_own) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa)
       and not missing(assetgrowth) and not missing(empgrowth) then da_own_alt=1; else da_own_alt=0;
    if not missing(adexp_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage) and not missing(roa)
       and not missing(firmage) and not missing(analysts) and not missing(assetgrowth) and not missing(empgrowth)
       then adexp_main=1; else adexp_main=0;
    if not missing(da_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_own) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa_alt)
       and not missing(assetgrowth) and not missing(empgrowth) then da_noa_alt=1; else da_noa_alt=0;
    if not missing(da_resid) and not missing(early_cal) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_own) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa)
       and not missing(assetgrowth) and not missing(empgrowth) then da_early_alt=1; else da_early_alt=0;
    if not missing(adexp_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage) and not missing(roa)
       and not missing(firmage) and not missing(analysts) and not missing(assetgrowth) and not missing(empgrowth)
       and not missing(own_alt) then adexp_own_alt=1; else adexp_own_alt=0;
    if not missing(adexp_resid) and not missing(early_cal) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage) and not missing(roa)
       and not missing(firmage) and not missing(analysts) and not missing(assetgrowth) and not missing(empgrowth)
       then adexp_early_alt=1; else adexp_early_alt=0;
    if not missing(adexp_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage) and not missing(roa)
       and not missing(firmage) and not missing(analysts_fp) and not missing(assetgrowth) and not missing(empgrowth)
       then adexp_fp_alt=1; else adexp_fp_alt=0;
    if not missing(da_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age_proxy)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_own) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa)
       and not missing(assetgrowth) and not missing(empgrowth) then da_age_proxy=1; else da_age_proxy=0;
    if not missing(adexp_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age_proxy)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage) and not missing(roa)
       and not missing(firmage) and not missing(analysts) and not missing(assetgrowth) and not missing(empgrowth)
       then adexp_age_proxy=1; else adexp_age_proxy=0;
    if not missing(adexp_alt_resid) and not missing(early) and not missing(ceo_own)
       and not missing(ceo_age) and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage)
       and not missing(roa) and not missing(firmage) and not missing(analysts) and not missing(assetgrowth)
       and not missing(empgrowth) then adexp_impute_alt=1; else adexp_impute_alt=0;
    if not missing(da_resid) and not missing(early) and not missing(ceo_own) and not missing(ceo_age)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_fy) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa)
       and not missing(assetgrowth) and not missing(empgrowth) then da_inst_alt=1; else da_inst_alt=0;
    if not missing(adexp_resid) and not missing(early) and not missing(own_latest) and not missing(age_latest)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(leverage) and not missing(roa)
       and not missing(firmage) and not missing(analysts) and not missing(assetgrowth) and not missing(empgrowth)
       then adexp_exec_alt=1; else adexp_exec_alt=0;
    if not missing(da_resid) and not missing(early) and not missing(own_latest) and not missing(age_latest)
       and not missing(ln_mve) and not missing(mb_ratio) and not missing(litigation) and not missing(leverage)
       and not missing(inst_own) and not missing(ma_eff_any) and not missing(issuer) and not missing(roa)
       and not missing(loss) and not missing(cfo) and not missing(lagacc) and not missing(lagnoa)
       and not missing(assetgrowth) and not missing(empgrowth) then da_exec_alt=1; else da_exec_alt=0;
    label da_resid='Discretionary accruals' adexp_resid='Abnormal discretionary expenses'
          early='Early years' early_cal='Early years, calendar timing'
          ceo_own='CEO ownership' own_alt='CEO ownership, options-excluded amount ratio'
          own_total_pct='CEO ownership, options-inclusive percentage' own_total_amt='CEO ownership, options-inclusive amount ratio'
          ceo_age='CEO age' ln_mve='Log market equity (USD millions)'
          mb_ratio='Market-to-book ratio (CEQ)' mb_seq='Market-to-book ratio (SEQ)' litigation='Litigation risk'
          leverage='Leverage' inst_own='Institutional ownership'
          ma_eff_any='Merger acquisition' issuer='Issuer' roa='Return on assets'
          loss='Loss' cfo='Cash flow from operations' lagacc='Lagged accruals'
          lagnoa='Lagged net operating assets' lagnoa_alt='Lagged net operating assets, alternate sales year'
          assetgrowth='Asset growth' empgrowth='Employment growth'
          firmage='Firm age on CRSP' analysts='Analyst following';
run;

proc sql;
    create table attrit as select fyear,count(*) as union_rows,
        sum(da_main) as da_n,sum(da_own_alt) as da_own_alt_n,sum(adexp_main) as adexp_n,sum(da_noa_alt) as da_noa_alt_n,
        sum(da_early_alt) as da_early_alt_n,sum(da_inst_alt) as da_inst_alt_n,
        sum(da_exec_alt) as da_exec_alt_n,sum(adexp_own_alt) as adexp_own_alt_n,
        sum(adexp_exec_alt) as adexp_exec_alt_n,
        sum(adexp_early_alt) as adexp_early_alt_n,
        sum(adexp_impute_alt) as adexp_impute_alt_n,
        sum(adexp_fp_alt) as adexp_fp_alt_n,
        sum(da_age_proxy) as da_age_proxy_n,sum(adexp_age_proxy) as adexp_age_proxy_n,
        sum(missing(inst_own)) as inst_missing,sum(ma_eff_any=1) as completed_ma_any,
        sum(missing(ceo_own)) as ceo_own_missing,sum(missing(analysts)) as analyst_missing
    from analysis3 group by fyear;
quit;
title 'Final sample eligibility and material missingness by fiscal year'; proc print data=attrit noobs; run;
proc sql;
    create table keycheck as select gvkey,fyear,count(*) as rows_per_key
        from analysis3 group by gvkey,fyear;
    create table keysum as select count(*) as firm_year_keys,sum(rows_per_key>1) as duplicate_keys,
        max(rows_per_key) as maximum_rows_per_key from keycheck;
quit;
title 'Firm-year output key check'; proc print data=keysum noobs; run;
data _null_;
    set keycheck;
    if rows_per_key>1 then abort cancel;
run;
title 'Final variable distributions for the union dataset';
proc means data=analysis3 n nmiss mean std p25 median p75;
    var da_resid adexp_resid early ceo_own ceo_age ln_mve mb_ratio leverage inst_own ma_eff_any issuer
        roa loss cfo lagacc lagnoa assetgrowth empgrowth firmage analysts;
run;
title 'Baseline DA outcome and beginning-asset denominator distribution; Compustat USD millions';
proc means data=analysis3(where=(da_main=1)) n nmiss mean std min p1 p5 p25 median p75 p95 p99 max;
    var da_resid at1 at2 at;
run;
title 'Baseline AD-expense outcome and beginning-asset denominator distribution; Compustat USD millions';
proc means data=analysis3(where=(adexp_main=1)) n nmiss mean std min p1 p5 p25 median p75 p95 p99 max;
    var adexp_resid at1 at2 at;
run;

data out.reg;
    set analysis3;
run;
