# VMware Workstation 路线

本机：Workstation **16.0.0**，装在 `E:\vmxnj\`（`vmware.exe` / `vmrun.exe` / `vmware-vdiskmanager.exe` 齐全）。

> ⚠️ WS 16.0 **不能**和 Hyper-V / WSL2 共存。要用 VM 就别 `wsl --install`；
> 已经开了就管理员执行 `bcdedit /set hypervisorlaunchtype off` 再重启。

## 两台机

| | 构建机 builder | 被测机 target |
|---|---|---|
| 作用 | 编内核、debootstrap、出 ISO | 从 ISO 启动，跑安装器 |
| 系统 | Ubuntu 22.04 LTS（WS16 支持最稳）；24.04 也能用 `ubuntu-64` | 你自己的 ISO |
| 规格 | 4 vCPU / 8G / 60G | 2 vCPU / 4G / 30G |
| 网络 | NAT | NAT |
| 固件 | BIOS | BIOS 或 UEFI（UEFI 才能验证 ESP + grub-efi） |

## 步骤 1：建构建机

```powershell
powershell -ExecutionPolicy Bypass -File vm\make-vm.ps1 ^
  -Preset builder -Iso E:\iso\ubuntu-22.04.4-desktop-amd64.iso -Open
```

脚本做的事：`E:\vms\linux-base-builder\` 下写 `linux-base-builder.vmx`（4C/8G/SCSI 60G/NAT/共享目录），
用 `vmware-vdiskmanager` 建增量磁盘，可选自动打开 VMware。

装完 Ubuntu 进桌面后：

```bash
sudo apt-get install -y open-vm-tools open-vm-tools-desktop   # 让 /mnt/hgfs 生效
bash /mnt/hgfs/proj/vm/guest-setup.sh
```

它把项目从共享目录 **拷到 `~/linux-base`**（vmhgfs 和 `/mnt/e` 一样不能直接 debootstrap），
装齐依赖，跑 `build.sh check`。

## 步骤 2：构建机里出 ISO

```bash
cd ~/linux-base
sudo -E bash build.sh all
ls -lh ~/build/linux-base/out/
cp ~/build/linux-base/out/*.iso /mnt/hgfs/proj/     # 弄回 Windows
```

## 步骤 3：建被测机

```powershell
# BIOS 路线
powershell -ExecutionPolicy Bypass -File vm\make-vm.ps1 ^
  -Preset target -Iso E:\e\wwwroot\linux底座系统\mylinux-1.0-amd64.iso -Open

# UEFI 路线（验证 ESP + grub-efi-amd64）
powershell -ExecutionPolicy Bypass -File vm\make-vm.ps1 ^
  -Preset target -Iso E:\e\wwwroot\linux底座系统\mylinux-1.0-amd64.iso -Firmware efi -Name linux-base-target-efi -Open
```

虚拟机里跑安装器：

```bash
sudo bash /run/live/medium/installer/install.sh
```

装完在虚拟机设置里把 CD/DVD 断开（或取消"启动时连接"），重启应从硬盘进系统。

## 验证顺序（从便宜到贵）

1. **BIOS + 4G + 空 30G** → 能进 live 桌面 = 内核 + squashfs + overlay 通了
2. 同一台跑安装器 → 重启进系统 = 分区 + rsync + grub-install 通了
3. **UEFI** 再测一次同一 ISO → ESP 那条路通了
4. **1G 内存** 再测一次 → 验证 overlay 上限（`MemTotal/2`）不会把系统撑死
5. 最后才上真机 U 盘（`test/write-usb.sh`）

## 参数速查

```
-Preset builder|target   预设规格与 guestOS
-Name  名字              默认 linux-base-builder / linux-base-target
-Dir   存放目录          默认 E:\vms
-Iso   安装介质路径
-MemMB / -Cpus / -DiskGB 覆盖预设
-Firmware bios|efi       默认 bios
-ShareHost               构建机共享目录，默认项目根
-Open                    建完直接用 VMware 打开
```
