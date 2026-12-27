#!/usr/bin/env bash
# Clean-environment, RAM-safe build wrapper for crDroid 11.17 (dipper).
#
# Usage:
#   ./scripts/build.sh [--clean-kconfig] <rom-root> [jobs=6] [log-file=build.log]

set -euo pipefail

CLEAN_KCONFIG=0
if [ "${1:-}" = "--clean-kconfig" ]; then
    CLEAN_KCONFIG=1
    shift
fi

if [ $# -lt 1 ]; then
    echo "Usage: $0 [--clean-kconfig] <rom-root> [jobs=6] [log-file=build.log]" >&2
    exit 1
fi

ROM_ROOT="$(cd "$1" && pwd)"
JOBS="${2:-6}"
LOG_FILE="${3:-build.log}"

# Guard 1: Check chromium-webview Git LFS binary (~250 MB vs ~130 B stub)
WEBVIEW_APK="$ROM_ROOT/external/chromium-webview/prebuilt/arm64/webview.apk"
if [ -f "$WEBVIEW_APK" ]; then
    SIZE_BYTES="$(stat -c%s "$WEBVIEW_APK")"
    if [ "$SIZE_BYTES" -lt 10485760 ]; then
        echo "ERROR: $WEBVIEW_APK is only $SIZE_BYTES bytes (Git LFS stub)." >&2
        echo "Run: git -C $ROM_ROOT/external/chromium-webview/prebuilt/arm64 lfs pull" >&2
        exit 1
    fi
fi

# Guard 2: Warn if swap is small on <= 24 GiB RAM hosts
if command -v free >/dev/null 2>&1; then
    SWAP_TOTAL_MB="$(free -m | awk '/^Swap:/ {print $2}')"
    MEM_TOTAL_MB="$(free -m | awk '/^Mem:/ {print $2}')"
    if [ "${MEM_TOTAL_MB:-0}" -le 26000 ] && [ "${SWAP_TOTAL_MB:-0}" -lt 20000 ]; then
        echo "WARNING: Detected ${MEM_TOTAL_MB} MiB RAM and ${SWAP_TOTAL_MB} MiB swap." >&2
        echo "Android 15 soong_build can spike to ~14-16 GiB RSS. Consider enabling a 32 GiB swapfile:" >&2
        echo "  sudo swapon -p 10 /path/to/swapfile" >&2
    fi
fi

# Unset AppImage/desktop env vars that can leak into Android host tools
unset LD_LIBRARY_PATH GSETTINGS_SCHEMA_DIR APPIMAGE APPDIR ARGV0

export PATH="$HOME/bin:/usr/lib64/ccache:/usr/local/bin:/usr/bin:/bin"
export USE_CCACHE=1
export CCACHE_EXEC="${CCACHE_EXEC:-$(command -v ccache || echo /usr/bin/ccache)}"
export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
export USE_THINLTO_CACHE=true
export NINJA_HIGHMEM_NUM_JOBS=1
export GOMEMLIMIT="${GOMEMLIMIT:-9GiB}"
export GOGC="${GOGC:-40}"

cd "$ROM_ROOT"

if [ "$CLEAN_KCONFIG" -eq 1 ]; then
    echo "Removing cached kernel .config so merge_config.sh reapplies dipper.config..."
    rm -f out/target/product/dipper/obj/KERNEL_OBJ/.config
fi

renice -n 5 $$ >/dev/null 2>&1 || true
ionice -c 2 -n 4 -p $$ >/dev/null 2>&1 || true

# Note: Wrap source/breakfast/m in { ... } — never pipe `source build/envsetup.sh` directly.
{
    source build/envsetup.sh
    breakfast dipper
    m -j"$JOBS" bacon
} 2>&1 | tee "$LOG_FILE"
