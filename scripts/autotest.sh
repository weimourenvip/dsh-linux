#!/bin/bash
# ============================================================
#  autotest.sh —— 无人值守自检尾巴
#  1. 等 rebuild.sh 跑完
#  2. 自动用 QEMU 串口启动 ISO
#  3. 登录进去逐项断言（sudo / 介质可读 / ssh / 串口 getty）
#  4. 结论写进 ~/build/AUTOTEST.txt
#  以 nohup 脱离会话运行，不需要任何人盯着
# ============================================================
set -u
W=/home/wei/build/linux-base
ISO=$W/out/mylinux-1.0-amd64.iso
SER=$HOME/qemu-serial.log
REP=$W/out/AUTOTEST.txt
mkdir -p "$W/out"

stamp() { date '+%F %T'; }
log() { echo "[$(stamp)] $*" | tee -a "$REP"; }

: > "$REP"
log "=== AUTOTEST 开始 ==="

log "等待 rebuild.sh 结束（最长 60 分钟）"
for i in $(seq 1 720); do
  pgrep -f 'rebuild[.]sh' >/dev/null 2>&1 || break
  sleep 5
done
sleep 3
log "rebuild 已结束"

if [ ! -f "$ISO" ]; then
  log "结果: FAIL —— 没有 ISO，构建失败"
  tail -n 25 "$HOME/rebuild.log" >> "$REP"
  exit 1
fi
log "ISO: $(du -h "$ISO" | cut -f1) $(sha256sum "$ISO" | cut -d' ' -f1)"

log "启动 QEMU（串口控制台，120 秒超时）"
(
  sleep 50; printf '\n'; sleep 10
  printf 'demo\n'; sleep 4; printf 'demo\n'; sleep 6
  printf 'echo ====P1; sudo -n id -u; echo ====P2; ls -l /run/live/medium/live/filesystem.squashfs 2>&1 | head -n1; echo ====P3; systemctl is-active ssh; echo ====P4; systemctl is-active serial-getty@ttyS0; echo ====P5; findmnt -no FSTYPE /; echo ====P6; cat /etc/os-release | head -n1; echo ====END; sudo poweroff\n'
  sleep 45
) | timeout 190 qemu-system-x86_64 -enable-kvm -m 2048 -smp 2 \
      -cdrom "$ISO" -boot d -display none -vga std -monitor none \
      -serial file:"$SER" -no-reboot >/dev/null 2>&1

log "QEMU 已退出，解析串口日志"
CLEAN=$(sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$SER" 2>/dev/null)

check() { # check 名称 模式
  if echo "$CLEAN" | grep -q "$2"; then log "  [PASS] $1"; else log "  [FAIL] $1"; fi
}
check "内核启动 (6.18)"          "Linux mylinux 6.18"
check "switch_root 成功"          "switch_root -> /sbin/init"
check "systemd 接管"              "mylinux login:"
check "登录成功"                  "SHELL-OK|demo@mylinux"

UID_LINE=$(echo "$CLEAN" | grep -A1 '====P1' | tail -n1 | tr -d '\r')
MED_LINE=$(echo "$CLEAN" | grep -A1 '====P2' | tail -n1 | tr -d '\r')
SSH_LINE=$(echo "$CLEAN" | grep -A1 '====P3' | tail -n1 | tr -d '\r')
GETTY_LINE=$(echo "$CLEAN" | grep -A1 '====P4' | tail -n1 | tr -d '\r')
FS_LINE=$(echo "$CLEAN" | grep -A1 '====P5' | tail -n1 | tr -d '\r')

log "--- 断言明细 ---"
log "  sudo 免密 uid      : ${UID_LINE:-<空>}   $([ "$UID_LINE" = 0 ] && echo '[PASS]' || echo '[FAIL] 期望 0')"
log "  /run/live/medium   : ${MED_LINE:-<空>}"
log "  ssh.service        : ${SSH_LINE:-<空>}   $([ "$SSH_LINE" = active ] && echo '[PASS]' || echo '[FAIL]')"
log "  串口 getty         : ${GETTY_LINE:-<空>}   $([ "$GETTY_LINE" = active ] && echo '[PASS]' || echo '[FAIL]')"
log "  根文件系统         : ${FS_LINE:-<空>}   $([ "$FS_LINE" = overlay ] && echo '[PASS]' || echo '[FAIL]')"

PASSN=$(grep -c '\[PASS\]' "$REP")
FAILN=$(grep -c '\[FAIL\]' "$REP")
log "=== 汇总: PASS=$PASSN FAIL=$FAILN ==="
log "串口原始日志: $SER"
log "=== AUTOTEST 结束 ==="
