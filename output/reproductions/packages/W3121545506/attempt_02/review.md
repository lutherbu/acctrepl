# Review: W3121545506, Table 4 columns 2, 4 and 6 (attempt 2)

## Verdict
Accept after one repair. All three fits execute. Agreement with the published estimates is a separate matter: the unexplained audit fee (UAF) is positive and significant in all three, but samples and several other coefficients differ.

## Sources checked
Paper (physical PDF pages): 10-15 (audit fee model, accrual quality), 17 and 24 (variable definitions), 20-22 (events, timing, matching), 23-24 (Table 4 and its note). The model record, the accepted preparation, `design.md`, `build.sas` and `stata.ipynb`.

## Repair: SDC issuer link for MERGER, IPO, SEO and ISSUANCE
**This change was decided after attempt 1's estimates existed and were known to the coordinator. It rests on dates only.**

Attempt 1 counted a deal only if the issuer link was active on the deal date. Page 11 defines IPO as an indicator for the year of the initial public offering. Checked independently before the code was changed:
- Among firms with a Compustat IPODATE in 2000-2010, the first validated CIK-CUSIP link starts after IPODATE for 96% of 1,893 firms (median 135 days); the first CRSP link does so for 13% of 2,207.
- Among linked fee firm-years whose fiscal year contains IPODATE (1,603), the dated rule flags 8.6% and the repaired rule 66.9%.
- Flagged years that IPODATE contradicts: 8 before, 30 after. Flagged years with no IPODATE: 20 before, 182 after.

Firm-years flagged, before to after: MERGER 17,127 to 17,871; IPO 166 to 1,285; SEO 3,148 to 3,222; ISSUANCE 2,456 to 2,491. No other definition changed. The column titles of the sensitivity descriptives table were also made descriptive.

## UAF estimates before and after the repair
Conditional logit coefficient on UAF, two-sided p in parentheses. Numbers of observations are unchanged by the repair.

| Sample | N | Attempt 1 | Attempt 2 |
|---|---:|---:|---:|
| Restatement (primary) | 826 | 0.480 (0.001) | 0.476 (0.001) |
| Fraud (primary) | 460 | 0.581 (0.005) | 0.563 (0.007) |
| Comment letter (primary) | 16,026 | 0.251 (<0.001) | 0.251 (<0.001) |
| Restatement, period-end rule | 1,054 | 0.406 (0.002) | 0.401 (0.002) |
| Restatement, 365-day window | 756 | 0.456 (0.003) | 0.451 (0.004) |
| Restatement, pair UAF timing | 826 | 0.429 (0.004) | 0.422 (0.004) |
| Fraud, pair UAF timing | 460 | 0.526 (0.009) | 0.510 (0.011) |
| Restatement, firm exclusion | 826 | 0.495 (0.001) | 0.491 (0.001) |
| Fraud, firm exclusion | 460 | 0.664 (0.002) | 0.646 (0.002) |
| Comment letter, firm exclusion | 5,818 | 0.794 (<0.001) | 0.803 (<0.001) |
| Restatement, MKVALT | 816 | 0.505 (0.001) | 0.499 (0.001) |
| Fraud, MKVALT | 448 | 0.583 (0.006) | 0.565 (0.008) |
| Comment letter, MKVALT | 15,664 | 0.191 (<0.001) | 0.193 (<0.001) |

## Comparison with Table 4 (page 23)
Paper p-values are as printed; its note marks one-tailed tests where a sign is predicted. Ours are two-sided.

| | Restatement: paper | ours | Fraud: paper | ours | Comment letter: paper | ours |
|---|---:|---:|---:|---:|---:|---:|
| N | 786 | 826 | 382 | 460 | 5,714 | 16,026 |
| UAF | 0.359 (0.007) | 0.476 (0.001) | 0.566 (0.007) | 0.563 (0.007) | 0.420 (0.001) | 0.251 (<0.001) |
| AQ | 1.914 (0.040) | 1.239 (0.398) | -1.330 (0.090) | 1.258 (0.568) | -0.456 (0.002) | -0.878 (0.004) |
| SMOOTH | 0.150 (0.083) | 0.250 (<0.001) | 0.006 (0.930) | -0.072 (0.166) | 0.027 (0.051) | 0.014 (0.174) |
| Pseudo R2 | 0.050 | 0.065 | 0.061 | 0.049 | 0.015 | 0.007 |

