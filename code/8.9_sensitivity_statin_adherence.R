#===============================================================================
# code/8.9_sensitivity_statin_adherence.R  --  Stage 8, intervention family "statin_adherence" (F)
#-------------------------------------------------------------------------------
# Statin adherence at the 95% confidence limits of Basios et al. 2025 (doi:10.1093/eurjpc/zwaf769), one
# limit at a time (four runs, not combined low/high runs):
#   primary prevention (incidence effects):        0.575 -> 0.486 / 0.663   (secondary kept at 0.644)
#   secondary prevention (case-fatality effects):  0.644 -> 0.596 / 0.692   (primary kept at 0.575)
# Coverage, dates, eligibility, relative risks and attributable fractions unchanged. Adherence scales the
# trial effect (a modeling assumption); achieved hypertension control receives no adherence discount.
# Reported: statins only (statins_only) and the package (all_four), against the production BAU.
# Run from the repository root in a fresh R session (sourcing runs the family):
#   Rscript -e "source('code/8.9_sensitivity_statin_adherence.R')"
#   Rscript "code/8.9_sensitivity_statin_adherence.R" --dsa-pilot=default
#   Rscript "code/0. master.R" 8 "--dsa=statin_adherence"
# options(rtsl.dsa_define_only = TRUE) before source() only defines dsa_family_statin_adherence.
#===============================================================================

if (!exists("dsa_family", mode = "function")) {
  if (!exists("check_trend_settings", mode = "function")) { options(rtsl.setup_only = TRUE); source("code/0. master.R") }
  source(paste0(wd_code, "8.0_sensitivity_helpers.R"))
}

dsa_family_statin_adherence <- local({
  r <- model_params_reference()$statins
  if (!identical(c(r$adherence_primary, r$adherence_secondary), c(0.575, 0.644)))
    stop("Stage 8 (statin_adherence): the reference adherence is not 0.575 / 0.644; review this family before running it", call. = FALSE)
  av <- function(id, field, value, lab, which)
    dsa_variant(id, sprintf("Statin adherence, %s prevention: %s 95%% confidence limit", which, lab),
                setNames(list(value), paste0("statins$", field)), c("statins_only", "all_four"),
                formatC(r[[field]], format = "f", digits = 3), formatC(value, format = "f", digits = 3))
  dsa_family(
    name  = "statin_adherence",
    file  = "8.9_sensitivity_statin_adherence.R",
    title = "Statin adherence: 95% confidence limits, primary and secondary prevention separately",
    type  = "parameter",
    description = paste(
      "Primary-prevention adherence 0.486 or 0.663 (reference 0.575) with secondary adherence 0.644, or secondary-prevention",
      "adherence 0.596 or 0.692 (reference 0.644) with primary adherence 0.575 (Basios et al. 2025, 95% confidence limits);",
      "everything else unchanged."),
    variants = list(
      av("primary_lower",   "adherence_primary",   0.486, "lower", "primary"),
      av("primary_upper",   "adherence_primary",   0.663, "upper", "primary"),
      av("secondary_lower", "adherence_secondary", 0.596, "lower", "secondary"),
      av("secondary_upper", "adherence_secondary", 0.692, "upper", "secondary")),
    static_check = function(v, p, ref_params, inputs) {
      f <- sub("^statins\\$", "", names(v$set)); other <- setdiff(c("adherence_primary", "adherence_secondary"), f)
      rbind(
        dsa_chk("only one adherence value changes; the other stays at the reference",
                identical(p$statins[setdiff(names(p$statins), f)], ref_params$statins[setdiff(names(ref_params$statins), f)]),
                detail = sprintf("%s = %g", other, p$statins[[other]])),
        dsa_chk("value within the reported 95% confidence interval", p$statins[[f]] >= c(adherence_primary = 0.486, adherence_secondary = 0.596)[[f]] &&
                  p$statins[[f]] <= c(adherence_primary = 0.663, adherence_secondary = 0.692)[[f]], max_dev = p$statins[[f]]),
        dsa_chk("no adherence discount on hypertension control (hypertension settings unchanged)", identical(p$hypertension, ref_params$hypertension)))
    },
    check = function(v, out, ref) {
      f <- sub("^statins\\$", "", names(v$set)); lower <- v$set[[1]] < model_params_reference()$statins[[f]]
      j <- dsa_eff_join(out, ref, "statins_only"); jj <- j[cause %in% c("ihd", "istroke") & year >= 2026]
      chg <- if (f == "adherence_primary") "eff_ir" else "eff_cf"; fix <- setdiff(c("eff_ir", "eff_cf"), chg)
      d <- jj[[chg]] - jj[[paste0("ref_", chg)]]
      rbind(
        dsa_chk(sprintf("%s identical to the reference (other adherence unchanged)", fix), all(j[[fix]] == j[[paste0("ref_", fix)]]), nrow(j)),
        dsa_chk(sprintf("%s %s the reference for IHD and ischemic stroke (%s adherence)", chg, if (lower) "at or above" else "at or below",
                        if (lower) "lower" else "higher"), if (lower) all(d >= -1e-15) else all(d <= 1e-15), nrow(jj), max(abs(d))),
        dsa_chk("other causes unaffected", all(j[!cause %in% c("ihd", "istroke"), eff_ir == ref_eff_ir & eff_cf == ref_eff_cf])))
    })
})

run_dsa_statin_adherence <- function(countries = NULL, workers = dsa_default_workers, variants = NULL)
  dsa_family_run(dsa_family_statin_adherence, countries = countries, workers = workers, variants = variants)

dsa_family_main(dsa_family_statin_adherence)
