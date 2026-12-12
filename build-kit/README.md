# DSH Linux build-kit（重装后直接构建）

目标：**底座机器重装后，用这个文件夹 3-4 分钟打出一个新 ISO**，不需要联网查资料、不需要重新摸索。

## 里面有什么

| 文件 | 作用 |
|---|---|
| `restore-build.py` | 一步完成：上传源码 → 装构建依赖 → 解包 → 跑增量重建 → 打印 sha256 |
| `restore-build.cmd` | Windows 双击入口（图形菜单） |
| `pull-iso.py` | 把新打的 ISO 拉回本文件夹 |
| `mylinux-source-*.tar.gz` | 完整源码 + 配置 + 人设 + 插件 + 构建脚本（268 条目） |
| `SOURCE-MANIFEST.txt` | 每个文件的 sha256 前 16 位 + 大小，用来查有没有被改坏 |
| `mylinux-1.0-amd64-grub.iso` | 当前版本 ISO，增量重建的**输入**（不是输出） |

## 重装后怎么用

前提：底座机器已装好、能 SSH（默认 `demo/demo`，`192.168.0.100`）。

```
双击 restore-build.cmd  →  选 1
```

等价命令行：

```bash
python restore-build.py            # 增量重建（推荐）
python restore-build.py --check    # 只查连通性和依赖
python restore-build.py --full     # 全量构建（改内核时用，4-6 小时）
```

## 两种构建的区别

| | 增量重建 | 全量构建 |
|---|---|---|
| 何时用 | 改脚本 / 人设 / 插件 / 钩子 | 改内核 / 加软件包 / 换基础系统 |
| 做法 | 拆现有 ISO → 解 squashfs → 跑钩子 → 重压 → 重打 ISO | bootstrap → kernel → customize → squashfs → initramfs → iso |
| 耗时 | **3–4 分钟** | **4–6 小时**（内核占 3–5h） |
| 需要 | 本文件夹的 ISO | 额外需要内核源码（需联网下载） |

## 常用参数覆盖

```bash
MYLINUX_HOST=192.168.0.101 MYLINUX_USER=demo MYLINUX_PASS=demo python restore-build.py
```

## 打完之后

```bash
python pull-iso.py      # 把新 ISO 拉回本地（会打印 sha256）
```

拉回来的 ISO 会覆盖本文件夹里的同名文件 —— **旧 ISO 就是这次的输入，覆盖前先另存一份**。

## 坑（都踩过）

1. **重装会清空 `/var/lib/mylinux`** —— 构建树、ISO、客户机镜像全没。这个 kit 就是为此存在。
2. **重装后构建依赖也没了** —— `restore-build.py` 会自动 `apt-get update` + 装依赖（不 update 会报 `no installation candidate`）。
3. **路由器可能下发失效 DNS**（比如 `192.168.1.1`）—— 会让 apt 慢到像卡死。检查 `/etc/resolv.conf`，必要时给 WiFi profile 指定固定 DNS。
4. **`--setenv` 的值含空格必须整体加引号** —— `"--setenv=HOOKS_ONLY=18 21 22"`，否则 systemd-run 会把 `21` 当可执行文件。
5. **mksquashfs 必须带 `-b 1M`** —— 否则 squashfs 大 70 MB。
6. **增量重建期间不要装系统 / 重装** —— 会清掉正在用的 rootfs。

## 没有备份的东西

- 内核源码树（6–10 G）—— 只有全量构建才需要，需要时 `build.sh kernel` 会重新下载
- 客户机镜像（`/var/lib/mylinux/vms/*.qcow2`）—— 重装即丢，属于一次性测试资产

