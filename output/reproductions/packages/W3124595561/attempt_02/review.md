# Independent review of Table 3, Model 8

## Scope and source checks

I reviewed the frozen `work_item.json` and `preparation.json`, the assigned reconstruction skill and implementation rules, `build.sas`, all six Stata cells, the native SAS/Stata logs and tables, the predecessor's `run_notes.md`, and the original paper (Dyreng, Hanlon, and Maydew 2010, pp. 1169–1174; especially pp. 1172–1173, Table 3). The two frozen targets are GAAP ETR Model 8 and CASH ETR Model 8. I made no changes to the construction or estimators because I found no demonstrated coding error.

The native SAS log confirms that the dynamic read-only libraries resolve to the catalogued Compustat FUNDA and ExecuComp ANNCOMP and STGRTTAB sources. Compustat keys are unique after the declared INDL/C/D/STD screen; ExecuComp GVKEY–EXECID–YEAR and grant keys also pass the build's duplicate checks. The build uses fiscal year to join the annual sources, retains FY1991 for the prior-assets calculation, and constructs the declared 1992–2006 mover-firm panel. The fresh attempt completed a native SAS build and all six Stata cells with exit status 0. Its two baseline and four grant sensitivity table exports are byte-identical to the predecessor's exports.

## Construction and design

The paper's pages 1169–1172 define GAAP ETR as TXT divided by PI before SPI and CASH ETR as TXPD divided by the same denominator. Footnote 9 makes negative denominators missing and resets remaining ETRs to the [0,1] range; cash-tax values that are missing or negative are also missing. The build implements those rules. Table 2 and the Table 3 note specify the 11 controls and zero coding for missing advertising, SG&A, and R&D measures; the implemented list and zero coding match.

The paper requires an executive to appear at two firms with at least three years at each, then retains available prior and subsequent firm-years (pp. 1171–1172). Three consecutive observed annual records at each of at least two firms are a defensible, stricter annual-data interpretation; the logged gap-allowing count is a useful alternative diagnostic. The code carries the qualifying executives' firm-year indicator paths into all retained firm-years. Title groups use the last nonmissing TITLEANN within the period, an auditable period-limited interpretation of the paper's “title last listed” wording (p. 1171). The paper's footnote 12 says 24 executives whose teams move in exactly the same years are removed. Removing exact duplicate annual GVKEY paths is consistent with the stated perfect-collinearity reason, although the local build removes 46 IDs and cannot certify that its annual-path test recreates the authors' manual screen.

The primary estimated-option-expense variable preserves the 2010 paper's ownership-share definition: covered-executive year-end unexercised exercisable plus unexercisable option inventory divided by firm-wide year-end OPTOSEY, then annual exercise value grossed up by that share and scaled by average assets. The code uses a t/t−1 asset mean, converts OPTOSEY from thousands to shares, and converts exercise value in thousands against assets in millions. These are stated, defensible timing and unit choices. The unscaled share has a mean of 301.1 and median of 260.2 on 2,988 complete rows; multiplying OPTOSEY by 1,000 yields mean 0.301 and median 0.260. Seventeen scaled shares exceed one and are flagged, not trimmed. The eight above-one cases with both beginning and ending inventories do not support beginning inventory as a general correction, and the available fields do not establish a dated share basis that would rule out split-basis differences.

Missing option inputs remain missing. This is consistent with the preparation record and avoids inventing zero exercise values or holdings, but it is a material source of attrition and not fully specified by the paper. The published Table 2 reports 12,958 observations for estimated option expense (mean 0.028, median 0.000); this build has 2,946 complete option-expense values among the mover panel. The source's wider support and missing-value treatment cannot be reconciled from the paper or the local annual data alone. I therefore retain the frozen observed-input baseline and describe the support limitation; I do not use missing values as zero.

The grant-flow percentage in STGRTTAB remains a sensitivity only. Its source field measures grant-row PCTTOTOPT, not the outstanding-option ownership fraction described in the 2010 paper. Own-support sensitivities have 2,557 GAAP and 2,387 CASH observations over 15 years; their common-support variants have 1,658 and 1,545 observations over 12 years. The listed grant-supported firm-years fall from 592 in 2005 to 76 in 2006. These definitions and samples remain separately labelled and do not replace either frozen fit.

