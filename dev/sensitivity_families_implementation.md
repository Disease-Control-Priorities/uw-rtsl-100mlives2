# Six intervention sensitivity families: registry, derivations and implementation decisions

Task: `dev/claude_code_02_six_sensitivities_update_manuscript.md`. Work started 2026-12-01. This note records
the scenario registry, the shared-pathway derivation, the assumptions of each family and the execution and
validation design. Section 8 records what was executed.

## 1. Reference identity (verified before any edit)

| Item | Value |
|---|---|
| Production run (corrected reference) | `output/out_model/`, run `20261130-191631-afd90a2e`, status complete, 190/190 country files match their manifest md5s |
| Parameters | `model_params_reference()`, config `reference`, fingerprint `e438d45578c3ad0a40720b4d688c3f00`; statin adherence primary 0.575, secondary 0.644 |
| Code at that run | runner `5bef9980…`, engine `3b130717…`, parameter file `ad8a315e…` (identical to the files on disk before this task) |
| Baseline / calibration | baseline `20261130-191631-3b25b79e`, calibration `20261123-120744-3fcb9cbd`, coherent trends, CF share 0.8 |
| Existing trend sensitivities | `ihme_foresight`, `lc`, `no_trends` complete against that run, same engine/parameter md5s and fingerprint |
| Legacy 0.664 outputs | archived in `output/archive/legacy_adh0664_20261123/` (different run ids; never read here) |
| Engine equivalence (legacy config) | `output/diagnostics/stage7_engine/equivalence_record.rds` (190/190 within tolerance) |

## 2. Scenario registry

All variants start from `model_params_reference()`; only the listed fields change. Every variant is compared with
the production business-as-usual (BAU) run, which no intervention parameter can change. Unaffected standalone
interventions are taken from the production run (section 6 shows why this is valid). "Runs" are the scenarios
simulated for every country; the other columns of the results table come from the production run.

| Family (file) | Variant id | Change from the reference | Runs | Type |
|---|---|---|---|---|
| `sbp_target` (8.4) | `sbp120_nodiab` | `hypertension$achieved_sbp["nodiabetes"]` 130–139 → 120–129; derived: `achieved_sbp_baseline` = reference targets (people controlled at baseline keep their reference effect) | `bp_only`, `all_four` | parameter (treatment intensity) |
| `scaleup_shape` (8.5) | `htn_backloaded`, `htn_s_shaped` | `hypertension$shape` linear → `backloaded` (x²) / `s_shaped` (3x² − 2x³) | `bp_only`, `all_four` | implementation |
| | `sodium_backloaded`, `sodium_s_shaped` | `sodium$shape` | `sodium_only`, `all_four` | implementation |
| | `statins_backloaded`, `statins_s_shaped` | `statins$shape` | `statins_only`, `all_four` | implementation |
| `shared_pathway` (8.6) | `overlap50`, `overlap100` | `bp_evidence$joint_pathway` multiplicative → `overlap`; derived: `bp_evidence$overlap_attenuation` 0.5 / 1 | `bp_sodium`, `all_four` | structural / stress test |
| `partial_achievement` (8.7) | `htn_half`, `sodium_half`, `tfa_half`, `statins_half` | `<intervention>$achievement` 1 → 0.5 | standalone, `all_four` | implementation |
| | `all_half` (package scenario) | all four `achievement` 1 → 0.5 | `all_four` | implementation (package) |
| `implementation_delay` (8.8) | `htn_delay5` | `hypertension$target_year` 2040 → 2045 | `bp_only`, `all_four` | implementation |
| | `sodium_delay5` | `sodium$target_year` 2030 → 2035 | `sodium_only`, `all_four` | implementation |
| | `tfa_delay5` | `tfa$start_year` 2028 → 2033 | `tfa_only`, `all_four` | implementation |
| `statin_adherence` (8.9) | `primary_lower`, `primary_upper` | `statins$adherence_primary` 0.575 → 0.486 / 0.663 | `statins_only`, `all_four` | parameter |
| | `secondary_lower`, `secondary_upper` | `statins$adherence_secondary` 0.644 → 0.596 / 0.692 | `statins_only`, `all_four` | parameter |

41 scenario × 190-country runs. Pilot-only check variants (never reported): `shared_pathway/overlap0`
(overlap pathway with attenuation 0) and `shared_pathway/overlap100_nosodium` (attenuation 1, sodium reduction 0).

