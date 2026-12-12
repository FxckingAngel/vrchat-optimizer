[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Optimize')]
param(
    [Parameter(ParameterSetName = 'Optimize')]
    [ValidateSet('Auto', 'Quality', 'Balanced', 'Performance', 'Memory')]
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

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$NoOpen,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$NoAutoTune,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$KeepSteamOverlay,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$SkipVRChatSettings,

    [Parameter(ParameterSetName = 'Optimize')]
    [switch]$SkipNvidia,

    [Parameter(ParameterSetName = 'Restore', Mandatory = $true)]
    [switch]$Restore,

    [Parameter(ParameterSetName = 'Launch', Mandatory = $true)]
    [switch]$Launch,

    [Parameter(ParameterSetName = 'Launch')]
    [switch]$NoStart,

    [string]$ConfigDir,
    [string]$SteamPath,
    [string]$BackupRoot,
    [string]$HardwareOverride,
    [string]$VRChatRegKey = 'HKCU:\Software\VRChat\VRChat'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
trap {
    Write-Host ''
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'If something was already changed, run this script with -Restore to undo it.' -ForegroundColor Red
    exit 1
}

$ToolVersion = '3.5.0'
$VRChatAppId = '438100'
$OnWindows = ($env:OS -eq 'Windows_NT')
$PowerPlans = @{
    Balanced   = '381b4222-f694-41f0-9685-ff5bb260df2e'
    High       = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    PowerSaver = 'a1841308-3541-4fab-bc81-f71556f20b4a'
}

function Write-Title([string]$Text) { Write-Host ''; Write-Host "== $Text ==" -ForegroundColor Cyan }
function Write-Item([string]$Label, [string]$Value) { Write-Host ("  {0,-20} {1}" -f $Label, $Value) }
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

function Get-GpuList {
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
        $driverDays = -1
        if ($vc.DriverDate) { $driverDays = [int]((Get-Date) - $vc.DriverDate).TotalDays }
        $gpus += [pscustomobject]@{
            Name = $vc.Name; VramGB = $vram; DriverDays = $driverDays
            Width = $vc.CurrentHorizontalResolution; Height = $vc.CurrentVerticalResolution
            Refresh = $vc.CurrentRefreshRate; MaxRefresh = $vc.MaxRefreshRate
        }
    }
    return $gpus
}

function Get-ActivePowerPlan {
    $out = (& powercfg /getactivescheme 2>$null) -join ' '
    if ($out -match '([0-9a-fA-F\-]{36})\s*\((.+)\)') {
        return [pscustomobject]@{ Guid = $Matches[1].ToLowerInvariant(); Name = $Matches[2].Trim() }
    }
    return $null
}

function Get-DriveMediaType([string]$Path) {
    try {
        $letter = ([System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($Path))).Substring(0, 1)
        $diskNumber = (Get-Partition -DriveLetter $letter -ErrorAction Stop).DiskNumber
        $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$diskNumber } | Select-Object -First 1
        if ($pd) { return [string]$pd.MediaType }
    } catch { Write-Verbose "Drive type unknown: $($_.Exception.Message)" }
    return 'Unknown'
}

function Get-BackgroundApps {
    if (-not $OnWindows) { return @() }
    $known = [ordered]@{
        'wallpaper32' = 'Wallpaper Engine'; 'wallpaper64' = 'Wallpaper Engine'
        'iCUE' = 'Corsair iCUE'; 'ArmouryCrate' = 'Armoury Crate'; 'LightingService' = 'ASUS Aura'
        'NZXT CAM' = 'NZXT CAM'; 'SignalRgb' = 'SignalRGB'; 'RazerAppEngine' = 'Razer Synapse'
        'SteelSeriesGG' = 'SteelSeries GG'; 'Overwolf' = 'Overwolf'; 'medal' = 'Medal'
        'MedalEncoder' = 'Medal'; 'obs64' = 'OBS Studio'; 'Lively' = 'Lively Wallpaper'
    }
    $running = @()
    foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
        if ($known.Contains($p.ProcessName) -and ($running -notcontains $known[$p.ProcessName])) { $running += $known[$p.ProcessName] }
    }
    return $running
}

function Get-Hardware([string]$CacheDir) {
    if ($HardwareOverride) { return (Get-Content -LiteralPath $HardwareOverride -Raw | ConvertFrom-Json) }

    $gpus = @(Get-GpuList)
    $gpu = $gpus | Sort-Object @{ Expression = { if ($_.Name -match 'NVIDIA|Radeon RX|Radeon Pro|Arc') { 0 } else { 1 } } },
                               @{ Expression = { $_.VramGB }; Descending = $true } | Select-Object -First 1
    $display = $gpus | Where-Object { $_.Width } | Select-Object -First 1
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction SilentlyContinue)
    $battery = Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    $hags = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue
    $plan = Get-ActivePowerPlan
    $ramSpeed = 0; $ramType = 0
    if ($sticks.Count -gt 0) {
        $s0 = $sticks[0]
        if ($s0.PSObject.Properties.Name -contains 'ConfiguredClockSpeed' -and $s0.ConfiguredClockSpeed) { $ramSpeed = [int]$s0.ConfiguredClockSpeed }
        elseif ($s0.Speed) { $ramSpeed = [int]$s0.Speed }
        if ($s0.PSObject.Properties.Name -contains 'SMBIOSMemoryType') { $ramType = [int]$s0.SMBIOSMemoryType }
    }

    return [pscustomobject]@{
        GpuName        = if ($gpu) { $gpu.Name } else { 'Unknown' }
        GpuVramGB      = if ($gpu) { $gpu.VramGB } else { 0 }
        GpuDriverDays  = if ($gpu) { $gpu.DriverDays } else { -1 }
        CpuName        = if ($cpu) { $cpu.Name.Trim() } else { 'Unknown' }
        CpuThreads     = if ($cpu) { $cpu.NumberOfLogicalProcessors } else { 0 }
        CpuCores       = if ($cpu) { $cpu.NumberOfCores } else { 0 }
        RamGB          = if ($cs) { [math]::Round([double]$cs.TotalPhysicalMemory / 1GB) } else { 0 }
        RamSticks      = $sticks.Count
        RamSpeed       = $ramSpeed
        RamType        = switch ($ramType) { 26 { 'DDR4' } 34 { 'DDR5' } 24 { 'DDR3' } default { '' } }
        ScreenWidth    = if ($display) { $display.Width } else { 1920 }
        ScreenHeight   = if ($display) { $display.Height } else { 1080 }
        ScreenHz       = if ($display) { $display.Refresh } else { 60 }
        ScreenMaxHz    = if ($display -and $display.MaxRefresh) { $display.MaxRefresh } else { 0 }
        IsLaptop       = [bool]$battery
        OnBattery      = [bool]($battery -and $battery.BatteryStatus -eq 1)
        PowerPlanGuid  = if ($plan) { $plan.Guid } else { '' }
        PowerPlanName  = if ($plan) { $plan.Name } else { '' }
        HagsMode       = if ($hags -and ($hags.PSObject.Properties.Name -contains 'HwSchMode')) { [int]$hags.HwSchMode } else { 0 }
        CacheDiskType  = Get-DriveMediaType $CacheDir
        BackgroundApps = @(Get-BackgroundApps)
    }
}

$RamTips = @{
    'chrome' = 'Close it, or turn on Memory Saver (Settings > Performance).'
    'msedge' = 'Close it, or turn on Sleeping tabs / Efficiency mode (Settings > System and performance).'
    'firefox' = 'Close it or close tabs you don''t need.'
    'opera' = 'Close it or close tabs you don''t need.'; 'brave' = 'Close it, or turn on Memory Saver.'
    'Discord' = 'Fine to keep if you use it for voice. Run only one Discord client.'
    'DiscordPTB' = 'Fine to keep if you use it for voice. Run only one Discord client (PTB, Canary or stable).'
    'DiscordCanary' = 'Fine to keep if you use it for voice. Run only one Discord client.'
    'ChatGPT' = 'Close desktop AI apps while you play.'
    'steamwebhelper' = 'Steam''s built-in browser. Close the Steam window (Steam keeps running in the tray).'
    'Spotify' = 'Small cost; fine to keep for music.'
    'NVIDIA Broadcast' = 'Close it if you aren''t using its mic or camera effects (it also uses GPU time).'
    'wallpaper64' = 'Exit Wallpaper Engine before VR, or set it to Stop when another app is in focus.'
    'wallpaper32' = 'Exit Wallpaper Engine before VR, or set it to Stop when another app is in focus.'
    'msedgewebview2' = 'Web view used by other apps (often Widgets, launchers or chat apps). Closing those apps frees it.'
    'python' = 'A Python script you are running. Stop it if you don''t need it now.'
    'Teams' = 'Close it while you play.'; 'ms-teams' = 'Close it while you play.'; 'slack' = 'Close it while you play.'
    'EpicGamesLauncher' = 'Close it while you play.'; 'Battle.net' = 'Close it while you play.'
}
$KeepProcesses = @('VRChat', 'vrserver', 'vrcompositor', 'vrmonitor', 'vrwebhelper', 'vrdashboard', 'vrstartup', 'steam', 'steamwebhelper',
    'VirtualDesktop.Streamer', 'OVRServer_x64', 'OculusClient', 'svchost', 'System', 'Registry', 'Memory Compression', 'dwm', 'explorer',
    'MsMpEng', 'csrss', 'lsass', 'services', 'wininit', 'winlogon', 'smss', 'fontdrvhost', 'audiodg', 'ctfmon', 'SearchHost',
    'StartMenuExperienceHost', 'ShellExperienceHost', 'RuntimeBroker', 'sihost', 'taskhostw', 'TextInputHost', 'powershell', 'pwsh',
    'conhost', 'WindowsTerminal', 'OpenConsole', 'Idle', 'NVDisplay.Container', 'nvcontainer', 'spoolsv', 'WmiPrvSE', 'dllhost')

function Get-AppMemory {
    $rows = @()
    foreach ($g in (Get-Process -ErrorAction SilentlyContinue | Group-Object ProcessName)) {
        $priv = (Get-Total $g.Group 'PrivateMemorySize64')
        $rows += [pscustomobject]@{ Name = $g.Name; Count = $g.Count; PrivateMB = [int]($priv / 1MB) }
    }
    return ($rows | Sort-Object PrivateMB -Descending)
}

function Get-Total($Items, [string]$Prop, [switch]$Max) {
    $r = 0.0
    foreach ($i in @($Items)) { if ($null -eq $i) { continue }; $v = [double]$i.$Prop; if ($Max) { if ($v -gt $r) { $r = $v } } else { $r += $v } }
    return $r
}

function Get-MemorySnapshot {
    if ($HardwareOverride -or -not $OnWindows) { return $null }
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $snap = [ordered]@{
        TotalGB = 0.0; AvailableGB = 0.0; CommittedGB = 0.0; CommitLimitGB = 0.0; PagesInPerSec = 0
        PageFileGB = 0; PageFileAuto = $false; PageFileOn = ''; VramUsedGB = 0.0; VramSharedGB = 0.0
        VRChatPrivateGB = 0.0; VRChatWorkingGB = 0.0; VRChatUptimeH = 0.0; SteamVRMB = 0; Apps = @(); FreeableMB = 0
    }
    if ($os) {
        $snap.TotalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
        $snap.AvailableGB = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
    }
    try {
        $c = Get-Counter -Counter '\Memory\Committed Bytes', '\Memory\Commit Limit', '\Memory\Available MBytes', '\Memory\Pages Input/sec' -SampleInterval 1 -MaxSamples 2 -ErrorAction Stop
        foreach ($g in ($c.CounterSamples | Group-Object Path)) {
            $avg = ($g.Group | Measure-Object CookedValue -Average).Average
            if ($g.Name -like '*committed bytes') { $snap.CommittedGB = [math]::Round($avg / 1GB, 1) }
            elseif ($g.Name -like '*commit limit') { $snap.CommitLimitGB = [math]::Round($avg / 1GB, 1) }
            elseif ($g.Name -like '*available mbytes') { $snap.AvailableGB = [math]::Round($avg / 1024, 1) }
            elseif ($g.Name -like '*pages input/sec') { $snap.PagesInPerSec = [int]$avg }
        }
    } catch { Write-Verbose "Memory counters unavailable: $($_.Exception.Message)" }
    try {
        $g = Get-Counter -Counter '\GPU Adapter Memory(*)\Dedicated Usage', '\GPU Adapter Memory(*)\Shared Usage' -ErrorAction Stop
        $ded = (Get-Total ($g.CounterSamples | Where-Object { $_.Path -like '*dedicated usage' }) 'CookedValue' -Max)
        $sha = (Get-Total ($g.CounterSamples | Where-Object { $_.Path -like '*shared usage' }) 'CookedValue' -Max)
        $snap.VramUsedGB = [math]::Round($ded / 1GB, 1); $snap.VramSharedGB = [math]::Round($sha / 1GB, 1)
    } catch { Write-Verbose "GPU memory counters unavailable: $($_.Exception.Message)" }
    $pf = @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction SilentlyContinue)
    if ($pf.Count -gt 0) {
        $snap.PageFileGB = [int]((Get-Total $pf 'AllocatedBaseSize') / 1024)
        $snap.PageFileOn = ($pf | ForEach-Object { $_.Name.Substring(0, 2) }) -join ', '
    }
    if ($cs) { $snap.PageFileAuto = [bool]$cs.AutomaticManagedPagefile }

    $apps = @(Get-AppMemory)
    $vrc = $apps | Where-Object { $_.Name -eq 'VRChat' } | Select-Object -First 1
    $vp = Get-Process -Name 'VRChat' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($vp) {
        $snap.VRChatPrivateGB = [math]::Round($vp.PrivateMemorySize64 / 1GB, 1); $snap.VRChatWorkingGB = [math]::Round($vp.WorkingSet64 / 1GB, 1)
        try { $snap.VRChatUptimeH = [math]::Round(((Get-Date) - $vp.StartTime).TotalHours, 1) } catch { Write-Verbose 'No start time.' }
    }
    $null = $vrc
    $snap.SteamVRMB = [int](Get-Total ($apps | Where-Object { $_.Name -in @('vrserver', 'vrcompositor', 'vrmonitor', 'vrwebhelper', 'vrdashboard', 'steamtours') }) 'PrivateMB')
    $hungry = @()
    foreach ($a in $apps) {
        if ($a.PrivateMB -lt 300) { break }
        if ($KeepProcesses -contains $a.Name) { continue }
        $tip = if ($RamTips.ContainsKey($a.Name)) { $RamTips[$a.Name] } else { 'Close it if you don''t need it while playing.' }
        $hungry += [pscustomobject]@{ Name = $a.Name; Count = $a.Count; PrivateMB = $a.PrivateMB; Tip = $tip }
    }
    $snap.Apps = $hungry
    $snap.FreeableMB = [int](Get-Total ($hungry | Where-Object { $_.Name -notmatch '^Discord' }) 'PrivateMB')
    return [pscustomobject]$snap
}

