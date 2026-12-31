/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 142–161
   Setup note: Import the Stata 12 annual handoff and use the standard INDL/STD/D/C quarterly panel; the original 0–20 quarter join, key fields and sort are preserved.
*/

libname comp "@@ACCTREPL_SAS_ROOT@@/comp/d_na";
libname run ".";

proc import datafile="compa_all.dta" out=work.compa_all dbms=dta replace;
run;

data compa;
  set work.compa_all(keep=gvkey datadate fyear);
  if missing(datadate) then delete;
  if missing(fyear) then fyear=year(datadate);
  /* FY2018 is the last bound supported by the unchanged stage 03 key assertions. */
  if fyear<1978 or fyear>2018 then delete;
  keep gvkey datadate num_qtr;
  num_qtr=(year(datadate)-1980)*4+qtr(datadate);
run;

data compq1;
  set comp.fundq(where=(indfmt='INDL' and datafmt='STD' and popsrc='D' and consol='C')
                 keep=gvkey datadate fyearq fqtr fyr datacqtr datafqtr saleq xsgaq atq cogsq oiadpq xrdq indfmt datafmt popsrc consol);
  keep gvkey datadate fyearq fqtr fyr datacqtr datafqtr saleq xsgaq atq cogsq oiadpq xrdq num_qtr;
  num_qtr=(year(datadate)-1980)*4+qtr(datadate);
run;

proc sql;
create table compa_q as select
a.*,b.datadate as datadateq,b.fyearq,b.fqtr,b.fyr,b.datacqtr,b.datafqtr,b.num_qtr as num_qtrq,b.saleq,b.xsgaq,b.atq,b.cogsq,b.oiadpq,b.xrdq
from compa as  a left join compq1 as b
on a.gvkey=b.gvkey and a.num_qtr-b.num_qtr>=0 and a.num_qtr-b.num_qtr<=20;
quit;

proc sort data=compa_q out=run.compa_q;
by gvkey datadate datadateq;
run;
