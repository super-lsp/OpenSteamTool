#requires -Version 5.1
<#
.SYNOPSIS
    OpenSteamTool 中文傻瓜管理器 · Windows 图形界面版。
.DESCRIPTION
    纯 PowerShell 5.1 + WinForms，无额外依赖。读取状态只做哈希/文件检查；
    安装、禁用、启用、补齐适配数据由原有 OpenSteamTool-Manager.ps1 在子进程执行，
    保留原有备份、UAC、关闭/重启 Steam 与游戏运行保护逻辑。
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$script:ManagerRoot = $PSScriptRoot
$script:BackupBase = Join-Path $env:LOCALAPPDATA 'OpenSteamToolManager\backups'
$script:ConfigDir = Join-Path $script:ManagerRoot 'config'
$script:LogDir = Join-Path $script:ManagerRoot 'logs'
$script:Utf8NoBom = [Text.UTF8Encoding]::new($false)
$script:Busy = $false
$script:ActionProcess = $null
$script:ActionId = ''
$script:ActionLabel = ''
$script:ActionOut = ''
$script:ActionErr = ''
$script:ActionStdOutTask = $null
$script:ActionStdErrTask = $null
$script:UpdatingPrimaryToggle = $false
$script:Snapshot = $null

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
[Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
if (-not ('OpenSteamToolUi.ToggleSwitch' -as [type])) {
    Add-Type -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing') -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace OpenSteamToolUi {
    public sealed class ToggleSwitch : CheckBox {
        public ToggleSwitch() {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw |
                     ControlStyles.SupportsTransparentBackColor, true);
            AutoSize = false;
            Size = new Size(76, 40);
            Text = "";
            Cursor = Cursors.Hand;
            BackColor = Color.FromArgb(25, 31, 45);
            TabStop = true;
        }
        protected override void OnCheckedChanged(EventArgs e) { base.OnCheckedChanged(e); Invalidate(); }
        protected override void OnPaint(PaintEventArgs e) {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (SolidBrush clear = new SolidBrush(BackColor)) { g.FillRectangle(clear, ClientRectangle); }
            float trackHeight = Height - 8f;
            if (trackHeight < 14f) trackHeight = Height - 4f;
            RectangleF track = new RectangleF(1f, (Height - trackHeight) / 2f, Width - 3f, trackHeight);
            float radius = trackHeight / 2f;
            using (GraphicsPath path = new GraphicsPath()) {
                path.AddArc(track.X, track.Y, radius * 2f, radius * 2f, 90f, 180f);
                path.AddArc(track.Right - radius * 2f, track.Y, radius * 2f, radius * 2f, 270f, 180f);
                path.CloseFigure();
                Color trackColor = Checked ? Color.FromArgb(45, 212, 191) : Color.FromArgb(71, 85, 105);
                if (!Enabled) trackColor = Color.FromArgb(51, 65, 85);
                using (SolidBrush brush = new SolidBrush(trackColor)) { g.FillPath(brush, path); }
                if (Focused) {
                    using (Pen focus = new Pen(Color.FromArgb(191, 219, 254), 1.5f)) {
                        focus.DashStyle = DashStyle.Dot;
                        g.DrawPath(focus, path);
                    }
                }
            }
            float knobDiameter = trackHeight - 6f;
            float knobX = Checked ? track.Right - knobDiameter - 3f : track.Left + 3f;
            float knobY = track.Top + 3f;
            using (SolidBrush shadow = new SolidBrush(Color.FromArgb(55, 0, 0, 0))) {
                g.FillEllipse(shadow, knobX, knobY + 1f, knobDiameter, knobDiameter);
            }
            using (SolidBrush knob = new SolidBrush(Enabled ? Color.White : Color.FromArgb(180, 190, 205))) {
                g.FillEllipse(knob, knobX, knobY, knobDiameter, knobDiameter);
            }
        }
    }
}
'@
}

$C = @{
    Bg = [Drawing.Color]::FromArgb(15, 18, 27)
    Card = [Drawing.Color]::FromArgb(25, 31, 45)
    Raised = [Drawing.Color]::FromArgb(34, 42, 59)
    Input = [Drawing.Color]::FromArgb(13, 19, 31)
    Text = [Drawing.Color]::FromArgb(238, 242, 247)
    Muted = [Drawing.Color]::FromArgb(148, 163, 184)
    Dim = [Drawing.Color]::FromArgb(100, 116, 139)
    Teal = [Drawing.Color]::FromArgb(45, 212, 191)
    TealDark = [Drawing.Color]::FromArgb(6, 78, 59)
    Green = [Drawing.Color]::FromArgb(52, 211, 153)
    GreenDark = [Drawing.Color]::FromArgb(6, 78, 59)
    Blue = [Drawing.Color]::FromArgb(96, 165, 250)
    BlueDark = [Drawing.Color]::FromArgb(30, 58, 138)
    Purple = [Drawing.Color]::FromArgb(196, 181, 253)
    PurpleDark = [Drawing.Color]::FromArgb(76, 29, 149)
    PurpleHover = [Drawing.Color]::FromArgb(109, 40, 217)
    Amber = [Drawing.Color]::FromArgb(251, 191, 36)
    AmberDark = [Drawing.Color]::FromArgb(120, 53, 15)
    AmberHover = [Drawing.Color]::FromArgb(146, 64, 14)
    Red = [Drawing.Color]::FromArgb(248, 113, 113)
    Log = [Drawing.Color]::FromArgb(9, 13, 22)
}

function New-OstFont {
    param([single]$Size = 10, [switch]$Bold)
    $style = [Drawing.FontStyle]::Regular
    if ($Bold) { $style = [Drawing.FontStyle]::Bold }
    return New-Object Drawing.Font('Microsoft YaHei UI', $Size, $style)
}

function New-OstLabel {
    param([string]$Text, [single]$Size = 10, [switch]$Bold, [Drawing.Color]$Color = $C.Text, [int]$X = 0, [int]$Y = 0)
    $label = New-Object Windows.Forms.Label
    $label.Text = $Text
    $label.AutoSize = $true
    $label.ForeColor = $Color
    $label.BackColor = [Drawing.Color]::Transparent
    $label.Font = New-OstFont -Size $Size -Bold:$Bold
    $label.Location = New-Object Drawing.Point($X, $Y)
    return $label
}

