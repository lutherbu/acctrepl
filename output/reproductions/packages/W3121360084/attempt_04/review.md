# Independent review: Chordia et al. (2014), NYAM Table 3

## Review conclusion

The registered attempt runs all 25 assigned fits: 13 Panel A hedge-return trends and 12 Panel B Fama–MacBeth coefficient trends. Every fit has 432 ordered calendar months; none is blocked. The frozen native SAS and Stata commands completed with return code 0, the final registered validation passed, and all table exports were regenerated from native results. Table 3 and the associated descriptive tables retain observations, R-squared, adjusted R-squared and the one-sided attenuation p-value. The USD currency correction removes 2,313 security-months with otherwise usable non-USD book equity from the primary formation sample. Estimates remain best-effort replications, with material gaps from the paper's population and several results.

## Source, timing and units

The original paper's physical PDF pages 3–7 (printed pages 43–47) support the sample, Table 1, characteristic definitions, portfolio construction, joint Fama–MacBeth regression and Table 3 trend equation. Table 3 reports 10b coefficients and one-tailed attenuation p-values. Its target is 432 months from January 1976 through December 2011. Published Table 2 means define the direction for each attenuation test. The original table values are used only as comparison targets.

The registered nine source references are CRSP.MSF, CRSP.DSF, CRSP.DSENAMES, CRSP.CCMXPF_LINKTABLE, COMP.FUNDA, COMP.FUNDQ, FF.FACTORS_MONTHLY, FF.FACTORS_DAILY and FRB.RATES_DAILY. The build also uses the two already approved prepared inputs for Pástor–Stambaugh liquidity and archived Fama–French monthly factors. No source or conversion table was added. The catalog identifies CURCD and CURCDQ as ISO currency codes.

CRSP monthly PRC is dollars per share and SHROUT is thousands of shares. Company market equity is `abs(PRC)*SHROUT/1000`, in USD millions; the $1 screen uses the absolute prior-month close in dollars per share. Compustat CEQ is in millions, so book-to-market compares it with December company market equity only when CEQ is positive and the exact annual row has CURCD='USD'. Monthly volume is in 100-share units, hence Table 1 raw turnover is VOL/(10*SHROUT); daily volume for dollar-volume signals is in shares. The source's price sentence does not say which month. The primary screen uses the prior-month close at portfolio formation, consistent with lagged signals and before the outcome return; the earlier outcome-month screen remains a separate sensitivity.

The date and currency checks follow the selected source records. Annual accounting is assigned to the following calendar year's signals. The base BM sample requires current USD CEQ and positive December market equity. ACC and AG require the exact prior fiscal year and matching known current and prior CURCD; an unsupported currency pair makes the ratio unavailable, with no older-row fallback. PROFIT uses same-period IB/CEQ and requires known current currency. Blanks are unknown. The signal joins remain Panel A at t-1 and Panel B at t-2, except the explicitly lagged return variables. Quarterly SUE uses the latest RDQ available at the signal date and requires exactly the current and prior twelve fiscal quarters with one known matching CURCDQ. A stable non-USD quarterly history is permitted because standardized SUE is unitless; mixed/unknown histories and gaps are excluded. There is no currency conversion or stale-value backfill.

The one-dollar rule, annual and quarterly currency logic, price/share units, measurement timing and unresolved construction assumptions are recorded in design.md and submission.json. The table's underlying native source data are not rewritten by the narrative edits.

## Currency attrition and cross-period support

The previous BM screen contained 799,406 formation security-months, including 2,313 non-USD observations across 36 companies. The new primary formation build has 833,293 candidates before the annual/BM checks: 13,257 have no annual row, 2,372 have a matched non-USD CURCD, and no matched annual row has a blank code. Of the non-USD group, 2,313 otherwise have positive CEQ and December market equity and are removed; the other 59 already fail those positive-value requirements. The resulting USD-BM sample has 797,093 security-months, 2,313 (0.29%) fewer than before. There are two known consecutive annual currency switches, both in 2006; ACC and AG are unavailable for those exact fiscal-year pairs. There is no stale annual substitution.

