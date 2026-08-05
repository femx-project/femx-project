#!/usr/bin/env bash

# Shared source preparation for local and remote environment setup.
# Callers source common.sh and versions.env before using these functions.

clone_release() {
    local name="$1"
    local url="$2"
    local version="$3"
    local destination="$LAB_ROOT/repo/$name"

    if [[ ! -e "$destination" ]]; then
        git clone --branch "$version" --recursive "$url" "$destination"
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
    mkdir -p "$LAB_ROOT/repo"

    clone_release femx "$FEMX_URL" "$FEMX_VERSION"
    clone_release femx-cfd "$FEMX_CFD_URL" "$FEMX_CFD_VERSION"
    clone_release femx-studio "$FEMX_STUDIO_URL" "$FEMX_STUDIO_VERSION"

    local package
    for package in femx femx-cfd femx-studio; do
        git -C "$LAB_ROOT/repo/$package" submodule update --init --recursive
        if [[ -n "$(git -C "$LAB_ROOT/repo/$package" status --porcelain)" ]]; then
            die "$package has local changes after updating submodules."
        fi
    done
}
