# Independent reproduction review

## Scope and source checks

I reviewed the paper’s Table 3–5 definitions and sample descriptions against the stated 2000–2012 local reconstruction. The source table counts do not define one consistent complete-case sample: Section 3.1/Table 1 reports 7,244 facilities while Table 3 reports 7,255; Table 4 reports 60,082 participant observations, and Tables 4–5 separately report 4,613 lead-share and 6,964 spread observations. The reconstruction retains its frozen five model IDs and does not force these target counts.

The Appendix defines MTB as market equity divided by book equity (PDF p. 34) and does not impose positive book equity. Accordingly the primary control uses PRCCQ×CSHOQ/CEQQ when CEQQ is observed and nonzero, allowing negative CEQQ. The positive-book version is shown as a sensitivity in all five fits with the same other screens and controls. The Appendix Z-score (PDF p. 35) uses market equity over total liabilities in X4; CEQQ is not part of that formula. Its guard now requires the formula inputs plus positive ATQ and LTQ, without a CEQQ restriction. Loss uses IBQ/ATQ<0 only when IBQ is observed and ATQ>0, preventing a missing IBQ from becoming a negative-income classification.

Adjacent ratio checks remain source-consistent: ROA is IBQ/ATQ, Interest Coverage is OIADPQ/XINTQ, and Leverage is LTQ/ATQ. Positive denominator guards and observed-input behavior were checked in the SAS aggregates. The counters for ROA, Interest Coverage, Leverage, Z-score, MTB, and Loss all have zero guard violations; the missing-income false-Loss count is also zero. No Z-score is produced with negative book equity. The existing selected-quarter currency and suffix-name repairs remain in place: signed and positive MTB use the same selected quarter and USD price basis, and the suffix diagnostic is a nonbinding name check.

## Coverage and estimation samples

The SAS build yields 7,559 unique facility rows and 42,021 unique lender–facility pairs. Of 6,003 facilities with a prior borrower package, 3,115 have the Table 3 outcome and non-rating controls complete. Final rating-route counts are 1,180 for broad FISD, 794 for exact-name FISD, and 3,115 for SPLTICRM visibility. The five signed-primary versus positive-book counts are 1,180/1,134, 6,975/6,768, 6,957/6,750, 299/291, and 754/713. Thus signed equity adds 46, 207, 207, 8, and 41 negative-book observations in the five fits.

The participant file has 16,152 complete cases per outcome before rating. Broad-FISD fits use 6,975 Part-Borr and 6,957 Part-Lead rows; exact-name fits use 4,704 for each outcome; SPLTICRM fits use 16,152 and 16,102. First Time Lead is omitted when it perfectly predicts Part-Lead nonrelationship: 18 observations in broad FISD, 8 in exact-name FISD, and 50 in SPLTICRM. Lead Share has 888 complete cases before rating and final broad/exact/SPLTICRM counts of 299/185/879 after 5/7/9 fixed-effect singleton drops. Spread has 2,551 complete cases before rating and final counts of 754/530/2,544 after 9/9/7 singleton drops. SPLTICRM is treated as source visibility, not as a complete rating history.

The selected-quarter summary contains 7,484 USD, 3 CAD, and 72 blank or unusable facility currency entries, and 41,778 USD, 20 CAD, and 223 blank or unusable participant entries. All baseline estimation samples have zero non-USD, missing, or inconsistent selected-quarter currency rows. Size and price-based Z-score/MTB are unavailable outside verified USD records; no older quarter is substituted. Same-currency ratios remain available where their inputs and currency are valid.

## Media Sentiment results

Coefficients are shown with native two-way cluster-robust standard errors by borrower GVKEY and calendar quarter. Parentheses contain two-sided p-values in the generated regression tables. The paper reports coefficient and standard error; reproduced estimates use a smaller available sample.

| Outcome | Published b (SE), N | Signed nonzero book b (SE), p, N | Positive book b (SE), p, N |
| --- | ---: | ---: | ---: |
| Table 3 Borr-Lead No-Relationship | 1.5474 (0.6393), 7,255 | 4.2844 (2.5781), 0.097, 1,180 | 3.5180 (2.5633), 0.170, 1,134 |
| Table 4 Part-Borr No-Relationship | 1.7654 (0.7714), 60,082 | 2.6110 (1.0032), 0.009, 6,975 | 2.4234 (1.0227), 0.018, 6,768 |
| Table 4 Part-Lead No-Relationship | 2.3114 (1.1204), 60,082 | 2.9792 (2.1831), 0.172, 6,957 | 2.8306 (2.1200), 0.182, 6,750 |
| Table 4 Lead Share (percentage points) | −28.7105 (6.8194), 4,613 | −54.2266 (26.6337), 0.048, 299 | −57.2947 (27.2095), 0.041, 291 |
| Table 5 log Spread | −1.0930 (0.2479), 6,964 | −1.3748 (0.4471), 0.003, 754 | −1.5433 (0.3948), <0.001, 713 |

The signs match all five published Media Sentiment coefficients. The Table 3 signed-primary estimate is not significant at 5 percent in this sample; the Part-Lead estimate is positive but imprecise. Lead Share is also less precise than its published counterpart. The signed-versus-positive MTB choice preserves sign and inference for the Part-Lead and Lead Share estimates here, while it changes the estimated magnitude and p-value for the other outcomes. These are observed differences, not reasons to change the primary definition.

## Export and output checks

All four formats were generated for the 19 table basenames. The 19 CSVs now parse with consistent row widths: seven fields for descriptive tables, five for the four-model participant table, four for three-model rating sensitivities, and three for the two-model tables; note-only rows are single fields. The comma-bearing MTB label and comma-bearing sensitivity notes were removed from the Stata source. Markdown table rows have consistent delimiter counts. Main logit tables report Observations and Pseudo R-squared; OLS tables report Observations, R-squared, and Adjusted R-squared.

The native LaTeX tables compiled into a 19-page review render with no overfull warnings after scaling only the inspection copy. The full render and sampled pages were checked for clipping, intact row labels, estimation counts, fit statistics, and footnotes. Table 3, participant, and rating-sensitivity pages show the signed and positive-book rows separately. The exported TeX tables remain unscaled.
