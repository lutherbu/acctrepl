# Independent review

## Source-based design

The paper defines VolDisc as a count over the twelve months after filing and footnote 7 includes guidance beyond EPS. Its sample paragraph on p. 26 requires an EDGAR filing, Compustat controls, and twelve prior monthly CRSP returns; it does not require a prior Guidance-ID record. The primary therefore uses each firm-year with the required accounting and return inputs and one unique filing-date I/B/E/S ticker. A ticker is needed to observe the outcome, but an ID-active restriction would add a selection rule absent from the paper. Records with an unresolved ticker remain missing and are excluded.

The outcome counts distinct U.S. DET_GUIDANCE records with ANNDATS in the open-left, closed-right interval from filing through the same calendar date twelve months later. The key retains announcement time, periodicity, measure, and target year and month. This count definition is explicit because the paper does not fully specify forecast identity. ACTDATS, time-collapsed records, announcement days, event-date ticker links, and ID-active records are kept as distinct checks.

## Sample and coverage

After financial and prior-return screens there are 74,837 firm-years, including 981 with missing SPI. A unique filing-date ticker is available for 71,625; the other 3,212 remain unresolved and are excluded. The primary does not additionally restrict those 71,625 by ID_GUIDANCE. Of them, 56,700 have an ID active at filing and 14,925 do not. All 14,925 without an active filing-date ID have no direct DET_GUIDANCE item in the outcome window, so their observed counts are zero but their coverage is not fully established.

There are 33,114 positive outcomes and 38,511 zero outcomes. Of the zeros, 20,817 have both the filing-date ticker and a Guidance ID active through the full horizon; 17,694 are provisional zeros. ID activity through the endpoint is observed for 55,038 rows, and the filing-date ticker link reaches the endpoint for 63,324. These flags separate an observed zero from an unresolved absence of coverage.

The direct outcome exceeds the subset with an ID active on ANNDATS by 16 items across 10 firm-years: six firm-years gain one item, two gain two, and two gain three. Those 10 have an ID active at filing but not on the announcement date. The direct records are present in DET_GUIDANCE, so they remain in the primary count; the ID-active subset is the coverage sensitivity. Re-linking each event to the same PERMNO through date-valid IBCRSPHIST ticker intervals changes the item count in 186 firm-years. No same-firm event key has competing tickers.

## Measurement and inference

The selected annual measurement population has 101,760 firm-years before control and return screens: 87,093 standard 10-Ks and 14,735 10-K405s. The primary PCA is trained on the 87,093 standard 10-Ks before those screens. Its first eigenvalue is 5.50265 and its six unit-SD weights are positive, consistent with the intended direction toward lower readability. Applying those training statistics and loadings gives a manual projection check within 2.9e-10 of the SAS score. A K+405-trained component uses 101,760 observations and is retained as an alternative. The Appendix A fixed weights are also checked separately.

Continuous controls use pooled, tie-preserving decile ranks rescaled to 0–1. Loss remains the 0/1 indicator for negative net income. The independent readback confirms the rank construction. ROA uses the two-digit historical SICH and fiscal-year mean adjustment. The only missing-value advisory concerns the RDATE lag: the eligible condition also requires exactly one nonmissing RDATE, so missing lags cannot pass. Source inspection confirms that the SAS macros bind DET_GUIDANCE and ID_GUIDANCE to the assigned inputs.

All four primary regressions use N=71,625. Columns (1) and (3) have no firm effects; (2) and (4) absorb GVKEY. All cluster by GVKEY and actual filing date, with 9,893 firms and 4,081 filing dates. The reported fixed-effect fits keep singletons to preserve the paper's common N; dropping them reduces N to 70,494. The focal fixed-effect estimates are unchanged to three decimals when singletons are dropped. The paired OLS estimates on that reduced sample are 1.639 for ReadIndex and 3.447 for Length.

## Table 3 results

