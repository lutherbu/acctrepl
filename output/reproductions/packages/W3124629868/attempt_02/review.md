# Independent review — Banker et al., Table 5 Model A

## Review scope and sources

I reviewed the assigned work item and frozen preparation, the source construction in `build.sas`, all narrative cells and code cells in `stata.ipynb`, the final SAS listing and log, the runner handoff and Stata logs, and the aggregate tables. I checked the original PDF at physical pp. 6, 8, 10, 11, 13, and 14. The primary target is equation (3), Table 5 column (a), FY 1990–2008. The source reports 128,333 firm-years for 15,833 firms, γ1=0.019 (t=1.65), γ2=−0.044 (t=−8.43), and adjusted R²=0.7925.

## Verified construction and repair

- **Country and OECD support:** The SAS run checked 361 GDP-growth observations (19 countries × 1990–2008), 399 positive deflators (19 × 1988–2008), and 19 unique country-name matches. Runtime extraction read the assigned OECD Employment Outlook 2004 Table 2.A2.4 page (physical p. 115 / printed p. 117), checked the table title, and retained 19 complete country matches from the 29 numeric candidate lines. All 19 printed overall EPL Version 1 values agree with Table 4. The average of the displayed one-decimal regular and temporary values is retained only as the rounded-component sensitivity; Version 2 is not used.
- **Verified repair:** The inherited Global listing rule treated every nonmissing `EXCHG` as an exchange. The Compustat Xpressfeed 2011 guide, p. 93, identifies codes 0 (subsidiary), 1 (non-trading security), and 4 (pre-amendment, pre-SFAS 94, or pro forma) as non-trading record types. I excluded those codes from the Global listing proxy. This is the only code repair. The rebuilt 19-country primary sample remained 131,904 rows and the main and sensitivity CSV exports are byte-identical to the predecessor outputs, so none of those codes had qualified in the inherited final sample.
- **Run provenance:** Because the reviewed build and sample declaration changed, the runner's reuse conditions did not hold. I rebuilt and reran the registered SAS and Stata stages; all stages finished successfully. I did not use the predecessor dataset for the final exports.
- **Currencies and periods:** The construction maps FIC to the 19-country roster, requires same-FIC consecutive FYEAR histories, and assigns WDI to FYEAR, with DATADATE calendar year separately tested. It retains domestic currencies and EUR or the country-specific pre-euro code; legacy euro values are converted by the statutory units-per-euro factor before taking changes. EUR is not converted a second time. The no-code-transition estimate is a labelled sensitivity. Deflating both SALE and XOPR by the country/FYEAR deflator gives `AINT=ln(AT/SALE)` unchanged; the SAS identity check’s largest absolute difference was 4.44×10⁻¹⁶.
- **Screen order:** The code carries 1988–1989 history into 1990 outcomes; checks positive SALE/XOPR in t, t−1, and t−2, the 0.5–2 XOPR/SALE range in all three years, positive current AT, current nonfinancial SICH for the registered baseline, a public-listing proxy, pooled 1st/99th percentile trimming of DlnXOPR, DlnSALE, and AINT, and the symmetric current and prior sales-change limits. The complete-history and unknown-SICH treatments recompute their own percentile cutpoints. The baseline has unique GVKEY/FYEAR rows, 1990–2008 coverage, and all 19 countries. Conflicting repeated Global GVKEY/FYEAR groups are excluded rather than resolved arbitrarily.
- **Equation and centering:** The Stata cell centers EPL, GDPGROWTH, and AINT in the current-SICH estimation sample, leaving DlnSALE and the indicators uncentered. It estimates an intercept and exactly the eleven slope products in equation (3). DEC is based on the current real sales change, DEC(t−1) on the prior real sales change, and the lagged indicator appears only in its specified DEC(t−1)×DEC(t)×DlnSALE product. There is no standalone DEC or lagged DEC main effect.
- **Inference:** `reghdfe` runs pooled OLS with `noabsorb` and two-way clustering by country and FYEAR. The output confirms 19 clusters in each dimension. The command reports a non-positive-semidefinite covariance warning and applies its Cameron–Gelbach–Miller adjustment; coefficient standard errors and t-statistics are available, but the omnibus F statistic is not. This warning limits joint inference and does not mean the fitted equation failed.

## Quantitative comparison

