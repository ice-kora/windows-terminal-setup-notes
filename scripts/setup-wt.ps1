<#
.SYNOPSIS
    Idempotent Windows Terminal configuration helper (Windows Terminal 1.22+ / PowerShell 5.1 & 7+).

.DESCRIPTION
    Detects installed fonts, PowerShell 7, and Git Bash dynamically; backs up and
    incrementally merges Windows Terminal settings.json (preserving WSL / VS / custom
    profiles); and configures Windows Terminal as the system default terminal via
    HKCU\Console\%%Startup (both DelegationConsole and DelegationTerminal).

.PARAMETER StartingDirectory
    Default starting directory for profiles. Use "~" for user home, or an existing path.

.PARAMETER PreferredDefault
    Preferred default profile: auto (pwsh -> powershell), pwsh, powershell, cmd, or gitbash.

.PARAMETER SkipDefaultTerminal
    Skip writing HKCU\Console\%%Startup registry keys.

.PARAMETER DryRun
    Read-only preflight inspection. Prints detected environment and planned changes
    without modifying any files or registry keys.

.EXAMPLE
    .\scripts\setup-wt.ps1 -DryRun

.EXAMPLE
    .\scripts\setup-wt.ps1 -StartingDirectory "D:\workspace"
#>
[CmdletBinding()]
param(
    [string]$StartingDirectory = "~",

    [ValidateSet("auto", "pwsh", "powershell", "cmd", "gitbash")]
    [string]$PreferredDefault = "auto",

    [switch]$SkipDefaultTerminal,

    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Rationale: Windows Terminal stable delegation GUIDs for HKCU\Console\%%Startup.
$WT_DELEGATION_CONSOLE  = "{2EACA947-7F5F-4CFA-BA87-8F7FBEEFBE69}"
$WT_DELEGATION_TERMINAL = "{E12CFF52-A866-4C77-9A90-F570A7AA2C6B}"

$GUID_PWSH       = "{574e775e-4f2a-5b96-ac1e-a2962a402336}"
$GUID_POWERSHELL = "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}"
$GUID_CMD        = "{0caa0dad-35be-5f56-a8ff-afceeeaa6101}"
$GUID_GITBASH    = "{2eceb31a-40d7-4f0e-9da1-7a7e7b27a1c3}"

function Set-JsonProperty {
    param(
        [Parameter(Mandatory = $true)][psobject]$Object,
        [Parameter(Mandatory = $true)][string]$Name,
        [AllowNull()]$Value
    )
    # Rationale: Works identically on Windows PowerShell 5.1 and PowerShell 7+ without -AsHashtable.
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function Remove-JsonComments {
    param([string]$Text)
    # Rationale: Windows Terminal accepts JSONC, but PowerShell 5.1 ConvertFrom-Json rejects // and /* */ comments.
    $sb = New-Object System.Text.StringBuilder
    $inString = $false
    $escaped = $false
    $i = 0
    $len = $Text.Length

    while ($i -lt $len) {
        $ch = $Text[$i]
        if ($inString) {
            [void]$sb.Append($ch)
            if ($escaped) {
                $escaped = $false
            } elseif ($ch -eq '\') {
                $escaped = $true
            } elseif ($ch -eq '"') {
                $inString = $false
            }
            $i++
            continue
        }

        if ($ch -eq '"') {
            $inString = $true
            [void]$sb.Append($ch)
            $i++
            continue
        }

        if ($ch -eq '/' -and ($i + 1) -lt $len -and $Text[$i + 1] -eq '/') {
            $i += 2
            while ($i -lt $len -and $Text[$i] -ne "`n") { $i++ }
            continue
        }

        if ($ch -eq '/' -and ($i + 1) -lt $len -and $Text[$i + 1] -eq '*') {
            $i += 2
            while (($i + 1) -lt $len -and -not ($Text[$i] -eq '*' -and $Text[$i + 1] -eq '/')) { $i++ }
            $i += 2
            continue
        }

        [void]$sb.Append($ch)
        $i++
    }

    return $sb.ToString()
}

function Get-BestAvailableFont {
    $candidates = @("Cascadia Code", "Cascadia Mono", "Consolas")
    $installed = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $fonts = New-Object System.Drawing.Text.InstalledFontCollection
        foreach ($f in $fonts.Families) {
            [void]$installed.Add($f.Name)
        }
        $fonts.Dispose()
    } catch {
        # Fallback: inspect Windows font registry entries when System.Drawing is unavailable.
        foreach ($regPath in @(
            "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts",
            "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"
        )) {
            if (Test-Path $regPath) {
                $props = (Get-ItemProperty -Path $regPath).PSObject.Properties
                foreach ($p in $props) {
                    foreach ($c in $candidates) {
                        if ($p.Name -like "*$c*") { [void]$installed.Add($c) }
                    }
                }
            }
        }
    }

    foreach ($c in $candidates) {
        if ($installed.Contains($c)) { return $c }
    }
    return "Consolas"
}

function Find-GitBash {
    $roots = New-Object System.Collections.Generic.List[string]

    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($gitCmd -and $gitCmd.Source) {
        # Typical path: <GitRoot>\cmd\git.exe or <GitRoot>\bin\git.exe
        $parent1 = Split-Path -Path $gitCmd.Source -Parent
        $parent2 = Split-Path -Path $parent1 -Parent
        if ($parent2) { $roots.Add($parent2) }
    }

    foreach ($fallback in @("C:\Program Files\Git", "C:\Program Files (x86)\Git")) {
        if (-not $roots.Contains($fallback)) { $roots.Add($fallback) }
    }

    foreach ($root in $roots) {
        $bashExe = Join-Path $root "bin\bash.exe"
        if (Test-Path $bashExe) {
            $iconPath = Join-Path $root "mingw64\share\git\git-for-windows.ico"
            return [pscustomobject]@{
                Root        = $root
                BashExe     = $bashExe
                CommandLine = "$bashExe --login -i"
                Icon        = $(if (Test-Path $iconPath) { $iconPath } else { $null })
            }
        }
    }
    return $null
}

function Get-WtSettingsPath {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"),
        (Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\settings.json")
    )
    foreach ($p in $candidates) {
        if (Test-Path $p) { return $p }
    }
    return $candidates[0]
}

function Get-RegistryDefaultTerminal {
    $result = [ordered]@{
        DelegationConsole  = $null
        DelegationTerminal = $null
    }
    $raw = & reg.exe query "HKCU\Console\%%Startup" 2>$null
    if ($LASTEXITCODE -eq 0 -and $raw) {
        foreach ($line in $raw) {
            if ($line -match '^\s*DelegationConsole\s+REG_SZ\s+(\S+)') {
                $result.DelegationConsole = $Matches[1]
            }
            if ($line -match '^\s*DelegationTerminal\s+REG_SZ\s+(\S+)') {
                $result.DelegationTerminal = $Matches[1]
            }
        }
    }
    return [pscustomobject]$result
}

# --- 1. Validate parameters ---
if ($StartingDirectory -ne "~" -and -not (Test-Path -LiteralPath $StartingDirectory -PathType Container)) {
    throw "StartingDirectory does not exist: $StartingDirectory"
}

# --- 2. Preflight detection ---
$wtPkg = Get-AppxPackage -Name Microsoft.WindowsTerminal -ErrorAction SilentlyContinue | Select-Object -First 1
$wtVersion = if ($wtPkg) { $wtPkg.Version.ToString() } else { "Not detected (Appx)" }
$settingsPath = Get-WtSettingsPath
$selectedFont = Get-BestAvailableFont
$pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
$pwshPath = if ($pwshCmd) { $pwshCmd.Source } elseif (Test-Path "C:\Program Files\PowerShell\7\pwsh.exe") { "C:\Program Files\PowerShell\7\pwsh.exe" } else { $null }
$gitBash = Find-GitBash
$regBefore = Get-RegistryDefaultTerminal

Write-Host "=== Windows Terminal Environment Preflight ===" -ForegroundColor Cyan
Write-Host ("WT Version        : {0}" -f $wtVersion)
Write-Host ("In WT Session     : {0}" -f ([bool]$env:WT_SESSION))
Write-Host ("Settings Path     : {0} (exists={1})" -f $settingsPath, (Test-Path $settingsPath))
Write-Host ("Selected Font     : {0}" -f $selectedFont)
Write-Host ("PowerShell 7      : {0}" -f $(if ($pwshPath) { $pwshPath } else { "Not installed" }))
Write-Host ("Git Bash          : {0}" -f $(if ($gitBash) { $gitBash.BashExe } else { "Not installed" }))
Write-Host ("DelegationConsole : {0}" -f $(if ($regBefore.DelegationConsole) { $regBefore.DelegationConsole } else { "<unset>" }))
Write-Host ("DelegationTerminal: {0}" -f $(if ($regBefore.DelegationTerminal) { $regBefore.DelegationTerminal } else { "<unset>" }))

if (-not $wtPkg -and -not (Test-Path $settingsPath)) {
    Write-Warning "Windows Terminal does not appear to be installed. Install first via:"
    Write-Warning "  winget install --id Microsoft.WindowsTerminal --source winget --accept-package-agreements --accept-source-agreements"
    if ($DryRun) { exit 0 }
    throw "Windows Terminal not installed."
}

# --- 3. Load & incrementally merge settings.json ---
$settings = $null
if (Test-Path $settingsPath) {
    $rawJson = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8
    $cleanJson = Remove-JsonComments -Text $rawJson
    $settings = $cleanJson | ConvertFrom-Json
} else {
    $settings = [pscustomobject]@{}
}

Set-JsonProperty -Object $settings -Name '$help' -Value "https://aka.ms/terminal-documentation"
Set-JsonProperty -Object $settings -Name '$schema' -Value "https://aka.ms/terminal-profiles-schema"
Set-JsonProperty -Object $settings -Name "copyOnSelect" -Value $false
Set-JsonProperty -Object $settings -Name "copyFormatting" -Value "none"
Set-JsonProperty -Object $settings -Name "warning.confirmCloseAllTabs" -Value $true

if (-not ($settings.PSObject.Properties.Name -contains "actions")) {
    Set-JsonProperty -Object $settings -Name "actions" -Value @()
}

# Merge keybindings idempotently (WT 1.22+ schema)
$desiredBindings = @(
    @{ id = "Terminal.CopyToClipboard";    keys = "ctrl+c" },
    @{ id = "Terminal.CopyToClipboard";    keys = "ctrl+shift+c" },
    @{ id = "Terminal.PasteFromClipboard"; keys = "ctrl+v" },
    @{ id = "Terminal.PasteFromClipboard"; keys = "ctrl+shift+v" },
    @{ id = "Terminal.FindText";           keys = "ctrl+shift+f" },
    @{ id = "Terminal.OpenNewTab";         keys = "ctrl+shift+t" },
    @{ id = "Terminal.OpenNewWindow";      keys = "ctrl+shift+n" },
    @{ id = "Terminal.ClosePane";          keys = "ctrl+w" },
    @{ id = "Terminal.DuplicatePaneAuto";  keys = "alt+shift+d" }
)

$existingBindings = New-Object System.Collections.Generic.List[object]
if ($settings.PSObject.Properties.Name -contains "keybindings" -and $settings.keybindings) {
    foreach ($kb in $settings.keybindings) { $existingBindings.Add($kb) }
}
foreach ($target in $desiredBindings) {
    $found = $false
    foreach ($kb in $existingBindings) {
        $kbKeys = if ($kb.PSObject.Properties.Name -contains "keys") { [string]$kb.keys } else { "" }
        if ($kbKeys.ToLowerInvariant() -eq $target.keys.ToLowerInvariant()) {
            Set-JsonProperty -Object $kb -Name "id" -Value $target.id
            $found = $true
            break
        }
    }
    if (-not $found) {
        $existingBindings.Add([pscustomobject]@{
            id   = $target.id
            keys = $target.keys
        })
    }
}
Set-JsonProperty -Object $settings -Name "keybindings" -Value @($existingBindings.ToArray())

# Merge profiles.defaults
if (-not ($settings.PSObject.Properties.Name -contains "profiles") -or -not $settings.profiles) {
    Set-JsonProperty -Object $settings -Name "profiles" -Value ([pscustomobject]@{})
}
if (-not ($settings.profiles.PSObject.Properties.Name -contains "defaults") -or -not $settings.profiles.defaults) {
    Set-JsonProperty -Object $settings.profiles -Name "defaults" -Value ([pscustomobject]@{})
}
$defaults = $settings.profiles.defaults
Set-JsonProperty -Object $defaults -Name "colorScheme" -Value "One Half Dark"
Set-JsonProperty -Object $defaults -Name "cursorShape" -Value "bar"
Set-JsonProperty -Object $defaults -Name "startingDirectory" -Value $StartingDirectory

$fontObj = if ($defaults.PSObject.Properties.Name -contains "font" -and $defaults.font) {
    $defaults.font
} else {
    [pscustomobject]@{}
}
Set-JsonProperty -Object $fontObj -Name "face" -Value $selectedFont
Set-JsonProperty -Object $fontObj -Name "size" -Value 12
Set-JsonProperty -Object $defaults -Name "font" -Value $fontObj

# Remove deprecated top-level fontSize if present to prevent conflict with font.size
if ($defaults.PSObject.Properties.Name -contains "fontSize") {
    $defaults.PSObject.Properties.Remove("fontSize")
}

# Preserve existing profiles and upsert Git Bash (if installed)
$profileList = New-Object System.Collections.Generic.List[object]
if ($settings.profiles.PSObject.Properties.Name -contains "list" -and $settings.profiles.list) {
    foreach ($p in $settings.profiles.list) { $profileList.Add($p) }
}

$gitBashGuid = $GUID_GITBASH
if ($gitBash) {
    $existingGit = $null
    foreach ($p in $profileList) {
        $pName = if ($p.PSObject.Properties.Name -contains "name") { [string]$p.name } else { "" }
        $pGuid = if ($p.PSObject.Properties.Name -contains "guid") { [string]$p.guid } else { "" }
        if ($pGuid -eq $GUID_GITBASH -or $pName -eq "Git Bash") {
            $existingGit = $p
            if ($pGuid) { $gitBashGuid = $pGuid }
            break
        }
    }
    if ($existingGit) {
        Set-JsonProperty -Object $existingGit -Name "commandline" -Value $gitBash.CommandLine
        if ($gitBash.Icon) { Set-JsonProperty -Object $existingGit -Name "icon" -Value $gitBash.Icon }
        Set-JsonProperty -Object $existingGit -Name "hidden" -Value $false
    } else {
        $newGit = [pscustomobject]@{
            guid        = $GUID_GITBASH
            name        = "Git Bash"
            commandline = $gitBash.CommandLine
            tabTitle    = "Git Bash"
            hidden      = $false
        }
        if ($gitBash.Icon) { Set-JsonProperty -Object $newGit -Name "icon" -Value $gitBash.Icon }
        $profileList.Add($newGit)
    }
}
Set-JsonProperty -Object $settings.profiles -Name "list" -Value @($profileList.ToArray())

# Resolve defaultProfile
$targetDefaultGuid = switch ($PreferredDefault) {
    "pwsh"       { if ($pwshPath) { $GUID_PWSH } else { throw "PreferredDefault=pwsh requested, but pwsh was not found." } }
    "powershell" { $GUID_POWERSHELL }
    "cmd"        { $GUID_CMD }
    "gitbash"    { if ($gitBash) { $gitBashGuid } else { throw "PreferredDefault=gitbash requested, but Git Bash was not found." } }
    default      { if ($pwshPath) { $GUID_PWSH } else { $GUID_POWERSHELL } }
}
Set-JsonProperty -Object $settings -Name "defaultProfile" -Value $targetDefaultGuid

# Ensure "One Half Dark" scheme exists (non-destructive if already customized)
$schemesList = New-Object System.Collections.Generic.List[object]
$hasScheme = $false
if ($settings.PSObject.Properties.Name -contains "schemes" -and $settings.schemes) {
    foreach ($s in $settings.schemes) {
        $schemesList.Add($s)
        if (($s.PSObject.Properties.Name -contains "name") -and $s.name -eq "One Half Dark") {
            $hasScheme = $true
        }
    }
}
if (-not $hasScheme) {
    $schemesList.Add([pscustomobject]@{
        name                = "One Half Dark"
        background          = "#282C34"
        foreground          = "#DCDFE4"
        cursorColor         = "#FFFFFF"
        selectionBackground = "#FFFFFF"
        black               = "#282C34"
        red                 = "#E06C75"
        green               = "#98C379"
        yellow              = "#E5C07B"
        blue                = "#61AFEF"
        purple              = "#C678DD"
        cyan                = "#56B6C2"
        white               = "#DCDFE4"
        brightBlack         = "#5C6370"
        brightRed           = "#E06C75"
        brightGreen         = "#98C379"
        brightYellow        = "#E5C07B"
        brightBlue          = "#61AFEF"
        brightPurple        = "#C678DD"
        brightCyan          = "#56B6C2"
        brightWhite         = "#DCDFDF"
    })
}
Set-JsonProperty -Object $settings -Name "schemes" -Value @($schemesList.ToArray())

# Serialize & validate strict JSON before touching disk
$serialized = $settings | ConvertTo-Json -Depth 12
$null = $serialized | ConvertFrom-Json

Write-Host "`n=== Planned Configuration Summary ===" -ForegroundColor Cyan
Write-Host ("defaultProfile              : {0} (mode={1})" -f $targetDefaultGuid, $PreferredDefault)
Write-Host ("profiles.defaults.font      : {0} / 12pt" -f $selectedFont)
Write-Host ("profiles.defaults.scheme    : One Half Dark")
Write-Host ("profiles.defaults.startDir  : {0}" -f $StartingDirectory)
Write-Host ("warning.confirmCloseAllTabs : True")
Write-Host ("profiles.list count         : {0} (existing profiles preserved)" -f $profileList.Count)
Write-Host ("keybindings count           : {0}" -f $existingBindings.Count)
Write-Host ("Set Default Terminal (Reg)  : {0}" -f (-not $SkipDefaultTerminal))

if ($DryRun) {
    Write-Host "`n[DRY-RUN] No files or registry keys were modified." -ForegroundColor Yellow
    exit 0
}

# --- 4. Backup and atomically write settings.json ---
$settingsDir = Split-Path -Path $settingsPath -Parent
if (-not (Test-Path $settingsDir)) {
    New-Item -ItemType Directory -Path $settingsDir -Force | Out-Null
}

$backupPath = $null
if (Test-Path $settingsPath) {
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backupPath = "$settingsPath.bak.$stamp"
    Copy-Item -LiteralPath $settingsPath -Destination $backupPath -Force
    Write-Host ("Backup created    : {0}" -f $backupPath) -ForegroundColor Green
}

$tmpPath = "$settingsPath.tmp.$PID"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($tmpPath, $serialized, $utf8NoBom)
Move-Item -LiteralPath $tmpPath -Destination $settingsPath -Force
Write-Host ("Settings updated  : {0}" -f $settingsPath) -ForegroundColor Green

# --- 5. Set Windows Terminal as system default terminal ---
if (-not $SkipDefaultTerminal) {
    & reg.exe add "HKCU\Console\%%Startup" /f /v DelegationConsole /d $WT_DELEGATION_CONSOLE | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Failed to write DelegationConsole registry value." }
    & reg.exe add "HKCU\Console\%%Startup" /f /v DelegationTerminal /d $WT_DELEGATION_TERMINAL | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Failed to write DelegationTerminal registry value." }
    Write-Host "Default terminal registry keys updated (DelegationConsole + DelegationTerminal)." -ForegroundColor Green
}

# --- 6. Post-apply verification ---
$null = (Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8) | ConvertFrom-Json
$regAfter = Get-RegistryDefaultTerminal

Write-Host "`n=== Verification ===" -ForegroundColor Cyan
Write-Host "JSON valid        : True"
Write-Host ("DelegationConsole : {0}" -f $regAfter.DelegationConsole)
Write-Host ("DelegationTerminal: {0}" -f $regAfter.DelegationTerminal)
if ($backupPath) {
    Write-Host ("Rollback backup   : {0}" -f $backupPath)
}
Write-Host "Done. Restart Windows Terminal (Win+R -> wt) to verify." -ForegroundColor Green
