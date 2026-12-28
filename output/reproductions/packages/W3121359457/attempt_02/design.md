# Design and reconstruction notes

## Source and target

The baseline is Table 5, equations (4) and (5), in Kasznik and McNichols, “Does Meeting Earnings Expectations Matter? Evidence from Analyst Forecast Revisions and Share Prices,” *Journal of Accounting Research*, 2002, pp. 26–27 (PDF pp. 26–27; DOI 10.1111/1475-679x.00069). The paper says the equations are jointly estimated using Mishkin’s methodology and compares the two MEET coefficients by an LR test, but does not identify the precise estimator. This attempt uses a transparent joint Gaussian SEM with correlated equation errors and a one-restriction nested SEM LR test. It is a best-effort estimator reconstruction; its likelihood and p-value are not claimed to reproduce the authors’ unidentified implementation.

The paper does not state that forecasts must be `PDF='P'`. For each annual EPS target and FPI=0 LTG series, the baseline selects the source basis (`PDF='P'` or `'D'`) with the largest number of distinct eligible analyst-estimator pairs, choosing P if counts tie. It averages only records from that one basis. A primary-only construction is retained as a common-row sensitivity. ACT_EPSUS has no PDF field, so annual realized EPS uses the dated USD annual ACT record.

The paper says on p. 16 that it uses I/B/E/S-adjusted realized EPS0–EPS3 to account for stock splits and dividends. The main construction instead uses the exact matched raw annual actual and detailed forecast records and bridges them with dated CRSP `CFACSHR`. It puts each annual actual and its pre-announcement consensus into that event's own share unit for the half-cent MEET cutoff. For the valuation system, current Compustat book value and CRSP price, future forecasts, future actuals, and projected EPS3 are all expressed in the current t-announcement share unit. This retains the paper's split-aware purpose and stated dollar cutoff while making the common share unit explicit; the provider-adjusted route is reported as a common-row sensitivity because its paired diagnostics do not support assuming it shares the CRSP/Compustat unit. The build retains exact matched source rows, factor dates, adjusted/raw and adjusted/CRSP factor ratios, Compustat/CRSP share-count ratios at fiscal close, threshold crossings, and half-cent recodings before and after the stated 1e-7 rounding.

## Inputs and periods

`build.sas` reads only the eleven work-item inputs: COMP.FUNDA; IBES.STATSUM_EPSUS, DET_EPSUS, DETU_EPSUS, ACT_EPSUS, and ACTU_EPSUS; CRSP.DSF, DSI, and CCMXPF_LINKTABLE; WRDSAPPS.IBCRSPHIST; and FRB.RATES_DAILY. Source SAS libraries are read-only. The prepared detail and actual raw products are used only for the matched share-basis diagnostics and variant; summary forecasts are a comparison product, while the Table 5 forecast series comes from detailed records as its note specifies.

Current fiscal years are Compustat `FYEAR` 1986–1993, matched to a unique dated annual `DATADATE` and annual I/B/E/S actual period end. I/B/E/S actual histories run through fiscal periods ending in 1996, including their calendar 1997 announcement dates. The build maps actual announcements through a unique score 0–2 IBCRSPHIST link and a dated primary/common CCM link. Duplicate or ambiguous links and conflicting actual values are excluded and counted. The annual I/B/E/S period sequence must have consecutive year-length periods; for the valuation outcome the same PERMNO must be present from t through t+3. A current sample row also needs matched t+1/t+2 forecasts, an FPI=0 LTG record, the required lagged surprises, accounting history, a 250-trading-day beta, and market inputs. These are construction screens, never target sample sizes.

For current and lagged MEET inputs, each distinct eligible analyst-estimator pair is counted within P and D basis, and the dominant basis for that actual event is selected before averaging. Within it, the closest qualifying record strictly before the actual announcement and inside the preceding 90 days is used. The record must be activated by the announcement, target the exact annual period (`FPEDATS=PENDS`), be USD on `REPORT_CURR`, and have compatible dated security/CUSIP evidence. Conflicting exact timestamp ties are excluded. Post-announcement t+1/t+2 estimates use the first qualifying issue after the current announcement within 90 days for each exact future annual target; the estimate must be active by its issue timestamp. Its dominant P/D basis is selected independently for each target. LTG is also selected independently after the current announcement, with its own dominant basis; FPI=0 has no target `FPEDATS` and is never joined on one. LTG is recorded in percentage points and divided by 100 in the literal Table 5 construction.

MEET uses the signed actual-minus-pre-consensus difference rounded to $0.0000001 before the inclusive −$0.005 comparison. MEET1 covers the current year in 1986–1993; MEET2 requires current and preceding annual surprises in 1987–1993; MEET3 requires current and two preceding annual surprises in 1988–1993. Missing records remain missing, not misses.

