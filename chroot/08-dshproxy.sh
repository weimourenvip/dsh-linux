#!/bin/bash
# 钩子：DSH Web（直连 8080，无反向代理）
set -e
. /root/hooks/env.sh
VM=/root/hooks/vm

echo "--- 安装 dsh-web 启动脚本与单元"
install -m 755 "$VM/dsh-web-run" /usr/local/bin/dsh-web-run
install -m 755 "$VM/ai-url"      /usr/local/bin/ai-url
install -m 755 "$VM/ai-mode"     /usr/local/bin/ai-mode

cat > /etc/systemd/system/dsh-web.service <<'UNIT'
[Unit]
Description=DSH Web (direct bind on LAN:8080)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
# cwd 决定 dsh 的 workspaceRoot 与 AGENTS.md 项目链根
WorkingDirectory=/root
ExecStart=/usr/local/bin/dsh-web-run
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
UNIT

echo "--- 清理旧的代理层（不再需要）"
rm -f /etc/systemd/system/dsh-proxy.service /etc/systemd/system/dsh-proxy.timer
rm -f /etc/systemd/system/multi-user.target.wants/dsh-proxy.service /etc/systemd/system/timers.target.wants/dsh-proxy.timer
rm -f /etc/NetworkManager/dispatcher.d/50-dsh-web
rm -f /usr/local/bin/dsh-proxy-setup /usr/local/bin/dsh-web-start
systemctl disable nginx 2>/dev/null || true
systemctl disable dsh-proxy.service 2>/dev/null || true
systemctl disable dsh-proxy.timer 2>/dev/null || true

systemctl enable dsh-web.service 2>/dev/null || true
echo "--- 钩子 08 完成"
