#!/bin/bash
# 钩子：把 DSH（DeepSeek Harness）的 Web 控制面装进底座
#   Node 24 LTS + @deepseek-ai/dsh + systemd 服务，监听管理网卡
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive

NODE_VER="${NODE_VER:-24.22.3}"
DSH_VER="${DSH_VER:-0.2.2-rc.5}"
REGISTRY="https://registry.npmmirror.com"
NODE_MIRROR="https://registry.npmmirror.com/-/binary/node"

# ---------- 抗掐断下载：整段失败就按 2MB 分块拼 ----------
fetch() {
  url="$1"; out="$2"
  sz=$(curl -sIL -m 30 "$url" | awk 'tolower($1)=="content-length:"{v=$2} END{gsub(/\r/,"",v); print v}')
  [ -n "$sz" ] || { echo "取不到大小: $url"; return 1; }
  rm -f "$out"
  # 先整段下
  curl -sL -C - --max-time 300 --retry 2 -o "$out" "$url" 2>/dev/null
  got=$(stat -c %s "$out" 2>/dev/null || echo 0)
  if [ "$got" = "$sz" ]; then echo "整段下载 OK ($((sz/1048576)) MB)"; return 0; fi
  echo "整段只有 $((got/1048576))/$((sz/1048576)) MB，改分块下载"
  rm -f "$out"; : > "$out"
  CH=2097152
  N=$(( (sz + CH - 1) / CH ))
  i=0
  while [ $i -lt $N ]; do
    off=$(( i * CH )); end=$(( off + CH - 1 ))
    [ "$end" -ge "$sz" ] && end=$(( sz - 1 ))
    ok=0
    for try in 1 2 3; do
      if curl -sL --max-time 60 -r "$off-$end" -o /tmp/_chunk "$url"; then
        exp=$(( end - off + 1 ))
        g=$(stat -c %s /tmp/_chunk 2>/dev/null || echo 0)
        if [ "$g" = "$exp" ]; then cat /tmp/_chunk >> "$out"; ok=1; break; fi
      fi
      sleep 1
    done
    [ "$ok" = 1 ] || { echo "分块 $i 失败"; return 1; }
    i=$(( i + 1 ))
  done
  rm -f /tmp/_chunk
  got=$(stat -c %s "$out" 2>/dev/null || echo 0)
  [ "$got" = "$sz" ] && { echo "分块下载完成 ($((sz/1048576)) MB)"; return 0; }
  echo "大小不符 $got/$sz"; return 1
}

echo "--- 1/6 下载 Node.js $NODE_VER"
mkdir -p /opt/nodejs
TB=/tmp/node-v$NODE_VER.tar.xz
fetch "$NODE_MIRROR/v${NODE_VER}/node-v${NODE_VER}-linux-x64.tar.xz" "$TB" || {
  echo "Node 下载失败，跳过 DSH 安装（底座仍可用）"
  exit 0
}
tar -xf "$TB" -C /opt/nodejs --strip-components=1
rm -f "$TB"
ln -sf /opt/nodejs/bin/node /usr/local/bin/node
ln -sf /opt/nodejs/bin/npm  /usr/local/bin/npm
ln -sf /opt/nodejs/bin/npx  /usr/local/bin/npx
echo "    node: $(/opt/nodejs/bin/node -v)"

echo "--- 2/6 临时装编译工具（原生模块可能需要）"
apt-get install -y -qq python3 build-essential >/dev/null 2>&1 || true

echo "--- 3/6 npm 安装 @deepseek-ai/dsh@$DSH_VER（registry=npmmirror）"
mkdir -p /opt/dsh
export npm_config_registry="$REGISTRY"
export npm_config_fund=false npm_config_audit=false npm_config_progress=false
/opt/nodejs/bin/npm install -g --prefix /opt/dsh "@deepseek-ai/dsh@$DSH_VER" 2>&1 | tail -n 12 || {
  echo "npm 安装失败"
  apt-get purge -y python3 build-essential >/dev/null 2>&1 || true
  apt-get autoremove -y >/dev/null 2>&1 || true
  exit 1
}
echo "    dsh 体积: $(du -sh /opt/dsh 2>/dev/null | cut -f1)"
[ -x /opt/dsh/bin/dsh ] || { echo "没找到 /opt/dsh/bin/dsh"; ls /opt/dsh/bin 2>/dev/null; exit 1; }
/opt/dsh/bin/dsh --version 2>&1 | head -n 2 || true

echo "--- 4/6 用户与启动包装"
id dsh >/dev/null 2>&1 || useradd -r -m -d /var/lib/dsh -s /usr/sbin/nologin dsh
mkdir -p /var/lib/dsh/.dsh
chown -R dsh:dsh /var/lib/dsh

cat > /usr/local/bin/dsh-web-start <<'WRAP'
#!/bin/bash
# DSH Web 入口总控
#   架构：浏览器 --(8080, nginx)--> 127.0.0.1:3080 (dsh)
#   dsh 只绑 loopback：与 IP 变化彻底解耦，也符合它"禁止绑全网卡"的安全约束
#   nginx 负责：对外监听、注入启动 token（用户无需手填 URL）、WebSocket 透传
set -u
PORT="${DSH_PORT:-3080}"
WEBPORT="${DSH_WEB_PORT:-8080}"
RUN=/run/dsh-web
mkdir -p "$RUN"
export DSH_HOME=/var/lib/dsh/.dsh

IP=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | grep -v '^127\.' | head -n1)

