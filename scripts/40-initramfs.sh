#!/bin/bash
# 阶段 5：生成 initramfs
#   busybox + 自写 init + 【必要的内核模块】
#   为什么要带模块：Debian 配置里 USB 全是 =m（依赖 CONFIG_USB=m 导致强制降级），
#   不带模块则 initramfs 阶段看不到 U 盘。
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

BB="$ROOTFS/bin/busybox"
[ -x "$BB" ] || die "rootfs 内没有静态 busybox: $BB"
TREE="$WORKDIR/initramfs"
KVER="${KERNEL_VERSION}"

step "搭建 initramfs 树"
rm -rf "$TREE"
mkdir -p "$TREE"/bin "$TREE"/sbin "$TREE"/proc "$TREE"/sys "$TREE"/dev \
         "$TREE"/run "$TREE"/tmp "$TREE"/etc "$TREE"/mnt/ro "$TREE"/mnt/rw \
         "$TREE"/mnt/root "$TREE"/mnt/squash
cp "$BB" "$TREE/bin/busybox"; chmod 755 "$TREE/bin/busybox"
"$TREE/bin/busybox" --install -s "$TREE/bin" >/dev/null 2>&1 || true
cp "$PROJECT_ROOT/live/init" "$TREE/init"; chmod 755 "$TREE/init"
printf 'root:x:0:0:root:/root:/bin/sh\n' > "$TREE/etc/passwd"
printf 'root:x:0:\n' > "$TREE/etc/group"

step "打包必要内核模块（USB / UAS / exFAT）"
KSRC="$ROOTFS/lib/modules/$KVER"
[ -d "$KSRC" ] || warn "rootfs 里没有模块目录 $KSRC，跳过"
MODDIR="$TREE/lib/modules/$KVER"
mkdir -p "$MODDIR"

# 需要的内核模块（按依赖顺序大致排列；modprobe 会按 modules.dep 解决依赖）
NEED="usb-common usbcore xhci-hcd xhci-pci ehci-hcd ehci-pci ohci-hcd ohci-pci \
      uas usb-storage exfat fat vfat nls_utf8 nls_ascii nls_cp437 nls_iso8859-1 \
      crc32c_generic libcrc32c \
      usbhid hid-generic hid \
      nvme nvme-core vmd"

copied=0
for name in $NEED; do
  f=$(find "$KSRC" -name "$name.ko*" 2>/dev/null | head -n1)
  [ -n "$f" ] || { continue; }
  rel="${f#$KSRC/}"
  dst="$MODDIR/$rel"
  mkdir -p "$(dirname "$dst")"
  case "$f" in
    *.zst) zstd -dq -o "${dst%.zst}" "$f" 2>/dev/null && copied=$((copied+1)) ;;
    *.xz)  xz -dc "$f" > "${dst%.xz}" && copied=$((copied+1)) ;;
    *.gz)  gzip -dc "$f" > "${dst%.gz}" && copied=$((copied+1)) ;;
    *)     cp -f "$f" "$dst" && copied=$((copied+1)) ;;
  esac
done
log "已复制 $copied 个模块（解压为明文 .ko，busybox modprobe 吃不了 zst）"

# 生成 modules.dep（depmod 在 initramfs 树内跑）
if [ "$copied" -gt 0 ]; then
  depmod -b "$TREE" "$KVER" 2>/dev/null && log "modules.dep 已生成" || warn "depmod 有告警"
  cp -f "$KSRC/modules.builtin" "$MODDIR/" 2>/dev/null || true
fi
find "$MODDIR" -name '*.ko' | sed 's|.*/||' | sort | tr '\n' ' ' | head -c 600; echo

step "打包 cpio.gz"
mkdir -p "$ISODIR/live"
( cd "$TREE" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 ) > "$ISODIR/live/initrd.img"
[ -s "$ISODIR/live/initrd.img" ] || die "initrd.img 生成失败"
log "initrd.img: $(du -h "$ISODIR/live/initrd.img" | cut -f1)"
step "initramfs 完成"
