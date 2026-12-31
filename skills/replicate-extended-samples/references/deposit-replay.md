# Reviewed replay of a dated deposit reconstruction

Use this procedure only for an assigned `author_deposit` paper with an authorized five-year extension. Keep the accepted test list, data definitions, original start, event calendar, estimator and uncertainty method. The deposited files, its assessment, the accepted reconstruction and their hashes stay read-only. A fixed cohort or a missing data series gets a documented disposition for each affected test. A fresh independent reviewer checks a proposed launch. A different fresh reviewer checks any completed study before the coordinator decides whether to accept it.

## Prepare the working copy

Read the pinned outcome, work item and sample. For each executed test, identify the native estimation command and table, the population and the last original period. Verify source dates and joint support, including leads and lags, with bounded checks of the named inputs. Preserve aggregate evidence in `work/scratch/`. Keep the dataset, output and log folders empty. Save the prior design and coverage rationale before viewing any extended fit.

Edit `work/build.sas` and the accepted Stata entry point only for dates, portable paths and evidence. Keep the SAS-to-Stata handoff filenames and the accepted table exports. Maintain the corresponding notebook code when duplicated. A Stata program must leave the runner's named capture log open. Remove any redirection that closes all logs or hides the sample markers. Use the runner's approved ado paths. Leave SAS root configuration to the controller.

- A standalone `stata_run.do` is the entry point for the insider-trades, forecast-properties, holdings and governance studies.
- For `jar-239fb7148174`, the controller joins all Stata notebook code cells in order with one blank line between them. The annual regressions remain fixed individual years. Verify additions in the time trends, including the calendar of usable slopes and their lag rule.
- For `jar-cc4abdad77b1`, the Stata importer in `stata_run.do` precedes the joined analysis cells. The controller stages only the exact checksum-verified archived CUSIP roster. Keep its security universe fixed.
- For `jar-9fea545b7144`, verify the latest inspection date against fiscal year ends and signature dates. The dated ICFR file cannot supply a complete additional fiscal year without a verified continuation. Refer contrary source evidence to the coordinator.

Keep a single pending row for each eligible test. Give all remaining rows their own dispositions and sources, including every `prior_unexecuted` test. Immediately after the exact baseline fit, save the actual original and added counts and last contributing period from the fitted sample. Print a single literal `display "EXT_SAMPLE s1 ..."` with the assigned key and three computed locals. Check the sum against the relevant N. Distinguish annual trend observations from their underlying firm-year counts. Cite the actual aggregate result for each test, even when several tests share one table.

## Bind the proposal

Write `deposit_plan.json` in the job with three lists.

| Field | Contents |
| --- | --- |
| `members` | All and only the licensed SAS root-relative member names, with the `.sas7bdat` suffix. Use the accepted library locations. The resolver includes corresponding indexes. The insider-trades study may also use consecutive annual members of the same RavenPack series from 2013 through 2017. |
| `coverage_files` | Nonempty private aggregate checks named `work/scratch/NAME` with suffix txt, csv, json, log or lst. Keep each file unchanged for review. |
| `bindings` | One object per pending scope. Record `scope_id`, `key`, `sample_id`, `count_unit`, `table` from the accepted outcome, `original_begin`, `original_end` and `supported_end`, and a short public `basis` describing the fit and its clock. Give `accepted_lines` and `replay_lines` as inclusive pairs of one-based line numbers in the respective executable Stata programs. Each range starts with the same complete estimator. Include that fit's printed marker in the replay range. |

Use integer years for annual observations. Two studies require extra care when the extracted sample describes the source period.

- For W3121551309 use the exact trade dates in the accepted SAS filter. Enter `2001-01-01`, `2012-06-30` and `2017-06-30` as strings. Count July through December 2012 among the additions. Take the last trade date from the fitted sample.
- For jar-239fb7148174 bind the annual observations that enter each trend. Table 2 uses 1974–2014 and can extend through 2019. Table 3 uses 1974–2013 and can extend through 2018 because each annual estimate needs the next year's cash flow. Check these periods against the annual loops, keep the 1964 time origin and explain why early annual inputs are missing. Preserve the entire raw period and every original scope.

Run the assigned controller's `validate`. The first check builds `deposit_proposal.json` and correctly reports a missing independent review. Inspect `changes.diff`, the generated program `work/deposit_analysis.do`, `work/sas_wrapper.sas`, the named data files and the exact outputs in `frozen/extension_plan.json`. Send the proposal digest to the coordinator. Do not write or alter a reviewer decision, a generated file, a frozen plan or a receipt.

## Independent review before execution

The assigned reviewer checks the original package, actual later coverage, source and code hashes, complete diff, literal lines, all scope decisions, Stata markers, stage outputs, program order and isolation. Report any problem before acceptance. Only a reviewer who found the plan valid writes `deposit_review.json`. Include the SHA-256 of the proposal file as `proposal_sha256`, `decision` set to `accept`, the reviewer's actual registration object as `reviewer` with `agent`, `model`, `reasoning_effort` and `fresh_context`, and true values for `coverage_verified` and `unchanged_design`. Write `source_check` as one nonempty JSON string summarizing the sources, checks and evidence. Write `scope_checks` as an object keyed by the planned scope IDs, with one nonempty string per ID. Check these types before writing the review. Send the digest of the review file and the proposal digest directly to the coordinator. The coordinator checks the assigned reviewer’s identity and both hashes. A changed proposal requires a new review.

## Execute and report

After the coordinator grants the native slot, validate again and require `ready` to be true. Run a single controller execution with the coordinator-confirmed `--deposit-review-sha256 DIGEST` option. SAS and Stata run in an isolated environment with named read-only inputs. Never run a study directly, modify the launch or reuse old outputs. The controller binds the handoff, logs and fresh tables to both stages. Check any diagnostics, all fit counts, actual date limits, signs, magnitudes and uncertainty against the accepted evidence. Use the saved native Stata log under `runtime/stages/stata/` and `work/` followed by the accepted aggregate table path. Report the inherited limitations and the cost of any shorter coverage. Complete the normal report and independent final review.