# ---- 起 dsh（输出留档，稍后从中取 token）----
setpriv --reuid=dsh --regid=dsh --init-groups /opt/dsh/bin/dsh --profile web --no-open \
  --host 127.0.0.1 --port "$PORT" \
  --public-url "http://127.0.0.1:$PORT/" \
  --trusted-host "127.0.0.1:$PORT" 127.0.0.1 "localhost:$PORT" localhost \
  >> "$RUN/dsh.log" 2>&1 &
DSHPID=$!
echo "$DSHPID" > "$RUN/pid"

# ---- 等 dsh 打印带 token 的 URL，取出路径+查询串 ----
TAIL=""
for i in $(seq 1 90); do
  U=$(grep -aoE 'https?://[^[:space:]]+' "$RUN/dsh.log" 2>/dev/null | tail -n1)
  if [ -n "${U:-}" ]; then
    TAIL=$(echo "$U" | sed -E 's#^https?://[^/]+##')
    break
  fi
  kill -0 "$DSHPID" 2>/dev/null || { echo "dsh exited early" > /dev/console; tail -n 20 "$RUN/dsh.log" > /dev/console; exit 1; }
  sleep 1
done
[ -z "$TAIL" ] && TAIL="/"
echo "$TAIL" > "$RUN/tail"

# ---- 可选 Basic Auth（/etc/mylinux/dsh-proxy.conf 里设 DSH_BASIC_USER/PASS）----
AUTH=""
if [ -r /etc/mylinux/dsh-proxy.conf ]; then
  . /etc/mylinux/dsh-proxy.conf
  if [ -n "${DSH_BASIC_USER:-}" ] && [ -n "${DSH_BASIC_PASS:-}" ]; then
    printf '%s:%s\n' "$DSH_BASIC_USER" "$(printf '%s' "$DSH_BASIC_PASS" | openssl passwd -6 -stdin)" > /etc/nginx/.dsh-htpasswd
    chmod 640 /etc/nginx/.dsh-htpasswd
    chown root:www-data /etc/nginx/.dsh-htpasswd 2>/dev/null || true
    AUTH="auth_basic \"DSH\"; auth_basic_user_file /etc/nginx/.dsh-htpasswd;"
  fi
fi

# ---- 生成 nginx 站点 ----
mkdir -p /etc/nginx/sites-available /etc/nginx/sites-enabled
cat > /etc/nginx/sites-available/dsh-web <<NGX
server {
    listen $WEBPORT default_server;
    listen [::]:$WEBPORT default_server;
    server_name _;
    client_max_body_size 200m;

    # 入口：自动补上 dsh 的启动 token，用户直接开 http://<ip>:$WEBPORT/ 即可
    location = / {
        $AUTH
        proxy_pass http://127.0.0.1:$PORT$TAIL;
        proxy_http_version 1.1;
        proxy_set_header Host 127.0.0.1:$PORT;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_read_timeout 3600s;
        proxy_buffering off;
    }

    # 其余请求（资产、API、WebSocket）
    location / {
        $AUTH
        proxy_pass http://127.0.0.1:$PORT;
        proxy_http_version 1.1;
        proxy_set_header Host 127.0.0.1:$PORT;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_read_timeout 3600s;
        proxy_buffering off;
    }
}
NGX
ln -sf /etc/nginx/sites-available/dsh-web /etc/nginx/sites-enabled/dsh-web
if [ -f /etc/nginx/sites-enabled/default ]; then rm -f /etc/nginx/sites-enabled/default; fi

if nginx -t >/dev/null 2>&1; then
  systemctl reload nginx 2>/dev/null || systemctl restart nginx 2>/dev/null || nginx
else
  echo "nginx config test failed" > /dev/console
fi

{
  echo ""
  echo "  ===== DSH AI control plane ====="
  echo "  open in browser: http://${IP:-<this-ip>}:$WEBPORT/"
  echo "  (token injected automatically; no manual URL needed)"
  echo "  first use: Settings -> Models -> DeepSeek API key"
  echo "  ==============================="
  echo ""
} > /dev/console 2>/dev/null

wait "$DSHPID"
WRAP
chmod 755 /usr/local/bin/dsh-web-start

mkdir -p /etc/mylinux
cat > /etc/mylinux/dsh-proxy.conf <<'PC'
# DSH 反代可选项
#DSH_BASIC_USER="admin"
#DSH_BASIC_PASS="CHANGE_ME"
PC

cat > /etc/systemd/system/dsh-web.service <<'UNIT'
[Unit]
Description=DSH Web - AI control plane (nginx front, token injected)
After=network.target
Wants=network.target

[Service]
Type=simple
User=root
Group=root
# cwd 决定 workspaceRoot 与 AGENTS.md 项目链根
WorkingDirectory=/root
Environment=DSH_PORT=3080
Environment=DSH_WEB_PORT=8080
ExecStart=/usr/local/bin/dsh-web-start
Restart=on-failure
RestartSec=5
KillMode=mixed
TimeoutStopSec=20
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
UNIT

echo "--- 5/6 清掉临时编译工具"
apt-get purge -y python3 build-essential >/dev/null 2>&1 || true
apt-get autoremove -y >/dev/null 2>&1 || true

echo "--- 6/6 启用服务 + 写提示"
systemctl enable dsh-web.service 2>/dev/null || true
cat >> /etc/motd <<'MOTD'

  AI 控制面（DSH Web）:  http://<本机IP>:3080/
      systemctl status dsh-web     查看状态
      journalctl -u dsh-web -f     看日志
      首次使用在 Web 界面 Settings -> Models 填 DeepSeek API Key

MOTD
echo "--- 钩子 06 完成"
