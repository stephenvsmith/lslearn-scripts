# Only the tidyverse packages this file actually uses (dplyr, stringr,
# readr) -- not the full tidyverse meta-package. This pipeline never calls
# ggplot2 (that's only used by the analysis/ scripts, run off-cluster after
# pulling results back), so it doesn't need ggplot2's ragg dependency,
# which needs system font-rendering libraries (freetype/harfbuzz/fontconfig)
# that often aren't available on HPC compute images.
library(dplyr,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)
library(stringr,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)
library(readr,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)
library(bnlearn,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)
library(pcalg,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)
library(parallel,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)
# The CML package was migrated to https://github.com/stephenvsmith/lslearn.
# cml()/snl()/allMetrics() kept the same call signatures; a handful of other
# functions this file used (getNeighborhoodMetrics, mbRecovery,
# mbRecoveryMetrics, getTotalMBTime, getTotalMBTests, check_neighbors_retrieval)
# were renamed and made internal-only, or removed outright -- see the
# "lslearn Compatibility Shims" section below for replacements.
library(lslearn,quietly=TRUE,verbose = FALSE,warn.conflicts = FALSE)

# DAG Info -------------------------------------------------------------

# Build the file structure for this simulation setting and get network info
# Obtain network information and simulated data
get_network_DAG <- function(net){
  current_wd <- getwd() # Save the current working directory to return to at the end
  setwd(rds_dir) # Go to the directory with the network .rds files

  if (paste0(net,".rds") %in% list.files()){
    network <- readRDS(paste0(net,".rds"))
    p <- length(names(network))
    node_names <- names(network)
  } else {
    stop('Invalid Network Name')
  }

  true_dag <- amat(network) # Get the adjacency matrix of the true DAG

  network_cpdag <- cpdag(network) # Get the CPDAG of the true DAG (bnlearn)
  true_cpdag <- amat(network_cpdag) # Adjacency matrix of the true CPDAG

  setwd(current_wd) # Return to original working directory

  return(list(
    "net"=net,
    "p"=p,
    "node_names"=node_names,
    "network"=network,
    "true_dag"=true_dag,
    "cpdag"=true_cpdag
  ))
}


# Simulation Data Functions -----------------------------------------------

# Function responsible for generating the data for the simulation setting
simulation_data_creation <- function(){
  # Check to see if the data has been generated already
  go_to_dir("data")
  sims_not_created <- check_sims_created()
  # Generate Data
  if (sims_not_created){
    sims_text_output()
    gdg <- generate.data.grid(data.grid,
                              out.dir=getwd(),
                              array_num=array_num,
                              verbose=FALSE,
                              path.start=home_dir)

    cat("finished",file = paste0(net,"_",array_num,"/marker.txt"))
  } else {
    Sys.sleep(3)
  }
  setwd("..") # Return to the original directory
}

# Check whether or not simulations have been created so they do not have to be created again
check_sims_created <- function(){
  sim_file <- paste0(net,"_",array_num)
  if (dir.exists(sim_file)){
    files <- list.files(sim_file) # Get the list of files in this directory
    sims_not_created <- !any(str_detect(files,"data[[:digit:]]+.txt"))
  } else {
    sims_not_created <- TRUE
  }
  return(sims_not_created)

}

# Provides a text output for which datasets are being created
sims_text_output <- function(){
  q1 <- format(paste("Generating Datasets for",net),width = 35,justify = "left")
  q2 <- format(paste("U.B. Variance:",data.grid$high),width = 20,justify = "centre")
  q3 <- format(paste("U.B. Coefs:",data.grid$ub),width = 20,justify = "centre")
  q4 <- format(paste("n =",data.grid$n.obs),width = 10,justify = "centre")
  cat(q1,"|",q2,"|",q3,"|",q4,"\n")
}

# Grab dataframe for network at given sample size
grab_data <- function(df_num){
  go_to_dir("data")
  go_to_dir(paste0(net,"_",array_num))
  check <- check_file(paste0("data",df_num,".txt"))
  if (!check){
    cat("The data did not pass the check. File size:",file.size(paste0("data",df_num,".txt")),"\n")
  } else {
    cat("The data did pass the check. File size:",file.size(paste0("data",df_num,".txt")),"\n")
  }
  df <- read.table(paste0("data",df_num,".txt"))
  colnames(df) <- network_info$node_names
  setwd("../..")
  return(df)
}

