# Build History & Changelog (`crdroid-11.17-sec`)

All builds target `lineage_dipper-bp1a-userdebug` (crDroid 11.17, Android 15, SDK 35, `dipper`), signed with AOSP test keys (dirty-flashable across passes on the same key; clean flash required when migrating from official release keys).

---

## Pass 0 — Security Rebuild (`2026-08-01` → `2026-12-01`)

- Merged 57 LineageOS `lineage-22.2` repositories (39 overlapping/device forks + 18 newly-forked Sep–Dec 2026 ASB repos); 12 conflicts resolved; 2 unused display repos skipped.
- Verified `ro.build.version.security_patch=2026-12-01`, `ro.vendor.build.security_patch=2020-12-01`, KernelSU Next (`CONFIG_KSU=y`, `CONFIG_KSU_LSM_SECURITY_HOOKS=y`), SELinux `Enforcing`, VINTF `COMPATIBLE`.
- **Artifacts (2026-12-26):**
  - `crDroidAndroid-15.0-20261226-dipper-v11.17.zip`: `e3348d83f69ce24813ca684b73258b8600e0d00385c1f92417aaed11faed2a9e`
  - `boot.img`: `89ddc9f1080d1bf77f6bb009fb6ffdae24d63fe49144f91f1f20bf5b64cacdbd`
  - `recovery.img`: `f19dd989d5073efc5f42a28646b8debbd30f22762996dd446b4c3aecfa68ce13`
  - `vbmeta.img`: `a40ccafa724202213abe0ef0fee4728955defc39e7ce1cf3a0932fec97e44df6`

---

## Pass 1 — ZRAM LZ4/Writeback, Deadline I/O, TCP BBR, PSI LMKD & USAP

- **Kernel (`0001-dipper-Enable-ZRAM-LZ4-writeback-deadline-default-I-.patch`):** `CONFIG_CRYPTO_LZ4=y`, `CONFIG_ZRAM_WRITEBACK=y`, `CONFIG_DEFAULT_DEADLINE=y`, `CONFIG_TCP_CONG_ADVANCED=y`, `CONFIG_TCP_CONG_BBR=y`, `CONFIG_DEFAULT_BBR=y`, `CONFIG_NET_SCH_FQ=y`.
- **Device (`0001-sdm845-common-Enable-PSI-based-LMKD-and-Zygote-USAP-.patch`):** PSI LMKD (`use_minfree_levels=false`, `psi_partial_stall_ms=70`, `psi_complete_stall_ms=700`, `swap_free_low_percentage=10`) + `dalvik.vm.usap_pool_enabled=true`.
- **Build:** 6m 19s incremental, VINTF `COMPATIBLE`.
- **Artifacts (2026-12-26):**
  - `crDroidAndroid-15.0-20261226-dipper-v11.17.zip`: `2e961f2c62a26b92f0315b3dd6ca2dd4114be56d92776a85d034f7e22a608f03`
  - `boot.img`: `edefeeffe52b4247523e5b45ab68d1ff90fba4bb5b61178f4193b91eb7f62703`
  - `recovery.img`: `f4593bcdb44286cd56fa442d0b51f5f15f3aaf3554e0843ee58ab374355e72a4`
  - `vbmeta.img`: `b21550f88579ce317715227d4d45cbb1269f44f589ef4da0d3b279f210ec82cc`

---

## Pass 2 — Kernel ARM64 LSE Atomics, UFS/FQ/WALT Tuning, Triple Buffering & SF Work Durations

- **Kernel (`0002-dipper-Enable-ARM64-LSE-atomics-with-Clang-IAS-fixes.patch`):** `CONFIG_ARM64_LSE_ATOMICS=y`, `# CONFIG_SCHEDSTATS is not set`, plus Linux 4.9 + Clang `LLVM_IAS` fixes in `arch/arm64/include/asm/lse.h` and `arch/arm64/include/asm/spinlock.h`.
- **Device (`0002-*`):** UFS `sda`/`sde`/`sdf` set to `deadline`, `iostats 0`, `read_ahead_kb 128`; `net.core.default_qdisc = fq`; WALT `sched_upmigrate=85/75`, `sched_group_upmigrate=90/80`; `ro.surface_flinger.max_frame_buffer_acquired_buffers=3`.
- **Build:** 10m 54s incremental, VINTF `COMPATIBLE`.
- **Artifacts (2026-12-26):**
  - `crDroidAndroid-15.0-20261226-dipper-v11.17.zip`: `d148c9de9063af4368606522379f33a23b322bc817299af4f411a3354a99ad52`
  - `boot.img`: `a84379e2435966c8d885ceaacc7ca90afe0f4c13dac692b7715e66eb4c5bc691`
  - `recovery.img`: `320e333fb438691af48db1e7ac7d6119b7ac4753132f7c3d0700503e4f9a2bed`
  - `vbmeta.img`: `e68b4f303c152c869318f8028b37caf354dcb28ed9478f869bd6e56a9bfa46f1`

