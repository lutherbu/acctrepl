# Patch proposal: jar-94dfee943807

Accounting for Published Empirical Claims: Understanding and Improving Registration- Based and Traditional Editorial Processes

DOI: 10.1111/1475-679X.12208

Status: proposal only. No author code has been changed or executed.

## Target and readiness

| Scope | Classification | Ready route | Data access | Execution readiness |
|---|---|---|---|---|
| full_pipeline | undetermined | — | undetermined | no_runnable_code |

### full_pipeline

Author-documented conference and researcher-discretion surveys and reported analyses, using both supplements.

Entry points: No runnable entry point established.

Dependency closure: unresolved; see the issues and actions below.

## Source provenance

```
{
  "identity_notes": [
    "Original supplements in this paper folder form one package."
  ],
  "import_manifest_sha256": "b97047adb3893314e60a4431baa3421037fe551c2de24381a95af67eee22b386",
  "package_files": [
    {
      "path": "JAR-Volume 56/Issue 2/12208 - Accounting-for-Published-Empirical-Claims-Understanding-and-Improving-Registration-Based-and-Traditional-Edito/brs-datasheet-and-file.zip",
      "sha256": "347284ee223d50b6761ea82d48356a1925cbd6741db4334dbb95186422b27aa0"
    },
    {
      "path": "JAR-Volume 56/Issue 2/12208 - Accounting-for-Published-Empirical-Claims-Understanding-and-Improving-Registration-Based-and-Traditional-Edito/brs-online-appendices.zip",
      "sha256": "3e979d14a31305068c4843fd735c19f6e93e59860cf3648652377c9ba4eb65c0"
    }
  ],
  "resource_catalog_sha256": "2e0cc18a6d03d4000bb972f81bec1ed75d8a7bb9b45a11f28c6b909153c0fb68",
  "skill_sha256": "b134ca35b9061f37521b8ca6295818926f18b15d83780c05f2003dc97cc2cb10",
  "work_item_sha256": "b32caaee2e67bcc111e7948b37ff941688a2eee3f94e6077ac0d28da773dc514"
}
```

## Proposed actions

### act-confirm-quantitative-inputs: Confirm the article’s exact quantitative variables and anonymized input files, their coverage, and the terms for obtaining them.

Scopes: full_pipeline. Type: access_request. Certainty: conditional.
Addresses: req-conference-analysis-inputs, req-discretion-analysis-inputs, issue-survey-coverage
Evidence: ev-datasheet-retention, ev-conference-workbook, ev-discretion-workbook, ev_discretion_scale_items

Preparation / proposed procedure:

1. Confirm with the authors or journal which tables use the supplied workbooks.
2. Request the remaining anonymized survey responses, codebook, and any coding or derived fields.

Validation to perform later:

- Use bounded checks to match an authorized input’s field names and coverage against the codebook and each reported analysis.

### act-clarify-analysis-steps: Map the documented preparation steps and analysis procedures to the reported tables and figures.

Scopes: full_pipeline. Type: clarification. Certainty: conditional.
Addresses: issue-analysis-workflow
Evidence: ev-datasheet-roles, ev-discretion-recipe-a, ev-discretion-recipe-b, ev-combined-inventory

Preparation / proposed procedure:

1. Preserve the two original ZIPs and their free-response materials.
2. Obtain the analysis program or precise manual analysis instructions, including required software and the table-to-input map.

Validation to perform later:

- Verify the resulting workflow against the reported outputs before any execution attempt.


## Remaining issues and prerequisites

- issue-survey-coverage [unresolved; full_pipeline]: The two free-response workbooks are available. The response values, coding and coverage needed for the reported quantitative analyses remain unresolved.
- issue-analysis-workflow [unresolved; full_pipeline]: The datasheet and transformation instructions describe anonymization and processing of survey responses. The two archives provide no executable analysis program or table-to-input mapping.
- req-conference-analysis-inputs [undetermined]: Complete participant-level quantitative responses and any codes for the conference survey, with fields and observations mapped to the reported analyses.
- req-discretion-analysis-inputs [undetermined]: Complete participant-level frequency and extent ratings and any codes for the researcher-discretion survey, with fields and observations mapped to the reported analyses.

## Review notes

- Both archived supplements belong to this paper and were reviewed as one package. The datasheet and transformation guide document preparation. The appendices supply the survey instruments and free-response materials.
- The quantitative response files and exact analysis-to-input mapping remain unresolved. The package has no executable analysis entry point or verified analysis-only route.
