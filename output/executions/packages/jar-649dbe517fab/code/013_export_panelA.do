set more off
set type double
global directory "."
estimates use "$directory/Results/Compustat/Estimates/t7_q1.ster"
estimates store t7_q1
estimates use "$directory/Results/Compustat/Estimates/t7_q2.ster"
estimates store t7_q2
estimates use "$directory/Results/Compustat/Estimates/t7_q3.ster"
estimates store t7_q3
estimates use "$directory/Results/Compustat/Estimates/t7_q4.ster"
estimates store t7_q4
estimates use "$directory/Results/Compustat/Estimates/t7_q5.ster"
estimates store t7_q5
esttab t7_q1 t7_q2 t7_q3 t7_q4 t7_q5 using "$directory/Results/Compustat/Tables/Table_7_panelA.rtf", ///
    keep(1.d#c.aret1y) cells(b(star fmt(3)) se(par fmt(3))) ar2 scalars(N_clust) ///
    starlevels(* 0.10 ** 0.05 *** 0.01) nocons replace mtitles("Q1" "Q2" "Q3" "Q4" "Q5")
estimates use "$directory/Results/Compustat/Estimates/t8_q1.ster"
estimates store t8_q1
estimates use "$directory/Results/Compustat/Estimates/t8_q2.ster"
estimates store t8_q2
estimates use "$directory/Results/Compustat/Estimates/t8_q3.ster"
estimates store t8_q3
estimates use "$directory/Results/Compustat/Estimates/t8_q4.ster"
estimates store t8_q4
estimates use "$directory/Results/Compustat/Estimates/t8_q5.ster"
estimates store t8_q5
esttab t8_q1 t8_q2 t8_q3 t8_q4 t8_q5 using "$directory/Results/Compustat/Tables/Table_8_panelA.rtf", ///
    keep(1.d#c.aret1y) cells(b(star fmt(3)) se(par fmt(3))) ar2 scalars(N_clust) ///
    starlevels(* 0.10 ** 0.05 *** 0.01) nocons replace mtitles("Q1" "Q2" "Q3" "Q4" "Q5")
