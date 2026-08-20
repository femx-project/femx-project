#!/usr/bin/env bash
set -euo pipefail

# Build and verify the stable or development runtime on this PC.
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

select_source_profile() {
    if [[ "$FEMX_LOCAL_PROFILE" == "develop" ]]; then
        SOURCE_ROOT="$LAB_ROOT/sources/dev"
    else
        SOURCE_ROOT="$LAB_ROOT/sources/release"
    fi
    RESOLVE_SOURCE="$SOURCE_ROOT/resolve"
}

check_source_profile() {
    local actual_branch
    local actual_tag

    if [[ ! -d "$RESOLVE_SOURCE/.git" ]]; then
        die "ReSolve source repository is missing: $RESOLVE_SOURCE"
    fi
    RESOLVE_REVISION="$(git -C "$RESOLVE_SOURCE" rev-parse HEAD)"
    if [[ "$FEMX_LOCAL_PROFILE" == "develop" ]]; then
        actual_branch="$(git -C "$RESOLVE_SOURCE" branch --show-current)"
        if [[ "$actual_branch" != "$RESOLVE_DEVELOP_BRANCH" ]]; then
            die "resolve is on '${actual_branch:-a detached HEAD}', expected '$RESOLVE_DEVELOP_BRANCH'."
        fi
    else
        actual_tag="$(git -C "$RESOLVE_SOURCE" describe --tags --exact-match HEAD 2>/dev/null || true)"
        if [[ "$actual_tag" != "$RESOLVE_VERSION" ]]; then
            die "resolve is at '${actual_tag:-an untagged commit}', expected '$RESOLVE_VERSION'."
        fi
    fi
}

check_local_runtime() {
    local nvcc_output

    check_source_profile
    nvcc_output="$("$FEMX_LOCAL_PREFIX/bin/nvcc" --version)"
    if [[ "$nvcc_output" != *"V$CUDA_COMPILER_VERSION"* ]]; then
        die "CUDA compiler: expected $CUDA_COMPILER_VERSION
$nvcc_output"
    fi
    if [[ ! -f "$FEMX_LOCAL_PREFIX/share/resolve/cmake/ReSolveConfig.cmake" ]]; then
        die "ReSolve development package is unavailable in $FEMX_LOCAL_PREFIX"
    fi

    run_in_local_environment \
        python - "$FEMX_LOCAL_PROFILE" "${FEMX_VERSION#v}" \
        "${FEMX_CFD_VERSION#v}" "${FEMX_STUDIO_VERSION#v}" \
        "$CUDA_TOOLKIT_VERSION" \
        "$SOURCE_ROOT/femx/data/meshes/2d_rectangle.msh" <<'PY'
from importlib.metadata import version
import inspect
import json
from pathlib import Path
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
    expected = dict(zip(packages, sys.argv[2:5], strict=True))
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
    print("femx linear-system observer: available")
    print("femx-ml collector: available")
    print(f"pytest: {pytest.__version__}")

cuda_records = list((Path(sys.prefix) / "conda-meta").glob("cuda-version-*.json"))
if len(cuda_records) != 1:
    raise SystemExit(f"expected one cuda-version record, found {len(cuda_records)}")
with cuda_records[0].open(encoding="utf-8") as stream:
    cuda_version = json.load(stream)["version"]
if cuda_version != sys.argv[5]:
    raise SystemExit(f"CUDA Toolkit: expected {sys.argv[5]}, found {cuda_version}")
print(f"CUDA Toolkit: {cuda_version}")

host_solvers = femx.solver_types(femx.MemorySpace.HOST)
device_solvers = femx.solver_types(femx.MemorySpace.DEVICE)
if femx.SolverType.PETSC not in host_solvers:
    raise SystemExit("femx PETSc backend is unavailable")
if femx.SolverType.RESOLVE not in host_solvers:
    raise SystemExit("femx ReSolve host backend is unavailable")
if femx.SolverType.RESOLVE not in device_solvers:
    raise SystemExit("femx ReSolve CUDA backend is unavailable")
for executable in ("femx-cfd", "femx-studio", "mpiexec", "nvcc", "rsync"):
    if shutil.which(executable) is None:
        raise SystemExit(f"Runtime executable not found: {executable}")
if profile == "develop" and shutil.which("ruff") is None:
    raise SystemExit("Runtime executable not found: ruff")

model = femx.NavierModel(
    sys.argv[6],
    num_steps=1,
    dt=1.0e-4,
    rho=1.0,
    mu=4.0e-5,
)
problem = femx.NavierProblem(model)
problem.add_bc(femx.DirichletBC("wall", "velocity", (0.0, 0.0)))
problem.add_bc(femx.DirichletBC("inlet", "velocity", (0.0, 0.0)))
problem.add_bc(femx.DirichletBC("outlet", "pressure", 0.0))
problem.build()
solver = problem.create_solver(
    memspace=femx.MemorySpace.DEVICE,
    solver_type=femx.SolverType.RESOLVE,
    options={"rtol": 1.0e-8, "max_its": 1000, "restart": 200},
)
trajectory = solver.solve()
if len(trajectory) != 2:
    raise SystemExit(f"unexpected CUDA smoke trajectory length: {len(trajectory)}")

print(f"Host solvers: {host_solvers}")
print(f"Device solvers: {device_solvers}")
print("CUDA/ReSolve one-step solve: passed")
print("Qt/VTK/Gmsh imports: available")
print("femx-cfd CLI: available")
print("femx-studio launcher: available")
print("MPI launcher: available")
print("Local rsync: available")
PY
    run_in_local_environment femx-cfd --help >/dev/null
    run_in_local_environment mpiexec --version >/dev/null 2>&1
    echo "CUDA compiler: $CUDA_COMPILER_VERSION"
    echo "CUDA architectures: $FEMX_CUDA_ARCHITECTURES"
    echo "ReSolve revision: $RESOLVE_REVISION"
}

