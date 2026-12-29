# Original-period reconstruction design

## Scope and source evidence

This attempt estimates the three full-control pooled regressions in Table 4: Panel B RPOJ, Panel C RIV1, and Panel D RIV2. The paper specifies an I/B/E/S sample from 1984–1998 (printed pp. 407–409) and June 30 formation dates. The sample screen is at least five annual FY1 analysts, market equity of at least USD 100 million, CRSP daily and monthly return support, Compustat annual data, positive EPS1 and EPS2, and available five-year or long-term growth. The models use pooled regressions (Table 4, printed pp. 414–415). The paper does not name a different estimator or a covariance correction, so the analysis uses pooled OLS with an intercept and conventional standard errors.

Table 4 prints four coefficient rows in each panel even though its note summarizes three sets of controls. This assignment reconstructs the final full-control row in each of Panels B–D, with EARNVAR, beta, UNSYST, leverage, size, LTG, book-to-market, and prior-year RPIND.

The source comparison shows two incompatible published counts: the annual counts in Table 1 and Table 3 sum to 15,585, while Table 4 states 15,872. The 287-observation discrepancy is preserved as a reported discrepancy, not a screen. The Table 4 full-row comparison targets are:

| Term | RPOJ | RIV1 | RIV2 |
| --- | ---: | ---: | ---: |
| Intercept | 1.23 | 0.10 | 0.08 |
| Beta | 0.10 | 0.20 | 0.04 |
| UNSYST | 28.92 | 45.50 | 27.09 |
| EARNVAR | 0.31 | -0.03 | -0.04 |
| ln(D/M) | 1.14 | 0.58 | 0.62 |
| ln(M) | 0.02 | 0.02 | 0.05 |
| LTG | 10.43 | 4.43 | 2.47 |
| ln(B/M) | 0.95 | 1.89 | 1.59 |
| RPIND | 0.44 | 0.79 | 0.81 |
| Adjusted R-squared (%) | 28.6 | 48.0 | 53.8 |

The paper presents t-statistics in parentheses. The assigned notebook template presents p-values in parentheses, so the exports follow the template and benchmark checks compare coefficient and fit statistics at printed precision.

## Baseline results and benchmark differences

| Term | RPOJ paper | RPOJ build | RIV1 paper | RIV1 build | RIV2 paper | RIV2 build |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Intercept | 1.23 | 0.926 | 0.10 | -0.429 | 0.08 | 0.158 |
| Beta | 0.10 | 0.352 | 0.20 | 0.339 | 0.04 | 0.122 |
| UNSYST | 28.92 | 58.987 | 45.50 | 49.684 | 27.09 | 17.937 |
| EARNVAR | 0.31 | 0.485 | -0.03 | -0.271 | -0.04 | -0.220 |
| ln(D/M) | 1.14 | 0.235 | 0.58 | 0.100 | 0.62 | 0.129 |
| ln(M) | 0.02 | 0.087 | 0.02 | 0.221 | 0.05 | 0.189 |
| LTG | 10.43 | 8.599 | 4.43 | 11.914 | 2.47 | 8.868 |
| ln(B/M) | 0.95 | 1.100 | 1.89 | 3.612 | 1.59 | 3.330 |
| RPIND | 0.44 | 0.464 | 0.79 | 0.625 | 0.81 | 0.615 |
| N | 15,872 | 12,938 | 15,872 | 13,242 | 15,872 | 13,242 |
| Adjusted R-squared | 0.286 | 0.301 | 0.480 | 0.517 | 0.538 | 0.582 |

The coefficient signs match the paper for the displayed controls. Magnitudes remain different: EARNVAR and size are about nine and eleven times the printed values in the RIV1 fit, and the debt-to-market coefficients are substantially smaller in all three. Adjusted fit exceeds the printed values by 1.5 (RPOJ), 3.7 (RIV1) and 4.4 (RIV2) percentage points. Table 4's published N exceeds this build by 2,934 RPOJ rows and 2,630 RIV rows. These are reconciliation gaps, not tuning targets.

The main factor was estimated on 14,457 complete 1984–1998 observations. Its positive loadings are 0.882 (logged MAE), 0.816 (logged EPS variation), and 0.605 (logged dispersion), and it explains 60.3% of standardized component variance. The paper reports 0.95, 0.90, 0.80 and more than 65%; the difference is retained.

