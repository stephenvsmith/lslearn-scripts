#!/bin/bash
### Real-data study, stage 2: fit the candidate reference graphs (global PC
### at each alpha, GES at each penalty) on the full dataset. One array task per
### value in realdata/settings.R; set --array to the count printed by
###   Rscript realdata/02_reference.R count
### Submit from the repository root after copying the prepared data to
### $HOME/realdata/realdata_counts.rds (see realdata/README.md):
###   mkdir -p logs
###   sbatch --array=1-23 hoffman/submit/realdata_reference.slurm
### Then run realdata/03_select_reference.R.
#SBATCH --job-name=rd-ref
#SBATCH --account=pi_qingzhou
#SBATCH --time=24:00:00
#SBATCH --ntasks=1
## PC's skeleton search runs in parallel ("stable.fast"); GES uses one core.
#SBATCH --cpus-per-task=8
#SBATCH --mem-per-cpu=2G
#SBATCH --array=1-23
#SBATCH --output=logs/realdata_ref.%A_%a

R_MODULE="R/4.4.1"
echo "Job ${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID} started on: $(hostname -s) $(date)"
module purge
module load "${R_MODULE}"

REPO_DIR="${HOME}/lslearn-scripts"
export LSLEARN_REALDATA_DIR="${LSLEARN_REALDATA_DIR:-${SCRATCH}/RealData}"
export LSLEARN_REALDATA_DATA="${LSLEARN_REALDATA_DATA:-${HOME}/realdata/realdata_counts.rds}"

cd "${REPO_DIR}" || exit 1
Rscript realdata/02_reference.R "${SLURM_ARRAY_TASK_ID}"

echo "Job ${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID} ended on: $(hostname -s) $(date)"
