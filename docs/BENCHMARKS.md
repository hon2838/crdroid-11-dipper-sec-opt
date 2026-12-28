# Live Hardware Benchmarks & Verification Results (`dipper`)

All runtime metrics were collected read-only via `adb shell` on a live **Xiaomi Mi 8 (`dipper`, Snapdragon 845, 6 GB RAM)** running crDroid 11.17 (`2026-12-01` security patch) during real multi-app interactive usage (~150 s nominal 50×3 s sampling windows).

---

## 1. Pre-Pass 3 Baseline → Pass 3 → Pass 4 Comparison

| Metric | Pre-Pass 3 Baseline | Pass 3 | Pass 4 (Final Tuned) |
|---|---|---|---|
| **Normal zone watermark gap (`high - low`)** | 418 pages / 1.63 MiB | 418 pages / 1.63 MiB *(blocked by `sysctl.c`)* | **5,044 pages / 19.7 MiB** |
| **DMA zone watermark gap (`high - low`)** | 179 pages / 0.70 MiB | 179 pages / 0.70 MiB | **2,163 pages / 8.45 MiB** |
| **Active `allocstall_normal` / `movable`** | cumulative 1,219 / 658 | +252 / +241 | **+33 / +30** (~8× lower) |
| **Active `pgscan_direct` / `pgsteal_direct`** | cumulative 185,505 / 128,156 | +46,636 / +30,768 | **+4,428 / +3,964** (~8–10× lower) |
| **Active `pgscan_kswapd` / `pgsteal_kswapd`** | cumulative 2,924,324 / 2,326,184 | +1,063,829 / +859,370 | +2,311,308 / +1,828,106 *(heavier load)* |
| **Active `workingset_refault` / `pswpout`** | cumulative 837,280 / 308,311 | +475,240 / +66,697 | +1,321,054 / +152,995 *(heavier load)* |
| **Active `pgmajfault` / `compact_stall`** | cumulative 126,395 / 1 | +27,701 / +3 | +108,381 / **0** |
| **`MemFree` active range** | 58–120 MB | 55–518 MB | **82–323 MB** |
| **`MemAvailable` active range** | ~0.79–1.32 GB | 811–1,846 MB | 742–1,453 MB |
| **Swap used active range** | climbed to ~1.9 GB | 360–590 MB | 641–868 MB |
| **`kswapd0` top CPU** | 13–76% | 6.8% (1/10 snapshots) | 6.8–48.2% (4/10 snapshots) |
| **LMKD kills** | 0 observed in audit | 13 boot + 1 in-window + ongoing | **0** (boot + window + post) |
| **SF `late.sf` / `late.app` durations** | 10.5 / 16.6 ms (27.1 ms) | 6.5 / 10.0 ms (16.5 ms) | **7.5 / 11.5 ms (19.0 ms)** |
| **SF active HWC / GPU misses per 150 s** | +23 HWC; 3 GPU cumulative | +29 HWC; +5.7 GPU *(regressed)* | **+19.1 HWC; +3.2 GPU** |
| **SystemUI active jank** | 3.06% *(p99 48 ms cum.)* | 6.33% | 5.79% *(active p95 22 / p99 32 ms)* |
| **Launcher active jank** | 5.95% | **1.03%** | **2.50%** (+9 missed VSYNC) |
| **Facebook active jank** | — | 8.38% | **7.02%** *(active p95 25 / p99 85 ms)* |
| **Instagram active jank** | — | 6.65% | 7.26% *(p95 23 / p99 77 ms)* |
| **CPU4 `scaling_max_freq` (50–55 samples)** | `2,092,800` ×55/55 | `2,803,200` ×19, `2,323,200` ×26 | **`2,803,200` ×32, `2,323,200` ×16** |
| **Peak silver / gold / battery temps** | 42–55.5 °C / 40 °C batt | 59.1 / 61.1 / 33–36 °C | 61.7 / 65.0 / 32–35 °C |
| **PowerHAL `schedtune.boost`** | 50 touch / 10 idle | 50 ×39, 10 ×11 | 50 ×36, 10 ×14 |
| **`/dev/blkio` open errors** | 44 | **0** | **0** |
| **UFS disk latency (`diskstats`)** | 2 ms | 1–2 ms | 1–2 ms |
| **SELinux / Crash buffer** | Enforcing / 0 | Enforcing / 0 | Enforcing / **0** |

