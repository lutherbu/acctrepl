clear all
set more off
global path "@@ACCTREPL_WORK@@/analysis"
global source "@@ACCTREPL_AUTHOR@@"
adopath ++ "$source/ado"
capture log close _all
log using "$path/OutFiles/baseline_models.txt", text replace name(results)

* Staged CSV imports preserve identifiers and numeric SAS-day dates.
import delimited "$path/InFiles/fundq.csv", clear varnames(1) case(lower) stringcols(1 6 7 8 9 10 11 48 49 52 55 56)
save "$path/InFiles/fundq.dta", replace
use "$path/InFiles/fundq.dta", clear
keep gvkey datadate fyearq fqtr fic cik atq ibq saleq
save "$path/InFiles/xtravar.dta", replace
import delimited "$path/InFiles/crspm.csv", clear varnames(1) case(lower)
save "$path/InFiles/crspm.dta", replace
import delimited "$path/InFiles/items8k.csv", clear varnames(1) case(lower) stringcols(1 3 4)
save "$path/InFiles/items8k.dta", replace
import delimited "$path/InFiles/ibes_actu.csv", clear varnames(1) case(lower) stringcols(1 5)
save "$path/InFiles/ibes_actu.dta", replace
import delimited "$path/InFiles/ibes_actu_gaap.csv", clear varnames(1) case(lower) stringcols(1)
save "$path/InFiles/ibes_actu_gaap.dta", replace
import delimited "$path/InFiles/ibes_statsumu.csv", clear varnames(1) case(lower) stringcols(1)
save "$path/InFiles/ibes_statsumu.dta", replace
import delimited "$path/InFiles/funda_age.csv", clear varnames(1) case(lower) stringcols(1)
save "$path/InFiles/compustat_age_data.dta", replace

* Annual SICH mapping coverage before author SIC/CRSP filters.
use "$path/InFiles/fundq.dta", clear
count
display "FUNDQ_PRE_SIC_MAP_N=" r(N)
count if missing(sich_nobs)
display "SICH_NO_ANNUAL_KEY_N=" r(N)
count if sich_nobs==0
display "SICH_ANNUAL_KEY_NO_VALUE_N=" r(N)
count if sich_ndistinct==1
display "SICH_UNIQUE_NONMISSING_N=" r(N)
count if sich_ndistinct>1
display "SICH_CONFLICTING_N=" r(N)
count if sic==""
display "SIC_MISSING_AFTER_MAPPING_N=" r(N)

* Dated monthly MSF_V2 SICCD diagnostic; SICCD does not determine SIC assignment.
use "$path/InFiles/crspm.dta", clear
gen year=year(date)
gen month=month(date)
save "$path/OutFiles/crspm_sic.dta", replace
use "$path/InFiles/fundq.dta", clear
gen year=year(datadate)
gen month=month(datadate)
gen sic_num=real(sic)
rename lpermno permno
joinby permno year month using "$path/OutFiles/crspm_sic.dta", unmatched(master)
count if sic_num!=. & siccd!=.
display "SICCD_COMPARABLE_N=" r(N)
count if sic_num==siccd & sic_num!=.
display "SICCD_AGREE_N=" r(N)
count if sic_num!=siccd & sic_num!=. & siccd!=.
display "SICCD_DISAGREE_N=" r(N)

