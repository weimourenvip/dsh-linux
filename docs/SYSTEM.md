# DSH Linux 底座系统 —— 系统说明（客观版）

> **文档定位**：本文描述「这套系统实际是什么」，不含规划与愿景。
> 当前状态看 [STATUS.md](STATUS.md)，改动历史看 [CHANGELOG.md](CHANGELOG.md)，怎么用看 [../README.md](../README.md)。
>
> **数据来源**：所有数字要么取自构建产物本身，要么是记录在 CHANGELOG 里的实测值，
> 无法复核的一律标注「未验证」。截至 **2026-12-07**。

---

## 1. 一句话定义

一个**单文件 ISO 交付、无图形桌面、预装 AI 控制面**的 x86_64 Linux 底座系统：
自己编译内核、自己维护 rootfs、自己写 live 引导脚本和安装器，
目标场景是「一台机器只装它，其余操作系统以 KVM 客户机形式跑在它上面，通过浏览器操作」。

### 它不是什么

| 不是 | 说明 |
|---|---|
| 通用发行版 | 没有软件源订阅、没有包更新通道、没有社区支持；改一个包就要重打 ISO |
| 桌面系统 | `DESKTOP=none`，本地只有文本控制台；图形界面只有浏览器（访问 AI 控制面）和客户机 VNC |
| 多用户系统 | 单用户设计：`demo/demo` 免密 sudo，dsh 以 root 运行 |
| 面向公网 | 控制面裸 HTTP、无 token 校验、客户机 VNC 默认无密码（见 §12） |
| 生产级方案 | 改内核要 4 小时全量构建、无 CI、无自动化回归；单人维护的技术验证品 |

---

## 2. 交付物

