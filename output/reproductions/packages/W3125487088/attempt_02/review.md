# Independent review: Table 2, differential timeliness by DOM portfolio (attempt 2)

Verdict: the nine fits can be accepted as best-effort reconstructions. No defect was found in the construction, the portfolio assignment or the estimation. The published pattern across portfolios is not reproduced.

## Sources checked
Paper pages (PDF pages) 4 (Equation 1, footnote 3), 5 (sample, footnote 4), 9 (DOM, Equation 3), 10 (Table 2 and notes); the model record; the accepted preparation; the coordinator's build decisions; `build.sas`, `stata.ipynb`, `design.md`, the SAS listings of both builder runs and the first-run tables.

## Independent rebuild
The reviewer wrote a separate SAS program (streaming block accumulation instead of arrays) and Python code, starting from COMP.FUNDQ, CRSP.DSF, CRSP.DSI and the link table, following the written design.

- Screen counts agree: 635,699 after the two link screens, 628,682 with y and Return, 604,765 after the trim, 603,259 in the primary sample.
- The primary rows are the same set (603,259 in both, none on one side only).
- y, Return, DUM, DUM x Return, DOM(10), DOM(5), DOM(1) and the three portfolio numbers agree on all 603,259 rows (y, Return, DOM and portfolio differences are exactly zero). A stratified draw of 360 rows by year and portfolio also agrees on all 360.
- Portfolio 1 has the highest DOM. Group sizes are 201,086, 201,087 and 201,086 in every panel.
- All nine regressions, rerun with separate OLS code on `reg.dta`, give the coefficients and adjusted R2 below. Each uses its own panel's portfolio variable, its own DOM and the primary sample flag.
- Split basis: across 7,760 split or reverse-split quarters, the price ratio matches the direction used in EPS x AJEXQ(q-1) / AJEXQ(q) (median 0.999; within 10 percent for 98.6 percent).
- 1,506 rows are lost to a missing DOM after the trim.

The variants were checked by reading the code, not rebuilt.

## Zero tolerance fix
The reason holds. CRSP returns carry about single precision, so exactly offsetting days leave residues. Among 628,682 rows with y and Return, 8,274 have a nonzero raw compounded return of at most 1e-8, 3,162 between 1e-8 and 1e-7, 35 between 1e-7 and 1e-6, and 9 between 1e-6 and 1e-5. In all, 6,371 rows had a negative residue and therefore DUM = 1 for a return that is zero up to storage precision. The first run also rounded block returns to 1e-12; rounding residues of this size is the likely source of its DOM ratios up to 1.0069 (the rebuild without any rounding reaches only 1.0000001).

First run against final run (DUM x Return, portfolios 1, 2, 3):

| Panel | First run | Final |
|---|---|---|
| A (10-day) | 0.194, 0.318, 0.505 | 0.196, 0.318, 0.543 |
| B (5-day) | 0.192, 0.333, 0.526 | 0.193, 0.333, 0.555 |
| C (1-day) | 0.151, 0.254, 0.423 | 0.151, 0.254, 0.432 |

Portfolios 1 and 2 barely move. Portfolio 3, which holds the near-zero returns, changes most (DUM goes from about zero to 0.006 to 0.009 and the Return slope moves toward zero). The ordering is the same in both runs.

## Results against the paper
t-statistics in parentheses (conventional). Published values are from Table 2.

