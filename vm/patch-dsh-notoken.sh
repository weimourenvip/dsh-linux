#!/bin/bash
# 幂等：给 dsh 的 client-connection 打「跳过 token」补丁
set -e
BASE=/opt/dsh/lib/node_modules/@deepseek-ai/dsh/node_modules/@deepseek-ai/dsh-client-connection
F="$BASE/lib/index.js"
[ -f "$F" ] || { echo "patch: $F not found"; exit 2; }
/opt/nodejs/bin/node /usr/local/lib/mylinux/dsh-notoken.mjs "$F"
/opt/nodejs/bin/node --check "$F" && echo "patch: syntax OK"
