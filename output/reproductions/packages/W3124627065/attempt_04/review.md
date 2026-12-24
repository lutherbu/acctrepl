# Independent review: Table 4 Easton pre/post fits

## Scope and source checks

The frozen assignment contains two baseline targets: Table 4 pre-restatement and post-restatement fits. Both use the same event sample. I checked the original PDF’s sample discussion (printed p. 341 / PDF p. 5), pre/post forecast timing (printed p. 345 / PDF p. 9), Table 4 and its notes (printed p. 349 / PDF p. 13), and endnote 4 (printed p. 355 / PDF p. 19). The target equation is `X_T/B_0 = g0 + g1(P_0/B_0) + e`; the table maps `re=(1+g0+g1)^(1/4)-1` and `gri=(1+g0)^(1/4)-1`. The four-year earnings stream uses FY1 and FY2, projects FY3 and FY4 with LTG, and adds interest from reinvested current dividends. The post-release horizon rollover uses available actual EPS for the pre-restatement FY1 period, then post FY1 and FY2, consistent with the paper’s description.

## Name and CUSIP repair

All five company-name normalizers now strip SAS padding before the end-anchored corporate suffix expression. Name comparisons require two nonempty keys; the existing prefix rule still requires at least eight characters. A private SAS edge-case check passed for mixed case, punctuation, supported suffixes, blank keys, short exact names, and rejection of short prefixes.

Across the 794 events, 17 final name-screen flags changed: seven events entered the eligible sample and one exited, changing N from 241 to 247. The other nine name-screen changes did not alter eligibility. All seven entrants have one dated common-share PERMNO and one dated CCM GVKEY. Four entrants have no eight-character CRSP/Compustat CUSIP match; all four still have a nonempty normalized name match, with two matched to dated CRSP names and two to dated I/B/E/S names. The other three entrants have at least one CUSIP agreement. The single exit retains unique dated PERMNO/GVKEY links, but has no current normalized name confirmation or CUSIP agreement. It is excluded under the paper’s name-appropriateness rule. These checks found no short-key prefix or unresolved identity ambiguity in the changed eligible cases.

No PERMNO or GVKEY changed for any of the 794 events. A private numeric comparison found no changes in the 25 analysis-input values for any event, so the CUSIP guard did not alter eligible inputs or estimates. In the pre/post CUSIP diagnostic, 622 events have comparable eight-character CRSP/Compustat codes in both periods; 215 have at least one disagreement and 172 have no informative pair. Missing or short optional I/B/E/S CUSIPs are uninformative and do not establish identity. The CUSIP expressions use `SUBSTRN`; the corrected native build has no invalid-substring warnings.

## Results and supporting checks

| | Published pre | Reconstructed pre | Published post | Reconstructed post |
| --- | ---: | ---: | ---: | ---: |
| N | 292 | 247 | 292 | 247 |
| g0 (SE) | 0.156 (0.045) | 0.529 (0.113) | 0.178 (0.043) | 0.268 (0.114) |
| g1 (SE) | 0.216 (0.005) | 0.073 (0.009) | 0.227 (0.005) | 0.128 (0.013) |
| R-squared | 0.902 | 0.194 | 0.911 | 0.275 |
| re | 8.23% | 12.51% | 8.86% | 8.70% |
| gri | 3.70% | 11.21% | 4.17% | 6.12% |

The pre g0 and g1 p-values are below 0.001; post g0 has p=0.020 and post g1 p<0.001. These are ordinary two-sided OLS coefficient tests; the table reports no test for transformed rates or their change. The reconstructed re falls by 3.81 percentage points, a 30.44% relative decrease, while the paper reports a 7.65% relative increase. The Stata template’s three-decimal p-value display is retained.

Source-referenced sensitivities remain separate from the two baselines. The permissive unique-link N=295 fit gives re=11.94% pre and 7.90% post; the strict dual-CRSP/Compustat-name N=166 fit gives 12.67% and 8.06%. The 1st/99th percentile winsorized N=247 sensitivity gives 11.16% and 9.37%. CFACSHR prices, the CEQ/(CSHO×AJEX) book basis, and the full-future-value dividend variant also retain a pre-to-post decrease. No variants were selected to improve agreement.

## Execution and remaining limits

The corrected SAS build and three existing Stata cells completed successfully. The final regression cell reports N=247 for both fits, with pre g0=0.5294315 (SE 0.1128215), g1=0.0729477 (SE 0.0094898), and post g0=0.2683723 (SE 0.1142326), g1=0.1278441 (SE 0.0132587). The alternate dividend-rate starting value converged to the same rate in six pre and seven post iterations. The descriptive and sensitivity cells completed. All four baseline table formats carry the same labels and values; the generated TeX tables compile successfully.

The available GAO-03-395R roster differs from the paper’s cited GAO-03-138 vintage. The reported attrition arithmetic leaves seven events unexplained. The paper does not specify exact daily-price boundaries or the availability timing of the latest annual book/dividend data. Cross-vendor split-basis alignment remains partly uncertain, and no dedicated CRSP delisting table is among the assigned inputs. These limits and the material coefficient, fit, and rate differences remain in the interpretation; both assigned fits are executed.
