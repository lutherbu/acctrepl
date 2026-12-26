# Design and implementation

## Article and target

The target is Gul, Fung, and Jaggi, “Earnings quality: Some evidence on the role of auditor tenure and auditors’ industry expertise,” *Journal of Accounting and Economics* 47 (2009), 265–287, DOI 10.1016/j.jacceco.2009.03.001. The assigned original PDF is `papers/pdf/W2060315039.pdf`. Equation (1) is on physical PDF p. 5, the sample definition is p. 4, variable definitions and winsorization are pp. 5–6, Table 1 is p. 7, and Table 2 is p. 8. The primary target is the three Table 2 truncated regressions: All (published N 32,777), non-specialists (24,433), and specialists (8,344).

## Inputs, grain, and history

`COMP.FUNDA` is the annual input. The build keeps standard INDL/C/STD/D rows with FIC=USA for 1950–2005 and checks the GVKEY/FYEAR grain before temporal joins. The final observation key is GVKEY/FYEAR. The 1950–2005 history supports auditor tenure and age; the regression period remains 1993–2004. A separate age-history scan uses the same Compustat format, consolidation, and population restrictions without FIC=USA, so the first observed year is not reset by the U.S.-firm filter. No missing fiscal years are bridged.

Two duplicate GVKEY/FYEAR keys appeared in the broad input spine. The build now reports aggregate multiplicity and transition-date diagnostics, then applies a pre-panel rule: retain the sole AU 1–8 row if exactly one such row exists within a duplicate key; otherwise drop the entire ambiguous key from the analytical spine. Single-row keys are unchanged. The age history remains separate and uses the minimum observed fiscal year, so duplicate rows do not change first appearance.

The audited Compustat field mapping is IBC (item 123), IB (item 18), OANCF (item 308), PPENT (item 8), SALE, AT, SICH, AU, CSHO, PRCC_F, and CURCD. These mappings follow Equation (1), the 2004 S&P Research Insight North America Data Guide (A123, A18, A308, A8, A12, A6, A25), and the named accepted Compustat fields. CSHO is period-end common shares in millions; PRCC_F is the fiscal-year-end price. Their product is USD millions when CURCD is USD. MKVALT is used only for a same-period overlap check, never as a silent replacement.

`AUDIT.FEED08_AUDITOR_DURING` and `AUDIT.FEED01_AUDITORS` corroborate auditor identities only and do not replace missing COMP.AU values. Big N is COMP.AU 1–8. The family map applies after effective dates: AU 2/4 from 1 October 1989, AU 5/8 from 4 December 1989, and AU 3/7 from 1 July 1998. A spell continues only through consecutive firm fiscal years. The first post-merger year explicitly includes same-code and cross-code continuity; a pre-effective-date switch does not receive merger continuity. Missing and pooled AU values remain unclassified. Raw-code tenure is a sensitivity.

The accepted FF48 `Siccodes48.zip` member maps four-digit current SICH. The build checks 598 interval rows, 48 groups, and 5,054 unique SIC codes, and fails if expanded SIC rows duplicate or conflict. It does not assign an unlisted SIC to group 48. The source has no year/vintage field. FF48 is used for industry sales growth and Table 2 industry effects; specialist rankings and accrual-support partitions use two-digit SICH.

## Equation (1): support model and ABSTDA

For fiscal year t, the support model is estimated by current SIC2 and year on the reviewed domestic Compustat spine. Accruals are `(IBC_t - OANCF_t) / ((AT_t + AT_t-1)/2)`. The model includes OANCF/average assets at t, t−1, and t+1, change in sales over current average assets, PPENT over current average assets, prior-year IB over prior-year average assets, the t versus t−1 CFO change, its negative indicator, and their interaction. A SIC2/year group needs at least 20 complete rows. The t−2 record supplies prior-period average assets and the t+1 record supplies lead CFO. The full support fit requires USD at t−2, t−1, t, and t+1. FF48 industry-sales sums require USD only at t and t−1, their two sales periods.

All primary CFO levels use the current-period average-assets denominator. Thus `CFO_t - CFO_t-1` is exactly linearly dependent on the CFO levels. The full column set is retained. A second regression removes only the redundant CFO_t−1 level, preserving the negative indicator and interaction, and compares row residuals. Paired support fits provide sensitivities for lagged NI rather than IB in ROA, own-period average-assets scaling, and a forward t+1 versus t CFO change. These are not selected by agreement with the published coefficient.

ABSTDA is the absolute Equation (1) residual times 100, in percentage points; the Equation (2) CFO control remains a fraction. The baseline likelihood uses positive ABSTDA and a Gaussian distribution truncated below at zero. The article describes winsorization at three standard deviations but does not specify the reference population or the sequencing of Size and its powers. The primary specification forms Size and its powers first, then caps each continuous term at the joint All positive-response population mean ±3 SD. Separate pre-power Size capping and raw-polynomial sensitivities report the scale choice. For numerical conditioning, regression inputs are Size²/100 and Size³/100000. These are linear rescalings: the fitted column space, log likelihood, and Tenure estimate are unchanged; the displayed square/cube coefficients use the stated scaled units.

