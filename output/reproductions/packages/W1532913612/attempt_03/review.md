# Independent original-period review

## Source and specification

I reviewed Equation (2), the Table 1 note, and the fit population in De Franco, Kothari, and Verdi (2011), *The Benefits of Financial Statement Comparability* (PDF pp. 5–6, 10). Equation (2) regresses quarterly earnings on quarterly stock return. Earnings is quarterly income before extraordinary items divided by beginning-of-period market value of equity. Each firm-year fit uses 16 prior quarterly observations. Table 1 reports 71,295 firm-year fits regardless of later-test availability; this is not the later 20,928 December-FYE analyst-test sample.

The paper does not state the Table 1 calendar years, annual anchor quarter, return field, link resolution, or trimming policy. Equation (5)'s t−15,…,t range supports the inclusive 16-quarter window as the primary interpretation. Fiscal Q4 anchors through fiscal 2005, with actual anchor dates no later than December 31, 2005, are disclosed best-effort choices. The paper's October 2009 receipt date motivates a 2008 endpoint sensitivity. These choices do not establish the original sample period.

## Construction, currency, and price support

The build uses COMP.FUNDQ, COMP.SECM, COMP.G_EXRT_DLY, CRSP.MSF, and CRSP.CCMXPF_LINKTABLE read-only. Beginning equity for each quarter is prior-quarter absolute PRCCQ times CSHOQ. Quarterly stock-price currency is checked against dated SEC.M by matching FUNDQ.HIID to SEC.M.IID. Header IID is only a fallback when HIID is absent, the matched issue has a unique primary marker, and absolute PRCCM agrees with PRCCQ within 0.00001. In the retained sample all 524,560 distinct quarter ratios have HIID price-issue support; no header-only fallback is used. PRCCM agrees with PRCCQ for 524,203 keys. The other 357 keys have a quote difference. MKVALTQ is unavailable for these keys, so the total market-equity identity cannot resolve those differences.

