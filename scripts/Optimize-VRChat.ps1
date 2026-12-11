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

    [Parameter(ParameterSetName = 'FreeMemory', Mandatory = $true)]
    [switch]$FreeMemory,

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

$ToolVersion = '3.2.0'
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
        $priv = ($g.Group | Measure-Object PrivateMemorySize64 -Sum).Sum
        $rows += [pscustomobject]@{ Name = $g.Name; Count = $g.Count; PrivateMB = [int]($priv / 1MB) }
    }
    return ($rows | Sort-Object PrivateMB -Descending)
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
        $ded = ($g.CounterSamples | Where-Object { $_.Path -like '*dedicated usage' } | Measure-Object CookedValue -Maximum).Maximum
        $sha = ($g.CounterSamples | Where-Object { $_.Path -like '*shared usage' } | Measure-Object CookedValue -Maximum).Maximum
        $snap.VramUsedGB = [math]::Round($ded / 1GB, 1); $snap.VramSharedGB = [math]::Round($sha / 1GB, 1)
    } catch { Write-Verbose "GPU memory counters unavailable: $($_.Exception.Message)" }
    $pf = @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction SilentlyContinue)
    if ($pf.Count -gt 0) {
        $snap.PageFileGB = [int](($pf | Measure-Object AllocatedBaseSize -Sum).Sum / 1024)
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
    $snap.SteamVRMB = [int](($apps | Where-Object { $_.Name -in @('vrserver', 'vrcompositor', 'vrmonitor', 'vrwebhelper', 'vrdashboard', 'steamtours') } | Measure-Object PrivateMB -Sum).Sum)
    $hungry = @()
    foreach ($a in $apps) {
        if ($a.PrivateMB -lt 300) { break }
        if ($KeepProcesses -contains $a.Name) { continue }
        $tip = if ($RamTips.ContainsKey($a.Name)) { $RamTips[$a.Name] } else { 'Close it if you don''t need it while playing.' }
        $hungry += [pscustomobject]@{ Name = $a.Name; Count = $a.Count; PrivateMB = $a.PrivateMB; Tip = $tip }
    }
    $snap.Apps = $hungry
    $snap.FreeableMB = [int](($hungry | Where-Object { $_.Name -notmatch '^Discord' } | Measure-Object PrivateMB -Sum).Sum)
    return [pscustomobject]$snap
}

