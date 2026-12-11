$ErrorActionPreference = 'Stop'
$root = Join-Path ([System.IO.Path]::GetTempPath()) ("vrcopt-test-" + [guid]::NewGuid())
$cfg = Join-Path $root 'cfg'; $steam = Join-Path $root 'steam'; $bk = Join-Path $root 'bk'
New-Item -ItemType Directory -Path $cfg, (Join-Path $steam 'config'), $bk | Out-Null
$vr = Join-Path $steam 'config/steamvr.vrsettings'
Copy-Item (Join-Path $PSScriptRoot 'steamvr.sample.vrsettings') $vr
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
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk

& $script @common -Yes -SkipWindows -Mode Performance
$app = (Get-Content $vr -Raw | ConvertFrom-Json).'steam.app.438100'
if ($app.resolutionScale -ne 65) { throw "Performance resolutionScale is $($app.resolutionScale), expected 65" }
if ($app.someOtherSetting -ne 'keep-me') { throw 'other SteamVR setting lost' }
& $script -Restore -ConfigDir $cfg -SteamPath $steam -BackupRoot $bk
$nowCfg = Get-Content (Join-Path $cfg 'config.json') -Raw | ConvertFrom-Json | ConvertTo-Json -Compress
$nowVr = Get-Content $vr -Raw | ConvertFrom-Json | ConvertTo-Json -Compress -Depth 10
if ($nowCfg -ne $beforeCfg) { throw "config.json not restored: $nowCfg" }
if ($nowVr -ne $beforeVr) { throw "steamvr.vrsettings not restored: $nowVr" }
Remove-Item -Recurse -Force $root
Write-Host 'ALL TESTS PASSED' -ForegroundColor Green
