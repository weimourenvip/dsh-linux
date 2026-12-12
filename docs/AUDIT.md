# 代码审计（Code Audit）

> 方法：① ShellCheck 0.9.0 静态分析（第三方，独立于作者判断）② 逐条对照官方文档
> ③ QEMU/loop 设备实测。每条结论标注来源类型：实测 / 文档 / 推断。
> 审计时间：2026-11-29 夜

---

## 1. ShellCheck 结果

扫描范围：65 个脚本（installer / live/init / vm / chroot / scripts / test）

```
error   : 1 个真问题（已修）
warning : 26 个（14 个 unused var 属误报或无害，其余见下）
```

### 已修复

| 文件:行 | 规则 | 问题 | 修法 |
|---|---|---|---|
| `scripts/30-squashfs.sh:15` | SC2115 | `rm -rf "$ROOTFS"/proc/*`，若 ROOTFS 为空会删宿主 /proc | 加 `[ -n "$ROOTFS" ] && [ -d "$ROOTFS" ] || exit 1` 守卫 |
| `scripts/90-clean.sh:22` | SC2115 | `rm -rf "$ROOTFS" ...`，若为空会删 / | 加 `ROOTFS != /` 守卫 |
| `vm/boot-repair:54` | SC2144 | `[ -e "$M/boot/vmlinuz-"* ]` 通配符在 `[ ]` 里无效，判断永远为假 | 改用 `find` 取第一个匹配 |

### 已知误报

| 规则 | 位置 | 说明 |
|---|---|---|
| SC2154 | `vm/pkg:5` | `${Package}`/`${Version}` 是 **dpkg-query 的格式串**，故意单引号防展开 |
| SC1071 | `vm/setup-wizard` | 这是 Python 文件，被当作 shell 扫了 |
| SC2034 | 14 处 | 未使用变量，多数是预留或跨文件引用 |

---

## 2. 逐条对照文档的关键断言

| 断言 | 来源 | 结论 |
|---|---|---|
| UEFI 保底引导必须写 `EFI/BOOT/BOOTX64.EFI` | GRUB 手册：「For removable installs you have to use `--removable` and specify both `--boot-directory` and `--efi-directory`」 | ✅ 采用 `--removable` |
| GPT 上 BIOS 引导需要 bios_grub 分区 | Arch Wiki GRUB：「Create a partition with partition type `ef02` ... must be created before GRUB installation」 | ✅ 安装器建 `MYLINUX-BIOS` 2MB `ef02` |
| `mkdir /etc/initramfs-tools/modules` 里的模块名必须与 modprobe 一致 | 实测：下划线名（`usb_storage`）静默失效；连字符名（`usb-storage`）生效 | ✅ 已全部改连字符 |
| initrd 内容必须用 `lsinitramfs` 查看，`cpio -t` 只读第一段 | 实测：initrd 为多段拼接 cpio，`cpio -t` 只列出 5 条 | ✅ 验证流程已改 |

---

## 3. QEMU 实测矩阵（进行中）

| 项 | 方法 | 结果 |
|---|---|---|
| ISO 引导（BIOS/SeaBIOS） | `qemu -cdrom` | ✅ 到 `mylinux login:` |
| ISO 引导（UEFI/OVMF） | `qemu -drive if=pflash` | ✅ 到 `mylinux login:` |
| 安装 boot-mode=both | loop 设备全量安装 | ✅ 分区/格式化/rsync/initrd/grub 全过 |
| 装出的盘 ESP 内容 | 挂载 p1 检查 | ✅ 有 `/EFI/BOOT/BOOTX64.EFI` |
| 装出的盘 UEFI 启动 | OVMF + virtio-blk | ✅ 到 `mylinux login:` |
| 装出的盘 BIOS 启动 | SeaBIOS + virtio-blk | ❌ 0 字节（SeaBIOS 不认 virtio，非本系统问题） |
| 装出的盘 BIOS 启动 | SeaBIOS + IDE | ✅ 到 `mylinux login:` |

---

## 4. 待审项（尚未完成）

- [ ] `vm-install` 的 USB 直通参数（`hostbus/hostaddr` 写死）需改成动态探测
- [ ] `base-upgrade` 的 rsync 排除表需要逐条对照实测
- [ ] `setup-wizard`（Python）需要用 pylint/flake8 再过一遍
- [ ] `dsh-notoken.mjs` 需实际启动 dsh 验证补丁生效（不是只看语法）
- [ ] 安装器在 NVMe / virtio-scsi 目标盘上的 `/dev/nvme0n1p1` 设备名拼接需实测
