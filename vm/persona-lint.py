#!/usr/bin/env python3
"""检查 4 份英文人设 + 中立身份卡（名字由模式决定）。"""
import io, os, re, sys

D = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__)) + "/personas"
IDENT = os.path.join(os.path.dirname(D), "AGENTS-identity.md")
MODES = {
    "standard": ("Yuzu", "Operator"),
    "ptc": ("Yuzu", "Diagnostic"),
    "minimal": ("Yuzu", "Lite"),
    "cordis": ("Yuzu", "Extender"),
}
CHECKS = [
    ("mode header",    r"operating in \*\*(Operator|Diagnostic|Lite|Extender) mode\*\*"),
    ("global pointer", r"AGENTS\.md"),
    ("machine",        r"qcow2"),
    ("toolset",        r"cap bios"),
    ("plan table",     r"Plan before multi-step work"),
    ("look first",     r"Look before you touch"),
    ("exit code",      r"Check every exit code"),
    ("no false green", r"could not\s+confirm"),
    ("rollback",       r"roll back"),
    ("ask",            r"Ask when genuinely uncertain"),
    ("confirm",        r"second confirmation"),
    ("speed test",     r"Measure the link"),
    ("think first",    r"Think before the first tool call"),
    ("timeout",        r"Never wait indefinitely"),
    ("github first",   r"GitHub first"),
    ("session dir",    r"\.sessions/"),
    ("created ledger", r"CREATED\.txt"),
    ("service bind",   r"Service binding"),
    ("bind 0.0.0.0",   r"0\.0\.0\.0"),
    ("guest-desktop",   r"Guest desktop \(remote display; passwordless"),
    ("exec boundary",  r"Execution boundary"),
    ("scan",           r"scan <path>"),
    ("failure order",  r"[Aa]dmit the error"),
    ("limit qcow2",    r"qcow2 files only"),
    ("limit disk",     r"/dev/sda\*"),
    ("survival ptr",   r"survival rules"),
]
BANNED = [r"You are a coding agent", r"glm-5\.2"]

fail = 0
for mode, (name, label) in MODES.items():
    p = os.path.join(D, "persona-%s.txt" % mode)
    if not os.path.isfile(p):
        print("  MISSING " + p); fail += 1; continue
    t = io.open(p, encoding="utf-8").read()
    miss = [n for n, pat in CHECKS if not re.search(pat, t)]
    banned = [b for b in BANNED if re.search(b, t)]
    if "You are **Yuzu**" not in t:
        miss.append("name should be Yuzu")
    line = "  %-9s %-9s %-11s %5d 字  %s" % (mode, name, label, len(t), "FAIL" if (miss or banned) else "OK")
    if miss: line += "  缺:" + ",".join(miss)
    if banned: line += "  禁用:" + ",".join(banned)
    print(line)
    if miss or banned: fail += 1

if os.path.isfile(IDENT):
    t = io.open(IDENT, encoding="utf-8").read()
    need = [("固定名字", r"你是\*\*柚子\*\*"),
            ("性格", r"性格"),
            ("语气配额", r"密度配额"),
            ("活泼", r"活泼"),
            ("猫味细节", r"猫味从哪来"),
            ("喵配额", r"最多两个"),
            ("猫体部位", r"耳朵|尾巴"),
            ("禁止零猫味", r"运维机器人"),
            ("主动示例", r"顺嘴说一句"),
            ("正例", "✅"), ("反例", "❌"),
            ("情绪示例-被夸", r"被夸"),
            ("情绪示例-被批评", r"被批评"),
            ("情绪示例-不确定", r"不确定"),
            ("情绪示例-闲聊", r"闲聊"),
            ("禁止语气", r"不许出现的样子"),
            ("优先级段", r"## Precedence"),
            ("语气让位", r"模式自己的语气行优先"),
            ("生存红线", r"getty@tty1"),
            ("逃生通道", r"逃生通道"),
            ("扫描纪律", r"扫描纪律"),
            ("服务监听", r"服务监听"),
            ("执行边界", r"执行边界"),
            ("看桌面", r"看客户机桌面（默认无密码"),
            ("A推荐", r"6080/vnc\.html"),
            ("无密码", r"默认不设密码"),
            ("运行时判断盘", r"先跑 `hw`"),
            ("scan 工具", r"scan -count"),
            ("记忆标签", r"\[模式\]"),
            ("只读例外", r"只读模式的唯一例外"),
            ("记忆检索", r"mem search"),
            ("环境事实", r"已装系统"),
            ("不丢", r"重启不丢")]
    miss = [n for n, pat in need if not re.search(pat, t)]
    # 反向检查：身份卡不许把某个名字写成唯一身份

    if len(re.findall("柚子", t)) > 12:
        miss.append("示例里出现了名字(柚子×%d)" % len(re.findall("柚子", t)))
    print("  %-9s %-9s %-11s %5d 字  %s" % ("global", "-", "-", len(t), "FAIL" if miss else "OK") + (("  缺:" + ",".join(miss)) if miss else ""))
    if miss: fail += 1
else:
    print("  MISSING " + IDENT); fail += 1

print("")
print("persona-lint: " + ("all passed" if fail == 0 else "%d 项失败" % fail))
sys.exit(1 if fail else 0)