function Invoke-FreeMemory {
    if (-not $OnWindows) { throw '-FreeMemory only works on Windows.' }
    Write-Title 'Free memory before VR'
    $snap = Get-MemorySnapshot
    Write-Host ("  RAM available now: {0} GB of {1} GB" -f $snap.AvailableGB, $snap.TotalGB)
    if (@($snap.Apps).Count -eq 0) { Write-Host '  No large background apps found.' -ForegroundColor Green; return }
    Write-Host '  Each app is closed like clicking its X, so it can ask you to save. Nothing is force-killed.'
    foreach ($a in $snap.Apps) {
        $answer = Read-Host ("  Close {0} ({1} MB)? [y/N]" -f $a.Name, $a.PrivateMB)
        if ($answer -notmatch '^(y|yes)$') { continue }
        $closed = 0
        foreach ($p in (Get-Process -Name $a.Name -ErrorAction SilentlyContinue)) {
            if ($p.MainWindowHandle -ne 0 -and $p.CloseMainWindow()) { $closed++ }
        }
        if ($closed -gt 0) { Write-Ok "$($a.Name): asked to close." }
        else { Write-Skip "$($a.Name) has no window to close (it may live in the tray). Close it from its tray icon." }
    }
    Start-Sleep -Seconds 3
    $after = Get-MemorySnapshot
    Write-Host ''
    Write-Host ("  RAM available: {0} GB -> {1} GB" -f $snap.AvailableGB, $after.AvailableGB) -ForegroundColor Green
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
            try { $blocks += ($lines[$i + 1] | ConvertFrom-Json) } catch { Write-Verbose 'Skipped a stats block it could not read.' }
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
        $msaaVR = @('', 'x2', 'x4', 'x4', 'x8')[$tier]
        $mirror = @('', 'Quarter', 'Half', 'Half', 'Full')[$tier]
        $shadows = @('', 'Low', 'Medium', 'High', 'High')[$tier]
        $pixelLights = @('', 'Low', 'Medium', 'Medium', 'High')[$tier]
    } else {

        $msaaDesktop = @('', 'x4', 'x4', 'x8', 'x8')[$tier]
        $msaaVR = @('', 'x4', 'x4', 'x4', 'x8')[$tier]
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
    if (-not $lowerAllowed -and $perApp -lt $currentPerApp) { $perApp = $currentPerApp; $target = [math]::Round($GlobalSsPct * $perApp / 100) }
    $vrHzRec = @(0, 72, 90, 90, 120)[[math]::Min($tier, $cpuTier + 1)]
    if ($tier -eq 3 -and $cpuTier -ge 3) { $vrHzRec = 120 }

    $launch = @()
    if ($Hw.ScreenHz -gt 90) { $launch += "--fps=$($Hw.ScreenHz)" }
    $affinityNote = $null
    $pMask = Get-IntelPCoreMask $Hw
    $launch += '--process-priority=1'
    $launch += '--main-thread-priority=1'
    if ($pMask) { $launch += "--affinity=$pMask"; $affinityNote = 'keeps VRChat on the Performance cores, so Windows can''t move it to the slower E-cores when the VRChat window isn''t focused (common in VR)' }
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
            & $add 'warn' 'Anti-aliasing' 'Anti-aliasing is OFF in VRChat right now. That is why edges look jagged.' "VRChat > Settings > Graphics > Anti-Aliasing: $($Plan.MsaaVR) (or x8 on desktop). Your GPU has room for it."
        } elseif ($Vlog.Antialiasing) {
            & $add 'ok' 'Anti-aliasing' "VRChat anti-aliasing: $($Vlog.Antialiasing)." ''
        }
        if ($Vlog.Samples -gt 0 -and $Vlog.CpuMs -gt 0) {
            $budget = [math]::Round(1000 / [math]::Max(60, $Plan.VrHz), 1)
            if ($Vlog.GpuMs -lt $Vlog.CpuMs * 0.6) {
                & $add 'warn' 'Bottleneck' ("VRChat is CPU-limited: in busy instances (~{0} players) each frame takes {1} ms on the CPU but only {2} ms on the GPU. Average {3} FPS, lowest {4}." -f $Vlog.Players, $Vlog.CpuMs, $Vlog.GpuMs, $Vlog.FpsMean, $Vlog.FpsMin) "This is VRChat itself: other players' avatars (bones, physics, animators) run on one CPU thread. Lowering graphics won't help, and your GPU has room to spare, so keep detail high. In instances that busy, about $([int](1000 / [math]::Max($Vlog.CpuMs, 1))) FPS is the ceiling for this CPU (a $($Plan.VrHz) Hz headset wants $budget ms per frame). What helps: the impostor setting, the launch options, free RAM, and a second RAM stick."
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
            & $add 'warn' 'Free RAM' "Only $($Mem.AvailableGB) GB of RAM free right now." 'Run Free-Memory.cmd before VR to close what you don''t need.'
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
            & $add 'fix' 'Power plan' "$($Hw.PowerPlanName)." 'This tool switches it to High performance (reversible).'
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
        Config = $null; SteamVR = $null; Registry = @(); PowerPlan = $null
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
    $props = Get-ItemProperty -Path $Key -ErrorAction SilentlyContinue
    if ($props -and ($props.PSObject.Properties.Name -contains $Name)) { return $props.$Name }
    return $null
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

function Get-MergedDxSettings([string]$Current) {

    $pairs = [ordered]@{}
    if ($Current) {
        foreach ($part in $Current.Split(';')) {
            if ($part -match '^\s*([^=]+)=(.*)$') { $pairs[$Matches[1].Trim()] = $Matches[2].Trim() }
        }
    }
    $pairs['SwapEffectUpgradeEnable'] = '1'
    return ((@($pairs.Keys) | ForEach-Object { "$_=$($pairs[$_])" }) -join ';') + ';'
}

function Set-PowerPlanTracked($Manifest, [string]$OldGuid, [string]$NewGuid) {
    $Manifest.PowerPlan = [pscustomobject]@{ Old = $OldGuid; New = $NewGuid }
    Save-Manifest $Manifest $script:backupDir
    & powercfg /setactive $NewGuid
    if ($LASTEXITCODE -ne 0) { throw "powercfg could not switch the power plan (exit code $LASTEXITCODE)." }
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
        if ($r.Existed) { New-ItemProperty -Path $r.Key -Name $r.Name -Value $r.Value -PropertyType $r.Kind -Force | Out-Null }
        else { Remove-ItemProperty -Path $r.Key -Name $r.Name -ErrorAction SilentlyContinue }
        Write-Ok "Windows setting restored: $($r.Name)"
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
            [void]$sb.Append('</table><p class="k">Free-Memory.cmd closes these for you, asking first for each one.</p></div>')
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
if ($FreeMemory) { Invoke-FreeMemory; return }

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
if ($vlog -and $vlog.Samples -gt 0) {
    Write-Title "VRChat's own numbers (from its log)"
    Write-Item 'Busy instances' ("~{0} players, {1} visible" -f $vlog.Players, $vlog.Visible)
    Write-Item 'FPS' ("average {0}, lowest {1}" -f $vlog.FpsMean, $vlog.FpsMin)
    Write-Item 'Frame time' ("CPU {0} ms, GPU {1} ms" -f $vlog.CpuMs, $vlog.GpuMs)
    Write-Item 'Settings seen' ("Graphics {0}, anti-aliasing {1}" -f $vlog.GraphicsQuality, $vlog.Antialiasing)
}
if ($mem) {
    Write-Title 'Memory right now'
    Write-Item 'RAM free' ("{0} of {1} GB (programs have asked for {2} GB)" -f $mem.AvailableGB, $mem.TotalGB, $mem.CommittedGB)
    if ($mem.VRChatPrivateGB -gt 0) { Write-Item 'VRChat' ("{0} GB ({1} GB in RAM)" -f $mem.VRChatPrivateGB, $mem.VRChatWorkingGB) }
    Write-Item 'Video memory' ("{0} GB used, {1} GB spilled into RAM" -f $mem.VramUsedGB, $mem.VramSharedGB)
    foreach ($a in $mem.Apps) { Write-Host ("    {0,-22} {1,6} MB  {2}" -f $a.Name, $a.PrivateMB, $a.Tip) }
    if ($mem.FreeableMB -gt 0) { Write-Host ("  Closing these could free about {0} GB. Free-Memory.cmd does it, asking first." -f [math]::Round($mem.FreeableMB / 1024, 1)) -ForegroundColor Cyan }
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
        $before = if ($cur) { $cur } else { 'Let Windows decide' }
        $st = if ($cur -eq 'GpuPreference=2;') { 'unchanged' } else { 'planned' }
        Add-Change 'win.gpu' 'Windows' 'Graphics card for VRChat' $before 'High performance' $st
    }
    $gm = Get-RegistryValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled'
    if ($gm -eq 0) { Add-Change 'win.gamemode' 'Windows' 'Game Mode' 'Off' 'On' }
    else { Add-Change 'win.gamemode' 'Windows' 'Game Mode' 'On' 'On' 'unchanged' }
    $hc = Get-RegistryValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'HistoricalCaptureEnabled'
    if ($hc -eq 0) { Add-Change 'win.capture' 'Windows' 'Background recording' 'Off' 'Off' 'unchanged' }
    else { Add-Change 'win.capture' 'Windows' 'Background recording' 'On' 'Off' }
    $dxCur = Get-RegistryValue $dxKey 'DirectXUserGlobalSettings'
    if ($dxCur -match 'SwapEffectUpgradeEnable=1') { Add-Change 'win.swap' 'Windows' 'Optimizations for windowed games' 'On' 'On' 'unchanged' }
    else { Add-Change 'win.swap' 'Windows' 'Optimizations for windowed games' 'Default' 'On' 'planned' 'smoother frame pacing on desktop' }
    $highPlan = ($hw.PowerPlanGuid -eq $PowerPlans.High) -or ($hw.PowerPlanName -match 'High|Ultimate')
    if ($hw.PowerPlanGuid -and -not $highPlan) {
        if ($hw.IsLaptop) { Add-Change 'win.power' 'Windows' 'Power plan' $hw.PowerPlanName $hw.PowerPlanName 'unchanged' 'laptop: switch manually when plugged in' }
        else { Add-Change 'win.power' 'Windows' 'Power plan' $hw.PowerPlanName 'High performance' }
    } elseif ($hw.PowerPlanName) {
        Add-Change 'win.power' 'Windows' 'Power plan' $hw.PowerPlanName $hw.PowerPlanName 'unchanged'
    }
}

Write-Title 'Before -> after (all reversible with Restore-VRChat.cmd)'
foreach ($c in $changes) {
    $mark = if ($c.Status -eq 'unchanged') { '  (already good)' } else { '' }
    Write-Host ("  {0,-22} {1,-32} {2} -> {3}{4}" -f $c.Area, $c.Setting, $c.Before, $c.After, $mark)
}

$manual = New-Object System.Collections.Generic.List[object]
function Add-Manual([string]$Where, [string]$Setting, [string]$Value) { $manual.Add([pscustomobject]@{ Where = $Where; Setting = $Setting; Value = $Value }) }
Add-Manual 'VRChat > Graphics' 'Anti-Aliasing' "$($plan.MsaaDesktop) on desktop, $($plan.MsaaVR) in VR"
Add-Manual 'VRChat > Graphics' 'Mirror Resolution' $plan.Mirror
Add-Manual 'VRChat > Graphics' 'Shadows' $plan.Shadows
Add-Manual 'VRChat > Graphics' 'Pixel Light Count' $plan.PixelLights
Add-Manual 'VRChat > Graphics' 'Level of Detail' 'High'
Add-Manual 'VRChat > Graphics' 'Particle Limiter' 'On'
Add-Manual 'VRChat > Avatars' 'Block Poorly Optimized Avatars' $plan.Block
Add-Manual 'VRChat > Avatars' 'Maximum Shown Avatars' "$($plan.MaxShown)"
Add-Manual 'VRChat > Avatars' 'Hide Avatars Beyond' $plan.HideBeyond
Add-Manual 'VRChat > Avatars' 'Maximum Uncompressed Size' $plan.MaxUncompressed
Add-Manual 'VRChat > Avatars' 'Maximum Download Size' $plan.MaxDownload
Add-Manual 'VRChat > Avatars' 'Use Impostor as Fallback' 'On (blocked avatars look like themselves, cheaply)'
Add-Manual 'VRChat > Camera' 'Resolution' 'Config File (uses the new photo resolution)'
if ($plan.IsNvidia) {
    $w = 'NVIDIA App > Program Settings > VRChat'
    Add-Manual $w 'Anisotropic filtering' '16x'
    Add-Manual $w 'Texture filtering - Quality' 'High quality'
    Add-Manual $w 'Power management mode' 'Prefer maximum performance'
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

if ($doWindows) {
    if ((Test-Planned 'win.gpu') -and $PSCmdlet.ShouldProcess($vrchatExe, 'Use high-performance GPU')) {
        Set-RegistryValueTracked $manifest $dxKey $vrchatExe 'GpuPreference=2;' 'String'
        Set-ChangeStatus 'win.gpu' 'applied'; Write-Ok 'VRChat set to use the high-performance GPU.'
    }
    if ((Test-Planned 'win.gamemode') -and $PSCmdlet.ShouldProcess('Game Mode', 'Turn on')) {
        Set-RegistryValueTracked $manifest 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 'DWord'
        Set-ChangeStatus 'win.gamemode' 'applied'; Write-Ok 'Game Mode on.'
    }
    if ((Test-Planned 'win.capture') -and $PSCmdlet.ShouldProcess('Background recording', 'Turn off')) {
        Set-RegistryValueTracked $manifest 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'HistoricalCaptureEnabled' 0 'DWord'
        Set-ChangeStatus 'win.capture' 'applied'; Write-Ok 'Background recording off.'
    }
    if ((Test-Planned 'win.swap') -and $PSCmdlet.ShouldProcess('Optimizations for windowed games', 'Turn on')) {
        Set-RegistryValueTracked $manifest $dxKey 'DirectXUserGlobalSettings' (Get-MergedDxSettings (Get-RegistryValue $dxKey 'DirectXUserGlobalSettings')) 'String'
        Set-ChangeStatus 'win.swap' 'applied'; Write-Ok 'Optimizations for windowed games on.'
    }
    if ((Test-Planned 'win.power') -and $PSCmdlet.ShouldProcess('Power plan', 'Switch to High performance')) {
        Set-PowerPlanTracked $manifest $hw.PowerPlanGuid $PowerPlans.High
        Set-ChangeStatus 'win.power' 'applied'; Write-Ok 'Power plan set to High performance.'
    }
}

if (-not $WhatIfPreference) {
    Save-Manifest $manifest $backupDir
    $reportPath = Join-Path $backupDir 'report.html'
    New-HtmlReport $reportPath $hw $headset $plan $changes $checks $manual $vrAdvice $true $mem $vlog
    $manual | ForEach-Object { '{0} | {1}: {2}' -f $_.Where, $_.Setting, $_.Value } | Set-Content -LiteralPath (Join-Path $backupDir 'recommendations.txt') -Encoding UTF8
    if ($plan.Launch -and $OnWindows) {
        try { Set-Clipboard -Value $plan.Launch; Write-Ok 'Recommended launch options copied to the clipboard.' } catch { Write-Skip 'Could not use the clipboard.' }
    }
    Write-Host ''
    Write-Host 'Done. Start VRChat to use the new settings.' -ForegroundColor Green
    Write-Host "Report: $reportPath"
    Write-Host 'To undo everything: double-click Restore-VRChat.cmd (or run this script with -Restore).'
    if ($OnWindows -and -not $NoOpen) { Start-Process $reportPath }
}
