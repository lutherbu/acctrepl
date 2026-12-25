# Independent review of Table 5, Panels A and B

## Sources and scope

I reviewed the full-specification quarterly and annual return fits in Table 5, using the original article's physical PDF pages 6–10 and 22–25, the frozen preparation record, `build.sas`, the four Stata cells in `stata.ipynb`, native SAS/Stata output, and all exports under `tables/`. The requested scopes are 90 quarterly cross-sections for 1982Q2–2004Q3 and 84 rolling quarterly cross-sections for 1983Q1–2003Q4.

Section 3 on p. 6 defines quarterly breadth change as the change in the proportion of 13F filers holding the security, divided by starting filers, and restricts the measure to filers observed at both endpoints. The same section defines size-adjusted return on p. 7 as the security return minus its size-matched portfolio return. The Table 5 note on p. 23 reverses the return subtraction and says to multiply breadth by 100. The discussion on pp. 24–25 interprets the negative current-breadth and current-breadth-by-risk coefficients as support for P2 and P3, consistent with the p. 7 return definition. The prose on p. 24 also treats a breadth change of 0.01 as attracting one percent of existing investors, supporting the fractional breadth scale. Both table-note alternatives are retained and reported.

## Repair and construction checks

The predecessor used portfolio return minus security return as its primary dependent variable. I corrected the Stata cells to use security minus portfolio as primary and kept the Table 5-note direction as the opposite-sign sensitivity. The SAS handoff, input set, sample membership, quarterly timing, controls, and lag/lead regressors were unchanged. Each sign pair uses the same complete-case indicator and identical regressors, so its coefficients and signed t-statistics reverse while N, R-squared, and absolute t-statistics remain unchanged. The choice follows the article's definition and interpretation, not the relative fit to published coefficients.

For 13F holdings, `build.sas` takes the earliest `FDATE` for each manager and report date, retains the positions in that file, and matches the first eight CUSIP characters to date-valid `CRSP.DSENAMES.NCUSIP` at `RDATE`. Ambiguous CUSIP-date mappings and PERMNO-quarter keys with multiple CUSIPs are dropped; unlinked positions are not set to zero. For each breadth interval, the numerator and starting denominator use only managers with reports at both endpoints. A manager with supported endpoint coverage but no positive position in the security contributes zero holdings. Annual changes are measured from t−8 to t−4, t−4 to t, and t to t+4, once each quarter, and the future outcome is the next twelve monthly returns.

The size-decile benchmark is formed at the predictor-quarter end from NYSE/AMEX common stocks. The target security retains that formation-quarter decile, whose next three or twelve monthly returns are value-weighted and compounded. The primary firm return is compounded over the same months. Daily risk uses decimal CRSP `RET` minus the French daily industry return converted from percentage units by dividing by 100. Daily squared excess returns are summed within month and across the prior three or twelve months before taking the square root. Each quarterly cross-section ranks eligible CRSP common stocks into ten groups, normalized to [−0.5,+0.5]. The final models use rank units, not raw volatility units.

Aggregate SAS diagnostics show 113,440 first-file manager-quarter records including the 1981 lag lookback, 29,485,152 deduplicated positive manager-quarter-CUSIP keys, and 29,082,532 uniquely linked keys. The 3,072,641 pair-security keys have no duplicates; the common-manager and all-start breadth joins each match that support without missing pairs. The final table has 563,625 rows and 563,625 distinct PERMNO-quarter keys, with no join expansion. The full requested 90 and 84 quarters remain present. Native Stata fit logs report 90 and 84 time periods. Baseline complete-case totals are 498,430 observations in Panel A and 368,004 in Panel B; the main model N is exactly those totals (mean 5,538.111 and 4,381 per quarter), and each descriptive table has the same respective count. The native logs retain all 90 and 84 fit periods; no baseline observations are lost to model estimability or a second-stage screen.

## Estimates and comparison

The primary regressions use fractional breadth and returns in decimal units. Stata reports two-sided p-values; the article reports t-statistics and does not state sidedness. The main fitted N is 5,538.111 per quarter in Panel A and 4,381 in Panel B, versus published averages of 4,010 and 2,977. Those are 38.1% and 47.2% larger. Panel A's 498,430 total observations also exceed the article's Table 1 total of 457,651 quarterly observations across the broader 1982–2004 sample. This is a material membership difference. TFN.S34 is not certified as the study's CDA/Spectrum history. The paper describes Form 13F reporting as required for institutions with more than $100 million under discretion (p. 6), but the extract is not independently certified against that historical reporter population; no separate asset screen is imposed. The discrepancy cannot be assigned to one screen or vintage. No requested quarter is absent from the fitted windows.

