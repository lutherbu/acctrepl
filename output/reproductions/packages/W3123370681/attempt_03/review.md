# Independent review: original-period Table 4

## Scope and source checks

I reviewed the assigned models `table4_rankdz`, `table4_rankdkz`, and `table4_tightening` in `table4_primary_column`. I checked the original paper’s sample section and Table 1 (printed pp. 866–867; PDF pp. 8–9), Table 4 and its note (printed p. 869; PDF p. 11), the CashETR construction and footnote 11 (printed p. 864; PDF p. 6), and Appendix A (printed pp. 878–879; PDF pp. 20–21). I also checked the cited Frank, Lynch, and Rego (2009) modified-Jones procedure in equation (3), printed pp. 479–480, and footnote 19.

The main timing is correct: controls and DCashETR are assigned to fiscal year *t*, while firm-specific constraint changes are measured from *t−2* to *t−1* and joined to *t*. The code uses exact GVKEY–FYEAR joins, so a missing intervening fiscal year does not become a one-row lag. The first usable annual change observation is 1988 because TXPD support begins in 1987; the first calendar-Q4 Tightening sample year is 1992. The Q4 trailing average uses the current and prior three consecutive quarters and is assigned to fiscal year *t* from calendar year *t−1*.

The paper explicitly bounds each observed CashETR level to [−1, 1] before differencing. I corrected `build.sas` to apply that bound while leaving missing levels missing. Across source-period rows, SAS records 6,348 current and 5,722 prior nonmissing levels capped. I also added an uncapped outcome sensitivity on the exact same currency-corrected complete samples, using separate 1st/99th percentile cutoffs for that outcome. The cap does not change N.

Appendix A explicitly directs setting missing PIFO to zero. It defines DR&D as the change in XRD/SALE but does not state that missing XRD is zero; the reported zero median is consistent with zero-filling but does not prove that convention. Appendix A defines DNOL as a change in an indicator equal to one for a reported TLCF and zero otherwise, but it does not expressly say how a missing TLCF report is coded. The primary code treats missing XRD as no reported expense and missing TLCF as no reported positive carryforward. XRD-known, TLCF-known, and jointly known sensitivities are retained. These are labeled interpretations, not documented paper rules.

The firm-specific rank construction uses year-specific 0–9 ranks over the available nonregulated population with observed changes; ties stay together. RankDZ uses the printed Altman score and RankDKZ uses the Kaplan–Zingales ingredients with prior-year PPENT as prescribed in Appendix A. The printed Z-score uses `CHSO` in its market-equity term, while COMP.FUNDA’s share-count field is `CSHO` (also printed as CSHO in the adjacent KZ formula); the code uses the observed Compustat field CSHO. The paper does not identify the rank universe or tie convention, so these remain declared design choices. Appendix A specifies total debt (DLTT+DLC) for DLeverage; I follow that definition and note the main-text long-term-debt wording as an alternative.

The discretionary accrual construction follows Frank et al. (2009): pre-tax cash-flow TACC, the scaled constant `1/AT_(t−1)`, `(ΔSALE+RECCH)/AT_(t−1)`, and `PPEGT/AT_(t−1)`. Same-year/current-to-prior monetary inputs require equal annual reporting-currency codes. Since the `1/AT` term carries currency units, the auxiliary regression is fit in fiscal-year × two-digit SICH × CURCD cells with at least ten observations. Performance matching uses fiscal year × two-digit SICH × CURCD × pretax-ROA decile; the focal residual is excluded using the exact even- and odd-cell leave-one-out order statistic. The target paper cites the FLR method but does not identify its auxiliary population or tie rules. I use the broad nonregulated Compustat population and report the resulting distribution difference below.

The selected annual source has 302,985 rows and the same number of unique GVKEY–DATADATE–FYEAR keys. Two GVKEY–FYEAR pairs have distinct June 30 and December 31 records, consistent with short-to-calendar-year transitions. The construction retains the later DATADATE for these keys, then joins all components one-to-one, producing 302,983 annual panel rows. Current and lagged values remain aligned to exact FYEAR offsets.

## Currency checks

