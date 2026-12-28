# Design and reconstruction notes

## Source and sample

The article is Ahmed and Duellman (2013), *Managerial Overconfidence and Accounting Conservatism*, pp. 7–13 and the regression tables. The reconstruction follows the original 1993–2009 fiscal-year period. The main specifications use the 1996–2009 S&P 1500 annual-member population; 1993–1995 S&P 500-only observations are retained in the handoff as a separate early-period flag and are not pooled into the main estimates.

`COMP.FUNDA` is restricted to INDL/C/D/STD/USD and one eligible record per GVKEY/fiscal year. The construction reads 1986–2010 so that the 1987–1992 observations and further prior history can supply annual lags, rolling measures, and broad auxiliary populations. It does not impose the earlier 1988 probe boundary. The pinned French 48-industry SIC file (SHA-256 `f37edffc024fe7b91b794dd933244430da2de212df2549dc448c0dfcca45d740`) contains one `Siccodes48.txt` member, 598 SIC intervals and 48 groups; the SAS build checks both counts and uses every interval for FF48 benchmarks. Data screens and final-year membership are applied after lag construction.

Membership is measured at the last observed cross-sectional SEC_SPIND trading date in a calendar year through 2001 (500 only in 1993–1995; 400/500/600 from 1996). For 2002–2009, the RiskMetrics `INDEXNAME` and `MEETINGDATE` fields identify the annual index. The issuer mapping uses dated MSENAMES NCUSIP and dated CCM LC/LU P/C links. Exact 8-character issuer matches are primary; the unique dated six-character issuer fallback is used only when no exact match exists. Conflicting index assignments and ambiguous issuer mappings are excluded.

CEO rows require one `CEOANN='CEO'` record for the firm-year, a nonmissing current exercisable-option count, and a continuous CEO identity through the full fiscal year. An observed `BECAMECEO` after the previous fiscal close or `LEFTOFC` before the current fiscal close disqualifies that row. If either date is absent, the annual CEOANN designation is treated as continuing for that boundary; the count of such rows remains visible in the SAS aggregate diagnostics. Current estimation rows must pass the full-year CEO screen. Adjacent-year overconfidence lags require the same GVKEY and ExecID; the prior-year record is not separately restricted to full-year CEO status. Direct ownership is `SHROWN_EXCL_OPTS_PCT/100`; implied ownership is `SHROWN_EXCL_OPTS/(1,000×CSHO)` after checking the reported and count bases. The coverage sensitivity fills a missing direct percentage only with an implied value in [0,1]. Option values and counts form the Holder67 ratio. The primary Holder67 indicator begins in the first of at least two distinct qualifying years; second-year onset and one-year onset are separately retained alternatives.

Purchase trades use TFN `TRANDATE` within the fiscal-year interval, CEO role/date/name checks, TFN `CUSIP6+CUSIP2` matched to dated NCUSIP and CCM, and `SHARES_ADJ`. `CUSIPX` is not part of the issuer key. Purchases are positive and sales negative; option-sale records are excluded. The CEO-year rank is formed in the broad linked CEO transaction population before final index and model restrictions. The purchase proxy requires both a top-quintile net adjusted-purchase rank and a split-consistent increase of at least 10% over the same CEO’s prior-company share base. Unmatched and ambiguous CEO links remain missing, never zero trades. Raw-share ranks, alternate normalized-name hits, and adjusted-share denominator coverage are reported as separate checks.

## Variable construction

The Table 4 outcome is `IB/lagged ME`. The fiscal-year return is the CRSP monthly buy-and-hold return over months +4 through +15 after the prior fiscal close. Months +5 through +16 are retained as a timing alternative. Control variables (CEO ownership, MTB, leverage, size) are year-specific decile ranks formed in the broad unique-CEO/nonfinancial population with an observed exercisable-option count, before index and current-year tenure screens, and then lagged one fiscal year; litigation is lagged as a probability and is not ranked. Firm and fiscal-year fixed effects are included with two-way clustering by firm and year.

