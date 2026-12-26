# Independent review: Li (2010), Table 4 Panel A

## Source rules and corrections

I checked Li (2010), PDF pp. 8–10 and 15–16 (journal pp. 614–616 and 621–622), the assigned paper record and the cited Hail–Leuz 2006 article and Appendix, including its p. 44 inflation treatment ([DOI](https://doi.org/10.1111/j.1475-679X.2006.00209.x)). Li defines `INFLA` as the median of next year's monthly inflation rates and uses it as a regression control. Li does not direct that this regression control be replaced when inflation is negative. The Hail–Leuz appendix separately replaces negative expected inflation with the country's full-sample median monthly inflation rate in the terminal valuation input. The build therefore retains signed `infl_med` for Li's regression control, creates a separate terminal input with a negative-only fallback for the CT and OJ equations, and leaves GLS and PEG validity independent of CPI. The fallback explicitly guards missing values before comparing the sign because SAS orders missing numeric values below zero. Exactly zero is not replaced. It remains in the signed control and fails the positive CT/OJ terminal-input screen.

The predecessor had collapsed the signed Li control and the Hail–Leuz terminal fallback into one positive CPI field and also required CPI for GLS and PEG. I corrected those defects in `build.sas`. The build now retains raw signed inflation and a negative-only `infl_terminal`, with separate signed-terminal CT/OJ and four-model fields. The 12-month CPI windows use all 12 consecutive monthly changes for each fiscal year. Across 216 country-year windows, 7 are negative, 3 are exactly zero and 206 are positive. Each of 18 country medians uses 144 monthly observations and is positive. The 3 zero windows do not occur in the primary all-four sample. The signed-terminal sensitivity excludes 31 negative-CPI firm-years from the primary sample; no negative value is overwritten in Li's control. A separate regression sensitivity uses the terminal series as the control while keeping primary COC fixed.

Li's page 10 specifies valuation data seven months after fiscal year-end, positive earnings forecasts, and use of long-term growth forecasts when EPS3–EPS5 are missing. The code validates annual FPI=1–5 forecast period ends against actual fiscal-end month plus 12–60 months. It selects FPI=0 separately as an LTG item with missing FPEDATS, tied to the same security, shared STATPERS and local reporting currency. Only positive LTG fills a missing EPS3–EPS5; missing or nonpositive LTG and nonpositive EPS remain flagged and are not imputed. The accepted I/B/E/S summary has no usable price field, so the code documents and uses the matched local Compustat Global close for the same month+7 valuation month, with the split adjustment aligned to the per-share forecasts and book value.

The ADR sensitivity follows positive issuer-date evidence. It enumerates North American sister issues under the same GVKEY in the valuation month, joins each issue's date-valid CUSIP to the date-valid CRSP name interval, and requires ADR share class 30–39 and exchange code 1, 2 or 3. It does not turn absence of this evidence into a negative PP, OTC or EXCH classification. PP, OTC and EXCH remain omitted from the primary model because no named local history establishes complete negative status. The 34 company-report corrections described by Li are undisclosed and are not claimed to be recovered.

## Native result reconciliation

Li reports an interaction of −0.0063 with two-tailed p=0.022 in Table 4 Panel A. The native baseline fit instead gives 0.0007019 (SE 0.0018662, t=0.38, p=0.714), N=1,108, R-squared 0.3077 and adjusted R-squared 0.2865. It does not reproduce the reported reduction. The focal p-value is the clustered coefficient test, not the model's omnibus F test (F(7,11)=9.46, p=0.0007). The baseline has 230 firm clusters and 12 fiscal-year clusters, with residual df 11.

The following are the full-precision focal interaction estimates and two-sided clustered p-values read from their native Stata model logs. The corresponding exported tables display coefficient and p-value to three decimals.

| Specification | N | Interaction | SE | p |
| --- | ---: | ---: | ---: | ---: |
| Primary DI rule | 1,108 | 0.0007019 | 0.0018662 | 0.714 |
| DI/DA/DT treatment | 1,108 | 0.0006622 | 0.0017466 | 0.712 |
| Exclude observed Worldscope conflicts | 989 | 0.0019085 | 0.0026588 | 0.488 |
| Simple 12×monthly-median CPI control | 1,108 | 0.0006987 | 0.0018673 | 0.715 |
| Compounded 12-month CPI-change control | 1,108 | 0.0015304 | 0.0019613 | 0.452 |
| Country-year winsorization | 1,108 | 0.0001520 | 0.0017090 | 0.931 |
| Positive dated EXCH evidence subset | 169 | 0.0010183 | 0.0069490 | 0.887 |
| Primary COC on positive observed CPI | 1,077 | −0.0008083 | 0.0017086 | 0.645 |
| Signed-terminal CPI COC on same observations | 1,077 | −0.0008083 | 0.0017086 | 0.645 |
| Terminal-fallback CPI control with primary COC | 1,108 | 0.0004307 | 0.0016834 | 0.803 |

The first two CPI outcome columns use identical membership: the primary terminal input equals observed CPI when it is positive, so the signed-terminal model equals the primary COC on those observations. The full-sample primary model retains negative CPI windows through the terminal-only Hail–Leuz fallback. Its signed Li control remains negative where observed. The fallback-control specification changes only the regression control and is not substituted for Li's signed-control primary result.

The positive dated EXCH subset contains 169 firm-years across 36 firms and 12 countries. It has nine occupied fiscal-year clusters (FY1998 has no positive match) and residual df 8. Stata reports a non-positive-semidefinite VCV adjustment and no omnibus F statistic for this sparse subset. Its coefficient estimate is computable, but the clustered inference is weak and it is only a selected positive-evidence sensitivity, not a complete EXCH classification.

## Coverage and qualifications

The final primary estimation sample is 1,108 firm-years from 230 firms and 16 countries, compared with Li's 6,456 observations, 1,084 firms and 18 countries. All primary rows have the documented month+7 valuation month, local currency alignment and the eligible forecast bundle. FPI1–5 dates follow the fiscal horizon checks; FPI0 LTG is supported separately with missing FPEDATS. The output records actual valuation dates, forecast snapshot dates, forecast period ends, raw CPI, fallback CPI and the signed sensitivity fields.

The model is best effort. I/B/E/S price data are replaced with a documented local Compustat Global price. Current-vintage I/B/E/S, Worldscope, standards and CPI sources do not recover the author's historical extracts or undisclosed standards edits. Forecast identifier matching and local return-link coverage reduce observed support. Historical PP and OTC status and complete negative EXCH status remain unavailable. The paper's additional exemption screens for certain U.S.-GAAP dual listings, debt-only issuers and non-EU EU listings are not fully verified with these sources. The positive exchange subset has weak year-cluster inference as noted above. These coverage gaps explain why the result is a best-effort estimate and not a matched replication of Li's original N.

## Audit trail

The native SAS log and listing support the construction counts and CPI checks. The original Stata logs document the baseline, variants, descriptive statistics and common-coverage fits. Those native files remain private. The portable receipt in `runtime/latest.json` records the log fingerprints. Inspect the estimates in `tables/table4_panel_a.md`, `tables/variants_panel_a.md` and `tables/cpi_sensitivity.md`. The baseline table, variant panel, CPI sensitivity and descriptives were inspected in Markdown, RTF, CSV and TeX. The final CSV notes and labels contain no delimiter-breaking commas; row widths match their table columns.
