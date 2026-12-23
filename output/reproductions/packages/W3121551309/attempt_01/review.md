# Reconstruction review

## Target and execution

The only frozen baseline result is `h1_alpha` / `table4_model3`, Table 4 Model (3) for H1. The author deposit is an online appendix PDF; it contains no runnable code or analysis data. The prepared appendix, assessment and feasibility-review hashes match their frozen work-item values. The main paper, appendix and reviewed feasibility record supplied the design checks. The final source, notebook and output use relative paths only.

The final SAS reconstruction ran against the read-only local catalog. `runtime/build.log` records the full build and `runtime/normalize_bm.log` records the appended handoff normalization; `runtime/return_coverage_final.log` records a final aggregate coverage recount. The SAS build log has no errors. Native Stata logs in `logs/` confirm the SAS import, corrected baseline, descriptives and market-adjustment diagnostic all ran successfully. The private data file has 1,449,627 RavenPack-covered trade rows; Stata creates the paper-defined market-to-book ratio from the explicitly named SAS book-to-market field before selecting the regression sample.


## Preserved execution corrections

The first SAS attempt used the common RavenPack libref for the annual equity partitions; the native log recorded that the annual tables were not in that library. The catalog lists those tables in `ravenpack/full_edition`, so the final script uses a separate read-only `RPFULL` libref. The second attempt then stopped because this SAS release does not support `PROD` as a `PROC SUMMARY` statistic. The final script uses supported log-magnitude sums plus sign/zero counts for compounded returns and reuses return/factor windows at the unique security-date level. The failed logs and source snapshots remain under `runtime/`.

After that successful build, the paper’s Appendix definition and Table 1 confirmed that MB is market-to-book. The SAS handoff was normalized to retain the computed CEQ/ME field as `bm`; the matching rename block is appended to `build.sas` and its run is recorded in `runtime/normalize_bm.log`. Stata then formed the guarded reciprocal before sample filtering. The final transaction-level prior-window coverage recount is in `runtime/return_coverage_final.log`.

## Coverage and sample checks

The Table 1 sample has 1,376,567 transactions. Local CRSP daily returns and market returns and the daily four-factor file cover the required 2000–2012 return windows. RavenPack event dates are date-formatted UTC daily values, so the local catalog supports window-day matching but no intraday ordering. The date-effective CUSIP mapping counts unique, unmatched and ambiguous event links separately.

The aggregate screen flow is documented in `design.md`. It retains 1,475,135 trades after CRSP screens and 1,449,627 after RavenPack coverage. Of the covered trades, 1,380,801 have complete prior return windows, 68,266 have fewer observed CRSP return days than expected, and 560 have no prior CRSP return rows; there are no duplicate or overcounted prior windows. Post-trade factor estimation produces 1,448,405 usable fits, with 1,430,518 complete 180-calendar-day market windows. The 1,449,627 covered trades share 329,222 unique security-date windows, which are computed once and assigned to same-day trades; sales still receive an individual sign reversal.

The complete-case baseline sample is 1,376,494, 73 below the published count. The miss does not establish a data-vintage effect. The transaction screens, joins, coverage and missing prior-window cases are separately reported in the private aggregate SAS diagnostics and in the clean coverage statements above.

## Table 4 Model 3 comparison

Table 4 reports coefficient estimates with t-statistics in parentheses. The table below compares those values with the direct Stata regression. Stata’s exported table reports coefficients and two-sided p-values; the clustered t-statistics below are from the native regression log.

Correction note (December 23, 2026): an earlier comparison used the News Coverage IT estimate from Table 4 Model (4), the Ex EA specification. The frozen baseline is Model (3), whose published News Coverage IT coefficient is −0.017 (t = −4.10). Model (4)'s −0.015 (t = −3.84) is not the baseline comparison.

