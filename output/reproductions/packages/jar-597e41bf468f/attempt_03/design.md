# Table 2, column 5 reconstruction

## Target and source choices

The target is Law and Mills, “Taxes and Financial Constraints: Evidence from Linguistic Cues,” Table 2 column (5), printed page 792 (PDF physical page 17). The authors describe the model as standardized pooled OLS, with year and Fama–French 12 industry fixed effects, firm-clustered robust standard errors, two-tailed t statistics, 5,076 observations, and adjusted R-squared 0.179. The full model includes the continuous Use of Negative Words measure and the nineteen listed firm controls. I preserve that full column rather than using a stepwise column. The dependent variable definition and the 1st/99th winsorization are on printed page 785 (physical page 10); footnote 11 says the published measure comes from the more comprehensive IRS data. Definitions for the controls are in Appendix Table A1, printed pages 813–814 (physical pages 38–39).

## Population and joins

The original period is fiscal years 2007–2011. The primary Compustat screen uses COMP.FUNDA annual records with INDL/C/D/STD, USD reporting currency, positive AT, a valid CIK, and nonmissing current SICH outside 4900–4999 and 6000–6999. I retain the observed, nonnegative TXTUBEND ending balance and do not fill absent values with zero. These screens reproduce the approved local overlap definition; they cannot recover the authors’ IRS collection. The 2006–2011 lookback stays available for prior-year AT, TLCF, PRCC_F, and CSHPRI. A current-year industry exclusion does not screen out prior rows used only for lags. A lagged monetary ratio is unavailable where the current and prior reporting currencies differ; no unsupported currency conversion is imposed.

The filing join is primary on exact CIK and Compustat DATADATE = WRDSSEC.EXHIBITS.RDATE, with FDATE one to 365 days after the report date and one distinct 10-K accession per GVKEY/fiscal year. Actual SAS filing and report dates are retained for matching and filing-year diagnostics. The LM local paths are formed from the matched filing date, quarter, CIK, and accession, and their headers are checked against the index. Exhibit index duplicates do not create duplicate firm-years. The filing-year cutoff is an alternative because the paper says its shared summary ends in 2011 without defining calendar filing year; 355 of 431 observed FY2011 filings in the reviewed check were filed in 2012.

For the costly local-text pass only, the rebuild queues the intersection of exact SEC matches and Compustat control-complete rows. The preflight over the completed target and SEC match tables found 13,263 nonnegative target firm-years, 2,421 control-complete firm-years, and 9,220 exact SEC matches; 1,708 rows fall in both subsets, with no duplicate keys and all 1,708 named LM paths present. The full exact-SEC table remains the analysis join base, and SDC CUSIP flags are built on the full target. This filter therefore skips text reads for rows already excluded by the declared complete-case rules and leaves the other source pools intact. The repeated run recomputes these counts from the licensed catalogs rather than reusing the interrupted run's incomplete WORK files.

The text screen counts tokens found in an explicitly reconstructed 2011 Loughran–McDonald list and requires at least 2,000 recognized tokens. The 1993–2025 source file supplies the dated vocabulary and negative flags; the 2012 and current 2025 versions are diagnostics. The published N_Words denominator is dictionary-recognized terms rather than every alphabetic token. The optimized parser scans each actual-length record once with a compiled token expression and writes Exhibit 21 lines to compressed SAS tables. Three exact-file comparisons against the earlier parser matched all header, delimiter, file-line, word, and negative-word counters and preserved all 320 Exhibit 21 lines byte-for-byte. Local LM files are cleaned Stage One text, so these counts are an available local-text construction, not a claim of complete-original-file equivalence. Files with no paired Exhibit 21 delimiters remain unobserved and are not coded as having no subsidiaries or no tax haven.

