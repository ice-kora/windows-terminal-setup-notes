# Windows 终端问题修复记录：升级 Windows Terminal

> 解决 Windows CMD / PowerShell 的**老式控制台（`conhost.exe`）**带来的三个经典问题：
> `Ctrl+C` 意外退出窗口、`Ctrl+V` 无法粘贴、中文输入法打字看不见。
> 本仓库提供：**根因分析、完整手工步骤、防踩坑清单、可复用 AI 提示词，以及带只读预检的一键幂等脚本**。

## 快速选择使用方式

| 场景 | 推荐方式 | 入口 |
|------|----------|------|
| 交给 AI 编程助手（Claude Code / Codex / Cursor）全自动配置 | 复制提示词发送 | [reusable-prompt.md](reusable-prompt.md) |
| 不依赖 AI，直接在本机一键检查并安全合并配置 | 先 `-DryRun` 预检再执行 | [scripts/setup-wt.ps1](scripts/setup-wt.ps1) |
| 想看清每一步原理、手动修改配置 | 按下文第三节操作 | [settings.json.example](settings.json.example) |

---

## 一、症状

在 Windows 自带终端（CMD / PowerShell 经典窗口）里常见：

| 症状 | 具体表现 |
|------|----------|
| 窗口意外退出 | 按 `Ctrl+C` 中断前台程序后，整个终端窗口跟着关闭 |
| 无法粘贴 | `Ctrl+V` 没反应，只能用鼠标右键粘贴 |
| 输入看不见 | 英文正常，中文输入法打字不回显，按空格上屏后才突然出现 |

## 二、根因

这些症状**不是电脑坏了**，而是 Windows 沿用多年的**老式控制台主机（`conhost.exe`）**设计局限与历史缺陷：

| 症状 | 根因 |
|------|------|
| `Ctrl+C` 导致进程/窗口退出 | 老控制台默认未启用智能复制，`Ctrl+C` 直接发送中断信号（`SIGINT`）；若该窗口是直接启动单个程序打开的，进程退出后窗口随之关闭 |
| `Ctrl+V` 无法粘贴 | 老控制台历史默认不拦截 `Ctrl+V`，粘贴依赖右键菜单 |
| 中文输入看不到 | `conhost.exe` 对现代中文 IME（输入法编辑器）的组合串渲染存在长期缺陷 |

**核心方案**：升级并使用现代终端 **Windows Terminal**。
- 原生支持**智能复制（Smart Copy）**：有选中文本时 `Ctrl+C` 执行复制，**未选中文本时依然发送中断信号中断前台程序**（不会破坏 `Ctrl+C` 停服务的功能）。
- 原生支持 `Ctrl+V` 粘贴、多标签页/分屏、现代字体渲染和中文输入法正常回显。

> ⚠️ **最常见误区**：很多机器「已经装了 Windows Terminal 却根本没用上」——平时仍从旧的 CMD 快捷方式、IDE 或右键菜单进入，实际跑在 `conhost.exe` 里。安装/升级后务必**设为系统默认终端**。

---

## 三、完整操作流程

### 1. 诊断当前状态

在 **PowerShell** 中运行：

```powershell
# 1) 检查 Windows Terminal 是否安装及版本
Get-AppxPackage -Name Microsoft.WindowsTerminal | Select-Object Name, Version

# 2) 检查当前是否真的运行在 Windows Terminal 里（有 GUID 输出=在，空=仍在老式 conhost）
$env:WT_SESSION

# 3) 检查系统默认终端委托是否已成对生效
reg query "HKCU\Console\%%Startup"
```

> 若当前在 **CMD** 窗口里，第 2 步改用：`echo %WT_SESSION%`（PowerShell 的 `$env:WT_SESSION` 在 CMD 里会原样打印文本）。

### 2. 安装或升级 Windows Terminal

**注意：无论是 `upgrade` 还是 `install`，都务必加 `--source winget`**，避免走 `msstore` 源触发证书错误：

```powershell
# 已安装 → 升级
winget upgrade --id Microsoft.WindowsTerminal --source winget --accept-package-agreements --accept-source-agreements

# 未安装 → 安装
winget install --id Microsoft.WindowsTerminal --source winget --accept-package-agreements --accept-source-agreements
```

