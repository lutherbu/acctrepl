version 18.0
set more off
clear all

* Scoped Stata reflow of the deposited code.do branch for Table 2, column (6).
* Raw report-date parsing follows code.do lines 39-55 and 61-70.
import sasxport5 "call_panel.xpt", clear
confirm string variable src_qtr
confirm numeric variable rssd9999
assert rssd9999 == floor(rssd9999) if rssd9999 < .
isid rssd9001 rssd9999
gen double rssd9999_raw = rssd9999
format rssd9999 %08.0f
tostring rssd9999, replace force
gen q = substr(rssd9999, 5, 2)
replace q = "1" if q == "03"
replace q = "2" if q == "06"
replace q = "3" if q == "09"
replace q = "4" if q == "12"
gen y = substr(rssd9999, 1, 4)
destring q y rssd9999, replace force
gen quarter = yq(y, q)
assert rssd9999 == rssd9999_raw
assert inrange(quarter, yq(2000, 1), yq(2010, 4))
assert yq(2001, 1) == 164
assert yq(2009, 4) == 199
assert yq(2010, 4) == 203
gen int __source_year = real(substr(src_qtr, 1, 4))
gen int __source_quarter = real(substr(src_qtr, 6, 1))
assert quarter == yq(__source_year, __source_quarter)
gen double __quarter_end = dofq(quarter + 1) - 1
assert rssd9999_raw == year(__quarter_end) * 10000 + month(__quarter_end) * 100 + day(__quarter_end)
drop __quarter_end __source_year __source_quarter src_qtr rssd9999_raw
drop y q
replace rssd9200 = strtrim(rssd9200)

* code.do lines 53-55, 298-300.
gen FedReg = rssd9421 == 1
gen county = 1000 * rssd9210 + rssd9150
egen state = group(rssd9200)
egen reg_state = group(rssd9200 FedReg)
egen cnty_qt = group(county quarter)
tsset rssd9001 quarter

* code.do line 289: RIADB507 is classified directly; no within-year difference.
gen negrestat = riadb507 < 0 if riadb507 != .

* code.do lines 303-385: preserve the deposited control definitions and era fallbacks.
gen totass = rcfd2170
replace totass = rcon2170 if rcfd2170 == .
gen totdep = rcfd2200
replace totdep = rcon2200 if totdep == .
gen tot_loans = rcfd2122
replace tot_loans = rcon2122 if tot_loans == .

gen residential = rcon1797 + rcon5367 + rcon5368
gen resishare = residential / tot_loans

gen cre_loans = rcon1415 + rcon1460 + rcon1480 + rcfd2746
replace cre_loans = rconf158 + rconf159 + rcon1460 + rconf160 + rconf161 + rcfd2746 if cre_loans == .
replace cre_loans = rconf158 + rconf159 + rcon1460 + rconf160 + rconf161 + rcon2746 if cre_loans == .
gen creshare = cre_loans / tot_loans

gen cons_loans = rcfdb538 + rcfdb539 + rcfd2011 if quarter < 200
replace cons_loans = rcfdb538 + rcfdb539 + rcfd2011 if quarter >= 200
replace cons_loans = rconb538 + rconb539 + rcon2011 if quarter >= 200 & cons_loans == .
replace cons_loans = rcfdb538 + rcfdb539 + rcfdk137 + rcfdk207 if quarter >= 204 & cons_loans == .
replace cons_loans = rconb538 + rconb539 + rconk137 + rconk207 if quarter >= 204 & cons_loans == .
gen cshare = cons_loans / tot_loans

gen npl1403 = rcfd1403 if quarter < 200
egen npl1403v1 = rowtotal(rconf176 rconf177 rcon3495 rcon5400 rconc229 rconc230 rcon3501 rconf182 rconf183 rcfnb574 rcfd5379 rcfd5382 rcfd1583 rcfd1253 ///
    rcfd1256 rcfdb577 rcfdb580 rcfd5391 rcfd5461 rcfdf168 rcfdf171) if quarter >= 200 & quarter < 204 & rcfd5391 != .
egen npl1403v2 = rowtotal(rconf176 rconf177 rcon3495 rcon5400 rconc229 rconc230 rcon3501 rconf182 rconf183 rcfnb574 rcfd5379 rcon5382 rcon1583 rcfd1253 ///
    rcon1256 rconb577 rconb580 rcon5391 rcon5461 rconf168 rcfdf171) if quarter >= 200 & quarter < 204
replace npl1403 = npl1403v1 if npl1403 == .
replace npl1403 = npl1403v2 if npl1403 == .

gen npl1407 = rcfd1407
egen npl1407v1 = rowtotal(rconf174 rconf175 rcon3494 rcon5399 rconc237 rconc239 rcon3500 rconf180 rconf181 rcfnb573 rcfd5378 rcfd5381 rcfd1597 rcfd1252 ///
    rcfd1255 rcfdb576 rcfdb579 rcfd5390 rcfd5460 rcfdf167 rcfdf170) if quarter >= 200 & quarter < 204 & rcfd5381 != .
