/* Read-only adaptation of the frozen local Compustat and CRSP inputs. */
options validvarname=v7;
libname comp "@@ACCTREPL_SAS_ROOT@@/comp/d_na" access=readonly;
libname ccm "@@ACCTREPL_SAS_ROOT@@/crsp/a_ccm" access=readonly;
libname crsp "@@ACCTREPL_SAS_ROOT@@/crsp/a_stock" access=readonly;

proc sql;
    create table work.funda_screen as
    select gvkey, fyear, datadate, curcd,
           ib, cshpri, prcc_f, oancf, xidoc, act, lct, che, dlc,
           txp, dp, ppegt, invt, at, capx, ivncf, xrd, ceq
    from comp.funda
    where indfmt = 'INDL'
      and datafmt = 'STD'
      and popsrc = 'D'
      and consol = 'C'
      and fyear between 1961 and 2014;

    create table work.annual_linked as
    select a.gvkey, b.lpermno, a.fyear, a.datadate, a.curcd,
           a.ib, a.cshpri, a.prcc_f, a.oancf, a.xidoc, a.act, a.lct,
           a.che, a.dlc, a.txp, a.dp, a.ppegt, a.invt, a.at,
           a.capx, a.ivncf, a.xrd, a.ceq
    from work.funda_screen as a
    inner join ccm.ccmxpf_linktable as b
      on a.gvkey = b.gvkey
     and (missing(b.linkdt) or b.linkdt <= a.datadate)
     and (missing(b.linkenddt) or b.linkenddt >= a.datadate)
    where b.lpermno > 0
      and b.linktype in ('LC','LU')
      and b.linkprim in ('P','C')
      and b.usedflag = 1
    order by b.lpermno, a.datadate;

    create table work.annual_permno_fyear_dups as
    select lpermno, fyear, count(*) as row_count,
           count(distinct gvkey) as gvkey_count,
           count(distinct datadate) as datadate_count
    from work.annual_linked
    group by lpermno, fyear
    having count(*) > 1;

    create table work.gvkey_date_permno_dups as
    select gvkey, datadate, count(distinct lpermno) as permno_count
    from work.annual_linked
    group by gvkey, datadate
    having count(distinct lpermno) > 1;

    create table work.permno_date_gvkey_dups as
    select lpermno, datadate, count(distinct gvkey) as gvkey_count
    from work.annual_linked
    group by lpermno, datadate
    having count(distinct gvkey) > 1;

    create table work.crsp_monthly as
    select m.permno, m.date, m.ret, n.shrcd, n.exchcd, i.vwretd
    from crsp.msf as m
    left join crsp.msenames as n
      on m.permno = n.permno
     and n.namedt <= m.date
     and (missing(n.nameendt) or n.nameendt >= m.date)
    left join crsp.msi as i
      on m.date = i.date
    where m.date between '01JAN1961'd and '31DEC2015'd
    order by m.permno, m.date;

    create table work.crsp_permno_date_dups as
    select permno, date, count(*) as row_count
    from work.crsp_monthly
    group by permno, date
    having count(*) > 1;
quit;

proc sort data=work.annual_linked out=work.annual_for_export;
    by lpermno datadate;
run;

data work.annual_export;
    set work.annual_for_export;
    array numeric_values[*] lpermno fyear datadate ib cshpri prcc_f oancf xidoc
        act lct che dlc txp dp ppegt invt at capx ivncf xrd ceq;
    do numeric_index = 1 to dim(numeric_values);
        if missing(numeric_values[numeric_index]) then numeric_values[numeric_index] = .;
    end;
    drop numeric_index;
    format datadate yymmddn8.;
run;

data work.crsp_export;
    set work.crsp_monthly;
    array numeric_values[*] permno date ret shrcd exchcd vwretd;
    do numeric_index = 1 to dim(numeric_values);
        if missing(numeric_values[numeric_index]) then numeric_values[numeric_index] = .;
    end;
    drop numeric_index;
    format date yymmddn8.;
run;

proc sort data=work.annual_linked out=work.annual_unique_rows
          nodupkey dupout=work.annual_exact_dups;
    by _all_;
run;

proc sort data=work.crsp_monthly out=work.crsp_unique_rows
          nodupkey dupout=work.crsp_exact_dups;
    by _all_;