For tax-haven membership, the primary rule transcribes the accepted March 4, 2008 matrix image and marks OECD entries shown as cooperative or uncooperative as listed, then counts membership across the four displayed sources; the paper’s threshold is at least three. A static SAS `$COUNTRY` format maps English CLDR 2.18.0 territory names and documented historical/common aliases to unique two-letter jurisdiction codes; the format has 330 normalized alias keys across 257 code values, while a separate code format marks the 41 matrix jurisdictions that meet the three-of-four rule. The earlier 255-name alias cross-check is fully retained with no three-of-four flag changes. Aliases resolve before counting, so synonymous names do not inflate the country total; the English names are embedded as format rules, with no Babel runtime dependency. The pinned Dyreng–Lindsey Table 1 list maps through the same jurisdiction codes for a separate direct-list sensitivity; all 53 printed labels map to 52 distinct codes after unifying Macao/Macau. This preserves Botswana and Brunei Darussalam in the direct-list version although both are below the matrix threshold. Names are detected only within paired Exhibit 21 spans; a “Domestic Subsidiaries” heading is counted as the U.S. code. Longest nonoverlapping phrase matching handles multword names, and explicit U.S. state guards skip New Jersey, New Mexico, and obvious Georgia state references. The country count remains an approximation: language variants or unrecognized labels can be missed, and a country name in an entity name or narrative can be mistaken for a reported location. It is not a verified subsidiary-by-subsidiary geographic crosswalk.

The M&A primary indicator uses SDC announcements with an acquirer or target six-character CUSIP match to the Compustat record and announcement date in the observed fiscal interval (prior DATADATE, current DATADATE]. SDC status, completion date, deal side, and a fiscal-label/calendar-year rule are not specified in the paper; the construction retains all announcement statuses and reports completed-deal and fiscal-label/calendar-year variants. The primary form check uses SDC FORM Merger or an ACQ* form; the earlier any-form preflight definition remains a broad sensitivity and can include buybacks or exchange offers. Buybacks and exchange offers are flagged separately and are not labelled M&A. SDC FORM and REPURCH are supplemental same-source fields. Current annual Compustat CUSIP is not a dated event-level CUSIP history, which is a known linking approximation.

## Variable construction and estimation

The raw outcome is TXTUBEND/AT. Controls follow Appendix Table A1: log AT; PPEGT/AT; XRD/AT; M&A indicator; PIFO/SALE; log recognized Exhibit 21 countries; any detected haven subsidiary; |ESUB|/|IB|; DCPSTK/AT; |ACOMINC|/AT; indicator for nonzero DRC+DRLT; indicator for nonzero STKCO; indicator for nonzero TLCF; the specified retail/wholesale/transport SIC indicator; (TLCF minus prior-year TLCF)/prior-year AT; EBITDA/AT; DLTT/prior-year AT; INTAN/prior-year AT; and prior-year PRCC_F×CSHPRI/AT. Ratios with zero or missing denominators stay missing. No missing balance or unavailable Exhibit 21 construct is made zero.

For the available complete-case sample, I winsorize the outcome at its pooled 1st and 99th percentiles and standardize it. I standardize each continuous regressor on that same estimation population and leave indicator variables as zero-one measures, matching the paper’s note that indicators are not standardized. OLS includes year and Fama–French 12 SIC groups and clusters at GVKEY. Fama–French groups use the published SIC intervals in the SAS construction.

## Sensitivities

Before estimating, the planned one-choice-at-a-time checks are: (1) 2012 versus 2011 negative dictionary, with its own recognized-word denominator; (2) the direct Dyreng–Lindsey Table 1 list versus the transcribed three-of-four classification; (3) the any-FORM M&A sensitivity versus the Merger/ACQ* primary rule; (4) announcement versus completed-deal indicator; and (5) fiscal-report-period filing match versus retaining only filings whose calendar filing year is at most 2011. Variant estimates use the same common nonmissing rows when the choice does not itself alter date eligibility; the filing-year variant uses its observed subset. All are diagnostics, not replacement baseline IDs.

