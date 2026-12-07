# API 适配规则（5.15 → 6.18）

原则：**先编一遍拿错误聚类，再写规则**；每条规则必须幂等、带计数断言、排除注释/字符串，并注明对应的内核版本变更。不要预先臆造。

## 第一层：5.15 → 6.6

| 变更 | 旧 | 新 | 备注 |
|---|---|---|---|
| mmap 锁 | `mmap_sem` / `down_read(&mm->mmap_sem)` | `mmap_lock` / `mmap_read_lock(mm)` | 5.8 起 |
| 高mem映射 | `kmap_atomic()` / `kmap()` | `kmap_local_page()` / `kmap_local()` | 5.11 起 |
| iov_iter | `iov_iter_advance` 旧签名、`ITER_IOVEC` | 新 `iov_iter` API | 逐处核对 |
| proc 操作 | `struct file_operations` 用于 proc | `struct proc_ops` | 5.6 起 |
| 定时器 | `init_timer()` | `timer_setup()` | 4.15 起，5.15 仍有旧用法 |
| 平台 remove | `int (*remove)(...)` | `void (*remove)(...)` | 6.11 才 void；6.6 仍是 int，规则可留到第二层 |
| 字符串 | `strlcpy()` / `strlcat()` | `strscpy()` / `strscpy_pad()` | 5.19 起 |
| PWM | `pwm_apply_state()` | `pwm_apply_might_sleep()` | 6.8 起 |
| unaligned | `<asm/unaligned.h>` | `<linux/unaligned.h>` | 6.12 起 |
| fd | `struct fd` 直接取 `fd.file` | `fd_file(fd)` | 6.1 起 |
| bin_attribute | 非 const `struct bin_attribute` | `const struct bin_attribute` | 6.4 起 |

## 第二层：6.6 → 6.18（OP13 已验证的高频项）

| 变更 | 旧 | 新 | 备注 |
|---|---|---|---|
| platform remove | `int remove` | `void remove` | 6.11 起 |
| kthread | `kthread_run_worker` | 新 worker API | 逐处核对 |
| dma-fence | 旧 `dma_fence_ops` 回调 | 新签名 | 6.8 起 |
| zcomp | `zcomp` | `acomp` | 6.8 起 |
| WALT task data | 旧 `task_struct` 字段 | 6.18 sched 字段 | 与 sched_assist 同源 |
| EEVDF | CFS 字段 | EEVDF 字段 | 6.6 起 |
| thermal hook | 旧 vendor hook | `android_vh_thermal_pm_notify_suspend` | 6.12 起 |
| creds hook | 无 | `android_rvh_commit_creds` | 6.18 ACK 已删，需补回 |
| NAPI | `netif_napi_del` 直接调用 | 先判 `napi->dev` | 6.18 取锁会 NULL deref |
| of_match_bus | 默认 bus | 需 `#address-cells` | 6.18 变严 |
| of_iommu | 不可翻译条目继续 | 终止该 region | 6.18 变严 |

## 规则工程

- 幂等：重复执行不改变结果；每条规则 `assert count` 预期命中数。
- 预筛：`required_literal()` 先判断文件是否含关键字，避免正则跑满全树。
- 并行：按文件并行，单文件内顺序执行。
- 记录：每条规则写入 `docs/adaptation-log.md` 的“修法”列，并注明内核版本。
- 不修：注释、字符串、`#if 0`、第三方二进制头文件。
