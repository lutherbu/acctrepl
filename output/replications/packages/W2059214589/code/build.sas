options errorabend nonumber nodate nocenter linesize=180;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname link "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_ccm" access=readonly;
libname crsp "%sysget(ACCTREPL_SAS_ROOT)/crsp/a_stock" access=readonly;
libname out "data";

title1 'W2059214589: FY1986-2000 extended annual audit-tenure reconstruction';

proc sql;
    create table work.raw as
    select gvkey, datadate, fyear, fyr, fic, indfmt, consol, popsrc, datafmt,
           curcd, hiid, sich, sale, at, act, che, lct, wcap, re, ebit, ib,
           mkvalt, csho, prcc_f, dlc, dltt, lt, rect, rectr, ppegt, dp,
           oiadp, oibdp, oancf, au, auop
    from comp.funda(keep=gvkey datadate fyear fyr fic indfmt consol popsrc datafmt
                         curcd hiid sich sale at act che lct wcap re ebit ib mkvalt csho
                         prcc_f dlc dltt lt rect rectr ppegt dp oiadp oibdp oancf au auop)
    where fic='USA' and indfmt='INDL' and consol='C' and popsrc='D' and datafmt='STD'
      and fyear between 1974 and 2002;

    create table work.dup_year as
    select gvkey, fyear, count(*) as nrows
    from work.raw group by gvkey, fyear having calculated nrows > 1;

    create table work.panel as
    select a.* from work.raw as a
    left join work.dup_year as d on a.gvkey=d.gvkey and a.fyear=d.fyear
    where missing(d.nrows);

    create table work.fy_stability as
    select gvkey, count(*) as rows_86_00, count(fyr) as nonmiss_fyr,
           count(distinct fyr) as n_fyr, min(fyr) as fyr_min, max(fyr) as fyr_max
    from work.panel where fyear between 1986 and 2000 group by gvkey;

    create table work.linkrows as
    select a.gvkey, a.datadate, l.lpermno, m.siccd
    from work.panel as a
    left join link.ccmxpf_linktable(keep=gvkey lpermno linkdt linkenddt linktype linkprim)
      as l on a.gvkey=l.gvkey and l.lpermno>0
          and l.linktype in ('LC','LU') and l.linkprim in ('P','C')
          and (missing(l.linkdt) or l.linkdt<=a.datadate)
          and (missing(l.linkenddt) or l.linkenddt>=a.datadate)
    left join crsp.msenames(keep=permno namedt nameendt siccd) as m
      on l.lpermno=m.permno and m.namedt<=a.datadate
         and (missing(m.nameendt) or m.nameendt>=a.datadate);

quit;

proc sql;
    create table work.listdates as
    select permno, min(namedt) as first_list format=date9.
    from crsp.dsenames(keep=permno namedt exchcd shrcd)
    where not missing(permno) and not missing(namedt)
      and exchcd in (1,2,3) and shrcd in (10,11)
    group by permno;

    /* The numeric-min PERMNO path below is diagnostic only; age uses the issuer-level minimum date across linked classes. */
    create table work.minperm as
    select gvkey, datadate, min(lpermno) as permno_min
    from work.linkrows group by gvkey, datadate;

    create table work.linkinfo as
    select r.gvkey, r.datadate,
           count(distinct r.lpermno) as n_permno,
           count(distinct case when r.siccd between 100 and 9998 then r.siccd else . end) as n_siccd,
           min(r.lpermno) as permno_min,
           min(case when r.siccd between 100 and 9998 then r.siccd else . end) as siccd,
           min(d.first_list) as first_list_firm,
           min(case when r.lpermno=x.permno_min then d.first_list else . end) as first_list_minperm
    from work.linkrows as r
    left join work.minperm as x on r.gvkey=x.gvkey and r.datadate=x.datadate
    left join work.listdates as d on r.lpermno=d.permno
    group by r.gvkey, r.datadate;

    create table work.linked0 as
    select p.*, f.rows_86_00, f.nonmiss_fyr, f.n_fyr, f.fyr_min, f.fyr_max,
           l.n_permno, l.n_siccd, l.siccd as siccd_hist,
           l.first_list_firm, l.first_list_minperm
    from work.panel as p
    left join work.fy_stability as f on p.gvkey=f.gvkey
    left join work.linkinfo as l on p.gvkey=l.gvkey and p.datadate=l.datadate;
quit;

data work.linked;
    set work.linked0;
    length sic_source $1;
    fye_stable=(rows_86_00>0 and nonmiss_fyr=rows_86_00 and n_fyr=1);
    sich_valid=(sich>=100 and sich<=9998);
    siccd_valid=(siccd_hist>=100 and siccd_hist<=9998 and n_siccd=1 and n_permno=1);
    if sich_valid then do; sic_use=sich; sic_source='C'; end;
    else if siccd_valid then do; sic_use=siccd_hist; sic_source='R'; end;
    else do; sic_use=.; sic_source='U'; end;
    if not missing(sic_use) then do;
        sic4=floor(sic_use);
        sic3=floor(sic_use/10);
        sic2=floor(sic_use/100);
    end;
    if not missing(first_list_firm) then age=year(datadate)-year(first_list_firm);
    else age=.;
    age_firm=age;
    if n_permno=1 then age_unique=age; else age_unique=.;
    if not missing(first_list_minperm) then age_minperm=year(datadate)-year(first_list_minperm);
    else age_minperm=.;
    age_ambiguous=(n_permno>1);
    age_changed=(not missing(age) and not missing(age_minperm) and age ne age_minperm);
run;

proc sql;
    create table work.age_link_counts as
    select fyear, count(*) as firm_year_rows,
           sum(n_permno=0) as no_dated_permno,
           sum(n_permno=1) as one_dated_permno,
           sum(n_permno>1) as multiple_dated_permno,
           sum(not missing(age)) as issuer_age_rows,
           sum(not missing(age_unique)) as unique_link_age_rows,
           sum(age_changed=1) as age_differs_from_min_permno
    from work.linked where fyear between 1986 and 2000
    group by fyear order by fyear;
quit;

proc sort data=work.linked out=work.linked_s;
    by gvkey fyear;
run;