# Checks whether or not the file with the data for the current setting exists
check_file <- function(f_name){
  files <- list.files()
  i <- 0
  while (!(file.exists("marker.txt")) & i < 20){
    i <- i + 1
    Sys.sleep(3)
    files <- list.files()
  }
  return(f_name %in% list.files())
}

# Target functions --------------------------------------------------------

# Function to obtain targets of various sizes for the network \
check_targets_defined_get_targets <- function(net_info){
  # Determine whether or not targets have been defined
  if (!file.exists(paste0("targets_",net,".rds"))){
    targets <- get_targets(net_info$p)
    saveRDS(targets,paste0("targets_",net,".rds"))
  } else {
    targets <- readRDS(paste0("targets_",net,".rds"))
    cat("Targets for",net,"obtained from file.\n")
  }

  return(targets)
}

# Internal function to create the list of targets
get_targets <- function(p){
  max_targets_per_category <- 8
  if (p<max_targets_per_category){
    max_targets_per_category <- p
  }
  # Generate a list of matrices containing targets sets of various sizes
  targets <- lapply(1:max_targets,function(num){
    if (p<200){
      target_options <- combn(1:p,num)
      return(target_options[,sample(1:ncol(target_options),max_targets_per_category)])
    } else {
      targets <- matrix(nrow = num,ncol = max_targets_per_category)
      for (j in 1:max_targets_per_category){
        targets[,j] <- sample(1:p,num)
      }
      return(targets)
    }
  })
  # Create final list containing all combinations of targets
  final_target_list <- list()
  # Add individual targets first
  final_target_list <- c(final_target_list,targets[[1]])
  offset <- length(final_target_list)
  j <- 1
  # Add remaining sets of targets
  for (i in 2:max_targets){
    while (j < ncol(targets[[i]])){
      final_target_list[[offset+j]]<-targets[[i]][,j]
      j <- j + 1
    }
    offset <- length(final_target_list)
    j <- 1
  }

  return(final_target_list)
}


# Global PC -----------------------------------------------------

# Run global PC
run_global_pc <- function(df,trial_num){

  # Lists to store results
  time_diff <- list()
  lmax_list <- list()
  num_tests <- list()

  if (file.exists(paste0("pc_",array_num,"_",trial_num,"_results.rds"))){
    cat("We are loading PC algorithm results from a saved file ... ")
    return(readRDS(paste0("pc_",array_num,"_",trial_num,"_results.rds")))
  }

  largest_possible_sepset <- 5
  if (!str_detect(network_info$net,"munin")){
    pc_test_file <- paste0("pc_",array_num,"_tests.txt")
    v <- TRUE
    sink(file = pc_test_file)
  } else {
    v <- FALSE
  }
  start <- Sys.time()
  pc.fit <- as(pc(suffStat = list(C = cor(df), n = n),
                  indepTest = gaussCItest, ## indep.test: partial correlations
                  alpha=alpha, labels = network_info$node_names,
                  verbose = v,m.max=largest_possible_sepset),"amat")
  end <- Sys.time()
  # pcalg's "amat" (type amat.cpdag) points column -> row: pc.fit[b, a] = 1,
  # pc.fit[a, b] = 0 means a -> b. The truth (bnlearn's amat(cpdag())) and
  # cml()/snl()'s amat point row -> col, so transpose before any comparison.
  # Results before this fix scored PC with every directed edge reversed
  # (v-structure, PRA, overall F1 and SHD; skeleton metrics were unaffected);
  # analysis/rescore_pc.R corrects them.
  pc.fit <- t(unclass(pc.fit))
  if (!str_detect(network_info$net,"munin")){
    sink(file = NULL)
    pc_log <- get_pc_log_stats(pc_test_file)
    lmax_list$PC <- pc_log$lmax
    num_tests$PC <- pc_log$n_tests
    unlink(pc_test_file) # can be several GB for large networks at n = 10000
  } else {
    lmax_list$PC <- 5
    num_tests$PC <- NA
  }

  diff <- end - start
  units(diff) <- "secs"
  time_diff$PC <- diff

  pc_res <- list(
    "pc"=pc.fit,
    "time_diff"=time_diff,
    "lmax"=lmax_list,
    "num_tests"=num_tests
  )
  saveRDS(pc_res,paste0("pc_",array_num,"_",trial_num,"_results.rds"))

  return(pc_res)
}




# PC Helpers --------------------------------------------------------------

