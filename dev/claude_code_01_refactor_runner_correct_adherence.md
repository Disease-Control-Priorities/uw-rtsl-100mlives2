# Refactor the runner, prove equivalence, and correct statin adherence

Work in the existing `uw-rtsl-100mlives2` repository within work-uw-rtsl.

## Task boundary and authorized sequence

This prompt authorizes Phase I (a common parameterized stage-7 engine and numerical equivalence) and Phase II (secondary statin adherence correction and affected reference reruns) ONLY.

1. Extract the existing production model with all executed defaults unchanged.
2. Demonstrate equivalence against preserved production outputs.
3. Correct secondary-prevention statin adherence from **0.664 to 0.644**, leaving primary adherence at **0.575**.
4. Regenerate affected reference results and the THREE EXISTING mortality-trend sensitivities using the corrected configuration.
5. Document the validated engine, corrected outputs, and remaining reporting work in a durable implementation record, then STOP.

Do not create or run any new sensitivity family. Do not edit manuscript Rmd files, change publication tables/figures, or render the manuscript in this task. Publication reporting is outside this task. Document that manuscript text, publication numbers, and artifact-reader assumptions will need to be updated to the corrected reference before the next publication render; do not claim that existing publication artifacts already reflect this correction.

This authorizes the necessary implementation and validation/reference runs. Do not ask for another general approval or pause solely because runs take several hours.

## Scope and read-only preflight

Read applicable AGENTS.md/CLAUDE.md instructions and inspect the working tree. Preserve unrelated user changes. Inspect current source files, manifests, inputs, country lists, scenario definitions, output schemas, and side effects. Repository files are authoritative; uploaded filenames with numeric suffixes are reference copies.

Existing files authorized for necessary edits:

- `code/7. model_100_multiplicative_func_new3_gbd23_noaroc.R`
- `code/0. master.R`
- `code/8. run_sensitivity.R`
- `code/8.0_sensitivity_helpers.R`
- Existing `code/8.1_sensitivity_ihme_foresight.R`, `code/8.2_sensitivity_lc.R`, and `code/8.3_sensitivity_no_trends.R`, only for minimal engine integration, with their scientific definitions unchanged.

Authorized creations:

- `code/7.0_model_engine.R`
- `code/7.1_model_params.R`
- `dev/stage7_engine_implementation.md`
- Necessary reference/validation outputs, manifests, logs, and archived legacy results in established output directories.

If a proposed new filename exists, inspect it and avoid overwriting unrelated work. Read other files as needed, including the artifact generator, to identify downstream migration requirements, but do not modify manuscript/report sources yet.

Stages 1–6, calibration, demographic/scientific inputs, bibliography, unrelated shared functions, and other projects remain read-only. If another existing file or missing input must change, complete the read-only assessment, list the exact dependency and required change, and ask me before editing or running implementation. Do not seek permission for the new files and runs expressly authorized above.

The future sensitivity families are achieved SBP <130, nonlinear trajectories, shared sodium–BP treatment effects, 50% achievement, five-year delays, and separate statin adherence. Expose the relevant existing constants and parameter interfaces, but do not implement their nonreference algorithms or scenario runs now. Leave nonreference algorithms for subsequent sensitivity implementation; they are not acceptance criteria for this runner-refactor task. Do not add RR-confidence-limit, calibration, or new mortality-trend analyses.

## Phase I: extract and parameterize the existing runner

Create a common engine used by production AND every sensitivity family. Avoid parallel implementations or family-specific copies of intervention modules.

### Engine

`7.0_model_engine.R` should define functions without starting a run, opening a worker cluster, reading files automatically, modifying shared objects, or writing outputs on source.

Use explicit input loading and interfaces, adapted to existing conventions:

```r
load_model_inputs(paths)
build_ettehad_effects(rr_table, achieved_targets)
scaleup_fraction(year, start_year, target_year, shape)
run_model(params, scenarios, countries, inputs, rates, bp, out_dir, workers)
```

Retain the existing disease-state equations and intervention formulas. Pass inputs, rates, parameters, and scenario definitions explicitly. Copy mutable data.table objects at the appropriate boundary so one country/scenario cannot modify another's inputs.

Parameterize only what is necessary to preserve the reference and support the requested sensitivities, including:

- Hypertension control target, start/end years, trajectory shape, achievement fraction, eligibility, achieved-SBP targets, and existing case-fatality factors.
- Sodium reduction, intake floor, start/end years, shape, achievement fraction, and current sodium-to-SBP coefficients.
- TFA target, incremental intervention year, achievement fraction, and current age-specific risks.
- Statin coverage, dates, shape, achievement fraction, current RRs, primary/secondary adherence, age restriction, and atherosclerotic-stroke share.
- Shared BP evidence inputs and the joint BP-pathway setting.
- Existing probability guards, preserving their distinct meanings and application order.

A parameter field is not permission to add a new sensitivity family. Keep RR tables, sodium-response coefficients, statin dose assumptions, and other scientific inputs unchanged.

### Reference parameters

`7.1_model_params.R` should provide a single authoritative reference configuration plus validation, with sources, units, and modeling assumptions recorded. Avoid competing default values in the master, runner, and helpers.

During equivalence testing, retain ALL currently executed settings, including primary adherence **0.575** and secondary adherence **0.664**. Only change secondary adherence in Phase II.

Keep a clearly named legacy configuration for reproducibility, not as the default after Phase II. Do not expose two competing manuscript references.

### Production and sensitivity runners

Convert the existing stage-7 file into a thin compatibility runner that loads explicit inputs/configuration and calls the common engine. Preserve expected output filenames, schemas, and scenario names where possible.