data work.chain;
    set work.linked_s(where=(fyear between 1976 and 2002));
    by gvkey fyear;
    length prev_au $9;
    retain prev_fyear prev_fyr prev_au run_merge run_raw run_near
           unknown_merge unknown_raw unknown_near;
    length tenure_group tenure_raw_group tenure_near_group $1;
    if first.gvkey then do;
        run_merge=1; run_raw=1; run_near=1;
        unknown_merge=1; unknown_raw=1; unknown_near=1;
    end;
    else do;
        consecutive=(fyear=prev_fyear+1 and fyr=prev_fyr and not missing(fyr)
                     and strip(au) in ('1','2','3','4','5','6','7','8')
                     and strip(prev_au) in ('1','2','3','4','5','6','7','8'));
        raw_same=(consecutive and strip(au)=strip(prev_au));
        merger_same=(raw_same
          or (consecutive and strip(prev_au)='2' and strip(au)='4'
              and datadate>='01OCT1989'd)
          or (consecutive and strip(prev_au)='8' and strip(au)='5'
              and datadate>='04DEC1989'd)
          or (consecutive and strip(prev_au)='3' and strip(au)='7'
              and datadate>='01JUL1998'd));
        merger_same_near=(raw_same
          or (consecutive and strip(prev_au)='2' and strip(au)='4'
              and datadate>='01APR1989'd)
          or (consecutive and strip(prev_au)='8' and strip(au)='5'
              and datadate>='04JUN1989'd)
          or (consecutive and strip(prev_au)='3' and strip(au)='7'
              and datadate>='01JAN1998'd));
        if merger_same then run_merge=run_merge+1;
        else if consecutive then do; run_merge=1; unknown_merge=0; end;
        else do; run_merge=1; unknown_merge=1; end;
        if merger_same_near then run_near=run_near+1;
        else if consecutive then do; run_near=1; unknown_near=0; end;
        else do; run_near=1; unknown_near=1; end;
        if raw_same then run_raw=run_raw+1;
        else if consecutive then do; run_raw=1; unknown_raw=0; end;
        else do; run_raw=1; unknown_raw=1; end;
    end;
    if unknown_merge=0 or run_merge>=9 then do;
        if run_merge in (2,3) and unknown_merge=0 then tenure_group='S';
        else if run_merge>=4 and run_merge<=8 and unknown_merge=0 then tenure_group='M';
        else if run_merge>=9 then tenure_group='L';
        else tenure_group=' ';
    end;
    else tenure_group=' ';
    if unknown_raw=0 or run_raw>=9 then do;
        if run_raw in (2,3) and unknown_raw=0 then tenure_raw_group='S';
        else if run_raw>=4 and run_raw<=8 and unknown_raw=0 then tenure_raw_group='M';
        else if run_raw>=9 then tenure_raw_group='L';
        else tenure_raw_group=' ';
    end;
    else tenure_raw_group=' ';
    if unknown_near=0 or run_near>=9 then do;
        if run_near in (2,3) and unknown_near=0 then tenure_near_group='S';
        else if run_near>=4 and run_near<=8 and unknown_near=0 then tenure_near_group='M';
        else if run_near>=9 then tenure_near_group='L';
        else tenure_near_group=' ';
    end;
    else tenure_near_group=' ';
    tenure_merge=run_merge;
    tenure_raw=run_raw;
    tenure_near=run_near;
    prev_fyear=fyear; prev_fyr=fyr; prev_au=au;
    drop consecutive raw_same merger_same merger_same_near;
run;

proc sql;
    create table work.merge_transition as
      select b.fyear as transition_fyear,
             sum(strip(a.au)='2' and strip(b.au)='4') as raw_2_to_4,
             sum(strip(a.au)='2' and strip(b.au)='4' and b.datadate>='01OCT1989'd) as legal_2_to_4,
             sum(strip(a.au)='2' and strip(b.au)='4' and b.datadate>='01APR1989'd) as early_2_to_4,
             sum(strip(a.au)='8' and strip(b.au)='5') as raw_8_to_5,
             sum(strip(a.au)='8' and strip(b.au)='5' and b.datadate>='04DEC1989'd) as legal_8_to_5,
             sum(strip(a.au)='8' and strip(b.au)='5' and b.datadate>='04JUN1989'd) as early_8_to_5,
             sum(strip(a.au)='3' and strip(b.au)='7') as raw_3_to_7,
             sum(strip(a.au)='3' and strip(b.au)='7' and b.datadate>='01JUL1998'd) as legal_3_to_7,
             sum(strip(a.au)='3' and strip(b.au)='7' and b.datadate>='01JAN1998'd) as early_3_to_7
      from work.linked as a inner join work.linked as b
        on a.gvkey=b.gvkey and b.fyear=a.fyear+1 and a.fyr=b.fyr
      where b.fyear between 1977 and 2002
      group by b.fyear order by b.fyear;
quit;

proc sql;
    create table work.shift as
    select a.*,
           p.fyear as pfyear, p.fyr as pfyr, p.datadate as date_prev,
           p.curcd as curcd_prev, p.au as au_prev,
           p.at as at_lag, p.sale as sale_prev, p.rect as rect_prev,
           p.act as act_prev, p.che as che_prev, p.lct as lct_prev, p.dlc as dlc_prev,
           n.fyear as nfyear, n.fyr as nfyr, n.datadate as date_next,
           n.curcd as curcd_next, n.au as au_next, n.oiadp as oiadp_next,
           n.oibdp as oibdp_next
    from work.chain as a
    left join work.chain as p on a.gvkey=p.gvkey and p.fyear=a.fyear-1 and p.fyr=a.fyr
    left join work.chain as n on a.gvkey=n.gvkey and n.fyear=a.fyear+1 and n.fyr=a.fyr
    where a.fyear between 1986 and 2000;

    create table work.screen0 as
    select a.*,
           m.au as au_m2, m.auop as op_m2, m.fyr as fyr_m2,
           q.au as au_m1, q.auop as op_m1, q.fyr as fyr_m1, q.datadate as date_m1,
           r.au as au_p1, r.auop as op_p1, r.fyr as fyr_p1, r.datadate as date_p1,
           n.au as au_p2, n.auop as op_p2, n.fyr as fyr_p2
    from work.shift as a
    left join work.chain as m on a.gvkey=m.gvkey and m.fyear=a.fyear-2
    left join work.chain as q on a.gvkey=q.gvkey and q.fyear=a.fyear-1
    left join work.chain as r on a.gvkey=r.gvkey and r.fyear=a.fyear+1
    left join work.chain as n on a.gvkey=n.gvkey and n.fyear=a.fyear+2;
quit;

