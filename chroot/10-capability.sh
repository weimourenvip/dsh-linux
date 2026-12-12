#!/bin/bash
# 钩子：能力层（cap）、权限门禁、硬件深度工具
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- 硬件深度工具"
for p in msr-tools i2c-tools gpiod dmidecode devmem2 pciutils usbutils lm-sensors smartmontools nvme-cli; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" \
    && echo "    已有 $p" \
    || { apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    跳过 $p"; }
done

echo "--- 安装 cap"
install -m 755 "$VM/cap" /usr/local/bin/cap

echo "--- 档位文件（默认 normal）"
mkdir -p /etc/mylinux /var/log
[ -f /etc/mylinux/mode ] || echo normal > /etc/mylinux/mode
chmod 644 /etc/mylinux/mode
touch /var/log/mylinux-audit.log
chmod 640 /var/log/mylinux-audit.log

echo "--- dsh 的精简 sudo 白名单（只允许 cap）"
install -m 440 "$VM/mylinux-sudoers-dsh" /etc/sudoers.d/50-mylinux-dsh

echo "--- dsh 加入 kvm 组（让 AI 能起虚拟机）"
usermod -aG kvm dsh 2>/dev/null || true
id dsh | tr " " "\n" | grep -c kvm >/dev/null && echo "    已加入 kvm 组" || echo "    加入失败"

echo "--- 钩子 10 完成"
