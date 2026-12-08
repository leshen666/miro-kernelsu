#!/system/bin/sh
echo "enforce=$(getenforce)"
ls -ld /data/adb
echo "=== install ==="
/data/local/tmp/ksud-miro install
echo "install_rc=$?"
ls -l /data/adb/ksu/bin 2>&1 | head -10
echo "=== load1 ==="
/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell
echo "load1_rc=$?"
echo "=== load2 ==="
/data/local/tmp/ksud-miro late-load --kmi android15-6.6 --allow-shell
echo "load2_rc=$?"
echo "=== after ==="
grep kernelsu /proc/modules
ls -l /data/adb/ksu/bin 2>&1 | head -10
echo "enforce_after=$(getenforce)"
ls -l /system/bin/su 2>&1
su -c id 2>&1
