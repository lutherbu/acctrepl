# Independent review: Khan & Watts (2009), Table 3

## Sources and reconstruction

I checked the original article PDF pages 5–7 and Appendix A, page 18. Page 7 contains the complete Table 3, including the final six coefficient rows and mean adjusted R² omitted from the parsed extract. Pages 5–6 establish the 1963–2005 estimation years, the annual sample screens, and the unweighted Fama–MacBeth procedure. Appendix A defines earnings as IB scaled by prior-year market equity, returns as monthly CRSP returns starting in the fourth month after fiscal year end, and the size, market-to-book, leverage, and investment-cycle variables. The 2004 S&P Research Insight guide confirms the assigned Compustat item mappings and their units.

The reconstruction uses one unambiguous Compustat firm-year and an exact prior-fiscal-year lag; 1962 is retained only as lag history. Its dependent variable is current IB divided by prior-year CSHO×PRCCF market equity. Size is log market equity in millions; M/B is market equity over common equity; leverage is long- and short-term debt over market equity; the primary depreciation screen is DP divided by prior-year assets. Returns compound monthly CRSP RET into annual gross returns and retain −100% outcomes. The baseline screens out missing estimation inputs, negative assets or common equity, Compustat fiscal-year-end prices below $1, incomplete return windows, and within-year 1st/99th percentile tails on earnings, return, size, M/B, leverage, and scaled depreciation. The code uses the common pre-tail eligible population for those annual cutoffs and deletes observations beyond the cutoffs.

## Repair and sample timing

The prior implementation ended the earnings-aligned return window at three months after the current fiscal year end. When a firm changed fiscal-year-end month, that could create windows from 1 to 23 months despite the intended 12-month return. I corrected the primary window to start four months after the preceding actual fiscal year end and end 11 months after that start. The forward sensitivity remains months four through fifteen after the current fiscal year end. Both windows now require exactly 12 expected and observed monthly returns. No return window changed for normal-length fiscal-year intervals.

The repair restores 1,145 FYE-shift observations before tail deletion; 974 remain in the baseline after the annual cutoffs. It did not remove a previously eligible row. Recomputed cutoffs on normal 12-month windows add 115 and remove 74 post-tail observations. Thus the baseline increases from 127,353 in the prior private attempt to 128,368 (net +1,015). The added 974 shifted-FYE rows plus the net 41 normal-window cutoff change reconcile to that increase. These are construction effects; I do not attribute the difference from the article’s count to a particular data vintage.

## Table 3 comparison

Coefficients use the paper’s unscaled variable units. Parentheses report the article’s t-statistic and the reproduced Fama–MacBeth t-statistic, respectively. The reproduced p-value stars use two-sided tests; the article does not disclose its sidedness or degrees-of-freedom convention.

| Term | Published b (t) | Reproduced b (t) |
| --- | ---: | ---: |
| Intercept | 0.083 (7.53) | 0.076 (6.916) |
| D | −0.024 (−3.56) | −0.024 (−4.612) |
| Ret | 0.031 (1.84) | 0.044 (4.773) |
| Ret × Size | 0.005 (2.25) | 0.002 (1.347) |
| Ret × M/B | −0.006 (−2.00) | −0.004 (−2.864) |
| Ret × Lev | 0.005 (0.77) | 0.001 (0.482) |
| D × Ret | 0.237 (10.78) | 0.183 (6.660) |
| D × Ret × Size | −0.033 (−7.42) | −0.025 (−7.029) |
| D × Ret × M/B | −0.007 (−0.93) | −0.009 (−1.499) |
| D × Ret × Lev | 0.033 (1.86) | 0.051 (5.655) |
| Size | 0.005 (4.83) | 0.005 (5.419) |
| M/B | −0.017 (−7.93) | −0.014 (−7.586) |
| Lev | −0.008 (−3.61) | −0.003 (−1.616) |
| D × Size | 0.003 (3.45) | 0.003 (4.689) |
| D × M/B | −0.001 (−0.42) | −0.001 (−0.701) |
| D × Lev | −0.002 (−0.88) | −0.002 (−1.128) |

