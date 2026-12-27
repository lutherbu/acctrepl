# Independent review findings

## Source, population and coding

I checked the assigned article PDF (SHA-256 `c04a832239b00023fc966cb4cd81ac8397b668715ce37906c485d282339552c8`) against the construction and model cells. The scope is Tables 3–6 in the original FY1995–2007 window. The definitions are on printed pp. 1296–1298 and Table 2; the baseline results and notes are on pp. 1302, 1304–1306 and 1308. The assigned results are the 14 sign-stratum fits in those four tables.

The Compustat construction uses annual U.S.-incorporated industrial, consolidated, domestic-source, standard records with assets of at least $10 million and valid CIK, then requires complete tax/income components under the printed rules and nonzero foreign tax or pretax income. Table 3 uses raw `PI>0` and `PI<=0`; Tables 4–6 use raw domestic and foreign income signs, with zero in the nonpositive cells. The build joins the exact report date to one 10-K or 10-K405 accession filed 1–365 days later. It aggregates paired Exhibit 21 sections within an accession and excludes multiple-accession CIK/report-date keys rather than selecting a competing filing. Fiscal year, not filing year, controls sample membership.

The parser checks both cleaned SEC text with direct Exhibit 21 delimiters and the original filing's `<TYPE>EX-21` document layout. It accepts the documented suffix forms only when their opening and closing Exhibit 21 suffixes pair. Header checks bind accession, CIK, form and period of report to the indexed filing. CIKs are compared after leading-zero normalization, and multiple CIKs in a header remain unresolved. The current flags contain 11,175 usable texts (11,174 ordinary usable bodies and one explicit “no subsidiaries” statement), 98 unresolved identity/multi-registrant cases and 10 unavailable bodies. Two exact original filings are used as fallback; the remaining 10 cases are not treated as no-haven years. No generic word “haven” is used as a positive classifier; the match is against Table 1 jurisdiction names.

Table 1 has 53 printed labels and 52 entities after the Macao/Macau alias is deduplicated. Both spellings are searched in literal mode, then counted once. Broad matching normalizes punctuation and line breaks and applies longest compound matches first. It prevents `NEW JERSEY` from creating a Jersey hit, keeps Northern Ireland from matching Ireland, and keeps Dominica from matching Dominican Republic. British and U.S. Virgin Islands remain distinct; BVI and unprefixed Virgin Islands are marked as broad aliases. The paper's underlying four-source 2008 matrix is not in the prepared handoff, so its three-of-four threshold cannot be independently recomputed; the printed list is the primary definition and literal matching is a sensitivity. The phrase scan also cannot determine whether a country word in an Exhibit 21 company name denotes the subsidiary's operating location. This is a text-measurement limitation, not evidence that an unavailable body is a negative.

The construction has 11,283 unique one-accession links after its filing exclusions and 11,175 usable text classifications. Before text/control eligibility the primary model sample is 9,913 firm-years for 1,974 firms. This is materially below the article's 15,231 multinational firm-years and 3,433 firms. The observed header and body restrictions explain documented loss, but the available evidence does not assign every gap to data vintage. All 13 fiscal years have usable text. The locally prepared `Table 1` input is 906 bytes (SHA-256 `fb30175c454760e211b480ec53e5192a765739ff5d2900b2ac8f3624cabffa0a`); it matches the printed table, while the original worksheet behind the historic three-of-four rule remains unavailable.