data work.screen;
    set work.screen0;
    length op_broad op_narrow op_known op4_any change_merge_ok change_raw_ok change_near_ok 3;
    /* Keep only windows with five observed opinion codes; code 0 is unaudited, not clean. */
    op_known=(strip(op_m2) in ('1','2','3','4','5')
          and strip(op_m1) in ('1','2','3','4','5')
          and strip(auop)   in ('1','2','3','4','5')
          and strip(op_p1) in ('1','2','3','4','5')
          and strip(op_p2) in ('1','2','3','4','5'));
    op_broad=(op_known and strip(op_m2)='1' and strip(op_m1)='1'
          and strip(auop)='1' and strip(op_p1)='1' and strip(op_p2)='1');
    op_narrow=(op_known and strip(op_m2) in ('1','4') and strip(op_m1) in ('1','4')
          and strip(auop) in ('1','4') and strip(op_p1) in ('1','4')
          and strip(op_p2) in ('1','4'));
    op4_any=(strip(op_m2)='4' or strip(op_m1)='4' or strip(auop)='4'
             or strip(op_p1)='4' or strip(op_p2)='4');
    change_merge_ok=(strip(au_m1) in ('1','2','3','4','5','6','7','8')
      and strip(au) in ('1','2','3','4','5','6','7','8')
      and strip(au_p1) in ('1','2','3','4','5','6','7','8')
      and fyr_m1=fyr and fyr_p1=fyr
      and ((strip(au_m1)=strip(au))
        or (strip(au_m1)='2' and strip(au)='4' and datadate>='01OCT1989'd)
        or (strip(au_m1)='8' and strip(au)='5' and datadate>='04DEC1989'd)
        or (strip(au_m1)='3' and strip(au)='7' and datadate>='01JUL1998'd))
      and ((strip(au)=strip(au_p1))
        or (strip(au)='2' and strip(au_p1)='4' and date_p1>='01OCT1989'd)
        or (strip(au)='8' and strip(au_p1)='5' and date_p1>='04DEC1989'd)
        or (strip(au)='3' and strip(au_p1)='7' and date_p1>='01JUL1998'd)));
    change_raw_ok=(strip(au_m1) in ('1','2','3','4','5','6','7','8')
      and strip(au) in ('1','2','3','4','5','6','7','8')
      and strip(au_p1) in ('1','2','3','4','5','6','7','8')
      and fyr_m1=fyr and fyr_p1=fyr
      and strip(au_m1)=strip(au) and strip(au)=strip(au_p1));
    change_near_ok=(strip(au_m1) in ('1','2','3','4','5','6','7','8')
      and strip(au) in ('1','2','3','4','5','6','7','8')
      and strip(au_p1) in ('1','2','3','4','5','6','7','8')
      and fyr_m1=fyr and fyr_p1=fyr
      and ((strip(au_m1)=strip(au))
        or (strip(au_m1)='2' and strip(au)='4' and datadate>='01APR1989'd)
        or (strip(au_m1)='8' and strip(au)='5' and datadate>='04JUN1989'd)
        or (strip(au_m1)='3' and strip(au)='7' and datadate>='01JAN1998'd))
      and ((strip(au)=strip(au_p1))
        or (strip(au)='2' and strip(au_p1)='4' and date_p1>='01APR1989'd)
        or (strip(au)='8' and strip(au_p1)='5' and date_p1>='04JUN1989'd)
        or (strip(au)='3' and strip(au_p1)='7' and date_p1>='01JAN1998'd)));
run;

data work.metric0;
    set work.screen;
    length cur_ok direct_ok bs_ok 3;
    if not missing(at_lag) and at_lag>0 and not missing(at) and at>0 then do;
        inv_at=1/at_lag;
        if nmiss(sale,sale_prev,rect,rect_prev)=0 then revrec=((sale-sale_prev)-(rect-rect_prev))/at_lag;
        if not missing(ppegt) then ppesc=ppegt/at_lag;
        if nmiss(ib,oancf)=0 then do; ta_direct=ib-oancf; ta_ratio=ta_direct/at_lag; end;
        if nmiss(act,che,lct,dlc,dp,act_prev,che_prev,lct_prev,dlc_prev)=0 then do;
            ta_bs=(act-che-lct+dlc)-(act_prev-che_prev-lct_prev+dlc_prev)-dp;
            ta_bs_ratio=ta_bs/at_lag;
            ocf_bs=ib-ta_bs;
        end;
        if not missing(oancf) then ocf_direct=oancf;
    end;
    cur_ok=(strip(curcd)='USD' and strip(curcd_prev)='USD' and pfyear=fyear-1 and pfyr=fyr);
    direct_ok=(cur_ok and not missing(ta_direct) and not missing(ocf_direct));
    bs_ok=(cur_ok and not missing(ta_bs) and not missing(ocf_bs));
    if not missing(sic2) and not missing(inv_at) and not missing(revrec) and not missing(ppesc)
       and not missing(ta_ratio) and direct_ok then eq3_direct=1; else eq3_direct=0;
    if not missing(sic2) and not missing(inv_at) and not missing(revrec) and not missing(ppesc)
       and not missing(ta_bs_ratio) and bs_ok then eq3_bs=1; else eq3_bs=0;
run;

proc sort data=work.metric0 out=work.eq3d;
    by sic2 fyear;
    where eq3_direct=1;
run;
proc reg data=work.eq3d outest=work.fit_d edf noprint;
    by sic2 fyear;
    model ta_ratio=inv_at revrec ppesc / noint;
    output out=work.pred_d r=ua_direct p=exp_direct;
run;
quit;

proc sort data=work.metric0 out=work.eq3b;
    by sic2 fyear;
    where eq3_bs=1;
run;
proc reg data=work.eq3b outest=work.fit_b edf noprint;
    by sic2 fyear;
    model ta_bs_ratio=inv_at revrec ppesc / noint;
    output out=work.pred_b r=ua_bs p=exp_bs;
run;
quit;

proc sql;
    create table work.n_d as
    select sic2, fyear, count(*) as nfit from work.eq3d group by sic2, fyear;
    create table work.n_b as
    select sic2, fyear, count(*) as nfit from work.eq3b group by sic2, fyear;
    create table work.good_d as
    select f.*, n.nfit, n.nfit-f._edf_ as rank3
    from work.fit_d as f inner join work.n_d as n on f.sic2=n.sic2 and f.fyear=n.fyear
    where f._type_='PARMS' and not missing(f.inv_at) and not missing(f.revrec)
      and not missing(f.ppesc) and n.nfit-f._edf_=3;
    create table work.good_b as
    select f.*, n.nfit, n.nfit-f._edf_ as rank3
    from work.fit_b as f inner join work.n_b as n on f.sic2=n.sic2 and f.fyear=n.fyear
    where f._type_='PARMS' and not missing(f.inv_at) and not missing(f.revrec)
      and not missing(f.ppesc) and n.nfit-f._edf_=3;
    create table work.ua_d as
    select p.gvkey, p.fyear, p.ua_direct, p.exp_direct
    from work.pred_d as p inner join work.good_d as g
      on p.sic2=g.sic2 and p.fyear=g.fyear;
    create table work.ua_b as
    select p.gvkey, p.fyear, p.ua_bs, p.exp_bs
    from work.pred_b as p inner join work.good_b as g
      on p.sic2=g.sic2 and p.fyear=g.fyear;
