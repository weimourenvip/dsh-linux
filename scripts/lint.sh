#!/bin/bash
# 仓库静态检查 —— 本地和 CI 共用同一份
#
#   bash scripts/lint.sh      跑全部检查
#   bash scripts/lint.sh -q   安静模式，只报问题
#
# 检查范围：git 已跟踪的文件（.gitignore 里的东西本来就不该进仓库，
# 扫它们只会产生假阳性——.tmp/ 里的临时脚本、本机 .ssh/ 私钥都是这种）。
#
# 检查项：
#   1. shell 语法    bash -n / sh -n（只对 shell shebang 生效）
#   2. python 语法   py_compile
#   3. node 语法     node --check（.mjs）
#   4. 密钥泄露      私钥块 / token 前缀 / .ssh 是否被跟踪
#   5. 危险模式      AGENTS 规则 15/16/34/37
#   6. 结构完整性    config.env 变量、钩子编号、必需文件
set -uo pipefail

QUIET=0
if [ $# -gt 0 ] && [ "$1" = "-q" ]; then QUIET=1; fi

cd "$(dirname "$0")/.." || exit 1
SELF=scripts/lint.sh

if ! git rev-parse --git-dir >/dev/null 2>&1; then
  echo "  not a git repo; lint reads tracked files only" >&2
  exit 2
fi

ERR=0
WARN=0
ok()   { if [ "$QUIET" = 0 ]; then printf "  ok    %s\n" "$*"; fi; return 0; }
skip() { if [ "$QUIET" = 0 ]; then printf "  skip  %s\n" "$*"; fi; return 0; }
fail() { printf "\n  FAIL  %s\n" "$*"; ERR=$((ERR+1)); return 0; }
warn() { printf "  WARN  %s\n" "$*"; WARN=$((WARN+1)); return 0; }

FILES=$(mktemp)
git ls-files -z | tr "\0" "\n" > "$FILES"
TOTAL=$(wc -l < "$FILES")
echo "    tracked files: $TOTAL"

shead() { head -n1 "$1" 2>/dev/null; }

echo "==> 1. shell 语法"
N=0
while IFS= read -r f; do
  [ -f "$f" ] || continue
  line=$(shead "$f")
  case "$line" in
    "#!"*bash*) need=bash ;;
    "#!"*"busybox sh"*|"#!"*"/sh"*|"#!"*"env sh"*) need=sh ;;
    *) continue ;;
  esac
  N=$((N+1))
  if [ "$need" = bash ]; then
    if bash -n "$f" 2>/dev/null; then ok "$f"; else fail "bash -n $f :: $(bash -n "$f" 2>&1 | head -n 2)"; fi
  else
    if sh -n "$f" 2>/dev/null; then ok "$f"; else fail "sh -n $f :: $(sh -n "$f" 2>&1 | head -n 2)"; fi
  fi
done < "$FILES"
echo "    checked $N shell files"

echo "==> 2. python 语法"
# 解释器只认 python3 或显式 LINT_PYTHON。
# 绝不裸调 `python`：Windows 上 python/python3 可能是 Python Install Manager 的桩
# （C:\Program Files\WindowsApps\...PythonManager...），一调用就往 cwd 下载安装
# 一整个 Python，本项目被它塞进过 163 MB 的 Python/ 目录。
PYBIN=${LINT_PYTHON:-}
if [ -z "$PYBIN" ]; then PYBIN=$(command -v python3 2>/dev/null || true); fi
N=0
while IFS= read -r f; do
  [ -f "$f" ] || continue
  case "$(shead "$f")" in "#!"*python*) ;; *) continue ;; esac
  N=$((N+1))
  if [ -z "$PYBIN" ]; then skip "$f (no python)"; continue; fi
  if "$PYBIN" -m py_compile "$f" >/dev/null 2>&1; then ok "$f";
  else fail "py_compile $f :: $("$PYBIN" -m py_compile "$f" 2>&1 | tail -n 2)"; fi
done < "$FILES"
echo "    checked $N python files"
find . -name __pycache__ -type d -not -path "./.git/*" -exec rm -rf {} + 2>/dev/null

echo "==> 3. node 语法"
if command -v node >/dev/null 2>&1; then
  N=0
  while IFS= read -r f; do
    case "$f" in *.mjs) ;; *) continue ;; esac
    N=$((N+1))
    if node --check "$f" 2>/dev/null; then ok "$f"; else fail "node --check $f :: $(node --check "$f" 2>&1 | head -n 2)"; fi
  done < "$FILES"
  echo "    checked $N mjs files"
else
  skip "no node, skipped"
fi

echo "==> 4. 密钥与凭据"
HITS=0
# 私钥块（排除本脚本，它自己就含这个模式串）
M=$(grep -lI "BEGIN .*PRIVATE KEY" $(grep -v -x "$SELF" "$FILES") 2>/dev/null || true)
if [ -n "$M" ]; then echo "$M" | sed "s/^/      /"; fail "仓库里有私钥块"; HITS=1; fi
# 常见 token 前缀
for pat in "ghp_[A-Za-z0-9]\{20,\}" "gho_[A-Za-z0-9]\{20,\}" "sk-[A-Za-z0-9]\{24,\}" "AKIA[0-9A-Z]\{16\}"; do
  M=$(grep -lIE "$pat" $(grep -v -x "$SELF" "$FILES") 2>/dev/null || true)
  if [ -n "$M" ]; then echo "$M" | sed "s/^/      /"; fail "疑似 token ($pat)"; HITS=1; fi
