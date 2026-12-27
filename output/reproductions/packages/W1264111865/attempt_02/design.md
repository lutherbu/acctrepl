# Design and implementation

## Sources and scope

The assigned source is Griffin, “Got Information? Investor Response to Form 10-K and Form 10-Q EDGAR Filings,” pp. 5–8 and 18–20, especially Table 6 and footnotes 14–20 and 35–47. The source PDF and parsed record are frozen in `work_item.json`. The baseline fits are Table 6 Model 4, separately for regular 10-K, 10-K SB, and regular 10-Q filings. They are ordinary pooled time-series, cross-sectional regressions. The paper does not state a covariance estimator; conventional OLS standard errors and two-sided tests are reported as a best-effort inference choice.

The SEC universe comes from the 24 assigned 1996–2001 `master.idx` files. The build keeps exact periodic forms, raw accessions, CIKs, reported index names, and filed dates; the unique event key combines CIK and accession because some accessions appear under multiple registrants. Annual families group 10-K with 10-K405 and 10-K SB with 10KSB40; the quarterly SB comparison recognizes both 10QSB and 10-QSB. Amended and transition filings stay outside the baseline sample. Filing-name matching follows footnote 16: uppercase first 20 characters, with punctuation and abbreviations retained, matched to an effective CRSP `COMNAM` interval on the filing date. Events with zero or multiple distinct PERMNO matches remain in population counts but do not enter the CRSP-linked sample. We do not substitute CIK/CCM links for this name match.

The filing index and the assigned LM10X root supply header metadata. For each indexed periodic accession that survives the name match, the code constructs one exact relative LM10X filename from filing date, form, CIK, and accession, using the naming pattern verified against all 37 individually named preparation probes. It opens only those exact paths; it does not enumerate or search the archive. The reported period end is used to align Compustat accrual inputs. If the exact header is absent or has no valid report period, accruals remain unavailable for that event.

CRSP event day zero is the first CRSP market session on or after the filing date, including weekend and holiday filings. Event-day positions are formed from the CRSP daily index calendar, not by shifting rows in a firm's return history. Date-valid CRSP names are restricted to common shares (share codes 10 and 11) on NYSE, AMEX, or Nasdaq (exchange codes 1, 2, and 3). A usable event window then requires all non-information and response-day returns and positive event-day market capitalization. The baseline response is the mean of daily standardized absolute excess returns on days 0–3 for annual filings and days 0–2 for 10-Q filings. Excess return is CRSP `RET` less `VWRETD`; the scale is the sample standard deviation of absolute excess return over days −10 to −6 and +6 to +10. The scale requires all ten non-information session returns, and the response requires every applicable response-day return. A non-information-window population-SD version and the paper’s footnote 42 window (−30 to −11) are retained as outcome variants.

## Information-environment variables

Daily filing intensity and Form NT timing are calculated on the complete, unfiltered index chronology before name matching or return screens. Baseline intensity counts the applicable panel family on the filing date and applies the published threshold of 20 annual or 100 quarterly filings. The matched-panel and combined-form-family alternatives are preserved separately. The primary Form NT proxy matches the current report: the latest prior same-CIK, same-family notice must be strictly after the exact SEC header report date and strictly before the current filing. When a prior periodic filing is observed in the index, the notice must also be strictly after that filing date, which removes stale notices belonging to earlier reports. If no prior periodic filing is observed at the 1996 left edge, the proxy uses the latest same-family prior notice after the header report date; this remains ambiguous when an unobserved pre-window filing could intervene. Only 3 regular 10-K, 2 10-K SB, and 3 regular 10-Q eligible report dates predate the index start. Missing or impossible dates (`reportdate` missing or not earlier than `filed`) leave the proxy missing. The cumulative any-prior indicator is retained as a sensitivity; it would carry 963, 241, and 3,406 stale prior-notice flags past an intervening periodic report in the three panels. A 15-calendar-day annual and 5-calendar-day quarterly window for the corresponding notice is another sensitivity. Same-day reports and notices are not prior events. Multiple filings retain their CIK/accession keys and never multiply from the notice join.

