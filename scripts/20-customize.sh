#!/bin/bash
# 阶段 3：chroot 定制（装软件 / 品牌 / 用户 / 清理）
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

[ -d "$ROOTFS/etc" ] || die "rootfs 不存在: $ROOTFS（先跑 build.sh bootstrap）"

trap 'chroot_umount' EXIT INT TERM
step "挂载 chroot 环境"
chroot_mount

step "投递定制钩子"
rm -rf "$ROOTFS/root/hooks"
mkdir -p "$ROOTFS/root/hooks"
cp "$PROJECT_ROOT"/chroot/*.sh "$ROOTFS/root/hooks/"
cp -a "$PROJECT_ROOT/brand" "$ROOTFS/root/hooks/brand"
cp -a "$PROJECT_ROOT/vm" "$ROOTFS/root/hooks/vm" 2>/dev/null || true
cp -a "$PROJECT_ROOT/installer" "$ROOTFS/root/hooks/installer" 2>/dev/null || true
cp -a "$PROJECT_ROOT/live" "$ROOTFS/root/hooks/live" 2>/dev/null || true
cp -a "$PROJECT_ROOT/vendor" "$ROOTFS/root/hooks/vendor" 2>/dev/null || true
chmod +x "$ROOTFS"/root/hooks/*.sh

cat > "$ROOTFS/root/hooks/env.sh" <<EOF
export DISTRO='$DISTRO'
export SUITE='$SUITE'
export ARCH='$ARCH'
export MIRROR='$MIRROR'
export OS_ID='$OS_ID'
export OS_NAME='$OS_NAME'
export OS_VERSION='$OS_VERSION'
export OS_CODENAME='$OS_CODENAME'
export OS_PRETTY='$OS_PRETTY'
export DESKTOP='$DESKTOP'
export TIMEZONE='$TIMEZONE'
export LOCALE='$LOCALE'
export KEYMAP='$KEYMAP'
export LIVE_USER='$LIVE_USER'
export LIVE_PASS='$LIVE_PASS'
export KERNEL_VERSION='$KERNEL_VERSION'
EOF

rc=0
for h in "$ROOTFS"/root/hooks/*.sh; do
  b="$(basename "$h")"
  case "$b" in env.sh|99-*) continue ;; esac
  step "钩子 $b"
  if ! in_chroot "set -e; . /root/hooks/env.sh; bash /root/hooks/$b"; then
    warn "钩子 $b 失败"
    rc=1
  fi
done

if [ -f "$ROOTFS/root/hooks/99-cleanup.sh" ]; then
  step "钩子 99-cleanup.sh"
  in_chroot "set -e; . /root/hooks/env.sh; bash /root/hooks/99-cleanup.sh" || warn "清理钩子返回非 0（可忽略）"
fi

step "卸载 chroot 环境"
chroot_umount
trap - EXIT INT TERM

[ "$rc" -eq 0 ] || die "有定制钩子失败，修掉再继续"
log "rootfs 大小: $(du -sh "$ROOTFS" | cut -f1)"
step "定制完成"

