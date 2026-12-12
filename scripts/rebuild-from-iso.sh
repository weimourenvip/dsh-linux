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
SRC_ISO="${1:-$WORK/out/dsh-linux-1.0-amd64-grub.iso}"
OUT_ISO="${2:-$WORK/out/dsh-linux-1.0-amd64-grub.iso}"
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
  # 全部 OS_* 都要带过去：03-branding 会拿它们渲染 os-release / issue / motd，
  # 以前只带了 NAME/VERSION，导致 ID= 和 PRETTY_NAME= 一直是空的（增量构建的隐藏 bug）。
  echo "ISO_LABEL=\"${ISO_LABEL}\""
  echo "OS_ID=\"${OS_ID}\""
  echo "OS_NAME=\"${OS_NAME}\""
  echo "OS_VERSION=\"${OS_VERSION}\""
  echo "OS_CODENAME=\"${OS_CODENAME}\""
  echo "OS_PRETTY=\"${OS_PRETTY}\""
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

step "4.5/6 regenerate initrd + grub menu"
# 卷标/菜单/init 改动必须重生成这两样，否则镜像里的提示与实际标签对不上：
#   initrd 里的 /init 会拿着旧卷标去找介质（第 2 轮），grub 菜单会带着旧的 from=LABEL=。
if [ -x "$ROOTFS/bin/busybox" ]; then
  WORKDIR="$WORK" ISODIR="$ISODIR" ROOTFS="$ROOTFS" PROJECT_ROOT="$PROJ" \
    bash "$PROJ/scripts/40-initramfs.sh" >> "$RB/initramfs.log" 2>&1 \
    && log "  initrd: $(du -h "$ISODIR/live/initrd.img" | cut -f1)" \
    || warn "  initramfs 重生成失败，沿用原 initrd"
else
  warn "  rootfs 里没有 busybox，跳过 initrd 重生成"
fi
# 安装器也要刷新：它带着分区标签（DSH-EFI / DSH-BASE ...），
# 不换的话 ISO 里的 installer 还在用旧标签建分区。
rm -rf "$ISODIR/installer"
if [ -d "$PROJ/installer" ]; then
  cp -a "$PROJ/installer" "$ISODIR/installer"
  chmod +x "$ISODIR"/installer/*.sh 2>/dev/null || true
  log "  installer refreshed: $(ls "$ISODIR/installer" | tr "\n" " ")"
fi
sed -e "s|@OS_NAME@|${OS_NAME}|g" -e "s|@OS_VERSION@|${OS_VERSION}|g" \
    "$PROJ/live/grub.cfg" > "$ISODIR/boot/grub/grub.cfg"
log "  grub.cfg: $(grep -c "from=LABEL" "$ISODIR/boot/grub/grub.cfg") 条 from=LABEL"

step "5/6 rebuild ISO"
TMPISO="$RB/out.iso"; rm -f "$TMPISO"
grub-mkrescue -o "$TMPISO" "$ISODIR" >/dev/null 2>&1 || die "grub-mkrescue failed"
if [ -f "$PROJ/scripts/iso-volid.py" ]; then
  python3 "$PROJ/scripts/iso-volid.py" "$TMPISO" "${ISO_LABEL:-DSHLINUX}" || true
fi

step "6/6 verify and install"
mv -f "$TMPISO" "$OUT_ISO"
log "  out: $(du -h "$OUT_ISO" | cut -f1)  $OUT_ISO"
log "  label: $(blkid -o value -s LABEL "$OUT_ISO" 2>/dev/null || echo ?)"
log "  sha256: $(sha256sum "$OUT_ISO" | cut -d" " -f1)"
echo "=== rebuild done ==="
