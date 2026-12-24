options errorabend;
options nodate nonumber;

libname comp "%sysget(ACCTREPL_SAS_ROOT)/comp/d_na" access=readonly;
libname out "data";
filename fcheck "%sysget(ACCTREPL_INPUT_1)";
data _null_;
    if fexist('fcheck')=0 then do;
        put "ERROR: Frozen COMP.FUNDA input file is not readable.";
        abort cancel;
    end;
run;
filename fcheck clear;

title "Financial Constraints and Cash Tax Savings: Table 4 construction";

data raw;
    set comp.funda(keep=gvkey datadate fyear fyr indfmt consol popsrc datafmt sich
        txpd pi spi xint at wcap sale re csho prcc_f lt ib dp ppent txdb dltt
        dlc seq dvc dvp che ceq pifo ppegt invt xrd tlcf act lct txp rect revt
        oancf ibc txt xidoc recch curcd curncd fic);
    where indfmt="INDL" and consol="C" and popsrc="D" and datafmt="STD"
        and fyear between 1984 and 2011;
    format datadate yymmdd10.;
run;

proc sql noprint;
    select count(*) into :nraw trimmed from raw;
quit;

proc sort data=raw(keep=gvkey datadate fyear) out=key_gdf nodupkey dupout=dup_gdf;
    by gvkey datadate fyear;
run;
proc sort data=raw(keep=gvkey fyear) out=key_gf nodupkey dupout=dup_gf;
    by gvkey fyear;
run;
proc sql noprint;
    select count(*) into :ngdf trimmed from key_gdf;
    select count(*) into :ngf trimmed from key_gf;
quit;
%put NOTE: COMP.FUNDA selected rows=&nraw unique GVKEY-DATADATE-FYEAR=&ngdf unique GVKEY-FYEAR=&ngf.;
%if &nraw ne &ngdf %then %do;
    %put ERROR: COMP.FUNDA has duplicate GVKEY-DATADATE-FYEAR keys.;
%end;
%if &nraw ne &ngf %then %do;
    %put NOTE: Two unique-DATADATE rows share GVKEY-FYEAR and dated resolution follows.;
%end;

proc sql;
    create table dup_years as
    select fyear, min(datadate) as first_date format=yymmdd10.,
        max(datadate) as last_date format=yymmdd10.,
        min(fyr) as first_fyr, max(fyr) as last_fyr,
        count(*) as nrows, count(distinct datadate) as ndates
    from raw group by gvkey, fyear having count(*) > 1;
quit;
title2 "Aggregate dated resolution for repeated GVKEY-FYEAR source keys";
proc print data=dup_years noobs;
    var fyear first_date last_date first_fyr last_fyr nrows ndates;
run;
proc sql;
    create table dup_values as
    select fyear, count(*) as nrows,
        count(distinct sich) as nd_sich,
        count(distinct pi) as nd_pi,
        count(distinct spi) as nd_spi,
        count(distinct txpd) as nd_txpd,
        count(distinct at) as nd_at,
        count(distinct sale) as nd_sale,
        count(distinct che) as nd_che,
        count(distinct xrd) as nd_xrd,
        count(distinct tlcf) as nd_tlcf,
        count(distinct pifo) as nd_pifo,
        count(distinct csho) as nd_csho,
        count(distinct prcc_f) as nd_prcc,
        count(distinct ceq) as nd_ceq,
        count(distinct dltt) as nd_dltt,
        count(distinct dlc) as nd_dlc,
        count(distinct ppegt) as nd_ppegt,
        count(distinct invt) as nd_invt,
        count(distinct ibc) as nd_ibc,
        count(distinct txt) as nd_txt,
        count(distinct oancf) as nd_oancf,
        count(distinct xidoc) as nd_xidoc,
        count(distinct recch) as nd_recch
    from raw group by gvkey, fyear having count(*) > 1;
quit;
title2 "Aggregate distinct financial values across repeated fiscal-year keys";
data dup_long;
    set dup_values;
    array nd[22] nd_sich nd_pi nd_spi nd_txpd nd_at nd_sale nd_che nd_xrd nd_tlcf
        nd_pifo nd_csho nd_prcc nd_ceq nd_dltt nd_dlc nd_ppegt nd_invt nd_ibc
        nd_txt nd_oancf nd_xidoc nd_recch;
    array fn[22] $8 _temporary_ ('SICH' 'PI' 'SPI' 'TXPD' 'AT' 'SALE' 'CHE'
        'XRD' 'TLCF' 'PIFO' 'CSHO' 'PRCC_F' 'CEQ' 'DLTT' 'DLC' 'PPEGT' 'INVT'
        'IBC' 'TXT' 'OANCF' 'XIDOC' 'RECCH');
    do i=1 to dim(nd);
        field=fn[i];
        distinct_group=(nd[i]>1);
        output;
    end;
    keep field distinct_group;
run;
proc sql;
    select field, sum(distinct_group) as keys_with_distinct_values
    from dup_long group by field;
quit;
proc sort data=raw out=raw_sort; by gvkey fyear datadate; run;
data raw_unique;
    set raw_sort;
    by gvkey fyear;
    if last.fyear;
run;
proc sql noprint;
    select count(*) into :nunique trimmed from raw_unique;
