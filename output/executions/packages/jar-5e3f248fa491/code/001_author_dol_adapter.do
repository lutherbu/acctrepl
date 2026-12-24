clear all
set more off

local workroot "`c(pwd)'"
local prepared "@@ACCTREPL_PREPARED@@/jar-5e3f248fa491/dol_foia_5500"
local years "1999 2000 2001 2002 2003 2004 2005 2006 2007"
local expected_rows "9500 11587 11341 10967 10565 10288 10189 9995 9737"
tempfile all
local first 1
local j 0

mkdir "import"

foreach y of local years {
    display as text "Preparing DOL source archive year `y'"
    local basedir "import/`y'_base"
    local bdir "import/`y'_b"
    local hdir "import/`y'_h"
    local basezip "`prepared'/F_5500_`y'.zip"
    local bzip "`prepared'/F_SCH_B_`y'.zip"
    local hzip "`prepared'/F_SCH_H_`y'.zip"
    local basecsv "oracle/Directories/Foia/f_5500_`y'.csv"
    local bcsv "oracle/Directories/Foia/F_SCH_B_`y'.csv"
    local hcsv "oracle/Directories/Foia/F_SCH_H_`y'.csv"

    mkdir "`basedir'"
    cd "`basedir'"
    unzipfile "`basezip'", replace
    import delimited using "`basecsv'", clear varnames(1) case(preserve) stringcols(_all)
    assert strlen(strtrim(FILING_ID)) <= 200
    rename FILING_ID FILING_ID_RAW
    gen str200 FILING_ID = regexr(strtrim(FILING_ID_RAW), "\.0+$", "")
    assert strtrim(FILING_ID) != ""

    keep if inlist(strtrim(TYPE_PLAN_ENTITY_IND), "2", "2.0")
    keep if inlist(upper(strtrim(PENSION_BENEFIT_PLAN_IND)), "Y", "YES", "1", "1.0")
    if `y' <= 2001 {
        keep if regexm(upper(strtrim(TYPE_PENSION_BNFT_CODE)), "^(..)*1[A-H](..)*$")
    }
    else {
        keep if regexm(upper(strtrim(TYPE_PENSION_BNFT_CODE)), "^(..)*1[A-I](..)*$")
    }
    gen double __part = real(strtrim(TOT_PARTCP_BOY_CNT))
    keep if !missing(__part) & __part >= 100
    keep FILING_ID FILING_ID_RAW SPONS_DFE_EIN SPONS_DFE_PN TYPE_PLAN_ENTITY_IND PENSION_BENEFIT_PLAN_IND TYPE_PENSION_BNFT_CODE TYPE_PLAN_FILING_IND TOT_PARTCP_BOY_CNT FORM_PLAN_YEAR_BEGIN_DATE FORM_TAX_PRD BUSINESS_CODE RTD_SEP_PARTCP_RCVG_CNT BENEF_RCVG_BNFT_CNT __part
    duplicates drop
    drop TOT_PARTCP_BOY_CNT
    rename __part TOT_PARTCP_BOY_CNT
    gen int source_archive_year = `y'
    gen int year = `y'
    gen byte DB = 1
    gen byte DC = 0

    gen double __num = real(strtrim(SPONS_DFE_EIN))
    replace __num = . if __num == 0
    rename SPONS_DFE_EIN SPONS_DFE_EIN_RAW
    rename __num SPONS_DFE_EIN
    gen double __num = real(strtrim(SPONS_DFE_PN))
    replace __num = . if __num == 0
    rename SPONS_DFE_PN SPONS_DFE_PN_RAW
    rename __num SPONS_DFE_PN

    local base_numeric "TYPE_PLAN_ENTITY_IND BUSINESS_CODE RTD_SEP_PARTCP_RCVG_CNT BENEF_RCVG_BNFT_CNT"
    foreach v of local base_numeric {
        gen double __num = real(strtrim(`v'))
        assert !missing(__num) if strtrim(`v') != "" & strtrim(`v') != "."
        drop `v'
        rename __num `v'
    }
    preserve
        keep FILING_ID
        duplicates drop
        isid FILING_ID
        tempfile baseids
        save `baseids'
    restore
    tempfile base bdata hdata
    save `base'
    count
    display as text "raw_DB_candidate_rows_`y'=" as result r(N)
    erase "`basecsv'"
    cd "`workroot'"

    mkdir "`bdir'"
    cd "`bdir'"
    unzipfile "`bzip'", replace
    import delimited using "`bcsv'", clear varnames(1) case(preserve) stringcols(_all)
    assert strlen(strtrim(FILING_ID)) <= 200
    gen str200 __fid = regexr(strtrim(FILING_ID), "\.0+$", "")
    drop FILING_ID
    rename __fid FILING_ID
    keep FILING_ID SCH_B_PLAN_YEAR_BEGIN_DATE SCH_B_TAX_PRD ACTRL_RPA94_INFO_CURR_LIAB_AMT ACTRL_ACCR_LIAB_GAIN_MTHD_AMT ACTRL_ACCR_LIAB_AGE_MTHD_AMT ACTRL_CURR_VALUE_AST_01_AMT ACTRL_VALUATION_INT_PRE_PRCNT ACTRL_CURR_LIAB_RPA_PRCNT ACTRL_MORTALITY_MALE_PRE_CODE ACTRL_MORTALITY_MALE_POST_CODE ACTRL_WEIGHTED_RTM_AGE ACTRL_PR_YR_CREDIT_BALANCE_AMT ACTRL_PR_YR_FNDNG_DEFN_AMT ACTRL_TOT_CHARGES_AMT ACTRL_ADDNL_FNDNG_PRT2_AMT ACTRL_TOT_EMPLR_CONTRIB_AMT
    merge m:1 FILING_ID using `baseids', keep(match) nogen
    duplicates drop
    isid FILING_ID, sort
    save `bdata'
    erase "`bcsv'"
    cd "`workroot'"

    mkdir "`hdir'"
    cd "`hdir'"
    unzipfile "`hzip'", replace
    import delimited using "`hcsv'", clear varnames(1) case(preserve) stringcols(_all)
    assert strlen(strtrim(FILING_ID)) <= 200
    gen str200 __fid = regexr(strtrim(FILING_ID), "\.0+$", "")
    drop FILING_ID
    rename __fid FILING_ID
    keep FILING_ID SCH_H_PLAN_YEAR_BEGIN_DATE SCH_H_TAX_PRD NON_INT_BEAR_CASH_EOY_AMT INT_BEAR_CASH_EOY_AMT EMPLR_CONTRIB_EOY_AMT PARTCP_CONTRIB_EOY_AMT OTHER_RECEIVABLES_EOY_AMT GOVT_SEC_EOY_AMT CORP_DEBT_PREFERRED_EOY_AMT CORP_DEBT_OTHER_EOY_AMT PREF_STOCK_EOY_AMT COMMON_STOCK_EOY_AMT JOINT_VENTURE_EOY_AMT REAL_ESTATE_EOY_AMT OTHER_LOANS_EOY_AMT PARTCP_LOANS_EOY_AMT INT_COMMON_TR_EOY_AMT INT_POOL_SEP_ACCT_EOY_AMT INT_MASTER_TR_EOY_AMT INT_103_12_INVST_EOY_AMT INT_REG_INVST_CO_EOY_AMT INS_CO_GEN_ACCT_EOY_AMT OTH_INVST_EOY_AMT EMPLR_SEC_EOY_AMT EMPLR_PROP_EOY_AMT BLDGS_USED_EOY_AMT
    rename OTHER_RECEIVABLES_EOY_AMT OTHER_RECEIVABLE_EOY_AMT
    rename GOVT_SEC_EOY_AMT GOVG_SEC_EOY_AMT
    merge m:1 FILING_ID using `baseids', keep(match) nogen
    duplicates drop
    isid FILING_ID, sort
    save `hdata'
    erase "`hcsv'"
    cd "`workroot'"

    cd "`workroot'"
    use `base', clear
    merge m:1 FILING_ID using `bdata', keep(master match) nogen
    merge m:1 FILING_ID using `hdata', keep(master match) nogen

    local b_numeric "ACTRL_RPA94_INFO_CURR_LIAB_AMT ACTRL_ACCR_LIAB_GAIN_MTHD_AMT ACTRL_ACCR_LIAB_AGE_MTHD_AMT ACTRL_CURR_VALUE_AST_01_AMT ACTRL_VALUATION_INT_PRE_PRCNT ACTRL_CURR_LIAB_RPA_PRCNT ACTRL_WEIGHTED_RTM_AGE ACTRL_PR_YR_CREDIT_BALANCE_AMT ACTRL_PR_YR_FNDNG_DEFN_AMT ACTRL_TOT_CHARGES_AMT ACTRL_ADDNL_FNDNG_PRT2_AMT ACTRL_TOT_EMPLR_CONTRIB_AMT"
    foreach v of local b_numeric {
        gen double __num = real(strtrim(`v'))
        assert !missing(__num) if strtrim(`v') != "" & strtrim(`v') != "."
        drop `v'
        rename __num `v'
    }
    local h_numeric "NON_INT_BEAR_CASH_EOY_AMT INT_BEAR_CASH_EOY_AMT EMPLR_CONTRIB_EOY_AMT PARTCP_CONTRIB_EOY_AMT OTHER_RECEIVABLE_EOY_AMT GOVG_SEC_EOY_AMT CORP_DEBT_PREFERRED_EOY_AMT CORP_DEBT_OTHER_EOY_AMT PREF_STOCK_EOY_AMT COMMON_STOCK_EOY_AMT JOINT_VENTURE_EOY_AMT REAL_ESTATE_EOY_AMT OTHER_LOANS_EOY_AMT PARTCP_LOANS_EOY_AMT INT_COMMON_TR_EOY_AMT INT_POOL_SEP_ACCT_EOY_AMT INT_MASTER_TR_EOY_AMT INT_103_12_INVST_EOY_AMT INT_REG_INVST_CO_EOY_AMT INS_CO_GEN_ACCT_EOY_AMT OTH_INVST_EOY_AMT EMPLR_SEC_EOY_AMT EMPLR_PROP_EOY_AMT BLDGS_USED_EOY_AMT"
    * The one audited malformed INT_REG amount is in a non-candidate H filing and does not join.
    foreach v of local h_numeric {
        gen double __num = real(strtrim(`v'))
        if "`v'" != "INT_REG_INVST_CO_EOY_AMT" {
            assert !missing(__num) if strtrim(`v') != "" & strtrim(`v') != "."
        }
        drop `v'
        rename __num `v'
    }

    gen double __form_start = daily(strtrim(FORM_PLAN_YEAR_BEGIN_DATE), "YMD")
    gen double __form_end = daily(strtrim(FORM_TAX_PRD), "YMD")
    gen double __b_start = daily(strtrim(SCH_B_PLAN_YEAR_BEGIN_DATE), "YMD")
    gen double __b_end = daily(strtrim(SCH_B_TAX_PRD), "YMD")
    gen double __h_start = daily(strtrim(SCH_H_PLAN_YEAR_BEGIN_DATE), "YMD")
    gen double __h_end = daily(strtrim(SCH_H_TAX_PRD), "YMD")
    assert strlen(strtrim(FORM_PLAN_YEAR_BEGIN_DATE)) == 8 if strtrim(FORM_PLAN_YEAR_BEGIN_DATE) != "" & strtrim(FORM_PLAN_YEAR_BEGIN_DATE) != "."
    assert strlen(strtrim(FORM_TAX_PRD)) == 8 if strtrim(FORM_TAX_PRD) != "" & strtrim(FORM_TAX_PRD) != "."
    assert strlen(strtrim(SCH_B_PLAN_YEAR_BEGIN_DATE)) == 8 if strtrim(SCH_B_PLAN_YEAR_BEGIN_DATE) != "" & strtrim(SCH_B_PLAN_YEAR_BEGIN_DATE) != "."
    assert strlen(strtrim(SCH_B_TAX_PRD)) == 8 if strtrim(SCH_B_TAX_PRD) != "" & strtrim(SCH_B_TAX_PRD) != "."
    assert strlen(strtrim(SCH_H_PLAN_YEAR_BEGIN_DATE)) == 8 if strtrim(SCH_H_PLAN_YEAR_BEGIN_DATE) != "" & strtrim(SCH_H_PLAN_YEAR_BEGIN_DATE) != "."
    assert strlen(strtrim(SCH_H_TAX_PRD)) == 8 if strtrim(SCH_H_TAX_PRD) != "" & strtrim(SCH_H_TAX_PRD) != "."
    assert !missing(__form_start) if strtrim(FORM_PLAN_YEAR_BEGIN_DATE) != "" & strtrim(FORM_PLAN_YEAR_BEGIN_DATE) != "."
    assert !missing(__form_end) if strtrim(FORM_TAX_PRD) != "" & strtrim(FORM_TAX_PRD) != "."
    assert !missing(__b_start) if strtrim(SCH_B_PLAN_YEAR_BEGIN_DATE) != "" & strtrim(SCH_B_PLAN_YEAR_BEGIN_DATE) != "."
    assert !missing(__b_end) if strtrim(SCH_B_TAX_PRD) != "" & strtrim(SCH_B_TAX_PRD) != "."
    assert !missing(__h_start) if strtrim(SCH_H_PLAN_YEAR_BEGIN_DATE) != "" & strtrim(SCH_H_PLAN_YEAR_BEGIN_DATE) != "."
    assert !missing(__h_end) if strtrim(SCH_H_TAX_PRD) != "" & strtrim(SCH_H_TAX_PRD) != "."
    gen byte __b_coherent = !missing(__b_start, __form_start) & __b_start == __form_start & (missing(__b_end) | __b_end == __form_end)
    gen byte __h_coherent = !missing(__h_start, __form_start) & __h_start == __form_start & (missing(__h_end) | __h_end == __form_end)
    gen byte __coherent = __b_coherent + __h_coherent

    local b_required "ACTRL_RPA94_INFO_CURR_LIAB_AMT ACTRL_ACCR_LIAB_GAIN_MTHD_AMT ACTRL_ACCR_LIAB_AGE_MTHD_AMT ACTRL_CURR_VALUE_AST_01_AMT ACTRL_VALUATION_INT_PRE_PRCNT ACTRL_CURR_LIAB_RPA_PRCNT ACTRL_MORTALITY_MALE_PRE_CODE ACTRL_MORTALITY_MALE_POST_CODE ACTRL_WEIGHTED_RTM_AGE ACTRL_PR_YR_CREDIT_BALANCE_AMT ACTRL_PR_YR_FNDNG_DEFN_AMT ACTRL_TOT_CHARGES_AMT ACTRL_ADDNL_FNDNG_PRT2_AMT ACTRL_TOT_EMPLR_CONTRIB_AMT"
    local h_required "NON_INT_BEAR_CASH_EOY_AMT INT_BEAR_CASH_EOY_AMT EMPLR_CONTRIB_EOY_AMT PARTCP_CONTRIB_EOY_AMT OTHER_RECEIVABLE_EOY_AMT GOVG_SEC_EOY_AMT CORP_DEBT_PREFERRED_EOY_AMT CORP_DEBT_OTHER_EOY_AMT PREF_STOCK_EOY_AMT COMMON_STOCK_EOY_AMT JOINT_VENTURE_EOY_AMT REAL_ESTATE_EOY_AMT OTHER_LOANS_EOY_AMT PARTCP_LOANS_EOY_AMT INT_COMMON_TR_EOY_AMT INT_POOL_SEP_ACCT_EOY_AMT INT_MASTER_TR_EOY_AMT INT_103_12_INVST_EOY_AMT INT_REG_INVST_CO_EOY_AMT INS_CO_GEN_ACCT_EOY_AMT OTH_INVST_EOY_AMT EMPLR_SEC_EOY_AMT EMPLR_PROP_EOY_AMT BLDGS_USED_EOY_AMT"
    gen int __b_complete = 0
    foreach v of local b_required {
        replace __b_complete = __b_complete + !missing(`v')
    }
    gen int __h_complete = 0
    foreach v of local h_required {
        replace __h_complete = __h_complete + !missing(`v')
    }
    gen byte __status_rank = -1
    replace __status_rank = 3 if strtrim(TYPE_PLAN_FILING_IND) == "2"
    replace __status_rank = 2 if strtrim(TYPE_PLAN_FILING_IND) == "3"
    replace __status_rank = 1 if strtrim(TYPE_PLAN_FILING_IND) == "1"
    replace __status_rank = 0 if strtrim(TYPE_PLAN_FILING_IND) == "4"

    if `first' == 1 {
        save `all', replace
        local first 0
    }
    else {
        append using `all'
        save `all', replace
    }
}

use `all', clear
count
if r(N) != 127811 {
    display as error "DOL raw DB candidate count differs from the accepted 127,811-row diagnostic."
    exit 459
}

gen byte __valid_period = !missing(SPONS_DFE_EIN, SPONS_DFE_PN, __form_start, __form_end) & SPONS_DFE_EIN > 0 & SPONS_DFE_PN > 0
count if missing(SPONS_DFE_EIN) | missing(SPONS_DFE_PN)
display as text "raw_DB_rows_without_valid_EIN_or_PN=" as result r(N)
count if missing(__form_start) | missing(__form_end)
display as text "raw_DB_rows_without_complete_actual_dates=" as result r(N)
keep if __valid_period
egen long __period_id = group(SPONS_DFE_EIN SPONS_DFE_PN __form_start __form_end)
gsort __period_id -__coherent -__b_complete -__h_complete -__status_rank FILING_ID
by __period_id: gen byte __keep_period = (_n == 1)
by __period_id: gen byte __same_best = (__coherent == __coherent[1] & __b_complete == __b_complete[1] & __h_complete == __h_complete[1] & __status_rank == __status_rank[1] & FILING_ID == FILING_ID[1])
by __period_id: egen int __best_count = total(__same_best)
assert __best_count == 1
keep if __keep_period
isid __period_id
count
display as text "selected_valid_plan_period_rows=" as result r(N)
local period_n = r(N)
if `period_n' != 94169 {
    display as error "Selected valid plan-period count differs from the accepted handoff."
    exit 459
}
local j = 0
foreach y of local years {
    local j = `j' + 1
    local expected : word `j' of `expected_rows'
    count if source_archive_year == `y'
    if r(N) != `expected' {
        display as error "Selected archive-year count differs from the accepted handoff for `y'."
        exit 459
    }
}
save raw5500_all, replace
display as text "Saved the selected raw5500_all.dta handoff in the attempt work directory."
