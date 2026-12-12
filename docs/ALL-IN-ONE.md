# DSH Linux —— 文档合集

> 六份说明文档按阅读顺序合成一份。合并版里的相对链接不可点。
> 生成时间 **2026-12-12 21:18**　版本 ISO `7dee7b97…`（1.13 GiB，卷标 `DSHLINUX`）

| # | 部分 | 原文 |
|---|---|---|
| 1 | 系统说明（客观版） | `docs/SYSTEM.md` |
| 2 | 当前状态 | `docs/STATUS.md` |
| 3 | 构建环境恢复 | `docs/BUILD-KIT.md` |
| 4 | 快速上手 | `README.md` |
| 5 | 项目硬约束（46 条） | `AGENTS.md` |
| 6 | 人设的聊天 AI 版 | `prompts/README.md` |

**未收录**：`docs/CHANGELOG.md`（改动史，单独查）。

---

# 第一部分 · 系统说明（客观版）

> 原文 `docs/SYSTEM.md`　·　它实际是什么：组成、启动链、实测数据、15 条缺陷

> **文档定位**：本文描述「这套系统实际是什么」，不含规划与愿景。
> 当前状态看 [STATUS.md](STATUS.md)，改动历史看 [CHANGELOG.md](CHANGELOG.md)，怎么用看 [../README.md](../README.md)。
>
> **数据来源**：所有数字要么取自构建产物本身，要么是记录在 CHANGELOG 里的实测值，
> 无法复核的一律标注「未验证」。截至 **2026-12-07**。

---

### 1. 一句话定义

一个**单文件 ISO 交付、无图形桌面、预装 AI 控制面**的 x86_64 Linux 底座系统：
自己编译内核、自己维护 rootfs、自己写 live 引导脚本和安装器，
目标场景是「一台机器只装它，其余操作系统以 KVM 客户机形式跑在它上面，通过浏览器操作」。

#### 它不是什么

| 不是 | 说明 |
|---|---|
| 通用发行版 | 没有软件源订阅、没有包更新通道、没有社区支持；改一个包就要重打 ISO |
| 桌面系统 | `DESKTOP=none`，本地只有文本控制台；图形界面只有浏览器（访问 AI 控制面）和客户机 VNC |
| 多用户系统 | 单用户设计：`demo/demo` 免密 sudo，dsh 以 root 运行 |
| 面向公网 | 控制面裸 HTTP、无 token 校验、客户机 VNC 默认无密码（见 §12） |
| 生产级方案 | 改内核要 4 小时全量构建、无 CI、无自动化回归；单人维护的技术验证品 |

---

### 2. 交付物

| 项 | 值 | 来源 |
|---|---|---|
| 文件 | `out/dsh-linux-1.0-amd64-grub.iso` | 构建产物 |
| 大小 | **1,208,205,312 字节（1.13 GiB）** | 文件系统实测 |
| 卷标 | `DSHLINUX` | ISO9660 主卷描述符 |
| sha256 | `7dee7b9797756ae225e6c36bb279b2f9f5ac17fbee3cbb16bbc9dc4bebbfb99e` | 本地计算 |
| 引导 | BIOS + UEFI（GRUB 2.06，双路） | grub-mkrescue 产物 |

#### ISO 内部结构（实测体积）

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

### 3. 启动链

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

#### 3.1 介质搜索为什么是「三轮」

`live/init` 只认自己的介质，顺序写死在代码里：

| 轮次 | 判据 | 说明 |
|---|---|---|
| 1 | 精确路径 `/live/filesystem.squashfs` | 扫所有块设备 |
| 2 | 卷标 `DSHLINUX` | 通过 `/dev/disk/by-label` |
| 3 | 显式 `from=` 参数 | **只有这时**才允许 wildcard `*.squashfs` 和「分区里的 `*.iso`」兜底 |

这是修 bug 修出来的：早期版本第 3 轮无条件兜底，结果在机器内置盘的某个分区上
发现一个 `ubuntu-*.iso`，loop 挂载后找到它的 `casper/` squashfs，
**从 U 盘启动却进了 Ubuntu**。现在 GRUB 所有菜单项都传 `from=LABEL=MYLINUX` 做双保险。

#### 3.2 启动失败的行为

找不到介质、squashfs 挂载失败、overlay 失败、新根没有 `/sbin/init` —— 任何一种都会进 `rescue()`：
把块设备列表打到 `/dev/kmsg`（物理屏幕可见），然后 `while :; do sh -i </dev/console; sleep 5; done`。
PID 1 永不退出，所以不会 kernel panic，最差是停在救援 shell。

#### 3.3 GRUB 菜单（5 项）

```
DSH Linux 1.0 - Start (headless base)          # 正常启动
DSH Linux 1.0 - Verbose / diagnostic           # ignore_loglevel
DSH Linux 1.0 - Safe mode (nomodeset)          # 显卡问题兜底
DSH Linux 1.0 - Debug (shell before switch_root)# switch_root 前的 shell
Boot from local disk                          # 从硬盘启动
```

菜单强制显示 15 秒（`timeout_style=menu`），并同时输出到 VGA 和串口 115200。

---

### 4. 磁盘布局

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

### 5. 运行时架构

#### 5.1 进程与服务

| 组件 | 形态 | 说明 |
|---|---|---|
| `mylinux-menu` | tty1 前台常驻 | 纯 bash 文本菜单，无 ncurses；选项 7 进 shell |
| `dsh-web` | systemd 服务 | `User=root`，`WorkingDirectory=/root`，`Restart=on-failure` |
| `mylinux-net-restore` | oneshot | 开 NetworkManager 之前把网络配置灌回 |
| `mylinux-firstboot-trim` | oneshot，仅首启 | 按实际硬件删无用模块和固件 |
| `NetworkManager` | 常驻 | 网络 |
| QEMU 客户机 | 按需 | 每台一个 `qemu-system-x86_64` 进程 |

#### 5.2 端口与暴露面

| 端口 | 绑定 | 内容 | 认证 |
|---|---|---|---|
| 8080/tcp | 局域网 IP | dsh Web 控制面 | **无**（token 校验被构建期补丁关闭） |
| 6080/tcp | 0.0.0.0 | noVNC（客户机桌面） | 默认无密码 |
| 5900+/tcp | 0.0.0.0 | 客户机 VNC 直连 | 默认无密码 |
| 22/tcp | 局域网 IP | sshd | 密码 `demo/demo` |

#### 5.3 用户与权限

- `root` 锁定密码，用 sudo；dsh 本身以 root 运行（要操作硬件和客户机）。
- `demo/demo` 带免密 sudo（`NOPASSWD`），是本地控制台和 SSH 的入口。
- live 环境同样自动登录 `demo`。

---

### 6. AI 控制面

#### 6.1 组成

| 项 | 值 |
|---|---|
| 运行时 | DeepSeek Harness（dsh）**0.2.2-rc.5** |
| Node | **24.22.3**（`/opt/nodejs`，随镜像分发） |
| 路径 | 应用 `/opt/dsh`，数据 `DSH_HOME=/var/lib/dsh/.dsh` |
| 绑定 | 直接监听 `局域网IP:8080`，**无 nginx 反向代理** |
| profile bundles | `dsh-base` / `dsh-web-app` / `dsh-free-search` / `dsh-compaction-vcc` |