Compustat’s annual CURCD is the statement reporting currency; CURNCD is the native currency and can differ from the currency in which the annual statements are stored. Cross-period dollar arithmetic uses CURCD at each relevant boundary. DLnSales requires CURCD_t = CURCD_(t−1). DSalesGrowth, DPROA, DForeign, DPP&E, and DInventory require both CURCD_t = CURCD_(t−1) and CURCD_(t−1) = CURCD_(t−2). KZ is only constructed where CURCD_t = CURCD_(t−1), because current flows and prior PPENT otherwise have different units; the score change then requires each period’s KZ to be valid. These checks retain same-unit USD and CAD observations, with no USD-only or country screen. Within-year ratios such as DLeverage and DR&D do not require the statement-currency code to remain unchanged across years.

The earlier estimation union contained 28 t/t−1 CURCD switches among 52,869 rows. In the broader 70,517 cash-tax-eligible rows in the corrected build, 55 observed t/t−1 switches and 54 observed t−1/t−2 switches appear; 70,462 have equal CURCD at t/t−1 and 68,074 at t−1/t−2. The t−1/t−2 comparison is absent or incomplete for 2,389 other cash-eligible rows. The corrected complete-control count is 53,054, down 572 from 53,626; the firm-specific sample is 42,616, down 517 from 43,133; and the Tightening sample is 47,754, down 551 from 48,305. These changes reflect both cross-period currency checks and currency-specific modified-Jones support. The corrected model union retains 52,258 USD and 44 CAD firm-years.

PRCC_F is Compustat’s fiscal-year close price (the Research Insight North America Guide gives PRCCF as “Price - Fiscal Year - Close,” in dollars and cents). Its price currency has no separate field in the declared FUNDA input. An aggregate diagnostic matched FUNDA GVKEY–DATADATE–PRCC_F values to SECM monthly prices and checked SECM CURCDM. In 1977–2006 positive-price, positive-AT, positive-sales rows, 186,947 of 189,771 USD/USD rows matched an exact USD price and 2 matched a CAD price; 16,000 of 16,186 CAD/CAD rows matched a CAD price and 8 matched USD; 588 of 597 USD/CAD rows matched a USD price. Other rows lacked a unique exact USD/CAD match or matched another currency. This supports CURCD as the usual PRCC_F currency but shows exceptions; it is an aggregate diagnostic, not a row-level conversion rule, and it does not cover 2007–2011. The assigned FUNDA and SLOOS inputs do not contain the matched security-price currency, so the build uses PRCC_F with CURCD and records this residual market-price currency limitation for DBM and the market-equity terms in Z and KZ.

## Table 4 results

The primary estimates use pooled OLS with two-digit historical SICH fixed effects and firm-clustered Huber–White standard errors. The firm-specific models share the sample requiring both rank measures. Tightening has its separate availability sample. The baseline exports are the runner-generated template tables and remain in their three-decimal format; the estimates below preserve enough precision to compare them with the paper.

| Column | Published b (SE); N; adjusted R² | Reconstructed b (SE); N; adjusted R² | Two-sided p; signed one-sided p |
| --- | --- | --- | --- |
| RankDZ | −0.0033 (0.0006); 32,938; 0.0076 | −0.0016151 (0.0006373); 42,616; 0.006 | 0.011; ≈0.0055 |
| RankDKZ | −0.0057 (0.0006); 32,938; 0.0096 | −0.0038824 (0.0006510); 42,616; 0.007 | <0.001; <0.001 |
| Tightening | −0.0003 (0.0001); 40,538; 0.0065 | −0.0003236 (0.0000590); 47,754; 0.006 | <0.001; <0.001 |

All reconstructed research-interest slopes have the predicted sign and one-tailed significance. RankDZ and RankDKZ have smaller absolute slopes than reported; Tightening is close. The native table uses two-sided tests, so its RankDZ row shows ** at p=0.011; the paper’s one-tailed convention gives approximately 0.0055 and ***.

The CashETR level cap changes inference on the same currency-corrected samples; N is unchanged:

| Column | Unbounded levels: b (SE), p | Bound levels: b (SE), p | Change |
| --- | --- | --- | --- |
| RankDZ | −0.0005654 (0.0012848), 0.660 | −0.0016151 (0.0006373), 0.011 | Becomes significant; one-sided p≈0.0055 |
| RankDKZ | −0.0033863 (0.0013889), 0.015 | −0.0038824 (0.0006510), <0.001 | Remains negative and significant; SE falls by more than half |
| Tightening | −0.0003140 (0.0001180), 0.008 | −0.0003236 (0.0000590), <0.001 | Remains negative and significant; SE falls by about half |

