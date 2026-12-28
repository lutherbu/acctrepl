# Design and replay

## Scope and benchmark

This attempt reconstructs the four assigned column C fits in Zhang (2006), Table 4: FE−4 and REV−4,0, each estimated separately after negative or positive raw REV−8,−4. The paper's sample envelope is fiscal years 1983–2001 (pp. 7–8). It reports 49,923 general firm-years before equation-specific screens and an average of 748 bad-news and 600 good-news observations per year for the Table 4 panels (pp. 8, 22). These are comparison points, not target sample sizes for each fit.

The equations are annual cross-sectional regressions with Fama–MacBeth means and time-series standard errors. Table 4 model C contains the intercept, ranked REV−8,−4, its interactions with ranked DISP, SIZE, BM, COV, LEV, RET6 and VOL, and DNAS × ranked REV−8,−4 × ranked VOL. All annual ranks are mapped from 100 groups to [0,1]. DNAS remains a 0/1 indicator. The sign split uses the signed, unranked REV−8,−4; zero revisions enter neither subsample. The focal coefficients and t-statistics are compared with the original Table 4 on PDF pages 20–22.

## Forecast, actual and share basis

The main input is annual FY1 (FPI=1), EPS detail in I/B/E/S DETU_EPSUS with PDF=P or D, report currency USD and CURRFL other than C. At each ticker-target, I count distinct eligible analyst IDs (`ANALYS`) with selected F−4 forecasts by PDF basis, choose the basis with the larger count (P wins a tie), and hold that choice fixed at F−8, F−4 and F−0. The 90-day timing sensitivity applies the same rule using each horizon’s as-of-selected forecasts. A separate P-only exact-month sensitivity is reported. ACTU_EPSUS has no corresponding primary/diluted flag in this vintage, so the realized EPS share basis is unknown. The estimate-level `CURR` field is blank for these records and is not a usable USD filter. Analyst ID and broker ID must be positive. The actual is annual EPS from ACTU_EPSUS with CURR_ACT=USD and USFIRM=1. I retain the first post-period annual actual announcement per ticker and fiscal period. In each exact issue month (−8, −4, 0), the last announced forecast per PDF basis, broker and analyst is retained before the coherent basis is frozen. The −0 forecast is in the final fiscal month. The source's ACTDATS and ANNDATS are kept separately; the forecast issue month and I/B/E/S–CRSP link use ANNDATS.

Every forecast and actual event is linked to a unique, valid PERMNO under IBCRSPHIST score 0 or 1 at its announcement date. The event date maps to that CRSP session when it is a trading day and otherwise to the immediately preceding session, using DSI. Nonunique or absent dated links and missing or nonpositive factors are excluded from the corresponding constructed value. The prior-year-end reference is the same month and day one year before the fiscal period end, mapped to the same or preceding trading session. For raw unadjusted EPS value `EPS(t)`, the common prior-year-end-share basis is `EPS(t) × CFACSHR(ref) / CFACSHR(t)`. The same reference price is used for each term in a firm-year:

- FE−4 = (adjusted actual EPS − adjusted mean F−4 EPS) / absolute prior-year-end CRSP price.
- REV−8,−4 and REV−4,0 are means of analyst-level EPS differences within each pair, with `ESTIMATOR` and `ANALYS` held fixed within the pair, divided by that same price. Pair-specific analyst sets are allowed; no triple-horizon analyst requirement is imposed.
- DISP is the standard deviation of individually basis-adjusted F−4 forecasts divided by the same price and requires at least four forecasts.

The checked split-factor diagnostic found a daily CFACSHR route that reconciled materially more exact-date split ratios than monthly CFACSHR. It is a supported approximation to the unavailable historical I/B/E/S Adjustments File. The paper's footnote 5 (p. 23) states that the I/B/E/S factor is effective on the monthly publication date, while analyst values take effect immediately. SPLIT_GUIDANCE is not that adjustments file and is not used in construction.

A matched provider-adjusted sensitivity is available for primary-basis rows that also match DET_EPSUS and ACT_EPSUS on event, analyst, broker, horizon and period keys. It divides both provider-adjusted forecast and actual EPS by `CFACSHR(ref)` and divides prior price by the same factor, so the ratio algebraically reduces to the adjusted EPS difference over prior-year raw price. Matching actual and forecast treatments are applied on each event. It assumes the adjusted I/B/E/S values use a compatible terminal share basis; differences can reflect provider vintage, rounding or factor definitions. It does not replace the raw-detail baseline.