The weekday indicator equals one on Monday or Friday. The industry-composition indicator is defined within each Table 6 form panel from the change between 1996 and 2001 in the CRSP-available filing share of the filing’s one-digit SIC category. Categories 1–9 are retained in both endpoints, including zero-share categories; an empty year-panel or missing SIC makes the indicator unavailable. Exact ties stay missing. The article's Table 1 and footnote 18 identify 1996 and 2001 as the comparison endpoints. A pooled family denominator is reported as a denominator variant.

Institutional holdings use the first FDATE version for each TFN manager × report date, with positions in shares. After first-file selection, only exact repeated position records are collapsed (manager, report/file dates, CUSIP, shares, voting-authority fields, type/class, price, and outstanding-share fields); the duplicate count is reported before aggregation. Multiple distinct position lines remain eligible to sum. A CUSIP position is linked to one dated CRSP PERMNO at the holding report date; ambiguous or unmatched links are not forced. The primary denominator is CRSP shares outstanding at the last market session in the month of the S34 RDATE, using CRSP SHROUT in thousands and converting to shares. S34 SHROUT2 (thousands) and SHROUT1 (millions) describe outstanding shares at FDATE; their first-version cross-manager agreement is reported as a diagnostic, but they are not used as the primary denominator. The ratio of the S34 FDATE denominator to the RDATE-based CRSP denominator is reported to flag material date or share-basis differences without screening observations. Each manager’s report period is considered available only on its FDATE. For each event, the primary snapshot is the latest quarter for which the last first-version manager report in that quarter has been filed by the event date. This full-quarter availability rule avoids mixing a partially filed quarter with an unobserved manager roster. A fiscal-period comparison uses the latest RDATE no later than the exact SEC header report date, still requiring the full quarter to have been filed by the SEC filing date. A separate RDATE-only timing comparison ignores the FDATE availability check. Zero observed positions in an otherwise covered quarter are distinguished from missing quarter or denominator support. The full-period $100 million Form 13F manager AUM screen used by the paper is not present in TFN.S34; the holdings measure is therefore a best-effort reconstruction from the named S34 input and is not represented as CDA/Investnet-equivalent. The effect of the 1996 left edge, first-file selection, CUSIP ambiguity, zero observed holdings, denominator support, fiscal alignment, and FDATE timing is reported in aggregate.

Compustat accruals follow the paper’s item codes and exact SEC header period: annual `(IBC − OANCF) / SEQ` for 10-K and 10-K SB; quarterly `(IBQ − OANCFQ) / SEQQ` for 10-Q. The quarterly input `OANCFY` is year-to-date, so OANCFQ is the current YTD amount less the immediately preceding fiscal-quarter YTD amount within the same GVKEY and fiscal year; Q1 uses its YTD amount. Gaps do not carry forward. Items must be nonmissing and the equity denominator nonzero. No winsorization is applied. A CIK-to-GVKEY link is accepted only when one distinct GVKEY is valid on the filing date. Accrual indicators use the above-median rule by filing year and Table 6 panel, with exact ties assigned zero and reported.

Market capitalization is absolute CRSP price times CRSP shares outstanding, converted from thousands to millions of dollars on event day zero. The supporting regression uses `log(market capitalization)` on `log(institutional-holdings percentage)` over all available filing observations in each Table 6 form panel × filing year, before the final response and accrual screens. The Table 6 indicator is one above the within-panel-year median residual and zero otherwise. The paper does not identify the residualization window or population; a pooled-within-panel regression and a positive-residual indicator are retained as separate variants. A zero institutional percentage is valid for the holdings indicator but has no log and is not imputed for residualization.

## Sample checks and variants

The raw exact-form index counts use all 24 assigned SEC master indexes. `name_checks` counts no, unique, and multiple date-valid CRSP name matches for that full periodic-form universe. The downstream event, notice, intensity, accounting, holdings, and residual-support counts use the unique name-matched event population. Filing intensity and notice classifications are calculated on the full unfiltered chronology before those matches are applied. These separate counts are marginal checks with different population bases, not a sequential attrition ledger. Stata reports cases with report dates at or after filing dates, left-edge NT matches, same-day notices, and filings sharing a PERMNO and filing date. These are accession-level filings: the counts include 25, 2, and 82 surplus filings sharing a PERMNO/date in the regular 10-K, 10-K SB, and regular 10-Q panels, respectively, so they are not counts of distinct company-days. Published counts and estimates are comparison targets only.

