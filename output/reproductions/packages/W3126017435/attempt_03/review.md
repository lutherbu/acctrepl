# Independent scientific reproduction review

## Scope and source checks

The assigned target is Gebhardt, Lee, and Swaminathan’s annual Fama–MacBeth regression in Table 7, Panel A, Model 3, for June formations from 1979 through 1995. The displayed Model 3 contains beta, log debt-to-market equity, log size, log forecast dispersion, long-term growth, log book-to-market, and the prior-year industry premium. The table note also names debt-to-book, but there is no debt-to-book coefficient in the displayed Model 3 columns; the reconstruction follows those displayed columns. Panel B’s standardized variables are outside scope.

I checked the original article’s forecast and clean-surplus timing discussion (printed pp. 143–144), payout rule (Section 2.6, printed p. 144), sample requirements (printed p. 145), Table 1 (printed p. 149), and Table 7 (printed p. 164; PDF p. 31). The 1979–1995 window, NYSE/AMEX common-stock population, ADR exclusion, June formation, two annual EPS forecasts, and need for Compustat book, earnings, dividends, and long-term debt agree with the source. The payout rule gives a separate denominator only for observed negative earnings. The paper does not prescribe zero-filling missing dividends or missing earnings.

The build’s source declarations match the assigned prepared input IDs and catalog keys. The executed SAS log assigns the Compustat, CRSP, CCM, I/B/E/S, WRDS linking, and Treasury libraries to their cataloged physical libraries. No raw source observations are included in the review or aggregate outputs. The existing corrections to the forecast pairing, share-factor basis, dated SIC fallback, statement-publication cutoff, and synthetic-book dividend interval were retained.

## Payout repair and sample effect

The predecessor computed DVC/IB for positive earnings and otherwise tried DVC/(0.06 × assets). It then applied a SAS comparison to the ratio before checking whether the ratio was missing. Because SAS sorts numeric missing below zero, missing payout values became observed zero payouts. The predecessor also let missing or zero earnings use the asset fallback even though the article specifies that fallback for negative earnings.

The repaired build first requires observed DVC and observed nonzero earnings. Positive IB selects IB as the denominator. Negative IB selects 0.06 × AT only when AT is observed and positive. A missing dividend numerator, missing or zero earnings, or invalid selected denominator leaves payout missing; clipping happens only after a valid ratio exists. Observed zero DVC remains a supported payout of zero. The EBO, peer, and regression stages use only supported payout values.

For 1979–1995, the matched June candidate panel has 21,742 rows: DVC is missing in 99, IB is missing in 83, one row has zero IB, and 2,305 have negative IB. All 2,305 negative-earnings observations have positive assets for the fallback denominator. These counts overlap where both inputs are missing. Among the 20,074 candidates otherwise ready for EBO construction, the prior formulation admitted all 20,074 and the source-supported payout rule admits 20,018. Of the 56 no longer eligible, 51 missing ratios had been clipped to zero and five other prior ratios were formed through the asset fallback with missing or zero earnings. The broader candidate panel retains 4,761 supported observations with zero DVC as valid zero payout.

This change reduces unique positive EBO roots from 20,036 to 19,980 over 1979–1995. In the 1979–1995 lagged-industry peer window, usable peer observations fall from 19,182 to 19,131, while all 805 industry-year groups remain covered. The fitted complete-case sample falls from 13,788 to 13,771 firm-years. This difference reflects downstream root and regressor completeness as well as the 56 earlier payout exclusions. Missing payout is not carried into book growth, the current EBO root population, or the lagged-industry prior.

The corrected run preserves the previously repaired four-quarter synthetic dividend interval, dated SIC history, currency checks, and strict prior-day publication-date rule. The 1983–1995 synthetic-book counts remain 684 announcement-window requests, 675 with a coherent date-valid actual, 614 with four public quarterly dividends, 561 supported updates, 558 unique roots, and 353 baseline observations. AJEXQ normalization changes 43 baseline dividend sums. The earlier public quarterly book overlap inside the paper’s synthetic-book window remains an interpretation limitation.

