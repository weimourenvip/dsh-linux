#!/bin/bash
# 阶段 6：组装 ISO
#   ISO_BOOTLOADER=isolinux  BIOS 用 isolinux（新主板、Ubuntu 官方方案）
#   ISO_BOOTLOADER=grub      BIOS 用 GRUB（老 Insyde/AMI BIOS 更兼容）
#   UEFI 两种都走 GRUB EFI 镜像
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

BOOT="${ISO_BOOTLOADER:-isolinux}"

step "检查产物"
for f in "$ISODIR/live/vmlinuz" "$ISODIR/live/initrd.img" "$ISODIR/live/filesystem.squashfs"; do
  [ -s "$f" ] || die "缺少 $f"
  log "$(du -h "$f" | cut -f1)	$f"
done

# ---------- 安装器与说明 ----------
step "打包 installer 与说明"
rm -rf "$ISODIR/installer"
if [ -d "$PROJECT_ROOT/installer" ]; then
  cp -a "$PROJECT_ROOT/installer" "$ISODIR/installer"
  chmod +x "$ISODIR"/installer/*.sh 2>/dev/null || true
  log "installer: $(ls "$ISODIR/installer" | tr '\n' ' ')"
fi
cat > "$ISODIR/README.txt" <<README
$OS_NAME $OS_VERSION  -  live / installer 介质

安装到硬盘：  sudo bash /run/live/medium/installer/install.sh
无线联网：    sudo net-setup        （TUI，扫描 WiFi 输密码）
网络诊断：    net-status
AI 控制面：   http://<本机IP>:3080/   （首次在 Settings->Models 填 API Key）
串口控制台：  115200
README

step "生成菜单"
mkdir -p "$ISODIR/boot/grub"
sed -e "s|@OS_NAME@|$OS_NAME|g" -e "s|@OS_VERSION@|$OS_VERSION|g" \
    "$PROJECT_ROOT/live/grub.cfg" > "$ISODIR/boot/grub/grub.cfg"

# ---------- UEFI 镜像（两种后端共用）----------
step "构建 UEFI 引导镜像"
[ -d /usr/lib/grub/x86_64-efi ] || die "缺 grub-efi-amd64-bin"
grub-mkstandalone --format=x86_64-efi --output="$ISODIR/boot/grub/bootx64.efi" \
  --locales="" --fonts="" --themes="" \
  --modules="part_gpt part_msdos fat iso9660 normal linux search search_fs_file search_fs_uuid search_label echo test all_video gfxterm serial terminal configfile" \
  "boot/grub/grub.cfg=$ISODIR/boot/grub/grub.cfg" 2>&1 | tail -n 1
# 32 位 UEFI（Atom/Bay Trail 平板等）：同一 FAT 镜像里放 BOOTIA32.EFI 即可兼容
IA32_OK=0
if grub-mkstandalone --format=i386-efi --output=/tmp/_b32.efi \
     --locales="" --fonts="" --themes="" \
     --modules="part_gpt part_msdos fat iso9660 normal linux search search_fs_file search_fs_uuid search_label echo test all_video gfxterm serial terminal configfile" \
     "boot/grub/grub.cfg=$ISODIR/boot/grub/grub.cfg" >/dev/null 2>&1; then
  IA32_OK=1
  log "32 位 UEFI 引导镜像已生成"
else
  warn "32 位 UEFI 生成失败（缺 grub-efi-ia32-bin），跳过"
fi

EFIIMG="$ISODIR/boot/grub/efi.img"
rm -f "$EFIIMG"
# 16M：同时容纳 64 位与 32 位 EFI 引导程序
dd if=/dev/zero of="$EFIIMG" bs=1M count=16 status=none
mkfs.vfat -n EFI "$EFIIMG" >/dev/null
mmd -i "$EFIIMG" ::/EFI ::/EFI/BOOT
mcopy -i "$EFIIMG" "$ISODIR/boot/grub/bootx64.efi" ::/EFI/BOOT/BOOTX64.EFI

# 32 位 UEFI（Atom / Bay Trail 平板等）：必须放在同一个镜像里
if grub-mkstandalone --format=i386-efi --output=/tmp/_b32.efi \
     --locales="" --fonts="" --themes="" \
     --modules="part_gpt part_msdos fat iso9660 normal linux search search_fs_file search_fs_uuid search_label echo test all_video gfxterm serial terminal configfile" \
     "boot/grub/grub.cfg=$ISODIR/boot/grub/grub.cfg" >/dev/null 2>&1; then
  mcopy -i "$EFIIMG" /tmp/_b32.efi ::/EFI/BOOT/BOOTIA32.EFI
  log "32 位 UEFI 引导程序已加入 EFI 镜像"
  rm -f /tmp/_b32.efi
else
  warn "32 位 UEFI 生成失败（缺 grub-efi-ia32-bin），跳过"
fi

mcopy -i "$EFIIMG" "$ISODIR/boot/grub/grub.cfg" ::/EFI/BOOT/grub.cfg
log "efi.img $(du -h "$EFIIMG" | cut -f1)"


mkdir -p "$OUTDIR"

if [ "$BOOT" = grub ]; then
  # ---------- 后端 A：grub-mkrescue（BIOS 也走 GRUB）----------
  step "后端 grub：grub-mkrescue（BIOS+UEFI 都用 GRUB）"
  ISO="$OUTDIR/$OS_ID-$OS_VERSION-$ARCH-grub.iso"
  rm -f "$ISO"
  GRUB_ARGS=(-o "$ISO" "$ISODIR")
  grub-mkrescue --help 2>&1 | grep -q -- '--volid' && GRUB_ARGS=(--volid="$ISO_LABEL" "${GRUB_ARGS[@]}")
  grub-mkrescue "${GRUB_ARGS[@]}" || die "grub-mkrescue 失败"
else
  # ---------- 后端 B：isolinux ----------
  step "后端 isolinux：准备引导文件"
  ISO_BIN=""
  for c in /usr/lib/ISOLINUX/isolinux.bin /usr/lib/syslinux/isolinux.bin /usr/lib/syslinux/modules/bios/isolinux.bin; do
    [ -f "$c" ] && { ISO_BIN="$c"; break; }
  done
  [ -n "$ISO_BIN" ] || die "缺 isolinux.bin"
  MBDIR=""
  for c in /usr/lib/syslinux/modules/bios /usr/lib/syslinux; do
    [ -f "$c/ldlinux.c32" ] && { MBDIR="$c"; break; }
  done
  HDPFX=""
  for c in /usr/lib/ISOLINUX/isohdpfx.bin /usr/lib/syslinux/mbr/isohdpfx.bin; do
    [ -f "$c" ] && { HDPFX="$c"; break; }
  done
  mkdir -p "$ISODIR/isolinux"
  cp -f "$ISO_BIN" "$ISODIR/isolinux/isolinux.bin"
  for m in ldlinux.c32 menu.c32 libutil.c32 libcom32.c32; do
    [ -f "$MBDIR/$m" ] && cp -f "$MBDIR/$m" "$ISODIR/isolinux/"
  done
  sed -e "s|@OS_NAME@|$OS_NAME|g" -e "s|@OS_VERSION@|$OS_VERSION|g" \
      "$PROJECT_ROOT/live/isolinux.cfg" > "$ISODIR/isolinux/isolinux.cfg"

  step "xorriso 组装（BIOS=isolinux / UEFI=grub）"
  ISO="$OUTDIR/$OS_ID-$OS_VERSION-$ARCH.iso"
  rm -f "$ISO"
  XR=(-as mkisofs -iso-level 3 -full-iso9660-filenames -joliet -joliet-long -volid "$ISO_LABEL"
      -b isolinux/isolinux.bin -c isolinux/boot.cat -no-emul-boot -boot-load-size 4 -boot-info-table
      -eltorito-alt-boot -e boot/grub/efi.img -no-emul-boot -isohybrid-gpt-basdat)
  [ -n "$HDPFX" ] && XR+=(-isohybrid-mbr "$HDPFX")
  XR+=(-output "$ISO" "$ISODIR")
  xorriso "${XR[@]}" || die "xorriso 失败"
fi

[ -s "$ISO" ] || die "ISO 生成失败"
( cd "$OUTDIR" && sha256sum "$(basename "$ISO")" > "$(basename "$ISO").sha256" )

step "校验引导结构"
xorriso -indev "$ISO" -report_el_torito plain 2>/dev/null | grep -E 'El Torito img path' || true
ls -lh "$ISO"
log "BIOS=$BOOT / UEFI=grub"
