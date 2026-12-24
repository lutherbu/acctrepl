*********************************************************************************************************************
***** DATA PREPARATION PENSION FUNDS ********************************************************************************
*********************************************************************************************************************
*** This file loads the raw file raw5500_all.dta, performs the main sample cleaning steps and defines most variables
*** which are used for this study
*********************************************************************************************************************

clear all

set memory 2000m

cd "."

use raw5500_all

set type double

*********************************
*** clean dataset from duplicates
*********************************
 
*** generate ID number of plan

gen str3 PIN = string(SPONS_DFE_PN, "%03.0f")
gen str9 EIN = string(SPONS_DFE_EIN, "%09.0f")

gen ID = EIN + PIN

*** generate number of plans

sort ID

egen plans = group(ID)

summ plans
drop plans

*** focus on DB plans only

drop if DC == 1

summ DB

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

*** drop multi-employer plans

drop if TYPE_PLAN_ENTITY_IND != 2

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

*** set time parameter and compute sample

sort ID year

egen id = group(ID)

sort id year

* Omitted: repeated plan/archive-year keys exist; this scoped pooled OLS uses no time operators.

*** drop small plans

gen participants = TOT_PARTCP_BOY_CNT 
drop if participants < 100

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

*** generate current-liability variable (RPA)

gen liab = (ACTRL_RPA94_INFO_CURR_LIAB_AMT/1000000)
drop if liab ==.
drop if liab == 0

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

**** prepare actuarial accrued liabilities
*** background: the accrued liability can be computed using the (a) immediate gain method or (b) the entry age normal method
*** plans thus only report one of the two numbers, but there are few cases/typos where both / no values contain an entry; these cases are dropped

gen dum_gain = 1 if ACTRL_ACCR_LIAB_GAIN_MTHD_AMT !=0
replace dum_gain = 0 if dum_gain ==.

gen dum_age = 1 if ACTRL_ACCR_LIAB_AGE_MTHD_AMT !=0
replace dum_age = 0 if dum_age ==.

summ dum_gain dum_age

*** make sure plans use only one method (only affects few plans)

gen dum_both = dum_gain + dum_age

drop if dum_both !=1
drop dum_both

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

*** double check that accrued liability is only reported once

summ ACTRL_ACCR_LIAB_GAIN_MTHD_AMT if ACTRL_ACCR_LIAB_AGE_MTHD_AMT ==0
summ ACTRL_ACCR_LIAB_GAIN_MTHD_AMT if ACTRL_ACCR_LIAB_AGE_MTHD_AMT !=0

summ ACTRL_ACCR_LIAB_AGE_MTHD_AMT if ACTRL_ACCR_LIAB_GAIN_MTHD_AMT ==0
summ ACTRL_ACCR_LIAB_AGE_MTHD_AMT if ACTRL_ACCR_LIAB_GAIN_MTHD_AMT !=0

*** generate accrued liability

gen accr_liab = (ACTRL_ACCR_LIAB_GAIN_MTHD_AMT + ACTRL_ACCR_LIAB_AGE_MTHD_AMT)/1000000

drop if accr_liab ==.

drop if accr_liab <= 0

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

*** generate log of liabilities

gen log_AL = log(accr_liab)

gen log_CL = log(liab)

*** generate difference in pension liabilities

gen diff_liab = (liab - accr_liab)/accr_liab
replace diff_liab = diff_liab*100

*** generate asset variable

gen asset = ACTRL_CURR_VALUE_AST_01_AMT/1000000
drop if asset ==.
drop if asset == 0
drop if asset < 0

*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans

*** generate funding variable

gen funding = asset - liab  

gen relfunding = (funding / liab)
replace relfunding = relfunding*100

*** generate beginning of period FSA variable

gen FSAp = ACTRL_PR_YR_CREDIT_BALANCE_AMT/1000000
replace FSAp = 0 if FSAp <0
replace FSAp = 0 if FSAp ==.

gen FSAn = ACTRL_PR_YR_FNDNG_DEFN_AMT/1000000
replace FSAn = 0 if FSAn <0
replace FSAn = 0 if FSAn ==.

