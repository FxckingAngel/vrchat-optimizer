# Safety and VRChat's Terms of Service

VRChat uses Easy Anti-Cheat and its [Terms of Service](https://hello.vrchat.com/legal) forbid
modifying the client. This project is designed so that **nothing in it can get you banned**:

**What this repo does**
- Sets a few of VRChat's own in-game settings for you (the same values you would pick in the
  menu), only while VRChat is closed.
- Uses VRChat's officially documented [launch options](https://docs.vrchat.com/docs/launch-options)
  and [config.json](https://docs.vrchat.com/docs/configuration-file).
- Changes GPU driver profiles (NVIDIA / AMD), SteamVR, streaming app and Windows settings.
  These are outside the game.

**What this repo will never contain**
- Client mods, mod loaders, or anything that injects into or patches `VRChat.exe`.
- Anything that touches Easy Anti-Cheat or the game's files in the install folder.
- Edits to VRChat's cache files or network traffic, or any setting that is not in VRChat's menus.

Pull requests that add any of the above will be closed.

**The script**

`scripts/Optimize-VRChat.ps1` is plain PowerShell you can read. It:
- reads your hardware (GPU, CPU, RAM, monitor, disks, power plan, running apps) and SteamVR's settings file,
- writes only documented keys to VRChat's `config.json`,
- sets `resolutionScale` for VRChat in SteamVR's own settings file (`steamvr.vrsettings`),
  only when SteamVR is closed,
- sets Power management mode in VRChat's NVIDIA driver profile (only that profile, through the
  driver's own settings API, the same one NVIDIA's apps use),
- sets VRChat's launch options in Steam (official VRChat flags only, VRChat's entry only, only
  while Steam is closed),
- sets three of VRChat's own menu settings in its per-user settings store (anti-aliasing, only ever
  raised; Use Impostor as Fallback on; Particle Limiter on), only while VRChat is closed. Every other
  VRChat setting is left as it is,
- turns off the Steam overlay for VRChat only (`-KeepSteamOverlay` skips this), only while Steam
  is closed,
- sets one per-user Windows value: the GPU preference for VRChat.exe. It does not change the power
  plan or any other Windows-wide setting, and never closes or changes other apps,
- saves every old value before changing it, and `-Restore` puts them back,
- `Launch-VRChat.cmd` only reads (launch options, VRChat's log, free RAM), then asks Steam to start
  VRChat (`steam://rungameid/438100`). It never opens, injects into or watches the VRChat process,
- supports `-WhatIf` and `-ReportOnly` to preview without changing anything.

It needs no administrator rights and makes no network connections.
