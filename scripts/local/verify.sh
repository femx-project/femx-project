#!/usr/bin/env bash
set -euo pipefail

# Validate and inspect one case with the runtime installed on this PC.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

usage() {
    echo "Usage: bash scripts/local/verify.sh CASE_PATH" >&2
}

if [[ $# -ne 1 ]]; then
    usage
    exit 2
fi
resolve_case_path "$1"

load_local_config
require_local_conda
if [[ ! -x "$STM_LOCAL_PREFIX/bin/femx-cfd" ]]; then
    die "Local CFD runtime is missing: $STM_LOCAL_PREFIX/bin/femx-cfd
Run: bash scripts/local/setup.sh"
fi

LOCAL_CASE_YAML="$CASE_DIR/conditions/case.yaml"
LOCAL_MESH="$CASE_DIR/mesh/mesh.msh"

if [[ ! -f "$LOCAL_CASE_YAML" ]]; then
    die "Missing case file: $LOCAL_CASE_YAML"
fi
if [[ ! -f "$LOCAL_MESH" ]]; then
    die "Missing mesh file: $LOCAL_MESH"
fi

echo "Checking case, mesh, Reynolds estimate, and inlet CFL estimate locally"
(
    cd "$CASE_DIR"
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        femx-cfd validate conditions/case.yaml
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        femx-cfd inspect conditions/case.yaml
)

echo
echo "Local verification complete: $CASE_PATH"
echo "Review the Reynolds and CFL estimates above before running the case."
