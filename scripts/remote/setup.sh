#!/usr/bin/env bash
set -euo pipefail

# Build and verify the full runtime on the workstation only.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"
# shellcheck source=../internal/setup-common.sh
source "$SCRIPT_DIR/../internal/setup-common.sh"
# shellcheck source=../../versions.env
source "$LAB_ROOT/versions.env"

usage() {
    echo "Usage: bash scripts/remote/setup.sh [--check]" >&2
}

check_remote_runtime() {
    remote_ssh bash -s -- \
        "$STM_CFD_PREFIX" "$FEMX_VERSION" "$FEMX_CFD_VERSION" \
        "$FEMX_STUDIO_VERSION" "$STM_REMOTE_RSYNC" <<'REMOTE'
set -euo pipefail
prefix="$1"
femx_expected="${2#v}"
cfd_expected="${3#v}"
studio_expected="${4#v}"
rsync_executable="$5"

for executable in python femx-cfd femx-studio mpiexec; do
    if [[ ! -x "$prefix/bin/$executable" ]]; then
        echo "Missing runtime executable: $prefix/bin/$executable" >&2
        exit 1
    fi
done
if ! command -v setsid >/dev/null 2>&1; then
    echo "Required workstation command not found: setsid" >&2
    exit 1
fi
if [[ ! -x "$rsync_executable" ]]; then
    echo "Required workstation executable not found: $rsync_executable" >&2
    exit 1
fi

"$prefix/bin/python" - "$femx_expected" "$cfd_expected" \
    "$studio_expected" <<'PY'
from importlib.metadata import version
import sys

import femx
import femx_cfd
import gmsh
import PySide6
import studio
import vtk

expected_femx, expected_cfd, expected_studio = sys.argv[1:]
actual_femx = version("femx")
actual_cfd = version("femx-cfd")
actual_studio = version("femx-studio")
if actual_femx != expected_femx:
    raise SystemExit(f"femx: expected {expected_femx}, found {actual_femx}")
if actual_cfd != expected_cfd:
    raise SystemExit(f"femx-cfd: expected {expected_cfd}, found {actual_cfd}")
if actual_studio != expected_studio:
    raise SystemExit(
        f"femx-studio: expected {expected_studio}, found {actual_studio}"
    )
if femx.SolverType.PETSC not in femx.solver_types():
    raise SystemExit("femx PETSc backend is unavailable")
print(f"femx: {actual_femx}")
print(f"femx-cfd: {actual_cfd}")
print(f"femx-studio: {actual_studio}")
print("PETSc backend: available")
print("Qt/VTK/Gmsh imports: available")
PY
"$prefix/bin/femx-cfd" --help >/dev/null
"$prefix/bin/mpiexec" --version >/dev/null 2>&1
echo "femx-cfd CLI: available"
echo "femx-studio launcher: available"
echo "MPI launcher: available"
echo "Remote rsync: available"
REMOTE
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

require_command ssh
load_workstation_config

if [[ "$CHECK_ONLY" == true ]]; then
    echo "Checking full runtime on $STM_WORKSTATION"
    check_remote_runtime
    echo "Remote setup verification complete."
    exit 0
fi

require_command rsync
: "${STM_REMOTE_CONDA:?Set STM_REMOTE_CONDA in workstation.env for setup}"
if [[ "$STM_REMOTE_CONDA" != /* || "$STM_REMOTE_CONDA" == "/" ]]; then
    die "STM_REMOTE_CONDA must be an absolute executable path."
fi
prepare_release_sources

REMOTE_SETUP_ROOT="$STM_REMOTE_ROOT/.setup"
REMOTE_SOURCE_ROOT="$REMOTE_SETUP_ROOT/source"
REMOTE_CASES_ROOT="$STM_REMOTE_ROOT/cases"

echo "Preparing setup area on $STM_WORKSTATION"
remote_ssh bash -s -- \
    "$REMOTE_SETUP_ROOT" "$REMOTE_SOURCE_ROOT" "$REMOTE_CASES_ROOT" \
    "$STM_REMOTE_CONDA" "$STM_REMOTE_RSYNC" <<'REMOTE'
set -euo pipefail
setup_root="$1"
source_root="$2"
cases_root="$3"
conda_executable="$4"
rsync_executable="$5"

if [[ ! -x "$conda_executable" ]]; then
    echo "Remote Conda executable not found: $conda_executable" >&2
    exit 1
fi
if [[ ! -x "$rsync_executable" ]]; then
    echo "Remote rsync executable not found: $rsync_executable" >&2
    exit 1
fi
mkdir -p \
    "$setup_root" \
    "$cases_root" \
    "$source_root/femx" \
    "$source_root/femx-cfd" \
    "$source_root/femx-studio"
REMOTE

RSYNC_ARGS=(-az --delete --rsh "$RSYNC_SHELL" --rsync-path "$REMOTE_RSYNC_COMMAND")
RSYNC_EXCLUDES=(--exclude=.git --exclude=build --exclude=__pycache__ --exclude='*.pyc')

echo "Uploading fixed release sources"
rsync "${RSYNC_ARGS[@]}" "$LAB_ROOT/environment-remote.yml" \
    "$STM_WORKSTATION:$REMOTE_SETUP_ROOT/environment-remote.yml"
rsync "${RSYNC_ARGS[@]}" "${RSYNC_EXCLUDES[@]}" \
    "$LAB_ROOT/repo/femx/" "$STM_WORKSTATION:$REMOTE_SOURCE_ROOT/femx/"
rsync "${RSYNC_ARGS[@]}" "${RSYNC_EXCLUDES[@]}" \
    "$LAB_ROOT/repo/femx-cfd/" "$STM_WORKSTATION:$REMOTE_SOURCE_ROOT/femx-cfd/"
rsync "${RSYNC_ARGS[@]}" "${RSYNC_EXCLUDES[@]}" \
    "$LAB_ROOT/repo/femx-studio/" \
    "$STM_WORKSTATION:$REMOTE_SOURCE_ROOT/femx-studio/"

echo "Building full remote runtime at $STM_CFD_PREFIX"
remote_ssh bash -s -- \
    "$STM_REMOTE_CONDA" "$STM_CFD_PREFIX" "$REMOTE_SETUP_ROOT" <<'REMOTE'
set -euo pipefail
conda_executable="$1"
prefix="$2"
setup_root="$3"

"$conda_executable" env update \
    --prefix "$prefix" \
    --file "$setup_root/environment-remote.yml" \
    --prune
"$conda_executable" run --no-capture-output --prefix "$prefix" \
    python -m pip install --force-reinstall --no-deps --no-build-isolation \
    "$setup_root/source/femx"
"$conda_executable" run --no-capture-output --prefix "$prefix" \
    python -m pip install --force-reinstall --no-deps --no-build-isolation \
    "$setup_root/source/femx-cfd"
"$conda_executable" run --no-capture-output --prefix "$prefix" \
    python -m pip install --force-reinstall --no-deps --no-build-isolation \
    "$setup_root/source/femx-studio"
REMOTE

echo "Verifying full remote runtime"
check_remote_runtime

echo
echo "Remote setup complete: $STM_WORKSTATION:$STM_CFD_PREFIX"
echo "Recheck it later with: bash scripts/remote/setup.sh --check"
