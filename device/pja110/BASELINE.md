# PJA110（OnePlus Ace 2 Pro）设备基线

采集时间：2026-12-07
采集方式：ADB + root（KernelSU），设备序列号 `<redacted>`
证据目录：`analysis/pja110/`、`device/pja110/stock/`

---

## 0. 一句话结论

设备是 **OnePlus Ace 2 Pro（PJA110 / OP5943L1）**，Android 16 / ColorOS 16.0.2.400，**SM8550（kalama）**，原厂内核 **5.15.180-android13-8**，bootloader 已解锁，KernelSU root。

原厂模块不是此前估计的 385 或 391 个，而是 **530 个唯一 `.ko`**：

- **first stage 145 个**（vendor_boot 的 vendor_ramdisk 内，`lib/modules/modules.load`）
- **second stage 385 个**（vendor_dlkm，`modules.load` 去重后）
- 两组 **完全不重叠**，145 + 385 = 530
- recovery 清单 442 个
- `vendor_boot` 内实际有 450 个 `.ko`，`vendor_dlkm` 有 385 个，两处重复 305 个，boot-only 145 个，dlkm-only 80 个

这意味着：**正常启动会把 530 个模块全部加载**，而不是只加载 vendor_dlkm 的 385 个。6.18 移植的模块目标应是 530，不是 385。

原厂源码对应 `OnePlusOSS/android_kernel_oneplus_sm8550` 的 `oneplus/sm8550_b_16.0.0_ace_2_pro` 分支，**5.15.180**，模块树是 **Kbuild / Android.mk** 体系，不是 OP13 的 Bazel `.bzl` 体系。构建编排必须改成 Kbuild 直编。

---

## 1. 设备身份

| 项 | 值 |
|---|---|
| 型号 | `PJA110`（OnePlus） |
| product / device | `PJA110` / `OP5943L1` |
| 系统 | Android 16（SDK 36），`PJA110_16.0.2.400(CN01)` |
| fingerprint | `OnePlus/PJA110/OP5943L1:16/BP2A.250605.015/T.19a6a2a_7e8aaa_7e95b2:user/release-keys` |
| 平台 | `kalama`，SoC `KALAMA / Snapdragon / soc_id 519 / rev 2.0` |
| 原厂内核 | `5.15.180-android13-8-o-01174-gae37bb2cf108`，clang 14.0.7，build 2025-12-11 |
| slot | `_a` |
| bootloader | `ro.boot.verifiedbootstate=orange`、`ro.boot.flash.locked=0`、`ro.boot.vbmeta.device_state=unlocked` |
| root | KernelSU，`su -c id` → `uid=0(root) ... context=u:r:ksu:s0` |
| 工程/硬件 | `ro.boot.prjname=22851`、`androidboot.product.hardware.sku=7`、`androidboot.dtbo_idx=0`、`androidboot.dtb_idx=1` |
| memcg | `androidboot.memcg=1`（ColorOS 仍挂 v1 memory cgroup） |

---

## 2. 启动链与分区

| 分区 | 实际大小 | 内容 |
|---|---:|---|
| `boot_a` | 201,326,592（192 MiB） | header v4，kernel 54,123,008（raw），ramdisk 0，OS 13.0.0 / patch 2025-12，cmdline 空 |
| `vendor_boot_a` | 201,326,592（192 MiB） | vendor ramdisk 19,999,316（lz4）→ cpio 66,924,800（460 条目），dtb 2,536,109，bootconfig 85 字节 |
| `init_boot_a` | 8,388,608（8 MiB） | ramdisk 2,837,160（lz4_legacy）→ cpio 5,408,648，20 条目，仅 `system/etc/init/snapuserd.rc` |
| `dtbo_a` | 25,165,824（24 MiB） | 未解析 |
| `vbmeta_a` | 65,536 | — |
| `vbmeta_system_a` | 65,536 | — |

备份 SHA256（设备端与本地已逐一核对一致）：

