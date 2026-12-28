# crDroid 11.17 Unofficial — Xiaomi Mi 8 (`dipper`)

Unofficial **crDroid 11.17** (Android 15, SDK 35) release for **Xiaomi Mi 8 (`dipper`, Snapdragon 845 / Kryo 385, 6 GB RAM)** with Android Security Bulletin **`2026-12-01`**, **KernelSU Next**, and five measured SDM845 performance optimization passes.

## Release Info

| Field | Value |
|---|---|
| Device | Xiaomi Mi 8 (`dipper`) — SDM845 / Kryo 385 / Adreno 630 |
| Android Version | 15 (SDK 35) |
| ROM Version | crDroid 11.17 Unofficial (`lineage_dipper-bp1a-userdebug`) |
| Security Patch | **`2026-12-01`** (upgraded from EOL `2026-08-01`; vendor blobs `2020-12-01`) |
| Latest Build | `crDroidAndroid-15.0-20261228-dipper-v11.17.zip` (Pass 5.1, `post-timestamp=1798435379`) |
| Kernel | Linux `4.9.337-perf` + **KernelSU Next** (`CONFIG_KSU=y`) |
| SELinux / VINTF | `Enforcing` / `COMPATIBLE` |
| Signing | AOSP test keys *(dirty-flashable across passes in this series; clean flash from official release keys)* |

> **Note:** This repository hosts release notes, checksums, patches (`git format-patch`), local manifests, and build/verification scripts — no proprietary vendor blobs or prebuilt ROM binaries are committed to Git. Flashing custom ROMs carries inherent risk; always back up your data.

---

## Release Highlights (What's Included)

### Security (`2026-12-01`)
- Merged **57 LineageOS `lineage-22.2` repositories** onto crDroid 11.17 (`15.0`), including **18 newly-forked Sep–Dec 2026 ASB repositories** (`external/{aac,conscrypt,freetype,libhevc,libopenapv,tremolo}`, `hardware/nxp/nfc`, `packages/apps/TV`, `packages/modules/NeuralNetworks`, `packages/services/BuiltInPrintService`, `system/{apex,ca-certificates,gsid,incremental_delivery,keymint,libfmq,libufdt}`, `trusty/user/base`).
- Root CA store and Conscrypt updated to `NSS_3_124_RTM` (removing deprecated Entrust, emSign, Chunghwa, and NetLock roots).
- Full merge list & conflict resolutions: [docs/ASB-2026-12.md](docs/ASB-2026-12.md).

