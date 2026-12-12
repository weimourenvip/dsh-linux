> 📘 **先读文档**
| `scripts/iso-volid.py` | 改 ISO 卷标（`grub-mkrescue 2.06` 的 `--help` 里没有 `--volid`，传了会被静默忽略） |
>
> | 想知道 | 看 |
> |---|---|
> | **这套系统到底是什么** | [`docs/SYSTEM.md`](docs/SYSTEM.md) |
> | 现在是什么样 / 有哪些坑 | [`docs/STATUS.md`](docs/STATUS.md) |
> | 改过什么、为什么改 | [`docs/CHANGELOG.md`](docs/CHANGELOG.md) |
> | 重装后怎么恢复构建 | [`docs/BUILD-KIT.md`](docs/BUILD-KIT.md) |
> | 给 AI 的规则 | [`AGENTS.md`](AGENTS.md) |
> | 兼容性 / 权限模型 | [`docs/COMPAT.md`](docs/COMPAT.md) · [`docs/PERMISSIONS.md`](docs/PERMISSIONS.md) |
>
> **当前版本**：`out/mylinux-1.0-amd64-grub.iso` · 1.13 GiB · 卷标 `MYLINUX`
> **sha256**：`0fab1a94291ebd00cd5dcb4430e6b78c6ae33a6ec5ae75843ab5a67736cdfffa`

# 底座系统 —— 二改 Debian 做的可安装 Linux

一套自己攥着每个环节的发行版构建链：**自己编内核 + 二改 Debian rootfs + 自写 live init + 自带 TUI 安装器**，
产物是单文件混合 ISO（BIOS + UEFI 双启），`dd` 到 U 盘就能装机。

不依赖 live-build、不依赖 Calamares；内核配置、initramfs、GRUB 菜单、安装逻辑全在这个仓库里可读可改。

---

## 1. 目录结构

| 路径 | 作用 |
|---|---|
| `config.env` | **唯一配置入口**：底料发行版、系统名、桌面、内核版本、工作区 |
| `build.sh` | 构建总控：`check / bootstrap / kernel / customize / squashfs / initramfs / iso / all` |
| `scripts/lib/common.sh` | 公共函数：日志、chroot 挂载、`in_chroot`、分区命名 |
| `scripts/00-check-env.sh` | 环境体检：是不是 Linux、工作区文件系统、依赖、空间 |
| `scripts/10-bootstrap.sh` | `debootstrap` 生成 minbase rootfs，写 apt 源 / hostname / hosts |
| `scripts/15-kernel.sh` | 下载编译内核，套用 `kernel/config-fragment`，模块装进 rootfs |
| `scripts/20-customize.sh` | 挂 chroot、投递 `chroot/*.sh` 钩子、按序执行 |
| `scripts/30-squashfs.sh` | `mksquashfs`（xz）产出 `filesystem.squashfs` |
| `scripts/40-initramfs.sh` | 用静态 busybox + `live/init` 打包 `initrd.img`（约 1MB，零 .ko） |
| `scripts/50-iso.sh` | `grub-mkrescue` 组装混合 ISO + sha256 |
| `scripts/90-clean.sh` | 清工作区 |
| `kernel/config-fragment` | 内核增量配置：loop/squashfs/overlay/iso9660 全内建 |
| `chroot/02-packages.sh` | 装软件：基础工具、固件、桌面（xfce/gnome/kde/none） |
| `chroot/03-branding.sh` | 写 `/etc/os-release`、`issue`、`motd`、`lsb-release` |
| `chroot/04-users.sh` | 建 live 用户、免密 sudo、桌面自动登录、锁 root |
| `chroot/21-trim.sh` | 装首启精简 + BIOS 工具（首启按实际硬件删模块/固件） |
| `chroot/22-freesearch.sh` | 接内置搜索插件 |
| `chroot/23-compaction.sh` | 接上下文压缩插件 |
| `chroot/24-scan.sh` | plocate + smartmontools + `scan` 工具 |
| `chroot/25-vnc.sh` | noVNC + websockify + 客户机 VNC 工具 |
| `chroot/26-netpersist.sh` | 网络配置持久化（重启不用重设 WiFi） |
| `chroot/99-cleanup.sh` | 瘦身：清 apt 缓存/日志、重置 machine-id 与 ssh host key、删钩子 |
| `live/init` | live 引导 init：找介质 → squashfs → overlay → `switch_root` |
| `live/grub.cfg` | 启动菜单模板（Live / 安全模式 / 调试 / toram / 从硬盘） |
| `installer/install.sh` | TUI 安装器：分区 → mkfs → rsync → chroot 配置 → grub-install |
| `installer/install.conf.example` | 无人值守安装配置模板 |
| `brand/os-release`, `brand/issue` | 品牌模板（`@OS_NAME@` 占位符） |
| `test/qemu-test.sh` | QEMU 试机（BIOS / UEFI / 带空盘试安装） |
| `test/write-usb.sh` | 带二次确认的 `dd` 写盘 |
| `vm/*` | 运行时工具：`vm-new/start/stop/manage/vnc`、`net-setup`、`hw`、`scan`、`mylinux-menu`、人设文件… |
| `vendor/*` | 内置 dsh 插件（`dsh-free-search`、`dsh-compaction-vcc`） |
| `prompts/` | **人设的聊天 AI 版**（柚子人格可贴进 ChatGPT / Claude） |
| `build-kit/` | **重装后恢复构建**用的自包含备份（源码 + ISO + 恢复脚本） |
| `source-snapshot/` | 源码 tar 快照 + `SOURCE-MANIFEST.txt` |

