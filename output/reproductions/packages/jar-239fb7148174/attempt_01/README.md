# Deposit reconstruction files

`build.sas` constructs the private firm-year analysis file and aggregate screen counts from approved local sources. `sas.ipynb` documents that construction. `stata.ipynb` is the portable analysis source, with the installed package path resolved relative to the promoted reproduction package. `stata_run.do` is the unchanged native staging run file kept privately with its native log.

The regression and trend exports under `tables/` are aggregate results. CSV files are the numerical evidence referenced from `result.json`; Markdown, RTF, and TeX files are equivalent renderings. The three table variants are the strict observed-AQS baseline, the unknown-AQS-retained diagnostic, and the separately labeled footnote 7 screen-off sensitivity.

`data/reg.csv`, `logs/`, the runtime directory, and `tables/sample_counts.csv` are private working materials. They are not proposed publication members. The sample-count figures needed to understand coverage are summarized in `design.md`.

The native construction and analysis ran successfully in isolated local SAS and Stata sessions. The Stata notebook’s only post-run change is the relative `asreg` ado path: replacing its package-relative path with the identical verified staging path yields the same analysis source. No author code was executed.

## Local replay

Replay in a separate, writable working copy. Create the `data/`, `logs/`, and `tables/` directories before running either stage. Set `ACCTREPL_SAS_ROOT` to the licensed local SAS library root, then run `build.sas` from the working-copy root. The SAS stage writes the private handoff `data/reg.csv` and aggregate helper `tables/sample_counts.csv`; keep these files and native logs private. The Stata notebook expects the project `resources/ado` directory at its relative path (`../../../resources/ado`) and uses `asreg` and `estout`; ensure both are installed and resolvable from the working copy's Stata adopath. Do not replay over the reviewed files or replace their tables with newly generated outputs.
