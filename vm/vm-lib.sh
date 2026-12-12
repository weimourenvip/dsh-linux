# 虚拟机公共函数（被 vm-* 引用）
# 远程桌面两种模式：
#   open（默认）—— 无密码，局域网可直连（浏览器 + VNC 客户端）
#   auth        —— 需要密码，VNC 只绑回环（浏览器认证 / SSH 隧道）
VM_DIR=${VM_DIR:-/var/lib/mylinux/vms}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS_TPL=/usr/share/OVMF/OVMF_VARS_4M.fd
VNC_BASE=${VNC_BASE:-5900}
WEB_BASE=${WEB_BASE:-6080}
NOVNC_WEB=${NOVNC_WEB:-/usr/share/novnc}
VNC_AUTH=${VNC_AUTH:-/etc/mylinux/vnc-auth}
mkdir -p "$VM_DIR"

vm_exists() { [ -f "$VM_DIR/$1.qcow2" ]; }
vm_pid()    { cat "$VM_DIR/$1.pid" 2>/dev/null || true; }
vm_running(){ p=$(vm_pid "$1"); [ -n "$p" ] && kill -0 "$p" 2>/dev/null; }

# ---------------- 远程显示 ----------------
vm_vnc_num()  { cat "$VM_DIR/$1.vnc" 2>/dev/null || true; }
vm_vnc_mode() { cat "$VM_DIR/$1.vnc.mode" 2>/dev/null || echo open; }
vm_vnc_on()   { [ -n "$(vm_vnc_num "$1")" ]; }

vm_vnc_alloc() {
  local i
  for i in 0 1 2 3 4 5 6 7 8 9; do
    [ -f "$VM_DIR/.vnc-$i" ] && continue
    ss -ltn 2>/dev/null | grep -q ":$((VNC_BASE+i)) " && continue
    echo "$i"; return 0
  done
  return 1
}

# vm_vnc_setup <名字> [yes|no]   第二个参数 = 是否要密码
vm_vnc_setup() {
  local name=$1 secure=${2:-no} n old
  old=$(vm_vnc_num "$name")
  if [ -n "$old" ] && [ -f "$VM_DIR/.vnc-$old" ]; then n=$old; else
    n=$(vm_vnc_alloc) || { echo "no free VNC display" >&2; return 1; }
    echo "$n" > "$VM_DIR/$name.vnc"
    : > "$VM_DIR/.vnc-$n"
  fi
  if [ "$secure" = yes ]; then
    echo auth > "$VM_DIR/$name.vnc.mode"
    VM_VNC_ARGS=(-vnc "127.0.0.1:$n")
  else
    echo open > "$VM_DIR/$name.vnc.mode"
    VM_VNC_ARGS=(-vnc "0.0.0.0:$n")
  fi
  VM_VNC_N=$n
}

vm_vnc_web_start() {
  local name=$1 n webport auth=() p mode
  n=$(vm_vnc_num "$name"); [ -n "$n" ] || return 0
  command -v websockify >/dev/null 2>&1 || { echo "websockify not installed" >&2; return 1; }
  webport=$((WEB_BASE+n))
  p=$(cat "$VM_DIR/$name.web.pid" 2>/dev/null || true)
  if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then return 0; fi
  mode=$(vm_vnc_mode "$name")
  if [ "$mode" = auth ] && [ -f "$VNC_AUTH" ] && websockify --help 2>&1 | grep -q -- "--auth-plugin"; then
    # BasicHTTPAuth 的 --auth-source 要字面量 "user:pass"，不是文件路径
    auth=(--web-auth --auth-plugin=BasicHTTPAuth --auth-source="$(head -n1 "$VNC_AUTH")")
  fi
  if [ "$mode" = auth ]; then
    setsid websockify --web="$NOVNC_WEB" "${auth[@]}" "$webport" "127.0.0.1:$((VNC_BASE+n))" \
        >"$VM_DIR/$name.web.log" 2>&1 &
  else
    setsid websockify --web="$NOVNC_WEB" "$webport" "127.0.0.1:$((VNC_BASE+n))" \
        >"$VM_DIR/$name.web.log" 2>&1 &
  fi
  echo $! > "$VM_DIR/$name.web.pid"
  sleep 1
}

vm_vnc_web_stop() {
  local name=$1 p
  p=$(cat "$VM_DIR/$name.web.pid" 2>/dev/null || true)
  [ -n "$p" ] && { kill "$p" 2>/dev/null || true; }
  rm -f "$VM_DIR/$name.web.pid"
}

vm_vnc_release() {
  local name=$1 n
  n=$(vm_vnc_num "$name")
  [ -n "$n" ] && rm -f "$VM_DIR/.vnc-$n"
  rm -f "$VM_DIR/$name.vnc" "$VM_DIR/$name.vnc.mode"
}

vm_ip() { ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1; }

