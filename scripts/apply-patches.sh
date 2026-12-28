#!/usr/bin/env bash
# Apply the Pass 1–5 optimization patch series via `git am --3way`.
#
# Usage: ./scripts/apply-patches.sh <rom-root>

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <rom-root>" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ROM_ROOT="$(cd "$1" && pwd)"

check_clean() {
    local dir="$1"
    local allow_file="${2:-}"
    local dirty
    dirty="$(git -C "$dir" status --porcelain)"
    if [ -n "$allow_file" ]; then
        dirty="$(printf '%s\n' "$dirty" | grep -v " ${allow_file}\$" || true)"
    fi
    if [ -n "$dirty" ]; then
        echo "ERROR: $dir has uncommitted changes:" >&2
        printf '%s\n' "$dirty" >&2
        exit 1
    fi
}

apply_series() {
    local target_dir="$1"
    local patch_dir="$2"
    local allow_file="${3:-}"

    if [ ! -d "$target_dir" ]; then
        echo "ERROR: Missing target directory: $target_dir" >&2
        exit 1
    fi

    check_clean "$target_dir" "$allow_file"

    local patches=("$patch_dir"/*.patch)
    if [ ${#patches[@]} -eq 0 ]; then
        echo "ERROR: No patches found in $patch_dir" >&2
        exit 1
    fi

    echo "=== Applying ${#patches[@]} patches to $target_dir ==="
    git -C "$target_dir" am --3way "${patches[@]}"
    echo "=== Done: $target_dir ==="
}

# Ignore benign fs/internal.h auto-injection by KernelSU Next's Makefile
apply_series \
    "$ROM_ROOT/kernel/xiaomi/sdm845" \
    "$REPO_ROOT/patches/kernel-xiaomi-sdm845" \
    "fs/internal.h"

apply_series \
    "$ROM_ROOT/device/xiaomi/sdm845-common" \
    "$REPO_ROOT/patches/device-xiaomi-sdm845-common"

apply_series \
    "$ROM_ROOT/build/soong" \
    "$REPO_ROOT/patches/build-soong"

echo "All Pass 1–5.1 patches applied cleanly."
