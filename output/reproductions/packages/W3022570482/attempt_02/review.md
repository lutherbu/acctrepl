# Independent technical review

## Scope and specification

The build implements four registered Table 2 Model 6 outcomes: level and ranked DKV, plus level and ranked CFCOMP. The primary cell screen requires at least three distinct firms across the combined origin/peer-country industry group, with observations in both periods. This follows the paper’s p. 12 wording that the group contain at least three “firms”; a cross-country 1-by-2 group qualifies. The separate three-directed-pair screen preserves the former attempt’s stricter sample, and the both-sides three-firm screen remains a labeled sensitivity. The measure construction, direction, time periods, firm-level mappings and ranks are held fixed. The counts were checked against reconstructed group sizes; no thresholds were selected to match the paper.

The build retains separate Worldscope provision-observed CFCOMP and DKV supports. It requires one Datastream currency descriptor for each annual Worldscope-linked return window; all 148,279 windows in the listing have exactly one descriptor. The documented NIBE translation uses lagged USD/local asset factors against lagged USD market capitalization. The 49-country Bae matrix is binary with 417 departures from the zero baseline; all 29 sample-country mappings match, all 841 ordered country pairs are present and the maximum distance is 18 before and 14 after IFRS adoption.

## Samples and threshold reconciliation

The balanced DKV firm panel has 8,474 firms in 22 countries; the observed-provision CFCOMP panel has 2,568 firms in 11 countries, including 324 U.S. firms. The broad no-provision panel has 6,265 firms in 17 countries. The union handoff contains 17,245 country-pair-industry cells.

| Measure | Combined-firm cells before singleton removal | Combined-firm Stata N | Three-pair cells | Three-pair Stata N |
| --- | ---: | ---: | ---: | ---: |
| DKV and ranked DKV | 12,509 | 12,508 | 11,577 | 11,576 |
| CFCOMP and ranked CFCOMP | 2,321 | 2,320 | 2,073 | 2,072 |

The three-pair subset matches the prior attempt for all four outcomes, including directional cells, GAAP scores and point estimates. It adds 932 DKV and 248 CFCOMP observations under the combined-firm screen. Stata drops one singleton in each main outcome support. The both-sides threshold yields 5,941 DKV and 912 CFCOMP observations. Level and rank samples match within DKV and within CFCOMP. The intersection of main DKV and CFCOMP estimation samples contains 2,311 cells.

## Table 2 results and inference

| Outcome | N | R² | IFRS effect | Native p | Clustered SE |
| --- | ---: | ---: | ---: | ---: | ---: |
| DKV | 12,508 | .162 | .005 | .288 | .004 |
| Ranked DKV | 12,508 | .190 | .009 | .312 | .008 |
| CFCOMP | 2,320 | .157 | .012 | unavailable | unavailable |
| Ranked CFCOMP | 2,320 | .185 | .027 | .092 | .015 |

The paper reports N = 16,418 for each outcome and IFRS effects of −.002, .012, .002 and .014 in this order. The reconstruction’s point estimates therefore differ in both level and rank outcomes. Ranked CFCOMP’s displayed p-value and SE are native Stata values, but are not reliable inferential evidence: all four full three-way covariance matrices have a negative eigenvalue. The CFCOMP level model has no native SE or p-value. The rank-CFCOMP p and SE are finite in the combined-firm run; they were missing in the retained three-pair subset. Those two output states are kept distinct. No missing p-value or standard error was imputed.

The smallest origin/peer-country cluster counts are 22 for both DKV models and 11 for both CFCOMP models. The raw covariance eigenvalues, scaled by 1e6, are DKV [−10.71, 19.69, 30.32], ranked DKV [−24.46, 70.66, 102.56], CFCOMP [−3.34, 4.34, 24.04] and ranked CFCOMP [−62.26, 142.08, 247.79]. The two-slope submatrices are positive for each measure, but the complete three-parameter covariance is not positive semidefinite. Stata emits a non-PSD covariance adjustment in all four main regressions; the level-CFCOMP log also reports a nonsymmetric or highly singular variance matrix. The retained three-pair ranked-CFCOMP model reports a missing F statistic with a warning about collinearity or too few clusters. These diagnostics match the displayed missing entries. This precludes treating CFCOMP inference as stable and warrants caution with the other three-way tests as well.

On the retained three-pair sample, the DKV IFRS estimates and p-values are .001/.851 and .001/.904 for level and rank. CFCOMP is .015/.004 at level and .042 with p unavailable for rank. The combined-firm sensitivity table reports .005/.288 and .009/.312 for DKV; CFCOMP is .012 with p unavailable and .027/.092 for rank. The paired comparison documents how the screening rule changes inference while holding the constructed cell measures fixed.

## Coverage sensitivities and limitations

Strict lag-FX DKV has N = 12,508; current-FX DKV has N = 12,487, adding 26 and losing 47 cells. Validated Euro continuity has N = 16,770, adding 4,270 and losing 8 relative to strict lag FX. The expanded support includes Greece, Italy and Spain. Since each currency variant changes cell support, estimate differences reflect support as well as the FX construction.

The broad no-provision CFCOMP model has N = 6,931, adding 4,621 and losing 10 cells relative to observed-provision CFCOMP. Matched CFCOMP definition variants use N = 1,886; their IFRS estimates are .004 without provision changes and .005 with reported CFO, compared with .006 for observed provision in that common sample. These coverage differences do not isolate a provision-definition effect. Worldscope provision availability restricts the primary CFCOMP support to 11 countries. Country-by-country firm counts before and after the stated 50-firm rule are in the generated SAS listing.

The observed panel is shorter than the paper’s published balanced sample, and the resulting estimates are not numerically close to its reported Table 2 coefficients. Country classifications are static in the available Worldscope company file. The daily-return endpoint tolerance, coefficient-tail exclusion, pair-period averaging, pooled rank convention and GAAP denominator are documented implementation choices where the article is silent or ambiguous.

## Replay and exports

The full registered SAS build and handoff succeeded, followed by all nine Stata cells. The SAS run generated its log and listing during replay; both are outputs rather than required inputs. The SAS log includes one nonfatal missing-argument note while evaluating the optional Euro-continuity flag for rows without a reference FX factor; such rows do not qualify for that sensitivity, and the log-alert check found no actionable signal. Stata-only refreshes after shortening sensitivity-table headers and adding missing-inference notes also completed successfully. All four registered fits validated. All 16 TeX panels and their RTF companions passed the final width check: no TeX A4 overfull warnings and no RTF panel wider than 6.2 inches. The four Table 2 columns and the sensitivity-table Ns and fit statistics were checked across Markdown, CSV, RTF and TeX exports.