---

## 2. 构建环境

**构建机就是目标机** —— 不套 WSL、不套 VMware。

> 原则：在同一块物理盘上开 VM 编译 = 多一层 IO 转发，代码一样、时间翻倍。
> 底座本身就是 Debian 12，构建依赖装得上，原生跑最快。

### 2.1 机器

| 项 | 值 |
|---|---|
| 构建/测试机 | `192.168.0.100`（Lenovo 80TA，i5-6267U / 3.6G RAM / 5400rpm HDD） |
| 账号 | `demo/demo`，免密 sudo |
| 项目目录 | `/home/demo/linux-base` |
| 工作区 | `/var/lib/mylinux/build`（410 G 可用） |

### 2.2 依赖（一次性）

```bash
sudo apt update      # 必须先 update，否则报 no installation candidate
sudo apt install -y debootstrap squashfs-tools xorriso mtools dosfstools \
  gdisk parted rsync cpio xz-utils zstd bc flex bison libssl-dev libelf-dev \
  build-essential git file
```

### 2.3 Windows 侧（只用来把源码送过去 + 拉 ISO 回来）

工作目录在 `E:\e\wwwroot\linux底座系统`。所有跨机操作都用 Python + paramiko（已在用），
不需要 WSL、不需要装 OpenSSH 客户端。

**重装后恢复构建环境**见 [`docs/BUILD-KIT.md`](docs/BUILD-KIT.md) —— 一个 `build-kit/` 文件夹，双击菜单 3-4 分钟出 ISO。

---

## 3. 构建

### 3.1 两条路径，别混

| | 增量重建 | 全量构建 |
|---|---|---|
| 改什么 | 脚本 / 人设 / 插件 / 钩子 / AGENTS.md | 内核 / 软件包 / 基础系统 |
| 命令 | `bash scripts/rebuild-from-iso.sh` | `bash build.sh all` |
| 耗时 | **3-4 分钟** | **4-6 小时**（内核 3-5h） |
| 输入 | 一个现有 ISO | 无（联网装 bootstrap + 下内核源码） |

### 3.2 日常：增量重建

```bash
cd /home/demo/linux-base
export WORKDIR=/var/lib/mylinux/build     # 必须显式传，sudo 下 HOME=/root

# 源 ISO 放在 $WORKDIR/out/mylinux-1.0-amd64-grub.iso
sudo -E bash scripts/rebuild-from-iso.sh
```