## Results and published comparison

The corrected native Stata fit has 13,771 observations in 17 annual cross-sections. Its annual N ranges from 602 to 923, including 847 in 1986 and 923 in 1995. Table 7’s note reports 1,018 firms in 1986 and 1,333 in 1995. The reconstructed sample is materially smaller. Native estimation N equals the constructed complete-case N.

The main-column estimates below are from the full Model 3 stored estimate in the Fama–MacBeth estimation cell. Standard errors and t statistics are from the native Stata output; the four table exports show coefficients to three decimals and two-sided p-values in parentheses. Table 7 reports Newey–West t statistics and does not state a bandwidth; four lags are used here.

| Regressor | Previous b (SE); t | Repaired b (SE); t | Published b; t |
| --- | ---: | ---: | ---: |
| Beta | 0.467879 (0.125163); 3.74 | 0.468883 (0.125188); 3.75 | 0.19; 1.11 |
| Log D/M | 0.234047 (0.022847); 10.24 | 0.233899 (0.022776); 10.27 | -0.02; -0.30 |
| Log size | -0.068730 (0.060500); -1.14 | -0.068168 (0.060379); -1.13 | 0.08; 1.29 |
| Log dispersion | -0.227814 (0.044204); -5.15 | -0.227688 (0.043908); -5.19 | -0.75; -7.51 |
| Long-term growth | 3.492999 (0.186054); 18.77 | 3.493599 (0.185679); 18.82 | 19.13; 7.22 |
| Log B/M | 2.864545 (0.445962); 6.42 | 2.865325 (0.444769); 6.44 | 5.84; 19.95 |
| Lagged industry premium | 0.390750 (0.111915); 3.49 | 0.390768 (0.111898); 3.49 | 0.27; 5.89 |
| Constant | 1.818803 (0.504913); 3.60 | 1.815434 (0.504164); 3.60 | -0.43; -0.83 |

The payout repair moves the full-model coefficients by at most 0.0034. Every coefficient-specific significance conclusion is unchanged. Mean R-squared changes from 0.63169626 to 0.63168968, and mean annual adjusted R-squared changes from 0.62850939 to 0.62849850. Table 7 reports adjusted R-squared of 0.60, so the reconstructed fit is slightly higher. The printed omnibus F is not interpreted because the installed xtfmb command’s lag covariance is diagonal.

Material published-result differences remain. The paper’s beta estimate is positive but insignificant; the reconstruction’s beta is positive and significant. Its D/M estimate is near zero and insignificant; the reconstruction’s is positive and strongly significant. Size is insignificant in both, with opposite signs. Dispersion is negative in both but the reconstructed magnitude is smaller. Growth and B/M are positive in both, but the reconstructed estimates are smaller. The lagged-industry estimate is positive in both and less precisely estimated in the reconstruction. Similar adjusted R-squared does not establish numerical replication.

The corrected sensitivity exports contain 10,876 firm-years for 1983 onward, 13,767 on common support for CEQQ versus SEQQ book-to-market, and 13,762 on common support for dated versus MSF header SIC. Their mean adjusted R-squared values are 0.602, 0.628, 0.638, 0.628, and 0.612 in the five corresponding columns. The paper’s Table 1 reports average risk-premium mean of 2.7% and median of 2.0%. The corrected final sample’s pooled descriptive mean is 2.696% and median is 2.626%; the Table 1 row averages and this pooled firm-year distribution use different weighting.

## Qualifications

The prepared FF48 map’s vintage is unidentified, so equivalence to the paper’s cited 1997 map is unverified. Current I/B/E/S share counts are unavailable in the prepared summary, so CRSP shares with dated share-factor checks are used. Forecasts identify one matched security while market equity is aggregated at company level, which may differ for firms with multiple common share classes. Vendor vintages and exact company book-equity choices may differ from the original study. The four-lag Newey–West bandwidth is a best-effort assumption. The annual complete-case sample remains below the article’s reported range; these limits constrain attribution of the large coefficient differences.
