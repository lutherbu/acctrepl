# Design and construction

## Evidence and choices

The source period is fiscal 1988–1998. The article states this restriction in PDF pp. 7–9, dates the manuscript's acceptance to 19 December 2000 on p. 2, and defines the forecast and opinion tests in Tables 5 and 7 on pp. 22 and 26. Table 7 measures the opinion and controls contemporaneously at each horizon. I keep the year-zero rank fixed and match horizon `h` only to fiscal year `fyear + h`; I do not replace a missing year with a later available record. The baseline keeps opinion outcome years through 1998. Extending outcomes through 1999 and through 2001 is shown separately; the latter necessarily uses information after acceptance.

The eight assigned local inputs are `COMP.FUNDA`, `IBES.STATSUM_EPSUS`, `CRSP.MSF`, `WRDSAPPS.IBCRSPHIST`, `CRSP.CCMXPF_LINKTABLE`, `IBES.STATSUMU_EPSUS`, `IBES.ACTU_EPSUS`, and `CRSP.DSF`. Each source path is resolved from its assigned input environment variable at runtime. The declared table names and catalog paths are checked by the registered runner. Catalog file byte sizes are `COMP.FUNDA` 7,258,374,144; `IBES.STATSUM_EPSUS` 2,774,728,704; `CRSP.MSF` 868,417,536; `WRDSAPPS.IBCRSPHIST` 1,966,080; `CRSP.CCMXPF_LINKTABLE` 5,373,952; `IBES.STATSUMU_EPSUS` 2,407,137,280; `IBES.ACTU_EPSUS` 138,018,816; and `CRSP.DSF` 17,251,565,568 bytes.

## Annual accounting sample and ranks

The Compustat population is annual INDL/C/D/STD. I require one unambiguous GVKEY/fiscal-year record and a one-year lag with the same fiscal close month and currency, an 11–13 month date gap, positive current and lagged assets, all five statement-of-cash-flows working-capital items, IBC, operating cash flow, and operating income before depreciation. The baseline is USD. This complete-component rule is stricter than the article's reported 66,762 firm-years; local coverage therefore need not match its N. Missing cash-flow items are not filled with zero.

Following the verbal definition of WCAcc and the legacy Compustat item labels, the constructed measure is

`WCAcc = -(RECCH + INVCH + APALCH + TXACH + AOLOCH) / ((AT_t + AT_(t-1))/2)`.

The signs preserve the statement-of-cash-flows conventions: a positive Compustat `RECCH` or `INVCH` is a decrease in the corresponding asset; `APALCH` and `TXACH` are increases in the liability; `AOLOCH` is retained with the same aggregate cash-flow sign as printed. The five contributions are negated for the working-capital accrual construct. The build reports Spearman checks for `-RECCH` against the change in receivables, `-INVCH` against the change in inventory, and `-TXACH` against the change in tax payable. It also reports the AP/other component checks. The prior bounded accounting check found that this full-CFS definition is supported for 45,414 1988–1998 anchors, of which 44,474 are USD; its aggregate check digest is `ceaa1f6ac2510e2b77a451bc5e1d6066a947c2687409b66fb618bde8044a98c2`.

The paper's prose calls Compustat item 123 income before extraordinary items (EBXI), while the 2004 Compustat guide maps item 123 to IBC. I use the observed annual cash-flow field IBC for the item-123 completeness condition. Item 13 is OIBDP, the operating earnings measure used in the strict population. Table 7's printed debt labels reverse the legacy item numbering; the implemented debt sum is mnemonic DLC plus DLTT. Decile rank is recomputed within each fiscal year using the eligible USD base and `PROC RANK GROUPS=10`, scaled from 0–9 to [0,1]. Ties remain together, so group counts can differ slightly from equal-sized targets.

## Table 5: monthly analyst forecast errors

