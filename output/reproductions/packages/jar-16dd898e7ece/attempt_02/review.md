# Review: Table 1, column (ii)

## Source check

I checked the complete Loughran–McDonald (2016) paper and the rendered Table 1, column (ii), on PDF pages 36–37 (printed page 1222). The paper tests for the case-insensitive phrase `non-GAAP`, uses a postfiling market-model RMSE over event days 6–28, and reports year and industry fixed effects with standard errors clustered by both dimensions. Its displayed column reports a non-GAAP coefficient of 0.054 with t = 2.64, N = 66,707, and adjusted R-squared of 46.97%. The control rows and their signs agree with the numbers read from the table. The preceding discussion describes the file-size variable using the natural logarithm of gross complete-submission text bytes measured in megabytes. The 2016 article refers readers to Loughran and McDonald (2014), *Measuring Readability in Financial Disclosures* (Journal of Finance 69, 1643–1671; DOI 10.1111/jofi.12162), for some sample and control details.

## Construction review

The assigned code retains the CIK and accession together as the filing key. This is necessary because the reviewed frame contains accessions listed under multiple issuer paths. The full local frame has 190,191 issuer paths; 190,190 named files were present and passed closing-header and identity checks. Header values supplied the standard identity for 189,000 files; 1,190 were resolved by the documented filename fallback. One absent path is a 1996 10-K405. The parser removes the header through `</Header>`, reads each named file through end of file, removes inline and cross-line tags, and counts alphabetic body tokens. It checks and splits long physical records before the Stata text fields are formed. The 401 regular-line and 106 long-line comparisons found no mismatches for the tested text and identity quantities; the largest measured physical line was 236,247 characters. Header `GrossFileSize`, rather than cleaned-file length, is used for logged size. Bounded header/raw-source comparisons support that field’s meaning; the current author-maintained Stage One files are not claimed to be historically byte-equivalent.

The body screen requires 2,000 alphabetic tokens, and the phrase flag is based on the literal `non-GAAP` in the body without case sensitivity. The reviewed aggregate pass has 186,033 word-eligible filings and 9,685 phrase hits before cohort restrictions. The implemented chronology keeps the earliest original filing per CIK and calendar year, using accession order for same-day ties, then applies the 180-calendar-day spacing rule. This is a documented best-effort reading; the cited protocol does not settle earliest versus latest filing selection. After the one-per-year and word eligibility screen there are 181,576 rows, and 181,003 remain after the spacing screen. Of these, 90,011 receive unique name links. The final joined handoff contains 83,157 distinct CIK/accession rows; 55,320 are complete for the fitted variables, and Stata drops four singleton observations for N = 55,316. No target N was imposed.

The filing-to-Compustat and filing-to-CRSP links are dated. Current accounting uses the latest annual record dated on or before filing, requires `CURCD` USD, and does not backfill an older USD observation when the latest record is non-USD. Every complete model row passes the USD check. The preferred-stock subtraction and common-equity fallback follow the recorded design. The median Compustat-date-to-filing lag is 83 days; a fiscal date at or before a filing does not establish that the accounting information was publicly available then. The CRSP event date is the first index trading session on or after the SEC filing date; price and common-share-code screens are applied before measuring returns. There are 1,005 complete-row event dates after the filing date because of this trading-session convention, and none before it. The design uses day-minus-one market capitalization in USD millions and logs the positive book-to-market ratio.

The windows are distinct: the prefiling alpha is the market-model intercept from days −252 to −6; prefiling RMSE uses days −257 to −6; postfiling RMSE uses days 6–28. Returns are multiplied by 100 before the market models, so both RMSE measures and the prefiling intercept are in percentage points. The absolute two-day buy-and-hold abnormal return is a 0–1 decimal fraction. The SAS handoff contains that variable in percentage points; the Stata cells divide it by 100. This corrects the regressor’s units without changing the sample or SAS construction signature.

## Results and inference

The source table and reproduced baseline are compared below.

| Measure | Published Table 1(ii) | Reproduced |
| --- | ---: | ---: |
| Non-GAAP coefficient | 0.054 | 0.0583409 |
| Non-GAAP t-statistic | 2.64 | 2.77 |
| Non-GAAP two-sided p-value | not printed | 0.013 |
| Absolute abnormal-return coefficient | 5.048 | 4.977498 |
| Absolute abnormal-return t-statistic | 17.59 | 20.92 |
| Observations | 66,707 | 55,316 |
| Adjusted R-squared | 46.97% | 46.14% |

The reproduced table labels the abnormal-return regressor as a decimal fraction, the RMSE outcome and prefiling RMSE as percentage points, and file size as MB. Before the unit correction, the same coefficient and standard error were 0.049775 and 0.0023795 when the regressor was passed in percentage points. After dividing by 100, they are 4.977498 and 0.2379488. At the available display precision both scale by 100; t = 20.92 and p = 0.000 are unchanged. The non-GAAP coefficient and inference, N, R-squared (0.4624), and adjusted R-squared (0.4614) also remain unchanged. The primary effect is positive and statistically significant at 5%, but it does not carry the paper’s displayed 1% marker under the reproduced two-way clustered inference.

The baseline uses 77 two-digit SIC groups and 18 filing-year clusters. Stata reports a non-positive-semidefinite two-way VCV and applies the Cameron–Gelbach–Miller adjustment; it also omits the overall F statistic because of collinearity or few clusters. The coefficient-level t-statistic and two-sided p-value are available using 17 denominator degrees of freedom. The exported tables show p-values, while the native log retains t-statistics for direct comparison with the article.

The complete filing-level sample has 55,320 observations and 55,264 distinct PERMNO/event-date pairs. The 56 repeated pairs are across different CIKs; the groups have matching non-GAAP flags, book-to-market values, and postfiling RMSE. A review-only one-per-PERMNO/event-date fit gives N = 55,260 after four singleton drops, non-GAAP coefficient 0.0581929, t = 2.75, p = 0.014, and adjusted R-squared 0.4613. I retain the filing-level baseline because the outcome and text measure attach to filings, while reporting the security-event result as a sensitivity check.

## Execution and limitations

The runner verified the predecessor’s SAS signature and reused its valid SAS outputs; no long SAS rebuild was needed. Both registered Stata cells completed successfully and refreshed the regression and descriptive exports in CSV, Markdown, RTF, and TeX. The native SAS log confirms the COMP, SEC, CRSP, and CCM library bindings and reads. Attempt validation with current results passed with no errors; it retained six generic dynamic-source warnings because those library bindings cannot be resolved statically from the registered source declarations. The two generated TeX tables compiled successfully.

The sample remains below the published count by 11,391 observations. The current local Stage One version, the absent path, historical parser differences, unresolved earliest/latest duplicate ordering, the unspecified industry mapping, accounting timing and preferred-equity choices, security-event duplicates, and vintage differences may contribute. The paper does not fully state the historical parser, all valid security-selection tie rules, or the exact industry classification. These limitations are not resolved by matching the reported estimates; no sample or estimates were tuned to the paper.
