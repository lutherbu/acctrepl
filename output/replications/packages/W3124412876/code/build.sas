options errorabend nodate nonumber linesize=160 pagesize=80;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname wrds "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

/* The annual population is kept at one unique GVKEY-FYEAR before any join. */
data comp_src;
    set comp.funda(keep=gvkey datadate fyear fic curcd indfmt consol popsrc datafmt au sich
        at ppent ppegt csho prcc_f invt rect lt dltt dltis pi ib ni epspi revt sale oancf dlc ceq act lct
        where=(fyear between 1991 and 2006 and fic='USA' and indfmt='INDL'
               and consol='C' and popsrc='D' and datafmt='STD'));
    if curcd in ('USD','CAD');
run;

proc sql;
    create table comp_dups as
    select gvkey, fyear, count(*) as nrow
    from comp_src group by gvkey, fyear having calculated nrow>1;
    create table comp_key1 as
    select gvkey, fyear from comp_src group by gvkey, fyear having count(*)=1;
    create table comp_one as
    select a.* from comp_src as a inner join comp_key1 as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear;
quit;

title 'Compustat annual source and unique-key coverage';
proc sql;
    select fyear, curcd, count(*) as rows, count(distinct gvkey) as firms
    from comp_one group by fyear, curcd order by fyear, curcd;
    select fyear, count(*) as duplicate_gvkey_fyear_keys
    from comp_dups group by fyear order by fyear;
quit;
title;

data comp_usd;
    set comp_one;
    if curcd='USD';
    length audid $16;
    au=strip(au);
    au_num=input(au,?? best32.);
    auditor=.;
    audid='';
    if au in ('1','2','3','4','5','6','7','8') then auditor=1;
    else if au='9' then auditor=0;
    else if au ne '' and au_num ne 0 then auditor=0;
    if au='1' then audid='ANDERSEN';
    else if au in ('2','4') then audid='EY';
    else if au='3' then do;
        if datadate<'01JUL1998'd then audid='COOPERS';
        else audid='PWC';
    end;
    else if au='7' then do;
        if datadate<'01JUL1998'd then audid='PRICEW';
        else audid='PWC';
    end;
    else if au in ('5','8') then audid='DELOITTE';
    else if au='6' then audid='KPMG';
    else if au='9' then audid='OTHER';
    else if not missing(au_num) and au_num>=10 and au_num<=27 then audid=cats('SM',strip(au));
    if au='' or au_num=0 then do; auditor=.; audid=''; end;
    if sich>=100 and sich<=9899 then sic2=int(sich/100);
    else sic2=.;
    if at>0 and not missing(prcc_f) and prcc_f ne 0 and csho>0 then mve=abs(prcc_f)*csho;
    else mve=.;
    if not missing(mve) and mve>0 then size=log(mve);
    else size=.;
    if at>0 and not missing(ppent) then capint=ppent/at;
    else capint=.;
    if at>0 and nmiss(invt,rect)=0 then invrec=(invt+rect)/at;
    else invrec=.;
    if at>0 and not missing(lt) then leve=lt/at;
    else leve=.;
    if at>0 and not missing(ib) then roa=ib/at;
    else roa=.;
    loss_fs=.;
    if not missing(ib) and ib<0 then loss_fs=1;
    else if not missing(ib) and ib>0 then loss_fs=0;
    zmi_raw=.;
    if at>0 and lct>0 and nmiss(ni,lt,act)=0 then
        zmi_raw=-4.336-4.513*(ni/at)+5.679*(lt/at)+0.004*(act/lct);
    zmi_fund_raw=.;
    if at>0 and lct>0 and nmiss(ni,dlc,dltt,act)=0 then
        zmi_fund_raw=-4.336-4.513*(ni/at)+5.679*((dlc+dltt)/at)+0.004*(act/lct);
    roe=.; earnscale=.;
    if not missing(ib) and not missing(ceq) and ceq ne 0 then roe=ib/ceq;
    if at>0 and not missing(ib) then earnscale=ib/at;
run;

/* Exact fiscal-year joins preserve missing years instead of bridging them. */
proc sql;
    create table comp_wide as
    select a.*,
      b.datadate as datadate_l1 format=date9., b.ib as ib_l1, b.ceq as ceq_l1,
      b.at as at_l1, b.dltis as dltis_l1, b.dltt as dltt_l1,
      b.zmi_raw as zmi_l1, b.zmi_fund_raw as zmi_fund_l1,
      b.datadate as date_l1 format=date9.,
      c.dltt as dltt_l2,
      b.roe as roe1, c.roe as roe2, d.roe as roe3, e.roe as roe4, f.roe as roe5,
      b.earnscale as es1, c.earnscale as es2, d.earnscale as es3, e.earnscale as es4, f.earnscale as es5
    from comp_usd as a
    left join comp_usd as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    left join comp_usd as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2
    left join comp_usd as d on a.gvkey=d.gvkey and d.fyear=a.fyear-3
    left join comp_usd as e on a.gvkey=e.gvkey and e.fyear=a.fyear-4
    left join comp_usd as f on a.gvkey=f.gvkey and f.fyear=a.fyear-5;
quit;