### Pass 2.5 — SurfaceFlinger Work-Duration Migration (2026-12-27)

- **Device (`0003-sdm845-common-Migrate-SurfaceFlinger-to-work-duratio.patch`):** Replaced legacy `phase_offset_ns` props with `debug.sf.use_phase_offsets_as_durations=1` (`late.sf=10.5ms`, `late.app=16.6ms`, `early`/`earlyGl=16.6ms`).
- **Build:** 7m 20s incremental, VINTF `COMPATIBLE`.
- **Artifacts (2026-12-27):**
  - `crDroidAndroid-15.0-20261227-dipper-v11.17.zip`: `a9363045d894c79177973e903597179d157108cc1505db99f1f9992e4430b68a`
  - `boot.img`: `d08d592e91ef3f760dd3546c5c60c49f5bd5c29958322e71b64b38e98104f064`
  - `recovery.img`: `315ebef99f5278fa49c834dd2c059f04bc69290a7f967d3f19dc157a21979d4f`
  - `vbmeta.img`: `147cc52f738083a11fb6234808476a89558c98aca695be5af51a0801ab7d003f`

---

## Pass 3 — `blkio` Cgroup, VM Watermarks & SF Tightening (2026-12-27)

- **Kernel (`0003-dipper-enable-BLK_CGROUP-and-CFQ_GROUP_IOSCHED-for-A.patch`):** Enabled `CONFIG_BLK_CGROUP=y` & `CONFIG_CFQ_GROUP_IOSCHED=y` (kept `CONFIG_SCHED_DEBUG=y` for VINTF FCM levels 5/6).
- **Device (`0004-sdm845-common-tune-VM-watermarks-LMKD-direct-reclaim.patch`):** `vm/watermark_scale_factor 50`, `vm/swappiness 60`, removed stale `zram0/disksize 1073741824`, added `ro.lmk.direct_reclaim_threshold_ms=200` (later removed in Pass 4), set SF late durations to `6.5 / 10.0 ms` (later tuned to `7.5 / 11.5 ms` in Pass 4).
- **Build:** 10m 59s incremental, VINTF `COMPATIBLE`.
- **Artifacts:**
  - `crDroidAndroid-15.0-20261227-dipper-v11.17.zip`: `e3ea480f4d4801fa2d1a9fee7f8ddfaad164df1b78618264df6736e36e372b00`
  - `boot.img`: `92571e177714c08d77dd79c9a2d4d7d04f508676a615d36a02b931d60eb7f790`
  - `recovery.img`: `45e866f467baf8ba4dfef94acd4689b31b146bc08c300027f66ed133f0985b52`
  - `vbmeta.img`: `83aede86aff85c42e2eafbbc4d48289082a14f3ea7e8dc2e4047ca709599f215`

---

## Pass 4 — Watermark Sysctl Unlock, LMKD Cleanup & SF Sweet Spot (2026-12-27)

