# Design and implementation

## Source and target

This reconstruction covers the three Table 5 lending models in Beatty and Liao, “Do delays in expected loss recognition affect banks’ willingness to lend?” (JAE 52, 2011), DOI 10.1016/j.jacceco.2011.02.002. I checked the assigned paper’s pp. 6–10 and 14–15, including the Table 5 notes and the displayed equations, the frozen model and sample records, the accepted preparation record, and the study-specific source checks. The 24,788-observation sample on p. 6 is the broader sample; Table 5 restricts each delay-proxy regression to banks above $500 million in assets and uses proxy-specific samples. The three requested targets are Flow, Stock, and Market.

## Inputs, period, and timing

The accounting panel uses `COMP.BANK_FUNDQ` with `BANK/C/D/STD/USD` filters and 1990–2009 history. The bank-quarter key is GVKEY by calendar quarter from DATADATE. Of 68,119 selected source rows, 21 GVKEY-quarter keys are ambiguous; dropping those keys leaves 68,077 unique observations. The target period, 1993Q3–2009Q2, has 55,697 bank-quarter rows and 64 calendar quarters. Lags and leads join on the integer calendar-quarter key; Stata’s panel lags and leads use that same key. Gaps remain missing and do not shift another quarter’s values into place.

The paper defines `DLoan_t = ln(LNTALQ_t) − ln(LNTALQ_{t−1})`. Beginning-of-quarter `Capital R1_t` is `CAPR1Q_{t−1}/100`; `Size_t` is `ln(ATQ_{t−1})`; `Deposits_t` is `DPTCQ_{t−1}/LNTALQ_{t−1}`; and `DCapital R1_t` is the beginning capital ratio less its prior-quarter beginning value. The primary $500 million screen is `ATQ_{t−1} > 500`, in Compustat millions. Recession is one in 2001Q2–Q4 and 2008Q1–2009Q2, the nine quarters specified on pp. 6–7.

The acquisition screen follows p. 6: non-loan assets are `ATQ−LNTALQ`, and an observation with current-quarter growth above 10% is excluded. Growth is defined only when lagged non-loan assets are positive and both period values are observed. Undefined growth is left unavailable and excluded from the primary screen. A labeled sensitivity permits those otherwise eligible observations through; it adds two complete lending observations and has negligible effect on estimates.

The primary unemployment control is the change in the equally weighted mean of the three monthly BLS rates in the current quarter versus the previous quarter, in percentage points. The paper calls this a quarterly rate but does not state whether it is a quarterly mean or quarter-end reading. A quarter-end-month change is reported as a separate timing sensitivity. These constructions differ in 55 of the 64 quarters.

The return-risk control is the standard deviation of CRSP daily `RET` over the previous calendar quarter. A GVKEY is used only where its LC/LU, P/C CCM link resolves to one PERMNO valid for the full previous quarter. The construction uses the observed daily return series and requires the sample-standard-deviation minimum of two returns; missing links or insufficient returns remain unavailable. The source build has a nonmissing daily-return SD for 44,711 of the 55,697 bank-quarter rows in the study period. Main-model eligibility requires all common controls, including this SD.

## Delay measures

For Flow, `Provision_t = PLLQ_t/LNTALQ_{t−1}`, `EBP_t = (PIQ_t+PLLQ_t)/LNTALQ_{t−1}`, and `DNPL_t = (NPATQ_t−NPATQ_{t−1})/LNTALQ_{t−1}`. The paper calls NPATQ a nonperforming-loan field in Eqs. (3)–(4), while Tables 1, 2, and 5 call the same item nonperforming assets. The local catalog and the source checks support using NPATQ as supplied; no separate NPL series is fabricated.

For every bank-quarter score, Eqs. (3) and (4) are fitted on the same complete 12-calendar-quarter window, with an intercept and a minimum of 12 observations. The common window eligibility includes the outcome and all terms in Eq. (4), including its lead. A lagged change or lead is formed by calendar date before the window screen. Flow is adjusted R-squared from Eq. (4) minus adjusted R-squared from Eq. (3), lagged one quarter for lending. The score median is recalculated separately in each lending quarter among banks with a valid lagged score. A strict score-above-median indicator denotes shorter delay; ties fall in the lower category, and missing scores remain unavailable.

