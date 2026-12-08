# miro-kernelsu

为 **Redmi K80 Pro（`miro`）** 构建可以被 `ksud late-load` 加载的 KernelSU 内核模块，以及把该模块内嵌进去的 `ksud`。

| 项 | 值 |
|---|---|
| 设备 | Redmi K80 Pro（`miro`，24122RKC7C） |
| 内核 | `6.6.118-android15-8-gf72a02f47f4b-abogki551678766-4k` |
| KMI | `android15-6.6` |
| DDK 镜像 | `ghcr.io/ylarod/ddk-min:android15-6.6-20260313` |

## 为什么需要自己编

社区能直接下载的 `lkm-aarch64-android15-6.6_kernelsu.ko`（来自 tiann/KernelSU release）在这台机器上会**半加载**：

```
kernelsu 180224 0 - Live 0x0000000000000000 (O)
```

基址为 0、`/sys/module/kernelsu` 不存在。原因是它的 `__versions` 段带着 6.6.127 那棵树的符号 CRC，而 `CONFIG_MODVERSIONS=y` 的内核会逐符号比对。丢弃过程没有干净回滚，把内核留在了坏状态，随后 panic。

KernelSU 的 `late-load` 用的是**手动重定位加载器**：它把模块里 `SHN_UNDEF` 的符号用 `/proc/kallsyms` 的绝对地址填好、改写成 `SHN_ABS`，再调 `init_module`。这条路要求 **`__versions` 段长度为 0**，符号全部未定义。所以正确的做法不是"找到匹配的符号表"，而是"清空符号表"。

另外 `ksud late-load` 加载的是**编译期内嵌**的 `userspace/ksud/bin/aarch64/<kmi>_kernelsu.ko`，不接受外部文件。所以模块和 ksud 必须一起重编，不能只换模块。

## 两条加载契约

构建过程中会强制校验，任一不过直接失败：

```
vermagic: 6.6.118-android15-8-gf72a02f47f4b-abogki551678766-4k SMP preempt mod_unload modversions aarch64
__versions size: 0
```

## 怎么跑

1. 到 **Actions** 页，选左侧 `build kernelsu for miro`，点 **Run workflow**
2. `kernel_release` 用默认值即可（已经填好本机的精确内核串）
3. 等 15–25 分钟
4. 从 **Artifacts** 下载 `miro-kernelsu.zip`

产物：

| 文件 | 用途 |
|---|---|
| `ksud-miro` | 推到设备上执行，加载内嵌的模块 |
| `kernelsu-miro.ko` | 模块本体，仅供审计/备用（实际加载的是 ksud 内嵌那份） |
| `SHA256SUMS` | 校验 |

## 拿到之后

```powershell
$adb = 'C:\platform-tools\adb.exe'
$S  = 'd6bc2392'

# 1. 用 khleak 拿 root 并确认 SELinux 是 Permissive
& $adb -s $S shell '/data/local/tmp/khleak root --daemon'
& $adb -s $S shell '/data/local/tmp/khleak su -c getenforce'      # 必须是 Permissive

# 2. 推 ksud
& $adb -s $S push ksud-miro /data/local/tmp/ksud
& $adb -s $S shell 'chmod 755 /data/local/tmp/ksud'

# 3. 加载
& $adb -s $S shell '/data/local/tmp/khleak su -c "/data/local/tmp/ksud late-load > /data/local/tmp/ksud.log 2>&1"'
& $adb -s $S shell 'cat /data/local/tmp/ksud.log'

# 4. 判定（只有这一条算数）
& $adb -s $S shell 'ls -d /sys/module/kernelsu && echo LOADED'
& $adb -s $S shell 'su -c id'
```

**判定标准只有一个：`/sys/module/kernelsu` 存在。** `/proc/modules` 里有条目但 sysfs 没有，就是半加载（本次已踩过）。

## 失败怎么办

| 现象 | 含义 |
|---|---|
| `vermagic 不匹配` | `kernel_release` 输入值不对，或系统 OTA 后内核变了，重跑并改输入 |
| `__versions 非空` | `scripts/build-ddk-module.sh` 里 `: > "$KDIR/Module.symvers"` 没生效 |
| 构建成功但设备上 `late-load` 无声退出 | ksud 可能被 seccomp 杀掉；改用 khleak 的 root 直连，或自己写 loader |
| 加载后基址仍为 0 | 模块与内核符号对不上；需要按实际报错逐个处理 |

失败后**硬重启**清掉半加载残骸，不要在同一 boot 里重试。

## 许可

`scripts/build-ddk-module.sh` 的思路来自 [WitAqua-tools/Root-My-Device-Payloads](https://github.com/WitAqua-tools/Root-My-Device-Payloads)（Apache-2.0）。KernelSU 内核部分 GPL-2.0。本仓库只有构建配置。