## Accounting and market controls

Prior-year accounting values are matched to the exact prior fiscal date using a dated CCM link, INDL/STD/D/C Compustat FUNDA and USD reporting currency. Market equity is `CSHO × PRCC_F` in millions of dollars; BM is `CEQ / market equity`; LEV is `(DLC + DLTT) / AT`. Both debt components must be observed and AT must be positive. No missing debt item is silently set to zero. The fiscal-date and item mappings follow the original Table 1 definitions (p. 11) and the Compustat Research Insight guide: CSHO, pp. 196; PRCC_F, p. 674; CEQ, p. 142; DLC, p. 150; DLTT, p. 163; AT, p. 136.

RET6 compounds six CRSP monthly returns ending in the prediction month FYE−4. VOL sums `abs(PRC) × VOL × 100 / 1,000,000` over those same six months; CRSP monthly VOL is in hundreds of shares, and the −99 volume sentinel is excluded. DNAS equals one when the prediction-month HEXCD is 3. COV counts distinct positive broker/analyst identifiers issuing an annual EPS forecast for that fiscal target during the preceding 12 months. No short history is filled with zero. Any control requiring unavailable price, return, volume, factor or accounting data remains missing.

## Ranking and estimation choices

The baseline ranks each available variable annually before the final regression intersection and before the raw-sign split. `PROC RANK, GROUPS=100, TIES=MEAN` assigns the 100 group scores, which are divided by 99. This is the variable-specific available-population interpretation of the paper's equal-portfolio instruction. Table 1's note says all variables except COV are winsorized; it does not state how that operation is ordered with Table 4's annual ranking. I do not add it to the baseline or tune cutoffs to the published estimates. A common complete-case rank universe is supplied as a separate matched alternative.

Before each Fama–MacBeth fit, I run each annual cross-section with the exact intended regressors and intercept and retain only years with full design rank and positive residual degrees of freedom. Both `asreg` and `xtfmb` receive those same supported years. The four required estimates use `xtfmb` without a HAC lag, giving the full Fama–MacBeth coefficient covariance and a T−1 time-series reference. A unique target_id is the Stata panel key and calendar year of FPEDATS is the time variable; xtfmb groups annual cross-sections by that time variable. This permits fiscal periods for the same security to fall in the same calendar year without dropping or conflating rows. The local `asreg, fmb` result supplies mean annual adjusted R² only; it does not supply the displayed coefficients or inference. Tables follow the frozen template's three-decimal coefficients and two-sided p-values. Native Stata logs retain coefficients, standard errors, t statistics, usable periods and row counts. Descriptive tables are formed from each `xtfmb` estimation sample.

Additional checks are kept distinct from the assigned baselines:

1. A common complete-case rank universe, with the original available-population ranks and common-sample ranks both estimated on the same rows.
2. Signed FE and revisions in percentage points, with ranked conditioning variables and interactions, on each corresponding baseline sample.
3. Matched vendor-adjusted actuals and forecasts, on rows with both matched adjusted outcomes and the baseline controls, using the same unadjusted-news sign split.
4. A bounded 90-day timing alternative. For each horizon, it chooses the latest eligible forecast by PDF, issued and activated no later than the horizon cutoff, only when its announcement is within the previous 90 calendar days. It then chooses the F−4 majority share basis, with P ties, and freezes it across all horizons. It uses the same daily CRSP basis, reference price, pair-specific analyst matching, accounting and market controls. The timing alternative ranks its own forecast outcomes, revision and dispersion variables, and partitions on its own signed, unranked REV−8,−4.
5. A P-only exact-month sensitivity restricts all three forecast horizons to PDF=P, with the same dated CRSP normalization and model screens; the actual share basis remains unknown. This is a separate sensitivity, not a replacement for the exact-month baseline.

## Results, fit and comparison