Accounting inputs follow the paper's definitions: `TXWW=TXT-TXDI`, `TXFED=TXFED+TXS` with missing `TXS` set to zero only when `TXFED` is observed, and foreign tax expense is `TXFO`; amounts and income components are divided by assets. Missing `XAD`, `XRD` and `DLTT` are set to zero before scaling. The numbered missing-value rules are applied sequentially with explicit nonmissing equality guards. The baseline keeps printed Rule 4, including its condition that can replace an observed nonzero `TXFO` with zero when `PIFO` is missing and `TXFED=TXWW`; two nonzero values are affected in the construction diagnostics. Printed Rule 9 is self-referential (`TXWW-TXFO`) and leaves a missing `TXFO` missing. The corrected comparison sets missing `PIFO` to zero under the Rule 4 equality and uses `TXWW-TXFED` for Rule 9. It does not overwrite observed source inputs. On common model support the scaled tax rates coincide; the separately fitted corrected-rule universe adds 55 eligible rows and 12 firms. Neither version is chosen to improve agreement. A directly observed six-input fit is a sample restriction, and `Table 2` input identity discrepancies are retained as diagnostics rather than overwritten.

`HAVENYEAR` is the current-year Exhibit 21 flag. `HAVENFIRM` is formed over each firm's eligible observed FY1995–2007 parent history before sign splits and robust weighting; a known positive remains positive despite an unavailable year, while a never-haven value is zero only with complete eligible text history. The flag is constant within firm and uses no years outside the study window. There are 1,338 current-negative observations with a positive lifetime flag. NOL uses prior-year `TLCF>0`; 3,638 rows have a missing lagged value and are coded zero in the baseline. The observed-only NOL table is explicitly labelled a mechanical common-support check: 6,275 rows have observed lagged TLCF, on which both NOL definitions are identical. One high-influence row per PI stratum is removed by `rreg`, leaving 6,273 rows before positive-weight filtering. The final N is 4,667/1,434. This check does not test the baseline missing-as-zero assumption on the 3,638 missing-lag rows.

The equation cells include the income-component terms and their `HAVENYEAR`, `HAVENFIRM`, NOL, `LNAT`, `DLTT`, `XAD` and `XRD` interactions, with a constant and no separate control main effects, consistent with the printed equations. Sign groups are determined before centering. Each income term and already-formed interaction is centered within its sign stratum; binary variables and the dependent variable are not centered. The pooled-mean and uncentered cells keep membership fixed. Centering variants leave the rounded slopes and Ns unchanged because each separately fitted column shift is absorbed by the stratum-specific constant. No terms or rows were altered to improve fit.

## Baseline sample sizes and fit

The article reports positive-final-weight Ns. In the reconstruction, `N` is the positive-weight `reghdfe` sample and `N before weights` is the sample after Stata `rreg`'s internal influence screen. The three-decimal exported tables use coefficient and two-sided p-value rows; native logs retain coefficients, clustered standard errors and exact p-values. In this table, the first number in each pair is the article and the second is the reconstruction.

| Table / stratum | N | Adjusted R² |
|---|---:|---:|
| 3, PI > 0 | 10,285 / 7,278 | 0.849 / 0.8231 |
| 3, PI ≤ 0 | 4,304 / 2,298 | 0.014 / 0.0078 |
| 4, D+ F+ | 6,842 / 5,726 | 0.857 / 0.8479 |
| 4, D+ F0 | 2,661 / 912 | 0.889 / 0.8573 |
| 4, D0 F+ | 2,398 / 1,944 | 0.473 / 0.5027 |
| 4, D0 F0 | 2,600 / 960 | 0.010 / 0.0408 |
| 5, D+ F+ | 6,838 / 5,721 | 0.858 / 0.8392 |
| 5, D+ F0 | 2,654 / 912 | 0.896 / 0.8699 |
| 5, D0 F+ | 2,300 / 1,714 | 0.011 / 0.0295 |
| 5, D0 F0 | 2,448 / 796 | 0.001 / 0.0068 |
| 6, D+ F+ | 6,728 / 5,557 | 0.786 / 0.8405 |
| 6, D+ F0 | 2,312 / 867 | 0.109 / 0.1148 |
| 6, D0 F+ | 2,387 / 1,957 | 0.627 / 0.6836 |
| 6, D0 F0 | 2,486 / 987 | 0.035 / 0.0402 |

