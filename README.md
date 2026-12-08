# PJA110 Linux 6.18 移植

[![build](https://github.com/FanshuoY/kernel618/actions/workflows/build.yml/badge.svg)](https://github.com/FanshuoY/kernel618/actions/workflows/build.yml)

仓库：<https://github.com/FanshuoY/kernel618>（公开）

目标：一加 Ace 2 Pro（PJA110 / SM8550 kalama）跑 Linux 6.18，保留原厂 Android 16 的 vendor userspace 不动；启动关键驱动 built-in，非关键外设后续模块化。

## 路线

**built-in-first（v4）**：ACK 6.18 LTS 当宿主 → UFS/clock/pinctrl/interconnect/SPMI/regulator/IOMMU/GPU/display 内置进 `Image` → `vendor_boot` 不动 → 必要时改 `dtbo` 并刷 `dtbo_a` → 稳定后合并回 6.18 树。

v1（5.15 覆盖 ACK core）与 v3（纯 GKI 外部模块）已不作为主路线，原因见 `PJA110_6.18_移植流程方案.md`。

## 设备基线

- PJA110 / OP5943L1，Android 16 / ColorOS 16.0.2.400，SM8550，原厂 5.15.180
- bootloader 已解锁；KernelSU root；slot `_a`
- 原厂模块 **530 个唯一 `.ko`**：first stage 145 + second stage 385，两组不重叠
- 完整数据：`device/pja110/BASELINE.md`

## 源码 pin

| 角色 | 仓库 | commit |
|---|---|---|
| ACK 6.18 | `android.googlesource.com/kernel/common` | `ff4a6c3bb0f471a9dd186293a47b62c83829b97d` |
| SM8550 参考 | `JiaqiLi404/android_kernel_618_for_sm8550` | `c3956156ce7c4193c451dfda531fad72d35bfebb` |
| SoC 6.18 | `OnePlusOSS/android_kernel_oneplus_sm8850` | `fc30e54174d254ff7f33622a9278e4435f6718d2` + `soc-sm8550.patch` |
| PJA110 模块 | `OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8550` | `de57127e10013d7269e791b43b8fce6718896e70` |
| PJA110 内核 | `OnePlusOSS/android_kernel_oneplus_sm8550` | `30483bd5380464b2fcdec9d5002ba4e4086620a0` |

## 本地目录

```
scripts/            fetch / build_gki / build_builtin / build_vendor_kbuild / map_modules / env
tools/              config_gki.sh、config_builtin.sh
device/pja110/      BASELINE.md、stock 模块清单、bringup-hold、no-source
docs/               工作区说明、API 规则、适配日志
patches/            soc-sm8550.patch（来源、目标 tree、SHA256 见 patches/README.md）
analysis/pja110/    设备原始数据、备份、解包、DT、modules_inventory.csv（不进 Git）
work/               上游源码克隆、路径清单、残缺下载（不进 Git）
out/                本机构建/测试输出（不进 Git）
.github/workflows/  CI：gki / map / vendor-first / vendor-all / builtin
```

完整说明见 `docs/workspace-layout.md`。

## 运行

CI（GitHub Actions）：

1. 把本目录推到仓库 `main`；
2. Actions → `pja110-6.18` → Run workflow；
3. `stage=builtin` 编 v4 的 built-in 最小 `Image`（当前主推进线）；
4. `stage=gki` 验证 ACK 6.18 能编出 `Image`；
5. `stage=map` 只跑 530 模块 → 源码目录映射，不编内核；
6. `stage=vendor-first` 编 first stage 145 个模块（v3 对照）；
7. `stage=vendor-all` 编 530 个（v3 对照）。

本地不编译；产物只上传 artifact，由你手动下载。

## 当前状态

- 阶段 0 基线：已完成 90%（六分区备份、解包、530 清单、config/cmdline/DT）
- GKI 6.18：已编译成功，`6.18.32-pja110.GKI618`，132 个模块，0 警告
- v3 外部模块首轮：64 个目录，14 个 `.ko`，`msm` 侧 0 个；已证明不适合作为主路线
- v4 方案：`PJA110_6.18_移植流程方案.md`，built-in-first
- 下一步：`stage=builtin`，先做 UFS/clock/pinctrl/interconnect/SPMI/regulator/IOMMU built-in 的 `Image`

## 文档

- `docs/workspace-layout.md`：目录与隐私约定
- `docs/api-rules.md`：5.15 → 6.18 API 规则
- `docs/adaptation-log.md`：构建/启动失败记录
- `device/pja110/BASELINE.md`：设备基线
- `PJA110_6.18_移植流程方案.md`：当前方案 v4.0（built-in-first）

## 仓库与 CI

公开仓库：<https://github.com/FanshuoY/kernel618>

- push 到 `main` 会自动跑 `stage=gki`；
- 手动在 Actions → `pja110-6.18` → Run workflow 选 `builtin` / `vendor-first` / `vendor-all`；
- 本机不编译；产物只上传 artifact，由你手动下载。

Token 只通过项目级提示提供，不写入仓库、脚本或日志。
