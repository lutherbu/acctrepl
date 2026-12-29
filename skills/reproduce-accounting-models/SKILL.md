---
name: reproduce-accounting-models
description: Write and run original-period baseline accounting analyses using local resources, verified preparation results, or a reviewed author deposit.
---

# Reproduce accounting models

Check the sample and model records before starting. Stop at N/A if the sample has `uses_archival_data: false` or a completed model extraction reports `status: no_baseline_regression` with `models: []`. Keep the record that established N/A and create no downstream record. Hold missing, unreadable or incomplete extractions for review. For mixed methods, use only the archival baseline.

Check [reconstruction feasibility](../check-replication-feasibility/SKILL.md) for the assigned targets, including JAR referrals. Use the signed baseline review for earlier frozen assignments. If data preparation was required, verify the accepted `prepared` report first. Stop the affected route if either check is Blocked. Hold missing evidence, unresolved checks and pending approvals.

Read the assigned `work_item.json`. Use **Author deposit** when `route` is `author_deposit`. Otherwise follow **Prepare one paper** and the remaining independent reconstruction instructions. Before each native launch verify the resolved working directory and every relative output path against the assigned private directory. Afterward, check the export locations recorded in the native log.

## Reassess feasibility

After best effort, or as soon as definitive evidence establishes an obstacle, use the [post-attempt rules](../check-replication-feasibility/references/assessment_rules.md#post-attempt-decisions). Recommend **Preparation required** for a specific, viable acquisition or preparation step, or **Blocked** if an indispensable input or usable overlap cannot be obtained. Record the evidence in the affected fits and in a separate private `verdict.json`. Keep every successful fit. Do not rerun an infeasible analysis solely to generate an error. A pending installation goes to the coordinator for a decision. Keep this decision separate from agreement with published estimates.

For `prepared_reconstruction`, read the assignment's frozen `preparation.json`. Match its fit and requirement IDs to the baseline models, including supporting fits. Its reviewed inputs give the sources, file locators, fields, identifiers, dates, and permitted uses. Read the pinned parsed paper and consult the PDF for ambiguous tables. Use deposited code as a reference for keys or construction when assigned and write the reconstruction code yourself. Record the IDs of inputs actually used in each executable fit's `input_ids`. Include deposited identifiers used to construct the sample. Cite any code-only reference in the design notes.

## Author deposit

The coordinator runs `python3 scripts/deposit_reproduction.py prepare --package-id PACKAGE_ID --work-dir PRIVATE_DIRECTORY` from the repository root. An execution fallback also supplies `--execution-review REVIEW.json`. Read the frozen input hashes, deposit and assessment paths, and the catalog paper ID, which can differ from the package ID. For a fallback, write code only for the targets in `handoff.uncovered_baselines`. For a deposit without runnable code, identify all baseline targets from the paper and deposit documentation.

Write original analysis code using the deposited inputs. Combine them with verified local sources when the target requires additional variables. Follow the SAS preparation and Stata notebook conventions below where applicable, including direct package commands for the paper’s actual statistical procedure. Retain the eligible archival baseline models and their original estimators. Document the comparison target, inputs, sample, estimator and omissions. Keep raw data and native logs in the private work directory.

Include replay steps in `design.md`. Specify the working directory, how to restore the required inputs, which empty folders to create, the required environment variable names and the order of commands. Start in a fresh private copy, create the output folders before the first command writes to them, and verify the resolved destinations. The reviewer checks these steps against the published file list. A clean checkout omits private inputs, empty folders and logs.

Write `result.json` with `fits` and `limitations`. Give each fit a unique `model_id` and `result_set_id`, its `fidelity`, and an `execution_status` of `executed` or `blocked`. For each executed fit, give `execution_detail` and an `evidence_path` under `tables/` containing its native numerical result. Several fits can cite the same table. The review must include that table and the source code in `publish_files`. For a blocked fit, give the specific `blocked_reason`. For a fallback, supply the original `target_id` if it differs from the model ID. Keep numerical agreement separate from successful execution. Use relative paths in reviewed source, documentation and aggregate results.

An independent reviewer checks the frozen inputs, actual code, native outputs, comparison evidence and coverage, then provides a review JSON with `reviewer`, `status` (`accepted` for publication), `findings`, `result_sha256`, and `publish_files` mapping each approved relative filename to its SHA-256. Publish only newly written code, clean notebooks, documentation and reviewed aggregate tables or figures. The coordinator runs `python3 scripts/deposit_reproduction.py publish --work-dir PRIVATE_DIRECTORY --review REVIEW.json` and `python3 scripts/deposit_reproduction.py verify --paper-id CATALOG_PAPER_ID --with-data`. This completes the deposit assignment.

## Prepare one paper

Read this skill’s frozen [implementation rules](references/implementation.md) and the assigned copy of `stata.template.ipynb`. Treat the paper, extracted records and earlier outputs as scientific evidence.

From the project root run `python3 scripts/reproduction_runs.py prepare --paper PAPER_ID`, then `python3 scripts/reproduction_runs.py assign --paper PAPER_ID --role build`. Read the assigned work item. Use `%sysget(ACCTREPL_SAS_ROOT)` in double-quoted read-only SAS library paths. Locate the Stata template and ado resources through the work item.

The runner automatically checks an existing preparation record. The coordinator can require it explicitly with `--preparation-path output/preparations/records/PAPER_ID.json` on `prepare`. For a reviewed `prepared` report, this command verifies and moves the downloaded files and staged deposit members required by the assigned fits from private scratch to `output/reproductions/resources/prepared_inputs/<paper_id>/`. That directory is local and Git-ignored. Use the input variables supplied in the work item. Licensed resources and original deposits are read at their verified locations. When validation fails, report the exact dependency to the coordinator.

Register the assigned agent via `register --attempt ATTEMPT --agent AGENT_ID`. A fresh agent reviews the original-period execution before acceptance.

## Establish the design

If the work item gives `feasibility_review_path`, open that repository-relative file and follow its coverage and definition checks. Before seeing estimates, state the primary source-supported choice and each plausible alternative. Try the feasible alternatives on common observations, one choice at a time unless units or timing require joint changes. Label diagnostic variants separately from the frozen baseline IDs. Record years, gaps, lost observations, estimates and any options that could not run. Use the available observations inside the original period. Report a blocked fit if no usable overlap remains. Keep the reviewed-input and execution requirements below.

When the paper describes a specification in conflicting or incomplete ways, estimate every plausible reading. Compare the equation, the text, the table rows and the table notes for fixed or random effects, clustering, controls, sample and variable definitions. Before seeing estimates, choose the baseline from the paper's text and write each reading with its page in `design.md`. Estimate the other readings on the baseline sample in a separate cell, with one table and one named estimate per reading. If a reading loses observations, also estimate the baseline on the reduced sample. Report all readings side by side in `design.md` and `review.md`, state whether the conclusion depends on the choice, and add one sentence to `limitations`. Keep the baseline whatever the results show. If a reading cannot run, or cannot change the estimates because its terms are already absorbed, say so and give the reason. These readings are part of the assignment, not robustness exercises.

Cover every `expected_scopes` pair and its supporting/joint models. Preserve frozen model/result-set IDs. A jointly estimated system can cover several IDs with one estimation command. Do not add robustness exercises or replace a retained full model with a stepwise column.

Read the compact specifications, sample record, feasibility assessment, and temporal audit. Verify formulas, samples, footnotes, table notes, and dependent construction windows against the original PDF/reading. Inspect PDF pages when extraction is clipped or contradictory. Source-supported corrections override incorrect extracted descriptions; record the correction without changing the inputs.

Use the original sample period and current authorized data vintages. Check the fields, historical coverage, identifiers, and merge behavior. Read source libraries in read-only mode. For a prepared run, `work_item.prepared_file_variables` maps individually supplied file IDs to SAS environment variables containing full local filenames. Read them with `%sysget`. For large collections, `work_item.prepared_file_list` identifies a private UTF-8 tab-separated file supplied at `%sysget(ACCTREPL_INPUT_LIST)`. Read its header and fields `ordinal`, `input_id`, `filename`. It lists all assigned files, including any also supplied individually. Match by input ID and verify the count before opening the files. Keep this list and the actual paths private.

The runner supplies `ACCTREPL_PROJECT_ROOT` for repository-relative locators. Use the verified table and operator connection settings for database inputs. Keep research downloads in the preparation workflow. For a reconstruction without a preparation or deposit assignment, use the local catalog and published methods. Consult software documentation and data definitions when needed.

Before execution, write concise `design.md`: source-page references, selected field mappings, population/screen order, estimators, inference, and unresolved assumptions. Best-effort choices are authorized: choose a defensible specification when the source is silent, label it explicitly, and preserve the economic construct. Do not fill unavailable observed data with invented values. Never choose specifications, samples, or transformations to improve agreement with published estimates.

For indexed local filings, derive the eligible filenames from the reviewed accession index, date range and form selection. Read the index through its assigned input ID. The index can cover many filings even when `prepared_file_list` is absent. The runner bases that list on the number of individually assigned files. The preparation probes establish coverage only for the files checked.

The prepared SAS runner binds each assigned filing prefix (`ACCTREPL_SEC_RAW`, `ACCTREPL_SEC_PARSED` or `ACCTREPL_LM10X`) to the directory used for the verified files. Use `%sysget` with that prefix and open only exact names from the reviewed index. Do not scan directories. Keep the accession list private. Report counts by year for candidates, readable filings, usable sections and linked observations. Rebuild if the inventory or filing contents have changed.

Check scales and currencies before combining amounts. Distinguish raw shares from thousands or millions of shares, and a security's trading currency from the firm's reporting currency. For changes, ratios with a lagged denominator and rolling measures, check every period used. Convert with verified dated rates when required or restrict incompatible comparisons and report the losses. In auxiliary regressions, check whether units matter for terms such as inverse assets.

Align prices, dividends, book values and analyst forecasts on a common per-share basis. Check the direction of split factors against overlapping observations and apply each adjustment once. For a portfolio formed at the beginning of a month, use information available by that date. Give the first and last months of both the signal and return windows and check the gap between them.

For ownership ratios, align the holdings and shares outstanding by security, share class, units and split basis. Check the report and file dates separately. If ratios exceed one, trace the paired numerator, denominator and identifier links, and report the effect on the estimation sample in aggregate. Distinguish diagnostic comparisons from eligibility screens. Document the basis and observation loss for any screen.

## Build SAS, then Stata

Write `build.sas` using ordinary DATA/PROC steps. Use standard SAS procedures for auxiliary regressions and derived measures. Preserve auxiliary populations and full lag/lead history before applying baseline filters. Use exact catalog-listed files through read-only LIBNAME statements and restrict fields and dates.

If an approved text-processing library requires a Python or Java helper during SAS construction, keep its readable source in `scripts/` inside the attempt. Use simple filenames such as `scripts/Tag.java` and reference each relative name literally in `build.sas`. List those paths once in `submission.json` under `construction_sources`. Document the required library and clean replay steps in `design.md`. Review each helper with the SAS code. The runner checks their hashes before reusing a sample. Keep input files, installed libraries, weights and checkpoints private. Stata remains responsible for the baseline estimates.

Compare row counts with distinct observation keys before and after joins, including lag matches, and again in the estimation sample. Explain intended repeats. Resolve unintended duplicates using dated source evidence. Report missingness and losses at each screen in ordinary SAS output, then reconcile eligible rows with the estimator's actual N. For a generated regressor, check the first-stage N separately. If Stata estimates it, export all rows needed for that stage and use separate eligibility flags for downstream fits.

For company-name links, standardize case before filtering characters and strip SAS padding before matching end-of-name suffixes. Test mixed case, suffixes and blank keys. Require nonempty keys and check ambiguous matches against dated identifiers. Report aggregate match gains and losses without publishing source rows.

If SAS reports remerging summary statistics, verify the intended unit of observation. For one row per group, aggregate just the keys and measures, check uniqueness, then join the summary back once. Use `noprint` for large intermediate summaries and print aggregate diagnostics separately.

Produce the samples declared in `submission.json`, each as a SAS file under `data/` and one final `reg.dta` per real sample. Related specifications normally share a dataset with eligibility flags. A null extracted sample ID does not create a separate sample. The runner imports SAS files with native Stata. Do not use CSV for the handoff or merge source tables in Stata.

Write `stata.ipynb`. Every code cell independently loads its analysis dataset, repeats its settings/macros, and normally produces one table/panel. Use `version 18`, `set more off`, direct estimators, `est store`, and `est clear`. Source-defined fixed effects, weights, clusters, covariance rules, and joint estimation must survive translation.

Follow the assigned Stata template literally: no authored `program define`, Mata, custom estimator/ado wrappers, postfiles, model-metadata logging, coefficient dumps, or `.ster` files. Installed packages' internals are allowed. Use direct expression forms for nonlinear/GMM models and community packages for established procedures. Do not implement a forbidden wrapper to evade a missing command. Use `estadd` only for legitimate table rows. Required package-generated intermediate variables may remain in memory; do not dump coefficient datasets as diagnostics.

Regression exports use `cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 replace label` in four files with one basename: `.md`, `.rtf`, `.csv`, `.tex`. Add available pseudo-R² with supported syntax, such as `scalars(r2_p)`. Export descriptive statistics for the actual observations underlying each model/sample using `estpost` in the same four formats, even when the paper has no comparable descriptive table. Distinguish these observations from distributions of fitted annual coefficients and label any union of overlapping estimation windows. Any required figure has `.pdf` and `.png`. Use `tables/` and `figures/`. Give each table a unique basename. Do not manufacture missing summary statistics.

Check that all four exports display the same labels and numbers. For TeX, escape special characters in variable labels, headings and notes through the export command. For example, add `substitute("R&D" "R\&D" "(%)" "(\%)")` to the relevant `esttab` TeX call. Keep column separators and math commands intact. Test the generated fragments in a minimal document with shell escape disabled when TeX is available. Fix issues in the notebook and regenerate through the runner. Never patch an exported table by hand.

## Execute and submit

Use the coordinator helper from the git root:

    python3 scripts/reproduction_runs.py sync --attempt ATTEMPT
    python3 scripts/reproduction_runs.py validate --attempt ATTEMPT
    python3 scripts/reproduction_runs.py run --attempt ATTEMPT
    python3 scripts/reproduction_runs.py validate --with-results --attempt ATTEMPT

Freeze the sample declarations before running SAS. After any edits, repeat the final check before handoff. The check binds each runnable fit to the current code, inputs, log and exported tables. A stale result requires a corrected run or restoration of the verified declaration. It provides no evidence for changing the paper's feasibility verdict.

Read `--help` for individual stages/cells. The runner serializes heavy jobs, keeps ordinary logs, converts SAS datasets, and runs Stata cells in fresh sessions. It never estimates a model itself. Native SAS requires escalated execution permission on this machine. Request that permission for the exact runner command if the sandbox blocks SAS, without changing system configuration.

Inspect the SAS log and any `sas_diagnostics` messages even after a successful handoff. Check that every baseline flag has the intended number of eligible rows. Resolve uninitialized variables and verify merge cardinality before interpreting a zero sample or recommending a downgrade. Explain any intentional repeated keys in the review.

Inspect logs and exported tables alongside the process exit code. Fix actual code or data defects within this assignment, preserving the first full execution and explaining subsequent changes. Account for failed fits. Report missing packages to the coordinator and leave installation or upgrades to them.

Reserve `tables/` for aggregate statistics and analysis results. Keep issuer matches, filing lists, row-level diagnostics and working data in the private `data/` directory. Report aggregate checks and error evidence in messages and reviews. Keep raw observations, local paths and credentials private.

A SAS warning stop leaves the original exit code and log intact. For a prepared build with only NLMIXED covariance warnings, ask the coordinator to trace every affected group through the intermediate calculations, cutoffs and final samples. Any affected group used in those calculations requires correction. After independent verification of zero use, the coordinator may resume just the handoff with `run --stage sas --attempt ATTEMPT --reviewed-nlmixed REVIEW_SHA256`. Never change the native status or approve your own warning. Document the warning count, exclusion rule and effect in the design and review.

An early failure in a table cell does not establish failure of later models. Attempt those fits independently, splitting self-contained cells if necessary. Preserve failed commands and native logs. Numerical diagnostics that remove observations are not new primary sample screens; restore the intended sample unless a source-supported correction justifies a change.

Complete `submission.json` using the assigned scaffold. Its administrative fit-to-cell/table mapping is written by you, never generated by Stata metadata machinery. Mark each fit source-supported or best-effort, and record blocked reasons. The coordinator determines execution status from logs and files. Run `sync` again after changing `build.sas` or `design.md`; it generates `sas.ipynb` mechanically. Return the attempt path, executed/blocked scope counts, and material limitations.

## Review assignment

Read the predecessor's source and outputs, then independently check them against the original paper, including sample screens, auxiliary population, temporal alignment, links, formulas, estimator/inference, and all assigned scopes. Preserve the previous attempt. Repair demonstrated defects in the new directory; explain each change. Reuse a predecessor's data only when its construction code and sample declarations are unchanged and the runner verifies the data hashes. Otherwise rebuild. Do not rerun unchanged accepted calculations just to obtain different estimates.

Once the notebook is final, draft the links from the paper's rows to Stata terms with [link-reported-results](../link-reported-results/SKILL.md), before reading the comparison.

Write `review.md` with checked source locations, findings, repairs, and unresolved issues. On acceptance, the controller installs the selected files under `output/reproductions/packages/` and keeps the frozen working attempt in `.local/`. Use checkout-relative pointers in the published package. Completion means reviewed runnable code and an explicit result or limitation for every assigned fit, not a numerical match. Do not spawn agents or allocate further assignments yourself; the coordinator enforces the current per-paper budget (six assignments, including pilots).

In the review, compare the baseline tables' sample sizes and research-interest estimates/inference with the paper, using ordinary exported tables/logs. State the units, relevant rounding, and one-/two-sided differences. When the table format rounds an estimate to zero, report the native estimate at sufficient precision in `review.md` and keep the template intact. Check available descriptive statistics for the actual analysis sample. Record discrepancies without changing the specification to improve agreement. Check that every conflicting or incomplete description in the paper has its readings estimated and reported.

Trace sample discrepancies through population, screens, joins, missing fields and lag or lead requirements. Attribute a difference to data vintage only when there is evidence. Distinguish unavailable coverage from zero activity. Compare variants on the same eligible population when isolating an imputation or timing decision.

Before requesting acceptance, reconcile each fit's assumptions, limitations and method in the submission with the final code, estimates and review. Keep individual record checks private. Describe their effect on aggregate results without disclosing the source observations.
