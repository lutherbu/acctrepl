# Design: UAF and restatements, fraud restatements and SEC comment letters (Table 4, columns 2, 4, 6)

Written before any estimate of this build existed. Pages are physical PDF pages. "Convention" marks a choice the paper does not state.

## Targets
Conditional logit on matched pairs, Equation (3), pp.21-22; Table 4 columns 2, 4 and 6, pp.23-24. Outcomes: restatement from an irregularity, fraud restatement, SEC comment letter. Regressors: UAF, AQ, SMOOTH, sCFO, dREC, dINV, dCSALES, dNIBE, dEMP, BTM. Supporting models: audit fee model, Equation (1), pp.10-11; accrual quality model, Equation (2), p.13. No sample years are stated for the tests: all fiscal years 2000-2010 (audit fee data, p.12).

Inference: Stata `clogit, group(pair)` with its default standard errors (convention). Exported p-values are two-sided. The paper's note to Table 4 uses one-tailed tests where a sign is predicted (UAF, AQ, SMOOTH); reading its stars that way is our interpretation.

## Panel and links
- COMP.FUNDA INDL/C/D/STD, USD only (convention), one row per GVKEY and fiscal year (later DATADATE). A lag or lead counts only if its DATADATE is within 31 days of the anniversary (convention).
- CIK to GVKEY: WCIKLINK_GVKEY interval containing DATADATE; when a CIK-date has several GVKEYs the one whose Compustat header CIK matches is kept, otherwise dropped (convention). Linked firm-years need positive assets. As coded, only a blank end date counts as open: link rows ending in the special missing value .E are not used. Treating them as open would add 306 GVKEY-fiscal years in 2000-2010 (of about 90,000) and many second, non-header CIKs; left unchanged and referred to the coordinator.
- Two-digit industry from SICH, else COMPANY SIC (convention).
- A firm-year covers (DATADATE - 1 year, DATADATE].

