# Campbell et al. (2014), Table 5

## Scope and source choices

The four baseline fits are the original-period Table 5 comparisons: future market beta and future abnormal-return volatility, each crossed with the risk-factor key-word count and all-word count. The estimation unit is a Compustat firm-year for fiscal years 2005–2008. The paper identifies the regression and firm-clustered Huber–White errors, but not the estimator. I use OLS with Fama–French 48-industry and fiscal-year indicators, clustering by GVKEY. There are no firm fixed effects.

The text sources are the assigned PDF and the 15,832 assigned SEC observation paths. Each SEC filing is identified by CIK and accession in its EDGAR URL; whole-submission CIK headers are checked against that target. Each standalone HTML primary is paired to its separate index reference by CIK and accession, then its filename is checked against the index links. The input-list audit checks all 15,854 rows by ID and ordinal, all resolved files, and public-file lengths recorded in the frozen preparation. It preserves the target CIK for multiregistrant submissions and repeated accessions across issuers.

Appendix 1 (pp. 44–48) supports selecting the primary machine-readable 10-K HTML, using emphasized Item headings, and respecting filing order; 32 non-HTML submissions are excluded from HTML parsing. Item 1A and Item 7 measures are extracted independently; the main sample requires both headings in the correct order. Item 7A is supplemental: its absence does not remove an otherwise ordered Item 1A/Item 7 observation. Its presence and order are reported separately, as are headings that are present but not emphasized. Item headings are matched with a standalone suffix, so the first letter of “Management” cannot be mistaken for a section suffix. TOC candidates are screened by the following item boundary and substantive body length. Item 1B, Item 2, Item 7A, and Item 8 are treated as boundaries when they appear in the source. Counts are not imputed for a missing section; an observed zero keyword count is distinct from a missing section.

The Appendix 3 dictionary is reconstructed from the assigned PDF (Table 9, pp. 49–57). The helper checks the extracted 382 rows and 380 normalized source entries, then expands each printed pipe alternative in place. The resulting 461 alternatives and 459 distinct phrases match the checked digest recorded in the helper. Punctuation is literal, dotted upper-case abbreviations retain source case, and word boundaries are enforced. Repeated patterns across categories count once in the total keyword measure and once in each applicable category. Nested matches use one longest leftmost phrase occurrence; the source does not specify a rule for overlapping terms. The helper records the rule, the number of candidate overlaps suppressed, and the final section measures. It has no dependency on the campaign directory.

Table 2 reports MD&A word, keyword, and FOG statistics for 8,099 observations, while Table 5 reports 9,076 observations for every fit despite including MD&A controls. The paper does not provide a complete imputation rule. The primary estimates use complete observations on the extracted Item 1A and Item 7 measures and all regression variables, with no substitution of zero for an absent section. This can produce fewer observations than Table 5; the attrition and N are reported without tuning to the printed N. A separately labeled diagnostic can assign an observed zero keyword count only where an Item section is present and a parser successfully measured it.

RF_DISC, MDA_DISC, and ALL_DISC are logs of their corresponding key-word or word counts. ALL_DISC is measured over the full 10-K. ALL_FOG is measured over the remainder after Items 1A and 7 as the primary reading of the paper's explanation on p. 28; the Table 5 note's whole-filing reading is reported as a sensitivity. FOG is 0.4 times words per sentence plus the percentage of complex words. Complex-word percentage is multiplied by 100 before the 0.4 factor. Sentence punctuation is protected for common abbreviations. The syllable counter and sentence rules are documented in the portable helper.

## Variables and construction

