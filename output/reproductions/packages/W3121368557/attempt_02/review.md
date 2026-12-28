# Independent review of Campbell et al. Table 5

## Execution and clean-copy replay

The assigned prepared reconstruction has four original-period OLS fits and 32 declared sensitivity fits. The registered attempt completed SAS and both Stata cells; validation with results passed all four scopes. The corrected text helper is bound to its frozen source digest. All 64 signed intermediate batches remained unchanged, and the registered full run reused them. The parser audit verified all 15,854 TSV rows and unique IDs: 15,842 public entries (15,832 SEC filing paths, nine index references, and one FF48 archive) and 12 local SAS inputs. The paper PDF is separately pinned outside the TSV. Nine standalone HTML primaries were matched to their index references; two primary locators use bare filenames. For multi-CIK submissions, the requested issuer was not first in 232 headers, and the parser retained the target issuer.

I also replayed the portable build and notebook in a fresh writable copy using the exact signed batch files and prepared input list, with the project root, SAS root, and Python path set explicitly. The Python text stage had 64 cache hits and zero misses. Direct SAS completed with no ERROR or WARNING lines and produced 10,681 firm-year rows. Direct Stata imported 10,681 observations and 189 variables; a full variable-by-variable and observation comparison against the registered DTA found no differences. I extracted and ran both code cells from the notebook. All 40 regenerated Markdown, RTF, CSV, and TeX files matched the registered exports byte-for-byte.

## Source and sample construction

The article reports 9,076 firm-years in each Table 5 model. This build begins with the assigned 15,832 SEC submission paths, not the paper's 43,081-observation Compustat starting frame, so the prepared universe is not a complete reconstruction of the paper's Table 1 frame. Among the assigned SEC paths, the main text pipeline requires machine-readable HTML with an observed Item 1A followed by Item 7. Item 7A is separately diagnosed and is not required. It records 32 non-HTML submissions, 2,551 filings without Item 1A, 1,020 lacking Item 7 conditional on Item 1A, and four with the wrong order.

| Sequential stage | Firm-years |
|---|---:|
| SEC filing paths | 15,832 |
| Ordered Item 1A and Item 7 HTML sections | 12,225 |
| Compustat matches | 11,321 |
| Dated CRSP–Compustat links | 10,681 |
| Twelve consecutive monthly returns | 10,356 |
| Both 250-session market-model windows | 9,496 |
| At least 10 Item 1A keywords | 9,492 |
| Filing-date price at least $2 | 9,161 |
| Complete cases before tail deletion | 7,765 |
| Final simultaneous tail-truncated sample | 5,688 |

The main text measures are complete cases; absent sections are not set to zero. The paper reports 8,099 observations for Table 2 MD&A measures but 9,076 for Table 5 despite MD&A controls and gives no complete imputation rule. This implementation therefore retains its smaller sample rather than tune to the printed N. The 23 continuous measures are screened simultaneously at pooled 1st and 99th percentiles, deleting observations outside any cutoff; ties remain. All 46 cutoffs were checked. This removes 2,077 observations from the complete-case sample and is deletion, not winsorization. The exact continuous-variable set and percentile interpolation are not specified by the paper. Final N by fiscal year is 1,238, 1,536, 1,558, and 1,356; there are 2,554 firms. All four baseline fits use the same 5,688 observations, and their native estimation N equals their declared input N.

The current Compustat record and any exact prior-year market-equity record must be USD. No older fiscal record substitutes for a missing t−1 value. DNI uses NI divided by lagged market equity and ETR uses TXT/(NI+TXT), following the literal Table 5 labels. IB is reported on common NI/IB support because prose describes income before extraordinary items. NI-based DNI in the final sample has mean 0.025, SD 0.087, and median 0.044, versus Table 2's 0.006, 0.029, and 0.009. This difference remains unresolved.

The parser selects primary HTML, uses emphasized item headings and filing order, screens candidate table-of-contents headings using the next item boundary and body length, and requires a substantive body of at least 100 words. Its separator-tag list does not include every tag in Appendix 2. A second lxml implementation checked 480 SHA-sorted HTML filings: full-text word counts agreed for all 480; Item 1A, Item 7, and Item 7A detection agreed on 473, 474, and 476 filings, respectively. Common section-length comparisons were generally within 1%, with a material Item 1A exception. These are implementation-consistency checks, not hand-labeled accuracy or a reproduction of the authors' validation. Unemphasized or absent sections and non-HTML submissions are not measured.

