# MyLinux 底座系统 —— 当前状态

> 本文档只写**现在是什么样**。历史看 [CHANGELOG.md](CHANGELOG.md)，规则看 [../AGENTS.md](../AGENTS.md)。
>
> 最后更新：**2026-12-12 19:55**

---

> 仓库：**https://github.com/weimourenvip/mylinux-base**（public，MIT，CI 绿）

## 1. 这是什么

一个**无头 Linux 底座系统**：自编内核 + 二改 Debian rootfs + 自写 live init + 内置 AI 控制面（DSH Web）。
其它操作系统以**隐身 KVM 客户机**的方式跑在它上面，通过浏览器看桌面。

### 1.1 当前形态

| 层 | 内容 |
|---|---|
| 内核 | 自编 **7.3.6**（Debian 官方 config 为基底）→ **4190 个模块**，`INSTALL_MOD_STRIP=1` 去掉 DWARF |
| 根文件系统 | Debian 12 bookworm，无桌面，约 **4.1 GB** 未压缩 |
| live 启动 | 自写 `live/init`：**三轮严格介质搜索** → squashfs → overlay(tmpfs) → switch_root |
| 引导 | GRUB（BIOS + UEFI 双路），卷标 `MYLINUX` |
| AI 控制面 | dsh **0.2.2-rc.5** + Node **24.22.3**，**直绑 LAN:8080**（无 nginx） |
| 人格 | 单一身份「柚子」，三层注入（preset → `$DSH_HOME/AGENTS.md` → 目录级） |
| 客户机 | QEMU/KVM + OVMF，VNC 默认**无密码**，noVNC 浏览器直看 |
| 安装器 | 自带 TUI：GPT 分区 → rsync → grub-install，支持 `--answers` 全自动 |

### 1.2 产物

| 项 | 值 |
|---|---|
| 文件 | `out/mylinux-1.0-amd64-grub.iso` |
| 大小 | **1,208,207,360 字节（1.13 GiB）** |
| 卷标 | `MYLINUX` |
| sha256 | `0fab1a94291ebd00cd5dcb4430e6b78c6ae33a6ec5ae75843ab5a67736cdfffa` |

**唯一交付格式 = 这一个 ISO。** 不给多文件，不让用户手动拼装。

### 1.3 磁盘布局

```
sda1  512M  MYLINUX-EFI    vfat   /boot/efi
sda2    2M  MYLINUX-BIOS          (BIOS boot)
sda3    4G  MYLINUX-SWAP    swap
sda4   30G  MYLINUX-BASE    ext4   /
sda5  剩余  MYLINUX-DATA    ext4   /var/lib/mylinux   ← 客户机镜像 / 构建区 / 网络配置
```

---

## 2. 硬约束（每条都踩过）

### 2.1 控制台只能 ASCII

VGA 文本模式字库没有中文字形，中文一律显示成方块。
中文只允许出现在：`docs/`、代码注释、Web 界面、人设文件。

### 2.2 改完脚本立刻 `bash -n`

真实故障里至少 3 个是引号/展开问题：JS `replace()` 的 `$&`、远端 heredoc 里的 `$var` 被提前展开、`$VAR_` 被当成变量名。

### 2.3 **任何服务都不许往 `/dev/console` 写东西**（今天新增）

`mylinux-menu` 常驻 tty1。后面启动的服务如果往控制台写，就会和菜单**互相覆盖**，看起来像"乱码"。

已修的两次：
- `mylinux-firstboot-trim.service`：`StandardOutput=journal+console` → `journal`
- `dsh-web-run`：无条件 `> /dev/console` → 先 `pgrep -f mylinux-menu`，有菜单就只进 journal

**新加服务默认用 `StandardOutput=journal`。**

### 2.4 长命令不许写成阻塞循环

模型侧规则（见人设「长命令纪律」）：单次前台命令 **≤10 秒**，更长的用 `run_in_background: true`。
反面教材：`for i in $(seq 1 20); do ...; sleep 25; done` —— 500 秒零输出，界面看着就是卡死。

### 2.5 内核配置：依赖是 `=m` 的子项无法 `=y`

`olddefconfig` 会静默降级，initramfs 因此缺模块。

### 2.6 FAT 挂载必须显式 `iocharset=utf8`

`mount -t vfat` 默认 `iocharset=ascii`，而 `nls_ascii` 是模块，initramfs 里没有 → 挂载失败。
正确写法：`-o ro,iocharset=utf8,codepage=437`。

### 2.7 initramfs 里判 `/sbin/init` 要接受软链

