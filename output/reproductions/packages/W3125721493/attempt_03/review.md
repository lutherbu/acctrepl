# Independent original-period review

## Scope and sample

I checked the source paper (PDF pp. 4–6, 9, 13–19, and 25), the registered work item, the predecessor’s construction, the signed SAS output, the refreshed Stata run, and all five table exports. The `build.sas`, preparation record, and sample declarations are unchanged from attempt 02; the runner verified reuse of its SAS handoff. Stata was rerun in attempt 03 to bind the outputs to this assignment. The current validation passes all 12 assigned result scopes.

The paper’s sample is 35,950 firm-quarters from 3,649 firms over fiscal 1993–1999 (Table 1 note, PDF p. 6). The reconstruction retains that period and the paper’s SIC exclusions and produces 44,995 complete firm-quarters from 4,292 firms: 9,045 more firm-quarters and 643 more firms. Candidate firm-quarter keys are unique. The available data do not identify a unique cause of the difference. This corrects the initial design’s lower-N expectation as a reporting update; the registered sources, definitions, sample period, and screens remain as executed. The two timing-definition variants below use a 44,993-row common-support sample.

Table 4 descriptive comparisons also differ. For example, reconstructed NOA is 2.494 (SD 2.134), compared with 2.66 (2.63) in the paper; SHARES is 68.729 (138.805), compared with 60.69 (116.70); BIG5 is 0.901, compared with 0.97; DOWN REV is 0.379, compared with 0.23; and ROE is 0.034 (0.058), compared with 0.08 (0.27). Reconstructed PB (3.434), analyst count (6.578), PREV MB (0.726), sales growth (0.254), and MKT CAP (6.420) are closer to the published means. The paper’s Table 4 ΔROE statistics use its note’s q−1 definition, while the prose baseline here uses q−4, so those entries are not direct comparisons. The remaining differences are retained and not explained by matching estimates.

## Construction and units

The 1993–1999 analysis uses fiscal-quarter keys and explicit q−1 and q−4 joins, so gaps in the quarterly series remain missing rather than shifting observations. Actual EPS is the first dated I/B/E/S observation for each ticker-period. The selected consensus is the latest summary strictly before the actual announcement date, with matching forecast period end and Compustat date. Same-day summaries are excluded because intraday availability is not known. Score-1 ticker-to-PERMNO links and date-valid CRSP/Compustat links are used; ambiguous links and multiple tickers per firm-quarter are excluded from the complete-case sample. Historical SIC drives both the sample exclusion and litigation-risk indicator.

The source defines SHARES as weighted-average common shares during the quarter. The build uses Compustat CSHPRQ for that variable, in millions. It uses CSHOQ, also in millions, with quarter-end PRCCQ for market value and PB. These are different share measures with the roles the source describes. No additional split multiplier is applied. The I/B/E/S EPS product’s company-basis split convention is retained.

The source has two timing conflicts. The research-design prose defines ΔROE using q−4, while the Table 4 note says q−1. The prose defines DOWN REV through the current earnings announcement, while the Table 4 note says through quarter end. The baseline follows the prose. Each alternative was run separately on the same 44,993-row common-support population. The k=0 NOA coefficient is −0.03304 in the common-support prose baseline, −0.03398 with q−1 ΔROE, and −0.03496 with quarter-end DOWN REV. These alternatives leave the main NOA estimate close to the baseline and do not account for the larger differences from the published coefficients.

For EPS, actual and forecast currencies must agree. CAD actuals and forecasts use a common USD-per-CAD factor on the actual announcement date before penny rounding; USD values pass through. For non-USD market value, `COMP.G_EXRT_DLY` is an additional catalog-authorized source beyond the initial preparation inputs and is listed in `submission.json`. The factor is GBP-to-USD divided by GBP-to-reporting-currency, which gives USD per unit of reporting currency. EPS uses the announcement date; market value uses Compustat DATADATE. All 11,376 positive CAD market-value rows in the support check had unique same-date GBP/USD and GBP/CAD quotes. In the matched-currency EPS support before the final complete-case screen, all 369 CAD rows had usable announcement-date quotes and 112,833 USD rows passed through with factor one. PB and other same-quarter ratios remain in their common currency.

NOA uses q−1 balance-sheet items and q−1 sales; SALES GRW compares q with q−4 only when CURCDQ agrees across periods. ROE uses q income and q equity. DOWN REV requires a same-analyst, same-product decrease in the interval after the q−1 earnings announcement and before the q announcement; no relevant detail history is not coded as zero. The annual auditor measure is Compustat AU, not AUOP, with time-aware family treatment for the 1989 and 1998 mergers. Annual AU cannot identify within-year auditor changes, and code 9 remains a pooled “Other” category rather than evidence of a continuing firm relationship. The Compustat North America User's Guide (2003, printed pp. 26–28, PDF pp. 207–209) distinguishes AU from AUOP, identifies code 0 as unaudited, and describes code 9 as pooled Other.

## Auditor coding and coverage

The final SAS listing shows 47,325 firm-quarters complete on the non-auditor inputs before auditor-code eligibility. Across 1993–1999, 1,369 period rows have AU=0 and 32,661 have AU=9. Among the 47,325 otherwise complete rows, five have AU=0 and 490 have AU=9. The merger-aware baseline includes 44,995 rows. Counting AU=0 as non-Big-5 raises eligibility to 45,000, five more rows; treating AU=9 as missing lowers it to 44,505, 490 fewer rows. These checks measure sample eligibility only. No separate coefficient estimates were run for the code-0 and code-9 alternatives.

