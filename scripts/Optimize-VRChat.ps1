[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Optimize')]
param(
    [Parameter(ParameterSetName = 'Optimize')]
    [ValidateSet('Auto', 'Quality', 'Balanced', 'Performance')]
    [string]$Mode = 'Auto',

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$Yes,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$ReportOnly,

    [Parameter(ParameterSetName = 'Optimize')]
    [string]$CacheDirectory,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$SkipSteamVR,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$SkipWindows,

    [Parameter(ParameterSetName = 'Restore', Mandatory = $true)]
    [switch]$Restore,

    [string]$ConfigDir,
    [string]$SteamPath,
    [string]$BackupRoot,
    [string]$HardwareOverride
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
trap {
    Write-Host ''
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'If something was already changed, run this script with -Restore to undo it.' -ForegroundColor Red
    exit 1
}

$VRChatAppId = '438100'
$OnWindows = ($env:OS -eq 'Windows_NT')

function Write-Title([string]$Text) { Write-Host ''; Write-Host "== $Text ==" -ForegroundColor Cyan }
function Write-Item([string]$Label, [string]$Value) { Write-Host ("  {0,-22} {1}" -f $Label, $Value) }
function Write-Ok([string]$Text) { Write-Host "  [ok] $Text" -ForegroundColor Green }
function Write-Skip([string]$Text) { Write-Host "  [skip] $Text" -ForegroundColor Yellow }

function Read-JsonObject([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $text = [System.IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($text)) { return (New-Object PSObject) }
    try { return ($text | ConvertFrom-Json) }
    catch { throw "'$Path' is not valid JSON, so it was left alone: $($_.Exception.Message)" }
}

function Save-JsonObject([string]$Path, $Object) {
    $json = ConvertTo-Json -InputObject $Object -Depth 20

    $null = $json | ConvertFrom-Json
    $tmp = "$Path.tmp-vrcopt"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, $json + [Environment]::NewLine, $utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Get-JsonProp($Object, [string]$Name) {
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function Test-JsonProp($Object, [string]$Name) {
    return ($null -ne $Object -and $null -ne $Object.PSObject.Properties[$Name])
}

function Set-JsonProp($Object, [string]$Name, $Value) {
    if (Test-JsonProp $Object $Name) { $Object.PSObject.Properties[$Name].Value = $Value }
    else { $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

function Remove-JsonProp($Object, [string]$Name) {
    if (Test-JsonProp $Object $Name) { $Object.PSObject.Properties.Remove($Name) }
}

function Get-VRChatDataDir {
    if ($ConfigDir) { return $ConfigDir }
    if (-not $env:USERPROFILE) { throw 'Could not find your user folder. Pass -ConfigDir.' }
    return (Join-Path $env:USERPROFILE 'AppData\LocalLow\VRChat\VRChat')
}

function Get-SteamRoot {
    if ($SteamPath) { return $SteamPath }
    if (-not $OnWindows) { return $null }
    $key = Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue
    if ($key -and ($key.PSObject.Properties.Name -contains 'SteamPath')) {
        return ($key.SteamPath -replace '/', '\')
    }
    return $null
}

function Find-VRChatExe([string]$SteamRoot) {
    if (-not $SteamRoot) { return $null }
    $libraries = @()
    $vdf = Join-Path $SteamRoot 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($line in Get-Content -LiteralPath $vdf) {
            if ($line -match '^\s*"path"\s*"(.+)"\s*$') { $libraries += ($Matches[1] -replace '\\\\', '\') }
        }
    }
    $libraries += $SteamRoot
    foreach ($lib in ($libraries | Select-Object -Unique)) {
        $exe = Join-Path $lib 'steamapps\common\VRChat\VRChat.exe'
        if (Test-Path -LiteralPath $exe) { return (Resolve-Path -LiteralPath $exe).Path }
    }
    return $null
}

function Test-SteamVRRunning {

    if ($SteamPath -or -not $OnWindows) { return $false }
    return [bool](Get-Process -Name 'vrserver', 'vrmonitor' -ErrorAction SilentlyContinue)
}

function Get-GpuInfo {
    $gpus = @()
    $classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $vramByName = @{}
    foreach ($sub in Get-ChildItem -Path $classKey -ErrorAction SilentlyContinue) {
        $props = Get-ItemProperty -Path $sub.PSPath -ErrorAction SilentlyContinue
        if ($props -and ($props.PSObject.Properties.Name -contains 'HardwareInformation.qwMemorySize') -and
            ($props.PSObject.Properties.Name -contains 'DriverDesc')) {
            $vramByName[$props.DriverDesc] = [math]::Round([double]$props.'HardwareInformation.qwMemorySize' / 1GB)
        }
    }
    foreach ($vc in Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue) {
        $vram = 0
        if ($vramByName.ContainsKey($vc.Name)) { $vram = $vramByName[$vc.Name] }
        elseif ($vc.AdapterRAM) { $vram = [math]::Round([double]$vc.AdapterRAM / 1GB) }
        $gpus += [pscustomobject]@{
            Name    = $vc.Name
            VramGB  = $vram
            Width   = $vc.CurrentHorizontalResolution
            Height  = $vc.CurrentVerticalResolution
            Refresh = $vc.CurrentRefreshRate
        }
    }
    return $gpus
}

function Get-Hardware {
    if ($HardwareOverride) { return (Get-Content -LiteralPath $HardwareOverride -Raw | ConvertFrom-Json) }

    $gpus = @(Get-GpuInfo)

    $gpu = $gpus | Sort-Object @{ Expression = { if ($_.Name -match 'NVIDIA|Radeon RX|Radeon Pro|Arc') { 0 } else { 1 } } },
                               @{ Expression = { $_.VramGB }; Descending = $true } | Select-Object -First 1
    $display = $gpus | Where-Object { $_.Width } | Select-Object -First 1
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue

    return [pscustomobject]@{
        GpuName      = if ($gpu) { $gpu.Name } else { 'Unknown' }
        GpuVramGB    = if ($gpu) { $gpu.VramGB } else { 0 }
        GpuCount     = $gpus.Count
        CpuName      = if ($cpu) { $cpu.Name.Trim() } else { 'Unknown' }
        CpuThreads   = if ($cpu) { $cpu.NumberOfLogicalProcessors } else { 0 }
        RamGB        = if ($cs) { [math]::Round([double]$cs.TotalPhysicalMemory / 1GB) } else { 0 }
        ScreenWidth  = if ($display) { $display.Width } else { 1920 }
        ScreenHeight = if ($display) { $display.Height } else { 1080 }
        ScreenHz     = if ($display) { $display.Refresh } else { 60 }
    }
}

function Get-HeadsetInfo($SteamVRSettings) {
    $info = [pscustomobject]@{ Model = $null; Driver = $null; Hz = $null; Streamer = $null }
    $last = Get-JsonProp $SteamVRSettings 'LastKnown'
    if ($last) {
        $info.Model = Get-JsonProp $last 'HMDModel'
        $info.Driver = Get-JsonProp $last 'ActualHMDDriver'
    }
    $sv = Get-JsonProp $SteamVRSettings 'steamvr'
    if ($sv) { $info.Hz = Get-JsonProp $sv 'preferredRefreshRate' }
    switch ($info.Driver) {
        'vrlink'      { $info.Streamer = 'Steam Link' }
        'oculus'      { $info.Streamer = 'Meta Quest Link' }
        'VirtualDesktop' { $info.Streamer = 'Virtual Desktop' }
    }
    if ($OnWindows -and (Get-Process -Name 'VirtualDesktop.Streamer' -ErrorAction SilentlyContinue)) { $info.Streamer = 'Virtual Desktop' }
    return $info
}

function Get-FreeDiskGB([string]$Path) {
    try {
        $root = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($Path))
        return [math]::Floor((New-Object System.IO.DriveInfo($root)).AvailableFreeSpace / 1GB)
    } catch { return 0 }
}

function Get-GpuTier([string]$Name) {
    $n = $Name.ToUpperInvariant()
    if ($n -match 'RTX\s*(4080|4090|5080|5090|3090)|RTX\s*5070\s*TI|RTX\s*4070\s*TI\s*SUPER|RX\s*7900\s*XTX|RX\s*9070\s*XT') { return 4 }
    if ($n -match 'RTX\s*(3070|3080|4070|5070)|RTX\s*2080\s*TI|RX\s*(6800|6900|6950|7800|7900|9070)|ARC\s*B770') { return 3 }
    if ($n -match 'RTX\s*(2060|2070|2080|3060|4060|5060)|GTX\s*1080\s*TI|RX\s*(5700|6600|6650|6700|6750|7600|7700|9060)|ARC\s*(A750|A770|B570|B580)') { return 2 }
    return 1
}

function Get-Plan($Hw, $Headset, [string]$CacheDir, [double]$GlobalSsPct, [double]$AutoSsPct, [int]$ExistingCache) {
    $tier = Get-GpuTier $Hw.GpuName
    if ($Mode -eq 'Quality') { $tier = [math]::Min(4, $tier + 1) }
    if ($Mode -eq 'Performance') { $tier = [math]::Max(1, $tier - 1) }
    $isNvidia = $Hw.GpuName -match 'NVIDIA'
    $isRtx = $Hw.GpuName -match 'RTX'
    $isAmd = $Hw.GpuName -match 'AMD|Radeon'
    $screenPixels = [double]$Hw.ScreenWidth * $Hw.ScreenHeight

    $free = Get-FreeDiskGB $CacheDir
    $cache = 30
    if ($free -ge 400) { $cache = 200 } elseif ($free -ge 200) { $cache = 100 } elseif ($free -ge 100) { $cache = 50 }
    if ($ExistingCache -gt $cache) { $cache = $ExistingCache }
    $camW = 3840; $camH = 2160
    if ($tier -le 1 -or $Hw.GpuVramGB -le 4) { $camW = 1920; $camH = 1080 }
    $config = [ordered]@{
        cache_size            = $cache
        cache_expiry_delay    = 60
        camera_res_width      = $camW
        camera_res_height     = $camH
        screenshot_res_width  = $camW
        screenshot_res_height = $camH
    }
    if ($CacheDirectory) { $config['cache_directory'] = ($CacheDirectory -replace '\\', '/') }

    $msaaDesktop = @('', 'x2', 'x4', 'x8', 'x8')[$tier]
    $msaaVR = @('', 'x2', 'x4', 'x4', 'x8')[$tier]
    $mirror = @('', 'Quarter', 'Half', 'Half', 'Full')[$tier]
    $shadows = @('', 'Low', 'Medium', 'High', 'High')[$tier]
    $shown = 10
    if ($Hw.RamGB -ge 32) { $shown = 30 } elseif ($Hw.RamGB -ge 16) { $shown = 20 }
    if ($tier -ge 4 -and $Hw.RamGB -ge 32) { $shown = 40 }

    $dsr = $null
    if ($tier -ge 2) {
        $factors = @(1.78, 2.25)
        $pick = if ($tier -ge 3) { 1 } else { 0 }
        if ($screenPixels -ge 4500000) { $pick = [math]::Max(0, $pick - 1) }
        if ($Hw.GpuVramGB -gt 0 -and $Hw.GpuVramGB -lt 8) { $pick = -1 }
        if ($pick -ge 0) {
            $f = $factors[$pick]
            $scale = @{ '1.78' = 4.0 / 3.0; '2.25' = 1.5 }[[string]$f]
            $dsr = [pscustomobject]@{
                Factor = $f
                Width  = [int]([math]::Round($Hw.ScreenWidth * $scale))
                Height = [int]([math]::Round($Hw.ScreenHeight * $scale))
            }
        }
    }

    if ($dsr -and $tier -le 2) { $msaaDesktop = 'x2 with DLDSR/VSR (x4 without)' }

    $hz = 90
    if ($Headset.Hz) { $hz = [int]$Headset.Hz }
    if ($AutoSsPct -gt 0) {
        $factor = @{ Auto = 0.8; Balanced = 0.8; Quality = 1.0; Performance = 0.65 }[$Mode]
        $target = [math]::Round($AutoSsPct * $factor / 5) * 5
    } else {
        $baseTarget = @(0, 70, 100, 130, 160)[$tier]
        $target = [math]::Round($baseTarget * [math]::Min(1.0, 90.0 / $hz) / 5) * 5
    }
    $perApp = [math]::Round(($target / $GlobalSsPct * 100) / 5) * 5
    $perApp = [math]::Max(20, [math]::Min(500, $perApp))

    $launch = @()
    if ($Hw.ScreenHz -gt 90) { $launch += "--fps=$($Hw.ScreenHz)" }
    $affinityNote = $null
    if ($Hw.CpuName -match '(7950X3D|9950X3D)') { $launch += '--affinity=FFFF'; $affinityNote = 'keeps VRChat on the 3D V-Cache cores' }
    elseif ($Hw.CpuName -match '(7900X3D|9900X3D)') { $launch += '--affinity=FFF'; $affinityNote = 'keeps VRChat on the 3D V-Cache cores' }

    return [pscustomobject]@{
        Tier = $tier; IsNvidia = $isNvidia; IsRtx = $isRtx; IsAmd = $isAmd
        FreeDiskGB = $free; Config = $config
        MsaaDesktop = $msaaDesktop; MsaaVR = $msaaVR; Mirror = $mirror; Shadows = $shadows; MaxShown = $shown
        Dsr = $dsr; VrHz = $hz; VrTarget = $target; VrPerApp = [int]$perApp; GlobalSsPct = $GlobalSsPct
        Launch = ($launch -join ' '); AffinityNote = $affinityNote
    }
}

function Get-BackupRoot {
    if ($BackupRoot) { return $BackupRoot }
    if ($env:LOCALAPPDATA) { return (Join-Path $env:LOCALAPPDATA 'VRChatOptimizer\backups') }
    return (Join-Path (Get-VRChatDataDir) 'VRChatOptimizer-backups')
}

function Save-Manifest($Manifest, [string]$Dir) {
    if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
    $Manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Dir 'manifest.json') -Encoding UTF8
}

function New-Manifest {
    return [pscustomobject]@{
        Created  = (Get-Date).ToString('s')
        Tool     = 'VRChat Optimizer'
        Config   = $null
        SteamVR  = $null
        Registry = @()
    }
}

function Set-VRChatConfig($Manifest, [string]$Path, $Values) {
    $existed = Test-Path -LiteralPath $Path -PathType Leaf
    $obj = Read-JsonObject $Path
    if ($null -eq $obj) { $obj = New-Object PSObject }
    $record = [pscustomobject]@{ Path = $Path; FileExisted = $existed; Keys = @() }
    foreach ($k in $Values.Keys) {
        $record.Keys += [pscustomobject]@{ Name = $k; Existed = (Test-JsonProp $obj $k); Value = (Get-JsonProp $obj $k) }
        Set-JsonProp $obj $k $Values[$k]
    }
    $Manifest.Config = $record
    Save-Manifest $Manifest $script:backupDir
    Save-JsonObject $Path $obj
}

function Set-SteamVRResolution($Manifest, [string]$Path, [int]$Percent) {
    $obj = Read-JsonObject $Path
    if ($null -eq $obj) { throw "SteamVR settings not found at $Path." }
    $section = "steam.app.$VRChatAppId"
    $app = Get-JsonProp $obj $section
    $sectionExisted = $null -ne $app
    if (-not $sectionExisted) { $app = New-Object PSObject; Set-JsonProp $obj $section $app }
    $Manifest.SteamVR = [pscustomobject]@{
        Path = $Path; Section = $section; SectionExisted = $sectionExisted
        Name = 'resolutionScale'; Existed = (Test-JsonProp $app 'resolutionScale'); Value = (Get-JsonProp $app 'resolutionScale')
    }
    Set-JsonProp $app 'resolutionScale' $Percent
    Save-Manifest $Manifest $script:backupDir
    Save-JsonObject $Path $obj
}

function Set-RegistryValueTracked($Manifest, [string]$Key, [string]$Name, $Value, [string]$Kind) {
    $existed = $false; $old = $null
    $props = Get-ItemProperty -Path $Key -ErrorAction SilentlyContinue
    if ($props -and ($props.PSObject.Properties.Name -contains $Name)) { $existed = $true; $old = $props.$Name }
    $Manifest.Registry += [pscustomobject]@{ Key = $Key; Name = $Name; Kind = $Kind; Existed = $existed; Value = $old }
    Save-Manifest $Manifest $script:backupDir
    if (-not (Test-Path -Path $Key)) { New-Item -Path $Key -Force | Out-Null }
    New-ItemProperty -Path $Key -Name $Name -Value $Value -PropertyType $Kind -Force | Out-Null
}

function Invoke-Restore {
    $root = Get-BackupRoot
    $latest = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike '*.restored' -and (Test-Path (Join-Path $_.FullName 'manifest.json')) } |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $latest) { throw "No backup to restore in $root." }
    $m = Get-Content -LiteralPath (Join-Path $latest.FullName 'manifest.json') -Raw | ConvertFrom-Json
    Write-Title "Restoring backup from $($latest.Name)"

    if (-not $PSCmdlet.ShouldProcess($latest.FullName, 'Restore all settings from backup')) { return }

    if ($m.Config) {
        $obj = Read-JsonObject $m.Config.Path
        if ($null -ne $obj) {
            foreach ($k in @($m.Config.Keys)) {
                if ($k.Existed) { Set-JsonProp $obj $k.Name $k.Value } else { Remove-JsonProp $obj $k.Name }
            }
            if (-not $m.Config.FileExisted -and @($obj.PSObject.Properties).Count -eq 0) {
                Remove-Item -LiteralPath $m.Config.Path
                Write-Ok 'config.json removed (you had none before).'
            } else {
                Save-JsonObject $m.Config.Path $obj
                Write-Ok 'config.json restored.'
            }
        }
    }

    $partial = $false
    if ($m.SteamVR -and (Test-SteamVRRunning)) {
        Write-Skip 'SteamVR is running. Close SteamVR and run -Restore again to restore its setting.'
        $partial = $true
    } elseif ($m.SteamVR) {
        $obj = Read-JsonObject $m.SteamVR.Path
        if ($null -ne $obj) {
            $app = Get-JsonProp $obj $m.SteamVR.Section
            if ($null -ne $app) {
                if ($m.SteamVR.Existed) { Set-JsonProp $app $m.SteamVR.Name $m.SteamVR.Value }
                else { Remove-JsonProp $app $m.SteamVR.Name }
                if (-not $m.SteamVR.SectionExisted -and @($app.PSObject.Properties).Count -eq 0) {
                    Remove-JsonProp $obj $m.SteamVR.Section
                }
                Save-JsonObject $m.SteamVR.Path $obj
                Write-Ok 'SteamVR resolution for VRChat restored.'
            }
        }
    }

    foreach ($r in @($m.Registry)) {
        if ($r.Existed) {
            New-ItemProperty -Path $r.Key -Name $r.Name -Value $r.Value -PropertyType $r.Kind -Force | Out-Null
        } else {
            Remove-ItemProperty -Path $r.Key -Name $r.Name -ErrorAction SilentlyContinue
        }
        Write-Ok "Windows setting restored: $($r.Name)"
    }

    if ($partial) { return }
    Rename-Item -LiteralPath $latest.FullName -NewName ($latest.Name + '.restored')
    Write-Host ''
    Write-Host 'Done. Everything this tool changed is back to how it was.' -ForegroundColor Green
}

if ($Restore) { Invoke-Restore; return }

$dataDir = Get-VRChatDataDir
$configPath = Join-Path $dataDir 'config.json'
$steamRoot = Get-SteamRoot
$vrSettingsPath = $null
if ($steamRoot) { $vrSettingsPath = Join-Path $steamRoot 'config\steamvr.vrsettings' }
$vrSettings = $null
if ($vrSettingsPath -and (Test-Path -LiteralPath $vrSettingsPath)) { $vrSettings = Read-JsonObject $vrSettingsPath }

$existingConfig = Read-JsonObject $configPath
$cacheDir = $dataDir
if ($CacheDirectory) {
    if (-not (Test-Path -LiteralPath $CacheDirectory -PathType Container)) { throw "Cache folder '$CacheDirectory' does not exist. Create it first." }
    $cacheDir = $CacheDirectory
} elseif (Test-JsonProp $existingConfig 'cache_directory') {
    $cacheDir = Get-JsonProp $existingConfig 'cache_directory'
}

Write-Title 'Detecting your PC'
$hw = Get-Hardware
$headset = Get-HeadsetInfo $vrSettings
Write-Item 'GPU' ("{0} ({1} GB)" -f $hw.GpuName, $hw.GpuVramGB)
Write-Item 'CPU' ("{0}, {1} threads" -f $hw.CpuName, $hw.CpuThreads)
Write-Item 'RAM' ("{0} GB" -f $hw.RamGB)
Write-Item 'Monitor' ("{0}x{1} @ {2} Hz" -f $hw.ScreenWidth, $hw.ScreenHeight, $hw.ScreenHz)
if ($headset.Model) {
    $via = if ($headset.Streamer) { " via $($headset.Streamer)" } else { '' }
    $hzText = if ($headset.Hz) { " @ $($headset.Hz) Hz" } else { '' }
    Write-Item 'VR headset' "$($headset.Model)$via$hzText"
} else {
    Write-Item 'VR headset' 'none found in SteamVR'
}

$globalSs = 100.0
$autoSs = 0.0
$sv = Get-JsonProp $vrSettings 'steamvr'
$gs = Get-JsonProp $vrSettings 'GpuSpeed'
if (Test-JsonProp $gs 'gpuSpeedRenderTargetScale') { $autoSs = [double](Get-JsonProp $gs 'gpuSpeedRenderTargetScale') * 100 }
if ((Get-JsonProp $sv 'supersampleManualOverride') -eq $true -and (Test-JsonProp $sv 'supersampleScale')) {
    $globalSs = [double](Get-JsonProp $sv 'supersampleScale') * 100
} elseif ($autoSs -gt 0) {
    $globalSs = $autoSs
}
$existingCache = 0
if (Test-JsonProp $existingConfig 'cache_size') { [void][int]::TryParse([string](Get-JsonProp $existingConfig 'cache_size'), [ref]$existingCache) }

$plan = Get-Plan $hw $headset $cacheDir $globalSs $autoSs $existingCache
$tierName = @('', 'Entry', 'Mid-range', 'High', 'Enthusiast')[$plan.Tier]
Write-Item 'Settings level' "$tierName ($Mode)"

Write-Title 'What this tool will change (all reversible with -Restore)'
Write-Host '  VRChat config.json:'
foreach ($k in $plan.Config.Keys) {
    $old = if (Test-JsonProp $existingConfig $k) { Get-JsonProp $existingConfig $k } else { '(default)' }
    Write-Host ("    {0,-22} {1} -> {2}" -f $k, $old, $plan.Config[$k])
}
Write-Host ("    (cache sized from {0} GB free on the cache drive)" -f $plan.FreeDiskGB)

$doSteamVR = $false
if ($SkipSteamVR) {
    Write-Host '  SteamVR: skipped (-SkipSteamVR).'
} elseif (-not $vrSettings) {
    Write-Host '  SteamVR: not installed or never run, nothing to change.'
} else {
    $app = Get-JsonProp $vrSettings "steam.app.$VRChatAppId"
    $oldPerApp = if (Test-JsonProp $app 'resolutionScale') { "$(Get-JsonProp $app 'resolutionScale')%" } else { '100% (default)' }
    Write-Host '  SteamVR (VRChat only):'
    Write-Host ("    Per-app resolution     {0} -> {1}%   (about {2}% total with your global {3}%)" -f
        $oldPerApp, $plan.VrPerApp, $plan.VrTarget, [math]::Round($plan.GlobalSsPct))
    $doSteamVR = $true
}

$vrchatExe = Find-VRChatExe $steamRoot
$doWindows = $OnWindows -and -not $SkipWindows
if ($doWindows) {
    Write-Host '  Windows (your user only):'
    if ($vrchatExe) { Write-Host '    Run VRChat on the high-performance GPU' }
    Write-Host '    Game Mode on'
    Write-Host '    Background "record what happened" capture off'
} elseif (-not $OnWindows) {
    Write-Host '  Windows settings: skipped (not running on Windows).'
} else {
    Write-Host '  Windows settings: skipped (-SkipWindows).'
}

$report = New-Object System.Collections.Generic.List[string]
$report.Add('In VRChat > Settings > Graphics:')
$report.Add("  Anti-Aliasing        $($plan.MsaaDesktop) on desktop, $($plan.MsaaVR) in VR")
$report.Add("  Mirror Resolution    $($plan.Mirror)")
$report.Add("  Shadows              $($plan.Shadows)")
$report.Add('  Level of Detail      High')
$report.Add('  Particle Limiter     On')
$report.Add('In VRChat > Settings > Avatars:')
$report.Add('  Block Poorly Optimized Avatars   Very Poor')
$report.Add("  Maximum Shown Avatars            $($plan.MaxShown)")
$report.Add('  Maximum Uncompressed Size        300 MB')
$report.Add('In the camera menu: set resolution to "Config File" to use the new photo resolution.')
$report.Add('')
if ($plan.IsNvidia) {
    $report.Add('NVIDIA App > Graphics > Program Settings > VRChat:')
    $report.Add('  Anisotropic filtering 16x | Texture filtering - Quality: High quality')
    $report.Add('  Power management mode: Prefer maximum performance | FXAA: Off | Antialiasing - Mode: Application-controlled')
    if ($plan.Dsr -and $plan.IsRtx) {
        $report.Add("Sharper desktop image (DLDSR): NVIDIA Control Panel > Manage 3D Settings > DSR - Factors > tick $($plan.Dsr.Factor)x DL,")
        $report.Add("  then pick $($plan.Dsr.Width)x$($plan.Dsr.Height) as Screen Resolution in VRChat.")
    }
} elseif ($plan.IsAmd) {
    $report.Add('AMD Software > Gaming > VRChat:')
    $report.Add('  Anisotropic Filtering 16x | Texture Filtering Quality: High | MLAA: Off')
    $report.Add('  Radeon Chill, Boost, Enhanced Sync: Off')
    if ($plan.Dsr) {
        $report.Add("Sharper desktop image: turn on Virtual Super Resolution, then pick about $($plan.Dsr.Width)x$($plan.Dsr.Height) in VRChat.")
    }
}
if ($headset.Model) {
    $report.Add('')
    if ($plan.Tier -le 2 -and $plan.VrHz -gt 90) {
        $report.Add("VR: your headset runs at $($plan.VrHz) Hz. If busy instances still stutter, 90 Hz is")
        $report.Add('  much easier to hold on this GPU, and lets you keep a sharper image.')
    }
    if ($headset.Streamer -eq 'Virtual Desktop') { $report.Add('Virtual Desktop: use AV1 or H.264+ and the highest bitrate your Wi-Fi holds.') }
    if ($headset.Streamer -eq 'Steam Link') { $report.Add('Steam Link: raise the bitrate in Steam Link settings in the headset if you see blocky dark areas.') }
}
if ($plan.Launch) {
    $report.Add('')
    $report.Add("Steam > VRChat > Properties > Launch Options:  $($plan.Launch)")
    if ($plan.AffinityNote) { $report.Add("  (--affinity $($plan.AffinityNote); remove it if things get worse)") }
}

Write-Title 'Do these yourself (the tool can''t safely change them)'
foreach ($line in $report) { Write-Host "  $line" }

if ($ReportOnly) {
    Write-Host ''
    Write-Host 'Report only: nothing was changed.' -ForegroundColor Yellow
    return
}

if (-not $Yes -and -not $WhatIfPreference) {
    Write-Host ''
    $answer = Read-Host 'Apply the changes listed above? [Y/n]'
    if ($answer -and $answer -notmatch '^(y|yes)$') { Write-Host 'Cancelled. Nothing was changed.'; return }
}

if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) {
    throw "VRChat folder '$dataDir' not found. Start VRChat once, close it, then run this again."
}
if ($OnWindows -and (Get-Process -Name 'VRChat' -ErrorAction SilentlyContinue)) {
    Write-Host '  VRChat is running: the changes take effect next time you start it.' -ForegroundColor Yellow
}

Write-Title 'Applying'
$manifest = New-Manifest
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupDir = Join-Path (Get-BackupRoot) $stamp

if ($PSCmdlet.ShouldProcess($configPath, 'Update VRChat config.json')) {
    Set-VRChatConfig $manifest $configPath $plan.Config
    Save-Manifest $manifest $backupDir
    Write-Ok 'VRChat config.json updated.'
}

if ($doSteamVR) {
    if ((Test-SteamVRRunning)) {
        Write-Skip 'SteamVR is running, so its setting was not changed (it would be overwritten). Close SteamVR and run this again.'
    } elseif ($PSCmdlet.ShouldProcess($vrSettingsPath, "Set VRChat per-app resolution to $($plan.VrPerApp)%")) {
        Set-SteamVRResolution $manifest $vrSettingsPath $plan.VrPerApp
        Save-Manifest $manifest $backupDir
        Write-Ok "SteamVR per-app resolution for VRChat set to $($plan.VrPerApp)%."
    }
}

if ($doWindows) {
    if ($vrchatExe -and $PSCmdlet.ShouldProcess($vrchatExe, 'Use high-performance GPU')) {
        Set-RegistryValueTracked $manifest 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $vrchatExe 'GpuPreference=2;' 'String'
        Save-Manifest $manifest $backupDir
        Write-Ok 'VRChat set to use the high-performance GPU.'
    }
    if ($PSCmdlet.ShouldProcess('Game Mode', 'Turn on')) {
        Set-RegistryValueTracked $manifest 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 'DWord'
        Save-Manifest $manifest $backupDir
        Write-Ok 'Game Mode on.'
    }
    if ($PSCmdlet.ShouldProcess('Background recording', 'Turn off')) {
        Set-RegistryValueTracked $manifest 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'HistoricalCaptureEnabled' 0 'DWord'
        Save-Manifest $manifest $backupDir
        Write-Ok 'Background recording off.'
    }
}

if (-not $WhatIfPreference) {
    Save-Manifest $manifest $backupDir
    $report | Set-Content -LiteralPath (Join-Path $backupDir 'recommendations.txt') -Encoding UTF8
    if ($plan.Launch -and $OnWindows) {
        try { Set-Clipboard -Value $plan.Launch; Write-Ok 'Recommended launch options copied to the clipboard.' } catch { Write-Skip 'Could not use the clipboard.' }
    }
    Write-Host ''
    Write-Host 'Done. Start VRChat to use the new settings.' -ForegroundColor Green
    Write-Host "Backup saved in $backupDir"
    Write-Host 'To undo everything: double-click Restore-VRChat.cmd (or run this script with -Restore).'
}
