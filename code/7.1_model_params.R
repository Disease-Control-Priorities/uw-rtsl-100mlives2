#===============================================================================
# code/7.1_model_params.R  --  Stage 7 parameters: the one authoritative reference
#                              configuration, its legacy variant, the production
#                              scenarios, run defaults and validation
#-------------------------------------------------------------------------------
# Defines functions only: sourcing this file reads no data, starts nothing and writes
# nothing. Every stage-7 run takes its scientific settings from here:
#   model_params_reference()   the reference (production and every sensitivity analysis)
#   model_params_legacy()      the 2026-11-23 production settings (secondary statin
#                              adherence 0.664), kept only to reproduce archived results
#   model_scenarios_reference() the eight production scenarios
#   model_run_defaults()       operational defaults (workers)
#   validate_model_params()    stops on a missing, malformed or unsupported setting
# The engine (code/7.0_model_engine.R) receives the resolved list explicitly; no default
# value of any setting below is repeated in the master, the runner or the stage-8 files.
# Every value is the executed setting of the stage-7 runner used for the 2026-11-23
# production run (runner md5 f4776e8bb7998affd7a6d643d45549d4), except the dated changes
# listed in meta$changes. Scientific inputs read from files (relative risks, sodium,
# TFA, statin and coverage data) are listed in model_input_paths() of the engine.
#===============================================================================

