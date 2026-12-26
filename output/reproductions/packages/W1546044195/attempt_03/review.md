# Independent review

The full source and construction assessment below is retained from the predecessor review. For this fresh layout repair I rechecked the unchanged design, build and sample declarations, the D/icc_support evidence, and native exports. The only analysis-code changes are compact labels and column widths in the three descriptive cells. The science, model rows, units, inference, samples, and all baseline and sensitivity estimates remain unchanged.

## Target and source reconciliation

The reconstruction estimates the final full-control specifications in Table 4 Panels B, C, and D: RPOJ, RIV1, and RIV2, respectively. The paper describes annual formation observations from 1984–1998 at June 30, with at least five FY1 analysts, market equity of at least USD 100 million, positive EPS1 and EPS2, and available long-term growth (printed pp. 407–409). The design follows the last full-control row in each panel. Table 4 displays four coefficient rows per panel although its note summarizes three control sets; the assigned row is the last one, with EARNVAR, beta, UNSYST, leverage, size, LTG, book-to-market, and prior-year industry premium.

There is an unresolved published count discrepancy: the annual observations in Tables 1 and 3 sum to 15,585, while Table 4 reports 15,872. Neither is used as a screen. The corresponding build samples are 12,938 RPOJ observations and 13,242 observations for each RIV model. Those are each model's exact Stata estimation samples; the descriptive tables use the same members. Relative to Table 4's printed count, the build has 2,934 fewer RPOJ observations and 2,630 fewer observations in each RIV fit.

## Construction and timing assessment

The code uses June 30 CRSP price and shares, computes market equity in USD millions from CRSP shares outstanding in thousands, and applies the five-analyst and USD 100 million screens. Current I/B/E/S EPS1, EPS2, and dispersion are taken from the unadjusted US summary and translated to June share units using the CRSP share adjustment factor from STATPERS to June month-end. The EPS0 input for valuation is the adjusted actual from STATSUM; it is brought to June units through a verified same-ticker raw/adjusted forecast-pair ratio and the current June share factor. Historical adjusted summaries are not adjusted a second time. Dividend, EPS0, book, price, and market-equity inputs are kept on compatible per-share and currency bases.

For OJ, the build uses the paper's short-term growth blend, perpetual growth equal to the 10-year Treasury yield less three percentage points, and payout rule, including the bounded asset-based fallback when EPS0 is not positive. RIV uses EPS1, EPS2, EPS3 = EPS2 × (1 + LTG), fades ROE from year 3 to the industry target in years 4–12, and capitalizes year-12 residual income. RIV1 uses the moving median of nonnegative historical ROEs; RIV2 uses all prior ROEs and caps its target between the risk-free rate and 20%. The beginning-book roll-forward only bridges a consecutive Compustat fiscal year with unchanged year-end month and uses aligned EPS0 and dividends. An independent valuation identity check reproduced the RIV roots; all retained roots are interior, with no endpoint hits.

The risk controls follow the stated windows: beta uses 60 prior monthly observations and is clipped to [0.2, 4] only when estimable; gaps remain missing. UNSYST is the prior-year daily market-model residual variance, on decimal-return units. A residual-SD version is reported separately because the article does not state a return storage scale. RPIND for 1984 uses the 1983 support; its industry map is the accepted 1997-vintage FF48 map, and valid Compustat SIC is supplemented by date-effective CRSP SIC through CCM where needed. Historical SIC coverage and vintage remain limitations.

The five-year EARNVAR histories require five exact fiscal-end matches on the same I/B/E/S ticker and actual earnings public by June. Supplementary local `COMP.FUNDQ` supplies a unique exact GVKEY/DATADATE Q4 RDQ only when the I/B/E/S actual announcement date is missing; it never replaces the I/B/E/S earnings value. The same dated Q4 source is used to date historical ROE availability when a unique match exists, with the documented four-month convention otherwise. The frozen preparation does not bind this quarterly file; it is declared as a supplementary source in `submission.json` and its date, key, fields, use, and limitations are described in `design.md`. The preflight comparison found 302 exact RDQ/IBES dates among 1,121 matched pairs and 1,091 within seven days, so RDQ is a proxy rather than an equivalent announcement date. Strict observed I/B/E/S-date support is 10,944 histories versus 14,457 usable EARNVAR rows with the date proxy.

The 1984–1998 factor was estimated on 14,457 complete observations, with the same scoring coefficients applied to the 1983 lag support. Its logged-component loadings are 0.882 for MAE, 0.816 for EPS variation, and 0.605 for dispersion; it explains 60.3% of standardized variance. The paper reports loadings of 0.95, 0.90, and 0.80 and more than 65% explained variance. This is a material measurement gap and the paper's weights were not imposed. Current FY1 records with a fiscal period already ended are retained in the primary reconstruction in light of the paper's discussion of announcement-driven I/B/E/S updates; the separate forward-only and already-announced sensitivities expose that timing choice. Among 21,869 linked outcome-panel rows, 577 FY1 periods had ended before STATPERS and 203 had an exact same-period actual public by June.

