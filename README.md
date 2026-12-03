# lslearn-scripts

Scripts for reproducing the simulation study in Smith & Zhou, "Coordinated
Multi-Neighborhood Learning on a Directed Acyclic Graph" (JMLR, 2026),
either locally or as SGE array jobs on
[UCLA's Hoffman2 cluster](https://www.hoffman2.idre.ucla.edu). The algorithms
themselves (CML, SNL) are implemented in the companion package
[`stephenvsmith/lslearn`](https://github.com/stephenvsmith/lslearn) (a
ground-up reimplementation that superseded the original `stephenvsmith/CML`
package this repo was originally written against — see
[Compatibility with `lslearn`](#compatibility-with-lslearn) below); this repo
only drives that package to generate data, run it against `bnlearn`
reference networks, and score the results.

For each simulation setting, data is generated from a `bnlearn` reference
network, then the global PC algorithm, Coordinated Multi-Neighborhood
Learning (CML), and Single Neighborhood Learning (SNL) are each run on
randomly selected target sets and scored against the true network structure
(skeleton/v-structure/parent-recovery F1, SHD, runtime, and CI test counts).

## Scope

This repo reproduces the **Section 4 simulation study**: the settings grid
(13 `bnlearn` networks, 3 significance levels for each of Mb and skeleton
recovery, 3 sample sizes, 3 datasets per setting) matches the paper exactly —
`run/initializekernel.R` builds the same 13-network, α/α_Mb ∈ {0.01,0.05,0.1}²,
n ∈ {500,1000,10000} grid described in the paper, and `analysis/compile_results_sample.R`
builds the F1/SHD/PRA summaries and plots behind Figures 2–4 and 8.

**Real-data study**: [`realdata/`](realdata/README.md) holds the revised
Section 5 case study on the Chu et al. scRNA-seq data. It replaces the old
cross-validated likelihood comparison with subsample stability against a
full-data reference graph (global PC, with GES as a sensitivity check).
The exact scripts behind Tables 1, 2, and 4 were not part of this
repository's source material, so they aren't reproduced here.

## Compatibility with `lslearn`

`R/helperfunctions.R` was written against the original `CML` package and has
been updated to run against `lslearn` (as of the `lslearn` `main` branch,
2026-09-04). Status:

**Works unchanged:** `cml()`, `snl()`, and `allMetrics()` — the functions
that produce every skeleton/v-structure/parent-recovery/ancestor F1 number
and SHD behind Figures 2–4 and 8 — kept compatible call signatures across
the migration. No changes were needed at these call sites.

**Patched locally:** `lslearn` renamed several functions this file called to
snake_case and made them internal-only (`getNeighborhoodMetrics` was
removed outright; `mbRecovery`, `mbRecoveryMetrics`, `getTotalMBTime`,
`getTotalMBTests` became unexported `mb_recovery()`, `mb_recovery_metrics()`,
`get_total_mb_time()`, `get_total_mb_tests()`; `check_neighbors_retrieval()`
was removed). `helperfunctions.R`'s "lslearn Compatibility Shims" section
ports these faithfully from `lslearn`'s own (unexported) source, and
`get_nbhds()` now uses this file's own `find_all_neighbors()` instead of the
removed C++ export.

**Markov Blanket test counts remain unreliable — do not trust them into a
combined total.** `lslearn::cml()` reports Mb estimation test counts
separately (`MBNumTests`), which looked like an opportunity to resolve the
paper's Section 4.1 caveat about being unable to obtain these values for the
local algorithms. It isn't: `lslearn`'s own
`construct_final_mb_list()` (`R/mb-estimation.R`) computes `MBNumTests` with
a line literally marked `# NEED TO FIX` in its source, and it visibly
undercounts — the extra `get_mb()` calls `augment_mb_algo()` runs for nodes
promoted from second- to first-order neighbor status via spouse detection
happen *after* that total is already computed, so their tests never get
counted. `run_cml()` does **not** add `MBNumTests` into CML's reported test
count; `NumTests` (skeleton tests only) is used alone, matching the paper's
original, honest basis. `additional_metrics()`'s `totalMBTests` column
(this file's `get_total_mb_tests()` shim, summed over the *final* merged
`mbList`) is more complete — it does pick up those promoted nodes — but
still omits the spouse-detection tests themselves, so treat it as a lower
bound, not an exact count, if you use it at all.

**Resolved — `sparsebnUtils`/`discretecdAlgorithm` removed:** `R/data_gen.R`
used to build its network/edge representation entirely on `sparsebnUtils`
(`edgeList`/`get.adjacency.matrix`/`to_igraph`/`as.sparse`/`to_edgeList`),
plus `discretecdAlgorithm` for the discrete-data branch. **Both packages
were archived by CRAN on 2024-04-12** and no longer install via
`install.packages()` — `sparsebnUtils` for unfixed issues, and
`discretecdAlgorithm` because it requires `sparsebnUtils`. This is almost
certainly why `lslearn` itself only depends on `bnlearn`/`MXM`/`Rcpp`/
`RcppArmadillo` now.

`data_gen.R` no longer references either package for the continuous/Gaussian
path — the only path this paper's published results use (see Scope, above).
Its `sparsebnUtils` calls didn't do anything `bnlearn`/`igraph` can't:
`edgeList`/`get.adjacency.matrix` was just a parent-index-list ↔
adjacency-matrix conversion (now `edgelist_to_adjmat()`/`adjmat_to_edgelist()`
in `data_gen.R`'s "Graph Utilities" section), and `as.sparse()` was only used
internally to attach randomly-generated coefficients to edges in a
self-consistent order (now `edgelist_to_weighted()`) — none of that requires
matching `sparsebnUtils`'s exact internal representation, just a fixed
convention on the R side, which these replacements define and use
consistently. `igraph` (still maintained) replaces the one remaining
graph-library need, a topological sort in `generate_dat()`.

The discrete-data branch (`data.row$data.type == 'discrete'`) is **not**
reimplemented — it was never exercised for this paper's published results
(the simulation study is entirely continuous/Gaussian; `data.type` is
hardcoded to `"continuous"` in `run/arraykernel.R`), and it now raises a
clear `stop()` explaining why, rather than silently depending on an
uninstallable package. Reimplementing discrete data generation (CPT
generation + ancestral sampling for a discrete DAG) natively is future work
if a later paper revision needs it.

## Notation

Script variable names map to the paper's notation as follows:

| Script variable | Paper notation | Meaning |
|---|---|---|
| `alpha`   | α_skel | significance level for CML/SNL/PC skeleton CI tests |
| `mb_alpha`| α_Mb   | significance level for Markov blanket (MMPC/SES) recovery |
| `algo`    | —      | Mb recovery algorithm (`MMPC` or `SES`; the paper's results use `MMPC`) |
| `net`     | —      | `bnlearn` network name |
| `n`       | n      | sample size |
| `ub`/`lb` | Unif(0.4, 0.75) | bounds for SEM edge coefficients |
| `high`/`low` | σ ~ Unif(0.1, 0.5) | bounds for noise variance (0.01–0.25) |

## Layout

```
R/          Core library code: data generation (data_gen.R) and the
            simulation/scoring helpers used by every run (helperfunctions.R)
run/        Entry points for one simulation study:
              initialize.R      -- one-time setup, builds sim_vals.csv
              initializekernel.R
              arrayscript.R     -- runs one setting (array_num) locally
              arraykernel.R
config/     config.example.R -- copy to config.R and fill in your paths
              (config.R is gitignored)
networks/   networks/rds/ -- bnlearn network .rds files (gitignored; see below)
hoffman/    Hoffman2-specific glue: hoffman_dirs.R, run_array.R, the
            submit/ SGE job scripts, and simprogress.sh
analysis/   Scripts for compiling and plotting results after a batch of
            simulations has finished
```

## Setup

1. Install R 4.4+, a C++ compiler toolchain, and the GNU Scientific Library
   (GSL) — required by `lslearn`. Then install the required packages:
   `tidyverse`, `bnlearn`, `igraph`, `gRbase`, `pcalg`, `parallel`, and
   [`lslearn`](https://github.com/stephenvsmith/lslearn) itself (not yet on
   CRAN — install with `pak::pak("stephenvsmith/lslearn")`). `lslearn` also needs
   `MXM`, which CRAN removed on 2026-11-03; install its last release from the
   archive first, with `remotes::install_version("MXM", version = "1.5.8")`.
   On R < 4.5, install `remotes::install_version("gsl", version = "2.1-8")`
   before that (MXM needs `energy`, which needs `gsl`, whose current release
   requires R >= 4.5). (`gRbase` is
   only needed for the `c.ratio > 0` multi-network-fusion path in
   `R/data_gen.R`, unused by the paper's own settings grid, but it's a live
   dependency of that code path.)
2. Download the 13 `bnlearn` reference networks used in the paper —
   `alarm`, `barley`, `insurance`, `arth150`, `andes`, `diabetes`, `link`,
   `mildew`, `hepar2`, `pigs`, `munin2`, `munin3`, `munin4` — from the
   [bnlearn Bayesian network repository](https://www.bnlearn.com/bnrepository/)
   as `.rds` files, and place them in `networks/rds/` (named e.g. `alarm.rds`,
   lowercase, matching `run/initializekernel.R`'s `net` list).
3. Copy `config/config.example.R` to `config/config.R` and set `home_dir`
   (the absolute path to this repo) and `scratch_dir` (where generated data
   and results should be written — expect several GB for the full grid).

## Running locally

All commands below assume your R working directory is the repository root
(`setwd()` there first, or launch R/RStudio with it as the project directory).

```r
source("run/initialize.R")   # one-time: builds sim_vals.csv in scratch_dir
source("run/arrayscript.R")  # runs the setting for array_num (default 1)
```

Both scripts read `config/config.R` relative to the working directory at the
moment they're sourced, so run them in the same session from the repo root —
`initialize.R` restores the working directory to the repo root when it
finishes, and `arrayscript.R` itself `setwd()`s into `scratch_dir` at the
end (that's expected; it's meant to be the last thing run in a session, or
run standalone via `Rscript run/arrayscript.R`).

To run every setting, loop over `array_num` (1 to `nrow(sim_vals.csv)`),
either by editing `array_num` in `run/arrayscript.R` and re-sourcing it, or
by running it fresh per setting with `Rscript run/arrayscript.R` after
setting `array_num` via an environment variable or command-line argument of
your own. Each `array_num` selects one incomplete row of `sim_vals.csv`
(tracked via `completed_sims.txt`/`in_process_sims.txt` in `scratch_dir`),
so you can also just re-run the same command repeatedly (e.g. in a shell
loop) to work through the whole grid.

## Running on Hoffman2

See [hoffman/README.md](hoffman/README.md) for the full walkthrough. In
short: clone this repo to `$SCRATCH/lslearn-scripts`, run `run/initialize.R`
once to build `sim_vals.csv`, then `qsub hoffman/submit/submit_array.sh`
with `-t` set to the number of rows in `sim_vals.csv` — each array task runs
one setting via `hoffman/run_array.R` → `run/arraykernel.R`.

## Analyzing results

Once a batch of simulations has produced per-setting `.rds` result files,
`analysis/compile_results.R` combines them into one `results_final.rds`,
`analysis/checking_results.R` reports on completion status, and
`analysis/compile_results_sample.R` / `analysis/extraplots.R` /
`analysis/savephotos.R` build the F1/SHD/PRA summary tables and plots
(Figures 2–4 and 8 in the paper). These scripts have hardcoded personal
paths (`~/Desktop/...`, `~/Dropbox/...`) at the top — update them to point
at your own results and output directories before running. They also
reproduce the paper's filtering (neighborhood size in [8, 20], edge count in
[3, 20], `mb_alpha == 0.01`, `algo == "MMPC"`) — adjust `analysis/compile_results_sample.R`'s
filter variables at the top if you want unfiltered or differently filtered
results.

### PC orientation fix (December 2026)

Results produced before this fix scored global PC with every directed edge
reversed: `run_global_pc()` kept pcalg's `amat`, which points column → row,
while the truth CPDAG and CML/SNL's output point row → col. PC's
v-structure, parent-recovery (PRA), overall F1 and SHD columns are wrong in
those results; PC's skeleton columns and every CML, SNL and Markov blanket
column are correct. New results carry `pc_amat_fixed = TRUE`.

To correct existing results without re-running CML/SNL,
`analysis/rescore_pc.R` re-runs PC on each finished setting's data
(regenerating it with the original seeds if scratch has purged it),
re-scores it with the simulation's own metric code, and writes corrected
copies to `<results>/pc_rescored/`. It patches a setting only if scoring
the re-run graph the old way reproduces every stored PC value exactly. On
Hoffman2:

```bash
N=$(Rscript analysis/rescore_pc.R "$SCRATCH/ResultsFullTargetsV2" count)
sbatch --array=1-$N --export=ALL,LSLEARN_RESULTS_NAME=ResultsFullTargetsV2 hoffman/submit/rescore_pc.slurm
Rscript analysis/rescore_pc_report.R "$SCRATCH/ResultsFullTargetsV2"
```

Then compile from `pc_rescored/` instead of the original files.

## Development

Pre-commit hooks (shellcheck, an R parse check, and general whitespace/YAML
hygiene) are configured in [.pre-commit-config.yaml](.pre-commit-config.yaml):

```sh
pip install pre-commit
pre-commit install
```

CI (`.github/workflows/ci.yml`) runs the same shellcheck and R parse check —
both block the build. It also runs `styler` and `lintr` for feedback, but
these are advisory-only (they report, they don't fail CI): these scripts
were carried over from an existing reproducibility repo, so reformatting
every file to tidyverse style isn't worth the churn — the parse check is
the real correctness gate.
