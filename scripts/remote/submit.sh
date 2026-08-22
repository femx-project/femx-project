#!/usr/bin/env bash
set -euo pipefail

# Verify, transfer, and start one calculation directly on balthasar210.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/submit.sh [--develop] CASE_YAML [MPI_PROCESSES]" >&2
}

REMOTE_PROFILE=stable
if [[ "${1:-}" == "--develop" ]]; then
    REMOTE_PROFILE=develop
    shift
fi
if [[ $# -lt 1 || $# -gt 2 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"
MPI_PROCESSES_ARGUMENT="${2:-}"

VERIFY_ARGS=()
if [[ "$REMOTE_PROFILE" == "develop" ]]; then
    VERIFY_ARGS+=(--develop)
fi
bash "$SCRIPT_DIR/verify.sh" "${VERIFY_ARGS[@]}" "$CASE_FILE"

require_command ssh
load_remote_config "$REMOTE_PROFILE"
require_command rsync
MPI_PROCESSES="${MPI_PROCESSES_ARGUMENT:-$FEMX_REMOTE_MPI_PROCESSES}"
if [[ ! "$MPI_PROCESSES" =~ ^[1-9][0-9]*$ ]]; then
    die "MPI_PROCESSES must be a positive integer."
fi

REMOTE_CASE_FILE="$(remote_case_file)"
REMOTE_JOB_DIR="$(remote_job_path)"
REMOTE_RUNNER="$REMOTE_JOB_DIR/run.sh"
LOCAL_RUNNER="$SCRIPT_DIR/../internal/run-remote.sh"

RSYNC_ARGS=(-av --rsh "$RSYNC_SHELL" --rsync-path "$FEMX_REMOTE_RSYNC")
rsync "${RSYNC_ARGS[@]}" "$LOCAL_RUNNER" \
    "$FEMX_REMOTE_HOST:$REMOTE_RUNNER"

remote_ssh bash -s -- "$REMOTE_JOB_DIR" <<'REMOTE'
set -euo pipefail
job_dir="$1"

if [[ -f "$job_dir/job.status" ]] && \
        grep -Eq '"state"[[:space:]]*:[[:space:]]*"(queued|running)"' \
        "$job_dir/job.status"; then
    echo "A calculation is already queued or running." >&2
    cat "$job_dir/job.status" >&2
    exit 1
fi
if [[ -f "$job_dir/job.pid" ]]; then
    previous_pid="$(<"$job_dir/job.pid")"
    if [[ "$previous_pid" =~ ^[0-9]+$ ]] && kill -0 "$previous_pid" 2>/dev/null; then
        echo "A calculation process is still running (PID $previous_pid)." >&2
        exit 1
    fi
fi
chmod +x "$job_dir/run.sh"
printf '{"state":"queued"}\n' >"$job_dir/job.status"
REMOTE

mark_schedule_failed() {
    remote_ssh bash -s -- "$REMOTE_JOB_DIR" <<'REMOTE' || true
set -euo pipefail
printf '{"state":"failed","message":"job scheduling failed"}\n' \
    >"$1/job.status"
REMOTE
}

if ! remote_ssh bash -s -- \
        "$REMOTE_CASE_FILE" "$REMOTE_JOB_DIR" "$FEMX_REMOTE_PREFIX" \
        "$MPI_PROCESSES" "$REMOTE_PROFILE" <<'REMOTE'
set -euo pipefail
case_file="$1"
job_dir="$2"
cfd_prefix="$3"
mpi_processes="$4"
profile="$5"

nohup setsid bash "$job_dir/run.sh" \
    "$case_file" "$job_dir" "$cfd_prefix" "$mpi_processes" "$profile" \
    </dev/null >/dev/null 2>&1 &
job_pid=$!
printf '%s\n' "$job_pid" >"$job_dir/job.pid"
echo "Started $case_file with $profile runtime (PID $job_pid)"
REMOTE
then
    mark_schedule_failed
    exit 1
fi

echo
echo "Submitted: $CASE_PATH ($REMOTE_PROFILE)"
echo "Check it with: bash scripts/remote/status.sh $CASE_PATH"
