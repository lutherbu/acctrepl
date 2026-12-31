set more off
set type double
global directory "."
use "$directory/Data/Output/finaldata_t7.dta", clear
xtset permno fyear
capture noisily xtreg inc c.aret1y##i.d i.fyear if sd_inc_q == 2, fe cluster(permno)
local model_rc = _rc
if `model_rc' != 0 {
    display as error "TARGET T7_Q2 MODEL_FAILED RC=" `model_rc'
    exit 9
}
local n_obs = e(N)
local n_clusters = e(N_clust)
capture noisily test 1.d#c.aret1y
local test_rc = _rc
if `test_rc' != 0 {
    display as error "TARGET T7_Q2 INTERACTION_TEST_FAILED RC=" `test_rc'
    exit 9
}
local beta = _b[1.d#c.aret1y]
local se = _se[1.d#c.aret1y]
local p = r(p)
if missing(`beta') | missing(`se') | `se' <= 0 | missing(`p') {
    display as error "TARGET T7_Q2 INTERACTION_UNESTIMABLE"
    exit 498
}
display as text "TARGET T7_Q2 N=" %12.0f `n_obs' " CLUSTERS=" %12.0f `n_clusters' " B=" %21.15e `beta' " SE=" %21.15e `se' " T=" %21.15e (`beta'/`se') " P=" %21.15e `p'
quietly count if e(sample) & fyear <= 2014
local n_original = r(N)
quietly count if e(sample) & fyear > 2014 & fyear <= 2019
local n_added = r(N)
quietly summarize fyear if e(sample), meanonly
local last = r(max)
display as text "EXT_SAMPLE s4 `n_original' `n_added' `last'"
local t_stat = `beta'/`se'
local beta_text = strtrim(string(`beta', "%21.15e"))
local se_text = strtrim(string(`se', "%21.15e"))
local t_text = strtrim(string(`t_stat', "%21.15e"))
local p_text = strtrim(string(`p', "%21.15e"))
file open ext using "$directory/Results/Compustat/Tables/extension_s4_t7_q2.csv", write text replace
file write ext "key,count_unit,original_n,added_n,last_added,N,clusters,beta,se,t,p" _n
file write ext "s4,firm-year,`n_original',`n_added',`last',`n_obs',`n_clusters',`beta_text',`se_text',`t_text',`p_text'" _n
file close ext
estimates store t7_q2
estimates save "$directory/Results/Compustat/Estimates/t7_q2.ster", replace
