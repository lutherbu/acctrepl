# Review summary

Written 2027-01-01 04:26 UTC by `scripts/review.py`. No model calls.

## 1. Extraction against the parsed paper

| Checked | Items | Settled by script | Confirmed in the PDF | Source unreadable | Open |
|---|---|---|---|---|---|
| research interest (numbers) | 5633 | 5011 (89.0%) | 622 | 0 | 0 |
| other variables (inclusion only) | 9950 | 9492 (95.4%) | 458 | 0 | 0 |
| model level | 5102 | 4938 (96.8%) | 164 | 0 | 0 |

## 2. Reruns

628 fits rerun from the supplied data, 628 clean, 15 with a table that differs from the published one.

## 3. Published against reproduced

Match rule: `{"p": [0.1], "coef_tolerance": null}`

| Fits | Count |
|---|---|
| pass | 399 |
| fail | 255 |
| no significance in the paper: same direction | 99 |
| blocked in the package | 55 |
| no significance in the paper: opposite direction | 26 |
| no research-interest coefficient | 14 |
| cannot be judged: no valid standard error | 1 |
| first step of another result | 1 |

| Research-interest rows | Count |
|---|---|
| pass | 686 |
| insignificant in both | 172 |
| fail: not significant | 165 |
| no published significance | 130 |
| fail: opposite direction, not significant | 95 |
| insignificant in paper, significant in reproduction | 67 |
| extra row | 45 |
| fail: opposite direction | 37 |
| no counterpart | 3 |
| no valid standard error | 1 |

| Other rows | Count |
|---|---|
| pass | 1757 |
| insignificant in both | 915 |
| fail: not significant | 558 |
| insignificant in paper, significant in reproduction | 386 |
| fail: opposite direction, not significant | 312 |
| no published significance | 217 |
| fail: opposite direction | 134 |
| no counterpart | 88 |
| no reproduced p-value | 2 |
| extra row | 2 |
| no valid standard error | 1 |

Regressions that the paper describes in more than one way:

| Paper | Column | Main reading | Other readings | Verdict depends on it |
|---|---|---|---|---|
| W3121471642 | crosslisting_analyst_coverage_model2 | fail | country dummies, robust errors: fail (XLIST 0.8434, p = 0.137)<br>country dummies, errors clustered by country: fail (XLIST 0.8434, p = 0.406)<br>random effects, robust errors without clusters: pass (XLIST 2.16, p = 0.004) | yes |
| W3121471642 | crosslisting_forecast_accuracy_model2 | fail | country dummies, robust errors: fail (XLIST -0.002319, p = 0.439)<br>country dummies, errors clustered by country: fail (XLIST -0.002319, p = 0.464)<br>random effects, robust errors without clusters: fail (XLIST 0.002025, p = 0.485) | no |
| W3122141067 | table4_full_sample | pass | adds SEC regional office effects: fail (OFFICE -0.02619, p = 0.316)<br>main effects on the firms with a known SEC region: pass (OFFICE -0.0747, p = 0.002) | yes |

Coefficients that pass on direction and p although their size is at least 10 times off (information only, no effect on the verdict):

| Paper | Column | Coefficient | Published | Reproduced | Size | Regression |
|---|---|---|---|---|---|---|
| W1546044195 | table4_panel_c_full | ln(M) | 0.02 | 0.2211 | 11 times larger | pass |
| W2018581816 | table9_model2 | AUDIT COMM × MAGNITUDE | 0.34 | 10.62 | 31 times larger | fail |
| W2060315039 | baseline_all_table2 | Tenure | -0.299 | -49.79 | 167 times larger | pass |
| W2060315039 | baseline_non_specialists_table2 | Tenure | -0.382 | -41.77 | 109 times larger | pass |
| W2321597487 | b_cf_pooled__reported | CF_t | 0.01 | 0.3836 | 38 times larger | pass |
| W3123915208 | table1_joint_returns__model3 | FEStreet | 0.319 | 0.01124 | 28 times smaller | pass |
| W3124738339 | table2_panel_a_col_1 | Early Years_it | 0.0037 | 0.09583 | 26 times larger | pass |
| W3125677029 | table2_panel_a | b̂ | 0.003 | 0.08513 | 28 times larger | fail |
| W3125677029 | table2_panel_a | b̂ | 0.002 | 0.09688 | 48 times larger | fail |
| W3126000559 | icw_pp_ratio_primary_col_1 | Uncorrected | -0.507 | -9.127 | 18 times larger | pass |
| W3126118385 | table5_table5_model1_cf_pattern_model1 | Shake-Out | -0.001 | -0.03292 | 33 times larger | pass |

Links: 4881 rows settled by script, 880 drafted by a model and checked by script.

## Still open

Nothing.

Not listed because there is nothing to settle:

| Cases | Count |
|---|---|
| coefficients for which the paper prints no test | 349 |
| regressions whose regenerated table differs only by rounding | 14 |
| regressions whose regenerated table differs for a known reason (`specification_checks.json`) | 1 |
| regressions in which most coefficients differ by the same factor, probably units; the match rule ignores size (`unit_factor` in `fits.csv`) | 1 |
| coefficients that the text of the paper calls insignificant although its table leaves p < 0.1 possible | 6 |
| coefficients without a star in a table whose weakest star stands for less than 10%; they count as insignificant, but p could still be below 0.1 | 3 |

## Rounds

| Time (UTC) | Extraction items settled | Extraction items open | Queue |
|---|---|---|---|
| 2026-12-31 13:26 | 19224 | 906 | 1008 |
| 2026-12-31 14:56 | 19224 | 906 | 1008 |
| 2026-12-31 16:53 | 19224 | 906 | 1008 |
| 2026-12-31 21:35 | 19779 | 906 | 1008 |
| 2027-01-01 03:35 | 19817 | 868 | 970 |
| 2027-01-01 03:36 | 19817 | 868 | 970 |
| 2027-01-01 03:42 | 20062 | 623 | 725 |
| 2027-01-01 03:45 | 20063 | 622 | 724 |
| 2027-01-01 03:56 | 20063 | 622 | 679 |
| 2027-01-01 04:11 | 20598 | 87 | 116 |
| 2027-01-01 04:24 | 20685 | 0 | 1 |
| 2027-01-01 04:25 | 20685 | 0 | 0 |
| 2027-01-01 04:26 | 20685 | 0 | 0 |