| 分区 | SHA256 |
|---|---|
| `boot_a` | `9433189921fd782106d80e8d77bf2f91cf9caf8223e467fbdffa45d3430ce09e` |
| `vendor_boot_a` | `eee1e97e1d358ca179de5b15c97c027ab83f1290a062d60f6ecc870bfbc4f5bc` |
| `init_boot_a` | `edbfe2267ef2e72bb7570651c03ebc6260eeb7cc7b9d676d932f2b2aa0a88af6` |
| `dtbo_a` | `2f41202dc8a593f48b988486e29e09573cbc77f50ee8b08fd8f814bcb9f49e7f` |
| `vbmeta_a` | `e3a433c9661c4571cbd7d537c7b773d74e5ce149bc48d4504b571cefecd4cee7` |
| `vbmeta_system_a` | `d11af6c8acd136b71ec59ea10cc879c6c786f71038b8806b3dc93ffa237dedae` |

关键结构判断：

- `boot` 只有 kernel，没有 ramdisk；Android 的 first-stage init 在 `init_boot`（20 个条目，只有 snapuserd.rc）与 `vendor_boot` 的 vendor ramdisk 内。
- `vendor_boot` 的 vendor ramdisk 是 **第一 stage 模块仓库**：`lib/modules` 内 450 个 `.ko`，`modules.load` 只列 145 个。
- `vendor_dlkm` 是 **第二 stage 模块仓库**：385 个 `.ko`，与 first stage 不重叠。
- 因此 6.18 的注入点应当是 **vendor_ramdisk 的 `lib/modules` + `modules.load`**；`init_boot` 不需要动。

---

## 3. 原厂内核配置（节选）

`/proc/config.gz` 已完整拉取（`device/pja110/stock/config.txt`，189,873 字节）。

| 选项 | 值 | 影响 |
|---|---|---|
| `CONFIG_MODULES` | `y` | 模块体系成立 |
| `CONFIG_MODVERSIONS` | `y` | 模块 CRC 必须匹配；跨版本二进制不可用 |
| `CONFIG_MODULE_SIG` | `y` | 模块签名；`MODULE_SIG_FORCE` 未在 grep 中出现，需复核 |
| `CONFIG_MEMCG` | `y` | ColorOS 需要 v1 memcg；6.18 需开 `CONFIG_MEMCG_V1` |
| `CONFIG_INITRAMFS_SOURCE` | `""` | 内核不带内置 initramfs，模块层由 vendor_ramdisk 提供 |
| `CONFIG_ARM64_VA_BITS` | `39` | 与 6.18 默认可能不同，需对齐 |
| `CONFIG_LTO` | `y` | 原厂 LTO；6.18 构建需决定是否保留 |
| `CONFIG_CFI_CLANG` | `y` | 原厂 CFI；6.18 构建需决定是否保留 |
| `CONFIG_PSTORE` / `PSTORE_RAM` | `y` | ramoops 可用 |
| `CONFIG_DEBUG_INFO_BTF` | `y` | BTF 可用 |
| `CONFIG_IKCONFIG` | `y` | `/proc/config.gz` 可用 |
| `CONFIG_SCHED_WALT` | 未出现 | WALT 是模块 `sched-walt.ko`，不是内核内置 |

`/proc/cmdline` 关键段（原文）：

```
androidboot.memcg=1
cgroup_disable=pressure
cgroup.memory=nokmem,nosocket
cpufreq.default_governor=performance
kasan=off
kpti=0
loglevel=6
log_buf_len=1M
msm_drm.dsi_display0=qcom,mdss_dsi_panel_AA536_P_3_A0001_dsc_cmd:
oplus_sensor.dsi_display0=qcom,mdss_dsi_panel_AA536_P_3_A0001_dsc_cmd:
oplus_bsp_tp_custom.dsi_display0=qcom,mdss_dsi_panel_AA536_P_3_A0001_dsc_cmd:synaptics-s3910
ssc_interact.dsi_display0=qcom,mdss_dsi_panel_AA536_P_3_A0001_dsc_cmd:
```

