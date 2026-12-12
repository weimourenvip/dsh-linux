#!/bin/bash
# scripts/rebuild-from-iso.sh -- 从现有 ISO 增量重建（不重编内核）
#
#   sudo bash scripts/rebuild-from-iso.sh [源ISO] [输出ISO]
#
# 只改了 rootfs 里的文件（脚本/服务/人设）时用它，避免 4 小时全量构建。
# 做法：拆 ISO → 解 squashfs → 跑 chroot 钩子 → 重压 squashfs → 重打 ISO。
set -e

PROJ=$(cd "$(dirname "$0")/.." && pwd)
PROJECT_ROOT="$PROJ"
export PROJECT_ROOT
. "$PROJ/scripts/lib/common.sh"
need_root

WORK=${WORKDIR:-/var/lib/mylinux/build}
SRC_ISO="${1:-$WORK/out/mylinux-1.0-amd64-grub.iso}"
OUT_ISO="${2:-$WORK/out/mylinux-1.0-amd64-grub.iso}"
RB="$WORK/rebuild"
ISODIR="$RB/iso"
ROOTFS="$RB/rootfs"

[ -f "$SRC_ISO" ] || die "source ISO not found: $SRC_ISO"
mkdir -p "$RB"

step "1/6 extract ISO tree"
rm -rf "$ISODIR"
xorriso -osirrox on -indev "$SRC_ISO" -extract / "$ISODIR" >/dev/null 2>&1 || die "xorriso extract failed"
chmod -R u+w "$ISODIR" 2>/dev/null || true
[ -f "$ISODIR/live/filesystem.squashfs" ] || die "no squashfs in ISO"
log "  old squashfs: $(du -h "$ISODIR/live/filesystem.squashfs" | cut -f1)"

step "2/6 unsquashfs to rootfs"
rm -rf "$ROOTFS"
unsquashfs -q -d "$ROOTFS" "$ISODIR/live/filesystem.squashfs" >/dev/null
log "  rootfs: $(du -sh "$ROOTFS" | cut -f1)"

step "3/6 drop hooks and run them"
mkdir -p "$ROOTFS/root/hooks"
cp "$PROJ"/chroot/*.sh "$ROOTFS/root/hooks/"
for d in brand vm installer live vendor; do
  [ -d "$PROJ/$d" ] && cp -a "$PROJ/$d" "$ROOTFS/root/hooks/$d"
done
chmod +x "$ROOTFS"/root/hooks/*.sh
{
  echo "ROOTFS=$ROOTFS"
  echo "PROJECT_ROOT=/root/hooks"
  echo "ISO_LABEL=${ISO_LABEL:-MYLINUX}"
  echo "OS_NAME=MyLinux"
  echo "OS_VERSION=1.0"
  echo "KVER=$(ls "$ROOTFS/lib/modules" | head -n1)"
  echo "WORKDIR=$WORK"
} > "$ROOTFS/root/hooks/env.sh"
chroot_mount
# HOOKS_ONLY="18 21" 只跑指定编号的钩子（改单个文件时用，省时间）
ONLY="${HOOKS_ONLY:-}"
for h in "$ROOTFS"/root/hooks/*.sh; do
  base=$(basename "$h")
  case "$base" in *99-cleanup.sh) continue ;; esac
  if [ -n "$ONLY" ]; then
    num=$(echo "$base" | cut -d- -f1)
    echo " $ONLY " | grep -q " $num " || continue
  fi
  log "  run $base"
  in_chroot bash "/root/hooks/$base" >> "$RB/hooks.log" 2>&1 || warn "  $base rc!=0"
done
chroot_umount
rm -rf "$ROOTFS/root/hooks"

step "4/6 recompress squashfs"
rm -f "$ISODIR/live/filesystem.squashfs"
mksquashfs "$ROOTFS" "$ISODIR/live/filesystem.squashfs" \
  -comp "${SQUASHFS_COMP:-zstd}" -Xcompression-level "${SQUASHFS_LEVEL:-3}" \
  -b 1M -noappend -no-progress -processors 4 -no-xattrs \
  -e proc -e sys -e dev -e run -e tmp \
  >/dev/null 2>&1 || die "mksquashfs failed"
log "  new squashfs: $(du -h "$ISODIR/live/filesystem.squashfs" | cut -f1)"

step "5/6 rebuild ISO"
TMPISO="$RB/out.iso"; rm -f "$TMPISO"
grub-mkrescue -o "$TMPISO" "$ISODIR" >/dev/null 2>&1 || die "grub-mkrescue failed"
if [ -f "$PROJ/scripts/iso-volid.py" ]; then
  python3 "$PROJ/scripts/iso-volid.py" "$TMPISO" "${ISO_LABEL:-MYLINUX}" || true
fi

step "6/6 verify and install"
mv -f "$TMPISO" "$OUT_ISO"
log "  out: $(du -h "$OUT_ISO" | cut -f1)  $OUT_ISO"
log "  label: $(blkid -o value -s LABEL "$OUT_ISO" 2>/dev/null || echo ?)"
log "  sha256: $(sha256sum "$OUT_ISO" | cut -d" " -f1)"
echo "=== rebuild done ==="