The existing mortality-trend analyses (`ihme_foresight`, `lc`, `no_trends`; Table S8) are reported unchanged, each
against its own BAU. They change several prospective assumptions at once (background mortality and/or the CF
trend), not one parameter.

## 3. Engine support (narrow, default-preserving)

`code/7.0_model_engine.R` and `code/7.1_model_params.R` gained only:

- `scaleup_fraction()`: shapes `backloaded` f(x) = x² and `s_shaped` f(x) = 3x² − 2x³ on the existing inclusive-year
  fraction x = clamp((year − start + 1)/(target − start + 1), 0, 1); the value is `level · f(x)`, 0 before the start
  year and `level` from the target year on. The linear branch keeps the reference arithmetic (`level · steps / total`,
  capped at `level`) byte for byte.
- Hypertension: optional `achieved_sbp_baseline` (absent in the reference = `achieved_sbp`). When present and
  different, the incremental effect uses the new achieved bin for the newly controlled and the baseline bin for the
  people controlled at baseline: h_b = E_b^new (c_t − c_0) / (1 − E_b^base c_0). With equal tables the existing call
  `apply_coverage_adjustment(E_b, c_t, c_0)` is used unchanged.
- Joint BP pathway `overlap` with `overlap_attenuation` θ ∈ [0, 1] (section 4). The multiplicative branch is
  untouched; the overlap branch runs only when requested. Hypertension and sodium modules return their per-bin
  quantities only when asked (`keep_bins = TRUE`).
- `validate_model_params()` accepts the new shapes, the overlap pathway (with θ) and `achieved_sbp_baseline`;
  `run_model()` accepts them and builds the second Ettehad table only when needed.

The reference parameter list is unchanged (same fingerprint `e438d455…`). Reference-configuration equivalence of the
extended engine against the production files is checked before any family runs (section 6).

## 4. Shared sodium–treatment pathway: derivation

Notation, for one stratum (country, age, sex, cause, year). SBP bins b with shares p_b (normal SBP distribution of
the BP input). Baseline incidence is split as IR_b = RR_b · IR / α with α = Σ p_b RR_b (GBD RRs), so Σ p_b IR_b = IR.
Risk weights q_b = p_b IR_b / IR sum to one.

Reference hypertension module (eligible bins b ≥ 140 mmHg). Baseline control c_0 and scenario control c_t apply to
the eligible bins; E_b is the diabetes-weighted Ettehad effect of moving from bin b to the achieved bin
(1 − Π RR10 over the 10-mmHg steps, `build_ettehad_effects()`). The model treats a share c_0 of each eligible bin as
controlled at baseline, so the untreated risk u_b satisfies IR_b = u_b (1 − E_b c_0). Under c_t,
u_b (1 − E_b c_t) = IR_b (1 − h_b), h_b = E_b (c_t − c_0) / (1 − E_b c_0), and ε_H = Σ q_b (1 − h_b).

Reference sodium module. The SBP fall Δ (mmHg; 2.8 or 1.0 mmHg per g/day weighted by raised-BP prevalence, times
the planned floor-limited intake reduction) is the same in every bin of the stratum; s_b = (1 − RR10_b) Δ / 10 with
the Ettehad RR of the bin's baseline category; ε_S = Σ q_b (1 − s_b). No case-fatality effect.

Reference joint effect: ε_HS = ε_H · ε_S (product of stratum-level ratios). Sodium's reduction within the joint
scenario is R_S = ε_H (1 − ε_S); the medication effect is unchanged by sodium.

Population accounting within bin b (shares of the bin): untreated 1 − c_t at risk u_b; controlled at baseline c_0
at u_b (1 − E_b); newly controlled c_t − c_0 at u_b (1 − E_b). As shares of the bin's baseline incidence IR_b these
are (1 − c_t)/(1 − E_b c_0), c_0 (1 − E_b)/(1 − E_b c_0) and w_b = (c_t − c_0)(1 − E_b)/(1 − E_b c_0); they sum to
1 − h_b. Because (1 − h_b) − w_b = [(1 − c_t) + c_0 (1 − E_b)]/(1 − E_b c_0) ≥ 0, 0 ≤ w_b ≤ 1 − h_b.

Sequential calculation (sodium-shifted SBP before medication), with the original treatment eligibility and
incremental coverage preserved:

