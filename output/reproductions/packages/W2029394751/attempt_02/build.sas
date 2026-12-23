options errorabend;

%let funda_file=%sysget(ACCTREPL_INPUT_1);
%let funda_dir=%sysfunc(tranwrd(%superq(funda_file),funda.sas7bdat,%str()));
libname comp "%superq(funda_dir)" access=readonly;
libname out "data";

/* Read only the catalogued annual table and variables needed for this fit. */
data work.raw;
  set comp.funda(keep=gvkey datadate fyear txpd txt pi spi fic sich conm cusip
                      indfmt datafmt consol popsrc);
  where fyear between 1995 and 2004
    and datafmt="STD" and consol="C" and popsrc="D"
    and indfmt in ("INDL","FS");
  format_rank=(indfmt ne "INDL");
run;

/* Prefer INDL when the merged file has the same firm-date-year in both formats;
   retain FS-only keys. */
proc sort data=work.raw;
  by gvkey fyear datadate format_rank;
run;
data work.annual;
  set work.raw;
  by gvkey fyear datadate;
  if first.datadate;
  length name_up $70 cusip6 $6;
  name_up=upcase(strip(conm));
  cusip6=upcase(substrn(strip(cusip),1,6));
  is_us=(upcase(strip(fic))="USA");
  noncorp_name=(index(name_up,"TRUST")>0 and
                substrn(name_up,max(1,lengthn(name_up)-2),3)="-LP");
  noncorp_cusip=(lengthn(cusip6)=6 and substrn(cusip6,6,1) in ("Y","Z"));
  noncorp_row=(sich=6798 or noncorp_name or noncorp_cusip);
  core_missing=(missing(txpd) or missing(txt) or missing(pi));
  spi_missing=missing(spi);
  keep gvkey datadate fyear txpd txt pi spi fic sich conm cusip indfmt
       is_us noncorp_row core_missing spi_missing;
run;

/* Confirm the selected annual records are unique at firm-year grain. */
proc sql noprint;
  select count(*) into :duplicate_firm_year trimmed
  from (select gvkey, fyear, count(*) as n
        from work.annual
        group by gvkey, fyear
        having count(*)>1) as d;
quit;
%put NOTE: Remaining duplicate GVKEY-FYEAR groups after format preference=&duplicate_firm_year;
%if &duplicate_firm_year>0 %then %do;
  %put ERROR: Duplicate GVKEY-FYEAR keys remain after annual format selection.;
  %abort cancel;
%end;

proc sql;
  title "Selected annual source coverage by fiscal year";
  select fyear, count(*) as rows, count(distinct gvkey) as firms,
         sum(core_missing) as rows_missing_core,
         sum(spi_missing) as rows_missing_spi,
         sum(is_us) as fic_usa_rows,
         sum(noncorp_row) as noncorp_rows
  from work.annual
  group by fyear
  order by fyear;

  title "Source row and merge-key aggregate checks";
  select count(*) as selected_rows,
         count(distinct gvkey) as distinct_gvkeys,
         sum(missing(gvkey)) as missing_gvkey,
         sum(missing(datadate)) as missing_datadate,
         count(distinct fyear) as fiscal_years
  from work.annual;

  title "Ten-year firm screen and definition counts";
  create table work.firm_summary as
  select gvkey,
         count(*) as n_rows,
         count(distinct fyear) as n_fyears,
         min(fyear) as first_fyear,
         max(fyear) as last_fyear,
         sum(core_missing) as n_core_missing,
         sum(is_us) as n_us_years,
         max(noncorp_row) as noncorp_flag,
         sum(spi_missing) as n_spi_missing,
         sum(case when indfmt="INDL" then 1 else 0 end) as n_indl_years,
         sum(txpd) as sum_txpd,
         sum(pi) as sum_pi,
         coalesce(sum(spi),0) as sum_spi,
         sum(pi)-coalesce(sum(spi),0) as denom10
  from work.annual
  group by gvkey;
quit;

data work.firm_summary;
  set work.firm_summary;
  core_ok=(n_rows=10 and n_fyears=10 and first_fyear=1995 and last_fyear=2004
           and n_core_missing=0 and n_us_years=10 and noncorp_flag=0);
  pos_pi10=(sum_pi>0);
  pos_den10=(denom10>0);
  spi_complete=(n_spi_missing=0);
  etr10=.;
  if pos_den10 then do;
    etr10=sum_txpd/denom10;
    if etr10<0 then etr10=0;
    else if etr10>1 then etr10=1;
  end;
run;

proc sql;
  title "Firm-level attrition and retained definition flags";
  select count(*) as all_firms,
         sum(core_ok) as core_eligible_firms,
         sum(core_ok and pos_den10) as positive_denominator_firms,
         sum(core_ok and pos_pi10) as positive_pi_firms,
         sum(core_ok and pos_den10 and spi_complete) as positive_den_spi_complete,
         sum(core_ok and pos_den10 and not spi_complete) as positive_den_spi_missing
  from work.firm_summary;
quit;

proc sort data=work.annual;
  by gvkey fyear datadate;
run;
proc sort data=work.firm_summary;
  by gvkey;
run;
data work.panel;
  merge work.annual(in=a) work.firm_summary(in=b);
  by gvkey;
  if a and b and core_ok;
  denom1=.;
  etr1=.;
  if not missing(pi) and not missing(spi) then do;
    denom1=pi-spi;
    if denom1 ne 0 then do;
      etr1=txpd/denom1;
      if etr1<0 then etr1=0;
      else if etr1>1 then etr1=1;
    end;
  end;
  label gvkey="Compustat GVKEY"
        datadate="Fiscal period end"
        fyear="Fiscal year"
        etr10="CASH ETR10, winsorized to [0,1]"
        etr1="CASH ETR1, winsorized to [0,1]"
        denom10="Ten-year denominator: sum(PI)-sum(SPI)"
        denom1="One-year denominator: PI-SPI"
        pos_den10="Positive ten-year denominator"
        pos_pi10="Positive ten-year summed PI"
        spi_complete="SPI observed in all ten years"
        n_spi_missing="Number of missing SPI years";
run;

proc sql;
  title "Final panel key and model-input diagnostics";
  select count(*) as panel_rows,
         count(distinct gvkey) as panel_firms,
         sum(missing(etr10)) as rows_without_etr10,
         sum(missing(etr1)) as rows_without_etr1,
         sum(pos_den10) as rows_positive_etr10,
         sum(spi_complete) as rows_spi_complete
  from work.panel;

  select fyear, count(*) as rows,
         sum(pos_den10) as rows_positive_etr10,
         sum(spi_complete) as rows_spi_complete,
         sum(missing(etr1)) as rows_without_observed_etr1
  from work.panel
  group by fyear
  order by fyear;
quit;

/* The panel keeps all ten years and eligibility flags; Stata performs the
   source-described seeded Table 2 draw and post-draw denominator exclusion. */
data out.main;
  set work.panel;
run;

libname comp clear;
libname out clear;
title;
