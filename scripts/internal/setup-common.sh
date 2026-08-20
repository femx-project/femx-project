#!/usr/bin/env bash

# Shared source preparation for local stable and development setup.
# Callers source common.sh and versions.env before using these functions.

clone_release() {
    local name="$1"
    local url="$2"
    local version="$3"
    local recursive="${4:-true}"
    local destination="$LAB_ROOT/sources/release/$name"
    local -a clone_args

    if [[ ! -e "$destination" ]]; then
        clone_args=(clone --branch "$version")
        if [[ "$recursive" == true ]]; then
            clone_args+=(--recursive)
        fi
        git "${clone_args[@]}" "$url" "$destination"
    elif [[ ! -d "$destination/.git" ]]; then
        die "Existing path is not a Git repository: $destination"
    fi

    local actual_version
    actual_version="$(git -C "$destination" describe --tags --exact-match HEAD 2>/dev/null || true)"
    if [[ "$actual_version" != "$version" ]]; then
        die "$name is at '${actual_version:-an untagged commit}', expected '$version'.
Move local work aside before running setup."
    fi
    if [[ -n "$(git -C "$destination" status --porcelain)" ]]; then
        die "$name has local changes: $destination
Move local work aside before running setup."
    fi
}

prepare_release_sources() {
    require_command git
    mkdir -p "$LAB_ROOT/sources/release"

    clone_release femx "$FEMX_URL" "$FEMX_VERSION"
    clone_release femx-cfd "$FEMX_CFD_URL" "$FEMX_CFD_VERSION"
    clone_release femx-studio "$FEMX_STUDIO_URL" "$FEMX_STUDIO_VERSION"
    clone_release resolve "$RESOLVE_URL" "$RESOLVE_VERSION" false

    local package
    for package in femx femx-cfd femx-studio; do
        git -C "$LAB_ROOT/sources/release/$package" submodule update --init --recursive
        if [[ -n "$(git -C "$LAB_ROOT/sources/release/$package" status --porcelain)" ]]; then
            die "$package has local changes after updating submodules."
        fi
    done
}

prepare_develop_sources() {
    require_command git
    mkdir -p "$LAB_ROOT/sources/dev"

    local package
    for package in femx femx-cfd femx-ml femx-studio; do
        if [[ ! -d "$LAB_ROOT/sources/dev/$package/.git" ]]; then
            die "Development source repository is missing: $LAB_ROOT/sources/dev/$package"
        fi
    done

    local destination="$LAB_ROOT/sources/dev/resolve"
    if [[ ! -e "$destination" ]]; then
        git clone --branch "$RESOLVE_DEVELOP_BRANCH" --single-branch \
            "$RESOLVE_URL" "$destination"
    elif [[ ! -d "$destination/.git" ]]; then
        die "Existing path is not a Git repository: $destination"
    fi

    local actual_branch
    actual_branch="$(git -C "$destination" branch --show-current)"
    if [[ "$actual_branch" != "$RESOLVE_DEVELOP_BRANCH" ]]; then
        die "resolve is on '${actual_branch:-a detached HEAD}', expected '$RESOLVE_DEVELOP_BRANCH'."
    fi
}
