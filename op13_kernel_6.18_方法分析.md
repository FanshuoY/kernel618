# palazik/op13_kernel_6.18 方法分析

> 对象：https://github.com/palazik/op13_kernel_6.18（main，191 commits，最新 test-71 / 2026-11-30）
> 依据：README + 全部构建脚本（fetch / prep_common / config_gki / build_soc / build_tp / build_vendor / build_bootimg / mklists / soc_select / vendor_fix618 / env）+ GitHub Actions workflow
> 分析时间：2026-12-07

---

## 0. 一句话结论

这不是"把一加的 6.6 内核升级到 6.18"，而是**把 ACK 6.18 当宿主，把原厂 700+ 个驱动全部重建成外部模块，用"内置 initramfs 后解包"注入，只通过 `fastboot boot` 运行**。

方法的核心不在某个驱动怎么改，而在三件事：

1. **以原厂清单/配置为唯一规格**（modules.load、Bazel .bzl、gpuconf、DT 都不重写）；
2. **把 6.6→6.18 的 API 差异写成可执行的规则库**（而不是靠人记）；
3. **为"黑屏、无 adb、重启丢日志"设计一整套可观测性与降级机制**。

它明确拒绝了"厂商 BSP 覆盖 ACK 核心目录"的老路。这一点对同平台的 PJA110 方案有直接影响（见第 8 节）。

---

## 1. 项目事实

| 项 | 值 |
|---|---|
| 设备 | OnePlus 13，SM8750（sun），Snapdragon 8 Elite |
| 内核 | ACK `android17-6.18`，6.18.32，LLVM 22（clang-r584948c 22.0.1） |
| 验证 ROM | ColorOS 16.0.10 CN（原厂内核 6.6.118-android15-8）与 ColorOS 17 |
| 驱动规模 | 700+ 个厂商驱动全部重编 |
| Root | BakaSU（KernelSU 分支）内置，无需 patch init_boot |
| 发布形态 | 仅 `boot-full-testNN.img`，`fastboot boot`，不刷任何分区 |
| 构建 | GitHub Actions，warm ccache 约 35 分钟/次 |
| 迭代 | 191 commits，test-71，README 用"现象→根因→修复→test 编号"记录 |
| 许可 | GPL-2.0 |

---

## 2. 六层结构

| 层 | 来源 | 产物 | 关键工具 |
|---|---|---|---|
| 1 内核基座 | ACK android17-6.18 | Image + in-tree modules | `tools/prep_common.sh`、`tools/config_gki.sh` |
| 2 SoC 驱动 | OnePlus 15（SM8850）内核树 | `out/soc/*.ko`（按原厂清单挑选） | `scripts/build_soc.sh`、`soc_select.py`、`configs/op13_overrides.bzl` |
| 3 Techpack | SM8850 release 的 7 个 repo | `out/tpmods/*.ko` | `build_tp.sh`、`tp_op13_fix.py` |
| 4 OnePlus 驱动 | 6.6 机型树 → 6.12 新平台树，两趟 | `out/vendormods/*.ko` | `bzl_eval.py`、`build_vendor.sh`、`vendor_kbuild.py` |
| 5 API 适配 | 规则库 | 改写后的源树 | `k618_fix618.py`、`vendor_fix618.py`、`oplus_fix.py` |
| 6 启动镜像 | 模块层 + mkbootimg | boot-full / boot / diag-nolayer | `build_bootimg.sh`、`mklists.py`、`k618_load.c` |

依赖关系是严格的：1 → 2 →（3、4 并行）→ 6；5 作用于 2/3/4 的源码副本。CI 里每个阶段 `continue-on-error`，最后统一收 artifacts 和日志。

---

## 3. 逐层拆解

### 3.1 内核基座：只补"6.6 行为"，不搬 6.6 代码

`tools/prep_common.sh` 对 ACK 只做约 20 处小补丁，每处都有 `grep` 断言、幂等、`op13:` 注释。按目的分四类：

**A. DT 容错（原厂 DT 不能改，只能让内核容忍）**