quit;

proc sql;
    create table work.candidate0 as
    select m.*, d.ua_direct, d.exp_direct, b.ua_bs, b.exp_bs,
           case when m.fye_stable=1 and strip(m.au) in ('1','2','3','4','5','6','7','8')
                     and m.change_merge_ok=1 and m.op_broad=1 then 1 else 0 end as broad_ok,
           case when m.fye_stable=1 and strip(m.au) in ('1','2','3','4','5','6','7','8')
                     and m.change_merge_ok=1 and m.op_narrow=1 then 1 else 0 end as narrow_ok,
           case when m.fye_stable=1 and strip(m.au) in ('1','2','3','4','5','6','7','8')
                     and m.change_raw_ok=1 and m.op_broad=1 then 1 else 0 end as raw_ok,
           case when m.fye_stable=1 and strip(m.au) in ('1','2','3','4','5','6','7','8')
                      and m.change_near_ok=1 and m.op_broad=1 then 1 else 0 end as near_ok
    from work.metric0 as m
    left join work.ua_d as d on m.gvkey=d.gvkey and m.fyear=d.fyear
    left join work.ua_b as b on m.gvkey=b.gvkey and m.fyear=b.fyear;

    create table work.screen_counts as
    select fyear, count(*) as us_indl_rows,
           sum(fye_stable=1) as stable_fye,
           sum(strip(au) in ('1','2','3','4','5','6','7','8')) as known_big6,
           sum(op_known=1) as known_opinion_windows,
           sum(op_broad=1) as broad_clean_windows,
           sum(op_narrow=1) as narrow_clean_windows,
           sum(change_merge_ok=1) as merger_aware_nochange,
           sum(change_near_ok=1) as nearby_date_nochange,
           sum(change_raw_ok=1) as raw_code_nochange,
           sum(broad_ok=1) as broad_joint_screen,
           sum(narrow_ok=1) as narrow_joint_screen,
           sum(raw_ok=1) as raw_joint_screen,
           sum(near_ok=1) as near_joint_screen,
           sum(tenure_merge=2) as exact_two_year_spells,
           sum(tenure_group='S') as short_tenure,
           sum(tenure_group='M') as medium_tenure,
           sum(tenure_group='L') as long_tenure
    from work.candidate0 group by fyear order by fyear;
quit;

data work.pool4;
    set work.candidate0;
    length variant $20 sample $2 matchrule $1 group_use $1;
    call missing(variant,sample,matchrule,group_use,ta1,ocf1,absua,la,lev,fc,shortflag,longflag);
    if at>0 and at_lag>0 and not missing(ua_direct) and not missing(ocf_direct)
       and not missing(sale) and not missing(lt) and not missing(wcap) and not missing(re) and not missing(ebit)
       and not missing(prcc_f) and not missing(csho) and not missing(dlc) and not missing(dltt)
       and dlc+dltt>0 and not missing(age) and cur_ok=1 then do;
        ta1=ta_direct/at_lag; ocf1=ocf_direct/at_lag; absua=abs(ua_direct);
        la=log(at); lev=lt/at;
        fc=1.2*(wcap/at)+1.4*(re/at)+3.3*(ebit/at)+0.6*((prcc_f*csho)/(dlc+dltt))+1.0*(sale/at);
    end;
    if at>0 and at_lag>0 and not missing(ua_direct) and not missing(ocf_direct)
       and not missing(sale) and not missing(lt) and not missing(wcap) and not missing(re) and not missing(ebit)
       and not missing(prcc_f) and not missing(csho) and not missing(dlc) and not missing(dltt)
       and dlc+dltt>0 and not missing(age) and cur_ok=1 then do;
        if broad_ok=1 and not missing(tenure_group) and not missing(sic2) then do;
            variant='BROAD_COMMON'; sample='E4'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L'); output;
            variant='BROAD_SEPARATE'; sample='E4'; matchrule='S'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if narrow_ok=1 and not missing(tenure_group) and not missing(sic2) then do;
            variant='NARROW_COMMON'; sample='E4'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if raw_ok=1 and not missing(tenure_raw_group) and not missing(sic2) then do;
            variant='RAW_AUDITOR'; sample='E4'; matchrule='C'; group_use=tenure_raw_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if near_ok=1 and not missing(tenure_near_group) and not missing(sic2) then do;
            variant='NEAR_MERGER'; sample='E4'; matchrule='C'; group_use=tenure_near_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if broad_ok=1 and sich_valid=1 and not missing(tenure_group) and not missing(sic2) then do;
            variant='SICH_ONLY'; sample='E4'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if broad_ok=1 and not missing(age_unique) and not missing(tenure_group) and not missing(sic2) then do;
            variant='UNIQUE_LINK_AGE'; sample='E4'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            age=age_unique;
            output;
            age=age_firm;
        end;
    end;
    if at>0 and at_lag>0 and not missing(ua_bs) and not missing(ocf_bs)
       and not missing(sale)
       and not missing(lt) and not missing(wcap) and not missing(re) and not missing(ebit)
       and not missing(prcc_f) and not missing(csho) and not missing(dlc) and not missing(dltt)
       and dlc+dltt>0 and not missing(age) and bs_ok=1 and broad_ok=1
       and not missing(tenure_group) and not missing(sic2) then do;
        variant='BALANCE_SHEET'; sample='E4'; matchrule='C'; group_use=tenure_group;
        ta1=ta_bs/at_lag; ocf1=ocf_bs/at_lag; absua=abs(ua_bs);
        la=log(at); lev=lt/at;
        fc=1.2*(wcap/at)+1.4*(re/at)+3.3*(ebit/at)+0.6*((prcc_f*csho)/(dlc+dltt))+1.0*(sale/at);
        shortflag=(group_use='S'); longflag=(group_use='L');
        output;
    end;
    keep variant sample matchrule group_use gvkey fyear datadate at at_lag
         tenure_merge tenure_raw tenure_near tenure_group tenure_raw_group tenure_near_group op4_any sich_valid sic_source
         sic_use sic2 sic3 sic4 age age_firm age_unique age_minperm age_ambiguous age_changed
         ta1 ocf1 absua la lev fc shortflag longflag
         oiadp_next oibdp_next;
run;

