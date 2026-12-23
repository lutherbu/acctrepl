# Assessment fields and verification rules

## Post-attempt decisions

Reassess the required original-period baseline after a documented best effort or
as soon as a definitive finding establishes the outcome. Check the assigned
source, coverage, identifiers and economically equivalent alternatives. A
conclusive access restriction can settle a case without a download or run.
Preserve successful targets, original assessments and evidence of partial runs.

- **Preparation required** applies when an essential missing input or unfinished
  construction has a specific, viable public or authorized route. Identify the
  next acquisition, mapping or cleaning step. Ordinary coding work within the
  assignment should be completed there.
- **Blocked** applies to a necessary private, unlicensed or irrecoverable input,
  an indispensable intermediate without reconstruction details, or no usable
  overlap after the relevant alternatives. A historical vintage justifies this
  only when no available source preserves the construct.
- Failed author code alone leaves the reconstruction route open. Check whether
  that route can supply the uncovered targets. Differences in sample size or
  estimates, alternative definitions, a shorter usable period, temporary
  connectivity and local runtime failures alone do not justify a downgrade.
  Flag missing installations and machine setup for the operator and move on.

For execution or reconstruction, write a private `verdict.json` only for a
recommended change. Include `paper_id`, `package_id` (null for the cited
route), `recommended_verdict` (`preparation_required` or `blocked`), `basis`
(`best_effort` or `definitive`), `finding` and `next_step` as text. Provide
three nonempty lists of unique strings, `affected_targets` (baseline model IDs
or `model_id__result_set_id` for individual fits), `alternatives_checked`
and `evidence` (portable references). Explain which routes the finding rules out.
When a restriction is definitive, state why the available substitutes fail.

Validate with `python3 scripts/feasibility_review.py recommendation VERDICT.json --paper PAPER_ID`
from the project root. Add `--package PACKAGE_ID` for a deposit. This read-only
check verifies the assignment, baseline IDs and required fields. For preparation,
record the decision in the existing report instead. The independent reviewer checks
the scope, cited evidence and remaining routes. Only the coordinator changes
the corresponding cohort's verdict and queue after review.

## Unit of assessment

The work item freezes all baseline model/result-set pairs. A model without a
tabulated result set has one assessment with result_set_id=null. Cross-fit means
or distributions remain the supplied fit family; do not invent individual fits.
Include the transitive supporting-model closure and every model in a shared
estimation_group_id. Do not add robustness models.

Every variable in that closure needs one variable_coverage entry, using its local
model_id and variable_id. The construction text explains raw fields and the
formula, transformation or supporting fit. A generated score links to the inputs
needed to estimate it. Use non_data_reason only for an estimated parameter or
constant that is not itself an observed input. An undefined observed variable
needs an unresolved requirement, not a non-data exemption.

Keep frozen variable IDs when an inherited definition conflicts with the paper.
Use the original source's construction and record the input conflict as an
implementation issue. Enumerate every raw component of a formula, even when
terms algebraically cancel if their missingness affects the paper's sample.
Check whether a supporting fit is estimated before later baseline sample screens;
its source population can be broader than the reported baseline sample.
In sampling design_coverage, name each supporting/joint model and explicitly
separate its estimation population/screens from the final regression or draw
frame. Read footnotes attached to the fit/sample description. Verify a claimed screen order from an explicit source statement; do not derive it from paragraph order. If the relevant page or footnote is clipped in the reading JSON, inspect the whole physical PDF page before writing sampling.reason. Explain the earlier fit population separately for each required supporting model; an unknown order remains unknown. A final sample N
or minimum-history screen must not silently restrict an earlier fit. If the
earlier population is unspecified, retain that uncertainty rather than copying
the final sample definition. Raw requirements must cover the earlier universe.

Complete design_coverage for sampling, identifiers, fixed_effects, clusters,
weights, estimation and preprocessing. Requirements can be shared between
variables/aspects/fits, but their coverage must support every referencing fit.
The baseline sample period does not include required lags, leads, rolling
estimation windows or benchmark universes; explicitly extend raw requirements.
Unknown sample linkage or a hidden raw input must remain unresolved. Compose the sample offset, supporting-fit lookback and within-fit predictor lags; do not stop at the start of the support-fit window. The window command sums source-supported month offsets and returns a conservative year envelope while preserving unknown endpoints. State the arithmetic in required_coverage.detail.

