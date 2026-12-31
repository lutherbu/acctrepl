version 18
set more off
capture log close
log using "logs/stata_run.log", text replace

import delimited using "data/panelA.csv", clear varnames(1) stringcols(3)
generate byte panel = 1
save "data/panelA.dta", replace

import delimited using "data/panelB.csv", clear varnames(1) stringcols(3)
generate byte panel = 2
append using "data/panelA.dta"
encode country, generate(country_id)
label variable dcomp "Change in COMP-US"
label variable xown "US-OWN"
label variable xsize "Size"
label variable xbm "BM"
label variable xroa "ROA"
label variable xretvol "RETVOL"
label variable xadr "ADR"
label variable age "AGE"
label variable xch "CH"
label variable dusown "Change in US-OWN"
label variable dsize "Change in Size"
label variable dbm "Change in BM"
label variable droa "Change in ROA"
label variable dretvol "Change in RETVOL"
label variable dadr "Change in ADR"
label variable dch "Change in CH"
save "data/reg.dta", replace

estimates clear
preserve
keep if panel == 1
foreach v in dcomp xown xsize xbm xroa xretvol age xch {
    quietly count if !missing(`v')
    if r(N) > 0 {
        quietly _pctile `v', p(1 99)
        local lo = r(r1)
        local hi = r(r2)
        replace `v' = `lo' if `v' < `lo' & !missing(`v')
        replace `v' = `hi' if `v' > `hi' & !missing(`v')
    }
}
regress dcomp xown xsize xbm xroa xretvol xadr age xch ///
    i.yr i.sic1 i.country_id, vce(cluster code)
estimates store tbl3_levels
quietly count if e(sample) & yr <= 2009
local original = r(N)
quietly count if e(sample) & yr > 2009
local added = r(N)
quietly summarize yr if e(sample)
local last = r(max)
display "EXT_SAMPLE s1 `original' `added' `last'"
display "e(sample) descriptive statistics: Table 3 Panel A"
summarize dcomp xown xsize xbm xroa xretvol xadr age xch if e(sample)
display "Panel A e(sample): target windows with dated GBP conversion"
count if e(sample) & target_fx_t > 0
display "Panel A e(sample): next target windows with dated GBP conversion"
count if e(sample) & target_fx_t1 > 0
display "Panel A e(sample): peer windows with any dated GBP conversion"
count if e(sample) & (peer_fx_t > 0 | peer_fx_t1 > 0)
estpost summarize dcomp xown xsize xbm xroa xretvol xadr age xch if e(sample)
esttab using "tables/table3_panel_a_descriptives.md", replace md ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel A: e(sample) descriptives")
esttab using "tables/table3_panel_a_descriptives.rtf", replace rtf ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel A: e(sample) descriptives")
esttab using "tables/table3_panel_a_descriptives.csv", replace csv ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel A: e(sample) descriptives")
esttab using "tables/table3_panel_a_descriptives.tex", replace tex ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel A: e(sample) descriptives")
restore

preserve
keep if panel == 2
foreach v in dcomp dusown dsize dbm droa dretvol dch {
    quietly count if !missing(`v')
    if r(N) > 0 {
        quietly _pctile `v', p(1 99)
        local lo = r(r1)
        local hi = r(r2)
        replace `v' = `lo' if `v' < `lo' & !missing(`v')
        replace `v' = `hi' if `v' > `hi' & !missing(`v')
    }
}
regress dcomp dusown dsize dbm droa dretvol dadr dch ///
    i.yr i.sic1 i.country_id, vce(cluster code)
