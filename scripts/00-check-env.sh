#!/bin/bash
# 阶段 0：构建环境体检
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"

step "1/5 宿主系统"
[ -r /proc/self/status ] || die "当前不是 Linux 环境。Windows 侧先执行：wsl --install -d Ubuntu-24.04（装完重启）"
[ "$(id -u)" -eq 0 ] || warn "当前不是 root，bootstrap 及之后阶段都要 sudo"
. /etc/os-release 2>/dev/null || true
log "宿主: ${PRETTY_NAME:-unknown} / 内核 $(uname -r)"

step "2/5 工作区文件系统"
mkdir -p "$WORKDIR" "$OUTDIR" "$ISODIR/live"
fstype=$(stat -f -c %T "$WORKDIR" 2>/dev/null || echo unknown)
log "WORKDIR = $WORKDIR   (fstype=$fstype)"
case "$fstype" in
  9p|drvfs|cifs|msdos|vfat|ntfs|fuseblk)
    die "工作区在 $fstype 上，debootstrap / chroot / mknod 都会失败。
     请把项目复制到 WSL 原生目录后重试，例如：
       cp -r /mnt/e/e/wwwroot/linux底座系统 ~/linux-base
       cd ~/linux-base && WORKDIR=$HOME/build/linux-base sudo -E bash build.sh all"
    ;;
esac

step "3/5 磁盘空间"
avail_kb=$(df -Pk "$WORKDIR" | awk 'NR==2{print $4}')
log "可用 $(human $((avail_kb*1024)))"
[ "$avail_kb" -ge 20971520 ] || warn "建议至少 20GB 空闲（内核源码 + rootfs + squashfs + ISO）"

step "4/5 依赖命令"
MISSING=""
for c in debootstrap mksquashfs xorriso grub-mkrescue grub-mkimage cpio gzip xz rsync \
         wget curl git bc flex bison make gcc ld file parted sgdisk partprobe \
         mkfs.fat mkfs.ext4 mkswap blkid mountpoint chroot; do
  have "$c" || MISSING="$MISSING $c"
done
if [ -n "$MISSING" ]; then
  warn "缺少命令:$MISSING"
  cat <<'EOF'

Debian/Ubuntu 上一次性装齐：
  sudo apt-get update
  sudo apt-get install -y debootstrap squashfs-tools xorriso mtools dosfstools \
       gdisk parted rsync cpio xz-utils bc flex bison libssl-dev libelf-dev \
       build-essential wget curl git file qemu-system-x86 grub-pc-bin \
       grub-efi-amd64-bin grub2-common

判定为“缺”也可能是命令名不同（例如 grub-mkrescue 在 grub2-common 里），
装完重跑 build.sh check 即可。
EOF
else
  log "依赖齐全"
fi

step "5/5 关键参数自检"
log "底料     : $DISTRO $SUITE ($ARCH)  $MIRROR"
log "产物名称 : $OS_NAME $OS_VERSION   ISO 卷标 $ISO_LABEL"
log "桌面     : $DESKTOP"
log "内核     : $KERNEL_VERSION  (jobs=$KERNEL_JOBS)"
[ "$ARCH" = amd64 ] || warn "当前脚本按 amd64/x86_64 写死 GRUB target，ARCH=$ARCH 需要自行调整"

step "体检结束"
