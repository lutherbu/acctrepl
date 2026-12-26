# Independent scientific review

## Source and design

I checked Kim, Chung, and Firth, “Auditor Conservatism, Asymmetric Monitoring, and Earnings Management,” *Contemporary Accounting Research* 20(2) (2003), against the assigned Table 5 reconstruction. The paper defines total accruals in equation (1), the no-intercept annual two-digit-SIC accrual model in equation (2), the auditor-choice probit in equation (3), and the second-stage model in equation (4) (printed pp. 330–334). Its annual Fama–MacBeth description is on printed p. 342 and Table 5, including its 15-regression note, is on pp. 344–345. The pooled probit shown in Table 4 is not the annual selection model used here. The reconstructed equation (4) includes both share-decrease and share-increase indicators in every primary fit.

The assigned construction uses the named Compustat FUNDA and dated CCM/DSENAMES sources, with CO_INDUSTRY and static COMPANY SIC checked as alternatives. Industry assignment uses contemporaneous FUNDA SICH and a unique dated CRSP SIC fallback for missing or invalid historical values. The panel requires unique firm-years, a stable fiscal-year-end month during 1983–98, adjacent fiscal years for changes and lags, increasing report dates, and compatible USD values. The paper’s asset, book-equity, SIC, auditor-code, and minimum SIC2-year cell screens are represented. Equation (2) is fit by year and SIC2 without an intercept; its residual is the discretionary accrual measure and lagged DAC is linked only across adjacent years.

There are several limits on source equivalence. The available current Compustat annual file is not certified as the article’s 1999 PC-Plus Active/Research vintage. OANCF is unavailable in early years, so the full-period CFO proxy is IB−TAC; this is also used to form the equation (2) change in CFO. Only compatible USD observations are retained. The fiscal-year-end price is PRCC_F. The article names a fiscal-year-end P/E ratio but does not say which EPS field or whether extraordinary items are included. The fixed primary is PRCC_F/EPSFI; the common-support alternative uses PRCC_F/EPSFX. This source-silent choice is stated, and the alternative is reported without selecting a definition for its fit.

The raw share flags use strict increases above 10 percent and decreases below −10 percent after rounding the ratios to 1e−12. Exact boundary cases are excluded from both flags and counted separately: 15 at +10 percent and 2 at −10 percent in the eligible base; the AJEX-adjusted counts are 5 and 2. The split sensitivity multiplies raw CSHO growth by current/prior AJEX. The documented factor definition and aggregate split consistency check support this direction; they do not establish author-specific coding. AU=9 is pooled “other,” so a repeated 9 is only no reported code change, not evidence of continuing auditor identity. A strict identified-auditor sensitivity treats transitions touching 9 as unknown. No named codes 10–27 appear in the source support through 1987, so strict non-Big support is unavailable in 1984–87. Its comparison with the raw-code proxy is restricted to the same 1988–98 years, while sample membership differs.

## Annual coverage and estimability

All 15 annual auditor probits converged with full rank 8. Their estimation Ns sum to 53,543. Each of the full, Cp, and Cg equation (4) columns has 15 usable annual OLS fits; each fit has all ten nonconstant regressors and full rank, with residual degrees of freedom N−11. The table gives the actual annual Ns rather than only the pooled totals.

| Fiscal year | Probit N | Full N | Cp N | Cg N |
| ---: | ---: | ---: | ---: | ---: |
| 1984 | 3,000 | 1,959 | 874 | 1,068 |
| 1985 | 2,993 | 2,090 | 953 | 1,124 |
| 1986 | 3,158 | 2,117 | 916 | 1,185 |
| 1987 | 3,361 | 2,064 | 880 | 1,173 |
| 1988 | 3,134 | 2,281 | 1,022 | 1,249 |
| 1989 | 2,973 | 2,320 | 1,039 | 1,271 |
| 1990 | 2,946 | 2,333 | 1,042 | 1,281 |
| 1991 | 3,030 | 2,326 | 1,056 | 1,259 |
| 1992 | 3,290 | 2,415 | 1,090 | 1,308 |
| 1993 | 3,607 | 2,513 | 1,128 | 1,372 |
| 1994 | 3,823 | 2,649 | 1,173 | 1,460 |
| 1995 | 4,179 | 2,967 | 1,343 | 1,613 |
| 1996 | 4,649 | 3,077 | 1,348 | 1,717 |
| 1997 | 4,812 | 3,206 | 1,412 | 1,786 |
| 1998 | 4,588 | 3,478 | 1,618 | 1,843 |
| **Total** | **53,543** | **37,795** | **16,894** | **20,709** |

