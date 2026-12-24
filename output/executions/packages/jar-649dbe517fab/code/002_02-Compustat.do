/******************************************************************************/
/* Title:   Evaluation of Model Predictions in Compustat Data                 */
/* Authors: M. Breuer, D. Windisch                                            */
/* Date:    11/29/2018                                                        */
/******************************************************************************/
/* Program description:                                                       */
/* Generates Figures and Tables using Compustat, CRSP, and I/B/E/S data       */
/******************************************************************************/

*Preliminaries*
version 13.1
clear all
set more off
set type double
global directory "."

**Data**
version 18
import delimited using "$directory/Data/Original/CRSP_monthly.csv", varnames(1) case(lower) asdouble clear
gen double _date_stata = daily(string(date, "%8.0f"), "YMD") if !missing(date)
assert !missing(_date_stata) if !missing(date)
assert inrange(_date_stata, td(01jan1961), td(31dec2015)) if !missing(_date_stata)
drop date
rename _date_stata date
format date %td
version 13.1

**Sample**

*Ordinary shares of stocks listed on NYSE, AMEX, or NASDAQ*
keep if shrcd == 10|shrcd == 11|shrcd == 12
keep if exchcd == 1|exchcd == 2|exchcd == 3

*Panel*
gen tradingdate = mofd(date)
sort permno tradingdate
duplicates tag permno tradingdate, gen(_dup_month)
count if _dup_month > 0
local n_month_duprows = r(N)
display as text "CRSP_PERMNO_MONTH_DUPLICATE_ROWS=" %12.0f `n_month_duprows' 
assert _dup_month == 0
drop _dup_month
xtset permno tradingdate, monthly

*Cumulative 1-year returns (at fiscal year end + 3m)*
gen r = ln(1+ret)
gen v = ln(1+vwretd)
gen ret1y = r
gen vwret1y = v
forvalues i = 1/11 {
	replace ret1y = ret1y+l`i'.r
	replace vwret1y = vwret1y+l`i'.v
}
replace ret1y = exp(f3.ret1y)-1
replace vwret1y = exp(f3.vwret1y)-1

*Market-adjusted 1-year returns*
gen aret1y = ret1y - vwret1y
label var aret1y "Market Adjusted Annual Return (-9 to +3)"

*Matchdate (year-month)*
gen matchdate = tradingdate

*Saving*
keep permno matchdate aret1y
save "$directory/Data/Output/annualreturns.dta", replace
*** Prepare Compustat Sample ***
********************************************************************************

*Data prepared by the local SAS adapter*
**Data**
version 18
import delimited using "$directory/Data/Original/Compu_annual.csv", varnames(1) case(lower) asdouble stringcols(1 5) clear
gen double _datadate_stata = daily(string(datadate, "%8.0f"), "YMD") if !missing(datadate)
assert !missing(_datadate_stata) if !missing(datadate)
assert inrange(_datadate_stata, td(01jan1961), td(31dec2015)) if !missing(_datadate_stata)
drop datadate
rename _datadate_stata datadate
format datadate %td
version 13.1

*Select data*
keep gvkey lpermno fyear datadate curcd ib cshpri prcc_f oancf xidoc act lct che dlc ///
txp dp ppegt invt at capx ivncf xrd ceq

*Add annual returns*
ren lpermno permno
gen matchdate = mofd(datadate)
duplicates tag permno matchdate, gen(_dup_matchdate)
count if _dup_matchdate > 0
local n_match_duprows = r(N)
display as text "ANNUAL_PERMNO_MONTH_DUPLICATE_ROWS=" %12.0f `n_match_duprows' 
assert _dup_matchdate == 0
drop _dup_matchdate
merge 1:1 permno matchdate using "$directory/Data/Output/annualreturns.dta", keep(1 3) nogenerate
* Aggregate identity and duplicate diagnostics before the author drop.
duplicates tag permno fyear, gen(_dup_fy)
egen byte _tag_fy = tag(permno fyear)
count if _tag_fy & _dup_fy > 0
local n_dup_fy_groups = r(N)
count if _dup_fy > 0
local n_dup_fy_rows = r(N)
egen byte _tag_gvkey = tag(permno fyear gvkey)
bys permno fyear: egen int _n_gvkey = total(_tag_gvkey)
count if _tag_fy & _n_gvkey > 1
local n_id_conflicts = r(N)
duplicates tag gvkey permno fyear datadate curcd ib cshpri prcc_f oancf xidoc act lct che dlc txp dp ppegt invt at capx ivncf xrd ceq, gen(_dup_exact)
count if _dup_exact > 0
local n_exact_duplicate_rows = r(N)
display as text "ANNUAL_PERMNO_FYEAR_DUP_GROUPS=" %12.0f `n_dup_fy_groups' " DUP_ROWS=" %12.0f `n_dup_fy_rows' " GVKEY_CONFLICT_GROUPS=" %12.0f `n_id_conflicts' " EXACT_DUP_ROWS=" %12.0f `n_exact_duplicate_rows' 
drop _dup_fy _tag_fy _tag_gvkey _n_gvkey _dup_exact
*Panel*
sort permno datadate
duplicates drop permno fyear, force
sort permno fyear
xtset permno fyear
by permno: gen byte consecutive_lag = 0
by permno: replace consecutive_lag = 1 if _n > 1 & fyear == fyear[_n-1] + 1
by permno: gen byte curcd_changed = 0
by permno: replace curcd_changed = 1 if _n > 1 & consecutive_lag == 1 & strtrim(curcd) != "" & strtrim(curcd[_n-1]) != "" & strtrim(curcd) != strtrim(curcd[_n-1])
by permno: gen byte curcd_missing = 0
by permno: replace curcd_missing = 1 if _n > 1 & consecutive_lag == 1 & (strtrim(curcd) == "" | strtrim(curcd[_n-1]) == "")
by permno: gen byte curcd_ok = 0
by permno: replace curcd_ok = 1 if _n > 1 & consecutive_lag == 1 & strtrim(curcd) != "" & strtrim(curcd[_n-1]) != "" & strtrim(curcd) == strtrim(curcd[_n-1])
count if inrange(fyear, 1963, 2014) & consecutive_lag == 1
local n_consecutive_lags = r(N)
count if inrange(fyear, 1963, 2014) & consecutive_lag == 0
local n_no_prior = r(N)
count if inrange(fyear, 1963, 2014) & curcd_changed == 1
local n_curcd_changes = r(N)
count if inrange(fyear, 1963, 2014) & curcd_missing == 1
local n_curcd_unverified = r(N)
display as text "CONSECUTIVE_FYEAR_LAGS=" %12.0f `n_consecutive_lags' " NO_ADJACENT_PRIOR_FYEAR=" %12.0f `n_no_prior' " CURRENCY_CHANGED_CURRENT_LAG=" %12.0f `n_curcd_changes' " CURRENCY_CURRENT_OR_LAG_MISSING=" %12.0f `n_curcd_unverified' " WINDOW=1963-2014"

