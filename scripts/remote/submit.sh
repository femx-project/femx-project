#!/usr/bin/env bash
set -euo pipefail

# Verify, transfer, and start one workstation calculation.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/submit.sh CASE_PATH" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

# Always verify the exact files that will be submitted, even if the student
# already ran verify.sh separately.
bash "$SCRIPT_DIR/verify.sh" "$CASE_DIR"

require_command ssh
load_workstation_config
require_command rsync
if [[ "$STM_SCHEDULER" == "wsl-task" ]]; then
    require_command python3
fi

REMOTE_CASE="$(remote_case_path)"
REMOTE_RUNNER="$REMOTE_CASE/run.sh"
LOCAL_RUNNER="$SCRIPT_DIR/../internal/run-job.sh"

RSYNC_ARGS=(-av --rsh "$RSYNC_SHELL" --rsync-path "$REMOTE_RSYNC_COMMAND")
rsync "${RSYNC_ARGS[@]}" "$LOCAL_RUNNER" \
    "$STM_WORKSTATION:$REMOTE_RUNNER"

# Recheck active state immediately before queuing to close the gap between
# verification and scheduling.
remote_ssh bash -s -- "$REMOTE_CASE" <<'REMOTE'
set -euo pipefail
case_dir="$1"

if [[ -f "$case_dir/job.status" ]] && \
        grep -Eq '"state"[[:space:]]*:[[:space:]]*"(queued|running)"' \
        "$case_dir/job.status"; then
    echo "A calculation is already queued or running." >&2
    cat "$case_dir/job.status" >&2
    exit 1
fi
if [[ -f "$case_dir/job.pid" ]]; then
    previous_pid="$(<"$case_dir/job.pid")"
    if [[ "$previous_pid" =~ ^[0-9]+$ ]] && kill -0 "$previous_pid" 2>/dev/null; then
        echo "A calculation process is still running (PID $previous_pid)." >&2
        exit 1
    fi
fi
chmod +x "$case_dir/run.sh"
printf '{"state":"queued"}\n' >"$case_dir/job.status"
REMOTE

mark_schedule_failed() {
    remote_ssh bash -s -- "$REMOTE_CASE" <<'REMOTE' || true
set -euo pipefail
printf '{"state":"failed","message":"job scheduling failed"}\n' >"$1/job.status"
REMOTE
}

if [[ "$STM_SCHEDULER" == "direct" ]]; then
    if ! remote_ssh bash -s -- \
            "$REMOTE_CASE" "$STM_CFD_PREFIX" "$STM_MPI_PROCESSES" <<'REMOTE'
set -euo pipefail
case_dir="$1"
cfd_prefix="$2"
mpi_processes="$3"

rm -f "$case_dir/job.task"
nohup setsid bash "$case_dir/run.sh" "$case_dir" "$cfd_prefix" "$mpi_processes" \
    </dev/null >/dev/null 2>&1 &
job_pid=$!
printf '%s\n' "$job_pid" >"$case_dir/job.pid"
echo "Started $case_dir (PID $job_pid)"
REMOTE
    then
        mark_schedule_failed
        exit 1
    fi
else
    TASK_CASE_ID="${CASE_RELATIVE_PATH//\//-}"
    TASK_NAME="stm-ii-$STM_WSL_USER-$TASK_CASE_ID"
    remote_ssh bash -s -- "$REMOTE_CASE" "$TASK_NAME" <<'REMOTE'
set -euo pipefail
printf '%s\n' "$2" >"$1/job.task"
REMOTE
    TASK_ARGUMENTS="-d $STM_WSL_DISTRIBUTION -u $STM_WSL_USER -- setsid bash $REMOTE_RUNNER $REMOTE_CASE $STM_CFD_PREFIX $STM_MPI_PROCESSES"
    POWERSHELL_SCRIPT=$(printf '%s\n' \
        '$ErrorActionPreference = "Stop"' \
        '$ProgressPreference = "SilentlyContinue"' \
        "\$action = New-ScheduledTaskAction -Execute \"wsl.exe\" -Argument \"$TASK_ARGUMENTS\"" \
        '$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Days 7)' \
        "Register-ScheduledTask -TaskName \"$TASK_NAME\" -Action \$action -Settings \$settings -Description \"STM II Lab CFD: $CASE_PATH\" -Force | Out-Null" \
        "Start-ScheduledTask -TaskName \"$TASK_NAME\"" \
        "Write-Output \"$TASK_NAME\"")
    ENCODED_SCRIPT="$(python3 -c \
        'import base64, sys; print(base64.b64encode(sys.argv[1].encode("utf-16le")).decode())' \
        "$POWERSHELL_SCRIPT")"

    if ! ssh "${SSH_OPTION_ARGS[@]}" "$STM_WORKSTATION" \
            powershell.exe -NoProfile -NonInteractive -EncodedCommand "$ENCODED_SCRIPT"; then
        mark_schedule_failed
        exit 1
    fi
fi

echo
echo "Submitted: $CASE_PATH"
echo "Check it with: bash scripts/remote/status.sh $CASE_PATH"
