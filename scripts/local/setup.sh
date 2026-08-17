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
    echo "Usage: bash scripts/local/setup.sh [--develop] [--check]" >&2
}

check_local_runtime() {
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        python - "$STM_LOCAL_PROFILE" "${FEMX_VERSION#v}" \
        "${FEMX_CFD_VERSION#v}" "${FEMX_STUDIO_VERSION#v}" <<'PY'
from importlib.metadata import version
import inspect
import shutil
import sys

import femx
import femx_cfd
import gmsh
import PySide6
import studio
import vtk

profile = sys.argv[1]
packages = ["femx", "femx-cfd", "femx-studio"]
if profile == "stable":
    expected = dict(zip(packages, sys.argv[2:], strict=True))
    for package, expected_version in expected.items():
        actual_version = version(package)
        if actual_version != expected_version:
            raise SystemExit(
                f"{package}: expected {expected_version}, found {actual_version}"
            )
        print(f"{package}: {actual_version}")
else:
    import femx_ml
    import pytest

    packages.append("femx-ml")
    for package in packages:
        print(f"{package}: {version(package)}")
    signature = inspect.signature(femx.NavierProblem.create_solver)
    if "linear_system_observer" not in signature.parameters:
        raise SystemExit("femx linear-system observer is unavailable")
    if femx.SolverType.RESOLVE not in femx.solver_types():
        raise SystemExit("femx ReSolve backend is unavailable")
    print("femx linear-system observer: available")
    print("femx-ml collector: available")
    print(f"pytest: {pytest.__version__}")
if femx.SolverType.PETSC not in femx.solver_types():
    raise SystemExit("femx PETSc backend is unavailable")
executables = ["femx-cfd", "femx-studio", "mpiexec", "rsync"]
if profile == "develop":
    executables.append("ruff")
for executable in executables:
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

LOCAL_PROFILE=stable
CHECK_ONLY=false
for argument in "$@"; do
    case "$argument" in
        --develop)
            LOCAL_PROFILE=develop
            ;;
        --check)
            CHECK_ONLY=true
            ;;
        *)
            usage
            exit 2
            ;;
    esac
done

load_local_config "$LOCAL_PROFILE"
require_local_conda

if [[ "$CHECK_ONLY" == true ]]; then
    echo "Checking full runtime on this PC"
    check_local_runtime
    echo "Local setup verification complete."
    exit 0
fi

if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    for package in femx femx-cfd femx-ml femx-studio; do
        if [[ ! -d "$LAB_ROOT/repo/$package/.git" ]]; then
            die "Development source repository is missing: $LAB_ROOT/repo/$package"
        fi
    done
    RESOLVE_PREFIX="${STM_LOCAL_DEVELOP_RESOLVE_PREFIX:-/opt/resolve/develop}"
    RESOLVE_CMAKE_DIR="$RESOLVE_PREFIX/share/resolve/cmake"
    if [[ ! -f "$RESOLVE_CMAKE_DIR/ReSolveConfig.cmake" ]]; then
        die "ReSolve development package is missing: $RESOLVE_CMAKE_DIR"
    fi
else
    prepare_release_sources
fi
while IFS= read -r -d '' case_file; do
    case_dir="${case_file%%/studies/*}"
    mkdir -p \
        "$case_dir/geometry" \
        "$case_dir/project" \
        "$case_dir/mesh" \
        "$case_dir/runs"
done < <(find "$LAB_ROOT/cases" -type f -path '*/studies/*.yaml' -print0)

echo "Building full local $STM_LOCAL_PROFILE runtime at $STM_LOCAL_PREFIX"
environment_update=(
    env update
    --prefix "$STM_LOCAL_PREFIX"
    --file "$LAB_ROOT/environment.yml"
)
if [[ "$LOCAL_PROFILE" == "stable" ]]; then
    environment_update+=(--prune)
fi
"$STM_LOCAL_CONDA" "${environment_update[@]}"

if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    "$STM_LOCAL_CONDA" env update \
        --prefix "$STM_LOCAL_PREFIX" \
        --file "$LAB_ROOT/environment-dev.yml"

    resolve_libraries=(
        "$RESOLVE_PREFIX/lib/libReSolve.so"
        "$RESOLVE_PREFIX"/lib/libresolve_*.so
    )
    for library in "${resolve_libraries[@]}"; do
        if [[ ! -f "$library" ]]; then
            die "ReSolve development library is missing: $library"
        fi
        cp --preserve=timestamps -- "$library" "$STM_LOCAL_PREFIX/lib/"
    done
fi

for package in femx femx-cfd femx-studio; do
    if [[ "$LOCAL_PROFILE" == "develop" && "$package" == "femx" ]]; then
        "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
            python -m pip install --force-reinstall --no-deps --no-build-isolation \
            --config-settings="build-dir=$STM_LOCAL_PREFIX/build/femx-wheel" \
            --config-settings=cmake.define.FEMX_ENABLE_RESOLVE=ON \
            --config-settings="cmake.define.ReSolve_DIR=$RESOLVE_CMAKE_DIR" \
            "$LAB_ROOT/repo/$package"
    elif [[ "$LOCAL_PROFILE" == "develop" ]]; then
        "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
            python -m pip install --no-deps --no-build-isolation \
            --editable "$LAB_ROOT/repo/$package"
    else
        "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
            python -m pip install --force-reinstall --no-deps --no-build-isolation \
            "$LAB_ROOT/repo/$package"
    fi
done

if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    "$STM_LOCAL_CONDA" run --no-capture-output --prefix "$STM_LOCAL_PREFIX" \
        python -m pip install --no-deps --no-build-isolation \
        --editable "$LAB_ROOT/repo/femx-ml"
fi

echo "Verifying full local runtime"
check_local_runtime

echo
echo "Local $STM_LOCAL_PROFILE setup complete: $STM_LOCAL_PREFIX"
if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    echo "Activate it with: conda activate $STM_LOCAL_PREFIX"
    echo "Run CFD locally with: bash scripts/local/run.sh --develop cases/2d-cavity/studies/linear-solver/re100-collect.yaml"
    echo "Recheck it later with: bash scripts/local/setup.sh --develop --check"
else
    echo "Launch Studio with: bash scripts/local/studio.sh"
    echo "Run CFD locally with: bash scripts/local/run.sh cases/2d-cavity/studies/forward/re1000-petsc.yaml 4"
    echo "Recheck it later with: bash scripts/local/setup.sh --check"
fi
