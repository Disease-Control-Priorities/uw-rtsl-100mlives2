# Stage-7 engine refactor, equivalence and statin-adherence correction

Implementation record for the task in `dev/claude_code_01_refactor_runner_correct_adherence.md`
(Phase I: common parameterized engine and equivalence; Phase II: secondary statin adherence 0.664 → 0.644
and reruns of the reference and the three existing mortality-trend sensitivities). Work done 2026-11-30.
No manuscript or report source was edited and nothing was rendered.

## 1. Status

| Item | Status |
|---|---|
| Extraction into `code/7.0_model_engine.R` + `code/7.1_model_params.R`, thin runner | Done |
| Equivalence of the engine with legacy parameters vs preserved production outputs | Done: 190/190 countries × 8 scenarios within prespecified tolerances. Two floating-point conventions explain every differing cell; with both restored the files are bit-identical (20 countries checked) |
| Warning/error handling (operational) | Done: warnings logged, the country goes on; failures and failed saves recorded; run marked incomplete |
| Secondary adherence 0.664 → 0.644 (primary 0.575 unchanged) | Done in `model_params_reference()`; legacy kept as `model_params_legacy()` |
| Legacy results archived | Done: `output/archive/legacy_adh0664_20261123/` (1,564 files, md5-verified) |
| Corrected reference rerun (`output/out_model/`) | Done: run `20261130-191631-afd90a2e`, status complete, 190/190 countries, 0 warnings |
| Corrected existing mortality-trend sensitivities (`output/uncertainty/dsa/`) | Done: `ihme_foresight`, `lc`, `no_trends` all status complete, 190/190 countries, every check passed, 0 warnings, against production run `20261130-191631-afd90a2e` |
| Publication reporting (artifact builder, manuscript, tables, figures) | **Not done (out of scope).** The current publication artifacts still reflect the legacy 0.664 reference; see section 9 |

## 2. Numerical impact of the adherence correction

Global cumulative deaths 2026–2050 (190 countries, all four causes, ages 20–95, persons; deaths delayed =
BAU deaths − scenario deaths; no row of either run is non-finite). Source:
`output/diagnostics/stage7_engine/adherence_correction_*.csv`.

| Scenario | Deaths delayed, legacy 0.664 | Deaths delayed, corrected 0.644 | Change | % of BAU (corrected) |
|---|---:|---:|---:|---:|
| BAU deaths | 581,457,784 | 581,457,784 | 0 | — |
| Statins only | 8,886,439 | 8,646,344 | −240,095 (−2.70%) | 1.49% |
| All four | 85,754,727 | 85,537,904 | −216,823 (−0.25%) | 14.71% |
| BP only / sodium only / TFA only | 55,300,257 / 21,586,978 / 3,853,953 | unchanged | 0 | 9.51% / 3.71% / 0.66% |
| BP + sodium / BP + sodium + TFA | 74,229,829 / 77,791,161 | unchanged | 0 | 12.77% / 13.38% |

By cause, statins only (legacy → corrected): IHD 8,467,547 → 8,227,654; ischaemic stroke 672,786 → 665,694;
HHD −104,563 → −101,759 and haemorrhagic stroke −149,330 → −145,246 (more deaths from these causes among the
people statins keep alive, through the shared population). All four: IHD 34,842,238 → 34,627,605, ischaemic
stroke 19,482,625 → 19,475,873, HHD 9,052,367 → 9,054,358, haemorrhagic stroke 22,377,497 → 22,380,067.

BAU is unchanged: bit-identical to the archived legacy production files in all 190 countries. The five
scenarios without statins are bit-identical to the Phase I equivalence run (same engine and inputs), i.e. they
differ from legacy only by the floating-point conventions of section 7.

Existing mortality-trend sensitivities (each block against its own BAU, 2026–2050; source:
`output/diagnostics/stage7_engine/dsa_adherence_correction_*.csv`):

