# Independent replication review

## Design and data construction

The article's Table 4 estimates two probits conditional on negative adjusted
forecast error: a quadratic tenure specification and short/long tenure
indicators. The reconstruction preserves that distinction. The dependent
variable is one when adjusted I/B/E/S actual EPS minus the selected median
forecast is nonnegative; eligibility requires actual EPS less discretionary
accruals per share, less the same median forecast, to be negative. Fiscal-year
and SIC2 indicators are included, and the two-way covariance clusters by firm
and fiscal year.

The baseline forecast is the latest USD annual primary U.S. EPS summary with
at least one estimate and a unique row strictly before the actual announcement.
Rows are tied to Compustat on exact fiscal-period end and to firms through
date-valid I/B/E/S–CRSP and CCM links. The matched actual is the adjusted
ACT_EPSUS value for the same ticker, fiscal-period end, announcement date and
currency; it is required to be unique and to equal the selected summary's
reported actual. The current actual and prior-fiscal-period actual used for
positive earnings change come from the same dated, unambiguous issuer history.
There are 89,952 unique pre-announcement forecast keys before the Compustat
match, 75,792 matched firm-years, and 75,317 uniquely paired exact actuals.
Compustat source data contain two duplicate GVKEY–year keys (four rows); those
keys are excluded rather than resolved by fieldwise selection. There are no
duplicate or conflicting exact adjusted actual-pair keys in the reported
pair check.

The Jones residual follows the article's p. 524 construction: OIADP minus
OANCF, PPENT and the exact prior-year SALE change, all scaled by average assets;
models are fit by historical SIC2 and year. The residual is returned to dollar
units by multiplying by average assets in millions. The primary share
denominator is CSHPRI, also in millions. Dividing DA dollars by CSHPRI and
fiscal-close CFACSHR puts DA per share on the assumed common split endpoint of
the adjusted I/B/E/S forecast and actual. The paper does not specify this
conversion, so the assumption is stated and tested rather than treated as a
reported paper detail.

Unadjusted STATSUMU_EPSUS and ACTU_EPSUS were used only for paired aggregate
unit diagnostics. For exact ticker, fiscal-period and date pairs, adjusted
forecast means matched unadjusted means divided by date-specific CFACSHR within
0.5% plus a small rounding allowance in 71,326 of 75,751 cases. Actuals
matched on the announcement-date factor in 70,619 of 75,130 cases. The
remaining pairs were retained in the adjusted-series baseline and were not
silently dropped. Compustat CSHO in millions divided by CRSP SHROUT in
thousands/1,000 has median ratio 1.00 in 69,763 paired firm-years; its 99th
percentile is 2.50.

The price used for the signed-error/price diagnostic is the positive CRSP
monthly quote in the prior fiscal-close month, joined through a dated CCM link.
It is a month-end approximation to the beginning-of-year price. The same quote
is shown on both CFACSHR split-adjusted and CFACPR price-adjusted bases. Both
scales have identical three-decimal descriptive quantiles, but the absolute
paired difference has median zero, 95th percentile 0.000354, 99th percentile
0.0073502 and maximum 7.2976 in the quadratic estimation sample. The
split-adjusted signed error/price measure has median zero and 25th/75th
percentiles −0.003/0.002, with a very heavy right and left tail (mean −13,100;
SD 1.37 million). It is descriptive only and is not the MBE threshold.

Auditor history starts in 1974. Tenure crosses only consecutive annual
observations with identified auditor codes; missing years reset continuity,
and missing, unaudited or pooled AU 9 codes do not establish a spell. The first
engagement year is excluded. A completed spell shorter than five years is
excluded in full; a right-censored spell is retained. Date-based continuity
uses the transitions AU 2→4 from 1 October 1989, AU 8→5 from 4 December 1989,
and AU 3→7 from 1 July 1998 when the successor fiscal close is on or after the
effective date. There are 810 strict merger transitions and 894 transitions in
the adjacent-fiscal-year variant. The model reports raw-code and adjacent-year
continuity alternatives. In the linked sample, 1,965 rows have pooled AU 9,
7,891 have missing auditor identifiers, 18 are coded unaudited, and two
auditor-history gaps are recorded. Missing AQC is retained under the stated
`missing(AQC) or AQC<=0` rule; 9,969 linked rows have missing AQC.

## Sample reconciliation

The native build retains 75,792 unique linked firm-years, 22,966 rows meeting
the core complete screens, and 15,433 rows that additionally meet baseline
ADJFE<0 eligibility. Both probits have the same 15,432-row e(sample): SIC2
category 21 perfectly predicts success, so Stata omits its indicator and drops
one observation. The quadratic and category model e(sample) membership sets
were compared directly; the difference is zero and their intersection is
15,432. The descriptive tables use each fit's captured e(sample), not just its
pre-estimation flag. There are 4,622 firm and 19 year clusters in each fit.

