#!/bin/bash
# ============================================================
#  底座系统 构建总控
#  用法: sudo bash build.sh <命令>
# ============================================================
set -euo pipefail

PROJECT_ROOT=$(cd "$(dirname "$0")" && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"

usage() {
  cat <<'EOF'
用法: sudo bash build.sh <命令>

  命令            作用
  ------------------------------------------------------------------
  check           检查构建环境、依赖命令、磁盘空间
  bootstrap       debootstrap 生成 base rootfs
  kernel          编译内核（内建 live 所需模块）并装进 rootfs
  customize       chroot 里装软件、写品牌、建用户
  squashfs        rootfs -> iso/live/filesystem.squashfs
  initramfs       生成 live 用的 initrd.img（自写 init）
  iso             组装 BIOS + UEFI 双启动 ISO
  all             依次跑 bootstrap -> kernel -> customize -> squashfs -> initramfs -> iso
  status          查看各阶段产物
  clean           清空工作区（危险）

典型流程:
  wsl --install -d Ubuntu-24.04          # Windows 侧，装完重启
  sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin \
       grub-efi-amd64-bin mtools dosfstools gdisk parted rsync cpio \
       xz-utils bc flex bison libssl-dev libelf-dev build-essential
  sudo bash build.sh check
  sudo bash build.sh all
EOF
}

run_stage() {
  local f="$PROJECT_ROOT/scripts/$1"
  [ -f "$f" ] || die "阶段脚本不存在: $f"
  local t0=$(date +%s)
  step "$1"
  bash "$f" "${@:2}"
  log "$1 完成，用时 $(( $(date +%s) - t0 ))s"
}

cmd="${1:-help}"
[ $# -gt 0 ] && shift || true

case "$cmd" in
  -h|--help|help) usage ;;
  check)          run_stage 00-check-env.sh ;;
  bootstrap)      need_root; run_stage 10-bootstrap.sh ;;
  kernel)         need_root; run_stage 15-kernel.sh ;;
  customize)      need_root; run_stage 20-customize.sh ;;
  squashfs)       need_root; run_stage 30-squashfs.sh ;;
  initramfs)      need_root; run_stage 40-initramfs.sh ;;
  iso)            need_root; run_stage 50-iso.sh ;;
  all)
    need_root
    t0=$(date +%s)
    run_stage 10-bootstrap.sh
    run_stage 15-kernel.sh
    run_stage 20-customize.sh
    run_stage 30-squashfs.sh
    run_stage 40-initramfs.sh
    run_stage 50-iso.sh
    step "全部完成，总用时 $(( $(date +%s) - t0 ))s"
    ls -lh "$OUTDIR"/*.iso
    ;;
  status)
    step "产物状态"
    for f in "$ROOTFS/etc/os-release" "$ISODIR/live/vmlinuz" "$ISODIR/live/initrd.img" "$ISODIR/live/filesystem.squashfs"; do
      if [ -e "$f" ]; then printf '  [有] %-48s %s
' "$f" "$(du -sh "$f" 2>/dev/null | cut -f1)"; else printf '  [无] %s
' "$f"; fi
    done
    ls -lh "$OUTDIR"/*.iso 2>/dev/null || echo "  （还没有 ISO）"
    ;;
  clean)          need_root; run_stage 90-clean.sh "${1:-}" ;;
  *)              usage; exit 1 ;;
esac
