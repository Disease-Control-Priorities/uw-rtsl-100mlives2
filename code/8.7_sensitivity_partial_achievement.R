#===============================================================================
# code/8.7_sensitivity_partial_achievement.R  --  Stage 8, intervention family "partial_achievement" (D)
#-------------------------------------------------------------------------------
# Partial achievement: 50% of each intervention's planned increment, one at a time (four variants), and
# all four at 50% at once (all_half: a package implementation scenario, not a one-way analysis).
#   coverage (hypertension control, statins): target = baseline + 0.5 * max(reference target - baseline, 0)
#   sodium: the reference floor-limited reduction (30% of intake, never below 2 g/day) is computed first
#           and then halved, so intake ends halfway between baseline and the reference target
#   TFA: the additional exposure reduction from 2028 is halved; existing policies (in the intake input and
#        BAU) and countries already at zero are unchanged
# Shapes and dates unchanged. Each module's risk reduction is linear in its increment, so each standalone
# variant must give 1 - ratio = 0.5 x (1 - reference ratio) in every stratum (checked).
# Reported: each affected standalone intervention and the package, against the production BAU.
# Run from the repository root in a fresh R session (sourcing runs the family):
#   Rscript -e "source('code/8.7_sensitivity_partial_achievement.R')"
#   Rscript "code/8.7_sensitivity_partial_achievement.R" --dsa-pilot=default
#   Rscript "code/0. master.R" 8 "--dsa=partial_achievement"
# options(rtsl.dsa_define_only = TRUE) before source() only defines dsa_family_partial_achievement.
#===============================================================================

if (!exists("dsa_family", mode = "function")) {
  if (!exists("check_trend_settings", mode = "function")) { options(rtsl.setup_only = TRUE); source("code/0. master.R") }
  source(paste0(wd_code, "8.0_sensitivity_helpers.R"))
}

dsa_family_partial_achievement <- local({
  half <- function(...) setNames(rep(list(0.5), length(c(...))), paste0(c(...), "$achievement"))
  ref_lab <- "100% of the planned increment"; alt_lab <- "50% of the planned increment"
  dsa_family(
    name  = "partial_achievement",
    file  = "8.7_sensitivity_partial_achievement.R",
    title = "Partial achievement: 50% of each planned increment",
    type  = "implementation",
    description = paste(
      "Each intervention achieves 50% of its planned increment above baseline (coverage), of its planned floor-limited",
      "intake reduction (sodium) or of its additional exposure reduction (TFA), one at a time; a package scenario sets all",
      "four to 50% simultaneously. Shapes, dates and existing TFA policies unchanged."),
    variants = list(
      dsa_variant("htn_half", "Hypertension control: 50% of the planned increase in control", half("hypertension"),
                  c("bp_only", "all_four"), ref_lab, alt_lab),
      dsa_variant("sodium_half", "Sodium: 50% of the planned (floor-limited) intake reduction", half("sodium"),
                  c("sodium_only", "all_four"), ref_lab, alt_lab),
      dsa_variant("tfa_half", "TFA: 50% of the planned additional exposure reduction", half("tfa"),
                  c("tfa_only", "all_four"), ref_lab, alt_lab),
      dsa_variant("statins_half", "Statins: 50% of the planned coverage increase", half("statins"),
                  c("statins_only", "all_four"), ref_lab, alt_lab),
      dsa_variant("all_half", "All four interventions at 50% of their planned increments (package implementation scenario)",
                  half("hypertension", "sodium", "tfa", "statins"), "all_four", "100% of each increment", "50% of each increment")),
    static_check = function(v, p, ref_params, inputs) {
      secs <- sub("\\$.*$", "", names(v$set))
      same_rest <- all(vapply(secs, function(s) identical(p[[s]][setdiff(names(p[[s]]), "achievement")],
                                                          ref_params[[s]][setdiff(names(ref_params[[s]]), "achievement")]), TRUE))
      out <- rbind(
        dsa_chk("achievement 0.5 for the changed interventions, 1 elsewhere",
                all(vapply(c("hypertension", "sodium", "tfa", "statins"), function(s)
                  p[[s]]$achievement == if (s %in% secs) 0.5 else 1, TRUE))),
        dsa_chk("targets, shapes, dates, floor and baselines unchanged", same_rest))
      if ("sodium" %in% secs) {
        s <- p$sodium; base <- inputs$sodium[year == s$baseline_year, .(location, intake = sodium_current)]
        base[, planned := ifelse(intake - intake * s$reduction < s$floor, intake - s$floor, intake * s$reduction)]
        base[, `:=`(end_ref = intake - pmax(planned, 0), end_half = intake - s$achievement * pmax(planned, 0))]
        out <- rbind(out, dsa_chk(sprintf("sodium: halfway between baseline and the floor-limited reference end intake; never below %g g/day (%d countries with the floor binding)",
                                          s$floor, base[intake * (1 - s$reduction) < s$floor, .N]),
                                  base[intake >= s$floor, all(end_half >= s$floor - 1e-12) && all(abs(end_half - (intake + end_ref) / 2) < 1e-12)],
                                  nrow(base), base[intake >= s$floor, min(end_half)]))
      }
      out
    },
    check = function(v, out, ref) {
      if (v$id == "all_half") {
        a <- dsa_eff_join(out, ref, "all_four")
        return(rbind(
          dsa_chk("package ratios at or above the reference (less reduction)", all(a$eff_ir >= a$ref_eff_ir - 1e-12 & a$eff_cf >= a$ref_eff_cf - 1e-12), nrow(a)),
          dsa_chk("no change before 2026", all(a[year < 2026, eff_ir == ref_eff_ir & eff_cf == ref_eff_cf & dead == ref_dead]), a[year < 2026, .N])))
      }
      st <- c(htn_half = "bp_only", sodium_half = "sodium_only", tfa_half = "tfa_only", statins_half = "statins_only")[[v$id]]
      j <- dsa_eff_join(out, ref, st)
      dev <- max(abs((1 - j$eff_ir) - 0.5 * (1 - j$ref_eff_ir)), abs((1 - j$eff_cf) - 0.5 * (1 - j$ref_eff_cf)))
      dsa_chk("risk reduction exactly half the reference in every stratum (50% of the increment above baseline)", dev < 1e-12, nrow(j), dev)
    })
})

run_dsa_partial_achievement <- function(countries = NULL, workers = dsa_default_workers, variants = NULL)
  dsa_family_run(dsa_family_partial_achievement, countries = countries, workers = workers, variants = variants)

dsa_family_main(dsa_family_partial_achievement)