data comp_wide;
    set comp_wide;
    issue=.;
    if nmiss(dltis,dltis_l1,dltt_l2)=0 and dltt_l2>0 then
        issue=((dltis+dltis_l1)/dltt_l2)>0.20;
    if nmiss(roe1,roe2,roe3,roe4,roe5)=0 then stdroe=std(of roe1-roe5);
    else stdroe=.;
    if nmiss(es1,es2,es3,es4,es5)=0 then stdearn=std(of es1-es5);
    else stdearn=.;
    zmij_cur=.; zmij_lag=.; zmij_fund_cur=.; zmij_fund_lag=.;
    if not missing(zmi_raw) then zmij_cur=max(-5,min(5,zmi_raw));
    if not missing(zmi_l1) then zmij_lag=max(-5,min(5,zmi_l1));
    if not missing(zmi_fund_raw) then zmij_fund_cur=max(-5,min(5,zmi_fund_raw));
    if not missing(zmi_fund_l1) then zmij_fund_lag=max(-5,min(5,zmi_fund_l1));
run;

/* Full eligible Compustat population forms auditor-by-year and auditor-by-industry shares. */
proc sql;
    create table aud_total as
    select fyear, audid, count(distinct gvkey) as nclient, sum(sqrt(at)) as denom
    from comp_wide where fyear between 1996 and 2006 and audid ne '' and audid ne 'OTHER' and at>0
    group by fyear, audid;
    create table aud_ind as
    select fyear, audid, sic2, count(distinct gvkey) as nind, sum(sqrt(at)) as numer
    from comp_wide where fyear between 1996 and 2006 and audid ne '' and audid ne 'OTHER'
      and at>0 and not missing(sic2)
    group by fyear, audid, sic2;
    create table comp_share as
    select a.*, t.nclient, t.denom, i.numer
    from comp_wide as a
    left join aud_total as t on a.fyear=t.fyear and a.audid=t.audid
    left join aud_ind as i on a.fyear=i.fyear and a.audid=i.audid and a.sic2=i.sic2;
quit;

data comp_share;
    set comp_share;
    ispec=.;
    if au='9' then ispec=0;
    else if not missing(auditor) and not missing(sic2) and not missing(nclient) then do;
        if nclient<10 then ispec=0;
        else if denom>0 and not missing(numer) then ispec=numer/denom;
    end;
    audspec=auditor*ispec;
run;

title 'Full-population ISPEC construction';
proc sql;
    select fyear, count(*) as comp_rows, count(distinct gvkey) as firms,
      sum(not missing(auditor)) as classified_auditor,
      sum(not missing(ispec)) as observed_ispec,
      sum(au='9') as pooled_other
    from comp_share where fyear between 1996 and 2006
    group by fyear order by fyear;
quit;
title;

/* I/B/E/S annual EPS records: retain P and D for the frozen primary/overlap split. */
data det_base;
    set ibes.det_epsus(keep=ticker cusip actdats analys fpi measure value fpedats anndats actual
        actdats_act anndats_act usfirm pdf currfl curr curr_act report_curr
        where=(fpedats between '01JAN1996'd and '31MAY2007'd and fpi='1' and measure='EPS'
               and usfirm=1 and pdf in ('P','D')));
    fy=year(fpedats);
    if not missing(ticker) and not missing(analys)
      and nmiss(value,fpedats,anndats,actual,anndats_act,actdats_act,actdats)=0
      and anndats>=intnx('month',anndats_act,-2,'same') and anndats<=anndats_act-3
      and curr_act='USD' and report_curr='USD' and currfl ne 'C' then output;
    else delete;
run;

title 'Detail forecasts after annual period, currency and forecast-window screens';
proc sql;
    select fy, pdf, count(*) as forecast_rows, count(distinct ticker) as tickers,
      count(distinct analys) as analysts
    from det_base group by fy, pdf order by fy, pdf;
quit;
title;

/* Use the approved unadjusted detail counterpart only for matched scale checks. */
data detu_base;
    set ibes.detu_epsus(keep=ticker cusip actdats analys fpi measure value fpedats anndats
        usfirm pdf currfl curr report_curr
        where=(fpedats between '01JAN1996'd and '31MAY2007'd and fpi='1' and measure='EPS'
               and usfirm=1 and pdf in ('P','D')));
    fy=year(fpedats);
    if not missing(ticker) and not missing(analys)
      and nmiss(value,fpedats,anndats,actdats)=0 and currfl ne 'C' then output;
    else delete;
run;

proc sql;
    create table detu_analyst as
    select ticker, fpedats, pdf, analys, anndats, actdats, count(*) as ntop_u,
      mean(value) as value_u, min(value) as valumin, max(value) as valumax,
      min(anndats) as ann_u format=date9., min(actdats) as act_u format=date9.
    from detu_base group by ticker, fpedats, pdf, analys, anndats, actdats;
quit;