I checked every same-label row across all three Table 4 columns. Each cell gives the published coefficient (published SE and star) followed by the reconstructed coefficient (clustered SE and two-sided p-value). The paper’s stars use its one-tailed signed-prediction convention; reconstructed p-values are two-sided.

| Row | RankDZ | RankDKZ | Tightening |
| --- | --- | --- | --- |
| Intercept | 0.0368* (0.0218); 0.0209335 (0.0397203, p=0.598) | 0.0454** (0.0217); 0.0325496 (0.0393561, p=0.408) | 0.0084 (0.0188); 0.0347460 (0.0228539, p=0.128) |
| DConstraint | −0.0033*** (0.0006); −0.0016151 (0.0006373, p=0.011) | −0.0057*** (0.0006); −0.0038824 (0.0006510, p<0.001) | −0.0003*** (0.0001); −0.0003236 (0.0000590, p<0.001) |
| DPROA | 0.0211 (0.0258); −0.0664594 (0.0193923, p=0.001) | 0.0441* (0.0256); −0.0585260 (0.0193641, p=0.003) | −0.0075 (0.0178); −0.0709399 (0.0154456, p<0.001) |
| DLnSales | −0.0042 (0.0097); −0.0096566 (0.0082877, p=0.244) | 0.0024 (0.0097); −0.0068882 (0.0083027, p=0.407) | 0.0120 (0.0079); −0.0026298 (0.0072038, p=0.715) |
| DSalesGrowth | −0.0444*** (0.0085); −0.0369857 (0.0067661, p<0.001) | −0.0523*** (0.0084); −0.0394610 (0.0067160, p<0.001) | −0.0419*** (0.0063); −0.0295236 (0.0054729, p<0.001) |
| DBM | 0.0293*** (0.0076); 0.0184446 (0.0052579, p<0.001) | 0.0322*** (0.0076); 0.0189773 (0.0052611, p<0.001) | 0.0215*** (0.0059); 0.0148736 (0.0048750, p=0.002) |
| DForeign | −0.5005*** (0.1142); −0.4784246 (0.0942167, p<0.001) | −0.4783*** (0.1141); −0.4692035 (0.0941472, p<0.001) | −0.3620*** (0.0924); −0.4088867 (0.0808450, p<0.001) |
| DLeverage | 0.0793 (0.0226); 0.0700499 (0.0200504, p<0.001) | 0.0791 (0.0225); 0.0692619 (0.0199713, p=0.001) | 0.0419 (0.0192); 0.0454908 (0.0184147, p=0.014) |
| DPP&E | −0.0162 (0.0152); 0.0039404 (0.0126916, p=0.756) | −0.0043 (0.0151); 0.0093729 (0.0126433, p=0.459) | 0.0065 (0.0118); 0.0079475 (0.0103661, p=0.443) |
| DInventory | 0.0386 (0.0341); 0.0181640 (0.0291907, p=0.534) | 0.0527* (0.0339); 0.0205010 (0.0289598, p=0.479) | 0.0256 (0.0267); −0.0006737 (0.0248226, p=0.978) |
| DR&D | −0.0223 (0.1588); −0.1371629 (0.1301651, p=0.292) | −0.0350 (0.1577); −0.1509052 (0.1297071, p=0.245) | −0.0035 (0.1200); −0.0621088 (0.1053417, p=0.555) |
| DDiscAccruals | −0.1133*** (0.0194); −0.0004919 (0.0013768, p=0.721) | −0.1285*** (0.0194); −0.0005939 (0.0013778, p=0.666) | −0.0988*** (0.0156); −0.0006756 (0.0010557, p=0.522) |
| DNOL | −0.0188*** (0.0067); −0.0178810 (0.0059728, p=0.003) | −0.0185*** (0.0067); −0.0173865 (0.0059758, p=0.004) | −0.0172*** (0.0057); −0.0189930 (0.0053628, p<0.001) |

The reconstructed estimates retain the published negative signs and significance for DSalesGrowth, DForeign, and DNOL, and the published positive sign and significance for DBM. DLnSales and DR&D are nonsignificant in all columns. DPROA is significantly negative in all reconstructed columns versus the paper’s mostly positive, nonsignificant estimates; DLeverage is significantly positive in all reconstructed columns versus nonsignificance in the paper. DDiscAccruals is near zero and nonsignificant in all columns versus negative and significant in the paper. DPP&E and DInventory are nonsignificant in all reconstructed columns. The intercepts are positive but nonsignificant in the reconstruction; the paper reports significant firm-specific intercepts.