quit;
%put NOTE: Dated GVKEY-FYEAR resolution retains the latest DATADATE with resulting rows=&nunique.;
data _null_;
    if &nraw ne &ngdf then do;
        put "ERROR: Duplicate full Compustat date keys prevent temporal resolution.";
        abort cancel;
    end;
run;

proc sort data=raw; by fyear gvkey; run;
title2 "Annual field presence by fiscal year; aggregate selected-source counts";
proc means data=raw n nmiss;
    by fyear;
    var txpd pi spi at sale pifo xrd tlcf ibc txt oancf xidoc recch ppegt
        csho prcc_f ppent;
run;
title2 "Currency and incorporation codes in selected annual source";
proc freq data=raw;
    tables curcd curncd fic / missing;
run;

proc sql;
    create table lags as
    select a.gvkey, a.fyear,
        b.gvkey as has_l1, c.gvkey as has_l2, d.gvkey as has_l3
    from raw_unique as a
    left join raw_unique as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    left join raw_unique as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2
    left join raw_unique as d on a.gvkey=d.gvkey and d.fyear=a.fyear-3;
quit;
title2 "Annual adjacent-year lag availability";
proc sql;
    select fyear, count(*) as rows,
        sum(not missing(has_l1)) as with_l1,
        sum(not missing(has_l2)) as with_l2,
        sum(not missing(has_l3)) as with_l3
    from lags group by fyear order by fyear;
quit;

proc sql;
    create table score0 as
    select a.gvkey, a.datadate, a.fyear, a.sich,
        a.pi, a.xint, a.at, a.wcap, a.sale, a.re, a.csho, a.prcc_f, a.lt,
        a.ib, a.dp, a.ppent, a.txdb, a.dltt, a.dlc, a.seq, a.dvc, a.dvp,
        a.che, a.ceq, a.curcd, b.ppent as ppent1, b.curcd as curcd1,
        b.gvkey as has_l1
    from raw_unique as a
    left join raw_unique as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1;
quit;

data scores;
    set score0;
    /* CURCD is the annual statement currency. KZ scales current flows by prior PPENT,
       so this score is unavailable when the statement currency changes across t/t-1.
       PRCC_F remains in the FUNDA source scope; the separate SECM diagnostic is documented. */
    if not missing(at) and at > 0 and not missing(pi) and not missing(xint)
        and not missing(wcap) and not missing(sale) and not missing(re)
        and not missing(csho) and not missing(prcc_f) and not missing(lt) and lt ne 0
        then zscore=-1*(3.3*((pi+xint)/at)+1.2*(wcap/at)+(sale/at)
            +1.4*(re/at)+0.6*((csho*prcc_f)/lt));
    else zscore=.;
    if not missing(at) and at > 0 and not missing(ib) and not missing(dp)
        and not missing(ppent1) and ppent1 > 0 and not missing(prcc_f)
        and not missing(csho) and not missing(ceq) and not missing(txdb)
        and not missing(dltt) and not missing(dlc) and not missing(seq)
        and not missing(dvc) and not missing(dvp) and not missing(che)
        and not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and (dltt+dlc+seq) ne 0 then
        kz=-1.00*((ib+dp)/ppent1)
            +0.28*((at+prcc_f*csho-ceq-txdb)/at)
            +3.13*((dltt+dlc)/(dltt+dlc+seq))
            -39.36*((dvc+dvp)/ppent1)-1.31*(che/ppent1);
    else kz=.;
    if not missing(sich) then sic2=floor(sich/100);
    else sic2=.;
    keep gvkey datadate fyear sic2 zscore kz;
run;

proc sql;
    create table scorechg as
    select a.gvkey, a.datadate, a.fyear, a.sic2,
        a.zscore-b.zscore as dzscore,
        a.kz-b.kz as dkzscore,
        b.gvkey as has_score_l1
    from scores as a
    left join scores as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1;
quit;
data scorepop;
    set scorechg;
    if not missing(sic2) and sic2 ne 49 and (sic2 < 60 or sic2 > 69);
run;
proc sort data=scorepop; by fyear; run;
proc rank data=scorepop out=ranked groups=10;
    by fyear;
    var dzscore dkzscore;
    ranks rankdz rankdkz;
run;
title2 "Rank change-score distribution support by fiscal year";
proc means data=ranked n nmiss min max;
    by fyear;
    var dzscore dkzscore rankdz rankdkz;
run;

proc sql;
    create table acc0 as
    select a.gvkey, a.datadate, a.fyear, a.sich,
        a.ibc, a.txt, a.oancf, a.txpd, a.xidoc, a.sale, a.recch, a.ppegt,
        a.pi, a.curcd, b.curcd as curcd1,
        a.rect, b.at as at1, b.sale as sale1, b.rect as rect1,
        b.gvkey as has_l1
    from raw_unique as a
    left join raw_unique as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    where a.fyear between 1985 and 2011;
quit;