## Limits

The main limitation is sample selection: the published IRS balance sample is not present, and the usable sample requires observed Compustat ending balances, complete controls and lags, an exact one-filing link, paired exhibit text, a word screen, and recognized country coding. The fit is therefore a selected Compustat-only subset, not a full-sample reproduction. The size of each sequential loss, final firm-year counts, actual M&A rates, text/header coverage, location coding yield, and all variant estimates are reported from the native run.

## Exported inferential display

The registered estimates and samples are unchanged. The primary exports under `table2_col5` and `candidate_sensitivity` show coefficients with stars and two-sided p-values in parentheses, matching the notebook template. The paper labels its Table 2 parenthetical statistics as two-tailed t statistics; the supplemental `table2_col5_reported` and `candidate_sensitivity_reported` exports preserve that coefficient/t-statistic display for paper-style comparison. Both panels use the same stored estimates, star thresholds, fit labels, observation counts, and model order. The descriptive exports are unchanged.

## Sensitivity header key and page width

The primary sensitivity exports use the compact headings S1–S9 in this fixed column order:

| Header | Definition |
| --- | --- |
| S1 | Primary M&A form with the three-of-four haven measure and 2011 negative-word dictionary. |
| S2 | Direct Dyreng–Lindsey haven list with the primary M&A form and 2011 dictionary. |
| S3 | 2012 negative-word dictionary with the primary M&A form and three-of-four haven measure. |
| S4 | Any-form M&A definition with the primary dictionary and haven measure. |
| S5 | Calendar-year M&A timing with the primary form. |
| S6 | Calendar-year timing with the any-form M&A definition. |
| S7 | Completed-deal M&A timing with the primary form. |
| S8 | Completed-deal timing with the any-form M&A definition. |
| S9 | Primary definitions after excluding filings dated after calendar 2011. |

The primary sensitivity exports use short headings and compact native widths. The nine-column RTF is 9.508 inches wide with 8-point text, and the TeX fragment uses a footnotesize substitution; both are intended for a landscape page. The unchanged reported sensitivity RTF remains 14.342 inches wide, and the unchanged descriptive RTF is 8.642 inches wide. The preserved original TeX fragments also retain their predecessor portrait-width warnings.

## Clean-folder replay

Start from a clean private copy named `attempt_03` and set the working directory to that copy’s root. Create empty `data/` and `tables/` folders before running `build.sas`. Confirm the working directory and verify that all resolved destinations stay inside the copy. Keep source inputs at approved local locations.

Set `ACCTREPL_SAS_ROOT` to the local SAS base root used by the read-only `comp/d_na`, `tfn/sdc_ma`, and `sec` libraries. Set `ACCTREPL_INPUT_5` to the prepared 2025 Loughran–McDonald dictionary file and `ACCTREPL_INPUT_6` to the Dyreng–Lindsey Table 1 file identified in `preparation.json`. Set `ACCTREPL_LM10X` to the directory holding the accepted cleaned Stage One Loughran–McDonald filing files. Use the authorized input files for these bindings; do not put local path values in shared files.

Run `build.sas` from the copy root in SAS 9.4 batch mode. It writes `data/reg.sas7bdat`. For the SAS-to-Stata handoff, use the runner’s SAS import step; the manual equivalent from the same root is `import sas using "data/reg.sas7bdat", clear` followed by `save "data/reg.dta", replace`. Verify that both files resolve inside the copy and open `data/reg.dta` from that working directory.

Run the `stata.ipynb` cells `col5`, `sensitivity`, and `descriptive` in order. Cell `col5` is the `utb_table2_col5` fit. Primary outputs use `tables/table2_col5.*` and `tables/candidate_sensitivity.*`; supplemental paper-style outputs use the corresponding `_reported` basenames; descriptives use `tables/descriptive.*`. Confirm each output path remains under the copy’s `tables/` folder.