| Construct | Primary construction |
|---|---|
| Financial universe | `COMP.FUNDA`, annual domestic industrial consolidated standard-format observations, FYEAR 2005–2008; one latest DATADATE per GVKEY–FYEAR. The selected current record must have `CURCD=USD`. Any lagged market value must come from the exact FYEAR t−1 record and that record must also have `CURCD=USD`; an older annual record is never substituted. The FYE from the filing period is matched to Compustat DATADATE. |
| Historical SEC link | `WRDSSEC.WCIKLINK_GVKEY`, using date-valid CIK–GVKEY links at filing date; Compustat CIK is a consistency check. |
| CRSP security | `CRSP.CCMXPF_LINKTABLE` at filing date, types LC/LU and primaries P/C; one dated PERMNO is selected with P before C and LC before LU. |
| Market model | `CRSP.DSF` joined to `FF.FACTORS_DAILY`. A common FF trading-session index is built first. Pre-event sessions are −251 through −2 and post-event sessions +2 through +251 relative to the first FF session on or after the 10-K filing date. Firm-return gaps are not filled by extending the window. OLS of the CRSP stock return on the Fama–French market excess return includes an intercept; beta is the slope and STDERET is the SD of residuals. The pre-event model supplies BETA, STDERET, daily return skewness, and turnover; the post-event model supplies the dependent BETA and STDERET. Raw CRSP return is primary; excess stock return after subtracting RF is a sensitivity. |
| TURN | Average daily percentage turnover, `VOL/(10*SHROUT)`, because CRSP.DSF daily VOL is shares and SHROUT is thousands. CRSP.MSF monthly VOL is in hundreds of shares and is not reused for the daily turnover calculation. |
| RET | Compounded return from fiscal month −8 through month +3, requiring all 12 consecutive CRSP monthly returns. |
| SIZE, BTM | `log(PRCC_F*CSHO)` and `SEQ/(PRCC_F*CSHO)`. PRCC_F and CSHO use Compustat's stated units. |
| LEV | `(DLTT + DD1)/AT`; missing DD1 is zero. |
| Earnings and tax | Following Table 5 p. 27, `ETR=TXT/(NI+TXT)` and `DNI=NI/lagged MVE`; Compustat `NI` is the literal baseline field. Both current and t−1 market equity for DNI must be in USD. Compustat `IB` is compared on common NI/IB support because the prose describes income before extraordinary items, leaving a label-to-field ambiguity. |
| BIGN | Compustat AU codes 4–7 identify the Big 4 in this period. Their observed code counts and agreement with unique date-valid `AUDIT.FEED08_AUDITOR_DURING`/`AUDIT.FEED01_AUDITORS` names are reported; `AUDIT.FEED03_AUDIT_FEES` is a fiscal-year cross-check. Conflicting or nonunique audit histories remain separate from the primary AU coding and are counted. |
| NUMEST | `ln(1 + annual EPS analyst count)` from `IBES.STATSUM_EPSUS`, using primary annual FPI=1 estimates linked through date-valid `WRDSAPPS.IBCRSPHIST` and the dated CRSP security. The latest observation at or before fiscal year-end is selected. Table 2 reports raw-count descriptives (mean 5.631/5.620) while Table 5 defines the transformed count; the distinction is kept explicit. |
| INST_OWN | Sum of eligible `TFN.S34` shares at the latest RDATE not after FYE. For each manager/RDATE, the first nonmissing FDATE version is retained and all positions are kept. The first eight TFN CUSIP characters are joined to a unique date-valid `NCUSIP` from `WRDSAPPS.IBCRSPHIST` for the dated PERMNO at RDATE. Holdings CUSIPs that map to multiple eligible PERMNOs, or PERMNO dates with multiple historical CUSIPs, are excluded and counted. CRSP DSF/MSF CUSIP is labelled CUSIP Header; it is compared against the dated identifier for coverage diagnosis only. RDATE is the report period; PRDATE is the prior report period. FDATE is a vendor file version date, not a verified public release date, and its lag from RDATE is logged. Shares are ordinary units; CSHO is in millions, so the ownership denominator is converted to shares. TFN.S34 SHROUT1 (millions) and SHROUT2 (thousands) are checked for unit consistency but are not substituted for the paper's CSHO denominator. Missing or ambiguous links are not set to zero. |
| FF48 | `SICH` is mapped through the assigned Fama–French 48 SIC range file. The verified file contains 48 industries and 598 nonoverlapping ranges covering 5,054 SIC codes, including 11 ranges for industry 28. |

