# Givoly and Hayn (2000), Equation (1), Table 5

## Source and target

I used the original article's Equation (1) on p. 6 and the rotated Table 5 on p. 22. The dependent variable is fiscal-year earnings per share divided by the share price at the start of that fiscal year. The regression is

**EPS/P = a0 + a1 DR + b0 R + b1(R x DR)**,

where **DR=1** if the annual return is negative and zero otherwise. The article's return window contains twelve monthly total returns, from month ends t-8 through t+3 relative to the fiscal-close month t. A zero return is in the nonnegative group. Table 5 reports an overall fit and nine calendar-period fits from 1950-1998.

The paper describes the 896-firm cohort as present from 1968 through 1998 (p. 9) and excludes regulated utilities (p. 8). The local input is a current-vintage Compustat file rather than the article's 1999 snapshot, so the construction does not force the published identities or observation counts. It requires a Compustat row in every fiscal year of 1968-1998 for the main cohort, then retains available earlier histories. The separate 1968-1997 cohort is a membership sensitivity.

## Inputs and field mapping

The four assigned, read-only inputs are:

| Input ID | Catalog source | Used fields | File size |
| --- | --- | --- | ---: |
| comp_funda_current | COMP.FUNDA | GVKEY DATADATE FYEAR INDFMT CONSOL POPSRC DATAFMT SICH EPSPX EPSFX EPSPI EPSFI AJEX PRCC_F CSHPRI CSHO IBCOM | 7,258,374,144 bytes |
| crsp_msf_current | CRSP.MSF | PERMNO DATE RET PRC CFACPR CFACSHR | 868,417,536 bytes |
| crsp_linktable_current | CRSP.CCMXPF_LINKTABLE | GVKEY LINKPRIM LINKTYPE LPERMNO LINKDT LINKENDDT | 5,373,952 bytes |
| crsp_msenames_current | CRSP.MSENAMES | PERMNO NAMEDT NAMEENDT SICCD | 20,971,520 bytes |

CRSP.MSENAMES is the supplemental SIC source. Its SICCD is used only when annual Compustat SICH is unavailable and a unique dated SIC code matches the security active at fiscal close. SIC codes are not backcast from current records. The CRSP.MSENAMES file size was confirmed from its catalog-listed file metadata.

Compustat rows are restricted to INDFMT='INDL', CONSOL='C', POPSRC='D', DATAFMT='STD', and fiscal years 1950-1998. The observation key is GVKEY FYEAR (lowercase gvkey and fyear after SAS import). If a key has more than one statement date, the latest DATADATE is selected; a tie at the latest date stops the build for review rather than selecting arbitrarily.

The cohort definition counts distinct fiscal years in the required interval. The main group has all 31 years 1968-1998; the alternative has all 30 years 1968-1997. These membership screens use Compustat annual coverage before market and industry screens.

At each firm-year fiscal close, the build accepts CRSP/Compustat links with LINKPRIM P or C and LINKTYPE LC or LU. Missing/open link dates are treated as open bounds. Duplicate active links to one PERMNO are collapsed for the distinct-security count; a firm-year with no unique PERMNO does not enter a model. The article does not state the exact link flags, so the choice is recorded as an assumption. One PERMNO is selected separately at each fiscal close; the build does not require one security ID to span the firm's full accounting history.

For industry, a positive SICH is preferred. Otherwise, a positive SICCD from a unique name-history row whose NAMEDT/NAMEENDT interval contains the fiscal close is used. SIC 4900-4999 is excluded in that year. Firm-years with no unique supported industry code are excluded and counted separately. The industry decision is not based on current header SIC.

## Price, return, and earnings construction

The fiscal-close month is t. The opening price comes from the same linked PERMNO in month t-12, aligned by calendar year and month to CRSP's monthly date. The monthly return series is separate: RET is compounded over months t-8 through t+3. The first and last required return months are included for fiscal years 1950 and 1998; the local CRSP support has 1949 opening-price records and nonmissing 1999 returns for linked securities.

The opening PRC can be negative as a quote-sign convention, so the denominator uses abs(PRC_begin) and the negative-sign count is reported. The CRSP price adjustment ratio is CFACPR_begin / CFACPR_end, with the beginning and end factors taken from the same PERMNO at months t-12 and t. The opening price is divided by this begin/end ratio to express it on the fiscal-end share basis. Thus:

**EPS/P = EPSPX / [abs(PRC_begin) / (CFACPR_begin / CFACPR_end)]**

**         = EPSPX * CFACPR_begin / CFACPR_end / abs(PRC_begin).**

No Compustat adjustment is multiplied by the CRSP adjustment. For the AJEX sensitivity, the beginning factor is the prior fiscal-year AJEX record only when it is exactly 12 months before the current Compustat DATADATE and has FYEAR-1; the current factor is the fiscal-year AJEX. Missing factors are left missing.

The source-supported numerator for the baseline is EPSPX. The local coverage check finds materially broader early-year support for EPSPX than for the other annual EPS fields, and a share-basis diagnostic supports an end-of-fiscal-year basis for EPSPX. The comparison table uses EPSFX, EPSPI, and EPSFI as separately named Compustat alternatives on the 1991-1998 observations that contain all four measures; all use the same price and CRSP adjustment ratio. This alternative sample is not imposed on the baseline.

## Annual trimming and estimation

The Table 5 p. 22 note describes annual truncation of the most extreme 1% of EPS/P values without specifying whether this means deletion or winsorization, whether 1% is total or per tail, or the rank population. I use a best-effort deletion rule: for each fiscal year, compute the 99th percentile of absolute EPS/P among the 1968-1998 cohort's nonutility firm-years with a valid EPS/P. Observations above the cutoff are excluded and ties at the cutoff are retained. Ranking occurs before the regression-period and return-sign split. The remaining model sample requires a full 12-return window and all equation variables.

