#===============================================================================
# code/7.0_model_engine.R  --  Stage 7 engine: multistate CVD projection with the four
#                              intervention modules, shared by every stage-7 run
#-------------------------------------------------------------------------------
# Defines functions only: sourcing this file reads no data, starts no cluster, changes no
# existing object and writes nothing. Production (code/7. model_100_..._noaroc.R, sourced by
# the master and by the stage-8 child), sensitivity analyses and validation runs call the
# same functions with explicit inputs and parameters:
#
#   paths  <- model_input_paths(wd, wd_code, wd_data, wd_raw)
#   inputs <- load_model_inputs(paths)                      # reads the intervention inputs
#   params <- model_params_reference()                      # code/7.1_model_params.R
#   rec    <- run_model(params, model_scenarios_reference(), model_countries(data.in, params),
#                       inputs, rates = b_rates, bp = list(data_in = data.in, inc = inc),
#                       out_dir = <folder>, workers = 3)    # one .rds and log per country
#
# b_rates, data.in and inc come from stage 6 (code/6. build_baseline.R) in the same session.
# run_model() writes <out_dir>/model_output_part_<Country>.rds and log_<Country>.txt and
# returns a run record (status per country, provenance); callers write the manifests.
#
# The disease-state equations and intervention formulas are those of the stage-7 runner of
# the 2026-11-23 production run (md5 f4776e8bb7998affd7a6d643d45549d4), moved here with
# their constants taken from the parameter list. Row orders before every grouped sum are
# kept, so the legacy parameters reproduce that run (dev/stage7_engine_implementation.md).
# Differences from that runner:
#   - inputs, rates and parameters are passed explicitly (no globals, no clusterExport list);
#     each country's slice is a copy, so no country or scenario can change another's inputs;
#   - code whose result was discarded (a diabetes-weighted effect overwritten in the sodium
#     module, dementia branches; dementia is not modelled) and loop years beyond last_year
#     (no rows) are dropped;
#   - two floating-point conventions (outputs change by <= 1.9e-9 persons, 3.3e-14 relative;
#     with both restored the 2026-11-23 outputs are reproduced bit for bit):
#     (a) the Ettehad treatment-effect table is rebuilt from the 10-mmHg RRs and the achieved-SBP
#         targets (build_ettehad_effects); one cell (hhd, 160-169, no diabetes) differs from the
#         stored table (ettehad_rr_bp_reduction_effects.xlsx) by 1.1e-16;
#     (b) the sodium ramp uses scaleup_fraction() like the coverage ramps, which never exceeds
#         its target; the earlier sodium code could exceed it by one rounding unit in the target year;
#   - operational: warnings are logged without stopping a country (the earlier handler
#     returned NULL on the first warning), errors and failed saves are recorded per country,
#     and the run is marked incomplete if any required country fails.
# Sensitivity extensions (2026-12-01, dev/sensitivity_families_implementation.md), inactive with
# the reference parameters, whose code paths are unchanged: scale-up shapes "backloaded" and
# "s_shaped" (scaleup_fraction), a separate achieved SBP for people controlled at baseline
# (hypertension$achieved_sbp_baseline) and the "overlap" joint BP pathway (bp_evidence$joint_pathway,
# overlap_attenuation; overlap_share_newly_controlled). Reference equivalence of this file is
# checked against the production outputs by run_dsa_engine_check() (code/8.0_sensitivity_helpers.R).
#===============================================================================

#...........................................................
# Inputs ----
#...........................................................

# Files read by the engine (and the engine and parameter sources, for provenance).
model_input_paths <- function(wd, wd_code, wd_data, wd_raw) {
  list(
    engine          = paste0(wd_code, "7.0_model_engine.R"),
    params          = paste0(wd_code, "7.1_model_params.R"),
    gbd_rr          = paste0(wd_raw, "GBD/IHME_GBD_2019_RELATIVE_RISKS_Y2020M10D15_HTN.xlsx"),
    ettehad_rr10    = paste0(wd, "ettehad_rr_bp_reduction_10mmHg.csv"),
    ettehad_effects = paste0(wd, "ettehad_rr_bp_reduction_effects.xlsx"),
    hbp_control     = paste0(wd_data, "BloodPressure/hbp_control_data.rds"),
    sodium          = paste0(wd_data, "Sodium/sodium_policy_scenarios.rds"),
    tfa             = paste0(wd_data, "TFAPolicy/tfa_policy_scenarios.rds"),
    statins         = paste0(wd_data, "Statins/statin_data.rds"),
    af_statins      = paste0(wd_data, "Statins/af_statins.rds"))
}

# Reads the intervention inputs (nothing else). Returns plain tables plus their md5s.
load_model_inputs <- function(paths) {
  need <- c("gbd_rr", "ettehad_rr10", "ettehad_effects", "hbp_control", "sodium", "tfa", "statins", "af_statins")
  miss <- setdiff(need, names(paths))
  if (length(miss)) stop("load_model_inputs: paths lack ", paste(miss, collapse = ", "), call. = FALSE)
  f <- unlist(paths)
  if (any(!file.exists(f))) stop("load_model_inputs: missing files:\n  ", paste(f[!file.exists(f)], collapse = "\n  "), call. = FALSE)

  # GBD 2019 SBP relative risks per 10 mmHg, single-year ages 20-95 (20-24 takes 25-29).
  gbd <- as.data.table(readxl::read_excel(paths$gbd_rr, sheet = "Sheet1", range = "A3:AB20"))
  gbd[, c("Category / Units", "Morbidity / Mortality", "Sex", "All-age") := NULL]
  gbd[, `20-24 years` := `25-29 years`]
  gbd[, (2:8) := NULL]
  gbd <- melt(gbd, id.vars = c("Risk-Outcome"), variable.name = "age", value.name = "rr_per_10mmhg")
  gbd[, age := gsub(" years", "", age)]
  gbd[, rr_per_10mmhg := as.numeric(sub("^\\s*([0-9.]+).*", "\\1", rr_per_10mmhg))]
  gbd[, cause := fcase(
    `Risk-Outcome` == "Ischaemic heart disease", "ihd",
    `Risk-Outcome` == "Ischaemic stroke", "istroke",
    `Risk-Outcome` == "Intracerebral hemorrhage", "hstroke",
    `Risk-Outcome` == "Hypertensive heart disease", "hhd",
    default = NA_character_)]
  gbd[, `Risk-Outcome` := NULL]
  gbd <- gbd[cause %in% c("ihd", "istroke", "hstroke", "hhd")]
  expand_age <- function(age_group) {
    if (grepl("\\+", age_group)) {
      start <- as.numeric(sub("\\+", "", age_group))
      return(start:95)
    }
    bounds <- as.numeric(unlist(strsplit(age_group, "-")))
    bounds[1]:bounds[2]
  }
  gbd <- gbd[, .(age_single = expand_age(age)), by = .(age, rr_per_10mmhg, cause)]
  gbd[, age_single := as.integer(age_single)]
  gbd[, age := age_single]
  gbd[, age_single := NULL]

  tfa <- copy(as.data.table(readRDS(paths$tfa)))
  tfa[, tfa_current := tfa_current * 100]   # proportion of energy -> % of energy
  tfa[, tfa_target  := tfa_target * 100]

  list(
    gbd_rr              = gbd,
    ettehad_rr10        = fread(paths$ettehad_rr10),
    ettehad_effects_ref = as.data.table(readxl::read_excel(paths$ettehad_effects, sheet = "Sheet1")),
    hbp_control         = as.data.table(readRDS(paths$hbp_control)),
    sodium              = as.data.table(readRDS(paths$sodium)),
    tfa                 = tfa,
    statins             = as.data.table(readRDS(paths$statins)),
    af_statins          = as.data.table(readRDS(paths$af_statins)),
    provenance = list(paths = paths,
                      files = data.table(input = names(paths), path = unname(f), md5 = unname(tools::md5sum(f)))))
}

