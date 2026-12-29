# Design: De Franco, Kothari and Verdi (2011), Tables 6 and 7

Written before any estimate existed. Page numbers are physical PDF pages (journal page = page + 894). Inputs and coverage: the accepted preparation `output/preparations/records/W1532913612.json`. P = primary choice; S = labelled sensitivity, run in its own cell and table and never under a baseline ID. No choice depends on agreement with the published numbers.

## Targets

Table 6 columns (1)-(2) (Equation (10), p.21 and p.24): ln analyst coverage in t+1 on CompAcct4 or CompAcctInd and controls. Table 7 columns (1)-(4) (Equation (11), p.25-26): forecast accuracy and dispersion in t+1. All six are pooled OLS with two-digit SIC and year effects and standard errors clustered by firm and year. Supporting models: the Equation (2) accounting function (p.5) and earnings predictability.

## Sample years (assumption)

The paper states no panel years. It names a 2005 firm-pair sample (p.10) and December 2005 analyst reports (p.14); it was received in October 2009 (p.1). P: comparability year t = 1982-2005, outcomes through 2006. Both ends are our convention. S: t through 2008. Published observation counts are not used to set either end.

## Accounting function and comparability (p.5-7, p.33)

- Universe for firm i and peers j: Compustat FUNDQ (INDL, STD, C, D) records with fiscal-year-end month 3, 6, 9 or 12 and quarter-end month 3, 6, 9 or 12, indexed by calendar quarter. Duplicate firm-quarter records that disagree on any item used are dropped.
- Earnings = IBQ / (|PRCCQ| x CSHOQ) of the previous calendar quarter; CURCDQ = USD in both quarters. Return = three monthly CRSP RETX compounded (all three required), through the dated CCM link (LC/LU, primary P before C) at the quarter end; a quarter with two candidate securities of equal priority is left unlinked. S: returns with dividends (RET). S: Earnings winsorized 1/99 by calendar quarter.
- OLS with intercept on all 16 quarters t-15..t ending with the December quarter of t (p.6, Equation (5)). OLS is our reading of "regression".
- Peers: same two-digit SIC: historical FUNDA SICH of the fiscal year covering December t, header SIC when missing. S: header SIC only.
- Name screens (p.6, footnote 3): firms whose Compustat name marks a holding company, group, ADR or limited partnership are dropped. Similar names: P excludes the PAIR when the two names share a word of five or more letters that is not generic. Reasons (our reading): the footnote states the aim of avoiding "matching two such firms" for parent and subsidiary firms, and we apply the same aim to similar names; the generic-word list is not published, so dropping whole firms would let our threshold decide the sample. Generic = used in the names of 10 or more Compustat companies (convention). S: threshold 25. S (literal reading): drop every firm that shares such a word with another firm in the same SIC2 and year.
- CompAcct_ij = -(1/16) sum |E_ii - E_ij| at firm i's returns (decimal units). CompAcct4 = mean of the four highest; CompAcctInd = median over all eligible peers (p.7). At least four eligible peers for both (convention).

## Sample firms and dependent variables (p.20-21, p.33-34)