gen FSA = FSAp - FSAn
gen FSA_asset = FSA/asset
replace FSA_asset = FSA_asset*100

*** required cash contributions: MFC, AFR and MPC

gen MPC = ACTRL_TOT_CHARGES_AMT/1000000
gen MPC_asset = MPC/asset
replace MPC_asset= MPC_asset*100

gen MFC =  ACTRL_TOT_CHARGES_AMT/1000000  - ACTRL_ADDNL_FNDNG_PRT2_AMT/1000000 
gen MFC_asset = MFC/asset
replace MFC_asset= MFC_asset*100

gen AFR = ACTRL_ADDNL_FNDNG_PRT2_AMT/1000000
replace AFR = 0 if AFR <0
gen AFR_asset = AFR/asset
replace AFR_asset = AFR_asset*100

*** actual cash contributions

gen tot_contr =  ACTRL_TOT_EMPLR_CONTRIB_AMT/1000000
gen tot_contr_asset = tot_contr/asset
replace tot_contr_asset = tot_contr_asset*100

gen excess = (tot_contr - MPC)/asset

*** generate interest rate variables (in basis points)

** AL interest rate
gen interest = ACTRL_VALUATION_INT_PRE_PRCNT

** CL interest rate
gen interest_RPA = ACTRL_CURR_LIAB_RPA_PRCNT

gen D_interest = (interest - interest_RPA)

drop if D_interest ==.

sort ID
egen plans = group(ID)
summ plans
drop plans

*** use information on (pre-retirement) mortality tables
** comment: we focus on tables for males as they account for a larger fraction of the workforce

gen mortality_m = ACTRL_MORTALITY_MALE_PRE_CODE if ACTRL_MORTALITY_MALE_PRE_CODE != ""

drop if mortality_m == ""

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans

*** check that the retirement mortality table coincides with the pre-retirement table

gen ind = 1 if ACTRL_MORTALITY_MALE_PRE_CODE == ACTRL_MORTALITY_MALE_POST_CODE  
replace ind = 0 if ACTRL_MORTALITY_MALE_PRE_CODE != ACTRL_MORTALITY_MALE_POST_CODE 

*** drop cases where different tables are being used

drop if ind == 0

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans

*****************************************************************************************************************************************************
*** construct mortality table dummies
*****************************************************************************************************************************************************

quietly: tabulate mortality_m, sort

replace mortality_m = "A" if mortality_m == "9" & year != 2007

gen m_none =  1 if mortality_m == "0" 
replace m_none = 0 if m_none ==.

gen m_1951 = 1 if mortality_m == "1" 
replace m_1951 = 0 if m_1951 ==.

gen m_1971 = 1 if mortality_m == "2" 
replace m_1971 = 0 if m_1971 ==.

gen m_1971b = 1 if mortality_m == "3" 
replace m_1971b = 0 if m_1971b ==.

gen m_1984 = 1 if mortality_m == "4" 
replace m_1984 = 0 if m_1984 ==.

gen m_1983a = 1 if mortality_m == "5" 
replace m_1983a = 0 if m_1983a ==.

gen m_1983b = 1 if mortality_m == "6" 
replace m_1983b = 0 if m_1983b ==.

gen m_1983c = 1 if mortality_m == "7" 
replace m_1983c = 0 if m_1983c ==.

gen m_1983 = m_1983b + m_1983c

gen m_1994 = 1 if mortality_m == "8" 
replace m_1994 = 0 if m_1994 ==.

gen m_2007 = 1 if mortality_m == "9" 
replace m_2007 = 0 if m_2007 ==.

gen m_oth = 1 if mortality_m == "A" 
replace m_oth = 0 if m_oth ==.

gen m_var = 1 - (m_1951 + m_1971 + m_1971b + m_none + m_1984 + m_1983a + m_1983b + m_1983c + m_1994 + m_2007 + m_oth) 

*** drop other tables

drop if m_oth == 1

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans

*** drop cases where no tables are used

drop if m_none == 1

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans

*** drop variations of tables / we don't know life expectancy

drop if m_var == 1

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans

*** average retirement age

gen retmt = ACTRL_WEIGHTED_RTM_AGE

