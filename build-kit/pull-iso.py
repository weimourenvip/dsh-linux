#!/usr/bin/env python3
"""Pull the freshly built ISO from the build machine into this folder."""
import hashlib, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
HOST = os.environ.get("MYLINUX_HOST", "192.168.0.100")
USER = os.environ.get("MYLINUX_USER", "demo")
PASS = os.environ.get("MYLINUX_PASS", "demo")
REMOTE = "/var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso"
LOCAL = os.path.join(HERE, "dsh-linux-1.0-amd64-grub.iso")

try:
    import paramiko
except ImportError:
    print("ERROR: pip install paramiko"); sys.exit(2)

cli = paramiko.SSHClient()
cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
cli.connect(HOST, 22, username=USER, password=PASS, timeout=20,
            look_for_keys=False, allow_agent=False)
sf = cli.open_sftp()
st = sf.stat(REMOTE)
print("remote: %d bytes" % st.st_size)
sf.get(REMOTE, LOCAL + ".part")
sf.close()

h = hashlib.sha256()
with open(LOCAL + ".part", "rb") as fh:
    for chunk in iter(lambda: fh.read(1 << 22), b""):
        h.update(chunk)
sha = h.hexdigest()
os.replace(LOCAL + ".part", LOCAL)
print("local : %s (%d bytes)" % (LOCAL, os.path.getsize(LOCAL)))
print("sha256: " + sha)
cli.close()
