# crDroid 11.17 (`dipper`) — Security Rebuild (ASB `2026-12-01`) & Measured Performance Optimization Guide

Reproducible build guide, patch series, helper scripts, and live hardware verification notes for rebuilding **crDroid 11.17** (Android 15, SDK 35) on **Xiaomi Mi 8 (`dipper`, Snapdragon 845 / Kryo 385, 6 GB RAM)** with:

- **Security patch upgraded from EOL `2026-08-01` → `2026-12-01`** by merging 57 LineageOS `lineage-22.2` repositories (including 18 newly-forked Sep–Dec 2026 ASB repositories).
- **KernelSU Next** (`CONFIG_KSU=y`) preserved on Linux `4.9.337` with SELinux `Enforcing` and VINTF `COMPATIBLE`.
- **5 measured, iterative performance optimization passes** addressing real live-profiled bottlenecks — including fixing a hidden 2018 Qualcomm kernel bug in `kernel/sysctl.c` that had hard-locked `vm.watermark_scale_factor` to `0` (`-EINVAL`), cutting direct memory reclaim stalls by **~8–10×** and LMKD kills to **0**, plus enabling **ARMv8.2-A LSE atomics** in both kernel and 64-bit userspace (`kryo385` without `dotprod`).

> **Disclaimer:** This repository contains documentation, local manifests, build/verification scripts, and source patches (`git format-patch`) only — no proprietary vendor blobs or prebuilt ROM binaries are stored in Git. Flashing custom ROMs carries inherent risk; always back up your data.

---

## Measured Highlights (Live Xiaomi Mi 8 Hardware)

| Area | Pre-Optimization Baseline | Final Verified State (Pass 4 / Pass 5) |
|---|---|---|
| Security Patch Level | `2026-08-01` (EOL) | **`2026-12-01`** (57 LineageOS 22.2 repos merged) |
| Normal Zone Watermark Gap (`high - low`) | 418 pages (~1.63 MiB, locked at `0` by `sysctl.c`) | **5,044 pages (~19.7 MiB)** (`watermark_scale_factor=50`) |
| Active Direct Reclaim (`allocstall` / `pgscan_direct`) | `+252/+241` / `+46,636` (Pass 3 active) | **`+33/+30` / `+4,428`** (~8–10× reduction under heavier 6-app load) |
| LMKD Background Kill Storms | 13 boot + ongoing `low watermark` kills (Pass 3) | **0 kills** across boot, active window, and post-window |
| `/dev/blkio` `libprocessgroup` Errors | 44 warnings per boot | **0 errors** (native Android `/dev/blkio` mount via `CONFIG_BLK_CGROUP=y`) |
| SurfaceFlinger Late Work Budget | `10.5 / 16.6 ms` (27.1 ms) | **`7.5 / 11.5 ms` (19.0 ms)**; Pass 4 `+19.1 HWC`, Pass 5.1-A **`+5.6 HWC / +0.8 GPU`** per 150 s |
| Kernel & 64-bit Userspace ISA | `armv8-a` / `generic` (LL/SC atomics) | **ARMv8.2-A LSE + `kryo385`** (`10,229` LSE in `libhwui.so`, `6,110` in `surfaceflinger`, `216` in `libc.so`, `0` compiler-emitted dotprod) |
| Live UI Frame Jank (Pass 5.1-A, `1.84 GHz` cap) | SystemUI `3.06–5.79%`, Launcher `2.50–5.95%` | **Instagram `2.57%`** (p95 20 / p99 34 ms), **Launcher `0.00%`** (p99 6 ms), **SystemUI `3.49%`** (p95 10 / p99 26 ms) |
| ZRAM / UFS / TCP Stack | LZO fallback, CFQ on UFS, CUBIC | **LZ4 + 3 GB ZRAM + 512M writeback**, **deadline** (1–2 ms latency), **TCP BBR + FQ** |
| Stability & Security | — | SELinux **Enforcing**, VINTF **COMPATIBLE**, **0** crashes / **0** `SIGILL`, Camera & video verified |

See [docs/BENCHMARKS.md](docs/BENCHMARKS.md) for the full audit data and [docs/CHANGELOG.md](docs/CHANGELOG.md) for every pass's artifacts and SHA-256 hashes.

---

## Repository Layout