egen npl1407v2 = rowtotal(rconf174 rconf175 rcon3494 rcon5399 rconc237 rconc239 rcon3500 rconf180 rconf181 rcfnb573 rcfd5378 rcfd5381 rcfd1597 rcfd1252 ///
    rcfd1255 rcfdb576 rconb579 rcfd5390 rcfd5460 rconf167 rcfdf170) if quarter >= 200 & quarter < 204
replace npl1407 = npl1407v1 if npl1407 == .
replace npl1407 = npl1407v2 if npl1407 == .
gen npl_loans = npl1407 + npl1403
gen nplratio = (npl1407 + npl1403) / tot_loans
drop npl1403v1 npl1403v2 npl1407v1 npl1407v2

gen oreo_ratio = rcfd2150 / rcfd2170
replace oreo_ratio = rcon2150 / rcon2170 if oreo_ratio == .

egen commitments = rowtotal(rcfd3814 rcfd3816 rcfd3817 rcfd3818 rcfd6550 rcfd3411) if quarter < 200
egen commitments1 = rowtotal(rcfd3814 rcfdf164 rcfdf165 rcfd3817 rcfdj457 rcfdj458 rcfdj459 rcfd6550 rcfd3411) if quarter >= 200 & rcfd3814 != .
egen commitments2 = rowtotal(rcon3814 rconf164 rconf165 rcon3817 rconj457 rconj458 rconj459 rcon6550 rcon3411) if quarter >= 200
replace commitments = commitments1 if commitments == .
replace commitments = commitments2 if commitments == .
gen commit_ratio = commitments / (tot_loans + commitments)
drop commitments1 commitments2

replace rcon7204 = rcon7204 * 100 if quarter < 195 | quarter >= 200
gen tier1ratio = rcon7204
gen wellcap = tier1ratio > 5
assert wellcap == 1 if missing(tier1ratio)

* code.do lines 729-739: merge the author-linked index; unmatched b stays missing.
preserve
import excel using "@@ACCTREPL_PREPARED@@/jar-13184a3373b5/state_index/alst_cross_states.xlsx", firstrow clear
confirm string variable rssd9200
confirm numeric variable b
replace rssd9200 = strtrim(rssd9200)
isid rssd9200
keep rssd9200 b
tempfile state_index
save `state_index'
restore
merge m:1 rssd9200 using `state_index'
replace b = 0 if FedReg == 1 & b != .
drop _merge

* The paper's target period is 2001Q1-2010Q4. The author line 980 has no upper bound;
* this scoped run adds the period endpoint from the paper and accepted preparation review.
gen year = year(dofq(quarter))
gen byte __window = inrange(quarter, yq(2001, 1), yq(2010, 4))
gen byte __outcome_nonmissing = __window & negrestat != .
gen byte __index_nonmissing = __window & b != .
gen byte __index_missing_state = __window & FedReg == 0 & missing(b)
gen byte __index_missing_federal = __window & FedReg == 1 & missing(b)

* code.do lines 937-949: winsorize assets on available 2000-2010 source support,
* take logs, then apply the exact six system-missing screens.
count if !missing(totass)
local winsor_n = r(N)
_pctile totass, p(1 99)
local winsor_p1 = r(r1)
local winsor_p99 = r(r2)
tempname winsor_post
tempfile winsor_diag
postfile `winsor_post' str24 support_window double nonmissing_assets p1_cutoff p99_cutoff using `winsor_diag', replace
post `winsor_post' ("2000Q1-2010Q4") (`winsor_n') (`winsor_p1') (`winsor_p99')
postclose `winsor_post'
winsor2 totass, replace cuts(1 99)
assert totass >= `winsor_p1' & totass <= `winsor_p99' if !missing(totass)
replace totass = ln(totass)
replace totdep = ln(totdep)
gen byte __six_controls_complete = __window & totass != . & totdep != . & resishare != . & creshare != . & cshare != . & nplratio != .
gen byte __tier1_missing_window = __window & missing(tier1ratio)
tempfile coverage_counts
preserve
keep if __window
collapse (count) raw_rows = rssd9001 (sum) outcome_nonmissing = __outcome_nonmissing index_nonmissing = __index_nonmissing ///
    index_missing_state = __index_missing_state index_missing_federal = __index_missing_federal ///
    six_controls_complete = __six_controls_complete tier1_missing = __tier1_missing_window, by(year)
save `coverage_counts'
restore
foreach var of varlist totass totdep resishare creshare cshare nplratio {
    drop if `var' == .
}

global c totass totdep resishare cshare creshare nplratio oreo_ratio commit_ratio wellcap

