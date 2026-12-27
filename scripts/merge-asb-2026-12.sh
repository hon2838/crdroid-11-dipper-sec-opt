#!/usr/bin/env bash
# Fetch and merge LineageOS 22.2 ASB updates (up to 2026-12-01) into a synced
# crDroid 11 (15.0) dipper source tree on branch crdroid-11.17-sec.
#
# Usage: ./scripts/merge-asb-2026-12.sh <rom-root> [branch=crdroid-11.17-sec]
#
# NOTE: Do NOT run `repo sync` after running this script — repo tracks
# .repo/manifests/default.xml and would revert the 18 newly-forked ASB repos.

set -uo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <rom-root> [branch=crdroid-11.17-sec]" >&2
    exit 1
fi

ROM_ROOT="$(cd "$1" && pwd)"
BRANCH="${2:-crdroid-11.17-sec}"
REMOTE_NAME="lineage22"
REMOTE_BRANCH="lineage-22.2"

# 39 overlapping crDroid / device forks (excludes unused sm8150/sm8350 display forks)
MERGE_REPOS=(
    "android|android"
    "art|android_art"
    "bionic|android_bionic"
    "bootable/recovery|android_bootable_recovery"
    "build/make|android_build"
    "build/soong|android_build_soong"
    "device/lineage/sepolicy|android_device_lineage_sepolicy"
    "device/xiaomi/dipper|android_device_xiaomi_dipper"
    "device/xiaomi/sdm845-common|android_device_xiaomi_sdm845-common"
    "frameworks/av|android_frameworks_av"
    "frameworks/base|android_frameworks_base"
    "frameworks/libs/systemui|android_frameworks_libs_systemui"
    "frameworks/native|android_frameworks_native"
    "hardware/google/pixel|android_hardware_google_pixel"
    "hardware/interfaces|android_hardware_interfaces"
    "hardware/xiaomi|android_hardware_xiaomi"
    "kernel/xiaomi/sdm845|android_kernel_xiaomi_sdm845"
    "lineage-sdk|android_lineage-sdk"
    "packages/apps/Backgrounds|android_packages_apps_Backgrounds"
    "packages/apps/Dialer|android_packages_apps_Dialer"
    "packages/apps/DocumentsUI|android_packages_apps_DocumentsUI"
    "packages/apps/LineageParts|android_packages_apps_LineageParts"
    "packages/apps/Messaging|android_packages_apps_Messaging"
    "packages/apps/Settings|android_packages_apps_Settings"
    "packages/apps/SetupWizard|android_packages_apps_SetupWizard"
    "packages/apps/ThemePicker|android_packages_apps_ThemePicker"
    "packages/apps/Updater|android_packages_apps_Updater"
    "packages/apps/WallpaperPicker2|android_packages_apps_WallpaperPicker2"
    "packages/inputmethods/LatinIME|android_packages_inputmethods_LatinIME"
    "packages/modules/Bluetooth|android_packages_modules_Bluetooth"
    "packages/modules/Wifi|android_packages_modules_Wifi"
    "packages/services/DeviceAsWebcam|android_packages_services_DeviceAsWebcam"
    "packages/services/Telecomm|android_packages_services_Telecomm"
    "packages/services/Telephony|android_packages_services_Telephony"
    "system/core|android_system_core"
    "system/media|android_system_media"
    "system/sepolicy|android_system_sepolicy"
    "system/update_engine|android_system_update_engine"
    "vendor/lineage|android_vendor_lineage"
)

