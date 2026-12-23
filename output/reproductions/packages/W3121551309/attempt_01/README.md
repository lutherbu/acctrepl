# Media and insider trading reconstruction

This private author-deposit reconstruction covers the frozen H1 baseline, Table 4 Model (3), and its Table 1 descriptive comparison. `design.md` records the data, source choices and sample checks; `review.md` compares the estimates and diagnostics with the paper.

## Reproduce

1. Set `ACCTREPL_SAS_ROOT` to the authorized catalog root. Run `build.sas` with SAS batch mode, directing its log, listing, WORK and SASUSER paths to the corresponding `runtime/` files. Source librefs in the program are read-only.
2. Run `stata_run.do` in Stata batch mode, or execute the self-contained cells in `stata.ipynb`. The first cell imports the SAS handoff directly and forms market-to-book as the nonmissing, nonzero reciprocal of the retained book-to-market field.

`tables/table4_model3.*` contains the baseline regression, `tables/table4_model3_descriptives.*` contains complete-case descriptives, `tables/table1_descriptive_comparison.csv` compares the published and reconstructed statistics, and `tables/diagnostic_market_adjustment_common.*` records the common-sample market-return alternative. Raw data and native logs remain in the private work directory.
