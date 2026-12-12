#!/bin/bash
# ============================================================
#  底座系统 —— 硬件可行性探测（只读，不改任何配置）
#  用法: sudo bash probe-hardware.sh [输出.json]
#  判定: A 直通完美 / B 需 ACS override 或运行时解绑 / C 只能全仿真 / D 不可用
# ============================================================
set -u
JSON="${1:-$(pwd)/hw-report.json}"

say()  { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }
ok()   { printf '  \033[1;32m[OK]\033[0m %s\n' "$*"; }
bad()  { printf '  \033[1;31m[NO]\033[0m %s\n' "$*"; }
warn() { printf '  \033[1;33m[!!]\033[0m %s\n' "$*"; }

[ "$(id -u)" -eq 0 ] || { echo "需要 root: sudo bash $0"; exit 1; }

KV=()
add() { KV+=("\"$1\": $2"); }

# ---------- 1. 平台 ----------
say "平台"
CPU_MODEL=$(awk -F: '/model name/{sub(/^ /,"",$2);print $2;exit}' /proc/cpuinfo)
CPU_VENDOR=$(awk -F: '/vendor_id/{gsub(/ /,"",$2);print $2;exit}' /proc/cpuinfo)
CHASSIS=$(cat /sys/class/dmi/id/chassis_type 2>/dev/null || echo 0)
SYS_VENDOR=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo unknown)
PRODUCT=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo unknown)
VIRT=$(systemd-detect-virt 2>/dev/null | head -n1)
[ -z "$VIRT" ] && VIRT=none
MEM_MB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 ))
case "$CHASSIS" in
  8|9|10|14) FORM=laptop ;;
  23)        FORM=server ;;
  *)         FORM=desktop ;;
esac
echo "  CPU    : $CPU_MODEL ($CPU_VENDOR)"
echo "  整机   : $SYS_VENDOR $PRODUCT   chassis=$CHASSIS ($FORM)"
echo "  虚拟化 : $VIRT"
echo "  内存   : $MEM_MB MB"
add cpu_model      "\"$CPU_MODEL\""
add chassis        "$CHASSIS"
add product        "\"$SYS_VENDOR $PRODUCT\""
add form           "\"$FORM\""
add virt_layer     "\"$VIRT\""
add mem_mb         "$MEM_MB"

# ---------- 2. CPU 虚拟化 ----------
say "CPU 硬件虚拟化"
FLAGS=$(grep -m1 '^flags' /proc/cpuinfo)
VENDOR_EXT=none
if echo "$FLAGS" | grep -qw vmx; then VENDOR_EXT=intel; ok "Intel VT-x (vmx)"
elif echo "$FLAGS" | grep -qw svm; then VENDOR_EXT=amd; ok "AMD-V (svm)"
else bad "无 VT-x / AMD-V"; fi
add cpu_virt "\"$VENDOR_EXT\""

# ---------- 3. IOMMU ----------
say "IOMMU（直通的前提）"
NGRP=$(ls /sys/kernel/iommu_groups 2>/dev/null | wc -l)
NIOMMU=$(ls /sys/class/iommu 2>/dev/null | wc -l)
DMAR_FIX=""
if [ "$NGRP" -gt 0 ]; then
  ok "$NGRP 个 IOMMU 分组（$NIOMMU 个 IOMMU 硬件单元）"
  IOMMU_ON=1
else
  bad "0 个 IOMMU 分组 —— 直通不可用"
  if dmesg 2>/dev/null | grep -qi 'Disabling IOMMU for graphics'; then
    DMAR_FIX="chipset 明确禁用了显卡的 IOMMU（Intel iGPU DMAR quirk）"
    warn "$DMAR_FIX"
  fi
  if ! grep -qE 'intel_iommu=on|amd_iommu=on' /proc/cmdline; then
    warn "内核命令行没有 intel_iommu=on —— 先在固件里打开 VT-d，再加内核参数试一次"
  fi
  IOMMU_ON=0
fi
add iommu_groups "$NGRP"
add iommu_enabled "$IOMMU_ON"
[ -n "$DMAR_FIX" ] && add iommu_note "\"$DMAR_FIX\""

# ---------- 4. PCI 设备族 ----------
LSPCI_OK=1
command -v lspci >/dev/null || LSPCI_OK=0
if [ "$LSPCI_OK" -eq 0 ]; then
  bad "lspci 缺失 —— PCI 信息完全读不到，结论不可信"
  warn "先装：sudo apt-get install -y pciutils"
fi
add lspci_available "$LSPCI_OK"

say "显卡（直通主体）"
GPUS=()
if [ "$LSPCI_OK" -eq 1 ]; then
  while read -r a; do [ -n "$a" ] && GPUS+=("$a"); done \
    < <(lspci -Dn 2>/dev/null | awk '$2 ~ /^030[0-2]/ || $2 ~ /^0380/ {print $1}')
