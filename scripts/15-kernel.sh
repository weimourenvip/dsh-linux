#!/bin/bash
# 阶段 2：编译内核 + 模块装进 rootfs
#   KCONFIG_MODE=debian     用 Debian 官方内核 config 当底（几千个驱动模块，推荐）
#   KCONFIG_MODE=defconfig  vanilla x86_64_defconfig（只有十几个模块，仅够虚拟机）
PROJECT_ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$PROJECT_ROOT/scripts/lib/common.sh"
need_root

KVER="$KERNEL_VERSION"
MAJMIN=$(echo "$KVER" | cut -d. -f1,2)
SERIES=$(echo "$KVER" | cut -d. -f1)
SRC="$KERNEL_SRC/linux-$KVER"
MODE="${KCONFIG_MODE:-debian}"
CONF="$KERNEL_SRC/debian-config-$MAJMIN.config"

step "内核 $KVER   配置基底=$MODE"
mkdir -p "$KERNEL_SRC" "$ISODIR/live" "$WORKDIR/boot"

# ---------- 源码 ----------
if [ ! -d "$SRC" ]; then
  TB="$KERNEL_SRC/linux-$KVER.tar.xz"
  URL="$KERNEL_MIRROR/v$SERIES.x/linux-$KVER.tar.xz"
  if ! tar -tf "$TB" >/dev/null 2>&1; then
    rm -f "$TB"
    log "下载 $URL"
    wget -c --tries=20 --timeout=30 --read-timeout=60 --waitretry=5 --progress=dot:giga \
      -O "$TB" "$URL" || die "下载失败：$URL"
    tar -tf "$TB" >/dev/null 2>&1 || die "tar 包损坏：$TB"
  fi
  log "解包 $(du -h "$TB" | cut -f1)"
  tar -C "$KERNEL_SRC" -xf "$TB" || die "解包失败"
fi
[ -d "$SRC" ] || die "源码目录不存在: $SRC"
cd "$SRC"

# ---------- 配置基底 ----------
if [ "$MODE" = debian ] && [ ! -s "$CONF" ]; then
  log "拉取 Debian $MAJMIN 系列内核 config（模块覆盖率的来源）"
  DEB=""; DEBMIRROR=""
  for M in https://mirrors.ustc.edu.cn/debian https://mirrors.tuna.tsinghua.edu.cn/debian https://deb.debian.org/debian; do
    # ${MAJMIN} 必须带花括号：$MAJMIN_ 会被当成变量名（下划线合法标识符字符）
    DEB=$(curl -s --max-time 60 "$M/pool/main/l/linux/" \
          | grep -oE "linux-config-${MAJMIN}_${MAJMIN}[.][0-9]+[^\"<>]*_amd64[.]deb" \
          | sort -uV | tail -n1 || true)
    if [ -n "$DEB" ]; then DEBMIRROR="$M"; break; fi
    warn "$M 未列出 config 包"
  done
  if [ -n "$DEB" ]; then
    log "选中 $DEB"
    DEBF="$KERNEL_SRC/linux-config.deb"
    rm -f "$DEBF"
    for i in 1 2 3 4 5; do
      curl -sL -C - --max-time 200 --retry 3 -o "$DEBF" "$DEBMIRROR/pool/main/l/linux/$DEB" || true
      dpkg-deb -I "$DEBF" >/dev/null 2>&1 && break
      sleep 2
    done
    if dpkg-deb -I "$DEBF" >/dev/null 2>&1; then
      rm -rf "$KERNEL_SRC/linux-config-x"
      dpkg-deb -x "$DEBF" "$KERNEL_SRC/linux-config-x"
      C=$(find "$KERNEL_SRC/linux-config-x" -type f -name "config.*amd64*" \
          | grep -viE "cloud|rt-amd64" | head -n1 || true)
      if [ -n "$C" ]; then
        case "$C" in
          *.xz) xz -dc "$C" > "$CONF" ;;
          *.gz) gzip -dc "$C" > "$CONF" ;;
          *)    cp -f "$C" "$CONF" ;;
        esac
        log "已取到 $(basename "$C")"
      else
        warn "包里没有 amd64 config"
      fi
    else
      warn "config 包下载/校验失败"
    fi
  else
    warn "没找到 linux-config-$MAJMIN，退回 defconfig"
  fi
fi

if [ -s "$CONF" ]; then
  cp -f "$CONF" .config
  log "基底: Debian $MAJMIN   模块项 $(grep -cE '^CONFIG_..*=m$' .config) 个"
else
  warn "用 vanilla defconfig —— 模块极少，物理机会缺网卡/蓝牙驱动"
  make defconfig
fi

step "叠加本项目配置片段"
while IFS= read -r line; do
  case "$line" in ''|'#'*) continue ;; esac
  ./scripts/config --set-val "${line%%=*}" "${line#*=}" 2>/dev/null || true
done < "$PROJECT_ROOT/kernel/config-fragment"
make olddefconfig >/dev/null

step "校验关键项"
BAD=0
for c in CONFIG_SQUASHFS=y CONFIG_SQUASHFS_XATTR=y CONFIG_BLK_DEV_LOOP=y \
         CONFIG_OVERLAY_FS=y CONFIG_SERIAL_8250_CONSOLE=y CONFIG_DEVTMPFS=y CONFIG_MODULES=y; do
  if grep -qx "$c" .config; then log "  ok   $c"; else warn "  缺失 $c"; BAD=1; fi
done
[ "$BAD" -eq 0 ] || warn "有关键项未满足，结果可能异常"
log "最终配置: $(grep -cE '^CONFIG_..*=m$' .config) 个 =m 模块项"

step "编译 (jobs=$KERNEL_JOBS，这一版要编几千个模块，预计 1.5~3 小时)"
make -j"$KERNEL_JOBS" bzImage modules

step "安装模块到 rootfs"
if [ -d "$ROOTFS/lib/modules" ]; then
  for d in "$ROOTFS"/lib/modules/*; do
    [ "$(basename "$d")" = "$KVER" ] || rm -rf "$d"
  done
fi
make modules_install INSTALL_MOD_PATH="$ROOTFS" >/dev/null
depmod -b "$ROOTFS" "$KVER" || warn "depmod 失败"
install -Dm644 arch/x86/boot/bzImage "$ISODIR/live/vmlinuz"
# 同时装进 rootfs/boot —— 装到硬盘后 grub 需要从这里找内核
install -Dm644 arch/x86/boot/bzImage "$ROOTFS/boot/vmlinuz-$KVER"
install -Dm644 System.map             "$ROOTFS/boot/System.map-$KVER"
install -Dm644 .config                "$ROOTFS/boot/config-$KVER"
install -Dm644 System.map "$WORKDIR/boot/System.map-$KVER"
install -Dm644 .config "$WORKDIR/boot/config-$KVER"
log "vmlinuz: $(du -h "$ISODIR/live/vmlinuz" | cut -f1)"
log "模块数: $(find "$ROOTFS/lib/modules/$KVER" -name '*.ko*' | wc -l)"
log "模块体积: $(du -sh "$ROOTFS/lib/modules/$KVER" | cut -f1)"
step "内核完成"