只改了一两个钩子时，可以只跑它们（省时间）：

```bash
sudo systemd-run --unit=rb --collect \
  --setenv=WORKDIR=/var/lib/mylinux/build "--setenv=HOOKS_ONLY=18 21" \
  /bin/bash /home/demo/linux-base/scripts/rebuild-from-iso.sh
```

> ⚠️ `--setenv` 的值含空格**必须整体加引号**，否则 systemd-run 会把 `21` 当成可执行文件。

### 3.3 改内核：全量

```bash
sudo -E bash -c "export WORKDIR=/var/lib/mylinux/build ISO_BOOTLOADER=grub; bash build.sh all"
```

分阶段：

```bash
bash build.sh check | bootstrap | kernel | customize | squashfs | initramfs | iso | status
```

### 3.4 试机与写盘

```bash
# QEMU 引导（BIOS）
sudo timeout 120 qemu-system-x86_64 -m 2048 -smp 2 -nographic \
  -cdrom out/mylinux-1.0-amd64-grub.iso -boot d -no-reboot

# UEFI
sudo timeout 120 qemu-system-x86_64 -m 2048 -smp 2 -nographic \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE.fd \
  -drive if=pflash,format=raw,file=/tmp/vars.fd \
  -cdrom out/mylinux-1.0-amd64-grub.iso -boot d

# 写 U 盘（先确认 TRAN=usb / RM=1 / 不是系统盘）
sudo dd if=out/mylinux-1.0-amd64-grub.iso of=/dev/sdb bs=4M conv=fsync status=progress
sync && N=$(stat -c %s out/mylinux-1.0-amd64-grub.iso) && head -c $N /dev/sdb | sha256sum
```

### 3.5 装到硬盘

从 U 盘启动 → GRUB → 选 Start → live 里：

```bash
sudo bash /run/live/medium/installer/install.sh
# 全自动：
sudo bash /run/live/medium/installer/install.sh --answers /path/answers.conf --yes
```

`answers.conf` 支持：`TARGET_DISK / FORCE / KEEP_DATA / CONFIRM / HOSTNAME / BOOT_MODE / ESP_MB / SWAP_MB / BASE_MB / DATA_MB`。

---

## 4. 三个关键机制（改东西前先看这里）

### 4.1 内核：把启动链全部编成内建

`kernel/config-fragment` 做了一件事：让 `loop / squashfs / overlay / iso9660 / usb-storage / ahci / virtio`
全部 `=y`。好处是 **initramfs 里一个 `.ko` 都不用带**，`initrd.img` 只有 busybox + init（约 1MB），
启动快、没有"initramfs 阶段找不到模块"这类玄学故障。其余硬件驱动照常走模块，装进 rootfs 的
`/lib/modules/$KERNEL_VERSION`，装到硬盘后由 `update-initramfs` 正常处理。

改了片段之后：

```bash
sudo -E bash build.sh kernel && sudo -E bash build.sh squashfs && sudo -E bash build.sh iso
```

（内核版本在 `config.env` 的 `KERNEL_VERSION`，默认 6.12.9；换版本号会自动去 kernel.org 取对应 tar.xz。）

### 4.2 live init：`live/init`

纯 busybox shell 脚本，不用 initramfs-tools。流程：

```
mount 伪文件系统 → modprobe(USB/存储/exfat/nls) → 三轮严格搜介质
  → mount squashfs → overlay(tmpfs) → switch_root
```

**介质搜索是三轮，顺序不能乱**（这里踩过最贵的坑）：

| 轮次 | 条件 | 说明 |
|---|---|---|
| 1 | 精确路径 `/live/filesystem.squashfs` | 只看这一个路径，扫所有块设备 |
| 2 | 卷标 `MYLINUX` | 通过 `/dev/disk/by-label` |
| 3 | 显式 `from=` | **只有这时**才允许 wildcard `*.squashfs` 和"分区里的 `*.iso`"兜底 |