- Firm i: FUNDA (INDL, STD, C, D, USD) December fiscal year end, t = calendar year of DATADATE.
- I/B/E/S link: IBCRSPHIST, score 1-5, valid at the December t date; the CCM security at that date gives PERMNO; lowest score, then latest start.
- Coverage = ln(distinct DETU analysts, code above zero, with a one-year-ahead annual EPS forecast (FPI 1) for the December t+1 period). Counting FPI 1 only is a convention; timing follows Equation (10). Firm-years with no analyst are outside the sample. S: NUMEST of the consensus record.
- Consensus: unadjusted summary file, US, USD, FPI 1 or 2 for December t+1, the first statistical period of calendar year t+1 with a mean. S: median instead of mean.
- Actual: unadjusted annual I/B/E/S actual in USD for December t+1.
- Announcement date: I/B/E/S date of that actual; when missing, Compustat RDQ of fiscal quarter 4 of year t+1. S: I/B/E/S dates only.
- Share basis: amount x (CFACSHR at the price date / CFACSHR at the amount's date), CRSP daily file, last trading day on or before each date. Price date = fiscal year end t; forecast date = STATPERS; actual date = announcement date.
- Accuracy = -100 |mean forecast - actual| / |PRCC_F at t|. Dispersion = 100 STDEV / |PRCC_F at t|, at least two estimates. S: CRSP price.
- Days = ln(announcement date - STATPERS), positive only.

## Controls (year t; p.18, p.25, p.34)

- Size = ln(PRCC_F x CSHO). Book-Market = CEQ / (PRCC_F x CSHO), negative values kept. Volume = ln(sum of 12 monthly CRSP VOL x 100 / 10^6).
- R&D = XRD/SALE and Depreciation = DP/SALE less the SIC2-year mean over all Compustat firm-years with positive sales. Missing XRD = 0; raw ratios winsorized 1/99 by year before means and demeaning (both conventions; winsorized again in the regression sample). S: XRD required. S: winsorize only after demeaning.
- Issue = 1 if SSTK > 0 or DLTIS > 0 in year t-1, t or t+1 (records that exist).
- SUE = |IB(t) - IB(t-1)| / (PRCC_F x CSHO)(t-1), decimal. S: change in I/B/E/S actual EPS over price, on one share basis. Neg UE = IB(t) < IB(t-1). Loss = IB(t) < 0. Neg SI = |SPI|/AT if SPI < 0, else 0 (missing SPI = 0).
- Volatility Earn = sd of IBQ / ATQ over the 16 quarters ending December t, all 16 required (p.15, "deflated by total assets"). Using same-quarter assets is an assumption.
- Volatility Ret = sd of the 48 monthly RET ending December t, all 48. S: at least 36.
- **Predictability (source-supported correction).** P: R-squared of an OLS regression of quarterly EPS (EPSPXQ/AJEXQ) on the preceding quarter's EPS within the 16 quarters ending December t (15 pairs, all 16 quarters required). Page 13 gives the only complete definition ("a firm-specific AR1 model with 16 quarters of data", citing Francis et al. 2004; the per-share form follows that cited source and is not stated in this paper, and the source was not re-checked here) and page 15 says the tests control for "earnings predictability (defined above)". The model record describes the appendix version (p.34) and is left unchanged. S: appendix version, annual EPSPX/AJEX on its prior year, up to ten fiscal years ending t, at least five pairs.

## Sample formation, outliers and estimation (p.20-21, p.24, p.26)

1. Accounting functions and peers on the whole universe; name screens.
2. December firm-years with the dependent variable and all controls of the table: coverage (Table 6), accuracy (Table 7, 1-2), dispersion (accuracy sample with at least two estimates and a standard deviation; Table 7, 3-4). Both comparability columns share a sample.
3. Within each table's sample and by year t, winsorize at 1/99 the continuous variables that are not logs: CompAcct4, CompAcctInd, Accuracy, Dispersion, Book-Market, R&D, Depreciation, Predictability, both volatilities, SUE, Neg SI.
4. `reghdfe`, absorbing SIC2 and year, clustering by firm and year; adjusted R-squared includes the fixed effects.

No exchange, share-code, financial or utility screen (none stated). The acctcomp files in the research library are not used.

## Sensitivity layout

Each sensitivity changes one choice. Because it can change the sample, each table also re-estimates the primary variables on the observations both versions share. Winsorizing is redone within each estimation sample.

## Forecast horizons

Some accuracy and dispersion rows have more than 450 days between the consensus date and the announcement date. Most are I/B/E/S announcement dates a few weeks or months after mid-April of year t+2; a few are years later and look like late database entries. The paper states no filter, so none is applied. Yearly counts of these rows and of Compustat-substituted dates are in `tables/announcement_dates_by_year.csv`.

## Replay

From a checkout with the accepted preparation: run `python3 scripts/reproduction_runs.py run --attempt ATTEMPT`. The runner supplies `ACCTREPL_SAS_ROOT` and `ACCTREPL_INPUT_1..10` and creates the `data/` folders. `build.sas` writes the samples under `data/` and aggregate attrition counts to `tables/attrition_by_year.csv`; `stata.ipynb` produces the tables.
