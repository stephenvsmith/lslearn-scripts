### Summarize analysis/rescore_pc.R: which settings are corrected, whether
### every check passed, and how much PC's overall F1 changed.
###   Rscript analysis/rescore_pc_report.R <results_dir>
### When everything has passed, copy <results_dir>/pc_rescored/results_*.rds
### over the original results_*.rds files (or point analysis/compile_results.R
### at pc_rescored/) and recompile.

result_dir <- normalizePath(commandArgs(trailingOnly = TRUE)[1])
out_dir <- file.path(result_dir, "pc_rescored")

rows <- sort(as.integer(sub("^results_([0-9]+)\\.rds$", "\\1",
                            list.files(result_dir, pattern = "^results_[0-9]+\\.rds$"))))
done <- sort(as.integer(sub("^results_([0-9]+)\\.rds$", "\\1",
                            list.files(out_dir, pattern = "^results_[0-9]+\\.rds$"))))
check_files <- list.files(out_dir, pattern = "^check_[0-9]+\\.csv$", full.names = TRUE)
checks <- do.call(rbind, lapply(check_files, read.csv))

cat("Finished settings:", length(rows), "| corrected:", length(done),
    "| not yet corrected:", length(setdiff(rows, done)), "\n")
failed <- unique(checks$sim_number[!(checks$reproduces_stored & checks$skeleton_unchanged)])
if (length(failed) > 0) {
  cat("Checks FAILED for settings:", paste(sort(failed), collapse = ", "),
      "(see pc_rescored/check_<row>.csv; their results were not corrected)\n")
} else if (!is.null(checks)) {
  cat("All", nrow(checks), "checked result rows passed both checks.\n")
}
missing <- setdiff(rows, c(done, failed))
if (length(missing) > 0) {
  cat("Still to run (or crashed): settings", paste(missing, collapse = ", "), "\n")
}
if (!is.null(checks) && any(checks$regenerated_data)) {
  cat("Data regenerated for settings:",
      paste(sort(unique(checks$sim_number[checks$regenerated_data])), collapse = ", "), "\n")
}

if (!is.null(checks)) {
  cat("\nPC overall F1 before and after the fix (mean over result rows):\n")
  by_net <- aggregate(cbind(old_overall_f1, new_overall_f1) ~ net, data = checks,
                      FUN = function(x) round(mean(x, na.rm = TRUE), 3), na.action = na.pass)
  print(by_net, row.names = FALSE)
}