The filtered source pass contains 95,533 annual actual candidates for 12,953 tickers. The exact-month P/D forecast detail has 300,249 selected records, 292,746 with one dated PERMNO link, and 32,577 P versus 15,198 D target records after the F−4 basis choice. The 90-day rule selects 43,232 P and 21,238 D target records. Among 82,606 actual rows with daily factors, 40,095 also have actual and F−4, 15,791 have REV−8,−4, 12,854 have REV−4,0, and 8,798 meet the four-forecast DISP rule. The merged control panel has 73,281 size, 72,001 BM, 71,586 leverage, 77,007 RET6, 77,490 VOL and 81,041 DNAS values. Complete controls with both revision outcomes yield 4,145 targets: 2,483 negative, 1,575 positive and 87 zero. FE does not require REV−4,0, so its final N is larger than the common-control revision counts.

The pre-screen retains 19 full-rank annual cross-sections in each dominant-basis exact-month baseline. Main estimates and paper benchmarks are:

- FE bad: N=3,636; mean annual N=191.4; mean R²/adjusted R²=.145/.097; REV−8,−4=.212 (t=1.57) versus paper .560 (29.23); REV×DISP=−.152 (−2.47) versus −.135 (−7.60).
- FE good: N=2,489; mean annual N=131.0; mean R²/adjusted R²=.132/.058; REV−8,−4=.179 (1.64) versus .599 (5.88); REV×DISP=−.026 (−0.84) versus .038 (2.06).
- REV bad: N=2,483; mean annual N=130.7; mean R²/adjusted R²=.197/.126; REV−8,−4=.048 (0.19) versus .543 (10.60); REV×DISP=−.092 (−0.96) versus −.192 (−9.14).
- REV good: N=1,575; mean annual N=82.9; mean R²/adjusted R²=.219/.107; REV−8,−4=.433 (2.64) versus .562 (5.74); REV×DISP=−.061 (−1.39) versus .052 (1.98).

The exact-month estimates are less precise and much smaller in three of four REV terms; only good-news REV remains positive and significant. The REV×DISP estimate is opposite to the paper for good-news FE and good-news REV. The DNAS×REV×VOL interaction also has different signs in three fits. The paper reports adjusted R² of .660/.522/.703/.539 for these four cells, compared with our mean adjusted R² .097/.058/.126/.107. The four detailed outputs are [FE bad](tables/table4_fe_bad.md), [FE good](tables/table4_fe_good.md), [REV bad](tables/table4_rev_bad.md), and [REV good](tables/table4_rev_good.md); native Stata logs retain all coefficients, standard errors and t statistics.

The bounded 90-day dominant-basis rule raises mean annual N to 599.5/462.6 for FE and 586.9/450.5 for REV, with 19 supported years each. REV−8,−4 estimates are .199 (t=2.53), .227 (3.57), .288 (4.29) and .271 (3.44), respectively. Those counts approach the paper's average 748 bad and 600 good observations, while the focal coefficients remain below its .543–.599 range. For P-only exact-month forecasts, N is 2,675/1,803/1,894/1,190 with 16/16/15/16 supported years; the lone P-only 1999 FE-bad row and the 1998/1999 REV-bad rows are rank-deficient, and 2000–01 have no P-only exact-month observations. P-only REV−8,−4 estimates are .037 (p=.815), .149 (.245), −.211 (.551) and .435 (.052). This supports the role of basis coverage and year composition without changing the assigned baseline.

The signed-unit sensitivity keeps the baseline rows and uses t/Fama–MacBeth inference; its mean adjusted R² values are .273/.295 for FE and .350/.359 for REV. Its REV−8,−4 coefficients are .212 (p=.691), −.938 (.321), −.407 (.288) and 1.161 (.288). Common-rank and P-only provider-adjusted variants are exported separately. Provider-adjusted fits require matched PDF=P events and have N=2,655/1,786 for FE and 1,881/1,182 for REV; the direct adjusted EPS numerator and `abs(PRC(ref))/CFACSHR(ref)` denominator are retained. The scale check on factor groups 2 and 4 gives median adjusted-to-raw FE ratios of 1.0 in 3,128 and 1,558 rows; revision pairs show the same result. Dividing vendor-adjusted EPS by the reference factor a second time produces inverse factor ratios and is not used.

