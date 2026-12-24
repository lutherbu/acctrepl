# Independent review: W2018581816, attempt 02

## Original specification and sample selection

I reviewed the paper PDF (SHA-256 `efce333b9aac8bd48f813ba1478c5fd7987ce93a5d48b70342831ed41fb507b5`) against the six assigned fits. Table 1 defines the severity, return, departure, other-board loss, and director controls (PDF p. 11; printed p. 301). Table 6 models 1–3 are logit models for departure with duration, magnitude, and restated quarters served, respectively; Table 9 models 1–3 use the same severity alternatives in OLS (PDF pp. 22–23 and p. 31; printed pp. 312–313 and 321). Both tables use company-clustered, two-tailed inference. The attempt preserves the full listed controls and does not include Table 6 model 4.

The sample description has a real date-label conflict: Table 2 labels 794 announcements as 1997–2000, while section 3 says 1997–2001 and Table 3 has year counts over 1997–2001 (PDF pp. 14–15; printed pp. 304–305). Table 2 reports 409 final companies, including 264 income-decreasing firms and 1,272 outside directors. I used those as the paper’s benchmark and did not tune the reconstruction to those counts.

The GAO roster parser returns 919 events, of which 702 fall in the 1998–2001 overlap supported by the dated RiskMetrics rosters. The dated CRSP Stocknames issuer chain yields 515 linked issuer-date rows; 143 have an exact FEED39 match. Ninety-six exact matches have an observed negative income change, and earliest-event-per-CIK selection leaves 95 negative events. Prior assets are observed for 86 and complete post-event returns for 46. Full asset and return support yields 98 director rows; the primary six-fit union is 28 directors across 11 firms. The fit supports are 26 per Table 6 model, 27 per Table 9 model, and 25 on the six-fit intersection. Year support is concentrated in 1999–2001. This is sparse, selected overlap, not a close recreation of the original 264-company sample.

## Director, outcome, and transaction construction

The RiskMetrics input contributes 161 outside-director rows across 31 firms. Its complete three-year follow-up rosters support 78 departure outcomes, including 20 observed departures. Unique BoardEx identity resolution retains 70 director-event links across 16 firms, from 71 role rows; six name rows match directly and 65 rely on profile-assisted canonical names, with no age conflicts. RiskMetrics departure is preferred where its follow-up outcome is observed; a dated target-company BoardEx role is the fallback. Annual roster timing, incomplete histories, name matching, and treating a BoardEx target-board role with no recorded end date as continuing through the follow-up are limitations relative to the paper’s hand-coded proxy histories.

The Table 9 outcome counts distinct other quoted companies where a director has an NED/board-position role at the event date and at its third anniversary, so new seats offset seats lost. Dated employment-role coverage is supported at the event for all 70 linked people and at follow-up for 64. Those 64 outcomes comprise 7 net losses, 46 zero net changes, and 11 gains. Start-year 1900 and end-years 9000/9999 are excluded as effective dates. The separate open-end sensitivity supports 65 outcomes (7 losses, 47 zero changes, 11 gains), but is not used in the main models. OTHER DIRS remains the RiskMetrics OUTSIDE_PUBLIC_BOARDS count of other major company boards, which can be narrower than the paper’s count of all other public-company board seats. FIN EXPERT is a bounded title-history proxy, not the SEC test; CEO FOUNDER is a founder-role label, with family status unobserved.

The return measure compounds CRSP stock and value-weighted index returns over months +1 through +36 after the event month. Each event needs all 36 nonmissing stock and index returns; absent or censored months are not set to zero. The current construction uses monthly RET and does not add a delisting return. This screen and the lack of a full delisting/merger proxy reduce coverage and may leave residual censoring relative to the paper’s exclusion rule.

TFN owner links require historical issuer CUSIP8 and normalized owner/director name agreement plus a unique RiskMetrics-to-TFN PERSONID match. Adjusted shares on S/P transactions determine net sales. The build now explicitly excludes missing transaction dates from pre/post evidence and only treats a code-8 row as balance evidence when FormType is 3/4/5, transaction/disposition fields are blank, SHARES and SHARES_ADJ are missing, and SHARESHELD and SHARESHELD_ADJ are present. All 104 linked in-window code-8 records satisfy that aggregate field pattern. No vendor meaning is assigned to the numeric code. Strict code-8-excluding status is supported for 44 of 108 owner links; the guarded primary supports 61 (13 sellers, 48 non-sellers), including 17 additional balance-supported non-sellers. Strict fit support is 17 per Table 6 model, 18 per Table 9 model, and 16 on the six-fit intersection. The strict version is reported as a support sensitivity only.

