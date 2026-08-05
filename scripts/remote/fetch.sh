#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/remote/fetch.sh CASE_PATH" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

require_command ssh
load_workstation_config
require_command rsync

LOCAL_RUNS="$CASE_DIR/runs"
REMOTE_CASE="$(remote_case_path)"

remote_ssh bash -s -- "$REMOTE_CASE" <<'REMOTE'
set -euo pipefail
case_dir="$1"
shopt -s nullglob
results=("$case_dir"/runs/*/result.json)
if ((${#results[@]} == 0)); then
    echo "No completed result was found under $case_dir/runs." >&2
    echo "Check it first with scripts/remote/status.sh." >&2
    exit 1
fi
REMOTE

mkdir -p "$LOCAL_RUNS"
rsync -av --rsh "$RSYNC_SHELL" --rsync-path "$REMOTE_RSYNC_COMMAND" \
    "$STM_WORKSTATION:$REMOTE_CASE/runs/" "$LOCAL_RUNS/"

echo
echo "Downloaded results to: $LOCAL_RUNS"
echo "Open flow.xdmf or wall_shear_stress_statistics.xdmf in ParaView."
