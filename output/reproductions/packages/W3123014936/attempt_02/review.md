# Independent scientific review

## Estimand and source

Liu, Nissim, and Thomas, “Equity Valuation Using Multiples,” *Journal of Accounting Research* 40(1), 2002, study the pooled distribution of pricing errors from multiples. Equation (1) is a no-intercept price/value-driver relation; the reported error is `(actual price − predicted price) / actual price` (PDF pp. 8–9). Table 2 Panel A reports the mean, median, standard deviation, and three percentile spreads for 17 value drivers (printed pp. 149–150; PDF pp. 15–16). These statistics describe target errors, not a pooled regression slope.

For target `i` in an industry-year group, the simple-multiple coefficient is `(n−1) / sum_peer(X/P)`, with the target removed, and its error is `1 − coefficient × X/P`. The paper’s five-firm threshold applies before holdout, so each prediction has at least four other firms. For EBITDA/TP and Sales/TP the coefficient uses peer `X/TP`; predicted equity value is `coefficient × target X − target book debt per share`, and error is scaled by target equity price. The construction preserves this debt subtraction and equity-price denominator in the primary and month-basis calculation. A pooled, no-intercept fit or an enterprise-value denominator would answer a different question.

## Construction review

The target key is ticker and STATPERS. The SAS construction enforces unique forecast panels, annual Compustat periods, IBES-to-PERMNO mappings, dated PERMNO-to-GVKEY links, and date-matched CRSP inputs. It uses annual Compustat INDL/STD/D/C/USD records and screens for the source’s listed items. Item 13 is OIBDP (“Operating Income Before Depreciation”) even though the paper labels the corresponding driver EBITDA; I keep this item-number interpretation explicit. CFO follows the appendix working-capital change formula. Only missing interest, taxes, cash, and current debt components specified by that formula receive zero treatment; required current and lagged working-capital balances do not. Missing preferred-debt components remain missing for TP fits.

The forecast choice is raw, unadjusted STATSUMU_EPSUS. FPI 0 growth is treated as a percentage and divided by 100; observed FPI 3–5 values are retained when unique, with only missing horizons grown recursively. FY1 and FY2 periods are checked against consecutive annual Compustat closes. ACTU_EPSUS supplies actual EPS and its own announcement/activation date pair. The pair is screened for timely public announcement and activation. A unique timely Q4 RDQ is only a timing proxy when both ACTU dates and any unique ACT dates are absent. The date fields used for this screen carry through ACTUAL0 into the Stata handoff. ACT and STATSUM (non-U) records are used as paired diagnostics, not as the primary value. This preserves the distinction between raw and adjusted forecasts and between an ACTU date and an RDQ proxy.

CRSP daily PRC supplies the STATPERS price, with absolute value used for negative bid/ask-average records. Historical raw per-share items are moved to the issue-date share basis with `CFACPR_issue / CFACPR_source_date` on the same PERMNO. This includes Compustat statement-date items, ACTU EPS at its activation date (or the explicitly identified RDQ proxy date), and a declared dividend at its declaration-date factor close. The ratio direction is consistent with converting an earlier per-share amount onto a later split-adjusted share basis. The month-price sensitivity converts issue-date items and book debt once using `CFACPR_month / CFACPR_issue`.

The historical intermediate IBES industry group is unavailable, so dated CRSP SIC3 is the primary proxy and SIC2 is separately tested. The SIC2 alternative changes group support and its eligible target N is 14,750 versus 10,838 for SIC3. P1* and P2* follow the paper’s residual-income definitions. P1* includes the year-five terminal residual income using B4; P2* is B0 plus the discounted years 1–5 residual-income flow. P3* starts at observed EPS3/B2, moves ROE toward the preceding ten-year industry median over nine steps, bounds that median by the risk-free rate and 20%, and discounts the year-12 terminal amount based on B11 for eleven years. EPS4 and EPS5 do not enter P3*, although common support requires all 17 drivers. The source’s main-text/Table 1 description resolves its conflicting Appendix P1/P3 notation; this choice and the conflict are disclosed in the design. Synthetic identity checks provide algebra validation only.