## Events
- Irregularity (pp.20-21): HLM rows with Irregularity=1 merged by CIK to FEED39. A restatement counts if the fiscal year-end of the last misstated period is before the GAO date: the year of the period end defined below (derived from the firm's fiscal year-end month when no linked row exists). No time limit. The fiscal year of the period end is the linked year with DATADATE within 15 days of RES_END (nearest), else the linked year containing RES_END, else the derived month-end under the same 15-day rule. A fiscal year is an event only if the restated period overlaps it by more than 15 days; with no begin date, only the year of the period end. No end date or end before begin: excluded.
- Fraud (p.21): every FEED39 restatement with RES_FRAUD=1, same overlap rule.
- Comment letter (p.21): FEED26 conversations with at least one FEED25 UPLOAD; cited 10-K, 10-K/A, 10-K405, 10-KT, 10-KT/A, 10-Q, 10-Q/A, 10-QT. 10-K family: fiscal year from the period of report (SEC_ITEM_SCORES RDATE, all distinct periods per CIK-form-date; linked DATADATE within 15 days, nearest). The filing-date rule (latest year-end before filing, within 455 days) applies only when no period is found; a known period matching no firm-year is not assigned. 10-Q family: the year containing the filing date. All form and mapping rules are conventions.
- Outcome 0 otherwise.

## Audit fee model (UAF)
- FEED03 positive USD fees, fiscal years 2000-2010, with an auditor key; several rows for one company and year-end: earliest FILE_DATE, then larger fee (convention). Matched to the linked Compustat year within 31 days (nearest, unique). One row per GVKEY and fiscal year.
- Size deciles by total assets within Audit Analytics fiscal year among all linked clients, before other screens.
- LOSS: any observed IB of t, t-1, t-2 negative; current IB required (p.11; p.12 footnote 11).
- BIG4: Big 4 firm or Arthur Andersen (Big 5, p.10).
- BTM: CEQ / (PRCC_F x CSHO) (convention for "market value").
- MERGER, IPO, SEO, ISSUANCE: 0 when no SDC match ("zero otherwise", p.11). FGN 0 with no foreign segment sales, BUS SEG 1 with no business segment row (conventions). Segment rows with SRCDATE=DATADATE.
- CLIENT, audit opinion, litigation SIC ranges and SDC security, market and completion filters follow the archived audit-fee build (conventions).
- SDC issuer link for MERGER, IPO, SEO and ISSUANCE: a deal dated in the fiscal year counts when the six-digit issuer number is linked to the firm at any time overlapping that year; no link on the deal date is required (decided after the first attempt's estimates existed; see "Changes after attempt 1").
- Complete cases; pooled 1st/99th percentile winsorizing of continuous variables; OLS by fiscal year and size decile with two-digit SIC effects (PROC GLM); UAF is the residual. A cell without residual degrees of freedom gives no UAF.

## Accrual quality
ACC = (dACT - dCHE - dLCT + dDLC)/average AT; CFO = OANCF at t-1, t, t+1 over year-t average AT; dREV = dSALE and PPE = PPEGT over average AT (convention: Francis et al. 2005). All Compustat firms, residual years 1996-2010, pooled 1/99 winsorizing, OLS by two-digit SIC and fiscal year with at least 20 observations. AQ = standard deviation of residuals t-4..t, all five required (p.12, p.15).

## Other variables (pp.17, 24)
- SMOOTH = sd(IB/AT[t-1]) / sd(OANCF/AT[t-1]) over t-4..t; sCFO = sd(OANCF/AT[t-1]) (deflator is a convention).
- dREC = RECT/AT[t-1] minus its prior-year value; dINV likewise.
- dCSALES = percentage change in SALE - (RECT - RECT[t-1]); positive prior cash sales. The text's "sales minus dREC" mixes a ratio with dollars, so the dollar change is used.
- dNIBE = (IB - IB[t-1])/AT[t-1]; dEMP = percentage change in EMP minus percentage change in AT.
- BTM = CEQ / (PRCC_F x CSHO).

## UAF timing (p.21)
Restatement and fraud events use UAF of t-1 when the announcement (GAO date; FEED39 FILE_DATE for fraud; earliest if several) is before the audit opinion signature date of year t (earliest FEED34 signature on or after the year-end, year-end within 7 days; else FEED03 FILE_DATE, convention). Their controls use current UAF. All comment letter observations, events and controls, use UAF of t-1.

## Matching (p.22)
Per outcome: events with all Equation (3) variables; controls with all variables, same fiscal year and two-digit SIC, outcome 0 in that year, nearest total assets. Conventions: without replacement, no caliper, events processed by fiscal year, SIC, assets, GVKEY, ties by GVKEY, events without a candidate dropped. Ten regressors winsorized at 1/99 within each matched sample (p.24; convention on the population).

## Sensitivities (diagnostics, separate cells and tables)
(a) irregularity rule with the period-end date; (b) FEED39 FILE_DATE within 365 days of the GAO date; (c) controls take the UAF timing of their event; (d) controls exclude every firm that ever has the outcome (footnote 14 reading, p.22); (e) MKVALT as market value in both models.

Untested choices: missing-value treatments of the archived build; dropping duplicate fee company-years; other comment letter mappings and forms; literal cash-sales formula; current-asset SMOOTH deflator; matching with replacement; unwinsorized accrual inputs.

## Files and replay
`build.sas` reads the licensed libraries under `ACCTREPL_SAS_ROOT` and the HLM file named by `ACCTREPL_INPUT_18`, and writes `data/matched.sas7bdat` and `data/attrition/events.sas7bdat`. The runner converts them to `reg.dta` files; `stata.ipynb` estimates and exports to `tables/`. In a fresh copy create `data/`, `data/attrition/` and `tables/`, then run the runner's `run` command.

## Known limits
Current data vintages; litigation SIC list, SDC and tenure rules are not checked against the authors' code. Comment-letter firm-years in the current vintage far exceed what the paper's matched sample implies; no definition was changed for this.

## Changes after the first run
1. Event years with 52/53-week fiscal calendars (change made after the first full SAS run). Restated periods can start or end a few days off a month-end while DATADATE is a month-end, so the exact-overlap test marked an adjacent year from a few days of overlap, and could date the last misstated year one year late. Replaced by the 15-day rule above for the irregularity, 365-day, period-end and fraud event sets (p.21: a period during fiscal year t). The first run had executed the SAS build only; no estimation cell had run and no estimate existed, so none was used for this decision. The 10-Q comment letter mapping is unaffected: it places a filing date, which is not a period boundary, and 10-Q filings are normally weeks away from a year-end.

Event firm-years 2000-2010 before data screens, first run (exact overlap) to current run (15-day rule): irregularity 800 to 800 (composition shifts between adjacent years), 365-day 732 to 733, period-end 1,030 to 1,025, fraud 466 to 465, comment letter 16,792 unchanged.

## Observed limitations of the build
- Comment letter matching: controls are exhausted in later years (882 events with all variables have no control) and many matched pairs are far apart in total assets.
- 136 comment letter firm-years are left out because the filing's known period of report matches no firm-year.

## Changes after attempt 1 (made by the reviewer, on the coordinator's decision)
**Timing: this change was decided AFTER attempt 1's estimates existed and were known to the coordinator.**

Defect: the inherited rule counted an SDC deal only if the issuer link was active on the deal date. Page 11 defines IPO as an indicator for the year of the initial public offering.

Evidence, from dates only (no estimate used):
- Among firms with a Compustat IPODATE in 2000-2010, the first validated CIK-CUSIP link starts after IPODATE for 96% of 1,893 firms (median 135 days); the first CRSP link does so for 13% of 2,207 firms.
- Among linked fee firm-years whose fiscal year contains IPODATE (1,603), the dated rule flags 8.6% and the repaired rule 66.9%.
- IPO firm-years: 166 before, 1,285 after. Flagged years that IPODATE contradicts (IPODATE present but outside the year): 8 before, 30 after. Flagged years with no IPODATE: 20 before, 182 after.

The same rule is applied to all four SDC indicators. Firm-years flagged, before to after: MERGER 17,127 to 17,871; IPO 166 to 1,285; SEO 3,148 to 3,222; ISSUANCE 2,456 to 2,491. No other definition changed. Attempt 1's estimates are kept and reported next to the repaired ones in review.md.

