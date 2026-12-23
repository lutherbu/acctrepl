/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 9–10 and 80–81; frozen field mapping and local resource catalog
   Setup note: Build the annual input from standard INDL/STD/D/C FUNDA records, preserve FUNDA SICH, supplement missing SICH from date-matched CO_INDUSTRY, and include the current COMPANY SIC/state fields as documented setup; assert one-to-one join keys.
*/

libname comp "@@ACCTREPL_SAS_ROOT@@/comp/d_na";
libname compco "@@ACCTREPL_SAS_ROOT@@/comp/d_na/company";
libname run ".";

/* The source's annual dataset is a single Compustat panel.  Retain its standard
   INDL/STD/D/C observations.  FUNDA.SICH is primary; dated CO_INDUSTRY.SICH
   fills only missing FUNDA values.  COMPANY.SIC is the author's named fallback
   but is a current dimension; this timing is retained as an explicit limitation.
   COMPANY.STATE is current and is retained because the author import keeps it. */
data work.funda_sel;
  set comp.funda(where=(indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C'));
  keep gvkey datadate sich fyear at mkvalt csho prcc_f xrd dvc oibdp ppegt ppent dltt dlc capx txdb ceq pstkrv prstkc ib dp seq dvp che invt emp aqc aqs rect sale ibcom xint txt act lct idit dvpsx_f ajex spi curcd;
run;

data work.coind_sel;
  set compco.co_industry(where=(consol='C' and popsrc='D'));
  keep gvkey datadate sich;
  rename sich=sich_ci;
run;

data work.company_sel;
  set compco.company(keep=gvkey sic state);
run;

proc sort data=work.funda_sel;
  by gvkey datadate;
run;
proc sort data=work.coind_sel;
  by gvkey datadate;
run;
proc sort data=work.company_sel;
  by gvkey;
run;

/* Stop on key ambiguity rather than perform a many-to-many join. */
proc sql;
  create table work._funda_dups as
    select gvkey, datadate, count(*) as n
    from work.funda_sel group by gvkey, datadate having count(*)>1;
  create table work._coind_dups as
    select gvkey, datadate, count(*) as n
    from work.coind_sel group by gvkey, datadate having count(*)>1;
  create table work._company_dups as
    select gvkey, count(*) as n
    from work.company_sel group by gvkey having count(*)>1;
  select count(*) into :funda_dup trimmed from work._funda_dups;
  select count(*) into :coind_dup trimmed from work._coind_dups;
  select count(*) into :company_dup trimmed from work._company_dups;
quit;
%if %sysevalf(&funda_dup > 0) %then %do;
  %put ERROR: Standard annual FUNDA panel has duplicate GVKEY-DATADATE keys.;
  %abort cancel;
%end;
%if %sysevalf(&coind_dup > 0) %then %do;
  %put ERROR: Dated CO_INDUSTRY has duplicate GVKEY-DATADATE keys after C/D selection.;
  %abort cancel;
%end;
%if %sysevalf(&company_dup > 0) %then %do;
  %put ERROR: Current COMPANY fallback is not unique by GVKEY.;
  %abort cancel;
%end;

proc sql;
  create table run.compa_all as
    select f.gvkey,
           f.datadate,
           case when missing(f.sich) then i.sich_ci else f.sich end as sich,
           c.sic,
           f.fyear,
           f.at, f.mkvalt, f.csho, f.prcc_f, f.xrd, f.dvc, f.oibdp,
           f.ppegt, f.ppent, f.dltt, f.dlc, f.capx, f.txdb, f.ceq,
           f.pstkrv, f.prstkc, f.ib, f.dp, f.seq, f.dvp, f.che, f.invt,
           f.emp, f.aqc, f.aqs, f.rect, f.sale, c.state, f.ibcom,
           f.xint, f.txt, f.act, f.lct, f.idit, f.dvpsx_f, f.ajex,
           f.spi, f.curcd
    from work.funda_sel as f
    left join work.coind_sel as i
      on f.gvkey=i.gvkey and f.datadate=i.datadate
    left join work.company_sel as c
      on f.gvkey=c.gvkey;
quit;

proc sql;
  select count(*) as annual_rows,
         min(datadate) as first_datadate format=yymmdd10.,
         max(datadate) as last_datadate format=yymmdd10.,
         sum(missing(sich)) as missing_sich,
         sum(missing(sic)) as missing_company_sic
  from run.compa_all;
quit;
