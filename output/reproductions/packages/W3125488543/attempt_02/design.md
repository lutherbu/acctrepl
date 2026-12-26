# Reproduction design

## Source and estimands

The primary targets are the pooled probit models in Table 4, columns (1) and
(2), printed pp. 533–534, equations (2) and (3) on p. 525. Both use fiscal
years 1988–2006, the same meet-or-beat outcome, controls, year and SIC2 effects,
and two-way firm/year clustered inference. Column (1) uses continuous auditor
tenure and its square; column (2) uses short and long tenure indicators. The
paper reports 23,748 firm-years and pseudo-R² 0.152 in both columns. These are
comparison values, not sample-construction targets.

## Inputs, keys, and timing

The read-only inputs are `COMP.FUNDA`, `IBES.STATSUM_EPSUS`, `IBES.ACT_EPSUS`,
`CRSP.MSF`, `CRSP.CCMXPF_LINKTABLE`, and `WRDSAPPS.IBCRSPHIST`. SAS reads only
the listed fields. The construction keeps U.S. firms (`FIC=USA`) in the
standard industrial consolidated domestic format (`INDFMT=INDL`, `CONSOL=C`,
`POPSRC=D`, `DATAFMT=STD`). It requires one Compustat row per GVKEY/FYEAR;
duplicate firm-years are counted and excluded as ambiguous rather than
arbitrarily selecting a vintage. I/B/E/S annual FY1 primary U.S. USD EPS
forecasts are paired to Compustat on exact fiscal-period end date and a
date-valid I/B/E/S-to-CRSP then CRSP-to-Compustat link. Keys with multiple
announcement dates, tied latest forecasts, multiple PERMNOs or multiple GVKEYs
are not assigned by minimum identifier. I/B/E/S adjusted actual EPS must match
the selected summary actual and its currency must be USD. POSUE uses the
adjusted actual from the prior exact Compustat fiscal-period end.

The forecast baseline is the latest eligible `STATPERS` strictly before
`ANNDATS_ACT`; same-day records are ambiguous and form a separate sensitivity.
The forecast horizon is the month count from that forecast date to the
announcement date. A fiscal-year-end horizon follows the Table 2 note and is a
sensitivity because the model description and appendix instead refer to the
announcement. The positive stock price used to scale the signed forecast error is the CRSP
monthly close in the month of the prior fiscal close (a month-end approximation
to the beginning-of-year price). Its split-only scale divides this quote by
CFACSHR on that date to put price on the common split endpoint used by adjusted
I/B/E/S EPS. The CRSP CFACPR price adjustment on the same quote is reported as
an alternative price-scale diagnostic; the two factors are not treated as
interchangeable. The MBE indicator only depends on whether the unscaled signed
error is nonnegative. Table 4 retains this raw
zero-threshold classification. Article endnote 16 is attached to later
forecast-error analyses, so a separate Table 4 sensitivity winsorizes adjusted
actual EPS, median forecast and forecast dispersion at pooled 1st/99th
percentiles over the exact-linked 1988–2006 forecast rows before rebuilding
MBE and ADJFE. It reports its own eligible N and MBE incidence; raw Table 4 is
shown alongside for the note's scope ambiguity.

## Accruals, shares, and sample

Following the Jones model on printed p. 524, total accruals are OIADP minus
OANCF, PPE is PPENT, and the revenue change is SALE minus its exact prior-year
value. Each is divided by average total assets. Cross-sectional regressions
include an intercept and are fit by historical Compustat SIC2 and fiscal year.
Within each cell, rows outside the 1st and 99th percentiles of scaled total
accruals or operating cash flow are removed; cells with fewer than eight rows
after trimming do not provide residuals. Residual DA remains in average-assets
units. DA dollars equal the residual times average assets in millions.

