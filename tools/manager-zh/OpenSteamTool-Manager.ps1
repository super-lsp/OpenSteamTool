#requires -Version 5.1
<#
.SYNOPSIS
    OpenSteamTool 中文傻瓜管理器。
.DESCRIPTION
    自带本项目自构建的 OpenSteamTool 1.5.8（新版 Steam 兼容、带 Release 诊断日志）。
    支持安装/修复、临时禁用、重新启用、补齐当前 Steam 的 TOML 缓存和状态检查。
    只管理 OpenSteamTool，不修改 Lua 清单和游戏文件。
#>
[CmdletBinding()]
param(
    [ValidateSet('Auto', 'Status', 'Install', 'Enable', 'Disable', 'Remove', 'Sync')]
    [string]$Action = 'Auto',
    [string]$SteamDir = '',
    [switch]$NoElevate,
    [switch]$NoPause,
    [switch]$NoRestart
)

$ErrorActionPreference = 'Stop'
$script:BackupBase = Join-Path $env:LOCALAPPDATA 'OpenSteamToolManager\backups'
$script:ConfigDir = Join-Path $PSScriptRoot 'config'
$script:Utf8NoBom = [Text.UTF8Encoding]::new($false)

function Write-Step { param([string]$Text) Write-Host "[*] $Text" -ForegroundColor Cyan }
function Write-Ok { param([string]$Text) Write-Host "[OK] $Text" -ForegroundColor Green }
function Write-Warn2 { param([string]$Text) Write-Host "[!] $Text" -ForegroundColor Yellow }

function Wait-Manager {
    if (-not $NoPause) {
        Write-Host ''
        [void](Read-Host '按回车键返回主菜单')
    }
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
$canWriteSteam = $false
if (-not $isAdmin) {
    foreach ($probeDir in @('C:\Program Files (x86)\Steam', 'C:\Program Files\Steam')) {
        if (-not (Test-Path -LiteralPath (Join-Path $probeDir 'steam.exe'))) { continue }
        try {
            $probe = Join-Path $probeDir ('.ost-manager-write-test-' + [guid]::NewGuid().ToString('N'))
            [IO.File]::WriteAllText($probe, '')
            Remove-Item -LiteralPath $probe -Force
            $canWriteSteam = $true
            break
        } catch {}
    }
}
if (-not $isAdmin -and -not $canWriteSteam -and -not $NoElevate -and $env:OPENSTEAMTOOL_MANAGER_ELEVATED -ne '1') {
    Write-Host '正在请求管理员权限（修改 Steam 目录需要）...' -ForegroundColor Yellow
    try {
        $env:OPENSTEAMTOOL_MANAGER_ELEVATED = '1'
        $quoted = '"' + $PSCommandPath + '"'
        $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $quoted
        )
        exit $proc.ExitCode
    } catch {
        Write-Host "没有获得管理员权限：$($_.Exception.Message)" -ForegroundColor Red
        if (-not $NoPause) { [void](Read-Host '按回车键退出') }
        exit 1
    }
}

function Get-PayloadRoot {
    $payload = Join-Path $PSScriptRoot 'payload\OpenSteamTool-1.5.8-newsteam'
    if (-not (Test-Path -LiteralPath (Join-Path $payload 'OpenSteamTool.dll'))) {
        throw "管理器自带的 OpenSteamTool 负载缺失：$payload"
    }
    return $payload
}

function Assert-PayloadIntegrity {
    $payload = Get-PayloadRoot
    $manifest = Join-Path $payload 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $manifest)) { throw "内置负载缺少哈希清单：$manifest" }
    $checked = 0
    foreach ($line in [IO.File]::ReadAllLines($manifest)) {
        if ($line -match '^([0-9a-fA-F]{64})  (.+)$') {
            $expected = $Matches[1].ToLowerInvariant()
            $rel = $Matches[2].Replace('/', '\')
            $file = Join-Path $payload $rel
            if (-not (Test-Path -LiteralPath $file)) { throw "内置负载文件缺失：$rel" }
            $actual = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expected) { throw "内置负载校验失败：$rel" }
            $checked++
        }
    }
    if ($checked -lt 5) { throw '内置负载哈希清单内容异常。' }
    return $checked
}

