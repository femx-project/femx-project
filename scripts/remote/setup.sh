#!/usr/bin/env bash
set -euo pipefail

# Synchronize this project and build the stable or development runtime on
# balthasar210. The actual build is delegated to local/setup.sh on the server
# so local and remote CUDA/ReSolve/PETSc configurations cannot drift apart.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"

# shellcheck source=../internal/common.sh
source "$SCRIPT_DIR/../internal/common.sh"
# shellcheck source=../internal/setup-common.sh
source "$SCRIPT_DIR/../internal/setup-common.sh"
# shellcheck source=../../versions.env
source "$LAB_ROOT/versions.env"

usage() {
    echo "Usage: bash scripts/remote/setup.sh [--develop] [--check]" >&2
}

REMOTE_PROFILE=stable
CHECK_ONLY=false
for argument in "$@"; do
    case "$argument" in
        --develop)
            REMOTE_PROFILE=develop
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

require_command ssh
load_remote_config "$REMOTE_PROFILE"

remote_setup_command() {
    remote_ssh bash -s -- \
        "$FEMX_REMOTE_ROOT" \
        "$FEMX_REMOTE_CONDA" \
        "$FEMX_REMOTE_CUDA_ARCHITECTURES" \
        "$FEMX_REMOTE_BUILD_JOBS" \
        "$REMOTE_PROFILE" \
        "$CHECK_ONLY" <<'REMOTE'
set -euo pipefail
project_root="$1"
conda_executable="$2"
cuda_architectures="$3"
build_jobs="$4"
profile="$5"
check_only="$6"

setup_args=()
if [[ "$profile" == "develop" ]]; then
    setup_args+=(--develop)
fi
if [[ "$check_only" == true ]]; then
    setup_args+=(--check)
fi

cd -- "$project_root"
FEMX_LOCAL_CONDA="$conda_executable" \
FEMX_LOCAL_STABLE_PREFIX="$project_root/.conda" \
FEMX_LOCAL_DEVELOP_PREFIX="$project_root/.conda-dev" \
FEMX_LOCAL_BUILD_JOBS="$build_jobs" \
FEMX_CUDA_ARCHITECTURES="$cuda_architectures" \
    bash scripts/local/setup.sh "${setup_args[@]}"
REMOTE
}

if [[ "$CHECK_ONLY" == true ]]; then
    echo "Checking $REMOTE_PROFILE runtime on $FEMX_REMOTE_HOST"
    remote_setup_command
    echo "Remote setup verification complete."
    exit 0
fi

require_command git
require_command rsync
if [[ "$REMOTE_PROFILE" == "develop" ]]; then
    prepare_develop_sources
fi

echo "Preparing $FEMX_REMOTE_ROOT on $FEMX_REMOTE_HOST"
remote_ssh bash -s -- \
    "$FEMX_REMOTE_ROOT" "$FEMX_REMOTE_CONDA" "$FEMX_REMOTE_RSYNC" <<'REMOTE'
set -euo pipefail
project_root="$1"
conda_executable="$2"
rsync_executable="$3"

if [[ "$project_root" != /home/*/dev/femx-project ]]; then
    echo "Refusing unexpected remote project root: $project_root" >&2
    exit 1
fi
if [[ ! -x "$conda_executable" ]]; then
    echo "Remote Conda executable not found: $conda_executable" >&2
    exit 1
fi
if [[ ! -x "$rsync_executable" ]]; then
    echo "Remote rsync executable not found: $rsync_executable" >&2
    exit 1
fi

mkdir -p "$project_root" "$project_root/cases" "$project_root/sources/dev"
REMOTE

echo "Synchronizing project files"
(
    cd -- "$LAB_ROOT"
    while IFS= read -r -d '' file; do
        if [[ -e "$file" ]]; then
            printf '%s\0' "$file"
        fi
    done < <(git ls-files -z --cached --others --exclude-standard)
) | rsync -az --from0 --files-from=- --relative \
    --rsh "$RSYNC_SHELL" --rsync-path "$FEMX_REMOTE_RSYNC" \
    "$LAB_ROOT/" "$FEMX_REMOTE_HOST:$FEMX_REMOTE_ROOT/"

if [[ "$REMOTE_PROFILE" == "develop" ]]; then
    echo "Preparing development repositories on $FEMX_REMOTE_HOST"
    remote_ssh bash -s -- "$FEMX_REMOTE_ROOT" <<'REMOTE'
set -euo pipefail
project_root="$1"

# shellcheck source=/dev/null
source "$project_root/versions.env"

ensure_repository() {
    local name="$1"
    local url="$2"
    local branch="$3"
    local recursive="$4"
    local destination="$project_root/sources/dev/$name"
    local -a clone_args=(clone --branch "$branch" --single-branch)

    if [[ ! -e "$destination" ]]; then
        if [[ "$recursive" == true ]]; then
            clone_args+=(--recursive)
        fi
        git "${clone_args[@]}" "$url" "$destination"
    elif [[ ! -d "$destination/.git" ]]; then
        echo "Existing remote source is not a Git repository: $destination" >&2
        exit 1
    fi

    local actual_branch
    actual_branch="$(git -C "$destination" branch --show-current)"
    if [[ "$actual_branch" != "$branch" ]]; then
        echo "$name is on '${actual_branch:-a detached HEAD}', expected '$branch'." >&2
        exit 1
    fi
    if [[ "$recursive" == true ]]; then
        git -C "$destination" submodule update --init --recursive
    fi
}

ensure_repository femx "$FEMX_URL" "$FEMX_DEVELOP_BRANCH" true
ensure_repository femx-cfd "$FEMX_CFD_URL" "$FEMX_CFD_DEVELOP_BRANCH" true
ensure_repository femx-ml "$FEMX_ML_URL" "$FEMX_ML_DEVELOP_BRANCH" true
ensure_repository femx-studio "$FEMX_STUDIO_URL" \
    "$FEMX_STUDIO_DEVELOP_BRANCH" true
ensure_repository resolve "$RESOLVE_URL" "$RESOLVE_DEVELOP_BRANCH" false
REMOTE

    SOURCE_RSYNC_ARGS=(
        -az
        --delete
        --rsh "$RSYNC_SHELL"
        --rsync-path "$FEMX_REMOTE_RSYNC"
        --exclude=.git
        --exclude=build
        --exclude=__pycache__
        --exclude='*.pyc'
        --exclude=.pytest_cache
        --exclude=.ruff_cache
    )
    for package in femx femx-cfd femx-ml femx-studio resolve; do
        echo "Synchronizing sources/dev/$package"
        rsync "${SOURCE_RSYNC_ARGS[@]}" \
            "$LAB_ROOT/sources/dev/$package/" \
            "$FEMX_REMOTE_HOST:$FEMX_REMOTE_ROOT/sources/dev/$package/"
    done
fi

echo "Building $REMOTE_PROFILE runtime at $FEMX_REMOTE_HOST:$FEMX_REMOTE_PREFIX"
remote_setup_command

echo
echo "Remote $REMOTE_PROFILE setup complete: $FEMX_REMOTE_HOST:$FEMX_REMOTE_PREFIX"
if [[ "$REMOTE_PROFILE" == "develop" ]]; then
    echo "Recheck it later with: bash scripts/remote/setup.sh --develop --check"
else
    echo "Recheck it later with: bash scripts/remote/setup.sh --check"
fi