The primary per-share denominator is Compustat CSHPRI, the primary issue's
common shares in millions. Compustat shares and DA dollars are at fiscal
close. The primary treats the adjusted I/B/E/S actual and consensus as being
on their common split endpoint; DA/share is therefore `DA dollars / CSHPRI /
CFACSHR at fiscal close`. This is an explicit measurement assumption: paired
checks found close, but not universal, agreement between the adjusted values
and their unadjusted counterparts divided by date-specific CFACSHR. Forecasts
matched within 0.5% plus a rounding allowance in 71,326 of 75,751 eligible
pairs; actuals matched in 70,619 of 75,130. The unadjusted counterparts
`IBES.STATSUMU_EPSUS` and `IBES.ACTU_EPSUS` are used only for these aggregate
unit checks; the frozen adjusted series remain the estimation inputs. The
checks retain exact ticker/fiscal-period/date keys and do not replace or
screen the adjusted estimator series. A raw CSHPRI basis remains a fitted
sensitivity, with its own ADJFE eligibility rule. The submitted source list
therefore includes both unadjusted counterparts as supplemental diagnostic
inputs. In the native SAS export, the main long-tenure indicator is
named `longten`; the raw-code and adjacent-year alternatives are `long_raw`
and `long_adj`, and the corresponding tenure fields are `tenure_raw` and
`tenure_adj`. There is no generic `long` field. The Stata cell checks these
exact imported names with `describe` before applying labels, with variable
abbreviation disabled.
ADJFE is that nondiscretionary EPS minus the median forecast. The regression
sample requires ADJFE < 0; MBE equals one when actual EPS minus forecast is at
least zero. The per-share basis is not fully specified by the paper. The build
reports CSHFD, CSHO, AJEX, and unadjusted CSHPRI sensitivities on a shared
complete denominator-support set. That set requires the baseline core screens,
positive CSHPRI, CSHFD, CSHO, AJEX, and fiscal-close CFACSHR, plus observed
ADJFE values for all five share bases. Each fit then applies its own ADJFE < 0
eligibility screen, so differences in estimation N and coefficients reflect
alternative share-basis classifications within the shared available-denominator
set, as well as any estimator e(sample) omissions. No relative fiscal-close
to forecast-month factor variant is estimated; date-specific CFACSHR values are
used only in the paired I/B/E/S checks described above. Monthly CRSP factors
and quotes are month-end approximations. None of these sensitivities replaces
the primary baseline. A separate unit diagnostic compares Compustat CSHO in
millions with CRSP SHROUT in thousands at the prior fiscal-close month.

The base screen covers 1988–2006; excludes historical SIC 6000–6999 and
9000–9999; and uses AQC > 0 as the disclosed acquisition proxy. Missing AQC
remains missing and is counted. Age begins from the first standard U.S.
Compustat year observed from 1972. Auditor history begins in 1974 as the paper
requires. AU 9 is a pooled unknown identity and cannot establish tenure;
missing and unaudited codes likewise do not establish continuity. Tenure is
measured only across consecutive annual observations with an identified
auditor. The first engagement year is excluded. Every row from a completed
identified auditor-client spell shorter than five years is excluded; years 2–5
remain in longer completed spells. Right-censored spells are retained. Strict
family continuity treats AU 2→4 from 1 October 1989, AU 8→5 from 4 December
1989, and AU 3→7 from 1 July 1998 as mergers, with dates checked at the
successor fiscal close. The build also reports raw-code and adjacent fiscal
year merger-window sensitivities. For BIGN, AU 1–8 are classified as Big N
through FY2001 and AU 2–8 from FY2002; AU 9 is unknown and AU 10–27 are
non-Big-N. A separate sensitivity classifies AU 1 as Big N in FY2002.

## Controls and inference

The probit controls are announcement-month horizon, analyst count, forecast
standard deviation, industry sales ratio (same SIC2 total sales in year t
divided by year t−1), OANCF/average assets, BIGN, log total assets, Compustat
age, IB/average assets, POSUE, and (DLC+DLTT)/AT. LT/AT is a leverage
sensitivity. The models use original fiscal-year and SIC2 categories with
factor indicators; 1988 is the omitted year. SIC category counts and any
additional omitted cells are reported from the native Stata output. The paper
describes 52 represented industries in the equation text but Table 4's note
says 53; no SIC groups are manually recoded to resolve this discrepancy.

`vce2way` is loaded from the attempt-relative project ado path. Each fit
clusters by GVKEY-derived firm ID and fiscal year, preserving the package's
three-estimation two-way covariance calculation. The logs retain the native
coefficient-level z and p results, cluster counts, pseudo-R², estimation
sample, any perfect-prediction exclusions, and any positive-semidefinite
projection notice. The reported overall Wald statistic from `vce2way` is not
interpreted. No sample or transformation is chosen to increase numerical
agreement with the article.

## Sensitivities and replay

Separate fitted comparisons cover the fiscal-year-end horizon, same-day
forecast selection, raw AU-code tenure, adjacent-year merger continuity, the
FY2002 Andersen Big-N classification, observed AQC complete cases, LT/AT,
CSHFD, CSHO, AJEX, and relative CFACSHR share bases. These are marked as
timing, tenure, coding, eligibility, leverage, or share-basis variants. Each
reports its realized sample and coefficient results; they do not replace the
two frozen baseline IDs.

Replay from the repository's `git/` root requires the registered local SAS and
Stata environment described by the runner documentation. First run `sync`
and `validate` for the assigned attempt, then run the registered attempt with
`--stage all`, and finish with `validate --with-results`. The runner generates
the SAS notebook and `data/reg.dta` from the declared SAS sample, then runs
each independent Stata notebook cell and writes the four table formats under
`tables/`.
