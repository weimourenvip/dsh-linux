#!/bin/bash
# 钩子：装软件
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive

echo "--- apt update"
apt-get update

BASE="
ca-certificates curl wget gnupg less nano rsync sudo bash-completion
locales tzdata console-setup keyboard-configuration
systemd-timesyncd dbus udev kmod pciutils usbutils
iproute2 iputils-ping net-tools netbase isc-dhcp-client network-manager
wpasupplicant iw rfkill wireless-regdb ethtool
openssh-server openssh-client
procps psmisc htop file unzip zip xz-utils tar
parted gdisk dosfstools e2fsprogs
initramfs-tools busybox-static
grub-common grub2-common grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin efibootmgr os-prober
fonts-dejavu-core fonts-noto-cjk
python3 python3-pip python3-venv ovmf squashfs-tools zstd cpio
"
echo "--- 基础包"
apt-get install -y --no-install-recommends $BASE

echo "--- 固件：无线网卡/蓝牙/显卡/音频（模块编进去了还不够，没有固件照样不工作）"
# 说明：firmware-linux 只是 meta 包，不含 iwlwifi/realtek 等无线固件，必须逐个装。
# 体积：iwlwifi 80M + atheros 60M + amd-graphics 79M + misc 51M + brcm 18M + sof 17M + realtek 7M + intel-sound 6M ≈ 318M
FW="firmware-iwlwifi firmware-realtek firmware-atheros firmware-brcm80211 \
    firmware-mediatek firmware-libertas firmware-ipw2x00 \
    firmware-amd-graphics firmware-intel-sound firmware-sof-signed firmware-misc-nonfree"
for p in $FW; do
  if apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1; then
    echo "    ok   $p"
  else
    echo "    跳过 $p（源里没有）"
  fi
done
echo "--- 固件文件数: $(ls /lib/firmware 2>/dev/null | wc -l) 个目录/文件，$(du -sh /lib/firmware 2>/dev/null | cut -f1)"

case "$DESKTOP" in
  none)
    echo "--- 无桌面：只装控制台工具"
    apt-get install -y --no-install-recommends whiptail dialog
    ;;
  xfce)
    echo "--- XFCE 桌面"
    apt-get install -y xfce4 xfce4-terminal xfce4-goodies \
      lightdm lightdm-gtk-greeter dbus-x11 xorg xserver-xorg-input-all \
      firefox-esr || apt-get install -y firefox
    ;;
  gnome)
    echo "--- GNOME 桌面"
    apt-get install -y task-gnome-desktop gnome-terminal firefox-esr || true
    ;;
  kde)
    echo "--- KDE 桌面"
    apt-get install -y task-kde-desktop firefox-esr || true
    ;;
  *) echo "未知 DESKTOP=$DESKTOP，跳过桌面";;
esac

echo "--- 启用必要服务"
systemctl enable NetworkManager 2>/dev/null || true
systemctl enable ssh 2>/dev/null || true
case "$DESKTOP" in
  xfce) systemctl enable lightdm 2>/dev/null || true ;;
  gnome) systemctl enable gdm3 2>/dev/null || true ;;
  kde) systemctl enable sddm 2>/dev/null || true ;;
esac
systemctl enable systemd-timesyncd 2>/dev/null || true

echo "--- 钩子 02 完成: $(dpkg-query -f '\$\{binary:Package\}\n' -W | wc -l) 个包"
