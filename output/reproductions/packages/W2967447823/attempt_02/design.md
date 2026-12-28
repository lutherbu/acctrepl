# W2967447823: reconstruction design

## Paper and baseline

The source is Bowen, Rajgopal, and Venkatachalam (2008), “Accounting Discretion, Corporate Governance, and Firm Performance,” *Contemporary Accounting Research* 25(2). The construction follows its annual and quarterly definitions and Figure 2 timing: governance is measured in 1992–95; accounting discretion uses the following three-year windows (1993–95 through 1996–98); operating performance uses the next three years (1996–98 through 1999–2001). The formal targets are eight Table 4 pooled OLS specifications and four Table 5 four-factor hedge-return fits.

## Inputs and observed support

The build reads these assigned catalog tables by their input bindings:

| Binding | Catalog table | Use |
| --- | --- | --- |
| `ACCTREPL_INPUT_1` | `COMP.FUNDA` | Annual fundamentals, accruals, controls, SIC, sales, auditor and future outcomes |
| `ACCTREPL_INPUT_2` | `COMP.FUNDQ` | Quarterly CFO and earnings windows |
| `ACCTREPL_INPUT_3` | `EXECCOMP.ANNCOMP` | CEO, top-team, compensation and inside ownership |
| `ACCTREPL_INPUT_4` | `EXECCOMP.CODIRFIN` | Annual board meetings |
| `ACCTREPL_INPUT_5` | `RISK.GSET` | Dated G-index and availability |
| `ACCTREPL_INPUT_6` | `TFN.S34` | Institutional positions and report/file dates |
| `ACCTREPL_INPUT_7` | `CRSP.MSENAMES` | Historical NCUSIP/PERMNO intervals |
| `ACCTREPL_INPUT_8` | `CRSP.CCMXPF_LINKTABLE` | Dated GVKEY/PERMNO links |
| `ACCTREPL_INPUT_9` | `CRSP.MSF` | Monthly stock returns and shares outstanding |
| `ACCTREPL_INPUT_10` | `FF.FACTORS_MONTHLY` | Monthly market, SMB, HML, RF and UMD factors |

Annual and quarterly Compustat rows require `INDL`, `C`, `D`, `STD`, and USD currency (`CURCD` and `CURCDQ`). Company-year and company-quarter rows are sorted by their fiscal keys and reduced to the latest dated row before lags are formed. Annual lags require consecutive fiscal years. Quarterly YTD operating cash flow and extraordinary-item cash flow are differenced only between consecutive quarters within the same fiscal year; the first quarter uses the YTD amount and a consecutive previous-quarter asset balance for scaling. The accrual model excludes SIC 60–69 and estimates by two-digit SIC and year with at least ten complete rows.

Catalog metadata and bounded local checks establish the observed period. The 2026-12-23 aggregate screens cover annual and quarterly Compustat through the accounting and outcome years, 1992–95 ExecutiveComp and board-meeting inputs, date-valid GSET vintages, and 1993–2002 monthly CRSP/factor support. These are field/year availability counts, not joint-sample or match counts. Final sample size is the complete joined sample reported by the native build.

Supplementary catalog fields used for unit and date checks are `TFN.S34.FDATE` and `TFN.S34.SHROUT2`; they do not change the frozen preparation. The native SAS reader confirmed these source file sizes:

| Catalog table | Bytes |
| --- | ---: |
| `COMP.FUNDA` | 7,258,374,144 |
| `COMP.FUNDQ` | 11,168,514,048 |
| `EXECCOMP.ANNCOMP` | 727,056,384 |
| `EXECCOMP.CODIRFIN` | 117,178,368 |
| `RISK.GSET` | 7,331,840 |
| `TFN.S34` | 21,583,233,024 |
| `CRSP.MSENAMES` | 20,971,520 |
| `CRSP.CCMXPF_LINKTABLE` | 5,373,952 |
| `CRSP.MSF` | 868,417,536 |
| `FF.FACTORS_MONTHLY` | 196,608 |

The counts identify the bound local input files, not claimed acquisition sizes or hashes.

## Construction

### Accounting discretion and operating outcomes

Annual FUNDA uses INDL, consolidated, domestic, standard-format, USD records for fiscal years 1988–2001; the latest dated row per GVKEY/year is retained before lags, and lagged changes are formed only across consecutive fiscal years. Quarterly FUNDQ applies the corresponding INDL/consolidated/domestic/standard/USD filters for fiscal quarters 1990–2001, keeps the latest dated row per GVKEY/fiscal year/quarter, and differences YTD CFO only across consecutive quarters in one fiscal year. Quarter-level CFO and earnings denominators use assets from the immediately preceding quarter.