**为什么必须这么严**：老版本第 3 轮是无条件兜底，结果在内置盘 `sda6` 上发现一个 `ubuntu-*.iso`，
loop 挂载它、找到 `casper/` 的 squashfs，于是**从 U 盘启动却进了 Ubuntu**。

GRUB 菜单里所有条目都会传 `from=LABEL=MYLINUX` 作为双保险。

**调试**：GRUB 菜单选 `Verbose` 或 `Debug (shell before switch_root)`；
屏上会打印 `search log:`（每个设备每种文件系统的尝试结果）和 `chosen:`（最终选的设备）。

### 4.3 安装器：`installer/install.sh`

```
preflight   收集参数 / 判定 UEFI|BIOS / 拒绝装到 live 介质自己身上 / 拒绝有挂载分区的盘
partition   sgdisk: GPT，UEFI 下 512M ESP(ef00)；BIOS 下 2M bios_grub(ef02)；swap；ext4 root
format      mkfs.fat / mkswap / mkfs.ext4
copy        rsync -aHAXx，排除 /proc /sys /dev /run /tmp /mnt /media /lost+found
configure   写 fstab（UUID）、hostname、hosts、时区、locale、用户、sudoers
            chroot 里 update-initramfs -u -k all
boot        UEFI: grub-install --target=x86_64-efi --efi-directory=/boot/efi
            BIOS: grub-install --target=i386-pc $TARGET_DISK ；再 update-grub
cleanup     全部 umount -R /target、swapoff，trap 保证失败也回滚挂载
```

分区策略想改（比如加 `/home`、换 btrfs、上 LUKS），改 `partition()` 和 `format()` 两个函数，
`install.conf.example` 里加参数即可，其余流程不用动。

---

## 5. 定制速查

| 想改什么 | 改哪里 |
|---|---|
| 系统名 / 版本 / 卷标 | `config.env` 的 `OS_NAME/OS_VERSION/OS_ID/ISO_LABEL` |
| 底料发行版或镜像源慢 | `config.env` 的 `DISTRO/SUITE/MIRROR`（国内换清华、阿里、中科大） |
| 桌面 | `config.env` 的 `DESKTOP=none|xfce|gnome|kde` |
| 预装软件 | `chroot/02-packages.sh` 加包名，或新建 `chroot/05-xxx.sh`（数字即顺序） |
| live 用户/密码 | `config.env` 的 `LIVE_USER/LIVE_PASS` |
| 登录欢迎语 | `chroot/03-branding.sh` 的 `/etc/motd` 段 |
| GRUB 菜单项 / 默认等待 | `live/grub.cfg` |
| 内核功能 | `kernel/config-fragment` |
| 菜单文案占位符 | `live/grub.cfg` 里的 `@OS_NAME@ / @OS_VERSION@` |

新增一个钩子只要丢进 `chroot/`，按文件名排序执行；别用 `99-` 前缀（那是清理专用）。

---

## 6. 常见故障对照

