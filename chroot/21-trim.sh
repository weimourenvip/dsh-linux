#!/bin/bash
# 钩子：首次启动精简 + BIOS 工具（efibootmgr / mokutil）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- BIOS 工具"
for p in efibootmgr mokutil; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" \
    && echo "    已有 $p" \
    || { apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    跳过 $p"; }
done

echo "--- 首启精简"
install -m 755 "$VM/mylinux-trim" /usr/local/bin/mylinux-trim
install -m 644 "$VM/mylinux-firstboot-trim.service" /etc/systemd/system/mylinux-firstboot-trim.service
systemctl enable mylinux-firstboot-trim.service >/dev/null 2>&1 && echo "    已启用 mylinux-firstboot-trim"

echo "--- 钩子 21 完成"
