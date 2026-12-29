# Review of W1532913612, attempt 2 (independent reviewer)

Verdict: accept as a best-effort execution of the six baseline fits. Executed successfully; numerical agreement with the paper is partial (research-interest signs and significance agree, magnitudes and samples do not).

Page numbers are physical PDF pages (journal page = page + 894).

## Sources checked

The paper (definitions pp.5-7, 13-15, 18, 20-26, 33-34), the model record, the accepted preparation, the coordinator's decisions, design.md, build.sas, stata.ipynb, the logs and the exported tables.

## Independent recomputation

The reviewer's own Python code rebuilt every variable from fresh raw extracts (FUNDQ, FUNDA, COMPANY, CCM, MSF, DSF share factors, IBCRSPHIST, STATSUMU, DETU, ACTU), for all firm-years rather than a random subset, and compared with attempt 1's estimation samples.

| Sample | Builder rows | Reviewer rows | Rows in one only | Match rate, every variable |
| --- | --- | --- | --- | --- |
| Coverage | 28,279 | 28,279 | 0 | 100% |
| Accuracy | 29,858 | 29,858 | 0 | 100% |
| Dispersion | 24,341 | 24,341 | 0 | 100% |

This covers CompAcct4 and CompAcctInd (all peers, 62 two-digit industries in the coverage sample, median peer pool from 5 to 385 firms), Predictability, Volatility Earn, Volatility Ret, Coverage, Accuracy, Dispersion and all controls. Equation (2) alpha and beta are not stored by the build; they are verified only through the exact comparability values. Tolerance: relative 1e-6 (largest difference about 1e-14).

Two differences arose during the review and were traced to the reviewer's extract or code: a CSV export that rounded CRSP returns, and a missing 10-day limit on the share-factor lookup. The limit is a convention of the build; the final match applies it.

Share basis: 3,632 accuracy rows and 147 dispersion rows have a CRSP factor change between the price date and the forecast or announcement; all match. A data check on the 3,436 rows with a change between forecast and announcement shows the restatement works on the data: median |forecast error|/price is 0.0072 restated and 0.0255 without restating the actual. For 184 rows with a large split the unrestated error is under a third of the restated one, which may reflect an I/B/E/S actual on the older basis or a split-date mismatch; these rows were not examined one by one.

## Regressions

All six fits were re-estimated with the reviewer's own two-way fixed-effect and two-way clustered code. Coefficients and standard errors agree (relative differences below 1e-11), as do N, clusters, singletons and adjusted R-squared.

| Fit | N | Singletons dropped | Firm clusters | Year clusters |
| --- | --- | --- | --- | --- |
| Table 6 (1), (2) | 28,279 | 0 | 4,351 | 24 |
| Table 7 (1), (2) | 29,857 | 1 | 4,381 | 24 |
| Table 7 (3), (4) | 24,340 | 1 | 3,667 | 24 |

Fixed effects are two-digit SIC and year t; clusters are gvkey and year t. The descriptive tables for Table 7 include the one singleton (29,858 and 24,341 rows).

## Timing, records and dates

- Comparability, volatilities, Predictability and controls are measured at December of year t. Coverage, forecasts and actuals refer to the December t+1 period. Price is at the end of t.
- Consensus: the first summary record with a mean in calendar year t+1. In the accuracy sample 28,301 of 29,858 are January records and 1,557 later months (firms first covered later in the year); 26,290 carry FPI 2 and 3,568 FPI 1, because in January the prior year is usually not yet announced.
- Announcement date: I/B/E/S, else Compustat RDQ. RDQ supplies 1,308 accuracy rows, all 1982-1989. Where both exist (28,198 rows) they are the same day in 75.0% and within 3 days in 96.6%.
- Horizons above 450 days: 403 accuracy rows (maximum 4,253 days). 395 use the I/B/E/S date; 229 are at 450-480 days, 108 at 480-550, 51 at 550-730 and 15 above 730. Most are dated after mid-April of t+2; for 142 of the 345 with an RDQ, RDQ implies 450 days or less, so some I/B/E/S dates look like late database entries. No filter was added. Diagnostic in the reviewer's code only: dropping them gives CompAcct4 143.8 (t 4.53) against 154.0 (4.68) for accuracy and -42.1 (-4.17) against -42.0 (-4.11) for dispersion. The comparability results do not depend on them; the Days coefficient moves (accuracy -3.11 against -4.18).
- Yearly counts of substituted dates and long horizons: tables/announcement_dates_by_year.csv.

## Units

- CompAcct enters the paper's regressions in decimals: p.25 computes "0.10 (=0.018 x 5.70)" from a standard deviation printed as 1.8 in Table 5, whose panel A is headed "All Numbers Are in %" (p.22). p.26 does the same with 62.63. The build's decimals are therefore on the coefficient's scale; its Table 5 counterparts are the build's values times 100.
- Accuracy and Dispersion are multiplied by 100 (Accuracy by -100) (pp.21, 34), consistent with the p.26 calculations.
- SUE, Neg SI, Volatility Earn and Volatility Ret: the paper states no multiplier. The build keeps decimals. SUE and Neg SI coefficient magnitudes therefore cannot be compared with certainty.