function New-OstButton {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, [Drawing.Color]$Back, [Drawing.Color]$Fore, [Drawing.Color]$Hover = [Drawing.Color]::Empty, [single]$FontSize = 10.5)
    $button = New-Object Windows.Forms.Button
    $button.Text = $Text
    $button.Location = New-Object Drawing.Point($X, $Y)
    $button.Size = New-Object Drawing.Size($W, $H)
    $button.FlatStyle = [Windows.Forms.FlatStyle]::Flat
    $button.FlatAppearance.BorderSize = 0
    $button.FlatAppearance.MouseOverBackColor = $(if ($Hover.IsEmpty) { $C.Raised } else { $Hover })
    $button.BackColor = $Back
    $button.ForeColor = $Fore
    $button.Font = New-OstFont -Size $FontSize -Bold
    $button.Cursor = [Windows.Forms.Cursors]::Hand
    $button.TabStop = $false
    return $button
}

# ---------- read-only inspection (same semantics as console manager) ----------
function Get-OstPayloadRoot {
    $payload = Join-Path $script:ManagerRoot 'payload\OpenSteamTool-1.5.8-newsteam'
    if (-not (Test-Path -LiteralPath (Join-Path $payload 'OpenSteamTool.dll'))) {
        throw "内置 OpenSteamTool 负载缺失：$payload"
    }
    return $payload
}

function Test-OstPayload {
    try {
        $payload = Get-OstPayloadRoot
        $manifest = Join-Path $payload 'SHA256SUMS.txt'
        if (-not (Test-Path -LiteralPath $manifest)) { return [pscustomobject]@{ Ok = $false; Count = 0; Message = '内置负载缺少哈希清单' } }
        $checked = 0
        foreach ($line in [IO.File]::ReadAllLines($manifest)) {
            if ($line -match '^([0-9a-fA-F]{64})  (.+)$') {
                $expected = $Matches[1].ToLowerInvariant()
                $file = Join-Path $payload $Matches[2].Replace('/', '\')
                if (-not (Test-Path -LiteralPath $file)) { return [pscustomobject]@{ Ok = $false; Count = $checked; Message = "负载文件缺失：$($Matches[2])" } }
                if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expected) {
                    return [pscustomobject]@{ Ok = $false; Count = $checked; Message = "负载校验失败：$($Matches[2])" }
                }
                $checked++
            }
        }
        if ($checked -lt 5) { return [pscustomobject]@{ Ok = $false; Count = $checked; Message = '负载哈希清单异常' } }
        return [pscustomobject]@{ Ok = $true; Count = $checked; Message = "$checked / $checked 哈希校验通过" }
    } catch {
        return [pscustomobject]@{ Ok = $false; Count = 0; Message = $_.Exception.Message }
    }
}

function Resolve-OstSteamDirectory {
    $candidates = New-Object System.Collections.Generic.List[string]
    $stored = Join-Path $script:ConfigDir 'steam_path.txt'
    if (Test-Path -LiteralPath $stored) {
        try {
            $p = ([IO.File]::ReadAllText($stored)).Trim().Trim('"')
            if ($p) { $candidates.Add($p) }
        } catch {}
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
    throw '没有找到 Steam。请点击“更改 Steam 目录”，选择包含 steam.exe 的根目录。'
}

function Get-OstKernelState {
    param([string]$Steam)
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
    return [pscustomobject]@{ State = $state; ActiveBody = $activeBody; OffBody = $offBody; ActiveEntries = $activeEntries; OffEntries = $offEntries }
}

function Get-OstProfile {
    param([string]$Steam)
    try {
        $payload = Get-OstPayloadRoot
        $payloadHash = (Get-FileHash -LiteralPath (Join-Path $payload 'OpenSteamTool.dll') -Algorithm SHA256).Hash
        foreach ($name in @('OpenSteamTool.dll', 'OpenSteamTool.dll.off')) {
            $p = Join-Path $Steam $name
            if (Test-Path -LiteralPath $p) {
                if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -eq $payloadHash) { return '自构建 OpenSteamTool 1.5.8（新版 Steam 诊断版）' }
                return '其它版本的 OpenSteamTool（非内置负载）'
            }
        }
        return '未检测到 OpenSteamTool 文件'
    } catch { return '无法识别' }
}

function Get-OstSignatures {
    param([string]$Steam)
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

function Test-OstToml {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        $text = [IO.File]::ReadAllText($Path)
        return ($text.Length -gt 60 -and $text.Contains('# MACHINE-GENERATED') -and ($text.Contains('name =') -or $text.Contains('interface_id =')))
    } catch { return $false }
}

function Get-OstSnapshot {
    $payload = Test-OstPayload
    $steamProc = Get-Process -Name steam -ErrorAction SilentlyContinue | Select-Object -First 1
    $gameProc = Get-Process -Name Phasmophobia -ErrorAction SilentlyContinue | Select-Object -First 1
    $snap = [ordered]@{
        Found = $false; SteamDir = ''; SteamVersion = '未知'; SteamRunning = [bool]$steamProc; SteamPid = $null
        State = '未找到'; Profile = '未找到 Steam'; Entry = '无'; ActiveBody = '无'; OffFiles = '无'
        Metadata = '未检测到'; ClientHash = ''; UiHash = ''; CacheReady = 0; AdapterNote = ''; AdapterOk = $false
        PayloadOk = $payload.Ok; PayloadCount = $payload.Count; PayloadText = $payload.Message
        GameRunning = [bool]$gameProc; Error = ''
    }
    if ($steamProc) { $snap.SteamPid = $steamProc.Id }
    try {
        $steam = Resolve-OstSteamDirectory
        $snap.Found = $true
        $snap.SteamDir = $steam
        try { $snap.SteamVersion = (Get-Item -LiteralPath (Join-Path $steam 'steam.exe')).VersionInfo.FileVersion } catch {}
        $ks = Get-OstKernelState -Steam $steam
        $snap.State = $ks.State
        $snap.Profile = Get-OstProfile -Steam $steam
        if ($ks.ActiveEntries -contains 'dwmapi.dll') { $snap.Entry = 'dwmapi.dll（默认，反作弊较友好）' }
        elseif ($ks.ActiveEntries -contains 'version.dll') { $snap.Entry = 'version.dll（早期首载隔离入口）' }
        elseif ($ks.State -eq '已禁用') { $snap.Entry = '已停用（当前无活动入口）' }
        else { $snap.Entry = '无' }
        if ($ks.ActiveBody.Count -gt 0) { $snap.ActiveBody = $ks.ActiveBody -join ', ' }
        $off = @()
        foreach ($name in @('OpenSteamTool.dll', 'xinput1_4.dll', 'dwmapi.dll', 'version.dll')) {
            if (Test-Path -LiteralPath (Join-Path $steam ($name + '.off'))) { $off += ($name + '.off') }
        }
        if ($off.Count -gt 0) { $snap.OffFiles = $off -join ', ' }
        $cfg = Join-Path $steam 'opensteamtool.toml'
        if (Test-Path -LiteralPath $cfg) {
            $ctext = [IO.File]::ReadAllText($cfg)
            if ($ctext -match 'huanyuejue/steam-monitor') { $snap.Metadata = '维护分支 huanyuejue/steam-monitor' }
            elseif ($ctext -match 'OpenSteam001') { $snap.Metadata = 'OpenSteam001 官方旧源（建议修复）' }
            else { $snap.Metadata = '自定义 opensteamtool.toml' }
        } else { $snap.Metadata = '缺少 opensteamtool.toml（建议修复）' }
        try {
            $sig = Get-OstSignatures -Steam $steam
            $snap.ClientHash = $sig.ClientHash
            $snap.UiHash = $sig.UiHash
            $snap.CacheReady = @($sig.Items | Where-Object { Test-OstToml $_.Dest }).Count
            if ($snap.CacheReady -eq 3) { $snap.AdapterNote = '三份 pattern / IPC 缓存已就绪' ; $snap.AdapterOk = $true }
            else { $snap.AdapterNote = "缺少 $((3 - $snap.CacheReady)) 份，可点击补齐适配数据" }
        } catch { $snap.AdapterNote = $_.Exception.Message }
    } catch {
        $snap.Error = $_.Exception.Message
    }
    return [pscustomobject]$snap
}

