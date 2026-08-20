#!/usr/bin/env bash

# Shared helpers for local commands and balthasar210 remote commands.
# Callers define LAB_ROOT before sourcing this file.

die() {
    echo "$*" >&2
    exit 1
}

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        die "Required command not found: $1"
    fi
}

resolve_case_path() {
    if [[ $# -ne 1 ]]; then
        return 1
    fi

    local input="$1"
    local candidate
    local cases_root

    while [[ "$input" == ./* ]]; do
        input="${input#./}"
    done
    if [[ -z "$input" ]]; then
        return 1
    fi

    if [[ "$input" == /* ]]; then
        candidate="$input"
    elif [[ "$input" == cases/* ]]; then
        candidate="$LAB_ROOT/$input"
    else
        candidate="$LAB_ROOT/cases/$input"
    fi

    if [[ -d "$candidate" ]]; then
        candidate="$candidate/conditions/case.yaml"
    fi
    if [[ ! -f "$candidate" ]]; then
        die "Case YAML does not exist: $candidate"
    fi
    if [[ "$candidate" != *.yaml && "$candidate" != *.yml ]]; then
        die "Case file must end with .yaml or .yml: $candidate"
    fi

    cases_root="$(cd -- "$LAB_ROOT/cases" && pwd -P)"
    CASE_FILE_DIR="$(cd -- "$(dirname -- "$candidate")" && pwd -P)"
    CASE_FILE="$CASE_FILE_DIR/$(basename -- "$candidate")"
    if [[ "$CASE_FILE" != "$cases_root/"* ]]; then
        die "Case YAML must be under $cases_root: $CASE_FILE"
    fi

    CASE_RELATIVE_FILE="${CASE_FILE#"$cases_root/"}"
    if [[ "$CASE_RELATIVE_FILE" != */* ]]; then
        die "Case YAML must be inside a physical-problem directory."
    fi
    CASE_ROOT_NAME="${CASE_RELATIVE_FILE%%/*}"
    CASE_ROOT="$cases_root/$CASE_ROOT_NAME"
    CASE_NAME="$(basename -- "$CASE_FILE")"
    CASE_NAME="${CASE_NAME%.*}"
    CASE_JOB_RELATIVE="${CASE_RELATIVE_FILE%.*}"
    CASE_PATH="cases/$CASE_RELATIVE_FILE"
}

set_local_environment_defaults() {
    local profile="${1:-stable}"

    if [[ "$profile" != "stable" && "$profile" != "develop" ]]; then
        die "Local profile must be stable or develop: $profile"
    fi

    FEMX_LOCAL_CONDA="${FEMX_LOCAL_CONDA:-conda}"
    FEMX_LOCAL_PROFILE="$profile"
    if [[ "$profile" == "develop" ]]; then
        FEMX_LOCAL_PREFIX="${FEMX_LOCAL_DEVELOP_PREFIX:-$LAB_ROOT/.conda-dev}"
    else
        FEMX_LOCAL_PREFIX="${FEMX_LOCAL_STABLE_PREFIX:-$LAB_ROOT/.conda}"
    fi

    if [[ "$FEMX_LOCAL_PREFIX" != /* || "$FEMX_LOCAL_PREFIX" == "/" ]]; then
        die "FEMX_LOCAL_PREFIX must be a safe absolute path other than /."
    fi

    # Make locally installed tools available without activating the environment.
    if [[ -d "$FEMX_LOCAL_PREFIX/bin" ]]; then
        PATH="$FEMX_LOCAL_PREFIX/bin:$PATH"
    fi
}

load_local_config() {
    local profile="${1:-stable}"

    set_local_environment_defaults "$profile"
    FEMX_LOCAL_MPI_PROCESSES="${FEMX_LOCAL_MPI_PROCESSES:-1}"
    FEMX_LOCAL_BUILD_JOBS="${FEMX_LOCAL_BUILD_JOBS:-$(nproc)}"
    if [[ ! "$FEMX_LOCAL_MPI_PROCESSES" =~ ^[1-9][0-9]*$ ]]; then
        die "FEMX_LOCAL_MPI_PROCESSES must be a positive integer."
    fi
    if [[ ! "$FEMX_LOCAL_BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
        die "FEMX_LOCAL_BUILD_JOBS must be a positive integer."
    fi
}

require_local_conda() {
    if [[ "$FEMX_LOCAL_CONDA" == */* ]]; then
        if [[ ! -x "$FEMX_LOCAL_CONDA" ]]; then
            die "Local Conda executable not found: $FEMX_LOCAL_CONDA"
        fi
    else
        require_command "$FEMX_LOCAL_CONDA"
    fi
}

run_in_local_environment() {
    "$FEMX_LOCAL_CONDA" run --no-capture-output \
        --prefix "$FEMX_LOCAL_PREFIX" \
        env -u CUDA_HOME -u CUDA_PATH -u CUDACXX -u CUDAHOSTCXX \
        LD_LIBRARY_PATH="$FEMX_LOCAL_PREFIX/lib" "$@"
}

load_remote_config() {
    local profile="${1:-stable}"
    local config="$LAB_ROOT/remote.env"

    if [[ "$profile" != "stable" && "$profile" != "develop" ]]; then
        die "Remote profile must be stable or develop: $profile"
    fi
    if [[ ! -f "$config" ]]; then
        die "Missing remote settings: $config"
    fi

    # shellcheck disable=SC1090
    source "$config"
    : "${FEMX_REMOTE_HOST:?Set FEMX_REMOTE_HOST in remote.env}"
    : "${FEMX_REMOTE_ROOT:?Set FEMX_REMOTE_ROOT in remote.env}"
    : "${FEMX_REMOTE_CONDA:?Set FEMX_REMOTE_CONDA in remote.env}"

    FEMX_REMOTE_PROFILE="$profile"
    FEMX_REMOTE_SSH_OPTIONS="${FEMX_REMOTE_SSH_OPTIONS:-}"
    FEMX_REMOTE_RSYNC="${FEMX_REMOTE_RSYNC:-/usr/bin/rsync}"
    FEMX_REMOTE_CUDA_ARCHITECTURES="${FEMX_REMOTE_CUDA_ARCHITECTURES:-86}"
    FEMX_REMOTE_BUILD_JOBS="${FEMX_REMOTE_BUILD_JOBS:-8}"
    FEMX_REMOTE_MPI_PROCESSES="${FEMX_REMOTE_MPI_PROCESSES:-1}"
    if [[ "$profile" == "develop" ]]; then
        FEMX_REMOTE_PREFIX="$FEMX_REMOTE_ROOT/.conda-dev"
    else
        FEMX_REMOTE_PREFIX="$FEMX_REMOTE_ROOT/.conda"
    fi

    if [[ "$FEMX_REMOTE_ROOT" != /* || "$FEMX_REMOTE_ROOT" == "/" ]]; then
        die "FEMX_REMOTE_ROOT must be a safe absolute path other than /."
    fi
    if [[ "$FEMX_REMOTE_ROOT" =~ [[:space:]] ]]; then
        die "Remote paths must not contain whitespace."
    fi
    if [[ "$FEMX_REMOTE_CONDA" != /* || "$FEMX_REMOTE_CONDA" == "/" ]]; then
        die "FEMX_REMOTE_CONDA must be an absolute executable path."
    fi
    if [[ ! "$FEMX_REMOTE_MPI_PROCESSES" =~ ^[1-9][0-9]*$ ]]; then
        die "FEMX_REMOTE_MPI_PROCESSES must be a positive integer."
    fi
    if [[ ! "$FEMX_REMOTE_BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
        die "FEMX_REMOTE_BUILD_JOBS must be a positive integer."
    fi
    if [[ ! "$FEMX_REMOTE_CUDA_ARCHITECTURES" =~ ^[0-9]+(;[0-9]+)*$ ]]; then
        die "FEMX_REMOTE_CUDA_ARCHITECTURES must be CUDA architecture numbers."
    fi

    read -r -a SSH_OPTION_ARGS <<<"$FEMX_REMOTE_SSH_OPTIONS"
    RSYNC_SHELL="ssh${FEMX_REMOTE_SSH_OPTIONS:+ $FEMX_REMOTE_SSH_OPTIONS}"
}

remote_ssh() {
    ssh "${SSH_OPTION_ARGS[@]}" "$FEMX_REMOTE_HOST" "$@"
}

remote_case_root() {
    printf '%s/cases/%s\n' "$FEMX_REMOTE_ROOT" "$CASE_ROOT_NAME"
}

remote_case_file() {
    printf '%s/cases/%s\n' "$FEMX_REMOTE_ROOT" "$CASE_RELATIVE_FILE"
}

remote_job_path() {
    printf '%s/.jobs/%s\n' "$FEMX_REMOTE_ROOT" "$CASE_JOB_RELATIVE"
}