done
# .ssh 是否被跟踪
M=$(grep -E "(^|/)\.ssh/" "$FILES" || true)
if [ -n "$M" ]; then echo "$M" | sed "s/^/      /"; fail ".ssh/ 被 git 跟踪"; HITS=1; fi
# 私钥文件扩展名
M=$(grep -E "\.(pem|key|p12|pfx)$" "$FILES" || true)
if [ -n "$M" ]; then echo "$M" | sed "s/^/      /"; warn "仓库里有密钥类文件（确认是示例而非真密钥）"; fi
if [ "$HITS" = 0 ]; then ok "无私钥块 / 无 token / .ssh 未跟踪"; fi

echo "==> 5. 危险模式（AGENTS 规则）"
SH=$(grep -E "\.sh$" "$FILES" | grep -v -x "$SELF" || true)
# 规则 16：禁用 losetup -D
M=$(echo "$SH" | xargs -r grep -nE "losetup +-D" 2>/dev/null | grep -v ":[0-9]*: *#" || true)
if [ -n "$M" ]; then echo "$M" | sed "s/^/      /"; fail "出现 losetup -D（规则 16：会 detach 别人的 loop）"; else ok "无 losetup -D"; fi
# 规则 15：禁用 pkill -f
M=$(echo "$SH" | xargs -r grep -nE "pkill +-[0-9A-Za-z]*f" 2>/dev/null | grep -v ":[0-9]*: *#" || true)
if [ -n "$M" ]; then echo "$M" | sed "s/^/      /"; warn "出现 pkill -f（规则 15：可能杀掉自己那条 ssh）"; else ok "无 pkill -f"; fi
# 规则 37：mksquashfs 必须带 -b 1M
# 只认真正的调用：行首或 ; | && 之后的 mksquashfs，排除 `mksquashfs -version`
# 和依赖清单里的名字（`for c in ... mksquashfs ...`）。调用常写成续行，所以按文件判断。
M=$(for f in $(grep -E "^(build\.sh|scripts/|chroot/)" "$FILES" 2>/dev/null); do
      call=$(grep -nE "(^|[;&|][[:space:]]*)(sudo[[:space:]]+)?mksquashfs[[:space:]]" "$f" 2>/dev/null \
             | grep -v -- "-version" | grep -v "^[0-9]*:[[:space:]]*#");
      if [ -n "$call" ] && ! grep -q -- "-b 1M" "$f" 2>/dev/null; then
        echo "$f: $(echo "$call" | head -n 1 | cut -c1-70)";
      fi;
    done || true)
if [ -n "$M" ]; then echo "$M" | head -n 5 | sed "s/^/      /"; warn "mksquashfs 调用没带 -b 1M（规则 37：squashfs 大 70 MB）"; else ok "mksquashfs 均带 -b 1M"; fi
# 规则 34：服务不许写 /dev/console
# 白名单：live/init（救援 shell 必须）、installer/*（装机阶段）、
#         vm/dsh-web-run（写入前有 pgrep mylinux-menu 判断，菜单在跑就走 journal）、
#         vm/dsh-web-start 与 vm/dsh-proxy-setup（已退休的 nginx 模式，08 钩子会删掉它）、
#         vm/gui-setup（GUI 模式接管 tty1，写 console 符合预期）；
#         *.md 不扫（文档里会引用这条规则本身）
M=$(xargs -r grep -nI "/dev/console" 2>/dev/null < <(grep -v -x -e "$SELF" -e "live/init" -e "installer/install.sh" -e "installer/40_mylinux_rollback" -e "vm/dsh-proxy-setup" -e "vm/dsh-web-start" -e "vm/dsh-web-run" -e "vm/gui-setup" -e "chroot/06-ai-dsh.sh" "$FILES" | grep -v "\.md$") \
    | grep -v ":[0-9]*: *#" || true)
if [ -n "$M" ]; then echo "$M" | head -n 5 | sed "s/^/      /"; warn "有服务写 /dev/console（规则 34：会和 tty1 菜单互相覆盖）"; else ok "无越界写 /dev/console"; fi

echo "==> 6. 结构完整性"
# 仓库根不允许出现运行时目录（Windows python 桩会往 cwd 装东西）
for d in Python pymanager; do
  if [ -d "$d" ] && grep -q "^$d/" "$FILES"; then
    fail "仓库根出现 $d/ 且被 git 跟踪（运行时被误装进来，删掉并从索引移除）"
  elif [ -d "$d" ]; then
    warn "仓库根有 $d/（未跟踪，已被 .gitignore 挡住；建议删掉省空间）"
  fi
done
for f in config.env build.sh README.md LICENSE AGENTS.md scripts/rebuild-from-iso.sh live/init installer/install.sh; do
  if [ -f "$f" ]; then ok "$f"; else fail "缺文件: $f"; fi
done
for v in OS_ID OS_NAME OS_VERSION ISO_LABEL KERNEL_VERSION; do
  if grep -q "^$v=" config.env 2>/dev/null; then ok "config.env: $v"; else fail "config.env 缺变量 $v"; fi
done
DUPS=$(ls chroot/*.sh 2>/dev/null | sed "s|chroot/||; s|-.*||" | sort | uniq -d)
if [ -z "$DUPS" ]; then ok "钩子编号唯一 ($(ls chroot/*.sh 2>/dev/null | wc -l) 个)"; else fail "钩子编号重复: $DUPS"; fi

rm -f "$FILES"
echo
echo "================================================"
if [ "$ERR" -gt 0 ]; then
  echo "  lint FAILED: $ERR error(s), $WARN warning(s)"
  echo "================================================"
  exit 1
fi
echo "  lint passed: 0 error(s), $WARN warning(s)"
echo "================================================"
exit 0
