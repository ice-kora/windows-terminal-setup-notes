# 新电脑终端配置提示词（适用于 Claude Code / Codex / Cursor 等 AI 编程助手）

> 使用前可按需将 `<你的代码目录>` 替换为实际工作目录（若不指定，保留 `~` 即可）。
> 本提示词已内置实测踩坑规避、备份回滚、动态路径探测与自动验收。

---

我需要在新电脑上配置一个现代、稳定、对中文输入和开发 CLI 友好的 Windows 命令行终端。请严格按以下步骤执行，**不要跳过备份和验收**：

## 1. 诊断与安装 / 升级 Windows Terminal
- 先检查当前 Windows Terminal 安装状态与版本：
  `Get-AppxPackage -Name Microsoft.WindowsTerminal | Select-Object Name, Version`
- 已安装则升级，未安装则安装；**无论是 install 还是 upgrade，都必须带 `--source winget`**（不要走 `msstore` 源，国内网络容易触发证书报错）：
  - 升级：`winget upgrade --id Microsoft.WindowsTerminal --source winget --accept-package-agreements --accept-source-agreements`
  - 安装：`winget install --id Microsoft.WindowsTerminal --source winget --accept-package-agreements --accept-source-agreements`
- 如果报错「文件被锁定 / 需要关闭应用」，说明当前终端会话占着旧版本文件。此时请：
  1. 从 `https://github.com/microsoft/terminal/releases/latest` 获取最新 `.msixbundle` 安装包链接或帮我下载到下载目录
  2. 告诉我文件路径，并提示我**关闭所有终端窗口后手动双击安装**
  3. 等我装完回来后再继续第 2 步

## 2. 备份并增量合并 `settings.json`
配置文件路径：`%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json`

执行要求：
1. **先备份**：若原文件存在，先复制为 `settings.json.bak.<时间戳>`，切勿直接覆盖丢失原配置。
2. **保留系统自动发现的 Profile**：增量合并而非整文件重写，保留已有的 WSL、Visual Studio Developer Prompt、PowerShell 7 等配置项。
3. **动态探测本机环境（禁止硬编码路径和字体）**：
   - **字体**：先检测系统已安装字体，按 `Cascadia Code` → `Cascadia Mono` → `Consolas` 顺序降级选择（**不要用 `Cascadia Code PL`**，部分机器未装会弹窗报错）。
   - **Git Bash**：通过 `(Get-Command git -ErrorAction SilentlyContinue).Source` 反推 Git 安装根目录，确认 `<GitRoot>\bin\bash.exe` 真实存在后再添加或更新 Git Bash Profile（不要写死 `C:\Program Files\Git`）。
   - **默认 Profile**：若本机已安装 PowerShell 7（`pwsh.exe`），优先设为默认 Profile（`{574e775e-4f2a-5b96-ac1e-a2962a402336}`）；否则使用 Windows PowerShell 或 CMD。
4. **使用新版 Windows Terminal（1.22+）Schema 写入纯标准 JSON（不带 `//` 注释）**：
   - `profiles.defaults`：
     - `"colorScheme": "One Half Dark"`（确保在 `defaults` 中实际启用，而不只是在 `schemes` 里定义）
     - `"font": { "face": "<探测到的字体>", "size": 12 }`（不要用已弃用的顶层 `fontSize`）
     - `"cursorShape": "bar"`
     - `"startingDirectory": "<你的代码目录>"`（若未指定则用 `"~"`）
   - `warning.confirmCloseAllTabs`: `true`（防误关多标签）
   - `copyOnSelect`: `false`，`copyFormatting`: `"none"`
   - `keybindings`（使用内置动作 ID，避免重复条目）：
     - `ctrl+c` / `ctrl+shift+c` → `Terminal.CopyToClipboard`（智能复制：有选区时复制，无选区时仍发送中断信号）
     - `ctrl+v` / `ctrl+shift+v` → `Terminal.PasteFromClipboard`
     - `ctrl+shift+f` → `Terminal.FindText`
     - `ctrl+shift+t` → `Terminal.OpenNewTab`
     - `ctrl+shift+n` → `Terminal.OpenNewWindow`
     - `ctrl+w` → `Terminal.ClosePane`
     - `alt+shift+d` → `Terminal.DuplicatePaneAuto`

## 3. 设为系统默认终端
在 PowerShell 中成对写入两个注册表键值（**缺一不可**）：
```powershell
reg add "HKCU\Console\%%Startup" /f /v DelegationConsole /d "{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}"
reg add "HKCU\Console\%%Startup" /f /v DelegationTerminal /d "{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}"
```

## 4. 自动验收并输出核验表
完成后请逐项运行命令核验，并把真实结果汇总给我：
1. `settings.json` 通过标准 JSON 解析（无语法错误），并列出备份文件路径
2. 已生效的默认 Profile、字体、配色方案及启动目录
3. 配置中每个显式 `commandline` 指向的可执行文件在磁盘上真实存在
4. `reg query "HKCU\Console\%%Startup"` 同时显示正确的 `DelegationConsole` 和 `DelegationTerminal`

---

> 附注给 AI 编程助手：
> 1. 若在 Git Bash / bash 环境中执行命令，变量赋值**不要**写成 `$var=...`（bash 赋值不加 `$` 前缀）。
> 2. 涉及 Windows 注册表和 `Get-AppxPackage` 的步骤，优先直接在 PowerShell 中执行，避免跨 Shell 转义 `%` 和 `\` 出错。