/* Additive sensitivity: verify fiscal-date PRCC_F against the same-date historical issue in COMP.SECM. The source-defined baseline remains unchanged. */
proc sql;
    create table work.priceinfo as
    select f.gvkey, f.fyear, f.datadate,
           count(s.iid) as sec_rows,
           count(distinct s.curcdm) as sec_currency_n,
           min(s.curcdm) as sec_currency,
           min(abs(f.prcc_f-s.prccm)) as price_diff
    from work.pool4 as p inner join work.panel as f
      on p.gvkey=f.gvkey and p.fyear=f.fyear and p.datadate=f.datadate
    left join comp.secm as s
      on f.gvkey=s.gvkey and f.datadate=s.datadate and f.hiid=s.iid
         and s.datadate between '01JAN1986'd and '31DEC2000'd and s.prccm>0
    where p.variant='BROAD_COMMON'
    group by f.gvkey, f.fyear, f.datadate;

    create table work.pool4_verified as
    select p.*
    from work.pool4 as p inner join work.priceinfo as q
      on p.gvkey=q.gvkey and p.fyear=q.fyear and p.datadate=q.datadate
    where p.variant='BROAD_COMMON' and q.sec_rows=1 and q.sec_currency_n=1
      and q.sec_currency='USD' and q.price_diff<=.00001;
quit;

data work.pool4_verified;
    set work.pool4_verified;
    variant='PRICE_VERIFIED';
run;

data work.pool4_all;
    set work.pool4 work.pool4_verified;
run;
data work.pool4;
    set work.pool4_all;
run;

data work.pool5;
    set work.candidate0;
    length variant $20 sample $2 matchrule $1 group_use $1;
    call missing(variant,sample,matchrule,group_use,ta1,ocf1,earn,earn_oibdp,shortflag,longflag);
    if at>0 and at_lag>0 and cur_ok=1 and strip(curcd_next)='USD'
       and nfyear=fyear+1 and nfyr=fyr and not missing(ta_direct) and not missing(ocf_direct)
       and not missing(oiadp_next) then do;
        ta1=ta_direct/at_lag; ocf1=ocf_direct/at_lag; earn=oiadp_next/at_lag;
        earn_oibdp=oibdp_next/at_lag;
        if broad_ok=1 and not missing(tenure_group) and not missing(sic2) then do;
            variant='BROAD_COMMON'; sample='E5'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L'); output;
            variant='BROAD_SEPARATE'; sample='E5'; matchrule='S'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if narrow_ok=1 and not missing(tenure_group) and not missing(sic2) then do;
            variant='NARROW_COMMON'; sample='E5'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if raw_ok=1 and not missing(tenure_raw_group) and not missing(sic2) then do;
            variant='RAW_AUDITOR'; sample='E5'; matchrule='C'; group_use=tenure_raw_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if near_ok=1 and not missing(tenure_near_group) and not missing(sic2) then do;
            variant='NEAR_MERGER'; sample='E5'; matchrule='C'; group_use=tenure_near_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
        if broad_ok=1 and sich_valid=1 and not missing(tenure_group) and not missing(sic2) then do;
            variant='SICH_ONLY'; sample='E5'; matchrule='C'; group_use=tenure_group;
            shortflag=(group_use='S'); longflag=(group_use='L');
            output;
        end;
    end;
    if at>0 and at_lag>0 and cur_ok=1 and strip(curcd_next)='USD'
       and nfyear=fyear+1 and nfyr=fyr and not missing(ta_bs) and not missing(ocf_bs)
       and not missing(oiadp_next) and bs_ok=1 and broad_ok=1
       and not missing(tenure_group) and not missing(sic2) then do;
        variant='BALANCE_SHEET'; sample='E5'; matchrule='C'; group_use=tenure_group;
        ta1=ta_bs/at_lag; ocf1=ocf_bs/at_lag; earn=oiadp_next/at_lag;
        earn_oibdp=oibdp_next/at_lag; shortflag=(group_use='S'); longflag=(group_use='L'); output;
    end;
    keep variant sample matchrule group_use gvkey fyear datadate at at_lag
         tenure_merge tenure_raw tenure_near tenure_group tenure_raw_group tenure_near_group op4_any sich_valid sic_source
         sic_use sic2 sic3 sic4 age ta1 ocf1 earn earn_oibdp shortflag longflag;
run;

proc sql;
    create table work.poolgroups as
      select 'E4' as equation length=2, p.variant, p.group_use, count(*) as pool_rows,
             count(distinct cats(p.gvkey,'_',put(p.fyear,4.))) as firm_years
      from work.pool4 as p group by p.variant, p.group_use
      union all
      select 'E5' as equation length=2, q.variant, q.group_use, count(*) as pool_rows,
             count(distinct cats(q.gvkey,'_',put(q.fyear,4.))) as firm_years
      from work.pool5 as q group by q.variant, q.group_use;
    create table work.age_pool_counts as
      select variant, count(*) as eligible_rows,
             sum(age_ambiguous=1) as multiple_link_rows,
             sum(age_changed=1) as age_differs_from_min_permno,
             sum(not missing(age_unique)) as unique_link_rows
      from work.pool4 where variant in ('BROAD_COMMON','UNIQUE_LINK_AGE')
      group by variant order by variant;
quit;

