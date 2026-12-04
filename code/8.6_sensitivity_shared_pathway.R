#===============================================================================
# code/8.6_sensitivity_shared_pathway.R  --  Stage 8, intervention family "shared_pathway" (C)
#-------------------------------------------------------------------------------
# Overlap stress test for the shared sodium-treatment blood-pressure pathway. A coherent sequential
# calculation (sodium-shifted SBP before medication) cannot be built from the existing inputs without
# assuming either a fixed final SBP or a medication-induced decrement, and the reference multiplies
# stratum-level ratios (derivation: dev/sensitivity_families_implementation.md, section 4). Instead, in
# the joint scenarios, sodium's incremental incidence reduction among NEWLY CONTROLLED hypertensive people
# (their risk-weighted share phi of sodium's reduction) is attenuated by theta = 50% or 100%:
#   eff_ir = eff_bp * eff_salt + theta * phi * eff_bp * (1 - eff_salt)   (engine: joint_pathway "overlap")
# Untreated people and people controlled at baseline keep sodium's effect; the standalone hypertension
# and sodium scenarios are unchanged; case fatality and the other interventions are unchanged. theta = 1
# corresponds to a fixed final SBP for the newly controlled. These are assumptions about overlap, not
# measured overlap, and a difference from the reference does not show that the reference is biased.
# Reported: hypertension + sodium (bp_sodium) and the four-intervention package (all_four); standalone
# comparators come from the production run. Pilot-only check variants: overlap0 (theta = 0 must equal the
# reference) and overlap100_nosodium (no sodium reduction: bp_sodium must equal the reference bp_only).
# Run from the repository root in a fresh R session (sourcing runs the family):
#   Rscript -e "source('code/8.6_sensitivity_shared_pathway.R')"
#   Rscript "code/8.6_sensitivity_shared_pathway.R" --dsa-pilot=default
#   Rscript "code/0. master.R" 8 "--dsa=shared_pathway"
# options(rtsl.dsa_define_only = TRUE) before source() only defines dsa_family_shared_pathway.
#===============================================================================

if (!exists("dsa_family", mode = "function")) {
  if (!exists("check_trend_settings", mode = "function")) { options(rtsl.setup_only = TRUE); source("code/0. master.R") }
  source(paste0(wd_code, "8.0_sensitivity_helpers.R"))
}