drop if retmt ==. 

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans

summ retmt

*centile retmt, centile(1 99)
*drop if retmt < r(c_1)
*drop if retmt > r(c_2)

drop if retmt < 56
drop if retmt > 65

*** generate number of plans
sort ID
egen plans = group(ID)
summ plans
drop plans


*** create cross-sectional longevity index based on mandated life expectancy
*** note: the numbers come from a separate computation in Excel

*** CL life expectancy assumptions

gen long_GM83 = 23.47488295 if retmt == 56
replace long_GM83  = 22.63127472 if retmt == 57
replace long_GM83  = 21.7940011 if retmt == 58
replace long_GM83  = 20.96353764 if retmt == 59
replace long_GM83  = 20.14078196 if retmt == 60
replace long_GM83  = 19.32693604 if retmt == 61
replace long_GM83  = 18.52341974 if retmt == 62
replace long_GM83  = 17.73196268 if retmt == 63
replace long_GM83  = 16.9544361 if retmt == 64
replace long_GM83  = 16.19286677 if retmt == 65

** in year 2007, master table is RP2000

replace long_GM83  = 24.46744037 if year==2007 & retmt == 56
replace long_GM83  = 23.61820224 if year==2007 & retmt == 57
replace long_GM83  = 22.77138505 if year==2007 & retmt == 58
replace long_GM83  = 21.92948384 if year==2007 & retmt == 59
replace long_GM83  = 21.0948639  if year==2007 & retmt == 60
replace long_GM83  = 20.26918615 if year==2007 & retmt == 61
replace long_GM83  = 19.45328617 if year==2007 & retmt == 62
replace long_GM83  = 18.64809706 if year==2007 & retmt == 63
replace long_GM83  = 17.85457349 if year==2007 & retmt == 64
replace long_GM83  = 17.07357095 if year==2007 & retmt == 65

*** AL life expectancy assumptions

gen long_index_cs  = 20.2357447 if m_1951 == 1 & retmt == 56
replace long_index_cs  = 20.66137352 if m_1984 == 1 & retmt == 56
replace long_index_cs  = 21.40249131 if m_1971 == 1 & retmt == 56
replace long_index_cs  = 23.4105909 if m_1971b == 1 & retmt == 56
replace long_index_cs  = 23.47488295 if m_1983 ==1 & retmt == 56
replace long_index_cs  = 24.11367631 if m_1994 ==1 & retmt == 56
replace long_index_cs  = 24.44261395 if m_1983a ==1 & retmt == 56
replace long_index_cs  = 26.13135926 if m_2007 ==1 & retmt == 56

replace long_index_cs  = 19.46797433 if m_1951 == 1 & retmt == 57
replace long_index_cs  = 19.88724822 if m_1984 == 1 & retmt == 57
replace long_index_cs  = 20.60257435 if m_1971 == 1 & retmt == 57
replace long_index_cs  = 22.62603673 if m_1971b == 1 & retmt == 57
replace long_index_cs  = 22.63127472 if m_1983 ==1 & retmt == 57
replace long_index_cs  = 23.24269593 if m_1994 ==1 & retmt == 57
replace long_index_cs  = 23.61948029 if m_1983a ==1 & retmt == 57
replace long_index_cs  = 25.21051502 if m_2007 ==1 & retmt == 57

replace long_index_cs  = 18.71037249 if m_1951 == 1 & retmt == 58
replace long_index_cs  = 19.12600299 if m_1984 == 1 & retmt == 58
replace long_index_cs  = 19.81150101 if m_1971 == 1 & retmt == 58
replace long_index_cs  = 21.85112027 if m_1971b == 1 & retmt == 58
replace long_index_cs  = 21.7940011 if m_1983 ==1 & retmt == 58
replace long_index_cs  = 22.38301742 if m_1994 ==1 & retmt == 58
replace long_index_cs  = 22.80175413 if m_1983a ==1 & retmt == 58
replace long_index_cs  = 24.2981478 if m_2007 ==1 & retmt == 58

