
import io, os, shutil, sys, datetime, re

M = "/var/lib/dsh/.dsh/profiles/web/node_modules"
stamp = datetime.datetime.now().strftime("%m%d-%H%M")
backup = "/root/plugin-lan-backup-" + stamp
os.makedirs(backup, exist_ok=True)

PRIV = r"(10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+)"

# ---------- avatar-plus ----------
ap = os.path.join(M, "dsh-avatar-plus/lib/index.js")
shutil.copy2(ap, os.path.join(backup, "avatar-plus-index.js"))
s = io.open(ap, encoding="utf-8").read()
old = r'const LOCAL_HOST_RE = /^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/i;'
new = r'const LOCAL_HOST_RE = /^(localhost|127\.0\.0\.1|\[::1\]|' + PRIV + r')(:\d+)?$/i;'
if old in s:
    s = s.replace(old, new, 1)
    io.open(ap, "w", encoding="utf-8").write(s)
    print("  avatar-plus: LOCAL_HOST_RE 已放宽到私有网段")
elif "192\\.168" in s:
    print("  avatar-plus: 已打过补丁")
else:
    print("  avatar-plus: !! 锚点未命中")

# ---------- persona-kit ----------
pk = os.path.join(M, "dsh-persona-kit/lib/http.js")
shutil.copy2(pk, os.path.join(backup, "persona-kit-http.js"))
s = io.open(pk, encoding="utf-8").read()

old_local = "const LOCAL = new Set(['localhost', '127.0.0.1', '::1'])"
new_local = ("const LOCAL = new Set(['localhost', '127.0.0.1', '::1'])\n"
             "const PRIVATE_HOST_RE = /^(%s)$/" % PRIV)
if old_local in s and "PRIVATE_HOST_RE" not in s:
    s = s.replace(old_local, new_local, 1)
    print("  persona-kit: 加了 PRIVATE_HOST_RE")

old_sock = ("  const a = req.socket?.remoteAddress || ''\n"
            "  if (a !== '127.0.0.1' && a !== '::1' && a !== '::ffff:127.0.0.1') return false")
new_sock = ("  const a = String(req.socket?.remoteAddress || '').replace(/^::ffff:/, '')\n"
            "  const isLoop = a === '127.0.0.1' || a === '::1'\n"
            "  if (!isLoop && !PRIVATE_HOST_RE.test(a)) return false")
if old_sock in s:
    s = s.replace(old_sock, new_sock, 1)
    print("  persona-kit: socket 校验放宽到私有网段")

old_host = "  if (host !== '' && !LOCAL.has(hostname)) return false"
new_host = "  if (host !== '' && !LOCAL.has(hostname) && !PRIVATE_HOST_RE.test(hostname)) return false"
if old_host in s:
    s = s.replace(old_host, new_host, 1)
    print("  persona-kit: Host 校验放宽到私有网段")

old_orig = "try { if (!LOCAL.has(new URL(origin).hostname)) return false } catch { return false }"
new_orig = "try { const oh = new URL(origin).hostname; if (!LOCAL.has(oh) && !PRIVATE_HOST_RE.test(oh)) return false } catch { return false }"
if old_orig in s:
    s = s.replace(old_orig, new_orig, 1)
    print("  persona-kit: Origin 校验放宽到私有网段")

io.open(pk, "w", encoding="utf-8").write(s)
print("  备份在:", backup)


# ---------------------------------------------------------------------------
# 附带：关掉 dsh-persona-kit 输入框里重复的「表情包」按钮
#
# 现象：persona-kit 和 dsh-meme 都往 conversation.input.left 插按钮，
#       输入框里出现两个 😊，其中 persona-kit 那个指向它自己的空图库（死的）。
# 做法：把它的 MemeButton 渲染改成 return null（注意不要加行尾注释，
#       否则会把紧跟的 } 一起注释掉 —— 踩过）。
# ---------------------------------------------------------------------------
def disable_persona_kit_meme_button():
    p = os.path.join(M, "dsh-persona-kit/lib/client.js")
    if not os.path.isfile(p):
        print("  persona-kit: 未安装，跳过按钮处理")
        return
    s = io.open(p, encoding="utf-8").read()
    old = "return h(MemeButton, {});"
    if "return h(MemeButton" not in s:
        print("  persona-kit: 重复按钮已关闭")
        return
    if s.count(old) != 1:
        print("  persona-kit: !! MemeButton 出现 %d 次，跳过" % s.count(old))
        return
    s = s.replace(old, "return null;", 1)
    io.open(p, "w", encoding="utf-8").write(s)
    print("  persona-kit: 已关闭重复的 😊 按钮")


disable_persona_kit_meme_button()
