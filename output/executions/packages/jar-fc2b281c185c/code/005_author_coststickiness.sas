/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 199–221
   Setup note: Import the Stata 12 handoff; correct only the source misspelling of DESCENDING; preserve the 0–15 window, nonmissing screens, BY-group PROC REG model and OUTEST-derived b_dec/n fields.
*/

libname run ".";
proc import datafile="compa_q1.dta" out=work.compa_q1 dbms=dta replace;
run;

data compa_q1_16;
set compa_q1;
drop gvkey_datadate;
if order_q_dist>=0 & order_q_dist<=15;
if missing(ch_lg_xsgaq) or missing(ch_lg_saleq) then delete;
run;

proc sort data=compa_q1_16;
by gvkey datadate descending order_q_dist;
run;

proc reg data=compa_q1_16 noprint outest=b_dec_16 edf;
by gvkey datadate;
model ch_lg_xsgaq=ch_lg_saleq dec_ch_lg_saleq;
quit;

data b_dec_16(drop=_p_ _edf_);
set b_dec_16(keep=gvkey datadate ch_lg_saleq dec_ch_lg_saleq _p_ _edf_ _rsq_);
n=_p_+_edf_;
rename dec_ch_lg_saleq=b_dec;
rename ch_lg_saleq=b;
rename _rsq_=r_square;
run;

data run.b_dec_16;
  set b_dec_16;
run;
