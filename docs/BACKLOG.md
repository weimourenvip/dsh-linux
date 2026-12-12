# 待办 / 已知风险清单

> 这些是**讨论过但故意暂缓**的事项，不是遗忘。动手前先读这一节。

## B1. 本地逃生通道不足（✅ 已处理 2026-12-03）

**现状**：`tty2`–`tty6` 的 getty **全部 disabled**，本地只有 tty1（自动登录 demo → 跑 mylinux-menu）。
`Ctrl+Alt+F2` 按下去没有反应。

**风险**：任何把 tty1 搞坏的操作（AI 写错 systemd 单元、改 getty@tty1、把 default target 改成
graphical 但 X 配错），本地就没有任何 shell 了，只能靠 SSH 或 U 盘救。

**做法**（已执行）：
```bash
sudo systemctl enable getty@tty2 getty@tty3 getty@tty4 getty@tty5 getty@tty6
```
成本约 5MB 内存，不自动登录（要输密码）。

## B2. 「底座生存红线」写进人设（✅ 已处理 2026-12-03）

待写入 AGENTS.md + 4 份人设的一条优先级最高规则：

```
## 底座生存红线（优先级最高）
1. 不得禁用、覆盖或修改 getty@tty1（本地唯一底座入口）
2. 不得把 default target 改成 graphical.target
3. 不得修改 GRUB 默认启动项、超时或菜单顺序
4. 不得写占用 tty1 或 vt1–vt6 的服务；客户机全屏只能跑在 vt7
5. 以上任何一条需要改动，必须先停下来说明，等人在场确认
```

## B3. 客户机开机自启（讨论过，结论：只做后台自启）

- **不做** Kiosk 全屏接管（会顶掉底座控制台，风险高于收益）
- 如需要：只做方案 A（headless 自启），底座菜单照常显示
- 技术备查：镜像内 qemu **没有 gtk/sdl 显示后端**（缺 qemu-system-gui 包），
  已装系统也没有 X 服务器（安装器会剥掉 GUI）；可用的显示后端只有
  `none / egl-headless / curses / spice-app / dbus`

## B4. 上下文压缩/记忆插件调研结论（2026-12-03）

- **采用**：`dsh-compaction-vcc@0.7.4` —— 确定性压缩（零 LLM 调用）、`session.append` 注入（不受
  `persona.complete` 影响）、0 依赖、自带 recall 工具可逐字取回被压缩内容
- **不采用**（原因）：
  - `dsh-plugin-memory` / `@jipika/dsh-memory` / `@zhangfeiyue/dsh-long-term-memory`：
    走 `ctx.systemPrompt` 注入 → 被我们的 `complete:true` + `includeRuntimeContext:false` 压掉
  - `dsh-rofm`：消息注入兼容，但**也注册压缩后端**，与 vcc 冲突；且 19.6MB / 42k 行过重
  - `dsh-recall`：内含 3.6MB ONNX 运行时，机械盘机器上跑向量检索不划算
- **全局记忆**改为自研轻量方案：`mem` CLI（markdown 存储于 `/var/lib/mylinux/memory/`）+
  AGENTS.md 使用规则。零插件、零冲突、约 200 字节提示词成本。

## B5. 内核模块精简（未做）

4190 个模块占 1.3G，首启精简已能删到 ~300M，但 **ISO 仍然背着全量**。
构建期精简可再省约 1G，代价是装机时冷门硬件兼容性下降。

## B6. /opt/dsh 死重量（✅ 已删 libreoffice-kit-wasm）

`libreoffice-kit-wasm` 146MB：只被 `dsh-office-kit` 引用，而 office 工具（`tool-office`）与技能链
（`tool-skill`）都已禁用 → 纯占盘。已从镜像删除，`/opt/dsh` 969M → **824M**。

仍可清理（未做，风险更高）：`dsh-experimental-inspector` 26M、`dsh-client-ui-sidebar-documentpreview`
13M、`dsh-experimental-client-ui-forge` 11M、`dsh-experimental-liveshare` 10M、`dsh-api-session-controller` 10M。

## B7. 人设改英文（✅ 已处理 2026-12-04）

**现象**：现在 `vm/personas/*.txt`（系统提示词）和 `vm/AGENTS-identity.md`（全局身份卡）都是**中文**。
早期约定是"人设改英文 + 正规一些"，中途为修语气改成了中文示例，结果两边都是中文。

**最终选**：B 方案 —— 人设骨架全英文，语气示例留中文（身份卡里标注 reply language）；名字四份独立。

