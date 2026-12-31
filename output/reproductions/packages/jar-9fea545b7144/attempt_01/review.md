# Independent review of the corrected Table 4, column 1 reconstruction

## Scope

This review covers the corrected version of the `table4_all_auditors` reconstruction, which replaces an earlier version that misread the inspection dates. The target is Table 4, column 1 (printed p. 610): DEF_IC = 3.18 (z = 5.70), DEF_NOT_IC = 0.24 (z = 0.42), N = 13,933 and pseudo-R² = 17.7%, with CIK-clustered standard errors and two-tailed tests. I compared the construction with the paper's research design (pp. 601–602) and variable definitions (pp. 624–625). The deposit archive matches the checksum in the work item, and its `ICFR.csv` member is identical to the file used in the run.

## Date correction

The dates in `ICFR.csv` are day/month/year. Among the 690 rows, the first number exceeds 12 in 513 report dates, 366 begin dates and 456 end dates, and the second number never does. The authors' program in the deposit also reads the report date in day-month-year order.

The earlier version used the SAS informat `anydtdte.`. Its default width of 9 truncated all 170 ten-character report dates, which became missing. It also took ambiguous dates as month/day/year, which swapped day and month in 160 more. The corrected build uses `ddmmyy10.` and stops if any begin, end or report date cannot be read. I confirmed that this check passes on the authors' file and stops the program when an unreadable date is introduced.

Relative to the earlier version, the matched report date changes for 10,377 of the 16,077 opinions, the matched report itself for 2,724 and a deficiency rate for 2,663. Apart from a comment, the three date informats and the date check are the only changes to the SAS program. The Stata program is unchanged. A rerun of the earlier program reproduced its attrition, descriptive and regression tables byte for byte.

Four rows have dates out of order: three inspections begin after they end, and one report is dated before its inspection. They are kept as printed. Only the report date enters the sample.

## Design and sample

The build keeps original auditor internal-control opinions for fiscal years 2010–2013, one per CIK and fiscal year end. Each opinion is matched to the audit firm's latest inspection report dated on or before the opinion signature date. DEF_IC is the number of audits with internal-control deficiencies divided by audits examined, and DEF_NOT_IC is the number with other deficiencies only divided by audits examined. Resignation follows the paper's definition, using the auditor-change filing date within the fiscal year ending at the fiscal year end. Two other resignation windows are reported as labeled diagnostics.

The sample has 16,077 observations before requiring complete data: 14,854 have a dated inspection match and 14,390 have usable inspection rates. There are 12,423 complete candidates. The SAS log shows no duplicate keys after the joins.

Stata removes 437 candidates because auditor or year indicators predict the outcome perfectly (92 notes: 86 auditor-level failure predictions, five auditor-level success predictions and the single 2015 observation). The estimation sample is 11,986, which is 1,947 below the printed N. It contains 21 auditor levels, five with fewer than five observations and none with only one.

## Results

| Model | N | DEF_IC (z) | DEF_NOT_IC (z, p) | Pseudo-R² |
| --- | ---: | ---: | ---: | ---: |
| Paper, Table 4, column 1 | 13,933 | 3.18 (5.70) | 0.24 (0.42) | 0.177 |
| All auditor effects, paper resignation definition (primary) | 11,986 | 3.445 (3.71) | 0.780 (0.74, 0.462) | 0.191 |
| Grouped auditor effects, paper resignation definition (diagnostic) | 12,422 | 3.113 (5.04) | 1.219 (1.94, 0.052) | 0.192 |

In the primary model, DEF_IC is positive with two-sided p < 0.001 and DEF_NOT_IC is not significant. In the grouped-effects diagnostics, DEF_NOT_IC is positive and marginally significant at the 10% level, so the falsification result is sensitive to how auditor effects are specified. The estimates and sample counts in the comparison tables and `result.json` agree with the Stata and SAS logs. No specification was chosen for agreement with the paper.

## Limitations

- The authors' inspection file is combined with current Audit Analytics and Compustat extracts. The sample-size gap cannot be attributed to a single field, join or data vintage.
- The authors give the number of audits examined as not available in 43 of the 690 rows. When such a report is the latest one, the opinion gets no rate and drops, with no fallback to an earlier report. This affects 464 dated matches.
- The build carries the latest report forward without a time limit, consistent with the window described in the paper. The deposited program instead appears to end the window after an audit firm's last report at 1,095 days. In the corrected data, 27 complete candidates are matched to a report at least that old; some may precede a later report and would not be affected. No estimate with a limit was run.
- Year effects use the opinion signature year, following the authors' program; the paper does not specify the date field.
- The grouped auditor indicators approximate the authors' auditor ordering from current auditor keys.

## Disposition

Accepted. The date reading is correct, the correction is complete for the dates this program reads, both programs ran without errors, and the reported figures are supported by the run.