## Results and interpretation

The coefficient estimates below are from the exported full-control table. Parentheses in the exports contain two-sided p-values, as required by the assigned notebook template; the paper prints t-statistics.

| Term | RPOJ | RIV1 | RIV2 |
| --- | ---: | ---: | ---: |
| Beta | 0.701 (0.000) | 0.615 (0.000) | 0.124 (0.014) |
| UNSYST | 1099.780 (0.000) | 1527.361 (0.000) | 403.333 (0.000) |
| EARNVAR | 0.624 (0.000) | -0.342 (0.000) | -0.218 (0.000) |
| ln(D/M) | 0.184 (0.000) | 0.088 (0.000) | 0.130 (0.000) |
| ln(M; USD millions) | 0.083 (0.000) | 0.306 (0.000) | 0.188 (0.000) |
| LTG | 9.835 (0.000) | 12.695 (0.000) | 8.918 (0.000) |
| ln(B/M) | 1.249 (0.000) | 3.637 (0.000) | 3.328 (0.000) |
| RPIND | 0.007 (0.537) | 0.346 (0.000) | 0.614 (0.000) |
| N | 12,938 | 13,242 | 13,242 |
| Adjusted R-squared | 0.255 | 0.455 | 0.583 |

The displayed signs agree with the full-control rows in the paper. The main qualitative exception is inference on RPIND: its RPOJ estimate is near zero and insignificant (p = .537), while the RIV estimates are positive and significant. The RIV EARNVAR estimates are more negative than the paper's printed values, and debt-to-market estimates are substantially smaller. The RIV2 adjusted R-squared is 4.5 percentage points above the printed 0.538; the RPOJ and RIV1 values are 3.1 and 2.5 points below their printed 0.286 and 0.480.

UNSYST is especially scale-sensitive. The decimal-return variance coefficients are much larger than the paper's printed 28.92, 45.50, and 27.09. Replacing variance with residual SD leaves N unchanged but changes adjusted R-squared to 0.301, 0.517, and 0.582. Because the source does not specify the return storage convention and the transformation is consequential, these slopes should not be interpreted as a close quantitative match. The remaining one-definition sensitivities also show dependence on measurement and support: `ln(1+D/M)` raises N to 13,703/14,011/14,011 and adjusted R-squared to 0.297/0.550/0.620; signed-mean CV uses 12,514/12,800/12,800 observations and yields 0.299/0.532/0.595. These are separately labeled variants, not replacements for the source-based baseline.

The evidence supports positive associations for beta, LTG, and book-to-market in all three fits, but it does not reproduce the paper's magnitudes, factor loadings, sample size, or the OJ prior-industry-premium result. Inference is conventional pooled-OLS inference because the article does not identify clustering or another covariance correction. This limits the interpretation of the printed p-values. The supplementary RDQ date proxy, historical industry fallback and vintage, UNSYST scale, and the published N discrepancy are further concrete limits. The full baseline and sensitivity exports are in `tables/`.

## Layout repair and independent verification

The three descriptive panels use short labels; `design.md` retains their units and definitions, including percentage-point premiums, decimal growth, log-ratio bases, the EARNVAR factor score, and decimal-return UNSYST variance. Their `esttab` calls add `compress varwidth(29) modelwidth(7)`; exports remain generated directly by Stata and were not hand-edited.

The registered reuse check accepted two datasets from attempt 02. The reused `data/reg.dta` SHA-256 begins `c985c691` and matches the predecessor hash. Each descriptive panel retains nine rows and the same five summary values for each row. The model-specific Ns are 12,938 for RPOJ and 13,242 for each RIV model. After normalizing export whitespace, all descriptive values match the predecessor, including the repeated N rows. The full-control CSV and all sensitivity CSVs are byte-identical to attempt 02, so the coefficients, fit statistics, and sensitivity estimates are unchanged.

The RTF tables are 6.158 inches wide. The repaired TeX tables fit the 10-point A4 and Letter text blocks; the current TeX and RTF rendering was independently checked. The 15,585 count in Tables 1 and 3 and the Table 4 count of 15,872 remain an unresolved paper discrepancy, not a selection rule. The supplementary local `COMP.FUNDQ` Q4 `RDQ` date proxy remains disclosed as a pre-approved source for missing I/B/E/S announcement dates and historical ROE availability dates; it never replaces I/B/E/S earnings.