/* Select each analyst's latest ANNDATS, then latest ACTDATS on that announcement. */
proc sql;
    create table det_lastann as
    select ticker, fpedats, pdf, analys, max(anndats) as maxann format=date9.
    from det_base group by ticker, fpedats, pdf, analys;
    create table det_lastact as
    select d.ticker, d.fpedats, d.pdf, d.analys, l.maxann,
      max(d.actdats) as maxact format=date9.
    from det_base as d inner join det_lastann as l
      on d.ticker=l.ticker and d.fpedats=l.fpedats and d.pdf=l.pdf and d.analys=l.analys
        and d.anndats=l.maxann
    group by d.ticker, d.fpedats, d.pdf, d.analys, l.maxann;
    create table det_top as
    select d.* from det_base as d inner join det_lastact as l
      on d.ticker=l.ticker and d.fpedats=l.fpedats and d.pdf=l.pdf and d.analys=l.analys
        and d.anndats=l.maxann and d.actdats=l.maxact;
    create table det_analyst as
    select ticker, fpedats, pdf, analys, count(*) as ntop,
      min(value) as valmin, max(value) as valmax, mean(value) as value,
      min(actual) as actmin, max(actual) as actmax,
      min(anndats) as anndats format=date9., max(anndats) as annmax format=date9.,
      min(actdats) as actdats format=date9., max(actdats) as actmaxd format=date9.,
      min(anndats_act) as adate format=date9., max(anndats_act) as adatemax format=date9.,
      min(actdats_act) as actdate format=date9., max(actdats_act) as actdatemax format=date9.,
      min(cusip) as cusip, count(distinct cusip) as ncusip,
      min(curr_act) as curact, min(report_curr) as repcurr
    from det_top group by ticker, fpedats, pdf, analys;
quit;

data det_analyst;
    set det_analyst;
    periodyear=year(fpedats);
    ann_conflict=(abs(valmax-valmin)>1e-9 or abs(actmax-actmin)>1e-9
        or anndats ne annmax or actdats ne actmaxd or adate ne adatemax
        or actdate ne actdatemax or ncusip>1);
run;

title 'Adjusted and unadjusted detail annual support';
proc sql;
    select year(a.fpedats) as fy, a.pdf, count(*) as adjusted_analyst_periods,
      sum(not missing(u.value_u)) as exact_unadjusted_matches,
      sum(not missing(u.value_u) and a.anndats=u.ann_u and a.actdats=u.act_u) as exact_date_matches
    from det_analyst as a left join detu_analyst as u
      on a.ticker=u.ticker and a.fpedats=u.fpedats and a.pdf=u.pdf and a.analys=u.analys
      and a.anndats=u.ann_u and a.actdats=u.act_u
    where a.ann_conflict=0 group by calculated fy, a.pdf order by calculated fy, a.pdf;
quit;
title;

title 'Latest-per-analyst forecast ambiguity counts';
proc sql;
    select periodyear, pdf, count(*) as analyst_periods,
      sum(ann_conflict=1) as ambiguous_latest, sum(ntop>1) as exact_date_duplicates
    from det_analyst group by periodyear, pdf order by periodyear, pdf;
quit;
title;

/* Require one consistent actual announcement and currency per issuer-period-PDF. */
proc sql;
    create table det_period as
    select ticker, fpedats, pdf, min(cusip) as cusip,
      count(*) as n_analyst, mean(value) as meanraw, std(value) as sdraw,
      mean(adate-anndats) as hdays, mean(actmin) as actual,
      min(actmin) as actual_min, max(actmax) as actual_max,
      min(adate) as anndats_act format=date9., max(adate) as max_act format=date9.,
      min(actdate) as actdats_act format=date9., max(actdate) as max_actd format=date9.
    from det_analyst where ann_conflict=0
    group by ticker, fpedats, pdf;
quit;

data det_period;
    set det_period;
    act_conflict=(abs(actual_max-actual_min)>1e-9 or anndats_act ne max_act or actdats_act ne max_actd);
run;

title 'Forecast period consensus support and actual consistency';
proc sql;
    select year(fpedats) as fy, pdf, count(*) as ticker_periods,
      sum(act_conflict=1) as actual_conflicts, sum(n_analyst>=4) as four_or_more
    from det_period group by calculated fy, pdf order by calculated fy, pdf;
quit;
title;

/* Exact-date actual-file checks; external ACT is not substituted for detail ACTUAL. */
data act_src;
    set ibes.act_epsus(keep=ticker pends measure pdicity anndats actdats value usfirm curr_act
        where=(pends between '01JAN1995'd and '31MAY2009'd and measure='EPS'
               and pdicity='ANN' and usfirm=1));
    if not missing(ticker) and nmiss(pends,anndats,actdats,value)=0;
run;

/* Unadjusted annual actuals are a bounded independent scale check only. */
data actu_src;
    set ibes.actu_epsus(keep=ticker pends measure pdicity anndats actdats value usfirm curr_act
        where=(pends between '01JAN1995'd and '31MAY2007'd and measure='EPS'
               and pdicity='ANN' and usfirm=1));
    if not missing(ticker) and nmiss(pends,anndats,actdats,value)=0;
run;

proc sql;
    create table actu_exact as
    select ticker, pends, anndats, actdats, count(*) as nactu,
      min(value) as act_u_min, max(value) as act_u_max, min(curr_act) as curr_u,
      sum(curr_act='USD') as nusd
    from actu_src group by ticker, pends, anndats, actdats;
quit;

