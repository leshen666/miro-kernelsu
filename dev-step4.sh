#!/system/bin/sh
echo "enforce_before=$(getenforce)"
echo "uid=$(id -u)"
echo "=== load 1 ==="
/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell
echo "load1_rc=$?"
echo "=== load 2 ==="
/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell
echo "load2_rc=$?"
echo "=== module ==="
grep kernelsu /proc/modules 2>&1
echo "enforce_after=$(getenforce)"
echo "=== ksu bin ==="
ls -l /data/adb/ksu/bin 2>&1
echo "=== su 位置 ==="
ls -l /system/bin/su 2>&1
ls -l /data/adb/ksu/bin/su 2>&1
echo "=== dmesg 尾部 ==="
dmesg 2>&1 | grep -i kernelsu | tail -6
