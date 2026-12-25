# Independent review: audit fee model

## Scope and sources

This review checks Equation (1) and Table 1 Panel B (paper pp. 515 and 519–520; PDF pp. 10 and 14–15), the predecessor's build, the registered SAS construction, the Stata cell, and the final native logs and aggregate exports. The target is the 11-year by 10-size-decile audit-fee system. The paper's 54,545 observations are a comparison result, not a selection rule. The separate accrual-quality sample is outside this fit.

The final native SAS and Stata logs were inspected and both stages completed successfully. The SAS log confirms that the two supplemental CRSP tables were read from the catalogued CRSP directories. Support merges preserve 68,762 distinct fee IDs with no duplicate rows. The portable aggregate files are `tables/uaf_panelB_mean.*` and `tables/uaf_descriptives.*`.

## Construction and sample

The fee screen uses 2000–2010 positive USD-reported fees with a fiscal-end date and auditor key. It keeps one positive fee row per company/FYE and excludes repeated company/FYE rows instead of summing snapshots or selecting by restatement date. The source has 130,507 positive USD rows, 126,037 company/FYE keys, and 4,323 repeated keys. The build then matches dated CIK–GVKEY links to the unique nearest positive-assets Compustat annual row within 31 days. The resulting analysis universe has 68,762 distinct mapped firm-years. Fiscal-year labels are retained for the study's year groups; the join and lag assignments use actual dates.

The predecessor had 27,766 complete cases because it required a supported SEC CIK/CUSIP route for the SDC event controls. The final build preserves that route and supplements only fee-years with no SEC CIK/CUSIP issuer when a P/C LC/LU CCM interval and an 8-character historical DSENAMES NCUSIP interval produce one six-character issuer. In the actual 68,762-row build universe, 7,526 fee-years gain one additional issuer; 294 have multiple potential CRSP issuers and 8,735 have neither an old nor a unique supplemental route. Where the two routes each identify one issuer, 43,921 of 44,304 agree and 383 conflict. Conflicts remain on the original SEC route and are not silently resolved by the CRSP candidate.

Positive SDC events must fall in the actual fiscal-year interval and the active CUSIP/NCUSIP link interval. The primary indicators are zero only when the build has a supported issuer route; otherwise they remain missing. A same-fiscal-year event-link variant disagrees with strict dated matching on 716 M&A, 1,097 IPO, 73 SEO, and 35 debt fee-years among rows with issuer support. IPO, SEO, and public-debt events require a settled, nonwithdrawn public offering; M&A uses completed effective-date events and either party may qualify. This strict treatment raises complete cases to 30,794, an increase of 3,028 over the predecessor. It remains 23,751 below the paper's 54,545.

Contemporaneous segment rows remain primary. A latest-SRCDate version gives 31,370 complete cases, 576 more. Requiring BTM reduces the complete-case count by 1,266; removing BTM only for a diagnostic would yield 32,060. No market value is imputed. The other largest non-mutually-exclusive missingness counts on the mapped population are foreign-segment support (20,282), business-segment support (6,766), event-link support after supplementation (9,029), three-year LOSS inputs (5,195), lag-asset ratios (3,257), USD lag assets (1,903), auditor-tenure support (1,341), and audit-opinion values (3,548). These documented support losses do not close the remaining sample gap.

The published Table 1 Panel A fee mean and median are −0.941 and −0.992. The reconstruction's mean and median logs of the stored USD fee values are 13.144 and 13.113. If those amounts were dollars and the paper's fees were in millions, subtracting `ln(1,000,000)` would give −0.672 and −0.703. The available field metadata identifies USD currency but does not establish the unit scale. The scale conversion is therefore a comparison only; the intercept is not treated as a direct match. A common unit shift does not change slope estimates or fit statistics.

The complete-case descriptives show a different sample composition. Reconstructed mean ROA is 0.006, compared with −0.240 in Table 1 Panel A; the discussion on p. 518 separately states −0.33. Big 4 share is 0.769 versus 0.683, mean log assets 5.600 versus 5.211, and MERGER share 0.311 versus 0.143. IPO share is 0.002 versus 0.022. The full reconstructed descriptive table is available in `tables/uaf_descriptives.*`. These differences are consistent with the remaining coverage and complete-case gap, but do not identify its cause.

The controls' construction follows the paper's definitions: assets, operating income after depreciation, debt, inventory, and receivables use the listed Compustat fields; INV, REC, LEV, and ROA use positive lagged assets; CR is ACT/LCT; BTM is CEQ/MKVALT with positive market value; and EMPLS is the square root of EMP in thousands. FGN uses same-currency geographic segment sales coded as foreign. Unavailable denominators and unsupported segment or event values remain missing. Segment geography is zero only when usable contemporaneous geographic rows exist and none is foreign.