* Author monthly CRSP existence filter: price and return both nonmissing.
use "$path/InFiles/crspm.dta", clear
gen year=year(date)
gen month=month(date)
drop if prc==.
drop if ret==.
keep permno year month
gen crspm=1
duplicates drop permno year month, force
save "$path/OutFiles/crspm2.dta", replace

	* Prepare 8-K filings file with item 2.02 
	use "$path/InFiles/items8k.dta", clear
	keep if nitem=="2.02"
	keep cik fdate
	duplicates drop cik fdate, force
	gen filing8k=1
	sort cik fdate
	save "$path/OutFiles/items8k2.dta", replace
	
	* Prepare IBES actuals data files: Street
	use "$path/InFiles/ibes_actu.dta", clear
	drop if cusip==""
	drop if cusip=="00000000"
	drop if value==.
	drop if anndats==.
	keep cusip pends value anndats ticker
	ren pends datadate
	sort cusip datadate
	duplicates drop cusip datadate, force
	save "$path/OutFiles/ibes_actu2.dta", replace

	* Prepare IBES actuals data files: GAAP
	use "$path/InFiles/ibes_actu_gaap.dta", clear
	drop if cusip==""
	drop if cusip=="00000000"
	drop if value==.
	drop if anndats==.
	keep cusip pends value
	ren pends datadate
	ren value actualibes_gaap
	sort cusip datadate
	duplicates drop cusip datadate, force
	save "$path/OutFiles/ibes_actu_gaap2.dta", replace
	
	* Prepare IBES coverage file	
	use "$path/InFiles/ibes_statsumu.dta", clear
	drop if cusip==""
	drop if cusip=="00000000"
	keep if year(statpers)==year(fpedats) & month(statpers)==month(fpedats)
	ren fpedats datadate
	duplicates drop cusip datadate, force
	keep cusip datadate numest
	save "$path/OutFiles/ibes_statsumu2.dta", replace
	* Prepare firm-quarter sample based on CRSP/Compustat Fundamentals Quarterly
	use "$path/InFiles/fundq.dta", clear
	keep if fic=="USA"
	drop if cik==""
	drop if sic==""
	count
	display "SIC_AFTER_INITIAL_DROP_N=" r(N)
	count if sic==""
	display "SIC_AFTER_INITIAL_DROP_MISSING=" r(N)

	egen gr=group(gvkey datadate fyearq fqtr)
	egen count=count(gr),by(gr)
	sort count gr liid
	drop if count>1 & liid!="01"
	drop gr count
	egen gr=group(gvkey datadate fyearq fqtr)
	egen count=count(gr),by(gr)
	sum count
	destring gvkey, replace
	drop if atq==.
	drop if atq<=0
	duplicates drop gvkey datadate, force
	duplicates drop gvkey fyearq fqtr, force
	duplicates drop lpermno datadate, force
	duplicates drop lpermno fyearq fqtr, force
	duplicates drop cik fyearq fqtr, force
	egen qid=group(fyearq fqtr)
	tsset gvkey qid
	
	* Create lagged values of relevant variables:
	gen epsfxqm1=l.epsfxq
	gen saleqm4=l4.saleq
	gen lagrdq=l.rdq
	gen lagdatadate=l.datadate
	gen ibqm4=l4.ibq
	gen ibqm3=l3.ibq
	gen ibqm2=l2.ibq
	gen ibqm1=l.ibq
	gen atm1=l.atq
	gen atm2=l2.atq
	gen atm3=l3.atq
	gen atm4=l4.atq

	* Obtain cash flow data from year-to-date data item:
	gen oancf=oancfy if fqtr==1
	replace oancf=d.oancfy if fqtr>1
	replace oancf=oancfy if fqtr>1 & oancf==. & l.oancfy==.
	sum oanc*
	gen oancfm1=l.oancf
	gen oancfm2=l2.oancf
	gen oancfm3=l3.oancf
	gen oancfm4=l4.oancf

	gen ivncf=ivncfy if fqtr==1
	replace ivncf=d.ivncfy if fqtr>1
	replace ivncf=ivncfy if fqtr>1 & ivncf==. & l.ivncfy==.
	sum ivnc*
	
	tsset gvkey qid
	
	gen sample=1
	replace sample=0 if year(datadate)<2006
	replace sample=0 if year(datadate)>2014
	replace sample=0 if fyearq<2006
	replace sample=0 if fyearq>2014
	sum sample if sample==1
	
	drop if rdq==.
	drop if atq==.
	drop if atq<=0
	drop if niq==.
	drop if ibq==.
	drop if xidoq==.
	drop if epsfxq==.
	drop if ceqq==.
	drop if seqq==.
	drop if prccq==.
	drop if cshoq==.
	drop if cshfdq==.
	keep if sample==1
	count
	display "FUNDQ_AUTHOR_SAMPLE_N=" r(N)
	count if sic!=""
	display "FUNDQ_AUTHOR_SAMPLE_SIC_N=" r(N)
	sum sample

	*Replace missing and negative stock-based comp expense to zero; some firms have negative because of a "reversal", what explains such reversal is unclear
	replace stkcoq=0 if stkcoq==.
	replace stkcoq=0 if stkcoq<0
	
	*Drop financial firms:
	gen sicnum=sic
	destring sicnum, replace
	gen financial=0
	replace financial=1 if sicnum>5999 & sicnum<7000
	sum financial
	sum sample if financial==0

	* Attach CRSP check
	gen year=year(datadate)
	gen month=month(datadate)
	ren lpermno permno
	joinby permno year month using "$path/OutFiles/crspm2.dta", unmatched(master)
	drop _merge
	sum fyearq crspm
	drop if crspm==.
	sum sample if financial==0 & sample==1

	*Drop observations with extraordinary items and discontinued operations
	replace sample=0 if xidoq!=0
	sum sample if financial==0 & sample==1
	
	*Drop inconsistencies between IBQ and EPSFXQ
	drop if ibq<0 & epsfxq>0
	drop if ibq>0 & epsfxq<0
	drop if ibq==0 & epsfxq>0
	drop if ibq==0 & epsfxq<0
	sum sample if financial==0 & sample==1

	*Drop inconsistencies between basic and diluted EPS
	gen incons=0
	replace incons=1 if epspxq<0 & epsfxq>=0 & epsfxq!=.
	replace incons=1 if epspxq>=0 & epsfxq<0 & epspxq!=.
	sum sample if financial==0 & sample==1 & incons==0
	
	gen loss=0
	replace loss=1 if epsfxq<0
	sum loss
	sum sample if financial==0 & sample==1 & incons==0

	* Attach IBES quarterly forecast data (i.e., require the firm to be followed by an analyst in the month of fiscal quarter end)
	ren cusip cusip9
	gen cusip=substr(cusip9,1,8)
	joinby cusip datadate using "$path/OutFiles/ibes_statsumu2.dta", unmatched(master)
	drop _merge
	sum loss numest
	drop if numest==.
	sum sample if financial==0 & sample==1 & incons==0

	* Attach IBES actual EPS data
	joinby cusip datadate using "$path/OutFiles/ibes_actu2.dta", unmatched(master)
	drop _merge
	sum loss value
	drop if value==.
	drop if anndats==.
	sum sample if financial==0 & sample==1 & incons==0

	sum loss
	joinby cusip datadate using "$path/OutFiles/ibes_actu_gaap2.dta", unmatched(master)
	drop _merge
	sum loss value actualibes_gaap
	drop if actualibes_gaap==.
	sum sample if financial==0 & sample==1 & incons==0
	
	gen ibes_compustat_disagree=0
	replace ibes_compustat_disagree=1 if epsfxq<0 & actualibes_gaap>=0
	replace ibes_compustat_disagree=1 if epsfxq>=0 & actualibes_gaap<0
	sum sample if financial==0 & sample==1 & ibes_compustat_disagree==0 & incons==0
	
	* Lagged IBES anndats
	ren datadate datadate0
	ren anndats anndats0
	ren value value0
	ren lagdatadate datadate
	joinby cusip datadate using "$path/OutFiles/ibes_actu2.dta", unmatched(master)
	drop _merge
	sum loss anndats
	ren anndats laganndats
	ren datadate lagdatadate
	ren datadate0 datadate 
	ren anndats0 anndats 
	drop value
	ren value0 value 

	* Earnings announcement date check:
	gen diff=rdq-anndats
	tabstat diff if abs(diff)<11, by(diff) stats(N)
	drop if abs(diff)>1
	replace rdq=anndats if anndats<rdq
	sum sample if financial==0 & sample==1 & ibes_compustat_disagree==0 & incons==0
	drop diff
	* Lagged EA date check
	replace lagrdq=. if laganndats==.
	replace laganndats=. if lagrdq==.
	gen diff=lagrdq-laganndats
	replace lagrdq=. if abs(diff)>1
	replace laganndats=. if abs(diff)>1
	replace lagrdq=laganndats if laganndats<lagrdq
	drop diff
	sum rdq lagrdq

	* Check for match with 8-K filing
	gen fdate=rdq
	gen check8k=.
	forvalues i=1(1)11{
		qui sort cik fdate
		qui joinby cik fdate using "$path/OutFiles/items8k2.dta", unmatched(master)
		qui drop _merge
		qui sum loss filing8k 
		qui replace check8k=filing8k if check8k==.
		qui replace fdate=fdate+1 if check8k==.
		qui drop filing8k
		sum loss check8k
	}

	ren fdate fdate0
	gen fdate=lagrdq
	gen lagcheck8k=.
	forvalues i=1(1)11{
		qui sort cik fdate
		qui joinby cik fdate using "$path/OutFiles/items8k2.dta", unmatched(master)
		qui drop _merge
		qui sum loss filing8k 
		qui replace lagcheck8k=filing8k if lagcheck8k==.
		qui replace fdate=fdate+1 if lagcheck8k==.
		qui drop filing8k
		sum loss lagcheck8k
	}
	ren fdate lagfdate
	ren fdate0 fdate
	
	drop if check8k==.
	sum sample if financial==0 & sample==1 & ibes_compustat_disagree==0 & incons==0
	sum sample if financial==0 & sample==1 & ibes_compustat_disagree==0 & incons==0 & loss==1
	sum sample if financial==0 & sample==1 & ibes_compustat_disagree==0 & incons==0 & loss==1 & oepsxq<0

	ren value actualibes
	keep gvkey permno cik datadate fyearq fqtr fyr rdq atq niq ibq stkcoq stkcpaq actualibes* fdate epsfxq* sic financial sample loss numest spiq xrdq dpq prccq cshoq ceqq saleq saleqm4 intanq gdwlamq gdwliaq gdwlq lagrdq lagcheck8k lagfdate ibqm* atm* xintq cusip ticker oancf* dvpsxq req oiadpq* oepsxq* cshfdq* cshprq piq txtq ivncf* ibes_compustat_disagree epspxq incons
	compress
	save "$path/OutFiles/fundq_sample.dta", replace
	
	* Create sub-files based on sample needed later:
	use "$path/OutFiles/fundq_sample.dta", clear
	keep if sample==1 & financial==0
	keep cik fdate
	gen sample=1
	duplicates drop cik fdate, force
	save "$path/OutFiles/fundq_sample2.dta", replace
	use "$path/OutFiles/fundq_sample.dta", clear
	keep if sample==1 & financial==0
	drop if lagfdate==.
	drop if lagcheck8k==.
	keep cik lagfdate
	ren lagfdate fdate
	gen sample=2
	duplicates drop cik fdate, force
	save "$path/OutFiles/fundq_sample3.dta", replace
	use "$path/OutFiles/fundq_sample2.dta", clear
	append using "$path/OutFiles/fundq_sample3.dta"
	sort cik fdate sample
	duplicates drop cik fdate, force
	save "$path/OutFiles/fundq_sample4.dta", replace
	
	* The packaged text flags feed other descriptive and logit analyses, not the ten Table 3/4 targets.
