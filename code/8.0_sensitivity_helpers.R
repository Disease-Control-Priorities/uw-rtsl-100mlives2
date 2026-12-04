#===============================================================================
# code/8.0_sensitivity_helpers.R  --  Stage 8: shared execution of the deterministic
#                                     mortality-trend sensitivity analyses (DSA)
#                                     and of the intervention sensitivity families
#                                     (second part of this file, code/8.4-8.9)
#-------------------------------------------------------------------------------
# Sourced by code/8. run_sensitivity.R and by each code/8.<n>_sensitivity_*.R file, after
# the setup section of code/0. master.R (paths, libraries, cal_config, trend_config,
# trend_cf_share(), check_trend_settings()). Defines:
#   dsa_spec()   one analysis: its five trend switches, a synchronised copy of trend_config
#                (method, cf_share) validated with the master's check_trend_settings(), labels
#   dsa_run()    runs one analysis in a fresh R process and checks the result
#   dsa_check()  re-checks a finished analysis folder against its manifest (no rerun)
#
# Each analysis runs in a child R process (this file run by Rscript with --dsa-child <spec>),
# so the parent session (e.g. the master) keeps its globals, switches, working directory
# and options. The child:
#   1. attaches the parent's packages in the parent's search order and sets the master's
#      globals from the spec, with the analysis's own switches and trend_config and
#      wd_outp = the analysis folder;
#   2. sources the unchanged code/6. build_baseline.R, which reads the stage-5 calibration
#      (read only) and builds a fresh prospective baseline with these switches (trends
#      applied once, to the calibrated terminal-year rates; existing probability guards and
#      checks), and checks that the baseline used exactly these switches and trend files;
#   3. sources the stage-7 runner, i.e. the common engine (code/7.0_model_engine.R) with the
#      reference parameters (code/7.1_model_params.R), as production does. It writes only
#      <analysis>/out_model/model_output_part_<Country>.rds and log_<Country>.txt (the runner
#      appends out_model/ to wd_outp). The child sets stage7_workers (PSOCK workers, one
#      data.table thread each) and stage7_worker_log for the runner; no code is changed;
#   4. validates every expected country file written by this run and the engine's run record and
#      saves <analysis>/dsa_manifest.rds, whose status is "complete" only if every check passes.
# The runner, engine and parameter files must be those of the production run (md5s in
# output/out_model/model_run_manifest.rds), and that run must be complete.
#
# Layout (all under output/uncertainty/dsa/, ignored by Git):
#   out_model_<name>/dsa_spec.rds        resolved settings handed to the child
#   out_model_<name>/dsa_run.log         child console output (stages 6 and 7)
#   out_model_<name>/dsa_workers.log     PSOCK worker output
#   out_model_<name>/dsa_manifest.rds    provenance, file md5s, validation, status
#   out_model_<name>/out_model/          stage-7 country outputs and logs
# A pilot (countries = c(...)) writes the same layout under output/uncertainty/dsa/pilot/,
# has status "pilot", and is never read as manuscript results.
#
# Production outputs and inputs (output/out_model, output/calibration, output/benchmark,
# data/processed, and every input file the analysis reads) are hashed before and after each
# analysis; any change stops stage 8. Starting a complete analysis removes that analysis's own
# previous outputs (only the runner's file patterns and the dsa_* files in its folder), so a
# failed country can never leave a stale file that passes as part of the new run.
#===============================================================================

# PSOCK workers per analysis: the stage-7 run default (code/7.1_model_params.R; the child gets its
# count from the spec, so it does not need this value).
dsa_default_workers  <- if (exists("model_run_defaults", mode = "function")) model_run_defaults()$workers else NA_integer_
dsa_reporting_window <- 2026:2050  # the manuscript's cumulative window, checked by the artifact builder
dsa_runner_name      <- "7. model_100_multiplicative_func_new3_gbd23_noaroc.R"
dsa_model_files      <- c(runner = dsa_runner_name, engine = "7.0_model_engine.R", params = "7.1_model_params.R")
dsa_global_names     <- c("wd", "wd_code", "wd_raw", "wd_data", "wd_temp", "run_aod_par", "dx_include",
                          "cause_map", "cause_cols", "cal_config", "stage7_first_year")
dsa_packages_needed  <- c("data.table", "dplyr", "tidyr", "readxl", "parallel", "doParallel", "foreach")
dsa_mo_cols          <- c("scenario", "age", "cause", "sex", "year", "well", "sick", "newcases", "dead", "pop",
                          "all.mx", "intervention", "location", "eff_ir", "eff_cf")

#...........................................................
# Specification ----
#...........................................................

# One analysis. trend_config is copied and its method and cf_share are set from this
# analysis's switches (trend_cf_share() is the master's rule); the master's own trend_config
# and switches are not modified.
dsa_spec <- function(name, file, table_label, description, mortality_trend_method, run_bgmx_trend,
                     run_CF_trend, run_CF_trend_80, run_CF_trend_ihme) {
  for (f in c("check_trend_settings", "trend_cf_share"))
    if (!exists(f, mode = "function", envir = globalenv()))
      stop("Stage 8: ", f, "() not found; run the setup of code/0. master.R first.", call. = FALSE)
  if (!grepl("^[a-z][a-z_]*$", name)) stop("Stage 8: invalid analysis name ", name, call. = FALSE)
  sw <- list(mortality_trend_method = mortality_trend_method, run_bgmx_trend = run_bgmx_trend,
             run_CF_trend = run_CF_trend, run_CF_trend_80 = run_CF_trend_80, run_CF_trend_ihme = run_CF_trend_ihme)
  tc <- get("trend_config", envir = globalenv())
  tc$method   <- sw$mortality_trend_method
  tc$cf_share <- trend_cf_share(sw$run_CF_trend_80)
  check_trend_settings(sw, tc, get("cal_config", envir = globalenv()))
  list(name = name, file = file, table_label = table_label, description = description, switches = sw, trend_config = tc)
}

#...........................................................
# Paths and fingerprints ----
#...........................................................

dsa_norm <- function(p) normalizePath(p, winslash = "/", mustWork = FALSE)

dsa_paths <- function(name, pilot = FALSE) {
  if (!grepl("^[a-z][a-z_]*$", name)) stop("Stage 8: invalid analysis name ", name, call. = FALSE)
  root <- paste0(wd_outp, "uncertainty/dsa/")
  dir  <- paste0(root, if (pilot) "pilot/" else "", "out_model_", name, "/")
  # The analysis folder must sit inside output/uncertainty/dsa/ and never be a production folder.
  nd <- tolower(sub("/+$", "", gsub("/+", "/", dir))); nr <- tolower(sub("/+$", "", gsub("/+", "/", root)))
  prod <- tolower(sub("/+$", "", gsub("/+", "/", c(wd_outp, paste0(wd_outp, c("out_model", "calibration", "benchmark")), wd_data))))
  if (!startsWith(nd, paste0(nr, "/")) || grepl("\\.\\.", dir) || nd %in% prod)
    stop("Stage 8: unsafe output folder ", dir, call. = FALSE)
  list(root = root, dir = dir, out_model = paste0(dir, "out_model/"), spec = paste0(dir, "dsa_spec.rds"),
       manifest = paste0(dir, "dsa_manifest.rds"), log = paste0(dir, "dsa_run.log"),
       workers_log = paste0(dir, "dsa_workers.log"))
}

dsa_md5 <- function(f) unname(tools::md5sum(f))

dsa_file_table <- function(f) {
  data.table(file = sub(paste0(dsa_norm(wd), "/"), "", dsa_norm(f), fixed = TRUE), md5 = dsa_md5(f),
             mtime = format(file.mtime(f), "%Y-%m-%d %H:%M:%S"), path = dsa_norm(f))
}

# Trend files stage 6 reads for a set of switches (sections 6a-6d of code/6. build_baseline.R).
dsa_trend_files <- function(sw) {
  f <- character(0)
  if (sw$mortality_trend_method == "coherent") f <- c(f, "tps_mortality_coherent_forecasted.rds")
  if (sw$mortality_trend_method == "legacy" && sw$run_bgmx_trend) f <- c(f, "tps_bgmx_forecasted.rds", "tps_bgmx_all_forecasted.rds")
  if (sw$run_CF_trend && sw$run_CF_trend_ihme) f <- c(f, "tps_bgmx_cvd_ihme.rds")
  if (sw$mortality_trend_method == "legacy" && sw$run_CF_trend && !sw$run_CF_trend_ihme) f <- c(f, "tps_bgmx_cvd_forecasted.rds")
  paste0(wd_data, f)
}

# Non-trend inputs read by stages 6 and 7 (calibrated chunks, populations, BP, coverage,
# COVID, intervention inputs and relative risks).
dsa_input_files <- function() {
  cal_chunks <- sort(list.files(cal_config$out_dir, pattern = paste0("^", cal_config$out_stub, "[0-9]+\\.rds$"), full.names = TRUE))
  c(cal_chunks, file.path(cal_config$diag_dir, "calibration_settings.rds"),
    paste0(wd, c("wpp.adj.Rda", "bp_data6.csv", "ettehad_rr_bp_reduction_10mmHg.csv", "ettehad_rr_bp_reduction_effects.xlsx")),
    paste0(wd_data, c("UN2024/PopulationsSingleAge0050.rds", "UN2024/PopulationsAge20_2050.csv", "covfxn2.csv",
                      "BloodPressure/hbp_control_data.rds", "Sodium/sodium_policy_scenarios.rds",
                      "TFAPolicy/tfa_policy_scenarios.rds", "Statins/statin_data.rds", "Statins/af_statins.rds")),
    paste0(wd_raw, "GBD/IHME_GBD_2019_RELATIVE_RISKS_Y2020M10D15_HTN.xlsx"))
}

# GBD Foresight files behind tps_bgmx_cvd_ihme.rds and the release named in their citation footer.
dsa_foresight_sources <- function() {
  f <- sort(list.files(get("trend_config", envir = globalenv())$ihme_dir, pattern = "gbd2023_foresight_asr_.*20\\+\\.csv$",
                       full.names = TRUE))
  footer <- vapply(f, function(x) { l <- readLines(x, warn = FALSE); l[length(l)] }, "")
  release <- unique(regmatches(footer, regexpr("Global Burden of Disease \\(GBD\\) Study [0-9]{4}", footer)))
  list(files = dsa_file_table(f), release = release, footer = unique(unname(footer)))
}

dsa_code_files <- function(spec) {
  paste0(wd_code, c("0. master.R", "8. run_sensitivity.R", "8.0_sensitivity_helpers.R", spec$file,
                    "6. build_baseline.R", unname(dsa_model_files), "functions_review_6_100.R"))
}

# Production files that no analysis may change.
dsa_protected_files <- function(extra = character(0)) {
  d <- c(paste0(wd_outp, c("out_model", "calibration", "benchmark")), wd_data)
  f <- unlist(lapply(d, list.files, recursive = TRUE, full.names = TRUE))
  sort(unique(dsa_norm(c(f, extra))))
}
dsa_snapshot <- function(extra = character(0)) {
  f <- dsa_protected_files(extra)
  data.table(file = f, size = file.size(f), md5 = dsa_md5(f))
}
dsa_compare_snapshots <- function(before, after) {
  x <- merge(before, after, by = "file", all = TRUE, suffixes = c("_before", "_after"))
  x[is.na(md5_before) | is.na(md5_after) | md5_before != md5_after | size_before != size_after]
}

# md5 of a table's content (sorted rows, columns in name order, plain column vectors), for comparing
# inputs across runs. Column order is ignored: stage 6 merges on different keys in each trend path.
dsa_fingerprint <- function(x, keys = names(x)) {
  x <- copy(as.data.table(x))
  setorderv(x, keys)
  setcolorder(x, sort(names(x)))
  tf <- tempfile(); on.exit(unlink(tf))
  writeBin(serialize(lapply(as.list(x), as.vector), NULL, xdr = TRUE), tf)
  dsa_md5(tf)
}