The Stata output includes the three original Model 4 regressions and actual estimation-sample descriptives. Predeclared alternatives are estimated on one common complete-case subset per panel. They replace one baseline definition at a time: cumulative any-prior NT and the 15/5-day corresponding-report window, combined-family and exact-form intensity, positive-residual and pooled-panel residual indicators, RDATE-only and fiscal-period holdings timing, and sample/population SDs under the Table 6 and −30 to −11 windows. The common-sample baseline is repeated alongside each set so changes in estimates are not driven by sample changes. These comparisons do not select a specification based on agreement with the article. The published table reports coefficients rounded to four decimals and significance markers, but not exact standard errors or p-values. The generated tables retain the template's three-decimal coefficients, report two-sided OLS p-values and adjusted fit, and state this inference difference. The distributed tables report aggregate results and omit issuer-level observations and row-level diagnostics.

## Replay

Start from a fresh project copy. Place `build.sas`, `stata.ipynb`, `design.md`, `submission.json`, and `preparation.json` at `output/reproductions/packages/W1264111865/attempt_02/`, preserving that relative layout. Keep prepared data out of the clean checkout. Restore the exact prepared inputs from the `inputs[].locator` entries in `preparation.json` and verify each recorded checksum before running. The public SEC indexes must be present at their recorded project-relative locator paths. Catalogued SAS tables remain read-only at their local resource locators; exact LM10X files are resolved from the local LM10X root and opened only by accession-derived names from the index.

From the project root, bind the local data root and index paths, then change to the attempt folder. `ACCTREPL_INPUT_9` through `ACCTREPL_INPUT_32` correspond in order to 1996 Q1 through 2001 Q4. The prepared individual LM10X path probes use `ACCTREPL_INPUT_34` through `ACCTREPL_INPUT_70` as listed in `prepared_file_variables`; the construction opens the indexed accession paths through `ACCTREPL_LM10X` and does not use the probes as a substitute for the complete indexed filing set:

```sh
PROJECT_ROOT="$PWD"
PREP_ROOT="output/preparations/data/W1264111865/sec_edgar_master_idx_1996_2001"
export ACCTREPL_SAS_ROOT="<local SAS resource root>"
export ACCTREPL_LM10X="<local LM10X root>"
i=9
for year in 1996 1997 1998 1999 2000 2001; do
  for quarter in 1 2 3 4; do
    export "ACCTREPL_INPUT_${i}=${PROJECT_ROOT}/${PREP_ROOT}/${year}/QTR${quarter}/master.idx"
    i=$((i+1))
  done
done
ATTEMPT="${PROJECT_ROOT}/output/reproductions/packages/W1264111865/attempt_02"
mkdir -p "${ATTEMPT}/data/tenk" "${ATTEMPT}/data/tenksb" \
  "${ATTEMPT}/data/tenq" "${ATTEMPT}/tables"
cd "${ATTEMPT}"
pwd
```

Set `ACCTREPL_SAS` and `ACCTREPL_STATA` only when the native executables are not available through the local runtime's `PATH`. Run `build.sas` from the attempt root, with `data/` as the SAS output library. Confirm that all three SAS files exist at the destinations in `submission.json` before continuing:

```sh
sas -sysin build.sas -log data/build.log -print data/build.lst
test -s data/reg10k.sas7bdat
test -s data/reg10ksb.sas7bdat
test -s data/reg10q.sas7bdat
```

In Stata 18, from the same attempt root, create each declared `reg.dta` with the native SAS importer and check the key before saving:

```stata
version 18
import sas using "data/reg10k.sas7bdat", clear
isid eventid
save "data/tenk/reg.dta", replace
import sas using "data/reg10ksb.sas7bdat", clear
isid eventid
save "data/tenksb/reg.dta", replace
import sas using "data/reg10q.sas7bdat", clear
isid eventid
save "data/tenq/reg.dta", replace
```

Open `stata.ipynb` with the Stata kernel from the attempt root and execute its analysis cells in this order: `baseline-model4`, `variants-one-at-a-time`, `descriptive-samples`. The notebook writes the four baseline formats to `tables/table6_model4.*`, the sensitivity tables to `tables/variants_*.{md,rtf,csv,tex}`, and the actual-sample descriptive tables to `tables/descriptive_*.{md,rtf,csv,tex}`. Check that all exports resolve under this attempt's `tables/` directory and compare their displayed coefficients, p-values, sample sizes, and fit statistics to the native Stata output.