# 18 newly-forked LineageOS 22.2 ASB repos (Sep–Dec 2026) — fast-forward only
FF_ASB_REPOS=(
    "external/aac|android_external_aac"
    "external/conscrypt|android_external_conscrypt"
    "external/freetype|android_external_freetype"
    "external/libhevc|android_external_libhevc"
    "external/libopenapv|android_external_libopenapv"
    "external/tremolo|android_external_tremolo"
    "hardware/nxp/nfc|android_hardware_nxp_nfc"
    "packages/apps/TV|android_packages_apps_TV"
    "packages/modules/NeuralNetworks|android_packages_modules_NeuralNetworks"
    "packages/services/BuiltInPrintService|android_packages_services_BuiltInPrintService"
    "system/apex|android_system_apex"
    "system/ca-certificates|android_system_ca-certificates"
    "system/gsid|android_system_gsid"
    "system/incremental_delivery|android_system_incremental_delivery"
    "system/keymint|android_system_keymint"
    "system/libfmq|android_system_libfmq"
    "system/libufdt|android_system_libufdt"
    "trusty/user/base|android_trusty_user_base"
)

CLEAN=()
CONFLICTS=()
FAILED=()

sync_repo() {
    local entry="$1"
    local mode="$2"
    local path="${entry%%|*}"
    local lrepo="${entry##*|}"
    local dir="$ROM_ROOT/$path"
    local url="https://github.com/LineageOS/${lrepo}.git"

    if [ ! -d "$dir/.git" ] && [ ! -f "$dir/.git" ]; then
        echo "[MISSING] $path"
        FAILED+=("$path (missing dir)")
        return
    fi

    echo "=== [$mode] $path <- $lrepo ==="
    if git -C "$dir" show-ref --verify --quiet "refs/heads/$BRANCH"; then
        git -C "$dir" checkout -q "$BRANCH"
    else
        git -C "$dir" checkout -q -b "$BRANCH"
    fi

    if git -C "$dir" remote get-url "$REMOTE_NAME" >/dev/null 2>&1; then
        git -C "$dir" remote set-url "$REMOTE_NAME" "$url"
    else
        git -C "$dir" remote add "$REMOTE_NAME" "$url"
    fi

    if ! git -C "$dir" fetch -q "$REMOTE_NAME" "$REMOTE_BRANCH"; then
        echo "[FETCH_FAIL] $path"
        FAILED+=("$path (fetch failed)")
        return
    fi

    if [ "$mode" = "ff" ]; then
        if git -C "$dir" merge --ff-only "$REMOTE_NAME/$REMOTE_BRANCH"; then
            CLEAN+=("$path (ff)")
        else
            echo "[FF_FAIL] $path"
            FAILED+=("$path (ff-only failed)")
        fi
    else
        if git -C "$dir" merge --no-edit "$REMOTE_NAME/$REMOTE_BRANCH"; then
            CLEAN+=("$path (merge)")
        else
            echo "[CONFLICT] $path — resolve per docs/ASB-2026-12.md and commit"
            CONFLICTS+=("$path")
        fi
    fi
}

for entry in "${MERGE_REPOS[@]}"; do
    sync_repo "$entry" "merge"
done

for entry in "${FF_ASB_REPOS[@]}"; do
    sync_repo "$entry" "ff"
done

echo ""
echo "================ SUMMARY ================"
echo "Clean / Up-to-date : ${#CLEAN[@]}"
echo "Conflicts to solve : ${#CONFLICTS[@]}"
echo "Failures           : ${#FAILED[@]}"

if [ ${#CONFLICTS[@]} -gt 0 ]; then
    echo ""
    echo "Repos with merge conflicts (see docs/ASB-2026-12.md):"
    for r in "${CONFLICTS[@]}"; do echo "  - $r"; done
fi

if [ ${#FAILED[@]} -gt 0 ]; then
    echo ""
    echo "Repos that failed:"
    for r in "${FAILED[@]}"; do echo "  - $r"; done
    exit 1
fi

PATCH_FILE="$ROM_ROOT/build/release/flag_values/bp1a/RELEASE_PLATFORM_SECURITY_PATCH.textproto"
if [ -f "$PATCH_FILE" ]; then
    echo ""
    echo "Platform security patch file ($PATCH_FILE):"
    grep -i "string_value" "$PATCH_FILE" || cat "$PATCH_FILE"
fi
