# Independent review of the Table 4, column 1 fallback

## Scope and source checks

I reviewed the uncovered `table4_all_auditors` baseline against the paper’s Table 4, column 1 (printed p. 610), its research-design text (pp. 601–607), and the variable definitions in the appendix (pp. 624–626). The paper reports DEF_IC = 3.18 (z = 5.70), DEF_NOT_IC = 0.24 (z = 0.42), N = 13,933 and pseudo-R² = 17.7%. The table notes CIK-clustered standard errors, z-statistics in parentheses and two-tailed tests. The original-period sample is fiscal years ending 2010–2013; the paper’s inspection window assigns the latest inspection report issued on or before the opinion date.

The frozen author deposit archive checksum matches the assigned work item. The staged ICFR input matches its recorded SHA-256, and the private 69-pair ICFR auditor-key crosswalk matches its checksum. The crosswalk was reconstructed from the coordinator-supplied screened Table 4 source slice. `build.sas` checks the row count, unique old keys and missingness before using it. No crosswalk values or observation-level data are part of the reviewed outputs.

The local FEED02 metadata distinguishes `FILE_DATE` (filing date) and `DISMISS_DATE` (dismissed date), and separately identifies the auditor-resigned indicator. Because the paper defines resignation by announcement, the primary construction uses `FILE_DATE` as the announcement proxy. It restricts announcements to the fiscal-year window after the previous FYE anniversary through the current FYE. The Internet Appendix’s past-12-month wording is shown as a separate file-date window ending at opinion signature; the screened source-code dismissal-date window is also a separate diagnostic.

## Repairs made

1. The earlier `resign_paper` implementation used January–December of the FYE calendar year. I changed it to use the actual FYE-defined fiscal year, matching the paper’s appendix definition for non-December year ends. I retained separate Internet Appendix and screened source-code definitions and labeled their estimates as diagnostics.
2. The original lag join allowed multiple prior-year FYE records to join to one target CIK/FYE. The prior build contained 98 extra target rows, including 81 complete candidates. I changed it to select the latest valid prior FYE within the preceding fiscal-year calendar year. I also added `auditor_key` to the join from `latest_report` back to the target. The final aggregate key checks show zero duplicate CIK/FYE keys in the lag table, target sample and final data.
3. I preserved the earlier source, result and aggregate outputs under the private review archive. I reran the independent SAS build and Stata analysis after these repairs. Both runs completed, and the Stata log reports model-specific perfect-prediction removals and e(sample) counts. The SAS key checks show one row per CIK/FYE after the opinion, inspection-report, lag and inspection-rate joins.

## Design and sample

The independent build retains original auditor IC opinions (`IC_OP_TYPE=a`, `IS_NTH_RESTATE=0`, with effective/not-effective values Y/N) and the first signed opinion per CIK/FYE. Deficiency variables are decimal rates: ICFR deficiencies over inspections examined and other deficiencies over inspections examined. Inspection reports are dated at or before opinion signature. Fees and market capitalization are joined on the screened CIK/FYE/auditor keys; financial controls are joined from consolidated domestic industrial annual records. The fuller variable mapping, timing, winsorization and zero-fill choices are documented in `design.md`.

After removing the lag-join duplicates, the sample contains 16,077 unique CIK/FYE observations. Exact FEED34 opinion matches number 15,986; dated inspection matches 14,808; usable inspection-rate pairs 14,469; lagged opinions 15,008; pairs with both fee logs 15,388; and Compustat matches 14,718. These marginal counts overlap. The complete-candidate sample is 12,466, which is 1,467 below the printed N; the primary all-auditor Stata `e(sample)` is 12,068, 1,865 below the printed N. The remaining discrepancy cannot be attributed to a single field, join or data vintage from the available aggregate evidence.

## Results and inference

The primary all-auditor model uses CIK-clustered robust inference, auditor-key fixed effects and signature-year fixed effects. Stata removes 398 complete candidates under perfect prediction; its 82 notes cover 79 auditor-level failure predictions and three success predictions, including the 2015 signature-year category. The resulting e(sample) contains 12,068 observations and 21 auditor levels, five with fewer than five observations and none singleton.

The primary DEF_IC coefficient is 4.653 (z = 4.57, two-sided p < 0.001), versus 3.18 (z = 5.70) in the paper. It remains positive and statistically significant, with a larger coefficient and lower z-statistic in this reconstruction. DEF_NOT_IC is −0.083 (z = −0.08, two-sided p = 0.940), versus 0.24 (z = 0.42) in the paper; both are statistically insignificant. Pseudo-R² is 0.194 versus 0.177. The comparison uses the paper’s two-tailed inference convention and reports the reconstructed two-sided p-values. No specification was selected to improve numerical agreement.

The screened-rank grouped diagnostic, using ranks 1–7 and 9 and pooling other levels, has e(sample) N = 12,465. With the paper FYE-announcement RESIGN definition, DEF_IC = 2.771 (z = 4.46, p < 0.001) and DEF_NOT_IC = 1.128 (z = 1.68, p = 0.093), pseudo-R² = 0.1861. The rank grouping approximates the author’s pre-mask numeric indicator order and remains diagnostic because the local auditor-key universe may differ from the author’s original vintage. The Appendix and source-code variants are also retained in the comparison table.

## Limitations and disposition

The archive-provided ICFR file is combined with current local Audit Analytics and Compustat tables. Exact author-vintage coverage and full joint-source completeness cannot be certified. The N gap is therefore reported without assigning it to a vintage effect. Signature-year fixed effects follow the screened source definition; the paper names year effects but does not specify their underlying date field in the Table 4 note. The author-group rank order is also only an approximation. These are disclosed limitations, not grounds to alter the printed comparison.

The repair preserves the assigned baseline and all required output evidence. The primary model executed successfully. Numerical agreement is separate from execution status, and the research-interest inference is directionally consistent for DEF_IC while DEF_NOT_IC remains insignificant.