| Column | Measure | Estimate | t | N | R-squared | Adjusted R-squared |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| (1) | ReadIndex | 1.625 | 10.82 | 71,625 | 0.173 | 0.173 |
| (2) | ReadIndex with firm effects | 1.464 | 11.65 | 71,625 | 0.571 | 0.502 |
| (3) | Length | 3.416 | 20.66 | 71,625 | 0.184 | 0.184 |
| (4) | Length with firm effects | 3.833 | 24.22 | 71,625 | 0.580 | 0.513 |

All four focal two-sided p-values are below .001. The paper reports coefficient/t pairs of 0.98/7.40, 1.51/9.63, 2.90/21.32, and 4.32/22.63, N=72,366, and total R-squared of .184, .612, .204, and .631. This reconstruction is directionally consistent and all focal terms remain strongly significant, but it does not reproduce the published sample or fit statistics. The largest gap is the ReadIndex estimate in column (1); the fixed-effect ReadIndex coefficient is close. Differences are not tuned away.

The actual-sample descriptives report mean VolDisc 4.191, SD 7.848, median 0, and 75th percentile 5, versus the paper's Table 1 mean 2.62, SD 5.35, median 0, and 75th percentile 2. The unresolved forecast-item identity and local data vintage are material limits on an exact comparison.

## Sensitivities and replay

The 56,700-row ID-active-at-filing sensitivity has focal coefficients 1.893, 1.633, 3.955, and 4.334. Requiring ID activity through the endpoint gives N=55,038 and coefficients 1.990, 1.776, 4.160, and 4.586. Requiring the selected ticker link through the endpoint gives N=63,324 and coefficients 1.795, 1.603, 3.771, and 4.189. Event-date ticker relinking leaves N unchanged and gives 1.619, 1.455, 3.404, and 3.818. These comparisons show that the basic positive association survives stricter link coverage, while the exact magnitudes depend on the link and outcome definition.

In the pooled ReadIndex timing comparison, collapsing announcement time changes the coefficient from 1.625 to 1.603; counting distinct announcement days gives 0.462, and using ACTDATS gives 1.742. Direct and ID-active records yield ReadIndex 1.625 and Length 3.416 in the same sample, after three-decimal rounding. The timing alternatives are separate outcome constructs, not substitutes for the ANNDATS baseline.

Other checks are separately labeled. ReadIndex rises from 1.625 to 1.628 under K+405 PCA training and is 1.607 under Appendix A weights. Replacing the mean-adjusted ROA with the median-adjusted measure moves the pooled ReadIndex coefficient to 1.889. Within-year rather than pooled ranks reduce the no-firm-effect focal coefficients to 0.523 for ReadIndex and 0.417 for Length. Restricting to observed SPI and reranking it yields ReadIndex coefficients of 1.635 and 1.636 versus 1.625 in the primary. Direct and ID-active outcome counts produce the same focal estimates to three decimals; distinct announcement-day and activation-date outcomes are reported separately.

A clean-copy manual replay completed the SAS build, Stata import, and all 14 notebook cells. Import verified N=71,625 and a unique GVKEY/FYEAR key. The 60 regenerated CSV, Markdown, RTF, and TeX files match the registered exports byte for byte. Separate SAS and DTA binary hashes differ, but the clean-copy DTA values differ only in ReadIndex and the Appendix-weight score, by at most 4.3e-14; table results are unchanged. CSV row widths, Markdown columns, labels, N and fit footers were checked. The page-fit advisory reports no RTF panel wider than 6.2 inches and no TeX page warnings.

The remaining limitations are the 3,212 unresolved ticker links, provisional zero coverage, a direct-record count whose identity is not fully specified by the article, the local-to-paper sample gap, and the remaining coefficient and R-squared differences. The reported primary follows the source-based broad ticker frame and keeps the narrower ID, date-link, timing, rank, and PCA definitions visible as sensitivities.