| Panel A term | Published coefficient (t) | Reconstructed coefficient (t; p) |
| --- | ---: | ---: |
| Breadth prior quarter | −0.121 (−0.7) | −0.653 (−3.00; .003) |
| Breadth current quarter | −1.100 (−3.4) | −1.014 (−2.62; .010) |
| Breadth next quarter | 12.307 (11.3) | 14.829 (11.30; <.001) |
| Current breadth × risk rank | −2.341 (−1.9) | −2.078 (−2.13; .036) |
| Next breadth × risk rank | 23.481 (8.8) | 27.003 (9.59; <.001) |

The reconstructed average cross-sectional R-squared is 0.0802 versus 9.8% reported. The current breadth and its interaction have the source-predicted negative signs; the former is significant at 5% and the latter at 5%, while the paper reports t-statistics of −3.4 and −1.9. The prior breadth coefficient and inference differ more sharply from the paper. The leading breadth and interaction have the same positive signs and similar t-statistics.

| Panel B term | Published coefficient (t) | Reconstructed coefficient (t; p) |
| --- | ---: | ---: |
| Breadth prior year | −1.287 (−4.3) | −1.780 (−5.01; <.001) |
| Breadth current year | −2.668 (−4.9) | −2.995 (−5.57; <.001) |
| Breadth next year | 19.969 (11.0) | 25.622 (10.17; <.001) |
| Current breadth × risk rank | −5.350 (−3.4) | −6.082 (−4.29; <.001) |
| Next breadth × risk rank | 36.739 (7.7) | 47.361 (8.41; <.001) |

The reconstructed average cross-sectional R-squared is 0.1634 versus 19.9% reported. Signs and inference for the current breadth effect and interaction match the source's stated results, while magnitudes and fit differ. Panel B annual outcomes are overlapping rolling twelve-month returns, estimated on quarterly dates as the article specifies.

The sensitivity table isolates breadth scaling and return direction on a common complete-case sample that additionally requires the all-start breadth and both alternate risk-rank inputs used by the other sensitivity columns. In Panel A this support has 497,914 observations across 90 fits (mean N 5,532.378), 516 fewer rows than the primary full sample; current-breadth coefficients are −1.015 for fractional breadth and −0.010 for breadth multiplied by 100, with the same t-statistic (−2.63) and p-value (.010). The Table 5-note return orientation gives +1.015 on that same sample. In Panel B the common sensitivity support has 367,638 observations across 84 fits (mean N 4,376.643), 366 fewer than the primary full sample; coefficients are −2.985 and −0.030 (t=−5.56, p<.001), with +2.985 under the opposite return orientation. The current interaction likewise changes from −2.084 to +2.084 in Panel A and from −6.055 to +6.055 in Panel B. The 516/366 row differences come from availability of auxiliary sensitivity inputs, not model estimability; both orientations have identical membership, all 90/84 periods, and identical inference magnitudes.

The all-starting-filer breadth sensitivity weakens Panel A's current-breadth estimate to −0.484 (p=.202), while its Panel B counterpart remains negative and significant (−3.066, p<.001). This does not replace the source-supported common-filer numerator and denominator. The 202412 French archive and header-SIC sensitivities leave the current breadth and interaction estimates close to the primary values. A held-only risk-rank sensitivity is based on a smaller, separately labelled common sample. No alternative is selected to improve numerical agreement.

## Qualifications

The within-quarter cross-sectional estimator, portfolio weighting, and decile tie rules are not fully specified in the article; this reconstruction uses OLS cross-sections and value-weighted monthly decile returns. `xtfmb, lag(4)` implements the reported four-quarter Newey–West correction for individual coefficient inference. The package's printed omnibus F is not used as a joint HAC test. FDATE is a vendor file date rather than a verified public release timestamp, so the holdings use RDATE and the paper's period alignment; no additional availability lag is asserted. The current French archive is not certified as the 1997 paper-era archive. CRSP monthly `RET` is used for forward returns; any delisting adjustment is limited to what that field contains. Missing monthly returns and unresolved links remain unavailable rather than imputed.

The corrected baseline exports, descriptive tables, and sensitivity tables were inspected in Markdown, RTF, CSV, and TeX. The four formats agree on labels and values; N and fit counts are displayed. Descriptives match each baseline's estimator N. The results preserve the paper's source-supported sign and show the remaining sample, estimate, and fit differences without forcing the published N.
