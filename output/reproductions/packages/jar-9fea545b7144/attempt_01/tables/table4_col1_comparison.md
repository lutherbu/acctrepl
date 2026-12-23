# Table 4, column 1 comparison

| Model | Auditor FE | Year FE | RESIGN definition | e(sample) N | DEF_IC b | z | p (two-sided) | DEF_NOT_IC b | z | p (two-sided) | Pseudo-R² |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Published Table 4, col. 1 | all auditor | year | paper: announcement during fiscal year t | 13933 | 3.180 | 5.700 | not printed | 0.240 | 0.420 | not printed | 0.177 |
| table4_all_auditors | all auditor keys | signature year | paper: FILE_DATE after prior FYE anniversary through current FYE | 12068 | 4.653 | 4.570 | <0.001 | -0.083 | -0.080 | 0.940 | 0.1940 |
| diagnostic_all_auditors_appendix_resign | all auditor keys | signature year | Internet Appendix: FILE_DATE during 365 days before signature | 12068 | 4.596 | 4.500 | <0.001 | -0.105 | -0.100 | 0.924 | 0.1926 |
| diagnostic_all_auditors_source_resign | all auditor keys | signature year | screened source: DISMISS_DATE during 365 days before signature | 12068 | 4.611 | 4.510 | <0.001 | -0.090 | -0.080 | 0.935 | 0.1946 |
| diagnostic_source_grouped_paper_resign | screened ranks 1–7 and 9 | signature year | paper: FILE_DATE after prior FYE anniversary through current FYE | 12465 | 2.771 | 4.460 | <0.001 | 1.128 | 1.680 | 0.093 | 0.1861 |
| diagnostic_source_grouped_source_resign | screened ranks 1–7 and 9 | signature year | screened source: DISMISS_DATE during 365 days before signature | 12465 | 2.743 | 4.400 | <0.001 | 1.121 | 1.680 | 0.094 | 0.1857 |

The published row is transcribed from the original printed Table 4, column 1 (p. 610): z-statistics are printed, standard errors are clustered by CIK, and tests are two-tailed. Executed rows use Stata’s two-sided CIK-clustered p-values and the actual `e(sample)` after perfect-prediction removals. The primary model uses all auditor-key and signature-year fixed effects. The source-grouped and alternate RESIGN rows are labeled diagnostics.
