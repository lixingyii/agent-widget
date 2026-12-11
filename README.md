<p align="center">
  <img src="Resources/AppIcon.png" width="108" height="108" alt="AgentWidget App Icon" />
</p>

<h1 align="center">Agent 额度小组件（AgentWidget）</h1>

<p align="center">
  把 <strong>Claude</strong>、<strong>Gemini（Antigravity）</strong> 和 <strong>ChatGPT（Codex）</strong> 的剩余额度，做成苹果电量风格的圆环，放在 <strong>Mac / Windows 桌面</strong>、<strong>Mac 菜单栏</strong>和 <strong>iPhone 主屏幕</strong>上。
</p>

iPhone 版的 Claude 和 Codex 也支持**不用电脑，手机直连刷新**。

用 AI 写代码写到一半，突然提示“额度用完了”？装上这个，一眼就能看到每家还剩多少、多久后恢复。

**Mac 桌面**

![Mac 效果图](docs/screenshot.png)

**Windows 桌面**

![Windows 效果图](docs/windows.png)

### 核心特性

- **官方品牌矢量图标**：内置 **Claude（放射星芒）**、**Gemini（圆角四角星）**、**ChatGPT / Codex（六瓣花）** 官方矢量图及专属 macOS 2×2 四环 App Icon
- **Mac 状态栏 + 桌面双模式**：支持「同时显示」「仅状态栏面板」「仅桌面小组件」一键切换，状态栏支持显示实时最低额度百分比与下拉面板
- **贴合 macOS 原生桌面小组件体验**：
  - 严格对齐 macOS 原生中等小组件尺寸（`344×164` / 宽版 `524×164`）与 `180×180` 系统网格步进
  - 拖动时实时显示网格吸附预览框，支持一键**锁定位置**（按住 `⌥ Option` 可临时拖动）与四角快速停靠
  - 当系统原生小组件被拖放到同一区域时，自动平滑避让到最近空闲网格
  - 支持 **macOS Liquid Glass 液态玻璃**：未聚焦桌面时自动切换单色液态玻璃质感，并与系统桌面聚焦行为保持一致
- **直观预警与自动刷新**：圆环越满剩得越多，**剩余不到 20% 时变红**；下方小字显示重置倒计时；正常使用 AI 时自动后台更新
- **按需显示 & 隐私优先**：有哪家数据就显示哪家；免费开源，**不收集任何数据**，所有查询与配置均在本地完成

---

## 目录

