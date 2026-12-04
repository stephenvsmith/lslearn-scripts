### Re-score global PC in finished simulation results.
###
### Results made before the fix in run_global_pc() (R/helperfunctions.R)
### scored PC with every directed edge reversed: pcalg's amat points
### column -> row, the truth points row -> col. PC's v-structure, PRA,
### overall F1 and SHD columns are wrong in those results; its skeleton
### columns, and every CML/SNL/MB column, are right. PC graphs weren't kept,
### so this re-runs PC (deterministic given the data), re-scores it with the
### simulation's own get_result_metrics()/get_shd() on the stored target sets
### and neighborhoods, and writes corrected copies of results_<row>.rds.
###
### Two checks per row, both must pass before a row is patched:
###   1. Scoring the re-run PC graph the OLD way reproduces every stored pc_*
###      value. This shows the graph, data and neighborhoods are the same as in
###      the original run, so the only change is the orientation fix.
###   2. The skeleton columns are unchanged by the fix.
### Data purged from scratch are regenerated with the original seeds (into a
### temporary directory; the results directory is not modified).
###
### Usage, from the repository root (one task = one finished setting):
###   Rscript analysis/rescore_pc.R <results_dir> count
###   Rscript analysis/rescore_pc.R <results_dir> <task>
### On Hoffman2: sbatch --array=1-<count> hoffman/submit/rescore_pc.slurm
### Output in <results_dir>/pc_rescored/: results_<row>.rds (corrected; copy
### these over the originals before running analysis/compile_results.R) and
### check_<row>.csv. analysis/rescore_pc_report.R summarizes the checks.

args <- commandArgs(trailingOnly = TRUE)
result_dir <- normalizePath(args[1])
home_dir <- normalizePath(if (length(args) >= 3) args[3] else getwd())
rds_dir <- file.path(home_dir, "networks/rds")
data_gen_file <- file.path(home_dir, "R/data_gen.R")
source(file.path(home_dir, "R/helperfunctions.R"))

row_files <- list.files(result_dir, pattern = "^results_[0-9]+\\.rds$")
rows <- sort(as.integer(sub("^results_([0-9]+)\\.rds$", "\\1", row_files)))
if (identical(args[2], "count")) {
  cat(length(rows), "\n")
  quit(save = "no")
}
task <- as.integer(args[2])
if (is.na(task) || task < 1 || task > length(rows)) stop("Task must be in 1..", length(rows))
array_num <- rows[task]

out_dir <- file.path(result_dir, "pc_rescored")
dir.create(out_dir, showWarnings = FALSE)
out_file <- file.path(out_dir, paste0("results_", array_num, ".rds"))
if (file.exists(out_file)) {
  cat("Already done:", out_file, "\n")
  quit(save = "no")
}

results <- readRDS(file.path(result_dir, paste0("results_", array_num, ".rds")))
# Result rows to re-score: those without pc_amat_fixed = TRUE. A setting can
# be mixed when a trial was cached before the fix and later trials after it.
needs_fix <- if ("pc_amat_fixed" %in% names(results)) {
  !(results$pc_amat_fixed %in% TRUE)
} else {
  rep(TRUE, nrow(results))
}
if (!any(needs_fix)) {
  cat("Row", array_num, "was run after the fix; copying unchanged.\n")
  saveRDS(results, out_file)
  quit(save = "no")
}

sim_vals <- read.csv(file.path(result_dir, "sim_vals.csv"), stringsAsFactors = FALSE)[, -1]
alpha <- sim_vals$alpha[array_num]
net <- sim_vals$net[array_num]
n <- sim_vals$n[array_num]
stopifnot(all(results$sim_number == array_num), all(results$net == net),
          all(results$n == n), all(results$alpha == alpha))
network_info <- get_network_DAG(net)
cat("Row", array_num, "|", net, "| n =", n, "| alpha =", alpha, "|", nrow(results), "result rows,",
    sum(needs_fix), "to re-score\n")

# Data ----------------------------------------------------------------------

