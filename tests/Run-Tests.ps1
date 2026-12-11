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
$common = @{ ConfigDir = $cfg; SteamPath = $steam; BackupRoot = $bk; HardwareOverride = (Join-Path $PSScriptRoot 'hardware-rtx5060.json') }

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
if (-not $app.PSObject.Properties['resolutionScale'] -or $app.resolutionScale -le 100) { throw "Quality mode did not raise VR resolution: $($app | ConvertTo-Json -Compress)" }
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

Remove-Item -Recurse -Force $root
Write-Host 'ALL TESTS PASSED' -ForegroundColor Green
