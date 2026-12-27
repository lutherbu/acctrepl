# Design and construction

## Scope

This attempt reconstructs the four original-period Table 6 specifications selected in the registered work item: A1 and A3 with in-sample UNA, and B1 and B3 with industry leverage. The target observation period is fiscal years 2003–2006. Each column has 11 slopes and a constant: 12 coefficients including the constant, plus residual degrees of freedom. Each fit was checked for full design rank and positive residual degrees of freedom before interpretation.

The dependent variable is the positive loss magnitude in goodwill impairment divided by prior-year assets. The baseline specification includes InfoAsym, CovDebt, Bonus, Delist, Tenure, one segment measure, one unverifiability measure, Size, PropGw, BHRet, and NumQtrBTM. AsstPrc and next-year returns are not part of these four assigned columns.

## Sample and annual fundamentals

The paper defines year t observations as fiscal years 2003–2006. The construction identifies consecutive annual fiscal observations and preserves the following screens separately in the attrition record: at least $1 million in goodwill at t−2; book equity below market equity at t−2; BTM above one at t−1 and t; and positive beginning-of-year goodwill at t. The reported main sample is 124. The two segment specifications report 123; an absent business-segment record remains missing and is not imputed.

Annual BTM is computed before goodwill impairment by adding the source-sign loss magnitude, `max(-GDWLIP, 0)`, to book equity and dividing by market equity. The same positive loss magnitude is the primary Imp numerator. Missing or combined impairment entries are zero for Imp as the paper specifies. `abs(GDWLIP)` is retained as a separate sign sensitivity; positive raw entries are tracked as opposite-sign observations, not treated as positive losses. Quarterly BTM uses the same source-sign convention, with an absolute-value count retained as a sensitivity. In the four baseline samples, source-sign and absolute-value Imp and NumQtrBTM are identical. Missing PRSTKCC is never coded as zero. Currency-dependent ratios require compatible currency codes and valid denominators.

NumQtrBTM requires all four fiscal quarters in year t with valid quarterly book equity, goodwill-impairment, shares, and price fields. The count is the number of those quarters with BTM above one. Incomplete quarter coverage remains missing. Size is log beginning assets, PropGw is beginning goodwill divided by assets at t−2, and Imp is the paper-defined impairment over beginning assets.

## Supplementary proxies and joins

The paper defines InfoAsym as one when the firm exhibits positive net share repurchases or positive net insider buying. PRSTKCC is missing for all 187 preliminary CEQ screen candidates, so it is not treated as zero. The observed primary repurchase proxy is PRSTKC minus SSTK greater than zero: cash stock purchases net of stock issuance proceeds. Gross PRSTKC and a decline in AJEX-adjusted shares outstanding are separate alternatives. The insider measure sums split-adjusted common-stock Form 4/5 purchases and sales in (t−1 fiscal year end, t fiscal year end], using dated CRSP names/NCUSIP and CCM links and deduplicating by transaction key before aggregation. Unmatched security histories remain unknown. Either observed positive component sets InfoAsym to one; if neither is positive and one component is unobserved, InfoAsym remains missing rather than zero.

Delist uses the contemporaneous exchange code and equals one for NASDAQ or AMEX. BHRet compounds monthly returns for the fiscal year using dated CCM links; missing links or returns are not set to zero.

CovDebt is current debt divided by t−1 assets, multiplied by an indicator for a qualifying goodwill-inclusive NET WORTH or explicitly qualifying NET INCOME covenant on a uniquely identified active loan at fiscal close. Borrower identity uses contemporaneous company name corroborated by dated ticker and valid security identity. Unknown, non-unique, inactive, or undisclosed covenant status is not coded as zero. Package/facility tranches are resolved to the borrower-period grain before construction. The timing-ambiguous TermChanges values are retained only for a separately labeled sensitivity.