For the actual pre-score lending candidates, 8,970 observations have both 12-quarter fits, 8,888 have finite adjusted-R-squared pairs, and 8,886 pairs pass the full-rank checks. The 82 undefined adjustments and two collinear pairs were checked with official regression rank evidence. The 4,129 valid negative adjusted-R-squared differences are retained: adjusted R-squared differences can be negative even when one regressor set nests another. Lagged Flow support yields 51 quarter clusters in the lending fit; the 12-quarter requirement removes early-period support rather than filling gaps or shortening windows.

For Stock, the paper’s lagged allowance-to-nonperforming-assets measure is formed as `RCLQ_{t−1}/NPATQ_{t−1}`. The numerator and denominator are lagged separately on calendar-quarter keys. A zero or missing NPATQ denominator remains unavailable. The strict above-median rule is applied to this lagged ratio within each quarter; high values denote shorter delay. This gives Stock its own missing-score category and sample.

For Market, quarter-end market equity is `CSHOQ × PRCCQ`, with the exact-date USD Compustat price. In Eq. (5), NI is `NIQ_t/ME_{t−1}`. The quarterly return compounds CRSP monthly total returns in months +2, +3, and +4 relative to the fiscal-quarter-end month. Exactly those three distinct months and three observed returns are required; a return of −100% is retained as a zero gross-return factor. The design matrix has the intercept, negative-return indicator, four return-by-covariate terms, and four negative-return interactions: ten columns including the intercept. Each quarter requires at least 20 observations and a full-rank fit.

The paper prints the same `ln(ME)` definition for both MV and MTB. Using both literally would duplicate columns and make Eq. (5) rank deficient. The primary best-effort resolution uses conventional equity market-to-book, `ME/CEQQ`, and excludes zero or negative book equity because the ratio is undefined or nonpositive. This is distinct from the paper’s stated negative-equity screen; it is required by the chosen ratio. A same-support sensitivity uses `ln(ME/CEQQ)` and is reported separately in `tables/table5_mtb_log`. The literal duplicate definition is not estimated because it is not identified.

The Eq. (5) cross-sections cover 1993Q2–2009Q1, so the 64 lending quarters 1993Q3–2009Q2 use C_SCORE from the adjacent previous quarter. The 1993Q1 history contains 697 nonmissing market-equity values needed to scale NI in the first signal quarter; 210 observations meet the 1993Q2 Eq. (5) screens. All 64 primary cross-sections have full rank, with 41,394 eligible observations in total and quarterly counts from 210 to 770. Eligible negative-return counts range from 31 to 564 and nonnegative counts from 53 to 674; the opening 1993Q2 cross-section has 83 negative and 127 nonnegative returns. The log-MTB sensitivity also has 64 full-rank cross-sections and 41,394 eligible observations. C_SCORE is the four-coefficient negative-return function `λ1 + λ2 MV + λ3 MTB + λ4 LEV`; it is lagged and compared with a within-quarter median before classification. High C_SCORE denotes shorter delay.

## Lending estimates and sample reconciliation

The lending equation includes the delay indicator, Recession, Recession × delay, Capital R1, Capital R1 × delay, Capital R1 × Recession, Capital R1 × Recession × delay, DUNRATE, Size, Deposits, DCapital R1, and sret. Each Table 5 model is estimated by OLS with standard errors clustered by calendar quarter. The common score-blind candidate set has 18,196 observations after the period, acquisition, $500 million, loan-level, outcome, and common-control screens. The continuous regressors and outcome are winsorized at the top and bottom 1% over this common candidate set; the paper does not specify a separate cutpoint population for each delay proxy. Proxy score availability is then applied separately: 9,310 Flow, 1,233 Stock, and 120 Market candidates lack the relevant score. Final Ns are 8,886, 16,963, and 18,076, with 51, 64, and 64 quarter clusters.

Table 5 reports Ns of 8,128, 15,971, and 13,413. The reconstructed Ns exceed these by 758, 992, and 4,663. Its R-squared values are 0.0608, 0.0534, and 0.0434 versus 0.0254, 0.0318, and 0.0288 in the paper. Source coverage, score windows, date-valid links, screens, and the market-measure ambiguity can all affect support. The available evidence does not isolate a single cause for the N differences, and the published Ns are not used as sample-selection targets.

The focal Table 5 comparisons are:

| Delay proxy | Published Recession × shorter delay (clustered t) | Rebuilt coefficient (clustered t; two-sided p) | Published Capital R1 × Recession × shorter delay (clustered t) | Rebuilt coefficient (clustered t; two-sided p) |
| --- | ---: | ---: | ---: | ---: |
| Flow | 0.016 (1.81) | 0.0179 (2.63; 0.011) | −0.138 (−1.75) | −0.1644 (−2.66; 0.011) |
| Stock | 0.037 (8.29) | 0.0362 (6.74; <0.001) | −0.279 (−6.34) | −0.2654 (−5.22; <0.001) |
| Market | 0.011 (1.86) | −0.0113 (−2.81; 0.007) | −0.182 (−3.34) | 0.0846 (1.66; 0.101) |

The two-sided p-values are from the reconstruction’s table convention. The article prints clustered t-statistics and states that its stars use two- or one-tailed tests as appropriate, so the star patterns need not match. The Market measure’s interaction signs are opposite to Table 5 for both the recession-delay and triple-interaction terms. The log-MTB sensitivity keeps the Market sample at 18,076 and gives Recession × shorter delay of −0.0095 (t=−1.90, two-sided p=0.062) and the triple interaction of 0.0752 (t=1.39, p=0.170). It does not resolve the sign difference. The Flow and Stock recession-delay interactions are positive as predicted, but the Market result prevents a uniform replication of the paper’s Table 5 interpretation.

Other labeled checks are in `tables/table5_unrate_qend`, `tables/table5_cap_pct`, `tables/table5_assets_end`, and `tables/table5_nla_na`. The unemployment timing change leaves the Market recession-delay interaction negative (rounded −0.013). The percentage-point Capital R1 sensitivity rescales Capital R1, DCapital R1, and their interactions together, so sample membership and fit are unchanged while coefficient units change. The end-of-quarter size cutoff gives Ns of 8,910, 17,041, and 18,167. Allowing otherwise eligible observations with unavailable non-loan-asset growth adds two observations to Stock and Market and leaves the baseline conclusions nearly unchanged. Descriptive tables use the actual OLS estimation rows for each proxy and report the same N as their corresponding regressions.

## Replay

Use a fresh private checkout and keep the archived tables elsewhere for comparison. Keep the directory layout intact. Set the working directory for both SAS and Stata to `output/reproductions/packages/W3123311313/attempt_02`. Create empty `data/`, `tables/` and `runtime/` directories there. Verify that their resolved paths remain inside the copy and that none contains a previous run.

1. Restore the inputs described in `preparation.json`. Set `ACCTREPL_SAS_ROOT` to the licensed SAS library root. Verify read access to the five datasets at their listed relative paths under `comp/d_bank`, `comp/d_na`, `crsp/a_stock` and `crsp/a_ccm`. These libraries supply BANK_FUNDQ, FUNDQ, DSF, MSF and CCMXPF_LINKTABLE. The numbered inputs 1 through 5 in `work_item.json` refer to these same files. The SAS code reads them through the root.
2. Set `ACCTREPL_INPUT_6` and `ACCTREPL_INPUT_7` to the two restored UTF-8 BLS response files for monthly unemployment series LNS14000000, covering 1992–2000 and 2001–2009 respectively. Use the saved responses or the separate POST requests described by the source URL and recipe for each input. Check the original file digests where available. Record any data vintage differences if retrieving fresh responses. Neither the licensed databases nor the retrieved observations are distributed with the code.
3. Run `build.sas` in SAS 9.4 with those environment variables set. Inspect the log for errors and verify that this run created `data/bankq.sas7bdat`. The SAS notebook documents the same construction.
4. Restore the Stata packages asreg and estout in the private `output/reproductions/resources/ado` directory or on the Stata search path. In Stata 18, run the following handoff commands from the working directory above.

```stata
version 18
adopath ++ "../../../resources/ado"
which asreg
which esttab
which estpost
which estadd
import sas using "data/bankq.sas7bdat", clear
assert _N > 0
isid gvkey qid
save "data/reg.dta"
```

5. Run the code cell in `stata.ipynb` from its first line in a fresh Stata 18 session in the same working directory. Inspect the separate Flow, Stock and Market sample counts, the quarterly diagnostics and the four formats of each table in `tables/`. Check them against `submission.json` and the archived results. Preserve native logs privately.