## Equation (2), specialization, and screens

Size is PRCC_F × CSHO in USD millions divided by 10,000, expressed in USD 10 billion, plus its square and cube. Firm Grow is current SALE/prior SALE when prior SALE is positive. CFO is current OANCF/current average assets. FF48 IndGrow is total current sales divided by total prior sales in the same year and FF48 industry, using USD firms at both years. Table 2 includes FF48 and fiscal-year effects and no firm effects.

Specialist status is assigned to every Big N family tied for the highest share of positive USD AT among all standard domestic Compustat clients in its current SIC2/year, before model or M&A screens. This follows the paper's asset-share definition. A separate sensitivity ranks only baseline eligible firms. Descriptives are generated from the exact Table 2 `e(sample)` flags; Stata asserts that All, non-specialist, and specialist memberships are disjoint and exhaustive.

The main M&A exclusion uses completed non-repurchase SDC events in the reviewed forms (Merger, Acquisition, Acq. Maj. Int., Acq. Rem. Int., Acq. of Assets), with DATEEFF in the trailing twelve months. Acquirer ACUSIP and target MASTER_CUSIP are reduced to six characters, matched to historical CRSP.DSENAMES NCUSIP at DATEEFF, and then to date-valid CCM LC/LU, P/C links. Party counts with missing CUSIP, no GVKEY, or multiple GVKEYs are preserved in the SAS listing; ambiguous parties are not assigned. The article does not state this exact link/date rule. Same-fiscal-year timing and keeping M&A firms with an indicator are separate sensitivities. Unmatched SDC parties cannot establish a no-event firm-year, so the exclusion is limited to resolved parties.

## Additional design qualifications

The accepted M&A input and primary construction use the cataloged effective date `DATEEFF`. The source catalog separately identifies announcement date `DATEANN`; an announcement-date match is outside the declared M&A input fields for this handoff and is not used here. The paper does not specify which event date or exact party-link rule to use. The retained same-fiscal-year M&A and included-event specifications test the window and exclusion choices, but not announcement-date timing.

The first-stage accrual model uses the broad standard U.S. Compustat population before the Big N analysis screen. This follows the paper’s p.4 description of an initial sample with sufficient Compustat data, followed by a Big 6/5/4 restriction. An independent matched-population diagnostic indicates that a Big N-only peer pool would materially reduce pre-cap absolute residual magnitudes and lose some model rows; it is not one of the three delivered regression fits. The broad-pool choice is retained as the source-based primary construction.

The Compustat market-equity product agrees closely with `MKVALT` over its observed overlap. A separate dated security check found a high-tail Compustat price/shares value without an active date-valid common-share link at fiscal close. Since the paper defines market equity from its Compustat annual source and supplies no CRSP common-share screen, the main measure is retained. This remains a qualification because a high-tail value can affect the mean-plus-three-standard-deviation caps. The polynomial table reports the direct-term cap, cap-Size-first, and raw-polynomial choices; it does not isolate this dated-link case.

## Estimates and variants

Each `stata.ipynb` cell is self-contained and reads the runner-converted `data/main/reg.dta`. The target likelihood is a Gaussian truncated at zero. The native `truncreg, ll(0)` fits returned numerical discontinuity errors on this sample. Exploratory IRLS and unrestricted Gamma GLM versions were unsuccessful or allowed negative fitted means, so neither is used for the source’s left-truncated Gaussian target. On a controlled synthetic sample, native `truncreg, ll(0)` and the direct likelihood agreed, supporting the algebraic implementation. The executable baseline therefore uses Stata `mlexp` for the algebraically identical conditional log density, `lnnormalden((y-xb)/sigma) - log(sigma) - lnnormal(xb/sigma)`, with `sigma=exp(lnsigma)`. `lnnormal()` evaluates the log CDF stably in the far left tail. Analytic observation-level derivatives are supplied for the location linear combination and log sigma; the initial log sigma is 3. All `mlexp` fits use `tolerance(1e-9)`, `ltolerance(1e-12)`, `nrtolerance(1e-9)`, and `iterate(125)` with the same BFGS/Newton technique sequence; On the identical specialist sample, the primary and common-support IB-residual fits both converge to −128.5962 (SE about 79.25, p=.105). The earlier −128.640 (p=.093) common-support result under looser stopping tolerance was a solver stopping artifact: 190 of 33,664 accrual residuals differ between these support constructions, by at most 0.00246 percentage points. The final comparison has no p-value crossing. The regression design, support, truncation point, and default ML covariance remain unchanged. The cells assert `e(converged)==1`, report exact positive-response N and log likelihood, and include the log-sigma parameter only as an ancillary likelihood parameter. No intercept-only likelihood-ratio statistic is reported because the intercept-only truncated-normal likelihood has no finite maximum on these outcome distributions. The article’s pseudo-R² values have no identified formula and are not reverse-engineered. A firm-clustered covariance table is secondary.

Separate four-format tables cover Table 1 descriptives; Size-polynomial winsorization sequencing; IB versus NI prior ROA on paired common support; current-anchor versus own-period CFO scaling on paired common support; prior versus forward CFO-change interval on paired common support; raw-code tenure; eligible-only specialist ranking; SIC2 Industry Growth and effects (the footnote alternative); and M&A firms retained with trailing-year or fiscal-year indicators. Each paired outcome fit asserts equal `e(sample)` membership.

