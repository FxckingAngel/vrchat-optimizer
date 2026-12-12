$ErrorActionPreference = 'Stop'
$root = Join-Path ([System.IO.Path]::GetTempPath()) ("vrcopt-test-" + [guid]::NewGuid())
$cfg = Join-Path $root 'cfg'; $steam = Join-Path $root 'steam'; $bk = Join-Path $root 'bk'
New-Item -ItemType Directory -Path $cfg, (Join-Path $steam 'config'), $bk | Out-Null
$vr = Join-Path $steam 'config/steamvr.vrsettings'
Copy-Item (Join-Path $PSScriptRoot 'steamvr.sample.vrsettings') $vr
$lcDir = Join-Path $steam 'userdata/123/config'; New-Item -ItemType Directory -Path $lcDir -Force | Out-Null
$lc = Join-Path $lcDir 'localconfig.vdf'; Copy-Item (Join-Path $PSScriptRoot 'localconfig.sample.vdf') $lc
$beforeLc = [System.IO.File]::ReadAllText($lc)
Copy-Item (Join-Path $PSScriptRoot 'output_log_sample.txt') (Join-Path $cfg 'output_log_2026-12-11_14-16-50.txt')
'{"disableRichPresence": true, "cache_size": 500}' | Set-Content (Join-Path $cfg 'config.json')
$beforeCfg = Get-Content (Join-Path $cfg 'config.json') -Raw | ConvertFrom-Json | ConvertTo-Json -Compress
$beforeVr = Get-Content $vr -Raw | ConvertFrom-Json | ConvertTo-Json -Compress -Depth 10
$script = Join-Path $PSScriptRoot '../scripts/Optimize-VRChat.ps1'
$common = @{ ConfigDir = $cfg; SteamPath = $steam; BackupRoot = $bk; HardwareOverride = (Join-Path $PSScriptRoot 'hardware-rtx5060.json'); VRChatRegKey = 'HKCU:\Software\VRChatOptimizerTest\VRChat' }

& $script @common -Yes -SkipWindows
$after = Get-Content (Join-Path $cfg 'config.json') -Raw | ConvertFrom-Json
if ($after.cache_size -ne 500) { throw 'cache_size was lowered' }
if ($after.disableRichPresence -ne $true) { throw 'existing key lost' }
if ($after.camera_res_width -ne 3840) { throw 'camera_res_width not set' }
$app = (Get-Content $vr -Raw | ConvertFrom-Json).'steam.app.438100'
if ($app.PSObject.Properties['resolutionScale']) { throw 'Auto mode lowered VR resolution (must keep high detail)' }
$lcNow = [System.IO.File]::ReadAllText($lc)
if ($lcNow -notmatch '"438100"\s*\{\s*"LaunchOptions"\s+"--fps=120 --process-priority=1 --main-thread-priority=1"') { throw "launch options not written: $lcNow" }
if ($lcNow -notmatch '"LaunchOptions"\s+"-other"') { throw 'other game launch options changed' }
if ($lcNow -notmatch '"apps"\s*\{\s*"2767030"\s*\{\s*"OverlayAppEnable"\s+"1"\s*\}\s*"438100"\s*\{\s*"OverlayAppEnable"\s+"0"\s*\}') { throw "Steam overlay for VRChat not turned off (or another game's changed): $lcNow" }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk
$beforeLcBytes = [System.IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'localconfig.sample.vdf'))
if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lc)) -ne [Convert]::ToBase64String($beforeLcBytes)) { throw 'localconfig.vdf not byte-identical after restore' }

$crlf = ($beforeLc -replace '\r','') -replace '\n',"`r`n"
$crlf = $crlf -replace '("438100"\s*\{)', ('$1' + "`r`n`t`t`t`t`t`t" + '"LaunchOptions"' + "`t`t" + '"-screen-width 1920 \"x\""')
[System.IO.File]::WriteAllText($lc, $crlf)
$crlfBytes = [System.IO.File]::ReadAllBytes($lc)
& $script @common -Yes -SkipWindows | Out-Null
$lcNow = [System.IO.File]::ReadAllText($lc)
if ($lcNow -notmatch '-screen-width 1920') { throw "existing VRChat launch option lost: $lcNow" }
if ($lcNow -notmatch '--process-priority=1') { throw 'launch options not merged' }
if ($lcNow -match '[^\r]\n') { throw 'CRLF line endings not kept' }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null
if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lc)) -ne [Convert]::ToBase64String($crlfBytes)) { throw 'CRLF localconfig.vdf not byte-identical after restore' }
Copy-Item (Join-Path $PSScriptRoot 'localconfig.sample.vdf') $lc -Force

