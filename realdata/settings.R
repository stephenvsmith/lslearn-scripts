### Settings for the real-data study (realdata/).
###
### Design: the global PC algorithm run on the full dataset is treated as the
### ground truth (the "reference graph"). The data are then sub-sampled
### (50% of cells, without replacement) many times, and CML, SNL and global PC
### are each run on every subsample and scored against the reference. GES on
### the full dataset is a second reference, as a sensitivity analysis for the
### choice of ground truth. See realdata/README.md for the full walkthrough.
###
### These are study settings, not personal paths, so they are committed. Paths
### live in config/config.R (realdata_raw_dir, realdata_dir) or the
### LSLEARN_REALDATA_DIR / LSLEARN_REALDATA_DATA environment variables.

realdata_settings <- list(
  # Data ----------------------------------------------------------------------
  # Transform applied to the raw counts before any CI test or score. All tests
  # are Gaussian (Fisher z / partial correlation), so log1p is the default; the
  # 2023-24 likelihood-based analysis used raw counts ("none").
  transform = "log1p",

  # Reference graphs (full data) ---------------------------------------------
  # 02_reference.R fits one graph per value below; 03_select_reference.R picks
  # the value to use as ground truth.
  ref_lmax = 5,  # PC m.max on the full data
  # n = 6,801 makes the tests very powerful, so these are tiny: on the first
  # 150 genes, PC gave 5.7 parents per node at 1e-6, 0.8 at 1e-15 and 0.2 at
  # 1e-30. Larger alphas give hub-dominated graphs and very long runs.
  # The grid is fine in the middle so some alpha lands in avg_parents_range.
  pc_alphas = c(1e-40, 1e-30, 1e-25, 1e-20, 1e-18, 1e-16, 1e-14, 1e-12, 1e-11,
                1e-10, 1e-9, 1e-8, 1e-7, 1e-6),
  # GES penalty, as multiples of the BIC penalty log(n)/2 (pcalg's default).
  # On the first 150 genes: 3.9 parents per node at 4, 0.7 at 16.
  ges_lambda_mult = c(2, 3, 4, 6, 8, 12, 16, 32, 64),
  # Target density of the reference graphs: average number of parents per node
  # (edges / p, the same for every DAG in the CPDAG's class). The densest PC
  # graph with avg_parents <= the upper end is chosen (03_select_reference.R
  # warns if it falls below the lower end, i.e. the alpha grid needs refining);
  # GES is then matched to its edge count.
  # Originally c(4, 5), but on all 1,883 genes PC is far sparser than on the
  # 150-gene probe: 0.71 parents per node at 1e-16 (5.9 h), and alphas of
  # 1e-14 and above didn't finish in 24 h. GES reaches 4-5 only through hubs
  # (max degree 565 at x6). So the range follows PC's own density, and GES is
  # matched to it (about x32).
  avg_parents_range = c(0.5, 1),

  # Target sets (chosen once, from the PC reference) -------------------------
  target_seed = 2026,
  # Number of target sets of each size, as in the simulation study. Single
  # targets are a baseline: CML has nothing to coordinate with one target.
  n_target_sets = c("1" = 8, "2" = 7, "3" = 7, "4" = 7),
  # A node can be a target only if its degree in the reference is in this range
  # (so neighborhoods are neither empty nor hubs) ...
  target_degree_range = c(2, 10),
  # ... and its own reference neighborhood (itself + parents + children +
  # spouses) has a size in this range.
  nbhd_size_range = c(5, 25),
  # In every set of 2+ targets, no target is in another target's neighborhood
  # (always enforced; see targets_separated()), since CML's coordination only
  # helps when the targets' neighborhoods are separate.

  # Subsampling ---------------------------------------------------------------
  n_subsamples = 100,
  subsample_frac = 0.5,
  subsample_seed = 1000,
  lmax = 5,           # lmax for CML/SNL and PC m.max on each subsample
  mb_method = "MMPC",
  # Significance levels for the subsample runs. NULL means: use the alpha of
  # the selected PC reference. Give a vector to also tune them, e.g.
  # c(1e-6, 1e-4, 1e-2); every combination with mb_alphas is run.
  alphas = NULL,
  mb_alphas = NULL     # NULL means: the same as alpha
)

# Smoke-test mode (LSLEARN_REALDATA_SMOKE=1, see realdata/smoketest.R): a small
# gene subset and a handful of subsamples, to exercise every stage in minutes.
if (nzchar(Sys.getenv("LSLEARN_REALDATA_SMOKE"))) {
  realdata_settings <- modifyList(realdata_settings, list(
    smoke_p = 150,
    pc_alphas = c(1e-15, 1e-8),
    ges_lambda_mult = c(4, 16),
    avg_parents_range = c(2, 3.5),
    n_target_sets = c("1" = 2, "2" = 2),
    nbhd_size_range = c(3, 25),
    target_degree_range = c(1, 10),
    n_subsamples = 2,
    lmax = 3,
    ref_lmax = 3
  ))
}
