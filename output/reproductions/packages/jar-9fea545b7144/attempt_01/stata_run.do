version 18
clear all
set more off
capture confirm file "private/data/reg.sas7bdat"
if _rc {
    cd "../.."
}
capture confirm file "private/data/reg.sas7bdat"
if _rc {
    display as error "Run from the deposit folder or its private/native directory after the SAS build."
    exit 601
}
capture which esttab
if _rc {
    display as error "esttab is required and is not installed in the available Stata ado paths."
    exit 199
}
import sas using "private/data/reg.sas7bdat", clear

/* Five estimates: paper definition primary; appendix and screened source-code variants are diagnostics. */
est clear
logit icop post_ic_pct post_nonic_pct icop_lag misstate resign_paper lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign i.auditor_key i.sigyear if complete==1, vce(cluster ciknum)
est store m_all_paper
count if e(sample)
display as text "PRIMARY all-auditor/paper-RESIGN e(sample) N = " as result r(N)
gen byte es_all_paper=e(sample)
count if complete==1 & es_all_paper==0
display as text "Primary complete candidates excluded by logit (including perfect prediction) = " as result r(N)
egen long obs_per_auditor=total(es_all_paper), by(auditor_key)
egen byte auditor_tag=tag(auditor_key) if es_all_paper
count if auditor_tag==1
display as text "Auditors represented in primary e(sample) = " as result r(N)
count if auditor_tag==1 & obs_per_auditor==1
display as text "Auditors with one observation in primary e(sample) = " as result r(N)
count if auditor_tag==1 & obs_per_auditor<5
display as text "Auditors with fewer than five observations in primary e(sample) = " as result r(N)
count if es_all_paper==1 & obs_per_auditor==1
display as text "Primary e(sample) observations belonging to singleton auditors = " as result r(N)
count if es_all_paper==1 & aud_rank==9
display as text "Primary e(sample) observations in source auditor rank 9 = " as result r(N)

logit icop post_ic_pct post_nonic_pct icop_lag misstate resign_appendix lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign i.auditor_key i.sigyear if complete==1, vce(cluster ciknum)
est store m_all_appendix
gen byte es_all_appendix=e(sample)
count if e(sample)
display as text "All-auditor/Appendix-RESIGN e(sample) N = " as result r(N)
count if complete==1 & es_all_appendix==0
display as text "Appendix-RESIGN candidates excluded by logit = " as result r(N)

logit icop post_ic_pct post_nonic_pct icop_lag misstate recent_resign lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign i.auditor_key i.sigyear if complete==1, vce(cluster ciknum)
est store m_all_recent
gen byte es_all_recent=e(sample)
count if e(sample)
display as text "All-auditor/source-code-RESIGN e(sample) N = " as result r(N)
count if complete==1 & es_all_recent==0
display as text "All-auditor/source-code-RESIGN candidates excluded by logit = " as result r(N)

logit icop post_ic_pct post_nonic_pct icop_lag misstate resign_paper lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign aud_1 aud_2 aud_3 aud_4 aud_5 aud_6 aud_7 aud_9 i.sigyear if complete==1, vce(cluster ciknum)
est store m_group_paper
gen byte es_group_paper=e(sample)
count if e(sample)
display as text "Source-grouped/paper-RESIGN e(sample) N = " as result r(N)
count if complete==1 & es_group_paper==0
display as text "Source-grouped/paper-RESIGN candidates excluded by logit = " as result r(N)

logit icop post_ic_pct post_nonic_pct icop_lag misstate recent_resign lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign aud_1 aud_2 aud_3 aud_4 aud_5 aud_6 aud_7 aud_9 i.sigyear if complete==1, vce(cluster ciknum)
est store m_group_recent
gen byte es_group_recent=e(sample)
count if e(sample)
display as text "Source-grouped/source-code-RESIGN e(sample) N = " as result r(N)
count if complete==1 & es_group_recent==0
display as text "Source-grouped/source-code-RESIGN candidates excluded by logit = " as result r(N)

