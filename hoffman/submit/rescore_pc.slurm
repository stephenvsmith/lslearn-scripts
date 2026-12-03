#!/bin/bash
### Re-score global PC in finished simulation results (see
### analysis/rescore_pc.R): one array task per finished setting. Set --array
### to the count printed by
###   Rscript analysis/rescore_pc.R "$SCRATCH/<results name>" count
### and submit from the repository root:
###   mkdir -p logs
###   sbatch --array=1-<count> --export=ALL,LSLEARN_RESULTS_NAME=<results name> hoffman/submit/rescore_pc.slurm
### Finished tasks exit immediately, so resubmitting only redoes what's missing.
### Then: Rscript analysis/rescore_pc_report.R "$SCRATCH/<results name>"
#SBATCH --job-name=rescore-pc
#SBATCH --account=pi_qingzhou
## Only PC is re-run, but at n = 10000 on the larger networks that alone can
## take hours.
#SBATCH --time=24:00:00
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem-per-cpu=8G
#SBATCH --array=1-351
#SBATCH --output=logs/rescore_pc.%A_%a

R_MODULE="R/4.4.1"
echo "Job ${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID} started on: $(hostname -s) $(date)"
module purge
module load "${R_MODULE}"

REPO_DIR="${HOME}/lslearn-scripts"
export LSLEARN_RESULTS_NAME="${LSLEARN_RESULTS_NAME:-ResultsFullTargetsV2}"
RESULTS="${SCRATCH}/${LSLEARN_RESULTS_NAME}"
echo "Results directory: ${RESULTS}"

cd "${REPO_DIR}" || exit 1
Rscript analysis/rescore_pc.R "${RESULTS}" "${SLURM_ARRAY_TASK_ID}" "${REPO_DIR}"

echo "Job ${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID} ended on: $(hostname -s) $(date)"
