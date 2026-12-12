#!/bin/bash
# 钩子：网络配置持久化（live 重启后 WiFi 不用重设）
set -e
. /root/hooks/env.sh
VM=/root/hooks/vm

echo "--- 网络配置持久化"
install -m 755 "$VM/mylinux-net-persist"        /usr/local/bin/mylinux-net-persist
install -m 755 "$VM/dispatcher-90-mylinux-save" /etc/NetworkManager/dispatcher.d/90-mylinux-save
install -m 644 "$VM/mylinux-net-restore.service" /etc/systemd/system/mylinux-net-restore.service
mkdir -p /var/lib/mylinux/network
chmod 700 /var/lib/mylinux/network || true

systemctl enable mylinux-net-restore.service >/dev/null 2>&1 \
  && echo "    mylinux-net-restore.service 已启用" \
  || echo "    [WARN] 启用失败"

# 顺手修掉已存在的 autoconnect=false（升级场景）
if [ -d /etc/NetworkManager/system-connections ]; then
  c=0
  for f in /etc/NetworkManager/system-connections/*.nmconnection; do
    [ -f "$f" ] || continue
    if grep -q "^autoconnect=false" "$f" 2>/dev/null; then
      sed -i "s/^autoconnect=false/autoconnect=true/" "$f" && c=$((c+1))
    fi
  done
  echo "    已就地修正 autoconnect=false: $c 个"
fi

echo "--- 钩子 26 完成"