estimates store tbl3_changes
quietly count if e(sample) & yr <= 2009
local original = r(N)
quietly count if e(sample) & yr > 2009
local added = r(N)
quietly summarize yr if e(sample)
local last = r(max)
display "EXT_SAMPLE s2 `original' `added' `last'"
display "e(sample) descriptive statistics: Table 3 Panel B"
summarize dcomp dusown dsize dbm droa dretvol dadr dch if e(sample)
display "Panel B e(sample): target t windows with dated GBP conversion"
count if e(sample) & target_fx_t > 0
display "Panel B e(sample): target t+1 windows with dated GBP conversion"
count if e(sample) & target_fx_t1 > 0
display "Panel B e(sample): target t-1 windows with dated GBP conversion"
count if e(sample) & target_fx_l > 0
display "Panel B e(sample): peer windows with any dated GBP conversion"
count if e(sample) & (peer_fx_t > 0 | peer_fx_t1 > 0 | peer_fx_l > 0)
estpost summarize dcomp dusown dsize dbm droa dretvol dadr dch if e(sample)
esttab using "tables/table3_panel_b_descriptives.md", replace md ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel B: e(sample) descriptives")
esttab using "tables/table3_panel_b_descriptives.rtf", replace rtf ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel B: e(sample) descriptives")
esttab using "tables/table3_panel_b_descriptives.csv", replace csv ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel B: e(sample) descriptives")
esttab using "tables/table3_panel_b_descriptives.tex", replace tex ///
    cells("count(fmt(0)) mean(fmt(3)) sd(fmt(3)) min(fmt(3)) max(fmt(3))") ///
    collabels("N" "Mean" "SD" "Min" "Max") label nonumber noobs nomtitle ///
    title("Panel B: e(sample) descriptives")
restore

which esttab
esttab tbl3_levels tbl3_changes using "tables/table3_col1.md", replace md ///
    cells(b(star fmt(3)) p(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * p<0.10; ** p<0.05; *** p<0.01." ///
             "Parentheses report two-sided p-values; clustered standard errors are in table3_col1_se.")
esttab tbl3_levels tbl3_changes using "tables/table3_col1.rtf", replace rtf ///
    cells(b(star fmt(3)) p(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * p<0.10; ** p<0.05; *** p<0.01." ///
             "Parentheses report two-sided p-values; clustered standard errors are in table3_col1_se.")
esttab tbl3_levels tbl3_changes using "tables/table3_col1.csv", replace csv ///
    cells(b(star fmt(3)) p(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * p<0.10; ** p<0.05; *** p<0.01." ///
             "Parentheses report two-sided p-values; clustered standard errors are in table3_col1_se.")
esttab tbl3_levels tbl3_changes using "tables/table3_col1.tex", replace tex ///
    cells(b(star fmt(3)) p(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * \(p<0.10\); ** \(p<0.05\); *** \(p<0.01\)." ///
             "Parentheses report two-sided p-values; clustered standard errors are in table3_col1_se.")

esttab tbl3_levels tbl3_changes using "tables/table3_col1_se.md", replace md ///
    cells(b(star fmt(3)) se(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * p<0.10; ** p<0.05; *** p<0.01." ///
             "Parentheses report heteroskedasticity-adjusted standard errors clustered by firm.")
esttab tbl3_levels tbl3_changes using "tables/table3_col1_se.rtf", replace rtf ///
    cells(b(star fmt(3)) se(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * p<0.10; ** p<0.05; *** p<0.01." ///
             "Parentheses report heteroskedasticity-adjusted standard errors clustered by firm.")
esttab tbl3_levels tbl3_changes using "tables/table3_col1_se.csv", replace csv ///
    cells(b(star fmt(3)) se(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * p<0.10; ** p<0.05; *** p<0.01." ///
             "Parentheses report heteroskedasticity-adjusted standard errors clustered by firm.")
esttab tbl3_levels tbl3_changes using "tables/table3_col1_se.tex", replace tex ///
    cells(b(star fmt(3)) se(par fmt(3))) starlevels(* 0.1 ** 0.05 *** 0.01) ///
    noomitted label ///
    drop(*.yr *.sic1 *.country_id) ///
    mtitles("Panel A: Levels" "Panel B: Changes") ///
    r2 ar2 r2fmt(%9.4f) ar2fmt(%9.4f) ///
    addnotes("Year industry and country fixed effects are included." ///
             "Industry fixed effects use contemporaneous one-digit SIC as a labeled proxy for the unavailable full-period ICB." ///
             "ADR level and change are omitted because they have no variation in the ownership-supported sample." ///
             "Stars denote * \(p<0.10\); ** \(p<0.05\); *** \(p<0.01\)." ///
             "Parentheses report heteroskedasticity-adjusted standard errors clustered by firm.")
estimates clear
log close