# ---------- form ----------
$script:Form = New-Object Windows.Forms.Form
$script:Form.Text = 'OpenSteamTool · 傻瓜管理器'
$script:Form.ClientSize = New-Object Drawing.Size(980, 760)
$script:Form.FormBorderStyle = [Windows.Forms.FormBorderStyle]::FixedSingle
$script:Form.MaximizeBox = $false
$script:Form.StartPosition = [Windows.Forms.FormStartPosition]::CenterScreen
$script:Form.BackColor = $C.Bg
$script:Form.ForeColor = $C.Text
$script:Form.Font = New-OstFont -Size 10
$script:Form.Icon = [Drawing.SystemIcons]::Application

$accent = New-Object Windows.Forms.Panel
$accent.Location = New-Object Drawing.Point(0, 0)
$accent.Size = New-Object Drawing.Size(980, 3)
$accent.BackColor = $C.Teal
$script:Form.Controls.Add($accent)
$script:Form.Controls.Add((New-OstLabel -Text 'OPENSTEAMTOOL  /  LOCAL KERNEL MANAGER' -Size 8.5 -Bold -Color $C.Teal -X 30 -Y 19))
$script:Form.Controls.Add((New-OstLabel -Text 'OpenSteamTool 傻瓜管理器' -Size 21 -Bold -Color $C.Text -X 28 -Y 40))
$script:Form.Controls.Add((New-OstLabel -Text '自构建 1.5.8 · 新版 Steam 适配 · 图形界面版' -Size 9 -Color $C.Muted -X 31 -Y 83))
$script:HeaderState = New-OstLabel -Text '● 正在读取状态…' -Size 10 -Bold -Color $C.Muted -X 650 -Y 50
$script:HeaderState.AutoSize = $false
$script:HeaderState.Size = New-Object Drawing.Size(300, 28)
$script:HeaderState.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$script:Form.Controls.Add($script:HeaderState)

# kernel card
$kernelCard = New-Object Windows.Forms.Panel
$kernelCard.Location = New-Object Drawing.Point(28, 112); $kernelCard.Size = New-Object Drawing.Size(620, 190); $kernelCard.BackColor = $C.Card
$script:Form.Controls.Add($kernelCard)
$kernelCard.Controls.Add((New-OstLabel -Text '当前状态' -Size 9 -Bold -Color $C.Muted -X 22 -Y 14))
$script:LblKernelState = New-OstLabel -Text '读取中…' -Size 18 -Bold -Color $C.Muted -X 22 -Y 36
$kernelCard.Controls.Add($script:LblKernelState)
$script:LblProfile = New-OstLabel -Text '' -Size 9 -Bold -Color $C.Teal -X 290 -Y 48
$script:LblProfile.AutoSize = $false
$script:LblProfile.Size = New-Object Drawing.Size(308, 24)
$script:LblProfile.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$kernelCard.Controls.Add($script:LblProfile)
$kernelCard.Controls.Add((New-OstLabel -Text '组件版本' -Size 9 -Color $C.Muted -X 24 -Y 84))
$script:LblKernelProfile = New-OstLabel -Text '--' -Size 9.5 -Color $C.Text -X 122 -Y 83
$kernelCard.Controls.Add($script:LblKernelProfile)
$kernelCard.Controls.Add((New-OstLabel -Text '当前入口' -Size 9 -Color $C.Muted -X 24 -Y 110))
$script:LblEntry = New-OstLabel -Text '--' -Size 9.5 -Color $C.Text -X 122 -Y 109
$kernelCard.Controls.Add($script:LblEntry)
$kernelCard.Controls.Add((New-OstLabel -Text '启用文件' -Size 9 -Color $C.Muted -X 24 -Y 136))
$script:LblActive = New-OstLabel -Text '--' -Size 9.5 -Color $C.Text -X 122 -Y 135
$kernelCard.Controls.Add($script:LblActive)
$kernelCard.Controls.Add((New-OstLabel -Text '暂停保留文件' -Size 9 -Color $C.Muted -X 24 -Y 162))
$script:LblOff = New-OstLabel -Text '--' -Size 9.5 -Color $C.Text -X 122 -Y 161
$kernelCard.Controls.Add($script:LblOff)

