### Summarizes which simulation settings are finished and how far along the
### unfinished ones are, using the per-trial and per-target caches that
### run/arraykernel.R leaves in the results directory.
###
### A setting is 3 trials x (number of target sets) x 2 algorithms (CML, SNL)
### target runs. A finished trial is saved as results_<row>_<trial>.rds (and
### its per-target cml_/snl_ files are removed); an unfinished trial has one
### cml_<row>_<trial>_<targets>_results.rds / snl_... file per finished target.
###
### Usage: Rscript hoffman/progress_by_setting.R <result_dir>
### e.g.:  Rscript hoffman/progress_by_setting.R "$SCRATCH/ResultsFullTargetsV2"

args <- commandArgs(trailingOnly = TRUE)
result_dir <- if (length(args) >= 1) args[1] else getwd()
setwd(result_dir)

num_trials <- 3 # must match run/arraykernel.R
sim_vals <- read.csv("sim_vals.csv", stringsAsFactors = FALSE)[, -1]
complete <- if (file.exists("completed_sims.txt")) read.table("completed_sims.txt")[, 1] else integer(0)
sim_vals$row <- seq_len(nrow(sim_vals))
sim_vals$done <- sim_vals$row %in% complete

cat("Completed", sum(sim_vals$done), "of", nrow(sim_vals), "settings.\n\n")
cat("Completed by mb_alpha (the paper's main results use mb_alpha = 0.01):\n")
print(table(mb_alpha = sim_vals$mb_alpha, done = sim_vals$done))

files <- list.files(pattern = "\\.rds$")
n_target_sets <- sapply(sim_vals$net, function(net) {
  f <- paste0("targets_", net, ".rds")
  if (file.exists(f)) length(readRDS(f)) else NA_integer_
})

todo <- sim_vals[!sim_vals$done, ]
todo$runs_total <- num_trials * n_target_sets[!sim_vals$done] * 2
todo$runs_done <- sapply(seq_len(nrow(todo)), function(i) {
  row <- todo$row[i]
  trials_done <- sum(paste0("results_", row, "_", seq_len(num_trials), ".rds") %in% files)
  partial <- sum(grepl(paste0("^(cml|snl)_", row, "_[0-9]+_.*_results\\.rds$"), files))
  trials_done * n_target_sets[todo$row[i]] * 2 + partial
})
todo$pct <- round(100 * todo$runs_done / todo$runs_total)

cat("\nUnfinished settings by network and n (count, then median % of target runs done):\n")
cnt <- with(todo, tapply(row, list(net, n), length))
pct <- with(todo, tapply(pct, list(net, n), median))
cnt[is.na(cnt)] <- 0
print(cnt)
print(pct)

out <- todo[order(todo$mb_alpha != 0.01, -todo$pct), c("row", "net", "n", "alpha", "mb_alpha", "runs_done", "runs_total", "pct")]
cat("\nUnfinished settings (mb_alpha = 0.01 first, most advanced first):\n")
print(out, row.names = FALSE)
