# W3123659572 original-period reconstruction

## Source and sample

The source is *Does Mandatory Adoption of IFRS Improve Accounting Quality? Preliminary Evidence*. The baseline construction follows the paper's sample and model definitions on pp. 7–16 and Tables 2, 5, and 6 on pp. 14 and 20–22.

The paper's Table 1 starts with 1,631 IFRS adopters for the income-smoothing/SPOS cohort, then retains complete matched pairs for the 543-firm MBE subset and 1,238-firm ACC subset. The build matches the base cohort first and derives the latter two samples from those same pairs. Each retained pair has three fiscal years in 2002–2004 and two in 2006–2007. Fiscal 2005 is absent from all estimation rows. The classification history uses 2000–2008 to identify the first DI observation and check the post-adoption status; the construction and match variables use the required years and one-year accounting lags.

The exact strong/weak flags come from the 35 country rows printed in Table 2 (p. 14; the paper repeats the partition on p. 19). The primary country key is FIC. COMP.G_FUNDA supplies firms outside the United States and Canada; COMP.FUNDA supplies the United States and Canada. Mandatory adopters must first report ACCTSTD=DI in 2005. A benchmark country is one marked non-adopting in Table 2, and firms with any observed DI year are excluded from the benchmark pool.

The screened annual input grain is source, GVKEY, and fiscal year. Ambiguous duplicate annual keys are excluded and counted. For each eligible firm, the matching variables are its 2002–2004 means of USD market value, book equity/market value, and income before extraordinary items/average assets. The penalty score uses the signed adopter means in all three denominators, as printed on p. 7. An adopter with a zero or missing denominator is counted and excluded from matching. Treatment firms are traversed in stable GVKEY order and benchmarks are not reused. The industry key is two-digit historical SIC from the 2004 record. If no unused benchmark remains in that industry and the same printed enforcement partition, the match relaxes industry while preserving enforcement, as specified in note 11 on p. 7. A reverse GVKEY traversal reruns the same candidate pool and score for order sensitivity.

## Measures and units

Annual fields use the source's historical standardized, industrial, consolidated Global or domestic North American records. CURCD and CURCDI remain separate. When adjacent reporting currencies differ, the previous annual balance-sheet or income-statement amounts are translated to the current currency using synchronized GBP legs observed on the previous fiscal date. Rates use the source's FROMCURD=GBP to TOCURD=currency direction; a conversion is available only when both legs are unique, positive, and observed on that exact date. No missing or conflicting rate is imputed. The annual currency check is distinct from the issue-date market-price conversion.

Global market value uses the annual header's primary IID. The issue price and issue shares must come from the same GVKEY, IID, and quote-date record. The price must be positive; shares, exchange code, CURCDD, and QUNIT must be observed. For a fiscal date with no quote, the build takes the latest valid quote on or before that date within ten calendar days. It converts that issue's CURCDD using synchronized GBP legs on the quote date and computes PRCCD / QUNIT × CSHOC, in USD millions. It does not aggregate other issue rows into the primary market value; their simultaneous dated support is counted. QUNIT remains in the data and a separate match-and-fit variant requires QUNIT=1 for Global firms. A direct price-times-shares continuity check on observed nonunit issues supports the per-share adjustment. North American market value is fiscal abs(PRCC_F) × CSHO, converted from CURCD; CSHO is in millions.

Net income is IB translated to the annual balance currency and scaled by average total assets, with lagged assets translated when required. ACC follows the balance-sheet formula on pp. 8 and 22: change in ACT minus change in CHE minus change in LCT plus changes in DLC and TXP minus DP, scaled by average assets. If either DLC or TXP at either endpoint is missing, both changes are set to zero as the paper directs on p. 8. CF is NI minus ACC. The remaining controls follow pp. 8 and 10: percentage sales growth, percentage common-share issuance, LT/CEQ, percentage change in LT, SALE/AT, log USD market value, and CF. Table 6 also includes (change in REVT minus change in RECT)/average assets, PPEGT/average assets, inverse USD-million assets, and book-to-market.

SPOS is one when raw NI is from 0.00 through 0.01, inclusive. MBE is one when actual annual EPS is at least the final eligible I/B/E/S annual median forecast. I/B/E/S observations require annual EPS, FPI 1, positive estimate count, nonmissing actual and median, matching actual and estimate currency, exact fiscal-period end, and STATPERS strictly before the actual announcement. The last STATPERS before announcement is selected. International links use the dated issue SEDOL six-character stem; North American links use CUSIP8. Cross-company identifier collisions and multiple eligible rows on the final forecast date are excluded. The actual and forecast values, dates, currency, and estimate count are retained in the private handoff for aggregate verification.