The Table 5 outcome is `actual EPS_(t+1) - forecast EPS_(t+1,s)`, divided by the absolute CRSP price at the end of month 1. The same month-1 price is used for all `s`. Month 1 is the first calendar month after the ACTU announcement of year `t` EPS. Forecast period `FPEDATS` is matched to the following annual ACTU `PENDS`; forecasts must be stamped after the prior announcement and before the next actual announcement. I use `MEDEST`, the primary estimate flag, annual EPS, current-year FPI=1, USD, and the U.S. series. The last available snapshot in each relative calendar month is retained; missing intervening months are allowed. No forecast after the next actual announcement is used.

I/B/E/S ACTU dates establish the two announcements. A ticker is carried to one date-valid PERMNO across both announcements through IBCRSPHIST. A unique date-valid CCM security is required at the Compustat anchor date, preferring a primary LC/LU link and using a unique C link only when no primary link is present. The Compustat `DATADATE` and ACTU `PENDS` must share calendar year and fiscal close month; the next PENDS must be exactly one calendar year later in the same month. This matches the accounting year by the actual period-end date rather than assuming `FYEAR` always equals the calendar year of `DATADATE`. Duplicate or ambiguous firm-period and security matches are excluded and counted.

Unadjusted ACTU and summary EPS values are converted separately to the month-1 share basis. For an event at date `d`, raw EPS is multiplied by `CFACPR(month 1 MSF end) / CFACPR(d)`. Forecast factors are from DSF at `STATPERS`; actual factors are from DSF at ACTU `ANNDATS`. If no row exists on an event date, the most recent prior DSF trading date is used, with a maximum seven-calendar-day lookback and no future factor. The CRSP monthly price is `abs(PRC)` so negative bid/ask averages remain usable. The adjusted I/B/E/S summary file is used only for an alignment check; it does not set primary sample eligibility or replace the ACTU actual.

A paired month-end sensitivity applies the same conversion formula using the MSF factor at the calendar month containing each forecast or actual event. It retains the month-1 price and compares daily and monthly-factor regressions on their common observations. Month-end event factors can postdate an announcement; this sensitivity is not the primary measure. A bounded 1993–1998 concordance check (aggregate digest `57a876101c6f5a426218ce7642dd5cb16300297f2e10182ca7e8e8c70da0c12e`) found that 2,257 paired observations differed by over 1% from at least one monthly endpoint factor, 1,010 daily-versus-monthly normalized errors changed sign, and among 2,123 affected observations with all four EPS amounts larger than ten cents, 1,538 daily-factor ratios versus 384 month-end ratios matched the event-date split direction within 1%. This is a bounded source concordance check, not the article's estimation sample.

## Table 7: audit opinions

`AUOP` is the opinion code; `AU` is the auditor identifier. The baseline outcome is zero for AUOP=1 and one for AUOP=2–5. AUOP=0 (unaudited) and missing codes are not clean opinions and are excluded from the binary model. The separate sensitivity recodes AUOP=4 as clean, following the article's stated alternative. No AU identifier is used as the opinion outcome.

Controls are contemporaneous with each opinion: `TA=ln(AT)`; `CFO=2*OANCF/(AT_t+AT_(t-1))`; `LEV=(DLC+DLTT)/SEQ`; and `TIE=OIADP/XINT`. Natural log is used because the article does not specify the logarithm base. Denominators must be defined and nonzero, and total assets must be positive. Negative equity is retained; it is not silently screened by sign. Future controls and AUOP are matched on exact fiscal year, the year-zero close month, and USD currency. Missing intermediate opinion years do not change the year-zero rank.

PDF Table 7 note d describes the original 66,762-firm-year accounting sample with required controls; it does not require IBES or CRSP return coverage. The period in PDF pp. 7–9 ends in fiscal 1998, and p. 2 reports acceptance on 19 December 2000. I therefore treat opinion years through 1998 as the main window, show a 1999 extension separately, and label unrestricted 1988–1998 anchors followed through 2001 as a later-vintage sensitivity. The local strict accounting screen and opinion/control availability produce a different N from the article. Table 5 uses unclustered OLS. Table 7 uses two-category multinomial logit with AUOP-clean coded as outcome 0 and `baseoutcome(0)`; this parameterization has the same likelihood and coefficients as binary logit. No additional fixed effects or controls are included.

