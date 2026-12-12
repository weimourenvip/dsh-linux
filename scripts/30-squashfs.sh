#!/bin/bash
# 阶段 4：rootfs -> filesystem.squashfs
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

[ -d "$ROOTFS/etc" ] || die "rootfs 不存在: $ROOTFS"

step "确认 rootfs 无残留挂载"
for m in proc sys dev run tmp; do
  if mountpoint -q "$ROOTFS/$m" 2>/dev/null; then die "$ROOTFS/$m 仍处于挂载状态，先 umount"; fi
done

step "清理运行时垃圾"
[ -n "${ROOTFS:-}" ] && [ -d "$ROOTFS" ] || { echo "ROOTFS 未设置，拒绝清理"; exit 1; }
rm -rf "${ROOTFS:?}"/proc/* "$ROOTFS"/sys/* "$ROOTFS"/dev/* "$ROOTFS"/run/* "$ROOTFS"/tmp/* 2>/dev/null || true
mkdir -p "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/dev" "$ROOTFS/run" "$ROOTFS/tmp"
chmod 1777 "$ROOTFS/tmp" "$ROOTFS/var/tmp" 2>/dev/null || true
find "$ROOTFS" -name '.wh.*' -delete 2>/dev/null || true

step "mksquashfs（xz，耗时较长）"
mkdir -p "$ISODIR/live"
rm -f "$ISODIR/live/filesystem.squashfs"
# 压缩算法可切：xz 小但慢，zstd 快（调试期用）
COMP="${SQUASHFS_COMP:-xz}"
if [ "$COMP" = zstd ]; then
  COMP_ARGS="-comp zstd -Xcompression-level ${SQUASHFS_LEVEL:-3}"
else
  COMP_ARGS="-comp xz -Xbcj x86"
fi
log "压缩算法: $COMP"
mksquashfs "$ROOTFS" "$ISODIR/live/filesystem.squashfs" \
  $COMP_ARGS -b 1M -noappend -no-progress -processors 4 -no-xattrs \
  -e proc -e sys -e dev -e run -e tmp \
  | tee "$WORKDIR/mksquashfs.log" | tail -n 5

[ -s "$ISODIR/live/filesystem.squashfs" ] || die "squashfs 生成失败，看 $WORKDIR/mksquashfs.log"
log "filesystem.squashfs: $(du -h "$ISODIR/live/filesystem.squashfs" | cut -f1)"
step "squashfs 完成"
