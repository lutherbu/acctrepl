# Independent review: Table 9

## Source and target checks

I checked the four assigned Table 9 fits against the original PDF, pp. 8–9, 28–29, and endnotes on p. 36. The source targets are the two Panel A price-momentum regressions and two Panel B earnings-momentum regressions. The dependent variable is the arithmetic mean of monthly returns over months t through t+5; the predictor window ends before formation. The paper reports time-series mean coefficients from monthly cross-sections and autocorrelation-corrected t-statistics, with no Table 9 observation count.

The signs and printed values on p. 29 were checked against the rendered page. Panel A's low-IU J6 interactions are negative and high-IU interactions positive. Panel B's low-IU REV3 interactions are negative and high-IU interactions positive. All inputs are monthly decile ranks scaled 0–1 except the IU indicators. The IU indicators identify intersections of low or high proxy thirds; the remaining firms are the omitted group. Endnote 18 requires volume ranks within NYSE/AMEX and Nasdaq separately. Endnote 19 requires comparable FY1 forecast horizons, using prior FY2 at the announcement rollover when its fiscal period matches current FY1.

## Construction review and repair

The assigned construction retains one row per CRSP PERMNO and formation month. Returns stay at the PERMNO level. Size screening, Size ranking, and the book-to-market denominator use beginning-month common-equity market value summed across eligible common-share PERMNOs within prior-month PERMCO. The local CRSP guide confirms SHRCD 10/11 as ordinary common shares, identifies foreign shares separately, and records SHROUT in thousands. The implementation restricts exchanges to NYSE/AMEX/Nasdaq, requires valid prices and shares for each included class, applies the 2001-dollar $150 million threshold, and requires 12 prior nonmissing monthly returns. Missing PERMCO or an unvalued included class makes the firm market value unavailable.

Volatility is the standard deviation of 25 nonmissing daily returns through the prior month. Turnover is daily VOL divided by end-of-day SHROUT in shares, averaged over six complete prior calendar months. Volume is ranked separately by exchange group. Age is months since the first monthly CRSP observation; the build compares this date with the earliest DSENAMES date. I corrected the age variable label to describe the date actually used. Monthly Size, BM, J6, and REV3 deciles are independent; decile ranks are divided by nine. The IU3 age direction is correct: young firms form IU(H), old firms IU(L).

Book equity uses Compustat CEQ, Item 60, in USD millions converted to dollars. The CCM mapping is effective at DATADATE and prefers primary links and then LC over LU, retaining multiple PERMNO share classes. Multiple GVKEY records for a PERMNO/date or multiple book records at PERMCO/month are not silently resolved. The baseline uses the most recent standard INDL/C/D/STD fiscal statement at least four months before formation. The paper explicitly gives the four-month lag for Duration but only says previous fiscal year for Table 9 BM, so this lag remains a conservative timing assumption. BM is available for 741,625 candidate rows; the no-four-month-delay diagnostic is available for 744,531. Firm-level BM differs from the single-PERMNO denominator on 15,825 rows, making the PERMCO convention material for multiple-class issuers.

Panel B uses primary U.S. annual EPS Summary History records, FPI=1 current forecasts and same-target prior FY1 or rollover FY2. Each adjacent pair must share the same FPEDATS month and immediately adjacent STATPERS month. The I/B/E/S ticker link must be effective on STATPERS, use the best unique score 0/1 PERMNO mapping, and remain in USD. The primary forecast requires at least two analysts on both legs; the paper does not state an analyst minimum, so this is a disclosed sample restriction. Revisions are divided by the prior month's CRSP price on the split-adjusted share basis using CFACSHR. Provider documentation says Summary History estimates were split-adjusted; the CRSP share factor is the relevant basis for a per-share price. The build also records CFACPR comparisons: 113,646 of 1,018,995 price rows have factors differing by more than .001, and 71,968 of 496,274 strict four-term REV3 rows differ by more than 1e-7 under the two factors. This does not establish which factor the original authors used; CFACSHR is the selected per-share alignment.

The p. 9 equation sums j=0,…,3, while the p. 9 prose and p. 29 Table 9 note describe a three-month horizon. I kept the printed four-term sum as the baseline and added two explicitly labeled comparisons without changing the four frozen target IDs: (1) the first three cumulative terms on exactly the four-term baseline support, which isolates the fourth term; and (2) the inherited three-term mean on broader three-month support with a one-analyst minimum, which changes both temporal support and analyst eligibility. Since the regressors are within-month decile ranks, dividing the same three-term sum by three cannot change its ranking. The second comparison must not be read as a formula-only sensitivity.

## Sample and estimation checks

The SAS candidate panel contains 801,236 PERMNO-months with no duplicate PERMNO/formation-month keys. It spans January 1965–December 2001 (444 formation months). Complete six-month returns and all fit-specific regressors yield 685,057 firm-month observations for each Panel A fit. For Panel B, the strict four-term REV3 fits use 460,688 firm-month observations; the broader three-term/one-analyst comparison uses 499,016. All 444 Panel A and 300 Panel B monthly OLS designs are full rank with residual degrees of freedom, and `asreg` reports the same number of Fama–MacBeth monthly fits. The Panel A December 2001 outcome ends in May 2002; local monthly CRSP coverage through June 2002 is sufficient.