function Resolve-SteamDirectory {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($SteamDir) { $candidates.Add($SteamDir) }
    $stored = Join-Path $script:ConfigDir 'steam_path.txt'
    if (Test-Path -LiteralPath $stored) {
        $p = ([IO.File]::ReadAllText($stored)).Trim().Trim('"')
        if ($p) { $candidates.Add($p) }
    }
    foreach ($reg in @('HKCU:\Software\Valve\Steam', 'HKLM:\Software\WOW6432Node\Valve\Steam', 'HKLM:\Software\Valve\Steam')) {
        try {
            $item = Get-ItemProperty -LiteralPath $reg -ErrorAction Stop
            foreach ($name in @('SteamPath', 'InstallPath')) {
                $v = $item.$name
                if ($v) { $candidates.Add(([string]$v).Replace('/', '\')) }
            }
        } catch {}
    }
    $candidates.Add('C:\Program Files (x86)\Steam')
    $candidates.Add('C:\Program Files\Steam')
    foreach ($candidate in $candidates) {
        try {
            $full = [IO.Path]::GetFullPath($candidate.Trim().Trim('"'))
            if (Test-Path -LiteralPath (Join-Path $full 'steam.exe')) { return $full }
        } catch {}
    }
    throw '没有找到 Steam。请在菜单选 6 指定包含 steam.exe 的 Steam 根目录。'
}

function Save-SteamDirectory {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath (Join-Path $Path 'steam.exe'))) { throw "目录中没有 steam.exe：$Path" }
    $full = (Resolve-Path -LiteralPath $Path).Path
    [void][IO.Directory]::CreateDirectory($script:ConfigDir)
    [IO.File]::WriteAllText((Join-Path $script:ConfigDir 'steam_path.txt'), $full, $script:Utf8NoBom)
    return $full
}

function Select-SteamDirectory {
    $current = Resolve-SteamDirectory
    Write-Host ''
    Write-Host "当前 Steam 目录：$current" -ForegroundColor Cyan
    Write-Host '请把 Steam 根目录（包含 steam.exe）拖进本窗口，或粘贴路径后按回车。'
    while ($true) {
        $inputPath = (Read-Host 'Steam 目录').Trim().Trim('"')
        if ($inputPath -and (Test-Path -LiteralPath (Join-Path $inputPath 'steam.exe'))) {
            $saved = Save-SteamDirectory -Path $inputPath
            Write-Ok "已记住 Steam 目录：$saved"
            return
        }
        Write-Host '这个目录里没有 steam.exe，请重新输入。' -ForegroundColor Red
    }
}

function Test-SteamRunning { return [bool](Get-Process -Name steam -ErrorAction SilentlyContinue) }

function Stop-SteamForChange {
    if (@(Get-Process -Name Phasmophobia -ErrorAction SilentlyContinue).Count -gt 0) {
        throw '检测到恐鬼症正在运行。请先退出游戏（以及 SteamVR），再操作内核。'
    }
    $steam = Resolve-SteamDirectory
    if (-not (Test-SteamRunning)) { return $false }
    Write-Step '正在正常关闭 Steam，以释放 OpenSteamTool DLL...'
    Start-Process -FilePath (Join-Path $steam 'steam.exe') -ArgumentList '-shutdown' -WorkingDirectory $steam -WindowStyle Hidden
    for ($i = 0; $i -lt 35; $i++) {
        Start-Sleep -Seconds 1
        if (-not (Test-SteamRunning)) { break }
    }
    if (Test-SteamRunning) { throw 'Steam 未能在 35 秒内自动退出，请手动退出 Steam 后重试。' }
    Start-Sleep -Milliseconds 700
    return $true
}

function Start-SteamAfterChange {
    if ($NoRestart) {
        Write-Warn2 '已指定 -NoRestart：Steam 保持关闭，下次手动启动后生效。'
        return
    }
    $steam = Resolve-SteamDirectory
    Write-Step '正在重新启动 Steam...'
    Start-Process -FilePath (Join-Path $steam 'steam.exe') -WorkingDirectory $steam
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-SteamRunning) { break }
    }
    if (Test-SteamRunning) { Write-Ok 'Steam 已启动。' }
    else { Write-Warn2 'Steam 启动较慢，请稍后检查桌面窗口。' }
}

