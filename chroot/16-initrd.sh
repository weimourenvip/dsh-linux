#!/bin/bash
# 钩子：生成装盘用的普通 initrd（不是 live 那个找 squashfs 的）
set -e
. /root/hooks/env.sh
export DEBIAN_FRONTEND=noninteractive
KVER=$(ls /lib/modules | head -n1)
echo "--- 内核版本: $KVER"

echo "--- 装 initramfs-tools"
dpkg-query -W -f='${Status}' initramfs-tools 2>/dev/null | grep -q "install ok installed" \
  || apt-get install -y --no-install-recommends initramfs-tools initramfs-tools-core >/dev/null 2>&1 || true
command -v mkinitramfs >/dev/null || { echo "    缺少 mkinitramfs，跳过"; exit 0; }

echo "--- 配置 initramfs"
mkdir -p /etc/initramfs-tools
cat > /etc/initramfs-tools/initramfs.conf <<'CONF'
# list = 只用下面列出的模块（most 会塞进 4190 个 → 542MB；dep 在 overlay 根上会报错）
MODULES=list
BUSYBOX=auto
COMPRESS=gzip
DEVICE=
NFS=
RESUME=none
CONF

# 装盘启动必须能挂根分区、认出常见存储与虚拟化磁盘
cat > /etc/initramfs-tools/modules <<'MODS'
sd_mod
sr_mod
sg
md-mod
dm-mod
dm-crypt
dm-raid
nvme
nvme-core
vmd
ata_generic
acard-ahci
sata_nv
sata_sil
sata_sil24
sata_via
sata_sis
sata_svw
sata_uli
sata_vsc
sata_promise
sata_mv
sata_qstor
sata_sx4
pata_atiixp
pata_amd
pata_via
pata_sis
pata_jmicron
pata_marvell
pata_sch
pata_serverworks
pata_netcell
pata_rdc
pata_ali
pata_artop
mptspi
mptsas
mpt3sas
megaraid
megaraid_mbox
megaraid_sas
aacraid
hpsa
smartpqi
isci
pm80xx
mvsas
arcmsr
hptiop
sym53c8xx
BusLogic
aic7xxx
aic79xx
3w-9xxx
3w-sas
3w-xxxx
ips
ipr
mvumi
mtip32xx
snic
stex
virtio_scsi
vmw_pvscsi
hv_storvsc
xen-blkfront
usb-storage
usb-common
uas
xhci-pci
xhci-hcd
ehci-pci
ohci-pci
usbhid
hid-generic
xfs
btrfs
f2fs
ntfs3
exfat
nls_cp437
nls_utf8
nls_iso8859-1
e1000
e1000e
r8169
MODS

echo "--- 生成 initrd"
mkinitramfs -o "/boot/initrd.img-$KVER" "$KVER" 2>&1 | tail -n 3
ls -lh "/boot/vmlinuz-$KVER" "/boot/initrd.img-$KVER" 2>/dev/null | awk '{print "    "$9"  "$5}'

echo "--- 钩子 16 完成"