model_params_reference <- function() {
  list(
    meta = list(
      config      = "reference",
      description = "Reference configuration of the 100 million lives model (stage 7).",
      basis       = "Executed settings of the 2026-11-23 production runner (md5 f4776e8bb7998affd7a6d643d45549d4).",
      changes     = data.frame(
        date      = "2026-11-30",
        parameter = "statins$adherence_secondary",
        from      = 0.664,
        to        = 0.644,
        reason    = paste("Match Basios et al. 2025 (doi:10.1093/eurjpc/zwaf769): secondary-prevention adherence 64.4%",
                          "(95% CI 59.6-69.2%); primary prevention stays 57.5%."),
        stringsAsFactors = FALSE)),

    # Projection frame. first_year must equal stage7_first_year of code/0. master.R (stage 6
    # trims b_rates to it); last_year is the last projected year of cal_config$years_proj.
    model = list(
      first_year = 2017L,                 # cohort seed year: states are initialised from Nx, PREVt0, DIS.mx.t0
      last_year  = 2050L,                 # last projected year
      entry_age  = 20L,                   # age-20 rows are re-seeded every year
      open_age   = 95L,                   # terminal age row; its stock is not carried forward
      causes     = c("ihd", "istroke", "hstroke", "hhd"),
      bp_bins    = c("<120", "120-129", "130-139", "140-149", "150-159", "160-169", "170-179", "180+"),  # SBP, mmHg
      bp_data_rows_per_year = 224L,       # rows per country-year of the BP input: 8 bins x 2 sexes x 14 age groups
      excluded_locations = c("Greenland", "Bermuda")),  # not modelled (as in the production runner)

    # Blood-pressure evidence shared by the hypertension and sodium modules.
    bp_evidence = list(
      # Ettehad et al. 2016 (Lancet) RR per 10 mmHg SBP reduction by baseline SBP category
      # (ettehad_rr_bp_reduction_10mmHg.csv). Model causes take these outcome rows; haemorrhagic
      # stroke uses the pooled stroke row, as in the production runner.
      ettehad_cause_map = c(ihd = "Coronary heart disease", hhd = "Heart failure",
                            istroke = "Stroke", hstroke = "Stroke"),
      # Model SBP bin -> Ettehad baseline SBP category.
      ettehad_bin_map = c("<120" = "<130", "120-129" = "<130", "130-139" = "130-139", "140-149" = "140-149",
                          "150-159" = "150-159", "160-169" = ">=160", "170-179" = ">=160", "180+" = ">=160"),
      # Tolerance for the rebuilt Ettehad treatment-effect table against the stored reference table
      # (ettehad_rr_bp_reduction_effects.xlsx) when the achieved-SBP targets are the reference ones.
      ettehad_reference_tol = 1e-12,
      # GBD 2019 SBP relative risks per 10 mmHg (IHME_GBD_2019_RELATIVE_RISKS_Y2020M10D15_HTN.xlsx)
      # distribute baseline incidence over the SBP bins: RR_bin = RR10^((midpoint - 120)/10), 1 below 120.
      # The midpoints and reference SBP are fixed inside the engine (get_gbd_relative_risks).
      # Joint hypertension-sodium pathway: "multiplicative" multiplies the two modules' incidence
      # and case-fatality ratios, each computed on the untreated SBP distribution (reference).
      joint_pathway = "multiplicative"),

    # Hypertension control (antihypertensive treatment).
    hypertension = list(
      target_control = 0.50,              # share of hypertensive adults controlled at target_year (proportion)
      start_year     = 2026L,             # first year of scale-up (inclusive-year convention)
      target_year    = 2040L,             # year the target is reached; held afterwards
      shape          = "linear",          # scale-up trajectory of the increment above baseline
      achievement    = 1,                 # fraction of the planned increment achieved (1 = full)
      baseline_year  = 2024L,             # year of baseline control in hbp_control_data.rds (NCD-RisC based, stage 4)
      # Eligibility: untreated SBP bins whose people can become newly controlled (SBP >= 140 mmHg).
      eligible_bins  = c("140-149", "150-159", "160-169", "170-179", "180+"),
      # Achieved SBP bin of the newly controlled, by diabetes status: each 10-mmHg step from the
      # person's bin down to this bin applies that bin's Ettehad RR (build_ettehad_effects()).
      # Effects are weighted by the country's diabetes prevalence (BP input file).
      achieved_sbp   = c(nodiabetes = "130-139", diabetes = "120-129"),
      # Relative CF reduction per unit of newly controlled coverage (eligible-bin weighted).
      cf_reduction_per_control = c(ihd = 0.24, istroke = 0.36, hstroke = 0.76, hhd = 0.20)),

    # Population sodium reduction.
    sodium = list(
      method         = "percent",         # "percent": reduction is a share of current intake ("target", "app": legacy alternatives)
      reduction      = 0.30,              # relative reduction of intake (proportion)
      start_year     = 2026L,
      target_year    = 2030L,
      shape          = "linear",
      achievement    = 1,                 # fraction of the planned (floor-limited) reduction achieved
      floor          = 2,                 # minimum achieved intake, g sodium/day
      baseline_year  = 2024L,             # year of current intake in sodium_policy_scenarios.rds (replaces the BP-file salt)
      sbp_per_g_hypertensive = 2.8,       # SBP fall, mmHg per g/day sodium, among people with raised BP (Filippini dose-response)
      sbp_per_g_normotensive = 1.0,       # same among people without raised BP
      rr_step_mmhg   = 10),               # the Ettehad RR is per 10 mmHg: effect = (1 - RR10) * SBP fall / 10

    # Trans-fat (TFA) elimination: an incremental policy on top of existing policies in BAU.
    tfa = list(
      target         = 0,                 # target intake, % of energy from TFA
      start_year     = 2028L,             # first year the incremental policy acts (intake falls in one step)
      achievement    = 1,                 # fraction of the planned exposure reduction achieved
      cause          = "ihd",             # TFA lowers IHD case fatality only
      # IHD RR per 1% of energy from TFA, by age (GBD-based gradient); 1 outside these ages.
      rr_by_age = list(age_min = c(20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 75, 80),
                       age_max = c(24, 29, 34, 39, 44, 49, 54, 59, 64, 69, 74, 79, Inf),
                       rr      = c(1.21, 1.20, 1.19, 1.18, 1.17, 1.16, 1.15, 1.14, 1.13, 1.11, 1.10, 1.09, 1.07))),

    # Statins.
    statins = list(
      target_coverage = 0.60,             # total coverage at target_year (proportion of the eligible population)
      start_year      = 2026L,
      target_year     = 2050L,
      shape           = "linear",
      achievement     = 1,                # fraction of the planned coverage increment achieved
      baseline_year   = 2024L,            # year of current coverage in statin_data.rds
      # Basios et al. 2025, Eur J Prev Cardiol, doi:10.1093/eurjpc/zwaf769 (good adherence: >= 80% of
      # medication use): primary prevention 0.575 (95% CI 0.486-0.663), secondary 0.644 (0.596-0.692).
      # Secondary was 0.664 before 2026-11-30 (model_params_legacy()); see meta$changes.
      adherence_primary   = 0.575,        # scales incidence effects (primary prevention)
      adherence_secondary = 0.644,        # scales case-fatality effects (secondary prevention)
      # CTT trials (Lancet 2010, doi:10.1016/S0140-6736(10)61350-5), as used in the production runner.
      rr = list(ir_ihd = 0.74, ir_istroke = 0.80, cf_ihd = 0.80, cf_istroke = 0.96),
      # Default high-FPG attributable fractions where af_statins.rds has no country value (GBD 2021).
      af_default = list(ihd = 0.1497, istroke = 0.1161),
      age_min         = 40L,              # effects apply from this age
      prop_athero_stroke = 0.60),         # atherosclerotic share of ischaemic stroke (CF effect only)

    # Probability guards, in the order the model applies them; each keeps its own meaning.
    guards = list(
      # 1. Input guard on the stage-6 rates before any intervention: IR or CF >= 1 -> input_cap, < 0 -> 0.
      input_cap = 0.99,
      # 2. After all interventions: IR or CF > post_intervention_cap -> post_intervention_cap.
      post_intervention_cap = 0.99)
    # 3. State non-negativity inside the annual transition (sick, dead, pop, all.mx, well < 0 -> 0)
    #    is part of the engine's state equations and has no setting.
  )
}

