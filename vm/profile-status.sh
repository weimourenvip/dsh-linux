# 登录时显示当前网络与 AI 入口（实时取 IP，不用写死）
_ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | grep -v '^127\.' | head -n1)
if [ -n "$_ip" ]; then
  printf '\n  DSH Linux\n'
  printf '  AI control plane : http://%s:8080/\n' "$_ip"
  printf '  current IP       : %s\n' "$_ip"
  printf '  network setup    : sudo net-setup   |  status: net-status\n\n'
else
  printf '\n  DSH Linux\n'
  printf '  No network yet. Run: sudo net-setup\n\n'
fi
unset _ip
