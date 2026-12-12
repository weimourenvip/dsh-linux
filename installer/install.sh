#!/bin/bash
# MyLinux base installer
#   - choose target disk
#   - custom partition sizes
#   - separate DATA partition for guest images (survives base upgrade)
#   - BASE marker so guests can never wipe it
set -euo pipefail
export LC_ALL=C

MEDIA=${MEDIA:-/run/live/medium}
SRC=/
MARKER=MYLINUX

ANS=""; AUTO_YES=0; PURGE_GUI=0
while [ $# -gt 0 ]; do
  case "$1" in
    --answers) ANS="${2:-}"; shift 2 ;;
    --yes) AUTO_YES=1; shift ;;
    --purge-gui) PURGE_GUI=1; shift ;;
    --force) AUTO_YES=1; FORCE_WIPE=1; shift ;;
    *) shift ;;
  esac
done
say()  { printf "\n==> %s\n" "$*"; }

# pick VAR "prompt" "default" —— 变量已预设(来自 answers)就不再提问
pick() {
  local var="$1" p="$2" d="${3:-}" cur a
  eval "cur=\${$var-}"
  if [ -n "$cur" ]; then return 0; fi
  printf "    %s%s: " "$p" "${d:+ [$d]}"
  read -r a
  eval "$var=\${a:-\$d}"
}
info() { printf "    %s\n" "$*"; }
warn() { printf "    [WARN] %s\n" "$*"; }
die()  { printf "\n!!! %s\n" "$*" >&2; exit 1; }
ask()  { local p="$1" d="${2:-}" a; printf "    %s%s: " "$p" "${d:+ [$d]}"; read -r a; echo "${a:-$d}"; }

# 安全解析 answers（不 source，避免 "CONFIRM=erase /dev/sda" 这类值被当成命令）
if [ -n "$ANS" ] && [ -f "$ANS" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    k="${line%%=*}"; v="${line#*=}"
    v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
    case "$k" in
      TARGET_DISK|PLAN|ESP_MB|BIOS_MB|SWAP_MB|BASE_MB|DATA_MB|HOSTNAME|BOOT_MODE|FORCE|KEEP_DATA) eval "A_$k=\$v" ;;
      CONFIRM) A_CONFIRM="$v" ;;
      *) : ;;
    esac
  done < "$ANS"
  info "answers loaded from $ANS"
fi

[ "$(id -u)" -eq 0 ] || die "run as root"
for c in sgdisk mkfs.ext4 mkfs.vfat mkswap rsync blkid grub-install; do
  command -v "$c" >/dev/null || die "missing $c"
done

# ---------- 1. pick disk ----------
say "Available disks"
printf "    %-14s %-9s %-22s %s\n" DEVICE SIZE MODEL FLAGS
DISKS=()
while read -r name size model; do
  dev="/dev/$name"
  flags=""
  if sgdisk -p "$dev" 2>/dev/null | grep -qi "$MARKER"; then flags="HAS-BASE"; fi
  if lsblk -no MOUNTPOINT "$dev" 2>/dev/null | grep -q "^/$"; then flags="$flags MOUNTED"; fi
  printf "    %-14s %-9s %-22s %s\n" "$dev" "$size" "${model:-unknown}" "$flags"
  DISKS+=("$dev")
done < <(lsblk -dn -o NAME,SIZE,MODEL | awk '$1 !~ /^(loop|sr|zram|ram)/')

[ "${#DISKS[@]}" -gt 0 ] || die "no installable disk found"
echo ""
TARGET_DISK="${A_TARGET_DISK:-}"; [ -z "$TARGET_DISK" ] && { printf "    install to which disk (/dev/sdX) [%s]: " "${DISKS[0]}"; read -r TARGET_DISK; TARGET_DISK="${TARGET_DISK:-${DISKS[0]}}"; }
[ -b "$TARGET_DISK" ] || die "not a block device: $TARGET_DISK"

