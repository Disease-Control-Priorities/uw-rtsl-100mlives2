# Implement only six sensitivity families and update the manuscript

Work in the existing `uw-rtsl-100mlives2` repository within work-uw-rtsl.

## Required starting state: a validated common runner and corrected reference

This is a standalone task. The expected repository state is a common parameterized stage-7 engine that has passed equivalence validation and uses the corrected statin-adherence reference. Verify the actual repository state and its manifests; no separate prompt, conversation history, or specifically named handoff document is required. Do not repeat or broaden the runner refactor.

Before editing or running models, read applicable AGENTS.md/CLAUDE.md instructions, the engine/parameter interfaces, and the current reference and existing mortality-trend manifests. Consult any engine implementation/validation note if available, but do not require a particular note filename. Verify:

- Production and sensitivity execution share one validated engine.
- The legacy configuration reproduced preserved production outputs within documented tolerances.
- The current reference uses primary adherence **0.575** and secondary adherence **0.644**.
- Corrected reference and all three existing mortality-trend output sets are complete and compatible with their manifests.
- No required countries/scenarios are missing and legacy 0.664 outputs are distinguishable from current outputs.

If a prerequisite fails, identify the exact missing code, validation evidence, corrected parameter, or output set and the action needed to resolve it. Ask only for that specific missing information or scope decision. Do not refer me to another prompt, silently perform a broad refactor, change the scientific reference, or run sensitivities against legacy outputs. If prerequisites pass, proceed without another general approval.

## Goal and scope

Implement and execute ONLY the six new sensitivity families below, then update manuscript methods, results, limitations, supplementary material, generated artifacts, and a tornado plot covering both new and EXISTING sensitivity analyses.

Existing files authorized for necessary edits:

- `code/8. run_sensitivity.R`
- `code/8.0_sensitivity_helpers.R`
- `code/0. master.R`, only for minimal setup/dispatch integration.
- `code/7.0_model_engine.R` and `code/7.1_model_params.R`, only for narrowly scoped support of the six requested sensitivity settings. Preserve corrected-reference behavior exactly.
- `reports/manuscript-100mlives2-artifacts.Rmd`
- `manuscript/manuscript-100mlives2.Rmd`

Authorized creations:

- Six short independently runnable `code/8.<n>_sensitivity_<family>.R` subfiles, using unused numbers after existing 8.1–8.3 files.
- Necessary scenario outputs, manifests, checks, tables, figures, and rendered manuscript files in established output/artifact directories.
- One concise durable note in `dev/` for the scenario registry, shared-pathway derivation or stress-test assumptions, and implementation decisions.

Do not modify the thin stage-7 production runner, existing 8.1–8.3 scientific definitions, stages 1–6, calibration, scientific input files, bibliography, unrelated functions, or other projects. Read them as necessary. If an additional existing file or missing input must change, complete a read-only assessment, list its exact path/change/reason, and ask me before starting implementation. New sensitivity subfiles, narrow default-preserving engine support, and necessary executions are already authorized.

Preserve unrelated working-tree changes. Avoid new dependency installations or changes unless necessary and approved. Do not commit unless separately authorized by the user or applicable repository instructions.

## Modular design

Keep `8. run_sensitivity.R` a short dispatcher. Reusable initialization, validation, execution, and output handling belong in `8.0_sensitivity_helpers.R`; family-specific scenario declarations belong in their respective subfiles. Do not create a monolithic runner or helper.

Each family must run in a fresh session from the repository root by sourcing its subfile. Use the repository's setup-only initialization; do not source the full master in a way that runs stages 1–9. All projections must call the same common engine with explicit parameters/inputs. No duplicated production modules, source-text patching, or leaked global overrides.

If supporting a new sensitivity requires adding engine logic, verify reference-config equivalence BEFORE using that extension in full runs. Do not alter current reference targets, dates, formulas, caps, or shared inputs as a convenience.

## ONLY these six new sensitivity families

Use the validated corrected reference verified from the current repository configuration and manifests for every new scenario. Retain the original 2026–2050 outcome horizon.

### A. Achieved SBP <130 mmHg

Retain:

- Baseline eligibility at SBP ≥140 mmHg.
- Baseline control measure and coverage denominator.
- The same incremental treatment expansion and implementation dates.

