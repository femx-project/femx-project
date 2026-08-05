#!/usr/bin/env bash
set -euo pipefail

# Launch the femx-studio installed in this checkout's local Conda environment.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"

load_local_config
require_local_conda
if [[ ! -x "$STM_LOCAL_PREFIX/bin/femx-studio" ]]; then
    die "Local Studio runtime is missing: $STM_LOCAL_PREFIX/bin/femx-studio
Run: bash scripts/local/setup.sh"
fi

exec "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
    femx-studio "$@"
