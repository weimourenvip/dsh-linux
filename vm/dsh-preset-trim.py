#!/usr/bin/env python3
"""在 dsh 4 个 preset 里禁用用不到的工具行（可逆：只加 disabled: true）。

禁用的理由（底座运维 agent 实测 40 个工具 / 36417 字符 ≈ 12k tokens，每轮都发）：
  workflow / subagent 系  → 单机运维不需要多代理编排
  schedule 系             → 没有定时任务需求
  goal 系 / todo          → 会话级目标追踪与运维无关
  present                 → 无头底座用不上文件卡片
  skill 系                → 会强制注入 skill-catalog 噪音
保留：bash / fs / fs-search / jobs / web / ask-user / plan / compaction / time-context /
      plugin-manager / persona / agent-instructions
"""
import io, os, re, sys
BASE = sys.argv[1]
PRESETS = ["standard", "ptc", "minimal", "cordis"]
ROWS = [
    "tool-workflow", "workflow-ptc",
    "tool-subagent", "tool-subagent-control",
    "tool-schedule",
    "tool-goal", "command-goal",
    "tool-todo",
    "tool-present", "present", "tool-office",
    "skill-filesystem", "tool-skill",
]
changed = 0
for mode in PRESETS:
    p = os.path.join(BASE, "dsh-web-app/presets/%s.patch.yml" % mode)
    if not os.path.isfile(p):
        continue
    lines = io.open(p, encoding="utf-8").read().split("\n")
    out, i, hits = [], 0, 0
    while i < len(lines):
        l = lines[i]
        m = re.match(r"^(\s*)- id: (" + "|".join(ROWS) + r")\s*$", l)
        if not m:
            out.append(l); i += 1; continue
        ind = m.group(1)
        block = [l]; j = i + 1
        while j < len(lines):
            nxt = lines[j]
            if nxt.strip() == "": break
            cur = len(nxt) - len(nxt.lstrip())
            if cur <= len(ind): break
            block.append(nxt); j += 1
        if not any("disabled:" in b for b in block):
            block.append(ind + "  disabled: true"); hits += 1
        out.extend(block); i = j
    if hits:
        io.open(p, "w", encoding="utf-8").write("\n".join(out))
        changed += 1
    print("  %-9s 本轮禁用 %d 行" % (mode, hits))
print("preset-trim: 处理 %d 个 preset" % changed)
