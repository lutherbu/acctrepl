# Design: Table 1, column (ii)

## Scope and source evidence

This attempt covers `baseline_non_gaap_postfiling_rmse` / `table1_col_ii` only. The source paper’s printed pages 35–37 describe the phrase test, the 1994–2011 filing period, the post-filing market-model RMSE window `[6, 28]`, and the full column (ii) specification. The rendered Table 1 reports the non-GAAP coefficient and t-statistic, the control rows, year and industry indicators, 66,707 observations, adjusted R², two-way industry/year clustering, and two-sided significance. The model is an OLS regression; the article does not name a command or fully specify the market-model construction.

The sample and control definitions refer to Loughran and McDonald (2014), *Measuring Readability in Financial Disclosures* (Journal of Finance 69, 1643–1671, DOI 10.1111/jofi.12162). Where the 2016 survey is silent, this design follows the published 2014 variable definitions and records operational choices below. The 2016 table, rather than any later estimates, remains the comparison target.

## Filing text and source keys

Use the reviewed four-form filing frame for 1994–2011 and the current local author-maintained Stage One text at the exact CIK/accession path derived from each frame row. The frame has 190,191 issuer paths and 184,317 distinct accessions; current exact-path evidence found 190,190 files, with one absent 1996 10-K405 path and no second issuer path for that accession. Keep CIK in the key: 2,487 accessions occur under multiple issuer paths, and the cleaned file name is CIK-specific. Never deduplicate by accession alone.

The text pass reads each named file to end of file and strips the header through `</Header>`. It removes inline tags and tags that span lines before counting ASCII alphabetic word tokens. CR and tab are nonletter separators under the token rule, equivalent to replacing them with spaces; they cannot create or split the exact literal used by the phrase test. The word screen retains at least 2,000 body words. The non-GAAP indicator is one when the cleaned body contains the literal substring `non-GAAP`, without case sensitivity; header text does not count. This follows the paper’s phrase description and the deposited Stage One/Two instructions. The word count is capped at 2,000 in the final build because no higher count enters this fit. SAS reads physical lines in whitespace-delimited pieces if they exceed its single-string capacity of 32,767 bytes. The reader checks the line length before advancing to the next record. It stops if the physical input buffer is reached or a long token cannot be split safely. A native comparison reproduced all 21 text and identity fields for 401 diagnostic filings. A further 106 named filings with long lines passed an independent check of physical line counts, maximum record sizes, capped word counts and phrase flags.

The size control is `ln(GrossFileSize / 1,000,000)`. `GrossFileSize` is the original complete-submission byte count in the local SEC header; local Stage One file length is not a substitute. This puts the natural log in megabytes as in the referenced Loughran–McDonald definition. Rows with a missing or nonpositive original size are unavailable for this control.

Before full processing, 51 named form-year examples were read from the reviewed roster. All 51 had a closing header, matching form and accession metadata, and positive `GrossFileSize`; 50 had at least 2,000 alphabetic body tokens after the stated normalization and one had 1,886. Two contained the literal body phrase, with no header-only hit. In the same bounded check, 17/17 source-registered original byte counts equaled `GrossFileSize`. Two of those exact raw submissions were also present at the permitted local raw path and independently passed byte-count, header and tail checks. The local Stage One corpus is a current author version and is not claimed to reproduce the historical Stage One parser byte for byte.

## Sample construction