For each earnings ratio, CURCDQ is compared with the prior quarter's verified CURCDM. Same-currency ratios remain unchanged. When currencies differ, the prior close is translated on that prior quarter's quote date using unique positive GBP-to-price-currency and GBP-to-CURCDQ daily legs. The price multiplier is the target-currency rate divided by the price-currency rate. This is the Xpressfeed primary-currency bridge and rate direction ([Xpressfeed guide, pp. 86–87](https://library.unist.ac.kr/libguide/wp-content/uploads/sites/2/2018/11/compustat.pdf#page=86)). Rate provenance is retained; actual/carried-forward type labels are not screened for equality. Without a verified prior-price currency or supported FX legs, the quarterly ratio is unavailable.

Before the currency correction, 146 repeated window-quarter rows had mismatched currencies: 65 USD earnings/CAD prior-price cases and 81 CAD earnings/USD prior-price cases. They represent 69 distinct quarter ratios. Every mismatch has unique positive exact-date FX legs, and 127 complete fits contain at least one converted ratio. A separate 1,506 repeated quarter rows had no verified prior-price currency (1,505 with USD CURCDQ and one with CAD CURCDQ), affecting 169 otherwise complete fits. Those ratios are unavailable and the 169 fits are excluded. The corrected primary sample has 91,885 fits, down from 92,054 before the unsupported ratios were removed. No blanket USD restriction is applied.

## Estimation and diagnostics

Monthly CRSP RETX and RET are compounded over the three calendar months ending in each fiscal quarter. Each monthly return requires a date-valid LC/LU CCM link, preferring one P link and using one C link only when no P link exists. The paper's “stock price return” wording supports RETX as the primary definition; RET is a separate distribution-treatment sensitivity. Stata estimates one OLS regression with an intercept for each GVKEY and fiscal-year anchor using `asreg`, requires exactly 16 observations, and reports R² in percent. No cross-fit inference or coefficient trimming is imposed.

The corrected primary RETX distribution is N=91,885, with anchors from 1969 through 2005. The 323 fits with |β|>1 have median within-fit quarterly RETX SD 0.295, compared with 0.199 for the remaining fits. None of those 323 extreme-beta fits has a currency conversion or one of the 357 SEC.M/PRCCQ quote differences. This does not explain the extreme alpha tail; the cause of the remaining coefficient tails is unresolved.

Other construction counts are 1,300,037 filtered Compustat rows, 627 materially ambiguous fiscal-quarter keys dropped, 3,314,979 monthly CRSP rows without duplicate PERMNO-month keys, 2,944,612 date-valid linked month rows, no retained PERMNO-month mapping to multiple GVKEYs, 1,150,205 required fiscal months without a unique dated link, and 859,305 quarters with all three monthly RETX and RET observations among 1,265,377 candidates. The corrected main sample has 1,470,160 overlapping window-quarter rows, exactly 16 per fit.

## Table 1 comparison

| Statistic | Published (N=71,295) | Reconstruction (N=91,885) |
|---|---:|---:|
| α mean / SD / p10 / median / p90 | 0.00 / 0.04 / −0.04 / 0.01 / 0.03 | −0.001 / 0.252 / −0.037 / 0.014 / 0.036 |
| β mean / SD / p10 / median / p90 | 0.02 / 0.08 / −0.03 / 0.01 / 0.08 | 0.022 / 0.734 / −0.031 / 0.013 / 0.079 |
| R² (%) mean / SD / p10 / median / p90 | 12.18 / 13.94 / 0.26 / 6.93 / 32.17 | 11.968 / 13.640 / 0.257 / 6.855 / 31.603 |

The reconstruction exceeds the published count by 20,590 fits, or 28.9% relative to 71,295. The published count is 22.4% below 91,885. The paper's unspecified sample bounds and construction choices prevent attributing the remaining difference to one cause. The means and central quantiles are close. Alpha and beta standard deviations are much higher; alpha ranges from −39.209 to 1.221 and beta from −41.767 to 140.753, although beta's p1–p99 range is −0.265 to 0.382. No trimming rule is reported, so these fits remain in the baseline.

| Specification | Fits | Mean α | SD α | Mean β | SD β | Mean R² (%) | SD R² (%) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Inclusive RETX, endpoint 2005 (primary) | 91,885 | −0.001 | 0.252 | 0.022 | 0.734 | 11.968 | 13.640 |
| Inclusive RETX, endpoint 2008 | 103,066 | −0.001 | 0.239 | 0.023 | 0.700 | 12.176 | 13.892 |
| Prior-only timing, common timing-complete fits | 86,574 | 0.001 | 0.245 | 0.022 | 0.776 | 12.027 | 13.595 |
| Inclusive RET, common return-complete fits | 91,885 | −0.001 | 0.253 | 0.022 | 0.738 | 12.040 | 13.686 |

## Execution and remaining limitations

The final controlled SAS and Stata stages completed successfully. The final validator reported no warnings or errors, and all five Stata cells are recorded successful. The 169-fit reduction is driven by unavailable prior-price currency, not a numerical fit to the published count. The 357 quote differences remain unresolved because MKVALTQ is missing; 201 fits contain at least one such difference, but none of them is among the 323 extreme-beta fits. Table 1's original dates, anchor rule, return product, link rule, and trimming policy remain unstated, and the source of the remaining extreme coefficients is not established.

## Additional verification

I rechecked Equation (2) and the Table 1 note against the source review above. The source-supported design, data construction, fit mapping, and sample declarations are unchanged. The only repair is the appended `substitute("%" "\%")` option on the five TeX export commands for the main distribution, timing and return sensitivities, and input descriptives.

The verified prior SAS handoff was reused without rebuilding. All five Stata cells completed successfully. The 15 non-TeX exports have identical SHA-256 hashes to the earlier reviewed outputs. The five regenerated TeX fragments compiled, and the fragment verifier confirmed they match their native exports. The main Table 1 reconstruction therefore remains N=91,885, with mean alpha −0.001, mean beta 0.022, and mean R² 11.968%. No new discrepancies or limitations were found.