Construction diagnostics on the 1983–1998 panel show 23,023 pre-CCM rows, 22,876 unique post-link candidates, and 21,869 rows in the 1984–1998 outcome panel. Among these 21,869, 577 FY1 periods had ended before STATPERS; 203 had an exact same-period actual public by June. The forward-FY1 sensitivity has N=12,625/12,926/12,926, while excluding already-announced FY1 outcomes has N=12,830/13,133/13,133. The current June raw/adjusted factor was verified on 21,858 rows; 240 passed the disclosed conflict flag, and the conflict-exclusion sensitivity has N=12,839/13,141/13,141. The five-year strict observed-I/B/E/S-date support is 10,944, compared with 14,457 usable EARNVAR rows when a unique exact-date Compustat Q4 RDQ proxy fills only a missing announcement date. The same-ticker rule is applied to all five history endpoints. Before complete-case controls, the outcome panel has 20,578 OJ premiums and 20,705 RIV1/RIV2 premiums; all retained RIV outcomes are bracketed interior roots with no bound hits. Four candidate book/EPS0 date gaps exceed 12 months; dates, fiscal-year fields and the alignment flag are retained for review.

Selected one-definition sensitivities are summarized here. The full coefficient tables are in `tables/`.

| Specification | N (RPOJ/RIV1/RIV2) | Adjusted R-squared (RPOJ/RIV1/RIV2) |
| --- | --- | --- |
| Baseline | 12,938 / 13,242 / 13,242 | 0.301 / 0.517 / 0.582 |
| Residual variance instead of SD | 12,938 / 13,242 / 13,242 | 0.300 / 0.517 / 0.583 |
| Leave-one-out RPIND | 11,731 / 12,159 / 12,159 | 0.295 / 0.532 / 0.599 |
| ln(1+D/M), including zero debt | 13,703 / 14,011 / 14,011 | 0.298 / 0.550 / 0.620 |
| Signed-mean CV | 12,514 / 12,800 / 12,800 | 0.299 / 0.531 / 0.595 |
| Raw dispersion factor | 12,938 / 13,242 / 13,242 | 0.301 / 0.517 / 0.582 |
| Raw STATPERS EPS valuation basis | 12,938 / 13,242 / 13,242 | 0.295 / 0.510 / 0.577 |


The frozen preparation assigns the local annual Compustat, CRSP daily/monthly stock and index, dated CCM and CRSP name history, I/B/E/S adjusted and unadjusted EPS summaries, WRDS I/B/E/S–CRSP links, FRB daily rates, and accepted Fama–French 48 SIC map. The build also reads supplementary local `COMP.FUNDQ` through the read-only `comp` library at `ACCTREPL_SAS_ROOT/comp/d_na/fundq.sas7bdat`; quarterly Compustat is not a prepared-file binding in the frozen work item. The build reads only `GVKEY`, `DATADATE`, `FQTR`, `RDQ`, `INDFMT`, `DATAFMT`, `CONSOL`, `POPSRC`, and `CURCDQ` for 1977–1998. It retains fourth-quarter domestic standard industrial consolidated USD rows with nonmissing `RDQ` after `DATADATE`, then counts eligible rows at the exact `(GVKEY, DATADATE)` grain. For five-year EARNVAR histories, a unique exact issuer/fiscal-end Q4 `RDQ` is used only if I/B/E/S `ANNDATS_ACT` is missing; the date determines whether the unchanged I/B/E/S actual was public by June 30. For historical ROE medians, a unique matching Q4 `RDQ` supplies an annual availability date; otherwise the construction applies its stated four-month-after-year-end convention. FUNDQ earnings never replace I/B/E/S actuals or forecasts. RDQ is a date proxy and can differ from an I/B/E/S announcement date; an assigned preflight check found 302 exact dates among 1,121 1983 matched pairs and 1,091 within seven days. The exact source name is included in `submission.json` `source_datasets` so the runner fingerprints this supplementary input. The original annual accounting sample is restricted to domestic standard industrial consolidated rows. The map is the accepted 1997-vintage map; a separately verified historical map vintage is unavailable.

## Sample and measurement choices

The build keeps a current formation observation only when the latest June I/B/E/S snapshot supplies unique primary US annual FPI 1 and FPI 2 summaries and a same-ticker, same-STATPERS FPI 0 long-term-growth summary. It requires a unique dated I/B/E/S-to-CRSP security link and one dated CCM company link. It chooses June monthly CRSP price and shares and requires nonzero price, positive shares, and market equity of at least USD 100 million. CRSP `SHROUT` is thousands, so price × `SHROUT` / 1,000 is USD millions for the threshold. The registered build prints cumulative candidate counts by year, pre-CCM versus post-CCM counts, ambiguous-link losses, ended-FY1 timing, FPI1/FPI2 date spacing, adjusted-summary median crosswalk support, outcome availability, and downstream component counts.

