#!/usr/bin/env bash
set -uo pipefail

# remote/submit.sh transfers this helper as run.sh. It is not invoked directly.
if [[ $# -ne 5 ]]; then
    echo "Usage: run.sh CASE_FILE JOB_DIR CFD_PREFIX MPI_PROCESSES PROFILE" >&2
    exit 2
fi

CASE_FILE="$1"
JOB_DIR="$2"
CFD_PREFIX="$3"
MPI_PROCESSES="$4"
PROFILE="$5"
STATUS="$JOB_DIR/job.status"
PID_FILE="$JOB_DIR/job.pid"
LOG="$JOB_DIR/job.log"

mkdir -p "$JOB_DIR"

cleanup() {
    rm -f "$PID_FILE"
}

cancel_job() {
    printf '{"state":"cancelled","exit_code":143,"profile":"%s"}\n' \
        "$PROFILE" >"$STATUS"
    exit 143
}

trap cleanup EXIT
trap cancel_job HUP INT TERM

printf '%s\n' "$$" >"$PID_FILE"
printf '{"state":"running","profile":"%s"}\n' "$PROFILE" >"$STATUS"
: >"$LOG"

if (
    env -u CUDA_HOME -u CUDA_PATH -u CUDACXX -u CUDAHOSTCXX \
        LD_LIBRARY_PATH="$CFD_PREFIX/lib" \
        "$CFD_PREFIX/bin/mpiexec" -n "$MPI_PROCESSES" \
        "$CFD_PREFIX/bin/femx-cfd" run "$CASE_FILE"
) >>"$LOG" 2>&1; then
    exit_code=0
    state=complete
else
    exit_code=$?
    state=failed
fi

printf '{"state":"%s","exit_code":%d,"profile":"%s"}\n' \
    "$state" "$exit_code" "$PROFILE" >"$STATUS"
exit "$exit_code"