fi
echo "  显示类设备: ${#GPUS[@]} 个"
add gpu_count "${#GPUS[@]}"

CLEAN=0; POLLUTED=0
for a in "${GPUS[@]:-}"; do
  [ -z "$a" ] && continue
  NAME=$(lspci -s "$a" 2>/dev/null | sed 's/^[^ ]* //')
  GRP=$(basename "$(readlink -f "/sys/bus/pci/devices/$a/iommu_group" 2>/dev/null)" 2>/dev/null)
  echo "    $a  $NAME"
  if [ -z "$GRP" ] || [ ! -d "/sys/kernel/iommu_groups/$GRP" ]; then
    warn "      无 IOMMU 组 —— 此卡无法直通"
    continue
  fi
  MEMBERS=$(ls "/sys/kernel/iommu_groups/$GRP/devices/" 2>/dev/null | tr '\n' ' ')
  CNT=$(echo "$MEMBERS" | wc -w)
  ACS=$(lspci -vv -s "$a" 2>/dev/null | grep -o 'ACSCtl: [A-Za-z]*' | head -n1)
  echo "      group=$GRP 成员=$CNT [$MEMBERS] ${ACS:-ACSCtl:n/a}"
  add "gpu_${a//[:.]/_}" "\"$NAME|group=$GRP|members=$CNT\""
  if [ "$CNT" -le 2 ]; then
    CLEAN=$((CLEAN+1)); ok "      组干净，可直接直通"
  else
    POLLUTED=$((POLLUTED+1)); warn "      组内 $CNT 个设备，混入非显卡设备 → 需 ACS override"
  fi
done

say "网卡 / USB"
if [ "$LSPCI_OK" -eq 1 ]; then
  lspci -Dn 2>/dev/null | awk '$2 ~ /^02/ {printf "    网卡  %s  %s %s\n", $1, $2, $3}'
  lspci -Dn 2>/dev/null | awk '$2 ~ /^0c03/ {printf "    USB   %s  %s %s\n", $1, $2, $3}'
fi
NIC_CNT=$(lspci -Dn 2>/dev/null | awk '$2 ~ /^02/' | wc -l)
USB_CNT=$(lspci -Dn 2>/dev/null | awk '$2 ~ /^0c03/' | wc -l)
add nic_count "$NIC_CNT"
add usb_controllers "$USB_CNT"
[ "$NIC_CNT" -ge 2 ] && ok "网卡 $NIC_CNT 块（可一块直通客户机、一块留管理面）" \
                      || warn "只有 $NIC_CNT 块网卡 —— 直通网卡时管理面必须走虚拟桥"

# ---------- 5. 固件 ----------
say "固件"
if [ -d /sys/firmware/efi ]; then ok "UEFI 引导"; FW=uefi; else warn "Legacy BIOS 引导"; FW=bios; fi
add firmware "\"$FW\""
SB=0
if [ -d /sys/firmware/efi ]; then
  SBF=$(ls /sys/firmware/efi/efivars/SecureBoot-* 2>/dev/null | head -n1)
  [ -n "$SBF" ] && SB=$(od -An -t u1 "$SBF" 2>/dev/null | awk '{print $5}')
  [ "${SB:-0}" = "1" ] && warn "Secure Boot 已开启（自编内核未签名，需关闭）" || ok "Secure Boot 关闭"
fi
add secure_boot "${SB:-0}"

# ---------- 6. 判定 ----------
say "结论"
VERDICT=D; REASON=""
if [ "$VENDOR_EXT" = none ]; then
  VERDICT=D; REASON="CPU 无硬件虚拟化"
elif [ "$IOMMU_ON" -eq 0 ]; then
  VERDICT=C; REASON="有虚拟化但 IOMMU 不可用，只能全仿真（不承诺不可见）"
elif [ "$CLEAN" -gt 0 ]; then
  VERDICT=A; REASON="存在干净 IOMMU 组的显卡"
elif [ "$POLLUTED" -gt 0 ]; then
  VERDICT=B; REASON="显卡所在 IOMMU 组被污染，需 ACS override 或运行时解绑"
else
  VERDICT=C; REASON="没有可直通的显卡"
fi
case "$VERDICT" in
  A) ok   "A 级 —— $REASON" ;;
  B) warn "B 级 —— $REASON" ;;
  C) warn "C 级 —— $REASON" ;;
  D) bad  "D 级 —— $REASON" ;;
esac
add verdict "\"$VERDICT\""
add verdict_reason "\"$REASON\""

# ---------- 7. JSON ----------
{
  printf '{\n'
  n=${#KV[@]}
  for i in $(seq 0 $((n-1))); do
    if [ "$i" -lt "$((n-1))" ]; then printf '  %s,\n' "${KV[$i]}"
    else printf '  %s\n' "${KV[$i]}"; fi
  done
  printf '}\n'
} > "$JSON"
say "报告: $JSON"
