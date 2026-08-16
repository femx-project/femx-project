#!/usr/bin/env bash
set -euo pipefail

# Upload and inspect one case without starting a calculation.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/verify.sh CASE_YAML" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

require_command ssh
load_workstation_config
require_command rsync

REMOTE_CASE_ROOT="$(remote_case_root)"
REMOTE_CASE_FILE="$(remote_case_file)"
REMOTE_JOB_DIR="$(remote_job_path)"

echo "Preparing $CASE_PATH on $STM_WORKSTATION"
remote_ssh bash -s -- \
    "$REMOTE_CASE_ROOT" "$REMOTE_JOB_DIR" "$STM_CFD_PREFIX" <<'REMOTE'
set -euo pipefail
case_root="$1"
job_dir="$2"
cfd_prefix="$3"

if [[ ! -x "$cfd_prefix/bin/femx-cfd" ]]; then
    echo "Remote CFD runtime is missing: $cfd_prefix/bin/femx-cfd" >&2
    echo "Ask the TA to run scripts/remote/setup.sh." >&2
    exit 1
fi
if [[ -f "$job_dir/job.status" ]] && \
        grep -Eq '"state"[[:space:]]*:[[:space:]]*"(queued|running)"' \
        "$job_dir/job.status"; then
    echo "A calculation is already queued or running for this case." >&2
    cat "$job_dir/job.status" >&2
    exit 1
fi
mkdir -p "$case_root/runs" "$job_dir"
REMOTE

RSYNC_ARGS=(-av --rsh "$RSYNC_SHELL" --rsync-path "$REMOTE_RSYNC_COMMAND")
rsync "${RSYNC_ARGS[@]}" --exclude=runs/ "$CASE_ROOT/" \
    "$STM_WORKSTATION:$REMOTE_CASE_ROOT/"

echo
echo "Checking case, mesh, Reynolds estimate, and inlet CFL estimate"
remote_ssh bash -s -- "$REMOTE_CASE_FILE" "$STM_CFD_PREFIX" <<'REMOTE'
set -euo pipefail
case_file="$1"
cfd_prefix="$2"

"$cfd_prefix/bin/femx-cfd" validate "$case_file"
"$cfd_prefix/bin/femx-cfd" inspect "$case_file"
REMOTE

echo
echo "Verification complete: $CASE_PATH"
echo "Review the Reynolds and CFL estimates above before submitting."
