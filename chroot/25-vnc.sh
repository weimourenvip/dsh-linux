#!/bin/bash
# 钩子：远程桌面（浏览器 noVNC + VNC 客户端），默认浏览器
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive

echo "--- novnc / websockify"
for p in novnc websockify; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" \
    && echo "    已有 $p" \
    || { apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    [WARN] $p 安装失败"; }
done

echo "--- 浏览器认证文件（首次生成随机密码）"
AUTH=/etc/mylinux/vnc-auth
if [ ! -s "$AUTH" ]; then
  PASS=$(head -c 9 /dev/urandom | base64 | tr -d "/+=" | cut -c1-10)
  printf "demo:%s\n" "$PASS" > "$AUTH"
  chmod 600 "$AUTH"
  echo "    已生成 /etc/mylinux/vnc-auth（用户 demo）"
  echo "    密码: $PASS   （装完可 cat $AUTH 查看）"
else
  echo "    已存在，保留原密码"
fi

echo "--- VM 工具（含 --vnc）"
for f in vm-lib.sh; do install -m 644 "/root/hooks/vm/$f" "/usr/local/lib/mylinux/$f"; done
for f in vm-start vm-stop vm-list vm-install vm-manage vm-new vm-vnc; do
  [ -f "/root/hooks/vm/$f" ] && install -m 755 "/root/hooks/vm/$f" "/usr/local/bin/$f" && echo "    $f"
done

echo "--- 钩子 25 完成"
