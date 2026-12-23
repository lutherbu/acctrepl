# Reconstruction design

## Paper specification

The targets are the annual accrual-quality regressions and coefficient trends in Bushman, Lerman, and Zhang, “The Changing Landscape of Accrual Accounting.” The main paper’s printed pages 49–50 describe the sample and accrual/cash-flow construction; printed pages 51–52 describe the annual and time-series analyses; printed pages 55–56 describe the Dechow–Dichev specification and its coefficient trends. The supplied Internet Appendix was retained as the assigned deposit evidence; no author code was run.

The original window is fiscal years 1964–2014. Table 2 annual targets cover levels and changes through 2014. Table 3 annual Dechow–Dichev targets end in 2013 because the equation needs current-year CFO and one-year leads through 2014. All monetary inputs are ratios to average assets.

## Source and firm-year construction

The analysis reads the current local Compustat annual fundamentals vintage for domestic industrial consolidated standard annual records (`INDL/C/STD/D`) for fiscal years 1962–2014. Fiscal years 1962–1963 supply the required lag history. For each GVKEY/fiscal year, the latest DATADATE is retained. A dated CRSP/Compustat link and date-valid `DSENAMES.SICCD` are used only when Compustat historical SIC (`SICH`) is missing or invalid; a valid Compustat historical SIC takes priority. Dated link types LC/LU and primary links before secondary links are applied. Unresolved industry is excluded. SIC 6000–6999 financial firms are excluded in the main reconstruction.

The source contains 448,153 eligible input rows over the studied window and 448,146 unique latest GVKEY/fiscal-year keys; there were seven discarded older duplicates and no tied latest records. The final key-preserving joins use GVKEY and exact fiscal year for lags/leads. No many-to-many merge or row-order lag is used. Rows whose fiscal-year date gap is not 12 months are retained and counted; this is not an additional paper screen.

For the average-assets denominator, current and prior assets must both be positive, both currency codes must be present, and the codes must agree. This keeps numerator components and the two-period denominator in one reporting currency, without translating currencies. Ratios and changes built from unavailable or noncomparable amount inputs are left missing. The source audit counted 348 current/prior currency changes and 4,336 non-12-month fiscal-year transitions; these checks are not evidence that every otherwise eligible row has complete model inputs.

## Variables and annual estimators

For fiscal years through 1987, total accruals scaled by average assets are

`TACC = ((ACT − CHE) − (ACT[t−1] − CHE[t−1]) − ((LCT − DLC) − (LCT[t−1] − DLC[t−1])) − DP) / average assets`.

Cash flow from operations is `CFO = IB / average assets − TACC`. From fiscal year 1988, `TACC = (IBC − OANCF) / average assets` and `CFO = OANCF / average assets`. Each adjacent-year construction is keyed to the exact preceding GVKEY/fiscal-year observation. Changes are `ΔTACC[t] = TACC[t] − TACC[t−1]` and `ΔCFO[t] = CFO[t] − CFO[t−1]`.

For each year and model-specific eligible sample, Stata winsorizes that model’s dependent and explanatory variables at the first and 99th percentiles, then estimates OLS:

- **Levels:** `TACC[t] = α + β CFO[t] + ε[t]`.
- **Changes:** `ΔTACC[t] = α + β ΔCFO[t] + ε[t]`.
- **Dechow–Dichev:** `TACC[t] = α + βL CFO[t−1] + βC CFO[t] + βF CFO[t+1] + ε[t]`.

The last model requires nonmissing lag/current/lead CFO for fiscal years 1964–2013. Descriptive output summarizes the model-specific winsorized inputs and is not an additional estimation target. The native aggregate tables use one column per year; `LYYYY`, `CYYYY`, and `DYYYY` map directly to `year_YYYY` for the corresponding frozen model IDs.

The portable Stata notebook uses the promoted-package relative path `../../../resources/ado`. In staging, the unchanged native `.do` used its staging-relative locator into `git/output/reproductions/resources/ado`; the promoted locator resolves to that same resource directory and approved `asreg` implementation. Normalizing this location string, with the native log open/close wrapper removed, leaves identical executable analysis commands.

