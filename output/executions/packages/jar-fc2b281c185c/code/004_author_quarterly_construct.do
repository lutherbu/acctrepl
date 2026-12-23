/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 165–195
   Setup note: Import the SAS dataset with lower-case variable names and stage a Stata 12 compatible DTA; retain the author quarterly transformations, while replacing the unstable hardcoded group ordinal with the coordinator-reviewed checked duplicate predicate.
*/

version 18
set more off
import sas compa_q.sas7bdat, clear
rename *, lower
save compa_q.dta, replace

use compa_q.dta, clear
gen order_q_dist= num_qtr - num_qtrq
drop if missing( order_q_dist)
gen datadate_qdate=quarterly( datacqtr ,"YQ")
replace datadate_qdate=qofd(datadateq) if missing(datacqtr)
format datadate_qdate %tq
egen gvkey_datadate=group(gvkey datadate)
duplicates tag gvkey_datadate datadate_qdate, gen(tag)
tab tag
count if tag==1
count if tag==2
drop if missing(datacqtr)
drop tag
duplicates tag gvkey_datadate datadate_qdate, gen(tag)
tab tag
drop tag

/* Reviewed replacement for the version-dependent row ordinal at source line 182.
   The checked local-data pattern is one two-row duplicate group, exactly one FYR=12,
   with neither row having both positive sales and positive SG&A. */
bysort gvkey_datadate datadate_qdate: gen byte duplicate_rows=_N
bysort gvkey_datadate datadate_qdate: egen byte fyr12_rows=total(fyr==12)
count if duplicate_rows>1
assert r(N)==2
assert duplicate_rows==2 if duplicate_rows>1
assert fyr12_rows==1 if duplicate_rows>1
assert missing(saleq) | missing(xsgaq) | saleq<=0 | xsgaq<=0 if duplicate_rows>1
count if duplicate_rows>1 & fyr12_rows==1 & fyr==12
assert r(N)==1
drop if duplicate_rows>1 & fyr12_rows==1 & fyr==12
drop duplicate_rows fyr12_rows
isid gvkey_datadate datadate_qdate
xtset gvkey_datadate datadate_qdate ,quarterly
gen ch_lg_xsgaq=ln(xsgaq)-ln(l.xsgaq)
gen ch_lg_cogsq=ln(cogsq)-ln(l.cogsq)
gen ch_lg_oc=ln(saleq-oiadpq)-ln(l.saleq-l.oiadpq)
gen ch_lg_cost=ln(cogsq+xsgaq)-ln(l.cogsq+l.xsgaq)
gen ch_lg_saleq=ln(saleq)-ln(l.saleq)
gen dec=1 if saleq-l.saleq<0
replace dec=0 if saleq-l.saleq>=0
gen dec_ch_lg_saleq=dec*ch_lg_saleq
gen dec1=1 if saleq-l.saleq<0
replace dec1=0 if saleq-l.saleq>0
saveold compa_q1.dta, replace version(12)