function Get-KernelState {
    param([Parameter(Mandatory)][string]$Steam)
    $body = @('OpenSteamTool.dll', 'xinput1_4.dll')
    $entries = @('dwmapi.dll', 'version.dll')
    $activeBody = @($body | Where-Object { Test-Path -LiteralPath (Join-Path $Steam $_) })
    $offBody = @($body | Where-Object { Test-Path -LiteralPath (Join-Path $Steam ($_ + '.off')) })
    $activeEntries = @($entries | Where-Object { Test-Path -LiteralPath (Join-Path $Steam $_) })
    $offEntries = @($entries | Where-Object { Test-Path -LiteralPath (Join-Path $Steam ($_ + '.off')) })
    $state = '部分残留'
    if ($activeBody.Count -eq 2 -and $activeEntries.Count -ge 1) { $state = '已启用' }
    elseif ($activeBody.Count -eq 0 -and $offBody.Count -eq 2 -and $activeEntries.Count -eq 0) { $state = '已禁用' }
    elseif ($activeBody.Count -eq 0 -and $offBody.Count -eq 0 -and $activeEntries.Count -eq 0) { $state = '未安装' }
    return [pscustomobject]@{
        State = $state; ActiveBody = $activeBody; OffBody = $offBody
        ActiveEntries = $activeEntries; OffEntries = $offEntries
    }
}

function Get-InstalledProfile {
    param([string]$Steam)
    $payload = Get-PayloadRoot
    $payloadHash = (Get-FileHash -LiteralPath (Join-Path $payload 'OpenSteamTool.dll') -Algorithm SHA256).Hash
    foreach ($name in @('OpenSteamTool.dll', 'OpenSteamTool.dll.off')) {
        $p = Join-Path $Steam $name
        if (Test-Path -LiteralPath $p) {
            if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -eq $payloadHash) {
                return '自构建 OpenSteamTool 1.5.8（新版 Steam 诊断版）'
            }
            return '其它版本的 OpenSteamTool（非本管理器负载）'
        }
    }
    return '未检测到内核文件'
}

function Get-SignatureItems {
    param([Parameter(Mandatory)][string]$Steam)
    $clientPath = Join-Path $Steam 'steamclient64.dll'
    $uiPath = Join-Path $Steam 'steamui.dll'
    if (-not (Test-Path -LiteralPath $clientPath) -or -not (Test-Path -LiteralPath $uiPath)) { throw 'Steam 目录缺少 steamclient64.dll 或 steamui.dll。' }
    $client = (Get-FileHash -LiteralPath $clientPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $ui = (Get-FileHash -LiteralPath $uiPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $items = @(
        [pscustomobject]@{ Rel = "pattern/steamui/$ui.toml"; Dest = Join-Path $Steam "opensteamtool\pattern\steamui\$ui.toml"; Label = 'steamui 特征' },
        [pscustomobject]@{ Rel = "pattern/steamclient/$client.toml"; Dest = Join-Path $Steam "opensteamtool\pattern\steamclient\$client.toml"; Label = 'steamclient 特征' },
        [pscustomobject]@{ Rel = "ipc/steamclient/$client.toml"; Dest = Join-Path $Steam "opensteamtool\ipc\steamclient\$client.toml"; Label = 'IPC 接口描述' }
    )
    return [pscustomobject]@{ ClientHash = $client; UiHash = $ui; Items = $items }
}

function Test-TomlFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $text = [IO.File]::ReadAllText($Path)
        return ($text.Length -gt 60 -and $text.Contains('# MACHINE-GENERATED') -and ($text.Contains('name =') -or $text.Contains('interface_id =')))
    } catch { return $false }
}

