# Table 4, column 1 comparison

| Model | Auditor FE | Year FE | RESIGN definition | e(sample) N | DEF_IC b | z | p (two-sided) | DEF_NOT_IC b | z | p (two-sided) | Pseudo-R² |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Published Table 4, col. 1 | all auditor | year | paper: announcement during fiscal year t | 13933 | 3.180 | 5.700 | not printed | 0.240 | 0.420 | not printed | 0.177 |
| table4_all_auditors | all auditor keys | signature year | paper: FILE_DATE after prior FYE anniversary through current FYE | 11986 | 3.445 | 3.710 | <0.001 | 0.780 | 0.740 | 0.462 | 0.1914 |
| diagnostic_all_auditors_appendix_resign | all auditor keys | signature year | Internet Appendix: FILE_DATE during 365 days before signature | 11986 | 3.384 | 3.620 | <0.001 | 0.797 | 0.750 | 0.451 | 0.1903 |
| diagnostic_all_auditors_source_resign | all auditor keys | signature year | screened source: DISMISS_DATE during 365 days before signature | 11986 | 3.391 | 3.620 | <0.001 | 0.797 | 0.750 | 0.452 | 0.1923 |
| diagnostic_source_grouped_paper_resign | screened ranks 1–7 and 9 | signature year | paper: FILE_DATE after prior FYE anniversary through current FYE | 12422 | 3.113 | 5.040 | <0.001 | 1.219 | 1.940 | 0.052 | 0.1921 |
| diagnostic_source_grouped_source_resign | screened ranks 1–7 and 9 | signature year | screened source: DISMISS_DATE during 365 days before signature | 12422 | 3.076 | 4.950 | <0.001 | 1.216 | 1.950 | 0.052 | 0.1919 |

The published row is transcribed from the original printed Table 4, column 1 (p. 610): z-statistics are printed, standard errors are clustered by CIK, and tests are two-tailed. Executed rows use Stata’s two-sided CIK-clustered p-values and the actual `e(sample)` after perfect-prediction removals. The primary model uses all auditor-key and signature-year fixed effects. The source-grouped and alternate RESIGN rows are labeled diagnostics.
