# Independent review: Equation (1), Table 5

## Source and specification

I checked the original article's Equation (1), sample description, Table 1 note, and rotated Table 5 in the assigned PDF. Equation (1) has EPS/P as the dependent variable, annual stock return as the regressor, DR equal to one for negative return, and an interaction between return and DR. The return interval begins nine months before fiscal close and ends three months after; this corresponds to the 12 monthly returns at t-8 through t+3. The price denominator is the price at the beginning of the fiscal year. A zero return belongs to the nonnegative group.

Table 5 calls the parenthesized statistics t-values and states that annual extreme EPS/P observations are truncated at 1%. The separate Table 1 note describes a 0.5% cut at each tail. The implementation keeps these as distinct, explicitly labeled definitions: the baseline deletes observations above the annual 99th percentile of absolute EPS/P, with ties retained; alternatives use full-year ranks, 0.5% or 1% at each signed tail, and no trim. This is a documented best-effort interpretation of the Table 5 wording, not a claim that deletion is the authors' exact truncation procedure.

## Construction and sample

The SAS build filters annual Compustat to INDL/C/D/STD and fiscal years 1950–1998, selects the latest DATADATE for a GVKEY–FYEAR key, and stops on a tie at the latest date. The 1968–1998 cohort is defined by all 31 annual records; the 1968–1997 cohort is a separate membership sensitivity. Dated CCM links use P/C and LC/LU. A positive Compustat SICH is preferred for industry; otherwise the build uses a unique, date-effective MSENAMES SICCD. Utilities (SIC 4900–4999) and firm-years without a supported industry code are excluded. The article does not name the exact link flags or state whether utility status is applied by firm or year, so these remain explicit assumptions.

In the 1968–1998 cohort, the native construction has 1,198 firms and 48,653 firm-years before link, industry, market, and model-variable screens. Of those firm-years, 35,806 have one dated PERMNO, 12,847 have no eligible link, and none have multiple eligible PERMNOs. Linked industry history is known for 35,281 rows, including 5,026 utilities; 525 linked rows have no unique supported SIC. There are 34,788 rows with all 12 monthly returns and 34,915 with a nonzero opening price. The cohort has 34,232 calculated EPS/P observations. The broad linked, nonutility sample with EPS/P and a full return window is 29,130 rows; the baseline annual magnitude cut leaves 28,884 rows across 928 firms.

The price and earnings construction aligns share bases. The opening price is CRSP PRC for the same PERMNO at month t-12. The price is converted to the fiscal-close share basis using CFACPR at t-12 divided by CFACPR at t, so EPS/P is EPSPX × CFACPR_begin/CFACPR_end / abs(PRC_begin). The absolute price handles CRSP's negative quote-sign convention. The build uses CRSP total RET, compounds only complete 12-month windows, and applies the factor ratio by firm-year. Compustat AJEX is retained as a separate sensitivity using the prior fiscal-year record only when its DATADATE is exactly 12 months earlier and FYEAR is one less. No CRSP and Compustat cumulative factors are multiplied together.

The year-specific factor diagnostic finds 4,919 CRSP factor changes greater than 1%; consecutive Compustat AJEX is available for 4,867. The two ratios agree within 1% in 4,482 rows and disagree in 385. An independent share-basis check on 4,093 rows with the stated positive-share and nontrivial-value conditions gives median absolute EPSPX/IBCOM gaps of 0.001245 using fiscal-close CSHPRI, 0.004152 using ending CSHO, and 0.335846 using opening CSHO. These are diagnostics, not additional sample screens.

## Baseline estimates

The 10 OLS fits use the four Equation (1) terms with conventional standard errors. DR is the bad-news intercept shift; b0 is the good-news return slope; b1 on R × DR is the incremental return slope in bad-news periods. The table exports show coefficients and two-sided p-values in parentheses. The article reports t-values in parentheses, so those statistics are compared separately below.

| Period | Paper N | Paper b1 (t) | Reconstructed N | Reconstructed b1 (t) | Reconstructed p |
| --- | ---: | ---: | ---: | ---: | ---: |
| Overall | 23,612 | 0.133 (15.05) | 28,884 | 0.2075542 (26.43) | <0.001 |
| 1950–1955 | 544 | 0.019 (1.85) | 994 | 0.1179049 (1.94) | 0.053 |
| 1956–1960 | 612 | 0.057 (2.24) | 934 | 0.0587363 (2.54) | 0.011 |
| 1961–1965 | 1,080 | 0.074 (3.65) | 1,576 | 0.0785393 (5.20) | <0.001 |
| 1966–1970 | 1,978 | 0.085 (5.86) | 2,528 | 0.0617851 (7.58) | <0.001 |
| 1971–1975 | 2,930 | 0.199 (6.28) | 3,605 | 0.0298231 (1.81) | 0.070 |
| 1976–1980 | 3,616 | 0.292 (8.90) | 4,078 | 0.2502966 (9.02) | <0.001 |
| 1981–1985 | 3,658 | 0.346 (7.19) | 4,264 | 0.1957687 (9.20) | <0.001 |
| 1986–1990 | 3,705 | 0.449 (12.02) | 4,214 | 0.4472326 (18.38) | <0.001 |
| 1991–1998 | 5,481 | 0.521 (12.87) | 6,691 | 0.2818191 (15.45) | <0.001 |

