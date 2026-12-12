#!/bin/bash
# 钩子：AI 工具集（硬件 / 虚拟机 / 自检）与 agent 说明
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- 装虚拟化与硬件诊断工具"
for p in qemu-system-x86 qemu-utils pciutils usbutils lm-sensors nvme-cli smartmontools msr-tools i2c-tools gpiod dmidecode; do
  if dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"; then
    echo "    已有 $p"
  else
    apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    跳过 $p"
  fi
done

echo "--- 安装工具脚本"
for f in hw vm-new vm-list vm-stop mylinux-selftest svc proc log pkg disk netdiag base-upgrade; do
  [ -f "$VM/$f" ] && install -m 755 "$VM/$f" "/usr/local/bin/$f"
done

echo "--- 安装 agent 说明（AGENTS.md）"
mkdir -p /home/demo/work
for d in /root /home/demo /home/demo/work; do
  [ -d "$d" ] && cp -f "$VM/AGENTS.md" "$d/AGENTS.md"
done
chown demo:demo /home/demo/AGENTS.md /home/demo/work/AGENTS.md 2>/dev/null || true

echo "--- 虚拟机目录"
mkdir -p /var/lib/mylinux/vms
chmod 755 /var/lib/mylinux/vms

echo "--- 钩子 09 完成"
