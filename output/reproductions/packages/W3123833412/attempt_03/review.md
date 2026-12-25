# Independent review — original-period Table 4 Panel A

## Review decision

The two assigned levels models and all four supporting Stata cells ran successfully from the current construction. The principal estimates and source limitations are reported below. This is not a numerical match to the published sample or both published research-interest estimates.

The final analysis dataset has 21,102 unique CIK–accession filing keys. The two baseline models use 18,338 observations each; the strict five-year PastLoss sensitivity uses 18,053. All six analysis cells have successful receipts, all 36 declared exports are present, and all nine TeX outputs compile.

## Source and construction checks

The paper describes Item 1A extraction between the Item 1A and Item 2 headings and reports a 2006–2011 market-reaction sample (p. 13). The assigned text scope remains fixed at 21,102 filings and two measured scopes per filing. The SAS log validates the full cache receipt and all 42,204 scope rows, then reads the six staged annual cache files. It takes the cached branch; this run did not repeat NER tagging or change its keys, order, classifier, or manifest.

After the cache stage, annual Compustat is matched to the SEC report-period date by the unique nearest standard-industry, consolidated, domestic record within seven days. Of 21,102 tagged filings, 20,859 have a unique period match within a week; no nearest-date ties were reported. Current and prior-year currency must both be USD (20,849 filings meet that check). This prevents a late filing or amendment from silently receiving another fiscal year's accounting record and keeps NI changes, beginning assets, and equity measures in units comparable with USD market prices.

The PastLoss construction now counts only observed negative NI as a loss. A known loss remains one when another prior-year NI value is missing; a zero requires all five prior fiscal years to have observed, nonnegative NI. The strict complete-five-year fit is separately reported. The correction avoids treating SAS numeric missing values as losses. The `NumItems` count uses the nonmissing numeric annual financial fields in `ACCHG`–`XUWTI` on the original FUNDA row. This is a documented proxy because the paper does not list the exact item universe; the current range contains 884 numeric fields. The count is not selected to reproduce the paper's descriptive mean.

The forecast control uses the assigned adjusted `IBES.STATSUM_EPSUS` row to identify the annual primary USD EPS consensus, security, currency, period and dates. The supplemental tables have distinct jobs:

- `CRSP.DSENAMES` supplies the eight-character NCUSIP in force for a PERMNO on the 10-K filing date. This provides a date-valid security key for the I/B/E/S match.
- `IBES.STATSUMU_EPSUS` supplies the corresponding unadjusted annual consensus EPS. Its record is matched to the adjusted summary on ticker, CUSIP, STATPERS, FPEDATS, primary flag and currency.
- `IBES.ACTU_EPSUS` supplies the corresponding unadjusted annual actual EPS, matched on ticker, CUSIP, period end, announcement and activation dates, and currency.

The raw forecast and actual are converted to the share basis of the first positive CRSP price after the prior fiscal-year DATADATE. The code applies the dated `CFACSHR` ratios once to each EPS value before division by that price. It requires a unique price and positive factors, uses the latest factor date no more than ten calendar days before each source date, requires the consensus date to precede the public actual announcement, and requires the actual announcement by the 10-K filing date. Unavailable or ambiguous cases remain missing in ForecastError and set ForecastMissing; the model uses the paper's zero fill for the error and retains the missing indicator. The announcement-date factor is reported as a timing comparison with the I/B/E/S activation-date factor.

The source diagnostics show no ambiguous dated CUSIP, adjusted summary, unadjusted summary, or actual matches. The CRSP factor basis differs under the announcement-date diagnostic for eight observations. I/B/E/S activation occurs after the public announcement on 5,008 matched records, with a maximum reported activation lag of 610 days; the public-announcement date remains the forecast-availability screen. This timing distinction is documented rather than used to change the sample.

The FF17 mapping contains 567 nonoverlapping numeric ranges, 17 groups and 4,529 covered SIC codes. Missing SIC values stay unmatched. The baseline drops unmatched SIC from the fixed-effects sample; the sensitivity assigns nonmissing unmatched values to Other. The previous attempt's SIC cell failed because SICH was dropped from the final handoff. The current build preserves SICH and guards missing values in the range logic; the SIC cell now runs and exports successfully.

## Main results versus the paper

The paper reports 14,865 observations per Table 4 Panel A column, with two-way firm and filing-month clustered inference and two-tailed significance markers (pp. 20–21). The current OLS implementation absorbs year and FF17 effects, clusters by GVKEY and filing month, and winsorizes continuous variables at pooled 1st and 99th percentiles as reported in the table note.

| Outcome | Current Specificity 1A coefficient | Current two-sided p | Published coefficient and t | Current N / published N |
| --- | ---: | ---: | ---: | ---: |
| Absolute three-day 10-K CAR, decimal return units | 0.035265 | 0.013 | 0.0267; t = 2.358 | 18,338 / 14,865 |
| ABVOL, relative volume change | 0.312223 | 0.360 | 0.710; t = 1.954 | 18,338 / 14,865 |

The CAR estimate is positive and significant at 5%, with a larger coefficient than the paper. The ABVOL estimate is positive but not significant, and is less than half the published magnitude. The current sample is 3,473 observations (23.4%) larger. The current cleaned-text source, identifier and period matching, currency screen, and other accounting/control definitions differ from an exact author sample reconstruction. The available evidence does not isolate one cause for the N difference, so I do not attribute it to data vintage alone.

