#!/usr/bin/env bash
set -euo pipefail

# Launch the femx-studio installed in this checkout's local Conda environment.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

LOCAL_PROFILE=stable
if [[ "${1:-}" == "--develop" ]]; then
    LOCAL_PROFILE=develop
    shift
fi

load_local_config "$LOCAL_PROFILE"
require_local_conda
SETUP_COMMAND="bash scripts/local/setup.sh"
if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    SETUP_COMMAND+=" --develop"
fi
if [[ ! -x "$FEMX_LOCAL_PREFIX/bin/femx-studio" ]]; then
    die "Local Studio runtime is missing: $FEMX_LOCAL_PREFIX/bin/femx-studio
Run: $SETUP_COMMAND"
fi

run_in_local_environment femx-studio "$@"
