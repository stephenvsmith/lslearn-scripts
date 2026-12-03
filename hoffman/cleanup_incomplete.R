### One-off (and reusable) cleanup for a results directory. Handles two
### situations: (1) the historical array_num collision bug (multiple
### concurrent array tasks landing on the same sim_vals.csv row, corrupting
### each other's data files mid-write -- fixed in run/arraykernel.R, see
### hoffman/README.md), and (2) the ordinary case of a task hitting its
### h_rt/h_data limit and getting killed mid-run.
###
### For every row not yet in completed_sims.txt, removes its data/<net>_<row>
### directory (may be partially/corruptly written) so a fresh submission
### regenerates it cleanly, AND its claims/<row> marker, if any -- a task
### that successfully claims a row but is then killed by the h_rt/h_data
### cap before finishing leaves that marker behind forever otherwise (claim
### markers are never removed on their own, by design -- see
### run/arraykernel.R), which makes the row look permanently claimed to
### every future task even though it's not in completed_sims.txt either,
### so nobody will ever pick it up again. Deliberately does NOT remove
### per-trial results_<row>_<num>.rds caches: data generation is fully
### deterministic (seeded by array_num and trial number), so regenerating
### data/ reproduces byte-identical input regardless of what happened
### before -- a cached trial result is either still valid against that
### data, or (if it was itself truncated by a kill signal mid-saveRDS())
### readRDS() will fail loudly the next time run/arraykernel.R tries to
### reuse it, rather than silently returning wrong output. Keeping these
### caches means a row killed partway through its 3 trials only redoes the
### trial(s) that didn't finish, not all 3. Safe to re-run any time; a
### no-op for rows with nothing to clean.
###
### Rows that a still-running task is working on are left alone, so this is
### safe to run while another array (e.g. a highp one) is still going. Running
### tasks are found with squeue, and each one's row is read from its log
### ("Array Number (System): N").
###
### Usage: Rscript hoffman/cleanup_incomplete.R <result_dir> [log_dir]
###   log_dir defaults to ./logs, so run it from the repository root.
### e.g.:  Rscript hoffman/cleanup_incomplete.R "$SCRATCH/ResultsFullTargetsV2"

args <- commandArgs(trailingOnly = TRUE)
result_dir <- if (length(args) >= 1) args[1] else getwd()
log_dir <- normalizePath(if (length(args) >= 2) args[2] else "logs", mustWork = FALSE)

# Rows claimed by tasks that are still running (logs/joblog.<jobid>_<taskid>).
running_ids <- tryCatch(
  system("squeue --me --noheader --states=RUNNING --format=%i", intern = TRUE),
  error = function(e) character(0), warning = function(w) character(0))
# Only array tasks (<jobid>_<taskid>) run simulation rows.
running_ids <- grep("^[0-9]+_[0-9]+$", trimws(running_ids), value = TRUE)
running_logs <- file.path(log_dir, paste0("joblog.", running_ids))
# A task submitted from another directory writes its log to that directory's
# logs/, so ask Slurm where each missing one is (scontrol expands %A_%a).
for (k in which(!file.exists(running_logs))) {
  info <- tryCatch(system(paste("scontrol show job", running_ids[k]), intern = TRUE),
                   error = function(e) character(0), warning = function(w) character(0))
  out <- sub("^\\s*StdOut=", "", grep("^\\s*StdOut=", info, value = TRUE))
  if (length(out) == 1 && file.exists(out)) running_logs[k] <- out
}
if (any(!file.exists(running_logs))) {
  stop("No log in ", log_dir, " for running task(s) ",
       paste(running_ids[!file.exists(running_logs)], collapse = ", "),
       ", so their rows can't be protected. Run this from the repository root",
       " or pass the log directory.")
}
protected <- unlist(lapply(running_logs, function(f) {
  hit <- grep("^Array Number \\(System\\):", readLines(f, warn = FALSE), value = TRUE)
  as.integer(sub("^Array Number \\(System\\): *([0-9]+).*", "\\1", hit[1]))
}))
protected <- protected[!is.na(protected)]

setwd(result_dir)

sim_vals <- read.csv("sim_vals.csv", stringsAsFactors = FALSE)[, -1]
complete <- if (file.exists("completed_sims.txt")) read.table("completed_sims.txt")[, 1] else integer(0)
incomplete <- setdiff(seq_len(nrow(sim_vals)), complete)

cat("Total settings:", nrow(sim_vals), " complete:", length(complete),
    " still running (left alone):", length(intersect(incomplete, protected)),
    " needing cleanup/regeneration:", length(setdiff(incomplete, protected)), "\n")
if (length(protected) > 0) cat("Running rows:", sort(protected), "\n")
incomplete <- setdiff(incomplete, protected)

removed_data <- 0
removed_claims <- 0
for (row in incomplete) {
  net <- sim_vals$net[row]
  data_dir <- file.path("data", paste0(net, "_", row))
  if (dir.exists(data_dir)) {
    unlink(data_dir, recursive = TRUE)
    removed_data <- removed_data + 1
  }
  claim_dir <- file.path("claims", as.character(row))
  if (dir.exists(claim_dir)) {
    unlink(claim_dir, recursive = TRUE)
    removed_claims <- removed_claims + 1
  }
  final_res <- paste0("results_", row, ".rds")
  if (file.exists(final_res)) unlink(final_res) # shouldn't exist if not in completed_sims.txt, but be safe
}

cat("Removed", removed_data, "data directories and", removed_claims,
    "stale claim markers (per-trial results_<row>_<num>.rds caches left",
    "in place -- see the header comment above for why).\n")
cat("Safe to resubmit now.\n")
