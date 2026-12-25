# Independent review of the original-period Table 2

## Sources and construction

The assigned scope is the seven whole-document regressions in Table 2: LnWords, LnRedundantWords, LnBoilerWords, LnStickyWords, Specificity, Hard_Info_Mix, and Fog. The construction follows the paper’s FY1996–2013 window, excludes amended and small-business filings and Form 10-K405, applies the June 1, 1996 filing-date cutoff and 3,000-word minimum, and screens the basic Compustat fields and nonnegative market-to-book requirement described in the Appendix (pp. 43–45). LDA and section-level analyses are outside this assignment.

The selected text rows are linked to annual Compustat by the filing’s period-of-report date, with the filing date used for the CIK-to-GVKEY and market-link intervals. The native run read 144,386 locally available indexed headers from the 75-quarter official filing frame; 113,976 had a date-valid CIK/GVKEY link, 74,180 matched an exact Compustat report date, 73,595 remained after firm-period ambiguity resolution, and 66,954 had a valid date-matched CRSP exchange record. Selection produced 66,523 GVKEY/fiscal-year rows including 275 FY1995 text predecessors. The study-year portion contained 66,248 candidates; 66,182 met the cleaned-word threshold and had verified text metrics. The final sample has 10,548 firms. The run reported no selected firm-period with multiple active market links.

This is a usable local text reconstruction, not an exact replay from original full SEC submission bytes. The measurement input is the current Loughran–McDonald Stage One cleaned-text alternative. Accession, form, and size checks against a bounded set of raw filings support the selected source mapping and similar post-cleaning word counts in that diagnostic set, but they do not establish corpus-wide byte or content equivalence to the paper’s earlier Perl inputs. The paper reports 10,452 firms and 75,991 firm-years; those N targets were not imposed. The local final population is 66,182, which is 9,809 below the 75,991 target for outcomes with complete positive measurements. The positive-log redundancy fit is 9,828 below that target because it excludes 19 zero-count rows. Boilerplate is 9,356 below its 75,538 target, and sticky is 17,377 below its 69,526 target. The available evidence does not attribute the full gap to a data vintage or a single construction screen.

The input definitions and joins are internally consistent with the paper. Funda controls use same-report-date accounting data; market-to-book is dimensionless and uses shares times the absolute Compustat year-end price divided by book equity. The negative Compustat price sign marks a bid/ask average and is not interpreted as negative market value. The amount currency is `CURCD`: 47 Canadian-dollar candidates had positive same-date `CURUSCN` conversions and 45 remain in the text sample; the other final observations are USD. Assets are deflated to 1996 dollars using annual means of the assigned monthly CPI-U. Missing intangibles and segment counts are zero as the Appendix specifies. Segment counts use distinct SIDs at the matching report date; foreign segments use GEOSEG with GEOTP=3. BusSeg and ForSeg means before winsorization are 1.887 and 1.104, versus 1.95 and 1.14 in Table 1.

The paper’s appendix says BigN covers five auditors but names four. The baseline uses those four named Compustat auditor codes; adding Deloitte is the five-firm sensitivity. Their observed means are 0.586 and 0.721, respectively, versus the Table 1 mean of 0.77. Adding Coopers & Lybrand as another diagnostic yields 0.734, but it is not substituted for the named-firm baseline. The appendix’s Loss description says both sides of zero equal one; the fitted indicator is NI<0, the nonconstant interpretation consistent with the reported regression. Age begins at a firm’s earliest Compustat fiscal year across formats, with industrial-standard-only age reported as a sensitivity.

The design retains the distinction between missing debt and zero debt. The sample contains 96 missing DLC values and 219 missing DLTT values; two observations miss both, leaving 313 rows with at least one missing debt component. The baseline uses zero for each missing component, and the complete-reported-debt models now exclude rows with either component missing. The repair preserves the screening roster and the baseline sample. Positive-log redundancy independently drops 19 zero-count rows. StickyWords is missing when there is no adjacent prior-fiscal-year comparison; those rows are not recoded as zero.