# From pcalg::pc()'s verbose log (one line per CI test, e.g.
# "x= 1  y= 2  S= 3 4 : pval = 0.12"), get the number of tests (lines with a
# p-value) and the largest separating set tested (numbers between "S=" and
# ":"). The file is read in chunks: for large networks at n = 10000 it can
# hold millions of lines, and reading it whole (as the old get_lmax() and
# get_pc_test_num() did, once each) ran tasks out of memory.
get_pc_log_stats <- function(file, chunk_lines = 1e5){
  con <- file(file, open = "r")
  on.exit(close(con))
  n_tests <- 0
  lmax <- 0
  repeat {
    lines <- readLines(con, n = chunk_lines)
    if (length(lines) == 0) break
    n_tests <- n_tests + sum(str_detect(lines, "pval = [0-9]"))
    sep_sets <- str_extract(lines, "S= .* :")
    sep_sets <- sep_sets[!is.na(sep_sets)]
    if (length(sep_sets) > 0) lmax <- max(lmax, str_count(sep_sets, "[0-9]+"))
  }
  list(lmax = lmax, n_tests = n_tests)
}


# CML ---------------------------------------------------------------

run_cml_target <- function(t,df,num,results_pc,algo,curr_dir){
  output_text(t,num,algo,"cml")
  setwd(curr_dir)
  if (file.exists(paste0("cml_",array_num,"_",num,"_",paste(t,collapse = "_"),"_results.rds"))){
    cat("Downloaded\n")
    return(readRDS(paste0("cml_",array_num,"_",num,"_",paste(t,collapse = "_"),"_results.rds")))
  }

  # Run CML
  results <- run_cml(t,df,num,results_pc,algo)
  saveRDS(results,paste0("cml_",array_num,"_",num,"_",paste(t,collapse = "_"),"_results.rds"))
  return(results)
}

run_snl_target <- function(t,df,num,results_pc,algo,curr_dir){
  output_text(t,num,algo,"snl")
  setwd(curr_dir)
  if (file.exists(paste0("snl_",array_num,"_",num,"_",paste(t,collapse = "_"),"_results.rds"))){
    cat("Downloaded\n")
    return(readRDS(paste0("snl_",array_num,"_",num,"_",paste(t,collapse = "_"),"_results.rds")))
  }
  # Run SNL
  results <- run_snl(t,df,num,results_pc,algo)

  saveRDS(results,paste0("snl_",array_num,"_",num,"_",paste(t,collapse = "_"),"_results.rds"))
  return(results)
}

# CML Helpers -------------------------------------------------------

run_cml <- function(t,df,num,results_pc,algo){
  # Set initial values for lmax and start timer
  val_lmax <- results_pc$lmax$PC
  lmax <- max(1,val_lmax)
  results_pc$lmax[["CML"]] <- lmax
  true_dag <- network_info$true_dag
  start <- Sys.time()
  # Run CML
  cml_result <- cml(data=df,
                              targets=t,
                              lmax=lmax,
                              tol=alpha,
                              mb_tol=mb_alpha,
                              method=algo,
                              verbose = FALSE)
  end <- Sys.time()
  # Record values
  diff <- end - start
  units(diff) <- "secs"
  results_pc$time_diff[["CML"]] <- diff
  # NumTests is skeleton tests only, matching the paper's existing basis for
  # this figure (Section 4.1: local-algorithm test counts exclude Mb
  # estimation). Do NOT add cml_result$MBNumTests here: lslearn's own
  # construct_final_mb_list() (R/mb-estimation.R) marks that computation
  # "# NEED TO FIX" -- it undercounts whenever a spouse is promoted to a
  # first-order neighbor, since the additional get_mb() call this triggers
  # (in augment_mb_algo()) runs after MBNumTests has already been totaled.
  # additional_metrics()'s totalMBTests column (get_total_mb_tests() over
  # the final, fully-merged mbList) is a more complete count -- it does pick
  # up those extra get_mb() calls -- but still omits the spouse-detection
  # tests themselves, so treat it as a lower bound, not authoritative
  # either. Report both separately rather than trusting either into a
  # single combined total.
  results_pc$num_tests[["CML"]] <- cml_result$NumTests
  check_anc_edge_markings(cml_result$amat,
                          paste0(result_dir,"/anc_edge_errors.txt"),
                          array_num)
  results <- neighborhood_results(t,cml_result,results_pc,num)
  return(results)
}

