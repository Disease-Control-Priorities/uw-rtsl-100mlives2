#===============================================================================
# code/8.4_sensitivity_sbp_target.R  --  Stage 8, intervention family "sbp_target" (A)
#-------------------------------------------------------------------------------
# Achieved SBP < 130 mmHg: newly controlled adults WITHOUT diabetes reach 120-129 mmHg instead of
# 130-139 mmHg. Eligibility (untreated SBP >= 140 mmHg), baseline control (NCD-RisC control, not
# relabelled), the coverage increment and its dates are those of the reference; the extra 10-mmHg step
# uses the existing Ettehad mapping (RR of the 130-139 category, the step the diabetes group already
# takes). Adults with diabetes already reach 120-129 mmHg and are unchanged; people controlled at
# baseline keep the reference effect (hypertension$achieved_sbp_baseline). The case-fatality factors per
# unit of control do not depend on the achieved SBP and are unchanged. Intensified treatment of the same
# eligible population, not a lower treatment or diagnostic threshold.
# Reported: hypertension only (bp_only) and the four-intervention package (all_four), against the
# production BAU. Details: dev/sensitivity_families_implementation.md.
# Output: output/uncertainty/dsa/sbp_target/<variant>/ (see code/8.0_sensitivity_helpers.R).
# Run from the repository root in a fresh R session (sourcing runs the family):
#   Rscript -e "source('code/8.4_sensitivity_sbp_target.R')"
#   Rscript "code/8.4_sensitivity_sbp_target.R" --dsa-pilot=default     (5-country pilot)
#   Rscript "code/0. master.R" 8 "--dsa=sbp_target"
# options(rtsl.dsa_define_only = TRUE) before source() only defines dsa_family_sbp_target.
#===============================================================================

if (!exists("dsa_family", mode = "function")) {
  if (!exists("check_trend_settings", mode = "function")) { options(rtsl.setup_only = TRUE); source("code/0. master.R") }
  source(paste0(wd_code, "8.0_sensitivity_helpers.R"))
}

dsa_family_sbp_target <- dsa_family(
  name  = "sbp_target",
  file  = "8.4_sensitivity_sbp_target.R",
  title = "Achieved SBP below 130 mmHg among newly controlled adults without diabetes",
  type  = "parameter",
  description = paste(
    "Newly controlled adults without diabetes reach 120-129 mmHg instead of 130-139 mmHg (one more 10-mmHg Ettehad step,",
    "RR of the 130-139 category); eligibility (untreated SBP >= 140 mmHg), baseline control, coverage increment, dates,",
    "the diabetes group (already 120-129 mmHg), people controlled at baseline and the case-fatality factors are unchanged."),
  variants = list(
    dsa_variant("sbp120_nodiab", setting = "Achieved SBP of newly controlled adults without diabetes",
                set = list("hypertension$achieved_sbp" = replace(model_params_reference()$hypertension$achieved_sbp, "nodiabetes", "120-129"),
                           "hypertension$achieved_sbp_baseline" = model_params_reference()$hypertension$achieved_sbp),
                runs = c("bp_only", "all_four"), reference_value = "130-139 mmHg", alternative_value = "120-129 mmHg")),
  static_check = function(v, p, ref_params, inputs) {
    h <- p$hypertension; r <- ref_params$hypertension; e <- p$bp_evidence; bins <- p$model$bp_bins
    eff <- function(t) build_ettehad_effects(inputs$ettehad_rr10, t, h$eligible_bins, bins, e$ettehad_bin_map, e$ettehad_cause_map)
    en <- eff(h$achieved_sbp); er <- eff(r$achieved_sbp)
    x <- merge(en$effects, er$effects, by = c("cause", "bp_cat"), suffixes = c("", "_ref"))
    rr130 <- en$rr_bins[bp_cat == "130-139", setNames(rr_per_10mmhg, cause)]
    el <- x[bp_cat %in% h$eligible_bins]
    keep <- c("target_control", "start_year", "target_year", "shape", "achievement", "baseline_year", "eligible_bins", "cf_reduction_per_control")
    rbind(
      dsa_chk("eligibility unchanged (untreated SBP >= 140 mmHg)", identical(h$eligible_bins, r$eligible_bins)),
      dsa_chk("target, dates, shape, achievement, baseline control year and case-fatality factors unchanged", identical(h[keep], r[keep])),
      dsa_chk("diabetes group already reaches 120-129 mmHg in the reference and is unchanged",
              identical(r$achieved_sbp[["diabetes"]], "120-129") && identical(h$achieved_sbp[["diabetes"]], "120-129")),
      dsa_chk("people controlled at baseline keep the reference achieved SBP", identical(h$achieved_sbp_baseline, r$achieved_sbp)),
      dsa_chk("diabetes treatment effects identical to the reference table", max(abs(x$effect_size_diabetes - x$effect_size_diabetes_ref)) == 0,
              nrow(x), max(abs(x$effect_size_diabetes - x$effect_size_diabetes_ref))),
      dsa_chk("no-diabetes effects in eligible bins = reference x one extra step with the 130-139 RR (existing Ettehad mapping)",
              max(abs(el$cumulative_rr_nodiabetes - rr130[el$cause] * el$cumulative_rr_nodiabetes_ref)) < 1e-12, nrow(el),
              max(abs(el$cumulative_rr_nodiabetes - rr130[el$cause] * el$cumulative_rr_nodiabetes_ref))),
      dsa_chk("bins outside eligibility carry no treatment effect", all(x[!bp_cat %in% h$eligible_bins, effect_size_nodiabetes == 1])))
  },
  check = function(v, out, ref) {
    b <- dsa_eff_join(out, ref, "bp_only"); a <- dsa_eff_join(out, ref, "all_four")
    s0 <- v$params$hypertension$start_year
    rbind(
      dsa_chk("bp_only case-fatality ratios identical to the reference (factors and coverage unchanged)", all(b$eff_cf == b$ref_eff_cf),
              nrow(b), max(abs(b$eff_cf - b$ref_eff_cf))),
      dsa_chk("all_four case-fatality ratios identical to the reference", all(a$eff_cf == a$ref_eff_cf), nrow(a), max(abs(a$eff_cf - a$ref_eff_cf))),
      dsa_chk("bp_only incidence ratios at or below the reference (further SBP lowering)", all(b$eff_ir <= b$ref_eff_ir + 1e-12),
              nrow(b), max(b$eff_ir - b$ref_eff_ir)),
      dsa_chk("no change before the start year", all(b[year < s0, eff_ir == ref_eff_ir & eff_cf == ref_eff_cf & dead == ref_dead]), b[year < s0, .N]))
  })

run_dsa_sbp_target <- function(countries = NULL, workers = dsa_default_workers, variants = NULL)
  dsa_family_run(dsa_family_sbp_target, countries = countries, workers = workers, variants = variants)

dsa_family_main(dsa_family_sbp_target)
