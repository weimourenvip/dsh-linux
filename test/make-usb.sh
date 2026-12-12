#!/bin/bash
# ============================================================
#  做"小引导分区 + 大数据分区"的 U 盘（兼容新老设备）
#   用法一（直接做盘）: sudo bash test/make-usb.sh /dev/sdX
#   用法二（生成镜像）: bash test/make-usb.sh --img boot.img --size 512M
#   用法三（只填内容到已挂载分区）: bash test/make-usb.sh --fill /mnt/p1
#
#  布局:
#    p1  FAT32  ESP+BIOS 引导   (~512MB)  MBR(GRUB stage1) + /boot/grub + /EFI/BOOT + /live/vmlinuz,initrd.img
#    p2  exFAT/FAT32 数据分区   (剩余)    /filesystem.squashfs
# ============================================================
set -euo pipefail

PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=${WORKDIR:-/home/wei/build/linux-base}
BOOT_SZ=${BOOT_SZ:-512MiB}

KERNEL="$W/iso/live/vmlinuz"
INITRD="$W/iso/live/initrd.img"
SQUASH="$W/iso/live/filesystem.squashfs"
GRUB_CFG="$PROJECT_ROOT/live/grub-usb.cfg"

need() { command -v "$1" >/dev/null || { echo "缺少 $1"; exit 1; }; }
for c in parted mkfs.vfat grub-install grub-mkstandalone mcopy mmd; do need $c; done

# 把引导内容填进一个已挂载的 FAT32 分区
copy_extra() {
  local M="$1"
  [ -d "$PROJECT_ROOT/installer" ] && { mkdir -p "$M/installer"; cp -a "$PROJECT_ROOT/installer/." "$M/installer/" 2>/dev/null || true; }
  echo "  安装器与说明已写入 $M"
}
fill_p1() {
  local M="$1"
  mkdir -p "$M/boot/grub" "$M/EFI/BOOT" "$M/live"
  cp -f "$KERNEL" "$M/live/vmlinuz"
  cp -f "$INITRD" "$M/live/initrd.img"
  sed -e "s|@OS_NAME@|DSH Linux|g" -e "s|@OS_VERSION@|1.0|g" "$GRUB_CFG" > "$M/boot/grub/grub.cfg"
  cp -f "$M/boot/grub/grub.cfg" "$M/boot/grub/grub-embed.cfg"
  grub-mkstandalone --format=x86_64-efi --output="$M/EFI/BOOT/BOOTX64.EFI" \
    --locales="" --fonts="" --themes="" \
    --modules="part_gpt part_msdos fat exfat iso9660 normal linux search search_fs_file search_fs_uuid search_label echo test all_video gfxterm serial terminal configfile" \
    "boot/grub/grub.cfg=$M/boot/grub/grub-embed.cfg" 2>&1 | tail -n 1
  sync
  echo "  p1 内容就绪: kernel+initrd+grub+EFI"
}

