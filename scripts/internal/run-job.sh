#!/usr/bin/env bash
set -uo pipefail

# remote/submit.sh transfers this helper as run.sh. It is not invoked directly.
if [[ $# -ne 3 ]]; then
    echo "Usage: run.sh CASE_DIR CFD_PREFIX MPI_PROCESSES" >&2
    exit 2
fi

CASE_DIR="$1"
CFD_PREFIX="$2"
MPI_PROCESSES="$3"
STATUS="$CASE_DIR/job.status"
PID_FILE="$CASE_DIR/job.pid"
LOG="$CASE_DIR/job.log"

write_status() {
    printf '%s\n' "$1" >"$STATUS"
}

cleanup() {
    rm -f "$PID_FILE"
}

cancel_job() {
    write_status '{"state":"cancelled","exit_code":143}'
    exit 143
}

trap cleanup EXIT
trap cancel_job HUP INT TERM

printf '%s\n' "$$" >"$PID_FILE"
write_status '{"state":"running"}'
: >"$LOG"

if (
    cd "$CASE_DIR"
    "$CFD_PREFIX/bin/mpiexec" -n "$MPI_PROCESSES" \
        "$CFD_PREFIX/bin/femx-cfd" run conditions/case.yaml
) >>"$LOG" 2>&1; then
    exit_code=0
    state=complete
else
    exit_code=$?
    state=failed
fi

printf '{"state":"%s","exit_code":%d}\n' "$state" "$exit_code" >"$STATUS"
exit "$exit_code"