Specificity is contiguous same-class Stanford NER entity spans per 1,000 cleaned words, using the required fresh classifier context for each filing. Tagged-token density is retained as a countercheck. Boilerplate counts a qualifying sentence once and uses four-word phrase incidence across firms within fiscal year at the 75% threshold. StickyWords uses eight-word phrases from the same firm’s adjacent prior fiscal year. RedundantWords counts every instance of a repeated sentence in its baseline, with an excess-instance sensitivity. Hard_Info_Mix uses the documented Appendix C number exclusions as a best-effort implementation of the paper’s cited working-paper method; it is not represented as the unpublished original Perl parser. Fog follows the published formula, with the sentence splitter and syllable counter documented as implementation choices.

The Table 2 specifications use OLS, the fiscal-year trend starting at zero in 1996, stated firm controls, two-digit Compustat SIC fixed effects, fiscal-year 1st/99th percentile winsorization of continuous variables including each outcome, and GVKEY-clustered standard errors (Table 2 note, p. 58). Each continuous variable is winsorized inside that model’s actual estimation population. Missing SIC is represented as its own fixed-effect category. No fit or sample was changed to improve numerical agreement.

## Table 2 estimates

The published estimates and t-statistics below are rounded to three decimals as printed in Table 2 (pp. 57–58). The reproduced estimates and standard errors are from the native Stata logs at greater precision; the reproduced p-values are two-sided. Every focal trend estimate is finite and has p<0.001.

| Outcome | Published trend β (t) | Reproduced trend β (SE; t) | N reproduced / published | R² reproduced / published |
| --- | ---: | ---: | ---: | ---: |
| LnWords | 0.038 (64.000) | 0.0345 (0.000613; 56.27) | 66,182 / 75,991 | 0.3748 / 0.367 |
| LnRedundantWords | 0.091 (70.997) | 0.0845 (0.001255; 67.38) | 66,163 / 75,991 | 0.3176 / 0.297 |
| LnBoilerWords | 0.060 (92.101) | 0.0792 (0.000671; 118.02) | 66,182 / 75,538 | 0.4890 / 0.374 |
| LnStickyWords | 0.070 (129.175) | 0.0646 (0.000633; 102.00) | 52,149 / 69,526 | 0.5934 / 0.613 |
| Specificity | −0.738 (−49.150) | −0.5856 (0.010832; −54.06) | 66,182 / 75,991 | 0.1866 / 0.143 |
| Hard_Info_Mix | −0.320 (−54.286) | −0.8501 (0.009985; −85.14) | 66,182 / 75,991 | 0.3274 / 0.186 |
| Fog | 0.022 (15.629) | 0.0525 (0.001553; 33.82) | 66,182 / 75,991 | 0.1227 / 0.110 |

The signs match the paper: annual reports become longer, more redundant and generic, and stickier; Specificity and hard-information density decline; Fog increases. For log outcomes the trend is in log points per fiscal year: for example, LnWords’ 0.0345 is about 3.5% annual growth. Specificity and Hard_Info_Mix are counts per 1,000 words per year, and Fog is Fog points per year. The reproduced slopes and fit statistics are not all close to the published values. The larger differences are the boilerplate, Hard_Info_Mix, and Fog slopes and the R-squared values for boilerplate and Hard_Info_Mix. These differences are retained and qualified rather than tuned.

The complete-debt sensitivity has the following actual estimation counts and trend results. The sample loss is outcome-specific because missing-debt rows can already lack the outcome.

| Outcome | Baseline N | Complete-debt N | N lost | Baseline trend β | Complete-debt trend β |
| --- | ---: | ---: | ---: | ---: | ---: |
| LnWords | 66,182 | 65,869 | 313 | 0.0344955 | 0.0344587 |
| LnRedundantWords | 66,163 | 65,850 | 313 | 0.0845337 | 0.0844775 |
| LnBoilerWords | 66,182 | 65,869 | 313 | 0.0791687 | 0.0791384 |
| LnStickyWords | 52,149 | 51,904 | 245 | 0.0645984 | 0.0645193 |
| Specificity | 66,182 | 65,869 | 313 | −0.5855903 | −0.5848648 |
| Hard_Info_Mix | 66,182 | 65,869 | 313 | −0.8501169 | −0.8501306 |
| Fog | 66,182 | 65,869 | 313 | 0.0525114 | 0.0522756 |