Bonus and Tenure use the incumbent CEO as of fiscal year end. The frozen preparation supplies 26 receipt-verified annual DEF 14A sources; the SEC text files are read by input binding at execution. The helper resolves the Year and Bonus columns by their table positions. When Bonus spans several columns, it removes repeated colspan cells and standalone currency/footnote cells, accepts one informative value, and keeps conflicting values ambiguous. Explicit dashes remain separate from adjacent amounts. The code contains only source locators and generic role, date, and table parsing rules; names and compensation values are read from the bound filing at runtime. Each supported start date follows an anchored chief-executive-officer phrase and must match the unique surname candidate in the compensation rows for that table year. Role starts and ends are compared with actual fiscal datadates; a uniquely documented ExecuComp tenure remains primary, and a verified SEC appointment date supplies tenure when the ExecuComp incumbent or tenure is unavailable. Year-only starts carry lower and upper tenure bounds. Bonus is based on the distinct cash Bonus field, not non-equity incentive compensation. An unreported value is unknown; an explicit zero is zero. One proxy explicitly dates a compensation-row cash bonus payment to the following year, so the separately exported cash-timing sensitivity treats that row as unavailable for current-year cash. Separate transition checks use source-linked CEO role starts and ends to distinguish post-FYE appointments from the FYE incumbent. One proxy's narrative and table fiscal-year descriptions conflict; the printed compensation table supplies the primary row, and a sensitivity omits that proxy.

Business segments use contemporaneous business segment sales at the fiscal date. ln(Seg) is the log of the number of valid business segments. HHI is the sum of squared business-segment sales shares using the contemporaneous firm sales denominator; missing or unreconciled segment data remain missing. Geographic segments are excluded.

UNA is the in-sample midrank of the negative verifiability ratio, `(CHE + IVAO + IVAEQ − DLC − DLTT − PSTK)/(AT − LT)`, following the paper’s definition. CHE already includes cash and short-term investments, so IVST is not added again. IndLev is the within-fiscal-year midrank of distinct four-digit NAICS industry-year mean debt-to-assets. Industry means use contemporaneous U.S./USD peers with positive assets and observed current debt components. This build’s additional FIC=USA screen yields 28,767 peer firm-years and 1,071 industry-years (272, 266, 266 and 267 by fiscal year); a broader domestic-format/USD population without the FIC restriction has 32,226 firm-years and 1,085 industry-years. A scale sensitivity assigns each industry mean to its constituent firm-year peers and ranks those repeated values, weighting industries by peer counts. Table 1 reports IndLev for 124 observations with median 1,192, mean 1,163 and standard deviation 636. The construction keeps the paper’s distinct-industry ranking description and reports the peer-row scale sensitivity without rescaling or reversing ranks to force agreement with that table.

## Estimation and checks

The four targets use OLS with White heteroskedasticity-consistent standard errors. The registered `tables/table6_*` exports follow the template and report coefficients with p-values; the separately named `tables/table6_*_reported_se` tables report coefficients with robust standard errors to six decimals in the paper's format. Both regression table sets have Markdown, RTF, CSV, and TeX exports and include N, R-squared, and adjusted R-squared. Descriptive tables in the same formats report the variables' counts and moments on each model's estimation sample. The distinct-industry IndLev and corrected UNA ranks were checked before estimation. The Stata cells use the installed estout commands esttab, estpost, and estadd. All four baseline design matrices and HC1 covariance matrices have rank 12 and positive residual degrees of freedom.

| Fit | N; rank; residual df | Focal estimates (robust SE) | Adjusted R² (replication; paper) |
| --- | ---: | --- | ---: |
| A1: ln(Seg), UNA | 16; 12; 4 | ln(Seg) 0.026849 (0.030793) vs −0.0301 (0.0155); UNA −0.000424 (0.000643) vs −0.0008 (0.0004) | 0.051; 0.1296 |
| A3: HHI, UNA | 16; 12; 4 | HHI −0.045053 (0.098660) vs 0.0742 (0.0367); UNA −0.000290 (0.000849) vs −0.0008 (0.0004) | −0.019; 0.1267 |
| B1: ln(Seg), IndLev | 18; 12; 6 | ln(Seg) 0.005241 (0.025004) vs −0.0241 (0.0149); IndLev 0.000499 (0.000311) vs 0.000026 (0.0000) | 0.187; 0.1114 |
| B3: HHI, IndLev | 18; 12; 6 | HHI −0.009955 (0.072164) vs 0.0602 (0.0361); IndLev 0.000492 (0.000299) vs 0.000025 (0.0000) | 0.185; 0.1097 |