# 目标盘上已有 MyLinux 底座时：允许重装，但必须二次确认（防止误擦）
ALREADY_BASE=0
if sgdisk -p "$TARGET_DISK" 2>/dev/null | grep -qi "$MARKER"; then
  ALREADY_BASE=1
  EXIST_DATA=$(sgdisk -p "$TARGET_DISK" 2>/dev/null | grep -i "${MARKER}-DATA" | awk "{print \$1}")
  warn "This disk ALREADY CONTAINS a MyLinux base."
  [ -n "$EXIST_DATA" ] && info "existing guest data partition: #$EXIST_DATA (${MARKER}-DATA)"
  if [ "${A_FORCE:-0}" = "1" ] || [ "${FORCE_WIPE:-0}" = "1" ]; then
    info "forced overwrite (unattended)"
  else
    warn "Reinstalling will DELETE the base system and its configuration."
    [ -n "$EXIST_DATA" ] && info "You may keep the guest data partition (choose KEEP_DATA below)."
    printf "    type EXACTLY \"reinstall %s\" to continue: " "$TARGET_DISK"
    read -r REINSTALL_CONFIRM
    [ "$REINSTALL_CONFIRM" = "reinstall $TARGET_DISK" ] || die "aborted (nothing changed)"
  fi
fi

# 是否保留客户机数据分区
KEEP_DATA="${A_KEEP_DATA:-}"
if [ "$ALREADY_BASE" = "1" ] && [ -n "$EXIST_DATA" ] && [ -z "$KEEP_DATA" ] && [ "${FORCE_WIPE:-0}" != "1" ]; then
  say "Reinstall mode"
  echo "    1) keep guest data partition (VMs survive)  <- recommended"
  echo "    2) wipe everything"
  pick KEEP_DATA "choose" "1"
  KEEP_DATA=$( [ "$KEEP_DATA" = "1" ] && echo 1 || echo 0 )
fi
[ "${KEEP_DATA:-0}" = "1" ] && [ -z "${EXIST_DATA:-}" ] && KEEP_DATA=0
info "keep guest data: ${KEEP_DATA:-0}"

DISK_SIZE_G=$(blockdev --getsize64 "$TARGET_DISK" | awk '{printf "%d", $1/1024/1024/1024}')
info "disk size: ${DISK_SIZE_G}G"

# ---------- 2. partition plan ----------
say "Partition plan"
echo "    1) Auto        : EFI 512M + BIOS 2M + swap + base 30G + data (rest)"
echo "    2) Auto no data: EFI 512M + BIOS 2M + swap + base (rest)   [guests share base]"
echo "    3) Custom      : enter every size yourself"
PLAN="${A_PLAN:-}"; pick PLAN "choose plan" "1"

# 默认值只在交互分支里给；answers 提供的值存于 A_*

if [ "$PLAN" = "1" ]; then
  SWAP_MB=$(( DISK_SIZE_G > 32 ? 4096 : DISK_SIZE_G * 1024 / 8 ))
  SWAP_MB=$(( SWAP_MB > 8192 ? 8192 : SWAP_MB ))
  BASE_MB=30720
  [ $(( BASE_MB + ESP_MB + BIOS_MB + SWAP_MB + 2048 )) -lt $(( DISK_SIZE_G * 1024 )) ] \
    || die "disk too small for plan 1 (need > 38G). use plan 3."
  DATA_MB=0   # 0 = use all remaining
elif [ "$PLAN" = "3" ]; then
  ESP_MB="${A_ESP_MB:-}"; BIOS_MB="${A_BIOS_MB:-}"; SWAP_MB="${A_SWAP_MB:-}"; BASE_MB="${A_BASE_MB:-}"; DATA_MB="${A_DATA_MB:-}"
  pick ESP_MB "EFI size MB" "512"
  pick BIOS_MB "BIOS boot size MB" "2"
  pick SWAP_MB "swap size MB (0=none)" "4096"
  pick BASE_MB "base root size MB" "30720"
  pick DATA_MB "data (guests) size MB (0=rest, -1=none)" "0"
else
  SWAP_MB=$(( DISK_SIZE_G * 1024 / 8 > 8192 ? 8192 : DISK_SIZE_G * 1024 / 8 ))
  BASE_MB=0; DATA_MB=-1
fi

# ---------- 2b. boot mode ----------
BOOT_MODE="${A_BOOT_MODE:-}"
if [ -z "$BOOT_MODE" ]; then
  say "Boot mode"
  echo "    1) both   : UEFI + Legacy (recommended, works on almost everything)"
  echo "    2) uefi   : UEFI only   (modern machines, needs ESP)"
  echo "    3) bios   : Legacy BIOS only (old machines / industrial PCs)"
  pick BOOT_MODE "choose boot mode" "1"
  case "$BOOT_MODE" in
    1|both) BOOT_MODE=both ;;
    2|uefi) BOOT_MODE=uefi ;;
    3|bios) BOOT_MODE=bios ;;
    *) BOOT_MODE=both ;;
  esac