Read as one-tailed, the comment letter SMOOTH coefficient would have p of about 0.087; the exported table gives it no star. The paper's quartile changes in probability were not computed.

## What was recomputed independently
Code written for this review (Python, from raw library extracts) reproduced:
- audit fee inputs for all 71,036 linked fee firm-years, and UAF for all 48,957 complete firm-years;
- AQ, SMOOTH, sCFO, the other six controls and total assets for all 105,186 panel rows in 2000-2010;
- the irregularity (800), period-end (1,025), 365-day (733), fraud (465) and comment letter (16,792) event firm-years, with identical keys;
- every matched pair in all 13 samples, and the UAF coefficient of all 13 logits (all coefficients for the three primary ones).

All compared values matched. The recomputation follows the same written design, so it checks the implementation and not the design choices. The CIK-GVKEY rule was reproduced as coded, not as described (see below).

Matching: every pair has the same fiscal year and two-digit SIC; no control is used twice within a year; a firm can be a control in more than one year. In the outcome coding, 1 is the event firm-year.

Week-based fiscal years: in the cases inspected, a period ending a few days after a month-end was assigned to the preceding DATADATE, and the few-day overlap did not create an extra event year.

The TeX tables compile with shell escape disabled; the descriptive tables are wider than a page unless scaled. CSV, Markdown, RTF and TeX exports carry the same decimal numbers.

## Comment letters
Linked firm-years by fiscal year: 2001: 2; 2002: 7; 2003: 66; 2004: 1,526; 2005: 2,200; 2006: 2,168; 2007: 2,368; 2008: 2,944; 2009: 3,075; 2010: 2,436 (total 16,792). Matched pairs: 8,013 against 2,857 in the paper.

No coding error was found.
- 62.4% of 13,100 mapped conversations mark one fiscal year, 36.5% mark two and about 1% more. Of the two-year ones, 95.7% are a 10-K year plus only 10-Qs of the following year. This follows from counting every cited filing.
- A diagnostic that marks only the earliest year of each conversation gives 12,779 firm-years. It was not adopted or estimated.
- 10-Q mapping by filing date: 60 of 8,522 references are filed 300 or more days before the assigned year-end (probably late filings); 29 firm-years rest only on them.
- 136 firm-years are left out because the filing's known period matches no firm-year.

The reason for the gap with the paper is not established.

## Remaining limits
- CIK-GVKEY link: rows with an open end date (.E) are not used, because the code tests only for a blank end date. Treating them as open would add 306 GVKEY-fiscal years in 2000-2010 (of about 90,000), and many second, non-header CIKs on years already linked. Not changed; referred to the coordinator. No estimate was run under the alternative.
- IPO still misses about a third of fee firm-years whose fiscal year contains IPODATE.
- Processing order leaves the number of pairs unchanged but moves estimates. UAF ranged over 0.464-0.480 (restatement, six orders), 0.563-0.567 (fraud, six orders) and 0.251-0.303 (comment letter, four orders). The declared order gives the highest restatement and the lowest comment letter value among those tried. It is kept.
- Comment letter controls are often far in size from their events: the median relative asset gap is 19% and 7% of pairs differ by more than 100%; 882 events with all variables have no control. The matched samples of the other two tests are close (median 2%).
- Current data vintages. SDC filters, tenure and litigation SIC ranges are not checked against the authors' code.
- Missing-value alternatives, other comment letter mappings, the literal cash-sales formula, a current-asset SMOOTH deflator, matching with replacement and unwinsorized accrual inputs remain untested.