run_snl <- function(t,df,num,results_pc,algo){
  # Set initial values for max. sep. set size and start timer
  val_lmax <- results_pc$lmax$PC
  lmax <- max(1,val_lmax)
  true_dag <- network_info$true_dag
  start <- Sys.time()
  # Run SNL
  snl_result <- snl(data=df,
                            targets=t,
                            lmax=lmax,
                            tol=alpha,
                            mb_tol = mb_alpha,
                            method = algo,
                            verbose = FALSE)
  end <- Sys.time()
  diff <- end - start
  units(diff) <- "secs"
  snl_result$time_diff <- diff
  snl_result$lmax<- lmax
  results <- neighborhood_results_pc(t,snl_result,num)

  return(results)
}

# lslearn Compatibility Shims -----------------------------------------------
# The functions below were exported by the old CML package and used
# throughout this file. In lslearn they were renamed to snake_case and made
# internal (@noRd), or (getNeighborhoodMetrics) removed entirely. Ported here
# faithfully from lslearn's own (unexported) R/mb-estimation.R and
# R/mb-metrics.R as of 2026-09, so the analysis pipeline below keeps working
# against the public API. If lslearn re-exports these in the future, these
# shims can be deleted and the call sites below reverted to the package
# versions.

# Was getNeighborhoodMetrics() (previously implemented in the package's
# metrics.cpp). Reports the size of a neighborhood and its edge count
# (skeleton, i.e. undirected/directed edges each counted once) for the
# `size`/`num_edges` columns used throughout the results.
get_neighborhood_metrics <- function(ground_narrow){
  skel <- ((ground_narrow + t(ground_narrow)) > 0) * 1
  data.frame(
    size = nrow(ground_narrow),
    num_edges = sum(skel) / 2
  )
}

# lslearn R/mb-metrics.R: get_connections(), get_spouses(), spouse_recovery()
get_connections <- function(g, target){
  which(g[target, ] == 1 | g[, target] == 1)
}

get_spouses <- function(g, children, target){
  sort(
    unique(
      unlist(
        lapply(children, function(child) {
          child_parents <- which(
            g[, child] == 1 & g[child, ] == 0 &
              g[target, ] == 0 & g[, target] == 0
          )
          setdiff(child_parents, target)
        })
      )
    )
  )
}

spouse_recovery <- function(g, target){
  children <- which(g[target, ] == 1 & g[, target] == 0)
  get_spouses(g, children, target)
}

# Was mbRecovery(): full Markov Blanket TP/FN/FP, summed across targets
mb_recovery_target <- function(ref, est, target){
  ref_nodes <- get_connections(ref, target)
  est_nodes <- get_connections(est, target)
  ref_nodes <- c(ref_nodes, spouse_recovery(ref, target))
  c(
    "mb_tp" = length(intersect(ref_nodes, est_nodes)),
    "mb_fn" = length(setdiff(ref_nodes, est_nodes)),
    "mb_fp" = length(setdiff(est_nodes, ref_nodes))
  )
}

mb_recovery <- function(ref, est, targets){
  recovery_list <- lapply(targets, function(t) mb_recovery_target(ref, est, t))
  recovery_vec <- Reduce("+", recovery_list)
  data.frame(t(recovery_vec))
}

# Was mbRecoveryMetrics(): MB recovery broken down by children/parents/spouses
mb_recovery_metrics_list <- function(ref, est, targets){
  lapply(targets, function(target) {
    mb_nodes <- get_connections(est, target)
    children <- which(ref[target, ] == 1 & ref[, target] == 0)
    parents <- which(ref[, target] == 1 & ref[target, ] == 0)
    spouses <- get_spouses(ref, children, target)
    data.frame(
      "mb_children_fn" = sum(!(children %in% mb_nodes)),
      "mb_children_tp" = sum(children %in% mb_nodes),
      "mb_parents_fn" = sum(!(parents %in% mb_nodes)),
      "mb_parents_tp" = sum(parents %in% mb_nodes),
      "mb_spouses_fn" = sum(!(spouses %in% mb_nodes)),
      "mb_spouses_tp" = sum(spouses %in% mb_nodes),
      "mb_total_fp" = sum(!(mb_nodes %in% c(children, parents, spouses)))
    )
  })
}

