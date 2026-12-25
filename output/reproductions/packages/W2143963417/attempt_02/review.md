# Independent reproduction review

## Scope and source checks

This review covers the supplier-only ROA and ROE specifications in Table 2, Panel A, columns 1–2, for 1977–2006. The article’s printed Table 2 (pp. 373–374) reports annual cross-sectional regressions, annual CC decile ranks scaled from 0 to 1, time-series mean coefficients, two-digit SIC indicators, and Fama–MacBeth t-statistics corrected with Newey–West lag 3. The corresponding table footnote gives the definitions of MV, AGE, SG, CONGLO, and FLEV. The article reports 25,389 observations, a Rank(CC) coefficient of 0.0220 (t=6.02) for ROA and 0.0471 (t=4.82) for ROE, and adjusted R-squared values of 0.165 and 0.172.

The original sample description (printed p. 368) excludes financial services firms, negative operating margins, and negative book equity. The article’s notes do not impose a 10 percent customer disclosure floor; they say some below-10-percent customers are reported, and the article says sales to private customers still enter CC. I therefore used all nonmissing CTYPE=COMPANY customer sales, without a customer GVKEY requirement. The annual business segment indicator uses the current reporting vintage, matched on supplier DATADATE=customer/segment SRCDATE; a segment count requires nonmissing BUSSEG SIDs. OPSEG is only an expansion sensitivity.

The provider guide describes annual SALE and SALECS in millions, with SALECS as principal-customer sales (printed p. 280). Thus the same-period CC ratio uses comparable supplier and customer sales units. The customer key GVKEY+SRCDATE+CID is unique in the prepared customer rows; customer SID and names are not used as identities. CTYPE categories are kept distinct, and only COMPANY rows enter CC. No global unit conversion can explain the large CC values.

## Construction and ranking checks

ROA is IB divided by beginning assets; ROE and FLEV use beginning SEQ. The archived Compustat guide defines SEQ as common and preferred shareholders’ interest and CEQ as common shareholders’ interest only. Because the article says shareholders’ equity without specifying a Compustat item, SEQ is the primary interpretation. A CEQ comparison uses the same SEQ/CEQ-eligible observations and holds the annual CC rank, controls, dates, and SIC indicators fixed. The article’s negative-equity screen does not specify whether the equity field is current or beginning-year; this implementation requires nonnegative current SEQ and positive beginning SEQ for ROE and FLEV.

Accounting ratios and SG use exact 12-month prior annual records with matching current/prior CURCD. Market equity uses an exact same-date issue/price match and its security trading currency; CAD prices are converted to USD using the latest positive same-month FRB DEXCAUS rate on or before the supplier date. All 39,922 final main-fit observations have matched accounting and price currency; 396 CAD-priced observations have the required FX conversion. The SIC control uses valid historical SICH and a unique dated CRSP fallback, and excludes SIC 60–69. The main CONGLO variable counts current BUSSEG records; the OPSEG fallback is reported separately.

The baseline rank is formed by fiscal year among the 39,922 complete main-specification observations using ten groups, then scaled from 0 to 1. The customer-sales consistency sensitivity recomputes annual ranks in its restricted sample. The CEQ comparison holds ranks and sample fixed. Every baseline annual cross-section is represented; the ROA and ROE fits each have 30 annual cross-sections and 39,922 firm-years. The Stata `xtfmb, lag(3)` inference uses the 30-year time series with 29 reference degrees of freedom. Annual adjusted R-squared is the mean of the 30 cross-sectional adjusted R-squared values.

## Full-sample results

| Variable | Paper ROA (coefficient; t) | Reconstructed ROA (coefficient; t, p) | Paper ROE (coefficient; t) | Reconstructed ROE (coefficient; t, p) |
| --- | ---: | ---: | ---: | ---: |
| Intercept | 0.012; 0.65 | 0.0602648; 3.48, 0.002 | -0.074; -1.31 | -0.0705929; -1.15, 0.259 |
| Rank(CC) | 0.0220; 6.02 | 0.0225562; 7.76, <0.001 | 0.0471; 4.82 | 0.0611946; 1.53, 0.138 |
| Log(MV) | 0.013; 11.97 | 0.0147788; 10.55, <0.001 | 0.027; 11.86 | 0.0429277; 5.35, <0.001 |
| Log(AGE) | -0.012; -3.02 | -0.0203208; -3.89, 0.001 | -0.027; -2.60 | -0.0583284; -2.33, 0.027 |
| SG | 0.039; 5.46 | 0.0187267; 3.53, 0.001 | 0.104; 6.29 | 0.0485052; 3.14, 0.004 |
| CONGLO | -0.014; -9.56 | -0.0193485; -13.00, <0.001 | -0.023; -5.83 | -0.0793870; -3.27, 0.003 |
| FLEV | -0.004; -5.28 | -0.0009399; -2.02, 0.053 | 0.034; 7.24 | 0.0726772; 4.83, <0.001 |
| Firm-years | 25,389 | 39,922 | 25,389 | 39,922 |
| Annual fits | Not printed | 30 | Not printed | 30 |
| Adjusted R-squared | 0.165 | 0.151 | 0.172 | 0.492 |