- `thermal_of.c`：没有传感器的 thermal zone 跳过，不再让整个 DT parse 失败。
- `of/address.c`：恢复 6.6 的 `of_match_bus()` 行为——没有 `#address-cells` 的节点继承父节点。OP13 的 `pcie0_rp` 就是这种节点，6.18 下导致 cnss2 的 `iommu-addresses` 翻译失败、`cnss_pci_get_iommu_addr()` 空指针死循环（test-55）。
- `of/base.c`：把 `qcom,sun` 加入 `EXCLUDED_DEFAULT_CELLS_PLATFORMS`，消掉 6.18 对缺失 cells 的 WARN。
- `of_iommu.c`：`of_translate_dma_region()` 返回 NULL 时结束该 region 列表，不再读穿空指针（test-46 Wi-Fi PCIe oops）。

**B. 行为/ABI 回归（旧 userspace/旧驱动依赖的 6.6 语义）**

- SELinux `policycap_netlink_xperm()` 返回 false：ColorOS 的 sepolicy 是按 6.6（无此检查）写的。
- IOMMU：6.12+ 的 `domain->cookie_type` 被 DMA API 占用，厂商的 fault handler 改存 `android_vendor_data1[]`，`report_iommu_fault()` 同时查这里。
- `COMMAND_LINE_SIZE` 2048 → 4096：bootloader 会在我们的 cmdline 后追加 `msm_drm.dsi_display0=...`，2048 时被截断，触摸驱动找不到 panel（test-46）。
- `cpufreq`：厂商 post-boot 脚本写 `governor=walt`（内核没编 WALT），失败后所有核锁在 performance → 待机发热（test-58）；现在 `walt` 映射到 `schedutil`。
- `__netif_napi_del()` / `napi_disable()`：未 `napi_add()` 的 NAPI 直接返回，6.18 会 `netdev_lock(NULL)`（IPA teardown 路径）。
- `op13_proc_mkdir_shared()`：十几个 OnePlus 模块共享 `/proc/oplus_mem`、`/proc/task_info`，重复 `proc_mkdir()` 会 WARN。
- 补回 ACK 删掉的 vendor hook：`android_vh_thermal_pm_notify_suspend`、`android_rvh_commit_creds`。

**C. 启动可靠性**

- `op13_modload_tolerate=1`：`init_module()` 失败被记为成功。Android first-stage init 遇到第一个 insmod 失败就结束启动，这是 bring-up 能继续的前提。
- `remoteproc` auto-boot 失败重试（2s 倍增到 16s，约 4 分钟）：ADSP/CDSP 在第一阶段加载时 `/vendor/firmware_mnt` 还没挂载，6.18 不再重试，导致 DSP 全灭、`adsprpcd` 崩溃循环。
- `initramfs_last`：让内核内置 initramfs 在 bootloader 的 ramdisk **之后**解包（详见 3.6）。

**D. 可观测性（单独见 3.7）**

配置侧（`config_gki.sh`）也不是照抄 gki_defconfig，每个开关都有原因：

- `MEMCG_V1=y`：ColorOS 挂 v1 memory cgroup，6.18 默认只有 v2；
- `RUST=y` + `GENDWARFKSYMS=y`：6.12 起 ashmem 是 Rust 驱动，Rust binder 也需要；genksyms 会静默关掉 Rust/ashmem/binder；
- `MODULE_SIG_SHA256`、`DEBUG_INFO_BTF`、`LOG_BUF_SHIFT=18`、`KSU`、`KSU_TRACEPOINT_HOOK`；
- 补 16 个 `=m` 的内核自带模块（MTD、UCSI_PMIC_GLINK、TLS、DRM_LONTIUM_LT9611UXC、COMMON_CLK_SCMI 等），都是原厂第二阶段会加载的。

**评价**：这是"最小公分母"策略。补丁总量小、可审计、每条都能对应一个具体故障；代价是这些补丁永远在上游之外。

### 3.2 SoC 层：把厂商 Bazel 配置当 Kconfig 用

源是 OnePlus 15 的 SM8850 树（同代平台，覆盖 sun），但**不是手工抄 defconfig**：

