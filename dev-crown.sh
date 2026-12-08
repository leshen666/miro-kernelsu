#!/system/bin/sh
echo "=== printk 等级 ==="
cat /proc/sys/kernel/printk 2>&1
echo
echo "=== packages.list 现状 ==="
stat -c '%n size=%s mtime=%y' /data/system/packages.list 2>&1
echo
echo "=== 用 rename 触发 FS_MOVE（不动内容，只换个 inode）==="
cp /data/system/packages.list /data/local/tmp/pl.bak 2>&1 && echo "备份 OK"
cp /data/system/packages.list /data/system/packages.list.khl 2>&1 && echo "拷贝 OK"
mv /data/system/packages.list.khl /data/system/packages.list 2>&1 && echo "rename OK"
rm -f /data/system/packages.list.khl
stat -c '%n size=%s mtime=%y' /data/system/packages.list 2>&1
echo
echo "=== dmesg 最近 25 行（KernelSU 相关）==="
dmesg 2>/dev/null | grep -iE 'kernelsu|throne|packages.list|manager' | tail -25
