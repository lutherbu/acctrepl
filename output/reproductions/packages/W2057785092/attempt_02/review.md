# Independent review

## Paper and targets

This review covers the six Table 4 forecast regressions in Berger and Hann, “The Impact of SFAS No. 131 on Information and Monitoring,” *Journal of Accounting Research* 41(2), 2003, DOI 10.1111/1475-679x.00100. I checked the original PDF, including the data section and Table 1 (PDF pp. 10, 14–15), variable definitions (p. 19), the DIF definition and forecast discussion (pp. 25–29), and the Appendix B mechanics (pp. 58–59).

## Corrections made

The initial-sample paragraph requires at least $20 million of firm sales. The year for this target-firm screen is not stated. Table 1 describes segment counts for the lag adoption year but does not assign the sales minimum to a fiscal year. The reconstruction now infers a lag-FYE `COMP.FUNDA.SALE >= 20` primary screen because both segment vectors used in the Table 4 forecasts describe that lag year. Both lag-FYE and adoption-FYE sales values and flags remain on the event roster. The adoption-FYE-only and both-FYEs screens are reported separately; the target-firm rule is kept distinct from Appendix B’s peer eligibility rule.

The pre-screen paired roster has 176 events. Sales are present at both FYE dates for all 176 and none is exactly $20 million. The lag screen retains 146 events, the adoption-only screen 143, and the both-FYEs screen 141. Five events pass only the lag screen and two pass only the adoption screen. Among pooled estimation support, EPS N is 75 / 76 / 75 under lag / adoption-only / both-year screens; sales N is 38 / 38 / 38. Exact mask checks show the both-year EPS and sales memberships equal the primary memberships, and the sales adoption-only membership also equals the primary membership. Adoption-only EPS has one additional event.

An earlier SAS split-basis diagnostic used a 0.01-cent threshold while labelling the count “over one cent.” It now uses a strict greater-than-one-cent cutoff and guards both means against missingness. The final lag-screened SAS and Stata summaries agree on 75 pooled EPS events, 572 matched detail rows, five event-mean gaps over one cent, and zero such gaps among literal DIF events.

The baseline and sensitivity notebooks now filter every relevant fit to the primary lag-FYE screen. Seven missing e(sample)-specific descriptive sets for the DIF-reporting, strict-SIC, and symmetric-sales fits were added, along with descriptive sets for both adoption-only screen fits. The adoption-only screen is an explicit variant; model observations without actuals remain eligible.

## Sample construction and definitions

The cohort is the first mandatory adoption, with a lag FYE in 15 December 1997–14 December 1998. Annual pairs use consecutive Compustat FYEAR values, but calendar adoption year is kept separately from FYEAR. The original and restated segment data are both for the lag fiscal year: the original BUSSEG vintage has `DATADATE=lagdt, SRCDATE=lagdt`; the restated vintage has `DATADATE=lagdt, SRCDATE=addt`. The exact first adoption-year 10-K determines the restated vintage. Event IDs are row-order ordinals and can vary across independent builds; `GVKEY`, lag FYE, and adoption FYE identify observations across runs.

The segment completeness and one-percent restatement screens are applied to both sales and operating-profit sums, with the restated sum as denominator. The 176-row pre-size-screen candidate roster contains 167 strict-SIC pairs and nine additional corporate/other pairs. The Appendix B exception uses a whole-name match to CORP, CORPORATE, OTHER, or OTHERS only when segment SIC is absent, with the stated constant-growth convention. The primary lag-size panel has 137 strict-SIC and nine named-exception pairs. No broader unallocated or elimination names are used.

No partial segment totals enter the forecast construction: both vintages must have complete SALES and OPS by distinct segment ID, and both one-percent tests use the full restated total as denominator. The paper's one-sided `SALEDEV <= .05` rule is primary; a symmetric cutoff is shown separately. The signed EARNDEV denominator and Appendix B loss branches are retained, while zero segment-profit denominators are unavailable rather than set to zero. Thirty of the 176 pre-size strict-SIC pairs have negative segment-profit sums, so the sign convention is material.

The p. 10 target-firm timing remains an inference because the paper does not date the $20 million minimum. The reported lag-year segment table is the timing cue; it does not establish that the authors measured firm sales at lag FYE. The three screen results above make the implication of that choice visible.

Mechanical sales and earnings forecasts and their analyst comparands use cents per lag-year share. Table 3 specifies a per-share-times-100 measure, and the Table 4 sales discussion of a one-dollar change and 90-cent response is consistent with equal units on both sides. Aggregate sales in USD millions are divided by positive lag-FYE shares in millions and multiplied by 100. The raw EPS sensitivity is placed on a dated lag-share basis using the observed CRSP split factors; the unadjusted feed is kept separate from the adjusted baseline.

AEF and ARF use annual FPI=1 target-year detail observations in the 180-day calendar window after the last SFAS 14 10-K, with date-valid I/B/E/S–CRSP and CCM links. All eligible forecast rows have explicit USD report-currency evidence; estimate CURR is blank, so a blank is never treated as USD. Explicit conflicts would exclude an observation. Annual actual currency and matches are descriptive only; actual availability does not determine forecast eligibility. In the primary pooled supports, matched actuals are available for 72/75 EPS events and 37/38 sales events.

## DIF rule, estimability, and estimates

The rotated Table 4 caption defines different-MF observations by unequal mechanical forecasts. The primary flags use that literal numerical difference with a small scale-relative tolerance for floating-point accumulation. The pooled equations include literal DIF cases and only equal-forecast observations with unchanged NSEG and HERF. The paper’s page 25 statement that all numerical forecast differences accompany a reporting change does not hold for every reconstructed case: two EPS and one sales DIF events have no NSEG/HERF change. All three have SIC changes and none has a matched segment-sales or operating-profit amount change. They stay in the literal DIF group and are not moved into the pooled comparison group. The joint raw-difference plus reporting-change sensitivity has one EPS changer and no sales changer.