为什么不用 nginx：token 校验补丁关闭后，代理层只会引入 303/401 循环。
代价是控制面是裸 HTTP，也没有 TLS。

#### 6.2 内置插件

| 插件 | 作用 | 备注 |
|---|---|---|
| `dsh-free-search` 0.9.95 | 免 API key 的多引擎搜索 | 默认引擎 `keenable`，回退 `anysearch → exa → tavily`；42 个引擎可选，只开 4 个 |
| `dsh-compaction-vcc` | 确定性上下文压缩 + 跨会话记忆 | 装在每个 preset 的隔离 `compaction` 组里 |

#### 6.3 人设注入的四个位置（实测）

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

#### 6.4 模型路由

| 项 | 值 |
|---|---|
| provider id | `a`（`openai-completions` 兼容协议） |
| baseURL | `http://YOUR_RELAY_HOST:20931/v1` |
| model | `cn:deepseek-v4.1-flash`（声明支持 text + image 输入） |
| 密钥 | 存在 `$DSH_HOME/.credentials.yaml`，键名 `A_API_KEY` |

API Key 不在镜像里，装机后需在 `Settings → Models` 填一次。

#### 6.5 工具集（模型可调）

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

### 7. 客户机（KVM）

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

### 8. 构建系统

#### 8.1 构建机 = 目标机

不套虚拟机、不用容器。底座本身就能编译自己（装 `debootstrap`/`xorriso`/`squashfs-tools`/`grub-*-bin` 等依赖即可）。

理由：同一块物理盘上开 VM 编译 = 多一层 IO 转发，代码一样、时间翻倍。
代价：构建期间机器被占满（本机 2 核，编译时 load 常年在 2 以上）。

#### 8.2 两种构建

| | 全量 | 增量重建 |
|---|---|---|
| 命令 | `build.sh all` | `scripts/rebuild-from-iso.sh` |
| 做法 | bootstrap → kernel → customize → squashfs → initramfs → iso | 拆现有 ISO → 解 squashfs → 跑钩子 → 重压 → 重打 |
| 耗时 | **约 4 小时 10 分**（内核 3h34m 实测） | **3–5 分钟** |
| 需要 | 联网下载内核源码 + debootstrap | 一个现有 ISO |

#### 8.3 24 个定制钩子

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

#### 8.4 `build-kit/`（重装后的恢复手段）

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

### 9. 实测数据

测试机：Lenovo 80TA / i5-6267U（2C/4T 2.9GHz）/ 3.6 GiB 内存 / ST500LM021 5400rpm HDD。

#### 9.1 构建耗时（实测，同一台机器）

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

#### 9.2 体积构成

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

#### 9.3 引导

QEMU + SeaBIOS：从冷启动到 `mylinux login:` 约 **20–40 秒**（TCG 软件模拟，无 KVM）；
在真机（KVM 可用）上未做精确计时。**未验证**。

---

### 10. 已验证能力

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

### 11. 已知限制与缺陷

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

### 12. 安全模型（明确说明，不是免责声明）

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

### 13. 与常规发行版的差异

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

### 14. 术语表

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

### 15. 相关文档

| 文件 | 内容 |
|---|---|
| [`STATUS.md`](STATUS.md) | 当前状态、产物指纹、已知问题、下一步 |
| [`CHANGELOG.md`](CHANGELOG.md) | 逐条改动与根因（含大量踩坑记录） |
| [`BUILD-KIT.md`](BUILD-KIT.md) | 重装后恢复构建的完整流程 |
| [`../README.md`](../README.md) | 快速上手、目录结构、故障对照 |
| [`../AGENTS.md`](../AGENTS.md) | 43 条硬约束（每条都对应一次真实故障） |
| [`../prompts/`](../prompts/) | 人设的聊天 AI 版（可贴进 ChatGPT / Claude） |

---

# 第二部分 · 当前状态

> 原文 `docs/STATUS.md`　·　产物指纹、已验证/未验证、已知问题、下一步

> 本文档只写**现在是什么样**。历史看 [CHANGELOG.md](CHANGELOG.md)，规则看 [../AGENTS.md](../AGENTS.md)。
>
> 最后更新：**2026-12-12 19:55**

---

> 仓库：**https://github.com/weimourenvip/mylinux-base**（public，MIT，CI 绿）

### 1. 这是什么

一个**无头 Linux 底座系统**：自编内核 + 二改 Debian rootfs + 自写 live init + 内置 AI 控制面（DSH Web）。
其它操作系统以**隐身 KVM 客户机**的方式跑在它上面，通过浏览器看桌面。

#### 1.1 当前形态

| 层 | 内容 |
|---|---|
| 内核 | 自编 **7.3.6**（Debian 官方 config 为基底）→ **4190 个模块**，`INSTALL_MOD_STRIP=1` 去掉 DWARF |
| 根文件系统 | Debian 12 bookworm，无桌面，约 **4.1 GB** 未压缩 |
| live 启动 | 自写 `live/init`：**三轮严格介质搜索** → squashfs → overlay(tmpfs) → switch_root |
| 引导 | GRUB（BIOS + UEFI 双路），卷标 `DSHLINUX` |
| AI 控制面 | dsh **0.2.2-rc.5** + Node **24.22.3**，**直绑 LAN:8080**（无 nginx） |
| 人格 | 单一身份「柚子」，三层注入（preset → `$DSH_HOME/AGENTS.md` → 目录级） |
| 客户机 | QEMU/KVM + OVMF，VNC 默认**无密码**，noVNC 浏览器直看 |
| 安装器 | 自带 TUI：GPT 分区 → rsync → grub-install，支持 `--answers` 全自动 |

#### 1.2 产物

| 项 | 值 |
|---|---|
| 文件 | `out/dsh-linux-1.0-amd64-grub.iso` |
| 大小 | **1,208,205,312 字节（1.13 GiB）** |
| 卷标 | `DSHLINUX` |
| sha256 | `7dee7b9797756ae225e6c36bb279b2f9f5ac17fbee3cbb16bbc9dc4bebbfb99e` |

**唯一交付格式 = 这一个 ISO。** 不给多文件，不让用户手动拼装。

#### 1.3 磁盘布局

```
sda1  512M  DSH-EFI    vfat   /boot/efi
sda2    2M  MYLINUX-BIOS          (BIOS boot)
sda3    4G  DSH-SWAP    swap
sda4   30G  DSH-BASE    ext4   /
sda5  剩余  DSH-DATA    ext4   /var/lib/mylinux   ← 客户机镜像 / 构建区 / 网络配置
```

---

### 2. 硬约束（每条都踩过）

#### 2.1 控制台只能 ASCII

VGA 文本模式字库没有中文字形，中文一律显示成方块。
中文只允许出现在：`docs/`、代码注释、Web 界面、人设文件。

#### 2.2 改完脚本立刻 `bash -n`

真实故障里至少 3 个是引号/展开问题：JS `replace()` 的 `$&`、远端 heredoc 里的 `$var` 被提前展开、`$VAR_` 被当成变量名。

#### 2.3 **任何服务都不许往 `/dev/console` 写东西**（今天新增）