| Fit | N | b1 | b2 (DT) | Adj. R2 | Mean DOM | Paper b1 | Paper b2 | Paper adj. R2 | Paper mean DOM |
|---|---|---|---|---|---|---|---|---|---|
| A1 | 201,086 | -0.031 (-33.6) | 0.196 (112.8) | 0.109 | 0.838 | -0.061 (-50.67) | 0.246 (85.33) | 0.069 | 0.843 |
| A2 | 201,087 | -0.082 (-79.9) | 0.318 (120.7) | 0.084 | 0.537 | -0.110 (-26.45) | 0.305 (60.96) | 0.045 | 0.550 |
| A3 | 201,086 | -0.153 (-73.2) | 0.543 (111.6) | 0.062 | 0.198 | 0.218 (9.67) | 0.027 (1.18) | 0.070 | 0.210 |
| B1 | 201,086 | -0.028 (-30.2) | 0.193 (110.4) | 0.109 | 0.704 | -0.048 (-37.82) | 0.196 (52.28) | 0.036 | 0.731 |
| B2 | 201,087 | -0.083 (-85.6) | 0.333 (131.6) | 0.094 | 0.406 | 0.048 (7.59) | 0.107 (15.56) | 0.046 | 0.448 |
| B3 | 201,086 | -0.164 (-79.2) | 0.555 (125.6) | 0.075 | 0.137 | 0.559 (12.33) | -0.348 (-7.67) | 0.086 | 0.164 |
| C1 | 201,086 | -0.025 (-30.9) | 0.151 (95.1) | 0.080 | 0.399 | -0.009 (-5.84) | 0.182 (47.52) | 0.059 | 0.731 |
| C2 | 201,087 | -0.067 (-73.6) | 0.254 (142.3) | 0.107 | 0.157 | 0.058 (16.61) | 0.062 (15.56) | 0.072 | 0.506 |
| C3 | 201,086 | -0.141 (-78.6) | 0.432 (144.4) | 0.097 | 0.043 | 0.226 (12.76) | -0.117 (-6.57) | 0.050 | 0.236 |

In the paper DT falls as DOM falls; here it rises in all three panels. Portfolio 3 has the opposite sign of b1 in all panels. The primary sample is 603,259 against 435,077; the difference was not traced to a cause.

Mean DOM is close to the published values for 10-day blocks, a little lower for 5-day blocks and far lower for 1-day blocks. In these data DOM falls as blocks get shorter. The published 1-day means exceed the 5-day means in portfolios 2 and 3. This is recorded as an unexplained difference.

## Reading of Equation 3
The text of p. 9 and note b of p. 10 define |Return| over the larger of the absolute accumulated positive and negative interval returns. It does not say whether accumulation compounds or sums. Compounding (primary) and summing (variant V2) both keep DOM in [0,1]. No other reading was found that the text requires (log returns would be a form of summing that the paper does not mention). The primary is unchanged and there is no disagreement to refer.

## Influential observations (diagnostic only)
y has a long left tail (minimum about -1.4) after the by-year trim. DT levels are sensitive to it; the ordering across portfolios is not.

| DT, portfolios 1, 2, 3 | A | B | C |
|---|---|---|---|
| Primary | 0.196, 0.318, 0.543 | 0.193, 0.333, 0.555 | 0.151, 0.254, 0.432 |
| Drop 1,000 rows with most influence on b2, per portfolio | 0.144, 0.227, 0.416 | 0.142, 0.247, 0.445 | 0.109, 0.188, 0.345 |
| y winsorized 1/99 within portfolio | 0.172, 0.270, 0.454 | 0.170, 0.277, 0.469 | 0.132, 0.217, 0.377 |
| abs(y) <= 0.25 only | 0.130, 0.207, 0.329 | 0.131, 0.215, 0.336 | 0.111, 0.176, 0.253 |

A related point for interpretation: |Return| is the numerator of DOM, so low-DOM portfolios also have a much narrower range of returns (standard deviation 0.10 against 0.35 in panel A).

## Variants
V1, V3, V4, V5 and V6 keep DT rising from portfolio 1 to 3. V2 (arithmetic sums) narrows the spread: DT still rises in panel A (0.205, 0.312, 0.345) but is highest in portfolio 2 in panels B (0.206, 0.340, 0.337) and C (0.183, 0.324, 0.255), and b1 of portfolio 3 turns positive in panel C (0.025). It does not produce the published decline.

## Repairs in this attempt
1. `design.md`: the fix note said no estimate had been opened and described the cap as rounding only. The first run had executed the estimation cells. The text now states that, gives the counts and explains the cap.
2. `submission.json`: the limitation that attributed the sample difference to data vintage now states that the cause was not traced.
3. `stata.ipynb`: the variant descriptive table printed a variable name (y\_s) as a row label; labels are now set in the export call.

Construction code and sample declarations are unchanged, so the data were reused. All cells were rerun; the three baseline table files are identical to the first attempt's.

## Remaining limits
- Current Compustat and CRSP vintages; the 2001 files are not available.
- Price source, return window for quarters, partial blocks, missing daily returns, delisting returns, ranking scope and standard errors are not stated in the paper.
- The paper calls its statistics t-statistics without describing them; conventional OLS is assumed. The exported tables show p-values.
- Reported-row links (link-reported-results) were not drafted in this review.
