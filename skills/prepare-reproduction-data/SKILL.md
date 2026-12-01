---
name: prepare-reproduction-data
description: Verify, pilot and acquire the original-period inputs to a paper's baseline accounting models. Write a portable JSON handoff for the reproduction runner or an evidence-backed explanation of the outstanding data requirements.
---

# Prepare reproduction data

Work on the assigned catalog paper. Write one private draft conforming to [output.schema.json](references/output.schema.json). From the project root run `python scripts/preparation_record.py template --paper PAPER_ID --output DRAFT`. The template carries the input hashes and exact baseline fit IDs. The coordinator supplies the working directory and, for JAR, the deposit identity.

## Scratch and final output

Run `python skills/prepare-reproduction-data/scripts/acquire.py locations --paper PAPER_ID` from the repository root to find the installation’s scratch directory, resource map and final report. Scratch defaults to `../candidate_search/preparations/`. Configure the directory in the private `.local/preparation-scratch.json` (`{"path":"../candidate_search/preparations"}`), or override it with `ACCTREPL_PREPARATION_SCRATCH`. Use the current repository helper for storage, including when working from frozen scientific instructions.

Keep working files in the assigned scratch directory. The downloader stores pilots and partial transfers in `transfers/` and verified files in `accepted/<paper_id>/` under scratch. A `fetch` receipt’s `path` opens the staged bytes. In an `accept` receipt, `local_path` opens the verified bytes and `path` is the portable value to enter in the report’s `locator.path`, alongside the size and SHA-256. To open a file from an existing report, pass its locator to `acquire.py locations --paper PAPER_ID --path LOCATOR`.

The final preparation output is `output/preparations/records/<paper_id>.json`. Accepting a report leaves the bytes in scratch. When reproduction starts from an accepted `prepared` report, its runner moves the verified inputs linked to the assigned fits into Git-ignored reproduction storage. If a regression needs a reference file, link its input ID to the corresponding requirement.

## Identify mandatory inputs

1. Start with the cited paper's reconstruction assessment or the JAR deposit's selected execution scope. Follow the sample and model records, then the parsed paper, focusing on sample formation, variable definitions, supporting models, identifiers and lags. Consult the pinned PDF if text or a table is ambiguous. Read deposited documentation or partial code for actual filenames, ranges, definitions and linkage keys.
2. Map mandatory requirements to each assigned fit. A deposit assessment can describe software or a supplementary branch outside the paper's baseline. Cite the evidence for the baseline scope. Check verified local subscriptions and permitted deposited inputs first. Preserve the distinction between observations, identifiers and reference material. A brand, file name, download link or successful HTTP response alone cannot establish usable data.
3. Confirm fields, historical coverage, units, vintage when material, and identifiers. Use existing provider metadata and bounded checks at authorized locations. Include the source of each conclusion in `evidence` (paper page, assessment/requirement ID, deposit member and line, local catalog entry or clean public URL with access date). Refer to stored local resources with prefix-plus-relative-path locators or a catalog database and qualified table. The private prefix mapping lives in `map.json` under scratch. Cite original deposits by repository-relative path. For a verified archive member staged separately, keep `kind: author_deposit`, identify its archive and member, and use `output/reproductions/resources/prepared_inputs/<paper_id>/<source_id>/<member_path>` as its portable locator.

If a cited paper's earlier assessment assigns an input to the wrong fit, keep the requirement in the paper record and link it to the fits that use it. For each corrected fit, add a `design_note` naming the omitted requirement IDs and explaining the equation or table that supports the change. In its `evidence`, cite the pinned feasibility path followed by `#/assessments/INDEX` (zero-based) and the pinned reading path followed by `#page=NUMBER` (the parsed page number). The validator gives the fit's assessment reference, and the independent reviewer checks the paper.

Report what each check establishes. A bounded sample can demonstrate that fields, dates or identifiers occur. Use source inventories and coverage evidence to determine whether the raw inputs cover the study's period and population. Reproduction applies the paper's sample screens and measures the resulting observation count. When vintages differ, identify which assignments, definitions or observations may differ and which baseline fits they affect. Reconcile earlier “pending” or “unattempted” statements against the final transfer receipt.