function Get-HeadsetInfo($SteamVRSettings) {
    $info = [pscustomobject]@{ Model = $null; Driver = $null; Hz = $null; Streamer = $null; CurrentPerApp = 100 }
    $vrcApp = Get-JsonProp $SteamVRSettings "steam.app.$VRChatAppId"
    if (Test-JsonProp $vrcApp 'resolutionScale') { $info.CurrentPerApp = [int](Get-JsonProp $vrcApp 'resolutionScale') }
    $last = Get-JsonProp $SteamVRSettings 'LastKnown'
    if ($last) {
        $info.Model = Get-JsonProp $last 'HMDModel'
        $info.Driver = Get-JsonProp $last 'ActualHMDDriver'
    }
    $sv = Get-JsonProp $SteamVRSettings 'steamvr'
    if ($sv) { $info.Hz = Get-JsonProp $sv 'preferredRefreshRate' }
    switch ($info.Driver) {
        'vrlink' { $info.Streamer = 'Steam Link' }
        'oculus' { $info.Streamer = 'Meta Quest Link' }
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

function Get-VRChatLogStats([string]$DataDir) {
    $log = Get-ChildItem -LiteralPath $DataDir -Filter 'output_log_*.txt' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $log) { return $null }
    $lines = @(Get-Content -LiteralPath $log.FullName -Tail 300000 -ErrorAction SilentlyContinue)
    $r = [ordered]@{
        File = $log.Name; Antialiasing = ''; GraphicsQuality = ''; Samples = 0
        FpsMean = 0.0; FpsMin = 0.0; CpuMs = 0.0; GpuMs = 0.0; Players = 0.0; Visible = 0.0
        Fallback = 0.0; Impostors = 0.0; MaxFreezeMs = 0.0; WorldLoadSec = 0.0; ErrorLines = 0; TopError = ''
    }
    $blocks = @()
    $errors = @{}
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '\[SettingsManager\] Antialiasing set to: (\S+)') { $r.Antialiasing = $Matches[1] }
        elseif ($l -match '\[SettingsManager\] Graphics Quality set to: (\S+)') { $r.GraphicsQuality = $Matches[1] }
        elseif ($l -match 'World loading took ([\d,\.]+)ms') { $r.WorldLoadSec = [math]::Max($r.WorldLoadSec, [double]($Matches[1] -replace ',', '') / 1000) }
        elseif ($l -match '^\S+ \S+ Error\s+-\s+(.{0,60})') {
            $r.ErrorLines++
            $k = $Matches[1] -replace '\d+', '#'
            if ($errors.ContainsKey($k)) { $errors[$k]++ } else { $errors[$k] = 1 }
        }
        elseif ($l -like '*[Performance Stats]*' -and ($i + 1) -lt $lines.Count -and $lines[$i + 1].StartsWith('{')) {
            try { $jb = $lines[$i + 1] | ConvertFrom-Json; if ($jb.PSObject.Properties['stats']) { $blocks += $jb } } catch { Write-Verbose 'Skipped a stats block it could not read.' }
        }
    }
    if ($errors.Count -gt 0) {
        $top = $errors.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1
        $r.TopError = "$($top.Value)x $($top.Key)"
    }
    if ($blocks.Count -gt 0) {
        $get = { param($b, $name) $x = @($b.stats | Where-Object { $_.name -eq $name }); if ($x.Count) { $x[0] } else { $null } }
        $busy = @($blocks | Where-Object { $pc = & $get $_ 'player_count'; $pc -and $pc.mean -ge 5 })
        if ($busy.Count -eq 0) { $busy = @($blocks[-1]) }
        $acc = @{}
        foreach ($b in $busy) {
            foreach ($n in 'fps', 'cpu_frame_time', 'gpu_frame_time', 'player_count', 'visible_player_count', 'avatar_kind_Performance', 'avatar_kind_Impostor', 'input_latency') {
                $st = & $get $b $n
                if ($st) {
                    if (-not $acc.ContainsKey($n)) { $acc[$n] = @() }
                    $acc[$n] += $st
                }
            }
        }
        $avg = { param($n, $f) if ($acc.ContainsKey($n)) { ($acc[$n] | Measure-Object -Property $f -Average).Average } else { 0 } }
        $r.Samples = $busy.Count
        $r.FpsMean = [math]::Round((& $avg 'fps' 'mean'), 0)
        $r.FpsMin = [math]::Round((& $avg 'fps' 'min'), 1)
        $r.CpuMs = [math]::Round((& $avg 'cpu_frame_time' 'mean') * 1000, 1)
        $r.GpuMs = [math]::Round((& $avg 'gpu_frame_time' 'mean') * 1000, 1)
        $r.Players = [math]::Round((& $avg 'player_count' 'mean'), 0)
        $r.Visible = [math]::Round((& $avg 'visible_player_count' 'mean'), 0)
        $r.Fallback = [math]::Round((& $avg 'avatar_kind_Performance' 'mean'), 0)
        $r.Impostors = [math]::Round((& $avg 'avatar_kind_Impostor' 'mean'), 0)
        if ($acc.ContainsKey('input_latency')) { $r.MaxFreezeMs = [math]::Round(($acc['input_latency'] | Measure-Object -Property max -Maximum).Maximum, 0) }
    }
    return [pscustomobject]$r
}

function Get-IntelPCoreMask($Hw) {

    if ($Hw.CpuName -notmatch 'Intel.*i[3579]-1[234]\d{3}') { return $null }
    $cores = 0
    if ($Hw.PSObject.Properties['CpuCores']) { $cores = [int]$Hw.CpuCores }
    $threads = [int]$Hw.CpuThreads
    if ($cores -le 0 -or $threads -le $cores -or $threads -eq 2 * $cores) { return $null }
    $pThreads = 2 * ($threads - $cores)
    return ('{0:X}' -f ([int64][math]::Pow(2, $pThreads) - 1))
}

function Get-SteamLocalConfigPath([string]$SteamRoot) {
    if (-not $SteamRoot) { return $null }
    $ud = Join-Path $SteamRoot 'userdata'
    if (-not (Test-Path -LiteralPath $ud)) { return $null }
    $active = $null
    if ($OnWindows -and -not $SteamPath) {
        $ap = Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam\ActiveProcess' -ErrorAction SilentlyContinue
        if ($ap -and ($ap.PSObject.Properties.Name -contains 'ActiveUser') -and $ap.ActiveUser) { $active = [string]$ap.ActiveUser }
    }
    if ($active) {
        $f = Join-Path $ud "$active\config\localconfig.vdf"
        if (Test-Path -LiteralPath $f) { return $f }
    }
    $f = Get-ChildItem -Path (Join-Path $ud '*\config\localconfig.vdf') -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($f) { return $f.FullName }
    return $null
}

function Find-VdfAppBlock([string[]]$Lines, [string]$AppId) {

    $stack = New-Object System.Collections.Generic.List[string]
    $pending = $null
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $t = $Lines[$i].Trim()
        if ($t -eq '{') {
            $stack.Add([string]$pending); $pending = $null
            $path = ($stack -join '/').ToLowerInvariant()
            if ($path -like "*/software/valve/steam/apps/$AppId") {
                $depth = $stack.Count; $level = 0; $launch = -1
                for ($j = $i + 1; $j -lt $Lines.Count; $j++) {
                    $u = $Lines[$j].Trim()
                    if ($u -eq '{') { $level++ }
                    elseif ($u -eq '}') { if ($level -eq 0) { return @{ Open = $i; Close = $j; Depth = $depth; Launch = $launch } }; $level-- }
                    elseif ($level -eq 0 -and $u -match '^"LaunchOptions"\s') { $launch = $j }
                }
                return $null
            }
        } elseif ($t -eq '}') {
            if ($stack.Count -gt 0) { $stack.RemoveAt($stack.Count - 1) }
        } elseif ($t -match '^"([^"]*)"\s*$') {
            $pending = $Matches[1]
        }
    }
    return $null
}