All continuous model variables are winsorized at the 1st and 99th percentiles using the local winsor2 command. Binary outcomes, IFRS, and Post are not winsorized. The published logistic regressions are estimated with industry indicators and firm-clustered standard errors. Table 6 is OLS with the same industry fixed effects and firm-clustered standard errors. The required template displays coefficients and p-values in parentheses; the native logs retain the full coefficient, standard error, and fit output. Estimation-sample descriptives are split into pooled, strong-law, and weak-law panels, each exported in Markdown, RTF, CSV, and TeX. No sample or definition is selected based on agreement with the paper.

## Variants

The reverse-order matching uses the same pre-period candidate set, same enforcement restriction, same-industry priority, zero-denominator rule, score, and no-replacement rule. The QUNIT=1 variant reconstructs pre-period matching MVE and BTM from observed QUNIT=1 Global issues, rematches the same base candidate definition on that restricted market-value support, and uses its own matched panel for the same three outcomes and enforcement partitions. North American firms have no daily quotation-unit restriction. These variants are reported separately from the nine assigned baseline fits.

## Inputs

The seven verified bindings are:

| Binding | Source | Confirmed file size |
| --- | --- | ---: |
| ACCTREPL_INPUT_1 | COMP.G_FUNDA (g_funda.sas7bdat) | 3,964,534,784 bytes |
| ACCTREPL_INPUT_2 | COMP.G_SECD (g_secd.sas7bdat) | 154,944,667,648 bytes |
| ACCTREPL_INPUT_3 | COMP.FUNDA (funda.sas7bdat) | 7,258,374,144 bytes |
| ACCTREPL_INPUT_4 | IBES.STATSUM_EPSINT (statsum_epsint.sas7bdat) | 4,068,999,168 bytes |
| ACCTREPL_INPUT_5 | IBES.STATSUM_EPSUS (statsum_epsus.sas7bdat) | 2,774,728,704 bytes |
| ACCTREPL_INPUT_6 | COMP.G_EXRT_DLY (g_exrt_dly.sas7bdat) | 71,630,848 bytes |
| ACCTREPL_INPUT_7 | Printed Table 2 country partition CSV | 883 bytes |

ACCTREPL_INPUT_7 is opened as the assigned CSV file. Its checksum is 957754c62c84e46fa612b056c2179c3906f074ed76535773a6971fda3f6176ed. The frozen reproduce-accounting-models skill tree digest is 3f582b0accc60c3e35f78eb938368462368a3e198d2b1babb1ef300b5d747143, verified against the assigned work item before construction.

## Results and limits

The constructed handoff contains 13,280 source-GVKEY-year rows. The baseline complete-pair samples contain 1,271 SPOS pairs (1,042 strong-law; 229 weak-law), 115 MBE pairs (92; 23), and 1,154 ACC pairs (967; 187). Same-industry matches were relaxed in 3 baseline pairs, 2 reverse-order pairs, and 3 QUNIT=1 pairs; no numerical score ties occurred. The reversed traversal retains 1,271 SPOS and 1,154 ACC pairs but 117 MBE pairs (93; 24). The QUNIT=1 alternative retains the baseline pair counts and has no nonunit Global quotations in its matched Global support.

The effective estimation Ns, firm clusters, and logistic perfect-prediction losses are:

| Outcome/specification | Complete pairs (all / strong / weak) | Estimation N (all / strong / weak) | Firm clusters (all / strong / weak) | SIC prediction losses (all / strong / weak) |
| --- | ---: | ---: | ---: | ---: |
| SPOS baseline | 1,271 / 1,042 / 229 | 12,615 / 10,326 / 2,201 | 2,529 / 2,071 / 445 | 95 / 94 / 89 |
| MBE baseline | 115 / 92 / 23 | 1,145 / 914 / 228 | 230 / 184 / 46 | 5 / 6 / 2 |
| ACC baseline | 1,154 / 967 / 187 | 11,540 / 9,670 / 1,870 | 2,308 / 1,934 / 374 | 0 / 0 / 0 |
| SPOS reverse order | 1,271 / 1,042 / 229 | 12,555 / 10,277 / 2,202 | 2,517 / 2,061 / 445 | 155 / 143 / 88 |
| MBE reverse order | 117 / 93 / 24 | 1,166 / 926 / 237 | 234 / 186 / 48 | 4 / 4 / 3 |
| ACC reverse order | 1,154 / 967 / 187 | 11,540 / 9,670 / 1,870 | 2,308 / 1,934 / 374 | 0 / 0 / 0 |
| SPOS QUNIT=1 | 1,271 / 1,042 / 229 | 12,615 / 10,326 / 2,201 | 2,529 / 2,071 / 445 | 95 / 94 / 89 |
| MBE QUNIT=1 | 115 / 92 / 23 | 1,145 / 914 / 228 | 230 / 184 / 46 | 5 / 6 / 2 |
| ACC QUNIT=1 | 1,154 / 967 / 187 | 11,540 / 9,670 / 1,870 | 2,308 / 1,934 / 374 | 0 / 0 / 0 |

The logit losses above are Stata's `obs not used` counts when two-digit SIC indicators predict an outcome perfectly. They are estimation omissions after matching, not extra sample screens. The MBE sample is much shorter than the published 543-adopter cohort because usable dated, same-currency forecast links and five-year complete pairs overlap on fewer firms. The primary pairs preserve exact enforcement matching, and the retained MBE records have nonmissing forecast dates and currencies.

The three Table 6 clustered regressions have no estimable joint F statistic: the clustered covariance is rank deficient where an industry dummy has only one firm, giving 4/3/6 singleton industries in pooled/strong/weak baseline fits. The numerator degrees of freedom are 73/73/55, rather than 77/76/61. The reverse fits have 4/3/4 singleton industries and the QUNIT=1 fits 4/3/6. Individual coefficient tests, R-squared, and adjusted R-squared remain available; no missing joint F is replaced with a constructed statistic.

The selected country field is FIC; LOC is retained for review but not used as a second country definition. Global market value uses the annual primary IID and allows a prior quote date within ten days, so other share classes or a longer quote gap can change measured market capitalization. International SEDOL stems and annual North American CUSIP8 are only used when fiscal-period, currency, and uniqueness restrictions leave a unique link. The source does not specify a matching traversal order or a detailed industry code; the declared choices and reverse-order sensitivity make those assumptions visible. Published sample counts are comparison points and are not matched by changing definitions.

## Portable replay

Use an explicit manual clean-copy route. Make a fresh private copy of this attempt's code and notebook files, set the working directory to that copy, and restore the seven inputs under the exact source IDs shown above. Set ACCTREPL_INPUT_1 through ACCTREPL_INPUT_7 to the corresponding local filenames. The SAS code opens inputs 1–6 as read-only SAS libraries and input 7 as a direct CSV file. Set ACCTREPL_SAS and ACCTREPL_STATA to the installed SAS 9.4 and Stata 18 executables. Set ACCTREPL_ADO_PATH to the Stata ado directory containing winsor2 when running from a detached copy. The notebook otherwise uses the checkout-relative project ado path, which rebases to ../../../resources/ado in the installed package. esttab and estpost from estout must already be on Stata's standard search path.

Before the first command, create empty data/, data/ifrs_matched_panel/, tables/, figures/, runtime/work/, and runtime/sasuser/ folders. Run the SAS build from the clean copy:

~~~sh
"$ACCTREPL_SAS" -nodms -noterminal -work runtime/work -sasuser runtime/sasuser -rsasuser -memsize 16G -sortsize 2G -sysin build.sas -log runtime/build.log -print runtime/build.lst
~~~

Then use Stata 18 to create the declared handoff:

~~~stata
import sas using "data/ifrs_matched_panel.sas7bdat", clear
save "data/ifrs_matched_panel/reg.dta", replace
~~~

Open stata.ipynb from the same attempt directory and run its baseline cells (t5_spos, t5_mbe, t6_acc) followed by the variant cells. Every code cell reloads data/ifrs_matched_panel/reg.dta and creates four regression exports plus pooled, strong-law, and weak-law descriptive exports under tables/. Set ACCTREPL_ADO_PATH to the Stata ado directory containing winsor2 when running from a detached copy. The notebook otherwise uses the checkout-relative project ado path, which rebases to ../../../resources/ado in the installed package. esttab and estpost from estout must already be on Stata's standard search path. The workflow requires SAS 9.4 and Stata 18. The manual route does not use a campaign runner or machine-specific paths.