# The 2026-11-23 production settings: the reference with secondary statin adherence 0.664.
# For reproducing the archived legacy results only; never the default.
model_params_legacy <- function() {
  p <- model_params_reference()
  p$statins$adherence_secondary <- 0.664
  p$meta <- list(
    config      = "legacy_2026-11-23_adh0664",
    description = "Reproduces the 2026-11-23 production run (output/archive/legacy_adh0664_20261123/).",
    basis       = p$meta$basis,
    changes     = data.frame(date = "2026-11-23", parameter = "statins$adherence_secondary",
                             from = p$statins$adherence_secondary, to = 0.664,
                             reason = "Legacy value of the 2026-11-23 production runner.", stringsAsFactors = FALSE))
  p
}

# The eight production scenarios (names are the scenario column of the output files).
model_scenarios_reference <- function() {
  list(
    baseline      = character(0),
    bp_only       = "antihypertensive",
    sodium_only   = "sodium",
    tfa_only      = "tfa",
    statins_only  = "statins",
    bp_sodium     = c("antihypertensive", "sodium"),
    bp_sodium_tfa = c("antihypertensive", "sodium", "tfa"),
    all_four      = c("antihypertensive", "sodium", "tfa", "statins"))
}

# Operational defaults (not scientific): PSOCK workers for a full run. Three workers fit the
# memory of the analysis machine (see the stage-7 stability notes); override with
# --stage7-workers=<n> (master) or --dsa-workers=<n> (stage 8).
model_run_defaults <- function() list(workers = 3L)

