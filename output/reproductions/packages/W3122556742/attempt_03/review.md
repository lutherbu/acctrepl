# Independent review: Brown and Tucker (2011), Table 3 columns 2 and 3

## Scope and source checks

I checked the assigned paper, approved preparation and source declarations, the frozen implementation, the corrected SAS construction, and the registered rebuild. The target is Table 3 columns 2 and 3 for fiscal years 1997–2006. The paper requires consecutive annual MD&A comparisons, current and prior total assets and diluted EPS, a fiscal year-end stock price of at least $1, and an unchanged fiscal-year-end month (PDF pp. 10, 14; printed pp. 318, 322). It extracts Items 7 and 7A after removing tables. Equation (1), the Table 3 note, and Appendix B support the accounting-change variables, missing-change zero fill, pooled winsorization, absolute decile ranks, and the fifth-order length adjustment (PDF pp. 15, 18–19, 36; printed pp. 323, 326–327, 344). The published annual counts are benchmarks, not additional construction criteria.

The construction retains the original domestic, consolidated, industrial, standard annual Compustat population, exact adjacent-fiscal-year pairing, same-month date requirement, original filing selection and Item 7/7A rules, daily CRSP return windows, and both registered regression specifications. The correction is limited to currency comparability for the annual EPS change and the dollar price screen, and to moving that eligibility screen ahead of the text corpus and score fit.

## Currency repair and pipeline

`CURCD` is kept on the unrestricted annual history. The code first selects the exact current and adjacent prior fiscal rows, checks report-date alignment, and then requires USD reporting currency on both rows. Blank currency is unknown and excluded; no currency conversion or stale-row substitution is used. The filter is applied before filing matches, document-frequency construction, Appendix B length adjustment, EPS alignment, accounting changes, zero filling, winsorization, and ranks. The unrestricted `t−2` row remains available for the start date of the CRSP return window and is not itself currency-filtered.

This changes the eligible text universe as well as the eligible accounting pairs. The corpus uses the union of the current and prior documents in qualifying pairs, with each distinct document counted once even when a filing is shared across eligible pairs. This follows the paper's definition of document frequency over sample documents (PDF pp. 7–8). The final model also retains a redundant USD/USD guard.

The exact filing paths continue to be derived from approved WRDSSEC metadata. Selected current and prior filings must match the same CIK/GVKEY and their exact report periods, and cleaned-file headers are checked against accession, form, CIK, and report date. The text scan anchors Item 7, retains intervening Item 7A, closes at the first following Item 8, removes tagged tables, and applies the documented 1,500-character minimum. The paper does not prescribe that minimum. Existing checks for cross references, contents-page headings, repeated sections, unmatched boundaries, stem mappings, and numeric term-frequency keys remain in place.

## Price-unit audit

The Research Insight guide identifies `PRCCF` as the fiscal-year-end close, adjusted for splits and stock dividends during the fiscal year, and notes that Canadian-company prices may be quoted in CAD (PDF pp. 674–675; printed pp. 624–625). A read-only check of the dated local `COMP.SECM` monthly record matched on `GVKEY`, `DATADATE`, and historical primary issue `HIID=IID` for the selected USD/USD accounting pairs. Of 26,745 pairs, 26,719 had an exact dated security-month row; all 26,719 were coded USD in `CURCDM`, with none coded CAD or another currency. Twenty-six pairs had no exact dated quote row. Two USD-coded rows had an absolute `PRCCM`/`PRCC_F` difference at the stated comparison tolerance. `COMP.SECM` is diagnostic only and is not a model input. I retain the source-defined `PRCC_F` screen and make no price substitution or conversion. The 26 unmatched quotes and two price differences remain limitations on direct quote confirmation.

## Results and comparison

The corrected construction uses the approved inputs and no additional data source or currency conversion. All 26,745 final rows have USD on both paired annual Compustat records.

The 40,360 USD/USD filing-pair candidates include 34,384 unique documents in the TF–IDF corpus. Each document enters the denominator once even when shared between eligible pair roles. The text parser processed 36,135 existing cleaned documents. The document–stem table contains 25,791,790 rows, with 89,784 stems in the DF table. The full dictionary has 93,970 distinct stems and 120,030 vocabulary forms; every form maps one-to-one, with zero key mismatches. One empty original-Porter output was mapped back to its source token. The corrected corpus contains 48 fewer unique documents than the signed predecessor.

The Appendix B length fit uses 26,745 observations, with R²=.0509. Rawscore mean and SD are .18709 and .18302; the fitted-score range is −.092171 to .303692, and residual Score SD is .17830. Brown and Tucker report rawscore mean .155 and SD .147, a fitted-score range of .044 to .266, and Score SD .142. The reconstruction therefore retains the prior material text-score differences; the USD/USD change was not chosen to improve alignment with the article.

| Fit | Regressor | Estimate | p-value |
| --- | --- | ---: | ---: |
| Column 2 | Split-adjusted EPS change rank | .0025196 | <.001 |
| Column 2 | Current-ratio change rank | .0015505 | .004 |
| Column 2 | Debt-due change rank | .0030144 | <.001 |
| Column 2 | Leverage change rank | .0040694 | <.001 |
| Column 2 | FCF change rank | −.0006333 | .196 |
| Column 2 | Weekly RET volatility change rank | .0013058 | .003 |
| Column 3 | Split-adjusted EPS change rank | .0024539 | <.001 |
| Column 3 | Mean LCR component rank | .0076981 | <.001 |
| Column 3 | Weekly RET volatility change rank | .0009636 | .025 |

Both main models use N=26,745 and 6,418 GVKEY clusters. Column 2 R²=.0452; column 3 R²=.0429. The firm-clustered EPS/LCR equality test is F(1, 6,417)=26.40 (p<.001). The EPSFI/EPSFX/raw-EPSFI comparison uses 26,736 common observations; the RET/RETX comparison uses 24,311.

The signed predecessor used 26,779 observations and 6,431 clusters. The currency guard removes 34 final rows, including five currency switches, and removes three more unsupported candidate pairs before the final predecessor sample. Main estimates change little. Column 2 EPS moves from .0024977 to .0025196, FCF from −.0006467 to −.0006333, and weekly RET volatility from .0013282 to .0013058. Column 3 EPS moves from .0024311 to .0024539, LCR from .0077095 to .0076981, and weekly RET volatility from .0009859 to .0009636. R² changes from .0451 to .0452 in column 2 and .0427 to .0429 in column 3; the equality statistic changes from F=26.78 to F=26.40. These small shifts reflect the corrected sample and the recomputed IDF and length fit. Statistical significance patterns remain the same.

The article reports N=28,142, R²=.058 in both columns, EPS coefficients .003 (t=6.74 and 6.78), column 2 FCF .001 (t=2.28), column 3 LCR .007 (t=13.42), and an EPS/LCR equality statistic F=42.21. The corrected sample is 1,397 observations smaller. The EPS coefficients (.0025196 and .0024539) are below the published .003, and their t statistics (5.50 and 5.35) are also lower. The corrected LCR coefficient (.0076981) is larger in magnitude than the published .007, while its t statistic (9.64) is lower than 13.42. Thus the LCR estimate has a larger point magnitude but lower precision relative to the published result. R² remains lower (.0452 and .0429). FCF remains negative and insignificant rather than positive and significant; weekly return volatility remains positive and significant. The equality statistic is also smaller (F=26.40 versus 42.21). The 34-row repair does not resolve these discrepancies.
