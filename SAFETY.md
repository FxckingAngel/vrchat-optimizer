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
- Edits to VRChat's own registry settings, cache files or network traffic.

Pull requests that add any of the above will be closed.

**The script**

`scripts/Apply-VRChatConfig.ps1` is plain PowerShell you can read in a few minutes. It:
- writes only documented keys to `config.json`, after validating their ranges,
- backs up your existing file first, and `-Restore` puts it back,
- optionally sets one Windows GPU preference value for VRChat.exe (undo with `-RemoveGpuPreference`),
- supports `-WhatIf` to preview everything without changing anything.

It needs no administrator rights and makes no network connections.
