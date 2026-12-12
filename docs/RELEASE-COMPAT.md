# 发布级兼容性要求（GitHub 发布前必读）

> 目标：ISO 上传 GitHub 供任意 x86 设备使用，**不是"我的笔记本能跑"**。
> 每一条都要能回答："换一台 2012 年的台式机 / 2023 年的笔记本 / 一台工控机，能不能起？"

---

## 1. 八个兼容维度

| # | 维度 | 现状 | 差距 | 动作 |
|---|---|---|---|---|
| 1 | **引导方式** | BIOS=GRUB(EDD)、UEFI=GRUB 64 位 | **无 32 位 UEFI**（Atom/Bay Trail 平板起不来）；无 isolinux 备选 | ✅ 本次已加 BOOTIA32.EFI；备选 ISO 待定 |
| 2 | **Secure Boot** | 未签名 | **开了 SB 的机器直接拒绝引导**（2020 年后笔记本多数默认开） | ⚠️ 待做：shim + MOK 自签（见 §4） |
| 3 | **内核驱动面** | Debian 全量 config，4190 模块 | 覆盖广；但 `usbhid`/`nvme`/`vmd` 未进 initramfs | ✅ 本次已补 |
| 4 | **固件** | iwlwifi/realtek/atheros/brcm/amd/intel-sound/sof | 缺 mediatek/libertas/ipw2x00 | ✅ 本次已补 |
| 5 | **CPU 基线** | Debian config = x86-64 baseline | 2003 年后 CPU 均可；无 VT-x 的老 Atom 只能降级运行 | 已足够，写入文档说明 |
| 6 | **显示** | 无桌面，靠 VESA/EFI framebuffer | 无 GPU 驱动也能出字（设计如此）；`nomodeset` 菜单项已有 | 已足够 |
| 7 | **存储控制器** | AHCI 内建、NVMe/VMD 为模块、USB 内建 | RST/VMD 模式下磁盘可见性依赖 udev 自动加载 | 已验证模块存在；需真机验证 |
| 8 | **介质读取** | ISO 2.12 GiB（略超 2GiB） | 无 EDD 的老 BIOS 可能读不到尾部 | GRUB 走 EDD 通常无碍；备选 xz 压缩版 |

---

## 2. 本次已修（代码层面，下次构建生效）

| 项 | 改动 | 影响 |
|---|---|---|
| 32 位 UEFI | EFI 镜像从 8M 扩到 16M，同时放 `BOOTX64.EFI` + `BOOTIA32.EFI`；新增 `grub-efi-ia32-bin` 依赖 | Atom/Bay Trail/老平板可引导 |
| initramfs 键盘 | 补 `usbhid`、`hid-generic`、`hid` | 救援 shell 里 USB 键盘可用（之前不可用！） |
| initramfs 存储 | 补 `nvme`、`nvme-core`、`vmd` | 早启动阶段能看到 NVMe / RST-VMD 磁盘 |
| 固件 | 补 `firmware-mediatek`、`firmware-libertas`、`firmware-ipw2x00` | 联发科/老 Marvell/Intel 老无线可用 |

---

## 3. 仍需真机验证的兼容项

| 类别 | 代表设备 | 验证要点 |
|---|---|---|
| 老台式（2010-2014） | H61/B75 主板 + 独显 | Legacy BIOS 引导、VESA framebuffer、SATA AHCI |
| 新笔记本（2020+） | 11 代以上 Intel / AMD 5000+ | UEFI + Secure Boot（当前需关）、NVMe、VMD 模式 |
| 迷你主机 | NUC / 各类小主机 | 单网卡桥接、无串口时的救援路径 |
| 工控机 | 研华/研祥 | 多网口、串口控制台、老 BIOS |
| 服务器 | Dell R / HPE | IPMI、多网卡、阵列卡（部分需要闭源驱动） |
| 32 位 UEFI 平板 | Atom Z3735 类 | BOOTIA32.EFI 是否生效 |

---

## 4. Secure Boot（发布前必须决策）

三种方案，成本递增：

| 方案 | 用户操作 | 成本 | 适用 |
|---|---|---|---|
| A. 文档要求关 SB | 进 BIOS 关 Secure Boot | 0 | 内测/技术用户 |
| B. MOK 自签 | 装机时进一次 MOK 管理界面，导入我们的证书 | 中（需签名链 + 文档） | **公开发布推荐** |
| C. 购买商业签名 | 无 | 高（每年数千美元） | 商业产品 |

方案 B 的实现要点：
1. 构建时生成密钥对（每次发版一份，公钥 `mylinux.cer` 一并发布）
2. `sbsign` 签 `grubx64.efi` 与 `vmlinuz`；用 `shim`（MS 签名的中间层）引导我们签名的 GRUB
3. 首次启动弹出 MOK 注册界面，用户录入证书（一次）
4. 之后开 SB 也能正常引导

---

## 4.5 dsh 认证：已关闭 token 校验（发布前必须补网络层认证）

| 项 | 现状 |
|---|---|
| token 校验 | **已用源码补丁关闭**（`tokenMatches()` 恒真） |
| nginx 注入 | 固定 `?token=mylinux`（形式保留，无实际校验作用） |
| 谁还能连上 | **任何能访问 8080 的人** |

发布前必须二选一：
1. 在 `/etc/mylinux/dsh-proxy.conf` 里设 `DSH_BASIC_USER` / `DSH_BASIC_PASS`（反代会自动加 Basic Auth）
2. 用防火墙只放行管理网段访问 8080

否则等于把一个可执行任意命令的面板挂在局域网上。

---

## 5. 测试矩阵（发布前至少跑完）

| 环境 | 怎么测 | 通过标准 |
|---|---|---|
| QEMU BIOS | `-drive file=iso,if=ide` | 引导菜单 → live → 自检全绿 |
| QEMU UEFI | `-bios OVMF.fd` | 同上 |
| VMware | 挂 ISO 当 CD | 同上 |
| VirtualBox | 挂 ISO | 同上 |
| 物理机 ×5 类 | 见 §3 | `mylinux-selftest` 全绿 + 能装到硬盘并重启进系统 |

自检脚本已经是现成的验收工具：

```bash
sudo mylinux-selftest
# 11 大类，PASS/FAIL；把输出贴进 GitHub issue 即可作为兼容性报告
```

---

## 6. 社区兼容性机制（发布时一起给）

1. **ISSUE_TEMPLATE**：要求贴 `mylinux-selftest` 输出 + `hw` 输出 + 设备型号
2. **compat 表格**：`docs/COMPAT.md` 维护"已验证设备清单"，按 A/B/C/D 分级
3. **失败样本收集**：救援 shell 会打印块设备清单和 search log，让用户截图即可定位

---

## 7. 发布清单

- [ ] LICENSE（建议 MIT）
- [ ] 版本号与 `OS_VERSION` 一致，ISO 文件名带版本
- [ ] `.sha256` 一并上传
- [ ] Release notes：已知限制（Secure Boot / 无 VT-x / 内存 <8G）
- [ ] 安装器警告文案：**会整盘擦除**
- [ ] 写明"底座无桌面，纯控制台 + Web 管理"
- [ ] 写明默认口令 `demo/demo`，并提示首次登录后修改

---

## 8. 明确不承诺的

- 无 VT-x/AMD-V 的 CPU（2008 年前 Atom/Celeron）：拒绝安装
- 需要闭源驱动的阵列卡/采集卡：不保证
- Secure Boot 开启且未导入 MOK：不引导（除非走方案 C）
- 内存 < 4G：可启动但无法跑客户机
- 32 位 x86（i386）：不支持，仅 x86-64