build_resolve() {
    local build_dir="$FEMX_LOCAL_PREFIX/build/resolve"
    if [[ -e "$build_dir" ]]; then
        if [[ "$build_dir" != "$FEMX_LOCAL_PREFIX/build/resolve" ]]; then
            die "Refusing to remove unexpected ReSolve build directory: $build_dir"
        fi
        rm -rf -- "$build_dir"
    fi
    mkdir -p "$build_dir"

    run_in_local_environment \
        env CPATH="$FEMX_LOCAL_PREFIX/targets/x86_64-linux/include" \
        cmake -S "$RESOLVE_SOURCE" -B "$build_dir" -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$FEMX_LOCAL_PREFIX" \
        -DCMAKE_PREFIX_PATH="$FEMX_LOCAL_PREFIX" \
        -DCMAKE_C_COMPILER="$FEMX_LOCAL_PREFIX/bin/x86_64-conda-linux-gnu-cc" \
        -DCMAKE_CXX_COMPILER="$FEMX_LOCAL_PREFIX/bin/x86_64-conda-linux-gnu-c++" \
        -DCMAKE_CUDA_COMPILER="$FEMX_LOCAL_PREFIX/bin/nvcc" \
        -DCMAKE_CUDA_HOST_COMPILER="$FEMX_LOCAL_PREFIX/bin/x86_64-conda-linux-gnu-c++" \
        -DCMAKE_CUDA_ARCHITECTURES="$FEMX_CUDA_ARCHITECTURES" \
        -DCUDAToolkit_ROOT="$FEMX_LOCAL_PREFIX" \
        -DRESOLVE_USE_CUDA=ON \
        -DRESOLVE_USE_KLU=ON \
        -DRESOLVE_USE_CUDSS=OFF \
        -DSUITESPARSE_ROOT_DIR="$FEMX_LOCAL_PREFIX" \
        -DSUITESPARSE_LIBRARY_DIR="$FEMX_LOCAL_PREFIX/lib" \
        -DSUITESPARSE_INCLUDE_DIR="$FEMX_LOCAL_PREFIX/include/suitesparse"
    run_in_local_environment \
        env CPATH="$FEMX_LOCAL_PREFIX/targets/x86_64-linux/include" \
        cmake --build "$build_dir" --parallel "$FEMX_LOCAL_BUILD_JOBS"
    run_in_local_environment cmake --install "$build_dir"

    rm -rf -- \
        "$FEMX_LOCAL_PREFIX/bin/resolve" \
        "$FEMX_LOCAL_PREFIX/bin/gluRefactor.exe" \
        "$FEMX_LOCAL_PREFIX/bin/gpuRefactor.exe" \
        "$FEMX_LOCAL_PREFIX/bin/klu_cusolverrf_check_redo.exe" \
        "$FEMX_LOCAL_PREFIX/bin/klu_glu_values_update.exe" \
        "$FEMX_LOCAL_PREFIX/bin/klu_rf_fgmres_reuse_refactorization.exe" \
        "$FEMX_LOCAL_PREFIX/bin/kluFactor.exe" \
        "$FEMX_LOCAL_PREFIX/bin/kluRefactor.exe" \
        "$FEMX_LOCAL_PREFIX/bin/randGmres.exe" \
        "$FEMX_LOCAL_PREFIX/bin/sysGmres.exe" \
        "$FEMX_LOCAL_PREFIX/bin/sysRefactor.exe" \
        "$FEMX_LOCAL_PREFIX/share/examples/resolve_consumer" \
        "$FEMX_LOCAL_PREFIX/share/examples/test.sh" \
        "$build_dir"
}

