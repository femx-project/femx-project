#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/status.sh CASE_PATH" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

require_command ssh
load_workstation_config
REMOTE_CASE="$(remote_case_path)"

remote_ssh bash -s -- "$REMOTE_CASE" <<'REMOTE'
set -euo pipefail
case_dir="$1"

if [[ ! -d "$case_dir" ]]; then
    echo "Not submitted: $case_dir" >&2
    exit 1
fi

if [[ -f "$case_dir/job.status" ]]; then
    echo "Job status:"
    cat "$case_dir/job.status"
else
    echo "Job status: unknown"
fi
if [[ -f "$case_dir/job.task" ]]; then
    echo "Scheduler task: $(<"$case_dir/job.task")"
fi

shopt -s nullglob
status_files=("$case_dir"/runs/*/status.json)
if ((${#status_files[@]})); then
    echo
    echo "Result status:"
    for status_file in "${status_files[@]}"; do
        echo "--- ${status_file#"$case_dir"/}"
        cat "$status_file"
        echo
    done
fi

if [[ -f "$case_dir/job.log" ]]; then
    echo
    echo "Latest log:"
    tail -n 25 "$case_dir/job.log"
fi

if [[ ! -f "$case_dir/job.status" && ${#status_files[@]} -eq 0 ]]; then
    echo "No job or result status was found." >&2
    exit 1
fi
if [[ -f "$case_dir/job.status" ]] && \
        grep -Eq '"state"[[:space:]]*:[[:space:]]*"(failed|cancelled)"' \
        "$case_dir/job.status"; then
    exit 1
fi
REMOTE