The price screen uses the absolute CRSP daily PRC on the filing date, or the last prior trading-day price within seven calendar days if the release date is not a session; Compustat PRCC_F is a separate source sensitivity. The paper states that required data are truncated at both 1% tails. This implementation computes pooled 1st/99th percentile cutoffs on both outcomes, the six keyword/word disclosure logs, SIZE, BTM, RET, LEV, pre-event STDERET, BETA, SKEW and TURN, ETR, DNI, NUM_EST, INST_OWN, and the three FOG measures after non-tail eligibility screens. It then deletes observations below any lower cutoff or above any upper cutoff in one simultaneous step. BIGN is binary and is not tail-truncated. Values tied at the cutoffs remain. Both cutoffs and the resulting loss are reported. This is deletion, not winsorization.

The four baselines use the same complete-case sample and tail screen. The key-word and all-word variants change only RF_DISC, MDA_DISC, and ALL_DISC. Diagnostic model variants use the same eligible observations: (i) IB in place of NI in ETR and DNI on the common NI/IB support, (ii) whole-filing ALL_FOG instead of remainder ALL_FOG, (iii) excess rather than raw stock returns in the market model, and (iv) Compustat PRCC_F rather than CRSP PRC for the $2 screen. Table 2 reports DNI mean 0.006, standard deviation 0.029, and median 0.009; these are descriptive checks, not targets for selecting an earnings definition. No variant is selected by its agreement with the published estimates.

## Estimation and reported checks

Each model is direct OLS with the 19 variables in Eq. (2), the relevant risk-factor disclosure measure, year indicators, FF48 indicators, and GVKEY-clustered robust errors. `stata.ipynb` follows the assigned Stata template, with one self-contained cell loading `reg.dta`; it uses `est store` and `esttab` and defines no programs or Mata code. The baseline Table 5 and descriptive tables, and every variant panel, are exported as Markdown, RTF, CSV, and TeX. The four baseline columns are labeled Beta key, Beta words, SD key, and SD words; `SD` denotes the post-disclosure STDERET outcome. Each sensitivity is split into beta and STDERET panels with four columns, using short labels for its paired input definitions. Width options keep the RTF and TeX tables within portrait-page bounds. Coefficients and p-value cells use three decimals; the regression tables also report N and adjusted R-squared. Native coefficient and standard-error precision, including the eight standard errors that print as 0.0000 in the paper, is recorded separately in the review evidence.

The SAS listing records the universe, current-currency counts, exact t−1 USD market-equity support, CIK/GVKEY and security-link cardinalities, market-window counts, text coverage, missing sections, each original sample screen, pooled-tail losses, and final model eligibility. It separately reports Item 1A, Item 7, Item 7A, their ordering, and filing-date versus period-end matches. A missing or non-USD t−1 record is reported as a loss; no older value fills the annual gap. The listing also reports Compustat AU code frequencies and dated auditor-name agreement. Descriptive statistics and distributions are produced for the final analysis population. Published N, coefficients, stars, and R-squared are comparison targets only.

## Portable replay

### Direct clean-copy route

Use a fresh private copy of this attempt as the working directory. Keep its frozen preparation.json, work_item.json, build.sas, scripts/campbell_text.py, stata.ipynb, and the declared project inputs. Restore the assigned PDF, SEC filing files and standalone index files, and FF48 range ZIP at the locations named in the prepared-input list. Make the twelve authorized SAS files available below the SAS data root using the mapping below.

The UTF-8 tab-separated ACCTREPL_INPUT_LIST has one header and exactly 15,854 data rows, in frozen preparation order, with columns ordinal, input_id, and filename. Each filename resolves to that input's local file. The parser checks sequential ordinals, every frozen input ID, readable files, and public-file lengths. It reads this list directly; no per-input environment variables are needed.