### Memory & Stutter Fixes
- **Unlocked Qualcomm's hard-locked `vm.watermark_scale_factor` sysctl** (`kernel/sysctl.c` commit `124627553b2e` had set `.extra2 = &zero`, rejecting non-zero writes with `-EINVAL`), raising Normal zone `high - low` from `418` → **`5,044` pages (~19.7 MiB)** and DMA from `179` → **`2,163` pages (~8.45 MiB)**.
- Tuned `vm.swappiness=60` (from `100`), removed the conflicting 1 GB `zram0/disksize` init write (keeping `fstab.qcom`'s **3 GB ZRAM + 512 MB writeback** with **LZ4** compression).
- Enabled **PSI-based LMKD** (`psi_partial_stall_ms=70`, `psi_complete_stall_ms=700`, `swap_free_low_percentage=10`) and removed unsupported `ro.lmk.direct_reclaim_threshold_ms` (requires Linux 5.10+ `libmemevents`).
- Enabled kernel `CONFIG_BLK_CGROUP=y` + `CONFIG_CFQ_GROUP_IOSCHED=y` so Android 15 mounts `/dev/blkio` natively (`44 → 0` `libprocessgroup` warnings).

### Rendering & CPU ISA (`armv8-2a` + `kryo385`)
- **64-bit userspace** compiled for `TARGET_ARCH_VARIANT := armv8-2a` and `TARGET_CPU_VARIANT := kryo385` with a **Clang 19.0.1 Soong fix** (`-march=armv8.2-a+crypto+crc+fp16+nodotprod -mtune=cortex-a75` in `build/soong/cc/config/arm64_device.go`). Unpatched Soong's `-march=armv8.2-a -mcpu=cortex-a75+nodotprod` triggers a Clang 19 driver bug that silently re-enables `DOTPROD` and crashes `system_server` with `SIGILL` on Kryo 385.
- Verified across **all 1,807 ELF64 binaries** (`0` compiler-emitted `udot`/`sdot`; `10,229` LSE in `libhwui.so`, `6,110` in `surfaceflinger`, `216` in `libc.so`).
- **Kernel ARM64 LSE atomics** (`CONFIG_ARM64_LSE_ATOMICS=y` with Clang `LLVM_IAS` fixes) and `# CONFIG_SCHEDSTATS is not set`.
- **SurfaceFlinger** migrated from legacy `phase_offset_ns` to Android 15 work durations (`debug.sf.use_phase_offsets_as_durations=1`), tuned to **`7.5 / 11.5 ms` (19.0 ms)** with triple buffering (`max_frame_buffer_acquired_buffers=3`).
- Kept 32-bit userspace (`armv8-a`/`generic`) and `MALLOC_SVELTE* := true` intact (on Android 15, `MALLOC_SVELTE := true` selects faster `jemalloc5` 2-arena+`tcache` over Scudo and preserves Xiaomi's 32-bit camera HAL).

### Storage, Network, Scheduler & Media
- **UFS:** `deadline` default across `sda`/`sde`/`sdf` (`iostats=0`, `read_ahead_kb=128`; **1–2 ms** settled latency).
- **Network:** TCP **BBR** default + `net.core.default_qdisc = fq` pacing.
- **Scheduler & Runtime:** WALT `sched_upmigrate=85/75`, `sched_group_upmigrate=90/80`; Zygote **USAP pool** enabled.
- **Camera & Video:** Xiaomi 32-bit camera HAL (`camera.qcom.so`, 6 devices) and hardware H.264 encoder (`OMX.qcom.video.encoder.avc`, verified 1080p FHD & 4K UHD) working cleanly.

---

## Live Verified Benchmarks (`dipper`)

| Metric | Pre-Optimization Baseline | Latest Release (Pass 4 / Pass 5.1) |
|---|---|---|
| Normal zone watermark gap (`high - low`) | 418 pages (~1.63 MiB) | **5,044 pages (~19.7 MiB)** |
| Active direct reclaim (`allocstall` / `pgscan_direct`) | `+252/+241` / `+46,636` (Pass 3) | **`+33/+30` / `+4,428`** (Pass 4); **`0/0`** (Pass 5.1-A) |
| LMKD background kills | 13 boot + ongoing (Pass 3) | **0** (Pass 4 & Pass 5.1-A) |
| `/dev/blkio` `libprocessgroup` warnings | 44 | **0** |
| SF HWC / GPU misses per 150 s | +23 HWC (`10.5/16.6 ms`) | **+5.6 HWC / +0.8 GPU** (Pass 5.1-A, `1.84 GHz` cap) |
| UI frame jank (Pass 5.1-A, `1.84 GHz` cap) | SystemUI `3.06–5.79%`, Launcher `2.50–5.95%` | **Instagram `2.57%`**, **Launcher `0.00%`** (p99 6 ms), **SystemUI `3.49%`** |
| Camera (`org.lineageos.aperture`) | — | **778 frames, `4.24%` jank**, video 1080p/4K OK |
| SELinux / Crashes / `SIGILL` | — | **`Enforcing` / `0` / `0`** |

Full comparison (including the heavier multi-app AC-charging-throttled Pass 5.1-B window): [docs/BENCHMARKS.md](docs/BENCHMARKS.md).

---

## Downloads

- **Latest Release (`v11.17-20261228` / Pass 5.1):** [Download from GitHub Releases](https://github.com/hon2838/crdroid-11-dipper-sec-opt/releases/latest) (`crDroidAndroid-15.0-20261228-dipper-v11.17.zip`, `boot.img`, `recovery.img`, `vbmeta.img`, `SHA256SUMS.txt`).

## Flashing & Checksums (`20261228` / Pass 5.1)

- **Coming from official crDroid / another ROM (different signing key):** **clean flash** (format `/data`).
- **Upgrading from an earlier pass in this series (same AOSP test keys):** **dirty flash** directly (no data wipe).
- **Sideload via recovery (Apply Update → Apply from ADB):**
  ```bash
  adb sideload crDroidAndroid-15.0-20261228-dipper-v11.17.zip
  ```

### SHA-256 Checksums

| File | Size | SHA-256 |
|---|---|---|
| `crDroidAndroid-15.0-20261228-dipper-v11.17.zip` | 1.4 GB | `136bccbab0b0e38d911ea987f2710c7d345c85d2560a3582049d32d0fd424c98` |
| `boot.img` | 64 MB | `1a8e5dbe875f1e1364a4b64f5c2876d52c0489b0ebd3e19373f5ffb7a76119ad` |
| `recovery.img` | 64 MB | `d44344cbe7642b60105fb6bedea017c561c315ef04d0a35a8be9dfe5d603f198` |
| `vbmeta.img` | 4 KB | `e5c8fafd5c2b9556519b782d6439473eaea1907da320b2a803b2db430d7ebd6b` |

### Optional Post-Flash Tweaks (ADB)

```bash
# Disable GPU window blurs on Adreno 630 (lowers SystemUI frame times)
adb shell settings put global disable_window_blurs 1

# Run background dexopt compilation after restoring apps
adb shell cmd package bg-dexopt-job
```

---

## Documentation, Patches & Build From Source

| Path | Contents |
|---|---|
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | Pass 0 → Pass 5.1 history and SHA-256 checksums for every build |
| [docs/ASB-2026-12.md](docs/ASB-2026-12.md) | All 57 merged LineageOS 22.2 repos, skipped forks, and 12 conflict resolutions |
| [docs/BENCHMARKS.md](docs/BENCHMARKS.md) | Pre-Pass 3 → Pass 3 → Pass 4 → Pass 5.1 live profiling & 1,807-binary ISA audit |
| [docs/VERIFICATION.md](docs/VERIFICATION.md) | Read-only post-flash ADB verification commands |
| [manifests/dipper.xml](manifests/dipper.xml) | Local manifest for crDroid 11 (`15.0`) `dipper` |
| `patches/` | 4 kernel (`kernel-xiaomi-sdm845/`), 6 device (`device-xiaomi-sdm845-common/`), 1 Soong (`build-soong/`) patches |
| `scripts/` | `merge-asb-2026-12.sh`, `apply-patches.sh`, `build.sh`, `verify-build.sh` |

<details>
<summary><strong>Reproduce Build From Source</strong></summary>

Host prerequisites (Fedora): `libxcrypt-compat`, `perl-XML-Parser`, `git`, `git-lfs`, `ccache` (40 GB), `bc`, `bison`, `flex`, `gperf`, `patch`, `zip`, `unzip`, `android-tools`, `python3`. On 24 GB RAM hosts, enable a 32 GiB disk swapfile (`sudo swapon -p 10 /path/to/swapfile`) to avoid `soong_build` OOM.

```bash
mkdir -p ~/Android/crdroid-11-dipper && cd ~/Android/crdroid-11-dipper
repo init -u https://github.com/crDroidAndroid/android.git -b 15.0 --git-lfs
mkdir -p .repo/local_manifests && cp /path/to/this-repo/manifests/dipper.xml .repo/local_manifests/dipper.xml
repo sync -c --no-clone-bundle --no-tags -j$(nproc)
git -C external/chromium-webview/prebuilt/arm64 lfs pull

# Merge LineageOS 22.2 ASB updates (resolve 12 conflicts per docs/ASB-2026-12.md; do NOT run `repo sync` afterward)
/path/to/this-repo/scripts/merge-asb-2026-12.sh ~/Android/crdroid-11-dipper

# Apply Pass 1–5.1 patches, build, and verify (incl. full 1,807-binary ELF64 dotprod scan)
/path/to/this-repo/scripts/apply-patches.sh ~/Android/crdroid-11-dipper
/path/to/this-repo/scripts/build.sh ~/Android/crdroid-11-dipper
/path/to/this-repo/scripts/verify-build.sh ~/Android/crdroid-11-dipper
```

**Key platform caveats (`dipper` / Linux 4.9):** keep `CONFIG_SCHED_DEBUG=y` (VINTF FCM 5/6), keep `ro.vendor.iocgrp.config` unset (avoids `/dev/blkio/bg` double-mount), keep `MALLOC_SVELTE_FOR_LIBC32 := true` (32-bit camera HAL), never mix `phase_offset_ns` with `use_phase_offsets_as_durations=1` (fatal SF assert), never use unpatched Soong `kryo385` with Clang 19 (`SIGILL`), never enable `CONFIG_LTO_CLANG` or `skiavk` on Adreno 630 `V@0502`, and never commit/revert `kernel/xiaomi/sdm845/fs/internal.h` (auto-injected by KernelSU Next's Makefile).

</details>

---

## License

- Documentation, scripts, manifests, and device/Soong patches: **Apache License 2.0** (see [LICENSE](LICENSE)).
- Kernel patches under `patches/kernel-xiaomi-sdm845/`: **GNU GPL v2.0** (matching the Linux kernel).
