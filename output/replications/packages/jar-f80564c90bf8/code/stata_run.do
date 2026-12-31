version 18
set more off
capture log close
log using "logs/stata.log", text replace


* TABLE4_CELL_BEGIN
version 18
set more off

* Verify the installed community commands used for estimation and export.
which reghdfe
which ftools
which esttab
which estpost
which estout
use "data/reg.dta", clear
isid gvkey year
encode gvkey, gen(gvkey_id)
est clear
reghdfe crank_all i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store m_all
display "Actual e(sample): CRANK_ALL"
count if e(sample)
quietly count if e(sample) & year <= 1996
local original = r(N)
quietly count if e(sample) & year > 1996
local added = r(N)
quietly summarize year if e(sample), meanonly
local last = r(max)
display "EXT_SAMPLE s1 `original' `added' `last'"
display "CRANK_ALL e(sample) rows with at least one quarterly ownership ratio > 1"
count if e(sample) & instq_gt1_n>0
display "CRANK_ALL e(sample) rows with raw numerator-basis ratio > 1"
count if e(sample) & instq_raw_gt1_n>0
display "CRANK_ALL e(sample) rows with adjusted ratio > 1"
count if e(sample) & instq_adj_gt1_n>0
display "CRANK_ALL e(sample) rows where raw > 1 but aligned ratio <= 1"
count if e(sample) & instq_raw_gt1_adj_le1_n>0
display "CRANK_ALL e(sample) rows where raw <= 1 but aligned ratio > 1"
count if e(sample) & instq_raw_le1_adj_gt1_n>0
display "CRANK_ALL e(sample) quarterly ownership ratios > 1"
summarize instq_gt1_n if e(sample)
display "CRANK_ALL e(sample) annual mean ownership > 1"
count if e(sample) & instown>1
display "CRANK_ALL e(sample) USD cross-year control currency pairs"
count if e(sample) & curcd_t=="USD" & curcd_p=="USD"
display "CRANK_ALL e(sample) currency switches"
count if e(sample) & curcd_t!=curcd_p
display "CRANK_ALL e(sample) windows with single-quarter skewness currency exclusions"
count if e(sample) & n_singleq_currency_out>0
display "CRANK_ALL e(sample) Penman-Zhang target/lag currency mismatches"
count if e(sample) & pz_cur_mismatch==1
display "CRANK_ALL e(sample) R&D history currency mismatches"
count if e(sample) & ncurbad>0
display "CRANK_ALL e(sample) stable incorporation-state rows"
count if e(sample) & stable_state==1
reghdfe crank_accr i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store m_accr
display "Actual e(sample): CRANK_ACCR"
count if e(sample)
quietly count if e(sample) & year <= 1996
local original = r(N)
quietly count if e(sample) & year > 1996
local added = r(N)
quietly summarize year if e(sample), meanonly
local last = r(max)
display "EXT_SAMPLE s2 `original' `added' `last'"
reghdfe crank_skew i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store m_skew
display "Actual e(sample): CRANK_SKEW"
count if e(sample)
quietly count if e(sample) & year <= 1996
local original = r(N)
quietly count if e(sample) & year > 1996
local added = r(N)
quietly summarize year if e(sample), meanonly
local last = r(max)
display "EXT_SAMPLE s3 `original' `added' `last'"
reghdfe crank_pz i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store m_pz
display "Actual e(sample): CRANK_PZ"
count if e(sample)
quietly count if e(sample) & year <= 1996
local original = r(N)
quietly count if e(sample) & year > 1996
local added = r(N)
quietly summarize year if e(sample), meanonly
local last = r(max)
display "EXT_SAMPLE s4 `original' `added' `last'"
esttab m_all m_accr m_skew m_pz using "tables/table4_reconstruction.md", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("SIC/year FE; firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab m_all m_accr m_skew m_pz using "tables/table4_reconstruction.rtf", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("SIC/year FE; firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab m_all m_accr m_skew m_pz using "tables/table4_reconstruction.csv", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("SIC/year FE; firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab m_all m_accr m_skew m_pz using "tables/table4_reconstruction.tex", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("SIC/year FE; firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
est clear
* TABLE4_CELL_END

* DESCRIPTIVE_CELL_BEGIN
version 18
set more off
use "data/reg.dta", clear
encode gvkey, gen(gvkey_id)
reghdfe crank_all i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
display "Actual e(sample): descriptive CRANK_ALL model"
count if e(sample)
estpost tabstat crank_all crank_accr crank_skew crank_pz del hedf93 lnmve lev btm growth litig instown if e(sample), stat(N mean sd p25 p50 p75) c(s)
esttab using "tables/table4_descriptive.md", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/table4_descriptive.rtf", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/table4_descriptive.csv", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/table4_descriptive.tex", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
est clear
* DESCRIPTIVE_CELL_END

* SUPPORTING_STABLE_STATE_BEGIN
version 18
set more off
use "data/reg.dta", clear
isid gvkey year
encode gvkey, gen(gvkey_id)
est clear
reghdfe crank_all i.del##i.hedf93##i.post lnmve lev btm growth litig instown if stable_state==1, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_stable_all
display "Stable-state support e(sample): CRANK_ALL"
count if e(sample)
reghdfe crank_accr i.del##i.hedf93##i.post lnmve lev btm growth litig instown if stable_state==1, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_stable_accr
display "Stable-state support e(sample): CRANK_ACCR"
count if e(sample)
reghdfe crank_skew i.del##i.hedf93##i.post lnmve lev btm growth litig instown if stable_state==1, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_stable_skew
display "Stable-state support e(sample): CRANK_SKEW"
count if e(sample)
reghdfe crank_pz i.del##i.hedf93##i.post lnmve lev btm growth litig instown if stable_state==1, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_stable_pz
display "Stable-state support e(sample): CRANK_PZ"
count if e(sample)
esttab s_stable_all s_stable_accr s_stable_skew s_stable_pz using "tables/support_stable_state.md", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("Stable incorporation-state sample" "SIC/year FE" "Firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab s_stable_all s_stable_accr s_stable_skew s_stable_pz using "tables/support_stable_state.rtf", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("Stable incorporation-state sample" "SIC/year FE" "Firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab s_stable_all s_stable_accr s_stable_skew s_stable_pz using "tables/support_stable_state.csv", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("Stable incorporation-state sample" "SIC/year FE" "Firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab s_stable_all s_stable_accr s_stable_skew s_stable_pz using "tables/support_stable_state.tex", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("CRANK_ALL" "CRANK_ACCR" "CRANK_SKEW" "CRANK_PZ") addnotes("Stable incorporation-state sample" "SIC/year FE" "Firm/year clustered SEs" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
estpost tabstat crank_all crank_accr crank_skew crank_pz del hedf93 lnmve lev btm growth litig instown if e(sample), stat(N mean sd p25 p50 p75) c(s)
esttab using "tables/support_stable_state_descriptive.md", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/support_stable_state_descriptive.rtf", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/support_stable_state_descriptive.csv", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/support_stable_state_descriptive.tex", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
est clear
* SUPPORTING_STABLE_STATE_END

* SUPPORTING_LITERAL_OANCFY_BEGIN
version 18
set more off
use "data/reg_lit.dta", clear
isid gvkey year
encode gvkey, gen(gvkey_id)
est clear
reghdfe crank_skew_common i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_lit_skew_common
display "Literal-OANCFY support e(sample): single-quarter C_SKEW comparison"
count if e(sample)
reghdfe crank_skew_literal i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_lit_skew_ytd
display "Literal-OANCFY support e(sample): literal C_SKEW"
count if e(sample)
reghdfe crank_all_common i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_lit_all_common
display "Literal-OANCFY support e(sample): single-quarter composite comparison"
count if e(sample)
reghdfe crank_all_literal i.del##i.hedf93##i.post lnmve lev btm growth litig instown, absorb(sic2 year) vce(cluster gvkey_id year)
est store s_lit_all_ytd
display "Literal-OANCFY support e(sample): literal composite"
count if e(sample)
esttab s_lit_skew_common s_lit_skew_ytd s_lit_all_common s_lit_all_ytd using "tables/support_literal_oancfy.md", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("SKEW single-quarter" "SKEW literal YTD" "ALL single-quarter" "ALL literal YTD") addnotes("Literal OANCFY; common complete-case sample" "Other controls; fixed effects; clustering held fixed" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab s_lit_skew_common s_lit_skew_ytd s_lit_all_common s_lit_all_ytd using "tables/support_literal_oancfy.rtf", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("SKEW single-quarter" "SKEW literal YTD" "ALL single-quarter" "ALL literal YTD") addnotes("Literal OANCFY; common complete-case sample" "Other controls; fixed effects; clustering held fixed" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab s_lit_skew_common s_lit_skew_ytd s_lit_all_common s_lit_all_ytd using "tables/support_literal_oancfy.csv", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("SKEW single-quarter" "SKEW literal YTD" "ALL single-quarter" "ALL literal YTD") addnotes("Literal OANCFY; common complete-case sample" "Other controls; fixed effects; clustering held fixed" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
esttab s_lit_skew_common s_lit_skew_ytd s_lit_all_common s_lit_all_ytd using "tables/support_literal_oancfy.tex", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) keep(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) order(1.del 1.hedf93 1.del#1.hedf93 1.del#1.post 1.hedf93#1.post 1.del#1.hedf93#1.post lnmve lev btm growth litig instown _cons) coeflabels(1.del "DEL" 1.hedf93 "HEDF93" 1.del#1.hedf93 "DEL x HEDF93" 1.del#1.post "DEL x POST" 1.hedf93#1.post "HEDF93 x POST" 1.del#1.hedf93#1.post "DEL x HEDF93 x POST" lnmve "LNMVE" lev "LEV" btm "BTM" growth "GROWTH" litig "LITIG" instown "INSTOWN" _cons "Intercept") stats(N r2 r2_a, fmt(0 3 3) labels("Observations" "R-squared" "Adjusted R-squared")) mtitles("SKEW single-quarter" "SKEW literal YTD" "ALL single-quarter" "ALL literal YTD") addnotes("Literal OANCFY; common complete-case sample" "Other controls; fixed effects; clustering held fixed" "Two-tailed p-values" "POST omitted under year FE" "Some two-way cluster VCVs use the" "Cameron-Gelbach-Miller non-PSD adjustment" "Some omnibus F statistics are unavailable") replace label
label variable crank_all_common "Composite (single Q)"
label variable crank_all_literal "Composite (literal OANCFY)"
label variable crank_skew_common "C_SKEW (single Q)"
label variable crank_skew_literal "C_SKEW (literal OANCFY)"
label variable del "Delaware incorporation"
label variable hedf93 "1993 estimated default frequency"
label variable lnmve "Log beginning-year market value of equity"
label variable lev "Beginning-year liabilities to assets"
label variable btm "Beginning-year book-to-market"
label variable growth "Annual asset growth"
label variable litig "High litigation-risk industry"
label variable instown "Four-quarter prior-year institutional ownership"
estpost tabstat crank_all_common crank_all_literal crank_skew_common crank_skew_literal del hedf93 lnmve lev btm growth litig instown if e(sample), stat(N mean sd p25 p50 p75) c(s)
esttab using "tables/support_literal_oancfy_descriptive.md", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/support_literal_oancfy_descriptive.rtf", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/support_literal_oancfy_descriptive.csv", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/support_literal_oancfy_descriptive.tex", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
est clear
* SUPPORTING_LITERAL_OANCFY_END

log close