## Name screens

In the reviewer's count, 4,485 of 48,935 December firm-years with a fit are removed (the build's count is 4,484 of 48,929; the six-row difference at the fit step was not traced and is gone by the peer screen): Group/Grp 2,475, Holding/Hldg 1,549, LP 341, GP 102, ADR/ADS 18 (GP is Compustat's abbreviation of Group). Tested on constructed names and on the company file: no substring false positives found. One parsing defect: names written "(HOLDINGS)" or "(GROUP)" were missed, and "&GROUP" still is. The parenthesis case is repaired here; it changed no estimate. The similar-name pair rule removes 0.018% of within-industry pairs and no firm-year at the peer screen (43,857 with or without it); the literal firm-level reading removes 942 firm-years. Names are current Compustat header names, so a renamed firm is screened on its latest name.

## Changes in attempt 2

1. build.sas: parentheses are treated as separators in the name screen.
2. build.sas: new aggregate table tables/announcement_dates_by_year.csv.
3. design.md: the similar-name reason is marked as our reading (the footnote's stated aim refers to parents and subsidiaries); the per-share form of Predictability is attributed to the cited source and marked as not re-checked; a note on long horizons was added.

The data were rebuilt. All 18 estimate files are identical to attempt 1.

## Comparison with the paper

p-values in both are two-sided; the paper prints t statistics. A one-sided test in the predicted direction halves the p-value and changes no conclusion.

| Fit | Paper coef (t) | Ours coef (t) | Paper N | Ours N | Paper adj. R2 | Ours |
| --- | --- | --- | --- | --- | --- | --- |
| Coverage, CompAcct4 | 5.70 (9.37) | 4.58 (8.87) | 20,928 | 28,279 | 62.21% | 70.32% |
| Coverage, CompAcctInd | 3.18 (7.67) | 2.64 (7.60) | 20,928 | 28,279 | 62.24% | 70.34% |
| Accuracy, CompAcct4 | 62.63 (2.69) | 153.96 (4.68) | 19,187 | 29,857 | 11.49% | 25.29% |
| Accuracy, CompAcctInd | 36.64 (3.12) | 76.72 (3.68) | 19,187 | 29,857 | 11.54% | 25.05% |
| Dispersion, CompAcct4 | -13.34 (-2.81) | -41.96 (-4.11) | 14,544 | 24,340 | 16.77% | 38.95% |
| Dispersion, CompAcctInd | -9.53 (-3.33) | -23.73 (-3.85) | 14,544 | 24,340 | 17.20% | 39.30% |

All six comparability coefficients have the paper's sign and are significant at 1% two-sided. Accuracy and dispersion coefficients are two to three times the paper's.

Descriptives (percent): mean CompAcct4 -0.63 (paper -0.6), CompAcctInd -2.13 (-2.5); coverage sample. Accuracy mean -4.73 (-5.0), dispersion 1.03 (0.9).

Controls that differ in sign or inference include: Volatility Earn (paper accuracy -28.02, dispersion +12.25; ours +24.86, -3.84, reversed), Neg SI in dispersion (0.06, ours -4.38), Predictability in coverage (0.05 not significant, ours 0.14 significant), Book-Market and Depreciation in coverage. The variables were verified against design.md, so these are not coding errors against the design. Their cause is unknown.

The samples are 35% to 67% larger than the paper's. The paper states no panel years, and our 1982-2005 range is a convention; vintage and unpublished screens may also contribute, but no evidence isolates any cause.

## Sensitivities

Every variant keeps the sign of the comparability coefficient with |t| above 3, including annual Predictability, the literal name screen, years through 2008, I/B/E/S dates only and I/B/E/S-based SUE. The larger moves are: NUMEST as the coverage count (CompAcct4 3.61 against 4.80 on shared rows), years through 2008 (accuracy 174.3, dispersion -52.9), I/B/E/S-based SUE (accuracy 126.1 against 147.0 on the same rows) and keeping only I/B/E/S announcement dates (dispersion -32.4 against -42.0 in the primary sample, a change of sample).

## Checks of the outputs

validate and validate --with-results pass. The 36 .tex tables compile in a minimal document with pdflatex -no-shell-escape (36 pages, no errors).

## Limits and not checked

- The sensitivity samples and their variant variables were not independently recomputed.
- The attrition counts were compared with the reviewer's counts only at the final samples and the main screens, not step by step.
- Equation (2) coefficients were not compared directly.
- Links from reported rows to Stata terms (link-reported-results) were not drafted; the reviewer had seen the results.
- Conventions remain as listed in design.md and the decisions: sample years, similar-name rule and generic threshold, four-peer minimum, SIC fallback, FPI 1 coverage, R&D treatment, same-quarter assets, announcement-date fallback.