replace long_index_cs  = 17.96261318 if m_1951 == 1 & retmt == 59
replace long_index_cs  = 18.37697355 if m_1984 == 1 & retmt == 59
replace long_index_cs  = 19.02960336 if m_1971 == 1 & retmt == 59
replace long_index_cs  = 21.08551382 if m_1971b == 1 & retmt == 59
replace long_index_cs  = 20.96353764 if m_1983 ==1 & retmt == 59
replace long_index_cs  = 21.53567408 if m_1994 ==1 & retmt == 59
replace long_index_cs  = 21.98902271 if m_1983a ==1 & retmt == 59
replace long_index_cs  = 23.39548579 if m_2007 ==1 & retmt == 59

replace long_index_cs  = 17.22466564 if m_1951 == 1 & retmt == 60
replace long_index_cs  = 17.64096693 if m_1984 == 1 & retmt == 60
replace long_index_cs  = 18.25925066 if m_1971 == 1 & retmt == 60
replace long_index_cs  = 20.32889788 if m_1971b == 1 & retmt == 60
replace long_index_cs  = 20.14078196 if m_1983 ==1 & retmt == 60
replace long_index_cs  = 20.70110157 if m_1994 ==1 & retmt == 60
replace long_index_cs  = 21.18135726 if m_1983a ==1 & retmt == 60
replace long_index_cs  = 22.50192601 if m_2007 ==1 & retmt == 60

replace long_index_cs  = 16.49682881 if m_1951 == 1 & retmt == 61
replace long_index_cs  = 16.91887069 if m_1984 == 1 & retmt == 61
replace long_index_cs  = 17.50197812 if m_1971 == 1 & retmt == 61
replace long_index_cs  = 19.58099448 if m_1971b == 1 & retmt == 61
replace long_index_cs  = 19.32693604 if m_1983 ==1 & retmt == 61
replace long_index_cs  = 19.88016991 if m_1994 ==1 & retmt == 61
replace long_index_cs  = 20.37945933 if m_1983a ==1 & retmt == 61
replace long_index_cs  = 21.61902471 if m_2007 ==1 & retmt == 61

replace long_index_cs  = 15.77983756 if m_1951 == 1 & retmt == 62
replace long_index_cs  = 16.2116407 if m_1984 == 1 & retmt == 62
replace long_index_cs  = 16.75840955 if m_1971 == 1 & retmt == 62
replace long_index_cs  = 18.84157387 if m_1971b == 1 & retmt == 62
replace long_index_cs  = 18.52341974 if m_1983 ==1 & retmt == 62
replace long_index_cs  = 19.07414639 if m_1994 ==1 & retmt == 62
replace long_index_cs  = 19.58450155 if m_1983a ==1 & retmt == 62
replace long_index_cs  = 20.75017828 if m_2007 ==1 & retmt == 62

replace long_index_cs  = 15.07485945 if m_1951 == 1 & retmt == 63
replace long_index_cs  = 15.52032294 if m_1984 == 1 & retmt == 63
replace long_index_cs  = 16.02853317 if m_1971 == 1 & retmt == 63
replace long_index_cs  = 18.11051616 if m_1971b == 1 & retmt == 63
replace long_index_cs  = 17.73196268 if m_1983 ==1 & retmt == 63
replace long_index_cs  = 18.28456023 if m_1994 ==1 & retmt == 63
replace long_index_cs  = 18.79806325 if m_1983a ==1 & retmt == 63
replace long_index_cs  = 19.89495945 if m_2007 ==1 & retmt == 63

replace long_index_cs  = 14.38357708 if m_1951 == 1 & retmt == 64
replace long_index_cs  = 14.84542349 if m_1984 == 1 & retmt == 64
replace long_index_cs  = 15.3125842 if m_1971 == 1 & retmt == 64
replace long_index_cs  = 17.38786026 if m_1971b == 1 & retmt == 64
replace long_index_cs  = 16.9544361 if m_1983 ==1 & retmt == 64
replace long_index_cs  = 17.51291706 if m_1994 ==1 & retmt == 64
replace long_index_cs  = 18.02193238 if m_1983a ==1 & retmt == 64
replace long_index_cs  = 19.05740437 if m_2007 ==1 & retmt == 64

