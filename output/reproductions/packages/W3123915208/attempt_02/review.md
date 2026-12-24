# Independent review: Table 1, Model 3

## Repair and source checks

I reviewed the assigned model against the original paper's pages 8–12 and the current Q-column definitions in the 2004 Compustat Research Insight guide. The original Data section cites item #8, average shares item #61, and split factor item #17. The Table 1 note instead cites numerator item #25 and denominator item #61. The guide identifies quarterly Q25 as `IBCOMQ`, Q61 as `CSHOQ` (quarter-end shares), Q15 as `CSHPRQ` (shares for basic EPS), and Q17 as `AJEXQ` (a cumulative split factor). I corrected the prior `IBQ/CSHPRQ` main formula to the Table 1 note's `IBCOMQ/CSHOQ`, and left the page 8 numerator and basic-EPS-share alternatives visible in a common-sample table. The provider's Q61 definition conflicts with the paper's description of #61 as average shares; the alternative is disclosed rather than silently substituted. I retained `EPSPXQ` only as a vendor-defined check. Applying `AJEXQ` again, or its inverse, was not supported by the observed split checks and made the median discrepancy from `EPSPXQ` much larger.

The common-sample table compares Q25/Q61, Q8/Q61, Q25/Q15, and Q8/Q15 over 116,662 observations. Their estimates are close to each other and retain the same qualitative result. The formula correction therefore did not resolve the large coefficient difference from the paper. The main fit keeps Q25/Q61 because that is the Table 1 note's item pair.

I also repaired the split-guidance diagnostic. Its prior comparison did not guard against missing split factors; in SAS, a numeric missing value compares below any finite tolerance, so the diagnostic falsely marked unsupported records as matches. With an explicit nonmissing guard, the relative CRSP factor matched the split-guidance direction in 946 of 1,034 spans and matched the inverse in none. The remaining spans do not support reversing the factor convention. The correction changes a diagnostic only and does not select or remove observations.

The 2009 I/B/E/S Detail History guide describes the regular Actuals product as excluding restated actuals and says that the date reflected for pre-1999 actuals is activation-based (p. 16). The local SAS catalog labels `ANNDATS` as an announce date and `ACTDATS` as an activation date. In the baseline, the `ANNDATS`–Compustat `RDQ` gap is zero in 67,948 observations, one day in 35,035, 2–30 days in 12,765, and over 30 days in 949. `ACTDATS` is the same as `ANNDATS` in 116,214 observations and later in 483. A bounded aggregate comparison with the separate restated-actual product found 605 baseline matches; 604 values differed. Only 3 of the 949 long-gap observations had a restated counterpart, and all 3 differed. The long gaps therefore are not generally identified as restatements. I retained the ordinary actuals and imposed no date screen.

## Construction, joins, and windows

The build restricts quarterly Compustat to INDL/C/D/STD and deduplicates the GVKEY/DATADATE key. It selects the latest FPI=6 primary EPS consensus in the final fiscal month and requires exact forecast-period-end alignment. I/B/E/S-to-CRSP linking is date-valid at `STATPERS`, score 1, and exact CUSIP8. There are 146,250 CUSIP8 matches among 146,394 mapped forecast rows. Dated CCM LC/LU linking leaves 142,640 unique firm-quarter overlaps; 86 ambiguous GVKEY-quarter mappings are removed. The matched quarterly actuals are unique at ticker/period/dates. All 116,697 observations in the final baseline have CUSIP8 agreement and USD forecast, actual, and Compustat currency codes.

The selected CRSP price is the absolute value of the last common-stock `PRC` on or before the final-month `STATPERS` date, restricted to that fiscal month. There are 2,090 negative signed quotes on selected dates; the price used in the model equals `abs(PRC)` for all final-baseline rows. The unavailable historical I/B/E/S price field remains a material source substitution, with Compustat `PRCCQ` reported as a sensitivity.

The event return compounds daily CRSP returns from the second market session after the prior-quarter `RDQ` through the first market session after the current `RDQ`, inclusive. Nontrading `RDQ` dates map to the first CRSP market date on or after the announcement; 511 prior and 511 current dates in the final sample use this mapping. The supported intervals average 64.02 sessions (median 63); 86 exceed 120 sessions and the maximum is 256. Every final interval has the expected number of observed sessions and a nonmissing common-stock return on each session. There are no repeated event-day keys and zero window-count errors. No duration screen is imposed.

The original paper reports 108,864 initial Compustat/I/B/E/S observations and 98,647 return observations for 1985–1997. The reconstructed baseline has 116,697, with 4,698 in 1985; its 1986–1997 lower-bound sample has 111,999. The current reconstruction produces 142,640 unique Compustat/consensus overlaps before actual and return completeness. The sample difference remains unresolved; current-vintage, mapping, and definition effects cannot be isolated as one cause. I did not tune the count.

## Results versus the paper

Table 1 Model 3 reports decimal long-window returns on price-scaled forecast errors. The paper's Table 1 prints t-statistics and p-values below coefficients; the reconstructed notebook reports two-sided Stata p-values under the template. The paper prints p=.0667 for the small positive `FEGAAP × POST92` term, while the reconstructed estimate is positive and has two-sided p<.001.

| Term | Published estimate | Reconstructed estimate | Reconstructed t / p |
| --- | ---: | ---: | ---: |
| Intercept | 0.044 | 0.04091 | 37.79 / <.001 |
| POST92 | 0.008 | 0.00493 | 3.60 / <.001 |
| FEStreet | 0.319 | 0.01124 | 2.05 / .040 |
| FEStreet × POST92 | 1.027 | 0.11071 | 8.24 / <.001 |
| FEGAAP | 0.358 | 0.04473 | 7.67 / <.001 |
| FEGAAP × POST92 | 0.081 | 0.22270 | 17.46 / <.001 |

The reconstructed adjusted R² is 0.0095 versus 0.0273 published. The source pre-1992 equality test is F=0.52, p=.4691; the reconstructed test is F=9.86, p=.00169. The source post-1992 total-slope equality test is F=127.32, p=.0001; the reconstructed test is F=57.44, p=3.51e-14. Published post-1992 total slopes are 1.346 for Street and 0.439 for GAAP. Reconstructed totals are 0.122 and 0.267, respectively, reversing the source's stated direction. The joint-test nulls are preserved; the results are not adjusted to match them.

In the final baseline, 111 observations with `|FEStreet|>1` contribute 96.28% of uncentered Street forecast-error squares, and 152 with `|FEGAAP|>1` contribute 94.12% of uncentered GAAP forecast-error squares. The original Table 1 has no truncation or winsorization instruction. Those observations remain in the OLS fit.

## Review conclusion

The assigned fit is executed and validated. The Q25/Q61 item-mapping error and false split-match diagnostic are corrected; the remaining sample, source-price, historical date, estimator, and numerical differences are documented. The estimates remain substantially different from the published Table 1, including a reversal in post-1992 total-slope direction. I recommend local acceptance as a best-effort reconstruction with these limitations. No release review or signature is recorded here.
