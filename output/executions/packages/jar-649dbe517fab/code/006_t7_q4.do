set more off
set type double
global directory "."
use "$directory/Data/Output/finaldata_t7.dta", clear
xtset permno fyear
capture noisily xtreg inc c.aret1y##i.d i.fyear if sd_inc_q == 4, fe cluster(permno)
local model_rc = _rc
if `model_rc' != 0 {
    display as error "TARGET T7_Q4 MODEL_FAILED RC=" `model_rc'
    exit 9
}
local n_obs = e(N)
local n_clusters = e(N_clust)
capture noisily test 1.d#c.aret1y
local test_rc = _rc
if `test_rc' != 0 {
    display as error "TARGET T7_Q4 INTERACTION_TEST_FAILED RC=" `test_rc'
    exit 9
}
local beta = _b[1.d#c.aret1y]
local se = _se[1.d#c.aret1y]
local p = r(p)
if missing(`beta') | missing(`se') | `se' <= 0 | missing(`p') {
    display as error "TARGET T7_Q4 INTERACTION_UNESTIMABLE"
    exit 498
}
display as text "TARGET T7_Q4 N=" %12.0f `n_obs' " CLUSTERS=" %12.0f `n_clusters' " B=" %21.15e `beta' " SE=" %21.15e `se' " T=" %21.15e (`beta'/`se') " P=" %21.15e `p'
estimates store t7_q4
estimates save "$directory/Results/Compustat/Estimates/t7_q4.ster", replace