* Retain the authored sample and conflict filters for this target branch.
use "$path/OutFiles/fundq_sample.dta", clear
keep if sample==1 & financial==0
drop if ibes_compustat_disagree==1
drop if incons==1
save "$path/OutFiles/fundq_sample_nongaap.dta", replace

* Stage the aligned current FUNQ rows as the author's 2016 future-outcomes input.
use "$path/InFiles/fundq.dta", clear
keep gvkey datadate fyearq fqtr atq ibq oepsxq epsfxq cshfdq oancfy ivncfy rdq revtq cogsq xsgaq xrdq
save "$path/InFiles/extra_data_2016.dta", replace

* Use most recent data for future CFO/IBQ/EPSFXQ/OEPXQ data 
	use "$path/InFiles/extra_data_2016.dta", clear

	egen gr=group(gvkey datadate fyearq fqtr)
	egen count=count(gr),by(gr)
	sum count
	destring gvkey, replace
	drop if atq==.
	drop if atq<=0
	drop if fyearq<2002
	drop if year(datadate)<2002
	duplicates drop gvkey datadate, force
	duplicates drop gvkey fyearq fqtr, force
	egen qid=group(fyearq fqtr)
	tsset gvkey qid

	forvalues i=1(1)12{
	gen ibqp`i'=f`i'.ibq
	}
	forvalues i=1(1)12{
	gen oepsxqp`i'=f`i'.oepsxq
	}
	forvalues i=1(1)12{	
	gen epsfxqp`i'=f`i'.epsfxq
	}
	forvalues i=1(1)12{	
	gen cshfdqp`i'=f`i'.cshfdq
	}
	gen oancf=oancfy if fqtr==1
	replace oancf=d.oancfy if fqtr>1
	replace oancf=oancfy if fqtr>1 & oancf==. & l.oancfy==.
	sum oanc*
	forvalues i=1(1)12{	
	gen oancfp`i'=f`i'.oancf
	}
	
	gen ivncf=ivncfy if fqtr==1
	replace ivncf=d.ivncfy if fqtr>1
	replace ivncf=ivncfy if fqtr>1 & ivncf==. & l.ivncfy==.
	sum ivnc*
	gen ivncfp1=f.ivncf
	gen ivncfp2=f2.ivncf
	gen ivncfp3=f3.ivncf
	gen ivncfp4=f4.ivncf

	gen rdqp1=f.rdq
	gen rdqp2=f2.rdq
	gen rdqp3=f3.rdq
	gen rdqp4=f4.rdq

	replace xsgaq=0 if xsgaq==.
	replace xrdq=0 if xrdq==.

	gen opprofp0=(revtq-cogsq)-(xsgaq-xrdq)
	gen opprofp1=(f.revtq-f.cogsq)-(f.xsgaq-f.xrdq)
	gen opprofp2=(f2.revtq-f2.cogsq)-(f2.xsgaq-f2.xrdq)
	gen opprofp3=(f3.revtq-f3.cogsq)-(f3.xsgaq-f3.xrdq)
	gen opprofp4=(f4.revtq-f4.cogsq)-(f4.xsgaq-f4.xrdq)

	gen grossprofp1=(f.revtq-f.cogsq)
	gen grossprofp2=(f2.revtq-f2.cogsq)
	gen grossprofp3=(f3.revtq-f3.cogsq)
	gen grossprofp4=(f4.revtq-f4.cogsq)
	
	keep gvkey fyearq fqtr ibqp* oepsxqp* epsfxqp* cshfdqp* oancfp* ivncfp* rdqp* opprof* grossprof*
	sort gvkey fyearq fqtr
	compress
	save "$path/OutFiles/extra_data_2016.dta", replace
	* Firm age (based on Compustat)
	use "$path/InFiles/compustat_age_data.dta", clear
	drop if at==.
	egen firstyear=min(fyear), by(gvkey)
	keep gvkey firstyear
	duplicates drop gvkey, force
	destring gvkey, replace
	compress
	sort gvkey
	save "$path/OutFiles/age.dta", replace
	*Calculate historical earnings volatility over previous 2-8 quarters + sales growth variable
	use "$path/InFiles/xtravar.dta", clear
	keep if fic=="USA"
	drop if cik==""
	egen gr=group(gvkey datadate fyearq fqtr)
	egen count=count(gr),by(gr)
	sum count
	destring gvkey, replace
	drop if atq<=0
	drop if fyearq<2002
	drop if year(datadate)<2002
	duplicates drop gvkey datadate, force
	duplicates drop gvkey fyearq fqtr, force
	duplicates drop cik fyearq fqtr, force
	egen qid=group(fyearq fqtr)
	tsset gvkey qid
	keep gvkey qid fyearq fqtr ibq atq saleq
	drop if ibq==.
	compress
	sort gvkey qid
	by gvkey: gen id=_n
	gen id2=id-2 if id>2
	egen count=count(id2),by(gvkey)
	egen fid=group(gvkey) if count>0
	gen earn=ibq/atq
	gen dearn=(ibq-l4.ibq)/l4.atq
	gen sdearn=.
	gen sddearn=.
	save "$path/OutFiles/xtravar1.dta", replace
	use "$path/OutFiles/xtravar1.dta", clear
	local y=20
	sum fid
	local t=ceil(r(max)/`y')
	forvalues u=1(1)`t'{
		qui use "$path/OutFiles/xtravar1.dta", clear
		qui keep if fid>`y'*(`u'-1) & fid<=`y'*`u' 
		qui sum fid
		local k=r(min)
		local l=r(max)
		forvalues i=`k'(1)`l'{
			qui sum id2 if fid==`i'
			qui local q=r(max)
			forvalues j=1(1)`q'{
				qui sum earn if fid==`i' & id<`j'+2 & id>=`j'-6
				qui replace sdearn=r(sd) if fid==`i' & id2==`j'
				qui sum dearn if fid==`i' & id<`j'+2 & id>=`j'-6
				qui replace sddearn=r(sd) if fid==`i' & id2==`j'
			}
		}
		di `u' "/" `t'
		qui save "$path/OutFiles/sdroa_`u'.dta", replace
	}
	use "$path/OutFiles/xtravar1.dta", clear
	local y=20
	sum fid
	local t=ceil(r(max)/`y')
	use "$path/OutFiles/sdroa_1.dta", clear
	forvalues i=2(1)`t'{
		append using "$path/OutFiles/sdroa_`i'.dta"
	}
	tsset
	gen lossperc=0 if l.ibq!=.
	forvalues i=1(1)8{
		replace lossperc=lossperc+1 if l`i'.ibq<0
	}
	drop count
	gen count=1 if l.ibq!=.
	forvalues i=2(1)8{
		replace count=count+1 if l`i'.ibq!=.
	}
	replace lossperc=lossperc/count
	sum lossperc,d
	keep gvkey fyearq fqtr lossperc sdearn sddearn
	sum fyearq lossperc sdearn
	compress
	save "$path/OutFiles/stdroa.dta", replace
	
	use "$path/OutFiles/xtravar1.dta", clear
	gen saleqm4=l4.saleq
	replace saleq=. if saleq<=0
	replace saleqm4=. if saleqm4<=0
	gen salesgr=saleq/saleqm4-1
	duplicates drop gvkey fyearq fqtr, force
	keep gvkey fyearq fqtr salesgr
	sort gvkey fyearq fqtr
	save "$path/OutFiles/salesgr.dta", replace
	use "$path/OutFiles/fundq_sample_nongaap.dta", clear
	* Fama/French 12 industries:
	gen ff12=.
	gen sic0=sic
	destring sic, replace
	* 1 NoDur  Consumer NonDurables : Food, Tobacco, Textiles, Apparel, Leather, Toys
	replace ff12=1 if sic>=100 & sic<=999
    replace ff12=1 if sic>=2000 & sic<=2399
    replace ff12=1 if sic>=2700 & sic<=2749
    replace ff12=1 if sic>=2770 & sic<=2799
    replace ff12=1 if sic>=3100 & sic<=3199
    replace ff12=1 if sic>=3940 & sic<=3989
	* 2 Durbl  Consumer Durables : Cars, TV's, Furniture, Household Appliances
    replace ff12=2 if sic>=2500 & sic<=2519
    replace ff12=2 if sic>=2590 & sic<=2599
    replace ff12=2 if sic>=3630 & sic<=3659
    replace ff12=2 if sic>=3710 & sic<=3711
    replace ff12=2 if sic>=3714 & sic<=3714
    replace ff12=2 if sic>=3716 & sic<=3716
    replace ff12=2 if sic>=3750 & sic<=3751
    replace ff12=2 if sic>=3792 & sic<=3792
    replace ff12=2 if sic>=3900 & sic<=3939
    replace ff12=2 if sic>=3990 & sic<=3999
	* 3 Manuf  Manufacturing : Machinery, Trucks, Planes, Off Furn, Paper, Com Printing
    replace ff12=3 if sic>=2520 & sic<=2589
    replace ff12=3 if sic>=2600 & sic<=2699
    replace ff12=3 if sic>=2750 & sic<=2769
    replace ff12=3 if sic>=3000 & sic<=3099
    replace ff12=3 if sic>=3200 & sic<=3569
    replace ff12=3 if sic>=3580 & sic<=3629
    replace ff12=3 if sic>=3700 & sic<=3709
    replace ff12=3 if sic>=3712 & sic<=3713
    replace ff12=3 if sic>=3715 & sic<=3715
    replace ff12=3 if sic>=3717 & sic<=3749
    replace ff12=3 if sic>=3752 & sic<=3791
    replace ff12=3 if sic>=3793 & sic<=3799
    replace ff12=3 if sic>=3830 & sic<=3839
    replace ff12=3 if sic>=3860 & sic<=3899
	* 4 Enrgy  Oil, Gas, and Coal Extraction and Products
    replace ff12=4 if sic>=1200 & sic<=1399
    replace ff12=4 if sic>=2900 & sic<=2999
	* 5 Chems  Chemicals and Allied Products
    replace ff12=5 if sic>=2800 & sic<=2829
    replace ff12=5 if sic>=2840 & sic<=2899
	* 6 BusEq  Business Equipment : Computers, Software, and Electronic Equipment
    replace ff12=6 if sic>=3570 & sic<=3579
    replace ff12=6 if sic>=3660 & sic<=3692
    replace ff12=6 if sic>=3694 & sic<=3699
    replace ff12=6 if sic>=3810 & sic<=3829
    replace ff12=6 if sic>=7370 & sic<=7379
	* 7 Telcm  Telephone and Television Transmission
    replace ff12=7 if sic>=4800 & sic<=4899
	* 8 Utils  Utilities
    replace ff12=8 if sic>=4900 & sic<=4949
	* 9 Shops  Wholesale, Retail, and Some Services (Laundries, Repair Shops)
    replace ff12=9 if sic>=5000 & sic<=5999
    replace ff12=9 if sic>=7200 & sic<=7299
    replace ff12=9 if sic>=7600 & sic<=7699
	*10 Hlth   Healthcare, Medical Equipment, and Drugs
    replace ff12=10 if sic>=2830 & sic<=2839
    replace ff12=10 if sic>=3693 & sic<=3693
    replace ff12=10 if sic>=3840 & sic<=3859
    replace ff12=10 if sic>=8000 & sic<=8099
	*11 Money  Finance
    replace ff12=11 if sic>=6000 & sic<=6999
	*12 Other  Other : Mines, Constr, BldMt, Trans, Hotels, Bus Serv, Entertainment
	replace ff12=12 if ff12==.
	
	tabstat ff12, by(ff12) stats(N)
	
	joinby gvkey fyearq fqtr using "$path/OutFiles/extra_data_2016.dta", unmatched(master)
	drop _merge

	gen sic2=substr(sic0,1,2)
	egen sic2id=group(sic2)
	sum sic2id
	egen count=count(sic2id), by(sic2id)
	sum count,d
	sum sic2id
	local k=r(max)
	forvalues i=1(1)`k'{
		qui gen indusdum_`i'=0
		qui replace indusdum_`i'=1 if sic2id==`i'
		di `i'
	}
	gen year=year(datadate)
	gen quarter=quarter(datadate)
	egen qid=group(year quarter)
	sum qid
	local k=r(max)
	forvalues i=1(1)`k'{
		qui gen timedum_`i'=0
		qui replace timedum_`i'=1 if qid==`i'
		di `i'
	}
	gen mv=prccq*cshoq
	gen lnmv=ln(mv)
	xtile xmv=mv,nq(10)
	replace xmv=(xmv-1)/9
	gen btm=ceqq/mv
	xtile xbtm=btm,nq(10)
	replace xbtm=(xbtm-1)/9
	gen lnta=ln(atq)
	xtile xat=atq,nq(10)
	replace xat=(xat-1)/9
	gen lnnumest=ln(numest)
	xtile xnumest=numest,nq(10)
	replace xnumest=(xnumest-1)/9
	
	gen ratio=stkcoq/abs(ibq)
	xtile xratio=ratio,nq(10)
	replace xratio=(xratio-1)/9
	gen earn=ibq/atq
	xtile xearn=earn,nq(10)
	replace xearn=(xearn-1)/9
	gen dearn=(ibq-ibqm4)/atm4
	xtile xdearn=dearn,nq(10)
	replace xdearn=(xdearn-1)/9
	
	gen earnpos=0
	replace earnpos=ibq/atq if ibq>0 & loss==0
	xtile xearnpos=earnpos if earnpos!=0,nq(9)
	replace xearnpos=0 if xearnpos==.
	replace xearnpos=xearnpos/9
	
	gen earnneg=0
	replace earnneg=ibq/atq if ibq<0 & loss==1
	xtile xearnneg=earnneg if earnneg!=0,nq(9)
	replace xearnneg=xearnneg-10
	replace xearnneg=0 if xearnneg==.
	replace xearnneg=xearnneg/9
	
	replace dpq=0 if dpq==.
	replace dpq=0 if dpq<=0
	replace xrdq=0 if xrdq==.
	replace xrdq=0 if xrdq<=0
	replace xintq=0 if xintq==.
	replace xintq=0 if xintq<=0
	gen depr=dpq/atq
	xtile xdepr=depr,nq(10)
	replace xdepr=(xdepr-1)/9
	gen rnd=xrdq/atq
	xtile xrnd=rnd if rnd>0,nq(9)
	replace xrnd=0 if xrnd==.
	replace xrnd=xrnd/9
	gen interest=xintq/atq
	xtile xinterest=interest if interest>0,nq(9)
	replace xinterest=0 if xinterest==.
	replace xinterest=xinterest/9
		
	gen specialpos=0
	replace specialpos=spiq/atq if spiq>0 & spiq!=.
	xtile xspecialpos=specialpos if specialpos!=0,nq(9)
	replace xspecialpos=0 if xspecialpos==.
	replace xspecialpos=xspecialpos/9

	gen specialneg=0
	replace specialneg=spiq/atq if spiq<0
	xtile xspecialneg=specialneg if specialneg!=0,nq(9)
	replace xspecialneg=xspecialneg-10
	replace xspecialneg=0 if xspecialneg==.
	replace xspecialneg=xspecialneg/9
	
	replace intanq=0 if intanq==.
	gen inta=intanq/atq
	xtile xinta=inta if inta>0,nq(9) 
	replace xinta=0 if xinta==.
	replace xinta=xinta/9
	
	gen expsc=stkcoq/atq
	xtile xexpsc=expsc,nq(10)
	replace xexpsc=(xexpsc-1)/9
	
	gen street=0
	replace street=1 if round(actualibes_gaap,0.01)!=round(actualibes,0.01)
	sum street

	joinby gvkey fyearq fqtr using "$path/OutFiles/stdroa.dta", unmatched(master)
	drop _merge
	sum fyearq sd* lossperc
	xtile xsdearn=sdearn,nq(10)
	replace xsdearn=(xsdearn-1)/9
	xtile xsddearn=sddearn,nq(10)
	replace xsddearn=(xsddearn-1)/9

	joinby gvkey fyearq fqtr using "$path/OutFiles/salesgr.dta", unmatched(master)
	drop _merge
	xtile xsalesgr=salesgr,nq(10)
	replace xsalesgr=(xsalesgr-1)/9
	
	gen q2=0
	replace q2=1 if fqtr==2
	gen q3=0
	replace q3=1 if fqtr==3
	gen q4=0
	replace q4=1 if fqtr==4
	
	sort gvkey
	joinby gvkey using "$path/OutFiles/age.dta", unmatched(master)
	drop _merge
	sum fyearq firstyear
	gen age=fyearq+1-firstyear
	gen lnage=ln(age)
	sum lnage,d
	replace lnage=r(p1) if lnage<r(p1)
	replace lnage=r(p99) if lnage>r(p99) & lnage!=.
	sum age,d
	replace age=r(p1) if age<r(p1)
	replace age=r(p99) if age>r(p99) & age!=.
	xtile xage=age,nq(10)
	replace xage=(xage-1)/9
	
	gen cfo=oancf/atq
	gen acc=(ibq-oancf)/atq
	xtile xcfo=cfo,nq(10)
	replace xcfo=(xcfo-1)/9
	xtile xacc=acc,nq(10)
	replace xacc=(xacc-1)/9

	gen earnp1=(ibqp1+ibqp2+ibqp3+ibqp4)/atq
	gen earnp1_1=(ibqp1)/atq if earnp1!=.
	gen earnp1_2=(ibqp2)/atq if earnp1!=.
	gen earnp1_3=(ibqp3)/atq if earnp1!=.
	gen earnp1_4=(ibqp4)/atq if earnp1!=.
	gen opincp1=(oepsxqp1*cshfdqp1+oepsxqp2*cshfdqp2+oepsxqp3*cshfdqp3+oepsxqp4*cshfdqp4)/(atq)
	gen cfop1=(oancfp1+oancfp2+oancfp3+oancfp4)/atq
	gen fcfp1=(oancfp1+oancfp2+oancfp3+oancfp4+ivncfp1+ivncfp2+ivncfp3+ivncfp4)/atq


	forvalues i=1(1)12{
		gen lossp`i'=0 if epsfxqp`i'!=.
	}
	forvalues i=1(1)12{
		replace lossp`i'=1 if epsfxqp`i'<0
	}
	gen freqlossp1=(lossp1+lossp2+lossp3+lossp4)/4
	gen freqlossp1_12q=(lossp1+lossp2+lossp3+lossp4+lossp5+lossp6+lossp7+lossp8+lossp9+lossp10+lossp11+lossp12)/12
	
	gen earn0=earn
	sum earn,d
	replace earn=r(p1) if earn<r(p1)
	replace earn=r(p99) if earn>r(p99) & earn!=.
	sum earnp1,d
	replace earnp1=r(p1) if earnp1<r(p1)
	replace earnp1=r(p99) if earnp1>r(p99) & earnp1!=.
	sum earnp1_1,d
	replace earnp1_1=r(p1) if earnp1_1<r(p1)
	replace earnp1_1=r(p99) if earnp1_1>r(p99) & earnp1_1!=.
	sum earnp1_2,d
	replace earnp1_2=r(p1) if earnp1_2<r(p1)
	replace earnp1_2=r(p99) if earnp1_2>r(p99) & earnp1_2!=.
	sum earnp1_3,d
	replace earnp1_3=r(p1) if earnp1_3<r(p1)
	replace earnp1_3=r(p99) if earnp1_3>r(p99) & earnp1_3!=.
	sum earnp1_4,d
	replace earnp1_4=r(p1) if earnp1_4<r(p1)
	replace earnp1_4=r(p99) if earnp1_4>r(p99) & earnp1_4!=.
	sum opincp1,d
	replace opincp1=r(p1) if opincp1<r(p1)
	replace opincp1=r(p99) if opincp1>r(p99) & opincp1!=.
	sum cfo,d
	replace cfo=r(p1) if cfo<r(p1)
	replace cfo=r(p99) if cfo>r(p99) & cfo!=.
	sum acc,d
	replace acc=r(p1) if acc<r(p1)
	replace acc=r(p99) if acc>r(p99) & acc!=.
	sum cfop1,d
	replace cfop1=r(p1) if cfop1<r(p1)
	replace cfop1=r(p99) if cfop1>r(p99) & cfop1!=.
	sum fcfp1,d
	replace fcfp1=r(p1) if fcfp1<r(p1)
	replace fcfp1=r(p99) if fcfp1>r(p99) & fcfp1!=.

	
	sum expsc,d
	replace expsc=r(p1) if expsc<r(p1)
	replace expsc=r(p99) if expsc>r(p99) & expsc!=.
	sum salesgr,d
	replace salesgr=r(p1) if salesgr<r(p1)
	replace salesgr=r(p99) if salesgr>r(p99) & salesgr!=.
	sum lnta,d
	replace lnta=r(p1) if lnta<r(p1)
	replace lnta=r(p99) if lnta>r(p99) & lnta!=.
	sum sddearn,d
	replace sddearn=r(p1) if sddearn<r(p1)
	replace sddearn=r(p99) if sddearn>r(p99) & sddearn!=.
	gen lnsddearn=ln(sddearn)
	sum sdearn,d
	replace sdearn=r(p1) if sdearn<r(p1)
	replace sdearn=r(p99) if sdearn>r(p99) & sdearn!=.
	gen lnsdearn=ln(sdearn)
	sum btm,d
	replace btm=r(p1) if btm<r(p1)
	replace btm=r(p99) if btm>r(p99) & btm!=.
	replace spiq=0 if spiq==.
	gen special=spiq/atq
	gen spdum=0
	replace spdum=1 if special!=0
	sum special,d
	replace special=r(p1) if special<r(p1)
	replace special=r(p99) if special>r(p99) & special!=.
	sum depr,d
	replace depr=r(p1) if depr<r(p1)
	replace depr=r(p99) if depr>r(p99) & depr!=.
	sum rnd,d
	replace rnd=r(p1) if rnd<r(p1)
	replace rnd=r(p99) if rnd>r(p99) & rnd!=.
	sum interest,d
	replace interest=r(p1) if interest<r(p1)
	replace interest=r(p99) if interest>r(p99) & interest!=.
	sum epsfxq,d
	replace epsfxq=r(p1) if epsfxq<r(p1)
	replace epsfxq=r(p99) if epsfxq>r(p99) & epsfxq!=.
	gen assets=atq
	sum assets,d
	replace assets=r(p1) if assets<r(p1)
	replace assets=r(p99) if assets>r(p99) & assets!=.

	forvalues i=1(1)12{
	gen ffdum_`i'=0
		replace ffdum_`i'=1 if ff12==`i'
	}
	
	gen rnddum=0
	replace rnddum=1 if rnd>0 & rnd!=.
	gen divdum=0
	replace divdum=1 if dvpsxq>0 & dvpsxq!=.
	gen div=(dvpsxq*cshfdq)/atq
	xtile xdiv=div if div>0,nq(9)
	replace xdiv=0 if xdiv==.
	replace xdiv=xdiv/9
	sum div,d
	replace div=r(p1) if div<r(p1)
	replace div=r(p99) if div>r(p99) & div!=.

	sum lnnumest,d
	replace lnnumest=r(p1) if lnnumest<r(p1)
	replace lnnumest=r(p99) if lnnumest>r(p99) & lnnumest!=.

	gen opinc=(oepsxq*cshfdq)/(atq)
	sum opinc,d
	replace opinc=r(p1) if opinc<r(p1)
	replace opinc=r(p99) if opinc>r(p99) & opinc!=.

	gen oploss=0
	replace oploss=1 if loss==1 & oepsxq<0
	
	compress
	save "$path/OutFiles/fundq_sample_nongaap2.dta", replace
