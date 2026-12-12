# ============================================================
#  用本机 VMware Workstation 建虚拟机
#  适用: Workstation 16.x  (E:\vmxnj)
#
#  建构建机（Ubuntu 当编译环境）:
#    powershell -ExecutionPolicy Bypass -File vm\make-vm.ps1 -Preset builder -Iso E:\iso\ubuntu-22.04-desktop-amd64.iso -Open
#
#  建被测机（从你出的 ISO 启动，试安装）:
#    powershell -ExecutionPolicy Bypass -File vm\make-vm.ps1 -Preset target -Iso E:\build\out\mylinux-1.0-amd64.iso -Firmware efi -Open
# ============================================================
param(
  [ValidateSet('builder','target')]
  [string]$Preset = 'builder',

  [string]$Name = '',
  [string]$Dir  = 'E:\vms',
  [string]$Iso  = '',

  [int]$MemMB  = 0,
  [int]$Cpus   = 0,
  [int]$DiskGB = 0,

  [ValidateSet('bios','efi')]
  [string]$Firmware = 'bios',

  [string]$ShareHost = '',      # 给构建机挂一个共享目录（只用于拷文件）
  [switch]$Open
)

$ErrorActionPreference = 'Stop'
$VMwareHome = 'E:\vmxnj'
$vmexe = Join-Path $VMwareHome 'vmware.exe'
$vdisk = Join-Path $VMwareHome 'vmware-vdiskmanager.exe'
foreach ($e in @($vmexe, $vdisk)) { if (-not (Test-Path $e)) { throw "找不到 $e （VMware 装在哪？改 \$VMwareHome）" } }

switch ($Preset) {
  'builder' {
    if (-not $Name)    { $Name   = 'linux-base-builder' }
    if ($MemMB -eq 0)  { $MemMB  = 8192 }
    if ($Cpus -eq 0)   { $Cpus   = 4 }
    if ($DiskGB -eq 0) { $DiskGB = 60 }
    $guestOs = 'ubuntu-64'
    if (-not $ShareHost) { $ShareHost = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path }
    $note = '构建机：编内核 + debootstrap + 出 ISO'
  }
  'target' {
    if (-not $Name)    { $Name   = 'linux-base-target' }
    if ($MemMB -eq 0)  { $MemMB  = 4096 }
    if ($Cpus -eq 0)   { $Cpus   = 2 }
    if ($DiskGB -eq 0) { $DiskGB = 30 }
    $guestOs = 'other-64'
    $note = '被测机：从 ISO 启动，跑安装器'
  }
}

$diskArg = "$DiskGB" + "GB"

if ($Iso -and -not (Test-Path $Iso)) { throw "ISO 不存在: $Iso" }
if (-not $Iso) { Write-Warning "没给 -Iso，虚拟机将没有安装介质（之后可在 VMware 里插）" }

$vmDir = Join-Path $Dir $Name
New-Item -ItemType Directory -Force -Path $vmDir | Out-Null
$vmdk = Join-Path $vmDir 'disk.vmdk'
$vmx  = Join-Path $vmDir "$Name.vmx"