# Ettehad mappings for the model's SBP bins.
#   rr_bins: RR per 10 mmHg of each (cause, bin), used by the sodium module.
#   effects: treatment effect of moving a newly controlled person from bin b down to the
#            achieved bin: 1 - prod(RR10 of the bins above the achieved bin up to b), by
#            diabetes status; bins outside eligibility carry 1 (no coverage reaches them).
# Each 10-mmHg step uses the RR of the bin it starts from, as in the stored reference table.
build_ettehad_effects <- function(rr_table, achieved_targets, eligible_bins, bp_bins, bin_map, cause_map) {
  rr <- as.data.table(rr_table)[SBP_Category != "Total"]
  if (!setequal(names(achieved_targets), c("nodiabetes", "diabetes")) || !all(achieved_targets %in% bp_bins))
    stop("build_ettehad_effects: achieved_targets must name an SBP bin for nodiabetes and diabetes", call. = FALSE)
  if (any(match(achieved_targets, bp_bins) >= min(match(eligible_bins, bp_bins))))
    stop("build_ettehad_effects: achieved bins must lie below every eligible bin", call. = FALSE)
  rr_bins <- rbindlist(lapply(names(cause_map), function(cz) {
    r <- rr[Cause == cause_map[[cz]]]
    v <- r$RR[match(unname(bin_map[bp_bins]), r$SBP_Category)]
    if (anyNA(v)) stop("build_ettehad_effects: no Ettehad RR for ", cz, call. = FALSE)
    data.table(cause = cz, bp_cat = bp_bins, rr_per_10mmhg = v)
  }))
  cum_rr <- function(r10, target) {
    first <- match(target, bp_bins) + 1L
    vapply(seq_along(bp_bins), function(k)
      if (bp_bins[k] %in% eligible_bins) cumprod(r10[first:k])[k - first + 1L] else 0, numeric(1))
  }
  effects <- rbindlist(lapply(names(cause_map), function(cz) {
    r10 <- rr_bins[cause == cz, rr_per_10mmhg]
    cn <- cum_rr(r10, achieved_targets[["nodiabetes"]])
    cd <- cum_rr(r10, achieved_targets[["diabetes"]])
    elig <- bp_bins %in% eligible_bins
    data.table(cause = cz, bp_cat = bp_bins, rr_per_10mmhg = r10,
               cumulative_rr_nodiabetes = cn, effect_size_nodiabetes = ifelse(elig, 1 - cn, 1),
               cumulative_rr_diabetes = cd, effect_size_diabetes = ifelse(elig, 1 - cd, 1))
  }))
  list(rr_bins = rr_bins, effects = effects, achieved_targets = achieved_targets, eligible_bins = eligible_bins)
}

# Largest absolute difference between a rebuilt effect table and the stored reference table.
compare_ettehad_effects <- function(effects, reference) {
  ref <- as.data.table(reference)[, .(cause, bp_cat, ref_nd = effect_size_nodiabetes, ref_d = effect_size_diabetes)]
  x <- ref[effects, on = .(cause, bp_cat)]
  if (anyNA(x$ref_nd) || anyNA(x$ref_d)) return(Inf)
  max(abs(x$effect_size_nodiabetes - x$ref_nd), abs(x$effect_size_diabetes - x$ref_d))
}

# BP input with each country's current sodium intake (g/day, baseline_year of the sodium
# scenarios) replacing the BP file's salt column where available.
prepare_bp_inputs <- function(data_in, sodium_scenarios, baseline_year) {
  s <- sodium_scenarios[year == baseline_year, .(location, sodium_current)]
  out <- merge(data_in, s, by = "location", all.x = TRUE)
  out[!is.na(sodium_current), salt := sodium_current]
  out[, sodium_current := NULL]
  out
}

# Locations modelled: every location of the stage-6 BP input except the excluded ones.
model_countries <- function(data_in, params) {
  locs <- unique(data_in$location)
  locs[!locs %in% params$model$excluded_locations]
}

#...........................................................
# Helpers ----
#...........................................................

# Scale-up of an increment over [start_year, target_year] with the inclusive-year convention
# (the start year already takes the first step): x = clamp((year - start + 1)/(target - start + 1), 0, 1).
# Returns level * f(x): 0 before start_year, level after target_year. For the linear shape the
# value is computed as level * steps / total steps (the reference arithmetic); level may be a vector.
# Sensitivity shapes (code/8.5_sensitivity_scaleup_shape.R): "backloaded" f(x) = x^2 and
# "s_shaped" f(x) = 3x^2 - 2x^3, both monotone on [0, 1] with f(0) = 0 and f(1) = 1, so the baseline
# before start_year, the start year, the target and the target year are kept (the first-year value changes).
scaleup_shapes <- c("linear", "backloaded", "s_shaped")
scaleup_fraction <- function(year, start_year, target_year, shape = "linear", level = 1) {
  if (!is.character(shape) || length(shape) != 1L || !shape %in% scaleup_shapes)
    stop("scaleup_fraction: shape '", paste(shape, collapse = ","), "' is not one of ", paste(scaleup_shapes, collapse = ", "), call. = FALSE)
  level   <- rep_len(level, length(year))
  elapsed <- pmax(0, year - start_year + 1)
  total   <- target_year - start_year + 1
  if (identical(shape, "linear")) {
    out <- pmin(level * elapsed / total, level)     # reference arithmetic, unchanged
  } else {
    x <- pmin(elapsed / total, 1)
    f <- if (identical(shape, "backloaded")) x^2 else 3 * x^2 - 2 * x^3
    out <- level * f
  }
  out[year < start_year] <- 0
  late <- year > target_year
  out[late] <- level[late]
  out
}

# Weighted average coverage across BP bins (optionally the eligible bins only).
calculate_aggregate_coverage <- function(dt, hypertensive_bins, bp_col = "bp_cat", coverage_col = "coverage_t",
                                         prob_col = "prob", grouping_vars = c("age", "sex", "location", "cause", "year"),
                                         hypertensive_only = NULL) {
  dt_use <- copy(dt)
  if (!is.null(hypertensive_only) && hypertensive_only == TRUE) dt_use <- dt_use[get(bp_col) %in% hypertensive_bins]
  dt_use[, .(coverage_agg = weighted.mean(get(coverage_col), get(prob_col), na.rm = TRUE)), by = grouping_vars]
}

# Diabetes-weighted Ettehad treatment effect of each (bin, cause).
calculate_etihad_cumulative_rr <- function(bp_cat, cause_name, diabetes_weight, etihad_rr_table) {
  if (length(bp_cat) != length(cause_name)) stop("bp_cat and cause_name must have the same length")
  idx <- match(paste(cause_name, bp_cat, sep = "_"), paste(etihad_rr_table$cause, etihad_rr_table$bp_cat, sep = "_"))
  if (any(is.na(idx))) stop("Some bp_cat-cause combinations were not found in the Ettehad effect table")
  effect_no_diab <- etihad_rr_table$effect_size_nodiabetes[idx]
  effect_diab    <- etihad_rr_table$effect_size_diabetes[idx]
  (1 - diabetes_weight) * effect_no_diab + diabetes_weight * effect_diab
}

# GBD RR of each SBP bin relative to <120 mmHg: RR10^((midpoint - 120)/10), 1 at or below 120.
get_gbd_relative_risks <- function(bp_cat, age, cause, dt_gbd_rr) {
  sbp_midpoint <- dplyr::case_when(
    bp_cat == "<120" ~ 110, bp_cat == "120-129" ~ 125, bp_cat == "130-139" ~ 135, bp_cat == "140-149" ~ 145,
    bp_cat == "150-159" ~ 155, bp_cat == "160-169" ~ 165, bp_cat == "170-179" ~ 175, bp_cat == "180+" ~ 185,
    TRUE ~ NA_real_)
  inc_10 <- (sbp_midpoint - 120) / 10
  tmp <- data.table(age = age, cause = cause)
  tmp <- dt_gbd_rr[tmp, on = c("age", "cause")]
  rr10 <- tmp$rr_per_10mmhg
  ifelse(inc_10 > 0, rr10^inc_10, 1)
}