## Native results and interpretation

The strict Compustat working-capital population is 45,414 firm-years, 44,474 USD. After the ACTU, I/B/E/S, dated security, month-one price, and daily factor requirements, the Table 5 month-one estimation N is 17,163, versus 21,482 printed in the article. Month-specific N is 17,163, 17,027, 16,925, 16,810, 16,731, 16,645, 16,569, 16,463, 16,373, 16,129, 15,597, and 7,501; the printed month-12 N is 16,678. Missing intervening months remain allowed. The sharp month-12 decline reflects the prior-announcement clock and the annual FPI=1 series: a forecast counts only while the next annual actual has not yet been announced. Many next-year earnings announcements have occurred by the twelfth monthly checkpoint, so the eligible set is smaller than month 11.

The Table 5 daily-factor portfolio slopes, in month order 1–12, are 0.0073, 0.0033, 0.0026, 0.0029, 0.0062, -0.0035, -0.0029, -0.0016, 0.0023, 0.0041, 0.0033, and -0.0045. Their t statistics are 0.84, 0.40, 0.32, 0.35, 0.76, -0.83, -0.71, -0.41, 0.69, 1.25, 1.00, and -1.48. The article reports slopes from -0.0063 to -0.0021 and t statistics from -17.2 to -7.5. The local estimates do not reproduce the article's negative, strongly significant Table 5 association. The stricter CFS support and shorter linked forecast coverage are material sample differences; the direction discrepancy remains visible under the specified construction.

On the built sample, all 213,206 requested event dates have a usable DSF factor; 212,739 are exact-date matches and the longest observed prior-trading-day match is 3 calendar days. The seven-day cap remains the rule. Seventy month-one forecast errors and seven month-twelve errors have absolute value above one; the registered OLS keeps them without winsorization. The month-end-factor sensitivity uses common sample Ns 17,131, 16,995, 16,891, 16,778, 16,697, 16,614, 16,540, 16,434, 16,347, 16,103, 15,574, and 7,491; these monthly counts sum to 189,595 paired observations. Daily and month-end errors differ by more than 0.001 in 1,250 pairs and by more than 1e-8 in 1,438. There are 559 strictly opposite-sign pairs; 23 additional pairs have a zero in one measure and a nonzero value in the other, for 582 signum changes when zeros are included. The monthly-factor slopes are close to the daily-factor slopes and remain statistically insignificant.

Table 7 baseline Ns are 37,743, 30,959, 25,074, and 20,069 at horizons 0–3, versus published Ns 19,852, 17,190, 14,713, and 12,499. The baseline PortWCAcc estimates are -1.09092, -0.63459, -0.45761, and -0.37110, all significant at the 1% level. The published estimates are -0.466, -0.206, -0.032, and -0.021; published p text is .0001, .0018, .6484, and .7716. Thus the local estimates retain the negative direction but differ in magnitude and remain significant at later horizons where the article reports no association. No sample screen was changed to chase the published values.

The AUOP=4-clean sensitivity estimates are -1.25297, -0.60631, -0.26775, and -0.56814, with Ns 37,743, 30,959, 25,074, and 20,069. The 1999 extension estimates are -1.09092, -0.63286, -0.44591, and -0.34638, with Ns 37,743, 34,288, 28,181, and 22,904. The later-vintage 2001 sensitivity estimates are -1.09092, -0.63286, -0.43130, and -0.30178, with Ns 37,743, 34,288, 31,054, and 28,146. The last table's added horizons are post-acceptance information.

The binary `mlogit` form uses outcome 0 as its base and prints only the outcome-1 equation. This avoids a misleading zero-valued base-equation row and keeps the same binary logit estimand. An independent numerical check confirmed stable Bernoulli likelihood, score, and information calculations for all 16 Table 7 primary and sensitivity horizon fits, including the extreme wrong-side observations. TA, CFO, LEV, and TIE remain on their documented units; five-decimal coefficient display keeps small LEV and TIE estimates visible.