A letter-posting interval, filing interval, auditor-change interval and fiscal-year interval need not coincide. Use the date that actually anchors each input. Unknown event dates or comparison universes cannot be covered by assuming they equal a nearby reported period or sample.

## Mandatory inputs and alternative routes

Each requirements entry is mandatory for at least one fit. Its routes are
alternative ways to obtain the **same required input**. A partial substitute
cannot count as a complete route. Separate input bundles when their access or
coverage differs. If the paper compares two databases or resolves their disagreements,
each comparison source is mandatory; neither is a complete alternative to the other.
Separate an unknown ranking/benchmark universe from the known sample-firm inputs. The route's field list contains actual catalog/live column
names, while variable construction text maps those fields to paper definitions.
Do not map historical Compustat item numbers by numeric/name resemblance.

Keep original definitions, population, timing, adjusted/unadjusted products,
observation frequency and identifier-link validity dates. Daily prices are not
intraday transactions. Current director records do not establish historical
boards. Vendor coverage generally does not establish the coverage of a local
snapshot. Different physical copies or library aliases are not independent
sources. Use current vintages and flag their differences without changing the
original study period.

Public raw/standard sources can replace a commercial delivery route when the
same necessary information can be independently reconstructed. Preserve the
reconstruction work and coverage evidence. Analysis datasets prepared by the target paper’s authors
belong in author_alternatives and cannot satisfy a mandatory primary requirement.
Cited third-party public reference indices are allowed standard inputs once their
source and definition are independently verified; the target article’s copied table
is an alternative when the original reference source has not been verified.
Author code is not evidence that raw inputs are available.

## Evidence

Use short evidence records linked by evidence_id:

- paper: literal assigned reading_json path, one-based physical page, and exact
  source quotation. Read the original passage when an extraction is ambiguous.
- catalog: qualified dataset or catalog line location, field labels and a useful
  description. Catalog metadata supports discovery, not live verification.
- probe: workspace JSON artifact path and its SHA-256 from the helper.
- public: official URL, access timestamp, and a short supporting quote/description
  showing relevant access/coverage. Keep direct quotations within 25 words per
  external page. A stale cited URL without verification is not a checked route.
- coverage_confirmation/access_confirmation: coordinator-supplied JSON artifacts
  explicitly whitelisted and hashed in the frozen work item. Workers must not
  create, alter or self-approve confirmations.

Evidence must support the claim attached to it. A source landing page can prove
the provider exists, but not that a historical field is available for the required
population. Paper assertions about authors' access do not prove our entitlement.
Public-access statements must distinguish a raw archive from derived author data.
Check record-type-specific access and release policies: a provider's generic
archive start year can predate the requested material's public availability.

A file-directory probe with status=ok, is_directory=true and readable=false
establishes that the directory exists. Its contents were not tested; this is not
evidence of unreadable files or denied access. A reader timeout does not supersede
a successful exact-resource probe for the same requested columns.

## Verification dimensions and statuses

The shared [classification contract](feasibility_classification.schema.json) maps each native fit verdict to one of five classes. The paper verdict applies the most restrictive observed-data fit in the order Blocked, Undetermined, Preparation required, Ready. N/A covers an absent baseline or a paper with exclusively synthetic fits. Preserve the reason, eligibility, native data status and independent attempt readiness.

Each route records access, fields, mapping, coverage and identifiers separately.
fields means live column presence; mapping means semantic correspondence to the
paper, including units, direction, product/version, and code meanings. A header
probe can verify fields without verifying mapping. Reuse existing matching probes
in the shared index rather than discarding known access evidence. Never lower a
supported field/access claim merely to bypass a missing evidence link; attach its
actual probe and keep genuine semantic or coverage uncertainty in its own dimension. Set a
dimension to unverified when its evidence is insufficient. not_applicable is
allowed for fields of unstructured records and for identifiers when no external
link is needed; explain why in mapping_notes. Do not use it to skip actual fields
of a SAS/PostgreSQL table.

A complete route requires verified mapping as well as access/fields/coverage/identifiers.
A verified coverage claim needs bounded required calendar years and a specified
population. If actual event years or the benchmark universe are unknown, preserve
that gap rather than declaring a public archive complete for it.