mb_recovery_metrics <- function(ref, est, targets){
  metrics_list <- mb_recovery_metrics_list(ref, est, targets)
  df <- as.data.frame(do.call(rbind, metrics_list))
  if (nrow(df) == 1) {
    df
  } else {
    df <- apply(df, 2, unlist)
    data.frame(t(colSums(df)))
  }
}

# Was getTotalMBTime()/getTotalMBTests(): operate on a cml()/snl() `mbList`,
# a named list of get_mb()-style results each holding $time and $n_tests.
# NOTE on reliability: this sums n_tests/time over the FINAL, fully-merged
# mbList (which does include nodes promoted from second- to first-order
# neighbor status via spouse detection), so it's more complete than
# cml_result$MBNumTests (see the long comment in run_cml(), above -- that
# figure is computed earlier in lslearn's pipeline and misses exactly those
# promoted nodes' own get_mb() calls). Still, this omits the spouse-
# detection CI tests themselves (capture_spouses() in lslearn), which aren't
# attached to any single node's mbList entry -- so totalMBTests/totalMBEstTime
# below are a lower bound on true Mb-estimation cost, not an exact count.
get_total_mb_time <- function(mb_list){
  sum(sapply(mb_list, function(mb) mb[["time"]]))
}

get_total_mb_tests <- function(mb_list){
  sum(sapply(mb_list, function(mb) mb[["n_tests"]]))
}

create_target_directory <- function(t){
  go_to_dir(paste0("Target",ifelse(length(t)>1,"s",""),"=",paste(t,collapse = ",")))
  return()
}


# Result Functions --------------------------------------------------------

get_nbhds <- function(t,local_result){
  # Gather all the neighborhood nodes (true). check_neighbors_retrieval() was
  # a CML-package C++ export that no longer exists in lslearn; find_all_neighbors()
  # (General Functions, below) computes the same parents/children/spouses
  # union directly from the true DAG in R.
  nbhd <- find_all_neighbors(t,network_info$true_dag)
  ### First, we look at the results using only the true neighborhoods (narrow)
  # Add the target to the neighborhood set
  nbhd <- sort(unique(c(t,nbhd)))

  ### Second, we consider the results on the union of the estimated neighborhood
  ### nodes and the true nodes
  nbhd_broad <- union(nbhd,local_result$Nodes)

  return(
    list(
      "narrow"=nbhd,
      "broad"=nbhd_broad
    )
  )
}

# Return the matrices we need to compare for our metrics
get_ref_mats <- function(nbhds,pc_results,local_result,get_pc=TRUE){
  # Get PC matrix around narrow neighborhood
  pc_mat_narrow<-NULL
  pc_mat_broad<-NULL
  if (get_pc){
    pc_mat_narrow <- matrix(pc_results$pc,
                            nrow = network_info$p)[nbhds$narrow,nbhds$narrow]
    pc_mat_broad <- matrix(pc_results$pc,
                           nrow = network_info$p)[nbhds$broad,nbhds$broad]
  }

  # Remove all ancestral edges from consideration
  local_mat <- local_result$amat
  n_dim <- nrow(local_mat)
  for (i in 1:n_dim){
    for (j in i:n_dim){
      if (local_mat[i,j]>1){
        if (local_mat[j,i]<=1){
          cat("Local matrix i,j val:",local_mat[i,j],"\n")
          cat("Local matrix j,i val:",local_mat[j,i],"\n")
          warning("Improperly set ancestral edge from local algorithm")
        }
        local_mat[i,j] <- local_mat[j,i] <- 0
      }
    }
  }

  # Ground truth graph from narrow neighborhood
  # subgraph of CPDAG is Ground Truth
  true_neighborhood_graph_narrow <- network_info$cpdag[nbhds$narrow,nbhds$narrow]
  # local algorithm's narrow graph
  local_mat_narrow <- local_result$amat[nbhds$narrow,nbhds$narrow]
  local_mat_narrow_shd <- local_mat[nbhds$narrow,nbhds$narrow]

  ### Broad neighborhood graphs
  true_neighborhood_graph_broad <- network_info$cpdag[nbhds$broad,nbhds$broad]
  local_mat_broad <- local_result$amat[nbhds$broad,nbhds$broad]
  local_mat_broad_shd <- local_mat[nbhds$broad,nbhds$broad]

  ### Fix matrices if only one node
  if (length(nbhds$narrow)==1){
    if(get_pc) {pc_mat_narrow <- as.matrix(pc_mat_narrow,nrow=1,ncol=1)}
    local_mat_narrow <- as.matrix(local_mat_narrow,nrow=1,ncol=1)
    true_neighborhood_graph_narrow <- as.matrix(true_neighborhood_graph_narrow,
                                                nrow=1,ncol=1)
  }
  if (length(nbhds$broad)==1){
    if (get_pc) {pc_mat_broad <- as.matrix(pc_mat_broad,nrow=1,ncol=1)}
    local_mat_broad <- as.matrix(local_mat_broad,nrow=1,ncol=1)
    true_neighborhood_graph_broad <- as.matrix(true_neighborhood_graph_broad,
                                               nrow=1,ncol=1)
  }
  return(
    list(
      "ground_narrow"=true_neighborhood_graph_narrow,
      "ground_broad"=true_neighborhood_graph_broad,
      "pc_narrow"=pc_mat_narrow,
      "pc_broad"=pc_mat_broad,
      "local_narrow"=local_mat_narrow,
      "local_broad"=local_mat_broad,
      "local_narrow_shd"=local_mat_narrow_shd,
      "local_broad_shd"=local_mat_broad_shd
    )
  )
}