---

## 4. 模块体系（核心）

### 4.1 数量与分布

| 指标 | 数量 |
|---|---:|
| `vendor_boot` 内 `.ko` | 450 |
| `vendor_dlkm` 内 `.ko` | 385 |
| 两处并集 | **530** |
| first stage（`modules.load`） | **145**（原始 146 行，1 个重复） |
| second stage（vendor_dlkm 去重） | **385** |
| first ∩ second | **0** |
| recovery（`modules.load.recovery`） | 442 |
| 两处都有的模块 | 305 |
| 仅 vendor_boot 有 | 145 |
| 仅 vendor_dlkm 有 | 80 |
| OPlus 前缀模块 | 104 |
| Qualcomm/其他 | 426 |

`vendor_dlkm.load` 原始 504 行，去重后 385 个；`modules.dep`、`modules.softdep`、`modules.blocklist` 均已提取。没有 `modules.options`。

### 4.2 first stage 145 个（必须最早可用）

完整清单在 `device/pja110/stock/first_stage.load`。按功能分组的关键项：

- 时钟/总线/电源：`clk-rpmh`、`gcc-crow`、`gcc-kalama`、`camcc-kalama`、`dispcc-kalama`、`videocc-kalama`、`tcsrcc-kalama`、`icc-rpmh`、`qnoc-kalama`、`rpmh-regulator`、`gdsc-regulator`
- 中断/计时/看门狗：`qcom_wdt_core`、`gh_virt_wdt`、`qcom-pdc`、`qcom_ipcc`、`qcom_ipc_logging`、`qcom_tsens`
- CPU/调度：`qcom-cpufreq-hw`、`cpufreq_stats_vendor`、`bwmon`、**`sched-walt`**、**`oplus_bsp_sched_assist`**、`cpu_hotplug`、`thermal_pause`
- 存储：`ufs_qcom`、`cqhci`、`crypto-qti-common`、`crypto-qti-hwkm`
- 引脚/串口：`pinctrl-kalama`、`pinctrl-msm`、`msm_geni_serial`、`i2c-msm-geni`
- 内存/IOMMU：`arm_smmu`、`iommu-logger`、`mem_buf`、`mem_buf_dev`、`mem_buf_msgq`、`mem-hooks`
- 虚拟化/固件：`gunyah`、`gh_*`、`qcom_scm`、`qcom_q6v5`、`qcom_q6v5_pas`、`mdt_loader`
- 传感器/电源键：`pmic_glink`、`qcom-spmi-pmic`、`qpnp-power-on`、`qcom-spmi-adc5-gen3`

**关键结论：`sched-walt` 与 `oplus_bsp_sched_assist` 在 first stage。** 原厂从最早阶段就用 WALT + sched_assist。6.18 移植不能像 OP13 早期那样直接关掉 WALT；WALT 与 sched_assist 必须作为 first-stage 模块构建并可加载，否则调度器行为与原厂不一致（OP13 的教训是 sched_assist 与 frame_boost 混源会导致 per-task struct 偏移错乱）。

### 4.3 second stage 385 个（显示、充电、触控、外设）

完整清单在 `device/pja110/stock/vendor_dlkm.load`。关键项：

