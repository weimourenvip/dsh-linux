#!/bin/bash
# 钩子：live 用户 / 自动登录 / sudo
set -e
. /root/hooks/env.sh

echo "--- live 用户 $LIVE_USER"
if ! id "$LIVE_USER" >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,adm,cdrom,audio,video,plugdev,netdev,scanner "$LIVE_USER" \
    || useradd -m -s /bin/bash -G sudo "$LIVE_USER"
fi
echo "$LIVE_USER:$LIVE_PASS" | chpasswd
echo "$LIVE_USER ALL=(ALL:ALL) NOPASSWD:ALL" > "/etc/sudoers.d/99-$LIVE_USER"
chmod 440 "/etc/sudoers.d/99-$LIVE_USER"

echo "--- 锁死 root 密码（live 里用 sudo 即可）"
usermod -p '*' root || true

echo "--- live 会话自动登录"
case "$DESKTOP" in
  xfce)
    mkdir -p /etc/lightdm/lightdm.conf.d
    cat > /etc/lightdm/lightdm.conf.d/50-autologin.conf <<EOF
[Seat:*]
autologin-user=$LIVE_USER
autologin-user-timeout=0
autologin-session=xfce
user-session=xfce
EOF
    ;;
  gnome)
    mkdir -p /etc/gdm3
    cat > /etc/gdm3/daemon.conf <<EOF
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=$LIVE_USER
TimedLoginEnable=false
EOF
    ;;
  kde)
    mkdir -p /etc/sddm.conf.d
    cat > /etc/sddm.conf.d/autologin.conf <<EOF
[Autologin]
User=$LIVE_USER
Session=plasma
Relogin=false
EOF
    ;;
  none)
    mkdir -p /etc/systemd/system/getty@tty1.service.d
    cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin $LIVE_USER --noclear %I \$TERM
EOF
    ;;
esac

echo "--- skel 默认文件"
mkdir -p /etc/skel/Desktop
cat > /etc/skel/.bashrc.d-base <<'EOF'
alias ll='ls -alF'
alias ..='cd ..'
EOF

echo "--- 钩子 04 完成"