fi
case "$BOOT_MODE" in both|uefi|bios) ;; *) BOOT_MODE=both ;; esac
info "boot mode: $BOOT_MODE"

echo ""
info "target : $TARGET_DISK (${DISK_SIZE_G}G)"
info "EFI    : ${ESP_MB}M"
info "BIOS   : ${BIOS_MB}M"
info "swap   : ${SWAP_MB}M"
info "base   : ${BASE_MB:-rest}M"
info "data   : $( [ "$DATA_MB" = "-1" ] && echo "none" || { [ "$DATA_MB" = "0" ] && echo "rest" || echo "${DATA_MB}M"; } )"
echo ""
warn "ALL DATA ON $TARGET_DISK WILL BE DESTROYED"
if [ "$AUTO_YES" -ne 1 ]; then
  if [ -n "${A_CONFIRM:-}" ]; then
    [ "$A_CONFIRM" = "erase $TARGET_DISK" ] || die "confirm mismatch"
  else
    printf "    type EXACTLY \"erase %s\" to continue: " "$TARGET_DISK"
    read -r CONFIRM
    [ "$CONFIRM" = "erase $TARGET_DISK" ] || die "aborted"
  fi
fi

# ---------- 3. partition ----------
say "Partitioning"
umount -R "$TARGET_DISK"?* 2>/dev/null || true
if [ "${KEEP_DATA:-0}" = "1" ]; then
  # ---- 重装并保留客户机数据分区 ----
  say "Keeping existing guest data partition #$EXIST_DATA"
  DATA_START=$(sgdisk -i "$EXIST_DATA" "$TARGET_DISK" | sed -n "s/.*First sector: \([0-9]*\).*/\1/p" | head -n1)
  [ -n "$DATA_START" ] || die "cannot read data partition start sector"
  info "data partition starts at sector $DATA_START"
  # 先算空间够不够（在动分区表之前！）
  AVAIL_SECT=$(( DATA_START - 2048 ))
  AVAIL_MB=$(( AVAIL_SECT / 2048 ))
  if [ "$BASE_MB" -gt 0 ]; then
    NEED_MB=$(( ESP_MB + BIOS_MB + SWAP_MB + BASE_MB + 8 ))
  else
    NEED_MB=$(( ESP_MB + BIOS_MB + SWAP_MB + 1024 ))   # base 用剩余空间时才需要最小值
  fi
  info "available before data: ${AVAIL_MB}M, requested base layout: ${NEED_MB}M"
  if [ "$NEED_MB" -gt "$AVAIL_MB" ]; then
    die "not enough space before the guest data partition: need ${NEED_MB}M but only ${AVAIL_MB}M. Reduce base/swap (or wipe everything). NOTHING has been changed."
  fi
  # 到这里才允许动分区表
  for i in 1 2 3 4 5 6 7 8 9; do
    [ "$i" = "$EXIST_DATA" ] && continue
    sgdisk -d "$i" "$TARGET_DISK" >/dev/null 2>&1 || true
  done
  cur=2048
  mkpart() {  # $1 type  $2 name  $3 sizeMB (0 = use all space before data)
    local t="$1" nm="$2" mb="$3" end
    if [ "$mb" -gt 0 ]; then end=$(( cur + mb * 2048 - 1 )); else end=$(( DATA_START - 2048 )); fi
    [ "$end" -ge "$DATA_START" ] && die "requested sizes do not fit before the data partition (need smaller base/swap)"
    sgdisk -n "$n:${cur}:${end}" -t "$n:$t" -c "$n:${MARKER}-$nm" "$TARGET_DISK" >/dev/null
    cur=$(( (end + 2048) / 2048 * 2048 ))
  }
  n=1; mkpart ef00 EFI  "$ESP_MB";  ESP_PART=1;  n=2
  mkpart ef02 BIOS "$BIOS_MB";      BIOS_PART=2; n=3
  if [ "$SWAP_MB" -gt 0 ]; then mkpart 8200 SWAP "$SWAP_MB"; SWAP_PART=3; n=4; fi
  if [ "$BASE_MB" -gt 0 ]; then mkpart 8300 BASE "$BASE_MB"; else mkpart 8300 BASE 0; fi
  BASE_PART=$n
  DATA_PART=$EXIST_DATA
  info "reused data partition #$DATA_PART (guest images preserved)"