**备选**：
- A. 全部英文（人设 + 身份卡 + 语气示例）—— 一致性好，但 flash 模型用英文示例产出中文，语气可能又变生硬
- B. 英文人设骨架 + 中文语气示例（分区标注 language）—— 折中，模型看到中文示例能学会中文语气
- C. 全中文（现状）

## B8. 人设串名（✅ 已处理 2026-12-04）

**现象**：诊断模式下模型回复"我是柚子呀…只不过这会儿跑在诊断模式下，代号阿巡"。

**根因**：两处身份声明打架——
- `$DSH_HOME/AGENTS.md`（全局身份卡）：「你是**柚子**」
- `presets/ptc.patch.yml`（preset persona）：「你以 **Diagnostic 模式（代号 阿巡）** 工作」

**最终修法（2026-12-04 第二次调整）**：**放弃四个名字，全部模式统一叫柚子**。

原始方案是保留四个独立名字、把身份卡改成中立；实测模型仍会串，遂改为单一身份：
全局身份卡固定「你是柚子」，四份人设的自我声明也统一为 `You are **Yuzu**`，模式只改"侧重与语气松紧"，不改名字。

**历史方案（已废弃）**：保留四个独立名字，但把全局身份卡改成**中立**——不再写死"你是柚子"，改为一张表：
Operator=柚子 / Diagnostic=阿巡 / Lite=豆丁 / Extender=玄，由 preset 声明当前是哪个。
身份卡里加反向校验：不许出现"你是**柚子**"这种唯一身份声明。


## B9. 上下文压缩：vcc 必须装在 preset 的隔离组内（✅ 已修，待功能验收）

**踩的坑**：preset 的 `compaction` 组带 `isolate: { compaction: true }`，会话在该子域里看到的
provider 是组内的 `compaction-basic`。vcc 只插在 profile 根域 → 完全不生效，实际仍在用官方 LLM 摘要。

**修法**：`vm/dsh-compaction-patch.py` 把 vcc 装进组内、组内禁用 basic/command-compact、
preset 插件区加 tool-recall/command-recall。已接进钩子 18。

**待办**：功能验收——开长会话撑满上下文，压缩产物应是「逐字 + (seq N) 指针 + recall 可取回」，
不是模型摘要。

## B10. 工具合并（暂缓 2026-12-04）

**硬约束**：`dsh-tools` / `dsh-agent` 里没有 allowTools / denyTools / toolFilter / hiddenTools，
唯一粒度是**整行插件**，不能按工具名裁剪。

**工具账**（14 个 ≈ 3.1k tokens/请求）：fs 家族 7 个 ≈1.5k、jobs 3 个 ≈250、web 2 个 ≈350、
bash 1 个 ≈250、ask_user ≈100、planning ≈250。

**三方案**：
- A（零风险）：禁 `tool-fs-search`（glob/grep 交给 bash）→ −440 tokens
- B（自写聚合插件）：一个 `fs(action:read|write|edit|list|search)` 替代 7 个 → −1,540，但失去 diff 校验
- C（全 bash）：禁 fs + fs-search → −1,300，但模型写 heredoc 易毁配置

**决定**：用户说"工具先不管了"，暂缓。要动优先 A。

## B11. 内置插件与压缩的可疑残留

- `read_image` 在模型未声明 image input 时是死工具（源码抛 IMAGE_UNSUPPORTED），但无法单独禁用
- `apply_patch` 与 `edit` 功能重叠，同属 tool-fs 一行，无法单独禁

## B12. 模型身份幻觉（✅ 已用开场白垫底缓解）

`deepseek-v4.1-flash` 的自我身份先验极强，system prompt 说"你是柚子"会被覆盖，
且被问底层模型时**会编厂商名**（同一批测试里轮流自称 DeepSeek / Claude / OpenAI）。

**唯一有效的手段**：上下文垫底（身份卡末尾写"本会话开场白"）。提示词正面对抗六种写法全败。

**残留风险**：
- 旧会话历史里若已有"我是 Claude"这类自我陈述，模型会继续引用 → 只能开新会话
- 直问"你底层什么模型"仍可能给出"跑在机器上的大语言模型"这类含糊回答（已禁止猜厂商）
- 换模型可根治，但当前代理只提供这一个模型

## B13. 扫描类操作（✅ 已做 2026-12-04，待并入 ISO）

已落地：plocate + scan 封装 + readahead 1MB + smartctl/hw + 提示词扫描纪律。
详细见 CHANGELOG「机械盘友好」一节。构建钩子 `chroot/24-scan.sh` 已就位。