The observed market-reaction sample descriptives also differ. Current mean Specificity 1A is 0.050, close to the paper's rounded 0.05; mean Specificity 10K is 0.133 versus the reported 0.19. Current mean NumItems is 284.662 versus 159.20. Current mean ForecastError is 0.004 with SD 0.032, versus 0.03 and 0.20 in the paper; ForecastMissing is 0.192 versus 0.14. Current raw Num8K averages 12.569; the paper's reported quantiles (2.20–3.37) look log-scaled, so `ln(1 + Num8K)` is included as a labeled sensitivity while the appendix-defined count remains primary. The literal unscaled NI difference also has materially different scale from the printed DEarnings descriptives. The appendix gives a difference but does not specify that descriptive scale; a beginning-assets-scaled version is included as an alternative without replacing the baseline.

The original paper's Appendix 3 defines the 10-K CAR as an absolute abnormal return and ABVOL over [-1,+1] relative to [-60,-11], excluding three-day earnings-announcement windows. The implementation follows these definitions; the FF3 estimation window, compounding and nontrading-date conventions are not specified in the paper. This attempt uses the documented 250-session pre-event estimation window. No alternate FF3 estimation window was fitted; the design note has been corrected accordingly.

## Sensitivities and remaining limitations

The definition sensitivity keeps the 18,338-observation common sample for `ln(1 + Num8K)` and beginning-assets-scaled DEarnings. Specificity 1A remains about 0.035–0.036 for CAR (p = 0.013–0.015) and 0.304–0.309 for ABVOL (p = 0.364–0.373). The strict PastLoss sample loses 285 observations. Treating missing segment counts as zero adds 1,429 observations (N = 19,767); Specificity 1A is 0.036 (p = 0.016) for CAR and 0.173 (p = 0.599) for ABVOL. Assigning nonmissing unmatched SIC to Other adds 225 observations (N = 18,563); the corresponding coefficients are 0.035 (p = 0.011) and 0.351 (p = 0.310). These variants do not restore the published ABVOL result.

The 600-key parser check uses the exact same deterministic helper sample of 100 filings per year, selected by file-path SHA-256 from 23,435 non-text-complete rows. Rerunning the current production `section_diag` on these keys matches the prior production SAS parser on status for all 600 (542 valid spans, 58 with none) and on boundaries, SAS character counts, and SAS word counts for every one of the 542 nonempty spans. The Python helper has the same 542 production boundaries; 56 keys have no span under either parser, while two additional short helper spans are not selected by production SAS.

The helper's count metrics differ from SAS even where endpoints agree: its character count is larger for 539 spans, equal for two, and smaller for one (median helper-minus-SAS difference 169.5 characters); its whitespace-split word count agrees in six of 542. The helper decodes Latin-1 and uses `split('\n')`, which leaves carriage returns from CRLF lines, and strips trailing spaces but not other whitespace for its character count. SAS record input removes line terminators and applies its own word-count rules. These are count-definition differences, not boundary disagreements. A separate simple same-line SAS validation parser returns 487 spans on the same keys (379 exact endpoint matches, 83 spans with different endpoints, 80 production-only, 25 validation-only, and 33 missing in both); it is a parser-version comparison, not a ground-truth reference.

The current production parser selects the NER manifest from valid spans in the full 23,435-row pre-text frame. The full run tagged 21,102 selected filings in two scopes each, and the checked cache ties every scope to the current key, source digest, file size, and section endpoints. All 542 production-valid audit keys are cache-eligible. Specificity denominators use classifier-derived non-stopword token counts; the Python helper's character and whitespace-word metrics are audit diagnostics only. The available cleaned LM10X text is not the authors' unspecified original EDGAR download, so full-10-K word and NER measures can differ. The pre-regression frame flags 27 same-PERMNO, same-filing-date groups covering 54 rows and preserves them at the CIK–accession key instead of collapsing them. The aggregate receipt does not establish how many enter the final sample or that every same-security, same-date pair is an independent economic event.

## Export-format repair

The prior Stata source labels for the CAR and CAREA outcomes contained commas and vertical bars. Those characters created extra CSV fields and Markdown cells. Its custom `stats()` lists also omitted N, R-squared, and adjusted R-squared from the six baseline and sample-sensitivity exports despite retaining the `r2 ar2` options.

The current notebook sets plain labels after each dataset load: `Absolute 10-K CAR (-1 to +1)`, `ABVOL 10-K relative volume change (-1 to +1 vs -60 to -11)`, and `Absolute earnings announcement CAR (-1 to +1)`. Each custom footer includes observations, R-squared, adjusted R-squared, fixed effects, and standard-error clusters. The six analysis cells regenerated all 36 exports from their Stata source.

All nine CSV tables have consistent parsed row widths: seven columns for descriptives, two for one-model tables, and four for three-model tables. All nine Markdown tables have the same respective widths, with no embedded comma or pipe in a label. The four formats carry the same row labels and numerical entries. All eight regression-table coefficient and p-value payloads match attempt 02 exactly; descriptive statistics also match. The CAR model footer reports N = 18,338, R-squared = 0.332, and adjusted R-squared = 0.330. The ABVOL footer reports N = 18,338, R-squared = 0.077, and adjusted R-squared = 0.075. All nine refreshed TeX fragments compile with shell escape disabled.

No fits are blocked. This review includes no individual records or source rows.
