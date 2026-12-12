# 通宵测试报告（2026-11-29 22:45 → 2026-11-30 04:00）

## 一、最终交付

```
out/mylinux-1.0-amd64-grub.iso
2.60 GiB   sha256: 49a9e346b374d3cb9e407e147ff011e5a5d17206a8b6a1fcd2b2d1d60346d06c
```

## 二、本轮修掉的真 bug（3 个，全部有实测证据）

### 1. UEFI 引导缺失（你笔记本 PXE 卡住的根因）
- 现象：装完重启 → PXE 网络启动画面
- 根因：安装器按 live 的启动模式决定装哪种引导，live 是 BIOS 启动时 ESP 是空的
- 修复：boot-mode 三选一 + 一律用 `--removable` 写 `EFI/BOOT/BOOTX64.EFI`
- 实测：装出的盘 64 位 UEFI 启动成功

### 2. 32 位 UEFI 装盘后无法启动（新发现）
- 现象：ESP 里只有 BOOTX64.EFI，OVMF32 启动装出的盘 → 固件输出后无 GRUB
- 根因：`--removable` 只写 BOOTX64；32 位 UEFI 找 BOOTIA32.EFI
- 修复：镜像加 `grub-efi-ia32-bin`，安装器额外跑 `--target=i386-efi --removable`
- 实测：ESP 三个文件，32/64 位 UEFI 均启动成功

### 3. initrd 缺 8 个存储驱动（模块名下划线）
- 现象：usb-storage / xhci-pci / dm-crypt / nvme-core 等不在 initrd
- 根因：`/etc/initramfs-tools/modules` 写成下划线，真名是连字符，静默失效
- 修复：全改连字符 + 清单扩到 87 个模块
- 实测：lsinitramfs 117 个 .ko，六种控制器启动全通过

## 三、安全加固

- 安装器拒绝擦除带 `MYLINUX` GPT 标记的盘（实测输出 `already contains a MyLinux base. Refusing.`）
- shellcheck 发现 2 处 `rm -rf "$VAR"` 缺空值保护（SC2115），已加守卫
- `boot-repair` 的 `[ -e "$M/boot/vmlinuz-"* ]` 通配符判断失效（SC2144），已改 find
- GUI 加看门狗：X 起不来 25 秒后退回文本菜单，不再黑屏

## 四、验证矩阵（QEMU 实测）

| 项目 | BIOS | UEFI64 | UEFI32 |
|---|---|---|---|
| ISO 引导 | ✅ | ✅ | ✅ |
| 装出的盘（both 模式） | ✅(IDE) | ✅ | ✅ |
| 装出的盘（bios 模式） | ✅ | ❌(预期) | — |
| 装出的盘（uefi 模式） | — | ✅ | ✅ |

存储控制器（装出的盘）：IDE ✅ / virtio-blk ✅ / NVMe ✅ / virtio-scsi ✅ / USB(xhci) ✅ / SATA-AHCI ✅

CPU/内存：Nehalem 1.5G ✅ / Skylake 4G ✅ / qemu64(合成老 U) 无结论（TCG 太慢）

dsh Web（chroot 内真跑）：无 token 401 ✅ / 带 token 200 + 41184 字节页面 ✅

## 四·补 最终产物三固件验证（对交付的这一个 ISO 本体）

| 固件 | 结果 |
|---|---|
| SeaBIOS (BIOS) | ✅ GRUB → mylinux login |
| OVMF (UEFI 64 位) | ✅ GRUB → mylinux login |
| OVMF32 (UEFI 32 位) | ✅ GRUB → mylinux login |

## 五、未验证（需真机）

- WiFi 驱动（iwlwifi）、GPU 直通、风扇控制
- Secure Boot 开启时的引导（需 shim 签名链表）
- GUI 向导在真机上的鼠标/渲染（QEMU 抓屏无法确认，倾向 X 未起）
- Windows 装进 qcow2 客户机（嵌套虚拟化不可用）
