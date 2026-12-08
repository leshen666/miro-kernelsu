#!/system/bin/sh
echo "=== 版本核对 ==="
echo "内核可执行的自定义 su 路径指向 /data/adb/ksud"
stat -c '  /data/adb/ksud        size=%s' /data/adb/ksud 2>&1
stat -c '  /data/local/tmp/ksud-miro size=%s' /data/local/tmp/ksud-miro 2>&1
echo
echo "=== 用新版本重装用户态 ==="
/data/local/tmp/ksud-miro install
echo "install_rc=$?"
echo
echo "=== 重装后 ==="
stat -c '  /data/adb/ksud        size=%s' /data/adb/ksud 2>&1
ls /data/adb/ksu/bin 2>&1