### 3. 若升级报「文件被锁定 / 需要关闭应用」

旧版本装在 `C:\Program Files\WindowsApps\`，**当前运行中的终端进程占着旧版文件**，导致 `winget` 升级被阻止。解决方法：

1. 前往 GitHub Releases 下载最新 `.msixbundle` 安装包：`https://github.com/microsoft/terminal/releases/latest`
2. **关闭所有终端窗口**
3. 双击 `.msixbundle` 完成安装
4. 重新打开终端继续配置

### 4. 配置 `settings.json`

配置文件默认位置：

```text
%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json
```

#### 方式 A：一键幂等脚本（推荐，自动备份 + 增量合并 + 动态探测路径）

```powershell
# 1) 只读预检（不改任何文件和注册表，先看探测结果）
.\scripts\setup-wt.ps1 -DryRun

# 2) 确认无误后执行（把 D:\workspace 换成你的代码目录，不传则默认 ~）
.\scripts\setup-wt.ps1 -StartingDirectory "D:\workspace"
```

脚本会自动完成：备份旧配置（`settings.json.bak.<时间戳>`）、保留已有的 WSL / PowerShell 7 / VS Profile、按 `Cascadia Code → Cascadia Mono → Consolas` 降级选字体、通过 `Get-Command git` 动态探测 Git Bash 路径、写入新版 Schema 配置并设置默认终端。

#### 方式 B：手动配置（对照 [settings.json.example](settings.json.example)）

> 建议先备份原 `settings.json`，再按需合并字段；不要直接整文件覆盖而丢掉系统自动生成的 WSL / VS / PowerShell 7 Profile。

关键字段说明（适配 **Windows Terminal 1.22+ / 1.24** 新版 Schema，纯标准 JSON 无注释）：

