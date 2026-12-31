/* Reviewed working copy derived from screened author source.
   Original: Codes for JAR.do
   SHA-256: 5f7770f48f60d5afcd89aef4682d2b000fbf1ad508112aa13560727134a95a30
   Source lines: Codes for JAR.do lines 8–135
   Setup note: Import the SAS-prepared annual file with lower-case variable names and save a Stata 12 compatible copy for the documented Stata/SAS handoff; original annual transformations and filters are otherwise retained.
*/

version 18
set more off
import sas compa_all.sas7bdat, clear
rename *, lower
saveold compa_all.dta, replace version(12)

clear
use compa_all.dta, clear /* raw compustat annual data */
keep gvkey datadate sich sic
sort gvkey datadate
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
by gvkey: replace sich=sich[_n+1] if missing(sich) & !missing(sich[_n+1])
tostring sich,gen(sich_string)
replace sich_string=sic if sich==.
replace sich_string="000"+ sich_string
replace sich_string=substr(sich_string,-4,4)
destring sich_string,gen(sich_num)
save compa_sich.dta ,replace
/************************************************************************************/

use compa_all.dta, clear /* raw compustat annual data */
keep gvkey datadate fyear at mkvalt csho prcc_f xrd dvc oibdp ppegt ppent dltt dlc capx txdb ceq pstkrv prstkc ib dp seq dvp che invt ppegt emp aqc aqs rect sale state ibcom oibdp xint txt act lct idit dvpsx_f ajex spi curcd
drop if datadate==.     
replace fyear=year(datadate) if fyear==.     
duplicates tag gvkey  fyear, gen(dupnum)     
tab dupnum
drop if dupnum==1 & at==.
duplicates report gvkey fyear
drop dupnum   

sort gvkey fyear
destring gvkey, generate(num_gvkey)
tsset num_gvkey fyear
replace idit=0 if idit==.
replace xint=0 if xint==.
gen CoreEarn=ib+0.6*xint-0.6*idit
sort num_gvkey fyear
by num_gvkey: gen lag_at=l.at
by num_gvkey: gen lag_earn = l.CoreEarn
gen DPS=dvpsx_f/ajex 
by num_gvkey: gen f_DPS=f.DPS
gen ROA=CoreEarn/lag_at
gen l1ROA=l.ROA
gen l2ROA=l2.ROA
gen l3ROA=l3.ROA
egen n=rownonmiss(ROA l1ROA l2ROA l3ROA)
egen ROAVol=rowsd(ROA l1ROA l2ROA l3ROA) if n==4
gen SI=spi/lag_at
generate LOSS=.
replace LOSS=1 if CoreEarn<0
replace LOSS=0 if CoreEarn>=0
replace LOSS=. if CoreEarn==.
which asreg
bys num_gvkey: asreg CoreEarn lag_earn, wind(fyear 16) min(4)
rename _b_lag_earn Persist
drop _Nobs _R2 _adjR2 _b_cons n

sort gvkey fyear
gen lnsize_at=ln(at)     
gen ppeta=ppent/at      
gen lev=(dltt+dlc)/at      
gen data74=txdb      
replace data74=0 if txdb==.      
gen q=(csho*prcc_f+at-ceq-data74)/at
gen cashholding=che/at
merge 1:1 gvkey datadate using compa_sich, keepusing(sich_num sich_string) /* compustat industry info, generated above */
drop if _merge==2
drop _merge
gen sic3=substr(sich_string,1,3)
gen flag_fu=1 if 4900<=sich_num & sich_num<=4949      
replace flag_fu=1 if 6000<=sich_num & sich_num<=6999 
replace flag_fu=0 if missing(flag_fu)
keep if flag_fu==0
keep if curcd=="USD"
rename num_gvkey gvkey_n
sort gvkey_n datadate
save compa_from_Huan_final_JAR.dta, replace