%macro match(in=, out=);
proc sql;
    create table work._pair as
    select s.variant, s.sample, s.gvkey as anchor_gvkey length=7, s.fyear,
           c.gvkey as comp_gvkey length=7, c.group_use as comp_group length=1,
           s.matchrule, s.at as anchor_at, c.at as comp_at,
           abs(s.at-c.at) as distance,
           case when s.sic4=c.sic4 then 4 when s.sic3=c.sic3 then 3 else 2 end as depth
    from &in as s inner join &in as c
      on s.variant=c.variant and s.sample=c.sample and s.fyear=c.fyear
         and s.sic2=c.sic2 and s.group_use='S' and c.group_use in ('M','L')
         and s.gvkey ne c.gvkey;

    create table work._dep as
    select variant, sample, anchor_gvkey, fyear, comp_group,
           max(depth) as maxdepth
    from work._pair group by variant, sample, anchor_gvkey, fyear, comp_group;

    create table work._avail as
    select variant, sample, anchor_gvkey, fyear,
           max(case when comp_group='M' then maxdepth else . end) as mdepth,
           max(case when comp_group='L' then maxdepth else . end) as ldepth
    from work._dep group by variant, sample, anchor_gvkey, fyear
    having calculated mdepth > 0 and calculated ldepth > 0;

    create table work._cand as
    select p.*, d.maxdepth,
           case when p.matchrule='C' then min(a.mdepth,a.ldepth) else d.maxdepth end as targetdepth
    from work._pair as p inner join work._avail as a
      on p.variant=a.variant and p.sample=a.sample and p.anchor_gvkey=a.anchor_gvkey and p.fyear=a.fyear
    inner join work._dep as d
      on p.variant=d.variant and p.sample=d.sample and p.anchor_gvkey=d.anchor_gvkey
         and p.fyear=d.fyear and p.comp_group=d.comp_group
    where (p.matchrule='C' and p.depth>=min(a.mdepth,a.ldepth))
       or (p.matchrule='S' and p.depth=d.maxdepth);

    create table work._dist as
    select variant, sample, anchor_gvkey, fyear, comp_group,
           min(distance) as mindist, max(targetdepth) as targetdepth,
           max(matchrule) as matchrule
    from work._cand group by variant, sample, anchor_gvkey, fyear, comp_group;

    create table work._ties as
    select d.variant, d.sample, d.anchor_gvkey, d.fyear, d.comp_group,
           count(*) as tied_candidates
    from work._cand as c inner join work._dist as d
      on c.variant=d.variant and c.sample=d.sample and c.anchor_gvkey=d.anchor_gvkey
         and c.fyear=d.fyear and c.comp_group=d.comp_group and c.distance=d.mindist
    group by d.variant, d.sample, d.anchor_gvkey, d.fyear, d.comp_group;

    create table work._tiecount as
    select variant, count(*) as anchor_group_matches,
           sum(tied_candidates>1) as tied_anchor_groups,
           max(tied_candidates) as max_tied_candidates
    from work._ties group by variant order by variant;

    create table work._bestkey as
    select c.variant, c.sample, c.anchor_gvkey, c.fyear, c.comp_group,
           min(c.comp_gvkey) as comp_gvkey, d.mindist, d.targetdepth, d.matchrule
    from work._cand as c inner join work._dist as d
      on c.variant=d.variant and c.sample=d.sample and c.anchor_gvkey=d.anchor_gvkey
         and c.fyear=d.fyear and c.comp_group=d.comp_group and c.distance=d.mindist
    group by c.variant, c.sample, c.anchor_gvkey, c.fyear, c.comp_group,
             d.mindist, d.targetdepth, d.matchrule;

    create table work._sel as
    select b.*, p.mdepth, p.ldepth
    from work._bestkey as b inner join work._avail as p
      on b.variant=p.variant and b.sample=p.sample and b.anchor_gvkey=p.anchor_gvkey and b.fyear=p.fyear;

    create table work._rows as
    select a.variant, a.sample, cats(a.variant,'_',a.anchor_gvkey,'_',put(a.fyear,4.)) as tripid length=48,
           a.anchor_gvkey, a.fyear as anchor_fyear, a.anchor_gvkey as gvkey, a.fyear,
           'S' as role length=1, a.mdepth, a.ldepth,
           case when a.matchrule='C' then min(a.mdepth,a.ldepth) else . end as common_depth,
           case when a.matchrule='C' then min(a.mdepth,a.ldepth) else a.mdepth end as depth_used
    from work._sel as a where a.comp_group='M'
    union all
    select a.variant, a.sample, cats(a.variant,'_',a.anchor_gvkey,'_',put(a.fyear,4.)) as tripid length=48,
           a.anchor_gvkey, a.fyear as anchor_fyear, a.comp_gvkey as gvkey, a.fyear,
           'M' as role length=1, a.mdepth, a.ldepth,
           case when a.matchrule='C' then min(a.mdepth,a.ldepth) else . end as common_depth,
           case when a.matchrule='C' then min(a.mdepth,a.ldepth) else a.mdepth end as depth_used
    from work._sel as a where a.comp_group='M'
    union all
    select a.variant, a.sample, cats(a.variant,'_',a.anchor_gvkey,'_',put(a.fyear,4.)) as tripid length=48,
           a.anchor_gvkey, a.fyear as anchor_fyear, a.comp_gvkey as gvkey, a.fyear,
           'L' as role length=1, a.mdepth, a.ldepth,
           case when a.matchrule='C' then min(a.mdepth,a.ldepth) else . end as common_depth,
           case when a.matchrule='C' then min(a.mdepth,a.ldepth) else a.ldepth end as depth_used
    from work._sel as a where a.comp_group='L';
quit;

proc sql;
    create table work._selcheck as
      select variant, sample, anchor_gvkey, fyear,
             sum(comp_group='M') as nm, sum(comp_group='L') as nl
      from work._sel group by variant, sample, anchor_gvkey, fyear;
    create table work._selstat as
      select variant, count(*) as anchors,
             sum(nm=1 and nl=1) as anchors_with_both,
             sum(nm ne 1 or nl ne 1) as anchors_missing_or_duplicated
      from work._selcheck group by variant order by variant;
    create table work._member as
      select r.variant, r.sample, r.tripid, r.role, count(p.gvkey) as nmatch
      from work._rows as r left join &in as p
        on r.variant=p.variant and r.sample=p.sample and r.gvkey=p.gvkey and r.fyear=p.fyear
      group by r.variant, r.sample, r.tripid, r.role;
    create table work._memberstat as
      select variant, count(*) as selected_role_keys,
             sum(nmatch=0) as absent_candidate_keys,
             sum(nmatch>1) as multiply_matched_candidate_keys
      from work._member group by variant order by variant;
quit;

data _null_;
    set work._selstat;
    if anchors_missing_or_duplicated>0 then do;
        put 'ERROR: Match selection lacks exactly one medium and one long comparator per anchor.';
        abort cancel;
    end;
run;
data _null_;
    set work._memberstat;
    if absent_candidate_keys>0 or multiply_matched_candidate_keys>0 then do;
        put 'ERROR: A selected role key is absent from or duplicated in its candidate pool.';
        abort cancel;
    end;
run;

title3 'Selected matched roles before candidate data join';
proc sql;
    select variant, count(*) as rows, count(distinct tripid) as tripids,
           sum(role='S') as short_rows, sum(role='M') as medium_rows,
           sum(role='L') as long_rows
    from work._rows group by variant order by variant;
    create table &out as
    select p.*, r.tripid, r.anchor_gvkey, r.anchor_fyear, r.role,
           r.mdepth, r.ldepth, r.common_depth, r.depth_used
    from work._rows as r inner join &in as p
      on r.variant=p.variant and r.sample=p.sample and r.gvkey=p.gvkey and r.fyear=p.fyear;
quit;
proc print data=work._selstat noobs; run;
proc print data=work._memberstat noobs; run;
proc print data=work._tiecount noobs; run;
title3;
%mend;

%match(in=work.pool4,out=work.m4);
%match(in=work.pool5,out=work.m5);