Before the influence screen, Table 3's raw rows are 7,426/2,487 and the `rreg` samples are 7,424/2,485. Tables 4–6 each start from the same 9,913 complete parent rows, but stratify them by the raw income signs. The nonzero weights are separately generated for each of the 14 fits; the N differences are not a common complete-case screen. All native fits are full rank (nine coefficients in Table 3, 17 in Tables 4–6). The `rreg` and positive-weight `reghdfe` point estimates match at six decimal places.

## Research-interest estimates and inference

For Table 3 the paper reports `PI` coefficients of 0.359*** and 0.001*, with `PI×HAVENYEAR` of −0.015** and 0.001. The positive-income reconstruction gives `PI=0.406080` (clustered SE 0.007732, p<0.001) and `PI×HAVENYEAR=−0.000228` (SE 0.004502, p=0.960). The negative/nonpositive fit gives `PI=−0.000050` (SE 0.000692, p=0.943) and `PI×HAVENYEAR=−0.000311` (SE 0.001276, p=0.812). The negative-income PI estimate rounds to −0.000 in the exported table; the unrounded result is reported here. The principal finding does not reproduce: the positive-sample haven-year interaction is near zero and nonsignificant, versus the article's −0.015 at 5%.

Tables 4–6 report domestic and foreign income slopes and their `HAVENYEAR` interactions. The following gives reconstructed coefficient (two-sided p-value), followed by the article's printed coefficient and significance marker. `D` is `PIDOM`, `F` is `PIFO`, `+` means strictly positive, and `0` includes zero.

| Table / stratum | D slope | F slope | D × HAVENYEAR | F × HAVENYEAR |
|---|---|---|---|---|
| 4, D+ F+ | 0.415241 (<0.001) / 0.358*** | 0.334400 (<0.001) / 0.313*** | 0.020904 (0.002) / 0.005 | −0.046644 (0.018) / −0.032** |
| 4, D+ F0 | 0.417195 (<0.001) / 0.386*** | 0.355877 (<0.001) / 0.181*** | −0.009941 (0.407) / −0.012 | 0.096043 (0.004) / 0.014 |
| 4, D0 F+ | 0.014194 (0.002) / 0.008*** | 0.138900 (<0.001) / 0.240*** | 0.001245 (0.537) / 0.004** | −0.047188 (0.010) / −0.026 |
| 4, D0 F0 | 0.002317 (0.172) / 0.000 | −0.010468 (0.154) / −0.004*** | 0.003623 (0.135) / 0.000 | −0.009864 (0.073) / 0.002 |
| 5, D+ F+ | 0.409278 (<0.001) / 0.357*** | 0.026256 (0.124) / 0.044*** | 0.015437 (0.009) / −0.000 | −0.018978 (0.180) / −0.013 |
| 5, D+ F0 | 0.435048 (<0.001) / 0.388*** | 0.246615 (<0.001) / 0.191*** | −0.023096 (0.031) / −0.010 | 0.083372 (0.005) / 0.048* |
| 5, D0 F+ | 0.000285 (0.862) / 0.002*** | 0.001298 (0.754) / 0.002 | −0.000681 (0.090) / −0.001 | 0.001191 (0.749) / 0.005 |
| 5, D0 F0 | 0.000436 (0.054) / 0.000*** | −0.000017 (0.973) / 0.000 | −0.000165 (0.607) / −0.000 | 0.002323 (0.157) / 0.002 |
| 6, D+ F+ | −0.008408 (0.012) / −0.003** | 0.366834 (<0.001) / 0.260*** | 0.000735 (0.645) / −0.000 | 0.003340 (0.663) / −0.014** |
| 6, D+ F0 | −0.003929 (0.015) / 0.000 | 0.040658 (0.001) / −0.004*** | 0.000602 (0.606) / 0.000 | −0.002619 (0.560) / 0.004*** |
| 6, D0 F+ | 0.009275 (0.051) / −0.002 | 0.288907 (<0.001) / 0.209*** | −0.002326 (0.316) / −0.001 | −0.035164 (0.016) / −0.039** |
| 6, D0 F0 | 0.001749 (0.011) / 0.000** | 0.005243 (0.120) / −0.001** | −0.000652 (0.419) / 0.000 | −0.005332 (0.229) / 0.001** |

