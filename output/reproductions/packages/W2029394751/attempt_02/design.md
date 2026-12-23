# Design: Long-Run Corporate Tax Avoidance

## Target and source evidence

This attempt covers the single frozen fit `table2_all_cash_etr10_on_cash_etr1` / `table2_all_observations`: the all-observations column in Table 2 (PDF p. 70). The paper regresses ten-year CASH ETR on one randomly selected one-year CASH ETR, reports an intercept of 0.206, a CASH ETR1 slope of 0.299, adjusted R-squared of 0.146, and N=1,891. It reports two-tailed tests against zero, but it does not identify the estimator, standard-error procedure, draw year, or seed. The discussion on p. 71 also reports a two-sided test of the slope against one (p<.01).

The sample paragraph on p. 67 requires U.S.-incorporated Compustat firms with ten consecutive nonmissing years of TXPD, TXT, and PI from 1995 through 2004. It reports 2,439 firms before requiring positive ten-year pretax income and 2,077 afterward. Footnote 15 on p. 67 excludes SIC 6798, company names containing `TRUST` and ending in `-LP`, and six-character CUSIPs ending in Y or Z. Table 1 on p. 68 defines the ten-year denominator as the sum of PI less SPI, reports 2,077 firm observations with denominator greater than zero, and excludes nonpositive denominators from the distributional panel. Table 2 on p. 70 says that negative-denominator random CASH ETR1 observations are excluded. Figure 2's one meaningful CASH ETR1 per firm on p. 71 applies to the misclassification panels, so it is used only as a conditional-draw diagnostic here.

## Inputs and record selection

The only observations input is the reviewed local `COMP.FUNDA` file (`comp_funda_current`). It contains the mapped fields GVKEY, DATADATE, FYEAR, TXPD, PI, SPI, TXT, FIC, SICH, CONM, and CUSIP, with fiscal-year records throughout 1995–2004. The source is a current local vintage rather than the paper's 2008-era vintage. FIC is labeled as the current ISO country code of incorporation, so `FIC="USA"` is a best-effort proxy for the paper's `FINC=0` screen. SICH is the historical SIC field. Current CUSIP is generally nine characters; the six-character exclusion is applied to its first six-character issuer portion.

For Compustat uniqueness, retain `DATAFMT="STD"`, `CONSOL="C"`, and `POPSRC="D"`. The full merged file contains overlapping INDL and FS records with 11,806 cross-format duplicate GVKEY-DATADATE-FYEAR keys. Prefer INDL on an overlapping key and retain an FS row only when no INDL row exists for that exact key. The standard INDL slice has unique GVKEY-FYEAR keys in the audited period. The paper does not report these format flags, so this record-selection rule is an explicit current-vintage best effort.

## Baseline construction

1. Keep one annual row per GVKEY-FYEAR in fiscal years 1995–2004 after the record-selection rule above.
2. Keep firms with ten distinct consecutive fiscal years, nonmissing TXPD, TXT, and PI in each year, FIC=USA for the ten records, and no footnote-15 noncorporate exclusion in the ten-year record history.
3. Compute the ten-year numerator as the sum of TXPD and the ten-year denominator as the sum of PI minus the sum of SPI over 1995–2004. If SPI is missing in a year, the annual SPI term contributes no recorded special-item deduction to the sum; this is an explicit best-effort treatment of an unreported special-item value, not a replacement in the source data. A diagnostic requires SPI in all ten years. The source's sample paragraph uses “positive pretax income,” while its formula and Table 1 classify the 2,077-firm group by denominator. Use positive ten-year PI−SPI denominator for the primary eligibility flag; compare positive summed PI as a definition diagnostic, without selecting by agreement with the reported count.
4. Construct annual CASH ETR1 only in years with observed PI and SPI. Use the selected year from the full available 1995–2004 draw frame, then remove the selected observation if its PI−SPI denominator is negative; treat a zero denominator as undefined and remove it. Do not condition the primary draw on positive annual denominators. The draw is one eligible year per firm, in stable GVKEY/FYEAR/DATADATE order, using seed 12345. A draw conditional on positive annual denominator is a separate diagnostic.
5. Compute CASH ETR10 as the ratio of ten-year summed TXPD to ten-year summed PI−SPI and CASH ETR1 as the selected year's TXPD divided by PI−SPI. Cap each valid rate at 0 and 1, as the Table 2 note specifies. Do not round before estimation.

## Estimation and diagnostics

Use `regress cash_etr10 cash_etr1` with an intercept and Stata's conventional OLS standard errors. Table 2 reports no fixed effects, weights, clusters, or variance correction; conventional OLS is an explicit best-effort choice. Report the coefficient p-value using Stata's two-sided t test, consistent with the Table 2 significance note. Run `test cash_etr1=1` as the auxiliary comparison discussed on p. 71.

The baseline is followed by definition diagnostics on the same candidate panel: (a) positive summed PI instead of positive summed PI−SPI, while keeping the denominator positive for a meaningful ETR10; (b) firms with SPI observed in all ten years; (c) conditional selection among positive one-year denominators, following the p. 71 misclassification design; and (d) a fixed list of seeded full-frame draws to show sensitivity to the unspecified Table 2 random seed. These are definition and draw checks, not additional frozen baseline fits.

Export regression results in Markdown, RTF, CSV, and TeX. Export descriptive statistics for the actual Table 2 baseline observations separately in the same four formats. The estimate and N remain results to compare with the source, not selection targets.
