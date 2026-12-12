# AGENTS.md —— 本项目规则（给未来的自己）

> **这是规则，不是状态。** 状态看 [docs/STATUS.md](docs/STATUS.md)，历史看 [docs/CHANGELOG.md](docs/CHANGELOG.md)。
> 上下文被压缩过、你什么都不记得，就**先把这份文件读完**再动手。

---

## 0. 铁律（不可协商）

1. **交付格式永远是单个 ISO**：`out/dsh-linux-1.0-amd64-grub.iso` + sha256。不给多文件、不让用户手动拼装。
2. **所有 console 可见文本必须是 ASCII**。中文只允许出现在 docs/、代码注释、Web 界面、人设文件。
3. **改完脚本立刻 `bash -n`**；改完 YAML 立刻 `dsh --profile web --dump-config`。没有例外。
4. **构建完成后，先把 ISO 拉到本机 out/，再开始实装/测试。** 顺序不许颠倒。
   - 拉取 → 校验 sha256（本地算 vs 远端 sha256sum）→ 一致才继续
   - 报告里必须给出路径 + 大小 + sha256

---

## 0.5 遇到不确定时的处理顺序（硬规则）

```
1. 联网查      —— GitHub 优先：README / CHANGELOG / 对应版本源码 / issue。官方文档次之
2. 查本地代码  —— 已安装的实际文件、内核源码、配置，比记忆可靠
3. 瞎猜        —— 只在前两条都失败时用，且必须标注「未验证，靠推断」并给验证命令
```

**绝不允许**：凭印象说"这个包不支持 / 这个参数无效 / 这样更快"。要么给依据（文件路径+行号、文档链接、实测输出），要么标未验证。

### 本项目里"猜"造成的真实损失

| 猜了什么 | 实际 | 代价 |
|---|---|---|
| ISO 超 2GiB 老 BIOS 读不了 → 据此改架构 | GRUB 走 EDD 64 位 LBA 通常没问题 | 白折腾一轮 |
| firmware-linux 包含无线固件 | 是 meta 包，iwlwifi 要单独装 | 镜像 0 个无线固件 |
| nginx 的 if 块可以写带 URI 的 proxy_pass | 明确不允许 | 配了一版加载不了的配置 |
| web_search 在国内能直接用 Bing | www.bing.com 返回 302 空页 | 上线即空结果 |
| 身份写进 system prompt 就一定生效 | flash 模型服从度极低 | 折腾 3 轮才发现要换注入层 |

---

## 1. 交付三件套（每轮固定）

| 内容 | 要求 |
|---|---|
| **文档** | 改动写进 docs/CHANGELOG.md；状态变化更新 docs/STATUS.md |
| **命令清单** | 可直接复制粘贴 |
| **验证标准** | 怎么判断成功；失败看哪一行日志 |

---

## 2. 构建：直接在被测机器上跑（不经过 VM）

> **原则**：在同一块物理盘上开 VM 编译 = 多一层 IO 转发，代码一样、时间翻倍。
> 目标机本身就是 Debian 12 底座，构建依赖装得上，**原生跑**。

### 2.1 构建机 = 目标机

| 项 | 值 |
|---|---|
| 构建/测试机 | 192.168.0.100（Lenovo 80TA，DSH Linux 已装机） |
| 账号 | demo / demo，免密 sudo |
| 项目目录 | /home/demo/linux-base（从本机同步，源码约 1MB） |
| 工作区 | /var/lib/mylinux/build（数据分区 415G 可用） |
| 产物 | /var/lib/mylinux/build/linux-base/out/dsh-linux-1.0-amd64-grub.iso |

### 2.2 两种构建，别混为一谈

| | **增量重建**（改脚本/人设/插件/AGENTS.md） | **全量构建**（改内核/加软件包） |
|---|---|---|
| 做法 | 从现有 ISO 解包 squashfs → 改文件 → 重压 → 重打 ISO | bootstrap → kernel → customize → squashfs → initramfs → iso |
| 耗时（本机） | **3–5 分钟**（不含钩子 06） | **约 4 小时 10 分**（内核 3h34m 实测） |
| 命令 | sudo bash scripts/rebuild-from-iso.sh | sudo bash build.sh all |
| 何时用 | 日常迭代 | 发布版本、内核变更 |

### 2.3 构建命令

```bash
cd /home/demo/linux-base
export WORKDIR=/var/lib/mylinux/build     # 必须显式传，sudo 下 HOME=/root

# 全量
sudo -E bash -c 'export WORKDIR=/var/lib/mylinux/build; bash build.sh all'

# 分段（改动只影响后面阶段时）
sudo -E bash -c 'export WORKDIR=/var/lib/mylinux/build SQUASHFS_COMP=zstd SQUASHFS_LEVEL=3; \
  bash build.sh squashfs && bash build.sh initramfs && export ISO_BOOTLOADER=grub; bash build.sh iso'
```

### 2.3.5 重装后恢复构建 → `build-kit/`

底座重装会清空 `sda5` 和 `/home/demo/linux-base`。工作目录里的 `build-kit/` 是自包含备份：

```
build-kit\restore-build.cmd     双击 → 上传源码 + ISO → 装依赖 → 解包 → 增量重建（3–5 分钟）
```

细节见 `docs/BUILD-KIT.md`。**需要的只有源码 + 一个现有 ISO**，内核源码树不必备份。

### 2.4 构建依赖（本机一次性安装）

```bash
sudo apt install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin \
  grub-efi-ia32-bin mtools dosfstools gdisk parted rsync cpio xz-utils zstd \
  bc flex bison libssl-dev libelf-dev build-essential git
```

### 2.5 发布要求（开源）

- 对外版本必须能**从零复现**：build.sh all 跑通 + 记录 git commit + sha256
- 增量构建只用于自己迭代，不用于发布
- README 里两种路径都写清楚

---

## 3. 技术硬约束（每条都踩过坑）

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

### 3.5 通宵测试后新增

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

### 3.6 dsh / 人设维护（本项目最易翻车区）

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

## 3.7 默认目标 = 虚拟机

用户说「装个系统」「装个 Ubuntu / Windows」「试试这个 ISO」时，**默认装进客户机虚拟机**
（`vm-new` / `vm-install`），不是往构建机 sda 上装。

只有明确说「装到物理机 / 这块硬盘 / 底座本身」才动真盘。分不清先问一句。

真实代价：本项目已多次因为「顺手往 sda 装」把数据分区连同构建树一起清掉。

---

## 4. 工作流程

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

## 5. 关键常量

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

## 6. 排查手册（现象 → 第一条命令）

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

## 7. 当前焦点

1. **人设语气在真机上多轮观察** —— 现在的配额是「两条里一条喵、动作括号可连续两条」，看会不会过
2. **真机 UEFI 启动验证** —— 目前只在 QEMU/OVMF 验过
3. **表现层插件已全部卸载**（avatar-plus / meme / persona-kit / 桌宠），表情包图库已删；人设里的表现层段落同步移除。重装参考 CHANGELOG 2026-12-05 的几条记录
4. **已开源**：`github.com/weimourenvip/dsh-linux`（**public**，MIT，CI 绿）；**待办**：从零复现验证（`build.sh all` 全量）

**不要**在没有实测数据的情况下重构架构。