data acc0;
    set acc0;
    if not missing(sich) then sic2=floor(sich/100);
    else sic2=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(pi) and not missing(at1) and at1 > 0 then proa=pi/at1;
    else proa=.;
    if not missing(ibc) and not missing(txt) and not missing(oancf)
        and not missing(txpd) and not missing(xidoc) then
        tacc=ibc+txt-((oancf+txpd)-xidoc);
    else tacc=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(tacc) and not missing(at1) and at1 > 0 and not missing(sale)
        and not missing(sale1) and not missing(recch) and not missing(ppegt) then do;
        taccs=tacc/at1;
        invat=1/at1;
        rev_ar=(sale-sale1+recch)/at1;
        ppes=ppegt/at1;
    end;
    else do;
        taccs=.; invat=.; rev_ar=.; ppes=.;
    end;
    if not missing(rect) and not missing(rect1) and not missing(recch) then
        rectchg=rect-rect1;
    else rectchg=.;
run;

title2 "RECCH sign check against balance-sheet receivables change";
proc corr data=acc0 nosimple;
    var recch rectchg;
run;
proc sql;
    select count(*) as complete_pairs,
        sum(sign(recch) ne sign(rectchg)) as opposite_signs,
        sum(sign(recch)=sign(rectchg)) as same_signs
    from acc0 where not missing(recch) and not missing(rectchg);
quit;

/* The modified-Jones 1/AT regressor is currency-unit dependent. Use separate
   SIC-year-currency cells, and require same-currency t/t-1 monetary inputs. */
proc sql;
    create table accn as
    select fyear, sic2, curcd, count(*) as n_cell
    from acc0
    where not missing(sic2) and not missing(curcd)
        and sic2 not in (49,60,61,62,63,64,65,66,67,68,69)
        and nmiss(taccs,invat,rev_ar,ppes)=0
    group by fyear, sic2, curcd;
    create table accdat as
    select a.*, b.n_cell
    from acc0 as a inner join accn as b
        on a.fyear=b.fyear and a.sic2=b.sic2 and a.curcd=b.curcd
    where not missing(a.curcd)
        and a.sic2 not in (49,60,61,62,63,64,65,66,67,68,69)
        and nmiss(a.taccs,a.invat,a.rev_ar,a.ppes)=0
        and b.n_cell >= 10;
quit;
proc sort data=accdat; by fyear sic2 curcd; run;
proc reg data=accdat outest=accest noprint;
    by fyear sic2 curcd;
    model taccs=invat rev_ar ppes / noint;
    output out=accres r=da;
quit;

title2 "Modified-Jones auxiliary cell and residual support";
proc sql;
    select fyear, count(distinct cats(put(sic2,z2.),'|',curcd)) as industry_currency_year_cells,
        sum(not missing(da)) as usable_residuals,
        sum(missing(da)) as missing_residuals
    from accres group by fyear order by fyear;
quit;

proc sort data=accres; by fyear; run;
proc rank data=accres out=accperf groups=10;
    by fyear;
    var proa;
    ranks roadec;
run;
proc sort data=accperf(where=(not missing(da) and not missing(roadec)))
    out=dasort;
    by fyear sic2 curcd roadec da gvkey;
run;
data darank;
    set dasort;
    by fyear sic2 curcd roadec;
    if first.roadec then pos=0;
    pos+1;
run;
proc sql;
    create table dang as
    select fyear, sic2, curcd, roadec, count(*) as n_match
    from darank group by fyear, sic2, curcd, roadec;
quit;
proc sort data=dang; by fyear sic2 curcd roadec; run;
proc sort data=darank; by fyear sic2 curcd roadec; run;
data darank2;
    merge darank(in=a) dang;
    by fyear sic2 curcd roadec;
    if a;
run;
proc sql;
    create table damid as
    select fyear, sic2, curcd, roadec, max(n_match) as n_match,
        max(case when pos=floor(n_match/2) then da else . end) as vlow,
        max(case when pos=floor(n_match/2)+1 then da else . end) as vmid,
        max(case when pos=floor(n_match/2)+2 then da else . end) as vhigh
    from darank2 group by fyear, sic2, curcd, roadec;
quit;
proc sort data=damid; by fyear sic2 curcd roadec; run;
data pmdacc;
    merge darank2(in=a) damid;
    by fyear sic2 curcd roadec;
    if a and n_match >= 2;
    if mod(n_match,2)=0 then do;
        if pos <= n_match/2 then peer=vmid;
        else peer=vlow;
    end;
    else do;
        if pos <= floor(n_match/2) then peer=(vmid+vhigh)/2;
        else if pos > floor(n_match/2)+1 then peer=(vlow+vmid)/2;
        else peer=(vlow+vhigh)/2;
    end;
    pmd=da-peer;
    keep gvkey fyear sic2 curcd proa roadec da peer pmd n_match;
run;

title2 "Performance matching and pre-SCF source coverage";
proc sql;
    select fyear, count(*) as matched_rows,
        sum(n_match=2) as rows_in_twoobs_cells,
        sum(n_match>=3) as rows_in_larger_cells
    from pmdacc group by fyear order by fyear;
quit;

