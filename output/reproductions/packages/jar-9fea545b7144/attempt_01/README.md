# Independent Table 4 reconstruction

This deposit reconstructs only the uncovered all-auditors baseline in Table 4, column 1. The native analysis uses the archived `ICFR.csv` member and the approved local SAS sources. Observation-level inputs, derived data, crosswalks and native logs remain under `private/`.

## Stage private inputs

Place the approved `ICFR.csv` at `private/ICFR.csv`. Create `private/ICFR_auditor_alias.csv` from the two-key alias crosswalk in the screened Table 4 source slice, lines 102–170: retain the 69 numeric old-key/new-key pairs and use the header `old_key,new_key`. Keep the mapping private. The SAS build reads it by relative path and aborts unless it has 69 rows, 69 distinct old keys and no missing keys. The local checksum is recorded in `private/ICFR_auditor_alias.sha256`.

The `ICFR.csv` member is 83,226 bytes; its SHA-256 is `81e429d9a4ec6d08e85da3a595e8adb1136b156d046921976a1446c3be6c9995`. Its dates are day/month/year, and the SAS build stops if one of them cannot be read. Do not place raw records or the alias values in public tables or notebooks.

## Run SAS

From this folder, set `ACCTREPL_SAS_ROOT` to the approved local SAS catalog root and `JAR_ICFR_CSV` to `private/ICFR.csv`. Create `private/data`, `private/native/build_work`, `private/native/build_user`, and `private/logs`, then run `build.sas` with the local SAS executable and these options:

```text
-nodms -work private/native/build_work -sasuser private/native/build_user
-autoexec <approved-autoexec> -sysin build.sas
-log private/logs/build.log -print private/logs/build.lst
```

The program writes the observation-level analysis dataset to `private/data/reg.sas7bdat`. It writes only aggregate sample counts to `tables/sample_attrition.csv`.

## Run Stata

After SAS completes, copy `stata_run.do` to `private/native/stata_run.do`, then run from `private/native`:

```text
stata -b do stata_run.do
```

The relative-path fallback moves analysis to the deposit folder. Stata imports the private SAS dataset, fits the all-auditor primary model and the three labeled diagnostics, then exports regression and descriptive tables under `tables/`. The batch log stays under `private/native/`. The descriptive table uses the primary model’s actual `e(sample)`.

`stata.ipynb` contains the same direct model and descriptive-statistics code in two self-contained cells. Run the SAS cell in `sas.ipynb` first. No custom Stata program, Mata code or package installation is used.

## Comparison target

The paper’s printed Table 4, column 1 (p. 610) reports DEF_IC = 3.18 (z = 5.70), DEF_NOT_IC = 0.24 (z = 0.42), N = 13,933 and pseudo-R² = 17.7%. `tables/table4_col1_comparison.md` preserves that target separately from the independently executed estimates and the author-grouping and RESIGN diagnostics. `design.md` records the design choices, observed attrition, fixed effects, separation and limits.