replace long_index_cs  = 13.70814164 if m_1951 == 1 & retmt == 65
replace long_index_cs  = 14.18809734 if m_1984 == 1 & retmt == 65
replace long_index_cs  = 14.61210238 if m_1971 == 1 & retmt == 65
replace long_index_cs  = 16.67391253 if m_1971b == 1 & retmt == 65
replace long_index_cs  = 16.19286677 if m_1983 ==1 & retmt == 65
replace long_index_cs  = 16.76003012 if m_1994 ==1 & retmt == 65
replace long_index_cs  = 17.25782346 if m_1983a ==1 & retmt == 65
replace long_index_cs  = 18.23356459 if m_2007 ==1 & retmt == 65

*** compute difference in life expectancy

gen LE = (long_index_cs -long_GM83)

**** create industry dummmies

tostring BUSINESS_CODE, generate(NAICS)

gen agr = 1 if substr(NAICS, 1,2) == "11"
replace agr = 0 if agr ==.

gen min = 1 if substr(NAICS, 1,2) == "21"
replace min = 0 if min ==.

gen util = 1 if substr(NAICS, 1,2) == "22"
replace util = 0 if util ==.

gen cstrc = 1 if substr(NAICS, 1,2) == "23"
replace cstrc = 0 if cstrc ==.

gen man = 1 if substr(NAICS, 1,2) == "31"
replace man = 1 if substr(NAICS, 1,2) == "32"
replace man = 1 if substr(NAICS, 1,2) == "33"
replace man = 0 if man ==.

gen whle = 1 if substr(NAICS, 1,2) == "42"
replace whle = 0 if whle ==.

gen retl = 1 if substr(NAICS, 1,2) == "44"
replace retl = 1 if substr(NAICS, 1,2) == "45"
replace retl = 0 if retl ==.

gen trans = 1 if substr(NAICS, 1,2) == "48"
replace trans = 1 if substr(NAICS, 1,2) == "49"
replace trans = 0 if trans ==.

gen inf = 1 if substr(NAICS, 1,2) == "51"
replace inf = 0 if inf ==.

gen fin = 1 if substr(NAICS, 1,2) == "52"
replace fin = 0 if fin ==.

gen real = 1 if substr(NAICS, 1,2) == "53"
replace real = 0 if real ==.

gen prof = 1 if substr(NAICS, 1,2) == "54"
replace prof = 0 if prof ==.

gen hldg = 1 if substr(NAICS, 1,2) == "55"
replace hldg = 0 if hldg ==.

gen admin = 1 if substr(NAICS, 1,2) == "56"
replace admin = 0 if admin ==.

gen edu = 1 if substr(NAICS, 1,2) == "61"
replace edu = 0 if edu ==.

gen hlth = 1 if substr(NAICS, 1,2) == "62"
replace hlth = 0 if hlth ==.

gen arts = 1 if substr(NAICS, 1,2) == "71"
replace arts = 0 if arts ==.

gen accom = 1 if substr(NAICS, 1,2) == "72"
replace accom = 0 if accom ==.

gen oth = 1 if substr(NAICS, 1,2) == "81"
replace oth = 1 if substr(NAICS, 1,2) == "92"
replace oth = 0 if oth ==.

gen test = agr + min + util + cstrc + man + whle + retl + trans + inf + fin + real + prof + hldg + admin + edu + hlth + arts + accom + oth

summ test if test == 0

*** industry classification: visual inspection suggests that if test == 0, then missing or unclassified numbers

gen industry = "agr" if agr ==1
replace industry = "min" if min == 1
replace industry = "util" if util == 1
replace industry = "cstrc" if cstrc == 1
replace industry = "man" if man == 1
replace industry = "whle" if whle == 1
replace industry = "retl" if retl == 1
replace industry = "trans" if trans == 1
replace industry = "inf" if inf == 1
replace industry = "fin" if fin == 1
replace industry = "real" if real == 1
replace industry = "prof" if prof == 1
replace industry = "hldg" if hldg == 1
replace industry = "admin" if admin == 1
replace industry = "edu" if edu == 1
replace industry = "hlth" if hlth == 1
replace industry = "arts" if arts == 1
replace industry = "accom" if accom == 1
replace industry = "oth" if oth == 1

