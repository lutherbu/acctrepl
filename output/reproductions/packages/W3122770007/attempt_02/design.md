# Design and evidence

## Source and assigned baseline

The source is *Guiding through the Fog: Financial Statement Complexity and Voluntary Disclosure* (JAE, doi:10.1016/j.jacceco.2016.09.001). Physical PDF pages 17–19 define VolDisc, ReadIndex, Length, the controls, decile scaling and two-way inference. Page 26 defines the 1995–2012 EDGAR sample with sufficient Compustat control data and twelve prior monthly CRSP returns. It does not impose an I/B/E/S Guidance-ID condition. Table 3 on page 61 reports four linear regressions at N=72,366, with firm effects only in columns (2) and (4). Appendix A on page 73 defines the six readability inputs, the 86,236-firm-year PCA population and the published unit-SD weights. The extracted method enum is null; the paper's linear-regression description controls.

The local, authorized sources are annual Compustat FUNDA; CRSP monthly MSF and CCM link table; I/B/E/S DET_GUIDANCE and ID_GUIDANCE; WRDSAPPS IBCRSPHIST; and WRDS SEC WRDS_NLPSA, EXHIBITS and WCIKLINK_GVKEY. All are opened read-only through the assigned ACCTREPL_INPUT_1–ACCTREPL_INPUT_9 bindings. The exact identifiers, fields, locator strings and fit mappings are listed in submission.json. No 13-F input is needed for Table 3.

## Construction

1. Start with 1995–2012 positive-word WRDS_NLPSA 10-K and 10-K405 records. Exclude other forms and the six −1 text sentinels. Join EXHIBITS only on CIK, accession, form and filing date. Retain one nonmissing report date (RDATE) between one and 365 days before filing. A missing or competing report date is not imputed.
2. Link CIK to exactly one GVKEY using the dated WCIKLINK interval. Use annual Compustat INDL/STD/D/C records. Match the nearest DATADATE before filing and within seven days of RDATE. Within GVKEY/FYEAR, select the smallest RDATE-to-DATADATE distance, then the earliest filing, then standard 10-K ahead of 10-K405; drop remaining ties. Require USD statements. The SAS listing records competing links, duplicate keys and attrition.
3. Estimate the primary ReadIndex component on the uniquely selected standard 10-K measurement population before the control, return or I/B/E/S screens. Appendix A says the PCA population is the full 10-K sample before controls. The local standard 10-K population is 87,093, compared with 86,236 in the paper. Standardize the six WRDS readability measures using that training population, orient PC1 so higher means less readable, and divide the score by the square root of the eigenvalue. Apply the same training means, standard deviations and loadings to standard 10-K and 10-K405 scores. Keep extreme observations. The K+405-trained PC1 and published Appendix A weights are separate checks, not fitted to the paper's reported output.
4. Use annual AT, IB, NI, DLC, DLTT, LT, SPI, PRCC_F, CSHO and historical SICH. Size is ln(PRCC_F × CSHO), with fiscal-year-end price and shares. ROA is IB/AT minus the two-digit SICH/FYEAR mean. Loss is 1(NI<0), left as a 0/1 contrast. Leverage is (DLTT+DLC)/AT; MTB is (PRCC_F×CSHO+LT)/AT; SpecialItems is SPI/AT. Primary SPI missingness is set to zero with spi_present retained for observed-SPI sensitivities. Median industry-year ROA is also retained as a definition check. Annual item mappings were checked against the 2004 Research Insight guide: AT A6 (p.86), IB A18 (p.200), NI A172 (p.213), SPI A17 (p.229), DLC A34 (p.100), DLTT A9 (p.113), LT A181 (p.112), CSHO A25 (p.146) and PRCCF A199 (p.624).
5. Link exactly one date-valid primary/conditional-primary LC/LU PERMNO on filing date. Require the twelve nonmissing MSF returns in calendar months filing-month−12 through filing-month−1; align by year-month rather than exact trading month-end. Returns is product(1+RET)−1, and return volatility is the SD of those same twelve RET values. No future returns enter the controls.
6. Use the unique best-score I/B/E/S ticker active on the actual filing date as the initial firm link. Count distinct U.S. DET_GUIDANCE items in (FDATE, FDATE+12 calendar months], using ANNDATS, keyed by ticker, announcement date/time, periodicity, measure and target year/month. Keep every observed U.S. guidance item in this baseline count; an ID_GUIDANCE record is not a baseline eligibility requirement. This follows footnote 7 on page 17, which says all guidance types are covered and VolDisc is calculable for all firms, and avoids adding a filing-date ID restriction absent from page 26. For a uniquely linked ticker with no record in the window, retain a zero record count. Distinguish zeros with both an ID and the selected ticker link active through the full window from provisional zeros where full-window support is absent. An unresolved ticker link stays missing and is excluded; it is never set to zero. ID activity at filing, ID activity on ANNDATS and through the horizon are retained as diagnostics and sensitivities.
7. Preserve two identity/coverage checks. `variant_id_events` compares direct U.S. DET_GUIDANCE records with the subset whose U.S. ID_GUIDANCE interval is active on ANNDATS, at the same sample and rank endpoints. `variant_ticker_dates` re-links the same selected PERMNO to date-valid IBCRSPHIST ticker intervals on each ANNDATS. If multiple ticker links identify the same PERMNO event key, count that key once and report the number of such collisions. `variant_ticker_fullwindow` isolates observations whose filing-date ticker link is open-ended or reaches the twelve-month endpoint; `variant_ticker_frame` isolates an ID active at filing; and `variant_fullwindow_id` requires the ID to remain active through the endpoint. These reveal observed zero support and the effects of ticker and ID timing without conditioning the main sample on ID coverage.
8. For the primary all-unique-ticker panel, group pooled decile ranks with ties preserved and rescale observed group endpoints to 0–1. Keep Loss at 0/1 so its full binary contrast is one unit. Report within-filing-year rank alternatives. All four Table 3 regressions use the same complete accounting/return population and unique-ticker outcome sample. The panel includes firm effects only in columns (2) and (4), clusters by GVKEY and actual filing date, and retains singletons in the reported fit to match the paper's unchanged N; the default singleton-dropping sensitivity is reported separately.