# Five-year age groups (20-24 ... 85plus) to single years 20-95. Changes dt$age in place.
expand_to_single_year_ages <- function(dt) {
  dt[, age := as.numeric(substr(age, 1, 2))]
  dt <- dt[rep(seq_len(nrow(dt)), each = 5)]
  dt[, age2 := rep(1:5, nrow(dt) / 5)][, age := age + age2 - 1]
  over90 <- dt[age == 89]
  over90 <- over90[rep(seq_len(nrow(over90)), each = 6)]
  over90[, age2 := rep(1:6, nrow(over90) / 6)][, age := age + age2]
  rbindlist(list(dt, over90))[, age2 := NULL]
}

# SBP bin probabilities from the bin's normal SBP distribution (Mean, stdev). The model runs
# with rx = 0 and no coverage trend (covinc = 0); adds covinc and prob to DT in place.
get.bp.prob <- function(DT, rx, drugaroc = "baseline") {
  cov_var <- switch(drugaroc, "baseline" = "aroc2", "p75" = "p_change2", "p975" = "a_change2", "ideal" = "ideal",
                    stop("Invalid 'drugaroc' argument. Must be one of: baseline, p75, p975, ideal"))
  DT[, covinc := if (rx == 1) get(cov_var) else aroc2]
  DT[, covinc := 0]
  bp_breaks <- c(-Inf, 120, 130, 140, 150, 160, 170, 180, Inf)
  bp_labels <- c("<120", "120-129", "130-139", "140-149", "150-159", "160-169", "170-179", "180+")
  for (i in seq_along(bp_labels)) {
    lower <- bp_breaks[i]; upper <- bp_breaks[i + 1]
    DT[bp_cat == bp_labels[i], prob := pnorm(upper, Mean, stdev) - pnorm(lower, Mean, stdev)]
  }
  if (rx == 1) {
    DT[, shift := prob * covinc]
    DT[bp_cat %in% c("<120", "120-129", "130-139"), shift := 0]
    DT[, add130 := sum(shift * diabetes), by = .(age, sex, Year)]
    DT[, add140 := sum(shift * (1 - diabetes)), by = .(age, sex, Year)]
    DT[, prob := prob - shift]
    DT[bp_cat == "120-129", prob := prob + add130]
    DT[bp_cat == "130-139", prob := prob + add140]
  }
  DT[, .(age, sex, Year, bp_cat, prob, location)]
}

# Baseline incidence of each SBP bin: IR_bin = RR_bin * IR / alpha, alpha = sum(prob * RR_bin),
# with the same cause-specific GBD RR in the bins and in alpha.
calculate_baseline_incidence_gbd <- function(bp_prob, intervention_rates, Country, dt_gbd_rr) {
  cat("  - Calculating baseline incidence with GBD RRs\n")
  bp_prob <- expand_to_single_year_ages(bp_prob)
  causes <- c("ihd", "hhd", "istroke", "hstroke", "aod")   # aod: no GBD RR row; dropped by the merge below
  for (cause in causes) {
    col_name <- paste0("RRi_", toupper(cause))
    bp_prob[, (col_name) := get_gbd_relative_risks(bp_cat, age, cause, dt_gbd_rr)]
  }
  alphas <- bp_prob[, .(ihd = sum(prob * RRi_IHD), istroke = sum(prob * RRi_ISTROKE), hstroke = sum(prob * RRi_HSTROKE),
                        hhd = sum(prob * RRi_HHD), aod = sum(prob * RRi_AOD)), by = .(age, sex, location, Year)]
  alphas <- melt(alphas, id.vars = c("age", "sex", "location", "Year"), variable.name = "cause", value.name = "alpha")
  rris <- bp_prob[, .(age, sex, Year, location, bp_cat, prob, RRi_IHD, RRi_HHD, RRi_ISTROKE, RRi_HSTROKE, RRi_AOD)]
  setnames(rris, c("RRi_IHD", "RRi_HHD", "RRi_ISTROKE", "RRi_HSTROKE", "RRi_AOD"), c("ihd", "hhd", "istroke", "hstroke", "aod"))
  rris <- melt(rris, id.vars = c("age", "sex", "location", "bp_cat", "prob", "Year"), variable.name = "cause", value.name = "RRi")
  bp_prob_full <- merge(rris, alphas, by = c("age", "sex", "location", "cause", "Year"))
  setnames(bp_prob_full, "Year", "year")
  dt <- merge(intervention_rates[location == Country], bp_prob_full, by = c("age", "sex", "location", "cause", "year"))
  dt[, IR_bin := (RRi * IR) / alpha]
  dt
}

# Incremental effect of moving coverage from coverage_0 to coverage_t.
apply_coverage_adjustment <- function(effect_size, coverage_t, coverage_0 = 0) {
  if (all(coverage_0 == 0)) return(effect_size * coverage_t)
  (effect_size * (coverage_t - coverage_0)) / (1 - effect_size * coverage_0)
}

#...........................................................
# Intervention modules ----
#...........................................................
# Each returns the country's rates with IR, CF and the effect ratios eff_ir, eff_cf.