else
  sgdisk --zap-all "$TARGET_DISK" >/dev/null
  n=1
  sgdisk -n "$n:0:+${ESP_MB}M"  -t "$n:ef00" -c "$n:${MARKER}-EFI"      "$TARGET_DISK" >/dev/null; ESP_PART=$n; n=$((n+1))
  sgdisk -n "$n:0:+${BIOS_MB}M" -t "$n:ef02" -c "$n:${MARKER}-BIOS"     "$TARGET_DISK" >/dev/null; BIOS_PART=$n; n=$((n+1))
  if [ "$SWAP_MB" -gt 0 ]; then
    sgdisk -n "$n:0:+${SWAP_MB}M" -t "$n:8200" -c "$n:${MARKER}-SWAP" "$TARGET_DISK" >/dev/null; SWAP_PART=$n; n=$((n+1))
  fi
  if [ "$BASE_MB" -gt 0 ]; then
    sgdisk -n "$n:0:+${BASE_MB}M" -t "$n:8300" -c "$n:${MARKER}-BASE" "$TARGET_DISK" >/dev/null
  else
    if [ "$DATA_MB" = "-1" ]; then
      sgdisk -n "$n:0:0" -t "$n:8300" -c "$n:${MARKER}-BASE" "$TARGET_DISK" >/dev/null
    else
      sgdisk -n "$n:0:+$(( DISK_SIZE_G * 1024 - ESP_MB - BIOS_MB - SWAP_MB - 2048 ))M" -t "$n:8300" -c "$n:${MARKER}-BASE" "$TARGET_DISK" >/dev/null
    fi
  fi
  BASE_PART=$n; n=$((n+1))
  if [ "$DATA_MB" != "-1" ]; then
    sgdisk -n "$n:0:0" -t "$n:8300" -c "$n:${MARKER}-DATA" "$TARGET_DISK" >/dev/null; DATA_PART=$n
  fi
fi
sgdisk -p "$TARGET_DISK" | tail -n +3 | sed "s/^/    /"
partprobe "$TARGET_DISK" 2>/dev/null || true
sleep 1
wait_part() {
  local p="$1" i
  for i in $(seq 1 40); do [ -b "$p" ] && return 0; sleep 0.5; done
  return 1
}
for pn in $ESP_PART $BASE_PART ${SWAP_PART:-} ${DATA_PART:-}; do
  [ -n "$pn" ] || continue
  wait_part "${TARGET_DISK}${pn}" || wait_part "${TARGET_DISK}p${pn}" || warn "partition $pn not ready"
done
info "partition devices ready"