## Samples, estimates, and inference

The consecutive-tenure screen identifies 1,128 executives, versus 1,133 under the gap-allowing count. The exact duplicate-path exclusion removes 46 IDs, leaving 1,082 movers connected to 1,233 firms and 14,401 firm-years. The paper reports 908 executives, 1,138 firms, and 12,958 firm-years; it also reports 24 exact-team-move exclusions. These differences are real sample-construction discrepancies. The panel has 962 concurrent executive-years and 481 gap-screened movers with gaps. Annual records do not identify exact employment or transition dates, so the difference from the paper's counts remains unresolved rather than attributable to a particular vintage or screen.

Model 8 uses OLS with all 11 controls, year and firm indicators, and the title-grouped executive indicators. The paper does not state a clustered or robust covariance rule; the conventional OLS covariance and joint `testparm` tests are transparent best-effort choices. No extra sample screen follows from the F tests. The baseline complete-case observations are 2,362 for GAAP ETR and 2,213 for CASH ETR, both covering 1995–2006 (12 years). This is substantially below the paper's 10,355 and 10,124 observations; the build diagnostics show that primary option inputs are available in only 2,988 firm-years, so option-variable availability accounts for most of the local loss. The paper's Table 3 counts 14 years despite the stated 1992–2006 window; the reconstruction keeps that period and reports the 12 years actually estimated.

| Model 8 test | Published GAAP | Reconstructed GAAP | Published CASH | Reconstructed CASH |
| --- | ---: | ---: | ---: | ---: |
| N | 10,355 | 2,362 | 10,124 | 2,213 |
| Adjusted R² | 0.226 | 0.217 | 0.236 | 0.320 |
| Year F | 12.01 | 3.37 (p=0.0001) | 14.14 | 2.89 (p=0.0009) |
| Firm F | 2.39 | 1.40 (p<0.001) | 2.49 | 1.88 (p<0.001) |
| CEO F | 1.66 | 1.42 (p=0.0021) | 1.67 | 1.54 (p=0.0003) |
| CFO F | 1.70 | 1.12 (p=0.2592) | 1.36 | 1.68 (p=0.0022) |
| Other F | 1.63 | 1.39 (p=0.0057) | 1.61 | 1.35 (p=0.0122) |
| All executive F | 1.75 | 1.33 (p=0.0007) | 1.57 | 1.46 (p<0.001) |

The all-executive tests use 301 numerator degrees of freedom for GAAP and 279 for CASH, after Stata drops collinear indicators; the native logs record 781 and 803 omitted terms in the two baseline cells. F-test p-values are upper-tail probabilities. The paper reports F statistics and significance markers but not the underlying option-control coefficient; the reconstructed option-expense coefficients are 0.041 (p=0.460) for GAAP and −0.020 (p=0.745) for CASH and have no direct coefficient target in Table 3. Descriptive statistics in the model samples are produced separately as required; mean GAAP ETR is 0.306 and mean CASH ETR is 0.259, close to the paper's broader Table 2 means of 0.309 and 0.263.

The reconstructed executive-group tests are significant for all groups except GAAP CFOs; the cash CFO test is significant. The paper's Table 3 marks each reported joint test as statistically significant. These results are not directly comparable at the much smaller and different complete-case support. The larger adjusted R² for CASH ETR likewise should not be interpreted as a successful numerical match.

## Release-file check

The release helper's `SOURCE` allowlist accepts the standard SAS/Stata source, clean notebooks, design/review, metadata, runtime summary, and frozen skill snapshot members. Its `TABLE` rule accepts aggregate tables under `tables/` with CSV, TSV, Markdown, TeX, or RTF extensions. This attempt's sample files and raw/native logs are not in that allowlist. The public review should include the two baseline table exports and the labelled grant-flow sensitivity tables only if the coordinator's outcome includes them; it should not include SAS or Stata data files, native logs, or `run_notes.md`.

## Result

Both frozen Model 8 fits executed successfully. No fit is blocked. The result is a best-effort reconstruction with material sample-size, mover-definition, option-coverage, and option-timing limitations; it is not evidence that the published estimates reproduce exactly.
