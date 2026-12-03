### Functions for the real-data study (realdata/). Sourced by every stage.
###
### Graph convention used throughout: an adjacency matrix A over the p genes
### with A[i, j] = 1, A[j, i] = 0 meaning i -> j, and A[i, j] = A[j, i] = 1
### meaning i - j (undirected). This is lslearn's convention for cml()/snl()
### output. pcalg's as(pc_fit, "amat") is the TRANSPOSE (column -> row), so
### run_pc() transposes it; GES's essgraph is already row -> col. CML can also
### mark ancestral (non-adjacent) relations with values 2/3; those are dropped
### before scoring (see clean_graph()), as in the simulation study's SHD.
###
### Graphs are stored sparsely, as list(p, i, j, v) holding the nonzero
### entries of A, so a 1883 x 1883 matrix isn't saved for every run.

suppressPackageStartupMessages({
  library(pcalg)
  library(lslearn)
})

# Paths ---------------------------------------------------------------------

# Where the prepared data and all results live. Environment variables (set by
# the Slurm scripts) take precedence over config/config.R.
realdata_paths <- function(repo_dir = getwd()) {
  cfg <- new.env()
  cfg_file <- file.path(repo_dir, "config/config.R")
  if (file.exists(cfg_file)) sys.source(cfg_file, envir = cfg)
  get_cfg <- function(name) if (exists(name, envir = cfg)) get(name, envir = cfg) else ""

  out_dir <- Sys.getenv("LSLEARN_REALDATA_DIR", unset = get_cfg("realdata_dir"))
  if (!nzchar(out_dir)) {
    stop("Set realdata_dir in config/config.R or the LSLEARN_REALDATA_DIR environment variable.")
  }
  out_dir <- path.expand(out_dir)
  data_file <- Sys.getenv("LSLEARN_REALDATA_DATA",
                          unset = file.path(out_dir, "realdata_counts.rds"))
  list(
    out_dir = out_dir,
    raw_dir = path.expand(Sys.getenv("LSLEARN_REALDATA_RAW", unset = get_cfg("realdata_raw_dir"))),
    data_file = path.expand(data_file),
    ref_dir = file.path(out_dir, "reference"),
    est_dir = file.path(out_dir, "estimates"),
    work_dir = file.path(out_dir, "work")
  )
}

# Data ----------------------------------------------------------------------

# Prepared counts (cells x genes, integer) -> transformed numeric matrix.
load_realdata <- function(paths, settings) {
  if (!file.exists(paths$data_file)) {
    stop("No prepared data at ", paths$data_file, ". Run realdata/01_prepare_data.R first.")
  }
  counts <- readRDS(paths$data_file)
  if (!is.null(settings$smoke_p)) counts <- counts[, seq_len(settings$smoke_p)]
  x <- switch(settings$transform,
              log1p = log1p(counts),
              none = counts * 1,
              stop("Unknown transform: ", settings$transform))
  storage.mode(x) <- "double"
  x
}

# Sparse graphs ---------------------------------------------------------------

to_sparse <- function(A) {
  nz <- which(A != 0, arr.ind = TRUE)
  list(p = nrow(A), i = unname(nz[, 1]), j = unname(nz[, 2]), v = unname(A[nz]))
}

to_dense <- function(g) {
  A <- matrix(0L, g$p, g$p)
  A[cbind(g$i, g$j)] <- g$v
  A
}

# Submatrix of g over `nodes` (in that order), without building the full matrix.
sub_amat <- function(g, nodes) {
  k <- length(nodes)
  m <- matrix(0, k, k)
  keep <- g$i %in% nodes & g$j %in% nodes
  if (any(keep)) m[cbind(match(g$i[keep], nodes), match(g$j[keep], nodes))] <- g$v[keep]
  m
}

# Drop CML's ancestral marks (value > 1 in either direction) so only
# adjacencies remain. Returns the cleaned graph and how many pairs were dropped.
clean_graph <- function(g) {
  bad <- g$v > 1
  if (!any(bad)) return(list(graph = g, n_ancestral = 0L))
  pair_key <- function(a, b) paste(pmin(a, b), pmax(a, b))
  drop_pairs <- unique(pair_key(g$i[bad], g$j[bad]))
  keep <- !(pair_key(g$i, g$j) %in% drop_pairs)
  list(graph = list(p = g$p, i = g$i[keep], j = g$j[keep], v = g$v[keep]),
       n_ancestral = length(drop_pairs))
}

# Nodes adjacent (any edge type) to any of `nodes`.
adjacent_to <- function(g, nodes) {
  sort(unique(c(g$j[g$i %in% nodes], g$i[g$j %in% nodes])))
}

# Directed parents (v -> t, not undirected) of node t.
parents_of <- function(g, t) {
  into <- g$i[g$j == t & g$v == 1]
  out <- g$j[g$i == t & g$v == 1]
  setdiff(into, out)
}

# Fitting -------------------------------------------------------------------

