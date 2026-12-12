#!/bin/bash
# 全量构建链（在 .100 上由 systemd-run 调用）
set -uo pipefail
cd /home/demo/linux-base || exit 1
export WORKDIR=/var/lib/mylinux/build
export ISO_BOOTLOADER=grub
for s in bootstrap kernel customize squashfs initramfs iso; do
  echo "==> stage $s"
  bash build.sh "$s" || { echo "!! stage $s FAILED"; exit 1; }
done
echo "==> all stages done"