- 显示/GPU：`msm_drm`（9,514,280 字节）、`msm_kgsl`（3,090,024 字节）、`msm_ext_display`、`msm_hw_fence`、`sync_fence`、`synx-driver`
- 充电：`oplus_chg`（7,347,632）、`oplus_chg_v2`（8,489,008）、`oplus_chg_symbol`、`ufcs_class`、`qti_battery_debug`
- 触控：`synaptics_tcm2`（721,920）、`oplus_bsp_tp_tcm_S3910`（323,824）、`oplus_bsp_tp_comon`、`oplus_bsp_tp_custom`、`oplus_bsp_tp_notify`；另有 `goodix_ts`、`nt36xxx-i2c`（其他项目/备用）
- USB：`dwc3-msm`、`usb_f_gsi`、`usb_f_diag`、`usb_f_qdss`、`phy-msm-ssusb-qmp`、`ucsi_glink`
- 音频：`snd-soc-hdmi-codec`、`snd-usb-audio-qmi`、`wcd_usbss_i2c`
- 网络：`cfg80211`、`mac80211`、`cnss2`（若存在）、`rmnet` 相关
- 传感器：`oplus_sensor`、`ssc_interact`、`oplus_ak09970`

**显示不在 first stage**：`msm_drm` 是 second stage。第一 stage 只负责把 UFS、时钟、引脚、电源、调度、IOMMU 拉起来，让 `/vendor` 可挂载；显示在 switch_root 之后由 second stage 加载。这决定了 bring-up 的顺序：先让 first stage 稳定，再谈开机动画。

### 4.4 模块元数据文件

| 文件 | 位置 | 大小/行数 |
|---|---|---|
| `modules.load`（first） | vendor_ramdisk `lib/modules` | 2,419 字节 / 146 行（145 唯一） |
| `modules.load.recovery` | 同上 | 7,864 字节 / 442 项 |
| `modules.dep`（first） | 同上 | 59,764 字节 |
| `modules.softdep` | 同上 | 853 字节 |
| `modules.blocklist` | 同上 | 1,402 字节 |
| `modules.load`（second） | vendor_dlkm | 9,632 字节 / 504 行（385 唯一） |
| `modules.dep`（second） | vendor_dlkm | 59,199 字节 |
| `modules.softdep`（second） | vendor_dlkm | 876 字节 |
| `modules.blocklist`（second） | vendor_dlkm | 1,469 字节 |

---

## 5. 显示与触控

| 项 | 值 |
|---|---|
| 面板 | `qcom,mdss_dsi_panel_AA536_P_3_A0001_dsc_cmd` |
| 分辨率 | 1240 × 2772 |
| 刷新率 | 60 / 90 Hz |
| 时钟 | 1,094,400,000 |
| 默认背光 | 1333（dmesg） |
| 触控 | `synaptics-s3910` |
| 触控模块 | `synaptics_tcm2.ko`、`oplus_bsp_tp_tcm_S3910.ko`、`oplus_bsp_tp_comon.ko`、`oplus_bsp_tp_custom.ko`、`oplus_bsp_tp_notify.ko` |

cmdline 同时设置 `msm_drm.dsi_display0`、`oplus_sensor.dsi_display0`、`oplus_bsp_tp_custom.dsi_display0`、`ssc_interact.dsi_display0`，说明显示、传感器、触控、ssc 都按面板名做匹配；6.18 侧不能只保留 `msm_drm` 的一个。

---

## 6. 设备树与 ramoops

`/sys/firmware/devicetree/base` 已打包（28,965,888 字节）并解包到 `analysis/pja110/dt/`。

| 项 | 值 |
|---|---|
| `model` | `Qualcomm Technologies, Inc. Kalama MTP,xigua` |
| `compatible` | `qcom,kalama-mtp` / `qcom,kalama` / `qcom,mtp` |
| `qcom,board-id` | `0x00010008` |
| `ramoops_region` | `size=0x240000`、`console-size=0x40000`、`pmsg-size=0x200000`、`mem-type=2`、`alloc-ranges=0..0xffffffffffffffff` |
| ramoops `reg` | 无固定地址（动态分配） |
| `/proc/iomem` | RAM 从 `0x80000000` 起；高段 `0x880000000` / `0x8c0000000` 有 System RAM；无 ramoops 命名项 |
| `/sys/fs/pstore` | 空 |