`[ -L ]` 或 `[ -x ]` 都要判，否则误报「no /sbin/init」。

### 2.8 PID 1 绝不能退出

`rescue()` 必须是 `while :; do sh -i </dev/console; sleep 5; done`，否则内核 panic。

### 2.9 squashfs：内核侧要 xattr，构建侧可 `-no-xattrs`

`CONFIG_SQUASHFS_XATTR=y` 必须开，否则 file capability 降级。

### 2.10 **mksquashfs 必须带 `-b 1M`**（今天新增）

漏了这个参数，squashfs 会大 **70 MB**（1.15G → 1.22G）。
完整参数：`-comp zstd -Xcompression-level 3 -b 1M -noappend -no-progress -processors 4 -no-xattrs -e proc -e sys -e dev -e run -e tmp`。

### 2.11 **重装会清空 sda5**（今天反复踩）

安装器会重建 `MYLINUX-DATA`，里面所有东西全丢：
构建树、源 ISO、客户机镜像、`/home/demo/linux-base`。

**对策**：用 [BUILD-KIT.md](BUILD-KIT.md) 里那套本地备份，重装后 3-4 分钟恢复。

### 2.12 live 模式不持久（已缓解）

live 的 `/` 是 overlay(tmpfs)，重启全丢。网络配置已通过 `mylinux-net-persist` 存到 `/var/lib/mylinux/network/` 并开机自动恢复；
其它改动仍然不持久。

---

## 3. 构建

### 3.1 构建机 = 目标机（原生跑，不套 VM）

| 项 | 值 |
|---|---|
| 构建机 | `192.168.0.100`（Lenovo 80TA，i5-6267U，3.6G RAM，5400rpm HDD） |
| 账号 | `demo/demo`，免密 sudo |
| 项目目录 | `/home/demo/linux-base` |
| 工作区 | `/var/lib/mylinux/build`（410 G 可用） |

### 3.2 两种构建

| | 增量重建 | 全量构建 |
|---|---|---|
| 改什么 | 脚本 / 人设 / 插件 / 钩子 | 内核 / 软件包 / 基础系统 |
| 命令 | `bash scripts/rebuild-from-iso.sh` | `bash build.sh all` |
| 耗时 | **3–4 分钟** | **4–6 小时**（内核 3–5h） |
| 输入 | 一个现有 ISO | 无（要联网装 bootstrap + 下内核源码） |

### 3.3 依赖

```bash
sudo apt update     # 不 update 会报 no installation candidate
sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin \
  grub-efi-amd64-bin grub-efi-ia32-bin mtools dosfstools gdisk parted \
  rsync cpio xz-utils zstd bc flex bison libssl-dev libelf-dev build-essential git
```

### 3.4 钩子链（`chroot/`，24 个）

```
02-packages -> 03-branding -> 04-users -> 05-services -> 06-ai-dsh -> 07-net
-> 08-dshproxy -> 09-aitools -> 10-capability -> 11-ascii-lint -> 12-menu
-> 13-vm -> 14-tools -> 16-initrd -> 17-gui -> 18-dsh-patch -> 19-rollback
-> 21-trim -> 22-freesearch -> 23-compaction -> 24-scan -> 25-vnc
-> 26-netpersist -> 99-cleanup
```

### 3.5 只跑部分钩子

```bash
sudo systemd-run --unit=rb --collect \
  --setenv=WORKDIR=/var/lib/mylinux/build "--setenv=HOOKS_ONLY=18 21 22" \
  /bin/bash /home/demo/linux-base/scripts/rebuild-from-iso.sh
```

⚠️ `--setenv` 的值含空格**必须整体加引号**，否则 systemd-run 会把 `21` 当成可执行文件。

### 3.6 硬件与性能

| 项 | 值 |
|---|---|
| CPU | Intel i5-6267U（2C/4T，2.9GHz） |
| 内存 | 3.6 GiB（跑一个 2G 客户机后只剩 ~240 MiB，**不能同时开两个大客户机**） |
| 磁盘 | `ST500LM021-1KJ152` 465.8G —— **5400 转机械盘**，全程 IO 是瓶颈 |
| KVM | 可用，`nested=Y` |

**耗时实测**（本机，5400rpm）：

| 阶段 | 耗时 |
|---|---|
| bootstrap | 5m36s |
| kernel（全量） | **3h34m** |
| customize（24 钩子） | 8–12 分钟 |
| squashfs（zstd -b 1M） | ~14 分钟 |
| initramfs | 3–4 秒 |
| ISO（grub-mkrescue） | 35 秒 |
| **增量重建总计** | **3–4 分钟** |

