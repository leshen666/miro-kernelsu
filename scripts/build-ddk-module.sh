#!/usr/bin/env bash
# 在 DDK 镜像里把 KernelSU 编成外部内核模块。运行于容器内。
#
#   $1  KernelSU 检出目录
#
# 环境变量:
#   KERNEL_RELEASE   模块 vermagic 里必须声明的精确 UTS release
#
# 三条硬约束（来自 KernelSU late-load 的加载契约）:
#   1. vermagic 必须等于 "<KERNEL_RELEASE> SMP preempt mod_unload modversions aarch64"
#   2. __versions 段必须存在且长度为 0
#   3. 符号保持未定义，由 ksud 在加载前用 /proc/kallsyms 解析
#
# 第 2/3 条是同一条：DDK 镜像自带 Module.symvers，里面是它自己那棵树的 CRC。
# modpost 会用那些 CRC 生成 __versions，而那不是目标内核的 —— 非空的 __versions
# 会让内核拒绝重定位，模块以"半加载"状态留在列表里（基址 0、无 /sys/module 条目），
# 随后把内核拖崩。清空 Module.symvers 是这条流程的关键一步，不是可选优化。

set -eu

kernelsu=$1

# 挂载进来的树属主 uid 和容器内不同，不声明 safe.directory 时 Kbuild 拿不到
# KSU_GIT_VERSION。
git config --global --add safe.directory "$kernelsu"

if [ -z "${KDIR:-}" ]; then
	echo "ERROR: KDIR 未设置 —— DDK 镜像应当导出内核构建目录" >&2
	echo "       当前 env 里含 KDIR 的项:" >&2
	env | grep -i -E 'kdir|ddk|kernel' >&2 || true
	exit 1
fi

echo "KDIR = $KDIR"

old=$(cat "$KDIR/include/config/kernel.release")
echo "kernel release: $old -> $KERNEL_RELEASE"

# DDK 镜像带着自己的 release 串，而目标的 CONFIG_MODULE_FORCE_LOAD=n，
# 所以必须让模块声明目标内核的精确 release。
sed -i "s|$old|$KERNEL_RELEASE|g" "$KDIR/include/generated/utsrelease.h"
printf '%s\n' "$KERNEL_RELEASE" > "$KDIR/include/config/kernel.release"

# 见文件头第 2/3 条。这一行决定了模块能不能加载。
: > "$KDIR/Module.symvers"
echo "Module.symvers 已清空"

cd "$kernelsu/kernel"
make clean >/dev/null 2>&1 || true

# CONFIG_KSU=m 是 make 变量也是环境变量，导出即可。
# 不设置 KSU_MANAGER_PACKAGE / KSU_EXPECTED_* —— 保持 KernelSU 的默认值，
# 也就是官方 manager（me.weishu.kernelsu）的包名与证书。
env CONFIG_KSU=m KBUILD_MODPOST_WARN=1 CC=clang make -j"$(nproc)"