## Samples, variants, and limitations

The current local screens are 98,479 positive adjusted-pretax-income nonregulated rows, 70,517 with current and lagged CashETR, 53,054 complete for the baseline controls under the currency-corrected constructions, 42,616 with both firm-specific ranks, and 47,754 with Tightening. Table 1 reports 86,660 starting positive-income rows, 61,416 after tax-measure restrictions, 45,474 before constraint availability, then 32,938 and 40,538 for the two designs. The local excess is present before the constraint screen as well. The paper’s phrase “positive pretax income” does not expressly distinguish PI from PI−SPI in the sample paragraph; the reconstruction uses PI−SPI>0, consistent with its adjusted-pretax CashETR denominator and footnote 18’s adjusted-pretax loss definition. No single cause of the larger local samples is established, so the difference is not attributed to vintage alone.

The known-field sensitivities use baseline winsor cutoffs. Requiring both years of XRD leaves 24,917 firm-specific observations and 28,308 Tightening observations; requiring both years of TLCF leaves 28,917 and 31,194; requiring both XRD and TLCF leaves 16,766 and 18,235. RankDKZ remains negative and significant in each firm-specific sensitivity. RankDZ is nonsignificant in the XRD and jointly known samples and marginally negative in the TLCF-known sample (b=−0.0014979, SE=0.0007617, p=0.049). Tightening remains negative and significant in all three. These variants change only the XRD/TLCF knownness requirement on the currency-corrected samples.

For Tightening, the paper’s Table 2 distribution is N=45,479, mean=5.582, SD=20.443, Q1=−9.075, median=−1.350, Q3=13.800, and P90=37.325. The calendar-Q4 reconstruction has N=47,754, mean=6.208, SD=21.444, Q1=−8.000, median=3.825, and Q3=23.475. The fiscal-year-end-quarter sensitivity uses the trailing four-quarter mean at the quarter within 45 days of each firm’s prior-year Compustat fiscal-year-end. It retains N=47,754 and gives −0.0003389 (clustered SE 0.0000592, two-sided p<0.001). Its Tightening distribution has mean 6.334, SD 21.541, Q1=−8.000, median=−1.725, and Q3=19.625. The alternative moves the median toward the paper’s value but leaves Q3 above it; regression inference is unchanged. It is documented as a sensitivity, not selected to improve fit.

The largest unresolved construction difference is DDiscAccruals. Table 2 reports a change mean of 0.005 and SD 0.110 (Q1 −0.051, median 0.003, Q3 0.060); the reconstructed firm sample reports mean 0.0148 and SD 1.167 (Q1 −0.084, median 0.001, Q3 0.087). The equation, scaling, minimum auxiliary-cell size, currency-specific strata, and leave-one-out matching logic are source-checked, but the target paper does not provide its full auxiliary sample or tie details. Its published DDiscAccruals coefficient is negative and significant in each column; reconstructed coefficients are near zero and nonsignificant. I retain the source-supported construction and report the difference.

The annual source has the first CashETR base level in 1987 and the first complete DCashETR outcome in 1988. The SLOOS XML is a later public vintage than the 2016 paper; its historical revision and exact fiscal/calendar alignment are unknown. The two dated GVKEY–FYEAR transitions are resolved to the later annual date. The market-price currency exceptions above remain a limit for PRCC_F-based market-equity terms because the declared build inputs do not provide a row-level SECM currency match.

The predecessor’s native SAS and Stata execution completed both assigned cells successfully. The final SAS log contains no runtime errors, warnings, or uninitialized-variable messages.

## TeX correction and independent verification

The predecessor review’s source-based Table 4 assessment remains applicable. The selected samples, estimates, inference, and documented limitations are unchanged. I confirmed the six exported TeX tables contain the `DR&D` and `DPP&E` labels and no underscore labels. The notebook’s six corresponding `esttab` lines now append the requested substitution for `R&D` and `PP&E`; no other Stata commands, labels, notes, or cell IDs were changed. The TeX output preserves the `\def\sym#1` macro and its alignment separators.

The verified reuse command transferred the four predecessor SAS/Stata handoff datasets. Both Stata cells completed successfully. All 18 non-TeX table exports (CSV, Markdown, and RTF) have SHA-256 digests identical to the predecessor. The table-repair checker compiled all six TeX tables successfully; each contains the escaped labels, and all six match the native export checks. The new rendering does not change any regression result or sample count.
