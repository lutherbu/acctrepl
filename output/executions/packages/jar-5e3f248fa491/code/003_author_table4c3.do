clear all
set more off
use "longevity.dta", clear

reg diff_liab relfunding size duration risky agr min util cstrc man whle retl trans inf real prof hldg admin edu hlth arts accom oth d2 d3 d4 d5 d6 d7 d8 d9, r
estimates store OLS3

estout OLS3 using "table4_col3_coefficients.txt", cells(b(star fmt(2))) stats(N r2) style(fixed) starlevels(+ 0.10 * 0.05 ** 0.01) replace
estout OLS3 using "table4_col3_standard_errors.txt", cells(se(par fmt(2))) stats(N r2) style(fixed) replace