install_femx_packages() {
    local femx_build="$FEMX_LOCAL_PREFIX/build/femx-wheel"
    if [[ -e "$femx_build" ]]; then
        if [[ "$femx_build" != "$FEMX_LOCAL_PREFIX/build/femx-wheel" ]]; then
            die "Refusing to remove unexpected femx build directory: $femx_build"
        fi
        rm -rf -- "$femx_build"
    fi

    run_in_local_environment \
        env CPATH="$FEMX_LOCAL_PREFIX/targets/x86_64-linux/include" \
        python -m pip install --force-reinstall --no-deps --no-build-isolation \
        --config-settings="build-dir=$femx_build" \
        --config-settings=cmake.build-type=Release \
        --config-settings=cmake.define.CMAKE_CUDA_COMPILER="$FEMX_LOCAL_PREFIX/bin/nvcc" \
        --config-settings=cmake.define.CMAKE_CUDA_HOST_COMPILER="$FEMX_LOCAL_PREFIX/bin/x86_64-conda-linux-gnu-c++" \
        --config-settings=cmake.define.CMAKE_CUDA_ARCHITECTURES="$FEMX_CUDA_ARCHITECTURES" \
        --config-settings=cmake.define.CUDAToolkit_ROOT="$FEMX_LOCAL_PREFIX" \
        --config-settings=cmake.define.CMAKE_PREFIX_PATH="$FEMX_LOCAL_PREFIX" \
        --config-settings=cmake.define.ReSolve_DIR="$FEMX_LOCAL_PREFIX/share/resolve/cmake" \
        --config-settings=cmake.define.FEMX_ENABLE_CUDA=ON \
        --config-settings=cmake.define.FEMX_ENABLE_RESOLVE=ON \
        --config-settings=cmake.define.FEMX_RESOLVE_DEVICE=DEVICE \
        --config-settings=cmake.define.FEMX_RESOLVE_REVISION="$RESOLVE_REVISION" \
        --config-settings=cmake.define.FEMX_ENABLE_PETSC=ON \
        --config-settings=cmake.define.FEMX_REQUIRE_PETSC_PARMETIS=ON \
        "$SOURCE_ROOT/femx"

    local package
    for package in femx-cfd femx-studio; do
        if [[ "$FEMX_LOCAL_PROFILE" == "develop" ]]; then
            run_in_local_environment \
                python -m pip install --no-deps --no-build-isolation \
                --editable "$SOURCE_ROOT/$package"
        else
            run_in_local_environment \
                python -m pip install --force-reinstall --no-deps \
                --no-build-isolation "$SOURCE_ROOT/$package"
        fi
    done

    if [[ "$FEMX_LOCAL_PROFILE" == "develop" ]]; then
        run_in_local_environment \
            python -m pip install --no-deps --no-build-isolation \
            --editable "$SOURCE_ROOT/femx-ml"
    fi

    rm -rf -- "$femx_build"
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
FEMX_CUDA_ARCHITECTURES="${FEMX_CUDA_ARCHITECTURES:-$CUDA_ARCHITECTURES}"
if [[ ! "$FEMX_CUDA_ARCHITECTURES" =~ ^[0-9]+(;[0-9]+)*$ ]]; then
    die "FEMX_CUDA_ARCHITECTURES must be CUDA architecture numbers."
fi
select_source_profile

if [[ "$CHECK_ONLY" == true ]]; then
    echo "Checking full local $FEMX_LOCAL_PROFILE runtime"
    check_local_runtime
    echo "Local setup verification complete."
    exit 0
fi

if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    prepare_develop_sources
else
    prepare_release_sources
fi
check_source_profile

while IFS= read -r -d '' case_file; do
    case_dir="${case_file%%/studies/*}"
    mkdir -p \
        "$case_dir/geometry" \
        "$case_dir/project" \
        "$case_dir/mesh" \
        "$case_dir/runs"
done < <(find "$LAB_ROOT/cases" -type f -path '*/studies/*.yaml' -print0)

echo "Building full local $FEMX_LOCAL_PROFILE runtime at $FEMX_LOCAL_PREFIX"
environment_update=(
    env update
    --prefix "$FEMX_LOCAL_PREFIX"
    --file "$LAB_ROOT/environment.yml"
    --prune
)
"$FEMX_LOCAL_CONDA" "${environment_update[@]}"

if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    "$FEMX_LOCAL_CONDA" env update \
        --prefix "$FEMX_LOCAL_PREFIX" \
        --file "$LAB_ROOT/environment-dev.yml"
fi

echo "Building CUDA-enabled ReSolve from $RESOLVE_SOURCE"
build_resolve

echo "Building femx with CUDA, ReSolve, and PETSc"
install_femx_packages

echo "Verifying full local runtime"
check_local_runtime

echo
echo "Local $FEMX_LOCAL_PROFILE setup complete: $FEMX_LOCAL_PREFIX"
if [[ "$LOCAL_PROFILE" == "develop" ]]; then
    echo "Activate it with: conda activate $FEMX_LOCAL_PREFIX"
    echo "Run CFD locally with: bash scripts/local/run.sh --develop cases/2d-cavity/studies/linear-solver/re100-collect.yaml"
    echo "Recheck it later with: bash scripts/local/setup.sh --develop --check"
else
    echo "Launch Studio with: bash scripts/local/studio.sh"
    echo "Run CFD locally with: bash scripts/local/run.sh cases/2d-cavity/studies/forward/re1000-petsc.yaml 4"
    echo "Recheck it later with: bash scripts/local/setup.sh --check"
fi