#...........................................................
# Parent side: prerequisites, launch, checks ----
#...........................................................

dsa_require_master <- function() {
  fns <- c("check_trend_settings", "trend_cf_share", "model_params_reference", "model_fingerprint")
  miss <- c(setdiff(c(dsa_global_names, "wd_outp", "trend_config"), ls(globalenv())),
            fns[!vapply(fns, exists, logical(1), mode = "function", envir = globalenv())])
  if (length(miss)) stop("Stage 8 needs the setup of code/0. master.R (missing: ", paste(miss, collapse = ", "), ").", call. = FALSE)
  pk <- setdiff(dsa_packages_needed, .packages())
  if (length(pk)) stop("Stage 8: attach the master's packages first (missing: ", paste(pk, collapse = ", "), ").", call. = FALSE)
  invisible(TRUE)
}

# Everything an analysis needs, checked before anything is removed or launched.
dsa_prerequisites <- function(spec, countries) {
  pilot <- !is.null(countries)
  stopx <- function(...) stop("Stage 8 (", spec$name, "): ", ..., call. = FALSE)
  cal_file <- file.path(cal_config$diag_dir, "calibration_settings.rds")
  if (!file.exists(cal_file)) stopx("no stage-5 calibration settings at ", cal_file)
  cal <- readRDS(cal_file)
  if (isTRUE(cal$pilot)) stopx("the saved calibration is a pilot run")
  chunks <- sort(list.files(cal_config$out_dir, pattern = paste0("^", cal_config$out_stub, "[0-9]+\\.rds$")))
  if (!length(chunks) || !setequal(chunks, cal$out_files)) stopx("calibrated chunks on disk differ from calibration run ", cal$run_id)
  mrm_file <- paste0(wd_outp, "out_model/model_run_manifest.rds")
  if (!file.exists(mrm_file)) stopx("no production model run manifest at ", mrm_file)
  mrm <- readRDS(mrm_file)
  if (!identical(mrm$status, "complete")) stopx("the production model run manifest is not complete (status ", mrm$status %||% "missing", ")")
  if (!all(mrm$files$written_this_run)) stopx("the production model run manifest lists files not written by its run")
  if (!identical(mrm$baseline$calibration_run_id, cal$run_id))
    stopx("the production run used calibration ", mrm$baseline$calibration_run_id, ", the saved calibration is ", cal$run_id)
  # Same model code (thin runner, engine, parameter source) and resolved reference parameters as production,
  # or an engine and parameter file shown by run_dsa_engine_check() to reproduce every production file.
  eq <- dsa_engine_equivalence(mrm)
  same_runner <- eq$ok
  prod_countries <- sub("^model_output_part_(.+)\\.rds$", "\\1", mrm$files$file)
  trend_files <- dsa_trend_files(spec$switches)
  inputs <- dsa_input_files()
  miss <- c(trend_files, inputs, dsa_code_files(spec))
  miss <- miss[!file.exists(miss)]
  if (length(miss)) stopx("missing input or code files:\n  ", paste(miss, collapse = "\n  "))
  prod_started <- as.POSIXct(substr(mrm$started, 1, 19), format = "%Y-%m-%d %H:%M:%S")
  # Inputs and model code must be those of the production run (the Table S8 base case); the
  # master and the stage-8 files are not part of the model and may be newer.
  model_dep <- if (identical(eq$how, "engine check")) dsa_model_files[["runner"]] else unname(dsa_model_files)
  dep <- c(trend_files, inputs, paste0(wd_code, c("6. build_baseline.R", model_dep, "functions_review_6_100.R")))
  newer <- dep[file.mtime(dep) >= prod_started]
  if (!pilot) {
    if (!same_runner) stopx("the stage-7 runner, engine, parameter file or reference parameters differ from the production run's (",
                            eq$how, "); rerun stage 7, or run the engine check (--dsa=engine_check) if only the engine or parameter file changed")
    if (length(newer)) stopx("inputs or model code changed after the production run started (", mrm$started, "):\n  ",
                             paste(newer, collapse = "\n  "))
    expected <- sort(prod_countries)
  } else {
    if (!same_runner || length(newer)) warning("Stage 8 pilot (", spec$name, "): inputs or runner differ from the production run.", call. = FALSE)
    bad <- setdiff(countries, prod_countries)
    if (length(bad)) stopx("pilot countries not in the production run: ", paste(bad, collapse = ", "))
    expected <- sort(unique(countries))
  }
  list(calibration_run_id = cal$run_id, calibration_completed = cal$completed, trend_files = trend_files, inputs = inputs,
       expected = expected,
       production = list(manifest = mrm_file, run_id = mrm$run_id, started = mrm$started, runner_md5 = mrm$runner_md5,
                         engine_md5 = mrm$engine_md5, params_md5 = mrm$params_md5, params_fingerprint = mrm$params_fingerprint,
                         params_config = mrm$params_config,
                         baseline_id = mrm$baseline$baseline_id, calibration_run_id = mrm$baseline$calibration_run_id,
                         countries = sort(prod_countries), same_runner = same_runner, inputs_newer = newer,
                         engine_equivalence = eq$how))
}

# Remove this analysis's previous outputs (its own folder only, the runner's file patterns and
# the dsa_* files), so no stale country file can pass as part of the new run.
dsa_clear_outputs <- function(p) {
  old <- c(list.files(p$out_model, pattern = "^(model_output_part_.+\\.rds|log_.+\\.txt)$", full.names = TRUE),
           list.files(p$dir, pattern = "^dsa_(spec|manifest)\\.rds$|^dsa_(run|workers)\\.log$", full.names = TRUE))
  if (length(old)) {
    if (!all(startsWith(tolower(dsa_norm(old)), paste0(tolower(dsa_norm(p$dir)), "/"))))
      stop("Stage 8: refusing to remove files outside ", p$dir, call. = FALSE)
    if (!all(file.remove(old))) stop("Stage 8: could not remove the previous outputs in ", p$dir, call. = FALSE)
    cat(sprintf("Stage 8: removed %d previous output file(s) of this analysis from %s\n", length(old), p$dir))
  }
  dir.create(p$out_model, recursive = TRUE, showWarnings = FALSE)
  invisible(length(old))
}

dsa_rscript <- function() file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
dsa_quote <- function(x) if (.Platform$OS.type == "windows") shQuote(x, type = "cmd") else shQuote(x)