The Table 5–7 regressions use current C-Score, Con-ACC, or the CFO-minus-earnings skewness proxy. Their Eq. (6) controls are current direct CEO ownership, MTB, total liabilities/assets (`LT/AT`), log total assets, current litigation probability, sales growth, observed R&D plus advertising/sales, CFO/average assets, and log-sales dispersion over t−5 through t−1, with firm and year fixed effects. C-Score is estimated in broad annual cross-sections from `IB/lagged ME`, negative-return and return terms, and their size/MTB/total-debt-leverage interactions. Its Eq. (5) leverage input is total debt `(DLC+DLTT)/AT` (p. 10); this differs from the Eq. (6) control, Compustat total liabilities `LT/AT` (pp. 9, 13). Years with undefined C-Score inputs are omitted. Con-ACC is the negative mean of `(IB−OANCF+DP)/average assets` in t−3 through t−1. The primary skewness measure is the current standardized cube over the five consecutive years t−4 through t, with CFO and earnings divided by year-end total assets, following the detailed p. 11 definition. Table 1's p. 13 footnote instead says all variables are deflated by average total assets; average-assets-scaled skewness is retained as an alternative to expose that source conflict. Conventional five-year sample skewness is also retained as an alternative. Log-sales dispersion uses t−5 through t−1. Annual lags and rolling histories are constructed before member-year selection.

Litigation probability follows Kim and Skinner (2012), JAE 53, 290–310, the original W3125372543 pp. 12, 13 and 19, and the prepared field/timing checks. Monthly returns, volatility, skewness and adjusted turnover use the fiscal-year window after the prior fiscal close; monthly market returns are joined on the actual CRSP MSF dates. Beginning shares use the CRSP record for the prior fiscal-close year-month. Monthly turnover is adjusted volume divided by ten times beginning adjusted shares. The appendix turnover coefficient is applied to the ratio at the `/1000` scale; the paper's displayed coefficient convention is retained as a separate calculated variable. A daily-return-moment version uses the same fiscal interval and a daily turnover ratio; it is a frequency sensitivity, not a replacement for the baseline monthly model. The sales-growth term is `(SALE[t−1]−SALE[t−2])/AT[t−2]`.

CAPEX/AT uses lagged assets and is classified above the broad FF48-by-year median; the full-year, option-count-eligible CEO-only median is an alternate benchmark. Overinvestment is the positive residual from annual asset-growth-on-sales-growth regressions by two-digit SIC and year; FF48-by-year is an alternate grouping. These reference populations are formed before the final S&P/CEO/return restrictions, consistent with p. 12 n. 11. R&D plus advertising over sales is calculated on observed inputs in the primary sample; missing XRD/XAD values are not assumed to be zero. Joint expense coverage and a missing-as-zero version are retained for comparison. The coverage sensitivity is labeled separately and pairs missing-as-zero R&D/AD with the valid implied-ownership fallback.

## Estimation and reporting

Each frozen fit is a separate self-contained Stata 18 code cell and loads the same one-row-per-GVKEY/fiscal-year `reg.dta` handoff. Table 4 includes the complete 27-term Eq. (1): Down, BuyHold and the lagged overconfidence indicator with all interactions among those three, plus each of the five lagged controls with Down, BuyHold and Down×BuyHold. Tables 5–7 use the Eq. (6) controls and one lagged overconfidence proxy at a time. `reghdfe` absorbs firm and year effects and clusters by firm and year. Each cell exports the regression result and the actual `e(sample)` descriptive statistics to Markdown, RTF, CSV and TeX. TeX labels escape ampersands and percent signs. Sample sizes in the review are read from the native estimates, not inferred from preliminary SAS counts.

The source does not fully specify how absent XRD/XAD values were treated, some CEO-date gaps, exact tie handling for net-purchase ranks, or every denominator choice. The choices above are fixed before estimation and flagged as best effort where needed; alternatives are compared on their available support without changing the frozen baseline to improve numerical agreement. No source records or issuer/participant-level matches are included in tables or documentation.

## Results, coverage, and sensitivity

