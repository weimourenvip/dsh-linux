#!/bin/bash
# ============================================================
#  把 ISO 写到 U 盘（会整盘覆盖，务必核对设备名！）
#  用法: sudo bash test/write-usb.sh out/mylinux-1.0-amd64.iso /dev/sdX
# ============================================================
set -euo pipefail

ISO="${1:-}"; DEV="${2:-}"
[ -f "$ISO" ] || { echo "找不到 ISO: $ISO"; exit 1; }
[ -b "$DEV" ] || { echo "不是块设备: $DEV"; exit 1; }
[ "$(id -u)" -eq 0 ] || { echo "需要 root"; exit 1; }

case "$DEV" in
  *[0-9]) echo "警告: $DEV 看起来是分区，不是整盘。U 盘一般形如 /dev/sdb"; exit 1 ;;
esac

echo "================ 即将擦除 ================"
lsblk -o NAME,SIZE,MODEL,TYPE "$DEV"
echo "  ISO: $ISO"
echo "  目标: $DEV"
echo "=========================================="
printf '确认请输入目标设备名（如 %s）: ' "$DEV"
read -r ans
[ "$ans" = "$DEV" ] || { echo "已取消"; exit 1; }

dd if="$ISO" of="$DEV" bs=4M status=progress oflag=direct conv=fsync
sync
echo "完成。拔盘，插到目标机 BIOS/UEFI 启动即可。"
