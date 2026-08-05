# 新电脑终端配置提示词（可直接发给 Claude Code）

> 使用前把 `<你的代码目录>` 替换成实际路径。这段提示词已内置本仓库踩过的所有坑的规避措施。

---

我需要在新电脑上配置一个好用的命令行终端。请你帮我完成以下操作：

## 1. 安装 / 升级 Windows Terminal
- 先检查系统是否已有，有就升级，没有就安装
- 使用 `winget install --id Microsoft.WindowsTerminal --source winget`（**不要用 msstore 源**，容易证书报错）
- 如果安装时报错「文件被锁定 / 需要关闭应用」，说明当前终端会话占着旧版本。这时候的做法是：
  1. 直接去 GitHub 下载最新 MSIX bundle：`https://github.com/microsoft/terminal/releases/latest`
  2. 告诉我下载好的文件路径，然后**指导我关掉所有终端窗口，手动双击安装**
  3. 等我装完回来再继续配置

## 2. 配置 settings.json
安装完成后，更新配置文件，包含以下内容：
- 默认字体：**先检查系统可用字体**，优先 `Cascadia Code`，备选 `Consolas`（不要用 Cascadia Code PL，不是每台机器都有）
- 快捷键：Ctrl+C 复制、Ctrl+V 粘贴、Ctrl+Shift+T 新建标签、Ctrl+W 关闭标签、Ctrl+Shift+F 搜索
- 配置文件列表：CMD、PowerShell、Git Bash（Git Bash 路径用 `C:\Program Files\Git\bin\bash.exe --login -i`）
- 所有 profile 的启动目录设为 `<你的代码目录>`
- 深色配色方案（One Half Dark 风格）
- 关闭多标签页时弹出确认框（防止误关）

## 3. 设为默认终端
- 通过注册表或 Windows 设置将 Terminal 设为系统默认终端
- 这样以后从任何地方打开 CMD/PowerShell 都会自动进入 Terminal

---

> 附注给 Claude：如果你在 bash 里执行命令，变量赋值**不要**写成 `$var=...`（bash 赋值不加 `$` 前缀）。