**不能照抄 OP13 的 `0x880000000`。** PJA110 的 ramoops 是动态分配，实际地址尚未确认；需要从 `dmesg` 的 `ramoops` 初始化行或 `reserved_mem` 调试输出里找，或者用 `mem_usage`/`iomem` 的 `reserved` 段反推。首轮 bring-up 先不依赖 ramoops，用 `pstore` 为空时的串口/ADB 兜底。

---

## 7. 源码对应（已 pin）

| 角色 | 仓库 | 分支/commit | 说明 |
|---|---|---|---|
| ACK 6.18 | `https://android.googlesource.com/kernel/common` | `ff4a6c3bb0f471a9dd186293a47b62c83829b97d` | 与 OP13 同一 6.18.32 基座 |
| SoC 6.18（kalama） | `https://github.com/OnePlusOSS/android_kernel_oneplus_sm8850.git` | `fc30e54174d254ff7f33622a9278e4435f6718d2` | 再用 `soc-sm8550.patch` 打上 kalama 支持，目标 tree `3ddaf72a978d520b5ce6aa5e25d5a21d13f9787f` |
| PJA110 模块（5.15） | `https://github.com/OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8550.git` | `de57127e10013d7269e791b43b8fce6718896e70` | 分支 `oneplus/sm8550_b_16.0.0_ace_2_pro`，含 `vendor/oplus` 与 `vendor/qcom/opensource` |
| PJA110 内核（5.15） | `https://github.com/OnePlusOSS/android_kernel_oneplus_sm8550.git` | `30483bd5380464b2fcdec9d5002ba4e4086620a0` | 同一分支，5.15.180，用于对照/取头文件 |
| 参考 6.18（SM8550） | `https://github.com/JiaqiLi404/android_kernel_618_for_sm8550.git` | `c3956156ce7c4193c451dfda531fad72d35bfebb` | 提供 `soc-sm8550.patch`、`k618_*` 工具链与 6.18 修法 |
| mkbootimg | `https://android.googlesource.com/platform/system/tools/mkbootimg` | `f5c284e8998dd8a085cf027bb518b6c2b84cf744` | 与 OP13 相同 |
| touch-drivers | `https://git.codelinaro.org/clo/la/platform/vendor/opensource/touch-drivers.git` | `f76c4b66c30efea9b43a604143bbbec6b75089c4` | Qualcomm touch techpack 补充 |
| KernelSU | `https://github.com/Baka-SU/BakaSU.git` | `57b2db6076f439cfd489f14576444e8f0f2f0a25` | 与 OP13 相同，可后续替换 |

关键判断：**SoC 侧直接复用 OP13 验证过的 `sm8850 + soc-sm8550.patch`**，因为 kalama 的时钟、引脚、互连、UFS、USB、IOMMU 等 SoC 驱动与手机型号无关；PJA110 的差异集中在 `vendor/oplus`（充电、显示、触控、调度、传感器）与 `vendor/qcom/opensource`（display、camera、audio、wlan）这些 5.15 模块树。

---

## 8. 与 OP13 的关键差异

| 维度 | OP13（palazik） | PJA110 | 影响 |
|---|---|---|---|
| 原厂内核 | 6.6 | **5.15.180** | API 跨度多一代，规则库要补 5.15→6.6 |
| 模块数 | 700+ | **530 唯一**（first 145 + second 385） | 目标更小，但 first/second 划分不同 |
| 模块构建体系 | Bazel `.bzl` + `bzl_eval.py` | **Kbuild / Android.mk** | 不能照搬 `build_vendor.sh`，要写 Kbuild 编排 |
| WALT | 早期关闭，后期单独补 | **first stage 必需模块** | 首轮就得把 WALT/sched_assist 编出来 |
| 显示 | techpack 单独处理 | `msm_drm` 在 second stage，9.5 MB | 显示 bring-up 放在 first stage 稳定之后 |
| ramoops | 固定 `0x880000000` | 动态分配，地址未确认 | 不能照抄；首轮不依赖 pstore |
| memcg | ColorOS 需要 v1 | 同样需要 v1 | `CONFIG_MEMCG_V1=y` |
| 源码布局 | SM8850/SM8750 6.x | SM8550 5.15 + SM8850 6.18 SoC | 两套树混合，头文件/结构体差异要隔离 |