1. Start from the four original 10-K form families, excluding amendments by construction, for filing dates in 1994–2011.
2. Keep one original filing per CIK and calendar filing year. The primary tie rule is the earliest filing date; accession order breaks same-day ties. This is the best-effort interpretation of the referenced duplicate-removal step. The latest eligible original is the plausible alternative and is recorded as an unresolved sample-choice sensitivity.
3. Apply the 2,000-word screen and the 180-calendar-day prior-filing spacing screen used by the referenced sample flow. Count and report losses separately. Do not force the published N.
4. Apply the dated SEC CIK–GVKEY history, then the dated CCM link. Retain unambiguous `LC`/`LU` and `P`/`C` mappings valid on the filing date. Do not use an undated permanent CIK-to-GVKEY match.
5. Define event day zero as the first CRSP trading session on or after the SEC filing date. The day minus one stock must be ordinary common equity (`SHRCD` 10 or 11) and have an absolute closing price of at least $3. Reject ambiguous security mappings rather than selecting one arbitrarily.
6. Require a positive market value and positive observed book equity for log book-to-market. Match the latest annual Compustat fiscal date on or before the filing date. This fiscal-date convention does not guarantee that the figures were public by filing. Read the additional currency field CURCD from the approved FUNDA source to require a USD balance when comparing to USD market capitalization. A missing or other currency at that latest date leaves book equity missing without backfilling a prior balance. The primary book-equity definition is `SEQ + TXDITC − preferred stock`, where preferred stock is the first observed value in `PSTKRV`, `PSTKL`, then `PSTK`; if `SEQ` is absent, use `CEQ + TXDITC` as common book equity. Missing components remain missing. A fixed prior-fiscal-year book-value lag and a `CEQ`-only measure are alternatives to report on common eligible observations.

## Regression variables and inference

The dependent variable is the market-model RMSE for event days 6–28, expressed in percentage points. A separate market model is estimated over that post-filing window, requiring at least 10 complete stock/index return pairs. Daily CRSP stock returns and the CRSP value-weighted market return are multiplied by 100 before fitting.

The explanatory variables are:

- `non_gaap`: the case-insensitive body-text phrase indicator.
- `log_file_size`: natural log of original GrossFileSize in decimal megabytes.
- `prefiling_alpha`: market-model intercept using event days −252 to −6, in percentage points because daily stock and market returns are scaled by 100 before fitting.
- `prefiling_rmse`: market-model RMSE using event days −257 to −6, in percentage points, with at least 60 complete pairs.
- `abs_filing_return_dec`: absolute two-day buy-and-hold stock return minus value-weighted market return over event days 0–1, in decimal-return fractions from 0 to 1 (1 = 100%). The SAS handoff stores the same difference in percentage points; the Stata cells divide by 100 before estimation and summary statistics. This preserves the sample and restores the source scale.
- `log_size_m`: natural log of CRSP price times shares outstanding on event day −1, converted to USD millions.
- `log_book_to_market`: natural log of positive common book equity divided by day-minus-one market capitalization.
- `nasdaq`: 1 when the dated day-minus-one CRSP exchange code is NASDAQ (3), otherwise 0.
- Filing-year indicators and industry indicators.

The source names industry indicators and industry/year clustering but does not give the category construction in this example. The primary build uses the available dated CRSP four-digit SIC divided into two-digit SIC groups for fixed effects and clustering, and labels that as best effort. A Fama–French 48-industry grouping is a plausible alternative from the referenced literature; a verified mapping is not among the frozen inputs. Standard errors are two-way clustered by the selected industry group and filing year. The required `esttab` export follows the Stata template and shows two-sided p-values in parentheses, with both R-squared and adjusted R-squared. The PDF reports t-statistics and two-tailed 1% markers; retain the native t-statistics in the Stata log for comparison without changing inference to match stars. A supplementary four-format descriptive table summarizes the exact `e(sample)` used by the fitted model.

## Key and output mapping

The SAS handoff uses lower-case Stata identifiers. `cik` and `accession` form the filing key; `filing_date` and `form` are retained as fields and audit dimensions. This matches the runner’s case-sensitive `import sas` / `isid` sequence. The assigned fit maps to notebook cell `6756ee91` and the four literal output paths under basename `tables/table1_col_ii`. 

## Limitations

The expected 66,707 observations are a comparison value, not a target screen. Differences may reflect current local Stage One text versus the historical parser, the one absent local path, four-form coverage, duplicate ordering, annual book-value timing/formula, the unreported industry mapping, or CRSP vintage and link history. Record annual counts and row losses at each screen, key cardinality before/after joins, complete market-model counts, and the actual Stata N. The exact historical parser, security-selection rules among valid ties, industry code family, and treatment of same-day event dates are not fully stated by the 2016 example.