For each fiscal year, total accruals are `IB − (OANCF − XIDOC)`, scaled by lagged total assets. The annual cross-sectional normal-accrual model includes inverse lagged assets, the change in sales less the change in receivables, PPE/lagged assets, and the change in CFO/lagged assets. Absolute residuals are averaged across all three years of a window. SMOOTH is the standard deviation of quarterly `(OANCFY − XIDOCY)` flows scaled by lagged quarterly assets divided by the standard deviation of quarterly NIQ scaled by lagged quarterly assets. FREQ is the share of nonmissing quarterly earnings surprises that are positive and below 0.0025: `(NIQ_q − NIQ_q−4)/ATQ_q−5`. At least six usable quarters are required for the relevant quarterly measure. Each measure is ranked within its rolling window and divided by its own observed rank count; DISCIND is the mean of the three normalized ranks.

The paper’s table note maps the quarterly earnings input to legacy item 76/IBCQ, while the current catalog has NIQ and IBQ. NIQ is used for the primary small-surprise and smoothing earnings series because the prose specifies quarterly after-tax/net income. The item-number ambiguity remains a definition limitation; it is not resolved by choosing whichever series better matches the printed table.

Future CFO is annual OANCF scaled by lagged assets; ROA is IB scaled by lagged assets. Both are averaged over the three required future fiscal years. The native complete-case rule requires all three annual outcomes, all three discretionary measures, and the common governance and control set. Therefore the eight Table 4 fits use the same observed firm-year rows, subject to estimator listwise deletion.

### Governance and controls

CEO status uses the annual `CEOANN` flag. CEO-chair is based on a nonmissing annual CEO `TITLEANN` with historical chair-title patterns; vice-chair, subsidiary and assistant titles are excluded, and a missing annual title remains missing. ONBOARD and INTERLOCK are proportions over the top executive team selected by descending annual TDC1, with all ties at the fifth pay value retained. MEETINGS uses the matching GVKEY/year record. BONUS and EXOPT are CEO-specific. The Table 1 definition sets CEO wealth to salary, bonus, OTHANN, the value of CEO shares excluding options times year-end PRCC_F, and both in-the-money exercisable and unexercisable option values. BONUS divides the CEO bonus by that wealth; EXOPT divides the exercisable option value by the same wealth. Restricted-stock values are not separately added. The annual stock-share check uses the catalogued `SHROWN_EXCL_OPTS_PCT`; the bounded 1992–95 comparison of `100 × SHROWN_EXCL_OPTS/(1,000 × CSHO)` to its reported percentage had 4,792 matched comparisons and a median ratio of 1.00542 (25th/75th percentiles 0.98732/1.03450). Accordingly, top-five MGR is shares held in thousands divided by `1,000 × CSHO` in millions; missing holdings for any selected top-five executive are not treated as zero. This matches the Table 1 note's p.17 CEO-specific stock value and uses OTHANN for p.23's “annual compensation” wording. The p.23 wealth sensitivity instead values total top-five ownership as MGR times market capitalization, with the same cash and option components; MGR remains a separate governance regressor.

STCLAIM is one pooled principal-factor score from DDUR, R&D/AT and `1 − PPEGT/(AT + DPACT + LIFR)`, using the Table 1 definitions (paper p.16 and Table 1 note, pp.16–17). The factor is fit on eligible 1992–95 ExecuComp firm-years with complete inputs, not only rows with a flagged annual CEO, because it is a firm-year economic determinant. The primary score requires observed XRD and LIFR; missing values are not replaced with zero. The complete-input factor uses 3,095 firm-years (698, 739, 789 and 869 by year for 1992–95), explaining 46.11% of the three-variable correlation variance; its first-factor pattern is positive on DDUR (0.571), R&D/AT (0.684) and the labor ratio (0.768). A separate Table 4 sensitivity sets only missing XRD and LIFR to zero before fitting the factor (5,868 firm-years: 1,347, 1,444, 1,494 and 1,583 by year), explaining 50.86%, with positive loadings 0.693, 0.708 and 0.738 on DDUR, R&D/AT and the labor ratio; it applies that score to the primary complete-case sample. The two scores are compared on the same 943-row estimation sample. On the 29,097-row prefilter joined panel, substituting the zero-proxy score in the same final complete-case screen would qualify 1,540 firm-years, 597 more than the observed-input screen (29, 160, 199 and 209 additional by year). This is an eligibility count only; no expanded-sample fit is made. Table 4 also reports the paper’s prose-definition sensitivity from p.20, using R&D/Sales and `1 − PPEGT/AT` in a separately extracted factor score (3,219 firm-years, 38.95% variance explained; loadings 0.767, −0.039 and 0.761). AUDEXP follows the p.17/Table 1 definition: one when the auditor's share of eligible Compustat sales in the two-digit SIC is at least 15 percent. A second Table 4 sensitivity follows p.23, using the auditor's share of eligible firms in the SIC; the p.23 wording is strictly more than 15 percent. The auditor-market denominators use all eligible company-years, not only the final analytic sample. LEV is DLTT/AT. BM uses CEQ/(CSHO × PRCC_F). DCAPITAL is one when `(OANCF_t−1 − mean(CAPX_t−1:t−3))/ACT_t−1 < −0.50`; the three CAPX years are t−1 through t−3. Current ROA and quarterly CFO risk are measured in the years preceding the discretion window; Table 4 also includes the corresponding three-year ROA volatility for the future ROA specification.

