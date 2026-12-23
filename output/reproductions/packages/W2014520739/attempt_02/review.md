# Independent original-period review

## Scope and source checks

I reviewed the assigned Eq. (1)/Table 2 and Eq. (2)/Table 3 fits against the original paper and the current SAS and Stata evidence. Table 2 is on PDF p. 18 and Table 3 on PDF p. 20; the event-window sample is described on PDF p. 10. Appendix A on PDF p. 29 defines Eqs. (5) and (6) and the information-risk portfolios. The work item, prepared input IDs, expected scopes, model IDs, result-set IDs and frozen implementation skill match these targets.

The GAO parse retained 919 unique ticker-date events from 7 January 1997 through 25 June 2002, with the reported six year counts. The dated CRSP link found 780 unique `TICKER` matches and 11 unique `TSYMBOL` fallbacks; four events remain ambiguous and 124 are unmatched. The date-valid link is deliberately conservative: ambiguous securities are not collapsed to a PERMCO or assigned a return by guess. Of 683 linked events in 1997–2001, 306 have all 36 pre-event and 37 event/post monthly returns. These form 278 firms, including 25 with repeated eligible events and at most three eligible events per firm. This is 24 fewer return-eligible events and 21 fewer firms than the paper's 330 events and 299-firm final sample. The public GAO vintage and local linkage/return availability are plausible sources of the difference; the evidence does not isolate a single cause.

The repeated-event construction implements the paper's window rule: indices −36 through −1 use months before the first event, index 0 is the first event month, and indices +1 through +36 use months after the last event. The return months between the first and last events are omitted. Thus Table 2 still has 73 observations per fitted firm, and Table 3 still has 73 relative-event-month cross-sections, but the event-month labels are not always consecutive calendar months for repeat-event firms. SAS reports 73 distinct calendar months for all 278 firms, no duplicate-month or sequence exceptions, and 20,294 complete firm-month rows. The estimation flags and Stata logs show 278 firm-level coefficient vectors and 73 cross-sectional vectors, with 36 pre-event and 37 post-event fits; month 0 is in post. Table 3 averages coefficients across relative event month, not calendar month.

## Accounting and factor construction

The build follows Appendix A's annual FF48 Eq. (5): TCA is scaled by average assets and regressed on lagged, current and lead scaled CFO, scaled change in sales, and scaled gross PP&E; each industry-year needs 20 complete firms. The indirect CFO construction follows the paper's cited Francis et al. implementation and supplies the long pre-1988 history. The 1988–2003 fits cover 62,599 firm-years in 539 industry-years. Eq. (6) uses ten consecutive annual observations for scaled CFO and sales variability and the negative-income count, log USD assets, and log operating cycle. The selected average-inventory definition uses average current/prior receivables and inventory; the ending-inventory version is a labeled diagnostic. Annual 1st/99th percentile winsorization precedes Eq. (6), and the seven-observation group threshold is an explicit best-effort choice that permits residual degrees of freedom because the paper gives no minimum for this equation. Its primary fits cover 20,239 firm-years in 359 industry-years.

Currency checks support the monetary constructions. The observed annual sample contains USD and CAD reporting currencies. For lagged accrual and sales differences and the operating-cycle ratios, the code requires a same-currency current/lag pair; it records 186 complete TCA, 192 sales-change and 186 operating-cycle rows crossing currencies rather than treating unlike amounts as comparable. The 10-year size regressor uses positive exact-date USD assets or the verified GBP-to-USD/GBP-to-CAD ratio for CAD assets; all three listed CAD candidates have translated assets. The native listing reports 7,722 unique positive dates for each FX leg and no duplicate date keys. No change to the currency screen is indicated.

Each monthly portfolio is independently ranked by the most recent supported AQ, DiscAQ or InnateAQ score over the next 12 months after the issuer's actual fiscal year-end month. The code winsorizes monthly CRSP returns before ranking, averages returns equally within each quintile, then subtracts the mean of the bottom two quintiles from the mean of the top two. All 132 months from 1994–2004 have market returns, French factors, primary and diagnostic risk factors, and all five quintiles. The CRSP value-weighted NYSE/AMEX/NASDAQ return is used for the market factor. CRSP and regression returns are decimals; the French monthly factors and RF are divided by 100. Factor loadings are unitless, while intercepts are monthly decimal returns.

