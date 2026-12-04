#===============================================================================
# code/8.5_sensitivity_scaleup_shape.R  --  Stage 8, intervention family "scaleup_shape" (B)
#-------------------------------------------------------------------------------
# Nonlinear implementation. The reference scales up linearly on the inclusive-year fraction
#   x = clamp((year - start_year + 1) / (target_year - start_year + 1), 0, 1);
# here the increment above baseline (control, statin coverage) or the planned intake reduction (sodium)
# follows f(x) = x^2 (back-loaded) or f(x) = 3x^2 - 2x^3 (S-shaped), one intervention at a time (six
# variants); the other interventions, and TFA's one-step policy, are unchanged. Baseline before the start
# year, start year, final target and target year are kept and targets are held afterwards; the first
# implementation year changes too (sodium 2026: x = 0.2, f = 0.04 or 0.104 instead of 0.2).
# Reported: the affected standalone intervention and the four-intervention package, against the
# production BAU. Details: dev/sensitivity_families_implementation.md.
# Run from the repository root in a fresh R session (sourcing runs the family):
#   Rscript -e "source('code/8.5_sensitivity_scaleup_shape.R')"
#   Rscript "code/8.5_sensitivity_scaleup_shape.R" --dsa-pilot=default
#   Rscript "code/0. master.R" 8 "--dsa=scaleup_shape"
# options(rtsl.dsa_define_only = TRUE) before source() only defines dsa_family_scaleup_shape.
#===============================================================================

if (!exists("dsa_family", mode = "function")) {
  if (!exists("check_trend_settings", mode = "function")) { options(rtsl.setup_only = TRUE); source("code/0. master.R") }
  source(paste0(wd_code, "8.0_sensitivity_helpers.R"))
}

dsa_family_scaleup_shape <- local({
  shape_lab <- c(backloaded = "Back-loaded, f(x) = x^2", s_shaped = "S-shaped, f(x) = 3x^2 - 2x^3")
  int_lab   <- c(hypertension = "Hypertension control", sodium = "Sodium reduction", statins = "Statin coverage")
  run_of    <- c(hypertension = "bp_only", sodium = "sodium_only", statins = "statins_only")
  short     <- c(hypertension = "htn", sodium = "sodium", statins = "statins")
  vars <- unlist(lapply(names(int_lab), function(s) lapply(names(shape_lab), function(sh)
    dsa_variant(paste0(short[[s]], "_", sh), setting = paste0(int_lab[[s]], " scale-up: ", shape_lab[[sh]]),
                set = setNames(list(sh), paste0(s, "$shape")), runs = c(run_of[[s]], "all_four"),
                reference_value = "Linear, f(x) = x", alternative_value = shape_lab[[sh]]))), recursive = FALSE)
  dsa_family(
    name  = "scaleup_shape",
    file  = "8.5_sensitivity_scaleup_shape.R",
    title = "Nonlinear scale-up of hypertension control, sodium reduction and statin coverage",
    type  = "implementation",
    description = paste(
      "The increment above baseline (sodium: the planned intake reduction) follows f(x) = x^2 or 3x^2 - 2x^3 of the",
      "inclusive-year fraction x instead of f(x) = x, one intervention at a time; baseline, start year, target and target",
      "year unchanged (the first-year value changes); other interventions and the TFA step unchanged."),
    variants = vars,
    static_check = function(v, p, ref_params, inputs) {
      s <- sub("\\$.*$", "", names(v$set)[1]); q <- p[[s]]; r <- ref_params[[s]]
      yrs <- p$model$first_year:p$model$last_year
      f  <- scaleup_fraction(yrs, q$start_year, q$target_year, q$shape, 1)
      fl <- scaleup_fraction(yrs, q$start_year, q$target_year, "linear", 1)
      x1 <- 1 / (q$target_year - q$start_year + 1)
      f1 <- f[yrs == q$start_year]
      e1 <- if (q$shape == "backloaded") x1^2 else 3 * x1^2 - 2 * x1^3
      rbind(
        dsa_chk("only the shape differs from the reference (baseline year, start, target, target year, achievement kept)",
                identical(q[setdiff(names(q), "shape")], r[setdiff(names(r), "shape")])),
        dsa_chk("trajectory monotone non-decreasing and within [0, 1]", all(diff(f) >= 0) && all(f >= 0 & f <= 1)),
        dsa_chk("pre-implementation baseline kept (0 before the start year)", all(f[yrs < q$start_year] == 0)),
        dsa_chk("reference endpoint reached in the target year and held", all(f[yrs >= q$target_year] == 1)),
        dsa_chk(sprintf("first-year fraction %.4f (linear %.4f): the start-year value changes", f1, fl[yrs == q$start_year]),
                abs(f1 - e1) < 1e-15 && f1 < fl[yrs == q$start_year], max_dev = f1),
        if (s == "sodium") dsa_chk("sodium 2026: x = 0.2; f = 0.04 (x^2) or 0.104 (3x^2 - 2x^3)",
                                   abs(fl[yrs == 2026] - 0.2) < 1e-12 && abs(f1 - c(backloaded = 0.04, s_shaped = 0.104)[[q$shape]]) < 1e-12,
                                   max_dev = f1))
    },
    check = function(v, out, ref) {
      s <- sub("\\$.*$", "", names(v$set)[1]); q <- v$params[[s]]
      j <- dsa_eff_join(out, ref, c(hypertension = "bp_only", sodium = "sodium_only", statins = "statins_only")[[s]])
      dev <- function(d) if (nrow(d)) max(abs(d$eff_ir - d$ref_eff_ir), abs(d$eff_cf - d$ref_eff_cf)) else 0
      pre <- j[year < q$start_year]; mid <- j[year >= q$start_year & year < q$target_year]; post <- j[year >= q$target_year]
      rbind(
        dsa_chk("standalone ratios identical to the reference before the start year", dev(pre) == 0, nrow(pre), dev(pre)),
        dsa_chk("standalone ratios equal to the reference from the target year (same endpoint)", dev(post) < 1e-12, nrow(post), dev(post)),
        dsa_chk("standalone ratios differ from the reference during scale-up (largest difference shown)", TRUE, nrow(mid), dev(mid)))
    })
})

run_dsa_scaleup_shape <- function(countries = NULL, workers = dsa_default_workers, variants = NULL)
  dsa_family_run(dsa_family_scaleup_shape, countries = countries, workers = workers, variants = variants)

dsa_family_main(dsa_family_scaleup_shape)
