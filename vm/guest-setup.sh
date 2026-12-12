#!/bin/bash
# ============================================================
#  在 VMware 里的 Ubuntu 构建机上跑一次，把环境备齐
#  用法: bash vm/guest-setup.sh [共享目录里的项目路径]
#        默认 /mnt/hgfs/proj
# ============================================================
set -euo pipefail

SRC="${1:-/mnt/hgfs/proj}"
DST="$HOME/linux-base"

say() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

say "装依赖"
sudo apt-get update
sudo apt-get install -y debootstrap squashfs-tools xorriso mtools dosfstools \
  gdisk parted rsync cpio xz-utils bc flex bison libssl-dev libelf-dev \
  build-essential wget curl git file qemu-system-x86 ovmf \
  grub-pc-bin grub-efi-amd64-bin grub2-common pahole

if [ ! -d "$SRC" ]; then
  die "找不到项目目录 $SRC。VMware 共享目录要先在虚拟机设置里启用，并装 open-vm-tools：
    sudo apt-get install -y open-vm-tools open-vm-tools-desktop
  然后在 /mnt/hgfs/ 下应该能看到共享名。也可以改用 scp / U 盘拷进来。"
fi

say "查看源目录文件系统（共享目录不能当构建区）"
fstype=$(stat -f -c %T "$SRC" 2>/dev/null || echo unknown)
echo "    $SRC -> $fstype"
case "$fstype" in
  fuse*|vmhgfs*|9p|cifs|nfs*) echo "    共享目录：只读拷贝，构建放到 $DST（正确做法）" ;;
esac

say "拷贝到 $DST"
mkdir -p "$DST"
rsync -a --delete --exclude .git --exclude 'test-disk.qcow2' "$SRC"/ "$DST"/
cd "$DST"
chmod +x build.sh scripts/*.sh chroot/*.sh installer/*.sh test/*.sh live/init 2>/dev/null || true

say "环境体检"
sudo -E bash build.sh check || true

cat <<EOF

---------------- 下一步 ----------------
cd $DST
sudo -E bash build.sh all        # 首次约 40~90 分钟
ls -lh ~/build/linux-base/out/   # 拿到 ISO

把 ISO 弄回 Windows 侧（任选）:
  cp ~/build/linux-base/out/*.iso /mnt/hgfs/proj/     # 走共享目录
  python3 -m http.server 8000                         # 或起个 http，Windows 侧浏览器拉

然后用 vm/make-vm.ps1 -Preset target -Iso <iso> 起被测机
----------------------------------------
EOF