Allow a setup-only mode in `0. master.R` so standalone sensitivity files can initialize paths, packages, and configuration without running stages 1–9 or recursively sourcing stage 8. Default master behavior must remain compatible with the existing workflow.

Keep `8. run_sensitivity.R` as a short dispatcher. Keep reusable validation/execution/output functions in `8.0_sensitivity_helpers.R`; family-specific scenario declarations belong in the six subfiles. Do not turn either the runner or helper into a monolith.

Preserve child-process isolation. Make worker count configurable, defaulting to **3 workers** for these runs. Do not launch multiple families concurrently if that oversubscribes resources.

## Phase I acceptance: prove equivalence before scientific changes

Preserve the pre-refactor production outputs and relevant input/configuration hashes. Never overwrite them during equivalence checks.

1. Reproduce legacy reference outputs using the extracted engine and the legacy parameters.
2. Pilot countries selected from actual data to cover high baseline hypertension control, the sodium floor, positive TFA exposure, and an existing TFA ban.
3. Then compare all expected countries and production scenarios.
4. Match by country, scenario, year, sex, age, and cause. Compare state counts, deaths, population, and intervention effects; matching global totals alone is insufficient.
5. Use prespecified absolute and relative tolerances appropriate to counts and rates. Explain discrepancies instead of arbitrarily relaxing tolerance.
6. Preserve current timing conventions, bounds, exclusions, and state accounting during the numerical extraction. Rebuilding Ettehad mappings must reproduce existing reference values.
7. Require the complete expected country/scenario set; missing outputs must not silently become zeros or disappear from aggregates.

Do not retain a warning handler that aborts a country run as desirable behavior. First establish equivalence for successful runs, then make the narrow operational correction: log ordinary warnings without terminating the calculation; record genuine failures explicitly; mark the global run incomplete if any required country/scenario fails. Clean up logs and worker clusters on exit. Document this separately from scientific changes.

If equivalence fails, fix the extraction before proceeding. Do not run new sensitivities to work around an unresolved reference mismatch.

Keep this migration distinct in the diff/validation record. Make separate commits only if repository instructions and existing authorization permit commits; otherwise leave a reviewable working-tree diff.

## Phase II: correct the reference statin adherence

After equivalence passes:

- Keep primary-prevention adherence at **0.575**.
- Correct secondary-prevention adherence from **0.664 to 0.644**, matching Basios et al.
- Preserve the previous reference as archived legacy results.
- Update configuration and run manifests. Record required manuscript/artifact follow-up in the implementation record; do not make publication-source edits in this task.

Source: Basios et al., DOI `10.1093/eurjpc/zwaf769`.
Primary: 0.575, 95% CI 0.486–0.663.
Secondary: 0.644, 95% CI 0.596–0.692.

Do not silently correct other RRs, endpoints, eligibility proxies, or assumptions. Record unresolved evidence issues without expanding this task.

Regenerate all affected reference outputs and the existing mortality-trend sensitivities against the corrected reference. Document these compatible outputs as the authoritative reference for subsequent analyses and publication reporting. Unchanged BAU may be reused only after validating identical relevant inputs/configuration.

A source-hash change alone is not a scientific reason to regenerate upstream calibration or forecasts. Rerun only stages actually required by the model/input change. Existing stage-6 mortality-trend alternatives retain their original definitions.

Report the numerical impact of the adherence correction before describing additional sensitivity findings.

## Output integrity, validation, and implementation record

Use explicit parameter/input passing and the same engine for reference and existing mortality-trend runs. Preserve legacy results in a separately identified archive; never mix old and corrected files in the current results directory. Validate cached outputs against complete configuration and input provenance. A thin-runner hash alone is insufficient: fingerprint the engine, parameter source, relevant inputs, and complete country/scenario set.

Operational defaults: three workers, isolated sessions where needed, safe log/cluster cleanup, and no simultaneous runs that oversubscribe resources. Existing trend runs must retain their original scientific specifications and each scenario's own BAU. Do not regenerate upstream calibration or forecasts solely because code hashes changed.

Use focused temporary checks or existing validation infrastructure. Confirm that sourcing the engine has no execution, input-mutation, or output-writing side effects; setup-only master mode does not dispatch stages; parameter defaults have one authoritative definition; all expected country/scenario outputs exist; and serial/parallel execution does not leak mutable state.

In `dev/stage7_engine_implementation.md`, record:

- Completion status of extraction, equivalence, warning/error handling, correction, and corrected-reference/existing-trend reruns.
- Old versus corrected adherence settings and numerical impact on statin-only and all-four results; confirm BAU remains unchanged.
- Engine API, parameter structure, scenario names, and concrete standalone initialization/run commands.
- Exact paths and identities of legacy, equivalence, corrected-reference, and corrected-existing-trend outputs/manifests.
- Expected countries, scenarios, outcome horizon, units, output schema, comparison tolerances, and validation results.
- Which existing artifact-reader regexes need replacement with manifest/parameter reads before publication reporting is refreshed.
- Verified evidence for the adherence correction and unresolved evidence limitations, without silently fixing other scientific inputs.
- Files changed, actual measured runtime, and any genuine blockers.

This task is complete only when the engine is validated, corrected reference adherence is 0.575/0.644, all required corrected reference and existing-trend outputs are complete, and their provenance is documented.

If inputs/runtime are missing, stop at the specific blocked step and identify what remains. Do not invent numerical equivalence or call incomplete runs complete. Report implementation, validation, execution, and implementation record status separately.

Finish with a concise summary and STOP. Do not implement new sensitivity subfiles or modify/render manuscript/report sources. Do not commit unless separately authorized by the user or applicable repository instructions.

