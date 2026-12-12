#!/bin/bash
# build-iso.sh -- 在 Windows 上跑（Git Bash），远程驱动 .100 打 ISO
#
#   ./build-iso.sh            增量重建（约 15-20 分钟）
#   ./build-iso.sh --full     全量（含 kernel，约 4 小时）
#   ./build-iso.sh --check    只检查环境
#   ./build-iso.sh --monitor  只看已有构建进度
#   ./build-iso.sh --pull     只把已有 ISO 拉到本地
#
# 构建在 .100 上以 systemd 单元运行，脚本只轮询。SSH 断开不影响构建；
# 重跑脚本会自动接上进度。
set -uo pipefail

HOST=${MYLINUX_HOST:-192.168.0.100}
RUSER=${MYLINUX_USER:-demo}
HERE=$(cd "$(dirname "$0")" && pwd)
PROJ=$(cd "$HERE/.." && pwd)
KEY=${MYLINUX_KEY:-$PROJ/.ssh/mylinux_ed25519}
KH=${MYLINUX_KH:-/tmp/mylinux_known_hosts}
# 非 ASCII 路径在不同 bash 下编码不一致 -> 密钥统一放 /tmp
KEYTMP=/tmp/.mylinux_ed25519
UNIT=${MYLINUX_UNIT:-mylinux-iso}
RLOG=${MYLINUX_RLOG:-/var/lib/mylinux/build-iso.log}
RISO=/var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso
RSQ=/var/lib/mylinux/build/iso/live/filesystem.squashfs
RPROJ=/home/demo/linux-base
POLL=${MYLINUX_POLL:-5}

MODE=incremental
for a in "$@"; do
  case "$a" in
    --full) MODE=full ;;
    --check) MODE=check ;;
    --monitor) MODE=monitor ;;
    --pull) MODE=pull ;;
    -h|--help) sed -n "2,11p" "$0"; exit 0 ;;
    *) echo "unknown arg: $a"; exit 2 ;;
  esac
done

SSHOPT=(-i "$KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$KH" -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15)
TGT="$RUSER@$HOST"
R() { ssh "${SSHOPT[@]}" "$TGT" "$@"; }

ts() { date +%H:%M:%S; }
log() { printf "%s\n" "$*"; }
logn() { printf "%s" "$*"; }

# ---------- 连通性 ----------
log "=== DSH Linux ISO build ==="
if [ ! -f "$KEY" ]; then
  log "  [X] 缺私钥: $KEY"
  log "      ssh-keygen -t ed25519 -f \"$KEY\" -N \"\""
  log "      ssh-copy-id -i \"$KEY.pub\" $RUSER@$HOST"
  exit 2
fi
cp -f "$KEY" "$KEYTMP" 2>/dev/null && chmod 600 "$KEYTMP" 2>/dev/null
[ -f "$KEYTMP" ] && KEY="$KEYTMP"
logn "  connection ... "
if ! OUT=$(R "hostname" 2>&1); then
  log "FAILED"; log "  $OUT"; log ""
  log "  排查:"
  log "    1) 机器开着吗:   ping $HOST"
  log "    2) 免密通吗:     ssh -i \"$KEY\" $RUSER@$HOST echo ok"
  log "    3) 主机密钥冲突: rm -f $KH"; exit 3
fi
log "ok ($(echo "$OUT" | tr -d "\r"))"

# ---------- 推送辅助脚本 ----------
for f in iso-status.sh iso-build-inc.sh iso-build-full.sh; do
  [ -f "$HERE/$f" ] || { log "  [X] 缺 $HERE/$f"; exit 2; }
  scp "${SSHOPT[@]}" -q "$HERE/$f" "$TGT:/tmp/$f" 2>/dev/null || { log "  [X] 推送 $f 失败"; exit 4; }
  R "chmod 755 /tmp/$f" >/dev/null 2>&1
done

# ---------- 状态 ----------
get_status() { R "bash /tmp/iso-status.sh $UNIT $RLOG" 2>/dev/null | tr -d "\r" | head -1; }
is_active() { R "systemctl is-active $UNIT 2>/dev/null || true" 2>/dev/null | tr -d "\r\n"; }

