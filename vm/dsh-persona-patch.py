#!/usr/bin/env python3
"""把 DSH Linux 模式人设写进 dsh preset —— 整段重写版（幂等、不会留残渣）。

用法: dsh-persona-patch.py <BASE> standard=<f> ptc=<f> minimal=<f> cordis=<f> [system=<f>]
"""
import io, os, re, sys

BASE = sys.argv[1]
PAIRS = {}
for a in sys.argv[2:]:
    if "=" in a:
        k, v = a.split("=", 1)
        PAIRS[k] = v

def read(p):
    return io.open(p, encoding="utf-8").read().split("\n")

def rewrite_entry(lines, first_pattern, new_entry, stop_prefix="- "):
    """找到匹配 first_pattern 的条目起点，删除到下一个同级条目，插入 new_entry。"""
    start = None
    ind = 0
    for i, l in enumerate(lines):
        m = re.match(first_pattern, l)
        if m:
            start = i
            ind = len(l) - len(l.lstrip())
            break
    if start is None:
        return None, "no-anchor"
    j = start + 1
    while j < len(lines):
        l = lines[j]
        if l.strip() == "":
            j += 1
            continue
        cur = len(l) - len(l.lstrip())
        if cur <= ind and l.lstrip().startswith(stop_prefix):
            break
        if cur < ind:
            break
        j += 1
    body = [(ind * " " + x) if x else "" for x in new_entry]
    return lines[:start] + body + lines[j:], "rewritten(%d lines)" % (j - start)

def persona_entry(mode_label, persona_lines, is_plugin_item=True):
    """构造 persona 条目（作为 plugins 列表项 或 顶层行）"""
    cfg_ind = "  " if not is_plugin_item else "  "
    out = []
    if is_plugin_item:
        out.append("- id: persona")
        out.append("  name: '@deepseek-ai/dsh-persona'")
        out.append("  config:")
        ind = "    "
    else:
        out.append("config:")
        ind = "  "
    out.append(ind + "complete: true")
    out.append(ind + "includeRuntimeContext: false")
    out.append(ind + "prefix: |")
    for l in persona_lines:
        out.append((ind + "  " + l) if l else "")
    return out

rc = 0
for mode in ("standard", "ptc", "minimal", "cordis"):
    if mode not in PAIRS:
        continue
    tgt = os.path.join(BASE, "dsh-web-app/presets/%s.patch.yml" % mode)
    if not os.path.isfile(tgt):
        print("  %-9s MISSING" % mode); rc = 1; continue
    pl = read(PAIRS[mode])
    lines = read(tgt)
    new, status = rewrite_entry(lines, r"^\s*- id: persona\s*$", persona_entry(mode, pl))
    if new is None:
        print("  %-9s %s" % (mode, status)); rc = 1; continue
    io.open(tgt, "w", encoding="utf-8").write("\n".join(new))
    print("  %-9s %s" % (mode, status))

# system-prompt 的 personaPrefix（顶层条目，缩进 0）
if "system" in PAIRS:
    tgt = os.path.join(BASE, "dsh-web-app/cordis.patch.yml")
    if os.path.isfile(tgt):
        pl = read(PAIRS["system"])
        lines = read(tgt)
        entry = ["- id: system-prompt", "  config:", "    personaPrefix: |"]
        for l in pl:
            entry.append(("      " + l) if l else "")
        new, status = rewrite_entry(lines, r"^- id: system-prompt\s*$", entry)
        if new is not None:
            io.open(tgt, "w", encoding="utf-8").write("\n".join(new))
            print("  %-9s %s" % ("system", status))
        else:
            print("  %-9s %s" % ("system", status)); rc = 1
sys.exit(rc)