*** size

gen size = log(asset) 

*** compute "duration" proxy
** intuition: if none of the current plan participants is in retirement, the measure is 1 ( = long term promise)
** intuition ctd: if all of the current plan participants are already in retirement, the measure is 0 ( = short term promise)

replace RTD_SEP_PARTCP_RCVG_CNT= 0 if RTD_SEP_PARTCP_RCVG_CNT ==.
replace BENEF_RCVG_BNFT_CNT = 0 if BENEF_RCVG_BNFT_CNT ==.

gen part_ret = RTD_SEP_PARTCP_RCVG_CNT + BENEF_RCVG_BNFT_CNT

gen duration = (1 - part_ret/participants)
replace duration = duration*100

*** active participants

gen part_act = participants - part_ret

gen rel_part_act = (part_act/asset)
replace rel_part_act = rel_part_act*100

*** time dummies

sort year
quietly: tabulate year, gen(d)

*** generate investment variables

gen cash = NON_INT_BEAR_CASH_EOY_AMT
replace cash = 0 if cash ==.
 
gen cash_inv = INT_BEAR_CASH_EOY_AMT
replace cash_inv = 0 if cash_inv ==.

gen AR = EMPLR_CONTRIB_EOY_AMT + PARTCP_CONTRIB_EOY_AMT + OTHER_RECEIVABLE_EOY_AMT
replace AR = 0 if AR ==.

gen US_treas = GOVG_SEC_EOY_AMT
replace US_treas = 0 if US_treas ==.

gen debt_corp = CORP_DEBT_PREFERRED_EOY_AMT + CORP_DEBT_OTHER_EOY_AMT
replace debt_corp = 0 if debt_corp ==.

gen equity = PREF_STOCK_EOY_AMT + COMMON_STOCK_EOY_AMT
replace equity = 0 if equity ==.

gen JV = JOINT_VENTURE_EOY_AMT
replace JV = 0 if JV ==.

gen RE = REAL_ESTATE_EOY_AMT
replace RE = 0 if RE ==.

gen loans = OTHER_LOANS_EOY_AMT + PARTCP_LOANS_EOY_AMT
replace loans = 0 if loans ==.

gen com_trust = INT_COMMON_TR_EOY_AMT 
replace com_trust = 0 if com_trust ==.

gen pool_trust = INT_POOL_SEP_ACCT_EOY_AMT 
replace pool_trust = 0 if pool_trust ==.

gen master_trust = INT_MASTER_TR_EOY_AMT
replace master_trust = 0 if master_trust ==.

gen inv = INT_103_12_INVST_EOY_AMT
replace inv = 0 if inv ==.

gen funds = INT_REG_INVST_CO_EOY_AMT
replace funds = 0 if funds ==.

gen insurance = INS_CO_GEN_ACCT_EOY_AMT
replace insurance = 0 if insurance ==.

gen other = OTH_INVST_EOY_AMT
replace other = 0 if other ==.

gen employer = EMPLR_SEC_EOY_AMT + EMPLR_PROP_EOY_AMT
replace employer = 0 if employer ==.

gen buildings = BLDGS_USED_EOY_AMT
replace buildings = 0 if buildings ==.

gen impl_TA = cash + cash_inv + AR + US_treas + debt_corp + equity + JV + RE + loans +  com_trust +  pool_trust + master_trust + inv + funds + insurance + other + employer + buildings

*** drop negative values 

drop if cash < 0
drop if cash_inv < 0
drop if AR < 0
drop if US_treas < 0
drop if debt_corp < 0
drop if equity < 0
drop if JV < 0
drop if RE < 0
drop if loans < 0
drop if com_trust < 0
drop if pool_trust < 0
drop if master_trust < 0
drop if inv < 0
drop if funds < 0
drop if insurance < 0
drop if other < 0
drop if employer < 0
drop if buildings < 0


*** generate number of plans

sort ID
egen plans = group(ID)
summ plans
drop plans


***

