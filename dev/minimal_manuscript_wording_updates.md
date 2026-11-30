# Claude Code prompt: minimal defensible manuscript wording revisions

Implement the changes described below in the existing UW–RTSL 100 Million Lives repository. Make the edits, perform focused validation, and report what changed. Do not stop at proposing a plan.

## Goal

Prepare the final manuscript wording to address the reviewers' comments as defensibly as the current analyses support. This is a **minimal wording and presentation pass**, not a full refactor, model audit, or request to implement additional analyses.

Highlight revised rendered text in yellow using `[updated text]{.mark}`, preserve the exact superseded text in non-rendering source comments, and record outstanding reviewer requests in non-rendering comments. The rendered Word document must read like a final scientific manuscript, with no internal development notes or pending-work instructions in the body.

## Allowed files and strict scope

Locate the repository's actual versions of these two files before editing:

1. The manuscript artifacts Rmd, normally `reports/manuscript-100mlives2-artifacts.Rmd` (verify its actual location).
2. The manuscript Rmd, normally `manuscript/manuscript-100mlives2.Rmd`.

“artifacts.Rmd” and “manuscript.Rmd” below refer to those two existing files, not newly created files with shortened names. Resolve the active pair from the build instructions and current repository structure; do not edit uploaded duplicate copies or create parallel versions. If there is a genuine unresolved ambiguity, ask only for the missing file selection.

**Only these two source files may be modified.**

- You may inspect `code/` read-only to understand the current implementation and resolve wording questions. Do not alter anything there, run the production pipeline, cite code files or functions in the rendered manuscript, or add links to implementation files.
- You may inspect the current Word output, existing reference document, Lua filter, bibliography, prepared artifacts, and reviewer-revision guide, if available, read-only.
- Do not modify model logic, effect-size calculations, parameters, calibration, forecasts, scenarios, numerical results, data, artifact keys, filenames, schemas, numerical formatting, or computational outputs.
- In artifacts.Rmd, edits are limited to relevant presentation text, labels, captions, table wording/notes, and source comments needed for these wording changes. Preserve artifact generation and retrieval interfaces.
- Do not modify `references.bib`, YAML/build settings, the Word template, Lua filters, other scripts, `.gitignore`, figures, table structure, styling unrelated to the requested highlighting, or unrelated narrative.
- Do not create additional source files, audit reports, tracking workbooks, or new analyses. Temporary validation/render outputs are allowed outside tracked project outputs.
- Preserve existing user changes and avoid global formatting, line-ending normalization, paragraph reflow, renaming, and large diffs.

If the earlier `manuscript-reviewer-revision-guide.md` is available, use it as an advisory checklist, not as authorization for model changes or a wholesale rewrite. The restrictions in this prompt prevail.

Three appendices at the end of this prompt support the work and are subject to the same restrictions:

- **Appendix A** indexes the reviewer comments, so that IDs such as `R3.8` have a defined meaning. Every comment must end with either a visible wording change or a `REVIEW_PENDING` note, or both.
- **Appendix B** lists specific passages, found in a recent copy of manuscript.Rmd, where wording is contradictory or unsupported. Treat it as a checklist of places to look, not as verified facts: confirm each against the current files and `code/` before editing, and skip any item the repository has already resolved.
- **Appendix C** lists candidate citations that are not in `references.bib`. They may appear only in hidden comments.

## 1. Establish the current supported wording

Read both Rmd files and inspect only the context necessary to identify:

- Which prose and table text are authored in manuscript.Rmd and which are supplied by artifacts.Rmd.
- Current calibration, mortality forecasting, uncertainty analyses, coverage definitions, target years, and intervention combination assumptions.
- Existing `.mark` handling and whether the Word rendering pipeline already supports comments.
- Existing `REPRO_PENDING` notes and legacy assertions that are already known to lack current support.

Treat the latest supported methodological wording and current reproducible artifacts as authoritative over superseded legacy prose. Review `code/` only as needed for factual context. Existing highlights or modification dates alone do not prove that a statement is correct.

When a discrepancy can be resolved from the existing implementation and outputs, update only the contradictory wording and its directly corresponding caption, note, or table label. Let the supported updated wording prevail consistently in both Rmd files.

When a discrepancy cannot be resolved without a new computation or scientific decision, do not guess or alter numerical results. Preserve the issue as a hidden pending note. If a visible legacy claim is demonstrably unsupported, move that claim to comments and use a minimal supported qualitative sentence if needed for continuity. Do not claim that a missing analysis has been completed.

## 2. Apply only defensible wording changes

Use concise, publication-ready scientific prose. Implement the applicable changes below locally, without rewriting unaffected sections.

### Study framing and feasibility

- Retain the current updated title if already appropriate.
- Replace remaining descriptions of all four strategies as exclusively “public health interventions,” where necessary, with “prevention strategies.” Distinguish two population food-policy strategies from two clinical prevention strategies delivered through primary care.
- State briefly that results are conditional on the specified exposure and coverage trajectories. Do not describe target attainment as a forecast or universally demonstrated feasibility.
- Replace unsupported “feasible targets,” “realistic in all settings,” and similar assertions with “specified targets” or an equivalent precise phrase.
- Avoid calling these scenarios a formal upper bound, a worst/best-case envelope, or globally conservative without evidence.
- Apply the same care to related evaluative words: “proven interventions”, “aspirational but feasible”, and “simplified yet feasible implementation trajectories”. Keep “evidence-based” where a cited trial or meta-analysis supports the effect.
- Describe sodium reduction in Methods as a modeled change in mean population sodium intake. State that the policy instruments that would produce it were not modeled, so the reader does not infer a behavior-change intervention (R2.2). Leave the existing Discussion list of policy options in place.

