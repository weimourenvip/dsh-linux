#!/bin/bash
# 钩子：给 dsh 关闭浏览器门禁（token / cookie / connect），构建时可复现
set -e
. /root/hooks/env.sh
D=/opt/dsh/lib/node_modules/@deepseek-ai/dsh/node_modules/@deepseek-ai/dsh-client-connection/lib/index.js
echo "--- dsh 门禁补丁"
if [ -f "$D" ]; then
  mkdir -p /usr/local/lib/mylinux
  install -m 755 /root/hooks/vm/dsh-patch.mjs /usr/local/lib/mylinux/dsh-patch.mjs
  /opt/nodejs/bin/node /usr/local/lib/mylinux/dsh-patch.mjs "$D" | sed "s/^/    /"
  /opt/nodejs/bin/node --check "$D" >/dev/null && echo "    语法 OK"
else
  echo "    [WARN] 未找到 $D"
fi
echo "--- dsh 人设补丁（4 个模式各一套人设）"
B=/opt/dsh/lib/node_modules/@deepseek-ai/dsh/node_modules/@deepseek-ai
L=/usr/local/lib/mylinux
mkdir -p "$L/personas"
if [ -d /root/hooks/vm/personas ]; then
  cp -f /root/hooks/vm/personas/persona-*.txt "$L/personas/" 2>/dev/null || true
  install -m 755 /root/hooks/vm/dsh-persona-patch.py "$L/dsh-persona-patch.py"
  python3 "$L/dsh-persona-patch.py" "$B" \
    standard="$L/personas/persona-standard.txt" \
    ptc="$L/personas/persona-ptc.txt" \
    minimal="$L/personas/persona-minimal.txt" \
    cordis="$L/personas/persona-cordis.txt" \
    system="$L/personas/persona-standard.txt" 2>&1 | sed "s/^/    /" || true
  echo "    人设已写入 4 个 agent preset"
  if [ -f /root/hooks/vm/persona-lint.py ]; then
    install -m 755 /root/hooks/vm/persona-lint.py "$L/persona-lint.py"
    python3 "$L/persona-lint.py" "$L/personas" 2>&1 | sed "s/^/    /" || echo "    [WARN] persona-lint 未通过"
  fi
else
  echo "    [WARN] 缺 vm/personas/"
fi
echo "--- 身份注入 patch（去掉 \"Your name is lead\"）"
IDX="$B/dsh-tool-subagent-control/lib/index.js"
if [ -f "$IDX" ] && [ -f /root/hooks/vm/dsh-identity-patch.mjs ]; then
  install -m 755 /root/hooks/vm/dsh-identity-patch.mjs /usr/local/lib/mylinux/dsh-identity-patch.mjs
  node /usr/local/lib/mylinux/dsh-identity-patch.mjs "$IDX" 2>&1 | sed "s/^/    /" || echo "    [WARN] 身份 patch 失败"
  node --check "$IDX" >/dev/null 2>&1 && echo "    语法 OK" || echo "    [WARN] patch 后语法错误"
fi

echo "--- 工具精简（去掉 workflow/subagent/schedule/goal/todo/present）"
if [ -f /root/hooks/vm/dsh-preset-trim.py ]; then
  install -m 755 /root/hooks/vm/dsh-preset-trim.py /usr/local/lib/mylinux/
  python3 /usr/local/lib/mylinux/dsh-preset-trim.py "$B" 2>&1 | sed "s/^/    /" || true
else echo "    [WARN] 缺 dsh-preset-trim.py"; fi

echo "--- 预设卡片文案（运维/诊断/精简/扩展）"
if [ -f /root/hooks/vm/dsh-preset-i18n-patch.py ]; then
  install -m 755 /root/hooks/vm/dsh-preset-i18n-patch.py /usr/local/lib/mylinux/
  python3 /usr/local/lib/mylinux/dsh-preset-i18n-patch.py "$B" 2>&1 | tail -n 6 | sed "s/^/    /" || true
else echo "    [WARN] 缺 dsh-preset-i18n-patch.py"; fi

echo "--- 全局身份卡（$DSH_HOME/AGENTS.md + /AGENTS.md）"
if [ -f /root/hooks/vm/AGENTS-identity.md ]; then
  install -m 644 /root/hooks/vm/AGENTS-identity.md /usr/local/lib/mylinux/AGENTS-identity.md
  # 注意：不要再写 /AGENTS.md。dsh 的 workspaceRoot 是 agent 的 cwd（现在 /root），
  # 项目链扫的是 /root/AGENTS.md（工具清单）；而 / 下的 /AGENTS.md 会被当成另一个
  # candidate group，导致身份卡被注入两遍（每组独立去重）。
  rm -f /AGENTS.md   # 清掉历史版本留下的副本（重建是从旧 ISO 解出来的，会带过来）
  echo "    已预置身份卡到 /usr/local/lib/mylinux（首启写 $DSH_HOME/AGENTS.md）"
else echo "    [WARN] 缺 vm/AGENTS-identity.md"; fi

echo "--- 把 dsh-compaction-vcc 装进每个 preset 的隔离 compaction 组"
if [ -f /root/hooks/vm/dsh-compaction-patch.py ]; then
  python3 /root/hooks/vm/dsh-compaction-patch.py "$B" 2>&1 | sed "s/^/    /" || echo "    [WARN] compaction patch 失败"
else echo "    [WARN] 缺 vm/dsh-compaction-patch.py"; fi

echo "--- 删除死重量 libreoffice-kit-wasm（146MB，office 工具已禁用）"
if [ -d "$B/libreoffice-kit-wasm" ]; then
  du -sh "$B/libreoffice-kit-wasm" | sed "s/^/    删除前: /"
  rm -rf "$B/libreoffice-kit-wasm"
  echo "    已删除"
fi

echo "--- 钩子 18 完成"