esttab m_all_paper m_all_appendix m_all_recent m_group_paper m_group_recent using "tables/table4_col1_reconstruction.md", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 scalars(r2_p) replace label keep(post_ic_pct post_nonic_pct icop_lag misstate resign_paper resign_appendix recent_resign lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign) mtitles("All auditor FE; paper FYE RESIGN" "All auditor FE; Appendix signature RESIGN" "All auditor FE; source-code RESIGN" "Source grouped FE; paper FYE RESIGN" "Source grouped FE; source-code RESIGN") addnotes("CIK-clustered robust inference; two-sided p-values in parentheses; * p<0.10, ** p<0.05, *** p<0.01. Primary RESIGN uses announcement/file date within the fiscal year ending at FYE; Appendix diagnostic uses announcement/file date in 365 days before signature; source-code variant uses dismissal date in that signature window. Primary specification uses all auditor and signature-year fixed effects; source-grouped columns use the screened aud_1-aud_7 and aud_9 grouping as a diagnostic.")
esttab m_all_paper m_all_appendix m_all_recent m_group_paper m_group_recent using "tables/table4_col1_reconstruction.rtf", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 scalars(r2_p) replace label keep(post_ic_pct post_nonic_pct icop_lag misstate resign_paper resign_appendix recent_resign lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign) mtitles("All auditor FE; paper FYE RESIGN" "All auditor FE; Appendix signature RESIGN" "All auditor FE; source-code RESIGN" "Source grouped FE; paper FYE RESIGN" "Source grouped FE; source-code RESIGN") addnotes("CIK-clustered robust inference; two-sided p-values in parentheses; * p<0.10, ** p<0.05, *** p<0.01. Primary RESIGN uses announcement/file date within the fiscal year ending at FYE; Appendix diagnostic uses announcement/file date in 365 days before signature; source-code variant uses dismissal date in that signature window. Primary specification uses all auditor and signature-year fixed effects; source-grouped columns use the screened aud_1-aud_7 and aud_9 grouping as a diagnostic.")
esttab m_all_paper m_all_appendix m_all_recent m_group_paper m_group_recent using "tables/table4_col1_reconstruction.csv", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 scalars(r2_p) replace label keep(post_ic_pct post_nonic_pct icop_lag misstate resign_paper resign_appendix recent_resign lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign) mtitles("All auditor FE; paper FYE RESIGN" "All auditor FE; Appendix signature RESIGN" "All auditor FE; source-code RESIGN" "Source grouped FE; paper FYE RESIGN" "Source grouped FE; source-code RESIGN") addnotes("CIK-clustered robust inference; two-sided p-values in parentheses; * p<0.10, ** p<0.05, *** p<0.01. Primary RESIGN uses announcement/file date within the fiscal year ending at FYE; Appendix diagnostic uses announcement/file date in 365 days before signature; source-code variant uses dismissal date in that signature window. Primary specification uses all auditor and signature-year fixed effects; source-grouped columns use the screened aud_1-aud_7 and aud_9 grouping as a diagnostic.")
esttab m_all_paper m_all_appendix m_all_recent m_group_paper m_group_recent using "tables/table4_col1_reconstruction.tex", cells(b(star fmt(3)) p(par)) starlevels(* 0.1 ** 0.05 *** 0.01) r2 ar2 scalars(r2_p) replace label keep(post_ic_pct post_nonic_pct icop_lag misstate resign_paper resign_appendix recent_resign lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign) mtitles("All auditor FE; paper FYE RESIGN" "All auditor FE; Appendix signature RESIGN" "All auditor FE; source-code RESIGN" "Source grouped FE; paper FYE RESIGN" "Source grouped FE; source-code RESIGN") addnotes("CIK-clustered robust inference; two-sided p-values in parentheses; * p<0.10, ** p<0.05, *** p<0.01. Primary RESIGN uses announcement/file date within the fiscal year ending at FYE; Appendix diagnostic uses announcement/file date in 365 days before signature; source-code variant uses dismissal date in that signature window. Primary specification uses all auditor and signature-year fixed effects; source-grouped columns use the screened aud_1-aud_7 and aud_9 grouping as a diagnostic.")
est clear

/* Descriptive statistics refer to the actual primary model e(sample). */
clear all
version 18
set more off
capture which esttab
if _rc {
    display as error "esttab is required and is not installed in the available Stata ado paths."
    exit 199
}
capture confirm file "private/data/reg.sas7bdat"
if _rc {
    cd "../.."
}
capture confirm file "private/data/reg.sas7bdat"
if _rc {
    display as error "Run from the deposit folder or its private/native directory after the SAS build."
    exit 601
}
import sas using "private/data/reg.sas7bdat", clear
logit icop post_ic_pct post_nonic_pct icop_lag misstate resign_paper lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign i.auditor_key i.sigyear if complete==1, vce(cluster ciknum)
gen byte analysis_sample=e(sample)
est clear
estpost tabstat icop post_ic_pct post_nonic_pct icop_lag misstate resign_paper lnmktval lnaf lnnas loss wbusseg wsalesg wxtfin acq restruct inventory foreign if analysis_sample==1, stat(N mean sd p25 p50 p75) c(s)
esttab using "tables/table4_col1_descriptive.md", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/table4_col1_descriptive.rtf", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/table4_col1_descriptive.csv", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
esttab using "tables/table4_col1_descriptive.tex", replace cells("count(fmt(%9.0f)) mean(fmt(%9.3f)) sd(fmt(%9.3f)) p25(fmt(%9.3f)) p50(fmt(%9.3f)) p75(fmt(%9.3f))") label
est clear
