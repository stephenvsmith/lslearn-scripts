#!/bin/bash
### Real-data study, stage 4: run global PC, CML and SNL on each 50% subsample.
### One array task per row of subsample_grid.csv (03_select_reference.R prints
### the --array range to use). Finished tasks exit immediately, and an
### unfinished task resumes from its cache, so resubmitting the same range
### only redoes what's missing.
###   sbatch --array=1-100 hoffman/submit/realdata_subsample.slurm
###   sbatch --qos=highp --time=7-00:00:00 --array=1-100 hoffman/submit/realdata_subsample.slurm
#SBATCH --job-name=rd-sub
#SBATCH --account=pi_qingzhou
#SBATCH --time=24:00:00
#SBATCH --ntasks=1
## Global PC at the reference alpha took 5.9 h on the full data with 8 cores;
## its skeleton search runs in parallel ("stable.fast"), CML/SNL use one core.
#SBATCH --cpus-per-task=8
#SBATCH --mem-per-cpu=2G
#SBATCH --array=1-100
#SBATCH --output=logs/realdata_sub.%A_%a

R_MODULE="R/4.4.1"
echo "Job ${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID} started on: $(hostname -s) $(date)"
module purge
module load "${R_MODULE}"

REPO_DIR="${HOME}/lslearn-scripts"
export LSLEARN_REALDATA_DIR="${LSLEARN_REALDATA_DIR:-${SCRATCH}/RealData}"
export LSLEARN_REALDATA_DATA="${LSLEARN_REALDATA_DATA:-${HOME}/realdata/realdata_counts.rds}"

cd "${REPO_DIR}" || exit 1
Rscript realdata/04_subsample.R "${SLURM_ARRAY_TASK_ID}"

echo "Job ${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID} ended on: $(hostname -s) $(date)"