case "${1:-}" in
  --fill)
    fill_p1 "$2"; exit 0 ;;
  --disk)
    # 单文件磁盘镜像：p1 引导 + p2 squashfs，dd 一次搞定
    IMG="$2"; TOTAL="${3:-2600M}"
    rm -f "$IMG"
    dd if=/dev/zero of="$IMG" bs=1M count=$(echo "$TOTAL" | sed "s/[^0-9]//g") status=none
    parted -s "$IMG" mklabel msdos
    parted -s "$IMG" mkpart primary fat32 1MiB 513MiB
    parted -s "$IMG" set 1 boot on
    parted -s "$IMG" mkpart primary fat32 513MiB 100%
    LOOP=$(losetup -Pf --show "$IMG")
    mkfs.vfat -F32 -n MYLINUX    "${LOOP}p1" >/dev/null
    mkfs.vfat -F32 -n MYLINUXDT "${LOOP}p2" >/dev/null
    mkdir -p /mnt/usbp1 /mnt/usbp2
    mount "${LOOP}p1" /mnt/usbp1
    grub-install --target=i386-pc --boot-directory=/mnt/usbp1/boot --recheck "$LOOP" >/dev/null 2>&1
    fill_p1 /mnt/usbp1
    umount /mnt/usbp1
    echo "  拷贝 squashfs 到 p2 ..."
    mount "${LOOP}p2" /mnt/usbp2
    cp "$SQUASH" /mnt/usbp2/filesystem.squashfs
    copy_extra /mnt/usbp2
    sync
    umount /mnt/usbp2
    losetup -d "$LOOP"
    echo "镜像已生成: $IMG ($(du -h "$IMG" | cut -f1))"
    exit 0 ;;
  --img)
    IMG="$2"; SIZE="${4:-${3:-512M}}"
    [ "$3" = "--size" ] && SIZE="$4"
    rm -f "$IMG"
    dd if=/dev/zero of="$IMG" bs=1M count=$(echo "$SIZE" | sed 's/[^0-9]//g') status=none
    parted -s "$IMG" mklabel msdos
    parted -s "$IMG" mkpart primary fat32 1MiB 100%
    parted -s "$IMG" set 1 boot on
    LOOP=$(losetup -Pf --show "$IMG")
    trap 'umount -l /mnt/usbp1 2>/dev/null; losetup -d $LOOP 2>/dev/null' EXIT
    mkfs.vfat -F32 -n MYLINUX "${LOOP}p1" >/dev/null
    mkdir -p /mnt/usbp1; mount "${LOOP}p1" /mnt/usbp1
    grub-install --target=i386-pc --boot-directory=/mnt/usbp1/boot --recheck "$LOOP" >/dev/null 2>&1
    fill_p1 /mnt/usbp1
    umount /mnt/usbp1; losetup -d "$LOOP"; trap - EXIT
    echo "镜像已生成: $IMG ($(du -h "$IMG" | cut -f1))"
    exit 0 ;;
esac

DEV="${1:-}"
[ -b "$DEV" ] || { sed -n '2,12p' "$0"; exit 1; }
echo "================ 即将重建分区表 ================"
lsblk -o NAME,SIZE,MODEL,TYPE "$DEV"
echo "  p1: FAT32 引导 ($BOOT_SZ)"
echo "  p2: 数据分区 (剩余空间, 放 filesystem.squashfs)"
printf '确认请输入设备名: '; read -r a
[ "$a" = "$DEV" ] || { echo 取消; exit 1; }

umount "${DEV}"* 2>/dev/null || true
wipefs -a "$DEV" >/dev/null
parted -s "$DEV" mklabel msdos
parted -s "$DEV" mkpart primary fat32 1MiB "$BOOT_SZ"
parted -s "$DEV" set 1 boot on
parted -s "$DEV" mkpart primary fat32 "$BOOT_SZ" 100%
partprobe "$DEV" || true; sleep 2

P1=$(ls "${DEV}"[0-9]* | head -n1)
P2=$(ls "${DEV}"[0-9]* | tail -n1)
mkfs.vfat -F32 -n MYLINUX "$P1" >/dev/null
mkfs.vfat -F32 -n MYLINUXDT "$P2" >/dev/null

mkdir -p /mnt/usbp1 /mnt/usbp2
mount "$P1" /mnt/usbp1
grub-install --target=i386-pc --boot-directory=/mnt/usbp1/boot --recheck "$DEV" >/dev/null 2>&1 || true
fill_p1 /mnt/usbp1
umount /mnt/usbp1

echo "拷贝 filesystem.squashfs 到数据分区..."
mount "$P2" /mnt/usbp2
cp "$SQUASH" /mnt/usbp2/filesystem.squashfs
sync; umount /mnt/usbp2
echo "完成。U 盘可直接启动（BIOS 走 GRUB，UEFI 走 BOOTX64.EFI）"