part() { echo "${TARGET_DISK}$( [ "${TARGET_DISK##*/}" = "${TARGET_DISK##*[0-9]}" ] && echo "" || echo "" )$1"; }
if [ -b "${TARGET_DISK}${ESP_PART}" ]; then P() { echo "${TARGET_DISK}$1"; }; else P() { echo "${TARGET_DISK}p$1"; }; fi

# ---------- 4. filesystems ----------
say "Creating filesystems"
mkfs.vfat -F32 -n MYLINUX-EFI "$(P $ESP_PART)" >/dev/null
info "EFI  $(P $ESP_PART) vfat"
[ "$SWAP_MB" -gt 0 ] && { mkswap -L MYLINUX-SWAP "$(P $SWAP_PART)" >/dev/null; info "SWAP $(P $SWAP_PART)"; }
mkfs.ext4 -F -L MYLINUX-BASE -m 1 "$(P $BASE_PART)" >/dev/null
info "BASE $(P $BASE_PART) ext4"
if [ "$DATA_MB" != "-1" ] && [ "${KEEP_DATA:-0}" != "1" ]; then
  mkfs.ext4 -F -L MYLINUX-DATA -m 1 "$(P $DATA_PART)" >/dev/null; info "DATA $(P $DATA_PART) ext4"
elif [ "${KEEP_DATA:-0}" = "1" ]; then
  info "DATA $(P $DATA_PART) kept as-is (guest images preserved)"
fi

# ---------- 5. copy root ----------
say "Copying base root filesystem"
ROOTMNT=/mnt/target-root; EFIMNT=/mnt/target-efi; DATAMNT=/mnt/target-data
mkdir -p "$ROOTMNT" "$EFIMNT" "$DATAMNT"
mount "$(P $BASE_PART)" "$ROOTMNT"
mount "$(P $ESP_PART)"  "$EFIMNT"
[ "$DATA_MB" != "-1" ] && mount "$(P $DATA_PART)" "$DATAMNT"

rsync -aHAXx --numeric-ids --info=progress2 \
  --exclude=/proc --exclude=/sys --exclude=/dev --exclude=/run --exclude=/tmp \
  --exclude=/mnt --exclude=/media --exclude=/var/lib/mylinux \
  --exclude=/boot/efi \
  / "$ROOTMNT/"

mkdir -p "$ROOTMNT"/{proc,sys,dev,run,tmp,mnt,media,boot/efi,var/lib/mylinux,var/lib/mylinux/vms,var/lib/mylinux/iso,var/lib/mylinux/upgrade}
chmod 1777 "$ROOTMNT/tmp"
[ "$DATA_MB" != "-1" ] && [ "${KEEP_DATA:-0}" != "1" ] && rsync -a "$DATAMNT/" "$ROOTMNT/var/lib/mylinux/" 2>/dev/null || true

# ---------- 6. fstab ----------
say "Writing /etc/fstab"
UUID_ROOT=$(blkid -s UUID -o value "$(P $BASE_PART)")
UUID_ESP=$(blkid -s UUID -o value "$(P $ESP_PART)")
{
  echo "# <file system>                             <mount point>  <type> <options>       <dump> <pass>"
  echo "UUID=$UUID_ROOT  /              ext4  errors=remount-ro  0 1"
  echo "UUID=$UUID_ESP   /boot/efi      vfat  umask=0077         0 1"
  if [ "$SWAP_MB" -gt 0 ]; then echo "UUID=$(blkid -s UUID -o value "$(P $SWAP_PART)")  none  swap  sw  0 0"; fi
  if [ "$DATA_MB" != "-1" ]; then echo "UUID=$(blkid -s UUID -o value "$(P $DATA_PART)")  /var/lib/mylinux  ext4  defaults,noatime  0 2"; fi
} > "$ROOTMNT/etc/fstab"
sed "s/^/    /" "$ROOTMNT/etc/fstab"

# ---------- 7. base config ----------
say "Base configuration"
mkdir -p "$ROOTMNT/etc/mylinux"
echo "normal" > "$ROOTMNT/etc/mylinux/mode"
cat > "$ROOTMNT/etc/mylinux/upgrade.conf" <<'UC'
# 底座升级通道（升级只重写 BASE 分区，DATA 分区不动）
BASE_LABEL=MYLINUX-BASE
DATA_LABEL=MYLINUX-DATA
UPGRADE_DIR=/var/lib/mylinux/upgrade
UC
cat > "$ROOTMNT/etc/mylinux/install.json" <<JSON
{
  "installed_at": "$(date -Is)",
  "disk": "$TARGET_DISK",
  "base_part": "$(P $BASE_PART)",
  "data_part": "$( [ "$DATA_MB" != "-1" ] && P $DATA_PART || echo none )",
  "esp_part": "$(P $ESP_PART)",
  "plan": "$PLAN"
}
JSON
info "install.json / upgrade.conf written"

# ---------- 8. chroot setup ----------
say "Configuring installed system"
for m in dev dev/pts proc sys; do mount --bind /$m "$ROOTMNT/$m" 2>/dev/null || mount -t ${m%%s*}fs ${m%%s*}fs "$ROOTMNT/$m" 2>/dev/null || true; done
cp -f /etc/resolv.conf "$ROOTMNT/etc/resolv.conf" 2>/dev/null || true

hostnamectl --root "$ROOTMNT" set-hostname mylinux 2>/dev/null || echo mylinux > "$ROOTMNT/etc/hostname"
chroot "$ROOTMNT" bash -c "ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime 2>/dev/null || true"
chroot "$ROOTMNT" bash -c "id demo >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo demo"
chroot "$ROOTMNT" bash -c "echo 'demo:demo' | chpasswd"
chroot "$ROOTMNT" bash -c "usermod -aG kvm,audio,video,plugdev demo 2>/dev/null || true"

# 目标系统不留图形界面（向导只在 live 阶段用）
if [ -f "$ROOTMNT/etc/mylinux/gui-packages.list" ]; then
  say "Removing GUI from installed system (setup-only)"
  chroot "$ROOTMNT" bash -c 'export DEBIAN_FRONTEND=noninteractive; PKGS=$(cat /etc/mylinux/gui-packages.list 2>/dev/null | tr "\n" " "); [ -n "$PKGS" ] && apt-get purge -y $PKGS >/dev/null 2>&1; apt-get autoremove -y >/dev/null 2>&1; true'
  rm -rf "$ROOTMNT/opt/mylinux-setup" 2>/dev/null || true
  rm -f "$ROOTMNT/etc/systemd/system/mylinux-setup.service" \
        "$ROOTMNT/etc/systemd/system/multi-user.target.wants/mylinux-setup.service"
  rm -f "$ROOTMNT/usr/local/bin/setup-wizard"
  rm -f "$ROOTMNT/usr/local/bin/mylinux-setup-autostart" "$ROOTMNT/usr/local/bin/gui-setup" \
        "$ROOTMNT/usr/local/bin/gui-teardown"
  rm -f "$ROOTMNT/etc/mylinux/gui-packages.list"
  info "GUI packages purged from target"
fi

say "Regenerating initramfs"
chroot "$ROOTMNT" bash -c "update-initramfs -u -k all 2>&1 | tail -n 3" || warn "initramfs update failed"

# ---------- 9. bootloader ----------
say "Installing bootloader (mode: $BOOT_MODE)"

install_bios() {
  info "grub -> MBR / BIOS (i386-pc)"
  chroot "$ROOTMNT" bash -c "grub-install --target=i386-pc --recheck $TARGET_DISK 2>&1 | tail -n 3" \
    && info "BIOS bootloader OK" || warn "BIOS grub-install failed"
}

install_uefi() {
  mountpoint -q "$ROOTMNT/boot/efi" || mount "$(P $ESP_PART)" "$ROOTMNT/boot/efi"
  [ -d "$ROOTMNT/sys/firmware/efi/efivars" ] && mountpoint -q "$ROOTMNT/sys/firmware/efi/efivars" \
    || mount --bind /sys/firmware/efi/efivars "$ROOTMNT/sys/firmware/efi/efivars" 2>/dev/null || true
  # --removable 写 EFI/BOOT/BOOTX64.EFI，不依赖 NVRAM 项，固件保底路径必定能找到
  info "grub -> ESP (x86_64-efi, removable fallback)"
  chroot "$ROOTMNT" bash -c "grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=MyLinux --removable --recheck 2>&1 | tail -n 3" \
    && info "UEFI x86_64 bootloader OK" || warn "UEFI x86_64 grub-install failed"
  # 32 位 UEFI（Atom / Bay Trail 平板）：必须另写 BOOTIA32.EFI，否则那类机器起不来
  if chroot "$ROOTMNT" test -d /usr/lib/grub/i386-efi; then
    chroot "$ROOTMNT" bash -c "grub-install --target=i386-efi --efi-directory=/boot/efi --bootloader-id=MyLinux --removable --recheck 2>&1 | tail -n 3" \
      && info "UEFI i386 bootloader OK (BOOTIA32.EFI)" || warn "UEFI i386 grub-install failed"
  else
    warn "grub-efi-ia32-bin 缺失，32 位 UEFI 机器将无法启动"
  fi
  # 若 live 本身是 UEFI 启动，再补一个正规 NVRAM 启动项
  if [ -d /sys/firmware/efi ]; then
    chroot "$ROOTMNT" bash -c "grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=MyLinux --recheck 2>&1 | tail -n 2" \
      && info "NVRAM entry added" || warn "NVRAM entry skipped"
  else
    info "live is legacy-booted: no NVRAM entry (removable path is enough)"
  fi
}

case "$BOOT_MODE" in
  bios) install_bios ;;
  uefi) install_uefi ;;
  *)    install_bios; install_uefi ;;
esac

chroot "$ROOTMNT" bash -c "update-grub 2>&1 | tail -n 5" || warn "update-grub failed"

# 记录引导模式，方便以后 boot-repair 切换
echo "$BOOT_MODE" > "$ROOTMNT/etc/mylinux/boot-mode"

# ---------- 10. done ----------
say "Syncing"
sync
umount -R "$ROOTMNT/dev" 2>/dev/null || true
for d in "$DATAMNT" "$EFIMNT" "$ROOTMNT"; do mountpoint -q "$d" && umount "$d" || true; done

say "Install complete"
info "base   : $(P $BASE_PART)"
info "data   : $( [ "$DATA_MB" != "-1" ] && P $DATA_PART || echo "none (guests share base partition)")"
echo ""
info "next: remove the installer medium and reboot"
info "the base menu will then offer guest install / start"