Three isolated alternatives are exported: an annual cutoff based on all observed nonutility firms in that year; an annual 0.5% cut at each signed tail, matching the separate Table 1 p. 11 wording; and an annual 1% cut at each signed tail. A no-trim model and the 1968-1997 cohort are also reported. These alternatives change only the named rank, tail, or cohort choice.

The four baseline terms are estimated directly with Stata regress, using pooled OLS and its conventional standard errors. There are no weights, fixed effects, or clustered standard errors in Equation (1). DR=1 only for R<0; zero belongs to the nonnegative group. The ten frozen fit IDs map to the two five-column panels table5_panel_a and table5_panel_b. Tables show coefficients with template stars and p-values in parentheses; paper t-statistics remain a separate comparison target.

Factor-basis estimates compare CRSP and AJEX ratios on identical observations within each pair. The main pair uses firm-years with a nonunit CRSP ratio and both factor measures; the second pair keeps only those where the AJEX and CRSP ratios agree within 1%. The factor table shows each pair's sample size. The all-four-EPS-item models use the same observations across all four numerator choices. The descriptive exports report counts, means, standard deviations, minima, and maxima for each actual baseline or variant estimation sample.

## Coverage, diagnostics, and limitations

The preparation checks found 1,198 Compustat GVKEYs with all 31 fiscal years 1968-1998, before screens, and 48,653 firm-years in their 1950-1998 histories. Under the dated P/C and LC/LU link rule, 35,806 of those firm-years have one PERMNO at fiscal close, 12,847 have none, and none are ambiguous. A dated SICH or SICCD supports industry for 35,281 linked firm-years, including 5,026 utility firm-years under the 49xx screen; the remaining 525 are unclassified. Among the linked observations, 34,788 have all twelve required returns and 34,915 have a positive absolute opening price. The build reports these losses again with its actual year-specific construction counts.

On the broad nonutility, positive-price, twelve-return, EPSPX overlap, the local check has 29,130 firm-years and both CRSP endpoint factors. The CRSP factor ratio changes by more than 1% in 4,919 rows. Consecutive Compustat AJEX is available for 4,867; it agrees with the CRSP ratio within 1% in 4,482 and disagrees in 385. The factor sensitivity retains both choices and identifies the disagreement count; the 385 observations are not silently relabeled as matches. A separate 4,093-observation share-basis diagnostic found EPSPX most consistent with CSHPRI at fiscal close rather than opening or ending CSHO; those fields are diagnostics, not screens.

The original Table 5 prints overall N=23,612, while its nine subperiod Ns sum to 23,604. I report both targets as printed and do not impose either on the reconstruction.

An independent arithmetic check of the printed Table 5 coefficients, t-statistics, and rounding is conditional on conventional common-variance pooled OLS. In the fully interacted two-line Equation (1), the two group intercept estimators are uncorrelated, so the standard error of a1 cannot be below that of a0. The rounded bounds conflict in 1971-1975, 1976-1980, and 1986-1990. A separate 1950-1955 within-group slope-t bound is 47.742, above the maximum full-model bound of 47.440 under the same interpretation. These are conditional compatibility checks only; they do not establish how the paper produced its reported values. The estimates are not tuned to the targets.

The principal limitations are the current data vintage, incomplete or ambiguous historical links and industry codes, the paper's underspecified trim interpretation, and the conditional internal-precision caveat. Shorter observed coverage is retained rather than repaired with fabricated values.

## Portable replay from a clean copy

Use an explicit clean copy of the delivered analysis files. Set the working directory to the clean-copy root that contains build.sas, stata.ipynb, submission.json, and this file. Do not run the private registered runner from that clean copy.

Create these empty subdirectories first:

- data/main/
- data/work/
- data/sasuser/
- runtime/
- tables/

Restore the four authorized local input files from the IDs in preparation.json and set the environment variables to their full filenames:

- ACCTREPL_INPUT_1 = comp_funda_current (COMP.FUNDA)
- ACCTREPL_INPUT_2 = crsp_msf_current (CRSP.MSF)
- ACCTREPL_INPUT_3 = crsp_linktable_current (CRSP.CCMXPF_LINKTABLE)
- ACCTREPL_INPUT_4 = crsp_msenames_current (CRSP.MSENAMES, the supplemental dated SIC source)

For the registered environment, also set ACCTREPL_SAS_ROOT, ACCTREPL_SAS, and ACCTREPL_STATA. build.sas reads the four ACCTREPL_INPUT_n full-file bindings; the root and executable variables are needed by the registered runner. From the clean-copy root, run the SAS program with the existing ACCTREPL_SAS executable:

    "$ACCTREPL_SAS" -nodms -work data/work -sasuser data/sasuser -sysin build.sas -log runtime/build.log -print runtime/build.lst

The build writes data/main/reg.sas7bdat. Import it in Stata from the same working directory, verify its declared key, and save the runner-compatible handoff:

    import sas using "data/main/reg.sas7bdat", clear
    assert _N > 0
    isid gvkey fyear
    save "data/main/reg.dta", replace

Then execute the Stata notebook's code cells in order: baseline_a, baseline_b, cohort97_a, cohort97_b, trim_sensitivity, factor_sensitivity, and eps_item_sensitivity. Each code cell appends the checkout-relative project ado directory and checks esttab, estpost, and estadd with which before using the commands. The required commands are from the estout suite; model estimation uses built-in regress. Keep estout available on the Stata ado-path in a clean copy. The cells write all aggregate tables beneath tables/.