## Hypertension control: newly controlled people in eligible bins move to the achieved bin.
## ettehad$effects_baseline (sensitivity only; absent in the reference) holds the effect of the people
## controlled at baseline when their achieved bin differs from that of the newly controlled.
## keep_bins = TRUE (overlap pathway only) attaches the per-bin quantities as attribute "bins".
calculate_antihypertensive_impact <- function(intervention_rates, Country, DT.in, dt_gbd_rr, ettehad, p, baseline_ctrl,
                                              keep_bins = FALSE) {
  cat(" - Calculating antihypertensive impact using ETIHAD effect sizes\n")
  baseline_ctrl <- max(min(baseline_ctrl, 1), 0)
  bp_prob_base <- get.bp.prob(DT.in, rx = 0, drugaroc = "baseline")
  dt_baseline <- calculate_baseline_incidence_gbd(copy(bp_prob_base), intervention_rates, Country, dt_gbd_rr)

  # Ettehad effect of each (bin, cause), weighted by diabetes prevalence
  etihad_effects <- dt_baseline[, .(N = mean(pop)), by = .(location, year, age, sex, bp_cat, cause)]
  diabetes_prop <- expand_to_single_year_ages(DT.in)
  diabetes_prop <- diabetes_prop[, .(location, Year, age, sex, bp_cat, diabetes)]
  setnames(diabetes_prop, "Year", "year")
  etihad_effects <- merge(etihad_effects, diabetes_prop, all.x = TRUE)
  etihad_effects[, etihad_effect := calculate_etihad_cumulative_rr(bp_cat, cause, diabetes_weight = diabetes,
                                                                   etihad_rr_table = ettehad$effects)]
  sep_base <- !is.null(ettehad$effects_baseline)
  if (sep_base)
    etihad_effects[, etihad_effect_base := calculate_etihad_cumulative_rr(bp_cat, cause, diabetes_weight = diabetes,
                                                                          etihad_rr_table = ettehad$effects_baseline)]
  etihad_effects[, c("diabetes", "N") := NULL]
  dt_baseline <- merge(dt_baseline, etihad_effects, by = c("location", "year", "age", "sex", "bp_cat", "cause"), all.x = TRUE)

  # Coverage: baseline control plus the scaled-up increment (achievement x planned increment)
  incr_target <- p$achievement * max(p$target_control - baseline_ctrl, 0)
  dt_baseline[, coverage_increment := scaleup_fraction(year, p$start_year, p$target_year, p$shape, level = incr_target)]
  hypertensive_bins <- p$eligible_bins
  dt_baseline[, `:=`(coverage_0 = 0, coverage_t = 0)]
  dt_baseline[bp_cat %in% hypertensive_bins, `:=`(coverage_0 = baseline_ctrl, coverage_t = baseline_ctrl + coverage_increment)]
  dt_baseline[year > p$target_year & bp_cat %in% hypertensive_bins, coverage_t := baseline_ctrl + incr_target]
  dt_baseline[bp_cat %in% hypertensive_bins, coverage_t := pmin(pmax(coverage_t, baseline_ctrl), 1)]
  dt_baseline[!bp_cat %in% hypertensive_bins, `:=`(coverage_t = 0, coverage_0 = 0)]
  dt_baseline[, coverage_increment := NULL]

  # Incidence: bin incidence reduced by the incremental effect, re-aggregated with the untreated bin shares
  if (sep_base) {
    # newly controlled reach the scenario's achieved bin; people controlled at baseline keep theirs:
    # h = E_new (c_t - c_0) / (1 - E_base c_0) (equals the call below when the two tables are equal)
    dt_baseline[, effect_size_t := etihad_effect * (coverage_t - coverage_0) / (1 - etihad_effect_base * coverage_0)]
  } else {
    dt_baseline[, effect_size_t := apply_coverage_adjustment(etihad_effect, coverage_t, coverage_0 = coverage_0)]
  }
  dt_baseline[, IR_bin_new := IR_bin * (1 - effect_size_t)]
  dt_baseline[, IR_new := sum(IR_bin_new * prob), by = .(age, sex, location, cause, year)]
  if (baseline_ctrl >= p$target_control) dt_baseline[, IR_new := IR]
  dt_baseline[year < p$start_year, IR_new := IR]
  dt_baseline[, eff_ir := IR_new / IR]
  bins <- NULL
  if (keep_bins) {
    # Per-bin quantities for the overlap pathway (dev/sensitivity_families_implementation.md, section 4):
    # h = incremental effect, w_nc = newly controlled share of the bin's baseline incidence.
    if (!sep_base) dt_baseline[, etihad_effect_base := etihad_effect]
    bins <- unique(dt_baseline[, .(age, sex, location, cause, year, bp_cat, prob, IR_bin, h = effect_size_t,
                                   w_nc = pmax(coverage_t - coverage_0, 0) * (1 - etihad_effect) / (1 - etihad_effect_base * coverage_0))])
  }

  # Case fatality: reduction per unit of incremental control coverage (eligible bins, prob-weighted)
  cf_etihad <- data.table(cause = names(p$cf_reduction_per_control), cf_reduction_per_control = unname(p$cf_reduction_per_control))
  dt_baseline <- merge(dt_baseline, cf_etihad, by = "cause", all.x = TRUE)
  dt_baseline[, coverage_delta := pmax(coverage_t - coverage_0, 0)]
  coverage_aggregate <- calculate_aggregate_coverage(dt_baseline, hypertensive_bins = hypertensive_bins, bp_col = "bp_cat",
                                                     coverage_col = "coverage_delta", prob_col = "prob",
                                                     grouping_vars = c("age", "sex", "location", "cause", "year"),
                                                     hypertensive_only = TRUE)
  dt_baseline <- merge(dt_baseline, coverage_aggregate, by = c("age", "sex", "location", "cause", "year"), all.x = TRUE)
  dt_baseline[is.na(coverage_agg), coverage_agg := 0]
  dt_baseline[, CF_new := CF * (1 - cf_reduction_per_control * coverage_agg)]
  dt_baseline[, eff_cf := CF_new / CF]

  dt_final <- unique(dt_baseline[, .(age, sex, location, cause, year, IR = IR_new, CF = CF_new,
                                     BG.mx, BG.mx.all, PREVt0, DIS.mx.t0, Nx, ALL.mx, eff_ir, eff_cf)])
  setorder(dt_final, year, sex, location, cause, age)
  cat("  - ETIHAD effect sizes applied successfully\n")
  cat("  - Baseline control =", baseline_ctrl, "; target control =", p$target_control, "by", p$target_year, "\n")
  if (keep_bins) attr(dt_final, "bins") <- bins
  dt_final
}

## Sodium reduction: intake falls to the floor-limited target; SBP falls by the dose-response;
## each bin's incidence falls by (1 - RR10) * SBP fall / 10. No CF effect.
## keep_bins = TRUE (overlap pathway only) attaches the per-bin effect s as attribute "bins".
calculate_sodium_impact <- function(intervention_rates, Country, DT.in, dt_gbd_rr, ettehad, p, keep_bins = FALSE) {
  cat(" - Calculating sodium impact using ETIHAD effect sizes\n")
  bp_prob_base <- get.bp.prob(DT.in, rx = 0, drugaroc = "baseline")
  dt_baseline <- calculate_baseline_incidence_gbd(copy(bp_prob_base), intervention_rates, Country, dt_gbd_rr)

  salt_info <- unique(DT.in[, .(age, sex, salt, raisedBP, Year, aroc)])
  setnames(salt_info, "Year", "year")
  expand_age <- function(x) {
    if (x == "85plus") return(85:95)
    bounds <- as.numeric(unlist(strsplit(x, "-")))
    seq(bounds[1], bounds[2])
  }
  dt_expanded <- salt_info[, .(age_single = expand_age(age)), by = .(age, sex, salt, raisedBP, aroc, year)]
  dt_expanded <- dt_expanded[, .(age = age_single, sex, salt, raisedBP, aroc, year)]
  dt_baseline <- merge(dt_baseline, dt_expanded, by = c("age", "sex", "year"), all.x = TRUE)

  # Planned reduction (g/day), limited so that intake does not fall below the floor
  if (p$method == "percent") {
    dt_baseline[, salt_target := salt * p$reduction]
  } else if (p$method == "target") {
    dt_baseline[, salt_target := pmin(salt, p$reduction)]
  } else if (p$method == "app") {
    dt_baseline[, salt_target := pmax(0, salt - p$reduction)]
  }
  dt_baseline[, salt_target := ifelse(salt - salt_target < p$floor, salt - p$floor, salt_target)]
  dt_baseline[, salt_reduction := scaleup_fraction(year, p$start_year, p$target_year, p$shape, level = p$achievement * salt_target)]
  dt_baseline[is.na(salt_reduction) | salt_reduction < 0, salt_reduction := 0]

  # SBP fall (mmHg) and the bin's incidence effect
  dt_baseline[, sbp_reduction := ((p$sbp_per_g_hypertensive * raisedBP) + ((1 - raisedBP) * p$sbp_per_g_normotensive)) * salt_reduction]
  dt_baseline <- merge(dt_baseline, ettehad$rr_bins, by = c("bp_cat", "cause"), all.x = TRUE)
  dt_baseline[, etihad_effect := (1 - rr_per_10mmhg)]
  dt_baseline[, etihad_effect_sodium := etihad_effect * (1 / p$rr_step_mmhg) * sbp_reduction]
  bins <- if (keep_bins) unique(dt_baseline[, .(age, sex, location, cause, year, bp_cat, s = etihad_effect_sodium)]) else NULL
  dt_baseline[, IR_bin_new := IR_bin * (1 - etihad_effect_sodium)]
  dt_baseline[, IR_new := sum(IR_bin_new * prob), by = .(age, sex, location, cause, year)]
  dt_baseline[year < p$start_year, IR_new := IR]
  dt_baseline[, eff_ir := IR_new / IR]
  dt_baseline[, CF_new := CF]
  dt_baseline[, eff_cf := CF_new / CF]

  dt_final <- unique(dt_baseline[, .(age, sex, location, cause, year, IR = IR_new, CF = CF_new,
                                     BG.mx, BG.mx.all, PREVt0, DIS.mx.t0, Nx, ALL.mx, eff_ir, eff_cf)])
  setorder(dt_final, year, sex, location, cause, age)
  cat("  - ETIHAD effect sizes applied successfully to sodium intervention\n")
  cat("  - Sodium reduction scales linearly from 0 (", p$start_year, ") to full reduction (", p$target_year, ")\n")
  cat("  - Using", p$method, "method with salteff =", p$reduction, "\n")
  if (keep_bins) attr(dt_final, "bins") <- bins
  dt_final
}

