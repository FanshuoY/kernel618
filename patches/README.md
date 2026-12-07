# patches

| 文件 | 来源 | 目标 | SHA256 |
|---|---|---|---|
| `soc-sm8550.patch` | `JiaqiLi404/android_kernel_618_for_sm8550` @ `c3956156ce7c4193c451dfda531fad72d35bfebb`，路径 `patches/soc-sm8550.patch` | `OnePlusOSS/android_kernel_oneplus_sm8850` @ `fc30e54174d254ff7f33622a9278e4435f6718d2` | `b4d31f36754a27a8532117dcd092d00dac3eb8dc01a287dffc2b1c0f08fd2134` |

- 该 patch 把 SM8850 的 SoC 支持改成 kalama（SM8550）。
- `scripts/fetch.sh` 拉取 `ref_8550` 后，会应用它自己的 `ref_8550/patches/soc-sm8550.patch`，并校验目标 tree 必须是 `3ddaf72a978d520b5ce6aa5e25d5a21d13f9787f`。
- 根目录这份是同一文件的副本，方便审阅；不要手改。