- **Kernel (`0004-dipper-unlock-watermark_scale_factor-sysctl-for-VM-t.patch`):** Changed `watermark_scale_factor` `.extra2` from `&zero` to `&one_thousand` in `kernel/sysctl.c`.
- **Device (`0005-sdm845-common-Pass-4-VM-LMKD-SF-tuning.patch`):** Removed unsupported `ro.lmk.direct_reclaim_threshold_ms=200`; tuned SF late durations to `7500000` / `11500000` (19.0 ms total).
- **Build:** 9m 04s incremental, VINTF `COMPATIBLE`, `post-timestamp=1798351429`.
- **Artifacts:**
  - `crDroidAndroid-15.0-20261227-dipper-v11.17.zip`: `6f0e694219ad65f3bfc68337f54efd8a69ad89e4fd6c16a78a3603c7da4a446f`
  - `boot.img`: `8efdee177a3baacc0efd35a710a688eccc4ec9194e0241e2c3c9ef65e2bee7fa`
  - `recovery.img`: `a764a934ff0d0af08fa31fe05744dafb2d7e0b8ee236b32a55cd229b6e28e968`
  - `vbmeta.img`: `01b3e675bcd57a0b2ede01d9bb57a3850ca844603d3276ab276e3581bb3f5ef9`

---

## Pass 5 — 64-bit Userspace ARMv8.2-A / Kryo 385 ISA (2026-12-27 — Superseded by Pass 5.1)

- **Device (`0006-sdm845-common-enable-64-bit-armv8-2a-kryo385-target-.patch`):** `TARGET_ARCH_VARIANT := armv8-2a`, `TARGET_CPU_VARIANT := kryo385`; kept 32-bit `armv8-a`/`generic` and `MALLOC_SVELTE*` unchanged.
- **Known issue (do NOT flash):** Clang 19.0.1 ignored `+nodotprod` when `-march=armv8.2-a` was combined with `-mcpu=cortex-a75+nodotprod`, emitting unconditional `udot` instructions in `libjpeg.so` (causing a `SIGILL` bootloop in `system_server`). Fixed in Pass 5.1 below.
- **Build:** 3h 19m 10s, VINTF `COMPATIBLE`, `post-timestamp=1798361276`.
- **Artifacts:**
  - `crDroidAndroid-15.0-20261227-dipper-v11.17.zip`: `fef4fed48bb8c113d0c7c7cd44a9a02c63035a4daf50b8a63ce91be81d60edee`
  - `boot.img`: `89cc2342f686c7d53d97f32164b80c064c4916f85e4e27816b828226260ec61a`
  - `recovery.img`: `0a9e036660e1fa908c8c23c63e9a7db1434062c999ff842237d706dbaf237c5c`
  - `vbmeta.img`: `537e9d8107c718ab3a6fa4a5ccebae442409a6d013cf4217a5144a8a258f8f34`

---

## Pass 5.1 — Clang 19 `kryo385` Dotprod Bug Fix (2026-12-28)

- **Build/Soong (`patches/build-soong/0001-soong-fix-arm64-kryo385-cflags-to-avoid-Clang-19-dot.patch`):** Replaced `-mcpu=cortex-a75+nodotprod` with `-march=armv8.2-a+crypto+crc+fp16+nodotprod` + `-mtune=cortex-a75` in `cc/config/arm64_device.go`.
- **Build:** 3h 40m 19s (`-j6` + 32 GiB swapfile), VINTF `COMPATIBLE`, `post-timestamp=1798435379`.
- **Full 1,807-binary `udot`/`sdot` audit:** **0** compiler-emitted `dotprod` instructions across all 1,806 compiled ELF64 binaries (`libjpeg.so` ×3, `libnfc_nci_jni.so`, `libwfds.so` all `0`; `symbols/system/lib64/libinput.so` `0`). Only the 7 runtime-dispatched codec/XNNPACK/Ruy libs and 1 unmodified stock Xiaomi proprietary blob (`vendor/lib64/unnhal-acc-common.so`) contain `udot`/`sdot`.
- **LSE verification:** `libc.so` LSE=216/dotprod=0, `libhwui.so` LSE=10,229/dotprod=0, `surfaceflinger` LSE=6,110/dotprod=0.
- **Artifacts:**
  - `crDroidAndroid-15.0-20261228-dipper-v11.17.zip`: `136bccbab0b0e38d911ea987f2710c7d345c85d2560a3582049d32d0fd424c98`
  - `boot.img`: `1a8e5dbe875f1e1364a4b64f5c2876d52c0489b0ebd3e19373f5ffb7a76119ad`
  - `recovery.img`: `d44344cbe7642b60105fb6bedea017c561c315ef04d0a35a8be9dfe5d603f198`
  - `vbmeta.img`: `e5c8fafd5c2b9556519b782d6439473eaea1907da320b2a803b2db430d7ebd6b`
