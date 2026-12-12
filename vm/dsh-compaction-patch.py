#!/usr/bin/env python3
"""把 dsh-compaction-vcc 装进每个 preset 的**隔离 compaction 组**里。

为什么必须在组内：preset 的 compaction 组带 `isolate: {compaction: true}`，
会话跑在这个子域里看到的 provider 是组内的 compaction-basic（官方 LLM 摘要）。
把 vcc 插在顶层根域是不生效的。

做的事（幂等）：
  1. 组内 compaction-basic / command-compact 标 disabled: true
  2. 组内插入 compaction-vcc
  3. preset 工具区插入 tool-recall / command-recall
"""
import io, os, re, sys
BASE = sys.argv[1]
PRESETS = ["standard", "ptc", "minimal", "cordis"]

def row_end(lines, start, ind):
    j = start + 1
    while j < len(lines):
        l = lines[j]
        if l.strip() == "":
            break
        cur = len(l) - len(l.lstrip())
        if cur <= ind and l.lstrip().startswith("- "):
            break
        if cur < ind:
            break
        j += 1
    return j

changed = 0
for mode in PRESETS:
    p = os.path.join(BASE, "dsh-web-app/presets/%s.patch.yml" % mode)
    if not os.path.isfile(p):
        continue
    lines = io.open(p, encoding="utf-8").read().split("\n")
    hits = 0

    # ---- 1) 组内：禁用 compaction-basic / command-compact，插入 vcc ----
    i = 0
    while i < len(lines):
        m = re.match(r"^(\s*)- id: compaction$", lines[i])
        if not m:
            i += 1; continue
        gind = m.group(1)
        end = row_end(lines, i, len(gind))
        blk = lines[i:end]
        txt = "\n".join(blk)
        # 禁用官方两行
        for rid in ("compaction-basic", "command-compact"):
            dec = re.compile(r"(\s*)- id: " + rid + r"\n(\s*)name: [^\n]*")
            mm = dec.search(txt)
            if mm:
                kid = mm.group(1)
                kname_ind = mm.group(2)
                if "disabled: true" not in txt.split(mm.group(0))[1][:200]:
                    repl = mm.group(0) + "\n" + kname_ind + "disabled: true"
                    txt = txt.replace(mm.group(0), repl, 1)
                    hits += 1
        # 插入 vcc（如果还没有）
        if "compaction-vcc" not in txt:
            mm = re.search(r"(\s*)- id: compaction-basic", txt)
            if mm:
                cind = mm.group(1)
                ins = ("\n" + cind + "- id: compaction-vcc"
                       "\n" + cind + "  name: dsh-compaction-vcc")
                # 放在 compaction-basic 行之后（连同其 disabled 行之后）
                anchor = re.search(r"\s*- id: compaction-basic\n\s*name: [^\n]*\n\s*disabled: true", txt)
                if anchor:
                    txt = txt[:anchor.end()] + ins + txt[anchor.end():]
                else:
                    txt = txt[:mm.end()] + ins + txt[mm.end():]
                hits += 1
        lines[i:end] = txt.split("\n")
        i = i + len(txt.split("\n"))

    # ---- 2) 工具区：插入 tool-recall / command-recall ----
    src = "\n".join(lines)
    if "tool-recall" not in src:
        m = re.search(r"^(\s*)- id: tool-web\n(?:\s+[^\n]*\n)*", src, re.M)
        if m:
            ind = m.group(1)
            ins = (ind + "- id: tool-recall\n"
                   + ind + "  name: dsh-compaction-vcc/tool\n"
                   + ind + "- id: command-recall\n"
                   + ind + "  name: dsh-compaction-vcc/command\n")
            src = src[:m.end()] + ins + src[m.end():]
            hits += 1
    if hits:
        io.open(p, "w", encoding="utf-8").write(src)
        changed += 1
    print("  %-9s 改动 %d 处" % (mode, hits))
print("compaction-patch: %d 个 preset 已处理" % changed)