The paper’s four selected columns report N=124. The reconstruction has a much smaller usable intersection: 127 screened firm-years, 123 with all four usable quarters, 106 with valid business-segment count and HHI, 109 with BHRet, 26 with a unique ExecuComp incumbent, 52 with a known combined Bonus, and 43 with CovDebt (31 genuine zeros, 84 missing). There are 22 source-supported SEC tenure dates and no ExecuComp/SEC tenure disagreement. A1 and A3 use the same 16 rows; B1 and B3 use the same 18 rows. The B samples share all 16 A rows and add two observations without UNA. Model counts are not forced to the paper’s 123/124 benchmarks.

The model matrices and HC1 covariance matrices are full rank, but leverage and inference remain fragile. Maximum observation leverage is 0.99696, 0.99597, 0.98703, and 0.98738 for A1, A3, B1, and B3. A single observation contributes 53.59%, 52.19%, 67.57%, and 58.40% of the respective HC1 variance estimate for InfoAsym. The residual degrees of freedom are only 4 or 6, so the estimated slopes and finite-sample inference are highly sensitive to individual observations.

The baseline InfoAsym slopes are −0.126675 (0.058094), −0.126628 (0.061988), −0.098070 (0.043349), and −0.099232 (0.043859) for A1, A3, B1, and B3. The paper reports −0.0213, −0.0231, −0.0183, and −0.0198 with standard errors near 0.02 and no stars. The baseline segment slopes also differ in sign from the paper in A1 and B1, and both HHI slopes differ in sign from the paper in A3 and B3. The standardized p-values use Stata's residual-degrees-of-freedom reference (4 or 6); the article reports White standard errors and stars, but not exact coefficient p-values or a test reference distribution. The small-sample stars are therefore not treated as direct evidence of agreement.

The proxy and measurement sensitivities use the same baseline definitions and do not replace the registered models. Excluding the explicitly following-year cash payment removes only one row: cash-timing samples are N=15/15/17/17 with residual df 3/3/5/5. The Bonus slopes are −0.047952 (0.051062), −0.050622 (0.055870), −0.066398 (0.053648), and −0.065460 (0.053559). The five ExecuComp-only rows remain in this sensitivity. Switching off the proxy with conflicting fiscal-year prose leaves every baseline Bonus value unchanged because the supported ExecuComp fallback agrees on the final rows; the source-sign and absolute-value Imp and NumQtrBTM values also agree exactly on all four baseline samples.

The split-adjusted share-count InfoAsym variant is identified but extremely fragile: N=13/13/14/14, rank 12, residual df 1/1/2/2, and maximum leverage 0.9998/0.9997/0.9993/0.9988. Its InfoShare slopes are −0.170052 (0.212849), −0.105453 (0.255974), −0.149894 (0.196404), and −0.121355 (0.207548). These are disclosed as a sensitivity with very limited degrees of freedom.

The peer-expanded IndLev scale sensitivity has N=18 and rank 12 in B1 and B3. Its slopes are 0.0000259 (0.00000959) and 0.0000271 (0.00000939), compared with the distinct-industry primary slopes 0.000499 (0.000311) and 0.000492 (0.000299). In the shared B sample, the primary rank SD is 76.7 and the peer-row rank SD is 1,840.9; the associated one-SD effects are approximately 0.038/0.038 and 0.048/0.050 in Imp units. The scales are highly correlated (0.975 across the 127 candidate rows). The peer-row sensitivity is close to the reported Table 6 coefficient scale; the primary remains the paper-text distinct-industry construction, and no scale is rescaled to improve agreement.