# Stops on a missing, malformed or unsupported setting. Non-reference options used only by the
# stage-8 sensitivity families (dev/sensitivity_families_implementation.md), never set by
# model_params_reference(): shapes "backloaded" and "s_shaped" (scaleup_shapes in the engine);
# bp_evidence$joint_pathway = "overlap", which requires bp_evidence$overlap_attenuation in [0, 1];
# hypertension$achieved_sbp_baseline, the achieved bin of people controlled at baseline when it
# differs from that of the newly controlled (absent = achieved_sbp).
validate_model_params <- function(p) {
  bad <- function(...) stop("Model parameters: ", ..., call. = FALSE)
  num1 <- function(x, lo = -Inf, hi = Inf) is.numeric(x) && length(x) == 1L && is.finite(x) && x >= lo && x <= hi
  yr1  <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x) && x == round(x) && x >= 1990 && x <= 2100
  need <- c("meta", "model", "bp_evidence", "hypertension", "sodium", "tfa", "statins", "guards")
  if (!is.list(p) || length(setdiff(need, names(p)))) bad("missing sections ", paste(setdiff(need, names(p)), collapse = ", "))
  fields <- list(
    model        = c("first_year", "last_year", "entry_age", "open_age", "causes", "bp_bins", "bp_data_rows_per_year", "excluded_locations"),
    bp_evidence  = c("ettehad_cause_map", "ettehad_bin_map", "ettehad_reference_tol", "joint_pathway"),
    hypertension = c("target_control", "start_year", "target_year", "shape", "achievement", "baseline_year", "eligible_bins",
                     "achieved_sbp", "cf_reduction_per_control"),
    sodium       = c("method", "reduction", "start_year", "target_year", "shape", "achievement", "floor", "baseline_year",
                     "sbp_per_g_hypertensive", "sbp_per_g_normotensive", "rr_step_mmhg"),
    tfa          = c("target", "start_year", "achievement", "cause", "rr_by_age"),
    statins      = c("target_coverage", "start_year", "target_year", "shape", "achievement", "baseline_year", "adherence_primary",
                     "adherence_secondary", "rr", "af_default", "age_min", "prop_athero_stroke"),
    guards       = c("input_cap", "post_intervention_cap"))
  for (s in names(fields)) {
    miss <- setdiff(fields[[s]], names(p[[s]]))
    if (length(miss)) bad(s, " lacks ", paste(miss, collapse = ", "))
  }
  if (!is.character(p$meta$config) || length(p$meta$config) != 1L || !nzchar(p$meta$config)) bad("meta$config must name the configuration")
  m <- p$model
  if (!yr1(m$first_year) || !yr1(m$last_year) || m$last_year <= m$first_year) bad("model years invalid")
  if (!identical(m$causes, c("ihd", "istroke", "hstroke", "hhd"))) bad("model$causes must be ihd, istroke, hstroke, hhd")
  bins <- m$bp_bins
  if (!identical(bins, c("<120", "120-129", "130-139", "140-149", "150-159", "160-169", "170-179", "180+")))
    bad("model$bp_bins must be the eight SBP bins of the BP input")
  e <- p$bp_evidence
  if (!setequal(names(e$ettehad_cause_map), m$causes)) bad("bp_evidence$ettehad_cause_map must name every model cause")
  if (!setequal(names(e$ettehad_bin_map), bins)) bad("bp_evidence$ettehad_bin_map must map every SBP bin")
  if (!num1(e$ettehad_reference_tol, 0, 1e-6)) bad("bp_evidence$ettehad_reference_tol invalid")
  if (identical(e$joint_pathway, "multiplicative")) {
    if (!is.null(e$overlap_attenuation)) bad("bp_evidence$overlap_attenuation is used only with joint_pathway \"overlap\"")
  } else if (identical(e$joint_pathway, "overlap")) {
    if (!num1(e$overlap_attenuation, 0, 1)) bad("bp_evidence$joint_pathway \"overlap\" needs overlap_attenuation in [0, 1]")
  } else bad("bp_evidence$joint_pathway '", e$joint_pathway, "' is not implemented (\"multiplicative\" or \"overlap\")")
  shapes <- c("linear", "backloaded", "s_shaped")   # = scaleup_shapes of code/7.0_model_engine.R
  for (s in c("hypertension", "sodium", "statins")) {
    q <- p[[s]]
    if (!is.character(q$shape) || length(q$shape) != 1L || !q$shape %in% shapes)
      bad(s, "$shape '", paste(q$shape, collapse = ","), "' is not implemented (", paste(shapes, collapse = ", "), ")")
    if (!yr1(q$start_year) || !yr1(q$target_year) || q$target_year < q$start_year) bad(s, " start/target years invalid")
  }
  for (s in c("hypertension", "sodium", "tfa", "statins"))
    if (!num1(p[[s]]$achievement, 0, 1)) bad(s, "$achievement must be in [0, 1]")
  h <- p$hypertension
  if (!num1(h$target_control, 0, 1)) bad("hypertension$target_control must be in [0, 1]")
  if (!yr1(h$baseline_year)) bad("hypertension$baseline_year invalid")
  if (!length(h$eligible_bins) || !all(h$eligible_bins %in% bins)) bad("hypertension$eligible_bins must be SBP bins")
  for (k in c("achieved_sbp", "achieved_sbp_baseline")) {
    a <- h[[k]]
    if (k == "achieved_sbp_baseline" && is.null(a)) next
    if (!is.character(a) || !setequal(names(a), c("nodiabetes", "diabetes")) || length(a) != 2L || !all(a %in% bins) ||
        any(match(a, bins) >= min(match(h$eligible_bins, bins))))
      bad("hypertension$", k, " must name SBP bins below every eligible bin, for nodiabetes and diabetes")
  }
  if (!setequal(names(h$cf_reduction_per_control), m$causes) || any(!is.finite(h$cf_reduction_per_control)) ||
      any(h$cf_reduction_per_control < 0 | h$cf_reduction_per_control > 1))
    bad("hypertension$cf_reduction_per_control must give a value in [0, 1] for every model cause")
  s <- p$sodium
  if (!s$method %in% c("percent", "target", "app")) bad("sodium$method must be percent, target or app")
  if (!num1(s$reduction, 0) || (s$method == "percent" && s$reduction > 1)) bad("sodium$reduction invalid")
  if (!num1(s$floor, 0) || !num1(s$sbp_per_g_hypertensive, 0) || !num1(s$sbp_per_g_normotensive, 0) || !num1(s$rr_step_mmhg, 1e-9))
    bad("sodium floor, SBP coefficients or rr_step_mmhg invalid")
  if (!yr1(s$baseline_year)) bad("sodium$baseline_year invalid")
  t <- p$tfa
  if (!num1(t$target, 0) || !yr1(t$start_year) || !t$cause %in% m$causes) bad("tfa target, start_year or cause invalid")
  r <- t$rr_by_age
  if (!is.list(r) || !setequal(names(r), c("age_min", "age_max", "rr")) || length(unique(lengths(r))) != 1L ||
      any(r$age_max < r$age_min) || any(r$rr < 1)) bad("tfa$rr_by_age invalid")
  st <- p$statins
  if (!num1(st$target_coverage, 0, 1) || !yr1(st$baseline_year)) bad("statins target_coverage or baseline_year invalid")
  if (!num1(st$adherence_primary, 0, 1) || !num1(st$adherence_secondary, 0, 1)) bad("statin adherence must be in [0, 1]")
  if (!setequal(names(st$rr), c("ir_ihd", "ir_istroke", "cf_ihd", "cf_istroke")) || any(unlist(st$rr) <= 0 | unlist(st$rr) > 1))
    bad("statins$rr must give ir_ihd, ir_istroke, cf_ihd, cf_istroke in (0, 1]")
  if (!setequal(names(st$af_default), c("ihd", "istroke")) || any(unlist(st$af_default) < 0 | unlist(st$af_default) > 1))
    bad("statins$af_default invalid")
  if (!num1(st$age_min, 20, 95) || !num1(st$prop_athero_stroke, 0, 1)) bad("statins age_min or prop_athero_stroke invalid")
  g <- p$guards
  if (!num1(g$input_cap, 0, 1) || !num1(g$post_intervention_cap, 0, 1)) bad("guards must be probabilities")
  invisible(TRUE)
}