* STEP 4: Merge with hand-collected data
****************************************************************
****************************************************************
****************************************************************

	/*
	As explained in detail in Appendix B the, the hand-collection of data proceeded in two stages.
	In stage 1 we hand-collected data for 3629 firm-quarters, in stage 2 another 2779 firm-quarters.
	The data files created from the handcollection ("data_clean" and "data_clean2") contain the
	following variables:
		cik = CIK identifier
		fdate = SEC 8-K filing date
		eps_dil_ng = diluted non-GAAP EPS 
		ni_ng = non-GAAP earnings in $mln
		ng = indicator variable equal to 1 if non-GAAP earnings measure disclosed, 0 otherwise
		dummy_comp = indicator variable for whether stock-based compensation expense is excluded
		dummy_amort = indicator variable for whether acquired intangible amortization expense is excluded
	*/

	************************************
	* Round 1 handcollected data
	************************************	
	use "$source/EDGAR/data_clean.dta", clear
	sum *
	sum ng
	sum ng if ng==1
	
	************************************
	* Round 2 handcollected data
	************************************	
	use "$source/EDGAR/data_clean2.dta", clear
	sum *
	sum ng
	sum ng if ng==1

	**************************************************************
	*Combine the initial sample with the handcollected data
	**************************************************************
	use "$path/OutFiles/fundq_sample_nongaap2.dta", clear
	destring cik, replace
	joinby cik fdate using "$source/EDGAR/data_clean.dta", unmatched(master)
	drop _merge
	gen round=1 if ng!=.
	
	ren ng n
	ren eps_dil_ng e
	ren ni_ng n2
	ren dummy_comp d1
	ren dummy_amort d2
	
	joinby cik fdate using "$source/EDGAR/data_clean2.dta", unmatched(master)
	drop _merge
	replace n=ng if n==.
	replace e=eps_dil_ng if e==.
	replace n2=ni_ng if n2==.
	replace d1=dummy_comp if d1==.
	replace d2=dummy_amort if d2==.
	drop ng eps_dil_ng ni_ng dummy_comp dummy_amort
	ren n ng
	ren e eps_dil_ng 
	ren n2 ni_ng 
	ren d1 dummy_comp 
	ren d2 dummy_amort 
	replace round=2 if round==. & ng!=.
	
	sum ng dummy_*
	sum dummy_* if round==1
	sum dummy_* if round==2
	
	gen treatnew=0 if loss==1 & oepsxq<0 & ng!=1
	replace treatnew=2 if ng==1 & ni_ng>=0
	replace treatnew=1 if ng==1 & treatnew==.
	tabstat treatnew, by(treatnew) stats(N)
	tabstat treatnew ng, by(treatnew) 
	save "$path/OutFiles/fundq_sample_nongaap3.dta", replace
	
	**********************************
	*Descriptive stats on handcollection and further cleaning:
	**********************************
	use "$path/OutFiles/fundq_sample_nongaap3.dta", clear
	* Firm-quarters with operating loss:
	sum fyearq if loss==1 & oepsxq<0
	* Firm-quarters with non-GAAP earnings:
	sum fyearq if ng==1 & loss==1 & oepsxq<0
	drop if cfo==.
	drop if cfop1==.
	drop if earnp1==.
	drop if opincp1==.
	drop if salesgr==.
	drop if lnsdearn==.

	gen ni_ng_sc=ni_ng/atq
	gen ni_ng_sc0=ni_ng_sc
	gen excl=earn0-ni_ng_sc0
	sum excl,d
	replace excl=r(p1) if excl<r(p1)
	replace excl=r(p99) if excl>r(p99) & excl!=.

	sum ni_ng_sc,d
	replace ni_ng_sc=r(p1) if ni_ng_sc<r(p1) & ni_ng_sc!=.
	replace ni_ng_sc=r(p99) if ni_ng_sc>r(p99) & ni_ng_sc!=.

	gen eps_dil_ng0=eps_dil_ng
	sum eps_dil_ng,d
	replace eps_dil_ng=r(p1) if eps_dil_ng<r(p1)
	replace eps_dil_ng=r(p99) if eps_dil_ng>r(p99) & eps_dil_ng!=.
	
	gen actualibes2=actualibes if actualibes!=actualibes_gaap
	sum actualibes2,d
	replace actualibes2=r(p1) if actualibes2<r(p1)
	replace actualibes2=r(p99) if actualibes2>r(p99) & actualibes2!=.
	
	sum loss if loss==1 & oepsxq<0

	ren earn earn_gaap
	drop xearn 
	gen profit=epsfxq*cshfdq
	sum profit
	gen earn=profit/atq
	sum earn,d
	replace earn=r(p1) if earn<r(p1)
	replace earn=r(p99) if earn>r(p99) & earn!=.
	xtile xearn=earn,nq(10)
	replace xearn=(xearn-1)/9
	
	gen acc_gaap=acc
	save "$path/OutFiles/fundq_sample_nongaap4.dta", replace
