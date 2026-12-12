#!/bin/bash
# autotest3 —— 构建完成后自动启动 ISO、逐项断言、结论落盘
set -u
W=/home/wei/build/linux-base
ISO=$W/out/mylinux-1.0-amd64.iso
SER=/home/wei/serial3.log
REP=/home/wei/AUTOTEST.txt
: > "$SER"; : > "$REP"
log(){ echo "[$(date '+%F %T')] $*" | tee -a "$REP"; }

log "等待构建结束（最长 4 小时）"
for i in $(seq 1 1440); do
  pgrep -f 'rebuild-vm[.]sh' >/dev/null 2>&1 || break
  sleep 10
done
sleep 5
log "构建结束"

if [ ! -s "$ISO" ]; then log "FAIL 没有 ISO"; tail -n 20 ~/rebuild-vm.log >> "$REP"; exit 1; fi
log "ISO $(du -h "$ISO" | cut -f1) sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"

log "启动 QEMU（串口可写）"
(
  sleep 40
  for i in 1 2 3 4 5 6; do printf '\n'; sleep 3; printf 'demo\n'; sleep 2; printf 'demo\n'; sleep 2; done
  sleep 4
  printf 'id -u; echo M1; ls /run/live/medium/live/filesystem.squashfs; echo M2; systemctl is-active ssh; echo M3; systemctl is-active serial-getty@ttyS0; echo M4; findmnt -no FSTYPE /; echo M5; uname -r; echo M6; ls /lib/modules/*/kernel/drivers/net/ethernet/realtek/r8169.ko* 2>/dev/null | head -n1; echo M7; ls /lib/modules/*/kernel/drivers/net/wireless/intel/iwlwifi/iwlwifi.ko* 2>/dev/null | head -n1; echo M8; find /lib/modules -name "*.ko*" | wc -l; echo M9; dmesg | grep -c "Xattrs in filesystem"; echo M10; head -1 /etc/os-release; echo END; sudo poweroff\n'
  sleep 70
) | timeout 300 qemu-system-x86_64 -enable-kvm -m 2048 -smp 2 \
    -cdrom "$ISO" -boot d -display none -vga std -monitor none \
    -serial stdio -no-reboot 2>&1 | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$SER"

CLEAN=$(cat "$SER")
log "串口行数 $(echo "$CLEAN" | wc -l)"
chk(){ if echo "$CLEAN" | grep -q "$2"; then log "  [PASS] $1"; else log "  [FAIL] $1"; fi; }
chk "systemd 接管"    "mylinux login"
chk "登录成功"        "demo@mylinux"
chk "内核 7.3.6"      "7.3.6"

v(){ echo "$CLEAN" | grep -A1 "^\$1\$" | tail -n1 | tr -d ' \r'; }
U=$(v M1); MED=$(v M2); SSH=$(v M3); GT=$(v M4); FS=$(v M5); KV=$(v M6)
R8=$(v M7); IW=$(v M8); KOC=$(v M9); XA=$(v M10)

log "  sudo uid        = ${U:-空}   $([ "$U" = 0 ] && echo PASS || echo FAIL)"
log "  介质可读        = ${MED:-空}   $([ -n "$MED" ] && echo PASS || echo FAIL)"
log "  ssh             = ${SSH:-空}   $([ "$SSH" = active ] && echo PASS || echo FAIL)"
log "  串口 getty      = ${GT:-空}   $([ "$GT" = active ] && echo PASS || echo FAIL)"
log "  根文件系统      = ${FS:-空}   $([ "$FS" = overlay ] && echo PASS || echo FAIL)"
log "  内核版本        = ${KV:-空}"
log "  r8169 模块      = ${R8:-空}   $([ -n "$R8" ] && echo PASS || echo FAIL)"
log "  iwlwifi 模块    = ${IW:-空}   $([ -n "$IW" ] && echo PASS || echo FAIL)"
log "  模块总数        = ${KOC:-空}   $([ "${KOC:-0}" -gt 500 ] 2>/dev/null && echo PASS || echo FAIL)"
log "  squashfs xattr 警告数 = ${XA:-空}   $([ "${XA:-9}" = 0 ] && echo PASS || echo FAIL)"
log "汇总 PASS=$(grep -c '\[PASS\]' "$REP") FAIL=$(grep -c '\[FAIL\]' "$REP")"