# actions card
$actionCard = New-Object Windows.Forms.Panel
$actionCard.Location = New-Object Drawing.Point(28, 315); $actionCard.Size = New-Object Drawing.Size(620, 283); $actionCard.BackColor = $C.Card
$script:Form.Controls.Add($actionCard)
$actionCard.Controls.Add((New-OstLabel -Text '日常使用' -Size 15 -Bold -Color $C.Teal -X 22 -Y 14))
$script:PrimaryToggle = New-Object OpenSteamToolUi.ToggleSwitch
$script:PrimaryToggle.Location = New-Object Drawing.Point(24, 51)
$script:PrimaryToggle.Size = New-Object Drawing.Size(76, 40)
$script:PrimaryToggle.Checked = $false
$script:PrimaryToggle.AccessibleName = 'OpenSteamTool 使用开关'
$script:PrimaryToggle.AccessibleDescription = '开表示正在使用 OpenSteamTool；关表示已暂停，文件保留为 .off，可随时恢复。切换前会弹出确认。'
$actionCard.Controls.Add($script:PrimaryToggle)
$script:LblPrimaryTitle = New-OstLabel -Text '正在读取状态…' -Size 14 -Bold -Color $C.Muted -X 118 -Y 47
$actionCard.Controls.Add($script:LblPrimaryTitle)
$script:ActionHint = New-OstLabel -Text '正在检查当前状态…' -Size 9 -Color $C.Muted -X 119 -Y 80
$script:ActionHint.AutoSize = $false
$script:ActionHint.Size = New-Object Drawing.Size(470, 36)
$actionCard.Controls.Add($script:ActionHint)
$sep = New-Object Windows.Forms.Panel
$sep.Location = New-Object Drawing.Point(24, 125); $sep.Size = New-Object Drawing.Size(572, 1); $sep.BackColor = $C.Raised
$actionCard.Controls.Add($sep)
$script:BtnRepair = New-OstButton -Text '检查并修复组件' -X 24 -Y 143 -W 280 -H 46 -Back ([Drawing.Color]::FromArgb(17, 94, 89)) -Fore ([Drawing.Color]::FromArgb(153, 246, 228)) -Hover ([Drawing.Color]::FromArgb(19, 78, 74)) -FontSize 10
$script:BtnSync = New-OstButton -Text '检查 / 补齐适配数据' -X 324 -Y 143 -W 280 -H 46 -Back $C.PurpleDark -Fore $C.Purple -Hover $C.PurpleHover -FontSize 10
$script:BtnSteamDir = New-OstButton -Text '更改 Steam 目录' -X 24 -Y 201 -W 132 -H 40 -Back $C.Raised -Fore $C.Text -FontSize 9.5
$script:BtnOpenSteam = New-OstButton -Text '打开 Steam 目录' -X 166 -Y 201 -W 132 -H 40 -Back $C.Raised -Fore $C.Text -FontSize 9.5
$script:BtnRemove = New-OstButton -Text '彻底卸载并移除…' -X 318 -Y 201 -W 270 -H 40 -Back ([Drawing.Color]::FromArgb(92, 36, 40)) -Fore ([Drawing.Color]::FromArgb(254, 202, 202)) -Hover ([Drawing.Color]::FromArgb(127, 29, 29)) -FontSize 9.5
$actionCard.Controls.AddRange(@($script:BtnRepair,$script:BtnSync,$script:BtnSteamDir,$script:BtnOpenSteam,$script:BtnRemove))

# Steam card
$steamCard = New-Object Windows.Forms.Panel
$steamCard.Location = New-Object Drawing.Point(648, 112); $steamCard.Size = New-Object Drawing.Size(304, 204); $steamCard.BackColor = $C.Card
$script:Form.Controls.Add($steamCard)
$steamCard.Controls.Add((New-OstLabel -Text 'STEAM 环境' -Size 9 -Bold -Color $C.Muted -X 20 -Y 14))
$steamCard.Controls.Add((New-OstLabel -Text '进程状态' -Size 9.5 -Color $C.Muted -X 20 -Y 45))
$script:LblRuntime = New-OstLabel -Text '--' -Size 9.5 -Bold -Color $C.Text -X 140 -Y 45
$script:LblRuntime.AutoSize = $false; $script:LblRuntime.Size = New-Object Drawing.Size(144, 24); $script:LblRuntime.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$steamCard.Controls.Add($script:LblRuntime)
$steamCard.Controls.Add((New-OstLabel -Text 'Steam 版本' -Size 9.5 -Color $C.Muted -X 20 -Y 75))
$script:LblVersion = New-OstLabel -Text '--' -Size 9.5 -Bold -Color $C.Text -X 140 -Y 75
$script:LblVersion.AutoSize = $false; $script:LblVersion.Size = New-Object Drawing.Size(144, 24); $script:LblVersion.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$steamCard.Controls.Add($script:LblVersion)
$steamCard.Controls.Add((New-OstLabel -Text 'Steam 目录' -Size 8.5 -Color $C.Dim -X 20 -Y 108))
$script:LblSteamDir = New-OstLabel -Text '--' -Size 8.5 -Color $C.Muted -X 20 -Y 127
$script:LblSteamDir.AutoSize = $false; $script:LblSteamDir.Size = New-Object Drawing.Size(264, 30)
$steamCard.Controls.Add($script:LblSteamDir)
$script:BtnRefresh = New-OstButton -Text '刷新状态' -X 20 -Y 161 -W 116 -H 32 -Back $C.Raised -Fore $C.Text -FontSize 9.5
$steamCard.Controls.Add($script:BtnRefresh)
$steamCard.Controls.Add((New-OstLabel -Text '操作完成后自动刷新' -Size 8 -Color $C.Dim -X 148 -Y 170))

# adapter card
$adapterCard = New-Object Windows.Forms.Panel
$adapterCard.Location = New-Object Drawing.Point(648, 329); $adapterCard.Size = New-Object Drawing.Size(304, 269); $adapterCard.BackColor = $C.Card
$script:Form.Controls.Add($adapterCard)
$adapterCard.Controls.Add((New-OstLabel -Text '新版 STEAM 适配' -Size 9 -Bold -Color $C.Muted -X 20 -Y 14))
$adapterCard.Controls.Add((New-OstLabel -Text '元数据源' -Size 9.5 -Color $C.Muted -X 20 -Y 45))
$script:LblMetadata = New-OstLabel -Text '--' -Size 8.5 -Bold -Color $C.Text -X 104 -Y 46
$script:LblMetadata.AutoSize = $false; $script:LblMetadata.Size = New-Object Drawing.Size(180, 23); $script:LblMetadata.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$adapterCard.Controls.Add($script:LblMetadata)
$adapterCard.Controls.Add((New-OstLabel -Text '适配缓存' -Size 9.5 -Color $C.Muted -X 20 -Y 75))
$script:LblCache = New-OstLabel -Text '--' -Size 9.5 -Bold -Color $C.Text -X 129 -Y 75
$script:LblCache.AutoSize = $false; $script:LblCache.Size = New-Object Drawing.Size(155, 23); $script:LblCache.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$adapterCard.Controls.Add($script:LblCache)
$adapterCard.Controls.Add((New-OstLabel -Text '当前 Steam 指纹' -Size 8.5 -Color $C.Dim -X 20 -Y 109))
$script:LblClient = New-OstLabel -Text 'steamclient  --' -Size 8.5 -Color $C.Muted -X 20 -Y 130
$adapterCard.Controls.Add($script:LblClient)
$script:LblUi = New-OstLabel -Text 'steamui     --' -Size 8.5 -Color $C.Muted -X 20 -Y 150
$adapterCard.Controls.Add($script:LblUi)
$adapterCard.Controls.Add((New-OstLabel -Text '内置负载' -Size 9.5 -Color $C.Muted -X 20 -Y 185))
$script:LblPayload = New-OstLabel -Text '--' -Size 9.5 -Bold -Color $C.Text -X 118 -Y 185
$script:LblPayload.AutoSize = $false; $script:LblPayload.Size = New-Object Drawing.Size(166, 23); $script:LblPayload.TextAlign = [Drawing.ContentAlignment]::MiddleRight
$adapterCard.Controls.Add($script:LblPayload)
$script:LblAdapterNote = New-OstLabel -Text '' -Size 8.5 -Color $C.Dim -X 20 -Y 221
$script:LblAdapterNote.AutoSize = $false; $script:LblAdapterNote.Size = New-Object Drawing.Size(264, 36)
$adapterCard.Controls.Add($script:LblAdapterNote)