A suitable concise formulation, adapted to fit rather than inserted redundantly, is:

> We estimated potential mortality benefits conditional on achieving specified changes in exposure and treatment coverage. We did not estimate the probability that countries would attain these targets.

### Data sources and harmonization

Reviewer 3 (R3.1, R3.2, R3.3) asked which variables come from which source, how age and sex categories were harmonized, and whether manual adjustments were made. Answer in the existing Data sources paragraph with one or two sentences; do not add a table.

- State which quantities come from each source, as verified from the inputs: for example disease prevalence, cause-specific and all-cause death rates and dietary exposures from GBD; population by single year of age from UN-WPP; blood pressure distributions and hypertension treatment and control from NCD-RisC; baseline statin use and trans-fat policy status from their own sources.
- If verified, state that all four disease outcomes follow GBD cause definitions, so no harmonization of disease definitions across sources was needed, and that GBD rates were applied to UN-WPP populations.
- In the first sentence of the calibration section, replace the vague “interpolated” and “normalized them to per-person rates” with the method the supplement already describes: rates assigned to age-group midpoints, linearly interpolated to single ages, and expressed per person. Name the original unit (for example per 100,000) only if the inputs confirm it.
- Name the adjustments the manuscript already documents elsewhere (the COVID-19 excess-mortality adjustment, the probability bounds, and the exclusion of dementia deaths from background mortality in the historical years) only where a single clause is enough. Do not introduce adjustments the manuscript does not already describe.

Possible wording, to be adapted to the verified sources:

> Disease prevalence, cause-specific and all-cause death rates, and dietary exposures were taken from GBD 2023; population counts by single year of age from UN-WPP 2024; and blood pressure distributions and hypertension treatment and control from NCD-RisC. All four disease outcomes follow GBD cause definitions, so disease definitions did not need to be harmonized across sources. GBD rates were applied to UN-WPP populations.

### Validation, calibration and mortality forecasts

- Where the text says transition probabilities were obtained by “back-calculating cohort sizes”, add a short clarification (R3.4), if `code/` confirms it: initial incidence and case-fatality probabilities are derived from GBD prevalence and deaths by cohort accounting, not from GBD incidence estimates, and these derived values do not reproduce GBD deaths and prevalence exactly when run through the cohort model, which is why they are then calibrated. The existing scalars for aggregate bias before and after calibration (`cal_bias_deaths_uncal`, `cal_bias_deaths_cal`) may be cited in that sentence; do not create new scalars.
- Describe the multiplier grid as a prespecified search range, not as an optimal or data-driven choice (R3.5). The main-text limitation already mentions “bounded multiplier grids”; it may cite the existing scalar for the share of strata at a grid boundary (`cal_any_bound_pct`) so the reader sees the size of the issue.
- For the mortality forecast (R3.6), keep the statement that no other extrapolation method was compared. One clause may explain why a damped trend was used, if the existing text does not already. The existing mortality-trend sensitivity analyses may be cited as the assessment of dependence on the trend assumption, limited to the alternatives actually run.
- Replace an unsupported blanket claim such as “a validated mathematical model” with a precise description of calibration or evaluation actually performed.
- Preserve the distinction between in-sample calibration to GBD estimates, temporal assessment of global mortality forecasts, and comparison with external projections.
- Explain briefly, if needed, that using GBD estimates to initialize transition parameters and then assess agreement under the cohort model is a consistency/calibration exercise, not independent validation.
- Do not describe improved coherence or improved holdout performance after reconciliation as proof that the forecasting method is optimal.
- Do not expand or restructure the calibration and forecasting sections. Keep their existing supported details unless a specific wording correction is required.

### Case fatality and transition terminology

- Where appropriate, distinguish effective annual disease-death transition probabilities among prevalent cases from acute-event clinical case fatality.
- Clarify the interpretation without globally renaming variables or rewriting equations.
- Do not insert a rate-to-probability conversion, competing-hazard formula, or claim about valid transition matrices unless the current implementation actually supports it.
- Do not attempt to repair population accounting, terminal ages, background mortality, or probability guards in this wording pass. Record unresolved concerns in comments.

### Joint effects and overlapping pathways

