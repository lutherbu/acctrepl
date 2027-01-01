# Review summary

Written 2027-01-01 03:45 UTC by `scripts/review.py`. No model calls.

## 1. Extraction against the parsed paper

| Checked | Items | Settled by script | Confirmed in the PDF | Source unreadable | Open |
|---|---|---|---|---|---|
| research interest (numbers) | 5633 | 5011 (89.0%) | 622 | 0 | 0 |
| other variables (inclusion only) | 9950 | 9492 (95.4%) | 0 | 337 | 121 |
| model level | 5102 | 4938 (96.8%) | 0 | 49 | 115 |

## 2. Reruns

628 fits rerun from the supplied data, 628 clean, 15 with a table that differs from the published one.

## 3. Published against reproduced

Match rule: `{"p": [0.1], "coef_tolerance": null}`

| Fits | Count |
|---|---|
| pass | 400 |
| fail | 254 |
| no significance in the paper: same direction | 99 |
| blocked in the package | 55 |
| no significance in the paper: opposite direction | 26 |
| no research-interest coefficient | 14 |
| cannot be judged: no valid standard error | 1 |
| not in the current model record | 1 |

| Research-interest rows | Count |
|---|---|
| pass | 686 |
| insignificant in both | 175 |
| fail: not significant | 164 |
| no published significance | 130 |
| fail: opposite direction, not significant | 93 |
| insignificant in paper, significant in reproduction | 67 |
| extra row | 45 |
| fail: opposite direction | 37 |
| no counterpart | 3 |
| no valid standard error | 1 |

| Other rows | Count |
|---|---|
| pass | 1754 |
| insignificant in both | 919 |
| fail: not significant | 557 |
| insignificant in paper, significant in reproduction | 391 |
| fail: opposite direction, not significant | 309 |
| no published significance | 217 |
| fail: opposite direction | 132 |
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

Links: 4881 rows settled by script, 880 drafted by a model and checked by script.

## Still open

| Step | Cause | Cases |
|---|---|---|
| extraction | table text is damaged or rotated | 386 |
| extraction | no matching row in the table | 121 |
| extraction | value found without its label | 51 |
| compare | fixed effects differs from the record | 26 |
| compare | clustering differs from the record | 22 |
| extraction | value not in the text | 21 |
| compare | borderline published p | 21 |
| extraction | cluster group not named in the text | 18 |
| run | regenerated table differs from the published one | 15 |
| compare | no published significance | 14 |
| extraction | table prints a row that this column does not record | 9 |
| extraction | table text names a different cluster | 7 |
| extraction | text prints a different type of R2 | 6 |
| compare | no reproduced p-value | 2 |
| extraction | effect not named in the text: country | 1 |
| extraction | table text mentions clustering | 1 |
| extraction | effect not named in the text: industry | 1 |
| run | not in the current model record | 1 |
| compare | constant factor, probably units | 1 |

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