All four focal interaction signs agree with the paper. The reproduced D×Ret estimate is smaller (0.183 versus 0.237), as is the absolute D×Ret×Size estimate (0.025 versus 0.033). D×Ret×M/B is more negative (−0.009 versus −0.007) and remains imprecise. D×Ret×Lev is larger and more precisely estimated (0.051, t=5.655, versus 0.033, t=1.86). The reproduced mean adjusted R² is 0.256 versus 0.24 in the paper; mean R² is 0.261. The baseline contains 128,368 firm-years over 43 annual fits, versus the paper’s 115,516 firm-years and 43 years.

All 43 annual OLS first-stage cross-sections estimate the intercept and all 15 slopes (16 estimable parameters); no annual coefficient is averaged as zero or omitted. The reported mean coefficients are unweighted across years. The Stata analysis calls `asreg` directly without a Newey–West lag, consistent with the table description. The paper’s inference convention is not fully specified, so the reported two-sided p-values may not reproduce its significance convention.

## Descriptive statistics and implementation checks

The following compares the reproduced estimation-sample distribution with Table 1. Entries are mean / SD / 25th / 50th / 75th percentile.

| Variable | Published | Reproduced |
| --- | ---: | ---: |
| Earnings / lagged MVE | 0.054 / 0.154 / 0.023 / 0.069 / 0.117 | 0.054 / 0.139 / 0.019 / 0.066 / 0.112 |
| Return | 0.157 / 0.540 / −0.166 / 0.081 / 0.368 | 0.167 / 0.572 / −0.172 / 0.081 / 0.380 |
| Size | 4.765 / 2.052 / 3.216 / 4.601 / 6.218 | 4.659 / 1.941 / 3.200 / 4.506 / 6.013 |
| M/B | 2.121 / 2.234 / 0.932 / 1.486 / 2.437 | 2.335 / 2.571 / 0.983 / 1.583 / 2.653 |
| Leverage | 0.764 / 1.133 / 0.125 / 0.385 / 0.936 | 0.642 / 0.997 / 0.060 / 0.294 / 0.804 |
| DP / prior assets | 0.045 / 0.031 / 0.026 / 0.040 / 0.059 | 0.045 / 0.031 / 0.025 / 0.039 / 0.058 |

Compustat CSHO is in millions and PRCCF is dollars per share; CRSP SHROUT is in thousands and CRSP PRC is dollars per share. CRSP negative prices are treated as midpoint prices using their absolute value. Currency checks find 128,353 USD/USD and 15 CAD/CAD current/lag pairs in the baseline, no current-to-lag CURCD mismatch, and no missing required flow or point conversion rates among baseline rows. Supported non-USD monthly conversion legs begin in January 1982; unsupported pre-1982 non-USD constructions are unavailable. Split and price comparisons show median Compustat-to-primary-issue CRSP price ratios of 1.000 in both AJEX=1 and AJEX>1 groups. The median Compustat-to-CRSP company market-value ratio is also 1.000 in each group, supporting consistent share and price scales in linked cases.

The return-window audit requires twelve observed months for both timing definitions. For the primary company return, 171,286 of 174,618 month-matched candidates have a complete return history; the primary-issue series has 171,388 complete histories. The assigned CRSP.MSF provides RET and RETX but no DLRET. The paper does not prescribe a separate delisting-return adjustment, so the available RET series is used and no DLRET is imputed.

## Prespecified alternatives and limitations

The six-column common-observation definition comparison has 105,512 firm-years and 35 annual fits in each column: baseline, forward months 4–15, AJEX-aligned EPS/lagged price, CRSP company market equity, primary-issue returns, and primary-issue forward returns. The sample-specific screen comparison reports baseline 128,368/43; CRSP-price screen 128,721/43; raw DP screen 129,015/43; DPC/prior-assets screen 113,324/35; and the full-sample forward-return definition 122,354/43 (observations/fits). These alternatives are reported separately and do not select the baseline by agreement with the paper.

The article leaves the $1 price source/date, depreciation screen scale, return-window wording, CCM/security aggregation, and Fama–MacBeth sidedness incompletely specified. The chosen interpretations and alternatives are documented in the design. The main remaining data limitation is the absence of DLRET from the assigned monthly file and the lack of an article-specified delisting adjustment. The reconstruction executed successfully, and the results are ready for local acceptance.
