# Legacy results: 2026-11-23 production configuration (secondary statin adherence 0.664)

Superseded on 2026-11-30 by the corrected reference (primary adherence 0.575, secondary 0.644;
Basios et al. 2025, doi:10.1093/eurjpc/zwaf769). Not current results: do not read for manuscript numbers.

- `out_model/`: production run 20261123-191232-7e0f6eae (runner md5 f4776e8bb7998affd7a6d643d45549d4), 190 countries x 8 scenarios,
  moved unchanged from `output/out_model/` (also in Git history before the corrected run).
- `dsa/out_model_<analysis>/`: stage-8 mortality-trend runs 20261124-070426-7e5c519a, 20261124-074453-7b2a7179, 20261124-082459-cbfe3641,
  and `dsa/pilot/`, moved unchanged from `output/uncertainty/dsa/`.
- `ARCHIVE_MANIFEST.rds|csv`: every file with its original path and md5 (verified after the move).

Reproduce with `model_params_legacy()` (code/7.1_model_params.R) and the stage-7 engine; the equivalence
check is recorded in dev/stage7_engine_implementation.md. The model outputs are ignored by Git here
(local .gitignore); the production files are in the Git history of output/out_model/.
