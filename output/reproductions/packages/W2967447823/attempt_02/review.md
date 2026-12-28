# Independent review

## Findings

The construction and estimates are a defensible local reconstruction of Bowen, Rajgopal, and Venkatachalam (2008), *Accounting Discretion, Corporate Governance, and Firm Performance*. The annual and quarterly discretion measures, the governance first stage, future three-year accounting outcomes, and the April return windows follow the paper's stated timing (printed pp. 363–64, 366–73, 375–76, and 380–84). The local complete-case sample is substantially smaller than the paper's reported sample, and the estimates do not generally reproduce its main coefficients or fit statistics. The differences are retained and are not treated as a reason to alter the specification.

The annual accrual construction uses domestic, consolidated, industrial, standard-format USD records. Annual lags are formed only over consecutive fiscal years; quarterly YTD CFO and extraordinary-item cash flow are differenced only between consecutive quarters within the same fiscal year. Quarterly surprise frequency uses `(NIQ_q − NIQ_q−4)/ATQ_q−5`, with positive surprises below 0.0025 and at least six usable quarters. Future CFO and ROA are each averaged over all three required years. The NIQ/IBQ versus legacy item 76/IBCQ mapping remains a source-definition limitation: NIQ is the primary earnings series because the paper's prose describes quarterly after-tax income, and the alternative was not selected by matching the printed estimates.

The Table 3 first stages use all eleven governance terms, including MGR and AUDEXP; MGR appears in the printed Table 3 (printed p. 376) even though it is missing from the typeset equation. The Table 4 and Table 5 predicted governance component is the sum of those eleven governance terms only. It excludes economic controls, intercept, industry and year effects, and residual, as specified in the Table 4 note (printed p. 382). Table 4 uses conventional pooled OLS. Its exported p-values are two-sided, while the article reports t-statistics and applies one-sided tests when a sign is predicted. The original Table 3 and Table 4 notes suppress intercept, industry, and time-dummy coefficients; the exported intercept rows were removed accordingly.

STCLAIM uses one pooled factor from DDUR, R&D/AT, and `1 − PPEGT/(AT + DPACT + LIFR)`, the Table 1 definition on printed pp. 366–67. It is fit on eligible firm-years with complete inputs, before the final governance and outcome screens (3,095 observations; 46.11% of variance). Missing XRD and LIFR remain missing in the primary score. The zero-proxy factor is a separate sensitivity, compared on the same 943-row estimation sample. Under the same remaining complete-case screens, that convention raises eligible firm-years to 1,540, 597 more than the primary screen; no expanded-sample fit is reported. A second factor sensitivity uses the p. 370 R&D/sales and `1 − PPEGT/AT` wording. AUDEXP's primary denominator is the share of eligible industry sales, following p. 367; its p. 373 firm-share wording is reported separately. These industry denominators use the eligible Compustat population, not just the final estimation sample.

CEO-chair uses the annual CEO flag and dated annual title, leaving a missing title unknown. Top-team proportions retain ties at fifth-place annual pay. CEO wealth follows the p. 367 definition: salary, bonus, OTHANN, CEO shares excluding options valued at year-end PRCC_F, and both in-the-money option values. The p. 373 ownership-times-market-cap formulation is kept as a distinct sensitivity. Inside ownership is in shares-thousands divided by Compustat shares outstanding in millions times 1,000; missing top-five holdings are not zero. Institutional holdings use a common latest report date no later than fiscal year-end and within twelve months, with historical CUSIP and CCM links. Security positions are aggregated before dividing by period-end CRSP MSF SHROUT (thousands); positive S34 SHROUT1 (millions) is the fallback, while SHROUT2 is a reconciliation field. Missing denominators are not zero-filled and ownership above 100% is retained. These choices keep the relevant source units and reporting periods explicit.

## Sample and Table 4

The paper reports 3,154 firm-years from 1,009 firms after starting from 6,752 ExecuComp firm-years and applying industry, discretion, governance, ownership, and future-outcome screens (printed pp. 363–64 and Table 1). The local final panel has 943 firm-years from 422 firms; the four Table 3 first stages and all eight Table 4 estimates use those same 943 observations. The paper's reported sample is therefore not the observed local estimation sample. The construction shows important missing-input attrition, including XRD/LIFR, but does not identify data vintage as the cause of the full difference.

The focal estimates below are the predicted-governance coefficients. Current p-values are two-sided; paper t-statistics and coefficients are from Table 4 (printed pp. 380–81).

| Outcome and measure | Current b; t; p | Paper b; t |
| --- | ---: | ---: |
| Future CFO: ABACC | 0.5612; 1.69; 0.091 | 0.444; 1.32 |
| Future CFO: SMOOTH | 0.01233; 2.15; 0.032 | 0.010; 3.77 |
| Future CFO: FREQ | −0.3353; −1.87; 0.062 | 0.031; 0.41 |
| Future CFO: DISCIND | 0.2975; 1.98; 0.048 | 0.139; 3.06 |
| Future ROA: ABACC | 0.1008; 0.29; 0.769 | 1.093; 3.25 |
| Future ROA: SMOOTH | 0.00272; 0.45; 0.653 | 0.016; 5.72 |
| Future ROA: FREQ | −0.3866; −2.09; 0.036 | 0.221; 2.94 |
| Future ROA: DISCIND | −0.0268; −0.17; 0.866 | 0.228; 4.94 |