## Samples, estimate comparisons and variants

The pre-control filing bridge found 155,013 positive-word 10-K/10-K405 filings. Two lacked RDATE, 1,154 had RDATE at or after filing, and 1,496 had RDATE more than 365 days earlier, leaving 152,361. There were 113,868 filings with one date-valid GVKEY, 34,840 without such a link, and 3,653 with ambiguous dated links. The nearest eligible annual Compustat match within seven days covered 102,217 filings; the unique GVKEY/FYEAR rule retained 101,760 and excluded 348 tied firm-years. This measurement population has 87,093 standard 10-K observations and 14,735 10-K405 observations.

The final accounting and return screen retains 74,837 firm-years, including 981 missing SPI values. A unique best-score filing-date ticker is available for 71,625; 3,212 unresolved ticker links remain missing and are excluded. Of the 71,625, 56,700 have a U.S. Guidance ID active on filing date and 14,925 do not (14,923 have no ID history; two have an inactive ID). The primary includes all 71,625 unique-ticker firm-years. Direct DET_GUIDANCE counts are positive for 33,114 and zero for 38,511. Among the zero outcomes, 20,817 have both the selected ticker and an ID active through the full 12-month window; 17,694 are provisional zeros. ID is active through the endpoint for 55,038 rows, and the filing-date ticker link reaches the endpoint for 63,324. Of the 14,925 without an ID active at filing, none has a direct guidance record in the window.

The direct count exceeds the event-date ID-active count by 16 items in 10 firm-years, all with an ID active at filing but inactive on the event date. Six firm-years gain one item, two gain two, and two gain three. Relinking the selected PERMNO to date-valid IBCRSPHIST tickers changes the count in 186 firm-years; no same-firm event key has competing tickers. These differences are preserved as coverage and identity checks rather than used to select the primary measure.

