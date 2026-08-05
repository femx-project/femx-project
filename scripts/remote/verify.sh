#!/usr/bin/env bash
set -euo pipefail

# Upload and inspect one case without starting a calculation.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/verify.sh CASE_PATH" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

require_command ssh
load_workstation_config
require_command rsync

LOCAL_CASE_YAML="$CASE_DIR/conditions/case.yaml"
LOCAL_MESH="$CASE_DIR/mesh/mesh.msh"
REMOTE_CASE="$(remote_case_path)"

if [[ ! -f "$LOCAL_CASE_YAML" ]]; then
    die "Missing case file: $LOCAL_CASE_YAML"
fi
if [[ ! -f "$LOCAL_MESH" ]]; then
    die "Missing mesh file: $LOCAL_MESH"
fi

echo "Preparing $CASE_PATH on $STM_WORKSTATION"
remote_ssh bash -s -- "$REMOTE_CASE" "$STM_CFD_PREFIX" <<'REMOTE'
set -euo pipefail
case_dir="$1"
cfd_prefix="$2"

if [[ ! -x "$cfd_prefix/bin/femx-cfd" ]]; then
    echo "Remote CFD runtime is missing: $cfd_prefix/bin/femx-cfd" >&2
    echo "Ask the TA to run scripts/remote/setup.sh." >&2
    exit 1
fi
if [[ -f "$case_dir/job.status" ]] && \
        grep -Eq '"state"[[:space:]]*:[[:space:]]*"(queued|running)"' \
        "$case_dir/job.status"; then
    echo "A calculation is already queued or running for this case." >&2
    cat "$case_dir/job.status" >&2
    exit 1
fi
mkdir -p "$case_dir/conditions" "$case_dir/mesh" "$case_dir/runs"
REMOTE

RSYNC_ARGS=(-av --rsh "$RSYNC_SHELL" --rsync-path "$REMOTE_RSYNC_COMMAND")
rsync "${RSYNC_ARGS[@]}" "$LOCAL_CASE_YAML" \
    "$STM_WORKSTATION:$REMOTE_CASE/conditions/case.yaml"
rsync "${RSYNC_ARGS[@]}" "$LOCAL_MESH" \
    "$STM_WORKSTATION:$REMOTE_CASE/mesh/mesh.msh"

echo
echo "Checking case, mesh, Reynolds estimate, and inlet CFL estimate"
remote_ssh bash -s -- "$REMOTE_CASE" "$STM_CFD_PREFIX" <<'REMOTE'
set -euo pipefail
case_dir="$1"
cfd_prefix="$2"

cd "$case_dir"
"$cfd_prefix/bin/femx-cfd" validate conditions/case.yaml
"$cfd_prefix/bin/femx-cfd" inspect conditions/case.yaml
REMOTE

echo
echo "Verification complete: $CASE_PATH"
echo "Review the Reynolds and CFL estimates above before submitting."
