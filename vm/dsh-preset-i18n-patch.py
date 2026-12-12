#!/usr/bin/env python3
"""替换 dsh 预设卡片的中文文案（名称/描述/模式说明/如何使用）。

机制：客户端 presetDisplayText() 对内置 id（standard/ptc/minimal/cordis）永远用内置 i18n 文案，
所以只能改这份文案本身。本脚本只替换"值里含中文"的那一份，其他语言不动；已替换过会跳过。
"""
import io, os, re, sys
BT = chr(96)
BASE = sys.argv[1]
F = os.path.join(BASE, "dsh-client-ui-agent-preset/lib/client.js")
if not os.path.isfile(F):
    print("找不到 " + F); sys.exit(1)
src = io.open(F, encoding="utf-8").read()
CJK = re.compile(r"[\u4e00-\u9fff]")

def enc(s):
    return BT + s.replace(BT, "\\" + BT) + BT

def read_value(s, i):
    """从 i 开始读一个值：反引号字符串或数组，返回 (value, end)"""
    while i < len(s) and s[i] in " \t\n":
        i += 1
    if s[i] == BT:
        j = i + 1
        while j < len(s):
            if s[j] == "\\":
                j += 2; continue
            if s[j] == BT:
                return s[i:j+1], j + 1
            j += 1
        return None, i
    if s[i] == "[":
        depth, j, inbt = 0, i, False
        while j < len(s):
            c = s[j]
            if inbt:
                if c == "\\":
                    j += 2; continue
                if c == BT:
                    inbt = False
            else:
                if c == BT:
                    inbt = True
                elif c == "[":
                    depth += 1
                elif c == "]":
                    depth -= 1
                    if depth == 0:
                        return s[i:j+1], j + 1
            j += 1
    return None, i

def replace_key(src, key, new_value_js):
    """只替换含中文的那一份；返回 (新文本, 是否替换)"""
    changed = False
    out = ""
    pos = 0
    for m in re.finditer(re.escape(key) + r"\s*:", src):
        start = m.start()
        val, end = read_value(src, m.end())
        if val is None:
            continue
        if not CJK.search(val):
            continue
        if val == new_value_js:
            out += src[pos:end]; pos = end; continue
        out += src[pos:start] + key + ":" + new_value_js
        pos = end
        changed = True
    out += src[pos:]
    return out, changed

