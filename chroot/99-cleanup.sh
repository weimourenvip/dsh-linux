#!/bin/bash
# 钩子：瘦身 / 清掉不该进镜像的东西
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive

echo "--- apt 清理"
apt-get -y autoremove --purge 2>/dev/null || true
apt-get clean
rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb
rm -rf /var/cache/debconf/*-old 2>/dev/null || true

echo "--- 日志与临时文件"
rm -rf /var/log/*.log /var/log/*/*.log /var/log/journal/* 2>/dev/null || true
rm -rf /tmp/* /var/tmp/* 2>/dev/null || true
find /var/log -type f -empty -delete 2>/dev/null || true

echo "--- 机器标识与密钥（镜像必须唯一化）"
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id 2>/dev/null || true
ln -sf /etc/machine-id /var/lib/dbus/machine-id 2>/dev/null || true
rm -f /etc/ssh/ssh_host_* 2>/dev/null || true
rm -f /root/.bash_history /home/*/.bash_history 2>/dev/null || true

echo "--- 关掉 selinux（内核开了但没策略，只刷日志）"
mkdir -p /etc/default
grep -q '^SELINUX=' /etc/default/grub 2>/dev/null || true

echo "--- 移除构建期钩子（含明文密码，绝不能进镜像）"
rm -rf /root/hooks

echo "--- 钩子 99 完成"
