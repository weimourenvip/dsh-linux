#!/bin/bash
# 钩子：机械盘友好（plocate 索引 + scan 封装 + readahead + smartctl）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
VM=/root/hooks/vm

echo "--- plocate / smartmontools"
for p in plocate smartmontools; do
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" \
    && echo "    已有 $p" \
    || { apt-get install -y --no-install-recommends "$p" >/dev/null 2>&1 && echo "    装上 $p" || echo "    [WARN] $p 安装失败"; }
done

echo "--- scan 封装命令"
install -m 755 "$VM/mylinux-scan" /usr/local/bin/scan
echo "    已装 /usr/local/bin/scan"

echo "--- updatedb 排除规则（伪文件系统 / 构建产物 / 客户机镜像）"
cat > /etc/updatedb.conf <<'EOF'
PRUNE_BIND_MOUNTS="yes"
PRUNENAMES=".git .cache"
PRUNEPATHS="/tmp /var/tmp /var/cache /proc /sys /dev /run /var/lib/mylinux/build /var/lib/mylinux/vms /var/lib/docker"
PRUNEFS="NFS nfs4 afs btrfs iso9660 squashfs tmpfs devtmpfs proc sysfs sysv cgroup cgroup2 overlay aufs fuse fusectl securityfs debugfs tracefs pstore"
EOF
echo "    已写 /etc/updatedb.conf"

echo "--- readahead（机械盘 1MB，SSD 不动）"
cat > /etc/udev/rules.d/60-mylinux-readahead.rules <<'EOF'
# 机械盘把 read_ahead_kb 降到 1024（减少随机读浪费）；SSD/NVMe 不命中
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/read_ahead_kb}="1024"
EOF
echo "    已写 udev 规则"

echo "--- 首启建索引（后台低优先级，只跑一次）"
cat > /etc/systemd/system/mylinux-firstboot-updatedb.service <<'EOF'
[Unit]
Description=Build the plocate index once on first boot (idle IO priority)
ConditionPathExists=!/var/lib/mylinux/.updatedb-done

[Service]
Type=oneshot
Nice=19
IOSchedulingClass=idle
ExecStart=/usr/bin/updatedb
ExecStartPost=/usr/bin/touch /var/lib/mylinux/.updatedb-done
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
systemctl enable mylinux-firstboot-updatedb.service >/dev/null 2>&1 || true
systemctl enable plocate-updatedb.timer >/dev/null 2>&1 && echo "    plocate-updatedb.timer 已启用" || echo "    [WARN] timer 启用失败"
echo "    mylinux-firstboot-updatedb.service 已启用"

echo "--- 钩子 24 完成"
