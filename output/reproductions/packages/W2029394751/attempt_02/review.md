# Independent review: Table 2 all observations

## Source and implementation checks

I checked the original paper's printed pp. 66–71, including the sample paragraph and footnote 15 on p. 67, the Table 1 construction and notes on p. 68, Table 2 and its note on p. 70, and the interpretation and one-year draw description on p. 71. The assigned fit is the all-observations association between CASH ETR10 and one randomly selected CASH ETR1 per firm.

The reviewed `build.sas` uses the mapped Compustat annual fields TXPD, TXT, PI, and SPI, and preserves the 1995–2004 history. Its ten-row screen corresponds to the paper's requirements for ten consecutive years with nonmissing TXPD, TXT, and PI. The source exclusions are implemented across the retained firm history: SIC 6798, names containing `TRUST` and ending in `-LP`, and a six-character issuer CUSIP ending in Y or Z. The p. 67 text describes positive summed pretax income, while the measure and Table 1 classify meaningful ten-year rates by a positive denominator, PI minus SPI. The primary uses the positive ten-year PI−SPI denominator and retains positive summed PI as a diagnostic; this is a defensible source-based resolution of that wording difference.

Annual and ten-year ratios follow Equation (2) on p. 67 and the definition on p. 68: summed TXPD divided by summed PI−SPI, with ratios capped to [0,1] as the Table 2 note requires. SPI is not a stated sample-completeness condition. Summing observed SPI values therefore remains a disclosed best-effort choice where SPI is missing; the complete-SPI analysis is reported separately. The code uses current FIC=USA as a proxy for historical FINC=0 and a current Compustat vintage, both clearly disclosed limitations.

The Stata cell keeps the positive ten-year denominator sample, draws one annual ETR1 from the available nonmissing annual ratios using a logged stable sort and seed 12345, then drops selected negative annual denominators. Negative-denominator years remain in the draw pool, matching Table 2's stated post-draw exclusion. Zero and missing annual denominators do not produce an observed ratio and are absent from that pool. The seed, selected fiscal year, and estimation procedure are not supplied by the paper, so the seeded draw and conventional OLS inference are transparent best-effort choices. The two-sided test of slope=1 is an auxiliary check for the p. 71 discussion; it is not represented as a Table 2 test.

## Sample and result comparison

The paper reports 2,439 firms with the ten-year core data, 2,077 with a positive ten-year denominator (Table 1, p. 68), and 1,891 Table 2 observations after the random annual-rate screen. The current-vintage SAS diagnostics report 2,704 firms passing the implemented core screens, 2,262 with positive PI−SPI, 2,130 with positive summed PI, and 1,946 positive-denominator firms with SPI present in all ten years. The Table 2 draw selected 2,262 firms and excluded 223 selected negative-denominator years, leaving N=2,039. The baseline is therefore 148 observations above the published N. The available evidence establishes a difference before the Table 2 fit but does not isolate its causes; the current vintage, the current FIC proxy, missing-SPI treatment, and draw are limitations or plausible contributors, not demonstrated explanations. No screen was changed to force the published count.

The outcome and regressor are decimal ratios. The comparison below uses the reported three-decimal precision and conventional OLS standard errors.

| Quantity | Paper, Table 2 all observations | Current reconstruction | Difference |
| --- | ---: | ---: | ---: |
| N | 1,891 | 2,039 | +148 |
| Intercept | 0.206 | 0.215 | +0.009 |
| CASH ETR1 slope | 0.299 | 0.261 | −0.038 |
| Adjusted R-squared | 0.146 | 0.110 | −0.036 |

Both reconstructed coefficients have two-sided p-values below 0.001 under conventional OLS; this agrees with the paper's two-tailed significance notation. The native test of slope=1 gives p=1.55×10⁻³⁰⁶, consistent with the paper's p<0.01 statement on p. 71. This test and the conventional variance choice remain best effort because Table 2 does not name an estimator or standard-error method.

Descriptive statistics from the actual N=2,039 estimation observations are reported in `tables/table2_descriptives.*`. CASH ETR10 has mean 0.284, SD 0.162, and 25th/50th/75th percentiles 0.192/0.280/0.346; CASH ETR1 has mean 0.267, SD 0.206, and percentiles 0.122/0.255/0.362. These are selected Table 2 observations, so the CASH ETR10 distribution is not directly comparable to the 2,077-firm Table 1 distribution.

The fixed-seed diagnostics span N=2,020–2,051 and slopes 0.241–0.288. The positive-summed-PI diagnostic has N=1,953 and slope 0.289; the complete-SPI diagnostic has N=1,749 and slope 0.267; the positive-annual-denominator conditional draw has N=2,262 and slope 0.291. The INDL-only diagnostic reproduces the primary N=2,039 and slope 0.261. These alternatives are informative about the documented definitions and draw, and none replaces the frozen baseline.

## Execution and disposition

The second attempt passed `sync` and `validate`. The runner verified unchanged build and sample declarations and reused both predecessor SAS handoff datasets with matching SHA-256 hashes; its receipt records the predecessor SAS signature and original SAS log. The fresh Stata run in this attempt completed the primary, diagnostics, and descriptive cells successfully. All expected exports were written in Markdown, RTF, CSV, and TeX; the native logs show no command failures. The exported tables and native primary log support the results above.

I found no concrete source or implementation defect requiring a repair. The fit is executed with the stated limitations and is ready for local acceptance. No finish, accept, promotion, release, or commit command was run.