GSET is linked on the first six characters of date-valid historical NCUSIP, with valid name and CCM intervals. Six- and eight-character stems use guarded substring operations; the native aggregate check found no short identifier among 112,372 dated-name rows or 5,750,727 first-file holdings positions. For a cohort, the latest nonfuture score vintage is retained; Dg is an availability indicator and Dg×g is zero when a score is unavailable. CCM links are limited to LC/LU and primary/secondary valid links for issuer matching. Return construction uses one unique primary PERMNO at the relevant formation date and excludes ambiguous primary links.

For holdings, the earliest FDATE is selected per MGRNO×RDATE first, then that selected filing key is joined back to all positions. Positions are linked by CUSIP8 through date-valid historical NCUSIP and a dated CCM link; ambiguous name or issuer links are excluded. For each firm-year, all included managers use one common latest report date no later than the fiscal-year end and within the prior 12 months, so quarters are not mixed. Positions are aggregated to PERMNO first; firm-level ownership is total held shares divided by the total shares outstanding across those securities. Period-end CRSP SHROUT (thousands) is the primary denominator; when unavailable, positive S34 SHROUT1 (millions) is used. SHROUT2 is read as a reconciliation field and not used as a denominator. No denominator or unmatched position is imputed to zero, and ownership above 100 percent is retained and reported as an outlier.

The bounded first-file check found zero positive SHROUT2 among 5,750,727 first-file positions, positive SHROUT1 in 5,694,828, and 39 security-quarters above 100 percent before linking (142,658 eligible security-quarters). These are coverage diagnostics, not target counts. FDATE is a vendor-file date, distinct from the report date and public release date; 39,176 first-file positions have FDATE in a later quarter than RDATE, and later-file timing is recorded separately. Ownership follows RDATE for fiscal-year alignment.

### Estimation and Table 5 timing

Four conventional OLS first stages regress ABACC, SMOOTH, FREQ and DISCIND on LEV, BM, STCLAIM, DCAPITAL, LnSALES, quarterly CFO volatility, ROA, all eleven governance terms (including MGR and AUDEXP), and two-digit SIC/year indicators. Table 3 is exported as a supporting table. For Table 4, the predicted governance component is the sum of the eleven governance coefficients times their corresponding variables; economic controls, intercept, fixed effects and residual are excluded. The eight baseline second stages are conventional OLS with the appropriate three-year future outcome, predicted governance component, prior risk, prior performance, LnSALES, and SIC/year indicators. Each Table 4 export also shows the independent p.20 STCLAIM, p.23 CEO-wealth/AUDEXP, and XRD/LIFR zero-proxy sensitivities.

The final Table 3 sample has 943 firm-years from 422 firms, and all four Table 3 fits and all eight Table 4 second stages use that common sample. For each Table 5 target, the governance first stage and predicted score/quintiles are estimated on the full Table 3 sample before return-link screening. The `gvkey × year` scores are linked to monthly return rows with an explicit one-to-many frame link and match assertion. End-window returns link to 893 firm-years and the earlier timing to 899. Their native return grids contain 32,148 and 32,364 rows across 72 calendar months, with 754 and 220 missing security-month returns. No monthly row lacked its full-sample sort; all 144 cohort-month cells in each timing have nonempty Q1/Q5 legs and complete factor/hedge inputs after aggregation. A separate linked-only sort sensitivity re-estimates governance coefficients and quintiles after the respective return-link screen and reports both linked timing fits. For the primary Table 5 timing, scores are formed at the end of each three-year discretion window, with CRSP monthly returns beginning April after that window for 36 months. The fifth-minus-first predicted-discretion quintile return is equal-weighted within each leg. The four cohorts yield 144 stacked cohort-month observations before overlap averaging. The build also exports (i) an unweighted calendar-month average and (ii) a calendar-month fit weighted by the number of contributing cohorts. With shared factor vectors, the weighted calendar-month slope is an algebra check on the stacked slope up to rounding; standard errors and R-squared need not match. The average series has at most 72 distinct calendar months. An earlier formation/read window is separately reported as a look-ahead timing sensitivity because the discretion measure is not yet observed then.

