#!/system/bin/sh
K=/data/local/tmp/ksud-miro
echo "=== 当前 dmesg 里的 ksu 相关（全部）==="
dmesg 2>/dev/null | grep -iE 'ksu|kernelsu|manager|appid' | tail -20
echo
echo "=== 跑 post-fs-data ==="
$K post-fs-data
echo "pfd_rc=$?"
echo
echo "=== 跑 services ==="
$K services
echo "svc_rc=$?"
echo
echo "=== 再查 dmesg ==="
dmesg 2>/dev/null | grep -iE 'ksu|manager|appid' | tail -20
echo
echo "=== 已安装的管理器包与路径 ==="
pm path me.weishu.kernelsu
echo
echo "=== debug set-manager 试试 ==="
$K debug set-manager
echo "sm_rc=$?"
dmesg 2>/dev/null | grep -i 'manager' | tail -5