# log panel
$logPanel = New-Object Windows.Forms.Panel
$logPanel.Location = New-Object Drawing.Point(28, 610); $logPanel.Size = New-Object Drawing.Size(924, 132); $logPanel.BackColor = $C.Log
$script:Form.Controls.Add($logPanel)
$logPanel.Controls.Add((New-OstLabel -Text '运行记录' -Size 8.5 -Bold -Color $C.Dim -X 14 -Y 9))
$script:LogBox = New-Object Windows.Forms.RichTextBox
$script:LogBox.Location = New-Object Drawing.Point(12, 33)
$script:LogBox.Size = New-Object Drawing.Size(900, 90)
$script:LogBox.BackColor = $C.Log; $script:LogBox.ForeColor = $C.Muted; $script:LogBox.BorderStyle = [Windows.Forms.BorderStyle]::None
$script:LogBox.ReadOnly = $true; $script:LogBox.Font = New-OstFont -Size 9
$script:LogBox.ScrollBars = [Windows.Forms.RichTextBoxScrollBars]::Vertical
$logPanel.Controls.Add($script:LogBox)

# fix Add-OstLog timestamp: use a real clock while retaining the same color writer.
function Add-OstLog {
    param([string]$Message, [Drawing.Color]$Color = $C.Muted)
    if (-not $script:LogBox) { return }
    $script:LogBox.SelectionStart = $script:LogBox.TextLength
    $script:LogBox.SelectionLength = 0
    $script:LogBox.SelectionColor = $C.Dim
    $script:LogBox.AppendText('[' + (Get-Date -Format 'HH:mm:ss') + '] ')
    $script:LogBox.SelectionColor = $Color
    $script:LogBox.AppendText("$Message`r`n")
    $script:LogBox.ScrollToCaret()
}

# ---------- UI state ----------
function Set-OstButtonState {
    param($Button, [bool]$Enabled, [Drawing.Color]$Back, [Drawing.Color]$Fore)
    $Button.Enabled = $Enabled
    if ($Enabled) { $Button.BackColor = $Back; $Button.ForeColor = $Fore }
    else { $Button.BackColor = $C.Card; $Button.ForeColor = $C.Dim }
}

function Get-OstStatePresentation {
    param([string]$State)
    switch ($State) {
        '已启用' { return [pscustomobject]@{ Text = '使用中'; Color = $C.Green; Title = 'OpenSteamTool 使用中'; Hint = 'Steam 会加载 OpenSteamTool。关闭左侧开关可暂停使用：文件保留并改名为 .off，可随时恢复。' } }
        '已禁用' { return [pscustomobject]@{ Text = '已暂停 · 可恢复'; Color = $C.Amber; Title = 'OpenSteamTool 已暂停'; Hint = '已停止加载 OpenSteamTool，Steam 使用原版 DLL；文件仍保留。打开左侧开关即可恢复。' } }
        '未安装' { return [pscustomobject]@{ Text = '未安装'; Color = $C.Muted; Title = '尚未安装 OpenSteamTool'; Hint = '点击下方“检查并修复组件”可部署自构建 1.5.8；不会改动游戏、存档或 Lua 清单。' } }
        default { return [pscustomobject]@{ Text = '需要修复'; Color = $C.Red; Title = 'OpenSteamTool 状态不完整'; Hint = '检测到部分残留或混合状态，建议先点击“检查并修复组件”恢复一致。' } }
    }
}

function Update-OstAvailability {
    $snap = $script:Snapshot
    if ($null -eq $snap) { return }
    $idle = -not $script:Busy
    $game = [bool](Get-Process -Name Phasmophobia -ErrorAction SilentlyContinue)
    $found = [bool]$snap.Found
    $installed = $found -and $snap.State -ne '未安装'
    $safe = $idle -and -not $game -and $found
    $toggleUsable = $safe -and ($snap.State -eq '已启用' -or $snap.State -eq '已禁用')
    $script:PrimaryToggle.Enabled = $toggleUsable
    $script:PrimaryToggle.Invalidate()
    Set-OstButtonState $script:BtnRepair ($safe) ([Drawing.Color]::FromArgb(17, 94, 89)) ([Drawing.Color]::FromArgb(153, 246, 228))
    Set-OstButtonState $script:BtnSync ($safe -and $installed) $C.PurpleDark $C.Purple
    Set-OstButtonState $script:BtnRemove ($safe -and $installed) ([Drawing.Color]::FromArgb(92, 36, 40)) ([Drawing.Color]::FromArgb(254, 202, 202))
    Set-OstButtonState $script:BtnSteamDir ($idle) $C.Raised $C.Text
    Set-OstButtonState $script:BtnOpenSteam ($idle -and $found) $C.Raised $C.Text
    $script:BtnRefresh.Enabled = ($idle -or $script:Busy)
    if ($script:Busy) { return }
    if ($game) {
        $script:ActionHint.Text = '检测到恐鬼症正在运行，已锁定修改操作。请先退出游戏（以及 SteamVR）。'
        $script:ActionHint.ForeColor = $C.Red
    } elseif (-not $snap.Found) {
        $script:ActionHint.Text = '尚未找到 Steam，请先点击“更改 Steam 目录”。'
        $script:ActionHint.ForeColor = $C.Amber
    } else {
        $presentation = Get-OstStatePresentation -State $snap.State
        $script:ActionHint.Text = $presentation.Hint
        $script:ActionHint.ForeColor = $C.Muted
    }
}

