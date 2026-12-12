[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$Yes,
    [string]$InstallDir,
    [string]$DesktopDir,
    [string]$StartMenuDir,
    [string]$ConfigDir,
    [string]$SteamPath,
    [string]$BackupRoot,
    [string]$HardwareOverride,
    [string]$VRChatRegKey,
    [switch]$SkipWindows
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
trap {
    Write-Host ''
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$OnWindows = ($env:OS -eq 'Windows_NT')
$SourceRoot = Split-Path -Parent $PSScriptRoot
if (-not $InstallDir) { $InstallDir = Join-Path $env:LOCALAPPDATA 'VRChatOptimizer\app' }
if (-not $DesktopDir) { $DesktopDir = [Environment]::GetFolderPath('Desktop') }
if (-not $StartMenuDir) { $StartMenuDir = Join-Path ([Environment]::GetFolderPath('Programs')) 'VRChat Optimizer' }
$PlayName = 'Play VRChat (Optimized).lnk'

$pass = @{}
foreach ($n in 'ConfigDir', 'SteamPath', 'BackupRoot', 'HardwareOverride', 'VRChatRegKey') {
    $v = Get-Variable -Name $n -ValueOnly
    if ($v) { $pass[$n] = $v }
}
$pass['NoOpen'] = $true
if ($SkipWindows) { $pass['SkipWindows'] = $true }
$Testing = [bool]$SteamPath

function Write-Step([string]$Text) { Write-Host "  $Text" }
function Write-Done([string]$Text) { Write-Host "  [ok] $Text" -ForegroundColor Green }
function Write-Note([string]$Text) { Write-Host "  [!] $Text" -ForegroundColor Yellow }

function Test-Running([string]$Name) {
    if ($Testing -or -not $OnWindows) { return $false }
    return [bool](Get-Process -Name $Name -ErrorAction SilentlyContinue)
}

function Wait-Closed([string[]]$Names, [string]$Label, [string]$How) {
    $open = @($Names | Where-Object { Test-Running $_ })
    if ($open.Count -eq 0) { return $true }
    if ($Yes) { return $false }
    Write-Host ''
    Write-Note "$Label is open. $How"
    Write-Host '      Waiting for it to close... (press S to skip this part)'
    while (@($Names | Where-Object { Test-Running $_ }).Count -gt 0) {
        try {
            if ([Console]::KeyAvailable) {
                $k = [Console]::ReadKey($true)
                if ($k.Key -eq 'S') { Write-Note "Skipped. Run Install again later to finish the $Label part."; return $false }
            }
        } catch { Write-Verbose 'No console input.' }
        Start-Sleep -Milliseconds 700
    }
    Write-Done "$Label closed."
    return $true
}

function Invoke-Tool([string[]]$ToolArgs, [hashtable]$Named) {
    $script = Join-Path $InstallDir 'scripts\Optimize-VRChat.ps1'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) + $ToolArgs
    foreach ($k in $Named.Keys) {
        if ($Named[$k] -is [bool]) { $argList += "-$k" } else { $argList += "-$k"; $argList += [string]$Named[$k] }
    }
    $exe = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh' } else { 'powershell' }
    $out = & $exe @argList 2>&1 | Out-String
    $logDir = Split-Path -Parent $InstallDir
    [System.IO.File]::WriteAllText((Join-Path $logDir 'last-run.log'), $out)
    return [pscustomobject]@{ Output = $out; Code = $LASTEXITCODE }
}

function Find-VRChatIcon {
    if (-not $OnWindows) { return $null }
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return $null }
    $roots = @($steam)
    $lf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $lf) {
        foreach ($l in Get-Content -LiteralPath $lf) { if ($l -match '"path"\s+"([^"]+)"') { $roots += ($Matches[1] -replace '\\\\', '\') } }
    }
    foreach ($r in $roots) {
        $exe = Join-Path $r 'steamapps\common\VRChat\VRChat.exe'
        if (Test-Path -LiteralPath $exe) { return $exe }
    }
    return $null
}

function New-Shortcut([string]$Path, [string]$Target, [string]$Description, [string]$Icon) {
    if (-not $OnWindows) { return }
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($Path)
    $lnk.TargetPath = $Target
    $lnk.WorkingDirectory = Split-Path -Parent $Target
    $lnk.Description = $Description
    $lnk.WindowStyle = 7
    if ($Icon) { $lnk.IconLocation = "$Icon,0" }
    $lnk.Save()
}

function Show-Result($Result) {
    foreach ($l in ($Result.Output -split "`r?`n")) {
        $t = $l.Trim()
        if ($t -match '^\[ok\] (VRChat|Steam|SteamVR|Windows|config|GPU|Setting|Graphics)' -and $t -notmatch 'GPU driver|GPU scheduling') { Write-Host "  $t" -ForegroundColor Green }
        elseif ($t -match '^\[skip\]') { Write-Host "  $t" -ForegroundColor Yellow }
        elseif ($t -match '^ERROR|already optimal|No backup') { Write-Host "  $t" }
    }
}

if ($Uninstall) {
    Write-Host ''
    Write-Host '== Uninstall VRChat Optimizer ==' -ForegroundColor Cyan
    $vr = Wait-Closed @('VRChat') 'VRChat' 'Close VRChat so its settings can be put back.'
    $sv = Wait-Closed @('vrserver', 'vrmonitor') 'SteamVR' 'Close SteamVR so its setting can be put back.'
    $st = Wait-Closed @('steam') 'Steam' 'Exit Steam (tray icon > Exit Steam) so VRChat''s launch options can be put back.'
    if (-not $vr -or -not $sv -or -not $st) { throw 'Close the apps above and run Uninstall again. Nothing was removed.' }
    $restorePass = $pass.Clone(); $restorePass.Remove('NoOpen'); $restorePass.Remove('SkipWindows')
    $seen = @{}
    for ($i = 0; $i -lt 100; $i++) {
        $r = Invoke-Tool @('-Restore') $restorePass
        if ($r.Output -match 'No backup to restore') { break }
        $m = [regex]::Match($r.Output, 'Restoring backup from (\S+)')
        if ($m.Success) {
            if ($seen.ContainsKey($m.Groups[1].Value)) { throw 'A backup could not be fully restored. See last-run.log next to the app folder.' }
            $seen[$m.Groups[1].Value] = $true
        }
        if ($r.Code -ne 0) { Show-Result $r; throw 'Restore failed. See last-run.log next to the app folder.' }
    }
    Write-Done "Put back everything from $($seen.Count) optimizer run(s)."
    foreach ($p in @((Join-Path $DesktopDir $PlayName), $StartMenuDir)) {
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force }
    }
    Write-Done 'Shortcuts removed.'
    if (Test-Path -LiteralPath $InstallDir) {
        if ($OnWindows -and -not $Testing) {
            Start-Process -FilePath 'cmd.exe' -ArgumentList "/c timeout /t 3 /nobreak >nul & rmdir /s /q `"$InstallDir`"" -WindowStyle Hidden
        } else {
            Remove-Item -LiteralPath $InstallDir -Recurse -Force
        }
    }
    Write-Done 'VRChat Optimizer removed. VRChat is back to how it was.'
    return
}

Write-Host ''
Write-Host '== Install VRChat Optimizer ==' -ForegroundColor Cyan
Write-Step 'Only VRChat''s own settings are changed. Other apps are never closed or touched, and everything can be undone.'

$srcFull = [System.IO.Path]::GetFullPath($SourceRoot).TrimEnd('\', '/')
$dstFull = [System.IO.Path]::GetFullPath($InstallDir).TrimEnd('\', '/')
if ($srcFull -ne $dstFull) {
    if (-not (Test-Path -LiteralPath $InstallDir)) { New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null }
    foreach ($item in 'scripts', 'Launch-VRChat.cmd', 'Optimize-VRChat.cmd', 'Restore-VRChat.cmd', 'Uninstall.cmd', 'Install.cmd', 'LICENSE', 'README.md') {
        $src = Join-Path $SourceRoot $item
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $InstallDir -Recurse -Force }
    }
    if ($OnWindows) { Get-ChildItem -LiteralPath $InstallDir -Recurse -File | Unblock-File -ErrorAction SilentlyContinue }
}
Write-Done "Installed to $InstallDir"

$vrOk = Wait-Closed @('VRChat') 'VRChat' 'Close VRChat so its graphics settings can be set (it saves over them when it closes).'
$steamOk = Wait-Closed @('steam') 'Steam' 'Exit Steam (tray icon > Exit Steam) so VRChat''s launch options can be set. You can start it again right after.'

Write-Host ''
Write-Step 'Optimizing VRChat for this PC...'
$r = Invoke-Tool @('-Yes') $pass
Show-Result $r
if ($r.Code -ne 0) { throw 'The optimizer stopped with an error. Nothing was left half-changed; see last-run.log next to the app folder.' }

$icon = Find-VRChatIcon
New-Shortcut (Join-Path $DesktopDir $PlayName) (Join-Path $InstallDir 'Launch-VRChat.cmd') 'Start VRChat with the optimized settings' $icon
New-Shortcut (Join-Path $StartMenuDir $PlayName) (Join-Path $InstallDir 'Launch-VRChat.cmd') 'Start VRChat with the optimized settings' $icon
New-Shortcut (Join-Path $StartMenuDir 'Uninstall VRChat Optimizer.lnk') (Join-Path $InstallDir 'Uninstall.cmd') 'Put VRChat back to how it was and remove the optimizer' $null
New-Shortcut (Join-Path $StartMenuDir 'Re-optimize VRChat.lnk') (Join-Path $InstallDir 'Install.cmd') 'Run the optimizer again (after a hardware or driver change)' $null
Write-Done 'Added "Play VRChat (Optimized)" to your desktop and Start menu.'

Write-Host ''
if (-not $vrOk -or -not $steamOk) { Write-Note 'Some steps were skipped because an app was open. Run Install again any time to finish them.' }
Write-Host '  Done! Play VRChat with the "Play VRChat (Optimized)" shortcut.' -ForegroundColor Cyan
Write-Host '  To undo everything: Start menu > VRChat Optimizer > Uninstall VRChat Optimizer.'