`mylinux-menu` 常驻 tty1。后面启动的服务如果往控制台写，就会和菜单**互相覆盖**，看起来像"乱码"。

已修的两次：
- `mylinux-firstboot-trim.service`：`StandardOutput=journal+console` → `journal`
- `dsh-web-run`：无条件 `> /dev/console` → 先 `pgrep -f mylinux-menu`，有菜单就只进 journal

**新加服务默认用 `StandardOutput=journal`。**

#### 2.4 长命令不许写成阻塞循环

模型侧规则（见人设「长命令纪律」）：单次前台命令 **≤10 秒**，更长的用 `run_in_background: true`。
反面教材：`for i in $(seq 1 20); do ...; sleep 25; done` —— 500 秒零输出，界面看着就是卡死。

#### 2.5 内核配置：依赖是 `=m` 的子项无法 `=y`

`olddefconfig` 会静默降级，initramfs 因此缺模块。

#### 2.6 FAT 挂载必须显式 `iocharset=utf8`

`mount -t vfat` 默认 `iocharset=ascii`，而 `nls_ascii` 是模块，initramfs 里没有 → 挂载失败。
正确写法：`-o ro,iocharset=utf8,codepage=437`。

#### 2.7 initramfs 里判 `/sbin/init` 要接受软链

`[ -L ]` 或 `[ -x ]` 都要判，否则误报「no /sbin/init」。

#### 2.8 PID 1 绝不能退出

`rescue()` 必须是 `while :; do sh -i </dev/console; sleep 5; done`，否则内核 panic。

#### 2.9 squashfs：内核侧要 xattr，构建侧可 `-no-xattrs`

`CONFIG_SQUASHFS_XATTR=y` 必须开，否则 file capability 降级。

#### 2.10 **mksquashfs 必须带 `-b 1M`**（今天新增）

漏了这个参数，squashfs 会大 **70 MB**（1.15G → 1.22G）。
完整参数：`-comp zstd -Xcompression-level 3 -b 1M -noappend -no-progress -processors 4 -no-xattrs -e proc -e sys -e dev -e run -e tmp`。

#### 2.11 **重装会清空 sda5**（今天反复踩）

安装器会重建 `DSH-DATA`，里面所有东西全丢：
构建树、源 ISO、客户机镜像、`/home/demo/linux-base`。

**对策**：用 [BUILD-KIT.md](BUILD-KIT.md) 里那套本地备份，重装后 3-4 分钟恢复。

#### 2.12 live 模式不持久（已缓解）

live 的 `/` 是 overlay(tmpfs)，重启全丢。网络配置已通过 `mylinux-net-persist` 存到 `/var/lib/mylinux/network/` 并开机自动恢复；
其它改动仍然不持久。

---

### 3. 构建

#### 3.1 构建机 = 目标机（原生跑，不套 VM）

| 项 | 值 |
|---|---|
| 构建机 | `192.168.0.100`（Lenovo 80TA，i5-6267U，3.6G RAM，5400rpm HDD） |
| 账号 | `demo/demo`，免密 sudo |
| 项目目录 | `/home/demo/linux-base` |
| 工作区 | `/var/lib/mylinux/build`（410 G 可用） |

#### 3.2 两种构建

| | 增量重建 | 全量构建 |
|---|---|---|
| 改什么 | 脚本 / 人设 / 插件 / 钩子 | 内核 / 软件包 / 基础系统 |
| 命令 | `bash scripts/rebuild-from-iso.sh` | `bash build.sh all` |
| 耗时 | **3–4 分钟** | **4–6 小时**（内核 3–5h） |
| 输入 | 一个现有 ISO | 无（要联网装 bootstrap + 下内核源码） |

#### 3.3 依赖

```bash
sudo apt update     # 不 update 会报 no installation candidate
sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin \
  grub-efi-amd64-bin grub-efi-ia32-bin mtools dosfstools gdisk parted \
  rsync cpio xz-utils zstd bc flex bison libssl-dev libelf-dev build-essential git
```

#### 3.4 钩子链（`chroot/`，24 个）

```
02-packages -> 03-branding -> 04-users -> 05-services -> 06-ai-dsh -> 07-net
-> 08-dshproxy -> 09-aitools -> 10-capability -> 11-ascii-lint -> 12-menu
-> 13-vm -> 14-tools -> 16-initrd -> 17-gui -> 18-dsh-patch -> 19-rollback
-> 21-trim -> 22-freesearch -> 23-compaction -> 24-scan -> 25-vnc
-> 26-netpersist -> 99-cleanup
```

#### 3.5 只跑部分钩子

```bash
sudo systemd-run --unit=rb --collect \
  --setenv=WORKDIR=/var/lib/mylinux/build "--setenv=HOOKS_ONLY=18 21 22" \
  /bin/bash /home/demo/linux-base/scripts/rebuild-from-iso.sh
```

⚠️ `--setenv` 的值含空格**必须整体加引号**，否则 systemd-run 会把 `21` 当成可执行文件。

#### 3.6 硬件与性能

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

### 4. 烧盘与装机

#### 4.1 烧盘（在构建机上，USB 插在 `.100`）

```bash
sudo dd if=/var/lib/mylinux/build/out/dsh-linux-1.0-amd64-grub.iso \
        of=/dev/sdb bs=4M conv=fsync status=progress
sync
# 逐字节校验
N=$(stat -c %s ISO); head -c $N /dev/sdb | sha256sum
```

**烧之前必须确认**：`lsblk -dno TRAN $DEV` = usb，`RM` = 1，且不是系统盘。

#### 4.2 装机后一次跑完

```bash
net-status              # 网络
sudo mylinux-selftest   # 全项自检 PASS/WARN/FAIL
curl -s -o /dev/null -w "%{http_code}\n" http://<本机IP>:8080/   # 期望 200
```

#### 4.3 登录

底座 tty1 常驻菜单（`mylinux-menu`，ASCII）。选项 7 = shell，`Ctrl+Alt+F2` 是干净的 tty2。
账号 `demo/demo`，root 锁定，用 `sudo`。

---

### 5. AI 工具清单（`/usr/local/bin`）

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

### 6. 已验证 / 未验证

#### 6.1 已验证（真机 + QEMU）

| 项 | 证据 |
|---|---|
| ISO 可引导（BIOS） | QEMU 跑到 `DSH Linux 1.0 mylinux ttyS0` + `mylinux login:`，0 panic |
| USB 写入正确 | `dd` 后逐字节 sha256 与 ISO 一致 |
| 卷标 | `DSHLINUX`（改前一直是 `ISOIMAGE`） |
| 安装到硬盘 | sda1-5 建好，sda4 `/`、sda5 `/var/lib/mylinux` |
| dsh 自动启动 | 装机后 `dsh-web` active，`http://<ip>:8080/` 返回 200 |
| WiFi 持久化 | 重启后自动连回，`autoconnect=yes`，无需重设 |
| 客户机 VNC | 浏览器 `:6080/vnc.html` 无密码直看 |
| 不误启别的系统 | 严格介质搜索后只认 `DSHLINUX` 卷标 + `/live/filesystem.squashfs` |

#### 6.2 未验证 / 待验

