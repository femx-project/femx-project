#!/usr/bin/env bash
set -euo pipefail

# Upload and inspect one case without starting a calculation.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/verify.sh [--develop] CASE_YAML" >&2
}

REMOTE_PROFILE=stable
if [[ "${1:-}" == "--develop" ]]; then
    REMOTE_PROFILE=develop
    shift
fi
if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

require_command ssh
load_remote_config "$REMOTE_PROFILE"
require_command rsync

REMOTE_CASE_ROOT="$(remote_case_root)"
REMOTE_CASE_FILE="$(remote_case_file)"
REMOTE_JOB_DIR="$(remote_job_path)"

echo "Preparing $CASE_PATH on $FEMX_REMOTE_HOST ($REMOTE_PROFILE)"
remote_ssh bash -s -- \
    "$REMOTE_CASE_ROOT" "$REMOTE_JOB_DIR" "$FEMX_REMOTE_PREFIX" <<'REMOTE'
set -euo pipefail
case_root="$1"
job_dir="$2"
cfd_prefix="$3"

if [[ ! -x "$cfd_prefix/bin/femx-cfd" ]]; then
    echo "Remote CFD runtime is missing: $cfd_prefix/bin/femx-cfd" >&2
    echo "Run scripts/remote/setup.sh for the selected profile." >&2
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

RSYNC_ARGS=(-av --rsh "$RSYNC_SHELL" --rsync-path "$FEMX_REMOTE_RSYNC")
rsync "${RSYNC_ARGS[@]}" --exclude=runs/ "$CASE_ROOT/" \
    "$FEMX_REMOTE_HOST:$REMOTE_CASE_ROOT/"

echo
echo "Checking case, mesh, Reynolds estimate, and inlet CFL estimate"
remote_ssh bash -s -- "$REMOTE_CASE_FILE" "$FEMX_REMOTE_PREFIX" <<'REMOTE'
set -euo pipefail
case_file="$1"
cfd_prefix="$2"

env -u CUDA_HOME -u CUDA_PATH -u CUDACXX -u CUDAHOSTCXX \
    LD_LIBRARY_PATH="$cfd_prefix/lib" \
    "$cfd_prefix/bin/femx-cfd" validate "$case_file"
env -u CUDA_HOME -u CUDA_PATH -u CUDACXX -u CUDAHOSTCXX \
    LD_LIBRARY_PATH="$cfd_prefix/lib" \
    "$cfd_prefix/bin/femx-cfd" inspect "$case_file"
REMOTE

echo
echo "Verification complete: $CASE_PATH"
echo "Review the Reynolds and CFL estimates above before submitting."
