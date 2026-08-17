#!/usr/bin/env bash
set -euo pipefail

# Validate and run one calculation in the foreground on this PC.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/local/run.sh [--develop] CASE_YAML [MPI_PROCESSES]" >&2
}

LOCAL_PROFILE=stable
if [[ "${1:-}" == "--develop" ]]; then
    LOCAL_PROFILE=develop
    shift
fi
if [[ $# -lt 1 || $# -gt 2 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

load_local_config "$LOCAL_PROFILE"
require_local_conda
SETUP_COMMAND="bash scripts/local/setup.sh"
if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    SETUP_COMMAND+=" --develop"
fi
MPI_PROCESSES="${2:-$STM_LOCAL_MPI_PROCESSES}"
if [[ ! "$MPI_PROCESSES" =~ ^[1-9][0-9]*$ ]]; then
    die "MPI_PROCESSES must be a positive integer."
fi

# Always validate the exact local files immediately before starting the run.
VERIFY_ARGS=()
if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    VERIFY_ARGS+=(--develop)
fi
bash "$SCRIPT_DIR/verify.sh" "${VERIFY_ARGS[@]}" "$CASE_FILE"
if [[ ! -x "$STM_LOCAL_PREFIX/bin/mpiexec" ]]; then
    die "Local MPI launcher is missing: $STM_LOCAL_PREFIX/bin/mpiexec
Run: $SETUP_COMMAND"
fi

echo
echo "Running $CASE_PATH locally with $MPI_PROCESSES MPI process(es)"
echo "Press Ctrl+C to stop the calculation."
"$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
    mpiexec -n "$MPI_PROCESSES" femx-cfd run "$CASE_FILE"

echo
echo "Local calculation complete: $CASE_PATH"
echo "Results are under: $CASE_ROOT/runs"