proc sql;
    create table work.pretrip4 as
      select variant, tripid, count(*) as nrows,
             sum(role='S') as ns, sum(role='M') as nm, sum(role='L') as nl
      from work.m4 group by variant, tripid;
    create table work.pretrip5 as
      select variant, tripid, count(*) as nrows,
             sum(role='S') as ns, sum(role='M') as nm, sum(role='L') as nl
      from work.m5 group by variant, tripid;
    create table work.prestat4 as
      select variant, count(*) as tripids, sum(nrows=3 and ns=1 and nm=1 and nl=1) as full_triplets,
             sum(nrows ne 3 or ns ne 1 or nm ne 1 or nl ne 1) as incomplete_triplets
      from work.pretrip4 group by variant order by variant;
    create table work.prestat5 as
      select variant, count(*) as tripids, sum(nrows=3 and ns=1 and nm=1 and nl=1) as full_triplets,
             sum(nrows ne 3 or ns ne 1 or nm ne 1 or nl ne 1) as incomplete_triplets
      from work.pretrip5 group by variant order by variant;
quit;

data _null_;
    set work.prestat4;
    if incomplete_triplets>0 then do;
        put 'ERROR: Equation (4) has incomplete matched triplets before trimming.';
        abort cancel;
    end;
run;
data _null_;
    set work.prestat5;
    if incomplete_triplets>0 then do;
        put 'ERROR: Equation (5) has incomplete matched triplets before trimming.';
        abort cancel;
    end;
run;

proc sort data=work.m4; by variant; run;
proc univariate data=work.m4 noprint;
    by variant;
    var absua ocf1 la lev fc age;
    output out=work.cut4 pctlpts=1 99
      pctlpre=absua_ ocf1_ la_ lev_ fc_ age_
      pctlname=lo hi;
run;
proc sort data=work.m5; by variant; run;
data work.m5p;
    set work.m5;
    ocf_short=ocf1*shortflag; ocf_long=ocf1*longflag;
    ta_short=ta1*shortflag; ta_long=ta1*longflag;
run;
proc univariate data=work.m5p noprint;
    by variant;
    var earn ocf1 ta1 ocf_short ocf_long ta_short ta_long;
    output out=work.cut5 pctlpts=1 99
      pctlpre=earn_ ocf1_ ta1_ ocfs_ ocfl_ tas_ tal_
      pctlname=lo hi;
run;

data work.c4;
    merge work.m4 work.cut4;
    by variant;
    bad=0;
    if absua<absua_lo or absua>absua_hi then bad=1;
    if ocf1<ocf1_lo or ocf1>ocf1_hi then bad=1;
    if la<la_lo or la>la_hi then bad=1;
    if lev<lev_lo or lev>lev_hi then bad=1;
    if fc<fc_lo or fc>fc_hi then bad=1;
    if age<age_lo or age>age_hi then bad=1;
run;
data work.c5;
    merge work.m5p work.cut5;
    by variant;
    bad=0;
    if earn<earn_lo or earn>earn_hi then bad=1;
    if ocf1<ocf1_lo or ocf1>ocf1_hi then bad=1;
    if ta1<ta1_lo or ta1>ta1_hi then bad=1;
    if ocf_short<ocfs_lo or ocf_short>ocfs_hi then bad=1;
    if ocf_long<ocfl_lo or ocf_long>ocfl_hi then bad=1;
    if ta_short<tas_lo or ta_short>tas_hi then bad=1;
    if ta_long<tal_lo or ta_long>tal_hi then bad=1;
run;

proc sql;
    create table work.cuttrip4 as
      select variant, tripid, count(*) as nrows,
             sum(role='S') as ns, sum(role='M') as nm, sum(role='L') as nl,
             max(bad) as bad
      from work.c4 group by variant, tripid;
    create table work.cuttrip5 as
      select variant, tripid, count(*) as nrows,
             sum(role='S') as ns, sum(role='M') as nm, sum(role='L') as nl,
             max(bad) as bad
      from work.c5 group by variant, tripid;
    create table work.cutstat4 as
      select variant, count(*) as tripids,
             sum(nrows=3 and ns=1 and nm=1 and nl=1) as full_triplets,
             sum(nrows ne 3 or ns ne 1 or nm ne 1 or nl ne 1) as incomplete_triplets
      from work.cuttrip4 group by variant order by variant;
    create table work.cutstat5 as
      select variant, count(*) as tripids,
             sum(nrows=3 and ns=1 and nm=1 and nl=1) as full_triplets,
             sum(nrows ne 3 or ns ne 1 or nm ne 1 or nl ne 1) as incomplete_triplets
      from work.cuttrip5 group by variant order by variant;
quit;