Set ATTEMPT_ROOT, REPLICATION_ROOT, SAS_ROOT, and INPUT_LIST in the shell to the locations in the clean environment. REPLICATION_ROOT contains the git directory; SAS_ROOT contains the read-only WRDS library directories. Run from the attempt root and create these output and temporary directories first:

    cd "$ATTEMPT_ROOT"
    mkdir -p data tables figures runtime .work/saswork .work/sasuser
    export ACCTREPL_PROJECT_ROOT="$REPLICATION_ROOT/git"
    export ACCTREPL_SAS_ROOT="$SAS_ROOT"
    export ACCTREPL_INPUT_LIST="$INPUT_LIST"
    python3 --version
    python3 -c 'import fitz'
    sas_u8 -nodms -noterminal -work .work/saswork -sasuser .work/sasuser -rsasuser -memsize 16G -sortsize 2G -sysin build.sas -log runtime/build.log -print runtime/build.lst

Use Python 3.12 with PyMuPDF available as fitz on PATH. Run the build in a native SAS command environment that permits its reviewed PIPE statement; the command above does not disable it. build.sas invokes python3 -B scripts/campbell_text.py, writes text features under data/, and creates data/risk_factor_10k.sas7bdat.

| SAS source | Relative directory under ACCTREPL_SAS_ROOT |
|---|---|
| COMP.FUNDA | comp/d_na |
| CRSP.DSF, CRSP.MSF | crsp/a_stock |
| CRSP.CCMXPF_LINKTABLE | crsp/a_ccm |
| FF.FACTORS_DAILY | ff |
| IBES.STATSUM_EPSUS | ibes |
| TFN.S34 | tfn/s34 |
| AUDIT.FEED01_AUDITORS, FEED03_AUDIT_FEES, FEED08_AUDITOR_DURING | audit/audit_comp |
| WRDSSEC.WCIKLINK_GVKEY | sec/common |
| WRDSAPPS.IBCRSPHIST | wrdsapps/linking/iclink |

After SAS completes, run the following Stata 18 handoff from the same attempt root. The lowercase gvkey and fyear names are the declared SAS output key:

    cat > runtime/handoff.do <<'EOF'
    version 18
    set more off
    import sas using "data/risk_factor_10k.sas7bdat", clear
    assert _N > 0
    isid gvkey fyear
    save "data/reg.dta", replace
    EOF
    stata -b do runtime/handoff.do

Then execute the campbell_table5 code cell followed by campbell_variants in stata.ipynb, with the working directory at the attempt root. Both cells load data/reg.dta. Stata 18 and its installed estout commands (esttab, estpost, and estadd) are required. The baseline cell exports tables/table5.* and tables/descriptive.*. The variant cell exports earnings_beta.*, earnings_stderet.*, fog_beta.*, fog_stderet.*, market_beta.*, market_stderet.*, price_beta.*, and price_stderet.* under tables/, with .md, .rtf, .csv, and .tex extensions for every basename.

### Registered-runner route

For a registered attempt, use the runner from the repository's git directory. It creates the private ordered input list and native handoff, checks the frozen IDs, input fingerprints, file sizes, and declared output key, then runs the SAS stage before the Stata cells. The source mapping above also applies to this route. Required software is SAS 9.4, Stata 18, Python 3.12 with PyMuPDF, and Stata's estout commands esttab, estpost, and estadd. The build installs no data.

From the repository's git directory, run:

    python3 -B scripts/reproduction_runs.py sync --attempt "$ATTEMPT"
    python3 -B scripts/reproduction_runs.py validate --attempt "$ATTEMPT"
    python3 -B scripts/reproduction_runs.py run --stage all --attempt "$ATTEMPT"
    python3 -B scripts/reproduction_runs.py validate --with-results --attempt "$ATTEMPT"

The registered SAS stage runs scripts/campbell_text.py against its private prepared-input list and writes filing features under data/; SAS then builds one declared .sas7bdat sample. The runner performs the SAS-to-Stata .dta handoff. It runs the baseline cell before the variant cell; both load reg.dta. Output basenames and formats are the same as in the direct route.