The original tables report 14,641 observations for Holder67, CAPEX, and Over-Invest and 12,113 for Purchase. Their R-squared values are 0.457/0.455/0.457/0.462 in Table 4; 0.710/0.725/0.709/0.709 in Table 5; 0.559/0.568/0.551/0.552 in Table 6; and 0.281/0.303/0.275/0.277 in Table 7. The estimates below use materially shorter local complete-case support, so the fit statistics are not same-sample comparisons.

| Table | Proxy | N | R-squared (adjusted) | Focal coefficient (two-way clustered p) |
|---|---:|---:|---:|---:|
| 4 | Holder67 | 6,197 | 0.453 (0.315) | Down × Return × Holder: −0.001 (0.980) |
| 4 | Purchase | 1,548 | 0.547 (0.334) | Down × Return × Purchase: −0.166 (0.297) |
| 4 | CAPEX | 6,099 | 0.456 (0.318) | Down × Return × CAPEX: −0.064 (0.283) |
| 4 | Over-Invest | 6,197 | 0.452 (0.314) | Down × Return × Over-Invest: 0.011 (0.758) |
| 5 | Holder67 | 1,650 | 0.954 (0.940) | Overconfidence: −0.022 (0.753) |
| 5 | Purchase | 393 | 0.967 (0.947) | Overconfidence: 0.271 (0.268) |
| 5 | CAPEX | 1,618 | 0.954 (0.940) | Overconfidence: −0.147 (0.283) |
| 5 | Over-Invest | 1,652 | 0.954 (0.940) | Overconfidence: −0.119 (0.265) |
| 6 | Holder67 | 1,644 | 0.658 (0.549) | Overconfidence: −0.003 (0.646) |
| 6 | Purchase | 391 | 0.728 (0.564) | Overconfidence: 0.014 (0.235) |
| 6 | CAPEX | 1,612 | 0.669 (0.563) | Overconfidence: −0.011 (0.006) |
| 6 | Over-Invest | 1,646 | 0.663 (0.555) | Overconfidence: −0.010 (0.003) |
| 7 | Holder67 | 1,650 | 0.376 (0.177) | Overconfidence: 0.319 (0.205) |
| 7 | Purchase | 393 | 0.484 (0.172) | Overconfidence: −0.244 (0.627) |
| 7 | CAPEX | 1,618 | 0.377 (0.177) | Overconfidence: 0.061 (0.657) |
| 7 | Over-Invest | 1,652 | 0.375 (0.176) | Overconfidence: 0.106 (0.459) |

The principal departures from the article are that the Table 4 three-way coefficient is not significant for any proxy, Table 5 has no significant overconfidence coefficient, Table 6 is negative and significant only for CAPEX and Over-Invest, and Table 7 has no significant overconfidence coefficient. In the paper, the corresponding Table 4 coefficient is negative and significant for Holder67, CAPEX, and Over-Invest; all four Table 5 and Table 6 coefficients are negative and significant; Table 7 is negative and significant for all four proxies. These departures are reported without altering the frozen period or proxy thresholds to chase the published estimates.

The main S&P 1500 handoff has 14,090 member-years. Complete-case counts before `reghdfe` singleton removal, in Holder67/Purchase/CAPEX/Over-Invest order, are Table 4: 6,516/1,844/6,420/6,520; Table 5: 1,801/522/1,768/1,804; Table 6: 1,795/520/1,762/1,798; and Table 7: 1,802/523/1,769/1,805. Final N is in the table above. Table 5–7 attrition is concentrated in observed direct ownership and jointly observed XRD/XAD. Across the full handoff, direct ownership is present in 8,054 rows, implied share-count ownership in 14,746, and the fully observed expense ratio in 3,569; setting missing expense components to zero makes the expense ratio available in 15,145 rows. The share-count implied ownership ratio exceeds one in one row. That value is not used for the fallback, which only fills missing direct ownership with implied values in [0,1]; no cap or recoding is applied to the primary direct measure.