proc sql;
    create table act_check as
    select d.ticker, d.fpedats, d.pdf, count(a.ticker) as nmatch,
      sum(a.curr_act='USD') as n_usd, sum(a.curr_act ne 'USD' and not missing(a.curr_act)) as n_nonusd
    from det_period as d left join act_src as a
      on d.ticker=a.ticker and d.fpedats=a.pends and d.anndats_act=a.anndats and d.actdats_act=a.actdats
    where d.act_conflict=0
    group by d.ticker, d.fpedats, d.pdf;
    create table act_lag as
    select ticker, pends, count(*) as nact, min(value) as lagact,
      min(curr_act) as curact, min(anndats) as annact format=date9., max(anndats) as maxann format=date9.,
      min(actdats) as actact format=date9., max(actdats) as maxact format=date9.
    from act_src where curr_act='USD'
    group by ticker, pends;
quit;

data act_lag;
    set act_lag;
    if nact=1 and annact=maxann and actact=maxact;
run;

title 'Exact-date detail-to-actual currency check and prior annual ACT support';
proc sql;
    select year(fpedats) as fy, count(*) as issuer_periods,
      sum(nmatch>0) as exact_date_actual_matches, sum(n_usd>0) as exact_date_usd_matches,
      sum(n_nonusd>0) as exact_date_nonusd_matches
    from act_check group by calculated fy order by calculated fy;
    select year(pends) as fy, count(*) as ticker_periods, sum(nact=1) as unique_usd_actuals
    from act_lag group by calculated fy order by calculated fy;
quit;
title;

/* Date-valid IBES ticker/PERMNO links; CUSIP validates rather than replaces the dated link. */
proc sql;
    create table ib_linkcand as
    select distinct d.ticker, d.fpedats, d.pdf, d.analys, d.cusip,
      l.permno, l.ncusip, l.score,
      case when not missing(d.cusip) and not missing(l.ncusip)
                 and substr(strip(d.cusip),1,8)=substr(strip(l.ncusip),1,8) then 1
           when missing(d.cusip) or missing(l.ncusip) then 0 else -1 end as cusok
    from det_analyst as d inner join wrds.ibcrsphist as l
      on d.ticker=l.ticker
      and (missing(l.sdate) or l.sdate<=d.anndats)
      and (missing(l.edate) or l.edate>=d.anndats)
    where d.ann_conflict=0 and l.score in (0,1) and l.permno>0;
    create table ib_linksum as
    select ticker, fpedats, pdf, analys,
      count(distinct case when cusok=1 then permno else . end) as nmperm,
      count(distinct case when cusok=0 then permno else . end) as nuperm,
      count(distinct case when cusok=-1 then permno else . end) as nxperm,
      max(case when cusok=1 then permno else . end) as pmatch,
      max(case when cusok=0 then permno else . end) as punk
    from ib_linkcand group by ticker, fpedats, pdf, analys;
quit;

data ib_linkok;
    set ib_linksum;
    permno=.;
    if nmperm=1 then permno=pmatch;
    else if nmperm=0 and nuperm=1 and nxperm=0 then permno=punk;
    if not missing(permno);
    keep ticker fpedats pdf analys permno;
run;

/* Date-valid CCM links are restricted to LC/LU and P/C, then ranked by primary status. */
proc sql;
    create table ccm_cand as
    select distinct d.ticker, d.fpedats, d.pdf, d.analys, i.permno, l.gvkey,
      l.linktype, l.linkprim, c.fyear, c.datadate,
      case when l.linkprim='P' and l.linktype='LC' then 1
           when l.linkprim='P' and l.linktype='LU' then 2
           when l.linkprim='C' and l.linktype='LC' then 3 else 4 end as rank
    from det_analyst as d inner join ib_linkok as i
      on d.ticker=i.ticker and d.fpedats=i.fpedats and d.pdf=i.pdf and d.analys=i.analys
    inner join comp_share as c on d.fpedats=c.datadate and c.fyear between 1996 and 2006
    inner join ccm.ccmxpf_linktable as l
      on i.permno=l.lpermno and c.gvkey=l.gvkey
      and (missing(l.linkdt) or l.linkdt<=d.fpedats)
      and (missing(l.linkenddt) or l.linkenddt>=d.fpedats)
      and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
    where d.ann_conflict=0;
    create table ccm_rank as
    select ticker, fpedats, pdf, analys, min(rank) as bestrank
    from ccm_cand group by ticker, fpedats, pdf, analys;
    create table ccm_best as
    select a.* from ccm_cand as a inner join ccm_rank as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats and a.pdf=b.pdf and a.analys=b.analys
       and a.rank=b.bestrank;
    create table ccm_sum as
    select ticker, fpedats, pdf, analys, count(distinct gvkey) as ngv,
      count(distinct permno) as npm, min(gvkey) as gvkey, min(permno) as permno,
      min(fyear) as fyear, min(datadate) as datadate
    from ccm_best group by ticker, fpedats, pdf, analys;
quit;

data ccm_ok;
    set ccm_sum;
    if ngv=1 and npm=1 and datadate=fpedats;
run;

proc sql;
    create table period_link as
    select ticker, fpedats, pdf, count(distinct gvkey) as ngv, count(distinct permno) as npm,
      min(gvkey) as gvkey, min(permno) as permno, min(fyear) as fyear, min(datadate) as datadate
    from ccm_ok group by ticker, fpedats, pdf;
quit;

