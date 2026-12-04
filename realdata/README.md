# Real-data study: subsample stability against a full-data reference

The Chu et al. scRNA-seq data have no ground truth, and the earlier
likelihood-based comparison (held-out log-likelihood of each target's
estimated parent set) ran into problems. This study replaces it:

1. **Reference graph.** Run the global PC algorithm on the *full* dataset
   and treat its CPDAG as the ground truth. Its significance level is tuned
   so that the graph is sparse: 0.5-1 parents per node on average
   (`avg_parents_range`; edges / p, the same for every DAG in the
   equivalence class). The first plan was 4-5, but on the full data PC
   can't get there in 24 h (see "Tuning the reference").
2. **Sensitivity.** Also fit GES on the full data, with its penalty matched to
   the PC reference's edge count, and score everything against both
   references. `reference_agreement.csv` shows how much the two references
   disagree with each other, which bounds how much any method can agree with
   both.
3. **Subsamples.** Draw 50% of the cells without replacement, many times. On
   each subsample, run CML, SNL (once per target set) and global PC (once),
   and score each against each reference around the target sets.

Because PC on a subsample is the same algorithm as the PC reference, the PC
reference favors it; the GES reference is the check on that.

## Data

6,801 cells (the old training and test sets stacked) × 1,883 high-CV genes
(`selected_vars.rds`, coefficient of variation ≥ 1.5, from the 2023-24
analysis). Counts are `log1p`-transformed before any test or score
(`transform` in `settings.R`; `"none"` reproduces the old raw-count runs).

## Stages

| Stage | Script | Where | Output (in the results directory) |
|---|---|---|---|
| 1 | `01_prepare_data.R` | locally, once | `realdata_counts.rds` (cells × genes, raw counts) |
| 2 | `02_reference.R <task>` | Hoffman array, one task per α / penalty | `reference/ref_<method>_<param>.rds` |
| 3 | `03_select_reference.R` | anywhere, once | `tuning_summary.csv`, `reference.rds`, `targets.rds`/`.csv`, `subsamples.rds`, `subsample_grid.csv` |
| 4 | `04_subsample.R <task>` | Hoffman array, one task per subsample × setting | `estimates/est_<task>.rds` |
| 5 | `05_compile.R` | anywhere, any time | `scores.rds`, `summary.csv`, `reference_agreement.csv` |

All settings are in [`settings.R`](settings.R). Paths come from
`config/config.R` (`realdata_raw_dir`, `realdata_dir`) or the environment
variables `LSLEARN_REALDATA_RAW`, `LSLEARN_REALDATA_DIR` and
`LSLEARN_REALDATA_DATA` (the prepared data file; defaults to
`<realdata_dir>/realdata_counts.rds`).

Stage 4 saves estimated graphs, not scores, so references can be added or
swapped later and rescored with stage 5 without re-running the subsamples.

## Tuning the reference

Stage 3 prints the tuning table and picks the largest PC α whose graph has
at most 1 parent per node on average (the top of `avg_parents_range`), and
warns if that graph has fewer than 0.5, meaning the α grid needs refining.
On the full data PC gave 0.21 parents per node at α = 1e-40, 0.51 at 1e-20
and 0.71 at 1e-16 (5.9 h); α = 1e-14 and above ran out the 24 h limit.
GES gave 4.57 at penalty ×6 but with a hub of degree 565, 0.86 at ×32 and
0.38 at ×64. With n = 6,801 the CI tests are
very powerful, so the α needed is tiny. On the first 150 genes, PC gave
5.7 parents per node at α = 1e-6 but 0.8 at α = 1e-15, so `pc_alphas` is a
grid of very small values. If every PC graph is too dense, or the chosen one
is at the edge of the grid, extend `pc_alphas`, run stage 2 for the new
values only (finished tasks are skipped), delete stage 3's outputs, and
re-run it.

By default the subsample runs use the reference's α for CML, SNL and PC, and
the same value for Markov blanket estimation. Set `alphas` / `mb_alphas` in
`settings.R` to run a grid instead.

## Running on Hoffman2

```bash
# Locally: prepare the data and copy it over
Rscript realdata/01_prepare_data.R
scp ~/lslearn-scratch/realdata/realdata_counts.rds hoffman2.oarc.ucla.edu:realdata/

# On Hoffman2, from ~/lslearn-scripts
mkdir -p logs
Rscript realdata/02_reference.R count            # number of reference tasks
sbatch --array=1-<count> hoffman/submit/realdata_reference.slurm
# when those finish:
LSLEARN_REALDATA_DIR=$SCRATCH/RealData LSLEARN_REALDATA_DATA=$HOME/realdata/realdata_counts.rds \
  Rscript realdata/03_select_reference.R           # prints the --array range for stage 4
sbatch --array=1-<N> hoffman/submit/realdata_subsample.slurm
LSLEARN_REALDATA_DIR=$SCRATCH/RealData Rscript realdata/05_compile.R
```

`$SCRATCH` is purged after 14 days: copy `reference.rds`, `targets.rds`,
`subsamples.rds`, `subsample_grid.csv` and `estimates/` to `$HOME` when
they're done.

## Target sets

Drawn at random (fixed seed) from the PC reference: 8 single targets and 7
sets each of 2, 3 and 4 targets. A gene is eligible if it has 2-10
neighbors in the reference and its own neighborhood (itself + parents +
children + spouses) has 5-25 genes. In every multi-target set the targets
are **separated**: no target is in another target's neighborhood, since
CML's coordination only helps when the neighborhoods are separate. Single
targets are a baseline. `targets.csv` also reports whether each set is still
separated under the GES reference (`separated_ges`).

## Smoke test

`Rscript realdata/smoketest.R` runs stages 2-5 on the first 150 genes with
two subsamples, in a temporary directory (needs the stage 1 output).

## Metrics

Computed as in the simulation study, with the reference CPDAG in place of
the true CPDAG (`score_target_set()` in `R/realdata_functions.R`, mirroring
`neighborhood_results()` in `R/helperfunctions.R`):

- **Node sets.** *Narrow*: the targets plus their parents, children and
  spouses in the reference. *Broad*: narrow plus every node the local
  algorithm considered (CML's nodes for CML and PC, SNL's for SNL).
- **`lslearn::allMetrics()`** on each: skeleton and v-structure TP/FP/FN
  (narrow and broad), parent-recovery counts including "potential" parents
  (broad), and the overall F1 (narrow). Its ancestor metrics need a true
  DAG, so they are not reported.
- **SHD** (`bnlearn::shd()`, narrow and broad), with CML's ancestral marks
  removed first.
- **F1s** use the formulas in `analysis/compile_results_sample.R`: skeleton
  and v-structure precision/recall/F1, and parent-recovery F1 *strict*
  (an undirected edge to a true parent counts as a miss) and *loose* (it
  counts as found). They are `NaN` when undefined, e.g. no v-structures in
  either graph; `summary.csv` averages with those dropped.