1. `sun_perf.bzl + op13_overrides.bzl` → 参考项目的 `k618_soc_kbuild.py` 求值 → `fragment.config`；
2. 与内核 `.config` 合并跑 `olddefconfig`（Kconfig 依赖环用 `k618_kconfig_fix.py` 修，最多 40 次）；
3. 生成 `Kbuild`，按模块构建。

模块选择由 `soc_select.py` 决定，规格是**手机自己的三个 load 清单**：

```
select = (first_stage.load ∪ vendor_dlkm.load ∪ system_dlkm.load)
       ∩ registry（Bazel 里的模块注册表）
       ∩ 配置使能
       − 内核已构建（同名 .ko 或选项已 y/m）
       − dropped
```

`soc_select.py` 的另外三个子命令很关键：

- `wantopts`：手机要加载、但 `sun_perf` 关掉的选项（约 25 个），单独设 `=m`；
- `forced`：这些选项带出来的模块，标记为"新驱动"，`boot.img` 不加载、`boot-full` 最后加载；
- `owners`：把编译错误/modpost 错误归属到具体模块。

失败处理是**收窄循环**：`make -k` 一轮 → 归因 → 丢弃该模块及其依赖闭包 → 再来，最多 10 轮；如果还失败，去掉所有 forced 模块再兜底一轮。原因很实际：modpost 一处错误会停掉整批，700 个模块不能人工排。

还有一个可复现性细节：打完参考项目的 `soc-sm8550.patch` 后，用 `git write-tree` 必须等于 `ref_8550/provenance/soc-baseline.json` 里的 `target_tree`，否则直接退出。**用 tree hash 锁住"SoC 集成"这一步**，很值得抄。

### 3.3 Techpack 层：依赖顺序 + 配置回退

7 个 repo（securemsm、synx、mm-drivers、mmrm、dsp、display、graphics）按依赖顺序构建，每个的 `Module.symvers` 传给后面的。两个关键点：

- **Kleaf 配置转 make**：KGSL 的 `sun_perf_gpuconf` 被转成 make 变量 + 强制包含头 `gki_sun_gpuconf.h`。因为 `make M=` 不认 Kleaf。
- **按机型回退配置**：用 OP13 自己的 `sun_perf_gpuconf` 里被注释掉的选项，把 OnePlus 15 打开的 `QCOM_KGSL_USE_SHMEM`、`PROCESS_RECLAIM` 关掉。这不是"配置洁癖"，是功能修复：走 shmem 后每个 GPU buffer 都记到申请进程的 memcg，ColorOS 的 per-app 限额拒绝 6–18 MB 的 Vulkan image → 黑截图、Telegram/AOD 花屏（test-68）。

**评价**：这一层说明"移植"不只是改代码，**厂商配置本身也是移植对象**。

### 3.4 OnePlus 驱动层：把 700 个模块变成流水线

这是工程量最大、方法最成熟的一层。

**(1) 模块定义来自 Bazel，不来自人**

`bzl_eval.py` 用 Python 跑 Starlark（桩掉 Bazel 内置），解析 `BUILD.bazel/.bzl`，得到每个模块的 sources、include dirs、defines、copts、defconfig、依赖的模块。`vendor_kbuild.py` 再给每个模块生成 `Kbuild.<module>` 和构建顺序。

这解决了一个根本问题：700+ 模块的 `obj-m`、`ccflags`、`CONFIG_*` 组合，手抄必然漂移；Bazel 文件是厂商自己的事实源。

**(2) 两趟源树**

- pass 1：OP13 自己的 6.6 树（`mods8750`）+ Qualcomm touch-drivers techpack + OP13 vendor kernel 的驱动目录（sparse checkout 十余个目录）；
- pass 2：pass 1 编不出来的，改用 OnePlus 15 的 6.12 树（`mods8850`）——同样的 ColorOS 16 驱动，但已经过了 6.6→6.12 的大部分 API 变更。

这是"贴近机型"与"API 已升级"的折中：先用最匹配的源，编不过再用更新的源，而不是一开始就全部用新树。

**(3) 调度器组必须同源（隐性坑）**

