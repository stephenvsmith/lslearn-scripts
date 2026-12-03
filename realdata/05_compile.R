### Stage 5: score every subsample estimate against every reference graph.
###
### For each finished estimates/est_<task>.rds, each target set, each method
### (CML, SNL, subsample PC) and each reference (full-data PC, full-data GES),
### computes the simulation study's metrics with the reference CPDAG as the
### truth (score_target_set() in realdata/R/realdata_functions.R): skeleton
### and v-structure precision/recall/F1 on the narrow and broad neighborhoods,
### parent-recovery F1 (strict and loose), overall F1 and SHD. Also scores the
### GES reference against the PC reference, to show how much the choice of
### ground truth alone moves the numbers.
###
### Writes, in the results directory:
###   scores.rds    one row per task x target set x method x reference
###   summary.csv   per reference x setting x method x number of targets:
###                 mean and median of each F1 / SHD over runs
###   reference_agreement.csv  GES reference scored against the PC reference
###
### Can be run at any point; it uses whichever tasks have finished.
###   Rscript realdata/05_compile.R

suppressPackageStartupMessages(library(dplyr))
source("realdata/settings.R")
source("realdata/R/realdata_functions.R")
paths <- realdata_paths()
setwd(paths$out_dir)

reference <- readRDS("reference.rds")
targets <- readRDS("targets.rds")
est_files <- list.files(paths$est_dir, pattern = "^est_[0-9]+\\.rds$", full.names = TRUE)
grid <- read.csv("subsample_grid.csv")
cat(length(est_files), "of", nrow(grid), "subsample tasks finished\n")
if (length(est_files) == 0) quit(save = "no")

score_rows <- function(est, ref_name) {
  ref <- reference[[ref_name]]$graph
  do.call(rbind, lapply(seq_along(targets), function(k) {
    t <- targets[[k]]
    cml_fit <- est$local[[k]]$cml
    snl_fit <- est$local[[k]]$snl
    # As in the simulation, PC's broad neighborhood uses CML's nodes.
    fits <- list(CML = list(fit = cml_fit, nodes = cml_fit$nodes),
                 SNL = list(fit = snl_fit, nodes = snl_fit$nodes),
                 PC = list(fit = est$pc, nodes = cml_fit$nodes))
    do.call(rbind, lapply(names(fits), function(m) {
      f <- fits[[m]]
      cbind(data.frame(task = est$task, subsample = est$settings$subsample,
                       alpha = est$settings$alpha, mb_alpha = est$settings$mb_alpha,
                       lmax = est$settings$lmax, reference = ref_name, method = m,
                       target_set = k, num_targets = length(t),
                       targets = paste(t, collapse = ","),
                       time_secs = f$fit$time, n_tests = f$fit$n_tests),
            score_target_set(f$fit$graph, ref, t, f$nodes))
    }))
  }))
}

scores <- do.call(rbind, lapply(est_files, function(f) {
  est <- readRDS(f)
  do.call(rbind, lapply(names(reference), function(r) score_rows(est, r)))
}))
scores$method <- factor(scores$method, levels = c("CML", "SNL", "PC"))
rownames(scores) <- NULL
saveRDS(scores, "scores.rds")

metrics <- c("overall_f1", "narrow_skel_f1", "broad_skel_f1", "narrow_v_f1", "broad_v_f1",
             "pra_f1_strict", "pra_f1_loose", "narrow_shd", "broad_shd")
summarise_scores <- function(d) {
  d %>% summarise(
    runs = n(),
    across(all_of(metrics), list(mean = ~ mean(.x, na.rm = TRUE),
                                 median = ~ median(.x, na.rm = TRUE))),
    time_median = median(time_secs),
    .groups = "drop")
}

summary_all <- bind_rows(
  scores %>% group_by(reference, alpha, mb_alpha, method) %>% summarise_scores() %>%
    mutate(num_targets = "all"),
  scores %>% group_by(reference, alpha, mb_alpha, method, num_targets) %>% summarise_scores() %>%
    mutate(num_targets = as.character(num_targets))
) %>% arrange(reference, alpha, mb_alpha, num_targets, method)
write.csv(summary_all, "summary.csv", row.names = FALSE)

cat("\nMeans over all target sets (PC subsample runs are global; their time is the whole graph):\n")
print(as.data.frame(summary_all %>% filter(num_targets == "all") %>%
                      select(reference, alpha, method, runs, overall_f1_mean,
                             narrow_skel_f1_mean, narrow_v_f1_mean, pra_f1_strict_mean,
                             narrow_shd_mean, time_median)),
      digits = 3, row.names = FALSE)

# How different are the references themselves? -----------------------------

if (all(c("pc", "ges") %in% names(reference))) {
  agreement <- do.call(rbind, lapply(seq_along(targets), function(k) {
    cbind(data.frame(target_set = k, num_targets = length(targets[[k]])),
          score_target_set(reference$ges$graph, reference$pc$graph, targets[[k]], integer(0)))
  }))
  write.csv(agreement, "reference_agreement.csv", row.names = FALSE)
  cat("\nGES reference scored against the PC reference (mean over target sets):",
      "overall F1", round(mean(agreement$overall_f1, na.rm = TRUE), 3),
      "| narrow skeleton F1", round(mean(agreement$narrow_skel_f1, na.rm = TRUE), 3),
      "| PRA F1 (strict)", round(mean(agreement$pra_f1_strict, na.rm = TRUE), 3), "\n")
}
cat("\nWrote scores.rds, summary.csv to", paths$out_dir, "\n")
