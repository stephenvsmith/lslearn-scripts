### Stage 4: run global PC, CML and SNL on one subsample.
###
### One task per row of subsample_grid.csv (subsample x alpha x mb_alpha).
### Saves the estimated graphs (sparse) with timing and test counts to
### estimates/est_<task>.rds; scoring against the references happens in
### 05_compile.R, so references can be added or changed without re-running
### this. Intermediate results are cached in work/<task>/, so a task killed by
### the time limit picks up where it stopped when resubmitted.
###
### Usage (from the repository root):
###   Rscript realdata/04_subsample.R <task>
### On Hoffman2: sbatch --array=1-<N> hoffman/submit/realdata_subsample.slurm

source("realdata/settings.R")
source("realdata/R/realdata_functions.R")
paths <- realdata_paths()
settings <- realdata_settings

if (packageVersion("lslearn") < "0.0.0.2") {
  stop("lslearn ", packageVersion("lslearn"), " is installed; this pipeline needs >= 0.0.0.2.")
}
lslearn_version <- as.character(packageVersion("lslearn"))
lslearn_sha <- packageDescription("lslearn")$RemoteSha
if (is.null(lslearn_sha)) lslearn_sha <- NA_character_

grid <- read.csv(file.path(paths$out_dir, "subsample_grid.csv"))
task <- as.integer(commandArgs(trailingOnly = TRUE)[1])
if (is.na(task) || task < 1 || task > nrow(grid)) stop("Task must be in 1..", nrow(grid))
row <- grid[task, ]
# PC's skeleton search runs in parallel; CML and SNL use one core.
num_cores <- as.integer(Sys.getenv("SLURM_CPUS_PER_TASK", unset = "1"))

dir.create(paths$est_dir, recursive = TRUE, showWarnings = FALSE)
out_file <- file.path(paths$est_dir, sprintf("est_%d.rds", task))
if (file.exists(out_file)) {
  cat("Already done:", out_file, "\n")
  quit(save = "no")
}
work <- file.path(paths$work_dir, task)
dir.create(work, recursive = TRUE, showWarnings = FALSE)

subsamples <- readRDS(file.path(paths$out_dir, "subsamples.rds"))
targets <- readRDS(file.path(paths$out_dir, "targets.rds"))
x <- load_realdata(paths, settings)[subsamples[[row$subsample]], ]
cat("Task", task, "| subsample", row$subsample, "| n =", nrow(x), "| p =", ncol(x),
    "| alpha =", row$alpha, "| mb_alpha =", row$mb_alpha, "| lmax =", row$lmax,
    "| lslearn", lslearn_version, "\n")

cached <- function(name, expr) {
  f <- file.path(work, paste0(name, ".rds"))
  if (file.exists(f)) return(readRDS(f))
  val <- expr
  saveRDS(val, f)
  val
}

# Global PC: one run covers every target set.
pc_fit <- cached("pc", {
  cat("PC ... ")
  res <- run_pc(x, alpha = row$alpha, lmax = row$lmax, num_cores = num_cores)
  cat(round(res$time), "s\n")
  res
})

run_local <- function(algo, t) {
  fun <- if (algo == "cml") cml else snl
  start <- Sys.time()
  res <- fun(data = x, targets = t, lmax = row$lmax, tol = row$alpha,
             mb_tol = row$mb_alpha, method = row$method, verbose = FALSE)
  secs <- as.numeric(difftime(Sys.time(), start, units = "secs"))
  # MBNumTests undercounts in lslearn (see the README's compatibility notes);
  # kept for reference only.
  list(graph = to_sparse(res$amat), time = secs, n_tests = res$NumTests,
       mb_n_tests = res$MBNumTests, nodes = res$Nodes)
}

local_fits <- lapply(seq_along(targets), function(k) {
  t <- targets[[k]]
  lapply(c(cml = "cml", snl = "snl"), function(algo) {
    cached(sprintf("%s_%d", algo, k), {
      cat(toupper(algo), "targets", paste(t, collapse = ","), "... ")
      res <- run_local(algo, t)
      cat(round(res$time, 1), "s\n")
      res
    })
  })
})

saveRDS(list(task = task, settings = row, pc = pc_fit, local = local_fits,
             targets = targets, transform = settings$transform,
             lslearn_version = lslearn_version, lslearn_sha = lslearn_sha),
        out_file)
unlink(work, recursive = TRUE)
cat("Saved", out_file, "\n")