Risk-free rates use the latest positive DGS10 at or before April 1, in decimal form. Beta uses up to 60 monthly observations ending in March, at least 30 valid returns, a market regression with CRSP VWRETD, and same-year beta-decile medians. The paper does not state the beta estimator, so this is a declared best-effort choice. Payout is four times the latest available ordinary quarterly USD cash dividend declared by STATPERS, adjusted from declaration date, divided by EPS1, and clipped to 10–50%. No prior declaration, a declared amount, and a stale/missing declaration remain distinct. These are documented choices rather than claims that unavailable IBES pricing, split/dilution, or industry histories were recovered.

## Sample and timing

The original reports 26,613 firm-years for its descriptive table and 19,879 for Table 2 (PDF pp. 11–12, 15). These are benchmarks, not counts to force. The local aggregate flow is 46,029 unique forecast panels, 43,558 mapped annual closes, 39,917 joined date/factor rows, 27,361 common pre-trim observations, 15,545 positive, trimmed, $2-or-higher records in the SAS pool, and 10,838 final SIC3 target predictions after the all-17 support and group requirements. The first fitted local year is 1983; no 1982 record passes the final target support. Thus the final N is 9,041 below the published Table 2 count and covers 1983–1999, not the entire published 1982–1999 range. The local population is not row-matched to the paper, so the gap cannot be assigned to one filter alone. It reflects observed input coverage, date/link rules, available industry proxy, complete driver/debt support, positivity, trimming, and industry-year eligibility.

The daily issue-date price is exact for all 10,838 final targets. Statement and actual factor-close ages are 0–3 days in the final support. The exact-day price sensitivity therefore reproduces the primary BV/P result at the reported precision. The direct-ACTU-only alternative has N=9,410; the SIC2 alternative has N=14,750; and the prior-month-price alternative has N=10,838. The month-price sensitivity is close to the daily result. These N changes follow the declared alternative’s timing or peer-group rule; they are not substituted into the 17 main fits. A shared descriptive table uses the same 10,838 target observations as the fit tables.

| BV/P sensitivity | N | Mean | Median | SD | P75−P25 | P90−P10 | P95−P5 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Primary SIC3 / daily | 10,838 | −0.030 | 0.087 | 0.601 | 0.668 | 1.327 | 1.823 |
| Exact-day price | 10,838 | −0.030 | 0.087 | 0.601 | 0.668 | 1.327 | 1.823 |
| Prior-month price | 10,838 | −0.030 | 0.088 | 0.596 | 0.666 | 1.326 | 1.806 |
| Dated SIC2 groups | 14,750 | −0.014 | 0.091 | 0.567 | 0.664 | 1.314 | 1.733 |
| Direct ACTU dates only | 9,410 | −0.032 | 0.090 | 0.618 | 0.676 | 1.348 | 1.870 |

## Table 2 comparison

Each parenthesized triplet below is mean, median, and sample SD in that order. Published values are from Table 2 Panel A; local values are the native Stata exports, rounded to three decimals.

| Driver | Published mean / median / SD | Local mean / median / SD |
| --- | ---: | ---: |
| BV/P | −0.016 / 0.066 / 0.560 | −0.030 / 0.087 / 0.601 |
| CFO/P | −0.042 / 0.150 / 0.989 | −0.054 / 0.123 / 0.832 |
| CACT/P | −0.012 / 0.012 / 0.490 | −0.020 / 0.021 / 0.491 |
| IACT/P | −0.009 / 0.023 / 0.421 | −0.017 / 0.022 / 0.451 |
| EBITDA/P | −0.017 / 0.066 / 0.573 | −0.024 / 0.065 / 0.532 |
| Sales/P | −0.032 / 0.163 / 0.859 | −0.062 / 0.176 / 0.951 |
| EPS1/P | −0.005 / 0.015 / 0.321 | −0.011 / 0.013 / 0.351 |
| EPS2/P | −0.004 / 0.021 / 0.290 | −0.009 / 0.022 / 0.315 |
| EG1/P | −0.004 / 0.027 / 0.290 | −0.008 / 0.025 / 0.308 |
| EG2/P | −0.009 / 0.071 / 0.435 | −0.016 / 0.066 / 0.439 |
| P1*/P | −0.006 / 0.037 / 0.351 | −0.020 / 0.054 / 0.533 |
| P2*/P | −0.006 / 0.033 / 0.352 | −0.014 / 0.044 / 0.393 |
| P3*/P | −0.009 / 0.055 / 0.443 | −0.032 / 0.080 / 0.693 |
| ES1/P | −0.004 / 0.026 / 0.285 | −0.008 / 0.025 / 0.306 |
| ES2/P | −0.004 / 0.023 / 0.283 | −0.009 / 0.024 / 0.316 |
| EBITDA/TP | −0.013 / 0.024 / 0.645 | −0.041 / 0.026 / 0.507 |
| Sales/TP | −0.057 / 0.156 / 1.067 | −0.105 / 0.152 / 1.052 |