*Note on workloads:* Pass 3 active window (184 s wall) covered Facebook → Instagram. Pass 4 active window (188 s wall) was heavier and involved more switching: Facebook → Launcher → Instagram → Iriun Webcam → WhatsApp → Twitter.

---

## 2. Key Technical Findings from Profiling

1. **Qualcomm's locked `watermark_scale_factor` sysctl (`kernel/sysctl.c`):**
   - In Pass 3, `init.qcom.power.rc` correctly contained `write /proc/sys/vm/watermark_scale_factor 50`, yet `/proc/zoneinfo` remained stuck at `418` pages.
   - Root cause: Qualcomm commit `124627553b2e` set `.extra1 = &zero, .extra2 = &zero` on `watermark_scale_factor`, rejecting every non-zero write with `-EINVAL`.
   - Unlocking `.extra2 = &one_thousand` in Pass 4 immediately moved Normal zone `high - low` to `5,044` pages (19.7 MiB) and DMA to `2,163` pages (8.45 MiB), cutting direct reclaim stalls ~8–10× and dropping LMKD kills from 13+ to 0.
2. **SurfaceFlinger late work duration sweet spot:**
   - Pre-Pass 3's `10.5 / 16.6 ms` (27.1 ms) exceeded one 60 Hz VSYNC (16.67 ms), adding unnecessary pipeline latency.
   - Pass 3's `6.5 / 10.0 ms` (16.5 ms) was too aggressive for SDM845 HWC 2.3 and regressed HWC/GPU misses (`+29` / `+5.7` per 150 s).
   - Pass 4's `7.5 / 11.5 ms` (19.0 ms) beat the pre-Pass 3 HWC miss baseline (`+19.1` vs `+23` per 150 s) while halving Pass 3's GPU misses (`+3.2`).
3. **Android 15 `libmemevents` requirement:**
   - `ro.lmk.direct_reclaim_threshold_ms` is ignored on Linux 4.9 (`Kernel support for direct_reclaim_threshold_ms is not found`) and was cleanly removed in Pass 4; LMKD falls back cleanly to PSI vmstats polling.
4. **`MALLOC_SVELTE := true` on Android 15:**
   - Confirmed in `bionic/libc/Android.bp` and `external/jemalloc_new/Android.bp` that `MALLOC_SVELTE := true` replaces hardened Scudo with **`jemalloc5` (2 arenas + `tcache` enabled)** — keeping it preserves faster allocation throughput and 32-bit camera HAL stability.

---

## 3. Pass 5.1 Static ISA Safety Verification (`llvm-objdump -d`, Full 1,807-Binary Scan)

Built with `TARGET_ARCH_VARIANT := armv8-2a`, `TARGET_CPU_VARIANT := kryo385`, and the `build/soong` Clang 19 fix (`-march=armv8.2-a+crypto+crc+fp16+nodotprod -mtune=cortex-a75`):

| Binary | LSE Atomics (`ldadd` / `cas` / `swp`) | Pass 5 `udot`/`sdot` (Broken) | Pass 5.1 `udot`/`sdot` (Fixed) |
|---|---|---|---|
| `libc.so` (runtime APEX) | **216** | 0 | **0** |
| `libhwui.so` | **10,229** | 0 | **0** |
| `system/bin/surfaceflinger` | **6,110** | 0 | **0** |
| `system/lib64/libjpeg.so` | — | 4 *(bootloop)* | **0** |
| `vendor/lib64/libjpeg.so` | — | 4 | **0** |
| `com.android.mediaprovider/lib64/libjpeg.so` | — | 4 | **0** |
| `com.android.nfcservices/lib64/libnfc_nci_jni.so` | — | 2 | **0** |
| `system/lib64/libwfds.so` | — | 4 | **0** |
| `system/lib64/libinput.so` | **87** | 356 *(3 buggy)* | **353** (`0` compiler-emitted in `symbols/`) |
| TFLite/XNNPACK libs (×4) | — | 876 each *(3 buggy)* | **873** each *(runtime-dispatched)* |
| AV1/VPX codec libs (`dav1d`/`aom`/`vpx`) | — | 438 / 7,986 / 2,293 | 438 / 7,986 / 2,293 *(runtime-dispatched)* |
| `vendor/lib64/unnhal-acc-common.so` | — | 9 | 9 *(unmodified stock Xiaomi blob)* |

Zero compiler-emitted `dotprod` instructions remain across all 1,806 compiled ELF64 binaries — full compatibility with Kryo 385 (SDM845 lacks `asimddp`).

---

## 4. Pass 5.1 Live Verification & Comparison (vs Pass 4)

