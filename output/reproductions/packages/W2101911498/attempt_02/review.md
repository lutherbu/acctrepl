# Independent review

## Scope and construction

This review covers the original-period Table 6 A1, A3, B1, and B3 models for fiscal years 2003–2006. The paper’s consecutive-year goodwill and book-to-market screens, impairment definition, quarterly control, segment measures, and four fitted specifications were checked against the paper’s definitions and tables (pp. 7–9, 11–15, and 26–27). Annual and quarterly BTM use the documented source-sign impairment treatment. All four observed fiscal quarters are required; incomplete coverage stays missing. Missing PRSTKCC is not treated as zero. The primary observed repurchase measure is cash stock purchases net of issuance proceeds; gross purchases and adjusted-share-count alternatives are separately disclosed.

The covenant measure uses qualifying active covenants at fiscal close and keeps unknown or non-unique status missing. Segment measures use contemporaneous business segments. UNA ranks the negative verifiability ratio, counts CHE once, and does not add IVST again. IndLev is the within-year rank of distinct four-digit NAICS industry-year mean leverage among date-matched U.S./USD peers. A separate peer-row ranking sensitivity shows the consequence of weighting industries by their peer counts.

The SEC support was checked against the bound filing text. All 22 usable CEO start-date locators were matched to the proper issuer, role, and fiscal date; year-end incumbency was distinguished from appointments after fiscal year end. The separate cash-timing analysis treats the explicitly following-year payment as unavailable in the payment year, and the sensitivity for the proxy with conflicting fiscal-year descriptions is disclosed. The 13 catalogued inputs and 26 named proxy inputs remain represented in the work item and replay mapping. The exported files contain estimates and aggregate summaries, not source rows.

## Main results

The paper reports N=124 in the four selected Table 6 columns. The complete linked intersections here are much smaller. The table below compares focal estimates and adjusted R-squared with the printed Table 6 values. Parentheses contain White heteroskedasticity-consistent standard errors.

| Fit | N; residual df | Focal estimates: replication vs paper | Adjusted R²: replication vs paper |
| --- | ---: | --- | ---: |
| A1: ln(Seg), UNA | 16; 4 | ln(Seg) 0.026849 (0.030793) vs −0.0301 (0.0155); UNA −0.000424 (0.000643) vs −0.0008 (0.0004) | 0.051 vs 0.1296 |
| A3: HHI, UNA | 16; 4 | HHI −0.045053 (0.098660) vs 0.0742 (0.0367); UNA −0.000290 (0.000849) vs −0.0008 (0.0004) | −0.019 vs 0.1267 |
| B1: ln(Seg), IndLev | 18; 6 | ln(Seg) 0.005241 (0.025004) vs −0.0241 (0.0149); IndLev 0.000499 (0.000311) vs 0.000026 (0.0000) | 0.187 vs 0.1114 |
| B3: HHI, IndLev | 18; 6 | HHI −0.009955 (0.072164) vs 0.0602 (0.0361); IndLev 0.000492 (0.000299) vs 0.000025 (0.0000) | 0.185 vs 0.1097 |

The main registered tables report coefficients and p-values using the fitted model’s residual degrees of freedom. The separate `tables/table6_*_reported_se` supplements give the coefficient and robust standard error at six decimals. The four descriptive tables use each model’s actual estimation sample. Across both regression table types, all 48 coefficient/standard-error pairs and both R-squared displays per fit agree with the native estimates to their printed precision; the displayed p-values and significance markers agree with two-sided t tests using 4 or 6 residual degrees of freedom.

The InfoAsym estimates are −0.126675 (0.058094), −0.126628 (0.061988), −0.098070 (0.043349), and −0.099232 (0.043859). The paper reports −0.0213, −0.0231, −0.0183, and −0.0198 with standard errors near 0.02 and no stars. The segment and HHI slopes also differ in sign from the corresponding paper estimates. These differences are not resolved by changing sample membership or definitions.

## Limitations and sensitivities

Only 16, 16, 18, and 18 observations estimate the four models, compared with 124 in Table 6. The matched inputs have limited joint support for quarterly data, segments, CEO compensation, covenant status, and return links. The baseline models retain 12 design columns and have full-rank HC1 covariance matrices, but residual degrees of freedom are only 4 or 6. Maximum leverage is 0.99696, 0.99597, 0.98703, and 0.98738. A single observation supplies 53.59%, 52.19%, 67.57%, and 58.40% of the corresponding HC1 variance estimate for InfoAsym. Estimated slopes and finite-sample inference are consequently highly sensitive to individual observations.

The distinct-industry IndLev construction follows the paper’s text, while its scale does not match the published descriptive distribution and its coefficients are much larger than those in Table 6. Ranking repeated peer-row values is a scale sensitivity and gives smaller coefficients near the printed scale; it is not used to replace the primary construction. The split-adjusted share-count InfoAsym variant has only 1, 1, 2, and 2 residual degrees of freedom. Excluding the explicitly following-year cash payment yields N=15, 15, 17, and 17. These are labeled sensitivities and do not alter the four registered results.

The four coefficient/p-value tables, four coefficient/standard-error supplements, and four descriptive tables are each exported as Markdown, RTF, CSV, and TeX. Output names follow the fit-specific `tables/table6_*`, `tables/table6_*_reported_se`, and `tables/table6_*_descriptive` basenames. The complete run receipt records successful Stata cells and the unchanged, validated SAS handoff; detailed native logs and underlying data remain local.
