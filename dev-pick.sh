#!/system/bin/sh
BB=/data/adb/ksu/bin/busybox
echo "=== 几个 App 的 uid ==="
for p in me.weishu.kernelsu com.android.settings com.miui.securitycenter com.android.chrome com.tencent.mm; do
  line=$(pm list packages -U 2>/dev/null | grep "package:$p ")
  if [ -n "$line" ]; then echo "$p -> $line"; fi
done
echo
echo "=== setpriv 用法确认 ==="
su -c "$BB setpriv --help" 2>&1 | head -12