function Update-OstLiveIndicators {
    $steamProc = Get-Process -Name steam -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($steamProc) {
        $script:LblRuntime.Text = "● 运行中 · PID $($steamProc.Id)"
        $script:LblRuntime.ForeColor = $C.Green
    } else {
        $script:LblRuntime.Text = '○ 未运行'
        $script:LblRuntime.ForeColor = $C.Dim
    }
    $gameNow = [bool](Get-Process -Name Phasmophobia -ErrorAction SilentlyContinue)
    if ($null -ne $script:Snapshot -and $gameNow -ne $script:Snapshot.GameRunning) {
        $script:Snapshot.GameRunning = $gameNow
        if (-not $script:Busy) { Update-OstAvailability }
    }
}

function Update-OstView {
    param([switch]$LogResult)
    $script:Snapshot = Get-OstSnapshot
    $snap = $script:Snapshot
    $presentation = Get-OstStatePresentation -State $snap.State
    $script:LblKernelState.Text = $presentation.Text
    $script:LblKernelProfile.Text = $snap.Profile
    $script:LblEntry.Text = $snap.Entry
    $script:LblActive.Text = $snap.ActiveBody
    $script:LblOff.Text = $snap.OffFiles
    $script:LblVersion.Text = $snap.SteamVersion
    $script:LblSteamDir.Text = $(if ($snap.Found) { $snap.SteamDir } else { '未找到 Steam，请更改目录' })
    if ($snap.Metadata -like '维护分支*') { $script:LblMetadata.Text = 'huanyuejue/steam-monitor' }
    elseif ($snap.Metadata -like 'OpenSteam001*') { $script:LblMetadata.Text = 'OpenSteam001 官方旧源' }
    elseif ($snap.Metadata -like '自定义*') { $script:LblMetadata.Text = '自定义配置' }
    elseif ($snap.Metadata -like '缺少*') { $script:LblMetadata.Text = '缺少配置文件' }
    else { $script:LblMetadata.Text = '未检测到' }
    $script:LblClient.Text = $(if ($snap.ClientHash) { 'steamclient  ' + $snap.ClientHash.Substring(0, 12) + '…' } else { 'steamclient  --' })
    $script:LblUi.Text = $(if ($snap.UiHash) { 'steamui      ' + $snap.UiHash.Substring(0, 12) + '…' } else { 'steamui      --' })
    $script:LblCache.Text = "$($snap.CacheReady) / 3"
    $script:LblPayload.Text = $snap.PayloadText
    $script:LblAdapterNote.Text = $(if ($snap.State -eq '未安装') { '安装组件后会写入适配缓存' } else { $snap.AdapterNote })
    if (-not $script:Busy) {
        $script:LblKernelState.ForeColor = $presentation.Color
        $script:HeaderState.Text = '● ' + $presentation.Text
        $script:HeaderState.ForeColor = $presentation.Color
        $script:LblPrimaryTitle.Text = $presentation.Title
        $script:LblPrimaryTitle.ForeColor = $presentation.Color
        $script:UpdatingPrimaryToggle = $true
        try { $script:PrimaryToggle.Checked = ($snap.State -eq '已启用') } finally { $script:UpdatingPrimaryToggle = $false }
    }
    $script:LblKernelProfile.ForeColor = $(if ($snap.Profile -like '自构建*') { $C.Teal } else { $C.Text })
    $script:LblMetadata.ForeColor = $(if ($snap.Metadata -like '维护分支*') { $C.Green } elseif ($snap.Metadata -like '*建议修复*' -or $snap.Metadata -like '缺少*') { $C.Red } else { $C.Amber })
    $script:LblCache.ForeColor = $(if ($snap.CacheReady -eq 3) { $C.Green } else { $C.Amber })
    $script:LblPayload.ForeColor = $(if ($snap.PayloadOk) { $C.Green } else { $C.Red })
    Update-OstLiveIndicators
    Update-OstAvailability
    if ($LogResult) {
        Add-OstLog "状态已刷新：$($presentation.Text) · $($snap.Profile) · 缓存 $($snap.CacheReady)/3 · Steam $(if ($snap.SteamRunning) {'运行中'} else {'未运行'})" $(if ($snap.PayloadOk) { $C.Muted } else { $C.Amber })
    }
}

# ---------- background action execution ----------
function Read-OstSharedText {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return '' }
    try {
        $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try { $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8, $true); try { return $reader.ReadToEnd() } finally { $reader.Dispose() } }
        finally { $stream.Dispose() }
    } catch { return '' }
}

function Set-OstBusyView {
    $script:HeaderState.Text = '● 正在执行操作…'
    $script:HeaderState.ForeColor = $C.Amber
    $script:LblKernelState.ForeColor = $C.Amber
    $script:LblPrimaryTitle.Text = '正在执行操作…'
    $script:LblPrimaryTitle.ForeColor = $C.Amber
    $script:ActionHint.Text = "正在$($script:ActionLabel)，请稍候…（Steam 关闭/启动时可能需要几十秒）"
    $script:ActionHint.ForeColor = $C.Amber
    Update-OstAvailability
}