run;

proc sql noprint;
    select count(*) into :n_funda trimmed from work.funda_screen;
    select count(*) into :n_annual trimmed from work.annual_linked;
    select count(*) into :n_annual_dupgroups trimmed from work.annual_permno_fyear_dups;
    select coalesce(sum(gvkey_count > 1),0) into :n_annual_multigvkey trimmed
      from work.annual_permno_fyear_dups;
    select coalesce(sum(datadate_count = 1),0) into :n_annual_samedate_groups trimmed
      from work.annual_permno_fyear_dups;
    select count(*) into :n_gvkey_date_conflicts trimmed from work.gvkey_date_permno_dups;
    select count(*) into :n_permno_date_conflicts trimmed from work.permno_date_gvkey_dups;
    select count(*) into :n_annual_exact_extra trimmed from work.annual_exact_dups;
    select count(*) into :n_crsp trimmed from work.crsp_monthly;
    select count(*) into :n_crsp_dupgroups trimmed from work.crsp_permno_date_dups;
    select count(*) into :n_crsp_exact_extra trimmed from work.crsp_exact_dups;
quit;

%put NOTE: ADAPTER_FUNDA_SCREEN_ROWS=&n_funda;
%put NOTE: ADAPTER_ANNUAL_LINKED_ROWS=&n_annual;
%put NOTE: ADAPTER_ANNUAL_PERMNO_FYEAR_DUP_GROUPS=&n_annual_dupgroups;
%put NOTE: ADAPTER_ANNUAL_PERMNO_FYEAR_MULTI_GVKEY_GROUPS=&n_annual_multigvkey;
%put NOTE: ADAPTER_ANNUAL_PERMNO_FYEAR_SINGLE_DATADATE_DUP_GROUPS=&n_annual_samedate_groups;
%put NOTE: ADAPTER_GVKEY_DATADATE_MULTI_PERMNO_GROUPS=&n_gvkey_date_conflicts;
%put NOTE: ADAPTER_PERMNO_DATADATE_MULTI_GVKEY_GROUPS=&n_permno_date_conflicts;
%put NOTE: ADAPTER_ANNUAL_EXACT_DUPLICATE_EXTRA_ROWS=&n_annual_exact_extra;
%put NOTE: ADAPTER_CRSP_MONTHLY_ROWS=&n_crsp;
%put NOTE: ADAPTER_CRSP_PERMNO_DATE_DUP_GROUPS=&n_crsp_dupgroups;
%put NOTE: ADAPTER_CRSP_EXACT_DUPLICATE_EXTRA_ROWS=&n_crsp_exact_extra;

data work.adapter_summary;
    length metric $80 value 8;
    metric='FUNDA_screen_rows'; value=&n_funda; output;
    metric='annual_linked_rows'; value=&n_annual; output;
    metric='annual_permno_fyear_duplicate_groups'; value=&n_annual_dupgroups; output;
    metric='annual_permno_fyear_multi_gvkey_groups'; value=&n_annual_multigvkey; output;
    metric='annual_permno_fyear_single_datadate_duplicate_groups'; value=&n_annual_samedate_groups; output;
    metric='gvkey_datadate_multi_permno_groups'; value=&n_gvkey_date_conflicts; output;
    metric='permno_datadate_multi_gvkey_groups'; value=&n_permno_date_conflicts; output;
    metric='annual_exact_duplicate_extra_rows'; value=&n_annual_exact_extra; output;
    metric='crsp_monthly_rows_after_dated_name_market_join'; value=&n_crsp; output;
    metric='crsp_permno_date_duplicate_groups'; value=&n_crsp_dupgroups; output;
    metric='crsp_exact_duplicate_extra_rows'; value=&n_crsp_exact_extra; output;
run;

proc export data=work.annual_export
    outfile='Data/Original/Compu_annual.csv' dbms=csv replace;
    putnames=yes;
run;
proc export data=work.crsp_export
    outfile='Data/Original/CRSP_monthly.csv' dbms=csv replace;
    putnames=yes;
run;
proc export data=work.adapter_summary
    outfile='Data/Original/adapter_summary.csv' dbms=csv replace;
    putnames=yes;
run;
