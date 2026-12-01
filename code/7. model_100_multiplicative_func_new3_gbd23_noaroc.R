#===============================================================================
# code/7. model_100_multiplicative_func_new3_gbd23_noaroc.R  --  Stage 7 runner
#-------------------------------------------------------------------------------
# Thin compatibility runner. Sourced by code/0. master.R (stage 7) and by the stage-8 child
# (code/8.0_sensitivity_helpers.R), after code/6. build_baseline.R built b_rates, data.in and
# inc in the same R session. It runs the common engine (code/7.0_model_engine.R) with the
# reference configuration (code/7.1_model_params.R) for every modelled country and the eight
# production scenarios, and writes, as before:
#   <wd_outp>out_model/model_output_part_<Country>.rds   (scenario, age, cause, sex, year, well,
#                                                         sick, newcases, dead, pop, all.mx,
#                                                         intervention, location, eff_ir, eff_cf)
#   <wd_outp>out_model/log_<Country>.txt
# It leaves in the global environment `scenarios` (the scenario list) and `stage7_run` (the
# engine's run record: status per country, parameters, fingerprints), which the master saves
# in output/out_model/model_run_manifest.rds and stage 8 in its dsa_manifest.rds.
# Workers: `stage7_workers` if set (master option --stage7-workers=<n>; stage 8 sets it from
# --dsa-workers), otherwise model_run_defaults()$workers (3). All scientific settings come from
# code/7.1_model_params.R; none is set here.
#
# Stage 6 (read only) confirms the master's stage7_first_year by matching this expression:
#   b_rates[location == Country & year>= 2017]
# The engine reads each country as rates[location == Country & year >= params$model$first_year];
# the check below keeps params$model$first_year equal to stage7_first_year.
#===============================================================================

source(paste0(wd_code, "7.0_model_engine.R"))
source(paste0(wd_code, "7.1_model_params.R"))

local({
  need <- c("b_rates", "data.in", "inc", "wd", "wd_code", "wd_data", "wd_raw", "wd_outp", "stage7_first_year")
  miss <- need[!vapply(need, exists, logical(1), envir = globalenv())]
  if (length(miss)) stop("Stage 7 needs ", paste(miss, collapse = ", "),
                         " from code/0. master.R and stage 6 in the same R session.", call. = FALSE)
  params <- model_params_reference()
  validate_model_params(params)
  if (!identical(params$model$first_year, as.integer(stage7_first_year)))
    stop("Stage 7: params$model$first_year (", params$model$first_year, ") differs from stage7_first_year (",
         stage7_first_year, ") of code/0. master.R.", call. = FALSE)
  scenarios <- model_scenarios_reference()
  inputs    <- load_model_inputs(model_input_paths(wd, wd_code, wd_data, wd_raw))
  workers   <- if (exists("stage7_workers", envir = globalenv())) get("stage7_workers", envir = globalenv()) else
    model_run_defaults()$workers
  worker_log <- if (exists("stage7_worker_log", envir = globalenv())) get("stage7_worker_log", envir = globalenv()) else NULL
  rec <- run_model(params, scenarios, model_countries(data.in, params), inputs,
                   rates = b_rates, bp = list(data_in = data.in, inc = inc),
                   out_dir = paste0(wd_outp, "out_model/"), workers = workers, worker_log = worker_log)
  if (nrow(rec$countries[status != "ok"]))
    cat("Failed countries:", paste(rec$countries[status != "ok", country], collapse = ", "), "\n")
  assign("scenarios", scenarios, envir = globalenv())
  assign("stage7_run", rec, envir = globalenv())
})

# Release the stage-6 tables and other data frames of the session, as the earlier runner did
# (the master's manifest and stage 8 need only lists and vectors from here on).
rm(list = c(Filter(function(x) is.data.frame(get(x, envir = globalenv())), ls(globalenv())),
            intersect("bpcats", ls(globalenv()))), envir = globalenv())
invisible(gc(FALSE))