* STEP 6: Tables 3-4 predictive ability for future performance
****************************************************************
****************************************************************
****************************************************************
	
	**********************************************************
	* Table 3: Predictive Ability of GAAP versus Non-GAAP Earnings for Future Cash Flows
	* Variable "treatnew" captures:
	*    0 = GAAP-only loss firm-quarters
	*    1 = Non-GAAP loss firm-quarters (GAAP and non-GAAP earnings < 0)
	*    2 = Loss converters (GAAP earnings < 0 and non-GAAP earnings > 0)
	**********************************************************
	use "$path/OutFiles/fundq_sample_nongaap4.dta", clear
	cluster2 cfop1 indusdum* timedum* lnta btm lnage salesgr lnsdearn earn_gaap if treatnew==0, fcluster(cik) tcluster(qid)
	display "__TARGET_T3C1_COMPLETE__"
	cluster2 cfop1 indusdum* timedum* lnta btm lnage salesgr lnsdearn earn_gaap if treatnew==1, fcluster(cik) tcluster(qid)
	display "__TARGET_T3C2_COMPLETE__"
	cluster2 cfop1 indusdum* timedum* lnta btm lnage salesgr lnsdearn earn_gaap if treatnew==2, fcluster(cik) tcluster(qid)
	display "__TARGET_T3C3_COMPLETE__"
	cluster2 cfop1 indusdum* timedum* lnta btm lnage salesgr lnsdearn ni_ng_sc excl if treatnew==1, fcluster(cik) tcluster(qid)
	display "__TARGET_T3C4_COMPLETE__"
	cluster2 cfop1 indusdum* timedum* lnta btm lnage salesgr lnsdearn ni_ng_sc excl if treatnew==2, fcluster(cik) tcluster(qid)
	display "__TARGET_T3C5_COMPLETE__"
	**********************************************************
	* Table 4: Differential predictive ability of GAAP versus non-GAAP earnings for future operating earnings
	* Variable "treatnew" captures:
	*    0 = GAAP-only loss firm-quarters
	*    1 = Non-GAAP loss firm-quarters (GAAP and non-GAAP earnings < 0)
	*    2 = Loss converters (GAAP earnings < 0 and non-GAAP earnings > 0)
	**********************************************************
	use "$path/OutFiles/fundq_sample_nongaap4.dta", clear
	cluster2 opincp1 indusdum* timedum* lnta btm lnage salesgr lnsdearn earn_gaap if treatnew==0, fcluster(cik) tcluster(qid)
	display "__TARGET_T4C1_COMPLETE__"
	cluster2 opincp1 indusdum* timedum* lnta btm lnage salesgr lnsdearn earn_gaap if treatnew==1, fcluster(cik) tcluster(qid)
	display "__TARGET_T4C2_COMPLETE__"
	cluster2 opincp1 indusdum* timedum* lnta btm lnage salesgr lnsdearn earn_gaap if treatnew==2, fcluster(cik) tcluster(qid)
	display "__TARGET_T4C3_COMPLETE__"
	cluster2 opincp1 indusdum* timedum* lnta btm lnage salesgr lnsdearn ni_ng_sc excl if treatnew==1, fcluster(cik) tcluster(qid)
	display "__TARGET_T4C4_COMPLETE__"
	cluster2 opincp1 indusdum* timedum* lnta btm lnage salesgr lnsdearn ni_ng_sc excl if treatnew==2, fcluster(cik) tcluster(qid)
	display "__TARGET_T4C5_COMPLETE__"
log close results
