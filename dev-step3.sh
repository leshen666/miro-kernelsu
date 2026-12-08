#!/system/bin/sh
echo "=== 1. 卸载模块 ==="
/data/local/tmp/ksud-miro unload
echo "unload_rc=$?"
grep kernelsu /proc/modules 2>&1
echo "=== 2. 带 allow-shell 重载 ==="
/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell
echo "load_rc=$?"
grep kernelsu /proc/modules 2>&1
echo "=== 3. 建 su 入口 ==="
ln -sf /data/adb/ksud /data/adb/ksu/bin/su
ln -sf /data/adb/ksud /data/local/tmp/su
ls -l /data/adb/ksu/bin/su /data/local/tmp/su 2>&1
echo "=== 4. 以 root 身份调 su ==="
/data/adb/ksu/bin/su -c id 2>&1
echo "su_root_rc=$?"
echo "=== 5. dmesg ==="
dmesg 2>&1 | grep -iE 'kernelsu' | tail -8
