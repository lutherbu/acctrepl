# Independent review: Table 4 Easton pre/post estimates

## Scope and source checks

I reviewed the assigned Table 4 baseline against the paper's PDF, including the sample discussion on printed p. 341 (PDF p. 5), the forecast timing and horizon change on printed p. 345 (PDF p. 9), Table 4 on printed p. 349 (PDF p. 13), and endnote 4 on printed p. 355 (PDF p. 19). Both pre and post fits are covered by the single `table4_prepost` Stata cell and use the same observations. No unrelated cost-of-capital model was added.

The source defines the regression as `X_T/B_0 = g0 + g1(P_0/B_0) + e`. I verified the coefficient mappings: `re=(1+g0+g1)^(1/4)-1` and `gri=(1+g0)^(1/4)-1`. The four-year earnings stream is FY1 + FY2 + FY2(1+LTG) + FY2(1+LTG)^2. The dividend term adds interest earned when current dividends are reinvested through year four; it does not add the dividend principal a second time to a numerator that already sums earnings. The fixed point converged from both starting values, 0 and 0.15, in six or seven iterations.

The paper uses prices and I/B/E/S forecasts from the month before and the month after the restatement. The code uses the full calendar months and the latest STATPERS in each month. When post FY1 period end equals pre FY2 period end, it uses the actual for the pre FY1 period, then post FY1, post FY2, and a post LTG projection for year four. The actual must be available by the post STATPERS. This follows the stated one-year horizon rollover on printed p. 345.

## Sample construction and issuer identity

The GAO text parser found 919 unique event IDs and 919 unique ticker-date pairs, with no missing company names. Its year counts were 92, 102, 175, 200, 225 and 125 for 1997 through 2002; market counts were 509 Nasdaq, 272 NYSE, 91 OTC and 47 Amex. The model frame retains the 794 events dated 1997–2001 and preserves multiple announcements.

Among those 794 events, 166 have no dated common-share CRSP ticker match and 172 have no dated CCM GVKEY; 622 have one of each. Of the 622, 130 have normalized GAO/CRSP/Compustat name disagreements. A preliminary unique-link rule admitted 295 events to the common pre/post inputs even though 54 of them had no explicit name match in CRSP, Compustat, I/B/E/S or actual EPS. Printed p. 341 says that names were checked after merging and observations without an appropriate match were eliminated. I therefore changed the baseline name flag to require an explicit normalized name match in at least one linked source. That repair leaves 241 events. The exact prior N=295 unique-link result remains in the sensitivity table as an identified comparison; the stricter subset matching both CRSP and Compustat names is also reported (N=146).

The paper's cited GAO-03-138 roster is not available; the reconstruction uses the later public GAO-03-395R release. The paper's attrition counts do not reconcile: 919 less 440 and 180 equals 299, seven more than the reported 292. The final N=241 is 51 below the published Table 4 sample and cannot be mapped to the unavailable earlier event roster. There are also 215 dated CRSP/Compustat CUSIP disagreements among the 794 candidate events; this comparison is aggregate and is not treated as a direct GAO CUSIP test.

The endnote 4 screen excludes missing or negative FY2 and LTG inputs, absent subsequent coverage and unavailable post inputs. The code checks nonnegative FY2 in both comparable forecast streams. A separate audit of raw post FPI2 found zero negative forecasts among the 75 shifted events in the N=295 comparison and zero among the 56 shifted events in the N=241 baseline. Applying that raw post FPI2 check would remove zero events from either sample.

## Units, timing, currency and split basis

The baseline uses the latest annual Compustat book and dividend records no later than each valuation month. For the final N=241 sample, all selected Compustat and I/B/E/S monetary inputs are USD; LTG is dimensionless and is converted from percentage points once. The shifted actual EPS is required to be USD. CRSP US prices are USD. The currency eligibility flag fails for 400 of the 794 candidate events, including observations with missing or incompatible currency codes.

The baseline price is the daily mean of `abs(PRC)/CFACPR`, consistent with the CRSP guide's split-price conversion. The same-observation CFACSHR alternative changes the final implied rates only slightly: 12.36% pre and 8.72% post, compared with 12.47% and 8.68% in the baseline. CFACPR and CFACSHR differ for 21 final-sample events; the factors change within two pre windows and one post window. Multiplying price by CFACPR is retained only as a direction diagnostic and is not a plausible price basis.