Appendix A's Eq. (5) uses CFO in fiscal year t+1 to estimate residuals for year t. Consequently the fiscal-t score applied to the next 12 months includes a lead that may not have been observable when that nominal portfolio period began. The reported six-month-delay factor is a timing diagnostic, not a claim that the lead becomes observable after six months. The six-month-delay, calendar-year and ending-inventory timing variants use the same event-firm support; their Table 2 DiscIR interactions are 0.650, 0.657 and 0.740 versus 0.735 for the primary definition. Their Table 3 DiscIR changes are 0.684, 0.744 and 0.821 versus 0.815.

## Results and inference

The local output uses one unweighted mean test over firm-level slopes for Table 2 and one mean comparison over monthly cross-sectional slopes for Table 3. The coefficient estimates below are rounded as in the native CSV tables. Intercepts are shown in local decimal-return units; published intercepts are expressed in percentage points.

| Table 2 coefficient | Local mean | Published mean |
| --- | ---: | ---: |
| Intercept | 0.005 (0.5%) | 0.394% |
| Post intercept change | −0.001 (−0.1%) | −0.315% |
| Market loading | 1.090 | 1.026 |
| Post market change | −0.007 | −0.107 |
| SMB loading | 0.623 | 0.526 |
| Post SMB change | −0.073 | −0.078 |
| HML loading | 0.395 | 0.408 |
| Post HML change | 0.175 | 0.142 |
| DiscIR loading | 0.378 | 0.379 |
| Post DiscIR change | 0.735 | 0.631 |
| InnateIR loading | 0.208 | 0.284 |
| Post InnateIR change | 0.285 | 0.154 |

The focal Table 2 DiscIR change is 0.7346, t=1.8638, two-sided p=0.0634 and predicted-positive one-sided p=0.0317, compared with the published 0.631 and t=2.03. The local Table 2 export shows a two-sided 10% marker; applying the paper's directional one-sided convention gives a 5% marker. The pre-period DiscIR coefficient closely matches the published mean. The InnateIR change is positive and significant locally (0.2854, t=2.74, two-sided p=0.007), compared with 0.154 and t=1.44 in the paper.

| Table 3 coefficient | Local pre → post (difference) | Published pre → post (difference) |
| --- | ---: | ---: |
| Intercept | 0.004 → 0.004 (−0.000) | 0.295% → 0.080% (−0.215%) |
| Market loading | 1.085 → 1.001 (−0.084) | 1.077 → 0.881 (−0.196) |
| SMB loading | 0.694 → 0.473 (−0.222) | 0.571 → 0.362 (−0.209) |
| HML loading | 0.450 → 0.611 (0.162) | 0.508 → 0.593 (0.085) |
| DiscIR loading | 0.469 → 1.285 (0.815) | 0.204 → 1.157 (0.953) |
| InnateIR loading | 0.063 → 0.560 (0.497) | 0.185 → 0.454 (0.269) |

The primary Table 3 comparison is Welch's unequal-variance test; the paper does not specify variance equality. The local DiscIR difference is 0.8154, Welch t=1.9813, two-sided p=0.0515 and predicted-positive one-sided p=0.0258, compared with the published 0.953 and t=2.68. The pooled-variance diagnostic is similar (t=1.99, p=0.051). The local InnateIR difference is 0.4975 (t=4.90, two-sided p<0.001) versus the published 0.269 (t=2.21). Table 2 and Table 3 exports retain two-sided p-values as required by the template; the directional one-sided DiscIR results are separately stated here.

The descriptive exports summarize the 20,294 actual complete firm-month observations, while the separate coefficient-distribution export summarizes one fitted slope vector per firm. The shortfall in sample size, the differences in other loadings, and the difference in InnateIR estimates remain visible; no event, factor, currency, or inference choice was adjusted to improve agreement.

## Review disposition

No construction or estimator defect was found that warrants changing `build.sas`, the sample declaration, or the frozen result IDs. Attempt 2 reused the predecessor's verified SAS handoff because the construction and sample declarations were unchanged, then refreshed the four Stata cells. All four Stata cells returned successfully; `validate --with-results` passes with two executed scopes and zero blocked scopes. The narrative clarifications make the repeated-event calendar gap, sample N and intercept units explicit; they do not change the specification or estimates.
