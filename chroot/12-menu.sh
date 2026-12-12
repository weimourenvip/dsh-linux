#!/bin/bash
# 钩子：底座 TUI 菜单（tty1 常驻，不会"消失"）
set -e
. /root/hooks/env.sh
VM=/root/hooks/vm

echo "--- 安装菜单与虚拟机库"
mkdir -p /usr/local/lib/mylinux
install -m 755 "$VM/mylinux-menu" /usr/local/bin/mylinux-menu
install -m 644 "$VM/vm-lib.sh"    /usr/local/lib/mylinux/vm-lib.sh
mkdir -p /var/lib/mylinux/vms /var/lib/mylinux/iso

echo "--- tty1 登录后直接进菜单（可选退到 shell）"
cat > /home/demo/.bash_profile <<'PROF'
# 底座菜单：登录即进入；输入 7 可进 shell
if [ -z "${MYLINUX_SHELL:-}" ] && [ -t 1 ]; then
  exec sudo /usr/local/bin/mylinux-menu
fi
PROF
chown demo:demo /home/demo/.bash_profile
chmod 644 /home/demo/.bash_profile

echo "--- 串口 getty 也给菜单（无头机器）"
mkdir -p /root
cat > /root/.bash_profile <<'PROF'
[ -t 1 ] && exec /usr/local/bin/mylinux-menu
PROF

echo "--- 钩子 12 完成"