The `descriptive` firm-year table summarizes the 943-row Table 3/Table 4 sample. The Table 5 descriptive tables summarize each time-series estimation sample before its regression N and fit statistics.

Factor files store fractions. The regression uses factor variables multiplied by 100 so slopes are expressed per percentage point while the hedge return stays decimal; converting those slopes to fractional-factor units multiplies them by 100. Alpha, t-statistics and R-squared are unchanged by that factor-unit conversion. UMD is a local momentum proxy. The paper specifies a past-winner minus past-loser window from m−7 through m−1; the assigned monthly factor file does not identify that exact construction or vintage, so this is stated as a proxy rather than silently equated to it.

## Evidence cautions

The paper’s Table 5 F and adjusted-R-squared pairs imply exactly 144 observations with four nonconstant factors under conventional intercept OLS, even though four 36-month overlapping cohorts average to at most 72 calendar months. The results report both interpretations. The Table 5 intercept row is ambiguous; p.32 prose gives t signs −0.49, 1.46, 0.31 and 0.91, while the printed row has a conflicting/unclear alignment. Estimates are reported as fit; no alpha is reassigned to remove that conflict. Table 1C reports BONUS mean/median .156/.107 and EXOPT .288/.217 (p.15), while p.23 prose reports .102/.033 and .195/.065. Both readings are retained as benchmarks; neither is used to tune the CEO-wealth construction.

The published Table 4 has 32 coefficient/t-statistic pairs that match its printed values. Its OLS adjusted-R-squared/F pairs at N=3,154 imply 58 nonconstant dimensions, consistent with four named regressors plus industry and year indicators. The printed LnSALES value 0.00 with t=7.77 is not interpreted as an exact zero. Table 1’s FUTROA mean 0.168, SD 0.095, median 0.058 and Q3 0.099 cannot all describe one distribution; its FUTRET Q1 1.160 is above the reported median 0.162. Those reported inconsistencies are preserved as cautions rather than targets for tuning.

## Portable replay

Use a clean copy of this attempt as the working directory. Keep `build.sas`, `design.md`, `stata.ipynb`, and `submission.json` at its root. Before replay, create the exact writable directories used by the build and handoff: `mkdir -p data/main data/returns tables runtime/saswork runtime/sasuser .work`. These include the parent folders for both Stata `.dta` outputs and SAS work directories. Do not copy native data or logs into public source-control areas.

Set these variables in the local shell without writing private input locations into the notebook:

| Environment variable | Value |
| --- | --- |
| `ACCTREPL_INPUT_1` … `ACCTREPL_INPUT_10` | Full local file path for each source in the input table, in order |
| `ACCTREPL_SAS` | Local SAS 9.4 executable |
| `ACCTREPL_STATA` | Local Stata 18 executable |
| `ACCTREPL_ADO` | Project ado resources root. From an installed attempt under `output/reproductions/packages/<paper_id>/attempt_<nn>`, use `../../../resources/ado`; from a private clean copy, use the full path to this checkout’s `output/reproductions/resources/ado`. |

From the clean-copy working directory, run the native SAS build:

```sh
"$ACCTREPL_SAS" -nodms -noterminal -work runtime/saswork -sasuser runtime/sasuser -rsasuser -memsize 16G -sortsize 2G -sysin build.sas -log runtime/build.log -print runtime/build.lst
```

Then, in Stata 18 with the same working directory, perform the direct SAS-to-Stata handoff:

```stata
version 18
set more off
import sas using "data/main.sas7bdat", clear
assert _N > 0
isid gvkey year
save "data/main/reg.dta", replace
import sas using "data/returns.sas7bdat", clear
assert _N > 0
isid gvkey year early cal
save "data/returns/reg.dta", replace
```

Open `stata.ipynb` in a Stata-capable notebook with the clean-copy directory as its working directory. Run the cells in order: Table 4 panel A, Table 4 panel B, the four Table 5 columns, the Table 3 supporting regressions, and the descriptive table. Each cell sets Stata 18, adds `ACCTREPL_ADO`, loads its own `reg.dta`, and writes `.md`, `.rtf`, `.csv`, and `.tex` exports below `tables/`; Table 4 panels include the p.20, p.23, and zero-proxy alternatives on the common 943-row sample. Each Table 5 cell also writes separate `estpost` descriptive tables for its actual stacked end-window sample (144 cohort-month rows), unweighted calendar-month averages (72 unique months), frequency-weighted calendar-month fit (72 rows with weights totaling 144), and early look-ahead sample (144 cohort-month rows). Required software is SAS 9.4 and Stata 18 with the `estout` commands (`esttab`, `estpost`, `estadd`) available on Stata’s standard ado path; cells also append `ACCTREPL_ADO` to expose the project’s pinned ado resources. The SAS build uses native procedures only.