| Analysis | BAU deaths (unchanged) | Statins only: legacy → corrected | All four: legacy → corrected |
|---|---:|---:|---:|
| Base (production) | 581,457,784 | 8,886,439 → 8,646,344 (−240,095, −2.70%) | 85,754,727 → 85,537,904 (−216,823, −0.25%) |
| `ihme_foresight` | 551,860,784 | 8,535,771 → 8,302,848 (−232,923, −2.73%) | 81,897,633 → 81,688,270 (−209,363, −0.26%) |
| `lc` | 670,836,875 | 10,390,517 → 10,112,836 (−277,681, −2.67%) | 95,784,537 → 95,531,469 (−253,068, −0.26%) |
| `no_trends` | 639,614,817 | 9,942,501 → 9,676,065 (−266,436, −2.68%) | 90,850,464 → 90,608,101 (−242,364, −0.27%) |

In every analysis the BAU files are bit-identical to the archived legacy files (190/190 countries each), and
the 2026–2050 totals of the five scenarios without statins equal the legacy totals exactly.

## 3. Engine API

`code/7.0_model_engine.R` defines functions only (sourcing it reads no data, starts no cluster, changes no
object and writes nothing; checked, section 7). Main entry points:

| Function | Role |
|---|---|
| `model_input_paths(wd, wd_code, wd_data, wd_raw)` | Paths of the engine, the parameter file and every intervention input |
| `load_model_inputs(paths)` | Reads GBD SBP RRs, Ettehad 10-mmHg RRs and stored effect table, hypertension control, sodium, TFA, statin and AF inputs; records md5s |
| `build_ettehad_effects(rr_table, achieved_targets, eligible_bins, bp_bins, bin_map, cause_map)` | Per-bin RR per 10 mmHg (sodium module) and the treatment-effect table (hypertension module) for given achieved-SBP targets |
| `scaleup_fraction(year, start_year, target_year, shape, level = 1)` | Inclusive-year scale-up `x = clamp((year − start + 1)/(target − start + 1), 0, 1)`; returns `level·x` (linear only) |
| `prepare_bp_inputs()`, `model_countries()`, `country_context()` | BP input with current sodium intake; modelled countries (all of stage 6's BP input minus `excluded_locations`); one country's copied inputs |
| `calculate_antihypertensive_impact()`, `calculate_sodium_impact()`, `calculate_tfa_impact()`, `calculate_statins_impact()` | The four intervention modules (equations unchanged) |
| `project_country(Country, interventions, ctx, params)` | Well/sick/dead projection for one scenario (formerly `project.all`) |
| `run_country_scenarios()`, `run_country_job()` | All scenarios of a country; log, warnings, errors and save |
| `run_model(params, scenarios, countries, inputs, rates, bp, out_dir, workers, worker_log = NULL)` | Every country: writes `model_output_part_<Country>.rds` and `log_<Country>.txt`, returns the run record |
| `model_fingerprint(x)` | md5 of a serialized R object (parameter and scenario fingerprints) |

`run_model()` builds one job per country (that country's rates, BP input, coverage and intervention rows,
all copies), so a worker receives one country at a time instead of the whole `b_rates`. With `workers > 1`
each PSOCK worker sources the engine file (md5-checked against the copy loaded in the session), loads
data.table and dplyr and uses one data.table thread; no `clusterExport` list has to be maintained.
`workers = 1` runs in the calling session. The record returned has `status` ("complete" only if every
country ran every scenario and saved), per-country status, warnings and errors, the resolved parameters and
their fingerprint, the scenario fingerprint, input md5s and the Ettehad check.

Probability guards keep their meanings and order: (1) input guard on the stage-6 rates (IR or CF ≥ 1 →
`guards$input_cap` 0.99, < 0 → 0); (2) after all interventions (IR or CF > `guards$post_intervention_cap`
0.99 → 0.99); (3) non-negativity of states in the annual transition (part of the state equations).

## 4. Parameters and scenarios

`code/7.1_model_params.R` is the single definition of every scientific setting (no default is repeated
in the master, the runner or the stage-8 files; checked by search):

- `model_params_reference()` — sections `meta` (config name, basis, dated changes), `model` (2017–2050,
  causes, SBP bins, entry/open age, BP-input rows per year, excluded locations Greenland and Bermuda),
  `bp_evidence` (Ettehad cause and bin maps, reference-table tolerance, `joint_pathway = "multiplicative"`),
  `hypertension` (target 0.50 by 2040 from 2026, linear, achievement 1, baseline year 2024, eligible bins
  ≥ 140 mmHg, achieved SBP 130–139 without diabetes / 120–129 with diabetes, CF factors IHD 0.24,
  ischaemic stroke 0.36, haemorrhagic stroke 0.76, HHD 0.20), `sodium` (30% by 2030 from 2026, linear,
  achievement 1, floor 2 g/day, baseline year 2024, 2.8 and 1.0 mmHg per g, RR step 10 mmHg), `tfa`
  (target 0% energy from 2028, achievement 1, IHD only, age-specific RR per 1% energy 1.21 … 1.07),
  `statins` (60% by 2050 from 2026, linear, achievement 1, baseline year 2024, adherence primary 0.575 /
  secondary 0.644, CTT RRs IR IHD 0.74, IR stroke 0.80, CF IHD 0.80, CF stroke 0.96, default AFs 0.1497 /
  0.1161, age ≥ 40, atherosclerotic share 0.60), `guards` (0.99, 0.99). Sources and units are commented
  next to each value.
- `model_params_legacy()` — the reference with `statins$adherence_secondary = 0.664`
  (config `legacy_2026-11-23_adh0664`); reproduces the archived results only, never a default.
- `model_scenarios_reference()` — `baseline`, `bp_only`, `sodium_only`, `tfa_only`, `statins_only`,
  `bp_sodium`, `bp_sodium_tfa`, `all_four` (unchanged names and intervention labels).
- `model_run_defaults()` — `workers = 3`.
- `validate_model_params()` — stops on a missing or malformed setting.

Interfaces exposed for the planned sensitivity families, without their non-reference algorithms:
`achievement` (each module multiplies its planned increment: coverage increment, floor-limited sodium
reduction, TFA exposure reduction, statin coverage increment; 1 in the reference), `achieved_sbp` and
`eligible_bins` (fed to `build_ettehad_effects()`), start/target years, separate adherences, and the
`shape` and `joint_pathway` fields. Shapes other than `"linear"` and joint pathways other than
`"multiplicative"` are refused by `validate_model_params()`, `run_model()` and `scaleup_fraction()`.
Non-reference values of `achievement` and `achieved_sbp` pass through the existing formulas but were
neither validated nor run in this task. No new sensitivity family was created or run.

Dropped from the old runner as unused: `compare_scenarios()`, `calculate_cumulative_impact()`,
`apply_salt_reduction()`, the non-binding `drugcov` argument, dementia (`aod`) branches (dementia is not
modelled; `run_aod_par = FALSE`) and the commented single-country test.

## 5. Runners and commands

- `code/7. model_100_multiplicative_func_new3_gbd23_noaroc.R` is now a 57-line compatibility runner: sources
  the engine and parameters, checks `params$model$first_year == stage7_first_year`, runs
  `model_params_reference()` and `model_scenarios_reference()` for `model_countries(data.in, params)` into
  `<wd_outp>out_model/`, leaves `scenarios` and `stage7_run` in the global environment and, as before,
  removes the session's data frames afterwards. It keeps the literal `b_rates[location == Country & year>= 2017]`
  in a comment because stage 6 (read only) checks `stage7_first_year` against that text.
- `code/0. master.R`: setup-only mode (`options(rtsl.setup_only = TRUE)` before `source()`, consumed on use,
  or `--setup-only` with Rscript; no stage runs and the caller's workspace is kept); `--stage7-workers=<n>`;
  sources the engine and parameter files in its setup; the stage-7 manifest now records status, runner /
  engine / parameter md5s, the resolved parameters and fingerprint, scenarios, expected countries, input
  md5s, the Ettehad check and per-country status; `--stage7-countries` reruns must match all of these.
- `code/8.0_sensitivity_helpers.R`: the production manifest must be `complete`; runner, engine and
  parameter md5s and the reference-parameter fingerprint must equal production's; the engine and parameter
  files are part of the code md5 checks; the child passes `stage7_workers` / `stage7_worker_log` to the
  runner (the `makeCluster` wrapper is removed); the DSA manifest records the engine run record, parameters
  and fingerprints and requires the engine run to be complete. `code/8. run_sensitivity.R` and
  `code/8.1`–`8.3` are unchanged (scientific definitions untouched).

Commands (repository root):

```
Rscript "code/0. master.R" 6 7                       # corrected reference (3 workers by default)
Rscript "code/0. master.R" 6 7 "--stage7-workers=2"  # fewer workers
Rscript "code/0. master.R" 8                         # the three mortality-trend analyses
Rscript "code/0. master.R" --setup-only              # setup only
```

Standalone use of the engine in R (from the repository root):

```r
options(rtsl.setup_only = TRUE); source("code/0. master.R")   # paths, packages, settings, engine, parameters
source(paste0(wd_code, "6. build_baseline.R"))                  # b_rates, data.in, inc (in memory)
params <- model_params_reference()                               # or model_params_legacy() to reproduce the archive
inputs <- load_model_inputs(model_input_paths(wd, wd_code, wd_data, wd_raw))
rec <- run_model(params, model_scenarios_reference(), model_countries(data.in, params), inputs,
                 rates = b_rates, bp = list(data_in = data.in, inc = inc),
                 out_dir = paste0(wd_temp, "my_run/out_model/"), workers = 3)
```

A standalone sensitivity file: `options(rtsl.setup_only = TRUE); source("code/0. master.R");
source(paste0(wd_code, "8.2_sensitivity_lc.R")); run_dsa_lc()`.

## 6. Outputs, identities and schema

| Set | Path | Identity |
|---|---|---|
| Legacy production (0.664) | `output/archive/legacy_adh0664_20261123/out_model/` | run `20261123-191232-7e0f6eae`, runner md5 `f4776e8bb7998affd7a6d643d45549d4`, calibration `20261123-120744-3fcb9cbd`; also in Git history of `output/out_model/` |
| Legacy stage 8 (0.664) | `output/archive/legacy_adh0664_20261123/dsa/out_model_{ihme_foresight,lc,no_trends}/`, `dsa/pilot/` | runs `20261124-070426-7e5c519a`, `20261124-074453-7b2a7179`, `20261124-082459-cbfe3641` |
| Archive manifest | `output/archive/legacy_adh0664_20261123/ARCHIVE_MANIFEST.{rds,csv}`, `README.md` | every file, original path, md5 verified after the move; a local `.gitignore` keeps the 4.3 GB of model files out of Git |
| Equivalence run (engine + legacy parameters) | `temp/stage7_engine/equivalence/` (`out_model/`, `run_record.rds`, `equivalence_result.rds`, `diagnostic_legacy_conventions.rds`) | engine md5 `0b68668d5d2765b962723cf7c537b333`, parameters `legacy_2026-11-23_adh0664`. The engine then changed in its header comment only (reverting that comment reproduces md5 `0b68668d…`; parsed code identical). temp/ is ignored by Git and can be deleted |
| Equivalence evidence (durable) | `output/diagnostics/stage7_engine/equivalence_*.csv`, `equivalence_record.rds` | per-country comparison, differences by scenario/variable/cause, pilot countries |
| Corrected reference (0.644) | `output/out_model/` + `model_run_manifest.rds` | run `20261130-191631-afd90a2e` (2026-11-30 19:16–19:49 PST), status complete, config `reference`, parameter fingerprint `e438d45578c3ad0a40720b4d688c3f00`, runner md5 `5bef998066b591aedb68d7271023bdb9`, engine `3b130717d87018eeb2dfa42e8a2743b8`, parameter file `ad8a315e85b4f4f90a0b8ef945908438`, baseline `20261130-191631-3b25b79e`, calibration `20261123-120744-3fcb9cbd` |
| Corrected stage 8 (0.644) | `output/uncertainty/dsa/out_model_{ihme_foresight,lc,no_trends}/` + `dsa_manifest.rds` | runs `20261130-195701-87ff81ab` (`ihme_foresight`), `20261130-202907-6c9cb4d6` (`lc`), `20261130-210424-524d0e41` (`no_trends`); each status complete, production run `20261130-191631-afd90a2e`, same runner, engine and parameter md5s and fingerprint `e438d455…`, secondary adherence 0.644. The Norway pilot is in `output/uncertainty/dsa/pilot/` (pilot manifest; artifact builder refuses it) |
| Stage-8 impact | `output/diagnostics/stage7_engine/dsa_corrected_provenance.csv`, `dsa_adherence_correction_*.csv`, `dsa_adherence_correction.rds` | corrected vs legacy per analysis, plus BAU file identity |
| Adherence impact | `output/diagnostics/stage7_engine/adherence_correction_*.csv`, `adherence_correction_impact.rds` | legacy vs corrected, 2026–2050 |

Expected set: 190 countries (`model_countries()`: the 192 locations of stage 6's BP input minus Greenland
and Bermuda) × 8 scenarios; per country 165,376 rows = 8 scenarios × 4 causes × 2 sexes × 76 ages (20–95) ×
34 years (2017–2050). Columns (unchanged): `scenario, age, cause, sex, year, well, sick, newcases, dead,
pop, all.mx, intervention, location, eff_ir, eff_cf`. Units: persons (counts per year), effect ratios
dimensionless. Outcome horizon for reporting: 2026–2050 cumulative deaths.

## 7. Validation

Phase I (engine + `model_params_legacy()` vs the preserved production files, matched by country ×
scenario × year × sex × age × cause; prespecified tolerances: counts `|a − b| ≤ 1e-6 + 1e-9·|b|` persons,
effect ratios `|a − b| ≤ 1e-12`, keys / labels / non-finite pattern exact):

- Same stage-6 baseline: calibration `20261123-120744-3fcb9cbd` and coherent-trend file md5
  `740691065dc9e59305e3423605f9cde1` equal production's; stage 6 accepted the thin runner's first-year text.
- Pilot (7 countries chosen from the data): Canada (highest baseline control, 0.605 ≥ 0.50 target),
  Turkey (lowest sodium, floor binds; no AF row), Azerbaijan (highest positive TFA in 2028), Egypt (TFA
  ban already in BAU: 2.01% in 2017, 0 in 2028), Indonesia (TFA carried forward by stage 4), Norway
  (previous test country), Bolivia (default statin AF). All passed; Canada and Turkey bit-identical.
  Serial (`workers = 1`) and parallel outputs identical (Turkey, Egypt); fingerprints of `b_rates`,
  `data.in`, `inc` and every input unchanged by both runs (no shared-state mutation).
- Full run: 190/190 countries complete in 33.3 min (3 workers), 0 warnings, 0 non-finite rows;
  190/190 pass; same keys, row order, labels and non-finite pattern everywhere; 4 files bit-identical
  (Canada, Iceland, Republic of Korea — baseline control ≥ target — and Turkey). Largest differences:
  1.9e-9 persons absolute, 3.2e-14 relative, 3.3e-16 in effect ratios. BAU, `tfa_only` and
  `statins_only` identical in every country; `sodium_only` differs in 12 countries; the four BP-treatment
  scenarios in 186.
- Explanation (two floating-point conventions, no relaxed tolerance): (a) the rebuilt Ettehad table
  differs from the stored xlsx in one cell (HHD, 160–169 mmHg, no diabetes) by 1.1e-16; it reaches the other
  causes through the shared population (`all.mx`, `pop`). (b) In the sodium target year (2030) the old code
  computed `(x·5)/5`, one rounding unit above `x` for 11 countries' planned reductions (and Comoros' floor-limited
  value); `scaleup_fraction()` caps at `x`, as the old coverage helper always did. Diagnostic: with the stored
  table and the uncapped sodium ramp restored in a session-only override, all 12 sodium countries and 8
  randomly drawn other countries were bit-identical to production; in the pilot, the stored table alone
  made Canada and Azerbaijan bit-identical.
- The production folder was md5-identical before and after every equivalence run.
- Engine sourcing: only functions added; search path, working directory, options, sinks, connections,
  data.table threads, clusters and output/data/temp files unchanged. `scaleup_fraction()` bit-identical to
  the old coverage helper (2,000 levels × two windows). Setup-only master: no stage objects, caller objects
  kept, option reset; `--setup-only 7` refused. Master stage-7 block dry run (2 countries into temp):
  complete manifest; `--stage7-countries` rerun accepted and recorded.

Phase II (corrected reference, `output/out_model/`):

- Master run `Rscript "code/0. master.R" 6 7 "--stage7-workers=3"`: same calibration and trend file as before;
  190/190 countries complete in 32.5 min, 0 warnings; manifest status complete, every file written by the
  run, Ettehad reference-table check 1.1e-16.
- Resolved parameters in the manifest: adherence primary 0.575, secondary 0.644; every other value equals
  the legacy configuration (the two configurations differ only in `statins$adherence_secondary` and `meta`).
- BAU bit-identical to the legacy production files (190/190). The five scenarios without statins are
  bit-identical to the Phase I equivalence run.
- Statin scenarios (`statins_only`, `all_four`) vs the equivalence run: no state changed before 2026 or below
  age 40; IHD and ischaemic-stroke rows change directly, HHD and haemorrhagic-stroke rows only through the
  shared population; `eff_ir` unchanged (primary adherence unchanged); `eff_cf` changes on IHD and ischaemic
  stroke only (`adherence_correction_locality_by_country.csv`).
- Stage-8 integration pilot (`--dsa=no_trends --dsa-pilot=Norway`, 2.9 min): all 13 checks passed, including
  "stage-7 engine run complete" and "stage-7 run used the production parameters"; 443 production files
  unchanged.
- Stage 8 (`Rscript "code/0. master.R" 8`, 3 workers, one analysis at a time): the three analyses are complete,
  all checks passed, 0 warnings, 0 non-finite rows. The 443 production outputs and inputs were hashed before
  and after each child and did not change. Inputs other than the trends are identical across the analyses.
  Every DSA manifest records the production run, identical runner, engine and parameter md5s and fingerprint,
  and secondary adherence 0.644.

## 8. Adherence evidence and unresolved evidence issues

Basios et al. 2025, *Eur J Prev Cardiol*, doi:10.1093/eurjpc/zwaf769 (`@Basios2025` in
`manuscript/references.bib`). Checked on the publisher page on 2026-11-30: the lay summary states 57.5% in
primary prevention and 64.4% in secondary prevention (good adherence: ≥ 80% of medication use, mostly PDC or
MPR); overall 62.4% (95% CI 58.3–66.5%). The confidence intervals supplied with the task (primary 48.6–66.3%,
secondary 59.6–69.2%) could not be read verbatim from the open part of the article (the PDF is subscriber-only);
they are recorded as supplied. The 0.664 used before had no matching value in that source.

Recorded, not changed (outside this task):

- The model applies adherence as a multiplier of the trial effect, a modelling assumption.
- TFA: `eff_cf` is multiplied by the TFA factor on every cause row although only IHD case fatality changes
  (a reporting column only; CF itself is correct).
- Statins: `eff_ir` / `eff_cf` of IHD and ischaemic stroke are updated at every age although IR and CF change
  only from age 40 (a reporting column only; 760,000 `eff_cf` cells at ages 20–39 changed with the correction).
- Sodium: countries without a 2024 value in `sodium_policy_scenarios.rds` keep the salt column of
  `bp_data6.csv`, which appears to be g salt/day rather than g sodium/day (to be confirmed).
- Haemorrhagic stroke uses the pooled Ettehad stroke row and the ischaemic-stroke statin rows are not
  applied to it; HHD uses the heart-failure row.
- The CF reduction factors per unit of control and the TFA age gradient are carried from the earlier runner;
  their sources should be cited in the manuscript tables.
- Stage 6 checks `stage7_first_year` by matching text in the runner; the runner keeps that text in a comment.

## 9. Remaining publication work (not done here)

The manuscript, artifact builder, tables, figures and `manuscript/manuscript-100mlives2.xlsx` were not changed
and still describe the legacy 0.664 reference. Before the next publication render:

- `reports/manuscript-100mlives2-artifacts.Rmd` reads model constants as text from the stage-7 runner, which
  no longer contains them; the build will stop with "model-code constant not found". Replace with reads of
  `MRM$params` (the resolved parameters in `output/out_model/model_run_manifest.rds`):
  - lines 559–581 (`mc_txt`, `mc_num()` and the `mp` list: `^target_control`, `^control_start_year`,
    `^control_target_year`, `^salteff`, `^saltyear1`, `^saltyear2`, `^tfa_target_tfa`,
    `^tfa_policy_start_year`, `^statin_target_coverage`, `^statin_start_year`, `^statin_target_year`,
    `^adherence_ir`, `^adherence_cf`) → `MRM$params$hypertension$…`, `$sodium$…`, `$tfa$…`, `$statins$…`;
  - lines 1849–1852 (`cf_reduction_per_control = c(` and the TFA `age >= … , rr,` lines) →
    `MRM$params$hypertension$cf_reduction_per_control`, `MRM$params$tfa$rr_by_age`;
  - lines 1871–1874 (`rr_ir_ihd`, `rr_ir_istroke`, `rr_cf_ihd`, `rr_cf_istroke`, `prop_athero_stroke =`,
    `intervention_rates[CF > `, `intervention_rates[IR > `) → `MRM$params$statins$rr`,
    `$statins$prop_athero_stroke`, `$guards$post_intervention_cap`;
  - line 544 (`in_files$MC`) can then go; the Table S8 checks at lines 1580 and 2561 compare runner md5s and
    should also compare `engine_md5`, `params_md5` and `params_fingerprint`.
- The parameter check at line 1869 expects the manuscript value 0.664 for "Math text: alpha_CF default";
  manuscript text and tables (e.g. lines 524, 1449, 1896 of `manuscript/manuscript-100mlives2.Rmd`) must say
  0.644 (64.4%), and every number, table and figure must be regenerated from the corrected outputs.
- `CLAUDE.md` describes the old runner (project.all, clusterExport list, `ncores <- 8`) and should be updated.

## 10. Files changed and runtime

Changed: `code/0. master.R`, `code/7. model_100_multiplicative_func_new3_gbd23_noaroc.R` (2,088 → 57 lines;
the uncommitted `adherence_cf <- 0.644` edit found in the working tree is superseded by
`code/7.1_model_params.R`), `code/8.0_sensitivity_helpers.R`. Created: `code/7.0_model_engine.R`,
`code/7.1_model_params.R`, this file, `output/diagnostics/stage7_engine/`, `output/archive/legacy_adh0664_20261123/`.
Regenerated: `output/out_model/` (tracked by Git: 190 model files, 190 logs, manifest) and
`output/uncertainty/dsa/` (ignored by Git). Unrelated working-tree changes (`dev/prompts-100mlives2.txt`,
`manuscript/manuscript-100mlives2.docx`) were left as they were. Nothing was committed.

Measured runtime: equivalence pilot 1.5 min (7 countries) plus stage 6 2.4 min; full equivalence 33.3 min
(3 workers) plus comparison 2.3 min; legacy-convention diagnostic about 12 min (20 countries, serial);
corrected reference, stage 7: 32.5 min (3 workers); stage-8 Norway pilot 2.9 min; stage 8: 101.7 min in total
(`ihme_foresight` 32.1, `lc` 35.1, `no_trends` 33.9 min per child; stage 7 alone 29.1 / 32.2 / 31.0 min with
3 workers); stage-8 comparison with the archive about 5 min.

Blockers: none for this task. Before the next publication render, the artifact-reader replacement and the
manuscript update in section 9 have to be done; they were not authorized here.