********************************************************************************
*** Main Variables Definition ***
********************************************************************************

*Earnings*
gen inc = ib/cshpri/l.prcc_f if l.prcc_f >= 1 
label var inc "Earnings"

*Operating Cash Flow*
gen cfo	= (oancf-xidoc)/cshpri/l.prcc_f if l.prcc_f >= 1
label var cfo "Operating Cash Flow"

*Accruals*
gen acc = inc - cfo
label var acc "Accruals"

*Accruals/Operating Cash Flow from Balance Sheet Approach*
gen acc_bs = (d.act - d.lct - d.che + d.dlc + d.txp - dp)/cshpri/l.prcc_f if l.prcc_f >= 1
gen cfo_bs = inc - acc_bs

replace acc = acc_bs if acc == .
replace cfo = cfo_bs if cfo == .

*Earnings: Operating Cash Flow less Depreciation*
gen oancfdp = oancf - xidoc - dp
replace oancfdp = ib - (d.act - d.lct - d.che + d.dlc + d.txp) if oancfdp == .
gen mic = oancfdp/cshpri/l.prcc_f if l.prcc_f >= 1
label var mic "Model Earnings"

*Negative Return Dummy*
gen d = (aret1y < 0) if aret1y != .
label var d "Negative Returns"

*Investment-to-Assets Ratio*
gen iva = (d.ppegt + d.invt)/l.at if l.prcc_f >= 1
label var iva "Investment-to-Assets Ratio"

*Investment Growth*
replace xrd = 0 if xrd == .
gen ivg = (d.capx + d.xrd)/(l.capx + l.xrd)
replace ivg = 0 if d.capx == 0 & d.xrd == 0 & l.capx == 0 & l.xrd == 0
replace ivg = . if l.prcc_f < 1
label var ivg "Investment Growth"

