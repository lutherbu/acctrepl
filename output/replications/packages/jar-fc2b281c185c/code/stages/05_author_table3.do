/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 226–256
   Setup note: Import the SAS coefficient panel with lower-case variable names, save the Stata merge input, cap the pooled Table 3 sample at the source-supported FY2018 endpoint before winsorization, and retain both reghdfe models.
*/

version 18
set more off
which winsor
which reghdfe
which ftools
import sas b_dec_16.sas7bdat, clear
rename *, lower
save b_dec_16.dta, replace

use compa_from_Huan_final_JAR, clear
gen year=year(datadate)
merge 1:1 gvkey datadate using b_dec_16,keepusing(b b_dec n)
drop if _m==2
drop _merge
replace b_dec=b_dec*(-1)
replace b_dec=. if n<16
drop n
drop year
rename fyear year
sort gvkey_n year
xtset gvkey_n year, yearly
egen sic3_year=group(sic3 year)
keep if year>=1978 & year<=2018 
foreach var in f_DPS b_dec lnsize_at lev q cashholding ppeta ROA ROAVol SI Persist {
winsor `var', gen(w`var') p(0.01)
}
gen neg_wSI=-wSI

set more off
unab control: wlnsize_at wlev wq wcashholding wppeta wROA wROAVol LOSS neg_wSI wPersist

reghdfe wf_DPS wb_dec `control', noabsorb cluster(gvkey_n)
tempvar t3c1_sample
generate byte `t3c1_sample' = e(sample)

quietly count if e(sample) & year<=2016
local orig1 = r(N)
quietly count if e(sample) & year>2016
local added1 = r(N)
quietly summarize year if e(sample), meanonly
local first1 = r(min)
local last1 = r(max)
quietly count if e(sample)
local n1 = r(N)
local b1 = _b[wb_dec]
local se1 = _se[wb_dec]
local t1 = `b1'/`se1'
local p1 = 2*ttail(e(df_r),abs(`t1'))
local r21 = e(r2)
quietly count if `t3c1_sample' & missing(sic3_year)
local missing_fe1 = r(N)
tempvar firmtag1
egen byte `firmtag1' = tag(gvkey_n) if e(sample)
quietly count if `firmtag1'==1
local clusters1 = r(N)
drop `firmtag1'
display "EXT_SAMPLE t3_c1_nofe `orig1' `added1' `last1'"
display "EXT_FIT t3_c1_nofe first_year `first1' last_year `last1' N `n1' clusters `clusters1' missing_sic3_year `missing_fe1' b " %24.17g (`b1') " se " %24.17g (`se1') " t " %24.17g (`t1') " p " %24.17g (`p1') " r2 " %24.17g (`r21')
file open t3c1 using "table3_col1_summary.csv", write text replace
file write t3c1 "key,original_n,added_n,last_added,first_year,last_year,n,firm_clusters,coef,cluster_se,t,p,r2,missing_sic3_year,rows_dropped,omitted_total,omitted_missing_fe,omitted_singletons,omitted_non_singletons,sic3_year_cells" _n
file write t3c1 "t3_c1_nofe,`orig1',`added1',`last1',`first1',`last1',`n1',`clusters1'," %24.17g (`b1') "," %24.17g (`se1') "," %24.17g (`t1') "," %24.17g (`p1') "," %24.17g (`r21') ",`missing_fe1',NA,NA,NA,NA,NA,NA" _n
file close t3c1

keep if e(sample)
reghdfe wf_DPS wb_dec `control', a(sic3_year) cluster(gvkey_n) 
tempvar t3c2_sample
generate byte `t3c2_sample' = e(sample)

quietly count if e(sample) & year<=2016
local orig2 = r(N)
quietly count if e(sample) & year>2016
local added2 = r(N)
quietly summarize year if e(sample), meanonly
local first2 = r(min)
local last2 = r(max)
quietly count if e(sample)
local n2 = r(N)
local b2 = _b[wb_dec]
local se2 = _se[wb_dec]
local t2 = `b2'/`se2'
local p2 = 2*ttail(e(df_r),abs(`t2'))
local r22 = e(r2)
local rows_dropped = `n1' - `n2'
quietly count if `t3c1_sample' & !`t3c2_sample'
local omitted_total = r(N)
quietly count if `t3c1_sample' & !`t3c2_sample' & missing(sic3_year)
local omitted_missing_fe = r(N)
tempvar obsorder
generate long `obsorder' = _n
tempvar celln2
bysort sic3_year: egen long `celln2' = total(`t3c1_sample')
sort `obsorder'
drop `obsorder'
quietly count if `t3c1_sample' & !`t3c2_sample' & !missing(sic3_year) & `celln2'==1
local omitted_singletons = r(N)
quietly count if `t3c1_sample' & !`t3c2_sample' & !missing(sic3_year) & `celln2'>1
local omitted_non_singletons = r(N)
tempvar firmtag2
egen byte `firmtag2' = tag(gvkey_n) if e(sample)
quietly count if `firmtag2'==1
local clusters2 = r(N)
drop `firmtag2'
tempvar celltag2
egen byte `celltag2' = tag(sic3_year) if e(sample) & !missing(sic3_year)
quietly count if `celltag2'==1
local cells2 = r(N)
drop `celltag2'
display "EXT_SAMPLE t3_c2_sic3yr `orig2' `added2' `last2'"
display "EXT_DROP t3_c2_sic3yr rows_dropped `rows_dropped' omitted_total `omitted_total' missing_sic3_year `omitted_missing_fe' singleton_rows `omitted_singletons' non_singleton_rows `omitted_non_singletons'"
display "EXT_FIT t3_c2_sic3yr first_year `first2' last_year `last2' N `n2' clusters `clusters2' sic3_year_cells `cells2' b " %24.17g (`b2') " se " %24.17g (`se2') " t " %24.17g (`t2') " p " %24.17g (`p2') " r2 " %24.17g (`r22')
file open t3c2 using "table3_col2_summary.csv", write text replace
file write t3c2 "key,original_n,added_n,last_added,first_year,last_year,n,firm_clusters,coef,cluster_se,t,p,r2,missing_sic3_year,rows_dropped,omitted_total,omitted_missing_fe,omitted_singletons,omitted_non_singletons,sic3_year_cells" _n
file write t3c2 "t3_c2_sic3yr,`orig2',`added2',`last2',`first2',`last2',`n2',`clusters2'," %24.17g (`b2') "," %24.17g (`se2') "," %24.17g (`t2') "," %24.17g (`p2') "," %24.17g (`r22') ",`missing_fe1',`rows_dropped',`omitted_total',`omitted_missing_fe',`omitted_singletons',`omitted_non_singletons',`cells2'" _n
file close t3c2
drop `t3c1_sample' `t3c2_sample' `celln2'

/* generating identifiers */

keep gvkey 
duplicates drop
save identifier_gvkey
