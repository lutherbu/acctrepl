# Independent review: Table 12 column 1

Reviewer: `[redacted-path-1a94c518b2d5]`  
Scope: `country_accrual_choice` / `table12_column1`

## Sources and construction checked

I checked the actual PDF at physical page 12 (printed page 1138; Table 3), page 13 (printed page 1139; Table 4), and page 31 (printed page 1157; Table 12 and its note). I also checked the variable definitions and periods in the appendix (PDF pages 33 and 35), the pinned parsed paper, the frozen preparation record, the predecessor's source and native outputs, and this attempt's rerun logs and tables.

Table 3 Panel A has thirteen paired rows and 26 country labels. Its listed countries and all 0.001 index values agree with the SAS extraction logic and expected row order. The code maps the printed `Korean` label to KOR and `Czech Republic` to CZE, keeps the printed index values without inferring hidden decimals, and checks 26 unique codes and zero row-order errors. The resulting index is the paper's country-level average of the 2001 and 2005 index values.

The assigned model is a 26-country cross-sectional OLS with an intercept. Its outcome is the printed Table 3 index. The covariates follow the Table 12 note and appendix: OECD SOCX public unemployment-programme spending in 2004 as a percentage of GDP; WDI annual GDP-deflator inflation averaged over 1995–2004; and OECD VAT revenue as a percentage of GDP averaged over 1997–2009. The code divides each percentage measure by 100 before regression, leaving the index on its 0–1 scale. This is consistent with the printed slopes and the outcome scale. The VAT series uses general-government revenue categories T_5111 and T_1200 on the same percent-of-GDP basis.

The paper defines VAT > Tax as a dummy for whether VAT contributes more to total tax revenue than corporate taxes but does not state a separate comparison period. The baseline's 1997–2009 comparison of same-period average VAT and corporate-tax shares is a defensible interpretation aligned with the VAT period. A 2004-only dummy and the share of years with VAT above corporate tax are separately reported as diagnostics; neither replaces the baseline. The current 2004 and full-period binary dummies coincide in this vintage.

## Execution and checks

The predecessor's `build.sas` and the assigned file are byte-identical (SHA-256 `459d3402d3019a6c8feeef3c2fbadb4d1fb48bf38f9cb73f39e239a21879069`). The sample declarations are identical apart from the required attempt number. The authorized reuse command verified and reused both native datasets. Reused hashes are `country_xs.sas7bdat` `074812d02fa3b5aceaa2da30160361c326a8a351864979c7225d1b8ac395ff6f` and `reg.dta` `381cec9607112a1df308e077695e0d602ad749dca1c982c30af651907820eaa4`. The predecessor's SAS log records 260 WDI country-year values, 26 SOCX rows, 676 revenue rows, and 26 complete unique country observations; the extraction, merge and coverage guards passed.

I reran both registered Stata cells in this attempt. The estimation cell and descriptive-statistics cell both completed with return code 0. `validate --with-results` returned valid with one executable scope and no warnings or errors. The main regression uses all 26 observations. The t-statistics below are from the native Stata log and inference is two-sided with robust standard errors, matching the estimator and inference described in the paper.

| Variable | Reconstructed coefficient (robust SE) | t; two-sided p | Published Table 12 (1) coefficient (t) | Comparison |
| --- | ---: | ---: | ---: | --- |
| Unempl | 6.227 (2.274) | 2.74; .012 | 6.569 (2.64) | Positive; significant at 5% in both |
| Inflation | 1.440 (0.490) | 2.94; .008 | 1.673 (2.68) | Positive; significant at 5% in both |
| VAT | -1.807 (0.775) | -2.33; .030 | -2.422 (|2.74|) | Negative; significant at 5% in both |
| VAT > Tax | 0.104 (0.067) | 1.56; .133 | 0.130 (1.15) | Positive; insignificant in both |

Both samples have N=26. Reconstructed R-squared is .301 and adjusted R-squared is .168; the published adjusted R-squared is 28.6%. The signs and 5% significance of the first three regressors agree, and the dummy is insignificant in both. Coefficients and fit are not numerically close in every case. The main-data descriptive means are 0.009 for Unempl, 0.033 for Inflation, and 0.061 for VAT, versus 0.011, 0.035, and 0.067 in Table 4. The accepted public sources are current vintages; the exact historical inputs are not recovered, so these differences cannot be attributed solely to vintage. The cited 1999–2003 inflation window, 2004-only VAT > Tax dummy, and annual-share dummy results are retained as sensitivities.

## Table 4 VAT > Tax discrepancy

Table 4 prints mean 0.899 and standard deviation 0.281 for VAT > Tax with N=26, while its note and the Table 12 note describe the measure as a dummy. A binary mean with 26 observations must be an integer multiple of 1/26; the nearest possibilities are 23/26 = 0.885 and 24/26 = 0.923. Therefore, the printed mean cannot describe the specified country-level binary variable, and its reported SD is inconsistent with those binary possibilities as well. In the current vintage, the baseline binary dummy has mean .846 and SD .368 (22 of 26 equal one). The annual-share diagnostic has mean .855 and SD .338, which shows how a continuous country share could produce a non-binary summary but does not reproduce the published figures. This is a paper-level descriptive inconsistency or an undocumented alternative construction. I retain the explicit dummy definition and record the discrepancy rather than changing the model to chase the printed summary.

## Review decision

No concrete implementation defect was found. Country alignment, index values and precision, source fields, percentage-to-ratio conversions, estimation window, complete-case sample, robust OLS estimator, and inference are supported by the source and logs. No scientific code changes were needed. I recommend local acceptance for the assigned scope, with the source-vintage differences and Table 4 dummy inconsistency documented above.