For newly controlled adults WITHOUT diabetes, change achieved SBP from 130–139 to **120–129 mmHg**. Verify that the diabetes group already reaches that category and leave it unchanged.

Use the existing Ettehad treatment mapping to calculate the extra step. Do not expand eligibility to people with baseline SBP 130–139 or relabel NCD-RisC coverage as control below 130/80.

Keep the per-control case-fatality factors unchanged, because they do not currently depend on the achieved target. Describe this as intensified treatment among the same eligible population. Report hypertension-only and all-four results.

### B. Nonlinear implementation

Compare linear uptake with:

- Back-loaded: `f(x) = x^2`.
- S-shaped: `f(x) = 3*x^2 - 2*x^3`.

Apply each shape separately to hypertension, sodium, and statins: **six scenarios**. Leave other interventions unchanged. TFA remains its policy step in this family.

Preserve preimplementation baseline, start year, final target, and achievement year. Keep the model's existing inclusive-year fraction:

```
x = clamp((year - start_year + 1) /
          (target_year - start_year + 1), 0, 1)
```

The new shapes intentionally alter first-year implementation as well as intervening values. For sodium, reference x in 2026 is 0.20; x^2 is 0.04 and the S-shaped fraction is 0.104. Do NOT claim the achieved start-year value remains unchanged. Baseline before implementation and the final target remain the same.

Apply the trajectory to the increment above baseline or the planned intake reduction. Hold targets after the endpoint. Changing the endpoint year alone is not a shape analysis.

### C. Shared sodium–treatment pathway

Preferred: calculate joint effects using sodium-shifted SBP before medication effects. Preserve original treatment eligibility and incremental treatment coverage.

Before coding this scenario, derive the joint calculation clearly in the implementation note, showing risk weights, population accounting, reference normalization, and what is attributed to sodium versus medications. The derivation must explain whether medication targets represent a fixed final SBP or a medication-induced decrement.

Do not assume that sequential modeling is automatically equivalent to removing all sodium benefits among newly controlled people. Do not interpret Ettehad subgroup effects as an independently validated continuous physiological response curve.

If a coherent sequential method cannot be implemented with existing inputs and scope, use a clearly labeled **overlap stress test** instead:

- 50% and 100% attenuation of sodium's incremental risk reduction within newly controlled hypertensive people.
- Preserve sodium benefits among untreated people and those already controlled at baseline.
- Preserve standalone intervention definitions.
- Weight the affected subgroup by its modeled risk contribution.
- Attenuate risk reduction, not the RR itself; maintain valid probabilities.
- Explain that the settings are assumptions about overlap, not measured overlap or proof that the reference is biased.

If subgroup information cannot support even this stress test, identify the exact blocker rather than inventing data. Request only the required methodological/input decision.

Report the all-four package and relevant standalone comparators. A hypertension+sodium pair can be reported if already supported without expanding the model.

### D. Partial achievement: 50% of every intervention

Run **five scenarios**:

1. Hypertension achieves 50% of its planned increment; others stay at reference.
2. Sodium achieves 50% of its planned reduction; others stay at reference.
3. TFA achieves 50% of its planned exposure reduction; others stay at reference.
4. Statins achieve 50% of their planned increment; others stay at reference.
5. All four achieve 50% of their respective increments simultaneously.

Label the fifth as a package implementation scenario, not a scalar one-way analysis.

For coverage:

```
adjusted_target = baseline +
                  0.5 * max(reference_target - baseline, 0)
```

For sodium, first calculate the reference target with its 2 g/day floor; then halve the difference from baseline. Do not simply halve total target intake or replace every country's target with a uniform value.

For TFA, halve only the additional intervention exposure reduction in eligible countries, retaining the reference intervention year. Existing policy effects and countries already at zero remain unchanged.

Keep original trajectory shapes and dates. Do not add 75% achievement scenarios.

### E. Separate five-year implementation delays

Run **three scenarios**:

- Hypertension achievement: **2040 -> 2045**.
- Sodium achievement: **2030 -> 2035**.
- TFA incremental intervention: **five years later**, normally **2028 -> 2033**, verified against the corrected reference.