## Table 6 separation check on the current handoff

The current SAS build succeeded with signature `d5563311e61618165c64cc9faaea1575e108c8e18aa688acc83e6bdb71b1a05d`. Its Stata handoff `data/reg.dta` has SHA-256 `36d015569f34178d41499b630fbd54c4eeb9a33afea172f54e8a183c364193a7`. I reran the original model syntax, controls, fit flags, and company-clustered covariance on that exact handoff:

```stata
logit departure i.audit_comm##c.duration performance size_bil ceo_turnover board_size board_share outsiders ceo_founder age tenure dir_share other_ceo other_dirs fin_expert dir_after dir_seller if eligible_t6_m1==1, vce(cluster company_id)
logit departure i.audit_comm##c.magnitude performance size_bil ceo_turnover board_size board_share outsiders ceo_founder age tenure dir_share other_ceo other_dirs fin_expert dir_after dir_seller if eligible_t6_m2==1, vce(cluster company_id)
logit departure i.audit_comm##c.restqtr performance size_bil ceo_turnover board_size board_share outsiders ceo_founder age tenure dir_share other_ceo other_dirs fin_expert dir_after dir_seller if eligible_t6_m3==1, vce(cluster company_id)
```

Each SAS eligibility flag contains 26 directors. In every fit, other_ceo perfectly predicts failure for 4 observations and fin_expert does so for 3; Stata omits those 7 and retains 19 observations in 9 clusters. ceo_founder is collinear. All three fits end at log pseudolikelihood 0 and pseudo-R² 1.000, with no coefficient standard errors or Wald test; each log says 14 failures and 5 successes are completely determined. The audit-committee-by-severity terms therefore have no valid inference. The published Table 6 coefficients for those main severity terms and interactions are positive, but these separated fits yield no valid comparison. No Table 6 estimates or tables are exported.

| Fit | Do-file SHA-256 | Native log SHA-256 |
| --- | --- | --- |
| Table 6 model 1 | `38f022e6d863d90927dc7818bd6ccd0c88e01827c6dde3e5520a646f03a9a405` | `d4b717f1d91a1b62b8a366b0648cd602822e8727f36d70bc60dd462e1b9c5969` |
| Table 6 model 2 | `675ff378d5f45e684207d27e070579168d83841db15c5f0c4b76b4283a28cb23` | `63940c8d28e5c1bf644fcb4764291da9df0bb212e9bedc5eb471dcbb893811d6` |
| Table 6 model 3 | `4d31f17c33bb9e230f6009ea17160cd683897cb6cdbf53c8d429d45f719b4758` | `2a33b5214cefe32b1e628c3c62c0e21e5b93c3a04ed055b5ec2b9937adfa59fb` |

The three Table 9 cells were rerun by the registered runner after the SAS rebuild. Each uses 27 directors in 11 PERMCO clusters, and all 12 nonconstant terms have individual cluster-robust standard errors. The overall model test is missing in each native log: F(9,10)=. and Prob > F=.; no omnibus significance is claimed. The Table 9 point estimates and two-tailed p-values are:

| Severity | Severity coefficient (p) | Audit committee interaction (p) | Published pair |
| --- | ---: | ---: | ---: |
| Duration | +0.095 (0.267) | −0.056 (0.473) | +0.03, +0.03 |
| Magnitude | −12.216 (0.064) | +10.616 (0.095) | +0.41, +0.34 |
| Restated quarters served | +0.054 (0.532) | −0.026 (0.774) | +0.03, +0.04 |

The available interaction pattern does not consistently reproduce the paper’s positive severity-interaction results. The small sample and 11 clusters constrain inference. I found no basis for finite Table 6 estimates, so they remain excluded.

## Corrections and final status

Two concrete construction issues were repaired: code-8 zeros now require the aggregate field pattern actually observed in the TFN records, and missing transaction dates cannot count as owner activity before or after the restatement window. These restrictions leave the observed primary and strict seller support counts unchanged. The earlier stale Table 6 log references were replaced with direct diagnostic evidence bound to the current handoff hash. Design and submission assumptions now agree with the rebuilt counts and current results.

The final validation with results is recorded in the attempt’s runner state after the narrative sync. No invalid Table 6 estimate is included in any export.