function Show-Status {
    $steam = Resolve-SteamDirectory
    $ks = Get-KernelState -Steam $steam
    $profile = Get-InstalledProfile -Steam $steam
    $version = '未知'
    try { $version = (Get-Item -LiteralPath (Join-Path $steam 'steam.exe')).VersionInfo.FileVersion } catch {}
    $running = Test-SteamRunning
    $mode = '无'
    if ($ks.ActiveEntries -contains 'dwmapi.dll') { $mode = 'dwmapi.dll（默认，反作弊较友好）' }
    elseif ($ks.ActiveEntries -contains 'version.dll') { $mode = 'version.dll（早期首载隔离入口）' }
    Write-Host ''
    Write-Host '================ OpenSteamTool 当前状态 ================' -ForegroundColor Cyan
    Write-Host "Steam 目录     : $steam"
    Write-Host "Steam 版本     : $version"
    Write-Host "Steam 进程     : $(if ($running) { '正在运行' } else { '未运行' })"
    $stateColor = 'Yellow'
    if ($ks.State -eq '已启用') { $stateColor = 'Green' } elseif ($ks.State -eq '已禁用' -or $ks.State -eq '未安装') { $stateColor = 'DarkYellow' } elseif ($ks.State -eq '部分残留') { $stateColor = 'Red' }
    Write-Host "内核状态       : $($ks.State)" -ForegroundColor $stateColor
    Write-Host "内核识别       : $profile"
    Write-Host "当前注入入口   : $mode"
    Write-Host ("活动内核文件   : " + $(if ($ks.ActiveBody.Count) { $ks.ActiveBody -join ', ' } else { '无' }))
    Write-Host ("停用副本(.off) : " + $(if ($ks.OffBody.Count -or $ks.OffEntries.Count) { (@($ks.OffBody) + @($ks.OffEntries) + @($ks.ActiveEntries | ForEach-Object { if (Test-Path -LiteralPath (Join-Path $steam ($_ + '.off'))) { $_ + '.off' } })) -join ', ' } else { '无' }))
    $cfg = Join-Path $steam 'opensteamtool.toml'
    if (Test-Path -LiteralPath $cfg) {
        $ctext = [IO.File]::ReadAllText($cfg)
        if ($ctext -match 'huanyuejue/steam-monitor') { Write-Host '元数据源       : 维护分支 huanyuejue/steam-monitor（新版 Steam 适配）' -ForegroundColor Green }
        elseif ($ctext -match 'OpenSteam001') { Write-Host '元数据源       : OpenSteam001 官方旧源（可能不识别新版 Steam，建议选 1 修复）' -ForegroundColor Yellow }
        else { Write-Host '元数据源       : 已存在自定义 opensteamtool.toml' -ForegroundColor Yellow }
    } else { Write-Host '元数据源       : 缺少 opensteamtool.toml（建议选 1 修复）' -ForegroundColor Red }
    try {
        $sig = Get-SignatureItems -Steam $steam
        $ok = @($sig.Items | Where-Object { Test-TomlFile $_.Dest }).Count
        Write-Host "当前 Steam 指纹: client=$($sig.ClientHash.Substring(0,12))… ui=$($sig.UiHash.Substring(0,12))…"
        Write-Host "适配数据缓存   : $ok / 3 已就绪" -ForegroundColor $(if ($ok -eq 3) { 'Green' } else { 'Yellow' })
    } catch { Write-Warn2 $_.Exception.Message }
    Write-Host '========================================================' -ForegroundColor Cyan
}