For StickyWords, 68 of the 313 missing-debt rows were already excluded for lack of an adjacent-year text measure. The redundant-word zero rows are disjoint from the missing-debt rows. The complete-debt trend estimates remain close to the zero-imputed baseline.

The BigN and industrial-age sensitivities do not change the outcome Ns and leave the trend signs and conclusions intact. In the redundancy table, the four trend estimates are 0.0845 for positive-log all instances, 0.0848 for log(1+all instances), 0.0822 for positive-log excess instances, and 0.0824 for log(1+excess instances), all with p<0.001. The Appendix C Hard_Info_Mix trend is −0.8501; on the same sample and controls, the original parser’s sensitivity is −0.8943. The revised measure is the reported baseline.

## Inference and remaining limits

All 34 regressions completed with finite coefficients, individual clustered standard errors, and R-squared. Stata reports a missing omnibus model F for every fit. Baseline nonsticky models have 10,548 GVKEY clusters and 73 SIC2 groups, three represented by a single GVKEY each; the sticky baseline has 8,200 clusters and 70 SIC2 groups, one represented by a single GVKEY. Those one-cluster fixed-effect categories have no within-cluster residual variation for their industry indicators and create degenerate score directions in the clustered covariance. The trend coefficients and their individual cluster-robust standard errors remain estimable. The specified fixed effects and clustering are retained; the missing joint statistic is a limitation, not evidence of a null trend.

Table 1 medians remain different in the reconstructed sample: word count is 42,211.5 versus 37,370 published; all-instance redundant words are 4,875 versus 2,276 (the excess-instance alternative is 2,623); boilerplate words are 11,988 versus 10,882; sticky words are 27,778 versus 22,500; Specificity is 37.02 versus 50.75; revised Hard_Info_Mix is 19.45 versus 17.93; and Fog is 19.81 versus 21.21. These descriptive differences and the unresolved sample gap reinforce the qualifications on the magnitudes. The output tables report actual observations and do not fabricate values for unavailable outcomes or the omnibus F.

The SAS construction and frozen sample declarations are unchanged from the validated handoff. The native SAS stage was not rerun for this formatting repair; the official runner verified and reused the two existing handoff datasets with the same construction signature and output hashes. All nine registered Stata cells then completed successfully. CSV labels and notes remain comma-free, with consistent row widths. All regression tables display N, R-squared, adjusted R-squared, cluster counts, and SIC fixed-effect status. No assigned fit is blocked.


## Export alignment review

The article prints one row for each common control in Table 2 (pp. 57–58). In the implementation, the main and complete-debt winsorized copies have different Stata coefficient names, so identical display labels alone had left duplicate rows. The exports now map the main and complete-debt copies of Trend, LnAssets, Market-to-book, Leverage, Age, Business segments, and Foreign segments to one coefficient name. The same mapping is applied to the seven corresponding descriptive tables so each common outcome and control has one row across the two sample blocks.

The source definitions support the age labels: `age` subtracts the earliest Compustat fiscal year across formats, while `age_ind` subtracts the earliest industrial-standard Compustat fiscal year. The first three model columns and their descriptive blocks use **Age (all formats)**; the fourth model uses **Age (industrial only)**. In the redundancy sensitivity, common controls are aligned across all four specifications while the four outcome labels remain distinct. The two BigN indicators remain separate with their existing labels.

The repair changes only supported `esttab` `rename()` and `coeflabels()` options. Regression calls, sample flags, model order, headings, notes, and the underlying declarations are unchanged. All 72 generated exports were verified; the visible keyed rows and values matched across CSV, Markdown, RTF, and TeX in all 18 table families. The 2,281 nonempty keyed values match the prior exports at their printed precision after normalizing the age labels. The CSV scan found no separator issues, the label audit found no repeated numeric rows, and all 18 TeX fragments compiled. The runner receipts are current for all nine Stata cells and 72 outputs. The five dynamic-source reminders from validation were resolved by checking the native SAS log against the catalogued table locations; the log has no runtime errors or warnings. Thus the numerical estimates, Ns, and scientific qualifications above are preserved.
