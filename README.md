# DSH Linux

[![lint](https://github.com/weimourenvip/mylinux-base/actions/workflows/lint.yml/badge.svg)](https://github.com/weimourenvip/mylinux-base/actions/workflows/lint.yml)

**一个单文件 ISO 交付、无图形桌面、预装 AI 控制面的 x86_64 Linux 底座系统。**

自己编内核（7.3.6 / 4190 模块）、二改 Debian 12 rootfs、自写 live 引导脚本和 TUI 安装器。
产物是一个 `dd` 到 U 盘就能装机的混合 ISO（BIOS + UEFI 双启），
其它操作系统以 **KVM 客户机**形式跑在它上面，通过浏览器操作。

| | |
|---|---|
| ISO | `dsh-linux-1.0-amd64-grub.iso` · **1.13 GiB** · 卷标 `DSHLINUX` |
| sha256 | `32779b24762ff8d8f5f07fff68307bd2309be924bcafdfd266f931f41946bc8d` |
| 内核 | 7.3.6，Debian 官方 config 为基底，`INSTALL_MOD_STRIP=1` |
| AI 控制面 | DeepSeek Harness 0.2.2-rc.5 + Node 24.22.3，直绑 LAN:8080 |

不依赖 live-build、不依赖 Calamares。内核配置、initramfs、GRUB 菜单、安装逻辑全在这个仓库里，可读可改。

---

## 1. 它是什么

| 能力 | 说明 |
|---|---|
| 单文件交付 | 一个 ISO，`dd` 到 U 盘即用；不给你一堆分卷让你自己拼 |
| 自编内核 | 7.3.6，loop / squashfs / overlay / iso9660 全内建，启动链不依赖 initramfs 里的 .ko |
| 自写 live 引导 | `live/init` 是 400 行 busybox sh：三轮严格介质搜索 → squashfs → overlay(tmpfs) → switch_root |
| 自带安装器 | TUI：GPT 分区 → rsync → grub-install；支持 `--answers` 全自动装机 |
| 预装 AI 控制面 | dsh Web 界面，浏览器里直接对话；内置免费多引擎搜索 + 上下文压缩 |
| 隐身客户机 | QEMU/KVM + OVMF，客户机无本地显示，用 noVNC 在浏览器里看桌面 |
| 首启自适应精简 | 按实际硬件删掉用不到的内核模块和固件（472M→320M 模块，356M→160M 固件） |
| 可增量重建 | 改脚本/人设后从现有 ISO 重打，**3–5 分钟**，不必重跑 4 小时全量 |

## 2. 它不是什么

写清楚，免得误会：

| 不是 | 说明 |
|---|---|
| 通用发行版 | 没有软件源订阅、没有升级通道、没有社区支持；改一个包就要重打 ISO |
| 桌面系统 | `DESKTOP=none`，本地只有文本控制台；图形界面只有浏览器 |
| 多用户系统 | 单用户设计：`demo/demo` 免密 sudo，dsh 以 root 运行 |
| 面向公网 | 控制面裸 HTTP、无 token 校验、客户机 VNC 默认无密码 |
| 生产级方案 | 改内核要 4 小时全量构建、无自动化回归；单人维护的技术验证品 |

完整且客观的说明见 [`docs/SYSTEM.md`](docs/SYSTEM.md)（含 15 条已知缺陷）。

---

## 3. 快速开始

### 3.1 你需要一台 Linux 机器来构建

构建机 = 目标机：底座自己就能编自己，不套虚拟机、不用容器。

```bash
# Debian 12 / Ubuntu 22.04+
sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin \
  grub-efi-amd64-bin grub-efi-ia32-bin mtools dosfstools gdisk parted \
  rsync cpio xz-utils zstd bc flex bison libssl-dev libelf-dev \
  build-essential git
```

### 3.2 拿 ISO：下载，或者自己构建

**不想自己构建**（全量 4 小时）就直接下：

```
https://github.com/weimourenvip/dsh-linux/releases/download/v1.0.0/dsh-linux-1.0-amd64-grub.iso
```

```bash
sha256sum dsh-linux-1.0-amd64-grub.iso   # 应为 32779b24762ff8d8…
```

**要自己构建**：



```bash
git clone https://github.com/weimourenvip/mylinux-base.git
cd mylinux-base

# 全量：约 4 小时（内核 3h34m）
sudo -E bash -c 'export WORKDIR=/var/lib/mylinux/build; bash build.sh all'

# 产物
ls -lh /var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso
sha256sum /var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso
```

> 只想改脚本或人设？用增量重建，见 [§5.2](#52-日常增量重建)。

### 3.3 写 U 盘

```bash
lsblk -d -o NAME,SIZE,TRAN,RM    # 先确认哪块是 U 盘：TRAN=usb、RM=1、不是系统盘
sudo dd if=<ISO> of=/dev/sdX bs=4M conv=fsync status=progress && sync
# 校验（把 ISO 的字节数和 U 盘前 N 字节比对）
```

### 3.4 装机

U 盘启动 → GRUB 菜单选 `Start (headless base)` → 进 live 环境后会看到底座菜单：

```
===============================================
  DSH Linux base system
  IP          : 192.168.1.50
===============================================
  1) Start a guest system
  2) Install an OS    (ISO file or USB stick)
  3) Manage guests    (list / stop / delete)
  4) Network setup
  5) Self test
  6) Base upgrade (keeps guests)
  7) Shell
  8) Reboot
  9) Shutdown
select (r=refresh): _
```

装到硬盘走 `installer/install.sh`（TUI，或在 live shell 里全自动）：

```bash
sudo bash /run/live/medium/installer/install.sh --answers  # 读 installer/install.conf
sudo bash /run/live/medium/installer/install.sh --yes      # 交互但要确认
```

### 3.5 第一次启动

装完重启 → 自动登录 `demo` → 文本菜单 → 浏览器打开 `http://<机器IP>:8080/`。

AI 的 API Key 不在镜像里，首次需要在界面里 `Settings → Models` 填一次。

---

## 4. 架构

```
固件 (BIOS / UEFI)
  └─ GRUB 2.06            BIOS: El Torito · UEFI: bootx64.efi
       └─ vmlinuz + initrd.img
            └─ /init (busybox sh，400 行)
                 ├─ 三轮严格介质搜索（精确路径 → 卷标 MYLINUX → 显式 from=）
                 ├─ mount squashfs → overlay(tmpfs) → switch_root
                 └─ systemd
                      ├─ mylinux-menu   (tty1 常驻文本菜单)
                      ├─ dsh-web        (AI 控制面 :8080)
                      └─ QEMU 客户机    (无本地显示，VNC / noVNC 看)
```

三个设计取舍：

| 取舍 | 理由 | 代价 |
|---|---|---|
| 启动所需模块全部内建 | 启动链不依赖 initramfs 里的 .ko，省掉一整类失败 | 内核稍大，编译稍慢 |
| live init 自己写 | 公开的 casper / dracut 逻辑太重，出问题查不动 | 400 行要自己维护 |
| 不用 nginx | token 校验补丁关掉后，代理层只会引入 303/401 循环 | 控制面裸 HTTP，无 TLS |

---

## 5. 构建

### 5.1 两条路径，别混

| | 增量重建 | 全量构建 |
|---|---|---|
| 改什么 | 脚本 / 人设 / 插件 / 钩子 / AGENTS.md | 内核 / 软件包 / 基础系统 |
| 命令 | `bash scripts/rebuild-from-iso.sh` | `bash build.sh all` |
| 耗时 | **3-4 分钟** | **4-6 小时**（内核 3-5h） |
| 输入 | 一个现有 ISO | 无（联网装 bootstrap + 下内核源码） |

### 5.2 日常：增量重建

```bash
cd /home/demo/linux-base
export WORKDIR=/var/lib/mylinux/build     # 必须显式传，sudo 下 HOME=/root

# 源 ISO 放在 $WORKDIR/out/dsh-linux-1.0-amd64-grub.iso
sudo -E bash scripts/rebuild-from-iso.sh
```

只改了一两个钩子时，可以只跑它们（省时间）：

```bash
sudo systemd-run --unit=rb --collect \
  --setenv=WORKDIR=/var/lib/mylinux/build "--setenv=HOOKS_ONLY=18 21" \
  /bin/bash /home/demo/linux-base/scripts/rebuild-from-iso.sh
```

> ⚠️ `--setenv` 的值含空格**必须整体加引号**，否则 systemd-run 会把 `21` 当成可执行文件。

### 5.3 改内核：全量

```bash
sudo -E bash -c "export WORKDIR=/var/lib/mylinux/build ISO_BOOTLOADER=grub; bash build.sh all"
```

分阶段：

```bash
bash build.sh check | bootstrap | kernel | customize | squashfs | initramfs | iso | status
```

### 5.4 试机与写盘

```bash
# QEMU 引导（BIOS）
sudo timeout 120 qemu-system-x86_64 -m 2048 -smp 2 -nographic \
  -cdrom out/dsh-linux-1.0-amd64-grub.iso -boot d -no-reboot

# UEFI
sudo timeout 120 qemu-system-x86_64 -m 2048 -smp 2 -nographic \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE.fd \
  -drive if=pflash,format=raw,file=/tmp/vars.fd \
  -cdrom out/dsh-linux-1.0-amd64-grub.iso -boot d

# 写 U 盘（先确认 TRAN=usb / RM=1 / 不是系统盘）
sudo dd if=out/dsh-linux-1.0-amd64-grub.iso of=/dev/sdb bs=4M conv=fsync status=progress
sync && N=$(stat -c %s out/dsh-linux-1.0-amd64-grub.iso) && head -c $N /dev/sdb | sha256sum
```

### 5.5 装到硬盘

从 U 盘启动 → GRUB → 选 Start → live 里：

```bash
sudo bash /run/live/medium/installer/install.sh
# 全自动：
sudo bash /run/live/medium/installer/install.sh --answers /path/answers.conf --yes
```

`answers.conf` 支持：`TARGET_DISK / FORCE / KEEP_DATA / CONFIRM / HOSTNAME / BOOT_MODE / ESP_MB / SWAP_MB / BASE_MB / DATA_MB`。

---

---

## 6. 三个关键机制（改东西前先看这里）

### 6.1 内核：把启动链全部编成内建

`kernel/config-fragment` 做了一件事：让 `loop / squashfs / overlay / iso9660 / usb-storage / ahci / virtio`
全部 `=y`。好处是 **initramfs 里一个 `.ko` 都不用带**，`initrd.img` 只有 busybox + init（约 1MB），
启动快、没有"initramfs 阶段找不到模块"这类玄学故障。其余硬件驱动照常走模块，装进 rootfs 的
`/lib/modules/$KERNEL_VERSION`，装到硬盘后由 `update-initramfs` 正常处理。

改了片段之后：

```bash
sudo -E bash build.sh kernel && sudo -E bash build.sh squashfs && sudo -E bash build.sh iso
```

（内核版本在 `config.env` 的 `KERNEL_VERSION`，默认 6.12.9；换版本号会自动去 kernel.org 取对应 tar.xz。）

### 6.2 live init：`live/init`

纯 busybox shell 脚本，不用 initramfs-tools。流程：

```
mount 伪文件系统 → modprobe(USB/存储/exfat/nls) → 三轮严格搜介质
  → mount squashfs → overlay(tmpfs) → switch_root
```

**介质搜索是三轮，顺序不能乱**（这里踩过最贵的坑）：

| 轮次 | 条件 | 说明 |
|---|---|---|
| 1 | 精确路径 `/live/filesystem.squashfs` | 只看这一个路径，扫所有块设备 |
| 2 | 卷标 `DSHLINUX` | 通过 `/dev/disk/by-label` |
| 3 | 显式 `from=` | **只有这时**才允许 wildcard `*.squashfs` 和"分区里的 `*.iso`"兜底 |

**为什么必须这么严**：老版本第 3 轮是无条件兜底，结果在内置盘 `sda6` 上发现一个 `ubuntu-*.iso`，
loop 挂载它、找到 `casper/` 的 squashfs，于是**从 U 盘启动却进了 Ubuntu**。

GRUB 菜单里所有条目都会传 `from=LABEL=MYLINUX` 作为双保险。

**调试**：GRUB 菜单选 `Verbose` 或 `Debug (shell before switch_root)`；
屏上会打印 `search log:`（每个设备每种文件系统的尝试结果）和 `chosen:`（最终选的设备）。

### 6.3 安装器：`installer/install.sh`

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

---

## 7. 定制速查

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

---

## 8. 仓库结构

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

---

## 9. 常见故障对照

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
| **U 盘启动进了 Ubuntu**（不是我们的系统） | 老版 init 会扫到盘上任意 `*.iso` 并 loop 挂载。现已改为严格三轮搜索（只认 `DSHLINUX` 卷标 + `/live/filesystem.squashfs`）；若仍复现，屏上会打印 `search log` 与 `chosen:` |
| **菜单被日志盖住 / 看着像乱码** | 有服务在往 `/dev/console` 写。所有服务改 `StandardOutput=journal`；`dsh-web-run` 已加 `pgrep mylinux-menu` 判断 |
| **dsh 装了但不启动** | `profiles/web/package.json` 的 `dsh.profile.bundles` 缺 `@deepseek-ai/dsh-base` / `dsh-web-app`。`journalctl -u dsh-web` 会显示一堆 `pending (waiting for services: ...)` |
| **WiFi 重启要重设** | `.nmconnection` 里 `autoconnect=false`，或 live 环境没持久化。已加 `mylinux-net-persist` + dispatcher 自动存档 |
| **apt 慢到像卡死** | `resolv.conf` 里有失效的旧网关 DNS（路由器下发）。给 WiFi profile 指定固定 DNS：`nmcli c modify <name> ipv4.dns "网关 223.5.5.5" ipv4.ignore-auto-dns yes` |
| **构建卡在钩子里不再前进** | 多半是 apt 等锁：`ps -eo pid,args \| grep apt-get`，有残留就 `sudo kill -9 <pid>`；顺带清 `rootfs/var/lib/dpkg/lock*` |
| 模型调用工具后长时间没反应 | 卡在阻塞命令上（`sleep 45` / `for i in $(seq 1 20)`）。`ps -eo pid,etime,args \| grep -E "curl\|sleep\|dd"` 看，改用 `run_in_background: true` |

---

---

## 10. 开发

仓库自带静态检查，CI 和本地跑同一份：

```bash
bash scripts/lint.sh      # 全部检查
bash scripts/lint.sh -q   # 只报问题
```

它检查什么：

| 类别 | 内容 |
|---|---|
| 语法 | 89 个 shell 文件（`bash -n` / `sh -n`，按 shebang 判断）、python、`.mjs` |
| 密钥 | 私钥块、`ghp_`/`sk-`/`AKIA` 等 token 前缀、`.ssh/` 是否被跟踪 |
| 项目规则 | `losetup -D`、`pkill -f`、`mksquashfs` 缺 `-b 1M`、越界写 `/dev/console` |
| 结构 | 必需文件、`config.env` 变量、钩子编号唯一 |

只扫 **git 已跟踪** 的文件——扫工作区会被 `.tmp/` 的临时脚本和本机 `.ssh/` 私钥搞成假阳性。

Windows 上 `python`/`python3` 可能是 Python Install Manager 的桩（会往当前目录下载安装一整个 Python），
请用真实解释器：

```powershell
$env:LINT_PYTHON="C:/Users/<you>/AppData/Local/Programs/Python/Python310/python.exe"
bash scripts/lint.sh
```

---

## 11. 已知限制

| # | 限制 |
|---|---|
| 1 | 真机 UEFI 启动未验证（只在 QEMU/OVMF 验过） |
| 2 | 无 Secure Boot 签名，开了 Secure Boot 的机器起不来 |
| 3 | 控制面裸 HTTP、无 token 校验：同网段任何人都能操作这台机 |
| 4 | dsh 以 root 运行，无沙箱 |
| 5 | 安装器默认重建数据分区，会清空客户机镜像与构建区 |
| 6 | live 模式除网络配置外不持久 |
| 7 | 只支持 x86_64；不支持 ARM |

完整 15 条见 [`docs/SYSTEM.md` §11](docs/SYSTEM.md)。

---

## 12. 文档

| 想知道 | 看 |
|---|---|
| **这套系统到底是什么**（客观版，含缺陷） | [`docs/SYSTEM.md`](docs/SYSTEM.md) |
| 当前状态、产物指纹、待办 | [`docs/STATUS.md`](docs/STATUS.md) |
| 改过什么、为什么、根因 | [`docs/CHANGELOG.md`](docs/CHANGELOG.md) |
| 重装后怎么恢复构建环境 | [`docs/BUILD-KIT.md`](docs/BUILD-KIT.md) |
| 给 AI 协作的 45 条硬约束 | [`AGENTS.md`](AGENTS.md) |
| 人设（聊天 AI 版） | [`prompts/`](prompts/) |

---

## 13. 路线图

**近期**

1. 真机 UEFI 与 Secure Boot 签名验证
2. 安装器支持「保留数据分区」开关（现在必重建）
3. dsh 降权运行 + 控制面加 TLS（当前为了单人内网便利牺牲了这些）

**已放弃**

- 桌宠 / 头像 / 表情包等表现层插件：装过又全撤了（体积、权限、维护成本都不划算）
- nginx 反向代理层：直连更稳定

---

## 命名说明

这个项目的名字有过一次变更，现在统一为 **DSH Linux**（仓库 `dsh-linux`）：

| 对象 | 现在 |
|---|---|
| 项目 / 系统显示名 | DSH Linux |
| 仓库 | [`weimourenvip/dsh-linux`](https://github.com/weimourenvip/dsh-linux) |
| ISO 文件 | `dsh-linux-1.0-amd64-grub.iso` |
| ISO 卷标 | `DSHLINUX` |
| 分区标签 | `DSH-EFI` / `DSH-SWAP` / `DSH-BASE` / `DSH-DATA` |
| 主机名 / os-release ID | `dsh-linux` |

**仍然保留 `mylinux` 的地方**（有意为之，改它们会破坏兼容性）：

| 保留项 | 原因 |
|---|---|
| `/var/lib/mylinux`（数据分区挂载点） | 改了会让已装机器找不到客户机镜像和构建区 |
| `mylinux-menu` `mylinux-selftest` `mylinux-trim` 等命令名 | 36 个脚本互相引用，且 dsh 的服务里按名字 `pgrep` 判断菜单是否在跑 |
| `/etc/mylinux`、systemd unit 名 | 同上 |

1.0 之前的旧分区标签是 `MYLINUX-*`，`vm-install` 的底座保护会同时匹配新旧两种，
以免把底座盘误交给客户机。

---

## 14. 许可证

本仓库代码为 [MIT](LICENSE)。

`vendor/` 下的第三方插件随仓库分发，各自保留原许可：

| 包 | 版本 | 许可 |
|---|---|---|
| `dsh-free-search` | 0.9.95 | MIT |
| `dsh-compaction-vcc` | 0.7.4 | MIT（原作者 TsFreddie，Tingfeng 维护的 fork） |