function Backup-RuntimeFiles {
    param([string]$Steam)
    $names = @(
        'OpenSteamTool.dll', 'OpenSteamTool.dll.off', 'xinput1_4.dll', 'xinput1_4.dll.off',
        'dwmapi.dll', 'dwmapi.dll.off', 'dwmapi.dll.disabled',
        'version.dll', 'version.dll.off', 'version.dll.disabled', 'opensteamtool.toml'
    )
    $existing = @($names | Where-Object { Test-Path -LiteralPath (Join-Path $Steam $_) })
    if ($existing.Count -eq 0) { return '' }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $dir = Join-Path $script:BackupBase ("install-" + $stamp)
    [void][IO.Directory]::CreateDirectory($dir)
    foreach ($name in $existing) { Copy-Item -LiteralPath (Join-Path $Steam $name) -Destination (Join-Path $dir $name) -Force }
    return $dir
}

function Invoke-Install {
    param([string]$RequestedDir = '')
    $actual = if ($RequestedDir) { Save-SteamDirectory -Path $RequestedDir } else { Resolve-SteamDirectory }
    $payload = Get-PayloadRoot
    $checked = Assert-PayloadIntegrity
    Write-Ok "内置自构建负载校验通过（$checked 个文件）。"
    $wasRunning = Test-SteamRunning
    if ($wasRunning) { [void](Stop-SteamForChange) }
    $backup = ''
    try {
        $backup = Backup-RuntimeFiles -Steam $actual
        $removeNames = @(
            'OpenSteamTool.dll','OpenSteamTool.dll.off','xinput1_4.dll','xinput1_4.dll.off',
            'dwmapi.dll','dwmapi.dll.off','version.dll','version.dll.off','opensteamtool.toml'
        )
        foreach ($name in $removeNames) {
            $target = Join-Path $actual $name
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }
        }
        foreach ($name in @('OpenSteamTool.dll','xinput1_4.dll','dwmapi.dll','version.dll.disabled','opensteamtool.toml')) {
            Copy-Item -LiteralPath (Join-Path $payload $name) -Destination (Join-Path $actual $name) -Force
        }
        $cacheSource = Join-Path $payload 'opensteamtool'
        Get-ChildItem -LiteralPath $cacheSource -Recurse -File | ForEach-Object {
            $rel = $_.FullName.Substring($cacheSource.Length + 1)
            $dest = Join-Path $actual "opensteamtool\$rel"
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $dest))
            Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
        }
        foreach ($name in @('OpenSteamTool.dll','xinput1_4.dll','dwmapi.dll','version.dll.disabled','opensteamtool.toml')) {
            $a = (Get-FileHash -LiteralPath (Join-Path $actual $name) -Algorithm SHA256).Hash
            $b = (Get-FileHash -LiteralPath (Join-Path $payload $name) -Algorithm SHA256).Hash
            if ($a -ne $b) { throw "安装校验失败：$name" }
        }
    } catch {
        Write-Warn2 "安装过程出错：$($_.Exception.Message)"
        if ($backup) { Write-Warn2 "原文件已备份在：$backup（可手动复制回 Steam 目录）" }
        throw
    }
    Write-Ok '已安装/修复：自构建 OpenSteamTool 1.5.8（新版 Steam 诊断版），默认 dwmapi 注入入口。'
    Write-Ok '已写入新版 Steam 适配配置和三份当前版本 TOML 缓存；Lua 清单未改动。'
    if ($backup) { Write-Host "旧内核与配置已备份：$backup" -ForegroundColor DarkGray }
    if ($wasRunning) { Start-SteamAfterChange } else { Write-Warn2 'Steam 当前未运行；下次启动 Steam 后内核生效。' }
}