get_result_metrics <- function(targets,graphs,nbhds,method='cml'){
  if (method=='pc'){
    g_narrow <- graphs$pc_narrow
    g_broad <- graphs$pc_broad
  } else {
    g_narrow <- graphs$local_narrow
    g_broad <- graphs$local_broad
  }
  # Get these results for CML
  results_narrow <- allMetrics(g_narrow,
                               graphs$ground_narrow,
                               sapply(targets,function(t) {
                                 which(nbhds$narrow==t)-1
                               }),
                               network_info$true_dag,
                               nbhds$narrow-1,
                               algo=method,which_nodes = "narrow",verbose = FALSE) %>%
    select(contains("skel"),contains("_v_"),contains("F1"))
  results_broad <- allMetrics(g_broad,
                              graphs$ground_broad,
                              sapply(targets,function(t) {
                                which(nbhds$broad==t)-1
                              }),
                              network_info$true_dag,
                              nbhds$broad-1,
                              algo=method,which_nodes = "broad",verbose = FALSE)
  results_broad <- results_broad %>%
    select(contains("skel"),contains("_v_"),contains("pra"),contains("ancestor"))

  if (method=='pc'){
    results_broad <- results_broad %>% select(-contains("ancestor"))
  }

  results <- cbind(results_narrow,results_broad)
  return(results)
}

# Return neighborhood information as well as Markov Blanket Recovery and FCI rules
# usage metrics
additional_metrics <- function(graphs,local_result,pc_result,
                               targets,nbhds,method='cml'){
  if (method=='cml') {
    ### General information about the neighborhood (see "lslearn Compatibility Shims")
    nbhd_metrics <- get_neighborhood_metrics(graphs$ground_narrow)
    ### Markov Blanket Recovery metrics
    # Markov Blanket Recovery TP, FN, FP
    mb_metrics <- mb_recovery(network_info$cpdag,local_result$referenceDAG,targets)
    # MB children FN, TP; MB parents FN, TP; MB spouses FN, TP; MB Total FP
    mb_metrics_add <- mb_recovery_metrics(network_info$cpdag,
                                        local_result$referenceDAG,targets)
    # Time and Tests given by MXM function
    mb_time <- get_total_mb_time(local_result$mbList)
    mb_tests <- get_total_mb_tests(local_result$mbList)

    ### Statistics for the amount of times each FCI rule was used. Sized
    # dynamically rather than hardcoded to 11 (rule0..rule10): lslearn's
    # RulesUsed is a 12-element vector (CML.h's rules_used), one more than
    # the old CML package's 11 -- the extra slot (rule11) counts the
    # circle-tail rule (CML::ruleCircleTail, lslearn commit 6c88197) added
    # for the Theorem 5 proof fix (3). Deriving the column count avoids silently
    # mis-labeling (or crashing on) columns if this changes again upstream.
    rule_usage <- t(data.frame(local_result$RulesUsed))
    dimnames(rule_usage) <- list(NULL,paste0("rule",seq_len(ncol(rule_usage))-1))

    ### Combine results so far
    results <- cbind(nbhd_metrics,mb_metrics,mb_metrics_add,
                     mb_time,mb_tests,rule_usage)
    ### Add previously collected results about tests, timing, lmax, and nbhds
    results <- results %>%
      mutate(pc_num_tests=pc_result$num_tests[["PC"]],
             cml_num_tests=pc_result$num_tests[["CML"]],
             pc_time=pc_result$time_diff[["PC"]],
             cml_time=pc_result$time_diff[["CML"]]) %>%
      mutate(pc_lmax = pc_result$lmax$PC,
             cml_lmax=pc_result$lmax[["CML"]]) %>%
      mutate(totalMBEstTime=mb_time,
             totalMBEstTimeInclusive=local_result$mbEstTime,
             totalMBTests=mb_tests,
             totalSkeletonTime=local_result$totalSkeletonTime,
             targetSkeletonTimes=paste(local_result$targetSkeletonTimes,collapse = ","),
             totalcpptime=local_result$totalTime,
             nodes_narrow=paste(nbhds$narrow,collapse = ","),
             nodes_broad=paste(nbhds$broad,collapse = ","),
             nodes_local_est=paste(local_result$Nodes,collapse = ",")
      )
  } else {
    ### Simplified results data for SNL
    results <- data.frame(
      snl_time=as.numeric(local_result$time_diff),
      snl_lmax=local_result$lmax,
      snl_num_tests=local_result$NumTests,
      snl_rule0=local_result$rules_used[1],
      snl_rule1=local_result$rules_used[2],
      snl_rule2=local_result$rules_used[3],
      snl_rule3=local_result$rules_used[4],
      snl_rule4=local_result$rules_used[5],
      targetSkeletonTimes=paste(local_result$targetSkeletonTimes,collapse = ","),
      totalcpptime=local_result$totalTime
    )

  }

  return(results)
}