& $script @common -Yes -SkipWindows -Mode Performance
$app = (Get-Content $vr -Raw | ConvertFrom-Json).'steam.app.438100'
if ($app.resolutionScale -ne 65) { throw "Performance resolutionScale is $($app.resolutionScale), expected 65" }
if ($app.someOtherSetting -ne 'keep-me') { throw 'other SteamVR setting lost' }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk
$nowCfg = Get-Content (Join-Path $cfg 'config.json') -Raw | ConvertFrom-Json | ConvertTo-Json -Compress
$nowVr = Get-Content $vr -Raw | ConvertFrom-Json | ConvertTo-Json -Compress -Depth 10
if ($nowCfg -ne $beforeCfg) { throw "config.json not restored: $nowCfg" }
if ($nowVr -ne $beforeVr) { throw "steamvr.vrsettings not restored: $nowVr" }

$out = & $script @common -Yes -SkipWindows -Mode Quality 6>&1 | Out-String
$app = (Get-Content $vr -Raw | ConvertFrom-Json).'steam.app.438100'
if ($app.PSObject.Properties['resolutionScale'] -and $app.resolutionScale -gt 100) { throw 'Quality mode raised VR resolution on its own (log GPU time is not reliable)' }
if ($out -notmatch 'Supersampling') { throw 'supersampling check not reported' }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null
$nowVr = Get-Content $vr -Raw | ConvertFrom-Json | ConvertTo-Json -Compress -Depth 10
if ($nowVr -ne $beforeVr) { throw "steamvr.vrsettings not restored after Quality: $nowVr" }

$out = & $script -Launch -NoStart -ConfigDir $cfg -SteamPath $steam -HardwareOverride (Join-Path $PSScriptRoot 'hardware-rtx5060.json') 6>&1 | Out-String
if ($out -notmatch 'Optimized launch options are not set yet') { throw "launcher missed unset launch options: $out" }
if ($out -notmatch 'Anti-aliasing was OFF') { throw "launcher missed AA off: $out" }
& $script @common -Yes -SkipWindows | Out-Null
$out = & $script -Launch -NoStart -ConfigDir $cfg -SteamPath $steam -HardwareOverride (Join-Path $PSScriptRoot 'hardware-rtx5060.json') 6>&1 | Out-String
if ($out -notmatch '\[ok\] Launch options: --fps=120') { throw "launcher did not see launch options: $out" }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null

function New-FakeLog([string]$Name, [string]$LaunchArgs, [double]$Players, [double]$CpuMs, [int]$Count) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($a in ($LaunchArgs -split ' ' | Where-Object { $_ })) { [void]$sb.AppendLine("2026.12.11 16:18:35 Debug      -  Arg: $a") }
    for ($n = 0; $n -lt $Count; $n++) {
        [void]$sb.AppendLine('2026.12.11 16:20:09 Debug      -  [Performance Stats]')
        [void]$sb.AppendLine(('{{"runningTime": 90, "stats": [{{"name": "fps", "mean": {0}, "min": 30, "max": 90}}, {{"name": "player_count", "mean": {1}, "min": {1}, "max": {1}}}, {{"name": "cpu_frame_time", "mean": {2}, "min": 0.01, "max": 0.05}}]}}' -f [math]::Round(1000 / $CpuMs), $Players, ($CpuMs / 1000)))
    }
    [System.IO.File]::WriteAllText((Join-Path $cfg $Name), $sb.ToString())
}
$std = '--fps=120 --process-priority=1 --main-thread-priority=1'
New-FakeLog 'output_log_2026-12-12_10-00-00.txt' $std 40 17.0 3
& $script @common -Yes -SkipWindows | Out-Null
$lcNow = [System.IO.File]::ReadAllText($lc)
if ($lcNow -notmatch '"LaunchOptions"\s+"--fps=120 --process-priority=1 --main-thread-priority=1 --affinity=FFF"') { throw "auto-tune did not move on to P-cores: $lcNow" }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null
New-FakeLog 'output_log_2026-12-12_11-00-00.txt' "$std --affinity=FFF" 40 14.0 3
New-FakeLog 'output_log_2026-12-12_12-00-00.txt' '--fps=120 --process-priority=2 --main-thread-priority=2' 40 16.5 3
$out = & $script @common -Yes -SkipWindows 6>&1 | Out-String
if ($out -notmatch 'Picked P-cores: fastest') { throw "auto-tune did not keep the fastest profile: $out" }
$lcNow = [System.IO.File]::ReadAllText($lc)
if ($lcNow -notmatch '--affinity=FFF"') { throw 'P-core profile not written' }
$l = & $script -Launch -NoStart -ConfigDir $cfg -SteamPath $steam -HardwareOverride (Join-Path $PSScriptRoot 'hardware-rtx5060.json') 6>&1 | Out-String
if ($l -notmatch 'CPU profile: P-cores') { throw "launcher did not show the CPU profile: $l" }
if ($l -notmatch 'Busy instances: VRChat runs ~\d+ FPS here -> headset at \d+ Hz') { throw "launcher gave no refresh advice: $l" }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null
if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lc)) -ne [Convert]::ToBase64String($beforeLcBytes)) { throw 'localconfig.vdf not restored after auto-tune' }
& $script @common -Yes -SkipWindows -NoAutoTune | Out-Null
if ([System.IO.File]::ReadAllText($lc) -match 'affinity') { throw '-NoAutoTune still changed CPU flags' }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null