function Invoke-Disable {
    $steam = Resolve-SteamDirectory
    $ks = Get-KernelState -Steam $steam
    if ($ks.State -eq '未安装') { throw '没有检测到已安装的 OpenSteamTool 内核，无需禁用。' }
    if ($ks.State -eq '已禁用') { Write-Ok 'OpenSteamTool 已经是禁用状态，Steam 当前加载的是原版 DLL。'; return }
    $wasRunning = Test-SteamRunning
    if ($wasRunning) { [void](Stop-SteamForChange) }
    $done = 0
    foreach ($name in @('OpenSteamTool.dll','xinput1_4.dll','dwmapi.dll','version.dll')) {
        $active = Join-Path $steam $name
        if (-not (Test-Path -LiteralPath $active)) { continue }
        $off = $active + '.off'
        if (Test-Path -LiteralPath $off) { Remove-Item -LiteralPath $off -Force }
        Move-Item -LiteralPath $active -Destination $off
        $done++
    }
    Write-Ok "已临时禁用内核：$done 个活动文件改名为 .off（没有删除任何程序）。"
    Write-Ok 'Steam 将回到原版状态；以后点“重新启用内核”即可恢复同样的文件。'
    if ($wasRunning) { Start-SteamAfterChange } else { Write-Warn2 'Steam 当前未运行；下次启动时为原版状态。' }
}

function Invoke-Enable {
    $steam = Resolve-SteamDirectory
    $ks = Get-KernelState -Steam $steam
    if ($ks.State -eq '未安装') { throw '没有检测到 OpenSteamTool，也未发现 .off 停用文件。请先选 1 安装。' }
    $offCount = $ks.OffBody.Count + $ks.OffEntries.Count
    if ($ks.State -eq '已启用' -and $offCount -eq 0) { Write-Ok 'OpenSteamTool 已经是启用状态，无需重复启用。'; return }
    $wasRunning = Test-SteamRunning
    if ($wasRunning) { [void](Stop-SteamForChange) }
    $done = 0
    $cleaned = 0
    foreach ($name in @('OpenSteamTool.dll','xinput1_4.dll','dwmapi.dll','version.dll')) {
        $off = Join-Path $steam ($name + '.off')
        $active = Join-Path $steam $name
        if (-not (Test-Path -LiteralPath $off)) { continue }
        if (Test-Path -LiteralPath $active) {
            Remove-Item -LiteralPath $off -Force
            $cleaned++
        } else {
            Move-Item -LiteralPath $off -Destination $active
            $done++
        }
    }
    $dwm = Join-Path $steam 'dwmapi.dll'
    $ver = Join-Path $steam 'version.dll'
    if ((Test-Path -LiteralPath $dwm) -and (Test-Path -LiteralPath $ver)) {
        $disabled = Join-Path $steam 'version.dll.disabled'
        if (Test-Path -LiteralPath $disabled) { Remove-Item -LiteralPath $disabled -Force }
        Move-Item -LiteralPath $ver -Destination $disabled
    }
    $after = Get-KernelState -Steam $steam
    if ($after.State -ne '已启用') { throw "启用后状态异常：$($after.State)。请选 1 修复内核。" }
    Write-Ok "已重新启用内核：恢复 $done 个文件（停用副本清理 $cleaned 个）。当前入口：$($after.ActiveEntries -join ', ')"
    if ($wasRunning) { Start-SteamAfterChange } else { Write-Warn2 'Steam 当前未运行；下次启动 Steam 后生效。' }
}

