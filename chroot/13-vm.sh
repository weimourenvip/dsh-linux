#!/bin/bash
# 钩子：虚拟机管理（qcow2 / OVMF / USB 直通）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- 装 OVMF（客户机 UEFI 启动，Windows 安装必需）"
dpkg-query -W -f='${Status}' ovmf 2>/dev/null | grep -q "install ok installed" \
  && echo "    已有 ovmf" \
  || apt-get install -y --no-install-recommends ovmf >/dev/null 2>&1 && echo "    装上 ovmf"
ls /usr/share/OVMF/ 2>/dev/null | head -n 6

echo "--- 目录"
mkdir -p /var/lib/mylinux/vms /var/lib/mylinux/iso
chmod 755 /var/lib/mylinux /var/lib/mylinux/vms

echo "--- 虚拟机工具"
for f in vm-lib.sh; do install -m 644 "$VM/$f" "/usr/local/lib/mylinux/$f"; done
for f in vm-start vm-stop vm-list vm-install vm-manage; do install -m 755 "$VM/$f" "/usr/local/bin/$f"; done

echo "--- 钩子 13 完成"