- Remove claims that multiplying intervention effects necessarily “prevents double-counting,” proves independence, or guarantees conservative combined estimates, including matching notes or table text supplied by artifacts.Rmd.
- Describe multiplicative combination as the model's joint-effect specification.
- Briefly acknowledge shared BP pathways between sodium reduction and antihypertensive treatment and uncertainty from unmodeled interactions or correlated uptake.
- Do not imply that multiplying the two BP intervention effects first resolves shared mediation.
- Remove “synergy” from the concluding paragraph and any similar wording: under the multiplicative specification the joint effect is smaller than the sum of the single-intervention effects, not larger. Also revise the Discussion statement that the policies act on “complementary but distinct causal pathways”, which contradicts the shared BP pathway.
- If Table 2 confirms it, one sentence may point out that the sum of the single-intervention estimates exceeds the joint estimate, citing Table 2. Do not compute or print the difference; that would need a new scalar and is recorded as pending.
- Keep statements about not double-counting *existing baseline treatment* (the incremental-coverage formulas for hypertension control and statins). Those concern baseline coverage, not joint effects, and are outside this change unless verified to be wrong.
- Answer R3.7 (proportional effects, no effect modification) with one sentence listing the dimensions along which modeled relative effects actually vary, as verified in `code/`: for example baseline SBP category and the diabetes weight for blood pressure lowering, hypertension status for sodium reduction, age for trans fat, and country-specific baseline coverage and the glucose-attributable fraction for statins. Then state that within these strata the same relative effect is applied to both sexes and all countries, and that other effect modification was not modeled. The main text says the blood pressure effects are “weighted by the prevalence of diabetes” while the supplement gives a fixed default weight of 0.1; describe whichever the implementation uses.

Possible wording:

> Intervention-specific effect ratios were combined multiplicatively within each modeled stratum. This avoids summing benefits estimated for interventions in isolation but does not explicitly represent all shared mediators, correlated uptake, or interactions. Sodium reduction and antihypertensive treatment both act through blood pressure, introducing uncertainty in their combined effect.

### Scale-up and timing

- Explain linear interpolation as a standardized scenario assumption between baseline and target anchors, not an empirical forecast of implementation.
- Historical year-to-year improvements may contextualize the required pace, but do not prove sustained nationwide feasibility.
- Reconcile contradictory statements about sodium attainment, TFA policy initiation versus exposure elimination, hypertension attainment, and the general scale-up period against the actual current scenario settings and outputs.
- Do not change the settings, dates used in calculations, or results. If dates cannot be verified, add a hidden pending note rather than select a convenient interpretation.
- State, if verified, that the annual change differs by country because baselines differ, while the linear shape is common to all countries (R3.9).
- Replace the statement that the fastest required rates “do not represent scale-up speeds without precedent” with a narrower one: they fall within the range of historically observed year-to-year changes, which does not establish that such a pace can be sustained nationally for the whole period.
- The parameter lists in the mathematical supplement print code defaults (“default: 2025”, “default: 2050”, “default: 2027”, “default: 2030+”) that differ from the scenario settings described in the main text and Table 1. Replace each with the value used in the reported scenarios once verified, or remove the default and refer to Table 1. Appendix B lists the passages.

### BP definitions, eligibility and fixed reference weights

- Distinguish baseline control coverage and its denominator, treatment eligibility, and the assumed achieved SBP among newly controlled people.
- Resolve wording differences such as control among all hypertensive adults versus among treated hypertensive adults only when the current inputs and implementation establish the answer.
- Do not conflate an SBP-only model threshold with an explicitly modeled systolic-and-diastolic BP target.
- Clarify any diabetes-specific achieved-SBP assumption if verified.
- Do not say the entire analysis is conservative solely because a less intensive SBP target is used.
- If supported by the current implementation, clarify that baseline SBP-category weights remain a reference distribution while intervention effects change over time; do not claim that the model dynamically redistributes individuals across SBP categories.
- Use existing verified bibliography entries for guideline statements where available. Do not add references or broaden unsupported guideline claims. If the required citation is unavailable, use a narrower supported statement and record the citation need in comments.
- Answer R1.3 (why the current threshold) with one clause, if the inputs confirm it: the threshold matches the definition of control in the baseline coverage data. A WHO guideline citation is a hidden citation need unless an existing entry supports it.
- Keep “hypertension treatment” and “hypertension control” distinct. The Results sentence that begins “Expanding hypertension treatment to a target of 50%” describes a control target.
- The Discussion offers example interim targets (“30% blood pressure control, 45% statin uptake … by 2030”) that are not model scenarios. Either label them plainly as illustrative points on the modeled linear paths, if the scenario inputs confirm those values, or move them to comments.
- The supplement attributes the choice of the 50% target to experience in “South Korea and Canada” without a citation. Keep the sentence only with an existing supporting entry; otherwise narrow it to a statement that the target is an analyst-selected scenario and record the citation need.

### Uncertainty and sodium transportability

- Describe precisely the uncertainty analyses currently implemented. If the current analyses are deterministic mortality-trend scenarios, do not imply they propagate all parameter uncertainty or provide probabilistic uncertainty intervals.
- Do not invent sensitivity results or add a claim of robustness to untested assumptions.
- Briefly describe transporting pooled sodium–SBP response estimates across countries, with modeled variation arising from the input characteristics actually represented.
- Acknowledge residual uncertainty without claiming that identical biological responses have been established worldwide.
- Verify units and descriptions of existing sodium effect measures; change a mislabeled unit only if its correct interpretation is established. Do not change numerical effect estimates or formulas.
- State once in Methods and once in the limitations that all results are deterministic point estimates: uncertainty in effect sizes, baseline exposures and coverage, and the GBD inputs was not propagated, and no uncertainty intervals are reported (R3.12). The existing sentence that the trend assumptions “mainly affect the absolute size of the projected benefit, not its proportional size” must stay limited to the trend assumptions tested.
- In Table 1, the sodium row gives relative risks “per 1 g/day reduction in sodium intake” that are identical to the blood pressure row's values per 10 mmHg. Correct the label only if the implementation establishes what the values are; otherwise record it as pending.
- In the sodium supplement, check the “minimum intake constraint” sentence and the definition of $S_{\text{target}}$ against the implementation. The main text describes a floor on intake at the WHO-recommended 2 g/day, whereas the supplement sentence reads as a rule about the size of the reduction. Correct the prose to match the implementation without changing any formula's meaning; if the two cannot be reconciled by reading the code, record it as pending.