- [圆环是什么意思](#圆环是什么意思)
- [使用前提（先看这里）](#使用前提先看这里)
- [安装：Mac](#安装mac)
- [Mac 版功能与右键菜单](#mac-版功能与右键菜单)
- [安装：Windows](#安装windows)
- [iPhone 小组件](#iphone-小组件)
- [只显示其中几家 / 调整顺序](#只显示其中几家--调整顺序)
- [常见问题](#常见问题)
- [隐私和原理](#隐私和原理)
- [卸载](#卸载)

---

## 圆环是什么意思

| 圆环 | 意思 |
| --- | --- |
| 电量（绿色） | 电脑或手机的电量，充电时显示闪电。台式机没有电池就不显示 |
| Claude 5h（橙色） | Claude 每 5 小时的额度还剩多少 |
| Claude 7天（橙色） | Claude 每周的额度还剩多少 |
| Gemini 5h（蓝色） | Antigravity 里 Gemini 每 5 小时的额度还剩多少 |
| Gemini 周（蓝色） | Antigravity 里 Gemini 每周的额度还剩多少 |
| Codex 5h（银灰） | Codex 每 5 小时的额度还剩多少 |
| Codex 周（银灰） | Codex 每周的额度还剩多少 |

数字是**剩余**的百分比，不是已经用掉的。“—” 表示还没拿到数据。

---

## 使用前提（先看这里）

三家不用全都有，**有哪家就显示哪家**。

- **Claude**：需要 Claude **Pro 或 Max 订阅**，并且在 **Claude Code** 里登录过一次（在终端里输入 `claude`，按提示登录）。
  Claude 网页版、桌面版和 Claude Code 用的是同一份额度，所以在哪里聊天都会算进去。
- **Gemini**：需要安装并登录 **Antigravity 应用**，而且**用的时候 Antigravity 要开着**（数据是从它那里读的）。
- **Codex（ChatGPT）**：需要用 **ChatGPT 账号**登录过 Codex，免费账号也可以。推荐用命令行版：装好后在终端里运行 `codex login`，按提示登录。
  🧪 **实验功能**：作者还没用真实账号测过 Codex 的额度。如果圆环一直不出现或数字不对，请按「常见问题」里的方法导出日志，发到 GitHub Issues。

⚠️ **用中转站、第三方 API key 的，额度圆环会一直显示“—”**。这个工具只支持官方订阅账号。

---

## 安装：Mac

需要 **macOS 14 或更高版本**。

**第 1 步：装苹果命令行工具**（只需要装一次）

打开“终端”应用（在“启动台 → 其他”里，或者按 ⌘ + 空格 搜索“终端”），粘贴下面这行，按回车，然后按弹窗提示安装：

```bash
xcode-select --install
```

如果提示 already installed，说明已经装过了，直接下一步。

**第 2 步：下载本项目**

点本页上方绿色的 **Code** 按钮 → **Download ZIP**。下载后双击解压，会得到一个 `agent-widget-main` 文件夹。

> GitHub 打不开或下载很慢，可以让朋友把压缩包发给你，效果一样。

**第 3 步：安装**

打开 `agent-widget-main` 文件夹，双击 **`安装.command`**。

如果提示“无法验证开发者”：点“完成”，打开 **系统设置 → 隐私与安全性**，往下滑找到它，点 **仍要打开**。

也可以在终端里粘贴这行，按回车（默认压缩包解压在“下载”文件夹里）：

```bash
cd ~/Downloads/agent-widget-main && bash install.sh
```

安装过程中如果弹出“security 想要访问钥匙串中的 Claude Code-credentials”，请点 **始终允许**（原因见「隐私和原理」）。用了 Codex 的话，可能还会弹一次 “Codex Auth”，同样点始终允许。

装好后，桌面右上角和顶部菜单栏会出现小组件，开机自动启动。

---

## Mac 版功能与右键菜单

右键桌面小组件或右键顶部状态栏图标（也可点击状态栏面板右上角 `···`），可随时调整：

- **显示模式**：`同时显示（状态栏 + 桌面）` / `仅状态栏面板` / `仅桌面小组件`
- **状态栏样式**：`图标 + 最低额度` / `仅图标`（左键点击可展开额度面板）
- **锁定位置**：锁定后防止误拖，按住 `⌥ Option` 键仍可临时拖动
- **原生网格吸附**：对齐 macOS 原生小组件 `180×180` 网格并显示落点预览，同时自动避让被拖过来的系统原生小组件
- **未聚焦桌面时切换 Liquid Glass**：在支持液态玻璃的 macOS（如 macOS 26/27）上，未聚焦桌面时自动切换为与原生小组件一致的单色液态玻璃外观，聚焦桌面时恢复彩色显示
- **快速停靠到角落**：一键吸附至屏幕四角

以上偏好会自动合并保存在 `~/.agent-widget/config.json` 中（与 `show` 字段互不覆盖）。

---

## 安装：Windows

需要 **Windows 10 或 11**。不用另外装任何软件，系统自带的东西就够了。

**第 1 步：下载本项目**

点本页上方绿色的 **Code** 按钮 → **Download ZIP**。下载后右键压缩包 → **全部解压缩**。

**第 2 步：安装**

打开解压出来的文件夹，进入 **`windows`** 文件夹，双击 **`安装.bat`**。

- 如果弹出蓝色的“Windows 已保护你的电脑”：点 **更多信息** → **仍要运行**。这是因为文件是从网上下载的，不是程序有问题。
- 会弹出一个黑色窗口，看到“安装完成”就好了，按任意键关掉。

装好后，桌面右上角会出现小组件。

> 安装时会在你的电脑上现场编译出小组件程序。个别杀毒软件可能会误报（因为程序没有付费签名，又会读取 AI 的登录文件）。代码全部公开在 `windows/AgentWidget.cs`，可以自己检查。

**`windows` 文件夹里的几个文件**

| 文件 | 干什么用 |
| --- | --- |
| `安装.bat` | 安装，也用来更新到新版本 |
| `卸载.bat` | 卸载 |
| `排查问题.bat` | 圆环一直显示“—”时用，会弹出一份日志 |
| `演示数据.bat` | 还没装任何 AI、只想先看看效果：填入一组假数据 |
| `清除演示数据.bat` | 删掉上面的假数据（真数据不受影响） |

---

## iPhone 小组件

iPhone 上的小组件有两种拿数据的方式，可以一起用：

| | 方式 A：电脑同步 | 方式 B：手机直连（不用电脑） |
| --- | --- | --- |
| Claude | ✅ | ✅ 打开 Scriptable 运行时刷新 |
| Gemini | ✅ | ❌ 只能靠电脑 |
| Codex | ✅ | ✅ 小组件在后台自己刷新 |

两种方式都开了的话，哪边的数据更新就显示哪边的。

### 第 1 步：装 Scriptable 和脚本

1. iPhone 上安装免费的 **Scriptable** 应用（App Store 里搜 Scriptable）。
2. 在 iPhone 浏览器里打开本项目的 [`ios/AgentUsage.js`](ios/AgentUsage.js)，点右上角的 **Raw**，全选、复制。
3. 打开 Scriptable，点 **+** 新建脚本，粘贴进去。
4. 点最上面的标题，把名字改成 **AgentUsage**。

### 第 2 步：选数据来源（A、B 选一个或都用）

**方式 A：电脑同步**

需要一台装好本小组件的 Mac 或 Windows 电脑，电脑和 iPhone 登录**同一个 Apple ID**，并且都打开了 **iCloud 云盘**。Windows 电脑要先装 **iCloud for Windows**（微软商店里免费下载），登录后勾选“iCloud 云盘”。

1. 电脑上的小组件运行几分钟后，iPhone 的“文件”应用 → iCloud 云盘里会出现一个 **AgentWidget** 文件夹，里面有 `agent-usage.json`。
2. 打开 Scriptable → 左上角的 **设置** → **File Bookmarks** → 添加一个书签 → 选择 iCloud 云盘里的 **AgentWidget** 文件夹 → 书签名字填 **`AgentWidget`**（大小写要一样）。

**方式 B：手机直连（不用电脑）**

1. 在 Scriptable 里点 **AgentUsage** 运行，会弹出一个菜单，选 **开启 Codex 手机直连（登录 ChatGPT）**。
2. 会打开 ChatGPT 的网页，**用邮箱登录**（Google、Apple 登录在这个网页里多半用不了）。登录好以后点左上角关掉网页。
3. 弹出“Codex 手机直连已开启”就成功了。
4. Claude 也一样：菜单里选 **开启 Claude 手机直连（登录 Claude）**，用邮箱登录 claude.ai。需要 Pro 或 Max 订阅。

几点说明：

- **Codex** 开启后，小组件会在后台自己刷新。ChatGPT 的登录大约 **10 天**过期（作者用免费账号实测），过期后小组件底部会出现一行红字提示，打开 Scriptable 运行一次 AgentUsage、选“刷新并预览”就续上了。
- **Claude** 只在你打开 Scriptable 运行 AgentUsage 时刷新，小组件显示最近一次的结果（Claude 网页的登录凭证读不到，没法在后台刷新）。
- 不想用了：运行 AgentUsage，菜单里选 **关闭手机直连**。

### 第 3 步：放到主屏幕或锁屏

- **主屏幕**：长按主屏幕空白处 → 左上角“编辑” → 添加小组件 → 找到 **Scriptable** → 选**中号** → 添加。然后长按这个小组件 → **编辑小组件** → Script 选 **AgentUsage**。
- **锁屏**：长按锁屏 → 自定 → 锁定屏幕 → 添加小组件 → Scriptable，同样选 AgentUsage。
  长方形显示 4 个额度，圆形显示 1 个，日期那一行显示一句欢迎语。

### 改欢迎语

中号小组件底部那一行、锁屏日期那一行的文字都可以改成你喜欢的话。

1. 在 Scriptable 里，点 AgentUsage 卡片右上角的 **···**，进入编辑（直接点卡片是运行，不是编辑）。
2. 在最上面找到 **欢迎语** 那一段，长这样：
   ```js
   const GREETINGS = {
     claude: { medium: "今天上班辛苦了，要不要泡一下脚？", lock: "✳ 上班辛苦了，泡个脚？" },
     gemini: { medium: "恭迎神临", lock: "✦ 恭迎神临" },
     codex:  { medium: "代码交给我", lock: "◈ 代码交给我" },
   }
   ```
   - `medium` 是中号小组件底部那句，`lock` 是锁屏日期那一行（锁屏地方小，尽量短；几句每小时轮换一次）。
   - **只改引号里面的字**。引号要用英文的 `"`，每行末尾的逗号不要删。
   - 不想要哪句，把引号里清空就行，比如 `medium: ""`。
3. 改完点左上角 **✕** 退出，会自动保存。运行一次看看效果。

> 以后用新版本的脚本覆盖时，改过的欢迎语会被换回默认的，记得先把自己的句子存一份。

### 要知道的几件事

- 小组件多久刷新一次是 iPhone 系统决定的，一般十几分钟到半小时一次。**打开 Scriptable 运行一次 AgentUsage，会马上刷新**。
- 用电脑同步时，**电脑关机或睡眠，手机上的数字就不会变**。
- 一直显示“还没有数据”：用电脑同步的，检查 iCloud 云盘里 AgentWidget 文件夹在不在、书签名字对不对；用手机直连的，运行 AgentUsage 重新开启一次。

---

## 只显示其中几家 / 调整顺序

默认是自动的：哪家有数据就显示哪家，再加上电量。想自己决定显示哪几家、按什么顺序：

**Mac**：打开“终端”，粘贴这行回车（按你想要的顺序写，`mac` 是电量，不想要就去掉）：

```bash
echo '{"show": ["mac", "claude", "codex"]}' > ~/.agent-widget/config.json
```

**Windows**：在开始菜单搜索 **PowerShell** 打开，粘贴这行回车（`pc` 是电量）：

```powershell
'{"show": ["pc", "claude", "codex"]}' | Set-Content "$env:USERPROFILE\.agent-widget\config.json"
```

几秒后生效。想恢复自动，把 `.agent-widget` 文件夹里的 `config.json` 删掉就行。

**iPhone**：长按小组件 → **编辑小组件** → **Parameter** 一栏填名字，用空格隔开，比如 `iphone claude codex`，或者只填 `codex`。清空就恢复自动。

能填的名字：`claude`、`gemini`、`codex`，以及电量（Mac 填 `mac`，Windows 填 `pc`，iPhone 填 `iphone`）。

---

## 常见问题

**圆环一直显示“—”**

- **Claude**：确认是官方 Pro / Max 订阅，并且在终端里运行过 `claude` 登录。
- **Gemini**：确认 Antigravity 应用开着，并且已经登录。
- **Codex**：确认用 ChatGPT 账号登录过 Codex（不是用 API key 登录）。
- 右键小组件 →“立即刷新”，等几秒再看。

还不行的话，导出一份日志发到 GitHub Issues（日志里只有“成功/失败”和原因，**没有登录令牌**）：

- **Mac**：在终端运行
  ```bash
  AGENT_WIDGET_DEBUG=1 python3 ~/.agent-widget/fetcher.py --force
  ```
- **Windows**：双击 `windows` 文件夹里的 `排查问题.bat`，会自动弹出日志。

**Claude 圆环很久不动了**

Claude Code 的登录会隔一段时间过期。在终端里打开一次 `claude`，登录会自动续上，圆环一两分钟内就恢复。Codex 同理，打开一次 Codex 就行。

**多久更新一次？**

Claude 和 Codex 最多每 2 分钟查一次（太频繁会被限制），Gemini 大约每分钟一次。电脑睡眠时不查。

**小组件挡住了别的东西**

按住小组件拖到别的位置，位置会被记住。

**换了新版本怎么更新？**

重新下载 ZIP，再装一次就行（Mac 双击 `安装.command`，Windows 双击 `安装.bat`），会自动覆盖旧版本。

---

## 隐私和原理

这个工具**不收集任何数据，也没有服务器**，所有东西都在你自己的设备上。电脑上读取的登录令牌只在内存里用一次，**不保存、不打印、不发给其他地方，也不会修改或刷新你的登录**。

| | Mac | Windows | 查询地址 |
| --- | --- | --- | --- |
| Claude | 钥匙串里的 “Claude Code-credentials” | `%USERPROFILE%\.claude\.credentials.json` | Anthropic 官方 `api.anthropic.com` |
| Codex | `~/.codex/auth.json` 或钥匙串里的 “Codex Auth” | `%USERPROFILE%\.codex\auth.json` 或凭据管理器 | OpenAI 官方 `chatgpt.com` |
| Gemini | Antigravity 开在本机的服务 | 同左 | 只连 `127.0.0.1`（你自己的电脑），不对外发请求 |

- 查到的额度存在 `.agent-widget` 文件夹里（Mac 在 `~/.agent-widget`，Windows 在 `%USERPROFILE%\.agent-widget`），并同步一份到 iCloud 云盘的 `AgentWidget` 文件夹给 iPhone 用。
- **iPhone 手机直连**：
  - 登录是在 Scriptable 自带的网页里，直接打开 ChatGPT、Claude 的官方网站，账号密码由你自己输入，脚本拿不到。
  - **Codex**：为了让小组件在后台刷新，会把 ChatGPT 网页的访问令牌存进**这台 iPhone 的钥匙串**（只在本机，不同步、不发给其他地方），只用来向 `chatgpt.com` 查额度。菜单里选“关闭手机直连”会删除它。
  - **Claude**：不保存任何登录凭证，只在已经登录的网页里查一次额度。
  - 手机查到的额度存在 Scriptable 的 iCloud 文件夹里（`agent-usage-phone.json`）。
- Mac 版安装时还会把 Claude Code 和 Antigravity 命令行版（`agy`）的状态栏接到本工具上，作为备用数据来源。如果你原来设置过状态栏，原来的显示会保留；配置文件会先备份，卸载时自动还原。

⚠️ 这三个查询接口都是**非官方的**（没有公开文档），官方更新后可能失效。失效时小组件不会崩，只是对应的圆环显示“—”，等本项目更新即可。

---

## 卸载

- **Mac**：双击 `卸载.command`，或在终端运行 `cd ~/Downloads/agent-widget-main && bash uninstall.sh`
- **Windows**：双击 `windows` 文件夹里的 `卸载.bat`
- **iPhone**：开过手机直连的，先运行 AgentUsage 选“关闭手机直连”（会删掉手机上存的登录令牌），再删掉主屏幕上的小组件和 Scriptable 里的 AgentUsage 脚本

电脑上卸载会删掉小组件、开机启动和 `.agent-widget` 数据文件夹。iCloud 云盘里的 `AgentWidget` 文件夹不会动，不需要的话可以自己删掉。

---

## 项目里都有什么

| 位置 | 内容 |
| --- | --- |
| `Sources/main.swift` | Mac 小组件主程序（SwiftUI + AppKit，含状态栏面板、原生网格吸附、Liquid Glass 与三家官方矢量图标） |
| `Resources/AppIcon.icns` | Mac 应用多分辨率图标（`AppIcon.png` 为 1024×1024 母版） |
| `Info.plist` / `build.sh` | Mac 应用元数据与单命令编译打包脚本 |
| `scripts/fetcher.py` | Mac 查询额度 |
| `scripts/collector.py` | Mac 状态栏采集（备用数据来源） |
| `windows/AgentWidget.cs` | Windows 版（界面和查询都在这一个文件里） |
| `ios/AgentUsage.js` | iPhone 小组件（Scriptable 脚本） |

## 致谢与许可

本项目基于 Kai 开源的 [`eros69991-beep/agent-widget`](https://github.com/eros69991-beep/agent-widget) 二次增强（重构了 macOS 桌面小组件拖拽、原生网格吸附、自动避让、状态栏双模式、Liquid Glass 液态玻璃质感、官方矢量图标与 App Icon）。

遵循 MIT 协议，随便用，保留署名即可。原作者：Kai
