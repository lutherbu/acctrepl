
* Notebook code cell 1
version 18
set more off
import sas using "data/insider_trades.sas7bdat", clear
rename _all, lower
generate mb = 1 / bm if !missing(bm) & bm != 0
label variable bm "Book-to-market (CEQ / market equity)"
label variable mb "Market-to-book (market equity / CEQ)"
save "data/reg.dta", replace


* Notebook code cell 2
version 18
set more off
use "data/reg.dta", clear
label variable alpha "Alpha"
label variable news_it "News Coverage IT"
label variable news_nonit "News Coverage Non-IT"
label variable size "Size"
label variable mb "MB"
label variable ret "Return"
label variable stdret "STD"
label variable rnd "R&D"
label variable trade_size "Trade Size"
label variable trade_freq "Trade Frequency"
label variable industry "Two-digit SIC"
label variable trade_year "Trade year"
label variable permco "PERMCO"
drop if missing(alpha, news_it, news_nonit, size, mb, ret, stdret, rnd, trade_size, trade_freq, industry, trade_year, permco)
count
est clear
regress alpha news_it news_nonit size mb ret stdret rnd trade_size trade_freq i.industry i.trade_year, vce(cluster permco)
quietly count if e(sample) & trandate <= td(30jun2012)
local original = r(N)
quietly count if e(sample) & trandate > td(30jun2012)
local added = r(N)
quietly summarize trandate if e(sample), meanonly
local last : display %tdCCYY-NN-DD r(max)
display "EXT_SAMPLE s1 `original' `added' `last'"
est store h1_alpha
esttab h1_alpha using "tables/table4_model3.md", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("H1 baseline alpha") addnotes("Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
esttab h1_alpha using "tables/table4_model3.rtf", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("H1 baseline alpha") addnotes("Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
esttab h1_alpha using "tables/table4_model3.csv", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("H1 baseline alpha") addnotes("Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
esttab h1_alpha using "tables/table4_model3.tex", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("H1 baseline alpha") addnotes("Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
est clear


* Notebook code cell 3
version 18
set more off
use "data/reg.dta", clear
drop if missing(alpha, news_it, news_nonit, size, mb, ret, stdret, rnd, trade_size, trade_freq, industry, trade_year, permco)
est clear
estpost tabstat alpha news_it news_nonit size mb ret stdret rnd trade_size trade_freq, stat(count mean sd p10 p25 p50 p75 p90) col(stat)
esttab using "tables/table4_model3_descriptives.md", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p10(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f)) p90(fmt(%9.3f))") label replace
esttab using "tables/table4_model3_descriptives.rtf", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p10(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f)) p90(fmt(%9.3f))") label replace
esttab using "tables/table4_model3_descriptives.csv", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p10(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f)) p90(fmt(%9.3f))") label replace
esttab using "tables/table4_model3_descriptives.tex", cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p10(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f)) p90(fmt(%9.3f))") label replace
est clear


* Notebook code cell 4
version 18
set more off
use "data/reg.dta", clear
drop if missing(alpha, news_it, news_nonit, size, mb, ret, ret_alt, stdret, rnd, trade_size, trade_freq, industry, trade_year, permco)
est clear
regress alpha news_it news_nonit size mb ret stdret rnd trade_size trade_freq i.industry i.trade_year, vce(cluster permco)
est store primary
regress alpha news_it news_nonit size mb ret_alt stdret rnd trade_size trade_freq i.industry i.trade_year, vce(cluster permco)
est store daily_adjusted
esttab primary daily_adjusted using "tables/diagnostic_market_adjustment_common.md", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("Compound stock minus market" "Compound daily adjusted") addnotes("Same complete-case observations in both columns.", "Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
esttab primary daily_adjusted using "tables/diagnostic_market_adjustment_common.rtf", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("Compound stock minus market" "Compound daily adjusted") addnotes("Same complete-case observations in both columns.", "Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
esttab primary daily_adjusted using "tables/diagnostic_market_adjustment_common.csv", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("Compound stock minus market" "Compound daily adjusted") addnotes("Same complete-case observations in both columns.", "Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
esttab primary daily_adjusted using "tables/diagnostic_market_adjustment_common.tex", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label drop(*.industry *.trade_year) mtitle("Compound stock minus market" "Compound daily adjusted") addnotes("Same complete-case observations in both columns.", "Two-digit SIC and trade-year fixed effects included.", "Standard errors clustered by PERMCO.")
est clear