- Untreated people keep the reference sodium effect s_b; people controlled at baseline keep theirs (their regimen
  and its reference representation do not change).
- Newly controlled people. What sodium adds depends on what the medication target represents:
  1. **Fixed final SBP.** The model defines treatment as reaching a fixed achieved bin (130–139 mmHg without
     diabetes, 120–129 with diabetes) from the untreated bin; that is how the Ettehad effect table is built. Titrated
     to that target, their final SBP and risk u_b (1 − E_b) do not depend on a pre-treatment sodium shift, so sodium
     adds nothing for them: its whole incremental reduction within this subgroup is removed.
  2. **Medication-induced decrement.** If the drug lowers SBP by a fixed amount, sodium lowers the treated SBP by a
     further Δ, and its benefit would be (1 − RR10_T) Δ/10 at the achieved category T. That evaluates the Ettehad
     subgroup RRs at post-treatment SBP as a continuous dose-response curve. They are not one: for coronary heart
     disease the RR per 10 mmHg is 0.55 at < 130 mmHg but 0.82 at ≥ 160; for heart failure 0.96 at 150–159; the stroke
     RR at < 130 has a 95% CI of 0.27–1.57. This reading would mostly propagate subgroup imprecision, and the task
     excludes it.

The inputs cannot tell which reading holds (practice mixes titration to target and fixed regimens), and the
reference multiplies stratum-level ratios, so even a bin-level calculation with no overlap would differ from it
(Σ q_b (1 − h_b)(1 − s_b) ≠ ε_H ε_S unless h and s are uncorrelated across bins). A coherent sequential method that
reduces to the reference when overlap is absent therefore cannot be built from the existing inputs without one of
those two assumptions. We implement the **overlap stress test** instead:

- Newly controlled share of sodium's joint reduction, weighted by modeled risk:
  φ = Σ_b q_b w_b s_b / Σ_b q_b (1 − h_b) s_b, with φ = 0 when the denominator is 0. 0 ≤ φ ≤ 1.
- Attenuation θ (0.5 or 1) of that share: ε_HS(θ) = ε_H ε_S + θ φ ε_H (1 − ε_S) = ε_H [1 − (1 − θ φ)(1 − ε_S)].
- Incidence only; case fatality and every other intervention unchanged.

Properties: ε_H ε_S ≤ ε_HS(θ) ≤ ε_H ≤ 1 (valid probabilities; it attenuates the risk reduction, not the RR).
θ = 0 gives ε_H ε_S exactly (the multiplicative reference; the added term is exactly zero; the pilot reproduced the
production files bit for bit). With no sodium reduction ε_S = Σ_b q_b = 1 up to rounding, so ε_HS = ε_H to
floating-point precision (pilot check with tolerances 1e-12 on ratios and 1e-9 relative on states; an exact check
failed on rounding only). Countries with baseline control at or above the
target have c_t = c_0, w_b = 0, φ = 0. The standalone hypertension and sodium scenarios are unchanged. What is
removed in the joint scenarios is sodium's reduction among the newly controlled; the medication effect is untouched,
so the change in deaths delayed is attributed to the sodium–treatment overlap. θ = 1 corresponds to reading 1
(fixed final SBP) applied to the reference's own sodium reduction; θ = 0.5 is an intermediate assumption. Both are
assumptions about overlap, not measured overlap, and a difference from the reference does not show that the
reference is biased.

## 5. Other families: assumptions and checks

- **A, achieved SBP < 130 (`sbp_target`).** Eligibility (untreated bins ≥ 140 mmHg), baseline control (NCD-RisC
  control, unrelabelled), the coverage increment and dates are unchanged. Only newly controlled adults without
  diabetes reach 120–129 mmHg; the extra 10-mmHg step uses the existing Ettehad mapping (RR of the 130–139 category,
  the same step the diabetes group already takes). The diabetes group already reaches 120–129 and is unchanged. People
  controlled at baseline keep the reference effect (`achieved_sbp_baseline`). The per-control case-fatality factors do
  not depend on the achieved SBP and are unchanged. This is intensified treatment of the same eligible population,
  not a lower diagnostic or eligibility threshold.