filename slxml zip "%sysget(ACCTREPL_INPUT_2)" member="sloos_data.xml";
data qraw;
    infile slxml lrecl=32767 truncover;
    length line $32767 datec $10;
    retain in_series 0 re_date re_val;
    if _n_=1 then do;
        re_date=prxparse('/TIME_PERIOD="([^"]+)"/i');
        re_val=prxparse('/OBS_VALUE="([^"]+)"/i');
    end;
    input line $char32767.;
    if prxmatch('/<(?:[A-Za-z0-9_]+:)?Series\b/i',line) then do;
        in_series=(prxmatch('/SERIES_NAME\s*=\s*"SUBLPDCILS_N\.Q"/i',line)>0
            and prxmatch('/BANKSIZE\s*=\s*"ALL"/i',line)>0
            and prxmatch('/LOANTYPE\s*=\s*"CILG"/i',line)>0
            and prxmatch('/MEASURE\s*=\s*"STND"/i',line)>0
            and prxmatch('/PANEL\s*=\s*"DOM"/i',line)>0);
    end;
    if in_series and prxmatch('/<(?:[A-Za-z0-9_]+:)?Obs\b/i',line) then do;
        _p=prxmatch(re_date,line);
        datec=prxposn(re_date,1,line);
        _q=prxmatch(re_val,line);
        value=input(prxposn(re_val,1,line),best32.);
        if _p>0 and _q>0 then do;
            qdate=input(datec,yymmdd10.);
            qyear=year(qdate);
            qtr=qtr(qdate);
            qindex=qyear*4+qtr;
            output;
        end;
    end;
    if prxmatch('/<\/(?:[A-Za-z0-9_]+:)?Series\s*>/i',line) then in_series=0;
    keep qdate qyear qtr qindex value;
    format qdate yymmdd10.;
run;
proc sort data=qraw out=qsort nodupkey dupout=qdup; by qindex; run;
proc sql noprint;
    select count(*) into :nq trimmed from qraw;
    select count(*) into :nqk trimmed from qsort;
quit;
%put NOTE: SLOOS selected quarterly rows=&nq unique quarter keys=&nqk.;
data _null_;
    if &nq=0 or &nq ne &nqk then do;
        put "ERROR: SLOOS XML parsing or quarter-key uniqueness check failed.";
        abort cancel;
    end;
run;
title2 "Observed SLOOS source coverage";
proc means data=qsort n min max;
    var qdate value;
    format qdate yymmdd10.;
run;

proc sql;
    create table qroll as
    select a.qdate, a.qyear, a.qtr, a.qindex, a.value as q0,
        b.value as q1, c.value as q2, d.value as q3
    from qsort as a
    left join qsort as b on b.qindex=a.qindex-1
    left join qsort as c on c.qindex=a.qindex-2
    left join qsort as d on d.qindex=a.qindex-3;
quit;
data sloos_all;
    set qroll;
    if nmiss(q0,q1,q2,q3)=0 then tight=(q0+q1+q2+q3)/4;
    else tight=.;
    keep qdate qyear qtr tight;
    format qdate yymmdd10.;
run;

data sloos;
    set sloos_all;
    if qtr=4 then do;
        fyear=qyear+1;
        keep fyear tight qdate;
        output;
    end;
    format qdate yymmdd10.;
run;
title2 "Tightening calendar-year mapping after rolling-quarter construction";
proc print data=sloos noobs;
    var fyear tight;
    where fyear between 1987 and 2012;
run;

proc sql;
    create table fy_tight_candidates as
    select a.gvkey, a.fyear, b.datadate as prior_datadate format=yymmdd10.,
        s.qdate as qdate_match format=yymmdd10., s.tight as tight_fy,
        abs(s.qdate-b.datadate) as qgap
    from raw_unique as a
    left join raw_unique as b
        on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    left join sloos_all as s
        on s.qdate between b.datadate-45 and b.datadate+45
    where not missing(b.datadate);
quit;
proc sort data=fy_tight_candidates;
    by gvkey fyear qgap qdate_match;
run;
data fy_tight_map;
    set fy_tight_candidates;
    by gvkey fyear;
    if first.fyear;
    keep gvkey fyear prior_datadate qdate_match tight_fy qgap;
run;
title2 "Fiscal-year-end quarter matching for timing sensitivity";
proc sql;
    select count(*) as map_rows,
        count(distinct cats(gvkey,'|',put(fyear,4.))) as distinct_gvkey_years,
        sum(not missing(tight_fy)) as mapped_complete_rolling_mean,
        sum(not missing(qgap)) as dated_quarter_matches,
        max(qgap) as largest_gap_days
    from fy_tight_map;
    select qgap, count(*) as firm_years
    from fy_tight_map where not missing(qgap)
    group by qgap order by qgap;
quit;