The first-stage yearly N ranges from 2,946 to 4,812. The second-stage fit ranges are 1,959–3,478 full, 874–1,618 Cp, and 1,068–1,843 Cg. No annual probit or baseline second-stage year was silently dropped. The strict auditor sensitivity has full rank for all 11 years in 1988–98; it is not estimable for the earlier years under the identified-code rule.

## Primary findings and comparison with Table 5

The reconstructed Table 5 estimates are equal-weight annual slope means. Full, Cp, and Cg B6 coefficients are −0.0963 (SE 0.0170; t=−5.65), −0.1147 (SE 0.0243; t=−4.72), and −0.0969 (SE 0.0182; t=−5.32). Mean annual adjusted R-squared is 0.083, 0.069, and 0.134. Table 5 reports B6 of −0.066, −0.076, and −0.046, with t-statistics −5.91, −3.69, and −4.31 and adjusted R-squared 0.123, 0.071, and 0.200. The negative B6 association is preserved in all three reconstructed columns; its magnitude is more negative and fit is lower in the full and Cg columns.

Other differences are material. The reconstructed Cp CFO slope is −0.019 (not statistically distinct from zero) against the reported −0.056 (t=−3.26); Cg CFO is −0.247 against −0.291. Reconstructed share-increase slopes are +0.013, +0.018, and +0.019 and significant in all three columns, compared with printed values −0.002, +0.004, and +0.003 that are not significant. Lagged DAC slopes are +0.191, +0.186, and +0.171 versus +0.136, +0.135, and +0.107. These differences remain visible under the fixed construction and are not used to retune it.

The exported p-values are two-sided and use degrees of freedom equal to the number of annual fits minus one (14 for these 15-year columns; 10 for the 11-year auditor comparison). The article reports t-statistics, not p-values or sidedness, so the exported p-values are reconstruction inference. `asreg` prints its own small-sample degrees of freedom in native output; those package-default p-values are not the p-values displayed in the tables.

The source says 33,163 total observations, 15,587 Cp, and 17,576 Cg. On a single final universe of 33,163 observations, a strict split above a within-cell median cannot exceed 16,581 observations, even before allowing for ties. The reported Cg count is therefore not attainable under a same-universe strict median split. This attempt uses a pre-screen SIC2-year CFO median: 192 ties remain in the full model and are excluded from both split models, yielding N=16,894 Cp and 20,709 Cg. A double-precision complete-case median alternative yields 18,766 Cp, 18,768 Cg, and 261 ties. Neither rule is tuned to the published counts.

## Sensitivities and diagnostics

The raw-share and AJEX-adjusted fits share the full-model support (N=37,795). B6 is −0.096 and −0.095. The share-decrease slope changes from −0.002 (p=.458) to −0.010 (p=.013), while the share-increase slope changes from +0.013 (p<.001) to +0.003 (p=.202). The adjustment materially changes these two contrasts, although not the main B6 estimate.

On common support N=37,552, the definitions table compares funded debt `(DLC+DLTT)/AT` with liabilities `LT/AT` and compares EPSFI with EPSFX in the first-stage P/E term. B6 is −0.098 under debt/EPSFI, −0.110 under LT/EPSFI, and −0.097 under debt/EPSFX. Leverage changes from −0.016 under funded debt to −0.056 under LT. The table labels the pooled concept “Financial leverage” and its shortened note maps the columns to the exact numerator definitions. The article does not resolve the EPS basis.

The same-window 1988–98 auditor comparison has 11 fits: the raw reported-code proxy has N=29,565 and B6 −0.107; the strict identified-auditor version has N=26,411 and B6 −0.131. These are matched in years only, not observations. The merger-adjusted reported-code fit is also shown separately and has the same full-sample B6 estimate to three decimals as the raw proxy. Signed Mills ratios have the expected sign on full-model support: among Big 6 observations, N=32,212, mean 0.219 and median 0.175; among non-Big 6 observations, N=5,583, mean −1.287 and median −1.248. These are close to the paper’s Table 1 summaries (Big 6 mean 0.222, median 0.176; non-Big 6 mean −1.307, median −1.231), but do not certify the source vintage or the published regression sample.

## Output review

The final registered SAS build and all three Stata cells completed successfully. Result validation passes with no warnings. I inspected the six Markdown tables, their headers and row widths, and all CSV tables with `csv.reader`; notes and coefficient rows are correctly delimited. The RTF width advisory reports no panel above 6.2 inches. The six TeX tables compile on A4 with no overfull-box or other width warnings after shortening the definitions note. The definitions label and note, share threshold note, and inference notes are generated from notebook source.