data_dir <- file.path(result_dir, "data", paste0(net, "_", array_num))
trials <- sort(unique(results$trial_num[needs_fix]))
data_files <- file.path(data_dir, paste0("data", trials, ".txt"))
if (!all(file.exists(data_files))) {
  # Regenerate exactly as run/arraykernel.R does (generate.data.grid() seeds
  # each dataset itself), in a temporary directory.
  cat("Data missing from", data_dir, "- regenerating\n")
  source(data_gen_file)
  data.grid <- data.frame(network = net, data.type = "continuous",
                          n.dat = max(trials), n.obs = n, c.ratio = 0,
                          max.in.degree = Inf, lb = 0.4,
                          ub = sim_vals$ub[array_num], low = 0.01,
                          high = sim_vals$high[array_num], scale = FALSE,
                          stringsAsFactors = FALSE)
  regen_root <- file.path(tempdir(), "regen")
  dir.create(regen_root, showWarnings = FALSE)
  old_wd <- setwd(regen_root)
  set.seed(111)
  simulation_data_creation()
  setwd(old_wd)
  data_dir <- file.path(regen_root, "data", paste0(net, "_", array_num))
  data_files <- file.path(data_dir, paste0("data", trials, ".txt"))
}
regenerated <- !startsWith(data_dir, result_dir)

# Re-run and re-score PC ----------------------------------------------------

pc_cols <- grep("^pc_", names(results), value = TRUE)
metric_cols <- setdiff(pc_cols, c("pc_num_tests", "pc_time", "pc_lmax", "pc_amat_fixed"))
skel_cols <- grep("skel", metric_cols, value = TRUE)
split_int <- function(s) as.integer(strsplit(s, ",")[[1]])

score_pc <- function(A, row) {
  t <- split_int(row$targets)
  nbhds <- list(narrow = split_int(row$nodes_narrow), broad = split_int(row$nodes_broad))
  graphs <- list(
    ground_narrow = network_info$cpdag[nbhds$narrow, nbhds$narrow, drop = FALSE],
    ground_broad = network_info$cpdag[nbhds$broad, nbhds$broad, drop = FALSE],
    pc_narrow = A[nbhds$narrow, nbhds$narrow, drop = FALSE],
    pc_broad = A[nbhds$broad, nbhds$broad, drop = FALSE])
  m <- get_result_metrics(t, graphs, nbhds, "pc")
  m$pc_narrow_shd <- get_shd(graphs$ground_narrow, graphs$pc_narrow)
  m$pc_broad_shd <- get_shd(graphs$ground_broad, graphs$pc_broad)
  m[, metric_cols]
}

same <- function(a, b) isTRUE(all.equal(unname(unlist(a)), unname(unlist(b)), tolerance = 1e-8))

checks <- list()
for (k in seq_along(trials)) {
  trial <- trials[k]
  df <- read.table(data_files[k])
  colnames(df) <- network_info$node_names
  start <- Sys.time()
  # Same call as run_global_pc(), minus its verbose test log.
  A_old <- unclass(as(pc(suffStat = list(C = cor(df), n = n), indepTest = gaussCItest,
                         alpha = alpha, labels = network_info$node_names,
                         m.max = 5), "amat"))
  cat("Trial", trial, "PC done in", round(as.numeric(difftime(Sys.time(), start, units = "secs"))),
      "s\n")
  A_new <- t(A_old)
  for (i in which(results$trial_num == trial & needs_fix)) {
    old <- score_pc(A_old, results[i, ])
    new <- score_pc(A_new, results[i, ])
    checks[[length(checks) + 1]] <- data.frame(
      sim_number = array_num, net = net, trial_num = trial, targets = results$targets[i],
      reproduces_stored = same(old, results[i, metric_cols]),
      skeleton_unchanged = same(new[, skel_cols], results[i, skel_cols]),
      regenerated_data = regenerated,
      old_overall_f1 = results$pc_overall_f1[i], new_overall_f1 = new$pc_overall_f1)
    results[i, metric_cols] <- new
  }
}
checks <- do.call(rbind, checks)
write.csv(checks, file.path(out_dir, paste0("check_", array_num, ".csv")), row.names = FALSE)

if (!all(checks$reproduces_stored & checks$skeleton_unchanged)) {
  stop("Row ", array_num, ": the re-run PC graph does not reproduce the stored results for ",
       sum(!(checks$reproduces_stored & checks$skeleton_unchanged)), " of ", nrow(checks),
       " rows (see check_", array_num, ".csv). Not writing corrected results.")
}
results$pc_amat_fixed <- TRUE
saveRDS(results, out_file)
cat("Checks passed; corrected results saved to", out_file, "\n")
