# Running on Hoffman2

This directory holds everything needed to run the simulation study as SGE
array jobs on [UCLA's Hoffman2 cluster](https://www.hoffman2.idre.ucla.edu).

## Slurm migration (November 2026)

Hoffman2 moved from CentOS 7 / Grid Engine to Rocky Linux 9 / Slurm in
November 2026. Log in at `hoffman2.oarc.ucla.edu`. The Grid Engine notes
further down describe the legacy cluster; on the new one:

| Grid Engine | Slurm |
|---|---|
| `qrsh -l h_rt=1:00:00,h_data=4G` | `srun --time=1:00:00 --mem=4G --pty bash -l` |
| `qsub submit/submit_array.sh` | `sbatch submit/submit_array.slurm` |
| `myjobs` / `qstat` | `squeue --me` |
| `qdel <id>` | `scancel <id>` |
| `-l highp` | `--qos=highp` (only if your group has nodes on the Slurm cluster) |
| `$SGE_TASK_ID` | `$SLURM_ARRAY_TASK_ID` |

- **Jobs need a Slurm account:** `--account=pi_<PI's username>`.
- **Time limits:** 24 hours on shared nodes; 14 days with `--qos=highp`.
- **Rebuild the R library.** Home and scratch are shared with the legacy
  cluster, but packages compiled on CentOS 7 won't load on Rocky Linux 9.
  The new cluster's `R/4.4.1` module (built with the system gcc 11.4.1)
  sets `R_LIBS_USER` to its own library, `~/R/4.4.1/gcc-11.4.1_intel-2024.1.0`,
  so remove any `R_LIBS_USER` line left in `~/.Renviron` from the legacy
  setup. The `gcc`, `gsl` and `nlopt` modules below don't exist on the new
  cluster; only `cmake` does.
- **Install `MXM` from the CRAN archive.** CRAN removed it on 2026-11-03, so
  `install.packages()` reports it as unavailable and `lslearn` then fails to
  install. Run `remotes::install_version("MXM", version = "1.5.8")` before
  installing `lslearn`. Before that, install `gsl` 2.1-8 with
  `remotes::install_version("gsl", version = "2.1-8")`: the current release
  requires R >= 4.5, and MXM needs it through `energy`. 2.1-8 builds against
  the system GSL 2.6 without the `DESCRIPTION` edit described below.
  `nloptr` builds its own NLopt with the `cmake/4.3.2` module loaded.
- **Start job scripts with `module purge`.** The default login environment
  loads an Intel compiler module that conflicts with many applications.
- **`#SBATCH` lines don't expand variables**, and Slurm won't create the
  `--output` directory, so `mkdir -p logs` before submitting.

See IDRE's [Computing with Slurm](https://www.hoffman2.idre.ucla.edu/Using-H2/Computing/Computing-Slurm.html)
page for details.

## Environment setup (legacy Grid Engine cluster)

`lslearn`'s full dependency chain (`igraph`, `pcalg` + Bioconductor `graph`/
`RBGL`, `MXM` + `Rfast`/`Rfast2`/`energy`/`nloptr`/`lme4`/`bigmemory`, and
`lslearn` itself) took substantial trial and error to get building and
*loading* cleanly on this cluster. The short version, so this doesn't need
re-deriving on a fresh account:

**Use `gcc/10.2.0` + `R/4.4.1`, not the newest R available.** `R/4.6.0`
(the newest at the time this was worked out) has removed `PREXPR` from its
C API, which several CRAN packages in this dependency chain still
reference internally — they compile fine but fail to *load* with
`undefined symbol: PREXPR`. `modules_lookup -m R` shows which gcc version
pairs with which R version; `R/4.4.1` via `gcc/10.2.0` is the combination
that actually works end-to-end.

```bash
module load gcc/10.2.0
module load R/4.4.1
module load gsl/2.6       # for the R gsl/energy packages
module load nlopt/2.7.1   # for nloptr -- builds without it, but then fails
                           # to load (unresolved libnlopt.so.0)
module load cmake/3.19.5  # to build igraph and RcppParallel/Rfast

# gcc/10.2.0's module sets CC/CXX but not FC/F77 -- without these, any
# package with Fortran source (energy, Rfast, lme4's minqa dep) fails to
# compile:
export FC=/u/local/compilers/gcc/10.2.0/bin/gfortran
export F77=/u/local/compilers/gcc/10.2.0/bin/gfortran

# Personal R library, made version-independent and persistent so you don't
# have to re-export it (and re-discover why R CMD INSTALL is trying to
# write to a system directory) every new session:
echo 'R_LIBS_USER=~/R/library' >> ~/.Renviron
export R_LIBS_USER=~/R/library
mkdir -p "$R_LIBS_USER"
```

A couple of dependencies needed more than a module load:

- **`igraph`**: the modern CRAN release links against GLPK, and this
  cluster's *default* (non-module) GLPK build is incompatible at the
  symbol level (`undefined symbol: glp_at_error`). IDRE maintains a tested
  fix for this — see
  [their KB article](https://support.idre.ucla.edu/helpdesk/KB/View/76902445-installation-of-package-igraph-in-r):
  download the igraph source tarball, apply
  `/u/local/apps/igraph/HOW_TO_INSTALL_IN_R/configure.patch`, then
  `R CMD INSTALL` the patched tree.
- **`gsl`** (the R package `energy` depends on): the current CRAN release
  declares `Depends: R (>= 4.5.0)` for no code reason we could find (it's a
  thin C wrapper) — download it, relax that line in `DESCRIPTION`, and
  `R CMD INSTALL` directly. Its `ellint.c` also calls
  `gsl_sf_ellint_D_e()` with the wrong argument count *only* if it
  accidentally links against this system's non-module GLPK-adjacent GSL;
  against the `gsl/2.6` module (make sure it's actually loaded — `which
  gsl-config` should point into `/u/local/apps/gsl/2.6/...`, not
  `/usr/bin`) the original unpatched call is already correct.
- **`Rfast`**: fails with `'tbb::task' has not been declared` — a known
  GCC 9/10 + modern (oneTBB) `RcppParallel` conflict in libstdc++'s
  Parallel STL backend. Fix: add
  `CXX17FLAGS += -D_GLIBCXX_USE_TBB_PAR_BACKEND=0` to `~/.R/Makevars`.
- **`~/.R/Makevars`** should otherwise be empty/absent — a stale one left
  over from earlier troubleshooting caused unrelated build failures.

With all of that in place, `remotes::install_github("stephenvsmith/lslearn")`
(after `Sys.unsetenv("GITHUB_PAT")` if you hit a spurious "Bad credentials"
error — a stale `GITHUB_PAT` env var breaks anonymous access to public
repos) installs and `library(lslearn)` loads cleanly.

## Recommended workflow

1. Clone this repository to `$HOME/lslearn-scripts` — code belongs in
   `$HOME` (persistent, backed up), not `$SCRATCH` (purged after 14 days).
2. Download the bnlearn network `.rds` files you need into
   `$HOME/lslearn-scripts/networks/rds/` (see the top-level README).
3. Run `run/initialize.R` once (interactively, or via `Rscript`) to build
   `sim_vals.csv` in your results directory — this defines one simulation
   setting per row/array task.
4. Submit `hoffman/submit/submit_array.sh` with `qsub`, after adjusting
   `-t 1-N:1` to match the number of rows in `sim_vals.csv` and the
   `-M` address to your own email. Each array task calls
   `hoffman/run_array.R`, which wires up `run/arraykernel.R` for that task.
5. Use `hoffman/simprogress.sh` to check on progress while jobs run.

## Row-collision bug (fixed) and how to recover from it

Earlier versions of `run/arraykernel.R` picked each task's row via
`incomplete[min(array_num, length(incomplete))]`, using the raw
`SGE_TASK_ID` as a positional index into the shrinking list of incomplete
settings. `sim_vals.csv` is ordered with `n` varying slowest (all `n=500`
rows first, then `n=1000`, then `n=10000`), and the smaller-`n` settings
finish fast — so the incomplete pool quickly shrinks to roughly the size of
just the `n=10000` tier. **Once the incomplete count drops below a task's
own `SGE_TASK_ID` — true for the entire back half of a large array as soon
as the fast tier drains — every such task's `min()` clamps to the exact
same index**, so they all silently claim the *same* row and corrupt each
other's data files mid-write. This isn't a rare race; it was observed
corrupting 13 concurrent tasks on one row in a single run.

`run/arraykernel.R` now claims a row via `dir.create()` on a
`claims/<row>/` marker directory, which is atomic even on this shared
filesystem: if the directory already exists, another task has that row,
and the claiming task re-reads what's actually still incomplete and tries
again rather than trusting a stale computation. `claims/` (not
`in_process_sims.txt`, which is now written only for
`hoffman/simprogress.sh`'s reporting) is the authoritative record of what's
spoken for.

**If you already ran the old logic and suspect collisions** (check
`logs/joblog.*` for `Error in scan(...)`/`read.table(...)` — a classic
symptom of reading a file another task is still writing; cross-reference
which rows multiple tasks claimed via `grep -l "Array Number (System): N "
logs/joblog.*` for a given row `N`), clean up before resubmitting:
```bash
Rscript hoffman/cleanup_incomplete.R "$SCRATCH/ResultsSample-<mm-yy>"
```
This removes the `data/` directory and any partial per-trial
`results_<row>_<num>.rds` caches for every row not yet in
`completed_sims.txt`, so the next submission regenerates them cleanly.
Stale `in_process_sims.txt` entries from the old logic don't need editing —
the new code doesn't consult that file for row selection at all, only
`completed_sims.txt` and the `claims/` directory listing (which won't exist
yet on your first run under the new code, so every incomplete row is
immediately available).

**Genuine future stragglers** (a task claims a row, then gets killed by
`h_rt`/`h_data` before finishing) now show up as an orphaned
`claims/<row>/` directory with no matching entry in `completed_sims.txt`.
Free it for retry by removing that specific directory:
```bash
rmdir "$SCRATCH/ResultsSample-<mm-yy>/claims/<row>"
```

## `hoffman/submit/legacy/`

The scripts in `submit/legacy/` are the original per-algorithm Hoffman job
scripts (`finalResults.R`, `rwsims.R`, `SNL.R`, `CML.R`, `PC.R`,
`arrayscripthoffman.R`, ...) kept for reference. Their target R scripts
predate the `run/arrayscript.R` + `run/arraykernel.R` consolidation and are
not part of this repository, so they won't run as-is — either point them at
your own copies of those drivers, or prefer `submit/submit_array.sh` above.
Hardcoded scratch paths in these legacy scripts have been replaced with
`$SCRATCH` so they work under any Hoffman2 account.