For the primary t-announcement-share-unit baseline, Compustat BVE is `CEQ/CSHO`, with `CSHO` in millions and `CEQ` in millions of dollars, multiplied by the t-announcement CRSP share factor divided by the fiscal-close factor. Price is the absolute CRSP daily price on the last trading session in the calendar month three months after the Compustat fiscal close, translated from its quote-date factor into the t-announcement factor. Each future EPS forecast is bridged from its forecast-date factor into the current event factor; realized EPS1–EPS3 are bridged from each actual announcement-date factor into that same current event factor. The forecast and actual values used for each historical MEET cutoff remain in the corresponding year's own event-date share unit. Fiscal-close factors use the last CRSP observation on or before the close. The build compares Compustat millions of shares with CRSP thousands of shares and records the quote and factor dates. The price-date sensitivity uses the first CRSP session on or after the exact three-month anniversary and converts it to the same t-announcement unit.

Payout is the average of the three preceding annual dividend-to-income ratios. The primary denominator is NI and the primary numerator is DVC. For a negative income value only, the denominator is replaced with 0.06×AT. A zero or missing income value, missing assets for a negative-income replacement, or missing dividend leaves that annual ratio missing; the primary payout requires all three years. USD-compatible statements are required in each year because the final BVE and I/B/E/S/CRSP values are dollar per share. The variants switch NI to IB and DVC to DVT one at a time on their common nonmissing rows.

The cost of equity is `max(rf, rf + 0.076×beta)`. The market window is the 250 most recent prior CRSP.DSI trading sessions before the current announcement, excluding the announcement date. The firm DSF is then intersected with those exact dates. A beta is retained only when all 250 sessions have paired nonmissing firm and value-weighted market returns, with full-rank slope and 248 residual degrees of freedom. This does not backfill an incomplete window with older firm-return dates. `rf` is the last nonmissing DGS10 value on or before fiscal close, converted from percent to decimal. No second market adjustment is applied. The sensitivity uses the average DGS10 in the fiscal-close calendar month (December for a December close).

The paper’s p. 27 wording defines AF3 as LTG times AF2, so the primary t+3 projected forecast is `AF2×LTG/100`, with both inputs in the current t-announcement share unit. The distinct growth-level interpretation `AF2×(1+LTG/100)` is retained as a common-row variant. For each model, projected B1/B2 roll current book forward with `EPS×(1−payout)`; ACTPVINC rolls B1/B2 again from realized EPS1 and EPS2, and includes realized EPS3 in the terminal abnormal earnings term. SAS retains these raw-unit components and reports both projected and realized B1/B2 distributions by MEET group for direct readback.

## Estimation and comparison

The three primary cells estimate the paired equations in one documented dollar-per-share unit (t-announcement share units) on the common complete-case sample per MEET definition. The reported sample sizes are construction results, not targets. Each historical MEET threshold uses that year's own event-date share unit; the valuation price, book value, PVINCOME, and ACTPVINC use the current t-announcement unit:

- `price = γ0 + γ1×bve + γ2×pvincome + γ3×meet`
- `actpvinc = λ0 + λ1×pvincome + λ2×meet`

Stata’s built-in `sem` allows correlated residuals. Each restricted comparison constrains only `γ3=λ2`; the reported LR is the nested unrestricted-versus-restricted SEM likelihood test with one degree of freedom. The task’s three paired LR tests are kept separate from any Wald test or separate equation OLS check. `estat eqgof`, the SEM model output, and native equation OLS adjusted R² remain visible in the execution log. OLS checks calculate observed and fitted outcome means by MEET group on the exact same rows. Their role is to check sample identities and compare the paper’s Table 2 group means with the reconstructed fit, not to replace joint inference.

The printed benchmarks are Table 5 N=7,305/4,841/3,373; Equation 4 MEET coefficients 0.91/1.19/1.92; Equation 5 MEET coefficients 0.81/0.62/0.18; equation adjusted R² 0.57/0.56/0.55 and 0.45/0.53/0.60; and paired LR statistics 0.15/2.38/16.30 with printed p-values 0.699/0.122/0.001. These are comparison targets only. The chi-square(1) tail probability implied by 16.30 is about 0.000054; the printed 0.001 can be a floor. The original Table 2 group means are checked directly and are not imposed as filters.

Variants use exactly common rows for baseline and alternative estimates and change one choice at a time: t+3 growth-level EPS; IB in place of NI; DVT in place of DVC; the provider-adjusted I/B/E/S basis in place of the announcement-date CRSP-factor basis; primary-only P forecasts and LTG in the same event-date units; first CRSP session on or after the exact three-month price anniversary versus the month’s last trading day; and fiscal-month average versus last-known DGS10. Each variant table puts the raw event-unit baseline and alternative systems side by side under the same equation names. SAS reports missingness, dominant basis counts, statement/price share agreement, factor dates, and recodings; Stata reports each variant’s paired N and estimates. No specification is changed to improve agreement.

