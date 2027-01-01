# Review of the extended-sample replications

Written 2027-01-01 10:41 UTC by `review/review.py extended`. No model calls.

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

328 cells, 328 clean, 328 with the same tables and estimates as the extension.

## Longer sample against the paper

| Original period | Longer sample | Change | Regressions |
|---|---|---|---|
| pass | pass | held | 310 |
| fail | fail | still fails | 190 |
| fail | pass | gained | 28 |
| pass | fail | lost | 27 |
| no research-interest coefficient | no research-interest coefficient | not judged | 14 |
| pass | fail | null result became significant | 7 |
| no significance in the paper: same direction | no significance in the paper: same direction | not judged | 2 |
| first step of another result | first step of another result | not judged | 1 |
| no significance in the paper: opposite direction | no significance in the paper: opposite direction | not judged | 1 |

## Longer sample against our original-period estimate

| Verdict | Regressions |
|---|---|
| same conclusion | 462 |
| different conclusion | 103 |
| none | 15 |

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
| different conclusion | same conclusion | 3 |
| different conclusion | the command stopped with r(2000) | 2 |
| same conclusion | the command stopped with r(2001) | 2 |
| different conclusion | cannot be estimated | 1 |

| Not split | Regressions |
|---|---|
| the estimate does not keep its command | 89 |
| no period condition beside the count line | 33 |
| the verdict rests on a joint or difference test | 15 |
| the command stopped with r(111) | 11 |
| the table reports a figure computed after the regression | 2 |
| none | 1 |

## Checks

| Check | Good | Flagged | Unclear |
|---|---|---|---|
| extends the accepted reproduction | 155 | 0 | 0 |
| every executed regression has a row | 148 | 0 | 0 |
| requested end | 682 | 0 | 0 |
| original end | 544 | 36 | 0 |
| full or partial | 580 | 0 | 0 |
| last added period | 580 | 0 | 0 |
| printed counts | 580 | 0 | 0 |
| counting cutoff | 563 | 0 | 17 |
| added up to N | 545 | 0 | 34 |
| original years keep their sample | 481 | 65 | 33 |
| same model | 547 | 0 | 0 |
| coefficients quoted in the report | 107 | 0 | 46 |
| published tables | 124 | 0 | 0 |
| code: other change | 61 | 63 | 0 |
| code: other number changed | 103 | 21 | 0 |
| code: date moved by fewer years | 101 | 23 | 0 |
| code: date not moved | 105 | 19 | 0 |
| reported coefficients | 410 | 0 | 0 |
| estimates of both periods | 0 | 1 | 0 |

## To read

Nothing.

Read and explained in `output/reviews/extended_explanations.json`:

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
| the original years alone give another result than the accepted reproduction | 14 |
| estimates of both periods | 1 |