data period_link;
    set period_link;
    if ngv=1 and npm=1 and datadate=fpedats;
run;

title 'Date-valid linked ticker-period attrition';
proc sql;
    select year(d.fpedats) as fy, count(*) as analyst_period_keys,
      sum(not missing(i.permno)) as analyst_keys_with_ib_link,
      sum(not missing(c.gvkey)) as analyst_keys_with_ccm_link
    from det_analyst as d
    left join ib_linkok as i on d.ticker=i.ticker and d.fpedats=i.fpedats and d.pdf=i.pdf and d.analys=i.analys
    left join ccm_ok as c on d.ticker=c.ticker and d.fpedats=c.fpedats and d.pdf=c.pdf and d.analys=c.analys
    where d.ann_conflict=0
    group by calculated fy order by calculated fy;
    select year(fpedats) as fy, count(*) as ticker_periods,
      sum(ngv>1) as multiple_gvkey, sum(npm>1) as multiple_permno
    from period_link group by calculated fy order by calculated fy;
quit;
title;

/* Dated CRSP monthly prices and factors; the quote date is retained separately from month key. */
data msf_src;
    set crsp.msf(keep=permno date prc cfacpr cfacshr
        where=(date between '01JAN1995'd and '31DEC2014'd));
    mkey=intnx('month',date,0,'end');
run;

proc sql;
    create table msf_name as
    select distinct m.permno, m.date, m.mkey, m.prc, m.cfacpr, m.cfacshr,
      n.shrcd, n.exchcd
    from msf_src as m inner join crsp.msenames as n
      on m.permno=n.permno and (missing(n.namedt) or n.namedt<=m.date)
       and (missing(n.nameendt) or n.nameendt>=m.date)
    where n.shrcd in (10,11) and n.exchcd in (1,2,3);
    create table msf_counts as
    select permno, date, count(distinct shrcd) as nsh, count(distinct exchcd) as nex
    from msf_name group by permno, date;
    create table msf_valid as
    select m.permno, m.date, m.mkey, m.prc, m.cfacpr, m.cfacshr
    from msf_name as m inner join msf_counts as n on m.permno=n.permno and m.date=n.date
    where n.nsh=1 and n.nex=1 and not missing(m.prc) and m.prc ne 0
      and m.cfacpr>0 and m.cfacshr>0;
    create table factor_month as
    select permno, mkey, count(*) as nrow, min(date) as date format=date9.,
      min(cfacpr) as cfprmin, max(cfacpr) as cfprmax,
      min(cfacshr) as cfshmin, max(cfacshr) as cfshmax
    from msf_valid group by permno, mkey;
    create table factor_unique as
    select permno, mkey, date, cfprmin as cfacpr, cfshmin as cfacshr
    from factor_month where nrow=1 and cfprmin=cfprmax and cfshmin=cfshmax;
quit;

/* Use the closest monthly quote on or before prior fiscal close. */
proc sql;
    create table pricecand as
    select p.gvkey, p.fyear, p.permno, m.date, abs(m.prc) as price,
      m.cfacpr as cfpr_price, m.cfacshr as cfsh_price
    from period_link as p inner join comp_share as c
      on p.gvkey=c.gvkey and p.fyear=c.fyear and p.fpedats=c.datadate
    inner join msf_valid as m on p.permno=m.permno
      and m.date<=c.datadate_l1 and m.date>=c.datadate_l1-45
    where not missing(c.datadate_l1);
    create table price_max as
    select gvkey, fyear, permno, max(date) as date format=date9.
    from pricecand group by gvkey, fyear, permno;
    create table price_one as
    select a.* from pricecand as a inner join price_max as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.permno=b.permno and a.date=b.date;
    create table price_n as
    select gvkey, fyear, count(*) as nprice from price_one group by gvkey, fyear;
quit;

/* Attach forecast-month factors to each selected analyst estimate. */
proc sql;
    create table analyst_linked as
    select d.ticker, d.fpedats, d.pdf, d.analys, d.anndats,
      d.adate as anndats_act format=date9., d.actdate as actdats_act format=date9.,
      d.value, d.actmin as actual, d.cusip, u.value_u, u.ntop_u,
      ua.act_u_min as actu_value, ua.act_u_max as actu_max, ua.nactu, ua.nusd,
      p.gvkey, p.fyear, p.permno, c.datadate_l1,
      pr.price, pr.cfpr_price, pr.cfsh_price,
      fe.date as quote_date format=date9., fe.cfacpr as cfpr_est, fe.cfacshr as cfsh_est,
      fp.cfacpr as cfpr_prev, fp.cfacshr as cfsh_prev,
      fr.date as report_quote format=date9., fr.cfacpr as cfpr_report, fr.cfacshr as cfsh_report,
      frr.cfacpr as cfpr_report_prev, frr.cfacshr as cfsh_report_prev
    from det_analyst as d inner join ccm_ok as p
      on d.ticker=p.ticker and d.fpedats=p.fpedats and d.pdf=p.pdf and d.analys=p.analys
    inner join comp_share as c on p.gvkey=c.gvkey and p.fyear=c.fyear and p.fpedats=c.datadate
    inner join price_one as pr on p.gvkey=pr.gvkey and p.fyear=pr.fyear and p.permno=pr.permno
    inner join factor_unique as fe on p.permno=fe.permno
      and fe.mkey=intnx('month',d.anndats,0,'end')
    left join factor_unique as fp on fe.permno=fp.permno
      and fp.mkey=intnx('month',fe.mkey,-1,'end')
    left join detu_analyst as u on d.ticker=u.ticker and d.fpedats=u.fpedats
      and d.pdf=u.pdf and d.analys=u.analys and d.anndats=u.ann_u and d.actdats=u.act_u
    left join actu_exact as ua on d.ticker=ua.ticker and d.fpedats=ua.pends
      and d.adate=ua.anndats and d.actdate=ua.actdats
    left join factor_unique as fr on p.permno=fr.permno
      and fr.mkey=intnx('month',d.adate,0,'end')
    left join factor_unique as frr on fr.permno=frr.permno
      and frr.mkey=intnx('month',d.adate,-1,'end')
    where d.ann_conflict=0 and pr.price>0;
