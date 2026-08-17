#!/usr/bin/env bash
set -euo pipefail

# Validate and inspect one case with the runtime installed on this PC.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/local/verify.sh [--develop] CASE_YAML" >&2
}

LOCAL_PROFILE=stable
if [[ "${1:-}" == "--develop" ]]; then
    LOCAL_PROFILE=develop
    shift
fi
if [[ $# -ne 1 ]]; then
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
if [[ ! -x "$STM_LOCAL_PREFIX/bin/femx-cfd" ]]; then
    die "Local CFD runtime is missing: $STM_LOCAL_PREFIX/bin/femx-cfd
Run: $SETUP_COMMAND"
fi

echo "Checking case, mesh, Reynolds estimate, and inlet CFL estimate locally"
"$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
    femx-cfd validate "$CASE_FILE"
"$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
    femx-cfd inspect "$CASE_FILE"

echo
echo "Local verification complete: $CASE_PATH"
echo "Review the Reynolds and CFL estimates above before running the case."