proc sql;
    create table panel as
    select a.gvkey, a.datadate, a.fyear, a.sich, a.curcd, a.curncd, a.fic,
        a.pi, a.spi, a.txpd, a.at, a.sale, a.che, a.xrd, a.tlcf, a.pifo,
        a.csho, a.prcc_f, a.ceq, a.dltt, a.dlc, a.ppegt, a.invt,
        b.datadate as datadate1, b.curcd as curcd1, b.curncd as curncd1,
        c.curcd as curcd2,
        b.pi as pi1, b.spi as spi1, b.txpd as txpd1, b.at as at1,
        b.sale as sale1, b.che as che1, b.xrd as xrd1, b.tlcf as tlcf1,
        b.pifo as pifo1, b.csho as csho1, b.prcc_f as prccf1, b.ceq as ceq1,
        b.dltt as dltt1, b.dlc as dlc1, b.ppegt as ppegt1, b.invt as invt1,
        c.at as at2, c.pi as pi2, c.sale as sale2,
        r.rankdz, r.rankdkz, p.pmd as pmd, p1.pmd as pmd1,
        s.tight, sf.tight_fy, sf.qgap as tight_fy_gap
    from raw_unique as a
    left join raw_unique as b on a.gvkey=b.gvkey and b.fyear=a.fyear-1
    left join raw_unique as c on a.gvkey=c.gvkey and c.fyear=a.fyear-2
    left join ranked as r on a.gvkey=r.gvkey and r.fyear=a.fyear-1
    left join pmdacc as p on a.gvkey=p.gvkey and p.fyear=a.fyear
    left join pmdacc as p1 on a.gvkey=p1.gvkey and p1.fyear=a.fyear-1
    left join sloos as s on a.fyear=s.fyear
    left join fy_tight_map as sf on a.gvkey=sf.gvkey and a.fyear=sf.fyear;
quit;
title2 "One-to-one annual construction joins and observed lag-key counts";
proc sql;
    select count(*) as panel_rows,
        count(distinct cats(gvkey,'|',put(fyear,4.))) as distinct_gvkey_years,
        sum(not missing(datadate1)) as rows_with_fyear_lag1,
        sum(not missing(at2)) as rows_with_fyear_lag2,
        sum(not missing(rankdz)) as rows_with_rankdz,
        sum(not missing(rankdkz)) as rows_with_rankdkz,
        sum(not missing(pmd)) as rows_with_current_pmd,
        sum(not missing(pmd1)) as rows_with_lag_pmd,
        sum(not missing(tight)) as rows_with_calendar_tightening,
        sum(not missing(tight_fy)) as rows_with_fy_end_tightening
    from panel;
quit;

