#!/bin/bash
# 钩子：内置 dsh-compaction-vcc（确定性上下文压缩）+ mem（跨会话记忆）
set -e
. /root/hooks/env.sh
NM=/opt/dsh/lib/node_modules/@deepseek-ai/dsh/node_modules
SRC=/root/hooks/vendor/dsh-compaction-vcc

echo "--- 上下文压缩 dsh-compaction-vcc"
if [ -d "$SRC/src" ]; then
  rm -rf "$NM/dsh-compaction-vcc"
  cp -a "$SRC" "$NM/dsh-compaction-vcc"
  echo "    已内置: $(du -sh "$NM/dsh-compaction-vcc" | cut -f1)"
else
  echo "    [WARN] 缺 vendor/dsh-compaction-vcc"
fi

echo "--- 跨会话记忆 mem"
install -m 755 /root/hooks/vm/mylinux-mem /usr/local/bin/mem
mkdir -p /var/lib/mylinux/memory
echo "    已安装 /usr/local/bin/mem"

echo "--- 钩子 23 完成"