function Start-OstAction {
    param([string]$Id, [string]$Label, [string]$Confirm, [string]$DialogIcon = 'Question')
    if ($script:Busy) { return }
    if (-not $script:Snapshot.Found) {
        [void][Windows.Forms.MessageBox]::Show($script:Form, '尚未找到 Steam。请先点击“更改 Steam 目录”，选择包含 steam.exe 的根目录。', '未找到 Steam', 'OK', 'Warning')
        return
    }
    if (Get-Process -Name Phasmophobia -ErrorAction SilentlyContinue) {
        [void][Windows.Forms.MessageBox]::Show($script:Form, '检测到恐鬼症正在运行。请先退出游戏（以及 SteamVR），再更改 OpenSteamTool 的状态。', '游戏正在运行', 'OK', 'Warning')
        return
    }
    $answer = [Windows.Forms.MessageBox]::Show($script:Form, $Confirm, "$Label · 确认", 'YesNo', $DialogIcon, [Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($answer -ne [Windows.Forms.DialogResult]::Yes) {
        Add-OstLog "已取消：$Label" $C.Muted
        return
    }
    try {
        [void][IO.Directory]::CreateDirectory($script:LogDir)
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
        $script:ActionId = $Id
        $script:ActionLabel = $Label
        $script:ActionOut = Join-Path $script:LogDir "gui-$Id-$stamp.out.log"
        $script:ActionErr = Join-Path $script:LogDir "gui-$Id-$stamp.err.log"
        $manager = Join-Path $script:ManagerRoot 'OpenSteamTool-Manager.ps1'
        $command = "[Console]::OutputEncoding=[Text.UTF8Encoding]::new(`$false); & '$manager' -Action '$Id' -NoPause"
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $argLine = "-NoProfile -STA -ExecutionPolicy Bypass -EncodedCommand $encoded"
        $script:Busy = $true
        Set-OstBusyView
        Add-OstLog "开始：$Label" $C.Teal
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = 'powershell.exe'
        $psi.Arguments = $argLine
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
        $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
        $proc = New-Object Diagnostics.Process
        $proc.StartInfo = $psi
        if (-not $proc.Start()) { throw '无法启动 OpenSteamTool 管理子进程。' }
        $script:ActionStdOutTask = $proc.StandardOutput.ReadToEndAsync()
        $script:ActionStdErrTask = $proc.StandardError.ReadToEndAsync()
        $script:ActionProcess = $proc
    } catch {
        $script:Busy = $false
        $script:ActionProcess = $null
        Add-OstLog "无法启动操作：$($_.Exception.Message)" $C.Red
        Update-OstView
        [void][Windows.Forms.MessageBox]::Show($script:Form, $_.Exception.Message, '操作启动失败', 'OK', 'Warning')
    }
}

function Complete-OstAction {
    if (-not $script:ActionProcess) { return }
    $exitCode = $null
    try { $script:ActionProcess.WaitForExit(); $exitCode = [int]$script:ActionProcess.ExitCode } catch {}
    $out = ''
    $err = ''
    try { if ($script:ActionStdOutTask -and $script:ActionStdOutTask.Wait(1800)) { $out = [string]$script:ActionStdOutTask.Result } } catch {}
    try { if ($script:ActionStdErrTask -and $script:ActionStdErrTask.Wait(1800)) { $err = [string]$script:ActionStdErrTask.Result } } catch {}
    try { if ($script:ActionOut) { [IO.File]::WriteAllText($script:ActionOut, $out, $script:Utf8NoBom) } } catch {}
    try { if ($script:ActionErr) { [IO.File]::WriteAllText($script:ActionErr, $err, $script:Utf8NoBom) } } catch {}
    $lines = @()
    if ($out) { $lines += ($out -split "`r?`n") }
    # Windows PowerShell may serialize progress/Write-Host objects as CLIXML on
    # redirected stderr. Actual manager output is captured on stdout; raw stderr
    # remains in logs for diagnostics, but CLIXML plumbing is not shown as UI log.
    if ($err -and -not $err.TrimStart().StartsWith('#< CLIXML')) { $lines += ($err -split "`r?`n") }
    foreach ($line in $lines) {
        $s = $line.Trim()
        if (-not $s) { continue }
        $color = $C.Muted
        if ($s.StartsWith('[OK]')) { $color = $C.Green }
        elseif ($s.StartsWith('[*]')) { $color = $C.Blue }
        elseif ($s.StartsWith('[!]') -or $s -match '^警告|WARNING') { $color = $C.Amber }
        elseif ($s -match '失败|错误|异常|ERROR|Exception') { $color = $C.Red }
        elseif ($s -match '^========') { $color = $C.Teal }
        $display = $s.Replace('已临时禁用内核', '已暂停使用 OpenSteamTool（文件保留为 .off）').Replace('重新启用内核', '恢复使用 OpenSteamTool').Replace('已经是禁用状态', '已经处于暂停状态').Replace('临时禁用内核', '暂停使用 OpenSteamTool').Replace('内核生效', '组件生效').Replace('内核文件', '组件文件')
        Add-OstLog $display $color
    }
    $label = $script:ActionLabel
    $id = $script:ActionId
    try { $script:ActionProcess.Dispose() } catch {}
    $script:ActionProcess = $null
    $script:ActionStdOutTask = $null
    $script:ActionStdErrTask = $null
    $script:Busy = $false
    $script:ActionId = ''
    $script:ActionLabel = ''
    Update-OstView
    if ($exitCode -eq 0) {
        Add-OstLog "完成：$label（退出码 0）" $C.Green
    } else {
        Add-OstLog "结束：$label 未完全成功（退出码 $exitCode），请查看上方输出。" $C.Red
        [void][Windows.Forms.MessageBox]::Show($script:Form, "$label 未完全成功（退出码 $exitCode）。详细输出已写入运行记录和 logs 目录。", '操作未成功', 'OK', 'Warning')
    }
    if ($id -eq 'Sync' -and $exitCode -eq 0) {
        $script:ActionHint.Text = '适配数据检查完成。'
        $script:ActionHint.ForeColor = $C.Green
    } elseif ($exitCode -eq 0) {
        $displayState = (Get-OstStatePresentation -State $script:Snapshot.State).Text
        $script:ActionHint.Text = "$label 已完成，当前状态：$displayState"
        $script:ActionHint.ForeColor = $C.Green
    }
}

# ---------- secondary actions ----------
function Select-OstSteamDir {
    if ($script:Busy) { return }
    $dlg = New-Object Windows.Forms.OpenFileDialog
    $dlg.Title = '选择 Steam 根目录里的 steam.exe'
    $dlg.Filter = 'steam.exe|steam.exe'
    $dlg.CheckFileExists = $true
    if ($script:Snapshot.Found) { $dlg.InitialDirectory = $script:Snapshot.SteamDir }
    if ($dlg.ShowDialog($script:Form) -ne [Windows.Forms.DialogResult]::OK) { return }
    $dir = Split-Path -Parent $dlg.FileName
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'steam.exe'))) {
        [void][Windows.Forms.MessageBox]::Show($script:Form, "选择的目录没有 steam.exe：$dir", '目录无效', 'OK', 'Warning')
        return
    }
    try {
        [void][IO.Directory]::CreateDirectory($script:ConfigDir)
        [IO.File]::WriteAllText((Join-Path $script:ConfigDir 'steam_path.txt'), (Resolve-Path -LiteralPath $dir).Path, $script:Utf8NoBom)
        Add-OstLog "已保存 Steam 目录：$((Resolve-Path -LiteralPath $dir).Path)" $C.Green
        Update-OstView -LogResult
    } catch {
        Add-OstLog "保存 Steam 目录失败：$($_.Exception.Message)" $C.Red
        [void][Windows.Forms.MessageBox]::Show($script:Form, $_.Exception.Message, '保存失败', 'OK', 'Warning')
    }
}