The notebook uses `esttab`, `estpost`, and `estadd` plus Stata 18 native summary and estimation commands. All table formats are regenerated by Stata; no exported table is edited by hand.

## Execution results and comparison

The native SAS build produced 73,875 unique GVKEY/FYEAR rows for 1993–2004 from 11,285 firms. The broad Big N history check covers 73,875 firm-years, with total tenure 581,372, maximum tenure 31, and 9,626 first-tenure years. For Equation (1), the full support fit has 66,404 observations in 565 SIC2-year groups (20–902 observations per group). The full-column and reduced-column residuals agree to a maximum absolute difference of 1.69e−10, with none above 1e−8.

Of 73,875 Big N candidates, 73,729 have current-year USD reporting and 62,286 meet the stable-USD history requirement for t−2 through t+1. The accrual and Table 2 controls are complete for 48,006 rows before the M&A exclusion. The trailing-window exclusion removes 14,342 complete rows, leaving 33,664 positive-ABSTDA observations: 25,529 non-specialists and 8,135 specialists. There are no zero-ABSTDA observations in this eligible sample. The final panel has 73,875 unique firm-years and no repeated regression key. For the 14-year SDC link frame, 52,366 acquirer parties and 3,527 target parties resolve to one GVKEY; 56 acquirer and 2 target parties are ambiguous, and the remaining role parties have no dated link. Only resolved parties are used to mark M&A firm-years. Keeping complete M&A observations with an indicator yields 48,006 rows (36,123 non-specialists and 11,883 specialists).

All three primary conditional Gaussian fits converged in native Stata, with the stable log-CDF and analytic score. The Table 2 estimates are:

| Sample | N | Tenure coefficient (SE) | z | Log likelihood | Published Tenure, t |
| --- | ---: | ---: | ---: | ---: | ---: |
| All | 33,664 | −49.786 (8.425) | −5.91 | −109,873.526 | −0.299, −5.9 |
| Non-specialists | 25,529 | −41.775 (7.568) | −5.52 | −83,747.856 | −0.382, −6.2 |
| Specialists | 8,135 | −128.596 (79.248) | −1.62 | −26,039.195 | −0.140, −1.6 |

The sign and significance pattern for Tenure track the article, but coefficient magnitudes differ substantially. Table 1 also differs: mean ABSTDA is 12.423% for non-specialists and 11.858% for specialists (SD 19.345 and 18.704), versus published means 4.0% and 3.6% (SD 4.477 and 4.046). Mean Size is 0.083 and 0.158 (in USD 10 billion), versus 0.180 and 0.301. These discrepancies are retained as results. The article itself cautions that large discretionary-accrual magnitudes can reflect accrual-model specification (Table 1 note 18). No rows were removed to match the reported moments. The article does not identify its pseudo-R² formula, and no pseudo-R² or intercept-only likelihood ratio is supplied.

The Size-order, ROA-numerator, CFO-scaling, and CFO-interval comparisons assert equal `e(sample)` membership within each paired specification. The own-year CFO-scaling comparison uses 33,663 common observations (25,528 non-specialists and 8,135 specialists), one fewer than the primary fit. Tighter common solver settings leave the baseline/IB-common specialist result at −128.596 (SE 79.248, p=.105); the separate lagged-NI numerator fit remains −127.068 (SE 81.337, p=.118). The Tenure estimates across the other exported variants are summarized below; paired entries show first specification / alternative specification.

| Variant | All | Non-specialists | Specialists |
| --- | ---: | ---: | ---: |
| Size powers: direct cap | −49.786 | −41.775 | −128.596 |
| Size capped before powers | −44.459 | −36.582 | −118.125 |
| Raw Size polynomial | −51.923 | −42.468 | −126.051 |
| CFO scaling: current anchor / own-year assets | −49.325 / −51.373 | −41.394 / −45.220 | −125.988 / −94.542 |
| CFO change: prior / forward interval | −49.786 / −51.561 | −41.775 / −46.017 | −128.596 / −80.714 |
| Raw auditor-code tenure | −47.277 | −36.600 | −158.615 |
| Specialist ranking among eligible firms | −49.786 | −39.666 | −114.595 |
| SIC2 Industry Growth and effects | −44.193 | −37.168 | −100.581 |
| M&A retained, trailing-year indicator | −47.779 | −41.076 | −99.426 |
| M&A retained, fiscal-year indicator | −47.789 | −41.078 | −99.572 |

The eligible-only specialist ranking uses N=33,664/25,179/8,485; the two M&A-indicator fits use N=48,006/36,123/11,883; other rows use the primary N unless the own-year CFO comparison uses 33,663/25,528/8,135. Tables contain the per-fit p-values and likelihoods. Firm-clustered covariance uses 7,583/6,554/2,829 clusters and Tenure SEs 9.688/8.841/76.177 (specialist p=.091). These variants describe sensitivity to the stated assumptions and do not determine the primary specification.
