# Windows 终端问题修复记录：升级 Windows Terminal

> 解决 Windows CMD / PowerShell 的**老式控制台（conhost.exe）**带来的三个经典问题：
> `Ctrl+C` 杀进程退出窗口、`Ctrl+V` 无法粘贴、中文键盘输入看不见。
> 完整记录踩坑过程，并提供新电脑可复用的配置提示词。

## 一、症状

在 Windows 自带终端（CMD / PowerShell 经典窗口）里出现：

| 症状 | 具体表现 |
|------|----------|
| 窗口直接退出 | 按 `Ctrl+C` 后程序中断，整个窗口跟着关闭 |
| 无法粘贴 | `Ctrl+V` 没反应，只能用鼠标右键粘贴 |
| 输入看不见 | 键盘打字没显示，按空格之后才出现 |

## 二、根因

这些症状**不是电脑坏了**，而是 Windows 自带的**老式控制台主机（conhost.exe）**的工作逻辑问题：

| 症状 | 根因 |
|------|------|
| Ctrl+C 导致进程退出 | 老控制台把 `Ctrl+C` 当作「中断信号」而非「复制」，中断信号波及会话主进程，窗口随之关闭 |
| Ctrl+V 无法粘贴 | 老控制台不认这个快捷键，默认粘贴方式是鼠标右键 |
| 键盘输入看不到 | 老控制台对中文输入法渲染有 bug |

**核心方案**：改用现代终端 **Windows Terminal**。Windows Terminal 原生支持 Ctrl+C/V 复制粘贴、对中文输入法兼容性好。

> ⚠️ 注意：很多机器「装了 Windows Terminal 却没用」——平时仍从旧的 CMD 快捷方式/右键菜单进入，实际跑在老式 conhost 里。升级后务必**设为默认终端**，否则问题依旧。

## 三、完整操作流程

### 1. 诊断

```powershell
# Windows Terminal 是否安装、什么版本
Get-AppxPackage -Name Microsoft.WindowsTerminal | Select-Object Name, Version

# 当前是否真的运行在 Windows Terminal 里（有输出=在，空=还在老式 conhost）
echo $env:WT_SESSION
```

### 2. 升级 Windows Terminal

```powershell
# 已装 → 升级
winget upgrade --id Microsoft.WindowsTerminal

# 没装 → 安装（务必 --source winget，别走 msstore 源，国内证书会报错）
winget install --id Microsoft.WindowsTerminal --source winget --accept-package-agreements --accept-source-agreements
```

### 3. 若安装报「文件被锁定 / 需要关闭应用」

旧版本装在 `C:\Program Files\WindowsApps\`，**当前正在运行的终端会话占着文件**，导致升级被阻止。解决：

1. 去 GitHub Releases 下载最新安装包：`https://github.com/microsoft/terminal/releases/latest`（`.msixbundle` 文件）
2. **关闭所有终端窗口**
3. 双击 `.msixbundle` 安装
4. 重新打开

### 4. 配置 settings.json

升级后旧配置可能被重置，需要重写。文件位置：

```
%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json
```

配置要点（完整示例见 [settings.json.example](settings.json.example)）：

- **默认字体**：先检查系统可用字体，优先 `Cascadia Code`，备选 `Consolas`（**不要用 `Cascadia Code PL`**，PL 变体不是每台机器都有，会导致启动弹字体报错）
- **快捷键**：`Ctrl+C` 复制、`Ctrl+V` 粘贴、`Ctrl+Shift+T` 新建标签、`Ctrl+W` 关闭标签、`Ctrl+Shift+F` 搜索
- **配置文件列表**：CMD、PowerShell、Git Bash
  - Git Bash 路径：`C:\Program Files\Git\bin\bash.exe --login -i`
- **启动目录**：你的代码目录
- **配色**：One Half Dark 等深色主题
- **防误关**：`confirmCloseAllTabs: true`

### 5. 设为默认终端

方式 A（设置界面）：Windows Terminal → `Ctrl+,` → **启动** → **默认终端应用程序** → 选 **Windows Terminal**

方式 B（注册表）：

```powershell
reg add "HKCU\Console\%%Startup" /f /v DelegationConsole /d "{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}"
```

这样以后从任何地方打开 CMD / PowerShell 都会自动进入 Windows Terminal。

### 6. 验证

1. `Win+R` → 输入 `wt` → 回车
2. 测试 `Ctrl+C` / `Ctrl+V` 复制粘贴
3. 点顶部 `+` 旁边的下拉箭头 → 可切换 CMD / PowerShell / Git Bash
4. `Ctrl+Shift+T` 新建标签、`Ctrl+W` 关闭标签

## 四、踩坑清单

| # | 坑 | 原因 | 正确做法 |
|---|-----|------|----------|
| 1 | `winget` 走 msstore 源**证书报错** | 国内网络 / 证书链问题 | 用 `--source winget` |
| 2 | 安装时**文件被锁定**装不上 | 当前终端会话占着旧版本文件 | 先关所有终端窗口，再手动双击安装包 |
| 3 | 升级后 **settings.json 被重置** | 新旧版配置格式不兼容 | 升级完成后再写配置 |
| 4 | 启动弹「找不到 **Cascadia Code PL** 字体」 | PL 变体不是每台机器都有 | 用 `Cascadia Code` 或降级 `Consolas` |
| 5 | bash 变量赋值 `$var=...` 语法报错 | bash 里变量赋值不加 `$` 前缀 | 提示词里明确提醒 Claude |

## 五、相关文件

- [settings.json.example](settings.json.example) — 可直接使用的完整配置示例
- [reusable-prompt.md](reusable-prompt.md) — 新电脑一键配置的提示词（发给 Claude Code）