The source Table 1 reports 791,250 Age and Volatility observations and 757,638 Volume observations. The reconstruction's candidate values are 801,236 for Age (mean 224.31 months, median 160), 799,299 for Volatility (mean .02348, median .01976), and 756,080 for Volume (mean .38280%, median .20900%). The magnitudes and distributions are close to the printed values; the count differences are left visible and are not attributed to a data vintage without evidence. The reconstructed mean 2001 CPI-U is 177.0667, matching the checked input record.

## Results comparison

Table 9 reports coefficients in monthly return decimals per 0–1 predictor rank and autocorrelation-corrected t-statistics. The reconstruction uses unweighted monthly OLS with Newey–West lag 5 because the paper leaves the within-month weighting and exact correction unspecified. Exported p-values are two-sided Stata t tests and are not directly comparable with the paper's reported t-statistics.

| Fit | IU(L) | IU(H) | Momentum | Momentum × IU(L) | Momentum × IU(H) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Panel A, IU2: published | 0.002 (2.92) | −0.006 (−4.50) | 0.008 (5.91) | −0.005 (−5.12) | 0.005 (4.52) |
| Panel A, IU2: observed | 0.00258 (3.23) | −0.00623 (−5.08) | 0.00852 (6.52) | −0.00590 (−5.34) | 0.00500 (4.07) |
| Panel A, IU3: published | 0.002 (2.34) | −0.009 (−5.16) | 0.008 (5.32) | −0.005 (−3.56) | 0.010 (6.15) |
| Panel A, IU3: observed | 0.00283 (2.99) | −0.00920 (−5.40) | 0.00816 (5.75) | −0.00664 (−4.71) | 0.00962 (5.02) |
| Panel B, IU2: published | 0.001 (0.54) | −0.004 (−3.29) | 0.017 (15.19) | −0.003 (−3.40) | 0.007 (3.87) |
| Panel B, IU2: observed | 0.00073 (0.64) | −0.00494 (−3.65) | 0.00795 (5.97) | −0.00198 (−2.23) | 0.00380 (2.28) |
| Panel B, IU3: published | 0.002 (1.89) | −0.008 (−4.94) | 0.017 (15.99) | −0.006 (−6.42) | 0.013 (5.39) |
| Panel B, IU3: observed | 0.00186 (1.35) | −0.00788 (−4.24) | 0.00836 (6.20) | −0.00501 (−4.59) | 0.00720 (2.53) |

For Panel B, the direct REV3 comparison is:

| IU fit | Term | N | Four-term baseline | Three-term cumulative, same support | Three-term mean, minimum one analyst |
| --- | --- | ---: | ---: | ---: | ---: |
| IU2 | REV3 | 460,688 / 460,688 / 499,016 | 0.00795 (5.97) | 0.00787 (6.40) | 0.00799 (6.64) |
| IU2 | REV3 × IU(L) | 460,688 / 460,688 / 499,016 | −0.00198 (−2.23) | −0.00219 (−2.55) | −0.00210 (−2.60) |
| IU2 | REV3 × IU(H) | 460,688 / 460,688 / 499,016 | 0.00380 (2.28) | 0.00435 (2.77) | 0.00435 (2.82) |
| IU3 | REV3 | 460,688 / 460,688 / 499,016 | 0.00836 (6.20) | 0.00830 (6.64) | 0.00844 (6.96) |
| IU3 | REV3 × IU(L) | 460,688 / 460,688 / 499,016 | −0.00501 (−4.59) | −0.00525 (−5.49) | −0.00491 (−5.32) |
| IU3 | REV3 × IU(H) | 460,688 / 460,688 / 499,016 | 0.00720 (2.53) | 0.00797 (3.00) | 0.00837 (3.18) |

The three specifications use 300 monthly fits. The same-support three-term coefficients are very close to the printed four-term estimates, so adding the fourth term does not explain the gap to the published REV3 coefficients in these data. The broader one-analyst variant also remains close despite 38,328 more firm-month observations; it is not a clean test of whether the fourth term or the analyst floor drives the difference. Potential remaining sources include other forecast-vintage and price-basis details, PERMCO treatment, and unidentified original sample/estimator choices. The paper gives no exact Table 9 N, and these results do not isolate a single source of the coefficient gap.

## Execution status and limitations

The original shared SAS construction and sample declaration were reused through the runner's verified predecessor path before review. I then corrected the age label and added the same-support three-term rank. The registered host run rebuilt the construction; the subsequent Stata rerun completed the Panel B cells after the final narrative correction, and the Panel A cells remain current from the same construction. The final `validate --with-results` check below passed with all four target scopes unblocked and current.

The within-month estimator, HAC convention, minimum analyst count, precise I/B/E/S adjustment convention, and BM disclosure lag are not fully specified by the paper. The implementation reports these choices, available support, and table-level estimates separately from numerical agreement. No publication or release review has been performed at this stage.