src, c1 = replace_key(src, "presetStandardName", enc("运维模式"))
src, c2 = replace_key(src, "presetStandardDescription", enc("柚子值班。查硬件、配网络、管虚拟机、跑自检、升级底座——日常运维都在这。"))
src, c3 = replace_key(src, "guideStandardIntro", enc("新建任务时选择「运维模式」。说清要做什么、目标是谁、怎么算完成；柚子会先给计划表再动手。"))
src, c4 = replace_key(src, "guideStandardExplanation", "[" + ",".join(enc(x) for x in ["### 工作方式","柚子用 shell 加这套工具干活：hw 看硬件、cap 做特权操作、vm-* 管客户机、net-* 配网络、mylinux-selftest 自检、base-upgrade 升降级。多步任务先出计划表，破坏性操作先问你。","### 什么时候选","日常运维默认就用它：查状态、改配置、装客户机、排网络、升级底座。只读数不清的时候用「诊断模式」更合适。"]) + "]")
src, c5 = replace_key(src, "guideStandardUsage", "[" + ",".join(enc(x) for x in ["### 看一台机器的状态","> 看看这台机器现在什么状态，磁盘、内存、温度、服务有没有异常的。","预期：一张表加一两句结论，异常项单独标出来。","### 装一个客户机","> 装个 Windows 10 到 qcow2 里，2 核 4G 40G 盘。","预期：先给计划表，确认目标盘是 qcow2 不是物理盘，再引导安装并验证能启动。"]) + "]")
print("  Standard: name/desc/intro/expl/usage 已处理")
src, c1 = replace_key(src, "presetPtcName", enc("诊断模式"))
src, c2 = replace_key(src, "presetPtcDescription", enc("柚子来查证。一次把事实摸清、摆证据再下结论，默认只读不改。排障走这条。"))
src, c3 = replace_key(src, "guidePtcIntro", enc("新建任务时选择「诊断模式」。说明现象、什么时候开始的、已经试过什么；柚子会一次把相关事实取回来。"))
src, c4 = replace_key(src, "guidePtcExplanation", "[" + ",".join(enc(x) for x in ["### 怎么取证","柚子用程序批量调工具：一段脚本把 CPU、内存、磁盘、网络、日志、服务状态一起取回，先在程序里筛选汇总，再把结论交给模型，而不是一条条问。","### 和其他模式的区别","默认只读取证、不改系统。查完给结论和证据，改不改由你决定。适合\"机器为什么变慢\"\"网络为什么不通\"这类问题。"]) + "]")
src, c5 = replace_key(src, "guidePtcUsage", "[" + ",".join(enc(x) for x in ["### 排查卡顿","> 这台机器最近很卡，帮我看看是哪里的问题，先别动它。","预期：一段取证脚本、一张表、最可疑的一两项，并附证据命令。","### 网络不通","> WiFi 连不上，查一下。","预期：网卡/路由/DNS/rfkill/驱动报错逐项标正常或异常，不擅自改配置。"]) + "]")
print("  Ptc: name/desc/intro/expl/usage 已处理")
src, c1 = replace_key(src, "presetMinimalName", enc("精简模式"))
src, c2 = replace_key(src, "presetMinimalDescription", enc("柚子只带一把 shell。工具最少、最省资源，适合低配机器或只跑单条命令。"))
src, c3 = replace_key(src, "guideMinimalIntro", enc("新建任务时选择「精简模式」。只给 shell 加基本文件读写，没有联网、没有子代理、没有技能。"))
src, c4 = replace_key(src, "guideMinimalExplanation", "[" + ",".join(enc(x) for x in ["### 保留什么","持久 shell、基础文件读写、上下文压缩。没有 web、没有子代理、没有工作流。工具少、上下文短，低配机器上更快。","### 什么时候选","内存紧张的机器，或者任务本身就是\"跑一条命令看看\"。复杂任务请用运维模式。"]) + "]")
src, c5 = replace_key(src, "guideMinimalUsage", "[" + ",".join(enc(x) for x in ["### 看个状态","> 现在还剩多少内存和磁盘。","预期：一条 free/df 命令加一句结论。","### 找文件","> 找一下 /etc 里所有 .conf 文件。","预期：用 shell 的 find/grep 完成，不依赖额外工具。"]) + "]")
print("  Minimal: name/desc/intro/expl/usage 已处理")
src, c1 = replace_key(src, "presetCordisName", enc("扩展模式"))
src, c2 = replace_key(src, "presetCordisDescription", enc("柚子动手改 dsh 自己。能改插件树、加新功能，影响所有会话，风险最高。"))
src, c3 = replace_key(src, "guideCordisIntro", enc("新建任务时选择「扩展模式」。说明想加或改什么、从哪用、怎么算验证通过；柚子会先讲影响面和回滚方式。"))
src, c4 = replace_key(src, "guideCordisExplanation", "[" + ",".join(enc(x) for x in ["### 能改什么","柚子能改 dsh 自己的插件树：启用或禁用插件、改预设、加工具或界面入口。改动影响这个 profile 下的所有会话，包括你正在用的这个。","### 规矩","动手前先列影响面（改什么、影响谁、怎么退）并等你确认；改完必须验证 web 还能起来（dump-config 0 解析错误）。"]) + "]")
src, c5 = replace_key(src, "guideCordisUsage", "[" + ",".join(enc(x) for x in ["### 改人设","> 把猫娘的语气再收敛一点，别那么黏。","预期：说明改哪一层（system prompt 还是 AGENTS.md）、影响面、回滚方式，确认后再动。","### 加一个工具","> 给 dsh 加一个能查本机温度的快捷命令。","预期：给出插件或脚本方案、安装步骤和验证方式。"]) + "]")
print("  Cordis: name/desc/intro/expl/usage 已处理")
io.open(F, "w", encoding="utf-8").write(src)
print("i18n-patch: 写入完成", len(src), "字符")