function Open-OstSteamDir {
    if ($script:Snapshot -and $script:Snapshot.Found) {
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $script:Snapshot.SteamDir + '"') } catch {}
    }
}

# ---------- events ----------
$script:BtnRepair.Add_Click({
    Start-OstAction -Id 'Install' -Label '检查并修复组件' -Confirm "将校验内置 OpenSteamTool 1.5.8 自构建负载，备份现有组件文件并重新部署到 Steam 目录，然后校验哈希。`r`n`r`n若 Steam 正在运行且没有游戏在运行，会自动正常关闭 Steam，完成后重新启动。`r`n不会改动 Lua 清单、游戏文件或账号配置。`r`n`r`n确定检查并修复组件吗？"
})
$script:PrimaryToggle.Add_CheckedChanged({
    if ($script:UpdatingPrimaryToggle -or $script:Busy) { return }
    $snap = $script:Snapshot
    if ($null -eq $snap) { return }
    $wanted = [bool]$script:PrimaryToggle.Checked
    if ($snap.State -eq '已启用' -and -not $wanted) {
        Start-OstAction -Id 'Disable' -Label '暂停使用 OpenSteamTool' -Confirm "暂停使用 OpenSteamTool？`r`n`r`n文件会保留并改名为 .off，Steam 下次启动时使用原版 DLL。随时可以恢复；不会删除任何程序，也不会改动游戏、存档或 Lua 清单。`r`n`r`n若 Steam 正在运行且没有游戏在运行，会自动正常关闭并在完成后重启。`r`n`r`n确定暂停使用吗？"
        if (-not $script:Busy -and $script:Snapshot.State -eq '已启用') {
            $script:UpdatingPrimaryToggle = $true
            try { $script:PrimaryToggle.Checked = $true } finally { $script:UpdatingPrimaryToggle = $false }
        }
    } elseif ($snap.State -eq '已禁用' -and $wanted) {
        Start-OstAction -Id 'Enable' -Label '恢复使用 OpenSteamTool' -Confirm "恢复使用 OpenSteamTool？`r`n`r`n将把保留的 .off 文件恢复为有效组件，并统一切回默认 dwmapi.dll 入口。`r`n`r`n若 Steam 正在运行且没有游戏在运行，会自动正常关闭并在完成后重启。`r`n`r`n确定恢复使用吗？"
        if (-not $script:Busy -and $script:Snapshot.State -eq '已禁用') {
            $script:UpdatingPrimaryToggle = $true
            try { $script:PrimaryToggle.Checked = $false } finally { $script:UpdatingPrimaryToggle = $false }
        }
    } else {
        $script:UpdatingPrimaryToggle = $true
        try { $script:PrimaryToggle.Checked = ($snap.State -eq '已启用') } finally { $script:UpdatingPrimaryToggle = $false }
    }
})
$script:BtnRemove.Add_Click({
    Start-OstAction -Id 'Remove' -Label '彻底卸载并移除' -DialogIcon 'Warning' -Confirm "彻底卸载并移除 OpenSteamTool？`r`n`r`n将从 Steam 目录删除已识别的活动文件、.off 暂停副本、version.dll.disabled，以及 opensteamtool.toml 和 opensteamtool\ 适配缓存目录。`r`n`r`n删除前会把相关文件备份到本机 %LOCALAPPDATA%\OpenSteamToolManager\backups\remove-时间戳，之后可通过安装/修复重新部署。不会修改游戏文件、存档或 Lua 清单。`r`n`r`n若 Steam 正在运行且没有游戏在运行，会自动正常关闭并在完成后重启为原版状态。`r`n`r`n此操作与“关闭开关暂停使用”不同，会真正清理 Steam 目录里的 OpenSteamTool 文件。确定继续吗？"
})
$script:BtnSync.Add_Click({
    Start-OstAction -Id 'Sync' -Label '检查 / 补齐适配数据' -Confirm "将计算当前 Steam 的 steamclient64.dll 与 steamui.dll 指纹，检查三份 pattern/IPC TOML 缓存。只在缺失时从维护分支下载并校验。`r`n若缓存齐全不会联网；若下载补齐且 Steam 正在运行，可能会自动重启 Steam。`r`n`r`n确定检查 / 补齐吗？"
})
$script:BtnSteamDir.Add_Click({ Select-OstSteamDir })
$script:BtnOpenSteam.Add_Click({ Open-OstSteamDir })
$script:BtnRefresh.Add_Click({
    if ($script:Busy) { return }
    Update-OstView -LogResult
})

$script:Timer = New-Object Windows.Forms.Timer
$script:Timer.Interval = 300
$script:Timer.Add_Tick({
    if ($script:Busy -and $script:ActionProcess) {
        $done = $false
        try { $done = $script:ActionProcess.HasExited } catch { $done = $true }
        if ($done) {
            try { Complete-OstAction } catch { Add-OstLog "读取操作结果失败：$($_.Exception.Message)" $C.Red; $script:Busy = $false; $script:ActionProcess = $null; Update-OstView }
        }
    } elseif (-not $script:Busy) {
        try { Update-OstLiveIndicators } catch {}
    }
})

$script:Form.Add_Shown({
    Add-OstLog '图形界面已就绪。正在读取 Steam 与 OpenSteamTool 状态…' $C.Teal
    try { Update-OstView -LogResult } catch {
        Add-OstLog "初始状态读取失败：$($_.Exception.Message)" $C.Red
        $script:HeaderState.Text = '● 状态读取失败'
        $script:HeaderState.ForeColor = $C.Red
    }
    $script:Timer.Start()
})

$script:Form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($script:Busy) {
        [void][Windows.Forms.MessageBox]::Show($script:Form, '当前操作正在执行，请等待完成后再关闭界面。', '操作进行中', 'OK', 'Information')
        $eventArgs.Cancel = $true
        return
    }
    try { $script:Timer.Stop(); $script:Timer.Dispose() } catch {}
})

try { [void]$script:Form.ShowDialog() } catch {
    [void][Windows.Forms.MessageBox]::Show("界面启动失败：$($_.Exception.Message)", 'OpenSteamTool 傻瓜管理器', 'OK', 'Error')
} finally {
    try { $script:Form.Dispose() } catch {}
}