I/B/E/S current annual forecasts and forecast dispersion come from the unadjusted US EPS summary. To align them with June price and CRSP shares, the primary basis multiplier is June-end `CFACSHR` divided by the last available `CFACSHR` on or before `STATPERS`. The share factor, rather than the price factor, is supported by the assigned June checks. Raw estimates, the factor ratio, and an unadjusted comparison remain in the private SAS handoff. Historical adjusted I/B/E/S summaries remain on their own summary basis for within-firm historical MAE and EPS variation; no second split adjustment is applied to those histories. The mirror has no ACTUAL fields in STATSUMU, so EPS0 uses the adjusted actual from STATSUM, matched on the current FY1 ticker and a fiscal end strictly before FY1. To convert EPS0 to June shares, the build multiplies it by a same-ticker June raw/adjusted forecast factor from exact matched FPI1 and FPI2 mean pairs (same STATPERS, fiscal endpoints, NUMEST, US primary USD source), then by June-end CFACSHR / June-STATPERS CFACSHR. It selects the ratio from the pair with the larger absolute adjusted mean, records both ratios and the cross-implied raw-mean gap, and flags a conflict when the ratio gap exceeds 5% and the cross-implied mean gap exceeds $0.05. Unverified pairs are unavailable for payout-based valuations; the notebook estimates a separate fit excluding flagged conflicts. This avoids applying a second historical-date share adjustment to adjusted EPS0. A separate private analysis panel leaves current EPS1/EPS2 and the current dispersion on their reported STATPERS basis while retaining June prices and shares; it is labeled a basis-mismatch diagnostic, not an alternative main estimate.

The 10-year Treasury input is the last nonmissing June DGS10 quote, converted from percentage units to a decimal. CAD Compustat amounts are translated at the statement month using the same-month GBP-to-CAD and GBP-to-USD `EXRATM` legs (USD per GBP divided by CAD per GBP). USD statement values pass through unchanged. Missing or ambiguous CAD cross-rate months remain missing.

For OJ, short-term growth is the average of EPS2/EPS1 growth and I/B/E/S LTG; perpetual nominal growth is the 10-year yield less 3 percentage points. The payout ratio is DVC/EPS0 for positive EPS0 and DVC/(6% of assets) otherwise, bounded to [0,1]. RPOJ is the implied return minus the risk-free rate, in percentage points. The equation is evaluated only with positive EPS forecasts, positive price, and complete payout and rate inputs.

For RIV, the forecast start date is the FPI1 fiscal year-end. The build selects annual common equity strictly before that date, with the paper’s four-month reporting-availability rule. It selects the latest I/B/E/S actual with a fiscal end strictly before FPI1 and public by June. The dividend and asset inputs used for payout must match that actual’s exact fiscal end. If its book value is available, that period’s book value is B0; if it falls in the announcement-to-month-plus-four interval, B0 is rolled from the immediately preceding Compustat fiscal year using EPS0 less same-period dividends, requiring a consecutive fiscal year and unchanged fiscal-year-end month. Unmatched fiscal ends, fiscal-year changes, or stale book gaps leave RIV unsupported. This keeps EPS0, dividends, and beginning book value on the same side of the FY1 forecast boundary. RIV uses EPS1, EPS2, and EPS3 = EPS2 × (1+LTG), then a straight-line ROE fade from year 3 to the industry target for years 4–12. The present value includes residual income through year 12 and a terminal perpetuity of year-12 residual income at year 12. A positive-rate root is retained only when the price residual changes sign over the [0.0001, 2] rate bracket and the solved interior root passes the explicit price-residual tolerance. RIV1’s industry target is the moving median of nonnegative prior ROEs; RIV2 uses all prior ROEs and bounds its target between the risk-free rate and 20%.

Historical ROE is income before extraordinary items divided by prior-year common equity, matching firm, consecutive fiscal-year number, fiscal-year-end month, currency, and a positive lagged equity denominator. The latest available annual peer observation is dated by a unique matching Q4 `RDQ` when present; otherwise the build uses the documented four-month-after-year-end proxy to keep future accounting out of the June target. Historical peer industry is assigned from valid Compustat SICH and otherwise from unique date-effective CRSP name SIC through CCM. The build preserves source and overlap diagnostics. The shared check finds sparse historical SICH in 1983–1984 and SIC2 disagreements in 1987, so fallback influence and vintage uncertainty are material. A SICH-only alternative would reduce early peer coverage and is not used to force sample agreement; model estimates are reported with this historical-source limitation.

The risk controls are constructed as follows:

- Beta is the market-model coefficient from the preceding 60 monthly firm and CRSP value-weighted returns; it is clipped to [0.2,4].
- UNSYST is the standard deviation of the residuals from the daily market model over the preceding 365 days, on decimal returns. The text (PDF p. 6) calls the measure the variance of the residuals, but the paper reports its mean as 0.019 (PDF p. 21). In this build the standard deviation averages 0.018 in the estimation sample and the variance less than 0.001, so only the standard deviation fits the reported level. The choice rests on that descriptive statistic, not on the regression coefficients. The residual variance is a separate sensitivity.
- EARNVAR estimates the principal first factor from complete 1984–1998 model-period components and applies those same scoring coefficients to complete 1983 support used only to form 1984 lagged RPIND. It uses logged MAE, EPS variation, and current dispersion. MAE is the five-year sum of absolute forecast errors divided by the five-year sum of absolute actual EPS, requiring five exact fiscal-end matches and actuals public by the June cutoff. The main EPS variation is standard deviation divided by mean absolute EPS; a positive signed-mean CV is an alternative. Each logged component must be positive. For a missing I/B/E/S actual-announcement date only, supplementary `COMP.FUNDQ` can provide a unique exact `(GVKEY, DATADATE)` Q4 `RDQ` after statement end as the date proxy; actual earnings remain the I/B/E/S amount. Strict observed I/B/E/S dates are counted separately. Because prior-June and latest-pre-year-end summary choices differ materially in the preflight checks, the build uses the latest annual summary before each fiscal period end and reports the strict-date and RDQ-proxy support.
- `ln(D/M)` uses positive long-term debt divided by USD market equity; zero-debt cases are counted because the source does not define a log-zero substitution. `ln(1+D/M)` is estimated as a separately labeled support-changing alternative. `ln(M)` uses market equity in USD millions, `ln(B/M)` uses common equity over market equity, and LTG is decimal. Debt and market equity in `ln(D/M)` are both in USD millions.
- RPIND is the prior formation year’s mean implied risk premium among firms in the same FF48 industry. The build also retains a leave-one-out prior-industry mean sensitivity. Industry means are model-specific because each dependent risk premium can have different availability.

## Estimation and variants

Each baseline uses its own complete-case flag with all eight Table 4 controls and its corresponding dependent variable. No model is calibrated to the published coefficients or N. The notebook also exports descriptive statistics on each model’s actual complete-case sample.

The three descriptive exports use compact labels. `pp` means percentage points; `ME` is market equity; `LTD` is long-term debt; and `BE` is common book equity. The RPOJ/RIV1/RIV2 premiums and model-specific prior-year FF48 industry means are in percentage points. Beta is unitless. `UNSYST daily SD (dec. ret.)` is the preceding-year daily market-model residual standard deviation, in decimal returns. `EARNVAR factor score` is the estimated first factor of the logged components. `ln(LTD/ME)` uses long-term debt and market equity in USD millions; `ln(ME USD mn)` is the natural log of June market equity in USD millions; and `ln(BE/ME)` is the natural log of common book equity over market equity. `LTG (decimal)` is the annualized I/B/E/S long-term growth estimate converted to decimal units. These shortened labels do not change variable construction or sample membership.

The notebook uses the Stata `estout` package through `estpost` for descriptive tables and `esttab` for regression exports. It has no other community ado dependency or notebook-local `adopath` requirement.

The notebook reports separate one-definition-at-a-time sensitivities: residual variance in place of residual SD; a leave-one-out prior-industry mean; `ln(1+D/M)` including zero-debt observations where other values are complete; the positive signed-mean EPS coefficient-of-variation factor, and a raw-dispersion factor. A separate raw-forecast valuation panel isolates the effect of leaving EPS1/EPS2 on the STATPERS share basis while keeping all other baseline regressors. These variants can change sample support where the changed input is unavailable. The FY1 timing cells report a forward-period-only fit and a stricter fit that also removes forecasts whose same-period actual had been announced by June 30. A further pair-consistency sensitivity excludes June raw/adjusted factors with a cross-pair conflict. The paper’s I/B/E/S announcement-update discussion motivates showing these counts and estimates without choosing the sample to match a target. Their N values are read alongside the baseline rather than interpreted as the same sample.

## Replay

Restore the registered attempt’s assigned input files and the accepted FF48 map in the environment bindings named in `work_item.json`. Set `ACCTREPL_SAS_ROOT` to the read-only local base containing the declared SAS sources, including supplementary `comp/d_na/fundq.sas7bdat`; FUNDQ is declared in `source_datasets` but has no assigned per-file input ID in the frozen preparation. From the repository’s `git/` directory, run the registered helper’s `sync`, `validate`, and `run --stage all` commands for this attempt, with the native SAS environment specified in the assignment instructions; then run `validate --with-results`. SAS data preparation feeds the runner’s `data/reg.dta` conversion. Each notebook cell independently opens that file. Raw input observations and full native logs remain private; the portable estimate tables contain only aggregate results.

## Changes in attempt 4 (2026-12-29)

1. UNSYST is now the residual standard deviation instead of the variance, for the reason given above.
2. The baseline cell had assigned the three industry premiums one after another before estimating, so the RPOJ and RIV1 regressions used the RIV2 industry premium. Each regression now uses its own. The sensitivity cells were already right.

Both changes were made after earlier estimates were known. The SAS build and the data are unchanged.
