#!/bin/bash
# 清理工作区
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

if [ "${1:-}" != "--yes" ]; then
  warn "将删除整个工作区: $WORKDIR"
  printf '确认请输入 yes: '
  read -r ans
  [ "$ans" = yes ] || { log "已取消"; exit 0; }
fi

step "卸载残留挂载"
for m in "$ROOTFS"/{run,sys,proc,dev/pts,dev}; do
  mountpoint -q "$m" 2>/dev/null && umount -lf "$m" || true
done
awk -v r="$ROOTFS" '$2 ~ r {print $2}' /proc/mounts | sort -r | while read -r m; do umount -lf "$m" || true; done

[ -n "${ROOTFS:-}" ] && [ "$ROOTFS" != "/" ] || { echo "ROOTFS 异常，拒绝删除"; exit 1; }
step "删除目录"
rm -rf "$ROOTFS" "$ISODIR" "$OUTDIR" "$WORKDIR/initramfs" "$WORKDIR/boot"
log "保留内核源码: $KERNEL_SRC（不需要就 rm -rf）"
step "清理完成"
