# Independent scientific review

## Source and specification

I checked the paper’s measurement and sample description (printed pp. 8–13; journal pp. 862–867) against the source fields, SAS construction, Stata notebook, and native results. The target is Table 6, panels A and B, with R&D, SG&A, production, and aggregate real-activities manipulation (RM) samples. The paper defines BENCH using near-zero earnings or earnings growth, defines the RM indicators from the residual quintiles, and estimates firm-clustered regressions with industry and year indicators. It reports 1988–2002 in Table 6 and the later sample discussion. The implementation uses that full annual window.

The item mapping was checked against the paper’s equations and the Compustat guide. Market equity uses annual PRCC_F times CSHO in millions of shares; the independent share-price check confirmed the matching CRSP SHROUT-in-thousands conversion. Tobin’s Q uses market equity, PSTK, DLTT and DLC over assets; MTB uses market equity over CEQ. Positive market equity and positive CEQ are required for the logged market value and MTB. The paper defines MTB but does not state a positive book-equity screen, so the CEQ condition remains a sample limitation. The paper’s Z-score uses lagged accounting inputs, as implemented.

The paper’s production equation is COGS plus item 303, and the production RM definition points to model 4. Table 6’s aggregate footnote instead names production model 3; equation 4 and the production definition support the implemented model 4 choice. The local guide calls item 303 `INVCH`, a cash-flow field whose sign usually opposes the change in the inventory balance. The construction retains the paper’s explicit COGS + INVCH baseline and separately compares COGS − INVCH and COGS + change in INVT on common support. The paper calls its COGS item 41; the current catalog field is `cogs`, but the local legacy-guide check did not locate a separate item-41 page.

## Construction and sample support

The build uses the available annual Compustat FUNDA, CRSP MSF, CRSP MSIX, and CCM linktable inputs. The native build log confirms the four physical source libraries. It applies the stated industrial-format, domestic, consolidated, standard-data filters; excludes utilities and financial firms; and matches fiscal-year histories only when fiscal closing month and currency agree. Historical SICH is missing on 36,304 of 180,934 rows in the 1988–2003 panel; 113,150 pass the eligible-industry screen. That missingness and the resulting model-specific losses are material to the sample comparison.

Before the strictly-more-than-15 year–SIC2 first-stage group screen, complete candidate counts are 39,313 for R&D, 44,685 for SG&A, 55,673 for the primary production measure, and 54,997 for the common-support production variants. Fitted residual supports are 37,612 R&D rows in 266 groups, 42,744 SG&A rows in 413 groups, 53,663 production rows in 559 groups, and 52,949 production-variant rows in 554 groups. The aggregate residual is formed on the 25,526-row intersection of the three component residual supports, in 263 groups. Final outcome Ns below are the Stata estimation Ns and match each corresponding descriptive table.

The paper says the residual quintile should be the one consistent with the RM construct, but does not state the ranking universe. The baseline assumes PROC RANK GROUPS=5 TIES=MEAN within the fiscal-year-by-SIC2 groups used to estimate the first-stage equations. This is a defensible group-aligned choice, not an explicitly reported paper detail. The review therefore adds year-only and full-period pooled rank sensitivities. They use the same ties-mean ranking rule on the full pre-outcome residual panels and retain each fit’s original outcome support. The BENCH×RM membership changes are substantial: year-only ranks reclassify 307/263/316/132 Panel A BENCH rows and 303/262/316/132 Panel B rows (R&D/SG&A/production/aggregate); full-period ranks reclassify 336/268/323/145 and 333/267/323/145, respectively.

## Table 6 comparison

The original Table 6 (printed pp. 27–29; journal pp. 881–883) reports coefficients with firm-clustered t-statistics in parentheses. The table below pairs those published values with the local focal estimate and two-sided p-value. Estimates are scaled outcome fractions; for example, 0.010 is one percentage point. Local R² and Ns are also shown against the published table.