data built;
    set panel;
    /* CURCD denotes annual reporting currency; require equal codes at each
       numerator/lagged-denominator or sales-difference boundary. */
    if not missing(sich) then sic2=floor(sich/100);
    else sic2=.;
    if not missing(pi) and not missing(spi) then pretax=pi-spi;
    else pretax=.;
    if not missing(txpd) and not missing(pretax) and pretax ne 0 then do;
        etr0_uncap=txpd/pretax;
        etr0=etr0_uncap;
        etr0_cap=(etr0 > 1 or etr0 < -1);
        if etr0 > 1 then etr0=1;
        else if etr0 < -1 then etr0=-1;
    end;
    else do;
        etr0_uncap=.;
        etr0=.;
        etr0_cap=.;
    end;
    if not missing(txpd1) and not missing(pi1) and not missing(spi1)
        and (pi1-spi1) ne 0 then do;
        etr1_uncap=txpd1/(pi1-spi1);
        etr1=etr1_uncap;
        etr1_cap=(etr1 > 1 or etr1 < -1);
        if etr1 > 1 then etr1=1;
        else if etr1 < -1 then etr1=-1;
    end;
    else do;
        etr1_uncap=.;
        etr1=.;
        etr1_cap=.;
    end;
    if not missing(etr0_uncap) and not missing(etr1_uncap) then
        dcash_uncap=etr0_uncap-etr1_uncap;
    else dcash_uncap=.;
    if not missing(etr0) and not missing(etr1) then dcash=etr0-etr1;
    else dcash=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(curcd1) and not missing(curcd2) and curcd1=curcd2
        and not missing(pi) and not missing(at1) and at1 > 0
        and not missing(pi1) and not missing(at2) and at2 > 0 then
        dproa=pi/at1-pi1/at2;
    else dproa=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(sale) and sale > 0 and not missing(sale1) and sale1 > 0 then
        dlnsal=log(sale)-log(sale1);
    else dlnsal=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(curcd1) and not missing(curcd2) and curcd1=curcd2
        and not missing(sale) and not missing(sale1) and sale1 ne 0
        and not missing(sale2) and sale2 ne 0 then
        dsgrowth=(sale-sale1)/sale1-(sale1-sale2)/sale2;
    else dsgrowth=.;
    if not missing(ceq) and not missing(csho) and not missing(prcc_f)
        and csho*prcc_f ne 0 and not missing(ceq1) and not missing(csho1)
        and not missing(prccf1) and csho1*prccf1 ne 0 then
        dbm=ceq/(csho*prcc_f)-ceq1/(csho1*prccf1);
    else dbm=.;
    pf0=pifo; if missing(pf0) then pf0=0;
    pf1=pifo1; if missing(pf1) then pf1=0;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(curcd1) and not missing(curcd2) and curcd1=curcd2
        and not missing(at1) and at1 > 0 and not missing(at2) and at2 > 0 then
        dforeign=pf0/at1-pf1/at2;
    else dforeign=.;
    if not missing(dltt) and not missing(dlc) and not missing(at) and at > 0
        and not missing(dltt1) and not missing(dlc1) and not missing(at1) and at1 > 0 then
        dlev=(dltt+dlc)/at-(dltt1+dlc1)/at1;
    else dlev=.;
    if not missing(dltt) and not missing(at) and at > 0
        and not missing(dltt1) and not missing(at1) and at1 > 0 then
        dlevlt=dltt/at-dltt1/at1;
    else dlevlt=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(curcd1) and not missing(curcd2) and curcd1=curcd2
        and not missing(ppegt) and not missing(at1) and at1 > 0
        and not missing(ppegt1) and not missing(at2) and at2 > 0 then
        dppe=ppegt/at1-ppegt1/at2;
    else dppe=.;
    if not missing(curcd) and not missing(curcd1) and curcd=curcd1
        and not missing(curcd1) and not missing(curcd2) and curcd1=curcd2
        and not missing(invt) and not missing(at1) and at1 > 0
        and not missing(invt1) and not missing(at2) and at2 > 0 then
        dinv=invt/at1-invt1/at2;
    else dinv=.;
    xrd0=xrd; if missing(xrd0) then xrd0=0;
    xrd10=xrd1; if missing(xrd10) then xrd10=0;
    if not missing(sale) and sale ne 0 and not missing(sale1) and sale1 ne 0 then
        drd=xrd0/sale-xrd10/sale1;
    else drd=.;
    if not missing(xrd) and not missing(xrd1) and not missing(sale)
        and sale ne 0 and not missing(sale1) and sale1 ne 0 then
        drd_known=xrd/sale-xrd1/sale1;
    else drd_known=.;
    if not missing(tlcf) and tlcf > 0 then nol0=1; else nol0=0;
    if not missing(tlcf1) and tlcf1 > 0 then nol1=1; else nol1=0;
    dnol=nol0-nol1;
    if not missing(tlcf) and not missing(tlcf1) then dnol_known=nol0-nol1;
    else dnol_known=.;
    if not missing(pmd) and not missing(pmd1) then ddisc=pmd-pmd1;
    else ddisc=.;
    nonreg=(not missing(sic2) and sic2 ne 49 and
        (sic2 < 60 or sic2 > 69));
    inperiod=(fyear >= 1987 and fyear <= 2011);
    prof=(not missing(pretax) and pretax > 0);
    pre_tax_sample=(inperiod and nonreg and prof);
    cash_sample=(pre_tax_sample and not missing(dcash));
    controls_sample=(cash_sample and nmiss(dproa,dlnsal,dsgrowth,dbm,dforeign,
        dlev,dppe,dinv,drd,ddisc,dnol)=0);
    controls_xrd=(controls_sample and not missing(xrd) and not missing(xrd1));
    controls_nol=(controls_sample and not missing(tlcf) and not missing(tlcf1));
    controls_strict=(controls_xrd and controls_nol);
    base_sample=controls_sample;
    sample_firm=(base_sample and not missing(rankdz) and not missing(rankdkz));
    sample_dz=sample_firm;
    sample_dkz=sample_firm;
    sample_tight=(base_sample and not missing(tight));
    sample_tight_fy=(base_sample and not missing(tight_fy));
    sample_tight_common=(sample_tight and not missing(tight_fy));
    sample_firm_xrd=(controls_xrd and not missing(rankdz) and not missing(rankdkz));
    sample_firm_nol=(controls_nol and not missing(rankdz) and not missing(rankdkz));
    sample_firm_strict=(controls_strict and not missing(rankdz) and not missing(rankdkz));
    sample_tight_xrd=(controls_xrd and not missing(tight));
    sample_tight_nol=(controls_nol and not missing(tight));
    sample_tight_strict=(controls_strict and not missing(tight));
    same_cur12=(not missing(curcd) and not missing(curcd1) and curcd=curcd1);
    same_cur23=(not missing(curcd1) and not missing(curcd2) and curcd1=curcd2);
    curr_switch=(not missing(curcd) and not missing(curcd1) and curcd ne curcd1);
    curr_switch_23=(not missing(curcd1) and not missing(curcd2) and curcd1 ne curcd2);
    nat_switch=(not missing(curncd) and not missing(curncd1) and curncd ne curncd1);
run;

title2 "Control-level completeness within tax-change-eligible observations";
proc sql;
    select sum(cash_sample) as cash_complete,
        sum(not missing(dproa)) as dproa_available,
        sum(not missing(dlnsal)) as dlnsales_available,
        sum(not missing(dsgrowth)) as dsalesgrowth_available,
        sum(not missing(dbm)) as dbm_available,
        sum(not missing(dforeign)) as dforeign_available,
        sum(not missing(dlev)) as dlev_available,
        sum(not missing(dppe)) as dppe_available,
        sum(not missing(dinv)) as dinventory_available,
        sum(not missing(drd)) as drd_available,
        sum(not missing(drd_known)) as drd_known_available,
        sum(not missing(ddisc)) as ddisc_available,
        sum(not missing(dnol)) as dnol_available,
        sum(not missing(dnol_known)) as dnol_known_available,
        sum(same_cur12=1) as same_cur12_n,
        sum(same_cur23=1) as same_cur23_n,
        sum(same_cur12=0) as bad_cur12_n,
        sum(same_cur23=0) as bad_cur23_n,
        sum(curr_switch) as switch12_n,
        sum(curr_switch_23) as switch23_n,
        sum(nmiss(dproa,dlnsal,dsgrowth,dbm,dforeign,dlev,dppe,dinv,drd)=0)
            as complete_wo_dacc_and_nol,
        sum(nmiss(dproa,dlnsal,dsgrowth,dbm,dforeign,dlev,dppe,dinv,drd,ddisc)=0)
            as complete_with_dacc,
        sum(nmiss(dproa,dlnsal,dsgrowth,dbm,dforeign,dlev,dppe,dinv,drd,dnol)=0)
            as complete_with_nol,
        sum(nmiss(dproa,dlnsal,dsgrowth,dbm,dforeign,dlev,dppe,dinv,drd,ddisc,dnol)=0)
            as complete_all_controls
    from built where cash_sample=1;
