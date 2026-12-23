# Table 12, column 1 reconstruction

## Target and source-supported specification

The assigned fit is the cross-sectional country-level OLS in Table 12, column 1. Table 12 uses the published country Tax Accruals index as the dependent variable. The original table note specifies an intercept and four regressors: public unemployment benefits divided by GDP in 2004; mean GDP-deflator inflation from 1995–2004; mean VAT revenue divided by GDP; and an indicator for VAT contributing more to total tax revenue than corporate taxes. The appendix defines the VAT regressor as a country mean over 1997–2009. I therefore use 1997–2009 for both the average VAT ratio and the main VAT > Tax indicator, comparing VAT and corporate-tax revenue as shares of the same GDP base over the same years. The paper does not state the dummy's comparison window separately.

The paper does not state the dummy's comparison window separately. The source-supported primary definition compares the two country means over 1997–2009, consistent with the stated VAT window.

The sample is the 26 OECD countries listed in the paper. The dependent variable is read from the pinned parsed-paper file, page 12 (PDF page 12; printed page 1138), Table 3 Panel A. The SAS construction extracts the thirteen paired rows inside Panel A, maps the paper's labels to ISO-3 country codes, checks the stated row order and requires 26 unique observations. It retains the displayed 0.001 precision; unprinted decimals are not inferred.

Input variables and units:

- `unempl`: OECD SOCX public unemployment-programme expenditure, total spending, 2004, percentage of GDP divided by 100. The SOCX unemployment branch is cash expenditure.
- `inflation`: arithmetic mean of WDI annual GDP implicit-deflator growth for 1995–2004, percentage units divided by 100.
- `vat`: arithmetic mean of OECD VAT revenue (T_5111) as a percentage of GDP for 1997–2009, divided by 100.
- `vat_tax`: one when the same-period mean VAT/GDP ratio exceeds the mean corporate income-tax revenue/GDP ratio (T_1200), zero otherwise.

The regression is `regress accruals unempl inflation vat vat_tax, vce(robust)`, with an intercept. This is a cross-sectional White/Huber robust covariance estimate, with two-tailed inference. The paper reports robust-SE t-statistics in parentheses. There are no fixed effects or clusters for this country-level specification.

## Diagnostics and differences

The Table 12 target for column 1 is 26 observations, adjusted R-squared 28.6%, and coefficients/t-statistics of 6.569 (2.64) for Unempl, 1.673 (2.68) for Inflation, -2.422 (2.74) for VAT, and 0.130 (1.15) for VAT > Tax. These are comparison values only; generated tables contain the reconstructed estimates.

Three one-change-at-a-time diagnostics use the same 26-country population and otherwise retain the baseline: (1) replace the inflation mean with 1999–2003, the window named in Djankov, McLiesh, and Shleifer (2007); (2) form the VAT > Tax indicator from 2004-only revenue ratios; and (3) replace the binary comparison of country means with each country's share of years in 1997–2009 for which annual VAT/GDP exceeds annual corporate-tax/GDP. The third construction is a useful diagnostic for the Table 4 descriptive-statistic discrepancy. The OECD and WDI files are current public vintages, not the historical datasets used by the authors.

Table 4 reports 26-country means of 0.011 for Unempl, 0.035 for Inflation, and 0.067 for VAT. The current prepared vintages give 0.009, 0.033, and 0.061, respectively. It reports a VAT > Tax mean of 0.899 and SD of 0.281 while describing the variable as a dummy. A complete binary variable on 26 countries cannot have that mean. A country mean of annual 1997–2009 indicators is a plausible alternative because 0.899 is approximately 304/338 country-years. The current OECD vintage gives a mean of 0.855 and SD of 0.338 for this separate annual-share diagnostic. The regression's primary input remains the stated indicator comparing the two country averages; the annual-share construction is reported separately and does not replace the declared baseline. The current 2004-only dummy happens to equal the main binary for all 26 countries, so its regression is identical.

The executed baseline uses all 26 observations. Coefficients, robust t-statistics, and two-sided p-values are 6.227 (2.74, .012) for Unempl, 1.440 (2.94, .008) for Inflation, -1.807 (-2.33, .030) for VAT, and 0.104 (1.56, .133) for VAT > Tax. R-squared is .301 and adjusted R-squared is .168. Compared with the published coefficients 6.569, 1.673, -2.422, and .130, the signs match and the first three remain significant, while the dummy remains insignificant. The adjusted R-squared is 16.8% versus the published 28.6%. The cited 1999–2003 inflation sensitivity has adjusted R-squared .296. Using the annual-share VAT diagnostic gives coefficient .124 (t=1.44, p=.165) and adjusted R-squared .177. Regression exports follow the assigned template and put two-sided p-values in parentheses; the native Stata log contains the t-statistics used for comparison with the paper's t-statistics in parentheses.

## Source records

- Table 3 Panel A and index precision: `papers/pdf/jar-be539d420010.pdf#page=12` and `papers/parsed/jar-be539d420010.json#page=12`.
- Table 12 column 1 and its model note: `papers/parsed/jar-be539d420010.json#page=31` (PDF page 31, printed page 1157).
- Variable definitions and the 1997–2009 VAT window: `papers/parsed/jar-be539d420010.json#page=33` (PDF page 33, printed page 1160); Table 4 descriptive statistics are on parsed page 13.
- The alternative inflation window is documented in Djankov, McLiesh, and Shleifer (2007), Table 1, cited in the accepted preparation record.

The unresolved eight tax-rule components are not needed for this assigned Table 12 fit because Table 3 Panel A supplies the published aggregate index at its available precision.