The ROA Rank(CC) estimate is close to the published coefficient and remains positive with stronger t-statistics. The ROE Rank(CC) coefficient is positive but not statistically significant, unlike the published estimate. Most control coefficients differ materially from the published values. The ROE adjusted fit is much higher than the published value. The available evidence does not isolate the source of the fit difference.

The reconstructed firm-year count exceeds the published count by 14,533 (57.2 percent) despite using the same stated period and all 30 annual fits. Annual attrition logs separately report customer completeness, financial screens, market-value currency resolution, SIC coverage, segment availability, and final eligibility. No single implementation or source check explains the full excess, and there is no evidence that establishes data vintage as its cause. I leave the count discrepancy unresolved rather than selecting filters to match the paper.

## Customer sales, tails, and sensitivities

In the baseline fit, CC has mean 1.189, standard deviation 219.458, median 0.038, and 95th percentile 0.354. The median and upper percentiles are close to the paper’s reported distribution, but the mean and standard deviation are far larger. ROE has mean 0.199 and standard deviation 6.237; its median and interquartile range are close to the paper, while the tails are much wider than the article’s mean 0.13 and standard deviation 0.36. No trimming or winsorization is specified in the paper, so neither is added to the baseline. The negative-operating-margin and book-equity screens are applied as described, and the paper’s raw-CC result is retained as a separate sensitivity.

The prepared customer source has no duplicate GVKEY+SRCDATE+CID keys. It does have repeated normalized names. A sensitivity counts exact repeated nonblank normalized customer-name/SALECS pairs once within each supplier-date; it leaves blank names and name repeats with different sales values separate. There are 428 main-sample supplier-dates with at least one such exact pair. This changes mean CC only from 1.189238 to 1.189060 and leaves the estimates close: ranked ROA is 0.0224724 (p<0.001) versus 0.0225562; ranked ROE is 0.0614854 (p=0.135) versus 0.0611946. Raw-CC ROA and ROE also change little. Exact name/value duplicates do not explain the ranked findings or the extreme distribution.

The broader annual construction history contains 472 supplier-dates where disclosed company-customer sales exceed supplier SALE; 135 of those occur in the 39,922-row main fit. The same fit has 21 CC values above 1, and all 21 are among those 135 sales-total violations. This is a feasibility sensitivity, not a paper-prescribed screen. Requiring total disclosed customer sales not to exceed supplier sales removes 135 observations, leaving 39,787; the restricted maximum CC is 1 and its mean and standard deviation are 0.088 and 0.135. Ranked ROA remains positive and significant (0.022129, p<0.001), while ranked ROE remains insignificant (0.0599102, p=0.146). Raw-CC ROA remains significant (0.0715122, p<0.001), but raw-CC ROE is no longer significant (0.1375446, p=0.243). Thus the raw-CC ROE inference is sensitive to a small set of economically inconsistent customer-total observations, while the main ranked ROE result is already insignificant.

The broad-history build count of 81 observations with CC above 1 applies to the 1950–2006 construction history, not the regression sample. The sample-specific counts in the final build log are 21 in the main fit and zero after the customer-sales consistency screen.

On the common 39,356-observation equity-definition sample, SEQ gives a Rank(CC) ROE coefficient of 0.0645349 (p=0.121); CEQ gives 0.0939791 (p=0.031). The primary SEQ result remains insignificant, and the CEQ definition does not reproduce the published estimate or inference. The 566-observation difference between the main SEQ sample and the common equity sample is not used to select a preferred result.

## Limitations

The paper does not define exact AGE construction or state whether SG requires exact annual-date alignment; the design uses first observed annual Compustat history as a firm-tenure proxy and an exact 12-month annual sales lag. The paper does not identify the numeric equity item or the timing of the negative-equity screen. Current data yield more observations than the published sample; the cause remains unknown. Extreme CC and ROE tails remain in the baseline, and raw-CC ROE significance depends on whether customer sales exceeding supplier sales are excluded. Customer names cannot identify all repeated customers, so exact name/value de-duplication is only a targeted sensitivity. None of these limitations is resolved by tuning to published estimates.