The spread triplets are P75−P25, P90−P10, and P95−P5. Local spreads are calculated from unrounded native quantiles; raw percentile endpoints are retained as supplemental columns in each table.

| Driver | Published spread triplet | Local spread triplet |
| --- | ---: | ---: |
| BV/P | 0.602 / 1.266 / 1.710 | 0.668 / 1.327 / 1.823 |
| CFO/P | 0.777 / 1.652 / 2.355 | 0.805 / 1.710 / 2.373 |
| CACT/P | 0.518 / 1.119 / 1.549 | 0.556 / 1.155 / 1.571 |
| IACT/P | 0.442 / 0.941 / 1.317 | 0.506 / 1.058 / 1.433 |
| EBITDA/P | 0.553 / 1.163 / 1.631 | 0.593 / 1.210 / 1.659 |
| Sales/P | 0.738 / 1.645 / 2.357 | 0.820 / 1.734 / 2.428 |
| EPS1/P | 0.348 / 0.744 / 1.037 | 0.407 / 0.828 / 1.124 |
| EPS2/P | 0.317 / 0.677 / 0.935 | 0.364 / 0.743 / 1.011 |
| EG1/P | 0.313 / 0.671 / 0.936 | 0.350 / 0.716 / 0.986 |
| EG2/P | 0.424 / 0.907 / 1.280 | 0.434 / 0.927 / 1.293 |
| P1*/P | 0.377 / 0.807 / 1.118 | 0.446 / 0.926 / 1.326 |
| P2*/P | 0.410 / 0.835 / 1.124 | 0.461 / 0.920 / 1.255 |
| P3*/P | 0.469 / 0.983 / 1.377 | 0.548 / 1.136 / 1.598 |
| ES1/P | 0.307 / 0.661 / 0.915 | 0.347 / 0.713 / 0.980 |
| ES2/P | 0.311 / 0.664 / 0.919 | 0.362 / 0.734 / 1.002 |
| EBITDA/TP | 0.619 / 1.266 / 1.753 | 0.577 / 1.172 / 1.596 |
| Sales/TP | 0.901 / 1.919 / 2.763 | 0.884 / 1.880 / 2.659 |

The direction of the broad results is recognizable: sales errors remain among the widest, while forward-earnings measures are relatively concentrated. The local dispersion is generally larger for the simple multiples and residual-income estimates, while the two TP spreads are smaller. Published and local Ns differ materially, and the Compustat item-13 mapping, industry proxy, date coverage, forecast construction, and available factor histories limit direct attribution. These estimates support descriptive comparison, not a claim that the published results have been exactly replicated.

## Output, variants, and qualifications

The four table formats report N, mean, median, sample SD, all raw percentile endpoints, and the three source-required percentile spreads. Spread values occupy labeled rows under a header reading “N / Spread,” so they cannot be mistaken for N. Independent aggregate checks verified the construction fields and table values, including the spread calculations. Sample descriptives also have N=10,838 for every field. No regression coefficient p-values are reported: these are error-distribution summaries, and the paper’s bootstrap comparisons are not reconstructed.

The month-basis construction check carries all 17 drivers through the scaled share basis. For both TP drivers it retains debt in the enterprise-value denominator and subtracts target book debt from predicted enterprise value before scaling the equity error by equity price. Only the BV/P month sensitivity is displayed as a separate table; the full month-basis check is a construction audit.

The main research qualification is coverage and definition: the observed local final sample is materially shorter than the source’s Table 2 sample, its middle IBES industry group is proxied by SIC3, and unavailable original IBES price/split/dilution fields are proxied by CRSP prices and dated CFACPR. ACTU’s one-time-item cleaning flag is unavailable. The beta estimator is unspecified by the paper. These qualifications are reflected in the assumptions, sensitivity results, and observed counts; none is resolved by tuning to the published numbers.