| 项 | 值 | 来源 |
|---|---|---|
| 文件 | `out/dsh-linux-1.0-amd64-grub.iso` | 构建产物 |
| 下载 | [Release v1.0.0](https://github.com/weimourenvip/dsh-linux/releases/download/v1.0.0/dsh-linux-1.0-amd64-grub.iso) | GitHub Release 附件（1.13 GiB，低于 2 GiB 上限） |
| 大小 | **1,208,205,312 字节（1.13 GiB）** | 文件系统实测 |
| 卷标 | `DSHLINUX` | ISO9660 主卷描述符 |
| sha256 | `32779b24762ff8d8f5f07fff68307bd2309be924bcafdfd266f931f41946bc8d` | 本地计算 |
| 引导 | BIOS + UEFI（GRUB 2.06，双路） | grub-mkrescue 产物 |

### ISO 内部结构（实测体积）

| 文件 | 大小 | 说明 |
|---|---|---|
| `live/filesystem.squashfs` | **1095.8 MB** | 整个根文件系统，zstd 压缩，块 1 MiB |
| `live/vmlinuz` | 13.3 MB | 自编内核 7.3.6 |
| `live/initrd.img` | 1.9 MB | 自写 init，纯 busybox + 少量存储模块 |
| `boot/efi.img` | 2.8 MB | UEFI 引导镜像（FAT） |
| `boot/grub/` | — | GRUB 模块与菜单 |
| `installer/` | — | 装机脚本 |

体积构成的基本事实：**squashfs 占全盘 91%**，其中约 320 MB 是内核模块、160 MB 是固件。
（这两个数字来自首启 trim 的报告，见 §10）

---

## 3. 启动链

```
固件（BIOS / UEFI）
  └─ GRUB 2.06（BIOS: El Torito；UEFI: bootx64.efi）
       └─ /live/vmlinuz + /live/initrd.img
            └─ initrd 里的 /init（busybox sh 脚本）
                 ├─ mount devtmpfs/proc/sys/run
                 ├─ modprobe usb/xhci/uas/usb-storage/exfat/nls_utf8
                 ├─ 三轮严格搜索介质（见下）
                 ├─ mount squashfs → overlay(tmpfs, 内存一半) → switch_root
                 └─ /sbin/init（systemd）
                      ├─ mylinux-menu（tty1 常驻文本菜单）
                      ├─ dsh-web（AI 控制面，192.168.0.100:8080）
                      └─ mylinux-net-restore / firstboot-trim / updatedb
```

### 3.1 介质搜索为什么是「三轮」

`live/init` 只认自己的介质，顺序写死在代码里：

| 轮次 | 判据 | 说明 |
|---|---|---|
| 1 | 精确路径 `/live/filesystem.squashfs` | 扫所有块设备 |
| 2 | 卷标 `DSHLINUX` | 通过 `/dev/disk/by-label` |
| 3 | 显式 `from=` 参数 | **只有这时**才允许 wildcard `*.squashfs` 和「分区里的 `*.iso`」兜底 |

这是修 bug 修出来的：早期版本第 3 轮无条件兜底，结果在机器内置盘的某个分区上
发现一个 `ubuntu-*.iso`，loop 挂载后找到它的 `casper/` squashfs，
**从 U 盘启动却进了 Ubuntu**。现在 GRUB 所有菜单项都传 `from=LABEL=MYLINUX` 做双保险。

### 3.2 启动失败的行为

找不到介质、squashfs 挂载失败、overlay 失败、新根没有 `/sbin/init` —— 任何一种都会进 `rescue()`：
把块设备列表打到 `/dev/kmsg`（物理屏幕可见），然后 `while :; do sh -i </dev/console; sleep 5; done`。
PID 1 永不退出，所以不会 kernel panic，最差是停在救援 shell。

### 3.3 GRUB 菜单（5 项）

```
DSH Linux 1.0 - Start (headless base)          # 正常启动
DSH Linux 1.0 - Verbose / diagnostic           # ignore_loglevel
DSH Linux 1.0 - Safe mode (nomodeset)          # 显卡问题兜底
DSH Linux 1.0 - Debug (shell before switch_root)# switch_root 前的 shell
Boot from local disk                          # 从硬盘启动
```

菜单强制显示 15 秒（`timeout_style=menu`），并同时输出到 VGA 和串口 115200。

---

## 4. 磁盘布局

装到硬盘后是固定 5 分区 GPT：

| 分区 | 大小 | 标签 | 文件系统 | 挂载 |
|---|---|---|---|---|
| sda1 | 512 MB | `DSH-EFI` | vfat | `/boot/efi` |
| sda2 | 2 MB | — | 无 | BIOS boot（GRUB 嵌入） |
| sda3 | 4 GB | `DSH-SWAP` | swap | — |
| sda4 | 30 GB | `DSH-BASE` | ext4 | `/` |
| sda5 | 剩余 | `DSH-DATA` | ext4 | `/var/lib/mylinux` |

**数据分区独立的意义**：客户机镜像、构建工作区、网络配置存档都在 sda5。
设计意图是「换底座不动客户机」，`base-upgrade` / `base-rollback` 只替换 sda4。

**但安装器会重建 sda5**（除了显式选择保留）。这条和设计意图相冲突，
实际造成的后果是：每次重装都会清空构建环境与客户机（见 §11）。
规避手段是 `build-kit/`（见 §9.4）。

---

## 5. 运行时架构

### 5.1 进程与服务

| 组件 | 形态 | 说明 |
|---|---|---|
| `mylinux-menu` | tty1 前台常驻 | 纯 bash 文本菜单，无 ncurses；选项 7 进 shell |
| `dsh-web` | systemd 服务 | `User=root`，`WorkingDirectory=/root`，`Restart=on-failure` |
| `mylinux-net-restore` | oneshot | 开 NetworkManager 之前把网络配置灌回 |
| `mylinux-firstboot-trim` | oneshot，仅首启 | 按实际硬件删无用模块和固件 |
| `NetworkManager` | 常驻 | 网络 |
| QEMU 客户机 | 按需 | 每台一个 `qemu-system-x86_64` 进程 |

### 5.2 端口与暴露面

| 端口 | 绑定 | 内容 | 认证 |
|---|---|---|---|
| 8080/tcp | 局域网 IP | dsh Web 控制面 | **无**（token 校验被构建期补丁关闭） |
| 6080/tcp | 0.0.0.0 | noVNC（客户机桌面） | 默认无密码 |
| 5900+/tcp | 0.0.0.0 | 客户机 VNC 直连 | 默认无密码 |
| 22/tcp | 局域网 IP | sshd | 密码 `demo/demo` |

### 5.3 用户与权限

- `root` 锁定密码，用 sudo；dsh 本身以 root 运行（要操作硬件和客户机）。
- `demo/demo` 带免密 sudo（`NOPASSWD`），是本地控制台和 SSH 的入口。
- live 环境同样自动登录 `demo`。

---

## 6. AI 控制面

### 6.1 组成

| 项 | 值 |
|---|---|
| 运行时 | DeepSeek Harness（dsh）**0.2.2-rc.5** |
| Node | **24.22.3**（`/opt/nodejs`，随镜像分发） |
| 路径 | 应用 `/opt/dsh`，数据 `DSH_HOME=/var/lib/dsh/.dsh` |
| 绑定 | 直接监听 `局域网IP:8080`，**无 nginx 反向代理** |
| profile bundles | `dsh-base` / `dsh-web-app` / `dsh-free-search` / `dsh-compaction-vcc` |

为什么不用 nginx：token 校验补丁关闭后，代理层只会引入 303/401 循环。
代价是控制面是裸 HTTP，也没有 TLS。

### 6.2 内置插件

| 插件 | 作用 | 备注 |
|---|---|---|
| `dsh-free-search` 0.9.95 | 免 API key 的多引擎搜索 | 默认引擎 `keenable`，回退 `anysearch → exa → tavily`；42 个引擎可选，只开 4 个 |
| `dsh-compaction-vcc` | 确定性上下文压缩 + 跨会话记忆 | 装在每个 preset 的隔离 `compaction` 组里 |

### 6.3 人设注入的四个位置（实测）

这是本项目最容易误解的部分，所以单列。人设文本**不是**全塞在 system prompt 里：

| # | 位置 | 载体 | 大小 |
|---|---|---|---|
| 1 | preset persona | **真·system prompt**（`complete: true` + `includeRuntimeContext: false`） | 一段英文模式开场 |
| 2 | `$DSH_HOME/AGENTS.md` | **user 角色消息**，包在 `<system-reminder>` 里 | 14424 字节 |
| 3 | `<workspaceRoot>/AGENTS.md` | 同上 | 1669 字节（工具清单） |
| 4 | 会话开场白 | 预置在卡末尾的一段 `<system-reminder>`，由模型自己先说出来 | 约 60 字 |

规则 #2/#3 的机制来自 `@deepseek-ai/dsh-agent-instructions`：它把指令文件渲染成
**一条 user 消息**（`createUserMessage` + `<system-reminder>` 包裹），不是拼进 system prompt。
好处是前缀缓存不破、改动只补 diff。

去重按「candidate group」：user-global（`$DSH_HOME`、`~/.agents`）算一组，每个项目目录各算一组。
因此 `dsh-web.service` 必须设 `WorkingDirectory=/root` ——
早期 cwd 是 `/`，导致 `/AGENTS.md` 和 `$DSH_HOME/AGENTS.md` 属于不同组，同一份身份卡被注入两遍。

### 6.4 模型路由

| 项 | 值 |
|---|---|
| provider id | `a`（`openai-completions` 兼容协议） |
| baseURL | `http://YOUR_RELAY_HOST:20931/v1` |
| model | `cn:deepseek-v4.1-flash`（声明支持 text + image 输入） |
| 密钥 | 存在 `$DSH_HOME/.credentials.yaml`，键名 `A_API_KEY` |

API Key 不在镜像里，装机后需在 `Settings → Models` 填一次。

### 6.5 工具集（模型可调）

dsh 侧：`bash`（含 `run_in_background`）、文件读写编辑、搜索 `web_search`/`web_fetch`、子智能体、任务列表等。

底座提供的命令（装在 `/usr/local/bin`，共 36 个脚本）：

| 命令 | 用途 |
|---|---|
| `hw` | CPU / 内存 / 主板 / PCI / 温度 / IOMMU / KVM 状态 |
| `scan` | 低优先级文件扫描（ionice 空闲 IO + 180 秒超时 + 200 行上限） |
| `net-status` `net-setup` `wifi-setup` | 网络诊断与配置 |
| `vm-new` `vm-install` `vm-start` `vm-stop` `vm-list` `vm-manage` `vm-vnc` | 客户机生命周期与远程桌面 |
| `mylinux-selftest` | 30+ 项自检（PASS/WARN/FAIL） |
| `base-upgrade` `base-rollback` | 换底座根 / 回滚，客户机不动 |
| `cap` | 特权硬件操作（UEFI 变量、MOK 等） |
| `svc` `proc` `log` `pkg` `disk` `netdiag` | 服务/进程/日志/包/磁盘/网络诊断 |

---

## 7. 客户机（KVM）

| 项 | 实现 |
|---|---|
| 虚拟化 | QEMU + KVM（`/dev/kvm` 可用，`nested=Y`） |
| 固件 | OVMF（`/usr/share/OVMF/OVMF_CODE_4M.fd`） |
| 磁盘 | qcow2，放在 `/var/lib/mylinux/vms/` |
| 控制台 | 底座物理屏幕永远归底座；客户机用 VNC / noVNC 看 |
| 默认 | **无本地显示**（`-display none`）、**无 VNC 密码** |
| 网络 | 默认 user 模式 NAT；可配 hostfwd |

装客户机的流程：`vm-install` 选 ISO → 自动建盘、起机、开 VNC → 用户从浏览器装完 → 之后 `vm-start <名字>`。

---

## 8. 构建系统

### 8.1 构建机 = 目标机

不套虚拟机、不用容器。底座本身就能编译自己（装 `debootstrap`/`xorriso`/`squashfs-tools`/`grub-*-bin` 等依赖即可）。

理由：同一块物理盘上开 VM 编译 = 多一层 IO 转发，代码一样、时间翻倍。
代价：构建期间机器被占满（本机 2 核，编译时 load 常年在 2 以上）。

### 8.2 两种构建

| | 全量 | 增量重建 |
|---|---|---|
| 命令 | `build.sh all` | `scripts/rebuild-from-iso.sh` |
| 做法 | bootstrap → kernel → customize → squashfs → initramfs → iso | 拆现有 ISO → 解 squashfs → 跑钩子 → 重压 → 重打 |
| 耗时 | **约 4 小时 10 分**（内核 3h34m 实测） | **3–5 分钟** |
| 需要 | 联网下载内核源码 + debootstrap | 一个现有 ISO |

### 8.3 24 个定制钩子

`chroot/*.sh` 按文件名排序执行，每步一个主题：

```
02-packages   03-branding   04-users      05-services   06-ai-dsh
07-net        08-dshproxy   09-aitools    10-capability 11-ascii-lint
12-menu       13-vm         14-tools      16-initrd     17-gui
18-dsh-patch  19-rollback   21-trim       22-freesearch 23-compaction
24-scan       25-vnc        26-netpersist 99-cleanup
```

`11-ascii-lint` 会在构建期检查 console 可见文本是否混进中文（VGA 字库没有中文字形，会变方块）。
`99-cleanup` 做瘦身：清 apt 缓存、重置 machine-id 与 SSH host key、删构建期钩子。

### 8.4 `build-kit/`（重装后的恢复手段）

因为重装会清空 sda5 和 `/home/demo/linux-base`，工作目录里带一套自包含备份：

```
build-kit/
  restore-build.cmd                     Windows 双击入口
  restore-build.py                      上传源码 + ISO → 装依赖 → 解包 → 增量重建
  pull-iso.py                           拉回产物并打印 sha256
  mylinux-source-YYYYMMDD-HHMM.tar.gz   完整源码（约 690 KB）
  dsh-linux-1.0-amd64-grub.iso            当前 ISO（重建的输入）
  SOURCE-MANIFEST.txt                   254 个文件的 sha256 前 16 位
```

**核心判断**：重装后要能「直接构建」，需要的只有**源码 + 一个现有 ISO**。
内核源码树不需要备份（只有改内核才要，那时本来就要联网重下）。

---

## 9. 实测数据

测试机：Lenovo 80TA / i5-6267U（2C/4T 2.9GHz）/ 3.6 GiB 内存 / ST500LM021 5400rpm HDD。

### 9.1 构建耗时（实测，同一台机器）

| 阶段 | 全量构建 | 增量重建 |
|---|---|---|
| bootstrap（debootstrap） | 5m36s | 不需要 |
| kernel（编译 + 4190 模块） | **3h34m** | 不需要 |
| customize（24 个钩子） | 12.5 分钟（750s） | 按钩子算：只跑 18 约 40 秒；跑 06（重装 dsh + pnpm）要 8–9 分钟 |
| 拆 ISO + 解 squashfs | 不需要 | 约 1m50s |
| mksquashfs（zstd, 块 1MiB） | 13.6 分钟（819s） | **1.5–2 分钟**（文件在内核 page cache 里，读得飞快） |
| initramfs | 3–4 秒 | 3–4 秒 |
| ISO（grub-mkrescue） | 34–35 秒 | 30–35 秒 |
| **合计** | **约 4 小时 10 分** | **3–5 分钟**（不含钩子 06）；含 06 则 15–20 分钟 |

> 增量重建能比全量快两个数量级，主要是因为 mksquashfs 面对的是刚解出来、还在缓存里的文件，
> 而不是 HDD 上冷读的 4 GB。这是 5400rpm 盘上的关键差异。

### 9.2 体积构成

| 项 | 体积 |
|---|---|
| ISO | 1.13 GiB |
| squashfs | 1095.8 MB |
| 其中内核模块（首启 trim 后） | 320 MB |
| 其中固件（首启 trim 后） | 160 MB |
| rootfs 解压后 | 约 4.1 GB |

模块体积是优化过的：早期 1252 MB 是因为保留了 DWARF 调试信息，
`make modules_install INSTALL_MOD_STRIP=1` 之后降到 472 MB（未压缩），
这直接把 ISO 从 2.34 GiB 拉到 1.18 GiB 量级（后续几次精简后当前为 1.13 GiB）。

### 9.3 引导

QEMU + SeaBIOS：从冷启动到 `mylinux login:` 约 **20–40 秒**（TCG 软件模拟，无 KVM）；
在真机（KVM 可用）上未做精确计时。**未验证**。

---

## 10. 已验证能力

下表只列「实际跑过并留下证据」的项。

| 能力 | 验证方式 | 结论 |
|---|---|---|
| ISO 引导（BIOS） | QEMU `-cdrom -boot d -nographic`，抓串口 | 到登录提示，0 panic |
| ISO 引导（UEFI） | QEMU + OVMF | 到登录提示 |
| 真机 UEFI 引导 | — | **未验证** |
| 装到硬盘 | 真机从 U 盘安装，检查分区表 | sda1–sda5 建好，systemd 起来 |
| U 盘写入正确性 | `dd` 后逐字节 sha256 比对 | 一致 |
| AI 控制面自启 | 装机后检查 `systemctl is-enabled/is-active` + HTTP 200 | 通过 |
| WiFi 持久化 | 重启后检查 `nmcli` 状态 | 自动连回，`autoconnect=yes` |
| 客户机 VNC | 浏览器打开 `:6080/vnc.html` | 无密码可看可操作 |
| 首启精简 | 读 `/var/lib/mylinux/trim-report.txt` | 模块 472M→320M，固件 356M→160M |
| 自检 | `mylinux-selftest` | PASS=30 / WARN=1 / FAIL=0 |
| 不误启其他系统 | 内置盘上放一个 Ubuntu ISO，从 U 盘启动 | 严格搜索生效，不会被劫持 |

---

## 11. 已知限制与缺陷

按影响排序，全部是「实际遇到或代码里确定存在」的，不是猜测。

| # | 问题 | 影响 | 现状 |
|---|---|---|---|
| 1 | 安装器默认重建 sda5 | 构建环境、客户机镜像、网络存档全丢 | 靠 `build-kit/` 恢复；未改成「默认保留」 |
| 2 | 内核源码树不备份 | 改内核要重跑全量（约 4 小时）+ 联网 | 设计如此（避免备份膨胀） |
| 3 | 无 Secure Boot 签名 | 开了 Secure Boot 的机器起不来 | 未做 |
| 4 | 控制面裸 HTTP、无 token | 同网段任何人都能操作这台机 | 明确的设计取舍（内网单人使用） |
| 5 | dsh 以 root 运行 | 模型被诱导可执行任意 root 命令 | 无沙箱；靠人设「执行边界」约束 |
| 6 | flash 模型服从度低 | 人设/规则会漏做，识图分类也不稳（实测 68/80 成功） | 用人设三层注入 + 正反例缓解 |
| 7 | 上游 dsh API 变动 | 第三方插件可能直接崩（实测 `dsh-live2d` 因 `installSettingsSection` 移除而不可用） | 装插件前查 peer 依赖 |
| 8 | 单网卡、构建依赖网络 | SFTP 大文件断流会**静默卡住**（paramiko 不报错） | 用断点续传脚本，判断进度要看远端文件大小 |
| 9 | 3.6 GiB 内存 | 开一台 2 GB 客户机后只剩约 240 MiB | 同时只能跑一台大客户机 |
| 10 | 5400rpm 机械盘 | 压缩/编译慢，IO 是全程瓶颈 | 无优化空间（硬件限制） |
| 11 | live 模式不持久 | 除网络配置外，重启全丢 | 只有 `mylinux-net-persist` 做了持久化 |
| 12 | 无图形桌面 | 本地只有文本控制台 | `DESKTOP=none`，有意为之 |
| 13 | 未上 git | 无 diff、无单文件回滚、无 CI | 用 tar 快照 + manifest 代替 |
| 14 | 增量重建不删「源 ISO 里已有、源码已删」的文件 | 旧文件会残留在新镜像里 | 需在钩子里显式 `rm` |
| 15 | 钩子 06 重装 dsh 会冲掉 vendor 插件 | 只跑部分钩子时插件消失（squashfs 少 60 MB） | 必须补跑 22/23 |

---

## 12. 安全模型（明确说明，不是免责声明）

这套系统的假设是：**单人在自己的局域网上使用一台物理机**。不在这个假设里的用法都不安全。

| 面 | 现状 | 风险 |
|---|---|---|
| 控制面 8080 | 裸 HTTP，token 校验在构建期被关闭 | 同网段任何人可直接操作（含 root bash） |
| SSH | `demo/demo` 密码 + 免密 sudo | 弱口令即 root |
| 客户机 VNC | 默认无密码、监听 0.0.0.0 | 同网段任何人可看可操作客户机 |
| dsh 运行身份 | root | 提示注入可直达 root（无沙箱隔离） |
| 数据 | 无加密 | 拿到盘即可读 |

如果要用在共享网络或公网上，至少需要：改 SSH 密码/换密钥、给 VNC 加密码、
把 8080 收到回环并加 TLS 反向代理、给 dsh 降权限。这些**当前都没做**。

---

## 13. 与常规发行版的差异

| 维度 | 常规发行版 | 本系统 |
|---|---|---|
| 安装介质 | 1–4 GB ISO，多语言 | 1.13 GiB 单文件，界面全英文 |
| 包管理 | 有源，可 `apt upgrade` | 无源；改包要重打 ISO |
| 内核 | 发行版维护的通用内核 | 自编 7.3.6，模块 4190 个，首启再按硬件裁 |
| 升级 | 包级 | 整根替换（`base-upgrade`）或重装 |
| 默认服务 | 一堆 | 极少：控制面 + 客户机 + 网络 |
| 图形 | 桌面 | 只有浏览器 |
| 目标用户 | 所有人 | 单人、自用、接受「坏了就重装」 |

---

## 14. 术语表

| 词 | 含义 |
|---|---|
| 底座 / base | 这套系统本身（相对「客户机」） |
| live | 从 U 盘运行、不写盘的临时环境（overlay 在内存里） |
| 客户机 / guest | 跑在底座上的 KVM 虚拟机 |
| 钩子 / hook | `chroot/*.sh`，构建期在 rootfs 里执行的一步定制 |
| 增量重建 | 从现有 ISO 解包改内容再打包，3–5 分钟 |
| 数据分区 | sda5，挂 `/var/lib/mylinux`，放客户机与构建区 |
| trim | 首启按实际硬件删除无用内核模块与固件 |
| preset | dsh 的「模式」（运维/诊断/精简/扩展），决定工具集与语气紧度 |
| persona | preset 里的 system prompt 段，本项目统一为同一角色 |

---

## 15. 相关文档

| 文件 | 内容 |
|---|---|
| [`STATUS.md`](STATUS.md) | 当前状态、产物指纹、已知问题、下一步 |
| [`CHANGELOG.md`](CHANGELOG.md) | 逐条改动与根因（含大量踩坑记录） |
| [`BUILD-KIT.md`](BUILD-KIT.md) | 重装后恢复构建的完整流程 |
| [`../README.md`](../README.md) | 快速上手、目录结构、故障对照 |
| [`../AGENTS.md`](../AGENTS.md) | 43 条硬约束（每条都对应一次真实故障） |
| [`../prompts/`](../prompts/) | 人设的聊天 AI 版（可贴进 ChatGPT / Claude） |
