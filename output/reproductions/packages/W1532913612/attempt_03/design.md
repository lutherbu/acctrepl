# Design: Equation (2) fit distribution

## Source and target

De Franco, Kothari, and Verdi (2011), *The Benefits of Financial Statement Comparability*, Equation (2) and Table 1. On pp. 5–6, the paper models quarterly earnings as an intercept plus the quarterly stock return and describes earnings as quarterly income before extraordinary items divided by beginning-of-period equity. It says each firm-year fit uses 16 previous quarterly observations. The Table 1 note on p. 10 repeats the 16-quarter rule and reports 71,295 firm-year fits, regardless of availability for later tests. This count is the number of individual fits, not the observations in one regression and not the 20,928 December-FYE analyst-test sample.

Table 1's targets are: for alpha, N=71,295, mean 0.00, SD 0.04, p10 −0.04, median 0.01, p90 0.03; for beta, N=71,295, mean 0.02, SD 0.08, p10 −0.03, median 0.01, p90 0.08; for R² in percent, N=71,295, mean 12.18, SD 13.94, p10 0.26, median 6.93, p90 32.17. The paper reports a distribution across fits, not inference for the mean.

## Period and timing

The construction sample's calendar bounds are not stated. The paper's visible empirical dates include a random firm-pair sample in 2005 and December-2005 analyst reports (pp. 10, 14). The article states it was received October 25, 2009 (p. 1). I therefore set the primary fit-anchor end to fiscal 2005, the last explicit study year, and use anchors through fiscal 2008 as a short pre-submission time sensitivity. The code also restricts actual quarter-end dates to December 31 of the relevant cutoff year. The full local history is retained before the cutoff so that prior quarters can construct each fit. The start is determined by observed eligibility, not a chosen calendar start or the published N.

The source does not identify the anchor quarter for a firm-year. The primary design anchors each fit at that firm's fiscal Q4 and estimates over fiscal quarters t−15 through t. This is consistent with Equation (5)'s 16-period evaluation range t−15,…,t on p. 6. A separate timing sensitivity uses the 16 strictly prior quarters, t−16 through t−1. Quarter sequence is based on firm-specific FYEARQ/FQTR and checked against DATADATE; gaps are not filled. Each earnings observation also needs prior-quarter PRCCQ and CSHOQ to construct beginning equity, so the first observation in a fit requires a seventeenth Compustat quarter for the lagged denominator.

## Inputs and construction

Read COMP.FUNDQ, COMP.SECM, COMP.G_EXRT_DLY, CRSP.MSF, and CRSP.CCMXPF_LINKTABLE read-only. Keep Compustat INDL/C/D/STD rows, as in the reviewed coverage check. Do not impose the later December-FYE, analyst, or peer-test screens on the Equation (2) fit population. For each firm-quarter, calculate earnings as IBQ divided by the prior quarter's absolute PRCCQ × CSHOQ; negative Compustat prices encode bid/ask averages, so use their absolute value. Retain negative earnings. Use the latest quarter of the firm's fiscal year as the annual fit anchor.

Validate prior-quarter PRCCQ's currency against dated COMP.SECM by matching COMP.FUNDQ.HIID to SEC.M.IID. Use header IID only if HIID is absent, the matched SEC.M issue has a unique primary marker, and its absolute PRCCM agrees with PRCCQ to 0.00001. Compare current-quarter CURCDQ with prior-quarter security CURCDM. Keep same-currency ratios unchanged. For a verified currency change, convert the prior-quarter price on its quote date using unique positive GBP-to-price-currency and GBP-to-CURCDQ EXRATD legs; the price factor is the target-leg rate divided by the price-currency-leg rate. This follows the Xpressfeed primary-currency bridge and reporting-rate direction ([guide, pp. 86–87](https://library.unist.ac.kr/libguide/wp-content/uploads/sites/2/2018/11/compustat.pdf#page=86)). Preserve actual/carried-forward rate provenance; a different or missing type label alone does not disqualify an otherwise unique positive rate. Without verified price currency or supported rates, the quarterly earnings ratio is unavailable and the fit cannot be complete. This keeps supported non-USD ratios and avoids translating same-currency ratios at different dates.

The paper says “stock price return” and gives no CRSP field or distribution convention. The primary definition compounds monthly RETX (returns without distributions) across each fiscal quarter. The diagnostic alternative compounds RET, on the common sample with complete nonmissing RET and RETX windows. A quarterly return requires three observed monthly returns for the calendar months ending in that fiscal quarter. Link each month to a date-valid GVKEY–PERMNO link (LC/LU; primary P preferred; if no P, use a unique confirmed C). A month with multiple distinct P links, or multiple C links when no P exists, is ambiguous and is excluded; no smallest-PERMNO tie-break is imposed. Count link gaps, duplicate keys, ambiguous links, absent monthly records, missing returns, irregular quarter spans, and incomplete 16-quarter histories. Compustat and CRSP source support through 2021 is not used to include post-publication fit anchors.