| 配置项 | 推荐值 | 说明 |
|--------|--------|------|
| `defaultProfile` | PowerShell 7 GUID（若未装则用 PowerShell 5.1 / CMD） | PowerShell 7（`pwsh`）对 UTF-8 中文与现代 CLI 兼容性最好 |
| `profiles.defaults.colorScheme` | `"One Half Dark"` | **必须在此处绑定**，只在 `schemes` 里定义不会生效 |
| `profiles.defaults.font` | `{ "face": "Cascadia Code", "size": 12 }` | 优先 `Cascadia Code`，缺失降级 `Consolas`；**不要用 `Cascadia Code PL`**；不要再用已弃用的顶层 `fontSize` |
| `profiles.defaults.startingDirectory` | `"~"` 或你的代码目录 | 所有 Profile 继承，无需逐个重复写 |
| `warning.confirmCloseAllTabs` | `true` | 新版防误关字段（旧版 `confirmCloseAllTabs` 已迁移） |
| `keybindings` | `Terminal.CopyToClipboard` / `PasteFromClipboard` 等 | 新版使用顶层 `keybindings` + 内置动作 ID（替代旧版 `actions[].keys`） |
| Git Bash `commandline` | 通过 `(Get-Command git).Source` 反推 `<GitRoot>\bin\bash.exe --login -i` | 不要写死 `C:\Program Files\Git`，很多机器装在 `D:\` 或 Scoop 目录 |

> **可选增强（中文防乱码）**：若在 PowerShell 5.1 / CMD 下跑开发 CLI 仍偶发中文乱码，优先切换到 PowerShell 7（`pwsh`），或在 PowerShell `$PROFILE` 中补充：
> ```powershell
> [Console]::InputEncoding  = [System.Text.UTF8Encoding]::new($false)
> [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
> ```

### 5. 设为系统默认终端

- **方式 A（图形界面）**：Windows Terminal → `Ctrl+,` → **启动** → **默认终端应用程序** → 选择 **Windows Terminal** → 保存。
- **方式 B（PowerShell 注册表命令）**：**必须成对写入 `DelegationConsole` 和 `DelegationTerminal` 两个键值**：

```powershell
reg add "HKCU\Console\%%Startup" /f /v DelegationConsole /d "{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}"
reg add "HKCU\Console\%%Startup" /f /v DelegationTerminal /d "{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}"
```

> ⚠️ 以上命令适用于 **PowerShell** 或交互式 CMD；如果放进 `.bat` / `.cmd` 批处理脚本，`%%` 会被转义成单 `%`，需写成 `HKCU\Console\%%%%Startup`。

### 6. 验证

1. `Win+R` → 输入 `cmd` 或 `wt` → 回车，确认自动在 **Windows Terminal** 中打开
2. 运行 `$env:WT_SESSION`（PowerShell）或 `echo %WT_SESSION%`（CMD），确认输出非空 GUID
3. 验证 `Ctrl+C`（选区复制 / 无选区中断）、`Ctrl+V` 粘贴、中文输入法正常回显
4. 点击顶部 `+` 旁下拉箭头，确认各 Profile（PowerShell 7 / PowerShell 5.1 / CMD / Git Bash）均可正常启动
5. 验证 `Ctrl+Shift+T` 新建标签、`Ctrl+W` 关闭标签、`Ctrl+Shift+F` 搜索

---

## 四、踩坑清单

### 终端安装与配置踩坑

| # | 坑 | 原因 | 正确做法 |
|---|-----|------|----------|
| 1 | `winget` 走 `msstore` 源**证书报错** | 国内网络 / 证书链问题 | `install` 和 `upgrade` **都要加 `--source winget`** |
| 2 | 升级时**文件被锁定**装不上 | 当前终端进程占着旧版本文件 | 关闭所有终端窗口，改用 GitHub Releases `.msixbundle` 手动双击安装 |
| 3 | 升级后 **`settings.json` 被重置** | 新旧版配置迁移或手动覆盖 | 升级完成后先备份旧文件，再增量合并 |
| 4 | 启动弹「找不到 **Cascadia Code PL** 字体」 | `PL` 变体并非每台机器预装 | 动态检测，优先 `Cascadia Code`，降级 `Cascadia Mono` / `Consolas` |
| 5 | 只写了 `DelegationConsole` 导致默认终端未完全生效 | Windows 终端委托需要控制台与终端双键成对配置 | 同时写入 `DelegationConsole` 和 `DelegationTerminal` |
| 6 | 写了 `schemes` 但深色主题不生效 | `profiles.defaults` 忘了指定 `"colorScheme": "One Half Dark"` | 在 `profiles.defaults` 中显式绑定 `colorScheme` |
| 7 | Git Bash 打不开（找不到路径） | 写死了 `C:\Program Files\Git\...`，但实际装在其他盘 | 通过 `(Get-Command git).Source` 动态反推路径 |
| 8 | 自动化脚本解析 `settings.json` 报语法错误 | 文件含 `//` 注释（JSONC），标准 JSON 解析器不认 | 模板保持纯标准 JSON；脚本读取已有文件前先剥离注释 |
| 9 | 旧版 `actions[].keys` / `fontSize` / `confirmCloseAllTabs` 触发重写 | Windows Terminal 1.22+ 已演进配置 Schema | 新配置直接使用 `keybindings`、`font.size`、`warning.confirmCloseAllTabs` |

### 交给 AI 编程助手执行时的避坑提醒

- **bash 变量赋值别加 `$`**：AI 在 Git Bash 中拼命令时偶尔误写 `$var=...` 导致语法报错，已在 [reusable-prompt.md](reusable-prompt.md) 末尾显式约束。
- **注册表与 Appx 命令走 PowerShell**：不要在 bash 里反复转义 `%%Startup` 和反斜杠，直接调 PowerShell 执行更稳。

---

## 五、相关文件

| 文件 | 用途 |
|------|------|
| [reusable-prompt.md](reusable-prompt.md) | 新电脑一键配置提示词（适配 Claude Code / Codex / Cursor，含备份、动态探测与验收） |
| [scripts/setup-wt.ps1](scripts/setup-wt.ps1) | 幂等配置脚本（兼容 PowerShell 5.1 / 7+，支持 `-DryRun` 只读预检） |
| [settings.json.example](settings.json.example) | 纯标准 JSON 的新版 Schema（1.22+）完整配置示例 |
| [LICENSE](LICENSE) | MIT License |