```text
.
├── manifests/
│   └── dipper.xml                          # Local manifest for crDroid 11 (15.0) dipper
├── patches/
│   ├── build-soong/                        # 1 Apache-2.0 Soong fix (Pass 5.1 Clang 19 dotprod bug)
│   ├── kernel-xiaomi-sdm845/               # 4 GPL-2.0 kernel patches (Passes 1–4)
│   └── device-xiaomi-sdm845-common/        # 6 Apache-2.0 device tree patches (Passes 1–5)
├── scripts/
│   ├── merge-asb-2026-12.sh                # Fetches & merges the 57 LineageOS 22.2 ASB repos
│   ├── apply-patches.sh                    # Applies all kernel & device patches via git am
│   ├── build.sh                            # Clean-env, RAM-safe build wrapper (m -j6 bacon)
│   └── verify-build.sh                     # Post-build config, prop, VINTF & ISA safety verifier
└── docs/
    ├── ASB-2026-12.md                      # All 57 merged repos, skipped repos, and conflict resolutions
    ├── BENCHMARKS.md                       # Pre-Pass 3 → Pass 3 → Pass 4 live profiling results
    ├── CHANGELOG.md                        # Pass-by-pass build history & SHA-256 checksums
    └── VERIFICATION.md                     # Read-only on-device ADB verification checklist
```

---

## Step-by-Step Build & Optimization Walkthrough

### Step 0 — Host Prerequisites (Fedora / Linux, 24 GB RAM Class Machine)

Verified on **Fedora 45** (Intel i5-1335U, 23 GiB RAM + 11.6 GiB zram + 32 GiB swapfile, Btrfs `zstd:1`, ~250 GB free disk + 40 GB ccache):

