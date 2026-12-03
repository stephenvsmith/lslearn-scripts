### Local configuration for lslearn-scripts.
###
### Copy this file to config/config.R and fill in your own paths.
### config/config.R is gitignored so your personal paths are never committed.
###
### home_dir    - where this repository lives (contains R/, run/, networks/)
### scratch_dir - where simulation output (generated data + results) is written

home_dir <- "~/dev/lslearn-scripts"
scratch_dir <- "~/lslearn-scratch"

### Real-data study (realdata/; see realdata/README.md). Environment
### variables LSLEARN_REALDATA_RAW / LSLEARN_REALDATA_DIR override these.
### realdata_raw_dir - folder with datTrain.csv, datTest.csv, selected_vars.rds
###                    (only read by realdata/01_prepare_data.R)
### realdata_dir     - where the prepared data and all real-data results go
realdata_raw_dir <- "~/Dropbox/Academics/Research/Code/Real Dataset"
realdata_dir <- "~/lslearn-scratch/realdata"