function Get-VdfValue([string]$Line) {
    if ($Line -match '^\s*"LaunchOptions"\s+"((?:[^"\\]|\\.)*)"') { return ($Matches[1] -replace '\\"', '"' -replace '\\\\', '\') }
    return ''
}

function Merge-LaunchOptions([string]$Current, [string]$Wanted) {
    $result = $Current.Trim()
    foreach ($flag in ($Wanted -split '\s+' | Where-Object { $_ })) {
        $key = ($flag -split '=')[0]
        if ($result -notmatch ('(^|\s)' + [regex]::Escape($key) + '(=|\s|$)')) { $result = ($result + ' ' + $flag).Trim() }
    }
    return $result
}

function Test-SteamRunning {
    if ($SteamPath -or -not $OnWindows) { return $false }
    return [bool](Get-Process -Name 'steam' -ErrorAction SilentlyContinue)
}

function Read-TextFileLines([string]$Path) {

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $bom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $text = (New-Object System.Text.UTF8Encoding($false)).GetString($bytes, $(if ($bom) { 3 } else { 0 }), $bytes.Length - $(if ($bom) { 3 } else { 0 }))
    $newline = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $final = $text.EndsWith("`n")
    if ($final) { $text = $text.Substring(0, $text.Length - $newline.Length) }
    $lines = New-Object 'System.Collections.Generic.List[string]'
    if ($text.Length -gt 0 -or -not $final) { foreach ($l in ($text -split [regex]::Escape($newline))) { $lines.Add($l) } }
    return [pscustomobject]@{ Lines = $lines; NewLine = $newline; FinalNewLine = $final; Bom = $bom }
}

function Write-TextFileLines([string]$Path, $File) {
    $text = [string]::Join($File.NewLine, $File.Lines.ToArray())
    if ($File.FinalNewLine) { $text += $File.NewLine }
    [System.IO.File]::WriteAllText($Path, $text, (New-Object System.Text.UTF8Encoding([bool]$File.Bom)))
}

function Get-UnityPrefName([string]$Name) {
    [uint64]$h = 5381
    foreach ($b in [System.Text.Encoding]::UTF8.GetBytes($Name)) { $h = ((($h * [uint64]33) -bxor [uint64]$b) -band [uint64]4294967295) }
    return "${Name}_h$h"
}

function Get-VRChatPref([string]$Name) {
    if (-not $OnWindows) { return $null }
    $rk = Open-RegKey $VRChatRegKey $false
    if (-not $rk) { return $null }
    try {
        $vn = Get-UnityPrefName $Name
        if ($rk.GetValueNames() -notcontains $vn) { return $null }
        return $rk.GetValue($vn)
    } finally { $rk.Close() }
}

function Get-VRChatPrefPlan($Plan, $Headset) {
    $items = @()
    $aaText = if ($Headset.Model) { [string]$Plan.MsaaVR } else { [string]$Plan.MsaaDesktop }
    if ($aaText -match 'x(\d)') {
        $items += [pscustomobject]@{ Name = 'VRC_ADVANCED_GRAPHICS_ANTIALIASING'; Label = 'Anti-aliasing (MSAA)'; Target = [int]$Matches[1]; Rule = 'raise'; Show = { param($v) if ($null -eq $v -or $v -le 1) { 'Off' } else { "x$v" } } }
    }
    $onOff = { param($v) if ($v -eq 1) { 'On' } elseif ($null -eq $v) { 'default' } else { 'Off' } }
    $items += [pscustomobject]@{ Name = 'VRC_IMPOSTOR_WHEN_AVAILABLE'; Label = 'Use Impostor as Fallback'; Target = 1; Rule = 'set'; Show = $onOff }
    $items += [pscustomobject]@{ Name = 'VRC_LIMIT_PARTICLE_SYSTEMS'; Label = 'Particle Limiter'; Target = 1; Rule = 'set'; Show = $onOff }
    if ($Plan.LowerAllowed) {
        $mir = @{ Full = 0; Half = 1; Quarter = 2 }; $sha = @{ Low = 0; Medium = 1; High = 2 }
        $mirName = { param($v) switch ([int]$v) { 0 { 'Full' } 1 { 'Half' } 2 { 'Quarter' } default { "$v" } } }
        $shaName = { param($v) switch ([int]$v) { 0 { 'Low' } 1 { 'Medium' } 2 { 'High' } default { "$v" } } }
        if ($mir.ContainsKey([string]$Plan.Mirror)) { $items += [pscustomobject]@{ Name = 'VRC_MIRROR_RESOLUTION'; Label = 'Mirror Resolution'; Target = $mir[[string]$Plan.Mirror]; Rule = 'raise'; Show = $mirName } }
        if ($sha.ContainsKey([string]$Plan.Shadows)) { $items += [pscustomobject]@{ Name = 'SHADOW_QUALITY'; Label = 'Shadows'; Target = $sha[[string]$Plan.Shadows]; Rule = 'lower'; Show = $shaName } }
    }
    if ($Plan.LowerAllowed -or $Plan.MemorySaver) {
        $rate = { param($v) switch ([int]$v) { 5 { 'nothing blocked' } 4 { 'Very Poor blocked' } 3 { 'Poor and below blocked' } default { "level $v" } } }
        $items += [pscustomobject]@{ Name = 'VRC_AVATAR_PERFORMANCE_RATING_MINIMUM_TO_DISPLAY'; Label = 'Block Poorly Optimized Avatars'; Target = 3; Rule = 'lower'; Show = $rate }
    }
    if ($Plan.MemorySaver) {
        $mb = { param($v) if ($null -eq $v) { 'default' } else { "$([math]::Round([double]$v / 1MB)) MB" } }
        foreach ($pair in @(@('VRC_AVATAR_MAXIMUM_UNCOMPRESSED_SIZE', 'Maximum Uncompressed Size', $Plan.MaxUncompressed), @('VRC_AVATAR_MAXIMUM_DOWNLOAD_SIZE', 'Maximum Download Size', $Plan.MaxDownload))) {
            if ([string]$pair[2] -match '(\d+)\s*MB') { $items += [pscustomobject]@{ Name = $pair[0]; Label = $pair[1]; Target = [int]$Matches[1] * 1MB; Rule = 'lower'; Show = $mb } }
        }
    }
    foreach ($i in $items) {
        $cur = Get-VRChatPref $i.Name
        $want = switch ($i.Rule) {
            'raise' { ($null -eq $cur) -or ([int64]$cur -lt $i.Target) }
            'lower' { ($null -eq $cur) -or ([int64]$cur -gt $i.Target) }
            default { ($null -eq $cur) -or ([int64]$cur -ne $i.Target) }
        }
        $i | Add-Member -NotePropertyName Current -NotePropertyValue $cur
        $i | Add-Member -NotePropertyName Change -NotePropertyValue ([bool]$want)
    }
    return $items
}

function Find-VdfBlock([string[]]$Lines, [string]$Path) {
    $stack = New-Object System.Collections.Generic.List[string]
    $pending = $null
    $want = $Path.ToLowerInvariant()
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $t = $Lines[$i].Trim()
        if ($t -eq '{') {
            $stack.Add([string]$pending); $pending = $null
            if ((($stack -join '/').ToLowerInvariant()) -eq $want) {
                $level = 0
                for ($j = $i + 1; $j -lt $Lines.Count; $j++) {
                    $u = $Lines[$j].Trim()
                    if ($u -eq '{') { $level++ }
                    elseif ($u -eq '}') { if ($level -eq 0) { return @{ Open = $i; Close = $j; Depth = $stack.Count } }; $level-- }
                }
                return $null
            }
        } elseif ($t -eq '}') {
            if ($stack.Count -gt 0) { $stack.RemoveAt($stack.Count - 1) }
        } elseif ($t -match '^"([^"]*)"\s*$') {
            $pending = $Matches[1]
        }
    }
    return $null
}

function Find-VdfKey([string[]]$Lines, $Block, [string]$Key) {
    $level = 0
    for ($j = $Block.Open + 1; $j -lt $Block.Close; $j++) {
        $u = $Lines[$j].Trim()
        if ($u -eq '{') { $level++ } elseif ($u -eq '}') { $level-- }
        elseif ($level -eq 0 -and $u -match ('^"' + [regex]::Escape($Key) + '"\s')) { return $j }
    }
    return -1
}

$OverlayPath = 'UserLocalConfigStore/apps/' + $VRChatAppId

function Get-SteamOverlayState([string]$Path) {
    $lines = (Read-TextFileLines $Path).Lines.ToArray()
    $b = Find-VdfBlock $lines $OverlayPath
    if (-not $b) { return $null }
    $k = Find-VdfKey $lines $b 'OverlayAppEnable'
    if ($k -lt 0) { return $null }
    return (Get-VdfValue $lines[$k])
}

function Set-SteamOverlayTracked($Manifest, [string]$Path) {
    $file = Read-TextFileLines $Path
    $lines = $file.Lines
    $arr = $lines.ToArray()
    $rec = [pscustomobject]@{ Path = $Path; Existed = $false; RawLine = $null; CreatedBlock = $false }
    $b = Find-VdfBlock $arr $OverlayPath
    if ($b) {
        $k = Find-VdfKey $arr $b 'OverlayAppEnable'
        $newLine = ("`t" * $b.Depth) + '"OverlayAppEnable"' + "`t`t" + '"0"'
        if ($k -ge 0) { $rec.Existed = $true; $rec.RawLine = $lines[$k]; $lines[$k] = $newLine } else { $lines.Insert($b.Open + 1, $newLine) }
    } else {
        $apps = Find-VdfBlock $arr 'UserLocalConfigStore/apps'
        if (-not $apps) { throw "Steam's per-game settings were not found in $Path." }
        $d = $apps.Depth
        $new = @((("`t" * $d) + '"' + $VRChatAppId + '"'), (("`t" * $d) + '{'), (("`t" * ($d + 1)) + '"OverlayAppEnable"' + "`t`t" + '"0"'), (("`t" * $d) + '}'))
        for ($n = $new.Count - 1; $n -ge 0; $n--) { $lines.Insert($apps.Close, [string]$new[$n]) }
        $rec.CreatedBlock = $true
    }
    $Manifest.SteamOverlay = $rec
    Save-Manifest $Manifest $script:backupDir
    $tmp = "$Path.tmp-vrcopt"
    Write-TextFileLines $tmp $file
    if (-not (Find-VdfBlock ((Read-TextFileLines $tmp).Lines.ToArray()) $OverlayPath)) { Remove-Item -LiteralPath $tmp; throw 'Steam file check failed; nothing was changed.' }
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Restore-SteamOverlay($Record) {
    $file = Read-TextFileLines $Record.Path
    $lines = $file.Lines
    $arr = $lines.ToArray()
    $b = Find-VdfBlock $arr $OverlayPath
    if (-not $b) { return }
    $k = Find-VdfKey $arr $b 'OverlayAppEnable'
    if ($Record.Existed) {
        if ($k -ge 0) { $lines[$k] = [string]$Record.RawLine } else { $lines.Insert($b.Open + 1, [string]$Record.RawLine) }
    } elseif ($Record.CreatedBlock -and $k -ge 0 -and ($b.Close - $b.Open) -eq 2) {
        $lines.RemoveRange($b.Open - 1, $b.Close - $b.Open + 2)
    } elseif ($k -ge 0) {
        $lines.RemoveAt($k)
    }
    Write-TextFileLines $Record.Path $file
}

function Set-SteamLaunchOptionsTracked($Manifest, [string]$Path, [string]$NewValue) {
    $file = Read-TextFileLines $Path
    $lines = $file.Lines
    $b = Find-VdfAppBlock $lines.ToArray() $VRChatAppId
    if (-not $b) { throw "VRChat's entry was not found in $Path. Launch VRChat from Steam once, then try again." }
    $old = $null; $existed = $false; $raw = $null
    if ($b.Launch -ge 0) { $existed = $true; $raw = $lines[$b.Launch]; $old = Get-VdfValue $raw }
    $Manifest.SteamLaunch = [pscustomobject]@{ Path = $Path; Existed = $existed; Value = $old; RawLine = $raw }
    Save-Manifest $Manifest $script:backupDir
    Copy-Item -LiteralPath $Path -Destination (Join-Path $script:backupDir 'localconfig.vdf.bak') -Force
    $escaped = $NewValue -replace '\\', '\\\\' -replace '"', '\"'
    $newLine = ("`t" * $b.Depth) + '"LaunchOptions"' + "`t`t" + '"' + $escaped + '"'
    if ($existed) { $lines[$b.Launch] = $newLine } else { $lines.Insert($b.Open + 1, $newLine) }
    $tmp = "$Path.tmp-vrcopt"
    Write-TextFileLines $tmp $file
    if (-not (Find-VdfAppBlock ((Read-TextFileLines $tmp).Lines.ToArray()) $VRChatAppId)) { Remove-Item -LiteralPath $tmp; throw 'Steam file check failed; nothing was changed.' }
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Restore-SteamLaunchOptions($Record) {
    $file = Read-TextFileLines $Record.Path
    $lines = $file.Lines
    $b = Find-VdfAppBlock $lines.ToArray() $VRChatAppId
    if (-not $b) { return }
    if ($Record.Existed) {
        if ($Record.RawLine) { $newLine = [string]$Record.RawLine } else {
            $escaped = ([string]$Record.Value) -replace '\\', '\\\\' -replace '"', '\"'
            $newLine = ("`t" * $b.Depth) + '"LaunchOptions"' + "`t`t" + '"' + $escaped + '"'
        }
        if ($b.Launch -ge 0) { $lines[$b.Launch] = $newLine } else { $lines.Insert($b.Open + 1, $newLine) }
    } elseif ($b.Launch -ge 0) {
        $lines.RemoveAt($b.Launch)
    }
    Write-TextFileLines $Record.Path $file
}

function Get-GpuTier([string]$Name, [int]$VramGB) {
    $n = $Name.ToUpperInvariant()
    $tier = 1
    if ($n -match 'RTX\s*(4080|4090|5080|5090|3090)|RTX\s*5070\s*TI|RTX\s*4070\s*TI\s*SUPER|RX\s*7900\s*XTX|RX\s*9070\s*XT') { $tier = 4 }
    elseif ($n -match 'RTX\s*(3070|3080|4070|5070)|RTX\s*2080\s*TI|RX\s*(6800|6900|6950|7800|7900|9070)|ARC\s*B770') { $tier = 3 }
    elseif ($n -match 'RTX\s*(2060|2070|2080|3060|4060|5060)|GTX\s*1080\s*TI|RX\s*(5700|6600|6650|6700|6750|7600|7700|9060)|ARC\s*(A750|A770|B570|B580)') { $tier = 2 }
    if ($n -match 'LAPTOP|MOBILE|MAX-Q') { $tier = [math]::Max(1, $tier - 1) }
    if ($VramGB -gt 0 -and $VramGB -le 4) { $tier = 1 }
    elseif ($VramGB -gt 0 -and $VramGB -le 6) { $tier = [math]::Min($tier, 2) }
    return $tier
}

function Get-CpuTier([string]$Name, [int]$RamSticks) {
    $n = $Name.ToUpperInvariant()
    $tier = 1
    if ($n -match 'X3D') { $tier = 4 }
    elseif ($n -match 'RYZEN\s*\d+\s*(7|9)\d{3}' -or $n -match 'I[579]-1[34]\d{3}' -or $n -match 'ULTRA\s*[579]\s*2\d\d' -or $n -match 'I[79]-12\d{3}') { $tier = 3 }
    elseif ($n -match 'RYZEN\s*\d+\s*(5|6|8)\d{3}' -or $n -match 'I[3579]-1[234]\d{3}' -or $n -match 'I[79]-1[01]\d{3}' -or $n -match 'ULTRA\s*[579]\s*1\d\d') { $tier = 2 }

    if ($RamSticks -eq 1) { $tier = [math]::Max(1, $tier - 1) }
    return $tier
}

function Test-Av1Gpu([string]$Name) { return ($Name -match 'RTX\s*[45]0\d\d|RX\s*[79]\d{3}|ARC') }

function Get-Plan($Hw, $Headset, [string]$CacheDir, [double]$GlobalSsPct, [double]$AutoSsPct, [int]$ExistingCache) {
    $gpuTier = Get-GpuTier $Hw.GpuName ([int]$Hw.GpuVramGB)
    $cpuTier = Get-CpuTier $Hw.CpuName ([int]$Hw.RamSticks)
    $tier = $gpuTier
    if ($Mode -eq 'Quality') { $tier = [math]::Min(4, $tier + 1) }
    if ($Mode -eq 'Performance') { $tier = [math]::Max(1, $tier - 1); $cpuTier = [math]::Max(1, $cpuTier - 1) }
    $lowerAllowed = ($Mode -eq 'Performance')
    $memorySaver = ($Mode -eq 'Memory')
    $isNvidia = $Hw.GpuName -match 'NVIDIA'
    $isRtx = $Hw.GpuName -match 'RTX'
    $isAmd = $Hw.GpuName -match 'AMD|Radeon'
    $screenPixels = [double]$Hw.ScreenWidth * $Hw.ScreenHeight

    $free = Get-FreeDiskGB $CacheDir
    $cache = 30
    if ($free -ge 400) { $cache = 200 } elseif ($free -ge 200) { $cache = 100 } elseif ($free -ge 100) { $cache = 50 }
    if ($ExistingCache -gt $cache) { $cache = $ExistingCache }
    $camW = 3840; $camH = 2160
    if ($tier -le 1 -or ($Hw.GpuVramGB -gt 0 -and $Hw.GpuVramGB -le 4)) { $camW = 1920; $camH = 1080 }
    $config = [ordered]@{
        cache_size = $cache; cache_expiry_delay = 60
        camera_res_width = $camW; camera_res_height = $camH
        screenshot_res_width = $camW; screenshot_res_height = $camH
    }
    if ($CacheDirectory) { $config['cache_directory'] = ($CacheDirectory -replace '\\', '/') }

    if ($lowerAllowed) {
        $msaaDesktop = @('', 'x2', 'x4', 'x8', 'x8')[$tier]
        $msaaVR = @('', 'x2', 'x2', 'x4', 'x4')[$tier]
        $mirror = @('', 'Quarter', 'Half', 'Half', 'Full')[$tier]
        $shadows = @('', 'Low', 'Medium', 'High', 'High')[$tier]
        $pixelLights = @('', 'Low', 'Medium', 'Medium', 'High')[$tier]
    } else {

        $msaaDesktop = @('', 'x4', 'x4', 'x8', 'x8')[$tier]
        $msaaVR = @('', 'x2', 'x2', 'x4', 'x4')[$tier]

        if ($GlobalSsPct -ge 140 -and $tier -le 3) { $msaaVR = 'x2' }
        $mirror = @('', 'Full (Half if a mirror drops FPS)', 'Full (Half if a mirror drops FPS)', 'Full', 'Full')[$tier]
        $shadows = 'High'
        $pixelLights = @('', 'Medium', 'Medium', 'High', 'High')[$tier]
    }

    if ($memorySaver -or $lowerAllowed) {
        $shown = @(0, 10, 12, 20, 30)[$cpuTier]
        if ($Hw.RamGB -le 16) { $shown = [math]::Min($shown, 12) }
        $hide = '15 m'
        $block = 'Poor and Below'
        $maxUncompressed = '150 MB'
        $maxDownload = '50 MB'
    } else {

        $shown = 'Off (no limit)'
        $hide = 'Off'
        $block = 'Very Poor'
        $maxUncompressed = '300 MB'
        $maxDownload = '200 MB'
    }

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
    if ($dsr -and $tier -le 2 -and $lowerAllowed) { $msaaDesktop = 'x2 with DLDSR/VSR (x4 without)' }

    $hz = 90
    if ($Headset.Hz) { $hz = [int]$Headset.Hz }
    if ($AutoSsPct -gt 0) {

        $factor = @{ Auto = 0.8; Balanced = 0.8; Quality = 1.0; Performance = 0.65; Memory = 0.8 }[$Mode]
        $target = [math]::Round($AutoSsPct * $factor / 5) * 5
    } else {
        $baseTarget = @(0, 70, 100, 130, 160)[$tier]
        $target = [math]::Round($baseTarget * [math]::Min(1.0, 90.0 / $hz) / 5) * 5
    }
    $perApp = [math]::Round(($target / $GlobalSsPct * 100) / 5) * 5
    $perApp = [math]::Max(20, [math]::Min(500, $perApp))

    $currentPerApp = 100
    if ($Headset.PSObject.Properties['CurrentPerApp'] -and $Headset.CurrentPerApp) { $currentPerApp = [int]$Headset.CurrentPerApp }
    if (-not $lowerAllowed) { $perApp = $currentPerApp; $target = [math]::Round($GlobalSsPct * $perApp / 100) }
    $vrHzRec = @(0, 72, 90, 90, 120)[[math]::Min($tier, $cpuTier + 1)]
    if ($tier -eq 3 -and $cpuTier -ge 3) { $vrHzRec = 120 }

    $launch = @()
    $fpsCap = [int]$Hw.ScreenHz
    if ($Headset.Model) { $fpsCap = [math]::Max($fpsCap, [math]::Max([int]$hz, 120)) }
    if ($fpsCap -gt 90) { $launch += "--fps=$fpsCap" }
    $affinityNote = $null
    $pMask = Get-IntelPCoreMask $Hw
    $launch += '--process-priority=1'
    $launch += '--main-thread-priority=1'

    if ($false) { }
    elseif ($Hw.CpuName -match '(7950X3D|9950X3D)') { $launch += '--affinity=FFFF'; $affinityNote = 'keeps VRChat on the 3D V-Cache cores' }
    elseif ($Hw.CpuName -match '(7900X3D|9900X3D)') { $launch += '--affinity=FFF'; $affinityNote = 'keeps VRChat on the 3D V-Cache cores' }

    return [pscustomobject]@{
        GpuTier = $gpuTier; CpuTier = $cpuTier; Tier = $tier
        IsNvidia = $isNvidia; IsRtx = $isRtx; IsAmd = $isAmd
        FreeDiskGB = $free; Config = $config
        MsaaDesktop = $msaaDesktop; MsaaVR = $msaaVR; Mirror = $mirror; Shadows = $shadows; PixelLights = $pixelLights
        MaxShown = $shown; HideBeyond = $hide; Block = $block; MaxUncompressed = $maxUncompressed; MaxDownload = $maxDownload
        LowerAllowed = $lowerAllowed; MemorySaver = $memorySaver
        Dsr = $dsr; VrHz = $hz; VrHzRec = $vrHzRec; VrTarget = $target; VrPerApp = [int]$perApp; GlobalSsPct = $GlobalSsPct
        Launch = ($launch -join ' '); AffinityNote = $affinityNote
    }
}

function Get-SupersampleBoost($Hw, $Plan, $Mem, $Vlog) {

    if ($Mode -ne 'Quality' -or -not $Plan.VrHz) { return $null }
    return [pscustomobject]@{ Check = [pscustomobject]@{ Status = 'info'; Area = 'Supersampling'; Finding = 'VR resolution is not raised automatically.'; Fix = 'To try more, raise it for VRChat in SteamVR > Settings > Video > Per-Application while watching GPU usage in Task Manager; back off if the GPU reaches 90% or more.' } }
}

$BusyPlayers = 15
$TuneSamplesNeeded = 3

function Get-CpuProfileKey([string]$Text) {
    $get = { param($k) if ($Text -match ('(^|\s)--' + $k + '=(\S+)')) { $Matches[2].ToUpperInvariant() } else { '-' } }
    return ('pp={0} mtp={1} aff={2}' -f (& $get 'process-priority'), (& $get 'main-thread-priority'), (& $get 'affinity'))
}

function Get-SessionCpuScores([string]$DataDir, [int]$MaxLogs = 30) {

    $out = @{}
    $logs = @(Get-ChildItem -LiteralPath $DataDir -Filter 'output_log_*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First $MaxLogs)
    foreach ($log in $logs) {
        try {
            $fs = [System.IO.File]::Open($log.FullName, 'Open', 'Read', 'ReadWrite')
            $sr = New-Object System.IO.StreamReader($fs)
            $text = $sr.ReadToEnd(); $sr.Close()
        } catch { continue }
        $lines = $text -split "`r?`n"
        $launchArgs = @()
        $samples = @()
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $l = $lines[$i]
            if ($l -match '\sArg: (--\S+)') { $launchArgs += $Matches[1] }
            elseif ($l -like '*[Performance Stats]*' -and ($i + 1) -lt $lines.Count -and $lines[$i + 1].StartsWith('{')) {
                try { $j = $lines[$i + 1] | ConvertFrom-Json } catch { continue }
                if (-not $j.PSObject.Properties['stats']) { continue }
                $pc = @($j.stats | Where-Object { $_.name -eq 'player_count' })
                $cpu = @($j.stats | Where-Object { $_.name -eq 'cpu_frame_time' })
                if ($pc.Count -and $cpu.Count -and $pc[0].mean -ge $BusyPlayers -and $cpu[0].mean -gt 0) {
                    $samples += [pscustomobject]@{ Players = [double]$pc[0].mean; CpuMs = [double]$cpu[0].mean * 1000 }
                }
            }
        }
        if ($samples.Count -eq 0) { continue }
        $key = Get-CpuProfileKey ($launchArgs -join ' ')
        if (-not $out.ContainsKey($key)) { $out[$key] = [pscustomobject]@{ N = 0; CpuSum = 0.0; PlayerSum = 0.0; Sessions = 0 } }
        $e = $out[$key]; $e.Sessions++
        foreach ($x in $samples) { $e.N++; $e.CpuSum += $x.CpuMs; $e.PlayerSum += $x.Players }
    }
    foreach ($k in @($out.Keys)) {
        $e = $out[$k]
        $out[$k] = [pscustomobject]@{ N = $e.N; Sessions = $e.Sessions; CpuMs = [math]::Round($e.CpuSum / $e.N, 1); Players = [math]::Round($e.PlayerSum / $e.N, 0)

            Score = [math]::Round(($e.CpuSum / $e.N) / [math]::Max(1, $e.PlayerSum / $e.N) * 10, 2) }
    }
    return $out
}

function Get-AutoTune($Hw, [string]$DataDir) {
    if ($NoAutoTune) { return $null }
    $base = '--process-priority=1 --main-thread-priority=1'
    $cands = @([pscustomobject]@{ Name = 'Standard'; Flags = $base; Why = 'above-normal priority for VRChat and its main thread' })
    $mask = Get-IntelPCoreMask $Hw
    if ($mask) { $cands += [pscustomobject]@{ Name = 'P-cores'; Flags = "$base --affinity=$mask"; Why = 'keeps VRChat on the fast Performance cores' } }
    if ($Hw.CpuName -notmatch 'X3D') { $cands += [pscustomobject]@{ Name = 'High priority'; Flags = '--process-priority=2 --main-thread-priority=2'; Why = 'highest priority VRChat officially allows' } }
    else { return $null }
    $scores = Get-SessionCpuScores $DataDir
    $rows = @()
    foreach ($c in $cands) {
        $k = Get-CpuProfileKey $c.Flags
        $sc = if ($scores.ContainsKey($k)) { $scores[$k] } else { $null }
        $rows += [pscustomobject]@{ Name = $c.Name; Flags = $c.Flags; Why = $c.Why; N = $(if ($sc) { $sc.N } else { 0 }); Sessions = $(if ($sc) { $sc.Sessions } else { 0 }); CpuMs = $(if ($sc) { $sc.CpuMs } else { 0 }); Players = $(if ($sc) { $sc.Players } else { 0 }); Score = $(if ($sc) { $sc.Score } else { 0 }) }
    }
    $before = $scores[(Get-CpuProfileKey '')]
    $next = $rows | Where-Object { $_.N -lt $TuneSamplesNeeded } | Select-Object -First 1
    if ($next) {
        $chosen = $next
        $reason = if ($next.N -eq 0 -and $next.Name -ne 'Standard') { "testing next: play a busy instance (${BusyPlayers}+ players) for a while" } else { "testing: $($next.N) of $TuneSamplesNeeded busy samples so far" }
    } else {
        $best = $rows | Sort-Object Score | Select-Object -First 1
        $std = $rows[0]
        if ($best.Name -ne 'Standard' -and $best.Score -lt $std.Score * 0.93) { $chosen = $best; $reason = ("fastest: {0}% less CPU time per frame than Standard" -f [math]::Round((1 - $best.Score / $std.Score) * 100)) }
        else { $chosen = $std; $reason = 'all tested; the others were not clearly faster, so Standard stays' }
    }
    return [pscustomobject]@{ Chosen = $chosen; Reason = $reason; Rows = $rows; Before = $before }
}

function Set-CpuLaunchFlags([string]$Current, [string]$Wanted, [string]$OurMask) {

    $parts = @(($Current -split '\s+') | Where-Object { $_ })
    $keep = @()
    foreach ($p in $parts) {
        if ($p -match '^--(process-priority|main-thread-priority)=') { continue }
        if ($OurMask -and $p -ieq "--affinity=$OurMask") { continue }
        if ($Wanted -match '--affinity=' -and $p -match '^--affinity=') { continue }
        $keep += $p
    }
    return (($keep + @(($Wanted -split '\s+') | Where-Object { $_ })) -join ' ').Trim()
}

function Write-AutoTune($Tune) {
    Write-Title 'CPU auto-tune (official launch options, tested on your own sessions)'
    if ($Tune.Before) { Write-Host ("  {0,-14} {1,5} ms CPU/frame at ~{2} players ({3} busy samples)" -f 'Before (none)', $Tune.Before.CpuMs, $Tune.Before.Players, $Tune.Before.N) }
    foreach ($r in $Tune.Rows) {
        $mark = if ($r.Name -eq $Tune.Chosen.Name) { '  <- next launch' } else { '' }
        if ($r.N -gt 0) { Write-Host ("  {0,-14} {1,5} ms CPU/frame at ~{2} players ({3} busy samples){4}" -f $r.Name, $r.CpuMs, $r.Players, $r.N, $mark) }
        else { Write-Host ("  {0,-14} not tested yet ({1}){2}" -f $r.Name, $r.Why, $mark) }
    }
    Write-Host "  Picked $($Tune.Chosen.Name): $($Tune.Reason)." -ForegroundColor Cyan
}

function Get-RefreshAdvice([string]$DataDir) {

    $logs = @(Get-ChildItem -LiteralPath $DataDir -Filter 'output_log_*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 10)
    $busy = @(); $small = @()
    foreach ($log in $logs) {
        try { $fs = [System.IO.File]::Open($log.FullName, 'Open', 'Read', 'ReadWrite'); $sr = New-Object System.IO.StreamReader($fs); $text = $sr.ReadToEnd(); $sr.Close() } catch { continue }
        $lines = $text -split "`r?`n"
        for ($i = 0; $i -lt $lines.Count - 1; $i++) {
            if ($lines[$i] -like '*[Performance Stats]*' -and $lines[$i + 1].StartsWith('{')) {
                try { $j = $lines[$i + 1] | ConvertFrom-Json } catch { continue }
                if (-not $j.PSObject.Properties['stats']) { continue }
                $pc = @($j.stats | Where-Object { $_.name -eq 'player_count' }); $fps = @($j.stats | Where-Object { $_.name -eq 'fps' })
                if (-not ($pc.Count -and $fps.Count)) { continue }
                if ($pc[0].mean -ge $BusyPlayers) { $busy += [double]$fps[0].mean } elseif ($pc[0].mean -ge 2) { $small += [double]$fps[0].mean }
            }
        }
    }
    $pick = {
        param($list)
        if ($list.Count -eq 0) { return $null }
        $f = ($list | Measure-Object -Average).Average

        foreach ($hz in 120, 90, 80, 72) { if ($f -ge $hz * 0.95) { return [pscustomobject]@{ Hz = $hz; Fps = [math]::Round($f); Half = $false } } }
        foreach ($hz in 120, 90, 80, 72) { if ($f -ge $hz / 2 * 0.95) { return [pscustomobject]@{ Hz = $hz; Fps = [math]::Round($f); Half = $true } } }
        return [pscustomobject]@{ Hz = 72; Fps = [math]::Round($f); Half = $true }
    }
    return [pscustomobject]@{ Busy = (& $pick $busy); Small = (& $pick $small) }
}

function Get-HealthChecks($Hw, $Plan, $Headset, $Mem, $Vlog) {
    $checks = New-Object System.Collections.Generic.List[object]
    $add = { param($Status, $Area, $Finding, $Fix) $checks.Add([pscustomobject]@{ Status = $Status; Area = $Area; Finding = $Finding; Fix = $Fix }) }

    if ($Hw.RamSticks -eq 1) {
        & $add 'warn' 'Memory' 'One memory stick: your RAM runs in single-channel mode, at half the bandwidth.' 'VRChat is very sensitive to memory bandwidth. Adding a matching second stick (same size and speed) is one of the biggest FPS upgrades for busy instances.'
    } elseif ($Hw.RamSticks -ge 2) {
        & $add 'ok' 'Memory' "$($Hw.RamSticks) memory sticks (dual channel)." ''
    }
    if ($Hw.RamType -eq 'DDR4' -and $Hw.RamSpeed -gt 0 -and $Hw.RamSpeed -le 2666) {
        & $add 'warn' 'Memory speed' "DDR4 running at $($Hw.RamSpeed) MT/s, the safe default." 'Enable XMP in your BIOS so the RAM runs at its rated speed (usually 3200-3600). Free and safe.'
    } elseif ($Hw.RamType -eq 'DDR5' -and $Hw.RamSpeed -gt 0 -and $Hw.RamSpeed -le 4800) {
        & $add 'warn' 'Memory speed' "DDR5 running at $($Hw.RamSpeed) MT/s, the safe default." 'Enable XMP or EXPO in your BIOS so the RAM runs at its rated speed (often 6000). Free and safe.'
    } elseif ($Hw.RamSpeed -gt 0) {
        & $add 'ok' 'Memory speed' "$($Hw.RamType) at $($Hw.RamSpeed) MT/s (XMP/EXPO active)." ''
    }
    if ($Hw.RamGB -gt 0 -and $Hw.RamGB -lt 16) {
        & $add 'warn' 'Memory size' "$($Hw.RamGB) GB RAM." '16 GB is the practical minimum for VRChat, 32 GB for big events. Keep avatar limits strict until then.'
    } elseif ($Hw.RamGB -gt 0 -and $Hw.RamGB -lt 32) {
        & $add 'info' 'Memory size' "$($Hw.RamGB) GB RAM." 'Fine for most instances. 32 GB helps in large events with many avatars.'
    } elseif ($Hw.RamGB -ge 32) {
        & $add 'ok' 'Memory size' "$($Hw.RamGB) GB RAM." ''
    }

    if ($Vlog) {
        if ($Vlog.Antialiasing -eq 'disabled') {
            & $add 'warn' 'Anti-aliasing' 'Anti-aliasing is OFF in VRChat right now. That is why edges look jagged.' "VRChat > Settings > Graphics > Anti-Aliasing: start at x2 in VR (x4 on desktop). Go to x4 in VR only if it stays smooth: on top of a high SteamVR resolution (150% or more), x4 can max out the GPU."
        } elseif ($Vlog.Antialiasing) {
            & $add 'ok' 'Anti-aliasing' "VRChat anti-aliasing: $($Vlog.Antialiasing)." ''
        }
        if ($Vlog.Samples -gt 0 -and $Vlog.CpuMs -gt 0) {
            $budget = [math]::Round(1000 / [math]::Max(60, $Plan.VrHz), 1)
            if ($Vlog.GpuMs -lt $Vlog.CpuMs * 0.6) {
                & $add 'warn' 'Bottleneck' ("VRChat is CPU-limited: in busy instances (~{0} players) each frame takes {1} ms on the CPU but only {2} ms on the GPU. Average {3} FPS, lowest {4}." -f $Vlog.Players, $Vlog.CpuMs, $Vlog.GpuMs, $Vlog.FpsMean, $Vlog.FpsMin) "This is VRChat itself: other players' avatars (bones, physics, animators) run on one CPU thread. Lowering graphics won't help with that part. (The GPU time in VRChat's log leaves out some GPU work, so it does not prove the GPU has room: check GPU usage before adding anti-aliasing or resolution.) In instances that busy, about $([int](1000 / [math]::Max($Vlog.CpuMs, 1))) FPS is the ceiling for this CPU (a $($Plan.VrHz) Hz headset wants $budget ms per frame). What helps: the impostor setting, the launch options and free RAM$(if ($Hw.RamSticks -eq 1) { ', and a second RAM stick' })$(if ($Plan.CpuTier -le 1) { '. A faster CPU is the real upgrade for crowds' })."
            } else {
                & $add 'info' 'Bottleneck' ("GPU and CPU are both busy: CPU {0} ms, GPU {1} ms per frame, average {2} FPS." -f $Vlog.CpuMs, $Vlog.GpuMs, $Vlog.FpsMean) 'Here resolution and MSAA do cost frames; -Mode Performance trades some detail for FPS.'
            }
        }
        if ($Vlog.Fallback -ge 5 -and $Vlog.Impostors -lt 1) {
            & $add 'warn' 'Blocked avatars' ("About {0} avatars per busy instance are hidden behind fallbacks by your performance blocking." -f $Vlog.Fallback) 'VRChat > Settings > Avatars: turn on "Use Impostor as Fallback". Blocked avatars then show as a lightweight copy of the real avatar instead of a fallback, which looks much better and stays cheap.'
        }
        if ($Vlog.MaxFreezeMs -ge 500) {
            & $add 'info' 'Freezes' ("Longest freeze in the log: {0:n0} ms." -f $Vlog.MaxFreezeMs) 'Usually an avatar or world loading. Free RAM and a bigger cache shorten these; they can''t be removed completely.'
        }
        if ($Vlog.WorldLoadSec -ge 15) {
            & $add 'info' 'World loading' ("Slowest world load: {0:n0} s." -f $Vlog.WorldLoadSec) 'Loading is CPU and disk work. Free RAM helps; a world already in the cache loads faster.'
        }
        if ($Vlog.ErrorLines -ge 1000) {
            & $add 'info' 'World errors' ("{0:n0} error lines in this session's log; most common: {1}." -f $Vlog.ErrorLines, $Vlog.TopError) 'This comes from a world''s or prop''s scripts, not your PC. Constant errors cost CPU time in that world; there is no setting for it.'
        }
    }
    if ($Mem -and $Mem.VRChatPrivateGB -ge 8 -and $Mem.VRChatUptimeH -ge 2) {
        & $add 'info' 'Long session' ("VRChat has run {0:n1} h and holds {1} GB." -f $Mem.VRChatUptimeH, $Mem.VRChatPrivateGB) 'VRChat''s memory grows across world hops. Restarting it every few hours clears that out.'
    }

    if ($Mem) {
        $ratio = if ($Mem.TotalGB -gt 0) { $Mem.CommittedGB / $Mem.TotalGB } else { 0 }
        if ($ratio -ge 1.5) {
            & $add 'warn' 'Memory pressure' ("Programs have asked for {0} GB but you have {1} GB of RAM, so Windows is moving parts of them to the page file." -f $Mem.CommittedGB, $Mem.TotalGB) 'This is what causes hitches when you turn around or someone loads in. Closing the apps listed under "Memory right now" fixes it without lowering any graphics.'
        } elseif ($ratio -ge 1.0) {
            & $add 'info' 'Memory pressure' ("{0} GB committed on {1} GB of RAM." -f $Mem.CommittedGB, $Mem.TotalGB) 'Some paging is normal. Close large background apps before busy instances.'
        } elseif ($Mem.CommittedGB -gt 0) {
            & $add 'ok' 'Memory pressure' ("{0} GB committed on {1} GB of RAM." -f $Mem.CommittedGB, $Mem.TotalGB) ''
        }
        if ($Mem.AvailableGB -gt 0 -and $Mem.AvailableGB -lt 2.5) {
            & $add 'warn' 'Free RAM' "Only $($Mem.AvailableGB) GB of RAM free right now." 'Closing apps you don''t need before VR gives VRChat room. This tool leaves other apps alone; the list below shows the biggest ones.'
        }
        if ($Mem.PageFileGB -eq 0) {
            & $add 'warn' 'Page file' 'No page file.' 'VRChat can crash when RAM runs out. Set it back to "System managed size" in System > About > Advanced system settings > Performance > Advanced > Virtual memory.'
        } elseif (-not $Mem.PageFileAuto -and $Mem.PageFileGB -lt [math]::Ceiling($Mem.TotalGB)) {
            & $add 'warn' 'Page file' "Page file is fixed at $($Mem.PageFileGB) GB, smaller than your RAM." 'Set it to "System managed size" on your SSD (Virtual memory settings) so VRChat doesn''t run out of memory.'
        } else {
            & $add 'ok' 'Page file' ("{0} GB on {1}{2}." -f $Mem.PageFileGB, $Mem.PageFileOn, $(if ($Mem.PageFileAuto) { ', system managed' } else { '' })) ''
        }
        if ($Hw.GpuVramGB -gt 0 -and $Mem.VramUsedGB -ge ($Hw.GpuVramGB * 0.85)) {
            & $add 'info' 'Video memory' ("{0} of {1} GB video memory in use, {2} GB spilled into system RAM." -f $Mem.VramUsedGB, $Hw.GpuVramGB, $Mem.VramSharedGB) 'When video memory is full, avatar textures move into system RAM and add to memory pressure. Freeing system RAM gives that spill room.'
        }
    }

    if ($Hw.GpuDriverDays -gt 180) {
        & $add 'warn' 'GPU driver' "Your GPU driver is about $([int]($Hw.GpuDriverDays / 30)) months old." 'Update it from the NVIDIA App or AMD Software. VR fixes ship often.'
    } elseif ($Hw.GpuDriverDays -ge 0) {
        & $add 'ok' 'GPU driver' 'Recent GPU driver.' ''
    }

    if ($Hw.ScreenMaxHz -gt $Hw.ScreenHz -and $Hw.ScreenHz -gt 0) {
        & $add 'warn' 'Monitor' "Your monitor runs at $($Hw.ScreenHz) Hz but supports $($Hw.ScreenMaxHz) Hz." 'Settings > System > Display > Advanced display > Choose a refresh rate.'
    }

    $highPlan = ($Hw.PowerPlanGuid -eq $PowerPlans.High) -or ($Hw.PowerPlanName -match 'High|Ultimate')
    if ($Hw.PowerPlanGuid -and -not $highPlan) {
        if ($Hw.IsLaptop) {
            & $add 'info' 'Power plan' "$($Hw.PowerPlanName)." 'On a laptop, plug in and pick Best performance (Settings > System > Power) before playing.'
        } else {
            & $add 'info' 'Power plan' "$($Hw.PowerPlanName)." 'This tool does not change it (it only touches VRChat). High performance can help; that is your call.'
        }
    } elseif ($Hw.PowerPlanName) {
        & $add 'ok' 'Power plan' "$($Hw.PowerPlanName)." ''
    }
    if ($Hw.OnBattery) { & $add 'warn' 'Power' 'Running on battery.' 'Plug in: laptops cut GPU power hard on battery.' }

    if ($Hw.HagsMode -eq 1) {
        & $add 'info' 'GPU scheduling' 'Hardware-accelerated GPU scheduling is off.' 'Usually better on with recent GPUs: Settings > System > Display > Graphics > Change default graphics settings. Needs a restart; turn it back off if VR stutters.'
    } elseif ($Hw.HagsMode -eq 2) {
        & $add 'ok' 'GPU scheduling' 'Hardware-accelerated GPU scheduling is on.' ''
    }

    if ($Hw.CacheDiskType -eq 'HDD') {
        & $add 'warn' 'Cache drive' 'VRChat''s download cache is on a hard drive.' 'Move it to an SSD: run the optimizer with -CacheDirectory "X:/VRChatCache" on an SSD.'
    } elseif ($Hw.CacheDiskType -eq 'SSD') {
        & $add 'ok' 'Cache drive' "Cache on an SSD ($($Plan.FreeDiskGB) GB free)." ''
    }
    if ($Plan.FreeDiskGB -gt 0 -and $Plan.FreeDiskGB -lt 50) {
        & $add 'warn' 'Disk space' "Only $($Plan.FreeDiskGB) GB free on the cache drive." 'Free some space so the cache can grow; a full drive also slows Windows down.'
    }

    $apps = @($Hw.BackgroundApps)
    if ($apps.Count -gt 0) {
        & $add 'info' 'Background apps' ('Running: ' + ($apps -join ', ') + '.') 'These use CPU or GPU time. Close the ones you don''t need before VR sessions (OBS is fine if you stream).'
    }

    $cpuBoundVr = ($Vlog -and $Vlog.Samples -gt 0 -and $Vlog.CpuMs -gt 11.1)
    if ($Headset.Model -and $cpuBoundVr -and $Plan.VrHz -ge 120) {
        & $add 'info' 'Headset refresh' "Headset runs at $($Plan.VrHz) Hz." "In busy instances your headset falls back to half rate ($([int]($Plan.VrHz / 2)) FPS with motion smoothing), which matches what the CPU can do there. That's a good setting for you; 90 Hz would fall back to 45."
    } elseif ($Headset.Model -and -not $cpuBoundVr -and $Plan.VrHz -gt $Plan.VrHzRec) {
        & $add 'info' 'Headset refresh' "Headset runs at $($Plan.VrHz) Hz." "On this PC, $($Plan.VrHzRec) Hz is much easier to hold in VRChat and lets you keep a sharper image. Change it in the headset's streaming app or SteamVR."
    }
    return , $checks
}

function Get-VrAdvice($Hw, $Headset, $Plan) {
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not $Headset.Model) { return , $lines }
    $model = [string]$Headset.Model
    $av1 = ($model -match 'Quest\s*3') -and (Test-Av1Gpu $Hw.GpuName)
    $lines.Add("Refresh rate: $($Plan.VrHzRec) Hz. VRChat MSAA in VR: $($Plan.MsaaVR).")
    $lines.Add('SteamVR Home costs about 1 GB of RAM: SteamVR > Settings > General > SteamVR Home: Off.')
    $lines.Add('Set render resolution in one place only (this tool uses SteamVR per-app); leave the streaming app at its default so the two don''t multiply.')
    switch ($Headset.Streamer) {
        'Steam Link' {
            if ($av1) { $lines.Add('Steam Link: your GPU and headset both support AV1, which looks best at a given bitrate. Raise the bitrate in Steam Link''s streaming settings in the headset a step at a time until you see stutter, then go back one step.') }
            else { $lines.Add('Steam Link: raise the bitrate in Steam Link''s streaming settings in the headset a step at a time until you see stutter, then go back one step.') }
            $lines.Add('Use 5 GHz or 6 GHz Wi-Fi with the PC wired to the router, ideally in the same room.')
        }
        'Virtual Desktop' {
            if ($av1) { $lines.Add('Virtual Desktop: codec AV1, bitrate 150-200 Mbps, quality preset High (Ultra if FPS allows), SSW off when you hold frame rate.') }
            else { $lines.Add('Virtual Desktop: codec H.264+, bitrate 300-400 Mbps on Wi-Fi 6, quality preset High, SSW off when you hold frame rate.') }
        }
        'Meta Quest Link' {
            $lines.Add('Quest Link: Meta Quest Link app > Devices > Graphics preferences, refresh rate as above. On a cable, a higher encode bitrate improves clarity; on Air Link raise the bitrate slider in the headset.')
        }
        default {
            if ($model -match 'Index') { $lines.Add('Valve Index: 90 or 120 Hz; 144 Hz is very hard to hold in VRChat.') }
        }
    }
    return , $lines
}

$NvSource = @'
using System;
using System.Runtime.InteropServices;
public static class VrcoNvDrs
{
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QueryInterface(uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DNone();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DOutHandle(out IntPtr h);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DHandle(IntPtr h);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DFindApp(IntPtr s, IntPtr name, out IntPtr p, IntPtr app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DGet(IntPtr s, IntPtr p, uint id, IntPtr setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSet(IntPtr s, IntPtr p, IntPtr setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDel(IntPtr s, IntPtr p, uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DCreateProfile(IntPtr s, IntPtr profile, out IntPtr p);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DCreateApp(IntPtr s, IntPtr p, IntPtr app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DFindProfile(IntPtr s, IntPtr name, out IntPtr p);

    const int SettingSize = 12320;
    const int AppSize = 12296;
    const int ProfileSize = 4116;

    static T Fn<T>(uint id) where T : class
    {
        IntPtr f = QueryInterface(id);
        if (f == IntPtr.Zero) throw new InvalidOperationException("NVIDIA driver function not available");
        return Marshal.GetDelegateForFunctionPointer(f, typeof(T)) as T;
    }

    static IntPtr Alloc(int size)
    {
        IntPtr p = Marshal.AllocHGlobal(size);
        Marshal.Copy(new byte[size], 0, p, size);
        return p;
    }

    static IntPtr WStr(string s)
    {
        IntPtr p = Alloc(4096);
        char[] c = s.ToCharArray();
        Marshal.Copy(c, 0, p, Math.Min(c.Length, 2047));
        return p;
    }

    static IntPtr Open()
    {
        int r = Fn<DNone>(0x0150E828)();
        if (r != 0) throw new InvalidOperationException("NVIDIA driver not ready (" + r + ")");
        IntPtr s;
        r = Fn<DOutHandle>(0x0694D52E)(out s);
        if (r != 0) throw new InvalidOperationException("NVIDIA settings session failed (" + r + ")");
        r = Fn<DHandle>(0x375DBD6B)(s);
        if (r != 0) { Fn<DHandle>(0xDAD9CFF8)(s); throw new InvalidOperationException("NVIDIA settings load failed (" + r + ")"); }
        return s;
    }

    static void Close(IntPtr s) { Fn<DHandle>(0xDAD9CFF8)(s); }

    static int FindApp(IntPtr s, string exe, out IntPtr profile)
    {
        IntPtr name = WStr(exe);
        IntPtr app = Alloc(AppSize);
        try
        {
            Marshal.WriteInt32(app, 0, AppSize | (1 << 16));
            return Fn<DFindApp>(0xEEE566B2)(s, name, out profile, app);
        }
        finally { Marshal.FreeHGlobal(name); Marshal.FreeHGlobal(app); }
    }

    public static string Read(string exe, uint id)
    {
        IntPtr s = Open();
        try
        {
            IntPtr p;
            int r = FindApp(s, exe, out p);
            if (r == -166) return "noapp";
            if (r != 0) throw new InvalidOperationException("NVIDIA profile lookup failed (" + r + ")");
            IntPtr st = Alloc(SettingSize);
            try
            {
                Marshal.WriteInt32(st, 0, SettingSize | (1 << 16));
                r = Fn<DGet>(0x73BF8338)(s, p, id, st);
                if (r == -160) return "unset";
                if (r != 0) throw new InvalidOperationException("NVIDIA setting read failed (" + r + ")");
                int loc = Marshal.ReadInt32(st, 4108);
                int pre = Marshal.ReadInt32(st, 4112);
                uint val = (uint)Marshal.ReadInt32(st, 8220);
                return loc + "|" + pre + "|" + val;
            }
            finally { Marshal.FreeHGlobal(st); }
        }
        finally { Close(s); }
    }

    public static string Write(string exe, uint id, uint value, string newProfileName)
    {
        IntPtr s = Open();
        try
        {
            IntPtr p;
            string created = "";
            int r = FindApp(s, exe, out p);
            if (r == -166)
            {
                IntPtr pname = WStr(newProfileName);
                r = Fn<DFindProfile>(0x7E4A9A0B)(s, pname, out p);
                Marshal.FreeHGlobal(pname);
                if (r == -163)
                {
                    IntPtr prof = Alloc(ProfileSize);
                    char[] c = newProfileName.ToCharArray();
                    Marshal.WriteInt32(prof, 0, ProfileSize | (1 << 16));
                    Marshal.Copy(c, 0, IntPtr.Add(prof, 4), c.Length);
                    r = Fn<DCreateProfile>(0xCC176068)(s, prof, out p);
                    Marshal.FreeHGlobal(prof);
                    if (r != 0) throw new InvalidOperationException("NVIDIA profile create failed (" + r + ")");
                    created = newProfileName;
                }
                else if (r != 0) throw new InvalidOperationException("NVIDIA profile lookup failed (" + r + ")");
                IntPtr app = Alloc(AppSize);
                char[] e = exe.ToCharArray();
                Marshal.WriteInt32(app, 0, AppSize | (1 << 16));
                Marshal.Copy(e, 0, IntPtr.Add(app, 8), e.Length);
                r = Fn<DCreateApp>(0x4347A9DE)(s, p, app);
                Marshal.FreeHGlobal(app);
                if (r != 0) throw new InvalidOperationException("NVIDIA app add failed (" + r + ")");
            }
            else if (r != 0) throw new InvalidOperationException("NVIDIA profile lookup failed (" + r + ")");
            IntPtr st = Alloc(SettingSize);
            try
            {
                Marshal.WriteInt32(st, 0, SettingSize | (1 << 16));
                Marshal.WriteInt32(st, 4100, (int)id);
                Marshal.WriteInt32(st, 4104, 0);
                Marshal.WriteInt32(st, 8220, (int)value);
                r = Fn<DSet>(0x577DD202)(s, p, st);
                if (r != 0) throw new InvalidOperationException("NVIDIA setting write failed (" + r + ")");
            }
            finally { Marshal.FreeHGlobal(st); }
            r = Fn<DHandle>(0xFCBC7E14)(s);
            if (r != 0) throw new InvalidOperationException("NVIDIA settings save failed (" + r + ")");
            return created;
        }
        finally { Close(s); }
    }

    public static void Reset(string exe, uint id, string deleteProfileName)
    {
        IntPtr s = Open();
        try
        {
            int r;
            if (deleteProfileName.Length > 0)
            {
                IntPtr p;
                IntPtr pname = WStr(deleteProfileName);
                r = Fn<DFindProfile>(0x7E4A9A0B)(s, pname, out p);
                Marshal.FreeHGlobal(pname);
                if (r == 0) { r = Fn<DHandle2>(0x17093206)(s, p); if (r != 0) throw new InvalidOperationException("NVIDIA profile delete failed (" + r + ")"); }
            }
            else
            {
                IntPtr p;
                r = FindApp(s, exe, out p);
                if (r == 0)
                {
                    r = Fn<DDel>(0xE4A26362)(s, p, id);
                    if (r != 0 && r != -160) throw new InvalidOperationException("NVIDIA setting reset failed (" + r + ")");
                }
            }
            r = Fn<DHandle>(0xFCBC7E14)(s);
            if (r != 0) throw new InvalidOperationException("NVIDIA settings save failed (" + r + ")");
        }
        finally { Close(s); }
    }

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DHandle2(IntPtr s, IntPtr p);
}
'@

$NvPowerId = [uint32]0x1057EB71
$NvProfileName = 'VRChat (VRChat Optimizer)'

function Initialize-NvDrs {
    if (-not $OnWindows -or -not [Environment]::Is64BitProcess) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $env:WINDIR 'System32\nvapi64.dll'))) { return $false }
    if (-not ('VrcoNvDrs' -as [type])) { Add-Type -TypeDefinition $NvSource -Language CSharp }
    return $true
}

function Get-NvPowerState {
    $raw = [VrcoNvDrs]::Read('vrchat.exe', $NvPowerId)
    if ($raw -eq 'noapp') { return [pscustomobject]@{ App = $false; Own = $false; Predefined = $false; Value = 0 } }
    if ($raw -eq 'unset') { return [pscustomobject]@{ App = $true; Own = $false; Predefined = $false; Value = 0 } }
    $p = $raw -split '\|'
    return [pscustomobject]@{ App = $true; Own = ([int]$p[0] -eq 0); Predefined = ([int]$p[1] -ne 0); Value = [uint32]$p[2] }
}

function Set-NvPowerTracked($Manifest, $Before) {
    $Manifest.Nvidia = [pscustomobject]@{ Exe = 'vrchat.exe'; Id = $NvPowerId; App = $Before.App; Own = $Before.Own; Predefined = $Before.Predefined; Value = $Before.Value; CreatedProfile = '' }
    Save-Manifest $Manifest $script:backupDir
    $created = [VrcoNvDrs]::Write('vrchat.exe', $NvPowerId, [uint32]1, $NvProfileName)
    $Manifest.Nvidia.CreatedProfile = $created
    Save-Manifest $Manifest $script:backupDir
}

function Restore-NvPower($Record) {
    if ($Record.CreatedProfile) { [VrcoNvDrs]::Reset($Record.Exe, [uint32]$Record.Id, [string]$Record.CreatedProfile); return }
    if ($Record.Own -and -not $Record.Predefined) { [void][VrcoNvDrs]::Write($Record.Exe, [uint32]$Record.Id, [uint32]$Record.Value, $NvProfileName) }
    else { [VrcoNvDrs]::Reset($Record.Exe, [uint32]$Record.Id, '') }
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
        Created = (Get-Date).ToString('s'); Tool = "VRChat Optimizer $ToolVersion"
        Config = $null; SteamVR = $null; Registry = @(); PowerPlan = $null; SteamLaunch = $null; SteamOverlay = $null; Nvidia = $null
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

function Get-RegistryValue([string]$Key, [string]$Name) {
    $rk = Open-RegKey $Key $false
    if (-not $rk) { return $null }
    try { if ($rk.GetValueNames() -contains $Name) { return $rk.GetValue($Name) } else { return $null } } finally { $rk.Close() }
}

function Open-RegKey([string]$Key, [bool]$Write) {
    $sub = $Key -replace '^HKCU:\\', ''
    if ($Write) { return [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($sub) }
    return [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($sub, $false)
}

function Set-RegistryValueTracked($Manifest, [string]$Key, [string]$Name, $Value, [string]$Kind) {
    $existed = $false; $old = $null; $oldKind = $Kind
    $rk = Open-RegKey $Key $false
    if ($rk) {
        if ($rk.GetValueNames() -contains $Name) { $existed = $true; $old = $rk.GetValue($Name, $null, 'DoNotExpandEnvironmentNames'); $oldKind = [string]$rk.GetValueKind($Name) }
        $rk.Close()
    }
    $Manifest.Registry += [pscustomobject]@{ Key = $Key; Name = $Name; Kind = $oldKind; Existed = $existed; Value = $old }
    Save-Manifest $Manifest $script:backupDir
    $rk = Open-RegKey $Key $true
    try { $rk.SetValue($Name, $(if ($Kind -eq 'DWord') { [int]$Value } else { $Value }), [Microsoft.Win32.RegistryValueKind]$Kind) } finally { $rk.Close() }
}

function Get-MergedDxSettings([string]$Current, [hashtable]$Set = @{ SwapEffectUpgradeEnable = '1' }) {

    $pairs = [ordered]@{}
    if ($Current) {
        foreach ($part in $Current.Split(';')) {
            if ($part -match '^\s*([^=]+)=(.*)$') { $pairs[$Matches[1].Trim()] = $Matches[2].Trim() }
        }
    }
    foreach ($k in $Set.Keys) { $pairs[$k] = $Set[$k] }
    return ((@($pairs.Keys) | ForEach-Object { "$_=$($pairs[$_])" }) -join ';') + ';'
}

function Set-PowerPlanTracked($Manifest, [string]$OldGuid, [string]$NewGuid) {
    $Manifest.PowerPlan = [pscustomobject]@{ Old = $OldGuid; New = $NewGuid }
    Save-Manifest $Manifest $script:backupDir
    & powercfg /setactive $NewGuid
    if ($LASTEXITCODE -ne 0) { throw "powercfg could not switch the power plan (exit code $LASTEXITCODE)." }
}

function Invoke-Launch {
    Write-Title "VRChat Launcher $ToolVersion - quick check"
    $notes = 0
    $steamRoot = Get-SteamRoot
    if (-not $steamRoot) { throw 'Steam was not found. Install Steam and VRChat first.' }

    if ($OnWindows -and -not $SteamPath -and (Get-Process -Name 'VRChat' -ErrorAction SilentlyContinue)) {
        Write-Skip 'VRChat is already running.'
        if (-not $NoStart) { return }
    }

    $lc = Get-SteamLocalConfigPath $steamRoot
    $needApply = $false; $tuneNote = ''
    $cur = $null
    if ($lc) {
        $lines = (Read-TextFileLines $lc).Lines.ToArray()
        $b = Find-VdfAppBlock $lines $VRChatAppId
        if ($b -and $b.Launch -ge 0) { $cur = Get-VdfValue $lines[$b.Launch] }
    }
    if ($cur -and $cur -match '--process-priority' -and $cur -match '--main-thread-priority') {
        Write-Ok "Launch options: $cur"
    } else {
        $needApply = $true
    }

    $dd = Get-VRChatDataDir
    $hwLite = $null
    if ($HardwareOverride) { $hwLite = Get-Content -LiteralPath $HardwareOverride -Raw | ConvertFrom-Json }
    elseif ($OnWindows) {
        $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cpu) { $hwLite = [pscustomobject]@{ CpuName = [string]$cpu.Name; CpuCores = [int]$cpu.NumberOfCores; CpuThreads = [int]$cpu.NumberOfLogicalProcessors } }
    }
    if ($hwLite) {
        $tune = Get-AutoTune $hwLite $dd
        if ($tune) {
            $active = Get-CpuProfileKey ([string]$cur)
            $want = Get-CpuProfileKey $tune.Chosen.Flags
            if ($cur -and $active -ne $want) { $needApply = $true; $tuneNote = "Auto-tune wants to try '$($tune.Chosen.Name)' next ($($tune.Reason))." }
            elseif ($cur) { Write-Ok "CPU profile: $($tune.Chosen.Name) ($($tune.Reason))" }
        }
    }
    if ($needApply -and -not $NoStart) {
        if (Test-SteamRunning) {
            if ($tuneNote) { Write-Skip "$tuneNote It switches next time you press Play while Steam is closed." }
            else { Write-Skip 'Optimized launch options are not set yet. They are set next time you press Play while Steam is closed.' }
            $notes++
        } else {
            $exe = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh' } else { 'powershell' }
            $childArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Yes', '-NoOpen')
            foreach ($n in 'ConfigDir', 'SteamPath', 'BackupRoot', 'HardwareOverride', 'VRChatRegKey') {
                $v = Get-Variable -Name $n -ValueOnly
                if ($v -and -not ($n -eq 'VRChatRegKey' -and $v -eq 'HKCU:\Software\VRChat\VRChat')) { $childArgs += "-$n"; $childArgs += [string]$v }
            }
            $null = & $exe @childArgs 2>&1
            if ($LASTEXITCODE -eq 0) { Write-Ok 'Steam was closed, so the latest VRChat optimizations were applied first.' }
            else { Write-Skip 'Could not refresh the optimizations. Run Install.cmd again.'; $notes++ }
        }
    } elseif ($needApply) {
        Write-Skip 'Optimized launch options are not set yet.'
        $notes++
    }
    $ra = Get-RefreshAdvice $dd
    foreach ($kv in @(@('Busy instances', $ra.Busy), @('Small instances', $ra.Small))) {
        $a = $kv[1]; if (-not $a) { continue }
        $how = if ($a.Half) { "half rate $([int]($a.Hz / 2)) FPS with frame smoothing" } else { 'full rate' }
        Write-Ok ("{0}: VRChat runs ~{1} FPS here -> headset at {2} Hz ({3})" -f $kv[0], $a.Fps, $a.Hz, $how)
    }

    $vlog = Get-VRChatLogStats (Get-VRChatDataDir)
    if ($vlog -and $vlog.Antialiasing -eq 'disabled') {
        Write-Skip 'Anti-aliasing was OFF last session. In VRChat: Settings > Graphics > Anti-Aliasing > x2 in VR (x4 only if it stays smooth).'
        $notes++
    } elseif ($vlog -and $vlog.Antialiasing) {
        Write-Ok "Anti-aliasing: $($vlog.Antialiasing)"
    }

    $mem = Get-MemorySnapshot
    if ($mem -and $mem.TotalGB -gt 0) {
        if ($mem.AvailableGB -lt 3) {
            $top = @($mem.Apps | Select-Object -First 3 | ForEach-Object { "$($_.Name) $([math]::Round($_.PrivateMB / 1024, 1)) GB" }) -join ', '
            Write-Skip ("Only {0} GB RAM free. Biggest apps open: {1}. Closing some before VRChat avoids hitches." -f $mem.AvailableGB, $top)
            $notes++
        } else {
            Write-Ok ("{0} GB RAM free" -f $mem.AvailableGB)
        }
    }

    if ($NoStart) { Write-Host ''; Write-Host "  Checks done ($notes note(s)). Not starting VRChat (-NoStart)."; return }
    Write-Host ''
    Write-Host '  Starting VRChat through Steam...' -ForegroundColor Cyan
    Start-Process "steam://rungameid/$VRChatAppId"
    Write-Ok 'Handed off to Steam. This window can be closed.'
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
        $rk = Open-RegKey $r.Key $true
        try {
            if ($r.Existed) { $v = $r.Value; if ($r.Kind -eq 'DWord') { $v = [int]$v } elseif ($r.Kind -eq 'QWord') { $v = [int64]$v }; $rk.SetValue($r.Name, $v, [Microsoft.Win32.RegistryValueKind]$r.Kind) }
            elseif ($rk.GetValueNames() -contains $r.Name) { $rk.DeleteValue($r.Name) }
        } finally { $rk.Close() }
        $label = if ($r.Key -match '\\VRChat') { 'VRChat setting' } else { 'Windows setting' }
        Write-Ok "$label restored: $($r.Name -replace '_h\d+$', '')"
    }

    if ((Test-JsonProp $m 'SteamLaunch') -and $m.SteamLaunch) {
        if (Test-SteamRunning) {
            Write-Skip 'Steam is running. Close Steam (Steam > Exit) and run -Restore again to restore VRChat''s launch options.'
            $partial = $true
        } else {
            Restore-SteamLaunchOptions $m.SteamLaunch
            Write-Ok 'VRChat launch options in Steam restored.'
        }
    }

    if ((Test-JsonProp $m 'SteamOverlay') -and $m.SteamOverlay) {
        if (Test-SteamRunning) {
            Write-Skip 'Steam is running. Close Steam (Steam > Exit) and run -Restore again to restore the Steam overlay for VRChat.'
            $partial = $true
        } else {
            Restore-SteamOverlay $m.SteamOverlay
            Write-Ok 'Steam overlay for VRChat restored.'
        }
    }

    if ((Test-JsonProp $m 'Nvidia') -and $m.Nvidia) {
        if (Initialize-NvDrs) {
            Restore-NvPower $m.Nvidia
            Write-Ok 'NVIDIA profile for VRChat restored.'
        } else {
            Write-Skip 'The NVIDIA driver was not found, so its VRChat profile could not be restored.'
            $partial = $true
        }
    }

    if ((Test-JsonProp $m 'PowerPlan') -and $m.PowerPlan) {
        & powercfg /setactive $m.PowerPlan.Old
        Write-Ok 'Power plan restored.'
    }

    if ($partial) { return }
    Rename-Item -LiteralPath $latest.FullName -NewName ($latest.Name + '.restored')
    Write-Host ''
    Write-Host 'Done. Everything this tool changed is back to how it was.' -ForegroundColor Green
}

function ConvertTo-HtmlText($Text) { return [System.Net.WebUtility]::HtmlEncode([string]$Text) }

function New-HtmlReport([string]$Path, $Hw, $Headset, $Plan, $Changes, $Checks, $Manual, $VrAdvice, [bool]$Applied, $Mem, $Vlog) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append(@'
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>VRChat Optimizer report</title><style>
:root{--bg:#0f1115;--card:#171a21;--line:#2a2f3a;--text:#e6e8ee;--dim:#9aa3b2;--ok:#3fb950;--warn:#d29922;--fix:#58a6ff;--info:#8b949e}
@media (prefers-color-scheme: light){:root{--bg:#f6f7f9;--card:#fff;--line:#e3e6eb;--text:#1b1f24;--dim:#5b6573;--ok:#1a7f37;--warn:#9a6700;--fix:#0969da;--info:#57606a}}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,"Segoe UI",sans-serif}
main{max-width:1000px;margin:0 auto;padding:32px 20px}h1{font-size:26px;margin:0 0 4px}h2{font-size:18px;margin:32px 0 10px}
.sub{color:var(--dim);margin:0 0 20px}.card{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:14px 18px;margin:10px 0}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:10px}.grid .card{margin:0}.k{color:var(--dim);font-size:13px}.v{font-weight:600}
table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:8px 10px;border-bottom:1px solid var(--line);vertical-align:top}tr:last-child td{border-bottom:0}th{color:var(--dim);font-weight:500;font-size:13px}
.pill{display:inline-block;padding:1px 8px;border-radius:99px;font-size:12px;font-weight:600;border:1px solid currentColor;white-space:nowrap}
.ok{color:var(--ok)}.warn{color:var(--warn)}.fix{color:var(--fix)}.info{color:var(--info)}.arrow{color:var(--dim)}ul{margin:6px 0;padding-left:20px}
</style></head><body><main>
'@)
    $state = if ($Applied) { 'Changes applied. Undo any time with Restore-VRChat.cmd.' } else { 'Report only: nothing was changed.' }
    [void]$sb.Append("<h1>VRChat Optimizer report</h1><p class=`"sub`">$(ConvertTo-HtmlText (Get-Date).ToString('f')) &middot; v$ToolVersion &middot; $(ConvertTo-HtmlText $state)</p>")

    $hsText = 'None found'
    if ($Headset.Model) {
        $hsText = [string]$Headset.Model
        if ($Headset.Streamer) { $hsText += " via $($Headset.Streamer)" }
        if ($Headset.Hz) { $hsText += " @ $($Headset.Hz) Hz" }
    }
    $sticksText = if ($Hw.RamSticks -eq 1) { '1 stick' } else { "$($Hw.RamSticks) sticks" }
    $tiles = [ordered]@{
        'GPU'            = "$($Hw.GpuName) ($($Hw.GpuVramGB) GB)"
        'CPU'            = $Hw.CpuName
        'Memory'         = "$($Hw.RamGB) GB $($Hw.RamType) @ $($Hw.RamSpeed) MT/s, $sticksText"
        'Monitor'        = "$($Hw.ScreenWidth)x$($Hw.ScreenHeight) @ $($Hw.ScreenHz) Hz"
        'VR headset'     = $hsText
        'Settings level' = ("GPU {0}/4, CPU {1}/4, mode {2}" -f $Plan.GpuTier, $Plan.CpuTier, $Mode)
    }
    [void]$sb.Append('<h2>Your PC</h2><div class="grid">')
    foreach ($k in $tiles.Keys) { [void]$sb.Append("<div class=`"card`"><div class=`"k`">$(ConvertTo-HtmlText $k)</div><div class=`"v`">$(ConvertTo-HtmlText $tiles[$k])</div></div>") }
    [void]$sb.Append('</div>')

    if ($Vlog -and $Vlog.Samples -gt 0) {
        [void]$sb.Append('<h2>VRChat''s own numbers</h2><div class="grid">')
        $vt = [ordered]@{
            'Busy instances' = "~$($Vlog.Players) players, $($Vlog.Visible) visible"
            'FPS' = "average $($Vlog.FpsMean), lowest $($Vlog.FpsMin)"
            'CPU time per frame' = "$($Vlog.CpuMs) ms"
            'GPU time per frame' = "$($Vlog.GpuMs) ms"
            'Avatars behind fallbacks' = "$($Vlog.Fallback)"
            'Anti-aliasing' = $(if ($Vlog.Antialiasing) { $Vlog.Antialiasing } else { 'unknown' })
        }
        foreach ($k in $vt.Keys) { [void]$sb.Append("<div class=`"card`"><div class=`"k`">$(ConvertTo-HtmlText $k)</div><div class=`"v`">$(ConvertTo-HtmlText $vt[$k])</div></div>") }
        [void]$sb.Append('</div>')
    }
    if ($Mem) {
        [void]$sb.Append('<h2>Memory right now</h2><div class="grid">')
        $mt = [ordered]@{
            'RAM free' = "$($Mem.AvailableGB) of $($Mem.TotalGB) GB"
            'Committed (asked for)' = "$($Mem.CommittedGB) GB"
            'VRChat' = $(if ($Mem.VRChatPrivateGB -gt 0) { "$($Mem.VRChatPrivateGB) GB ($($Mem.VRChatWorkingGB) GB in RAM)" } else { 'not running' })
            'SteamVR' = "$($Mem.SteamVRMB) MB"
            'Video memory' = "$($Mem.VramUsedGB) GB used, $($Mem.VramSharedGB) GB in system RAM"
            'Could free' = "about $([math]::Round($Mem.FreeableMB / 1024, 1)) GB"
        }
        foreach ($k in $mt.Keys) { [void]$sb.Append("<div class=`"card`"><div class=`"k`">$(ConvertTo-HtmlText $k)</div><div class=`"v`">$(ConvertTo-HtmlText $mt[$k])</div></div>") }
        [void]$sb.Append('</div>')
        if (@($Mem.Apps).Count -gt 0) {
            [void]$sb.Append('<div class="card"><table><tr><th>App</th><th>RAM</th><th>What to do</th></tr>')
            foreach ($a in $Mem.Apps) { [void]$sb.Append("<tr><td>$(ConvertTo-HtmlText $a.Name)</td><td>$($a.PrivateMB) MB</td><td>$(ConvertTo-HtmlText $a.Tip)</td></tr>") }
            [void]$sb.Append('</table><p class="k">Closing what you don''t need before VR frees this memory. This tool never closes apps.</p></div>')
        }
    }

    [void]$sb.Append('<h2>Health check</h2><div class="card"><table><tr><th></th><th>Area</th><th>Finding</th><th>What to do</th></tr>')
    foreach ($c in $Checks) {
        $label = @{ ok = 'OK'; warn = 'Check'; fix = 'Fixing'; info = 'Tip' }[$c.Status]
        [void]$sb.Append("<tr><td><span class=`"pill $($c.Status)`">$label</span></td><td>$(ConvertTo-HtmlText $c.Area)</td><td>$(ConvertTo-HtmlText $c.Finding)</td><td>$(ConvertTo-HtmlText $c.Fix)</td></tr>")
    }
    [void]$sb.Append('</table></div>')

    [void]$sb.Append('<h2>Before &rarr; after</h2><div class="card"><table><tr><th>Area</th><th>Setting</th><th>Before</th><th></th><th>After</th><th>Status</th></tr>')
    foreach ($c in $Changes) {
        $cls = @{ applied = 'ok'; planned = 'fix'; skipped = 'warn'; unchanged = 'info' }[$c.Status]
        $label = @{ applied = 'Applied'; planned = 'Will change'; skipped = 'Skipped'; unchanged = 'Already good' }[$c.Status]
        [void]$sb.Append("<tr><td>$(ConvertTo-HtmlText $c.Area)</td><td>$(ConvertTo-HtmlText $c.Setting)</td><td>$(ConvertTo-HtmlText $c.Before)</td><td class=`"arrow`">&rarr;</td><td><b>$(ConvertTo-HtmlText $c.After)</b></td><td><span class=`"pill $cls`">$label</span> <span class=`"k`">$(ConvertTo-HtmlText $c.Note)</span></td></tr>")
    }
    [void]$sb.Append('</table></div>')

    [void]$sb.Append('<h2>Set these yourself</h2><div class="card"><table><tr><th>Where</th><th>Setting</th><th>Value</th></tr>')
    foreach ($m in $Manual) { [void]$sb.Append("<tr><td>$(ConvertTo-HtmlText $m.Where)</td><td>$(ConvertTo-HtmlText $m.Setting)</td><td><b>$(ConvertTo-HtmlText $m.Value)</b></td></tr>") }
    [void]$sb.Append('</table></div>')

    if ($VrAdvice.Count -gt 0) {
        [void]$sb.Append('<h2>VR headset and streaming</h2><div class="card"><ul>')
        foreach ($l in $VrAdvice) { [void]$sb.Append("<li>$(ConvertTo-HtmlText $l)</li>") }
        [void]$sb.Append('</ul></div>')
    }
    [void]$sb.Append('<p class="sub">Official settings only: VRChat itself, its files and Easy Anti-Cheat are never touched.</p></main></body></html>')
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $sb.ToString(), $utf8NoBom)
}

if ($Restore) { Invoke-Restore; return }
if ($Launch) { Invoke-Launch; return }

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

Write-Title "VRChat Optimizer $ToolVersion - checking your PC"
$hw = Get-Hardware $cacheDir
$headset = Get-HeadsetInfo $vrSettings
Write-Item 'GPU' ("{0} ({1} GB)" -f $hw.GpuName, $hw.GpuVramGB)
Write-Item 'CPU' ("{0}, {1} threads" -f $hw.CpuName, $hw.CpuThreads)
Write-Item 'Memory' ("{0} GB {1} @ {2} MT/s, {3} stick(s)" -f $hw.RamGB, $hw.RamType, $hw.RamSpeed, $hw.RamSticks)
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
Write-Item 'Settings level' ("GPU {0}/4, CPU {1}/4 ({2})" -f $plan.GpuTier, $plan.CpuTier, $Mode)

$mem = Get-MemorySnapshot
$vlog = Get-VRChatLogStats $dataDir
if ($vlog -and $vlog.Samples -gt 0 -and $vlog.CpuMs -gt 11.1 -and $plan.VrHz -ge 120) { $plan.VrHzRec = $plan.VrHz }
$checks = Get-HealthChecks $hw $plan $headset $mem $vlog

$aa = Get-SupersampleBoost $hw $plan $mem $vlog
if ($aa) { $checks.Add($aa.Check) }
$tune = Get-AutoTune $hw $dataDir
if ($tune) {
    $fpsFlag = @(($plan.Launch -split '\s+') | Where-Object { $_ -match '^--fps=' })
    $plan.Launch = ((@($fpsFlag) + @($tune.Chosen.Flags)) -join ' ').Trim()
}
if ($vlog -and $vlog.Samples -gt 0) {
    Write-Title "VRChat's own numbers (from its log)"
    Write-Item 'Busy instances' ("~{0} players, {1} visible" -f $vlog.Players, $vlog.Visible)
    Write-Item 'FPS' ("average {0}, lowest {1}" -f $vlog.FpsMean, $vlog.FpsMin)
    Write-Item 'Frame time' ("CPU {0} ms, GPU {1} ms" -f $vlog.CpuMs, $vlog.GpuMs)
    Write-Item 'Settings seen' ("Graphics {0}, anti-aliasing {1}" -f $vlog.GraphicsQuality, $vlog.Antialiasing)
}
if ($tune) { Write-AutoTune $tune }
if ($mem) {
    Write-Title 'Memory right now'
    Write-Item 'RAM free' ("{0} of {1} GB (programs have asked for {2} GB)" -f $mem.AvailableGB, $mem.TotalGB, $mem.CommittedGB)
    if ($mem.VRChatPrivateGB -gt 0) { Write-Item 'VRChat' ("{0} GB ({1} GB in RAM)" -f $mem.VRChatPrivateGB, $mem.VRChatWorkingGB) }
    Write-Item 'Video memory' ("{0} GB used, {1} GB spilled into RAM" -f $mem.VramUsedGB, $mem.VramSharedGB)
    foreach ($a in $mem.Apps) { Write-Host ("    {0,-22} {1,6} MB  {2}" -f $a.Name, $a.PrivateMB, $a.Tip) }
    if ($mem.FreeableMB -gt 0) { Write-Host ("  Closing these yourself could free about {0} GB." -f [math]::Round($mem.FreeableMB / 1024, 1)) -ForegroundColor Cyan }
}

Write-Title 'Health check'
foreach ($c in $checks) {
    $color = @{ ok = 'Green'; warn = 'Yellow'; fix = 'Cyan'; info = 'Gray' }[$c.Status]
    $tag = @{ ok = '[ok]  '; warn = '[!]   '; fix = '[fix] '; info = '[tip] ' }[$c.Status]
    Write-Host ("  {0}{1}: {2}" -f $tag, $c.Area, $c.Finding) -ForegroundColor $color
    if ($c.Fix -and $c.Status -ne 'ok') { Write-Host "        $($c.Fix)" }
}

$changes = New-Object System.Collections.Generic.List[object]
function Add-Change([string]$Id, [string]$Area, [string]$Setting, $Before, $After, [string]$Status = 'planned', [string]$Note = '') {
    $changes.Add([pscustomobject]@{ Id = $Id; Area = $Area; Setting = $Setting; Before = [string]$Before; After = [string]$After; Status = $Status; Note = $Note })
}
function Set-ChangeStatus([string]$IdPrefix, [string]$Status, [string]$Note = '') {
    foreach ($c in $changes) { if ($c.Id.StartsWith($IdPrefix) -and $c.Status -eq 'planned') { $c.Status = $Status; if ($Note) { $c.Note = $Note } } }
}
function Test-Planned([string]$IdPrefix) {
    return (@($changes | Where-Object { $_.Id.StartsWith($IdPrefix) -and $_.Status -eq 'planned' }).Count -gt 0)
}

foreach ($k in $plan.Config.Keys) {
    $old = if (Test-JsonProp $existingConfig $k) { Get-JsonProp $existingConfig $k } else { 'default' }
    $st = if ([string]$old -eq [string]$plan.Config[$k]) { 'unchanged' } else { 'planned' }
    Add-Change "config.$k" 'VRChat config.json' $k $old $plan.Config[$k] $st
}

if ($vrSettings -and -not $SkipSteamVR) {
    $app = Get-JsonProp $vrSettings "steam.app.$VRChatAppId"
    $oldPerApp = if (Test-JsonProp $app 'resolutionScale') { [int](Get-JsonProp $app 'resolutionScale') } else { 100 }
    $oldTotal = [math]::Round($plan.GlobalSsPct * $oldPerApp / 100)
    $st = if ($oldPerApp -eq $plan.VrPerApp) { 'unchanged' } else { 'planned' }
    $vrNote = if ($st -eq 'unchanged' -and -not $plan.LowerAllowed) { 'kept for high detail (-Mode Performance lowers it)' } else { '' }
    $changes.Add([pscustomobject]@{ Id = 'steamvr'; Area = 'SteamVR (VRChat only)'; Setting = 'Render resolution'; Before = "$oldPerApp% (~$oldTotal% total)"; After = "$($plan.VrPerApp)% (~$($plan.VrTarget)% total)"; Status = $st; Note = $vrNote })
}

$vrchatExe = Find-VRChatExe $steamRoot
$doWindows = $OnWindows -and -not $SkipWindows
$dxKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
if ($doWindows) {
    if ($vrchatExe) {
        $cur = Get-RegistryValue $dxKey $vrchatExe

        $script:vrchatDxTarget = Get-MergedDxSettings $cur @{ GpuPreference = '2'; SwapEffectUpgradeEnable = '1' }
        $before = if ($cur) { $cur } else { 'Let Windows decide' }
        $st = if ($cur -eq $script:vrchatDxTarget) { 'unchanged' } else { 'planned' }
        Add-Change 'win.gpu' 'Windows (VRChat.exe only)' 'GPU + windowed-game optimizations' $before 'High performance, optimizations on' $st
    }

}

$nvBefore = $null
if ($plan.IsNvidia -and $OnWindows -and -not $SkipNvidia -and -not $HardwareOverride) {
    try { if (Initialize-NvDrs) { $nvBefore = Get-NvPowerState } } catch { Write-Verbose "NVIDIA profile not readable: $($_.Exception.Message)"; $nvBefore = $null }
    if ($nvBefore) {
        $pmNames = @{ 0 = 'Normal'; 1 = 'Prefer maximum performance'; 2 = 'Driver controlled'; 3 = 'Prefer consistent performance'; 4 = 'Prefer minimum power'; 5 = 'Optimal power' }
        $pmText = if ($pmNames.ContainsKey([int]$nvBefore.Value)) { $pmNames[[int]$nvBefore.Value] } else { "$($nvBefore.Value)" }
        if (-not $nvBefore.Own) { $pmText = "$pmText (default)" }
        $st = if ($nvBefore.App -and $nvBefore.Value -eq 1) { 'unchanged' } else { 'planned' }
        Add-Change 'nv.power' 'NVIDIA (VRChat profile)' 'Power management mode' $pmText 'Prefer maximum performance' $st 'steady GPU clocks in VRChat only'
    }
}

$localCfg = Get-SteamLocalConfigPath $steamRoot
$launchTarget = $null
if ($localCfg -and $plan.Launch) {
    $lcLines = [System.IO.File]::ReadAllLines($localCfg)
    $blk = Find-VdfAppBlock $lcLines $VRChatAppId
    if ($blk) {
        $curLaunch = if ($blk.Launch -ge 0) { Get-VdfValue $lcLines[$blk.Launch] } else { '' }
        $launchTarget = Merge-LaunchOptions $curLaunch $plan.Launch
        if ($tune) { $launchTarget = Set-CpuLaunchFlags $launchTarget $tune.Chosen.Flags (Get-IntelPCoreMask $hw) }
        $beforeText = if ($curLaunch) { $curLaunch } else { '(none)' }
        $st = if ($launchTarget -eq $curLaunch.Trim()) { 'unchanged' } else { 'planned' }
        Add-Change 'steam.launch' 'Steam (VRChat only)' 'VRChat launch options' $beforeText $launchTarget $st 'official VRChat flags'
    }
}
if ($localCfg -and -not $KeepSteamOverlay -and (Find-VdfBlock ((Read-TextFileLines $localCfg).Lines.ToArray()) 'UserLocalConfigStore/apps')) {
    $ov = Get-SteamOverlayState $localCfg
    $ovText = if ($ov -eq '0') { 'Off' } else { 'On' }
    $st = if ($ov -eq '0') { 'unchanged' } else { 'planned' }
    Add-Change 'steam.overlay' 'Steam (VRChat only)' 'Steam overlay in VRChat' $ovText 'Off' $st 'one less hook in the game; -KeepSteamOverlay keeps it'
}

$prefPlan = @()
if ($OnWindows -and -not $SkipVRChatSettings) {
    $prefPlan = @(Get-VRChatPrefPlan $plan $headset)
    foreach ($pp in $prefPlan) {
        $st = if ($pp.Change) { 'planned' } else { 'unchanged' }
        $after = if ($pp.Change) { & $pp.Show $pp.Target } else { & $pp.Show $pp.Current }
        Add-Change "vrc.$($pp.Name)" 'VRChat settings' $pp.Label (& $pp.Show $pp.Current) $after $st
    }
}

Write-Title 'Before -> after (all reversible with Restore-VRChat.cmd)'
foreach ($c in $changes) {
    $mark = if ($c.Status -eq 'unchanged') { '  (already good)' } else { '' }
    Write-Host ("  {0,-22} {1,-32} {2} -> {3}{4}" -f $c.Area, $c.Setting, $c.Before, $c.After, $mark)
}

$manual = New-Object System.Collections.Generic.List[object]
function Add-Manual([string]$Where, [string]$Setting, [string]$Value) { $manual.Add([pscustomobject]@{ Where = $Where; Setting = $Setting; Value = $Value }) }
if (-not $prefPlan -or @($prefPlan | Where-Object { $_.Name -like '*ANTIALIASING' }).Count -eq 0) { Add-Manual 'VRChat > Graphics' 'Anti-Aliasing' "$($plan.MsaaDesktop) on desktop, $($plan.MsaaVR) in VR" }
$auto = @($prefPlan | ForEach-Object { $_.Name })
if ($auto -notcontains 'VRC_MIRROR_RESOLUTION') { Add-Manual 'VRChat > Graphics' 'Mirror Resolution' $plan.Mirror }
if ($auto -notcontains 'SHADOW_QUALITY') { Add-Manual 'VRChat > Graphics' 'Shadows' $plan.Shadows }
Add-Manual 'VRChat > Graphics' 'Pixel Light Count' $plan.PixelLights
Add-Manual 'VRChat > Graphics' 'Level of Detail' 'High'
if ($auto -notcontains 'VRC_AVATAR_PERFORMANCE_RATING_MINIMUM_TO_DISPLAY') { Add-Manual 'VRChat > Avatars' 'Block Poorly Optimized Avatars' $plan.Block }
Add-Manual 'VRChat > Avatars' 'Maximum Shown Avatars' "$($plan.MaxShown)"
Add-Manual 'VRChat > Avatars' 'Hide Avatars Beyond' $plan.HideBeyond
if ($auto -notcontains 'VRC_AVATAR_MAXIMUM_UNCOMPRESSED_SIZE') { Add-Manual 'VRChat > Avatars' 'Maximum Uncompressed Size' $plan.MaxUncompressed }
if ($auto -notcontains 'VRC_AVATAR_MAXIMUM_DOWNLOAD_SIZE') { Add-Manual 'VRChat > Avatars' 'Maximum Download Size' $plan.MaxDownload }
Add-Manual 'VRChat > Camera' 'Resolution' 'Config File (uses the new photo resolution)'
if ($plan.IsNvidia) {
    $w = 'NVIDIA App > Program Settings > VRChat'
    Add-Manual $w 'Anisotropic filtering' '16x'
    Add-Manual $w 'Texture filtering - Quality' 'High quality'
    if (-not $nvBefore) { Add-Manual $w 'Power management mode' 'Prefer maximum performance' }
    Add-Manual $w 'Shader Cache Size' '10 GB or Unlimited'
    Add-Manual $w 'Antialiasing - Mode / FXAA' 'Application-controlled / Off'
    if ($plan.Dsr -and $plan.IsRtx) {
        Add-Manual 'NVIDIA Control Panel > Manage 3D Settings > Global' 'DSR - Factors' "$($plan.Dsr.Factor)x DL"
        Add-Manual 'VRChat > Graphics (desktop)' 'Screen Resolution' "$($plan.Dsr.Width)x$($plan.Dsr.Height) (DLDSR)"
    }
} elseif ($plan.IsAmd) {
    $w = 'AMD Software > Gaming > VRChat'
    Add-Manual $w 'Anisotropic Filtering' '16x'
    Add-Manual $w 'Texture Filtering Quality' 'High'
    Add-Manual $w 'Morphological AA / Radeon Chill / Boost / Enhanced Sync' 'Off'
    if ($plan.Dsr) {
        Add-Manual 'AMD Software > Display' 'Virtual Super Resolution' 'On'
        Add-Manual 'VRChat > Graphics (desktop)' 'Screen Resolution' "about $($plan.Dsr.Width)x$($plan.Dsr.Height) (VSR)"
    }
}
if ($plan.Launch) {
    $note = if ($plan.AffinityNote) { " (--affinity $($plan.AffinityNote))" } else { '' }
    Add-Manual 'Steam > VRChat > Properties' 'Launch Options' "$($plan.Launch)$note"
}
$vrAdvice = Get-VrAdvice $hw $headset $plan

Write-Title 'Set these yourself (the tool can''t safely change them)'
$lastWhere = ''
foreach ($m in $manual) {
    if ($m.Where -ne $lastWhere) { Write-Host "  $($m.Where):"; $lastWhere = $m.Where }
    Write-Host ("    {0,-36} {1}" -f $m.Setting, $m.Value)
}
if ($vrAdvice.Count -gt 0) {
    Write-Host '  VR headset and streaming:'
    foreach ($l in $vrAdvice) { Write-Host "    - $l" }
}

$pending = @($changes | Where-Object { $_.Status -eq 'planned' })

if ($ReportOnly) {
    $reportPath = Join-Path ([System.IO.Path]::GetTempPath()) 'VRChatOptimizer-report.html'
    New-HtmlReport $reportPath $hw $headset $plan $changes $checks $manual $vrAdvice $false $mem $vlog
    Write-Host ''
    Write-Host "Report only: nothing was changed. Full report: $reportPath" -ForegroundColor Yellow
    if ($OnWindows -and -not $NoOpen) { Start-Process $reportPath }
    return
}

if ($pending.Count -eq 0) {
    Write-Host ''
    Write-Host 'Everything this tool can change is already optimal. See the list above for the rest.' -ForegroundColor Green
    return
}

if (-not $Yes -and -not $WhatIfPreference) {
    Write-Host ''
    $answer = Read-Host "Apply the $($pending.Count) change(s) listed above? [Y/n]"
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
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$backupDir = Join-Path (Get-BackupRoot) $stamp

if ((Test-Planned 'config.') -and $PSCmdlet.ShouldProcess($configPath, 'Update VRChat config.json')) {
    Set-VRChatConfig $manifest $configPath $plan.Config
    Set-ChangeStatus 'config.' 'applied'
    Write-Ok 'VRChat config.json updated.'
}

if (Test-Planned 'steamvr') {
    if (Test-SteamVRRunning) {
        Set-ChangeStatus 'steamvr' 'skipped' 'close SteamVR and run again'
        Write-Skip 'SteamVR is running, so its setting was not changed (it would be overwritten). Close SteamVR and run this again.'
    } elseif ($PSCmdlet.ShouldProcess($vrSettingsPath, "Set VRChat per-app resolution to $($plan.VrPerApp)%")) {
        Set-SteamVRResolution $manifest $vrSettingsPath $plan.VrPerApp
        Set-ChangeStatus 'steamvr' 'applied'
        Write-Ok "SteamVR render resolution for VRChat set to $($plan.VrPerApp)%."
    }
}

if (Test-Planned 'vrc.') {
    if ($VRChatRegKey -eq 'HKCU:\Software\VRChat\VRChat' -and (Get-Process -Name 'VRChat' -ErrorAction SilentlyContinue)) {
        Set-ChangeStatus 'vrc.' 'skipped' 'close VRChat and run again'
        Write-Skip 'VRChat is running, so its own settings were not changed (it saves over them when it closes). Close VRChat and run this again.'
    } else {
        foreach ($pp in @($prefPlan | Where-Object { $_.Change })) {
            if ($PSCmdlet.ShouldProcess($pp.Label, "Set to $(& $pp.Show $pp.Target)")) {
                Set-RegistryValueTracked $manifest $VRChatRegKey (Get-UnityPrefName $pp.Name) $pp.Target 'DWord'
                Set-ChangeStatus "vrc.$($pp.Name)" 'applied'
                Write-Ok "VRChat setting: $($pp.Label) -> $(& $pp.Show $pp.Target)"
            }
        }
    }
}

if (Test-Planned 'steam.overlay') {
    if (Test-SteamRunning) {
        Set-ChangeStatus 'steam.overlay' 'skipped' 'close Steam (Steam > Exit) and run again'
        Write-Skip 'Steam is running, so the Steam overlay setting for VRChat was not changed. Exit Steam and run this again.'
    } elseif ($PSCmdlet.ShouldProcess($localCfg, 'Turn off the Steam overlay for VRChat')) {
        Set-SteamOverlayTracked $manifest $localCfg
        Set-ChangeStatus 'steam.overlay' 'applied'
        Write-Ok 'Steam overlay turned off for VRChat only.'
    }
}

if (Test-Planned 'steam.launch') {
    if (Test-SteamRunning) {
        Set-ChangeStatus 'steam.launch' 'skipped' 'close Steam (Steam > Exit) and run again'
        Write-Skip 'Steam is running, so VRChat''s launch options were not written (Steam would overwrite them). Exit Steam and run this again.'
    } elseif ($PSCmdlet.ShouldProcess($localCfg, "Set VRChat launch options to: $launchTarget")) {
        Set-SteamLaunchOptionsTracked $manifest $localCfg $launchTarget
        Set-ChangeStatus 'steam.launch' 'applied'
        Write-Ok "VRChat launch options set in Steam: $launchTarget"
    }
}

if ($doWindows) {
    if ((Test-Planned 'win.gpu') -and $PSCmdlet.ShouldProcess($vrchatExe, 'Use high-performance GPU')) {
        Set-RegistryValueTracked $manifest $dxKey $vrchatExe $script:vrchatDxTarget 'String'
        Set-ChangeStatus 'win.gpu' 'applied'; Write-Ok 'VRChat.exe: high-performance GPU and optimizations for windowed games.'
    }
}

if ((Test-Planned 'nv.power') -and $PSCmdlet.ShouldProcess('NVIDIA profile for VRChat', 'Power management mode: Prefer maximum performance')) {
    try {
        Set-NvPowerTracked $manifest $nvBefore
        Set-ChangeStatus 'nv.power' 'applied'
        Write-Ok 'NVIDIA profile for VRChat: Power management mode -> Prefer maximum performance'
    } catch {
        $manifest.Nvidia = $null; Save-Manifest $manifest $backupDir
        Set-ChangeStatus 'nv.power' 'skipped' $_.Exception.Message
        Write-Skip "NVIDIA profile not changed: $($_.Exception.Message)"
    }
}

if (-not $WhatIfPreference) {
    Save-Manifest $manifest $backupDir
    $reportPath = Join-Path $backupDir 'report.html'
    New-HtmlReport $reportPath $hw $headset $plan $changes $checks $manual $vrAdvice $true $mem $vlog
    $manual | ForEach-Object { '{0} | {1}: {2}' -f $_.Where, $_.Setting, $_.Value } | Set-Content -LiteralPath (Join-Path $backupDir 'recommendations.txt') -Encoding UTF8
    Write-Host ''
    Write-Host 'Done. Start VRChat to use the new settings.' -ForegroundColor Green
    Write-Host "Report: $reportPath"
    Write-Host 'To undo everything: double-click Restore-VRChat.cmd (or run this script with -Restore).'
    if ($OnWindows -and -not $NoOpen) { Start-Process $reportPath }
}
