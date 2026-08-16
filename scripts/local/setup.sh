#!/usr/bin/env bash
set -euo pipefail

# Build and verify the full runtime on this PC only.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"
# shellcheck source=../internal/setup-common.sh
source "$SCRIPT_DIR/../internal/setup-common.sh"
# shellcheck source=../../versions.env
source "$LAB_ROOT/versions.env"

usage() {
    echo "Usage: bash scripts/local/setup.sh [--check]" >&2
}

check_local_runtime() {
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        python - "${FEMX_VERSION#v}" "${FEMX_CFD_VERSION#v}" \
        "${FEMX_STUDIO_VERSION#v}" <<'PY'
from importlib.metadata import version
import shutil
import sys

import femx
import femx_cfd
import gmsh
import PySide6
import studio
import vtk

expected = {
    "femx": sys.argv[1],
    "femx-cfd": sys.argv[2],
    "femx-studio": sys.argv[3],
}
for package, expected_version in expected.items():
    actual_version = version(package)
    if actual_version != expected_version:
        raise SystemExit(
            f"{package}: expected {expected_version}, found {actual_version}"
        )
    print(f"{package}: {actual_version}")
if femx.SolverType.PETSC not in femx.solver_types():
    raise SystemExit("femx PETSc backend is unavailable")
for executable in ("femx-cfd", "femx-studio", "mpiexec", "rsync"):
    if shutil.which(executable) is None:
        raise SystemExit(f"Runtime executable not found: {executable}")
print("PETSc backend: available")
print("Qt/VTK/Gmsh imports: available")
print("femx-cfd CLI: available")
print("femx-studio launcher: available")
print("MPI launcher: available")
print("Local rsync: available")
PY
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        femx-cfd --help >/dev/null
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        mpiexec --version >/dev/null 2>&1
}

if [[ $# -gt 1 ]]; then
    usage
    exit 2
fi
CHECK_ONLY=false
if [[ $# -eq 1 ]]; then
    if [[ "$1" != "--check" ]]; then
        usage
        exit 2
    fi
    CHECK_ONLY=true
fi

load_local_config
require_local_conda

if [[ "$CHECK_ONLY" == true ]]; then
    echo "Checking full runtime on this PC"
    check_local_runtime
    echo "Local setup verification complete."
    exit 0
fi

prepare_release_sources
while IFS= read -r -d '' case_file; do
    case_dir="${case_file%%/studies/*}"
    mkdir -p \
        "$case_dir/geometry" \
        "$case_dir/project" \
        "$case_dir/mesh" \
        "$case_dir/runs"
done < <(find "$LAB_ROOT/cases" -type f -path '*/studies/*.yaml' -print0)

echo "Building full local runtime at $STM_LOCAL_PREFIX"
"$STM_LOCAL_CONDA" env update \
    --prefix "$STM_LOCAL_PREFIX" \
    --file "$LAB_ROOT/environment.yml" \
    --prune
for package in femx femx-cfd femx-studio; do
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        python -m pip install --force-reinstall --no-deps --no-build-isolation \
        "$LAB_ROOT/repo/$package"
done

echo "Verifying full local runtime"
check_local_runtime

echo
echo "Local setup complete: $STM_LOCAL_PREFIX"
echo "Launch Studio with: bash scripts/local/studio.sh"
echo "Run CFD locally with: bash scripts/local/run.sh cases/2d-cavity/studies/forward/re1000-petsc.yaml 4"
echo "Recheck it later with: bash scripts/local/setup.sh --check"