| Panel | Sample | Published BENCH×RM b (t) | Local b (p) | Local N / published N | Local R² / published R² |
|---|---|---:|---:|---:|---:|
| A | R&D | 0.031 (2.12) | −0.004 (0.603) | 26,343 / 23,041 | 0.537 / 0.36 |
| A | SG&A | 0.043 (3.57) | 0.004 (0.466) | 29,961 / 36,501 | 0.511 / 0.35 |
| A | Production | 0.031 (3.50) | 0.004 (0.211) | 40,687 / 31,855 | 0.511 / 0.35 |
| A | Aggregate | 0.047 (3.25) | 0.002 (0.720) | 20,196 / 20,701 | 0.515 / 0.37 |
| B | R&D | 0.029 (2.37) | −0.023 (0.001) | 26,203 / 22,977 | 0.530 / 0.37 |
| B | SG&A | 0.025 (3.00) | −0.009 (0.122) | 29,833 / 36,410 | 0.469 / 0.31 |
| B | Production | 0.027 (3.39) | 0.004 (0.317) | 40,654 / 31,778 | 0.430 / 0.32 |
| B | Aggregate | 0.046 (4.27) | −0.010 (0.099) | 20,181 / 20,645 | 0.481 / 0.36 |

The published interaction is positive and statistically significant in all eight fits. In the local baseline, Panel A interactions are small and not significant; Panel B has a negative and significant R&D interaction, a nonsignificant negative SG&A interaction, a nonsignificant positive production interaction, and a negative aggregate estimate significant at 10 percent. The N differences are large in R&D, SG&A and production, while the aggregate Ns are closer. R² is higher in all eight local fits. These are substantive differences, and no screen, outcome, or baseline rank choice was changed to improve agreement.

The printed source table was independently checked across its 88 coefficient/t-statistic/significance entries and eight Ns. All eight local OLS fits were then checked against native Stata inference, including coefficient, standard error, t, p, stars, N and R². Firm-cluster counts and the final estimation supports were verified. Parenthesized local export values are p-values, in line with the assigned table format; they are not the t-statistics printed in the paper.

## Sensitivity results

The rank sensitivities alter some estimates but do not recover the published pattern. In R&D/SG&A/production/aggregate order, year-only ranks yield Panel A interactions 0.003, 0.004, 0.009, 0.004 (p=0.758, 0.467, 0.011, 0.494) and Panel B −0.022, −0.009, 0.006, −0.011 (p=0.003, 0.138, 0.119, 0.067). Full-period pooled ranks yield Panel A 0.018, 0.005, 0.009, 0.004 (p=0.048, 0.410, 0.008, 0.508) and Panel B −0.017, −0.011, 0.006, −0.010 (p=0.036, 0.075, 0.093, 0.090). The alternative rank cells assert unchanged pre-outcome residual and final outcome support; all eight Ns remain those in the baseline table.

The annual fixed-decile RETURN and the paired monthly-assignment comparison use the same support in each baseline sample. In this realized set of eight fits, every monthly baseline row also has a complete annual path, so Ns match exactly; the focal BENCH×RM estimates agree at three decimals. This does not identify the authors’ return-portfolio universe or historical ranking method. The local month-end audit found 463,130 dates before month-end among 1,547,583 security-months; the build joins by calendar-month key. A local size proxy has the same small-minus-large sign as the MSIX index spread in 180 of 204 months, supporting decile orientation but not the provider’s full construction.

On common production-variant support (N=40,314 in Panel A and 40,282 in Panel B), focal coefficients for COGS + INVCH, COGS − INVCH and COGS + change in INVT are 0.003, 0.004, 0.003 in Panel A and 0.003, 0.007, 0.006 in Panel B. The minus-INVCH Panel B estimate is significant at 10 percent; the other production variants are not. These alternatives do not change the primary definition.

## Verification and interpretation

The first-stage residuals, ranks, winsorized inputs, construction identities, sample keys, and final e(sample) rows were checked. Missing-value guards in the SAS build were reviewed at their denominators and prior screens; they do not replace missing observations with zero. The eight descriptive tables have counts matching each fit’s e(sample). The four supplemental rank tables use shortened row labels and integer count formatting after the width check; this changed presentation only, with the same estimates and support. CSV labels and columns, Markdown tables, TeX, and RTF exports were inspected. A separate run of all 18 Stata notebook cells from a writable clean copy containing the portable notebook and declared handoff datasets reproduced all 80 table files byte-for-byte in all four formats. The table-width and result-file checks found no empty columns or malformed labels.

The fitted model is interpretable as a local-source reconstruction of the specified firm-clustered OLS relationships. Its main result differs materially from the paper’s Table 6: the local data do not reproduce the positive, significant BENCH×RM association across panels and RM constructs. Sample-vintage and coverage differences, the unreported residual-ranking universe, pooled winsor cutoffs, the positive-CEQ condition, the local CRSP portfolio universe, and the production-field limitations should remain visible when these estimates are used.