| Outcome year | Formation candidates | No annual row | Non-USD | USD BM eligible | Switch pairs | ACC available | AG available | PROFIT available |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1976 | 25,759 | 1,014 | 279 | 24,341 | 0 | 23,098 | 24,286 | 24,341 |
| 1977 | 25,394 | 977 | 231 | 24,081 | 0 | 22,616 | 23,980 | 24,045 |
| 1978 | 26,907 | 1,125 | 281 | 25,338 | 0 | 23,698 | 25,257 | 25,304 |
| 1979 | 26,313 | 1,024 | 240 | 24,858 | 0 | 23,146 | 24,759 | 24,822 |
| 1980 | 25,846 | 1,000 | 176 | 24,483 | 0 | 22,616 | 24,322 | 24,483 |
| 1981 | 25,367 | 796 | 210 | 24,221 | 0 | 22,015 | 24,127 | 24,185 |
| 1982 | 24,968 | 748 | 172 | 23,941 | 0 | 21,504 | 23,805 | 23,917 |
| 1983 | 24,672 | 598 | 155 | 23,744 | 0 | 21,236 | 23,634 | 23,714 |
| 1984 | 24,257 | 583 | 162 | 23,292 | 0 | 20,779 | 23,199 | 23,268 |
| 1985 | 23,606 | 543 | 143 | 22,571 | 0 | 19,842 | 22,344 | 22,535 |
| 1986 | 22,887 | 559 | 106 | 21,772 | 0 | 19,025 | 21,648 | 21,731 |
| 1987 | 22,399 | 525 | 47 | 21,255 | 0 | 18,211 | 21,094 | 21,222 |
| 1988 | 22,708 | 402 | 12 | 21,770 | 0 | 18,391 | 21,593 | 21,721 |
| 1989 | 22,189 | 285 | 0 | 21,198 | 0 | 17,379 | 21,097 | 21,158 |
| 1990 | 21,438 | 218 | 0 | 20,478 | 0 | 16,690 | 20,398 | 20,454 |
| 1991 | 21,583 | 131 | 7 | 20,623 | 0 | 16,916 | 20,535 | 20,623 |
| 1992 | 22,431 | 185 | 19 | 21,441 | 0 | 17,570 | 21,373 | 21,410 |
| 1993 | 23,652 | 160 | 15 | 22,472 | 0 | 18,417 | 22,424 | 22,460 |
| 1994 | 24,485 | 153 | 2 | 23,453 | 0 | 19,175 | 23,379 | 23,453 |
| 1995 | 24,999 | 155 | 0 | 24,078 | 0 | 19,613 | 24,040 | 24,078 |
| 1996 | 25,438 | 258 | 0 | 24,417 | 0 | 19,950 | 24,377 | 24,410 |
| 1997 | 26,396 | 314 | 0 | 25,281 | 0 | 20,597 | 25,234 | 25,257 |
| 1998 | 26,803 | 349 | 0 | 25,586 | 0 | 20,811 | 25,498 | 25,563 |
| 1999 | 26,468 | 271 | 0 | 25,445 | 0 | 20,509 | 25,300 | 25,423 |
| 2000 | 24,803 | 107 | 0 | 23,912 | 0 | 19,081 | 23,785 | 23,896 |
| 2001 | 22,770 | 124 | 3 | 21,947 | 0 | 17,462 | 21,944 | 21,935 |
| 2002 | 21,640 | 71 | 0 | 20,774 | 0 | 16,495 | 20,766 | 20,762 |
| 2003 | 21,538 | 70 | 0 | 20,683 | 0 | 16,540 | 20,665 | 20,659 |
| 2004 | 21,278 | 60 | 1 | 20,548 | 0 | 16,526 | 20,537 | 20,524 |
| 2005 | 21,070 | 56 | 10 | 20,439 | 0 | 16,539 | 20,427 | 20,427 |
| 2006 | 20,858 | 101 | 12 | 20,056 | 2 | 16,276 | 20,037 | 20,035 |
| 2007 | 20,375 | 79 | 21 | 19,592 | 0 | 15,909 | 19,563 | 19,554 |
| 2008 | 19,170 | 76 | 24 | 18,581 | 0 | 15,077 | 18,530 | 18,559 |
| 2009 | 17,917 | 45 | 20 | 17,082 | 0 | 13,886 | 17,059 | 17,082 |
| 2010 | 17,581 | 31 | 12 | 16,785 | 0 | 13,618 | 16,773 | 16,785 |
| 2011 | 17,328 | 64 | 12 | 16,555 | 0 | 13,497 | 16,529 | 16,555 |
| **Total** | **833,293** | **13,257** | **2,372** | **797,093** | **2** | **674,710** | **794,318** | **796,350** |

The outcome-month-price alternative has 832,439 candidates and 796,397 USD-BM observations; the primary formation-price sample has 797,093. The formation sample has 1,845.12 securities and 1,817.59 companies per month. By signal, Panel A averages 1,845.12 securities for R1/R212 and 1,560.78 for ACC; Panel B averages 1,845.12 for R1/R212 and 1,559.53 for ACC. SUE support averages 1,742.89 in Panel A and 1,738.31 in Panel B.

