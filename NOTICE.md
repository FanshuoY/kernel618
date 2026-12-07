# NOTICE

本仓库只保存 PJA110 6.18 移植的构建脚本、配置、设备基线与分析文档，不 redistributing 任何内核源码、厂商二进制或设备镜像。

构建时由 `scripts/fetch.sh` 从上游拉取：

- Android Common Kernel（GPL-2.0）
- OnePlusOSS SM8550 / SM8850 内核与模块树（GPL-2.0）
- Linux 内核 touch-drivers（GPL-2.0）
- KernelSU / BakaSU（GPL-2.0）

各上游文件保留其原始许可证与版权。设备转储（`analysis/pja110/backup/`、`unpack/`、`raw/`、`dt/`）不发布，且已在文档中移除设备序列号。

本仓库不提供任何明示或暗示担保；刷机与内核替换有变砖风险，风险由使用者自行承担。