| Variable | Published coefficient (t) | Reconstructed coefficient (t) | Reconstructed p |
| --- | ---: | ---: | ---: |
| News Coverage IT | −0.017 (−4.10) | −0.0164 (−1.28) | 0.200 |
| News Coverage Non-IT | 0.007 (1.24) | −0.0019 (−2.05) | 0.040 |
| Size | −0.021 (−3.29) | 0.0019 (0.35) | 0.728 |
| MB | 0.001 (0.61) | −0.0000135 (−0.13) | 0.897 |
| Return | 0.050 (1.99) | 0.0017 (0.14) | 0.892 |
| STD | 0.349 (0.37) | 4.3703 (5.83) | <0.001 |
| R&D | 0.009 (0.47) | 0.0138 (0.61) | 0.543 |
| Trade Size | 0.001 (0.44) | −0.0058 (−2.37) | 0.018 |
| Trade Frequency | 0.000 (0.04) | 0.0048 (0.56) | 0.575 |

The reconstructed News Coverage IT coefficient (−0.0164) is close to the Model (3) published estimate (−0.017), but its clustered t-statistic (−1.28, p = 0.200) differs from the published t-statistic (−4.10). News Coverage Non-IT also differs: the published Model (3) estimate is 0.007 (t = 1.24), while the reconstruction is −0.0019 (t = −2.05, p = 0.040). Size, Return and Trade Size have direction or inference differences. The specification was not changed to improve agreement.

## Table 1 descriptive comparison

`tables/table1_descriptive_comparison.csv` contains the published and reconstructed N, mean, standard deviation, P10, P25, median, P75 and P90 for each main variable. The comparison uses the actual observations underlying the baseline regression, following the assigned template.

The corrected MB orientation brings the central MB distribution close to Table 1: the reconstructed mean, median and P90 are 5.275, 3.392 and 10.362 versus 5.123, 3.288 and 10.869. The reconstructed MB standard deviation is 39.651 versus 5.505. The main news and Return descriptives also differ: News Coverage IT mean is 0.657 versus 0.971; News Coverage Non-IT is 1.995 versus 1.097; Return is 0.373 versus 0.268. Alpha is 0.014 versus 0.006. STD and R&D are close at 0.029 versus 0.028 and 0.573 versus 0.580. Trade Size and Trade Frequency means are 10.321 and 4.853 versus 10.213 and 4.943.

Appendix page 28 defines MB as market-to-book; Section 3.3 also describes it as market-to-book. Compustat CEQ is in USD millions while CRSP `PRC × SHROUT` is in USD thousands, so SAS retains CEQ/ME as `bm` and the Stata import cell forms `mb=1/bm` only for nonmissing, nonzero `bm`, before regression sample selection. The source article contains no winsorization rule, so the reciprocal is not winsorized. The unusually high MB dispersion remains unresolved. The news and Return moment differences also remain unresolved; no cause is attributed to local data vintages without evidence.

## Market-adjustment diagnostic

The paper describes Return as market-adjusted stock returns over days −360 to −1 but does not define the compounding convention. The primary construction compounds stock and value-weighted market returns separately, then subtracts. The review-required alternative compounds daily `(1 + RET − VWRETD)`. Both use the same 1,376,494 complete-case observations; the alternative loses no observations. The primary Return coefficient is 0.001673 (p=0.892); the daily-adjusted coefficient is 0.000659 (p=0.963). News Coverage IT remains −0.0164 (p=0.200) and −0.0164 (p=0.201), respectively. Results are in `tables/diagnostic_market_adjustment_common.csv`.

## Remaining assumptions

The paper does not identify the estimator for Table 4 Model (3), specify SIC granularity, provide an officer/director role-code crosswalk, state a minimum factor-window observation count, or define the zero-count trade-frequency transform. This reconstruction uses OLS, two-digit SIC fixed effects, the documented best-effort role set, at least six nonmissing daily factor observations for an estimable four-factor regression, and `ln(1 + prior screened trade count)`. The event-day and accounting as-of definitions are documented in `design.md`. No missing observed values are invented.

The final SAS log records one PROC REG warning that the `exret` range was small relative to its mean for one factor-fit group. Its alpha was retained; this leaves a possible precision issue for that single fitted outcome.
