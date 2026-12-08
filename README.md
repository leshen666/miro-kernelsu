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

## 拿到之后（2026-12-08 本机实测通过）

```powershell
$adb = 'C:\platform-tools\adb.exe'
$S  = 'd6bc2392'

# 1. 推 ksud
& $adb -s $S push ksud-miro /data/local/tmp/ksud-miro
& $adb -s $S shell 'chmod 755 /data/local/tmp/ksud-miro'

# 2. 用 khleak 拿 root
& $adb -s $S shell '/data/local/tmp/khleak root --daemon'

# 3. 加载 —— 必须带 --kmi 和 --allow-shell，而且必须跑两次
& $adb -s $S shell '/data/local/tmp/khleak su -c "/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell"'
& $adb -s $S shell '/data/local/tmp/khleak su -c "/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell"'

# 4. 判定
& $adb -s $S shell 'grep kernelsu /proc/modules'   # 应有 Live 条目
& $adb -s $S shell 'su -c id'                      # 应为 uid=0 context=u:r:ksu:s0
```

### 五个必须知道的坑（都是实测踩出来的）

| # | 坑 | 说明 |
|---|---|---|
| 1 | **`--kmi android15-6.6` 不能省** | 自动探测在这台机器上失败（ksud 内部 `Parse KMI from modules failed`）。不传时它静默返回 0 但什么都不做 |
| 2 | **必须跑两次** | 第一次是无害 no-op，第二次才真的 `init_module`。两次之间不用重启 |
| 3 | **`--allow-shell` 必须在加载时给** | 模块进内存后补不了。没有它，`adb shell` 拿不到 root，`/system/bin/su` 也不会出现 |
| 4 | **加载成功后 SELinux 立刻回 Enforcing** | 日志 `KernelSU: Permissive SELinux, enforcing`。这是 KSU 主动行为，不是故障；但 khleak 的 `unlabeled` root 会同时失效，所以两次加载要放在同一个 root 会话里 |
| 5 | **不要用 `ksud unload`** | 实测直接崩设备（`Unable to stop service 'zygote_next'`）。要换参数只能重启 |

### 判定标准

**不是** `/sys/module/kernelsu` —— KSU 会把自己从 sysfs 隐藏。正确的三条：

```
grep kernelsu /proc/modules   → kernelsu 192512 0 - Live 0x...
su -c id                      → uid=0(root) context=u:r:ksu:s0
dmesg | grep KernelSU         → registered syscall hook / feature: su_compat / observer init done
```

`context=u:r:ksu:s0` 是关键。看到 `u:object_r:unlabeled:s0` 那是 khleak 的残缺 cred，不是 KSU 的 root。

### 不持久

LKM 不跨重启，每次开机都要重跑第 2、3 步。`/data/adb/ksu` 那套用户态是持久的，不用重装。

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

## 每次重启后（一键脚本）

windows\ 下两个文件，拷到任意位置都能用（脚本会自动找 ksud-miro 和 khleak）：

| 文件 | 用途 |
| --- | --- |
| Reload-KernelSU.bat | 双击运行 |
| Reload-KernelSU.ps1 | 实际逻辑，也可直接跑 |

`powershell
.\Reload-KernelSU.bat                 # USB 连接
.\Reload-KernelSU.ps1 -Pair           # 首次无线配对（只需一次）
.\Reload-KernelSU.ps1 -Wireless       # 之后每次走 Wi-Fi
`

脚本会做：找设备 -> 校验内核 -> 推文件 -> khleak 提权 -> late-load 两次 -> 验证 su。

退出码含义：

| 码 | 含义 | 怎么办 |
| --- | --- | --- |
| 0 | 成功 | — |
| 1 | 环境问题（缺 adb/ksud/khleak） | 看提示补文件 |
| 2 | 没找到设备 | 插线或 -Wireless |
| 3 | khleak 进入 parked | **硬重启手机**，再跑一次 |
| 4 | khleak 没命中 | 直接重跑，多试几次 |
| 5 | 模块没加载 | 重跑一次 |
| 6 | su 不可用 | 重跑；仍不行需装 Manager APK |

> 脚本里有内核逐字校验：系统 OTA 后内核变了会直接拒绝，而不是产出一个到设备上才崩的加载。