For local access/fields marked verified, include a successful probe of that exact
resource and every claimed field. A readable directory alone is insufficient.
Local coverage=verified additionally requires a frozen coordinator confirmation
whose location, period, population and frequency support the requirement.
Sampled dates, file modification times, declared row counts and vendor-wide
documentation do not establish complete local coverage. A bounded probe's
rows_read is the slice size, never the table's total observations.

A coordinator coverage confirmation has kind=coverage_confirmation,
verification=verified, location, a nonempty basis, and coverage containing begin,
end, years, population and frequency. It must be backed by reviewed coverage
evidence, not inferred from file existence. An access confirmation has
kind=access_confirmation, verification=blocked, requirement_id and a documented
basis for the current access barrier and absence of an allowed route.

The helper calculates requirement status:

- local_ready: at least one complete verified local route.
- public_acquisition_required: no complete local route but a verified public route.
- access_blocked: no complete route and a frozen confirmation of a mandatory
  barrier. Missing catalog entries, local timeouts or permissions alone cannot
  establish this status.
- undetermined: anything else, with a specific unresolved_reason.

For a fit, a confirmed mandatory blocker dominates; otherwise unresolved inputs
dominate; otherwise any required public acquisition dominates; otherwise all
inputs are local. A model containing multiple fits keeps their separate outcomes.
Paper summaries distinguish all feasible fits, some feasible fits and none
confirmed feasible. Unknown fits remain in the denominator.

For an entirely synthetic fit, set data_mode=synthetic_only, give a specific
data_mode_reason and original-paper data_mode_evidence_ids, and use an empty
requirement_ids list. Its entire supporting/joint estimation closure must also
use generated inputs. Each variable still needs a source-supported construction
and non_data_reason; complete all seven design aspects and the temporal audit.
Do not invent an observed-data requirement for a random seed, estimator choice,
error variance or simulation parameter. Python assigns
no_observed_data_required. Any empirical calibration, benchmark or other observed
input instead requires data_mode=observed and ordinary requirements. A paper
with no baseline regression remains not_applicable, a distinct case.
Judge this per frozen fit, not by labeling the whole paper: later empirical
applications can exist outside the assigned model inventory. Flag a consequential
upstream omission in review_notes without silently expanding the frozen scopes.
Unreported DGP parameters that affect the target results remain blocking
specification issues; a freely chosen random seed need not be blocking. Do not
assume scale/parameter invariance without a source-supported justification.

implementation_issues describe unresolved specifications, ordinary construction,
manual coding, linkage and data-vintage differences. Mark unresolved essential
definitions/estimators as blocking; routine construction work need not be blocking.
Before asserting an essential detail is absent, search relevant terms throughout
the assigned reading and follow its appendix/table-note/footnote cross-references.
A derivation can specify the estimator or inference rule even when the main
methods paragraph does not repeat it. Inspect the PDF if extracted text omits a
needed sign, equation or line. Describe the locations checked in an unresolved
specification issue. Keep a detail not yet located distinct from a source that
actually leaves the design unspecified.
attempt_ready is true only when all inputs are local (or no observed inputs are
required) and no implementation issue is marked blocking. Explicit calendar
indicators use existing date inputs; uncertain estimation choices belong here,
not in invented dataset requirements. It means ready to attempt reconstruction, not completed data
engineering or reproduced results. Never use reported coefficients to tune maps.

## Probe requests and bounds

The probe command reads one JSON request. A SAS reader runs directly in the sole
bounded child process, so its timeout also terminates its actual reader. All probes have a 15-second outer time
limit, at most 1,000 returned rows, and no recursive directory discovery. Failures
are recorded as unverified, with their actual error. Optional timeout_seconds
can reduce the bound; optional row_limit defaults to one.

For kind=sas, specify dataset (qualified catalog name) and fields (actual column
names). Optional row_offset is bounded at 1,000; date_fields records sampled
numeric ranges plus SAS formats without asserting coverage. Use row_limit rather
than metadataonly reads of huge files. Only exact catalog paths under the approved
ACCTREPL_SAS_ROOT directory are supported.

For kind=postgres, specify database (wrds or data_store_api). Omit table to obtain
bounded table metadata. For a table probe, specify schema, table and fields;
optional filters contain field, op (eq/ge/le) and value. Identifiers are quoted,
values parameterized, and the transaction is read-only with a five-second
statement timeout. No arbitrary SQL is accepted.