function Invoke-Remove {
    $steam = Resolve-SteamDirectory
    $ks = Get-KernelState -Steam $steam
    $cacheDir = Join-Path $steam 'opensteamtool'
    $configFile = Join-Path $steam 'opensteamtool.toml'
    $managedNames = @(
        'OpenSteamTool.dll', 'OpenSteamTool.dll.off', 'xinput1_4.dll', 'xinput1_4.dll.off',
        'dwmapi.dll', 'dwmapi.dll.off', 'dwmapi.dll.disabled',
        'version.dll', 'version.dll.off', 'version.dll.disabled', 'opensteamtool.toml'
    )
    $existing = @($managedNames | Where-Object { Test-Path -LiteralPath (Join-Path $steam $_) })
    $hasCache = Test-Path -LiteralPath $cacheDir
    if ($existing.Count -eq 0 -and -not $hasCache) {
        Write-Ok 'Steam 目录中没有检测到 OpenSteamTool 活动文件、停用副本、配置或适配缓存，已经是移除状态。'
        return
    }
    $wasRunning = Test-SteamRunning
    if ($wasRunning) { [void](Stop-SteamForChange) }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $backupDir = Join-Path $script:BackupBase ("remove-" + $stamp)
    [void][IO.Directory]::CreateDirectory($backupDir)
    foreach ($name in $existing) {
        Copy-Item -LiteralPath (Join-Path $steam $name) -Destination (Join-Path $backupDir $name) -Force
    }
    if ($hasCache) {
        Copy-Item -LiteralPath $cacheDir -Destination (Join-Path $backupDir 'opensteamtool') -Recurse -Force
    }
    $removedFiles = 0
    foreach ($name in $existing) {
        Remove-Item -LiteralPath (Join-Path $steam $name) -Force
        $removedFiles++
    }
    if ($hasCache) {
        Remove-Item -LiteralPath $cacheDir -Recurse -Force
    }
    $after = Get-KernelState -Steam $steam
    if ($after.State -ne '未安装' -or (Test-Path -LiteralPath $configFile) -or (Test-Path -LiteralPath $cacheDir)) {
        throw '移除后仍检测到 OpenSteamTool 残留，请使用备份检查 Steam 目录。'
    }
    Write-Ok "已彻底移除 OpenSteamTool：删除 $removedFiles 个文件$(if ($hasCache) { '，并移除 opensteamtool 适配缓存目录' })。"
    Write-Ok 'Steam 将恢复加载原版 DLL；不会修改游戏文件、存档或 Lua 清单。'
    Write-Host "移除前文件已备份到本机：$backupDir" -ForegroundColor DarkGray
    if ($wasRunning) { Start-SteamAfterChange } else { Write-Warn2 'Steam 当前未运行；下次启动时为原版状态。' }
}

function Invoke-SyncSignatures {
    $steam = Resolve-SteamDirectory
    $sig = Get-SignatureItems -Steam $steam
    $missing = @($sig.Items | Where-Object { -not (Test-TomlFile $_.Dest) })
    Write-Host "当前 Steam：client=$($sig.ClientHash.Substring(0,12))…  ui=$($sig.UiHash.Substring(0,12))…"
    if ($missing.Count -eq 0) {
        Write-Ok '当前 Steam 所需的 3 份 pattern/IPC TOML 都已存在且格式正确，无需下载。'
        return
    }
    Write-Step "缺少 $($missing.Count) 份适配数据，正在从维护分支获取..."
    $bases = @(
        'https://raw.githubusercontent.com/huanyuejue/steam-monitor/main/',
        'https://cdn.jsdelivr.net/gh/huanyuejue/steam-monitor@main/'
    )
    $downloaded = 0
    $failed = @()
    foreach ($item in $missing) {
        $ok = $false
        foreach ($base in $bases) {
            $url = $base + $item.Rel
            try {
                $resp = Invoke-WebRequest -UseBasicParsing -Uri $url -Headers @{ 'User-Agent' = 'OpenSteamTool-OneClick/1.0' } -TimeoutSec 25
                $text = [string]$resp.Content
                if ($text.Length -gt 60 -and $text.Contains('# MACHINE-GENERATED') -and ($text.Contains('name =') -or $text.Contains('interface_id ='))) {
                    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $item.Dest))
                    [IO.File]::WriteAllText($item.Dest, $text, $script:Utf8NoBom)
                    Write-Ok "$($item.Label)：已下载（$($url.Split('/')[2])）"
                    $downloaded++; $ok = $true; break
                }
                Write-Warn2 "$url 返回的内容不是有效 TOML。"
            } catch { }
        }
        if (-not $ok) { $failed += $item.Label; Write-Warn2 "$($item.Label)：下载失败" }
    }
    if ($failed.Count -gt 0) {
        throw ("仍缺少：" + ($failed -join '、') + "。可能维护分支尚未收录当前 Steam 版本，或网络暂时不可达；已下载的文件会保留。")
    }
    Write-Ok "适配数据已补齐（新下载 $downloaded 份）。"
    if (Test-SteamRunning) {
        if (-not $NoRestart) { [void](Stop-SteamForChange); Start-SteamAfterChange }
        else { Write-Warn2 'Steam 正在运行；请手动重启 Steam 以加载刚补齐的数据。' }
    }
}

