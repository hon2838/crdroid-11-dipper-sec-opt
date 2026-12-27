# Read-Only Post-Flash Device Verification Guide (`dipper`)

Use these read-only `adb shell` commands after flashing to verify every optimization on a live Xiaomi Mi 8 (`dipper`). Set `ADB="adb -s <SERIAL>"` if multiple devices are attached, or simply `ADB=adb`.

> **SELinux note:** Do **not** run `cat` or `ls` on `/proc/sys/vm/watermark_scale_factor` or `/proc/sys/vm/swappiness` from `adb shell` — shell lacks SELinux read permission and logs noisy AVC denials. Verify effective watermarks via `/proc/zoneinfo` instead.
>
> **Known benign warnings on SDM845 / Linux 4.9:**
> - `dumpsys android.hardware.power.IPower/default` returning `FAILED_TRANSACTION` is an AIDL dump quirk (check `ps -A | grep power`, `service list | grep IPower`, and `schedtune.boost` instead).
> - `AccessPersistence: Failed to verity-protect runtime-permissions` is expected on Linux 4.9 without `CONFIG_FS_VERITY`.

---

## 1. Build Identity, SELinux, Crashes & `SIGILL` Check

```bash
ADB=adb
$ADB shell getprop ro.build.date.utc                 # matches OTA post-timestamp
$ADB shell getprop ro.build.version.security_patch   # expect: 2026-12-01
$ADB shell getprop ro.vendor.build.security_patch    # expect: 2020-12-01
$ADB shell uname -a                                  # expect: fresh Pass 4/5 kernel
$ADB shell getenforce                                # expect: Enforcing
$ADB shell logcat -b crash -d                        # expect: empty (0 crashes)
$ADB shell "logcat -d -b all | grep -iE 'SIGILL|Illegal instruction|camera\.provider|cameraserver.*died'"  # expect: empty
$ADB shell "logcat -d -b all | grep -i 'avc: denied' | tail -n 30"
```

---

## 2. VM Watermarks, Reclaim & LMKD

```bash
# Normal zone high-low gap should be ~5,044 pages (~19.7 MiB); DMA ~2,163 pages (~8.45 MiB)
$ADB shell "cat /proc/zoneinfo | grep -E 'Node|min |low |high |managed '"

# SwapTotal should be ~3,145,724 kB (3 GB from fstab.qcom)
$ADB shell "grep -E 'MemTotal|MemFree|MemAvailable|SwapTotal|SwapFree' /proc/meminfo"

# LMKD props (direct_reclaim_threshold_ms should be absent)
$ADB shell "getprop | grep '^\[ro\.lmk\.'"
$ADB shell "logcat -d -b all | grep -iE 'lmkd|lowmemorykiller' | tail -n 40"

# Snapshot reclaim counters (diff T1 - T0 across ~150 s active multi-app usage)
$ADB shell "grep -E 'allocstall_|pgscan_|pgsteal_|workingset_refault|pswpout|pgmajfault|compact_stall' /proc/vmstat"
$ADB shell "dumpsys meminfo | grep -E 'Total RAM|Free RAM|Used RAM|ZRAM'"
```

---

## 3. SurfaceFlinger Late Durations (`7.5 / 11.5 ms`) & Frame Jank

```bash
$ADB shell "getprop | grep -E 'debug\.sf\.|surface_flinger'"
$ADB shell "dumpsys SurfaceFlinger | grep -E 'app phase|SF phase|app duration|SF duration|mWorkDuration|Total missed|HWC missed|GPU missed|usesDeviceComposition|usesClientComposition|Layers$'"

# Capture before and after ~150 s of normal active scrolling/switching
$ADB shell "dumpsys gfxinfo com.android.systemui | grep -E 'Total frames|Janky frames|percentile|Missed Vsync|High input latency'"
$ADB shell "dumpsys gfxinfo com.android.launcher3 | grep -E 'Total frames|Janky frames|percentile|Missed Vsync|High input latency'"
```

Targets:
- `SF duration: 7500000 ns`, `app duration: 11500000 ns`, `usesDeviceComposition=true`, `usesClientComposition=false`, `0` `phase_offset_ns` props.
- Normalized active-window HWC misses: **≤ +23 per 150 s** (Pass 4 achieved **+19.1 / 150 s**).

---

## 4. `blkio` Cgroup Check

```bash
$ADB shell "logcat -d -b all | grep -c 'failed to open /dev/blkio'"   # expect: 0
$ADB shell "grep blkio /proc/cgroups"                                 # expect: enabled (1)
$ADB shell "mount | grep blkio"                                       # expect: mounted once
$ADB shell "ls -la /dev/blkio /dev/blkio/background/cgroup.procs"     # /dev/blkio/bg must NOT exist
$ADB shell getprop ro.vendor.iocgrp.config                            # expect: empty
```

---

## 5. PowerHAL, Thermal & UFS Sanity

```bash
$ADB shell "ps -A | grep power"
$ADB shell "service list | grep IPower"
$ADB shell "dumpsys diskstats | grep -iE 'latency|free'"

# Sample every 3 s for ~150 s during active use
for i in $(seq 1 50); do
  echo -n "[$i] "
  $ADB shell "cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_min_freq /sys/devices/system/cpu/cpu4/cpufreq/scaling_min_freq /sys/devices/system/cpu/cpu4/cpufreq/scaling_max_freq /dev/stune/top-app/schedtune.boost" | tr '\n' ' '
  echo
  sleep 3
done
```

Expected: `schedtune.boost` spikes to **`50`** on touch vs **`10`** idle, CPU4 reaches **`2803200`** under bursts, and disk latency is **1–2 ms**.