Across 692,143 linked RDQ events during 1976–2011, 65,925 lack a complete 13-quarter history and 2,336 complete histories fail the single known currency check. There are 6,780 stable known non-USD histories and 583,949 usable event SUE observations. The final Panel A SUE sorts contain 752,927 security-month observations and are all USD; this is portfolio support after announcement-date joins, not the count of distinct RDQ events. The Panel B complete-case population has 640,540 security-months over 432 months (mean 1,482.73, range 1,049–1,937), and every monthly joint fit is rank 12.

## Population and Table 1 comparison

The updated formation-date sample averages 1,817.59 PERMCOs and 1,845.12 PERMNOs per month; Table 1 reports 1,422 firms. The PERMCO and PERMNO averages are 27.8% and 29.8% above that count. Market equity and turnover comparisons use the stated units.

| Table 1 quantity | Published | Attempt 04 |
|---|---:|---:|
| Average firms/securities per month | 1,422 firms | 1,817.59 PERMCOs; 1,845.12 PERMNOs |
| Market equity mean, $bn | 2.580 | 3.17581 |
| Market equity median, $bn | 0.542 | 0.54891 |
| Market equity SD, $bn | 6.265 | 10.6521 |
| Raw turnover mean | 0.086 | 0.085693 |
| Raw turnover median | 0.065 | 0.063191 |
| Raw turnover SD | 0.078 | 0.091991 |

No vintage explanation is inferred for the remaining population and size differences. Relative to attempt_03, the currency trim changes the average base sample from 1,850.48 to 1,845.12 PERMNOs and from 1,822.88 to 1,817.59 PERMCOs. The outcome-price alternative averages 1,843.51 PERMNOs and 1,816.00 PERMCOs.

## Table 2 diagnostics

Table 2 Panel A reports mean monthly high-minus-low returns in percent. Its published signs match 11/12 current means; TURN differs. Panel B means of the monthly joint coefficients also match 11/12; SIZE differs. These are 24 individual Table 2 comparisons; EW is not a Table 2 individual characteristic.

| Characteristic | Published A | Attempt A | Same sign | Published B | Attempt B | Same sign |
|---|---:|---:|:---:|---:|---:|:---:|
| SIZE | −0.559 | −0.4821 | Yes | −0.267 | 0.0187 | No |
| BM | 0.997 | 0.6890 | Yes | 0.145 | 0.1793 | Yes |
| TURN | −0.493 | 0.2675 | No | −0.031 | −0.0184 | Yes |
| R1 | −0.502 | −1.2450 | Yes | −0.327 | −0.5282 | Yes |
| R212 | 1.439 | 1.3653 | Yes | 0.218 | 0.2114 | Yes |
| ILLIQ | 0.516 | 0.1843 | Yes | 0.213 | 0.1240 | Yes |
| ACC | −0.330 | −0.4963 | Yes | −0.059 | −0.0915 | Yes |
| AG | −0.551 | −0.6876 | Yes | −0.067 | −0.1105 | Yes |
| ISSUE | −0.930 | −0.8001 | Yes | −0.067 | −0.0576 | Yes |
| IVOL | −0.637 | −0.5101 | Yes | −0.223 | −0.2344 | Yes |
| PROFIT | 0.168 | 0.5617 | Yes | 0.027 | 0.1423 | Yes |
| SUE | 0.739 | 1.2649 | Yes | 0.076 | 0.1963 | Yes |

For EW, the Table 2 signs imply long low SIZE, R1, TURN, ACC, AG, ISSUE and IVOL, and long high BM, R212, ILLIQ, PROFIT and SUE. The oriented raw average from rounded published means is 0.00655083; the literal high-minus-low average is −0.00011917. The article's footnote 11 reports mean log(1+EW)=0.00644, which is a different statistic. Attempt_04 has an oriented raw mean of 0.006682 and mean log outcome of 0.0065648. These aggregate checks support the orientation, without claiming the authors' exact EW implementation.

## Table 3 comparisons

The following slopes are on the published 10b scale. `p_att` is the one-sided attenuation test. Published targets are read from Table 3; reproduction p-values are displayed to three decimals (values below .001 are shown as `<.001`). Decision agreement below uses the unrounded native Stata values and the paper's p<.10 convention. Conventional two-sided OLS p-values remain in parentheses in the exports as required by the table template; R-squared and adjusted R-squared are also present.