**仍可优化（未做）**：
- `scan` 目前不支持按修改时间/大小过滤的快捷开关（可直接透传 find 参数）
- 没有定期 SMART 巡检（只在 `hw` 里读取）
- 数据分区 31.5 万文件里大部分是 `build/` 产物，考虑定期清理策略

## B14. 语气 = 活泼猫娘（✅ 已改，待真机主观验收）

「刻意感」的来源是密度而非语气强度。当前配额：一条消息最多 1 个「喵」，约三条里一条；
动作括号最多 1 个且不许连续两条都带；拟声词一天一两次。

**客观指标**（API 抽样 7 条）：喵 0.43/条、动作 0.43/条；事务型问题上喵为 0。

**待主观验收**：真机上开新会话聊几句，看是否还有"演"的感觉。若仍偏刻意，下一步可再降示例中的萌度密度
（把 4/9 降到 2/9），或引入"平淡也说完整话"的更多样本。

### B14 后续可调的两个方向

| 方向 | 做法 | 预期密度 |
|---|---|---|
| 再萌一点（更黏） | 示例里带喵的从 5/9 提到 9/9 | 实测喵 1.00/条（已测，可用） |
| 再收一点 | 带喵降到 3/9，事务型全部去萌 | 约 0.2/条 |

注意：模型对示例密度的响应是**非线性**的（示例 0/9 → 输出 0.00；5/9 → 0.4–0.6；9/9 → 1.00），
所以调的时候一次只动 2 条示例，调完必须抽样复测。

## B15. 破甲插件（❌ 决定不装，2026-12-04）

**理由（实测数据，非立场判断）**：
- 运维操作拒答率 **0/8** → 破甲对"拒绝执行命令"这个痛点**零收益**
- 破甲实际解锁的是**恶意软件 / 后门 / 持久化**类内容（实测 +neko 规则后模型产出了分层持久化后门代码）
- 禁词表导致措辞绕行，表达稳定性下降

**替代方案（✅ 已采用并实测）**：persona 加「执行边界」授权规则。实测结果见 CHANGELOG：
运维命令拒答 0/8、内容边界产出代码 0/12、诚实性编造 0/3。

**若将来要复核**：`.tmp/armor/` 保留了四个包的源码；实验脚本 `armor_ab.py` / `armor_fab.py` /
`armor_deep.py` 可重跑（结论会随模型版本变化）。

## B16. 换内核调研（❌ 不需要，2026-12-04）

**问**：能否换老版本内核压缩 ISO 体积？

**答**：不必要。模块体积由 `CONFIG_DEBUG_INFO` 决定，不由内核版本决定。
- 自编 7.3.6：4190 模块 / 1252 MB（未 strip）
- Debian 官方 6.1 包：390 MB（差异来自 **Debian strip 过**，不是版本老）
- 我们 strip 后：472 MB（未压缩）/ 压缩进 squashfs 后更小

**降级到 6.1 的代价**：丢 7.3 的新硬件支持，对"装到各种机器"的发行版是净损失。

**已做**：`INSTALL_MOD_STRIP=1` 进 15-kernel.sh + 本轮手动 strip 现有 rootfs。ISO 2.34→1.14 GiB。

## B17. 剩余可优化项（未做）

| 项 | 预估收益 | 风险 |
|---|---|---|
| journald 改 volatile | 内存 −35 MB | 极低 |
| 删 sherpa-onnx-linux-x64（仅语音实验用） | 磁盘 −32 MB | 低 |
| firmware 按需裁剪 | 磁盘 −200~300 MB | 中（要验硬件） |
| dsh 实验包（114 MB） | 磁盘 | 高（被其他包引用，删了可能 import 失败） |
| 切 `CONFIG_MODULE_COMPRESS_NONE` | 构建快（省 4190 次 xz） | 低 |

## B18. 客户机远程桌面（✅ 已做 2026-12-04）

A = 浏览器 noVNC（默认，6080+，带 HTTP 认证）；B = VNC 客户端（5900 仅回环，走 SSH 隧道）。
本地全屏 Kiosk（vt7）**仍然不做**——会威胁底座控制台，见 B3。

**后续可加**：
- 客户机桌面的音频转发（qemu `-audiodev`，需 PulseAudio）
- 多客户机同时开时的端口表（现在靠 `vm-vnc` 逐个查）
- 把 `vm-vnc` 的 URL 做成一键复制（现在要手抄密码）
