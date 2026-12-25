# Independent review notes

This review checks the three Table 2 baseline fits against the paper's Table 1 (PDF p. 15), Table 2 (PDF p. 17), Appendix A (PDF pp. 36–37), Appendix B (PDF pp. 37–38), and the deposited step description (pp. 1–2). The reconstruction uses the assigned prepared inputs and its own SAS/Stata code; it does not execute the author's analysis program.

## Baseline results

All fits use OLS with an intercept, fiscal-year and two-digit SIC indicators, and county-clustered standard errors. Each sample requires complete common controls and at least one TA-ETR or TA-CETR outcome; each model then requires its own nonmissing outcome. Continuous outcomes and controls are winsorized at pooled 1st/99th percentiles in that common pool.

| Fit | N | County clusters | R-squared | Adjusted R-squared | Social-capital coefficient (clustered SE), two-sided p |
| --- | ---: | ---: | ---: | ---: | ---: |
| TA-ETR | 8,621 | 315 | 0.126 | 0.116 | 0.005158 (0.004362), p=0.238 |
| TA-CETR | 8,409 | 313 | 0.118 | 0.108 | -0.001548 (0.005946), p=0.795 |
| DTAX, common baseline eligibility | 7,847 | 303 | 0.082 | 0.071 | -0.012212 (0.009586), p=0.204 |

Table 2 reports social-capital coefficients of -0.005 (t=-3.25), -0.007 (t=-3.23), and -0.004 (t=-2.72), with N of 63,807, 63,807, and 32,241 and adjusted R-squared of 0.127, 0.121, and 0.071. The supported-sample N is substantially smaller. Adjusted fit is close for DTAX and lower for the two ETR outcomes. Under the native SAS PC1 sign, the TA-ETR point estimate also has the opposite sign. PC1 is positively loaded on Pvote in all four waves, so no post-estimation sign flip is applied. Reversing the arbitrary PC sign would reverse the displayed coefficient signs but would leave the small absolute t-statistics and nonsignificance unchanged; the reported inference therefore does not reproduce the paper's significant social-capital relation.

## Sample coverage and attrition

The declared fiscal-year window remains 1990–2012, but the supported county-control overlap is FY2000–2012. No usable county or validated filing-location control enters the 1990–1999 panel. Decennial 2000 county measures are carried forward within the same FIPS through FY2004, then annual ACS one-year measures replace them for FY2005–2012. The 2000–2004 carry-forward and 2005–2012 ACS coverage use observed county rows only; no missing county is invented. Annual matched headquarters/county firm-years range from 1,828 to 2,517 across FY2000–2012. ACS1 covers 787–825 county rows per year from 2005 through 2012.

Candidate filings are selected from the dated 10-K index and dated SEC–GVKEY links. Each distinct indexed cleaned filing is read once; all filer CIK blocks are retained, then the exact target CIK, closed SEC header, report date, one BUSINESS ADDRESS, and concordant city/state/ZIP are required. The ZIP must map to a unique county in the 2010 ZCTA relation. The one-file 2012 pilot supports the header parser but is not treated as whole-roster coverage. The paper's 1993 location carryback to 1990–1992 is omitted because it is not supported by the assigned historical county inputs.

The common-period sensitivity restricted to FY2000 plus FY2005–2012 has N=6,113, 5,976, and 5,639. Its social-capital estimates are 0.004853 (p=0.386), 0.001865 (p=0.785), and -0.012170 (p=0.209), respectively. This preserves the predecessor's earlier observed-vintage window; the extended FY2001–2004 carry-forward does not change the substantive inference.

## Social-capital construction

Appendix B defines Nccs per 10,000 population and Assn per 100,000 population. Nccs uses raw nonprofit counts; Assn sums the ten raw organization categories in the assigned NRCRD workbooks. Population is taken from supplemental columns in those same workbooks (`pop90`, `pop97`, `pop05`, and `pop09`). For 1990, the raw Nccs count is estimated by dividing the 1997 count by one plus the average of the 1997–2005 and 2005–2009 growth rates, then divided by 1990 population per 10,000. This corrects the initial attempt's 1990 direction and missing per-capita scaling.