All Table 4 columns have N=943. Current adjusted R-squared/F-statistic pairs are 0.255/8.50, 0.257/8.56, 0.256/8.52, and 0.256/8.54 for future CFO; and 0.333/11.93, 0.333/11.93, 0.336/12.08, and 0.333/11.93 for future ROA. The corresponding paper pairs are 0.4930/53.87, 0.4951/54.30, 0.4928/53.81, 0.4943/54.13 and 0.4799/51.16, 0.4836/51.91, 0.4796/51.10, 0.4822/51.63. The three named sensitivities (p. 370 factor definition, p. 373 CEO-wealth/AUDEXP wording, and missing-XRD/LIFR zero proxy) keep N=943. Across these columns, the CFO ABACC estimate ranges from 0.397 to 0.853, FREQ remains negative (−0.260 to −0.510), and DISCIND remains positive (0.275 to 0.340). In the ROA panel, only FREQ is consistently negative and its two-sided significance varies by definition; ABACC, SMOOTH, and DISCIND are not significant at 5% in any reported variant.

## Table 5 and timing

Governance scores and quintiles are formed on the full 943-row Table 3 sample before return-link screening. The end-window return link contains 893 firm-years and the early look-ahead link 899. Four 36-month cohorts produce 144 stacked cohort-month observations but at most 72 distinct calendar months. The main table therefore reports the stacked 144-row fit, an unweighted calendar-month fit with N=72, and a frequency-weighted fit on 72 months with weights totaling 144. The early timing is explicitly a look-ahead sensitivity. This distinction reconciles the table's printed N=144 with its note that overlapping portfolio returns are averaged by calendar month; they are different estimands and are both shown.

The current stacked estimates (monthly decimal hedge-return alpha; conventional two-sided inference) are:

| Sort | Alpha; t; p | N; adjusted R²; F | Paper t in prose |
| --- | ---: | ---: | ---: |
| ABACC | 0.0160049; 4.21; <0.001 | 144; 0.596; 53.85 | −0.49 |
| SMOOTH | −0.0114547; −3.32; 0.001 | 144; 0.356; 20.77 | 1.46 |
| FREQ | −0.0091816; −2.73; 0.007 | 144; 0.155; 7.55 | 0.31 |
| DISCIND | −0.0008917; −0.28; 0.782 | 144; 0.052; 2.95 | 0.91 |

The paper reports adjusted R-squared/F pairs of 0.1689/8.27, 0.2434/12.50, 0.0787/4.05, and 0.2452/12.61, respectively (Table 5, printed p. 383). The p. 382 prose says none of the four intercepts is significant. The printed intercept row is internally ambiguous: it places both 0.003 and −0.002 in the first column and has conflicting parenthetical entries in the last column. Accordingly, the prose t-statistics are shown as the benchmark, and no uncertain printed alpha is assigned to a column. Current stacked estimates and model fit differ substantially from that benchmark.

Unweighted calendar-month alphas are 0.0159565 (p=0.001), −0.0099127 (p=0.023), −0.0093500 (p=0.025), and 0.0005224 (p=0.900). Frequency-weighted calendar-month estimates are 0.0160049 (p<0.001), −0.0114547 (p<0.001), −0.0091816 (p=0.001), and −0.0008917 (p=0.742). Early look-ahead estimates are 0.0064264 (p=0.100), 0.0020845 (p=0.484), 0.0001359 (p=0.964), and 0.0019377 (p=0.497). The factor data are fractions; multiplying the four factor regressors by 100 expresses their slopes per percentage point while portfolio returns and alpha remain decimal. UMD is a momentum proxy; the local factor file does not establish the paper's exact past-winner-minus-loser m−7 through m−1 construction (printed p. 384).

## Repairs and checks

The fit metadata now declares CRSP MSF for the Table 3 and Table 4 inputs because the construction uses its SHROUT denominator for institutional ownership. Table 3/Table 4 exports suppress intercept rows as the source notes require. Table 5 labels its intercept as FUTARET5-1 and its market factor as MKTRET minus RF. Each Table 5 specification now exports descriptives from its actual stacked, calendar-mean, frequency-weighted, and early estimation samples; their counts are 144, 72, 144 effective, and 144, respectively. These additions preserve the fitted estimates.

The clean-copy replay instructions create the directories required by the native handoff, document the direct SAS-to-Stata transfer, and give the installed and clean-copy `ACCTREPL_ADO` locations. The Stata notebook points to the `reg.dta` files created by that handoff. All submitted regression outputs include N and applicable fit statistics in Markdown, RTF, CSV, and TeX. The CSV separator/row-width, cross-format consistency, labels, significance stars, source-text, native SAS-log, and TeX page checks passed. The RTF tables remain within the 6.2-inch check; the compiled TeX tables produced no A4 width warnings. The final result validation reports all 12 assigned scopes executed and none blocked.
