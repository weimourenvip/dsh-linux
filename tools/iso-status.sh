#!/bin/bash
# iso-status.sh -- 在构建机上输出一行紧凑状态，供轮询
#   active|label|hooks_done|hooks_total|squashfs_bytes|iso_bytes|temp_c
UNIT=${1:-mylinux-iso}
LOG=${2:-/var/lib/mylinux/build-iso.log}
SQ=/var/lib/mylinux/build/iso/live/filesystem.squashfs
ISO=/var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso
PROJ=/home/demo/linux-base

act=$(systemctl is-active "$UNIT" 2>/dev/null || true)
[ -n "$act" ] || act=inactive

# 注意 build.sh 的日志行有前导空格（"  ==> xxx"）
raw=$(grep -aoE "==>[^-]*" "$LOG" 2>/dev/null | tail -1 | sed "s/^==> *//" | tr -d "\r")

case "$raw" in
  *mksquashfs*|*squashfs*)          label=squashfs ;;
  *cpio*|*initrd*|*initramfs*|*initrd.sh*) label=initramfs ;;
  *grub*|*iso.sh*|*UEFI*)           label=iso ;;
  *钩子*|*hooks*)                   label=hooks ;;
  *bootstrap*)                      label=bootstrap ;;
  *kernel*|*编译*)                  label=kernel ;;
  *清理*|*cleanup*)                 label=cleanup ;;
  "")                               label=- ;;
  *)                                label=stage ;;
esac

hk=$(grep -acE "钩子 .*完成" "$LOG" 2>/dev/null || true)
hktot=$(ls "$PROJ"/chroot/*.sh 2>/dev/null | wc -l)
sq=$(stat -c %s "$SQ" 2>/dev/null || echo 0)
iso=$(stat -c %s "$ISO" 2>/dev/null || echo 0)
temp=$(awk "{printf \"%d\", \$1/1000}" /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0)

printf "%s|%s|%s|%s|%s|%s|%s\n" "$act" "$label" "${hk:-0}" "${hktot:-0}" "$sq" "$iso" "$temp"