One correlation-matrix PCA is estimated on complete county components in each wave. The PCA sample counts are 2,426, 3,100, 3,107, and 3,106 for 1990, 1997, 2005, and 2009. Native PC1 Pvote loadings are positive in all waves; the only negative loading among the sixteen wave/component loadings is the 2009 Respn loading (-0.058439). The direct SAS PROC PRINCOMP score is retained. The printed Nccs average counts of 354, 443, and 495 for 1997, 2005, and 2009 correspond to the workbook raw-count means 353.943, 443.735, and 494.434 after rounding.

Before winsorization, supported-sample social-capital means and standard deviations are -0.633 and 0.878 for TA-ETR, -0.635 and 0.879 for TA-CETR, and -0.640 and 0.877 for DTAX. Table 1 reports -0.530 and 0.869 for its larger full sample. The corrected scale is close to the published moments, unlike the unscaled-count construction, though its supported-sample distribution remains different.

## Foreign-income definition check

Appendix A specifies continuous foreign income as PIFO divided by beginning assets, with missing PIFO set to zero. Table 1 instead names `Dummy(Foreign income)` and reports mean 0.263 and standard deviation 0.440. The primary fit follows Appendix A. On the supported common TA-ETR sample, the raw PIFO ratio yields nonzero and positive indicator means of 0.399 and 0.342.

Replacing the continuous ratio with a nonzero-PIFO indicator gives social-capital estimates of 0.004191 (p=0.338), -0.001475 (p=0.804), and -0.013259 (p=0.154) for TA-ETR, TA-CETR, and DTAX. Using a positive-PIFO indicator gives 0.004276 (p=0.327), -0.001144 (p=0.848), and -0.012834 (p=0.170). Both variants use the same common eligible observations and derive the indicators from the untrimmed ratio before winsorization. Neither resolves the Table 1/Table 2 wording discrepancy or materially changes social-capital inference.

## DTAX and additional sensitivities

DTAX follows Appendix A's permanent book-tax difference construction and first-stage scaling by beginning assets. The first stage is estimated by fiscal year and contemporaneous two-digit SIC over the broader eligible domestic consolidated Compustat universe; it uses `1/AT(t−1)` as the intercept regressor without a separate constant. Only full-rank groups with residual degrees of freedom contribute residuals. The Table 2 fit uses the same-year residual as written in `DTAX_t = epsilon_i,t` and the common baseline eligible pool.

A DTAX-only eligibility fit, which does not require either ETR outcome, has N=10,792, R-squared 0.0946, adjusted R-squared 0.0870, and social coefficient -0.018071 (SE 0.010335, p=0.081). A one-year lagged-residual timing sensitivity has N=7,214, R-squared 0.0777, adjusted R-squared 0.0661, and coefficient -0.025802 (SE 0.009995, p=0.010). Appendix A's prose calls DTAX a t-1 measure while its formula specifies the contemporaneous residual, so the same-year result remains primary.

## Remaining limitations

- The original county-control panel and paper's 1990–1992 address carryback are unavailable. The 2010 ZCTA-to-county relationship approximates postal geography; split and unresolved mappings are excluded.
- The source describes median per-capita income, but the assigned Census data support log median household income and mean-to-median household income inequality. ITEP 2026.3 replaces the unavailable original Council of State Governments state-rate series.
- The paper does not report PCA loadings or a sign convention. This reconstruction uses the native sign and reports the scale and inference discrepancy rather than orienting the score to match Table 2.
- The paper does not report the full DTAX first-stage universe or minimum group size. The eligibility and full-rank rule used here are explicit and were not selected to match published N.
- The assigned FUNDA handoff supplies no dated exchange-rate series. Non-USD and current/prior currency-switch observations are not translated.