The exact dominant-basis baseline has no repeated PERMNO×calendar-year keys. Each negative 90-day fit has one repeated PERMNO×calendar-year, from two distinct fiscal endpoints 275 days apart in 1984. Both are valid, unique PERMNO×FPEDATS firm-periods and remain in the annual firm-period cross-section; the panel unit is a fiscal-period observation, with calendar year used for Fama–MacBeth grouping. No other cases are dropped solely because a security has multiple fiscal endpoints in a calendar year.

## Portable clean-copy replay

In a clean writable project checkout, make a fresh private working copy of `build.sas`, `submission.json`, `stata.ipynb`, and this design note at `output/reproductions/packages/W3123065606/attempt_02/`, then start the manual replay from that directory. Create empty `data/` and `tables/` folders before running any command. At this checkout-relative depth, the rebased notebook resolves the project Stata commands through `adopath ++ "../../../resources/ado"`; the shared ado files remain at `output/reproductions/resources/ado`.

Set `ACCTREPL_SAS_ROOT` to the provider SAS root, `ACCTREPL_SAS` to the SAS 9.4 executable, `ACCTREPL_SAS_AUTOEXEC` to the local autoexec, and `ACCTREPL_SAS_WORK` to a writable SAS WORK directory. Set `ACCTREPL_INPUT_1` through `ACCTREPL_INPUT_11` to the corresponding complete SAS dataset filenames. The required mapping is:

| Environment variable | Source mapping | Purpose |
| --- | --- | --- |
| `ACCTREPL_INPUT_1` | `ibes/detu_epsus.sas7bdat` | Unadjusted individual forecasts |
| `ACCTREPL_INPUT_2` | `ibes/actu_epsus.sas7bdat` | Unadjusted actual EPS |
| `ACCTREPL_INPUT_3` | `ibes/guidance/split_guidance.sas7bdat` | Reference-only split guidance; its binding resolves the declared `b3` libref, but it is not an adjustment file or calculation input |
| `ACCTREPL_INPUT_4` | `comp/d_na/funda.sas7bdat` | Annual Compustat |
| `ACCTREPL_INPUT_5` | `crsp/a_stock/msf.sas7bdat` | Monthly CRSP returns and volume |
| `ACCTREPL_INPUT_6` | `wrdsapps/linking/iclink/ibcrsphist.sas7bdat` | Dated I/B/E/S–CRSP links |
| `ACCTREPL_INPUT_7` | `crsp/a_ccm/ccmxpf_linktable.sas7bdat` | Dated Compustat–CRSP links |
| `ACCTREPL_INPUT_8` | `ibes/det_epsus.sas7bdat` | Matched vendor-adjusted forecasts |
| `ACCTREPL_INPUT_9` | `ibes/act_epsus.sas7bdat` | Matched vendor-adjusted actuals |
| `ACCTREPL_INPUT_10` | `crsp/a_stock/dsf.sas7bdat` | Daily CRSP factors and event-date price |
| `ACCTREPL_INPUT_11` | `crsp/a_stock/dsi.sas7bdat` | Trading calendar |

From the clean-copy working directory, run SAS:

```sh
"$ACCTREPL_SAS" -nodms -work "$ACCTREPL_SAS_WORK" \
  -autoexec "$ACCTREPL_SAS_AUTOEXEC" -sysin build.sas \
  -log data/build.log -print data/build.lst
```

The build writes `data/forecast_underreact.sas7bdat` and aggregate counts to the native log/listing. In Stata 18, perform the handoff in the same working directory:

```stata
import sas using "data/forecast_underreact.sas7bdat", clear
assert _N > 0
isid permno fpedats
save "data/reg.dta", replace
```

Open `stata.ipynb` with that working directory. Confirm `which xtfmb` and `which asreg` resolve under `../../../resources/ado`. Run the four baseline cells first (FE bad, FE good, REV bad, REV good), followed by common-rank and signed-unit sensitivities, matched vendor-adjusted sensitivities, bounded 90-day timing sensitivities, and the P-only exact-month sensitivity. Each regression cell reloads `data/reg.dta`; its descriptive output uses the corresponding stored estimation-sample flag. Required Stata commands are template `estout` (`esttab`, `estpost`, `estadd`) plus project `xtfmb` and `asreg`; SAS 9.4 and Stata 18 are required. No Python package installation is needed for this replay. Regression and descriptive tables are written in `.md`, `.rtf`, `.csv` and `.tex` forms under `tables/`.
