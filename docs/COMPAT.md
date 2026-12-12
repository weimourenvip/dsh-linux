# 适配与兼容

> 底座系统的目标不是"所有 x86 都能跑"，而是**每台机器都能被判级并给出真实承诺**。
> 判级由 `scripts/probe-hardware.sh` 自动完成，结论写进 hw-report.json。

## 一、判级标准

| 级别 | 条件 | 承诺 |
|---|---|---|
| **A** | 有干净 IOMMU 组的显卡（组内只有 GPU+其音频） | GPU 直通 + L1 不可见，完整支持 |
| **B** | 显卡组被污染，需 ACS override；或单卡需运行时解绑 | 直通可用，启停多 3~5 秒，轻微稳定性风险 |
| **C** | 有 VT-x/AMD-V 但 IOMMU 不可用 | 只能全仿真，**不承诺不可见** |
| **D** | 无 VT-x/AMD-V | 拒绝安装并说明原因 |

判级只看"能不能直通"，**下面这些硬伤与判级无关，属于"必须先处理"的坑**。

## 二、已知硬伤清单

| # | 现象 | 根因 | 处理 |
|---|---|---|---|
| 1 | 无线网卡在 dmesg 里报 `Direct firmware load for iwlwifi-*.ucode failed` | 只装了模块，没装固件。`firmware-linux` 是 meta 包，**不含 iwlwifi/realtek 等无线固件** | 必须显式装 firmware-iwlwifi / realtek / atheros / brcm80211 / amd-graphics / intel-sound / sof-signed（约 318 MB）。**已修** |
| 2 | 安装器看不到任何磁盘 | BIOS 里 SATA 模式是 **Intel RST / RAID / Optane** | 必须先切 AHCI，否则 Linux 看不到盘（Windows 会因此起不来，需先改注册表） |
| 3 | 自编内核起不来 / 报签名错误 | 固件开了 **Secure Boot** | 关 Secure Boot，或用 sbsign 自签 + 导入 MOK |
| 4 | 老 BIOS 上 GRUB 卡在 `Welcome to GRUB!` | grub-mkrescue 的 MBR 是 `0x00 + 0xEE`（GPT 保护），老 BIOS 不认 | **已改**：BIOS 走 isolinux + isohdpfx，MBR 变成 `0x80` 可引导 |
| 5 | 直通 USB 后键盘鼠标全失 | 整机只有 1 个 xHCI 控制器，直通等于把底座所有 USB 交出去 | 装机前统计 `lspci | grep 0c03`，**只有 1 个控制器时禁止整控制器直通**，改用 USB 设备级直通（`usb-host`） |
| 6 | 笔记本直通独显后黑屏 | muxless 双显卡，独显没有直连输出口 | 只能走 PRIME/合成，判 B 级；或直通到外接显示器口（部分机型可行） |
| 7 | 单显卡设备直通后失去本地控制台 | 卡被客户机独占 | 必须留串口或第二网口做带外；否则一旦网络断，只能强制断电 |
| 8 | NVIDIA 客户机报 `Error 43` | 驱动检测到虚拟化 | 较新驱动 + `kvm=off` + 隐藏 hypervisor 位；AMD 卡无此问题 |
| 9 | 无线网卡桥接失败 | 驱动不支持 4-address 模式 | 只有无线 → 客户机只能 NAT |
| 10 | 装完起不来、grub rescue | UEFI 机器按 BIOS 装了（或反之） | 安装器必须按 `/sys/firmware/efi` 判固件模式，不能猜 |
| 11 | OOM / 卡死 | 底座 + dsh(1.3G node_modules) + 客户机，3.8G 内存很吃紧 | 建议 ≥8G；dsh-web 常驻约 300~500MB |

## 三、设备形态与预期

| 形态 | 典型代表 | 预期判级 | 特别注意 |
|---|---|---|---|
| 台式机（核显+独显） | 组装机 / 品牌台式 | **A**（多数） | 显示器要插在直通给客户机那块卡上 |
| 迷你主机（单核显） | NUC / 各类小主机 | B/C | 单卡直通可行，但需运行时解绑；无本地控制台 |
| 工控机（无独显） | 研华 / 研祥 | C | 有串口，带外条件好；多网口利于管理面隔离 |
| 服务器（双卡/多网口） | Dell R 系列 | A | 最理想形态：网卡直通 + IPMI 带外 |
| 老笔记本（muxless） | 联想 80T4 / 2016~2018 机型 | C（多数） | 固件老旧、单 USB 控制器、无串口 |
| 无 VT-x 的老机器 | Atom / Celeron N 系 | **D** | 拒绝安装 |

## 四、每类设备的测试矩阵

| 测试项 | 怎么验 | 通过标准 |
|---|---|---|
| 引导 | U 盘启动 | isolinux 菜单出现，能进 live |
| 固件加载 | `dmesg \| grep -i firmware` | 没有 `failed to load` |
| 网卡 | `ip -br a` | 有线和无线都能拿到 IP |
| 蓝牙 | `hciconfig -a` / `bluetoothctl list` | 控制器可见 |
| 磁盘 | `lsblk` | 能看到全部磁盘（不是只有 U 盘） |
| 直通 | `probe-hardware.sh` | 判级与预期一致 |
| 客户机 | 起一台 VM 看画面 | 显示器出画面、能键鼠操作 |
| 断电重启 | 拔电再开 | 能自动回到菜单/默认客户机 |

## 五、装机前的强制检查（安装器应内置）

1. Secure Boot 是否关闭
2. SATA 是否 AHCI（`lspci -k` 看是否 sata/ahci，而非 vmd/rst）
3. VT-x / VT-d 是否开启（`probe-hardware.sh` 判级不是 D）
4. USB 控制器数量（1 个 → 提示不可整控制器直通）
5. 内存是否 ≥ 8G（<8G 警告：客户机体验受限）
6. 是否有带外通道（无串口且单网卡 → 警告：AI 断网后无法远程救援）