Possible wording for the limitation:

> All estimates are deterministic point estimates. Uncertainty in intervention effect sizes, baseline exposures and coverage, and the underlying epidemiological estimates was not propagated, so no uncertainty intervals are reported.

### Statin target and eligibility

- Identify 60% uptake by 2050, if still the active scenario, as an aspirational analyst-selected coverage scenario rather than a demonstrated uptake forecast or a universal statin-specific guideline target.
- Distinguish primary-prevention and secondary-prevention populations, coverage and adherence where current inputs permit; reconcile related table wording minimally.
- Do not assert that a glucose-attributable fraction equals the share of CVD events occurring among people with diabetes, or that this proxy guarantees correct restriction to diabetes. If that proxy remains in use, label it accurately as an approximation with a brief limitation, and record methodological revision as pending.
- Do not change treatment-effect pathways, adherence factors, coverage values, or the population proxy.
- Reconcile the statin relative risks reported in three places against the values the implementation uses: the main text (0.78 for major events, 0.80 for CVD mortality), the supplement table (incidence 0.74 for IHD and 0.80 for ischemic stroke; case fatality 0.80 and 0.96), and Table 1 (“IR: 0.78”, “CF: 0.8”). Change only the prose and labels that disagree with the implementation.
- Remove “conservative” from “we applied a conservative risk reduction” unless the text states what makes it conservative.
- The main text says effects include adherence factors for primary and secondary prevention, while the supplement lists both adherence parameters as “default: 1”. Report the values used in the reported scenarios, once verified, in both places.
- In Table 1, the statin row gives the risk population as secondary prevention only but the baseline as coverage “as primary prevention”. Make the row describe both populations, or record the unresolved denominator as pending.
- Repair the sentence in the scenario paragraph that ends “rising to the target by 2050 aspirational targets (60% of adults ≥40 with IHD or ischemic stroke)” so that it states which population or populations the 60% applies to, as verified.

### Trans-fat evidence, citation and effect pathway

- The sentence on the systematic-review evidence for trans fat cites `Fulcher2015`, which the Introduction uses for statin evidence. Check the bibliography entry. If it is not a trans-fat source, re-cite the sentence to an existing entry that supports it (the Discussion already cites `Mozaffarian2006` for trans fat; `Wang2016` and `Kontis2019` are cited for the age-specific relative risks) or narrow the sentence, and record the citation need in comments.
- That sentence derives “an approximate RR of 1.10 per 1% increase in energy” and the next applies relative risks “ranging by age group from 1.21 to 1.07”, which the supplement table and Table 1 label as per 1% of energy. State the unit of the values the implementation uses and remove the derived figure if it does not correspond to them. Do not change any value.
- The effect is applied to IHD case fatality only. Describe this as a modeling choice. Do not write that trans fat has “no measured effects” on incidence, stroke or other outcomes; say they were not modeled.
- Use one description of timing throughout (Abstract “immediate elimination”, Methods “instantaneous reduction” and “fall to 0% … by 2028”, supplement “instantaneous policy implementation”, Table 1 “Linear”), following the scale-up rules above.

### Business-as-usual case-fatality share

The business-as-usual paragraph says improvements in “all aspects of CVD care except for primary prevention” accounted for about 20% of the mortality decline in the United States and 24% in China, and then changes case fatality by `mf_cf_share_pct` (80% in the current build) of the projected change “leaving out the share attributed to primary prevention”. As written, the 20% and 24% describe the share kept, not the share left out, and one of the two cited studies may concern a period of rising, not declining, mortality.

- Reword so that the percentages attach to the correct component, only if the cited entries and the implementation make the intended meaning clear.
- Keep the existing statement that the share is a modeling assumption, not an estimate from the forecast.
- If the sources cannot be checked from the bibliography alone, leave the numbers out of the rendered sentence, keep the assumption statement, and record a pending note.

### Economics, alcohol and familial hypercholesterolemia

Add only short, targeted sentences where the relevant point is missing; do not create new sections or a broad policy review.

- Explain that delivery requires primary-care capacity, reliable medicines and follow-up, and that food policies require regulation, monitoring and enforcement. State that costs, budget impact and cost-effectiveness were not estimated, so deaths-delayed rankings are not value-for-money rankings. Do not invent cost figures or import another study's economic returns as results of this model.
- Explain that the selected package is not comprehensive. Acknowledge harmful alcohol consumption and relevant alcohol policies as complementary prevention opportunities without adding a model module or asserting that weak evidence justified exclusion.
- Explain that familial hypercholesterolemia is not separately represented. Where supported, affected people with established modeled CVD may enter secondary prevention, while FH-specific primary prevention is not explicitly estimated.
- The alcohol sentence may name tobacco control in the same clause as another complementary strategy outside the modeled package. Do not go further than one clause.
- The Discussion already lists economic evaluation under future research. Keep that sentence and make the new statement consistent with it; do not say the same thing twice.
- Keep any new citation needs hidden if they cannot be met from the existing bibliography.