# Add values for number of tests and timing (everything should be in seconds),
# Maximum size of separating set, simulation setting values, targets, trial number,
# Network information, timing and testing for MB estimation, timing breakdown for steps
clean_modify_results <- function(results,num,t){
  results <- results %>%
    mutate(sim_number=array_num,
           alpha=alpha,
           mb_alpha=mb_alpha,
           algo=algo,
           net=net,
           n=n,
           ub=ub,
           high=high,
           trial_num=num,
           num_targets=length(t),
           targets=paste(t,collapse = ","),
           p=network_info$p,
           net_edges=sum(network_info$true_dag)) %>%
    select(sim_number,net,p,net_edges,trial_num,n,alpha,mb_alpha,algo,ub,high,
           num_targets,targets,contains("nodes"),size,num_edges,
           contains("cml"),contains("mb",ignore.case=FALSE),contains("pc"),
           contains("time"),contains("tests"),starts_with("rule"))
  return(results)
}

# TODO: Fix this
# Idea: remove all ancestral edges and go from there
get_shd <- function(ref_mat,est_mat){
  p <- nrow(ref_mat)
  ref_g <- bnlearn::empty.graph(nodes=as.character(1:p))
  est_g <- bnlearn::empty.graph(nodes=as.character(1:p))
  colnames(ref_mat) <- rownames(ref_mat) <- as.character(1:p)
  colnames(est_mat) <- rownames(est_mat) <- as.character(1:p)
  amat(ref_g) <- ref_mat
  amat(est_g,check.cycles=FALSE) <- est_mat
  shd_res <- bnlearn::shd(learned = est_g,true = ref_g)
  return(shd_res)
}

# Compile all results about the simulation for CML
neighborhood_results <- function(t,cml_result,pc_results,num){
  # Obtain narrow and broad neighborhoods
  nbhd <- get_nbhds(t,cml_result)
  # Obtain narrow and broad matrices from algorithms and reference
  mats <- get_ref_mats(nbhd,pc_results,cml_result)

  # Compare results
  # Returns the following:
  # Skeleton FP, FN, TP
  # V-Structure FP, FN, TP
  # PRA FP, FN, TP, Potential (Undirected edge in at least one of the graphs)
  # Ancestors Correct, Missing, Missing Orientation, Reversed Orientation, Falsely Oriented Edge, Falsely added connection
  # Overall F1 Score
  cml_metrics <- get_result_metrics(t,mats,nbhd)
  pc_metrics <- get_result_metrics(t,mats,nbhd,'pc')
  if (length(nbhd)>0){
    pc_metrics$pc_narrow_shd <- get_shd(mats$ground_narrow,mats$pc_narrow)
    pc_metrics$pc_broad_shd <- get_shd(mats$ground_broad,mats$pc_broad)
    cml_metrics$cml_narrow_shd <- get_shd(mats$ground_narrow,mats$local_narrow_shd)
    cml_metrics$cml_broad_shd <- get_shd(mats$ground_broad,mats$local_broad_shd)
  } else {
    pc_metrics$pc_narrow_shd <- 0
    pc_metrics$pc_broad_shd <- 0
    cml_metrics$cml_narrow_shd <- 0
    cml_metrics$cml_broad_shd <- 0
  }


  add_results <- additional_metrics(mats,cml_result,pc_results,t,nbhd)

  # Combine results
  results <- cbind(cml_metrics,pc_metrics,add_results)
  results <- clean_modify_results(results,num,t)

  return(results)
}

