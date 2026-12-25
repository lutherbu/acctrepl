# Independent scientific review

## Scope and construction

The four executed targets are the full-sample annual models in Table 4: Panel A (iii), `CRANK_ALL`, and Panel B (i)–(iii), `CRANK_ACCR`, `CRANK_SKEW`, and `CRANK_PZ`. The reconstruction uses the article’s difference-in-differences contrast, full lower-order interaction terms, controls, two-digit SIC and year fixed effects, and firm/year clustered inference. `POST` is omitted by Stata because it is collinear with the year effects; the other lower-order terms and the focal triple interaction are estimated.

The design now states the PZ reserve construction and its zero-fill assumptions, and describes the local 1993 Merton reconstruction for `HEDF93`. It distinguishes fiscal-year R&D schedule age from calendar-year outcome labels. The 1991 Lev–Sougiannis schedule is used across years, missing reserve inputs are explicitly treated as zero, and incomplete reserve histories, currency mismatches, and nonpositive denominators are documented. The authors’ EDF program/input are unavailable, so `HEDF93` remains a local approximation. Historical Delaware status is dated through GSET and CRSP/CCM links; GSET coverage does not support fitted state observations in 1988–1989.

The S34 ownership construction uses the first filing vintage per manager and quarter, dated CRSP name and CCM links, and share-count factors at filing and holding dates. S34 share counts, CRSP shares-outstanding units, unmatched positions, factor availability, and the effects of ownership ratios above one are reported separately. In the constructed ownership data, 195,185 rows are issuer-quarter ratios, 195,158 have numerator and denominator factor support, and 191,647 are complete; 8,272,040 is the separate manager/CUSIP group count. No ratio is capped. One baseline estimation row has a quarterly ratio above one, but no annual mean ownership ratio exceeds one. The date and historical-identity limitations of the S34 vintage are stated.

## Results and comparison

The common SAS sample has 1,689 observations at 322 firms, covering 1990–1991 and 1993–1996. Each Stata fit drops two singletons and has 1,687 observations, 322 firm clusters, and six year clusters. The paper reports 18,827 firm-years for 2,705 firms over the full period (9,112 pre-period and 9,715 post-period observations). The local raw annual input has 86,674 rows versus 86,672 in the paper; latest-dated selection leaves 86,385 unique GVKEY/calendar-year rows. The remaining difference is disclosed rather than attributed to later screens.

The fitted focal triple-interaction estimates and two-tailed p-values are:

| Outcome | Local estimate (p-value) | Published estimate |
| --- | ---: | ---: |
| `CRANK_ALL` | 0.109 (0.908) | 0.489 |
| `CRANK_ACCR` | −2.044 (0.028) | 0.587 |
| `CRANK_SKEW` | 1.810 (0.492) | 0.424 |
| `CRANK_PZ` | 0.560 (0.193) | 0.456 |

Agreement is poor: the accrual estimate reverses sign, and the other estimates differ materially. The results are not tuned to the reported coefficients. The composite conservatism rank has mean 4.513, standard deviation 1.760, and quartiles 3.333, 4.333, and 5.667 in the actual Stata sample, compared with the paper’s mean 4.500, standard deviation 1.756, and the same reported quartiles.

## Supporting evidence and inference limits

The stable-incorporation-state support sample has 1,654 actual observations at 316 firms. Its focal estimates are 0.130 (p=0.890), −2.201 (p=0.026), 1.637 (p=0.539), and 0.954 (p=0.057), in outcome order. The literal-OANCFY check has 1,687 observations per fit: single-quarter and literal-YTD `CRANK_SKEW` estimates are 1.810 (p=0.492) and 0.262 (p=0.832); the corresponding `CRANK_ALL` estimates are 0.109 (p=0.908) and −0.407 (p=0.433). These are supporting diagnostics and do not replace the four assigned baseline targets.

The PZ fiscal-age construction yields 50,361 valid reserve outcomes versus 49,186 under the calendar-age counterfactual; the resulting balanced samples contain 1,689 and 1,667 rows. The local EDF construction has 6,204 linked equity/debt observations with price and rate support, 5,787 observations meeting the 100-return requirement, and 5,698 converged EDFs. Its 75th-percentile cutoff is 0.003922625, with one cutoff tie and 1,425 issuers classified high risk.

There are only six year clusters. The `CRANK_ACCR`, `CRANK_SKEW`, and `CRANK_PZ` two-way clustered covariance matrices receive the Cameron–Gelbach–Miller non-PSD adjustment and have no omnibus F statistic. `CRANK_ALL` reports F(12,5)=4.62. Individual focal coefficients and two-tailed p-values are present; their inference should be read with the small number of year clusters and covariance adjustments in view.

## Reproducibility and outputs

The portable SAS and Stata source files and notebooks are synchronized. The clean replay instructions name the required read-only local libraries, pre-run directories, environment variables, native commands, and installed Stata dependencies. No author code was executed. The primary and supporting regression and descriptive tables were reviewed in Markdown, CSV, RTF, and TeX. Their current rendered versions were inspected; the literal-OANCFY descriptive table now uses clear control labels consistent with the other descriptive tables.

The reconstruction is a best-effort analysis with meaningful coverage and source limitations, and it does not reproduce the published estimates. Its code, aggregate evidence, sample differences, and inference qualifications are documented sufficiently to assess the results.
