#!/system/bin/sh
BB=/data/adb/ksu/bin/busybox
echo "=== busybox 是否存在 ==="
ls -l "$BB" 2>&1
echo
echo "=== 相关 applet ==="
su -c "$BB --list" 2>/dev/null | grep -xE 'setuidgid|chpst|setsid|su|setpriv|runuser|sudo'
echo "(空 = 都没有)"
echo
echo "=== chroot / nsenter 的能力 ==="
chroot --help 2>&1 | head -3
echo "---"
nsenter --help 2>&1 | head -6