---

## 4. 烧盘与装机

### 4.1 烧盘（在构建机上，USB 插在 `.100`）

```bash
sudo dd if=/var/lib/mylinux/build/out/mylinux-1.0-amd64-grub.iso \
        of=/dev/sdb bs=4M conv=fsync status=progress
sync
# 逐字节校验
N=$(stat -c %s ISO); head -c $N /dev/sdb | sha256sum
```

**烧之前必须确认**：`lsblk -dno TRAN $DEV` = usb，`RM` = 1，且不是系统盘。

### 4.2 装机后一次跑完

```bash
net-status              # 网络
sudo mylinux-selftest   # 全项自检 PASS/WARN/FAIL
curl -s -o /dev/null -w "%{http_code}\n" http://<本机IP>:8080/   # 期望 200
```

### 4.3 登录

底座 tty1 常驻菜单（`mylinux-menu`，ASCII）。选项 7 = shell，`Ctrl+Alt+F2` 是干净的 tty2。
账号 `demo/demo`，root 锁定，用 `sudo`。

---

## 5. AI 工具清单（`/usr/local/bin`）

| 命令 | 用途 |
|---|---|
| `hw` | CPU / 内存 / 主板 / PCI / 温度 / IOMMU / KVM |
| `scan <路径>` | 低优先级文件扫描（ionice + 空闲 IO） |
| `net-status` `net-setup` `wifi-setup` | 网络 |
| `vm-new` `vm-install` `vm-start` `vm-stop` `vm-list` `vm-manage` | 客户机生命周期 |
| `vm-vnc` | 打印客户机桌面连接方式（浏览器 + VNC 客户端） |
| `mylinux-selftest` | 全项自检 |
| `base-upgrade` `base-rollback` | 换底座根 / 回滚（客户机不动） |
| `mylinux-net-persist` | 网络配置存档 / 恢复 |
| `svc` `proc` `log` `pkg` `disk` `netdiag` | 服务 / 进程 / 日志 / 包 / 磁盘 / 网络诊断 |
| `cap <sub>` | 特权硬件操作（`cap list` 先看） |

---

## 6. 已验证 / 未验证

### 6.1 已验证（真机 + QEMU）

| 项 | 证据 |
|---|---|
| ISO 可引导（BIOS） | QEMU 跑到 `MyLinux 1.0 mylinux ttyS0` + `mylinux login:`，0 panic |
| USB 写入正确 | `dd` 后逐字节 sha256 与 ISO 一致 |
| 卷标 | `MYLINUX`（改前一直是 `ISOIMAGE`） |
| 安装到硬盘 | sda1-5 建好，sda4 `/`、sda5 `/var/lib/mylinux` |
| dsh 自动启动 | 装机后 `dsh-web` active，`http://<ip>:8080/` 返回 200 |
| WiFi 持久化 | 重启后自动连回，`autoconnect=yes`，无需重设 |
| 客户机 VNC | 浏览器 `:6080/vnc.html` 无密码直看 |
| 不误启别的系统 | 严格介质搜索后只认 `MYLINUX` 卷标 + `/live/filesystem.squashfs` |

### 6.2 未验证 / 待验

- 真实 UEFI 机器启动（只测过 QEMU 的 OVMF）
- 无线网卡在 live 环境的最坏情况（物理开关 / 驱动缺失）
- 长时间运行稳定性（>24h）
- 客户机 GPU 直通

---

## 7. 已知问题

| # | 问题 | 影响 |
|---|---|---|
| 1 | 重装清空 `sda5` | 构建树 / 客户机 / 源码全丢 → 用 build-kit 恢复 |
| 2 | 没有内核源码树备份 | 改内核要 4-6 小时全量（可接受，本来就是重活） |
| 3 | ISO 1.13 GiB | 已在 strip 后降下来（squashfs 占 1.07 GB），未再优化 |
| 4 | 首启 trim 只跑一次 | `.trim-done` 标记，想重跑要手动删 |
| 5 | 旧会话不吃新人设 | 人设在会话启动时注入，改完必须开新会话 |

---

## 8. 下一步

1. 真机 UEFI 启动验证
2. 人设语气在真机上多轮观察（猫味配额是否合适）
3. 头像 / 表情包插件调研结论落地（`dsh-avatar-plus` + `dsh-meme`，见 CHANGELOG）
4. 开源前：README 完善、从零复现验证、git 化

**不要**在没有实测数据的情况下重构架构。
