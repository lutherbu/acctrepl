# Design: Table 2, differential timeliness by dominance of same-sign news (9 fits)

Written before any estimate existed. Pages are PDF pages of the paper (printed page = PDF page + 64).

## Scope and model
Model `dt_by_event_dominance`, result sets `table2_{a,b,c}_portfolio{1,2,3}` (p. 10). Panels A, B, C form portfolios on DOM from 10-, 5- and 1-session intervals.

EPS_q / Price_(q-1) = a0 + b0 DUM + b1 Return + b2 DUM x Return + e (Equation 1, p. 4), estimated separately in each portfolio. DUM = 1 if Return < 0 (p. 4). EPS is from continuing operations and Return is raw (p. 4, footnote 3).

## Sources (preparation input IDs)
| ID | Table | Use |
|---|---|---|
| local_comp_fundq | COMP.FUNDQ | quarterly EPS (epspxq), split factor (ajexq), currency (curcdq), quarter-end price for variant V1 (prccq) |
| local_crsp_dsf | CRSP.DSF | daily PRC and RET |
| local_crsp_dsi | CRSP.DSI | trading sessions |
| local_ccm | CRSP.CCMXPF_LINKTABLE | dated GVKEY-PERMNO link |

Current vintages are used. The paper used Compustat 2001 files (p. 5).

## Primary construction, in order
1. FUNDQ records with indfmt INDL, datafmt STD, consol C, popsrc D, datadate 1961-2001. Analysis quarters have datadate in calendar 1962-2001 (p. 5); 1961 supplies lags only. No industry, exchange, share-code or price screen.
2. One record per gvkey-datadate. A field's value is its single nonmissing value (a missing value beside a reported one is not a conflict). Keys with two different nonmissing values of epspxq, ajexq or curcdq are dropped. If only prccq differs, prccq is set missing.
3. The preceding record of the same gvkey must be exactly three calendar months earlier (pd).
4. Nonmissing epspxq; positive ajexq in both quarters; curcdq = USD.
5. CCM rows with USEDFLAG=1, LINKPRIM P or C, LINKTYPE LC or LU. Exactly one PERMNO valid at datadate, and the same PERMNO valid at pd.
6. Price = |PRC| on the last CRSP session on or before pd (at most 7 calendar days earlier), nonzero.
7. y = epspxq_q x ajexq_(q-1) / ajexq_q / Price_(q-1), which puts EPS on the preceding quarter's share basis.
8. Window = CRSP sessions after pd through datadate. A DSF record is required on every session and a valid RET (>= -1) on the last one. Other missing RET add nothing. No delisting return is added.
9. Return = product of (1+RET) over the window, minus 1. A compounded value with absolute value below 1e-6 is zero (changed after the first full run, see below).
10. Trim: within each calendar year of datadate, compute the 1st and 99th percentiles (SAS definition 5) of y and of Return on all rows with y and Return; drop rows strictly outside either pair (p. 5, footnote 4; quarterly sample 443,605 in the paper).
11. DOM(I), I = 10, 5, 1 (p. 9, Equation 3): consecutive blocks of I sessions from the first session of the window, keeping the short last block. Block return compounds its valid RET (0 if none; below 1e-6 in absolute value is zero). CUM+ compounds the positive blocks and CUM- the negative blocks. DOM = |Return| / max(|CUM+|, |CUM-|), rounded to 1e-10 and capped at 1; missing if both are zero.
12. Require DOM for all three interval lengths (the Table 2 sample of 435,077 is smaller than the 443,605 quarterly sample; pp. 5, 10).
13. Rank all remaining firm-quarters on DOM(I), pooled, into three groups separately for each I (PROC RANK, descending, ties=mean); portfolio 1 has the highest DOM (p. 9). Ties can make groups unequal.
14. OLS with intercept in each portfolio. Conventional standard errors, because the paper reports t-statistics without describing them. No fixed effects, weights, clustering or winsorizing.

## Choices the paper leaves open
| Item | Primary | Diagnostic variant |
|---|---|---|
| Price source | CRSP PRC at pd | V1: COMP.FUNDQ prccq of the preceding quarter (its own availability and trim) |
| Accumulation in DOM | compounding | V2: DOM from arithmetic sums of block returns (Ret, CUM+, CUM-); regression Return, DUM and trim unchanged |
| Short last block | kept | V3: dropped from DOM, with Ret over complete blocks; regression variables unchanged |
| Trimming groups | calendar year | V4: calendar quarter |
| Ranking | pooled | V5: within calendar quarter of datadate |
| Daily return completeness | step 8 | V6: valid RET on every session (trim recomputed on that population) |

Each variant changes one item. V1 is also compared with the primary price on the rows both samples keep. Variants are diagnostics under their own tables and never replace a baseline fit.

Other fixed choices without a variant: epspxq (basic EPS before extraordinary items and discontinued operations) for EPS from continuing operations; calendar year of datadate rather than FYEARQ; the fiscal quarter as the return window (p. 9 measures DOM over the quarter; the alternative window on p. 4 is annual).

## Changes after the first full run
1. Zero tolerance. The first run showed DOM(10) and DOM(5) above 1 in the SAS listing, which Equation 3 rules out. CRSP RET is held with about single precision (for example 0.01219512150 for 1/82), so days that offset exactly leave residues near 1e-9. About 8,000 quarters had a nonzero Return below 1e-8 in absolute value, which also set DUM = 1 for some unchanged prices and gave DOM near 1 when the block returns were residues too. Period and block returns below 1e-6 in absolute value are now zero, and DOM is capped at 1. The reviewer's independent pass counted 6,371 rows with y and Return whose negative residue had set DUM = 1. After zeroing, 4 quarters still have a ratio above 1 by more than 1e-6 (maximum 1.0000035), because zeroed blocks drop out of CUM+ and CUM-; the cap applies to them. The tolerance also zeroed 35 quarterly returns between 1e-7 and 1e-6, which were not traced to prices one by one. The first run's estimation cells had run before the fix was made; its tables are not part of this package. The change follows from the bound in Equation 3 and from DUM = 1 if Return < 0 (p. 4).

## Replay
Working directory: a fresh copy of this folder. Required variable: ACCTREPL_SAS_ROOT (research SAS library root). Create empty `data/`, `tables/` and `figures/`. Run `build.sas` in batch SAS, import `data/reg.sas7bdat` into `reg.dta`, then run each cell of `stata.ipynb` in a fresh Stata 18 session with esttab/estpost/estadd installed. Daily data are read in place and are not part of the package.

## Outputs
`tables/table2_panel_{a,b,c}` (baseline), `tables/descriptives`, `tables/variant_*`, and aggregate attrition by step and year in `tables/attrition.csv` written by SAS.