- 真实 UEFI 机器启动（只测过 QEMU 的 OVMF）
- 无线网卡在 live 环境的最坏情况（物理开关 / 驱动缺失）
- 长时间运行稳定性（>24h）
- 客户机 GPU 直通

---

### 7. 已知问题

| # | 问题 | 影响 |
|---|---|---|
| 1 | 重装清空 `sda5` | 构建树 / 客户机 / 源码全丢 → 用 build-kit 恢复 |
| 2 | 没有内核源码树备份 | 改内核要 4-6 小时全量（可接受，本来就是重活） |
| 3 | ISO 1.13 GiB | 已在 strip 后降下来（squashfs 占 1.07 GB），未再优化 |
| 4 | 首启 trim 只跑一次 | `.trim-done` 标记，想重跑要手动删 |
| 5 | 旧会话不吃新人设 | 人设在会话启动时注入，改完必须开新会话 |

---

### 8. 下一步

1. 真机 UEFI 启动验证
2. 人设语气在真机上多轮观察（猫味配额是否合适）
3. 头像 / 表情包插件调研结论落地（`dsh-avatar-plus` + `dsh-meme`，见 CHANGELOG）
4. 开源前：README 完善、从零复现验证、git 化

**不要**在没有实测数据的情况下重构架构。

---

# 第三部分 · 构建环境恢复

> 原文 `docs/BUILD-KIT.md`　·　重装后怎么在几分钟内把构建能力拿回来

> 解决一个问题：**底座机每重装一次，构建环境就没了。**

---

### 1. 为什么会丢

安装器会重建 `DSH-DATA`（sda5），所以这些全清空：

| 路径 | 内容 |
|---|---|
| `/var/lib/mylinux/build` | 构建树（rebuild/rootfs + iso 目录树） |
| `/var/lib/mylinux/iso` | 下载的 ISO、autoinstall seed |
| `/var/lib/mylinux/vms` | 客户机镜像 |
| `/home/demo/linux-base` | 项目源码（在 sda4，也跟着重装没了） |
| 构建依赖 | `xorriso` / `mtools` / `grub-*-bin`（apt 装的，也重来） |

---

### 2. 备份只需要两样

> **重装后要"直接构建"，需要的只有 源码 + 一个现有 ISO。**

内核源码树（6–10 G）**不用备份** —— 只有改内核的全量构建才需要，而那本来就要联网重新下载。

增量重建的做法是「拆现有 ISO → 解 squashfs → 跑钩子 → 重压 → 重打」，全程不需要更早的构建产物。

---

### 3. build-kit 里有什么

```
E:\e\wwwroot\linux底座系统\build-kit\
  restore-build.cmd                     Windows 双击入口（菜单）
  restore-build.py                      核心脚本
  pull-iso.py                           把新 ISO 拉回本地
  README.md                             速查
  mylinux-source-YYYYMMDD-HHMM.tar.gz   完整源码
  dsh-linux-1.0-amd64-grub.iso            当前 ISO（**重建的输入**）
  SOURCE-MANIFEST.txt                   每个文件的 sha256 前16位 + 大小
  ──────────────────────────────────
  合计约 1.13 GiB
```

---

### 4. 重装后怎么用

```
1. 装好底座（U 盘或远程）
2. ping 192.168.0.100          # 确认 SSH 可达
3. 进 build-kit 双击 restore-build.cmd → 选 1
4. 等 3-4 分钟
5. python pull-iso.py          # 拉回新 ISO
```

命令行等价：

```bash
python restore-build.py            # 增量重建
python restore-build.py --check    # 只查连通性和依赖
python restore-build.py --full     # 全量构建（4-6h）
python pull-iso.py                 # 拉取产物
```

`restore-build.py` 自动做这些：

1. SFTP 上传源码 → `/tmp/mylinux-src.tgz`
2. SFTP 上传 ISO → `/tmp/mylinux-src.iso`（增量模式）
3. `apt-get update` + 装构建依赖（**必须先 update**）
4. 解包到 `/home/demo/linux-base`
5. ISO 放到 `/var/lib/mylinux/build/out/`
6. 起 systemd unit 跑 `rebuild-from-iso.sh`，每 20 秒报阶段
7. 打印成品 sha256 + 大小

---

### 5. 环境变量覆盖

```bash
MYLINUX_HOST=192.168.0.101 MYLINUX_USER=demo MYLINUX_PASS=demo python restore-build.py
```

默认 `demo@192.168.0.100` / `demo`。

---

### 6. 六个坑（都踩过）

| # | 坑 | 后果 | 对策 |
|---|---|---|---|
| 1 | 重装清空 sda5 | 构建树/ISO/客户机全没 | 就是这个 kit 存在的理由 |
| 2 | 重装后没 `apt-get update` | 报 `Package xorriso has no installation candidate` | 脚本已内置 update |
| 3 | 路由器下发失效 DNS（如 `192.168.1.1`） | 每次解析先等超时，apt 慢到像卡死 | 检查 `/etc/resolv.conf`；给 WiFi profile 指定固定 DNS |
| 4 | `--setenv` 值含空格没加引号 | systemd-run 把 `21` 当可执行文件 | `"--setenv=HOOKS_ONLY=18 21 22"` |
| 5 | mksquashfs 漏 `-b 1M` | squashfs 大 70 MB | 脚本已固定参数 |
| 6 | 重建期间又去装系统 | 正在用的 rootfs 被清 | 别同时干这两件事 |

---

### 7. 顺带说明：为什么不用 git

目前靠 tar 快照 + manifest，能用但不理想：看不到 diff、没法回滚单个文件、没有 commit 说明。

**建议后续 `git init`**，快照作为"额外保险"保留。

---

### 8. 验证记录

```
$ python restore-build.py --check
== DSH Linux build-kit ==
  source : mylinux-source-20261205-1040.tar.gz
  ISO    : dsh-linux-1.0-amd64-grub.iso
  target : demo@192.168.0.100
  remote : mylinux / DSH Linux 1.0 (base) / 1000
  disks  : loop0 2.7G  sda 465.8G sata
check mode: connectivity OK, nothing changed
```

---

# 第四部分 · 快速上手

> 原文 `README.md`　·　目录结构、两条构建路径、故障对照表、命名说明