For a cataloged local holding, run `python skills/check-replication-feasibility/scripts/feasibility.py probe --catalog output/feasibility_reproduction/resources/catalog.json --request LOCAL.json --output RECEIPT.json` from the repository root. Place both JSON files in the assigned private work directory. Use the configured resource roots or their entries in the private prefix map. The helper checks named SAS tables, database tables and documented file locations. [Probe request fields and bounds](../check-replication-feasibility/references/assessment_rules.md#probe-requests-and-bounds)

If any mandatory input requires a new subscription, payment or private agreement and no authorized equivalent exists, stop this paper immediately. Record the evidence and a Blocked recommendation. Prune its new pilot staging even if a different source passed. An existing licensed local holding can satisfy the requirement after its fields, coverage and keys are verified.

## Pilot and acquire

Use [acquire.py](scripts/acquire.py) for paper-specific public downloads. Run its `--help` and the relevant subcommand's help for the plan format and staging paths. Identify authoritative endpoints from the assessment or verified provider documentation. Save a private acquisition plan covering the required files, queries and date partitions. Public sources have a clean source URL and a reproducible retrieval recipe in the result. Temporary links, raw observations, private paths, credentials and proxy settings belong outside public records.

The coordinator accepts HTTP(S) acquisition plans with a `sources` list and per-source `requests`. Put the `sha256sum` of the saved plan file in the request envelope. The ledger separately identifies the plan by its normalized JSON digest. If a submission fails validation, read the coordinator's feedback, correct the submission and reuse verified receipts.

Use representative bounded pilots before bulk acquisition. Route U.S. requests through the runtime `ACCTREPL_US_DATA_PROXY`. Use dated provider evidence for endpoints and sizes. For large files, probe a short range, a few identifiers or a short window. For a range pilot, use the receipt’s `range_total_bytes` when the provider identifies the complete file size. `bytes` counts only the transferred range. Explain when a complete file is necessary. Verify the returned fields, identifiers, period and vintage. A file used as both pilot and bulk input follows the bulk rules.

Estimate the full required acquisition for the paper. Add previously metered bytes, including retries, to the remaining upper bound after verified local reuse. For work split into batches, record the whole estimate with `acquire.py scope --paper ID --total-bytes N --reference EVIDENCE`. Estimate duration from transfer speed and request pacing. Duration alone does not require approval. Below 100 decimal GB, proceed directly. From 100 through 500 GB, submit to the shared large-download queue. Above 500 GB, request approval before entering that queue. If full size is unknown, use a bounded metadata pilot to price it. A small pilot cannot establish the size of the full source. The coordinator records approvals and any explicit paper-specific limits. Use `acquire.py queue` to inspect the queue.

After all mandatory sources pass their pilots, acquire and verify full coverage. Record accepted paths, byte counts and SHA-256 values. Source data stay local and Git-ignored. For partial batches, assign distinct source IDs and select a pilot from the new batch that can be reused within it. A rejected duplicate request can be corrected before any transfer. When a mandatory pilot fails after a bounded retry or documented alternative, stop acquisition and prune pilot staging. Preserve previously completed bulk files and the budget ledger.

## Record the outcome

| Status | Condition and recommendation |
|---|---|
| `prepared` | All baseline fits have verified mandatory inputs. Give each fit its requirement IDs and each requirement its verified input IDs. |
| `blocked` | A mandatory source needs new payment, licensing or private access, or its required historical data are demonstrably unavailable through an authorized equivalent. Identify the affected requirement and evidence. Recommend `blocked`. |
| `unresolved` | Source identity, equivalence or coverage is still uncertain after investigation. Explain the evidence gap and recommend `undetermined`. A temporary proxy, provider or runtime failure is an operational issue and carries a null recommendation. |
| `awaiting_approval` | The required download still lacks a credible size bound after bounded checks, exceeds the approved byte limit, or exceeds an explicit paper-specific restriction. Report the size and duration estimates, the relevant sources, and the smallest viable alternative. Use a null recommendation. |

Read `download_budget` from `acquire.py budget --paper PAPER_ID` after the last transfer, including after pruning. For a prepared handoff using only existing local or deposited files, add `--local-only`. Give the basis for each bulk size bound in the private plan's `size_basis`. A size printed in a pilot response can describe that response alone. Use provider inventory or representative windows to bound the complete request.

Leave `review.status` pending. Run `python scripts/preparation_record.py validate DRAFT --for-review` from the project root to check the available physical inputs, transfer ledger and assigned skill digest. Return the draft path, its SHA-256 and material evidence for independent review. Preparation ends with the JSON handoff.
