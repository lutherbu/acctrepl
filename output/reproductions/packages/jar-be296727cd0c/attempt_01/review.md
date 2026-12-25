# Independent review

## Scope and source checks

The target is the full controlled Table 4 specification for DISP (`t4_dispersion`, `table4_disp_full`) and individual absolute forecast error (`t4_abs_fe`, `table4_fe_full`). The deposited material is the eight-page linking appendix; it does not contain executable author code. I checked the reconstruction against the article’s printed pages 1025–1030 and 1038–1039 and the appendix’s account links and worked example on pages 2–8.

The article’s full Table 4 columns report DQ slopes of −17.305 for DISP and −39.13 for |FE|, with t statistics −2.82 and −2.26, adjusted R² values .186 and .087, and N=31,202 in both columns. The table says coefficients are multiplied by 100, winsorizes DISP, |FE|, ROA and GROWTH at 1% and 99%, includes industry and year fixed effects, and clusters standard errors by industry and year. The reconstruction uses two digit SIC and fiscal-year fixed effects with two-way industry/year clustering, the full controls, and the stated ×100 outcome scale.

The account maps follow the deposit: 93 distinct balance-sheet child accounts in 11 groups and 51 income-statement children in seven groups. The repeated REAJO–RE–CEQ link at the appendix page break is counted once. The implementation uses the appendix’s explicit 12 XOPR items, checks the six named debt components rather than DD2–DD5, and does not sum overlapping tax totals and components. The worked balance-sheet example is consistent with DQ_BS of approximately .76. Missing and observed-zero parent totals remain distinct. The documented partial-support rules retain the balance-sheet divide-by-two denominator and average eligible income-statement groups.

## Currency, forecasts and controls

The corrected build checks annual Compustat `CURCD` and separately validates the exact GVKEY, HIID/IID and datadate price match against `SEC.M` `CURCDM` and `PRCCM`. It uses a 0.00005 tolerance for the four-decimal `PRCC_F` storage precision. The source has 331,733 USD and 1,575 CAD reporting-currency firm-years, no missing currency codes, and 259,480 unique verified price matches. There are 84 accepted rounding-band differences, 20 price differences above tolerance, and no verified reporting/price currency mismatches. CAD conversion uses same-date GBP-to-USD and GBP-to-CAD monthly rates from January 1982 through December 2012; no rate is carried to another date. Currency switches and the dated conversions needed for sales growth and EPS volatility are counted in the panel and fitted samples. Valid within-currency ratios are retained.

The I/B/E/S summary screen requires primary U.S. annual EPS estimates in USD; the detail screen separately requires `PDF=P`, USD report currency and the stated `CURRFL` rule. `PDF=D` is not pooled with `PDF=P`, and summary `ESTFLAG=P` is treated as a different flag dimension. Summary keys with duplicate rows agree on the forecast count, mean, standard deviation and actual-announcement date, but actual currency conflicts on all 1,407 duplicate keys and actual value conflicts on 1,257. The build retains shared dispersion fields and an actual only when the USD actual is unique and nonmissing. No selected FPI/gap key has an ambiguous USD actual.

The |FE| outcome averages individual analysts’ absolute forecast errors within each month and then equally averages the monthly means. It is not the absolute error of the consensus mean. Detail forecasts are selected as of each snapshot, require at least three retained analysts, and are compared to a USD actual; known post-realization snapshots are removed. The 365-day freshness rule, analyst-code key and primary/diluted basis are stated as best-effort choices. The strict sensitivity requiring detail and summary count, mean and standard deviation to agree within 0.005001 has N=2,021 and DQ=5.564306 (p=.819), so its support is much narrower than the primary MAE fit.

The Table 3 restructuring rule is implemented as one for observed nonzero RCP and zero otherwise, with an observation flag retained. RCP is observed for 6,321 of 36,439 primary DISP complete cases and 41 of 10,865 primary MAE complete cases; the missing-as-zero treatment therefore affects a sparse control. M&A uses an acquirer-side SDC CUSIP and fiscal-year announcement window with explicit status exclusions. It produces 31,531 unique hit firm-years among 146,852 link-eligible panel rows; five-character CUSIP padding adds no assignment and the unpadded key misses no hit. Repeated SDC matches collapse to one firm-year indicator.

## Results and limitations

| Outcome | Published full column | Local native estimate |
| --- | --- | --- |
| DISP | DQ −17.305; t −2.82; adjusted R² .186; N 31,202 | DQ −90.49213; SE 48.77529; t −1.86; p .075; adjusted R² .0751; N 36,436 (36,439 complete cases) |
| Individual absolute forecast error | DQ −39.13; t −2.26; adjusted R² .087; N 31,202 | DQ −36.14842; SE 40.17535; t −0.90; p .379; adjusted R² .0624; N 10,860 (10,865 complete cases) |

The native results use the two-way clustered inference shown above. `reghdfe` drops three DISP and five MAE singleton observations. Its two-way covariance adjustment is reported because the covariance matrix is non-positive-semidefinite; individual DQ tests remain available, while an omnibus F statistic is not.

The local industry-screened panel is observed only in 1982–2011, with 19 rows across 1982–1986 and none in 1976–1981. Primary DISP has estimation support in 1984–2011; primary MAE has support in 1984–1998, 2004, and 2007–2011. The paper’s sample period and N remain comparison targets. The observed evidence does not identify the authors’ data vintage as the cause of the N difference.

The article’s narrative and equation place forecast snapshots in year t+1, while the Table 4 note says year t for the same target. The primary specification follows the narrative/equation (FPI 1, gaps 0–11); the separately labelled year-t alternative uses FPI 2, gaps 12–23. The alternative has N=34,828 for DISP (DQ −168.215, p=.078) and N=11,549 for individual |FE| (DQ −17.82878, p=.828). On paired support, primary and alternative estimates use 33,340 DISP and 9,470 |FE| observations in each window, with zero membership differences. The partial DQ totals and the shorter local forecast coverage qualify interpretation of both baseline estimates.

## Portable output review

I checked `table4_primary`, `table4_timing_alternative`, `timing_common_support`, `summary_match_sensitivity`, and the seven descriptive table stems in CSV, Markdown, RTF and TeX. Row widths, labels, coefficients, p values, observation counts and fit statistics agree across formats. The seven descriptive tables report the native estimation-sample N. The saved TeX validation records 11 rendered pages and no compilation warnings. Both notebooks are valid JSON without embedded execution output; the Stata notebook’s analysis cell matches `stata_run.do`. Portable sources and documentation use relative paths or the approved environment locator and contain no local machine paths. The design describes locally generated diagnostics without dangling file references.

No unresolved implementation defect remains. The results are a best-effort independent reconstruction with the data-vintage, coverage, timing, group-total and forecast-definition limits stated above.