# ---------- 启动 ----------
start_build() {
  local runner=/tmp/iso-build-inc.sh
  [ "$MODE" = full ] && runner=/tmp/iso-build-full.sh
  local slim; slim=$(echo "$runner" | sed "s|/||g")
  local line="sudo systemctl reset-failed $UNIT 2>/dev/null; sudo rm -f $RLOG;"
  line="$line sudo systemd-run --unit=$UNIT --collect"
  line="$line --property=WorkingDirectory=$RPROJ"
  line="$line --property=StandardOutput=append:$RLOG"
  line="$line --property=StandardError=append:$RLOG"
  line="$line --setenv=WORKDIR=/var/lib/mylinux/build --setenv=ISO_BOOTLOADER=grub"
  line="$line /bin/bash $runner"
  R "$line" >/dev/null 2>&1
  sleep 3
  [ "$(is_active)" = active ] && echo started
}

# ---------- 监视 ----------
monitor() {
  local t0=$1 line act stage hk hktot sq iso temp el last=""
  while :; do
    line=$(get_status)
    if [ -z "$line" ]; then
      log "$(ts)  [ssh 断开，重试]"; sleep "$POLL"; continue
    fi
    IFS="|" read -r act stage hk hktot sq iso temp <<<"$line"
    el=$(( $(date +%s) - t0 ))
    if [ -n "$stage" ] && [ "$stage" != "$last" ]; then
      log "$(ts)  --- $stage ---"; last=$stage
    fi
    local extra="" pct=""
    case "$stage" in
      hooks)     pct="hooks $hk/$hktot" ;;
      squashfs)  extra="squashfs $(( ${sq:-0} / 1048576 ))MB" ;;
      iso)       extra="iso $(( ${iso:-0} / 1048576 ))MB" ;;
      kernel)    pct="compiling" ;;
      *)         extra="" ;;
    esac
    printf "%s  %-10s %-12s %-16s %4ss  %sC\n" "$(ts)" "${stage:0:10}" "$pct" "$extra" "$el" "${temp:-?}"
    [ "$act" != active ] && break
    sleep "$POLL"
  done
}

# ---------- 收尾 ----------
finalize() {
  log ""
  if ! R "test -f $RISO" 2>/dev/null; then
    log "[X] 构建结束但没有产物。最后 20 行日志:"
    R "sudo tail -n 20 $RLOG" 2>/dev/null | sed "s/^/    /"
    exit 1
  fi
  local info sz sha
  info=$(R "stat -c %s $RISO; sha256sum $RISO" 2>/dev/null | tr -d "\r")
  sz=$(echo "$info" | sed -n 1p)
  sha=$(echo "$info" | sed -n 2p | cut -d" " -f1)
  local gib; gib=$(awk "BEGIN{printf \"%.2f\", $sz/1073741824}")
  log "=== BUILD DONE ==="
  log "  size   : $(( sz / 1048576 )) MB  ($gib GiB)"
  log "  sha256 : $sha"
  log "  on .100: $RISO"
  log ""
  printf "  拉到本地 out/ ? [Y/n] "
  read -r ans; ans=${ans:-y}
  case "$ans" in
    [Nn]*) log "  跳过下载"; return 0 ;;
  esac
  mkdir -p "$PROJ/out"
  local dst="$PROJ/out/dsh-linux-1.0-amd64-grub.iso"
  local stagef=/tmp/mylinux-iso-download.iso
  log "  下载中（约 2-4 分钟）..."
  rm -f "$stagef"
  if scp "${SSHOPT[@]}" "$TGT:$RISO" "$stagef" 2>/dev/null; then
    if ! cp -f "$stagef" "$dst" 2>/dev/null; then
      log "  [X] 拷贝到 $dst 失败（路径编码）。文件在 $stagef，请手动移动。"
      exit 1
    fi
    rm -f "$stagef"
    log "  已保存: $dst"
    printf "  本地校验: "
    local lsha; lsha=$(sha256sum "$dst" | cut -d" " -f1)
    if [ "$lsha" = "$sha" ]; then log "一致 OK"; else log "不一致 FAIL"; exit 1; fi
  else
    log "  下载失败。手动拉:"
    log "    scp -i \"$KEY\" $RUSER@$HOST:$RISO \"$PROJ/out/\""
    exit 1
  fi
}

# ---------- 主流程 ----------
case "$MODE" in
  check)
    log ""
    R "cd $RPROJ && sudo -n env WORKDIR=/var/lib/mylinux/build bash build.sh check 2>&1 | tail -n 25" 2>/dev/null | sed "s/^/  /"
    exit 0 ;;
  pull) finalize; exit 0 ;;
  monitor) log "  监视已有构建 $UNIT" ;;
  *)
    if [ "$(is_active)" = active ]; then
      log "  已有构建在跑，接上进度"
    else
      logn "  start ... "
      if [ "$(start_build)" = started ]; then log "ok"; else log "FAIL"; exit 4; fi
    fi ;;
esac

log ""
monitor "$(date +%s)"
finalize