The four separate-vintage models remain unsupported. Each EPS column has N=3 and design rank 3 of 4 because volatility is omitted for collinearity, leaving zero residual degrees of freedom. Each sales column has N=1, with a rank ceiling of 1/4; native Stata returns insufficient observations, r(2001). No slope inference is reported for these four targets. Independent native checks reproduce both EPS failures and both sales failures.

The two pooled fits are supported by the observed data:

| Outcome | N | Rank | Residual df | MF14 slope (two-sided p) | MF14 × DIF (two-sided p) | R-squared | Adjusted R-squared |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Analyst EPS | 75 | 5 | 70 | −0.060 (.878) | −0.341 (.864) | .022 | −.034 |
| Analyst sales | 38 | 5 | 33 | 0.943 (<.001) | −0.130 (.688) | .973 | .969 |

The paper prints N values of 432, 432, 1,966, 235, 235, and 1,014 and adjusted R-squared values of .57, .57, .51, .76, .78, and .74 for columns 2–7. Its pooled EPS slopes are .24 and −.01; its pooled sales slopes are 1.20 and −.23. Table 4 does not identify the estimator, covariance correction, or parenthetical statistic family. The reconstruction reports conventional OLS and two-sided t p-values without treating the printed parentheses as a known statistic family. The stated Vuong comparisons are not recreated because the required likelihood procedure is unspecified.

The three EPS DIF observations retain pooled interaction support under leave-one-DIF-out checks; maximum leverage is 0.782 and the minimum residual df is 69. The sole sales DIF event has leverage 1.000, and removing it eliminates interaction identification. This makes the sales interaction estimate fragile despite the high sales R-squared.

## Basis and sensitivity checks

On the same 75 pooled EPS events, adjusted `IBES.DET_EPSUS` and supplemental unadjusted `IBES.DETU_EPSUS` records matched by event, ticker, analyst, estimator, forecast period, and issue times produce 572 paired forecast rows. Five event means differ by more than one cent after the documented basis conversions, none in the DIF group. The adjusted baseline coefficient pair is −0.060 / −0.341. The unadjusted feed converted by announcement-month factors gives 0.179 / −0.024; using activation-month factors gives 0.179 / −0.024. The raw-basis R-squared is .711 for announcement and .710 for activation, against .022 for the adjusted baseline. One adjusted event mean is 10,000 cents versus 50 cents in the paired unadjusted announcement-basis feed. All three observed CRSP factors for that event are one. It contributes 98.37541% of squared adjusted event means; the unadjusted paired event-mean maximum is 468 cents. The available evidence does not resolve this single extreme adjusted observation, so neither feed is manually changed or trimmed.

Other prespecified results use the primary target-firm screen:

- All-update and latest-per-analyst EPS estimates both have N=76, with forecast slopes −0.060 (p=.878) and −0.046 (p=.906). The sales versions both have N=40, with slopes .947 and .942 (both p<.001).
- Fixed-SIC2 growth results have N=75 for EPS (narrowest-tier slope −.061, p=.876; fixed-SIC2 slope −.073, p=.853) and N=39 for sales (narrowest-tier .948; fixed-SIC2 .989; both p<.001).
- On N=76, the absolute-denominator EPS alternative has slope −.158 (p=.714), compared with −.060 (p=.878) under the signed denominator. The NI numerator alternative is −.062 (p=.872), compared with −.060 (p=.878) under IB.
- The strict-SIC pooled EPS result has N=74 and interaction −.198 (p=.962), compared with N=75 and −.341 (p=.864) for the named exception.
- The symmetric sales-deviation cutoff has N=37, slope .949 (p<.001), and interaction −.131 (p=.679), compared with N=38, .943 (p<.001), and −.130 (p=.688) under the one-sided cutoff.
- Adoption-FYE-only pooled EPS has N=76, slope −.061, and interaction −.341. Its sales support and estimates are exactly those of the lag-FYE screen. The both-FYEs screen is observation-by-observation identical to the lag-screened support for both pooled equations.

## Independent checks and replay

Independent checks verified the dated screen flags, sample masks, and design ranks; the Table 4 pooled coefficient tables; the blocked native fits; the adjusted/raw EPS pairing; every fit-specific descriptive panel; and all exported estimates, p-values, stars, N, degrees of freedom, and R-squared values. The official registered run completed all 15 Stata cells. Its tables comprise 41 stems in CSV, Markdown, RTF, and TeX, or 164 files.

I replayed a fresh writable copy of the build and notebook with empty output directories, the local licensed catalog bindings, and direct SAS and Stata batch commands, without the registration runner. All 15 Stata cells completed with no error markers. All 164 exported files matched the registered outputs byte for byte. The SAS-to-Stata handoff was 176 × 97. After aligning rows by GVKEY and the two fiscal dates, all 16,896 non-ordinal values, variable labels, value labels, and storage dtypes matched; the largest numeric difference was zero in this replay.

## Remaining limitations

The final reconstruction uses only the observed local overlap, so its supported pooled samples (N=75 and N=38) are much smaller than the published Table 4 samples. The local ex-ante industry outlook rates used by the authors are unavailable; Appendix B’s ex-post median realized peer-growth method is used and clearly labelled as such. Local forecast CURR fields are blank, leaving report-currency verification important. The adjusted versus unadjusted EPS basis discrepancy remains unresolved. Table 4’s estimator and inferential statistic labels are unspecified, and its Vuong calculation cannot be uniquely reproduced. The evidence supports the two pooled best-effort estimates and the four explicit non-estimability findings, not the published sample size or a uniquely identified replication of the original inference.