| 现象 | 原因 / 处理 |
|---|---|
| `debootstrap` 报 `mknod` / `Operation not permitted` | 工作区在 `/mnt/e`（drvfs）。复制到 `~/` 下重来 |
| `debootstrap` 404/403 | `MIRROR` 缺 `/debian` 后缀或该源没有 `non-free-firmware`；Ubuntu 记得 `DISTRO=ubuntu` |
| 启动直接进救援 shell，提示找不到 squashfs | 内核没内建 `CONFIG_SQUASHFS`/`CONFIG_BLK_DEV_LOOP`；或 U 盘写坏。GRUB 里加 `debug` 看 mount |
| 提示"挂 overlay 失败" | 内核缺 `CONFIG_OVERLAY_FS=y`；或 upper/work 不在同一文件系统 |
| 找不到 live 介质 | 机器枚举慢：菜单加 `from=sdb1`；或换 USB 口重试 |
| `grub-mkrescue: cannot find ... i386-pc` | 缺 `grub-pc-bin`；UEFI-only 报错则补 `grub-efi-amd64-bin` |
| ISO 只有 BIOS 能启、UEFI 黑屏 | 固件开了 Secure Boot。本方案未签名，先在固件里关掉；或用 `--uefi` 在 QEMU 验证 |
| 安装后进不了系统（grub rescue） | 目标机是 UEFI 但按 BIOS 装了。确认 `BOOTMODE`，手动 `grub-install --target=x86_64-efi` |
| 安装器 rsync 报 `Device or resource busy` | 目标盘有分区还挂着；`umount -R /target` 后重来 |
| `in_chroot` 里 apt 连不上网 | `chroot_mount` 会拷宿主 `resolv.conf`；WSL 里 DNS 被改过就手写 `nameserver 8.8.8.8` |
| squashfs 比预期大很多 | `chroot/99-cleanup.sh` 没跑成功（`20-customize.sh` 会把它记成失败并中止）；或 `mksquashfs` 漏了 `-b 1M`（大 70 MB） |
| **U 盘启动进了 Ubuntu**（不是我们的系统） | 老版 init 会扫到盘上任意 `*.iso` 并 loop 挂载。现已改为严格三轮搜索（只认 `MYLINUX` 卷标 + `/live/filesystem.squashfs`）；若仍复现，屏上会打印 `search log` 与 `chosen:` |
| **菜单被日志盖住 / 看着像乱码** | 有服务在往 `/dev/console` 写。所有服务改 `StandardOutput=journal`；`dsh-web-run` 已加 `pgrep mylinux-menu` 判断 |
| **dsh 装了但不启动** | `profiles/web/package.json` 的 `dsh.profile.bundles` 缺 `@deepseek-ai/dsh-base` / `dsh-web-app`。`journalctl -u dsh-web` 会显示一堆 `pending (waiting for services: ...)` |
| **WiFi 重启要重设** | `.nmconnection` 里 `autoconnect=false`，或 live 环境没持久化。已加 `mylinux-net-persist` + dispatcher 自动存档 |
| **apt 慢到像卡死** | `resolv.conf` 里有失效的旧网关 DNS（路由器下发）。给 WiFi profile 指定固定 DNS：`nmcli c modify <name> ipv4.dns "网关 223.5.5.5" ipv4.ignore-auto-dns yes` |
| **构建卡在钩子里不再前进** | 多半是 apt 等锁：`ps -eo pid,args \| grep apt-get`，有残留就 `sudo kill -9 <pid>`；顺带清 `rootfs/var/lib/dpkg/lock*` |
| 模型调用工具后长时间没反应 | 卡在阻塞命令上（`sleep 45` / `for i in $(seq 1 20)`）。`ps -eo pid,etime,args \| grep -E "curl\|sleep\|dd"` 看，改用 `run_in_background: true` |

---

## 7. 路线图

**已完成**（原路线图里的）：

- ✅ 无头安装：live 环境自带网络 + `installer --answers` 全自动
- ✅ 单文件 ISO：BIOS + UEFI 双启，1.13 GiB

**待做**：

1. **`git init`**：现在靠 tar 快照 + manifest，看不到 diff、不能回滚单文件。这是最该补的一项
2. **真机 UEFI 启动验证**：目前只在 QEMU/OVMF 上验过
3. **头像 / 表情包插件接入**：`dsh-avatar-plus`（每轮回复带头像）+ `dsh-meme`（纯文本 token 发表情，不触发图片准入检查）
4. **图形安装器**：接 Calamares，替换 `installer/` 的分区 + rsync 逻辑
5. **Secure Boot**：`sbsign` + 自建 MOK 密钥，给 `vmlinuz` 和 `grubx64.efi` 签名
6. **自建仓库**：把"二改"沉淀成可 `apt upgrade` 的滚动更新源
7. **live 持久化**：`upper` 从 tmpfs 换成 `live-rw` 分区（目前只有网络配置持久化）

**不要**在没有实测数据的情况下重构架构。
