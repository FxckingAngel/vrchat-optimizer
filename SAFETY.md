# Safety and VRChat's Terms of Service

VRChat uses Easy Anti-Cheat and its [Terms of Service](https://hello.vrchat.com/legal) forbid
modifying the client. This project is designed so that **nothing in it can get you banned**:

**What this repo does**
- Uses VRChat's own in-game settings.
- Uses VRChat's officially documented [launch options](https://docs.vrchat.com/docs/launch-options)
  and [config.json](https://docs.vrchat.com/docs/configuration-file).
- Changes GPU driver profiles (NVIDIA / AMD), SteamVR, streaming app and Windows settings.
  These are outside the game.

**What this repo will never contain**
- Client mods, mod loaders, or anything that injects into or patches `VRChat.exe`.
- Anything that touches Easy Anti-Cheat or the game's files in the install folder.
- Edits to VRChat's own in-game settings storage, cache files or network traffic.

Pull requests that add any of the above will be closed.

**The script**

`scripts/Optimize-VRChat.ps1` is plain PowerShell you can read. It:
- reads your hardware (GPU, CPU, RAM, monitor, disks, power plan, running apps) and SteamVR's settings file,
- writes only documented keys to VRChat's `config.json`,
- sets `resolutionScale` for VRChat in SteamVR's own settings file (`steamvr.vrsettings`),
  only when SteamVR is closed,
- sets four per-user Windows values (GPU preference for VRChat.exe, Game Mode, background recording,
  optimizations for windowed games) and, on desktops, switches the power plan with `powercfg`,
- saves every old value before changing it, and `-Restore` puts them back,
- `-FreeMemory` only closes apps you say yes to, one at a time, the same way as clicking their X,
- supports `-WhatIf` and `-ReportOnly` to preview without changing anything.

It needs no administrator rights and makes no network connections.
