# 本地构建备份（build-kit）

> 解决一个问题：**底座机每重装一次，构建环境就没了。**

---

## 1. 为什么会丢

安装器会重建 `DSH-DATA`（sda5），所以这些全清空：

| 路径 | 内容 |
|---|---|
| `/var/lib/mylinux/build` | 构建树（rebuild/rootfs + iso 目录树） |
| `/var/lib/mylinux/iso` | 下载的 ISO、autoinstall seed |
| `/var/lib/mylinux/vms` | 客户机镜像 |
| `/home/demo/linux-base` | 项目源码（在 sda4，也跟着重装没了） |
| 构建依赖 | `xorriso` / `mtools` / `grub-*-bin`（apt 装的，也重来） |

---

## 2. 备份只需要两样

> **重装后要"直接构建"，需要的只有 源码 + 一个现有 ISO。**

内核源码树（6–10 G）**不用备份** —— 只有改内核的全量构建才需要，而那本来就要联网重新下载。

增量重建的做法是「拆现有 ISO → 解 squashfs → 跑钩子 → 重压 → 重打」，全程不需要更早的构建产物。

---

## 3. build-kit 里有什么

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

## 4. 重装后怎么用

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

## 5. 环境变量覆盖

```bash
MYLINUX_HOST=192.168.0.101 MYLINUX_USER=demo MYLINUX_PASS=demo python restore-build.py
```

默认 `demo@192.168.0.100` / `demo`。

---

## 6. 六个坑（都踩过）

| # | 坑 | 后果 | 对策 |
|---|---|---|---|
| 1 | 重装清空 sda5 | 构建树/ISO/客户机全没 | 就是这个 kit 存在的理由 |
| 2 | 重装后没 `apt-get update` | 报 `Package xorriso has no installation candidate` | 脚本已内置 update |
| 3 | 路由器下发失效 DNS（如 `192.168.1.1`） | 每次解析先等超时，apt 慢到像卡死 | 检查 `/etc/resolv.conf`；给 WiFi profile 指定固定 DNS |
| 4 | `--setenv` 值含空格没加引号 | systemd-run 把 `21` 当可执行文件 | `"--setenv=HOOKS_ONLY=18 21 22"` |
| 5 | mksquashfs 漏 `-b 1M` | squashfs 大 70 MB | 脚本已固定参数 |
| 6 | 重建期间又去装系统 | 正在用的 rootfs 被清 | 别同时干这两件事 |

---

## 7. 顺带说明：为什么不用 git

目前靠 tar 快照 + manifest，能用但不理想：看不到 diff、没法回滚单个文件、没有 commit 说明。

**建议后续 `git init`**，快照作为"额外保险"保留。

---

## 8. 验证记录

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