dsa_family_shared_pathway <- local({
  ov <- function(theta) list("bp_evidence$joint_pathway" = "overlap", "bp_evidence$overlap_attenuation" = theta)
  dsa_family(
    name  = "shared_pathway",
    file  = "8.6_sensitivity_shared_pathway.R",
    title = "Shared sodium-treatment pathway: overlap stress test",
    type  = "structural/stress test",
    description = paste(
      "Sodium's incremental incidence reduction among newly controlled hypertensive people (their risk-weighted share of",
      "sodium's reduction in the joint scenarios) is attenuated by 50% or 100%; untreated and baseline-controlled people keep",
      "sodium's effect; standalone interventions, case fatality and the other interventions unchanged. An assumption about",
      "overlap, not a measured overlap."),
    variants = list(
      dsa_variant("overlap50", setting = "Overlap stress test: 50% attenuation of sodium's reduction among the newly controlled",
                  set = ov(0.5), runs = c("bp_sodium", "all_four"),
                  reference_value = "Multiplicative (no attenuation)", alternative_value = "50% attenuation"),
      dsa_variant("overlap100", setting = "Overlap stress test: 100% attenuation of sodium's reduction among the newly controlled",
                  set = ov(1), runs = c("bp_sodium", "all_four"),
                  reference_value = "Multiplicative (no attenuation)", alternative_value = "100% attenuation"),
      dsa_variant("overlap0", setting = "Check: overlap pathway with 0% attenuation (must reproduce the reference)",
                  set = ov(0), runs = c("bp_sodium", "all_four"), reference_value = "Multiplicative", alternative_value = "0% attenuation",
                  pilot_only = TRUE),
      dsa_variant("overlap100_nosodium", setting = "Check: 100% attenuation with no sodium reduction (bp_sodium must equal bp_only)",
                  set = c(ov(1), list("sodium$reduction" = 0)), runs = c("bp_sodium", "all_four"),
                  reference_value = "Multiplicative", alternative_value = "100% attenuation, no sodium reduction", pilot_only = TRUE)),
    static_check = function(v, p, ref_params, inputs) {
      keep_h <- identical(p$hypertension, ref_params$hypertension)
      keep_s <- identical(p$sodium, ref_params$sodium) || v$id == "overlap100_nosodium"
      rbind(
        dsa_chk("overlap pathway with attenuation in [0, 1]", identical(p$bp_evidence$joint_pathway, "overlap") &&
                  p$bp_evidence$overlap_attenuation >= 0 && p$bp_evidence$overlap_attenuation <= 1, max_dev = p$bp_evidence$overlap_attenuation),
        dsa_chk("standalone hypertension and sodium definitions unchanged", keep_h && keep_s),
        dsa_chk("TFA, statins, guards and model frame unchanged",
                identical(p[c("tfa", "statins", "guards", "model")], ref_params[c("tfa", "statins", "guards", "model")])))
    },
    check = function(v, out, ref) {
      same <- function(a, b) isTRUE(all.equal(as.data.frame(a), as.data.frame(b), tolerance = 0, check.attributes = FALSE))
      if (v$id == "overlap0") {
        s <- intersect(c("bp_sodium", "bp_sodium_tfa", "all_four"), unique(out$scenario))
        return(dsa_chk("attenuation 0 reproduces the multiplicative reference exactly", all(vapply(s, function(x)
          same(out[scenario == x], ref[scenario == x]), TRUE)), length(s)))
      }
      if (v$id == "overlap100_nosodium") {
        # With no sodium reduction the sodium ratio is sum(IR_bin * prob) / IR, i.e. 1 up to rounding, so the joint
        # scenario equals the hypertension-only one to floating-point precision (not bit for bit).
        a <- out[scenario == "bp_sodium"]; b <- ref[scenario == "bp_only"]
        same_keys <- identical(a[, .(age, cause, sex, year)], b[, .(age, cause, sex, year)])
        d_eff <- max(abs(a$eff_ir - b$eff_ir), abs(a$eff_cf - b$eff_cf))
        d_st <- max(vapply(c("well", "sick", "newcases", "dead", "pop", "all.mx"), function(cn)
          max(abs(a[[cn]] - b[[cn]]) / pmax(abs(b[[cn]]), 1)), 0))
        return(dsa_chk("no sodium reduction: bp_sodium equals the reference hypertension-only scenario (ratios within 1e-12, states within 1e-9 relative)",
                       same_keys && d_eff < 1e-12 && d_st < 1e-9, nrow(a), max(d_eff, d_st)))
      }
      j <- merge(dsa_eff_join(out, ref, "bp_sodium"), ref[scenario == "bp_only", .(cause, sex, age, year, bp_eff_ir = eff_ir)],
                 by = c("cause", "sex", "age", "year"))
      a <- dsa_eff_join(out, ref, "all_four")
      rbind(
        dsa_chk("bp_sodium incidence ratio between the reference joint ratio and the hypertension-only ratio",
                all(j$eff_ir >= j$ref_eff_ir - 1e-12 & j$eff_ir <= j$bp_eff_ir + 1e-12), nrow(j),
                max(pmax(j$ref_eff_ir - j$eff_ir, j$eff_ir - j$bp_eff_ir))),
        dsa_chk("case-fatality ratios identical to the reference (bp_sodium, all_four)", all(j$eff_cf == j$ref_eff_cf) && all(a$eff_cf == a$ref_eff_cf),
                nrow(j) + nrow(a)),
        dsa_chk("all_four incidence ratios at or above the reference (attenuation removes benefit only)", all(a$eff_ir >= a$ref_eff_ir - 1e-12), nrow(a)),
        dsa_chk("no change before 2026", all(j[year < 2026, eff_ir == ref_eff_ir & dead == ref_dead]), j[year < 2026, .N]))
    })
})

run_dsa_shared_pathway <- function(countries = NULL, workers = dsa_default_workers, variants = NULL)
  dsa_family_run(dsa_family_shared_pathway, countries = countries, workers = workers, variants = variants)

dsa_family_main(dsa_family_shared_pathway)