The Appendix 3 dictionary contains 382 extracted rows and 380 normalized entries. Pipe alternatives expand to 461 phrases, 459 distinct; the 13 dotted acronyms and six hyphenated forms are retained. Repeated patterns count once in the overall measure and once per matching category. Overlapping matches use longest-leftmost handling, which the article does not specify. The production matcher is unchanged from the implementation subjected to literal, boundary, punctuation, repeated-match, and overlap checks; the later source correction only fixes the FF48 industry-name filter. This establishes behavior under the declared conventions, not the authors' overlap policy.

## Model and benchmark comparison

The models are direct OLS with the Table 5 regressors, fiscal-year and FF48 indicators, and Huber–White standard errors clustered by GVKEY. There are no firm fixed effects. Daily market-model windows contain sessions −251 to −2 and +2 to +251 around the first common Fama–French session on or after filing; gaps in firm returns do not extend the window. Market beta is the market-excess-return slope, and STDERET is the residual standard deviation. Monthly RET compounds all 12 returns from fiscal month −8 through +3. Turnover is daily VOL/(10×SHROUT), a percent measure because DSF VOL is in shares and SHROUT is in thousands.

| Fit | N | Focal coefficient | Clustered SE | p-value | R² | Adjusted R² |
|---|---:|---:|---:|---:|---:|---:|
| BETA, keyword count | 5,688 | 0.0058655 | 0.0130593 | 0.653 | 0.4776 | 0.471 |
| BETA, all-word count | 5,688 | −0.0015900 | 0.0116716 | 0.892 | 0.4776 | 0.471 |
| STDERET, keyword count | 5,688 | 0.0005427 | 0.0003396 | 0.110 | 0.5804 | 0.575 |
| STDERET, all-word count | 5,688 | 0.0005698 | 0.0002974 | 0.056 | 0.5810 | 0.576 |

Table 5 reports N=9,076, adjusted R² of 0.449, 0.449, 0.561, and 0.561, and focal coefficients/printed standard errors of 0.0227 (0.0072), 0.0182 (0.0071), 0.0006 (0.0002), and 0.0005 (0.0002). The two BETA estimates here are smaller and statistically insignificant. The STDERET estimates are close in magnitude but less precise in the smaller sample; the all-word estimate is marginal at p=0.056. All 80 published coefficient/SE pairs were checked against Table 5, including the eight SE values printed as 0.0000. An independent score and fit check covered all 280 estimated terms across the four native fits.

The final-sample turnover mean is 0.935 percent (median 0.785), compared with Table 2's 8.307 (6.696). This is a substantial scale and population discrepancy, not evidence by itself of an error in the paper. The constructed daily turnover formula retains the source units; no coefficient calibration or rescaling was applied. On the 12,225 ordered-section candidates, mean Item 1A, Item 7, and whole-filing keyword counts are 304, 448, and 1,917. Table 2 reports 293, 425, and 1,110 on different final-sample denominators. The full-filing keyword difference is large and unresolved; it should not be read as a like-for-like comparison.

## Definitions, variants, and outputs

ALL_DISC counts the whole filing. The primary ALL_FOG measure covers the remainder after Items 1A and 7, following the p. 28 prose; the Table 5 note says whole filing, so that version is reported as a sensitivity. The variants also use IB in place of NI on common support, excess rather than raw stock returns, and Compustat PRCC_F instead of CRSP PRC for the $2 eligibility screen. The NI/IB, FOG, and market-return variants retain N=5,688; the Compustat-price version has N=5,740, and the shared CRSP/Compustat-price diagnostic has N=5,684.

The FF48 mapping covers all 48 industries, with 598 nonoverlapping SIC ranges and 5,054 covered SIC codes, including 11 ranges in industry 28. Compustat auditor codes 4–7 define Big Four; 10,525 of 10,595 dated auditor-name comparisons agree. TFN holdings use the earliest FDATE version for each manager/RDATE and retain all positive-share positions with nonmissing CUSIP. The latest RDATE not after fiscal year-end is used; holdings are linked to a unique date-valid NCUSIP at report date. FDATE is a vendor version date, not a verified public release time. Holdings are in shares and Compustat CSHO is converted from millions. The sample retains 489 ownership ratios above one; they are not capped. Thirty-eight retained filings have submission lags over 183 days. Both are reported as diagnostics, not exclusion criteria.

The four fit records each bind the same 15,854 unique input IDs and state the complete-case, OLS, and simultaneous-tail-screen assumptions. Their limitations align with the PDF ambiguity on NI/IB, missing MD&A treatment, truncation choices, ALL_FOG horizon, and the HTML parser's coverage. The baseline, descriptive table, and eight sensitivity panels each have Markdown, RTF, CSV, and TeX outputs. I checked all 40 exports, including column labels, CSV parsing, N, and applicable R² and adjusted R². Descriptives use the same 5,688-row baseline estimation sample. Width checks found no RTF table beyond 6.2 inches or TeX A4 overfull warning.