*Investing Cash Flow*
replace ivncf = ivncf*-1
gen ivc = ivncf/l.at if l.prcc_f >= 1
label var ivc "Investing Cash Flow"
foreach v in inc cfo acc acc_bs cfo_bs oancfdp mic iva ivg ivc {
    replace `v' = . if curcd_ok != 1
}
drop curcd curcd_ok curcd_changed curcd_missing consecutive_lag gvkey


*Volatility Measures* (Min. obs = 5)*
egen ct_inc = count(inc) if fyear >= 1963 & fyear <= 2014, by(permno)
egen sd_inc = sd(inc) if ct_inc >= 5 & inc != . & fyear >= 1963 & fyear <= 2014, by(permno)
egen ct_cfo = count(cfo) if fyear >= 1963 & fyear <= 2014, by(permno)
egen sd_cfo = sd(cfo) if ct_cfo >= 5 & cfo != . & fyear >= 1963 & fyear <= 2014, by(permno)
egen ct_acc = count(acc) if fyear >= 1963 & fyear <= 2014, by(permno)
egen sd_acc = sd(acc) if ct_acc >= 5 & acc != . & fyear >= 1963 & fyear <= 2014, by(permno)
egen ct_in2 = count(inc) if fyear >= 1993 & fyear <= 2014, by(permno)
egen sd_in2 = sd(inc) if ct_inc >= 5 & inc != . & fyear >= 1993 & fyear <= 2014, by(permno)
egen ct_mic = count(mic) if fyear >= 1963 & fyear <= 2014, by(permno)
egen sd_mic = sd(mic) if ct_mic >= 5 & mic != . & fyear >= 1963 & fyear <= 2014, by(permno)
drop ct_*

*Market-to-Book*
gen mtb = (prcc_f*cshpri)/ceq if ceq > 0

*Define time-period*
drop if fyear < 1963|fyear > 2014

*Trim variables at 1%*
qui {
local variables="aret* inc cfo acc mic iva ivg ivc ib mtb"
foreach var of varlist `variables' {
sum `var', d
replace `var'=. if `var'>=r(p99)
replace `var'=. if `var'<=r(p1)
}
}

*Saving*
save "$directory/Data/Output/finaldata.dta", replace


* Panel A only: earnings volatility sort, with source-defined firm-level
* SD quintile construction and propagation. Other sorts and outcomes are gaps.
use "$directory/Data/Output/finaldata.dta", clear
local sorts = "sd_inc"
foreach var of varlist `sorts' {
    qui bys permno: replace `var' = . if missing(aret1y, inc, cfo, acc)
    qui bys permno `var': replace `var' = . if _n!=1
    qui xtile `var'_q = `var', nq(5)
    qui bys permno: replace `var'_q = `var'_q[_n-1] if `var'_q == .
}
count if missing(sd_inc_q)
local t7_unassigned_rows = r(N)
count if missing(sd_inc) & !missing(sd_inc_q)
local t7_propagated_rows = r(N)
egen byte _tag_permno = tag(permno)
bys permno: egen byte _q_min = min(sd_inc_q)
bys permno: egen byte _q_max = max(sd_inc_q)
count if _tag_permno & missing(_q_min)
local t7_unassigned_firms = r(N)
count if _tag_permno & !missing(_q_min, _q_max) & _q_min != _q_max
local t7_q_conflict_firms = r(N)
display as text "T7_Q_UNASSIGNED_ROWS=" %12.0f `t7_unassigned_rows' " PROPAGATED_ROWS=" %12.0f `t7_propagated_rows' " UNASSIGNED_FIRMS=" %12.0f `t7_unassigned_firms' " Q_CONFLICT_FIRMS=" %12.0f `t7_q_conflict_firms'
drop _tag_permno _q_min _q_max
tab sd_inc_q, missing
save "$directory/Data/Output/finaldata_t7.dta", replace

* Panel A only: row-level investment quintiles; no five-observation minimum.
use "$directory/Data/Output/finaldata.dta", clear
replace iva = . if missing(aret1y, inc, cfo, acc)
qui xtile iva_q = iva if iva != ., nq(5)
count if missing(iva_q)
local t8_unassigned_rows = r(N)
display as text "T8_Q_UNASSIGNED_ROWS=" %12.0f `t8_unassigned_rows' " ROW_SPECIFIC_ASSIGNMENT=1"
tab iva_q, missing
save "$directory/Data/Output/finaldata_t8.dta", replace
