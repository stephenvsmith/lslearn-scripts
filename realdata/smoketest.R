### Smoke test for the real-data study: runs stages 2-5 on the first 150
### genes with two subsamples (settings.R's smoke mode), in a temporary
### directory. Needs the stage 1 output (LSLEARN_REALDATA_DATA, or
### <realdata_dir>/realdata_counts.rds). From the repository root:
###   Rscript realdata/smoketest.R

source("realdata/R/realdata_functions.R")
data_file <- Sys.getenv("LSLEARN_REALDATA_DATA")
if (!nzchar(data_file)) data_file <- realdata_paths()$data_file
out <- file.path(tempdir(), "realdata-smoke")
unlink(out, recursive = TRUE)
Sys.setenv(LSLEARN_REALDATA_SMOKE = "1", LSLEARN_REALDATA_DIR = out,
           LSLEARN_REALDATA_DATA = data_file)

run <- function(script, ...) {
  cat("\n==>", script, ..., "\n")
  status <- system2("Rscript", c(file.path("realdata", script), ...))
  if (status != 0) stop(script, " failed")
}

n_ref <- as.integer(system2("Rscript", c("realdata/02_reference.R", "count"), stdout = TRUE))
for (i in seq_len(n_ref)) run("02_reference.R", i)
run("03_select_reference.R")
grid <- read.csv(file.path(out, "subsample_grid.csv"))
for (i in seq_len(nrow(grid))) run("04_subsample.R", i)
run("05_compile.R")
cat("\nSmoke test passed; output in", out, "\n")