`sched_assist` 定义了一个 per-task struct（`sa_common_struct.h`），OP13 树和 OP15 树的布局不同（中间字段、`QOS_SCHED` 等）。如果 `sched_assist` 来自一棵树、`frame_boost`/`task_overload` 来自另一棵，读写偏移就错。所以 `build_vendor.sh` 显式规定：**整组调度模块只能来自同一棵树**，并据此决定 pass 2 收哪些、弃哪些。

**(4) 构建执行**

- 按依赖分层，层内并行，用一个 jobserver（fd 9）让大模块（Wi-Fi）吃满空闲 CPU，而不是 `-j1` 串行；
- 模块失败 → 连同依赖它的模块一起剔除；
- 只有 `undefined symbol` 的链接失败会在后续轮次重试（因为提供符号的模块可能后建）：`retry_round`、`mk_again`、late SoC 模块，最多数轮；
- 只有普通 Makefile 的目录（大量 OnePlus 目录）走 `vendor_mkplan.py`，每个目录构建一次，再按单模块失败重试。

**评价**：这一层的本质是"把构建系统当成移植工具"。没有这一步，700 个模块不可能在 191 次提交里收敛。

### 3.5 API 适配层：规则库

`vendor_fix618.py` 开头的注释就是一张 6.6→6.18 变更表，规则是幂等的正则替换，只作用于 .c/.h，带注释/字符串排除、`required_literal()` 预筛（把 vendor 树准备时间从 ~21 分钟降回 ~9 分钟）。代表性规则：

| 内核变更 | 规则 |
|---|---|
| `platform_driver.remove` 返回 void（6.11） | int 函数改 void，`return x` 改 `(void)(x); return;`；跨文件定义的加 void wrapper |
| `bin_attribute` / `ctl_table` 参数 const（6.11/6.13） | 签名加 const |
| `struct fd`（6.12） | `fd.file` → `fd_file(fd)` |
| `strlcpy` 删除（6.8） | → `strscpy` |
| `kthread_create_worker()` 不再启动线程（6.13） | → `kthread_run_worker()` |
| `dma_fence_ops` 去掉 debug 回调（6.12） | 删 `.fence_value_str` / `.timeline_value_str` |
| 6.15+ 删除 legacy `crypto_comp` | hybridswap 的 zcomp 改 `acomp`，同步算法、linear buffer |
| WALT 的 per-task 数据移出 task_struct | `android_vendor_data1` 强转 → `android_task_vendor_data()` |
| EEVDF 字段重命名（6.18） | `min_vruntime`→`zero_vruntime`、`avg_vruntime`→`sum_w_vruntime` |
| `h_nr_running`→`h_nr_queued`（6.14） | 并区分 `h_nr_runnable`（不含 delayed dequeue） |
| `check_preempt_curr`→`wakeup_preempt`（6.8） | 直接替换 |
| thermal trip 结构变化（6.12） | `trips[i]` → `trips[i].trip`，实例链表改 per-trip |

**评价**：它把"移植知识"从人的记忆变成了可执行、可审查、可重复的代码。但边界也很清楚：**只覆盖编译期**。类型语义、锁语义、生命周期变化它管不了——那些只能靠运行日志暴露（见第 5 节案例）。

### 3.6 启动镜像层：全项目最巧的一步

**(1) 不改分区，靠 initramfs 覆盖 `/lib/modules`**

- 模块层（`/lib/modules` + 加载列表 + `/k618_umh`）用 `INITRAMFS_SOURCE` 打进内核，重链接 `Image`；
- `initramfs_last` 补丁让它在内核解包 bootloader 的 ramdisk **之后**解包，于是同名路径被我们的文件覆盖；
- `INITRAMFS_FORCE` 保持关闭，否则 bootloader 的 ramdisk 根本不会被解包；
- `vendor_boot`、`init_boot`、`vendor_dlkm`、DT 全部不动；
- 只 `fastboot boot`，重启即回原厂。

**(2) 模块加载器：子进程 + 串行 + 心跳**

`k618_load.ko` 在 first-stage 最后加载，读 `/lib/modules/k618_batch.load`，对每个模块：

```
call_usermodehelper("/k618_umh", {path, args}, UMH_WAIT_PROC)
```

`k618_umh` 是静态链接的 freestanding 小程序（first-stage ramdisk 没有 libc），负责 `finit_module`。效果：

