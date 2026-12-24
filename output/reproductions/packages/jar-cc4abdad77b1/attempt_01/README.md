# Johnson and So Table 3 reconstruction

This package reconstructs the fully controlled Table 3 specifications in original columns 2, 4, and 6. `build.sas` prepares a local analysis file; `stata_run.do` imports that SAS file in Stata 18; `stata.ipynb` estimates the regressions and exports aggregate tables. Run each stage from this package directory.

## Local input preparation

The SAS roster input is the exact `JohnsonSo_ATC_CUSIP.txt` member in the assigned JAR deposit archive. From the repository root, set `PACKAGE_DIR` to this package directory, then stage the member before running SAS:

```sh
PACKAGE_DIR="output/reproductions/packages/jar-cc4abdad77b1/attempt_01"
mkdir -p "$PACKAGE_DIR/data"
unzip -p "papers/packages/JAR-Volume 56/Issue 1/12189 - Asymmetric-Trading-Costs-Prior-to-Earnings-Announcements-Implications-for-Price-Discovery-and-Returns/js-datasheet-and-code.zip" JohnsonSo_ATC_CUSIP.txt > "$PACKAGE_DIR/data/author_cusip_roster.txt"
```

The staged file is byte-identical to the deposit member (SHA-256 `54778e6d821f0bca50f5caec97525580d5f5cc3f30f6d06334dd8c24c8882754`; 9,748 lines). Keep the roster and all observation-level data local; do not publish them.

Point `ACCTREPL_SAS_ROOT` to a read-only SAS root containing the assigned Compustat, CRSP/CCM, and I/B/E/S libraries used by `build.sas`. The SAS code reads those libraries and writes `data/reg.sas7bdat`. Then run `stata_run.do` with Stata 18; it imports the SAS dataset and saves `data/reg.dta`. Finally, run the code cells in `stata.ipynb` from this directory. The installed Stata environment must provide `reghdfe` and `esttab`.

## Scope and outputs

The regression estimates use year fixed effects and two-way firm and two-digit SIC clustered standard errors. The SURP outcome is a price-scaled decimal; its percent-scale and alternate-price-denominator estimates are reported as unit and denominator sensitivities. The exported descriptive tables summarize each model's actual estimation sample.

Only source code, this documentation, notebooks without embedded outputs, and reviewed aggregate tables belong in a portable release. Keep staged source data, generated SAS/Stata datasets, working intermediates, and native logs private.