gen rel_cash = cash/impl_TA
gen rel_cash_inv = cash_inv/impl_TA
gen rel_AR = AR/impl_TA
gen rel_US_treas = US_treas/impl_TA
gen rel_debt_corp = debt_corp/impl_TA
gen rel_equity = equity/impl_TA
gen rel_JV = JV/impl_TA
gen rel_RE = RE/impl_TA
gen rel_loans = loans/impl_TA
gen rel_com_trust = com_trust/impl_TA
gen rel_master_trust = master_trust/impl_TA
gen rel_pool_trust = pool_trust/impl_TA
gen rel_inv = inv/impl_TA
gen rel_funds = funds/impl_TA
gen rel_insurance = insurance/impl_TA
gen rel_other = other/impl_TA
gen rel_employer = employer/impl_TA
gen rel_buildings = buildings/impl_TA

*** define risky assets

gen risky = 1 - rel_cash - rel_cash_inv - rel_AR - rel_US_trea - rel_debt_corp
replace risky = risky*100

drop if risky ==.

sort ID
egen plans = group(ID)
summ plans
drop plans

gen fyear = year

**** winsorize data (all variables)

centile relfunding, centile(0.5 99.5)
replace relfunding = r(c_1) if relfunding < r(c_1)
replace relfunding = r(c_2) if relfunding > r(c_2)

centile diff_liab, centile(.5 99.5)
replace diff_liab = r(c_1) if diff_liab < r(c_1)
replace diff_liab = r(c_2) if diff_liab > r(c_2)

centile D_interest, centile(.5 99.5)
replace D_interest = r(c_1) if D_interest < r(c_1)
replace D_interest = r(c_2) if D_interest > r(c_2)

centile interest, centile(.5 99.5)
replace interest = r(c_1) if interest < r(c_1)
replace interest = r(c_2) if interest > r(c_2)

centile interest_RPA, centile(0.5 99.5)
replace interest_RPA = r(c_1) if interest_RPA < r(c_1)
replace interest_RPA = r(c_2) if interest_RPA > r(c_2)

centile duration, centile(0.5 99.5)
replace duration = r(c_1) if duration < r(c_1)
replace duration = r(c_2) if duration > r(c_2)

centile size, centile(0.5 99.5)
replace size = r(c_1) if size < r(c_1)
replace size = r(c_2) if size > r(c_2)

centile rel_part_act, centile(0.5 99.5)
replace rel_part_act = r(c_1) if rel_part_act < r(c_1)
replace rel_part_act = r(c_2) if rel_part_act > r(c_2)

centile MFC_asset, centile(0.5 99.5)
replace MFC_asset = r(c_1) if MFC_asset < r(c_1) & MFC_asset !=.
replace MFC_asset = r(c_2) if MFC_asset > r(c_2) & MFC_asset !=.

centile AFR_asset, centile(0.5 99.5)
replace AFR_asset = r(c_1) if AFR_asset < r(c_1) & AFR_asset !=.
replace AFR_asset = r(c_2) if AFR_asset > r(c_2) & AFR_asset !=.

centile MPC_asset, centile(0.5 99.5)
replace MPC_asset = r(c_1) if MPC_asset < r(c_1) & MPC_asset !=.
replace MPC_asset = r(c_2) if MPC_asset > r(c_2) & MPC_asset !=.

centile FSA_asset, centile(0.5 99.5)
replace FSA_asset = r(c_1) if FSA_asset < r(c_1) & FSA_asset !=.
replace FSA_asset = r(c_2) if FSA_asset > r(c_2) & FSA_asset !=.

centile tot_contr_asset, centile(0.5 99.5)
replace tot_contr_asset = r(c_1) if tot_contr_asset < r(c_1) & tot_contr_asset !=.
replace tot_contr_asset = r(c_2) if tot_contr_asset > r(c_2) & tot_contr_asset !=.

centile excess, centile(0.5 99.5)
replace excess = r(c_1) if excess < r(c_1)
replace excess = r(c_2) if excess > r(c_2)


*** generate number of plans
sort id

egen plans = group(id)

summ plans

*** make ready for Compustat merge

summ fyear
sort EIN fyear

*** define manipulation

gen manip = 1 if diff_liab > 0
replace manip = 0 if manip == .


cd "."

save longevity, replace

***************** end of code

