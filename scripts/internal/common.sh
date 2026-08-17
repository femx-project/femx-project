#!/usr/bin/env bash

# Shared helpers for local commands and workstation-control commands.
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
    local legacy_prefix="${STM_LOCAL_PREFIX:-}"

    if [[ "$profile" != "stable" && "$profile" != "develop" ]]; then
        die "Local profile must be stable or develop: $profile"
    fi

    STM_LOCAL_CONDA="${STM_LOCAL_CONDA:-conda}"
    STM_LOCAL_PROFILE="$profile"
    if [[ "$profile" == "develop" ]]; then
        STM_LOCAL_PREFIX="${STM_LOCAL_DEVELOP_PREFIX:-$LAB_ROOT/.conda-dev}"
    else
        STM_LOCAL_PREFIX="${STM_LOCAL_STABLE_PREFIX:-${legacy_prefix:-$LAB_ROOT/.conda}}"
    fi

    if [[ "$STM_LOCAL_PREFIX" != /* || "$STM_LOCAL_PREFIX" == "/" ]]; then
        die "STM_LOCAL_PREFIX must be a safe absolute path other than /."
    fi

    # Make locally installed tools available without activating the environment.
    if [[ -d "$STM_LOCAL_PREFIX/bin" ]]; then
        PATH="$STM_LOCAL_PREFIX/bin:$PATH"
    fi
}

load_local_config() {
    local profile="${1:-stable}"

    # Keep accepting local overrides in workstation.env for compatibility. The
    # file is optional because local commands do not need workstation settings.
    local config="$LAB_ROOT/workstation.env"
    if [[ -f "$config" ]]; then
        # shellcheck disable=SC1090
        source "$config"
    fi
    set_local_environment_defaults "$profile"
    STM_LOCAL_MPI_PROCESSES="${STM_LOCAL_MPI_PROCESSES:-1}"
    if [[ ! "$STM_LOCAL_MPI_PROCESSES" =~ ^[1-9][0-9]*$ ]]; then
        die "STM_LOCAL_MPI_PROCESSES must be a positive integer."
    fi
}

require_local_conda() {
    if [[ "$STM_LOCAL_CONDA" == */* ]]; then
        if [[ ! -x "$STM_LOCAL_CONDA" ]]; then
            die "Local Conda executable not found: $STM_LOCAL_CONDA"
        fi
    else
        require_command "$STM_LOCAL_CONDA"
    fi
}

load_workstation_config() {
    local config="$LAB_ROOT/workstation.env"
    if [[ ! -f "$config" ]]; then
        die "Missing workstation settings: $config
Create it with: cp workstation.example.env workstation.env"
    fi

    # shellcheck disable=SC1090
    source "$config"
    : "${STM_WORKSTATION:?Set STM_WORKSTATION in workstation.env}"
    : "${STM_REMOTE_ROOT:?Set STM_REMOTE_ROOT in workstation.env}"
    : "${STM_CFD_PREFIX:?Set STM_CFD_PREFIX in workstation.env}"

    STM_SSH_OPTIONS="${STM_SSH_OPTIONS:-}"
    STM_COMMAND_PREFIX="${STM_COMMAND_PREFIX:-}"
    STM_REMOTE_RSYNC="${STM_REMOTE_RSYNC:-/usr/bin/rsync}"
    STM_REMOTE_CONDA="${STM_REMOTE_CONDA:-}"
    STM_SCHEDULER="${STM_SCHEDULER:-direct}"
    STM_MPI_PROCESSES="${STM_MPI_PROCESSES:-1}"
    set_local_environment_defaults

    if [[ "$STM_REMOTE_ROOT" != /* || "$STM_REMOTE_ROOT" == "/" ]]; then
        die "STM_REMOTE_ROOT must be a safe absolute path other than /."
    fi
    if [[ "$STM_CFD_PREFIX" != /* || "$STM_CFD_PREFIX" == "/" ]]; then
        die "STM_CFD_PREFIX must be a safe absolute path other than /."
    fi
    if [[ "$STM_REMOTE_ROOT" =~ [[:space:]] || "$STM_CFD_PREFIX" =~ [[:space:]] ]]; then
        die "Remote paths must not contain whitespace."
    fi
    if [[ ! "$STM_MPI_PROCESSES" =~ ^[1-9][0-9]*$ ]]; then
        die "STM_MPI_PROCESSES must be a positive integer."
    fi
    if [[ "$STM_SCHEDULER" != "direct" && "$STM_SCHEDULER" != "wsl-task" ]]; then
        die "STM_SCHEDULER must be direct or wsl-task."
    fi
    if [[ "$STM_SCHEDULER" == "wsl-task" ]]; then
        : "${STM_WSL_DISTRIBUTION:?Set STM_WSL_DISTRIBUTION in workstation.env}"
        : "${STM_WSL_USER:?Set STM_WSL_USER in workstation.env}"
    fi

    read -r -a SSH_OPTION_ARGS <<<"$STM_SSH_OPTIONS"
    read -r -a COMMAND_PREFIX_ARGS <<<"$STM_COMMAND_PREFIX"
    RSYNC_SHELL="ssh${STM_SSH_OPTIONS:+ $STM_SSH_OPTIONS}"
    REMOTE_RSYNC_COMMAND="${STM_COMMAND_PREFIX:+$STM_COMMAND_PREFIX }$STM_REMOTE_RSYNC"
}

remote_ssh() {
    ssh "${SSH_OPTION_ARGS[@]}" "$STM_WORKSTATION" \
        "${COMMAND_PREFIX_ARGS[@]}" "$@"
}

remote_case_root() {
    printf '%s/cases/%s\n' "$STM_REMOTE_ROOT" "$CASE_ROOT_NAME"
}

remote_case_file() {
    printf '%s/cases/%s\n' "$STM_REMOTE_ROOT" "$CASE_RELATIVE_FILE"
}

remote_job_path() {
    printf '%s/.jobs/%s\n' "$STM_REMOTE_ROOT" "$CASE_JOB_RELATIVE"
}