proc sql;
    create table work.bad4 as select variant, tripid, max(bad) as drop_trip
      from work.c4 group by variant, tripid;
    create table work.bad5 as select variant, tripid, max(bad) as drop_trip
      from work.c5 group by variant, tripid;
    create table out.eq4_match as
      select a.* from work.c4 as a inner join work.bad4 as b
      on a.variant=b.variant and a.tripid=b.tripid where b.drop_trip=0;
    create table out.eq5_match as
      select a.* from work.c5 as a inner join work.bad5 as b
      on a.variant=b.variant and a.tripid=b.tripid where b.drop_trip=0;

    create table work.matches4 as
      select variant, count(*) as fit_rows, count(distinct tripid) as complete_sets,
             sum(role='S') as short_rows, sum(role='M') as medium_rows, sum(role='L') as long_rows,
             sum(role='S' and tenure_merge=2) as short_two_year,
             sum(role='S' and tenure_merge=3) as short_three_year,
             count(distinct cats(gvkey,'_',put(fyear,4.))) as unique_firm_years,
             count(distinct cats(anchor_gvkey,'_',put(anchor_fyear,4.))) as anchors
      from out.eq4_match group by variant order by variant;
    create table work.matches5 as
      select variant, count(*) as fit_rows, count(distinct tripid) as complete_sets,
             sum(role='S') as short_rows, sum(role='M') as medium_rows, sum(role='L') as long_rows,
             sum(role='S' and tenure_merge=2) as short_two_year,
             sum(role='S' and tenure_merge=3) as short_three_year,
             count(distinct cats(gvkey,'_',put(fyear,4.))) as unique_firm_years,
             count(distinct cats(anchor_gvkey,'_',put(anchor_fyear,4.))) as anchors
      from out.eq5_match group by variant order by variant;
    create table work.reuse4 as
      select u.variant, sum(u.nused>1) as reused_comparator_firm_years,
             max(u.nused) as maximum_reuse
      from (select m.variant, m.role, m.gvkey, m.fyear,
                   count(distinct m.tripid) as nused
            from out.eq4_match as m where m.role in ('M','L')
            group by m.variant, m.role, m.gvkey, m.fyear) as u
      group by u.variant;
    create table work.reuse5 as
      select u.variant, sum(u.nused>1) as reused_comparator_firm_years,
             max(u.nused) as maximum_reuse
      from (select m.variant, m.role, m.gvkey, m.fyear,
                   count(distinct m.tripid) as nused
            from out.eq5_match as m where m.role in ('M','L')
            group by m.variant, m.role, m.gvkey, m.fyear) as u
      group by u.variant;
    create table work.depth4 as
      select variant, depth_used, count(distinct tripid) as matched_sets
      from out.eq4_match where role='S' group by variant, depth_used order by variant, depth_used desc;
    create table work.depth5 as
      select variant, depth_used, count(distinct tripid) as matched_sets
      from out.eq5_match where role='S' group by variant, depth_used order by variant, depth_used desc;
    create table work.depthpair4 as
      select variant, mdepth, ldepth, count(distinct tripid) as matched_sets
      from out.eq4_match group by variant, mdepth, ldepth order by variant, mdepth desc, ldepth desc;
    create table work.depthpair5 as
      select variant, mdepth, ldepth, count(distinct tripid) as matched_sets
      from out.eq5_match group by variant, mdepth, ldepth order by variant, mdepth desc, ldepth desc;
    create table work.age_matched_counts as
      select variant, count(*) as fit_rows, count(distinct tripid) as complete_sets,
             sum(age_ambiguous=1) as multiple_link_rows,
             sum(age_changed=1) as age_differs_from_min_permno
      from out.eq4_match where variant in ('BROAD_COMMON','UNIQUE_LINK_AGE')
      group by variant order by variant;
    create table work.pricecheck_pool as
      select count(*) as rows,
             sum(q.sec_rows=1) as exact_issue_date_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency='USD') as unique_usd_price_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency='USD' and q.price_diff<=.00001) as exact_usd_price_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency ne 'USD') as nonusd_price_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency='USD' and q.price_diff>.00001) as usd_price_value_differences,
             sum(q.sec_rows=0) as no_same_date_issue_rows
      from work.pool4 as p left join work.priceinfo as q
        on p.gvkey=q.gvkey and p.fyear=q.fyear and p.datadate=q.datadate
      where p.variant='BROAD_COMMON';
    create table work.pricecheck_matched as
      select count(*) as rows,
             sum(q.sec_rows=1) as exact_issue_date_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency='USD') as unique_usd_price_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency='USD' and q.price_diff<=.00001) as exact_usd_price_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency ne 'USD') as nonusd_price_rows,
             sum(q.sec_rows=1 and q.sec_currency_n=1 and q.sec_currency='USD' and q.price_diff>.00001) as usd_price_value_differences,
             sum(q.sec_rows=0) as no_same_date_issue_rows
      from out.eq4_match as m left join work.priceinfo as q
        on m.gvkey=q.gvkey and m.fyear=q.fyear and m.datadate=q.datadate
      where m.variant='BROAD_COMMON';
    create table work.trip4 as
      select variant, tripid, count(*) as nrows,
             sum(role='S') as ns, sum(role='M') as nm, sum(role='L') as nl
      from out.eq4_match group by variant, tripid;
    create table work.trip5 as
      select variant, tripid, count(*) as nrows,
             sum(role='S') as ns, sum(role='M') as nm, sum(role='L') as nl
      from out.eq5_match group by variant, tripid;
    create table work.tripstat4 as
      select variant, count(*) as tripids, sum(nrows=3) as triplets_with_three_rows,
             sum(nrows ne 3) as incomplete_tripids, min(nrows) as min_rows, max(nrows) as max_rows
      from work.trip4 group by variant order by variant;
    create table work.tripstat5 as
      select variant, count(*) as tripids, sum(nrows=3) as triplets_with_three_rows,
             sum(nrows ne 3) as incomplete_tripids, min(nrows) as min_rows, max(nrows) as max_rows
      from work.trip5 group by variant order by variant;
quit;

title2 'Aggregate candidate-screen counts by fiscal year';
proc print data=work.screen_counts noobs; run;
title2 'Dated CRSP link and issuer listing-age support';
proc print data=work.age_link_counts noobs; run;
title2 'Observed adjacent auditor-code transitions';
proc print data=work.merge_transition noobs; run;
title2 'Outcome-complete candidate pools by equation and tenure group';
proc print data=work.poolgroups noobs; run;
title2 'Equation (4) issuer-age and unique-link comparison';
proc print data=work.age_pool_counts noobs; run;
title2 'Equation (4) contemporaneous SECm price/currency coverage';
proc print data=work.pricecheck_pool noobs; run;
proc print data=work.pricecheck_matched noobs; run;
title2 'Equation (3) direct accrual cells and full-rank support';
proc sql;
    select count(*) as direct_fit_cells, sum(nfit) as direct_fit_firm_year_rows
      from work.good_d;
    select count(*) as direct_candidate_cells, sum(nfit) as direct_candidate_rows
      from work.n_d;
    select count(*) as bs_fit_cells, sum(nfit) as bs_fit_firm_year_rows
      from work.good_b;
    select count(*) as bs_candidate_cells, sum(nfit) as bs_candidate_rows
      from work.n_b;
    select sum(missing(ua_direct)) as candidate_missing_direct_ua,
           sum(missing(ua_bs)) as candidate_missing_bs_ua
      from work.candidate0;
quit;
title2 'Equation (4) matched sample rows, triplets, and uniqueness';
proc print data=work.prestat4 noobs; run;
proc print data=work.cutstat4 noobs; run;
proc print data=work.matches4 noobs; run;
proc print data=work.reuse4 noobs; run;
proc print data=work.depth4 noobs; run;
proc print data=work.depthpair4 noobs; run;
proc print data=work.age_matched_counts noobs; run;
proc print data=work.tripstat4 noobs; run;
title2 'Equation (5) matched sample rows, triplets, and uniqueness';
proc print data=work.prestat5 noobs; run;
proc print data=work.cutstat5 noobs; run;
proc print data=work.matches5 noobs; run;
proc print data=work.reuse5 noobs; run;
proc print data=work.depth5 noobs; run;
proc print data=work.depthpair5 noobs; run;
proc print data=work.tripstat5 noobs; run;
title2 'Observed AUOP code 4 and 5 bounds in the annual source window';
proc sql;
    select strip(auop) as auop_code, min(fyear) as first_fyear, max(fyear) as last_fyear,
           count(*) as rows
    from work.panel where strip(auop) in ('4','5') group by calculated auop_code;
    select fyear, count(*) as rows, sum(strip(auop)='4') as auop4,
           sum(strip(auop)='5') as auop5
    from work.panel where fyear between 1974 and 2002 group by fyear order by fyear;
quit;
title2 'Direct-cash-flow and reporting-currency coverage';
proc sql;
    select fyear, count(*) as rows, sum(strip(curcd)='USD') as usd_rows,
           sum(not missing(oancf)) as oancf_rows, sum(not missing(au)) as au_rows,
           sum(not missing(auop)) as auop_rows
    from work.panel where fyear between 1984 and 2002 group by fyear order by fyear;
quit;
title;

