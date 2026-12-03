### Stage 2: fit candidate reference graphs on the full dataset.
###
### One task per tuning value: global PC at each alpha in
### settings$pc_alphas, and GES at each penalty in settings$ges_lambda_mult.
### 03_select_reference.R then picks which to treat as ground truth.
###
### Usage (from the repository root):
###   Rscript realdata/02_reference.R count   # number of tasks
###   Rscript realdata/02_reference.R <task>  # run one task (1-based)
### On Hoffman2: sbatch hoffman/submit/realdata_reference.slurm

source("realdata/settings.R")
source("realdata/R/realdata_functions.R")
paths <- realdata_paths()
settings <- realdata_settings

grid <- rbind(
  data.frame(method = "pc", param = settings$pc_alphas),
  data.frame(method = "ges", param = settings$ges_lambda_mult)
)

arg <- commandArgs(trailingOnly = TRUE)[1]
if (identical(arg, "count")) {
  cat(nrow(grid), "\n")
  quit(save = "no")
}
task <- as.integer(arg)
if (is.na(task) || task < 1 || task > nrow(grid)) stop("Task must be in 1..", nrow(grid))

method <- grid$method[task]
param <- grid$param[task]
dir.create(paths$ref_dir, recursive = TRUE, showWarnings = FALSE)
out_file <- file.path(paths$ref_dir, sprintf("ref_%s_%s.rds", method, format(param)))
if (file.exists(out_file)) {
  cat("Already done:", out_file, "\n")
  quit(save = "no")
}

x <- load_realdata(paths, settings)
cat("Task", task, "|", method, "| param =", param, "| n =", nrow(x), "| p =", ncol(x),
    "| transform =", settings$transform, "\n")

num_cores <- as.integer(Sys.getenv("SLURM_CPUS_PER_TASK", unset = "1"))
fit <- if (method == "pc") {
  run_pc(x, alpha = param, lmax = settings$ref_lmax, num_cores = num_cores)
} else {
  run_ges(x, lambda_mult = param)
}

density <- graph_density(fit$graph)
cat("Done in", round(fit$time), "s |", density$n_edges, "edges | avg parents",
    round(density$avg_parents, 2), "| max degree", density$max_degree, "\n")

saveRDS(c(fit, list(method = method, param = param, density = density,
                    transform = settings$transform, n = nrow(x),
                    lmax = if (method == "pc") settings$ref_lmax else NA,
                    genes = colnames(x))),
        out_file)