## Overlap pathway (sensitivity only): newly controlled share of sodium's risk-weighted incidence
## reduction in each stratum, phi = sum(q w s) / sum(q (1 - h) s), q = prob * IR_bin; 0 when the
## denominator is 0. Derivation: dev/sensitivity_families_implementation.md, section 4.
overlap_share_newly_controlled <- function(bins_bp, bins_salt) {
  keys <- c("age", "sex", "location", "cause", "year", "bp_cat")
  if (is.null(bins_bp) || is.null(bins_salt) || anyDuplicated(bins_bp, by = keys) || anyDuplicated(bins_salt, by = keys))
    stop("overlap pathway: per-bin inputs missing or not unique", call. = FALSE)
  x <- merge(bins_bp, bins_salt, by = keys)
  if (nrow(x) != nrow(bins_bp) || nrow(x) != nrow(bins_salt)) stop("overlap pathway: per-bin keys differ between modules", call. = FALSE)
  if (anyNA(x$prob) || anyNA(x$IR_bin) || anyNA(x$h) || anyNA(x$w_nc) || anyNA(x$s)) stop("overlap pathway: NA in per-bin inputs", call. = FALSE)
  out <- x[, .(num = sum(prob * IR_bin * w_nc * s), den = sum(prob * IR_bin * (1 - h) * s)), by = .(age, sex, location, cause, year)]
  out[, phi_nc := ifelse(den > 0, pmin(pmax(num / den, 0), 1), 0)]
  out[, .(age, sex, location, cause, year, phi_nc)]
}

## TFA: from start_year intake falls to the target; IHD case fatality falls by
## delta*(RR-1) / (TFA*(RR-1) + 1). (eff_cf tracks the factor on every cause row, as before.)
calculate_tfa_impact <- function(dt_tfa_scenarios, intervention_rates, Country, p) {
  cat("  - Calculating TFA impact\n")
  dt <- intervention_rates[location == Country]
  dt <- merge(dt, dt_tfa_scenarios[location == Country], by = c("location", "year"), all.x = TRUE)
  dt[, delta := 0]
  dt[year >= p$start_year, delta := p$achievement * pmax(tfa_current - p$target, 0)]
  dt[, rr_per_1percent := 1]
  r <- p$rr_by_age
  for (k in seq_along(r$rr)) dt[age >= r$age_min[k] & age <= r$age_max[k], rr_per_1percent := r$rr[k]]
  dt[, effect_size := (delta * (rr_per_1percent - 1)) / ((tfa_current * (rr_per_1percent - 1)) + 1)]
  dt[is.na(effect_size) | effect_size < 0, effect_size := 0]
  dt[effect_size > 1, effect_size := 1]
  dt[cause == p$cause, CF := CF * (1 - effect_size)]
  dt[, eff_cf := eff_cf * (1 - effect_size)]
  dt[, c("tfa_current", "tfa_target", "delta", "effect_size", "rr_per_1percent") := NULL]
  setorder(dt, year, sex, location, cause, age)
  dt
}

## Statins: linear coverage increment above baseline coverage, applied from age_min to IHD and
## ischaemic stroke. IR effect = AF * (1-RR) * dU * adh_primary / (1 - (1-RR) * U0 * adh_primary);
## CF effect = [psi_athero] * (1-RR) * dU * adh_secondary / (1 - (1-RR) * U0 * adh_secondary).
calculate_statins_impact <- function(dt_statin_scenarios, intervention_rates, Country, dt_af_statins, p, baseline_statin_coverage) {
  cat("  - Calculating statins impact\n")
  rr_ir_ihd <- p$rr$ir_ihd; rr_ir_istroke <- p$rr$ir_istroke; rr_cf_ihd <- p$rr$cf_ihd; rr_cf_istroke <- p$rr$cf_istroke
  adherence_ir <- p$adherence_primary; adherence_cf <- p$adherence_secondary
  prop_athero_stroke <- p$prop_athero_stroke

  dt <- intervention_rates[location == Country]
  dt <- merge(dt, dt_statin_scenarios[location == Country], by = c("location", "year"), all.x = TRUE)

  baseline_cov <- baseline_statin_coverage
  if (is.na(baseline_cov)) baseline_cov <- 0
  baseline_cov <- max(min(baseline_cov, 1), 0)
  incr_target <- p$achievement * max(p$target_coverage - baseline_cov, 0)
  dt[, statins_uptake_delta := scaleup_fraction(year, p$start_year, p$target_year, p$shape, level = incr_target)]
  dt[, statins_current := baseline_cov]
  dt[year < p$start_year, statins_uptake_delta := 0]
  dt[is.na(statins_uptake_delta) | statins_uptake_delta < 0, statins_uptake_delta := 0]
  dt[statins_uptake_delta > 1, statins_uptake_delta := 1]

  dt <- merge(dt, dt_af_statins, by = c("location", "cause"), all.x = TRUE)
  dt[is.na(af_statins) & cause == "ihd", af_statins := p$af_default$ihd]
  dt[is.na(af_statins) & cause == "istroke", af_statins := p$af_default$istroke]
  dt[, eff_ir_0 := eff_ir]
  dt[, eff_cf_0 := eff_cf]

  dt[, `:=`(
    effect_size_cf = fcase(
      cause == "ihd",
      (1 - rr_cf_ihd) * statins_uptake_delta * adherence_cf / (1 - (1 - rr_cf_ihd) * (statins_current * adherence_cf)),
      cause == "istroke",
      prop_athero_stroke * (1 - rr_cf_istroke) * statins_uptake_delta * adherence_cf /
        (1 - (1 - rr_cf_istroke) * (statins_current * adherence_cf)),
      default = NA_real_),
    effect_size_ir = fcase(
      cause == "ihd",
      af_statins * (1 - rr_ir_ihd) * (statins_uptake_delta * adherence_ir) / (1 - (1 - rr_ir_ihd) * (statins_current * adherence_ir)),
      cause == "istroke",
      af_statins * (1 - rr_ir_istroke) * statins_uptake_delta * adherence_ir / (1 - (1 - rr_ir_istroke) * (statins_current * adherence_ir)),
      default = NA_real_))]
  if (incr_target == 0 || baseline_cov >= p$target_coverage) dt[, `:=`(effect_size_ir = 0, effect_size_cf = 0)]

  dt[age >= p$age_min & cause %in% c("ihd", "istroke"), `:=`(CF = CF * (1 - effect_size_cf), IR = IR * (1 - effect_size_ir))]
  dt[!is.na(effect_size_ir), eff_ir := eff_ir_0 * (1 - effect_size_ir)]
  dt[!is.na(effect_size_cf), eff_cf := eff_cf_0 * (1 - effect_size_cf)]
  dt[, c("statins_uptake", "statins_target", "statins_uptake_lag", "statins_uptake_delta_lag",
         "eff_ir_0", "eff_cf_0", "effect_size_ir", "effect_size_cf", "af_statins") := NULL]
  setorder(dt, year, sex, location, cause, age)
  if (dt[, any(is.na(CF))] || dt[, any(is.na(IR))]) stop("Computation produced NA values in CF or IR.", call. = FALSE)
  cat("    Baseline statin coverage:", round(baseline_cov, 3), "\n")
  cat("    Target coverage:", round(p$target_coverage, 3), "by", p$target_year, "\n")
  dt[]
}

#...........................................................
# Projection of one country ----
#...........................................................

# Guard 1 (input): stage-6 rates at or above one are capped, negative rates set to zero.
apply_input_rate_guard <- function(rates, guards) {
  rates[CF >= 1, CF := guards$input_cap]
  rates[IR >= 1, IR := guards$input_cap]
  rates[CF < 0, CF := 0]
  rates[IR < 0, IR := 0]
  rates
}

# One country's inputs, each a copy (subsets), so no country or scenario can change another's.
country_context <- function(Country, rates, bp_data, inc, inputs, ettehad, params) {
  first_year <- params$model$first_year
  di <- bp_data[location == Country]
  list(
    rates       = apply_input_rate_guard(rates[location == Country & year >= first_year], params$guards),
    data_in     = di,
    inc         = inc[iso3 %in% unique(di$iso3)],
    hbp_control = inputs$hbp_control[location == Country],
    statins     = inputs$statins[location == Country],
    tfa         = inputs$tfa[location == Country],
    af_statins  = inputs$af_statins[location == Country],
    gbd_rr      = inputs$gbd_rr,
    ettehad     = ettehad)
}