neighborhood_results_pc <- function(t,snl_result,num){
  # Obtain narrow and broad neighborhoods
  nbhd <- get_nbhds(t,snl_result)
  # Obtain narrow and broad matrices from algorithms and reference
  mats <- get_ref_mats(nbhd,NULL,snl_result,get_pc = FALSE)

  snl_results <- get_result_metrics(t,mats,nbhd,method = 'snl')
  snl_results$snl_narrow_shd <- get_shd(mats$ground_narrow,mats$local_narrow)
  snl_results$snl_broad_shd <- get_shd(mats$ground_broad,mats$local_broad)
  add_results <- additional_metrics(mats,snl_result,pc_results,
                                    t,nbhd,method = 'snl') %>%
    mutate(trial_num=num,
           targets=paste(t,collapse = ","))
  results <- cbind(snl_results,add_results)

  return(results)
}

# General Functions -------------------------------------------------------

go_to_dir <- function(file){
  if (!dir.exists(file)){
    dir.create(file)
  }
  setwd(file)
}

find_neighbors <- function(t,true_dag){
  # Parents of node t
  parents <- which(true_dag[,t]==1)
  # Children of node t
  children <- which(true_dag[t,]==1)
  # Spouses share the same children
  spouses <- c()
  for (c in children){ # loop through all of t's children
    # Find all parents of current child
    potential <- which(true_dag[,c]==1)
    # Add all parents that are not t to spouses
    spouses <- c(spouses,potential[potential!=t])
  }
  return(unique(c(parents,children,spouses)))
}

find_all_neighbors <- function(t,true_dag){
  if (length(t)==1){
    return(find_neighbors(t,true_dag))
  } else {
    neighbors <- lapply(t,find_neighbors,true_dag=true_dag)
    all_neighbors <- sort(unique(unlist(neighbors)))
    return(all_neighbors)
  }
}

# Check whether these simulations have been completed
check_completion <- function(dir){
  if (!dir.exists(dir)){
    return(NULL)
  } else {
    current_wd <- getwd()
    setwd(dir)
    rds_files <- list.files(pattern = "*.rds$")
    file_l <- length(rds_files)
    if (file_l==0){
      setwd(current_wd)
      return(NULL)
    } else if (file_l==1){
      cat("Simulations Completed. Name of file:",rds_files," ")
      results <- readRDS(rds_files)
      cat("Number of rows from file:",nrow(results),"\n")
      setwd(current_wd)
      return(results)
    } else {
      stop("Something wrong with simulation completion check code.")
    }
  }
}

output_text <- function(t,num,algo,method){
  q1 <- format(paste("Tols.:",paste0(alpha,",",mb_alpha)),width = 21,justify = "centre")
  q2 <- format(paste("Net:",net),width = 25,justify = "centre")
  q3 <- format(paste("Sample N:",data.grid$n.obs),width = 15,justify = "centre")
  q4 <- format(paste("Algo:",method),width = 10,justify = "centre")
  q5 <- format(paste("MB Algo:",algo),width = 14,justify = "centre")
  q6 <- format(paste("Targets:",paste(t,collapse=",")),width = 23,justify = "left")
  q7 <- format(paste("Dataset:",num),width = 15,justify = "centre")
  cat(q1,"|",q2,"|",q3,"|",q4,"|",q5,"|",q6,"|",q7,"\n")
}

check_anc_edge_markings <- function(G,file_name,sim_num){
  for (i in 1:nrow(G)){
    for (j in 1:ncol(G)){
      if ((G[i,j] %in% c(2,3)) && (G[j,i]==1)){
        cat("Incorrect ancestral labels for",sim_num,"\n",file = file_name)
        return()
      }
    }
  }
}