## Estimation and outputs

Estimate one unweighted OLS regression with an intercept for each qualifying firm-year. OLS is a conventional implementation of the paper's “regression”; the estimator is not explicitly named. Require exactly 16 sequential complete earnings/return observations and report one coefficient/R² row per successful fit. Do not pool the windows. Summarize alpha, beta, and R² across the individual fits with N, mean, SD, p10, median, and p90; report R² multiplied by 100 to match Table 1's percent scale. Export a separate summary of the actual quarterly rows underlying the fitted windows, labeling that overlapping windows repeat firm-quarter observations. Report fit counts by year and compare all estimates with the Table 1 targets without tuning screens or definitions. No coefficient p-values or cross-fit standard errors are implied by the paper.

## Executed results and comparison

The primary inclusive RETX fit has 91,885 firm-year estimates with fiscal-year anchors from 1969 through 2005. Each estimation group passes an assertion that it contains 16 observations. Table 1's p. 10 values and the reconstruction are:

| Parameter | Published (N; mean, SD, p10, median, p90) | Reconstruction (N; mean, SD, p10, median, p90) |
|---|---|---|
| Intercept α | 71,295; 0.00, 0.04, −0.04, 0.01, 0.03 | 91,885; −0.001, 0.252, −0.037, 0.014, 0.036 |
| Return slope β | 71,295; 0.02, 0.08, −0.03, 0.01, 0.08 | 91,885; 0.022, 0.734, −0.031, 0.013, 0.079 |
| R² (%) | 71,295; 12.18, 13.94, 0.26, 6.93, 32.17 | 91,885; 11.968, 13.640, 0.257, 6.855, 31.603 |

The reconstruction has 20,590 more fits, 28.9% relative to the published 71,295; the published count is 22.4% below the reconstructed 91,885. This corrected count omits 169 fits with at least one unverified earnings/price currency ratio. Means and central quantiles remain close, and the R² distribution is close throughout. Alpha and beta SDs remain much higher. Aggregate summaries show long tails (α minimum −39.209, maximum 1.221; β minimum −41.767, maximum 140.753; β p1–p99 is −0.265 to 0.382). The article does not state a trimming or winsorization rule, so the remaining fits stay in the baseline.

| Specification | Fits | Mean α | SD α | Mean β | SD β | Mean R² (%) | SD R² (%) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Inclusive RETX, anchors through 2005 (primary) | 91,885 | −0.001 | 0.252 | 0.022 | 0.734 | 11.968 | 13.640 |
| Inclusive RETX, anchors through 2008 | 103,066 | −0.001 | 0.239 | 0.023 | 0.700 | 12.176 | 13.892 |
| Prior-only timing, common timing-complete fits through 2005 | 86,574 | 0.001 | 0.245 | 0.022 | 0.776 | 12.027 | 13.595 |
| Inclusive RET on common return-complete fits through 2005 | 91,885 | −0.001 | 0.253 | 0.022 | 0.738 | 12.040 | 13.686 |

The 2008 cutoff is below the paper's October 2009 first-submission date and is a time sensitivity only. The paper leaves the original construction window unspecified. Its 71,295 count is not used to select a start date, screen, or endpoint. The RET variant has the same number of complete fits as RETX in this local panel. The separate Stata exports contain all six distribution statistics for each variant.

Currency diagnostics for the final complete sample find 524,560 distinct quarter ratios: 524,491 same-currency and 69 requiring conversion. Those 69 ratios appear 146 times across overlapping windows and affect 127 retained fits. All conversions use unique positive FX legs at the exact prior-quarter price date. Before correction, 1,506 repeated window-quarter rows lacked verified prior-price currency and affected 169 fits; those ratios are now unavailable and the fits are excluded. All 524,560 retained ratio keys link through HIID to a dated SEC.M issue; 524,203 PRCCM values agree with PRCCQ within 0.00001 and 357 do not. MKVALTQ is unavailable for these keys, so the quote differences cannot be reconciled to a total market-equity identity. The 127 converted fits and 201 fits with a quote difference do not overlap the 323 fits with |β|>1.

Other construction diagnostics report 1,300,037 filtered Compustat quarterly rows, 627 materially ambiguous fiscal-quarter keys dropped, 3,314,979 monthly CRSP rows without duplicate PERMNO-month keys, 2,944,612 date-valid linked month rows, no PERMNO-month mappings to multiple GVKEYs after date validation, and 1,150,205 required fiscal months without a unique dated link. Of 1,265,377 firm-quarter candidates with a return-window join, 859,305 have all three monthly RETX and RET observations. These are data construction counts, not additional regression screens. The final SAS and Stata native stages completed successfully, and all five Stata cells are recorded successful.