For kind=files, specify resource_id (sec_raw, sec_parsed, lm10x) and optionally an
exact relative_path. Directory probes establish existence only. Exact file
probes read at most a 256-byte prefix and record its hash, not document contents.
No globs, recursive scans or paths outside the documented resource are allowed.
NDACAN is inventoried but is outside this campaign's authorized external checks.

## Window arithmetic

The window subcommand accepts optional --begin/--end anchor years and repeatable
--lookback-months/--lead-months nonnegative offsets. Add each nested construction
offset separately. It rounds the total outward to calendar-year bounds; it cannot
infer source timing, resolve whether a lag applies before or after scaling, or turn
an unknown event endpoint into a known date. Read the source before choosing offsets.

## Campaign and output

The coordinator uses prepare to freeze work items and a copy of the skill for
each round. Limits are seven pilot rounds and one full sweep. A full sweep
requires an accepted, published pilot using the same skill version. A failed
round still consumes its slot; format/evidence corrections within that round
do not create a new independent pilot. Preserve drafts and final outputs.

Workers write only their assigned drafts, probe requests/artifacts and assessment.
Use template to obtain the output header, then fill the schema and run finalize.
Computed statuses/provenance are filled by Python; substantive unsupported claims
cause errors. validate checks a finalized result without writing.

publish verifies original input hashes and every assigned paper, and exports
ordered assessments.jsonl, summary.json and summary.csv in the run directory.
Papers without baseline regressions remain present as not_applicable. Unknown cases remain
present with reasons. Publication never rewrites source model/sample extractions.

The coordinator can supply prepare --confirmations INDEX.json. The index is keyed
by inventory paper_id; each value has coverage_confirmations and/or
access_confirmations arrays of {path, sha256}. Paths resolve from the project
root and confirmation artifacts must be stored inside that project. The helper validates artifact types, hashes and required fields before
charging a round, then freezes selected references into work items. A coordinator
must review the underlying evidence before creating these artifacts. Omitting
the option supplies no confirmations and never infers coverage or access denial.

Published earlier rounds retain their frozen schema and helper snapshots. Replay
them from the project root with scripts/validate_feasibility_run.py --run RUN;
the wrapper sets the project root correctly for archived relative evidence paths.
The current helper validates schema 1.2. A recorded schema conversion is a
coordinator review of existing outputs, not another independent Luna sweep;
preserve the original aggregate, work items, review decisions and converter hashes.

## Available-data review

Use this procedure in both feasibility skills. The assessment records what the evidence establishes. The accompanying review records what the researcher can try with the available data. A shorter history can support an attempt even though complete original coverage is unverified. Preserve the native `data_status`, `attempt_ready` and code-readiness evidence. Report the review’s `classification` as the proposed decision for the next attempt, alongside any difference from the native assessment.

### Review the baseline

1. Start with the mandatory inputs of each assigned baseline fit, including supporting estimates, sample selection, reference populations, identifiers, leads and lags. Use the accepted preparation’s fit links when available. Check the paper’s definitions and table notes, then any relevant deposit code. An unrelated appendix, optional sensitivity test or unused vendor file cannot block a baseline.
2. Identify the measured quantity, unit, frequency, population, date and joining keys. Check the actual product, fields, link files and current holding. Use the authorized catalog, bounded probes, reviewed downloads and the assigned deposit. A database name, an index page or a zero count in a short slice does not settle availability.
3. If the source is available but the definition is ambiguous, put the conflict and source locations in the assessment’s review notes and the relevant fit issue or package action. In the review, record each choice and its plausible alternatives. Check the paper, cited definitions, data dictionary and code for sign, scale, timing, numerator, denominator, sample screen and links. Keep genuinely different constructs distinct. An unobserved treatment, proprietary score or hand-coded label has to be sourced or independently reconstructed.
4. Use the available vintage within the original sample period. Retain required lags and leads. Specify how to measure the first and last usable years, internal gaps, unmatched identifiers, nonmissing values, sample attrition and remaining variation for each affected fit. Keep the original coverage flag unverified unless the evidence meets the assessment rules. Do not extend dates, fill missing values with zero, apply today's status retrospectively or infer a missing panel from a failed probe.
5. If a mandatory input is missing, check the relevant companion files, aliases, dated crosswalks, current releases and accessible public or local equivalents. Require the same economic quantity and usable keys. A public series can replace a delivery channel. A field is usable only when its definition, units and linking keys support the intended construction. A present-day category is usable for a historical observation only when the paper specifies that convention or a dated source supports it. A different outcome, coarser unit or unrelated universe cannot replace a required variable. If the authors selected records from public documents, check whether the published criteria and dated identifiers allow independent reconstruction. If an author-specific link or irrecoverable historical classification is essential, record the failed alternatives and mark the affected source Blocked.