quit;

data analyst_linked;
    set analyst_linked;
    split_ambig=0;
    if quote_date>anndats and not missing(cfsh_prev) and abs(cfsh_est-cfsh_prev)>1e-8 then split_ambig=1;
    if quote_date>anndats and not missing(cfpr_prev) and abs(cfpr_est-cfpr_prev)>1e-8 then split_ambig=1;
    report_ambig=0;
    if report_quote>anndats_act and not missing(cfsh_report_prev)
      and abs(cfsh_report-cfsh_report_prev)>1e-8 then report_ambig=1;
    if report_quote>anndats_act and not missing(cfpr_report_prev)
      and abs(cfpr_report-cfpr_report_prev)>1e-8 then report_ambig=1;
    fshare=.; ashare=.; fprice=.; aprice=.;
    fraw=.; araw=.; fraw_pr=.; araw_pr=.;
    if split_ambig=0 and report_ambig=0 and cfsh_price>0 then do;
        fshare=value*cfsh_price;
        ashare=actual*cfsh_price;
    end;
    if split_ambig=0 and report_ambig=0 and cfpr_price>0 then do;
        fprice=value/cfpr_price;
        aprice=actual/cfpr_price;
    end;
    if split_ambig=0 and report_ambig=0 and cfsh_est>0 and cfsh_report>0 and cfsh_price>0 then do;
        if not missing(value_u) then fraw=value_u*cfsh_price/cfsh_est;
        if not missing(actu_value) then araw=actu_value*cfsh_price/cfsh_report;
    end;
    if split_ambig=0 and report_ambig=0 and cfpr_est>0 and cfpr_report>0 and cfpr_price>0 then do;
        if not missing(value_u) then fraw_pr=value_u*cfpr_est/cfpr_price;
        if not missing(actu_value) then araw_pr=actu_value*cfpr_report/cfpr_price;
    end;
    hdays=anndats_act-anndats;
run;

title 'Matched analyst rows and factor-basis support';
proc sql;
    select year(fpedats) as fy, count(*) as linked_analyst_rows,
      sum(split_ambig=1) as ambiguous_monthly_factor,
      sum(report_ambig=1) as ambiguous_report_factor,
      sum(not missing(fshare) and not missing(ashare)) as adjusted_share_basis_rows,
      sum(not missing(fraw) and not missing(araw)) as unadjusted_share_basis_rows,
      sum(not missing(fprice) and not missing(aprice)) as adjusted_price_factor_rows,
      sum(not missing(fraw_pr) and not missing(araw_pr)) as unadjusted_price_factor_rows
    from analyst_linked group by calculated fy order by calculated fy;
quit;
title;

title 'Adjusted/unadjusted factor direction checks on exact analyst and actual dates';
proc sql;
    select year(fpedats) as fy, pdf, count(*) as linked_rows,
      sum(not missing(value_u) and cfsh_est>0 and split_ambig=0) as forecast_pairs,
      sum(not missing(value_u) and cfsh_est>0 and split_ambig=0 and abs(cfsh_est-1)>0.001) as nonunit_forecast_pairs,
      sum(not missing(value_u) and cfsh_est>0 and split_ambig=0 and
          abs(value-value_u/cfsh_est)<=0.005*(1+1/cfsh_est)+0.000001) as forecast_within_rounding,
      sum(not missing(value_u) and cfsh_est>0 and split_ambig=0 and abs(cfsh_est-1)>0.001 and
          abs(value-value_u/cfsh_est)<=0.005*(1+1/cfsh_est)+0.000001) as nonunit_forecast_within,
      sum(not missing(actu_value) and nactu=1 and nusd=1 and cfsh_report>0 and report_ambig=0) as detail_actual_pairs,
      sum(not missing(actu_value) and nactu=1 and nusd=1 and cfsh_report>0 and report_ambig=0 and abs(cfsh_report-1)>0.001) as nonunit_actual_pairs,
      sum(not missing(actu_value) and nactu=1 and nusd=1 and cfsh_report>0 and report_ambig=0 and
          abs(actual-actu_value/cfsh_report)<=0.005*(1+1/cfsh_report)+0.000001) as detail_actual_within_rounding,
      sum(not missing(actu_value) and nactu=1 and nusd=1 and cfsh_report>0 and report_ambig=0 and abs(cfsh_report-1)>0.001 and
          abs(actual-actu_value/cfsh_report)<=0.005*(1+1/cfsh_report)+0.000001) as nonunit_actual_within,
      sum(not missing(actu_value) and nactu=1 and nusd=1 and cfsh_report>0 and report_ambig=0) as exact_actu_pairs,
      sum(not missing(actu_value) and nactu=1 and nusd=1 and cfsh_report>0 and report_ambig=0 and
          abs(actual*cfsh_report-actu_value)<=0.005*(1+abs(actu_value))+0.000001) as adjusted_actual_on_report_basis
    from analyst_linked group by calculated fy, pdf order by calculated fy, pdf;
