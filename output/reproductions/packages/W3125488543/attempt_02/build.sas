options errorabend nodate nonumber msglevel=i;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname ibes "%sysget(ACCTREPL_SAS_ROOT)/ibes" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname ccm "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname wrdsapps "%sysget(ACCTREPL_SAS_ROOT)/wrdsapps/linking/iclink" access=readonly;
libname out "data";

/* Read only the assigned U.S. industrial annual resource and needed fields. */
data comp_raw;
    set comp.funda(keep=gvkey datadate fyear fyr sich au at oiadp oancf ppent
        sale ib ni dlc dltt lt prcc_f aqc csho cshpri cshfd ajex curcd fic
        indfmt consol popsrc datafmt
        where=(fyear >= 1972 and fyear <= 2006 and fic='USA'
        and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'));
    if not missing(gvkey) and not missing(fyear) and not missing(datadate);
    if not missing(sich) then sic2=floor(sich/100);
run;

proc sql;
    create table comp_key as
    select gvkey, fyear, count(*) as nrow, count(distinct datadate) as ndates
    from comp_raw
    group by gvkey, fyear;
    create table comp_uniq as
    select a.*
    from comp_raw as a inner join comp_key as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.nrow=1;
    create table comp_first as
    select gvkey, min(fyear) as first_fyear
    from comp_raw group by gvkey;
    create table comp_panel0 as
    select a.*, b.fyear as lag_fyear, b.datadate as lag_date,
           b.at as lag_at, b.sale as lag_sale, b.csho as lag_csho,
           b.prcc_f as lag_prcc_f,
           b.curcd as lag_curcd, b.sich as lag_sich, b.au as lag_au,
           b.aqc as lag_aqc, f.first_fyear
    from comp_uniq as a
    left join comp_uniq as b
      on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    left join comp_first as f on a.gvkey=f.gvkey;
quit;

data comp_panel;
    set comp_panel0;
    age=fyear-first_fyear+1;
    if not missing(lag_date) and not missing(datadate) then
        lag_months=intck('month',lag_date,datadate);
    else lag_months=.;
    lag_adj=0;
    if not missing(lag_date) and not missing(lag_fyear) then do;
        if fyear=lag_fyear+1 then lag_adj=1;
    end;
run;

/* Full relationship history from 1974; merge continuity is date specific. */
proc sort data=comp_uniq(where=(fyear >= 1974 and fyear <= 2006)) out=aud_in;
    by gvkey fyear;
run;

data aud_hist;
    set aud_in;
    by gvkey fyear;
    retain prev_fyear prev_au prev_known prev_ten prev_tenraw prev_tenadj
           prev_sp prev_spraw prev_spadj sp_seq spraw_seq spadj_seq;
    au_id=input(strip(au),?? best32.);
    au_known=((au_id>=1 and au_id<=8) or (au_id>=10 and au_id<=27));
    if first.gvkey then do;
        call missing(prev_fyear,prev_au,prev_ten,prev_tenraw,prev_tenadj,
            prev_sp,prev_spraw,prev_spadj);
        prev_known=0;
        sp_seq=0;
        spraw_seq=0;
        spadj_seq=0;
    end;
    consecutive=0;
    gap_reset=0;
    if not missing(prev_fyear) then do;
        consecutive=(fyear=prev_fyear+1);
        gap_reset=(fyear ne prev_fyear+1);
    end;
    uncertain_start=0;
    merger_same=0;
    merger_adj=0;
    if consecutive and prev_known and au_known then do;
        if prev_au=2 and au_id=4 and datadate >= '01oct1989'd then merger_same=1;
        if prev_au=8 and au_id=5 and datadate >= '04dec1989'd then merger_same=1;
        if prev_au=3 and au_id=7 and datadate >= '01jul1998'd then merger_same=1;
        if prev_au=2 and au_id=4 and (fyear=1989 or fyear=1990) then merger_adj=1;
        if prev_au=8 and au_id=5 and (fyear=1989 or fyear=1990) then merger_adj=1;
        if prev_au=3 and au_id=7 and (fyear=1998 or fyear=1999) then merger_adj=1;
    end;
    if au_known then do;
        if consecutive and prev_known and (au_id=prev_au or merger_same) then do;
            sp_id=prev_sp;
            tenure=prev_ten+1;
        end;
        else do;
            sp_seq+1;
            sp_id=sp_seq;
            tenure=1;
            if not missing(prev_fyear) then uncertain_start=1;
        end;
        if consecutive and prev_known and au_id=prev_au then do;
            sp_raw=prev_spraw;
            tenure_raw=prev_tenraw+1;
        end;
        else do;
            spraw_seq+1;
            sp_raw=spraw_seq;
            tenure_raw=1;
        end;
        if consecutive and prev_known and (au_id=prev_au or merger_adj) then do;
            sp_adj=prev_spadj;
            tenure_adj=prev_tenadj+1;
        end;
        else do;
            spadj_seq+1;
            sp_adj=spadj_seq;
            tenure_adj=1;
        end;
    end;
    else do;
        sp_seq+1;
        sp_id=sp_seq;
        spraw_seq+1;
        sp_raw=spraw_seq;
        spadj_seq+1;
        sp_adj=spadj_seq;
        tenure=.;
        tenure_raw=.;
        tenure_adj=.;
        if au_id=9 then au9=1;
        else au9=0;
    end;
    if au_known then au9=0;
    prev_fyear=fyear;
    prev_au=au_id;
    prev_known=au_known;
    prev_ten=tenure;
    prev_tenraw=tenure_raw;
    prev_tenadj=tenure_adj;
    prev_sp=sp_id;
    prev_spraw=sp_raw;
    prev_spadj=sp_adj;
    keep gvkey fyear au au_id au_known au9 datadate sp_id sp_raw tenure tenure_raw
         sp_adj tenure_adj gap_reset uncertain_start merger_same merger_adj;
run;

/* A spell is completed only when the next unique fiscal year has a different
   identified auditor. Unknown codes and missing years do not prove completion. */
proc sql;
    create table aud_next as
    select a.gvkey, a.fyear, a.sp_id, a.sp_raw, a.sp_adj,
           a.tenure, a.tenure_raw, a.tenure_adj,
           a.uncertain_start, a.gap_reset, a.merger_same, a.merger_adj, a.au9,
           a.au_id, a.au_known, b.fyear as next_fyear, b.au_id as next_au,
           b.au_known as next_known, b.datadate as next_date
    from aud_hist as a
    left join aud_hist as b
      on a.gvkey=b.gvkey and b.fyear=a.fyear+1;
quit;

data aud_close;
    set aud_next;
    fam_merge=0;
    fam_merge_adj=0;
    if next_fyear=fyear+1 and au_known=1 and next_known=1 then do;
        if au_id=2 and next_au=4 and next_date >= '01oct1989'd then fam_merge=1;
        if au_id=8 and next_au=5 and next_date >= '04dec1989'd then fam_merge=1;
        if au_id=3 and next_au=7 and next_date >= '01jul1998'd then fam_merge=1;
        if au_id=2 and next_au=4 and (next_fyear=1989 or next_fyear=1990) then fam_merge_adj=1;
        if au_id=8 and next_au=5 and (next_fyear=1989 or next_fyear=1990) then fam_merge_adj=1;
        if au_id=3 and next_au=7 and (next_fyear=1998 or next_fyear=1999) then fam_merge_adj=1;
    end;
    close_fam=(next_fyear=fyear+1 and au_known=1 and next_known=1
        and au_id ne next_au and fam_merge=0);
    close_raw=(next_fyear=fyear+1 and au_known=1 and next_known=1
        and au_id ne next_au);
    close_adj=(next_fyear=fyear+1 and au_known=1 and next_known=1
        and au_id ne next_au and fam_merge_adj=0);
run;

proc summary data=aud_close nway;
    class gvkey sp_id;
    var tenure close_fam;
    output out=fam_spell(drop=_type_ _freq_) max(tenure)=duration max(close_fam)=completed;
run;
proc summary data=aud_close nway;
    class gvkey sp_raw;
    var tenure_raw close_raw;
    output out=raw_spell(drop=_type_ _freq_) max(tenure_raw)=duration_raw
        max(close_raw)=completed_raw;
run;
proc summary data=aud_close nway;
    class gvkey sp_adj;
    var tenure_adj close_adj;
    output out=adj_spell(drop=_type_ _freq_) max(tenure_adj)=duration_adj
        max(close_adj)=completed_adj;
run;
proc sql;
    create table aud_spell as
    select a.*, f.duration, f.completed, d.duration_adj, d.completed_adj,
           (f.completed=1 and f.duration<5) as short_spell,
           r.duration_raw, r.completed_raw,
           (r.completed_raw=1 and r.duration_raw<5) as short_spell_raw,
           (d.completed_adj=1 and d.duration_adj<5) as short_spell_adj
    from aud_close as a
    left join fam_spell as f on a.gvkey=f.gvkey and a.sp_id=f.sp_id
    left join raw_spell as r on a.gvkey=r.gvkey and a.sp_raw=r.sp_raw
    left join adj_spell as d on a.gvkey=d.gvkey and a.sp_adj=d.sp_adj;
quit;

/* Jones (1991) industry-year estimates: OIADP less OANCF, scaled by average
   total assets; PPE and annual sales change use that same denominator. */
data jcheck;
    set comp_panel;
    j_window=(fyear>=1988 and fyear<=2006);
    j_sic=(not missing(sic2) and not ((sic2>=60 and sic2<=69)
        or (sic2>=90 and sic2<=99)));
    j_aqc=(missing(aqc) or aqc<=0);
    j_cur=(curcd='USD' and lag_curcd='USD');
    j_lag=0;
    if not missing(lag_date) and not missing(lag_fyear) then do;
        if fyear=lag_fyear+1 then j_lag=1;
    end;
    j_month=(lag_months>=10 and lag_months<=14);
    j_data=(nmiss(at,lag_at,oiadp,oancf,ppent,sale,lag_sale)=0 and at>0 and lag_at>0);
run;
proc sql;
    title 'Jones reference screen counts';
    select count(*) as total_rows, sum(j_window=1) as study_window,
           sum(j_window=1 and j_sic=1) as classified_industries,
           sum(j_window=1 and j_sic=1 and j_aqc=1) as no_reported_aqc,
           sum(j_window=1 and j_sic=1 and j_aqc=1 and j_cur=1) as usd_adjacent,
           sum(j_window=1 and j_sic=1 and j_aqc=1 and j_cur=1 and j_lag=1) as dated_lag,
           sum(j_window=1 and j_sic=1 and j_aqc=1 and j_cur=1 and j_lag=1
               and j_month=1) as annual_gap,
           sum(j_window=1 and j_sic=1 and j_aqc=1 and j_cur=1 and j_lag=1
               and j_month=1 and j_data=1) as complete_jones
    from jcheck;
    title;
quit;
data jbase;
    set comp_panel;
    if fyear>=1988 and fyear<=2006 and not missing(sic2);
    if (sic2>=60 and sic2<=69) or (sic2>=90 and sic2<=99) then delete;
    if aqc>0 then delete;
    if curcd ne 'USD' or lag_curcd ne 'USD' then delete;
    if missing(lag_date) or missing(lag_fyear) then delete;
    if fyear ne lag_fyear+1 then delete;
    if lag_months < 10 or lag_months > 14 then delete;
    if nmiss(at,lag_at,oiadp,oancf,ppent,sale,lag_sale)=0 and at>0 and lag_at>0;
    avg_at=(at+lag_at)/2;
    if avg_at>0 then do;
        ta=(oiadp-oancf)/avg_at;
        cflow=oancf/avg_at;
        ppe=ppent/avg_at;
        drev=(sale-lag_sale)/avg_at;
    end;
    if nmiss(ta,cflow,ppe,drev)=0;
    keep gvkey fyear sic2 ta cflow ppe drev;
run;
proc sort data=jbase; by sic2 fyear; run;
proc univariate data=jbase noprint;
    by sic2 fyear;
    var ta cflow;
    output out=jcut pctlpts=1 99 pctlpre=ta_ cflow_ pctlname=p1 p99;
run;
data jtrim0;
    merge jbase(in=a) jcut;
    by sic2 fyear;
    if a and not missing(ta_p1) and not missing(ta_p99)
        and not missing(cflow_p1) and not missing(cflow_p99);
    if ta>=ta_p1 and ta<=ta_p99 and cflow>=cflow_p1 and cflow<=cflow_p99;
run;
proc summary data=jtrim0 nway;
    class sic2 fyear;
    var ta;
    output out=jcount(drop=_type_ _freq_) n=n_jones;
run;
proc sort data=jtrim0; by sic2 fyear; run;
proc sort data=jcount; by sic2 fyear; run;
data jfit;
    merge jtrim0(in=a) jcount(in=b);
    by sic2 fyear;
    if a and b and n_jones>=8;
run;
proc reg data=jfit outest=jcoef noprint;
    by sic2 fyear;
    model ta=ppe drev;
    output out=jres r=da;
run;
quit;
data jres;
    set jres;
    if not missing(da);
    keep gvkey fyear da;
run;

/* Industry sales ratio uses the full eligible U.S. Compustat industry frame. */
data sale_frame;
    set comp_uniq;
    if fyear>=1987 and fyear<=2006 and not missing(sic2) and curcd='USD';
    if (sic2>=60 and sic2<=69) or (sic2>=90 and sic2<=99) then delete;
    if not missing(sale);
    keep gvkey fyear sic2 sale;
run;

proc sql;
    create table sale_total as
    select sic2, fyear, sum(sale) as ind_sale
    from sale_frame
    group by sic2, fyear;
    create table sale_ratio as
    select a.sic2, a.fyear, a.ind_sale as sale_now,
           b.ind_sale as sale_prior,
           (a.ind_sale/b.ind_sale) as indsal
    from sale_total as a
    left join sale_total as b
      on a.sic2=b.sic2 and b.fyear=a.fyear-1;
quit;

/* Select the latest valid primary annual U.S. EPS summary strictly before
   the earnings announcement. The same-day selection is retained separately. */
data fc_raw;
    set ibes.statsum_epsus(keep=ticker cusip statpers measure fiscalp fpi estflag
        curcode numest medest meanest stdev fpedats actual anndats_act actdats_act usfirm curr_act
        where=(fpedats >= '01jan1988'd and fpedats <= '31dec2006'd
        and measure='EPS' and fiscalp='ANN' and fpi='1' and estflag='P' and usfirm=1));
    if not missing(ticker) and not missing(fpedats) and not missing(statpers)
        and not missing(anndats_act);
run;
data fc_use;
    set fc_raw;
    if curcode='USD' and curr_act='USD' and numest>=1 and not missing(medest);
run;
proc sql;
    create table fc_pre_top as
    select ticker, fpedats, anndats_act, max(statpers) as statpre
    from fc_use
    where statpers < anndats_act
    group by ticker, fpedats, anndats_act;
    create table fc_pre0 as
    select a.*
    from fc_use as a inner join fc_pre_top as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats
      and a.anndats_act=b.anndats_act and a.statpers=b.statpre;
    create table fc_pre_tie as
    select ticker, fpedats, anndats_act, statpers, count(*) as n_tie
    from fc_pre0 group by ticker, fpedats, anndats_act, statpers;
    create table fc_pre as
    select a.*
    from fc_pre0 as a inner join fc_pre_tie as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats
      and a.anndats_act=b.anndats_act and a.statpers=b.statpers
    where b.n_tie=1;
    create table fc_same_top as
    select ticker, fpedats, anndats_act, max(statpers) as statsame
    from fc_use
    where statpers <= anndats_act
    group by ticker, fpedats, anndats_act;
    create table fc_same0 as
    select a.*
    from fc_use as a inner join fc_same_top as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats
      and a.anndats_act=b.anndats_act and a.statpers=b.statsame;
    create table fc_same_tie as
    select ticker, fpedats, anndats_act, statpers, count(*) as n_tie
    from fc_same0 group by ticker, fpedats, anndats_act, statpers;
    create table fc_same as
    select a.*
    from fc_same0 as a inner join fc_same_tie as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats
      and a.anndats_act=b.anndats_act and a.statpers=b.statpers
    where b.n_tie=1;
    create table fc_ann as
    select ticker, fpedats, count(distinct anndats_act) as n_ann
    from fc_use group by ticker, fpedats;
    create table fc_pair0 as
    select p.ticker, p.cusip, p.fpedats, p.anndats_act,
           p.statpers as statpre, p.medest as medpre, p.meanest as meanpre,
           p.numest as npre, p.stdev as sdpre, p.actual as sum_actual,
           p.curcode, p.curr_act,
           s.statpers as statsame, s.medest as medsame,
           s.numest as nsame, s.stdev as sdsame,
           c.n_ann
    from fc_pre as p
    left join fc_same as s
      on p.ticker=s.ticker and p.fpedats=s.fpedats
      and p.anndats_act=s.anndats_act
    left join fc_ann as c on p.ticker=c.ticker and p.fpedats=c.fpedats;
quit;
data fc_pair;
    set fc_pair0;
    if n_ann=1;
    horizon=intck('month',statpre,anndats_act);
    horizon_fye=intck('month',statpre,fpedats);
    if not missing(statsame) then horizon_same=intck('month',statsame,anndats_act);
run;

/* Use only date-valid high-quality IBES/CRSP ticker links. A key with multiple
   distinct PERMNOs or GVKEYs is retained as ambiguous for the loss counts. */
data ib_link;
    set wrdsapps.ibcrsphist(keep=ticker permno sdate edate ncusip score);
    if permno>0 and score in (0,1);
run;
data ccm_link;
    set ccm.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linkprim linktype liid);
    permno=lpermno;
    if not missing(gvkey) and permno>0 and linktype in ('LC','LU')
        and linkprim in ('P','C');
    if linkprim='P' then linkrank=2;
    else linkrank=1;
    keep gvkey permno linkdt linkenddt linkprim linktype liid linkrank;
run;
proc sql;
    create table ib_perm_cand as
    select f.ticker, f.fpedats, f.anndats_act, f.statpre,
           l.permno, l.ncusip
    from fc_pair as f
    left join ib_link as l
      on f.ticker=l.ticker
      and (missing(l.sdate) or l.sdate<=f.statpre)
      and (missing(l.edate) or l.edate>=f.statpre);
    create table ib_perm as
    select ticker, fpedats, anndats_act, statpre,
           count(*) as n_iblink, count(distinct permno) as n_permno,
           min(permno) as permno, min(ncusip) as link_cusip
    from ib_perm_cand
    group by ticker, fpedats, anndats_act, statpre;
    create table gv_cand0 as
    select f.ticker, f.fpedats, f.anndats_act, f.statpre,
           p.permno, c.gvkey, c.linkprim, c.linkrank
    from fc_pair as f
    inner join ib_perm as p
      on f.ticker=p.ticker and f.fpedats=p.fpedats
      and f.anndats_act=p.anndats_act and f.statpre=p.statpre
      and p.n_permno=1
    left join ccm_link as c
      on p.permno=c.permno
      and (missing(c.linkdt) or c.linkdt<=f.statpre)
      and (c.linkenddt>=f.statpre or c.linkenddt=.E);
    create table gv_rank as
    select ticker, fpedats, anndats_act, statpre, max(linkrank) as best_rank
    from gv_cand0 group by ticker, fpedats, anndats_act, statpre;
    create table gv_best as
    select a.*
    from gv_cand0 as a inner join gv_rank as b
      on a.ticker=b.ticker and a.fpedats=b.fpedats
      and a.anndats_act=b.anndats_act and a.statpre=b.statpre
      and a.linkrank=b.best_rank;
    create table ib_gv as
    select ticker, fpedats, anndats_act, statpre,
           count(distinct gvkey) as n_gvkey, min(gvkey) as gvkey,
           min(permno) as permno
    from gv_best group by ticker, fpedats, anndats_act, statpre;
    create table fc_linked as
    select f.*, p.n_iblink, p.n_permno, p.link_cusip,
           g.n_gvkey, g.gvkey, g.permno,
           (not missing(f.cusip) and not missing(p.link_cusip)
            and substr(f.cusip,1,8) ne substr(p.link_cusip,1,8)) as cusip_mismatch
    from fc_pair as f
    left join ib_perm as p
      on f.ticker=p.ticker and f.fpedats=p.fpedats
      and f.anndats_act=p.anndats_act and f.statpre=p.statpre
    left join ib_gv as g
      on f.ticker=g.ticker and f.fpedats=g.fpedats
      and f.anndats_act=g.anndats_act and f.statpre=g.statpre;
quit;

/* Adjusted annual I/B/E/S actuals: exact current-period pair check plus a
   dated GVKEY history for the previous-fiscal-year POSUE control. */
data act_raw;
    set ibes.act_epsus(keep=ticker cusip pends anndats value measure pdicity
        usfirm curr_act
        where=(pends >= '01jan1987'd and pends <= '31dec2006'd
        and measure='EPS' and pdicity='ANN' and usfirm=1));
    if not missing(ticker) and not missing(pends) and not missing(anndats)
        and not missing(value);
    act_id=_n_;
run;
proc sql;
    create table act_exact as
    select f.ticker, f.fpedats, f.anndats_act,
           count(a.value) as n_exact, min(a.value) as act_min,
           max(a.value) as act_max, min(a.curr_act) as act_cur
    from fc_linked as f
    left join act_raw as a
      on f.ticker=a.ticker and f.fpedats=a.pends
      and f.anndats_act=a.anndats and a.curr_act='USD'
    group by f.ticker, f.fpedats, f.anndats_act;
    create table act_cand as
    select a.act_id, a.ticker, a.pends, a.anndats, a.value,
           l.permno, c.gvkey
    from act_raw as a
    inner join ib_link as l
      on a.ticker=l.ticker
      and (missing(l.sdate) or l.sdate<=a.anndats)
      and (missing(l.edate) or l.edate>=a.anndats)
    inner join ccm_link as c
      on l.permno=c.permno
      and (missing(c.linkdt) or c.linkdt<=a.anndats)
      and (c.linkenddt>=a.anndats or c.linkenddt=.E);
    create table act_map as
    select act_id, count(distinct gvkey) as n_gvkey, min(gvkey) as gvkey
    from act_cand group by act_id;
    create table act_gv0 as
    select a.gvkey, b.pends, b.value, b.ticker, b.anndats
    from act_map as a inner join act_raw as b on a.act_id=b.act_id
    where a.n_gvkey=1 and b.curr_act='USD';
    create table act_gv as
    select gvkey, pends, min(value) as act_value,
           max(value) as act_max, count(*) as n_act_rows
    from act_gv0 group by gvkey, pends;
quit;

/* Unadjusted IBES counterparts are read only to verify the common split basis.
   They do not replace the adjusted primary EPS series. */
data fc_unadj_raw;
    set ibes.statsumu_epsus(keep=ticker statpers fpedats measure fiscalp fpi estflag
        curcode numest meanest usfirm
        where=(fpedats >= '01jan1988'd and fpedats <= '31dec2006'd
        and measure='EPS' and fiscalp='ANN' and fpi='1' and estflag='P'
        and usfirm=1 and curcode='USD'));
    if not missing(ticker) and not missing(statpers) and not missing(fpedats)
        and not missing(meanest) and numest>=1;
run;
data act_unadj_raw;
    set ibes.actu_epsus(keep=ticker pends anndats value measure pdicity usfirm curr_act
        where=(pends >= '01jan1987'd and pends <= '31dec2006'd
        and measure='EPS' and pdicity='ANN' and usfirm=1 and curr_act='USD'));
    if not missing(ticker) and not missing(pends) and not missing(anndats)
        and not missing(value);
run;
proc sql;
    create table fc_unadj_key as
    select f.ticker, f.fpedats, f.statpre, count(u.meanest) as n_unadj_forecast,
           min(u.meanest) as unadj_mean, max(u.meanest) as unadj_mean_max
    from fc_pair as f
    left join fc_unadj_raw as u
      on f.ticker=u.ticker and f.fpedats=u.fpedats and f.statpre=u.statpers
    group by f.ticker, f.fpedats, f.statpre;
    create table act_unadj_key as
    select f.ticker, f.fpedats, f.anndats_act,
           count(a.value) as n_unadj_actual, min(a.value) as unadj_actual,
           max(a.value) as unadj_actual_max
    from fc_pair as f
    left join act_unadj_raw as a
      on f.ticker=a.ticker and f.fpedats=a.pends and f.anndats_act=a.anndats
    group by f.ticker, f.fpedats, f.anndats_act;
quit;

/* Beginning-of-fiscal-year CRSP price: the last monthly observation at the
   prior fiscal close; validity is tested on each actual CRSP quote date. */
data msf;
    set crsp.msf(keep=permno date prc shrout cfacshr cfacpr
        where=(date >= '01jan1987'd and date <= '31dec2007'd));
    if permno>0 and not missing(date);
    monthkey=intnx('month',date,0,'b');
    if not missing(prc) then price=abs(prc);
run;
data px_target;
    set comp_panel;
    if fyear>=1988 and fyear<=2006;
    px_month=intnx('month',datadate,-12,'b');
    if not missing(lag_date) and not missing(lag_fyear) then do;
        if fyear=lag_fyear+1 then px_month=intnx('month',lag_date,0,'b');
    end;
    keep gvkey fyear datadate px_month;
run;
proc sql;
    create table px_cand as
    select a.gvkey, a.fyear, a.datadate, a.px_month,
           m.permno, m.date as quote_date, m.price, m.shrout,
           m.cfacshr, m.cfacpr, c.linkprim, c.linkrank
    from px_target as a
    inner join msf as m on m.monthkey=a.px_month and m.price>0
    inner join ccm_link as c
      on c.gvkey=a.gvkey and c.permno=m.permno
      and (missing(c.linkdt) or c.linkdt<=m.date)
      and (c.linkenddt>=m.date or c.linkenddt=.E);
    create table px_rank as
    select gvkey, fyear, datadate, max(linkrank) as best_rank
    from px_cand group by gvkey, fyear, datadate;
    create table px_best as
    select a.*
    from px_cand as a inner join px_rank as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
      and a.datadate=b.datadate and a.linkrank=b.best_rank;
    create table px_key as
    select gvkey, fyear, datadate, count(*) as n_rows,
           count(distinct permno) as n_permno,
           min(permno) as permno, min(quote_date) as quote_date,
           min(price) as price_min, max(price) as price_max,
           min(shrout) as shr_min, max(shrout) as shr_max,
           min(cfacshr) as cfs_min, max(cfacshr) as cfs_max,
           min(cfacpr) as cfp_min, max(cfacpr) as cfp_max
    from px_best group by gvkey, fyear, datadate;
    create table px_one as
    select gvkey, fyear, datadate, permno, quote_date,
           price_min as price, shr_min as shrout,
           cfs_min as cfacshr, cfp_min as cfacpr,
           n_rows, n_permno
    from px_key
    where n_permno=1 and price_min=price_max and shr_min=shr_max
      and cfs_min=cfs_max and cfp_min=cfp_max;
quit;

/* The fiscal-period row is matched on the actual IBES fiscal-period end date.
   Conflicting ticker-to-firm candidates for one Compustat firm-year are not
   arbitrarily resolved. */
proc sql;
    create table fc_comp0 as
    select f.*, c.datadate, c.fyear, c.fyr, c.sich, c.au,
           c.at, c.lag_at, c.lag_date, c.lag_months, c.lag_curcd,
           c.oiadp, c.oancf, c.ppent, c.sale, c.lag_sale, c.ib, c.ni,
           c.dlc, c.dltt, c.lt, c.prcc_f, c.aqc, c.csho, c.lag_csho,
           c.cshpri, c.cshfd, c.ajex, c.curcd, c.fic, c.sic2, c.age
    from fc_linked as f
    inner join comp_panel as c
      on f.gvkey=c.gvkey and f.fpedats=c.datadate
    where f.n_permno=1 and f.n_gvkey=1;
    create table fc_comp_key as
    select gvkey, fyear, count(*) as n_forecast_keys
    from fc_comp0 group by gvkey, fyear;
    create table fc_comp as
    select a.*
    from fc_comp0 as a inner join fc_comp_key as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.n_forecast_keys=1;
    create table act_gv_ok as
    select gvkey, pends, act_value, n_act_rows
    from act_gv where act_value=act_max;
    create table fc_actual0 as
    select f.*, a.act_value as actual_eps, a.n_act_rows as actual_rows,
           p.act_value as prior_eps, p.n_act_rows as prior_rows,
           x.n_exact, x.act_min, x.act_max, x.act_cur,
           u.n_unadj_actual, u.unadj_actual, u.unadj_actual_max,
           v.n_unadj_forecast, v.unadj_mean, v.unadj_mean_max,
           d.da, s.indsal, h.tenure, h.tenure_raw, h.short_spell,
           h.au_id, h.short_spell_raw, h.short_spell_adj, h.tenure_adj,
           h.uncertain_start, h.gap_reset, h.merger_same, h.merger_adj, h.au9,
           q.price, q.shrout as crsp_shrout, q.cfacshr as cfacshr_start,
           q.cfacpr as cfacpr_start, q.quote_date, q.permno as px_permno,
           q.n_rows as px_rows, q.n_permno as px_permnos
    from fc_comp as f
    left join act_gv_ok as a
      on f.gvkey=a.gvkey and f.datadate=a.pends
    left join act_gv_ok as p
      on f.gvkey=p.gvkey and f.lag_date=p.pends
    left join act_exact as x
      on f.ticker=x.ticker and f.fpedats=x.fpedats
      and f.anndats_act=x.anndats_act
    left join act_unadj_key as u
      on f.ticker=u.ticker and f.fpedats=u.fpedats
      and f.anndats_act=u.anndats_act
    left join fc_unadj_key as v
      on f.ticker=v.ticker and f.fpedats=v.fpedats and f.statpre=v.statpre
    left join jres as d
      on f.gvkey=d.gvkey and f.fyear=d.fyear
    left join sale_ratio as s
      on f.sic2=s.sic2 and f.fyear=s.fyear
    left join aud_spell as h
      on f.gvkey=h.gvkey and f.fyear=h.fyear
    left join px_one as q
      on f.gvkey=q.gvkey and f.fyear=q.fyear and f.datadate=q.datadate;
quit;

/* Split-factor diagnostics use the same dated IBES-linked issue and a monthly
   CRSP factor. Month-end factors are an explicit approximation for any split
   that falls inside the announcement month. */
proc sql;
    create table fact_fye as
    select b.gvkey, b.fyear, count(distinct m.permno) as n_fye_perm,
           min(m.cfacshr) as cfacshr_fye, min(m.cfacpr) as cfacpr_fye,
           min(m.date) as fye_quote, max(m.date) as fye_quote_max
    from fc_actual0 as b
    inner join msf as m
      on m.permno=b.permno and m.monthkey=intnx('month',b.datadate,0,'b')
    inner join ccm_link as c
      on c.gvkey=b.gvkey and c.permno=b.permno
      and (missing(c.linkdt) or c.linkdt<=m.date)
      and (c.linkenddt>=m.date or c.linkenddt=.E)
    group by b.gvkey, b.fyear;
    create table fact_ann as
    select b.gvkey, b.fyear, count(distinct m.permno) as n_ann_perm,
           min(m.cfacshr) as cfacshr_ann, min(m.cfacpr) as cfacpr_ann,
           min(m.date) as ann_quote, max(m.date) as ann_quote_max
    from fc_actual0 as b
    inner join msf as m
      on m.permno=b.permno and m.monthkey=intnx('month',b.anndats_act,0,'b')
    inner join ccm_link as c
      on c.gvkey=b.gvkey and c.permno=b.permno
      and (missing(c.linkdt) or c.linkdt<=m.date)
      and (c.linkenddt>=m.date or c.linkenddt=.E)
    group by b.gvkey, b.fyear;
    create table fact_pre as
    select b.gvkey, b.fyear, count(distinct m.permno) as n_pre_perm,
           min(m.cfacshr) as cfacshr_pre, min(m.cfacpr) as cfacpr_pre,
           min(m.date) as pre_quote, max(m.date) as pre_quote_max
    from fc_actual0 as b
    inner join msf as m
      on m.permno=b.permno and m.monthkey=intnx('month',b.statpre,0,'b')
    inner join ccm_link as c
      on c.gvkey=b.gvkey and c.permno=b.permno
      and (missing(c.linkdt) or c.linkdt<=m.date)
      and (c.linkenddt>=m.date or c.linkenddt=.E)
    group by b.gvkey, b.fyear;
quit;
proc sql;
    create table final0 as
    select b.*, f.cfacshr_fye, f.cfacpr_fye, f.fye_quote,
           a.cfacshr_ann, a.cfacpr_ann, a.ann_quote,
           p.cfacshr_pre, p.cfacpr_pre, p.pre_quote
    from fc_actual0 as b
    left join fact_fye as f on b.gvkey=f.gvkey and b.fyear=f.fyear
    left join fact_ann as a on b.gvkey=a.gvkey and b.fyear=a.fyear
    left join fact_pre as p on b.gvkey=p.gvkey and b.fyear=p.fyear;
quit;

data final1;
    set final0;
    length bign bign_2002 short longten short_raw long_raw short_adj long_adj 8;
    exact_actual=0;
    if n_exact=1 and not missing(act_min) and not missing(act_max)
        and not missing(sum_actual) and act_min=act_max then
        exact_actual=(abs(act_min-sum_actual)<=1e-7);
    if exact_actual=1 then actual_eps=act_min;
    if au_id in (1,2,3,4,5,6,7,8) then bign=1;
    else if au_id>=10 and au_id<=27 then bign=0;
    else bign=.;
    if au_id in (2,3,4,5,6,7,8) then bign=1;
    if au_id=1 then do;
        if fyear<=2001 then bign=1;
        else bign=0;
    end;
    bign_2002=bign;
    if au_id=1 and fyear=2002 then bign_2002=1;
    if not missing(tenure) then do;
        short=(tenure>1 and tenure<4);
        longten=(tenure>=15);
    end;
    if not missing(tenure_raw) then do;
        short_raw=(tenure_raw>1 and tenure_raw<4);
        long_raw=(tenure_raw>=15);
    end;
    if not missing(tenure_adj) then do;
        short_adj=(tenure_adj>1 and tenure_adj<4);
        long_adj=(tenure_adj>=15);
    end;
    if not missing(indsal) and not missing(oancf) and at>0 and lag_at>0
        then avg_at=(at+lag_at)/2;
    else avg_at=.;
    if avg_at>0 and not missing(ib) then roa=ib/avg_at;
    if avg_at>0 and not missing(oancf) then cflow=oancf/avg_at;
    if at>0 then size=log(at);
    if at>0 and not missing(dlc) and not missing(dltt) then lever=(dlc+dltt)/at;
    if at>0 and not missing(lt) then lever_lt=lt/at;
    if not missing(actual_eps) and not missing(prior_eps) then posue=(actual_eps>prior_eps);
    if not missing(da) and avg_at>0 then da_dol=da*avg_at;
    if not missing(da_dol) and cshpri>0 then do;
        da_ps_pri_raw=da_dol/cshpri;
        if cfacshr_fye>0 then da_ps_pri=da_ps_pri_raw/cfacshr_fye;
        da_ps_cf=da_ps_pri_raw;
        if ajex>0 then da_ps_ajex=da_ps_pri_raw/ajex;
    end;
    if not missing(da_dol) and cshfd>0 and cfacshr_fye>0
        then da_ps_fd=(da_dol/cshfd)/cfacshr_fye;
    if not missing(da_dol) and csho>0 and cfacshr_fye>0
        then da_ps_csho=(da_dol/csho)/cfacshr_fye;
    if not missing(da_dol) and csho>0 and cfacshr_fye>0
        then da_ps_csho_cf=(da_dol/csho)/cfacshr_fye;
    if not missing(actual_eps) and not missing(medpre) then do;
        fe=actual_eps-medpre;
        if price>0 and cfacshr_start>0 then fe_price=fe/(price/cfacshr_start);
        if price>0 and cfacpr_start>0 then fe_price_cfpr=fe/(price/cfacpr_start);
        if not missing(da_ps_pri) then do;
            ndeps_pri=actual_eps-da_ps_pri;
            adjfe_pri=ndeps_pri-medpre;
        end;
        if not missing(da_ps_fd) then do;
            ndeps_fd=actual_eps-da_ps_fd;
            adjfe_fd=ndeps_fd-medpre;
        end;
        if not missing(da_ps_csho) then do;
            ndeps_csho=actual_eps-da_ps_csho;
            adjfe_csho=ndeps_csho-medpre;
        end;
        if not missing(da_ps_cf) then do;
            ndeps_cf=actual_eps-da_ps_cf;
            adjfe_cf=ndeps_cf-medpre;
        end;
        if not missing(da_ps_ajex) then do;
            ndeps_ajex=actual_eps-da_ps_ajex;
            adjfe_ajex=ndeps_ajex-medpre;
        end;
        if not missing(medsame) then do;
            fe_same=actual_eps-medsame;
            if not missing(da_ps_pri) then do;
                ndeps_same=actual_eps-da_ps_pri;
                adjfe_same=ndeps_same-medsame;
            end;
        end;
    end;
    if not missing(fe) then mbe=(fe>=0);
    if not missing(fe_same) then mbe_same=(fe_same>=0);
    price_ok=(price>0);
    basic_ok=(not missing(gvkey) and fyear>=1988 and fyear<=2006 and not missing(sic2)
        and not (sic2>=60 and sic2<=69) and not (sic2>=90 and sic2<=99));
    acquisition_ok=(missing(aqc) or aqc<=0);
    tenure_ok=(not missing(tenure) and tenure>1 and short_spell ne 1);
    current_ok=(exact_actual=1 and not missing(prior_eps)
        and not missing(posue));
    scale_ok=(curcd='USD' and curcode='USD' and curr_act='USD'
        and cshpri>0 and cfacshr_fye>0 and not missing(da_ps_pri));
    controls_ok=(not missing(horizon) and npre>=1 and not missing(sdpre)
        and not missing(indsal) and not missing(cflow) and not missing(bign)
        and not missing(size) and not missing(age) and not missing(roa)
        and not missing(posue) and not missing(lever));
    core_base=basic_ok and acquisition_ok and current_ok and price_ok
        and controls_ok and not missing(da);
    core=core_base and tenure_ok and scale_ok;
    sample_base=(core and not missing(adjfe_pri) and adjfe_pri<0);
    sample_fye=sample_base and not missing(horizon_fye);
    sample_raw=(core_base and scale_ok and not missing(tenure_raw) and tenure_raw>1
        and short_spell_raw ne 1 and not missing(adjfe_pri) and adjfe_pri<0);
    sample_adj=(core_base and scale_ok and not missing(tenure_adj) and tenure_adj>1
        and short_spell_adj ne 1 and not missing(adjfe_pri) and adjfe_pri<0);
    sample_bign02=sample_base and not missing(bign_2002);
    sample_aqc=sample_base and not missing(aqc);
    sample_lt=sample_base and not missing(lever_lt);
    sample_same=(core and not missing(statsame) and not missing(medsame)
        and not missing(horizon_same) and nsame>=1 and not missing(sdsame) and not missing(adjfe_same)
        and adjfe_same<0);
    sample_fd=(core_base and tenure_ok and cshfd>0 and not missing(da_ps_fd)
        and not missing(adjfe_fd) and adjfe_fd<0);
    sample_csho=(core_base and tenure_ok and csho>0 and not missing(da_ps_csho)
        and not missing(adjfe_csho) and adjfe_csho<0);
    sample_cf=(core_base and tenure_ok and not missing(da_ps_cf)
        and not missing(adjfe_cf) and adjfe_cf<0);
    sample_ajex=(core_base and tenure_ok and not missing(da_ps_ajex)
        and not missing(adjfe_ajex) and adjfe_ajex<0);
    if lag_csho>0 and crsp_shrout>0 then share_ratio=lag_csho/(crsp_shrout/1000);
run;

/* Keep one row per GVKEY/fiscal year and preserve aggregate construction checks. */
proc sql;
    create table final_key as
    select gvkey, fyear, count(*) as nrow
    from final1 group by gvkey, fyear;
    create table final_unique as
    select a.*
    from final1 as a inner join final_key as b
      on a.gvkey=b.gvkey and a.fyear=b.fyear
    where b.nrow=1;
quit;

proc sql;
    title 'Input, linkage, accrual, and sample attrition counts';
    select count(*) as standard_comp_rows, min(fyear) as first_year,
           max(fyear) as last_year from comp_raw;
    select sum(nrow>1) as duplicated_firm_year_keys,
           sum(case when nrow>1 then nrow else 0 end) as rows_in_duplicate_keys
    from comp_key;
    select count(*) as ibes_annual_primary_us_rows from fc_raw;
    select count(*) as usd_eligible_forecast_rows from fc_use;
    select count(*) as unique_preann_forecast_keys from fc_pre;
    select count(*) as unique_same_day_forecasts from fc_same;
    select count(*) as ibes_linked_keys, sum(n_permno ne 1) as permno_ambiguous,
           sum(n_gvkey ne 1) as gvkey_ambiguous,
           sum(cusip_mismatch=1) as dated_cusip_differences from fc_linked;
    select count(*) as matched_compustat_ibes_keys from fc_comp;
    select count(*) as matched_firm_years,
           sum(n_forecast_keys>1) as multiple_tickers_per_firm_year
    from fc_comp_key;
    select count(*) as exact_adjusted_actual_pairs,
           sum(n_exact>1) as duplicate_actual_pair_keys,
           sum(act_min ne act_max) as conflicting_actual_pair_keys
    from act_exact;
    select count(*) as unadjusted_counterpart_rows,
           sum(n_unadj_forecast=1) as unique_unadjusted_forecasts,
           sum(n_unadj_actual=1) as unique_unadjusted_actuals
    from final_unique;
    select sum(n_unadj_forecast=1 and cfacshr_pre>0) as forecast_basis_tests,
           sum(n_unadj_forecast=1 and cfacshr_pre>0 and
               abs(meanpre-unadj_mean/cfacshr_pre)<=0.005*(1+1/cfacshr_pre)+1e-6)
               as forecast_basis_matches,
           sum(n_unadj_actual=1 and cfacshr_ann>0) as actual_basis_tests,
           sum(n_unadj_actual=1 and cfacshr_ann>0 and
               abs(actual_eps-unadj_actual/cfacshr_ann)<=0.005*(1+1/cfacshr_ann)+1e-6)
               as actual_basis_matches
    from final_unique;
    select count(*) as jones_reference_rows from jbase;
    select count(*) as jones_trimmed_rows from jtrim0;
    select count(*) as jones_fit_rows from jfit;
    select count(*) as jones_residual_rows from jres;
    select count(*) as unique_firm_years from final_unique;
    select count(*) as baseline_rows, count(distinct gvkey) as baseline_firms,
           mean(mbe) as mbe_rate
    from final_unique where sample_base=1;
    select sum(basic_ok=1) as eligible_industry_years,
           sum(acquisition_ok=1) as acquisition_screen_pass,
           sum(tenure_ok=1) as tenure_screen_pass,
           sum(current_ok=1) as actual_and_prior_eps_complete,
           sum(scale_ok=1) as primary_share_currency_ok,
           sum(controls_ok=1) as controls_complete,
           sum(core=1) as core_complete
    from final_unique;
    select sum(core=1) as core_complete,
           sum(sample_base=1) as baseline_mbe,
           sum(sample_fye=1) as fye_horizon,
           sum(sample_raw=1) as raw_code_tenure,
           sum(sample_adj=1) as adjacent_merger_tenure,
           sum(sample_bign02=1) as bign_2002,
           sum(sample_aqc=1) as aqc_complete,
           sum(sample_lt=1) as lt_leverage,
           sum(sample_same=1) as same_day_timing,
           sum(sample_fd=1) as cshfd_denom,
           sum(sample_csho=1) as csho_denom,
           sum(sample_cf=1) as cfacshr_basis,
           sum(sample_ajex=1) as ajex_basis
    from final_unique;
    select sum(au9=1) as pooled_other_auditor_rows,
           sum(missing(au_id)) as missing_auditor_rows,
           sum(au_id=0) as unaudited_rows,
           sum(merger_same=1) as strict_merger_transition_rows,
           sum(merger_adj=1) as adjacent_window_merger_rows,
           sum(uncertain_start=1) as observed_auditor_change_rows,
           sum(gap_reset=1) as auditor_history_gap_rows,
           sum(missing(aqc)) as missing_aqc_rows
    from final_unique where fyear>=1988 and fyear<=2006;
    title;
quit;

proc freq data=final_unique;
    tables fyear*sample_base / missing;
run;
proc means data=final_unique n mean std median p25 p75;
    var tenure da_ps_pri da_ps_fd da_ps_csho da_ps_cf da_ps_ajex
        cfacshr_fye cfacshr_ann cfacshr_pre ajex price fe fe_price fe_price_cfpr
        ndeps_pri adjfe_pri share_ratio;
run;

/* Aggregate unit check: Compustat CSHO is in millions; CRSP SHROUT is in
   thousands. Annual and monthly share bases may still differ at intervening splits. */
data final_unit;
    set final_unique;
    if lag_csho>0 and crsp_shrout>0 then share_ratio=lag_csho/(crsp_shrout/1000);
run;
proc means data=final_unit n mean std p1 p50 p99;
    var share_ratio cfacshr_start cfacpr_start cfacshr_fye
        cfacpr_fye ajex;
run;

/* The sample file contains the pooled Table 4 estimation rows and explicit
   alternative eligibility flags. The runner will convert it to data/reg.dta. */
data out.meet_beat_forecast;
    set final_unique;
    keep gvkey fyear sic2 tenure tenure_raw tenure_adj short longten short_raw long_raw short_adj long_adj
         sqtenure sqtenure_raw horizon horizon_fye horizon_same npre nsame
         sdpre sdsame indsal cflow bign bign_2002 size age roa posue lever
         lever_lt mbe mbe_same sample_base sample_fye sample_raw sample_adj sample_bign02
         sample_aqc sample_lt sample_same sample_fd sample_csho sample_cf core
         sample_ajex aqc actual_eps prior_eps medpre medsame fe fe_price fe_price_cfpr
         da da_dol da_ps_pri da_ps_pri_raw da_ps_fd da_ps_csho da_ps_cf da_ps_ajex
         adjfe_pri adjfe_fd adjfe_csho adjfe_cf adjfe_ajex price cshpri cshfd
         csho ajex cfacshr_fye cfacshr_ann cfacshr_pre cfacpr_fye cfacpr_ann
         cfacpr_start quote_date fpedats datadate statpre statsame anndats_act curcd curcode curr_act
         exact_actual tenure_ok short_spell short_spell_raw short_spell_adj uncertain_start
         gap_reset merger_same merger_adj au_id au9 n_exact n_permno n_gvkey cusip_mismatch
         actual_rows prior_rows px_rows px_permnos share_ratio crsp_shrout;
    if not missing(tenure) then sqtenure=tenure*tenure;
    if not missing(tenure_raw) then sqtenure_raw=tenure_raw*tenure_raw;
    label
        gvkey='Compustat firm identifier'
        fyear='Fiscal year'
        sic2='Two-digit historical SIC'
        tenure='Auditor tenure, merger-adjusted'
        sqtenure='Auditor tenure squared'
        tenure_raw='Auditor tenure, raw-code continuity'
        short='Short tenure: years 2-3'
        longten='Long tenure: 15 or more years'
        short_raw='Short tenure, raw-code continuity'
        long_raw='Long tenure, raw-code continuity'
        horizon='Announcement-month forecast horizon'
        horizon_fye='Fiscal-end-month forecast horizon'
        npre='Number of analysts'
        sdpre='Forecast dispersion'
        indsal='Industry sales ratio'
        cflow='Cash flow from operations / average assets'
        bign='Period-specific Big N indicator'
        size='Log total assets'
        age='Compustat age since 1972'
        roa='Income before extraordinary items / average assets'
        posue='Current EPS exceeds prior fiscal-year EPS'
        lever='Debt / total assets: DLC plus DLTT'
        lever_lt='Total liabilities / total assets'
        mbe='Meet or beat using discretionary accruals'
        mbe_same='Meet or beat using same-day forecast'
        da_ps_pri='DA per CSHPRI share adjusted to common CRSP endpoint'
        da_ps_pri_raw='DA per CSHPRI share, unadjusted'
        da_ps_fd='Discretionary accrual dollars / diluted EPS shares'
        da_ps_csho='Discretionary accrual dollars / period-end shares'
        da_ps_cf='DA per CSHPRI share, unadjusted share basis'
        da_ps_ajex='Primary EPS share conversion using Compustat AJEX'
        fe_price='Signed forecast error / CFACSHR split-adjusted beginning price'
        fe_price_cfpr='Signed forecast error / CFACPR-adjusted beginning price';
run;
