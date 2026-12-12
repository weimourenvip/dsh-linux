#!/bin/bash
# 钩子：常用工具 + python + pnpm（dsh 插件市场）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- 常用工具与 python"
for p in python3 python3-pip python3-venv dnsutils traceroute sysstat p7zip-full jq tree tmux htop; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" \
    && echo "    已有 $p" \
    || { apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    跳过 $p"; }
done
python3 -V 2>&1 | sed "s/^/    /"

echo "--- AI 工具封装"
for f in svc proc log pkg disk netdiag base-upgrade boot-repair; do install -m 755 "$VM/$f" "/usr/local/bin/$f"; done

echo "--- pnpm（dsh 插件市场需要）"
if command -v pnpm >/dev/null 2>&1; then
  echo "    已有 pnpm: $(pnpm -v 2>/dev/null)"
else
  npm --registry=https://registry.npmmirror.com install -g pnpm >/dev/null 2>&1 \
    && echo "    装上 pnpm: $(pnpm -v 2>/dev/null)" || echo "    pnpm 安装失败（插件市场可能不可用）"
fi
mkdir -p /var/lib/dsh/.dsh
chown -R dsh:dsh /var/lib/dsh 2>/dev/null || true

echo "--- 钩子 14 完成"