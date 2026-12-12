#!/bin/bash
# 钩子：无头环境下的网络配置入口
#   1) 交互式：net-setup（封装 nmtui）
#   2) 免交互：U 盘根目录放 wifi.conf，开机自动连
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive

echo "--- 确认 WiFi 依赖在位"
for p in wpasupplicant iw rfkill network-manager; do
  if dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"; then
    echo "    ok   $p"
  else
    apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    补装 $p" || echo "    缺   $p"
  fi
done

echo "--- 主机名写入 WiFi 相关策略"
# 不要让 NM 接管 lo，避免干扰
mkdir -p /etc/NetworkManager/conf.d
cat > /etc/NetworkManager/conf.d/99-base.conf <<'CONF'
[main]
dns=default
plugins=ifupdown,keyfile

[ifupdown]
managed=false

[device]
wifi.scan-rand-mac-address=no
CONF

echo "--- 包装 net-setup / net-status"
cp -f /root/hooks/vm/net-setup /usr/local/bin/net-setup
cp -f /root/hooks/vm/wifi-setup /usr/local/bin/wifi-setup
mkdir -p /etc/profile.d
cp -f /root/hooks/vm/profile-status.sh /etc/profile.d/00-mylinux-status.sh
chmod 755 /usr/local/bin/net-setup /usr/local/bin/wifi-setup
chmod 644 /etc/profile.d/00-mylinux-status.sh
cat > /usr/local/bin/net-status <<'NS'
#!/bin/bash
echo "== interfaces =="
ip -br addr
echo
echo "== default route =="
ip route | grep default || echo "  (no default route)"
echo
echo "== NM devices =="
nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status 2>/dev/null || true
echo
echo "== wifi scan =="
nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list 2>/dev/null | head -n 12 || echo "  (no wifi device)"
echo
echo "== rfkill =="
rfkill list 2>/dev/null || true
echo
echo "== driver/firmware =="
sudo dmesg 2>/dev/null | grep -iE "iwlwifi|rtw|ath10k|firmware.*(fail|error)" | tail -n 6 || echo "  (need root for dmesg)"
NS
chmod 755 /usr/local/bin/net-setup /usr/local/bin/net-status

echo "--- U 盘免交互配网：/run/live/medium/wifi.conf"
cat > /usr/local/bin/wifi-from-medium <<'WF'
#!/bin/bash
# 从介质读 wifi.conf 自动连接。格式：
#   SSID=我的WiFi
#   PSK=密码
#   HIDDEN=no        （可选）
# 也支持多个网络：重复 SSID/PSK 对会被依次尝试（简化为只取第一组）
CONF=/run/live/medium/wifi.conf
[ -f "$CONF" ] || exit 0
. "$CONF" 2>/dev/null || true
[ -n "${SSID:-}" ] || { echo "wifi.conf has no SSID"; exit 0; }
echo "WiFi from medium: $SSID"
for i in 1 2 3 4 5 6; do
  nmcli radio wifi on >/dev/null 2>&1
  rfkill unblock wifi bluetooth >/dev/null 2>&1 || true
  nmcli device wifi rescan >/dev/null 2>&1 || true
  sleep 3
  if [ "${HIDDEN:-no}" = yes ]; then
    nmcli device wifi connect "$SSID" password "${PSK:-}" hidden yes >/dev/null 2>&1 && break
  else
    nmcli device wifi connect "$SSID" password "${PSK:-}" >/dev/null 2>&1 && break
  fi
  echo "  attempt $i failed, retrying..."
done
nmcli -t -f DEVICE,STATE,CONNECTION device status 2>/dev/null
WF
chmod 755 /usr/local/bin/wifi-from-medium

cat > /etc/systemd/system/wifi-from-medium.service <<'UNIT'
[Unit]
Description=Connect WiFi from live medium wifi.conf
After=NetworkManager.service
Wants=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/wifi-from-medium
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT
systemctl enable wifi-from-medium.service 2>/dev/null || true

echo "--- motd 补充网络提示"
cat >> /etc/motd <<'MOTD'

  Network:
      Wired : plug in a cable (NetworkManager, DHCP automatic)
      WiFi  : sudo net-setup      (TUI: scan WiFi, enter password)
      Check : net-status
      Auto  : put wifi.conf (SSID=xx / PSK=yy) on the data partition
MOTD

echo "--- 钩子 07 完成"