# Well/sick/dead projection of one country under one intervention combination (formerly project.all).
project_country <- function(Country, interventions, ctx, params) {
  cat("\n========================================\n")
  cat("STARTING PROJECTION FOR:", Country, "\n")
  cat("Interventions:", paste(interventions, collapse = ", "), "\n")
  cat("========================================\n\n")
  valid_interventions <- c("antihypertensive", "sodium", "tfa", "statins")
  if (!all(interventions %in% valid_interventions))
    stop("Invalid intervention(s). Must be one or more of: ", paste(valid_interventions, collapse = ", "))
  first_year <- params$model$first_year
  n_years    <- params$model$last_year - first_year + 1L

  base_rates <- ctx$rates[location == Country & year >= first_year]

  # BP distribution input, replicated for every projected year
  DT <- unique(ctx$data_in[location == Country][, Year := as.numeric(first_year)][, -c("Lower95", "Upper95")])
  if (nrow(DT) != params$model$bp_data_rows_per_year)
    stop("BP input for ", Country, " has ", nrow(DT), " rows per year, expected ", params$model$bp_data_rows_per_year, call. = FALSE)
  DT.in <- as.data.table(dplyr::left_join(
    DT[rep(seq(1, nrow(DT)), n_years)][, Year := first_year + floor((.I - 1) / params$model$bp_data_rows_per_year)],
    dplyr::select(ctx$inc, -location),
    by = c("iso3", "Year")))

  # Baseline hypertension control
  baseline_ctrl_loc <- ctx$hbp_control[year == params$hypertension$baseline_year & location == Country,
                                       mean(baseline_ctrl, na.rm = TRUE)]
  baseline_ctrl_loc <- max(min(baseline_ctrl_loc, 1), 0)

  # No coverage trend in the BP input
  DT.in[, c("aroc", "aroc2", "p_change", "p_change2", "a_change", "a_change2", "ideal", "drugaroc") := 0]
  DT.in.sodium <- copy(DT.in)

  # Baseline statin coverage
  baseline_statin_cov <- ctx$statins[location == Country & year == params$statins$baseline_year,
                                     mean(statins_current, na.rm = TRUE)]
  baseline_statin_cov <- max(min(baseline_statin_cov, 1), 0)

  intervention_rates <- copy(base_rates)
  intervention_rates[, `:=`(eff_ir = 1, eff_cf = 1, intervention = "baseline")]
  intervention_rates_bau <- copy(intervention_rates)
  applied_interventions <- character()
  intervention_label <- "baseline"
  intervention_effects <- list()
  # Overlap pathway (sensitivity only): needs both modules' per-bin quantities.
  overlap <- identical(params$bp_evidence$joint_pathway, "overlap") && all(c("antihypertensive", "sodium") %in% interventions)

  ## Hypertension control
  if ("antihypertensive" %in% interventions) {
    cat("\n=== Applying Antihypertensive Therapy ===\n")
    intervention_rates_drug <- calculate_antihypertensive_impact(
      intervention_rates_bau, Country, copy(DT.in), ctx$gbd_rr, ctx$ettehad, params$hypertension, baseline_ctrl = baseline_ctrl_loc,
      keep_bins = overlap)
    if (overlap) bins_bp <- attr(intervention_rates_drug, "bins")
    intervention_effects[["antihypertensive"]] <-
      intervention_rates_drug[, .(age, sex, location, cause, year, eff_ir_bp = eff_ir, eff_cf_bp = eff_cf)]
    applied_interventions <- c(applied_interventions, "BP")
  }

  ## Sodium reduction
  if ("sodium" %in% interventions) {
    cat("\n=== Applying Sodium Intervention ===\n")
    intervention_rates_sodium <- calculate_sodium_impact(
      intervention_rates_bau, Country, DT.in.sodium, ctx$gbd_rr, ctx$ettehad, params$sodium, keep_bins = overlap)
    if (overlap) bins_salt <- attr(intervention_rates_sodium, "bins")
    intervention_effects[["sodium"]] <-
      intervention_rates_sodium[, .(age, sex, location, cause, year, eff_ir_salt = eff_ir, eff_cf_salt = eff_cf)]
    applied_interventions <- c(applied_interventions, "Salt")
  }

  ## Joint BP pathway: multiplicative combination of the hypertension and sodium ratios (reference);
  ## "overlap" (sensitivity only) adds back theta * phi of sodium's joint incidence reduction:
  ## eff_ir = eff_bp * eff_salt + theta * phi * eff_bp * (1 - eff_salt), exactly the product when theta = 0.
  if (length(intervention_effects) > 0) {
    cat("\n=== Combining BP-related intervention effects ===\n")
    if (!params$bp_evidence$joint_pathway %in% c("multiplicative", "overlap"))
      stop("joint_pathway '", params$bp_evidence$joint_pathway, "' is not implemented", call. = FALSE)
    intervention_rates <- copy(intervention_rates_bau)
    for (int_name in names(intervention_effects)) {
      intervention_rates <- merge(intervention_rates, intervention_effects[[int_name]],
                                  by = c("age", "sex", "location", "cause", "year"), all.x = TRUE)
    }
    if ("antihypertensive" %in% interventions && "sodium" %in% interventions) {
      intervention_rates[, `:=`(eff_ir = eff_ir_bp * eff_ir_salt, eff_cf = eff_cf_bp * eff_cf_salt)]
      if (overlap) {
        theta <- params$bp_evidence$overlap_attenuation
        phi <- overlap_share_newly_controlled(bins_bp, bins_salt)
        intervention_rates[phi, phi_nc := i.phi_nc, on = .(age, sex, location, cause, year)]
        intervention_rates[is.na(phi_nc), phi_nc := 0]
        intervention_rates[, eff_ir := eff_ir + theta * phi_nc * eff_ir_bp * (1 - eff_ir_salt)]
        intervention_rates[, phi_nc := NULL]
        cat("  Overlap pathway: attenuation", theta, "of sodium's reduction among the newly controlled\n")
      }
    } else if ("antihypertensive" %in% interventions) {
      intervention_rates[, `:=`(eff_ir = eff_ir_bp, eff_cf = eff_cf_bp)]
    } else if ("sodium" %in% interventions) {
      intervention_rates[, `:=`(eff_ir = eff_ir_salt, eff_cf = eff_cf_salt)]
    }
    intervention_rates[is.na(eff_cf), eff_cf := 1]
    intervention_rates[is.na(eff_ir), eff_ir := 1]
    intervention_rates[, `:=`(CF = CF * eff_cf, IR = IR * eff_ir)]
    effect_cols <- grep("^eff_(ir|cf)_(bp|salt)$", names(intervention_rates), value = TRUE)
    intervention_rates[, (effect_cols) := NULL]
    cat("  Combined effects applied to CF and IR\n")
  }

  ## TFA
  if ("tfa" %in% interventions) {
    cat("\n=== Applying TFA Intervention ===\n")
    intervention_rates <- calculate_tfa_impact(ctx$tfa, intervention_rates, Country, params$tfa)
    applied_interventions <- c(applied_interventions, "TFA")
  }

  ## Statins
  if ("statins" %in% interventions) {
    cat("\n=== Applying Statins Intervention ===\n")
    intervention_rates <- calculate_statins_impact(ctx$statins, intervention_rates, Country, ctx$af_statins,
                                                   params$statins, baseline_statin_coverage = baseline_statin_cov)
    applied_interventions <- c(applied_interventions, "Statins")
  }

  if (length(applied_interventions) > 0) intervention_label <- paste(applied_interventions, collapse = " + ")
  intervention_rates[, intervention := intervention_label]

  ## Initial states: the seed year and every age-20 row
  cat("\n=== Setting Initial Population States ===\n")
  intervention_rates[year == first_year | age == params$model$entry_age, `:=`(
    sick = Nx * PREVt0, dead = Nx * DIS.mx.t0, well = Nx * (1 - (PREVt0 + BG.mx)), pop = Nx,
    all.mx = Nx * DIS.mx.t0 + Nx * BG.mx)]

  ## Guard 2 (after all interventions)
  cap <- params$guards$post_intervention_cap
  intervention_rates[CF > cap, CF := cap]
  intervention_rates[IR > cap, IR := cap]
  setorder(intervention_rates, sex, location, cause, age)

  ## Annual state transitions (age a in year t-1 -> age a+1 in year t; the open-age row is not carried)
  cat("\n=== Running State Transition Model ===\n")
  cat("Projecting from", first_year, "to", params$model$last_year, "...\n")
  open_age <- params$model$open_age; entry_age <- params$model$entry_age
  for (i in seq_len(params$model$last_year - first_year)) {
    if (i %% 10 == 0) cat("  Year", first_year + i, "\n")
    b2 <- intervention_rates[year <= first_year + i & year >= first_year + i - 1]
    b2[, age2 := age + 1]
    b2[, newcases2 := shift(well) * IR, by = .(sex, location, cause, age, intervention)]
    b2[, sick2 := shift(sick) * (1 - (CF + BG.mx + covid.mx)) + shift(well) * IR, by = .(sex, location, cause, age, intervention)]
    b2[sick2 < 0, sick2 := 0]
    b2[, dead2 := shift(sick) * CF, by = .(sex, location, cause, age, intervention)]
    b2[dead2 < 0, dead2 := 0]
    b2[, pop2 := shift(pop) - shift(all.mx), by = .(sex, location, cause, age, intervention)]
    b2[pop2 < 0, pop2 := 0]
    b2[, all.mx2 := sum(dead2), by = .(sex, location, year, age, intervention)]
    b2[, all.mx2 := all.mx2 + (pop2 * BG.mx.all) + (pop2 * covid.mx)]
    b2[all.mx2 < 0, all.mx2 := 0]
    b2[, well2 := pop2 - all.mx2 - sick2]
    b2[well2 < 0, well2 := 0]
    b2 <- b2[year == first_year + i & age2 < open_age + 1,
             .(age2, newcases2, sick2, dead2, well2, pop2, all.mx2, sex, location, cause, intervention)]
    setnames(b2, "age2", "age")
    intervention_rates[year == first_year + i & age > entry_age, `:=`(
      newcases = b2$newcases2, sick = b2$sick2, dead = b2$dead2, well = b2$well2, pop = b2$pop2, all.mx = b2$all.mx2)]
  }
  cat("\n=== Projection Complete ===\n")
  cat("Final intervention label:", intervention_label, "\n\n")
  intervention_rates[, .(age, cause, sex, year, well, sick, newcases, dead, pop, all.mx, intervention, location, eff_ir, eff_cf)]
}