### Record the decision

| Input finding | Use when |
|---|---|
| `local_available` | Identified, accessible sources support a concrete construction. A variable choice, unknown vintage equivalence or uncertain length of history can remain. Specify how to check usable overlap. |
| `public_acquisition_required` | An identified public file, series, table or archive still needs collection or transcription. Give the source, needed fields and identifiers, dates and next step. A temporary outage can leave an established public route in this class. |
| `access_blocked` | The required observations, label, identifier, license or usable history could not be found after checking plausible routes. Include the missing item and alternatives checked. This is a decision for the current installation. No claim of global unavailability or provider denial is needed. |
| `undetermined` | A specific unresolved question about the target, source identity or an incomplete access check still prevents a decision. Name the evidence that would resolve it. A timeout alone does not show the input is missing. |

Where no usable intersection remains after all supported constructions and sources have been checked, change the review to Blocked. If a partial intersection remains estimable, use it and report how its population and dates differ. Verify the required pre/post, treatment/control and lag or lead observations. A shorter window with no identifying variation cannot support the same test. Never remove a mandatory variable to make a fit run. Stop after identifying a mandatory blocker. Otherwise cover every linked requirement exactly once, grouping inputs that share a finding.

The helper takes the most restrictive finding in the order Blocked, Undetermined, Preparation required, Ready. For JAR it applies the original scope's code readiness through the shared matrix unless a documented [baseline setup recheck](../../check-execution-feasibility/SKILL.md#recheck-unresolved-baseline-code) resolves previously undetermined code. A data solution can leave the package Undetermined. Preserve N/A and separate manual exclusions. A planning verdict cannot grant access, certify a prepared handoff, change a prior execution or trigger a download.

### Save the check

After the native assessment is finalized and installed, run from the repository root. For JAR append `--package PACKAGE_ID` to the template command. If a reviewed preparation maps the actual baseline, append `--basis preparation`. Otherwise the template uses the assessment’s fit or selected scope IDs.

For a subsequent JAR setup recheck with that preparation, also append `--setup`. Fill `setup_review` using the package skill. Preserve the original scope evidence, the source branch selected for the fits and all relevant issue IDs. Record one disposition and finding per issue. The helper keeps any remaining user setup or unresolved issue pending. With a documented preparation step and all issues accounted for, it applies the matrix with baseline code readiness `preparation_required`.

```sh
python3 scripts/feasibility_review.py template --paper PAPER_ID > DRAFT.json
python3 scripts/feasibility_review.py finalize DRAFT.json
python3 scripts/feasibility_review.py finalize DRAFT.json --write
python3 scripts/feasibility_review.py check
```

Keep the draft private. Preserve the identity and evidence fields. Split `checks` by finding and fill each `status`, `requirement_ids` and `finding`. For a missing input add `alternatives_checked`. Cite named tables, fields, source documents or the linked requirement evidence. Fill `coverage_check` with the overlap or recovery test. For each ambiguity add a `definition_checks` entry with a `choice` and at least two distinct `options`. State which options are diagnostics. Leave the list empty when there is no defensible alternative. Use relative paths and public references only.

Check the preview before saving. The helper writes one JSON under `output/feasibility_reproduction/reviews/` by paper ID or `output/feasibility_execution/reviews/` by package ID. It binds the assessment bytes and the requirement-to-fit links. A preparation-based review also binds the sample and model hashes. A package review identifies the execution scope and points to the recorded issues when code still prevents an attempt. If the scope changes, review those links again. Leave signed assessments, preparation reports and manual verdicts unchanged when running the helper.

### Hand off the choices

Preparation verifies real observations and inputs under the selected construction. Reproduction specifies the primary interpretation before viewing estimates, tries each defensible alternative on common support when possible, and reports choices that failed or were inapplicable. Vary one choice at a time unless definitions must move together to preserve units or timing. Record each difference in sample size and coverage along with the results. Do not select a specification for its agreement with the paper.
