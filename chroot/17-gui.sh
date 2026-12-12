#!/bin/bash
# 钩子：图形化安装向导（只用于 setup 阶段，装盘后自动卸载）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- 安装最小 X + GTK3"
# 关键：必须有 xserver-xorg-input-libinput，否则 X 起来后没有鼠标指针
PKGS="xserver-xorg-core xserver-xorg-video-fbdev xserver-xorg-video-vesa xserver-xorg-video-intel xserver-xorg-video-nouveau xserver-xorg-input-libinput xserver-xorg-input-evdev xinit xauth x11-utils x11-xserver-utils matchbox-window-manager python3-gi gir1.2-gtk-3.0 fonts-dejavu-core"
apt-get install -y --no-install-recommends $PKGS >/dev/null 2>&1 && echo "    已装" || echo "    部分失败"
for p in $PKGS; do dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok" || echo "    [WARN] 缺 $p"; done

echo "--- 记录要卸载的包（装盘后在目标系统里 purge）"
mkdir -p /etc/mylinux
echo $PKGS | tr " " "\n" | grep -v "^$" > /etc/mylinux/gui-packages.list
echo "    $(wc -l < /etc/mylinux/gui-packages.list) 个包"

echo "--- 向导与启动器"
mkdir -p /opt/mylinux-setup /usr/local/lib/mylinux
install -m 755 "$VM/setup-wizard"  /usr/local/bin/setup-wizard
install -m 755 "$VM/gui-setup"     /usr/local/bin/gui-setup
install -m 755 "$VM/gui-teardown"  /usr/local/bin/gui-teardown
install -m 755 /root/hooks/installer/install.sh /usr/local/lib/mylinux/install.sh 2>/dev/null \
  || echo "    (installer 将在 ISO 打包阶段就位)"

echo "--- 默认开机进图形向导"
install -m 755 "$VM/mylinux-setup-autostart" /usr/local/bin/mylinux-setup-autostart
install -m 644 "$VM/mylinux-setup.service" /etc/systemd/system/mylinux-setup.service
systemctl enable mylinux-setup.service 2>/dev/null || true
echo "    mylinux-setup.service 已启用（仅 live 生效）"

echo "--- 钩子 17 完成"