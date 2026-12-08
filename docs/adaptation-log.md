# PJA110 适配日志

每轮构建/启动只验证一个假设；失败必须记录“现象 → 根因 → 修法 → 证据”，不要把“看起来好了”写成通过。

| 日期 | 阶段/镜像 | 现象 | 根因 | 修法 | 证据 |
|---|---|---|---|---|---|
| 2026-12-07 | 基线 | 原厂模块数此前记为 391，实际 530 | 只数了 vendor_dlkm 的 385 + 重复/遗漏 | 以 first 145 + second 385 的并集为准 | `analysis/pja110/modules_inventory.csv` |
| 2026-12-07 | 基线 | `vendor_dlkm.load` 504 行但只有 385 个模块 | 列表有重复项 | 去重保留顺序 | `device/pja110/stock/vendor_dlkm.load` |
| 2026-12-07 | 基线 | `/sys/fs/pstore` 为空、iomem 无 ramoops 项 | ramoops 动态分配，地址未定 | 首轮不依赖 pstore；继续从 DT/dmesg 找 | `device/pja110/BASELINE.md` 第 6 节 |
| 待验证 | 调度 | `sched_assist` 与 `frame_boost` 混源会导致 per-task 偏移错乱 | 两棵树 struct 定义不同 | 调度器组强制同源（来自 OP13 案例） | `op13_kernel_6.18_方法分析.md` |
| 待验证 | Wi-Fi | `cnss2` 开 `async_probe` 触发 `driver_detach()` 自等待死锁 | 异步 probe 与驱动模型互锁 | 不开 async_probe（来自 OP13 案例） | 同上 |
| 待验证 | 内存 | `zram` 与 `oplus_bsp_hybridswap_zram` 抢同一 class | 先到先得 | 固定加载顺序（来自 OP13 案例） | 同上 |
| 待验证 | 启动 | ColorOS 报 `cgroup: Unknown subsys name 'memory'` | 6.18 默认关 MEMCG_V1 | `CONFIG_MEMCG_V1=y` | 设备 cmdline `androidboot.memcg=1` |
| 2026-12-08 | v4 builtin | `gcc-kalama`/`dispcc-kalama`/`qnoc-kalama` 70+ 个编译错误 | 只把 vendor 源码合进 ACK，clock/ICX framework 仍是 vendor 6.11 的一套 | 放弃 vendor overlay，转 v5 native-first | run `48046067053`，`builtin-build.log` |
| 2026-12-08 | v5 builtin | 首次 `builtin` 在 `tcsrcc-sm8550.c` 找不到 `qcom,sm8550-tcsrcc` | native TCSR 的 compatible 是 `qcom,sm8550-tcsr`，不是 tcsrcc | 修正 `tools/port_kalama_compat.py` 映射 | run `48052121095` |
| 2026-12-08 | v5 builtin | 配置通过、编译成功，但 release 检查失败 | 脏树 localversion 带 `+`，脚本只匹配无 `+` | 正则允许可选 `+` | run `48053522076`，release `6.18.32-pja110.BUILTIN+` |
| 2026-12-08 | v5 builtin | `INTERCONNECT_QCOM_SM8550`/`REGULATOR_QCOM_RPMH`/`QCOM_TSENS` 未变 y | 缺 `QCOM_COMMAND_DB`、`RPMSG`/`RPMSG_QCOM_SMD`、`NVMEM_QCOM_QFPROM` 依赖 | 补齐父项后 23/23 | run `48055870200` |
| 2026-12-08 | 阶段 A 打包 | 原厂 `boot_a.img` 解包：header v4、`RAMDISK_SZ=0`、kernel raw 54,123,008 字节 | 原厂 boot 不带 ramdisk，ramdisk 在 `vendor_boot` | boot image 只替换 kernel，不动 vendor_boot | `Wintools/magiskboot.exe unpack -h .../boot_a.img` |