Other pre-specified checks cover CEO transitions and date bounds, the 124-versus-123 segment count, borrower/covenant uniqueness, all-four-quarter coverage, rank construction and source components. CHE was counted once in UNA because it includes cash and short-term investments; IVST is not added again. The corrected rank has 114 nonmissing values, minimum 1, maximum 114 and mean 57.5. These variants and the four baseline samples are reported separately rather than used to tune definitions.

## Source trail and replay

Definitions were checked against the assigned paper, especially pages 7–9 (selection), 11–14 (proxies), 15 (model and quarterly control), and 26–27 (Table 6). The frozen `preparation.json` records the reviewed inputs, fields, identifiers, locators and receipt hashes. The released `work_item.json` fixes the four model/result-set mappings and maps input IDs to the individual `ACCTREPL_INPUT_n` environment variables. The code reads source files through those runner bindings and does not embed source rows, issuer names, compensation amounts or extracted appointment dates.

For a clean replay, copy the published attempt directory to a fresh private working directory under the local checkout. `preparation.json` and `work_item.json` are at the attempt root beside `build.sas`, `submission.json`, `stata.ipynb`, and `scripts/`. Restore and verify the 39 approved inputs using the release-relative locators in `preparation.json`: the 13 catalog files must resolve under `ACCTREPL_SAS_ROOT`, and the 26 SEC proxy files must be present at their listed locators. The `work_item.json` `prepared_file_variables` mapping gives the literal `ACCTREPL_INPUT_1` through `ACCTREPL_INPUT_39` names for those inputs. Set each variable to its full local file path and set `ACCTREPL_SAS_ROOT` to the authorized catalog root. Put Python 3.12 with `beautifulsoup4` and `lxml` on `PATH` as `python`; `build.sas` calls `scripts/sec_proxy_extract.py` through that interpreter.

Before the native run, create `data/`, each of the four `data/table6_*/` handoff folders, `tables/`, `figures/`, `runtime/`, `runtime/sas-work/`, `runtime/sasuser/`, and `.work/` inside the copy. Run SAS 9.4 from the copy root so relative destinations stay inside it:

```sh
sas_u8 -nodms -work runtime/sas-work -sasuser runtime/sasuser \
  -sysin build.sas
```

Then, in Stata 18 from the same working directory, import each SAS output, check its key, and save the matching handoff recorded in `submission.json`:

```stata
version 18
set more off
import sas using "data/table6_a1_lnseg_una.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/table6_a1_lnseg_una/reg.dta", replace
import sas using "data/table6_a3_hhi_una.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/table6_a3_hhi_una/reg.dta", replace
import sas using "data/table6_b1_lnseg_indlev.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/table6_b1_lnseg_indlev/reg.dta", replace
import sas using "data/table6_b3_hhi_indlev.sas7bdat", clear
assert _N > 0
isid gvkey fyear
save "data/table6_b3_hhi_indlev/reg.dta", replace
```

After the handoff, execute the four Stata code cells in `stata.ipynb` in their file order: A1, A3, B1, then B3. Confirm that Stata resolves `esttab`, `estpost`, and `estadd` from `estout` with `which`; the resulting coefficient/p-value tables, reported-SE supplements, and estimation-sample descriptives are written to `tables/` in Markdown, RTF, CSV, and TeX. The optional `scripts/reproduction_runs.py` route requires the full local project checkout: its source hashes must match the PDF, parsed paper text, local catalog, assessment, and `skill_snapshot`, and its prepared-input resolver requires the local ignored `output/preparations/map.json` plus staged handoff. When those conditions hold, run `sync`, `validate`, `run --stage all`, and `validate --with-results` from the project root with `ACCTREPL_PROJECT_ROOT`, `ACCTREPL_SAS`, and `ACCTREPL_STATA` configured; the runner supplies input bindings from the preparation record. Keep restored inputs and native logs private.