Every reconstructed b1 is positive. The estimates are close to the paper in 1956–1960, 1961–1965, 1976–1980, and 1986–1990. The reconstructed interaction is much smaller in 1971–1975 and 1991–1998, and the period path is not monotonic: it rises sharply after 1971–1975, peaks in 1986–1990, then declines. Thus the positive bad-news increment is present in every local period, but the exact magnitudes and the paper's monotonic increase are not recovered.

For the overall fit, the reconstructed coefficients are a0=0.083 (p<0.001), a1=0.006 (p=0.008), b0=0.047 (p<0.001), and b1=0.208 (p<0.001), compared with the paper's 0.077, 0.002, 0.048, and 0.133. Reconstructed adjusted R² is 0.101 versus the paper's 7.54%. The nine reconstructed subperiod counts sum exactly to 28,884. The paper's printed subperiod counts sum to 23,604, eight fewer than its overall N of 23,612.

The larger local sample should not be forced to the printed counts. The local input is current-vintage Compustat, and its continuous 1968–1998 cohort has 1,198 firms before screens versus the article's stated 896-firm cohort. The article's 1999 source vintage and the precise cohort/utility rules are not available for an identity-level reconciliation. The prose mean EPS/P of 0.09 on p. 23 is also not tied to the Table 5 estimation sample; the reconstructed mean on the overall estimation sample is 0.078.

## Sensitivities and inference

The 1968–1997 cohort sensitivity has an overall N of 30,727 and b1=0.213 (p<0.001), similar to the main overall estimate. The trimming sensitivity leaves the main result positive across definitions: the cohort absolute 1% baseline has N=28,884 and b1=0.208; full-year absolute 1% has N=29,004 and b1=0.229; 0.5% per tail has N=28,897 and b1=0.250; 1% per tail has N=28,626 and b1=0.199; and no trim has N=29,130 and b1=0.357. Each change is labeled separately in `tables/trimming_sensitivity`.

On the factor-changing paired sample after the baseline trim, the CRSP and AJEX versions both use N=4,846 and estimate b1=0.185 and 0.178. Restricting to ratios that agree within 1% gives N=4,464 and b1=0.141 under either basis. The 385 factor disagreements remain identified in the aggregate diagnostic and are not treated as matches. On the common four-item EPS sample, all four numerators use N=6,560; b1 ranges from 0.277 to 0.301 and is positive with p<0.001 in each model.

The paper's printed coefficient/t-statistic pairs have a conditional internal precision issue under conventional homoskedastic pooled OLS. For the fully interacted two-line regression, the intercept-shift standard error cannot be smaller than the good-news intercept standard error. Even allowing for reported rounding, the maximum possible SE(a1) is 0.003523, 0.003047, and 0.003081 in 1971–1975, 1976–1980, and 1986–1990, respectively, below the corresponding minimum possible SE(a0) values of 0.004529, 0.003284, and 0.003486. A separate 1950–1955 slope-t bound is 47.742, above the maximum full-model bound of 47.440. These checks are conditional on that OLS interpretation and do not establish the authors' exact estimator or reporting procedure. They are not a basis for changing the reconstruction.

## Output checks and replay

The two baseline panels retain all four regression terms, N, R², adjusted R², and the required coefficient/p-value display. The primary and sensitivity fits have no omitted coefficients. All 28 descriptive panels use the corresponding model eligibility conditions; every variable count matches the associated regression N. CSV parsing found consistent field counts across all 35 table basenames. The widest RTF table is 6.158 inches. All 35 TeX tables compiled without A4 width warnings.

I corrected the comma-bearing `esttab title()` strings in `eps_item_sensitivity` and both `table5_cohort97` panels, then reran the registered Stata cells. A manual replay from a private, writable copy of the portable and rebased files used the four local input bindings, a direct SAS build, a manual Stata SAS import, and the seven self-contained notebook cells. The replay folder did not contain the private runner or copied source datasets. All 140 exported files (35 basenames × four formats) were byte-identical to the registered attempt. `validate --with-results` passed the 10 assigned fits; the execution summary is in `runtime/latest.json`, while full native logs remain private.