The strict named-code field codes AU 1, 4, 5, 6, and 7 as Big 5, treats AU 2, 3, 8, and 9 as non-Big-5 in every year, and leaves 0, blank, and 10–27 unavailable. It differs from the merger-aware baseline for 10 of 44,995 main-sample observations, with the baseline BIG5 value changing from 1 to 0 under the strict coding. The same 10 differences appear among 44,993 common-support observations used for the timing comparisons. This is a coding check only; it does not estimate a separate coefficient effect. The 44,993 common sample is the timing-comparison sample and remains distinct from the main 44,995-row eligibility sample.

## Joint model and inference

The eleven outcome levels imply ten cumulative equations, all estimated in one unconstrained generalized ordered-logit fit. The event at cutoff k is `SURPRISE ≥ k`; equation 1 maps to k=−4, equation 5 to k=0, and equation 10 to k=5. Equation 5 supplies Panel A and Panel B’s k=0 result. The current fit has 140 coefficient columns: ten cut intercepts and thirteen slopes at each of ten cutoffs. It includes all observations and uses firm-clustered robust inference with 4,292 clusters.

The installed project ado identifies `gologit2` 3.2.8. Direct original-unit estimation did not converge within 300 iterations, so the current call uses algebraically equivalent units: SHARES divided by 100 and ROE and ΔROE multiplied by 100. The same sample, likelihood, predictions, tests, and odds changes are preserved; reported raw slopes are mapped back to original units. The current native log converges at iteration 9 with the default convergence tolerance using `technique(nr 6 bfgs 8)` and `showtolerance`. No constraints, dropped controls, forced estimates, or tolerance changes were used.

The 13 reported proportionality checks are 9-df joint Wald tests of each slope’s equality over the ten equations, using the fitted firm-clustered covariance matrix; the intercept is excluded. This is a joint covariance-based implementation of the paper’s Brant tests. The published test statistics and this implementation differ as shown below.

| Variable | Reconstructed χ²(9) | p | Paper χ²(9) |
|---|---:|---:|---:|
| NOA | 15.057 | .089 | 30.73*** |
| SHARES | 8.924 | .444 | 47.37*** |
| BIG5 | 12.920 | .166 | 12.68 |
| PB | 124.395 | <.001 | 289.65*** |
| LTGN RISK | 36.586 | <.001 | 198.16*** |
| ANALYSTS | 73.929 | <.001 | 95.44*** |
| PREV MB | 290.557 | <.001 | 554.33*** |
| CV FORECAST | 1023.311 | <.001 | 1,580.36*** |
| DOWN REV | 153.342 | <.001 | 229.10*** |
| SALES GRW | 47.349 | <.001 | 92.13*** |
| ROE | 105.498 | <.001 | 493.25*** |
| ΔROE | 6.601 | .679 | 77.42*** |
| MKT CAP | 30.045 | <.001 | 42.05*** |

Panel B effects use `100 × (exp(sⱼβⱼₖ) − 1)`, with the estimation-sample SD for continuous variables and a 0-to-1 change for indicators. These are percentage changes in odds, not probability-point effects. The supplemental coefficient table reports the underlying slopes and their clustered inference in original units. At k=0, reconstructed raw coefficients and odds changes versus the paper are: NOA −0.033/−6.799% versus −0.031/−7.7%; SHARES −0.001/−12.999% versus −0.001/−11.3%; BIG5 0.153/16.525% versus 0.013/1.3%; PB 0.029/9.670% versus 0.026/9.7%; LTGN RISK 0.099/10.414% versus 0.030/3.0%; ANALYSTS 0.028/14.980% versus 0.008/3.6%; PREV MB 0.940/156.056% versus 1.004/172.9%; CV FORECAST −0.323/−8.913% versus −0.244/−9.9%; DOWN REV −0.790/−54.633% versus −0.594/−44.8%; SALES GRW 0.735/36.217% versus 0.606/28.9%; ROE 4.824/32.233% versus 0.228/6.4%; ΔROE 0.715/7.258% versus 0.156/4.7%; and MKT CAP 0.157/29.102% versus 0.156/28.4%. The k=0 NOA effect is negative and significant, but NOA is not significant at k=−4 or k=−3 in this fit; the source reports it significant at all ten cutoffs.

The paper labels the fit statistic “Maximum likelihood R²” without specifying its formula. I treat Cox–Snell `1 − exp(−LR/N)` as the supported interpretation because the paper’s LR=8,105.61 and N=35,950 give 0.202, which rounds to its reported 0.20. For this reconstruction the full and intercept-only models both use exactly N=44,995; LR=11,232.921 and Cox–Snell R²=0.221. The separate McFadden pseudo-R² is 0.05784. The table label is not evidence that the authors explicitly stated the Cox–Snell formula.

The source uses one-sided tests for signed predictions and two-sided tests otherwise; it also marks significant effects opposite to the predicted sign. The template exports use two-sided p-values throughout. I added star legends and noted this difference in the coefficient and effect tables. No source-style opposite-sign marker is applied.

## Probability limitation and deliverables

The unrestricted fit has at least one negative fitted probability for an unobserved outcome in 90 of 44,995 observations. No fitted probability exceeds one, and every observation’s probability for its recorded category is nonnegative and at most one. These cases remain in the sample. This limitation is recorded in the design and submission.

All five tables have Markdown, RTF, CSV, and TeX exports (20 files). I checked their presence, file structure, labels, threshold order, and reported N. The supplemental coefficient-inference table is included in all four formats. The inference tables state their two-sided star thresholds, parenthetical p-value meaning, and the difference from the paper’s one-sided convention. The reporting correction leaves the fitted models unchanged. All 20 refreshed exports match the predecessor byte-for-byte. The native Stata run and `validate --with-results` both pass. The assignment is ready for local acceptance.