- 模块 `init()` 崩溃只死子进程，内核不死（返回信号即 `FAULTED`）；
- 串行、有序；
- 每 10 秒打印"still loading"，日志在 pstore ring 的末尾，不会被覆盖；
- 复用 `modules.options` 和 cmdline 里的 `<module>.<param>=`，与原厂 init 的加载语义一致。

因为 `switch_root` 之后我们的 initramfs 就不可见了，所以**所有模块必须在 first stage 加载完**——这就是 `k618_batch.load` 存在的原因。

**(3) 加载顺序编排（`mklists.py`）**

- `EARLY`：`qcom_dynamic_ramoops` 提到最前，否则 first stage 死了没日志；
- `LATE`：新驱动（`build_vendor.sh` 带来的）排到最后，且 `async_probe=1`，一个挂住不拖累别的；
- `AFTER`：内核 `zram` 必须在 `oplus_bsp_hybridswap_zram` 之后——两者抢同一个 CPU hotplug state 和 zram-control class，先到先得；
- `SYNC`：`cnss2` 不能开 `async_probe=1`（见 5.3）；
- `softdep`：该机 `load_modules_parallel`，只有 softdep 能保证 `k618_load` 在所有 first-stage 模块之后；
- `boot-load.txt`：`tango32` 必须在 `boot.img` 也加载，否则 `zygote_secondary` 立刻死、系统卡在"system is not ready"（test-46）。

**(4) CRC 闸门**

`k618_stage_crc.py` 在打包前校验每个模块的每个 versioned import 与提供者的 CRC。不一致就拒绝出镜像；只允许丢弃"新驱动"，其余直接失败。这把"加载时才发现符号版本不对"提前到了构建期。

**(5) 三张镜像 = 二分法**

| 镜像 | 内容 | 用途 |
|---|---|---|
| `boot-full.img` | 全量内核 + 全部驱动 | 正常验证 |
| `boot.img` | 同内核，新驱动（音频/相机/Wi-Fi/充电等）不加载 | 停在开机动画，缩小到"基础系统" |
| `diag-nolayer.img` | 裸内核，无模块层 | 到 first-stage init 后约 15 秒重启；只停在 logo 说明内核本身没到 |

**(6) 头部细节**

`mkbootimg --header_version 4`，不写 OS version / patch level：原厂 `boot.img` 也没有（在 `init_boot` 里），改了会被 TEE 当成版本变更。

**评价**：这一层把"改内核"变成了"改一个可丢弃的启动镜像"，风险模型从"刷坏分区"降到"重启回原厂"。这是整个项目能高频迭代（71 个 test build）的前提。

### 3.7 可观测性：为"黑屏无 adb"设计

这是最容易被低估、但对 bring-up 最关键的一层：

- **ramoops 预留**：`op13_ramoops=0x240000@0x880000000`，`early_param` 里 `memblock_reserve()`，布局与原厂 DT 的 `qcom,ramoops` 一致；原厂 6.6 内核下次启动能在 `/sys/fs/pstore` 看到。
- **console pin**：`ramoops.console_pin=98304`，ring 满后回绕到 96 KB 处而不是 0，启动开头（内核 ~37 KB + first stage + 批量加载开头）永远保留；原厂内核仍按原 header 解析成"ring(旧)+固定头+ring(新)"。
- **loglevel=7**：bootloader 传的是 6，KERN_INFO 进不了 console。
- **`op13_deadline=60`**：60 秒没 zygote，打印本次启动所有 error、所有 D 状态任务、init/insmod/k618 的栈、所有 CPU backtrace；每 60 秒重复，共 6 次，最新的一份在 ring 末尾。**不 panic**——panic 会停 CPU，watchdog 复位又把日志弄丢。
- **`op13_hold_reboot=1`**：重启被"扣住"（调用者睡死），因为该机冷重启丢 RAM；按键复位才保留日志。
- **BPF 失败报告**：`BpfLoad` 进程的失败调用和 verifier 末尾 2 KB 写进 kernel log（Android 只写 logd，启动失败的机器看不到）。这是为了定位 `oplus-netd.o` 加载失败导致 netd 永久等待（test-43）。
- **外来模块消息限流**：6.6 的 `.ko` 每次启动被重试，1,700 行把前 2.7 秒的日志挤出 256 KB ring；改成前 20 次具名、之后每 500 次一行。

