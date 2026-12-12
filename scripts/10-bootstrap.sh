#!/bin/bash
# 阶段 1：debootstrap 生成 base rootfs
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

if [ -d "$ROOTFS/etc" ]; then
  warn "rootfs 已存在：$ROOTFS —— 跳过 bootstrap（要重来先 build.sh clean）"
  exit 0
fi

step "debootstrap $SUITE/$ARCH"
mkdir -p "$ROOTFS" "$ISODIR/live" "$OUTDIR" "$WORKDIR/boot"

BASE_PKGS="systemd,systemd-sysv,udev,kmod,apt-utils,locales,tzdata,console-setup,\
keyboard-configuration,rsync,curl,wget,ca-certificates,sudo,vim-tiny,less,file,\
iproute2,iputils-ping,net-tools,busybox-static,initramfs-tools,grub-common,\
grub2-common,grub-pc-bin,grub-efi-amd64-bin,efibootmgr,os-prober,lvm2,parted"

debootstrap \
  --arch="$ARCH" \
  --variant=minbase \
  --components=main,contrib,non-free-firmware \
  --include="$BASE_PKGS" \
  "$SUITE" "$ROOTFS" "$MIRROR"

step "写入 apt 源"
case "$DISTRO" in
  debian)
    cat > "$ROOTFS/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main contrib non-free non-free-firmware
deb $MIRROR $SUITE-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security $SUITE-security main contrib non-free non-free-firmware
EOF
    ;;
  ubuntu)
    cat > "$ROOTFS/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main restricted universe multiverse
deb $MIRROR $SUITE-updates main restricted universe multiverse
deb $MIRROR $SUITE-security main restricted universe multiverse
EOF
    ;;
  *) die "未知 DISTRO=$DISTRO" ;;
esac

echo "$OS_ID" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<EOF
127.0.0.1   localhost
127.0.1.1   $OS_ID
::1         localhost ip6-localhost ip6-loopback
EOF

cp -f /etc/resolv.conf "$ROOTFS/etc/resolv.conf" 2>/dev/null || true
log "rootfs 大小: $(du -sh "$ROOTFS" | cut -f1)"
step "bootstrap 完成"
