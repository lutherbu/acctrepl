# Independent scientific review

## Article target and sample scope

Table 3 Panel A estimates 21 annual cross-sections for 1976–1996, with next-year core RNOA as the outcome and current RNOA plus Q as predictors. The reported mean coefficients are 0.016, 0.800, and 0.096; reported t-statistics are 6.51, 47.55, and 7.17. The source also reports annual coefficient quartiles. The final N by year is not published. The paper says the t-statistics are based on the mean of the 21 estimated coefficients relative to their estimated standard errors (printed p.251; PDF p.15).

The field-scope interpretation required correction. Printed p.245 (PDF p.9) describes the 46,955 candidate firm-years as belonging to firms with price, shares outstanding, and common-equity data “at some time from 1975 to 1997.” This supports firm-level availability over the full window, not a requirement that all three fields be present in each scored year. The primary build therefore requires joint PRCC_F, CSHO, and CEQ availability at least once per firm in 1975–1997; annual CEQ remains required to construct NOA. It uses date-valid CCM/CRSP exchange history and contemporaneous SIC, and excludes financial SICs. The preparation's stricter annual screen is preserved as a separate fitted sensitivity and uses its own same-year component and C-score medians.

For positive-NOA and otherwise valid dated peer rows, the primary firm-level scope contains 43,896 rows; 28 rows belong to firms with no joint field observation in the period. The annual field screen retains 43,841 rows, removing 55 from the primary peer set. These exclusions touch 54 of 1,348 SIC-year pools, with at most two rows removed from any pool. On the 27,692 shared final observations, annual-screen and primary Q values differ for 508 rows; the median absolute difference is zero, mean absolute difference 0.000011, and maximum 0.002416. The corresponding annual-screen fit is nearly identical to the primary fit. This resolves the preparation interpretation against the original article and shows that this issue does not explain the Q result.

## Construction checks

The NOA algebra matches the paper's footnote 8 on printed p.243 (PDF p.6): preferred treasury stock and preferred dividends in arrears cancel, leaving CEQ + DLC + DLTT + PSTK − CHE − IVAO + MIB. CEQ, DLC, DLTT, and CHE are required; missing PSTK, IVAO, and MIB are treated as zero by an explicit convention. A strict complete-component NOA is retained for diagnostics. This optional-field convention is material because 8,056 final observations lack at least one of those optional operands.

The score construction follows the paper's C and Q formulas and same-year, two-digit-SIC median imputation. The baseline uses reported LIFR only and leaves missing LIFR unknown. It applies the non-LIFO deletion after supported component imputation when R&D and advertising remain missing. The raw-before-imputation version is separately fitted because the timing of that deletion can be read differently; it leaves 22,313 observations and does not restore a positive Q slope. The fixed 1991 R&D reserve schedule is a supported reconstruction, not verified as the authors' exact vintage. Advertising uses the documented immediate-start two-year SYD treatment. Missing histories are not zero-filled. Fiscal-year lags and year-ahead RNOA require actual adjacent accounting years and exact 12-month date intervals.

Core income is OIADP, the available annual proxy. RNOA uses after-tax OIADP over mean opening and closing NOA and the stated federal statutory rate plus two percentage points. This assumes no within-year rate proration and uses current local Compustat and CRSP/CCM vintages. There is no published exact crosswalk from the authors' 1997 files to this local vintage.

## Results and discrepancies

The primary complete-case sample has 27,711 firm-years and 21 full-rank fits; annual N ranges from 1,111 to 1,599. Equal-year Fama–MacBeth results are:

| Term | Mean coefficient | SE | t | p |
| --- | ---: | ---: | ---: | ---: |
| Intercept | −0.001978 | 0.012630 | −0.16 | .877 |
| Current RNOA | 0.953839 | 0.121132 | 7.87 | <.001 |
| Q | 0.001476 | 0.061624 | 0.02 | .981 |

