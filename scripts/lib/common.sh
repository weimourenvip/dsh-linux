#!/bin/bash
# ============================================================
#  公共函数库：被 build.sh 和各阶段脚本 source
#  调用方必须先设置 PROJECT_ROOT
# ============================================================
set -euo pipefail

PROJECT_ROOT=${PROJECT_ROOT:?"PROJECT_ROOT 未设置"}
. "$PROJECT_ROOT/config.env"

export DEBIAN_FRONTEND=noninteractive
export LC_ALL=C
umask 022

if [ -t 1 ]; then
  C_RED=$(printf '\033[1;31m'); C_GRN=$(printf '\033[1;32m')
  C_YEL=$(printf '\033[1;33m'); C_CYN=$(printf '\033[1;36m')
  C_OFF=$(printf '\033[0m')
else
  C_RED=; C_GRN=; C_YEL=; C_CYN=; C_OFF=
fi

log()  { printf '%s[%s]%s %s\n' "$C_GRN" "$(date +%H:%M:%S)" "$C_OFF" "$*"; }
step() { printf '\n%s==> %s%s\n' "$C_CYN" "$*" "$C_OFF"; }
warn() { printf '%s[WARN]%s %s\n' "$C_YEL" "$C_OFF" "$*" >&2; }
die()  { printf '%s[FAIL]%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

need_root() { [ "$(id -u)" -eq 0 ] || die "需要 root，请用 sudo -E bash $0"; }
have()      { command -v "$1" >/dev/null 2>&1; }

# ---------- chroot 挂载管理 ----------
chroot_mount() {
  mkdir -p "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/dev/pts" "$ROOTFS/run" "$ROOTFS/tmp"
  mount --bind /dev     "$ROOTFS/dev"
  mount --bind /dev/pts "$ROOTFS/dev/pts"
  mount -t proc  proc   "$ROOTFS/proc"
  mount -t sysfs sysfs  "$ROOTFS/sys"
  mount -t tmpfs tmpfs  "$ROOTFS/run"
  chmod 1777 "$ROOTFS/tmp"
  cp -f /etc/resolv.conf "$ROOTFS/etc/resolv.conf" 2>/dev/null || true
}

chroot_umount() {
  local m
  for m in "$ROOTFS/run" "$ROOTFS/sys" "$ROOTFS/proc" "$ROOTFS/dev/pts" "$ROOTFS/dev"; do
    if mountpoint -q "$m" 2>/dev/null; then umount -lf "$m" || true; fi
  done
}

in_chroot() {
  chroot "$ROOTFS" /usr/bin/env -i \
    HOME=/root TERM="${TERM:-dumb}" \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    DEBIAN_FRONTEND=noninteractive LC_ALL=C \
    /bin/bash -c "$*"
}

# 分区设备名：/dev/nvme0n1 + 1 = /dev/nvme0n1p1
part_dev() {
  case "$1" in
    *[0-9]) printf '%sp%s\n' "$1" "$2" ;;
    *)      printf '%s%s\n'  "$1" "$2" ;;
  esac
}

human() { numfmt --to=iec "$1" 2>/dev/null || echo "$1"; }