---

## 9. 待确认 / 风险

1. **ramoops 实际地址**未确认；`/sys/fs/pstore` 为空，`/proc/iomem` 无命名项。需要从 `dmesg` 的 `ramoops` 行或 reserved-memory 调试信息确认。
2. **dtbo 未解析**；`dtbo_a.img` 已备份，但 overlay 内容、panel/touch 的 dtbo 选择尚未核对。
3. **530 个模块的源码映射**进行中：模块树已拉到 `work/mods8550`，正在解析 492 个 `Makefile/Kbuild/Android.mk`，建立 `module → source dir` 表。
4. **5.15 → 6.18 的 API 差异**尚未系统化；OP13 的 `vendor_fix618.py` 规则库只覆盖 6.6→6.18，需要新增 5.15→6.6 一层。
5. **GitHub 仓库/CI 未定**；没有仓库地址与 token，无法触发首轮云端构建。
6. **`fastboot boot` 未实测**；当前未重启到 bootloader，未刷任何分区。

---

## 10. 证据文件索引

| 内容 | 路径 |
|---|---|
| 全量属性 | `analysis/pja110/raw/getprop.txt` |
| cmdline / bootconfig | `analysis/pja110/raw/cmdline.txt`、`bootconfig.txt` |
| 内核版本 | `analysis/pja110/raw/version.txt` |
| 配置 | `analysis/pja110/raw/config.txt`（同时复制到 `device/pja110/stock/config.txt`） |
| 分区表 / by-name | `analysis/pja110/raw/partitions.txt`、`by-name.txt` |
| 设备树 | `analysis/pja110/dt/`、`analysis/pja110/dt/pja110_dt.tar` |
| 分区备份 | `analysis/pja110/backup/*.img` |
| boot 解包 | `analysis/pja110/unpack/boot/` |
| init_boot 解包 | `analysis/pja110/unpack/init_boot/` |
| vendor_boot 解包 | `analysis/pja110/unpack/vendor_boot/` |
| first stage 模块 | `analysis/pja110/unpack/vendor_ramdisk_extract/lib/modules/` |
| 模块清单 CSV | `analysis/pja110/modules_inventory.csv` |
| first stage 清单 | `device/pja110/stock/first_stage.load` |
| second stage 清单 | `device/pja110/stock/vendor_dlkm.load` |
| recovery 清单 | `device/pja110/stock/modules.load.recovery` |
| 模块依赖 | `device/pja110/stock/modules.dep.first_stage`、`modules.dep.vendor_dlkm` |
| softdep / blocklist | `device/pja110/stock/modules.softdep`、`modules.blocklist` |

---

## 11. 下一步（按优先级）

1. 完成 530 个模块的 `module → source dir` 映射，输出 `module_source_map.csv`，标出“有源码 / 只有二进制 / 内核已内置 / 无源码”。
2. 写 `scripts/fetch.sh`：pin 住第 7 节的全部仓库，应用 `soc-sm8550.patch`，建立 `vendor/oplus` 链接。
3. 写 Kbuild 编排：按 first stage 145 → second stage 385 的顺序，逐目录 `make M=... modules`，收集 `.ko`，生成 `modules.load`。
4. 先编 first stage 的 145 个，按依赖顺序解决 5.15→6.18 编译错误；每轮记录到 `docs/errors/`。
5. first stage 全绿后，再编 second stage 的 385 个（显示、充电、触控优先）。
6. 组 boot 镜像：ACK 6.18 `Image` + 内置 initramfs（`k618_load` 逻辑）+ 原厂 vendor_ramdisk 结构，先 `fastboot boot`，不刷分区。