Mean annual R-squared is 0.318652 and mean adjusted R-squared is 0.317601. The annual coefficient quartiles are −0.0132 / 0.0156 / 0.0270 for the intercept, 0.7268 / 0.9169 / 1.0838 for RNOA, and −0.0721 / −0.0152 / 0.0695 for Q. The Q distribution is centered below zero, in contrast to the published positive quartiles 0.054 / 0.103 / 0.136. The row-screen sensitivity has N=27,692, RNOA 0.954448 (SE 0.121157; t 7.88), and Q 0.001428 (SE 0.061639; t 0.02; p .982). Its RNOA p-value is below .001; p=.875 belongs to its intercept.

The reported t-statistics are not directly comparable with the Fama–MacBeth t-statistics above. Fama–MacBeth uses across-year coefficient variation, whereas the article states an annual-regression-SE basis. The mean annual OLS SEs in this reconstruction are 0.0600 for RNOA, 0.0420 for Q, and 0.0166 for the intercept. Dividing the mean coefficients by those mean annual SEs gives 15.90, 0.035, and −0.119. This illustrative reading still does not reproduce the paper's 47.55, 7.17, and 6.51; the source does not fully specify the aggregation formula. The annual export now shows coefficients, OLS SEs, fiscal years, and N so this inference gap can be examined directly.

Published Table 1 reports 38,540 C-score and 29,796 Q-score observations. The local primary construction has 35,757 C-scores for 1975–1997 and 30,791 Q-scores for 1976–1997. The local Q window starts in 1976 because a 1975 Q-score requires a 1974 C-score. Local C mean / median / 75th percentile are 0.913 / 0.116 / 0.217 versus 0.313 / 0.114 / 0.236 in the paper. Local Q mean / median / 75th percentile are 0.049 / 0.0014 / 0.032 versus 0.099 / 0.009 / 0.059. The local C maximum is 4,151 and Q ranges from −2,019 to 2,075. These distribution differences and score support differences are substantive limitations, not calibration targets.

Small denominators plausibly affect both score and RNOA tails. NOA is in USD millions; among final regression rows 68 have NOA below $1 million, 754 below $5 million, and 1,939 below $10 million. Next-year RNOA ranges from −147.67 to 34.03. A Cook-distance diagnostic flags 535 observations above 4/N within year; 222 are in their year's bottom 5% of NOA. Excluding these observations moves Q to 0.0501 (SE 0.0200; t 2.50; p .021; N=27,176), while changing RNOA to 0.8409. The diagnostic demonstrates influence but is not the primary specification because the paper does not prescribe trimming. Requiring positive next-year average NOA yields Q 0.0409 (p .465; N=27,667). Other source-based variants also fail to recover 0.096: Q-A −0.060 (p .329), Q-B 0.039 (p .530), inventory-free zero-fill 0.001 (p .981), five-year R&D SYD −0.105 (p .279), and deferred-start advertising −0.011 (p .782).

## Remaining limitations

The annual field-scope conflict is resolved in favor of the original p.245 wording, with the prepared row rule retained transparently as a sensitivity. The central unresolved gaps are the large C/Q distribution differences, the very heavy ratio tails, the local-vintage and historical-classification differences, and the unspecified aggregation of the paper's annual-SE t-statistics. Neither the scope sensitivity nor the reserve-method sensitivities explain the near-zero Q slope. No coefficient, screen, trim, or model choice was selected to match the benchmark.


## Independent verification of the inference metadata

An independent read of Table 3 Panel A and its note (printed p. 251, PDF p. 15) confirms that the authors estimated 21 annual cross-sectional linear regressions for 1976–1996, report the mean and quartiles of the annual coefficients, and use two-tailed tests. The note says the t-statistics relate the mean of those coefficients to estimated standard errors, but does not explain the standard-error aggregation. The reconstruction’s `xtfmb` p-values use the conventional Fama–MacBeth standard error from across-year coefficient variation (sample standard deviation divided by the square root of 21). This inference choice is disclosed as best-effort; all reported estimates and calculations remain as previously reviewed.
