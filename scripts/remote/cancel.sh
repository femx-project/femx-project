#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/cancel.sh CASE_PATH" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

require_command ssh
load_workstation_config
if [[ "$STM_SCHEDULER" == "wsl-task" ]]; then
    require_command python3
fi

REMOTE_CASE="$(remote_case_path)"

# Stop the Windows task first so that a queued WSL job cannot start after the
# Linux-side process check.
if [[ "$STM_SCHEDULER" == "wsl-task" ]]; then
    TASK_NAME="$(remote_ssh bash -s -- "$REMOTE_CASE" <<'REMOTE'
set -euo pipefail
if [[ -f "$1/job.task" ]]; then
    cat "$1/job.task"
fi
REMOTE
)"
    if [[ -n "$TASK_NAME" ]]; then
        POWERSHELL_SCRIPT=$(printf '%s\n' \
            '$ErrorActionPreference = "Stop"' \
            "\$task = Get-ScheduledTask -TaskName \"$TASK_NAME\" -ErrorAction SilentlyContinue" \
            'if ($null -ne $task) {' \
            "  Stop-ScheduledTask -TaskName \"$TASK_NAME\" -ErrorAction SilentlyContinue" \
            "  Unregister-ScheduledTask -TaskName \"$TASK_NAME\" -Confirm:\$false" \
            '}')
        ENCODED_SCRIPT="$(python3 -c \
            'import base64, sys; print(base64.b64encode(sys.argv[1].encode("utf-16le")).decode())' \
            "$POWERSHELL_SCRIPT")"
        ssh "${SSH_OPTION_ARGS[@]}" "$STM_WORKSTATION" \
            powershell.exe -NoProfile -NonInteractive -EncodedCommand "$ENCODED_SCRIPT"
    fi
fi

remote_ssh bash -s -- "$REMOTE_CASE" <<'REMOTE'
set -euo pipefail
case_dir="$1"

if [[ ! -f "$case_dir/job.status" ]] || \
        ! grep -Eq '"state"[[:space:]]*:[[:space:]]*"(queued|running)"' \
        "$case_dir/job.status"; then
    echo "No queued or running calculation: $case_dir"
    exit 0
fi

if [[ -f "$case_dir/job.pid" ]]; then
    job_pid="$(<"$case_dir/job.pid")"
    if [[ "$job_pid" =~ ^[0-9]+$ ]] && kill -0 "$job_pid" 2>/dev/null; then
        command_line="$(tr '\0' ' ' <"/proc/$job_pid/cmdline" 2>/dev/null || true)"
        if [[ "$command_line" != *"$case_dir/run.sh"* ]]; then
            echo "Refusing to stop unrelated PID $job_pid: $command_line" >&2
            exit 1
        fi
        kill -TERM -- "-$job_pid" 2>/dev/null || kill -TERM "$job_pid"
    fi
fi

printf '{"state":"cancelled"}\n' >"$case_dir/job.status"
rm -f "$case_dir/job.pid" "$case_dir/job.task"
echo "Cancelled: $case_dir"
REMOTE
