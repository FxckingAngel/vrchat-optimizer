[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Apply')]
param(
    [Parameter(ParameterSetName = 'Apply')]
    [string]$Preset = 'recommended',

    [Parameter(ParameterSetName = 'Apply')]
    [string]$CacheDirectory,

    [Parameter(ParameterSetName = 'Apply')]
    [switch]$SetGpuPreference,

    [Parameter(ParameterSetName = 'Restore', Mandatory = $true)]
    [switch]$Restore,

    [Parameter(ParameterSetName = 'RemoveGpu', Mandatory = $true)]
    [switch]$RemoveGpuPreference,

    [string]$ConfigDir,

    [string]$VRChatExe
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
trap {
    Write-Host ''
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Nothing was changed after this point.' -ForegroundColor Red
    exit 1
}

$NumericRules = [ordered]@{
    cache_size              = @{ Min = 30;   Max = [int]::MaxValue }
    cache_expiry_delay      = @{ Min = 30;   Max = [int]::MaxValue }
    camera_res_width        = @{ Min = 1280; Max = 7680 }
    camera_res_height       = @{ Min = 720;  Max = 4320 }
    screenshot_res_width    = @{ Min = 1280; Max = 3840 }
    screenshot_res_height   = @{ Min = 720;  Max = 2160 }
    camera_spout_res_width  = @{ Min = 1280; Max = 3840 }
    camera_spout_res_height = @{ Min = 720;  Max = 2160 }
    fpv_steadycam_fov       = @{ Min = 30;   Max = 110 }
}
$BoolKeys = @('disableRichPresence', 'picture_output_split_by_date')
$PathKeys = @('cache_directory', 'picture_output_folder')

$PassThroughPrefixes = @('ps_', 'dynamic_bone_', 'betas')

function Write-Step([string]$Message) { Write-Host "==> $Message" -ForegroundColor Cyan }
function Write-Ok([string]$Message)   { Write-Host "    $Message" -ForegroundColor Green }
function Write-Note([string]$Message) { Write-Host "    $Message" -ForegroundColor Yellow }

function Get-DefaultConfigDir {
    if ($env:USERPROFILE) {
        return (Join-Path $env:USERPROFILE 'AppData\LocalLow\VRChat\VRChat')
    }
    throw 'Could not find your user profile folder. Pass -ConfigDir explicitly.'
}

function ConvertTo-OrderedMap($Object) {
    $map = [ordered]@{}
    if ($null -ne $Object) {
        foreach ($p in $Object.PSObject.Properties) { $map[$p.Name] = $p.Value }
    }
    return $map
}

function Read-JsonFile([string]$Path) {
    $text = [System.IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($text)) { return [ordered]@{} }
    try {
        return (ConvertTo-OrderedMap ($text | ConvertFrom-Json))
    } catch {
        throw "The file '$Path' is not valid JSON: $($_.Exception.Message)"
    }
}

function Write-JsonFile([string]$Path, $Map) {
    $json = ConvertTo-Json -InputObject $Map -Depth 5

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, $utf8NoBom)
}

function Normalize-PathValue([string]$Value) {

    return ($Value -replace '\\', '/')
}

function Test-ConfigValue($Map) {
    $problems = @()
    foreach ($key in @($Map.Keys)) {
        $value = $Map[$key]
        if ($NumericRules.Contains($key)) {
            $n = 0
            if (-not [int]::TryParse([string]$value, [ref]$n)) {
                $problems += "$key must be a whole number (got '$value')."
                continue
            }
            $rule = $NumericRules[$key]
            if ($n -lt $rule.Min -or $n -gt $rule.Max) {
                if ($rule.Max -eq [int]::MaxValue) {
                    $problems += "$key must be $($rule.Min) or more (got $n)."
                } else {
                    $problems += "$key must be between $($rule.Min) and $($rule.Max) (got $n)."
                }
            }
            $Map[$key] = $n
        } elseif ($BoolKeys -contains $key) {
            if ($value -isnot [bool]) { $problems += "$key must be true or false (got '$value')." }
        } elseif ($PathKeys -contains $key) {
            $Map[$key] = Normalize-PathValue ([string]$value)
        } else {
            $known = $false
            foreach ($prefix in $PassThroughPrefixes) { if ($key.StartsWith($prefix)) { $known = $true } }
            if (-not $known) { Write-Note "Unknown key '$key' kept as-is (VRChat may ignore it)." }
        }
    }
    if ($problems.Count -gt 0) {
        throw ("Preset has invalid values:`n  - " + ($problems -join "`n  - "))
    }
}

function Resolve-PresetPath([string]$Name) {
    if (Test-Path -LiteralPath $Name -PathType Leaf) { return (Resolve-Path -LiteralPath $Name).Path }
    $presetDir = Join-Path (Split-Path -Parent $PSScriptRoot) 'presets'
    $candidate = Join-Path $presetDir ($Name + '.json')
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    $available = @(Get-ChildItem -LiteralPath $presetDir -Filter '*.json' -ErrorAction SilentlyContinue |
        ForEach-Object { $_.BaseName }) -join ', '
    throw "Preset '$Name' not found. Available: $available"
}

function Find-VRChatExe {
    if ($VRChatExe) { return $VRChatExe }
    $steamKey = Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue
    if (-not $steamKey -or -not ($steamKey.PSObject.Properties.Name -contains 'SteamPath')) { return $null }
    $steamPath = $steamKey.SteamPath
    $libraries = @($steamPath)
    $vdf = Join-Path $steamPath 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($line in Get-Content -LiteralPath $vdf) {
            if ($line -match '^\s*"path"\s*"(.+)"\s*$') { $libraries += ($Matches[1] -replace '\\\\', '\') }
        }
    }
    foreach ($lib in $libraries | Select-Object -Unique) {
        $exe = Join-Path $lib 'steamapps\common\VRChat\VRChat.exe'
        if (Test-Path -LiteralPath $exe) { return (Resolve-Path -LiteralPath $exe).Path }
    }
    return $null
}

$GpuPrefKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'

function Set-HighPerformanceGpu {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()
    $exe = Find-VRChatExe
    if (-not $exe) {
        Write-Note 'Could not find VRChat.exe automatically. Pass -VRChatExe "<path to VRChat.exe>".'
        return
    }
    if ($PSCmdlet.ShouldProcess($exe, 'Set Windows GPU preference to High performance')) {
        if (-not (Test-Path $GpuPrefKey)) { New-Item -Path $GpuPrefKey -Force | Out-Null }
        New-ItemProperty -Path $GpuPrefKey -Name $exe -Value 'GpuPreference=2;' -PropertyType String -Force | Out-Null
        Write-Ok "Windows will now run $exe on the high-performance GPU."
    }
}

function Remove-HighPerformanceGpu {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()
    $exe = Find-VRChatExe
    if (-not $exe) { throw 'Could not find VRChat.exe. Pass -VRChatExe "<path to VRChat.exe>".' }
    if ($PSCmdlet.ShouldProcess($exe, 'Remove Windows GPU preference')) {
        Remove-ItemProperty -Path $GpuPrefKey -Name $exe -ErrorAction SilentlyContinue
        Write-Ok "Removed the GPU preference for $exe."
    }
}

if ($RemoveGpuPreference) { Remove-HighPerformanceGpu; return }

if (-not $ConfigDir) { $ConfigDir = Get-DefaultConfigDir }
$configPath = Join-Path $ConfigDir 'config.json'

if (Get-Process -Name 'VRChat' -ErrorAction SilentlyContinue) {
    Write-Note 'VRChat is running. Changes take effect the next time you start it.'
}

if ($Restore) {
    Write-Step "Restoring config.json in $ConfigDir"
    $latest = Get-ChildItem -LiteralPath $ConfigDir -Filter 'config.json.bak-*' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $latest) { throw "No backups found in $ConfigDir." }
    if ($PSCmdlet.ShouldProcess($configPath, "Restore from $($latest.Name)")) {
        if ($latest.Name.EndsWith('.absent')) {

            if (Test-Path -LiteralPath $configPath) { Remove-Item -LiteralPath $configPath }
            Write-Ok 'Removed config.json (you had none before). VRChat will use its defaults.'
        } else {
            Copy-Item -LiteralPath $latest.FullName -Destination $configPath -Force
            Write-Ok "Restored config.json from $($latest.Name)."
        }
        Remove-Item -LiteralPath $latest.FullName
    }
    return
}

Write-Step "Loading preset '$Preset'"
$presetPath = Resolve-PresetPath $Preset
$presetMap = Read-JsonFile $presetPath
if ($CacheDirectory) {
    if (-not (Test-Path -LiteralPath $CacheDirectory -PathType Container)) {
        throw "Cache folder '$CacheDirectory' does not exist. Create it first."
    }
    $presetMap['cache_directory'] = $CacheDirectory
}
Test-ConfigValue $presetMap
Write-Ok "Preset: $presetPath"

Write-Step "Merging with $configPath"
if (-not (Test-Path -LiteralPath $ConfigDir -PathType Container)) {
    throw "VRChat folder '$ConfigDir' not found. Launch VRChat once first, or pass -ConfigDir."
}
$existed = Test-Path -LiteralPath $configPath -PathType Leaf
$current = [ordered]@{}
if ($existed) { $current = Read-JsonFile $configPath }

$merged = [ordered]@{}
foreach ($k in $current.Keys) { $merged[$k] = $current[$k] }
foreach ($k in $presetMap.Keys) {
    $old = if ($merged.Contains($k)) { $merged[$k] } else { '(unset)' }
    if ([string]$old -ne [string]$presetMap[$k]) {
        Write-Host ("    {0,-24} {1} -> {2}" -f $k, $old, $presetMap[$k])
    }
    $merged[$k] = $presetMap[$k]
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if ($PSCmdlet.ShouldProcess($configPath, 'Back up and write config.json')) {
    if ($existed) {
        $backup = Join-Path $ConfigDir "config.json.bak-$stamp"
        Copy-Item -LiteralPath $configPath -Destination $backup
    } else {
        $backup = Join-Path $ConfigDir "config.json.bak-$stamp.absent"
        New-Item -ItemType File -Path $backup | Out-Null
    }
    Write-Ok "Backup: $backup"
    Write-JsonFile $configPath $merged
    Write-Ok 'config.json written.'
}

if ($SetGpuPreference) {
    Write-Step 'Setting Windows GPU preference'
    Set-HighPerformanceGpu
}

Write-Host ''
Write-Step 'Next steps'
Write-Host '    1. In VRChat: Settings > Graphics > Anti-Aliasing (see docs/01-in-game-settings.md).'
Write-Host '    2. Camera: set the camera resolution option to "Config File" to use the camera_res values.'
Write-Host '    3. Undo any time with: .\Apply-VRChatConfig.ps1 -Restore'