[![lint](https://github.com/weimourenvip/mylinux-base/actions/workflows/lint.yml/badge.svg)](https://github.com/weimourenvip/mylinux-base/actions/workflows/lint.yml)

**一个单文件 ISO 交付、无图形桌面、预装 AI 控制面的 x86_64 Linux 底座系统。**

自己编内核（7.3.6 / 4190 模块）、二改 Debian 12 rootfs、自写 live 引导脚本和 TUI 安装器。
产物是一个 `dd` 到 U 盘就能装机的混合 ISO（BIOS + UEFI 双启），
其它操作系统以 **KVM 客户机**形式跑在它上面，通过浏览器操作。

| | |
|---|---|
| ISO | `dsh-linux-1.0-amd64-grub.iso` · **1.13 GiB** · 卷标 `DSHLINUX` |
| sha256 | `7dee7b9797756ae225e6c36bb279b2f9f5ac17fbee3cbb16bbc9dc4bebbfb99e` |
| 内核 | 7.3.6，Debian 官方 config 为基底，`INSTALL_MOD_STRIP=1` |
| AI 控制面 | DeepSeek Harness 0.2.2-rc.5 + Node 24.22.3，直绑 LAN:8080 |

不依赖 live-build、不依赖 Calamares。内核配置、initramfs、GRUB 菜单、安装逻辑全在这个仓库里，可读可改。

---

### 1. 它是什么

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

### 2. 它不是什么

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

### 3. 快速开始

#### 3.1 你需要一台 Linux 机器来构建

构建机 = 目标机：底座自己就能编自己，不套虚拟机、不用容器。

```bash
# Debian 12 / Ubuntu 22.04+
sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin \
  grub-efi-amd64-bin grub-efi-ia32-bin mtools dosfstools gdisk parted \
  rsync cpio xz-utils zstd bc flex bison libssl-dev libelf-dev \
  build-essential git
```

#### 3.2 构建 ISO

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

#### 3.3 写 U 盘

```bash
lsblk -d -o NAME,SIZE,TRAN,RM    # 先确认哪块是 U 盘：TRAN=usb、RM=1、不是系统盘
sudo dd if=<ISO> of=/dev/sdX bs=4M conv=fsync status=progress && sync
# 校验（把 ISO 的字节数和 U 盘前 N 字节比对）
```

#### 3.4 装机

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

#### 3.5 第一次启动

装完重启 → 自动登录 `demo` → 文本菜单 → 浏览器打开 `http://<机器IP>:8080/`。

AI 的 API Key 不在镜像里，首次需要在界面里 `Settings → Models` 填一次。

---

### 4. 架构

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

### 5. 构建

#### 5.1 两条路径，别混

| | 增量重建 | 全量构建 |
|---|---|---|
| 改什么 | 脚本 / 人设 / 插件 / 钩子 / AGENTS.md | 内核 / 软件包 / 基础系统 |
| 命令 | `bash scripts/rebuild-from-iso.sh` | `bash build.sh all` |
| 耗时 | **3-4 分钟** | **4-6 小时**（内核 3-5h） |
| 输入 | 一个现有 ISO | 无（联网装 bootstrap + 下内核源码） |

#### 5.2 日常：增量重建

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

#### 5.3 改内核：全量

```bash
sudo -E bash -c "export WORKDIR=/var/lib/mylinux/build ISO_BOOTLOADER=grub; bash build.sh all"
```

分阶段：

```bash
bash build.sh check | bootstrap | kernel | customize | squashfs | initramfs | iso | status
```

#### 5.4 试机与写盘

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

#### 5.5 装到硬盘

从 U 盘启动 → GRUB → 选 Start → live 里：

```bash
sudo bash /run/live/medium/installer/install.sh
# 全自动：
sudo bash /run/live/medium/installer/install.sh --answers /path/answers.conf --yes
```

`answers.conf` 支持：`TARGET_DISK / FORCE / KEEP_DATA / CONFIRM / HOSTNAME / BOOT_MODE / ESP_MB / SWAP_MB / BASE_MB / DATA_MB`。

---

---

### 6. 三个关键机制（改东西前先看这里）

#### 6.1 内核：把启动链全部编成内建

`kernel/config-fragment` 做了一件事：让 `loop / squashfs / overlay / iso9660 / usb-storage / ahci / virtio`
全部 `=y`。好处是 **initramfs 里一个 `.ko` 都不用带**，`initrd.img` 只有 busybox + init（约 1MB），
启动快、没有"initramfs 阶段找不到模块"这类玄学故障。其余硬件驱动照常走模块，装进 rootfs 的
`/lib/modules/$KERNEL_VERSION`，装到硬盘后由 `update-initramfs` 正常处理。

改了片段之后：

```bash
sudo -E bash build.sh kernel && sudo -E bash build.sh squashfs && sudo -E bash build.sh iso
```

（内核版本在 `config.env` 的 `KERNEL_VERSION`，默认 6.12.9；换版本号会自动去 kernel.org 取对应 tar.xz。）

#### 6.2 live init：`live/init`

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

#### 6.3 安装器：`installer/install.sh`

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

### 7. 定制速查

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

### 8. 仓库结构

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

### 9. 常见故障对照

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

### 10. 开发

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

### 11. 已知限制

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

### 12. 文档

| 想知道 | 看 |
|---|---|
| **这套系统到底是什么**（客观版，含缺陷） | [`docs/SYSTEM.md`](docs/SYSTEM.md) |
| 当前状态、产物指纹、待办 | [`docs/STATUS.md`](docs/STATUS.md) |
| 改过什么、为什么、根因 | [`docs/CHANGELOG.md`](docs/CHANGELOG.md) |
| 重装后怎么恢复构建环境 | [`docs/BUILD-KIT.md`](docs/BUILD-KIT.md) |
| 给 AI 协作的 45 条硬约束 | [`AGENTS.md`](AGENTS.md) |
| 人设（聊天 AI 版） | [`prompts/`](prompts/) |

---

### 13. 路线图

**近期**

1. 真机 UEFI 与 Secure Boot 签名验证
2. 安装器支持「保留数据分区」开关（现在必重建）
3. dsh 降权运行 + 控制面加 TLS（当前为了单人内网便利牺牲了这些）

**已放弃**

- 桌宠 / 头像 / 表情包等表现层插件：装过又全撤了（体积、权限、维护成本都不划算）
- nginx 反向代理层：直连更稳定

---

### 命名说明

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

### 14. 许可证

本仓库代码为 [MIT](LICENSE)。

`vendor/` 下的第三方插件随仓库分发，各自保留原许可：

| 包 | 版本 | 许可 |
|---|---|---|
| `dsh-free-search` | 0.9.95 | MIT |
| `dsh-compaction-vcc` | 0.7.4 | MIT（原作者 TsFreddie，Tingfeng 维护的 fork） |

---

# 第五部分 · 项目硬约束（46 条）

> 原文 `AGENTS.md`　·　每条都对应一次真实故障

> **这是规则，不是状态。** 状态看 [docs/STATUS.md](docs/STATUS.md)，历史看 [docs/CHANGELOG.md](docs/CHANGELOG.md)。
> 上下文被压缩过、你什么都不记得，就**先把这份文件读完**再动手。

---

### 0. 铁律（不可协商）

1. **交付格式永远是单个 ISO**：`out/dsh-linux-1.0-amd64-grub.iso` + sha256。不给多文件、不让用户手动拼装。
2. **所有 console 可见文本必须是 ASCII**。中文只允许出现在 docs/、代码注释、Web 界面、人设文件。
3. **改完脚本立刻 `bash -n`**；改完 YAML 立刻 `dsh --profile web --dump-config`。没有例外。
4. **构建完成后，先把 ISO 拉到本机 out/，再开始实装/测试。** 顺序不许颠倒。
   - 拉取 → 校验 sha256（本地算 vs 远端 sha256sum）→ 一致才继续
   - 报告里必须给出路径 + 大小 + sha256

---

### 0.5 遇到不确定时的处理顺序（硬规则）

```
1. 联网查      —— GitHub 优先：README / CHANGELOG / 对应版本源码 / issue。官方文档次之
2. 查本地代码  —— 已安装的实际文件、内核源码、配置，比记忆可靠
3. 瞎猜        —— 只在前两条都失败时用，且必须标注「未验证，靠推断」并给验证命令
```

**绝不允许**：凭印象说"这个包不支持 / 这个参数无效 / 这样更快"。要么给依据（文件路径+行号、文档链接、实测输出），要么标未验证。

#### 本项目里"猜"造成的真实损失

| 猜了什么 | 实际 | 代价 |
|---|---|---|
| ISO 超 2GiB 老 BIOS 读不了 → 据此改架构 | GRUB 走 EDD 64 位 LBA 通常没问题 | 白折腾一轮 |
| firmware-linux 包含无线固件 | 是 meta 包，iwlwifi 要单独装 | 镜像 0 个无线固件 |
| nginx 的 if 块可以写带 URI 的 proxy_pass | 明确不允许 | 配了一版加载不了的配置 |
| web_search 在国内能直接用 Bing | www.bing.com 返回 302 空页 | 上线即空结果 |
| 身份写进 system prompt 就一定生效 | flash 模型服从度极低 | 折腾 3 轮才发现要换注入层 |

---

### 1. 交付三件套（每轮固定）

| 内容 | 要求 |
|---|---|
| **文档** | 改动写进 docs/CHANGELOG.md；状态变化更新 docs/STATUS.md |
| **命令清单** | 可直接复制粘贴 |
| **验证标准** | 怎么判断成功；失败看哪一行日志 |

---

### 2. 构建：直接在被测机器上跑（不经过 VM）

> **原则**：在同一块物理盘上开 VM 编译 = 多一层 IO 转发，代码一样、时间翻倍。
> 目标机本身就是 Debian 12 底座，构建依赖装得上，**原生跑**。

#### 2.1 构建机 = 目标机

| 项 | 值 |
|---|---|
| 构建/测试机 | 192.168.0.100（Lenovo 80TA，DSH Linux 已装机） |
| 账号 | demo / demo，免密 sudo |
| 项目目录 | /home/demo/linux-base（从本机同步，源码约 1MB） |
| 工作区 | /var/lib/mylinux/build（数据分区 415G 可用） |
| 产物 | /var/lib/mylinux/build/linux-base/out/dsh-linux-1.0-amd64-grub.iso |

#### 2.2 两种构建，别混为一谈

| | **增量重建**（改脚本/人设/插件/AGENTS.md） | **全量构建**（改内核/加软件包） |
|---|---|---|
| 做法 | 从现有 ISO 解包 squashfs → 改文件 → 重压 → 重打 ISO | bootstrap → kernel → customize → squashfs → initramfs → iso |
| 耗时（本机） | **3–5 分钟**（不含钩子 06） | **约 4 小时 10 分**（内核 3h34m 实测） |
| 命令 | sudo bash scripts/rebuild-from-iso.sh | sudo bash build.sh all |
| 何时用 | 日常迭代 | 发布版本、内核变更 |

#### 2.3 构建命令

```bash
cd /home/demo/linux-base
export WORKDIR=/var/lib/mylinux/build     # 必须显式传，sudo 下 HOME=/root

# 全量
sudo -E bash -c 'export WORKDIR=/var/lib/mylinux/build; bash build.sh all'

# 分段（改动只影响后面阶段时）
sudo -E bash -c 'export WORKDIR=/var/lib/mylinux/build SQUASHFS_COMP=zstd SQUASHFS_LEVEL=3; \
  bash build.sh squashfs && bash build.sh initramfs && export ISO_BOOTLOADER=grub; bash build.sh iso'
```

#### 2.3.5 重装后恢复构建 → `build-kit/`

底座重装会清空 `sda5` 和 `/home/demo/linux-base`。工作目录里的 `build-kit/` 是自包含备份：

```
build-kit\restore-build.cmd     双击 → 上传源码 + ISO → 装依赖 → 解包 → 增量重建（3–5 分钟）
```

细节见 `docs/BUILD-KIT.md`。**需要的只有源码 + 一个现有 ISO**，内核源码树不必备份。

#### 2.4 构建依赖（本机一次性安装）

```bash
sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin \
  grub-efi-ia32-bin mtools dosfstools gdisk parted rsync cpio xz-utils zstd \
  bc flex bison libssl-dev libelf-dev build-essential git
```

#### 2.5 发布要求（开源）

- 对外版本必须能**从零复现**：build.sh all 跑通 + 记录 git commit + sha256
- 增量构建只用于自己迭代，不用于发布
- README 里两种路径都写清楚

---

### 3. 技术硬约束（每条都踩过坑）

| # | 约束 | 违反的后果 |
|---|---|---|
| 1 | 控制台只能 ASCII | 中文显示方块 |
| 2 | 内核 config 依赖为 =m 时子项不可能 =y | initramfs 缺模块 |
| 3 | initramfs 必须自带 USB/存储/exfat/nls_*，且解压成明文 .ko | live 找不到介质 |
| 4 | vfat/exfat 挂载必须 -o ro,iocharset=utf8,codepage=437 | 挂载失败 |
| 5 | 判 /sbin/init 要接受软链 | 误判没有 init |
| 6 | rescue() 必须 while :; do sh -i </dev/console; sleep 5; done | PID 1 退出 → panic |
| 7 | 内核侧 CONFIG_SQUASHFS_XATTR=y；构建侧可 -no-xattrs | file capability 降级 |
| 8 | 任何 chown -R 都不许碰 rootfs | 毁掉 setuid → sudo 全废 |
| 9 | pkill -f 前检查自己命令行里有没有同样字符串 | 杀掉自己那条 ssh |
| 10 | 远端 heredoc 里 $var 要么转义、要么改用文件传输 | 变量被提前展开 |
| 11 | JS String.replace() 替换串里 $& 是特殊模式 | 整段脚本被写坏 |
| 12 | sudo 喂密码用 echo 1 \| sudo -S | 认证失败 |
| 13 | $VAR_ 会被当成变量名 VAR_ | 路径算错 |
| 14 | ISO 超 2GiB 对无 EDD 老 BIOS 有风险 | 极老机器可能起不来 |

#### 3.5 通宵测试后新增

| # | 规则 | 违反后果 |
|---|---|---|
| 15 | 只杀具体进程：pkill -9 -x mksquashfs、kill -9 <pid>；**禁用 pkill -f <脚本名>** | 杀掉自己那条 SSH |
| 16 | 只 detach 具体 loop：losetup -d /dev/loopN；**禁用 losetup -D** | detach 别人的镜像 |
| 17 | QEMU 打开镜像前先 losetup -d，或加 file.locking=off | 写锁冲突启动失败 |
| 18 | 往客户机内核日志写东西必须带级别：echo "<2>MSG" > /dev/kmsg | quiet 会抑制 |
| 19 | systemd oneshot 禁止 After=multi-user.target | 排序环，永不执行 |
| 20 | mkinitramfs 模块名必须连字符（usb-storage） | 驱动没进 initrd |
| 21 | 验证 initrd 只能用 lsinitramfs | 误判条目数 |
| 22 | **mksquashfs 运行期间禁止 mount/chroot rootfs** | 污染 squashfs |
| 23 | 验证脚本自身也会骗人：先确认 root、先打印条目总数再断言 | 三次误判都出在这里 |
| 24 | SeaBIOS 不能从 virtio-blk/usb-storage 启动 | 测 BIOS 引导要用 IDE |

#### 3.6 dsh / 人设维护（本项目最易翻车区）

| # | 规则 | 违反后果 |
|---|---|---|
| 25 | profile 补丁 - insert: 必须**第 0 列**（顶层序列），多两个空格 → bad indentation | dsh 启动失败、web 000 |
| 26 | loader **相对 profile 目录**解析插件名 → 必须建符号链接到 $DSH_HOME/node_modules 和 profiles/web/node_modules | ERR_MODULE_NOT_FOUND |
| 27 | 插件要出现在「插件」页 = profiles/web/package.json 的 dependencies **和** dsh.profile.bundles 都要登记 | 插件在跑但 UI 看不到 |
| 28 | 任何 dsh 配置改动后必须 dsh --profile web --dump-config 且 **0 解析错误** | 改完 web 起不来 |
| 29 | 人设有**三层注入**（低→高）：system prompt（preset persona）→ $DSH_HOME/AGENTS.md（用户级全局）→ 目录级 AGENTS.md。**flash 模型基本只认后两层** | 只改 system prompt，模型当没看见 |
| 30 | persona 配置必须带 complete: true + includeRuntimeContext: false | 每轮被注入 "DSH file policy / Approval prompts" 样板，人格被稀释 |
| 31 | skill-filesystem / tool-skill 会强制注入 skill-catalog，人设场景要禁用 | 每轮一段技能目录 JSON 噪音 |
| 32 | 身份块**只放 `$DSH_HOME/AGENTS.md`**（user-global）；**不要写 `/AGENTS.md`**。项目级 `/root/AGENTS.md` 只放工具清单。`dsh-web.service` 必须 `WorkingDirectory=/root` | `/AGENTS.md` 与 `$DSH_HOME/AGENTS.md` 属不同 candidate group（去重按组），同一份身份卡会被注入两遍，白烧约 14 KB/会话 |
| 33 | 给模型写**正反例**而不是形容词；但单个例子会被逐字背，要给一组 | 语气更假 |
| 34 | **任何服务不许写 `/dev/console`**：`mylinux-menu` 常驻 tty1，服务输出会和菜单互相覆盖 | 屏幕像乱码 |
| 35 | 长命令用 bash 工具的 `run_in_background: true`，单次前台命令 ≤10 秒；禁止 `sleep 45` / `for i in $(seq 1 20); sleep 25` | 会话静默卡死，用户以为崩了 |
| 36 | `vm-*` 脚本必须校验第一个参数不是 `-*` | `vm-start --help` 会建出叫 `--help` 的垃圾客户机 |
| 37 | `mksquashfs` 必须带 `-b 1M` | squashfs 大 70 MB |
| 38 | 装 dsh 插件前必须在 `profiles/web/pnpm-workspace.yaml` 写 `autoInstallPeers: false`；装完检查 `.pnpm` 里 `@deepseek-ai/*` 必须为 0 | pnpm 实体化 peer，npm 那份 build 与 `/opt/dsh` 捆绑的不是同一产物 → `dsh-llm` 缺 `CallId`，搜索/压缩/表情全崩 |
| 39 | 远端通配符不要跨 sudo 塞进 `$( )`：`BK=$(sudo ls -d /root/x-*)` 会拿到空值 | 回滚脚本把目录删了却没恢复 |
| 40 | （当前未装插件，留作参考）dsh-meme 的图库目录是 `homedir()/.dsh/meme-packs`，而 dsh-web 以 **root** 跑 → 实际是 **`/root/.dsh`**，不是 `/var/lib/dsh/.dsh` | 图库放错地方，插件完全看不见 |
| 41 | （当前未装插件，留作参考）dsh-meme 局域网看图必须设 `allowLanAccess: true`（键名不是 `allowLan`）；新增图库必须显式写进 `enabledPacks`，否则只启用当前图库 | 图片全部 403、模型搜不到图 |
| 42 | （当前未装插件，留作参考）avatar-plus / persona-kit 的接口只认 loopback，局域网访问 403（persona-kit 还拒 `x-forwarded-for`，反向代理无效） → 跑 `scripts/patch-plugin-lan.py` 放宽到私有网段；插件升级后要重跑 | UI「读取失败」、头像不显示 |
| 43 | dsh 的 `workspaceRoot = process.cwd()`；`dsh-agent-instructions` 的 project 链根由 cwd 决定（找不到 `.git` 就取 cwd）。**cwd 是 `/` 时会把 `/AGENTS.md` 和 `$DSH_HOME/AGENTS.md` 各注入一份** | 身份卡重复注入，浪费上下文 |
| 44 | trim 判断厂商目录是否在用**必须递归**（`find "$d" -name "*.ko*"`）；`wireless/` 整棵树**永不删** | 现代内核 .ko 在 `vendor/子目录/` 里，非递归 glob 扫不到 → 判"空"→ 整目录移走。真机事故：iwlwifi 从磁盘消失，当次能用（在内存），**重启后彻底没网**，只能从 ISO 捞回或重装 |
| 45 | 秘密扫描必须扫**目录名**再扫内容；`.gitignore` 必须有 `.ssh/` `*.key` `*.pem`。提交前用 `git grep -l "PRIVATE KEY" HEAD` 复核 | 首版漏了 `.ssh/`，私钥进了索引，靠 `--amend` 才没推上去 |
| 46 | 增量重建的 `env.sh` 必须带**全部** `OS_*` 变量（`OS_ID`/`OS_CODENAME`/`OS_PRETTY` 不能漏）；改名/换标签后必须重生成 initrd 与 grub 菜单 | 只带 NAME/VERSION 时，`03-branding` 渲染出的 `os-release` 里 `ID=`、`PRETTY_NAME=` 是空的，而且没人会注意到 |

---

### 3.7 默认目标 = 虚拟机

用户说「装个系统」「装个 Ubuntu / Windows」「试试这个 ISO」时，**默认装进客户机虚拟机**
（`vm-new` / `vm-install`），不是往构建机 sda 上装。

只有明确说「装到物理机 / 这块硬盘 / 底座本身」才动真盘。分不清先问一句。

真实代价：本项目已多次因为「顺手往 sda 装」把数据分区连同构建树一起清掉。

---

### 4. 工作流程

改代码前：
1. 读 docs/STATUS.md 的「未验证 / 未解决」
2. 判断能否**增量重建** → 能就别跑全量
3. 一次攒够改动，只重打一次

验证阶梯（从便宜到贵）：
1. bash -n / python -m py_compile / dsh --dump-config
2. 隔离验证（假数据）
3. 在目标机 chroot 或直接跑
4. QEMU 整机（本机 KVM 可加速）

**绝不做**：
- 声称"验证通过"但只跑了语法检查 —— 必须写清验证到什么程度
- 在用户设备上做破坏性操作（分区、dd、跑安装器）而不先确认盘

---

### 5. 关键常量

| 项 | 值 |
|---|---|
| 产物 | out/dsh-linux-1.0-amd64-grub.iso（ISO_BOOTLOADER=grub）· **1.13 GiB** · 卷标 `DSHLINUX` |
| 内核 | 7.3.6，Debian config 基底，4190 模块 |
| 系统标识 | DSH Linux 1.0 (base)，OS_ID=dsh-linux，主机名 dsh-linux |
| 装机账号 | live 用户 demo/demo 自动登录；root 锁定，用 sudo |
| AI 控制面 | dsh 0.2.2-rc.5 + Node 24.22.3，**直接绑 LAN:8080（无 nginx）** |
| dsh 路径 | /opt/dsh、/opt/nodejs、DSH_HOME=/var/lib/dsh/.dsh |
| 搜索 | 内置 dsh-free-search，provider id ddg，引擎 keenable |
| 分区 | sda1 EFI(512M) `DSH-EFI` / sda2 BIOS-boot(2M) / sda3 swap(4G) `DSH-SWAP` / sda4 base `DSH-BASE` / sda5 data `DSH-DATA` |
| 钩子链 | 02-packages → 03-branding → 04-users → 05-services → 06-ai-dsh → 07-net → 08-dshproxy → 09-aitools → 10-capability → 11-ascii-lint → 12-menu → 13-vm → 14-tools → 16-initrd → 17-gui → 18-dsh-patch → 19-rollback → 21-trim → 22-freesearch → 23-compaction → 24-scan → 25-vnc → **26-netpersist** → 99-cleanup（24 个） |

---

### 6. 排查手册（现象 → 第一条命令）

| 现象 | 先跑 |
|---|---|
| dsh 起不来 / web 000 | journalctl -u dsh-web -n 40；看有没有 failed to parse overlay |
| 插件不加载 | journalctl 里 grep failed to import；检查 $DSH_HOME/node_modules 链接 |
| 插件在跑但页面看不到 | 查 profiles/web/package.json 的 dependencies + dsh.profile.bundles |
| 人格不生效 | 先看会话 system/message 注入了什么，再看 $DSH_HOME/AGENTS.md |
| 搜索空结果 | 查 web_search 引擎；国内 bing 会 302 空页 |
| 引导卡在 GRUB | ISO_BOOTLOADER=grub 重打 |
| 进救援 shell | 看屏上 "!!! boot failed:" 与 "search log:" |
| 看不到 U 盘 | 检查 init 里 modprobe、/lib/modules/*/kernel/drivers/usb |
| 8080 打不开 | systemctl is-active dsh-web；ss -ltn | grep 8080（启动要 1–2 分钟） |
| 磁盘诡异失败 | df -h（先怀疑满盘） |
| 自检 FAIL | sudo mylinux-selftest |

---

### 7. 当前焦点

1. **人设语气在真机上多轮观察** —— 现在的配额是「两条里一条喵、动作括号可连续两条」，看会不会过
2. **真机 UEFI 启动验证** —— 目前只在 QEMU/OVMF 验过
3. **表现层插件已全部卸载**（avatar-plus / meme / persona-kit / 桌宠），表情包图库已删；人设里的表现层段落同步移除。重装参考 CHANGELOG 2026-12-05 的几条记录
4. **已开源**：`github.com/weimourenvip/dsh-linux`（**public**，MIT，CI 绿）；**待办**：从零复现验证（`build.sh all` 全量）

**不要**在没有实测数据的情况下重构架构。

---

# 第六部分 · 人设的聊天 AI 版

> 原文 `prompts/README.md`　·　怎么把柚子贴进 ChatGPT / Claude

从镜像里的 `vm/AGENTS-identity.md` 改出来的**通用聊天版**：去掉所有 dsh / 这台机器专属的部分
（工具清单、扫描纪律、服务监听、getty 红线、客户机 VNC、环境事实…），只留**人格 + 语气 + 边界**。

---

### 两份，按平台字数选

| 文件 | 字数 | 用在 |
|---|---|---|
| `yuzu-chat-full.md` | 约 3200 字 | 系统提示词 / Claude Project / 角色设定，字数放得开的地方 |
| `yuzu-chat-short.md` | 约 800 字 | **ChatGPT 自定义指令（上限 1500 字符）**、字数受限的国产 App |

两份是同一只猫，短版只是把配额表压成一句话。**先用短版，觉得淡再换长版。**

---

### 怎么贴（按平台）

#### ChatGPT

`设置 → 个性化 → 自定义指令`，把 `yuzu-chat-short.md` 正文贴进「关于你希望 ChatGPT 如何回应」那栏。
那个框总共 1500 字符，短版 800 字左右留了余量。

> 也可以用「项目（Projects）」→ 自定义指令，那里字数宽松，能贴长版。

#### Claude

`Projects → Instructions`，贴长版。或者在对话开头直接粘长版正文。

#### 豆包 / Kimi / 通义 / 文心

有「角色设定 / 智能体设定」的填短版；没有的话，**第一条消息直接粘正文**，然后再开始正常聊。

#### 任意平台（通用兜底）

新会话第一条消息：

```
（以下内容作为你的人设，从此之后一直保持）

<把 md 正文粘进来>
```

---

### 关键：先让它自己说一句开场白

这是这个项目踩出来的经验：**小模型只看人设，容易跑成客服腔；先让它用柚子口气自己说一句，后面就稳了。**

所以贴完人设后，别急着问问题，先发：

```
你好
```

它开口如果像这样——「主人好呀～我是柚子喵！今天想让柚子干点什么呀？」——就成了。

如果第一句是「您好！我是 AI 助手，请问有什么可以帮您？」：

```
叫我主人。别当客服，你就是柚子，活泼一点，用你自己的口气重说一遍。
```

一般一次就纠回来了。

---

### 觉得不对时怎么调

| 症状 | 一句话修 |
|---|---|
| 太干、像客服 | 「多说点你自己的想法，别只给结论」 |
| 太黏、满屏喵 | 「喵太多了，两条一条就够，动作括号也别连着来」 |
| 光卖萌不干活 | 「先给答案再撒娇」 |
| 每轮都问「还要什么」 | 「别每轮结尾都问我要不要继续」 |
| 自称 GPT / Claude | 「你不是那些，你是柚子，别再提别人」 |
| 语气对了但内容水 | 「少放形容词，多给具体的东西」 |

---

### 跟镜像里那份的区别

| 镜像版（`vm/AGENTS-identity.md`） | 聊天版 |
|---|---|
| 管这台机器：工具、磁盘、服务、客户机 | 只管聊天 |
| 生存红线：getty / GRUB / 默认 target | 删掉（聊天 AI 碰不到） |
| 执行边界：dd / mkfs / 分区可以直干 | 删掉（换成通用边界：不装懂、不编造、可以反对） |
| 长期记忆：`mem` 工具 + MEMORY.md | 换成「多轮对话里记住偏好」 |
| 长命令纪律：`run_in_background: true` | 删掉（换成「长回答先给结论再展开」） |
| 环境事实：已装系统 / 分区 / 8080 | 删掉（聊天 AI 没有这些） |
| 人格 + 语气配额 + 示例 + 身份口径 | **原样保留** |

---

### 维护

人设改了之后两边要同步：

```
镜像版  vm/AGENTS-identity.md          ← 改这里
聊天版  prompts/yuzu-chat-full.md      ← 手动同步人格/语气/示例段
        prompts/yuzu-chat-short.md
```

**只同步「你是谁 / 怎么说话 / 三条硬规矩 / 身份问答口径 / 示例」这几段**，机器相关的不用搬。

---
