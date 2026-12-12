#!/bin/bash
# ============================================================
#  在 WSL / Linux 里用 QEMU 试机
#  用法:
#    bash test/qemu-test.sh out/mylinux-1.0-amd64.iso              # BIOS 启动
#    bash test/qemu-test.sh out/mylinux-1.0-amd64.iso --uefi       # UEFI 启动
#    bash test/qemu-test.sh out/mylinux-1.0-amd64.iso --install    # 再加一块盘试安装
# ============================================================
set -euo pipefail

ISO="${1:-}"
[ -n "$ISO" ] || { echo "用法: $0 <iso> [--uefi] [--install]"; exit 1; }
[ -f "$ISO" ] || { echo "找不到 ISO: $ISO"; exit 1; }
shift || true

UEFI=0; INSTALL=0
for a in "$@"; do
  case "$a" in
    --uefi) UEFI=1 ;;
    --install) INSTALL=1 ;;
    *) echo "未知参数: $a"; exit 1 ;;
  esac
done

command -v qemu-system-x86_64 >/dev/null || {
  echo "缺 qemu: sudo apt-get install -y qemu-system-x86 ovmf"; exit 1; }

ARGS=(-m 2048 -smp 2 -vga std -usb -device usb-tablet)

if [ -e /dev/kvm ]; then
  ARGS+=(-enable-kvm -cpu host)
  echo "[i] 使用 KVM 加速"
else
  ARGS+=(-cpu max)
  echo "[i] 无 /dev/kvm，纯软件模拟（会慢，耐心等）"
fi

if [ $INSTALL -eq 1 ]; then
  DISK="${PWD}/test-disk.qcow2"
  [ -f "$DISK" ] || qemu-img create -f qcow2 "$DISK" 24G
  ARGS+=(-drive "file=$DISK,if=virtio,format=qcow2")
  echo "[i] 安装测试盘: $DISK"
else
  ARGS+=(-boot order=d)
fi

if [ $UEFI -eq 1 ]; then
  OVMF=""
  for c in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd \
           /usr/share/ovmf/OVMF.fd /usr/share/qemu/OVMF.fd; do
    [ -f "$c" ] && { OVMF="$c"; break; }
  done
  [ -n "$OVMF" ] || { echo "找不到 OVMF 固件: sudo apt-get install -y ovmf"; exit 1; }
  ARGS+=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF")
  echo "[i] UEFI 模式: $OVMF"
fi

ARGS+=(-cdrom "$ISO")
echo "[i] 启动: qemu-system-x86_64 ${ARGS[*]}"
exec qemu-system-x86_64 "${ARGS[@]}"
