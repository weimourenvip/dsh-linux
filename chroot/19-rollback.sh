#!/bin/bash
# 钩子：远程刷机 + 回滚支持（快照 / 回滚 initramfs / GRUB 菜单项）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- 运行时工具（mksquashfs / zstd / cpio）"
for p in squashfs-tools zstd cpio; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" \
    && echo "    已有 $p" \
    || { apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    跳过 $p"; }
done
mksquashfs -version 2>/dev/null | head -n1 | sed "s/^/    /"

echo "--- 脚本"
install -m 755 "$VM/base-upgrade"              /usr/local/bin/base-upgrade
install -m 755 "$VM/base-rollback"             /usr/local/bin/base-rollback
install -m 755 "$VM/mylinux-squashfs-initrd"   /usr/local/bin/mylinux-squashfs-initrd
mkdir -p /usr/local/lib/mylinux
if [ -f /root/hooks/live/init ]; then
  install -m 755 /root/hooks/live/init /usr/local/lib/mylinux/init-squashfs
  echo "    回滚 init 已安装"
else
  echo "    [WARN] 没找到 /root/hooks/live/init，回滚启动将不可用"
fi

echo "--- GRUB 回滚菜单项"
install -m 755 /root/hooks/installer/40_mylinux_rollback /etc/grub.d/40_mylinux_rollback
echo "    已安装 /etc/grub.d/40_mylinux_rollback（快照不存在时不产生菜单项）"

echo "--- 钩子 19 完成"