The article reports 23,748 Table 4 observations and 4,865 firms. Its Table 1
annual counts also differ from this local reconstruction: for example, 1988
has 525 baseline-eligible rows here versus 734 in the paper, while 2006 has
713 here versus 87 reported. The local MBE incidence is 58.8%, compared with
49.7% stated in the article. The paper gives 52 SIC2 categories in the model
discussion and 53 elsewhere; the local screened sample has 56. No coding or
source-vintage explanation for the sample differences has been established,
so the published N and estimates were not used to select rows or tune results.

Jones screens yield 82,981 complete reference rows before percentile trimming,
81,423 after 1st/99th percentile trimming of scaled accruals and cash flow, and
80,654 residuals in industry-year cells with at least eight observations.
These are construction-stage counts, not the Table 4 regression N.

## Table 4 estimates and inference

In the quadratic fit, tenure is −0.0146163 (z=−2.81, p=0.005) and tenure
squared is 0.0005012 (z=2.38, p=0.017), with N=15,432 and pseudo-R²=0.1092.
The formatted table rounds the square to 0.001; the underlying estimate is
0.0005012. In the tenure-category fit, short tenure is 0.0704555 (z=1.67,
p=0.095), long tenure is 0.0304625 (z=0.77, p=0.438), with N=15,432 and
pseudo-R²=0.1091. Against Table 4's reported −0.0221 and +0.0008 in the
quadratic column, the local tenure coefficients have smaller magnitudes. The
paper's short-tenure estimate is 0.0751 (z=2.13); the local estimate is
positive but only marginal at 10%. The long-tenure estimates are positive and
not statistically significant in either study. The local results preserve the
direction of the quadratic pattern but do not reproduce its published scale or
the short-tenure significance.

The two-way covariance is formed from firm, year and firm-year clustered
components. Its raw matrix is not positive semidefinite. The installed
`vce2way` implementation replaces negative eigenvalues with zero and reports
the projected matrix as e(V); coefficient z statistics and p-values use that
matrix. The package explicitly marks its omnibus Wald chi-square and p-value
as unusable, and both are missing here. Only individual coefficient inference
is interpreted.

## Sensitivity results

The article's horizon description is inconsistent: the model text uses
announcement month less forecast month, while a Table 2 note describes a
fiscal-year-end horizon. The baseline retains the strict pre-announcement
forecast horizon. Replacing it with the fiscal-year-end horizon changes its
coefficient to +0.080 (p=0.001); the main tenure terms remain near −0.015 and
+0.001. The same-day forecast variant has N=15,427 and a tenure coefficient
of −0.014 (p=0.007).

Strict date merger continuity is compared with raw AU-code continuity and an
adjacent-year merger window. Their tenure coefficients are respectively
−0.015 (p=0.005), −0.018 (p=0.007), and −0.014 (p=0.009); the quadratic
pattern remains positive for tenure squared. The FY2002 Andersen Big-N
alternative leaves the main terms unchanged. Restricting to observed AQC gives
N=13,976 and tenure −0.014 (p=0.033); using total liabilities/assets in place
of funded debt/total assets gives tenure −0.015 (p=0.004) and a liabilities
coefficient of −0.151 (p=0.018).

The CSHFD, CSHO, AJEX and raw CSHPRI comparisons now start from the same
complete denominator-availability set: 16,311 core rows have positive CSHPRI,
CSHFD, CSHO, AJEX and fiscal-close CFACSHR, and all five ADJFE values observed.
Each model then applies its own ADJFE<0 rule. Thus the reported e(sample) Ns
(11,396 CSHPRI, 11,392 CSHFD, 11,397 CSHO, 11,414 AJEX and 11,334 raw CSHPRI)
vary because the share basis changes threshold classification, plus the one
perfect-prediction omission; they no longer conflate that change with
denominator availability. Tenure estimates remain negative, between −0.016
and −0.019, and the squared terms remain positive. These remain sensitivity
fits because the paper does not identify its share denominator.

Endnote 16 discusses 1st/99th percentile winsorization for later forecast-error
analyses, so its scope for Table 4 is ambiguous. The raw forecast-error fits
remain primary, with a separate sensitivity that winsorizes actual EPS,
median forecast and forecast dispersion over exact-linked 1988–2006 rows
before rebuilding MBE and ADJFE. The respective cutoffs are actual EPS
[−28.1895, 17.9], median forecast [−22.486, 18.7965], and forecast SD [0,
6.36]. That fit has N=15,524, MBE incidence 57.7%, tenure −0.017 (p=0.002),
tenure squared about +0.001 (p=0.016), short tenure +0.079 (p=0.062) and long
tenure +0.022 (p=0.568). It does not close the sample or incidence gap.

Overall, the main qualitative tenure pattern is present: probability of meet
or beat declines with tenure at shorter and middle durations and the curvature
is positive, while the published sample size, coefficient magnitudes and
short-tenure inference are not reproduced. The observed source, linkage,
unit and sample limitations are reported without attributing them to an
unverified vendor vintage or changing the frozen baseline to improve
agreement.
