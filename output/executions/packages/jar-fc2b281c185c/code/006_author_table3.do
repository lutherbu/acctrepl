/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 226–256
   Setup note: Import the SAS coefficient panel with lower-case variable names, save the Stata merge input, and retain the author’s final year range, winsorization and both reghdfe models.
*/

version 18
set more off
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
keep if year>=1978 & year<=2016 
foreach var in f_DPS b_dec lnsize_at lev q cashholding ppeta ROA ROAVol SI Persist {
winsor `var', gen(w`var') p(0.01)
}
gen neg_wSI=-wSI

set more off
unab control: wlnsize_at wlev wq wcashholding wppeta wROA wROAVol LOSS neg_wSI wPersist

reghdfe wf_DPS wb_dec `control', noabsorb cluster(gvkey_n)
keep if e(sample)
reghdfe wf_DPS wb_dec `control', a(sic3_year) cluster(gvkey_n) 

/* generating identifiers */

keep gvkey 
duplicates drop
save identifier_gvkey