The same-vintage Compustat check found BKVLPS within 1% of CEQ/CSHO on 95.3% of 21,821 USD observations with AJEX materially different from one. DVPSX_F was closer to DVC/CSHO on 97.1% of 7,664 observations. This supports treating the selected per-share amounts as period-share values and dividing them by same-record AJEX before comparing them with valuation-date price and I/B/E/S values. The CEQ/(CSHO×AJEX) sensitivity produces re of 12.50% pre and 8.68% post, close to the baseline.

The independent annual I/B/E/S split check found 421,198 and 378,994 matched FPI1/FPI2 records with positive factors. Among 28,009 and 26,795 pairs where CFACPR and CFACSHR differed, the adjusted forecast was closer to unadjusted EPS divided by CFACSHR in 26,314 and 25,215 cases, versus 1,650 and 1,544 for CFACPR. This points to some cross-vendor share-basis uncertainty, but does not make price and total-return adjustments interchangeable. In the final common sample the CFACSHR regression sensitivity is modest and does not explain the main discrepancy.

## Table 4 results

All coefficients and standard errors below are in the regression's dimensionless units. `re` and `gri` are annual rates. The table reports coefficient standard errors, not tests of transformed rates or the pre/post change.

| | Published pre | Reconstructed pre | Published post | Reconstructed post |
| --- | ---: | ---: | ---: | ---: |
| N | 292 | 241 | 292 | 241 |
| g0 (SE) | 0.156 (0.045) | 0.527 (0.116) | 0.178 (0.043) | 0.267 (0.117) |
| g1 (SE) | 0.216 (0.005) | 0.073 (0.010) | 0.227 (0.005) | 0.128 (0.013) |
| R-squared | 0.902 | 0.194 | 0.911 | 0.275 |
| re | 8.23% | 12.47% | 8.86% | 8.68% |
| gri | 3.70% | 11.16% | 4.17% | 6.10% |

For the reconstructed fits, the ordinary OLS two-sided p-values are below 0.001 for both pre coefficients and for post g1; post g0 has p=0.023. The standard errors are from the converged OLS fits. The paper provides no p-values in Table 4 and no test of the change in `re`.

The reconstructed `re` falls by 3.7834 percentage points, a relative change of −30.3457%. The paper reports an increase of 0.63 percentage points, or +7.65% relative. The permissive N=295 unique-link comparison gives `re` 11.9402% pre and 7.9034% post (−4.0368 percentage points; −33.8% relative). The explicit-name requirement changes N and coefficients but does not bring the estimates closer to Table 4.

## Extreme ratios and sensitivities

The baseline remains untrimmed, consistent with the paper's statement that its reported estimates do not control for outliers. In the N=241 sample, pre P/B has median 2.21, 1st percentile −44.36 and 99th percentile 40.33; post P/B has median 1.76, 1st percentile −33.14 and 99th percentile 33.89. Pre/post book per share ranges from −4.36 to about 12,140/11,771. FY1 forecast medians are 0.91/0.82, but means are −8.29/−13.37 and minima are −2,100/−3,100. These large tails may reflect data, identity or split-basis issues; the aggregate evidence does not establish a single cause, so I did not delete observations or select a different baseline.

As a source-referenced diagnostic, I winsorized the Table 4 P/B and X/B regression ratios at their 1st and 99th percentiles on the same N=241. The resulting rates are 11.11% pre and 9.38% post, still a decline. Using the full future value of four dividends instead of only reinvested interest gives 12.25% and 8.25%, also a decline. The CEQ/(CSHO×AJEX) book basis and CFACSHR price basis likewise leave the main direction unchanged. None of these variants resolves the large R-squared or coefficient differences.

## Repairs, execution and remaining limits

The material repair is the explicit name-confirmation screen described above. I added `link_elig` to preserve the former N=295 unique-key sample for comparison and refreshed both native datasets and all Stata tables. I also kept all source-supported sensitivities separate from the untrimmed baseline. No raw observation, company name or row-level linkage value is included in this review or the aggregate outputs.

The SAS build and all three Stata cells completed successfully, and `validate --with-results` passed. SAS reported four note-level invalid-substring messages from optional CUSIP comparisons where a CUSIP was missing; there were no SAS errors, uninitialized variables or duplicate-key warnings. The missing-CUSIP branch does not establish a name or security match by itself.

The remaining material discrepancy is unresolved. The later GAO roster, the 51-event gap after name confirmation, heavy tails in historical per-share inputs, and incomplete cross-vendor share-basis evidence are plausible contributors, but the available aggregates do not attribute the difference to any one factor. The paper does not specify exact month-end boundaries or the availability timing for the latest annual book/dividend record. No dedicated delisting table is in the assigned inputs, so post-price or forecast disappearance cannot be separated from delisting. These limits do not change the executed status of either assigned fit.