Every Table 3 coefficient is an outcome-unit difference for a full 0–1 change in ReadIndex or Length; Loss remains the full 0/1 contrast. The exported tables show coefficients, parenthesized two-sided p-values with the paper's two-tail star levels, N and total/adjusted R-squared. Native Stata receipts provide unrounded estimates, standard errors, t statistics and cluster counts. The paper reports focal coefficient/t pairs (0.98, 7.40), (1.51, 9.63), (2.90, 21.32) and (4.32, 22.63), N=72,366 and total R² of 0.184, 0.612, 0.204 and 0.631. The current executed results and differences are reported in review.md.

The four assigned baseline fits are the four Table 3 contrasts. Other tables are explicitly labeled construction or timing checks: direct versus ID-active event records; fixed filing-date ticker versus event-date ticker link; file-date ID and full-window ID/ticker coverage; announcement-time items versus time-collapsed items, announcement days and ACTDATS; mean versus median industry-year ROA; pooled versus filing-year deciles; standard 10-K-only versus K+405 PCA training; estimated versus Appendix A weights; missing SPI treatment; and FE singleton handling. Variants use the same broad-sample rank endpoints when the comparison is about sample or outcome coverage; the underlying sample and rank convention are disclosed on each table or in the corresponding notes.

## Portable replay: manual clean-copy route

1. Make a private working copy of the delivered build.sas, stata.ipynb, design.md and submission.json. Create empty `data/`, `tables/`, `figures/` and `runtime/` directories there. Run from that clean working directory; do not use the registered private attempt as the replay directory.
2. On a licensed local SAS/WRDS setup, set `ACCTREPL_SAS_ROOT`, `ACCTREPL_SAS`, `ACCTREPL_SAS_WORK`, `ACCTREPL_SAS_AUTOEXEC` and `ACCTREPL_STATA`. Bind each `ACCTREPL_INPUT_n` to the complete local file matching the preparation locator:

   | Binding | Relative source file |
   | --- | --- |
   | `ACCTREPL_INPUT_1` | `ibes/guidance/det_guidance.sas7bdat` |
   | `ACCTREPL_INPUT_2` | `comp/d_na/funda.sas7bdat` |
   | `ACCTREPL_INPUT_3` | `crsp/a_stock/msf.sas7bdat` |
   | `ACCTREPL_INPUT_4` | `crsp/a_ccm/ccmxpf_linktable.sas7bdat` |
   | `ACCTREPL_INPUT_5` | `ibes/guidance/id_guidance.sas7bdat` |
   | `ACCTREPL_INPUT_6` | `wrdsapps/linking/iclink/ibcrsphist.sas7bdat` |
   | `ACCTREPL_INPUT_7` | `sec/common/wciklink_gvkey.sas7bdat` |
   | `ACCTREPL_INPUT_8` | `sec/sa/wrds_nlpsa.sas7bdat` |
   | `ACCTREPL_INPUT_9` | `sec/exhibits.sas7bdat` |

3. From the clean working directory, run the ordinary SAS build and keep the native log and listing in `runtime/`:

   ~~~sh
   "$ACCTREPL_SAS" -nodms -work "$ACCTREPL_SAS_WORK" -autoexec "$ACCTREPL_SAS_AUTOEXEC" -sysin build.sas -log runtime/build.log -print runtime/build.lst
   ~~~

4. In Stata 18, import the declared SAS sample, verify it and save the registered handoff:

   ~~~stata
   import sas using "data/voldisc_main.sas7bdat", clear
   assert _N > 0
   isid gvkey fyear
   save "data/reg.dta", replace
   ~~~

5. Set the clean-copy Stata ado search path to the installed project ado library, then execute the code cells in `stata.ipynb` in order. The project library is `../../../resources/ado` when the notebook is under `output/reproductions/packages/W3122770007/attempt_XX`; for a copy elsewhere set `ACCTREPL_ADO` to that installed library and point the copied notebook's adopath line there. The cells run the main table, actual-sample descriptives and all named coverage/specification sensitivities. Required commands are `reghdfe` (with `ftools`) and `esttab`/`estpost` from `estout`. No additional SAS package or code helper is required.

The registered runner performs the same import using the submitted sas_file, checks nonempty data and the declared `gvkey fyear` key, writes data/reg.dta and executes each Stata cell in a fresh session.
