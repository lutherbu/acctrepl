---
name: link-reported-results
description: Link each reported coefficient row of an accounting paper to the Stata term that reproduces it, without seeing any result. Use after a reproduction package is final and before review/review.py compares its numbers.
---

# Link reported results

Published rows and Stata terms rarely share a name. This skill writes one link per row, so that every later comparison runs by script. Links are drafted once and saved.

## Blinding

Links must not depend on whether the numbers agree. While drafting, do not open `tables/`, logs, `runtime/`, `review.md`, `outcome.json`, `.local/reviews/`, the result tables in `review/` and `output/reviews/`, or the `reported` values of the model record. Work from the worksheet, the notebook code, `design.md` and the paper's variable definitions. If you have already seen the results of a paper, say so in `review_notes`.

## Steps

1. Rerun the package so its terms are known (skip this when it has no local data; its stored tables are read instead): `python3 review/review.py run --papers PAPER_ID`.
2. Print the worksheet: `python3 skills/link-reported-results/scripts/worksheet.py PAPER_ID`. Scripts have already linked every row that names, labels, definitions or position settle. Only the rest is listed. An asterisk marks a research-interest row.
3. Decide each listed row with the [link rules](references/link_rules.md). Read the cell's code and the design notes when names are not enough.
4. Write the answers as a small JSON object, one entry per row, keyed by the fit name after `##` and `parameter_id`:

   ```json
   {"table5_model1": {
      "estimate": "m1",
      "estimate_basis": "titled as the paper's sample",
      "row_11_shakeout": {"expression": "_b[_cons] + _b[4.stage]", "basis": "Paper prints stage totals; Stata reports contrasts."},
      "row_12_size": {"no_counterpart": "The cell omits firm size."},
      "row_13_other": {"unclear": "Two terms fit the label equally well."}}}
   ```

   `estimate` is needed only where the worksheet shows none, for example because the names contradict the column order. Choose it from names, titles and code. `scale` defaults to 1. Add `estimate` to a row only when another stored estimate of the same table holds it, for example when each average is stored separately. Three further forms are for special rows:

   - `{"confirm": "The stored estimate is the marginal effect."}` accepts the term shown after `suggested:`. The script suggests rather than links when the paper prints something other than a coefficient.
   - `statistic_expression` beside `expression` names the quantity that the printed t or p tests, when that is not the printed estimate.
   - `"scale": null` marks units that differ by an unknown positive factor.
   A row under `tests to link` is a joint or difference test that carries the research question. Answer it inside the fit, under `tests`:

   ```json
   {"table3_model8": {"tests": {
      "joint_f_ceo": {"scalars": {"statistic": "F_CEO", "p": "P_CEO"}, "basis": "The cell stores the joint F test of the CEO indicators."},
      "slope_gap": {"difference": [{"model_id": "a", "result_set_id": "a1", "expression": "_b[x]"},
                                   {"model_id": "b", "result_set_id": "b1", "expression": "_b[z]"}],
                    "basis": "The paper tests slope A minus slope B."}}}}
   ```

   A difference treats the two standard errors as independent. `no_counterpart` and `unclear` work as they do for rows.
   When the package estimates several readings of a specification that the paper describes in conflicting or incomplete ways, list the others inside the fit, under `alternatives`:

   ```json
   {"table4_model1": {"alternatives": [
      {"reading": "adds SEC regional office effects",
       "source": "The table notes list these effects. Equation (1) and the table rows do not.",
       "cell_id": "specification_table4", "table": "tables/specification_table4", "estimate": "office_effects"}]}}
   ```

   The main link stays on the baseline that `design.md` names. Every reading uses the same row links; add `expressions` only where a term has another name. The review judges each reading by the same rule and shows whether the verdict depends on it. Sample or proxy sensitivities do not belong here.
5. Save and check: `python3 skills/link-reported-results/scripts/validate_links.py PAPER_ID --answers ANSWERS.json`. It merges the script links with your answers and writes `output/reviews/links/PAPER_ID.json`, which follows [output.schema.json](references/output.schema.json).

## Stop conditions

- Leave a row `unclear` when the code and definitions do not decide it. Do not guess. The review reports it as open.
- Set nothing to make a coefficient, sign or p-value agree. Sign flips and scales need a reason in the definitions or the code.
- When the paper's record or the notebook changes, its links become stale and the validator rejects them. Repeat the steps.