| Panel A | Published 10b | Published p_att | Attempt 04 10b | Attempt 04 p_att |
|---|---:|---:|---:|---:|
| SIZE | 0.082 | 0.045 | 0.070 | 0.063 |
| BM | −0.047 | 0.076 | −0.016 | 0.322 |
| R1 | 0.124 | <.001 | 0.134 | <.001 |
| R212 | −0.142 | 0.012 | −0.137 | 0.018 |
| TURN | 0.046 | 0.103 | 0.043 | 0.127 |
| ILLIQ | −0.058 | 0.074 | −0.056 | 0.079 |
| ACC | 0.028 | 0.082 | 0.019 | 0.167 |
| AG | 0.027 | 0.123 | 0.017 | 0.249 |
| ISSUE | 0.036 | 0.046 | 0.021 | 0.160 |
| IVOL | −0.026 | 0.687 | −0.007 | 0.550 |
| PROFIT | 0.058 | 0.961 | 0.043 | 0.882 |
| SUE | −0.048 | 0.006 | −0.083 | 0.002 |
| EW | −0.045 | <.001 | −0.044 | <.001 |

| Panel B | Published 10b | Published p_att | Attempt 04 10b | Attempt 04 p_att |
|---|---:|---:|---:|---:|
| SIZE | 0.026 | 0.013 | 0.003 | 0.302 |
| BM | −0.004 | 0.290 | −0.003 | 0.302 |
| R1 | 0.033 | <.001 | 0.038 | <.001 |
| R212 | −0.035 | 0.003 | −0.012 | 0.094 |
| TURN | 0.007 | 0.066 | 0.005 | 0.164 |
| ILLIQ | −0.004 | 0.344 | 0.009 | 0.923 |
| ACC | 0.005 | 0.103 | 0.007 | 0.045 |
| AG | −0.002 | 0.695 | −0.002 | 0.680 |
| ISSUE | 0.003 | 0.282 | −0.001 | 0.656 |
| IVOL | 0.020 | 0.020 | 0.032 | <.001 |
| PROFIT | −0.005 | 0.176 | 0.001 | 0.575 |
| SUE | −0.010 | 0.019 | −0.023 | <.001 |

Across all 25 fits including EW, 22 coefficient signs match the published Table 3 signs. Nineteen attenuation decisions match at the one-sided 10% threshold, and 16 fits match both sign and decision. The paper has 15 p-values below .10; attempt_04 has 11. Separately, against the original Table 2 effects, 10 of 12 individual Panel A slopes and 8 of 12 individual Panel B slopes point toward attenuation. Five of the 12 individual Panel A and five of 12 Panel B tests are below .10; EW is the separate 25th Table 3 fit. These counts use the paper's one-tailed attenuation convention, not the two-sided parenthesized p-values.

## Panel B, IVOL and native checks

Panel B follows the article's two-pass structure. Full-period PERMNO betas use Mkt–RF, SMB, HML, UMD and the Pástor–Stambaugh main non-traded liquidity innovation. The historical premium is an expanding mean through the previous month on the common factor history; the monthly one-year proxy is the last nonmissing DGS1 month-end yield divided by 1,200. These are documented best-effort choices because the article does not prescribe the premium series. The first pass has 6,915 candidates and 6,812 full-rank estimates. After monthly winsorization and standardization, all 12 characteristics enter the second pass jointly. The common complete-case population averages 1,482.73 securities (range 1,049–1,937) and each of its 432 monthly fits is rank 12. Conventional OLS standard errors are used because the article does not specify a trend correction.

The daily IVOL stage has 2,763,317 candidate security-month groups: 2,713,142 full-rank fits, 50,175 rank/degrees-of-freedom failures and 16,102 full-rank zero-RMSE fits retained as zero IVOL. No full-rank fit has missing RMSE. The build log contains 27 warnings that the range of `exret` is very small relative to its mean. In the existing aggregate-only warning audit, 26 of those groups are rank/df failures excluded by the IVOL filter; the remaining full-rank group has positive residual variance and positive RMSE. None is a zero-variance fit. Thus the 26 warnings do not enter the ranks, and the one valid warning group enters as its positive residual-based IVOL; only the separately diagnosed zero-RMSE fits enter as zero. This diagnostic reports grouped counts only and exposes no security identifiers. The currency correction leaves the daily IVOL calculation unchanged.

The native SAS log has no error, uninitialized-variable or remerge messages. Both Stata cells and the handoff completed successfully. The displayed Table 3 signs and stars are unchanged from attempt_03; currency trimming modestly changes coefficients and probabilities. Independent verification covered the nine frozen data references, all 25 fit registrations, native result signatures, output files, source and TeX exports.

## Remaining limits

The replication still differs from the article in the larger Table 1 population, Table 2 TURN and SIZE signs, and several Table 3 point estimates and inference decisions. The paper leaves some details unstated: Panel A signal lag, ISSUE denominator, tied-rank rule, SUE EPS mnemonic and split adjustment, factor premium construction, one-year-rate conversion and trend standard-error correction. No construction was selected to make a published coefficient or star match.