### 3.8 CI：每次 push 都是一次实验

- `ubuntu-24.04`，340 分钟超时，ccache 9G，warm cache 约 35 分钟；
- LLVM 22 从 apt.llvm.org；pahole 1.30（1.25 的 BTF 会被 6.18 的 `resolve_btfids` 拒绝）；Rust 1.91.1；bindgen 0.72.1；
- 每个阶段 `continue-on-error`，最后统一收 `dist/`（Image、.config、Module.symvers、各层 .ko、全部日志、layer 列表）；
- `paths-ignore`：只改文档不构建。

---

## 4. 方法的核心：约束 → 设计

这张表比"六层"更能说明方法为什么长这样。

| 约束（来自设备/生态） | 设计响应 | 代价/副作用 |
|---|---|---|
| 6.6 的 .ko 在 6.18 不能加载 | 700+ 驱动全部源码重建 | 工程量最大，必须自动化 |
| 不能改 vendor_boot / init_boot / vendor_dlkm | 模块层打进内置 initramfs，`initramfs_last` 后解包覆盖 `/lib/modules` | Image 变大；依赖对 initramfs 合并顺序的私有修改 |
| 不想刷分区、要可回滚 | 只 `fastboot boot` | 不能日常长期使用；每次重启回原厂 |
| 原厂 DT 在 vendor_boot，无法重编 | DT 不动，内核侧容错（thermal/of_match_bus/cells/of_iommu） | 受原厂 DT 约束；怪癖要逐条打补丁 |
| first-stage init 遇首个 insmod 失败即终止 | `op13_modload_tolerate=1` | 会掩盖缺模块，只能 bring-up 用 |
| 模块 init 崩溃会拖死内核 | `k618_load` 子进程 `UMH_WAIT_PROC` | 加载变慢、串行 |
| 冷重启丢 RAM | ramoops + `console_pin` + `hold_reboot` + 按键复位 | 行为反直觉，必须文档化 |
| pstore ring 覆盖启动开头 | 固定前 96 KB + `loglevel=7` | 可用 ring 变小 |
| modpost 一处错误停整批 | 错误归属 + 丢弃闭包 + 10 轮 + 兜底 | 静默缺功能，靠 failed.txt 管理 |
| 700 模块无法手写清单 | 解析 Bazel/Starlark | 依赖厂商 Bazel 结构，解析器要维护 |
| 6.6 源码跨 3 个 LTS | 规则库 sweep + 两趟源树 | 只覆盖编译期 |
| 模块符号版本必须匹配 | CRC 构建期闸门 | 只允许丢新驱动 |
| 无法判断故障层 | 三镜像二分 | 构建/测试成本翻倍 |

**一句话**：这个项目的每一个"怪设计"，都是某个具体约束逼出来的；没有为了架构而架构。

---

## 5. 案例复盘：方法如何落地

### 5.1 GPU：配置级修复

- 症状：黑截图、Telegram/AOD 花屏（ColorOS 17）。
- 根因：OnePlus 15 的 `sun_perf_gpuconf` 开了 `QCOM_KGSL_USE_SHMEM`（+`PROCESS_RECLAIM`），GPU buffer 走 shmem，被记到申请进程的 memcg；ColorOS 的 per-app 限额拒绝 6–18 MB 的 Vulkan image。
- 修复：用 OP13 自己的 gpuconf 把这两个选项关掉，KGSL 走自己的 page pool。
- 启示：**同一个 SoC 平台的配置不能直接复用**，机型差异会以"内存限额"这种间接方式爆出来。

### 5.2 调度器组：结构体布局一致性

- 症状：调度相关功能异常/不稳定。
- 根因：`sched_assist` 的 per-task struct 在两棵源树里布局不同，混用会按错误偏移读写。
- 修复：整组模块强制同源，`build_vendor.sh` 里显式决策。
- 启示：**跨源树混编最大的风险不是编译错误，而是"编译通过但结构体布局不一致"**。这类问题只能靠源码级约束，不能靠运行日志事后发现。

