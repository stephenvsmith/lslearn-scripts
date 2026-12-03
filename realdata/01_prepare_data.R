### Stage 1: build the full dataset for the real-data study.
###
### Stacks the old training and test sets (no hold-out is needed any more:
### the full data define the reference graph) and keeps the 1,883 high-CV
### genes selected for the 2023-24 analysis (selected_vars.rds). Saves raw
### integer counts; the transform (settings.R) is applied when loading, so it
### can change without re-running this.
###
### Needs datTrain.csv, datTest.csv and selected_vars.rds in realdata_raw_dir
### (config/config.R). Run once from the repository root, then copy the output
### file to Hoffman2 (see realdata/README.md):
###   Rscript realdata/01_prepare_data.R

source("realdata/R/realdata_functions.R")
paths <- realdata_paths()
dir.create(dirname(paths$data_file), recursive = TRUE, showWarnings = FALSE)

read_counts <- function(file) {
  d <- data.table::fread(file.path(paths$raw_dir, file), showProgress = FALSE)
  cells <- d[[1]]
  m <- as.matrix(d[, -1])
  rownames(m) <- cells
  m
}

cat("Reading training and test sets from", paths$raw_dir, "\n")
train <- read_counts("datTrain.csv")
test <- read_counts("datTest.csv")
stopifnot(identical(colnames(train), colnames(test)))

# selected_vars.rds holds column indices into read.csv(...)[, -1], named with
# read.csv's sanitized gene names; check they line up with fread's names.
selected <- readRDS(file.path(paths$raw_dir, "selected_vars.rds"))
stopifnot(identical(unname(make.names(colnames(train)[selected])), names(selected)))

counts <- rbind(train, test)[, selected]
storage.mode(counts) <- "integer"
# Columns are named "gene|gene"; pcalg's graph objects reject "|" in node
# names, so keep the gene symbol only.
genes <- sub("\\|.*$", "", colnames(counts))
stopifnot(!anyDuplicated(genes))
colnames(counts) <- genes
cat("Full data:", nrow(counts), "cells x", ncol(counts), "genes\n")

saveRDS(counts, paths$data_file)
cat("Saved", paths$data_file, "\n")