## Acquisition screen and coverage variants

The paper excludes significant acquisition activity using acquisitions-to-sales above five percent but does not state how a missing AQS is treated. The primary, conservative observed-only rule requires positive SALE and observed AQS no greater than 5% of SALE. A missing AQS is treated as unknown and excluded from this baseline; it is never set to zero. The source has no observed AQS in 1964–1972; only two rows have observed AQS in 1973, and none pass the baseline screen. Therefore the frozen strict-baseline annual fits for all three models are blocked in 1964–1973. No diagnostic sample is substituted for those baseline pairs.

Two separately labeled analyses show the sensitivity to this ambiguity:

1. **Unknown AQS retained:** exclude only observed AQS/SALE above 5%, retain missing-AQS rows without imputation, and continue to require positive SALE. This estimates levels and changes for all 1964–2014 years and Dechow–Dichev for 1964–2013.
2. **Footnote 7 screen-off sensitivity:** retain positive-SALE rows regardless of observed or missing AQS, including observed large acquisitions. This is a distinct sensitivity motivated by the paper’s footnote 7 statement that results are robust to including large-acquisition firm-years. It does not include financial firms or claim to reproduce every unspecified footnote 7 alternative.

Summed annual estimation N is 153,563 for strict-baseline levels, 141,133 for changes, and 128,911 for Dechow–Dichev. Strict annual support is 1974–2014 for levels/changes and 1974–2013 for Dechow–Dichev. The unknown-AQS-retained diagnostic totals 217,528, 200,974, and 182,217, respectively. The footnote 7 screen-off sensitivity totals 233,162, 215,360, and 195,299. These are sums across year-specific regressions, not unique-firm counts. The corresponding aggregate coverage file is retained privately as `tables/sample_counts.csv` and is not a proposed release member or fit reference.

The decline in AQS availability is especially visible late in the window: strict-baseline levels N falls to 920, 654, 536, and 459 in 2011–2014, respectively. For context, the source audit finds 1,905, 1,560, 1,308, and 1,282 nonmissing AQS values in those years before all model-specific requirements. The output counts also reflect industry, positive-sales, currency, accounting-input and, for the change/DD models, lag/lead eligibility. These are coverage losses, not evidence that missing AQS means no acquisition.

An independent aggregate scale diagnostic supplied with the assignment found that a 2013 SICH-only, nonfinancial, known-AQS sample of 532 observations still had a winsorized TACC first percentile of −6.158 and CFO first percentile of −1.857. In a broader 2014 unknown-AQS-included universe, TACC’s first percentile was −6.690 versus −0.750 among observations with average assets at least $5 million. These figures are a separate diagnostic, do not define a new screen, and illustrate why extreme scaling may affect the much larger post-2000 coefficients even after winsorization. No asset-size screen is imposed.

## Time trends and evidence

The trend regressions use `time = fiscal year − 1964` and Newey–West standard errors with lag 3. Table 2 trends regress each annual levels/change CFO slope and each annual **adjusted** R-squared on time. Table 3 trends regress the annual lag, current, and lead CFO slopes and the annual adjusted R-squared on time. Under the strict baseline these use 41 annual observations (1974–2014) for Table 2 and 40 (1974–2013) for Table 3. Table 2’s annual columns map `T2LB/T2LR/T2CB/T2CR` to its four trend targets; Table 3 maps `T3L/T3C/T3F/T3R` to its four targets. The `.csv` files in `tables/` are the official numerical evidence referenced by `result.json`; `.md`, `.rtf`, and `.tex` carry the same native estimates in other formats.

The shortened strict-baseline window, severe AQS-coverage loss, selected contemporary Compustat vintage, and extreme accrual scaling leave material limits for comparison with the paper’s 1964–2014 discussion and its reported sample. The estimated coefficients and trends differ materially from the published figures. The reported analyses are preserved as executed; no screen or model was tuned to published values.