## Native results and checks

The registered SAS and Stata stage-all run returned zero for SAS, the SAS-to-Stata handoff, and all 27 analysis cells. SAS built three unique GVKEY–FYEAR panels; all three raw primary samples passed `raw_ok` and the unrestricted SEMs were full rank. The two LR systems per panel use the same N. The independent native log check rederived each paired LR from the residual covariance determinant and the unrestricted/restricted log likelihoods.

| Panel | N | Firms | Eq. 4 MEET (p) | Eq. 5 MEET (p) | Adjusted R², Eq. 4 / Eq. 5 | Paired LR (p) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| MEET1 | 4,501 | 1,312 | 3.599 (<.001) | 1.487 (<.001) | .450 / .316 | 14.427 (.0001) |
| MEET2 | 3,552 | 1,135 | 4.337 (<.001) | 1.146 (.025) | .437 / .380 | 22.568 (<.001) |
| MEET3 | 2,729 | 964 | 3.124 (<.001) | 0.488 (.448) | .424 / .372 | 9.194 (.0024) |

The printed Table 5 benchmarks are N=7,305/4,841/3,373; Eq. 4 MEET coefficients 0.91/1.19/1.92; Eq. 5 coefficients 0.81/0.62/0.18; adjusted R² of .57/.56/.55 and .45/.53/.60; and LR 0.15/2.38/16.30. This reconstruction has smaller complete-case panels by 2,804/1,289/644 observations and larger Eq. 4 and Eq. 5 MEET slopes in each panel. Its Eq. 5 MEET3 estimate is not distinguishable from zero, and its MEET3 LR is 9.194 rather than 16.30. These are substantive discrepancies; the registered screens and units were not altered to fit the printed values.

Group mean checks are in the native logs. For example, MEET1 price means are 31.807 and 34.618 for MEET=0 and 1, and the fitted SEM means are identical at the printed precision; ACTPVINC means are -2.896 and -0.564 and likewise match their fitted means. The same check passed for MEET2 and MEET3. The output includes the equation-level R², observed and fitted SEM group summaries, and separate OLS group summaries. SAS also reports projected and realized B1/B2 distributions by MEET; the component and direct-history checks found the clean-surplus identities consistent in all three panels.

The main event and valuation units have useful source diagnostics. The SAS path retained 56,380 annual USD ACT rows, 47,108 uniquely linked analyst/security rows, 46,460 dated CCM rows, and 46,458 unique GVKEY-period actual rows before the current Compustat intersection (17,147 unique firm-year candidates). It selected 112,259 pre-announcement analyst rows, 90,792 post-announcement rows, and 12,078 FPI=0 LTG rows. Across 11,863 current-event diagnostic rows, 95.01% of dominant pre-basis selections were P and 4.99% D; post t+1 was 74.72% P, 3.32% D, and 21.96% without a selected basis; post t+2 was 64.24% P, 4.59% D, and 31.16% without one; LTG was 39.83% P, 6.51% D, and 53.66% without one. The common-row P-only panels have N=3,938/3,093/2,364.

Among the 4,499 paired current detailed estimates, the median provider-adjusted/raw forecast ratio was 0.5 while the median CRSP factor ratio was 1.0; the mean provider ratio of 179.8 is driven by a heavy tail. For the 4,501 common valuation rows, the Compustat-to-CRSP share-count ratio has median 1.000; 79.9% of ratios are within 1%, and 91.2% within 5%. The raw event-date bridge changes the current MEET classification relative to the provider-adjusted calculation in 272/294/244 panel rows; 30/25/21 of those changes are at the half-cent boundary. The retained rounding diagnostics separately count 63 adjusted, 45 bridged, and 46 unaligned rows whose classification changes when the 1e-7 rounding is applied. These checks support the explicit units and also show why threshold differences cannot be attributed only to intervening CRSP splits.

The one-choice variant estimates are below. Asterisks and coefficient p-values appear in each linked table. All choices except P-only retain the full panel N. The provider-adjusted sensitivity carries Stata’s “fitted model is not full rank” warning in each of its three panels. Its table column is labeled with the warning; the displayed coefficients and p-values are retained as diagnostics only and are not comparable or interpreted. The warning is absent from all three baseline systems.

| MEET1 variant | N | Eq. 4 MEET | Eq. 5 MEET |
| --- | ---: | ---: | ---: |
| t+3 growth-level EPS | 4,501 | 3.151*** | 1.403*** |
| IB payout denominator | 4,501 | 3.615*** | 1.470*** |
| DVT dividend numerator | 4,501 | 3.629*** | 1.454*** |
| Provider-adjusted basis | 4,501 | rank warning | rank warning |
| Primary-only P series | 3,938 | 3.645*** | 1.667*** |
| Anniversary-date price | 4,501 | 3.599*** | 1.487*** |
| Fiscal-month RF | 4,501 | 3.600*** | 1.486*** |