1. **Install required host compatibility packages** (Fedora specifically needs `libxcrypt-compat` for `libcrypt.so.1`, used by LineageOS's prebuilt `perl` during kernel WireGuard assembly, plus `perl-XML-Parser`):
   ```bash
   sudo dnf install -y git git-lfs ccache bc bison flex gperf patch zip unzip \
       libxcrypt-compat perl-XML-Parser android-tools python3
   ```
2. **Ensure enough swap for Android 15 `soong_build`:**
   On 24 GB RAM hosts, changing `BoardConfigCommon.mk` triggers full Soong graph regeneration (~14–16 GiB RSS spike). With zram alone, the kernel OOM killer can kill `soong_build`. Enable a 32 GiB disk swapfile at lower priority than zram:
   ```bash
   sudo swapon -p 10 /path/to/swapfile
   ```
3. **Configure ccache (40 GB recommended):**
   ```bash
   ccache -M 40G
   ```

---

### Step 1 — Sync crDroid 11 (`15.0`) + `dipper` Local Manifest

```bash
mkdir -p ~/Android/crdroid-11-dipper && cd ~/Android/crdroid-11-dipper
repo init -u https://github.com/crDroidAndroid/android.git -b 15.0 --git-lfs
mkdir -p .repo/local_manifests
cp /path/to/this-repo/manifests/dipper.xml .repo/local_manifests/dipper.xml
repo sync -c --no-clone-bundle --no-tags -j$(nproc)
```

**Important Git LFS check (`chromium-webview`):**
If `external/chromium-webview/prebuilt/arm64/webview.apk` is only a ~130-byte LFS pointer stub, the build will fail around 84% in `aapt2`. Pull it explicitly:
```bash
git -C external/chromium-webview/prebuilt/arm64 lfs pull
ls -lh external/chromium-webview/prebuilt/arm64/webview.apk   # should be ~250 MB
```

---

### Step 2 — Merge LineageOS 22.2 Security Updates (`2026-08-01` → `2026-12-01`)

crDroid 11 (`15.0`) ended official security updates at `2026-08-01`, while `LineageOS/lineage-22.2` continued backporting monthly Android 15 security bulletins through `2026-12-01`.

1. **Critical gotcha:** LineageOS `lineage-22.2` newly forked **18 repositories** from AOSP between Sep–Dec 2026 (`external/{aac,conscrypt,freetype,libhevc,libopenapv,tremolo}`, `hardware/nxp/nfc`, `packages/apps/TV`, `packages/modules/NeuralNetworks`, `packages/services/BuiltInPrintService`, `system/{apex,ca-certificates,gsid,incremental_delivery,keymint,libfmq,libufdt}`, `trusty/user/base`). Because `repo` reads `.repo/manifests/default.xml` rather than `android/default.xml`, simply merging `android` does **not** pull those 18 repos — they must be fetched and fast-forwarded explicitly on your working branch (`crdroid-11.17-sec`).
2. Run the merge helper (creates branch `crdroid-11.17-sec` across the 57 target repos and merges `LineageOS/lineage-22.2`):
   ```bash
   /path/to/this-repo/scripts/merge-asb-2026-12.sh ~/Android/crdroid-11-dipper
   ```
3. Resolve the 12 expected crDroid-vs-LineageOS merge conflicts (mostly branding translations + 6 small code merges) following the exact table in [docs/ASB-2026-12.md](docs/ASB-2026-12.md).
4. **Never run `repo sync` after this point**, or `repo` will detach HEAD and revert the 18 manually fast-forwarded ASB repos back to AOSP.
5. Verify `build/release/flag_values/bp1a/RELEASE_PLATFORM_SECURITY_PATCH.textproto` reports `2026-12-01`. (`VENDOR_SECURITY_PATCH := 2020-12-01` stays unchanged for legacy MIUI vendor blobs.)

---

### Step 3 — Apply Performance Optimization Passes 1 → 5

Apply the exact 11 commits (4 kernel + 6 `sdm845-common` + 1 `build/soong`) exported from our verified `crdroid-11.17-sec` branches:

```bash
/path/to/this-repo/scripts/apply-patches.sh ~/Android/crdroid-11-dipper
```

What each pass does (and why each tuning decision was made from live profiling):

#### Pass 1 — ZRAM LZ4 + Writeback, Deadline I/O, TCP BBR, PSI LMKD, USAP
- **Kernel (`patches/kernel-xiaomi-sdm845/0001-*.patch`):**
  - `CONFIG_CRYPTO_LZ4=y` & `CONFIG_ZRAM_WRITEBACK=y` (fixes silent fallback from `lz4` to `lzo` and enables `fstab.qcom`'s 512 MB backing store).
  - `CONFIG_DEFAULT_DEADLINE=y` (replaces CFQ default on UFS).
  - `CONFIG_TCP_CONG_BBR=y`, `CONFIG_DEFAULT_BBR=y`, `CONFIG_NET_SCH_FQ=y`.
- **Device (`patches/device-xiaomi-sdm845-common/0001-*.patch`):**
  - Switches LMKD from legacy minfree to kernel PSI (`ro.lmk.use_minfree_levels=false`, `psi_partial_stall_ms=70`, `psi_complete_stall_ms=700`, `swap_free_low_percentage=10`, `log_stats=true`).
  - Enables Zygote USAP pool (`dalvik.vm.usap_pool_enabled=true`).

#### Pass 2 — Kernel ARM64 LSE Atomics, UFS/FQ/WALT Tuning, Triple Buffering & SF Work Durations
- **Kernel (`patches/kernel-xiaomi-sdm845/0002-*.patch`):**
  - Enables `CONFIG_ARM64_LSE_ATOMICS=y` (Kryo 385 ARMv8.2-A single-instruction hardware atomics) and disables `CONFIG_SCHEDSTATS`.
  - Includes two minimal Linux 4.9 + Clang `LLVM_IAS` fixes: `.arch_extension lse` in `arch/arm64/include/asm/lse.h` and instruction-length alignment (`prfm pstl1strm, %2`) in `arch/arm64/include/asm/spinlock.h`.
- **Device (`patches/device-xiaomi-sdm845-common/0002-*.patch` & `0003-*.patch`):**
  - `init.qcom.rc`: sets `deadline`, `iostats 0`, and `read_ahead_kb 128` on UFS `sda`/`sde`/`sdf` (replacing dead `dm-0`/`dm-1` paths).
  - `init.qcom.power.rc`: sets `net.core.default_qdisc = fq` (required for Linux 4.9 BBR pacing) and tunes WALT (`sched_upmigrate=85/75`, `sched_group_upmigrate=90/80`).
  - `system.prop`: enables triple buffering (`ro.surface_flinger.max_frame_buffer_acquired_buffers=3`) and migrates SurfaceFlinger from legacy `phase_offset_ns` properties to Android 15 `debug.sf.use_phase_offsets_as_durations=1`.

#### Pass 3 — `blkio` Cgroup Support, VM Watermarks & Swappiness
- **Kernel (`patches/kernel-xiaomi-sdm845/0003-*.patch`):**
  - Enables `CONFIG_BLK_CGROUP=y` and `CONFIG_CFQ_GROUP_IOSCHED=y` so Android 15's native `init.rc` mounts `/dev/blkio` cleanly (eliminates all 44 `failed to open /dev/blkio/background/cgroup.procs` warnings without setting `ro.vendor.iocgrp.config=1`).
- **Device (`patches/device-xiaomi-sdm845-common/0004-*.patch`):**
  - `init.qcom.power.rc`: sets `vm/swappiness 60` (from `100`), `vm/watermark_scale_factor 50` (from `1`), and removes the stale `write /sys/block/zram0/disksize 1073741824` that conflicted with `fstab.qcom`'s 3 GB ZRAM.

#### Pass 4 — Unlocking Qualcomm's Hard-Locked `watermark_scale_factor` Sysctl & Empirical SF Tuning
Live verification after Pass 3 caught three critical things that would have gone unnoticed without measuring:
1. **Hidden Qualcomm 4.9 kernel bug (`patches/kernel-xiaomi-sdm845/0004-*.patch`):** Qualcomm commit `124627553b2e` set `.extra1 = &zero, .extra2 = &zero` on `watermark_scale_factor` in `kernel/sysctl.c`, silently rejecting **every** non-zero write with `-EINVAL` and leaving `kswapd` with a 418-page (~1.63 MiB) hysteresis band. Changing `.extra2 = &one_thousand` immediately unlocked `watermark_scale_factor=50` (Normal gap `418 → 5,044` pages / 19.7 MiB), slashing direct reclaim stalls **~8–10×** and dropping LMKD kills to **0**.
2. **Unsupported LMKD knob (`patches/device-xiaomi-sdm845-common/0005-*.patch`):** Removed `ro.lmk.direct_reclaim_threshold_ms=200` (requires Linux 5.10+ `libmemevents` BPF).
3. **SurfaceFlinger late durations (`patches/device-xiaomi-sdm845-common/0005-*.patch`):** Pass 3's `6.5 / 10.0 ms` (16.5 ms) regressed HWC/GPU misses on SDM845 HWC 2.3; relaxing to **`7.5 / 11.5 ms` (19.0 ms)** beat even the pre-Pass 3 HWC miss rate (`+19.1` vs `+23` per 150 s).

#### Pass 5 & 5.1 — 64-bit Userspace ARMv8.2-A / Kryo 385 ISA + Clang 19 Dotprod Bug Fix
- **Device (`patches/device-xiaomi-sdm845-common/0006-*.patch`):**
  - `BoardConfigCommon.mk`: upgrades 64-bit `TARGET_ARCH_VARIANT := armv8-2a` and `TARGET_CPU_VARIANT := kryo385`.
  - Keeps 32-bit `TARGET_2ND_ARCH_VARIANT := armv8-a` / `generic` (halves compile time and leaves Xiaomi's closed-source 32-bit camera HAL untouched) and keeps `MALLOC_SVELTE := true` + `MALLOC_SVELTE_FOR_LIBC32 := true` (on Android 15, `MALLOC_SVELTE := true` selects faster `jemalloc5` with 2 arenas + `tcache` over hardened Scudo).
- **Critical Soong Fix (`patches/build-soong/0001-*.patch`):**
  - **Clang 19.0.1 driver bug discovered on Pass 5:** combining `-march=armv8.2-a` with Soong's default `kryo385` flag `-mcpu=cortex-a75+nodotprod` causes Clang 19 to silently **ignore `+nodotprod` and re-enable `__ARM_FEATURE_DOTPROD=1`**, emitting unconditional `udot` instructions in `libjpeg.so` (crashing `system_server` with `SIGILL`), `libnfc_nci_jni.so`, `libwfds.so`, `libinput.so`, and TFLite/XNNPACK libs.
  - Replacing `-mcpu=cortex-a75+nodotprod` with **`-march=armv8.2-a+crypto+crc+fp16+nodotprod` + `-mtune=cortex-a75`** gives full LSE + CRC32 + Crypto + FP16 + Cortex-A75 scheduling with **0 `__ARM_FEATURE_DOTPROD`**. Verified across **all 1,807 ELF64 binaries** (`scripts/verify-build.sh`).

---

### Step 4 — Build & Verify

1. **Run the build** (uses clean environment, `GOMEMLIMIT=9GiB`, `GOGC=40`, `NINJA_HIGHMEM_NUM_JOBS=1`, `m -j6 bacon`, and `renice`/`ionice`):
   ```bash
   /path/to/this-repo/scripts/build.sh ~/Android/crdroid-11-dipper
   ```
   *(First clean build: ~3–4 h; subsequent incremental kernel/prop builds: ~6–10 min; Pass 5 64-bit ISA rebuild: ~3 h 19 m at `-j6`.)*

2. **Run post-build validation** (checks kernel `.config`, `build.prop`, `0` legacy `phase_offset_ns`, `llvm-objdump -d` LSE > 0 and **0 `dotprod`** instructions, OTA metadata, and SHA-256 checksums):
   ```bash
   /path/to/this-repo/scripts/verify-build.sh ~/Android/crdroid-11-dipper
   ```

---

### Step 5 — Flash & Post-Flash Tweaks

- **First time moving from official crDroid (release keys) → your own build (test keys or personal release keys):** requires a **clean flash** (format `/data`).
  > **Security note:** If you plan to distribute builds publicly, generate your own signing keys instead of using AOSP `testkey`.
- **Subsequent rebuilds signed with the same key:** **dirty-flashable** directly over your existing install (no data wipe needed).
- **Recommended zero-rebuild runtime tweaks (ADB):**
  ```bash
  # Disable heavy GPU window blurs (noticeably lowers SystemUI frame times on Adreno 630)
  adb shell settings put global disable_window_blurs 1

  # Run background dexopt compilation after restoring apps
  adb shell cmd package bg-dexopt-job
  ```
- Run the read-only verification checklist in [docs/VERIFICATION.md](docs/VERIFICATION.md) to verify watermarks, reclaim, SurfaceFlinger, `blkio`, PowerHAL, and `0 SIGILL` on device.

---

## Pitfalls & Things NOT to Do on `dipper` (SDM845 / Linux 4.9)

- **Do NOT use `armv8-2a-dotprod`, `cortex-a75`, or unpatched Soong `kryo385` (`-mcpu=cortex-a75+nodotprod`):** Kryo 385 lacks `asimddp` (`dotprod`), and Clang 19.0.1 silently re-enables `__ARM_FEATURE_DOTPROD=1` when `-march=armv8.2-a` is combined with `-mcpu=cortex-a75+nodotprod`. Always apply `patches/build-soong/0001-*.patch` (`-march=armv8.2-a+crypto+crc+fp16+nodotprod -mtune=cortex-a75`) and run the full ELF64 scan in `scripts/verify-build.sh`.
- **Do NOT mix `phase_offset_ns` props with `debug.sf.use_phase_offsets_as_durations=1`:** triggers `LOG_ALWAYS_FATAL_IF` in `VsyncConfiguration.cpp` and bootloops SurfaceFlinger.
- **Do NOT disable `CONFIG_SCHED_DEBUG`:** Android VINTF Framework Compatibility Matrix (FCM levels 5 & 6) rejects kernels without `CONFIG_SCHED_DEBUG=y`.
- **Do NOT set `ro.vendor.iocgrp.config=1`:** Android 15's native `init.rc` already mounts `/dev/blkio` once `CONFIG_BLK_CGROUP=y` is enabled; setting QCOM's legacy prop causes a conflicting double-mount (`/dev/blkio/bg`).
- **Do NOT remove `MALLOC_SVELTE_FOR_LIBC32 := true`:** required for stability of Xiaomi's closed-source 32-bit camera HAL (`camera.qcom.so`).
- **Do NOT enable `CONFIG_LTO_CLANG` with `LLVM=1`:** this Linux 4.9 Makefile uses legacy `LLVMgold.so` flags.
- **Do NOT force `skiavk` (Vulkan UI)** on Adreno 630 `V@0502`: causes graphical artifacts/instability while GPU isn't the bottleneck.
- **Do NOT commit or revert `kernel/xiaomi/sdm845/fs/internal.h`:** KernelSU Next's Makefile auto-injects a 1-line `path_umount` declaration during builds.

---

## License

- Documentation, scripts, manifests, and device-tree patches: **Apache License 2.0** (see [LICENSE](LICENSE)).
- Kernel patches under `patches/kernel-xiaomi-sdm845/`: **GNU GPL v2.0** (matching the Linux kernel).