function Show-Menu {
    $steamLabel = '未找到'
    try {
        $s = Resolve-SteamDirectory
        $k = Get-KernelState -Steam $s
        $steamLabel = "$($k.State) · $s"
    } catch {}
    Write-Host ''
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host '          OpenSteamTool 中文傻瓜管理器 · 自构建 1.5.8' -ForegroundColor Cyan
    Write-Host '==============================================================' -ForegroundColor Cyan
    Write-Host "  当前：$steamLabel" -ForegroundColor Gray
    Write-Host ''
    Write-Host '   [1] 安装 / 修复 OpenSteamTool（自带自构建 1.5.8）' -ForegroundColor Green
    Write-Host '   [2] 临时禁用内核（恢复原版 Steam，可再启用）' -ForegroundColor Yellow
    Write-Host '   [3] 重新启用内核（恢复之前停用的内核）' -ForegroundColor Green
    Write-Host '   [4] 检查 / 补齐当前 Steam 的适配数据（pattern / IPC TOML）' -ForegroundColor Yellow
    Write-Host '   [5] 查看详细状态' -ForegroundColor Cyan
    Write-Host '   [6] 更改 Steam 目录（非默认安装位置时用）' -ForegroundColor DarkGray
    Write-Host '   [7] 彻底卸载并移除 OpenSteamTool（保留本机备份）' -ForegroundColor Red
    Write-Host '   [0] 退出' -ForegroundColor DarkGray
    Write-Host ''
}

try {
    switch ($Action) {
        'Status' { Show-Status }
        'Install' { Invoke-Install -RequestedDir $SteamDir }
        'Enable' { Invoke-Enable }
        'Disable' { Invoke-Disable }
        'Remove' { Invoke-Remove }
        'Sync' { Invoke-SyncSignatures }
        'Auto' {
            if ($SteamDir) { [void](Save-SteamDirectory -Path $SteamDir) }
            while ($true) {
                Show-Menu
                $choice = ''
                try { $choice = (Read-Host '请输入数字后按回车').Trim() } catch { break }
                switch ($choice) {
                    '1' {
                        try { Invoke-Install } catch { Write-Host ''; Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '2' {
                        try { Invoke-Disable } catch { Write-Host ''; Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '3' {
                        try { Invoke-Enable } catch { Write-Host ''; Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '4' {
                        try { Invoke-SyncSignatures } catch { Write-Host ''; Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '5' {
                        try { Show-Status } catch { Write-Host ''; Write-Host "状态读取失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '6' {
                        try { Select-SteamDirectory } catch { Write-Host ''; Write-Host "设置失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '7' {
                        try { Invoke-Remove } catch { Write-Host ''; Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red }
                        Wait-Manager
                    }
                    '0' { exit 0 }
                    default { Write-Host '没有这个选项，请输入 1、2、3、4、5、6、7 或 0。' -ForegroundColor Red }
                }
            }
        }
    }
    exit 0
} catch {
    Write-Host ''
    Write-Host "操作失败：$($_.Exception.Message)" -ForegroundColor Red
    if (-not $NoPause) { [void](Read-Host '按回车键退出') }
    exit 1
}
