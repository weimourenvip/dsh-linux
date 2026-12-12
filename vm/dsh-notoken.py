#!/usr/bin/env python3
# 关闭 dsh 的 launch token 校验：只改 tokenMatches 的函数体，其余代码路径不动
import sys, io, os

PATH = sys.argv[1] if len(sys.argv) > 1 else ""
if not PATH or not os.path.isfile(PATH):
    print("patch: file not found:", PATH); sys.exit(2)

OLD = ('function tokenMatches(actual, expected) {\n'
       '\tconst actualBytes = Buffer.from(actual, "utf8");\n'
       '\tconst expectedBytes = Buffer.from(expected, "utf8");\n'
       '\treturn actualBytes.byteLength === expectedBytes.byteLength && timingSafeEqual(actualBytes, expectedBytes);\n'
       '}')

NEW = ('function tokenMatches(actual, expected) {\n'
       '\t// MyLinux patch: skip launch-token comparison.\n'
       '\t// Access control is delegated to the nginx layer (Basic Auth / subnet).\n'
       '\treturn true;\n'
       '}')

s = io.open(PATH, encoding="utf-8").read()
if "MyLinux patch: skip launch-token" in s:
    print("patch: already applied"); sys.exit(0)
if OLD not in s:
    print("patch: pattern NOT found (dsh version changed?)"); sys.exit(3)
s = s.replace(OLD, NEW, 1)
io.open(PATH, "w", encoding="utf-8").write(s)
print("patch: applied")