# Global PC (order-independent "stable" skeleton). Returns the graph in the
# row -> col convention plus timing and the number of CI tests.
run_pc <- function(x, alpha, lmax, num_cores = 1) {
  start <- Sys.time()
  fit <- pc(suffStat = list(C = cor(x), n = nrow(x)),
            indepTest = gaussCItest, alpha = alpha, labels = colnames(x),
            m.max = lmax, skel.method = "stable.fast", numCores = num_cores,
            verbose = FALSE)
  secs <- as.numeric(difftime(Sys.time(), start, units = "secs"))
  A <- t(unclass(as(fit, "amat")))  # pcalg's amat is column -> row
  dimnames(A) <- NULL
  levels_run <- which(fit@n.edgetests > 0)
  list(graph = to_sparse(A), time = secs, n_tests = sum(fit@n.edgetests),
       lmax_reached = if (length(levels_run)) max(levels_run) - 1 else 0)
}

# GES with an L0-penalized Gaussian likelihood; lambda_mult scales pcalg's
# default BIC penalty log(n)/2. Forward and backward phases only: pcalg's
# default also runs the "turning" phase and iterates, which took over 10
# minutes on 150 of these genes versus 3 seconds without it.
run_ges <- function(x, lambda_mult) {
  start <- Sys.time()
  score <- new("GaussL0penObsScore", scale(x), lambda = lambda_mult * log(nrow(x)) / 2)
  fit <- ges(score, phase = c("forward", "backward"), iterate = FALSE)
  secs <- as.numeric(difftime(Sys.time(), start, units = "secs"))
  A <- as(fit$essgraph, "matrix") * 1L  # row -> col already
  dimnames(A) <- NULL
  list(graph = to_sparse(A), time = secs, n_tests = NA_real_, lmax_reached = NA_real_)
}

# Density of a CPDAG/PDAG. avg_parents = edges / p is the average number of
# parents per node in any DAG represented by the graph.
graph_density <- function(g) {
  ij <- cbind(g$i, g$j)
  key <- paste(g$i, g$j)
  rev_key <- paste(g$j, g$i)
  undirected <- key %in% rev_key
  n_undirected <- sum(undirected) / 2
  n_directed <- sum(!undirected)
  n_edges <- n_undirected + n_directed
  deg <- tabulate(c(ij[undirected & g$i < g$j, ], ij[!undirected, ]), nbins = g$p)
  in_deg <- tabulate(g$j[!undirected], nbins = g$p)
  data.frame(p = g$p, n_edges = n_edges, n_directed = n_directed,
             n_undirected = n_undirected, avg_parents = n_edges / g$p,
             frac_isolated = mean(deg == 0),
             avg_degree_connected = if (any(deg > 0)) mean(deg[deg > 0]) else 0,
             max_degree = max(deg), max_directed_parents = max(in_deg))
}

# Targets -------------------------------------------------------------------

# Reference neighborhood of a target set: targets, their adjacents, and
# spouses (other parents of their directed children).
children_of <- function(g, t) {
  setdiff(g$j[g$i == t & g$v == 1], g$i[g$j == t & g$v == 1])
}

reference_nbhd <- function(g, targets) {
  adj <- adjacent_to(g, targets)
  children <- unique(unlist(lapply(targets, function(t) children_of(g, t))))
  spouses <- unlist(lapply(children, function(ch) parents_of(g, ch)))
  sort(unique(c(targets, adj, spouses)))
}

# TRUE when no target lies in another target's own reference neighborhood
# (target + parents + children + spouses). CML's coordination can only help
# when the targets' neighborhoods are separate.
targets_separated <- function(g, targets) {
  if (length(targets) < 2) return(TRUE)
  all(vapply(targets, function(t) {
    !any(setdiff(targets, t) %in% reference_nbhd(g, t))
  }, logical(1)))
}

# Draw target sets from the reference graph: n_target_sets[k] sets of size k.
# A node is eligible when its degree is in target_degree_range and its own
# reference neighborhood size is in nbhd_size_range; a set of 2+ targets is
# kept only if its targets are separated (targets_separated()).
select_targets <- function(g, settings, max_tries = 1e5) {
  set.seed(settings$target_seed)
  deg <- vapply(seq_len(g$p), function(v) length(adjacent_to(g, v)), numeric(1))
  nbhd_size <- vapply(seq_len(g$p), function(v) length(reference_nbhd(g, v)), numeric(1))
  pool <- which(deg >= settings$target_degree_range[1] & deg <= settings$target_degree_range[2] &
                  nbhd_size >= settings$nbhd_size_range[1] &
                  nbhd_size <= settings$nbhd_size_range[2])
  if (length(pool) == 0) {
    stop("No node meets both target_degree_range and nbhd_size_range in the reference.")
  }
  cat(length(pool), "eligible target nodes\n")

  out <- list()
  for (k_chr in names(settings$n_target_sets)) {
    k <- as.integer(k_chr)
    need <- settings$n_target_sets[[k_chr]]
    got <- list()
    tries <- 0
    while (length(got) < need && tries < max_tries && length(pool) >= k) {
      tries <- tries + 1
      cand <- sort(pool[sample.int(length(pool), k)])
      if (any(vapply(c(out, got), identical, logical(1), cand))) next
      if (targets_separated(g, cand)) got[[length(got) + 1]] <- cand
    }
    if (length(got) < need) {
      warning("Only found ", length(got), " of ", need, " separated target sets of size ", k, ".")
    }
    out <- c(out, got)
  }
  out
}