- **B, nonlinear scale-up (`scaleup_shape`).** Shapes apply to the increment above baseline (coverage) or to the
  planned intake reduction (sodium); baseline before the start year, start year, final target and target year are
  the reference's, and targets are held after the target year. The first implementation year changes too: sodium
  x(2026) = 0.2, so the fraction achieved in 2026 is 0.04 (x²) or 0.104 (3x² − 2x³) instead of 0.2; hypertension
  x(2026) = 1/15, statins 1/25. TFA keeps its one-step policy. With the inclusive-year fraction x_k = k/N
  (k = 1…N), Σ(3x_k² − 2x_k³) = Σx_k = (N + 1)/2 exactly: the S-shaped path delivers the same cumulative scale-up as
  the linear one, shifted to later years (when more people are at risk), so its effect can be slightly positive;
  the back-loaded path delivers less (Σx_k² < Σx_k). The pilot showed exactly this (S-shaped +, back-loaded −), so
  the text states the back-loaded direction and only the size of the S-shaped change.
- **D, 50% achievement (`partial_achievement`).** Coverage: target = baseline + 0.5 · max(reference target −
  baseline, 0). Sodium: the reference floor-limited reduction (30% of intake, never below 2 g/day) is computed first
  and then halved, so intake ends halfway between baseline and the reference target. TFA: the additional exposure
  reduction from 2028 is halved; countries already at zero (existing policies, embedded in the intake input) are
  unchanged. Shapes and dates unchanged. Because every module's risk reduction is linear in its increment, each
  standalone variant must satisfy 1 − ε = 0.5 (1 − ε_reference) in every stratum (checked). The `all_half` variant
  is a package implementation scenario, not a one-way analysis.
- **E, five-year delays (`implementation_delay`).** Hypertension target year 2040 → 2045, sodium 2030 → 2035 (start
  2026, targets and linear shape kept; slower annual increments). TFA incremental policy 2028 → 2033 (reference start
  year verified as 2028 in `model_params_reference()`); existing policies are in the intake input and in BAU and are
  not moved. Outcome horizon stays 2026–2050.
- **F, statin adherence (`statin_adherence`).** Basios et al. 2025 95% confidence limits, one at a time: primary
  0.486 / 0.663 (secondary 0.644), secondary 0.596 / 0.692 (primary 0.575). Adherence scales the trial effect, a
  modeling assumption; achieved hypertension control receives no adherence discount.

## 6. Execution and provenance

- **Engine check** (`run_dsa_engine_check()` in `code/8.0_sensitivity_helpers.R`): a fresh R process rebuilds the
  stage-6 baseline with the production switches, runs the extended engine with `model_params_reference()` for all
  190 countries and all 8 scenarios, and compares every file with the production file (md5, then content). The
  record `output/uncertainty/dsa/engine_check/engine_check_manifest.rds` holds the engine, parameter and runner
  md5s it validated, the production run id, the baseline signature and content fingerprints of `b_rates`,
  `data.in` and `inc`. Families refuse to run (and the artifact builder refuses their results) unless such a record
  matches the current engine and parameter md5s. Because BAU and every unaffected scenario are then bit-identical to
  production, the families run only the affected scenarios and reuse production BAU and unaffected standalone
  results.
- **Families**: each subfile, sourced from the repository root in a fresh R session, runs its family in a child R
  process (stage 6 once, then each variant through `run_model()` with explicit parameters). Outputs:
  `output/uncertainty/dsa/<family>/<variant>/out_model/model_output_part_<Country>.rds` (stage-7 schema, run scenarios
  only), `variant_manifest.rds`, `aggregates.rds` (deaths by location × scenario × cause × sex × age group × year,
  2019–2050); `output/uncertainty/dsa/<family>/family_manifest.rds`, `family_spec.rds`, `family_run.log`. Pilots go
  to `output/uncertainty/dsa/pilot/<family>/` with status `pilot`.
- **Manifests** record the resolved parameters and the machine-generated differences from the reference, the
  scientific description and type, the engine/parameter/runner/master/stage-6/helper/subfile md5s, input md5s,
  the production run id and reference fingerprint, the engine-check record, countries, scenarios, status,
  timestamps, units and all validation checks.
- **Validation per variant** (all countries): every expected file, written by this run, schema, location, scenario
  set, complete unique grid, finite and non-negative states, effect ratios in [0, 1], pop and all-cause deaths
  shared across the four cause models; family-specific checks against the production files (sections 4–5); no change
  to `b_rates`, `data.in`, `inc` or the inputs during the family; code and inputs unchanged since launch; production
  outputs and inputs hashed before and after (any change stops).