# Run one analysis in a fresh R process; returns a one-row summary. Stops on a missing
# prerequisite or a changed production file; a failed run returns status "failed".
dsa_run <- function(spec, countries = NULL, workers = dsa_default_workers) {
  dsa_require_master()
  old_wd <- getwd(); on.exit(setwd(old_wd), add = TRUE)
  pilot <- !is.null(countries)
  p <- dsa_paths(spec$name, pilot)
  pre <- dsa_prerequisites(spec, countries)
  workers <- as.integer(workers)
  if (length(workers) != 1L || is.na(workers) || workers < 1L) stop("Stage 8: workers must be a positive integer.", call. = FALSE)
  cat(sprintf("\n==== Stage 8: %s%s (%s) ====\n%s\nOutput: %s\n", spec$name, if (pilot) " [pilot]" else "", spec$table_label,
              paste(sprintf("%s = %s", names(spec$switches), unlist(spec$switches)), collapse = "; "), p$dir))
  snap0 <- dsa_snapshot(c(pre$inputs, pre$trend_files))
  dsa_clear_outputs(p)
  pk <- .packages()
  run_spec <- c(spec, list(
    pilot = pilot, countries = countries, expected_countries = pre$expected, workers = workers, paths = p,
    globals = mget(dsa_global_names, envir = globalenv()), packages = rev(pk), lib_paths = .libPaths(),
    calibration_run_id = pre$calibration_run_id, production = pre$production,
    trend_files = pre$trend_files, input_files = pre$inputs, code_files = dsa_code_files(spec),
    md5_at_launch = list(code = dsa_file_table(dsa_code_files(spec)), inputs = dsa_file_table(pre$inputs),
                         trends = dsa_file_table(pre$trend_files)),
    foresight = if (spec$switches$run_CF_trend_ihme) dsa_foresight_sources() else NULL,
    reporting_window = dsa_reporting_window, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z")))
  saveRDS(run_spec, p$spec)
  t0 <- Sys.time()
  exit <- system2(dsa_rscript(), c(dsa_quote(paste0(wd_code, "8.0_sensitivity_helpers.R")), "--dsa-child", dsa_quote(p$spec)),
                  stdout = p$log, stderr = p$log)
  cat(sprintf("Stage 8: %s child process finished with exit status %s after %.1f min\n", spec$name, exit,
              as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  changed <- dsa_compare_snapshots(snap0, dsa_snapshot(c(pre$inputs, pre$trend_files)))
  if (nrow(changed)) {
    print(changed)
    stop("Stage 8 (", spec$name, "): production outputs or inputs changed during the analysis.", call. = FALSE)
  }
  cat("Stage 8: production outputs and inputs unchanged (", nrow(snap0), " files hashed before and after)\n", sep = "")
  res <- dsa_check(spec$name, pilot = pilot)
  if (exit != 0 || !res$status %in% c("complete", "pilot")) {
    if (file.exists(p$log)) { cat("---- last lines of", p$log, "----\n"); cat(tail(readLines(p$log, warn = FALSE), 25), sep = "\n") }
    res[, status := "failed"]
  }
  res
}

# Check a finished analysis folder against its manifest (no rerun): status, provenance and
# md5 of every country file. Returns a one-row summary.
dsa_check <- function(name, pilot = FALSE) {
  p <- dsa_paths(name, pilot)
  out <- data.table(analysis = name, pilot = pilot, status = "missing", run_id = NA_character_, countries = 0L,
                    calibration_run_id = NA_character_, trend_method = NA_character_, cf_share = NA_real_,
                    bau_2026_2050_M = NA_real_, all_four_dd_M = NA_real_, all_four_pct = NA_real_, detail = "")
  if (!file.exists(p$manifest)) { out[, detail := paste("no manifest in", p$dir)]; return(out) }
  m <- readRDS(p$manifest)
  out[, `:=`(status = m$status, run_id = m$run_id %||% NA_character_, calibration_run_id = m$calibration_run_id %||% NA_character_,
             trend_method = m$switches$mortality_trend_method, cf_share = m$trend_config$cf_share)]
  if (!identical(m$status, if (pilot) "pilot" else "complete")) {
    fails <- if (is.null(m$validation)) character(0) else m$validation$checks[passed == FALSE, check]
    out[, detail := paste(c(m$error, fails), collapse = "; ")]
    if (out$status != "failed") out[, status := "failed"]
    return(out)
  }
  f <- paste0(p$out_model, m$files$file)
  ok <- file.exists(f)
  ok[ok] <- dsa_md5(f[ok]) == m$files$md5[ok]
  if (!all(ok)) {
    out[, `:=`(status = "failed", detail = sprintf("%d country file(s) missing or changed since the run", sum(!ok)))]
    return(out)
  }
  tt <- m$totals[year %in% m$reporting_window, .(dead = sum(dead)), by = scenario]
  bau <- tt[scenario == "baseline", dead]; all4 <- tt[scenario == "all_four", dead]
  out[, `:=`(countries = nrow(m$files), bau_2026_2050_M = bau / 1e6, all_four_dd_M = (bau - all4) / 1e6,
             all_four_pct = (bau - all4) / bau, detail = "files match the manifest")]
  out
}
`%||%` <- function(a, b) if (is.null(a)) b else a

#...........................................................
# Child side: one analysis in a fresh R process ----
#...........................................................

# Validate the country files of this run.
dsa_validate_outputs <- function(out_model, expected, started, scen_names) {
  files <- list.files(out_model, pattern = "^model_output_part_.+\\.rds$", full.names = TRUE)
  found <- sub("^model_output_part_(.+)\\.rds$", "\\1", basename(files))
  n_grid <- 4L * 2L * length(20:95) * length(2019:2050)
  logs <- vector("list", length(files)); tot <- vector("list", length(files))
  for (i in seq_along(files)) {
    x <- readRDS(files[i]); setDT(x)
    cols_ok <- all(dsa_mo_cols %in% names(x))
    lg <- data.table(country = found[i], rows = nrow(x), cols_ok = cols_ok, location_ok = FALSE, scen_ok = FALSE,
                     scope_ok = FALSE, bau_ok = FALSE, dup_strata = NA_integer_, neg_dead = NA_integer_,
                     nonfinite_rows = NA_integer_, nonfinite_in = "")
    if (cols_ok) {
      fin <- is.finite(x$well) & is.finite(x$sick) & is.finite(x$dead) & is.finite(x$pop) & is.finite(x$all.mx)
      bau <- x[scenario == "baseline" & year >= 2019]
      lg[, `:=`(
        location_ok = identical(unique(x$location), found[i]),
        scen_ok = setequal(unique(x$scenario), scen_names),
        scope_ok = setequal(unique(x$cause), c("ihd", "istroke", "hstroke", "hhd")) && setequal(unique(x$sex), c("Female", "Male")) &&
          min(x$age) == 20 && max(x$age) == 95 && min(x$year) <= 2019 && max(x$year) == 2050,
        bau_ok = nrow(bau) == n_grid && nrow(unique(bau, by = c("cause", "sex", "age", "year"))) == n_grid &&
          all(is.finite(bau$well) & is.finite(bau$sick) & is.finite(bau$dead) & is.finite(bau$pop) & is.finite(bau$all.mx)),
        dup_strata = nrow(x[fin]) - nrow(unique(x[fin], by = c("scenario", "cause", "sex", "age", "year"))),
        neg_dead = sum(x$dead[fin] < 0),
        nonfinite_rows = sum(!fin),
        nonfinite_in = paste(unique(x$scenario[!fin]), collapse = ","))]
      tot[[i]] <- x[fin & year >= 2019, .(dead = sum(dead)), by = .(scenario, year)]
    }
    logs[[i]] <- lg
  }
  file_log <- rbindlist(logs)
  ftab <- data.table(file = basename(files), country = found, written_this_run = file.mtime(files) >= started,
                     mtime = format(file.mtime(files), "%Y-%m-%d %H:%M:%S"), md5 = dsa_md5(files))
  chk <- function(check, passed, detail = "") data.table(check = check, passed = isTRUE(passed), detail = detail)
  checks <- rbind(
    chk("every expected country has an output file", all(expected %in% found),
        paste(setdiff(expected, found), collapse = ", ")),
    chk("no output file for an unexpected country", all(found %in% expected), paste(setdiff(found, expected), collapse = ", ")),
    chk("every file written by this run (mtime >= stage-7 start)", length(files) > 0 && all(ftab$written_this_run),
        paste(ftab[written_this_run == FALSE, country], collapse = ", ")),
    chk("stage-7 output schema", nrow(file_log) > 0 && all(file_log$cols_ok)),
    chk("location column matches the file name", all(file_log$location_ok)),
    chk("scenarios = the runner's scenario list", all(file_log$scen_ok), paste(scen_names, collapse = ", ")),
    chk("causes, sexes, ages 20-95 and years to 2050", all(file_log$scope_ok)),
    chk("BAU grid 2019-2050 complete, unique and finite", all(file_log$bau_ok)),
    chk("no duplicated strata among finite rows", all(file_log$dup_strata == 0, na.rm = FALSE)),
    chk("no negative deaths", all(file_log$neg_dead == 0, na.rm = FALSE)))
  totals <- rbindlist(c(list(data.table(scenario = character(0), year = integer(0), dead = numeric(0))), tot),
                      use.names = TRUE)[, .(dead = sum(dead)), keyby = .(scenario, year)]
  list(checks = checks, file_log = file_log, files = ftab, totals = totals,
       nonfinite = file_log[nonfinite_rows > 0, .(country, nonfinite_rows, nonfinite_in)])
}

dsa_child_run <- function(spec) {
  started <- Sys.time()
  .libPaths(spec$lib_paths)
  for (pk in spec$packages) suppressPackageStartupMessages(library(pk, character.only = TRUE))
  ge <- globalenv()
  list2env(spec$globals, envir = ge)
  list2env(spec$switches, envir = ge)
  assign("trend_config", spec$trend_config, envir = ge)
  assign("wd_outp", spec$paths$dir, envir = ge)
  setwd(spec$globals$wd_code)                                     # as the master does before its stages
  source(paste0(spec$globals$wd_code, "functions_review_6_100.R"))  # as the master does
  assign("stage7_workers", spec$workers, envir = ge)                 # read by the stage-7 runner
  assign("stage7_worker_log", spec$paths$workers_log, envir = ge)
  cat(sprintf("Stage 8 child: %s%s, started %s\n", spec$name, if (spec$pilot) " [pilot]" else "", format(started)))
  cat(sprintf("  %s = %s\n", c(names(spec$switches), "trend_config$method", "trend_config$cf_share", "wd_outp"),
              c(unlist(spec$switches), spec$trend_config$method, spec$trend_config$cf_share, get("wd_outp", ge))), sep = "")

  # Stage 6: a fresh prospective baseline from the calibrated historical rates.
  source(paste0(spec$globals$wd_code, "6. build_baseline.R"))
  bs <- get("baseline_settings", envir = ge)
  sw <- spec$switches
  if (!identical(bs$trend_method, sw$mortality_trend_method) || !identical(bs$cf_share, spec$trend_config$cf_share) ||
      !identical(bs$run_bgmx_trend, sw$run_bgmx_trend) || !identical(bs$run_CF_trend, sw$run_CF_trend) ||
      !identical(bs$run_CF_trend_80, sw$run_CF_trend_80) || !identical(bs$run_CF_trend_ihme, sw$run_CF_trend_ihme))
    stop("the stage-6 baseline does not record this analysis's switches")
  if (!identical(bs$calibration_run_id, spec$calibration_run_id))
    stop("the stage-6 baseline used calibration ", bs$calibration_run_id, ", expected ", spec$calibration_run_id)
  if (!setequal(bs$trend_files$file, basename(spec$trend_files)))
    stop("the stage-6 baseline read trend files ", paste(bs$trend_files$file, collapse = ", "), ", expected ",
         paste(basename(spec$trend_files), collapse = ", "))
  # Inputs that no trend switch touches, for comparison across the analyses (and the IR check:
  # IR is never trended, only lowered by the final probability guard).
  b <- get("b_rates", envir = ge); yr_obs <- spec$globals$cal_config$obs_end
  ir <- b[year > yr_obs, .(location, sex, age, cause, year, IR)][b[year == yr_obs, .(location, sex, age, cause, IR0 = IR)],
                                                                     on = .(location, sex, age, cause)]
  invariant <- list(
    nontrend_columns = dsa_fingerprint(b[, .(location, year, sex, age, cause, Nx, pop, PREVt0, newcases)],
                                       c("location", "year", "sex", "age", "cause")),
    historical_rows  = dsa_fingerprint(b[year <= yr_obs], c("location", "year", "sex", "age", "cause")),
    data_in = dsa_fingerprint(get("data.in", envir = ge)), inc = dsa_fingerprint(get("inc", envir = ge)),
    ir_projection_raised = ir[IR > IR0 * (1 + 1e-12), .N], ir_projection_lowered = ir[IR < IR0, .N],
    guard_well_rows_projection = bs$guard_log[period == "projection", n_well_gt1])
  rm(b, ir)
  if (invariant$ir_projection_raised > 0) stop("projected IR exceeds its ", yr_obs, " value in ", invariant$ir_projection_raised, " rows")
  di <- get("data.in", envir = ge)
  miss <- setdiff(spec$expected_countries, unique(di$location))
  if (length(miss)) stop("expected countries missing from the stage-6 data.in: ", paste(miss, collapse = ", "))
  if (spec$pilot) assign("data.in", di[location %in% spec$countries], envir = ge)   # as --stage7-countries does
  rm(di)

  # Stage 7: the runner (common engine, reference parameters), writing under wd_outp/out_model/.
  runner <- paste0(spec$globals$wd_code, dsa_runner_name)
  runner_md5 <- dsa_md5(runner)
  model_md5 <- setNames(dsa_md5(paste0(spec$globals$wd_code, dsa_model_files)), names(dsa_model_files))
  stage7_started <- Sys.time()
  source(runner)
  stage7_completed <- Sys.time()
  scen_names <- names(get("scenarios", envir = ge))
  s7 <- get("stage7_run", envir = ge)
  invisible(gc(FALSE))

  val <- dsa_validate_outputs(spec$paths$out_model, spec$expected_countries, stage7_started, scen_names)
  val$checks <- rbind(val$checks, data.table(
    check = c("stage-7 engine run complete (every country ran every scenario and saved)",
              "stage-7 run used the production parameters"),
    passed = c(identical(s7$status, "complete"),
               identical(s7$params_fingerprint, spec$production$params_fingerprint)),
    detail = c(paste(s7$countries[status != "ok", country], collapse = ", "), s7$params_config)))
  # Provenance: the code, inputs and trend files hashed at launch are unchanged after the run.
  same <- vapply(c("code", "inputs", "trends"), function(k) {
    t0 <- spec$md5_at_launch[[k]]; identical(dsa_md5(t0$path), t0$md5)
  }, logical(1))
  val$checks <- rbind(val$checks, data.table(check = "code, inputs and trend files unchanged since launch",
                                             passed = all(same), detail = paste(names(same)[!same], collapse = ", ")))
  ok <- all(val$checks$passed)
  sig <- tempfile(); saveRDS(list(spec$name, bs$baseline_id, runner_md5, val$files$md5), sig)
  run_id <- paste0(format(stage7_started, "%Y%m%d-%H%M%S"), "-", substr(dsa_md5(sig), 1, 8)); unlink(sig)
  m <- list(
    analysis = spec$name, table_label = spec$table_label, description = spec$description, pilot = spec$pilot,
    status = if (!ok) "failed" else if (spec$pilot) "pilot" else "complete",
    run_id = run_id, started = format(started, "%Y-%m-%d %H:%M:%S %Z"),
    stage7_started = format(stage7_started, "%Y-%m-%d %H:%M:%S %Z"), completed = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
    switches = spec$switches, trend_config = spec$trend_config[c("method", "cf_share")],
    calibration_run_id = bs$calibration_run_id, baseline = bs, invariant = invariant,
    runner_md5 = runner_md5, engine_md5 = model_md5[["engine"]], params_md5 = model_md5[["params"]],
    params_config = s7$params_config, params = s7$params, params_fingerprint = s7$params_fingerprint,
    stage7 = s7[c("status", "minutes", "workers", "countries", "scenarios_fingerprint", "ettehad", "cluster_error")],
    master_md5 = spec$md5_at_launch$code[basename(path) == "0. master.R", md5],
    code_files = spec$md5_at_launch$code, input_files = spec$md5_at_launch$inputs,
    trend_files = spec$md5_at_launch$trends, foresight = spec$foresight,
    production = spec$production, expected_countries = spec$expected_countries, countries = spec$countries,
    scenarios = scen_names, reporting_window = spec$reporting_window, workers = spec$workers,
    files = val$files, validation = val[c("checks", "file_log", "nonfinite")], totals = val$totals,
    stage7_minutes = as.numeric(difftime(stage7_completed, stage7_started, units = "mins")),
    session = list(R = R.version.string, packages = spec$packages))
  saveRDS(m, spec$paths$manifest)
  print(val$checks)
  if (nrow(val$nonfinite)) { cat("Rows with non-finite states (left out by the artifact builder, as in the main run):\n"); print(val$nonfinite) }
  cat(sprintf("Stage 8 child: %s status %s, run %s, %d files, stage 7 %.1f min\n", spec$name, m$status, run_id,
              nrow(val$files), m$stage7_minutes))
  if (!ok) stop("validation failed: ", paste(val$checks[passed == FALSE, check], collapse = "; "))
  invisible(m)
}

dsa_child_main <- function(spec_file) {
  spec <- readRDS(spec_file)
  ok <- tryCatch({ dsa_child_run(spec); TRUE }, error = function(e) {
    msg <- conditionMessage(e)
    cat("Stage 8 child ERROR:", msg, "\n")
    if (!file.exists(spec$paths$manifest) || !identical(readRDS(spec$paths$manifest)$status, "failed"))
      saveRDS(list(analysis = spec$name, pilot = spec$pilot, status = "failed", error = msg, switches = spec$switches,
                   trend_config = spec$trend_config[c("method", "cf_share")],
                   completed = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z")), spec$paths$manifest)
    FALSE
  })
  quit(save = "no", status = if (ok) 0L else 1L)
}

#===============================================================================
# Intervention sensitivity families (code/8.4-8.9) and the engine check
#-------------------------------------------------------------------------------
# Six families of intervention-parameter, implementation and structural (stress-test) sensitivity
# analyses (dev/sensitivity_families_implementation.md). Unlike the trend analyses above they keep the
# production stage-6 baseline (production trend switches) and change intervention settings only:
# each variant runs the common engine (run_model) with explicit parameters built from
# model_params_reference(). BAU and the scenarios a variant cannot change are those of the production
# run; this needs the engine check, which shows that the current engine and parameter files reproduce
# every production file with the reference parameters (run_dsa_engine_check()).
#   dsa_variant()        one variant: parameter changes (path = value), scenarios run, table labels
#   dsa_family()         one family: resolved parameters, machine-generated diffs, affected scenarios
#   dsa_family_run()     runs a family (or some of its variants) in a fresh R process
#   dsa_family_check()   re-checks a finished family against its manifests (no rerun)
#   dsa_family_main()    what a subfile does when sourced (or run with Rscript)
#   run_dsa_engine_check()  reference equivalence of the current engine and parameter files
# Layout (ignored by Git), under output/uncertainty/dsa/:
#   <family>/family_manifest.rds, family_spec.rds, family_run.log, family_workers.log
#   <family>/<variant>/variant_manifest.rds, aggregates.rds, out_model/model_output_part_<Country>.rds
#   engine_check/engine_check_manifest.rds (outputs of the check are written to temp/ and removed)
#   pilot/<family>/, pilot/engine_check/: execution checks (status "pilot"), never manuscript results
#===============================================================================

dsa_family_files <- c(sbp_target = "8.4_sensitivity_sbp_target.R", scaleup_shape = "8.5_sensitivity_scaleup_shape.R",
                      shared_pathway = "8.6_sensitivity_shared_pathway.R",
                      partial_achievement = "8.7_sensitivity_partial_achievement.R",
                      implementation_delay = "8.8_sensitivity_implementation_delay.R",
                      statin_adherence = "8.9_sensitivity_statin_adherence.R")
# Pilot countries: baseline control above target, sodium floor binding, positive TFA, existing TFA ban,
# default statin attributable fraction (the stage-7 equivalence pilot, dev/stage7_engine_implementation.md).
dsa_family_pilot_countries <- c("Canada", "Turkey", "Azerbaijan", "Egypt", "Bolivia")
dsa_age_group <- function(age) fcase(age < 70, "<70", age < 80, "70-79", age < 90, "80-89", default = "90+")
dsa_int_of_section <- c(hypertension = "antihypertensive", sodium = "sodium", tfa = "tfa", statins = "statins")
dsa_state_cols <- c("well", "sick", "newcases", "dead", "pop", "all.mx")

#...........................................................
# Parameters: set, flatten, diff ----
#...........................................................

dsa_param_set <- function(p, path, value) {
  k <- strsplit(path, "$", fixed = TRUE)[[1]]
  if (length(k) == 1L) { p[[k]] <- value; return(p) }
  if (!is.list(p[[k[1]]])) stop("Stage 8: no parameter section '", k[1], "' for ", path, call. = FALSE)
  p[[k[1]]] <- dsa_param_set(p[[k[1]]], paste(k[-1], collapse = "$"), value)
  p
}
dsa_fmt_value <- function(x) {
  v <- if (is.numeric(x)) format(x, digits = 15, trim = TRUE) else as.character(x)
  if (!is.null(names(x))) v <- paste0(names(x), "=", v)
  paste(v, collapse = "; ")
}
dsa_flatten <- function(x, prefix = "") {
  if (is.list(x) && !is.data.frame(x))
    return(rbindlist(c(list(data.table(parameter = character(0), value = character(0))),
                       lapply(names(x), function(n) dsa_flatten(x[[n]], if (nzchar(prefix)) paste0(prefix, "$", n) else n)))))
  data.table(parameter = prefix, value = dsa_fmt_value(x))
}
# Every resolved setting that differs from the reference (meta excluded); NA = absent on that side.
dsa_param_diff <- function(ref, p) {
  a <- dsa_flatten(ref[setdiff(names(ref), "meta")]); b <- dsa_flatten(p[setdiff(names(p), "meta")])
  x <- merge(a, b, by = "parameter", all = TRUE, suffixes = c("_reference", "_alternative"))
  x[is.na(value_reference) | is.na(value_alternative) | value_reference != value_alternative]
}

#...........................................................
# Family and variant specifications ----
#...........................................................

# One variant. set: named list "section$field" = value (applied to model_params_reference());
# runs: scenarios simulated for every country (must include all_four and only affected scenarios);
# setting, reference_value, alternative_value: labels for Table S12; pilot_only: execution checks only.
dsa_variant <- function(id, setting, set, runs, reference_value, alternative_value, pilot_only = FALSE, note = "") {
  if (!grepl("^[a-z][a-z0-9_]*$", id)) stop("Stage 8: invalid variant id ", id, call. = FALSE)
  if (!is.list(set) || !length(set) || is.null(names(set)) || any(!nzchar(names(set))))
    stop("Stage 8: variant ", id, " needs a named list of parameter changes", call. = FALSE)
  list(id = id, setting = setting, set = set, runs = runs, reference_value = reference_value,
       alternative_value = alternative_value, pilot_only = isTRUE(pilot_only), note = note)
}

# One family: resolves every variant's parameters, validates them, derives the diff from the reference
# and the scenarios the changes can affect. check(v, out, ref) compares one country's variant output
# with its production output; static_check(v, p, ref_params, inputs) checks settings once per variant.
dsa_family <- function(name, file, title, type, description, variants, check = NULL, static_check = NULL) {
  for (f in c("model_params_reference", "validate_model_params", "model_scenarios_reference", "model_fingerprint"))
    if (!exists(f, mode = "function")) stop("Stage 8: ", f, "() not found; run the setup of code/0. master.R first.", call. = FALSE)
  if (!name %in% names(dsa_family_files)) stop("Stage 8: unknown family ", name, call. = FALSE)
  if (!type %in% c("parameter", "implementation", "structural/stress test"))
    stop("Stage 8: family type must be parameter, implementation or structural/stress test", call. = FALSE)
  ref <- model_params_reference(); validate_model_params(ref)
  scen <- model_scenarios_reference()
  ids <- vapply(variants, `[[`, "", "id")
  if (anyDuplicated(ids)) stop("Stage 8: duplicated variant ids in ", name, call. = FALSE)
  variants <- lapply(variants, function(v) {
    p <- ref
    for (k in names(v$set)) p <- dsa_param_set(p, k, v$set[[k]])
    p$meta <- list(config = paste0("dsa_", name, "_", v$id), description = paste0(title, ": ", v$setting),
                   basis = "model_params_reference() with the changes listed in the variant manifest (diff)",
                   changes = ref$meta$changes)
    validate_model_params(p)
    d <- dsa_param_diff(ref, p)
    if (!setequal(d$parameter, names(v$set)))
      stop("Stage 8: variant ", v$id, " changes ", paste(d$parameter, collapse = ", "), " but declares ",
           paste(names(v$set), collapse = ", "), call. = FALSE)
    sections <- unique(sub("\\$.*$", "", d$parameter))
    if (length(setdiff(sections, c(names(dsa_int_of_section), "bp_evidence"))))
      stop("Stage 8: variant ", v$id, " changes a section that is not an intervention setting", call. = FALSE)
    hit <- unname(dsa_int_of_section[intersect(sections, names(dsa_int_of_section))])
    affected <- names(scen)[vapply(scen, function(ints) any(hit %in% ints) ||
                                     ("bp_evidence" %in% sections && all(c("antihypertensive", "sodium") %in% ints)), logical(1))]
    if (!all(v$runs %in% names(scen)) || !"all_four" %in% v$runs || !all(v$runs %in% affected))
      stop("Stage 8: variant ", v$id, " must run all_four and only scenarios its changes affect (", paste(affected, collapse = ", "), ")",
           call. = FALSE)
    c(v, list(params = p, diff = d, affected = affected, fingerprint = model_fingerprint(p)))
  })
  names(variants) <- ids
  list(name = name, file = file, title = title, type = type, description = description, variants = variants,
       check = check, static_check = static_check, reference_fingerprint = model_fingerprint(ref))
}

#...........................................................
# Paths, provenance and prerequisites ----
#...........................................................

dsa_family_paths <- function(name, pilot = FALSE) {
  if (!name %in% c(names(dsa_family_files), "engine_check")) stop("Stage 8: unknown family ", name, call. = FALSE)
  root <- paste0(wd_outp, "uncertainty/dsa/")
  dir  <- paste0(root, if (pilot) "pilot/" else "", name, "/")
  nd <- tolower(gsub("/+", "/", dir)); nr <- tolower(gsub("/+", "/", root))
  if (!startsWith(nd, nr) || grepl("\\.\\.", dir)) stop("Stage 8: unsafe output folder ", dir, call. = FALSE)
  list(root = root, dir = dir, spec = paste0(dir, "family_spec.rds"), manifest = paste0(dir, "family_manifest.rds"),
       log = paste0(dir, "family_run.log"), workers_log = paste0(dir, "family_workers.log"),
       engine_manifest = paste0(dir, "engine_check_manifest.rds"),
       engine_out = paste0(wd_temp, "stage8_engine_check/", if (pilot) "pilot/" else "", "out_model/"))
}
dsa_variant_paths <- function(p, id) {
  d <- paste0(p$dir, id, "/")
  list(dir = d, out_model = paste0(d, "out_model/"), manifest = paste0(d, "variant_manifest.rds"), aggregates = paste0(d, "aggregates.rds"))
}

# Is the current model code the production code, or shown to reproduce it (engine check)?
dsa_engine_equivalence <- function(mrm) {
  cur <- setNames(dsa_md5(paste0(wd_code, dsa_model_files)), names(dsa_model_files))
  prod <- c(runner = mrm$runner_md5 %||% NA_character_, engine = mrm$engine_md5 %||% NA_character_, params = mrm$params_md5 %||% NA_character_)
  fp_ok <- identical(model_fingerprint(model_params_reference()), mrm$params_fingerprint)
  if (identical(unname(cur), unname(prod)) && fp_ok)
    return(list(ok = TRUE, how = "identical code", code_md5 = cur, record = NULL))
  f <- paste0(wd_outp, "uncertainty/dsa/engine_check/engine_check_manifest.rds")
  if (!file.exists(f)) return(list(ok = FALSE, how = "model code differs from production and no engine check record exists",
                                   code_md5 = cur, record = NULL))
  m <- readRDS(f)
  ok <- identical(m$status, "complete") && !isTRUE(m$pilot) && identical(unname(m$code_md5[names(cur)]), unname(cur)) &&
    identical(m$production$run_id, mrm$run_id) && identical(m$reference_fingerprint, mrm$params_fingerprint) && fp_ok &&
    identical(unname(cur[["runner"]]), unname(prod[["runner"]]))
  list(ok = ok, how = if (ok) "engine check" else "the engine check record does not match the current model code or production run",
       code_md5 = cur, record = if (ok) c(list(file = dsa_norm(f), md5 = dsa_md5(f)), m[c("run_id", "completed", "code_md5", "n_countries",
                                                                                          "n_identical_files", "n_identical_content", "fingerprints")]) else NULL)
}

dsa_family_code_files <- function(fam_file = NULL) {
  paste0(wd_code, c("0. master.R", "8. run_sensitivity.R", "8.0_sensitivity_helpers.R", fam_file, "6. build_baseline.R",
                    unname(dsa_model_files), "functions_review_6_100.R"))
}

# Production state every family and the engine check rely on. need_equivalence = FALSE for the engine check.
dsa_family_prerequisites <- function(label, countries, need_equivalence = TRUE) {
  pilot <- !is.null(countries)
  stopx <- function(...) stop("Stage 8 (", label, "): ", ..., call. = FALSE)
  cal_file <- file.path(cal_config$diag_dir, "calibration_settings.rds")
  if (!file.exists(cal_file)) stopx("no stage-5 calibration settings at ", cal_file)
  cal <- readRDS(cal_file)
  if (isTRUE(cal$pilot)) stopx("the saved calibration is a pilot run")
  chunks <- sort(list.files(cal_config$out_dir, pattern = paste0("^", cal_config$out_stub, "[0-9]+\\.rds$")))
  if (!length(chunks) || !setequal(chunks, cal$out_files)) stopx("calibrated chunks on disk differ from calibration run ", cal$run_id)
  mrm_file <- paste0(wd_outp, "out_model/model_run_manifest.rds")
  if (!file.exists(mrm_file)) stopx("no production model run manifest at ", mrm_file)
  mrm <- readRDS(mrm_file)
  if (!identical(mrm$status, "complete") || !all(mrm$files$written_this_run)) stopx("the production model run is not complete")
  if (!identical(mrm$baseline$calibration_run_id, cal$run_id)) stopx("the production run used another calibration run")
  prod_files <- paste0(wd_outp, "out_model/", mrm$files$file)
  if (!all(file.exists(prod_files))) stopx("production country files are missing")
  # Production switches: the families keep the production baseline.
  sw <- mget(trend_switch_names, envir = globalenv())
  b <- mrm$baseline
  if (!identical(list(sw$mortality_trend_method, sw$run_bgmx_trend, sw$run_CF_trend, sw$run_CF_trend_80, sw$run_CF_trend_ihme,
                      get("trend_config", envir = globalenv())$cf_share),
                 list(b$trend_method, b$run_bgmx_trend, b$run_CF_trend, b$run_CF_trend_80, b$run_CF_trend_ihme, b$cf_share)))
    stopx("the master's trend switches differ from those of the production run")
  if (!identical(mrm$params_fingerprint, model_fingerprint(model_params_reference())))
    stopx("model_params_reference() differs from the parameters of the production run")
  cur_runner <- dsa_md5(paste0(wd_code, dsa_model_files[["runner"]]))
  if (!identical(cur_runner, mrm$runner_md5)) stopx("the stage-7 runner differs from the production run's")
  eq <- dsa_engine_equivalence(mrm)
  if (need_equivalence && !eq$ok && !pilot) stopx(eq$how, "; run: Rscript \"code/0. master.R\" 8 \"--dsa=engine_check\"")
  if (need_equivalence && !eq$ok && pilot) warning("Stage 8 pilot (", label, "): ", eq$how, call. = FALSE)
  # Intervention inputs: those of the production run.
  pth <- model_input_paths(wd, wd_code, wd_data, wd_raw)
  pin <- unlist(pth[setdiff(names(pth), c("engine", "params"))])
  in_md5 <- setNames(dsa_md5(pin), names(pin))
  if (!identical(in_md5[names(mrm$model_input_md5)], mrm$model_input_md5)) stopx("intervention inputs differ from the production run's")
  trend_files <- dsa_trend_files(sw); inputs <- dsa_input_files()
  miss <- c(trend_files, inputs)[!file.exists(c(trend_files, inputs))]
  if (length(miss)) stopx("missing inputs:\n  ", paste(miss, collapse = "\n  "))
  prod_started <- as.POSIXct(substr(mrm$started, 1, 19), format = "%Y-%m-%d %H:%M:%S")
  dep <- c(trend_files, inputs, paste0(wd_code, c("6. build_baseline.R", dsa_model_files[["runner"]], "functions_review_6_100.R")))
  newer <- dep[file.mtime(dep) >= prod_started]
  if (length(newer) && !pilot) stopx("inputs or stage-6 code changed after the production run started:\n  ", paste(newer, collapse = "\n  "))
  prod_countries <- sort(sub("^model_output_part_(.+)\\.rds$", "\\1", mrm$files$file))
  if (pilot && length(setdiff(countries, prod_countries))) stopx("pilot countries not in the production run: ", paste(setdiff(countries, prod_countries), collapse = ", "))
  list(calibration_run_id = cal$run_id, trend_files = trend_files, inputs = inputs, switches = sw,
       expected = if (pilot) sort(unique(countries)) else prod_countries, engine = eq,
       production = list(manifest = dsa_norm(mrm_file), manifest_md5 = dsa_md5(mrm_file), run_id = mrm$run_id, started = mrm$started,
                         runner_md5 = mrm$runner_md5, engine_md5 = mrm$engine_md5, params_md5 = mrm$params_md5,
                         params_fingerprint = mrm$params_fingerprint, baseline_id = mrm$baseline$baseline_id,
                         calibration_run_id = mrm$baseline$calibration_run_id, model_input_md5 = mrm$model_input_md5,
                         countries = prod_countries, files = mrm$files[, .(file, md5)]))
}

# Removes this family's (or the named variants') previous outputs; only inside its own folder.
dsa_family_clear <- function(p, variant_ids = NULL) {
  pat <- "^(model_output_part_.+\\.rds|log_.+\\.txt|variant_manifest\\.rds|aggregates\\.rds)$"
  old <- if (is.null(variant_ids)) list.files(p$dir, pattern = pat, recursive = TRUE, full.names = TRUE) else
    unlist(lapply(variant_ids, function(v) list.files(dsa_variant_paths(p, v)$dir, pattern = pat, recursive = TRUE, full.names = TRUE)))
  old <- c(old, list.files(p$dir, pattern = "^family_(spec|manifest)\\.rds$|^family_(run|workers)\\.log$|^engine_check_manifest\\.rds$",
                           full.names = TRUE))
  if (length(old)) {
    if (!all(startsWith(tolower(dsa_norm(old)), paste0(tolower(dsa_norm(p$dir)), "/"))))
      stop("Stage 8: refusing to remove files outside ", p$dir, call. = FALSE)
    if (!all(file.remove(old))) stop("Stage 8: could not remove the previous outputs in ", p$dir, call. = FALSE)
    cat(sprintf("Stage 8: removed %d previous output file(s) from %s\n", length(old), p$dir))
  }
  dir.create(p$dir, recursive = TRUE, showWarnings = FALSE)
  invisible(length(old))
}

# Spec handed to a child process (family or engine check).
dsa_child_spec <- function(kind, label, p, pre, countries, workers, code_files, extra = list()) {
  c(list(kind = kind, label = label, pilot = !is.null(countries), countries = countries, expected_countries = pre$expected,
         workers = workers, paths = p, globals = mget(dsa_global_names, envir = globalenv()), switches = pre$switches,
         trend_config = get("trend_config", envir = globalenv()), packages = rev(.packages()), lib_paths = .libPaths(),
         calibration_run_id = pre$calibration_run_id, production = pre$production, engine = pre$engine[c("ok", "how", "code_md5", "record")],
         trend_files = pre$trend_files, input_files = pre$inputs, code_files = code_files,
         md5_at_launch = list(code = dsa_file_table(code_files), inputs = dsa_file_table(pre$inputs), trends = dsa_file_table(pre$trend_files)),
         reporting_window = dsa_reporting_window, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z")), extra)
}

dsa_launch_child <- function(flag, spec_file, log_file, label) {
  t0 <- Sys.time()
  exit <- system2(dsa_rscript(), c(dsa_quote(paste0(wd_code, "8.0_sensitivity_helpers.R")), flag, dsa_quote(spec_file)),
                  stdout = log_file, stderr = log_file)
  cat(sprintf("Stage 8: %s child process finished with exit status %s after %.1f min\n", label, exit,
              as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  if (exit != 0 && file.exists(log_file)) { cat("---- last lines of", log_file, "----\n"); cat(tail(readLines(log_file, warn = FALSE), 25), sep = "\n") }
  exit
}

#...........................................................
# Parent side: run, check, entry point ----
#...........................................................

# Runs a family (all variants, or `variants`) in a fresh R process. Pilot: countries = c(...) runs all eight
# scenarios per variant (plus pilot-only check variants) and compares BAU and unaffected scenarios with production.
dsa_family_run <- function(fam, countries = NULL, workers = dsa_default_workers, variants = NULL) {
  dsa_require_master()
  old_wd <- getwd(); on.exit(setwd(old_wd), add = TRUE)
  pilot <- !is.null(countries)
  p <- dsa_family_paths(fam$name, pilot)
  pre <- dsa_family_prerequisites(fam$name, countries)
  workers <- as.integer(workers)
  if (length(workers) != 1L || is.na(workers) || workers < 1L) stop("Stage 8: workers must be a positive integer.", call. = FALSE)
  all_ids <- names(fam$variants)
  report_ids <- all_ids[!vapply(fam$variants, `[[`, TRUE, "pilot_only")]
  run_ids <- if (is.null(variants)) (if (pilot) all_ids else report_ids) else variants
  if (length(setdiff(run_ids, all_ids))) stop("Stage 8: unknown variants ", paste(setdiff(run_ids, all_ids), collapse = ", "), call. = FALSE)
  if (!pilot && any(vapply(fam$variants[run_ids], `[[`, TRUE, "pilot_only"))) stop("Stage 8: pilot-only variants run only in a pilot", call. = FALSE)
  # Code files must not change while it runs; the child re-checks them at the end.
  if (!file.exists(paste0(wd_code, fam$file))) stop("Stage 8: family file ", fam$file, " not found", call. = FALSE)
  cat(sprintf("\n==== Stage 8 family: %s%s (%s) ====\n%s\nVariants: %s\nOutput: %s\n", fam$name, if (pilot) " [pilot]" else "",
              fam$type, fam$title, paste(run_ids, collapse = ", "), p$dir))
  snap0 <- dsa_snapshot(c(pre$inputs, pre$trend_files))
  dsa_family_clear(p, if (is.null(variants)) NULL else run_ids)
  code_files <- dsa_family_code_files(fam$file)
  spec <- dsa_child_spec("family", fam$name, p, pre, countries, workers, code_files,
                         list(family = fam, run_variants = run_ids, report_variants = report_ids))
  saveRDS(spec, p$spec)
  exit <- dsa_launch_child("--dsa-family-child", p$spec, p$log, fam$name)
  changed <- dsa_compare_snapshots(snap0, dsa_snapshot(c(pre$inputs, pre$trend_files)))
  if (nrow(changed)) { print(changed); stop("Stage 8 (", fam$name, "): production outputs or inputs changed during the run.", call. = FALSE) }
  cat("Stage 8: production outputs and inputs unchanged (", nrow(snap0), " files hashed before and after)\n", sep = "")
  res <- dsa_family_check(fam$name, pilot = pilot)
  if (exit != 0) res[, status := ifelse(status %in% c("complete", "pilot"), status, "failed")]
  res
}

# Re-checks a finished family (no rerun): manifests, provenance against the current production run and
# engine check, md5 of every country file and aggregate. One row per variant.
dsa_family_check <- function(name, pilot = FALSE) {
  p <- dsa_family_paths(name, pilot)
  if (!file.exists(p$manifest)) return(data.table(family = name, variant = NA_character_, status = "missing", detail = paste("no manifest in", p$dir)))
  fm <- readRDS(p$manifest)
  mrm <- readRDS(paste0(wd_outp, "out_model/model_run_manifest.rds"))
  ok_status <- if (pilot) "pilot" else "complete"
  rbindlist(lapply(fm$variant_ids, function(id) {
    vp <- dsa_variant_paths(p, id)
    row <- data.table(family = name, variant = id, status = "missing", run_id = NA_character_, countries = 0L,
                      all_four_deaths_M = NA_real_, all_four_dd_M = NA_real_, all_four_change_M = NA_real_, detail = "")
    if (!file.exists(vp$manifest)) { row[, detail := "no variant manifest"]; return(row) }
    m <- readRDS(vp$manifest)
    row[, `:=`(status = m$status, run_id = m$run_id %||% NA_character_)]
    why <- character(0)
    if (!identical(m$status, ok_status))
      why <- c(why, paste("status", m$status), m$error, if (!is.null(m$validation)) m$validation$checks[passed == FALSE, check])
    if (!identical(m$production$run_id, mrm$run_id)) why <- c(why, "production run changed since")
    if (!pilot && !identical(m$engine$how, "identical code") &&
        !identical(m$engine$record$md5, dsa_engine_equivalence(mrm)$record$md5)) why <- c(why, "engine check record changed or no longer matches")
    if (length(m$files$file)) {
      f <- paste0(vp$out_model, m$files$file)
      ok <- file.exists(f); ok[ok] <- dsa_md5(f[ok]) == m$files$md5[ok]
      if (!all(ok)) why <- c(why, sprintf("%d country file(s) missing or changed", sum(!ok)))
    }
    if (!file.exists(vp$aggregates) || !identical(dsa_md5(vp$aggregates), m$aggregates$md5)) why <- c(why, "aggregates missing or changed")
    s <- m$summary[scenario == "all_four"]
    row[, `:=`(countries = length(m$countries), all_four_deaths_M = if (nrow(s)) s$deaths / 1e6 else NA_real_,
               all_four_dd_M = if (nrow(s)) s$dd / 1e6 else NA_real_, all_four_change_M = if (nrow(s)) s$change / 1e6 else NA_real_)]
    if (length(why)) row[, `:=`(status = if (status %in% c("complete", "pilot")) "failed" else status, detail = paste(unique(why), collapse = "; "))]
    else row[, detail := "files and provenance match"]
    row
  }))
}

# What a subfile does when sourced: run the family unless options(rtsl.dsa_define_only = TRUE).
# Pilot and workers from Rscript arguments (--dsa-pilot=A,B, --dsa-workers=n, --dsa-variants=a,b) or
# options(rtsl.dsa_pilot, rtsl.dsa_workers, rtsl.dsa_variants).
dsa_family_main <- function(fam) {
  if (isTRUE(getOption("rtsl.dsa_define_only"))) return(invisible(NULL))
  a <- commandArgs(trailingOnly = TRUE)
  arg <- function(n) { f <- grep(paste0("^--", n, "="), a, value = TRUE)
    if (length(f)) trimws(unlist(strsplit(sub(paste0("^--", n, "="), "", f), ","))) else NULL }
  pilot <- arg("dsa-pilot") %||% getOption("rtsl.dsa_pilot")
  if (identical(pilot, "default")) pilot <- dsa_family_pilot_countries
  workers <- as.integer(arg("dsa-workers") %||% getOption("rtsl.dsa_workers") %||% dsa_default_workers)
  variants <- arg("dsa-variants") %||% getOption("rtsl.dsa_variants")
  res <- dsa_family_run(fam, countries = pilot, workers = workers, variants = variants)
  print(res)
  ok_status <- if (is.null(pilot)) "complete" else "pilot"
  if (any(res$status != ok_status)) stop("Stage 8 family ", fam$name, ": not every variant completed and validated", call. = FALSE)
  invisible(res)
}

# Reference equivalence of the current engine and parameter files: all countries, all eight scenarios,
# reference parameters, compared file by file with the production run. Outputs go to temp/ and are
# removed when every file matches (keep = TRUE keeps them). Pilot: countries = c(...).
run_dsa_engine_check <- function(countries = NULL, workers = dsa_default_workers, keep = FALSE) {
  dsa_require_master()
  old_wd <- getwd(); on.exit(setwd(old_wd), add = TRUE)
  p <- dsa_family_paths("engine_check", !is.null(countries))
  pre <- dsa_family_prerequisites("engine_check", countries, need_equivalence = FALSE)
  cat(sprintf("\n==== Stage 8: engine check%s ====\nEngine %s, parameters %s; production run %s\n",
              if (is.null(countries)) "" else " [pilot]", pre$engine$code_md5[["engine"]], pre$engine$code_md5[["params"]], pre$production$run_id))
  snap0 <- dsa_snapshot(c(pre$inputs, pre$trend_files))
  dsa_family_clear(p)
  old <- list.files(p$engine_out, pattern = "^(model_output_part_.+\\.rds|log_.+\\.txt)$", full.names = TRUE)
  if (length(old)) file.remove(old)
  code_files <- dsa_family_code_files()
  spec <- dsa_child_spec("engine_check", "engine_check", p, pre, countries, as.integer(workers), code_files, list(keep = keep))
  saveRDS(spec, p$spec)
  exit <- dsa_launch_child("--dsa-engine-child", p$spec, p$log, "engine check")
  changed <- dsa_compare_snapshots(snap0, dsa_snapshot(c(pre$inputs, pre$trend_files)))
  if (nrow(changed)) { print(changed); stop("Stage 8 (engine check): production outputs or inputs changed during the run.", call. = FALSE) }
  if (!file.exists(p$engine_manifest)) stop("Stage 8: the engine check wrote no manifest; see ", p$log, call. = FALSE)
  m <- readRDS(p$engine_manifest)
  res <- data.table(check = "engine check", status = m$status, run_id = m$run_id %||% NA_character_, countries = m$n_countries %||% NA_integer_,
                    identical_files = m$n_identical_files %||% NA_integer_, identical_content = m$n_identical_content %||% NA_integer_,
                    detail = paste(m$error %||% "", paste(m$checks[passed == FALSE, check], collapse = "; ")))
  print(res)
  if (exit != 0 || !res$status %in% c("complete", "pilot")) stop("Stage 8: the engine check failed; see ", p$log, call. = FALSE)
  invisible(res)
}

#...........................................................
# Child side: families and the engine check ----
#...........................................................

# Packages, globals, production switches and working directory, as dsa_child_run() does.
dsa_child_env <- function(spec) {
  .libPaths(spec$lib_paths)
  for (pk in spec$packages) suppressPackageStartupMessages(library(pk, character.only = TRUE))
  ge <- globalenv()
  list2env(spec$globals, envir = ge)
  list2env(spec$switches, envir = ge)
  assign("trend_config", spec$trend_config, envir = ge)
  assign("wd_outp", spec$paths$dir, envir = ge)
  setwd(spec$globals$wd_code)
  source(paste0(spec$globals$wd_code, "functions_review_6_100.R"))
  invisible(ge)
}

# Stage 6 with the production switches; the baseline must be the production run's.
dsa_child_baseline <- function(spec) {
  wc <- spec$globals$wd_code
  source(paste0(wc, "6. build_baseline.R"))
  bs <- get("baseline_settings", envir = globalenv())
  mrm <- readRDS(spec$production$manifest)
  if (!identical(mrm$run_id, spec$production$run_id)) stop("the production run changed after launch")
  sig <- function(b) list(b$trend_method, b$cf_share, b$run_bgmx_trend, b$run_CF_trend, b$run_CF_trend_80, b$run_CF_trend_ihme,
                          b$calibration_run_id, b$trend_run_id, as.data.frame(b$trend_files[, .(file, md5)]), b$stage7_first_year,
                          b$n_locations, sub("^.*-", "", b$baseline_id))
  if (!identical(sig(bs), sig(mrm$baseline))) stop("the stage-6 baseline differs from the production run's (settings, trend files or calibration)")
  source(paste0(wc, "7.0_model_engine.R")); source(paste0(wc, "7.1_model_params.R"))
  now <- dsa_md5(spec$md5_at_launch$code$path)
  if (!identical(now, spec$md5_at_launch$code$md5)) stop("code files changed after launch")
  params0 <- model_params_reference()
  if (!identical(params0$model$first_year, as.integer(get("stage7_first_year", envir = globalenv()))))
    stop("params$model$first_year differs from stage7_first_year")
  inputs <- load_model_inputs(model_input_paths(spec$globals$wd, wc, spec$globals$wd_data, spec$globals$wd_raw))
  im <- inputs$provenance$files[!input %in% c("engine", "params")]
  if (!identical(setNames(im$md5, im$input)[names(spec$production$model_input_md5)], spec$production$model_input_md5))
    stop("intervention inputs differ from the production run's")
  ge <- globalenv()
  di <- get("data.in", envir = ge)
  countries <- model_countries(di, params0)
  if (!setequal(countries, spec$production$countries)) stop("stage-6 countries differ from the production run's")
  fp <- list(b_rates = dsa_fingerprint(get("b_rates", envir = ge), c("location", "year", "sex", "age", "cause")),
             data_in = dsa_fingerprint(di), inc = dsa_fingerprint(get("inc", envir = ge)))
  if (spec$pilot) { assign("data.in", di[location %in% spec$countries], envir = ge); countries <- intersect(countries, spec$countries) }
  if (!setequal(countries, spec$expected_countries)) stop("countries to run differ from the expected set")
  list(bs = bs, inputs = inputs, countries = sort(countries), fingerprints = fp, params0 = params0)
}

# Content fingerprints (sorted rows, plain columns): data.table's secondary indices, which subsetting adds
# as attributes, are not content and are left out.
dsa_input_fingerprints <- function(inputs) {
  ge <- globalenv()
  list(b_rates = dsa_fingerprint(get("b_rates", envir = ge), c("location", "year", "sex", "age", "cause")),
       data_in = dsa_fingerprint(get("data.in", envir = ge)), inc = dsa_fingerprint(get("inc", envir = ge)),
       inputs = vapply(setdiff(names(inputs), "provenance"), function(k)
         if (is.data.frame(inputs[[k]])) dsa_fingerprint(inputs[[k]]) else model_fingerprint(inputs[[k]]), ""))
}

dsa_baseline_record <- function(bs) bs[c("built", "baseline_id", "calibration_run_id", "trend_method", "cf_share", "cf_source", "run_bgmx_trend",
                                         "run_CF_trend", "run_CF_trend_80", "run_CF_trend_ihme", "trend_files", "trend_run_id", "n_locations", "years")]

dsa_chk <- function(check, passed, n = NA_integer_, max_dev = NA_real_, detail = "")
  data.table(check = check, passed = isTRUE(passed), n = as.integer(n), max_dev = as.numeric(max_dev), detail = as.character(detail))

# Effect ratios and deaths of one scenario of a variant against a production scenario, matched by stratum.
dsa_eff_join <- function(out, ref, s_out, s_ref = s_out) {
  merge(out[scenario == s_out, .(cause, sex, age, year, eff_ir, eff_cf, dead)],
        ref[scenario == s_ref, .(cause, sex, age, year, ref_eff_ir = eff_ir, ref_eff_cf = eff_cf, ref_dead = dead)],
        by = c("cause", "sex", "age", "year"))
}

# Generic checks of one country file of a variant, its aggregates, and (pilot) identity of the scenarios
# the variant cannot change with the production file.
dsa_family_file_check <- function(out, ref, country, v, scen_run, pilot, years) {
  keys <- c("scenario", "cause", "sex", "age", "year")
  row <- data.table(variant = v$id, country = country, rows = nrow(out), cols_ok = all(dsa_mo_cols %in% names(out)), location_ok = NA,
                    scen_ok = NA, grid_ok = NA, nonfinite = NA_integer_, negative = NA_integer_, negative_preexisting = NA_integer_,
                    eff_min = NA_real_, eff_max = NA_real_, shared_dev = NA_real_, unaffected_identical = NA, max_abs_dead_change = NA_real_)
  if (!row$cols_ok) return(list(row = row, agg = NULL))
  n_grid <- 4L * 2L * length(20:95) * length(years)
  fin <- Reduce(`&`, lapply(dsa_state_cols, function(cn) is.finite(out[[cn]])))
  lab_ok <- all(vapply(names(scen_run), function(s) identical(unique(out[scenario == s, intervention]), unique(ref[scenario == s, intervention])), TRUE))
  row[, `:=`(
    location_ok = identical(unique(out$location), country),
    scen_ok = setequal(unique(out$scenario), names(scen_run)) && lab_ok,
    grid_ok = out[, .N, by = scenario][, all(N == n_grid)] && !anyDuplicated(out, by = keys) &&
      setequal(unique(out$cause), c("ihd", "istroke", "hstroke", "hhd")) && setequal(unique(out$sex), c("Female", "Male")) &&
      setequal(unique(out$age), 20:95) && setequal(unique(out$year), years),
    nonfinite = sum(!fin),
    eff_min = min(out$eff_ir, out$eff_cf), eff_max = max(out$eff_ir, out$eff_cf),
    shared_dev = out[, .(d = max(abs(pop - pop[1])) / max(pop[1], 1) + max(abs(all.mx - all.mx[1])) / max(all.mx[1], 1e-9)),
                     by = .(scenario, sex, age, year)][, max(d)])]
  # Negative states. The production run has a few in the 2017 seed year (well = Nx * (1 - PREVt0 - BG.mx) < 0 at
  # ages 93-95 for IHD in three countries) and in the 2018 new cases they produce, identically in every scenario;
  # those cohorts leave the model before 2026. Only negatives that differ from the production rows count.
  kc <- c("scenario", "cause", "sex", "age", "year", dsa_state_cols)
  negv <- out[well < 0 | sick < 0 | dead < 0 | pop < 0 | all.mx < 0 | newcases < 0, kc, with = FALSE]
  new_neg <- if (nrow(negv)) nrow(negv[!ref[, kc, with = FALSE], on = kc]) else 0L
  row[, `:=`(negative = new_neg, negative_preexisting = nrow(negv) - new_neg)]
  if (pilot) {
    same <- vapply(setdiff(names(scen_run), v$affected), function(s)
      isTRUE(all.equal(as.data.frame(out[scenario == s]), as.data.frame(ref[scenario == s]), tolerance = 0, check.attributes = FALSE)), TRUE)
    chg <- vapply(intersect(names(scen_run), v$affected), function(s) dsa_eff_join(out, ref, s)[, max(abs(dead - ref_dead))], 0)
    row[, `:=`(unaffected_identical = all(same), max_abs_dead_change = if (length(chg)) max(chg) else NA_real_)]
  }
  agg <- out[fin & year >= 2019, .(dead = sum(dead)), keyby = .(scenario, cause, sex, age_group = dsa_age_group(age), year)][, location := country]
  list(row = row, agg = agg)
}

# Family child: stage 6 once, every variant through run_model(), then one validation pass over all countries.
dsa_family_child_run <- function(spec) {
  started <- Sys.time()
  dsa_child_env(spec)
  fam <- spec$family
  cat(sprintf("Stage 8 family child: %s%s, started %s\n", fam$name, if (spec$pilot) " [pilot]" else "", format(started)))
  st <- dsa_child_baseline(spec)
  ge <- globalenv(); wc <- spec$globals$wd_code
  if (identical(spec$engine$how, "engine check") && !spec$pilot) {
    rf <- spec$engine$record$fingerprints
    if (!identical(st$fingerprints[c("b_rates", "data_in", "inc")], rf[c("b_rates", "data_in", "inc")]))
      stop("the stage-6 baseline content differs from the one the engine check validated")
  }
  fp0 <- dsa_input_fingerprints(st$inputs)
  scen_all <- model_scenarios_reference()
  years <- st$params0$model$first_year:st$params0$model$last_year
  recs <- list(); vt <- list()
  for (id in spec$run_variants) {
    v <- fam$variants[[id]]
    p <- st$params0
    for (k in names(v$set)) p <- dsa_param_set(p, k, v$set[[k]])
    p$meta <- v$params$meta
    validate_model_params(p)
    if (!identical(model_fingerprint(p), v$fingerprint)) stop("variant ", id, ": parameters rebuilt in the child differ from the spec")
    scen_run <- if (spec$pilot) scen_all else scen_all[v$runs]
    vp <- dsa_variant_paths(spec$paths, id)
    dir.create(vp$out_model, recursive = TRUE, showWarnings = FALSE)
    cat(sprintf("\n---- variant %s: %s (scenarios %s) ----\n", id, v$setting, paste(names(scen_run), collapse = ", ")))
    t0 <- Sys.time()
    recs[[id]] <- run_model(p, scen_run, st$countries, st$inputs, rates = get("b_rates", envir = ge),
                            bp = list(data_in = get("data.in", envir = ge), inc = get("inc", envir = ge)),
                            out_dir = vp$out_model, workers = spec$workers, worker_log = spec$paths$workers_log)
    vt[[id]] <- list(started = t0, completed = Sys.time(), params = p, scen_run = scen_run)
    invisible(gc(FALSE))
  }
  fp1 <- dsa_input_fingerprints(st$inputs)

  # Validation pass: each country's production file is read once and compared with every variant.
  cat("\nValidating outputs against the production files...\n")
  prod_dir <- dirname(spec$production$manifest)
  rows <- list(); fchk <- list(); refagg <- list()
  aggs <- setNames(replicate(length(spec$run_variants), list(), simplify = FALSE), spec$run_variants)
  for (cn in st$countries) {
    ref <- readRDS(file.path(prod_dir, paste0("model_output_part_", cn, ".rds"))); setDT(ref)
    refagg[[cn]] <- ref[year %in% spec$reporting_window, .(dead = sum(dead)), keyby = .(scenario, cause)]
    for (id in spec$run_variants) {
      v <- fam$variants[[id]]
      f <- paste0(dsa_variant_paths(spec$paths, id)$out_model, "model_output_part_", cn, ".rds")
      if (!file.exists(f)) { rows[[length(rows) + 1L]] <- data.table(variant = id, country = cn, rows = 0L, cols_ok = FALSE); next }
      out <- readRDS(f); setDT(out)
      r <- dsa_family_file_check(out, ref, cn, v, vt[[id]]$scen_run, spec$pilot, years)
      rows[[length(rows) + 1L]] <- r$row
      aggs[[id]][[cn]] <- r$agg
      if (is.function(fam$check)) {
        fc <- tryCatch(fam$check(v, out, ref), error = function(e) dsa_chk(paste("family check error:", conditionMessage(e)), FALSE))
        fchk[[length(fchk) + 1L]] <- fc[, `:=`(variant = id, country = cn)]
      }
      rm(out)
    }
    rm(ref)
  }
  file_log <- rbindlist(rows, fill = TRUE)
  fchk <- rbindlist(fchk, fill = TRUE)
  refagg <- rbindlist(refagg)[, .(dead = sum(dead)), keyby = .(scenario, cause)]
  code_same <- identical(dsa_md5(spec$md5_at_launch$code$path), spec$md5_at_launch$code$md5) &&
    identical(dsa_md5(spec$md5_at_launch$inputs$path), spec$md5_at_launch$inputs$md5) &&
    identical(dsa_md5(spec$md5_at_launch$trends$path), spec$md5_at_launch$trends$md5)
  bau_ref <- refagg[scenario == "baseline", sum(dead)]

  vids <- character(0)
  for (id in spec$run_variants) {
    v <- fam$variants[[id]]; vp <- dsa_variant_paths(spec$paths, id); rec <- recs[[id]]; scen_run <- vt[[id]]$scen_run
    fl <- file_log[variant == id]
    files <- list.files(vp$out_model, pattern = "^model_output_part_.+\\.rds$", full.names = TRUE)
    found <- sub("^model_output_part_(.+)\\.rds$", "\\1", basename(files))
    ftab <- data.table(file = basename(files), country = found, written_this_run = file.mtime(files) >= vt[[id]]$started,
                       mtime = format(file.mtime(files), "%Y-%m-%d %H:%M:%S"), md5 = dsa_md5(files))
    fc <- if (nrow(fchk)) fchk[variant == id] else data.table()
    fc_sum <- if (nrow(fc)) fc[, .(passed = all(passed), n = sum(n, na.rm = TRUE), max_dev = suppressWarnings(max(max_dev, na.rm = TRUE)),
                                   detail = paste(unique(c(country[!passed], detail[!passed & nzchar(detail)])), collapse = ", ")), by = check] else
      data.table(check = character(0), passed = logical(0), n = integer(0), max_dev = numeric(0), detail = character(0))
    stc <- if (is.function(fam$static_check)) tryCatch(fam$static_check(v, vt[[id]]$params, st$params0, st$inputs),
                                                       error = function(e) dsa_chk(paste("static check error:", conditionMessage(e)), FALSE)) else data.table()
    ck <- rbind(
      dsa_chk("stage-7 engine run complete (every country ran every scenario and saved)", identical(rec$status, "complete"),
              detail = paste(rec$countries[status != "ok", country], collapse = ", ")),
      dsa_chk("engine run used the variant's parameters", identical(rec$params_fingerprint, v$fingerprint)),
      dsa_chk("every expected country has one output file written by this run", setequal(found, st$countries) && all(ftab$written_this_run)),
      dsa_chk("schema, location, scenario set and labels", all(fl$cols_ok) && all(fl$location_ok) && all(fl$scen_ok)),
      dsa_chk(sprintf("complete unique grid (4 causes, 2 sexes, ages 20-95, %d-%d) per scenario", min(years), max(years)), all(fl$grid_ok)),
      dsa_chk("finite states", all(fl$nonfinite == 0), sum(fl$nonfinite)),
      dsa_chk("no negative state other than those identical in the production run", all(fl$negative == 0), sum(fl$negative),
              detail = sprintf("%d pre-existing negative cells (2017-2018 seed-year rows, identical to production) in %s",
                               sum(fl$negative_preexisting, na.rm = TRUE), paste(fl[negative_preexisting > 0, country], collapse = ", "))),
      dsa_chk("effect ratios within [0, 1]", all(fl$eff_min >= 0) && all(fl$eff_max <= 1 + 1e-9), max_dev = max(fl$eff_max)),
      dsa_chk("pop and all-cause deaths shared by the four cause models", all(fl$shared_dev < 1e-8), max_dev = max(fl$shared_dev)),
      dsa_chk("no change to b_rates, data.in, inc or the intervention inputs during the run", identical(fp0, fp1)),
      dsa_chk("code, inputs and trend files unchanged since launch", code_same),
      if (spec$pilot) dsa_chk("pilot: BAU and unaffected scenarios identical to production", all(fl$unaffected_identical),
                              max_dev = max(fl$max_abs_dead_change, na.rm = TRUE),
                              detail = paste("unaffected:", paste(setdiff(names(scen_run), v$affected), collapse = ", "))),
      fc_sum, stc, fill = TRUE)
    ok <- all(ck$passed)
    agg <- rbindlist(aggs[[id]])
    saveRDS(agg, vp$aggregates)
    tt <- agg[year %in% spec$reporting_window, .(deaths = sum(dead)), keyby = .(scenario)]
    summ <- merge(tt, refagg[, .(ref_deaths = sum(dead)), by = scenario], by = "scenario", all.x = TRUE)
    summ[, `:=`(bau = bau_ref, dd = bau_ref - deaths, dd_ref = bau_ref - ref_deaths)][, change := dd - dd_ref]
    sig <- tempfile(); saveRDS(list(fam$name, id, v$fingerprint, ftab$md5), sig)
    run_id <- paste0(format(vt[[id]]$started, "%Y%m%d-%H%M%S"), "-", substr(dsa_md5(sig), 1, 8)); unlink(sig)
    m <- list(
      family = fam$name, family_title = fam$title, type = fam$type, description = fam$description, variant = id, setting = v$setting,
      reference_value = v$reference_value, alternative_value = v$alternative_value, note = v$note, pilot_only = v$pilot_only,
      status = if (!ok) "failed" else if (spec$pilot) "pilot" else "complete", pilot = spec$pilot, run_id = run_id,
      started = format(vt[[id]]$started, "%Y-%m-%d %H:%M:%S %Z"), completed = format(vt[[id]]$completed, "%Y-%m-%d %H:%M:%S %Z"),
      minutes = as.numeric(difftime(vt[[id]]$completed, vt[[id]]$started, units = "mins")),
      params = vt[[id]]$params, params_fingerprint = v$fingerprint, reference_fingerprint = fam$reference_fingerprint,
      diff = v$diff, affected = v$affected, scenarios_run = names(scen_run), scenario_definitions = scen_run,
      countries = st$countries, expected_countries = spec$expected_countries,
      production = spec$production[c("manifest", "manifest_md5", "run_id", "started", "runner_md5", "engine_md5", "params_md5",
                                     "params_fingerprint", "baseline_id", "calibration_run_id", "model_input_md5")],
      engine = spec$engine, baseline = dsa_baseline_record(st$bs), calibration_run_id = st$bs$calibration_run_id,
      code_files = spec$md5_at_launch$code, input_files = spec$md5_at_launch$inputs, trend_files = spec$md5_at_launch$trends,
      model_inputs = rec$inputs, fingerprints = list(before = fp0, after = fp1),
      stage7 = rec[c("status", "minutes", "workers", "countries", "scenarios_fingerprint", "ettehad", "cluster_error")],
      files = ftab, aggregates = list(file = basename(vp$aggregates), md5 = dsa_md5(vp$aggregates),
                                      content = "deaths (persons) by location x scenario x cause x sex x age group (<70, 70-79, 80-89, 90+) x year, 2019-2050, finite rows"),
      units = list(deaths = "persons (sum of annual deaths)", window = spec$reporting_window, ages = "20-95+",
                   causes = c("ihd", "istroke", "hstroke", "hhd"), effect_ratios = "dimensionless"),
      summary = summ, reporting_window = spec$reporting_window, workers = spec$workers,
      validation = list(checks = ck, file_log = fl, family_checks = fc),
      session = list(R = R.version.string, packages = spec$packages))
    saveRDS(m, vp$manifest)
    cat(sprintf("Variant %s: status %s, run %s, %d files, %.1f min\n", id, m$status, run_id, nrow(ftab), m$minutes))
    print(ck[, .(check, passed, n, max_dev = signif(max_dev, 3))])
    print(summ[, .(scenario, deaths_M = round(deaths / 1e6, 3), dd_M = round(dd / 1e6, 3), dd_ref_M = round(dd_ref / 1e6, 3), change_M = round(change / 1e6, 3))])
    vids <- c(vids, id)
  }

  # Family manifest over every variant of the family (earlier runs of other variants accepted only if complete
  # and from the same production run, engine check and code).
  ids <- if (spec$pilot) spec$run_variants else spec$report_variants
  vrow <- rbindlist(lapply(ids, function(id) {
    vp <- dsa_variant_paths(spec$paths, id)
    if (!file.exists(vp$manifest)) return(data.table(variant = id, status = "missing", run_id = NA_character_, consistent = FALSE))
    m <- readRDS(vp$manifest)
    cons <- identical(m$production$run_id, spec$production$run_id) && identical(m$engine$how, spec$engine$how) &&
      identical(m$engine$record$md5, spec$engine$record$md5) &&
      identical(m$code_files[basename(path) != basename(spec$family$file), md5], spec$md5_at_launch$code[basename(path) != basename(spec$family$file), md5])
    data.table(variant = id, status = m$status, run_id = m$run_id, consistent = cons)
  }))
  fam_ok <- all(vrow$status == (if (spec$pilot) "pilot" else "complete")) && all(vrow$consistent)
  fm <- list(family = fam$name, title = fam$title, type = fam$type, description = fam$description, file = fam$file,
             status = if (!fam_ok) "failed" else if (spec$pilot) "pilot" else "complete", pilot = spec$pilot,
             started = format(started, "%Y-%m-%d %H:%M:%S %Z"), completed = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
             minutes = as.numeric(difftime(Sys.time(), started, units = "mins")), variant_ids = ids, variants = vrow,
             run_this_session = spec$run_variants, production = spec$production[c("manifest", "run_id", "params_fingerprint")],
             engine = spec$engine, baseline = dsa_baseline_record(st$bs), reference_aggregates_window = refagg,
             countries = st$countries, workers = spec$workers, session = list(R = R.version.string))
  saveRDS(fm, spec$paths$manifest)
  cat(sprintf("\nStage 8 family %s: status %s (%s), %.1f min\n", fam$name, fm$status,
              paste(sprintf("%s %s", vrow$variant, vrow$status), collapse = "; "), fm$minutes))
  if (!fam_ok) stop("family validation failed: ", paste(vrow[status != (if (spec$pilot) "pilot" else "complete") | !consistent, variant], collapse = ", "))
  invisible(fm)
}

# Engine check child: reference parameters, all scenarios, compared with the production files.
dsa_engine_child_run <- function(spec) {
  started <- Sys.time()
  dsa_child_env(spec)
  cat(sprintf("Stage 8 engine check child%s, started %s\n", if (spec$pilot) " [pilot]" else "", format(started)))
  st <- dsa_child_baseline(spec)
  ge <- globalenv()
  out_dir <- spec$paths$engine_out
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  params <- st$params0; validate_model_params(params)
  fp0 <- dsa_input_fingerprints(st$inputs)
  t0 <- Sys.time()
  rec <- run_model(params, model_scenarios_reference(), st$countries, st$inputs, rates = get("b_rates", envir = ge),
                   bp = list(data_in = get("data.in", envir = ge), inc = get("inc", envir = ge)),
                   out_dir = out_dir, workers = spec$workers, worker_log = spec$paths$workers_log)
  fp1 <- dsa_input_fingerprints(st$inputs)
  prod_dir <- dirname(spec$production$manifest)
  pf <- spec$production$files
  cmp <- rbindlist(lapply(st$countries, function(cn) {
    fn <- paste0("model_output_part_", cn, ".rds"); f <- paste0(out_dir, fn)
    if (!file.exists(f) || file.mtime(f) < t0) return(data.table(country = cn, result = "missing"))
    if (identical(dsa_md5(f), pf[file == fn, md5])) return(data.table(country = cn, result = "identical file"))
    a <- readRDS(f); b <- readRDS(file.path(prod_dir, fn))
    data.table(country = cn, result = if (isTRUE(all.equal(as.data.frame(a), as.data.frame(b), tolerance = 0, check.attributes = FALSE)))
      "identical content" else "different")
  }))
  code_same <- identical(dsa_md5(spec$md5_at_launch$code$path), spec$md5_at_launch$code$md5)
  checks <- rbind(
    dsa_chk("engine run complete", identical(rec$status, "complete")),
    dsa_chk("reference parameters (production fingerprint)", identical(rec$params_fingerprint, spec$production$params_fingerprint)),
    dsa_chk("every country identical to the production file (all eight scenarios)", all(cmp$result %in% c("identical file", "identical content")),
            n = nrow(cmp), detail = paste(cmp[!result %in% c("identical file", "identical content"), country], collapse = ", ")),
    dsa_chk("no change to b_rates, data.in, inc or the inputs during the run", identical(fp0, fp1)),
    dsa_chk("code unchanged since launch", code_same))
  ok <- all(checks$passed)
  sig <- tempfile(); saveRDS(list(spec$engine$code_md5, spec$production$run_id, cmp), sig)
  m <- list(status = if (!ok) "failed" else if (spec$pilot) "pilot" else "complete", pilot = spec$pilot,
            run_id = paste0(format(t0, "%Y%m%d-%H%M%S"), "-", substr(dsa_md5(sig), 1, 8)),
            started = format(started, "%Y-%m-%d %H:%M:%S %Z"), completed = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
            minutes = as.numeric(difftime(Sys.time(), t0, units = "mins")),
            code_md5 = spec$engine$code_md5, reference_fingerprint = rec$params_fingerprint,
            production = spec$production[c("manifest", "manifest_md5", "run_id", "runner_md5", "engine_md5", "params_md5", "params_fingerprint", "baseline_id")],
            baseline = dsa_baseline_record(st$bs), fingerprints = st$fingerprints, n_countries = nrow(cmp),
            n_identical_files = sum(cmp$result == "identical file"), n_identical_content = sum(cmp$result == "identical content"),
            comparison = cmp, checks = checks, stage7 = rec[c("status", "minutes", "workers", "countries", "ettehad", "cluster_error")],
            code_files = spec$md5_at_launch$code, input_files = spec$md5_at_launch$inputs, out_dir = dsa_norm(out_dir),
            outputs_removed = FALSE, session = list(R = R.version.string))
  if (ok && !isTRUE(spec$keep)) {
    old <- list.files(out_dir, pattern = "^(model_output_part_.+\\.rds|log_.+\\.txt)$", full.names = TRUE)
    m$outputs_removed <- all(file.remove(old))
  }
  saveRDS(m, spec$paths$engine_manifest)
  print(checks); print(cmp[, .N, by = result])
  cat(sprintf("Stage 8 engine check: status %s, run %s, %.1f min\n", m$status, m$run_id, m$minutes))
  if (!ok) stop("engine check failed: ", paste(checks[passed == FALSE, check], collapse = "; "))
  invisible(m)
}

dsa_family_child_main <- function(spec_file, engine = FALSE) {
  spec <- readRDS(spec_file)
  ok <- tryCatch({ if (engine) dsa_engine_child_run(spec) else dsa_family_child_run(spec); TRUE }, error = function(e) {
    cat("Stage 8 child ERROR:", conditionMessage(e), "\n")
    f <- if (engine) spec$paths$engine_manifest else spec$paths$manifest
    if (!file.exists(f) || !identical(readRDS(f)$status, "failed"))
      saveRDS(list(status = "failed", pilot = spec$pilot, error = conditionMessage(e), label = spec$label,
                   variant_ids = spec$run_variants, completed = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z")), f)
    FALSE
  })
  quit(save = "no", status = if (ok) 0L else 1L)
}

# Entry point of the child processes: Rscript "code/8.0_sensitivity_helpers.R" --dsa-child <spec.rds>
# (trend analysis), --dsa-family-child <spec.rds> (family) or --dsa-engine-child <spec.rds> (engine check).
local({
  a <- commandArgs(trailingOnly = TRUE)
  # No package is attached here: the child functions attach the parent's packages in its order.
  if (length(a) == 2L && identical(a[1], "--dsa-child")) dsa_child_main(a[2])
  if (length(a) == 2L && identical(a[1], "--dsa-family-child")) dsa_family_child_main(a[2])
  if (length(a) == 2L && identical(a[1], "--dsa-engine-child")) dsa_family_child_main(a[2], engine = TRUE)
})
