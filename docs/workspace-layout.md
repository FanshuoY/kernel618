# 工作区结构

```text
E:\豆包工作区\kernel618
├─ README.md                     项目入口
├─ PJA110_6.18_移植流程方案.md   当前方案 v3.0（GKI-first）
├─ op13_kernel_6.18_方法分析.md  OP13 方法分析
├─ NOTICE.md                     上游许可证与设备转储说明
├─ .github/workflows/build.yml   CI：gki / map / vendor-first / vendor-all
├─ scripts/                      fetch、env、build_gki、build_vendor_kbuild、map_modules
├─ tools/                        config_gki.sh
├─ device/pja110/                设备基线、stock 模块清单、OPLUS 特性、bring-up 暂扣
├─ docs/                         工作区说明、API 规则、适配日志
├─ patches/                      soc-sm8550.patch 及说明
├─ analysis/pja110/              设备原始数据、分区备份、解包、DT、530 模块清单（不进 Git）
├─ work/                         上游源码克隆、路径清单、残缺下载（不进 Git）
├─ out/                          本机构建/测试输出（不进 Git）
├─ Wintools/                     用户的 adb / magiskboot / 7z 等工具（不动）
├─ MIO-KITCHEN-4.2.1-win镜像打包解包/  用户的镜像工具（不动）
└─ 我向你交接文件的文件夹/        用户自己的交接目录（不动）
```

## 约定

- `analysis/pja110/raw`、`backup`、`unpack`、`dt` 含设备数据或大文件，**不发布**。
- `work/`、`out/`、`Wintools/`、`MIO-KITCHEN.../` 已在 `.gitignore` 中。
- `work/_incomplete/` 放下载中断的文件；`out/_scratch/` 放临时测试输出，均可随时清理。
- 交付物优先放 `docs/`、`device/`、`scripts/`、`patches/`，不要散落在根目录。
