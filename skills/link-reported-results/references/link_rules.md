# Link rules

A link says which Stata quantity estimates the same thing as a printed row. Decide it from definitions and code only.

| Situation | Link |
|---|---|
| Same variable under another name | `_b[term]`, scale 1 |
| Paper prints group totals, Stata reports contrasts with a base group | `_b[_cons] + _b[4.stage]`; the base group is `_b[_cons]` |
| Paper prints a total but its t or p tests the increment | the total in `expression`, the increment in `statistic_expression` |
| Paper prints a contrast, Stata reports totals | `_b[2.stage] - _b[1.stage]` |
| Paper prints a sum or difference of coefficients | the same arithmetic on `_b[...]` |
| Reversed coding, such as small instead of large firms | `_b[term]` with scale -1; for a dummy this holds for its slope, not for the intercept |
| Known unit difference stated in the paper or code, such as percent and decimal | `_b[term]` with that scale |
| Units differ by a positive factor that the code and paper do not give | `_b[term]` with scale `null`; only direction and significance are compared |
| Interaction | the crossed term with the same components, in any order |
| Several equations | `_b[equation:term]` |
| Paper intercept, fixed effects absorbed in Stata | `no_counterpart` |
| Marginal effect, odds ratio or standardized coefficient printed, raw coefficient in Stata | `no_counterpart`, unless the stored estimate is that quantity |
| Variable left out, replaced by a different concept, or split into several terms | `no_counterpart`, name what the code uses |
| Two or more terms fit equally well | `unclear` |

A proxy still counts as the same row when the design says it stands in for the paper's variable. Say so in `basis`.

Each term may serve one row of a fit, except inside a sum or difference. Never write a number other than a coding constant or a scale. Ratios, products and other nonlinear functions of coefficients are `no_counterpart`.

**Terms that are not plain variables.** `estpost ttest` stores the difference as `_b[x]` and the group means as `_b[mu_1:x]` and `_b[mu_2:x]`; check how the code codes the groups before you link a difference. Averages by group are `_b[statistic:group]`.

**Choosing the estimate.** A table can hold several stored estimates for one paper column. Take the one whose title or command matches the paper's column: sample, outcome, controls and definitions. Alternatives that change the proxy or sample are not the paper's column. If two match equally, use the first and say so in `estimate_basis`.