### 5.3 cnss2：异步 probe 死锁

- 症状：first stage 卡死，CPU 在 `cnss_pci_init -> pci_unregister_driver -> async_synchronize_full`。
- 根因：`driver_async_probe=...` 让 cnss2 的 probe 在后台跑；没有芯片时它在自己的异步 probe 里 `pci_unregister_driver()`，而 `driver_detach()` 会等所有后台 probe（包括自己）→ 永久等待。
- 修复：`SYNC = {"cnss2"}`，这个模块不开 async_probe。
- 启示：**"给所有驱动开 async_probe"这种一刀切策略，会被个别驱动的生命周期语义反噬**；必须有 per-module 例外表。

### 5.4 zram vs hybridswap zram：资源类名先到先得

- 症状：ColorOS 没有 hybridswap。
- 根因：两者注册同一个 zram-control class / CPU hotplug state，先加载的赢；原厂顺序是 hybridswap 先，我们的批量加载器默认内核 zram 先。
- 修复：`AFTER = {"zram": "oplus_bsp_hybridswap_zram"}`。
- 启示：**模块加载顺序是 ABI 的一部分**，不能只按依赖拓扑排。

### 5.5 qcom-dload-mode：为了日志而丢弃模块

- 症状：带全量驱动的镜像复位后 ramoops 日志丢失，不带模块的镜像反而保留。
- 根因：`qcom-dload-mode` 让复位走 crash-dump 路径，RAM 不保留。
- 修复：直接从镜像里删掉这个模块。
- 启示：**bring-up 阶段，"可观测性"可以优先于"功能完整性"**。

---

## 6. 方法的原则抽象

1. **规格来自设备，不来自移植者**：模块清单 = 原厂 `*.load`；配置 = 原厂 `.bzl`/`gpuconf`/`oplus-features.config`；DT = 原厂 `vendor_boot`。移植者的任务是"满足规格"，不是"重新设计"。
2. **基座与厂商代码分离**：GKI 只加兼容垫片；厂商代码全部外部模块；不做全树 merge。换来的是可升级、可回滚、问题边界清晰。
3. **构建系统即移植工具链**：Starlark 求值、Kconfig fragment 注入、每模块 Kbuild 生成、依赖拓扑并行——把"手工移植"变成"可重复流水线"。
4. **失败必须可归属、可降级**：错误 → 模块归属 → 丢弃闭包 → 重试；镜像按重要性分级（full/boot/diag）。
5. **可观测性是一等公民**：在"黑屏、无 adb、重启丢日志"的最坏情况下，日志是唯一调试接口；这套设施是 71 轮迭代的前提。

---

## 7. 局限与风险

1. **规则库是文本级的，不是语义级的**。正则替换能过编译，但管不了类型语义、锁语义、生命周期。项目里多次出现"编译通过、运行崩"（cnss2、NAPI、of_iommu），说明 sweep 只解决一半问题，另一半靠日志闭环。
2. **依赖未公开源码**。README 明确说 display 需要 "OnePlus' unpublished display extension"；这类依赖让项目无法完全自包含，也无法保证未来可重建。
3. **配置与代码强耦合**。`soc_autoconf()` 把 SoC 配置当强制包含头，选项一变结构体布局就变；作者自己记录了多次因此失败（tmecom 导致 securemsm 链接失败）。
4. **"丢弃闭包"会静默缺功能**。`failed.txt` + README 的 known issues 不是门禁；一个模块被丢，可能几周后才发现。
5. **没有自动化功能回归**。验证是"能启动 + 人工抽查"，没有性能、功耗、CTS、长时间稳定性基线。"No bugs reported" ≠ 无 bug。
6. **不可上游**。所有补丁都是 `op13:` 前缀的私有垫片；6.18.x 小版本升级都可能要重跑整套，6.19 更是重做。
7. **bring-up 开关不能量产**。`modload_tolerate`（对 init 撒谎）、`hold_reboot`（重启不动）都是调试设施，日常使用不可接受。

---

## 8. 对 PJA110（SM8550）的映射

### 8.1 最重要的发现