# Scoring -------------------------------------------------------------------
# Mirrors the simulation study (R/helperfunctions.R: neighborhood_results(),
# get_ref_mats(), get_result_metrics(), get_shd()), with the reference CPDAG
# in place of the true CPDAG:
#   narrow = targets + parents + children + spouses in the reference
#   broad  = narrow + every node the local algorithm considered (CML's nodes
#            for CML and PC, SNL's for SNL, as in the simulation)
# lslearn::allMetrics() gives skeleton and v-structure counts on both,
# parent-recovery (PRA) counts on broad, and the overall F1 on narrow. Its
# ancestor metrics need a true DAG, which doesn't exist here, so they're
# dropped. SHD is bnlearn::shd() with CML's ancestral marks removed. F1s use
# the formulas in analysis/compile_results_sample.R.

# bnlearn SHD between two small adjacency matrices (as get_shd() in
# R/helperfunctions.R).
get_shd <- function(ref_mat, est_mat) {
  k <- nrow(ref_mat)
  nm <- as.character(seq_len(k))
  dimnames(ref_mat) <- dimnames(est_mat) <- list(nm, nm)
  ref_g <- bnlearn::empty.graph(nodes = nm)
  est_g <- bnlearn::empty.graph(nodes = nm)
  bnlearn::amat(ref_g) <- ref_mat
  bnlearn::amat(est_g, check.cycles = FALSE) <- est_mat
  bnlearn::shd(learned = est_g, true = ref_g)
}

# allMetrics() on one node set, with the algorithm prefix stripped.
node_set_metrics <- function(est, ref, targets, nodes, which_nodes) {
  k <- length(nodes)
  res <- allMetrics(sub_amat(est, nodes), sub_amat(ref, nodes),
                    match(targets, nodes) - 1,
                    true_dag = matrix(0, k, k), nbhd = seq_len(k) - 1,
                    verbose = FALSE, algo = "x", which_nodes = which_nodes)
  names(res) <- sub("^x_", "", names(res))
  res[, !grepl("ancestors", names(res)), drop = FALSE]
}

# Score one estimated graph against the reference around one target set.
# `local_nodes`: the nodes the local algorithm considered (its `Nodes`).
score_target_set <- function(est, ref, targets, local_nodes) {
  narrow <- reference_nbhd(ref, targets)
  broad <- sort(union(narrow, local_nodes))
  m_narrow <- node_set_metrics(est, ref, targets, narrow, "narrow")
  m_broad <- node_set_metrics(est, ref, targets, broad, "broad")
  est_clean <- clean_graph(est)$graph
  ref_narrow <- sub_amat(ref, narrow)
  out <- cbind(
    data.frame(size = length(narrow),
               num_edges = sum((ref_narrow + t(ref_narrow))[upper.tri(ref_narrow)] > 0),
               size_broad = length(broad)),
    m_narrow[, grepl("skel|_v_|overall_f1", names(m_narrow)), drop = FALSE],
    m_broad[, grepl("skel|_v_|pra", names(m_broad)), drop = FALSE],
    data.frame(narrow_shd = get_shd(ref_narrow, sub_amat(est_clean, narrow)),
               broad_shd = get_shd(sub_amat(ref, broad), sub_amat(est_clean, broad)))
  )
  add_f1_columns(out)
}

# Precision/recall/F1 exactly as in analysis/compile_results_sample.R
# (NaN when undefined, e.g. no v-structures in either graph).
add_f1_columns <- function(d) {
  for (nb in c("narrow", "broad")) {
    for (m in c("skel", "v")) {
      col <- function(s) d[[paste(nb, m, s, sep = "_")]]
      tp <- col("tp")
      fp <- col("fp")
      fn <- col("fn")
      d[[paste(nb, m, "precision", sep = "_")]] <- tp / (tp + fp)
      d[[paste(nb, m, "recall", sep = "_")]] <- tp / (tp + fn)
      d[[paste(nb, m, "f1", sep = "_")]] <- 2 * tp / (2 * tp + fp + fn)
    }
  }
  tp <- d$pra_tp
  fp <- d$pra_fp
  fn <- d$pra_fn
  pot <- d$pra_potential
  d$pra_precision_strict <- tp / (tp + fp)
  d$pra_recall_strict <- tp / (tp + fn + pot)
  d$pra_f1_strict <- 2 * tp / (2 * tp + fp + fn + pot)
  d$pra_precision_loose <- (tp + pot) / (tp + pot + fp)
  d$pra_recall_loose <- (tp + pot) / (tp + pot + fn)
  d$pra_f1_loose <- 2 * (tp + pot) / (2 * (tp + pot) + fp + fn)
  d
}
