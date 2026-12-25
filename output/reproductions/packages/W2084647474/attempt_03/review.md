# Independent review: managerial ownership and accounting conservatism

## Scope and source checks

I reviewed both assigned targets, `table2_ceo_ownership` / `table2_model_1` and `table2_top5_ownership` / `table2_model_2`. I checked the frozen inputs and requirements, the predecessor’s SAS and Stata source and aggregate outputs, the current code and native logs, and the original article PDF. The article’s p. 112 ownership definitions identify CEO direct holdings and the direct holdings of the five highest-paid managers; footnote 10 says salary identifies those managers. The p. 113 data discussion defines the 1994–2004 sample and annual buy-and-hold returns. Table 1 Panel A on p. 114 is explicitly the combined “CEOOWN and TOP5 Sample.” Eq. (2), its decile-rank note, Table 2 and its inference note are on pp. 116–117. The p. 115 discussion’s SIC range is used only as the documented LIT sensitivity because the Table 2 note specifies SIC 7370.

The code uses annual Compustat `IB` (A18), `CSHO` (A25), `PRCC_F` (A199), `CEQ` (A60), `DLTT` (A9), `DLC` (A34), and `AT` (A6); the 2004 legacy guide mappings were checked against the physical field definitions and the current catalog. CSHO is in millions of shares and PRCC_F is the actual fiscal-year-end close in dollars and cents; the guide says the fiscal close price is adjusted for splits and stock dividends during the year. Beginning MVE is PRCC_F × CSHO from the prior annual record, in millions of that row’s currency, with the dated positive currency factor applied once where USD market value is needed. The CEO/TOP5 share fraction is `SHROWN_EXCL_OPTS / (CSHO × 1,000)`, using the direct options-excluded share amount and same beginning-year denominator. The reconstructed raw ownership summaries have the expected 0–1 scale. Sparse reported percentage fields are not substituted, and missing holdings are never treated as zero.

The return code compounds monthly CRSP `RET` over the actual adjacent annual DATADATE interval: the first month after the prior annual DATADATE through the current DATADATE month, with all expected months present. It requires a unique dated LC/LU, P/C CCM PERMNO valid for the full interval. This implements contemporaneous fiscal-year returns and does not use post-filing returns. No separate delisting-return field is read; the article does not specify a separate delisting adjustment. The full-period link rule can exclude a firm with a midyear identifier change. These choices are visible in the design and counted in the construction diagnostics.

The whole 23-term Eq. (2) is estimated by 11 annual OLS cross-sections and the coefficient means are estimated with `xtfmb`. A full-rank cross-section has 24 parameters including its intercept. Each baseline and sensitivity has 11 full-rank annual fits. The output’s average adjusted R-squared is the unweighted mean of the same annual adjusted R-squared values, not a pooled statistic. The article specifies Newey–West correction but not the lag; lag 1 is recorded as an assumption. Stata’s displayed p-values are two-sided, whereas the article’s note makes tests one-sided for predicted signs. The `xtfmb, lag(1)` overall F display is not interpreted because the installed command leaves off-diagonal HAC covariances zero for joint inference.

## Repair to the baseline sample and ranks

The predecessor estimated the CEO model on a CEO-only sample (mean annual N 1,442.5) and the TOP5 model on a smaller TOP5 sample (mean annual N 984.3). That does not match the paper’s common Table 1 sample label or Table 2, which reports average N 1,344 for both models. This attempt uses the common complete-case cohort: both direct CEO and TOP5 ownership are observed along with NI, RET, beginning controls and LIT. The TOP5 screen requires a unique CEO among the salary-ranked five and observed direct shares for all five, so its eligibility also provides CEO ownership. Both baseline models therefore have identical rows and annual N. Ownership and controls use common annual ownership/control-eligible rank cutoffs; fit-complete-case cutoffs are also reported on the same estimation rows, as required by the reviewed preparation notes.

Other repairs are limited to verified defects. MB is calculated as beginning local-currency market value divided by same-period CEQ, since the same dated FX multiplier cancels; this avoids requiring a conversion rate for a ratio that does not need one. The first build’s price diagnostic counted SAS numeric missing values as less than zero. I corrected the test to require a nonmissing price before counting negatives; the final diagnostic finds zero nonmissing negative and zero nonmissing zero PRCC_F values. I also fixed a comma in an `esttab` descriptive label that split one CSV field and added explicit labels for the salary and salary-plus-bonus focal interaction rows. The paper provides no basis for trimming or winsorizing, and the final code applies neither.

The changes do not alter the reviewed ownership field or add a fitted sample based on reported N. The salary-plus-bonus ranking (`EXECRANKANN`) remains an alternative only. Its salary and bonus estimates are compared on the same rows and control-rank universe. The current-SIC versus historical-SIC discrepancy is handled as a same-row sensitivity; neither variant replaces the frozen baseline.

## Construction, coverage and annual N

The native SAS build retained 142,917 annual FUNDA rows after the frequency/population screen, with zero ambiguous GVKEY–FYEAR rows, 122,488 adjacent-year pairs, and 121,184 final distinct candidate GVKEY–FYEAR keys. CRSP PERMNO–DATE duplicates were zero. The CCM history contains 6,383 special `.E` link ends, no ordinary missing link ends and no missing link starts; `.E` is treated as open. The code excludes multiple distinct valid PERMNOs and counts those link patterns. The annual CRSP window requires the full expected monthly return sequence. Current screened CAD and USD annual records have no missing positive USD conversion factor.

The final common complete-case cohort has 10,827 firm-years, average annual N 984.273, compared with the article’s total 14,786 and average N 1,344. Reconstructed annual N is:

| Outcome year | Paper N | Reconstructed N |
| --- | ---: | ---: |
| 1994 | 959 | 683 |
| 1995 | 1,275 | 924 |
| 1996 | 1,371 | 990 |
| 1997 | 1,338 | 965 |
| 1998 | 1,343 | 993 |
| 1999 | 1,352 | 991 |
| 2000 | 1,380 | 1,029 |
| 2001 | 1,435 | 1,039 |
| 2002 | 1,451 | 994 |
| 2003 | 1,465 | 1,074 |
| 2004 | 1,417 | 1,145 |

The reviewed source check finds only 729 ownership-year 1993 firm-years with a unique CEO and five salary-ranked executives whose direct share amounts are all observed, before accounting and return screens. This is already below the article’s 959 first-year count. The lower common N is consistent with the measured all-five direct-share coverage gap; no individual input has been filled or imputed. The observed coverage gap explains the sample shortfall, but it does not by itself explain the coefficient magnitude or fit differences. Current-vintage effects are not asserted without evidence.

Table 1 descriptives use the same 10,827 observations as both baseline models. CEO raw direct ownership has mean/median/p90 0.025/0.003/0.078 versus 0.030/0.004/0.094 in the paper; TOP5 is 0.040/0.008/0.125 versus 0.045/0.009/0.138. Beginning MVE is USD millions: mean 5,986 and median 1,338 versus 5,984 and 1,216. NI (IB over beginning MVE) has mean/median/SD 0.028/0.055/0.214 versus 0.033/0.054/0.111. RET has mean/median/SD 0.183/0.116/0.582 versus 0.163/0.107/0.494. Market-to-book mean/median/SD/p90 are 3.222/2.229/14.936/6.262 versus 3.075/2.221/3.052/5.945. Leverage means are 0.236 and 0.237; LIT means are 0.219 and 0.220. Ownership and MVE scale checks are close but lower in the current common cohort. NI and market-to-book have substantially wider standard deviations. Because the paper does not report trimming or winsorization, those observations were retained; the dispersion is documented rather than used to choose a different sample or transformation.

## Estimates and interpretation

The Table 2 focal coefficient is `RET × NEG × OWN`, with predicted negative sign. OWN is a decile rank scaled to [0,1]; RET and NI are fractions. The CEO baseline estimate is −0.06850 (SE 0.07235, t −0.95, two-sided p .366), compared with −0.051 and t −2.77 in Table 2. The sign agrees and the coefficient is nearer the printed magnitude after putting both fits on the shared sample, but the reconstructed CEO estimate is not statistically distinguishable from zero under the stated lag-1 inference. For a predicted negative sign, its one-sided p-value is about .183.

The TOP5 baseline is −0.26752 (SE 0.09716, t −2.75, two-sided p .020), compared with −0.090 and t −2.49 in Table 2. The sign and two-sided evidence are consistent with the paper’s direction, while the coefficient magnitude is about three times as large. Its one-sided p-value for the predicted negative sign is about .010. Mean adjusted R-squared is 0.231 for CEO and 0.233 for TOP5, both below the reported 0.34. The coefficient means are not pooled-OLS estimates.

The fit-complete-rank sensitivity gives CEO −0.06528 (SE 0.07308, t −0.89, p .393) and TOP5 −0.25174 (SE 0.08705, t −2.89, p .016), leaving the respective interpretation unchanged. Adding SIC 7371–7374 gives CEO −0.08095 (SE 0.06157, t −1.31, p .218) and TOP5 −0.27355 (SE 0.08580, t −3.19, p .010). Within the 10,767-observation TOP5 salary/bonus common cohort, salary-rank ownership gives −0.25187 (SE 0.09096, t −2.77, p .020); salary-plus-bonus ownership gives −0.25895 (SE 0.08443, t −3.07, p .012). Rank and LIT definitions do not account for the large TOP5 coefficient gap. These checks were run on the stated common observations and were not chosen by coefficient proximity.

Both assigned fits executed successfully and retain the original IDs. Remaining qualifications are the all-five direct-share coverage shortfall, the unreported Newey–West lag, and the article’s unreported details for rank-cutoff construction, exact tie handling, link transitions, and separate delisting-return treatment. These limitations are distinct from execution: the two regressions ran for all 11 years and their results are fully reported.

## Presentation label and benchmark check

Table 2 Model 1 uses CEO ownership, OWN = RCEOOWN; Model 2 uses TOP5 ownership, OWN = RTOP5. The first “Paper SIC set” columns remain the two baselines, and both use the same `common_ok` firm-year cohort. Table 2 p. 117 reports average N 1,344 and average adjusted R-squared 0.34 for each model; the focal RET × NEG × OWN estimates are −0.051 (t = −2.77) for Model 1 and −0.090 (t = −2.49) for Model 2. These remain the comparison benchmarks.

The four wider-SIC labels match the existing `lit_alt` terms: NEG × LIT and RET × LIT for each ownership model, with SIC 7370–7374. `tc_mb`, `tc_lev`, and `tc_size` are the MB, LEV, and SIZE decile-rank controls from the salary common cohort used in the salary and salary-plus-bonus sensitivity columns. I changed these seven Stata variable labels only. The registered Stata rerun completed all analysis cells. The required label comparison found seven requested labels changed across four CSV exports; all 762 nonempty numeric cells and all other row labels remained unchanged, and the source and data were unchanged. A row-level check also confirmed that the coefficients and parenthetical p-values for every repaired row match across CSV, Markdown, RTF, and TeX.
