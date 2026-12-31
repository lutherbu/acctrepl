version 18
clear all
set more off
set linesize 200

/* The controller supplies the approved ado search paths. */
which winsor2
which reghdfe
which esttab

log using "logs/stata_native.log", text replace
import sas using "data/reg.sas7bdat", clear
rename *, lower
isid gvkey fyear
save "data/reg.dta", replace

label variable dq "Disclosure quality"
label variable sigma_eps "EPS volatility decile"
label variable growth "Sales growth"
label variable roa "ROA"
label variable log_af "Log analyst following"
label variable log_at "Log assets"
label variable restruct "Restructuring"
label variable rcp_known "RCP observed"
label variable ma "M and A"
label variable si "Special items"
label variable sigma_ret "Return volatility"
label variable log_nseg "Log number of segments"

local ctrldq "dq, sigma_eps, log_af, log_at, restruct, ma, si, sigma_ret, log_nseg"
gen byte s_disp_main = !missing(disp, `ctrldq', growth, roa, sic2, fyear)
gen byte s_fe_main = !missing(mae, `ctrldq', growth, roa, sic2, fyear)
gen byte s_disp_timing = !missing(disp_t, `ctrldq', growth, roa, sic2, fyear)
gen byte s_fe_timing = !missing(mae_t, `ctrldq', growth, roa, sic2, fyear)
gen byte s_fe_summarymatch = !missing(mae_match, `ctrldq', growth, roa, sic2, fyear)
gen byte s_disp_pair = !missing(disp, disp_t, `ctrldq', growth, roa, sic2, fyear)
gen byte s_fe_pair = !missing(mae, mae_t, `ctrldq', growth, roa, sic2, fyear)
gen byte s_disp_pair_timing = s_disp_pair
gen byte s_fe_pair_timing = s_fe_pair

count if !missing(disp)
display "Primary DISP outcome firm-years: " r(N)
count if s_disp_main
display "Primary DISP complete-case firm-years: " r(N)
count if !missing(mae)
display "Primary individual-analyst MAE outcome firm-years: " r(N)
count if s_fe_main
display "Primary individual-analyst MAE complete-case firm-years: " r(N)
count if !missing(disp_t)
display "Timing alternative DISP outcome firm-years: " r(N)
count if s_disp_timing
display "Timing alternative DISP complete-case firm-years: " r(N)
count if !missing(mae_t)
display "Timing alternative individual-analyst MAE firm-years: " r(N)
count if s_fe_timing
display "Timing alternative individual-analyst MAE complete-case firm-years: " r(N)
count if !missing(mae_match)
display "Summary-matched individual-analyst MAE firm-years: " r(N)
count if s_fe_summarymatch
display "Summary-matched individual-analyst MAE complete-case firm-years: " r(N)
count if s_disp_pair
display "DISP common-support firm-years: " r(N)
count if s_fe_pair
display "Individual-analyst MAE common-support firm-years: " r(N)
count if s_disp_main & rcp_known
display "Primary DISP complete cases with observed RCP: " r(N)
count if s_fe_main & rcp_known
display "Primary MAE complete cases with observed RCP: " r(N)
count if s_disp_timing & rcp_known
display "Timing DISP complete cases with observed RCP: " r(N)
count if s_fe_timing & rcp_known
display "Timing MAE complete cases with observed RCP: " r(N)
count if s_fe_summarymatch & rcp_known
display "Summary-matched MAE complete cases with observed RCP: " r(N)
count if s_disp_pair & rcp_known
display "Common DISP-window complete cases with observed RCP: " r(N)
count if s_fe_pair & rcp_known
display "Common MAE-window complete cases with observed RCP: " r(N)

gen double disp_main_w = disp
winsor2 disp_main_w if s_disp_main, cuts(1 99) replace
gen double growth_disp_main_w = growth
label variable growth_disp_main_w "Sales growth"
winsor2 growth_disp_main_w if s_disp_main, cuts(1 99) replace
gen double roa_disp_main_w = roa
label variable roa_disp_main_w "ROA"
winsor2 roa_disp_main_w if s_disp_main, cuts(1 99) replace
gen double disp_main100 = 100*disp_main_w
label variable disp_main100 "DISP x 100"
reghdfe disp_main100 dq sigma_eps growth_disp_main_w roa_disp_main_w log_af log_at restruct ma si sigma_ret log_nseg if s_disp_main, absorb(sic2 fyear) vce(cluster sic2 fyear)
local s1_fit_n = e(N)
gen byte e_disp_main = e(sample)
count if s_disp_main
local s1_complete_n = r(N)
count if e_disp_main
local s1_estimate_n = r(N)
local s1_singletons = `s1_complete_n' - `s1_estimate_n'
assert `s1_estimate_n' == `s1_fit_n'
display "Primary DISP complete cases: " `s1_complete_n' "; native e(sample): " `s1_estimate_n' "; fixed-effect singleton attrition: " `s1_singletons'
count if e_disp_main & fyear<=2011
local s1_original = r(N)
count if e_disp_main & fyear>2011
local s1_added = r(N)
summarize fyear if e_disp_main & fyear>2011, meanonly
local s1_last = r(max)
assert `s1_original' + `s1_added' == `s1_estimate_n'
display "EXT_SAMPLE s1 `s1_original' `s1_added' `s1_last'"
est store m_disp_main

gen double mae_main_w = mae
winsor2 mae_main_w if s_fe_main, cuts(1 99) replace
gen double growth_fe_main_w = growth
label variable growth_fe_main_w "Sales growth"
winsor2 growth_fe_main_w if s_fe_main, cuts(1 99) replace
gen double roa_fe_main_w = roa
label variable roa_fe_main_w "ROA"
winsor2 roa_fe_main_w if s_fe_main, cuts(1 99) replace
gen double mae_main100 = 100*mae_main_w
label variable mae_main100 "Absolute forecast error x 100"
reghdfe mae_main100 dq sigma_eps growth_fe_main_w roa_fe_main_w log_af log_at restruct ma si sigma_ret log_nseg if s_fe_main, absorb(sic2 fyear) vce(cluster sic2 fyear)
local s2_fit_n = e(N)
gen byte e_fe_main = e(sample)
count if s_fe_main
local s2_complete_n = r(N)
count if e_fe_main
local s2_estimate_n = r(N)
local s2_singletons = `s2_complete_n' - `s2_estimate_n'
assert `s2_estimate_n' == `s2_fit_n'
display "Primary MAE complete cases: " `s2_complete_n' "; native e(sample): " `s2_estimate_n' "; fixed-effect singleton attrition: " `s2_singletons'
count if e_fe_main & fyear<=2011
local s2_original = r(N)
count if e_fe_main & fyear>2011
local s2_added = r(N)
summarize fyear if e_fe_main & fyear>2011, meanonly
local s2_last = r(max)
assert `s2_original' + `s2_added' == `s2_estimate_n'
display "EXT_SAMPLE s2 `s2_original' `s2_added' `s2_last'"
est store m_fe_main

esttab m_disp_main m_fe_main using "tables/table4_primary.md", mtitles("DISP" "Absolute forecast error") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_main_w growth growth_fe_main_w growth roa_disp_main_w roa roa_fe_main_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_main m_fe_main using "tables/table4_primary.rtf", mtitles("DISP" "Absolute forecast error") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_main_w growth growth_fe_main_w growth roa_disp_main_w roa roa_fe_main_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_main m_fe_main using "tables/table4_primary.csv", mtitles("DISP" "Absolute forecast error") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_main_w growth growth_fe_main_w growth roa_disp_main_w roa roa_fe_main_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_main m_fe_main using "tables/table4_primary.tex", mtitles("DISP" "Absolute forecast error") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_main_w growth growth_fe_main_w growth roa_disp_main_w roa roa_fe_main_w roa) coeflabels(growth "Sales growth" roa "ROA")
est clear

gen double disp_timing_w = disp_t
winsor2 disp_timing_w if s_disp_timing, cuts(1 99) replace
gen double growth_disp_timing_w = growth
label variable growth_disp_timing_w "Sales growth"
winsor2 growth_disp_timing_w if s_disp_timing, cuts(1 99) replace
gen double roa_disp_timing_w = roa
label variable roa_disp_timing_w "ROA"
winsor2 roa_disp_timing_w if s_disp_timing, cuts(1 99) replace
gen double disp_timing100 = 100*disp_timing_w
label variable disp_timing100 "DISP x 100"
reghdfe disp_timing100 dq sigma_eps growth_disp_timing_w roa_disp_timing_w log_af log_at restruct ma si sigma_ret log_nseg if s_disp_timing, absorb(sic2 fyear) vce(cluster sic2 fyear)
local st_disp_fit_n = e(N)
gen byte e_disp_timing = e(sample)
count if s_disp_timing
local st_disp_complete_n = r(N)
count if e_disp_timing
local st_disp_estimate_n = r(N)
local st_disp_singletons = `st_disp_complete_n' - `st_disp_estimate_n'
assert `st_disp_estimate_n' == `st_disp_fit_n'
display "Timing DISP complete cases: " `st_disp_complete_n' "; native e(sample): " `st_disp_estimate_n' "; fixed-effect singleton attrition: " `st_disp_singletons'
est store m_disp_timing

gen double mae_timing_w = mae_t
winsor2 mae_timing_w if s_fe_timing, cuts(1 99) replace
gen double growth_fe_timing_w = growth
label variable growth_fe_timing_w "Sales growth"
winsor2 growth_fe_timing_w if s_fe_timing, cuts(1 99) replace
gen double roa_fe_timing_w = roa
label variable roa_fe_timing_w "ROA"
winsor2 roa_fe_timing_w if s_fe_timing, cuts(1 99) replace
gen double mae_timing100 = 100*mae_timing_w
label variable mae_timing100 "Absolute forecast error x 100"
reghdfe mae_timing100 dq sigma_eps growth_fe_timing_w roa_fe_timing_w log_af log_at restruct ma si sigma_ret log_nseg if s_fe_timing, absorb(sic2 fyear) vce(cluster sic2 fyear)
local st_fe_fit_n = e(N)
gen byte e_fe_timing = e(sample)
count if s_fe_timing
local st_fe_complete_n = r(N)
count if e_fe_timing
local st_fe_estimate_n = r(N)
local st_fe_singletons = `st_fe_complete_n' - `st_fe_estimate_n'
assert `st_fe_estimate_n' == `st_fe_fit_n'
display "Timing MAE complete cases: " `st_fe_complete_n' "; native e(sample): " `st_fe_estimate_n' "; fixed-effect singleton attrition: " `st_fe_singletons'
est store m_fe_timing

esttab m_disp_timing m_fe_timing using "tables/table4_timing_alternative.md", mtitles("DISP (year t window)" "Absolute forecast error (year t window)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_timing_w growth growth_fe_timing_w growth roa_disp_timing_w roa roa_fe_timing_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_timing m_fe_timing using "tables/table4_timing_alternative.rtf", mtitles("DISP (year t window)" "Absolute forecast error (year t window)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_timing_w growth growth_fe_timing_w growth roa_disp_timing_w roa roa_fe_timing_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_timing m_fe_timing using "tables/table4_timing_alternative.csv", mtitles("DISP (year t window)" "Absolute forecast error (year t window)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_timing_w growth growth_fe_timing_w growth roa_disp_timing_w roa roa_fe_timing_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_timing m_fe_timing using "tables/table4_timing_alternative.tex", mtitles("DISP (year t window)" "Absolute forecast error (year t window)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_timing_w growth growth_fe_timing_w growth roa_disp_timing_w roa roa_fe_timing_w roa) coeflabels(growth "Sales growth" roa "ROA")
est clear

gen double mae_summarymatch_w = mae_match
winsor2 mae_summarymatch_w if s_fe_summarymatch, cuts(1 99) replace
gen double growth_fe_summarymatch_w = growth
label variable growth_fe_summarymatch_w "Sales growth"
winsor2 growth_fe_summarymatch_w if s_fe_summarymatch, cuts(1 99) replace
gen double roa_fe_summarymatch_w = roa
label variable roa_fe_summarymatch_w "ROA"
winsor2 roa_fe_summarymatch_w if s_fe_summarymatch, cuts(1 99) replace
gen double mae_summarymatch100 = 100*mae_summarymatch_w
label variable mae_summarymatch100 "Absolute forecast error x 100"
reghdfe mae_summarymatch100 dq sigma_eps growth_fe_summarymatch_w roa_fe_summarymatch_w log_af log_at restruct ma si sigma_ret log_nseg if s_fe_summarymatch, absorb(sic2 fyear) vce(cluster sic2 fyear)
local sm_fit_n = e(N)
gen byte e_fe_summarymatch = e(sample)
count if s_fe_summarymatch
local sm_complete_n = r(N)
count if e_fe_summarymatch
local sm_estimate_n = r(N)
local sm_singletons = `sm_complete_n' - `sm_estimate_n'
assert `sm_estimate_n' == `sm_fit_n'
display "Summary-matched MAE complete cases: " `sm_complete_n' "; native e(sample): " `sm_estimate_n' "; fixed-effect singleton attrition: " `sm_singletons'
est store m_fe_summarymatch
esttab m_fe_summarymatch using "tables/summary_match_sensitivity.md", mtitles("Absolute forecast error (summary-matched months)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label
esttab m_fe_summarymatch using "tables/summary_match_sensitivity.rtf", mtitles("Absolute forecast error (summary-matched months)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label
esttab m_fe_summarymatch using "tables/summary_match_sensitivity.csv", mtitles("Absolute forecast error (summary-matched months)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label
esttab m_fe_summarymatch using "tables/summary_match_sensitivity.tex", mtitles("Absolute forecast error (summary-matched months)") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label
est clear

gen double disp_pair_primary_w = disp
winsor2 disp_pair_primary_w if s_disp_pair, cuts(1 99) replace
gen double disp_pair_timing_w = disp_t
winsor2 disp_pair_timing_w if s_disp_pair, cuts(1 99) replace
gen double growth_disp_pair_w = growth
label variable growth_disp_pair_w "Sales growth"
winsor2 growth_disp_pair_w if s_disp_pair, cuts(1 99) replace
gen double roa_disp_pair_w = roa
label variable roa_disp_pair_w "ROA"
winsor2 roa_disp_pair_w if s_disp_pair, cuts(1 99) replace
gen double disp_pair_primary100 = 100*disp_pair_primary_w
gen double disp_pair_timing100 = 100*disp_pair_timing_w
label variable disp_pair_primary100 "DISP primary x 100"
label variable disp_pair_timing100 "DISP year t x 100"
reghdfe disp_pair_primary100 dq sigma_eps growth_disp_pair_w roa_disp_pair_w log_af log_at restruct ma si sigma_ret log_nseg if s_disp_pair, absorb(sic2 fyear) vce(cluster sic2 fyear)
local sc_disp_primary_fit_n = e(N)
gen byte e_disp_pair = e(sample)
count if s_disp_pair
local sc_disp_complete_n = r(N)
count if e_disp_pair
local sc_disp_primary_estimate_n = r(N)
local sc_disp_primary_singletons = `sc_disp_complete_n' - `sc_disp_primary_estimate_n'
assert `sc_disp_primary_estimate_n' == `sc_disp_primary_fit_n'
display "Common-support DISP primary complete cases: " `sc_disp_complete_n' "; native e(sample): " `sc_disp_primary_estimate_n' "; fixed-effect singleton attrition: " `sc_disp_primary_singletons'
est store m_disp_pair_primary
reghdfe disp_pair_timing100 dq sigma_eps growth_disp_pair_w roa_disp_pair_w log_af log_at restruct ma si sigma_ret log_nseg if s_disp_pair, absorb(sic2 fyear) vce(cluster sic2 fyear)
local sc_disp_timing_fit_n = e(N)
gen byte e_disp_pair_timing = e(sample)
count if e_disp_pair_timing
local sc_disp_timing_estimate_n = r(N)
local sc_disp_timing_singletons = `sc_disp_complete_n' - `sc_disp_timing_estimate_n'
assert `sc_disp_timing_estimate_n' == `sc_disp_timing_fit_n'
display "Common-support DISP timing complete cases: " `sc_disp_complete_n' "; native e(sample): " `sc_disp_timing_estimate_n' "; fixed-effect singleton attrition: " `sc_disp_timing_singletons'
est store m_disp_pair_timing

gen double mae_pair_primary_w = mae
winsor2 mae_pair_primary_w if s_fe_pair, cuts(1 99) replace
gen double mae_pair_timing_w = mae_t
winsor2 mae_pair_timing_w if s_fe_pair, cuts(1 99) replace
gen double growth_fe_pair_w = growth
label variable growth_fe_pair_w "Sales growth"
winsor2 growth_fe_pair_w if s_fe_pair, cuts(1 99) replace
gen double roa_fe_pair_w = roa
label variable roa_fe_pair_w "ROA"
winsor2 roa_fe_pair_w if s_fe_pair, cuts(1 99) replace
gen double mae_pair_primary100 = 100*mae_pair_primary_w
gen double mae_pair_timing100 = 100*mae_pair_timing_w
label variable mae_pair_primary100 "Absolute forecast error primary x 100"
label variable mae_pair_timing100 "Absolute forecast error year t x 100"
reghdfe mae_pair_primary100 dq sigma_eps growth_fe_pair_w roa_fe_pair_w log_af log_at restruct ma si sigma_ret log_nseg if s_fe_pair, absorb(sic2 fyear) vce(cluster sic2 fyear)
local sc_fe_primary_fit_n = e(N)
gen byte e_fe_pair = e(sample)
count if s_fe_pair
local sc_fe_complete_n = r(N)
count if e_fe_pair
local sc_fe_primary_estimate_n = r(N)
local sc_fe_primary_singletons = `sc_fe_complete_n' - `sc_fe_primary_estimate_n'
assert `sc_fe_primary_estimate_n' == `sc_fe_primary_fit_n'
display "Common-support MAE primary complete cases: " `sc_fe_complete_n' "; native e(sample): " `sc_fe_primary_estimate_n' "; fixed-effect singleton attrition: " `sc_fe_primary_singletons'
est store m_fe_pair_primary
reghdfe mae_pair_timing100 dq sigma_eps growth_fe_pair_w roa_fe_pair_w log_af log_at restruct ma si sigma_ret log_nseg if s_fe_pair, absorb(sic2 fyear) vce(cluster sic2 fyear)
local sc_fe_timing_fit_n = e(N)
gen byte e_fe_pair_timing = e(sample)
count if e_fe_pair_timing
local sc_fe_timing_estimate_n = r(N)
local sc_fe_timing_singletons = `sc_fe_complete_n' - `sc_fe_timing_estimate_n'
assert `sc_fe_timing_estimate_n' == `sc_fe_timing_fit_n'
display "Common-support MAE timing complete cases: " `sc_fe_complete_n' "; native e(sample): " `sc_fe_timing_estimate_n' "; fixed-effect singleton attrition: " `sc_fe_timing_singletons'
est store m_fe_pair_timing
count if e_disp_pair != e_disp_pair_timing
display "DISP paired-window estimation-membership differences: " r(N)
count if e_fe_pair != e_fe_pair_timing
display "MAE paired-window estimation-membership differences: " r(N)

esttab m_disp_pair_primary m_disp_pair_timing m_fe_pair_primary m_fe_pair_timing using "tables/timing_common_support.md", mtitles("DISP primary" "DISP year t" "Absolute forecast error primary" "Absolute forecast error year t") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_pair_w growth growth_fe_pair_w growth roa_disp_pair_w roa roa_fe_pair_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_pair_primary m_disp_pair_timing m_fe_pair_primary m_fe_pair_timing using "tables/timing_common_support.rtf", mtitles("DISP primary" "DISP year t" "Absolute forecast error primary" "Absolute forecast error year t") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_pair_w growth growth_fe_pair_w growth roa_disp_pair_w roa roa_fe_pair_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_pair_primary m_disp_pair_timing m_fe_pair_primary m_fe_pair_timing using "tables/timing_common_support.csv", mtitles("DISP primary" "DISP year t" "Absolute forecast error primary" "Absolute forecast error year t") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_pair_w growth growth_fe_pair_w growth roa_disp_pair_w roa roa_fe_pair_w roa) coeflabels(growth "Sales growth" roa "ROA")
esttab m_disp_pair_primary m_disp_pair_timing m_fe_pair_primary m_fe_pair_timing using "tables/timing_common_support.tex", mtitles("DISP primary" "DISP year t" "Absolute forecast error primary" "Absolute forecast error year t") cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label rename(growth_disp_pair_w growth growth_fe_pair_w growth roa_disp_pair_w roa roa_fe_pair_w roa) coeflabels(growth "Sales growth" roa "ROA")
est clear

estpost tabstat disp_main100 dq sigma_eps growth_disp_main_w roa_disp_main_w log_af log_at restruct ma si sigma_ret log_nseg if e_disp_main, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_disp_primary.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_primary.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_primary.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_primary.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear
estpost tabstat mae_main100 dq sigma_eps growth_fe_main_w roa_fe_main_w log_af log_at restruct ma si sigma_ret log_nseg if e_fe_main, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_fe_primary.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_primary.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_primary.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_primary.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear
estpost tabstat disp_timing100 dq sigma_eps growth_disp_timing_w roa_disp_timing_w log_af log_at restruct ma si sigma_ret log_nseg if e_disp_timing, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_disp_timing.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_timing.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_timing.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_timing.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear
estpost tabstat mae_timing100 dq sigma_eps growth_fe_timing_w roa_fe_timing_w log_af log_at restruct ma si sigma_ret log_nseg if e_fe_timing, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_fe_timing.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_timing.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_timing.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_timing.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear
estpost tabstat mae_summarymatch100 dq sigma_eps growth_fe_summarymatch_w roa_fe_summarymatch_w log_af log_at restruct ma si sigma_ret log_nseg if e_fe_summarymatch, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_fe_summarymatch.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_summarymatch.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_summarymatch.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_summarymatch.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear

estpost tabstat disp_pair_primary100 disp_pair_timing100 dq sigma_eps growth_disp_pair_w roa_disp_pair_w log_af log_at restruct ma si sigma_ret log_nseg if e_disp_pair, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_disp_common.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_common.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_common.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_disp_common.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear
estpost tabstat mae_pair_primary100 mae_pair_timing100 dq sigma_eps growth_fe_pair_w roa_fe_pair_w log_af log_at restruct ma si sigma_ret log_nseg if e_fe_pair, stat(n mean sd p25 p50 p75) c(s)
esttab using "tables/descriptive_fe_common.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_common.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_common.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
esttab using "tables/descriptive_fe_common.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label replace
est clear

preserve
import sas using "data/agreement_summary.sas7bdat", clear
foreach field in count_match mean_match sd_match all_match snapshots_with_detail_actual {
    gen double pct_`field' = 100*`field'/snapshots
}
gen double pct_actual_disagree = 100*actual_disagreement_snapshots/snapshots
export delimited using "tables/forecast_agreement_summary.csv", replace
restore
preserve
import sas using "data/agreement_gap.sas7bdat", clear
foreach field in count_match mean_match sd_match all_match snapshots_with_detail_actual {
    gen double pct_`field' = 100*`field'/snapshots
}
gen double pct_actual_disagree = 100*actual_disagreement_snapshots/snapshots
export delimited using "tables/forecast_agreement_by_horizon_month.csv", replace
restore
preserve
import sas using "data/dq_availability.sas7bdat", clear
export delimited using "tables/dq_group_availability_by_year.csv", replace
restore
preserve
import sas using "data/restruct_audit.sas7bdat", clear
export delimited using "tables/restructuring_input_audit_by_year.csv", replace
restore
preserve
import sas using "data/support.sas7bdat", clear
export delimited using "tables/outcome_support_summary.csv", replace
restore
preserve
import sas using "data/summary_actual_audit.sas7bdat", clear
gen double pct_post_actual_rows = 100*post_actual_rows/source_summary_rows
gen double pct_known_actual_date_rows = 100*known_actual_date_rows/source_summary_rows
gen double pct_usd_actual_rows = 100*usd_actual_rows/source_summary_rows
export delimited using "tables/summary_actual_timing_audit.csv", replace
restore
preserve
import sas using "data/summary_actual_selection.sas7bdat", clear
export delimited using "tables/summary_actual_selection_by_gap.csv", replace
restore
preserve
import sas using "data/detail_basis_audit.sas7bdat", clear
foreach field in ticker_rows analyst_value_rows primary_basis_rows diluted_basis_rows missing_pdf_rows primary_usd_rows primary_usd_not_c_flag_rows primary_usd_c_flag_rows nonprimary_rows {
    gen double pct_`field' = 100*`field'/source_detail_rows
}
export delimited using "tables/detail_basis_source_audit.csv", replace
restore
preserve
import sas using "data/currency_source_audit.sas7bdat", clear
export delimited using "tables/currency_source_audit.csv", replace
restore
preserve
import sas using "data/currency_rate_audit.sas7bdat", clear
export delimited using "tables/currency_rate_audit.csv", replace
restore
preserve
import sas using "data/currency_panel_year.sas7bdat", clear
export delimited using "tables/currency_panel_by_year.csv", replace
restore

/* Report exact native e(sample) support by year and currency. */
preserve
gen byte account_switch = account_currency_switch_n>0
gen byte eps_switch = eps_currency_switch_n>0
gen byte price_mismatch = price_currency_mismatch
gen byte price_unverified = price_value_ok!=1
gen byte no_eps_price = sigma_eps_basis==0
gen byte usd_eps_conversion = sigma_eps_basis==2
gen byte growth_fx = growth_currency_fx_n>0
gen byte growth_unavailable = growth_currency_unavail_n>0
reshape long e_ s_, i(gvkey fyear) j(fit) string
rename e_ native_esample
rename s_ complete_case
gen byte firmyear_row = 1
gen byte cc_account_switch = account_switch*complete_case
gen byte es_account_switch = account_switch*native_esample
gen byte cc_eps_switch = eps_switch*complete_case
gen byte es_eps_switch = eps_switch*native_esample
gen byte cc_price_mismatch = price_mismatch*complete_case
gen byte es_price_mismatch = price_mismatch*native_esample
gen byte cc_price_unverified = price_unverified*complete_case
gen byte es_price_unverified = price_unverified*native_esample
gen byte cc_no_eps_price = no_eps_price*complete_case
gen byte es_no_eps_price = no_eps_price*native_esample
gen byte cc_usd_eps_conversion = usd_eps_conversion*complete_case
gen byte es_usd_eps_conversion = usd_eps_conversion*native_esample
gen byte cc_growth_fx = growth_fx*complete_case
gen byte es_growth_fx = growth_fx*native_esample
gen double cc_growth_fx_pairs = growth_currency_fx_n*complete_case
gen double es_growth_fx_pairs = growth_currency_fx_n*native_esample
gen double cc_currency_switches = account_currency_switch_n*complete_case
gen double es_currency_switches = account_currency_switch_n*native_esample
gen double cc_eps_price_mismatches = eps_price_mismatch_n*complete_case
gen double es_eps_price_mismatches = eps_price_mismatch_n*native_esample
collapse (sum) complete_case native_esample firmyears=firmyear_row ///
    cc_account_switch_rows=cc_account_switch es_account_switch_rows=es_account_switch ///
    cc_eps_switch_rows=cc_eps_switch es_eps_switch_rows=es_eps_switch ///
    cc_price_mismatch_rows=cc_price_mismatch es_price_mismatch_rows=es_price_mismatch ///
    cc_price_unverified_rows=cc_price_unverified es_price_unverified_rows=es_price_unverified ///
    cc_no_eps_price_rows=cc_no_eps_price es_no_eps_price_rows=es_no_eps_price ///
    cc_usd_eps_conversion_rows=cc_usd_eps_conversion es_usd_eps_conversion_rows=es_usd_eps_conversion ///
    cc_growth_fx_rows=cc_growth_fx es_growth_fx_rows=es_growth_fx ///
    cc_growth_fx_pairs es_growth_fx_pairs cc_currency_switches es_currency_switches ///
    cc_eps_price_mismatches es_eps_price_mismatches, by(fit fyear curcd price_curcd)
export delimited using "tables/currency_fit_by_currency.csv", replace
restore
preserve
gen byte account_switch = account_currency_switch_n>0
gen byte eps_switch = eps_currency_switch_n>0
gen byte price_mismatch = price_currency_mismatch
gen byte price_unverified = price_value_ok!=1
gen byte no_eps_price = sigma_eps_basis==0
gen byte usd_eps_conversion = sigma_eps_basis==2
gen byte growth_fx = growth_currency_fx_n>0
gen byte growth_unavailable = growth_currency_unavail_n>0
reshape long e_ s_, i(gvkey fyear) j(fit) string
rename e_ native_esample
rename s_ complete_case
gen byte firmyear_row = 1
gen byte cc_account_switch = account_switch*complete_case
gen byte es_account_switch = account_switch*native_esample
gen byte cc_eps_switch = eps_switch*complete_case
gen byte es_eps_switch = eps_switch*native_esample
gen byte cc_price_mismatch = price_mismatch*complete_case
gen byte es_price_mismatch = price_mismatch*native_esample
gen byte cc_price_unverified = price_unverified*complete_case
gen byte es_price_unverified = price_unverified*native_esample
gen byte cc_no_eps_price = no_eps_price*complete_case
gen byte es_no_eps_price = no_eps_price*native_esample
gen byte cc_usd_eps_conversion = usd_eps_conversion*complete_case
gen byte es_usd_eps_conversion = usd_eps_conversion*native_esample
gen byte cc_growth_fx = growth_fx*complete_case
gen byte es_growth_fx = growth_fx*native_esample
gen double cc_growth_fx_pairs = growth_currency_fx_n*complete_case
gen double es_growth_fx_pairs = growth_currency_fx_n*native_esample
gen double cc_currency_switches = account_currency_switch_n*complete_case
gen double es_currency_switches = account_currency_switch_n*native_esample
gen double cc_eps_price_mismatches = eps_price_mismatch_n*complete_case
gen double es_eps_price_mismatches = eps_price_mismatch_n*native_esample
collapse (sum) complete_case native_esample firmyears=firmyear_row ///
    cc_account_switch_rows=cc_account_switch es_account_switch_rows=es_account_switch ///
    cc_eps_switch_rows=cc_eps_switch es_eps_switch_rows=es_eps_switch ///
    cc_price_mismatch_rows=cc_price_mismatch es_price_mismatch_rows=es_price_mismatch ///
    cc_price_unverified_rows=cc_price_unverified es_price_unverified_rows=es_price_unverified ///
    cc_no_eps_price_rows=cc_no_eps_price es_no_eps_price_rows=es_no_eps_price ///
    cc_usd_eps_conversion_rows=cc_usd_eps_conversion es_usd_eps_conversion_rows=es_usd_eps_conversion ///
    cc_growth_fx_rows=cc_growth_fx es_growth_fx_rows=es_growth_fx ///
    cc_growth_fx_pairs es_growth_fx_pairs cc_currency_switches es_currency_switches ///
    cc_eps_price_mismatches es_eps_price_mismatches, by(fit fyear)
export delimited using "tables/currency_fit_by_year.csv", replace
restore

display "Common-support sample sizes are in timing_common_support.csv and the log above."
log close
