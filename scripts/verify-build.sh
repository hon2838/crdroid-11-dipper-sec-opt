#!/usr/bin/env bash
# Validate compiled crDroid 11.17 (dipper) outputs: kernel .config, init scripts,
# build.prop values, ARMv8.2-A LSE / zero-dotprod ISA safety, OTA metadata & SHA-256.
#
# Usage: ./scripts/verify-build.sh <rom-root>

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 <rom-root>" >&2
    exit 1
fi

ROM_ROOT="$(cd "$1" && pwd)"
OUT="$ROM_ROOT/out/target/product/dipper"
PASS=0
FAIL=0

ok()   { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
bad()  { echo "  [FAIL] $1"; FAIL=$((FAIL + 1)); }

check_grep() {
    local file="$1"
    local pattern="$2"
    local label="$3"
    if [ ! -f "$file" ]; then
        bad "$label (missing $file)"
        return
    fi
    if grep -qE "$pattern" "$file"; then
        ok "$label"
    else
        bad "$label (pattern '$pattern' not found in $file)"
    fi
}

check_absent() {
    local file="$1"
    local pattern="$2"
    local label="$3"
    if [ ! -f "$file" ]; then
        bad "$label (missing $file)"
        return
    fi
    if grep -qE "$pattern" "$file"; then
        bad "$label (unexpected match for '$pattern' in $file)"
    else
        ok "$label"
    fi
}

echo "=== 1. Kernel .config ==="
KCFG="$OUT/obj/KERNEL_OBJ/.config"
for sym in \
    CONFIG_BLK_CGROUP=y \
    CONFIG_CFQ_GROUP_IOSCHED=y \
    CONFIG_SCHED_DEBUG=y \
    CONFIG_PSI=y \
    CONFIG_ARM64_LSE_ATOMICS=y \
    CONFIG_CRYPTO_LZ4=y \
    CONFIG_ZRAM_WRITEBACK=y \
    CONFIG_DEFAULT_DEADLINE=y \
    CONFIG_TCP_CONG_BBR=y \
    CONFIG_DEFAULT_BBR=y \
    CONFIG_NET_SCH_FQ=y \
    CONFIG_KSU=y; do
    check_grep "$KCFG" "^${sym}\$" "$sym"
done
check_grep "$KCFG" "^# CONFIG_SCHEDSTATS is not set\$" "CONFIG_SCHEDSTATS disabled"

echo "=== 2. init.qcom.power.rc ==="
POWER_RC="$OUT/vendor/etc/init/hw/init.qcom.power.rc"
check_grep   "$POWER_RC" "write /proc/sys/vm/swappiness 60" "swappiness 60"
check_grep   "$POWER_RC" "write /proc/sys/vm/watermark_scale_factor 50" "watermark_scale_factor 50"
check_absent "$POWER_RC" "zram0/disksize 1073741824" "no stale 1 GB zram0/disksize write"

echo "=== 3. build.prop checks ==="
SYS_PROP="$OUT/system/build.prop"
VEN_PROP="$OUT/vendor/build.prop"
PRD_PROP="$OUT/system/product/etc/build.prop"

check_grep   "$SYS_PROP" "^ro\.build\.version\.security_patch=2026-12-01\$" "security patch 2026-12-01"
check_grep   "$SYS_PROP" "^debug\.sf\.use_phase_offsets_as_durations=1\$" "SF durations mode enabled"
check_grep   "$SYS_PROP" "^debug\.sf\.late\.sf\.duration=7500000\$" "SF late.sf.duration=7500000"
check_grep   "$SYS_PROP" "^debug\.sf\.late\.app\.duration=11500000\$" "SF late.app.duration=11500000"
check_absent "$PRD_PROP" "^ro\.lmk\.direct_reclaim_threshold_ms=" "no unsupported direct_reclaim_threshold_ms"
check_grep   "$PRD_PROP" "^ro\.lmk\.use_minfree_levels=false\$" "LMKD PSI mode enabled"

for pf in "$SYS_PROP" "$VEN_PROP" "$PRD_PROP"; do
    check_absent "$pf" "phase_offset_ns" "no legacy phase_offset_ns in $(basename "$(dirname "$pf")")/$(basename "$pf")"
    check_absent "$pf" "iocgrp" "no ro.vendor.iocgrp in $(basename "$(dirname "$pf")")/$(basename "$pf")"
done

echo "=== 4. ARMv8.2-A LSE & Zero-Dotprod ISA Safety Check ==="
OBJDUMP="$(find "$ROM_ROOT/prebuilts/clang/host/linux-x86" -maxdepth 3 -name llvm-objdump -type f | sort | tail -n 1 || true)"
if [ -z "$OBJDUMP" ]; then
    bad "llvm-objdump not found under prebuilts/clang/host/linux-x86"
else
    LIBC_PATH=""
    for cand in \
        "$OUT/apex/com.android.runtime/lib64/bionic/libc.so" \
        "$OUT/system/apex/com.android.runtime/lib64/bionic/libc.so" \
        "$OUT/obj/PACKAGING/check_vintf_all_intermediates/apex/com.android.runtime/lib64/bionic/libc.so" \
        "$OUT/obj/SHARED_LIBRARIES/libc.com.android.runtime_intermediates/libc.so" \
        "$OUT/system/lib64/libc.so"; do
        if [ -f "$cand" ]; then
            LIBC_PATH="$cand"
            break
        fi
    done

    check_isa() {
        local bin="$1"
        local label="$2"
        if [ -z "$bin" ] || [ ! -f "$bin" ]; then
            echo "  [SKIP] $label not found"
            return
        fi
        local disasm lse dotprod
        disasm="$(mktemp)"
        "$OBJDUMP" -d "$bin" > "$disasm"
        lse="$(grep -cE $'\t(ldadd|cas|swp)' "$disasm" || true)"
        dotprod="$(grep -cE $'\t(udot|sdot)' "$disasm" || true)"
        rm -f "$disasm"
        echo "  [INFO] $label: LSE=${lse}, dotprod=${dotprod}"
        if [ "$lse" -gt 0 ]; then ok "$label has LSE atomics ($lse)"; else bad "$label has 0 LSE atomics"; fi
        if [ "$dotprod" -eq 0 ]; then ok "$label has 0 dotprod instructions (Kryo 385 safe)"; else bad "$label has $dotprod dotprod instructions (SIGILL risk!)"; fi
    }

    check_isa "$LIBC_PATH" "libc.so"
    check_isa "$OUT/system/lib64/libhwui.so" "libhwui.so"
    check_isa "$OUT/system/bin/surfaceflinger" "surfaceflinger"
fi

echo "=== 5. OTA Metadata & SHA-256 Checksums ==="
LATEST_ZIP="$(ls -1t "$OUT"/crDroidAndroid-15.0-*-dipper-v11.17.zip 2>/dev/null | head -n 1 || true)"
if [ -n "$LATEST_ZIP" ] && [ -f "$LATEST_ZIP" ]; then
    unzip -p "$LATEST_ZIP" META-INF/com/android/metadata
    echo "--- SHA-256 ---"
    sha256sum "$LATEST_ZIP" "$OUT/boot.img" "$OUT/recovery.img" "$OUT/vbmeta.img"
else
    bad "No OTA ZIP found in $OUT"
fi

echo ""
echo "================ RESULT: $PASS passed, $FAIL failed ================"
[ "$FAIL" -eq 0 ]