### Estimand and unsupported legacy claims

- Where directly relevant, distinguish all-age deaths delayed from deaths before the stated premature-mortality age cutoff. Do not label an all-age quantity “premature.”
- Avoid equating modeled reductions in cumulative cause-specific death events automatically with unique lives saved or life-years gained.
- Do not regenerate or replace legacy numerical comparisons in this task. Where `REPRO_PENDING` establishes that a claim comes from an obsolete run or lacks a current supporting output, preserve the full claim in comments and remove the unsupported assertion from rendered text, making only a minimal continuity edit if necessary.
- Do not silently substitute an estimate from a different scenario, time horizon or estimand.
- Check each of these against the scalar it displays, using the `source` and `unit` recorded for that key in the artifacts, and correct the wording, not the number:
  - The Results paragraphs on hypertension control, sodium and trans fat describe all-age percentages as reductions in “premature” mortality.
  - The Results sentence that begins “Estimated reductions in deaths before age 70 years were similar by sex” displays `pct_all_female_r0`, `dd_all_female_M` and the matching male keys.
  - The Abstract conclusion says “one in `one_in_n_all` premature CVD death events”, while the Discussion says “one in `one_in_n_u70` premature CVD deaths”. Each sentence must describe the population its own key covers.
  - The concluding paragraph calls the combined result a reduction in “CVD burden”; it is a reduction in deaths from the four modeled causes.
- Use “deaths delayed” consistently. Replace “lives saved”, “save … lives” and “avert” where they describe this study's results. Leave them where the text reports another study's own wording.
- The Abstract says the model “predicted fatal and nonfatal CVD”; no nonfatal results are reported. Limit the sentence to what is reported.
- The age-group comparison in the Results cites Figure 4. Change the reference only if the figures establish that another figure shows that comparison.

## 3. Highlight changes and preserve legacy wording

For each changed visible passage:

1. Preserve the exact original passage immediately nearby in a non-rendering comment, with a stable ID and concise reason.
2. Render only the updated wording.
3. Wrap the smallest coherent revised phrase, sentence, or table-cell text in `[...]{.mark}` to produce yellow highlighting in Word.
4. Preserve existing highlights. Do not highlight unaffected neighboring text or nest `.mark` spans.

Example in manuscript prose:

```markdown
<!--
REVISION_ID: R3-08-JOINT-EFFECTS
REVIEWER: R3.8
REASON: Multiplication specifies joint effects but does not establish absence of overlapping pathways.
LEGACY_TEXT_BEGIN
This assumes conditional independence across pathways and prevents double-counting.
LEGACY_TEXT_END
-->

[This specifies a multiplicative joint-effect model; shared mediators and interactions are not fully represented.]{.mark}
```

For pure deletions, retain the exact deleted wording in the comment; highlight a replacement only if one is needed. Do not invent filler merely to mark a deletion.

For text generated inside an R chunk in artifacts.Rmd:

- Use R `#` comments to preserve the legacy text and reason without executing it.
- Put the `.mark` span in the display text passed through the existing rendering route, not in numeric values, artifact IDs or lookup keys.
- Confirm the span is interpreted as Markdown rather than printed literally or escaped in a table cell.
- Do not modify calculation, storage or rendering architecture just to support a comment.

**Important:** HTML comments containing inline R expressions or executable chunk fences may still be processed during knitting. Preserve legacy text safely: use an existing or minimal `eval=FALSE, include=FALSE` tracking chunk when copied text would otherwise execute, or use R comment lines in an appropriate hidden chunk. `include=FALSE` alone does not prevent execution. Keep ordinary prose comments as simple HTML comments. Do not introduce duplicate chunk labels or active legacy calculations.

Do not nest HTML comments. If a copied legacy passage contains comment delimiters, preserve it in a safe non-executing tracking block rather than corrupting the document.

## 4. Record pending reviewer requests without rendering them

Preserve existing tracking notes. Add concise local notes for applicable unresolved reviewer concerns, using IDs such as `REVIEW_PENDING`. Include:

- Reviewer/comment identifier.
- What is unresolved.
- Why it was not implemented in this wording-only pass.
- The concrete verification, scientific decision or additional analysis needed.

Example:

```markdown
<!--
REVIEW_PENDING: R1.3 / R3.10 — Lower SBP target
STATUS: Not implemented in this wording-only revision.
NEEDED: Define whether an SBP <130 scenario changes achieved SBP, eligibility, or both; run it and regenerate supporting results before reporting a sensitivity finding.
-->
```

Record applicable pending issues for:

- A properly specified lower-SBP target analysis.
- Slower, delayed or lower-attainment implementation scenarios.
- Sodium-response and other parameter uncertainty propagation.
- Shared BP-pathway overlap and effect-modification sensitivity.
- Calibration-bound/grid refinement and objective-weight sensitivity.
- Terminal 95+ survival, background-mortality consistency, state accounting and probability validity.
- The diabetes event-share proxy and allocation of intervention effects to incidence versus disease-death probabilities, where not already validated.
- Unresolved source definitions, baseline denominators, dates, citation requirements and legacy comparison outputs.
- R1.1: shortening the Methods by moving calibration and forecasting detail that the supplement already holds. This is a restructuring decision for the authors and is not done in this pass.
- R3.1 / R3.2: a supplementary table of data sources (source, release, variables, age and sex detail, transformation), which would be a new table.
- R3.8: a scalar for the difference between the sum of the single-intervention estimates and the joint estimate, so the overlap can be stated as a number.
- R3.13: the documented pace of national or provincial sodium-reduction programmes compared with the modeled pace, which needs citations from Appendix C.
- R3.14 and R2.4: an external anchor for the statin coverage target, and any quantified treatment of familial hypercholesterolemia.
- R1.2 / R2.5: any cost or cost-effectiveness figures from the literature, which need citations from Appendix C and an author decision on which to quote.
- Trans-fat source and unit, the business-as-usual case-fatality share, and the Table 1 sodium and statin rows, wherever the checks in section 2 could not settle them.

Do not present these as proven code defects unless verified. Do not expand this into a comprehensive code audit. Do not implement the pending analyses or fixes.

**Pending notes must never appear in the Word body, captions, table notes, footnotes, or optional Word comment bubbles.**

## 5. Optional Word comment bubbles for legacy text

If feasible within the existing rendering setup and the two-file source-edit restriction, also expose superseded wording as a genuine Word comment bubble attached to the corresponding updated highlighted passage.

- Inspect the existing rendering capabilities first. Prefer an already supported comment/annotation mechanism that can be invoked from the allowed Rmd files with a small local edit.
- Include only the legacy wording and, optionally, the short revision reason. Do not put pending-work notes in these bubbles.
- Keep the legacy wording in the hidden source comments regardless of whether Word comments work.
- Do not simulate a Word comment with visible brackets, footnotes, text boxes, callouts, or strikethrough text.
- Do not add packages, dependencies, new postprocessing machinery, or new scripts; do not edit the Lua filter, reference document, YAML/build configuration, or other source files to enable this optional feature.
- Do not insert dangling raw OOXML comment references or comments that lack valid Word comment relationships and content parts.
- If genuine comments cannot be produced safely with the existing support, omit this optional feature and state the limitation in your completion message. Do not block the required wording changes or broaden scope.

Highlighting and optional Word comments have different purposes: revised text belongs in the document body; legacy text belongs only in hidden source tracking and, if supported, Word comment bubbles.

## 6. Keep the rendered manuscript publication-ready

Remove internal implementation/provenance instructions from rendered prose while preserving their exact contents in hidden comments. For example, this wording must not appear in the final Word document:

> The machine-readable companion (tables/TS10_Calibration_Detail.csv) gives totals, WAPE, and bias ...

Retain that information in a source comment for tracking. Where a reader-facing scientific statement remains necessary, keep only that statement, minimally edited and highlighted.

Likewise, keep artifact paths, developer reminders, `REPRO_PENDING`/`REVIEW_PENDING` notes, instructions to regenerate outputs, and phrases such as “a finding we will highlight in our manuscript” out of rendered text. Do not indiscriminately remove scientific reproducibility information: preserve the existing Data and Code Availability statement and relevant scientific methods, definitions, references, table/figure numbering and cross-references.

Other rendered passages of the same kind, to be handled the same way if still present:

- Table S11 notes that send the reader to `tables/TS11_MortalityForecast.csv` or to “the CSV”, and the reference to “the companion file” in the calibration performance paragraph.
- “This follows the implementation we adapted” in the reconciliation paragraph.
- A code function inside a displayed equation in the hypertension supplement (`get.bp.prob(rx=0)`). Replace it with a plain description of the quantity, without changing the mathematics.
- Parameter “default:” values printed in the supplement parameter lists (see Scale-up and timing).
- Reduction “method” options described by their code labels in the sodium supplement, where only one is used in the reported scenarios.
- “Life-years gained” in the supplement's list of model outputs, if no life-year results are reported.
- Notes to Tables S2 and S3 that refer to “the red column”, if no column is rendered in red.
- The number of model states, given as four in the main text and three in the supplement. Use the description the implementation supports.

The front matter carries a hard-coded word count. Do not recount or change it; add a hidden note that it predates these edits.

Do not add language about answering reviewers or completing revisions to the manuscript body. The final document should stand on its own.

## 7. Validate narrowly and finish

1. Review the diff to confirm that only the two authorized Rmd source files changed and that all edits concern the targeted wording, display text, highlighting or hidden tracking.
2. Confirm that formulas, numerical results, inline scalar lookups, artifact keys, chunk labels/dependencies and computational behavior are preserved, apart from safely disabling superseded text in tracking blocks.
3. Check that every new visible wording change is marked with `.mark` and has exact legacy text preserved where a predecessor existed. Label genuinely new text as an addition; do not fabricate legacy wording.
4. Check directly linked statements, captions and table notes in both allowed files for contradictions. Prefer the verified current wording without broadening into unrelated copyediting.
   - Search both files, and the rendered text if a render is possible, for these terms and confirm that each remaining use is supported: “validated”, “feasible”, “realistic”, “proven”, “synergy”, “conservative”, “double-counting”, “independen”, “premature”, “lives saved”, “avert”, “public health intervention”, “without precedent”, “default:”, “.csv”.
   - Confirm that the set of scalar keys looked up in manuscript.Rmd is unchanged apart from keys that already existed in the artifacts, and that no arithmetic was added to manuscript.Rmd.
   - Confirm that every comment in Appendix A has a visible change, a `REVIEW_PENDING` note, or both, and list the mapping in the completion message.