The estimates differ materially in several strata, with no uniform direction. For example, the positive domestic/foreign profit Table 4 foreign slope is 0.334400 versus 0.313; the Table 5 positive-profit foreign federal slope is 0.026256 and is nonsignificant versus 0.044***; and the Table 6 positive-profit foreign slope is 0.366834 versus 0.260***. Interactions also change sign or significance in several columns. These comparisons are not causal effects; they are the reported conditional rates and incremental slopes from the paper's sign-stratified models.

The author leaves the robust weight function, tuning and cluster-sandwich details unspecified. This reconstruction uses Stata `rreg` point estimates and final weights followed by fixed-weight `reghdfe` WLS with GVKEY and fiscal-year clustered covariance. The clustered p-values use 12 residual degrees of freedom and 13 fiscal-year clusters. Nine Table 4–6 covariance matrices receive the Cameron–Gelbach–Miller PSD adjustment; in those same nine fits Stata reports no omnibus F because of collinearity or too few clusters. The model matrices remain full rank and individual coefficient inference is available, but the missing joint test and few-year-cluster sensitivity limit inference. The covariance is an explicit approximation, not an identified version of the authors' robust sandwich.

## Sensitivity checks and repairs

The broad and literal country versions are fitted on their 9,812-row common firm-history support. In the positive Table 3 stratum, the PI slope is 0.406 under broad matching and 0.440 under literal matching; both HAVENYEAR interactions are approximately −0.001 and nonsignificant. Other country interaction estimates also change in sign or size. These are different name-matching rules on the same observed support, not an independent re-estimation of the historic four-source matrix.

The corrected Rule 4/9 fits keep the baseline sample fixed for a common-support comparison and show identical scaled rates and estimates there. The larger corrected-rule universe has 55 additional eligible model rows and 12 firms. The direct six-input estimate is explicitly a smaller sample restriction, not a same-record causal test of imputation. The NOL table now carries the title “NOL missing-lag common support (mechanical check)”; the estimate columns were not changed. The NOL comparison cannot identify the effect of coding missing lagged TLCF as zero because its common-support restriction removes every missing lag. The centering variants leave membership fixed and confirm that the chosen centering order does not change the rounded estimates.

I corrected the sensitivity label in `stata.ipynb` and regenerated the four `table3_nol_sensitivity` exports through the registered Stata runner. The row counts and estimates are unchanged. The reviewed files validate for all 14 assigned scopes. All 26 Stata cells were refreshed in the registered review attempt, and only the NOL cell was rerun after the label correction; the SAS and Stata handoff hashes remained unchanged. `D/haven_checks102.py` independently verified all 14 baseline `rreg`/positive-weight coefficient pairs, the 9,913-row base sample, sign membership, lifetime/current-year flags, lagged-NOL support, full design ranks, positive-weight Ns and 13-year clustering.

All assigned fits retain the article's original period and the best available observed inputs. The principal result, several income slopes and multiple haven interactions do not reproduce at the article's printed precision. The recorded usable-text restrictions, incomplete original source worksheet, ambiguous CIK headers, short/absent bodies, local source vintage, and unspecified author robust implementation prevent an exact benchmark reconstruction. No specification was chosen or adjusted to improve agreement.

The four baseline tables and sensitivity exports are in `tables/`; N and applicable fit statistics are included in every regression table. The four export formats were regenerated from Stata source, and CSV row widths, labels, RTF width and TeX compilation are checked separately. Full native logs and record-level intermediates remain private; `runtime/latest.json` is the aggregate run receipt.