Table 4 country counts sum to 128,333. The primary reconstructed sample sums to 131,904 (+3,571, or 2.8%). The discrepancy is concentrated in the composition: the U.S. has 15,248 more rows, while every other country has fewer rows, totaling 11,677 fewer outside the U.S.

| Country | Paper N | Reconstructed N | Difference |
|---|---:|---:|---:|
| Australia | 3,798 | 3,220 | −578 |
| Austria | 755 | 678 | −77 |
| Belgium | 894 | 843 | −51 |
| Canada | 4,651 | 2,931 | −1,720 |
| Denmark | 1,254 | 1,086 | −168 |
| Finland | 1,192 | 1,086 | −106 |
| France | 5,941 | 5,346 | −595 |
| Germany | 5,613 | 5,069 | −544 |
| Ireland | 478 | 420 | −58 |
| Italy | 1,743 | 1,556 | −187 |
| Japan | 37,094 | 31,846 | −5,248 |
| Netherlands | 1,516 | 1,463 | −53 |
| Norway | 960 | 816 | −144 |
| Portugal | 414 | 376 | −38 |
| Spain | 1,187 | 1,119 | −68 |
| Sweden | 2,096 | 1,861 | −235 |
| Switzerland | 1,898 | 1,711 | −187 |
| United Kingdom | 12,286 | 10,666 | −1,620 |
| United States | 44,563 | 59,811 | +15,248 |
| **Total** | **128,333** | **131,904** | **+3,571** |

Across the 19 country aggregates, maximum absolute gaps from the displayed Table 4 means are 0.0060 for DlnXOPR and 0.0067 for DlnSALE. The maximum gap for mean GDP growth is 0.389 percentage points. These are descriptive discrepancies, not evidence of a specific source-vintage cause. The registered estimate is not the target sample merely because its N is close: the U.S. excess and non-U.S. shortfalls offset.

| Result | Published | Reconstructed | Difference |
|---|---:|---:|---:|
| N | 128,333 | 131,904 | +3,571 |
| Adjusted R² | 0.7925 | 0.7712 | −0.0213 |
| γ1: EPL × DlnSALE | 0.019, t=1.65 | 0.0240437, t=1.744 (p=0.098) | +0.0050437; t +0.094 |
| γ2: EPL × DEC × DlnSALE | −0.044, t=−8.43 | −0.003460, t=−0.258 (p=0.799) | +0.040540; t +8.172 |

The template exports coefficients to three decimals and p-values in parentheses; the native log supplies the more precise coefficients and t-statistics above. The γ2 coefficient itself is materially different, so the discrepancy is not only an inference or star convention issue. This is a successful execution with a material failure to reproduce the published γ2 estimate and t-statistic. No specification or screen was selected to improve agreement.

The main sensitivity export also records the following sample sizes: complete three-year SICH 126,973; unknown SICH allowed 144,865; stricter listing 128,965; U.S. CRSP major exchange 126,714; major-exchange common shares 126,140; CRSP nonfinancial SIC 125,387; no currency-code transitions 129,423; rounded EPL components 131,904; and calendar-year alignment 129,023. Even the available U.S. listing sensitivities retain 54,621 major-exchange, 54,047 common major-exchange, and 53,294 common major-exchange rows with observed nonfinancial CRSP SIC, each above the paper’s U.S. count of 44,563. These alternatives do not establish the original listing rule or resolve the overall count difference.

## Remaining limitations and acceptance status

The current World Bank vintage, fiscal/calendar mapping, Compustat listing proxy, incomplete dated SICH, and unspecified percentile interpolation remain unresolved choices. The U.S.-only CCM/CRSP sensitivities do not define the other countries’ sample. The larger U.S. count and shorter counts for all other countries remain unexplained; I do not attribute the γ2 discrepancy to a particular sample difference. The non-positive-semidefinite two-way covariance adjustment also means the omnibus F statistic is unavailable, although the reported individual coefficient inference is present.

All three Stata cells completed with return code 0 after the verified build. The four regression exports, four descriptive exports, and four sensitivity exports were regenerated. The main and sensitivity CSVs match the predecessor at their exported precision. No assigned fit is blocked. The attempt is ready for local acceptance with the discrepancies and limitations above.

The main, descriptive, and sensitivity LaTeX exports compiled together in a three-page test with shell escape disabled and no TeX errors.
