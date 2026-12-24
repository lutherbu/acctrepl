# Independent review

## Scope and source checks

This review covers the assigned original-period baselines: Table 3 Panel A Models 1 and 6 for monthly turnover, January 2002–December 2011. I checked the extracted specification against the paper PDF (`papers/pdf/jar-30918de27844.pdf`), especially pp. 19–23, 28–30, Appendix 1 pp. 53–55, Table 1 pp. 59–60, and Table 3 pp. 63–64.

The paper’s Table 1 contains all 46 state-date rows across 30 states plus DC. The construction preserves all rows, including the North Carolina 2009-10-01 row that shows neither a texting nor talking prohibition; it also reports omission of that row as a sensitivity. DD Law begins in the first printed effective month and remains on. Hands Free and Parked Car histories take the latest printed values, with durable-exception and first-full-month variants reported separately. The table has 33 unique printed date stamps; the paper’s Figure 1 note says 34. The printed dates are treated as the paper’s coding, not as independently verified legal histories.

The build uses the physical WRDSSEC.EXHIBITS field FDATE for filing date, applies dated CIK–GVKEY links, and accepts only exact headers whose accession, CIK, and form match the restricted index. Each PERMNO-month uses the latest nonfuture business-address filing. CRSP links are date-valid LC/LU, P/C matches, and ambiguous PERMNO-month-to-GVKEY links are dropped. Turnover is `0.1*VOL/SHROUT`, consistent with the CRSP volume and shares units; lag controls use the actual prior calendar-month CRSP row. The monthly spread uses the prior month’s closing bid and ask. The completed listing reports no ambiguous link keys, no duplicate final PERMNO-month keys, no future headquarters dates, and support in all 120 months.

For Model 6, the 2005 ACS one-year PUMS is an in-period proxy because the paper does not specify an ACS vintage. The construction uses residence state/PUMA, the 2000 PUMEQ crosswalk at summary level 781, person weights, age 16+, car/truck/van, drove alone, and commute time strictly above 30 minutes. The numerator and denominator are weighted before division. Only counties whose PUMAs map wholly to that county are retained. I checked the field positions against the supplied official dictionary and the CSV header; no person-level observations were inspected or included in this review. The build finds 377 exact county equivalents with positive denominators and 314 counties in the final Model 6 support. The ZIP/state match supplies county, time zone, and positive MSA clusters.

## Repairs and validation

I preserved `build.sas` and the predecessor. The runner verified the unchanged construction and sample declarations and reused the two declared datasets; it then refreshed all five Stata cells in this attempt. I corrected the Model 6 control and omitted-North-Carolina labels, changed the annual panel-row header from `panel_rows` to `count`, and updated the narrative with full-build counts rather than superseded preparation estimates. The annual table’s `count` column is the number of panel rows.

The descriptive cell now uses each baseline `reghdfe` call’s native `e(sample)` mask. This makes the descriptive N agree with the estimation N after singleton removal. I added the North Carolina omission sensitivity to Model 1 on the same Model 1 support; the primary assigned column is unchanged. Current fit-eligible counts are 486,590 for Model 1 and 386,580 for Model 6. `reghdfe` removes 59 and 51 singleton rows, leaving regression N of 486,531 and 386,529, respectively. The final samples contain 291 and 207 MSA clusters. Annual support diagnostics show zero eligibility-recipe mismatches.

`validate --with-results` passes for both assigned scopes, with no blocked fits. All five Stata cells return success. The native build listing has no duplicate final keys. The five generated TeX tables compile through the registered table checker. Regression tables, descriptive tables, and the annual support export use aggregate outputs only.

## Estimates and differences

The reported coefficient unit is monthly turnover (shares traded divided by shares outstanding); a coefficient of −0.003 is a 0.3 percentage-point reduction in monthly turnover. The commute-ratio interaction is per one-unit change in a 0–1 county share. Because the main effects of the cross-sectional modifiers are absorbed by fixed effects, Model 6’s DD Law coefficient is conditional on modifier values of zero. Tables use the required coefficient and two-sided p-value presentation, while the paper prints robust t statistics.

| Baseline regressor | Reconstructed coefficient (p) | Published coefficient (t) | Sample |
| --- | ---: | ---: | --- |
| Model 1 DD Law | −0.0030097 (.022) | −0.0032 (−2.706) | N=486,531, 291 MSAs; published N=414,921, 306 MSAs |
| Model 6 DD Law | −0.0109027 (<.001) | −0.0025 (−1.541) | N=386,529, 207 MSAs; published N=414,921, 306 MSAs |
| Model 6 DD Law × Hands Free | +0.0009679 (.529) | −0.0005 (−0.292) | Same Model 6 sample |
| Model 6 DD Law × Parked Car | +0.0017107 (.353) | +0.0032 (+1.639) | Same Model 6 sample |
| Model 6 DD Law × Long Commute Ratio | +0.0306424 (.002) | −0.0058 (−4.283) | Same Model 6 sample |
| Model 6 DD Law × Log(1+Hours Behind Eastern Time) | −0.0027908 (.124) | −0.0028 (−1.763) | Same Model 6 sample |

Model 1 is close in sign and magnitude but has weaker reconstructed inference. Its first-full-month estimate is −0.0036076 (p=.015), and the NC-row-omitted estimate is −0.0029727 (p=.024), both on the same sample. In Model 6, the durable-exception, NC-row-omitted, and first-full-month columns retain a negative main DD coefficient and a positive long-commute coefficient of similar magnitude to the baseline. The main Model 6 DD coefficient and long-commute interaction differ materially from the paper, including a sign reversal for the latter. The reconstructed adjusted R-squared is .738, versus .743 in the paper. No code change was made to improve agreement.

## Limitations and decision

The reconstructed observations are CRSP PERMNO-months with GVKEY firm effects; the paper describes firm-month observations but does not provide its precise security-to-firm deduplication rule. The paper’s exact ACS vintage and county assignment are unspecified. The strict whole-county PUMA rule and available historical headquarters dates produce different support from the published 414,921 observations; Model 1 is larger than that benchmark, while Model 6 is smaller. The paper’s full Table 3 sample has 306 clusters, compared with 291 and 207 here. These differences, plus the unspecified original estimator, prevent attributing coefficient gaps to one source or defining the reconstruction as a numerical match. Headquarters are based on the most recent verified filing before each month, with no maximum-age screen.

Both assigned fits are executed and source-aligned to the documented best-effort choices. The attempt is ready for local acceptance; the main Model 6 coefficient and long-commute result remain material discrepancies from Table 3.
