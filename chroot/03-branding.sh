#!/bin/bash
# 钩子：品牌 / 系统标识
set -e
. /root/hooks/env.sh

BRAND_DIR=/root/hooks/brand

render() {
  sed -e "s|@OS_NAME@|$OS_NAME|g" \
      -e "s|@OS_ID@|$OS_ID|g" \
      -e "s|@OS_VERSION@|$OS_VERSION|g" \
      -e "s|@OS_CODENAME@|$OS_CODENAME|g" \
      -e "s|@OS_PRETTY@|$OS_PRETTY|g" \
      "$1"
}

echo "--- 写 os-release"
# Debian 12 起 /usr/lib/os-release 是真身，/etc/os-release 只是指向它的软链。
# 必须先拆软链，否则 "cp 给自己" 会失败，而直接 cat > 会写穿软链。
rm -f /etc/os-release
mkdir -p /usr/lib
if [ -d "$BRAND_DIR" ] && [ -f "$BRAND_DIR/os-release" ]; then
  render "$BRAND_DIR/os-release" > /usr/lib/os-release
  [ -f "$BRAND_DIR/issue" ] && render "$BRAND_DIR/issue" > /etc/issue
else
  echo "--- 找不到 brand 模板，用内置内容"
  cat > /usr/lib/os-release <<EOF
PRETTY_NAME="$OS_PRETTY"
NAME="$OS_NAME"
VERSION_ID="$OS_VERSION"
VERSION="$OS_VERSION ($OS_CODENAME)"
VERSION_CODENAME=$OS_CODENAME
ID=$OS_ID
ID_LIKE=debian
HOME_URL="https://example.com/"
EOF
  printf '%s %s \\n \\l\n\n' "$OS_NAME" "$OS_VERSION" > /etc/issue
fi
chmod 644 /usr/lib/os-release
ln -sf ../usr/lib/os-release /etc/os-release
echo "    /etc/os-release -> $(readlink /etc/os-release)"

echo "--- 主机名（增量重建也要跟着 OS_ID 走）"
if [ -n "${OS_ID:-}" ]; then
  printf "%s\n" "$OS_ID" > /etc/hostname
  if grep -q "^127.0.1.1" /etc/hosts 2>/dev/null; then
    sed -i "s/^127.0.1.1.*/127.0.1.1\t$OS_ID/" /etc/hosts
  else
    echo "127.0.1.1\t$OS_ID" >> /etc/hosts
  fi
  echo "    hostname -> $(cat /etc/hostname)"
fi

echo "--- lsb-release"
cat > /etc/lsb-release <<EOF
DISTRIB_ID=$OS_NAME
DISTRIB_RELEASE=$OS_VERSION
DISTRIB_CODENAME=$OS_CODENAME
DISTRIB_DESCRIPTION="$OS_PRETTY"
EOF
command -v lsb_release >/dev/null 2>&1 \
  || apt-get install -y --no-install-recommends lsb-release >/dev/null 2>&1 \
  || echo "    lsb-release 未安装（不影响启动）"

echo "--- 登录提示"
cat > /etc/motd <<EOF

  $OS_PRETTY
  ============================================================
  Install to disk : sudo bash /run/live/medium/installer/install.sh
  Network         : sudo net-setup          (WiFi / advanced)
  Network status  : net-status
  AI control plane: open http://<this-ip>:8080/   (run: ai-url)
  Serial console  : 115200 8N1
  ============================================================

EOF
rm -f /etc/update-motd.d/10-uname 2>/dev/null || true

echo "--- 钩子 03 完成"