The bounded TFN linkage check yields 7,532 CEO-years with a unique PERSONID after date-compatible issuer and name matching; ten are ambiguous. Failed or ambiguous CEO links stay missing. Purchase fits therefore use only 393 observations in Tables 5 and 7, 391 in Table 6, and 1,548 in Table 4 after complete-case restrictions and singleton removal. Within-firm Purchase variation is sparse: Table 4 has 70 switcher firms among 454 firms; Tables 5 and 7 each have 19 switcher firms (26 Purchase-positive rows), and Table 6 also has 19 switcher firms (26 Purchase-positive rows). The Table 4 complete-case losses arise through lagged broad-population ranks, litigation, complete return windows, CEO option eligibility, and singleton removal.

Supplemental, non-frozen fits are exported separately. Table 4 supplements use common support. For Holder67 onset, the second-year three-way coefficient is 0.010 (p=0.725) and the one-hit three-way coefficient is −0.017 (p=0.684), versus −0.001 (p=0.980) for the primary indicator; all three use N=6,197. For the +5…+16 month return window, the alternative three-way coefficient is 0.055 (p=0.091), versus −0.001 (p=0.979) for the primary window on the common N=6,189. For litigation-model input frequency, the monthly-moment three-way coefficient is 0.041 (p=0.249) and the daily-moment coefficient is 0.031 (p=0.336), both on N=5,235. Table 5 compares the strict Holder67 fit with missing-as-zero R&D/AD and then the valid implied-ownership fallback: N is 1,650, 6,601 and 11,896, with coefficients −0.022 (p=0.753), 0.024 (p=0.668) and 0.147 (p=0.476). Table 6's current-year-inclusive Con-ACC version has N=1,643 and Holder67 coefficient −0.004 (p=0.506), versus −0.003 (p=0.645) on the common support and −0.003 (p=0.646) in the primary fit (N=1,644). Table 7's conventional and average-assets-scaled skewness versions have N=1,650 and Holder67 coefficients −0.062 (p=0.699) and 0.309 (p=0.170), versus the primary 0.319 (p=0.205). Each supplemental model captures and asserts its actual `e(sample)` count; its descriptive statistics are computed on that sample.

All 16 baseline models retain the specified firm/year two-way clustering. Stata applied its Cameron–Gelbach–Miller positive-semidefinite adjustment to the clustered covariance matrix in all 16 baseline logs. There are 13 or 14 fiscal-year clusters across fits, and nine models return a missing overall F statistic. Coefficient-specific p-values are available; inference remains limited by the small number of year clusters and the covariance adjustment. Factor base levels and omitted terms are suppressed in regression exports rather than shown as zero coefficients with undefined p-values.

## Clean-copy replay

The registered native run uses `scripts/reproduction_runs.py` only for the already registered private assignment, which contains its coordinator-provided `work_item.json` and runtime bindings. A public package copy does not recreate that registration. The manual steps below replay the public `build.sas` and `stata.ipynb` from a separate private writable directory without the registered runner.

Copy `build.sas`, `stata.ipynb`, and this design file from the public package into a private writable replay directory. Run each command from that directory so the build and notebook resolve their relative output paths there. Create the needed directories and isolated SAS work locations:

```sh
mkdir -p data/main tables figures .work/sas_work .work/sasuser
```

Substitute your local locations for the `your-local/...` examples. Set `ACCTREPL_SAS_ROOT` to the read-only SAS catalog root, and set `ACCTREPL_SAS`, `ACCTREPL_STATA`, and `ACCTREPL_SAS_AUTOEXEC` to the SAS 9.4, Stata 18, and SAS autoexec files. Bind the input ordinals as follows; inputs 1–11 point to the listed catalog files and input 12 is the pinned crosswalk archive:

```sh
export ACCTREPL_SAS_ROOT="your-local/sas/base"
export ACCTREPL_SAS="your-local/bin/sas_u8"
export ACCTREPL_STATA="your-local/bin/stata"
export ACCTREPL_SAS_AUTOEXEC="your-local/autoexec.sas"
export ACCTREPL_INPUT_1="$ACCTREPL_SAS_ROOT/comp/d_na/funda.sas7bdat"                         # COMP.FUNDA
export ACCTREPL_INPUT_2="$ACCTREPL_SAS_ROOT/crsp/a_stock/msf.sas7bdat"                       # CRSP.MSF
export ACCTREPL_INPUT_3="$ACCTREPL_SAS_ROOT/crsp/a_stock/dsf.sas7bdat"                       # CRSP.DSF
export ACCTREPL_INPUT_4="$ACCTREPL_SAS_ROOT/crsp/a_stock/msi.sas7bdat"                       # CRSP.MSI
export ACCTREPL_INPUT_5="$ACCTREPL_SAS_ROOT/crsp/a_ccm/ccmxpf_linktable.sas7bdat"            # CRSP.CCMXPF_LINKTABLE
export ACCTREPL_INPUT_6="$ACCTREPL_SAS_ROOT/crsp/a_stock/msenames.sas7bdat"                  # CRSP.MSENAMES
export ACCTREPL_INPUT_7="$ACCTREPL_SAS_ROOT/comp/execcomp/anncomp.sas7bdat"                  # COMP.ANNCOMP
export ACCTREPL_INPUT_8="$ACCTREPL_SAS_ROOT/tfn/insiders/table1.sas7bdat"                    # TFN.TABLE1
export ACCTREPL_INPUT_9="$ACCTREPL_SAS_ROOT/comp/d_na/security/sec_spind.sas7bdat"           # COMP.SEC_SPIND
export ACCTREPL_INPUT_10="$ACCTREPL_SAS_ROOT/riskmetrics/directors/directors.sas7bdat"       # RISK.DIRECTORS
export ACCTREPL_INPUT_11="$ACCTREPL_SAS_ROOT/riskmetrics/directors/rmdirectors.sas7bdat"     # RISK.RMDIRECTORS
export FF48_ARCHIVE="your-local/Siccodes48.zip" # SHA-256 f37edffc024fe7b91b794dd933244430da2de212df2549dc448c0dfcca45d740
export ACCTREPL_INPUT_12="$FF48_ARCHIVE"
```

The input paths must resolve to the indicated read-only catalog members and the exact pinned FF48 archive. The build checks all twelve paths and checks that input 12 contains 598 SIC intervals in 48 groups. Its output library is the relative `data/` directory, so `data/main.sas7bdat` must exist after the SAS step. Run SAS from the private replay directory with explicit work, SASUSER, log, and listing paths:

```sh
"$ACCTREPL_SAS" -nodms \
  -work "$PWD/.work/sas_work" -sasuser "$PWD/.work/sasuser" \
  -autoexec "$ACCTREPL_SAS_AUTOEXEC" \
  -sysin "$PWD/build.sas" -log "$PWD/.work/build.log" -print "$PWD/.work/build.lst"
test -s data/main.sas7bdat
```

To create the Stata handoff, start the Stata 18 Jupyter kernel in the same directory and run these two commands before the saved notebook cells:

```stata
import sas using "data/main.sas7bdat", clear
save "data/main/reg.dta", replace
```

Start Jupyter from that directory and open `stata.ipynb` with the Stata kernel:

```sh
jupyter notebook stata.ipynb
```

Run the import/save commands in a temporary Stata cell first, then run the saved notebook cells in order. The notebook metadata names the Stata kernel `stata`; select that kernel to run the cells. The notebook loads `data/main/reg.dta` and writes tables to `tables/`, so keep the working directory at the private replay root. The import preserves the source variable names used by the notebook: its initial `rename` commands explicitly normalize `BECAMECEO`, `LEFTOFC`, `OPT_UNEX_EXER_NUM`, and `OPT_UNEX_EXER_EST_VAL`; keep those commands unchanged. After the import/save step, `data/main/reg.dta` must exist before the notebook starts. Confirm Stata resolves `reghdfe`, `ftools`, and the `estout` commands (`esttab`, `estpost`, `estadd`) with `which`; no package installation is part of this replay.