| MEET2 variant | N | Eq. 4 MEET | Eq. 5 MEET |
| --- | ---: | ---: | ---: |
| t+3 growth-level EPS | 3,552 | 3.980*** | 1.034** |
| IB payout denominator | 3,552 | 4.328*** | 1.109*** |
| DVT dividend numerator | 3,552 | 4.315*** | 0.929 |
| Provider-adjusted basis | 3,552 | rank warning | rank warning |
| Primary-only P series | 3,093 | 4.614*** | 1.512*** |
| Anniversary-date price | 3,552 | 4.324*** | 1.146** |
| Fiscal-month RF | 3,552 | 4.337*** | 1.161** |

| MEET3 variant | N | Eq. 4 MEET | Eq. 5 MEET |
| --- | ---: | ---: | ---: |
| t+3 growth-level EPS | 2,729 | 3.248*** | 1.085* |
| IB payout denominator | 2,729 | 3.153*** | 0.385 |
| DVT dividend numerator | 2,729 | 3.067*** | 0.501 |
| Provider-adjusted basis | 2,729 | rank warning | rank warning |
| Primary-only P series | 2,364 | 3.597*** | 0.518 |
| Anniversary-date price | 2,729 | 3.073*** | 0.488 |
| Fiscal-month RF | 2,729 | 3.124*** | 0.515 |

There are 27 requested tables—three baseline systems, three descriptive panels, and seven variants for each MEET definition—with MD, RTF, CSV, and TeX exports (108 output files). The width check found no RTF width or TeX page warnings. All model table labels are short and neutral, with the share basis stated in the panel title and these design notes.

## Portable replay

Start with a fresh private writable copy of the portable package files. Work from the copy’s root, where `build.sas`, `design.md`, `submission.json`, and `stata.ipynb` sit; create these empty directories before the first run: `data/`, `data/saswork/`, `data/meet1/`, `data/meet2/`, `data/meet3/`, `tables/`, and `runtime/`.

Provide the installed SAS and Stata executables through `ACCTREPL_SAS` and `ACCTREPL_STATA`, and the authorized local catalog root through `ACCTREPL_SAS_ROOT`. Set `ACCTREPL_SAS_LOG` and `ACCTREPL_SAS_LISTING` to relative output filenames under the copy’s `runtime/` folder. Bind each full input variable name to that exact local source file:

- `ACCTREPL_INPUT_1`: COMP.FUNDA
- `ACCTREPL_INPUT_2`: IBES.STATSUM_EPSUS
- `ACCTREPL_INPUT_3`: CRSP.DSF
- `ACCTREPL_INPUT_4`: CRSP.DSI
- `ACCTREPL_INPUT_5`: CRSP.CCMXPF_LINKTABLE
- `ACCTREPL_INPUT_6`: WRDSAPPS.IBCRSPHIST
- `ACCTREPL_INPUT_7`: IBES.DET_EPSUS
- `ACCTREPL_INPUT_8`: IBES.DETU_EPSUS
- `ACCTREPL_INPUT_9`: IBES.ACT_EPSUS
- `ACCTREPL_INPUT_10`: IBES.ACTU_EPSUS
- `ACCTREPL_INPUT_11`: FRB.RATES_DAILY

The copy contains no source data or private runner setup. Each environment binding must resolve to the exact authorized local file; the build checks every full path against `ACCTREPL_SAS_ROOT` before opening the read-only SAS libraries.

From the clean-copy root, run SAS with the native installation:

```sh
"$ACCTREPL_SAS" -nodms -work data/saswork -sysin build.sas -log "$ACCTREPL_SAS_LOG" -print "$ACCTREPL_SAS_LISTING"
```

After SAS exits successfully, use Stata 18 to import each declaration in `submission.json`, check its key, and save its declared handoff file. In order:

```stata
import sas using "data/meet1.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/meet1/reg.dta", replace

import sas using "data/meet2.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/meet2/reg.dta", replace

import sas using "data/meet3.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/meet3/reg.dta", replace
```

Open `stata.ipynb` with a Stata 18 kernel and run its three baseline cells, three descriptive-statistic cells, then all common-row variants in notebook order. Each cell loads its own declared `reg.dta`; no row-level CSV handoff or cross-sample merge is used. The analyses use Stata 18 built-ins `sem`, `constraint`, `lrtest`, `estat eqgof`, `regress`, and `predict`. Table exports require the installed `estout` package commands `esttab`, `estpost`, and `estadd`; Stata’s `import sas` is built in. Do not install or upgrade packages as part of replay.
