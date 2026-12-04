#===============================================================================
# code/8.8_sensitivity_implementation_delay.R  --  Stage 8, intervention family "implementation_delay" (E)
#-------------------------------------------------------------------------------
# Separate five-year implementation delays (three variants):
#   hypertension: target reached in 2045 instead of 2040 (start 2026, target 50% and linear shape kept;
#                 slower annual increments)
#   sodium:       full 30% reduction reached in 2035 instead of 2030 (start 2026, linear)
#   TFA:          the incremental policy acts from 2033 instead of 2028 (reference year read from
#                 model_params_reference()); existing policies, in the intake input and in BAU, are not moved
# Other interventions unchanged; outcome horizon 2026-2050 unchanged; no statin delay.
# Reported: the affected standalone intervention and the package, against the production BAU.
# Run from the repository root in a fresh R session (sourcing runs the family):
#   Rscript -e "source('code/8.8_sensitivity_implementation_delay.R')"
#   Rscript "code/8.8_sensitivity_implementation_delay.R" --dsa-pilot=default
#   Rscript "code/0. master.R" 8 "--dsa=implementation_delay"
# options(rtsl.dsa_define_only = TRUE) before source() only defines dsa_family_implementation_delay.
#===============================================================================

if (!exists("dsa_family", mode = "function")) {
  if (!exists("check_trend_settings", mode = "function")) { options(rtsl.setup_only = TRUE); source("code/0. master.R") }
  source(paste0(wd_code, "8.0_sensitivity_helpers.R"))
}

dsa_family_implementation_delay <- local({
  r <- model_params_reference()
  if (!identical(r$hypertension$target_year, 2040L) || !identical(r$sodium$target_year, 2030L) || !identical(r$tfa$start_year, 2028L))
    stop("Stage 8 (implementation_delay): the reference years are not 2040 / 2030 / 2028; review this family before running it", call. = FALSE)
  d5 <- function(x) as.integer(x + 5L)
  dsa_family(
    name  = "implementation_delay",
    file  = "8.8_sensitivity_implementation_delay.R",
    title = "Five-year implementation delays",
    type  = "implementation",
    description = paste(
      "One intervention at a time: hypertension control reaches its target five years later (2045), sodium its full",
      "reduction five years later (2035), with the same start year, target and linear shape; the incremental TFA policy",
      "acts five years later (2033); existing TFA policies, other interventions and the 2026-2050 horizon unchanged."),
    variants = list(
      dsa_variant("htn_delay5", "Hypertension control target year delayed by five years",
                  setNames(list(d5(r$hypertension$target_year)), "hypertension$target_year"), c("bp_only", "all_four"),
                  as.character(r$hypertension$target_year), as.character(d5(r$hypertension$target_year))),
      dsa_variant("sodium_delay5", "Sodium reduction target year delayed by five years",
                  setNames(list(d5(r$sodium$target_year)), "sodium$target_year"), c("sodium_only", "all_four"),
                  as.character(r$sodium$target_year), as.character(d5(r$sodium$target_year))),
      dsa_variant("tfa_delay5", "Incremental TFA policy delayed by five years",
                  setNames(list(d5(r$tfa$start_year)), "tfa$start_year"), c("tfa_only", "all_four"),
                  as.character(r$tfa$start_year), as.character(d5(r$tfa$start_year)))),
    static_check = function(v, p, ref_params, inputs) {
      s <- sub("\\$.*$", "", names(v$set)); f <- sub("^.*\\$", "", names(v$set))
      rbind(
        dsa_chk("only the delayed year changes (start year, target, shape and achievement kept)",
                identical(p[[s]][setdiff(names(p[[s]]), f)], ref_params[[s]][setdiff(names(ref_params[[s]]), f)])),
        dsa_chk("delay of exactly five years", p[[s]][[f]] - ref_params[[s]][[f]] == 5L),
        dsa_chk("outcome horizon unchanged (model years and reporting window)", identical(p$model, ref_params$model)),
        dsa_chk("delayed year within the projection", p[[s]][[f]] <= p$model$last_year))
    },
    check = function(v, out, ref) {
      s <- sub("\\$.*$", "", names(v$set)); q <- v$params[[s]]
      j <- dsa_eff_join(out, ref, c(hypertension = "bp_only", sodium = "sodium_only", tfa = "tfa_only")[[s]])
      dev <- function(d) if (nrow(d)) max(abs(d$eff_ir - d$ref_eff_ir), abs(d$eff_cf - d$ref_eff_cf)) else 0
      if (s == "tfa") {
        pre <- j[year < q$start_year]; post <- j[year >= q$start_year]
        return(rbind(
          dsa_chk(sprintf("no incremental TFA effect before %d", q$start_year), all(pre$eff_ir == 1 & pre$eff_cf == 1), nrow(pre)),
          dsa_chk(sprintf("TFA effect identical to the reference from %d", q$start_year), dev(post) == 0, nrow(post), dev(post))))
      }
      pre <- j[year < q$start_year]; mid <- j[year >= q$start_year & year < q$target_year]; post <- j[year >= q$target_year]
      rbind(
        dsa_chk("identical to the reference before the start year", dev(pre) == 0, nrow(pre), dev(pre)),
        dsa_chk(sprintf("same endpoint: equal to the reference from %d", q$target_year), dev(post) < 1e-12, nrow(post), dev(post)),
        dsa_chk("slower scale-up: incidence ratios at or above the reference before the new target year",
                all(mid$eff_ir >= mid$ref_eff_ir - 1e-12), nrow(mid), max(mid$ref_eff_ir - mid$eff_ir)))
    })
})

run_dsa_implementation_delay <- function(countries = NULL, workers = dsa_default_workers, variants = NULL)
  dsa_family_run(dsa_family_implementation_delay, countries = countries, workers = workers, variants = variants)

dsa_family_main(dsa_family_implementation_delay)
