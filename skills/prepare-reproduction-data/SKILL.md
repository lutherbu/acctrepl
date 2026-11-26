---
name: prepare-reproduction-data
description: Verify, pilot and acquire the original-period inputs to a paper's baseline accounting models. Write a portable JSON handoff for the reproduction runner or an evidence-backed explanation of the outstanding data requirements.
---

# Prepare reproduction data

Work on the assigned catalog paper. Write one private draft conforming to [output.schema.json](references/output.schema.json). From the project root run `python scripts/preparation_record.py template --paper PAPER_ID --output DRAFT`. The template carries the input hashes and exact baseline fit IDs. The coordinator supplies the working directory and, for JAR, the deposit identity.

## Identify mandatory inputs

1. Start with the cited paper's reconstruction assessment or the JAR deposit's selected execution scope. Follow the sample and model records, then the parsed paper, focusing on sample formation, variable definitions, supporting models, identifiers and lags. Consult the pinned PDF if text or a table is ambiguous. Read deposited documentation or partial code for actual filenames, ranges, definitions and linkage keys.
2. Map mandatory requirements to each assigned fit. A deposit assessment can describe software or a supplementary branch outside the paper's baseline. Cite the evidence for the baseline scope. Check verified local subscriptions and permitted deposited inputs first. Preserve the distinction between observations, identifiers and reference material. A brand, file name, download link or successful HTTP response alone cannot establish usable data.
3. Confirm fields, historical coverage, units, vintage when material, and identifiers. Use existing provider metadata and bounded checks at authorized locations. Include the source of each conclusion in `evidence` (paper page, assessment/requirement ID, deposit member and line, local catalog entry or clean public URL with access date). Refer to stored local resources with prefix-plus-relative-path locators or a catalog database and qualified table. Keep the local prefix mapping in the ignored `output/preparations/map.json`. Only use workspace-relative paths for downloaded/deposited files.

If a cited paper's earlier assessment assigns an input to the wrong fit, keep the requirement in the paper record and link it to the fits that use it. For each corrected fit, add a `design_note` naming the omitted requirement IDs and explaining the equation or table that supports the change. In its `evidence`, cite the pinned feasibility path followed by `#/assessments/INDEX` (zero-based) and the pinned reading path followed by `#page=NUMBER` (the parsed page number). The validator gives the fit's assessment reference, and the independent reviewer checks the paper.

Report what each check establishes. A bounded sample can demonstrate that fields, dates or identifiers occur. Use source inventories and coverage evidence to determine whether the raw inputs cover the study's period and population. Reproduction applies the paper's sample screens and measures the resulting observation count. When vintages differ, identify which assignments, definitions or observations may differ and which baseline fits they affect. Reconcile earlier “pending” or “unattempted” statements against the final transfer receipt.

For a cataloged local holding, run `python skills/check-replication-feasibility/scripts/feasibility.py probe --catalog output/feasibility_reproduction/resources/catalog.json --request LOCAL.json --output RECEIPT.json` from the repository root. Place both JSON files in the assigned private work directory. Use the configured resource roots or their entries in the private prefix map. The helper checks named SAS tables, database tables and documented file locations. [Probe request fields and bounds](../check-replication-feasibility/references/assessment_rules.md#probe-requests-and-bounds)

If any mandatory input requires a new subscription, payment or private agreement and no authorized equivalent exists, stop this paper immediately. Record the evidence and a Blocked recommendation. Prune its new pilot staging even if a different source passed. An existing licensed local holding can satisfy the requirement after its fields, coverage and keys are verified.

## Pilot and acquire

Use [acquire.py](scripts/acquire.py) for paper-specific public downloads. Run its `--help` and the relevant subcommand's help for the plan format and staging paths. Identify authoritative endpoints from the assessment or verified provider documentation. Save a private acquisition plan covering the required files, queries and date partitions. Public sources have a clean source URL and a reproducible retrieval recipe in the result. Temporary links, raw observations, private paths, credentials and proxy settings belong outside public records.

The coordinator accepts HTTP(S) acquisition plans with a `sources` list and per-source `requests`. Put the `sha256sum` of the saved plan file in the request envelope. The ledger separately identifies the plan by its normalized JSON digest. If a submission fails validation, read the coordinator's feedback, correct the submission and reuse verified receipts.

Use representative bounded pilots before bulk acquisition. Route U.S. data and fresh provider metadata requests through the runtime `ACCTREPL_US_DATA_PROXY`. Previously verified assessment evidence can establish candidate endpoints and sizes if dated accurately. For a large flat file, choose a small byte range, a few identifiers or a short date window. If only a complete archive can answer the pilot question, document why. Inspect the returned schema, identifiers, dates, coverage and vintage. Request the smallest sufficient original-period slice. Combine size and time estimates across the paper using remaining bytes/pages, observed throughput and provider pacing. The defaults are 100 GB decimal and 12 hours. Count pilot and retry transfers. A complete archive used as a pilot is subject to the same bulk limits. An unknown or excessive upper estimate requires an operator decision. Only the coordinator can record an actual operator approval.

After all mandatory sources pass their pilots, acquire and verify full coverage. Record accepted file paths, byte counts and SHA-256 values from the acquisition receipt. Source data and acquired files are local and Git-ignored. A paper whose authorized local and deposited inputs suffice can pass without a network transfer. If a mandatory pilot fails after a bounded retry or documented alternative, stop this paper's acquisition, prune only its new staging and preserve the budget ledger and evidence. Keep resumable progress during an approval pause.

## Record the outcome

| Status | Condition and recommendation |
|---|---|
| `prepared` | All baseline fits have verified mandatory inputs. Give each fit its requirement IDs and each requirement its verified input IDs. |
| `blocked` | A mandatory source needs new payment, licensing or private access, or its required historical data are demonstrably unavailable through an authorized equivalent. Identify the affected requirement and evidence. Recommend `blocked`. |
| `unresolved` | Source identity, equivalence or coverage is still uncertain after investigation. Explain the evidence gap and recommend `undetermined`. A temporary proxy, provider or runtime failure is an operational issue and carries a null recommendation. |
| `awaiting_approval` | A credible acquisition bound is missing or exceeds the approved size or time. Report both estimates, the relevant sources, and the smallest viable alternative. Use a null recommendation. |

Read `download_budget` from `acquire.py budget --paper PAPER_ID` after the last transfer, including after pruning. For a prepared handoff using only existing local or deposited files, add `--local-only`. Give the basis for each bulk size bound in the private plan's `size_basis`. A size printed in a pilot response can describe that response alone. Use provider inventory or representative windows to bound the complete request.

Leave `review.status` pending. Run `python scripts/preparation_record.py validate DRAFT --for-review` from the project root to check the available physical inputs, transfer ledger and assigned skill digest. Return the draft path, its SHA-256 and material evidence for independent review. Preparation ends with the JSON handoff.