quit;

title2 "Documented cash ETR level bounds applied before differencing";
proc sql;
    select sum(not missing(etr0)) as current_cash_etr_levels,
        sum(etr0_cap=1) as current_levels_capped,
        sum(not missing(etr1)) as prior_cash_etr_levels,
        sum(etr1_cap=1) as prior_levels_capped
    from built where inperiod=1;
quit;

title2 "Table 4 sample-screen counts before constructing separate model files";
proc sql;
    select sum(inperiod) as supported_period_rows,
        sum(pre_tax_sample) as eligible_positive_nonregulated,
        sum(cash_sample) as after_cash_tax_change,
        sum(base_sample) as complete_before_constraint,
        sum(sample_firm) as shared_both_rank_sample,
        sum(sample_dz) as rankdz_n, sum(sample_dkz) as rankdkz_n,
        sum(sample_tight) as tightening_n,
        sum(sample_tight_fy) as fiscal_end_tightening_n,
        sum(sample_tight_common) as common_tightening_n,
        sum(sample_firm_xrd) as firm_xrd_known,
        sum(sample_firm_nol) as firm_tlcf_known,
        sum(sample_firm_strict) as firm_both_known,
        sum(sample_tight_xrd) as tight_xrd_known,
        sum(sample_tight_nol) as tight_tlcf_known,
        sum(sample_tight_strict) as tight_both_known
    from built;
    select fyear, sum(pre_tax_sample) as positive_nonregulated,
        sum(cash_sample) as cash_tax_complete,
        sum(base_sample) as complete_before_constraint,
        sum(sample_firm) as both_rank_sample,
        sum(sample_dz) as rankdz_n, sum(sample_dkz) as rankdkz_n,
        sum(sample_tight) as tightening_n,
        sum(sample_tight_fy) as fiscal_end_tightening_n,
        sum(sample_tight_common) as common_tightening_n,
        sum(sample_firm_xrd) as firm_xrd_known,
        sum(sample_firm_nol) as firm_tlcf_known,
        sum(sample_firm_strict) as firm_both_known,
        sum(sample_tight_xrd) as tight_xrd_known,
        sum(sample_tight_nol) as tight_tlcf_known,
        sum(sample_tight_strict) as tight_both_known,
        sum(curr_switch and (sample_dz or sample_dkz or sample_tight)) as currency_switches,
        sum(curr_switch_23 and (sample_dz or sample_dkz or sample_tight)) as currency_switches_lag2
    from built group by fyear order by fyear;
quit;
title2 "Annual source currency codes and switches in estimation union";
proc freq data=built;
    where sample_dz or sample_dkz or sample_tight;
    tables curcd curncd curr_switch nat_switch / missing;
run;

%macro cutwins(flag=,pre=);
proc univariate data=built noprint;
    where &flag=1;
    var dcash dproa dlnsal dsgrowth dbm dforeign dlev dppe dinv drd ddisc tight;
    output out=cuts_&pre pctlpts=1 99
        pctlpre=&pre._dcash_ &pre._dproa_ &pre._dlnsal_ &pre._dsg_ &pre._dbm_
            &pre._dfor_ &pre._dlev_ &pre._dppe_ &pre._dinv_ &pre._drd_
            &pre._ddisc_ &pre._tight_
        pctlname=p1 p99;
run;
%mend;
%cutwins(flag=sample_firm,pre=firm)
%cutwins(flag=sample_tight,pre=tight)

proc univariate data=built noprint;
    where sample_firm=1;
    var dcash_uncap;
    output out=cuts_firm_uncap pctlpts=1 99 pctlpre=firm_uncap_ pctlname=p1 p99;
run;
proc univariate data=built noprint;
    where sample_tight=1;
    var dcash_uncap;
    output out=cuts_tight_uncap pctlpts=1 99 pctlpre=tight_uncap_ pctlname=p1 p99;
run;

proc univariate data=built noprint;
    where sample_tight_common=1;
    var tight_fy;
    output out=cuts_fy pctlpts=1 99 pctlpre=fy_tight_ pctlname=p1 p99;
run;