For hypertension/sodium, keep start years, final targets, and linear shape unchanged; recompute the annual increments. Leave other interventions unchanged.

Do not delay existing TFA policy effects embedded in BAU. Retain the 2026–2050 evaluation horizon. No additional statin-delay scenario is requested.

### F. Separate primary/secondary statin adherence

Use source lower and upper 95% confidence limits, separately:

| Scenario | Primary adherence | Secondary adherence |
|---|---:|---:|
| Corrected reference | 0.575 | 0.644 |
| Primary lower | 0.486 | 0.644 |
| Primary upper | 0.663 | 0.644 |
| Secondary lower | 0.575 | 0.596 |
| Secondary upper | 0.575 | 0.692 |

These are **four sensitivity runs**, not combined low/high adherence runs. Keep all other parameters, coverage, dates, eligibility, and relative risks fixed.

Describe applying adherence as a modeling assumption. Do not add another adherence discount to achieved hypertension control.

### Explicit exclusions

Do NOT implement:

- BP, sodium-response, statin, or TFA relative-risk confidence-limit families.
- Ettehad pooled/subgroup effect-curve alternatives.
- Calibration-grid or objective-weight sensitivities.
- New CF-share or mortality-forecast alternatives.
- Additional interventions, cost analyses, or new outcomes.

Retain and accurately report the three already existing mortality-trend sensitivity definitions. Their reference outputs must reflect the corrected adherence when relevant.

## Execution, outputs, and provenance

Each new family must run independently in a fresh R session by sourcing its subfile from the repository root. It must use the same engine as production without copying modules, truncating source files, or patching function text.

Use stable IDs and:

```
output/uncertainty/dsa/<family>/<scenario_id>/
```

Preserve existing mortality-trend directories and support their established readers where possible. Do not delete or overwrite unrelated runs. Write new data to scenario-owned directories and record incomplete runs explicitly.

For each intervention-only variant, evaluate the affected standalone intervention(s) and the all-four package. Reuse a validated identical corrected-reference BAU; rerun it when necessary for verification. Reuse unaffected standalone outputs only when provenance and all relevant settings match.

For mortality-trend scenarios use each scenario's own matching BAU. Do not attribute changes in BAU mortality to an intervention.

Each manifest should contain:

- Full resolved parameter configuration and machine-generated differences from the corrected reference.
- Scientific scenario description and type: parameter, implementation, or structural/stress test.
- Input/source-code/configuration fingerprints and reference identity.
- Country/scenario coverage, execution status, timestamps, and units.
- Validation results sufficient to reject stale or incompatible caches.

Provenance must include the engine and parameter sources, not just the thin runner's hash.

Do not overwrite historical archives or promote a new reference in this task. Use the existing validated corrected reference. If it must change for scientific reasons, report the issue rather than silently changing it.

## Manuscript and artifact updates

### Artifact generator

Update `reports/manuscript-100mlives2-artifacts.Rmd` to read executed manifests and parameter objects rather than extracting assumptions by regex from the old stage-7 source.

Extend existing artifact-generation mechanisms. Generate all results, tables, figures, and inline scalars dynamically; do not hardcode model-derived values.

Preserve existing Table S8 and subsequent numbering where compatible. Use **Table S12** and **Figure S7** for new sensitivity results and the tornado if these labels remain unused; otherwise use the next consistent labels.

### Main manuscript

Update `manuscript/manuscript-100mlives2.Rmd`:

- Update secondary-adherence descriptions to 64.4% and refresh affected reference results using the validated corrected-reference outputs; do not retain publication values from the legacy 0.664 reference.
- Briefly describe the six new sensitivity families in Methods, with supplement cross-references.
- Add a concise Results paragraph describing executed findings and material changes in intervention ranking or conclusions.
- Distinguish scalar parameter changes from implementation and shared-pathway scenarios.
- Do not claim that uncertainty in all intervention effect sizes, exposures, or GBD inputs has now been propagated. Those analyses remain outside this task.

### Supplementary sensitivity section

Describe verified reference parameters, alternative settings, source/assumption, fixed inputs, and matching BAU. Explain:

- Eligibility versus achieved SBP.
- Inclusive-year nonlinear curves and their first-year differences.
- Sequential joint-effect derivation or overlap-stress assumptions.
- Achievement fractions applied to increments above baseline.
- Separate five-year delays and preserved existing TFA policies.
- Separate adherence confidence-limit runs.
- Existing mortality-trend scenarios, including where they change several assumptions.

Present all requested variants in a reproducible table with:

- Family, setting, evaluated intervention, reference and alternative value.
- Cumulative BAU deaths and intervention deaths.
- Cumulative deaths delayed, 2026–2050.
- Absolute and percentage change in deaths delayed from the corrected reference.
- Deaths delayed as a percentage of the scenario's own BAU.

Define units and denominators. Preserve existing cause-specific reporting and inspect haemorrhagic-stroke results in BP-related scenarios. Do not add DALYs or other new outcomes.

### Tornado figure

Include new families AND existing mortality-trend alternatives, all anchored to the corrected reference.

Primary plotted outcome:
**Change in cumulative deaths delayed by the four-intervention package, 2026–2050, in millions.**

- Use paired lower/upper bars where appropriate and clearly identified single alternatives.
- Use panels/grouping to distinguish adherence parameters, implementation/structural scenarios, and mortality-trend alternatives.
- Order rows within meaningful groups by maximum absolute change.
- Include a zero-reference line and readable alternative-value labels.
- Keep all requested variants traceable to the detailed table.
- Avoid an unreadable chart; multiple panels within the same figure are acceptable.
- State that these are deterministic scenario differences, not confidence intervals for projected deaths.
- Explain that bar length depends on the chosen parameter/scenario range as well as model sensitivity.

Revise obsolete limitations only after completed runs justify the revisions. Preserve statements about remaining uncertainty and model assumptions. Keep unrelated prose, styling, and existing revision markup intact.

Render the manuscript using the established artifact-first workflow. **Overwriting the rendered `manuscript/manuscript-100mlives2.docx` is authorized**, including the previously noted uncommitted rendered copy. Preserve unrelated source edits.

## Focused validation and completion

Use lightweight scientifically meaningful checks, not a new general testing framework:

- Validate each family's standalone initialization and its scenario registry.
- Confirm all new scenarios use the same corrected reference, countries, years, units, and compatible inputs.
- Validate full resolved parameter diffs, including required derived changes and unchanged assumptions.
- Check bounds, probabilities, population/risk accounting, and no shared data mutation between countries/scenarios.
- Confirm nonlinear trajectories are monotone and bounded, preserve preimplementation baseline, and reach the reference endpoint.
- Confirm the <130 scenario preserves eligibility, baseline coverage, diabetes settings, and fixed case-fatality factors.
- Confirm 50% achievement applies to increments above baseline, respects the sodium floor, and preserves existing TFA policy effects.
- Confirm delays do not shift the outcome horizon or existing-policy BAU.
- Confirm overlap disabled recovers the multiplicative reference and zero sodium intervention recovers the appropriate hypertension effect.
- Confirm intervention-only changes leave BAU unchanged and unchanged standalone interventions reproduce corrected-reference results.
- Require complete expected country/scenario files and reject stale or incompatible caches; no silent dropping or filling missing results with zero.
- Validate table values, inline scalars, tornado labels/caption, and cross-references against manifests and rendered output.

Execute the six requested families, regenerate artifacts, and render the manuscript in the established order. Measure actual pilot runtime, use three workers by default, and avoid simultaneous runs that oversubscribe resources. Do not ask for confirmation solely because execution takes hours.

Do not rerun upstream calibration/forecasts or completed compatible reference/trend outputs solely because code hashes changed. Preserve their provenance; if a new engine change genuinely invalidates them, explain the exact reason and resolve the issue before mixing results.

If required inputs/runtime are missing, identify the exact blocker and distinguish implemented, checked, executed, and rendered work. Do not fabricate results or describe unexecuted scenarios as completed manuscript analyses.

Finish with:

1. Files changed/created and standalone run commands.
2. The verified corrected-reference identity (adherence 0.575/0.644) and output sources used.
3. Six sensitivity families and variants actually executed.
4. Principal numerical sensitivity findings and implications for conclusions.
5. Artifact/manuscript rendering and validation completed.
6. Genuine remaining blockers or limitations.

