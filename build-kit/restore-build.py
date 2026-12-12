#!/usr/bin/env python3
"""
DSH Linux build-kit: restore the build environment on a freshly reinstalled base
and produce a new ISO.

Usage (Windows, Git Bash or cmd):
  python restore-build.py                 # incremental (3-4 min, uses the bundled ISO)
  python restore-build.py --full          # full build (4-6 h, needs kernel sources)
  python restore-build.py --check         # only verify connectivity and deps

Env overrides: MYLINUX_HOST (default 192.168.0.100), MYLINUX_USER, MYLINUX_PASS
"""
import argparse, hashlib, os, posixpath, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
SRC_TGZ = None
ISO = None
for f in os.listdir(HERE):
    if f.endswith(".tar.gz") and SRC_TGZ is None:
        SRC_TGZ = os.path.join(HERE, f)
    if f.endswith(".iso") and ISO is None:
        ISO = os.path.join(HERE, f)

HOST = os.environ.get("MYLINUX_HOST", "192.168.0.100")
USER = os.environ.get("MYLINUX_USER", "demo")
PASS = os.environ.get("MYLINUX_PASS", "demo")


def log(msg):
    print(msg, flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--full", action="store_true", help="full build instead of incremental")
    ap.add_argument("--check", action="store_true", help="verify only, change nothing")
    ap.add_argument("--host", default=HOST)
    ap.add_argument("--user", default=USER)
    ap.add_argument("--passwd", dest="pw", default=PASS)
    a = ap.parse_args()

    log("== DSH Linux build-kit ==")
    log("  source : %s" % (os.path.basename(SRC_TGZ) if SRC_TGZ else "MISSING"))
    log("  ISO    : %s" % (os.path.basename(ISO) if ISO else "MISSING"))
    log("  target : %s@%s" % (a.user, a.host))

    if not SRC_TGZ:
        log("ERROR: no *.tar.gz source snapshot next to this script")
        return 2
    if not a.full and not ISO:
        log("ERROR: incremental mode needs the *.iso in the same folder")
        log("       (or run with --full)")
        return 2

    try:
        import paramiko
    except ImportError:
        log("ERROR: paramiko missing. Install with: pip install paramiko")
        return 2

    cli = paramiko.SSHClient()
    cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    try:
        cli.connect(a.host, 22, username=a.user, password=a.pw, timeout=20,
                    look_for_keys=False, allow_agent=False)
    except Exception as e:
        log("ERROR: cannot connect: %s" % e)
        log("       is the machine installed and on the network? try: ping %s" % a.host)
        return 3

    def run(cmd, timeout=600):
        _in, out, err = cli.exec_command(cmd, timeout=timeout)
        o = out.read().decode("utf-8", "replace")
        e = err.read().decode("utf-8", "replace")
        rc = out.channel.recv_exit_status()
        return rc, o, e

    rc, o, e = run("hostname; . /etc/os-release 2>/dev/null && echo $PRETTY_NAME; id -u")
    log("  remote : " + o.strip().replace(chr(10), " / "))
    if rc != 0:
        log("ERROR: remote probe failed: " + e.strip())
        return 3

    rc, o, e = run("lsblk -dno NAME,SIZE,TRAN | tr '\n' ' '")
    log("  disks  : " + o.strip())

    if a.check:
        log("")
        log("check mode: connectivity OK, nothing changed")
        cli.close()
        return 0

    sf = cli.open_sftp()

    log("")
    log("[1/5] upload source (%0.0f KB)" % (os.path.getsize(SRC_TGZ) / 1024))
    sf.put(SRC_TGZ, "/tmp/mylinux-src.tgz")

    if not a.full:
        log("[2/5] upload ISO (%0.2f GiB, this takes a few minutes)" % (os.path.getsize(ISO) / 1073741824))
        t0 = time.time()
        sf.put(ISO, "/tmp/mylinux-src.iso")
        log("      done in %0.0fs" % (time.time() - t0))
    sf.close()

    log("[3/5] install build dependencies")
    deps = "debootstrap squashfs-tools xorriso mtools dosfstools gdisk parted rsync cpio xz-utils zstd bc"
    run("sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1; "
        "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends %s "
        ">/tmp/deps.log 2>&1; echo rc=$?" % deps, timeout=900)
    rc, o, e = run("for c in xorriso mksquashfs unsquashfs grub-mkrescue; do "
                   "command -v $c >/dev/null || echo MISSING:$c; done")
    miss = o.strip()
    log("      " + ("all present" if not miss else miss.replace(chr(10), " ")))

    log("[4/5] unpack source to /home/demo/linux-base")
    rc, o, e = run("cd /home/demo && rm -rf linux-base oldx && "
                   "tar xzf /tmp/mylinux-src.tgz && "
                   "mv \"$(ls -d */ | head -n1)\" linux-base 2>/dev/null || true; "
                   "ls /home/demo/linux-base/build.sh && echo OK")
    if "OK" not in o:
        log("ERROR: unpack failed: " + (o + e).strip()[-300:])
        return 4
    log("      OK")

    rc, o, e = run("sudo mkdir -p /var/lib/mylinux/build/out && sudo chown -R $USER:$USER /var/lib/mylinux/build && echo OK")
    if not a.full:
        rc, o, e = run("mv /tmp/mylinux-src.iso /var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso && "
                       "stat -c %s /var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso")
        log("      source ISO in place: %s bytes" % o.strip())

    log("[5/5] build")
    if a.full:
        cmd = ("cd /home/demo/linux-base && sudo -E bash -c "
               "'export WORKDIR=/var/lib/mylinux/build ISO_BOOTLOADER=grub; bash build.sh all'")
        unit = "mylinux-fullbuild"
    else:
        cmd = ("cd /home/demo/linux-base && sudo systemd-run --unit=mylinux-rebuild --collect "
               "--property=WorkingDirectory=/home/demo/linux-base "
               "--property=StandardOutput=append:/var/lib/mylinux/rebuild.log "
               "--property=StandardError=append:/var/lib/mylinux/rebuild.log "
               "--setenv=WORKDIR=/var/lib/mylinux/build "
               "/bin/bash /home/demo/linux-base/scripts/rebuild-from-iso.sh")
        unit = "mylinux-rebuild"
    run("sudo systemctl reset-failed %s 2>/dev/null; sudo rm -f /var/lib/mylinux/rebuild.log; true" % unit)
    run(cmd, timeout=120)

    log("      started as unit %s; polling" % unit)
    t0 = time.time()
    last = ""
    while True:
        time.sleep(20)
        rc, o, e = run("systemctl is-active %s 2>/dev/null; " % unit +
                       "sudo grep -aoE '==>[^-]*' /var/lib/mylinux/rebuild.log 2>/dev/null | tail -1")
        lines = [x for x in o.strip().split(chr(10)) if x]
        state = lines[0] if lines else "?"
        stage = lines[1] if len(lines) > 1 else ""
        cur = "%s %s" % (state, stage.strip())
        if cur != last:
            log("      [%4.0fs] %s" % (time.time() - t0, cur))
            last = cur
        if state not in ("active", "activating"):
            break
        if time.time() - t0 > 6 * 3600:
            log("      TIMEOUT after 6h")
            break

    rc, o, e = run('sudo grep -aE "sha256:|size:|label:|FAIL|MATCH" /var/lib/mylinux/rebuild.log 2>/dev/null | tail -n 6')
    log("")
    log("== result ==")
    for line in o.strip().split(chr(10)):
        if line.strip():
            log("  " + line.strip())

    rc, o, e = run("sudo sha256sum /var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso 2>/dev/null; "
                   "sudo stat -c %s /var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso 2>/dev/null")
    log("")
    log("  ISO sha256/size: " + o.strip().replace(chr(10), "  "))
    log("  pull it with:  python pull-iso.py")
    cli.close()
    return 0


if __name__ == "__main__":
    sys.exit(main() or 0)