quit;
title;

/* Consensus and dispersion are formed once per GVKEY-FYEAR; PDF labels are never pooled. */
proc sql;
    create table outcome_keys as
    select gvkey, fyear, ticker, fpedats, pdf, min(permno) as permno,
      count(distinct permno) as npermno, count(fshare) as n_analyst,
      mean(fshare) as fmean, std(fshare) as fsd, mean(ashare) as actual,
      mean(actual) as actual_src,
      min(ashare) as actmin, max(ashare) as actmax,
      count(fraw) as nraw, count(araw) as nraw_act,
      mean(fraw) as fmean_u, std(fraw) as fsd_u, mean(araw) as actual_u,
      min(araw) as actumin, max(araw) as actumax,
      mean(case when not missing(fshare) then hdays else . end) as hdays,
      mean(fprice) as fmean_pr, std(fprice) as fsd_pr, mean(aprice) as actual_pr,
      min(price) as price, max(price) as price_max,
      min(cfsh_price) as cfsh_price,
      min(datadate_l1) as datadate_l1 format=date9.,
      min(anndats_act) as anndats_act format=date9., max(anndats_act) as max_anndats_act format=date9.
    from analyst_linked
    group by gvkey, fyear, ticker, fpedats, pdf;
    create table outcome_keycount as
    select gvkey, fyear, pdf, count(*) as nkey from outcome_keys group by gvkey, fyear, pdf;
    create table outcome_keys_n as
    select a.*, b.nkey from outcome_keys as a inner join outcome_keycount as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.pdf=b.pdf;
quit;

data outcome_keys_n;
    set outcome_keys_n;
    if nkey=1 and npermno=1 and price>0 and abs(price-price_max)<1e-9
       and abs(actmax-actmin)<1e-5 and anndats_act=max_anndats_act;
    accy=.; disp=.; accy_pr=.; disp_pr=.; accy_u=.; disp_u=.;
    if n_analyst>=1 and not missing(fmean) and not missing(actual) then accy=-abs(fmean-actual)/price;
    if n_analyst>=4 and not missing(fsd) then disp=fsd/price;
    if n_analyst>=1 and not missing(fmean_pr) and not missing(actual_pr) then accy_pr=-abs(fmean_pr-actual_pr)/price;
    if n_analyst>=4 and not missing(fsd_pr) then disp_pr=fsd_pr/price;
    if nraw=n_analyst and nraw_act=n_analyst and nraw>=1 and not missing(fmean_u) and not missing(actual_u)
       then accy_u=-abs(fmean_u-actual_u)/price;
    if nraw=n_analyst and nraw>=4 and not missing(fsd_u) then disp_u=fsd_u/price;
    horizon=.;
    if hdays>0 then horizon=log(hdays);
    nana=.;
    if n_analyst>0 then nana=log(n_analyst);
    loss=.;
    if not missing(actual) and actual<0 then loss=1;
    else if not missing(actual) and actual>0 then loss=0;
    el=.; el_src=.;
    if not missing(actual) then el=max(-5,min(5,actual));
    if not missing(actual_src) then el_src=max(-5,min(5,actual_src));
    accflag=(not missing(accy) and accy>=-1.5);
    dispflag=(not missing(disp) and disp<=1.5 and n_analyst>=4);
run;

/* Match prior annual EPS on exact ticker and Compustat prior fiscal period. */
proc sql;
    create table outcome_lag as
    select o.*, a.lagact as eps_lag
    from outcome_keys_n as o left join act_lag as a
      on o.ticker=a.ticker and o.datadate_l1=a.pends and a.nact=1;
quit;

data outcome_lag;
    set outcome_lag;
    surprise_signed=.; surprise_abs=.;
    if not missing(eps_lag) and not missing(actual) and price>0 then do;
        surprise_signed=(actual-eps_lag*cfsh_price)/price;
        surprise_abs=abs(actual-eps_lag*cfsh_price)/price;
    end;
run;

/* Keep one row per Compustat GVKEY-FYEAR; ambiguous multiple tickers are excluded. */
proc sql;
    create table outcome_firm_n as
    select gvkey, fyear, pdf, count(*) as nout
    from outcome_lag group by gvkey, fyear, pdf;
    create table outcome_pdf_one as
    select a.* from outcome_lag as a inner join outcome_firm_n as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear and a.pdf=b.pdf where b.nout=1;
quit;

data outcome_one outcome_alt;
    set outcome_pdf_one;
    pdf_main=0;
    if ((fyear in (1996,1997) and pdf='P') or (fyear>=1998 and fyear<=2006 and pdf='D')) then pdf_main=1;
    if pdf_main=1 then output outcome_one;
    else output outcome_alt;