- **Pilot** (5 countries: Canada, Turkey, Azerbaijan, Egypt, Bolivia) runs all 8 scenarios and also checks that BAU
  and the unaffected scenarios are bit-identical to production.

## 7. Reporting

Table S12 (all variants: family, setting, evaluated intervention, reference and alternative value, BAU deaths,
intervention deaths, deaths delayed 2026–2050, change from the reference (absolute and %), deaths delayed as % of
the scenario's own BAU; the three trend alternatives are repeated from Table S8 for the package), a by-cause companion
CSV, and Figure S7 (tornado of the change in package deaths delayed, three panels: statin adherence; implementation
and structural scenarios; mortality-trend alternatives). Built by `reports/manuscript-100mlives2-artifacts.Rmd`
from the manifests and aggregates only after their provenance checks pass.

## 8. Execution record

### 8.1 Static checks and pilots (2026-12-01)

- Static (setup-only session): reference fingerprint unchanged (`e438d455…`); every variant validates and its
  machine-generated diff equals its declared changes; the linear branch of `scaleup_fraction()` is identical to the
  original arithmetic over 2,000 random draws; sodium 2026 fractions 0.04 / 0.104; unknown shapes, an overlap pathway
  without attenuation and an attenuation with the multiplicative pathway are refused.
- Engine-check pilot (Canada, Turkey, Azerbaijan, Egypt, Bolivia; all 8 scenarios; reference parameters): 5/5 files
  md5-identical to production; 3.5 min. A first attempt failed only on the check of input mutation, which serialized
  whole data.tables and so saw data.table's auto-index attributes; it now fingerprints content.
- Family pilots (same 5 countries, all 8 scenarios per variant, each started from the repository root by sourcing the
  subfile in a fresh R session): every variant passed every generic check, the pilot identity of BAU and unaffected
  scenarios with production, and its family checks. Run times: sbp_target 3.9 min, scaleup_shape 9.1, shared_pathway
  6.8, partial_achievement 7.1, implementation_delay 5.2, statin_adherence 6.1 (stage 6 ≈ 2.5 min each; ≈ 0.9–1.1 min
  per variant). Findings used in the text: S-shaped scale-up slightly increased deaths delayed (section 5, B); 50%
  achievement exactly halved every standalone risk reduction (max deviation < 1e-12); `overlap0` reproduced the
  production files bit for bit. `overlap100_nosodium` first failed an exact-equality check on rounding only (its
  `bp_sodium` deaths delayed equal the production `bp_only` ones); the check now uses tolerances (section 4) and the
  shared_pathway pilot was rerun before the full runs.

### 8.2 Full runs

- Engine check (`Rscript "code/0. master.R"`-equivalent setup + `run_dsa_engine_check()`, 3 workers): run
  `20261201-124000-b75d22bf`, status complete, 190/190 countries × 8 scenarios md5-identical to the production files
  (engine `19ac0958…`, parameter file `fe9e114f…`, runner unchanged `5bef9980…`); 29.2 min; temporary outputs removed.

- First family run (sbp_target, 14.0 min): the variant itself completed for 190/190 countries, but validation failed
  on "non-negative states" (16 cells). These cells are pre-existing in the production run, identically in all eight
  scenarios including BAU: the 2017 seed state `well = Nx · (1 − PREVt0 − BG.mx)` is negative at ages 93–95 for IHD
  in Georgia, the Republic of Korea and Trinidad and Tobago (largest −129 persons), and Georgia's 2018 IHD new cases
  derived from it are negative (−11.7). Those cohorts leave the model before 2026, so the 2026–2050 results are
  unaffected; the stage-7 seed equations were not changed (out of scope). The chain was stopped, the check was
  changed to reject only negative cells that differ from the production rows (pre-existing cells are counted in the
  manifest), tested (0 new cells in the three countries; an injected negative is caught), and the six families were
  rerun from the start. The engine-check record stayed valid (engine and parameter files unchanged).

- Six families, each started from the repository root with `Rscript -e "source('code/8.<n>_sensitivity_<family>.R')"`
  (3 workers, one family at a time), all status complete, every check passed for 190/190 countries:
  sbp_target 14.4 min, partial_achievement 48.9, implementation_delay 32.8, statin_adherence 40.2,
  shared_pathway 30.0, scaleup_shape 63.4 (≈ 8.5–12.6 min per variant; total 3.8 h after the 29-min engine check).

Package deaths delayed, 2026–2050 (millions; reference 85.54, production BAU 581.46; change = variant − reference):

| Variant | Package | Change | Affected standalone (change) |
|---|---:|---:|---|
| A sbp120_nodiab | 89.06 | +3.52 | hypertension 59.09 (+3.79) |
| B htn back-loaded / S-shaped | 79.70 / 85.79 | −5.84 / +0.25 | hypertension −6.14 / +0.30 |
| B sodium back-loaded / S-shaped | 84.83 / 85.54 | −0.71 / +0.005 | sodium −0.73 / +0.008 |
| B statins back-loaded / S-shaped | 83.46 / 85.72 | −2.07 / +0.18 | statins −2.24 / +0.23 |
| C overlap 50% / 100% | 84.68 / 83.82 | −0.86 / −1.72 | hypertension + sodium −0.88 / −1.75 |
| D htn / sodium / TFA / statins at 50% | 59.41 / 76.19 / 83.79 / 81.65 | −26.13 / −9.34 / −1.75 / −3.89 | −27.87 / −10.85 / −1.94 / −4.34 |
| D all four at 50% (package) | 43.44 | −42.09 | — |
| E htn 2045 / sodium 2035 / TFA 2033 | 78.92 / 83.24 / 85.01 | −6.62 / −2.29 / −0.53 | −7.02 / −2.43 / −0.52 |
| F primary 0.486 / 0.663 | 85.40 / 85.68 | −0.14 / +0.14 | statins −0.17 / +0.16 |
| F secondary 0.596 / 0.692 | 85.02 / 86.06 | −0.52 / +0.52 | statins −0.57 / +0.58 |

Hypertension control remains the single intervention with the most deaths delayed in every variant (lowest:
27.4 million at 50% achievement vs 21.6 for sodium). Artifacts, Table S12 and Figure S7: section 8.3.

### 8.3 Artifacts and manuscript

- `reports/manuscript-100mlives2-artifacts.Rmd` now reads the resolved reference parameters from
  `output/out_model/model_run_manifest.rds` (`$params`) instead of regex constants from the old runner, checks the
  corrected adherence (0.575 / 0.644), extends the Table S8 provenance check to engine/parameter md5s and fingerprint,
  and adds section 19b (Table S12, its by-cause companion, Figure S7, 25 `sens12_*` scalars, direction and ranking
  checks, provenance and integrity checks). It refuses Table S12 unless the engine check, every family and variant
  manifest, every country-file and aggregate md5, the inputs, the baseline and the production run match.
- Build (artifact-first): artifacts 9.2 min, manuscript render to `manuscript/manuscript-100mlives2.docx`; every
  integrity check passed. Independent cross-check: builder totals (aggregates + production BAU) equal the family
  children's totals (country files + production files) within 2e-11 million; reference rows equal Table 2
  (package 85.54, hypertension 55.30, sodium 21.59, TFA 3.85, statins 8.65 million); trend rows equal Table S8;
  24 Figure S7 bars = 24 package rows. Hemorrhagic stroke accounts for 25–36% of the package change in the
  blood-pressure variants.
- Manuscript: secondary adherence 64.4% (Methods, math supplement); Methods sensitivity paragraph; Results
  paragraph; Discussion (shared pathway, timing) and limitations (second, third, sixth, seventh) revised with
  "Previous wording" comments 80–85 and REV-46 to REV-50; supplement section "Intervention sensitivity analyses"
  placed after Table S11 so that Table S12 and Figure S7 appear in numerical order.

### 8.4 Remaining issues (not changed here)

- Stage-7 seed state: `well` is negative in 2017 at ages 93–95 for IHD in Georgia, the Republic of Korea and Trinidad
  and Tobago (and Georgia's 2018 IHD new cases), in every scenario of the production run; outside 2026–2050.
- The 95% confidence limits of the adherence values were supplied with the task and could not be checked against the
  full text of Basios et al. 2025 (REVIEW_PENDING in the manuscript).
- Pre-existing 2026-11 revision spans that begin with a space (`[ text]{.mark}`) lose that space in Word (for example
  "forecastor from the cited studies", "prevention(57.5%)"); the spans added here put the space outside.
- `CLAUDE.md` still describes the pre-engine runner and does not list code/8.4–8.9 or the engine check.
