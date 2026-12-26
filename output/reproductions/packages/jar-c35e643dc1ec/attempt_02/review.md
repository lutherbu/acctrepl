# Independent replication review

## Scope and research contrast

This review covers the full-sample OLS specifications in Table 4, equations 3a and 3b. The paper tests whether pre-IPO operating performance helps explain the revision from the first disclosed offer-range midpoint to the final offer price. Equation 3a uses net income over average assets; equation 3b substitutes operating cash flow over average assets. Both include the paper's controls, Fama–French 49 industry effects, IPO-year effects, and industry-clustered standard errors. The target is Table 4, PDF pages 19–20 (journal pages 1125–27). The sample and variable rules are described on PDF pages 10–13.

## Results against the article

| Specification | Published full-sample result | Reconstructed result | Assessment |
| --- | --- | --- | --- |
| Eq. 3a, NI / Assets | 0.054; t = 4.78; adjusted R-squared = 0.281; N = 953 | 0.106; p = 0.176; R-squared = 0.676; adjusted R-squared = 0.186; N = 84 | Positive coefficient, but not statistically significant in the smaller supported sample. |
| Eq. 3b, OCF / Assets | 0.092; t = 5.64; adjusted R-squared = 0.294; N = 953 | 0.115; p = 0.118; R-squared = 0.671; adjusted R-squared = 0.173; N = 84 | Positive coefficient, but not statistically significant in the smaller supported sample. |

The coefficient signs agree with the paper, while the estimates are substantially less precise and cannot be treated as recovery of the paper's significance. The paper prints two-sided t-statistics; the Stata template here prints coefficient p-values. R-squared includes the fixed effects and should not be compared to adjusted R-squared.

Table 1 reports full-sample means of -4.52 for Price Revision, -22.24 for NI / Assets, and -9.30 for OCF / Assets (N = 953; PDF page 11). The two reconstructed equation samples have the same 84 observations. Their Price Revision mean is -3.720, standard deviation 20.511, and median zero; NI / Assets averages -15.461 and OCF / Assets averages -7.739. The descriptive exports therefore match the actual regression sample membership rather than a larger pre-estimation screen.

## Construction and specification checks

The price revision uses the realized offer price and the midpoint of the first filing that discloses a valid range. The paper uses the most recent pre-IPO financial statements in the final prospectus. The reconstruction verifies statement dates and the named NI, operating cash flow, and asset rows against that prospectus. Annual statements are used when within 134 days of the offer date; otherwise, the selected interim year-to-date flow is annualized by the actual number of cumulative months and paired with the prior annual balance sheet. Both ratios use average assets; log assets uses period-end assets. This respects the article's stale-statement rule while treating the offer date as the observable proxy for the effective date.

The midpoint screen follows the sample paragraph's strict greater-than-$5 rule; a midpoint equal to $5 is included only in a named alternative. First-range share allocations require reconciled cover and offering-summary terms, and the final offer is linked to the active registration series. Industry returns use the date-valid FF49 classification. These choices follow the paper's event definitions; unresolved filing conflicts and unsupported amounts remain out of the fitted sample.

The supported frame contains 1,053 candidate events. Matching first-range and priced final filings yields 638 CIK-series links; source-supported issuer, transaction, security, timing, price-range, and industry checks leave 312 events. Of these, 246 have verified offer, secondary, and post-offer share counts, while 129 selected statement sets are supported. Complete-case restrictions for both performance measures and the baseline controls leave N = 84 in each equation. These attrition dimensions overlap and are not additive. The published N of 953 is not forced onto the local coverage.

The principal specification variants remain close to baseline and do not change the inference: including a $5 midpoint leaves N = 84; restricting venture capital to code 1 gives coefficients 0.104 (p = 0.166) and 0.111 (p = 0.114); including the initial range date in industry returns gives 0.107 (p = 0.156) and 0.117 (p = 0.112); and the Big Five auditor definition reproduces the baseline estimates. Excluding one interim statement attributed to a predecessor entity leaves N = 83 and gives 0.107 (p = 0.176) and 0.115 (p = 0.116). None is statistically significant at 10%. The two performance ratios are winsorized at their model-specific 1st and 99th percentiles. With N = 84 those cutpoints are the sample extremes, so no value is clipped; cutpoints formed over the broader 129-statement support set would clip one value per ratio in the baseline sample, and that alternative was not estimated.

## Inference and limitations

Each fit identifies 15 substantive slopes. The full design rank is 51 including the constant, and the fixed-effect component has rank 36 including the constant, leaving 33 residual design degrees of freedom at N = 84. There are 26 FF49 clusters, 10 of them singletons. The 2008 IPO-year indicator is omitted for collinearity because the only 2008 observation lies in one FF49 industry. Stata's clustered omnibus F(14, 25) and its probability are unavailable because the cluster-robust covariance does not support that joint test; coefficient-level clustered p-values remain available. The unavailable joint test does not imply that the reported focal contrasts are unidentified.

The main limitation is coverage: N = 84 is far below the published N = 953, and the source-supported complete-case composition is not established as a subset of the original hand-collected sample. Compustat values are a structured substitute for hand-collected prospectus accounting figures, and the effective-date proxy may shift the annual/interim classification near the 134-day boundary. The singleton clusters and low number of clusters also warrant caution in small-sample clustered inference. The results are therefore a transparent best-effort reconstruction of the two equations, not an exact replication of the article's statistical precision.
