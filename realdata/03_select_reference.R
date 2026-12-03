### Stage 3: choose the reference graphs, target sets and subsamples.
###
### 1. Tuning table: density of every graph from 02_reference.R
###    (tuning_summary.csv).
### 2. PC reference (primary ground truth): the largest alpha whose graph has
###    at most settings$avg_parents_range[2] parents per node on average
###    (warns if it's below avg_parents_range[1]).
### 3. GES reference (sensitivity): among admissible penalties, the graph whose
###    edge count is closest to the PC reference's, so the two references differ
###    in structure rather than in sparsity.
### 4. Target sets, drawn from the PC reference (targets.rds, targets.csv).
### 5. The subsamples (subsamples.rds) and the grid of subsample runs, one row
###    per subsample x (alpha, mb_alpha) setting (subsample_grid.csv).
###
### Every subsample run reads these files, so this refuses to overwrite them
### once written; delete them by hand to start over.
###   Rscript realdata/03_select_reference.R

source("realdata/settings.R")
source("realdata/R/realdata_functions.R")
paths <- realdata_paths()
settings <- realdata_settings
setwd(paths$out_dir)

outputs <- c("reference.rds", "targets.rds", "subsamples.rds", "subsample_grid.csv")
if (any(file.exists(outputs))) {
  stop("Already selected (", paste(outputs[file.exists(outputs)], collapse = ", "),
       " in ", paths$out_dir, "). Delete these files to re-select.")
}

# Tuning table --------------------------------------------------------------

ref_files <- list.files(paths$ref_dir, pattern = "^ref_.*\\.rds$", full.names = TRUE)
if (length(ref_files) == 0) stop("No reference fits in ", paths$ref_dir, "; run 02_reference.R.")
refs <- lapply(ref_files, readRDS)
tuning <- do.call(rbind, lapply(seq_along(refs), function(k) {
  r <- refs[[k]]
  cbind(data.frame(ref_index = k, method = r$method, param = r$param, time_secs = round(r$time),
                   n_tests = r$n_tests, lmax_reached = r$lmax_reached), r$density)
}))
tuning <- tuning[order(tuning$method, tuning$param), ]
max_avg_parents <- settings$avg_parents_range[2]
tuning$admissible <- tuning$avg_parents <= max_avg_parents
write.csv(tuning, "tuning_summary.csv", row.names = FALSE)
cat("Reference tuning (target avg parents per node:",
    paste(settings$avg_parents_range, collapse = "-"), "):\n")
print(tuning[, c("method", "param", "n_edges", "avg_parents", "avg_degree_connected",
                 "max_degree", "frac_isolated", "time_secs", "admissible")], row.names = FALSE)

expected <- length(settings$pc_alphas) + length(settings$ges_lambda_mult)
if (nrow(tuning) < expected) {
  warning("Only ", nrow(tuning), " of ", expected, " reference fits have finished.")
}

# Choose references ---------------------------------------------------------

pick <- function(method, param) {
  refs[[tuning$ref_index[tuning$method == method & tuning$param == param][1]]]
}

pc_ok <- tuning[tuning$method == "pc" & tuning$admissible, ]
if (nrow(pc_ok) == 0) {
  stop("No PC graph has avg_parents <= ", max_avg_parents,
       "; add smaller alphas to settings$pc_alphas.")
}
pc_alpha <- max(pc_ok$param)
pc_ref <- pick("pc", pc_alpha)
if (pc_ref$density$avg_parents < settings$avg_parents_range[1]) {
  warning("The chosen PC reference has ", round(pc_ref$density$avg_parents, 2),
          " parents per node, below the target range; add alphas between ", pc_alpha,
          " and the next larger one to settings$pc_alphas.")
}

ges_ok <- tuning[tuning$method == "ges" & tuning$admissible, ]
ges_ref <- NULL
if (nrow(ges_ok) > 0) {
  ges_param <- ges_ok$param[which.min(abs(ges_ok$n_edges - pc_ref$density$n_edges))]
  ges_ref <- pick("ges", ges_param)
} else {
  warning("No admissible GES graph; continuing with the PC reference only.")
}

reference <- list(pc = pc_ref, ges = ges_ref)
reference <- reference[!vapply(reference, is.null, logical(1))]
saveRDS(reference, "reference.rds")
cat("\nReferences:\n")
for (nm in names(reference)) {
  r <- reference[[nm]]
  cat(" ", nm, "| param =", r$param, "|", r$density$n_edges, "edges | avg parents",
      round(r$density$avg_parents, 2), "\n")
}

# Targets -------------------------------------------------------------------

targets <- select_targets(pc_ref$graph, settings)
saveRDS(targets, "targets.rds")
genes <- pc_ref$genes
target_info <- do.call(rbind, lapply(seq_along(targets), function(k) {
  t <- targets[[k]]
  per_target <- function(g, f) paste(sapply(t, function(v) f(g, v)), collapse = ",")
  nbhd_len <- function(g, v) length(reference_nbhd(g, v))
  adj_len <- function(g, v) length(adjacent_to(g, v))
  data.frame(set = k, num_targets = length(t), targets = paste(t, collapse = ","),
             genes = paste(genes[t], collapse = ","),
             degree_pc = per_target(pc_ref$graph, adj_len),
             nbhd_size_pc = per_target(pc_ref$graph, nbhd_len),
             nbhd_size_ges = if (is.null(ges_ref)) NA else per_target(ges_ref$graph, nbhd_len),
             separated_ges = if (is.null(ges_ref)) NA else targets_separated(ges_ref$graph, t))
}))
write.csv(target_info, "targets.csv", row.names = FALSE)
cat("\n", length(targets), "target sets (per-target values, comma-separated):\n")
print(target_info[, c("set", "genes", "degree_pc", "nbhd_size_pc", "nbhd_size_ges", "separated_ges")],
      row.names = FALSE)
if (!is.null(ges_ref) && !all(target_info$separated_ges)) {
  cat("Note:", sum(!target_info$separated_ges), "set(s) are separated under the PC reference",
      "but not under GES.\n")
}

# Subsamples ----------------------------------------------------------------

n <- pc_ref$n
set.seed(settings$subsample_seed)
subsamples <- lapply(seq_len(settings$n_subsamples), function(b) {
  sort(sample.int(n, floor(settings$subsample_frac * n)))
})
saveRDS(subsamples, "subsamples.rds")

alphas <- if (is.null(settings$alphas)) pc_alpha else settings$alphas
mb_alphas <- settings$mb_alphas
grid <- if (is.null(mb_alphas)) {
  expand.grid(subsample = seq_along(subsamples), alpha = alphas)
} else {
  expand.grid(subsample = seq_along(subsamples), alpha = alphas, mb_alpha = mb_alphas)
}
if (is.null(grid$mb_alpha)) grid$mb_alpha <- grid$alpha
grid$lmax <- settings$lmax
grid$method <- settings$mb_method
grid$task <- seq_len(nrow(grid))
write.csv(grid, "subsample_grid.csv", row.names = FALSE)
cat("\nSubsample grid:", nrow(grid), "tasks (", length(subsamples), "subsamples of",
    floor(settings$subsample_frac * n), "cells x", nrow(grid) / length(subsamples), "settings)\n")
cat("Submit with: sbatch --array=1-", nrow(grid), " hoffman/submit/realdata_subsample.slurm\n", sep = "")
