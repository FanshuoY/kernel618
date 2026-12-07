# analysis/pja110

PJA110 设备基线采集与解包结果。这里的内容**不发布到公开仓库**，只用于本地分析和复现。

| 路径 | 内容 | 是否进 Git |
|---|---|---|
| `raw/` | `getprop`、cmdline、bootconfig、config.gz、dmesg、iomem、分区表等原始文本 | 否 |
| `backup/` | boot / vendor_boot / init_boot / dtbo / vbmeta / vbmeta_system 六个分区备份 | 否 |
| `unpack/` | magiskboot 解包后的 kernel、ramdisk cpio、vendor_ramdisk、dtb、bootconfig | 否 |
| `dt/` | 设备树展开结果；`dt/pja110_dt.tar` 是原始 tar 归档 | 否 |
| `modules_inventory.csv` | 530 个唯一模块的清单：first/second stage、大小、依赖数 | 是 |
| `parse_cpio.py` | newc cpio 列表/提取脚本 | 是 |
| `module_source_map.csv` | CI 生成的 530 模块 → 源码目录映射（运行时产物） | 否 |

## 隐私

`raw/getprop.txt`、`raw/bootconfig.txt`、`raw/cmdline.txt` 含设备序列号；公开文档和 `device/pja110/stock/` 里的副本已替换为 `<redacted>`。原始文件只留在本地，不要提交。

## 重新生成

- 原始文本：`adb shell` + `su -c`，见 `device/pja110/BASELINE.md` 第 2 节。
- 分区备份：`adb shell su -c 'dd if=/dev/block/by-name/...'`，逐一下载并核对 SHA256。
- 解包：`Wintools/magiskboot.exe unpack <img> <dir>`。
- cpio：`python analysis/pja110/parse_cpio.py list|extract <cpio>`。