* code.do line 980: county-by-quarter effects and original state-by-regulator clusters.
areg negrestat b $c i.FedReg if quarter > 163 & quarter <= yq(2010, 4), absorb(cnty_qt) vce(cluster reg_state)
gen byte __sample_reg_state = e(sample)
local coef_reg = _b[b]
local se_reg = _se[b]
local n_reg = e(N)
local r2_reg = e(r2_a)
egen byte __tag_reg = tag(reg_state) if __sample_reg_state == 1
count if __tag_reg == 1
local clusters_reg = r(N)
drop __tag_reg

outreg2 negrestat b $c using "Table2_col6_author.tex", tex nocons replace bdec(4) tdec(4) ///
    title("Likelihood of Negative Restatement") ctitle(NegRestat) ///
    addtext(Quarter Fixed-Effects?, No, County Fixed-Effects, No, Regulator Fixed-Effects, Yes, Quarter/County Fixed-Effects, Yes)

* State-only inference is a direct comparison on the exact primary e(sample).
areg negrestat b $c i.FedReg if __sample_reg_state == 1, absorb(cnty_qt) vce(cluster state)
gen byte __sample_state = e(sample)
assert __sample_state == __sample_reg_state
local coef_state = _b[b]
local se_state = _se[b]
local n_state = e(N)
local r2_state = e(r2_a)
egen byte __tag_state = tag(state) if __sample_state == 1
count if __tag_state == 1
local clusters_state = r(N)
drop __tag_state

* The same author specification through 2009, restricted to the full-period eligible sample.
areg negrestat b $c i.FedReg if __sample_reg_state == 1 & quarter <= yq(2009, 4), absorb(cnty_qt) vce(cluster reg_state)
gen byte __sample_2009 = e(sample)
local coef_2009 = _b[b]
local se_2009 = _se[b]
local n_2009 = e(N)
local r2_2009 = e(r2_a)
egen byte __tag_2009 = tag(reg_state) if __sample_2009 == 1
count if __tag_2009 == 1
local clusters_2009 = r(N)
drop __tag_2009

* Separate guarded Tier 1 definition from code.do line 385: missing ratios remain missing.
gen wellcap_guarded = tier1ratio > 5 if tier1ratio < .
areg negrestat b totass totdep resishare cshare creshare nplratio oreo_ratio commit_ratio wellcap_guarded i.FedReg ///
    if quarter > 163 & quarter <= yq(2010, 4), absorb(cnty_qt) vce(cluster reg_state)
gen byte __sample_guarded = e(sample)
local coef_guarded = _b[b]
local se_guarded = _se[b]
local n_guarded = e(N)
local r2_guarded = e(r2_a)
egen byte __tag_guarded = tag(reg_state) if __sample_guarded == 1
count if __tag_guarded == 1
local clusters_guarded = r(N)
drop __tag_guarded

tempname result_post
tempfile model_results
postfile `result_post' str40 specification double coefficient standard_error observations adjusted_r2 clusters using `model_results', replace
post `result_post' ("author_reg_state") (`coef_reg') (`se_reg') (`n_reg') (`r2_reg') (`clusters_reg')
post `result_post' ("table_state_cluster") (`coef_state') (`se_state') (`n_state') (`r2_state') (`clusters_state')
post `result_post' ("through_2009_reg_state") (`coef_2009') (`se_2009') (`n_2009') (`r2_2009') (`clusters_2009')
post `result_post' ("guarded_tier1_reg_state") (`coef_guarded') (`se_guarded') (`n_guarded') (`r2_guarded') (`clusters_guarded')
postclose `result_post'

* Annual counts combine pre-screen coverage with estimation e(sample) flags.
preserve
keep if __window
collapse (sum) author_reg_state_n = __sample_reg_state table_state_cluster_n = __sample_state ///
    through_2009_n = __sample_2009 guarded_tier1_n = __sample_guarded, by(year)
merge 1:1 year using `coverage_counts', nogen assert(match)
order year raw_rows outcome_nonmissing index_nonmissing index_missing_state index_missing_federal six_controls_complete tier1_missing ///
    author_reg_state_n table_state_cluster_n through_2009_n guarded_tier1_n
export delimited using "sample_counts_by_year.csv", replace
gen str9 period = cond(year == 2010, "2010", "2001-2009")
collapse (sum) raw_rows outcome_nonmissing index_nonmissing index_missing_state index_missing_federal six_controls_complete tier1_missing ///
    author_reg_state_n table_state_cluster_n through_2009_n guarded_tier1_n, by(period)
order period raw_rows outcome_nonmissing index_nonmissing index_missing_state index_missing_federal six_controls_complete tier1_missing ///
    author_reg_state_n table_state_cluster_n through_2009_n guarded_tier1_n
export delimited using "period_counts.csv", replace
restore

preserve
use `winsor_diag', clear
export delimited using "winsor_support.csv", replace
restore

use `model_results', clear
export delimited using "col6_models.csv", replace
