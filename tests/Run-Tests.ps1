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
    function Get-TestPrefs { $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\VRChatOptimizerTest\VRChat'); $o = @{}; foreach ($n in $k.GetValueNames()) { $o[$n] = $k.GetValue($n) }; $k.Close(); [pscustomobject]$o }
    function Set-TestPref([string]$Name, [int]$Value) { $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\VRChatOptimizerTest\VRChat'); $k.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::DWord); $k.Close() }
    Remove-Item -Path 'HKCU:\Software\VRChatOptimizerTest' -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -Path $rk -Force | Out-Null
    Set-TestPref 'VRC_IMPOSTOR_WHEN_AVAILABLE_h287131121' 0
    Set-TestPref 'UNRELATED_SETTING_h1' 7
    $regFile = Join-Path $root 'odd.reg'
    [System.IO.File]::WriteAllText($regFile, "Windows Registry Editor Version 5.00`r`n`r`n[HKEY_CURRENT_USER\Software\VRChatOptimizerTest\VRChat]`r`n""DOUBLE_AS_DWORD_h2""=hex(4):00,00,00,00,00,00,59,40`r`n", [System.Text.Encoding]::Unicode)
    $null = Start-Process -FilePath reg.exe -ArgumentList @('import', "`"$regFile`"") -Wait -NoNewWindow -PassThru -RedirectStandardError (Join-Path $env:TEMP 'vrcopt-reg.err') -RedirectStandardOutput (Join-Path $env:TEMP 'vrcopt-reg.out')
    & $script @common -Yes -SkipWindows | Out-Null
    $p = Get-TestPrefs
    if ($p.'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722' -ne 2) { throw "anti-aliasing not set: $($p.'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722')" }
    if ($p.'VRC_IMPOSTOR_WHEN_AVAILABLE_h287131121' -ne 1) { throw 'impostor fallback not turned on' }
    if ($p.'VRC_LIMIT_PARTICLE_SYSTEMS_h1481531850' -ne 1) { throw 'particle limiter not turned on' }
    if ($p.'UNRELATED_SETTING_h1' -ne 7) { throw 'unrelated VRChat setting changed' }
    if (-not $p.PSObject.Properties['DOUBLE_AS_DWORD_h2']) { throw 'odd 8-byte value missing' }
    & $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk -VRChatRegKey $rk | Out-Null
    $p = Get-TestPrefs
    if ($p.'VRC_IMPOSTOR_WHEN_AVAILABLE_h287131121' -ne 0) { throw 'impostor setting not restored' }
    if ($p.PSObject.Properties['VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722'] -or $p.PSObject.Properties['VRC_LIMIT_PARTICLE_SYSTEMS_h1481531850']) { throw 'added VRChat settings not removed on restore' }
    Set-TestPref 'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722' 8
    & $script @common -Yes -SkipWindows | Out-Null
    if ((Get-TestPrefs).'VRC_ADVANCED_GRAPHICS_ANTIALIASING_h4197584722' -ne 8) { throw 'anti-aliasing was lowered' }
    & $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk -VRChatRegKey $rk | Out-Null
    Set-TestPref 'SHADOW_QUALITY_h2860313905' 2
    & $script @common -Yes -SkipWindows -Mode Performance | Out-Null
    $p = Get-TestPrefs
    if ($p.'SHADOW_QUALITY_h2860313905' -ge 2) { throw "Performance shadows not lowered: $($p.'SHADOW_QUALITY_h2860313905')" }
    if ($p.'VRC_MIRROR_RESOLUTION_h4279880629' -lt 1) { throw 'Performance mirror not lowered' }
    if ($p.'VRC_AVATAR_PERFORMANCE_RATING_MINIMUM_TO_DISPLAY_h1859707483' -ne 3) { throw 'Performance avatar blocking not set' }
    & $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk | Out-Null
    if ((Get-TestPrefs).'SHADOW_QUALITY_h2860313905' -ne 2) { throw 'shadows not restored' }
    Remove-Item -Path 'HKCU:\Software\VRChatOptimizerTest' -Recurse -Force
}

$inst = Join-Path $root 'install'
$desk = Join-Path $root 'desk'
$menu = Join-Path $root 'menu'
New-Item -ItemType Directory -Path $desk, $menu | Out-Null
$beforeLcBytes = [System.IO.File]::ReadAllBytes($lc)
$beforeCfg = if (Test-Path (Join-Path $cfg 'config.json')) { [System.IO.File]::ReadAllText((Join-Path $cfg 'config.json')) } else { '' }
$installer = Join-Path $PSScriptRoot '..\scripts\Install-VRChatOptimizer.ps1'
$out = & $installer @common -Yes -SkipWindows -InstallDir $inst -DesktopDir $desk -StartMenuDir $menu 6>&1 | Out-String
if ($out -notmatch 'Done! Play VRChat') { throw "install did not finish: $out" }
if (-not (Test-Path (Join-Path $inst 'scripts\Optimize-VRChat.ps1'))) { throw 'install did not copy the tool' }
if (-not (Test-Path (Join-Path $inst 'Uninstall.cmd'))) { throw 'install did not copy Uninstall.cmd' }
if ($env:OS -eq 'Windows_NT' -and -not (Test-Path (Join-Path $desk 'Play VRChat (Optimized).lnk'))) { throw 'no desktop shortcut' }
if ([System.IO.File]::ReadAllText($lc) -notmatch '--process-priority=1') { throw 'install did not set launch options' }
$out = & $installer @common -Yes -SkipWindows -InstallDir $inst -DesktopDir $desk -StartMenuDir $menu 6>&1 | Out-String
if ($out -notmatch 'Done! Play VRChat') { throw "second install failed: $out" }
$out = & $installer @common -Uninstall -Yes -InstallDir $inst -DesktopDir $desk -StartMenuDir $menu 6>&1 | Out-String
if ($out -notmatch 'VRChat Optimizer removed') { throw "uninstall did not finish: $out" }
if (Test-Path $inst) { throw 'uninstall left the app folder' }
if (Test-Path (Join-Path $desk 'Play VRChat (Optimized).lnk')) { throw 'uninstall left the shortcut' }
if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($lc)) -ne [Convert]::ToBase64String($beforeLcBytes)) { throw 'localconfig.vdf not identical after uninstall' }
$afterCfg = if (Test-Path (Join-Path $cfg 'config.json')) { [System.IO.File]::ReadAllText((Join-Path $cfg 'config.json')) } else { '' }
if ($beforeCfg -eq '') { if ($afterCfg -ne '') { throw "config.json left after uninstall: $afterCfg" } }
elseif (($afterCfg | ConvertFrom-Json | ConvertTo-Json -Compress) -ne ($beforeCfg | ConvertFrom-Json | ConvertTo-Json -Compress)) { throw "config.json not restored after uninstall: $afterCfg" }

if ($env:OS -eq 'Windows_NT') { Remove-Item -Path 'HKCU:\Software\VRChatOptimizerTest' -Recurse -Force -ErrorAction SilentlyContinue }
Remove-Item -Recurse -Force $root
Write-Host 'ALL TESTS PASSED' -ForegroundColor Green