The three Table 5 regression panels each contain four consecutive months. Each month fit is linked in `submission.json` to its corresponding panel. Descriptive exports use one labeled variable per row and statistic columns; each variable is masked to the exact estimation sample for its month or opinion horizon. The 12-month panels and descriptive tables have been checked in CSV, Markdown, RTF, and TeX; rendered TeX has no A4 width warnings, and RTF tables are at or below 6.2 inches.

## Portable replay

Run these files from a fresh writable copy with SAS 9.4, Stata 18, and the eight named local SAS inputs available. These direct commands use the packaged source and notebook without a private run registration. Create `data/forecast`, `data/audit`, `tables`, `figures`, `runtime/sas_work`, and `runtime/sasuser` before the first command. Run the SAS program from the copy's root so its relative `data` output is resolved there.

```sh
umask 077
: "${ACCTREPL_SAS_ROOT:?set this to the local root of the prepared SAS library}"
: "${ACCTREPL_SAS:?set this to the SAS 9.4 executable}"
: "${ACCTREPL_STATA:?set this to the Stata 18 executable}"
export ACCTREPL_INPUT_1="$ACCTREPL_SAS_ROOT/comp/d_na/funda.sas7bdat"
export ACCTREPL_INPUT_2="$ACCTREPL_SAS_ROOT/ibes/statsum_epsus.sas7bdat"
export ACCTREPL_INPUT_3="$ACCTREPL_SAS_ROOT/crsp/a_stock/msf.sas7bdat"
export ACCTREPL_INPUT_4="$ACCTREPL_SAS_ROOT/wrdsapps/linking/iclink/ibcrsphist.sas7bdat"
export ACCTREPL_INPUT_5="$ACCTREPL_SAS_ROOT/crsp/a_ccm/ccmxpf_linktable.sas7bdat"
export ACCTREPL_INPUT_6="$ACCTREPL_SAS_ROOT/ibes/statsumu_epsus.sas7bdat"
export ACCTREPL_INPUT_7="$ACCTREPL_SAS_ROOT/ibes/actu_epsus.sas7bdat"
export ACCTREPL_INPUT_8="$ACCTREPL_SAS_ROOT/crsp/a_stock/dsf.sas7bdat"

mkdir -p data/forecast data/audit tables figures runtime/sas_work runtime/sasuser
"$ACCTREPL_SAS" -nodms -noterminal \
  -work "$PWD/runtime/sas_work" -sasuser "$PWD/runtime/sasuser" -rsasuser \
  -memsize 16G -sortsize 2G -sysin "$PWD/build.sas" \
  -log "$PWD/runtime/build.log" -print "$PWD/runtime/build.lst"
```

After SAS writes `data/forecast.sas7bdat` and `data/audit.sas7bdat`, import both files into the nested Stata paths. Save the following as `runtime/import_data.do` and run `"$ACCTREPL_STATA" -b do runtime/import_data.do` from the copy's root:

```stata
version 18
set more off
import sas using "data/forecast.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/forecast/reg.dta", replace
import sas using "data/audit.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/audit/reg.dta", replace
```

Open `stata.ipynb` with a Stata 18 Jupyter kernel and run the code cells in order: `t5_main`, `t5_monthend`, `t7_main`, `t7_code4_clean`, `t7_1999_extension`, and `t7_2001_late_vintage`. Each cell loads its own `reg.dta` file and writes its tables under `tables/`. The notebook requires `esttab`, `estpost`, and `estadd` from the estout suite. Table 5's three regression panels cover months 1–4, 5–8, and 9–12; the model-to-table mapping is in `submission.json`. Descriptive exports report N, mean, standard deviation, and quartiles for the exact estimation sample of each month or opinion horizon. No CSV handoff is used.
