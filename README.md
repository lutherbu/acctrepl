# Accounting-paper extraction and reproduction

This repository pairs accounting papers with their extracted samples and reported regressions, assessments of data access, and results obtained from running code. The catalog covers 500 citation-ranked papers published in 2000–2020 and 158 papers from the Journal of Accounting Research (JAR), volumes 51–58, issue years 2013–2020. We check the JAR supplements for usable author code. Nine papers overlap the citation cohort, giving 649 catalog records. The CSV and JSONL link each record to its outputs using repository-relative paths. [Browse papers on GitHub Pages](https://lutherbu.github.io/acctrepl/#papers) · [CSV catalog](docs/papers.csv) · [JSONL catalog](docs/papers.jsonl)

## Workflow for one paper

Open the [interactive flowchart](https://lutherbu.github.io/acctrepl/#deliverables) to follow the screening and replication steps. Select a stage to read its skill or a count to browse the corresponding papers. The [PDF](flowchart.pdf) and [LaTeX source](flowchart.tex) show the same workflow.

Start with the [sample screen](skills/extract-accounting-samples/SKILL.md). A paper qualifies if at least one eligible study analyzes archival observations. For mixed methods, follow the qualifying archival baseline. Papers developing and testing an accounting measure on archival records qualify.

Statistical demonstrations, research-design comparisons, structural model estimation and field experiments are N/A even when they use real records. An experimental outcome measured from company files still belongs to the experiment. A separate substantive archival study in the same paper can qualify, including an observational study of a naturally occurring shock. Purely analytical work, simulations without a substantive observed-data application and narrative reviews are N/A. So are studies based solely on experiments, interviews or survey responses, including previously collected responses. Inability to obtain archival records is a feasibility question.

An excluded paper keeps its catalog entry, paper inputs and one sample file named for its paper ID. That file contains exactly `{"uses_archival_data":false}`. The screen assigns N/A to both workflows and ends processing before model extraction, feasibility checks or runs. An unreadable paper stays pending review. New archival extractions use version 1.1 and `uses_archival_data: true`. Existing 1.0 extractions retain their original contents and checksums. A missing flag on a legacy record does not imply exclusion.

[Model extraction](skills/extract-accounting-models/SKILL.md) provides a second check. If the paper qualifies at the sample stage but has no baseline regression, retain its full sample and a valid model record with `"status": "no_baseline_regression"`, `"models": []` and a note explaining the finding. This assigns N/A in both cohorts. Stop before feasibility, preparation or execution. A missing file, unreadable paper or failed extraction cannot establish that the regression count is zero.

For a paper with baseline regressions, follow the applicable route. The nine overlapping papers share their sample and model records. Each route has its own feasibility decision.

| Starting point | Check | Next action |
| --- | --- | --- |
| JAR paper | [Check author-code feasibility](skills/check-execution-feasibility/SKILL.md) | Check the supplements first. Run usable author code once, including any required setup. If no code is runnable, assess reproduction from scratch. |
| Citation paper or JAR reconstruction referral | [Check reconstruction feasibility](skills/check-replication-feasibility/SKILL.md) | Check the sources and joins needed to build the assigned regressions. After an author-code attempt, carry forward only the uncovered baselines. Distinguish a build that needs deposited observations from an independent reconstruction. |
| Either route needs data preparation | [Prepare the data](skills/prepare-reproduction-data/SKILL.md) | Verify the inputs for the assigned models and return to the selected route only after independent acceptance of a `prepared` report. Skip this stage when the inputs are already ready. |
| Cleared route | [Execute author code](skills/execute-author-analysis/SKILL.md) or [reproduce the models](skills/reproduce-accounting-models/SKILL.md) | Verify the required numerical results. Send any uncovered author-code targets back to reconstruction feasibility. |

**Blocked** stops the affected route. **Undetermined**, a missing prerequisite or a pending approval puts it on hold. A successful run and agreement with the published estimates are separate findings. An extended-sample replication is a later, optional step.

## Per-paper publications

| Workflow | Contents | Papers |
| --- | --- | ---: |
| [Samples](output/samples/records/) | Archival screening decisions or baseline sample sizes, units, periods, data sources and supporting text | 649 |
| [Models](output/models/records/) | Specifications, variable definitions, reported estimates, inference and descriptive statistics | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=models#papers) |
| [Reproduction feasibility](output/feasibility_reproduction/records/) | Assessment of independent reconstruction with the resources available at the time | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=feasibility_reproduction#papers) |
| [Data preparation](output/preparations/records/) | Per-paper evidence, verified input locations, public acquisition recipes and outstanding access requirements | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=preparations#papers) |
| [Reproductions](output/reproductions/packages/) | Independent reconstructions, baseline comparisons and documented blockers | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=reproductions#papers) |
| [Author-code feasibility](output/feasibility_execution/packages/) | An assessment, proposed patch and review for each paper checked for author code | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=feasibility_execution#papers) |
| [Author-code executions](output/executions/packages/) | Reviewed runs of author code, available results and recipes for the required inputs | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=executions#papers) |
| [Extended-sample replications](output/replications/packages/) | Paper-level reports, replay code and results for the default five-year extension | [Catalog](https://lutherbu.github.io/acctrepl/?workflow=replications#papers) |

The [project page](https://lutherbu.github.io/acctrepl/#papers) counts a paper once when at least one required original-period analysis finishes successfully. The flowchart and cards show how many papers have a report for each stage, including documented failures. A paper can have both an author-code report and an independent reconstruction. Agreement with the published estimates is assessed separately.

The initial release retained 47 original-period reconstructions and three completed runs of author code. Three exploratory partial runs of author code and their derivative extension reports were excluded.

Earlier releases included successful analyses that later fell outside the study scope. These include the nine tests by Chen, Jermias, and Panggabean using a one-time experiment with 60 participants. Execution totals reflect the currently retained studies. A separate feasibility decision can still rule out a particular workflow for an eligible paper.

For Daske et al., the build could not verify the historical firm listing assignments needed for the nine fully specified Table 6 regressions.

Both feasibility skills assign **Ready**, **Preparation required**, **Blocked**, **Undetermined**, or **N/A**. The [shared classification contract](skills/check-replication-feasibility/references/feasibility_classification.schema.json) retains data access and code readiness separately. A JAR paper marked Ready may still need code setup or new code. In the latter case, the `reproduce` route calls for a reconstruction feasibility check before starting a new build. Earlier JAR reconstructions may have the baseline input check recorded in the author-code review and preparation report without a separate independent assessment.

Preparation can recommend **Blocked** when an essential input is unavailable. Execution and reconstruction can also recommend **Preparation required** when a concrete acquisition or assembly step will resolve the gap. Document the affected baseline, the evidence and alternatives checked. A coordinator reviews the finding before applying a verdict. An installation problem, a failed command or a different estimate alone cannot establish a data barrier. See the [post-attempt rules](skills/check-replication-feasibility/references/assessment_rules.md#post-attempt-decisions).

When a definition or historical coverage is uncertain, both skills use the [available-data review](skills/check-replication-feasibility/references/assessment_rules.md#available-data-review). Each [paper review](output/feasibility_reproduction/reviews/) or [author-code review](output/feasibility_execution/reviews/) records the proposed classification, sources, definition alternatives and checks on usable observations. Run `python3 scripts/feasibility_review.py check` to validate the reviews against the original assessments and baseline links.

A review can recommend **Ready** with a shorter usable period. Preparation must still verify the actual inputs before a prepared run. Reproduction records the primary interpretation and reports alternative definitions separately. Original assessments, execution history and manual verdicts remain independent of the review helper.

On [GitHub Pages](https://lutherbu.github.io/acctrepl/#papers), open a paper’s feasibility tab to compare the current classification with the original assessment. Where a baseline review is available, the reader shows the verified sources, coverage checks and a link to the review JSON.

## Generate indexes and exports

Run these commands from the repository root with Python 3.11 or later. Indexing and catalog linking use the standard library.

```sh
python3 scripts/rebuild_indexes.py
python3 scripts/update_paper_catalog.py --check
python3 scripts/rebuild_exports.py
python3 scripts/verify_current_outputs.py
```

Each workflow gets one Git-ignored `index.json`. Its records contain the stable ID, repository-relative primary result path and SHA-256, sorted by ID. For a reproduction, the builder follows `accepted.json` and checks the outcome hash. `output/manifest.json` lists the workflow directories, indexes and counts found in this checkout. Rebuilding after adding a paper picks it up automatically. Use `rebuild_indexes.py --check` to detect stale indexes and `update_paper_catalog.py` to refresh catalog links.

The [flowchart](https://lutherbu.github.io/acctrepl/#deliverables) reads linked counts from the paper catalog. When the records change, update the counts in `flowchart.tex` and the screening and outcome labels in `index.html`. Branches in `site/flowchart.js` use the same step names as the LaTeX source. Build the PDF with `latexmk -pdf flowchart.tex`. Run `python3 -m unittest discover -s tests -p test_paper_site.py` to check the counts against the published records. With Playwright and Chromium available, the tests also compare the rendered chart with the LaTeX source and check the links.

The paper catalog follows the combined project overview and deliverables section on the homepage and reads `docs/papers.jsonl` directly. The package and documentation reader uses a separate list of published filenames. After staging additions, renames or removals in those directories, run `python3 scripts/rebuild_site_inventory.py` and include `site/files.json` in the commit. Use `--check` to verify the list. To preview Pages locally, serve a public checkout with `python3 -m http.server --bind 127.0.0.1` and open `index.html#papers` through the server.

The homepage shows three totals. The first counts distinct papers in the catalog. The second comes from `site/progress.json` and counts each paper once when at least one required original-period analysis succeeds. The third counts papers with a full or partial extension. The tests check these extension numbers against the flowchart and the published reports. Agreement with published estimates is evaluated separately.

Open **Feasibility and execution by cohort** to view the tables, the snapshot’s UTC update time and the JSON download. The citation cohort covers from-scratch reconstructions among 500 citation-ranked papers. The JAR cohort covers 158 papers. A JAR paper counts once if a required analysis succeeded with author code or with newly written code using data from the paper’s supplements.

The homepage applies the project author's [manual verdicts](site/progress_overrides.json) to the assessed scopes. In the citation cohort, individual paper verdicts include manual exclusions under Blocked. For JAR, the existing cohort rule sets undetermined data availability to public acquisition before combining it with code readiness. The sample and model screens take precedence over earlier feasibility verdicts. For papers that pass both screens, explicit individual final classifications take precedence. The JSON snapshot reports how many entries in each class received a manual verdict. Execution counts always come from the run records.

After updating the catalog, assessments, runs, or manual verdicts, run `python3 scripts/site_progress.py` in a terminal. When manual verdicts exist, the script asks twice before writing: first to apply the verdicts, then to write the counts. Enter `yes` separately at each prompt. Use `python3 scripts/site_progress.py --check` for an unattended, read-only freshness check.

Use the [feasibility verdict editor](utils/verdict.html) to filter papers by cohort and current classification. A paper in both cohorts has a separate verdict for each workflow. Choose how many rows appear per page. Pending edits stay available as you change pages or filters. Select the inherited verdict to remove an individual override. **Save changes** applies all pending edits and downloads the complete `progress_overrides.json`, including cohort rules and verdicts outside the current view. Filters reflect the saved classifications. Place the file in `site/` and run the refresh command above. Use **Import verdicts** to open a saved file or **Export verdicts** to download another copy.

When serving the checkout on localhost, the editor links to available files under `papers/pdf/` beside each DOI. On GitHub Pages, use **Choose PDF folder** to open those same files from your computer. PDFs stay in the browser. If you open the HTML file directly in a browser with directory access, select **Open local checkout** and choose the repository root.

The export helper writes one JSONL each for samples, models, both feasibility workflows and executions under `.local/exports/`. Pass a workflow name to export just that workflow. In the combined sample JSONL, the exporter adds `paper_id` from the filename to each N/A row so it can be identified outside the repository. The per-paper JSON stays unchanged. The complete sample export is `.local/exports/samples/sample_extractions.jsonl`. Open it in the [manual reviewer](utils/review.html) or the [source filter](utils/filter.html). Both utilities run as standalone HTML files.

## Paper inputs and licensed resources

Both cohorts use `papers/pdf/<paper_id>.pdf` for the main article and `papers/parsed/<paper_id>.json` for its page-linked text. The catalog records each file's path and checksum. Use the catalog's paper ID for a JAR paper that overlaps the citation cohort. Some local article copies are accepted manuscripts. The JAR importer, `scripts/import_jar_packages.py`, copies author-deposited materials into `papers/packages/` and selects volumes 51 through 58 inclusive by default. It groups supplements with the same DOI in the same paper folder under one package ID and preserves the original files. Article files and author deposits are supplied locally and are Git-ignored. Published tables, descriptive statistics, code and the bibliographic paper catalog are versioned. Install the relevant Python dependencies from [docs/requirements.txt](docs/requirements.txt).

```sh
python3 scripts/pdf_to_json.py --help
python3 scripts/model_sources.py W2015142764 --verify-inputs
```

Each model record binds the exact reading and PDF used for extraction. These can differ from the bibliographic catalog copy. The model-source helper regenerates the model’s original specification structure under `.local/model_bases/`. With `--crops` it regenerates and verifies the cited page regions from the pinned PDF. Notes that name an image under `.local/evidence/` or `audit/source_pages/` refer to such page images, which stay local. Historical evidence retained only as a checksum uses a `urn:sha256:` identifier. In the feasibility records most of these are access tests (`"kind": "probe"`), which open one table and report which fields exist. To repeat one, build the [resource catalog](#build-a-local-resource-catalog) and run the `probe` command shown there. The result stores the time of the test, so its checksum will differ from the published one. Published checksums bind the files in this checkout. Fields marked historical or executed preserve earlier byte identities where path changes altered a file.

When a corrected extraction replaces an input to a published result, the original is retained under `papers/extraction_snapshots/<workflow>/<paper_id>/<sha256>.json`. Historical replications resolve their recorded input hashes there. A new per-paper assignment uses the current catalog records.

Article PDFs and parsed pages stay local. The publisher replaces recognized viewer download stamps in sample sections, model quotes and feasibility evidence with `[PDF download details removed]`. Validators apply the same rule to the source excerpt. Publication stops if a download address remains, including in a proposed historical snapshot. Keep these records private until the passage and dependent checksums have been reviewed.

In a reproduction work item, `skill_path` identifies the entry point. The `skill_sha256` field covers the entire `skill_snapshot/` directory. To verify it, use `tree_hash` in [reproduction_runs.py](scripts/reproduction_runs.py). It hashes a sorted mapping from relative filenames to file checksums and skips Python bytecode caches.

### Build a local resource catalog

Build this catalog before starting a feasibility assessment or assigning a reproduction. Supply a directory containing your SAS `PROC CONTENTS` text listing named `data_description.txt` and a `README.md` describing your other resources. For SAS holdings, set `ACCTREPL_SAS_ROOT` to the absolute research-library root used in the listing. Sites using only the supported file or PostgreSQL resources can supply an empty `data_description.txt`. From the repository root, replace `../common` with your metadata directory.

Our `ACCTREPL_SAS_ROOT` keeps the folders and file names of the SAS library on WRDS and leaves out only the `sasdata` level. `${ACCTREPL_SAS_ROOT}/comp/d_na/funda.sas7bdat` in a record or script is `/wrds/comp/sasdata/d_na/funda.sas7bdat` on WRDS. Tables under this root, and data built from them, are available to WRDS subscribers with the same products.

```sh
python3 skills/check-replication-feasibility/scripts/feasibility.py catalog \
  --common ../common \
  --output output/feasibility_reproduction/resources/catalog.json
```

To test access to a table, write the request to a JSON file, such as `{"kind": "sas", "dataset": "COMP.FUNDA", "fields": ["gvkey", "datadate", "at"]}`, and run:

```sh
python3 skills/check-replication-feasibility/scripts/feasibility.py probe \
  --catalog output/feasibility_reproduction/resources/catalog.json \
  --request REQUEST.json --output RESULT.json
```

Git ignores the generated catalog. For local provider names or SAS librefs, pass `--aliases FILE.json` using the same structure as the [bundled aliases](skills/check-replication-feasibility/references/resource_aliases.json).

SASHELP probes use `ACCTREPL_SASHELP_ROOT`. For optional filing resources, declare `ACCTREPL_SEC_RAW`, `ACCTREPL_SEC_PARSED` or `ACCTREPL_LM10X` in the resource README or environment. The builder recognizes the PostgreSQL database names `wrds` and `data_store_api` in that README. Probes use the operator’s libpq settings. Run a new feasibility assessment to establish access, dates and field coverage at your site.

Published runs record the checksum of the catalog they used. Keep a copy if you need to verify those exact inputs later. Each rebuild records its generation time and can produce different bytes even from the same metadata. The standard public-output check runs with or without a local catalog.

## Run a skill for one paper

| Skill | Starting inputs |
| --- | --- |
| [Extract accounting samples](skills/extract-accounting-samples/SKILL.md) | A parsed paper. The skill directory holds the editable list of standardized databases |
| [Extract accounting models](skills/extract-accounting-models/SKILL.md) | The paper PDF, matching reading and its sample record |
| [Check reproduction feasibility](skills/check-replication-feasibility/SKILL.md) | A sample record, model record and resource catalog |
| [Prepare reproduction data](skills/prepare-reproduction-data/SKILL.md) | An original-period assessment, sample and baseline models. Author materials and the paper supply missing definitions, data or identifiers |
| [Reproduce accounting models](skills/reproduce-accounting-models/SKILL.md) | The baseline model, sample, assessment, local resource catalog, authorized source data and [Stata notebook template](skills/reproduce-accounting-models/references/stata.template.ipynb) |
| [Check author-code feasibility](skills/check-execution-feasibility/SKILL.md) | The archive of supplements, its bibliographic identity and a local resource catalog |
| [Execute author code](skills/execute-author-analysis/SKILL.md) | A reviewed analysis scope, author code and required inputs |
| [Replicate on an extended sample](skills/replicate-extended-samples/SKILL.md) | A completed reproduction or run of author code, with its accepted input record where data were prepared, and sources supporting additional observations |

After checking reconstruction feasibility for a paper with local data and no runnable author code, freeze any needed deposited files with `python3 scripts/deposit_reproduction.py prepare --package-id PACKAGE_ID --work-dir .local/deposit/PACKAGE_ID`. For an execution fallback, supply the accepted execution review using `--execution-review`. The [reproduction skill](skills/reproduce-accounting-models/SKILL.md) covers the build, independent review, and publication for this route.

To replay an `author_deposit` reconstruction, work in a private copy of its `attempt_01` folder. Keep the published tables intact for comparison. Read `work_item.json`, `design.md` and the source paths to identify the required inputs, local libraries and relative directories. Git omits private data, logs and empty folders. From the private working directory, create the folders the scripts use before starting SAS or Stata, for example with `mkdir -p data logs tables`. Some builds also use `private/data`. Restore the authorized inputs separately and check that relative paths for Stata packages resolve in the copy.

Before running a reconstruction notebook, check `required_commands` in its `submission.json`. In Stata, use `which` for each command to confirm which version will run. The table commands `esttab`, `estpost`, and `estadd` come from `estout`. If missing, an authorized installation with `ssc install estout` supplies all three. Some papers also use `xtfmb`, `asreg`, or `gologit2`. The generalized ordered logit analysis uses `gologit2` 3.2.8.

The runner stops on SAS exit code 1. A coordinator can review a completed prepared build whose only statistical warnings concern the NLMIXED Hessian. Match every warned group to the intermediate and final samples. If none contributed, save the private checks as `nlmixed_diagnostics.md` next to the original `build.log`. In that same directory, write `nlmixed_review.json` with the SHA-256 values of `execution.json`, `build.log` and the diagnostic note under `execution_sha256`, `log_sha256` and `diagnostics_sha256`, the integer warning count under `hessian_warnings` and a zero `warned_groups_used`. Pass the review file’s SHA-256 to `scripts/reproduction_runs.py run --attempt ATTEMPT --stage sas --reviewed-nlmixed REVIEW_SHA256` using Python. The runner checks the original evidence and datasets, retains the warning status and performs the Stata import. Continue with `--stage stata` after that import succeeds.

The repository excludes installed ado files. Make the required commands available on Stata’s search path before replay. For a project-local installation, use `output/reproductions/resources/ado/` and check that the notebook resolves this directory from its installed attempt folder.

To replay a published run of author code, use its `local_inputs.json` to restore the minimum required data from an authorized ZIP. The recipe gives its expected archive checksum and exact members, including nested archives. It also identifies the template for each executable file. Running the materializer twice reuses verified inputs. This example stages a reviewed Stata plan without launching it.

```sh
python3 scripts/materialize_execution_inputs.py --package-id jar-5b21d99d25c5
python3 scripts/materialize_execution_inputs.py --package-id jar-5b21d99d25c5 --check
python3 scripts/prepare_author_replay.py jar-5b21d99d25c5
```

Use `--archive PATH` for a ZIP stored elsewhere and `--verify-archive` to check every selected member even when working data already exist. Each recipe lists software dependencies and the working directory for each stage. Install authorized local R and Stata packages in `output/executions/resources/` and reconstruction ado files in `output/reproductions/resources/ado/`. Configure installed executables with `ACCTREPL_STATA`, `ACCTREPL_R`, `ACCTREPL_MATLAB` or `ACCTREPL_SAS` when they are outside PATH.

The replay preparer prints a frozen plan path beneath a fresh `.local/` attempt. After reviewing that plan and authorizing the run, invoke the native runner with `run --attempt ATTEMPT --plan PLAN`. It retains limits, file checksums, native logs and exit status. Stata and R use Linux bubblewrap. MATLAB host mode requires the current operator’s explicit approval file passed with `--matlab-authorization`. It uses that operator’s normal activation, filesystem and network access. [Native runner](skills/execute-author-analysis/scripts/runner.py)

### Prepare original-period data

Each reviewed handoff lives in `output/preparations/records/<paper_id>.json`. Its fit IDs match the baseline model record. Requirements link those fits to verified files, local resources or a documented access problem. The handoff distinguishes licensed observations, deposited identifiers and public downloads, and records the source URL and acquisition method. The catalog links it through `preparation_path`. [Handoff schema](skills/prepare-reproduction-data/references/output.schema.json)

Preparation scratch defaults to the ignored `.local/preparations/` directory. Set `ACCTREPL_PREPARATION_SCRATCH` or save a `path` in the checkout’s private `.local/preparation-scratch.json` to select the scratch location. The environment setting takes precedence. Custom locations outside the checkout are also supported. Run `python3 skills/prepare-reproduction-data/scripts/acquire.py locations --paper PAPER_ID` to inspect the active paths. The scratch directory holds the worker files, pilots, partial transfers, accepted downloads, and a private `map.json` mapping names such as `WRDS_SAS` to local directories.

For a prepared study, put the assigned `ACCTREPL_SAS_ROOT` and any required filing prefixes (`ACCTREPL_SEC_RAW`, `ACCTREPL_SEC_PARSED`, `ACCTREPL_LM10X`) in the private `map.json`. The reconstruction runner supplies the mapped directories to SAS for sources linked to baseline inputs. If the shell sets the same variable, its directory must agree with the map. A filing assignment needs a dated index and checks on individual filings. Use that index to open exact paths and report achieved coverage. Rebuild when the collection changes, since checks on individual files do not fingerprint the entire archive.

The reviewed JSON report is the only per-paper preparation output in Git. Its download locators are portable. Use `acquire.py locations --paper PAPER_ID --path LOCATOR` to find the physical file before or after handoff. When reproduction starts for a prepared paper, the runner verifies sizes and SHA-256 hashes and moves the baseline inputs into `output/reproductions/resources/prepared_inputs/<paper_id>/`, which Git ignores for every file type. Supply the U.S. data proxy through `ACCTREPL_US_DATA_PROXY` and the SEC organization or project name and contact email through `ACCTREPL_SEC_USER_AGENT` in the private process environment.

For more than 256 assigned files the runner provides SAS with a private `ACCTREPL_INPUT_LIST` containing all assigned filenames, input IDs and original ordinals. This keeps large EDGAR collections within command-line size limits. The runner regenerates the list for each build.

The acquisition helper meters each paper cumulatively, including pilots and retries. Estimates below 100 decimal GB run directly. Estimates from 100 through 500 GB share one download queue across papers. Above 500 GB, an operator must approve a byte ceiling before the transfer can enter the same queue. The helper estimates and records duration with no default time limit. A bounded metadata pilot can establish a missing size estimate. Use `python3 skills/prepare-reproduction-data/scripts/acquire.py queue` to inspect the queue, or `configure --paper PAPER_ID` with `--max-download-size` or `--max-download-hours` to set stricter initial limits. Supply a verified handoff to the original-period reproduction runner with `python3 scripts/reproduction_runs.py prepare --paper PAPER_ID`.

The campaign controller freezes the manual selection with `python3 scripts/preparation_campaign.py init`. Use `status` to inspect the queue and `run --watch` to resume it. For three preparation workers and one reproduction worker, pass `--preparation-slots 3 --reproduction-slots 1`. Each paper receives independent scientific review. Drafts that still need corrections after two rounds return to the queue with the reviewer’s findings and saved files. A fresh worker continues them, and repeat returns of identical draft bytes are spaced out. Operator holds and requests for resource approval require a separate decision.

At midnight Singapore time the publication timer saves a private preview. Enable automatic timestamp updates with `python3 scripts/preparation_timer.py --publish-timestamp-only`. The timer then publishes when `updated_at` in `site/progress.json` is the sole change from GitHub. Changes to reports, verdicts, execution counts, or other content wait for one operator confirmation. The timer sends a desktop notification for releases awaiting review when notifications are available.

Run `python3 scripts/preparation_publish.py pending` to inspect the latest snapshot, its file changes, and its resulting cohort counts. `published_commit` identifies a confirmed push for releases recorded by this version. Use `preview` to inspect a new snapshot or `approve DIGEST` to publish a reviewed one. The standalone progress editor uses its own confirmation flow.

The publisher preserves a decision supported by a published baseline review while its preparation report remains unchanged. To retain a manual verdict independently of that check, list the paper ID in the private JSON array `campaign/publication/retain_verdicts.json` under preparation scratch. The preview identifies each retained decision and pins the list for approval.

### Replay a prepared reconstruction from a fresh checkout

For packages with `route` set to `prepared_reconstruction` in `work_item.json`, copy the accepted attempt into a private, writable directory. Keep the published files for comparison. Commands in older packages that use the registered runner assume access to the original campaign's private state. To replay the study manually, work from the copy.

1. Read `design.md` and `preparation.json`. Obtain the authorized inputs and verify their sizes and available checksums. Set the environment variables listed in `prepared_file_variables` in `work_item.json` to the corresponding local filenames. If it also lists `prepared_file_list`, set `ACCTREPL_INPUT_LIST` to a private, tab-separated file with the header `ordinal`, `input_id`, `filename`. Preserve the original input ordinals. See [the binding code](scripts/prepared_reproduction.py) for selection and ordering.
2. Create the output directories named in the source and `submission.json`. Follow the study's instructions for any preliminary processing, run `build.sas` and check its log. For each entry in `submission.json` under `samples`, substitute the values of `sas_file` and `dta_file` below and list the variables in `key` separated by spaces.

   ```stata
   import sas using "SAS_FILE", clear
   assert _N > 0
   isid KEY_VARIABLES
   save "DTA_FILE", replace
   ```

3. Check the commands in `required_commands` and adjust any relative ado paths for your copy. Run the cells in `stata.ipynb` in order from the same directory. Compare sample counts, omitted variables and estimates with the published tables.

### Run the code of an extended sample

The code in `output/replications/packages/PAPER_ID/code/` is published as it ran in a private working folder. `replay_code` in the report names the accepted file that each one extends. Supply the inputs of the accepted reproduction, work in a private copy and check two paths first:

- **Stata add-ons.** In most notebooks the `adopath` line counts folders up from the private working folder and does not resolve from `code/`. Point it to your own folder of add-ons, such as `output/reproductions/resources/ado/`.
- **SEC indexes.** `build.sas` of W1264111865, W3022848728 and W3123833412 reads quarterly master indexes from `candidate_search/preparations/accepted/` beside the checkout, a folder that no longer exists. They are public files at `https://www.sec.gov/Archives/edgar/full-index/YEAR/QTR1/` to `QTR4/` (`master.idx`, `.gz` or `.zip`). Download the quarters named in the code and change the paths to your copies. The SEC refuses scripts that don't declare a contact in the `User-Agent` header and allows at most 10 requests per second; see its [fair access policy](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data).

## Review the published numbers

`review/review.py` checks model records and reproductions by script, without model calls:

```bash
python3 review/review.py all                      # every step; only changed Stata cells run again
python3 review/review.py compare --papers ID ...  # one step for some papers
python3 review/review.py extended --papers ID ... # extended-sample replications
```

| Step | What it does |
|---|---|
| `extraction` | Finds each recorded research-interest number, fixed effect, cluster, N and R² in the parsed paper, and checks that other variables appear in the table. Where a table row has empty cells, it also checks on the PDF page that the value stands in its own column; this needs the PDF and PyMuPDF |
| `run` | Reruns each analysis cell from the supplied `reg.dta` in `.local/reviews/runs/` and captures full-precision estimates. Packages without their data are compared from their stored tables |
| `links` | Checks `output/reviews/links/`, which says which Stata term stands for each printed row. Draft missing links with [link-reported-results](skills/link-reported-results/SKILL.md) |
| `compare` | Compares coefficients, standard errors, t, p, N, R², clustering and fixed effects |
| `queue` | Lists what the scripts could not settle, by cause, and writes `summary.md` |

Summaries, checks, links and saved readings are in [`output/reviews/`](output/reviews/); start with [`summary.md`](output/reviews/summary.md). Reruns and caches stay in `.local/reviews/`. Papers whose licensed data, parsed text or private job is not in your checkout keep their published results, and the summaries stay as they are until every paper has been reviewed. To rerun everything from scratch beside them, set `REVIEW_WORK` to another private folder. The match rule is `review/review_rules.json`; pass another file with `--rules`. `{"p": [0.1], "coef_tolerance": null}` passes a result with the same direction and p < 0.1. With several cutoffs, such as `[0.01, 0.05, 0.1]`, the reproduced p must fall in the same or a better range. `"coef_tolerance": 0.1` also requires a coefficient within 10% of the paper's. A column whose research-interest results are all insignificant in the paper passes when they stay insignificant. When a rounded t-value or standard error leaves open whether the paper's p is below the cutoff, the printed p-value or the stars decide. Where the paper tests only one row of a variable, such as the difference between two group means, its untested rows are not judged on significance. A column whose standard error Stata cannot compute is marked `cannot be judged`. When a paper describes a specification in conflicting ways, the package estimates each reading; the review judges all of them and shows whether the verdict depends on the choice. Numbers the scripts cannot find in the parsed text can be read from the PDF and saved in `output/reviews/pdf_checks.json`; they are reported as `confirmed in the PDF`, and lapse when the PDF or the recorded number changes. The same file records where a page prints nothing, such as controls that a table only mentions, and where the text calls a coefficient insignificant. Rows without a printed test, and regenerated tables that differ only by rounding, are counted in the summary but not listed as open. Differences in clustering or fixed effects that names cannot settle, and known reasons why a regenerated table differs, can be read in the code and saved in `output/reviews/specification_checks.json`; they lapse when the code changes. The summary also lists coefficients that pass although their size is at least 10 times off; this never changes a verdict. Where a paper prints significance only for a joint or difference test, the model record names that test in `verification.research_tests` and the test is compared instead.

`review.py extended` reviews the extended-sample replications against the private job behind each one, and writes its checks to `output/reviews/` in files that start with `extended_`, beginning with [`extended_summary.md`](output/reviews/extended_summary.md). It checks dates, counts and code changes against the accepted reproduction, reruns the Stata cells, and judges each regression against the paper and against our original-period estimate. Where the command allows it, the script also estimates the original years and the added years separately; those figures never change a verdict. Reports whose regressions gained no observations are listed with their reason and not judged. Entries of its list that were read and have a sound reason are explained in [`output/reviews/extended_explanations.json`](output/reviews/extended_explanations.json); an explanation lapses when the entry changes. Stata runs with 4 processors, except for the papers in `output/reviews/rerun_settings.json`, whose iterative estimates return exactly only with another number.

The results are three files in [`review/`](review/), with the original period and the extended sample side by side:

| File | One row per |
|---|---|
| [`papers.csv`](review/papers.csv) | reproduced paper: regressions and research-interest coefficients that pass, outcome of the extension, and what changed with it |
| [`models.csv`](review/models.csv) | regression column: verdicts, sample sizes, clustering and fixed effects |
| [`statistics.csv`](review/statistics.csv) | printed statistic: coefficient, standard error, t, p, N or R² (`statistic`). Rows for coefficients also give our standard errors and p-values, whatever the paper prints |

`published` is the number in the paper, `reproduced` our estimate for the paper's own period, and `extended` our estimate with later years added. Columns on the extended sample are blank where a paper or regression has no extension. The files join on `paper_id`, `model_id` and `result_set_id`.

## Publishing one paper

After validation, use `python3 scripts/publish_record.py samples RECORD.json` or substitute `models`. For a reviewed author-code assessment, run `python3 scripts/publish_record.py feasibility_execution ASSESSMENT.json --item WORK_ITEM.json --review REVIEW.json` with the finalized patch proposal alongside the assessment. The command checks the review and source quotations before preparing the public files.

To install a reviewed run of author code, keep the replay recipe and its sibling `code/` templates together and run `python3 scripts/author_analysis_runs.py promote --campaign CAMPAIGN --package-id PACKAGE_ID --recipe RECIPE.json`. The command verifies the accepted plan, archive, input members and reviewed code, installs the package, and refreshes the workflow indexes. The controller’s `publish` command produces the private campaign summary.

A `[redacted-path-…]` marker in saved evidence represents a filesystem location. A package’s `publication_receipt.json` binds edited files to their original and distributed SHA-256 digests. For edited source quotations it also records the source digest, line range and both quote digests. The controller retains the working evidence privately. Executable paths needed for replay use repository-relative paths, configuration or template substitution.

The publisher removes Stata and SAS registration details from retained logs and notebook output. If it encounters an unfamiliar registration banner, it stops for review. The original runtime files stay private.

To verify the original inputs, run `python3 scripts/verify_current_outputs.py --with-data` with the recorded PDFs, readings and retained datasets in place. It checks the catalog against each paper’s recorded hash. If your active catalog has changed, pass `--catalog-snapshot FILE` for the original copy. Repeat this option for papers assessed with different catalogs.
