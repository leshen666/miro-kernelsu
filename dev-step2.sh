#!/system/bin/sh
echo "=== /data/adb/ksud ==="
ls -l /data/adb/ksud 2>&1
echo "=== /data/adb/ksu 全貌 ==="
ls -laR /data/adb/ksu 2>&1 | head -40
echo "=== 通过符号链接执行 ==="
/data/adb/ksu/bin/ksud --version 2>&1
echo "rc=$?"
echo "=== 模块当前是否已加载 ==="
grep kernelsu /proc/modules 2>&1
echo "=== 再试 load（不带 allow-shell）==="
/data/local/tmp/ksud-miro late-load --kmi android15-6.6
echo "load_rc=$?"
grep kernelsu /proc/modules 2>&1
echo "=== dmesg 尾部 ==="
dmesg 2>&1 | grep -iE 'kernelsu|ksud|module' | tail -15