vm_vnc_info() {
  local name=$1 n ip webport vncport mode
  n=$(vm_vnc_num "$name")
  if [ -z "$n" ]; then
    echo "  $name: 未启用远程显示（启动时加 --vnc）"
    return 1
  fi
  mode=$(vm_vnc_mode "$name")
  ip=$(vm_ip); webport=$((WEB_BASE+n)); vncport=$((VNC_BASE+n))
  echo ""
  echo "  +-- $name 的桌面 --------------------------------"
  echo "  |  A) 浏览器（推荐，和 AI 界面开在不同标签页）"
  echo "  |     http://$ip:$webport/vnc.html"
  if [ "$mode" = auth ] && [ -f "$VNC_AUTH" ]; then
    echo "  |     用户名: $(cut -d: -f1 "$VNC_AUTH" | head -n1)"
    echo "  |     密码:   $(cut -d: -f2- "$VNC_AUTH" | head -n1)"
  else
    echo "  |     （无密码，直接打开）"
  fi
  echo "  |"
  if [ "$mode" = auth ]; then
    echo "  |  B) VNC 客户端（先建 SSH 隧道）"
    echo "  |     ssh -L $vncport:127.0.0.1:$vncport demo@$ip"
    echo "  |     VNC 客户端连 127.0.0.1:$vncport"
  else
    echo "  |  B) VNC 客户端（直连，无需隧道）"
    echo "  |     VNC 客户端连 $ip:$vncport"
  fi
  echo "  +------------------------------------------------"
}

# ---------------- 生命周期 ----------------
vm_create() {
  local name="$1" size="${2:-40}"
  vm_exists "$name" && { echo "guest $name already exists"; return 1; }
  qemu-img create -f qcow2 "$VM_DIR/$name.qcow2" "${size}G" >/dev/null
  [ -f "$OVMF_VARS_TPL" ] && cp -f "$OVMF_VARS_TPL" "$VM_DIR/$name.vars.fd"
  echo "$name" > "$VM_DIR/$name.meta"
  echo "created $VM_DIR/$name.qcow2 (${size}G)"
}

vm_boot() {  # vm_boot <名字> [--vnc] [--vnc-auth] [额外 qemu 参数]
  local name="$1"; shift || true
  local want=no secure=no
  while [ $# -gt 0 ]; do
    case "$1" in
      --vnc) want=yes; shift ;;
      --vnc-auth) want=yes; secure=yes; shift ;;
      *) break ;;
    esac
  done
  vm_running "$name" && { echo "already running (pid $(vm_pid $name))"; return 0; }
  local args=(-name "$name" -m 4096 -smp 2)
  if [ -f "$OVMF_CODE" ] && [ -f "$VM_DIR/$name.vars.fd" ]; then
    args+=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE")
    args+=(-drive "if=pflash,format=raw,file=$VM_DIR/$name.vars.fd")
  fi
  args+=(-drive "file=$VM_DIR/$name.qcow2,if=virtio,format=qcow2")
  args+=(-netdev user,id=n0 -device virtio-net-pci,netdev=n0)
  if [ "$want" = yes ]; then
    vm_vnc_setup "$name" "$secure" || return 1
    args+=("${VM_VNC_ARGS[@]}")
  else
    args+=(-display none)
  fi
  args+=(-daemonize -pidfile "$VM_DIR/$name.pid" -boot order=c)
  qemu-system-x86_64 "${args[@]}" "$@"
  echo "booted $name (pid $(vm_pid $name))"
  if [ "$want" = yes ]; then
    vm_vnc_web_start "$name"
    vm_vnc_info "$name"
  fi
}

vm_install_boot() {  # vm_install_boot <名字> <介质> <yes|no> [--vnc] [--vnc-auth]
  local name="$1" media="$2" is_usb="$3"; shift 3 || true
  local want=no secure=no
  while [ $# -gt 0 ]; do
    case "$1" in
      --vnc) want=yes; shift ;;
      --vnc-auth) want=yes; secure=yes; shift ;;
      *) break ;;
    esac
  done
  vm_running "$name" && return 0
  local args=(-name "$name" -m 4096 -smp 2)
  if [ -f "$OVMF_CODE" ] && [ -f "$VM_DIR/$name.vars.fd" ]; then
    args+=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE")
    args+=(-drive "if=pflash,format=raw,file=$VM_DIR/$name.vars.fd")
  fi
  args+=(-drive "file=$VM_DIR/$name.qcow2,if=virtio,format=qcow2")
  if [ "$is_usb" = yes ]; then
    args+=(-device qemu-xhci,id=xhci -device usb-host,bus=xhci.0,hostbus=1,hostaddr=0)
  else
    args+=(-drive "file=$media,media=cdrom,readonly=on")
  fi
  args+=(-netdev user,id=n0 -device virtio-net-pci,netdev=n0)
  if [ "$want" = yes ]; then
    vm_vnc_setup "$name" "$secure" || return 1
    args+=("${VM_VNC_ARGS[@]}")
  else
    args+=(-display none)
  fi
  args+=(-daemonize -pidfile "$VM_DIR/$name.pid" -boot order=d)
  qemu-system-x86_64 "${args[@]}"
  echo "booting installer for $name (pid $(vm_pid $name))"
  if [ "$want" = yes ]; then
    vm_vnc_web_start "$name"
    vm_vnc_info "$name"
  fi
}
