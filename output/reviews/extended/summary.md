# Review of the extended-sample replications

Written 2026-12-31 21:21 UTC by `scripts/review.py extended`. No model calls.

Match rule: `{"p": [0.1], "coef_tolerance": null}`

| Papers | Count |
|---|---|
| rerun | 124 |
| nothing to rerun | 31 |

| Regressions | Count |
|---|---|
| extended_full | 518 |
| no_added_observations | 151 |
| extended_partial | 62 |
| blocked | 50 |
| not_applicable | 11 |
| failed | 5 |

## Reruns

328 cells, 327 clean, 322 with the same tables and estimates as the extension.

## Longer sample against the paper

| Original period | Longer sample | Change | Regressions |
|---|---|---|---|
| pass | pass | held | 309 |
| fail | fail | still fails | 188 |
| fail | pass | gained | 29 |
| pass | fail | lost | 27 |
| no research-interest coefficient | no research-interest coefficient | not judged | 14 |
| pass | fail | null result became significant | 8 |
| no significance in the paper: same direction | no significance in the paper: same direction | not judged | 2 |
| pass | no estimate captured | not judged | 1 |
| not in the current model record | not in the current model record | not judged | 1 |
| no significance in the paper: opposite direction | no significance in the paper: opposite direction | not judged | 1 |

## Longer sample against our original-period estimate

| Verdict | Regressions |
|---|---|
| same conclusion | 461 |
| different conclusion | 103 |
| none | 16 |

## Original years and added years alone

Information only. Each part is judged against our original-period estimate.

| Original years alone | Added years alone | Regressions |
|---|---|---|
| same conclusion | same conclusion | 218 |
| same conclusion | different conclusion | 155 |
| same conclusion | cannot be estimated | 24 |
| same conclusion | open | 10 |
| different conclusion | different conclusion | 8 |
| same conclusion | the command stopped with r(430) | 6 |
| different conclusion | same conclusion | 2 |
| different conclusion | the command stopped with r(2000) | 2 |
| same conclusion | the command stopped with r(2001) | 2 |
| different conclusion | cannot be estimated | 1 |

| Not split | Regressions |
|---|---|
| the estimate does not keep its command | 89 |
| no period condition beside the count line | 33 |
| the verdict rests on a joint or difference test | 15 |
| the command stopped with r(111) | 11 |
| none | 2 |
| the table reports a figure computed after the regression | 2 |

## Checks

| Check | Good | Flagged | Unclear |
|---|---|---|---|
| extends the accepted reproduction | 155 | 0 | 0 |
| every executed regression has a row | 148 | 0 | 0 |
| requested end | 682 | 0 | 0 |
| original end | 544 | 36 | 0 |
| full or partial | 580 | 0 | 0 |
| last added period | 580 | 0 | 0 |
| printed counts | 579 | 1 | 0 |
| counting cutoff | 563 | 0 | 17 |
| added up to N | 544 | 0 | 34 |
| original years keep their sample | 480 | 65 | 33 |
| same model | 546 | 0 | 0 |
| coefficients quoted in the report | 107 | 0 | 46 |
| published tables | 124 | 0 | 0 |
| code: other change | 61 | 63 | 0 |
| code: other number changed | 103 | 21 | 0 |
| code: date moved by fewer years | 101 | 23 | 0 |
| code: date not moved | 105 | 19 | 0 |
| reported coefficients | 410 | 0 | 0 |
| estimates of both periods | 0 | 2 | 0 |

## To read

| Cause | Cases |
|---|---|
| original years keep their sample | 65 |
| code: other change | 63 |
| original end | 36 |
| added up to N (unclear) | 34 |
| original years keep their sample (unclear) | 33 |
| code: date moved by fewer years | 23 |
| code: other number changed | 21 |
| code: date not moved | 19 |
| counting cutoff (unclear) | 17 |
| the original years alone give another result than the accepted reproduction | 13 |
| the rerun moves a coefficient by less than 0.01 standard errors | 5 |
| estimates of both periods | 2 |
| printed counts | 1 |
| the rerun stopped | 1 |
| no verdict for the longer sample | 1 |