5. If the existing environment and prepared artifacts permit, render a temporary Word document using the existing pipeline and dependencies. Avoid regenerating production model outputs or overwriting unrelated tracked artifacts. If display-only artifact regeneration is needed for verification, isolate it in temporary storage using existing supported options; if that is not possible without broader changes, report the validation limit.
6. Inspect the resulting DOCX, including its XML if useful, to confirm actual yellow highlights rather than literal `.mark` syntax, absence of legacy/pending/internal tracking text from the body, and intact tables, citations and cross-references. If Word comments were implemented, confirm that they contain the correct legacy passages and have valid anchors and relationships.
7. If rendering is blocked by missing existing inputs, dependencies or unsupported markup, do not fabricate a successful render or install/change unrelated infrastructure. Complete the authorized source edits, retain the existing `.mark` convention, and identify the precise unverified feature.
8. Do not commit, push, publish or submit anything.

In your final response, give a short summary of the two files changed, the wording improvements implemented, the unresolved items retained only in comments, whether genuine Word comment bubbles were possible, and the validation actually performed. Do not create a separate report file.

**Acceptance criterion:** a small, reviewable two-file diff that makes the current claims more defensible, highlights changed wording in yellow, preserves exact legacy wording and pending work without rendering them, and leaves the scientific calculations and unrelated manuscript content untouched.

---

## Appendix A. Reviewer comment index

The comments come from the journal's decision letter on the previously submitted version. Since then the calibration and the mortality forecast have been rewritten, so some comments refer to methods that no longer exist; for those, the task is to make sure the current text plainly describes what replaced them.

| ID | Comment, paraphrased | Where it is handled in this prompt |
|---|---|---|
| R1.1 | Methods section is long; move detail to the supplement | Pending only |
| R1.2 | Discuss costs, infrastructure and implementation challenges | Economics |
| R1.3 | Why this hypertension threshold; consider an SBP <130 mmHg sensitivity analysis | BP definitions; pending |
| R1.4 | Why harmful alcohol use was not included | Economics, alcohol and FH |
| R2.1 | “Public health interventions” does not fit two drug-based strategies | Study framing |
| R2.2 | Trans fat is framed as an industry measure, sodium as behavior change | Study framing |
| R2.3 | No real-world likelihood of success; reads as a best case | Study framing |
| R2.4 | Familial hypercholesterolemia not included in statin eligibility | Economics, alcohol and FH |
| R2.5 | Costs by intervention would help decision makers | Economics |
| R3.1 | Which variables from which source; age and sex harmonization; manual adjustments | Data sources |
| R3.2 | Case fatality defined as deaths over lagged prevalence; harmonizing disease definitions; converting rates to probabilities; whether probabilities stay valid | Data sources; Case fatality; pending |
| R3.3 | How five-year bands were interpolated; meaning of “normalization to per-person rates” | Data sources |
| R3.4 | Meaning of “back-calculating cohort sizes”; deriving from GBD and then calibrating to GBD looks circular | Validation and calibration |
| R3.5 | Why ±5% and why 40% in the calibration search (the earlier two-pass method) | Validation and calibration; pending |
| R3.6 | No Lee–Carter reference; why damped-trend smoothing; Lee–Carter is usually for all-cause mortality | Validation and calibration |
| R3.7 | Proportional effects across age, sex and country; no effect modification or nonlinearity | Joint effects; pending |
| R3.8 | Independence of interventions that influence each other | Joint effects; pending |
| R3.9 | Linear scale-up is unrealistic and would vary by country | Scale-up and timing; pending |
| R3.10 | Linear rise in hypertension control; aggregation with the baseline SBP distribution assumes it stays constant | Scale-up; BP definitions; pending |
| R3.11 | Do the Filippini estimates generalize to all countries | Uncertainty and sodium transportability |
| R3.12 | Uncertainty in the sodium module is not propagated | Uncertainty; pending |
| R3.13 | Sodium reduction within two years is very optimistic; what evidence supports it | Scale-up and timing; pending |
| R3.14 | Justification for 60% statin use by 2050 | Statin target; pending |

## Appendix B. Passages to check

Quoted from a recent copy of manuscript.Rmd. Confirm each against the current files before acting; matching text may also come from artifacts.Rmd.

**Timing and dates**

- Abstract: “30% lower sodium intake by 2030” and “immediate elimination of artificial trans fatty acids”.
- Methods, combination section: “A linear scale-up pattern from 2026 to 2050 was used for interventions with gradual implementation (hypertension control, sodium reduction, statins)”, although hypertension control reaches its target in 2040 and sodium earlier.
- Methods, scenario paragraph: “We assumed that it would take two years to fully implement the sodium reduction”; “once legislation is passed in 2026, intake would fall to 0% of total energy intake by 2028”.
- Table 1: sodium “by 2030”; trans fat “0 % by 2028” with scale-up pattern “Linear”.
- Supplement parameter lists: start and end year defaults of 2025, 2050, 2027 and “2030+”.
- Figure S1 note: “gradual convergence toward intervention targets over the period from 2026 to 2050”.
- Tables S5 and S6 captions: “2025–2050”. Comparison section: “We look at the period 2025-2050” and “over 24 years”.

