#!/system/bin/sh
echo "=== 路径 ==="
for t in setpriv runuser chroot nsenter; do
  if command -v "$t" >/dev/null 2>&1; then echo "$t -> $(command -v $t)"; else echo "$t -> 无"; fi
done
echo
echo "=== toybox applets 里找 setpriv/runuser ==="
toybox 2>/dev/null | tr ' ' '\n' | grep -E '^setpriv$|^runuser$|^id$|^su$'
echo
echo "=== 管理器 uid ==="
dumpsys package me.weishu.kernelsu 2>/dev/null | grep -m1 userId
echo
echo "=== 当前 su 的行为（uid=2000 走 allow_shell，不弹窗）==="
su -c id
