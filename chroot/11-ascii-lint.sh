#!/bin/bash
# 钩子：ASCII 巡检（防止中文再次混进 console 输出）
set -e
. /root/hooks/env.sh
echo "--- 扫描 console 可见文件的非 ASCII 输出"
BAD=0
scan() {
  [ -f "$1" ] || return 0
  local n
  n=$(grep -vE "^[[:space:]]*#" "$1" 2>/dev/null | LC_ALL=C grep -c "[^ -~	]" || true)
  if [ "${n:-0}" -gt 0 ]; then
    echo "    [WARN] $2 含 $n 行非 ASCII（控制台会显示成方块）"
    grep -vE "^[[:space:]]*#" "$1" | LC_ALL=C grep -n "[^ -~	]" | head -n 3 | sed "s/^/           /"
    BAD=$((BAD+1))
  fi
}
for f in /usr/local/bin/*; do scan "$f" "$(basename "$f")"; done
scan /etc/motd "/etc/motd"
scan /etc/issue "/etc/issue"
scan /etc/profile.d/00-mylinux-status.sh "profile.d/00-mylinux-status.sh"
if [ "$BAD" -eq 0 ]; then
  echo "    全部 ASCII ✓"
else
  echo "    共 $BAD 个文件需要改英文（构建继续，但用户会看到方块）"
fi
echo "--- 钩子 11 完成"