这个项目的 `ref_8550` 就是 **JiaqiLi404/android_kernel_618_for_sm8550**（小米 13 Pro，SM8550/kalama）——**和 PJA110 同平台**。OP13 的 `fetch.sh` 把它按 commit `c3956156...` 固定，并直接复用它的：

- `patches/soc-sm8550.patch`（6.12→6.18 的 SoC 集成，含 kalama）；
- `k618_fix618.py`、`k618_soc_kbuild.py`、`k618_kconfig_fix.py`、`k618_stage_crc.py`、`k618_ports.py`；
- boot image 方法（`k618_bootimg.sh`、`k618_irbuild.sh`）。

也就是说，**SM8550 已经有一条被验证过的 6.18 路径**，比你现在方案里引用的 hushangda SM8350 venus 更贴近。PJA110 不必从 5.15 BSP 重新发明。

### 8.2 可以直接借的

1. `initramfs_last` + 内置模块层（不改 vendor_boot，`fastboot boot`）；
2. `k618_load` 子进程加载器 + `mklists.py` 的顺序编排；
3. 以原厂 `*.load` 为规格的模块选择（你的 391 个 .ko 分类表可以直接喂进去）；
4. `bzl_eval.py` 的 Bazel/Starlark 求值（如果 OnePlus kalama 树也是 Bazel 构建）；
5. CRC 闸门 + 三镜像二分；
6. ramoops 可观测性套件（`op13_ramoops`、`console_pin`、`deadline`、`hold_reboot`）；
7. 规则库（`k618_fix618.py` + `vendor_fix618.py`），但要从 5.15 起点扩展。

### 8.3 必须替换的

- SoC 源：SM8850 树不能用于 SM8550，要换 kalama 对应的 OnePlus/Qualcomm 树；
- display：OP13 的未公开扩展不可用，PJA110 只能走原厂 5.15 显示驱动 + 6.18 DRM API 适配，难度更高；
- vendor/oplus：小米 13 Pro 的树没有 OnePlus 的 `vendor/oplus`，这部分要单独移植。

### 8.4 一个方案冲突，必须指出

你的 `PJA110_6.18_移植流程方案.md` 写的是 **BSP-first**："以 OnePlus kalama 5.15 BSP 为骨架，覆盖 ACK 6.18 核心目录"。

这个 OP13 项目用 191 次提交证明的恰恰是相反路径：**GKI-first**——保留 ACK 6.18 作基座，厂商代码全部外部模块化，API 差异用规则库吸收。

对 5.15→6.18（跨 3 个 LTS）来说，整树覆盖的风险比 6.6→6.18 大得多：5.15 的 sched/mm/block/driver-core 与 6.18 的 EEVDF、vendor hooks、GKI ABI 全面冲突，而且要同时维护两套 core。**我的判断是：PJA110 应改成 GKI-first，用同平台的 `ref_8550` 当基座，把 5.15 厂商驱动当"待适配的外部模块源"**。这不是小修，是路线调整；需要你确认后再动方案文档。

---

## 9. 结论汇总（按优先级）

**【P0｜方法本质】**
这不是内核升级，是"ACK 当宿主 + 700 驱动全模块化 + initramfs 注入 + 只 fastboot boot"。真正的护城河是三件事：原厂清单当规格、API 差异规则化、可观测性闭环。

**【P0｜最该抄的三样】**
① `initramfs_last` 内置模块层；② `k618_load` 子进程加载 + 顺序编排；③ ramoops 可观测性套件（pin/deadline/hold）。

**【P1｜对 PJA110 的直接影响】**
同平台的 `JiaqiLi404/android_kernel_618_for_sm8550` 已被本项目验证并固定 commit，应作为基座；你的 BSP-first 方案建议改为 GKI-first，否则 5.15 core 与 6.18 的冲突成本会远超收益。

**【P1｜不要照搬的】**
SM8850 的 SoC 树、OP13 的 display 扩展、`modload_tolerate`/`hold_reboot` 这类 bring-up 开关（不能进日常镜像）。

**【P2｜风险】**
规则库只解决编译期；配置强耦合；丢弃闭包会静默缺功能；无自动化功能回归；不可上游，内核小版本升级要重跑整套。
