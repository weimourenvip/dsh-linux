#!/bin/bash
# 钩子：内置 dsh-free-search 搜索插件（免费多引擎，替代付费搜索）
set -e
. /root/hooks/env.sh

NM=/opt/dsh/lib/node_modules/@deepseek-ai/dsh/node_modules
SRC=/root/hooks/vendor/dsh-free-search

echo "--- 搜索插件 dsh-free-search"
if [ -d "$SRC/lib" ]; then
  rm -rf "$NM/dsh-free-search"
  cp -a "$SRC" "$NM/dsh-free-search"
  echo "    已内置: $(du -sh "$NM/dsh-free-search" | cut -f1)"
else
  echo "    [WARN] 缺 vendor/dsh-free-search，搜索插件未内置"
fi

echo "--- 首启接线脚本"
install -m 755 /root/hooks/vm/mylinux-dsh-profile-init /usr/local/bin/mylinux-dsh-profile-init
install -m 644 /root/hooks/vm/mylinux-dsh-profile-init.service /etc/systemd/system/
systemctl enable mylinux-dsh-profile-init.service >/dev/null 2>&1 && echo "    已启用 mylinux-dsh-profile-init"

echo "--- 钩子 22 完成"