if (Test-Path $vmx) {
  Write-Host "[i] 已存在 $vmx ，不覆盖。" -ForegroundColor Yellow
} else {
  $isoForVmx   = if ($Iso) { $Iso } else { '' }
  $shareForVmx = if ($ShareHost) { $ShareHost } else { '' }

  $lines = @(
    '.encoding = "windows-1252"',
    'config.version = "8"',
    'virtualHW.version = "16"',
    "displayName = `"$Name`"",
    "guestOS = `"$guestOs`"",
    "memsize = `"$MemMB`"",
    "numvcpus = `"$Cpus`"",
    'cpuid.coresPerSocket = "2"',
    "firmware = `"$Firmware`"",
    'uefi.secureBoot.enabled = "FALSE"',
    '',
    '# ---- 磁盘 ----',
    'scsi0.present = "TRUE"',
    'scsi0.virtualDev = "lsilogic"',
    'scsi0:0.present = "TRUE"',
    'scsi0:0.fileName = "disk.vmdk"',
    'scsi0:0.deviceType = "disk"',
    '',
    '# ---- 光驱 ----',
    'sata0.present = "TRUE"',
    'sata0:0.present = "TRUE"',
    'sata0:0.deviceType = "cdrom-image"',
    "sata0:0.fileName = `"$isoForVmx`"",
    'sata0:0.startConnected = "TRUE"',
    '',
    '# ---- 网络（NAT 最省事）----',
    'ethernet0.present = "TRUE"',
    'ethernet0.connectionType = "nat"',
    'ethernet0.virtualDev = "e1000"',
    'ethernet0.addressType = "generated"',
    'ethernet0.startConnected = "TRUE"',
    '',
    '# ---- 其它 ----',
    'usb.present = "TRUE"',
    'ehci.present = "TRUE"',
    'usb_xhci.present = "TRUE"',
    'floppy0.present = "FALSE"',
    'sound.present = "FALSE"',
    'mks.enable3d = "FALSE"',
    'tools.syncTime = "FALSE"',
    'tools.upgrade.policy = "manual"',
    'powerType.powerOff = "soft"',
    'powerType.suspend = "soft"',
    'powerType.reset = "soft"'
  )

  if ($shareForVmx) {
    $lines += @(
      '',
      '# ---- 共享目录（只用于把项目拷进 guest，别在里面编译）----',
      'isolation.tools.hgfs.disable = "FALSE"',
      'sharedFolder.maxNum = "1"',
      'sharedFolder0.present = "TRUE"',
      'sharedFolder0.enabled = "TRUE"',
      'sharedFolder0.readAccess = "TRUE"',
      'sharedFolder0.writeAccess = "TRUE"',
      "sharedFolder0.hostPath = `"$shareForVmx`"",
      'sharedFolder0.guestName = "proj"',
      'sharedFolder0.expiration = "never"'
    )
  }

  Set-Content -Path $vmx -Value $lines -Encoding ASCII
  Write-Host "[+] 写好 $vmx" -ForegroundColor Green
}

if (-not (Test-Path $vmdk)) {
  Write-Host "[i] 创建 $diskArg 增量磁盘 ..." -ForegroundColor Cyan
  & $vdisk -c -s $diskArg -a lsilogic -t 0 $vmdk | Out-Host
} else {
  Write-Host "[i] 磁盘已存在: $vmdk"
}

Write-Host ""
Write-Host "==================== 虚拟机就绪 ====================" -ForegroundColor Green
Write-Host "  名称   : $Name  ($note)"
Write-Host "  规格   : $Cpus vCPU / $MemMB MB 内存 / $diskArg 磁盘"
Write-Host "  固件   : $Firmware"
Write-Host "  ISO    : $(if ($Iso) { $Iso } else { '（未挂）' })"
Write-Host "  目录   : $vmDir"
if ($ShareHost) { Write-Host "  共享   : $ShareHost  ->  /mnt/hgfs/proj" }
Write-Host "==================================================="
Write-Host ""
if ($Preset -eq 'builder') {
  Write-Host "构建机装好 Ubuntu 后，在 guest 里跑：" -ForegroundColor Yellow
  Write-Host "  bash /mnt/hgfs/proj/vm/guest-setup.sh"
  Write-Host ""
}
Write-Host "如果 VMware 报 '此平台不支持虚拟化的 Intel VT-x/EPT'：" -ForegroundColor Yellow
Write-Host "  说明开了 Hyper-V / WSL2。管理员执行："
Write-Host "    bcdedit /set hypervisorlaunchtype off"
Write-Host "  然后重启。（WS16.0 不能和 Hyper-V 共存）"
Write-Host ""

if ($Open) { Start-Process -FilePath $vmexe -ArgumentList @($vmx) }
