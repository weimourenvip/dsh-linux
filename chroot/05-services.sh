#!/bin/bash
# 钩子：服务与首启行为
set -e
. /root/hooks/env.sh

echo "--- ssh：首次启动自动生成主机密钥，否则 sshd 直接起不来"
mkdir -p /etc/systemd/system/ssh.service.d
cat > /etc/systemd/system/ssh.service.d/10-hostkeys.conf <<'EOF'
[Service]
ExecStartPre=
ExecStartPre=/usr/bin/ssh-keygen -A
EOF

echo "--- 本地逃生控制台 tty2-6（Ctrl+Alt+F2 有 shell）"
for t in 2 3 4 5 6; do
  systemctl enable getty@tty$t >/dev/null 2>&1 && echo "    已启用 getty@tty$t"
done


echo "--- 串口登录（无头机器的救命通道）"
mkdir -p /etc/systemd/system/serial-getty@ttyS0.service.d
cat > /etc/systemd/system/serial-getty@ttyS0.service.d/10-conditional.conf <<'EOF'
[Unit]
# 只有真存在串口硬件时才启动，否则 agetty 会反复失败刷日志
ConditionPathExists=/sys/class/tty/ttyS0/device
EOF
systemctl enable serial-getty@ttyS0.service 2>/dev/null || true
systemctl enable serial-getty@ttyUSB0.service 2>/dev/null || true

echo "--- 无桌面：默认跑多用户 target"
systemctl set-default multi-user.target 2>/dev/null || true

echo "--- 内核参数：打开 IOMMU（直通的前提），关掉没用的 selinux 噪音"
mkdir -p /etc/default/grub.d
cat > /etc/default/grub.d/99-base.cfg <<'EOF'
GRUB_CMDLINE_LINUX_DEFAULT="quiet intel_iommu=on iommu=pt amd_iommu=on"
GRUB_TIMEOUT=15
EOF


echo "--- 无头底座：合盖不挂起（笔记本当服务器）"
install -d -m 755 /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/10-headless-nolid.conf <<'EOF'
# 合盖什么都不做：这台机器可能以合盖状态当服务器跑
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
IdleAction=ignore
EOF
echo "    已写 /etc/systemd/logind.conf.d/10-headless-nolid.conf"

# 第二道保险：屏蔽睡眠目标，任何路径都挂不起来
for t in sleep.target suspend.target hibernate.target hybrid-sleep.target; do
  systemctl mask "$t" >/dev/null 2>&1 && echo "    masked $t"
done

echo "--- 钩子 05 完成"