**Blood pressure definitions**

- Methods: control defined as “systolic blood pressure (SBP) <140 mmHg among individuals with elevated SBP”.
- Comparison section: “we reduce SBP to <140 (non-diabetic) or <130 (diabetic)”.
- Supplement: baseline control defined as the “proportion with BP <140/90 among treated hypertensives”, against “50% population-level control” in the main text.
- Limitations: “<140/90 mmHg threshold consistent with WHO recommendations, our results are likely conservative”.
- Table 1: baseline “37 % of hypertensives treated to SBP < 140 mmHg” (already `REPRO_PENDING`).

**Validation and transition terms**

- Abstract: “A validated mathematical model predicted fatal and nonfatal CVD”.
- Methods: case fatality “calculated using GBD prevalence and death estimates for 1995–2019”, against the historical and fitting years given by the calibration scalars.
- Methods: “normalized them to per-person rates”; “by back-calculating cohort sizes”.

**Joint effects**

- Methods: “This assumes conditional independence across pathways and prevents double-counting.”
- Table S9 rows on independence and multiplicative combination, and the Table S9 note ending “to avoid double-counting and provide conservative estimates of joint impact”.
- Supplement: “BP-related interventions: Antihypertensive therapy and sodium reduction are combined first”.
- Discussion: “Because the policies act on complementary but distinct causal pathways”; conclusion: “the synergy of complementary dietary policy and pharmacologic treatment strategies”.

**Feasibility wording**

- Abstract: “toward feasible targets”. Methods: “feasible population coverage and intensities”; “simplified yet feasible implementation trajectories”; “do not represent scale-up speeds without precedent”.
- Limitations: “While we believe that the targets set here are realistic”. Comparison section: “aspirational but feasible”. Conclusion: “four proven interventions”.
- Abstract, Introduction and Discussion: “public health interventions” used for all four strategies.

**Statins, trans fat, sodium**

- Statin relative risks, adherence, Table 1 row and the 60% sentence, as described in section 2.
- Statin section: the glucose-attributable fraction described as “a proxy for the share of incident CVD events occurring among people with diabetes” that “ensures” effects apply only to the responsive burden.
- Trans-fat evidence sentence citing `Fulcher2015`; “approximate RR of 1.10 per 1%”; supplement: “no measured effects”.
- Results, trans-fat paragraph: “older adults (0.3 -0.5%)” and “South Asia (1%)” (already `REPRO_PENDING`, which records that the regional value fits a different region).
- Sodium supplement: “Minimum intake constraint”. Table 1 sodium relative-risk cell.

**Estimand and legacy claims**

- The “premature” and “deaths before age 70” passages and the two “one in …” statements described in section 2.
- Discussion: “a gain of 16.5 million deaths delayed”; “roughly four million”; “a 1% reduction in IHD mortality in high-consumption regions mirrors empirical evaluations” (all `REPRO_PENDING`).
- Comparison section: “found 41 million lives saved”; “about 32 million deaths delayed”; “just over 4.5 million over 24 years”; “about 10 million”; “about 4 million”; and “a finding we will highlight in our manuscript”.
- Discussion: “Achieving the projected scale of lives saved”. Abstract background: “could save 94 million lives” (another study's result; keep its meaning but check the wording against the source).

**Citations that may not match their claim**

- Data sources: GBD 2023 cited with the key `Schumacher2024GBD2021`; NCD-RisC cited with `Gaziano2010; Stringhini2016; Zhou2021`; the policy database cited with `RTSLTransFat`; UN-WPP cited with both `UNWPP2024` and `UNWPP2022Methodology`.
- Business-as-usual paragraph: `Ford2007` and `Critchley2004` for the 20% and 24% shares.

For this last group, inspect the bibliography entries read-only. Where an entry does not support the sentence that cites it, narrow the sentence or keep it and record a hidden citation need. Do not edit `references.bib`.

## Appendix C. Candidate citations for hidden notes only

None of these is known to be in `references.bib`, and they were recalled from memory, not checked against the publications. Do not cite them in rendered text and do not add them to the bibliography in this pass. Where one would answer a reviewer, name it inside the relevant `REVIEW_PENDING` note as “candidate citation, to be verified by the authors”.

- R3.14: the WHO diabetes coverage targets adopted by the World Health Assembly in 2022, which are understood to include a target for statin use among people with diabetes aged 40 years or older. This would concern primary prevention in diabetes only, not secondary prevention.
- R3.8: the HOPE-3 factorial trial of blood pressure lowering and cholesterol lowering, for the absence of a reported interaction between the two.
- R3.13: the evaluation of the province-wide salt-reduction programme in Shandong, China (2011–2016), and evaluations of the United Kingdom salt-reduction programme, for the pace achieved by documented programmes.
- R1.2 / R2.5: the 2023 update of WHO's Appendix 3 (“best buys”) to the global NCD action plan, and the NCD Countdown 2030 investment analysis published in The Lancet in 2022.
- R1.3: the 2021 WHO guideline on pharmacological treatment of hypertension in adults.
- R2.4: a meta-analysis of the population prevalence of heterozygous familial hypercholesterolemia.
- R3.12: whether the earlier studies this analysis updates reported uncertainty intervals, so that the absence of intervals here can be described accurately in relation to them.