data final;
    if _n_=1 then set cuts_firm;
    if _n_=1 then set cuts_tight;
    if _n_=1 then set cuts_fy;
    if _n_=1 then set cuts_firm_uncap;
    if _n_=1 then set cuts_tight_uncap;
    set built;
    if not (inperiod and (sample_firm or sample_tight)) then delete;
    if sample_firm then do;
        w_dcash_f=min(max(dcash,firm_dcash_p1),firm_dcash_p99);
        w_dcash_uncap_f=min(max(dcash_uncap,firm_uncap_p1),firm_uncap_p99);
        w_dproa_f=min(max(dproa,firm_dproa_p1),firm_dproa_p99);
        w_dlnsal_f=min(max(dlnsal,firm_dlnsal_p1),firm_dlnsal_p99);
        w_dsg_f=min(max(dsgrowth,firm_dsg_p1),firm_dsg_p99);
        w_dbm_f=min(max(dbm,firm_dbm_p1),firm_dbm_p99);
        w_dfor_f=min(max(dforeign,firm_dfor_p1),firm_dfor_p99);
        w_dlev_f=min(max(dlev,firm_dlev_p1),firm_dlev_p99);
        w_dppe_f=min(max(dppe,firm_dppe_p1),firm_dppe_p99);
        w_dinv_f=min(max(dinv,firm_dinv_p1),firm_dinv_p99);
        w_drd_f=min(max(drd,firm_drd_p1),firm_drd_p99);
        w_ddisc_f=min(max(ddisc,firm_ddisc_p1),firm_ddisc_p99);
    end;
    if sample_tight then do;
        w_dcash_t=min(max(dcash,tight_dcash_p1),tight_dcash_p99);
        w_dcash_uncap_t=min(max(dcash_uncap,tight_uncap_p1),tight_uncap_p99);
        w_dproa_t=min(max(dproa,tight_dproa_p1),tight_dproa_p99);
        w_dlnsal_t=min(max(dlnsal,tight_dlnsal_p1),tight_dlnsal_p99);
        w_dsg_t=min(max(dsgrowth,tight_dsg_p1),tight_dsg_p99);
        w_dbm_t=min(max(dbm,tight_dbm_p1),tight_dbm_p99);
        w_dfor_t=min(max(dforeign,tight_dfor_p1),tight_dfor_p99);
        w_dlev_t=min(max(dlev,tight_dlev_p1),tight_dlev_p99);
        w_dppe_t=min(max(dppe,tight_dppe_p1),tight_dppe_p99);
        w_dinv_t=min(max(dinv,tight_dinv_p1),tight_dinv_p99);
        w_drd_t=min(max(drd,tight_drd_p1),tight_drd_p99);
        w_ddisc_t=min(max(ddisc,tight_ddisc_p1),tight_ddisc_p99);
        w_tight=min(max(tight,tight_tight_p1),tight_tight_p99);
    end;
    if sample_tight_common then
        w_tight_fy=min(max(tight_fy,fy_tight_p1),fy_tight_p99);
    keep gvkey fyear datadate sic2 sample_firm sample_dz sample_dkz sample_tight
        sample_firm_xrd sample_firm_nol sample_firm_strict
        sample_tight_xrd sample_tight_nol sample_tight_strict
        dcash dproa dlnsal dsgrowth dbm dforeign dlev dlevlt dppe dinv drd
        ddisc dnol rankdz rankdkz tight tight_fy tight_fy_gap w_tight_fy
        sample_tight_common same_cur12 same_cur23 w_dcash_f w_dcash_uncap_f w_dproa_f w_dlnsal_f
        w_dsg_f w_dbm_f w_dfor_f w_dlev_f w_dppe_f w_dinv_f w_drd_f w_ddisc_f
        w_dcash_t w_dcash_uncap_t w_dproa_t w_dlnsal_t w_dsg_t w_dbm_t w_dfor_t w_dlev_t
        w_dppe_t w_dinv_t w_drd_t w_ddisc_t w_tight curcd curncd curr_switch
        nat_switch curr_switch_23;
    label dcash="DCashETR" dproa="DPROA" dlnsal="DLnSales"
        dsgrowth="DSalesGrowth" dbm="DBM" dforeign="DForeign"
        dlev="DLeverage" dppe='DPP&E' dinv="DInventory" drd='DR&D'
        ddisc="DDiscAccruals" dnol="DNOL" rankdz="RankDZ"
        rankdkz="RankDKZ" tight="Tightening" sic2="Two-digit SICH";
run;

proc sort data=final; by gvkey fyear; run;
data final;
    set final;
    by gvkey;
    retain firmid 0;
    if first.gvkey then firmid+1;
    label firmid="Firm cluster";
run;

title2 "Final regression-input distributions before winsorization";
proc means data=final n nmiss mean std min p1 p50 p99 max;
    where sample_dz or sample_dkz or sample_tight;
    var dcash dproa dlnsal dsgrowth dbm dforeign dlev dppe dinv drd ddisc dnol
        rankdz rankdkz tight;
run;
title2 "Final analysis-year sample keys and counts";
proc sql;
    select fyear, sum(sample_dz) as rankdz_n, sum(sample_dkz) as rankdkz_n,
        sum(sample_tight) as tightening_n,
        sum(sample_firm_xrd) as firm_xrd_known,
        sum(sample_firm_nol) as firm_tlcf_known,
        sum(sample_firm_strict) as firm_both_known,
        sum(sample_tight_xrd) as tight_xrd_known,
        sum(sample_tight_nol) as tight_tlcf_known,
        sum(sample_tight_strict) as tight_both_known
    from final group by fyear order by fyear;
quit;
data out.table4_firm;
    set final;
    where sample_firm=1;
run;
data out.table4_tightening;
    set final;
    where sample_tight=1;
run;
title;
title2;
libname comp clear;
libname out clear;
filename slxml clear;