run;

proc sql;
    create table outcome_pdf_pair as
    select p.gvkey, p.fyear, a.pdf as pdf_alt, a.n_analyst as n_analyst_alt,
      a.accy as accy_alt, a.disp as disp_alt
    from outcome_one as p left join outcome_alt as a
      on p.gvkey=a.gvkey and p.fyear=a.fyear;
    create table c_y as
    select * from comp_share where fyear between 1996 and 2006;
    create table final0 as
    select c.gvkey, c.fyear, c.datadate, c.au, c.audid, c.auditor, c.sic2, c.sich, c.ispec,
      c.audspec, c.size, c.mve, c.capint, c.ppent, c.ppegt, c.invrec, c.leve, c.roa, c.issue,
      c.loss_fs, c.nclient, c.zmi_raw, c.zmi_l1, c.zmij_cur, c.zmij_lag,
      c.zmi_fund_raw, c.zmij_fund_cur, c.zmij_fund_lag, c.stdroe, c.stdearn,
      c.dltis, c.dltis_l1, c.dltt_l2,
      c.at, c.ib, c.ni, c.ceq, c.curcd,
      o.ticker, o.permno, o.pdf, o.n_analyst, o.price, o.fmean, o.actual, o.eps_lag,
      o.accy, o.disp, o.accy_pr, o.disp_pr, o.el_src,
      o.surprise_abs, o.surprise_signed, o.loss as loss_eps, o.el, o.horizon, o.nana,
      o.accflag, o.dispflag, q.pdf_alt, q.n_analyst_alt, q.accy_alt, q.disp_alt,
      o.cfsh_price
    from c_y as c left join outcome_one as o on c.gvkey=o.gvkey and c.fyear=o.fyear
    left join outcome_pdf_pair as q on c.gvkey=q.gvkey and c.fyear=q.fyear;
quit;

data out.forecast_analysis;
    set final0;
    if missing(auditor) then firststage=0;
    else if nmiss(size,capint,invrec,leve,loss_fs,roa,issue)=0 then firststage=1;
    else firststage=0;
    loss=.;
    if not missing(ib) and ib<0 then loss=1;
    else if not missing(ib) and ib>0 then loss=0;
    audspec=auditor*ispec;
    accflag_alt=(not missing(accy_alt) and accy_alt>=-1.5);
    dispflag_alt=(not missing(disp_alt) and disp_alt<=1.5 and n_analyst_alt>=4);
    if fyear<1996 or fyear>2006 then delete;
    restored_2002=(fyear=2001 and datadate>'31DEC2001'd);
run;

title 'Final firm-year outcome sample and first-stage population';
proc sql;
    select fyear, count(*) as comp_firmyears, count(distinct gvkey) as firms,
      sum(firststage=1) as firststage_eligible, sum(accflag=1) as acc_outcome_keys,
      sum(dispflag=1) as disp_outcome_keys, sum(accy_pr ne .) as accy_cfacpr_keys,
      sum(disp_pr ne .) as disp_cfacpr_keys,
      sum(not missing(accy_alt)) as alternate_pdf_accuracy_keys,
      sum(not missing(disp_alt)) as alternate_pdf_dispersion_keys
    from out.forecast_analysis group by fyear order by fyear;
    select count(*) as total_rows, count(distinct gvkey) as firms,
      sum(firststage=1) as firststage_eligible, sum(accflag=1) as acc_before_complete_case,
      sum(dispflag=1) as dispersion_before_complete_case
    from out.forecast_analysis;
    select sum(au='9') as pooled_other_rows, sum(au='0') as unaudited_rows,
      sum(missing(au)) as missing_au_rows, sum(missing(ispec)) as missing_ispec_rows
    from out.forecast_analysis;
    select fyear, sum(accflag=1 and not missing(el)) as price_basis_el,
      sum(accflag=1 and not missing(el_src)) as source_basis_el,
      sum(accflag=1 and not missing(el) and missing(el_src)) as price_only_el
    from out.forecast_analysis group by fyear order by fyear;
quit;
title;

title 'AU=1 historical network contribution by fiscal year and stage';
proc sql;
    select fyear, min(datadate) as first_period_date format=date9.,
      max(datadate) as last_period_date format=date9., count(*) as comp_firmyears,
      sum(firststage=1) as firststage_eligible,
      sum(accflag=1) as accuracy_candidates,
      sum(dispflag=1) as dispersion_candidates,
      sum(restored_2002=1) as restored_fy2001_dates
    from out.forecast_analysis where strip(au)='1'
    group by fyear order by fyear;
quit;
title;

/* Aggregate scale check for the two CRSP factor bridges on common rows. */
data out.factor_compare;
    set out.forecast_analysis(keep=gvkey fyear accy disp accy_pr disp_pr);
    if not missing(accy) and not missing(accy_pr);
    accdiff=accy-accy_pr;
    dispdiff=disp-disp_pr;
run;

title 'Primary CFACSHR versus alternative CFACPR outcome-basis check';
proc means data=out.factor_compare n mean std min p50 max;
    var accdiff dispdiff;
run;
title;

proc contents data=out.forecast_analysis varnum;
run;