# Every scenario of one country, stacked with a scenario column (formerly run_multiple_scenarios).
run_country_scenarios <- function(Country, scenarios, ctx, params) {
  results <- list()
  for (scenario_name in names(scenarios)) {
    cat("\n##########################################\n")
    cat("RUNNING SCENARIO:", scenario_name, "\n")
    cat("##########################################\n")
    results[[scenario_name]] <- project_country(Country, scenarios[[scenario_name]], ctx, params)
  }
  rbindlist(results, idcol = "scenario")
}

#...........................................................
# Execution ----
#...........................................................

# md5 of an R object (plain lists and vectors), for configuration fingerprints.
model_fingerprint <- function(x) {
  tf <- tempfile(); on.exit(unlink(tf))
  writeBin(serialize(x, NULL, xdr = TRUE, version = 3L), tf)
  unname(tools::md5sum(tf))
}

# One country: projection, log and output file. Warnings are logged and the calculation goes
# on; an error or a failed save is recorded. Returns a one-row status (never the results).
run_country_job <- function(job, params, scenarios, out_dir) {
  country <- job$country
  t0 <- Sys.time()
  log_file <- file.path(out_dir, paste0("log_", country, ".txt"))
  out_file <- file.path(out_dir, paste0("model_output_part_", country, ".rds"))
  st <- data.table(country = country, status = "failed", rows = NA_integer_, scenarios_ok = FALSE,
                   nonfinite_rows = NA_integer_, n_warnings = 0L, warnings = "", error = "", file = basename(out_file),
                   md5 = NA_character_, seconds = NA_real_)
  n_sink <- sink.number()
  sink(log_file)
  on.exit(while (sink.number() > n_sink) sink(), add = TRUE)
  cat("\n==============================\n")
  cat("Running location:", country, "\n")
  cat("Time:", as.character(t0), "\n")
  cat("==============================\n")
  warns <- character(0)
  res <- tryCatch(
    withCallingHandlers(run_country_scenarios(country, scenarios, job$ctx, params),
                        warning = function(w) {
                          warns <<- c(warns, conditionMessage(w))
                          cat("WARNING in", country, ":", conditionMessage(w), "\n")
                          invokeRestart("muffleWarning")
                        }),
    error = function(e) structure(list(message = conditionMessage(e)), class = "stage7_error"))
  st[, `:=`(n_warnings = length(warns), warnings = paste(unique(warns), collapse = " | "))]
  if (inherits(res, "stage7_error")) {
    cat("Not OK Error in", country, ":", res$message, "\n")
    st[, error := res$message]
  } else {
    n_scen <- res[, .N, by = scenario]
    st[, `:=`(rows = nrow(res), scenarios_ok = setequal(n_scen$scenario, names(scenarios)) && uniqueN(n_scen$N) == 1L,
              nonfinite_rows = sum(!(is.finite(res$well) & is.finite(res$sick) & is.finite(res$dead) &
                                       is.finite(res$pop) & is.finite(res$all.mx))))]
    saved <- tryCatch({ saveRDS(res, file = out_file); TRUE }, error = function(e) conditionMessage(e))
    if (isTRUE(saved) && file.exists(out_file) && file.mtime(out_file) >= t0 - 1) {
      st[, `:=`(status = if (st$scenarios_ok) "ok" else "incomplete_scenarios", md5 = unname(tools::md5sum(out_file)))]
      cat("Successfully saved output to:", out_file, "\n")
    } else {
      st[, error := paste("output not saved:", if (isTRUE(saved)) "file missing or not rewritten" else saved)]
      cat("Not OK output not saved for", country, ":", st$error, "\n")
    }
  }
  st[, seconds := as.numeric(difftime(Sys.time(), t0, units = "secs"))]
  if (length(warns)) cat(length(warns), "warning(s) logged for", country, "\n")
  st
}