Verified live on Xiaomi Mi 8 (`dipper`) running `ro.build.date.utc=1798435379` (security patch `2026-12-01`, SELinux `Enforcing`):

- **Stability:** **0** crashes (`logcat -b crash -d`), **0** `SIGILL` / `Illegal instruction` / `Fatal signal 4`, **0** `libjpeg` / `camera.provider` errors, Camera (`org.lineageos.aperture`) clean (`778` frames, **4.24%** jank, p95 23 / p99 89 ms; 6 camera devices), hardware H.264 encoder (`OMX.qcom.video.encoder.avc`) verified for FHD 1080p and UHD 4K, Normal/DMA watermarks intact (`5,044` / `2,163` pages), `0` `/dev/blkio` errors, settled UFS latency **2 ms**.
- **Thermal/charging note:** Both Pass 5.1 windows ran while AC-charging at ~98% (`41–42 °C` battery), which triggered `ThermalEngine` battery mitigation capping CPU4 to **1.84–2.09 GHz** (vs Pass 4 uncharged at **2.80 GHz** in 32/50 samples).

| Metric | Pass 4 (`7.5/11.5 ms`, `armv8-a`) | Pass 5.1-A (Instagram, 188 s, `1.84 GHz` cap) | Pass 5.1-B (multi-app, 190 s, `1.84–2.09 GHz` cap) |
|---|---:|---:|---:|
| **SF HWC missed / 150 s** | +19.1 | **+5.6** | +27.6 |
| **SF GPU missed / 150 s** | +3.2 | **+0.8** | +3.2 |
| **SystemUI jank / p95 / p99** | 5.79% / 22 / 32 ms | **3.49% / 10 / 26 ms** | 7.17% / 23 / 69 ms |
| **Launcher jank / p95 / p99** | 2.50% / 16 / 23 ms (+9 missed) | **0.00% / 5 / 6 ms (+0 missed)** | 2.93% / 19 / 44 ms (+12 missed) |
| **Instagram jank / p95 / p99** | 7.26% / 23 / 77 ms\* | **2.57% / 20 / 34 ms** (+53 missed) | Background only |
| **Facebook jank / p95 / p99** | 7.02% / 25 / 85 ms (+28 missed) | Not sampled | 15.80% / 22 / 109 ms\*\* |
| **Camera jank / p95 / p99** | — | Not sampled | **4.24% / 23 / 89 ms** (778 frames) |
| **`allocstall_normal` / `movable`** | +33 / +30 | **0 / 0** | +261 / +70 |
| **`pgscan_direct` / `pgsteal_direct`** | +4,428 / +3,964 | **0 / 0** | +27,332 / +22,283 |
| **`pgscan_kswapd` / `pgsteal_kswapd`** | +2,311,308 / +1,828,106 | +63,689 / +53,945 | +1,105,657 / +857,922 |
| **`workingset_refault`** | +1,321,054 | +63,089 | **+543,431** |
| **`pswpout`** | +152,995 | +1,691 | +57,294 |
| **`MemFree` range** | 82–323 MB | 84–403 MB | 59–375 MB |
| **`SwapUsed` range** | 626–848 MB | 705–713 MB | 729–848 MB |
| **`kswapd0` peak CPU** | 48.2% | not in top-12 | **6.6%** |
| **LMKD kills in-window** | 0 | **0** | 2 *(cached/WebView)* |
| **CPU4 max frequency** | `2.80 GHz` ×32, `2.32 GHz` ×16 | `1.84 GHz` ×50 | `2.09 GHz` ×12, `1.84 GHz` ×36 |
| **Battery temp range** | 32–35 °C | 41–42 °C | 42 °C |

\* Pass 4 Instagram included process launch; Pass 5.1-A is a warm active T0→T1 delta.
\*\* Pass 5.1-B Facebook was not running at T0, so its stats include cold launch startup (not apples-to-apples with Pass 4's warm delta).

---

## 5. Optional Zero-Rebuild Runtime Observations

- Disabling window blurs (`settings put global disable_window_blurs 1`) noticeably reduces SystemUI GPU load on Adreno 630.
- Running `cmd package bg-dexopt-job` post-restore improved arm64 compilation counts (`speed`: 25→44, `speed-profile`: 73→85, `verify`: 160→131).
- Restricting heavy background apps (e.g., Photos `RUN_ANY_IN_BACKGROUND: ignore`) removes sustained background CPU contention and reduces `kswapd0` churn.