LOSS uses current and two prior annual IB values. The paper's p. 520 Table 1 note says income before extraordinary items; p. 516 also mentions discontinued operations, but the paper does not cite a Compustat item number. The local guide maps A18 to IB and A123 to IBC; IB excludes discontinued operations, while IBC is a cash-flow-statement measure unavailable for banks and utilities. An aggregate comparison on the final 30,794 rows finds 16,845 IB-based losses. IBC is complete on 30,754 rows, 40 fewer; among common rows the indicator differs nine times, and IB/IBC identify 16,819/16,818 losses. IB remains the primary field, with this verbal-definition ambiguity recorded.

## Estimation and fit

Direct Stata `regress` fits the 20 controls and two-digit SIC effects separately in all 110 observed year–size cells. Cell N ranges from 82 to 415. Coefficient means use only cells where the native coefficient has a positive standard error; omitted coefficients are not treated as zero. The final table has 102 estimable BIG4 cells, 41 IPO, 100 SEO, and 66 ISSUANCE cells; most slopes and the intercept are available in all 110 cells. The build contains 4,750 expected SIC contrasts, with 4,747 estimable. Native regressions govern because the local `asreg` diagnostic has 39 slope-estimability differences; its adjusted R-squared agrees with native regress in the 108 cells where it returns a value.

Footnote 12 on p. 518 identifies 85.4% as total explained variance across the 110 fits. I compute the block-diagonal system's total residual sum of squares and residual degrees of freedom, then divide residual mean square by the sample variance of the union of its disjoint firm-years. The actual stacked values are N=30,794, summed residual df=23,868, total R-squared=0.887937, and adjusted R-squared=0.855424 (85.5%). The simple mean within-cell adjusted R-squared is 0.366319 and is separately reported; it is not the paper's total measure. This resolves the earlier apparent fit-statistic discrepancy without changing the sample to target the paper's N or R-squared.

The Stata table reports mean-cell t statistics as the mean coefficient divided by its standard error across the available cell coefficients. The paper says t statistics are based on coefficient standard errors but does not specify this exact aggregation. The template's p-values are two-sided, while the paper's note uses one-tailed tests for predicted signs and two-tailed tests otherwise. These conventions are not identical.

| Variable | Paper coefficient | Reconstructed mean | Paper t | Reconstructed t |
| --- | ---: | ---: | ---: | ---: |
| Intercept | −4.00 | 10.023 | −45.06 | 85.32 |
| BIG4 | 0.32 | 0.198 | 18.84 | 9.51 |
| Ln(ASSETS) | 0.37 | 0.411 | 29.42 | 25.43 |
| BUS SEG | 0.12 | 0.114 | 15.44 | 9.12 |
| FGN | 0.21 | 0.289 | 14.93 | 9.73 |
| INV | 0.11 | 0.032 | 3.06 | 0.74 |
| REC | 0.11 | 0.398 | 3.25 | 7.26 |
| CR | −0.01 | −0.034 | −19.79 | −10.73 |
| BTM | −0.04 | −0.052 | −11.92 | −9.08 |
| LEV | −0.04 | −0.075 | −4.52 | −4.46 |
| EMPLS | 0.28 | 0.163 | 5.19 | 3.54 |
| MERGER | 0.03 | 0.027 | 3.43 | 2.02 |
| DEC_YE | −0.05 | −0.038 | −2.89 | −2.29 |
| ROA | −0.09 | −0.363 | −3.17 | −8.55 |
| LOSS | 0.23 | 0.182 | 28.50 | 17.03 |
| AUD OPIN | 0.15 | 0.133 | 21.43 | 13.74 |
| CLIENT | 0.00 | −0.007 | −0.47 | −2.74 |
| IPO | 0.13 | 0.054 | 3.53 | 0.49 |
| SEO | 0.05 | 0.027 | 2.17 | 1.09 |
| ISSUANCE | 0.02 | 0.017 | 1.24 | 0.49 |
| LITRISK | 0.06 | 0.063 | 4.76 | 4.71 |

## Findings and qualifications

Most reconstructed slopes have the paper's reported sign, but there are material magnitude and inference differences, notably for INV, REC, ROA, CLIENT, IPO, and SEO. IPO is not significant in the reconstruction. The intercept and its t statistic depend on the unresolved fee scale and can also vary with the omitted SIC category. Panel A differences and the remaining 23,751-row gap indicate that additional source and definition differences persist.

The SDC supplement is supported by two dated issuer routes and produces verified additional complete cases without treating unsupported issuer years as zeros. The latest-segment and market-value checks show feasible sensitivity bounds but do not justify replacing the contemporaneous-segment or BTM definitions. Remaining qualifications include the exact fee snapshot/restatement convention, the size-decile ranking universe, pooled versus cell-specific winsorization, the original Francis litigation-risk code list, event completion/timing conventions, the difference between the paper's verbal LOSS definitions, and coefficient-t inference aggregation.