# Runs every country under every scenario and writes one output file and log per country to
# out_dir. workers = 1 runs in this session; otherwise a PSOCK cluster of `workers` processes,
# each sourcing the engine file of inputs$provenance (md5-checked) with one data.table thread.
# Returns the run record; status "complete" only if every country ran every scenario and saved.
run_model <- function(params, scenarios, countries, inputs, rates, bp, out_dir, workers = 1L, worker_log = NULL) {
  t0 <- Sys.time()
  if (!is.list(scenarios) || !length(scenarios) || is.null(names(scenarios)) || anyDuplicated(names(scenarios)) ||
      any(!nzchar(names(scenarios))) ||
      !all(vapply(scenarios, function(s) is.character(s) && all(s %in% c("antihypertensive", "sodium", "tfa", "statins")), logical(1))))
    stop("run_model: scenarios must be a named list of intervention vectors", call. = FALSE)
  for (s in c("hypertension", "sodium", "statins"))
    if (!isTRUE(params[[s]]$shape %in% scaleup_shapes)) stop("run_model: ", s, " shape '", params[[s]]$shape, "' is not implemented", call. = FALSE)
  jp <- params$bp_evidence$joint_pathway
  if (!(identical(jp, "multiplicative") && is.null(params$bp_evidence$overlap_attenuation)) &&
      !(identical(jp, "overlap") && is.numeric(params$bp_evidence$overlap_attenuation) && length(params$bp_evidence$overlap_attenuation) == 1L &&
        isTRUE(params$bp_evidence$overlap_attenuation >= 0 && params$bp_evidence$overlap_attenuation <= 1)))
    stop("run_model: joint_pathway '", jp, "' with these settings is not implemented", call. = FALSE)
  countries <- as.character(countries)
  if (!length(countries) || anyDuplicated(countries)) stop("run_model: countries must be unique location names", call. = FALSE)
  miss <- setdiff(countries, intersect(unique(rates$location), unique(bp$data_in$location)))
  if (length(miss)) stop("run_model: no rates or BP input for ", paste(miss, collapse = ", "), call. = FALSE)
  workers <- as.integer(workers)
  if (length(workers) != 1L || is.na(workers) || workers < 1L) stop("run_model: workers must be a positive integer", call. = FALSE)
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

  # Ettehad mappings for these achieved-SBP targets; the reference targets must reproduce the stored table.
  # achieved_sbp_baseline (sensitivity only): the achieved bin of people controlled at baseline, when it
  # differs from that of the newly controlled; a second table is then built for them.
  h <- params$hypertension; e <- params$bp_evidence
  ettehad <- build_ettehad_effects(inputs$ettehad_rr10, h$achieved_sbp, h$eligible_bins, params$model$bp_bins,
                                   e$ettehad_bin_map, e$ettehad_cause_map)
  base_targets <- if (is.null(h$achieved_sbp_baseline)) h$achieved_sbp else h$achieved_sbp_baseline
  sep_base <- !identical(base_targets[c("nodiabetes", "diabetes")], h$achieved_sbp[c("nodiabetes", "diabetes")])
  if (sep_base)
    ettehad$effects_baseline <- build_ettehad_effects(inputs$ettehad_rr10, base_targets, h$eligible_bins, params$model$bp_bins,
                                                      e$ettehad_bin_map, e$ettehad_cause_map)$effects
  ref_targets <- identical(base_targets[c("nodiabetes", "diabetes")], c(nodiabetes = "130-139", diabetes = "120-129")) &&
    identical(h$eligible_bins, c("140-149", "150-159", "160-169", "170-179", "180+"))
  ett_diff <- if (ref_targets) compare_ettehad_effects(if (sep_base) ettehad$effects_baseline else ettehad$effects,
                                                       inputs$ettehad_effects_ref) else NA_real_
  if (ref_targets && !(ett_diff <= e$ettehad_reference_tol))
    stop("run_model: rebuilt Ettehad effects differ from the stored reference table by ", ett_diff, call. = FALSE)

  bp_data <- prepare_bp_inputs(bp$data_in, inputs$sodium, params$sodium$baseline_year)
  inc <- as.data.table(bp$inc)
  jobs <- lapply(countries, function(cn) list(country = cn, ctx = country_context(cn, rates, bp_data, inc, inputs, ettehad, params)))
  rm(bp_data)
  cat(sprintf("Stage 7 engine: %d countries x %d scenarios (%s), %d worker(s), output %s\n", length(countries),
              length(scenarios), params$meta$config, workers, out_dir))

  cluster_error <- NA_character_
  if (workers == 1L) {
    st <- rbindlist(lapply(jobs, run_country_job, params = params, scenarios = scenarios, out_dir = out_dir))
  } else {
    engine_file <- inputs$provenance$paths$engine
    engine_md5  <- inputs$provenance$files[input == "engine", md5]
    if (is.null(engine_file) || !length(engine_md5) || !file.exists(engine_file))
      stop("run_model: parallel runs need the engine file in inputs$provenance (model_input_paths)", call. = FALSE)
    if (!identical(unname(tools::md5sum(engine_file)), engine_md5))
      stop("run_model: the engine file changed after load_model_inputs()", call. = FALSE)
    cl <- parallel::makeCluster(min(workers, length(jobs)), outfile = if (is.null(worker_log)) nullfile() else worker_log)
    on.exit(try(parallel::stopCluster(cl), silent = TRUE), add = TRUE)
    init <- function(engine_file, engine_md5) {
      suppressPackageStartupMessages({ library(data.table); library(dplyr) })
      data.table::setDTthreads(1L)
      if (!identical(unname(tools::md5sum(engine_file)), engine_md5)) stop("engine file changed since the run started")
      source(engine_file, local = globalenv())
      TRUE
    }
    work <- function(job, params, scenarios, out_dir) run_country_job(job, params, scenarios, out_dir)
    environment(init) <- environment(work) <- globalenv()   # send the functions alone, not this frame
    st <- tryCatch({
      parallel::clusterCall(cl, init, engine_file, engine_md5)
      rbindlist(parallel::parLapplyLB(cl, jobs, work, params = params, scenarios = scenarios, out_dir = out_dir,
                                      chunk.size = 1L))
    }, error = function(err) { cluster_error <<- conditionMessage(err); NULL })
    if (is.null(st)) {
      # A worker died: countries saved before the failure keep their files, the rest failed.
      f <- file.path(out_dir, paste0("model_output_part_", countries, ".rds"))
      saved <- file.exists(f) & file.mtime(f) >= t0
      st <- data.table(country = countries, status = ifelse(saved, "saved_unverified", "failed"), rows = NA_integer_,
                       scenarios_ok = NA, nonfinite_rows = NA_integer_, n_warnings = NA_integer_, warnings = "",
                       error = paste("cluster error:", cluster_error), file = basename(f),
                       md5 = ifelse(saved, unname(tools::md5sum(f)), NA_character_), seconds = NA_real_)
    }
  }
  missing <- setdiff(countries, st$country)
  if (length(missing)) st <- rbind(st, data.table(country = missing, status = "failed", error = "no status returned"), fill = TRUE)
  complete <- nrow(st) == length(countries) && all(st$status == "ok")
  minutes <- as.numeric(difftime(Sys.time(), t0, units = "mins"))
  cat(sprintf("Stage 7 engine: %d of %d countries complete in %.1f min%s\n", sum(st$status == "ok"), length(countries), minutes,
              if (sum(st$n_warnings, na.rm = TRUE)) sprintf("; %d warning(s) logged", sum(st$n_warnings, na.rm = TRUE)) else ""))
  if (!complete) warning("Stage 7 run incomplete: ", paste(st[status != "ok", paste0(country, " (", status, ")")], collapse = ", "),
                         call. = FALSE)
  list(status = if (complete) "complete" else "incomplete",
       started = format(t0, "%Y-%m-%d %H:%M:%S %Z"), completed = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
       minutes = minutes, workers = workers, out_dir = out_dir, expected_countries = countries,
       scenarios = scenarios, params = params, params_config = params$meta$config,
       params_fingerprint = model_fingerprint(params), scenarios_fingerprint = model_fingerprint(scenarios),
       ettehad = c(list(achieved_sbp = h$achieved_sbp, eligible_bins = h$eligible_bins,
                        max_abs_diff_vs_reference_table = ett_diff),
                   if (sep_base) list(achieved_sbp_baseline = base_targets)),
       inputs = inputs$provenance$files, countries = st[order(country)], cluster_error = cluster_error)
}

#...........................................................
# Diagnostics (not called by the runs) ----
#...........................................................

# Basic checks on stacked results (negative or NA states, population consistency, effect bounds).
validate_intervention_results <- function(results_dt) {
  issues <- list()
  for (col in c("well", "sick", "dead", "pop", "newcases"))
    if (results_dt[, any(get(col) < 0, na.rm = TRUE)])
      issues[[paste0("negative_", col)]] <- results_dt[get(col) < 0, .(scenario, year, age, sex, cause, value = get(col))]
  for (col in c("eff_ir", "eff_cf", "dead", "newcases"))
    if (results_dt[, any(is.na(get(col)))]) issues[[paste0("na_", col)]] <- results_dt[is.na(get(col)), .(scenario, year, age, sex, cause)]
  pop_check <- results_dt[, .(total_population = sum(well + sick, na.rm = TRUE), recorded_pop = sum(pop, na.rm = TRUE)), by = .(scenario, year)]
  pop_check[, diff := abs(total_population - recorded_pop)]
  if (pop_check[, any(diff > 0.01 * recorded_pop)]) issues[["population_mismatch"]] <- pop_check[diff > 0.01 * recorded_pop]
  if (results_dt[, any(eff_ir < 0 | eff_ir > 2, na.rm = TRUE)])
    issues[["eff_ir_out_of_bounds"]] <- results_dt[eff_ir < 0 | eff_ir > 2, .(scenario, year, age, cause, eff_ir)]
  if (results_dt[, any(eff_cf < 0 | eff_cf > 2, na.rm = TRUE)])
    issues[["eff_cf_out_of_bounds"]] <- results_dt[eff_cf < 0 | eff_cf > 2, .(scenario, year, age, cause, eff_cf)]
  list(passed = length(issues) == 0, n_issues = length(issues), issues = issues)
}