if ($env:OS -eq 'Windows_NT') {
    $rk = 'HKCU:\Software\VRChatOptimizerTest\VRChat'
    Remove-Item -Path 'HKCU:\Software\VRChatOptimizerTest' -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -Path $rk -Force | Out-Null
    New-ItemProperty -Path $rk -Name 'VRC_IMPOSTOR_WHEN_AVAILABLE_h287131121' -Value 0 -PropertyType DWord | Out-Null
    New-ItemProperty -Path $rk -Name 'UNRELATED_SETTING_h1' -Value 7 -PropertyType DWord | Out-Null
    & $script @common -Yes -SkipWindows | Out-Null
    $p = Get-ItemProperty -Path $rk
    if ($p.'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722' -ne 2) { throw "anti-aliasing not set: $($p.'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722')" }
    if ($p.'VRC_IMPOSTOR_WHEN_AVAILABLE_h287131121' -ne 1) { throw 'impostor fallback not turned on' }
    if ($p.'VRC_LIMIT_PARTICLE_SYSTEMS_h1481531850' -ne 1) { throw 'particle limiter not turned on' }
    if ($p.'UNRELATED_SETTING_h1' -ne 7) { throw 'unrelated VRChat setting changed' }
    & $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk -VRChatRegKey $rk | Out-Null
    $p = Get-ItemProperty -Path $rk
    if ($p.'VRC_IMPOSTOR_WHEN_AVAILABLE_h287131121' -ne 0) { throw 'impostor setting not restored' }
    if ($p.PSObject.Properties['VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722'] -or $p.PSObject.Properties['VRC_LIMIT_PARTICLE_SYSTEMS_h1481531850']) { throw 'added VRChat settings not removed on restore' }
    New-ItemProperty -Path $rk -Name 'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722' -Value 8 -PropertyType DWord -Force | Out-Null
    & $script @common -Yes -SkipWindows | Out-Null
    if ((Get-ItemProperty -Path $rk).'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722' -ne 8) { throw 'anti-aliasing was lowered' }
    & $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk -VRChatRegKey $rk | Out-Null
    New-ItemProperty -Path $rk -Name 'SHADOW_QUALITY_h2860313905' -Value 2 -PropertyType DWord -Force | Out-Null
    & $script @common -Yes -SkipWindows -Mode Performance | Out-Null
    $p = Get-ItemProperty -Path $rk
    if ($p.'SHADOW_QUALITY_h2860313905' -ne 1) { throw "Performance shadows not lowered to Medium: $($p.'SHADOW_QUALITY_h2860313905')" }
    if ($p.'VRC_MIRROR_RESOLUTION_h4279880629' -ne 1) { throw 'Performance mirror not set to Half' }
    if ($p.'VRC_AVATAR_PERFORMANCE_RATING_MINIMUM_TO_DISPLAY_h1859707483' -ne 3) { throw 'Performance avatar blocking not set' }
    & $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null
    if ((Get-ItemProperty -Path $rk).'SHADOW_QUALITY_h2860313905' -ne 2) { throw 'shadows not restored' }
    Remove-Item -Path 'HKCU:\Software\VRChatOptimizerTest' -Recurse -Force
}

if ($env:OS -eq 'Windows_NT') { Remove-Item -Path 'HKCU:\Software\VRChatOptimizerTest' -Recurse -Force -ErrorAction SilentlyContinue }
Remove-Item -Recurse -Force $root
Write-Host 'ALL TESTS PASSED' -ForegroundColor Green
