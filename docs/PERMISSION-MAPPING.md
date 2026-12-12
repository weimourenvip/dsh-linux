# 权限映射：dsh 三档 ↔ 产品三模式

> dsh 自带三档权限（session 级），我们把它映射成产品的三个模式，并在本地加一道硬门禁（`cap`）。
> **模型不能自己改档位**——`cap mode` 会拒绝 `dsh` 用户调用。

---

## 映射表

| 产品模式 | dsh `--permission-mode` | 文件写入 | 硬件读 | 硬件写 | 网络变更 |
|---|---|---|---|---|---|
| **观察模式**（readonly） | `read-only` | ❌（连 `.dsh` 都 chmod -w） | ✅ | ❌ | ❌ |
| **普通模式**（normal，默认） | `workspace-write` | ✅ 仅工作区 | ✅ | 少量（governor、vfio 状态） | ❌ |
| **完全模式**（full） | `danger-full-access` | ✅ | ✅ | ✅（MSR/PCI/I2C/EFI/hwmon） | ⚠️ 需**单独授权文件** |

网络变更为什么单独拎出来：AI 的对话链路本身走网络。它把网络改坏 = 切断自己与人类的通路。
所以即使 `full`，改网络还需要 `/etc/mylinux/net-authorized` 存在（由人在控制台创建）。

---

## 切换方式（只有人能切）

```bash
cap mode readonly     # 观察模式
cap mode normal       # 普通模式（默认）
cap mode full         # 完全模式
sudo systemctl restart dsh-web   # 让 dsh 的 permission-mode 生效
```

AI 调 `cap mode full` 会被拒绝：
```
denied: 档位只能由人在控制台切换
```

---

## 硬件能力清单（`cap list`）

| 能力 | 档位 | 说明 |
|---|---|---|
| `cap info` / `cap sensors` / `cap dmi` | r | CPU/内存/PCI/温度/DMI |
| `cap pci list` / `cap pci read` | r | 读 PCI 配置空间 |
| `cap pci write <BDF> <off> <val>` | f | **写配置空间**（可挂死总线） |
| `cap msr read <reg>` | r | 读 MSR（需 msr 模块） |
| `cap msr write <reg> <val>` | f | **写 MSR**（可死机） |
| `cap cpufreq show` | r | 频率与 governor |
| `cap cpufreq set <gov>` | n | 切调度策略 |
| `cap cpufreq limit <min> <max>` | f | 频率上下限 |
| `cap i2c scan` | r | 扫 SMBus/I2C |
| `cap i2c get/set` | f | 读/写设备寄存器（EC、传感器） |
| `cap efivar list/get` | r | UEFI 变量 |
| `cap efivar set` | f | 写 UEFI 变量（**可能变砖**，默认禁用） |
| `cap hwmon list` | r | 风扇/电压 |
| `cap hwmon set <path> <val>` | f | 风扇曲线等 |
| `cap mem read <addr> <len>` | r | 物理内存（需 `iomem=relaxed`） |
| `cap vfio status` | r | 直通状态 |
| `cap vfio bind/unbind <BDF>` | f | 直通绑定/解绑 |
| `cap gpio list` | n | GPIO 控制器 |
| `cap net status` | r | 网络状态 |
| `cap net set ...` | **net** | 网络变更（完全模式 + 单独授权） |

---

## 实现"硬件极限"还差什么

| 缺口 | 现状 | 需要 |
|---|---|---|
| 物理内存访问 | 内核 `STRICT_DEVMEM` 默认开启 | 内核命令行加 `iomem=relaxed`（**降低安全性**，建议只在完全模式手动加） |
| MSR 工具 | 模块有，工具缺 | 装 `msr-tools`（`rdmsr`/`wrmsr`） |
| I2C 工具 | 模块有，工具缺 | 装 `i2c-tools` |
| GPIO 工具 | 模块有 | 装 `gpiod` |
| 传感器 | 已装 lm-sensors | — |
| EFI 变量写 | 能写但危险 | 默认禁用，只给手工路径 |
| 电压/超频 | 硬件多数锁死 | 无通用方案 |

---

## 审计

每个写操作都追加到 `/var/log/mylinux-audit.log`：

```
2026-11-29T12:00:00+08:00 MODE=full CMD=pci.write ARGS=-s 01:00.0 0x4=0x10
```

（append-only 仅意味着不轮转；真正的防篡改需要独立存储，见 docs/PERMISSIONS.md）
